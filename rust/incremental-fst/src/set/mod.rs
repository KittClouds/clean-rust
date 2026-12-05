mod arena;
mod snapshot;
mod stream;

pub use arena::{CompactArenaSet, LiveKeys, RawEntries};
pub use snapshot::SetBufferSnapshot;
pub use stream::MergedSetStream;

use crate::core::{self, Core, MutationBuffer, RebuildOutcome, RebuildPolicy};
use crate::error::{IncrementalFstError, Result};
use crate::metrics::FstMetricsSnapshot;
use crate::types::{FstChangeType, FstConfigOptions, FstMutationResult};

use fst::{Automaton, IntoStreamer, Streamer};
use std::collections::BTreeSet;
use std::sync::RwLock;

/// A set of byte strings that supports insertion and removal.
///
/// Reads consult an immutable persisted FST and a sorted in-memory mutation buffer, so
/// every query sees the current logical state. Once the buffer crosses a configured
/// threshold it is folded into a fresh FST and cleared.
///
/// The type never touches the filesystem on its own behalf. Persisting is the caller's
/// job: take [`persisted_fst_as_bytes`](Self::persisted_fst_as_bytes) and
/// [`buffers_snapshot`](Self::buffers_snapshot), and restore them with [`from_data`](Self::from_data)
/// plus [`FstConfigOptions::with_initial_buffer`].
pub struct IncrementalFstSet {
    state: RwLock<Core<CompactArenaSet>>,
}

impl IncrementalFstSet {
    fn options_into_parts(
        options: Option<FstConfigOptions>,
    ) -> Result<(RebuildPolicy, CompactArenaSet)> {
        let (policy, set_buffer, map_buffer) = core::resolve_options(options);
        if map_buffer.is_some() {
            return Err(IncrementalFstError::WrongBufferKind);
        }
        Ok((policy, set_buffer.unwrap_or_default()))
    }

    /// Creates an empty set.
    pub fn new(options: Option<FstConfigOptions>) -> Result<Self> {
        let (policy, buffer) = Self::options_into_parts(options)?;
        Ok(Self {
            state: RwLock::new(Core::new(core::empty_persisted()?, buffer, policy)),
        })
    }

    /// Opens a set from FST bytes held in memory. `None` starts empty.
    ///
    /// `fst_bytes` must be what [`persisted_fst_as_bytes`](Self::persisted_fst_as_bytes)
    /// or `fst::SetBuilder` write.
    pub fn from_data(
        fst_bytes: Option<Vec<u8>>,
        options: Option<FstConfigOptions>,
    ) -> Result<Self> {
        let (policy, buffer) = Self::options_into_parts(options)?;
        let persisted = match fst_bytes {
            Some(bytes) => core::persisted_from_vec(bytes)?,
            None => core::empty_persisted()?,
        };
        Ok(Self {
            state: RwLock::new(Core::new(persisted, buffer, policy)),
        })
    }

    /// Opens a set whose FST is memory-mapped from `path`.
    ///
    /// The file must not be modified while the set is alive.
    #[cfg(feature = "mmap")]
    pub fn from_persisted_mmap(
        path: &std::path::Path,
        options: Option<FstConfigOptions>,
    ) -> Result<Self> {
        let (policy, buffer) = Self::options_into_parts(options)?;
        Ok(Self {
            state: RwLock::new(Core::new(core::persisted_from_mmap(path)?, buffer, policy)),
        })
    }

    /// Adds a key, resurrecting it if it was tombstoned.
    ///
    /// May rebuild, in which case the result reports [`FstChangeType::FstRebuilt`] and
    /// the mutation buffer is already empty.
    pub fn insert(&self, key: Vec<u8>) -> Result<FstMutationResult> {
        let mut state = core::write_lock(&self.state);
        if !state.buffer.insert(&key) {
            return Ok(FstMutationResult::new(FstChangeType::NoChange));
        }
        state.buffer_touched = true;
        Ok(FstMutationResult::new(rebuild_change(
            state.rebuild_if_due(false)?,
            true,
        )))
    }

    /// Removes a key.
    ///
    /// A key that only lives in the persisted FST is tombstoned rather than erased; the
    /// tombstone is resolved at the next rebuild.
    pub fn remove(&self, key: &[u8]) -> Result<FstMutationResult> {
        let mut state = core::write_lock(&self.state);
        if !state.buffer.remove(key) {
            return Ok(FstMutationResult::new(FstChangeType::NoChange));
        }
        state.buffer_touched = true;
        Ok(FstMutationResult::new(rebuild_change(
            state.rebuild_if_due(false)?,
            true,
        )))
    }

    /// Adds many keys under one write lock.
    ///
    /// Never rebuilds on its own. Follow it with
    /// [`finish_bulk_operations_and_rebuild_if_needed`](Self::finish_bulk_operations_and_rebuild_if_needed)
    /// to fold the buffer in.
    pub fn bulk_insert<I>(&self, keys: I) -> Result<FstMutationResult>
    where
        I: IntoIterator<Item = Vec<u8>>,
    {
        let mut state = core::write_lock(&self.state);
        let mut changed = false;
        for key in keys {
            changed |= state.buffer.insert(&key);
        }
        if !changed {
            return Ok(FstMutationResult::new(FstChangeType::NoChange));
        }
        state.buffer_touched = true;
        Ok(FstMutationResult::new(FstChangeType::BuffersModified))
    }

    /// Ends a bulk sequence, attempting a rebuild if anything is pending.
    pub fn finish_bulk_operations_and_rebuild_if_needed(&self) -> Result<FstMutationResult> {
        let mut state = core::write_lock(&self.state);
        let has_data = state.buffer.raw_len() > 0;
        let pending = state.buffer_touched || has_data || state.rebuild_overdue;
        if !pending {
            return Ok(FstMutationResult::new(FstChangeType::NoChange));
        }
        Ok(FstMutationResult::new(rebuild_change(
            state.rebuild_if_due(false)?,
            true,
        )))
    }

    /// Rebuilds now, ignoring the thresholds.
    ///
    /// A configured minimum interval still applies: inside the window the call defers and
    /// reports [`FstChangeType::BuffersModified`].
    pub fn force_rebuild(&self) -> Result<FstMutationResult> {
        let mut state = core::write_lock(&self.state);
        let change = match state.rebuild_if_due(true)? {
            RebuildOutcome::Rebuilt => FstChangeType::FstRebuilt,
            RebuildOutcome::Deferred => FstChangeType::BuffersModified,
            RebuildOutcome::NotNeeded => FstChangeType::NoChange,
        };
        Ok(FstMutationResult::new(change))
    }

    /// Reports whether `key` is currently in the set.
    pub fn contains(&self, key: &[u8]) -> Result<bool> {
        Ok(core::read_lock(&self.state).contains(key))
    }

    /// Counts the live keys by walking the merged stream, so this is O(n).
    pub fn len(&self) -> Result<usize> {
        Ok(self.stream()?.count())
    }

    /// Reports whether the set holds no live keys.
    pub fn is_empty(&self) -> Result<bool> {
        Ok(self.stream()?.next().is_none())
    }

    /// Streams every live key in lexicographic order.
    ///
    /// The returned stream holds a read lock until it is dropped.
    pub fn stream(&self) -> Result<MergedSetStream<'_>> {
        Ok(MergedSetStream::new(core::read_lock(&self.state)))
    }

    /// Collects every live key matching `aut`, in key order.
    ///
    /// Results are materialized because matches from the persisted FST and the buffer
    /// have to be merged before they can be returned in order.
    pub fn search<A: Automaton + Clone>(&self, aut: A) -> Result<Vec<Vec<u8>>> {
        let state = core::read_lock(&self.state);
        let mut found = BTreeSet::new();

        let mut persisted = state.persisted.search(aut.clone()).into_stream();
        while let Some((key, _)) = persisted.next() {
            if state.buffer.status(key) != Some(None) {
                found.insert(key.to_vec());
            }
        }

        let mut idx = 0;
        while let Some((key, value)) = state.buffer.entry_at(idx) {
            idx += 1;
            if value.is_some() && core::automaton_matches(&aut, key) {
                found.insert(key.to_vec());
            }
        }

        Ok(found.into_iter().collect())
    }

    /// Copies out the persisted FST bytes.
    ///
    /// Does not include the mutation buffer; combine with
    /// [`buffers_snapshot`](Self::buffers_snapshot) or call
    /// [`force_rebuild`](Self::force_rebuild) first.
    pub fn persisted_fst_as_bytes(&self) -> Vec<u8> {
        core::read_lock(&self.state).persisted.as_bytes().to_vec()
    }

    /// Copies out the mutations not yet folded into the persisted FST.
    pub fn buffers_snapshot(&self) -> SetBufferSnapshot {
        SetBufferSnapshot::new(core::read_lock(&self.state).buffer.clone())
    }

    /// Reads the cumulative rebuild counters.
    pub fn get_metrics(&self) -> Result<FstMetricsSnapshot> {
        Ok(core::read_lock(&self.state).metrics())
    }
}

fn rebuild_change(outcome: RebuildOutcome, buffer_moved: bool) -> FstChangeType {
    match outcome {
        RebuildOutcome::Rebuilt => FstChangeType::FstRebuilt,
        RebuildOutcome::Deferred | RebuildOutcome::NotNeeded if buffer_moved => {
            FstChangeType::BuffersModified
        }
        RebuildOutcome::Deferred | RebuildOutcome::NotNeeded => FstChangeType::NoChange,
    }
}

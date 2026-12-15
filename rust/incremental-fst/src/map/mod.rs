mod arena;
mod snapshot;
mod stream;

pub use arena::{CompactArenaMap, LiveEntries, RawEntries};
pub use snapshot::MapBufferSnapshot;
pub use stream::MergedMapStream;

use crate::checkpoint::MapCheckpoint;
use crate::core::{self, Core, MutationBuffer, RebuildOutcome, RebuildPolicy};
use crate::error::{IncrementalFstError, Result};
use crate::metrics::FstMetricsSnapshot;
use crate::types::{FstChangeType, FstConfigOptions, FstMutationResult};

use fst::{Automaton, IntoStreamer, Streamer};
use std::collections::BTreeMap;
use std::sync::RwLock;

/// A map from byte strings to `u64` that supports insertion and removal.
///
/// Reads consult an immutable persisted FST and a sorted in-memory mutation buffer, so
/// every query sees the current logical state. The buffer records only the difference from
/// the persisted FST, and once it crosses a configured threshold it is folded into a fresh
/// FST and cleared.
///
/// The type never touches the filesystem on its own behalf. Persist with
/// [`checkpoint`](Self::checkpoint), and restore with
/// [`from_checkpoint`](Self::from_checkpoint).
pub struct IncrementalFstMap {
    state: RwLock<Core<CompactArenaMap>>,
}

impl IncrementalFstMap {
    fn options_into_parts(
        options: Option<FstConfigOptions>,
    ) -> Result<(RebuildPolicy, CompactArenaMap)> {
        let (policy, set_buffer, map_buffer) = core::resolve_options(options)?;
        if set_buffer.is_some() {
            return Err(IncrementalFstError::WrongBufferKind);
        }
        Ok((policy, map_buffer.unwrap_or_default()))
    }

    /// Creates an empty map.
    pub fn new(options: Option<FstConfigOptions>) -> Result<Self> {
        let (policy, buffer) = Self::options_into_parts(options)?;
        Ok(Self {
            state: RwLock::new(Core::new(core::empty_persisted()?, buffer, policy)),
        })
    }

    /// Opens a map from FST bytes held in memory. `None` starts empty.
    ///
    /// `fst_bytes` must be what [`checkpoint`](Self::checkpoint) or `fst::MapBuilder` write.
    /// Only the FST header is checked.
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

    /// Restores a map from a [`MapCheckpoint`].
    ///
    /// The checkpoint carries its own buffer, so `options` must not supply an initial buffer.
    pub fn from_checkpoint(
        checkpoint: MapCheckpoint,
        options: Option<FstConfigOptions>,
    ) -> Result<Self> {
        let (policy, set_buffer, map_buffer) = core::resolve_options(options)?;
        if set_buffer.is_some() || map_buffer.is_some() {
            return Err(IncrementalFstError::MalformedBuffer(
                "a checkpoint carries its own buffer; options must not supply one",
            ));
        }
        let (persisted, buffer) = checkpoint.into_parts();
        Ok(Self {
            state: RwLock::new(Core::new(persisted, buffer, policy)),
        })
    }

    /// Opens a map from an FST file, copying the file into memory.
    pub fn from_persisted_file(
        path: &std::path::Path,
        options: Option<FstConfigOptions>,
    ) -> Result<Self> {
        let bytes = std::fs::read(path)?;
        Self::from_data(Some(bytes), options)
    }

    /// Opens a map whose FST is memory-mapped from `path`.
    ///
    /// # Safety
    ///
    /// The file must not be modified, truncated or replaced while the returned map is alive.
    /// Changing a mapped file underneath the mapping is undefined behaviour. The crate cannot
    /// enforce this. [`from_persisted_file`](Self::from_persisted_file) copies the file and
    /// has no such requirement.
    #[cfg(feature = "mmap")]
    pub unsafe fn from_persisted_mmap(
        path: &std::path::Path,
        options: Option<FstConfigOptions>,
    ) -> Result<Self> {
        let (policy, buffer) = Self::options_into_parts(options)?;
        // SAFETY: the caller of this function upholds the no-modification guarantee.
        let persisted = unsafe { core::persisted_from_mmap(path)? };
        Ok(Self {
            state: RwLock::new(Core::new(persisted, buffer, policy)),
        })
    }

    /// Sets `key` to `value`, resurrecting it if it was tombstoned.
    ///
    /// Reports [`FstChangeType::NoChange`] when the logical state already holds this exact
    /// key/value pair and nothing is written. May rebuild, in which case the result reports
    /// [`FstChangeType::FstRebuilt`]. An error means nothing changed.
    pub fn insert<K: AsRef<[u8]>>(&self, key: K, value: u64) -> Result<FstMutationResult> {
        let key: &[u8] = key.as_ref();
        let mut state = core::write_lock(&self.state);
        let plan = state.plan_insert(key, value);
        let applied = state.mutate(key, plan)?;
        Ok(FstMutationResult::new(core::change_type(applied)))
    }

    /// Removes a key.
    ///
    /// A key that is absent from the logical state is a no-op. A key the persisted FST holds
    /// is tombstoned until the next rebuild. An error means nothing changed.
    pub fn remove(&self, key: &[u8]) -> Result<FstMutationResult> {
        let mut state = core::write_lock(&self.state);
        let plan = state.plan_remove(key);
        let applied = state.mutate(key, plan)?;
        Ok(FstMutationResult::new(core::change_type(applied)))
    }

    /// Sets many entries under one write lock.
    ///
    /// Never rebuilds on its own. Follow it with
    /// [`finish_bulk_operations_and_rebuild_if_needed`](Self::finish_bulk_operations_and_rebuild_if_needed)
    /// to fold the buffer in. Within one call, either every entry is applied or none is. Each
    /// call that returns `Ok` is committed: its entries are visible at once, and a later failure
    /// of `finish` does not undo it.
    pub fn bulk_insert<K, I>(&self, entries: I) -> Result<FstMutationResult>
    where
        K: AsRef<[u8]>,
        I: IntoIterator<Item = (K, u64)>,
    {
        let mut state = core::write_lock(&self.state);
        let changed = state.bulk_insert(entries)?;
        Ok(FstMutationResult::new(if changed {
            FstChangeType::BuffersModified
        } else {
            FstChangeType::NoChange
        }))
    }

    /// Ends a bulk sequence, attempting a rebuild if anything is pending.
    ///
    /// On `Err` the buffer and base are unchanged by this call, and the failed rebuild is
    /// recorded in the metrics. Entries committed by earlier `bulk_insert` calls stay committed
    /// and visible, and the rebuild stays due: the next call to this method or the next
    /// mutation retries it.
    pub fn finish_bulk_operations_and_rebuild_if_needed(&self) -> Result<FstMutationResult> {
        let mut state = core::write_lock(&self.state);
        let has_data = state.buffer.raw_len() > 0;
        let pending = state.buffer_touched || has_data || state.rebuild_overdue;
        if !pending {
            return Ok(FstMutationResult::new(FstChangeType::NoChange));
        }
        let change = match state.rebuild_if_due(false)? {
            RebuildOutcome::Rebuilt => FstChangeType::FstRebuilt,
            RebuildOutcome::Deferred | RebuildOutcome::NotNeeded => FstChangeType::BuffersModified,
        };
        Ok(FstMutationResult::new(change))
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

    /// The current value of `key`, or `None` when the map does not hold it.
    pub fn get(&self, key: &[u8]) -> Result<Option<u64>> {
        Ok(core::read_lock(&self.state).lookup(key))
    }

    /// Reports whether `key` is currently in the map.
    pub fn contains_key(&self, key: &[u8]) -> Result<bool> {
        Ok(core::read_lock(&self.state).contains(key))
    }

    /// Counts the live entries from the base count and the buffer, without walking the FST.
    /// Costs one base probe per buffer entry.
    pub fn len(&self) -> Result<usize> {
        Ok(core::read_lock(&self.state).live_count())
    }

    /// Reports whether the map holds no live entries.
    pub fn is_empty(&self) -> Result<bool> {
        Ok(self.len()? == 0)
    }

    /// Streams every live entry as `(key, value)` in key order.
    ///
    /// The stream is a snapshot taken now. It holds no lock, so writes proceed while it is
    /// alive. The cost is one copy of the mutation buffer.
    pub fn stream(&self) -> Result<MergedMapStream<'_>> {
        let state = core::read_lock(&self.state);
        Ok(MergedMapStream::new(
            state.persisted.clone(),
            state.buffer.clone(),
        ))
    }

    /// Collects every live entry whose key matches `aut`, in key order.
    ///
    /// Results are materialized because matches from the persisted FST and the buffer
    /// have to be merged before they can be returned in order.
    pub fn search<A: Automaton + Clone>(&self, aut: A) -> Result<Vec<(Vec<u8>, u64)>> {
        let state = core::read_lock(&self.state);
        let mut found = BTreeMap::new();

        let mut persisted = state.persisted.search(aut.clone()).into_stream();
        while let Some((key, output)) = persisted.next() {
            let value = match state.buffer.status(key) {
                Some(None) => continue,
                Some(Some(value)) => value,
                None => output.value(),
            };
            found.insert(key.to_vec(), value);
        }

        let mut idx = 0;
        while let Some((key, value)) = state.buffer.entry_at(idx) {
            idx += 1;
            if let Some(value) = value {
                if core::automaton_matches(&aut, key) {
                    found.insert(key.to_vec(), value);
                }
            }
        }

        Ok(found.into_iter().collect())
    }

    /// Captures the base, the buffer and the revision together, under one lock.
    ///
    /// This is the supported way to persist a map. Restore with
    /// [`from_checkpoint`](Self::from_checkpoint).
    pub fn checkpoint(&self) -> MapCheckpoint {
        core::read_lock(&self.state).checkpoint()
    }

    /// Copies out the persisted FST bytes. They load with `fst::Map::new` as well as with
    /// this type's constructors.
    ///
    /// Superseded for consistent persistence: this call and
    /// [`buffers_snapshot`](Self::buffers_snapshot) take two separate locks, so a rebuild can
    /// land between them and lose a mutation. Use [`checkpoint`](Self::checkpoint).
    pub fn persisted_fst_as_bytes(&self) -> Vec<u8> {
        core::read_lock(&self.state).persisted.as_bytes().to_vec()
    }

    /// Copies out the mutations not yet folded into the persisted FST.
    ///
    /// Superseded for consistent persistence; see
    /// [`persisted_fst_as_bytes`](Self::persisted_fst_as_bytes). Use
    /// [`checkpoint`](Self::checkpoint).
    pub fn buffers_snapshot(&self) -> MapBufferSnapshot {
        MapBufferSnapshot::new(core::read_lock(&self.state).buffer.clone())
    }

    /// Reads the cumulative counters.
    pub fn get_metrics(&self) -> Result<FstMetricsSnapshot> {
        Ok(core::read_lock(&self.state).metrics())
    }

    /// Experiment-only structural probe. Read-locks, copies scalars, and returns.
    #[cfg(feature = "pulse")]
    #[doc(hidden)]
    pub fn pulse_stats(&self) -> crate::pulse::PulseStats {
        core::read_lock(&self.state).pulse_stats()
    }

    /// Experiment-only cumulative counters.
    #[cfg(feature = "pulse")]
    #[doc(hidden)]
    pub fn pulse_counters(&self) -> crate::pulse::PulseCounters {
        core::read_lock(&self.state).pulse_counters()
    }

    /// Read-locks the engine state for white-box tests.
    #[cfg(test)]
    pub(crate) fn core_for_test(&self) -> std::sync::RwLockReadGuard<'_, Core<CompactArenaMap>> {
        core::read_lock(&self.state)
    }
}

//! The engine shared by the set and the map.
//!
//! Two components make up the logical state:
//!
//! - a persisted, immutable `fst::raw::Fst`, and
//! - a sorted mutation buffer holding inserts and tombstones that have not been folded
//!   into the FST yet.
//!
//! Reads consult the buffer first and fall back to the FST. A rebuild merges both into a
//! fresh FST and clears the buffer.

use crate::error::Result;
use crate::map::CompactArenaMap;
use crate::metrics::{FstMetrics, FstMetricsSnapshot};
use crate::set::CompactArenaSet;
use crate::types::FstConfigOptions;
use fst::raw::{Builder, Fst};
use fst::{Automaton, IntoStreamer, Streamer};
use std::cmp::Ordering;
use std::collections::VecDeque;
use std::io::Write;
use std::sync::Arc;
use std::time::{Duration, Instant};

#[cfg(feature = "mmap")]
use memmap2::{Mmap, MmapOptions};

/// The bytes an FST was parsed from.
///
/// Cloning is cheap: the payload lives behind an `Arc`, so a stream can own its own
/// handle without copying the FST.
#[derive(Clone)]
pub(crate) enum FstBytes {
    /// Bytes built in memory or read from a caller-supplied `Vec<u8>`.
    Owned(Arc<Vec<u8>>),
    /// Bytes mapped from a file, when the `mmap` feature is enabled.
    #[cfg(feature = "mmap")]
    Mapped(Arc<Mmap>),
}

impl AsRef<[u8]> for FstBytes {
    fn as_ref(&self) -> &[u8] {
        match self {
            FstBytes::Owned(bytes) => bytes,
            #[cfg(feature = "mmap")]
            FstBytes::Mapped(mmap) => mmap,
        }
    }
}

/// What a mutation buffer must provide to be usable by [`Core`].
///
/// A set's live entries carry the value `0`, which is exactly the output an `fst::Set`
/// stores for every key, so one trait serves both container kinds.
pub(crate) trait MutationBuffer: Default + Send + Sync + 'static {
    /// `Some(Some(value))` when the buffer holds a live entry, `Some(None)` when it holds
    /// a tombstone, and `None` when it does not mention the key at all.
    fn status(&self, key: &[u8]) -> Option<Option<u64>>;

    /// Number of live entries, excluding tombstones.
    fn live_len(&self) -> usize;

    /// Number of entries including tombstones.
    fn raw_len(&self) -> usize;

    /// Drops every entry and reclaims the backing storage.
    fn clear(&mut self);

    /// The entry at `idx` in key order, tombstone included, or `None` past the end.
    fn entry_at(&self, idx: usize) -> Option<(&[u8], Option<u64>)>;

    /// Writes one entry into an FST builder. A set adds the key without an output; a map
    /// inserts the key with its value.
    fn write_entry<W: Write>(builder: &mut Builder<W>, key: &[u8], value: u64) -> fst::Result<()>;
}

/// Rebuild thresholds, with the defaults already filled in.
pub(crate) struct RebuildPolicy {
    pub(crate) adds_count: usize,
    pub(crate) dels_ratio: f32,
    pub(crate) min_interval: Option<Duration>,
}

/// What an attempted rebuild decided to do.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum RebuildOutcome {
    /// The persisted FST was merged with the buffer and replaced.
    Rebuilt,
    /// A rebuild was due but the minimum interval has not elapsed yet.
    Deferred,
    /// No threshold was crossed.
    NotNeeded,
}

/// Splits the caller's options into a policy and the two kinds of initial buffer.
pub(crate) fn resolve_options(
    options: Option<FstConfigOptions>,
) -> (
    RebuildPolicy,
    Option<CompactArenaSet>,
    Option<CompactArenaMap>,
) {
    let options = options.unwrap_or_default();
    let policy = RebuildPolicy {
        adds_count: options
            .rebuild_threshold_adds_count
            .unwrap_or(FstConfigOptions::DEFAULT_REBUILD_ADDS_COUNT),
        dels_ratio: options
            .rebuild_threshold_dels_ratio
            .unwrap_or(FstConfigOptions::DEFAULT_REBUILD_DELS_RATIO),
        min_interval: options.min_rebuild_interval_ms.map(Duration::from_millis),
    };
    (
        policy,
        options.initial_mutation_buffer,
        options.initial_map_mutation_buffer,
    )
}

/// Builds the canonical empty FST. `fst::SetBuilder` and `fst::MapBuilder` both write
/// these exact bytes for an empty container.
pub(crate) fn empty_persisted() -> Result<Fst<FstBytes>> {
    let mut bytes = Vec::new();
    Builder::new(&mut bytes)?.finish()?;
    Ok(Fst::new(FstBytes::Owned(Arc::new(bytes)))?)
}

/// Parses FST bytes held in memory.
pub(crate) fn persisted_from_vec(bytes: Vec<u8>) -> Result<Fst<FstBytes>> {
    Ok(Fst::new(FstBytes::Owned(Arc::new(bytes)))?)
}

/// Maps an FST file into memory. The file must not be modified while the container lives.
#[cfg(feature = "mmap")]
pub(crate) fn persisted_from_mmap(path: &std::path::Path) -> Result<Fst<FstBytes>> {
    let file = std::fs::File::open(path)?;
    let mmap = unsafe { MmapOptions::new().map(&file)? };
    Ok(Fst::new(FstBytes::Mapped(Arc::new(mmap)))?)
}

/// How many persisted keys a [`FstCursor`] pulls per seek.
///
/// The stream types keep no borrow of the FST between calls, so every refill re-enters
/// the FST at the last emitted key. Reading a page at a time turns that per-key cost into
/// a per-page cost while keeping memory bounded.
const CURSOR_PAGE: usize = 256;

/// A page-at-a-time forward cursor over the persisted FST.
///
/// It deliberately stores no reference to the FST: callers pass it in on each call. That
/// keeps the cursor free of self-referential state, so a stream can own one next to the
/// lock guard it reads from.
pub(crate) struct FstCursor {
    page: VecDeque<(Vec<u8>, u64)>,
    last: Option<Vec<u8>>,
    exhausted: bool,
}

impl FstCursor {
    pub(crate) fn new() -> Self {
        Self {
            page: VecDeque::new(),
            last: None,
            exhausted: false,
        }
    }

    /// Fills the page if it is empty and the FST is not exhausted.
    fn fill(&mut self, fst: &Fst<FstBytes>) {
        if !self.page.is_empty() || self.exhausted {
            return;
        }
        let bound = self.last.clone();
        let mut stream = match bound {
            Some(bound) => fst.range().gt(bound).into_stream(),
            None => fst.stream(),
        };
        for _ in 0..CURSOR_PAGE {
            match stream.next() {
                Some((key, output)) => self.page.push_back((key.to_vec(), output.value())),
                None => {
                    self.exhausted = true;
                    break;
                }
            }
        }
    }

    /// The next persisted entry without consuming it.
    pub(crate) fn peek(&mut self, fst: &Fst<FstBytes>) -> Option<(&[u8], u64)> {
        self.fill(fst);
        self.page
            .front()
            .map(|(key, value)| (key.as_slice(), *value))
    }

    /// Consumes the next persisted entry.
    pub(crate) fn pop(&mut self) -> Option<(Vec<u8>, u64)> {
        let entry = self.page.pop_front()?;
        self.last = Some(entry.0.clone());
        Some(entry)
    }
}

/// Walks `aut` over one complete key.
///
/// The `fst` crate only applies an automaton while streaming an existing FST, but buffer
/// entries are plain bytes, so the same transition logic is applied here. Returns `false`
/// as soon as the automaton says no match is reachable.
pub(crate) fn automaton_matches<A: Automaton>(aut: &A, key: &[u8]) -> bool {
    let mut state = aut.start();
    for &byte in key {
        if !aut.can_match(&state) {
            return false;
        }
        state = aut.accept(&state, byte);
    }
    match aut.accept_eof(&state) {
        Some(eof_state) => aut.is_match(&eof_state),
        None => aut.is_match(&state),
    }
}

/// Walks the merge of the persisted FST and the mutation buffer in key order, yielding
/// only live entries.
///
/// On a key collision the buffer wins; a tombstone hides the persisted key. Entries come
/// out owned, so the cursor holds no borrows between calls.
pub(crate) struct MergeCursor {
    persisted: FstCursor,
    buffer_idx: usize,
}

impl MergeCursor {
    pub(crate) fn new() -> Self {
        Self {
            persisted: FstCursor::new(),
            buffer_idx: 0,
        }
    }

    pub(crate) fn next<B: MutationBuffer>(
        &mut self,
        fst: &Fst<FstBytes>,
        buffer: &B,
    ) -> Option<(Vec<u8>, u64)> {
        loop {
            let persisted = self.persisted.peek(fst);
            let buffered = buffer.entry_at(self.buffer_idx);

            match (persisted, buffered) {
                (None, None) => return None,
                (Some(_), None) => return self.persisted.pop(),
                (None, Some((key, value))) => {
                    self.buffer_idx += 1;
                    if let Some(value) = value {
                        return Some((key.to_vec(), value));
                    }
                }
                (Some((persisted_key, _)), Some((buffer_key, buffer_value))) => {
                    match persisted_key.cmp(buffer_key) {
                        Ordering::Less => return self.persisted.pop(),
                        Ordering::Greater => {
                            self.buffer_idx += 1;
                            if let Some(value) = buffer_value {
                                return Some((buffer_key.to_vec(), value));
                            }
                        }
                        Ordering::Equal => {
                            self.buffer_idx += 1;
                            self.persisted.pop();
                            if let Some(value) = buffer_value {
                                return Some((buffer_key.to_vec(), value));
                            }
                        }
                    }
                }
            }
        }
    }
}

/// The mutable state behind one set or map.
pub(crate) struct Core<B: MutationBuffer> {
    pub(crate) persisted: Fst<FstBytes>,
    pub(crate) buffer: B,
    policy: RebuildPolicy,
    metrics: FstMetrics,
    last_rebuild: Option<Instant>,
    /// A rebuild came due while the minimum interval was still open.
    pub(crate) rebuild_overdue: bool,
    /// The buffer changed since the last rebuild, even if its net contents did not grow.
    pub(crate) buffer_touched: bool,
}

impl<B: MutationBuffer> Core<B> {
    pub(crate) fn new(persisted: Fst<FstBytes>, buffer: B, policy: RebuildPolicy) -> Self {
        let buffer_touched = buffer.live_len() > 0;
        Self {
            persisted,
            buffer,
            policy,
            metrics: FstMetrics::default(),
            last_rebuild: None,
            rebuild_overdue: false,
            buffer_touched,
        }
    }

    /// The live value for `key`: the buffer decides when it mentions the key, otherwise
    /// the persisted FST answers.
    pub(crate) fn lookup(&self, key: &[u8]) -> Option<u64> {
        match self.buffer.status(key) {
            Some(status) => status,
            None => self.persisted.get(key).map(|output| output.value()),
        }
    }

    /// Whether `key` is live.
    pub(crate) fn contains(&self, key: &[u8]) -> bool {
        match self.buffer.status(key) {
            Some(status) => status.is_some(),
            None => self.persisted.contains_key(key),
        }
    }

    pub(crate) fn metrics(&self) -> FstMetricsSnapshot {
        self.metrics.snapshot()
    }

    /// Runs a rebuild if a threshold is crossed, or unconditionally when `force` is set.
    ///
    /// A configured minimum interval still applies to a forced rebuild: inside the window
    /// it is deferred and retried on the next attempt.
    pub(crate) fn rebuild_if_due(&mut self, force: bool) -> Result<RebuildOutcome> {
        let persisted_len = self.persisted.len();
        let live = self.buffer.live_len();
        let tombstones = self.buffer.raw_len() - live;

        let adds_due = live >= self.policy.adds_count;
        let deletes_due = persisted_len > 0
            && tombstones > 0
            && (tombstones as f32 / persisted_len as f32) >= self.policy.dels_ratio;

        if !(adds_due || deletes_due || self.rebuild_overdue || force) {
            return Ok(RebuildOutcome::NotNeeded);
        }

        if let Some(min_interval) = self.policy.min_interval {
            if let Some(last) = self.last_rebuild {
                if last.elapsed() < min_interval {
                    self.rebuild_overdue = true;
                    return Ok(RebuildOutcome::Deferred);
                }
            }
        }

        self.rebuild_overdue = false;
        self.metrics.begin_rebuild(persisted_len, live, tombstones);

        let started = Instant::now();
        self.rebuild()?;
        self.metrics
            .end_rebuild(started.elapsed().as_micros() as u64);
        self.last_rebuild = Some(Instant::now());

        Ok(RebuildOutcome::Rebuilt)
    }

    fn rebuild(&mut self) -> Result<()> {
        let mut bytes = Vec::new();
        {
            let mut builder = Builder::new(&mut bytes)?;
            let mut cursor = MergeCursor::new();
            while let Some((key, value)) = cursor.next(&self.persisted, &self.buffer) {
                B::write_entry(&mut builder, &key, value)?;
            }
            builder.finish()?;
        }

        self.persisted = Fst::new(FstBytes::Owned(Arc::new(bytes)))?;
        self.buffer.clear();
        self.buffer_touched = false;
        Ok(())
    }
}

/// Reads a lock without panicking on poisoning. Our mutations leave the state consistent,
/// so recovering the guard is safe.
pub(crate) fn read_lock<T>(lock: &std::sync::RwLock<T>) -> std::sync::RwLockReadGuard<'_, T> {
    lock.read().unwrap_or_else(|poisoned| poisoned.into_inner())
}

/// Acquires a write lock without panicking on poisoning.
pub(crate) fn write_lock<T>(lock: &std::sync::RwLock<T>) -> std::sync::RwLockWriteGuard<'_, T> {
    lock.write()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

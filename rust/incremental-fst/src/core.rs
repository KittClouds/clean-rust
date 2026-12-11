//! The engine shared by the set and the map.
//!
//! # The base-relative buffer
//!
//! The logical state is the persisted FST as amended by the mutation buffer. The buffer is
//! kept *base-relative*: it records only where the logical state differs from the persisted
//! FST.
//!
//! | buffer entry | meaning |
//! |---|---|
//! | `Some(Some(v))` | the key is live with value `v`, and the persisted FST does not hold `(key, v)` |
//! | `Some(None)`    | the key is absent, and the persisted FST holds it (a tombstone) |
//! | no entry        | the logical state equals the persisted FST |
//!
//! Each mutation plans the smallest change that realises its request. A no-op plans nothing,
//! and a change that restores the persisted state removes its entry. Engine mutations
//! therefore keep the buffer minimal. A buffer restored from outside may be redundant; every
//! operation remains correct for it, it just carries more entries than necessary.
//!
//! # Atomicity
//!
//! A mutation takes full effect or none of it does. The buffer change is applied first, then
//! the rebuild threshold is checked. If the rebuild fails, the buffer change is undone. Undo
//! restores the previous span record and gives back any arena bytes the apply appended. Undo
//! never allocates, so it cannot fail.

use crate::checkpoint::Checkpoint;
use crate::error::{ArenaLimit, Result};
use crate::map::CompactArenaMap;
use crate::metrics::{FstMetrics, FstMetricsSnapshot};
use crate::set::CompactArenaSet;
use crate::types::{FstChangeType, FstConfigOptions};
use fst::raw::{Builder, Fst};
use fst::{Automaton, IntoStreamer, Streamer};
use std::cmp::Ordering;
use std::collections::{BTreeMap, VecDeque};
use std::io::Write;
use std::sync::Arc;
use std::time::{Duration, Instant};

#[cfg(feature = "mmap")]
use memmap2::{Mmap, MmapOptions};

/// Largest arena length the `u32` offsets in span records can address.
pub(crate) const ARENA_LIMIT: usize = u32::MAX as usize;

/// Dead arena bytes are reclaimed only once the arena is at least this long.
pub(crate) const COMPACT_MIN_BYTES: usize = 4096;

/// When dead arena bytes are reclaimed. The engine uses [`CompactionRule::PRODUCTION`]; the
/// `pulse` feature can substitute another rule for experiments.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct CompactionRule {
    /// The arena must be at least this many bytes long.
    pub(crate) min_bytes: usize,
    /// Dead bytes must satisfy `dead * dead_den > len * dead_num`.
    pub(crate) dead_num: usize,
    pub(crate) dead_den: usize,
}

impl CompactionRule {
    pub(crate) const PRODUCTION: Self = Self {
        min_bytes: COMPACT_MIN_BYTES,
        dead_num: 1,
        dead_den: 2,
    };

    pub(crate) fn is_due(&self, len: usize, dead: usize) -> bool {
        len >= self.min_bytes
            && dead.saturating_mul(self.dead_den) > len.saturating_mul(self.dead_num)
    }
}

/// The arena length the next append must stay within.
///
/// Production always answers [`ARENA_LIMIT`]. A test can lower the answer on its own thread, so
/// the refusal path is reachable with a small arena.
pub(crate) fn arena_limit() -> usize {
    #[cfg(test)]
    {
        if let Some(limit) = ARENA_LIMIT_OVERRIDE.with(|cell| cell.get()) {
            return limit;
        }
    }
    ARENA_LIMIT
}

/// Checks that an arena of `start` bytes can take `len` more, and returns the new length.
///
/// Checked arithmetic means no input wraps. A refusal reports the length it would have needed,
/// saturated at `usize::MAX`, together with the limit it was checked against.
pub(crate) fn admit_append(
    start: usize,
    len: usize,
    limit: usize,
) -> std::result::Result<usize, ArenaLimit> {
    start
        .checked_add(len)
        .filter(|end| *end <= limit)
        .ok_or(ArenaLimit {
            requested: start.saturating_add(len),
            limit,
        })
}

/// The bytes an FST was parsed from.
///
/// Cloning is cheap: the payload lives behind an `Arc`, so a stream or a checkpoint can hold
/// its own handle without copying the FST.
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

/// What the engine needs from a mutation buffer.
///
/// A set's live entries carry the value `0`, which is exactly the output an `fst::Set`
/// stores for every key, so one trait serves both container kinds.
pub(crate) trait MutationBuffer: Default + Clone + Send + Sync + 'static {
    /// What [`apply`](Self::apply) returns so that [`undo`](Self::undo) can restore the entry.
    /// It is a span record, not key bytes, so restoring it never grows the arena.
    type Prior: Copy;

    /// `Some(Some(value))` when the buffer holds a live entry, `Some(None)` when it holds
    /// a tombstone, and `None` when it does not mention the key at all.
    fn status(&self, key: &[u8]) -> Option<Option<u64>>;

    /// Number of live entries, excluding tombstones.
    fn live_len(&self) -> usize;

    /// Number of entries including tombstones.
    fn raw_len(&self) -> usize;

    /// Bytes in the arena, live or dead. A bulk call uses it to predict where its appends land.
    fn arena_len(&self) -> usize;

    /// Drops every entry and reclaims the backing storage.
    fn clear(&mut self);

    /// The entry at `idx` in key order, tombstone included, or `None` past the end.
    fn entry_at(&self, idx: usize) -> Option<(&[u8], Option<u64>)>;

    /// Writes one entry into an FST builder. A set adds the key without an output; a map
    /// inserts the key with its value.
    fn write_entry<W: Write>(builder: &mut Builder<W>, key: &[u8], value: u64) -> fst::Result<()>;

    /// Sets the entry for `key` to `target`: `Some(Some(v))` live, `Some(None)` tombstone,
    /// `None` removes the entry altogether. Returns the entry's previous record.
    ///
    /// Fails only if a new key would push the arena past `u32` addressing, and then nothing
    /// has changed.
    fn apply(
        &mut self,
        key: &[u8],
        target: Option<Option<u64>>,
    ) -> std::result::Result<Self::Prior, ArenaLimit>;

    /// Restores the entry recorded by [`apply`](Self::apply). Never allocates.
    fn undo(&mut self, key: &[u8], prior: Self::Prior);

    /// Appends an entry after every entry pushed so far, for building a buffer in key order.
    ///
    /// Keys must arrive in strictly increasing byte order. `state` is `Some(value)` for a live
    /// entry and `None` for a tombstone. Fails only if the arena would pass `u32` addressing.
    fn push_entry(&mut self, key: &[u8], state: Option<u64>)
        -> std::result::Result<(), ArenaLimit>;

    /// Reclaims dead arena bytes when `rule` says they dominate. Returns `true` if it did.
    fn compact(&mut self, rule: &CompactionRule) -> bool;

    /// Read-only structural probe of the arena. Experiment-only.
    #[cfg(feature = "pulse")]
    fn pulse_arena(&self) -> crate::pulse::ArenaProbe;
}

/// Rebuild thresholds, with the defaults already filled in.
pub(crate) struct RebuildPolicy {
    pub(crate) adds_count: usize,
    pub(crate) dels_ratio: f32,
    pub(crate) min_interval: Option<Duration>,
    pub(crate) compaction: CompactionRule,
    #[cfg(feature = "pulse")]
    pub(crate) proportional_adds: Option<crate::pulse::ProportionalAdds>,
}

impl RebuildPolicy {
    /// The live-entry count at which additions are due, given the persisted key count.
    pub(crate) fn adds_threshold(&self, persisted_keys: usize) -> usize {
        #[cfg(feature = "pulse")]
        {
            if let Some(proportional) = self.proportional_adds {
                return proportional.threshold(persisted_keys);
            }
        }
        let _ = persisted_keys;
        self.adds_count
    }
}

/// The buffer that results from applying `changes` to `buffer`, built in one pass over both.
///
/// `changes` holds the target each key takes, as [`MutationBuffer::apply`] would set it. The
/// result is a new buffer, so `buffer` is untouched when this returns an error.
fn merged_buffer<B: MutationBuffer>(
    buffer: &B,
    changes: &BTreeMap<Vec<u8>, Option<Option<u64>>>,
) -> std::result::Result<B, ArenaLimit> {
    let pending: Vec<(&[u8], Option<Option<u64>>)> = changes
        .iter()
        .map(|(key, target)| (key.as_slice(), *target))
        .collect();
    let mut merged = B::default();
    let mut next = 0;
    let mut idx = 0;
    while let Some((key, state)) = buffer.entry_at(idx) {
        idx += 1;
        while next < pending.len() && pending[next].0 < key {
            if let Some(target) = pending[next].1 {
                merged.push_entry(pending[next].0, target)?;
            }
            next += 1;
        }
        if next < pending.len() && pending[next].0 == key {
            if let Some(target) = pending[next].1 {
                merged.push_entry(key, target)?;
            }
            next += 1;
        } else {
            merged.push_entry(key, state)?;
        }
    }
    for &(key, target) in &pending[next..] {
        if let Some(target) = target {
            merged.push_entry(key, target)?;
        }
    }
    Ok(merged)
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

/// What a mutation decided to do before touching the buffer.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Plan {
    /// The logical state already matches the request.
    NoChange,
    /// Store this target in the buffer; see [`MutationBuffer::apply`].
    Apply(Option<Option<u64>>),
}

/// The observable outcome of a committed or refused mutation.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Applied {
    NoChange,
    Buffered,
    Rebuilt,
}

pub(crate) fn change_type(applied: Applied) -> FstChangeType {
    match applied {
        Applied::NoChange => FstChangeType::NoChange,
        Applied::Buffered => FstChangeType::BuffersModified,
        Applied::Rebuilt => FstChangeType::FstRebuilt,
    }
}

/// Splits the caller's options into a policy and the two kinds of initial buffer.
///
/// Rejects values that cannot describe a rebuild policy, so no container is created with them.
pub(crate) fn resolve_options(
    options: Option<FstConfigOptions>,
) -> Result<(
    RebuildPolicy,
    Option<CompactArenaSet>,
    Option<CompactArenaMap>,
)> {
    let options = options.unwrap_or_default();
    validate_options(&options)?;
    let policy = RebuildPolicy {
        adds_count: options
            .rebuild_threshold_adds_count
            .unwrap_or(FstConfigOptions::DEFAULT_REBUILD_ADDS_COUNT),
        dels_ratio: options
            .rebuild_threshold_dels_ratio
            .unwrap_or(FstConfigOptions::DEFAULT_REBUILD_DELS_RATIO),
        min_interval: options.min_rebuild_interval_ms.map(Duration::from_millis),
        compaction: policy_compaction(&options),
        #[cfg(feature = "pulse")]
        proportional_adds: options.pulse_proportional_adds,
    };
    Ok((
        policy,
        options.initial_mutation_buffer,
        options.initial_map_mutation_buffer,
    ))
}

/// A deletion ratio must be finite and non-negative. A value above 1 is allowed: it makes the
/// deletion trigger unreachable, which callers use to disable it. An additions threshold of
/// zero would rebuild on every change, so it must be at least 1.
fn validate_options(options: &FstConfigOptions) -> Result<()> {
    if let Some(ratio) = options.rebuild_threshold_dels_ratio {
        if !ratio.is_finite() || ratio < 0.0 {
            return Err(crate::error::IncrementalFstError::InvalidConfig(
                "rebuild_dels_ratio must be finite and non-negative",
            ));
        }
    }
    if options.rebuild_threshold_adds_count == Some(0) {
        return Err(crate::error::IncrementalFstError::InvalidConfig(
            "rebuild_adds_count must be at least 1",
        ));
    }
    Ok(())
}

/// The compaction rule for these options: production unless the `pulse` feature overrides it.
fn policy_compaction(options: &FstConfigOptions) -> CompactionRule {
    #[cfg(feature = "pulse")]
    {
        if let Some(rule) = options.pulse_compaction {
            return rule;
        }
    }
    let _ = options;
    CompactionRule::PRODUCTION
}

/// Builds the canonical empty FST. `fst::SetBuilder` and `fst::MapBuilder` both write
/// these exact bytes for an empty container.
pub(crate) fn empty_persisted() -> Result<Fst<FstBytes>> {
    let mut bytes = Vec::new();
    Builder::new(&mut bytes)?.finish()?;
    Ok(Fst::new(FstBytes::Owned(Arc::new(bytes)))?)
}

/// Parses FST bytes held in memory. Only the FST header is checked.
pub(crate) fn persisted_from_vec(bytes: Vec<u8>) -> Result<Fst<FstBytes>> {
    Ok(Fst::new(FstBytes::Owned(Arc::new(bytes)))?)
}

/// Maps an FST file into memory.
///
/// # Safety
///
/// The caller must guarantee that the file is not modified, truncated or replaced while any
/// mapping made here is alive. Changing a mapped file underneath a live mapping is undefined
/// behaviour; the crate cannot enforce this, so the guarantee is the caller's to uphold.
#[cfg(feature = "mmap")]
pub(crate) unsafe fn persisted_from_mmap(path: &std::path::Path) -> Result<Fst<FstBytes>> {
    let file = std::fs::File::open(path)?;
    // SAFETY: the caller upholds the no-modification guarantee documented above.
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
/// It stores no reference to the FST: callers pass it in on each call. That keeps the cursor
/// free of self-referential state.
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

/// Verifies the invariants an arena must hold before the engine may read it.
///
/// Each span is `(start, len, tombstone)`. Returns the number of arena bytes the spans
/// reference. Keys must be strictly increasing, every span must lie inside the arena, no two
/// non-empty spans may overlap, and the live count must match.
#[cfg(feature = "serde")]
pub(crate) fn check_arena(data: &[u8], spans: &[(u32, u32, bool)], live: usize) -> Result<usize> {
    fn malformed(reason: &'static str) -> crate::error::IncrementalFstError {
        crate::error::IncrementalFstError::MalformedBuffer(reason)
    }

    if data.len() > ARENA_LIMIT {
        return Err(malformed("arena is longer than u32 addressing allows"));
    }

    let mut referenced = 0usize;
    let mut live_seen = 0usize;
    let mut ranges: Vec<(usize, usize)> = Vec::with_capacity(spans.len());
    let mut previous: Option<&[u8]> = None;

    for &(start, len, tombstone) in spans {
        let start = start as usize;
        let end = start
            .checked_add(len as usize)
            .filter(|end| *end <= data.len())
            .ok_or_else(|| malformed("span points outside the arena"))?;
        let key = &data[start..end];
        if let Some(prev) = previous {
            if prev >= key {
                return Err(malformed("spans are not strictly sorted by key"));
            }
        }
        previous = Some(key);
        if len > 0 {
            ranges.push((start, end));
        }
        referenced += len as usize;
        if !tombstone {
            live_seen += 1;
        }
    }

    ranges.sort_unstable();
    for pair in ranges.windows(2) {
        if pair[1].0 < pair[0].1 {
            return Err(malformed("spans overlap in the arena"));
        }
    }
    if live_seen != live {
        return Err(malformed("live count disagrees with the spans"));
    }
    Ok(referenced)
}

/// The mutable state behind one set or map.
pub(crate) struct Core<B: MutationBuffer> {
    pub(crate) persisted: Fst<FstBytes>,
    pub(crate) buffer: B,
    policy: RebuildPolicy,
    metrics: FstMetrics,
    last_rebuild: Option<Instant>,
    /// A rebuild came due and has not run yet: it was deferred by the minimum interval, or
    /// it failed and will be retried.
    pub(crate) rebuild_overdue: bool,
    /// The buffer changed since the last rebuild, even if its net contents did not grow.
    pub(crate) buffer_touched: bool,
    /// Increments on every successful rebuild.
    pub(crate) generation: u64,
    /// Strictly increases with every change to the buffer or the persisted FST.
    pub(crate) revision: u64,
    /// Experiment-only counters. See the `pulse` feature.
    #[cfg(feature = "pulse")]
    pub(crate) pulse: crate::pulse::PulseCounters,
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
            generation: 0,
            revision: 0,
            #[cfg(feature = "pulse")]
            pulse: crate::pulse::PulseCounters::default(),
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

    /// The number of live keys, computed from the base count and the buffer alone.
    ///
    /// Each buffer entry adjusts the base count only when it changes whether its key is
    /// live, so this costs one base probe per buffer entry and allocates nothing.
    pub(crate) fn live_count(&self) -> usize {
        let mut added = 0usize;
        let mut removed = 0usize;
        let mut idx = 0;
        while let Some((key, value)) = self.buffer.entry_at(idx) {
            idx += 1;
            match (value.is_some(), self.persisted.contains_key(key)) {
                (true, false) => added += 1,
                (false, true) => removed += 1,
                _ => {}
            }
        }
        // Every removed key is a distinct key of the base, so this never underflows.
        self.persisted.len() + added - removed
    }

    /// Captures the base, the buffer, and the revision together. The caller holds the lock,
    /// so no rebuild can land between the parts.
    pub(crate) fn checkpoint(&self) -> Checkpoint<B> {
        Checkpoint::new(
            self.generation,
            self.revision,
            self.persisted.clone(),
            self.buffer.clone(),
        )
    }

    pub(crate) fn metrics(&self) -> FstMetricsSnapshot {
        self.metrics.snapshot()
    }

    /// The persisted FST's value for `key`. Counts as a base lookup.
    fn base_lookup(&mut self, key: &[u8]) -> Option<u64> {
        self.metrics.counters.base_lookups += 1;
        self.persisted.get(key).map(|output| output.value())
    }

    /// Plans an insert of `key` with `value`.
    pub(crate) fn plan_insert(&mut self, key: &[u8], value: u64) -> Plan {
        let buffered = self.buffer.status(key);
        self.plan_insert_from(key, value, buffered)
    }

    /// Plans an insert of `key` with `value`, given the buffer status the key has at this point
    /// of the call. Bulk calls pass their pending status; single mutations pass the buffer's.
    fn plan_insert_from(&mut self, key: &[u8], value: u64, buffered: Option<Option<u64>>) -> Plan {
        if buffered == Some(Some(value)) {
            return Plan::NoChange;
        }
        let base = self.base_lookup(key);
        let logical = match buffered {
            Some(state) => state,
            None => base,
        };
        if logical == Some(value) {
            return Plan::NoChange;
        }
        if base == Some(value) {
            // The base already holds exactly this entry: cancel the pending change.
            Plan::Apply(None)
        } else {
            Plan::Apply(Some(Some(value)))
        }
    }

    /// Plans a removal of `key`.
    pub(crate) fn plan_remove(&mut self, key: &[u8]) -> Plan {
        match self.buffer.status(key) {
            Some(None) => Plan::NoChange,
            Some(Some(_)) => {
                if self.base_lookup(key).is_some() {
                    Plan::Apply(Some(None))
                } else {
                    Plan::Apply(None)
                }
            }
            None => {
                if self.base_lookup(key).is_some() {
                    Plan::Apply(Some(None))
                } else {
                    Plan::NoChange
                }
            }
        }
    }

    /// Applies one planned mutation, runs the threshold check, and commits or rolls back.
    pub(crate) fn mutate(&mut self, key: &[u8], plan: Plan) -> Result<Applied> {
        let target = match plan {
            Plan::NoChange => {
                self.metrics.counters.noop_mutations += 1;
                return Ok(Applied::NoChange);
            }
            Plan::Apply(target) => target,
        };

        let prior = self.buffer.apply(key, target)?;
        match self.rebuild_if_due(false) {
            Ok(outcome) => {
                self.note_committed(1, usize::from(target.is_none()));
                if self.compact_buffer() {
                    self.metrics.counters.compactions += 1;
                }
                Ok(match outcome {
                    RebuildOutcome::Rebuilt => Applied::Rebuilt,
                    RebuildOutcome::Deferred | RebuildOutcome::NotNeeded => Applied::Buffered,
                })
            }
            Err(err) => {
                self.buffer.undo(key, prior);
                Err(err)
            }
        }
    }

    /// Applies many inserts under one caller-held lock, without rebuilding.
    ///
    /// All of them take effect or none do. Every key is planned first, against the buffer as
    /// this call has changed it so far, and the buffer is rewritten once at the end, so a
    /// refusal leaves it untouched. Returns whether the buffer changed.
    pub(crate) fn bulk_insert<K, I>(&mut self, entries: I) -> Result<bool>
    where
        K: AsRef<[u8]>,
        I: IntoIterator<Item = (K, u64)>,
    {
        // This call's changes, in the form `MutationBuffer::apply` takes. Planning reads the
        // buffer through this map, so a later key sees an earlier one exactly as sequential
        // application would. Shifting each change into the sorted buffer one at a time costs
        // time proportional to the buffer's length for every key, so the buffer is instead
        // rewritten once, here.
        let mut changes: BTreeMap<Vec<u8>, Option<Option<u64>>> = BTreeMap::new();
        let arena_start = self.buffer.arena_len();
        let mut appended = 0usize;
        let mut noops = 0usize;
        let mut applied = 0usize;
        let mut cancelled = 0usize;

        for (key, value) in entries {
            let key: &[u8] = key.as_ref();
            let buffered = match changes.get(key) {
                Some(target) => *target,
                None => self.buffer.status(key),
            };
            match self.plan_insert_from(key, value, buffered) {
                Plan::NoChange => noops += 1,
                Plan::Apply(target) => {
                    // A per-key insert appends the key's bytes when the buffer does not yet hold
                    // the key. Replaying those appends here refuses at the same key, with the same
                    // error, before any change is made.
                    if buffered.is_none() && target.is_some() {
                        admit_append(arena_start + appended, key.len(), arena_limit())?;
                        appended += key.len();
                    }
                    applied += 1;
                    cancelled += usize::from(target.is_none());
                    changes.insert(key.to_vec(), target);
                }
            }
        }

        if applied == 0 {
            self.metrics.counters.noop_mutations += noops;
            return Ok(false);
        }
        let merged = merged_buffer(&self.buffer, &changes)?;
        self.metrics.counters.noop_mutations += noops;
        self.buffer = merged;
        self.note_committed(applied, cancelled);
        if self.compact_buffer() {
            self.metrics.counters.compactions += 1;
        }
        Ok(true)
    }

    /// Compacts the arena under the policy's rule. Records the compaction when the `pulse`
    /// instrument is compiled in.
    fn compact_buffer(&mut self) -> bool {
        #[cfg(feature = "pulse")]
        let before = self.buffer.pulse_arena();
        let compacted = self.buffer.compact(&self.policy.compaction);
        #[cfg(feature = "pulse")]
        {
            if compacted {
                self.pulse.record_compaction(before);
            }
        }
        compacted
    }

    fn note_committed(&mut self, changed: usize, cancelled: usize) {
        self.buffer_touched = true;
        self.revision += 1;
        self.metrics.counters.logical_mutations += changed;
        self.metrics.counters.cancelled_entries += cancelled;
    }

    /// Runs a rebuild if a threshold is crossed, or unconditionally when `force` is set.
    ///
    /// A configured minimum interval still applies to a forced rebuild: inside the window
    /// it is deferred and retried on the next attempt. A failed rebuild leaves the persisted
    /// FST and the buffer as they were, and the rebuild stays due.
    pub(crate) fn rebuild_if_due(&mut self, force: bool) -> Result<RebuildOutcome> {
        let persisted_len = self.persisted.len();
        let live = self.buffer.live_len();
        let tombstones = self.buffer.raw_len() - live;

        let adds_due = live >= self.policy.adds_threshold(persisted_len);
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

        #[cfg(feature = "pulse")]
        {
            let trigger = crate::pulse::RebuildTrigger {
                forced: force,
                adds: adds_due,
                deletes: deletes_due,
                overdue: self.rebuild_overdue,
            };
            self.pulse.record_attempt(
                trigger,
                persisted_len,
                self.persisted.as_bytes().len(),
                live,
                tombstones,
                self.buffer.pulse_arena(),
            );
        }
        let started = Instant::now();
        match self.rebuild() {
            Ok(()) => {
                self.rebuild_overdue = false;
                #[cfg(feature = "pulse")]
                {
                    self.pulse.record_outcome(true, self.persisted.as_bytes().len());
                }
                let micros = started.elapsed().as_micros() as u64;
                self.metrics
                    .record_rebuild(persisted_len, live, tombstones, micros);
                self.last_rebuild = Some(Instant::now());
                Ok(RebuildOutcome::Rebuilt)
            }
            Err(err) => {
                self.rebuild_overdue = true;
                #[cfg(feature = "pulse")]
                {
                    self.pulse.record_outcome(false, self.persisted.as_bytes().len());
                }
                self.metrics.counters.failed_rebuilds += 1;
                Err(err)
            }
        }
    }

    fn rebuild(&mut self) -> Result<()> {
        injected_failure()?;

        let mut bytes = Vec::new();
        {
            let mut builder = Builder::new(&mut bytes)?;
            let mut cursor = MergeCursor::new();
            while let Some((key, value)) = cursor.next(&self.persisted, &self.buffer) {
                B::write_entry(&mut builder, &key, value)?;
            }
            builder.finish()?;
        }

        // Everything fallible has happened; only infallible state changes follow.
        self.persisted = persisted_from_vec(bytes)?;
        self.buffer.clear();
        self.buffer_touched = false;
        self.generation += 1;
        self.revision += 1;
        Ok(())
    }
}

#[cfg(any(test, feature = "pulse"))]
thread_local! {
    /// Number of upcoming rebuilds to fail, for rollback tests. Thread-local so parallel
    /// tests cannot affect each other.
    pub(crate) static FAIL_REBUILDS: std::cell::Cell<usize> = const { std::cell::Cell::new(0) };
}

#[cfg(test)]
thread_local! {
    /// Arena length limit for tests, or `None` for the production limit. Thread-local, as
    /// [`FAIL_REBUILDS`] is.
    pub(crate) static ARENA_LIMIT_OVERRIDE: std::cell::Cell<Option<usize>> = const { std::cell::Cell::new(None) };
}

/// Fails the current rebuild when a test has asked for one.
fn injected_failure() -> Result<()> {
    #[cfg(any(test, feature = "pulse"))]
    {
        let fail = FAIL_REBUILDS.with(|cell| {
            let remaining = cell.get();
            if remaining > 0 {
                cell.set(remaining - 1);
                true
            } else {
                false
            }
        });
        if fail {
            return Err(crate::error::IncrementalFstError::Io(std::io::Error::other(
                "injected rebuild failure",
            )));
        }
    }
    Ok(())
}

/// Reads a lock without panicking on poisoning. A panic inside a mutation can leave a buffer
/// change in place. The no-change guarantee covers returned errors only (FFQ-03: reproduced
/// with damaged bases, which decision D-03 excludes from qualified use).
pub(crate) fn read_lock<T>(lock: &std::sync::RwLock<T>) -> std::sync::RwLockReadGuard<'_, T> {
    lock.read().unwrap_or_else(|poisoned| poisoned.into_inner())
}

/// Acquires a write lock without panicking on poisoning.
pub(crate) fn write_lock<T>(lock: &std::sync::RwLock<T>) -> std::sync::RwLockWriteGuard<'_, T> {
    lock.write()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

//! Experiment-only instrumentation and policy knobs for the Chrysalis Pulse campaign
//! (`LEXICON-CHRYSALIS-PULSE-V01`, workspace `experiments/chrysalis-pulse-v01/`).
//!
//! This module exists only with the `pulse` cargo feature, which is off by default. A container
//! built without the feature is byte-for-byte the production engine, and no item here is part of
//! the production contract. Every public item is `#[doc(hidden)]`.
//!
//! Probes are read-only and O(1). Counters are updated only where the engine already decides
//! something, so they cannot change which rebuild or compaction happens.

use crate::core::{Core, MutationBuffer};

/// Proportional additions threshold: `clamp(persisted_keys * num / den, min, max)`, with the
/// multiplication checked. Evaluated against the persisted key count at each threshold check.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct ProportionalAdds {
    pub(crate) num: usize,
    pub(crate) den: usize,
    pub(crate) min: usize,
    pub(crate) max: usize,
}

impl ProportionalAdds {
    pub(crate) fn threshold(&self, persisted_keys: usize) -> usize {
        let scaled = persisted_keys
            .checked_mul(self.num)
            .map_or(usize::MAX, |product| product / self.den);
        scaled.clamp(self.min, self.max)
    }
}

/// Which rebuild condition or conditions an attempt satisfied. The conditions are evaluated
/// independently, so `adds` and `deletes` may both be set.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
#[non_exhaustive]
#[doc(hidden)]
pub struct RebuildTrigger {
    pub forced: bool,
    pub adds: bool,
    pub deletes: bool,
    pub overdue: bool,
}

/// The inputs an attempted rebuild consumed, recorded before the attempt runs.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
#[non_exhaustive]
#[doc(hidden)]
pub struct RebuildInputs {
    /// Persisted key count before the rebuild.
    pub persisted_keys: usize,
    /// Persisted FST byte length before the rebuild.
    pub persisted_bytes_before: usize,
    /// Live buffer entries (after the triggering mutation was applied).
    pub live: usize,
    /// Tombstoned buffer entries (after the triggering mutation was applied).
    pub tombstones: usize,
    /// Arena length before the rebuild cleared it.
    pub arena_len: usize,
    /// Referenced arena bytes before the rebuild cleared it.
    pub arena_referenced: usize,
    /// Whether the attempt completed.
    pub succeeded: bool,
    /// Persisted FST byte length after the attempt (unchanged when it failed).
    pub persisted_bytes_after: usize,
    pub trigger: RebuildTrigger,
}

/// Cumulative experiment counters. Every field is a running total since construction.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
#[non_exhaustive]
#[doc(hidden)]
pub struct PulseCounters {
    /// Rebuild attempts that passed the minimum-interval gate. A failed attempt counts here.
    pub rebuild_attempts: usize,
    pub trigger_forced: usize,
    pub trigger_adds: usize,
    pub trigger_deletes: usize,
    pub trigger_overdue: usize,
    /// Compactions that ran (the same events as `FstMetricsSnapshot::compactions`).
    pub compactions: usize,
    /// Referenced bytes copied by compaction.
    pub compact_bytes_copied: usize,
    /// Dead bytes given back by compaction.
    pub compact_bytes_reclaimed: usize,
    /// The most recent rebuild attempt.
    pub last_rebuild: Option<RebuildInputs>,
}

impl PulseCounters {
    pub(crate) fn record_attempt(
        &mut self,
        trigger: RebuildTrigger,
        persisted_keys: usize,
        persisted_bytes: usize,
        live: usize,
        tombstones: usize,
        arena: ArenaProbe,
    ) {
        self.rebuild_attempts += 1;
        self.trigger_forced += usize::from(trigger.forced);
        self.trigger_adds += usize::from(trigger.adds);
        self.trigger_deletes += usize::from(trigger.deletes);
        self.trigger_overdue += usize::from(trigger.overdue);
        self.last_rebuild = Some(RebuildInputs {
            persisted_keys,
            persisted_bytes_before: persisted_bytes,
            live,
            tombstones,
            arena_len: arena.len,
            arena_referenced: arena.referenced,
            succeeded: false,
            persisted_bytes_after: persisted_bytes,
            trigger,
        });
    }

    pub(crate) fn record_outcome(&mut self, succeeded: bool, persisted_bytes_after: usize) {
        if let Some(last) = self.last_rebuild.as_mut() {
            last.succeeded = succeeded;
            last.persisted_bytes_after = persisted_bytes_after;
        }
    }

    pub(crate) fn record_compaction(&mut self, before: ArenaProbe) {
        self.compactions += 1;
        self.compact_bytes_copied += before.referenced;
        self.compact_bytes_reclaimed += before.len.saturating_sub(before.referenced);
    }
}

/// Structural view of a mutable arena.
///
/// `len` is the arena length. `referenced` is the sum of span lengths, tombstones included, so
/// `len - referenced` is the dead bytes that no span names. `data_capacity` and `span_capacity`
/// are allocated capacities, which undo and clear do not release.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
#[non_exhaustive]
#[doc(hidden)]
pub struct ArenaProbe {
    pub len: usize,
    pub referenced: usize,
    pub data_capacity: usize,
    pub span_count: usize,
    pub span_capacity: usize,
}

/// Structural view of one container at a point in time.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
#[non_exhaustive]
#[doc(hidden)]
pub struct PulseStats {
    pub persisted_keys: usize,
    pub persisted_bytes: usize,
    pub buffer_live: usize,
    pub buffer_raw: usize,
    pub arena: ArenaProbe,
    pub generation: u64,
    pub revision: u64,
    pub rebuild_overdue: bool,
    pub buffer_touched: bool,
}

/// Makes the next `count` rebuilds on the calling thread fail. The failed rebuild rolls its
/// mutation back, exactly as an injected failure does under test.
#[doc(hidden)]
pub fn fail_next_rebuilds(count: usize) {
    crate::core::FAIL_REBUILDS.with(|cell| cell.set(count));
}

impl<B: MutationBuffer> Core<B> {
    pub(crate) fn pulse_stats(&self) -> PulseStats {
        PulseStats {
            persisted_keys: self.persisted.len(),
            persisted_bytes: self.persisted.as_bytes().len(),
            buffer_live: self.buffer.live_len(),
            buffer_raw: self.buffer.raw_len(),
            arena: self.buffer.pulse_arena(),
            generation: self.generation,
            revision: self.revision,
            rebuild_overdue: self.rebuild_overdue,
            buffer_touched: self.buffer_touched,
        }
    }

    pub(crate) fn pulse_counters(&self) -> PulseCounters {
        self.pulse
    }
}

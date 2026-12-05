/// Cumulative counters for one set or map.
///
/// Every field is a running total over the lifetime of the instance, not a rate. The
/// rebuild sums are recorded only for rebuilds that completed, so dividing a sum by
/// `num_rebuilds` gives a true per-rebuild average.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
#[non_exhaustive]
pub struct FstMetricsSnapshot {
    /// Number of rebuilds completed.
    pub num_rebuilds: usize,
    /// Sum of live buffer entries observed at the start of each completed rebuild.
    pub add_buffer_items_at_rebuild_sum: usize,
    /// Sum of tombstoned buffer entries observed at the start of each completed rebuild.
    pub del_buffer_items_at_rebuild_sum: usize,
    /// Total wall time spent in completed rebuilds, in microseconds.
    pub rebuild_duration_micros_sum: u64,
    /// Sum of persisted key counts observed at the start of each completed rebuild.
    pub persisted_keys_at_rebuild_sum: usize,
    /// Rebuilds that failed. Each failure rolled its mutation back.
    pub failed_rebuilds: usize,
    /// Buffer entries written by committed mutations, counting each key of a bulk call.
    pub logical_mutations: usize,
    /// Mutations that found the logical state already in place and wrote nothing.
    pub noop_mutations: usize,
    /// Pending buffer entries removed because the base again matched the request.
    pub cancelled_entries: usize,
    /// Probes of the persisted FST made while planning mutations.
    pub base_lookups: usize,
    /// Arena compactions that reclaimed dead key bytes.
    pub compactions: usize,
}

/// The live counters kept inside the lock.
#[derive(Debug, Clone, Copy, Default)]
pub(crate) struct FstMetrics {
    pub(crate) counters: FstMetricsSnapshot,
}

impl FstMetrics {
    /// Records one completed rebuild and the buffer state it consumed.
    pub(crate) fn record_rebuild(
        &mut self,
        persisted_keys: usize,
        live: usize,
        tombstones: usize,
        duration_micros: u64,
    ) {
        let counters = &mut self.counters;
        counters.num_rebuilds += 1;
        counters.persisted_keys_at_rebuild_sum += persisted_keys;
        counters.add_buffer_items_at_rebuild_sum += live;
        counters.del_buffer_items_at_rebuild_sum += tombstones;
        counters.rebuild_duration_micros_sum += duration_micros;
    }

    pub(crate) fn snapshot(&self) -> FstMetricsSnapshot {
        self.counters
    }
}

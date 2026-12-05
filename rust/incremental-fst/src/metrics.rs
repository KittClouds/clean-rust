/// Cumulative rebuild counters.
///
/// Every field is a running total over the lifetime of the set or map, not a rate.
/// Divide any sum by `num_rebuilds` for a per-rebuild average.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
#[non_exhaustive]
pub struct FstMetricsSnapshot {
    /// Number of rebuilds completed.
    pub num_rebuilds: usize,
    /// Sum of live buffer entries observed at the start of each rebuild.
    pub add_buffer_items_at_rebuild_sum: usize,
    /// Sum of tombstoned buffer entries observed at the start of each rebuild.
    pub del_buffer_items_at_rebuild_sum: usize,
    /// Total wall time spent rebuilding, in microseconds.
    pub rebuild_duration_micros_sum: u64,
    /// Sum of persisted key counts observed at the start of each rebuild.
    pub persisted_keys_at_rebuild_sum: usize,
}

/// The live counters kept inside the lock.
#[derive(Debug, Clone, Copy, Default)]
pub(crate) struct FstMetrics {
    num_rebuilds: usize,
    add_buffer_items_at_rebuild_sum: usize,
    del_buffer_items_at_rebuild_sum: usize,
    rebuild_duration_micros_sum: u64,
    persisted_keys_at_rebuild_sum: usize,
}

impl FstMetrics {
    pub(crate) fn begin_rebuild(&mut self, persisted_keys: usize, live: usize, tombstones: usize) {
        self.persisted_keys_at_rebuild_sum += persisted_keys;
        self.add_buffer_items_at_rebuild_sum += live;
        self.del_buffer_items_at_rebuild_sum += tombstones;
    }

    pub(crate) fn end_rebuild(&mut self, duration_micros: u64) {
        self.num_rebuilds += 1;
        self.rebuild_duration_micros_sum += duration_micros;
    }

    pub(crate) fn snapshot(&self) -> FstMetricsSnapshot {
        FstMetricsSnapshot {
            num_rebuilds: self.num_rebuilds,
            add_buffer_items_at_rebuild_sum: self.add_buffer_items_at_rebuild_sum,
            del_buffer_items_at_rebuild_sum: self.del_buffer_items_at_rebuild_sum,
            rebuild_duration_micros_sum: self.rebuild_duration_micros_sum,
            persisted_keys_at_rebuild_sum: self.persisted_keys_at_rebuild_sum,
        }
    }
}

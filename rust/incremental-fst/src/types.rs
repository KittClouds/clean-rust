use crate::map::CompactArenaMap;
use crate::set::CompactArenaSet;

/// What a mutation actually did to the set or map.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[non_exhaustive]
pub enum FstChangeType {
    /// Only the in-memory mutation buffer changed. The persisted FST bytes are untouched.
    BuffersModified,
    /// The persisted FST was rebuilt and the mutation buffer was folded into it.
    FstRebuilt,
    /// The call was a no-op: the container already agreed with the requested state.
    NoChange,
}

/// Returned by every mutating call so the caller can decide what needs persisting.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[non_exhaustive]
pub struct FstMutationResult {
    pub change_type: FstChangeType,
}

impl FstMutationResult {
    pub(crate) fn new(change_type: FstChangeType) -> Self {
        Self { change_type }
    }
}

/// Rebuild thresholds and the initial buffer contents, passed to every constructor.
///
/// `None` on a threshold means "use the default"; the builder methods are the intended
/// way to set them.
#[derive(Debug, Clone)]
#[non_exhaustive]
pub struct FstConfigOptions {
    pub rebuild_threshold_adds_count: Option<usize>,
    pub rebuild_threshold_dels_ratio: Option<f32>,
    pub min_rebuild_interval_ms: Option<u64>,
    /// Taken by the set constructors. A map constructor given one returns
    /// [`IncrementalFstError::WrongBufferKind`](crate::IncrementalFstError::WrongBufferKind).
    pub initial_mutation_buffer: Option<CompactArenaSet>,
    /// Taken by the map constructors. A set constructor given one returns
    /// [`IncrementalFstError::WrongBufferKind`](crate::IncrementalFstError::WrongBufferKind).
    pub initial_map_mutation_buffer: Option<CompactArenaMap>,
    /// Experiment-only; see the `pulse` feature.
    #[cfg(feature = "pulse")]
    pub(crate) pulse_proportional_adds: Option<crate::pulse::ProportionalAdds>,
    /// Experiment-only; see the `pulse` feature.
    #[cfg(feature = "pulse")]
    pub(crate) pulse_compaction: Option<crate::core::CompactionRule>,
}

impl FstConfigOptions {
    /// Live buffer entries that trigger a rebuild when no explicit threshold is set.
    pub const DEFAULT_REBUILD_ADDS_COUNT: usize = 10_000;
    /// Tombstones as a fraction of persisted keys that trigger a rebuild when none is set.
    pub const DEFAULT_REBUILD_DELS_RATIO: f32 = 0.3;

    pub fn new() -> Self {
        Self::default()
    }

    /// Rebuild once the buffer holds this many live entries.
    pub fn with_rebuild_adds_count(mut self, count: usize) -> Self {
        self.rebuild_threshold_adds_count = Some(count);
        self
    }

    /// Rebuild once tombstones reach this fraction of the persisted key count.
    pub fn with_rebuild_dels_ratio(mut self, ratio: f32) -> Self {
        self.rebuild_threshold_dels_ratio = Some(ratio);
        self
    }

    /// Floor on the gap between rebuilds. A rebuild that comes due inside the window is
    /// deferred, reported as [`FstChangeType::BuffersModified`], and run on the next call
    /// past the window.
    pub fn with_min_rebuild_interval_ms(mut self, interval_ms: u64) -> Self {
        self.min_rebuild_interval_ms = Some(interval_ms);
        self
    }

    /// Seeds a set with a buffer previously taken from [`crate::SetBufferSnapshot`].
    pub fn with_initial_buffer(mut self, buffer: CompactArenaSet) -> Self {
        self.initial_mutation_buffer = Some(buffer);
        self
    }

    /// Seeds a map with a buffer previously taken from [`crate::MapBufferSnapshot`].
    pub fn with_initial_map_buffer(mut self, buffer: CompactArenaMap) -> Self {
        self.initial_map_mutation_buffer = Some(buffer);
        self
    }

    /// Experiment-only. Replaces the fixed additions threshold with
    /// `clamp(persisted_keys * num / den, min, max)`. Requires `den > 0` and `min <= max`.
    #[cfg(feature = "pulse")]
    #[doc(hidden)]
    pub fn with_pulse_proportional_adds(mut self, num: usize, den: usize, min: usize, max: usize) -> Self {
        assert!(den > 0 && min <= max, "invalid proportional threshold");
        self.pulse_proportional_adds = Some(crate::pulse::ProportionalAdds { num, den, min, max });
        self
    }

    /// Experiment-only. Compacts the mutation arena when it is at least `min_bytes` long and
    /// `dead * dead_den > len * dead_num`. Requires `dead_den > 0`.
    #[cfg(feature = "pulse")]
    #[doc(hidden)]
    pub fn with_pulse_compaction(mut self, min_bytes: usize, dead_num: usize, dead_den: usize) -> Self {
        assert!(dead_den > 0, "invalid compaction ratio");
        self.pulse_compaction = Some(crate::core::CompactionRule {
            min_bytes,
            dead_num,
            dead_den,
        });
        self
    }
}

impl Default for FstConfigOptions {
    fn default() -> Self {
        Self {
            rebuild_threshold_adds_count: Some(Self::DEFAULT_REBUILD_ADDS_COUNT),
            rebuild_threshold_dels_ratio: Some(Self::DEFAULT_REBUILD_DELS_RATIO),
            min_rebuild_interval_ms: None,
            initial_mutation_buffer: None,
            initial_map_mutation_buffer: None,
            #[cfg(feature = "pulse")]
            pulse_proportional_adds: None,
            #[cfg(feature = "pulse")]
            pulse_compaction: None,
        }
    }
}

use std::mem::size_of;

pub const MECHANISM_COUNT: usize = 13;

#[repr(u8)]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum MechanismId {
    M01_1Menu = 0,
    M01_2Pack = 1,
    M01_3Menu = 2,
    M01_3Pack = 3,
    M02_1Idf = 4,
    M02_2Coverage = 5,
    M03_1Fields = 6,
    M04_1Alias = 7,
    M04_2Morph = 8,
    M05_1Order = 9,
    M05_2Passive = 10,
    M06_1Validity = 11,
    M06_2StaleText = 12,
}

impl MechanismId {
    const fn index(self) -> usize {
        self as usize
    }
}

#[repr(u8)]
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub enum StageId {
    #[default]
    AcquireScore = 0,
    MenuSelect = 1,
    EvidencePack = 2,
}

#[repr(u8)]
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub enum TraceKind {
    #[default]
    Evaluated = 0,
    Triggered = 1,
    OutputChanged = 2,
    CandidatePool = 3,
    Menu = 4,
    Budget = 5,
    ScratchGrowth = 6,
    EvidenceItem = 7,
    Allocation = 8,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct StageAllocationCounts {
    pub calls: u64,
    pub bytes: u64,
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct MechanismActivity {
    /// Number of query/stage evaluations, not the number of internal loop probes.
    pub evaluated: u32,
    /// Number of branch/candidate-level conditions satisfied.
    pub triggered: u32,
    /// Number of local score, candidate-set, ordering, or delivery outputs changed.
    pub output_changes: u32,
    pub score_delta_sum: f64,
    pub candidates_excluded: u32,
}

/// GEN-ACQ v01 Stage-1 counters (`acq_v01`). Always zero for the six frozen profiles.
/// Event counts are document-group winner events within one query unless noted.
#[repr(C)]
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct AcqCounters {
    /// Documents admitted to the candidate pool by Tier 1 (coverage floor satisfied).
    pub tier1_admitted: u32,
    /// Documents admitted by bounded Tier-2 backfill (`M07.1b`). Provenance, not answerability.
    pub tier2_backfilled: u32,
    /// Tier-1 documents that would have failed the floor under unweighted coverage (`M07.1a`).
    pub idf_floor_rescues: u32,
    /// Below-floor documents denied backfill because no matched group was rare enough.
    pub backfill_df_suppressed: u32,
    /// Winner events taken by the `M04.2b` inflection channel.
    pub stem_hits: u32,
    /// Subset of `stem_hits` that displaced an exact literal winner (max-impact reversal).
    pub stem_over_literal: u32,
    /// Winner events taken by an `M04.1b` surface or identity key.
    pub compound_key_hits: u32,
    /// Query compound concept groups formed by `M04.1b` (per query).
    pub compound_groups: u32,
    /// Query groups with no observable posting in any expansion (per query).
    pub oov_groups: u32,
    /// Unmet lexical demand `U_OOV` at the `ln(1+2N)` OOV weight (per query, in `[0, 1]`).
    pub unmet_oov_demand: f32,
    /// v02: 1 when no query group has an observable posting (no coverage is manufactured).
    pub zero_visible_query: u32,
    /// v02: below-floor documents denied backfill by the visible-IDF coverage gate.
    pub backfill_quality_suppressed: u32,
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct StageTelemetry {
    pub mechanism: [MechanismActivity; MECHANISM_COUNT],
    pub pre_cap_candidates: u32,
    pub candidate_pool_size: u32,
    pub returned_menu_size: u32,
    pub menu_candidates_evicted: u32,
    pub top1_top2_margin: f64,
    pub used_items: u32,
    pub used_bytes: u64,
    pub used_tokens: u64,
    pub candidate_payload_bytes: u64,
    pub selected_payload_bytes: u64,
    pub acquisition_score_ns: u64,
    pub menu_select_ns: u64,
    pub evidence_pack_ns: u64,
    pub scratch_growth_events: u32,
    pub allocation_calls: u32,
    pub allocation_bytes: u64,
    /// Populated only when a caller supplies measured per-stage allocator deltas.
    pub allocations_by_stage: [StageAllocationCounts; 3],
    /// Appended for GEN-ACQ v01; zero for frozen profiles.
    pub acq: AcqCounters,
}

const _: () = assert!(size_of::<StageTelemetry>() <= 512);

impl StageTelemetry {
    pub fn reset(&mut self) {
        *self = Self::default();
    }

    pub fn activity(&self, id: MechanismId) -> MechanismActivity {
        self.mechanism[id.index()]
    }

    /// Attach externally measured allocator deltas; the engine does not install a global allocator.
    /// Use `None` for a whole-query total when stage boundaries were not measured separately.
    pub fn record_allocation_delta(&mut self, stage: Option<StageId>, calls: u64, bytes: u64) {
        self.allocation_calls = self
            .allocation_calls
            .saturating_add(calls.min(u32::MAX as u64) as u32);
        self.allocation_bytes = self.allocation_bytes.saturating_add(bytes);
        if let Some(stage) = stage {
            let slot = &mut self.allocations_by_stage[stage as usize];
            slot.calls = slot.calls.saturating_add(calls);
            slot.bytes = slot.bytes.saturating_add(bytes);
        }
    }

    pub(crate) fn observe(&mut self, event: TelemetryEvent) {
        match event {
            TelemetryEvent::MechanismEvaluated(id) => {
                self.mechanism[id.index()].evaluated =
                    self.mechanism[id.index()].evaluated.saturating_add(1);
            }
            TelemetryEvent::MechanismTriggered(id) => {
                self.mechanism[id.index()].triggered =
                    self.mechanism[id.index()].triggered.saturating_add(1);
            }
            TelemetryEvent::MechanismOrderChanged(id) => {
                self.mechanism[id.index()].output_changes =
                    self.mechanism[id.index()].output_changes.saturating_add(1);
            }
            TelemetryEvent::MechanismOutputChanged { id, before, after } => {
                let slot = &mut self.mechanism[id.index()];
                slot.output_changes = slot.output_changes.saturating_add(1);
                slot.score_delta_sum += after - before;
            }
            TelemetryEvent::MechanismBatch { id, activity } => {
                let slot = &mut self.mechanism[id.index()];
                slot.evaluated = slot.evaluated.saturating_add(activity.evaluated);
                slot.triggered = slot.triggered.saturating_add(activity.triggered);
                slot.output_changes = slot.output_changes.saturating_add(activity.output_changes);
                slot.score_delta_sum += activity.score_delta_sum;
                slot.candidates_excluded = slot
                    .candidates_excluded
                    .saturating_add(activity.candidates_excluded);
            }
            TelemetryEvent::CandidatesExcluded { id, count } => {
                let slot = &mut self.mechanism[id.index()];
                slot.candidates_excluded = slot.candidates_excluded.saturating_add(count as u32);
            }
            TelemetryEvent::CandidateCounts {
                before_cap,
                after_cap,
            } => {
                self.pre_cap_candidates = before_cap.min(u32::MAX as usize) as u32;
                self.candidate_pool_size = after_cap.min(u32::MAX as usize) as u32;
            }
            TelemetryEvent::MenuCounts { size, evicted } => {
                self.returned_menu_size = size.min(u32::MAX as usize) as u32;
                self.menu_candidates_evicted = evicted.min(u32::MAX as usize) as u32;
            }
            TelemetryEvent::ScoreMargin(value) => self.top1_top2_margin = value,
            TelemetryEvent::BudgetUse {
                items,
                bytes,
                tokens,
                payload_bytes,
            } => {
                self.used_items = items.min(u32::MAX as usize) as u32;
                self.used_bytes = bytes as u64;
                self.used_tokens = tokens as u64;
                self.selected_payload_bytes = payload_bytes as u64;
            }
            TelemetryEvent::CandidatePayloadBytes(bytes) => {
                self.candidate_payload_bytes = bytes as u64
            }
            TelemetryEvent::StageNanos { stage, nanos } => match stage {
                StageId::AcquireScore => self.acquisition_score_ns = nanos,
                StageId::MenuSelect => self.menu_select_ns = nanos,
                StageId::EvidencePack => self.evidence_pack_ns = nanos,
            },
            TelemetryEvent::ScratchGrowth => {
                self.scratch_growth_events = self.scratch_growth_events.saturating_add(1)
            }
            TelemetryEvent::DetailedTrace(_) => {}
            TelemetryEvent::Acquisition(counters) => self.acq = counters,
        }
    }

    pub const fn byte_size() -> usize {
        size_of::<Self>()
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum TelemetryEvent {
    MechanismEvaluated(MechanismId),
    MechanismTriggered(MechanismId),
    MechanismOrderChanged(MechanismId),
    MechanismOutputChanged {
        id: MechanismId,
        before: f64,
        after: f64,
    },
    MechanismBatch {
        id: MechanismId,
        activity: MechanismActivity,
    },
    DetailedTrace(TraceEvent),
    CandidatesExcluded {
        id: MechanismId,
        count: usize,
    },
    CandidateCounts {
        before_cap: usize,
        after_cap: usize,
    },
    MenuCounts {
        size: usize,
        evicted: usize,
    },
    ScoreMargin(f64),
    BudgetUse {
        items: usize,
        bytes: usize,
        tokens: usize,
        payload_bytes: usize,
    },
    CandidatePayloadBytes(usize),
    StageNanos {
        stage: StageId,
        nanos: u64,
    },
    ScratchGrowth,
    /// GEN-ACQ v01 Stage-1 counters; emitted only by `acq_v01` arms.
    Acquisition(AcqCounters),
}

pub trait TelemetrySink {
    const ENABLED: bool;
    const DETAILED: bool = false;

    fn set_stage(&mut self, _stage: StageId) {}
    fn record(&mut self, event: TelemetryEvent);
}

#[derive(Clone, Copy, Debug, Default)]
pub struct TelemetryOff;

impl TelemetrySink for TelemetryOff {
    const ENABLED: bool = false;

    #[inline(always)]
    fn record(&mut self, _event: TelemetryEvent) {}
}

impl TelemetrySink for StageTelemetry {
    const ENABLED: bool = true;

    #[inline]
    fn record(&mut self, event: TelemetryEvent) {
        self.observe(event);
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct TraceEvent {
    pub stage: StageId,
    pub mechanism: Option<MechanismId>,
    pub kind: TraceKind,
    pub entity_id: u64,
    pub before: f64,
    pub after: f64,
}

pub struct TraceBuffer<'a> {
    storage: &'a mut [TraceEvent],
    len: usize,
    dropped: u32,
}

impl<'a> TraceBuffer<'a> {
    pub fn new(storage: &'a mut [TraceEvent]) -> Self {
        Self {
            storage,
            len: 0,
            dropped: 0,
        }
    }

    pub fn events(&self) -> &[TraceEvent] {
        &self.storage[..self.len]
    }

    pub const fn dropped(&self) -> u32 {
        self.dropped
    }

    pub fn reset(&mut self) {
        self.len = 0;
        self.dropped = 0;
    }

    pub fn push(&mut self, event: TraceEvent) {
        if let Some(slot) = self.storage.get_mut(self.len) {
            *slot = event;
            self.len += 1;
        } else {
            self.dropped = self.dropped.saturating_add(1);
        }
    }
}

/// Aggregates telemetry and captures a bounded event trace in caller-owned storage.
/// It never allocates or grows; excess events are counted and dropped.
pub struct TraceTelemetrySink<'a> {
    aggregate: &'a mut StageTelemetry,
    trace: TraceBuffer<'a>,
    stage: StageId,
}

impl<'a> TraceTelemetrySink<'a> {
    pub fn new(aggregate: &'a mut StageTelemetry, storage: &'a mut [TraceEvent]) -> Self {
        Self {
            aggregate,
            trace: TraceBuffer::new(storage),
            stage: StageId::AcquireScore,
        }
    }

    pub fn aggregate(&self) -> &StageTelemetry {
        self.aggregate
    }

    pub fn events(&self) -> &[TraceEvent] {
        self.trace.events()
    }

    pub fn dropped_events(&self) -> u32 {
        self.trace.dropped()
    }

    pub fn reset(&mut self) {
        self.aggregate.reset();
        self.trace.reset();
        self.stage = StageId::AcquireScore;
    }

    /// Attach externally measured allocator deltas without growing the fixed trace buffer.
    pub fn record_allocation_delta(&mut self, stage: Option<StageId>, calls: u64, bytes: u64) {
        self.aggregate.record_allocation_delta(stage, calls, bytes);
        if calls != 0 || bytes != 0 {
            let trace_stage = stage.unwrap_or(self.stage);
            self.trace.push(TraceEvent {
                stage: trace_stage,
                mechanism: None,
                kind: TraceKind::Allocation,
                entity_id: calls,
                before: 0.0,
                after: bytes as f64,
            });
        }
    }

    fn push(
        &mut self,
        mechanism: Option<MechanismId>,
        kind: TraceKind,
        entity_id: u64,
        before: f64,
        after: f64,
    ) {
        self.trace.push(TraceEvent {
            stage: self.stage,
            mechanism,
            kind,
            entity_id,
            before,
            after,
        });
    }
}

impl TelemetrySink for TraceTelemetrySink<'_> {
    const ENABLED: bool = true;
    const DETAILED: bool = true;

    fn set_stage(&mut self, stage: StageId) {
        self.stage = stage;
    }

    fn record(&mut self, event: TelemetryEvent) {
        self.aggregate.observe(event);
        match event {
            TelemetryEvent::MechanismEvaluated(id) => {
                self.push(Some(id), TraceKind::Evaluated, 0, 0.0, 0.0)
            }
            TelemetryEvent::MechanismTriggered(id) => {
                self.push(Some(id), TraceKind::Triggered, 0, 0.0, 0.0)
            }
            TelemetryEvent::MechanismOrderChanged(id) => {
                self.push(Some(id), TraceKind::OutputChanged, 0, 0.0, 0.0)
            }
            TelemetryEvent::MechanismOutputChanged { id, before, after } => {
                self.push(Some(id), TraceKind::OutputChanged, 0, before, after)
            }
            TelemetryEvent::MechanismBatch { id, activity } => {
                if activity.evaluated > 0 {
                    self.push(Some(id), TraceKind::Evaluated, 0, 0.0, 0.0);
                }
                if activity.triggered > 0 {
                    self.push(
                        Some(id),
                        TraceKind::Triggered,
                        activity.triggered as u64,
                        0.0,
                        0.0,
                    );
                }
                if activity.output_changes > 0 {
                    self.push(
                        Some(id),
                        TraceKind::OutputChanged,
                        activity.output_changes as u64,
                        0.0,
                        activity.score_delta_sum,
                    );
                }
                if activity.candidates_excluded > 0 {
                    self.push(
                        Some(id),
                        TraceKind::CandidatePool,
                        activity.candidates_excluded as u64,
                        0.0,
                        0.0,
                    );
                }
            }
            TelemetryEvent::DetailedTrace(event) => self.trace.push(event),
            TelemetryEvent::CandidateCounts {
                before_cap,
                after_cap,
            } => self.push(
                None,
                TraceKind::CandidatePool,
                after_cap as u64,
                before_cap as f64,
                after_cap as f64,
            ),
            TelemetryEvent::MenuCounts { size, evicted } => self.push(
                None,
                TraceKind::Menu,
                size as u64,
                evicted as f64,
                size as f64,
            ),
            TelemetryEvent::ScoreMargin(value) => self.push(None, TraceKind::Menu, 0, 0.0, value),
            TelemetryEvent::BudgetUse {
                items,
                bytes,
                tokens,
                payload_bytes,
            } => {
                self.push(
                    None,
                    TraceKind::Budget,
                    bytes as u64,
                    items as f64,
                    tokens as f64,
                );
                self.push(
                    None,
                    TraceKind::Budget,
                    payload_bytes as u64,
                    0.0,
                    payload_bytes as f64,
                );
            }
            TelemetryEvent::CandidatePayloadBytes(bytes) => {
                self.push(None, TraceKind::Budget, bytes as u64, 0.0, bytes as f64)
            }
            TelemetryEvent::StageNanos { .. } => {}
            TelemetryEvent::ScratchGrowth => self.push(None, TraceKind::ScratchGrowth, 0, 0.0, 0.0),
            TelemetryEvent::CandidatesExcluded { id, count } => {
                self.push(Some(id), TraceKind::CandidatePool, count as u64, 0.0, 0.0)
            }
            TelemetryEvent::Acquisition(c) => self.push(
                None,
                TraceKind::CandidatePool,
                u64::from(c.tier2_backfilled),
                f64::from(c.tier1_admitted),
                f64::from(c.tier1_admitted + c.tier2_backfilled),
            ),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn telemetry_storage_is_compact_and_fixed_size() {
        assert!(StageTelemetry::byte_size() <= 512);
        assert_eq!(size_of::<AcqCounters>(), 48);
    }

    #[test]
    fn bounded_trace_counts_overflow_without_growing() {
        let mut storage = [TraceEvent::default(); 1];
        let mut trace = TraceBuffer::new(&mut storage);
        trace.push(TraceEvent::default());
        trace.push(TraceEvent::default());
        assert_eq!(trace.events().len(), 1);
        assert_eq!(trace.dropped(), 1);
    }

    #[test]
    fn trace_sink_aggregates_and_writes_into_caller_storage() {
        let mut aggregate = StageTelemetry::default();
        let mut storage = [TraceEvent::default(); 2];
        let mut sink = TraceTelemetrySink::new(&mut aggregate, &mut storage);
        sink.set_stage(StageId::MenuSelect);
        sink.record(TelemetryEvent::MechanismTriggered(
            MechanismId::M05_2Passive,
        ));
        sink.record(TelemetryEvent::DetailedTrace(TraceEvent {
            stage: StageId::MenuSelect,
            mechanism: None,
            kind: TraceKind::Menu,
            entity_id: 17,
            before: 0.0,
            after: 1.0,
        }));
        sink.record(TelemetryEvent::ScratchGrowth);

        assert_eq!(
            sink.aggregate()
                .activity(MechanismId::M05_2Passive)
                .triggered,
            1
        );
        assert_eq!(sink.events().len(), 2);
        assert_eq!(sink.events()[0].kind, TraceKind::Triggered);
        assert_eq!(sink.events()[0].stage, StageId::MenuSelect);
        assert_eq!(sink.events()[1].entity_id, 17);
        assert_eq!(sink.dropped_events(), 1);
    }

    #[test]
    fn measured_allocation_deltas_are_explicit_and_stage_attributed() {
        let mut aggregate = StageTelemetry::default();
        aggregate.record_allocation_delta(Some(StageId::AcquireScore), 3, 96);
        aggregate.record_allocation_delta(None, 2, 64);
        assert_eq!(aggregate.allocation_calls, 5);
        assert_eq!(aggregate.allocation_bytes, 160);
        assert_eq!(
            aggregate.allocations_by_stage[StageId::AcquireScore as usize].calls,
            3
        );
        assert_eq!(
            aggregate.allocations_by_stage[StageId::AcquireScore as usize].bytes,
            96
        );

        let mut storage = [TraceEvent::default(); 1];
        let mut traced_aggregate = StageTelemetry::default();
        let mut sink = TraceTelemetrySink::new(&mut traced_aggregate, &mut storage);
        sink.record_allocation_delta(Some(StageId::EvidencePack), 1, 32);
        assert_eq!(sink.aggregate().allocation_calls, 1);
        assert_eq!(sink.aggregate().allocation_bytes, 32);
        assert_eq!(sink.events()[0].kind, TraceKind::Allocation);
        assert_eq!(sink.events()[0].stage, StageId::EvidencePack);
        assert_eq!(sink.events()[0].entity_id, 1);
        assert_eq!(sink.events()[0].after, 32.0);
    }
}

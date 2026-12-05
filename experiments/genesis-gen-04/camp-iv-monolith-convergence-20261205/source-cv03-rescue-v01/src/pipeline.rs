use std::time::Instant;

use crate::acq_v01::AcqV01Config;
pub use crate::direct_runtime::CandidatePoolPolicy;
use crate::direct_runtime::{DenseIndex, DenseScratch, DirectPackSummary};
use crate::engine::VariantConfig;
use crate::pack_eval::{PassageRecord, SemanticFoil, SpanWitness};
use crate::profile::FrozenProfile;
use crate::telemetry::{
    AcqCounters, MechanismId, StageId, TelemetryEvent, TelemetrySink, TraceEvent, TraceKind,
};
use crate::v3_math::{SelectionStep, UtilityBreakdown, V3Config, V3DiagnosticSummary};

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct DeliveryBudget {
    pub items: usize,
    pub bytes: usize,
    pub tokens: Option<usize>,
}

#[derive(Clone, Copy, Debug)]
pub struct QueryPlan<'a> {
    pub query: &'a str,
    pub pool: CandidatePoolPolicy,
    pub menu_depth: usize,
    pub budget: DeliveryBudget,
}

pub struct QueryWorkspace {
    scratch: DenseScratch,
    menu_ids: Vec<u64>,
    packed_ids: Vec<u64>,
    greedy_ids: Vec<u64>,
}

impl QueryWorkspace {
    /// GEN-V4-01B: `Some(k)` selects the competitive scalar scheduler; `None` the historical loop.
    pub fn set_competitive_k(&mut self, k: Option<usize>) {
        self.scratch.competitive_k = k;
    }

    /// GEN-V4-01B: enable per-candidate bound-audit recording (verification passes only).
    /// GEN-V4-01B verification control: replace the proven envelope multiplier (adversarial tests only).
    pub fn set_k_override_control(&mut self, k: Option<f64>) {
        self.scratch.k_override = k;
    }

    pub fn set_bound_audit(&mut self, on: bool) {
        self.scratch.audit_on = on;
    }

    pub fn competitive_certificate(&self) -> &crate::competitive::CompetitiveCertificate {
        &self.scratch.competitive_cert
    }

    pub fn bound_audit(&self) -> &crate::competitive::BoundAudit {
        &self.scratch.bound_audit
    }

    fn new(index: &DenseIndex) -> Self {
        Self {
            scratch: index.new_scratch(),
            menu_ids: Vec::with_capacity(64),
            packed_ids: Vec::with_capacity(64),
            greedy_ids: Vec::with_capacity(64),
        }
    }

    pub fn scratch_capacity_snapshot(&self) -> (usize, usize, usize, usize, usize, usize) {
        self.scratch.alloc_snapshot()
    }

    pub fn navigator_capacity_bytes(&self) -> usize {
        self.scratch.navigator_capacity_bytes()
    }

    fn capacity_snapshot(&self) -> [usize; 9] {
        let core = self.scratch.alloc_snapshot();
        [
            core.0,
            core.1,
            core.2,
            core.3,
            core.4,
            core.5,
            self.menu_ids.capacity(),
            self.packed_ids.capacity(),
            self.greedy_ids.capacity(),
        ]
    }

    pub fn buffer_capacity_snapshot(&self) -> [usize; 9] {
        self.capacity_snapshot()
    }

    /// S1b: physical work counters of the last acquisition (feature-gated).
    #[cfg(feature = "s1_counters")]
    pub fn s1w_reset(&mut self) {
        self.scratch.s1w = Default::default();
    }

    #[cfg(feature = "s1_counters")]
    pub fn s1w_counters(&self) -> crate::direct_runtime::S1WorkCounters {
        self.scratch.s1w
    }

    /// S1b: stage marks of the last acquisition (feature-gated).
    #[cfg(feature = "s1_timers")]
    pub fn s1_marks(&self) -> [u64; 8] {
        self.scratch.s1m
    }

    /// S1c: eligibility sub-boundaries and per-class traversal time of the last acquisition
    /// (feature `s1c_timers` only).
    #[cfg(feature = "s1c_timers")]
    pub fn s1c_marks(&self) -> ([u64; 5], [u64; 4]) {
        (self.scratch.s1c_m, self.scratch.s1c_group_ns)
    }

    /// S1c: reset the decomposition work counters (feature `s1c_counters` only).
    #[cfg(feature = "s1c_counters")]
    pub fn s1c_reset(&mut self) {
        self.scratch.s1c = Default::default();
    }

    /// O1: reset the shadow statistics (feature `o1_shadow` only).
    #[cfg(feature = "o1_shadow")]
    pub fn o1_reset(&mut self) {
        self.scratch.o1s = Default::default();
    }

    /// O1: shadow statistics of the workspace (feature `o1_shadow` only).
    #[cfg(feature = "o1_shadow")]
    pub fn o1_shadow_stats(&self) -> &crate::direct_runtime::O1ShadowStats {
        &self.scratch.o1s
    }

    /// O1: counters of the workspace (feature `o1_counters` only).
    #[cfg(feature = "o1_counters")]
    pub fn o1_counters(&self) -> &crate::direct_runtime::O1Counters {
        &self.scratch.o1c
    }

    /// O-SEL-1: reset the selection diagnostics (feature `osel_counters` only).
    #[cfg(feature = "osel_counters")]
    pub fn osel_reset(&mut self) {
        self.scratch.osel = Default::default();
    }

    /// O-SEL-1: selection diagnostics of the last acquisition (feature `osel_counters` only).
    #[cfg(feature = "osel_counters")]
    pub fn osel_counters(&self) -> &crate::direct_runtime::OselCounters {
        &self.scratch.osel
    }

    /// S1c: decomposition work counters of the last acquisition (feature `s1c_counters` only).
    #[cfg(feature = "s1c_counters")]
    pub fn s1c_counters(&self) -> crate::direct_runtime::S1cWorkCounters {
        self.scratch.s1c
    }

    pub fn selected_menu(&self) -> &[u64] {
        &self.menu_ids
    }

    pub fn packed_ids(&self) -> &[u64] {
        &self.packed_ids
    }
}

pub struct GenEngine {
    profile: FrozenProfile,
    config: VariantConfig,
    index: DenseIndex,
    acq: Option<AcqV01Config>,
    v3: Option<V3Config>,
}

impl GenEngine {
    /// Research: nested positional reference (nested builds only).
    pub fn pos_reference(&self) -> Option<&crate::pos_store::NestedIdx> {
        self.index.pos_reference()
    }

    /// IDX-COLD-01: allocation anatomy of the index (length and capacity bytes per component).
    pub fn allocation_anatomy(&self) -> Vec<(String, usize, usize)> {
        self.index.allocation_anatomy()
    }

    /// Experimental, value-preserving compaction of retained index storage capacities.
    pub fn compact_exact_capacities(&mut self) {
        self.index.compact_exact_capacities();
    }

    /// Research census: retained index bytes by component.
    #[cfg(not(any(feature = "idx_p0", feature = "idx_p1", feature = "idx_p2")))]
    pub fn component_bytes(&self) -> Vec<(String, usize)> {
        self.index.component_bytes()
    }

    /// Research census: total posting entries in the index.
    pub fn total_postings(&self) -> usize {
        self.index.total_postings()
    }

    /// Feature-gated CV-02 diagnostic access; it is unavailable in clean profiles.
    #[cfg(feature = "cv_cost_observatory")]
    pub fn cv_cost_observatory(
        &self,
        repetitions: usize,
    ) -> Result<crate::direct_runtime::CvCostObservatory, String> {
        self.index.cv_cost_observatory(repetitions)
    }

    /// CV-03 exploratory exact-pair reconstruction and raw-layout diagnostics.
    #[cfg(feature = "cv_cost_observatory")]
    pub fn cv_execution_rescue(&self, repetitions: usize) -> Result<serde_json::Value, String> {
        self.index.cv_execution_rescue(repetitions)
    }

    /// CV-02D raw split-stream layout control. Non-CV0 profiles return an explicit refusal.
    #[cfg(feature = "cv_cost_observatory")]
    pub fn cv_raw_split_layout(&self, repetitions: usize) -> Result<serde_json::Value, String> {
        self.index.cv_raw_split_layout(repetitions)
    }

    /// IG-01M measurement-only streaming census of exact stored posting records.
    #[cfg(feature = "ig01m_instrument")]
    pub fn ig01m_visit_postings<T, P>(&self, on_term: T, on_posting: P)
    where
        T: FnMut(u8, u32, Option<&str>, u32, Option<u32>),
        P: FnMut(u8, u32, u64, u64, u32),
    {
        self.index.ig01m_visit_postings(on_term, on_posting)
    }

    /// IG-01M streaming census of exact ordered occurrence spans.
    #[cfg(feature = "ig01m_instrument")]
    pub fn ig01m_visit_occurrence_spans<T>(
        &self,
        on_span: T,
    ) -> Result<(), crate::pos_store::CodecError>
    where
        T: FnMut(u8, u64, u32, &[crate::direct_runtime::DensePos]),
    {
        self.index.ig01m_visit_occurrence_spans(on_span)
    }

    /// IG-01M full P2 stream-header census; available only to the isolated P2 diagnostic build.
    #[cfg(all(feature = "ig01m_instrument", feature = "idx_p2"))]
    pub fn ig01m_visit_stream_headers<B, H>(
        &self,
        on_block: B,
        on_header: H,
    ) -> Result<(), crate::pos_store::CodecError>
    where
        B: FnMut(crate::pos_store::Ig01mStreamBlock),
        H: FnMut(crate::pos_store::Ig01mStreamHeader),
    {
        self.index.ig01m_visit_stream_headers(on_block, on_header)
    }

    pub fn build(passages: &[PassageRecord], multi_field: bool, profile: FrozenProfile) -> Self {
        let config = profile.config();
        let index = DenseIndex::build(passages, multi_field, config.clone());
        Self {
            profile,
            config,
            index,
            acq: None,
            v3: None,
        }
    }

    /// Builds a GEN-ACQ v01 engineering descendant. The frozen parent configuration is
    /// recreated from `acq.base`; only the two control overrides may alter it, and the four
    /// acquisition operators run in an isolated Stage-1 branch. Frozen profiles are unaffected.
    pub fn build_acq(
        passages: &[PassageRecord],
        multi_field: bool,
        acq: AcqV01Config,
    ) -> Result<Self, &'static str> {
        acq.validate()?;
        let mut config = acq.base.config();
        config.id = acq.label.to_owned();
        config.family = "GEN_ACQ_V01_DESCENDANT".to_owned();
        if let Some(floor) = acq.coverage_floor_override {
            config.coverage_floor = floor;
        }
        if let Some(exponent) = acq.coverage_exponent_override {
            config.coverage_exponent = exponent;
        }
        let index = DenseIndex::build_with_acq(passages, multi_field, config.clone(), Some(acq));
        Ok(Self {
            profile: acq.base,
            config,
            index,
            acq: Some(acq),
            v3: None,
        })
    }

    /// Frozen parent profile (for a GEN-ACQ arm, its `base`).
    pub fn profile(&self) -> FrozenProfile {
        self.profile
    }

    /// Builds a GEN-V3-MATH research arm (default-off descendant of GEN-ACQ v02).
    pub fn build_v3(
        passages: &[PassageRecord],
        multi_field: bool,
        v3: V3Config,
    ) -> Result<Self, &'static str> {
        v3.validate()?;
        // IDX-COLD-01 boundary: compressed positional layouts refuse the entropy channel as a typed
        // refusal (never a silent build without it).
        #[cfg(any(feature = "idx_p0", feature = "idx_p1", feature = "idx_p2"))]
        if v3.entropy.is_some() {
            return Err("EntropyArmUnsupported: IDX positional layouts do not implement the GEN-V3-ENTROPY channel");
        }
        let mut config = v3.acq.base.config();
        config.id = v3.label.to_owned();
        config.family = "GEN_V3_MATH_DESCENDANT".to_owned();
        let index = DenseIndex::build_with_v3(passages, multi_field, config.clone(), v3);
        Ok(Self {
            profile: v3.acq.base,
            config,
            index,
            acq: Some(v3.acq),
            v3: Some(v3),
        })
    }

    pub fn v3_config(&self) -> Option<&V3Config> {
        self.v3.as_ref()
    }

    /// V3 diagnostics of the last query run in `workspace`.
    pub fn v3_diagnostics(&self, workspace: &QueryWorkspace) -> V3DiagnosticSummary {
        self.index.v3_diagnostics(&workspace.scratch)
    }

    pub fn v3_inventory_into(&self, workspace: &QueryWorkspace, out: &mut Vec<u64>) {
        self.index.v3_inventory_into(&workspace.scratch, out);
    }

    pub fn v3_selected_into(&self, workspace: &QueryWorkspace, out: &mut Vec<u64>) {
        self.index.v3_selected_into(&workspace.scratch, out);
    }

    pub fn v3_score_hat(&self, workspace: &QueryWorkspace, ext: u64) -> f64 {
        self.index
            .v3_score_hat_for_external(&workspace.scratch, ext)
    }

    /// Flight 03: recorded selection steps of the last witness-utility delivery.
    pub fn v3_steps(&self, workspace: &QueryWorkspace) -> Vec<SelectionStep> {
        self.index.v3_steps(&workspace.scratch).to_vec()
    }

    /// Flight 03: utility breakdown of `ext` against the final selected set (diagnostic).
    pub fn v3_explain(&self, workspace: &QueryWorkspace, ext: u64) -> Option<UtilityBreakdown> {
        self.index
            .v3_explain(&workspace.scratch, ext, &workspace.packed_ids)
    }

    /// Flight 04: entropy diagnostics of the last query.
    pub fn entropy_diagnostics(
        &self,
        workspace: &QueryWorkspace,
    ) -> crate::entropy_math::EntropyDiagnosticSummary {
        self.index.entropy_diagnostics(&workspace.scratch)
    }

    /// Flight 04: per visible query group entropy view of the last query (diagnostic).
    pub fn entropy_group_rows(
        &self,
        workspace: &QueryWorkspace,
    ) -> Vec<crate::direct_runtime::EntropyGroupRow> {
        self.index.entropy_group_rows(&workspace.scratch)
    }

    /// Flight 04: per indexed term distributional statistics (diagnostic).
    pub fn entropy_term_rows(&self) -> Vec<crate::direct_runtime::EntropyTermRow> {
        self.index.entropy_term_rows()
    }

    /// Flight 04: index-time entropy statistics and their measured build cost.
    pub fn entropy_index(&self) -> Option<&crate::direct_runtime::EntropyIndex> {
        self.index.entropy_index()
    }

    pub fn v3_capacity_snapshot(&self, workspace: &QueryWorkspace) -> [usize; 3] {
        self.index.v3_capacity_snapshot(&workspace.scratch)
    }

    pub fn acq_config(&self) -> Option<&AcqV01Config> {
        self.acq.as_ref()
    }

    pub fn config(&self) -> &VariantConfig {
        &self.config
    }

    pub fn document_count(&self) -> usize {
        self.index.document_count()
    }

    pub fn index_footprint(&self) -> &crate::direct_runtime::DenseFootprint {
        &self.index.footprint
    }

    pub fn workspace(&self) -> QueryWorkspace {
        QueryWorkspace::new(&self.index)
    }

    pub fn acquire_score<'a, S: TelemetrySink>(
        &'a self,
        plan: QueryPlan<'_>,
        workspace: &'a mut QueryWorkspace,
        telemetry: &mut S,
    ) -> Result<ScoredCandidates<'a>, &'static str> {
        telemetry.set_stage(StageId::AcquireScore);
        let started = S::ENABLED.then(Instant::now);
        let capacity_before = S::ENABLED.then(|| workspace.capacity_snapshot());
        let group_count = self.index.acquire_score_into_planned(
            plan.query,
            plan.pool,
            plan.menu_depth,
            &mut workspace.scratch,
            telemetry,
        )?;
        if S::ENABLED {
            telemetry.record(TelemetryEvent::CandidateCounts {
                before_cap: self.index.pre_cap_candidate_count(&workspace.scratch),
                after_cap: self.index.pool_scored_slice(&workspace.scratch).len(),
            });
            telemetry.record(TelemetryEvent::StageNanos {
                stage: StageId::AcquireScore,
                nanos: started.unwrap().elapsed().as_nanos().min(u64::MAX as u128) as u64,
            });
            if capacity_before.unwrap() != workspace.capacity_snapshot() {
                telemetry.record(TelemetryEvent::ScratchGrowth);
            }
        }
        if S::DETAILED {
            for &(score, internal) in self.index.pool_scored_slice(&workspace.scratch) {
                telemetry.record(TelemetryEvent::DetailedTrace(TraceEvent {
                    stage: StageId::AcquireScore,
                    mechanism: None,
                    kind: TraceKind::CandidatePool,
                    entity_id: self.index.ext_id(internal),
                    before: 0.0,
                    after: score,
                }));
            }
        }
        Ok(ScoredCandidates {
            engine: self,
            workspace,
            group_count,
            menu_depth: plan.menu_depth,
            budget: plan.budget,
        })
    }

    pub fn run<'a, S: TelemetrySink>(
        &'a self,
        plan: QueryPlan<'_>,
        workspace: &'a mut QueryWorkspace,
        witnesses: &[Vec<SpanWitness>],
        foils: &[SemanticFoil],
        telemetry: &mut S,
    ) -> Result<DeliveryOutcome<'a>, &'static str> {
        let scored = self.acquire_score(plan, workspace, telemetry)?;
        Ok(scored
            .select_menu(telemetry)
            .pack(witnesses, foils, telemetry))
    }
}

pub struct ScoredCandidates<'a> {
    engine: &'a GenEngine,
    workspace: &'a mut QueryWorkspace,
    group_count: usize,
    menu_depth: usize,
    budget: DeliveryBudget,
}

impl<'a> ScoredCandidates<'a> {
    pub fn candidate_count(&self) -> usize {
        self.engine
            .index
            .pool_scored_slice(&self.workspace.scratch)
            .len()
    }

    pub fn pre_cap_candidate_count(&self) -> usize {
        self.engine
            .index
            .pre_cap_candidate_count(&self.workspace.scratch)
    }

    pub fn candidate_snapshot_into(&self, out: &mut Vec<(u64, f64)>) {
        let pool = self.engine.index.pool_scored_slice(&self.workspace.scratch);
        out.clear();
        out.reserve(pool.len().saturating_sub(out.capacity()));
        out.extend(
            pool.iter()
                .map(|&(score, internal)| (self.engine.index.ext_id(internal), score)),
        );
    }

    /// Scored pool with each candidate's tier (0 = Tier 1, 1 = GEN-ACQ Tier-2 backfill).
    pub fn candidate_tiers_into(&self, out: &mut Vec<(u64, f64, u8)>) {
        let index = &self.engine.index;
        let scratch = &self.workspace.scratch;
        out.clear();
        for &(score, internal) in index.pool_scored_slice(scratch) {
            out.push((
                index.ext_id(internal),
                score,
                index.doc_tier(scratch, internal),
            ));
        }
    }

    /// GEN-ACQ Stage-1 counters for this query (zero for frozen profiles).
    pub fn acq_counters(&self) -> AcqCounters {
        self.engine.index.acq_counters(&self.workspace.scratch)
    }

    /// Flight 03: scored pool with raw structural scores and per-group winner strengths,
    /// for M01.3 normalization replay (diagnostic; allocates).
    pub fn pool_features_into(&self, out: &mut Vec<(u64, f64, Vec<f32>)>) {
        let index = &self.engine.index;
        let scratch = &self.workspace.scratch;
        out.clear();
        for &(score, internal) in index.pool_scored_slice(scratch) {
            out.push((
                index.ext_id(internal),
                score,
                index
                    .doc_winners_scores(scratch, internal, self.group_count)
                    .to_vec(),
            ));
        }
    }

    /// ROB-00A V2 export (read-only): winner positions for every scored candidate.
    pub fn winner_positions_into(
        &self,
        out: &mut Vec<(u64, Vec<(usize, u8, u32, Vec<(u16, u32, u16)>)>)>,
    ) {
        let index = &self.engine.index;
        let scratch = &self.workspace.scratch;
        out.clear();
        for &(_score, internal) in index.pool_scored_slice(scratch) {
            let mut v = Vec::new();
            index.doc_winner_positions(scratch, internal, self.group_count, &mut v);
            out.push((index.ext_id(internal), v));
        }
    }

    /// Every touched document with its admission coverage (diagnostic, read-only).
    pub fn touched_coverage_into(&self, out: &mut Vec<(u64, f32)>) {
        self.engine
            .index
            .touched_coverage_into(&self.workspace.scratch, out);
    }

    /// Query concept-group count used by menu selection and packing.
    pub fn group_count(&self) -> usize {
        self.group_count
    }

    pub fn select_menu<S: TelemetrySink>(self, telemetry: &mut S) -> SelectedMenu<'a> {
        let Self {
            engine,
            workspace,
            group_count,
            menu_depth,
            budget,
        } = self;
        let pool_len = engine.index.pool_scored_slice(&workspace.scratch).len();
        telemetry.set_stage(StageId::MenuSelect);
        let capacity_before = S::ENABLED.then(|| workspace.capacity_snapshot());
        let (top_score, second_score) = {
            let pool = engine.index.pool_scored_slice(&workspace.scratch);
            (pool.first().map(|x| x.0), pool.get(1).map(|x| x.0))
        };
        let started = S::ENABLED.then(Instant::now);
        engine.index.select_menu_into(
            group_count,
            menu_depth,
            &mut workspace.scratch,
            &mut workspace.menu_ids,
            telemetry,
        );
        if S::ENABLED {
            telemetry.record(TelemetryEvent::MenuCounts {
                size: workspace.menu_ids.len(),
                evicted: pool_len.saturating_sub(workspace.menu_ids.len()),
            });
            if let (Some(top), Some(second)) = (top_score, second_score) {
                telemetry.record(TelemetryEvent::ScoreMargin((top - second).max(0.0)));
            }
            telemetry.record(TelemetryEvent::StageNanos {
                stage: StageId::MenuSelect,
                nanos: started.unwrap().elapsed().as_nanos().min(u64::MAX as u128) as u64,
            });
            if capacity_before.unwrap() != workspace.capacity_snapshot() {
                telemetry.record(TelemetryEvent::ScratchGrowth);
            }
        }
        if S::DETAILED {
            for &id in &workspace.menu_ids {
                telemetry.record(TelemetryEvent::DetailedTrace(TraceEvent {
                    stage: StageId::MenuSelect,
                    mechanism: None,
                    kind: TraceKind::Menu,
                    entity_id: id,
                    before: 0.0,
                    after: 0.0,
                }));
            }
        }
        SelectedMenu {
            engine,
            workspace,
            group_count,
            budget,
        }
    }
}

pub struct SelectedMenu<'a> {
    engine: &'a GenEngine,
    workspace: &'a mut QueryWorkspace,
    group_count: usize,
    budget: DeliveryBudget,
}

impl<'a> SelectedMenu<'a> {
    pub fn ids(&self) -> &[u64] {
        &self.workspace.menu_ids
    }

    pub fn pack<S: TelemetrySink>(
        self,
        witnesses: &[Vec<SpanWitness>],
        foils: &[SemanticFoil],
        telemetry: &mut S,
    ) -> DeliveryOutcome<'a> {
        let Self {
            engine,
            workspace,
            group_count,
            budget,
        } = self;
        telemetry.set_stage(StageId::EvidencePack);
        let started = S::ENABLED.then(Instant::now);
        let capacity_before = S::ENABLED.then(|| workspace.capacity_snapshot());
        let menu_ids = &workspace.menu_ids;
        let candidate_payload_bytes = if S::ENABLED {
            menu_ids
                .iter()
                .filter_map(|&id| engine.index.doc_meta_for_external(id))
                .fold(0_usize, |sum, (text, _, attachment, _)| {
                    sum.saturating_add(text).saturating_add(attachment)
                })
        } else {
            0
        };
        let compare_pack = S::ENABLED
            && engine.config.m01_pack_alpha.is_some()
            && engine.config.m01_pack_beta.is_some();
        let baseline_ids = compare_pack.then(|| {
            greedy_reference_pack(&engine.index, menu_ids, budget, &mut workspace.greedy_ids)
        });
        let summary = if engine.v3.is_some() {
            engine.index.v3_deliver_into(
                &mut workspace.scratch,
                group_count,
                witnesses,
                foils,
                budget.items,
                budget.bytes,
                budget.tokens,
                &mut workspace.packed_ids,
            )
        } else {
            engine.index.pack_direct_into(
                &mut workspace.scratch,
                group_count,
                witnesses,
                foils,
                budget.items,
                budget.bytes,
                budget.tokens,
                &mut workspace.packed_ids,
            )
        };
        if compare_pack {
            telemetry.record(TelemetryEvent::MechanismEvaluated(MechanismId::M01_3Pack));
            if baseline_ids.is_some_and(|baseline| workspace.packed_ids.as_slice() != baseline) {
                telemetry.record(TelemetryEvent::MechanismTriggered(MechanismId::M01_3Pack));
                telemetry.record(TelemetryEvent::MechanismOrderChanged(
                    MechanismId::M01_3Pack,
                ));
            }
        }
        if S::ENABLED {
            telemetry.record(TelemetryEvent::CandidatePayloadBytes(
                candidate_payload_bytes,
            ));
            telemetry.record(TelemetryEvent::BudgetUse {
                items: workspace.packed_ids.len(),
                bytes: summary.used_bytes,
                tokens: summary.used_tokens,
                payload_bytes: summary.used_bytes,
            });
            telemetry.record(TelemetryEvent::StageNanos {
                stage: StageId::EvidencePack,
                nanos: started.unwrap().elapsed().as_nanos().min(u64::MAX as u128) as u64,
            });
            if capacity_before.unwrap() != workspace.capacity_snapshot() {
                telemetry.record(TelemetryEvent::ScratchGrowth);
            }
        }
        if S::DETAILED {
            for &id in &workspace.packed_ids {
                telemetry.record(TelemetryEvent::DetailedTrace(TraceEvent {
                    stage: StageId::EvidencePack,
                    mechanism: None,
                    kind: TraceKind::EvidenceItem,
                    entity_id: id,
                    before: 0.0,
                    after: 0.0,
                }));
            }
        }
        DeliveryOutcome { workspace, summary }
    }
}

pub struct DeliveryOutcome<'a> {
    workspace: &'a QueryWorkspace,
    pub summary: DirectPackSummary,
}

impl DeliveryOutcome<'_> {
    pub fn menu_ids(&self) -> &[u64] {
        &self.workspace.menu_ids
    }

    pub fn packed_ids(&self) -> &[u64] {
        &self.workspace.packed_ids
    }
}

fn greedy_reference_pack<'a>(
    index: &DenseIndex,
    menu_ids: &[u64],
    budget: DeliveryBudget,
    out: &'a mut Vec<u64>,
) -> &'a [u64] {
    out.clear();
    let mut bytes_left = budget.bytes;
    let mut tokens_left = budget.tokens.unwrap_or(usize::MAX);
    for &id in menu_ids {
        let Some((text_bytes, tokens, _, _)) = index.doc_meta_for_external(id) else {
            continue;
        };
        if text_bytes <= bytes_left && tokens <= tokens_left {
            bytes_left -= text_bytes;
            if budget.tokens.is_some() {
                tokens_left -= tokens;
            }
            out.push(id);
            if out.len() >= budget.items {
                break;
            }
        }
    }
    let mut attachment_left = bytes_left;
    for &id in out.iter() {
        if let Some((_, _, attachment_bytes, _)) = index.doc_meta_for_external(id) {
            if attachment_bytes > 0 && attachment_bytes <= attachment_left {
                attachment_left -= attachment_bytes;
            }
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::direct_runtime::DenseScratch;
    use crate::pack_eval::{PassageRecord, SpanWitness};
    use crate::telemetry::{
        StageTelemetry, TelemetryOff, TraceEvent, TraceKind, TraceTelemetrySink,
    };

    fn passages() -> Vec<PassageRecord> {
        vec![
            PassageRecord {
                id: 1,
                title: "Checkpoint timeout".into(),
                text: "The checkpoint timeout is set to 120 seconds.".into(),
                attachment_bytes: 0,
                validity_from_ms: None,
                validity_to_ms: None,
                revision_group: None,
                is_stale_revision: false,
            },
            PassageRecord {
                id: 2,
                title: "Checkpoint procedure".into(),
                text: "The checkpoint is stored after each successful write.".into(),
                attachment_bytes: 0,
                validity_from_ms: None,
                validity_to_ms: None,
                revision_group: None,
                is_stale_revision: false,
            },
            PassageRecord {
                id: 3,
                title: "Unrelated note".into(),
                text: "A background cleanup runs every hour.".into(),
                attachment_bytes: 0,
                validity_from_ms: None,
                validity_to_ms: None,
                revision_group: None,
                is_stale_revision: false,
            },
        ]
    }

    fn plan<'a>() -> QueryPlan<'a> {
        QueryPlan {
            query: "checkpoint timeout",
            pool: CandidatePoolPolicy::LegacyForMenuDepth(2),
            menu_depth: 2,
            budget: DeliveryBudget {
                items: 2,
                bytes: 4096,
                tokens: None,
            },
        }
    }

    #[test]
    fn staged_acquisition_and_menu_match_compatibility_api() {
        let engine = GenEngine::build(&passages(), false, FrozenProfile::Pooled);
        let mut ws = engine.workspace();
        let mut telemetry = TelemetryOff;
        let scored = engine
            .acquire_score(plan(), &mut ws, &mut telemetry)
            .unwrap();
        let selected = scored.select_menu(&mut telemetry);
        let staged_menu = selected.ids().to_vec();
        drop(selected);
        let staged_pool: Vec<u64> = engine
            .index
            .pool_scored_slice(&ws.scratch)
            .iter()
            .map(|&(_, internal)| engine.index.ext_id(internal))
            .collect();

        let mut legacy_scratch: DenseScratch = engine.index.new_scratch();
        let mut legacy_menu = Vec::with_capacity(2);
        engine
            .index
            .search_into(
                "checkpoint timeout",
                2,
                &mut legacy_scratch,
                &mut legacy_menu,
            )
            .unwrap();
        let mut legacy_pool = Vec::new();
        engine
            .index
            .pool_scored_ids_into(&legacy_scratch, &mut legacy_pool);

        assert_eq!(staged_pool, legacy_pool);
        assert_eq!(staged_menu, legacy_menu);
    }

    #[test]
    fn telemetry_does_not_change_results_and_delivery_is_grounded() {
        let engine = GenEngine::build(&passages(), false, FrozenProfile::Pooled);
        let witnesses = vec![vec![SpanWitness {
            passage_id: 1,
            start_byte: 0,
            end_byte: 8,
            requires_attachment: false,
        }]];
        let mut plain_ws = engine.workspace();
        let mut off = TelemetryOff;
        let plain = engine
            .run(plan(), &mut plain_ws, &witnesses, &[], &mut off)
            .unwrap();
        let plain_menu = plain.menu_ids().to_vec();
        let plain_pack = plain.packed_ids().to_vec();
        let plain_complete = plain.summary.complete;

        let mut observed_ws = engine.workspace();
        let mut observed = StageTelemetry::default();
        let observed_result = engine
            .run(plan(), &mut observed_ws, &witnesses, &[], &mut observed)
            .unwrap();
        assert_eq!(plain_menu, observed_result.menu_ids());
        assert_eq!(plain_pack, observed_result.packed_ids());
        assert_eq!(plain_complete, observed_result.summary.complete);
        assert_eq!(
            observed.returned_menu_size as usize,
            observed_result.menu_ids().len()
        );
        assert_eq!(
            observed.used_items as usize,
            observed_result.packed_ids().len()
        );
        assert_eq!(
            observed.mechanism[MechanismId::M01_3Menu as usize].evaluated,
            1
        );
        assert_eq!(
            observed.mechanism[MechanismId::M01_3Pack as usize].evaluated,
            1
        );
        assert_eq!(
            observed.mechanism[MechanismId::M01_3Menu as usize].triggered,
            0,
            "this fixture's coverage ordering is already the lexical ordering"
        );
        assert_eq!(
            observed.mechanism[MechanismId::M01_3Menu as usize].output_changes,
            0
        );
    }

    #[test]
    fn bounded_trace_observes_all_three_pipeline_stages_without_changing_output() {
        let engine = GenEngine::build(&passages(), false, FrozenProfile::Pooled);
        let mut workspace = engine.workspace();
        let mut aggregate = StageTelemetry::default();
        let mut trace_storage = [TraceEvent::default(); 256];
        let mut trace = TraceTelemetrySink::new(&mut aggregate, &mut trace_storage);
        let witnesses = vec![vec![SpanWitness {
            passage_id: 1,
            start_byte: 0,
            end_byte: 8,
            requires_attachment: false,
        }]];
        let result = engine
            .run(plan(), &mut workspace, &witnesses, &[], &mut trace)
            .unwrap();

        assert_eq!(result.menu_ids(), &[1, 2]);
        assert_eq!(result.packed_ids(), &[1, 2]);
        assert!(result.summary.complete);
        assert_eq!(trace.dropped_events(), 0);
        assert!(trace
            .events()
            .iter()
            .any(|e| e.kind == TraceKind::CandidatePool));
        assert!(trace.events().iter().any(|e| e.kind == TraceKind::Menu));
        assert!(trace
            .events()
            .iter()
            .any(|e| e.kind == TraceKind::EvidenceItem));
        assert_eq!(trace.aggregate().returned_menu_size, 2);
    }

    #[test]
    fn frozen_profiles_have_distinct_fixed_configurations() {
        let qps = FrozenProfile::Qps.config();
        let pooled = FrozenProfile::Pooled.config();
        let gen = FrozenProfile::Gen.config();
        let meta = FrozenProfile::GenMeta.config();
        assert!(qps.m01_menu_lambda.is_none());
        assert_eq!(pooled.m01_menu_lambda, Some(0.25));
        assert_eq!(pooled.m01_pack_alpha, Some(0.25));
        assert_eq!(gen.m01_pack_alpha, Some(0.10));
        assert_eq!(gen.m05_passive_max_window, Some(6));
        assert_eq!(meta.m06_meta_mode, crate::engine::TemporalMode::HardFilter);
        assert_eq!(FrozenProfile::ALL.len(), 6);
    }
}

impl QueryWorkspace {
    /// W1 storage report of the winner arrays (feature `w1_active`).
    pub fn w1_storage(&self) -> crate::direct_runtime::W1Storage {
        self.scratch.w1_storage()
    }

    /// IDX-COLD-01: positional decoder workspace bytes held by this workspace (research).
    pub fn pos_buf_bytes(&self) -> usize {
        self.scratch.pos_buf_bytes()
    }

    /// W1 shadow statistics (zero when the shadow is off).
    pub fn w1s_stats(&self) -> crate::direct_runtime::W1ShadowStats {
        self.scratch.w1s_stats()
    }

    /// W1 counters (feature `w1_active`).
    pub fn w1_counters(&self) -> crate::direct_runtime::W1Counters {
        self.scratch.w1_counters()
    }
}

// ---------------------------------------------------------------------------------------------
// W1 focused closure (test-only): public observation contract of the active-width storage.
// ---------------------------------------------------------------------------------------------
#[cfg(all(test, feature = "w1_active"))]
mod w1_contract_tests {
    use super::*;
    use crate::pack_eval::PassageRecord;
    use crate::telemetry::TelemetryOff;
    use crate::v3_math::V3Config;

    fn docs(n: usize) -> Vec<PassageRecord> {
        (0..n)
            .map(|i| PassageRecord {
                id: i as u64 + 1,
                title: String::new(),
                text: format!(
                    "alpha beta doc{i} gamma delta record{i} shared token {}",
                    i % 3
                ),
                attachment_bytes: 0,
                validity_from_ms: None,
                validity_to_ms: None,
                revision_group: None,
                is_stale_revision: false,
            })
            .collect()
    }

    fn plan(q: &str) -> QueryPlan<'_> {
        QueryPlan {
            query: q,
            pool: CandidatePoolPolicy::ExactLimit(150),
            menu_depth: 24,
            budget: DeliveryBudget {
                items: 24,
                bytes: 32_768,
                tokens: Some(1_500),
            },
        }
    }

    fn query(words: usize) -> String {
        const W: [&str; 6] = ["alpha", "gamma", "shared", "token", "beta", "delta"];
        (0..words)
            .map(|j| W[j % W.len()])
            .collect::<Vec<_>>()
            .join(" ")
    }

    /// Public observation of a query: pool documents with their borrowed group strengths.
    fn features(
        e: &GenEngine,
        ws: &mut QueryWorkspace,
        q: &str,
    ) -> Option<Vec<(u64, f64, Vec<f32>)>> {
        let mut off = TelemetryOff;
        let scored = e.acquire_score(plan(q), ws, &mut off).ok()?;
        let mut out = Vec::new();
        scored.pool_features_into(&mut out);
        Some(out)
    }

    #[test]
    fn observations_after_refused_queries_equal_a_fresh_workspace() {
        let e = GenEngine::build_v3(&docs(40), true, V3Config::v3_ab()).unwrap();
        let mut ws = e.workspace();
        let f1 = features(&e, &mut ws, &query(5)).expect("width 5 is admitted");
        assert!(!f1.is_empty());
        assert!(
            f1.iter().all(|(_, _, s)| s.len() == 5),
            "observations carry the query width"
        );
        assert!(
            features(&e, &mut ws, "").is_none(),
            "empty query is refused"
        );
        let long = (0..33)
            .map(|j| format!("w{j}"))
            .collect::<Vec<_>>()
            .join(" ");
        assert!(
            features(&e, &mut ws, &long).is_none(),
            "oversize query is refused"
        );
        // Width 16 after refusals, then width 3: each equals a fresh workspace on the same engine.
        let f16 = features(&e, &mut ws, &query(16)).expect("width 16");
        let f16_fresh = features(&e, &mut e.workspace(), &query(16)).expect("fresh width 16");
        assert_eq!(f16, f16_fresh);
        assert!(f16.iter().all(|(_, _, s)| s.len() == 16));
        let f3 = features(&e, &mut ws, &query(3)).expect("width 3");
        let f3_fresh = features(&e, &mut e.workspace(), &query(3)).expect("fresh width 3");
        assert_eq!(f3, f3_fresh);
        assert!(f3.iter().all(|(_, _, s)| s.len() == 3));
        println!("W1_CONTRACT {{\"test\":\"after_refused\",\"pool_docs_w5\":{},\"pool_docs_w16\":{},\"pool_docs_w3\":{}}}", f1.len(), f16.len(), f3.len());
    }

    #[test]
    fn oversized_request_is_bounded_by_the_query_stride() {
        let e = GenEngine::build_v3(&docs(40), true, V3Config::v3_ab()).unwrap();
        let mut ws = e.workspace();
        let mut off = TelemetryOff;
        let scored = e
            .acquire_score(plan(&query(5)), &mut ws, &mut off)
            .expect("width 5");
        drop(scored);
        assert_eq!(
            ws.w1_storage().stride,
            5,
            "the query addresses by its own width"
        );
        // Legitimate request: the query's own width, for an arbitrary document row.
        let legit = e.index.doc_winners_scores(&ws.scratch, 1, 5);
        assert_eq!(legit.len(), 5);
        // Oversized request: bounded by the stride (the fixed-width contract returned min(request, 32)).
        let over = e.index.doc_winners_scores(&ws.scratch, 1, 32);
        assert_eq!(
            over.len(),
            5,
            "no read crosses into the next document's row"
        );
        assert_eq!(over, legit);
        // Last document row, last group of the query.
        let last = e.index.doc_winners_scores(&ws.scratch, 39, 5);
        assert_eq!(last.len(), 5);
        println!("W1_CONTRACT {{\"test\":\"oversized_bounded\",\"stride\":5,\"legit_len\":{},\"oversized_len\":{},\"last_row_len\":{}}}", legit.len(), over.len(), last.len());
    }
}

// Contrast for the fixed-width (O1) contract: an oversized request returns the fixed 32-group row.
#[cfg(all(test, feature = "o1_compact", not(feature = "w1_active")))]
mod o1_contract_contrast {
    use super::*;
    use crate::pack_eval::PassageRecord;
    use crate::telemetry::TelemetryOff;
    use crate::v3_math::V3Config;

    #[test]
    fn fixed_width_oversized_request_returns_the_fixed_row() {
        let docs: Vec<PassageRecord> = (0..40)
            .map(|i| PassageRecord {
                id: i as u64 + 1,
                title: String::new(),
                text: format!(
                    "alpha beta doc{i} gamma delta record{i} shared token {}",
                    i % 3
                ),
                attachment_bytes: 0,
                validity_from_ms: None,
                validity_to_ms: None,
                revision_group: None,
                is_stale_revision: false,
            })
            .collect();
        let e = GenEngine::build_v3(&docs, true, V3Config::v3_ab()).unwrap();
        let mut ws = e.workspace();
        let mut off = TelemetryOff;
        let q = "alpha gamma shared token beta";
        let plan = QueryPlan {
            query: q,
            pool: CandidatePoolPolicy::ExactLimit(150),
            menu_depth: 24,
            budget: DeliveryBudget {
                items: 24,
                bytes: 32_768,
                tokens: Some(1_500),
            },
        };
        let scored = e.acquire_score(plan, &mut ws, &mut off).expect("width 5");
        drop(scored);
        let legit = e.index.doc_winners_scores(&ws.scratch, 1, 5);
        let over = e.index.doc_winners_scores(&ws.scratch, 1, 32);
        assert_eq!(legit.len(), 5);
        assert_eq!(
            over.len(),
            32,
            "fixed-width contract: the full 32-group row"
        );
        assert_eq!(&over[..5], legit);
        println!(
            "W1_CONTRACT fixed_width_contrast legit_len=5 oversized_len={}",
            over.len()
        );
    }
}

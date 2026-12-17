//! Stage R3: Canonical Counterfactual Action Forks (`DR-A0..DR-A6`),
//! Multi-Outcome Consequence Vector Predictors (`CE0..CE6`),
//! Exact Matched-Budget Frontier (`RC0..RC11`),
//! Sound Certified Computational Stopping (`CS0..CS7`, `StopReason`),
//! and Minimal Composition Factorial (`MIN0..MIN8`).
//!
//! Strict Invariants:
//! - Pre-action predictors use ONLY pre-action candidate features (`base_x` [34] + cheap
//!   pre-action doc telemetry [6] = `pre_action_x` [40]); ZERO post-action witness features (`sit_h`).
//! - Causal mode (`ExecutionMode::CausalPrefixOnly`) uses strictly prefix-only features,
//!   prefix-only witnesses, and NEVER skips Pass-1 frozen witness writes on `STOP_CERTIFIED`.
//! - Fit & calibrate strictly on `DA-ACQ (475)` (5-fold grouped OOF) and `DA-CAL (163)`
//!   (`CAL_TUNE=69` / `CAL_FREEZE=94`). Zero access to `DA-SELECT`, `DA-FRESH`, `Atlas-Q`, `SciER`.

use std::collections::BTreeMap;

use crate::acquisition::{
    acquire_witness_relationships_fast, AcquisitionConfig, OperationalCandidate,
    OperationalDocument,
};
use crate::corpus_synth::EntityClass;
use crate::demand_driven::DemandConfig;
use crate::eligibility::{
    compute_candidate_delta, finalize_post_correction_decisions, CandidateCorrectionDelta,
    EligibilityConfig, SelectivePolicy,
};
use crate::exact_register::{ExactWitnessRegister, ExecutionMode, WitnessReadBundle};
use crate::head_abi::ComposedCapsule;
use crate::integrity::{compute_candidate_delta_with_provenance, ScopeRetentionPolicy};
use crate::json::Json;
use crate::kernel_m2::{stable_log_softmax_4, stable_sigmoid, RecognitionDisposition};
use crate::regime::{
    evaluate_regime_hook, ObservableRegimeClass, ObservableRegimeTelemetry, RegimeModulation,
    RegimePolicy,
};
use crate::wm01d_eval::{
    aggregate_counts, grouped_component_bootstrap, score_dispositions_on_doc, AggregateMetrics,
    BootstrapCi, DocTransitionCounts, LoadedPartition,
};
use crate::wm01d_features::{
    distinct_phys_groups_count, extract_cand_base_features, extract_situational_features,
    trim_slice, DocFeatureContext, D_CAND_BASE,
};
use crate::wm01d_math::{
    calibration_metrics, fit_logistic_irls, fit_ridge, sigmoid, StandardizedLinearModel,
};

pub const LAMBDA_DAMAGE: f64 = 2.0;
pub const DEFAULT_COST_MU: f64 = 0.001;
pub const D_PRE_DOC_TELEM: usize = 6;
pub const D_PRE_ACTION: usize = D_CAND_BASE + D_PRE_DOC_TELEM;
pub const NUM_CANONICAL_ACTIONS: usize = 7;
pub const BUDGET_TARGETS: [f64; 8] = [0.10, 0.20, 0.30, 0.35, 0.50, 0.60, 0.80, 1.00];

// ============================================================================
// 1. Canonical Action Space (`DR-A0..DR-A6`) & Stop Reason Taxonomy
// ============================================================================

/// Canonical computational recruitment action forks (`DR-A0..DR-A6`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum CanonicalAction {
    /// `DR-A0`: Stop / Frozen Pass-1 disposition (zero memory lookup cost).
    DrA0StopFrozen = 0,
    /// `DR-A1`: `AQ0` exact surface witness retrieval only.
    DrA1Aq0Exact = 1,
    /// `DR-A2`: `AQ0 + AQ2` exact surface + explicit alias retrieval.
    DrA2Aq0Aq2Alias = 2,
    /// `DR-A3`: `DD4` (`AQ0 + AQ2 + AQ7` narrow exact+alias+conflict).
    DrA3Dd4 = 3,
    /// `DR-A4`: `DD3` (`AQ0..AQ7` full exact acquisition).
    DrA4Dd3All = 4,
    /// `DR-A5`: Bounded Disagreement-Checked `DD4` (capped witnesses `k_read=2` + strict conflict abstention).
    DrA5BoundedDisagreementDd4 = 5,
    /// `DR-A6`: 2-step Scout-then-Probe (`DR-A1` scout first; escalate to `DR-A3` only if inconclusive & ambiguous).
    DrA6TwoStepScoutThenProbe = 6,
}

impl CanonicalAction {
    pub const ALL: [Self; NUM_CANONICAL_ACTIONS] = [
        Self::DrA0StopFrozen,
        Self::DrA1Aq0Exact,
        Self::DrA2Aq0Aq2Alias,
        Self::DrA3Dd4,
        Self::DrA4Dd3All,
        Self::DrA5BoundedDisagreementDd4,
        Self::DrA6TwoStepScoutThenProbe,
    ];

    #[inline]
    pub const fn index(self) -> usize {
        self as usize
    }

    pub const fn from_index(idx: usize) -> Self {
        match idx {
            0 => Self::DrA0StopFrozen,
            1 => Self::DrA1Aq0Exact,
            2 => Self::DrA2Aq0Aq2Alias,
            3 => Self::DrA3Dd4,
            4 => Self::DrA4Dd3All,
            5 => Self::DrA5BoundedDisagreementDd4,
            _ => Self::DrA6TwoStepScoutThenProbe,
        }
    }

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::DrA0StopFrozen => "DR-A0_STOP_FROZEN",
            Self::DrA1Aq0Exact => "DR-A1_AQ0_EXACT",
            Self::DrA2Aq0Aq2Alias => "DR-A2_AQ0_AQ2_ALIAS",
            Self::DrA3Dd4 => "DR-A3_DD4_AQ0_AQ2_AQ7",
            Self::DrA4Dd3All => "DR-A4_DD3_ALL_AQ0_TO_AQ7",
            Self::DrA5BoundedDisagreementDd4 => "DR-A5_BOUNDED_DISAGREEMENT_DD4",
            Self::DrA6TwoStepScoutThenProbe => "DR-A6_TWO_STEP_SCOUT_PROBE",
        }
    }

    pub fn acq_config(self) -> AcquisitionConfig {
        match self {
            Self::DrA0StopFrozen => AcquisitionConfig::NONE,
            Self::DrA1Aq0Exact => AcquisitionConfig::AQ0_ONLY,
            Self::DrA2Aq0Aq2Alias => AcquisitionConfig {
                aq0_exact: true,
                aq2_alias: true,
                ..AcquisitionConfig::NONE
            },
            Self::DrA3Dd4
            | Self::DrA5BoundedDisagreementDd4
            | Self::DrA6TwoStepScoutThenProbe => AcquisitionConfig {
                aq0_exact: true,
                aq2_alias: true,
                aq7_competing: true,
                ..AcquisitionConfig::NONE
            },
            Self::DrA4Dd3All => AcquisitionConfig::ALL,
        }
    }
}

/// Typed computational stopping reason taxonomy (`CS0..CS7`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum StopReason {
    /// Mathematically proven argmax, `tau_defer`, `tau_u`, and `BC1` invariance under worst-case perturbation bounds.
    StopCertified = 0,
    /// Learned utility or heuristic policy chose not to recruit (`U_hat <= 0`, `EIG < tau`, etc.).
    StopPolicy = 1,
    /// Recruitment budget / empirical quantile limit exhausted.
    StopBudget = 2,
    /// Entered retrieval (`AT1` / empty bucket / zero eligible witnesses), no actionable evidence found.
    StopNoEvidence = 3,
    /// Vetoed or constrained by Integrity / Intervention Authority (scope, conflict, OOO preservation, zero-evidence).
    StopAuthority = 4,
}

impl StopReason {
    pub const ALL: [Self; 5] = [
        Self::StopCertified,
        Self::StopPolicy,
        Self::StopBudget,
        Self::StopNoEvidence,
        Self::StopAuthority,
    ];

    pub const fn index(self) -> usize {
        self as usize
    }

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::StopCertified => "STOP_CERTIFIED",
            Self::StopPolicy => "STOP_POLICY",
            Self::StopBudget => "STOP_BUDGET",
            Self::StopNoEvidence => "STOP_NO_EVIDENCE",
            Self::StopAuthority => "STOP_AUTHORITY",
        }
    }
}

// ============================================================================
// 2. Strictly Pre-Action Feature Extraction & Counterfactual Action Forking
// ============================================================================

/// Cheap pre-action document-level initialization telemetry & cost summary.
#[derive(Clone, Debug, Default)]
pub struct PreActionDocSummary {
    pub doc_adm_count: usize,
    pub doc_p6_count: usize,
    pub doc_init_costs: [f64; NUM_CANONICAL_ACTIONS],
    pub doc_init_witness_writes: [usize; NUM_CANONICAL_ACTIONS],
    pub doc_init_index_edges: [usize; NUM_CANONICAL_ACTIONS],
}

/// Exact downstream counterfactual outcome for a single `(candidate, action)` pair.
#[derive(Clone, Debug)]
pub struct ActionOutcomeRecord {
    pub action: CanonicalAction,
    pub r: i32,
    pub l: i32,
    pub a: i32,
    pub f: i32,
    pub u: i32,
    pub c_marginal_postings: f64,
    pub doc_init_cost: f64,
    pub u_event_lambda2: f64,
    pub post_disp: RecognitionDisposition,
    pub post_best_tp: f64,
    pub post_u: f64,
    pub g_entity: f64,
    pub abstained_conflict: bool,
    pub witnesses_read: usize,
    pub witnesses_used: usize,
    pub downstream_bc1_or_u4_changed: bool,
    pub deferral_changed: bool,
    pub escalated_to_probe: bool,
    pub step1_scout_postings: f64,
    pub step2_probe_postings: f64,
}

impl ActionOutcomeRecord {
    #[inline]
    pub fn u_cost(&self, mu: f64) -> f64 {
        self.u_event_lambda2 - mu * self.c_marginal_postings
    }
}

/// Candidate counterfactual trace record with STRICTLY pre-action features only (`NO sit_h`!).
#[derive(Clone, Debug)]
pub struct R3CandidateTraceRecord {
    pub doc_idx: usize,
    pub doc_id: String,
    pub cand_idx: usize,
    pub fold_id: usize,
    pub cal_sub: Option<String>,
    pub source_stratum: String,
    pub component_root_id: String,
    pub is_craft: bool,
    pub partially_annotated: bool,
    pub base_x: [f64; D_CAND_BASE],
    pub pre_doc_x: [f64; D_PRE_DOC_TELEM],
    pub pre_action_x: [f64; D_PRE_ACTION],
    pub frozen_z_e: f64,
    pub frozen_q: f64,
    pub frozen_z_t: [f64; 4],
    pub frozen_r_probs: [f64; 4],
    pub frozen_z_u: f64,
    pub frozen_u: f64,
    pub frozen_best_type: EntityClass,
    pub frozen_best_tp: f64,
    pub frozen_second_tp: f64,
    pub frozen_disp: RecognitionDisposition,
    pub tok_len: u32,
    pub eig_proxy: f64,
    pub uncertainty_score: f64,
    pub entropy_score: f64,
    pub true_class_k4: Option<usize>,
    pub gold_entity_sup: Option<bool>,
    pub overlaps_gold: bool,
    pub doc_adm_count: usize,
    pub outcomes: [ActionOutcomeRecord; NUM_CANONICAL_ACTIONS],
}

impl R3CandidateTraceRecord {
    pub fn oracle_best_action(&self, mu: f64, allowed: &[CanonicalAction]) -> CanonicalAction {
        let mut best_a = allowed[0];
        let mut best_u = self.outcomes[best_a.index()].u_cost(mu);
        for &a in &allowed[1..] {
            let u = self.outcomes[a.index()].u_cost(mu);
            if u > best_u + 1e-12 {
                best_u = u;
                best_a = a;
            }
        }
        best_a
    }

    pub fn oracle_best_u(&self, mu: f64, allowed: &[CanonicalAction]) -> f64 {
        let a = self.oracle_best_action(mu, allowed);
        self.outcomes[a.index()].u_cost(mu)
    }
}

/// Extract strictly pre-action candidate features (`base_x[34]`, `pre_doc_x[6]`, `pre_action_x[40]`).
/// Never inspects post-action witness bundles (`sit_h`).
pub fn extract_pre_action_features(
    cand: &OperationalCandidate,
    doc: &OperationalDocument,
    ctx: &DocFeatureContext,
    cand_idx: usize,
    mode: ExecutionMode,
    pre_doc_adm_density: f64,
    pre_doc_def_frac: f64,
    pre_doc_mean_q: f64,
) -> (
    [f64; D_CAND_BASE],
    [f64; D_PRE_DOC_TELEM],
    [f64; D_PRE_ACTION],
) {
    let base_x = extract_cand_base_features(cand, &doc.text, ctx, cand_idx, mode);
    let surf = trim_slice(&doc.text, cand.start_byte, cand.end_byte);
    let has_alias_cue = if base_x[20] > 0.5
        || base_x[24] > 0.5
        || (cand.tok_len() >= 2 && surf.len() >= 6)
    {
        1.0
    } else {
        0.0
    };
    let is_frozen_confident = matches!(cand.frozen_disposition, RecognitionDisposition::EntityTyped(_))
        && (cand.best_type_prob >= 0.68 || cand.type_margin() >= 0.35);
    let is_ooo_frozen =
        matches!(cand.frozen_disposition, RecognitionDisposition::EntityOutOfOntology);

    let pre_doc_x = [
        pre_doc_adm_density.clamp(0.0, 1.0),
        pre_doc_def_frac.clamp(0.0, 1.0),
        pre_doc_mean_q.clamp(0.0, 1.0),
        if is_frozen_confident { 1.0 } else { 0.0 },
        if is_ooo_frozen { 1.0 } else { 0.0 },
        has_alias_cue,
    ];

    let mut pre_action_x = [0.0f64; D_PRE_ACTION];
    pre_action_x[..D_CAND_BASE].copy_from_slice(&base_x);
    pre_action_x[D_CAND_BASE..].copy_from_slice(&pre_doc_x);
    (base_x, pre_doc_x, pre_action_x)
}

#[inline]
fn outcome_class_at_cand(
    disp: RecognitionDisposition,
    gold_entity_sup: Option<bool>,
    true_class: Option<usize>,
    partially_annotated: bool,
    overlaps_gold: bool,
    is_craft: bool,
) -> (bool, bool, bool) {
    let RecognitionDisposition::EntityTyped(cls) = disp else {
        return (false, false, false);
    };
    if is_craft {
        return (false, true, false);
    }
    match (gold_entity_sup, true_class) {
        (Some(true), Some(tk)) => {
            if cls.index() == tk {
                (true, false, false)
            } else {
                (false, true, false)
            }
        }
        (Some(true), None) => (false, true, false),
        (Some(false), _) => (false, true, false),
        (None, _) => {
            if partially_annotated && !overlaps_gold {
                (false, false, true)
            } else {
                (false, true, false)
            }
        }
    }
}

#[inline]
fn top2_margin_from_probs(probs: &[f64; 4]) -> f64 {
    let mut b1 = 0.0f64;
    let mut b2 = 0.0f64;
    for &p in probs {
        if p > b1 {
            b2 = b1;
            b1 = p;
        } else if p > b2 {
            b2 = p;
        }
    }
    (b1 - b2).max(0.0)
}

/// Evaluate whether `DR-A1` scout conclusively resolved `c` or needs escalation to `DR-A3`.
/// Strictly operational (zero gold!): stops at `DR-A1` only when frozen-confident without
/// conflict OR when `AQ0` already provides >= 2 agreeing witnesses with strong post-margin;
/// otherwise escalates to `DR-A3` (`AQ2 + AQ7`) to check aliases and competing-binding conflicts.
#[inline]
pub fn should_escalate_dr_a6_after_scout(
    cand: &OperationalCandidate,
    bundle_a1: &WitnessReadBundle,
    delta_a1: &CandidateCorrectionDelta,
    post_r_probs_a1: &[f64; 4],
    post_best_tp_a1: f64,
    cap: &ComposedCapsule,
) -> bool {
    if !cand.admitted_post_bc1
        || matches!(
            cand.frozen_disposition,
            RecognitionDisposition::EntityOutOfOntology
        )
    {
        return false;
    }
    if delta_a1.preserved_frozen
        && delta_a1.g_entity == 0.0
        && !delta_a1.abstained_conflict
        && !bundle_a1.witnesses.is_empty()
    {
        return false;
    }
    if bundle_a1.witnesses.is_empty() {
        return cand.frozen_disposition == RecognitionDisposition::EntityTypeUnknown
            || cand.best_type_prob < 0.68
            || cand.type_margin() < 0.30;
    }
    // Non-empty scout: require >= 2 agreeing witnesses and decisive margin to stop at DR-A1;
    // single-witness or ambiguous scout escalates to DR-A3 for AQ2 corroboration & AQ7 conflict check.
    let post_margin = top2_margin_from_probs(post_r_probs_a1);
    delta_a1.abstained_conflict
        || delta_a1.g_entity == 0.0
        || delta_a1.witness_count_used < 2
        || post_best_tp_a1 < (cap.tau_defer + 0.14)
        || post_margin < 0.35
}

fn eval_single_cand_decision(
    cand: &OperationalCandidate,
    delta: &CandidateCorrectionDelta,
    cap: &ComposedCapsule,
) -> (RecognitionDisposition, f64, [f64; 4], f64, bool, bool) {
    let res = finalize_post_correction_decisions(
        std::slice::from_ref(cand),
        std::slice::from_ref(delta),
        cap,
        true,
    );
    let p = &res[0];
    let bc1_or_u4_changed = p.bc1_changed_by_cascade
        || (p.bc1_suppressed != cand.bc1_suppressed)
        || ((p.post_u < cap.tau_u) != (cand.u < cap.tau_u));
    let def_changed = (p.post_disposition == RecognitionDisposition::EntityTypeUnknown)
        != (cand.frozen_disposition == RecognitionDisposition::EntityTypeUnknown);
    (
        p.post_disposition,
        p.post_best_tp,
        p.post_r_probs,
        p.post_u,
        bc1_or_u4_changed,
        def_changed,
    )
}

fn compute_a5_bounded_disagreement_delta(
    cand: &OperationalCandidate,
    bundle: &WitnessReadBundle,
    regime: &RegimeModulation,
) -> CandidateCorrectionDelta {
    let mut cfg_a5 = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    cfg_a5.conflict_ratio = 0.30;
    cfg_a5.single_reliable_floor = 0.64;

    // Require strict corroboration (>= 2 agreeing witnesses or strong exact/alias)
    let mut strict_regime = *regime;
    strict_regime.require_strict_corroboration = true;

    // Cap witnesses read to <= 2 (bounded disagreement-checked)
    let mut capped = bundle.clone();
    if capped.witnesses.len() > 2 {
        capped.witnesses.truncate(2);
    }
    let mut d = compute_candidate_delta(cand, &capped, &cfg_a5, &strict_regime);
    d.witness_count_read = capped.witnesses.len();
    d
}

fn build_doc_summary_and_registers(
    doc: &OperationalDocument,
    mode: ExecutionMode,
) -> (
    PreActionDocSummary,
    [Option<ExactWitnessRegister>; 4],
    [BTreeMap<usize, usize>; 4],
) {
    let offline = mode == ExecutionMode::OfflineSymmetric;
    let base_reg_cfg = DemandConfig::dd3_cap3_exact(mode).reg_cfg;
    let adm_cnt = doc.candidates.iter().filter(|c| c.admitted_post_bc1).count();

    let cfgs = [
        CanonicalAction::DrA1Aq0Exact.acq_config(),
        CanonicalAction::DrA2Aq0Aq2Alias.acq_config(),
        CanonicalAction::DrA3Dd4.acq_config(),
        CanonicalAction::DrA4Dd3All.acq_config(),
    ];

    let mut summary = PreActionDocSummary {
        doc_adm_count: adm_cnt,
        doc_p6_count: doc.candidates.len(),
        ..Default::default()
    };
    let mut regs: [Option<ExactWitnessRegister>; 4] = [None, None, None, None];
    let mut edge_cnts: [BTreeMap<usize, usize>; 4] = [
        BTreeMap::new(),
        BTreeMap::new(),
        BTreeMap::new(),
        BTreeMap::new(),
    ];

    for (slot, acq_cfg) in cfgs.iter().enumerate() {
        let mut rcfg = base_reg_cfg;
        rcfg.acq_cfg = *acq_cfg;
        let (rels, _) = acquire_witness_relationships_fast(doc, acq_cfg, rcfg.min_witness_q, offline);
        let mut ec = BTreeMap::new();
        for r in &rels {
            *ec.entry(r.target_cand_idx).or_insert(0) += 1;
        }
        let mut reg = ExactWitnessRegister::new(rcfg);
        reg.load_relationships(&rels);
        let mut writes = 0usize;
        if offline {
            for c in &doc.candidates {
                if reg.write_frozen_witness(c) {
                    writes += 1;
                }
            }
        }
        let act_idx = slot + 1;
        summary.doc_init_index_edges[act_idx] = rels.len();
        summary.doc_init_witness_writes[act_idx] = writes;
        summary.doc_init_costs[act_idx] = (rels.len() + writes) as f64;
        regs[slot] = Some(reg);
        edge_cnts[slot] = ec;
    }

    // DR-A5 shares DR-A3 init cost
    summary.doc_init_index_edges[5] = summary.doc_init_index_edges[3];
    summary.doc_init_witness_writes[5] = summary.doc_init_witness_writes[3];
    summary.doc_init_costs[5] = summary.doc_init_costs[3];
    // DR-A6 initializes DR-A1 first; incremental DR-A3 init is paid per-doc if needed
    summary.doc_init_index_edges[6] = summary.doc_init_index_edges[1];
    summary.doc_init_witness_writes[6] = summary.doc_init_witness_writes[1];
    summary.doc_init_costs[6] = summary.doc_init_costs[1];

    (summary, regs, edge_cnts)
}

/// Extract canonical `DR-A0..DR-A6` counterfactual action traces for a partition (`DA-ACQ` or `DA-CAL`).
/// Enforces strictly pre-action features and exact causal ordering when `mode == CausalPrefixOnly`.
pub fn extract_r3_traces_for_partition(
    part: &LoadedPartition,
    cap: &ComposedCapsule,
    mode: ExecutionMode,
) -> Vec<R3CandidateTraceRecord> {
    let mut records = Vec::new();
    let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    let causal_only = mode == ExecutionMode::CausalPrefixOnly;

    for (di, (doc, truth)) in part.op_docs.iter().zip(part.truths.iter()).enumerate() {
        let ctx = DocFeatureContext::build(doc, mode);
        let (off_telemetry, off_regime) = if causal_only {
            (ObservableRegimeTelemetry::default(), RegimeModulation::default())
        } else {
            evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, doc)
        };

        let mut span_to_truth: BTreeMap<(u32, u32), usize> = BTreeMap::new();
        let mut gold_spans: Vec<(u32, u32)> = Vec::new();
        for (oi, o) in truth.occurrences.iter().enumerate() {
            let key = (o.start_byte, o.end_byte);
            match span_to_truth.get(&key) {
                Some(&prev) if truth.occurrences[prev].entity_sup && !o.entity_sup => {}
                _ => {
                    span_to_truth.insert(key, oi);
                }
            }
            if o.entity_sup {
                gold_spans.push(key);
            }
        }

        let (doc_summary, mut regs, edge_cnts) = build_doc_summary_and_registers(doc, mode);

        // Precompute offline doc telemetry when OfflineSymmetric
        let tok_n = doc.tokens.len().max(1) as f64;
        let off_adm_density = doc_summary.doc_adm_count as f64 / tok_n;
        let off_def_frac = off_telemetry.pass1_deferred_fraction;
        let off_mean_q = off_telemetry.pass1_mean_q_admitted;

        let mut pref_adm = 0usize;
        let mut pref_def = 0usize;
        let mut pref_sum_q = 0.0f64;

        for (ci, c) in doc.candidates.iter().enumerate() {
            if !c.admitted_post_bc1 {
                continue;
            }
            pref_adm += 1;
            if c.frozen_disposition == RecognitionDisposition::EntityTypeUnknown {
                pref_def += 1;
            }
            pref_sum_q += c.q;

            let (doc_adm_dens, doc_def_fr, doc_mq, regime) = if causal_only {
                let ooo_f = ctx.obs_ooo_frac_before[ci];
                let rep_f = ctx.obs_repeat_frac_before[ci];
                let gain = ((1.0 - 0.65 * ooo_f).clamp(0.35, 1.0)
                    * (0.75 + 0.25 * rep_f).clamp(0.75, 1.0))
                .clamp(0.35, 1.0);
                let rm = RegimeModulation {
                    policy: RegimePolicy::Rg3ContinuousRegimeModulated,
                    regime_class: ObservableRegimeClass::MixedSectionNarrative,
                    gain_scale: gain,
                    preserve_floor_shift: (0.10 * ooo_f).clamp(0.0, 0.08),
                    require_strict_corroboration: ooo_f >= 0.40,
                };
                let pref_tok = (c.tok_end as usize).max(1) as f64;
                (
                    pref_adm as f64 / pref_tok,
                    pref_def as f64 / pref_adm.max(1) as f64,
                    pref_sum_q / pref_adm.max(1) as f64,
                    rm,
                )
            } else {
                (off_adm_density, off_def_frac, off_mean_q, off_regime)
            };

            let (base_x, pre_doc_x, pre_action_x) = extract_pre_action_features(
                c,
                doc,
                &ctx,
                ci,
                mode,
                doc_adm_dens,
                doc_def_fr,
                doc_mq,
            );

            let opt_o = span_to_truth
                .get(&(c.start_byte, c.end_byte))
                .map(|&oi| &truth.occurrences[oi]);
            let overlaps_gold = gold_spans.iter().any(|&(gs, ge)| {
                (c.start_byte, c.end_byte) != (gs, ge) && c.start_byte < ge && gs < c.end_byte
            });
            let gold_entity_sup = opt_o.map(|o| o.entity_sup);
            let true_class_k4 = if !truth.is_craft {
                opt_o
                    .filter(|o| o.entity_sup && o.type_sup)
                    .and_then(|o| o.mapped_type)
                    .map(|mt| mt.index())
            } else {
                None
            };

            let (tp0, fp0, unk0) = outcome_class_at_cand(
                c.frozen_disposition,
                gold_entity_sup,
                true_class_k4,
                truth.partially_annotated,
                overlaps_gold,
                truth.is_craft,
            );

            // Read bundles & deltas for A1..A4
            let b1 = regs[0].as_ref().unwrap().read_eligible_witnesses(c);
            let b2 = regs[1].as_ref().unwrap().read_eligible_witnesses(c);
            let b3 = regs[2].as_ref().unwrap().read_eligible_witnesses(c);
            let b4 = regs[3].as_ref().unwrap().read_eligible_witnesses(c);

            let d0 = CandidateCorrectionDelta::zero(ci, 0, false, true);
            let d1 = compute_candidate_delta(c, &b1, &sel_cfg, &regime);
            let d2 = compute_candidate_delta(c, &b2, &sel_cfg, &regime);
            let d3 = compute_candidate_delta(c, &b3, &sel_cfg, &regime);
            let d4 = compute_candidate_delta(c, &b4, &sel_cfg, &regime);
            let d5 = compute_a5_bounded_disagreement_delta(c, &b3, &regime);

            // Marginal postings cost (in Causal mode, count causal edges/witnesses <= c)
            let cost_of = |slot: usize, b: &WitnessReadBundle| -> f64 {
                if causal_only {
                    (b.raw_eligible_count.max(b.witnesses.len())
                        + usize::from(b.has_aq7_conflict)) as f64
                } else {
                    edge_cnts[slot]
                        .get(&ci)
                        .copied()
                        .unwrap_or(0)
                        .max(b.raw_eligible_count) as f64
                }
            };

            let c1 = cost_of(0, &b1);
            let c2 = cost_of(1, &b2);
            let c3 = cost_of(2, &b3);
            let c4 = cost_of(3, &b4);
            let c5 = (c3.min(2.0 + usize::from(b3.has_aq7_conflict) as f64)).max(d5.witness_count_read as f64);

            // Evaluate DR-A1 scout outcome for DR-A6 2-step decision
            let (_, bt1, rp1, _, _, _) = eval_single_cand_decision(c, &d1, cap);
            let escalate_a6 = should_escalate_dr_a6_after_scout(c, &b1, &d1, &rp1, bt1, cap);
            let (d6, b6_read, c6, s1_c, s2_c) = if escalate_a6 {
                let extra = (c3 - c1).max(0.0);
                (d3.clone(), b3.witnesses.len(), c1 + extra, c1, extra)
            } else {
                (d1.clone(), b1.witnesses.len(), c1, c1, 0.0)
            };

            let deltas = [&d0, &d1, &d2, &d3, &d4, &d5, &d6];
            let costs = [0.0, c1, c2, c3, c4, c5, c6];
            let reads = [
                0usize,
                b1.witnesses.len(),
                b2.witnesses.len(),
                b3.witnesses.len(),
                b4.witnesses.len(),
                d5.witness_count_read,
                b6_read,
            ];

            let mut out_vec: Vec<ActionOutcomeRecord> = Vec::with_capacity(NUM_CANONICAL_ACTIONS);
            for (k, act) in CanonicalAction::ALL.iter().enumerate() {
                let (disp_k, btp_k, _, pu_k, bc1_u4_chg, def_chg) =
                    eval_single_cand_decision(c, deltas[k], cap);
                let (tp1, fp1, unk1) = outcome_class_at_cand(
                    disp_k,
                    gold_entity_sup,
                    true_class_k4,
                    truth.partially_annotated,
                    overlaps_gold,
                    truth.is_craft,
                );
                let r = i32::from(!tp0 && tp1);
                let l = i32::from(tp0 && !tp1);
                let a = i32::from(!fp0 && fp1);
                let f = i32::from(fp0 && !fp1);
                let u = i32::from(unk1) - i32::from(unk0);
                let u_event_lambda2 = (r + f) as f64 - LAMBDA_DAMAGE * (l + a) as f64;
                let (s1, s2, esc) = if k == 6 {
                    (s1_c, s2_c, escalate_a6)
                } else {
                    (costs[k], 0.0, false)
                };
                out_vec.push(ActionOutcomeRecord {
                    action: *act,
                    r,
                    l,
                    a,
                    f,
                    u,
                    c_marginal_postings: costs[k],
                    doc_init_cost: doc_summary.doc_init_costs[k],
                    u_event_lambda2,
                    post_disp: disp_k,
                    post_best_tp: btp_k,
                    post_u: pu_k,
                    g_entity: deltas[k].g_entity,
                    abstained_conflict: deltas[k].abstained_conflict,
                    witnesses_read: reads[k],
                    witnesses_used: deltas[k].witness_count_used,
                    downstream_bc1_or_u4_changed: bc1_u4_chg,
                    deferral_changed: def_chg,
                    escalated_to_probe: esc,
                    step1_scout_postings: s1,
                    step2_probe_postings: s2,
                });
            }

            let outcomes: [ActionOutcomeRecord; NUM_CANONICAL_ACTIONS] = out_vec
                .try_into()
                .expect("exact 7 canonical action outcomes");

            let ent = base_x[9];
            let eig_proxy = ent * (0.2 + 0.8 * base_x[29]);
            let uncertainty_score = (1.0 - c.best_type_prob)
                + 0.10 * ent
                + if c.frozen_disposition == RecognitionDisposition::EntityTypeUnknown {
                    0.50
                } else {
                    0.0
                };

            records.push(R3CandidateTraceRecord {
                doc_idx: di,
                doc_id: doc.doc_id.clone(),
                cand_idx: ci,
                fold_id: truth.fold_id.unwrap_or(0),
                cal_sub: truth.cal_sub.clone(),
                source_stratum: truth.source_stratum.clone(),
                component_root_id: truth.component_root_id.clone(),
                is_craft: truth.is_craft,
                partially_annotated: truth.partially_annotated,
                base_x,
                pre_doc_x,
                pre_action_x,
                frozen_z_e: c.z_e,
                frozen_q: c.q,
                frozen_z_t: c.z_t,
                frozen_r_probs: c.r_probs,
                frozen_z_u: c.z_u,
                frozen_u: c.u,
                frozen_best_type: c.best_type,
                frozen_best_tp: c.best_type_prob,
                frozen_second_tp: c.second_type_prob,
                frozen_disp: c.frozen_disposition,
                tok_len: c.tok_len(),
                eig_proxy,
                uncertainty_score,
                entropy_score: ent
                    + if c.frozen_disposition == RecognitionDisposition::EntityTypeUnknown {
                        0.50
                    } else {
                        0.0
                    },
                true_class_k4,
                gold_entity_sup,
                overlaps_gold,
                doc_adm_count: doc_summary.doc_adm_count,
                outcomes,
            });

            // In Causal mode, write frozen Pass-1 witness AFTER evaluating target!
            if causal_only {
                for reg_opt in regs.iter_mut() {
                    if let Some(reg) = reg_opt.as_mut() {
                        reg.write_frozen_witness(c);
                    }
                }
            }
        }
    }
    records
}

/// Summarize `DR-A0..DR-A6` counterfactual action forks across a set of traces.
pub fn summarize_action_forks(
    traces: &[R3CandidateTraceRecord],
    mu: f64,
    label: &str,
) -> Vec<Json> {
    let mut rows = Vec::with_capacity(NUM_CANONICAL_ACTIONS);
    for (k, act) in CanonicalAction::ALL.iter().enumerate() {
        let (mut r, mut l, mut a, mut f, mut u) = (0i64, 0i64, 0i64, 0i64, 0i64);
        let (mut c_marg, mut bc1_u4_chg, mut def_chg, mut esc_cnt) = (0.0f64, 0usize, 0usize, 0usize);
        let mut seen_docs: BTreeMap<usize, f64> = BTreeMap::new();
        for t in traces {
            let o = &t.outcomes[k];
            r += o.r as i64;
            l += o.l as i64;
            a += o.a as i64;
            f += o.f as i64;
            u += o.u as i64;
            c_marg += o.c_marginal_postings;
            if o.downstream_bc1_or_u4_changed {
                bc1_u4_chg += 1;
            }
            if o.deferral_changed {
                def_chg += 1;
            }
            if o.escalated_to_probe {
                esc_cnt += 1;
            }
            seen_docs.entry(t.doc_idx).or_insert(o.doc_init_cost);
        }
        let doc_init_sum: f64 = seen_docs.values().sum();
        let u_ev = (r + f) as f64 - LAMBDA_DAMAGE * (l + a) as f64;
        let u_cost = u_ev - mu * c_marg;
        rows.push(
            Json::obj()
                .put("split", label)
                .put("action", act.as_str())
                .put("candidates", traces.len() as u64)
                .put("r", r)
                .put("l", l)
                .put("a", a)
                .put("f", f)
                .put("u_delta", u)
                .put("net_tp", r - l)
                .put("damage_d_event", l + a)
                .put("u_event_lambda2", u_ev)
                .put("u_cost", u_cost)
                .put("c_marginal_postings", c_marg)
                .put("doc_init_cost", doc_init_sum)
                .put("bc1_or_u4_changed", bc1_u4_chg as u64)
                .put("deferral_changed", def_chg as u64)
                .put("scout_escalations", esc_cnt as u64),
        );
    }
    rows
}

// ============================================================================
// 3. Multi-Outcome Consequence Vector Models (`CE0..CE6`)
// ============================================================================

#[derive(Clone, Debug)]
pub struct ConsequenceVectorModel {
    pub action: CanonicalAction,
    pub feature_dim: usize,
    pub r_model: StandardizedLinearModel,
    pub l_model: StandardizedLinearModel,
    pub a_model: StandardizedLinearModel,
    pub f_model: StandardizedLinearModel,
    pub u_model: StandardizedLinearModel,
    pub c_model: StandardizedLinearModel,
    pub cal_r_platt: Option<(f64, f64)>,
    pub cal_l_platt: Option<(f64, f64)>,
    pub cal_a_platt: Option<(f64, f64)>,
    pub cal_f_platt: Option<(f64, f64)>,
}

#[derive(Clone, Copy, Debug)]
pub struct ConsequencePrediction {
    pub r_hat: f64,
    pub l_hat: f64,
    pub a_hat: f64,
    pub f_hat: f64,
    pub u_hat: f64,
    pub c_hat: f64,
}

impl ConsequencePrediction {
    #[inline]
    pub fn u_event_hat(&self, lambda_d: f64) -> f64 {
        (self.r_hat + self.f_hat) - lambda_d * (self.l_hat + self.a_hat)
    }

    #[inline]
    pub fn u_cost_hat(&self, lambda_d: f64, mu: f64) -> f64 {
        self.u_event_hat(lambda_d) - mu * self.c_hat
    }
}

impl ConsequenceVectorModel {
    pub fn predict(&self, x: &[f64], calibrated: bool) -> ConsequencePrediction {
        let apply_cal = |m: &StandardizedLinearModel, platt: Option<(f64, f64)>| -> f64 {
            let z = m.logit(x);
            if calibrated {
                if let Some((a, b)) = platt {
                    return sigmoid(a * z + b);
                }
            }
            sigmoid(z)
        };
        ConsequencePrediction {
            r_hat: apply_cal(&self.r_model, self.cal_r_platt),
            l_hat: apply_cal(&self.l_model, self.cal_l_platt),
            a_hat: apply_cal(&self.a_model, self.cal_a_platt),
            f_hat: apply_cal(&self.f_model, self.cal_f_platt),
            u_hat: self.u_model.logit(x),
            c_hat: self.c_model.logit(x).max(0.0),
        }
    }
}

fn constant_linear_model(d: usize, bias: f64) -> StandardizedLinearModel {
    StandardizedLinearModel {
        mean: vec![0.0; d],
        inv_std: vec![1.0; d],
        weights: vec![0.0; d],
        bias,
    }
}

fn fit_logistic_safe(
    xs: &[Vec<f64>],
    ys: &[f64],
    ws: &[f64],
    l2: f64,
    max_iters: usize,
) -> Result<StandardizedLinearModel, String> {
    if xs.is_empty() {
        return Err("empty training set".into());
    }
    let d = xs[0].len();
    let sum_y: f64 = ys.iter().sum();
    let n = ys.len() as f64;
    if sum_y <= 1e-6 {
        let p = (1.0 / (n + 2.0)).clamp(1e-4, 0.1);
        return Ok(constant_linear_model(d, (p / (1.0 - p)).ln()));
    }
    if sum_y >= n - 1e-6 {
        let p = ((n - 1.0) / (n + 2.0)).clamp(0.9, 1.0 - 1e-4);
        return Ok(constant_linear_model(d, (p / (1.0 - p)).ln()));
    }
    fit_logistic_irls(xs, ys, ws, l2, max_iters)
}

fn fit_platt_1d(logits: &[f64], ys: &[f64]) -> (f64, f64) {
    if logits.is_empty() {
        return (1.0, 0.0);
    }
    let xs: Vec<Vec<f64>> = logits.iter().map(|&z| vec![z]).collect();
    let ws = vec![1.0; xs.len()];
    match fit_logistic_safe(&xs, ys, &ws, 1e-2, 20) {
        Ok(m) => {
            let (wr, br) = m.unstandardized_weights();
            (wr[0].clamp(0.1, 3.0), br.clamp(-6.0, 6.0))
        }
        Err(_) => (1.0, 0.0),
    }
}

fn fit_consequence_model_for_action(
    traces: &[&R3CandidateTraceRecord],
    action: CanonicalAction,
    l2_cls: f64,
    l2_reg: f64,
) -> Result<ConsequenceVectorModel, String> {
    let ai = action.index();
    let xs: Vec<Vec<f64>> = traces.iter().map(|t| t.pre_action_x.to_vec()).collect();
    let ws = vec![1.0; xs.len()];
    let yr: Vec<f64> = traces.iter().map(|t| t.outcomes[ai].r as f64).collect();
    let yl: Vec<f64> = traces.iter().map(|t| t.outcomes[ai].l as f64).collect();
    let ya: Vec<f64> = traces.iter().map(|t| t.outcomes[ai].a as f64).collect();
    let yf: Vec<f64> = traces.iter().map(|t| t.outcomes[ai].f as f64).collect();
    let yu: Vec<f64> = traces.iter().map(|t| t.outcomes[ai].u as f64).collect();
    let yc: Vec<f64> = traces
        .iter()
        .map(|t| t.outcomes[ai].c_marginal_postings)
        .collect();

    Ok(ConsequenceVectorModel {
        action,
        feature_dim: D_PRE_ACTION,
        r_model: fit_logistic_safe(&xs, &yr, &ws, l2_cls, 20)?,
        l_model: fit_logistic_safe(&xs, &yl, &ws, l2_cls, 20)?,
        a_model: fit_logistic_safe(&xs, &ya, &ws, l2_cls, 20)?,
        f_model: fit_logistic_safe(&xs, &yf, &ws, l2_cls, 20)?,
        u_model: fit_ridge(&xs, &yu, &ws, l2_reg)?,
        c_model: fit_ridge(&xs, &yc, &ws, l2_reg)?,
        cal_r_platt: None,
        cal_l_platt: None,
        cal_a_platt: None,
        cal_f_platt: None,
    })
}

/// Suite of Stage R3 pre-action models fitted strictly on `DA-ACQ`.
#[derive(Clone, Debug)]
pub struct ConsequenceSuite {
    /// Consequence vector models for `DR-A1..DR-A6` (index `a.index() - 1`).
    pub per_action_models: Vec<ConsequenceVectorModel>,
    /// Direct scalar utility regression (`CE2`) for `DR-A3` (`DD4`).
    pub direct_utility_dd4: StandardizedLinearModel,
    /// Direct scalar utility regression (`CE2`) per non-zero action `DR-A1..DR-A6`.
    pub direct_utility_per_action: Vec<(CanonicalAction, StandardizedLinearModel)>,
    /// Marginal cost predictor for `DR-A3`.
    pub cost_dd4: StandardizedLinearModel,
    pub lambda_d: f64,
    pub mu: f64,
}

impl ConsequenceSuite {
    pub fn model_for(&self, action: CanonicalAction) -> Option<&ConsequenceVectorModel> {
        if action == CanonicalAction::DrA0StopFrozen {
            None
        } else {
            self.per_action_models.get(action.index() - 1)
        }
    }

    pub fn predict_action_u_cost(
        &self,
        pre_action_x: &[f64],
        action: CanonicalAction,
        calibrated: bool,
    ) -> f64 {
        if action == CanonicalAction::DrA0StopFrozen {
            return 0.0;
        }
        self.model_for(action)
            .map(|m| m.predict(pre_action_x, calibrated).u_cost_hat(self.lambda_d, self.mu))
            .unwrap_or(0.0)
    }

    pub fn best_action_consequence(
        &self,
        pre_action_x: &[f64],
        allowed: &[CanonicalAction],
        calibrated: bool,
    ) -> (CanonicalAction, f64) {
        let mut best_a = CanonicalAction::DrA0StopFrozen;
        let mut best_u = if allowed.contains(&CanonicalAction::DrA0StopFrozen) {
            0.0
        } else {
            f64::NEG_INFINITY
        };
        for &act in allowed {
            let u = self.predict_action_u_cost(pre_action_x, act, calibrated);
            if u > best_u + 1e-12 {
                best_u = u;
                best_a = act;
            }
        }
        (best_a, best_u)
    }
}

#[derive(Clone, Debug)]
pub struct ConsequenceEvalReport {
    pub oof_calibration_rows: Vec<Json>,
    pub ce_acq_oof_rows: Vec<Json>,
    pub ce_cal_full_rows: Vec<Json>,
    pub ce_cal_tune_rows: Vec<Json>,
    pub ce_cal_freeze_rows: Vec<Json>,
}

fn eval_ce_arm(
    arm_name: &str,
    split_name: &str,
    traces: &[R3CandidateTraceRecord],
    allowed: &[CanonicalAction],
    mu: f64,
    pick_fn: &dyn Fn(usize, &R3CandidateTraceRecord) -> CanonicalAction,
) -> Json {
    let (mut r, mut l, mut a, mut f, mut cost, mut recruited) =
        (0i64, 0i64, 0i64, 0i64, 0.0f64, 0usize);
    let mut total_regret_cost = 0.0f64;
    let mut total_regret_event = 0.0f64;

    for (i, t) in traces.iter().enumerate() {
        let act = pick_fn(i, t);
        let o = &t.outcomes[act.index()];
        r += o.r as i64;
        l += o.l as i64;
        a += o.a as i64;
        f += o.f as i64;
        cost += o.c_marginal_postings;
        if act != CanonicalAction::DrA0StopFrozen {
            recruited += 1;
        }
        let oracle_u_cost = t.oracle_best_u(mu, allowed);
        let oracle_u_ev = t.oracle_best_u(0.0, allowed);
        total_regret_cost += (oracle_u_cost - o.u_cost(mu)).max(0.0);
        total_regret_event += (oracle_u_ev - o.u_event_lambda2).max(0.0);
    }

    let u_ev = (r + f) as f64 - LAMBDA_DAMAGE * (l + a) as f64;
    let u_cost = u_ev - mu * cost;
    let n = traces.len().max(1) as f64;
    Json::obj()
        .put("arm", arm_name)
        .put("split", split_name)
        .put("candidates", traces.len() as u64)
        .put("recruited_count", recruited as u64)
        .put("recruit_rate_pct", 100.0 * recruited as f64 / n)
        .put("r", r)
        .put("l", l)
        .put("a", a)
        .put("f", f)
        .put("net_tp", r - l)
        .put("damage_d_event", l + a)
        .put("u_event_lambda2", u_ev)
        .put("u_cost", u_cost)
        .put("c_marginal_postings", cost)
        .put("decision_regret_cost", total_regret_cost)
        .put("mean_regret_cost", total_regret_cost / n)
        .put("decision_regret_event", total_regret_event)
}

/// Fit 5-fold grouped OOF Consequence Vector models (`CE1`, `CE5`), Direct Utility (`CE2`),
/// EIG (`CE3`), Uncertainty (`CE4`), and Certified-Guarded Consequence (`CE6`) on `DA-ACQ`,
/// and evaluate on `DA-ACQ` OOF and `DA-CAL` (`CAL_TUNE=69` / `CAL_FREEZE=94`).
pub fn fit_and_eval_consequence_models(
    acq_traces: &[R3CandidateTraceRecord],
    cal_traces: &[R3CandidateTraceRecord],
    cap: &ComposedCapsule,
    mu: f64,
) -> Result<(ConsequenceSuite, ConsequenceEvalReport), String> {
    let n_acq = acq_traces.len();
    let non_zero_actions = &CanonicalAction::ALL[1..];
    let binary_dd4 = [CanonicalAction::DrA0StopFrozen, CanonicalAction::DrA3Dd4];

    // 1. 5-fold grouped OOF predictions on DA-ACQ
    let mut oof_preds: Vec<[ConsequencePrediction; NUM_CANONICAL_ACTIONS]> = vec![
        [ConsequencePrediction {
            r_hat: 0.0,
            l_hat: 0.0,
            a_hat: 0.0,
            f_hat: 0.0,
            u_hat: 0.0,
            c_hat: 0.0,
        }; NUM_CANONICAL_ACTIONS];
        n_acq
    ];
    let mut oof_logits_rlaf: Vec<[[f64; 4]; NUM_CANONICAL_ACTIONS]> =
        vec![[[0.0; 4]; NUM_CANONICAL_ACTIONS]; n_acq];
    let mut oof_ce2_dd4 = vec![0.0f64; n_acq];
    let mut oof_ce2_per_act = vec![[0.0f64; NUM_CANONICAL_ACTIONS]; n_acq];
    let mut oof_c_dd4 = vec![0.0f64; n_acq];

    for fold in 0..5usize {
        let train_refs: Vec<&R3CandidateTraceRecord> =
            acq_traces.iter().filter(|t| t.fold_id != fold).collect();
        let train_x: Vec<Vec<f64>> = train_refs.iter().map(|t| t.pre_action_x.to_vec()).collect();
        let train_w = vec![1.0; train_x.len()];

        let mut fold_models = Vec::with_capacity(non_zero_actions.len());
        let mut fold_ce2 = Vec::with_capacity(non_zero_actions.len());
        for &act in non_zero_actions {
            let m = fit_consequence_model_for_action(&train_refs, act, 8.0, 8.0)?;
            let yu: Vec<f64> = train_refs
                .iter()
                .map(|t| t.outcomes[act.index()].u_event_lambda2)
                .collect();
            let u_mod = fit_ridge(&train_x, &yu, &train_w, 8.0)?;
            fold_models.push(m);
            fold_ce2.push(u_mod);
        }

        for (i, t) in acq_traces.iter().enumerate() {
            if t.fold_id != fold {
                continue;
            }
            for (slot, &act) in non_zero_actions.iter().enumerate() {
                let m = &fold_models[slot];
                let p = m.predict(&t.pre_action_x, false);
                oof_preds[i][act.index()] = p;
                oof_logits_rlaf[i][act.index()] = [
                    m.r_model.logit(&t.pre_action_x),
                    m.l_model.logit(&t.pre_action_x),
                    m.a_model.logit(&t.pre_action_x),
                    m.f_model.logit(&t.pre_action_x),
                ];
                oof_ce2_per_act[i][act.index()] = fold_ce2[slot].logit(&t.pre_action_x);
                if act == CanonicalAction::DrA3Dd4 {
                    oof_ce2_dd4[i] = oof_ce2_per_act[i][act.index()];
                    oof_c_dd4[i] = p.c_hat;
                }
            }
        }
    }

    // 2. Calibration diagnostics (NLL / Brier / 10-bin ECE) on OOF DA-ACQ + fit Platt on OOF
    let mut oof_calibration_rows = Vec::new();
    let mut platt_per_action: Vec<[(f64, f64); 4]> = Vec::new();
    for &act in non_zero_actions {
        let ai = act.index();
        let pr: Vec<f64> = (0..n_acq).map(|i| oof_preds[i][ai].r_hat).collect();
        let pl: Vec<f64> = (0..n_acq).map(|i| oof_preds[i][ai].l_hat).collect();
        let pa: Vec<f64> = (0..n_acq).map(|i| oof_preds[i][ai].a_hat).collect();
        let pf: Vec<f64> = (0..n_acq).map(|i| oof_preds[i][ai].f_hat).collect();

        let yr: Vec<f64> = acq_traces.iter().map(|t| t.outcomes[ai].r as f64).collect();
        let yl: Vec<f64> = acq_traces.iter().map(|t| t.outcomes[ai].l as f64).collect();
        let ya: Vec<f64> = acq_traces.iter().map(|t| t.outcomes[ai].a as f64).collect();
        let yf: Vec<f64> = acq_traces.iter().map(|t| t.outcomes[ai].f as f64).collect();

        let lr_log: Vec<f64> = (0..n_acq).map(|i| oof_logits_rlaf[i][ai][0]).collect();
        let ll_log: Vec<f64> = (0..n_acq).map(|i| oof_logits_rlaf[i][ai][1]).collect();
        let la_log: Vec<f64> = (0..n_acq).map(|i| oof_logits_rlaf[i][ai][2]).collect();
        let lf_log: Vec<f64> = (0..n_acq).map(|i| oof_logits_rlaf[i][ai][3]).collect();

        platt_per_action.push([
            fit_platt_1d(&lr_log, &yr),
            fit_platt_1d(&ll_log, &yl),
            fit_platt_1d(&la_log, &ya),
            fit_platt_1d(&lf_log, &yf),
        ]);

        let (rn, rb, re, rmp, rmy) = calibration_metrics(&pr, &yr);
        let (ln, lb, le, lmp, lmy) = calibration_metrics(&pl, &yl);
        let (an, ab, ae, amp, amy) = calibration_metrics(&pa, &ya);
        let (fn_, fb, fe, fmp, fmy) = calibration_metrics(&pf, &yf);

        let c_rmse = (acq_traces
            .iter()
            .enumerate()
            .map(|(i, t)| {
                let d = oof_preds[i][ai].c_hat - t.outcomes[ai].c_marginal_postings;
                d * d
            })
            .sum::<f64>()
            / n_acq.max(1) as f64)
            .sqrt();
        let ce1_u_rmse = (acq_traces
            .iter()
            .enumerate()
            .map(|(i, t)| {
                let d = oof_preds[i][ai].u_event_hat(LAMBDA_DAMAGE) - t.outcomes[ai].u_event_lambda2;
                d * d
            })
            .sum::<f64>()
            / n_acq.max(1) as f64)
            .sqrt();
        let ce2_u_rmse = (acq_traces
            .iter()
            .enumerate()
            .map(|(i, t)| {
                let d = oof_ce2_per_act[i][ai] - t.outcomes[ai].u_event_lambda2;
                d * d
            })
            .sum::<f64>()
            / n_acq.max(1) as f64)
            .sqrt();

        oof_calibration_rows.push(
            Json::obj()
                .put("action", act.as_str())
                .put("r_nll", rn).put("r_brier", rb).put("r_ece", re).put("r_mean_p", rmp).put("r_mean_y", rmy)
                .put("l_nll", ln).put("l_brier", lb).put("l_ece", le).put("l_mean_p", lmp).put("l_mean_y", lmy)
                .put("a_nll", an).put("a_brier", ab).put("a_ece", ae).put("a_mean_p", amp).put("a_mean_y", amy)
                .put("f_nll", fn_).put("f_brier", fb).put("f_ece", fe).put("f_mean_p", fmp).put("f_mean_y", fmy)
                .put("c_rmse", c_rmse)
                .put("ce1_u_event_rmse", ce1_u_rmse)
                .put("ce2_u_event_rmse", ce2_u_rmse),
        );
    }

    // 3. Fit full DA-ACQ (475) suite
    let all_refs: Vec<&R3CandidateTraceRecord> = acq_traces.iter().collect();
    let all_x: Vec<Vec<f64>> = all_refs.iter().map(|t| t.pre_action_x.to_vec()).collect();
    let all_w = vec![1.0; all_x.len()];
    let mut per_action_models = Vec::with_capacity(non_zero_actions.len());
    let mut direct_utility_per_action = Vec::with_capacity(non_zero_actions.len());
    for (slot, &act) in non_zero_actions.iter().enumerate() {
        let mut m = fit_consequence_model_for_action(&all_refs, act, 8.0, 8.0)?;
        let pl = platt_per_action[slot];
        m.cal_r_platt = Some(pl[0]);
        m.cal_l_platt = Some(pl[1]);
        m.cal_a_platt = Some(pl[2]);
        m.cal_f_platt = Some(pl[3]);
        per_action_models.push(m);

        let yu: Vec<f64> = all_refs
            .iter()
            .map(|t| t.outcomes[act.index()].u_event_lambda2)
            .collect();
        let u_mod = fit_ridge(&all_x, &yu, &all_w, 8.0)?;
        direct_utility_per_action.push((act, u_mod));
    }
    let direct_utility_dd4 = direct_utility_per_action[2].1.clone();
    let cost_dd4 = per_action_models[2].c_model.clone();

    let suite = ConsequenceSuite {
        per_action_models,
        direct_utility_dd4,
        direct_utility_per_action,
        cost_dd4,
        lambda_d: LAMBDA_DAMAGE,
        mu,
    };

    // 4. Evaluate CE0..CE6 on DA-ACQ OOF
    let sel_sp7 = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    let cert_cfg = PerturbationBoundConfig {
        sel_cfg: sel_sp7,
        l4_logit_bound: 0.0,
        u4_logit_bound: 0.0,
        exist_logit_bound: 0.0,
        use_deferral: true,
    };

    let build_ce_rows_for_split =
        |split_name: &str,
         traces: &[R3CandidateTraceRecord],
         is_oof: bool|
         -> Vec<Json> {
            let mut rows = Vec::new();
            rows.push(eval_ce_arm("CE0_ALL_STOP_A0", split_name, traces, &CanonicalAction::ALL, mu, &|_, _| CanonicalAction::DrA0StopFrozen));
            rows.push(eval_ce_arm("CE0_ALL_DD4_A3", split_name, traces, &CanonicalAction::ALL, mu, &|_, _| CanonicalAction::DrA3Dd4));
            rows.push(eval_ce_arm("CE0_ALL_DD3_A4", split_name, traces, &CanonicalAction::ALL, mu, &|_, _| CanonicalAction::DrA4Dd3All));
            rows.push(eval_ce_arm("CE0_RANDOM_50PCT", split_name, traces, &CanonicalAction::ALL, mu, &|i, t| {
                let h = (t.doc_idx.wrapping_mul(1315423911) ^ t.cand_idx.wrapping_mul(2654435761) ^ i) % 100;
                if h < 50 { CanonicalAction::DrA3Dd4 } else { CanonicalAction::DrA0StopFrozen }
            }));

            // CE1 Binary {A0, A3} & Multi-Action {A0..A6}
            rows.push(eval_ce_arm("CE1_CONSEQ_BIN_A0_A3", split_name, traces, &binary_dd4, mu, &|i, t| {
                let u3 = if is_oof {
                    oof_preds[i][3].u_cost_hat(LAMBDA_DAMAGE, mu)
                } else {
                    suite.predict_action_u_cost(&t.pre_action_x, CanonicalAction::DrA3Dd4, false)
                };
                if u3 > 0.0 { CanonicalAction::DrA3Dd4 } else { CanonicalAction::DrA0StopFrozen }
            }));
            rows.push(eval_ce_arm("CE1_CONSEQ_MULTI_A0_A6", split_name, traces, &CanonicalAction::ALL, mu, &|i, t| {
                if is_oof {
                    let mut ba = CanonicalAction::DrA0StopFrozen;
                    let mut bu = 0.0f64;
                    for &act in &CanonicalAction::ALL[1..] {
                        let u = oof_preds[i][act.index()].u_cost_hat(LAMBDA_DAMAGE, mu);
                        if u > bu + 1e-12 { bu = u; ba = act; }
                    }
                    ba
                } else {
                    suite.best_action_consequence(&t.pre_action_x, &CanonicalAction::ALL, false).0
                }
            }));

            // CE2 Direct Scalar Utility Ridge
            rows.push(eval_ce_arm("CE2_DIRECT_UTIL_A0_A3", split_name, traces, &binary_dd4, mu, &|i, t| {
                let (u3, c3) = if is_oof {
                    (oof_ce2_dd4[i], oof_c_dd4[i])
                } else {
                    (
                        suite.direct_utility_dd4.logit(&t.pre_action_x),
                        suite.cost_dd4.logit(&t.pre_action_x).max(0.0),
                    )
                };
                if u3 - mu * c3 > 0.0 { CanonicalAction::DrA3Dd4 } else { CanonicalAction::DrA0StopFrozen }
            }));
            rows.push(eval_ce_arm("CE2_DIRECT_UTIL_MULTI", split_name, traces, &CanonicalAction::ALL, mu, &|i, t| {
                let mut ba = CanonicalAction::DrA0StopFrozen;
                let mut bu = 0.0f64;
                for (slot, &(act, ref u_mod)) in suite.direct_utility_per_action.iter().enumerate() {
                    let u_ev = if is_oof { oof_ce2_per_act[i][act.index()] } else { u_mod.logit(&t.pre_action_x) };
                    let c_hat = if is_oof {
                        oof_preds[i][act.index()].c_hat
                    } else {
                        suite.per_action_models[slot].c_model.logit(&t.pre_action_x).max(0.0)
                    };
                    let uc = u_ev - mu * c_hat;
                    if uc > bu + 1e-12 { bu = uc; ba = act; }
                }
                ba
            }));

            // CE3 EIG Proxy
            rows.push(eval_ce_arm("CE3_EIG_PROXY", split_name, traces, &binary_dd4, mu, &|_, t| {
                if t.eig_proxy >= 0.25 { CanonicalAction::DrA3Dd4 } else { CanonicalAction::DrA0StopFrozen }
            }));

            // CE4 Fixed Uncertainty Heuristic
            rows.push(eval_ce_arm("CE4_FIXED_UNCERT_HEUR", split_name, traces, &binary_dd4, mu, &|_, t| {
                if t.uncertainty_score >= 0.40 { CanonicalAction::DrA3Dd4 } else { CanonicalAction::DrA0StopFrozen }
            }));

            // CE5 Calibrated Consequence Vector (Platt-calibrated probabilities)
            rows.push(eval_ce_arm("CE5_CALIBRATED_CONSEQ_MULTI", split_name, traces, &CanonicalAction::ALL, mu, &|i, t| {
                if is_oof {
                    let mut ba = CanonicalAction::DrA0StopFrozen;
                    let mut bu = 0.0f64;
                    for (slot, &act) in non_zero_actions.iter().enumerate() {
                        let pl = platt_per_action[slot];
                        let lg = oof_logits_rlaf[i][act.index()];
                        let rh = sigmoid(pl[0].0 * lg[0] + pl[0].1);
                        let lh = sigmoid(pl[1].0 * lg[1] + pl[1].1);
                        let ah = sigmoid(pl[2].0 * lg[2] + pl[2].1);
                        let fh = sigmoid(pl[3].0 * lg[3] + pl[3].1);
                        let ch = oof_preds[i][act.index()].c_hat;
                        let u = (rh + fh) - LAMBDA_DAMAGE * (lh + ah) - mu * ch;
                        if u > bu + 1e-12 { bu = u; ba = act; }
                    }
                    ba
                } else {
                    suite.best_action_consequence(&t.pre_action_x, &CanonicalAction::ALL, true).0
                }
            }));

            // CE6 Consequence Vector + Certified Stopping Guard
            rows.push(eval_ce_arm("CE6_CONSEQ_CERT_GUARD", split_name, traces, &CanonicalAction::ALL, mu, &|i, t| {
                let cert = compute_stopping_certificate_from_trace(t, cap, &cert_cfg);
                if cert.is_certified {
                    return CanonicalAction::DrA0StopFrozen;
                }
                if is_oof {
                    let mut ba = CanonicalAction::DrA0StopFrozen;
                    let mut bu = 0.0f64;
                    for &act in non_zero_actions {
                        let u = oof_preds[i][act.index()].u_cost_hat(LAMBDA_DAMAGE, mu);
                        if u > bu + 1e-12 { bu = u; ba = act; }
                    }
                    ba
                } else {
                    suite.best_action_consequence(&t.pre_action_x, &CanonicalAction::ALL, true).0
                }
            }));

            rows
        };

    let cal_tune: Vec<R3CandidateTraceRecord> = cal_traces
        .iter()
        .filter(|t| t.cal_sub.as_deref() == Some("CAL_TUNE"))
        .cloned()
        .collect();
    let cal_freeze: Vec<R3CandidateTraceRecord> = cal_traces
        .iter()
        .filter(|t| t.cal_sub.as_deref() == Some("CAL_FREEZE"))
        .cloned()
        .collect();

    let ce_acq_oof_rows = build_ce_rows_for_split("DA_ACQ_475_OOF", acq_traces, true);
    let ce_cal_full_rows = build_ce_rows_for_split("DA_CAL_163", cal_traces, false);
    let ce_cal_tune_rows = build_ce_rows_for_split("CAL_TUNE_69", &cal_tune, false);
    let ce_cal_freeze_rows = build_ce_rows_for_split("CAL_FREEZE_94", &cal_freeze, false);

    Ok((
        suite,
        ConsequenceEvalReport {
            oof_calibration_rows,
            ce_acq_oof_rows,
            ce_cal_full_rows,
            ce_cal_tune_rows,
            ce_cal_freeze_rows,
        },
    ))
}

// ============================================================================
// 4. Matched-Budget Frontier (`RC0..RC11`) & 2-Step `DR-A6` Complement
// ============================================================================

#[derive(Clone, Debug)]
pub struct MatchedBudgetPoint {
    pub arm_id: String,
    pub split_name: String,
    pub target_budget: f64,
    pub actual_recruit_rate: f64,
    pub prospective_transfer_rate: Option<f64>,
    pub budget_error_pp: f64,
    pub recruited_count: usize,
    pub total_candidates: usize,
    pub r: i64,
    pub l: i64,
    pub a: i64,
    pub f: i64,
    pub net_tp: i64,
    pub damage_d: i64,
    pub u_event_lambda2: f64,
    pub u_cost: f64,
    pub total_marginal_postings: f64,
    pub decision_regret: f64,
}

impl MatchedBudgetPoint {
    pub fn to_json(&self) -> Json {
        let mut j = Json::obj()
            .put("arm_id", self.arm_id.as_str())
            .put("split", self.split_name.as_str())
            .put("target_budget", self.target_budget)
            .put("actual_recruit_rate", self.actual_recruit_rate)
            .put("budget_error_pp", self.budget_error_pp)
            .put("recruited_count", self.recruited_count as u64)
            .put("total_candidates", self.total_candidates as u64)
            .put("r", self.r)
            .put("l", self.l)
            .put("a", self.a)
            .put("f", self.f)
            .put("net_tp", self.net_tp)
            .put("damage_d", self.damage_d)
            .put("u_event_lambda2", self.u_event_lambda2)
            .put("u_cost", self.u_cost)
            .put("total_marginal_postings", self.total_marginal_postings)
            .put("decision_regret", self.decision_regret);
        if let Some(pt) = self.prospective_transfer_rate {
            j = j.put("prospective_transfer_rate", pt);
        }
        j
    }
}

#[derive(Clone, Debug)]
pub struct FrontierReport {
    pub cal_tune_points: Vec<MatchedBudgetPoint>,
    pub cal_freeze_points: Vec<MatchedBudgetPoint>,
    pub acq_oof_points: Vec<MatchedBudgetPoint>,
    pub rc_summary_rows: Vec<Json>,
    pub max_budget_deviation_pp: f64,
}

/// Deterministic tiny tie-breaker in `[0, 1e-9)` so discrete scores (like `best_tp` or `eig`)
/// produce exact empirical quantile counts at every target budget.
#[inline]
fn deterministic_tie_eps(t: &R3CandidateTraceRecord) -> f64 {
    let h = ((t.doc_idx as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15)
        ^ (t.cand_idx as u64).wrapping_mul(0xBF58_476D_1CE4_E5B9))
        & 0xFFFF_FFFF;
    (h as f64) * 1e-18
}

fn eval_exact_quantile_budget(
    arm_id: &str,
    split_name: &str,
    traces: &[R3CandidateTraceRecord],
    scores: &[f64],
    recruit_action: CanonicalAction,
    target_budget: f64,
    prospective_transfer_rate: Option<f64>,
    mu: f64,
) -> MatchedBudgetPoint {
    let n = traces.len();
    let k_target = ((target_budget * n as f64).round() as usize).min(n);
    let mut order: Vec<usize> = (0..n).collect();
    order.sort_by(|&i, &j| {
        let si = scores[i] + deterministic_tie_eps(&traces[i]);
        let sj = scores[j] + deterministic_tie_eps(&traces[j]);
        sj.total_cmp(&si)
            .then_with(|| traces[i].doc_idx.cmp(&traces[j].doc_idx))
            .then_with(|| traces[i].cand_idx.cmp(&traces[j].cand_idx))
    });

    let mut chosen = vec![false; n];
    for &idx in order.iter().take(k_target) {
        chosen[idx] = true;
    }

    let binary_allowed = [CanonicalAction::DrA0StopFrozen, recruit_action];
    let (mut r, mut l, mut a, mut f, mut cost, mut regret) = (0i64, 0i64, 0i64, 0i64, 0.0f64, 0.0f64);
    for (i, t) in traces.iter().enumerate() {
        let act = if chosen[i] {
            recruit_action
        } else {
            CanonicalAction::DrA0StopFrozen
        };
        let o = &t.outcomes[act.index()];
        r += o.r as i64;
        l += o.l as i64;
        a += o.a as i64;
        f += o.f as i64;
        cost += o.c_marginal_postings;
        regret += (t.oracle_best_u(mu, &binary_allowed) - o.u_cost(mu)).max(0.0);
    }

    let actual_rate = if n > 0 { k_target as f64 / n as f64 } else { 0.0 };
    let u_ev = (r + f) as f64 - LAMBDA_DAMAGE * (l + a) as f64;
    MatchedBudgetPoint {
        arm_id: arm_id.to_string(),
        split_name: split_name.to_string(),
        target_budget,
        actual_recruit_rate: actual_rate,
        prospective_transfer_rate,
        budget_error_pp: (actual_rate - target_budget).abs() * 100.0,
        recruited_count: k_target,
        total_candidates: n,
        r,
        l,
        a,
        f,
        net_tp: r - l,
        damage_d: l + a,
        u_event_lambda2: u_ev,
        u_cost: u_ev - mu * cost,
        total_marginal_postings: cost,
        decision_regret: regret,
    }
}

fn eval_fixed_action_point(
    arm_id: &str,
    split_name: &str,
    traces: &[R3CandidateTraceRecord],
    pick_fn: &dyn Fn(&R3CandidateTraceRecord) -> CanonicalAction,
    mu: f64,
) -> MatchedBudgetPoint {
    let n = traces.len();
    let (mut r, mut l, mut a, mut f, mut cost, mut regret, mut rec) =
        (0i64, 0i64, 0i64, 0i64, 0.0f64, 0.0f64, 0usize);
    for t in traces {
        let act = pick_fn(t);
        let o = &t.outcomes[act.index()];
        r += o.r as i64;
        l += o.l as i64;
        a += o.a as i64;
        f += o.f as i64;
        cost += o.c_marginal_postings;
        if act != CanonicalAction::DrA0StopFrozen {
            rec += 1;
        }
        regret += (t.oracle_best_u(mu, &CanonicalAction::ALL) - o.u_cost(mu)).max(0.0);
    }
    let rate = if n > 0 { rec as f64 / n as f64 } else { 0.0 };
    let u_ev = (r + f) as f64 - LAMBDA_DAMAGE * (l + a) as f64;
    MatchedBudgetPoint {
        arm_id: arm_id.to_string(),
        split_name: split_name.to_string(),
        target_budget: rate,
        actual_recruit_rate: rate,
        prospective_transfer_rate: None,
        budget_error_pp: 0.0,
        recruited_count: rec,
        total_candidates: n,
        r,
        l,
        a,
        f,
        net_tp: r - l,
        damage_d: l + a,
        u_event_lambda2: u_ev,
        u_cost: u_ev - mu * cost,
        total_marginal_postings: cost,
        decision_regret: regret,
    }
}

/// Evaluate exact empirical-quantile matched-budget frontier `RC0..RC11` (fixing Phase D's `REC3`
/// `86.69%` quantile bug) and evaluate 2-step `DR-A6` (`Scout -> Probe`) vs 1-step `DR-A3` and `L3`.
pub fn evaluate_matched_budget_frontier(
    acq_traces: &[R3CandidateTraceRecord],
    cal_traces: &[R3CandidateTraceRecord],
    suite: &ConsequenceSuite,
    cap: &ComposedCapsule,
    mu: f64,
) -> Result<FrontierReport, String> {
    let cal_tune: Vec<R3CandidateTraceRecord> = cal_traces
        .iter()
        .filter(|t| t.cal_sub.as_deref() == Some("CAL_TUNE"))
        .cloned()
        .collect();
    let cal_freeze: Vec<R3CandidateTraceRecord> = cal_traces
        .iter()
        .filter(|t| t.cal_sub.as_deref() == Some("CAL_FREEZE"))
        .cloned()
        .collect();

    let compute_scores = |traces: &[R3CandidateTraceRecord]| -> [Vec<f64>; 6] {
        let mut s_rand = Vec::with_capacity(traces.len());
        let mut s_uncert = Vec::with_capacity(traces.len());
        let mut s_ent = Vec::with_capacity(traces.len());
        let mut s_eig = Vec::with_capacity(traces.len());
        let mut s_dir = Vec::with_capacity(traces.len());
        let mut s_conseq = Vec::with_capacity(traces.len());
        for (i, t) in traces.iter().enumerate() {
            let h = ((t.doc_idx.wrapping_mul(1315423911)
                ^ t.cand_idx.wrapping_mul(2654435761)
                ^ i.wrapping_mul(97531))
                % 1_000_003) as f64
                / 1_000_003.0;
            s_rand.push(h);
            s_uncert.push(t.uncertainty_score);
            s_ent.push(t.entropy_score);
            s_eig.push(t.eig_proxy);
            let u_dir = suite.direct_utility_dd4.logit(&t.pre_action_x);
            let c_hat = suite.cost_dd4.logit(&t.pre_action_x).max(0.0);
            s_dir.push(u_dir - mu * c_hat);
            s_conseq.push(suite.predict_action_u_cost(&t.pre_action_x, CanonicalAction::DrA3Dd4, true));
        }
        [s_rand, s_uncert, s_ent, s_eig, s_dir, s_conseq]
    };

    let tune_scores = compute_scores(&cal_tune);
    let freeze_scores = compute_scores(&cal_freeze);
    let acq_scores = compute_scores(acq_traces);

    let ranker_names = [
        ("RC4_RANDOM_MATCHED", 0usize),
        ("RC5_EMPIRICAL_QUANTILE_UNCERT", 1usize),
        ("RC6_EMPIRICAL_QUANTILE_ENTROPY", 2usize),
        ("RC7_EMPIRICAL_QUANTILE_EIG", 3usize),
        ("RC8_EMPIRICAL_QUANTILE_DIRECT_UTIL", 4usize),
        ("RC9_EMPIRICAL_QUANTILE_CONSEQ_VEC", 5usize),
    ];

    let sel_sp7 = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    let cert_cfg = PerturbationBoundConfig {
        sel_cfg: sel_sp7,
        l4_logit_bound: 0.0,
        u4_logit_bound: 0.0,
        exist_logit_bound: 0.0,
        use_deferral: true,
    };

    let mut cal_tune_points = Vec::new();
    let mut cal_freeze_points = Vec::new();
    let mut acq_oof_points = Vec::new();
    let mut max_budget_deviation_pp = 0.0f64;

    // Non-budget baselines RC0..RC3 + RC10..RC11 on CAL_TUNE, CAL_FREEZE, DA_ACQ
    let push_fixed_arms = |split: &str, traces: &[R3CandidateTraceRecord], out: &mut Vec<MatchedBudgetPoint>| {
        out.push(eval_fixed_action_point("RC0_ALL_STOP_A0", split, traces, &|_| CanonicalAction::DrA0StopFrozen, mu));
        out.push(eval_fixed_action_point("RC1_ALWAYS_DD4_A3", split, traces, &|_| CanonicalAction::DrA3Dd4, mu));
        out.push(eval_fixed_action_point("RC2_ALWAYS_DD3_A4", split, traces, &|_| CanonicalAction::DrA4Dd3All, mu));
        out.push(eval_fixed_action_point("RC3_CERTIFIED_STOP_DD4", split, traces, &|t| {
            if compute_stopping_certificate_from_trace(t, cap, &cert_cfg).is_certified {
                CanonicalAction::DrA0StopFrozen
            } else {
                CanonicalAction::DrA3Dd4
            }
        }, mu));
        out.push(eval_fixed_action_point("RC10_TWO_STEP_SCOUT_A6", split, traces, &|t| {
            if compute_stopping_certificate_from_trace(t, cap, &cert_cfg).is_certified {
                CanonicalAction::DrA0StopFrozen
            } else {
                CanonicalAction::DrA6TwoStepScoutThenProbe
            }
        }, mu));
        out.push(eval_fixed_action_point("RC11_CONSEQ_PLUS_SCOUT_CERT", split, traces, &|t| {
            if compute_stopping_certificate_from_trace(t, cap, &cert_cfg).is_certified {
                return CanonicalAction::DrA0StopFrozen;
            }
            let allowed = [
                CanonicalAction::DrA0StopFrozen,
                CanonicalAction::DrA1Aq0Exact,
                CanonicalAction::DrA3Dd4,
                CanonicalAction::DrA6TwoStepScoutThenProbe,
            ];
            suite.best_action_consequence(&t.pre_action_x, &allowed, true).0
        }, mu));
    };

    push_fixed_arms("CAL_TUNE_69", &cal_tune, &mut cal_tune_points);
    push_fixed_arms("CAL_FREEZE_94", &cal_freeze, &mut cal_freeze_points);
    push_fixed_arms("DA_ACQ_475", acq_traces, &mut acq_oof_points);

    // Budget sweeps RC4..RC9 across exact target budgets
    for (arm_id, s_idx) in ranker_names {
        let mut tune_sorted: Vec<f64> = cal_tune
            .iter()
            .enumerate()
            .map(|(i, t)| tune_scores[s_idx][i] + deterministic_tie_eps(t))
            .collect();
        tune_sorted.sort_by(|a, b| b.total_cmp(a));

        for &b in &BUDGET_TARGETS {
            let p_tune = eval_exact_quantile_budget(
                arm_id,
                "CAL_TUNE_69",
                &cal_tune,
                &tune_scores[s_idx],
                CanonicalAction::DrA3Dd4,
                b,
                None,
                mu,
            );
            max_budget_deviation_pp = max_budget_deviation_pp.max(p_tune.budget_error_pp);
            cal_tune_points.push(p_tune);

            // Compute prospective threshold transfer rate from CAL_TUNE -> CAL_FREEZE
            let transfer_rate = if tune_sorted.is_empty() || b >= 1.0 {
                Some(1.0)
            } else if b <= 0.0 {
                Some(0.0)
            } else {
                let k_t = ((b * tune_sorted.len() as f64).round() as usize)
                    .clamp(1, tune_sorted.len());
                let thresh = tune_sorted[k_t - 1];
                let hit = cal_freeze
                    .iter()
                    .enumerate()
                    .filter(|&(i, t)| freeze_scores[s_idx][i] + deterministic_tie_eps(t) >= thresh)
                    .count();
                Some(hit as f64 / cal_freeze.len().max(1) as f64)
            };

            let p_freeze = eval_exact_quantile_budget(
                arm_id,
                "CAL_FREEZE_94",
                &cal_freeze,
                &freeze_scores[s_idx],
                CanonicalAction::DrA3Dd4,
                b,
                transfer_rate,
                mu,
            );
            max_budget_deviation_pp = max_budget_deviation_pp.max(p_freeze.budget_error_pp);
            cal_freeze_points.push(p_freeze);

            let p_acq = eval_exact_quantile_budget(
                arm_id,
                "DA_ACQ_475",
                acq_traces,
                &acq_scores[s_idx],
                CanonicalAction::DrA3Dd4,
                b,
                None,
                mu,
            );
            acq_oof_points.push(p_acq);
        }
    }

    // Build concise RC0..RC11 summary rows (at b=0.35 for RC4..RC9, plus fixed arms) on CAL_FREEZE
    let mut rc_summary_rows = Vec::new();
    for p in &cal_freeze_points {
        if p.arm_id.starts_with("RC0_")
            || p.arm_id.starts_with("RC1_")
            || p.arm_id.starts_with("RC2_")
            || p.arm_id.starts_with("RC3_")
            || p.arm_id.starts_with("RC10_")
            || p.arm_id.starts_with("RC11_")
            || (p.target_budget - 0.35).abs() < 1e-6
        {
            rc_summary_rows.push(p.to_json());
        }
    }

    Ok(FrontierReport {
        cal_tune_points,
        cal_freeze_points,
        acq_oof_points,
        rc_summary_rows,
        max_budget_deviation_pp,
    })
}

// ============================================================================
// 5. Sound Certified Computational Stopping (`CS0..CS7`) & Causal Check
// ============================================================================

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct PerturbationBoundConfig {
    pub sel_cfg: EligibilityConfig,
    /// Worst-case absolute coordinate bound `|delta_z_t_l4[k]| <= l4_logit_bound` (0.0 for frozen/scalar SP7).
    pub l4_logit_bound: f64,
    /// Worst-case absolute U4 logit bound `|delta_z_u| <= u4_logit_bound` (0.0 for frozen U4).
    pub u4_logit_bound: f64,
    /// Worst-case admission logit bound `|delta_z_e| <= exist_logit_bound` (0.0 when `alpha_exist == 0.0`).
    pub exist_logit_bound: f64,
    pub use_deferral: bool,
}

#[derive(Clone, Debug, PartialEq)]
pub struct StoppingCertificate {
    pub stop_reason: StopReason,
    pub is_certified: bool,
    pub delta_t_up_bound: [f64; 4],
    pub delta_t_down_bound: [f64; 4],
    pub worst_case_margin: f64,
    pub worst_case_post_prob: f64,
    pub worst_case_u: f64,
    pub bc1_safe: bool,
    pub guaranteed_zero_delta: bool,
}

/// Exact `EligibilityConfig` zero-delta predicate for `OperationalCandidate`.
#[inline]
pub fn is_guaranteed_zero_delta_op(
    cand: &OperationalCandidate,
    sel_cfg: &EligibilityConfig,
    regime: &RegimeModulation,
) -> bool {
    if sel_cfg.policy == SelectivePolicy::Sp0None {
        return true;
    }
    let can_rescue_admission = !cand.admitted_post_bc1
        && sel_cfg.enable_admission_rescue
        && !cand.bc1_suppressed
        && cand.q >= sel_cfg.rescue_q_min;
    if !cand.admitted_post_bc1 && !can_rescue_admission {
        return true;
    }
    if cand.frozen_disposition == RecognitionDisposition::EntityOutOfOntology
        && !sel_cfg.allow_ooo_override
    {
        return true;
    }
    if matches!(
        sel_cfg.policy,
        SelectivePolicy::Sp4CompetingAbstention
            | SelectivePolicy::Sp5MultiWitnessAgreement
            | SelectivePolicy::Sp7SelectivePreservation
    ) && !sel_cfg.enable_contradictory_override
    {
        if matches!(cand.frozen_disposition, RecognitionDisposition::EntityTyped(_)) {
            let is_frozen_confident = cand.best_type_prob
                >= (sel_cfg.preserve_tp_floor + regime.preserve_floor_shift)
                || cand.type_margin() >= sel_cfg.preserve_margin_floor;
            if is_frozen_confident {
                return true;
            }
        }
    }
    if matches!(
        sel_cfg.policy,
        SelectivePolicy::Sp6ContradictoryCorrection | SelectivePolicy::Sp7SelectivePreservation
    ) && sel_cfg.enable_contradictory_override
    {
        if matches!(cand.frozen_disposition, RecognitionDisposition::EntityTyped(_))
            && cand.best_type_prob >= sel_cfg.override_tp_cap
        {
            return true;
        }
    }
    false
}

/// Derive provably sound stopping certificate `STOP_CERTIFIED` checking:
/// 1) Argmax invariance `(z_t[best] - z_t[k]) > (B_down[best] + B_up[k])` for all `k != best`,
/// 2) Worst-case post-correction `post_prob[best] >= tau_defer` across ALL perturbations,
/// 3) OOO safety `u_worst >= tau_u`,
/// 4) `BC1` overlap / cascade safety.
pub fn compute_stopping_certificate(
    cand: &OperationalCandidate,
    all_cands: &[OperationalCandidate],
    cap: &ComposedCapsule,
    regime: &RegimeModulation,
    cfg: &PerturbationBoundConfig,
) -> StoppingCertificate {
    // Case A: Non-admitted candidate
    if !cand.admitted_post_bc1 {
        let can_rescue = cfg.sel_cfg.enable_admission_rescue
            && !cand.bc1_suppressed
            && cand.q >= cfg.sel_cfg.rescue_q_min;
        let cert = !can_rescue && cfg.exist_logit_bound == 0.0;
        return StoppingCertificate {
            stop_reason: if cert { StopReason::StopCertified } else { StopReason::StopPolicy },
            is_certified: cert,
            delta_t_up_bound: [0.0; 4],
            delta_t_down_bound: [0.0; 4],
            worst_case_margin: 0.0,
            worst_case_post_prob: cand.best_type_prob,
            worst_case_u: cand.u,
            bc1_safe: cert,
            guaranteed_zero_delta: cert,
        };
    }

    // Case B: Frozen Out-Of-Ontology (`u < tau_u`)
    if cand.frozen_disposition == RecognitionDisposition::EntityOutOfOntology {
        let max_u = if cfg.u4_logit_bound == 0.0 {
            cand.u
        } else {
            stable_sigmoid(cand.z_u + cfg.u4_logit_bound).unwrap_or(1.0)
        };
        let stays_ooo = !cfg.sel_cfg.allow_ooo_override && (!cap.cfg.use_u4 || max_u < cap.tau_u);
        return StoppingCertificate {
            stop_reason: if stays_ooo { StopReason::StopCertified } else { StopReason::StopAuthority },
            is_certified: stays_ooo,
            delta_t_up_bound: [0.0; 4],
            delta_t_down_bound: [0.0; 4],
            worst_case_margin: 0.0,
            worst_case_post_prob: cand.best_type_prob,
            worst_case_u: cand.u,
            bc1_safe: true,
            guaranteed_zero_delta: stays_ooo && cfg.u4_logit_bound == 0.0 && cfg.l4_logit_bound == 0.0,
        };
    }

    // Case C: Admitted candidate (EntityTyped or EntityTypeUnknown)
    // C1. BC1 cascade safety check
    let bc1_safe = if cfg.exist_logit_bound == 0.0
        && (!cfg.sel_cfg.enable_admission_rescue || cfg.sel_cfg.alpha_exist == 0.0)
    {
        true
    } else if !cap.cfg.use_bc1 || cand.tok_len() < 4 {
        true
    } else {
        !all_cands.iter().any(|j| {
            j.cand_idx != cand.cand_idx
                && cand.start_byte <= j.start_byte
                && j.end_byte <= cand.end_byte
                && cap.apply_exist_prob(
                    j.z_e + cfg.sel_cfg.alpha_exist * regime.gain_scale + cfg.exist_logit_bound,
                ) > cand.q + 0.08
        })
    };

    // C2. U4 safety check
    let worst_case_u = if cfg.u4_logit_bound == 0.0 {
        cand.u
    } else {
        stable_sigmoid(cand.z_u - cfg.u4_logit_bound).unwrap_or(0.0)
    };
    let u4_safe = !cap.cfg.use_u4 || worst_case_u >= cap.tau_u;

    // C3. Exact eligibility + L4 logit perturbation bounds
    let zero_el = is_guaranteed_zero_delta_op(cand, &cfg.sel_cfg, regime);
    let guaranteed_zero_delta = zero_el
        && cfg.l4_logit_bound == 0.0
        && cfg.u4_logit_bound == 0.0
        && cfg.exist_logit_bound == 0.0;

    let (b_el_up, b_el_down, b_diff_el) = if zero_el {
        (0.0, 0.0, 0.0)
    } else {
        let is_deferred = cand.frozen_disposition == RecognitionDisposition::EntityTypeUnknown;
        match cfg.sel_cfg.policy {
            SelectivePolicy::Sp0None => (0.0, 0.0, 0.0),
            SelectivePolicy::Sp1NaiveNearest | SelectivePolicy::Sp2Strongest => {
                let g_max = regime.gain_scale.clamp(0.0, 1.0);
                let up = cfg.sel_cfg.alpha_type * g_max;
                let dn = 0.33 * cfg.sel_cfg.alpha_type * g_max;
                (up, dn, up + dn)
            }
            _ => {
                let need_max = if is_deferred {
                    1.0
                } else {
                    (1.0 - cand.best_type_prob * 0.65).clamp(0.35, 1.0).max(0.5)
                };
                let g_max = (1.35 * need_max * regime.gain_scale).clamp(0.0, 1.0);
                let up = 0.75 * cfg.sel_cfg.alpha_type * g_max;
                let dn = 0.25 * cfg.sel_cfg.alpha_type * g_max;
                (up, dn, cfg.sel_cfg.alpha_type * g_max)
            }
        }
    };

    let b_up = b_el_up + cfg.l4_logit_bound;
    let b_dn = b_el_down + cfg.l4_logit_bound;
    let b_diff_total = b_diff_el + 2.0 * cfg.l4_logit_bound;

    // Find argmax of cand.z_t
    let mut best_k = 0usize;
    for k in 1..4 {
        if cand.z_t[k] > cand.z_t[best_k] {
            best_k = k;
        }
    }

    let mut worst_case_margin = f64::INFINITY;
    for k in 0..4 {
        if k != best_k {
            let m_k = (cand.z_t[best_k] - cand.z_t[k]) - b_diff_total;
            if m_k < worst_case_margin {
                worst_case_margin = m_k;
            }
        }
    }

    // Worst-case post_prob[best_k] over simplex perturbations + L4 bound
    let worst_case_post_prob = if guaranteed_zero_delta {
        cand.best_type_prob
    } else {
        let mut max_sum_exp = 0.0f64;
        for j in 0..4 {
            if j == best_k {
                continue;
            }
            let mut sum_exp = 0.0f64;
            for k in 0..4 {
                if k == best_k {
                    continue;
                }
                let shift = if k == j {
                    b_diff_el + 2.0 * cfg.l4_logit_bound
                } else {
                    2.0 * cfg.l4_logit_bound
                };
                sum_exp += (cand.z_t[k] - cand.z_t[best_k] + shift).exp();
            }
            if sum_exp > max_sum_exp {
                max_sum_exp = sum_exp;
            }
        }
        1.0 / (1.0 + max_sum_exp)
    };

    let is_frozen_typed = matches!(cand.frozen_disposition, RecognitionDisposition::EntityTyped(_));
    let defer_safe = !cfg.use_deferral || worst_case_post_prob >= cap.tau_defer;
    let is_certified =
        is_frozen_typed && bc1_safe && u4_safe && worst_case_margin > 0.0 && defer_safe;

    StoppingCertificate {
        stop_reason: if is_certified {
            StopReason::StopCertified
        } else {
            StopReason::StopPolicy
        },
        is_certified,
        delta_t_up_bound: [b_up; 4],
        delta_t_down_bound: [b_dn; 4],
        worst_case_margin,
        worst_case_post_prob,
        worst_case_u,
        bc1_safe,
        guaranteed_zero_delta,
    }
}

fn compute_stopping_certificate_from_trace(
    t: &R3CandidateTraceRecord,
    cap: &ComposedCapsule,
    cfg: &PerturbationBoundConfig,
) -> StoppingCertificate {
    let ooo_f = t.base_x[26];
    let rep_f = t.base_x[27];
    let gain = ((1.0 - 0.65 * ooo_f).clamp(0.35, 1.0)
        * (0.75 + 0.25 * rep_f).clamp(0.75, 1.0))
    .clamp(0.35, 1.0);
    let regime = RegimeModulation {
        policy: RegimePolicy::Rg3ContinuousRegimeModulated,
        regime_class: ObservableRegimeClass::MixedSectionNarrative,
        gain_scale: gain,
        preserve_floor_shift: (0.10 * ooo_f).clamp(0.0, 0.08),
        require_strict_corroboration: ooo_f >= 0.40,
    };
    let dummy_cand = OperationalCandidate {
        cand_idx: t.cand_idx,
        start_byte: 0,
        end_byte: 4,
        tok_start: 0,
        tok_end: t.tok_len.max(1),
        sentence_id: 0,
        paragraph_id: 0,
        section_id: 0,
        surface: String::new(),
        p6_origin_mask: 1,
        p6_pattern_id: 0,
        z_e: t.frozen_z_e,
        q: t.frozen_q,
        z_t: t.frozen_z_t,
        r_probs: t.frozen_r_probs,
        z_u: t.frozen_z_u,
        u: t.frozen_u,
        best_type: t.frozen_best_type,
        best_type_prob: t.frozen_best_tp,
        second_type_prob: t.frozen_second_tp,
        admitted_pre_bc1: true,
        bc1_suppressed: false,
        admitted_post_bc1: true,
        frozen_disposition: t.frozen_disp,
        feature_digest_u64: 0,
        base_feat_count: 0,
        rf3_feat_count: 0,
        rf1_feat_count: 0,
    };
    compute_stopping_certificate(&dummy_cand, &[], cap, &regime, cfg)
}

#[derive(Clone, Debug)]
pub struct CertifiedStoppingReport {
    pub cs_rows: Vec<Json>,
    pub all_sound_zero_false_certs: bool,
    pub causal_broken_write_skip_diffs: usize,
    pub causal_fixed_write_keep_diffs: usize,
}

fn eval_stopping_arm_on_cal(
    arm_id: &str,
    cal: &LoadedPartition,
    cap: &ComposedCapsule,
    action: CanonicalAction,
    mode: ExecutionMode,
    bound_cfg: &PerturbationBoundConfig,
    stop_kind: &str, // "NONE" | "AT1" | "AT2" | "CERT" | "CERT_BROKEN_SKIP_WRITE"
) -> (Json, usize, usize) {
    let offline = mode == ExecutionMode::OfflineSymmetric;
    let mut reg_cfg = DemandConfig::dd3_cap3_exact(mode).reg_cfg;
    reg_cfg.acq_cfg = action.acq_config();
    let causal_only = mode == ExecutionMode::CausalPrefixOnly;

    let mut total_adm = 0usize;
    let mut stopped_cnt = 0usize;
    let mut false_certs = 0usize;
    let mut all_diffs = 0usize;
    let mut full_postings = 0usize;
    let mut stopped_postings = 0usize;
    let mut reason_counts = [0usize; 5];

    for doc in &cal.op_docs {
        let (_, regime) = if causal_only {
            (ObservableRegimeTelemetry::default(), RegimeModulation::default())
        } else {
            evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, doc)
        };
        let (rels, _) =
            acquire_witness_relationships_fast(doc, &reg_cfg.acq_cfg, reg_cfg.min_witness_q, offline);

        // Full reference register & execution
        let mut reg_full = ExactWitnessRegister::new(reg_cfg);
        reg_full.load_relationships(&rels);
        if offline {
            for c in &doc.candidates {
                reg_full.write_frozen_witness(c);
            }
        }
        let mut deltas_full = Vec::with_capacity(doc.candidates.len());
        let mut bundles_full = Vec::with_capacity(doc.candidates.len());
        for c in &doc.candidates {
            let b = if c.admitted_post_bc1 {
                reg_full.read_eligible_witnesses(c)
            } else {
                WitnessReadBundle::default()
            };
            full_postings += b.witnesses.len();
            let mut d = compute_candidate_delta(c, &b, &bound_cfg.sel_cfg, &regime);
            if bound_cfg.l4_logit_bound > 0.0 && !b.witnesses.is_empty() && !d.abstained_conflict {
                // Worst-case adversarial L4 perturbation within +/- l4_logit_bound for soundness testing!
                let mut worst_k = 0usize;
                for k in 1..4 {
                    if k != c.best_type.index() && c.z_t[k] > c.z_t[worst_k] || worst_k == c.best_type.index() {
                        worst_k = k;
                    }
                }
                for k in 0..4 {
                    d.delta_z_t[k] += if k == c.best_type.index() {
                        -bound_cfg.l4_logit_bound
                    } else if k == worst_k {
                        bound_cfg.l4_logit_bound
                    } else {
                        0.0
                    };
                }
                d.g_entity = d.g_entity.max(0.01);
            }
            bundles_full.push(b);
            deltas_full.push(d);
            if causal_only {
                reg_full.write_frozen_witness(c);
            }
        }
        let post_full = finalize_post_correction_decisions(&doc.candidates, &deltas_full, cap, true);

        // Stopped register & execution
        let mut reg_stop = ExactWitnessRegister::new(reg_cfg);
        reg_stop.load_relationships(&rels);
        if offline {
            for c in &doc.candidates {
                reg_stop.write_frozen_witness(c);
            }
        }
        let mut deltas_stop = Vec::with_capacity(doc.candidates.len());
        let mut stopped_flags = vec![false; doc.candidates.len()];
        for (ci, c) in doc.candidates.iter().enumerate() {
            if !c.admitted_post_bc1 {
                deltas_stop.push(CandidateCorrectionDelta::zero(ci, 0, false, true));
                if causal_only {
                    reg_stop.write_frozen_witness(c);
                }
                continue;
            }
            total_adm += 1;

            let mut skip_read = false;
            let mut skip_write_bug = false;
            match stop_kind {
                "NONE" => {}
                "AT1" => {
                    let b = reg_stop.read_eligible_witnesses(c);
                    stopped_postings += b.witnesses.len();
                    if b.witnesses.is_empty() && !b.has_aq7_conflict {
                        reason_counts[StopReason::StopNoEvidence.index()] += 1;
                        stopped_cnt += 1;
                        deltas_stop.push(CandidateCorrectionDelta::zero(ci, 0, false, true));
                    } else {
                        let mut d = compute_candidate_delta(c, &b, &bound_cfg.sel_cfg, &regime);
                        if bound_cfg.l4_logit_bound > 0.0 && !b.witnesses.is_empty() && !d.abstained_conflict {
                            d = deltas_full[ci].clone();
                        }
                        deltas_stop.push(d);
                    }
                    if causal_only {
                        reg_stop.write_frozen_witness(c);
                    }
                    continue;
                }
                "AT2" => {
                    if is_guaranteed_zero_delta_op(c, &bound_cfg.sel_cfg, &regime) {
                        skip_read = true;
                        reason_counts[StopReason::StopPolicy.index()] += 1;
                    }
                }
                "CERT" => {
                    let cert = compute_stopping_certificate(c, &doc.candidates, cap, &regime, bound_cfg);
                    if cert.is_certified {
                        skip_read = true;
                        reason_counts[StopReason::StopCertified.index()] += 1;
                    }
                }
                "CERT_BROKEN_SKIP_WRITE" => {
                    let cert = compute_stopping_certificate(c, &doc.candidates, cap, &regime, bound_cfg);
                    if cert.is_certified {
                        skip_read = true;
                        skip_write_bug = true;
                        reason_counts[StopReason::StopCertified.index()] += 1;
                    }
                }
                _ => {}
            }

            if skip_read {
                stopped_cnt += 1;
                stopped_flags[ci] = true;
                deltas_stop.push(CandidateCorrectionDelta::zero(ci, 0, false, true));
            } else {
                let b = reg_stop.read_eligible_witnesses(c);
                stopped_postings += b.witnesses.len();
                if b.witnesses.is_empty() && !b.has_aq7_conflict {
                    reason_counts[StopReason::StopNoEvidence.index()] += 1;
                }
                let mut d = compute_candidate_delta(c, &b, &bound_cfg.sel_cfg, &regime);
                if bound_cfg.l4_logit_bound > 0.0 && !b.witnesses.is_empty() && !d.abstained_conflict {
                    d = deltas_full[ci].clone();
                }
                deltas_stop.push(d);
            }

            if causal_only && !skip_write_bug {
                reg_stop.write_frozen_witness(c);
            }
        }
        let post_stop = finalize_post_correction_decisions(&doc.candidates, &deltas_stop, cap, true);
        for ci in 0..doc.candidates.len() {
            if post_stop[ci].post_disposition != post_full[ci].post_disposition {
                all_diffs += 1;
                if stopped_flags[ci] {
                    false_certs += 1;
                }
            }
        }
    }

    let j = Json::obj()
        .put("arm_id", arm_id)
        .put("action", action.as_str())
        .put("mode", mode.as_str())
        .put("stop_kind", stop_kind)
        .put("admitted_candidates", total_adm as u64)
        .put("stopped_count", stopped_cnt as u64)
        .put("stopped_pct", 100.0 * stopped_cnt as f64 / total_adm.max(1) as f64)
        .put("full_postings_read", full_postings as u64)
        .put("actual_postings_read", stopped_postings as u64)
        .put(
            "postings_saved_pct",
            100.0 * (full_postings.saturating_sub(stopped_postings)) as f64
                / full_postings.max(1) as f64,
        )
        .put("false_certificates", false_certs as u64)
        .put("total_downstream_diffs", all_diffs as u64)
        .put("stop_certified", reason_counts[StopReason::StopCertified.index()] as u64)
        .put("stop_policy", reason_counts[StopReason::StopPolicy.index()] as u64)
        .put("stop_no_evidence", reason_counts[StopReason::StopNoEvidence.index()] as u64);

    (j, false_certs, all_diffs)
}

/// Run the full `CS0..CS7` Certified Computational Stopping & Causal Continuation Audit on `DA-CAL`.
pub fn run_certified_stopping_audit(
    cal: &LoadedPartition,
    cap: &ComposedCapsule,
) -> CertifiedStoppingReport {
    let sel_sp7 = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    let mut sel_override = sel_sp7;
    sel_override.enable_contradictory_override = true;

    let cfg_clean = PerturbationBoundConfig {
        sel_cfg: sel_sp7,
        l4_logit_bound: 0.0,
        u4_logit_bound: 0.0,
        exist_logit_bound: 0.0,
        use_deferral: true,
    };
    let cfg_override = PerturbationBoundConfig {
        sel_cfg: sel_override,
        l4_logit_bound: 0.0,
        u4_logit_bound: 0.0,
        exist_logit_bound: 0.0,
        use_deferral: true,
    };
    let cfg_l4_clip = PerturbationBoundConfig {
        sel_cfg: sel_sp7,
        l4_logit_bound: 0.35,
        u4_logit_bound: 0.0,
        exist_logit_bound: 0.0,
        use_deferral: true,
    };

    let mut cs_rows = Vec::new();
    let mut all_sound = true;

    let (j0, _, _) = eval_stopping_arm_on_cal("CS0_UNSTOPPED_DR_A3", cal, cap, CanonicalAction::DrA3Dd4, ExecutionMode::OfflineSymmetric, &cfg_clean, "NONE");
    cs_rows.push(j0);

    let (j1, fc1, d1) = eval_stopping_arm_on_cal("CS1_AT1_EMPTY_BUCKET", cal, cap, CanonicalAction::DrA3Dd4, ExecutionMode::OfflineSymmetric, &cfg_clean, "AT1");
    all_sound &= fc1 == 0 && d1 == 0;
    cs_rows.push(j1);

    let (j2, fc2, d2) = eval_stopping_arm_on_cal("CS2_AT2_EXACT_ELIG", cal, cap, CanonicalAction::DrA3Dd4, ExecutionMode::OfflineSymmetric, &cfg_clean, "AT2");
    all_sound &= fc2 == 0 && d2 == 0;
    cs_rows.push(j2);

    let (j3, fc3, d3) = eval_stopping_arm_on_cal("CS3_STOP_CERTIFIED_DR_A3_OFFLINE", cal, cap, CanonicalAction::DrA3Dd4, ExecutionMode::OfflineSymmetric, &cfg_clean, "CERT");
    all_sound &= fc3 == 0 && d3 == 0;
    cs_rows.push(j3);

    let (j4, fc4, d4) = eval_stopping_arm_on_cal("CS4_STOP_CERTIFIED_DR_A4_OFFLINE", cal, cap, CanonicalAction::DrA4Dd3All, ExecutionMode::OfflineSymmetric, &cfg_clean, "CERT");
    all_sound &= fc4 == 0 && d4 == 0;
    cs_rows.push(j4);

    let (j5, fc5, d5) = eval_stopping_arm_on_cal("CS5_STOP_CERTIFIED_CONTRADICT_OVERRIDE", cal, cap, CanonicalAction::DrA3Dd4, ExecutionMode::OfflineSymmetric, &cfg_override, "CERT");
    all_sound &= fc5 == 0 && d5 == 0;
    cs_rows.push(j5);

    let (j6, fc6, d6) = eval_stopping_arm_on_cal("CS6_STOP_CERTIFIED_BOUNDED_L4_CLIP035", cal, cap, CanonicalAction::DrA3Dd4, ExecutionMode::OfflineSymmetric, &cfg_l4_clip, "CERT");
    all_sound &= fc6 == 0 && d6 == 0;
    cs_rows.push(j6);

    let (j7a, _, broken_diffs) = eval_stopping_arm_on_cal("CS7A_BROKEN_CAUSAL_SKIP_WRITE", cal, cap, CanonicalAction::DrA3Dd4, ExecutionMode::CausalPrefixOnly, &cfg_clean, "CERT_BROKEN_SKIP_WRITE");
    cs_rows.push(j7a);

    let (j7b, fc7b, fixed_diffs) = eval_stopping_arm_on_cal("CS7B_FIXED_CAUSAL_KEEP_WRITE", cal, cap, CanonicalAction::DrA3Dd4, ExecutionMode::CausalPrefixOnly, &cfg_clean, "CERT");
    all_sound &= fc7b == 0 && fixed_diffs == 0;
    cs_rows.push(j7b);

    CertifiedStoppingReport {
        cs_rows,
        all_sound_zero_false_certs: all_sound,
        causal_broken_write_skip_diffs: broken_diffs,
        causal_fixed_write_keep_diffs: fixed_diffs,
    }
}

// ============================================================================
// 6. Integrity Authority Adapter & Minimal Composition Factorial (`MIN0..MIN8`)
// ============================================================================

/// Configuration hook connecting Integrity Authority (Stage R2) cleanly into R3/R4.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct IntegrityAuthorityConfig {
    pub scope_policy: ScopeRetentionPolicy,
    /// Maximum group influence weight `b_g` per `PhysicalOccurrenceGroup` (`<= 1.0`).
    pub max_group_influence_bg: f64,
    /// Maximum additive L4 logit residual bound `clip_B`.
    pub clip_l4_logit_bound: f64,
    /// Require strict corroboration (`>= 2` independent groups or high-reliability exact/alias).
    pub require_corroboration: bool,
    /// Enforce exact zero-evidence identity (`g == 0 => Delta == 0`).
    pub enforce_zero_evidence_identity: bool,
}

impl Default for IntegrityAuthorityConfig {
    fn default() -> Self {
        Self {
            scope_policy: ScopeRetentionPolicy::ScopeConditionedRetention,
            max_group_influence_bg: 1.0,
            clip_l4_logit_bound: 0.35,
            require_corroboration: true,
            enforce_zero_evidence_identity: true,
        }
    }
}

/// Complete Stage R3/R4 learned model & authority bundle fitted strictly on `DA-ACQ`.
#[derive(Clone, Debug)]
pub struct LearnedR3R4Bundle {
    pub consequence_suite: ConsequenceSuite,
    pub direct_l3_model: StandardizedLinearModel,
    pub gate_e_model: StandardizedLinearModel,
    pub l4_class_heads: [StandardizedLinearModel; 4],
    pub integrity_cfg: IntegrityAuthorityConfig,
    pub mu: f64,
}

#[derive(Clone, Debug)]
pub struct MinimalCompositionStep {
    pub arm_id: String,
    pub exec_mode: ExecutionMode,
    pub cal_tune_metrics: AggregateMetrics,
    pub cal_freeze_metrics: AggregateMetrics,
    pub cal_full_metrics: AggregateMetrics,
    pub cal_tune_postings: usize,
    pub cal_freeze_postings: usize,
    pub cal_full_postings: usize,
    pub stop_reason_counts: [usize; 5],
    pub certified_stop_pct: f64,
    pub bootstrap_vs_dd4_full: BootstrapCi,
    pub bootstrap_vs_frozen_full: BootstrapCi,
}

impl MinimalCompositionStep {
    pub fn to_json(&self) -> Json {
        Json::obj()
            .put("arm_id", self.arm_id.as_str())
            .put("exec_mode", self.exec_mode.as_str())
            .put("cal_full", self.cal_full_metrics.to_json())
            .put("cal_tune", self.cal_tune_metrics.to_json())
            .put("cal_freeze", self.cal_freeze_metrics.to_json())
            .put("cal_tune_postings", self.cal_tune_postings as u64)
            .put("cal_freeze_postings", self.cal_freeze_postings as u64)
            .put("cal_full_postings", self.cal_full_postings as u64)
            .put("certified_stop_pct", self.certified_stop_pct)
            .put("stop_certified", self.stop_reason_counts[StopReason::StopCertified.index()] as u64)
            .put("stop_policy", self.stop_reason_counts[StopReason::StopPolicy.index()] as u64)
            .put("stop_budget", self.stop_reason_counts[StopReason::StopBudget.index()] as u64)
            .put("stop_no_evidence", self.stop_reason_counts[StopReason::StopNoEvidence.index()] as u64)
            .put("stop_authority", self.stop_reason_counts[StopReason::StopAuthority.index()] as u64)
            .put("bootstrap_vs_dd4", self.bootstrap_vs_dd4_full.to_json())
            .put("bootstrap_vs_frozen", self.bootstrap_vs_frozen_full.to_json())
    }
}

#[derive(Clone, Copy, Debug)]
struct MinExecutionPolicy {
    arm_id: &'static str,
    exec_mode: ExecutionMode,
    use_l3_scalar: bool,
    use_conseq_vec: bool,
    use_calibrated_conseq: bool,
    use_two_step_scout: bool,
    use_scalar_l4: bool,
    use_integrity_authority: bool,
    use_certified_stop: bool,
}

fn fit_l4_models_on_acq(
    acq: &LoadedPartition,
    cap: &ComposedCapsule,
) -> Result<(StandardizedLinearModel, [StandardizedLinearModel; 4]), String> {
    let reg_cfg = DemandConfig::dd4_narrow_aq0_aq2_aq7(ExecutionMode::OfflineSymmetric).reg_cfg;
    let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);

    let mut gx = Vec::new();
    let mut gy = Vec::new();
    let mut gw = Vec::new();

    let mut cls_xs: [Vec<Vec<f64>>; 4] = [Vec::new(), Vec::new(), Vec::new(), Vec::new()];
    let mut cls_ys: [Vec<f64>; 4] = [Vec::new(), Vec::new(), Vec::new(), Vec::new()];
    let mut cls_ws: [Vec<f64>; 4] = [Vec::new(), Vec::new(), Vec::new(), Vec::new()];

    for (doc, truth) in acq.op_docs.iter().zip(acq.truths.iter()) {
        let (telemetry, regime) =
            evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, doc);
        let (rels, _) = acquire_witness_relationships_fast(
            doc,
            &reg_cfg.acq_cfg,
            reg_cfg.min_witness_q,
            true,
        );
        let mut reg = ExactWitnessRegister::new(reg_cfg);
        reg.load_relationships(&rels);
        for c in &doc.candidates {
            reg.write_frozen_witness(c);
        }

        let mut span_to_truth: BTreeMap<(u32, u32), usize> = BTreeMap::new();
        let mut gold_spans: Vec<(u32, u32)> = Vec::new();
        for (oi, o) in truth.occurrences.iter().enumerate() {
            let key = (o.start_byte, o.end_byte);
            match span_to_truth.get(&key) {
                Some(&prev) if truth.occurrences[prev].entity_sup && !o.entity_sup => {}
                _ => {
                    span_to_truth.insert(key, oi);
                }
            }
            if o.entity_sup {
                gold_spans.push(key);
            }
        }

        for c in &doc.candidates {
            if !c.admitted_post_bc1 {
                continue;
            }
            let b = reg.read_eligible_witnesses(c);
            if b.witnesses.is_empty() {
                continue;
            }
            let d = compute_candidate_delta(c, &b, &sel_cfg, &regime);
            let n_pg = distinct_phys_groups_count(&b.witnesses);
            let cs_dummy = vec![0.5f64; b.witnesses.len()];
            let sit_h = extract_situational_features(
                c,
                &b.witnesses,
                &cs_dummy,
                n_pg,
                &telemetry,
                &regime,
                d.g_entity,
                d.delta_z_t,
                d.abstained_conflict,
            );

            let opt_o = span_to_truth
                .get(&(c.start_byte, c.end_byte))
                .map(|&oi| &truth.occurrences[oi]);
            let overlaps = gold_spans.iter().any(|&(gs, ge)| {
                (c.start_byte, c.end_byte) != (gs, ge) && c.start_byte < ge && gs < c.end_byte
            });
            let gold_entity_sup = opt_o.map(|o| o.entity_sup);
            let true_k = if !truth.is_craft {
                opt_o
                    .filter(|o| o.entity_sup && o.type_sup)
                    .and_then(|o| o.mapped_type)
                    .map(|mt| mt.index())
            } else {
                None
            };

            let (post_disp, _, _, _, _, _) = eval_single_cand_decision(c, &d, cap);
            let (tp0, fp0, _) = outcome_class_at_cand(
                c.frozen_disposition,
                gold_entity_sup,
                true_k,
                truth.partially_annotated,
                overlaps,
                truth.is_craft,
            );
            let (tp1, fp1, _) = outcome_class_at_cand(
                post_disp,
                gold_entity_sup,
                true_k,
                truth.partially_annotated,
                overlaps,
                truth.is_craft,
            );
            let rf = usize::from(!tp0 && tp1) + usize::from(fp0 && !fp1);
            let la = usize::from(tp0 && !tp1) + usize::from(!fp0 && fp1);
            if rf > 0 {
                gx.push(sit_h.to_vec());
                gy.push(1.0);
                gw.push(1.0);
            } else if la > 0 {
                gx.push(sit_h.to_vec());
                gy.push(0.0);
                gw.push(1.0);
            }

            if let Some(tk) = true_k {
                for k in 0..4 {
                    cls_xs[k].push(sit_h.to_vec());
                    cls_ys[k].push(if tk == k { 1.0 } else { 0.0 });
                    cls_ws[k].push(1.0);
                }
            }
        }
    }

    let gate_e = fit_logistic_safe(&gx, &gy, &gw, 2.0, 25)?;
    let mut heads = Vec::with_capacity(4);
    for k in 0..4 {
        heads.push(fit_logistic_safe(&cls_xs[k], &cls_ys[k], &cls_ws[k], 8.0, 20)?);
    }
    Ok((
        gate_e,
        [
            heads.remove(0),
            heads.remove(0),
            heads.remove(0),
            heads.remove(0),
        ],
    ))
}

fn evaluate_min_policy_on_cal(
    cal: &LoadedPartition,
    cap: &ComposedCapsule,
    bundle_model: &LearnedR3R4Bundle,
    pol: MinExecutionPolicy,
) -> (
    AggregateMetrics,
    AggregateMetrics,
    AggregateMetrics,
    Vec<DocTransitionCounts>,
    usize,
    usize,
    usize,
    [usize; 5],
    f64,
) {
    let causal_only = pol.exec_mode == ExecutionMode::CausalPrefixOnly;
    let offline = !causal_only;
    let mut reg_cfg_dd4 = DemandConfig::dd4_narrow_aq0_aq2_aq7(pol.exec_mode).reg_cfg;
    let mut reg_cfg_aq0 = DemandConfig::dd2_exact_surface(pol.exec_mode).reg_cfg;
    reg_cfg_aq0.acq_cfg = AcquisitionConfig::AQ0_ONLY;
    reg_cfg_dd4.acq_cfg = CanonicalAction::DrA3Dd4.acq_config();

    let mut sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    if pol.use_integrity_authority && bundle_model.integrity_cfg.require_corroboration {
        sel_cfg.single_reliable_floor = 0.62;
    }

    let cert_cfg = PerturbationBoundConfig {
        sel_cfg,
        l4_logit_bound: 0.0,
        u4_logit_bound: 0.0,
        exist_logit_bound: 0.0,
        use_deferral: true,
    };

    let mut doc_counts = Vec::with_capacity(cal.op_docs.len());
    let mut tune_counts = Vec::new();
    let mut freeze_counts = Vec::new();
    let (mut p_tune, mut p_freeze, mut p_full) = (0usize, 0usize, 0usize);
    let mut reason_counts = [0usize; 5];
    let mut total_adm = 0usize;

    for (doc, truth) in cal.op_docs.iter().zip(cal.truths.iter()) {
        let ctx = DocFeatureContext::build(doc, pol.exec_mode);
        let (off_telemetry, off_regime) = if causal_only {
            (ObservableRegimeTelemetry::default(), RegimeModulation::default())
        } else {
            evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, doc)
        };

        let (rels_dd4, _) = acquire_witness_relationships_fast(
            doc,
            &reg_cfg_dd4.acq_cfg,
            reg_cfg_dd4.min_witness_q,
            offline,
        );
        let mut reg_dd4 = ExactWitnessRegister::new(reg_cfg_dd4);
        reg_dd4.load_relationships(&rels_dd4);

        let mut reg_aq0_opt = if pol.use_two_step_scout {
            let (rels_aq0, _) = acquire_witness_relationships_fast(
                doc,
                &reg_cfg_aq0.acq_cfg,
                reg_cfg_aq0.min_witness_q,
                offline,
            );
            let mut r0 = ExactWitnessRegister::new(reg_cfg_aq0);
            r0.load_relationships(&rels_aq0);
            Some(r0)
        } else {
            None
        };

        if offline {
            for c in &doc.candidates {
                reg_dd4.write_frozen_witness(c);
                if let Some(r0) = reg_aq0_opt.as_mut() {
                    r0.write_frozen_witness(c);
                }
            }
        }

        let adm_total_doc = doc.candidates.iter().filter(|c| c.admitted_post_bc1).count();
        let tok_n = doc.tokens.len().max(1) as f64;
        let mut pref_adm = 0usize;
        let mut pref_def = 0usize;
        let mut pref_sum_q = 0.0f64;

        let mut doc_postings = 0usize;
        let mut disps = Vec::with_capacity(doc.candidates.len());

        for (ci, c) in doc.candidates.iter().enumerate() {
            if !c.admitted_post_bc1 {
                disps.push((c.frozen_disposition, false));
                if causal_only {
                    reg_dd4.write_frozen_witness(c);
                    if let Some(r0) = reg_aq0_opt.as_mut() {
                        r0.write_frozen_witness(c);
                    }
                }
                continue;
            }
            total_adm += 1;
            pref_adm += 1;
            if c.frozen_disposition == RecognitionDisposition::EntityTypeUnknown {
                pref_def += 1;
            }
            pref_sum_q += c.q;

            let (doc_adm_dens, doc_def_fr, doc_mq, telemetry, regime) = if causal_only {
                let ooo_f = ctx.obs_ooo_frac_before[ci];
                let rep_f = ctx.obs_repeat_frac_before[ci];
                let gain = ((1.0 - 0.65 * ooo_f).clamp(0.35, 1.0)
                    * (0.75 + 0.25 * rep_f).clamp(0.75, 1.0))
                .clamp(0.35, 1.0);
                let rm = RegimeModulation {
                    policy: RegimePolicy::Rg3ContinuousRegimeModulated,
                    regime_class: ObservableRegimeClass::MixedSectionNarrative,
                    gain_scale: gain,
                    preserve_floor_shift: (0.10 * ooo_f).clamp(0.0, 0.08),
                    require_strict_corroboration: ooo_f >= 0.40,
                };
                let mut tm = ObservableRegimeTelemetry::default();
                tm.pass1_ooo_fraction = ooo_f;
                tm.pass1_repeat_surface_fraction = rep_f;
                let pref_tok = (c.tok_end as usize).max(1) as f64;
                (
                    pref_adm as f64 / pref_tok,
                    pref_def as f64 / pref_adm.max(1) as f64,
                    pref_sum_q / pref_adm.max(1) as f64,
                    tm,
                    rm,
                )
            } else {
                (
                    adm_total_doc as f64 / tok_n,
                    off_telemetry.pass1_deferred_fraction,
                    off_telemetry.pass1_mean_q_admitted,
                    off_telemetry.clone(),
                    off_regime,
                )
            };

            let (_, _, pre_action_x) = extract_pre_action_features(
                c,
                doc,
                &ctx,
                ci,
                pol.exec_mode,
                doc_adm_dens,
                doc_def_fr,
                doc_mq,
            );

            // Step 1: Certified Stopping check BEFORE any register read
            if pol.use_certified_stop {
                let cert =
                    compute_stopping_certificate(c, &doc.candidates, cap, &regime, &cert_cfg);
                if cert.is_certified {
                    reason_counts[StopReason::StopCertified.index()] += 1;
                    disps.push((c.frozen_disposition, false));
                    if causal_only {
                        // CRITICAL: Pass-1 witness WRITE still occurs!
                        reg_dd4.write_frozen_witness(c);
                        if let Some(r0) = reg_aq0_opt.as_mut() {
                            r0.write_frozen_witness(c);
                        }
                    }
                    continue;
                }
            }

            // Step 2: Action selection (L3 Scalar vs Consequence Vector vs Always-DD4 + optional 2-Step Scout)
            let chosen_action = if pol.use_conseq_vec {
                let allowed: &[CanonicalAction] = if pol.use_two_step_scout {
                    &[
                        CanonicalAction::DrA0StopFrozen,
                        CanonicalAction::DrA3Dd4,
                        CanonicalAction::DrA6TwoStepScoutThenProbe,
                    ]
                } else {
                    &[CanonicalAction::DrA0StopFrozen, CanonicalAction::DrA3Dd4]
                };
                bundle_model
                    .consequence_suite
                    .best_action_consequence(&pre_action_x, allowed, pol.use_calibrated_conseq)
                    .0
            } else if pol.use_l3_scalar {
                let u_hat = bundle_model.direct_l3_model.logit(&pre_action_x);
                let c_hat = bundle_model
                    .consequence_suite
                    .cost_dd4
                    .logit(&pre_action_x)
                    .max(0.0);
                if u_hat - bundle_model.mu * c_hat > 0.0 {
                    if pol.use_two_step_scout {
                        CanonicalAction::DrA6TwoStepScoutThenProbe
                    } else {
                        CanonicalAction::DrA3Dd4
                    }
                } else {
                    CanonicalAction::DrA0StopFrozen
                }
            } else if pol.use_two_step_scout {
                CanonicalAction::DrA6TwoStepScoutThenProbe
            } else {
                CanonicalAction::DrA3Dd4
            };

            if chosen_action == CanonicalAction::DrA0StopFrozen {
                reason_counts[StopReason::StopPolicy.index()] += 1;
                disps.push((c.frozen_disposition, false));
                if causal_only {
                    reg_dd4.write_frozen_witness(c);
                    if let Some(r0) = reg_aq0_opt.as_mut() {
                        r0.write_frozen_witness(c);
                    }
                }
                continue;
            }

            // Helper to compute delta with/without Integrity Authority
            let compute_delta_with_auth =
                |bundle: &WitnessReadBundle| -> (CandidateCorrectionDelta, bool) {
                    if pol.use_integrity_authority {
                        let out = compute_candidate_delta_with_provenance(
                            c,
                            bundle,
                            &sel_cfg,
                            &regime,
                            bundle_model.integrity_cfg.scope_policy,
                        );
                        let mut d = out.delta;
                        if bundle_model.integrity_cfg.enforce_zero_evidence_identity
                            && d.g_entity == 0.0
                        {
                            d.delta_z_t = [0.0; 4];
                            d.delta_z_e = 0.0;
                            d.delta_z_u = 0.0;
                        }
                        let vetoed = out.cross_class_group_conflict || d.abstained_conflict;
                        (d, vetoed)
                    } else {
                        let d = compute_candidate_delta(c, bundle, &sel_cfg, &regime);
                        let vetoed = d.abstained_conflict;
                        (d, vetoed)
                    }
                };

            // Step 3: Read witnesses (1-step or 2-step Scout-then-Probe)
            let (bundle_used, delta_used, auth_veto) =
                match chosen_action {
                    CanonicalAction::DrA1Aq0Exact => {
                        let r0 = reg_aq0_opt.as_ref().unwrap_or(&reg_dd4);
                        let b1 = r0.read_eligible_witnesses(c);
                        doc_postings += b1.witnesses.len();
                        let (d1, v1) = compute_delta_with_auth(&b1);
                        (b1, d1, v1)
                    }
                    CanonicalAction::DrA6TwoStepScoutThenProbe => {
                        let r0 = reg_aq0_opt.as_ref().unwrap_or(&reg_dd4);
                        let b1 = r0.read_eligible_witnesses(c);
                        doc_postings += b1.witnesses.len();
                        let (d1, v1) = compute_delta_with_auth(&b1);
                        let (_, bt1, rp1, _, _, _) = eval_single_cand_decision(c, &d1, cap);
                        if should_escalate_dr_a6_after_scout(c, &b1, &d1, &rp1, bt1, cap) {
                            let b3 = reg_dd4.read_eligible_witnesses(c);
                            // Incremental AQ2+AQ7 postings beyond already-read AQ0
                            doc_postings += b3.witnesses.len().saturating_sub(b1.witnesses.len());
                            let (d3, v3) = compute_delta_with_auth(&b3);
                            (b3, d3, v3)
                        } else {
                            (b1, d1, v1)
                        }
                    }
                    _ => {
                        let b3 = reg_dd4.read_eligible_witnesses(c);
                        doc_postings += b3.witnesses.len();
                        let (d3, v3) = compute_delta_with_auth(&b3);
                        (b3, d3, v3)
                    }
                };

            if bundle_used.witnesses.is_empty() {
                reason_counts[StopReason::StopNoEvidence.index()] += 1;
            } else if auth_veto || delta_used.g_entity == 0.0 {
                if auth_veto {
                    reason_counts[StopReason::StopAuthority.index()] += 1;
                } else {
                    reason_counts[StopReason::StopPolicy.index()] += 1;
                }
            }

            // Step 4: L4 interpretation (frozen SP7 vs Scalar Gate)
            if pol.use_scalar_l4
                && !bundle_used.witnesses.is_empty()
                && !delta_used.abstained_conflict
                && delta_used.g_entity > 0.0
                && matches!(
                    c.frozen_disposition,
                    RecognitionDisposition::EntityTyped(_)
                        | RecognitionDisposition::EntityTypeUnknown
                )
            {
                let n_pg = distinct_phys_groups_count(&bundle_used.witnesses);
                let cs_dummy = vec![0.5f64; bundle_used.witnesses.len()];
                let sit_h = extract_situational_features(
                    c,
                    &bundle_used.witnesses,
                    &cs_dummy,
                    n_pg,
                    &telemetry,
                    &regime,
                    delta_used.g_entity,
                    delta_used.delta_z_t,
                    delta_used.abstained_conflict,
                );
                let ge = sigmoid(bundle_model.gate_e_model.logit(&sit_h));
                let gate_scale = if ge < 0.35 {
                    0.0
                } else {
                    (0.75 + 0.25 * ge).min(1.0)
                };
                let mut z_t = c.z_t;
                for k in 0..4 {
                    z_t[k] += gate_scale * delta_used.delta_z_t[k];
                }
                if gate_scale == 0.0 {
                    reason_counts[StopReason::StopPolicy.index()] += 1;
                    disps.push((c.frozen_disposition, false));
                } else {
                    let (probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
                    let bk = (0..4)
                        .max_by(|&a, &b| probs[a].total_cmp(&probs[b]))
                        .unwrap_or(0);
                    let disp = if probs[bk] < cap.tau_defer {
                        RecognitionDisposition::EntityTypeUnknown
                    } else {
                        RecognitionDisposition::EntityTyped(EntityClass::from_index(bk))
                    };
                    disps.push((disp, true));
                }
            } else {
                let (post_disp, _, _, _, _, _) = eval_single_cand_decision(c, &delta_used, cap);
                disps.push((post_disp, delta_used.g_entity > 0.0));
            }

            if causal_only {
                reg_dd4.write_frozen_witness(c);
                if let Some(r0) = reg_aq0_opt.as_mut() {
                    r0.write_frozen_witness(c);
                }
            }
        }

        let cnt = score_dispositions_on_doc(truth, &doc.candidates, &disps);
        p_full += doc_postings;
        match truth.cal_sub.as_deref() {
            Some("CAL_TUNE") => {
                p_tune += doc_postings;
                tune_counts.push(cnt.clone());
            }
            Some("CAL_FREEZE") => {
                p_freeze += doc_postings;
                freeze_counts.push(cnt.clone());
            }
            _ => {}
        }
        doc_counts.push(cnt);
    }

    let cert_pct =
        100.0 * reason_counts[StopReason::StopCertified.index()] as f64 / total_adm.max(1) as f64;
    (
        aggregate_counts(pol.arm_id, &doc_counts),
        aggregate_counts(pol.arm_id, &tune_counts),
        aggregate_counts(pol.arm_id, &freeze_counts),
        doc_counts,
        p_tune,
        p_freeze,
        p_full,
        reason_counts,
        cert_pct,
    )
}

/// Evaluate Minimal Composition Factorial `MIN0..MIN8` on `DA-CAL` (`CAL_TUNE=69` and `CAL_FREEZE=94`)
/// with all learned parameters fitted strictly on `DA-ACQ (475)`.
pub fn run_minimal_composition_factorial(
    acq: &LoadedPartition,
    cal: &LoadedPartition,
    acq_traces: &[R3CandidateTraceRecord],
    cal_traces: &[R3CandidateTraceRecord],
    cap: &ComposedCapsule,
    mu: f64,
) -> Result<(LearnedR3R4Bundle, Vec<MinimalCompositionStep>), String> {
    let (consequence_suite, _) =
        fit_and_eval_consequence_models(acq_traces, cal_traces, cap, mu)?;
    let (gate_e_model, l4_class_heads) = fit_l4_models_on_acq(acq, cap)?;

    let bundle_model = LearnedR3R4Bundle {
        direct_l3_model: consequence_suite.direct_utility_dd4.clone(),
        consequence_suite,
        gate_e_model,
        l4_class_heads,
        integrity_cfg: IntegrityAuthorityConfig::default(),
        mu,
    };

    // Frozen baseline reference for paired bootstrap
    let mut frozen_docs = Vec::with_capacity(cal.op_docs.len());
    for (doc, truth) in cal.op_docs.iter().zip(cal.truths.iter()) {
        let disps: Vec<(RecognitionDisposition, bool)> = doc
            .candidates
            .iter()
            .map(|c| (c.frozen_disposition, false))
            .collect();
        frozen_docs.push(score_dispositions_on_doc(truth, &doc.candidates, &disps));
    }

    let policies = [
        MinExecutionPolicy {
            arm_id: "MIN0_DD4_FROZEN",
            exec_mode: ExecutionMode::OfflineSymmetric,
            use_l3_scalar: false,
            use_conseq_vec: false,
            use_calibrated_conseq: false,
            use_two_step_scout: false,
            use_scalar_l4: false,
            use_integrity_authority: false,
            use_certified_stop: false,
        },
        MinExecutionPolicy {
            arm_id: "MIN1_L3_ONLY",
            exec_mode: ExecutionMode::OfflineSymmetric,
            use_l3_scalar: true,
            use_conseq_vec: false,
            use_calibrated_conseq: false,
            use_two_step_scout: false,
            use_scalar_l4: false,
            use_integrity_authority: false,
            use_certified_stop: false,
        },
        MinExecutionPolicy {
            arm_id: "MIN2_SCALAR_L4_ONLY",
            exec_mode: ExecutionMode::OfflineSymmetric,
            use_l3_scalar: false,
            use_conseq_vec: false,
            use_calibrated_conseq: false,
            use_two_step_scout: false,
            use_scalar_l4: true,
            use_integrity_authority: false,
            use_certified_stop: false,
        },
        MinExecutionPolicy {
            arm_id: "MIN3_L3_PLUS_SCALAR_L4",
            exec_mode: ExecutionMode::OfflineSymmetric,
            use_l3_scalar: true,
            use_conseq_vec: false,
            use_calibrated_conseq: false,
            use_two_step_scout: false,
            use_scalar_l4: true,
            use_integrity_authority: false,
            use_certified_stop: false,
        },
        MinExecutionPolicy {
            arm_id: "MIN4_PLUS_INTEGRITY_AUTH",
            exec_mode: ExecutionMode::OfflineSymmetric,
            use_l3_scalar: true,
            use_conseq_vec: false,
            use_calibrated_conseq: false,
            use_two_step_scout: false,
            use_scalar_l4: true,
            use_integrity_authority: true,
            use_certified_stop: false,
        },
        MinExecutionPolicy {
            arm_id: "MIN5_PLUS_CERTIFIED_STOP",
            exec_mode: ExecutionMode::OfflineSymmetric,
            use_l3_scalar: true,
            use_conseq_vec: false,
            use_calibrated_conseq: false,
            use_two_step_scout: false,
            use_scalar_l4: true,
            use_integrity_authority: true,
            use_certified_stop: true,
        },
        MinExecutionPolicy {
            arm_id: "MIN6_PLUS_CONSEQ_VECTORS",
            exec_mode: ExecutionMode::OfflineSymmetric,
            use_l3_scalar: false,
            use_conseq_vec: true,
            use_calibrated_conseq: false,
            use_two_step_scout: false,
            use_scalar_l4: true,
            use_integrity_authority: true,
            use_certified_stop: true,
        },
        MinExecutionPolicy {
            arm_id: "MIN7_PLUS_TWO_STEP_SCOUT",
            exec_mode: ExecutionMode::OfflineSymmetric,
            use_l3_scalar: false,
            use_conseq_vec: true,
            use_calibrated_conseq: false,
            use_two_step_scout: true,
            use_scalar_l4: true,
            use_integrity_authority: true,
            use_certified_stop: true,
        },
        MinExecutionPolicy {
            arm_id: "MIN8_FULL_REC_OFFLINE",
            exec_mode: ExecutionMode::OfflineSymmetric,
            use_l3_scalar: false,
            use_conseq_vec: true,
            use_calibrated_conseq: true,
            use_two_step_scout: true,
            use_scalar_l4: true,
            use_integrity_authority: true,
            use_certified_stop: true,
        },
        MinExecutionPolicy {
            arm_id: "MIN8_FULL_REC_CAUSAL",
            exec_mode: ExecutionMode::CausalPrefixOnly,
            use_l3_scalar: false,
            use_conseq_vec: true,
            use_calibrated_conseq: true,
            use_two_step_scout: true,
            use_scalar_l4: true,
            use_integrity_authority: true,
            use_certified_stop: true,
        },
    ];

    let mut steps = Vec::with_capacity(policies.len());
    let mut dd4_ref_docs: Option<Vec<DocTransitionCounts>> = None;

    for pol in policies {
        let (full_m, tune_m, freeze_m, doc_cnts, pt, pf, pfull, reasons, cert_pct) =
            evaluate_min_policy_on_cal(cal, cap, &bundle_model, pol);
        if pol.arm_id == "MIN0_DD4_FROZEN" {
            dd4_ref_docs = Some(doc_cnts.clone());
        }
        let boot_dd4 = grouped_component_bootstrap(
            &format!("{}_VS_DD4", pol.arm_id),
            dd4_ref_docs.as_deref().unwrap_or(&doc_cnts),
            &doc_cnts,
            2000,
            20261207,
        );
        let boot_frz = grouped_component_bootstrap(
            &format!("{}_VS_FROZEN", pol.arm_id),
            &frozen_docs,
            &doc_cnts,
            2000,
            20261208,
        );
        steps.push(MinimalCompositionStep {
            arm_id: pol.arm_id.to_string(),
            exec_mode: pol.exec_mode,
            cal_tune_metrics: tune_m,
            cal_freeze_metrics: freeze_m,
            cal_full_metrics: full_m,
            cal_tune_postings: pt,
            cal_freeze_postings: pf,
            cal_full_postings: pfull,
            stop_reason_counts: reasons,
            certified_stop_pct: cert_pct,
            bootstrap_vs_dd4_full: boot_dd4,
            bootstrap_vs_frozen_full: boot_frz,
        });
    }

    Ok((bundle_model, steps))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stop_certificate_soundness_sanity() {
        let mut cap_cand = OperationalCandidate {
            cand_idx: 0,
            start_byte: 0,
            end_byte: 5,
            tok_start: 0,
            tok_end: 1,
            sentence_id: 0,
            paragraph_id: 0,
            section_id: 0,
            surface: "Alice".to_string(),
            p6_origin_mask: 1,
            p6_pattern_id: 0,
            z_e: 2.0,
            q: 0.90,
            z_t: [4.5, 0.2, 0.1, 0.0],
            r_probs: [0.97, 0.013, 0.012, 0.010],
            z_u: 3.0,
            u: 0.95,
            best_type: EntityClass::Person,
            best_type_prob: 0.97,
            second_type_prob: 0.013,
            admitted_pre_bc1: true,
            bc1_suppressed: false,
            admitted_post_bc1: true,
            frozen_disposition: RecognitionDisposition::EntityTyped(EntityClass::Person),
            feature_digest_u64: 1,
            base_feat_count: 5,
            rf3_feat_count: 1,
            rf1_feat_count: 1,
        };
        let rt = crate::wm01d_eval::load_frozen_runtime();
        if let Ok(rt) = rt {
            let mut sel = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
            sel.enable_contradictory_override = true;
            let cfg = PerturbationBoundConfig {
                sel_cfg: sel,
                l4_logit_bound: 0.35,
                u4_logit_bound: 0.0,
                exist_logit_bound: 0.0,
                use_deferral: true,
            };
            let reg = RegimeModulation::default();
            let c1 = compute_stopping_certificate(&cap_cand, std::slice::from_ref(&cap_cand), &rt.cap, &reg, &cfg);
            assert!(c1.is_certified);

            // Narrow margin should NOT certify under L4 + override
            cap_cand.z_t = [1.2, 0.9, 0.0, 0.0];
            cap_cand.best_type_prob = 0.45;
            cap_cand.second_type_prob = 0.33;
            let c2 = compute_stopping_certificate(&cap_cand, std::slice::from_ref(&cap_cand), &rt.cap, &reg, &cfg);
            assert!(!c2.is_certified);
        }
    }
}

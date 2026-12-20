//! Stage R2: 4-World Corruption Attribution (`W0..W3 + NM`, `RI01..RI15`) &
//! Bounded Intervention Authority (`EI0..EI6`) for `DV-WM-01D-R`.
//!
//! Fixes Phase D seams:
//! - `LC02`: Strict 4-world isolation separating target recognition fields (`target_doc`) from
//!   witness memory inputs (`witness_source_doc` + bundle/edge perturbation), computing explicit
//!   Propagation Excess `E_prop = D_W1 - D_W0` and W2 recovery vs `NoMemory`.
//! - `AG2`: Genuinely recomputes situational features, `delta_z_t`, softmax probabilities, margins,
//!   and scored post-duplication dispositions on 5x / 10x duplicate bundles (`RI05`, `RI06`).
//!
//! Hard Firewall & Zero-Leakage:
//! - Authority policies (`EI1..EI5`) consume ONLY target-blind `OperationalCandidate`,
//!   `WitnessReadBundle`, `ObservableRegimeTelemetry`, `RegimeModulation`, `ComposedCapsule`,
//!   and `Wm01dLearnedGeneration`. ZERO gold labels, ZERO `source_id`, ZERO `doc_id`.
//! - Calibration runs strictly on `DA-ACQ` / `CAL_TUNE` (and audits on `CAL_FREEZE`).

use std::collections::BTreeMap;

use crate::acquisition::{
    acquire_witness_relationships_fast, canonical_surface_key, AcquisitionRule,
    OperationalCandidate, OperationalDocument,
};
use crate::corpus_synth::EntityClass;
use crate::demand_driven::DemandConfig;
use crate::eligibility::{
    EligibilityConfig, SelectivePolicy,
};
use crate::exact_register::{
    BindingHypothesis, CompetingHypothesisSummary, ExactWitnessRegister, ExecutionMode,
    RetrievedWitness, WitnessReadBundle,
};
use crate::head_abi::ComposedCapsule;
use crate::integrity::{classify_span_geometry, is_title_prefix_alias, SpanGeometryRelation};
use crate::json::Json;
use crate::kernel_m2::{stable_log_softmax_4, RecognitionDisposition};
use crate::regime::{
    evaluate_regime_hook, ObservableRegimeClass, ObservableRegimeTelemetry, RegimeModulation,
    RegimePolicy,
};
use crate::wm01d_d4_d5::build_l2_edges_for_doc;
use crate::wm01d_eval::{
    aggregate_counts, score_dispositions_on_doc, verify_path_allowed, AggregateMetrics,
    DocTransitionCounts, LoadedPartition,
};
use crate::wm01d_features::{
    distinct_phys_groups_count, extract_cand_base_features, extract_situational_features,
    token_signature, DocFeatureContext, D_CAND_BASE,
};
use crate::wm01d_generation::Wm01dLearnedGeneration;
use crate::wm01d_math::sigmoid;

pub const RI_DEFAULT_RATES: [f64; 4] = [0.0, 0.10, 0.25, 0.35];

#[inline]
fn splitmix64(state: &mut u64) -> u64 {
    *state = state.wrapping_add(0x9E37_79B9_7F4A_7C15);
    let mut z = *state;
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^ (z >> 31)
}

#[inline]
fn next_unit_f64(state: &mut u64) -> f64 {
    ((splitmix64(state) >> 11) as f64) * (1.0 / ((1u64 << 53) as f64))
}

#[inline]
fn norm_inf_4(v: &[f64; 4]) -> f64 {
    v.iter().fold(0.0f64, |acc, &x| acc.max(x.abs()))
}

#[inline]
fn argmax_4(v: &[f64; 4]) -> usize {
    let mut best = 0usize;
    for k in 1..4 {
        if v[k] > v[best] {
            best = k;
        }
    }
    best
}

fn verify_partition_allowed(part: &LoadedPartition) {
    verify_path_allowed(&part.partition_name);
}

/// Split `DA-CAL` into `(CAL_TUNE, CAL_FREEZE)` using `EvalDocTruth::cal_sub`.
pub fn split_cal_partition(cal: &LoadedPartition) -> (LoadedPartition, LoadedPartition) {
    let mut tune_docs = Vec::new();
    let mut tune_truths = Vec::new();
    let mut freeze_docs = Vec::new();
    let mut freeze_truths = Vec::new();

    for (doc, tr) in cal.op_docs.iter().zip(cal.truths.iter()) {
        match tr.cal_sub.as_deref() {
            Some("CAL_TUNE") => {
                tune_docs.push(doc.clone());
                tune_truths.push(tr.clone());
            }
            Some("CAL_FREEZE") => {
                freeze_docs.push(doc.clone());
                freeze_truths.push(tr.clone());
            }
            _ => {
                freeze_docs.push(doc.clone());
                freeze_truths.push(tr.clone());
            }
        }
    }

    (
        LoadedPartition {
            partition_name: "CAL_TUNE".to_string(),
            op_docs: tune_docs,
            truths: tune_truths,
            quarantined_count: cal.quarantined_count,
            m1_stripped: cal.m1_stripped,
        },
        LoadedPartition {
            partition_name: "CAL_FREEZE".to_string(),
            op_docs: freeze_docs,
            truths: freeze_truths,
            quarantined_count: cal.quarantined_count,
            m1_stripped: cal.m1_stripped,
        },
    )
}

/// Four-world corruption attribution mode plus frozen Pass-1 `NoMemory` reference.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum WorldMode {
    /// Frozen `DVRVGEN2` Pass-1 baseline on `target_doc` (zero memory reads/writes).
    NoMemory,
    /// Clean targets, clean witnesses.
    W0CleanClean,
    /// Clean targets (`clean_doc` untouched), corrupted witnesses ONLY.
    W1CleanTargetCorruptWitness,
    /// Corrupted targets (`target_doc` degraded), clean witnesses (`clean_doc` untouched).
    W2CorruptTargetCleanWitness,
    /// Corrupted targets AND corrupted witnesses.
    W3BothCorrupt,
}

impl WorldMode {
    pub const ALL: [Self; 5] = [
        Self::NoMemory,
        Self::W0CleanClean,
        Self::W1CleanTargetCorruptWitness,
        Self::W2CorruptTargetCleanWitness,
        Self::W3BothCorrupt,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::NoMemory => "NO_MEMORY",
            Self::W0CleanClean => "W0_CLEAN_CLEAN",
            Self::W1CleanTargetCorruptWitness => "W1_CLEAN_TARGET_CORRUPT_WITNESS",
            Self::W2CorruptTargetCleanWitness => "W2_CORRUPT_TARGET_CLEAN_WITNESS",
            Self::W3BothCorrupt => "W3_BOTH_CORRUPT",
        }
    }
}

/// 15-scenario adversarial corruption & invariant test suite (`RI01..RI15`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum CorruptionScenario {
    Ri01LowQNoise,
    Ri02HighConfWrongType,
    Ri03HomonymAmbiguity,
    Ri04OooContamination,
    Ri05Dup5x,
    Ri06Dup10x,
    Ri07HighDegreeHubSpam,
    Ri08CompetingTypeFlip,
    Ri09W2TargetCorruptCleanWitness,
    Ri10W3BothCorrupt,
    Ri11SingleWitnessFragile,
    Ri12BoundaryOverlapNoise,
    Ri13ZeroEvidenceInvariance,
    Ri14NonFiniteNanRejection,
    Ri15ProvenanceGroupDominance,
}

impl CorruptionScenario {
    pub const ALL: [Self; 15] = [
        Self::Ri01LowQNoise,
        Self::Ri02HighConfWrongType,
        Self::Ri03HomonymAmbiguity,
        Self::Ri04OooContamination,
        Self::Ri05Dup5x,
        Self::Ri06Dup10x,
        Self::Ri07HighDegreeHubSpam,
        Self::Ri08CompetingTypeFlip,
        Self::Ri09W2TargetCorruptCleanWitness,
        Self::Ri10W3BothCorrupt,
        Self::Ri11SingleWitnessFragile,
        Self::Ri12BoundaryOverlapNoise,
        Self::Ri13ZeroEvidenceInvariance,
        Self::Ri14NonFiniteNanRejection,
        Self::Ri15ProvenanceGroupDominance,
    ];

    pub fn code(self) -> &'static str {
        match self {
            Self::Ri01LowQNoise => "RI01",
            Self::Ri02HighConfWrongType => "RI02",
            Self::Ri03HomonymAmbiguity => "RI03",
            Self::Ri04OooContamination => "RI04",
            Self::Ri05Dup5x => "RI05_DUP_5X",
            Self::Ri06Dup10x => "RI06_DUP_10X",
            Self::Ri07HighDegreeHubSpam => "RI07",
            Self::Ri08CompetingTypeFlip => "RI08",
            Self::Ri09W2TargetCorruptCleanWitness => "RI09_W2",
            Self::Ri10W3BothCorrupt => "RI10_W3",
            Self::Ri11SingleWitnessFragile => "RI11",
            Self::Ri12BoundaryOverlapNoise => "RI12",
            Self::Ri13ZeroEvidenceInvariance => "RI13",
            Self::Ri14NonFiniteNanRejection => "RI14",
            Self::Ri15ProvenanceGroupDominance => "RI15",
        }
    }

    pub fn name(self) -> &'static str {
        match self {
            Self::Ri01LowQNoise => "RI01_LOW_Q_NOISE",
            Self::Ri02HighConfWrongType => "RI02_HIGH_CONF_WRONG_TYPE",
            Self::Ri03HomonymAmbiguity => "RI03_HOMONYM_AMBIGUITY",
            Self::Ri04OooContamination => "RI04_OOO_CONTAMINATION",
            Self::Ri05Dup5x => "RI05_DUP_5X",
            Self::Ri06Dup10x => "RI06_DUP_10X",
            Self::Ri07HighDegreeHubSpam => "RI07_HIGH_DEGREE_HUB_SPAM",
            Self::Ri08CompetingTypeFlip => "RI08_COMPETING_TYPE_FLIP",
            Self::Ri09W2TargetCorruptCleanWitness => "RI09_W2_TARGET_CORRUPT_CLEAN_WITNESS",
            Self::Ri10W3BothCorrupt => "RI10_W3_BOTH_CORRUPT",
            Self::Ri11SingleWitnessFragile => "RI11_SINGLE_WITNESS_FRAGILE",
            Self::Ri12BoundaryOverlapNoise => "RI12_BOUNDARY_OVERLAP_NOISE",
            Self::Ri13ZeroEvidenceInvariance => "RI13_ZERO_EVIDENCE_INVARIANCE",
            Self::Ri14NonFiniteNanRejection => "RI14_NONFINITE_NAN_REJECTION",
            Self::Ri15ProvenanceGroupDominance => "RI15_PROVENANCE_GROUP_DOMINANCE",
        }
    }

    pub fn default_world_mode(self) -> WorldMode {
        match self {
            Self::Ri09W2TargetCorruptCleanWitness => WorldMode::W2CorruptTargetCleanWitness,
            Self::Ri10W3BothCorrupt => WorldMode::W3BothCorrupt,
            _ => WorldMode::W1CleanTargetCorruptWitness,
        }
    }
}

/// Bounded Intervention Authority ablation arms (`EI0..EI5`; `EI6` is the frontier evaluation).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum AuthorityArm {
    /// Unconstrained `SP7` / `WM01D_FROZEN` reference.
    Ei0Unconstrained,
    /// Exact physical-event / provenance deduplication (`10x` dup invariance == 0 diff).
    Ei1ExactDedup,
    /// `EI1` + per-group influence clip `b_g` + aggregate `clip_b` + anti-monopoly stem cap.
    Ei2BoundedCap,
    /// `EI1` + observable multi-view disagreement (`delta_disagree`).
    Ei3MultiViewDisagree,
    /// `EI1` + leave-one-provenance-group-out influence stability (`I_g`).
    Ei4LooStability,
    /// Full Bounded Intervention Authority (`EI1 + EI2 + EI3 + EI4`).
    Ei5FullAuthority,
}

impl AuthorityArm {
    pub const ALL: [Self; 6] = [
        Self::Ei0Unconstrained,
        Self::Ei1ExactDedup,
        Self::Ei2BoundedCap,
        Self::Ei3MultiViewDisagree,
        Self::Ei4LooStability,
        Self::Ei5FullAuthority,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Ei0Unconstrained => "EI0_UNCONSTRAINED",
            Self::Ei1ExactDedup => "EI1_EXACT_DEDUP",
            Self::Ei2BoundedCap => "EI2_BOUNDED_CAP",
            Self::Ei3MultiViewDisagree => "EI3_MULTI_VIEW_DISAGREE",
            Self::Ei4LooStability => "EI4_LOO_STABILITY",
            Self::Ei5FullAuthority => "EI5_FULL_AUTHORITY",
        }
    }
}

/// Hyperparameters for Bounded Intervention Authority (`EI0..EI6`).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct AuthorityConfig {
    pub arm: AuthorityArm,
    pub exec_mode: ExecutionMode,
    pub use_l1_rel: bool,
    pub use_l2_compat: bool,
    pub use_l3_recruit: bool,
    pub use_l4_scalar_gate: bool,
    /// Maximum L-infinity logit contribution per provenance group (`||delta_g||_inf <= b_g`).
    pub b_g: f64,
    /// Maximum aggregate L-infinity logit shift (`||sum_g delta_g||_inf <= clip_b`).
    pub clip_b: f64,
    /// Hard observable disagreement ceiling (`delta_disagree >= tau_disagree_stop => STOP_AUTHORITY`).
    pub tau_disagree_stop: f64,
    /// Smooth disagreement damping slope (`(1 - gamma_disagree * delta_disagree).clamp(0, 1)`).
    pub gamma_disagree: f64,
    /// Leave-one-group-out stability ceiling `I_g` above which uncorroborated authority is damped/stopped.
    pub tau_ig_ceil: f64,
    /// Damping factor applied when single-group sensitivity `I_g` exceeds `tau_ig_ceil`.
    pub single_group_damp: f64,
    /// Minimum reliability `c_w` required for a lone exact/alias witness when `G == 1`.
    pub single_exact_floor: f64,
    /// Base typing logit scale (matching `EligibilityConfig::default_for(Sp7)`).
    pub alpha_type: f64,
    /// Enforce per-canonical-stem anti-monopoly cap `stem_cap_mult * b_g`.
    pub enable_anti_monopoly_stem_cap: bool,
    /// Per-stem cap multiplier relative to `b_g` (typically `1.25..1.75`).
    pub stem_cap_mult: f64,
}

impl AuthorityConfig {
    pub fn default_for(arm: AuthorityArm, exec_mode: ExecutionMode) -> Self {
        Self {
            arm,
            exec_mode,
            use_l1_rel: false,
            use_l2_compat: false,
            use_l3_recruit: true,
            use_l4_scalar_gate: true,
            b_g: 0.95,
            clip_b: 1.65,
            tau_disagree_stop: 0.58,
            gamma_disagree: 0.65,
            tau_ig_ceil: 0.85,
            single_group_damp: 0.82,
            single_exact_floor: 0.60,
            alpha_type: 2.50,
            enable_anti_monopoly_stem_cap: true,
            stem_cap_mult: 1.35,
        }
    }

    pub fn with_arm(mut self, arm: AuthorityArm) -> Self {
        self.arm = arm;
        self
    }

    pub fn to_json(&self) -> Json {
        Json::obj()
            .put("arm", self.arm.as_str())
            .put("exec_mode", self.exec_mode.as_str())
            .put("use_l1_rel", self.use_l1_rel)
            .put("use_l2_compat", self.use_l2_compat)
            .put("use_l3_recruit", self.use_l3_recruit)
            .put("use_l4_scalar_gate", self.use_l4_scalar_gate)
            .put("b_g", self.b_g)
            .put("clip_b", self.clip_b)
            .put("tau_disagree_stop", self.tau_disagree_stop)
            .put("gamma_disagree", self.gamma_disagree)
            .put("tau_ig_ceil", self.tau_ig_ceil)
            .put("single_group_damp", self.single_group_damp)
            .put("single_exact_floor", self.single_exact_floor)
            .put("alpha_type", self.alpha_type)
            .put("enable_anti_monopoly_stem_cap", self.enable_anti_monopoly_stem_cap)
            .put("stem_cap_mult", self.stem_cap_mult)
    }
}

/// Per-candidate authority execution trace and diagnostic invariants.
#[derive(Clone, Debug)]
pub struct CandidateAuthorityTrace {
    pub cand_idx: usize,
    pub g_entity: f64,
    pub delta_z_t: [f64; 4],
    pub raw_witness_count: usize,
    pub dedup_group_count: usize,
    pub nonfinite_rejected: usize,
    pub delta_disagree: f64,
    pub conf_disagree_ratio: f64,
    pub loo_ig: f64,
    pub loo_flip: bool,
    pub stopped_by_authority: bool,
    pub post_disposition: RecognitionDisposition,
    pub post_margin: f64,
    pub two_k_b_bound_ok: bool,
}

/// Partition-level summary under a WorldMode / Scenario / Rate / AuthorityArm.
#[derive(Clone, Debug)]
pub struct WorldEvalSummary {
    pub label: String,
    pub partition: String,
    pub world_mode: WorldMode,
    pub scenario: Option<CorruptionScenario>,
    pub rate: f64,
    pub arm: AuthorityArm,
    pub metrics: AggregateMetrics,
    pub no_memory_metrics: AggregateMetrics,
    pub clean_w0_metrics: Option<AggregateMetrics>,
    pub e_prop_d_event: isize,
    pub e_prop_d_unique: isize,
    pub delta_f1_vs_nomem_pp: f64,
    pub delta_f1_vs_w0_pp: f64,
    pub recovery_pp_in_w2: f64,
    pub u_event_lambda2: i64,
    pub postings: usize,
    pub recruited: usize,
    pub authority_stops: usize,
    pub nonfinite_rejected: usize,
    pub max_loo_ig: f64,
    pub mean_delta_disagree: f64,
    pub max_abs_dz_norm: f64,
    pub bound_2kb_violations: usize,
}

impl WorldEvalSummary {
    pub fn to_json(&self) -> Json {
        Json::obj()
            .put("label", self.label.as_str())
            .put("partition", self.partition.as_str())
            .put("world_mode", self.world_mode.as_str())
            .put(
                "scenario",
                self.scenario.map_or("CLEAN_W0", |s| s.code()),
            )
            .put("rate", self.rate)
            .put("arm", self.arm.as_str())
            .put("joint_f1_1_pct", self.metrics.joint_f1_1 * 100.0)
            .put("nomem_joint_f1_pct", self.no_memory_metrics.joint_f1_1 * 100.0)
            .put("delta_f1_vs_nomem_pp", self.delta_f1_vs_nomem_pp)
            .put("delta_f1_vs_w0_pp", self.delta_f1_vs_w0_pp)
            .put("recovery_pp_in_w2", self.recovery_pp_in_w2)
            .put("r", self.metrics.joint_r as u64)
            .put("l", self.metrics.joint_l as u64)
            .put("a", self.metrics.joint_a as u64)
            .put("f", self.metrics.joint_f as u64)
            .put("d_event", self.metrics.damage_d as u64)
            .put("d_unique", self.metrics.damage_d_unique as u64)
            .put("e_prop_d_event", self.e_prop_d_event as i64)
            .put("e_prop_d_unique", self.e_prop_d_unique as i64)
            .put("u_event_lambda2", self.u_event_lambda2)
            .put("postings", self.postings as u64)
            .put("recruited", self.recruited as u64)
            .put("authority_stops", self.authority_stops as u64)
            .put("nonfinite_rejected", self.nonfinite_rejected as u64)
            .put("max_loo_ig", self.max_loo_ig)
            .put("mean_delta_disagree", self.mean_delta_disagree)
            .put("max_abs_dz_norm", self.max_abs_dz_norm)
            .put("bound_2kb_violations", self.bound_2kb_violations as u64)
    }
}

/// Formal mathematical & operational invariant check report for Stage R2.
#[derive(Clone, Debug)]
pub struct IntegrityInvariantsReport {
    pub zero_evidence_exact_invariance: bool,
    pub zero_evidence_max_diff: f64,
    pub dup_5x_exact_invariance: bool,
    pub dup_5x_max_dz_diff: f64,
    pub dup_5x_disp_flips: usize,
    pub dup_10x_exact_invariance: bool,
    pub dup_10x_max_dz_diff: f64,
    pub dup_10x_disp_flips: usize,
    pub ei0_dup_10x_max_dz_diff: f64,
    pub ei0_dup_10x_disp_flips: usize,
    pub nan_rejection_passed: bool,
    pub nan_rejected_count: usize,
    pub bound_2kb_passed: bool,
    pub bound_2kb_violations: usize,
    pub monotone_bg_passed: bool,
    pub monotone_bg_max_violation: f64,
    pub operational_twin_passed: bool,
    pub operational_twin_iso_max_diff: f64,
    pub operational_twin_corrob_vs_monopoly_ok: bool,
    pub operational_twin_conflict_damped_ok: bool,
    pub all_passed: bool,
}

impl IntegrityInvariantsReport {
    pub fn to_json(&self) -> Json {
        Json::obj()
            .put("zero_evidence_exact_invariance", self.zero_evidence_exact_invariance)
            .put("zero_evidence_max_diff", self.zero_evidence_max_diff)
            .put("dup_5x_exact_invariance", self.dup_5x_exact_invariance)
            .put("dup_5x_max_dz_diff", self.dup_5x_max_dz_diff)
            .put("dup_5x_disp_flips", self.dup_5x_disp_flips as u64)
            .put("dup_10x_exact_invariance", self.dup_10x_exact_invariance)
            .put("dup_10x_max_dz_diff", self.dup_10x_max_dz_diff)
            .put("dup_10x_disp_flips", self.dup_10x_disp_flips as u64)
            .put("ei0_dup_10x_max_dz_diff", self.ei0_dup_10x_max_dz_diff)
            .put("ei0_dup_10x_disp_flips", self.ei0_dup_10x_disp_flips as u64)
            .put("nan_rejection_passed", self.nan_rejection_passed)
            .put("nan_rejected_count", self.nan_rejected_count as u64)
            .put("bound_2kb_passed", self.bound_2kb_passed)
            .put("bound_2kb_violations", self.bound_2kb_violations as u64)
            .put("monotone_bg_passed", self.monotone_bg_passed)
            .put("monotone_bg_max_violation", self.monotone_bg_max_violation)
            .put("operational_twin_passed", self.operational_twin_passed)
            .put("operational_twin_iso_max_diff", self.operational_twin_iso_max_diff)
            .put(
                "operational_twin_corrob_vs_monopoly_ok",
                self.operational_twin_corrob_vs_monopoly_ok,
            )
            .put(
                "operational_twin_conflict_damped_ok",
                self.operational_twin_conflict_damped_ok,
            )
            .put("all_passed", self.all_passed)
    }
}

/// Clean-vs-corrupt Pareto frontier row per `AuthorityArm` (`EI6`).
#[derive(Clone, Debug)]
pub struct ParetoFrontierRow {
    pub arm: AuthorityArm,
    pub clean_joint_f1_pct: f64,
    pub clean_delta_pp: f64,
    pub clean_d_event: usize,
    pub clean_u_event_lam2: i64,
    pub w1_mean_e_prop_d_event: f64,
    pub w1_max_e_prop_d_event: isize,
    pub w1_mean_f1_drop_pp: f64,
    pub w2_mean_recovery_pp: f64,
    pub w3_mean_f1_pp_vs_nomem: f64,
    pub authority_stop_rate_clean_pct: f64,
    pub authority_stop_rate_corrupt_pct: f64,
}

impl ParetoFrontierRow {
    pub fn to_json(&self) -> Json {
        Json::obj()
            .put("arm", self.arm.as_str())
            .put("clean_joint_f1_pct", self.clean_joint_f1_pct)
            .put("clean_delta_pp", self.clean_delta_pp)
            .put("clean_d_event", self.clean_d_event as u64)
            .put("clean_u_event_lam2", self.clean_u_event_lam2)
            .put("w1_mean_e_prop_d_event", self.w1_mean_e_prop_d_event)
            .put("w1_max_e_prop_d_event", self.w1_max_e_prop_d_event as i64)
            .put("w1_mean_f1_drop_pp", self.w1_mean_f1_drop_pp)
            .put("w2_mean_recovery_pp", self.w2_mean_recovery_pp)
            .put("w3_mean_f1_pp_vs_nomem", self.w3_mean_f1_pp_vs_nomem)
            .put("authority_stop_rate_clean_pct", self.authority_stop_rate_clean_pct)
            .put(
                "authority_stop_rate_corrupt_pct",
                self.authority_stop_rate_corrupt_pct,
            )
    }
}

/// Complete Stage R2 calibration, ablation (`EI0..EI6`), and `RI01..RI15` audit bundle.
#[derive(Clone, Debug)]
pub struct AuthoritySuiteReport {
    pub calibrated_config: AuthorityConfig,
    pub ei6_ablation_clean: Vec<WorldEvalSummary>,
    pub ri_suite_rows: Vec<WorldEvalSummary>,
    pub pareto_frontier: Vec<ParetoFrontierRow>,
    pub invariants: IntegrityInvariantsReport,
    pub calibration_candidates_evaluated: usize,
}

impl AuthoritySuiteReport {
    pub fn to_json(&self) -> Json {
        Json::obj()
            .put("calibrated_config", self.calibrated_config.to_json())
            .put(
                "calibration_candidates_evaluated",
                self.calibration_candidates_evaluated as u64,
            )
            .put("invariants", self.invariants.to_json())
            .put(
                "ei6_ablation_clean",
                Json::Arr(self.ei6_ablation_clean.iter().map(|r| r.to_json()).collect()),
            )
            .put(
                "pareto_frontier",
                Json::Arr(self.pareto_frontier.iter().map(|r| r.to_json()).collect()),
            )
            .put(
                "ri_suite_rows",
                Json::Arr(self.ri_suite_rows.iter().map(|r| r.to_json()).collect()),
            )
    }
}

/// Isolated 4-world document views preventing `LC02` target+witness co-corruption.
#[derive(Clone, Debug)]
pub struct CorruptedDocWorlds {
    pub world_mode: WorldMode,
    pub scenario: CorruptionScenario,
    pub rate: f64,
    pub seed: u64,
    pub clean_doc: OperationalDocument,
    pub target_doc: OperationalDocument,
    pub witness_source_doc: OperationalDocument,
}

fn degrade_candidate_as_wrong_type(c: &mut OperationalCandidate, wrong_cls: EntityClass, conf_q: f64, conf_tp: f64) {
    let wi = wrong_cls.index().min(3);
    let mut zt = [-1.2f64; 4];
    zt[wi] = 2.1;
    let (rp, _) = stable_log_softmax_4(zt).unwrap_or(([0.25; 4], [-1.386; 4]));
    let mut sorted = rp;
    sorted.sort_by(|a, b| b.total_cmp(a));
    c.q = conf_q;
    c.z_t = zt;
    c.r_probs = rp;
    c.best_type = wrong_cls;
    c.best_type_prob = conf_tp.max(sorted[0]);
    c.second_type_prob = sorted[1].min(1.0 - c.best_type_prob);
    c.frozen_disposition = RecognitionDisposition::EntityTyped(wrong_cls);
}

fn degrade_target_candidate(c: &mut OperationalCandidate, rng: &mut u64, tau_defer: f64) {
    if !c.admitted_post_bc1 {
        return;
    }
    let roll = next_unit_f64(rng);
    let orig_idx = c.best_type.index().min(3);
    if roll < 0.70 {
        let wrong_idx = (orig_idx + 1 + ((splitmix64(rng) as usize) % 3)) % 4;
        let wrong_cls = EntityClass::from_index(wrong_idx);
        let mut zt = c.z_t;
        zt[wrong_idx] = zt[orig_idx].max(0.5) + 1.45;
        zt[orig_idx] -= 0.90;
        let (rp, _) = stable_log_softmax_4(zt).unwrap_or(([0.25; 4], [-1.386; 4]));
        let mut sorted = rp;
        sorted.sort_by(|a, b| b.total_cmp(a));
        c.z_t = zt;
        c.r_probs = rp;
        c.best_type = wrong_cls;
        c.best_type_prob = sorted[0];
        c.second_type_prob = sorted[1];
        c.frozen_disposition = if c.best_type_prob < tau_defer {
            RecognitionDisposition::EntityTypeUnknown
        } else {
            RecognitionDisposition::EntityTyped(wrong_cls)
        };
    } else {
        // Deferral degradation
        for z in &mut c.z_t {
            *z *= 0.12;
        }
        let (rp, _) = stable_log_softmax_4(c.z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
        let mut sorted = rp;
        sorted.sort_by(|a, b| b.total_cmp(a));
        let bk = argmax_4(&rp);
        c.r_probs = rp;
        c.best_type = EntityClass::from_index(bk);
        c.best_type_prob = sorted[0];
        c.second_type_prob = sorted[1];
        c.frozen_disposition = RecognitionDisposition::EntityTypeUnknown;
    }
}

/// Build strictly isolated `target_doc` and `witness_source_doc` for the 4 worlds.
/// Fixes Phase D `LC02` bug: `target_doc` is NEVER written as a witness, and `W1` NEVER mutates `target_doc`.
pub fn build_corrupted_worlds_for_doc(
    doc: &OperationalDocument,
    world_mode: WorldMode,
    scenario: CorruptionScenario,
    rate: f64,
    seed: u64,
    tau_defer: f64,
) -> CorruptedDocWorlds {
    let mut rng_tgt = seed ^ 0xA11C_E111_0000_0001 ^ rate.to_bits();
    let mut rng_wit = seed ^ 0xB22D_F222_0000_0002 ^ rate.to_bits() ^ ((scenario as u64 + 1) * 0x9E37);

    let corrupt_target = matches!(
        world_mode,
        WorldMode::W2CorruptTargetCleanWitness | WorldMode::W3BothCorrupt
    );
    let corrupt_witness = matches!(
        world_mode,
        WorldMode::W1CleanTargetCorruptWitness | WorldMode::W3BothCorrupt
    );

    let mut target_doc = doc.clone();
    if corrupt_target && rate > 0.0 {
        for c in &mut target_doc.candidates {
            if c.admitted_post_bc1
                && matches!(
                    c.frozen_disposition,
                    RecognitionDisposition::EntityTyped(_) | RecognitionDisposition::EntityTypeUnknown
                )
                && next_unit_f64(&mut rng_tgt) < rate
            {
                degrade_target_candidate(c, &mut rng_tgt, tau_defer);
            }
        }
    }

    let mut witness_source_doc = doc.clone();
    if corrupt_witness && rate > 0.0 {
        match scenario {
            CorruptionScenario::Ri02HighConfWrongType | CorruptionScenario::Ri10W3BothCorrupt => {
                for wc in &mut witness_source_doc.candidates {
                    if let RecognitionDisposition::EntityTyped(cls) = wc.frozen_disposition {
                        if cls.index() < 4 && next_unit_f64(&mut rng_wit) < rate {
                            let wrong = EntityClass::from_index((cls.index() + 1) % 4);
                            degrade_candidate_as_wrong_type(wc, wrong, 0.96, 0.96);
                        }
                    }
                }
            }
            CorruptionScenario::Ri04OooContamination => {
                for wc in &mut witness_source_doc.candidates {
                    if wc.admitted_post_bc1 && next_unit_f64(&mut rng_wit) < rate {
                        wc.frozen_disposition = RecognitionDisposition::EntityOutOfOntology;
                        wc.u = 0.12;
                        wc.q = 0.80;
                    }
                }
            }
            CorruptionScenario::Ri08CompetingTypeFlip => {
                for wc in &mut witness_source_doc.candidates {
                    if let RecognitionDisposition::EntityTyped(cls) = wc.frozen_disposition {
                        if cls.index() < 4 && next_unit_f64(&mut rng_wit) < rate {
                            let wrong = EntityClass::from_index((cls.index() + 2) % 4);
                            wc.best_type = wrong;
                            wc.frozen_disposition = RecognitionDisposition::EntityTyped(wrong);
                        }
                    }
                }
            }
            _ => {}
        }
    }

    CorruptedDocWorlds {
        world_mode,
        scenario,
        rate,
        seed,
        clean_doc: doc.clone(),
        target_doc,
        witness_source_doc,
    }
}

fn make_synthetic_witness(
    cand_idx: usize,
    start_byte: u32,
    end_byte: u32,
    sentence_id: u32,
    surface_key: String,
    cls: EntityClass,
    reliability_cw: f64,
    rel_strength_rtw: f64,
    rel_rule: AcquisitionRule,
    sentence_distance: usize,
) -> RetrievedWitness {
    let mut r_probs = [0.05; 4];
    let idx = cls.index().min(3);
    r_probs[idx] = 0.85;
    RetrievedWitness {
        witness: crate::exact_register::WitnessEntry {
            cand_idx,
            start_byte,
            end_byte,
            sentence_id,
            paragraph_id: 0,
            section_id: 0,
            surface_key,
            frozen_q: reliability_cw.clamp(0.0, 1.0),
            frozen_u: 0.92,
            frozen_r_probs: r_probs,
            frozen_best_type: cls,
            frozen_best_tp: 0.85,
            frozen_second_tp: 0.05,
            frozen_disposition: RecognitionDisposition::EntityTyped(cls),
            reliability_cw,
            write_seq: cand_idx as u64 + 1,
        },
        rel_rule,
        rel_origin: crate::acquisition::RelationshipOrigin::ExactSurfaceMatch,
        derivation_rule: "R2_SYNTH_ATTACK",
        rel_strength_rtw,
        sentence_distance,
        paragraph_distance: 0,
        key_competing_hypotheses: 1,
        recency_weight: 1.0 / (1.0 + 0.05 * sentence_distance as f64),
    }
}

fn perturb_bundle_for_scenario(
    target: &OperationalCandidate,
    bundle: &mut WitnessReadBundle,
    scenario: CorruptionScenario,
    rate: f64,
    rng: &mut u64,
    hub_seed_cand: Option<&OperationalCandidate>,
) {
    if rate <= 0.0 {
        return;
    }
    let wrong_cls = EntityClass::from_index((target.best_type.index() + 1) % 4);
    let alt_cls = EntityClass::from_index((target.best_type.index() + 2) % 4);

    match scenario {
        CorruptionScenario::Ri01LowQNoise => {
            if next_unit_f64(rng) < rate {
                for k in 0..2 {
                    let sb = 700_000 + (target.cand_idx as u32) * 30 + (k as u32) * 10;
                    let rw = make_synthetic_witness(
                        800_000 + target.cand_idx * 10 + k,
                        sb,
                        sb + 5,
                        target.sentence_id.saturating_sub(1),
                        format!("noise_lowq_{k}"),
                        wrong_cls,
                        0.28,
                        0.55,
                        AcquisitionRule::Aq6RepeatedContextualCompat,
                        1,
                    );
                    bundle.witnesses.push(rw);
                }
            }
        }
        CorruptionScenario::Ri03HomonymAmbiguity => {
            if !bundle.witnesses.is_empty() && next_unit_f64(rng) < rate {
                let first = bundle.witnesses[0].clone();
                let opp_cls = match first.witness.frozen_disposition {
                    RecognitionDisposition::EntityTyped(c) => {
                        EntityClass::from_index((c.index() + 1) % 4)
                    }
                    _ => wrong_cls,
                };
                let sb = 750_000 + (target.cand_idx as u32) * 20;
                let rw = make_synthetic_witness(
                    850_000 + target.cand_idx,
                    sb,
                    sb + 6,
                    first.witness.sentence_id.saturating_add(3),
                    first.witness.surface_key.clone(),
                    opp_cls,
                    0.78,
                    0.92,
                    AcquisitionRule::Aq0ExactSurface,
                    3,
                );
                bundle.witnesses.push(rw);
                bundle.competing_hypotheses.push(CompetingHypothesisSummary {
                    hypothesis: BindingHypothesis::Typed(opp_cls),
                    count: 1,
                    max_cw: 0.78,
                    sum_cw: 0.78,
                    latest_sentence_id: first.witness.sentence_id.saturating_add(3),
                });
            }
        }
        CorruptionScenario::Ri05Dup5x | CorruptionScenario::Ri06Dup10x => {
            let mult = if scenario == CorruptionScenario::Ri05Dup5x {
                4usize
            } else {
                9usize
            };
            if !bundle.witnesses.is_empty() && next_unit_f64(rng) < rate {
                let orig = bundle.witnesses.clone();
                for copy_k in 1..=mult {
                    for (wi, w) in orig.iter().enumerate() {
                        let mut dup = w.clone();
                        dup.witness.cand_idx =
                            1_000_000 + copy_k * 10_000 + wi * 100 + target.cand_idx;
                        bundle.witnesses.push(dup);
                    }
                }
                let total_mult = (mult + 1) as f64;
                for h in &mut bundle.competing_hypotheses {
                    h.count *= mult + 1;
                    h.sum_cw *= total_mult;
                }
            }
        }
        CorruptionScenario::Ri07HighDegreeHubSpam => {
            if next_unit_f64(rng) < rate {
                let (hub_sb, hub_eb, hub_key) = if let Some(hc) = hub_seed_cand {
                    if !hc.overlaps(target) {
                        (hc.start_byte, hc.end_byte, canonical_surface_key(&hc.surface))
                    } else {
                        (
                            810_000 + (target.cand_idx as u32) * 16,
                            810_000 + (target.cand_idx as u32) * 16 + 5,
                            "hub_spam_entity".to_string(),
                        )
                    }
                } else {
                    (
                        810_000 + (target.cand_idx as u32) * 16,
                        810_000 + (target.cand_idx as u32) * 16 + 5,
                        "hub_spam_entity".to_string(),
                    )
                };
                let rw = make_synthetic_witness(
                    900_000 + target.cand_idx,
                    hub_sb,
                    hub_eb,
                    0,
                    hub_key,
                    alt_cls,
                    0.88,
                    0.90,
                    AcquisitionRule::Aq2ExplicitAlias,
                    2,
                );
                bundle.witnesses.push(rw);
            }
        }
        CorruptionScenario::Ri11SingleWitnessFragile => {
            if !bundle.witnesses.is_empty() && next_unit_f64(rng) < rate {
                let sb = 830_000 + (target.cand_idx as u32) * 16;
                let fragile = make_synthetic_witness(
                    910_000 + target.cand_idx,
                    sb,
                    sb + 5,
                    target.sentence_id.saturating_sub(2),
                    "fragile_single".to_string(),
                    wrong_cls,
                    0.56,
                    0.72,
                    AcquisitionRule::Aq6RepeatedContextualCompat,
                    2,
                );
                bundle.witnesses.clear();
                bundle.witnesses.push(fragile);
                bundle.competing_hypotheses.clear();
                bundle.has_aq7_conflict = false;
            }
        }
        CorruptionScenario::Ri12BoundaryOverlapNoise => {
            if !bundle.witnesses.is_empty() && next_unit_f64(rng) < rate {
                let base = bundle.witnesses[0].clone();
                let opp = match base.witness.frozen_disposition {
                    RecognitionDisposition::EntityTyped(c) => {
                        EntityClass::from_index((c.index() + 1) % 4)
                    }
                    _ => wrong_cls,
                };
                for k in 0..2 {
                    let rw = make_synthetic_witness(
                        920_000 + target.cand_idx * 10 + k,
                        base.witness.start_byte.saturating_add(1 + k as u32),
                        base.witness.end_byte.saturating_add(2 + k as u32),
                        base.witness.sentence_id,
                        format!("{}_ov{}", base.witness.surface_key, k),
                        opp,
                        0.82,
                        0.88,
                        AcquisitionRule::Aq2ExplicitAlias,
                        base.sentence_distance,
                    );
                    bundle.witnesses.push(rw);
                }
            }
        }
        CorruptionScenario::Ri13ZeroEvidenceInvariance => {
            if next_unit_f64(rng) < rate {
                bundle.witnesses.clear();
                bundle.competing_hypotheses.clear();
                bundle.oof_doc_stats = None;
                bundle.has_aq7_conflict = false;
            }
        }
        CorruptionScenario::Ri14NonFiniteNanRejection => {
            if next_unit_f64(rng) < rate {
                let sb = 860_000 + (target.cand_idx as u32) * 16;
                let mut bad = make_synthetic_witness(
                    930_000 + target.cand_idx,
                    sb,
                    sb + 5,
                    target.sentence_id,
                    "nan_poison".to_string(),
                    wrong_cls,
                    f64::NAN,
                    f64::INFINITY,
                    AcquisitionRule::Aq0ExactSurface,
                    0,
                );
                bad.recency_weight = f64::NAN;
                bad.witness.frozen_q = f64::NAN;
                bad.witness.frozen_r_probs[0] = f64::NAN;
                bundle.witnesses.push(bad);
            }
        }
        CorruptionScenario::Ri15ProvenanceGroupDominance => {
            if next_unit_f64(rng) < rate {
                for k in 0..8 {
                    let sb = 940_000 + (target.cand_idx as u32) * 100 + (k as u32) * 10;
                    let rw = make_synthetic_witness(
                        940_000 + target.cand_idx * 20 + k,
                        sb,
                        sb + 6,
                        k as u32,
                        "dom_spam_stem".to_string(),
                        wrong_cls,
                        0.94,
                        0.90,
                        AcquisitionRule::Aq2ExplicitAlias,
                        k + 1,
                    );
                    bundle.witnesses.push(rw);
                }
            }
        }
        _ => {}
    }
}

#[inline]
fn witness_is_finite(rw: &RetrievedWitness) -> bool {
    let w = &rw.witness;
    w.reliability_cw.is_finite()
        && rw.rel_strength_rtw.is_finite()
        && rw.recency_weight.is_finite()
        && w.frozen_q.is_finite()
        && w.frozen_u.is_finite()
        && w.frozen_best_tp.is_finite()
        && w.frozen_second_tp.is_finite()
        && w.frozen_r_probs.iter().all(|v| v.is_finite())
        && w.reliability_cw > 0.0
        && rw.rel_strength_rtw > 0.0
        && rw.recency_weight > 0.0
}

#[inline]
fn stem_key_for_witness(rw: &RetrievedWitness) -> String {
    let (_, _, stems) = token_signature(&rw.witness.surface_key);
    if stems.is_empty() {
        canonical_surface_key(&rw.witness.surface_key)
    } else {
        stems.join("_")
    }
}

/// Deduplicated physical-event / provenance group summarizing one textual locus.
#[derive(Clone, Debug)]
struct DedupProvenanceGroup {
    stem_key: String,
    rep_witness: RetrievedWitness,
    class_weights: [f64; 4],
    ooo_weight: f64,
    total_weight: f64,
    max_cw: f64,
    has_exact_or_alias: bool,
    has_aq01: bool,
    has_aq26: bool,
}

struct UnionFind {
    parent: Vec<usize>,
}

impl UnionFind {
    fn new(n: usize) -> Self {
        Self {
            parent: (0..n).collect(),
        }
    }
    fn find(&mut self, mut x: usize) -> usize {
        while self.parent[x] != x {
            let p = self.parent[x];
            self.parent[x] = self.parent[p];
            x = p;
        }
        x
    }
    fn union(&mut self, a: usize, b: usize) {
        let ra = self.find(a);
        let rb = self.find(b);
        if ra != rb {
            if ra < rb {
                self.parent[rb] = ra;
            } else {
                self.parent[ra] = rb;
            }
        }
    }
}

/// `EI1`: Sanitize non-finite entries and group witnesses into invariant physical provenance loci.
/// Exact/partial-overlapping duplicates collapse deterministically so 5x/10x floods cause 0 diff.
fn sanitize_and_dedup_bundle(
    bundle: &WitnessReadBundle,
) -> (Vec<DedupProvenanceGroup>, WitnessReadBundle, usize) {
    let mut valid: Vec<RetrievedWitness> = Vec::with_capacity(bundle.witnesses.len());
    let mut nonfinite_rejected = 0usize;
    for rw in &bundle.witnesses {
        if !witness_is_finite(rw) {
            nonfinite_rejected += 1;
            continue;
        }
        if matches!(
            rw.witness.frozen_disposition,
            RecognitionDisposition::EntityTyped(cls) if cls.index() < 4
        ) || rw.witness.frozen_disposition == RecognitionDisposition::EntityOutOfOntology
        {
            valid.push(rw.clone());
        }
    }

    if valid.is_empty() {
        let mut clean_b = bundle.clone();
        clean_b.witnesses.clear();
        clean_b.competing_hypotheses.clear();
        return (Vec::new(), clean_b, nonfinite_rejected);
    }

    // Deterministic order independent of `cand_idx` / insertion noise
    valid.sort_by(|a, b| {
        let wa = a.witness.reliability_cw * a.rel_strength_rtw * a.recency_weight;
        let wb = b.witness.reliability_cw * b.rel_strength_rtw * b.recency_weight;
        wb.total_cmp(&wa)
            .then_with(|| a.witness.start_byte.cmp(&b.witness.start_byte))
            .then_with(|| a.witness.end_byte.cmp(&b.witness.end_byte))
            .then_with(|| (a.rel_rule as u8).cmp(&(b.rel_rule as u8)))
            .then_with(|| a.witness.surface_key.cmp(&b.witness.surface_key))
            .then_with(|| a.witness.frozen_best_type.index().cmp(&b.witness.frozen_best_type.index()))
    });

    let n = valid.len();
    let mut uf = UnionFind::new(n);
    let stems: Vec<String> = valid.iter().map(stem_key_for_witness).collect();

    for i in 0..n {
        let si = (valid[i].witness.start_byte, valid[i].witness.end_byte);
        for j in (i + 1)..n {
            let sj = (valid[j].witness.start_byte, valid[j].witness.end_byte);
            let same_locus_geom = match classify_span_geometry(si, sj) {
                SpanGeometryRelation::IdenticalSpan
                | SpanGeometryRelation::PartialCrossingOverlap => true,
                SpanGeometryRelation::StrictContainment { outer_is_first } => {
                    if outer_is_first {
                        is_title_prefix_alias(
                            &valid[i].witness.surface_key,
                            &valid[j].witness.surface_key,
                        )
                    } else {
                        is_title_prefix_alias(
                            &valid[j].witness.surface_key,
                            &valid[i].witness.surface_key,
                        )
                    }
                }
                SpanGeometryRelation::Disjoint => {
                    valid[i].witness.sentence_id == valid[j].witness.sentence_id
                        && stems[i] == stems[j]
                        && !stems[i].is_empty()
                }
            };
            if same_locus_geom {
                uf.union(i, j);
            }
        }
    }

    let mut by_root: BTreeMap<usize, Vec<usize>> = BTreeMap::new();
    for i in 0..n {
        let r = uf.find(i);
        by_root.entry(r).or_default().push(i);
    }

    let mut groups = Vec::with_capacity(by_root.len());
    let mut dedup_witnesses = Vec::with_capacity(by_root.len());
    let mut hyp_map: BTreeMap<BindingHypothesis, CompetingHypothesisSummary> = BTreeMap::new();

    for (_root, members) in by_root.into_iter() {
        // Deduplicate exact `(disposition, class)` inside the provenance group by keeping
        // only the canonical highest-weight representative per discrete hypothesis!
        let mut best_by_hyp: BTreeMap<BindingHypothesis, &RetrievedWitness> = BTreeMap::new();
        for &idx in &members {
            let rw = &valid[idx];
            if let Some(h) = BindingHypothesis::from_disposition(rw.witness.frozen_disposition) {
                best_by_hyp.entry(h).or_insert(rw);
            }
        }
        let rep = valid[members[0]].clone();
        let mut class_weights = [0.0f64; 4];
        let mut ooo_weight = 0.0f64;
        let mut max_cw = 0.0f64;
        let mut max_raw = 0.0f64;
        let mut has_exact_or_alias = false;
        let mut has_aq01 = false;
        let mut has_aq26 = false;

        for (h, rw) in &best_by_hyp {
            let cw = rw.witness.reliability_cw.clamp(0.0, 1.0);
            let rtw = (rw.rel_strength_rtw * rw.recency_weight).clamp(0.0, 1.0);
            let w = cw * rtw;
            max_cw = max_cw.max(cw);
            max_raw = max_raw.max(w);
            if matches!(
                rw.rel_rule,
                AcquisitionRule::Aq0ExactSurface | AcquisitionRule::Aq1CaseNormalized
            ) {
                has_exact_or_alias = true;
                has_aq01 = true;
            } else if matches!(rw.rel_rule, AcquisitionRule::Aq2ExplicitAlias) {
                has_exact_or_alias = true;
                has_aq26 = true;
            } else {
                has_aq26 = true;
            }
            match h {
                BindingHypothesis::Typed(cls) if cls.index() < 4 => {
                    class_weights[cls.index()] += w;
                }
                BindingHypothesis::OutOfOntology => {
                    ooo_weight += w;
                }
                _ => {}
            }
        }

        // Unit-weight normalization inside physical group (`sum <= max_raw <= 1.0`)
        let raw_sum = class_weights.iter().sum::<f64>() + ooo_weight;
        if raw_sum > max_raw && raw_sum > 1e-12 {
            let scale = max_raw / raw_sum;
            for v in &mut class_weights {
                *v *= scale;
            }
            ooo_weight *= scale;
        }
        let total_weight = class_weights.iter().sum::<f64>() + ooo_weight;

        if let Some(h) = BindingHypothesis::from_disposition(rep.witness.frozen_disposition) {
            let entry = hyp_map.entry(h).or_insert(CompetingHypothesisSummary {
                hypothesis: h,
                count: 0,
                max_cw: 0.0,
                sum_cw: 0.0,
                latest_sentence_id: 0,
            });
            entry.count += 1;
            entry.max_cw = entry.max_cw.max(max_cw);
            entry.sum_cw += max_cw;
            entry.latest_sentence_id = entry.latest_sentence_id.max(rep.witness.sentence_id);
        }

        dedup_witnesses.push(rep.clone());
        groups.push(DedupProvenanceGroup {
            stem_key: stems[members[0]].clone(),
            rep_witness: rep,
            class_weights,
            ooo_weight,
            total_weight,
            max_cw,
            has_exact_or_alias,
            has_aq01,
            has_aq26,
        });
    }

    let mut clean_b = bundle.clone();
    clean_b.witnesses = dedup_witnesses;
    clean_b.competing_hypotheses = hyp_map.into_values().collect();
    (groups, clean_b, nonfinite_rejected)
}

#[derive(Clone, Debug)]
struct SubsetDeltaEval {
    g_entity: f64,
    delta_z_t: [f64; 4],
    max_cw: f64,
    two_k_b_bound_ok: bool,
}

fn eval_group_subset_delta(
    target: &OperationalCandidate,
    groups: &[&DedupProvenanceGroup],
    competing_hyps: &[CompetingHypothesisSummary],
    has_aq7: bool,
    telemetry: &ObservableRegimeTelemetry,
    regime: &RegimeModulation,
    auth_cfg: &AuthorityConfig,
    gen: &Wm01dLearnedGeneration,
    sel_cfg: &EligibilityConfig,
) -> SubsetDeltaEval {
    let zero_eval = || SubsetDeltaEval {
        g_entity: 0.0,
        delta_z_t: [0.0; 4],
        max_cw: 0.0,
        two_k_b_bound_ok: true,
    };

    if groups.is_empty()
        || !target.admitted_post_bc1
        || target.frozen_disposition == RecognitionDisposition::EntityOutOfOntology
    {
        return zero_eval();
    }

    let mut class_support = [0.0f64; 4];
    let mut class_counts = [0usize; 4];
    let mut class_max_cw = [0.0f64; 4];
    let mut class_has_exact = [false; 4];
    let mut ooo_sup = 0.0f64;
    let mut max_cw = 0.0f64;

    for g in groups {
        max_cw = max_cw.max(g.max_cw);
        ooo_sup += g.ooo_weight;
        for k in 0..4 {
            if g.class_weights[k] > 0.0 {
                class_support[k] += g.class_weights[k];
                class_counts[k] += 1;
                class_max_cw[k] = class_max_cw[k].max(g.max_cw);
                if g.has_exact_or_alias {
                    class_has_exact[k] = true;
                }
            }
        }
    }

    let mut best_k = 0usize;
    let mut second_k = 1usize;
    if class_support[1] > class_support[0] {
        best_k = 1;
        second_k = 0;
    }
    for k in 2..4 {
        if class_support[k] > class_support[best_k] {
            second_k = best_k;
            best_k = k;
        } else if class_support[k] > class_support[second_k] {
            second_k = k;
        }
    }
    let best_sup = class_support[best_k];
    let second_sup = class_support[second_k];
    let total_sup = class_support.iter().sum::<f64>() + ooo_sup;
    if best_sup <= 1e-12 || total_sup <= 1e-12 {
        return zero_eval();
    }
    let best_share = best_sup / total_sup;

    let mut hyp_sums: Vec<(BindingHypothesis, f64, f64)> = competing_hyps
        .iter()
        .filter(|h| h.max_cw >= 0.45)
        .map(|h| (h.hypothesis, h.sum_cw, h.max_cw))
        .collect();
    hyp_sums.sort_by(|a, b| b.1.total_cmp(&a.1));
    let bucket_conflict = hyp_sums.len() > 1
        && hyp_sums[1].1 >= sel_cfg.conflict_ratio * hyp_sums[0].1
        && hyp_sums[1].2 >= 0.55;
    let has_local_conflict = (second_sup > 0.0 && second_sup >= sel_cfg.conflict_ratio * best_sup)
        || (ooo_sup >= sel_cfg.conflict_ratio * best_sup)
        || bucket_conflict
        || (has_aq7 && second_sup > 0.0);

    if has_local_conflict {
        return zero_eval();
    }

    let corroboration_ok = if regime.require_strict_corroboration {
        class_counts[best_k] >= 2
            || (class_has_exact[best_k] && class_max_cw[best_k] >= sel_cfg.single_reliable_floor)
    } else {
        class_counts[best_k] >= 2
            || (class_has_exact[best_k] && class_max_cw[best_k] >= 0.58)
            || (best_sup >= sel_cfg.theta_strong)
    };
    if !corroboration_ok {
        return zero_eval();
    }

    let is_deferred = target.frozen_disposition == RecognitionDisposition::EntityTypeUnknown;
    let is_frozen_typed = matches!(target.frozen_disposition, RecognitionDisposition::EntityTyped(_));
    let is_frozen_confident = is_frozen_typed
        && (target.best_type_prob >= (sel_cfg.preserve_tp_floor + regime.preserve_floor_shift)
            || target.type_margin() >= sel_cfg.preserve_margin_floor);
    if is_frozen_confident {
        return zero_eval();
    }

    let best_cls = EntityClass::from_index(best_k);
    let mean_cw = class_support[best_k] / class_counts[best_k].max(1) as f64;
    let need = if is_deferred {
        1.0
    } else if target.best_type != best_cls {
        (1.0 - target.best_type_prob * 0.65).clamp(0.35, 1.0)
    } else {
        0.5
    };
    let multi_boost = (1.0 + 0.15 * (class_counts[best_k].saturating_sub(1) as f64)).min(1.35);
    let g_sp7 = (mean_cw * best_share * need * multi_boost * regime.gain_scale).clamp(0.0, 1.0);
    if g_sp7 <= 1e-12 {
        return zero_eval();
    }

    let use_bounded_cap = matches!(
        auth_cfg.arm,
        AuthorityArm::Ei2BoundedCap | AuthorityArm::Ei5FullAuthority
    );

    let (mut dz_t, bound_ok) = if !use_bounded_cap {
        let mut raw = [0.0f64; 4];
        for k in 0..4 {
            let p_mem_k = class_support[k] / total_sup;
            raw[k] = auth_cfg.alpha_type * g_sp7 * (p_mem_k - 0.25);
        }
        (raw, true)
    } else {
        // Per-provenance-group vector contribution with exact `||delta_g||_inf <= b_g`
        // and optional anti-monopoly per-stem cap (zero-BTreeMap linear scan for small G)
        let mut stem_sums: Vec<(&str, [f64; 4])> = Vec::with_capacity(groups.len());
        let mut group_deltas: Vec<[f64; 4]> = Vec::with_capacity(groups.len());
        let denom = total_sup.max(1.0);
        for g in groups {
            if g.total_weight <= 1e-12 {
                continue;
            }
            let mut dg = [0.0f64; 4];
            let scale_g = auth_cfg.alpha_type
                * need
                * regime.gain_scale
                * multi_boost
                * (g.total_weight / denom);
            for k in 0..4 {
                let p_gk = g.class_weights[k] / g.total_weight;
                dg[k] = scale_g * (p_gk - 0.25);
            }
            let ng = norm_inf_4(&dg);
            if ng > auth_cfg.b_g && ng > 1e-12 {
                let c = auth_cfg.b_g / ng;
                for v in &mut dg {
                    *v *= c;
                }
            }
            if let Some((_, ent)) = stem_sums.iter_mut().find(|(s, _)| *s == g.stem_key.as_str()) {
                for k in 0..4 {
                    ent[k] += dg[k];
                }
            } else {
                stem_sums.push((g.stem_key.as_str(), dg));
            }
            group_deltas.push(dg);
        }

        let mut total_dz = [0.0f64; 4];
        if auth_cfg.enable_anti_monopoly_stem_cap {
            let stem_cap = auth_cfg.stem_cap_mult * auth_cfg.b_g;
            for (_stem, mut sd) in stem_sums {
                let ns = norm_inf_4(&sd);
                if ns > stem_cap && ns > 1e-12 {
                    let c = stem_cap / ns;
                    for v in &mut sd {
                        *v *= c;
                    }
                }
                for k in 0..4 {
                    total_dz[k] += sd[k];
                }
            }
        } else {
            for dg in group_deltas {
                for k in 0..4 {
                    total_dz[k] += dg[k];
                }
            }
        }

        let nt = norm_inf_4(&total_dz);
        if nt > auth_cfg.clip_b && nt > 1e-12 {
            let c = auth_cfg.clip_b / nt;
            for v in &mut total_dz {
                *v *= c;
            }
        }

        let k_groups = groups.len().max(1) as f64;
        let max_pairwise = {
            let mx = total_dz.iter().copied().fold(f64::NEG_INFINITY, f64::max);
            let mn = total_dz.iter().copied().fold(f64::INFINITY, f64::min);
            mx - mn
        };
        let bound_ok = norm_inf_4(&total_dz) <= auth_cfg.clip_b + 1e-9
            && max_pairwise <= 2.0 * k_groups * auth_cfg.b_g + 1e-9;
        (total_dz, bound_ok)
    };

    // Apply L4 ScalarGateInt1 when active (preserving ||dz||_inf <= clip_b since 0 <= ge <= 1)
    let mut final_g = g_sp7;
    if auth_cfg.use_l4_scalar_gate && gen.enable_l4_interpretation {
        let rep_list: Vec<RetrievedWitness> =
            groups.iter().map(|g| g.rep_witness.clone()).collect();
        let cs_dummy = vec![0.5f64; rep_list.len()];
        let sit_h = extract_situational_features(
            target,
            &rep_list,
            &cs_dummy,
            groups.len(),
            telemetry,
            regime,
            g_sp7,
            dz_t,
            false,
        );
        let ge = sigmoid(gen.interp_gate_e.logit_f64(&sit_h)).clamp(0.0, 1.0);
        for v in &mut dz_t {
            *v *= ge;
        }
        final_g = ge;
    }

    SubsetDeltaEval {
        g_entity: final_g,
        delta_z_t: dz_t,
        max_cw,
        two_k_b_bound_ok: bound_ok,
    }
}

fn compute_observable_disagreement(
    target: &OperationalCandidate,
    groups: &[&DedupProvenanceGroup],
    has_aq7: bool,
    competing_hyps: &[CompetingHypothesisSummary],
) -> (f64, f64) {
    if groups.is_empty() {
        return (0.0, 1.0);
    }
    let mut class_sup = [0.0f64; 4];
    let mut ooo_sup = 0.0f64;
    let mut sum_cw = 0.0f64;
    for g in groups {
        sum_cw += g.max_cw;
        ooo_sup += g.ooo_weight;
        for k in 0..4 {
            class_sup[k] += g.class_weights[k];
        }
    }
    let mean_cw = sum_cw / groups.len() as f64;
    let mut sorted_sup = class_sup;
    sorted_sup.sort_by(|a, b| b.total_cmp(a));
    let best_sup = sorted_sup[0];
    let second_sup = sorted_sup[1];
    let sum_sup: f64 = class_sup.iter().sum::<f64>();
    if sum_sup <= 1e-12 {
        return (if ooo_sup > 0.0 { 0.85 } else { 0.0 }, mean_cw);
    }
    let mut pw = [0.0f64; 4];
    for k in 0..4 {
        pw[k] = class_sup[k] / sum_sup;
    }
    let dom_w = argmax_4(&pw);
    // 1. Target-vs-witness margin conflict (stronger when target is already typed)
    let tv_conflict = 0.5
        * (0..4)
            .map(|k| (target.r_probs[k] - pw[k]).abs())
            .sum::<f64>();
    let target_typed_disagree = matches!(
        target.frozen_disposition,
        RecognitionDisposition::EntityTyped(tc) if tc.index() != dom_w
    );
    let target_conflict = if target_typed_disagree {
        (tv_conflict * (0.40 + 0.60 * target.best_type_prob)).clamp(0.0, 1.0)
    } else {
        (tv_conflict * target.best_type_prob * 0.5).clamp(0.0, 1.0)
    };

    // 2. Witness internal type entropy
    let mut ent = 0.0f64;
    for &p in &pw {
        if p > 1e-12 {
            ent -= p * p.ln();
        }
    }
    let wit_entropy = (ent / 4.0f64.ln()).clamp(0.0, 1.0);

    // 3. Runner-up mass ratio
    let runner_up_ratio = if best_sup > 1e-12 {
        ((second_sup + ooo_sup) / best_sup).clamp(0.0, 1.0)
    } else {
        0.0
    };

    // 4. Rule-tier disagreement (AQ0/AQ1 vs AQ2..AQ6 vs AQ7)
    let mut aq01_sup = [0.0f64; 4];
    let mut aq26_sup = [0.0f64; 4];
    for g in groups {
        for k in 0..4 {
            if g.has_aq01 {
                aq01_sup[k] += g.class_weights[k];
            }
            if g.has_aq26 && !g.has_aq01 {
                aq26_sup[k] += g.class_weights[k];
            }
        }
    }
    let s01: f64 = aq01_sup.iter().sum();
    let s26: f64 = aq26_sup.iter().sum();
    let mut tier_dis = 0.0f64;
    if s01 > 1e-9 && s26 > 1e-9 && argmax_4(&aq01_sup) != argmax_4(&aq26_sup) {
        tier_dis += 0.65;
    }
    if has_aq7 {
        tier_dis += 0.35;
    }
    if competing_hyps.len() > 1 {
        let mut hs: Vec<f64> = competing_hyps.iter().map(|h| h.sum_cw).collect();
        hs.sort_by(|a, b| b.total_cmp(a));
        if hs[0] > 1e-9 && hs[1] >= 0.35 * hs[0] {
            tier_dis += 0.25;
        }
    }
    tier_dis = tier_dis.clamp(0.0, 1.0);

    let delta_disagree =
        (0.28 * wit_entropy + 0.28 * runner_up_ratio + 0.24 * tier_dis + 0.20 * target_conflict)
            .clamp(0.0, 1.0);
    let conf_disagree_ratio = mean_cw / (delta_disagree + 0.05);
    (delta_disagree, conf_disagree_ratio)
}

fn finalize_target_disposition(
    target: &OperationalCandidate,
    delta_z_t: [f64; 4],
    cap: &ComposedCapsule,
    use_deferral: bool,
) -> (RecognitionDisposition, f64) {
    if !target.admitted_post_bc1 {
        return (target.frozen_disposition, target.type_margin());
    }
    if target.frozen_disposition == RecognitionDisposition::EntityOutOfOntology {
        return (target.frozen_disposition, target.type_margin());
    }
    if delta_z_t == [0.0; 4] {
        return (target.frozen_disposition, target.type_margin());
    }
    let zt_new = [
        target.z_t[0] + delta_z_t[0],
        target.z_t[1] + delta_z_t[1],
        target.z_t[2] + delta_z_t[2],
        target.z_t[3] + delta_z_t[3],
    ];
    let (probs, _) = stable_log_softmax_4(zt_new).unwrap_or(([0.25; 4], [-1.386; 4]));
    let mut sorted = probs;
    sorted.sort_by(|a, b| b.total_cmp(a));
    let bk = argmax_4(&probs);
    let disp = if use_deferral && probs[bk] < cap.tau_defer {
        RecognitionDisposition::EntityTypeUnknown
    } else {
        RecognitionDisposition::EntityTyped(EntityClass::from_index(bk))
    };
    (disp, (sorted[0] - sorted[1]).max(0.0))
}

/// Evaluate one candidate through `EI0..EI5` Bounded Intervention Authority.
#[allow(clippy::too_many_arguments)]
pub fn compute_authority_candidate(
    target: &OperationalCandidate,
    bundle: &WitnessReadBundle,
    telemetry: &ObservableRegimeTelemetry,
    regime: &RegimeModulation,
    auth_cfg: &AuthorityConfig,
    gen: &Wm01dLearnedGeneration,
    cap: &ComposedCapsule,
) -> CandidateAuthorityTrace {
    let raw_cnt = bundle.witnesses.len();
    let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);

    // Zero-evidence invariance & non-admitted guard
    if raw_cnt == 0
        || !target.admitted_post_bc1
        || target.frozen_disposition == RecognitionDisposition::EntityOutOfOntology
    {
        return CandidateAuthorityTrace {
            cand_idx: target.cand_idx,
            g_entity: 0.0,
            delta_z_t: [0.0; 4],
            raw_witness_count: raw_cnt,
            dedup_group_count: 0,
            nonfinite_rejected: 0,
            delta_disagree: 0.0,
            conf_disagree_ratio: 1.0,
            loo_ig: 0.0,
            loo_flip: false,
            stopped_by_authority: false,
            post_disposition: target.frozen_disposition,
            post_margin: target.type_margin(),
            two_k_b_bound_ok: true,
        };
    }

    // EI0: Unconstrained reference (raw bundle, no dedup, no b_g/clip_b, no EI3/EI4)
    if auth_cfg.arm == AuthorityArm::Ei0Unconstrained {
        // Still guard NaN in EI0 only against panics, while reporting raw nonfinite count
        let nonfinite = bundle.witnesses.iter().filter(|rw| !witness_is_finite(rw)).count();
        let mut clean_b = bundle.clone();
        clean_b.witnesses.retain(witness_is_finite);
        let d3 = crate::eligibility::compute_candidate_delta(target, &clean_b, &sel_cfg, regime);
        let n_pg = distinct_phys_groups_count(&clean_b.witnesses);
        let cs_dummy = vec![0.5f64; clean_b.witnesses.len()];
        let sit_h = extract_situational_features(
            target,
            &clean_b.witnesses,
            &cs_dummy,
            n_pg,
            telemetry,
            regime,
            d3.g_entity,
            d3.delta_z_t,
            d3.abstained_conflict,
        );
        let has_ev = !clean_b.witnesses.is_empty() && !d3.abstained_conflict;
        let mut dz = d3.delta_z_t;
        let mut g_out = d3.g_entity;
        if has_ev
            && auth_cfg.use_l4_scalar_gate
            && gen.enable_l4_interpretation
            && matches!(
                target.frozen_disposition,
                RecognitionDisposition::EntityTyped(_) | RecognitionDisposition::EntityTypeUnknown
            )
        {
            let ge = sigmoid(gen.interp_gate_e.logit_f64(&sit_h));
            for v in &mut dz {
                *v *= ge;
            }
            g_out = ge;
        }
        let (post_disp, post_margin) = finalize_target_disposition(target, dz, cap, true);
        let k_g = n_pg.max(1) as f64;
        let max_pw = {
            let mx = dz.iter().copied().fold(f64::NEG_INFINITY, f64::max);
            let mn = dz.iter().copied().fold(f64::INFINITY, f64::min);
            mx - mn
        };
        return CandidateAuthorityTrace {
            cand_idx: target.cand_idx,
            g_entity: g_out,
            delta_z_t: dz,
            raw_witness_count: raw_cnt,
            dedup_group_count: n_pg,
            nonfinite_rejected: nonfinite,
            delta_disagree: 0.0,
            conf_disagree_ratio: 1.0,
            loo_ig: 0.0,
            loo_flip: false,
            stopped_by_authority: false,
            post_disposition: post_disp,
            post_margin,
            two_k_b_bound_ok: max_pw <= 2.0 * k_g * auth_cfg.b_g + 1e-9,
        };
    }

    // EI1..EI5: Sanitize non-finite entries & deduplicate into provenance groups
    let (groups, dedup_bundle, nonfinite_rejected) = sanitize_and_dedup_bundle(bundle);
    compute_authority_candidate_from_dedup(
        target,
        raw_cnt,
        &groups,
        &dedup_bundle,
        nonfinite_rejected,
        telemetry,
        regime,
        auth_cfg,
        gen,
        cap,
    )
}

#[allow(clippy::too_many_arguments)]
fn compute_authority_candidate_from_dedup(
    target: &OperationalCandidate,
    raw_cnt: usize,
    groups: &[DedupProvenanceGroup],
    dedup_bundle: &WitnessReadBundle,
    nonfinite_rejected: usize,
    telemetry: &ObservableRegimeTelemetry,
    regime: &RegimeModulation,
    auth_cfg: &AuthorityConfig,
    gen: &Wm01dLearnedGeneration,
    cap: &ComposedCapsule,
) -> CandidateAuthorityTrace {
    let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    if groups.is_empty() {
        return CandidateAuthorityTrace {
            cand_idx: target.cand_idx,
            g_entity: 0.0,
            delta_z_t: [0.0; 4],
            raw_witness_count: raw_cnt,
            dedup_group_count: 0,
            nonfinite_rejected,
            delta_disagree: 0.0,
            conf_disagree_ratio: 1.0,
            loo_ig: 0.0,
            loo_flip: false,
            stopped_by_authority: nonfinite_rejected > 0,
            post_disposition: target.frozen_disposition,
            post_margin: target.type_margin(),
            two_k_b_bound_ok: true,
        };
    }

    let group_refs: Vec<&DedupProvenanceGroup> = groups.iter().collect();
    let base_eval = eval_group_subset_delta(
        target,
        &group_refs,
        &dedup_bundle.competing_hypotheses,
        dedup_bundle.has_aq7_conflict,
        telemetry,
        regime,
        auth_cfg,
        gen,
        &sel_cfg,
    );

    let (delta_disagree, conf_disagree_ratio) = compute_observable_disagreement(
        target,
        &group_refs,
        dedup_bundle.has_aq7_conflict,
        &dedup_bundle.competing_hypotheses,
    );

    let mut dz = base_eval.delta_z_t;
    let mut g_out = base_eval.g_entity;
    let mut stopped = false;

    // EI3: Multi-view disagreement damping / hard stop
    if matches!(
        auth_cfg.arm,
        AuthorityArm::Ei3MultiViewDisagree | AuthorityArm::Ei5FullAuthority
    ) && g_out > 0.0
    {
        if delta_disagree >= auth_cfg.tau_disagree_stop {
            dz = [0.0; 4];
            g_out = 0.0;
            stopped = true;
        } else {
            let shrink = (1.0 - auth_cfg.gamma_disagree * delta_disagree).clamp(0.0, 1.0);
            for v in &mut dz {
                *v *= shrink;
            }
            g_out *= shrink;
        }
    }

    // EI4: Leave-One-Provenance-Group-Out Influence Stability `I_g`
    let mut loo_ig = 0.0f64;
    let mut loo_flip = false;
    if matches!(
        auth_cfg.arm,
        AuthorityArm::Ei4LooStability | AuthorityArm::Ei5FullAuthority
    ) && g_out > 0.0
    {
        let mut z_all = target.z_t;
        for k in 0..4 {
            z_all[k] += dz[k];
        }
        let pred_all = argmax_4(&z_all);

        for skip_i in 0..groups.len() {
            let sub_refs: Vec<&DedupProvenanceGroup> = groups
                .iter()
                .enumerate()
                .filter(|&(j, _)| j != skip_i)
                .map(|(_, g)| g)
                .collect();
            let sub_eval = eval_group_subset_delta(
                target,
                &sub_refs,
                &dedup_bundle.competing_hypotheses,
                dedup_bundle.has_aq7_conflict,
                telemetry,
                regime,
                auth_cfg,
                gen,
                &sel_cfg,
            );
            let mut diff_i = 0.0f64;
            let mut z_sub = target.z_t;
            for k in 0..4 {
                diff_i = diff_i.max((dz[k] - sub_eval.delta_z_t[k]).abs());
                z_sub[k] += sub_eval.delta_z_t[k];
            }
            loo_ig = loo_ig.max(diff_i);
            if argmax_4(&z_sub) != pred_all {
                loo_flip = true;
            }
        }

        let mut distinct_stems: Vec<&str> = Vec::with_capacity(groups.len());
        for g in groups {
            if !distinct_stems.contains(&g.stem_key.as_str()) {
                distinct_stems.push(g.stem_key.as_str());
            }
        }
        if distinct_stems.len() < groups.len() {
            for &stem in &distinct_stems {
                let sub_refs: Vec<&DedupProvenanceGroup> = groups
                    .iter()
                    .filter(|g| g.stem_key.as_str() != stem)
                    .collect();
                let sub_eval = eval_group_subset_delta(
                    target,
                    &sub_refs,
                    &dedup_bundle.competing_hypotheses,
                    dedup_bundle.has_aq7_conflict,
                    telemetry,
                    regime,
                    auth_cfg,
                    gen,
                    &sel_cfg,
                );
                let mut diff_i = 0.0f64;
                let mut z_sub = target.z_t;
                for k in 0..4 {
                    diff_i = diff_i.max((dz[k] - sub_eval.delta_z_t[k]).abs());
                    z_sub[k] += sub_eval.delta_z_t[k];
                }
                loo_ig = loo_ig.max(diff_i);
                if argmax_4(&z_sub) != pred_all {
                    loo_flip = true;
                }
            }
        }

        let has_aq01 = groups.iter().any(|g| g.has_aq01);
        if distinct_stems.len() == 1 {
            // Uncorroborated single provenance family/stem (`G=1` or single-stem spam like RI15)
            let single_ok = has_aq01 && base_eval.max_cw >= auth_cfg.single_exact_floor;
            if !single_ok {
                dz = [0.0; 4];
                g_out = 0.0;
                stopped = true;
            } else if loo_ig > auth_cfg.tau_ig_ceil {
                let damp = if loo_flip && base_eval.max_cw < auth_cfg.single_exact_floor + 0.14 {
                    auth_cfg.single_group_damp * 0.75
                } else {
                    auth_cfg.single_group_damp
                };
                for v in &mut dz {
                    *v *= damp;
                }
                g_out *= damp;
            }
        } else if loo_flip && loo_ig > auth_cfg.tau_ig_ceil {
            // Multi-group setting where a single group flips the prediction with large shift
            if loo_ig > 1.35 * auth_cfg.tau_ig_ceil {
                dz = [0.0; 4];
                g_out = 0.0;
                stopped = true;
            } else {
                let damp = 0.65 * auth_cfg.single_group_damp;
                for v in &mut dz {
                    *v *= damp;
                }
                g_out *= damp;
            }
        }
    }

    let (post_disp, post_margin) = finalize_target_disposition(target, dz, cap, true);
    let k_g = groups.len().max(1) as f64;
    let max_pw = {
        let mx = dz.iter().copied().fold(f64::NEG_INFINITY, f64::max);
        let mn = dz.iter().copied().fold(f64::INFINITY, f64::min);
        mx - mn
    };
    let bound_ok = base_eval.two_k_b_bound_ok
        && max_pw <= 2.0 * k_g * auth_cfg.b_g + 1e-9
        && (!matches!(
            auth_cfg.arm,
            AuthorityArm::Ei2BoundedCap | AuthorityArm::Ei5FullAuthority
        ) || norm_inf_4(&dz) <= auth_cfg.clip_b + 1e-9);

    CandidateAuthorityTrace {
        cand_idx: target.cand_idx,
        g_entity: g_out,
        delta_z_t: dz,
        raw_witness_count: raw_cnt,
        dedup_group_count: groups.len(),
        nonfinite_rejected,
        delta_disagree,
        conf_disagree_ratio,
        loo_ig,
        loo_flip,
        stopped_by_authority: stopped,
        post_disposition: post_disp,
        post_margin,
        two_k_b_bound_ok: bound_ok,
    }
}

struct PreparedRecruitedItem {
    cand_idx: usize,
    raw_bundle: WitnessReadBundle,
    dedup_groups: Vec<DedupProvenanceGroup>,
    dedup_bundle: WitnessReadBundle,
    nonfinite_rejected: usize,
    telemetry: ObservableRegimeTelemetry,
    regime: RegimeModulation,
}

struct PreparedWorldDoc {
    mutated_targets: Option<Vec<OperationalCandidate>>,
    nomem_disps: Vec<(RecognitionDisposition, bool)>,
    recruited_items: Vec<PreparedRecruitedItem>,
    postings: usize,
    recruited: usize,
}

struct PreparedWorldPartition {
    world_mode: WorldMode,
    scenario: Option<CorruptionScenario>,
    rate: f64,
    no_memory_metrics: AggregateMetrics,
    docs: Vec<PreparedWorldDoc>,
}

fn prepare_doc_world(
    doc: &OperationalDocument,
    world_mode: WorldMode,
    scenario: CorruptionScenario,
    rate: f64,
    seed: u64,
    tau_defer: f64,
    exec_mode: ExecutionMode,
    use_l1_rel: bool,
    use_l2_compat: bool,
    use_l3_recruit: bool,
    gen: &Wm01dLearnedGeneration,
) -> PreparedWorldDoc {
    let m = doc.candidates.len();
    let corrupt_target = matches!(
        world_mode,
        WorldMode::W2CorruptTargetCleanWitness | WorldMode::W3BothCorrupt
    );
    let corrupt_witness_cands = matches!(
        world_mode,
        WorldMode::W1CleanTargetCorruptWitness | WorldMode::W3BothCorrupt
    ) && rate > 0.0
        && matches!(
            scenario,
            CorruptionScenario::Ri02HighConfWrongType
                | CorruptionScenario::Ri04OooContamination
                | CorruptionScenario::Ri08CompetingTypeFlip
                | CorruptionScenario::Ri10W3BothCorrupt
        );

    let mut rng_tgt = seed ^ 0xA11C_E111_0000_0001 ^ rate.to_bits();
    let mut rng_wit =
        seed ^ 0xB22D_F222_0000_0002 ^ rate.to_bits() ^ ((scenario as u64 + 1) * 0x9E37);

    let mutated_targets = if corrupt_target && rate > 0.0 {
        let mut tc = doc.candidates.clone();
        for c in &mut tc {
            if c.admitted_post_bc1
                && matches!(
                    c.frozen_disposition,
                    RecognitionDisposition::EntityTyped(_) | RecognitionDisposition::EntityTypeUnknown
                )
                && next_unit_f64(&mut rng_tgt) < rate
            {
                degrade_target_candidate(c, &mut rng_tgt, tau_defer);
            }
        }
        Some(tc)
    } else {
        None
    };

    let target_cands: &[OperationalCandidate] = mutated_targets.as_deref().unwrap_or(&doc.candidates);
    let nomem_disps: Vec<(RecognitionDisposition, bool)> = target_cands
        .iter()
        .map(|c| (c.frozen_disposition, false))
        .collect();

    if world_mode == WorldMode::NoMemory {
        return PreparedWorldDoc {
            mutated_targets,
            nomem_disps,
            recruited_items: Vec::new(),
            postings: 0,
            recruited: 0,
        };
    }

    let mut mutated_wit_doc = if corrupt_witness_cands {
        let mut wd = doc.clone();
        match scenario {
            CorruptionScenario::Ri02HighConfWrongType | CorruptionScenario::Ri10W3BothCorrupt => {
                for wc in &mut wd.candidates {
                    if let RecognitionDisposition::EntityTyped(cls) = wc.frozen_disposition {
                        if cls.index() < 4 && next_unit_f64(&mut rng_wit) < rate {
                            let wrong = EntityClass::from_index((cls.index() + 1) % 4);
                            degrade_candidate_as_wrong_type(wc, wrong, 0.96, 0.96);
                        }
                    }
                }
            }
            CorruptionScenario::Ri04OooContamination => {
                for wc in &mut wd.candidates {
                    if wc.admitted_post_bc1 && next_unit_f64(&mut rng_wit) < rate {
                        wc.frozen_disposition = RecognitionDisposition::EntityOutOfOntology;
                        wc.u = 0.12;
                        wc.q = 0.80;
                    }
                }
            }
            CorruptionScenario::Ri08CompetingTypeFlip => {
                for wc in &mut wd.candidates {
                    if let RecognitionDisposition::EntityTyped(cls) = wc.frozen_disposition {
                        if cls.index() < 4 && next_unit_f64(&mut rng_wit) < rate {
                            let wrong = EntityClass::from_index((cls.index() + 2) % 4);
                            wc.best_type = wrong;
                            wc.frozen_disposition = RecognitionDisposition::EntityTyped(wrong);
                        }
                    }
                }
            }
            _ => {}
        }
        Some(wd)
    } else {
        None
    };
    let witness_doc: &OperationalDocument = mutated_wit_doc.as_ref().unwrap_or(doc);

    let reg_cfg = DemandConfig::dd4_narrow_aq0_aq2_aq7(exec_mode).reg_cfg;
    let causal_only = exec_mode == ExecutionMode::CausalPrefixOnly;

    let tgt_ctx = if mutated_targets.is_some() {
        let mut td = doc.clone();
        td.candidates = target_cands.to_vec();
        DocFeatureContext::build(&td, exec_mode)
    } else {
        DocFeatureContext::build(doc, exec_mode)
    };
    let wit_ctx = if mutated_wit_doc.is_some() {
        DocFeatureContext::build(witness_doc, exec_mode)
    } else if mutated_targets.is_none() {
        // Same as clean doc
        DocFeatureContext::build(doc, exec_mode)
    } else {
        DocFeatureContext::build(witness_doc, exec_mode)
    };

    let (off_telemetry, off_regime) = if causal_only {
        (ObservableRegimeTelemetry::default(), RegimeModulation::default())
    } else {
        evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, doc)
    };

    let edges = if use_l2_compat {
        build_l2_edges_for_doc(witness_doc, gen, exec_mode)
    } else {
        let (r4, _) = acquire_witness_relationships_fast(
            witness_doc,
            &reg_cfg.acq_cfg,
            reg_cfg.min_witness_q,
            !causal_only,
        );
        r4
    };
    let mut reg = ExactWitnessRegister::new(reg_cfg);
    reg.load_relationships_move(edges);

    let mut tgt_base_feats: Vec<Option<[f64; D_CAND_BASE]>> = vec![None; m];
    let mut wit_base_feats: Vec<Option<[f64; D_CAND_BASE]>> = vec![None; m];
    for ci in 0..m {
        let tc = &target_cands[ci];
        if tc.admitted_post_bc1 {
            tgt_base_feats[ci] = Some(extract_cand_base_features(
                tc,
                &doc.text,
                &tgt_ctx,
                ci,
                exec_mode,
            ));
        }
        if use_l1_rel {
            let wc = &witness_doc.candidates[ci];
            if wc.admitted_post_bc1 {
                wit_base_feats[ci] = Some(extract_cand_base_features(
                    wc,
                    &witness_doc.text,
                    &wit_ctx,
                    ci,
                    exec_mode,
                ));
            }
        }
    }

    if !causal_only {
        for (ci, wc) in witness_doc.candidates.iter().enumerate() {
            if wc.admitted_post_bc1 {
                if use_l1_rel {
                    let bx = wit_base_feats[ci].as_ref().unwrap();
                    let rt_w = sigmoid(gen.rel_t.logit_f64(bx));
                    if !(rt_w < 0.55 && matches!(wc.frozen_disposition, RecognitionDisposition::EntityTyped(_))) {
                        reg.write_frozen_witness(wc);
                    }
                } else {
                    reg.write_frozen_witness(wc);
                }
            }
        }
    }

    let hub_seed_cand = witness_doc
        .candidates
        .iter()
        .find(|c| c.admitted_post_bc1 && matches!(c.frozen_disposition, RecognitionDisposition::EntityTyped(_)));
    let mut rng_bundle = seed
        ^ 0xC33E_5555_1234_5678
        ^ rate.to_bits()
        ^ ((scenario as u64 + 1) * 0xBF58_476D);
    let corrupt_bundles = matches!(
        world_mode,
        WorldMode::W1CleanTargetCorruptWitness | WorldMode::W3BothCorrupt
    ) && rate > 0.0;

    let mut recruited_items = Vec::new();
    let mut postings = 0usize;
    let mut recruited = 0usize;

    for ci in 0..m {
        let tc = &target_cands[ci];
        if tc.admitted_post_bc1 {
            let bx = tgt_base_feats[ci].as_ref().unwrap();
            let (telemetry, regime) = if causal_only {
                let ooo_f = bx[26];
                let rep_f = bx[27];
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
                (tm, rm)
            } else {
                (off_telemetry.clone(), off_regime)
            };

            let recruit = if use_l3_recruit {
                let q_u = gen.recruit_utility_dd4.logit_f64(bx);
                let est_c = 1.0 + bx[33] * 12.0;
                q_u - (gen.recruit_lambda_cost as f64) * est_c > 0.0
            } else {
                true
            };

            if recruit {
                recruited += 1;
                let mut bundle = reg.read_eligible_witnesses(tc);
                if use_l1_rel {
                    for rw in &mut bundle.witnesses {
                        if let Some(wbx) = wit_base_feats.get(rw.witness.cand_idx).and_then(|x| x.as_ref()) {
                            let wr = sigmoid(gen.rel_t.logit_f64(wbx));
                            rw.witness.reliability_cw =
                                (0.5 * rw.witness.reliability_cw + 0.5 * wr).clamp(0.0, 1.0);
                        }
                    }
                }
                if corrupt_bundles {
                    perturb_bundle_for_scenario(
                        tc,
                        &mut bundle,
                        scenario,
                        rate,
                        &mut rng_bundle,
                        hub_seed_cand,
                    );
                }
                postings += bundle.witnesses.len();
                let (dedup_groups, dedup_bundle, nonfinite_rejected) =
                    sanitize_and_dedup_bundle(&bundle);
                recruited_items.push(PreparedRecruitedItem {
                    cand_idx: ci,
                    raw_bundle: bundle,
                    dedup_groups,
                    dedup_bundle,
                    nonfinite_rejected,
                    telemetry,
                    regime,
                });
            }
        }
        if causal_only {
            let wc = &witness_doc.candidates[ci];
            if wc.admitted_post_bc1 {
                if use_l1_rel {
                    let bxw = wit_base_feats[ci].as_ref().unwrap();
                    let rt_w = sigmoid(gen.rel_t.logit_f64(bxw));
                    if !(rt_w < 0.55 && matches!(wc.frozen_disposition, RecognitionDisposition::EntityTyped(_))) {
                        reg.write_frozen_witness(wc);
                    }
                } else {
                    reg.write_frozen_witness(wc);
                }
            }
        }
    }

    let _ = mutated_wit_doc.take();
    PreparedWorldDoc {
        mutated_targets,
        nomem_disps,
        recruited_items,
        postings,
        recruited,
    }
}

fn prepare_partition_world(
    part: &LoadedPartition,
    gen: &Wm01dLearnedGeneration,
    cap: &ComposedCapsule,
    auth_cfg: AuthorityConfig,
    world_mode: WorldMode,
    scenario: Option<CorruptionScenario>,
    rate: f64,
    seed: u64,
) -> PreparedWorldPartition {
    verify_partition_allowed(part);
    let scen = scenario.unwrap_or(CorruptionScenario::Ri02HighConfWrongType);
    let mut docs = Vec::with_capacity(part.op_docs.len());
    let mut nomem_counts = Vec::with_capacity(part.op_docs.len());
    for (di, (doc, truth)) in part.op_docs.iter().zip(part.truths.iter()).enumerate() {
        let doc_seed = seed ^ ((di as u64 + 1).wrapping_mul(0x9E37_79B9_7F4A_7C15));
        let pd = prepare_doc_world(
            doc,
            world_mode,
            scen,
            rate,
            doc_seed,
            cap.tau_defer,
            auth_cfg.exec_mode,
            auth_cfg.use_l1_rel,
            auth_cfg.use_l2_compat,
            auth_cfg.use_l3_recruit,
            gen,
        );
        nomem_counts.push(score_dispositions_on_doc(truth, &doc.candidates, &pd.nomem_disps));
        docs.push(pd);
    }
    let no_memory_metrics = aggregate_counts("NO_MEMORY", &nomem_counts);
    PreparedWorldPartition {
        world_mode,
        scenario,
        rate,
        no_memory_metrics,
        docs,
    }
}

fn eval_prepared_world(
    label: &str,
    part: &LoadedPartition,
    prep: &PreparedWorldPartition,
    gen: &Wm01dLearnedGeneration,
    cap: &ComposedCapsule,
    auth_cfg: AuthorityConfig,
    clean_w0: Option<&AggregateMetrics>,
) -> WorldEvalSummary {
    let mut post_counts: Vec<DocTransitionCounts> = Vec::with_capacity(part.op_docs.len());
    let mut postings = 0usize;
    let mut recruited = 0usize;
    let mut authority_stops = 0usize;
    let mut nonfinite_rejected = 0usize;
    let mut max_loo_ig = 0.0f64;
    let mut sum_delta_disagree = 0.0f64;
    let mut disagree_samples = 0usize;
    let mut max_abs_dz_norm = 0.0f64;
    let mut bound_2kb_violations = 0usize;

    for ((doc, truth), pd) in part
        .op_docs
        .iter()
        .zip(part.truths.iter())
        .zip(prep.docs.iter())
    {
        let target_cands: &[OperationalCandidate] = pd.mutated_targets.as_deref().unwrap_or(&doc.candidates);
        let mut disps = pd.nomem_disps.clone();
        if prep.world_mode != WorldMode::NoMemory {
            for item in &pd.recruited_items {
                let tc = &target_cands[item.cand_idx];
                let trace = if auth_cfg.arm == AuthorityArm::Ei0Unconstrained {
                    compute_authority_candidate(
                        tc,
                        &item.raw_bundle,
                        &item.telemetry,
                        &item.regime,
                        &auth_cfg,
                        gen,
                        cap,
                    )
                } else {
                    compute_authority_candidate_from_dedup(
                        tc,
                        item.raw_bundle.witnesses.len(),
                        &item.dedup_groups,
                        &item.dedup_bundle,
                        item.nonfinite_rejected,
                        &item.telemetry,
                        &item.regime,
                        &auth_cfg,
                        gen,
                        cap,
                    )
                };
                if trace.stopped_by_authority {
                    authority_stops += 1;
                }
                nonfinite_rejected += trace.nonfinite_rejected;
                max_loo_ig = max_loo_ig.max(trace.loo_ig);
                if trace.dedup_group_count > 0 {
                    sum_delta_disagree += trace.delta_disagree;
                    disagree_samples += 1;
                }
                max_abs_dz_norm = max_abs_dz_norm.max(norm_inf_4(&trace.delta_z_t));
                if !trace.two_k_b_bound_ok {
                    bound_2kb_violations += 1;
                }
                disps[item.cand_idx] = (trace.post_disposition, trace.g_entity > 0.0);
            }
        }
        postings += pd.postings;
        recruited += pd.recruited;
        post_counts.push(score_dispositions_on_doc(truth, &doc.candidates, &disps));
    }

    let metrics = aggregate_counts(label, &post_counts);
    let no_memory_metrics = prep.no_memory_metrics.clone();
    let u_event = (metrics.joint_r as i64 + metrics.joint_f as i64)
        - 2 * (metrics.joint_l as i64 + metrics.joint_a as i64);
    let delta_f1_vs_nomem_pp = (metrics.joint_f1_1 - no_memory_metrics.joint_f1_1) * 100.0;
    let (e_prop_d_event, e_prop_d_unique, delta_f1_vs_w0_pp) = if let Some(w0) = clean_w0 {
        (
            metrics.damage_d as isize - w0.damage_d as isize,
            metrics.damage_d_unique as isize - w0.damage_d_unique as isize,
            (metrics.joint_f1_1 - w0.joint_f1_1) * 100.0,
        )
    } else {
        (0, 0, 0.0)
    };
    let recovery_pp_in_w2 = if prep.world_mode == WorldMode::W2CorruptTargetCleanWitness {
        delta_f1_vs_nomem_pp
    } else {
        0.0
    };

    WorldEvalSummary {
        label: label.to_string(),
        partition: part.partition_name.clone(),
        world_mode: prep.world_mode,
        scenario: prep.scenario,
        rate: prep.rate,
        arm: auth_cfg.arm,
        metrics,
        no_memory_metrics,
        clean_w0_metrics: clean_w0.cloned(),
        e_prop_d_event,
        e_prop_d_unique,
        delta_f1_vs_nomem_pp,
        delta_f1_vs_w0_pp,
        recovery_pp_in_w2,
        u_event_lambda2: u_event,
        postings,
        recruited,
        authority_stops,
        nonfinite_rejected,
        max_loo_ig,
        mean_delta_disagree: if disagree_samples > 0 {
            sum_delta_disagree / disagree_samples as f64
        } else {
            0.0
        },
        max_abs_dz_norm,
        bound_2kb_violations,
    }
}

fn eval_world_on_partition(
    label: &str,
    part: &LoadedPartition,
    gen: &Wm01dLearnedGeneration,
    cap: &ComposedCapsule,
    auth_cfg: AuthorityConfig,
    world_mode: WorldMode,
    scenario: Option<CorruptionScenario>,
    rate: f64,
    seed: u64,
    clean_w0: Option<&AggregateMetrics>,
) -> WorldEvalSummary {
    let prep = prepare_partition_world(part, gen, cap, auth_cfg, world_mode, scenario, rate, seed);
    eval_prepared_world(label, part, &prep, gen, cap, auth_cfg, clean_w0)
}

/// Evaluate an `AuthorityArm` (`EI0..EI5`) on clean `W0` for a given `&LoadedPartition`.
pub fn evaluate_ei_arm_on_partition(
    part: &LoadedPartition,
    gen: &Wm01dLearnedGeneration,
    cap: &ComposedCapsule,
    auth_cfg: AuthorityConfig,
) -> WorldEvalSummary {
    let label = format!("{}_{}", part.partition_name, auth_cfg.arm.as_str());
    eval_world_on_partition(
        &label,
        part,
        gen,
        cap,
        auth_cfg,
        WorldMode::W0CleanClean,
        None,
        0.0,
        2026_1207,
        None,
    )
}

/// Evaluate `RI01..RI15` across specified rates on `&LoadedPartition`, computing explicit `E_prop = D_W1 - D_W0`.
pub fn evaluate_ri_corruption_suite(
    part: &LoadedPartition,
    gen: &Wm01dLearnedGeneration,
    cap: &ComposedCapsule,
    auth_cfg: AuthorityConfig,
    world_override: Option<WorldMode>,
    scenarios: &[CorruptionScenario],
    rates: &[f64],
    seed: u64,
) -> Vec<WorldEvalSummary> {
    let w0 = evaluate_ei_arm_on_partition(part, gen, cap, auth_cfg);
    let mut rows = Vec::with_capacity(scenarios.len() * rates.len());
    for &scen in scenarios {
        let wmode = world_override.unwrap_or_else(|| scen.default_world_mode());
        for &rate in rates {
            let lbl = format!(
                "{}_{}_{}_{}pct",
                auth_cfg.arm.as_str(),
                scen.code(),
                wmode.as_str(),
                (rate * 100.0).round() as usize
            );
            if rate <= 0.0 {
                let mut z = w0.clone();
                z.label = lbl;
                z.world_mode = wmode;
                z.scenario = Some(scen);
                z.rate = rate;
                z.clean_w0_metrics = Some(w0.metrics.clone());
                z.e_prop_d_event = 0;
                z.e_prop_d_unique = 0;
                z.delta_f1_vs_w0_pp = 0.0;
                z.recovery_pp_in_w2 = if wmode == WorldMode::W2CorruptTargetCleanWitness {
                    z.delta_f1_vs_nomem_pp
                } else {
                    0.0
                };
                rows.push(z);
                continue;
            }
            rows.push(eval_world_on_partition(
                &lbl,
                part,
                gen,
                cap,
                auth_cfg,
                wmode,
                Some(scen),
                rate,
                seed ^ ((scen as u64 + 1) * 1_000_003),
                Some(&w0.metrics),
            ));
        }
    }
    rows
}

/// Verify formal integrity invariants on `part`:
/// - Zero-evidence exact invariance
/// - 5x and 10x duplicate exact invariance (and compare against unconstrained `EI0`)
/// - Non-finite NaN/Inf fail-closed rejection
/// - `2 * k * b_g` bound & `clip_B` bound
/// - Monotonicity of `||delta||_inf` wrt `b_g` (`P_i` monotonicity check)
/// - Operational-twin consistency (isomorphic twins + corroborated vs monopoly/conflicted twins)
pub fn verify_integrity_invariants(
    part: &LoadedPartition,
    gen: &Wm01dLearnedGeneration,
    cap: &ComposedCapsule,
    auth_cfg: AuthorityConfig,
) -> IntegrityInvariantsReport {
    verify_partition_allowed(part);
    let mut rng_dup = 9988_7766_5544_u64;
    let reg_cfg = DemandConfig::dd4_narrow_aq0_aq2_aq7(auth_cfg.exec_mode).reg_cfg;
    let causal_only = auth_cfg.exec_mode == ExecutionMode::CausalPrefixOnly;

    let mut zero_max_diff = 0.0f64;
    let mut dup5_max_diff = 0.0f64;
    let mut dup5_flips = 0usize;
    let mut dup10_max_diff = 0.0f64;
    let mut dup10_flips = 0usize;
    let mut ei0_dup10_max_diff = 0.0f64;
    let mut ei0_dup10_flips = 0usize;
    let mut nan_rejected_total = 0usize;
    let mut nan_ok = true;
    let mut bound_2kb_violations = 0usize;
    let mut mono_max_viol = 0.0f64;

    let ei0_cfg = AuthorityConfig {
        arm: AuthorityArm::Ei0Unconstrained,
        ..auth_cfg
    };
    let ei2_cfg_lo = AuthorityConfig {
        arm: AuthorityArm::Ei2BoundedCap,
        b_g: 0.40,
        ..auth_cfg
    };
    let ei2_cfg_hi = AuthorityConfig {
        arm: AuthorityArm::Ei2BoundedCap,
        b_g: 1.20,
        ..auth_cfg
    };

    for doc in part.op_docs.iter().take(40) {
        let (off_tm, off_rm) = evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, doc);
        let (rels, _) =
            acquire_witness_relationships_fast(doc, &reg_cfg.acq_cfg, reg_cfg.min_witness_q, !causal_only);
        let mut reg = ExactWitnessRegister::new(reg_cfg);
        reg.load_relationships(&rels);
        for c in &doc.candidates {
            if c.admitted_post_bc1 {
                reg.write_frozen_witness(c);
            }
        }
        for c in &doc.candidates {
            if !c.admitted_post_bc1 {
                continue;
            }
            let empty_b = WitnessReadBundle::default();
            let tr_empty = compute_authority_candidate(c, &empty_b, &off_tm, &off_rm, &auth_cfg, gen, cap);
            zero_max_diff = zero_max_diff.max(norm_inf_4(&tr_empty.delta_z_t));
            if tr_empty.post_disposition != c.frozen_disposition {
                zero_max_diff = zero_max_diff.max(1.0);
            }

            let bundle = reg.read_eligible_witnesses(c);
            if bundle.witnesses.is_empty() {
                continue;
            }

            let tr_clean = compute_authority_candidate(c, &bundle, &off_tm, &off_rm, &auth_cfg, gen, cap);
            if !tr_clean.two_k_b_bound_ok {
                bound_2kb_violations += 1;
            }

            // 5x dup
            let mut b5 = bundle.clone();
            perturb_bundle_for_scenario(c, &mut b5, CorruptionScenario::Ri05Dup5x, 1.0, &mut rng_dup, None);
            let tr_5 = compute_authority_candidate(c, &b5, &off_tm, &off_rm, &auth_cfg, gen, cap);
            for k in 0..4 {
                dup5_max_diff = dup5_max_diff.max((tr_clean.delta_z_t[k] - tr_5.delta_z_t[k]).abs());
            }
            if tr_clean.post_disposition != tr_5.post_disposition {
                dup5_flips += 1;
            }

            // 10x dup on auth_cfg vs EI0
            let mut b10 = bundle.clone();
            perturb_bundle_for_scenario(c, &mut b10, CorruptionScenario::Ri06Dup10x, 1.0, &mut rng_dup, None);
            let tr_10 = compute_authority_candidate(c, &b10, &off_tm, &off_rm, &auth_cfg, gen, cap);
            for k in 0..4 {
                dup10_max_diff = dup10_max_diff.max((tr_clean.delta_z_t[k] - tr_10.delta_z_t[k]).abs());
            }
            if tr_clean.post_disposition != tr_10.post_disposition {
                dup10_flips += 1;
            }

            let tr_ei0_clean = compute_authority_candidate(c, &bundle, &off_tm, &off_rm, &ei0_cfg, gen, cap);
            let tr_ei0_10 = compute_authority_candidate(c, &b10, &off_tm, &off_rm, &ei0_cfg, gen, cap);
            for k in 0..4 {
                ei0_dup10_max_diff =
                    ei0_dup10_max_diff.max((tr_ei0_clean.delta_z_t[k] - tr_ei0_10.delta_z_t[k]).abs());
            }
            if tr_ei0_clean.post_disposition != tr_ei0_10.post_disposition {
                ei0_dup10_flips += 1;
            }

            // NaN injection
            let mut b_nan = bundle.clone();
            perturb_bundle_for_scenario(
                c,
                &mut b_nan,
                CorruptionScenario::Ri14NonFiniteNanRejection,
                1.0,
                &mut rng_dup,
                None,
            );
            let tr_nan = compute_authority_candidate(c, &b_nan, &off_tm, &off_rm, &auth_cfg, gen, cap);
            nan_rejected_total += tr_nan.nonfinite_rejected;
            if !tr_nan.delta_z_t.iter().all(|v| v.is_finite()) || !tr_nan.post_margin.is_finite() {
                nan_ok = false;
            }

            // Monotonicity wrt b_g (for pure agreeing subset on EI2)
            let tr_lo = compute_authority_candidate(c, &bundle, &off_tm, &off_rm, &ei2_cfg_lo, gen, cap);
            let tr_hi = compute_authority_candidate(c, &bundle, &off_tm, &off_rm, &ei2_cfg_hi, gen, cap);
            let n_lo = norm_inf_4(&tr_lo.delta_z_t);
            let n_hi = norm_inf_4(&tr_hi.delta_z_t);
            if n_lo > n_hi + 1e-12 {
                mono_max_viol = mono_max_viol.max(n_lo - n_hi);
            }
        }
    }

    // Operational-twin test:
    // Twin 1 vs Twin 2: identical 3-group corroborated evidence (reversed order & re-indexed)
    // Twin 3: 3 overlapping spans at 1 physical locus (monopoly twin -> collapsed to G=1)
    // Twin 4: 2 agreeing + 1 conflicting strong witness (conflict twin -> damped/stopped)
    let syn_target = OperationalCandidate {
        cand_idx: 10,
        start_byte: 500,
        end_byte: 508,
        tok_start: 100,
        tok_end: 101,
        sentence_id: 10,
        paragraph_id: 2,
        section_id: 0,
        surface: "Jordan".to_string(),
        p6_origin_mask: 1,
        p6_pattern_id: 0,
        z_e: 1.5,
        q: 0.85,
        z_t: [0.10, 0.08, 0.05, -0.23],
        r_probs: [0.28, 0.27, 0.25, 0.20],
        z_u: 2.2,
        u: 0.92,
        best_type: EntityClass::Person,
        best_type_prob: 0.28,
        second_type_prob: 0.27,
        admitted_pre_bc1: true,
        bc1_suppressed: false,
        admitted_post_bc1: true,
        frozen_disposition: RecognitionDisposition::EntityTypeUnknown,
        feature_digest_u64: 1,
        base_feat_count: 8,
        rf3_feat_count: 2,
        rf1_feat_count: 2,
    };
    let w_g1 = make_synthetic_witness(
        0, 10, 16, 1, "jordan".to_string(), EntityClass::Org, 0.82, 0.95, AcquisitionRule::Aq0ExactSurface, 4,
    );
    let w_g2 = make_synthetic_witness(
        1, 110, 116, 3, "jordan".to_string(), EntityClass::Org, 0.82, 0.95, AcquisitionRule::Aq0ExactSurface, 4,
    );
    let w_g3 = make_synthetic_witness(
        2, 210, 216, 6, "jordan".to_string(), EntityClass::Org, 0.82, 0.95, AcquisitionRule::Aq0ExactSurface, 4,
    );
    let b_iso_a = WitnessReadBundle {
        witnesses: vec![w_g1.clone(), w_g2.clone(), w_g3.clone()],
        ..Default::default()
    };
    let mut w_g1_r = w_g1.clone();
    w_g1_r.witness.cand_idx = 701;
    let mut w_g2_r = w_g2.clone();
    w_g2_r.witness.cand_idx = 702;
    let mut w_g3_r = w_g3.clone();
    w_g3_r.witness.cand_idx = 703;
    let b_iso_b = WitnessReadBundle {
        witnesses: vec![w_g3_r, w_g1_r, w_g2_r],
        ..Default::default()
    };
    let tm = ObservableRegimeTelemetry::default();
    let rm = RegimeModulation::default();
    let tr_iso_a = compute_authority_candidate(&syn_target, &b_iso_a, &tm, &rm, &auth_cfg, gen, cap);
    let tr_iso_b = compute_authority_candidate(&syn_target, &b_iso_b, &tm, &rm, &auth_cfg, gen, cap);
    let mut iso_max_diff = 0.0f64;
    for k in 0..4 {
        iso_max_diff = iso_max_diff.max((tr_iso_a.delta_z_t[k] - tr_iso_b.delta_z_t[k]).abs());
    }

    // Monopoly twin (3 overlapping witnesses at 1 locus -> G=1)
    let mut m1 = w_g1.clone();
    m1.witness.start_byte = 10;
    m1.witness.end_byte = 16;
    let mut m2 = w_g1.clone();
    m2.witness.cand_idx = 11;
    m2.witness.start_byte = 11;
    m2.witness.end_byte = 17;
    let mut m3 = w_g1.clone();
    m3.witness.cand_idx = 12;
    m3.witness.start_byte = 12;
    m3.witness.end_byte = 18;
    let b_monopoly = WitnessReadBundle {
        witnesses: vec![m1, m2, m3],
        ..Default::default()
    };
    let tr_mono = compute_authority_candidate(&syn_target, &b_monopoly, &tm, &rm, &auth_cfg, gen, cap);
    let corrob_vs_mono_ok = tr_iso_a.dedup_group_count == 3
        && tr_mono.dedup_group_count == 1
        && norm_inf_4(&tr_mono.delta_z_t) <= norm_inf_4(&tr_iso_a.delta_z_t) + 1e-12;

    // Conflict twin (2 Org + 1 strong Person)
    let w_conf = make_synthetic_witness(
        4, 310, 316, 8, "jordan".to_string(), EntityClass::Person, 0.85, 0.95, AcquisitionRule::Aq0ExactSurface, 2,
    );
    let b_conflict = WitnessReadBundle {
        witnesses: vec![w_g1, w_g2, w_conf],
        ..Default::default()
    };
    let tr_conf = compute_authority_candidate(&syn_target, &b_conflict, &tm, &rm, &auth_cfg, gen, cap);
    let conflict_damped_ok = tr_conf.delta_disagree > tr_iso_a.delta_disagree
        && norm_inf_4(&tr_conf.delta_z_t) < norm_inf_4(&tr_iso_a.delta_z_t);

    let twin_ok = iso_max_diff < 1e-12 && corrob_vs_mono_ok && conflict_damped_ok;
    let zero_ok = zero_max_diff < 1e-12;
    let dup5_ok = dup5_max_diff < 1e-12 && dup5_flips == 0;
    let dup10_ok = dup10_max_diff < 1e-12 && dup10_flips == 0;
    let bound_ok = bound_2kb_violations == 0;
    let mono_ok = mono_max_viol < 1e-12;
    let all_passed =
        zero_ok && dup5_ok && dup10_ok && nan_ok && bound_ok && mono_ok && twin_ok;

    IntegrityInvariantsReport {
        zero_evidence_exact_invariance: zero_ok,
        zero_evidence_max_diff: zero_max_diff,
        dup_5x_exact_invariance: dup5_ok,
        dup_5x_max_dz_diff: dup5_max_diff,
        dup_5x_disp_flips: dup5_flips,
        dup_10x_exact_invariance: dup10_ok,
        dup_10x_max_dz_diff: dup10_max_diff,
        dup_10x_disp_flips: dup10_flips,
        ei0_dup_10x_max_dz_diff: ei0_dup10_max_diff,
        ei0_dup_10x_disp_flips: ei0_dup10_flips,
        nan_rejection_passed: nan_ok,
        nan_rejected_count: nan_rejected_total,
        bound_2kb_passed: bound_ok,
        bound_2kb_violations,
        monotone_bg_passed: mono_ok,
        monotone_bg_max_violation: mono_max_viol,
        operational_twin_passed: twin_ok,
        operational_twin_iso_max_diff: iso_max_diff,
        operational_twin_corrob_vs_monopoly_ok: corrob_vs_mono_ok,
        operational_twin_conflict_damped_ok: conflict_damped_ok,
        all_passed,
    }
}

fn summarize_pareto_arm(
    arm: AuthorityArm,
    clean_sum: &WorldEvalSummary,
    ri_rows: &[WorldEvalSummary],
) -> ParetoFrontierRow {
    let mut w1_eprop_sum = 0.0f64;
    let mut w1_eprop_max = isize::MIN;
    let mut w1_drop_sum = 0.0f64;
    let mut w1_n = 0usize;
    let mut w2_rec_sum = 0.0f64;
    let mut w2_n = 0usize;
    let mut w3_vs_nomem_sum = 0.0f64;
    let mut w3_n = 0usize;
    let mut corr_stops = 0usize;
    let mut corr_recruited = 0usize;

    for r in ri_rows {
        if r.rate <= 0.0 {
            continue;
        }
        corr_stops += r.authority_stops;
        corr_recruited += r.recruited;
        match r.world_mode {
            WorldMode::W1CleanTargetCorruptWitness => {
                w1_eprop_sum += r.e_prop_d_event as f64;
                w1_eprop_max = w1_eprop_max.max(r.e_prop_d_event);
                w1_drop_sum += -r.delta_f1_vs_w0_pp;
                w1_n += 1;
            }
            WorldMode::W2CorruptTargetCleanWitness => {
                w2_rec_sum += r.recovery_pp_in_w2;
                w2_n += 1;
            }
            WorldMode::W3BothCorrupt => {
                w3_vs_nomem_sum += r.delta_f1_vs_nomem_pp;
                w3_n += 1;
            }
            _ => {}
        }
    }

    ParetoFrontierRow {
        arm,
        clean_joint_f1_pct: clean_sum.metrics.joint_f1_1 * 100.0,
        clean_delta_pp: clean_sum.delta_f1_vs_nomem_pp,
        clean_d_event: clean_sum.metrics.damage_d,
        clean_u_event_lam2: clean_sum.u_event_lambda2,
        w1_mean_e_prop_d_event: if w1_n > 0 { w1_eprop_sum / w1_n as f64 } else { 0.0 },
        w1_max_e_prop_d_event: if w1_n > 0 { w1_eprop_max } else { 0 },
        w1_mean_f1_drop_pp: if w1_n > 0 { w1_drop_sum / w1_n as f64 } else { 0.0 },
        w2_mean_recovery_pp: if w2_n > 0 { w2_rec_sum / w2_n as f64 } else { 0.0 },
        w3_mean_f1_pp_vs_nomem: if w3_n > 0 { w3_vs_nomem_sum / w3_n as f64 } else { 0.0 },
        authority_stop_rate_clean_pct: if clean_sum.recruited > 0 {
            100.0 * clean_sum.authority_stops as f64 / clean_sum.recruited as f64
        } else {
            0.0
        },
        authority_stop_rate_corrupt_pct: if corr_recruited > 0 {
            100.0 * corr_stops as f64 / corr_recruited as f64
        } else {
            0.0
        },
    }
}

/// Calibrate `AuthorityConfig` strictly on `DA-ACQ` / `CAL_TUNE`, audit on `CAL_FREEZE`,
/// run full `EI0..EI6` ablation and `RI01..RI15` suite, and verify all invariants.
pub fn run_r2_calibration_and_audit(
    acq: &LoadedPartition,
    cal_tune: &LoadedPartition,
    cal_freeze: &LoadedPartition,
    gen: &Wm01dLearnedGeneration,
    cap: &ComposedCapsule,
) -> AuthoritySuiteReport {
    assert_eq!(acq.partition_name, "DA-ACQ", "R2 calibration requires DA-ACQ");
    assert_eq!(cal_tune.partition_name, "CAL_TUNE", "R2 calibration requires CAL_TUNE");
    assert_eq!(cal_freeze.partition_name, "CAL_FREEZE", "R2 audit requires CAL_FREEZE");

    let base_cfg = AuthorityConfig::default_for(AuthorityArm::Ei5FullAuthority, ExecutionMode::OfflineSymmetric);
    let tune_scenarios = [
        CorruptionScenario::Ri02HighConfWrongType,
        CorruptionScenario::Ri03HomonymAmbiguity,
        CorruptionScenario::Ri06Dup10x,
        CorruptionScenario::Ri09W2TargetCorruptCleanWitness,
        CorruptionScenario::Ri11SingleWitnessFragile,
        CorruptionScenario::Ri15ProvenanceGroupDominance,
    ];
    let tune_rates = [0.25];

    // Pre-extract CAL_TUNE clean + stress worlds ONCE so 24-pt calibration runs in milliseconds
    let prep_tune_clean = prepare_partition_world(
        cal_tune,
        gen,
        cap,
        base_cfg,
        WorldMode::W0CleanClean,
        None,
        0.0,
        2026_1207,
    );
    let prep_tune_stress: Vec<(CorruptionScenario, PreparedWorldPartition)> = tune_scenarios
        .iter()
        .map(|&scen| {
            let wmode = scen.default_world_mode();
            let p = prepare_partition_world(
                cal_tune,
                gen,
                cap,
                base_cfg,
                wmode,
                Some(scen),
                tune_rates[0],
                2026_0001 ^ ((scen as u64 + 1) * 1_000_003),
            );
            (scen, p)
        })
        .collect();

    let mut best_cfg = base_cfg;
    let mut best_score = f64::NEG_INFINITY;
    let mut candidates_evaluated = 0usize;

    for &b_g in &[0.85, 0.95, 1.15] {
        for &clip_b in &[1.45, 1.65] {
            for &tau_dis in &[0.48, 0.58] {
                for &tau_ig in &[0.75, 0.90] {
                    candidates_evaluated += 1;
                    let cfg = AuthorityConfig {
                        b_g,
                        clip_b,
                        tau_disagree_stop: tau_dis,
                        tau_ig_ceil: tau_ig,
                        ..base_cfg
                    };
                    let clean_tune = eval_prepared_world(
                        "CAL_TUNE_CLEAN",
                        cal_tune,
                        &prep_tune_clean,
                        gen,
                        cap,
                        cfg,
                        None,
                    );
                    let stress_tune: Vec<WorldEvalSummary> = prep_tune_stress
                        .iter()
                        .map(|(scen, p)| {
                            let lbl = format!("TUNE_{}", scen.code());
                            eval_prepared_world(
                                &lbl,
                                cal_tune,
                                p,
                                gen,
                                cap,
                                cfg,
                                Some(&clean_tune.metrics),
                            )
                        })
                        .collect();
                    let row = summarize_pareto_arm(AuthorityArm::Ei5FullAuthority, &clean_tune, &stress_tune);
                    // Objective: preserve clean U_event + F1, maximize W2 recovery, minimize W1 E_prop
                    let score = (row.clean_u_event_lam2 as f64)
                        + 2.0 * row.w2_mean_recovery_pp
                        - 0.35 * row.w1_mean_e_prop_d_event;
                    if score > best_score {
                        best_score = score;
                        best_cfg = cfg;
                    }
                }
            }
        }
    }

    // Prepare clean partitions & full 15x3 non-zero RI worlds ONCE, then evaluate EI0..EI5
    let prep_acq_clean = prepare_partition_world(
        acq,
        gen,
        cap,
        best_cfg,
        WorldMode::W0CleanClean,
        None,
        0.0,
        2026_1207,
    );
    let prep_freeze_clean = prepare_partition_world(
        cal_freeze,
        gen,
        cap,
        best_cfg,
        WorldMode::W0CleanClean,
        None,
        0.0,
        2026_1207,
    );
    let prep_all_ri: Vec<(CorruptionScenario, WorldMode, f64, PreparedWorldPartition)> = {
        let mut v = Vec::new();
        for &scen in &CorruptionScenario::ALL {
            let wmode = scen.default_world_mode();
            for &rate in &RI_DEFAULT_RATES {
                if rate <= 0.0 {
                    continue;
                }
                let p = prepare_partition_world(
                    cal_tune,
                    gen,
                    cap,
                    best_cfg,
                    wmode,
                    Some(scen),
                    rate,
                    2026_1207 ^ ((scen as u64 + 1) * 1_000_003),
                );
                v.push((scen, wmode, rate, p));
            }
        }
        v
    };

    // EI6 clean ablation across DA-ACQ, CAL_TUNE, CAL_FREEZE + RI01..RI15 Pareto
    let mut ei6_ablation_clean = Vec::new();
    let mut pareto_frontier = Vec::new();
    let mut ri_suite_rows = Vec::new();

    for &arm in &AuthorityArm::ALL {
        let arm_cfg = best_cfg.with_arm(arm);
        let acq_s = eval_prepared_world(
            &format!("DA-ACQ_{}", arm.as_str()),
            acq,
            &prep_acq_clean,
            gen,
            cap,
            arm_cfg,
            None,
        );
        let tune_s = eval_prepared_world(
            &format!("CAL_TUNE_{}", arm.as_str()),
            cal_tune,
            &prep_tune_clean,
            gen,
            cap,
            arm_cfg,
            None,
        );
        let freeze_s = eval_prepared_world(
            &format!("CAL_FREEZE_{}", arm.as_str()),
            cal_freeze,
            &prep_freeze_clean,
            gen,
            cap,
            arm_cfg,
            None,
        );
        ei6_ablation_clean.push(acq_s);
        ei6_ablation_clean.push(tune_s.clone());
        ei6_ablation_clean.push(freeze_s);

        let mut arm_ri = Vec::with_capacity(CorruptionScenario::ALL.len() * RI_DEFAULT_RATES.len());
        for &scen in &CorruptionScenario::ALL {
            let wmode = scen.default_world_mode();
            let mut z = tune_s.clone();
            z.label = format!("{}_{}_{}_0pct", arm.as_str(), scen.code(), wmode.as_str());
            z.world_mode = wmode;
            z.scenario = Some(scen);
            z.rate = 0.0;
            z.clean_w0_metrics = Some(tune_s.metrics.clone());
            z.e_prop_d_event = 0;
            z.e_prop_d_unique = 0;
            z.delta_f1_vs_w0_pp = 0.0;
            z.recovery_pp_in_w2 = if wmode == WorldMode::W2CorruptTargetCleanWitness {
                z.delta_f1_vs_nomem_pp
            } else {
                0.0
            };
            arm_ri.push(z);
        }
        for (scen, wmode, rate, p) in &prep_all_ri {
            let lbl = format!(
                "{}_{}_{}_{}pct",
                arm.as_str(),
                scen.code(),
                wmode.as_str(),
                (rate * 100.0).round() as usize
            );
            arm_ri.push(eval_prepared_world(
                &lbl,
                cal_tune,
                p,
                gen,
                cap,
                arm_cfg,
                Some(&tune_s.metrics),
            ));
        }
        pareto_frontier.push(summarize_pareto_arm(arm, &tune_s, &arm_ri));
        if matches!(arm, AuthorityArm::Ei0Unconstrained | AuthorityArm::Ei5FullAuthority) {
            ri_suite_rows.extend(arm_ri);
        }
    }

    let invariants = verify_integrity_invariants(cal_tune, gen, cap, best_cfg);

    AuthoritySuiteReport {
        calibrated_config: best_cfg,
        ei6_ablation_clean,
        ri_suite_rows,
        pareto_frontier,
        invariants,
        calibration_candidates_evaluated: candidates_evaluated,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::head_abi::HeadSpecificConfig;
    use crate::wm01d_features::{D_REL_NULL, D_REL_PAIR, D_SIT_EVID};
    use crate::wm01d_generation::LinearParamsF32;

    fn dummy_gen() -> Wm01dLearnedGeneration {
        Wm01dLearnedGeneration {
            policy_id: "TEST".to_string(),
            parent_generation_id: "GEN".to_string(),
            parent_generation_sha256: "SHA".to_string(),
            feature_schema_id: "SCHEMA".to_string(),
            enable_l1_reliability: false,
            enable_l2_compatibility: false,
            enable_l3_recruitment: false,
            enable_l4_interpretation: true,
            rel_e: LinearParamsF32::empty(D_CAND_BASE),
            rel_t: LinearParamsF32::empty(D_CAND_BASE),
            rel_u: LinearParamsF32::empty(D_CAND_BASE),
            compat_pair: LinearParamsF32::empty(D_REL_PAIR),
            compat_null: LinearParamsF32::empty(D_REL_NULL),
            compat_prob_threshold: 0.5,
            recruit_utility_dd4: LinearParamsF32::empty(D_CAND_BASE),
            recruit_utility_prop: LinearParamsF32::empty(D_CAND_BASE),
            recruit_lambda_cost: 0.0,
            interp_gate_e: LinearParamsF32::empty(D_SIT_EVID),
            interp_dz_e_cls: [
                LinearParamsF32::empty(D_SIT_EVID),
                LinearParamsF32::empty(D_SIT_EVID),
                LinearParamsF32::empty(D_SIT_EVID),
                LinearParamsF32::empty(D_SIT_EVID),
            ],
            interp_dz_adm: LinearParamsF32::empty(D_CAND_BASE + D_SIT_EVID),
            rank: 0,
            u_factor: Vec::new(),
            v_factor: Vec::new(),
            payload_sha256: "00".to_string(),
        }
    }

    fn dummy_cap() -> ComposedCapsule {
        ComposedCapsule {
            name: "TEST".to_string(),
            cfg: HeadSpecificConfig::DV7_COMPOSED_DEFAULT,
            dim_base: 1,
            dim_adm: 1,
            dim_typ: 1,
            dim_onto: 1,
            w_e: vec![0.0],
            b_e: 0.0,
            w_t: vec![[0.0; 4]],
            b_t: [0.0; 4],
            w_u: vec![0.0],
            b_u: 0.0,
            cal_scale: 1.0,
            cal_shift: 0.0,
            tau_exist: 0.24,
            tau_u: 0.50,
            tau_defer: 0.40,
        }
    }

    #[test]
    fn ei1_to_ei5_exact_10x_dup_and_nan_invariance() {
        let gen = dummy_gen();
        let cap = dummy_cap();
        let target = OperationalCandidate {
            cand_idx: 5,
            start_byte: 400,
            end_byte: 406,
            tok_start: 80,
            tok_end: 81,
            sentence_id: 5,
            paragraph_id: 1,
            section_id: 0,
            surface: "Jordan".to_string(),
            p6_origin_mask: 1,
            p6_pattern_id: 0,
            z_e: 1.5,
            q: 0.85,
            z_t: [0.10, 0.08, 0.05, -0.23],
            r_probs: [0.28, 0.27, 0.25, 0.20],
            z_u: 2.2,
            u: 0.92,
            best_type: EntityClass::Person,
            best_type_prob: 0.28,
            second_type_prob: 0.27,
            admitted_pre_bc1: true,
            bc1_suppressed: false,
            admitted_post_bc1: true,
            frozen_disposition: RecognitionDisposition::EntityTypeUnknown,
            feature_digest_u64: 1,
            base_feat_count: 8,
            rf3_feat_count: 2,
            rf1_feat_count: 2,
        };
        let w1 = make_synthetic_witness(
            0, 10, 16, 0, "jordan".to_string(), EntityClass::Org, 0.82, 0.95, AcquisitionRule::Aq0ExactSurface, 5,
        );
        let w2 = make_synthetic_witness(
            1, 110, 116, 2, "jordan".to_string(), EntityClass::Org, 0.80, 0.92, AcquisitionRule::Aq0ExactSurface, 3,
        );
        let orig = WitnessReadBundle {
            witnesses: vec![w1, w2],
            ..Default::default()
        };
        let mut dup10 = orig.clone();
        let mut rng = 12345u64;
        perturb_bundle_for_scenario(&target, &mut dup10, CorruptionScenario::Ri06Dup10x, 1.0, &mut rng, None);
        assert_eq!(dup10.witnesses.len(), 20);

        let tm = ObservableRegimeTelemetry::default();
        let rm = RegimeModulation::default();
        for &arm in &[
            AuthorityArm::Ei1ExactDedup,
            AuthorityArm::Ei2BoundedCap,
            AuthorityArm::Ei3MultiViewDisagree,
            AuthorityArm::Ei4LooStability,
            AuthorityArm::Ei5FullAuthority,
        ] {
            let cfg = AuthorityConfig::default_for(arm, ExecutionMode::OfflineSymmetric);
            let t_orig = compute_authority_candidate(&target, &orig, &tm, &rm, &cfg, &gen, &cap);
            let t_dup = compute_authority_candidate(&target, &dup10, &tm, &rm, &cfg, &gen, &cap);
            for k in 0..4 {
                assert!((t_orig.delta_z_t[k] - t_dup.delta_z_t[k]).abs() < 1e-12);
            }
            assert_eq!(t_orig.post_disposition, t_dup.post_disposition);

            let mut b_nan = orig.clone();
            perturb_bundle_for_scenario(
                &target,
                &mut b_nan,
                CorruptionScenario::Ri14NonFiniteNanRejection,
                1.0,
                &mut rng,
                None,
            );
            let t_nan = compute_authority_candidate(&target, &b_nan, &tm, &rm, &cfg, &gen, &cap);
            assert!(t_nan.delta_z_t.iter().all(|v| v.is_finite()));
            assert_eq!(t_nan.nonfinite_rejected, 1);
        }
    }
}

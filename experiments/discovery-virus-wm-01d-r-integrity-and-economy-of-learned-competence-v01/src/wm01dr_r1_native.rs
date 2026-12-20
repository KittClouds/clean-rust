//! Stage R1: Native Zero-Copy Arena Execution of `WM01D_FROZEN` (`L3 + Scalar L4`)
//! directly on `DemandDocWorkspace<'_>` + `DemandScratchArena`.
//!
//! Guarantees:
//! - ZERO `OperationalDocument` cloning, ZERO `Vec<String>`, ZERO `BTreeMap<String, _>`,
//!   ZERO per-candidate heap allocations on arena reuse (`arena.reset()` + `ledger.reset()`).
//! - Exact parity (`0` diffs) for `NR4` (`Nr4PortWm01dFrozen`) vs `wm01d_d4_d5::evaluate_doc_closed_loop`
//!   in both `OfflineSymmetric` and `CausalPrefixOnly` modes.
//! - Strict `CausalPrefixOnly` isolation: prefix `ooo_frac_before`, `repeat_frac_before`,
//!   `lower_counts_prior`, nesting (`j < i`), and witness slabs (`rw.end_byte <= target.start_byte`)
//!   are computed strictly from `0..=i` (regime/slabs written ONLY AFTER evaluating candidate `i`).
//! - Exact `DVRVGEN2` parity (`0` diffs) under `Nr8StrictZeroEvidence` and `Nr9DisabledBase`.

use crate::acquisition::{AcquisitionRule, OperationalCandidate, OperationalDocument};
use crate::corpus_synth::EntityClass;
use crate::demand_driven::{
    borrow_from_operational_doc, build_factorized_index_offline, compute_delta_zero_alloc,
    evaluate_regime_zero_copy, finalize_causal_ledger_totals, finalize_single_decision,
    init_causal_interning_and_slabs, is_guaranteed_zero_delta_at2, lazy_retrieve_causal_streaming,
    lazy_retrieve_offline, write_candidate_causal_slabs, AttentionExpenditureLedger,
    BorrowedCandidate, CapPolicy, CompactPostDecision, CompactRetrievedWitness, DemandConfig,
    DemandDocWorkspace, DemandError, DemandOrganization, DemandScratchArena, RawSpanCountsSource,
    RelationshipTier, StoppingConfig,
};
use crate::eligibility::{EligibilityConfig, SelectivePolicy};
use crate::exact_register::{ExecutionMode, RegisterComparator, RegisterConfig};
use crate::head_abi::ComposedCapsule;
use crate::kernel_m2::{stable_log_softmax_4, RecognitionDisposition};
use crate::lifecycle::{PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256};
use crate::regime::{
    ObservableRegimeClass, ObservableRegimeTelemetry, RegimeModulation, RegimePolicy,
};
use crate::wm01d_features::{D_CAND_BASE, D_SIT_EVID};
use crate::wm01d_generation::Wm01dLearnedGeneration;
use crate::wm01d_math::sigmoid;

/// Stage R1 Native Zero-Copy Experimental Arms (`NR0..NR9`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum NativeArm {
    /// `NR0`: Frozen `DVRVGEN2` Pass-1 base (`g = 0`, `0` postings).
    Nr0FrozenBase,
    /// `NR1`: `DD4` (`AQ0+AQ2+AQ7`, `SP7`, `RG3`) without `AT2` early exit.
    Nr1Dd4Baseline,
    /// `NR2`: `DD4` with lossless `AT1 + AT2` exact eligibility exit.
    Nr2Dd4At2ExactExit,
    /// `NR3`: `DD4` in strict `CausalPrefixOnly` streaming mode (`AT1 + AT2`).
    Nr3CausalPrefixDd4,
    /// `NR4`: Exact zero-copy arena port of `WM01D_FROZEN` (`L3 + Scalar L4`, `0` diffs vs D8).
    Nr4PortWm01dFrozen,
    /// `NR5`: Learned `L3` recruitment only + frozen `SP7` delta (`AT1 + AT2`).
    Nr5L3Only,
    /// `NR6`: Learned `Scalar L4` gate only, no `L3` filter (`AT1 + AT2`).
    Nr6ScalarL4Only,
    /// `NR7`: Learned `L3 + Scalar L4` with `AT1 + AT2` exact eligibility exit.
    Nr7L3PlusScalarL4,
    /// `NR8`: Strict Zero-Evidence ablation (`E_entity(x) = empty` -> `0` diffs vs `DVRVGEN2`).
    Nr8StrictZeroEvidence,
    /// `NR9`: Disabled-Base / Retired overlay (`0` diffs vs `DVRVGEN2`).
    Nr9DisabledBase,
}

impl NativeArm {
    pub const ALL: [Self; 10] = [
        Self::Nr0FrozenBase,
        Self::Nr1Dd4Baseline,
        Self::Nr2Dd4At2ExactExit,
        Self::Nr3CausalPrefixDd4,
        Self::Nr4PortWm01dFrozen,
        Self::Nr5L3Only,
        Self::Nr6ScalarL4Only,
        Self::Nr7L3PlusScalarL4,
        Self::Nr8StrictZeroEvidence,
        Self::Nr9DisabledBase,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Nr0FrozenBase => "NR0_FROZEN_BASE",
            Self::Nr1Dd4Baseline => "NR1_DD4_BASELINE",
            Self::Nr2Dd4At2ExactExit => "NR2_DD4_AT2_EXACT_EXIT",
            Self::Nr3CausalPrefixDd4 => "NR3_CAUSAL_PREFIX_DD4",
            Self::Nr4PortWm01dFrozen => "NR4_PORT_WM01D_FROZEN",
            Self::Nr5L3Only => "NR5_L3_ONLY",
            Self::Nr6ScalarL4Only => "NR6_SCALAR_L4_ONLY",
            Self::Nr7L3PlusScalarL4 => "NR7_L3_PLUS_SCALAR_L4",
            Self::Nr8StrictZeroEvidence => "NR8_STRICT_ZERO_EVIDENCE",
            Self::Nr9DisabledBase => "NR9_DISABLED_BASE",
        }
    }
}

/// Native Zero-Copy execution configuration for `NR0..NR9`.
#[derive(Clone, Copy, Debug)]
pub struct NativeConfig {
    pub arm: NativeArm,
    pub exec_mode: ExecutionMode,
    pub use_l3_recruit: bool,
    pub use_scalar_l4: bool,
    pub use_at1_empty_bucket: bool,
    pub use_at2_exact_exit: bool,
    pub use_direct_bucket_fallback: bool,
    pub cap_policy: CapPolicy,
    pub mask_zero_evidence: bool,
    pub disabled_base: bool,
    pub use_integrity: bool,
    pub use_cert_stop: bool,
    pub use_deferral: bool,
    pub l4_gate_scale: f64,
    pub l3_lambda_override: Option<f32>,
}

impl NativeConfig {
    /// Construct canonical Stage R1 configuration for any arm `NR0..NR9` and `ExecutionMode`.
    pub fn for_arm(arm: NativeArm, exec_mode: ExecutionMode) -> Self {
        let mut base = Self {
            arm,
            exec_mode,
            use_l3_recruit: false,
            use_scalar_l4: false,
            use_at1_empty_bucket: true,
            use_at2_exact_exit: false,
            use_direct_bucket_fallback: true,
            cap_policy: CapPolicy::BoundedCap1,
            mask_zero_evidence: false,
            disabled_base: false,
            use_integrity: false,
            use_cert_stop: false,
            use_deferral: true,
            l4_gate_scale: 1.0,
            l3_lambda_override: None,
        };
        match arm {
            NativeArm::Nr0FrozenBase | NativeArm::Nr9DisabledBase => {
                base.disabled_base = true;
                base.use_at1_empty_bucket = false;
                base.use_direct_bucket_fallback = false;
            }
            NativeArm::Nr1Dd4Baseline => {}
            NativeArm::Nr2Dd4At2ExactExit => {
                base.use_at2_exact_exit = true;
            }
            NativeArm::Nr3CausalPrefixDd4 => {
                base.exec_mode = ExecutionMode::CausalPrefixOnly;
                base.use_at2_exact_exit = true;
                base.cap_policy = CapPolicy::UncappedCap0;
            }
            NativeArm::Nr4PortWm01dFrozen => {
                base.use_l3_recruit = true;
                base.use_scalar_l4 = true;
                // Keep AT2 off on NR4 so postings and `intervened` (`ge > 0.0`) match D8 0-diff.
                base.use_at2_exact_exit = false;
            }
            NativeArm::Nr5L3Only => {
                base.use_l3_recruit = true;
                base.use_at2_exact_exit = true;
            }
            NativeArm::Nr6ScalarL4Only => {
                base.use_scalar_l4 = true;
                base.use_at2_exact_exit = true;
            }
            NativeArm::Nr7L3PlusScalarL4 => {
                base.use_l3_recruit = true;
                base.use_scalar_l4 = true;
                base.use_at2_exact_exit = true;
            }
            NativeArm::Nr8StrictZeroEvidence => {
                base.mask_zero_evidence = true;
                base.use_at1_empty_bucket = false;
                base.use_direct_bucket_fallback = false;
            }
        }
        base
    }

    #[inline]
    pub fn to_demand_config(self) -> DemandConfig {
        let mut reg_cfg =
            RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, self.exec_mode);
        reg_cfg.acq_cfg = RelationshipTier::AqR2ExactAliasContradiction.acq_config();
        DemandConfig {
            org: DemandOrganization::Dd4NarrowAq0Aq2Aq7,
            tier: RelationshipTier::AqR2ExactAliasContradiction,
            cap_policy: self.cap_policy,
            reg_cfg,
            sel_cfg: EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation),
            regime_policy: RegimePolicy::Rg3ContinuousRegimeModulated,
            stopping: StoppingConfig {
                enable_at1_empty_bucket: self.use_at1_empty_bucket || self.use_cert_stop,
                enable_at2_exact_eligibility: self.use_at2_exact_exit || self.use_cert_stop,
            },
            enable_direct_bucket_fallback: self.use_direct_bucket_fallback,
        }
    }
}

/// Reusable per-document feature scratch owned by `NativeArenaLedger`.
/// `.clear()` retains vector capacities -> ZERO per-doc / per-candidate heap churn after warmup.
#[derive(Clone, Debug, Default)]
pub struct NativeFeatureScratch {
    pub(crate) lower_counts: Vec<u32>,
    pub(crate) lower_counts_prior: Vec<u32>,
    pub(crate) has_super_adm: Vec<bool>,
    pub(crate) has_sub_adm: Vec<bool>,
    pub(crate) nesting_depth_adm: Vec<u16>,
    pub(crate) obs_ooo_frac_before: Vec<f64>,
    pub(crate) obs_repeat_frac_before: Vec<f64>,
    pub(crate) sorted_spans: Vec<(u32, u32, u32)>,
    pub(crate) prefix_spans: Vec<(u32, u32)>,
    pub(crate) active_open: Vec<(u32, u32)>,
}

impl NativeFeatureScratch {
    #[inline]
    pub fn clear(&mut self) {
        self.lower_counts.clear();
        self.lower_counts_prior.clear();
        self.has_super_adm.clear();
        self.has_sub_adm.clear();
        self.nesting_depth_adm.clear();
        self.obs_ooo_frac_before.clear();
        self.obs_repeat_frac_before.clear();
        self.sorted_spans.clear();
        self.prefix_spans.clear();
        self.active_open.clear();
    }

    pub fn allocated_bytes(&self) -> usize {
        self.lower_counts.capacity() * std::mem::size_of::<u32>()
            + self.lower_counts_prior.capacity() * std::mem::size_of::<u32>()
            + self.has_super_adm.capacity() * std::mem::size_of::<bool>()
            + self.has_sub_adm.capacity() * std::mem::size_of::<bool>()
            + self.nesting_depth_adm.capacity() * std::mem::size_of::<u16>()
            + self.obs_ooo_frac_before.capacity() * std::mem::size_of::<f64>()
            + self.obs_repeat_frac_before.capacity() * std::mem::size_of::<f64>()
            + self.sorted_spans.capacity() * std::mem::size_of::<(u32, u32, u32)>()
            + self.prefix_spans.capacity() * std::mem::size_of::<(u32, u32)>()
            + self.active_open.capacity() * std::mem::size_of::<(u32, u32)>()
    }
}

/// Accounting + reusable scratch ledger for native zero-copy execution.
#[derive(Clone, Debug, Default)]
pub struct NativeArenaLedger {
    pub demand: AttentionExpenditureLedger,
    pub docs_processed: u64,
    pub total_admitted: u64,
    pub l3_recruited: u64,
    pub l3_skipped: u64,
    pub at2_exits: u64,
    pub l4_scalar_applied: u64,
    pub l4_gate_nonzero: u64,
    pub postings_retained: u64,
    pub zero_evidence_exits: u64,
    pub disabled_base_docs: u64,
    pub integrity_checks_passed: u64,
    pub peak_native_scratch_bytes: usize,
    pub scratch: NativeFeatureScratch,
}

impl NativeArenaLedger {
    pub fn new() -> Self {
        Self::default()
    }

    /// Reset all accounting counters while preserving scratch vector capacities.
    pub fn reset(&mut self) {
        self.demand.reset();
        self.docs_processed = 0;
        self.total_admitted = 0;
        self.l3_recruited = 0;
        self.l3_skipped = 0;
        self.at2_exits = 0;
        self.l4_scalar_applied = 0;
        self.l4_gate_nonzero = 0;
        self.postings_retained = 0;
        self.zero_evidence_exits = 0;
        self.disabled_base_docs = 0;
        self.integrity_checks_passed = 0;
        self.peak_native_scratch_bytes = 0;
        self.scratch.clear();
    }

    pub fn merge_stats(&mut self, other: &Self) {
        self.demand.merge(&other.demand);
        self.docs_processed += other.docs_processed;
        self.total_admitted += other.total_admitted;
        self.l3_recruited += other.l3_recruited;
        self.l3_skipped += other.l3_skipped;
        self.at2_exits += other.at2_exits;
        self.l4_scalar_applied += other.l4_scalar_applied;
        self.l4_gate_nonzero += other.l4_gate_nonzero;
        self.postings_retained += other.postings_retained;
        self.zero_evidence_exits += other.zero_evidence_exits;
        self.disabled_base_docs += other.disabled_base_docs;
        self.integrity_checks_passed += other.integrity_checks_passed;
        self.peak_native_scratch_bytes = self
            .peak_native_scratch_bytes
            .max(other.peak_native_scratch_bytes);
    }

    pub fn allocated_bytes(&self) -> usize {
        self.scratch.allocated_bytes()
    }
}

#[inline(always)]
fn starts_with_ignore_ascii_case(s: &[u8], prefix: &[u8]) -> bool {
    s.len() >= prefix.len() && s[..prefix.len()].eq_ignore_ascii_case(prefix)
}

#[inline]
pub(crate) fn build_offline_doc_feature_context(
    arena: &DemandScratchArena,
    scratch: &mut NativeFeatureScratch,
) {
    let m = arena.candidates.len();
    let num_lower = arena.lower_interner.len();

    scratch.clear();
    scratch.lower_counts.resize(num_lower, 0);
    scratch.has_super_adm.resize(m, false);
    scratch.has_sub_adm.resize(m, false);
    scratch.nesting_depth_adm.resize(m, 0);
    scratch.obs_ooo_frac_before.resize(m, 0.0);
    scratch.obs_repeat_frac_before.resize(m, 0.0);
    scratch.sorted_spans.reserve(m);

    let mut adm_cnt = 0usize;
    let mut ooo_cnt = 0usize;
    let mut rep_cnt = 0usize;

    for i in 0..m {
        let c = &arena.candidates[i];
        if !c.admitted_post_bc1() {
            continue;
        }
        let lid = c.lower_surf_id as usize;
        if lid < scratch.lower_counts.len() {
            let prev = scratch.lower_counts[lid];
            if prev > 0 {
                rep_cnt += 1;
            }
            scratch.lower_counts[lid] = prev + 1;
        }
        if matches!(c.frozen_disposition, RecognitionDisposition::EntityOutOfOntology) {
            ooo_cnt += 1;
        }
        adm_cnt += 1;
        scratch.sorted_spans.push((c.start_byte, c.end_byte, i as u32));
    }

    let doc_ooo = if adm_cnt > 0 {
        ooo_cnt as f64 / adm_cnt as f64
    } else {
        0.0
    };
    let doc_rep = if adm_cnt > 0 {
        rep_cnt as f64 / adm_cnt as f64
    } else {
        0.0
    };
    scratch.obs_ooo_frac_before.fill(doc_ooo);
    scratch.obs_repeat_frac_before.fill(doc_rep);

    // Exact single-sweep nesting over admitted candidates (matches DocFeatureContext::build)
    scratch
        .sorted_spans
        .sort_unstable_by(|a, b| a.0.cmp(&b.0).then_with(|| a.1.cmp(&b.1)).then_with(|| a.2.cmp(&b.2)));
    let sn = scratch.sorted_spans.len();
    for a in 0..sn {
        let (sb_a, eb_a, idx_a_u32) = scratch.sorted_spans[a];
        let idx_a = idx_a_u32 as usize;
        for b in (a + 1)..sn {
            let (sb_b, eb_b, idx_b_u32) = scratch.sorted_spans[b];
            if sb_b > eb_a {
                break;
            }
            if sb_a == sb_b && eb_a == eb_b {
                continue;
            }
            let idx_b = idx_b_u32 as usize;
            if sb_a <= sb_b && eb_b <= eb_a {
                scratch.has_sub_adm[idx_a] = true;
                scratch.has_super_adm[idx_b] = true;
                scratch.nesting_depth_adm[idx_b] =
                    scratch.nesting_depth_adm[idx_b].saturating_add(1);
            } else if sb_b <= sb_a && eb_a <= eb_b {
                scratch.has_super_adm[idx_a] = true;
                scratch.nesting_depth_adm[idx_a] =
                    scratch.nesting_depth_adm[idx_a].saturating_add(1);
                scratch.has_sub_adm[idx_b] = true;
            }
        }
    }
}

/// Inline zero-alloc stack feature extractor for `D_CAND_BASE = 34` matching
/// `wm01d_features::extract_cand_base_features` on every active coordinate.
#[inline]
#[allow(clippy::too_many_arguments)]
pub fn extract_cand_base_features_stack(
    cand: &BorrowedCandidate,
    text: &str,
    total_sents: f64,
    mode: ExecutionMode,
    obs_ooo_frac_before: f64,
    obs_repeat_frac_before: f64,
    bucket_cnt: usize,
    has_super_adm: bool,
    has_sub_adm: bool,
    nesting_depth_adm: u16,
    feat_counts: [u16; 3],
) -> [f64; D_CAND_BASE] {
    let mut x = [0.0f64; D_CAND_BASE];
    let surf = cand.trimmed_surface(text);
    let mut zt_sorted = cand.z_t;
    zt_sorted.sort_by(|a, b| b.total_cmp(a));
    let zt_margin = zt_sorted[0] - zt_sorted[1];

    let mut ent = 0.0f64;
    for &p in &cand.r_probs {
        if p > 1e-12 {
            ent -= p * p.ln();
        }
    }
    let ent_norm = ent / 4.0f64.ln();

    x[0] = 1.0;
    x[1] = cand.z_e.clamp(-12.0, 12.0);
    x[2] = cand.q;
    x[3] = cand.q - 0.24;
    x[4] = cand.z_u.clamp(-12.0, 12.0);
    x[5] = cand.u;
    x[6] = cand.best_type_prob;
    x[7] = cand.second_type_prob;
    x[8] = cand.best_type_prob - cand.second_type_prob;
    x[9] = ent_norm;
    x[10] = zt_margin.clamp(0.0, 12.0);
    x[11] = cand.r_probs[0];
    x[12] = cand.r_probs[1];
    x[13] = cand.r_probs[2];
    x[14] = cand.r_probs[3];
    let tok_len = cand.tok_len() as f64;
    x[15] = (tok_len / 8.0).min(1.0);
    x[16] = if matches!(cand.frozen_disposition, RecognitionDisposition::EntityTypeUnknown) {
        1.0
    } else {
        0.0
    };
    x[17] = (feat_counts[0] as f64 / 32.0).min(1.0);
    x[18] = (feat_counts[1] as f64 / 12.0).min(1.0);
    x[19] = (feat_counts[2] as f64 / 12.0).min(1.0);

    let sb = surf.as_bytes();
    let has_alpha = sb.iter().any(|b| b.is_ascii_alphabetic());
    let all_cap = has_alpha
        && sb
            .iter()
            .filter(|b| b.is_ascii_alphabetic())
            .all(|b| b.is_ascii_uppercase());
    let init_cap = sb.first().is_some_and(|b| b.is_ascii_uppercase());
    let has_dig_p = sb
        .iter()
        .any(|&b| b.is_ascii_digit() || b == b'-' || b == b'.' || b == b'\'');
    let is_title_pre = starts_with_ignore_ascii_case(sb, b"dr.")
        || starts_with_ignore_ascii_case(sb, b"mr.")
        || starts_with_ignore_ascii_case(sb, b"ms.")
        || starts_with_ignore_ascii_case(sb, b"prof.")
        || starts_with_ignore_ascii_case(sb, b"the ");

    x[20] = if all_cap { 1.0 } else { 0.0 };
    x[21] = if init_cap { 1.0 } else { 0.0 };
    x[22] = if has_dig_p { 1.0 } else { 0.0 };
    x[23] = if tok_len == 1.0 { 1.0 } else { 0.0 };
    x[24] = if is_title_pre { 1.0 } else { 0.0 };
    x[25] = (surf.len() as f64 / 32.0).min(1.0);

    x[26] = obs_ooo_frac_before;
    x[27] = obs_repeat_frac_before;
    x[28] = match mode {
        ExecutionMode::OfflineSymmetric => (cand.sentence_id as f64 + 1.0) / total_sents.max(1.0),
        ExecutionMode::CausalPrefixOnly => (cand.sentence_id as f64 / 50.0).min(1.0),
    };
    x[29] = if bucket_cnt > 0 { 1.0 } else { 0.0 };
    x[30] = if has_super_adm { 1.0 } else { 0.0 };
    x[31] = if has_sub_adm { 1.0 } else { 0.0 };
    x[32] = (nesting_depth_adm as f64 / 4.0).min(1.0);
    x[33] = (bucket_cnt as f64 / 8.0).min(1.0);
    x
}

/// Zero-alloc distinct physical witness locus count directly over `CompactRetrievedWitness`.
/// Matches `wm01d_features::distinct_phys_groups_count` without heap allocation for `<= 16` witnesses.
#[inline]
pub(crate) fn distinct_phys_groups_count_zero_alloc(witnesses: &[CompactRetrievedWitness]) -> usize {
    let mut stack_spans: [(u32, u32); 16] = [(0, 0); 16];
    let mut stack_len = 0usize;
    let mut overflow: Vec<(u32, u32)> = Vec::new();

    for rw in witnesses {
        let (sb, eb) = (rw.start_byte, rw.end_byte);
        let cur: &[(u32, u32)] = if overflow.is_empty() {
            &stack_spans[..stack_len]
        } else {
            &overflow[..]
        };
        let merged = cur.iter().any(|&(a, b)| {
            let overlaps = a < eb && sb < b;
            let strict_nest = (a < sb && eb <= b)
                || (a <= sb && eb < b)
                || (sb < a && b <= eb)
                || (sb <= a && b < eb);
            (a == sb && b == eb) || (overlaps && !strict_nest)
        });
        if !merged {
            if !overflow.is_empty() {
                overflow.push((sb, eb));
            } else if stack_len < 16 {
                stack_spans[stack_len] = (sb, eb);
                stack_len += 1;
            } else {
                overflow.extend_from_slice(&stack_spans);
                overflow.push((sb, eb));
            }
        }
    }

    if overflow.is_empty() {
        stack_len
    } else {
        overflow.len()
    }
}

/// Inline zero-alloc stack feature extractor for `D_SIT_EVID = 20` matching
/// `wm01d_features::extract_situational_features` (compat score default `0.5`, zero-evidence exact).
#[inline]
#[allow(clippy::too_many_arguments)]
pub(crate) fn extract_situational_features_stack(
    target: &BorrowedCandidate,
    witnesses: &[CompactRetrievedWitness],
    num_phys_groups: usize,
    telemetry: &ObservableRegimeTelemetry,
    regime: &RegimeModulation,
    sp7_g: f64,
    sp7_dz_t: [f64; 4],
    abstained: bool,
) -> [f64; D_SIT_EVID] {
    let mut h = [0.0f64; D_SIT_EVID];
    if !witnesses.is_empty() {
        let mut exact_cnt = 0.0f64;
        let mut alias_cnt = 0.0f64;
        let mut aq7_cnt = 0.0f64;
        let mut max_cw = 0.0f64;
        let mut sum_cw = 0.0f64;
        let mut min_sd = f64::MAX;
        let mut max_sd = 0.0f64;
        let mut class_mass = [0.0f64; 4];
        let mut max_comp = f64::NEG_INFINITY;
        let mut sum_comp = 0.0f64;

        for rw in witnesses {
            match rw.rel_rule {
                AcquisitionRule::Aq0ExactSurface | AcquisitionRule::Aq1CaseNormalized => {
                    exact_cnt += 1.0;
                }
                AcquisitionRule::Aq2ExplicitAlias
                | AcquisitionRule::Aq3IntroDefinition
                | AcquisitionRule::Aq5SuperEntityRelation
                | AcquisitionRule::Aq6RepeatedContextualCompat => {
                    alias_cnt += 1.0;
                }
                AcquisitionRule::Aq7CompetingContradictory
                | AcquisitionRule::Aq4StructuralContainment => {
                    aq7_cnt += 1.0;
                }
            }
            max_cw = max_cw.max(rw.reliability_cw);
            sum_cw += rw.reliability_cw;
            let sd = rw.sentence_distance as f64;
            min_sd = min_sd.min(sd);
            max_sd = max_sd.max(sd);
            let cs = 0.5f64;
            max_comp = max_comp.max(cs);
            sum_comp += cs;
            if let RecognitionDisposition::EntityTyped(cls) = rw.frozen_disposition {
                if cls.index() < 4 {
                    class_mass[cls.index()] += rw.reliability_cw * rw.recency_weight;
                }
            }
        }
        let tot_w = witnesses.len() as f64;
        let mut sorted_m = class_mass;
        sorted_m.sort_by(|a, b| b.total_cmp(a));
        let sum_m: f64 = class_mass.iter().sum();
        let mut w_ent = 0.0f64;
        if sum_m > 1e-12 {
            for &m in &class_mass {
                if m > 1e-12 {
                    let p = m / sum_m;
                    w_ent -= p * p.ln();
                }
            }
            w_ent /= 4.0f64.ln();
        }
        let best_i = target.best_type.index().min(3);
        let agree = class_mass[best_i];
        let contradict = (sum_m - agree).max(0.0);
        let dz_best = sp7_dz_t[best_i];

        h[0] = (exact_cnt / 8.0).min(1.0);
        h[1] = (alias_cnt / 8.0).min(1.0);
        h[2] = (aq7_cnt / 8.0).min(1.0);
        h[3] = max_cw;
        h[4] = sum_cw / tot_w;
        h[5] = w_ent;
        h[6] = max_comp.clamp(0.0, 1.0);
        h[7] = (sum_comp / 4.0).min(1.0);
        h[8] = (num_phys_groups as f64 / 8.0).min(1.0);
        h[9] = (agree / 4.0).min(1.0);
        h[10] = (contradict / 4.0).min(1.0);
        h[11] = ((sorted_m[0] - sorted_m[1]) / 4.0).clamp(0.0, 1.0);
        h[12] = if min_sd < 1e6 {
            (min_sd / 30.0).min(1.0)
        } else {
            1.0
        };
        h[13] = (max_sd / 60.0).min(1.0);
        h[14] = if class_mass[best_i] > 0.0 { 1.0 } else { 0.0 };
        h[15] = if abstained { 1.0 } else { 0.0 };
        h[16] = sp7_g.clamp(0.0, 1.0);
        h[17] = dz_best.clamp(-3.0, 3.0);
    }
    h[18] = telemetry.pass1_ooo_fraction;
    h[19] = regime.gain_scale;
    h
}

#[inline]
fn finalize_scalar_l4_decision(
    target: &BorrowedCandidate,
    g_sp7: f64,
    dz_sp7: [f64; 4],
    abstained: bool,
    read_cnt: u16,
    used: u16,
    has_ev: bool,
    sit_h: &[f64; D_SIT_EVID],
    gen: &Wm01dLearnedGeneration,
    cfg: NativeConfig,
    cap: &ComposedCapsule,
    ledger: &mut NativeArenaLedger,
) -> CompactPostDecision {
    let apply_scalar_l4 = cfg.use_scalar_l4
        && gen.enable_l4_interpretation
        && has_ev
        && matches!(
            target.frozen_disposition,
            RecognitionDisposition::EntityTyped(_) | RecognitionDisposition::EntityTypeUnknown
        );

    if !apply_scalar_l4 {
        return finalize_single_decision(
            target,
            g_sp7,
            dz_sp7,
            abstained,
            read_cnt,
            used,
            cap,
            cfg.use_deferral,
        );
    }

    ledger.l4_scalar_applied += 1;
    let raw_ge = sigmoid(gen.interp_gate_e.logit_f64(sit_h));
    let ge = (raw_ge * cfg.l4_gate_scale).clamp(0.0, 1.0);
    if ge > 0.0 {
        ledger.l4_gate_nonzero += 1;
    }

    let z_t_new = [
        target.z_t[0] + ge * dz_sp7[0],
        target.z_t[1] + ge * dz_sp7[1],
        target.z_t[2] + ge * dz_sp7[2],
        target.z_t[3] + ge * dz_sp7[3],
    ];
    let (probs, _) = stable_log_softmax_4(z_t_new).unwrap_or(([0.25; 4], [-1.386; 4]));
    let bk = (0..4)
        .max_by(|&a, &b| probs[a].total_cmp(&probs[b]))
        .unwrap_or(0);
    let post_disp = if cfg.use_deferral && probs[bk] < cap.tau_defer {
        RecognitionDisposition::EntityTypeUnknown
    } else {
        RecognitionDisposition::EntityTyped(EntityClass::from_index(bk))
    };

    CompactPostDecision {
        cand_idx: target.cand_idx,
        start_byte: target.start_byte,
        end_byte: target.end_byte,
        tok_start: target.tok_start,
        tok_end: target.tok_end,
        sentence_id: target.sentence_id,
        frozen_q: target.q,
        post_q: target.q,
        post_u: target.u,
        post_r_probs: probs,
        post_best_type: EntityClass::from_index(bk),
        post_best_tp: probs[bk],
        admitted_pre_bc1: target.admitted_pre_bc1(),
        bc1_suppressed: target.bc1_suppressed(),
        frozen_disposition: target.frozen_disposition,
        post_disposition: post_disp,
        g_entity: ge,
        abstained_conflict: abstained,
        witness_count_read: read_cnt,
        witness_count_used: used,
    }
}

#[inline]
fn validate_retrieved_invariants(
    target: &BorrowedCandidate,
    retrieved: &[CompactRetrievedWitness],
    causal_only: bool,
) -> Result<(), DemandError> {
    for rw in retrieved {
        if rw.cand_idx == target.cand_idx
            || (rw.start_byte < target.end_byte && target.start_byte < rw.end_byte)
        {
            return Err(DemandError::SelfOrOverlapLeak {
                target_idx: target.cand_idx,
                witness_idx: rw.cand_idx,
            });
        }
        if causal_only && rw.end_byte > target.start_byte {
            return Err(DemandError::CausalOrderViolation {
                target_idx: target.cand_idx,
                witness_idx: rw.cand_idx,
            });
        }
    }
    Ok(())
}

#[inline]
fn causal_prefix_regime(ooo_f: f64, rep_f: f64) -> (ObservableRegimeTelemetry, RegimeModulation) {
    let gain = ((1.0 - 0.65 * ooo_f).clamp(0.35, 1.0) * (0.75 + 0.25 * rep_f).clamp(0.75, 1.0))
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
}

#[inline]
fn op_feat_counts(op_cands: Option<&[OperationalCandidate]>, cand_idx: u32) -> [u16; 3] {
    match op_cands {
        Some(ocs) => match ocs.get(cand_idx as usize) {
            Some(oc) => [oc.base_feat_count, oc.rf3_feat_count, oc.rf1_feat_count],
            None => [0, 0, 0],
        },
        None => [0, 0, 0],
    }
}

/// Execute Stage R1 native zero-copy pipeline directly on `DemandDocWorkspace<'_>` +
/// `&mut DemandScratchArena` with ZERO `OperationalDocument` clone, ZERO `Vec<String>`,
/// ZERO `BTreeMap`, and ZERO per-candidate heap allocations on arena reuse.
pub fn execute_native_arena_prepared(
    ws: &DemandDocWorkspace<'_>,
    cap: &ComposedCapsule,
    gen: &Wm01dLearnedGeneration,
    cfg: NativeConfig,
    arena: &mut DemandScratchArena,
    ledger: &mut NativeArenaLedger,
) -> Result<RegimeModulation, DemandError> {
    execute_native_arena_prepared_with_op_cands(ws, None, cap, gen, cfg, arena, ledger)
}

/// Same zero-copy pipeline as `execute_native_arena_prepared`, optionally borrowing
/// `[base_feat_count, rf3_feat_count, rf1_feat_count]` from `&[OperationalCandidate]`
/// without copying or allocating.
pub fn execute_native_arena_prepared_with_op_cands(
    ws: &DemandDocWorkspace<'_>,
    op_cands: Option<&[OperationalCandidate]>,
    cap: &ComposedCapsule,
    gen: &Wm01dLearnedGeneration,
    cfg: NativeConfig,
    arena: &mut DemandScratchArena,
    ledger: &mut NativeArenaLedger,
) -> Result<RegimeModulation, DemandError> {
    if ws.generation_id != PINNED_DVRVGEN2_GENERATION_ID
        || ws.generation_sha256 != PINNED_DVRVGEN2_SHA256
    {
        return Err(DemandError::GenerationMismatch {
            expected_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            actual_id: ws.generation_id.to_string(),
            expected_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
            actual_sha256: ws.generation_sha256.to_string(),
        });
    }

    if cfg.use_integrity && (!cfg.disabled_base && !cfg.mask_zero_evidence) {
        if let Err(_msg) = gen.validate() {
            return Err(DemandError::GenerationMismatch {
                expected_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
                actual_id: gen.parent_generation_id.clone(),
                expected_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
                actual_sha256: gen.parent_generation_sha256.clone(),
            });
        }
        ledger.integrity_checks_passed += 1;
    }

    ledger.docs_processed += 1;
    ledger.demand.docs_processed += 1;
    ledger.demand.total_p6_candidates += ws.total_p6_candidates as u64;

    let m = arena.candidates.len();
    arena.decisions.clear();
    arena.decisions.reserve(m);

    if cfg.disabled_base || cfg.mask_zero_evidence {
        if cfg.mask_zero_evidence {
            ledger.zero_evidence_exits += 1;
        } else {
            ledger.disabled_base_docs += 1;
        }
        for i in 0..m {
            let target = arena.candidates[i];
            if target.admitted_post_bc1() {
                ledger.total_admitted += 1;
            }
            arena.decisions.push(finalize_single_decision(
                &target,
                0.0,
                [0.0; 4],
                false,
                0,
                0,
                cap,
                cfg.use_deferral,
            ));
        }
        ledger.demand.peak_arena_bytes =
            ledger.demand.peak_arena_bytes.max(arena.allocated_bytes());
        ledger.peak_native_scratch_bytes =
            ledger.peak_native_scratch_bytes.max(ledger.allocated_bytes());
        return Ok(RegimeModulation::default());
    }

    let d_cfg = cfg.to_demand_config();
    let raw_src = if d_cfg.cap_policy == CapPolicy::BoundedCap1 {
        if let Some(ocs) = op_cands {
            RawSpanCountsSource::OperationalCandidates(ocs)
        } else if let Some(raw_spans) = ws.raw_spans {
            RawSpanCountsSource::CandidateSpans(raw_spans)
        } else {
            RawSpanCountsSource::None
        }
    } else {
        RawSpanCountsSource::None
    };

    let total_sents = ws.sentence_spans.len().max(1) as f64;
    let lambda_cost = cfg
        .l3_lambda_override
        .unwrap_or(gen.recruit_lambda_cost) as f64;
    let run_l3 = cfg.use_l3_recruit && gen.enable_l3_recruitment;

    match d_cfg.reg_cfg.mode {
        ExecutionMode::OfflineSymmetric => {
            build_factorized_index_offline(ws, &d_cfg, raw_src, arena, &mut ledger.demand)?;
            let (off_telemetry, off_regime) =
                evaluate_regime_zero_copy(d_cfg.regime_policy, ws, arena);
            build_offline_doc_feature_context(arena, &mut ledger.scratch);

            for i in 0..m {
                let target = arena.candidates[i];
                if !target.admitted_post_bc1() {
                    arena.decisions.push(finalize_single_decision(
                        &target,
                        0.0,
                        [0.0; 4],
                        false,
                        0,
                        0,
                        cap,
                        cfg.use_deferral,
                    ));
                    continue;
                }
                ledger.total_admitted += 1;

                let lid = target.lower_surf_id as usize;
                let bucket_cnt = if lid < ledger.scratch.lower_counts.len() {
                    ledger.scratch.lower_counts[lid].saturating_sub(1) as usize
                } else {
                    0
                };
                let bx = extract_cand_base_features_stack(
                    &target,
                    ws.text,
                    total_sents,
                    ExecutionMode::OfflineSymmetric,
                    ledger.scratch.obs_ooo_frac_before[i],
                    ledger.scratch.obs_repeat_frac_before[i],
                    bucket_cnt,
                    ledger.scratch.has_super_adm[i],
                    ledger.scratch.has_sub_adm[i],
                    ledger.scratch.nesting_depth_adm[i],
                    op_feat_counts(op_cands, target.cand_idx),
                );

                let recruit = if run_l3 {
                    let q_u = gen.recruit_utility_dd4.logit_f64(&bx);
                    let est_c = 1.0 + bx[33] * 12.0;
                    q_u - lambda_cost * est_c > 0.0
                } else {
                    true
                };

                if !recruit {
                    ledger.l3_skipped += 1;
                    arena.decisions.push(finalize_single_decision(
                        &target,
                        0.0,
                        [0.0; 4],
                        false,
                        0,
                        0,
                        cap,
                        cfg.use_deferral,
                    ));
                    continue;
                }
                ledger.l3_recruited += 1;
                ledger.demand.lookup_attempts += 1;

                if d_cfg.stopping.enable_at2_exact_eligibility
                    && is_guaranteed_zero_delta_at2(&target, &d_cfg.sel_cfg, &off_regime)
                {
                    ledger.at2_exits += 1;
                    ledger.demand.at2_exact_eligibility_exits += 1;
                    arena.decisions.push(finalize_single_decision(
                        &target,
                        0.0,
                        [0.0; 4],
                        false,
                        0,
                        0,
                        cap,
                        cfg.use_deferral,
                    ));
                    continue;
                }

                let (has_aq7, examined) = lazy_retrieve_offline(
                    i,
                    ws,
                    &d_cfg,
                    &off_regime,
                    arena,
                    &mut ledger.demand,
                )?;
                ledger.demand.postings_examined += examined as u64;
                if examined > 0 || !arena.retrieved.is_empty() {
                    ledger.demand.active_postings_lookups += 1;
                    ledger.demand.fanout_samples.push(examined);
                }
                validate_retrieved_invariants(&target, &arena.retrieved, false)?;

                let read_cnt = arena.retrieved.len() as u16;
                ledger.postings_retained += read_cnt as u64;

                let (g, dz_t, abstained, used) = compute_delta_zero_alloc(
                    &target,
                    &arena.retrieved,
                    &arena.competing_hyps_scratch,
                    has_aq7,
                    &d_cfg.sel_cfg,
                    &off_regime,
                );
                if abstained {
                    ledger.demand.abstained_conflicts += 1;
                }
                if g > 0.0 {
                    ledger.demand.corrections_applied += 1;
                    ledger.demand.witnesses_exercised += used as u64;
                }

                let has_ev = !arena.retrieved.is_empty() && !abstained;
                let dec = if cfg.use_scalar_l4 && gen.enable_l4_interpretation && has_ev {
                    let n_pg = distinct_phys_groups_count_zero_alloc(&arena.retrieved);
                    let sit_h = extract_situational_features_stack(
                        &target,
                        &arena.retrieved,
                        n_pg,
                        &off_telemetry,
                        &off_regime,
                        g,
                        dz_t,
                        abstained,
                    );
                    finalize_scalar_l4_decision(
                        &target,
                        g,
                        dz_t,
                        abstained,
                        read_cnt,
                        used,
                        has_ev,
                        &sit_h,
                        gen,
                        cfg,
                        cap,
                        ledger,
                    )
                } else {
                    finalize_single_decision(
                        &target,
                        g,
                        dz_t,
                        abstained,
                        read_cnt,
                        used,
                        cap,
                        cfg.use_deferral,
                    )
                };
                if dec.frozen_disposition != dec.post_disposition {
                    ledger.demand.dispositions_changed += 1;
                }
                arena.decisions.push(dec);
            }

            ledger.demand.peak_arena_bytes =
                ledger.demand.peak_arena_bytes.max(arena.allocated_bytes());
            ledger.peak_native_scratch_bytes =
                ledger.peak_native_scratch_bytes.max(ledger.allocated_bytes());
            Ok(off_regime)
        }
        ExecutionMode::CausalPrefixOnly => {
            let _unused_global_regime =
                init_causal_interning_and_slabs(ws, &d_cfg, raw_src, arena, &mut ledger.demand)?;

            let num_lower = arena.lower_interner.len();
            ledger.scratch.clear();
            ledger.scratch.lower_counts.resize(num_lower, 0);
            ledger.scratch.prefix_spans.reserve(m);
            ledger.scratch.active_open.reserve(32);

            let mut adm_cnt = 0usize;
            let mut ooo_cnt = 0usize;
            let mut rep_cnt = 0usize;
            let mut last_sb = 0u32;
            let mut sorted_by_start = true;
            let mut last_causal_regime = RegimeModulation::default();

            // Strictly causal left-to-right loop:
            // PREFIX_STATS(0..=i) -> READ(M_{i-1}) -> DECIDE(i) -> WRITE_SLABS(frozen i)
            for i in 0..m {
                let target = arena.candidates[i];
                if !target.admitted_post_bc1() {
                    arena.decisions.push(finalize_single_decision(
                        &target,
                        0.0,
                        [0.0; 4],
                        false,
                        0,
                        0,
                        cap,
                        cfg.use_deferral,
                    ));
                    continue;
                }
                ledger.total_admitted += 1;

                // Strictly prefix-only counters & nesting (j < i only, never inspects j > i!)
                let lid = target.lower_surf_id as usize;
                let prior_same_surf = if lid < ledger.scratch.lower_counts.len() {
                    let prev = ledger.scratch.lower_counts[lid];
                    if prev > 0 {
                        rep_cnt += 1;
                    }
                    ledger.scratch.lower_counts[lid] = prev + 1;
                    prev as usize
                } else {
                    0
                };
                if matches!(
                    target.frozen_disposition,
                    RecognitionDisposition::EntityOutOfOntology
                ) {
                    ooo_cnt += 1;
                }
                adm_cnt += 1;

                let ooo_f = ooo_cnt as f64 / adm_cnt as f64;
                let rep_f = rep_cnt as f64 / adm_cnt as f64;
                let (causal_telemetry, causal_regime) = causal_prefix_regime(ooo_f, rep_f);
                last_causal_regime = causal_regime;

                if target.start_byte < last_sb {
                    sorted_by_start = false;
                }
                last_sb = target.start_byte;

                let mut has_super = false;
                let mut has_sub = false;
                let mut depth = 0u16;
                if sorted_by_start {
                    ledger
                        .scratch
                        .active_open
                        .retain(|&(_, eb)| eb >= target.start_byte);
                    for &(sb_j, eb_j) in &ledger.scratch.active_open {
                        if sb_j == target.start_byte && eb_j == target.end_byte {
                            continue;
                        }
                        if sb_j <= target.start_byte && target.end_byte <= eb_j {
                            has_super = true;
                            depth = depth.saturating_add(1);
                        } else if target.start_byte <= sb_j && eb_j <= target.end_byte {
                            has_sub = true;
                        }
                    }
                } else {
                    for &(sb_j, eb_j) in &ledger.scratch.prefix_spans {
                        if sb_j == target.start_byte && eb_j == target.end_byte {
                            continue;
                        }
                        if sb_j <= target.start_byte && target.end_byte <= eb_j {
                            has_super = true;
                            depth = depth.saturating_add(1);
                        } else if target.start_byte <= sb_j && eb_j <= target.end_byte {
                            has_sub = true;
                        }
                    }
                }

                let bx = extract_cand_base_features_stack(
                    &target,
                    ws.text,
                    total_sents,
                    ExecutionMode::CausalPrefixOnly,
                    ooo_f,
                    rep_f,
                    prior_same_surf,
                    has_super,
                    has_sub,
                    depth,
                    op_feat_counts(op_cands, target.cand_idx),
                );

                let recruit = if run_l3 {
                    let q_u = gen.recruit_utility_dd4.logit_f64(&bx);
                    let est_c = 1.0 + bx[33] * 12.0;
                    q_u - lambda_cost * est_c > 0.0
                } else {
                    true
                };

                if !recruit {
                    ledger.l3_skipped += 1;
                    arena.decisions.push(finalize_single_decision(
                        &target,
                        0.0,
                        [0.0; 4],
                        false,
                        0,
                        0,
                        cap,
                        cfg.use_deferral,
                    ));
                } else {
                    ledger.l3_recruited += 1;
                    ledger.demand.lookup_attempts += 1;

                    if d_cfg.stopping.enable_at2_exact_eligibility
                        && is_guaranteed_zero_delta_at2(&target, &d_cfg.sel_cfg, &causal_regime)
                    {
                        ledger.at2_exits += 1;
                        ledger.demand.at2_exact_eligibility_exits += 1;
                        arena.decisions.push(finalize_single_decision(
                            &target,
                            0.0,
                            [0.0; 4],
                            false,
                            0,
                            0,
                            cap,
                            cfg.use_deferral,
                        ));
                    } else {
                        let (has_aq7, examined) = lazy_retrieve_causal_streaming(
                            i,
                            ws,
                            &d_cfg,
                            arena,
                            &mut ledger.demand,
                        )?;
                        ledger.demand.postings_examined += examined as u64;
                        if examined > 0 || !arena.retrieved.is_empty() {
                            ledger.demand.active_postings_lookups += 1;
                            ledger.demand.fanout_samples.push(examined);
                        }
                        validate_retrieved_invariants(&target, &arena.retrieved, true)?;

                        let read_cnt = arena.retrieved.len() as u16;
                        ledger.postings_retained += read_cnt as u64;

                        let (g, dz_t, abstained, used) = compute_delta_zero_alloc(
                            &target,
                            &arena.retrieved,
                            &arena.competing_hyps_scratch,
                            has_aq7,
                            &d_cfg.sel_cfg,
                            &causal_regime,
                        );
                        if abstained {
                            ledger.demand.abstained_conflicts += 1;
                        }
                        if g > 0.0 {
                            ledger.demand.corrections_applied += 1;
                            ledger.demand.witnesses_exercised += used as u64;
                        }

                        let has_ev = !arena.retrieved.is_empty() && !abstained;
                        let dec = if cfg.use_scalar_l4 && gen.enable_l4_interpretation && has_ev {
                            let n_pg = distinct_phys_groups_count_zero_alloc(&arena.retrieved);
                            let sit_h = extract_situational_features_stack(
                                &target,
                                &arena.retrieved,
                                n_pg,
                                &causal_telemetry,
                                &causal_regime,
                                g,
                                dz_t,
                                abstained,
                            );
                            finalize_scalar_l4_decision(
                                &target,
                                g,
                                dz_t,
                                abstained,
                                read_cnt,
                                used,
                                has_ev,
                                &sit_h,
                                gen,
                                cfg,
                                cap,
                                ledger,
                            )
                        } else {
                            finalize_single_decision(
                                &target,
                                g,
                                dz_t,
                                abstained,
                                read_cnt,
                                used,
                                cap,
                                cfg.use_deferral,
                            )
                        };
                        if dec.frozen_disposition != dec.post_disposition {
                            ledger.demand.dispositions_changed += 1;
                        }
                        arena.decisions.push(dec);
                    }
                }

                // Append span & write witness into slabs/buckets strictly AFTER evaluating i!
                ledger
                    .scratch
                    .prefix_spans
                    .push((target.start_byte, target.end_byte));
                if sorted_by_start {
                    ledger
                        .scratch
                        .active_open
                        .push((target.start_byte, target.end_byte));
                }
                write_candidate_causal_slabs(i, &target, ws, &d_cfg, arena, &mut ledger.demand);
            }

            finalize_causal_ledger_totals(arena, &mut ledger.demand);
            ledger.peak_native_scratch_bytes =
                ledger.peak_native_scratch_bytes.max(ledger.allocated_bytes());
            Ok(last_causal_regime)
        }
    }
}

/// Fallible zero-copy runner on `&OperationalDocument` reusing caller-supplied
/// `arena` and `ledger` across documents (zero `OperationalDocument` clone, zero `Vec<String>`).
pub fn try_run_native_on_op_doc(
    doc: &OperationalDocument,
    cap: &ComposedCapsule,
    gen: &Wm01dLearnedGeneration,
    cfg: NativeConfig,
    arena: &mut DemandScratchArena,
    ledger: &mut NativeArenaLedger,
) -> Result<Vec<(RecognitionDisposition, bool)>, DemandError> {
    let ws = borrow_from_operational_doc(doc, arena)?;
    let _ = execute_native_arena_prepared_with_op_cands(
        &ws,
        Some(&doc.candidates),
        cap,
        gen,
        cfg,
        arena,
        ledger,
    )?;

    let mut out: Vec<(RecognitionDisposition, bool)> = doc
        .candidates
        .iter()
        .map(|c| (c.frozen_disposition, false))
        .collect();
    for d in &arena.decisions {
        let idx = d.cand_idx as usize;
        if idx < out.len() {
            out[idx] = (d.post_disposition, d.g_entity > 0.0);
        }
    }

    arena.reset();
    arena.verify_clean()?;
    Ok(out)
}

/// Convenience wrapper matching D8 `evaluate_doc_closed_loop` return style on `&OperationalDocument`.
pub fn run_native_on_op_doc(
    doc: &OperationalDocument,
    cap: &ComposedCapsule,
    gen: &Wm01dLearnedGeneration,
    cfg: NativeConfig,
    arena: &mut DemandScratchArena,
) -> (Vec<(RecognitionDisposition, bool)>, NativeArenaLedger) {
    let mut ledger = NativeArenaLedger::new();
    let out = try_run_native_on_op_doc(doc, cap, gen, cfg, arena, &mut ledger)
        .expect("run_native_on_op_doc invariant failed");
    (out, ledger)
}

/// Exact parity summary for Stage R1 against D8 reference `evaluate_doc_closed_loop`.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct NativeParityReport {
    pub docs_checked: usize,
    pub candidates_checked: usize,
    pub nr4_disposition_diffs: usize,
    pub nr4_intervened_diffs: usize,
    pub nr4_postings_diffs: usize,
    pub nr7_disposition_diffs: usize,
    pub nr8_zero_evid_diffs: usize,
    pub nr9_disabled_diffs: usize,
    pub arena_bytes_after_warmup: usize,
    pub arena_bytes_peak_after_warmup: usize,
    pub scratch_bytes_after_warmup: usize,
    pub scratch_bytes_peak_after_warmup: usize,
}

/// Verify exact parity (`0` diffs on `NR4`, `NR7`, `NR8`, `NR9`) and zero arena capacity growth
/// across a slice of `OperationalDocument`s (e.g., `DA-CAL (163)`).
pub fn verify_op_doc_parity_against_d8(
    docs: &[OperationalDocument],
    cap: &ComposedCapsule,
    gen: &Wm01dLearnedGeneration,
    mode: ExecutionMode,
) -> Result<NativeParityReport, String> {
    use crate::wm01d_d4_d5::{evaluate_doc_closed_loop, ClosedLoopConfig, L4Mode};

    let d8_cfg = ClosedLoopConfig {
        use_l1_rel: false,
        use_l2_compat: false,
        use_l3_recruit: true,
        l4_mode: L4Mode::ScalarGateInt1,
        exec_mode: mode,
    };
    let cfg_nr4 = NativeConfig::for_arm(NativeArm::Nr4PortWm01dFrozen, mode);
    let cfg_nr7 = NativeConfig::for_arm(NativeArm::Nr7L3PlusScalarL4, mode);
    let cfg_nr8 = NativeConfig::for_arm(NativeArm::Nr8StrictZeroEvidence, mode);
    let cfg_nr9 = NativeConfig::for_arm(NativeArm::Nr9DisabledBase, mode);

    let mut arena = DemandScratchArena::new();
    let mut ledger_nr4 = NativeArenaLedger::new();
    let mut ledger_nr7 = NativeArenaLedger::new();
    let mut ledger_nr8 = NativeArenaLedger::new();
    let mut ledger_nr9 = NativeArenaLedger::new();
    let mut report = NativeParityReport::default();

    for (di, doc) in docs.iter().enumerate() {
        let (ref_disps, ref_postings, _, _) =
            evaluate_doc_closed_loop(doc, gen, cap, d8_cfg, false, None);

        let prev_postings = ledger_nr4.postings_retained;
        let nr4_disps =
            try_run_native_on_op_doc(doc, cap, gen, cfg_nr4, &mut arena, &mut ledger_nr4)
                .map_err(|e| format!("NR4 error on {}: {e}", doc.doc_id))?;
        let nr4_postings = (ledger_nr4.postings_retained - prev_postings) as usize;

        let nr7_disps =
            try_run_native_on_op_doc(doc, cap, gen, cfg_nr7, &mut arena, &mut ledger_nr7)
                .map_err(|e| format!("NR7 error on {}: {e}", doc.doc_id))?;
        let nr8_disps =
            try_run_native_on_op_doc(doc, cap, gen, cfg_nr8, &mut arena, &mut ledger_nr8)
                .map_err(|e| format!("NR8 error on {}: {e}", doc.doc_id))?;
        let nr9_disps =
            try_run_native_on_op_doc(doc, cap, gen, cfg_nr9, &mut arena, &mut ledger_nr9)
                .map_err(|e| format!("NR9 error on {}: {e}", doc.doc_id))?;

        report.docs_checked += 1;
        report.candidates_checked += doc.candidates.len();
        if nr4_postings != ref_postings {
            report.nr4_postings_diffs += 1;
        }
        for (ci, c) in doc.candidates.iter().enumerate() {
            if nr4_disps[ci].0 != ref_disps[ci].0 {
                report.nr4_disposition_diffs += 1;
            }
            if nr4_disps[ci].1 != ref_disps[ci].1 {
                report.nr4_intervened_diffs += 1;
            }
            if nr7_disps[ci].0 != ref_disps[ci].0 {
                report.nr7_disposition_diffs += 1;
            }
            if nr8_disps[ci] != (c.frozen_disposition, false) {
                report.nr8_zero_evid_diffs += 1;
            }
            if nr9_disps[ci] != (c.frozen_disposition, false) {
                report.nr9_disabled_diffs += 1;
            }
        }

        let cur_arena_bytes = arena.allocated_bytes();
        let cur_scratch_bytes = ledger_nr4.allocated_bytes();
        if di == 0 {
            report.arena_bytes_after_warmup = cur_arena_bytes;
            report.scratch_bytes_after_warmup = cur_scratch_bytes;
        }
        report.arena_bytes_peak_after_warmup =
            report.arena_bytes_peak_after_warmup.max(cur_arena_bytes);
        report.scratch_bytes_peak_after_warmup =
            report.scratch_bytes_peak_after_warmup.max(cur_scratch_bytes);
    }

    Ok(report)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::head_abi::HeadSpecificConfig;
    use crate::wm01d_d4_d5::{evaluate_doc_closed_loop, ClosedLoopConfig, L4Mode};
    use crate::wm01d_features::{D_REL_NULL, D_REL_PAIR};
    use crate::wm01d_generation::LinearParamsF32;

    fn make_test_cap() -> ComposedCapsule {
        ComposedCapsule {
            name: "TEST_R1".to_string(),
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

    fn make_test_gen(recruit_bias: f32) -> Wm01dLearnedGeneration {
        let mut recruit_dd4 = LinearParamsF32::empty(D_CAND_BASE);
        for v in &mut recruit_dd4.inv_std {
            *v = 1.0;
        }
        recruit_dd4.bias = recruit_bias;
        recruit_dd4.weights[16] = 1.5; // deferred boost

        let mut gate_e = LinearParamsF32::empty(D_SIT_EVID);
        for v in &mut gate_e.inv_std {
            *v = 1.0;
        }
        gate_e.bias = 0.8;
        gate_e.weights[0] = 0.5;
        gate_e.weights[16] = 0.6;

        let gen = Wm01dLearnedGeneration {
            policy_id: "test_r1_native_v1".to_string(),
            parent_generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            parent_generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
            feature_schema_id: crate::wm01d_features::FEATURE_SCHEMA_ID.to_string(),
            enable_l1_reliability: false,
            enable_l2_compatibility: false,
            enable_l3_recruitment: true,
            enable_l4_interpretation: true,
            rel_e: LinearParamsF32::empty(D_CAND_BASE),
            rel_t: LinearParamsF32::empty(D_CAND_BASE),
            rel_u: LinearParamsF32::empty(D_CAND_BASE),
            compat_pair: LinearParamsF32::empty(D_REL_PAIR),
            compat_null: LinearParamsF32::empty(D_REL_NULL),
            compat_prob_threshold: 0.45,
            recruit_utility_dd4: recruit_dd4.clone(),
            recruit_utility_prop: recruit_dd4,
            recruit_lambda_cost: 0.05,
            interp_gate_e: gate_e,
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
            payload_sha256: "test".to_string(),
        };
        gen.validate().expect("valid test generation");
        gen
    }

    fn mk_op_cand(
        cand_idx: usize,
        text: &str,
        start_byte: u32,
        end_byte: u32,
        tok_start: u32,
        tok_end: u32,
        sentence_id: u32,
        q: f64,
        z_t: [f64; 4],
        r_probs: [f64; 4],
        disp: RecognitionDisposition,
    ) -> OperationalCandidate {
        let mut sorted = r_probs;
        sorted.sort_by(|a, b| b.total_cmp(a));
        let bt_idx = (0..4)
            .max_by(|&a, &b| r_probs[a].total_cmp(&r_probs[b]))
            .unwrap_or(0);
        OperationalCandidate {
            cand_idx,
            start_byte,
            end_byte,
            tok_start,
            tok_end,
            sentence_id,
            paragraph_id: 0,
            section_id: 0,
            surface: text[start_byte as usize..end_byte as usize].to_string(),
            p6_origin_mask: 1,
            p6_pattern_id: 0,
            z_e: 1.5,
            q,
            z_t,
            r_probs,
            z_u: 2.0,
            u: 0.9,
            best_type: EntityClass::from_index(bt_idx),
            best_type_prob: sorted[0],
            second_type_prob: sorted[1],
            admitted_pre_bc1: true,
            bc1_suppressed: false,
            admitted_post_bc1: true,
            frozen_disposition: disp,
            feature_digest_u64: cand_idx as u64 + 1,
            base_feat_count: 8,
            rf3_feat_count: 2,
            rf1_feat_count: 3,
        }
    }

    fn make_test_doc() -> OperationalDocument {
        let text = "Dr. Vance met Acme Corp (AC) in Paris. Vance later thanked Vance and AC.";
        let find = |needle: &str, from: usize| -> (u32, u32) {
            let s = text[from..].find(needle).unwrap() + from;
            (s as u32, (s + needle.len()) as u32)
        };
        let (s0, e0) = find("Dr. Vance", 0);
        let (s1, e1) = find("Vance", 0);
        let (s2, e2) = find("Acme Corp", 0);
        let (s3, e3) = find("AC", 0);
        let (s4, e4) = find("Paris", 0);
        let (s5, e5) = find("Vance", e0 as usize);
        let (s6, e6) = find("Vance", e5 as usize);
        let (s7, e7) = find("AC", e3 as usize);

        let c0 = mk_op_cand(
            0,
            text,
            s0,
            e0,
            0,
            2,
            0,
            0.90,
            [1.6, -0.4, -0.6, -0.6],
            [0.82, 0.08, 0.05, 0.05],
            RecognitionDisposition::EntityTyped(EntityClass::Person),
        );
        let c1 = mk_op_cand(
            1,
            text,
            s1,
            e1,
            1,
            2,
            0,
            0.78,
            [0.2, 0.1, 0.0, -0.3],
            [0.34, 0.30, 0.22, 0.14],
            RecognitionDisposition::EntityTypeUnknown,
        );
        let c2 = mk_op_cand(
            2,
            text,
            s2,
            e2,
            3,
            5,
            0,
            0.88,
            [-0.4, 1.5, -0.5, -0.6],
            [0.08, 0.78, 0.08, 0.06],
            RecognitionDisposition::EntityTyped(EntityClass::Org),
        );
        let c3 = mk_op_cand(
            3,
            text,
            s3,
            e3,
            6,
            7,
            0,
            0.75,
            [0.1, 0.2, 0.0, -0.3],
            [0.30, 0.34, 0.22, 0.14],
            RecognitionDisposition::EntityTypeUnknown,
        );
        let c4 = mk_op_cand(
            4,
            text,
            s4,
            e4,
            8,
            9,
            0,
            0.92,
            [-0.6, -0.5, 1.8, -0.7],
            [0.05, 0.05, 0.85, 0.05],
            RecognitionDisposition::EntityTyped(EntityClass::Place),
        );
        let c5 = mk_op_cand(
            5,
            text,
            s5,
            e5,
            10,
            11,
            1,
            0.76,
            [0.18, 0.12, 0.0, -0.3],
            [0.33, 0.31, 0.22, 0.14],
            RecognitionDisposition::EntityTypeUnknown,
        );
        let c6 = mk_op_cand(
            6,
            text,
            s6,
            e6,
            13,
            14,
            1,
            0.85,
            [1.4, -0.3, -0.5, -0.6],
            [0.78, 0.10, 0.07, 0.05],
            RecognitionDisposition::EntityTyped(EntityClass::Person),
        );
        let c7 = mk_op_cand(
            7,
            text,
            s7,
            e7,
            15,
            16,
            1,
            0.74,
            [0.1, 0.15, 0.05, -0.3],
            [0.30, 0.32, 0.24, 0.14],
            RecognitionDisposition::EntityTypeUnknown,
        );

        OperationalDocument {
            doc_id: "r1_test_doc".to_string(),
            generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
            text: text.to_string(),
            sentence_spans: vec![(0, 38), (39, text.len() as u32)],
            paragraph_spans: vec![(0, text.len() as u32)],
            section_markers: vec![0],
            tokens: Vec::new(),
            candidates: vec![c0, c1, c2, c3, c4, c5, c6, c7],
        }
    }

    #[test]
    fn nr4_exact_parity_with_d8_offline_and_causal() {
        let doc = make_test_doc();
        let cap = make_test_cap();
        let gen = make_test_gen(0.4);

        for mode in [ExecutionMode::OfflineSymmetric, ExecutionMode::CausalPrefixOnly] {
            let report = verify_op_doc_parity_against_d8(
                std::slice::from_ref(&doc),
                &cap,
                &gen,
                mode,
            )
            .expect("parity check succeeds");
            assert_eq!(report.nr4_disposition_diffs, 0, "mode={:?}", mode);
            assert_eq!(report.nr4_intervened_diffs, 0, "mode={:?}", mode);
            assert_eq!(report.nr4_postings_diffs, 0, "mode={:?}", mode);
            assert_eq!(report.nr7_disposition_diffs, 0, "mode={:?}", mode);
            assert_eq!(report.nr8_zero_evid_diffs, 0, "mode={:?}", mode);
            assert_eq!(report.nr9_disabled_diffs, 0, "mode={:?}", mode);

            // Also verify direct D8 call matches NR4
            let d8_cfg = ClosedLoopConfig {
                use_l1_rel: false,
                use_l2_compat: false,
                use_l3_recruit: true,
                l4_mode: L4Mode::ScalarGateInt1,
                exec_mode: mode,
            };
            let (d8_disps, _, _, _) =
                evaluate_doc_closed_loop(&doc, &gen, &cap, d8_cfg, false, None);
            let mut arena = DemandScratchArena::new();
            let (nr4_disps, _) = run_native_on_op_doc(
                &doc,
                &cap,
                &gen,
                NativeConfig::for_arm(NativeArm::Nr4PortWm01dFrozen, mode),
                &mut arena,
            );
            assert_eq!(nr4_disps, d8_disps);
        }
    }

    #[test]
    fn causal_mode_has_zero_future_candidate_leakage() {
        let doc = make_test_doc();
        let mut mutated_future = doc.clone();
        // Flip future candidate c6 (last person mention) to Org and raise its confidence;
        // causal predictions for all earlier candidates 0..6 MUST remain 100% unchanged!
        mutated_future.candidates[6].frozen_disposition =
            RecognitionDisposition::EntityTyped(EntityClass::Org);
        mutated_future.candidates[6].best_type = EntityClass::Org;
        mutated_future.candidates[6].best_type_prob = 0.99;

        let cap = make_test_cap();
        let gen = make_test_gen(0.4);
        let mut arena = DemandScratchArena::new();

        for arm in [
            NativeArm::Nr3CausalPrefixDd4,
            NativeArm::Nr4PortWm01dFrozen,
            NativeArm::Nr7L3PlusScalarL4,
        ] {
            let cfg = NativeConfig::for_arm(arm, ExecutionMode::CausalPrefixOnly);
            let (orig, _) = run_native_on_op_doc(&doc, &cap, &gen, cfg, &mut arena);
            let (fut, _) = run_native_on_op_doc(&mutated_future, &cap, &gen, cfg, &mut arena);
            assert_eq!(
                &orig[..6],
                &fut[..6],
                "future candidate leaked into prefix on arm {}",
                arm.as_str()
            );
        }
    }

    #[test]
    fn all_arms_and_arena_reuse_zero_capacity_growth() {
        let doc = make_test_doc();
        let cap = make_test_cap();
        let gen = make_test_gen(0.4);
        let mut arena = DemandScratchArena::new();
        let mut ledger = NativeArenaLedger::new();

        // Warmup across all arms
        for arm in NativeArm::ALL {
            let cfg = NativeConfig::for_arm(arm, ExecutionMode::OfflineSymmetric);
            let _ = try_run_native_on_op_doc(&doc, &cap, &gen, cfg, &mut arena, &mut ledger)
                .expect("arm executes cleanly");
        }
        let warm_arena_bytes = arena.allocated_bytes();
        let warm_scratch_bytes = ledger.allocated_bytes();

        // Repeated reuse on identical-capacity docs must produce zero capacity growth
        let cfg_nr4 = NativeConfig::for_arm(NativeArm::Nr4PortWm01dFrozen, ExecutionMode::OfflineSymmetric);
        for _ in 0..16 {
            ledger.reset();
            let _ = try_run_native_on_op_doc(&doc, &cap, &gen, cfg_nr4, &mut arena, &mut ledger)
                .expect("reuse executes cleanly");
            assert_eq!(arena.allocated_bytes(), warm_arena_bytes);
            assert_eq!(ledger.allocated_bytes(), warm_scratch_bytes);
        }
    }
}

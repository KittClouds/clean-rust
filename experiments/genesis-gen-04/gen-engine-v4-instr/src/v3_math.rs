//! GEN-V3-MATH-00 — "The Three Laws of Computational Retrieval" (GEN Engineering Flight 02).
//!
//! A separately callable, default-off research descendant of GEN-ACQ v02. It never alters the
//! six frozen profiles or GEN-ACQ v01 / v01.1 / v02: the runtime enters the V3 branch only when
//! a `V3Config` is supplied via `GenEngine::build_v3`.
//!
//! * Law I — continuous accessibility: `S_gamma = L * (gamma + (1 - gamma) * C_vis^2)` over a
//!   common eligible inventory (v02 Tier-1 eligibility UNION v02 Tier-2 eligibility).
//! * Law II — structural discrimination: acquisition capacity `K_A` (historical pool cap),
//!   structural scoring depth `K_R` (candidates entering positional coherence), delivery
//!   capacity `K_D` (menu / item budget) are separate quantities.
//! * Bounded scores — `L_hat = L / B(q)`, `S_hat = S_final / S_max(q)`; diagnostic, not calibrated.
//! * Law III — marginal evidence utility and a relative-score ratio comparator over the M01.3
//!   menu, followed by the unchanged physical packer.
//!
//! All quantities here are exploratory engineering constants, not established optima.

use crate::acq_v01::AcqV01Config;
use crate::engine::VariantConfig;

/// Fixed exploratory continuous-accessibility constant (not an optimum).
pub const GAMMA: f32 = 0.25;
/// Ratio comparator: rank 1 is retained only when its bounded score reaches this floor.
pub const RATIO_FIRST_MIN: f64 = 0.08;
/// Ratio comparator: stop at the first `S_hat(d_i) / S_hat(d_1)` below this value.
pub const RATIO_MIN: f64 = 0.35;
/// Documented floating-point tolerance for bound checks (relative to 1.0).
pub const BOUND_TOLERANCE: f64 = 1e-5;
/// Maximum adaptively selected items tracked on the stack.
pub const MAX_SELECTED: usize = 64;

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum V3Admission {
    /// v02 tier-prioritized ordering: `(tier, L * C^p, doc)`.
    Tiered,
    /// Smooth law over the common eligible inventory: `(L * (gamma + (1-gamma) C^2), doc)`.
    Continuous { gamma: f32 },
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct UtilityParams {
    pub a: f64,
    pub b: f64,
    pub c: f64,
    pub eta: f64,
    pub tau_stop: f64,
}

pub const UTILITY_V01: UtilityParams = UtilityParams {
    a: 0.60,
    b: 0.40,
    c: 0.25,
    eta: 0.10,
    tau_stop: 0.12,
};

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum V3Delivery {
    /// Existing M01.3 menu + unchanged direct packer.
    Original,
    /// Relative-score cutoff over the menu, then the unchanged packer.
    Ratio { first_min: f64, ratio_min: f64 },
    /// Greedy marginal utility over the menu, then the unchanged packer.
    MarginalUtility(UtilityParams),
    /// GEN-V3-MATH-01 (Flight 03): the same greedy utility with a selectable relevance term
    /// and a switchable redundancy penalty; records per-step components and final state.
    WitnessUtility {
        params: UtilityParams,
        relevance: RelevanceMode,
        redundancy: bool,
    },
}

/// Relevance term of the Flight-03 witness-utility arms.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum RelevanceMode {
    /// `S_hat = S_final / S_max(q)` (Flight 02 bounded score).
    Bounded,
    /// `r(d) = S(d) / max_{j in menu} S(j)` over finite positive structural scores. Not a
    /// probability or answerability estimate; no absolute entry threshold.
    Relative,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct V3Config {
    pub label: &'static str,
    /// The GEN-ACQ v02 lexical machinery (groups, VisibleOnly weights, M04.2b, whole-identifier
    /// transport, v02 Tier-2 eligibility parameters).
    pub acq: AcqV01Config,
    pub admission: V3Admission,
    /// `K_R`: number of candidates entering full structural (positional-coherence) scoring.
    pub structural_depth: usize,
    pub delivery: V3Delivery,
    /// GEN-V3-ENTROPY-00 (Flight 04) arm; `None` for every Flight 02/03 profile.
    pub entropy: Option<crate::entropy_math::EntropyArm>,
    /// V4-02D (isolated tree only): effective depth max(K_R, min(K1, 24)) when true. Default false.
    pub tier1_protect: bool,
}

impl V3Config {
    const fn arm(
        label: &'static str,
        admission: V3Admission,
        k_r: usize,
        delivery: V3Delivery,
    ) -> Self {
        Self {
            label,
            acq: AcqV01Config::gen_acq_v02(),
            admission,
            structural_depth: k_r,
            delivery,
            entropy: None,
            tier1_protect: false,
        }
    }
    /// V4-02D arm D2: V3-A with dynamic Tier-1 protection, K_R_eff = max(K_R, min(K1, 24)).
    pub const fn v4_d2() -> Self {
        let mut c = Self::v3_a();
        c.label = "V4-D2";
        c.tier1_protect = true;
        c
    }
    pub const fn v3_0() -> Self {
        Self::arm("V3-0", V3Admission::Tiered, 10, V3Delivery::Original)
    }
    pub const fn v3_a() -> Self {
        Self::arm(
            "V3-A",
            V3Admission::Continuous { gamma: GAMMA },
            10,
            V3Delivery::Original,
        )
    }
    pub const fn v3_b() -> Self {
        Self::arm("V3-B", V3Admission::Tiered, 24, V3Delivery::Original)
    }
    pub const fn v3_ab() -> Self {
        Self::arm(
            "V3-AB",
            V3Admission::Continuous { gamma: GAMMA },
            24,
            V3Delivery::Original,
        )
    }
    pub const fn v3_ab_ratio() -> Self {
        Self::arm(
            "V3-AB-Ratio",
            V3Admission::Continuous { gamma: GAMMA },
            24,
            V3Delivery::Ratio {
                first_min: RATIO_FIRST_MIN,
                ratio_min: RATIO_MIN,
            },
        )
    }
    pub const fn v3_abc() -> Self {
        Self::arm(
            "V3-ABC",
            V3Admission::Continuous { gamma: GAMMA },
            24,
            V3Delivery::MarginalUtility(UTILITY_V01),
        )
    }
    const fn witness(label: &'static str, relevance: RelevanceMode, redundancy: bool) -> Self {
        Self::arm(
            label,
            V3Admission::Continuous { gamma: GAMMA },
            24,
            V3Delivery::WitnessUtility {
                params: UTILITY_V01,
                relevance,
                redundancy,
            },
        )
    }
    /// V3-ABC re-expressed through the Flight-03 witness-utility path; must equal V3-ABC.
    pub const fn v3_abc_wu() -> Self {
        Self::witness("V3-ABC-WU", RelevanceMode::Bounded, true)
    }
    pub const fn v3_abc_r() -> Self {
        Self::witness("V3-ABC-R", RelevanceMode::Relative, true)
    }
    pub const fn v3_abc_n() -> Self {
        Self::witness("V3-ABC-N", RelevanceMode::Bounded, false)
    }
    pub const fn v3_abc_rn() -> Self {
        Self::witness("V3-ABC-RN", RelevanceMode::Relative, false)
    }
    /// Flight 04 arm over the frozen V3-AB parent (continuous gamma 0.25, K_R 24, fixed delivery).
    pub const fn entropy_arm(label: &'static str, arm: crate::entropy_math::EntropyArm) -> Self {
        let mut c = Self::v3_ab();
        c.label = label;
        c.entropy = Some(arm);
        c
    }
    pub const fn matrix() -> [Self; 6] {
        [
            Self::v3_0(),
            Self::v3_a(),
            Self::v3_b(),
            Self::v3_ab(),
            Self::v3_ab_ratio(),
            Self::v3_abc(),
        ]
    }
    pub fn validate(&self) -> Result<(), &'static str> {
        self.acq.validate()?;
        if self.structural_depth == 0 {
            return Err("structural depth K_R must be positive");
        }
        if self.acq.tier2.is_none() {
            return Err("V3 eligibility needs the v02 Tier-2 eligibility parameters");
        }
        if let V3Admission::Continuous { gamma } = self.admission {
            if !(0.0..=1.0).contains(&gamma) {
                return Err("gamma must lie in [0, 1]");
            }
        }
        Ok(())
    }
}

/// Why adaptive delivery stopped (or `NotAdaptive` for the original packer).
#[repr(u8)]
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub enum StopReason {
    #[default]
    NotAdaptive = 0,
    EmptyMenu = 1,
    InvalidDenominator = 2,
    FirstBelowFloor = 3,
    RatioCut = 4,
    MenuExhausted = 5,
    Threshold = 6,
    BudgetInfeasible = 7,
    ItemLimit = 8,
}

/// Compact per-query V3 observation summary (stack / caller-owned; separate from the 512-byte
/// `StageTelemetry`).
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct V3DiagnosticSummary {
    pub touched: u32,
    pub visible_groups: u32,
    pub zero_visible: bool,
    /// Common eligible inventory (v02 Tier-1 OR v02 Tier-2 eligibility).
    pub eligible: u32,
    pub eligible_tier1: u32,
    pub eligible_tier2: u32,
    /// After the acquisition capacity `K_A`.
    pub admitted: u32,
    /// After the structural depth `K_R` (entering positional coherence).
    pub structurally_scored: u32,
    /// Scored pool after temporal / validity filters.
    pub pool: u32,
    pub truncated_by_ka: u32,
    pub truncated_by_kr: u32,
    /// Candidates whose rank changed between pre-structural and final ordering.
    pub rank_changes: u32,
    /// Pairwise order inversions introduced by structural scoring.
    pub inversion_pairs: u32,
    pub lexical_bound: f64,
    pub score_bound: f64,
    pub lexical_ratio_max: f64,
    pub score_hat_min: f64,
    pub score_hat_max: f64,
    pub bound_violations: u32,
    pub menu: u32,
    pub selected: u32,
    pub delivered: u32,
    pub selected_undelivered: u32,
    pub coverage_menu: f64,
    pub coverage_selected: f64,
    pub coverage_delivered: f64,
    pub utility_evaluations: u32,
    pub infeasible_skips: u32,
    pub redundancy_sum: f64,
    pub cost_sum: f64,
    pub last_utility: f64,
    pub stop_reason: StopReason,
}

/// Continuous accessibility factor `gamma + (1 - gamma) * C^2`, with `C` clamped to `[0, 1]`.
#[inline]
pub fn continuous_factor(gamma: f32, coverage: f32) -> f32 {
    let c = coverage.clamp(0.0, 1.0);
    gamma + (1.0 - gamma) * c * c
}

/// Upper bound on the positional-coherence multiplier `(1 + coh)` of the active implementation
/// (`direct_runtime::search_into_impl`):
/// `coh = f_cov * (w_prox*prox + w_ord*ord + w_phr*phr + w_seg*seg)` with `f_cov, prox, phr,
/// seg` in `[0, 1]`, and `ord` in `[0, 1]` or replaced by the M05.2 bonus (`m05_voice_order_bonus`
/// or 0.5). Negative weights cannot raise the bound and are treated as zero.
pub fn coherence_multiplier_bound(cfg: &VariantConfig) -> f64 {
    let ord_max = if cfg.m05_passive_max_window.is_some() {
        f64::from(cfg.m05_voice_order_bonus).max(1.0).max(0.5)
    } else {
        1.0
    };
    1.0 + f64::from(cfg.proximity_weight.max(0.0))
        + f64::from(cfg.order_weight.max(0.0)) * ord_max
        + f64::from(cfg.phrase_weight.max(0.0))
        + f64::from(cfg.segment_weight.max(0.0))
}

/// Upper bound on the post-coherence multiplicative adjustments (M06 soft floor 0.05, text
/// stale factor). Hard filters remove candidates and cannot raise scores.
pub fn adjustment_multiplier_bound(cfg: &VariantConfig) -> f64 {
    let stale = cfg
        .m06_text_stale_factor
        .map_or(1.0, |f| f64::from(f).max(1.0));
    stale.max(1.0)
}

/// Weighted lexical set coverage `F(A) = sum_g w_g max_{d in A} q*_g(d) / sum_g w_g` from the
/// running per-group maxima `cur`. `F(empty) = 0` when `cur` is all zero.
pub fn weighted_coverage(weights: &[f32], cur: &[f32]) -> f64 {
    let total: f64 = weights.iter().map(|&w| f64::from(w.max(0.0))).sum();
    if total <= 0.0 {
        return 0.0;
    }
    let got: f64 = weights
        .iter()
        .zip(cur)
        .map(|(&w, &c)| f64::from(w.max(0.0)) * f64::from(c.clamp(0.0, 1.0)))
        .sum();
    got / total
}

/// `Delta F(d | A)` for a candidate with per-group qualities `cand`.
pub fn marginal_coverage(weights: &[f32], cur: &[f32], cand: &[f32]) -> f64 {
    let total: f64 = weights.iter().map(|&w| f64::from(w.max(0.0))).sum();
    if total <= 0.0 {
        return 0.0;
    }
    let gain: f64 = weights
        .iter()
        .zip(cur.iter().zip(cand))
        .map(|(&w, (&c, &x))| {
            f64::from(w.max(0.0))
                * (f64::from(x.clamp(0.0, 1.0)) - f64::from(c.clamp(0.0, 1.0))).max(0.0)
        })
        .sum();
    gain / total
}

/// Weighted Jaccard overlap of two matched-concept-group sets (bit masks over groups):
/// `sum_{g in A and B} w_g / sum_{g in A or B} w_g`; zero for a zero-weight union.
pub fn weighted_jaccard(weights: &[f32], a: u128, b: u128) -> f64 {
    let mut inter = 0.0_f64;
    let mut union = 0.0_f64;
    for (g, &w) in weights.iter().enumerate().take(128) {
        let w = f64::from(w.max(0.0));
        let bit = 1_u128 << g;
        if (a | b) & bit != 0 {
            union += w;
            if a & b & bit != 0 {
                inter += w;
            }
        }
    }
    if union <= 0.0 {
        0.0
    } else {
        inter / union
    }
}

/// `Delta U = a S_hat + b Delta F - c R - eta Cost`.
#[inline]
pub fn marginal_utility(
    p: &UtilityParams,
    s_hat: f64,
    delta_f: f64,
    redundancy: f64,
    cost: f64,
) -> f64 {
    p.a * s_hat + p.b * delta_f - p.c * redundancy - p.eta * cost
}

/// Normalized physical cost: mean of the measured normalized dimensions (bytes always; tokens
/// only when the instrument supplies a token budget). Never manufactures a token measurement.
#[inline]
pub fn normalized_cost(
    bytes: usize,
    byte_budget: usize,
    tokens: usize,
    token_budget: Option<usize>,
) -> f64 {
    let b = bytes as f64 / byte_budget.max(1) as f64;
    match token_budget {
        Some(tb) => 0.5 * (b + tokens as f64 / tb.max(1) as f64),
        None => b,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn coverage_and_marginal_coverage_are_consistent() {
        let w = [1.0, 2.0, 1.0];
        let mut cur = [0.0_f32; 3];
        assert_eq!(weighted_coverage(&w, &cur), 0.0, "F(empty) = 0");
        let d1 = [1.0, 0.0, 0.0];
        let gain = marginal_coverage(&w, &cur, &d1);
        assert!((gain - 0.25).abs() < 1e-12);
        cur[0] = 1.0;
        assert!((weighted_coverage(&w, &cur) - 0.25).abs() < 1e-12);
        assert_eq!(
            marginal_coverage(&w, &cur, &d1),
            0.0,
            "repeated coverage adds nothing"
        );
        assert_eq!(weighted_coverage(&[0.0, 0.0], &[1.0, 1.0]), 0.0);
    }

    #[test]
    fn weighted_jaccard_bounds_and_zero_union() {
        let w = [1.0, 1.0, 2.0];
        assert_eq!(weighted_jaccard(&w, 0, 0), 0.0);
        assert_eq!(weighted_jaccard(&w, 0b011, 0b011), 1.0);
        assert!((weighted_jaccard(&w, 0b001, 0b101) - 1.0 / 3.0).abs() < 1e-12);
        assert_eq!(weighted_jaccard(&[0.0, 0.0], 0b11, 0b11), 0.0);
    }

    #[test]
    fn continuous_factor_spans_gamma_to_one() {
        assert_eq!(continuous_factor(0.25, 0.0), 0.25);
        assert_eq!(continuous_factor(0.25, 1.0), 1.0);
        assert_eq!(continuous_factor(0.25, 2.0), 1.0, "coverage clamped");
        assert!(continuous_factor(0.25, 0.5) > 0.25);
    }

    #[test]
    fn cost_uses_only_measured_dimensions() {
        assert_eq!(normalized_cost(100, 1000, 0, None), 0.1);
        assert_eq!(normalized_cost(100, 1000, 50, Some(100)), 0.3);
    }

    #[test]
    fn coherence_bound_covers_frozen_gen_profile() {
        let cfg = crate::profile::FrozenProfile::Gen.config();
        // 1 + 0.35 + 0.15 * max(1, 0.85) + 0.30 + 0.20 = 2.0
        assert!((coherence_multiplier_bound(&cfg) - 2.0).abs() < 1e-6);
        assert!(adjustment_multiplier_bound(&cfg) >= 1.0);
    }

    #[test]
    fn matrix_arms_validate() {
        for arm in V3Config::matrix() {
            assert!(arm.validate().is_ok(), "{}", arm.label);
        }
    }
}

// ---------------------------------------------------------------------------------------------
// GEN-V3-MATH-01 (Flight 03) observation types
// ---------------------------------------------------------------------------------------------

/// Components of one adaptive selection step (caller-visible copy of resident scratch).
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct SelectionStep {
    pub ext_id: u64,
    pub relevance: f64,
    pub bounded_score: f64,
    pub delta_f: f64,
    pub redundancy: f64,
    pub cost: f64,
    pub utility: f64,
}

/// Why a candidate (typically a required witness) was not delivered by witness-utility delivery.
#[repr(u8)]
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub enum MissReason {
    #[default]
    NotEvaluated = 0,
    Delivered = 1,
    AbsentFromMenu = 2,
    ResourceInfeasible = 3,
    RedundancyPenalty = 4,
    CoverageSaturation = 5,
    InsufficientRelevance = 6,
    UtilityThreshold = 7,
    ItemLimit = 8,
    PhysicalPackingLoss = 9,
    NoValidRelevanceDenominator = 10,
}

/// Utility components of a candidate evaluated against the FINAL selected set.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct UtilityBreakdown {
    pub ext_id: u64,
    pub in_menu: bool,
    pub selected: bool,
    pub delivered: bool,
    pub feasible: bool,
    pub relevance: f64,
    pub bounded_score: f64,
    pub delta_f: f64,
    pub redundancy: f64,
    pub cost: f64,
    pub utility: f64,
    pub reason: MissReason,
}

/// Deterministic miss classification for an unselected, in-menu candidate, evaluated against the
/// final selected set. Order: infeasible; item limit; redundancy (would pass with R = 0);
/// coverage saturation (no marginal coverage left); insufficient relevance (relevance term alone
/// below tau while coverage gain is positive); otherwise the utility threshold.
pub fn classify_unselected(
    p: &UtilityParams,
    feasible: bool,
    item_limit_hit: bool,
    relevance: f64,
    delta_f: f64,
    redundancy: f64,
    utility: f64,
) -> MissReason {
    if !feasible {
        MissReason::ResourceInfeasible
    } else if item_limit_hit {
        MissReason::ItemLimit
    } else if redundancy > 0.0 && utility < p.tau_stop && utility + p.c * redundancy >= p.tau_stop {
        MissReason::RedundancyPenalty
    } else if delta_f <= 1e-12 {
        MissReason::CoverageSaturation
    } else if p.a * relevance < p.tau_stop {
        MissReason::InsufficientRelevance
    } else {
        MissReason::UtilityThreshold
    }
}

/// Faithful replay of M01.3 menu selection (`direct_runtime::select_menu_from_scored`) over
/// supplied candidates `(external id, raw structural score, per-group winner strengths)`.
/// `norm` overrides the normalization context `(max_v2, m_pool)`; `None` derives it from the
/// supplied candidates exactly as the engine does. Returns the menu and the context used.
/// External-id order equals the engine's internal tie-break order (documents sorted by id).
pub fn m013_replay(
    lambda: f64,
    cands: &[(u64, f64, Vec<f32>)],
    group_count: usize,
    top_k: usize,
    norm: Option<(f64, f64)>,
) -> (Vec<u64>, (f64, f64)) {
    let eps = 1e-9_f64;
    let (max_v2, m_pool) = norm.unwrap_or_else(|| {
        let max_v2 = cands.iter().map(|x| x.1).fold(0.0_f64, f64::max);
        let mut pool_max = vec![0.0_f32; group_count];
        for (_, _, g) in cands {
            for (k, &v) in g.iter().enumerate().take(group_count) {
                if v > pool_max[k] {
                    pool_max[k] = v;
                }
            }
        }
        (max_v2, pool_max.iter().map(|&x| f64::from(x)).sum())
    });
    let mut cur = vec![0.0_f32; group_count];
    let mut remaining: Vec<usize> = (0..cands.len()).collect();
    let mut menu = Vec::new();
    while menu.len() < top_k && !remaining.is_empty() {
        let mut best_i = 0;
        let (mut best_obj, mut best_v2, mut best_doc) =
            (f64::NEG_INFINITY, f64::NEG_INFINITY, u64::MAX);
        for (i, &ci) in remaining.iter().enumerate() {
            let (doc, sc, g) = (cands[ci].0, cands[ci].1, &cands[ci].2);
            let v2 = if max_v2 <= eps {
                0.0
            } else {
                sc / (max_v2 + eps)
            };
            let marg = if m_pool <= eps {
                0.0
            } else {
                let mut sum = 0.0_f64;
                for k in 0..group_count {
                    sum += f64::from((g[k] - cur[k]).max(0.0));
                }
                sum / m_pool
            };
            let obj = (1.0 - lambda) * v2 + lambda * marg;
            let cmp = obj
                .total_cmp(&best_obj)
                .then_with(|| sc.total_cmp(&best_v2))
                .then_with(|| best_doc.cmp(&doc));
            if cmp == std::cmp::Ordering::Greater {
                best_i = i;
                best_obj = obj;
                best_v2 = sc;
                best_doc = doc;
            }
        }
        let ci = remaining.swap_remove(best_i);
        for k in 0..group_count {
            if cands[ci].2[k] > cur[k] {
                cur[k] = cands[ci].2[k];
            }
        }
        menu.push(cands[ci].0);
    }
    (menu, (max_v2, m_pool))
}

/// M01.3 objective of one candidate against an empty menu under a normalization context.
pub fn m013_initial_objective(lambda: f64, score: f64, strengths: &[f32], norm: (f64, f64)) -> f64 {
    let eps = 1e-9_f64;
    let v2 = if norm.0 <= eps {
        0.0
    } else {
        score / (norm.0 + eps)
    };
    let marg = if norm.1 <= eps {
        0.0
    } else {
        strengths
            .iter()
            .map(|&x| f64::from(x.max(0.0)))
            .sum::<f64>()
            / norm.1
    };
    (1.0 - lambda) * v2 + lambda * marg
}

#[cfg(test)]
mod flight03_tests {
    use super::*;

    #[test]
    fn classify_unselected_order_is_deterministic() {
        let p = UTILITY_V01;
        assert_eq!(
            classify_unselected(&p, false, false, 1.0, 1.0, 0.0, 0.0),
            MissReason::ResourceInfeasible
        );
        assert_eq!(
            classify_unselected(&p, true, false, 0.2, 0.1, 0.4, 0.05),
            MissReason::RedundancyPenalty
        );
        assert_eq!(
            classify_unselected(&p, true, false, 0.1, 0.0, 0.0, 0.06),
            MissReason::CoverageSaturation
        );
        assert_eq!(
            classify_unselected(&p, true, false, 0.1, 0.05, 0.0, 0.08),
            MissReason::InsufficientRelevance
        );
    }

    #[test]
    fn m013_replay_respects_override_and_capacity() {
        let c = vec![
            (1, 2.0, vec![1.0, 0.0]),
            (2, 1.0, vec![0.0, 1.0]),
            (3, 0.5, vec![1.0, 0.0]),
        ];
        let (menu, norm) = m013_replay(0.25, &c, 2, 2, None);
        assert_eq!(norm, (2.0, 2.0));
        assert_eq!(menu.len(), 2);
        let (all, _) = m013_replay(0.25, &c, 2, 3, Some((10.0, 10.0)));
        assert_eq!(
            all.len(),
            3,
            "a menu that fits every candidate is normalization-independent as a set"
        );
    }

    #[test]
    fn flight03_arms_validate() {
        for arm in [
            V3Config::v3_abc_wu(),
            V3Config::v3_abc_r(),
            V3Config::v3_abc_n(),
            V3Config::v3_abc_rn(),
        ] {
            assert!(arm.validate().is_ok(), "{}", arm.label);
        }
    }
}

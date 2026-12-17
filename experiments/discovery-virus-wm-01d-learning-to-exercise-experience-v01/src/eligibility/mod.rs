//! B3 & B3-B: Selective situational interpretation (SP0-SP7), contradiction handling,
//! zero-evidence invariant, anti-self-reinforcing constraints, and exact BC1/U4/deferral preservation.
//!
//! HARD DATA-TYPE FIREWALL:
//! Accepts ONLY `OperationalCandidate`, `WitnessReadBundle`, `RegimeModulation`, and frozen `ComposedCapsule`
//! parameters. Zero gold spans, gold labels, coref chains, or source-family fields.

use crate::acquisition::{AcquisitionRule, OperationalCandidate};
use crate::corpus_synth::EntityClass;
use crate::exact_register::{BindingHypothesis, RetrievedWitness, WitnessReadBundle};
use crate::head_abi::ComposedCapsule;
use crate::kernel_m2::{stable_log_softmax_4, stable_sigmoid, RecognitionDisposition};
use crate::regime::RegimeModulation;

/// Stage B3 selective correction policies (`SP0..SP7`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum SelectivePolicy {
    /// Disabled (`g_entity = 0`, `Delta = 0`): bit-for-bit parity with `DVRVGEN2`.
    Sp0None,
    /// Naive nearest eligible witness baseline.
    Sp1NaiveNearest,
    /// Single strongest witness `argmax_w (c_w * r_tw)`.
    Sp2Strongest,
    /// Confidence-weighted aggregation across up to `k_read` witnesses.
    Sp3ConfidenceWeighted,
    /// Competing-binding abstention (abstains on `DR6`/`AQ7` or multi-class conflict).
    Sp4CompetingAbstention,
    /// Bounded multi-witness agreement (`>= 2` agreeing witnesses or 1 high-reliability exact/alias).
    Sp5MultiWitnessAgreement,
    /// Explicit contradictory-evidence correction (corrects mistyped low/mid-confidence targets too).
    Sp6ContradictoryCorrection,
    /// Selective preservation of frozen confident decisions & OOO, intervening on deferred/uncertain spans.
    Sp7SelectivePreservation,
}

impl SelectivePolicy {
    pub const ALL: [Self; 8] = [
        Self::Sp0None,
        Self::Sp1NaiveNearest,
        Self::Sp2Strongest,
        Self::Sp3ConfidenceWeighted,
        Self::Sp4CompetingAbstention,
        Self::Sp5MultiWitnessAgreement,
        Self::Sp6ContradictoryCorrection,
        Self::Sp7SelectivePreservation,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Sp0None => "SP0_NONE",
            Self::Sp1NaiveNearest => "SP1_NAIVE_NEAREST",
            Self::Sp2Strongest => "SP2_STRONGEST",
            Self::Sp3ConfidenceWeighted => "SP3_CONFIDENCE_WEIGHTED",
            Self::Sp4CompetingAbstention => "SP4_COMPETING_ABSTENTION",
            Self::Sp5MultiWitnessAgreement => "SP5_MULTI_WITNESS_AGREEMENT",
            Self::Sp6ContradictoryCorrection => "SP6_CONTRADICTORY_CORRECTION",
            Self::Sp7SelectivePreservation => "SP7_SELECTIVE_PRESERVATION",
        }
    }
}

/// Separate operational factor scores for a `(target, witness)` pair.
/// Explicitly NOT claimed to be calibrated probabilities or a valid probability product.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct WitnessFactorScores {
    /// Witness frozen reliability score in `[0.0, 1.0]`.
    pub c_w: f64,
    /// Relationship strength * recency factor in `[0.0, 1.0]`.
    pub r_tw: f64,
    /// Target situational vulnerability/need score in `[0.0, 1.0]`.
    pub i_tw: f64,
    /// Witness-target agreement/conflict diagnostic in `[-1.0, 1.0]`.
    pub a_tw: f64,
}

/// Hyperparameters for selective situational correction (frozen prospectively before `DA-SELECT`).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct EligibilityConfig {
    pub policy: SelectivePolicy,
    /// Logit injection magnitude on conditional typing head `z_t`.
    pub alpha_type: f64,
    /// Optional bounded logit shift on admission head `z_e` (0.0 for typing-only policies).
    pub alpha_exist: f64,
    /// Minimum `c_w * r_tw` required for `SP2` strongest-witness acceptance.
    pub theta_strong: f64,
    /// Runner-up class ratio above which witnesses are flagged as conflicting (`SP4..SP7`).
    pub conflict_ratio: f64,
    /// Minimum agreeing independent witnesses for `SP5` multi-witness branch.
    pub min_agree_witnesses: usize,
    /// High-reliability floor allowing a single exact/alias witness under `SP5`/`SP7`.
    pub single_reliable_floor: f64,
    /// Frozen `best_tp` floor above which `SP7` preserves the frozen decision.
    pub preserve_tp_floor: f64,
    /// Frozen `p1 - p2` margin floor above which `SP7` preserves the frozen decision.
    pub preserve_margin_floor: f64,
    /// Cap on `best_tp` for contradictory override (`SP6` or `SP7` override mode).
    pub override_tp_cap: f64,
    /// Allow `SP7` to also override contradicted mid-confidence frozen `EntityTyped` decisions.
    pub enable_contradictory_override: bool,
    /// Allow bounded admission rescue for P6 spans below `tau_exist` (`alpha_exist > 0`).
    pub enable_admission_rescue: bool,
    /// Minimum frozen `q` required to consider admission rescue.
    pub rescue_q_min: f64,
    /// Allow overriding `EntityOutOfOntology` (`u < tau_u`)? Default `false` to preserve OOO!
    pub allow_ooo_override: bool,
}

impl EligibilityConfig {
    pub fn default_for(policy: SelectivePolicy) -> Self {
        Self {
            policy,
            alpha_type: 2.50,
            alpha_exist: 0.0,
            theta_strong: 0.45,
            conflict_ratio: 0.42,
            min_agree_witnesses: 2,
            single_reliable_floor: 0.60,
            preserve_tp_floor: 0.68,
            preserve_margin_floor: 0.35,
            override_tp_cap: 0.72,
            enable_contradictory_override: matches!(policy, SelectivePolicy::Sp6ContradictoryCorrection),
            enable_admission_rescue: false,
            rescue_q_min: 0.12,
            allow_ooo_override: false,
        }
    }

    pub fn with_admission_rescue(mut self, alpha_exist: f64, rescue_q_min: f64) -> Self {
        self.enable_admission_rescue = alpha_exist > 0.0;
        self.alpha_exist = alpha_exist;
        self.rescue_q_min = rescue_q_min;
        self
    }
}

/// Zero-evidence-invariant situational correction delta for a single candidate.
#[derive(Clone, Debug, PartialEq)]
pub struct CandidateCorrectionDelta {
    pub cand_idx: usize,
    /// Gating scalar in `[0.0, 1.0]`. INVARIANT: `g_entity == 0.0 => delta_z_e == 0.0 && delta_z_t == [0.0; 4]`.
    pub g_entity: f64,
    pub delta_z_e: f64,
    pub delta_z_t: [f64; 4],
    pub delta_z_u: f64,
    pub witness_count_read: usize,
    pub witness_count_used: usize,
    pub abstained_conflict: bool,
    pub preserved_frozen: bool,
    pub factor_summary: Option<WitnessFactorScores>,
    pub dominant_witness_class: Option<EntityClass>,
}

impl CandidateCorrectionDelta {
    #[inline]
    pub fn zero(cand_idx: usize, witness_count_read: usize, abstained_conflict: bool, preserved_frozen: bool) -> Self {
        Self {
            cand_idx,
            g_entity: 0.0,
            delta_z_e: 0.0,
            delta_z_t: [0.0; 4],
            delta_z_u: 0.0,
            witness_count_read,
            witness_count_used: 0,
            abstained_conflict,
            preserved_frozen,
            factor_summary: None,
            dominant_witness_class: None,
        }
    }

    #[inline]
    pub fn satisfies_zero_evidence_invariant(&self) -> bool {
        if self.g_entity == 0.0 {
            self.delta_z_e == 0.0
                && self.delta_z_t == [0.0; 4]
                && self.delta_z_u == 0.0
        } else {
            true
        }
    }
}

/// Post-correction candidate outcome after exact frozen `BC1`, `U4`, and `tau_defer`.
#[derive(Clone, Debug, PartialEq)]
pub struct PostCorrectionCandidate {
    pub cand_idx: usize,
    pub start_byte: u32,
    pub end_byte: u32,
    pub tok_start: u32,
    pub tok_end: u32,
    pub sentence_id: u32,
    pub frozen_q: f64,
    pub post_q: f64,
    pub post_u: f64,
    pub post_r_probs: [f64; 4],
    pub post_best_type: EntityClass,
    pub post_best_tp: f64,
    pub admitted_pre_bc1: bool,
    pub bc1_suppressed: bool,
    pub bc1_changed_by_cascade: bool,
    pub frozen_disposition: RecognitionDisposition,
    pub post_disposition: RecognitionDisposition,
    pub delta: CandidateCorrectionDelta,
}

fn target_need_itw(target: &OperationalCandidate, cfg: &EligibilityConfig) -> f64 {
    if !target.admitted_post_bc1 {
        if cfg.enable_admission_rescue && !target.bc1_suppressed && target.q >= cfg.rescue_q_min {
            return ((0.24 - target.q).max(0.05) / 0.24).clamp(0.2, 0.9);
        }
        return 0.0;
    }
    match target.frozen_disposition {
        RecognitionDisposition::EntityTypeUnknown => 1.0,
        RecognitionDisposition::EntityOutOfOntology => {
            if cfg.allow_ooo_override {
                0.5
            } else {
                0.0
            }
        }
        RecognitionDisposition::EntityTyped(_) => {
            let margin = target.type_margin();
            if target.best_type_prob < 0.55 || margin < 0.20 {
                (1.0 - target.best_type_prob).clamp(0.35, 0.90)
            } else if target.best_type_prob < cfg.override_tp_cap {
                (0.75 - target.best_type_prob).clamp(0.15, 0.50)
            } else {
                0.0
            }
        }
        _ => 0.0,
    }
}

fn compute_witness_factors(
    target: &OperationalCandidate,
    rw: &RetrievedWitness,
    cfg: &EligibilityConfig,
) -> WitnessFactorScores {
    let c_w = rw.witness.reliability_cw.clamp(0.0, 1.0);
    let r_tw = (rw.rel_strength_rtw * rw.recency_weight).clamp(0.0, 1.0);
    let i_tw = target_need_itw(target, cfg);
    let a_tw = match (target.frozen_disposition, rw.witness.frozen_disposition) {
        (RecognitionDisposition::EntityTypeUnknown, RecognitionDisposition::EntityTyped(_)) => 0.85,
        (RecognitionDisposition::EntityTyped(tc), RecognitionDisposition::EntityTyped(wc)) => {
            if tc == wc {
                1.0
            } else if target.best_type_prob < 0.55 {
                -0.25
            } else {
                -0.75
            }
        }
        (_, RecognitionDisposition::EntityOutOfOntology) => -0.50,
        _ => 0.20,
    };
    WitnessFactorScores {
        c_w,
        r_tw,
        i_tw,
        a_tw,
    }
}

/// Evaluate selective situational correction delta for `target` from `&self`-read `bundle`.
/// Guarantees `g_entity == 0.0 => Delta == 0.0`.
pub fn compute_candidate_delta(
    target: &OperationalCandidate,
    bundle: &WitnessReadBundle,
    cfg: &EligibilityConfig,
    regime: &RegimeModulation,
) -> CandidateCorrectionDelta {
    let read_cnt = bundle.witnesses.len();
    if cfg.policy == SelectivePolicy::Sp0None {
        return CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true);
    }

    // DR2 OOF document-level stats comparator (no witness entries)
    if bundle.witnesses.is_empty() {
        if let Some(ref oof) = bundle.oof_doc_stats {
            if target.frozen_disposition == RecognitionDisposition::EntityTypeUnknown
                && oof.total_other_admitted >= 3
            {
                if let Some(dom) = oof.dominant_class {
                    let dom_share = oof.class_counts[dom.index()] as f64 / oof.total_other_admitted as f64;
                    if dom_share >= 0.55 {
                        let g = (0.5 * dom_share * regime.gain_scale).clamp(0.0, 0.75);
                        if g > 0.0 {
                            let mut dz_t = [0.0; 4];
                            for k in 0..4 {
                                dz_t[k] = if k == dom.index() {
                                    cfg.alpha_type * g
                                } else {
                                    -0.25 * cfg.alpha_type * g
                                };
                            }
                            return CandidateCorrectionDelta {
                                cand_idx: target.cand_idx,
                                g_entity: g,
                                delta_z_e: 0.0,
                                delta_z_t: dz_t,
                                delta_z_u: 0.0,
                                witness_count_read: 0,
                                witness_count_used: oof.total_other_admitted,
                                abstained_conflict: false,
                                preserved_frozen: false,
                                factor_summary: Some(WitnessFactorScores {
                                    c_w: oof.mean_q,
                                    r_tw: 0.30,
                                    i_tw: 1.0,
                                    a_tw: 0.5,
                                }),
                                dominant_witness_class: Some(dom),
                            };
                        }
                    }
                }
            }
        }
        return CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true);
    }

    // Preserve OOO unless explicitly allowed
    if target.frozen_disposition == RecognitionDisposition::EntityOutOfOntology && !cfg.allow_ooo_override {
        return CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true);
    }

    // Reject targets that are neither admitted nor rescue-eligible
    let can_rescue_admission = !target.admitted_post_bc1
        && cfg.enable_admission_rescue
        && !target.bc1_suppressed
        && target.q >= cfg.rescue_q_min;
    if !target.admitted_post_bc1 && !can_rescue_admission {
        return CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true);
    }

    // Filter to typed witnesses (and note any OOO witnesses for conflict detection)
    let mut typed_witnesses: Vec<(&RetrievedWitness, EntityClass, WitnessFactorScores)> = Vec::new();
    let mut ooo_witness_weight = 0.0f64;
    for rw in &bundle.witnesses {
        let f = compute_witness_factors(target, rw, cfg);
        match rw.witness.frozen_disposition {
            RecognitionDisposition::EntityTyped(cls) if cls.index() < 4 => {
                typed_witnesses.push((rw, cls, f));
            }
            RecognitionDisposition::EntityOutOfOntology => {
                ooo_witness_weight += f.c_w * f.r_tw;
            }
            _ => {}
        }
    }

    if typed_witnesses.is_empty() {
        return CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true);
    }

    // SP1: Naive nearest eligible witness
    if cfg.policy == SelectivePolicy::Sp1NaiveNearest {
        let (rw, cls, f) = typed_witnesses[0];
        let _ = rw;
        let g = (f.c_w * f.r_tw * regime.gain_scale).clamp(0.0, 1.0);
        if g <= 0.0 {
            return CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true);
        }
        let mut dz_t = [0.0; 4];
        for k in 0..4 {
            dz_t[k] = if k == cls.index() {
                cfg.alpha_type * g
            } else {
                -0.33 * cfg.alpha_type * g
            };
        }
        let dz_e = if can_rescue_admission {
            cfg.alpha_exist * g
        } else {
            0.0
        };
        return CandidateCorrectionDelta {
            cand_idx: target.cand_idx,
            g_entity: g,
            delta_z_e: dz_e,
            delta_z_t: dz_t,
            delta_z_u: 0.0,
            witness_count_read: read_cnt,
            witness_count_used: 1,
            abstained_conflict: false,
            preserved_frozen: false,
            factor_summary: Some(f),
            dominant_witness_class: Some(cls),
        };
    }

    // Aggregate per-class support across typed witnesses while strictly excluding overlapping
    // duplicate spans from independent witness counts and support sums (WB-NC19).
    typed_witnesses.sort_by(|a, b| {
        (b.2.c_w * b.2.r_tw)
            .total_cmp(&(a.2.c_w * a.2.r_tw))
            .then_with(|| a.0.witness.cand_idx.cmp(&b.0.witness.cand_idx))
    });
    let mut class_support = [0.0f64; 4];
    let mut class_counts = [0usize; 4];
    let mut class_max_cw = [0.0f64; 4];
    let mut class_has_exact_or_alias = [false; 4];
    let mut accepted_spans_by_class: [Vec<(u32, u32)>; 4] = [Vec::new(), Vec::new(), Vec::new(), Vec::new()];

    for (rw, cls, f) in &typed_witnesses {
        let idx = cls.index();
        if f.c_w > class_max_cw[idx] {
            class_max_cw[idx] = f.c_w;
        }
        if matches!(
            rw.rel_rule,
            AcquisitionRule::Aq0ExactSurface
                | AcquisitionRule::Aq1CaseNormalized
                | AcquisitionRule::Aq2ExplicitAlias
        ) {
            class_has_exact_or_alias[idx] = true;
        }
        let sb = rw.witness.start_byte;
        let eb = rw.witness.end_byte;
        if accepted_spans_by_class[idx]
            .iter()
            .any(|&(asb, aeb)| sb < aeb && asb < eb)
        {
            continue;
        }
        accepted_spans_by_class[idx].push((sb, eb));
        let w = f.c_w * f.r_tw;
        class_support[idx] += w;
        class_counts[idx] += 1;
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
    let total_sup: f64 = class_support.iter().sum::<f64>() + ooo_witness_weight;
    let best_cls = EntityClass::from_index(best_k);
    let best_share = if total_sup > 0.0 {
        best_sup / total_sup
    } else {
        0.0
    };

    // Detect competing bindings (`DR6` hypotheses balance, or close runner-up support in read bundle).
    // NOTE: An `AQ7` edge or minor outlier in `competing_hypotheses` does NOT abort when strong
    // consensus overwhelms the runner-up (`runner_up_sum_cw < conflict_ratio * top_sum_cw`).
    let mut hyp_sums: Vec<(BindingHypothesis, f64, f64)> = bundle
        .competing_hypotheses
        .iter()
        .filter(|h| h.max_cw >= 0.45)
        .map(|h| (h.hypothesis, h.sum_cw, h.max_cw))
        .collect();
    hyp_sums.sort_by(|a, b| b.1.total_cmp(&a.1));
    let bucket_competing_conflict = hyp_sums.len() > 1
        && hyp_sums[1].1 >= cfg.conflict_ratio * hyp_sums[0].1
        && hyp_sums[1].2 >= 0.55;
    let strict_aq7_conflict = bundle.has_aq7_conflict
        && (second_sup > 0.0 || hyp_sums.len() > 1 && hyp_sums[1].1 >= 0.30 * hyp_sums[0].1);
    let has_local_conflict = (second_sup > 0.0 && second_sup >= cfg.conflict_ratio * best_sup)
        || (ooo_witness_weight >= cfg.conflict_ratio * best_sup)
        || bucket_competing_conflict
        || (cfg.policy == SelectivePolicy::Sp4CompetingAbstention && strict_aq7_conflict);

    // SP2: Strongest single witness
    if cfg.policy == SelectivePolicy::Sp2Strongest {
        let mut best_single = &typed_witnesses[0];
        for item in &typed_witnesses[1..] {
            if (item.2.c_w * item.2.r_tw) > (best_single.2.c_w * best_single.2.r_tw) {
                best_single = item;
            }
        }
        let s_val = best_single.2.c_w * best_single.2.r_tw;
        if s_val < cfg.theta_strong {
            return CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true);
        }
        let cls = best_single.1;
        let need = if target.frozen_disposition == RecognitionDisposition::EntityTypeUnknown {
            1.0
        } else {
            best_single.2.i_tw.max(0.4)
        };
        let g = (s_val * need * regime.gain_scale).clamp(0.0, 1.0);
        if g <= 0.0 {
            return CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true);
        }
        let mut dz_t = [0.0; 4];
        for k in 0..4 {
            dz_t[k] = if k == cls.index() {
                cfg.alpha_type * g
            } else {
                -0.33 * cfg.alpha_type * g
            };
        }
        let dz_e = if can_rescue_admission {
            cfg.alpha_exist * g
        } else {
            0.0
        };
        return CandidateCorrectionDelta {
            cand_idx: target.cand_idx,
            g_entity: g,
            delta_z_e: dz_e,
            delta_z_t: dz_t,
            delta_z_u: 0.0,
            witness_count_read: read_cnt,
            witness_count_used: 1,
            abstained_conflict: false,
            preserved_frozen: false,
            factor_summary: Some(best_single.2),
            dominant_witness_class: Some(cls),
        };
    }

    // Selective preservation check for SP4, SP5, SP7 (and high-confidence guard for SP3/SP6)
    let is_deferred = target.frozen_disposition == RecognitionDisposition::EntityTypeUnknown;
    let is_frozen_typed = matches!(target.frozen_disposition, RecognitionDisposition::EntityTyped(_));
    let is_frozen_confident = is_frozen_typed
        && (target.best_type_prob >= (cfg.preserve_tp_floor + regime.preserve_floor_shift)
            || target.type_margin() >= cfg.preserve_margin_floor);

    match cfg.policy {
        SelectivePolicy::Sp3ConfidenceWeighted => {
            if best_sup < cfg.theta_strong * 0.75 {
                return CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true);
            }
        }
        SelectivePolicy::Sp4CompetingAbstention => {
            if has_local_conflict {
                return CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, true, true);
            }
            if is_frozen_confident {
                return CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true);
            }
        }
        SelectivePolicy::Sp5MultiWitnessAgreement => {
            if has_local_conflict {
                return CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, true, true);
            }
            let multi_ok = class_counts[best_k] >= cfg.min_agree_witnesses;
            let single_exact_ok = class_counts[best_k] == 1
                && class_has_exact_or_alias[best_k]
                && class_max_cw[best_k] >= cfg.single_reliable_floor;
            if !multi_ok && !single_exact_ok {
                return CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true);
            }
            if is_frozen_confident {
                return CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true);
            }
        }
        SelectivePolicy::Sp6ContradictoryCorrection => {
            if has_local_conflict {
                return CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, true, true);
            }
            if !is_deferred && !can_rescue_admission {
                // Contradictory override only when frozen class != best_cls AND target is below cap AND witnesses strongly agree
                if target.best_type == best_cls
                    || target.best_type_prob >= cfg.override_tp_cap
                    || best_share < 0.80
                    || class_max_cw[best_k] < 0.65
                {
                    return CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true);
                }
            }
        }
        SelectivePolicy::Sp7SelectivePreservation => {
            if has_local_conflict {
                return CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, true, true);
            }
            let corroboration_ok = if regime.require_strict_corroboration {
                class_counts[best_k] >= 2
                    || (class_has_exact_or_alias[best_k]
                        && class_max_cw[best_k] >= cfg.single_reliable_floor)
            } else {
                class_counts[best_k] >= 2
                    || (class_has_exact_or_alias[best_k] && class_max_cw[best_k] >= 0.58)
                    || (best_sup >= cfg.theta_strong)
            };
            if !corroboration_ok {
                return CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true);
            }
            if is_frozen_confident {
                let can_contradictory_override = cfg.enable_contradictory_override
                    && target.best_type != best_cls
                    && target.best_type_prob < cfg.override_tp_cap
                    && class_counts[best_k] >= 2
                    && best_share >= 0.85
                    && class_max_cw[best_k] >= 0.70;
                if !can_contradictory_override {
                    return CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true);
                }
            }
        }
        SelectivePolicy::Sp0None | SelectivePolicy::Sp1NaiveNearest | SelectivePolicy::Sp2Strongest => {
            unreachable!()
        }
    }

    // Compute bounded gain g_entity in (0, 1]
    let mean_cw = class_support[best_k] / class_counts[best_k].max(1) as f64;
    let need = if is_deferred || can_rescue_admission {
        1.0
    } else if target.best_type != best_cls {
        (1.0 - target.best_type_prob * 0.65).clamp(0.35, 1.0)
    } else {
        0.5
    };
    let multi_boost = (1.0 + 0.15 * (class_counts[best_k].saturating_sub(1) as f64)).min(1.35);
    let g_entity = (mean_cw * best_share * need * multi_boost * regime.gain_scale).clamp(0.0, 1.0);
    if g_entity <= 1e-12 {
        return CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true);
    }

    let mut dz_t = [0.0; 4];
    for k in 0..4 {
        let p_mem_k = if total_sup > 0.0 {
            class_support[k] / total_sup
        } else {
            0.25
        };
        dz_t[k] = cfg.alpha_type * g_entity * (p_mem_k - 0.25);
    }
    let dz_e = if can_rescue_admission
        && class_has_exact_or_alias[best_k]
        && class_max_cw[best_k] >= 0.68
    {
        cfg.alpha_exist * g_entity
    } else {
        0.0
    };

    CandidateCorrectionDelta {
        cand_idx: target.cand_idx,
        g_entity,
        delta_z_e: dz_e,
        delta_z_t: dz_t,
        delta_z_u: 0.0,
        witness_count_read: read_cnt,
        witness_count_used: class_counts[best_k],
        abstained_conflict: false,
        preserved_frozen: false,
        factor_summary: Some(WitnessFactorScores {
            c_w: class_max_cw[best_k],
            r_tw: best_share,
            i_tw: need,
            a_tw: if is_deferred || target.best_type == best_cls {
                1.0
            } else {
                -0.6
            },
        }),
        dominant_witness_class: Some(best_cls),
    }
}

/// Apply all candidate deltas, preserve exact frozen `BC1`, `U4`, and `tau_defer` semantics,
/// and guarantee exact bit-for-bit parity with `DVRVGEN2` whenever `g_entity == 0.0`.
pub fn finalize_post_correction_decisions(
    candidates: &[OperationalCandidate],
    deltas: &[CandidateCorrectionDelta],
    cap: &ComposedCapsule,
    use_deferral: bool,
) -> Vec<PostCorrectionCandidate> {
    let n = candidates.len();
    debug_assert_eq!(n, deltas.len());

    let mut post_q = vec![0.0f64; n];
    let mut pre_bc1 = vec![false; n];
    let mut any_q_changed = false;

    for i in 0..n {
        let c = &candidates[i];
        let d = &deltas[i];
        debug_assert!(d.satisfies_zero_evidence_invariant());
        if d.delta_z_e == 0.0 {
            post_q[i] = c.q;
            pre_bc1[i] = c.admitted_pre_bc1;
        } else {
            any_q_changed = true;
            let q_new = cap.apply_exist_prob(c.z_e + d.delta_z_e);
            post_q[i] = q_new;
            pre_bc1[i] = q_new >= cap.tau_exist;
        }
    }

    // Re-run exact frozen BC1 boundary competition when admission changed; else preserve bit-for-bit!
    let mut bc1_suppressed = vec![false; n];
    if !any_q_changed {
        for i in 0..n {
            bc1_suppressed[i] = candidates[i].bc1_suppressed;
        }
    } else if cap.cfg.use_bc1 {
        let mut active = pre_bc1.clone();
        for i in 0..n {
            if !pre_bc1[i] || candidates[i].tok_len() < 4 {
                continue;
            }
            for j in 0..n {
                if i == j || !active[j] {
                    continue;
                }
                if candidates[i].start_byte <= candidates[j].start_byte
                    && candidates[j].end_byte <= candidates[i].end_byte
                    && post_q[j] > post_q[i] + 0.08
                {
                    active[i] = false;
                    bc1_suppressed[i] = true;
                    break;
                }
            }
        }
    }

    let mut out = Vec::with_capacity(n);
    for i in 0..n {
        let c = &candidates[i];
        let d = deltas[i].clone();
        let bc1_changed = bc1_suppressed[i] != c.bc1_suppressed;

        if d.g_entity == 0.0 && !bc1_changed {
            // Exact bit-for-bit preservation of frozen DVRVGEN2 output!
            out.push(PostCorrectionCandidate {
                cand_idx: c.cand_idx,
                start_byte: c.start_byte,
                end_byte: c.end_byte,
                tok_start: c.tok_start,
                tok_end: c.tok_end,
                sentence_id: c.sentence_id,
                frozen_q: c.q,
                post_q: c.q,
                post_u: c.u,
                post_r_probs: c.r_probs,
                post_best_type: c.best_type,
                post_best_tp: c.best_type_prob,
                admitted_pre_bc1: c.admitted_pre_bc1,
                bc1_suppressed: c.bc1_suppressed,
                bc1_changed_by_cascade: false,
                frozen_disposition: c.frozen_disposition,
                post_disposition: c.frozen_disposition,
                delta: d,
            });
            continue;
        }

        let u_new = if d.delta_z_u == 0.0 {
            c.u
        } else if cap.cfg.use_u4 {
            stable_sigmoid(c.z_u + d.delta_z_u).unwrap_or(0.5)
        } else {
            1.0
        };

        let (r_probs_new, bt_new, bp_new) = if d.delta_z_t == [0.0; 4] {
            (c.r_probs, c.best_type, c.best_type_prob)
        } else {
            let z_t_new = [
                c.z_t[0] + d.delta_z_t[0],
                c.z_t[1] + d.delta_z_t[1],
                c.z_t[2] + d.delta_z_t[2],
                c.z_t[3] + d.delta_z_t[3],
            ];
            let (rp, _) = stable_log_softmax_4(z_t_new).unwrap_or(([0.25; 4], [-1.386; 4]));
            let (bt, bp) = (0..4)
                .map(|k| (k, rp[k]))
                .max_by(|a, b| a.1.total_cmp(&b.1))
                .unwrap_or((0, 0.25));
            (rp, EntityClass::from_index(bt), bp)
        };

        let post_disp = if !pre_bc1[i] || bc1_suppressed[i] {
            RecognitionDisposition::NonEntity
        } else if cap.cfg.use_u4 && u_new < cap.tau_u {
            RecognitionDisposition::EntityOutOfOntology
        } else if use_deferral && bp_new < cap.tau_defer {
            RecognitionDisposition::EntityTypeUnknown
        } else {
            RecognitionDisposition::EntityTyped(bt_new)
        };

        out.push(PostCorrectionCandidate {
            cand_idx: c.cand_idx,
            start_byte: c.start_byte,
            end_byte: c.end_byte,
            tok_start: c.tok_start,
            tok_end: c.tok_end,
            sentence_id: c.sentence_id,
            frozen_q: c.q,
            post_q: post_q[i],
            post_u: u_new,
            post_r_probs: r_probs_new,
            post_best_type: bt_new,
            post_best_tp: bp_new,
            admitted_pre_bc1: pre_bc1[i],
            bc1_suppressed: bc1_suppressed[i],
            bc1_changed_by_cascade: bc1_changed,
            frozen_disposition: c.frozen_disposition,
            post_disposition: post_disp,
            delta: d,
        });
    }

    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::head_abi::HeadSpecificConfig;

    #[test]
    fn zero_evidence_invariant_holds_for_sp0_and_empty_witnesses() {
        let cap = ComposedCapsule {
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
        };
        let c = OperationalCandidate {
            cand_idx: 0,
            start_byte: 0,
            end_byte: 6,
            tok_start: 0,
            tok_end: 1,
            sentence_id: 0,
            paragraph_id: 0,
            section_id: 0,
            surface: "Jordan".to_string(),
            p6_origin_mask: 1,
            p6_pattern_id: 0,
            z_e: 1.2,
            q: 0.8,
            z_t: [0.1, 0.05, 0.0, -0.15],
            r_probs: [0.30, 0.28, 0.24, 0.18],
            z_u: 2.0,
            u: 0.9,
            best_type: EntityClass::Person,
            best_type_prob: 0.30,
            second_type_prob: 0.28,
            admitted_pre_bc1: true,
            bc1_suppressed: false,
            admitted_post_bc1: true,
            frozen_disposition: RecognitionDisposition::EntityTypeUnknown,
            feature_digest_u64: 1,
            base_feat_count: 5,
            rf3_feat_count: 1,
            rf1_feat_count: 1,
        };
        let empty = WitnessReadBundle::default();
        for pol in SelectivePolicy::ALL {
            let cfg = EligibilityConfig::default_for(pol);
            let d = compute_candidate_delta(&c, &empty, &cfg, &RegimeModulation::default());
            assert_eq!(d.g_entity, 0.0);
            assert!(d.satisfies_zero_evidence_invariant());
            let out = finalize_post_correction_decisions(&[c.clone()], &[d], &cap, true);
            assert_eq!(out[0].post_disposition, c.frozen_disposition);
            assert_eq!(out[0].post_q.to_bits(), c.q.to_bits());
        }
    }
}

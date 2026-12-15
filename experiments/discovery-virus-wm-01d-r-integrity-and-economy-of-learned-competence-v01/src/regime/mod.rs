//! B5: Entity and regime field separation (RG0-RG3) & observable regime transitions.
//!
//! HARD DATA-TYPE FIREWALL:
//! Computes strictly observable document-level telemetry (capitalization ratio, mention density,
//! sentence length regularity, lexical novelty, structural section transitions, pass-1 repeat
//! surface & OOO/deferral rates) from `OperationalDocument` ONLY.
//! NEVER reads `doc_id`, corpus/source labels, partitions, or gold/evaluator statistics.

use std::collections::{BTreeMap, HashSet};

use crate::acquisition::{canonical_surface_key, OperationalDocument};
use crate::kernel_m2::RecognitionDisposition;
use crate::token::{SHAPE_ALL_UPPER, SHAPE_UPPER_START};

/// Stage B5 regime conditioning modes (`RG0..RG3`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum RegimePolicy {
    /// No regime telemetry or modulation.
    Rg0Unconditioned,
    /// Computes strictly observable regime telemetry without altering gating.
    Rg1ObservableTelemetryOnly,
    /// Discrete observable structural regime gating.
    Rg2DiscreteRegimeGated,
    /// Continuous observable regime modulation of correction gain.
    Rg3ContinuousRegimeModulated,
}

impl RegimePolicy {
    pub const ALL: [Self; 4] = [
        Self::Rg0Unconditioned,
        Self::Rg1ObservableTelemetryOnly,
        Self::Rg2DiscreteRegimeGated,
        Self::Rg3ContinuousRegimeModulated,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Rg0Unconditioned => "RG0_UNCONDITIONED",
            Self::Rg1ObservableTelemetryOnly => "RG1_TELEMETRY_ONLY",
            Self::Rg2DiscreteRegimeGated => "RG2_DISCRETE_REGIME_GATED",
            Self::Rg3ContinuousRegimeModulated => "RG3_CONTINUOUS_MODULATED",
        }
    }
}

/// Discrete observable structural regime classification (derived strictly from document text & pass-1 observables).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum ObservableRegimeClass {
    /// Dense capitalized encyclopedic/factual prose with high surface repetition.
    DenseRepeatProper,
    /// Sparse capitalization or high lexical novelty / technical OOO density.
    SparseCapOrHighOoo,
    /// Multi-section / narrative prose with mixed capitalization and moderate sentence variance.
    MixedSectionNarrative,
    /// Short / low-mention document with minimal observable discourse footprint.
    LowFootprintShort,
}

impl ObservableRegimeClass {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::DenseRepeatProper => "DENSE_REPEAT_PROPER",
            Self::SparseCapOrHighOoo => "SPARSE_CAP_OR_HIGH_OOO",
            Self::MixedSectionNarrative => "MIXED_SECTION_NARRATIVE",
            Self::LowFootprintShort => "LOW_FOOTPRINT_SHORT",
        }
    }
}

/// Strictly observable document regime statistics.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct ObservableRegimeTelemetry {
    pub token_count: usize,
    pub sentence_count: usize,
    pub paragraph_count: usize,
    pub section_transitions: usize,
    pub cap_ratio: f64,
    pub all_caps_ratio: f64,
    pub p6_candidate_density: f64,
    pub admitted_mention_density: f64,
    pub sentence_len_mean: f64,
    pub sentence_len_cv: f64,
    pub lexical_novelty_ttr: f64,
    pub section_transition_rate: f64,
    pub pass1_deferred_fraction: f64,
    pub pass1_ooo_fraction: f64,
    pub pass1_repeat_surface_fraction: f64,
    pub pass1_mean_q_admitted: f64,
    pub regime_class: Option<ObservableRegimeClass>,
}

/// Runtime modulation returned by `RG0..RG3` hook.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct RegimeModulation {
    pub policy: RegimePolicy,
    pub regime_class: ObservableRegimeClass,
    /// Multiplicative scale in `[0.0, 1.0]` applied to situational delta when `> 0`.
    pub gain_scale: f64,
    /// Additional floor added to frozen confidence preservation threshold.
    pub preserve_floor_shift: f64,
    /// If true, single-witness corrections require exact/alias match (`AQ0..AQ2`) or >=2 witnesses.
    pub require_strict_corroboration: bool,
}

impl Default for RegimeModulation {
    fn default() -> Self {
        Self {
            policy: RegimePolicy::Rg0Unconditioned,
            regime_class: ObservableRegimeClass::MixedSectionNarrative,
            gain_scale: 1.0,
            preserve_floor_shift: 0.0,
            require_strict_corroboration: false,
        }
    }
}

/// Compute strictly observable regime telemetry from `OperationalDocument` (zero gold, zero source labels).
pub fn observe_document_regime(doc: &OperationalDocument) -> ObservableRegimeTelemetry {
    let tok_n = doc.tokens.len();
    let sent_n = doc.sentence_spans.len().max(1);
    let par_n = doc.paragraph_spans.len().max(1);
    let sec_trans = doc.section_markers.len().saturating_sub(1);

    let mut cap_cnt = 0usize;
    let mut all_caps_cnt = 0usize;
    let mut unique_norms = HashSet::with_capacity(tok_n / 2 + 16);
    let mut sent_lens = vec![0usize; sent_n];

    for t in &doc.tokens {
        if (t.shape & (SHAPE_UPPER_START | SHAPE_ALL_UPPER)) != 0 {
            cap_cnt += 1;
        }
        if (t.shape & SHAPE_ALL_UPPER) != 0 {
            all_caps_cnt += 1;
        }
        unique_norms.insert(t.norm_id);
        let sid = (t.sentence_id as usize).min(sent_n - 1);
        sent_lens[sid] += 1;
    }

    let mean_slen = if sent_n > 0 {
        tok_n as f64 / sent_n as f64
    } else {
        0.0
    };
    let var_slen = if sent_n > 1 && mean_slen > 0.0 {
        sent_lens
            .iter()
            .map(|&l| {
                let d = l as f64 - mean_slen;
                d * d
            })
            .sum::<f64>()
            / sent_n as f64
    } else {
        0.0
    };
    let cv_slen = if mean_slen > 0.0 {
        var_slen.sqrt() / mean_slen
    } else {
        0.0
    };

    let mut admitted_cnt = 0usize;
    let mut deferred_cnt = 0usize;
    let mut ooo_cnt = 0usize;
    let mut sum_q = 0.0f64;
    let mut surf_counts: BTreeMap<String, usize> = BTreeMap::new();

    for c in &doc.candidates {
        if c.admitted_post_bc1 {
            admitted_cnt += 1;
            sum_q += c.q;
            let k = canonical_surface_key(&c.surface);
            if k.len() >= 2 {
                *surf_counts.entry(k).or_insert(0) += 1;
            }
            match c.frozen_disposition {
                RecognitionDisposition::EntityTypeUnknown => deferred_cnt += 1,
                RecognitionDisposition::EntityOutOfOntology => ooo_cnt += 1,
                _ => {}
            }
        }
    }

    let repeat_cnt: usize = surf_counts
        .values()
        .filter(|&&cnt| cnt >= 2)
        .copied()
        .sum();
    let total_surf_occ: usize = surf_counts.values().sum();

    let cap_ratio = cap_cnt as f64 / tok_n.max(1) as f64;
    let all_caps_ratio = all_caps_cnt as f64 / tok_n.max(1) as f64;
    let p6_density = doc.candidates.len() as f64 / tok_n.max(1) as f64;
    let adm_density = admitted_cnt as f64 / tok_n.max(1) as f64;
    let ttr = unique_norms.len() as f64 / tok_n.max(1) as f64;
    let sec_rate = sec_trans as f64 / sent_n.max(1) as f64;
    let def_frac = deferred_cnt as f64 / admitted_cnt.max(1) as f64;
    let ooo_frac = ooo_cnt as f64 / admitted_cnt.max(1) as f64;
    let repeat_frac = repeat_cnt as f64 / total_surf_occ.max(1) as f64;
    let mean_q = if admitted_cnt > 0 {
        sum_q / admitted_cnt as f64
    } else {
        0.0
    };

    let regime_class = if admitted_cnt < 4 || sent_n < 3 {
        ObservableRegimeClass::LowFootprintShort
    } else if ooo_frac >= 0.45 || cap_ratio < 0.08 {
        ObservableRegimeClass::SparseCapOrHighOoo
    } else if repeat_frac >= 0.35 && cap_ratio >= 0.14 {
        ObservableRegimeClass::DenseRepeatProper
    } else {
        ObservableRegimeClass::MixedSectionNarrative
    };

    ObservableRegimeTelemetry {
        token_count: tok_n,
        sentence_count: sent_n,
        paragraph_count: par_n,
        section_transitions: sec_trans,
        cap_ratio,
        all_caps_ratio,
        p6_candidate_density: p6_density,
        admitted_mention_density: adm_density,
        sentence_len_mean: mean_slen,
        sentence_len_cv: cv_slen,
        lexical_novelty_ttr: ttr,
        section_transition_rate: sec_rate,
        pass1_deferred_fraction: def_frac,
        pass1_ooo_fraction: ooo_frac,
        pass1_repeat_surface_fraction: repeat_frac,
        pass1_mean_q_admitted: mean_q,
        regime_class: Some(regime_class),
    }
}

/// Evaluate Stage B5 runtime regime hook (`RG0..RG3`).
pub fn evaluate_regime_hook(
    policy: RegimePolicy,
    doc: &OperationalDocument,
) -> (ObservableRegimeTelemetry, RegimeModulation) {
    if policy == RegimePolicy::Rg0Unconditioned {
        return (
            ObservableRegimeTelemetry::default(),
            RegimeModulation::default(),
        );
    }

    let telemetry = observe_document_regime(doc);
    let rclass = telemetry
        .regime_class
        .unwrap_or(ObservableRegimeClass::MixedSectionNarrative);

    let modulation = match policy {
        RegimePolicy::Rg0Unconditioned | RegimePolicy::Rg1ObservableTelemetryOnly => {
            RegimeModulation {
                policy,
                regime_class: rclass,
                gain_scale: 1.0,
                preserve_floor_shift: 0.0,
                require_strict_corroboration: false,
            }
        }
        RegimePolicy::Rg2DiscreteRegimeGated => match rclass {
            ObservableRegimeClass::DenseRepeatProper => RegimeModulation {
                policy,
                regime_class: rclass,
                gain_scale: 1.0,
                preserve_floor_shift: 0.0,
                require_strict_corroboration: false,
            },
            ObservableRegimeClass::SparseCapOrHighOoo => RegimeModulation {
                policy,
                regime_class: rclass,
                gain_scale: 0.65,
                preserve_floor_shift: 0.08,
                require_strict_corroboration: true,
            },
            ObservableRegimeClass::MixedSectionNarrative => RegimeModulation {
                policy,
                regime_class: rclass,
                gain_scale: 0.90,
                preserve_floor_shift: 0.02,
                require_strict_corroboration: false,
            },
            ObservableRegimeClass::LowFootprintShort => RegimeModulation {
                policy,
                regime_class: rclass,
                gain_scale: 0.80,
                preserve_floor_shift: 0.05,
                require_strict_corroboration: true,
            },
        },
        RegimePolicy::Rg3ContinuousRegimeModulated => {
            // Smooth bounded damping when OOO density is high or surface repetition is low.
            let ooo_damp = (1.0 - 0.65 * telemetry.pass1_ooo_fraction).clamp(0.35, 1.0);
            let rep_boost = (0.75 + 0.25 * telemetry.pass1_repeat_surface_fraction).clamp(0.75, 1.0);
            let gain = (ooo_damp * rep_boost).clamp(0.35, 1.0);
            let floor_shift = (0.10 * telemetry.pass1_ooo_fraction).clamp(0.0, 0.08);
            RegimeModulation {
                policy,
                regime_class: rclass,
                gain_scale: gain,
                preserve_floor_shift: floor_shift,
                require_strict_corroboration: telemetry.pass1_ooo_fraction >= 0.40,
            }
        }
    };

    (telemetry, modulation)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::acquisition::OperationalCandidate;
    use crate::corpus_synth::EntityClass;
    use crate::token::TokenSpan;

    #[test]
    fn regime_hook_depends_only_on_observables_not_doc_id() {
        let mk_doc = |doc_id: &str| OperationalDocument {
            doc_id: doc_id.to_string(),
            generation_id: "DVRVGEN2".to_string(),
            generation_sha256: "abc".to_string(),
            text: "Alice met Bob. Alice called Bob.".to_string(),
            sentence_spans: vec![(0, 14), (15, 32)],
            paragraph_spans: vec![(0, 32)],
            section_markers: vec![0],
            tokens: vec![
                TokenSpan { start_byte: 0, end_byte: 5, norm_id: 1, shape: SHAPE_UPPER_START, sentence_id: 0 },
                TokenSpan { start_byte: 6, end_byte: 9, norm_id: 2, shape: 0, sentence_id: 0 },
                TokenSpan { start_byte: 10, end_byte: 13, norm_id: 3, shape: SHAPE_UPPER_START, sentence_id: 0 },
                TokenSpan { start_byte: 15, end_byte: 20, norm_id: 1, shape: SHAPE_UPPER_START, sentence_id: 1 },
            ],
            candidates: vec![OperationalCandidate {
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
                z_e: 1.0,
                q: 0.8,
                z_t: [0.5, 0.1, 0.1, 0.1],
                r_probs: [0.7, 0.1, 0.1, 0.1],
                z_u: 1.0,
                u: 0.8,
                best_type: EntityClass::Person,
                best_type_prob: 0.7,
                second_type_prob: 0.1,
                admitted_pre_bc1: true,
                bc1_suppressed: false,
                admitted_post_bc1: true,
                frozen_disposition: RecognitionDisposition::EntityTyped(EntityClass::Person),
                feature_digest_u64: 1,
                base_feat_count: 5,
                rf3_feat_count: 1,
                rf1_feat_count: 1,
            }],
        };

        let (t1, m1) = evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, &mk_doc("gum_like_id"));
        let (t2, m2) = evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, &mk_doc("craft_like_id"));
        assert_eq!(t1, t2);
        assert_eq!(m1, m2);
    }
}

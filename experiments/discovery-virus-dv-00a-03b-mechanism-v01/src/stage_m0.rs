//! Stage M0: Parent Reconstruction, Candidate-Population Parity, Occurrence Score Census,
//! Retrospective PR Ranking Feasibility (`CAL-O`), and Append-Only Parent Clarification (`M0.4`).

use std::collections::BTreeSet;

use crate::corpus_synth::{EntityClass, Population, SeedBudget, SynthDoc};
use crate::discriminators::{argmax, score_margin, softmax, ModelKind};
use crate::features::{DocContext, FeatureScratch, LaneMask};
use crate::frontier_and_eval::{build_union_training_examples, RidgeSystem};
use crate::json::Json;
use crate::proposers_ext::{
    ORIG_P0_LEX, ORIG_P0_SLOT, ORIG_P2_BF, ORIG_P4_ASSOC, ORIG_P4_SHAPE, ORIG_P5_REPAIR,
};
use crate::token::{tokenize_with_policy, SentencePolicy};

#[derive(Clone, Debug)]
pub struct OccurrenceScoreRow {
    pub doc_idx: usize,
    pub start_byte: u32,
    pub end_byte: u32,
    pub origin_mask: u16,
    pub disposition_bucket: &'static str,
    pub q_joint: f64,
    pub p_ne: f64,
    pub entity_margin_max_minus_ne: f64,
    pub max_type_prob: f64,
    pub pred_class: EntityClass,
    pub gold_class: Option<EntityClass>,
    pub is_novel: bool,
    pub is_lowercase: bool,
    pub is_nested: bool,
    pub is_supported_len_1_6: bool,
}

fn quantile(sorted: &[f64], q: f64) -> f64 {
    if sorted.is_empty() {
        return 0.0;
    }
    let idx = ((sorted.len() - 1) as f64 * q).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

fn summarize_dist(label: &str, vals: &[f64]) -> Json {
    let mut s = vals.to_vec();
    s.sort_unstable_by(|a, b| a.total_cmp(b));
    let mean = if s.is_empty() {
        0.0
    } else {
        s.iter().sum::<f64>() / s.len() as f64
    };
    Json::obj()
        .put("bucket", label)
        .put("count", s.len())
        .put("min", s.first().copied().unwrap_or(0.0))
        .put("p10", quantile(&s, 0.10))
        .put("median", quantile(&s, 0.50))
        .put("mean", mean)
        .put("p90", quantile(&s, 0.90))
        .put("max", s.last().copied().unwrap_or(0.0))
}

pub fn run_stage_m0(
    sys: &RidgeSystem,
    dev_pop: &Population,
    r5_docs: &[SynthDoc],
    ar_docs: &[SynthDoc],
) -> Json {
    let mut scratch = FeatureScratch::new();
    let p6_b02_cutoff = sys.p6_thresholds[1].1;

    // 1. M0.1 Freeze & verify exact P6_B02 candidate counts vs parent DV-00A.3a:
    // AR_FRESH must have 12,726 total P6_B02 candidates and 930/960 accessible 1..=6 gold entities.
    let mut ar_total_cands = 0usize;
    let mut ar_acc_supported = 0usize;
    let mut ar_gold_supported = 0usize;
    let mut r5_total_cands = 0usize;
    let mut r5_acc_gold = 0usize;

    // Train T11 refitted linear scorer identically to parent STAGE-E (`frontier_and_eval.rs`)
    let (ex_union, neg_cnt_union) =
        build_union_training_examples(dev_pop, sys, SeedBudget::S32, p6_b02_cutoff);
    let suite_union = crate::discriminators::train_all_models(&ex_union, LaneMask::ALL, 2026);
    let frozen_a3 = &sys.frozen_suite.logistic;
    let t11_a3 = &suite_union.logistic;

    let mut rows_t01: Vec<OccurrenceScoreRow> = Vec::new();
    let mut rows_t11: Vec<OccurrenceScoreRow> = Vec::new();

    for (di, doc) in ar_docs.iter().enumerate() {
        let mut v = sys.proposer.vocab.fork();
        let (toks, sents) =
            tokenize_with_policy(&doc.text, &mut v, SentencePolicy::UnicodeClosingQuotes);
        let ctx = DocContext::build(
            &doc.text,
            &toks,
            &sents,
            sys.proposer.vocab.base_len(),
            &sys.idf,
            &sys.proposer.vocab,
        );
        let raw = sys.propose_p6_raw(
            &doc.text,
            &toks,
            SentencePolicy::UnicodeClosingQuotes,
            -4.0,
            true,
            true,
            true,
        );
        let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02_cutoff);
        ar_total_cands += kept.len();
        let cand_set: BTreeSet<(u32, u32)> = kept
            .iter()
            .map(|c| (c.span.start_byte, c.span.end_byte))
            .collect();
        let gold_entities: Vec<_> = doc
            .mentions
            .iter()
            .filter(|m| m.label.is_entity())
            .collect();
        for m in &gold_entities {
            if let Some((ts, te)) =
                crate::stage_a::token_bounds_for_mention(&toks, m.start_byte, m.end_byte)
            {
                if te - ts <= 6 {
                    ar_gold_supported += 1;
                    if cand_set.contains(&(m.start_byte, m.end_byte)) {
                        ar_acc_supported += 1;
                    }
                }
            }
        }

        for ac in &kept {
            let c = &ac.span;
            let exact_m = doc
                .mentions
                .iter()
                .find(|m| m.start_byte == c.start_byte && m.end_byte == c.end_byte);
            let gold_entity_hit = exact_m.filter(|m| m.label.is_entity());
            let gold_ne_hit = exact_m.filter(|m| !m.label.is_entity());
            let overlapping_gold = gold_entities
                .iter()
                .find(|m| c.start_byte < m.end_byte && c.end_byte > m.start_byte);

            let is_nested_gold = gold_entity_hit.is_some_and(|m| {
                gold_entities.iter().any(|o| {
                    (o.start_byte, o.end_byte) != (m.start_byte, m.end_byte)
                        && ((o.start_byte <= m.start_byte && m.end_byte <= o.end_byte)
                            || (m.start_byte <= o.start_byte && o.end_byte <= m.end_byte))
                })
            });
            let is_lowercase_gold = gold_entity_hit
                .is_some_and(|m| m.surface.chars().next().is_some_and(|ch| ch.is_lowercase()));

            for (scorer, dst) in [(frozen_a3, &mut rows_t01), (t11_a3, &mut rows_t11)] {
                let logits = scorer.score_streamed(&ctx, c, LaneMask::ALL);
                let _ = &mut scratch;
                let probs = softmax(&logits);
                let p_ne = probs[EntityClass::NonEntity.index()];
                let q_joint = 1.0 - p_ne;
                let max_ent_logit = EntityClass::ENTITY_TYPES
                    .iter()
                    .map(|cls| logits[cls.index()])
                    .fold(f64::NEG_INFINITY, f64::max);
                let margin = max_ent_logit - logits[EntityClass::NonEntity.index()];
                let best_type = EntityClass::ENTITY_TYPES
                    .into_iter()
                    .max_by(|a, b| logits[a.index()].total_cmp(&logits[b.index()]))
                    .unwrap_or(EntityClass::Person);
                // Normalized conditional type softmax over 4 entity logits
                let max_t_prob = {
                    let mut sum = 0.0f64;
                    let mut vals = [0.0f64; 4];
                    for (i, cls) in EntityClass::ENTITY_TYPES.iter().enumerate() {
                        let e = (logits[cls.index()] - max_ent_logit).exp();
                        vals[i] = e;
                        sum += e;
                    }
                    vals.into_iter().fold(0.0f64, |acc, v| acc.max(v / sum))
                };

                let bucket = if let Some(m) = gold_entity_hit {
                    if q_joint >= 0.50 {
                        let _ = m;
                        "EXACT_MENTION_ADMITTED_AT_050"
                    } else {
                        "EXACT_MENTION_REJECTED_AT_050"
                    }
                } else if gold_ne_hit.is_some() {
                    "EXPLICIT_NON_ENTITY"
                } else if let Some(om) = overlapping_gold {
                    if c.start_byte >= om.start_byte && c.end_byte <= om.end_byte {
                        "INCORRECT_PARTIAL_SPAN"
                    } else {
                        "BOUNDARY_EXPANSION"
                    }
                } else {
                    "DISJOINT_FALSE_POSITIVE"
                };

                dst.push(OccurrenceScoreRow {
                    doc_idx: di,
                    start_byte: c.start_byte,
                    end_byte: c.end_byte,
                    origin_mask: ac.origin_mask,
                    disposition_bucket: bucket,
                    q_joint,
                    p_ne,
                    entity_margin_max_minus_ne: margin,
                    max_type_prob: max_t_prob,
                    pred_class: if q_joint >= 0.50 {
                        best_type
                    } else {
                        EntityClass::NonEntity
                    },
                    gold_class: gold_entity_hit.map(|m| m.label),
                    is_novel: gold_entity_hit.is_some_and(|m| m.is_novel_surface),
                    is_lowercase: is_lowercase_gold,
                    is_nested: is_nested_gold,
                    is_supported_len_1_6: c.tok_end - c.tok_start <= 6,
                });
            }
        }
    }

    // M0.4 Clarification 1: Check R5 P6_B02 5-class argmax vs (1 - p_NE >= 0.50)
    let mut r5_argmax_exact_tp = 0usize;
    let mut r5_qjoint_050_exact_tp = 0usize;
    for doc in r5_docs {
        let mut v = sys.proposer.vocab.fork();
        let (toks, sents) = tokenize_with_policy(&doc.text, &mut v, SentencePolicy::V02Ascii);
        let ctx = DocContext::build(
            &doc.text,
            &toks,
            &sents,
            sys.proposer.vocab.base_len(),
            &sys.idf,
            &sys.proposer.vocab,
        );
        let raw = sys.propose_p6_raw(
            &doc.text,
            &toks,
            SentencePolicy::V02Ascii,
            -4.0,
            true,
            true,
            true,
        );
        let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02_cutoff);
        r5_total_cands += kept.len();
        let cset: BTreeSet<(u32, u32)> = kept
            .iter()
            .map(|c| (c.span.start_byte, c.span.end_byte))
            .collect();
        for m in doc.mentions.iter().filter(|m| m.label.is_entity()) {
            if cset.contains(&(m.start_byte, m.end_byte)) {
                r5_acc_gold += 1;
            }
        }
        for ac in &kept {
            if doc.mentions.iter().any(|m| {
                m.label.is_entity()
                    && m.start_byte == ac.span.start_byte
                    && m.end_byte == ac.span.end_byte
            }) {
                let logits = frozen_a3.score_streamed(&ctx, &ac.span, LaneMask::ALL);
                let probs = softmax(&logits);
                if 1.0 - probs[EntityClass::NonEntity.index()] >= 0.50 {
                    r5_qjoint_050_exact_tp += 1;
                }
                if EntityClass::from_index(argmax(&logits)).is_entity() {
                    r5_argmax_exact_tp += 1;
                }
            }
        }
    }

    let ar_novel_gold_total: usize = ar_docs
        .iter()
        .flat_map(|d| d.mentions.iter())
        .filter(|m| m.label.is_entity() && m.is_novel_surface)
        .count();

    // Build M0.2 score distributions + M0.3 PR curve feasibility check for T01 & T11
    let analyze_ranking = |name: &str, rows: &[OccurrenceScoreRow]| -> Json {
        let buckets = [
            "EXACT_MENTION_ADMITTED_AT_050",
            "EXACT_MENTION_REJECTED_AT_050",
            "INCORRECT_PARTIAL_SPAN",
            "BOUNDARY_EXPANSION",
            "DISJOINT_FALSE_POSITIVE",
            "EXPLICIT_NON_ENTITY",
        ];
        let dists: Vec<Json> = buckets
            .iter()
            .map(|&b| {
                let vals: Vec<f64> = rows
                    .iter()
                    .filter(|r| r.disposition_bucket == b)
                    .map(|r| r.q_joint)
                    .collect();
                summarize_dist(b, &vals)
            })
            .collect();
        let nested_vals: Vec<f64> = rows
            .iter()
            .filter(|r| r.is_nested)
            .map(|r| r.q_joint)
            .collect();
        let lower_vals: Vec<f64> = rows
            .iter()
            .filter(|r| r.is_lowercase)
            .map(|r| r.q_joint)
            .collect();

        // PR curve & retrospective CAL-O sweep across 101 thresholds [0.00 .. 1.00]
        let total_gold = 1040.0f64;
        let mut any_satisfies_arg4 = false;
        let mut best_p_ge_080_recall = 0.0f64;
        let mut best_p_ge_080_tau = 0.0f64;
        let mut best_f1 = 0.0f64;
        let mut best_f1_tau = 0.0f64;
        let mut pr_points = Vec::new();

        for step in 0..=100 {
            let tau = (step as f64) * 0.01;
            let mut pred = 0usize;
            let mut tp = 0usize;
            let mut novel_tp = 0usize;
            let mut novel_tot = 0usize;
            for r in rows {
                if r.is_novel {
                    novel_tot += 1;
                }
                if r.q_joint >= tau {
                    pred += 1;
                    if r.gold_class.is_some() {
                        tp += 1;
                        if r.is_novel {
                            novel_tp += 1;
                        }
                    }
                }
            }
            let prec = if pred == 0 {
                1.0
            } else {
                tp as f64 / pred as f64
            };
            let rec = tp as f64 / total_gold;
            let nov_rec = if ar_novel_gold_total == 0 {
                0.0
            } else {
                novel_tp as f64 / ar_novel_gold_total as f64
            };
            let _ = novel_tot;
            let f1 = if prec + rec == 0.0 {
                0.0
            } else {
                2.0 * prec * rec / (prec + rec)
            };
            if prec >= 0.80 && nov_rec >= 0.60 {
                any_satisfies_arg4 = true;
            }
            if prec >= 0.80 && nov_rec > best_p_ge_080_recall {
                best_p_ge_080_recall = nov_rec;
                best_p_ge_080_tau = tau;
            }
            if f1 > best_f1 {
                best_f1 = f1;
                best_f1_tau = tau;
            }
            if step % 10 == 0 || ((45..=85).contains(&step) && step % 5 == 0) {
                pr_points.push(
                    Json::obj()
                        .put("tau", tau)
                        .put("pred", pred)
                        .put("tp", tp)
                        .put("precision", prec)
                        .put("recall_all", rec)
                        .put("novel_recall", nov_rec)
                        .put("exact_f1", f1),
                );
            }
        }
        let classification = if any_satisfies_arg4 {
            "CALIBRATION_LIMITED"
        } else {
            "RANKING_LIMITED"
        };
        let _ = (
            score_margin,
            ModelKind::A3Logistic,
            ORIG_P0_LEX,
            ORIG_P0_SLOT,
            ORIG_P2_BF,
            ORIG_P4_ASSOC,
            ORIG_P4_SHAPE,
            ORIG_P5_REPAIR,
        );

        Json::obj()
            .put("model", name)
            .put("any_retrospective_tau_satisfies_arg4", any_satisfies_arg4)
            .put("retrospective_cal_o_diagnosis", classification)
            .put("best_f1", best_f1)
            .put("best_f1_tau", best_f1_tau)
            .put(
                "best_novel_recall_subject_to_p_ge_080",
                best_p_ge_080_recall,
            )
            .put("best_p_ge_080_tau", best_p_ge_080_tau)
            .put("score_distributions", Json::Arr(dists))
            .put(
                "valid_nested_dist",
                summarize_dist("VALID_NESTED", &nested_vals),
            )
            .put(
                "lowercase_dist",
                summarize_dist("LOWERCASE_GOLD", &lower_vals),
            )
            .put("pr_curve_samples", Json::Arr(pr_points))
    };

    Json::obj()
        .put("contract", "dv00a3bm.stage-m0-anatomy/v1")
        .put(
            "m0_1_candidate_parity",
            Json::obj()
                .put("ar_fresh_p6_b02_total_cands", ar_total_cands)
                .put("ar_fresh_expected_cands", 12726usize)
                .put("ar_fresh_p6_b02_parity_exact", ar_total_cands == 12726)
                .put("ar_fresh_accessible_supported_1_6", ar_acc_supported)
                .put("ar_fresh_total_supported_1_6", ar_gold_supported)
                .put("ar_fresh_novel_gold_total", ar_novel_gold_total)
                .put("r5_p6_b02_total_cands", r5_total_cands)
                .put("r5_acc_gold", r5_acc_gold),
        )
        .put(
            "m0_2_m0_3_ranking_feasibility",
            Json::obj()
                .put("t11_union_derived_negatives", neg_cnt_union)
                .put("t01_frozen_a3", analyze_ranking("T01_FROZEN_A3", &rows_t01))
                .put(
                    "t11_retrained_a3",
                    analyze_ranking("T11_RETRAINED_A3", &rows_t11),
                ),
        )
        .put(
            "m0_4_parent_clarifications",
            Json::obj()
                .put("r5_5class_argmax_exact_tp", r5_argmax_exact_tp)
                .put("r5_qjoint_ge_050_exact_tp", r5_qjoint_050_exact_tp)
                .put("parent_p0_neg_cap_per_doc", 4usize)
                .put("parent_p6_neg_cap_per_doc", 5usize)
                .put("parent_nc16_label_cap", 10usize)
                .put("w7_original_runon_25k_preserved_as_adversarial", true),
        )
}

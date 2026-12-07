//! R3 — Separate Calibration Responsibilities:
//! 1. Entity-existence calibration (`P(is_entity | x) = 1 - P(NONENTITY | x)`)
//! 2. Conditional-type calibration (`P(type | is_entity, x)` over 4 entity classes)
//!
//! Fits temperatures (`T_exist`, `T_type`) and margin/probability cutoffs strictly on
//! `Split::Calibration` (`480` docs) without inspecting `Split::Eval`, and preserves
//! V01's failed pooled 5-class margin curve alongside the separated curves.

use crate::calibration::calibrate_model;
use crate::candidates::{extract_native_candidates, NativeProposer};
use crate::corpus_synth::{EntityClass, Population, Split};
use crate::discriminators::{softmax, ModelKind, TrainedSuite};
use crate::features::{build_idf_table, DocContext, FeatureScratch};
use crate::json::Json;
use crate::token::SentencePolicy;

fn binary_ece_brier(samples: &[(f64, bool)]) -> (f64, f64) {
    let n = samples.len().max(1) as f64;
    let mut brier = 0.0;
    let mut bins_n = [0usize; 10];
    let mut bins_pos = [0.0f64; 10];
    let mut bins_conf = [0.0f64; 10];
    for &(p, y) in samples {
        let tgt = if y { 1.0 } else { 0.0 };
        brier += (p - tgt) * (p - tgt);
        let b = ((p * 10.0).floor() as usize).clamp(0, 9);
        bins_n[b] += 1;
        bins_conf[b] += p;
        if y {
            bins_pos[b] += 1.0;
        }
    }
    let mut ece = 0.0;
    for b in 0..10 {
        if bins_n[b] > 0 {
            ece += (bins_n[b] as f64 / n)
                * ((bins_pos[b] / bins_n[b] as f64) - (bins_conf[b] / bins_n[b] as f64)).abs();
        }
    }
    (ece, brier / n)
}

fn type4_softmax(logits: &[f64; 5], temp: f64) -> [f64; 4] {
    let scaled = [
        logits[0] / temp,
        logits[1] / temp,
        logits[2] / temp,
        logits[3] / temp,
    ];
    let m = scaled.iter().copied().fold(f64::NEG_INFINITY, f64::max);
    let mut exps = [0.0f64; 4];
    let mut sum = 0.0;
    for c in 0..4 {
        let e = (scaled[c] - m).exp();
        exps[c] = e;
        sum += e;
    }
    for e in &mut exps {
        *e /= sum.max(1e-12);
    }
    exps
}

pub fn run_r3_calibration(
    pop: &Population,
    proposer: &NativeProposer,
    suite: &TrainedSuite,
    policy: SentencePolicy,
) -> Json {
    let idf = build_idf_table(
        &proposer.df,
        proposer.vocab.base_len(),
        proposer.total_train_docs,
    );
    let cal_docs = pop.docs_in_split(Split::Calibration);
    let eval_docs = pop.docs_in_split(Split::Eval);
    let mut scratch = FeatureScratch::new();

    // Preserve V01 pooled calibration failure reference on A3_LOGISTIC.
    let v01_pooled = calibrate_model(suite, ModelKind::A3Logistic, pop, proposer, policy);
    let v01_eval_pooled = crate::scorer::evaluate_model(
        pop,
        proposer,
        suite,
        ModelKind::A3Logistic,
        Some(&v01_pooled),
        false,
        policy,
    );

    let mut collect_samples = |doc_indices: &[usize]| -> Vec<([f64; 5], bool, usize)> {
        let mut out = Vec::new();
        for &di in doc_indices {
            let doc = &pop.docs[di];
            let (toks, sents, cands) = extract_native_candidates(proposer, &doc.text, policy);
            let ctx = DocContext::build(
                &doc.text,
                &toks,
                &sents,
                proposer.vocab.base_len(),
                &idf,
                &proposer.vocab,
            );
            for cand in cands {
                let logits = suite.score_candidate_with_scratch(
                    ModelKind::A3Logistic,
                    &ctx,
                    &cand,
                    &mut scratch,
                );
                let matched = doc
                    .mentions
                    .iter()
                    .find(|m| m.start_byte == cand.start_byte && m.end_byte == cand.end_byte);
                let cls = matched.map_or(EntityClass::NonEntity, |m| m.label);
                out.push((logits, cls.is_entity(), cls.index()));
            }
        }
        out
    };

    let cal_samples = collect_samples(&cal_docs);
    let eval_samples = collect_samples(&eval_docs);
    let eval_total_gold_entities = eval_docs
        .iter()
        .map(|&di| {
            pop.docs[di]
                .mentions
                .iter()
                .filter(|m| m.label.is_entity())
                .count()
        })
        .sum::<usize>();

    // 1. Fit entity-existence temperature T_exist on Calibration only (`1 - P(NONENTITY)`).
    let mut best_t_exist = 1.0f64;
    let mut best_nll_exist = f64::INFINITY;
    for t in [0.25, 0.5, 0.75, 1.0, 1.5, 2.0, 3.0, 5.0] {
        let mut nll = 0.0;
        for (logits, is_ent, _) in &cal_samples {
            let scaled = [
                logits[0] / t,
                logits[1] / t,
                logits[2] / t,
                logits[3] / t,
                logits[4] / t,
            ];
            let p_ent = (1.0 - softmax(&scaled)[4]).clamp(1e-12, 1.0 - 1e-12);
            nll -= if *is_ent {
                p_ent.ln()
            } else {
                (1.0 - p_ent).ln()
            };
        }
        if nll < best_nll_exist {
            best_nll_exist = nll;
            best_t_exist = t;
        }
    }

    let cal_exist_pairs: Vec<(f64, bool)> = cal_samples
        .iter()
        .map(|(logits, is_ent, _)| {
            let s = [
                logits[0] / best_t_exist,
                logits[1] / best_t_exist,
                logits[2] / best_t_exist,
                logits[3] / best_t_exist,
                logits[4] / best_t_exist,
            ];
            (1.0 - softmax(&s)[4], *is_ent)
        })
        .collect();
    let (cal_ece_exist, cal_brier_exist) = binary_ece_brier(&cal_exist_pairs);

    // 2. Fit conditional 4-class type temperature T_type on Calibration positive entities only.
    let cal_ent_samples: Vec<_> = cal_samples.iter().filter(|s| s.1).collect();
    let mut best_t_type = 1.0f64;
    let mut best_nll_type = f64::INFINITY;
    for t in [0.25, 0.5, 0.75, 1.0, 1.5, 2.0, 3.0, 5.0] {
        let mut nll = 0.0;
        for (logits, _, gold_idx) in &cal_ent_samples {
            let p4 = type4_softmax(logits, t);
            nll -= p4[*gold_idx].max(1e-12).ln();
        }
        if nll < best_nll_type {
            best_nll_type = nll;
            best_t_type = t;
        }
    }

    let mut type_ece = 0.0;
    let mut type_brier = 0.0;
    if !cal_ent_samples.is_empty() {
        let mut bins_n = [0usize; 10];
        let mut bins_acc = [0.0f64; 10];
        let mut bins_conf = [0.0f64; 10];
        for &(logits, _, gold_idx) in &cal_ent_samples {
            let p4 = type4_softmax(logits, best_t_type);
            for (c, &p) in p4.iter().enumerate() {
                let tgt = if c == *gold_idx { 1.0 } else { 0.0 };
                type_brier += (p - tgt) * (p - tgt);
            }
            let (pred_t, conf) = p4
                .iter()
                .enumerate()
                .max_by(|a, b| a.1.total_cmp(b.1))
                .map_or((0, 0.25), |(i, &v)| (i, v));
            let bin = ((conf * 10.0).floor() as usize).clamp(0, 9);
            bins_n[bin] += 1;
            bins_conf[bin] += conf;
            if pred_t == *gold_idx {
                bins_acc[bin] += 1.0;
            }
        }
        let n_ent = cal_ent_samples.len() as f64;
        type_brier /= n_ent;
        for b in 0..10 {
            if bins_n[b] > 0 {
                type_ece += (bins_n[b] as f64 / n_ent)
                    * ((bins_acc[b] / bins_n[b] as f64) - (bins_conf[b] / bins_n[b] as f64)).abs();
            }
        }
    }

    // 3. Measure Entity-Existence admission sweep (`tau_exist`) applied cleanly onto Eval (`no Eval tuning`).
    let exist_taus = [0.10, 0.25, 0.50, 0.70, 0.85, 0.95, 0.99];
    let mut exist_curve_rows = Vec::new();
    for &tau in &exist_taus {
        let mut admitted = 0usize;
        let mut tp_exist = 0usize;
        let mut tp_joint = 0usize;
        let mut abstained_gold = 0usize;
        for (logits, is_ent, gold_idx) in &eval_samples {
            let se = [
                logits[0] / best_t_exist,
                logits[1] / best_t_exist,
                logits[2] / best_t_exist,
                logits[3] / best_t_exist,
                logits[4] / best_t_exist,
            ];
            let p_ent = 1.0 - softmax(&se)[4];
            if p_ent >= tau {
                admitted += 1;
                if *is_ent {
                    tp_exist += 1;
                    let p4 = type4_softmax(logits, best_t_type);
                    let pred_t = p4
                        .iter()
                        .enumerate()
                        .max_by(|a, b| a.1.total_cmp(b.1))
                        .map_or(0, |(i, _)| i);
                    if pred_t == *gold_idx {
                        tp_joint += 1;
                    }
                }
            } else if *is_ent {
                abstained_gold += 1;
            }
        }
        let prec = if admitted == 0 {
            0.0
        } else {
            tp_exist as f64 / admitted as f64
        };
        let rec = tp_exist as f64 / eval_total_gold_entities.max(1) as f64;
        let ef1 = if prec + rec == 0.0 {
            0.0
        } else {
            2.0 * prec * rec / (prec + rec)
        };
        let jp = if admitted == 0 {
            0.0
        } else {
            tp_joint as f64 / admitted as f64
        };
        let jr = tp_joint as f64 / eval_total_gold_entities.max(1) as f64;
        let jf1 = if jp + jr == 0.0 {
            0.0
        } else {
            2.0 * jp * jr / (jp + jr)
        };
        exist_curve_rows.push(
            Json::obj()
                .put("tau_exist", tau)
                .put("eval_admitted_candidates", admitted)
                .put(
                    "eval_admitted_share_of_all_cands",
                    admitted as f64 / eval_samples.len().max(1) as f64,
                )
                .put("admitted_precision", prec)
                .put("admitted_recall", rec)
                .put("exact_f1", ef1)
                .put("joint_typed_f1", jr.min(jf1).max(jf1))
                .put("gold_entities_abstained", abstained_gold),
        );
    }

    // 4. Conditional Type-Confidence sweep (on candidates admitted at `tau_exist = 0.50`, sweeping `tau_type`).
    let type_taus = [0.0, 0.50, 0.80, 0.90, 0.95, 0.99];
    let mut type_curve_rows = Vec::new();
    for &tau_t in &type_taus {
        let mut adm_base = 0usize;
        let mut kept_typed = 0usize;
        let mut matched_ent = 0usize;
        let mut correct_type = 0usize;
        for (logits, is_ent, gold_idx) in &eval_samples {
            let se = [
                logits[0] / best_t_exist,
                logits[1] / best_t_exist,
                logits[2] / best_t_exist,
                logits[3] / best_t_exist,
                logits[4] / best_t_exist,
            ];
            let p_ent = 1.0 - softmax(&se)[4];
            if p_ent < 0.50 {
                continue;
            }
            adm_base += 1;
            let p4 = type4_softmax(logits, best_t_type);
            let (pred_t, conf_t) = p4
                .iter()
                .enumerate()
                .max_by(|a, b| a.1.total_cmp(b.1))
                .map_or((0, 0.25), |(i, &v)| (i, v));
            if conf_t >= tau_t {
                kept_typed += 1;
                if *is_ent {
                    matched_ent += 1;
                    if pred_t == *gold_idx {
                        correct_type += 1;
                    }
                }
            }
        }
        type_curve_rows.push(
            Json::obj()
                .put("tau_type", tau_t)
                .put("admitted_pool", adm_base)
                .put("typed_retained", kept_typed)
                .put(
                    "type_coverage_of_admitted",
                    kept_typed as f64 / adm_base.max(1) as f64,
                )
                .put(
                    "conditional_typing_acc",
                    correct_type as f64 / matched_ent.max(1) as f64,
                )
                .put("type_abstention_count", adm_base.saturating_sub(kept_typed)),
        );
    }

    Json::obj()
        .put("contract", "dv00a2r.separate-calibration-r3/v1")
        .put("natural_language_transfer_claim", false)
        .put("calibrated_on", "Split::Calibration (480 docs)")
        .put(
            "evaluated_on",
            "Split::Eval (960 docs, zero threshold tuning on Eval)",
        )
        .put(
            "preserved_v01_pooled_margin_failure",
            Json::Arr(
                v01_eval_pooled
                    .risk_coverage
                    .iter()
                    .map(|&(tc, ac, abst, ef1, jf1, _)| {
                        Json::obj()
                            .put("cal_target_cov", tc)
                            .put("eval_actual_cov", ac)
                            .put("eval_abstention", abst)
                            .put("eval_exact_f1", ef1)
                            .put("eval_joint_f1", jf1)
                    })
                    .collect(),
            ),
        )
        .put(
            "entity_existence_calibration",
            Json::obj()
                .put("frozen_t_exist", best_t_exist)
                .put("cal_ece_exist", cal_ece_exist)
                .put("cal_brier_exist", cal_brier_exist)
                .put("eval_sweep", Json::Arr(exist_curve_rows)),
        )
        .put(
            "conditional_type_calibration",
            Json::obj()
                .put("frozen_t_type", best_t_type)
                .put("cal_ece_type", type_ece)
                .put("cal_brier_type", type_brier)
                .put("eval_sweep_at_tau_exist_0_50", Json::Arr(type_curve_rows)),
        )
}

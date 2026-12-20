//! Calibration & abstention module strictly frozen on `Split::Calibration` BEFORE
//! touching locked `Split::Eval`.
//!
//! Fits temperature / margin scaling on calibration candidates and derives deterministic
//! abstention thresholds targeting `100%`, `90%`, `75%`, `50%`, and `25%` calibration coverage,
//! plus `NONENTITY`-rejection margin cutoffs.

use crate::candidates::{extract_native_candidates, NativeProposer};
use crate::corpus_synth::{Population, Split, NUM_CLASSES};
use crate::discriminators::{argmax, score_margin, softmax, ModelKind, TrainedSuite};
use crate::features::{build_idf_table, DocContext, FeatureScratch};
use crate::json::Json;
use crate::token::SentencePolicy;

pub const TARGET_COVERAGES: [f64; 5] = [1.0, 0.90, 0.75, 0.50, 0.25];

#[derive(Clone, Debug)]
pub struct CalibratedThresholds {
    pub model: &'static str,
    pub temperature: f64,
    /// `(target_coverage, margin_cutoff, cal_actual_coverage, cal_accuracy)`.
    pub curve_cutoffs: Vec<(f64, f64, f64, f64)>,
    pub cal_ece: f64,
    pub cal_brier: f64,
}

pub fn calibrate_model(
    suite: &TrainedSuite,
    model: ModelKind,
    pop: &Population,
    proposer: &NativeProposer,
    policy: SentencePolicy,
) -> CalibratedThresholds {
    let idf = build_idf_table(
        &proposer.df,
        proposer.vocab.base_len(),
        proposer.total_train_docs,
    );
    let cal_docs = pop.docs_in_split(Split::Calibration);
    let mut scratch = FeatureScratch::new();

    let mut samples: Vec<([f64; NUM_CLASSES], usize)> = Vec::new();
    for &di in &cal_docs {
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
            let logits = suite.score_candidate_with_scratch(model, &ctx, &cand, &mut scratch);
            let true_label = doc
                .mentions
                .iter()
                .find(|m| m.start_byte == cand.start_byte && m.end_byte == cand.end_byte)
                .map_or(crate::corpus_synth::EntityClass::NonEntity, |m| m.label);
            samples.push((logits, true_label.index()));
        }
    }

    // 1D deterministic grid search for temperature minimizing calibration NLL.
    let mut best_temp = 1.0f64;
    let mut best_nll = f64::INFINITY;
    for t_step in [0.25, 0.5, 0.75, 1.0, 1.5, 2.0, 3.0, 5.0] {
        let mut nll = 0.0;
        for (logits, gold) in &samples {
            let scaled = [
                logits[0] / t_step,
                logits[1] / t_step,
                logits[2] / t_step,
                logits[3] / t_step,
                logits[4] / t_step,
            ];
            let probs = softmax(&scaled);
            nll -= probs[*gold].max(1e-12).ln();
        }
        if nll < best_nll {
            best_nll = nll;
            best_temp = t_step;
        }
    }

    // Compute calibrated confidence margins `(margin, correct)` sorted descending.
    let mut scored: Vec<(f64, bool, [f64; NUM_CLASSES], usize)> = samples
        .iter()
        .map(|(logits, gold)| {
            let scaled = [
                logits[0] / best_temp,
                logits[1] / best_temp,
                logits[2] / best_temp,
                logits[3] / best_temp,
                logits[4] / best_temp,
            ];
            let probs = softmax(&scaled);
            let margin = score_margin(&probs);
            let pred = argmax(&probs);
            (margin, pred == *gold, probs, *gold)
        })
        .collect();

    scored.sort_by(|a, b| b.0.total_cmp(&a.0));

    let total = scored.len().max(1);
    let mut curve_cutoffs = Vec::with_capacity(TARGET_COVERAGES.len());
    for &cov in &TARGET_COVERAGES {
        if (cov - 1.0).abs() < 1e-9 {
            let correct = scored.iter().filter(|x| x.1).count();
            curve_cutoffs.push((1.0, -1.0, 1.0, correct as f64 / total as f64));
        } else {
            let keep_idx = ((total as f64 * cov).round() as usize)
                .saturating_sub(1)
                .min(total - 1);
            let cutoff = scored[keep_idx].0;
            let retained: Vec<_> = scored.iter().filter(|x| x.0 >= cutoff).collect();
            let corr = retained.iter().filter(|x| x.1).count();
            curve_cutoffs.push((
                cov,
                cutoff,
                retained.len() as f64 / total as f64,
                corr as f64 / retained.len().max(1) as f64,
            ));
        }
    }

    // Compute 10-bin ECE & multiclass Brier score on Calibration.
    let mut brier = 0.0;
    let mut bins_n = [0usize; 10];
    let mut bins_acc = [0.0f64; 10];
    let mut bins_conf = [0.0f64; 10];
    for (_, correct, probs, gold) in &scored {
        let mut b = 0.0;
        for (c, &prob) in probs.iter().enumerate().take(NUM_CLASSES) {
            let target = if c == *gold { 1.0 } else { 0.0 };
            b += (prob - target) * (prob - target);
        }
        brier += b;
        let conf = probs.iter().copied().fold(0.0f64, f64::max);
        let bin = ((conf * 10.0).floor() as usize).min(9);
        bins_n[bin] += 1;
        bins_conf[bin] += conf;
        if *correct {
            bins_acc[bin] += 1.0;
        }
    }
    brier /= total as f64;
    let mut ece = 0.0;
    for b in 0..10 {
        if bins_n[b] > 0 {
            ece += (bins_n[b] as f64 / total as f64)
                * ((bins_acc[b] / bins_n[b] as f64) - (bins_conf[b] / bins_n[b] as f64)).abs();
        }
    }

    CalibratedThresholds {
        model: model.as_str(),
        temperature: best_temp,
        curve_cutoffs,
        cal_ece: ece,
        cal_brier: brier,
    }
}

pub fn calibration_to_json(cals: &[CalibratedThresholds]) -> Json {
    Json::Arr(
        cals.iter()
            .map(|c| {
                Json::obj()
                    .put("model", c.model)
                    .put("frozen_temperature", c.temperature)
                    .put("cal_ece", c.cal_ece)
                    .put("cal_brier", c.cal_brier)
                    .put(
                        "frozen_coverage_cutoffs",
                        Json::Arr(
                            c.curve_cutoffs
                                .iter()
                                .map(|&(tc, cut, act_cov, acc)| {
                                    Json::obj()
                                        .put("target_coverage", tc)
                                        .put("margin_cutoff", cut)
                                        .put("cal_actual_coverage", act_cov)
                                        .put("cal_accuracy", acc)
                                })
                                .collect(),
                        ),
                    )
            })
            .collect(),
    )
}

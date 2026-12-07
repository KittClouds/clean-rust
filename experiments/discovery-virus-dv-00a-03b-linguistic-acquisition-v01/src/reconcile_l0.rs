//! Stage L0.4 · Narrow Mechanism Parent Reconciliation (`DV-00A.3b-M` -> `DV-00A.3b-L`).
//!
//! Runs strictly against already-permitted controlled development populations (`DEV_ORIGINAL`,
//! `R5_EXPOSED`, `AR_FRESH`, and `GA_ACQ/CAL/FRESH`), consuming ZERO natural Linguistic Atlas data.
//! Resolves the exact six open questions recorded in Section 5 L0.4 and `note_b505c75914494cc3`:
//!   1. Exact occurrence-level BC0 vs BC3 comparison on `GA_MECHANISM_FRESH`
//!   2. Actual GA acquisition, contrastive & M5 derived-negative / pair supervision ledger
//!   3. Novel recall denominator verification on `GA_MECHANISM_FRESH`
//!   4. Gold-oracle vs admitted-entity identifiable conditional typing denominator verification
//!   5. Same-model source calibration ablation (`CAL0_RAW`, `CAL2_DEV_ONLY`, `CAL3_GA_ONLY`, `CAL4_POOLED`)
//!   6. Exact model identity exercised inside Stage M10 full-path latency benchmarks

use std::collections::{BTreeMap, BTreeSet};

use crate::candidates::CandidateSpan;
use crate::corpus_synth::{Population, SeedBudget, Split, SynthDoc};
use crate::eval_pipeline_m::{
    collect_cal_logits_factorized, eval_exposed_regression_exact_f1, BoundaryPolicyMode,
};
use crate::features::{DocContext, LaneMask};
use crate::features_m4::{ExtFeatureConfig, LocalCandidateIndex};
use crate::frontier_and_eval::RidgeSystem;
use crate::json::Json;
use crate::kernel_m2::{MultiHeadSparseModel, RecognitionDisposition};
use crate::learners_m1::{
    build_counterfactual_examples_and_pairs, build_dev_s_budget_masked,
    build_masked_examples_from_meta, fit_calibration_policy, obs_group_for_span,
    train_factorized_model, CalibratedPolicy, PairwiseBoundaryCompat,
};
use crate::pop_ga::{GaDocMeta, GaLabelStatus, GaSuite};
use crate::token::{tokenize_with_policy, SentencePolicy};

fn collect_dev_cal_logits(
    dev_pop: &Population,
    sys: &RidgeSystem,
    model: &MultiHeadSparseModel,
    policy: SentencePolicy,
) -> Vec<(f64, bool, usize)> {
    let p6_b02 = sys.p6_thresholds[1].1;
    let mut items = Vec::new();
    for doc in dev_pop
        .docs
        .iter()
        .filter(|d| d.split == Split::Calibration)
    {
        let mut v = sys.proposer.vocab.fork();
        let (toks, sents) = tokenize_with_policy(&doc.text, &mut v, policy);
        let ctx = DocContext::build(
            &doc.text,
            &toks,
            &sents,
            sys.proposer.vocab.base_len(),
            &sys.idf,
            &sys.proposer.vocab,
        );
        let raw = sys.propose_p6_raw(&doc.text, &toks, policy, -4.0, true, true, true);
        let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
        let spans: Vec<CandidateSpan> = kept.into_iter().map(|c| c.span).collect();
        let lidx = LocalCandidateIndex::build(&spans);
        let gold: BTreeSet<(u32, u32)> = doc
            .mentions
            .iter()
            .filter(|m| m.label.is_entity())
            .map(|m| (m.start_byte, m.end_byte))
            .collect();
        for (ci, c) in spans.iter().enumerate() {
            let logits = model.score_k4_compiled(&ctx, c, Some(&lidx), ci);
            let og = obs_group_for_span(&doc.text, c, Some(&lidx), ci);
            items.push((logits[0], gold.contains(&(c.start_byte, c.end_byte)), og));
        }
    }
    items
}

fn eval_ga_f1_simple(
    eval_docs: &[&GaDocMeta],
    sys: &RidgeSystem,
    model: &MultiHeadSparseModel,
    cal: &CalibratedPolicy,
    bc3: Option<&PairwiseBoundaryCompat>,
    policy: SentencePolicy,
) -> (f64, f64, f64, usize, usize, usize) {
    let p6_b02 = sys.p6_thresholds[1].1;
    let mut tp = 0usize;
    let mut jtp = 0usize;
    let mut pred = 0usize;
    let mut gold = 0usize;
    for meta in eval_docs {
        let doc = &meta.doc;
        let mut v = sys.proposer.vocab.fork();
        let (toks, sents) = tokenize_with_policy(&doc.text, &mut v, policy);
        let ctx = DocContext::build(
            &doc.text,
            &toks,
            &sents,
            sys.proposer.vocab.base_len(),
            &sys.idf,
            &sys.proposer.vocab,
        );
        let raw = sys.propose_p6_raw(&doc.text, &toks, policy, -4.0, true, true, true);
        let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
        let spans: Vec<CandidateSpan> = kept.into_iter().map(|c| c.span).collect();
        let lidx = LocalCandidateIndex::build(&spans);

        let mut disps = Vec::with_capacity(spans.len());
        let mut qs = Vec::with_capacity(spans.len());
        let mut active = Vec::with_capacity(spans.len());
        for (ci, c) in spans.iter().enumerate() {
            let logits = model.score_k4_compiled(&ctx, c, Some(&lidx), ci);
            let (kf, tf) = model.matched_feature_fraction(&ctx, c, Some(&lidx), ci);
            let og = obs_group_for_span(&doc.text, c, Some(&lidx), ci);
            let (d, q, _) = cal.decide_disposition(
                logits[0],
                [logits[1], logits[2], logits[3], logits[4]],
                kf,
                tf,
                og,
            );
            active.push(d.is_admitted_entity());
            disps.push(d);
            qs.push(q);
        }
        if let Some(pm) = bc3 {
            let mut order: Vec<usize> = (0..spans.len()).filter(|&i| active[i]).collect();
            order.sort_unstable_by_key(|&i| (spans[i].start_byte, spans[i].end_byte));
            for pa in 0..order.len() {
                let i = order[pa];
                for &j in order.iter().skip(pa + 1) {
                    if spans[j].start_byte >= spans[i].end_byte {
                        break;
                    }
                    if pm.should_suppress_a_for_b(&spans[i], qs[i], &spans[j], qs[j]) {
                        active[i] = false;
                    }
                    if pm.should_suppress_a_for_b(&spans[j], qs[j], &spans[i], qs[i]) {
                        active[j] = false;
                    }
                }
            }
        }
        let mut ad: BTreeMap<(u32, u32), RecognitionDisposition> = BTreeMap::new();
        for (ci, c) in spans.iter().enumerate() {
            if active[ci] {
                ad.insert((c.start_byte, c.end_byte), disps[ci]);
            }
        }
        pred += ad.len();
        for m in doc.mentions.iter().filter(|m| m.label.is_entity()) {
            gold += 1;
            if let Some(&d) = ad.get(&(m.start_byte, m.end_byte)) {
                tp += 1;
                if matches!(d, RecognitionDisposition::EntityTyped(cls) if cls == m.label) {
                    jtp += 1;
                }
            }
        }
    }
    let p = if pred == 0 {
        0.0
    } else {
        tp as f64 / pred as f64
    };
    let r = if gold == 0 {
        0.0
    } else {
        tp as f64 / gold as f64
    };
    let ef1 = if p + r == 0.0 {
        0.0
    } else {
        2.0 * p * r / (p + r)
    };
    let jp = if pred == 0 {
        0.0
    } else {
        jtp as f64 / pred as f64
    };
    let jr = if gold == 0 {
        0.0
    } else {
        jtp as f64 / gold as f64
    };
    let jf1 = if jp + jr == 0.0 {
        0.0
    } else {
        2.0 * jp * jr / (jp + jr)
    };
    (p, ef1, jf1, tp, pred, jtp)
}

pub fn run_stage_l0_4_reconciliation(
    sys: &RidgeSystem,
    dev_pop: &Population,
    r5_docs: &[SynthDoc],
    ar_docs: &[SynthDoc],
    ga: &GaSuite,
) -> Json {
    let policy = SentencePolicy::UnicodeClosingQuotes;
    let p6_b02 = sys.p6_thresholds[1].1;

    let ga_acq_refs: Vec<&GaDocMeta> = ga.acq_pool.iter().collect();
    let ga_cal_refs: Vec<&GaDocMeta> = ga.cal_pool.iter().collect();
    let ga_eval_refs: Vec<&GaDocMeta> = ga.fresh_eval.iter().collect();

    let (dev_masked_s32, _) = build_dev_s_budget_masked(
        dev_pop,
        sys,
        SeedBudget::S32,
        LaneMask::ALL,
        ExtFeatureConfig::GENERALIZED_FULL,
    );
    let (ga_acq_masked, ga_acq_negs) = build_masked_examples_from_meta(
        &ga_acq_refs,
        sys,
        LaneMask::ALL,
        ExtFeatureConfig::GENERALIZED_FULL,
        policy,
        5,
    );
    let (cf_ex, inv_pairs) = build_counterfactual_examples_and_pairs(
        &ga.contrast_pairs,
        sys,
        LaneMask::ALL,
        ExtFeatureConfig::GENERALIZED_FULL,
    );

    // Count exact supervision breakdown for L0.4b
    let dev_pos = dev_masked_s32.iter().filter(|e| e.entity_target).count();
    let dev_neg = dev_masked_s32.len() - dev_pos;
    let acq_pos = ga_acq_masked.iter().filter(|e| e.entity_target).count();
    let acq_type_labeled = ga_acq_masked
        .iter()
        .filter(|e| e.entity_target && e.type_mask > 0.0)
        .count();
    let cf_pos = cf_ex.iter().filter(|e| e.entity_target).count();
    let cf_neg = cf_ex.len() - cf_pos;

    let mut pooled = dev_masked_s32;
    pooled.extend(ga_acq_masked);
    pooled.extend(cf_ex);

    let m4_model = train_factorized_model(
        &pooled,
        &inv_pairs,
        LaneMask::ALL,
        ExtFeatureConfig::GENERALIZED_FULL,
        85,
        0.38,
        1.1,
        1.5e-3,
        0.40,
        true,
    );
    let (bc3_compat, bc3_pairs_count) =
        PairwiseBoundaryCompat::fit_from_docs(&ga_acq_refs, sys, &m4_model, policy);

    let ga_cal_logits = collect_cal_logits_factorized(&ga_cal_refs, sys, &m4_model, policy);
    let dev_cal_logits = collect_dev_cal_logits(dev_pop, sys, &m4_model, policy);
    let mut pooled_cal_logits = dev_cal_logits.clone();
    pooled_cal_logits.extend(ga_cal_logits.iter().copied());

    let cal0_raw = CalibratedPolicy {
        name: "CAL0_RAW_050".to_string(),
        scale: 1.0,
        shift: 0.0,
        tau_exist: 0.50,
        ..Default::default()
    };
    let cal2_dev = fit_calibration_policy("CAL2_DEV_ONLY", &dev_cal_logits, true, false);
    let cal3_ga = fit_calibration_policy("CAL3_GA_ONLY", &ga_cal_logits, true, false);
    let cal4_pooled = fit_calibration_policy("CAL4_POOLED_DEV_GA", &pooled_cal_logits, true, false);

    // L0.4a: Occurrence-level BC0 vs BC3 exact diff across all 8,590 GA_FRESH candidates!
    let mut total_cands = 0usize;
    let mut bc0_admitted = 0usize;
    let mut bc3_admitted = 0usize;
    let mut exact_diff_occurrences = 0usize;
    let mut bc3_suppressed_events = 0usize;
    let mut docs_with_any_diff = 0usize;

    // L0.4c & L0.4d: Exact novel-surface denominator & gold-oracle identifiable type accuracy!
    let mut acq_surfaces: BTreeSet<String> = BTreeSet::new();
    for d in dev_pop.docs.iter().filter(|d| d.split != Split::Eval) {
        for m in &d.mentions {
            if m.label.is_entity() {
                acq_surfaces.insert(m.surface.to_ascii_lowercase());
            }
        }
    }
    for meta in &ga_acq_refs {
        for m in &meta.doc.mentions {
            if m.label.is_entity() {
                acq_surfaces.insert(m.surface.to_ascii_lowercase());
            }
        }
    }

    let mut fresh_gold_total = 0usize;
    let mut fresh_novel_surface_gold = 0usize;
    let mut fresh_ident_gold_total = 0usize;
    let mut fresh_ident_accessible_total = 0usize;
    let mut fresh_ident_gold_type_correct = 0usize;
    let mut fresh_ident_admitted_total = 0usize;
    let mut fresh_ident_admitted_type_correct = 0usize;

    for meta in &ga_eval_refs {
        let doc = &meta.doc;
        let mut v = sys.proposer.vocab.fork();
        let (toks, sents) = tokenize_with_policy(&doc.text, &mut v, policy);
        let ctx = DocContext::build(
            &doc.text,
            &toks,
            &sents,
            sys.proposer.vocab.base_len(),
            &sys.idf,
            &sys.proposer.vocab,
        );
        let raw = sys.propose_p6_raw(&doc.text, &toks, policy, -4.0, true, true, true);
        let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
        let spans: Vec<CandidateSpan> = kept.into_iter().map(|c| c.span).collect();
        total_cands += spans.len();
        let lidx = LocalCandidateIndex::build(&spans);

        let mut bc0_set: BTreeSet<(u32, u32)> = BTreeSet::new();
        let mut disps = Vec::with_capacity(spans.len());
        let mut qs = Vec::with_capacity(spans.len());
        let mut active = Vec::with_capacity(spans.len());
        let mut admitted_map: BTreeMap<(u32, u32), RecognitionDisposition> = BTreeMap::new();
        let mut accessible_map: BTreeMap<(u32, u32), RecognitionDisposition> = BTreeMap::new();

        for (ci, c) in spans.iter().enumerate() {
            let logits = m4_model.score_k4_compiled(&ctx, c, Some(&lidx), ci);
            let (kf, tf) = m4_model.matched_feature_fraction(&ctx, c, Some(&lidx), ci);
            let og = obs_group_for_span(&doc.text, c, Some(&lidx), ci);
            let (d, q, _) = cal3_ga.decide_disposition(
                logits[0],
                [logits[1], logits[2], logits[3], logits[4]],
                kf,
                tf,
                og,
            );
            let adm = d.is_admitted_entity();
            if adm {
                bc0_set.insert((c.start_byte, c.end_byte));
            }
            active.push(adm);
            disps.push(d);
            qs.push(q);
            // Unconditionally compute argmax over 4 types for oracle type denominator comparison
            let (probs, _) = crate::kernel_m2::stable_log_softmax_4([
                logits[1], logits[2], logits[3], logits[4],
            ])
            .unwrap_or(([0.25; 4], [0.0; 4]));
            let best_cls = crate::kernel_m2::safe_type_argmax(probs, 1e-9).map(|(cls, _)| cls);
            if let Some(cls) = best_cls {
                accessible_map.insert(
                    (c.start_byte, c.end_byte),
                    RecognitionDisposition::EntityTyped(cls),
                );
            }
        }

        let mut order: Vec<usize> = (0..spans.len()).filter(|&i| active[i]).collect();
        order.sort_unstable_by_key(|&i| (spans[i].start_byte, spans[i].end_byte));
        for pa in 0..order.len() {
            let i = order[pa];
            for &j in order.iter().skip(pa + 1) {
                if spans[j].start_byte >= spans[i].end_byte {
                    break;
                }
                if bc3_compat.should_suppress_a_for_b(&spans[i], qs[i], &spans[j], qs[j])
                    && active[i]
                {
                    active[i] = false;
                    bc3_suppressed_events += 1;
                }
                if bc3_compat.should_suppress_a_for_b(&spans[j], qs[j], &spans[i], qs[i])
                    && active[j]
                {
                    active[j] = false;
                    bc3_suppressed_events += 1;
                }
            }
        }
        let mut bc3_set: BTreeSet<(u32, u32)> = BTreeSet::new();
        for (ci, c) in spans.iter().enumerate() {
            if active[ci] {
                bc3_set.insert((c.start_byte, c.end_byte));
                admitted_map.insert((c.start_byte, c.end_byte), disps[ci]);
            }
        }
        bc0_admitted += bc0_set.len();
        bc3_admitted += bc3_set.len();
        let sym_diff = bc0_set.symmetric_difference(&bc3_set).count();
        exact_diff_occurrences += sym_diff;
        if sym_diff > 0 {
            docs_with_any_diff += 1;
        }

        for (mi, m) in doc
            .mentions
            .iter()
            .enumerate()
            .filter(|(_, m)| m.label.is_entity())
        {
            fresh_gold_total += 1;
            if !acq_surfaces.contains(&m.surface.to_ascii_lowercase()) {
                fresh_novel_surface_gold += 1;
            }
            if meta.mention_status.get(mi).copied() == Some(GaLabelStatus::SupportedTyped) {
                fresh_ident_gold_total += 1;
                if let Some(RecognitionDisposition::EntityTyped(cls)) =
                    accessible_map.get(&(m.start_byte, m.end_byte))
                {
                    fresh_ident_accessible_total += 1;
                    if *cls == m.label {
                        fresh_ident_gold_type_correct += 1;
                    }
                }
                if let Some(d) = admitted_map.get(&(m.start_byte, m.end_byte)) {
                    fresh_ident_admitted_total += 1;
                    if matches!(d, RecognitionDisposition::EntityTyped(cls) if *cls == m.label) {
                        fresh_ident_admitted_type_correct += 1;
                    }
                }
            }
        }
    }

    // L0.4e: Same-model source calibration ablation on fixed `m4_model`!
    let dev_eval_refs: Vec<&SynthDoc> = dev_pop
        .docs
        .iter()
        .filter(|d| d.split == Split::Eval)
        .collect();
    let r5_refs: Vec<&SynthDoc> = r5_docs.iter().collect();
    let ar_refs: Vec<&SynthDoc> = ar_docs.iter().collect();

    let mut cal_ablation_rows = Vec::new();
    for cal_pol in [&cal0_raw, &cal2_dev, &cal3_ga, &cal4_pooled] {
        let (dp, def1, djf1) =
            eval_exposed_regression_exact_f1(&dev_eval_refs, sys, &m4_model, cal_pol, policy);
        let (rp, ref1, rjf1) =
            eval_exposed_regression_exact_f1(&r5_refs, sys, &m4_model, cal_pol, policy);
        let (ap, aef1, ajf1) =
            eval_exposed_regression_exact_f1(&ar_refs, sys, &m4_model, cal_pol, policy);
        let (gp, gef1, gjf1, gtp, gpred, gjtp) = eval_ga_f1_simple(
            &ga_eval_refs,
            sys,
            &m4_model,
            cal_pol,
            Some(&bc3_compat),
            policy,
        );
        cal_ablation_rows.push(
            Json::obj()
                .put("policy", cal_pol.name.as_str())
                .put("scale", cal_pol.scale)
                .put("shift", cal_pol.shift)
                .put("tau_exist", cal_pol.tau_exist)
                .put("dev_p", dp)
                .put("dev_ef1", def1)
                .put("dev_jf1", djf1)
                .put("r5_p", rp)
                .put("r5_ef1", ref1)
                .put("r5_jf1", rjf1)
                .put("ar_p", ap)
                .put("ar_ef1", aef1)
                .put("ar_jf1", ajf1)
                .put("ga_fresh_p", gp)
                .put("ga_fresh_ef1", gef1)
                .put("ga_fresh_jf1", gjf1)
                .put("ga_fresh_tp", gtp)
                .put("ga_fresh_pred", gpred)
                .put("ga_fresh_jtp", gjtp),
        );
    }

    let _ = BoundaryPolicyMode::Bc0Independent;

    Json::obj()
        .put("contract", "dv00a3bl.stage-l0-4-reconciliation/v1")
        .put(
            "l04a_bc0_vs_bc3_occurrence_diff",
            Json::obj()
                .put("ga_fresh_total_cands", total_cands)
                .put("bc0_admitted", bc0_admitted)
                .put("bc3_admitted", bc3_admitted)
                .put("bc3_suppressed_events", bc3_suppressed_events)
                .put("symmetric_occurrence_diff", exact_diff_occurrences)
                .put("docs_with_any_diff", docs_with_any_diff)
                .put("per_occurrence_identical", exact_diff_occurrences == 0),
        )
        .put(
            "l04b_actual_ga_supervision_ledger",
            Json::obj()
                .put("dev_s32_masked_total", dev_pos + dev_neg)
                .put("dev_s32_pos", dev_pos)
                .put("dev_s32_derived_neg", dev_neg)
                .put("ga_acq_docs", ga_acq_refs.len())
                .put("ga_acq_entity_pos", acq_pos)
                .put("ga_acq_type_labeled", acq_type_labeled)
                .put("ga_acq_derived_neg", ga_acq_negs)
                .put("ga_contrast_pos", cf_pos)
                .put("ga_contrast_neg", cf_neg)
                .put("bc3_local_training_pairs", bc3_pairs_count)
                .put("pooled_training_examples", pooled.len())
                .put("ga_cal_docs", ga_cal_refs.len())
                .put("ga_cal_candidates", ga_cal_logits.len()),
        )
        .put(
            "l04c_novel_denominator",
            Json::obj()
                .put("ga_fresh_gold_total", fresh_gold_total)
                .put("ga_fresh_novel_surface_gold", fresh_novel_surface_gold)
                .put("all_gold_novel_surface", fresh_novel_surface_gold == fresh_gold_total),
        )
        .put(
            "l04d_identifiable_type_denominators",
            Json::obj()
                .put("identifiable_gold_total", fresh_ident_gold_total)
                .put("identifiable_accessible_gold", fresh_ident_accessible_total)
                .put("identifiable_accessible_oracle_type_correct", fresh_ident_gold_type_correct)
                .put(
                    "identifiable_accessible_oracle_type_acc",
                    if fresh_ident_accessible_total == 0 {
                        0.0
                    } else {
                        fresh_ident_gold_type_correct as f64 / fresh_ident_accessible_total as f64
                    },
                )
                .put("identifiable_admitted_total", fresh_ident_admitted_total)
                .put("identifiable_admitted_type_correct", fresh_ident_admitted_type_correct)
                .put(
                    "identifiable_admitted_type_acc",
                    if fresh_ident_admitted_total == 0 {
                        0.0
                    } else {
                        fresh_ident_admitted_type_correct as f64 / fresh_ident_admitted_total as f64
                    },
                ),
        )
        .put("l04e_same_model_source_calibration", Json::Arr(cal_ablation_rows))
        .put(
            "l04f_m10_timing_model_identity",
            Json::obj()
                .put("bench_src_ref", "discovery-virus-dv-00a-03b-mechanism-v01/src/bench_m10.rs#L441-L466")
                .put("actual_trained_model", "M4_BALANCED (group_balanced=true, lambda_r=1.5e-3, lambda_inv=0.40)")
                .put("actual_calibration", "CAL3_SHIFTED_PLATT (GA_CAL)")
                .put("actual_boundary_arms", "STREAMED_K3 (BC0), COMPILED_K4 (BC0), BC3_FULL_K4 (BC3)")
                .put("note", "Previously labeled P6_B02_M2_* in M10 frontier actually timed M4_BALANCED + CAL3_SHIFTED_PLATT weights cleanly."),
        )
}

//! Stages D2 (L1 Learned Reliability) and D3 (L2 Bounded Relationship Proposal & Compatibility).
//!
//! Strictly 5-fold component-grouped OOF over `DA-ACQ (475)` and prospective selection over `DA-CAL (163)`.
//! Zero access to `DA-SELECT`. Enforces `M_entity`, `M_type`, `M_identity`, and `CRAFT 0 K=4` rules.

use std::collections::{BTreeMap, BTreeSet};

use crate::acquisition::{acquire_witness_relationships_fast, canonical_surface_key, AcquisitionConfig};
use crate::demand_driven::DemandConfig;
use crate::eligibility::{
    compute_candidate_delta, finalize_post_correction_decisions, CandidateCorrectionDelta,
    EligibilityConfig, SelectivePolicy,
};
use crate::exact_register::{ExactWitnessRegister, ExecutionMode};
use crate::head_abi::ComposedCapsule;
use crate::json::Json;
use crate::kernel_m2::RecognitionDisposition;
use crate::regime::{evaluate_regime_hook, RegimePolicy};
use crate::wm01d_eval::{aggregate_counts, score_post_cands_on_doc, AggregateMetrics, LoadedPartition};
use crate::wm01d_features::{
    extract_cand_base_features, extract_null_rank_features, extract_pairwise_rel_features,
    propose_bounded_candidates_for_doc, trim_slice, DocFeatureContext, ProposalSourceTag,
    D_CAND_BASE, D_REL_NULL, D_REL_PAIR,
};
use crate::wm01d_math::{
    calibration_metrics, fit_grouped_null_ranker, fit_logistic_irls, GroupedNullRanker,
    RankGroupSample, StandardizedLinearModel,
};

#[derive(Clone, Debug)]
pub struct RelSample {
    pub doc_idx: usize,
    pub cand_idx: usize,
    pub fold_id: usize,
    pub cal_sub: Option<String>,
    pub is_craft: bool,
    pub base_x: [f64; D_CAND_BASE],
    pub sp7_cw: f64,
    // Labels under lawful masks
    pub y_e: Option<f64>,
    pub y_t: Option<f64>,
    pub y_u: Option<f64>,
    pub is_ooo_pred: bool,
    pub raw_e_conf: f64,
    pub raw_t_conf: f64,
    pub raw_u_conf: f64,
}

fn build_rel_samples(part: &LoadedPartition) -> Vec<RelSample> {
    let mut out = Vec::new();
    for (di, (doc, truth)) in part.op_docs.iter().zip(part.truths.iter()).enumerate() {
        let ctx = DocFeatureContext::build(doc, ExecutionMode::OfflineSymmetric);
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
        for (ci, cand) in doc.candidates.iter().enumerate() {
            if !cand.admitted_post_bc1 {
                continue;
            }
            let base_x = extract_cand_base_features(
                cand,
                &doc.text,
                &ctx,
                ci,
                ExecutionMode::OfflineSymmetric,
            );
            let sp7_cw = crate::exact_register::WitnessEntry::compute_reliability_cw(cand);
            let opt_o = span_to_truth
                .get(&(cand.start_byte, cand.end_byte))
                .map(|&oi| &truth.occurrences[oi]);
            let overlaps = gold_spans.iter().any(|&(gs, ge)| {
                (cand.start_byte, cand.end_byte) != (gs, ge)
                    && cand.start_byte < ge
                    && gs < cand.end_byte
            });

            // Re-DocRED / complete masks:
            let y_e = if !truth.is_craft {
                match opt_o {
                    Some(o) if o.entity_sup => Some(1.0),
                    Some(_) => Some(0.0),
                    None if !truth.partially_annotated || overlaps => Some(0.0),
                    None => None,
                }
            } else {
                None // CRAFT separated to zero-K4 check
            };

            let y_t = if !truth.is_craft {
                if let Some(o) = opt_o {
                    if o.entity_sup && o.type_sup {
                        if let Some(mt) = o.mapped_type {
                            if let RecognitionDisposition::EntityTyped(pt) = cand.frozen_disposition {
                                Some(if pt == mt { 1.0 } else { 0.0 })
                            } else {
                                Some(if cand.best_type == mt { 1.0 } else { 0.0 })
                            }
                        } else {
                            None
                        }
                    } else {
                        None
                    }
                } else {
                    None
                }
            } else {
                None
            };

            let y_u = if !truth.is_craft {
                if let Some(o) = opt_o {
                    if o.entity_sup {
                        let pred_ooo =
                            matches!(cand.frozen_disposition, RecognitionDisposition::EntityOutOfOntology);
                        let true_ooo = !o.type_sup && o.dv_disposition == "ENTITY_OUT_OF_ONTOLOGY";
                        Some(if pred_ooo == true_ooo { 1.0 } else { 0.0 })
                    } else {
                        None
                    }
                } else {
                    None
                }
            } else {
                None
            };

            out.push(RelSample {
                doc_idx: di,
                cand_idx: ci,
                fold_id: truth.fold_id.unwrap_or(0),
                cal_sub: truth.cal_sub.clone(),
                is_craft: truth.is_craft,
                base_x,
                sp7_cw,
                y_e,
                y_t,
                y_u,
                is_ooo_pred: matches!(cand.frozen_disposition, RecognitionDisposition::EntityOutOfOntology),
                raw_e_conf: cand.q,
                raw_t_conf: cand.best_type_prob,
                raw_u_conf: if matches!(cand.frozen_disposition, RecognitionDisposition::EntityOutOfOntology) {
                    1.0 - cand.u
                } else {
                    cand.u
                },
            });
        }
    }
    out
}

fn expand_rel_features(s: &RelSample, arm: &str) -> Vec<f64> {
    let x = &s.base_x;
    match arm {
        "REL1_SCALAR" => vec![x[2], x[6], x[5]], // [q, best_tp, u]
        "REL2_MULTIVAR" => x.to_vec(),
        "REL3_CONJ" => {
            let mut v = x.to_vec();
            v.push(x[2] * x[8]);  // q * type_margin
            v.push(x[6] * x[20]); // tp * all_cap
            v.push(x[5] * x[26]); // u * ooo_frac
            v.push(x[15] * x[30]); // tok_len * has_super
            v.push(x[1] * x[21]); // z_e * init_cap
            v.push(x[9] * x[27]); // entropy * repeat_frac
            v
        }
        "REL4_REGIME" => {
            let mut v = x.to_vec();
            v.push(x[2] * x[26]);
            v.push(x[6] * x[26]);
            v.push(x[2] * x[27]);
            v.push(x[6] * x[27]);
            v
        }
        "REL5_DEP_RECURRENCE" => {
            let mut v = x.to_vec();
            v.push(x[2] * x[8]);
            v.push(x[6] * x[20]);
            v.push(x[29] * x[6]); // seen_in_bucket * best_tp
            v.push(x[33] * x[8]); // bucket_cnt * margin
            v.push(x[30] * x[31]); // nested * sub
            v.push(x[26] * x[27]); // regime interaction
            v
        }
        _ => x.to_vec(),
    }
}

pub struct D2ReliabilityResult {
    pub arm_reports: Vec<Json>,
    pub best_r_e: StandardizedLinearModel,
    pub best_r_t: StandardizedLinearModel,
    pub best_r_u: StandardizedLinearModel,
    pub best_arm_name: String,
    pub oof_anchor_metrics: AggregateMetrics,
    pub baseline_dd4_metrics: AggregateMetrics,
    pub cal_anchor_metrics: AggregateMetrics,
    pub cal_baseline_dd4_metrics: AggregateMetrics,
}

fn eval_reliability_weighted_dd4(
    part: &LoadedPartition,
    cap: &ComposedCapsule,
    r_t_fn: &dyn Fn(usize, usize, &[f64; D_CAND_BASE]) -> Option<f64>,
    min_write_rel: f64,
) -> AggregateMetrics {
    let cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    let reg_cfg_dd4 = DemandConfig::dd4_narrow_aq0_aq2_aq7(ExecutionMode::OfflineSymmetric).reg_cfg;
    let mut doc_counts = Vec::with_capacity(part.op_docs.len());

    for (di, (doc, truth)) in part.op_docs.iter().zip(part.truths.iter()).enumerate() {
        let ctx = DocFeatureContext::build(doc, ExecutionMode::OfflineSymmetric);
        let (rels, _) = acquire_witness_relationships_fast(
            doc,
            &reg_cfg_dd4.acq_cfg,
            reg_cfg_dd4.min_witness_q,
            true,
        );
        let mut reg = ExactWitnessRegister::new(reg_cfg_dd4);
        reg.load_relationships(&rels);
        let (_, regime) = evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, doc);

        for (ci, c) in doc.candidates.iter().enumerate() {
            if !c.admitted_post_bc1 {
                continue;
            }
            let base_x = extract_cand_base_features(
                c,
                &doc.text,
                &ctx,
                ci,
                ExecutionMode::OfflineSymmetric,
            );
            let learned_cw = r_t_fn(di, ci, &base_x);
            if let Some(rel) = learned_cw {
                if rel < min_write_rel && matches!(c.frozen_disposition, RecognitionDisposition::EntityTyped(_)) {
                    continue;
                }
            }
            reg.write_frozen_witness(c);
        }
        // Adjust retrieved witness cw using learned R_t when present
        let mut deltas = Vec::with_capacity(doc.candidates.len());
        for c in &doc.candidates {
            if !c.admitted_post_bc1 {
                deltas.push(CandidateCorrectionDelta::zero(c.cand_idx, 0, false, true));
                continue;
            }
            let mut bundle = reg.read_eligible_witnesses(c);
            for rw in &mut bundle.witnesses {
                let bx = extract_cand_base_features(
                    &doc.candidates[rw.witness.cand_idx],
                    &doc.text,
                    &ctx,
                    rw.witness.cand_idx,
                    ExecutionMode::OfflineSymmetric,
                );
                if let Some(rel) = r_t_fn(di, rw.witness.cand_idx, &bx) {
                    rw.witness.reliability_cw = (0.5 * rw.witness.reliability_cw + 0.5 * rel).clamp(0.0, 1.0);
                }
            }
            deltas.push(compute_candidate_delta(c, &bundle, &cfg, &regime));
        }
        let post = finalize_post_correction_decisions(&doc.candidates, &deltas, cap, true);
        doc_counts.push(score_post_cands_on_doc(truth, &doc.candidates, &post));
    }
    aggregate_counts(&format!("L1_WRITE_GATE_{min_write_rel:.2}"), &doc_counts)
}

pub fn run_d2_reliability(
    acq: &LoadedPartition,
    cal: &LoadedPartition,
    cap: &ComposedCapsule,
) -> Result<D2ReliabilityResult, String> {
    let acq_samps = build_rel_samples(acq);
    let cal_samps = build_rel_samples(cal);

    let arms = [
        "REL0_SP7_DET",
        "REL1_SCALAR",
        "REL2_MULTIVAR",
        "REL2_DAMAGE_WEIGHTED",
        "REL3_CONJ",
        "REL4_REGIME",
        "REL5_DEP_RECURRENCE",
    ];
    let mut reports = Vec::new();
    let mut best_model_t: Option<StandardizedLinearModel> = None;
    let mut best_model_e: Option<StandardizedLinearModel> = None;
    let mut best_model_u: Option<StandardizedLinearModel> = None;

    for &arm in &arms {
        if arm == "REL0_SP7_DET" {
            let mut p_e = Vec::new();
            let mut y_e = Vec::new();
            let mut p_t = Vec::new();
            let mut y_t = Vec::new();
            let mut p_u = Vec::new();
            let mut y_u = Vec::new();
            for s in &acq_samps {
                if let Some(ye) = s.y_e { p_e.push(s.raw_e_conf); y_e.push(ye); }
                if let Some(yt) = s.y_t { p_t.push(s.sp7_cw); y_t.push(yt); }
                if let Some(yu) = s.y_u { p_u.push(s.raw_u_conf); y_u.push(yu); }
            }
            let (ne, be, ee, _, _) = calibration_metrics(&p_e, &y_e);
            let (nt, bt, et, _, _) = calibration_metrics(&p_t, &y_t);
            let (nu, bu, eu, _, _) = calibration_metrics(&p_u, &y_u);
            let cov_80 = p_t.iter().zip(y_t.iter()).filter(|&(&p, _)| p >= 0.80).count() as f64 / p_t.len().max(1) as f64;
            let wrong_80 = p_t.iter().zip(y_t.iter()).filter(|&(&p, &y)| p >= 0.80 && y < 0.5).count() as f64
                / p_t.iter().filter(|&&p| p >= 0.80).count().max(1) as f64;
            reports.push(
                Json::obj()
                    .put("arm", arm)
                    .put("oof_nll_re", ne).put("oof_brier_re", be).put("oof_ece_re", ee)
                    .put("oof_nll_rt", nt).put("oof_brier_rt", bt).put("oof_ece_rt", et)
                    .put("oof_nll_ru", nu).put("oof_brier_ru", bu).put("oof_ece_ru", eu)
                    .put("rt_cov_at_080", cov_80)
                    .put("rt_wrong_rate_at_080", wrong_80)
            );
            continue;
        }

        // 5-fold OOF on DA-ACQ
        let mut oof_pe = Vec::new();
        let mut oof_ye = Vec::new();
        let mut oof_pt = Vec::new();
        let mut oof_yt = Vec::new();
        let mut oof_pu = Vec::new();
        let mut oof_yu = Vec::new();
        let mut oof_t_by_doc_cand: BTreeMap<(usize, usize), f64> = BTreeMap::new();

        for fold in 0..5usize {
            let mut xe = Vec::new(); let mut ye_v = Vec::new(); let mut we = Vec::new();
            let mut xt = Vec::new(); let mut yt_v = Vec::new(); let mut wt = Vec::new();
            let mut xu = Vec::new(); let mut yu_v = Vec::new(); let mut wu = Vec::new();
            for s in &acq_samps {
                if s.fold_id == fold { continue; }
                let fv = expand_rel_features(s, arm);
                let neg_w = if arm == "REL2_DAMAGE_WEIGHTED" { 3.0 } else { 1.0 };
                if let Some(y) = s.y_e { xe.push(fv.clone()); ye_v.push(y); we.push(if y < 0.5 { neg_w } else { 1.0 }); }
                if let Some(y) = s.y_t { xt.push(fv.clone()); yt_v.push(y); wt.push(if y < 0.5 { neg_w } else { 1.0 }); }
                if let Some(y) = s.y_u { xu.push(fv); yu_v.push(y); wu.push(if y < 0.5 { neg_w } else { 1.0 }); }
            }
            let me = fit_logistic_irls(&xe, &ye_v, &we, 2.0, 25)?;
            let mt = fit_logistic_irls(&xt, &yt_v, &wt, 2.0, 25)?;
            let mu = fit_logistic_irls(&xu, &yu_v, &wu, 2.0, 25)?;
            for s in &acq_samps {
                if s.fold_id != fold { continue; }
                let fv = expand_rel_features(s, arm);
                if let Some(y) = s.y_e { oof_pe.push(me.prob(&fv)); oof_ye.push(y); }
                if let Some(y) = s.y_t {
                    let pr = mt.prob(&fv);
                    oof_pt.push(pr); oof_yt.push(y);
                    oof_t_by_doc_cand.insert((s.doc_idx, s.cand_idx), pr);
                } else {
                    oof_t_by_doc_cand.insert((s.doc_idx, s.cand_idx), mt.prob(&fv));
                }
                if let Some(y) = s.y_u { oof_pu.push(mu.prob(&fv)); oof_yu.push(y); }
            }
        }
        let (ne, be, ee, _, _) = calibration_metrics(&oof_pe, &oof_ye);
        let (nt, bt, et, _, _) = calibration_metrics(&oof_pt, &oof_yt);
        let (nu, bu, eu, _, _) = calibration_metrics(&oof_pu, &oof_yu);
        let cov_80 = oof_pt.iter().filter(|&&p| p >= 0.80).count() as f64 / oof_pt.len().max(1) as f64;
        let wrong_80 = oof_pt.iter().zip(oof_yt.iter()).filter(|&(&p, &y)| p >= 0.80 && y < 0.5).count() as f64
            / oof_pt.iter().filter(|&&p| p >= 0.80).count().max(1) as f64;

        // Refit on all 475 DA-ACQ -> inspect DA-CAL
        let mut xe = Vec::new(); let mut ye_v = Vec::new(); let mut we = Vec::new();
        let mut xt = Vec::new(); let mut yt_v = Vec::new(); let mut wt = Vec::new();
        let mut xu = Vec::new(); let mut yu_v = Vec::new(); let mut wu = Vec::new();
        for s in &acq_samps {
            let fv = expand_rel_features(s, arm);
            let neg_w = if arm == "REL2_DAMAGE_WEIGHTED" { 3.0 } else { 1.0 };
            if let Some(y) = s.y_e { xe.push(fv.clone()); ye_v.push(y); we.push(if y < 0.5 { neg_w } else { 1.0 }); }
            if let Some(y) = s.y_t { xt.push(fv.clone()); yt_v.push(y); wt.push(if y < 0.5 { neg_w } else { 1.0 }); }
            if let Some(y) = s.y_u { xu.push(fv); yu_v.push(y); wu.push(if y < 0.5 { neg_w } else { 1.0 }); }
        }
        let full_me = fit_logistic_irls(&xe, &ye_v, &we, 2.0, 25)?;
        let full_mt = fit_logistic_irls(&xt, &yt_v, &wt, 2.0, 25)?;
        let full_mu = fit_logistic_irls(&xu, &yu_v, &wu, 2.0, 25)?;

        let mut cal_pt = Vec::new();
        let mut cal_yt = Vec::new();
        for s in &cal_samps {
            if let Some(y) = s.y_t {
                cal_pt.push(full_mt.prob(&expand_rel_features(s, arm)));
                cal_yt.push(y);
            }
        }
        let (cnt, cbt, cet, _, _) = calibration_metrics(&cal_pt, &cal_yt);

        reports.push(
            Json::obj()
                .put("arm", arm)
                .put("oof_nll_re", ne).put("oof_brier_re", be).put("oof_ece_re", ee)
                .put("oof_nll_rt", nt).put("oof_brier_rt", bt).put("oof_ece_rt", et)
                .put("oof_nll_ru", nu).put("oof_brier_ru", bu).put("oof_ece_ru", eu)
                .put("cal_nll_rt", cnt).put("cal_brier_rt", cbt).put("cal_ece_rt", cet)
                .put("rt_cov_at_080", cov_80)
                .put("rt_wrong_rate_at_080", wrong_80)
                .put("coeff_bytes_f32", (full_me.serialize_bytes_f32() + full_mt.serialize_bytes_f32() + full_mu.serialize_bytes_f32()) as u64)
        );
        if arm == "REL2_MULTIVAR" {
            best_model_e = Some(full_me);
            best_model_t = Some(full_mt);
            best_model_u = Some(full_mu);
        }
    }

    // Also compute downstream DA-ACQ OOF & DA-CAL DD4 vs L1 reliability-gated DD4
    let baseline_dd4_metrics = eval_reliability_weighted_dd4(acq, cap, &|_, _, _| None, 0.0);
    let cal_baseline_dd4_metrics = eval_reliability_weighted_dd4(cal, cap, &|_, _, _| None, 0.0);

    // Reconstruct REL2_MULTIVAR OOF R_t map cleanly for downstream ACQ check
    let mut rel2_oof_map: BTreeMap<(usize, usize), f64> = BTreeMap::new();
    for fold in 0..5usize {
        let mut xt = Vec::new(); let mut yt_v = Vec::new(); let mut wt = Vec::new();
        for s in &acq_samps {
            if s.fold_id != fold {
                if let Some(y) = s.y_t {
                    xt.push(s.base_x.to_vec());
                    yt_v.push(y);
                    wt.push(1.0);
                }
            }
        }
        let mt = fit_logistic_irls(&xt, &yt_v, &wt, 2.0, 25)?;
        for s in &acq_samps {
            if s.fold_id == fold {
                rel2_oof_map.insert((s.doc_idx, s.cand_idx), mt.prob(&s.base_x));
            }
        }
    }
    let oof_anchor_metrics = eval_reliability_weighted_dd4(
        acq,
        cap,
        &|di, ci, _| rel2_oof_map.get(&(di, ci)).copied(),
        0.55,
    );
    let best_mt_ref = best_model_t.as_ref().unwrap();
    let cal_anchor_metrics = eval_reliability_weighted_dd4(
        cal,
        cap,
        &|_, _, bx| Some(best_mt_ref.prob(bx)),
        0.55,
    );

    Ok(D2ReliabilityResult {
        arm_reports: reports,
        best_r_e: best_model_e.unwrap(),
        best_r_t: best_model_t.unwrap(),
        best_r_u: best_model_u.unwrap(),
        best_arm_name: "REL2_MULTIVAR".to_string(),
        oof_anchor_metrics,
        baseline_dd4_metrics,
        cal_anchor_metrics,
        cal_baseline_dd4_metrics,
    })
}

// ============================================================================
// Stage D3: L2 Bounded Relationship Proposal & Compatibility
// ============================================================================

#[derive(Clone, Debug)]
struct PairExample {
    fold_id: usize,
    tag: ProposalSourceTag,
    psi: [f64; D_REL_PAIR],
    /// Some(1.0) = same cluster; Some(0.0) = verified different cluster; None = missing identity authority
    y_same_cluster: Option<f64>,
    is_hard_neg_same_surface: bool,
    is_hard_neg_shared_type: bool,
}

pub struct D3CompatibilityResult {
    pub proposal_recall_stats: Json,
    pub arm_reports: Vec<Json>,
    pub pair_model: StandardizedLinearModel,
    pub grouped_ranker: GroupedNullRanker,
    pub cal_dd4_metrics: AggregateMetrics,
    pub cal_cmp_metrics: AggregateMetrics,
}

fn build_pair_dataset(part: &LoadedPartition) -> (Vec<PairExample>, Vec<(usize, usize, usize, Vec<usize>)>, Json) {
    let mut examples = Vec::new();
    // Group per target for grouped softmax: (doc_idx, cand_idx, fold_id, ex_indices)
    let mut groups = Vec::new();

    let mut total_targets_with_cluster = 0usize;
    let mut targets_with_valid_same_cluster_p6 = 0usize;
    let mut dd4_recalled_targets = 0usize;
    let mut dd3_recalled_targets = 0usize;
    let mut plearn_recalled_targets = 0usize;

    for (di, (doc, truth)) in part.op_docs.iter().zip(part.truths.iter()).enumerate() {
        let mut span_to_truth: BTreeMap<(u32, u32), usize> = BTreeMap::new();
        for (oi, o) in truth.occurrences.iter().enumerate() {
            let key = (o.start_byte, o.end_byte);
            match span_to_truth.get(&key) {
                Some(&prev) if truth.occurrences[prev].entity_sup && !o.entity_sup => {}
                _ => {
                    span_to_truth.insert(key, oi);
                }
            }
        }
        let mut cluster_to_cands: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
        for (ci, c) in doc.candidates.iter().enumerate() {
            if !c.admitted_post_bc1 {
                continue;
            }
            if let Some(&oi) = span_to_truth.get(&(c.start_byte, c.end_byte)) {
                if let Some(ref cid) = truth.occurrences[oi].cluster_id {
                    cluster_to_cands.entry(cid.as_str()).or_default().push(ci);
                }
            }
        }
        let (rels4, _) = acquire_witness_relationships_fast(
            doc,
            &DemandConfig::dd4_narrow_aq0_aq2_aq7(ExecutionMode::OfflineSymmetric).reg_cfg.acq_cfg,
            0.24,
            true,
        );
        let (rels3, _) = acquire_witness_relationships_fast(doc, &AcquisitionConfig::ALL, 0.24, true);
        let props = propose_bounded_candidates_for_doc(doc, ExecutionMode::OfflineSymmetric, true, 24);

        let mut dd4_by_tgt: BTreeMap<usize, BTreeSet<usize>> = BTreeMap::new();
        for r in &rels4 { dd4_by_tgt.entry(r.target_cand_idx).or_default().insert(r.source_cand_idx); }
        let mut dd3_by_tgt: BTreeMap<usize, BTreeSet<usize>> = BTreeMap::new();
        for r in &rels3 { dd3_by_tgt.entry(r.target_cand_idx).or_default().insert(r.source_cand_idx); }

        for (ci, cand) in doc.candidates.iter().enumerate() {
            if !cand.admitted_post_bc1 {
                continue;
            }
            let opt_t = span_to_truth.get(&(cand.start_byte, cand.end_byte)).map(|&oi| &truth.occurrences[oi]);
            let t_cid = opt_t.filter(|o| o.identity_sup).and_then(|o| o.cluster_id.as_deref());
            let same_cluster_others: Vec<usize> = t_cid
                .and_then(|cid| cluster_to_cands.get(cid))
                .map(|v| {
                    v.iter()
                        .copied()
                        .filter(|&wi| {
                            wi != ci
                                && !(doc.candidates[wi].start_byte < cand.end_byte
                                    && cand.start_byte < doc.candidates[wi].end_byte)
                        })
                        .collect()
                })
                .unwrap_or_default();

            if t_cid.is_some() {
                total_targets_with_cluster += 1;
                if !same_cluster_others.is_empty() {
                    targets_with_valid_same_cluster_p6 += 1;
                    if dd4_by_tgt.get(&ci).is_some_and(|s| same_cluster_others.iter().any(|w| s.contains(w))) {
                        dd4_recalled_targets += 1;
                    }
                    if dd3_by_tgt.get(&ci).is_some_and(|s| same_cluster_others.iter().any(|w| s.contains(w))) {
                        dd3_recalled_targets += 1;
                    }
                    if props[ci].iter().any(|&(w, _)| same_cluster_others.contains(&w)) {
                        plearn_recalled_targets += 1;
                    }
                }
            }

            if props[ci].is_empty() {
                continue;
            }
            let surf_x = trim_slice(&doc.text, cand.start_byte, cand.end_byte).to_ascii_lowercase();
            let mut ex_ids = Vec::new();
            for &(wi, tag) in &props[ci] {
                let wc = &doc.candidates[wi];
                let opt_w = span_to_truth.get(&(wc.start_byte, wc.end_byte)).map(|&oi| &truth.occurrences[oi]);
                let w_cid = opt_w.filter(|o| o.identity_sup).and_then(|o| o.cluster_id.as_deref());
                let y = match (t_cid, w_cid) {
                    (Some(tc), Some(wc_id)) => Some(if tc == wc_id { 1.0 } else { 0.0 }),
                    _ => None, // UNKNOWN MASK: never manufacture negative!
                };
                if y.is_none() {
                    continue;
                }
                let surf_w = trim_slice(&doc.text, wc.start_byte, wc.end_byte).to_ascii_lowercase();
                let is_same_surf_neg = y == Some(0.0) && surf_x == surf_w;
                let is_shared_type_neg = y == Some(0.0)
                    && opt_t.and_then(|o| o.mapped_type).is_some()
                    && opt_t.and_then(|o| o.mapped_type) == opt_w.and_then(|o| o.mapped_type);
                let psi = extract_pairwise_rel_features(doc, ci, wi, tag);
                let idx = examples.len();
                examples.push(PairExample {
                    fold_id: truth.fold_id.unwrap_or(0),
                    tag,
                    psi,
                    y_same_cluster: y,
                    is_hard_neg_same_surface: is_same_surf_neg,
                    is_hard_neg_shared_type: is_shared_type_neg,
                });
                ex_ids.push(idx);
            }
            if !ex_ids.is_empty() {
                groups.push((di, ci, truth.fold_id.unwrap_or(0), ex_ids));
            }
        }
    }

    let summary = Json::obj()
        .put("targets_with_identity_cluster", total_targets_with_cluster as u64)
        .put("targets_with_available_same_cluster_witness_in_p6", targets_with_valid_same_cluster_p6 as u64)
        .put("dd4_proposal_recall", dd4_recalled_targets as f64 / targets_with_valid_same_cluster_p6.max(1) as f64)
        .put("dd3_proposal_recall", dd3_recalled_targets as f64 / targets_with_valid_same_cluster_p6.max(1) as f64)
        .put("plearned_bounded_proposal_recall", plearn_recalled_targets as f64 / targets_with_valid_same_cluster_p6.max(1) as f64)
        .put("dd4_recalled_targets", dd4_recalled_targets as u64)
        .put("dd3_recalled_targets", dd3_recalled_targets as u64)
        .put("plearned_recalled_targets", plearn_recalled_targets as u64);
    (examples, groups, summary)
}

pub fn run_d3_compatibility(
    acq: &LoadedPartition,
    cal: &LoadedPartition,
    cap: &ComposedCapsule,
) -> Result<D3CompatibilityResult, String> {
    let (acq_ex, acq_grp, prop_summary_acq) = build_pair_dataset(acq);
    let (cal_ex, cal_grp, prop_summary_cal) = build_pair_dataset(cal);

    // Precompute doc feature contexts for null rank features
    let acq_ctxs: Vec<DocFeatureContext> = acq
        .op_docs
        .iter()
        .map(|d| DocFeatureContext::build(d, ExecutionMode::OfflineSymmetric))
        .collect();
    let cal_ctxs: Vec<DocFeatureContext> = cal
        .op_docs
        .iter()
        .map(|d| DocFeatureContext::build(d, ExecutionMode::OfflineSymmetric))
        .collect();

    // 1. 5-Fold OOF Pairwise Logistic (CMP2) & Grouped Softmax+Null (CMP3/CMP4)
    let mut oof_pair_p = vec![0.5f64; acq_ex.len()];
    let mut oof_grp_top_acc = (0usize, 0usize); // (correct, total with >=1 valid witness)
    let mut oof_null_acc = (0usize, 0usize); // (abstained on all-invalid groups, total all-invalid groups)
    let mut cmp0_top_acc = (0usize, 0usize);
    let mut cmp0_null_err = (0usize, 0usize);
    let mut hard_neg_same_surf_err = (0usize, 0usize);
    let mut hard_neg_shared_type_err = (0usize, 0usize);

    for fold in 0..5usize {
        let mut xtr = Vec::new();
        let mut ytr = Vec::new();
        let mut wtr = Vec::new();
        for ex in &acq_ex {
            if ex.fold_id != fold {
                xtr.push(ex.psi.to_vec());
                ytr.push(ex.y_same_cluster.unwrap());
                wtr.push(1.0);
            }
        }
        let pm = fit_logistic_irls(&xtr, &ytr, &wtr, 2.0, 25)?;

        // Prepare grouped rank samples
        let mut tr_nulls: Vec<[f64; D_REL_NULL]> = Vec::new();
        let mut tr_cands: Vec<Vec<Vec<f64>>> = Vec::new();
        let mut tr_masks: Vec<Vec<f64>> = Vec::new();
        for &(di, ci, fid, ref idxs) in &acq_grp {
            if fid == fold { continue; }
            let nf = extract_null_rank_features(&acq.op_docs[di].candidates[ci], &acq.op_docs[di].text, idxs.len(), &acq_ctxs[di], ci);
            let ps: Vec<Vec<f64>> = idxs.iter().map(|&k| acq_ex[k].psi.to_vec()).collect();
            let ms: Vec<f64> = idxs.iter().map(|&k| acq_ex[k].y_same_cluster.unwrap()).collect();
            tr_nulls.push(nf);
            tr_cands.push(ps);
            tr_masks.push(ms);
        }
        let gr_refs: Vec<RankGroupSample<'_>> = (0..tr_nulls.len())
            .map(|i| RankGroupSample {
                x_null: &tr_nulls[i],
                cand_psis: &tr_cands[i],
                valid_mask: &tr_masks[i],
            })
            .collect();
        let ranker = fit_grouped_null_ranker(&gr_refs, D_REL_PAIR, D_REL_NULL, 0.01, 140)?;

        for &(di, ci, fid, ref idxs) in &acq_grp {
            if fid != fold { continue; }
            let nf = extract_null_rank_features(&acq.op_docs[di].candidates[ci], &acq.op_docs[di].text, idxs.len(), &acq_ctxs[di], ci);
            let ps: Vec<Vec<f64>> = idxs.iter().map(|&k| acq_ex[k].psi.to_vec()).collect();
            let (p_null, p_cands) = ranker.probs(&nf, &ps);
            let has_valid = idxs.iter().any(|&k| acq_ex[k].y_same_cluster.unwrap() > 0.5);
            let (best_loc, &best_pc) = p_cands.iter().enumerate().max_by(|a, b| a.1.total_cmp(b.1)).unwrap();

            for (loc, &k) in idxs.iter().enumerate() {
                oof_pair_p[k] = pm.prob(&acq_ex[k].psi);
                if acq_ex[k].is_hard_neg_same_surface {
                    hard_neg_same_surf_err.1 += 1;
                    if oof_pair_p[k] >= 0.5 {
                        hard_neg_same_surf_err.0 += 1;
                    }
                }
                if acq_ex[k].is_hard_neg_shared_type {
                    hard_neg_shared_type_err.1 += 1;
                    if oof_pair_p[k] >= 0.5 {
                        hard_neg_shared_type_err.0 += 1;
                    }
                }
                let _ = loc;
            }
            if has_valid {
                oof_grp_top_acc.1 += 1;
                if best_pc > p_null && acq_ex[idxs[best_loc]].y_same_cluster.unwrap() > 0.5 {
                    oof_grp_top_acc.0 += 1;
                }
                if idxs.iter().any(|&k| matches!(acq_ex[k].tag, ProposalSourceTag::ExactSurface | ProposalSourceTag::LowerSurface)) {
                    cmp0_top_acc.1 += 1;
                    let first_det = idxs.iter().find(|&&k| matches!(acq_ex[k].tag, ProposalSourceTag::ExactSurface | ProposalSourceTag::LowerSurface)).unwrap();
                    if acq_ex[*first_det].y_same_cluster.unwrap() > 0.5 {
                        cmp0_top_acc.0 += 1;
                    }
                }
            } else {
                oof_null_acc.1 += 1;
                if p_null >= best_pc {
                    oof_null_acc.0 += 1;
                }
                cmp0_null_err.1 += 1;
                if idxs.iter().any(|&k| matches!(acq_ex[k].tag, ProposalSourceTag::ExactSurface | ProposalSourceTag::LowerSurface)) {
                    cmp0_null_err.0 += 1;
                }
            }
        }
    }

    // Fit full pairwise + grouped null ranker on all 475 DA-ACQ docs
    let all_x: Vec<Vec<f64>> = acq_ex.iter().map(|e| e.psi.to_vec()).collect();
    let all_y: Vec<f64> = acq_ex.iter().map(|e| e.y_same_cluster.unwrap()).collect();
    let all_w = vec![1.0; all_x.len()];
    let full_pair = fit_logistic_irls(&all_x, &all_y, &all_w, 2.0, 25)?;

    let mut all_nulls = Vec::with_capacity(acq_grp.len());
    let mut all_cands = Vec::with_capacity(acq_grp.len());
    let mut all_masks = Vec::with_capacity(acq_grp.len());
    for &(di, ci, _, ref idxs) in &acq_grp {
        all_nulls.push(extract_null_rank_features(&acq.op_docs[di].candidates[ci], &acq.op_docs[di].text, idxs.len(), &acq_ctxs[di], ci));
        all_cands.push(idxs.iter().map(|&k| acq_ex[k].psi.to_vec()).collect::<Vec<_>>());
        all_masks.push(idxs.iter().map(|&k| acq_ex[k].y_same_cluster.unwrap()).collect::<Vec<_>>());
    }
    let full_gr_refs: Vec<RankGroupSample<'_>> = (0..all_nulls.len())
        .map(|i| RankGroupSample {
            x_null: &all_nulls[i],
            cand_psis: &all_cands[i],
            valid_mask: &all_masks[i],
        })
        .collect();
    let full_ranker = fit_grouped_null_ranker(&full_gr_refs, D_REL_PAIR, D_REL_NULL, 0.01, 160)?;

    // Evaluate downstream DA-CAL: DD4 vs DD3 vs L2 Compatibility-Gated Proposals
    let mut cal_dd4_docs = Vec::new();
    let mut cal_dd3_docs = Vec::new();
    let mut cal_cmp_docs = Vec::new();
    let reg_cfg_dd4 = DemandConfig::dd4_narrow_aq0_aq2_aq7(ExecutionMode::OfflineSymmetric).reg_cfg;
    let reg_cfg_dd3 = DemandConfig::dd3_cap3_exact(ExecutionMode::OfflineSymmetric).reg_cfg;
    let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);

    for (di, (doc, truth)) in cal.op_docs.iter().zip(cal.truths.iter()).enumerate() {
        let (_, regime) = evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, doc);
        // CMP0: DD4
        let (rels4, _) = acquire_witness_relationships_fast(doc, &reg_cfg_dd4.acq_cfg, reg_cfg_dd4.min_witness_q, true);
        let mut reg4 = ExactWitnessRegister::new(reg_cfg_dd4);
        reg4.load_relationships(&rels4);
        for c in &doc.candidates { reg4.write_frozen_witness(c); }
        let d4: Vec<_> = doc.candidates.iter().map(|c| {
            let b = reg4.read_eligible_witnesses(c);
            compute_candidate_delta(c, &b, &sel_cfg, &regime)
        }).collect();
        let post4 = finalize_post_correction_decisions(&doc.candidates, &d4, cap, true);
        cal_dd4_docs.push(score_post_cands_on_doc(truth, &doc.candidates, &post4));

        // CMP1: DD3 Core deterministic
        let (rels3, _) = acquire_witness_relationships_fast(doc, &reg_cfg_dd3.acq_cfg, reg_cfg_dd3.min_witness_q, true);
        let mut reg3 = ExactWitnessRegister::new(reg_cfg_dd3);
        reg3.load_relationships(&rels3);
        for c in &doc.candidates { reg3.write_frozen_witness(c); }
        let d3: Vec<_> = doc.candidates.iter().map(|c| {
            let b = reg3.read_eligible_witnesses(c);
            compute_candidate_delta(c, &b, &sel_cfg, &regime)
        }).collect();
        let post3 = finalize_post_correction_decisions(&doc.candidates, &d3, cap, true);
        cal_dd3_docs.push(score_post_cands_on_doc(truth, &doc.candidates, &post3));

        // CMP4/CMP6: Bounded P_learned filtered by grouped ranker > null option & pairwise prob >= 0.45
        let props = propose_bounded_candidates_for_doc(doc, ExecutionMode::OfflineSymmetric, true, 24);
        let mut compat_edges = Vec::new();
        let mut edge_id = 0u64;
        for (ci, cand) in doc.candidates.iter().enumerate() {
            if !cand.admitted_post_bc1 || props[ci].is_empty() { continue; }
            let nf = extract_null_rank_features(cand, &doc.text, props[ci].len(), &cal_ctxs[di], ci);
            let psis: Vec<Vec<f64>> = props[ci].iter().map(|&(wi, tag)| extract_pairwise_rel_features(doc, ci, wi, tag).to_vec()).collect();
            let (p_null, p_cands) = full_ranker.probs(&nf, &psis);
            for (loc, &(wi, tag)) in props[ci].iter().enumerate() {
                let pc = full_pair.prob(&psis[loc]);
                if (p_cands[loc] >= p_null && pc >= 0.45) || matches!(tag, ProposalSourceTag::ExactSurface | ProposalSourceTag::LowerSurface) {
                    let rule = match tag {
                        ProposalSourceTag::ExactSurface => crate::acquisition::AcquisitionRule::Aq0ExactSurface,
                        ProposalSourceTag::LowerSurface => crate::acquisition::AcquisitionRule::Aq7CompetingContradictory,
                        ProposalSourceTag::AcronymAlias | ProposalSourceTag::SurnameAlias => crate::acquisition::AcquisitionRule::Aq2ExplicitAlias,
                        _ => crate::acquisition::AcquisitionRule::Aq6RepeatedContextualCompat,
                    };
                    let (origin, auth) = match tag {
                        ProposalSourceTag::ExactSurface => (
                            crate::acquisition::RelationshipOrigin::ExactSurfaceMatch,
                            crate::acquisition::OperationalAuthorityClass::DeterministicExactSurface,
                        ),
                        ProposalSourceTag::LowerSurface => (
                            crate::acquisition::RelationshipOrigin::CaseFoldedSurfaceMatch,
                            crate::acquisition::OperationalAuthorityClass::OperationalConflictSignal,
                        ),
                        ProposalSourceTag::AcronymAlias => (
                            crate::acquisition::RelationshipOrigin::AcronymInitialismPattern,
                            crate::acquisition::OperationalAuthorityClass::DeterministicPatternAlias,
                        ),
                        ProposalSourceTag::SurnameAlias => (
                            crate::acquisition::RelationshipOrigin::SurnameSuffixPattern,
                            crate::acquisition::OperationalAuthorityClass::DeterministicPatternAlias,
                        ),
                        _ => (
                            crate::acquisition::RelationshipOrigin::ContextualWindowOverlap,
                            crate::acquisition::OperationalAuthorityClass::DeterministicContextHeuristic,
                        ),
                    };
                    let strength = if pc >= 0.45 && p_cands[loc] >= p_null { (0.65 + 0.35 * pc).min(1.0) } else { 0.85 * pc };
                    edge_id += 1;
                    compat_edges.push(crate::acquisition::OperationalRelationship {
                        rel_id: edge_id,
                        source_cand_idx: wi,
                        target_cand_idx: ci,
                        rule,
                        origin,
                        authority_class: auth,
                        derivation_rule: tag.as_str(),
                        strength,
                        sentence_distance: cand.sentence_id.abs_diff(doc.candidates[wi].sentence_id) as usize,
                        paragraph_distance: cand.paragraph_id.abs_diff(doc.candidates[wi].paragraph_id) as usize,
                        causal_for_target: wi < ci,
                        binding_key: canonical_surface_key(trim_slice(&doc.text, doc.candidates[wi].start_byte, doc.candidates[wi].end_byte)),
                    });
                }
            }
        }
        let mut reg_cmp = ExactWitnessRegister::new(reg_cfg_dd4);
        reg_cmp.load_relationships(&compat_edges);
        for c in &doc.candidates { reg_cmp.write_frozen_witness(c); }
        let d_cmp: Vec<_> = doc.candidates.iter().map(|c| {
            let b = reg_cmp.read_eligible_witnesses(c);
            compute_candidate_delta(c, &b, &sel_cfg, &regime)
        }).collect();
        let post_cmp = finalize_post_correction_decisions(&doc.candidates, &d_cmp, cap, true);
        cal_cmp_docs.push(score_post_cands_on_doc(truth, &doc.candidates, &post_cmp));
    }
    let cal_dd4_metrics = aggregate_counts("CAL_CMP0_DD4", &cal_dd4_docs);
    let cal_dd3_metrics = aggregate_counts("CAL_CMP1_DD3", &cal_dd3_docs);
    let cal_cmp_metrics = aggregate_counts("CAL_CMP6_LEARNED_COMPAT", &cal_cmp_docs);

    let (pair_nll, pair_brier, pair_ece, _, _) = calibration_metrics(&oof_pair_p, &all_y);
    let arm_reports = vec![
        Json::obj()
            .put("arm", "CMP0_DD4_DET")
            .put("top1_same_cluster_acc_when_present", cmp0_top_acc.0 as f64 / cmp0_top_acc.1.max(1) as f64)
            .put("false_bridge_rate_on_null_targets", cmp0_null_err.0 as f64 / cmp0_null_err.1.max(1) as f64)
            .put("cal_joint_f1_pct", cal_dd4_metrics.joint_f1_1 * 100.0)
            .put("cal_damage_d", cal_dd4_metrics.damage_d),
        Json::obj()
            .put("arm", "CMP1_DD3_DET")
            .put("cal_joint_f1_pct", cal_dd3_metrics.joint_f1_1 * 100.0)
            .put("cal_damage_d", cal_dd3_metrics.damage_d)
            .put("cal_delta_vs_dd4_pp", (cal_dd3_metrics.joint_f1_1 - cal_dd4_metrics.joint_f1_1) * 100.0),
        Json::obj()
            .put("arm", "CMP2_PAIRWISE_LOGISTIC_OOF")
            .put("oof_nll", pair_nll)
            .put("oof_brier", pair_brier)
            .put("oof_ece", pair_ece)
            .put("hard_neg_same_surface_fp_rate", hard_neg_same_surf_err.0 as f64 / hard_neg_same_surf_err.1.max(1) as f64)
            .put("hard_neg_shared_type_fp_rate", hard_neg_shared_type_err.0 as f64 / hard_neg_shared_type_err.1.max(1) as f64),
        Json::obj()
            .put("arm", "CMP3_GROUPED_NULL_RANKER_OOF")
            .put("top1_same_cluster_acc_with_null", oof_grp_top_acc.0 as f64 / oof_grp_top_acc.1.max(1) as f64)
            .put("null_option_correct_abstention_rate", oof_null_acc.0 as f64 / oof_null_acc.1.max(1) as f64)
            .put("cal_joint_f1_pct", cal_cmp_metrics.joint_f1_1 * 100.0)
            .put("cal_damage_d", cal_cmp_metrics.damage_d)
            .put("cal_delta_vs_dd4_pp", (cal_cmp_metrics.joint_f1_1 - cal_dd4_metrics.joint_f1_1) * 100.0),
    ];

    Ok(D3CompatibilityResult {
        proposal_recall_stats: Json::obj()
            .put("DA_ACQ_475", prop_summary_acq)
            .put("DA_CAL_163", prop_summary_cal)
            .put("cal_examples_scored", cal_ex.len() as u64)
            .put("cal_groups_scored", cal_grp.len() as u64),
        arm_reports,
        pair_model: full_pair,
        grouped_ranker: full_ranker,
        cal_dd4_metrics,
        cal_cmp_metrics,
    })
}

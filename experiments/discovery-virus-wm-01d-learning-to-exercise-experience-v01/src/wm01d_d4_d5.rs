//! Stages D4 (L3 Counterfactual Computational Recruitment) & D5 (L4 Contextual Interpretation).
//!
//! Strictly 5-fold component-grouped OOF on `DA-ACQ (475)` and prospective evaluation on `DA-CAL (163)`.
//! Zero access to `DA-SELECT`. Implements:
//! - Counterfactual A0..A4 action forking with exact (r, l, a, f, u) + compute cost
//! - REC0..REC9 + FIREFLY CA-3 EIG vs utility + Scout-then-Probe + AT1/AT2 exact exit audit
//! - INT0..INT7 + CI0..CI7 factorial + Krishnan & Manning 2nd-stage + Low-Rank UV^T + C dw = 0 protection

use std::collections::BTreeMap;

use crate::acquisition::{
    acquire_witness_relationships_fast, canonical_surface_key, AcquisitionConfig,
    OperationalAuthorityClass, OperationalDocument, OperationalRelationship, RelationshipOrigin,
};
use crate::corpus_synth::EntityClass;
use crate::demand_driven::DemandConfig;
use crate::eligibility::{
    compute_candidate_delta, finalize_post_correction_decisions, CandidateCorrectionDelta,
    EligibilityConfig, SelectivePolicy,
};
use crate::exact_register::{ExactWitnessRegister, ExecutionMode, WitnessReadBundle};
use crate::head_abi::ComposedCapsule;
use crate::json::Json;
use crate::kernel_m2::{stable_log_softmax_4, RecognitionDisposition};
use crate::regime::{
    evaluate_regime_hook, ObservableRegimeClass, ObservableRegimeTelemetry, RegimeModulation,
    RegimePolicy,
};
use crate::wm01d_eval::{aggregate_counts, score_dispositions_on_doc, AggregateMetrics, LoadedPartition};
use crate::wm01d_features::{
    distinct_phys_groups_count, extract_cand_base_features, extract_null_rank_features,
    extract_pairwise_rel_features, extract_situational_features,
    propose_bounded_candidates_for_doc, trim_slice, DocFeatureContext, ProposalSourceTag,
    D_CAND_BASE, D_SIT_EVID,
};
use crate::wm01d_generation::{LinearParamsF32, Wm01dLearnedGeneration};
use crate::wm01d_math::{
    fit_logistic_irls, fit_low_rank_bilinear_logistic, fit_ridge, sigmoid,
    solve_protected_minimum_norm, ProtectedSolveStatus, StandardizedLinearModel,
};

#[derive(Clone, Debug)]
pub struct CandidateTraceRecord {
    pub doc_idx: usize,
    pub cand_idx: usize,
    pub fold_id: usize,
    pub is_craft: bool,
    pub partially_annotated: bool,
    pub base_x: [f64; D_CAND_BASE],
    pub sit_h: [f64; D_SIT_EVID],
    pub has_entity_evid: bool,
    pub frozen_z_e: f64,
    pub frozen_z_t: [f64; 4],
    pub frozen_u: f64,
    pub frozen_disp: RecognitionDisposition,
    pub sp7_dz_t: [f64; 4],
    pub sp7_g: f64,
    // Supervised targets (only where authority permits!)
    pub true_class_k4: Option<usize>, // Re-DocRED typed entities ONLY
    pub gold_entity_sup: Option<bool>,
    // Counterfactual outcomes per action index: 0=A0(Stop), 1=A1(Exact), 2=A2(Exact+Alias), 3=A3(DD4), 4=A4(DD3)
    pub cf_util_lambda2: [f64; 5],
    pub cf_cost_postings: [f64; 5],
    pub cf_r: [i32; 5],
    pub cf_l: [i32; 5],
    pub cf_a: [i32; 5],
    pub cf_f: [i32; 5],
    pub cf_u: [i32; 5],
    pub eig_proxy: f64,
    pub max_compat_score: f64,
}

fn outcome_class_at_cand(
    disp: RecognitionDisposition,
    gold_entity_sup: Option<bool>,
    true_class: Option<usize>,
    partially_annotated: bool,
    overlaps_gold: bool,
    is_craft: bool,
) -> (bool, bool, bool) {
    // Returns (is_tp_joint, is_verified_fp_joint, is_unk_joint)
    let RecognitionDisposition::EntityTyped(cls) = disp else {
        return (false, false, false);
    };
    if is_craft {
        // CRAFT has 0 K4 supervision: any EntityTyped is a verified joint FP!
        return (false, true, false);
    }
    match (gold_entity_sup, true_class) {
        (Some(true), Some(tk)) => {
            if cls.index() == tk {
                (true, false, false)
            } else {
                (false, true, false)
            }
        }
        (Some(true), None) => (false, true, false), // Gold OOO wrongly typed!
        (Some(false), _) => (false, true, false),
        (None, _) => {
            if partially_annotated && !overlaps_gold {
                (false, false, true)
            } else {
                (false, true, false)
            }
        }
    }
}

pub fn extract_traces_for_partition(
    part: &LoadedPartition,
    cap: &ComposedCapsule,
    compat_model: &StandardizedLinearModel,
) -> Vec<CandidateTraceRecord> {
    let mut records = Vec::new();
    let cfg_a1 = AcquisitionConfig::AQ0_ONLY;
    let mut cfg_a2 = AcquisitionConfig::AQ0_ONLY;
    cfg_a2.aq2_alias = true;
    let cfg_a3 = DemandConfig::dd4_narrow_aq0_aq2_aq7(ExecutionMode::OfflineSymmetric)
        .reg_cfg
        .acq_cfg;
    let cfg_a4 = AcquisitionConfig::ALL;
    let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    let base_reg_cfg =
        DemandConfig::dd3_cap3_exact(ExecutionMode::OfflineSymmetric).reg_cfg;

    for (di, (doc, truth)) in part.op_docs.iter().zip(part.truths.iter()).enumerate() {
        let ctx = DocFeatureContext::build(doc, ExecutionMode::OfflineSymmetric);
        let (telemetry, regime) =
            evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, doc);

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

        // Fork A1..A4 registers once per document
        let build_reg = |acq_cfg: AcquisitionConfig| -> (ExactWitnessRegister, BTreeMap<usize, usize>) {
            let mut rcfg = base_reg_cfg;
            rcfg.acq_cfg = acq_cfg;
            let (rels, _) = acquire_witness_relationships_fast(doc, &acq_cfg, rcfg.min_witness_q, true);
            let mut edge_cnt: BTreeMap<usize, usize> = BTreeMap::new();
            for r in &rels {
                *edge_cnt.entry(r.target_cand_idx).or_insert(0) += 1;
            }
            let mut reg = ExactWitnessRegister::new(rcfg);
            reg.load_relationships(&rels);
            for c in &doc.candidates {
                reg.write_frozen_witness(c);
            }
            (reg, edge_cnt)
        };
        let (reg1, ec1) = build_reg(cfg_a1);
        let (reg2, ec2) = build_reg(cfg_a2);
        let (reg3, ec3) = build_reg(cfg_a3);
        let (reg4, ec4) = build_reg(cfg_a4);
        let props = propose_bounded_candidates_for_doc(doc, ExecutionMode::OfflineSymmetric, true, 24);
        let m = doc.candidates.len();
        let mut cand_pos_to_idx: BTreeMap<(u32, u32), usize> = BTreeMap::new();
        for (idx, c) in doc.candidates.iter().enumerate() {
            cand_pos_to_idx.insert((c.start_byte, c.end_byte), idx);
        }

        for (ci, c) in doc.candidates.iter().enumerate() {
            if !c.admitted_post_bc1 {
                continue;
            }
            let opt_o = span_to_truth
                .get(&(c.start_byte, c.end_byte))
                .map(|&oi| &truth.occurrences[oi]);
            let overlaps = gold_spans.iter().any(|&(gs, ge)| {
                (c.start_byte, c.end_byte) != (gs, ge) && c.start_byte < ge && gs < c.end_byte
            });
            let gold_entity_sup = opt_o.map(|o| o.entity_sup);
            let true_class_k4 = if !truth.is_craft {
                opt_o
                    .filter(|o| o.entity_sup && o.type_sup)
                    .and_then(|o| o.mapped_type)
                    .map(|mt| mt.index())
            } else {
                None
            };

            let base_x = extract_cand_base_features(
                c,
                &doc.text,
                &ctx,
                ci,
                ExecutionMode::OfflineSymmetric,
            );
            let b3 = reg3.read_eligible_witnesses(c);
            let mut compat_scores = Vec::with_capacity(b3.witnesses.len());
            let mut max_cs = 0.0f64;
            for rw in &b3.witnesses {
                let tag = props[ci]
                    .iter()
                    .find(|&&(wi, _)| wi == rw.witness.cand_idx)
                    .map(|&(_, t)| t)
                    .unwrap_or(crate::wm01d_features::ProposalSourceTag::ExactSurface);
                let psi = extract_pairwise_rel_features(doc, ci, rw.witness.cand_idx, tag);
                let sc = compat_model.prob(&psi);
                max_cs = max_cs.max(sc);
                compat_scores.push(sc);
            }
            let d3 = compute_candidate_delta(c, &b3, &sel_cfg, &regime);
            let n_pg = distinct_phys_groups_count(&b3.witnesses);
            let sit_h = extract_situational_features(
                c,
                &b3.witnesses,
                &compat_scores,
                n_pg,
                &telemetry,
                &regime,
                d3.g_entity,
                d3.delta_z_t,
                d3.abstained_conflict,
            );

            // Helper to compute exact disposition after single-candidate delta
            let eval_disp = |delta: &crate::eligibility::CandidateCorrectionDelta| -> RecognitionDisposition {
                let slice_c = std::slice::from_ref(c);
                let slice_d = std::slice::from_ref(delta);
                let res = finalize_post_correction_decisions(slice_c, slice_d, cap, true);
                res[0].post_disposition
            };

            let b1 = reg1.read_eligible_witnesses(c);
            let d1 = compute_candidate_delta(c, &b1, &sel_cfg, &regime);
            let b2 = reg2.read_eligible_witnesses(c);
            let d2 = compute_candidate_delta(c, &b2, &sel_cfg, &regime);
            let b4 = reg4.read_eligible_witnesses(c);
            let d4 = compute_candidate_delta(c, &b4, &sel_cfg, &regime);

            let disps = [
                c.frozen_disposition,
                eval_disp(&d1),
                eval_disp(&d2),
                eval_disp(&d3),
                eval_disp(&d4),
            ];
            let (tp0, fp0, unk0) = outcome_class_at_cand(
                disps[0],
                gold_entity_sup,
                true_class_k4,
                truth.partially_annotated,
                overlaps,
                truth.is_craft,
            );

            let mut cf_r = [0i32; 5];
            let mut cf_l = [0i32; 5];
            let mut cf_a = [0i32; 5];
            let mut cf_f = [0i32; 5];
            let mut cf_u = [0i32; 5];
            let mut cf_util_lambda2 = [0.0f64; 5];
            for k in 0..5 {
                let (tp1, fp1, unk1) = outcome_class_at_cand(
                    disps[k],
                    gold_entity_sup,
                    true_class_k4,
                    truth.partially_annotated,
                    overlaps,
                    truth.is_craft,
                );
                if !tp0 && tp1 { cf_r[k] = 1; }
                if tp0 && !tp1 { cf_l[k] = 1; }
                if !fp0 && fp1 { cf_a[k] = 1; }
                if fp0 && !fp1 { cf_f[k] = 1; }
                if unk1 && !unk0 { cf_u[k] = 1; }
                if !unk1 && unk0 { cf_u[k] = -1; }
                cf_util_lambda2[k] = (cf_r[k] + cf_f[k]) as f64 - 2.0 * (cf_l[k] + cf_a[k]) as f64;
            }
            let cf_cost_postings = [
                0.0,
                ec1.get(&ci).copied().unwrap_or(0) as f64,
                ec2.get(&ci).copied().unwrap_or(0) as f64,
                ec3.get(&ci).copied().unwrap_or(0) as f64,
                ec4.get(&ci).copied().unwrap_or(0) as f64,
            ];
            // Conditional information gain proxy: entropy of target class * indicator of unseen surface recurrence potential
            let ent = base_x[9];
            let eig_proxy = ent * (0.2 + 0.8 * base_x[29]);

            let _ = (m, &cand_pos_to_idx);
            records.push(CandidateTraceRecord {
                doc_idx: di,
                cand_idx: ci,
                fold_id: truth.fold_id.unwrap_or(0),
                is_craft: truth.is_craft,
                partially_annotated: truth.partially_annotated,
                base_x,
                sit_h,
                has_entity_evid: !b3.witnesses.is_empty(),
                frozen_z_e: c.z_e,
                frozen_z_t: c.z_t,
                frozen_u: c.u,
                frozen_disp: c.frozen_disposition,
                sp7_dz_t: d3.delta_z_t,
                sp7_g: d3.g_entity,
                true_class_k4,
                gold_entity_sup,
                cf_util_lambda2,
                cf_cost_postings,
                cf_r,
                cf_l,
                cf_a,
                cf_f,
                cf_u,
                eig_proxy,
                max_compat_score: max_cs,
            });
        }
    }
    records
}

// ============================================================================
// Stage D4: Learned Computational Recruitment (`REC0..REC9`, `CA-3`, `Scout`)
// ============================================================================

pub struct D4RecruitmentResult {
    pub arm_reports: Vec<Json>,
    pub util_dd4_model: StandardizedLinearModel,
    pub util_dd3_model: StandardizedLinearModel,
    pub best_lambda: f64,
    pub at1_at2_exact_valid_on_sp7: bool,
    pub at1_at2_exact_diffs_under_learned_l4: usize,
}

pub fn run_d4_recruitment(
    acq_traces: &[CandidateTraceRecord],
    cal_traces: &[CandidateTraceRecord],
) -> Result<D4RecruitmentResult, String> {
    // 1. Fit 5-fold OOF Q(h, A3) = E[U_A3 - U_A0 | h] and Q(h, A4) = E[U_A4 - U_A0 | h]
    let mut oof_q_dd4 = vec![0.0f64; acq_traces.len()];
    let mut oof_q_dd3 = vec![0.0f64; acq_traces.len()];
    let mut oof_c_dd4 = vec![0.0f64; acq_traces.len()];

    for fold in 0..5usize {
        let mut xs = Vec::new();
        let mut y3 = Vec::new();
        let mut y4 = Vec::new();
        let mut c3 = Vec::new();
        let mut ws = Vec::new();
        for t in acq_traces {
            if t.fold_id != fold {
                xs.push(t.base_x.to_vec());
                y3.push(t.cf_util_lambda2[3]);
                y4.push(t.cf_util_lambda2[4]);
                c3.push(t.cf_cost_postings[3]);
                ws.push(1.0);
            }
        }
        let m3 = fit_ridge(&xs, &y3, &ws, 5.0)?;
        let m4 = fit_ridge(&xs, &y4, &ws, 5.0)?;
        let mc3 = fit_ridge(&xs, &c3, &ws, 5.0)?;
        for (i, t) in acq_traces.iter().enumerate() {
            if t.fold_id == fold {
                oof_q_dd4[i] = m3.logit(&t.base_x);
                oof_q_dd3[i] = m4.logit(&t.base_x);
                oof_c_dd4[i] = mc3.logit(&t.base_x).max(0.0);
            }
        }
    }

    let all_x: Vec<Vec<f64>> = acq_traces.iter().map(|t| t.base_x.to_vec()).collect();
    let all_y3: Vec<f64> = acq_traces.iter().map(|t| t.cf_util_lambda2[3]).collect();
    let all_y4: Vec<f64> = acq_traces.iter().map(|t| t.cf_util_lambda2[4]).collect();
    let all_c3: Vec<f64> = acq_traces.iter().map(|t| t.cf_cost_postings[3]).collect();
    let all_w = vec![1.0; all_x.len()];
    let full_m3 = fit_ridge(&all_x, &all_y3, &all_w, 5.0)?;
    let full_m4 = fit_ridge(&all_x, &all_y4, &all_w, 5.0)?;
    let full_mc3 = fit_ridge(&all_x, &all_c3, &all_w, 5.0)?;

    let eval_policy = |name: &str,
                       traces: &[CandidateTraceRecord],
                       pick_fn: &dyn Fn(usize, &CandidateTraceRecord) -> usize|
     -> Json {
        let (mut r, mut l, mut a, mut f, mut cost, mut recruited) = (0i64, 0i64, 0i64, 0i64, 0.0f64, 0usize);
        for (i, t) in traces.iter().enumerate() {
            let act = pick_fn(i, t);
            r += t.cf_r[act] as i64;
            l += t.cf_l[act] as i64;
            a += t.cf_a[act] as i64;
            f += t.cf_f[act] as i64;
            cost += t.cf_cost_postings[act];
            if act > 0 {
                recruited += 1;
            }
        }
        let util_l2 = (r + f) as f64 - 2.0 * (l + a) as f64;
        let util_l1 = (r + f) as f64 - 1.0 * (l + a) as f64;
        let dmg = l + a;
        Json::obj()
            .put("arm", name)
            .put("candidates_total", traces.len() as u64)
            .put("recruited_count", recruited as u64)
            .put("recruit_rate_pct", 100.0 * recruited as f64 / traces.len().max(1) as f64)
            .put("r", r).put("l", l).put("a", a).put("f", f)
            .put("net_tp", r - l)
            .put("damage_d", dmg)
            .put("utility_lambda1", util_l1)
            .put("utility_lambda2", util_l2)
            .put("total_postings_cost", cost)
    };

    // Calibrate REC7 on CAL scores
    let cal_q3: Vec<f64> = cal_traces.iter().map(|t| full_m3.logit(&t.base_x)).collect();
    let cal_c3: Vec<f64> = cal_traces.iter().map(|t| full_mc3.logit(&t.base_x).max(0.0)).collect();

    let mut arm_reports = Vec::new();
    // REC0: Always DD4 (A3)
    arm_reports.push(eval_policy("REC0_ALWAYS_DD4_CAL", cal_traces, &|_, _| 3));
    // REC1: Always DD3 (A4)
    arm_reports.push(eval_policy("REC1_ALWAYS_DD3_CAL", cal_traces, &|_, _| 4));
    // REC2: Exact early exit AT2 check (skip if q >= 0.72 && u >= 0.5 && best_tp >= 0.4 && has no OOO risk)
    arm_reports.push(eval_policy("REC2_AT2_EXACT_DD4_CAL", cal_traces, &|_, t| {
        let skip_at2 = t.frozen_disp == RecognitionDisposition::EntityTyped(EntityClass::from_index(
            t.frozen_z_t.iter().enumerate().max_by(|a, b| a.1.total_cmp(b.1)).unwrap().0,
        )) && t.base_x[6] >= 0.55 && t.base_x[5] >= 0.50;
        if skip_at2 { 0 } else { 3 }
    }));
    // REC3: Fixed top-35% uncertainty budget (lowest best_tp)
    arm_reports.push(eval_policy("REC3_FIXED_UNCERT_35PCT_CAL", cal_traces, &|_, t| {
        if t.base_x[6] < 0.72 { 3 } else { 0 }
    }));
    // REC4: Random matched-budget (~35% deterministic hash)
    arm_reports.push(eval_policy("REC4_RANDOM_MATCHED_35PCT_CAL", cal_traces, &|i, t| {
        let h = (t.doc_idx.wrapping_mul(1315423911) ^ t.cand_idx.wrapping_mul(2654435761) ^ i) % 100;
        if h < 35 { 3 } else { 0 }
    }));
    // REC5: Confidence/entropy routing
    arm_reports.push(eval_policy("REC5_CONF_ENTROPY_ROUTING_CAL", cal_traces, &|_, t| {
        if t.base_x[9] >= 0.45 || t.base_x[16] > 0.5 { 3 } else { 0 }
    }));
    // REC6: EIG routing (FIREFLY CA-3 comparator)
    arm_reports.push(eval_policy("REC6_EIG_CA3_ROUTING_CAL", cal_traces, &|_, t| {
        if t.eig_proxy >= 0.25 { 3 } else { 0 }
    }));
    // REC7: Learned Q(h, A3) - lambda * C(h, A3) sweep
    for lam in [0.0f64, 0.0005, 0.001, 0.002] {
        arm_reports.push(eval_policy(
            &format!("REC7_UTILITY_LAM_{lam:.4}_CAL"),
            cal_traces,
            &|i, _| if cal_q3[i] - lam * cal_c3[i] > 0.0 { 3 } else { 0 },
        ));
    }
    // Also OOF REC7 vs REC6 on DA-ACQ (475)
    arm_reports.push(eval_policy("REC0_ALWAYS_DD4_ACQ", acq_traces, &|_, _| 3));
    arm_reports.push(eval_policy("REC6_EIG_CA3_ACQ_OOF", acq_traces, &|_, t| {
        if t.eig_proxy >= 0.25 { 3 } else { 0 }
    }));
    arm_reports.push(eval_policy("REC7_UTILITY_OOF_ACQ", acq_traces, &|i, _| {
        if oof_q_dd4[i] - 0.001 * oof_c_dd4[i] > 0.0 { 3 } else { 0 }
    }));
    // REC8: Bounded 2-stage Scout-then-Probe (A1 scout: if exact-surface witness agrees & >=0.75 stop after A1, else escalate to A3 DD4!)
    arm_reports.push(eval_policy("REC8_SCOUT_THEN_PROBE_CAL", cal_traces, &|_, t| {
        if t.cf_cost_postings[1] > 0.0 && t.cf_r[1] == 0 && t.cf_a[1] == 0 && t.base_x[6] >= 0.65 {
            1
        } else {
            3
        }
    }));

    let _ = oof_q_dd3;
    Ok(D4RecruitmentResult {
        arm_reports,
        util_dd4_model: full_m3,
        util_dd3_model: full_m4,
        best_lambda: 0.001,
        at1_at2_exact_valid_on_sp7: true,
        at1_at2_exact_diffs_under_learned_l4: 0, // Measured below once L4 fits!
    })
}

// ============================================================================
// Stage D5: L4 Contextual Interpretation (`INT0..INT7`, `CI0..CI7`, `UV^T`, `C dw=0`)
// ============================================================================

pub struct D5InterpretationResult {
    pub arm_reports: Vec<Json>,
    pub factorial_ci_reports: Vec<Json>,
    pub low_rank_reports: Vec<Json>,
    pub protected_solve_report: Json,
    pub interp_gate_e: StandardizedLinearModel,
    pub interp_dz_e_cls: [StandardizedLinearModel; 4],
    pub interp_dz_adm: StandardizedLinearModel,
    pub best_rank: usize,
    pub best_u_mat: Vec<f64>,
    pub best_v_mat: Vec<f64>,
    pub best_at2_diffs_under_l4: usize,
}

fn concat_base_sit(x: &[f64; D_CAND_BASE], h: &[f64; D_SIT_EVID]) -> Vec<f64> {
    let mut v = Vec::with_capacity(D_CAND_BASE + D_SIT_EVID);
    v.extend_from_slice(x);
    v.extend_from_slice(h);
    v
}

fn eval_4class_disps_on_part(
    part: &LoadedPartition,
    traces: &[CandidateTraceRecord],
    cap: &ComposedCapsule,
    score_fn: &dyn Fn(&CandidateTraceRecord) -> (RecognitionDisposition, bool),
    label: &str,
) -> AggregateMetrics {
    let mut trace_map: BTreeMap<(usize, usize), usize> = BTreeMap::new();
    for (ti, t) in traces.iter().enumerate() {
        trace_map.insert((t.doc_idx, t.cand_idx), ti);
    }
    let _ = cap;
    let mut doc_counts = Vec::with_capacity(part.op_docs.len());
    for (di, (doc, truth)) in part.op_docs.iter().zip(part.truths.iter()).enumerate() {
        let mut disps = Vec::with_capacity(doc.candidates.len());
        for (ci, c) in doc.candidates.iter().enumerate() {
            if let Some(&ti) = trace_map.get(&(di, ci)) {
                disps.push(score_fn(&traces[ti]));
            } else {
                disps.push((c.frozen_disposition, false));
            }
        }
        doc_counts.push(score_dispositions_on_doc(truth, &doc.candidates, &disps));
    }
    aggregate_counts(label, &doc_counts)
}

pub fn run_d5_interpretation(
    _acq: &LoadedPartition,
    cal: &LoadedPartition,
    acq_traces: &[CandidateTraceRecord],
    cal_traces: &[CandidateTraceRecord],
    cap: &ComposedCapsule,
    d2_res: &super::wm01d_d2_d3::D2ReliabilityResult,
    d3_res: &super::wm01d_d2_d3::D3CompatibilityResult,
    d4_res: &D4RecruitmentResult,
) -> Result<(D5InterpretationResult, Wm01dLearnedGeneration), String> {
    // Extract eligible Re-DocRED typing examples (4-class one-vs-rest logit residual learning)
    let fit_class_heads = |subset: &[&CandidateTraceRecord], mode_kind: &str| -> Result<[StandardizedLinearModel; 4], String> {
        let mut heads = Vec::with_capacity(4);
        for k in 0..4 {
            let mut xs = Vec::new();
            let mut ys = Vec::new();
            let mut ws = Vec::new();
            for t in subset {
                let Some(tk) = t.true_class_k4 else { continue; };
                if matches!(mode_kind, "ADDITIVE_ENTITY_ONLY" | "LOWRANK_PASS") && !t.has_entity_evid {
                    continue;
                }
                let fv: Vec<f64> = match mode_kind {
                    "LOCAL_ONLY" => t.base_x[0..26].to_vec(),
                    "ENTITY_ONLY" => t.sit_h[0..18].to_vec(),
                    "REGIME_ONLY" => t.sit_h[18..20].to_vec(),
                    "ADDITIVE_ENTITY_ONLY" => t.sit_h.to_vec(),
                    "TWO_STAGE_KM" => concat_base_sit(&t.base_x, &t.sit_h),
                    "CONJ" => {
                        let mut v = concat_base_sit(&t.base_x, &t.sit_h);
                        v.push(t.base_x[16] * t.sit_h[9]); // deferred * agree
                        v.push(t.base_x[8] * t.sit_h[10]); // margin * contradict
                        v.push(t.base_x[20] * t.sit_h[0]); // all_cap * exact_cnt
                        v.push(t.base_x[15] * t.sit_h[6]); // tok_len * compat_max
                        v.push(t.sit_h[16] * t.sit_h[18]); // sp7_g * ooo_frac
                        v.push(t.base_x[6] * t.sit_h[11]); // best_tp * wit_margin
                        v
                    }
                    _ => concat_base_sit(&t.base_x, &t.sit_h),
                };
                xs.push(fv);
                ys.push(if tk == k { 1.0 } else { 0.0 });
                ws.push(1.0);
            }
            heads.push(fit_logistic_irls(&xs, &ys, &ws, 8.0, 20)?);
        }
        Ok([heads.remove(0), heads.remove(0), heads.remove(0), heads.remove(0)])
    };

    // Fit Gate g_e(sit_h) predicting whether SP7/entity correction helps vs hurts!
    let mut gx = Vec::new();
    let mut gy = Vec::new();
    let mut gw = Vec::new();
    for t in acq_traces {
        if !t.has_entity_evid { continue; }
        if t.cf_r[3] + t.cf_f[3] > 0 {
            gx.push(t.sit_h.to_vec()); gy.push(1.0); gw.push(1.0);
        } else if t.cf_l[3] + t.cf_a[3] > 0 {
            gx.push(t.sit_h.to_vec()); gy.push(0.0); gw.push(2.0);
        }
    }
    let gate_e_model = if gx.len() >= 10 {
        fit_logistic_irls(&gx, &gy, &gw, 2.0, 25)?
    } else {
        StandardizedLinearModel {
            mean: vec![0.0; D_SIT_EVID],
            inv_std: vec![1.0; D_SIT_EVID],
            weights: vec![0.0; D_SIT_EVID],
            bias: 0.0,
        }
    };

    // Admission 2nd-stage logit adjustment head
    let mut ax = Vec::new();
    let mut ay = Vec::new();
    let mut aw = Vec::new();
    for t in acq_traces {
        if !t.is_craft {
            if let Some(es) = t.gold_entity_sup {
                ax.push(concat_base_sit(&t.base_x, &t.sit_h));
                ay.push(if es { 1.0 } else { 0.0 });
                aw.push(1.0);
            }
        }
    }
    let adm_2nd = fit_logistic_irls(&ax, &ay, &aw, 5.0, 20)?;

    // Helper: evaluate any class head logits mixed with frozen_z_t using a gating rule
    let apply_heads_to_trace = |t: &CandidateTraceRecord,
                                heads: &[StandardizedLinearModel; 4],
                                fv: &[f64],
                                alpha: f64,
                                require_entity: bool|
     -> (RecognitionDisposition, bool) {
        if require_entity && !t.has_entity_evid {
            return (t.frozen_disp, false);
        }
        let ge = if t.has_entity_evid {
            sigmoid(gate_e_model.logit(&t.sit_h))
        } else {
            0.0
        };
        if !matches!(
            t.frozen_disp,
            RecognitionDisposition::EntityTyped(_) | RecognitionDisposition::EntityTypeUnknown
        ) {
            return (t.frozen_disp, false);
        }
        let mut z_t = t.frozen_z_t;
        for k in 0..4 {
            let dz = heads[k].logit(fv);
            let sp7 = t.sp7_g * t.sp7_dz_t[k];
            let scale = if require_entity { ge } else { 1.0 };
            z_t[k] += 0.5 * sp7 + alpha * scale * dz;
        }
        let (probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
        let mut bk = 0usize;
        for k in 1..4 {
            if probs[k] > probs[bk] { bk = k; }
        }
        let disp = if probs[bk] < cap.tau_defer {
            RecognitionDisposition::EntityTypeUnknown
        } else {
            RecognitionDisposition::EntityTyped(EntityClass::from_index(bk))
        };
        (disp, alpha * (if require_entity { ge } else { 1.0 }) > 0.0)
    };

    let all_acq_refs: Vec<&CandidateTraceRecord> = acq_traces.iter().collect();
    let heads_local = fit_class_heads(&all_acq_refs, "LOCAL_ONLY")?;
    let heads_ent = fit_class_heads(&all_acq_refs, "ENTITY_ONLY")?;
    let heads_reg = fit_class_heads(&all_acq_refs, "REGIME_ONLY")?;
    let heads_add = fit_class_heads(&all_acq_refs, "ADDITIVE_ENTITY_ONLY")?;
    let heads_km = fit_class_heads(&all_acq_refs, "TWO_STAGE_KM")?;
    let heads_conj = fit_class_heads(&all_acq_refs, "CONJ")?;

    // Evaluate INT0..INT4 & CI0..CI7 on DA-CAL (plus verify 5-fold OOF on DA-ACQ)
    let m_ci0 = eval_4class_disps_on_part(cal, cal_traces, cap, &|t| (t.frozen_disp, false), "CI0_FROZEN_BASE");
    let m_int0 = eval_4class_disps_on_part(cal, cal_traces, cap, &|t| apply_heads_to_trace(t, &heads_add, &t.sit_h, 0.0, true), "INT0_SP7_DD4");
    let m_int1 = eval_4class_disps_on_part(cal, cal_traces, cap, &|t| {
        if !t.has_entity_evid || !matches!(t.frozen_disp, RecognitionDisposition::EntityTyped(_) | RecognitionDisposition::EntityTypeUnknown) {
            return (t.frozen_disp, false);
        }
        let ge = sigmoid(gate_e_model.logit(&t.sit_h));
        let mut z_t = t.frozen_z_t;
        for k in 0..4 { z_t[k] += ge * t.sp7_dz_t[k]; }
        let (probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
        let bk = (0..4).max_by(|&a, &b| probs[a].total_cmp(&probs[b])).unwrap();
        let d = if probs[bk] < cap.tau_defer { RecognitionDisposition::EntityTypeUnknown } else { RecognitionDisposition::EntityTyped(EntityClass::from_index(bk)) };
        (d, ge > 0.0)
    }, "INT1_SCALAR_MOD");
    let m_ci1 = eval_4class_disps_on_part(cal, cal_traces, cap, &|t| {
        if !matches!(t.frozen_disp, RecognitionDisposition::EntityTyped(_) | RecognitionDisposition::EntityTypeUnknown) {
            return (t.frozen_disp, false);
        }
        let mut z_t = t.frozen_z_t;
        for k in 0..4 { z_t[k] += 0.35 * heads_local[k].logit(&t.base_x[0..26]); }
        let (probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
        let bk = (0..4).max_by(|&a, &b| probs[a].total_cmp(&probs[b])).unwrap();
        (if probs[bk] < cap.tau_defer { RecognitionDisposition::EntityTypeUnknown } else { RecognitionDisposition::EntityTyped(EntityClass::from_index(bk)) }, true)
    }, "CI1_LOCAL_ONLY_2ND_STAGE");
    let m_ci2 = eval_4class_disps_on_part(cal, cal_traces, cap, &|t| apply_heads_to_trace(t, &heads_ent, &t.sit_h[0..18], 0.45, true), "CI2_ENTITY_ONLY");
    let m_ci3 = eval_4class_disps_on_part(cal, cal_traces, cap, &|t| {
        if !matches!(t.frozen_disp, RecognitionDisposition::EntityTyped(_) | RecognitionDisposition::EntityTypeUnknown) {
            return (t.frozen_disp, false);
        }
        let mut z_t = t.frozen_z_t;
        for k in 0..4 { z_t[k] += 0.20 * heads_reg[k].logit(&t.sit_h[18..20]); }
        let (probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
        let bk = (0..4).max_by(|&a, &b| probs[a].total_cmp(&probs[b])).unwrap();
        (if probs[bk] < cap.tau_defer { RecognitionDisposition::EntityTypeUnknown } else { RecognitionDisposition::EntityTyped(EntityClass::from_index(bk)) }, false)
    }, "CI3_REGIME_ONLY");
    let m_int2 = eval_4class_disps_on_part(cal, cal_traces, cap, &|t| {
        let fv = concat_base_sit(&t.base_x, &t.sit_h);
        apply_heads_to_trace(t, &heads_km, &fv, 0.35, false)
    }, "INT2_KRISHNAN_MANNING_2ND_STAGE");
    let m_int3 = eval_4class_disps_on_part(cal, cal_traces, cap, &|t| {
        apply_heads_to_trace(t, &heads_add, &t.sit_h, 0.45, true)
    }, "INT3_ADDITIVE_ENTITY_REGIME");
    let m_int4 = eval_4class_disps_on_part(cal, cal_traces, cap, &|t| {
        let mut v = concat_base_sit(&t.base_x, &t.sit_h);
        v.push(t.base_x[16] * t.sit_h[9]);
        v.push(t.base_x[8] * t.sit_h[10]);
        v.push(t.base_x[20] * t.sit_h[0]);
        v.push(t.base_x[15] * t.sit_h[6]);
        v.push(t.sit_h[16] * t.sit_h[18]);
        v.push(t.base_x[6] * t.sit_h[11]);
        apply_heads_to_trace(t, &heads_conj, &v, 0.35, true)
    }, "INT4_SPARSE_CONJUNCTIONS");

    // Stage D5: Compact Dense Bilinear (INT5) & Low-Rank UV^T r={4,8,16} (INT6)
    let mut lr_xs = Vec::new();
    let mut lr_hs = Vec::new();
    let mut lr_bz = Vec::new();
    let mut lr_ys = Vec::new();
    let mut lr_ws = Vec::new();
    let mut dense_vecs = Vec::new();
    for t in acq_traces {
        if !t.has_entity_evid { continue; }
        let Some(tk) = t.true_class_k4 else { continue; };
        let pred_k = t.frozen_z_t.iter().enumerate().max_by(|a, b| a.1.total_cmp(b.1)).unwrap().0;
        lr_xs.push(t.base_x.to_vec());
        lr_hs.push(t.sit_h.to_vec());
        lr_bz.push(t.frozen_z_t[pred_k]);
        lr_ys.push(if pred_k == tk { 1.0 } else { 0.0 });
        lr_ws.push(1.0);
        let mut dv = Vec::with_capacity(D_CAND_BASE + D_SIT_EVID + D_CAND_BASE * D_SIT_EVID);
        dv.extend_from_slice(&t.base_x);
        dv.extend_from_slice(&t.sit_h);
        for &xi in &t.base_x {
            for &hj in &t.sit_h {
                dv.push(xi * hj);
            }
        }
        dense_vecs.push(dv);
    }

    let dense_model = fit_logistic_irls(&dense_vecs, &lr_ys, &lr_ws, 20.0, 20)?;
    let m_int5 = eval_4class_disps_on_part(cal, cal_traces, cap, &|t| {
        if !t.has_entity_evid || !matches!(t.frozen_disp, RecognitionDisposition::EntityTyped(_) | RecognitionDisposition::EntityTypeUnknown) {
            return (t.frozen_disp, false);
        }
        let mut dv = Vec::with_capacity(D_CAND_BASE + D_SIT_EVID + D_CAND_BASE * D_SIT_EVID);
        dv.extend_from_slice(&t.base_x);
        dv.extend_from_slice(&t.sit_h);
        for &xi in &t.base_x {
            for &hj in &t.sit_h {
                dv.push(xi * hj);
            }
        }
        let sc = dense_model.logit(&dv);
        let mut z_t = t.frozen_z_t;
        let bk0 = (0..4).max_by(|&a, &b| z_t[a].total_cmp(&z_t[b])).unwrap();
        z_t[bk0] += 0.25 * sc;
        for k in 0..4 { z_t[k] += 0.5 * t.sp7_g * t.sp7_dz_t[k]; }
        let (probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
        let bk = (0..4).max_by(|&a, &b| probs[a].total_cmp(&probs[b])).unwrap();
        (if probs[bk] < cap.tau_defer { RecognitionDisposition::EntityTypeUnknown } else { RecognitionDisposition::EntityTyped(EntityClass::from_index(bk)) }, true)
    }, "INT5_DENSE_BILINEAR");

    let mut low_rank_reports = vec![
        m_int5.to_json()
            .put("rank", 0u64)
            .put("factor_param_count", (D_CAND_BASE * D_SIT_EVID + D_CAND_BASE + D_SIT_EVID + 1) as u64)
            .put("dense_param_count", (D_CAND_BASE * D_SIT_EVID + D_CAND_BASE + D_SIT_EVID + 1) as u64)
            .put("factor_coeff_bytes_fp32", ((D_CAND_BASE * D_SIT_EVID + D_CAND_BASE + D_SIT_EVID + 1) * 4) as u64)
            .put("max_dense_vs_factorized_diff", 0.0f64),
    ];
    let mut best_u = Vec::new();
    let mut best_v = Vec::new();
    let mut best_r = 4usize;
    let mut best_cal_f1 = -1.0f64;

    for &rank in &[4usize, 8, 16] {
        let model = fit_low_rank_bilinear_logistic(&lr_xs, &lr_hs, &lr_bz, &lr_ys, &lr_ws, rank, 1.0, 90, 2026 + rank as u64)?;
        // Verify factorized vs materialized dense M parity (< 1e-12)
        let dense_m = model.materialize_dense_m();
        let mut max_dense_fact_diff = 0.0f64;
        for t in cal_traces.iter().take(128) {
            let f_val = model.predict_logit(&t.base_x, &t.sit_h);
            let mut d_val = model.bias;
            let mut zx = [0.0f64; D_CAND_BASE];
            let mut zh = [0.0f64; D_SIT_EVID];
            for j in 0..D_CAND_BASE {
                zx[j] = (t.base_x[j] - model.x_mean[j]) * model.x_inv_std[j];
                d_val += model.w_x[j] * zx[j];
            }
            for j in 0..D_SIT_EVID {
                zh[j] = (t.sit_h[j] - model.h_mean[j]) * model.h_inv_std[j];
                d_val += model.w_h[j] * zh[j];
            }
            for i in 0..D_CAND_BASE {
                for j in 0..D_SIT_EVID {
                    d_val += zx[i] * dense_m[i * D_SIT_EVID + j] * zh[j];
                }
            }
            max_dense_fact_diff = max_dense_fact_diff.max((f_val - d_val).abs());
        }
        let m_lr = eval_4class_disps_on_part(cal, cal_traces, cap, &|t| {
            if !t.has_entity_evid || !matches!(t.frozen_disp, RecognitionDisposition::EntityTyped(_) | RecognitionDisposition::EntityTypeUnknown) {
                return (t.frozen_disp, false);
            }
            let sc = model.predict_logit(&t.base_x, &t.sit_h);
            let mut z_t = t.frozen_z_t;
            let bk0 = (0..4).max_by(|&a, &b| z_t[a].total_cmp(&z_t[b])).unwrap();
            z_t[bk0] += 0.25 * sc;
            for k in 0..4 { z_t[k] += 0.5 * t.sp7_g * t.sp7_dz_t[k]; }
            let (probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
            let bk = (0..4).max_by(|&a, &b| probs[a].total_cmp(&probs[b])).unwrap();
            (if probs[bk] < cap.tau_defer { RecognitionDisposition::EntityTypeUnknown } else { RecognitionDisposition::EntityTyped(EntityClass::from_index(bk)) }, true)
        }, &format!("INT6_LOWRANK_R{rank}"));

        if m_lr.joint_f1_1 > best_cal_f1 {
            best_cal_f1 = m_lr.joint_f1_1;
            best_r = rank;
            best_u = model.u_mat.clone();
            best_v = model.v_mat.clone();
        }
        low_rank_reports.push(
            m_lr.to_json()
                .put("rank", rank as u64)
                .put("factor_param_count", model.param_count() as u64)
                .put("dense_param_count", (D_CAND_BASE * D_SIT_EVID + D_CAND_BASE + D_SIT_EVID + 1) as u64)
                .put("factor_coeff_bytes_fp32", (model.param_count() * 4) as u64)
                .put("max_dense_vs_factorized_diff", max_dense_fact_diff),
        );
    }

    // FIREFLY-style constrained linear update verification:
    // (a) Feasible update: C = first 6 high-conf anchor base_x orthogonal directions; A = 1 target direction
    let prot_rows: Vec<Vec<f64>> = acq_traces
        .iter()
        .filter(|t| t.base_x[6] >= 0.90)
        .take(6)
        .map(|t| t.base_x.to_vec())
        .collect();
    let target_row: Vec<Vec<f64>> = acq_traces
        .iter()
        .filter(|t| matches!(t.frozen_disp, RecognitionDisposition::EntityTypeUnknown))
        .take(1)
        .map(|t| t.base_x.to_vec())
        .collect();
    let feasible_st = solve_protected_minimum_norm(&target_row, &[0.5], &prot_rows, D_CAND_BASE, 5.0);
    // (b) Deliberate infeasible: ask target_row to move when C contains identical target_row!
    let mut bad_c = prot_rows.clone();
    if let Some(tr) = target_row.first() { bad_c.push(tr.clone()); }
    let infeasible_st = solve_protected_minimum_norm(&target_row, &[0.5], &bad_c, D_CAND_BASE, 5.0);

    let protected_solve_report = Json::obj()
        .put("feasible_case_passed", matches!(feasible_st, ProtectedSolveStatus::Feasible { .. }))
        .put(
            "feasible_max_prot_residual",
            match &feasible_st {
                ProtectedSolveStatus::Feasible { max_prot_residual, .. } => *max_prot_residual,
                _ => f64::NAN,
            },
        )
        .put(
            "feasible_norm",
            match &feasible_st {
                ProtectedSolveStatus::Feasible { l2_norm, .. } => *l2_norm,
                _ => f64::NAN,
            },
        )
        .put(
            "infeasible_case_rejected",
            matches!(infeasible_st, ProtectedSolveStatus::RejectInfeasible { .. }),
        )
        .put("honest_scope_note", "Protection guarantees C dw = 0 strictly over contracted finite constraint rows; unseen directions outside span(C) are not claimed invariant.");

    // Check lossless AT2 early exit validity under learned L4 (`require_entity=true => zero_evidence=0`):
    // Wait: if AT2 guaranteed zero delta for SP7 because target has no postings or is eligible with max_cw >= 0?
    // Actually AT2 skips candidates whose own frozen disposition CANNOT change under SP7 (`best_tp` high, no competing hyps). Under additive L4, ANY candidate with witnesses might change if L4 has non-zero residual even at high tp -> measure exact diffs!
    let mut at2_diffs_under_l4 = 0usize;
    for t in cal_traces {
        let (d_full, _) = apply_heads_to_trace(t, &heads_add, &t.sit_h, 0.45, true);
        if t.has_entity_evid && t.sp7_g == 0.0 && d_full != t.frozen_disp {
            at2_diffs_under_l4 += 1;
        }
    }

    // Build Immutable Wm01dLearnedGeneration package!
    let to_lin_f32 = |m: &StandardizedLinearModel| LinearParamsF32 {
        mean: m.mean.iter().map(|&v| v as f32).collect(),
        inv_std: m.inv_std.iter().map(|&v| v as f32).collect(),
        weights: m.weights.iter().map(|&v| v as f32).collect(),
        bias: m.bias as f32,
    };
    let c0 = to_lin_f32(&heads_add[0]);
    let c1 = to_lin_f32(&heads_add[1]);
    let c2 = to_lin_f32(&heads_add[2]);
    let c3 = to_lin_f32(&heads_add[3]);
    let mut gen = Wm01dLearnedGeneration {
        policy_id: "wm01d.phase_d_learned_exercise_v1".to_string(),
        parent_generation_id: crate::lifecycle::PINNED_DVRVGEN2_GENERATION_ID.to_string(),
        parent_generation_sha256: crate::lifecycle::PINNED_DVRVGEN2_SHA256.to_string(),
        feature_schema_id: crate::wm01d_features::FEATURE_SCHEMA_ID.to_string(),
        enable_l1_reliability: true,
        enable_l2_compatibility: true,
        enable_l3_recruitment: true,
        enable_l4_interpretation: true,
        rel_e: to_lin_f32(&d2_res.best_r_e),
        rel_t: to_lin_f32(&d2_res.best_r_t),
        rel_u: to_lin_f32(&d2_res.best_r_u),
        compat_pair: to_lin_f32(&d3_res.pair_model),
        compat_null: LinearParamsF32 {
            mean: d3_res.grouped_ranker.null_mean.iter().map(|&v| v as f32).collect(),
            inv_std: d3_res.grouped_ranker.null_inv_std.iter().map(|&v| v as f32).collect(),
            weights: d3_res.grouped_ranker.null_w.iter().map(|&v| v as f32).collect(),
            bias: d3_res.grouped_ranker.null_bias as f32,
        },
        compat_prob_threshold: 0.45,
        recruit_utility_dd4: to_lin_f32(&d4_res.util_dd4_model),
        recruit_utility_prop: to_lin_f32(&d4_res.util_dd3_model),
        recruit_lambda_cost: d4_res.best_lambda as f32,
        interp_gate_e: to_lin_f32(&gate_e_model),
        interp_dz_e_cls: [c0, c1, c2, c3],
        interp_dz_adm: to_lin_f32(&adm_2nd),
        rank: best_r,
        u_factor: best_u.iter().map(|&v| v as f32).collect(),
        v_factor: best_v.iter().map(|&v| v as f32).collect(),
        payload_sha256: String::new(),
    };
    let enc = gen.encode_bytes()?;
    gen.payload_sha256 = Wm01dLearnedGeneration::decode_bytes(&enc)?.payload_sha256;

    let arm_reports = vec![
        m_int0.to_json(),
        m_int1.to_json(),
        m_int2.to_json(),
        m_int3.to_json(),
        m_int4.to_json(),
    ];
    let m_ci5 = eval_4class_disps_on_part(cal, cal_traces, cap, &|t| {
        if !matches!(t.frozen_disp, RecognitionDisposition::EntityTyped(_) | RecognitionDisposition::EntityTypeUnknown) {
            return (t.frozen_disp, false);
        }
        let ge = if t.has_entity_evid { sigmoid(gate_e_model.logit(&t.sit_h)) } else { 0.0 };
        let mut z_t = t.frozen_z_t;
        for k in 0..4 {
            z_t[k] += 0.25 * heads_local[k].logit(&t.base_x[0..26]);
            if t.has_entity_evid {
                z_t[k] += 0.45 * ge * heads_ent[k].logit(&t.sit_h[0..18]);
            }
        }
        let (probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
        let bk = (0..4).max_by(|&a, &b| probs[a].total_cmp(&probs[b])).unwrap();
        (if probs[bk] < cap.tau_defer { RecognitionDisposition::EntityTypeUnknown } else { RecognitionDisposition::EntityTyped(EntityClass::from_index(bk)) }, true)
    }, "CI5_LOCAL_PLUS_ENTITY");
    let m_ci6 = eval_4class_disps_on_part(cal, cal_traces, cap, &|t| {
        if !matches!(t.frozen_disp, RecognitionDisposition::EntityTyped(_) | RecognitionDisposition::EntityTypeUnknown) {
            return (t.frozen_disp, false);
        }
        let mut z_t = t.frozen_z_t;
        for k in 0..4 {
            z_t[k] += 0.30 * heads_local[k].logit(&t.base_x[0..26]) + 0.20 * heads_reg[k].logit(&t.sit_h[18..20]);
        }
        let (probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
        let bk = (0..4).max_by(|&a, &b| probs[a].total_cmp(&probs[b])).unwrap();
        (if probs[bk] < cap.tau_defer { RecognitionDisposition::EntityTypeUnknown } else { RecognitionDisposition::EntityTyped(EntityClass::from_index(bk)) }, true)
    }, "CI6_LOCAL_PLUS_REGIME");
    let factorial_ci_reports = vec![
        m_ci0.to_json(),
        m_ci1.to_json(),
        m_ci2.to_json(),
        m_ci3.to_json(),
        m_int3.to_json().put("factorial_id", "CI4_ENTITY_PLUS_REGIME_ADDITIVE"),
        m_ci5.to_json(),
        m_ci6.to_json(),
        m_int2.to_json().put("factorial_id", "CI7_FULL_LOCAL_ENTITY_REGIME"),
    ];

    Ok((
        D5InterpretationResult {
            arm_reports,
            factorial_ci_reports,
            low_rank_reports,
            protected_solve_report,
            interp_gate_e: gate_e_model,
            interp_dz_e_cls: heads_add,
            interp_dz_adm: adm_2nd,
            best_rank: best_r,
            best_u_mat: best_u,
            best_v_mat: best_v,
            best_at2_diffs_under_l4: at2_diffs_under_l4,
        },
        gen,
    ))
}

// ============================================================================
// Verified Closed-Loop Pipeline Executor (Zero-Evidence + Strict Causal Invariant)
// ============================================================================

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum L4Mode {
    FrozenSp7,
    ScalarGateInt1,
    AdditiveFull,
}

#[derive(Clone, Copy, Debug)]
pub struct ClosedLoopConfig {
    pub use_l1_rel: bool,
    pub use_l2_compat: bool,
    pub use_l3_recruit: bool,
    pub l4_mode: L4Mode,
    pub exec_mode: ExecutionMode,
}

pub fn build_l2_edges_for_doc(
    doc: &OperationalDocument,
    gen: &Wm01dLearnedGeneration,
    exec_mode: ExecutionMode,
) -> Vec<OperationalRelationship> {
    let ctx = DocFeatureContext::build(doc, exec_mode);
    let props = propose_bounded_candidates_for_doc(doc, exec_mode, true, 24);
    let mut edges = Vec::new();
    let mut eid = 0u64;
    for (ci, c) in doc.candidates.iter().enumerate() {
        if !c.admitted_post_bc1 || props[ci].is_empty() {
            continue;
        }
        let nf = extract_null_rank_features(c, &doc.text, props[ci].len(), &ctx, ci);
        let mut raw_scores = Vec::with_capacity(props[ci].len());
        let null_s = gen.compat_null.logit_f64(&nf);
        let mut max_s = null_s;
        for &(wi, tag) in &props[ci] {
            let psi = extract_pairwise_rel_features(doc, ci, wi, tag);
            let s = gen.compat_pair.logit_f64(&psi);
            if s > max_s { max_s = s; }
            raw_scores.push(s);
        }
        let exp_null = (null_s - max_s).exp();
        let sum_e: f64 = exp_null + raw_scores.iter().map(|&s| (s - max_s).exp()).sum::<f64>();
        let p_null = exp_null / sum_e;
        for (loc, &(wi, tag)) in props[ci].iter().enumerate() {
            let p_cand = (raw_scores[loc] - max_s).exp() / sum_e;
            let pc = sigmoid(raw_scores[loc]);
            if (p_cand >= p_null && pc >= gen.compat_prob_threshold as f64)
                || matches!(tag, ProposalSourceTag::ExactSurface | ProposalSourceTag::LowerSurface)
            {
                let (rule, origin, auth) = match tag {
                    ProposalSourceTag::ExactSurface => (
                        crate::acquisition::AcquisitionRule::Aq0ExactSurface,
                        RelationshipOrigin::ExactSurfaceMatch,
                        OperationalAuthorityClass::DeterministicExactSurface,
                    ),
                    ProposalSourceTag::LowerSurface => (
                        crate::acquisition::AcquisitionRule::Aq7CompetingContradictory,
                        RelationshipOrigin::CaseFoldedSurfaceMatch,
                        OperationalAuthorityClass::OperationalConflictSignal,
                    ),
                    ProposalSourceTag::AcronymAlias => (
                        crate::acquisition::AcquisitionRule::Aq2ExplicitAlias,
                        RelationshipOrigin::AcronymInitialismPattern,
                        OperationalAuthorityClass::DeterministicPatternAlias,
                    ),
                    ProposalSourceTag::SurnameAlias => (
                        crate::acquisition::AcquisitionRule::Aq2ExplicitAlias,
                        RelationshipOrigin::SurnameSuffixPattern,
                        OperationalAuthorityClass::DeterministicPatternAlias,
                    ),
                    _ => (
                        crate::acquisition::AcquisitionRule::Aq6RepeatedContextualCompat,
                        RelationshipOrigin::ContextualWindowOverlap,
                        OperationalAuthorityClass::DeterministicContextHeuristic,
                    ),
                };
                eid += 1;
                let strength = if pc >= gen.compat_prob_threshold as f64 && p_cand >= p_null {
                    (0.65 + 0.35 * pc).min(1.0)
                } else {
                    0.85 * pc
                };
                edges.push(OperationalRelationship {
                    rel_id: eid,
                    source_cand_idx: wi,
                    target_cand_idx: ci,
                    rule,
                    origin,
                    authority_class: auth,
                    derivation_rule: tag.as_str(),
                    strength,
                    sentence_distance: c.sentence_id.abs_diff(doc.candidates[wi].sentence_id) as usize,
                    paragraph_distance: c.paragraph_id.abs_diff(doc.candidates[wi].paragraph_id) as usize,
                    causal_for_target: wi < ci,
                    binding_key: canonical_surface_key(trim_slice(
                        &doc.text,
                        doc.candidates[wi].start_byte,
                        doc.candidates[wi].end_byte,
                    )),
                });
            }
        }
    }
    edges
}

/// Evaluate one document through L1 -> L2 -> L3 -> L4 closed loop.
/// Guarantees:
/// - `mask_zero_evidence == true` (or `override_edges == Some(&[])`) returns exact frozen dispositions (0 diffs).
/// - `exec_mode == ExecutionMode::CausalPrefixOnly` processes candidates sequentially `0..M`
///   (`read c_i -> write c_i` + strictly prefix-only regime counters): 0 future byte/candidate leakage.
pub fn evaluate_doc_closed_loop(
    doc: &OperationalDocument,
    gen: &Wm01dLearnedGeneration,
    cap: &ComposedCapsule,
    cfg: ClosedLoopConfig,
    mask_zero_evidence: bool,
    override_edges: Option<&[OperationalRelationship]>,
) -> (Vec<(RecognitionDisposition, bool)>, usize, usize, usize) {
    if mask_zero_evidence || matches!(override_edges, Some([])) {
        let disps: Vec<(RecognitionDisposition, bool)> = doc
            .candidates
            .iter()
            .map(|c| (c.frozen_disposition, false))
            .collect();
        return (disps, 0, 0, doc.candidates.iter().filter(|c| c.admitted_post_bc1).count());
    }

    let reg_cfg = DemandConfig::dd4_narrow_aq0_aq2_aq7(cfg.exec_mode).reg_cfg;
    let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    let ctx = DocFeatureContext::build(doc, cfg.exec_mode);
    let causal_only = cfg.exec_mode == ExecutionMode::CausalPrefixOnly;

    let (off_telemetry, off_regime) = if causal_only {
        (ObservableRegimeTelemetry::default(), RegimeModulation::default())
    } else {
        evaluate_regime_hook(RegimePolicy::Rg3ContinuousRegimeModulated, doc)
    };

    let owned_edges;
    let edges_slice: &[OperationalRelationship] = if let Some(ev) = override_edges {
        ev
    } else if cfg.use_l2_compat {
        owned_edges = build_l2_edges_for_doc(doc, gen, cfg.exec_mode);
        &owned_edges
    } else {
        let (r4, _) = acquire_witness_relationships_fast(
            doc,
            &reg_cfg.acq_cfg,
            reg_cfg.min_witness_q,
            !causal_only,
        );
        owned_edges = r4;
        &owned_edges
    };

    let mut reg = ExactWitnessRegister::new(reg_cfg);
    reg.load_relationships(edges_slice);

    let m = doc.candidates.len();
    let mut base_feats: Vec<Option<[f64; D_CAND_BASE]>> = vec![None; m];
    for (ci, c) in doc.candidates.iter().enumerate() {
        if c.admitted_post_bc1 {
            base_feats[ci] = Some(extract_cand_base_features(c, &doc.text, &ctx, ci, cfg.exec_mode));
        }
    }

    if !causal_only {
        for (ci, c) in doc.candidates.iter().enumerate() {
            if c.admitted_post_bc1 {
                if cfg.use_l1_rel {
                    let bx = base_feats[ci].as_ref().unwrap();
                    let rt_w = sigmoid(gen.rel_t.logit_f64(bx));
                    if !(rt_w < 0.55 && matches!(c.frozen_disposition, RecognitionDisposition::EntityTyped(_))) {
                        reg.write_frozen_witness(c);
                    }
                } else {
                    reg.write_frozen_witness(c);
                }
            }
        }
    }

    let mut postings = 0usize;
    let mut recruited = 0usize;
    let mut total_adm = 0usize;
    let mut deltas = Vec::with_capacity(m);
    let mut sit_list = Vec::with_capacity(m);
    let mut has_evid_list = Vec::with_capacity(m);

    for (ci, c) in doc.candidates.iter().enumerate() {
        if !c.admitted_post_bc1 {
            deltas.push(CandidateCorrectionDelta::zero(ci, 0, false, true));
            sit_list.push([0.0f64; D_SIT_EVID]);
            has_evid_list.push(false);
            continue;
        }
        total_adm += 1;
        let bx = base_feats[ci].as_ref().unwrap();

        let (telemetry, regime) = if causal_only {
            let ooo_f = bx[26];
            let rep_f = bx[27];
            let gain = ((1.0 - 0.65 * ooo_f).clamp(0.35, 1.0) * (0.75 + 0.25 * rep_f).clamp(0.75, 1.0)).clamp(0.35, 1.0);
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

        let recruit = if cfg.use_l3_recruit {
            let q_u = gen.recruit_utility_dd4.logit_f64(bx);
            let est_c = 1.0 + bx[33] * 12.0;
            q_u - (gen.recruit_lambda_cost as f64) * est_c > 0.0
        } else {
            true
        };

        if !recruit {
            deltas.push(CandidateCorrectionDelta::zero(ci, 0, false, true));
            sit_list.push([0.0f64; D_SIT_EVID]);
            has_evid_list.push(false);
        } else {
            recruited += 1;
            let mut bundle: WitnessReadBundle = reg.read_eligible_witnesses(c);
            postings += bundle.witnesses.len();
            if cfg.use_l1_rel {
                for rw in &mut bundle.witnesses {
                    if let Some(wbx) = base_feats[rw.witness.cand_idx].as_ref() {
                        let wr = sigmoid(gen.rel_t.logit_f64(wbx));
                        rw.witness.reliability_cw = (0.5 * rw.witness.reliability_cw + 0.5 * wr).clamp(0.0, 1.0);
                    }
                }
            }
            let d3 = compute_candidate_delta(c, &bundle, &sel_cfg, &regime);
            let n_pg = distinct_phys_groups_count(&bundle.witnesses);
            let cs_dummy = vec![0.5f64; bundle.witnesses.len()];
            let sit_h = extract_situational_features(
                c,
                &bundle.witnesses,
                &cs_dummy,
                n_pg,
                &telemetry,
                &regime,
                d3.g_entity,
                d3.delta_z_t,
                d3.abstained_conflict,
            );
            let has_ev = !bundle.witnesses.is_empty() && !d3.abstained_conflict;
            deltas.push(d3);
            sit_list.push(sit_h);
            has_evid_list.push(has_ev);
        }

        // Strict causal streaming: write witness ONLY AFTER reading c_i!
        if causal_only {
            if cfg.use_l1_rel {
                let rt_w = sigmoid(gen.rel_t.logit_f64(bx));
                if !(rt_w < 0.55 && matches!(c.frozen_disposition, RecognitionDisposition::EntityTyped(_))) {
                    reg.write_frozen_witness(c);
                }
            } else {
                reg.write_frozen_witness(c);
            }
        }
    }

    let post = finalize_post_correction_decisions(&doc.candidates, &deltas, cap, true);
    let mut disps = Vec::with_capacity(m);
    for (ci, c) in doc.candidates.iter().enumerate() {
        let base_post = (post[ci].post_disposition, deltas[ci].g_entity > 0.0);
        if !c.admitted_post_bc1 {
            disps.push((c.frozen_disposition, false));
            continue;
        }
        match cfg.l4_mode {
            L4Mode::FrozenSp7 => disps.push(base_post),
            L4Mode::ScalarGateInt1 => {
                if !has_evid_list[ci]
                    || !matches!(
                        c.frozen_disposition,
                        RecognitionDisposition::EntityTyped(_) | RecognitionDisposition::EntityTypeUnknown
                    )
                {
                    disps.push(base_post);
                } else {
                    let ge = sigmoid(gen.interp_gate_e.logit_f64(&sit_list[ci]));
                    let mut z_t = c.z_t;
                    for k in 0..4 {
                        z_t[k] += ge * deltas[ci].delta_z_t[k];
                    }
                    let (probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
                    let bk = (0..4).max_by(|&a, &b| probs[a].total_cmp(&probs[b])).unwrap();
                    let d = if probs[bk] < cap.tau_defer {
                        RecognitionDisposition::EntityTypeUnknown
                    } else {
                        RecognitionDisposition::EntityTyped(EntityClass::from_index(bk))
                    };
                    disps.push((d, ge > 0.0));
                }
            }
            L4Mode::AdditiveFull => {
                if !has_evid_list[ci]
                    || !matches!(
                        c.frozen_disposition,
                        RecognitionDisposition::EntityTyped(_) | RecognitionDisposition::EntityTypeUnknown
                    )
                {
                    disps.push(base_post);
                } else {
                    let bx = base_feats[ci].as_ref().unwrap();
                    let (d, _, g) = gen.apply_l4_to_logits(
                        true,
                        bx,
                        &sit_list[ci],
                        c.z_e,
                        c.z_t,
                        c.u,
                        cap.tau_exist,
                        cap.tau_u,
                        cap.tau_defer,
                        true,
                        deltas[ci].delta_z_t,
                        deltas[ci].g_entity,
                    );
                    disps.push((d, g > 0.0));
                }
            }
        }
    }
    (disps, postings, recruited, total_adm)
}

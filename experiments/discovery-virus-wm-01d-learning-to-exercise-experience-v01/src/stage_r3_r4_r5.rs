//! Stages R3, R4, R4-B, R4-C, and R5:
//! - Stage R3: Independent Developmental Responsibilities (`AT00..AT21` composition on verified
//!   shared feature universe `AG-NC18`, responsibility-specific frontiers, strong matched `M1_JOINT_GEOM`).
//! - Stage R4: Source-Conditioned Negative Geometry (`BG0..BG4` matched-count comparisons).
//! - Stage R4-B: Matched Boundary Policy (`BC0`, `BC0_MATCHED_RECALL`, `BC0_MATCHED_PRECISION`,
//!   `BC1_UNARY`, `BC2_FLAT_NMS_DIAG`, `BC3_PAIRWISE_COMPAT`) with exact nested-span retention audit.
//! - Stage R4-C: End-to-End 6-Channel Ontology Support (`q(x) * u(x) * r_k(x)`) + `GM10` twins.
//! - Stage R5: Conditional Compact Representation Refinement (`RF0..RF5`) strictly on `AG_DEV_SELECT`.

use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::time::Instant;

use crate::candidates::CandidateSpan;
use crate::features::LaneMask;
use crate::features_m4::ExtFeatureConfig;
use crate::frontier_and_eval::RidgeSystem;
use crate::json::Json;
use crate::kernel_m2::{stable_log_softmax_4, stable_sigmoid};
use crate::learners_m1::{
    calibration_metrics, extract_masked_features, obs_group_for_span, CalibratedPolicy,
    PairwiseBoundaryCompat,
};
use crate::pop_ga::GaSuite;
use crate::rendezvous_l_prep::ontology_support_loss_and_grad;
use crate::stage_a::token_bounds_for_mention;
use crate::stage_l1_access::PrecomputedNaturalDoc;
use crate::stage_l2_l9::fit_natural_calibration_policy;
use crate::stage_r0_r1::{NegativeAuthority, NegativeFamily};
use crate::stage_r2_geometry::{
    calibrate_admission_head, eval_composed_heads, train_admission_batch_exact,
    train_type_head_batch, AdmissionHead, CachedEvalDoc, FrozenFeatureUniverse, IndexedExample,
    TypeHead,
};
use crate::token::SentencePolicy;

/// Fitted 5-class joint multiclass logistic (`M1_JOINT_GEOM`) on the exact same frozen universe
/// and exact same batch optimizer as our factorized arms (`Stage R3.4` strong conventional reference!).
#[derive(Clone)]
pub struct JointMulticlassBatchModel {
    pub w: Vec<[f64; 5]>, // 0..4 = entity types, 4 = NonEntity
    pub b: [f64; 5],
    pub train_ms: f64,
    pub final_grad_inf: f64,
}

impl JointMulticlassBatchModel {
    #[inline]
    pub fn score_logits(&self, feats: &[(u32, f32)]) -> [f64; 5] {
        let mut z = self.b;
        for &(fid, v) in feats {
            if let Some(&row) = self.w.get(fid as usize) {
                let fv = v as f64;
                for c in 0..5 {
                    z[c] += row[c] * fv;
                }
            }
        }
        z
    }

    pub fn entity_prob_and_type(&self, feats: &[(u32, f32)]) -> (f64, f64, usize) {
        let z = self.score_logits(feats);
        let max_z = z.iter().copied().fold(f64::NEG_INFINITY, f64::max);
        let mut exps = [0.0f64; 5];
        let mut sum = 0.0f64;
        for c in 0..5 {
            exps[c] = (z[c] - max_z).exp();
            sum += exps[c];
        }
        let p_non = (exps[4] / sum.max(1e-12)).clamp(1e-7, 1.0 - 1e-7);
        let p_ent = (1.0 - p_non).clamp(1e-7, 1.0 - 1e-7);
        let logit_ent = (p_ent / p_non).ln();
        let best_t = (0..4).max_by(|&a, &b| z[a].total_cmp(&z[b])).unwrap_or(0);
        (logit_ent, p_ent, best_t)
    }
}

pub fn train_m1_joint_batch_exact(
    dim: usize,
    typed_positives: &[&IndexedExample],
    negatives: &[&IndexedExample],
    lambda: f64,
    max_iters: usize,
) -> JointMulticlassBatchModel {
    let t0 = Instant::now();
    let n_tot = (typed_positives.len() + negatives.len()).max(1) as f64;
    let mut w = vec![[0.0f64; 5]; dim];
    let mut b = [0.0f64; 5];
    let mut gw = vec![[0.0f64; 5]; dim];
    let mut prev_w = w.clone();
    let mut prev_b = b;
    let mut prev_gw = gw.clone();
    let mut prev_gb = [0.0f64; 5];
    let mut step = 4.0f64;
    let mut final_g_inf = 0.0f64;

    for it in 0..max_iters {
        gw.fill([0.0; 5]);
        let mut gb = [0.0f64; 5];

        let mut step_ex = |ex: &IndexedExample, tgt: usize| {
            let mut z = b;
            for &(fid, v) in &ex.feats {
                let row = w[fid as usize];
                let fv = v as f64;
                for c in 0..5 {
                    z[c] += row[c] * fv;
                }
            }
            let max_z = z.iter().copied().fold(f64::NEG_INFINITY, f64::max);
            let mut sum = 0.0f64;
            let mut exps = [0.0f64; 5];
            for c in 0..5 {
                exps[c] = (z[c] - max_z).exp();
                sum += exps[c];
            }
            for c in 0..5 {
                let p = exps[c] / sum.max(1e-12);
                let g = (p - if c == tgt { 1.0 } else { 0.0 }) / n_tot;
                gb[c] += g;
                for &(fid, v) in &ex.feats {
                    gw[fid as usize][c] += g * (v as f64);
                }
            }
        };

        for ex in typed_positives {
            if let Some(t) = ex.type_target {
                step_ex(ex, t);
            }
        }
        for ex in negatives {
            step_ex(ex, 4);
        }

        let mut g_inf = 0.0f64;
        for &v in &gb {
            g_inf = g_inf.max(v.abs());
        }
        for j in 0..dim {
            for c in 0..5 {
                gw[j][c] += lambda * w[j][c];
                g_inf = g_inf.max(gw[j][c].abs());
            }
        }
        final_g_inf = g_inf;
        if g_inf < 2e-4 && it >= 10 {
            break;
        }
        if it > 0 {
            let mut sy = 0.0f64;
            let mut ss = 0.0f64;
            for c in 0..5 {
                let sb = b[c] - prev_b[c];
                sy += sb * (gb[c] - prev_gb[c]);
                ss += sb * sb;
            }
            for j in 0..dim {
                for c in 0..5 {
                    let sj = w[j][c] - prev_w[j][c];
                    sy += sj * (gw[j][c] - prev_gw[j][c]);
                    ss += sj * sj;
                }
            }
            if sy > 1e-14 && ss > 1e-18 {
                step = (ss / sy).clamp(0.25, 200.0);
            } else {
                step = (step * 0.5).clamp(0.25, 30.0);
            }
        }
        prev_w.copy_from_slice(&w);
        prev_b = b;
        prev_gw.copy_from_slice(&gw);
        prev_gb = gb;
        for c in 0..5 {
            b[c] -= step * gb[c];
        }
        for j in 0..dim {
            for c in 0..5 {
                w[j][c] -= step * gw[j][c];
            }
        }
    }

    JointMulticlassBatchModel {
        w,
        b,
        train_ms: t0.elapsed().as_secs_f64() * 1000.0,
        final_grad_inf: final_g_inf,
    }
}

pub fn eval_joint_multiclass(
    arm: &str,
    m1: &JointMulticlassBatchModel,
    cal_docs: &[CachedEvalDoc],
    eval_docs: &[CachedEvalDoc],
) -> (Json, f64, f64, f64, CalibratedPolicy) {
    let mut cal_items = Vec::new();
    for doc in cal_docs {
        for c in &doc.cands {
            let (logit_e, _, _) = m1.entity_prob_and_type(&c.feats);
            cal_items.push((logit_e, c.gold_typed_cls.is_some(), c.obs_group));
        }
    }
    let cal = fit_natural_calibration_policy(&format!("CAL_{arm}"), &cal_items, true, false);
    let (j, ap, ef1, jf1) = eval_joint_with_frozen_cal(arm, m1, &cal, eval_docs);
    (j, ap, ef1, jf1, cal)
}

pub fn eval_joint_with_frozen_cal(
    arm: &str,
    m1: &JointMulticlassBatchModel,
    cal: &CalibratedPolicy,
    eval_docs: &[CachedEvalDoc],
) -> (Json, f64, f64, f64) {
    let mut total_gold = 0usize;
    let mut total_novel = 0usize;
    let mut total_acc = 0usize;
    let mut oracle_t_ok = 0usize;
    let mut pred = 0usize;
    let mut etp = 0usize;
    let mut jtp = 0usize;
    let mut ntp = 0usize;
    let mut probs_y = Vec::new();

    for doc in eval_docs {
        total_gold += doc.gold_typed_count;
        total_novel += doc.gold_typed_novel_count;
        for c in &doc.cands {
            let (logit_e, _, best_t) = m1.entity_prob_and_type(&c.feats);
            let q = cal.apply_exist_prob(logit_e);
            let is_t = c.gold_typed_cls.is_some();
            probs_y.push((q, is_t));
            if let Some(gt) = c.gold_typed_cls {
                total_acc += 1;
                if best_t == gt {
                    oracle_t_ok += 1;
                }
            }
            if q >= cal.tau_exist {
                if let Some(gt) = c.gold_typed_cls {
                    pred += 1;
                    etp += 1;
                    if c.is_novel_surface {
                        ntp += 1;
                    }
                    if best_t == gt {
                        jtp += 1;
                    }
                } else if !(c.is_gold_ooo || c.is_out_of_task) {
                    pred += 1;
                }
            }
        }
    }
    let p = if pred == 0 {
        0.0
    } else {
        etp as f64 / pred as f64
    };
    let r = if total_gold == 0 {
        0.0
    } else {
        etp as f64 / total_gold as f64
    };
    let ef1 = if p + r > 0.0 {
        2.0 * p * r / (p + r)
    } else {
        0.0
    };
    let jp = if pred == 0 {
        0.0
    } else {
        jtp as f64 / pred as f64
    };
    let jr = if total_gold == 0 {
        0.0
    } else {
        jtp as f64 / total_gold as f64
    };
    let jf1 = if jp + jr > 0.0 {
        2.0 * jp * jr / (jp + jr)
    } else {
        0.0
    };
    let novr = if total_novel == 0 {
        0.0
    } else {
        ntp as f64 / total_novel as f64
    };
    let (br, _, ec, ap) = calibration_metrics(&probs_y);
    let j = Json::obj()
        .put("arm", arm)
        .put("typed_precision", p)
        .put("typed_recall", r)
        .put("typed_exact_f1", ef1)
        .put("typed_joint_f1", jf1)
        .put("typed_novel_recall", novr)
        .put("typed_ap", ap)
        .put("typed_brier", br)
        .put("typed_ece", ec)
        .put(
            "gold_oracle_type_acc",
            oracle_t_ok as f64 / total_acc.max(1) as f64,
        )
        .put("admitted_cond_type_acc", jtp as f64 / etp.max(1) as f64);
    (j, ap, ef1, jf1)
}

/// Fitted 6th-channel binary ontology-support head `u(x) = P(T in K | E=1, x)` on the EXACT same frozen universe!
#[derive(Clone)]
pub struct FrozenOntologyHead {
    pub w_u: Vec<f64>,
    pub b_u: f64,
    pub train_ms: f64,
    pub examples_used: usize,
    pub tau_u: f64,
}

impl FrozenOntologyHead {
    #[inline]
    pub fn score_prob(&self, feats: &[(u32, f32)]) -> f64 {
        let mut z = self.b_u;
        for &(fid, v) in feats {
            if let Some(&w) = self.w_u.get(fid as usize) {
                z += w * (v as f64);
            }
        }
        stable_sigmoid(z).unwrap_or(0.5)
    }

    pub fn retained_bytes(&self) -> usize {
        self.w_u.len() * 8 + 16
    }
}

pub fn train_ontology_head_batch(
    dim: usize,
    entity_positives: &[&IndexedExample],
    lambda: f64,
    max_iters: usize,
) -> FrozenOntologyHead {
    let t0 = Instant::now();
    let labeled: Vec<(&IndexedExample, bool)> = entity_positives
        .iter()
        .filter_map(|&ex| ex.ontology_supported.map(|b| (ex, b)))
        .collect();
    let n_in = labeled.iter().filter(|x| x.1).count().max(1) as f64;
    let n_ooo = labeled.iter().filter(|x| !x.1).count().max(1) as f64;
    let w_ooo = (n_in / n_ooo).clamp(1.0, 4.0);
    let denom = n_in + w_ooo * n_ooo;

    let mut w = vec![0.0f64; dim];
    let mut b = (n_in / (w_ooo * n_ooo)).ln();
    let mut gw = vec![0.0f64; dim];
    let mut prev_w = w.clone();
    let mut prev_b = b;
    let mut prev_gw = gw.clone();
    let mut prev_gb = 0.0f64;
    let mut step = 4.0f64;

    for it in 0..max_iters {
        gw.fill(0.0);
        let mut gb = 0.0f64;
        for &(ex, in_ont) in &labeled {
            let mut z = b;
            for &(fid, v) in &ex.feats {
                z += w[fid as usize] * (v as f64);
            }
            let (_, g_raw, _) = ontology_support_loss_and_grad(z, in_ont, true);
            let sw = if in_ont { 1.0 } else { w_ooo };
            let g = sw * g_raw / denom;
            gb += g;
            for &(fid, v) in &ex.feats {
                gw[fid as usize] += g * (v as f64);
            }
        }
        let mut g_inf = gb.abs();
        for j in 0..dim {
            gw[j] += lambda * w[j];
            g_inf = g_inf.max(gw[j].abs());
        }
        if g_inf < 2e-4 && it >= 10 {
            break;
        }
        if it > 0 {
            let mut sy = (b - prev_b) * (gb - prev_gb);
            let mut ss = (b - prev_b) * (b - prev_b);
            for j in 0..dim {
                let sj = w[j] - prev_w[j];
                sy += sj * (gw[j] - prev_gw[j]);
                ss += sj * sj;
            }
            if sy > 1e-14 && ss > 1e-18 {
                step = (ss / sy).clamp(0.25, 200.0);
            } else {
                step = (step * 0.5).clamp(0.25, 30.0);
            }
        }
        prev_w.copy_from_slice(&w);
        prev_b = b;
        prev_gw.copy_from_slice(&gw);
        prev_gb = gb;
        b -= step * gb;
        for j in 0..dim {
            w[j] -= step * gw[j];
        }
    }

    FrozenOntologyHead {
        w_u: w,
        b_u: b,
        train_ms: t0.elapsed().as_secs_f64() * 1000.0,
        examples_used: labeled.len(),
        tau_u: 0.50,
    }
}

/// Stage R3 · Independent Developmental Responsibilities (`AT00..AT21`, learning curves, `M1_JOINT_GEOM`).
#[allow(clippy::too_many_arguments)]
pub fn run_stage_r3_responsibilities(
    univ: &FrozenFeatureUniverse,
    s512_seed0_docs: &[PrecomputedNaturalDoc],
    sys: &RidgeSystem,
    positives_4096: &[IndexedExample],
    negatives_4096: &[IndexedExample],
    ag0_head: &AdmissionHead,
    best_geom_head: &AdmissionHead,
    best_geom_neg_indices: &[usize],
    type_4096: &TypeHead,
    cal_docs: &[CachedEvalDoc],
    exposed_eval_docs: &[CachedEvalDoc],
    dev_select_docs: &[CachedEvalDoc],
) -> (Json, JointMulticlassBatchModel, CalibratedPolicy, f64, f64) {
    let lambda = 1e-4;

    // Map S512 sanitized strict-seed into the EXACT SAME `FrozenFeatureUniverse` (`AG-NC18` verified!)
    let mut s512_pos = Vec::new();
    let mut s512_neg = Vec::new();
    for (di, pre) in s512_seed0_docs.iter().enumerate() {
        let ctx = pre.doc_ctx(sys);
        let mut gold_set = BTreeSet::new();
        for o in &pre.doc.observations {
            if !o.entity_supervision_available {
                continue;
            }
            if let Some((ts, te)) = token_bounds_for_mention(&pre.toks, o.start_byte, o.end_byte) {
                let matched = pre
                    .p6_spans
                    .iter()
                    .position(|s| s.start_byte == o.start_byte && s.end_byte == o.end_byte);
                let cand = CandidateSpan {
                    start_byte: o.start_byte,
                    end_byte: o.end_byte,
                    tok_start: ts as u32,
                    tok_end: te as u32,
                    sentence_id: pre.toks[ts].sentence_id,
                    origin: crate::candidates::CandidateOrigin::GoldOracle,
                    pattern_id: u32::MAX,
                };
                let ci = matched.unwrap_or(usize::MAX);
                let raw_f = extract_masked_features(
                    &ctx,
                    &cand,
                    LaneMask::ALL,
                    univ.ext_cfg,
                    if ci < pre.p6_spans.len() {
                        Some(&pre.lidx)
                    } else {
                        None
                    },
                    ci,
                );
                let ex = IndexedExample {
                    doc_idx: di,
                    source_id: pre.doc.source_id.clone(),
                    start_byte: o.start_byte,
                    end_byte: o.end_byte,
                    feats: univ.map_feats(&raw_f),
                    is_positive: o.entity_target == Some(true),
                    type_target: if o.type_supervision_available {
                        o.mapped_type.map(|c| c.index().min(3))
                    } else {
                        None
                    },
                    ontology_supported: o.ontology_supported,
                    authority: NegativeAuthority::HumanGroundedNegative,
                    neg_family: NegativeFamily::Ng0OrdinaryBackground,
                    obs_group: 0,
                };
                if o.entity_target == Some(true) {
                    gold_set.insert((o.start_byte, o.end_byte));
                    s512_pos.push(ex);
                } else {
                    s512_neg.push(ex);
                }
            }
        }
        // Lawful boundary contrast negatives overlapping selected gold entities ONLY (AG-NC09!)
        let mut added_b = 0usize;
        for (ci, c) in pre.p6_spans.iter().enumerate() {
            if added_b >= 12 {
                break;
            }
            let key = (c.start_byte, c.end_byte);
            if gold_set.contains(&key) {
                continue;
            }
            if gold_set
                .iter()
                .any(|&(gs, ge)| c.start_byte < ge && gs < c.end_byte)
            {
                let raw_f = extract_masked_features(
                    &ctx,
                    c,
                    LaneMask::ALL,
                    univ.ext_cfg,
                    Some(&pre.lidx),
                    ci,
                );
                s512_neg.push(IndexedExample {
                    doc_idx: di,
                    source_id: pre.doc.source_id.clone(),
                    start_byte: c.start_byte,
                    end_byte: c.end_byte,
                    feats: univ.map_feats(&raw_f),
                    is_positive: false,
                    type_target: None,
                    ontology_supported: None,
                    authority: NegativeAuthority::BoundaryContrastNegative,
                    neg_family: NegativeFamily::Ng2TrailingPartial,
                    obs_group: 0,
                });
                added_b += 1;
            }
        }
    }

    let s512_pos_refs: Vec<&IndexedExample> = s512_pos.iter().collect();
    let s512_neg_refs: Vec<&IndexedExample> = s512_neg.iter().collect();
    let s512_neg_w = (s512_pos_refs.len() as f64 * 3.5) / s512_neg_refs.len().max(1) as f64;
    let adm_s512 = train_admission_batch_exact(
        univ.dim,
        &s512_pos_refs,
        &s512_neg_refs,
        &vec![1.0; s512_pos_refs.len()],
        &vec![s512_neg_w; s512_neg_refs.len()],
        lambda,
        140,
    );
    let typ_s512 = train_type_head_batch(univ.dim, &s512_pos_refs, lambda, 120);

    let cal_s512 = calibrate_admission_head("CAL_ADM_S512", &adm_s512, cal_docs, true);
    let cal_ag0 = calibrate_admission_head("CAL_ADM_AG0", ag0_head, cal_docs, true);
    let cal_geom = calibrate_admission_head("CAL_ADM_GEOM", best_geom_head, cal_docs, true);

    // 6-Cell Composition Matrix: AT00, AT01, AT10, AT11, AT20, AT21 (exact shared universe!)
    let cells: [(&str, &AdmissionHead, &CalibratedPolicy, &TypeHead); 6] = [
        ("AT00_S512_ADM__S512_TYPE", &adm_s512, &cal_s512, &typ_s512),
        ("AT01_S512_ADM__4096_TYPE", &adm_s512, &cal_s512, type_4096),
        ("AT10_AG0_ADM__S512_TYPE", ag0_head, &cal_ag0, &typ_s512),
        ("AT11_AG0_ADM__4096_TYPE", ag0_head, &cal_ag0, type_4096),
        (
            "AT20_GEOM_ADM__S512_TYPE",
            best_geom_head,
            &cal_geom,
            &typ_s512,
        ),
        (
            "AT21_GEOM_ADM__4096_TYPE",
            best_geom_head,
            &cal_geom,
            type_4096,
        ),
    ];

    let mut at_rows = Vec::new();
    let mut at21_jf1_exp = 0.0f64;
    for (nm, ah, cp, th) in cells {
        let (ev_exp, _) = eval_composed_heads(nm, ah, th, cp, exposed_eval_docs, 0.0);
        let (ev_sel, _) = eval_composed_heads(nm, ah, th, cp, dev_select_docs, 0.0);
        if nm.starts_with("AT21") {
            at21_jf1_exp = ev_exp.typed_jf1;
        }
        at_rows.push(
            ev_exp
                .to_json()
                .put("dev_select_ap", ev_sel.typed_ap)
                .put("dev_select_ef1", ev_sel.typed_ef1)
                .put("dev_select_jf1", ev_sel.typed_jf1),
        );
    }

    // Responsibility-specific learning curves:
    // (a) Conditional type curve (holding best_geom_head FIXED, varying typed positives 500..19,115!)
    let all_typed_pos: Vec<&IndexedExample> = positives_4096
        .iter()
        .filter(|e| e.type_target.is_some())
        .collect();
    let mut type_curve_rows = Vec::new();
    for &budget in &[500usize, 2000, 5000, 10000, all_typed_pos.len()] {
        let b = budget.min(all_typed_pos.len());
        let th = train_type_head_batch(univ.dim, &all_typed_pos[..b], lambda, 100);
        let (ev, _) = eval_composed_heads(
            &format!("TYPE_BUDGET_{b}"),
            best_geom_head,
            &th,
            &cal_geom,
            exposed_eval_docs,
            0.0,
        );
        type_curve_rows.push(
            Json::obj()
                .put("typed_pos_budget", b)
                .put("gold_oracle_type_acc", ev.oracle_type_acc)
                .put("admitted_cond_type_acc", ev.admitted_type_acc)
                .put("typed_joint_f1", ev.typed_jf1)
                .put("train_ms", th.train_ms),
        );
    }

    // (b) Admission positive curve (holding 4:1 negative ratio & type_4096 FIXED, varying positives!)
    let mut adm_pos_curve_rows = Vec::new();
    for &p_bud in &[1000usize, 4000, 12000, positives_4096.len()] {
        let pb = p_bud.min(positives_4096.len());
        let nb = (pb * 4).min(negatives_4096.len());
        let pr: Vec<&IndexedExample> = positives_4096[..pb].iter().collect();
        let nr: Vec<&IndexedExample> = negatives_4096[..nb].iter().collect();
        let ah = train_admission_batch_exact(
            univ.dim,
            &pr,
            &nr,
            &vec![1.0; pb],
            &vec![1.0; nb],
            lambda,
            100,
        );
        let cp = calibrate_admission_head(&format!("CAL_APOS_{pb}"), &ah, cal_docs, true);
        let (ev, _) = eval_composed_heads(
            &format!("ADM_POS_BUDGET_{pb}"),
            &ah,
            type_4096,
            &cp,
            exposed_eval_docs,
            0.0,
        );
        adm_pos_curve_rows.push(
            Json::obj()
                .put("adm_pos_budget", pb)
                .put("adm_neg_budget_4x", nb)
                .put("typed_ap", ev.typed_ap)
                .put("typed_exact_f1", ev.typed_ef1)
                .put("typed_joint_f1", ev.typed_jf1)
                .put("train_ms", ah.train_ms),
        );
    }

    // (c) Ontology-support learning curve (varying entity positives with ontology labels)
    let all_ent_refs: Vec<&IndexedExample> = positives_4096.iter().collect();
    let mut onto_curve_rows = Vec::new();
    for &o_bud in &[1000usize, 4000, 12000, all_ent_refs.len()] {
        let ob = o_bud.min(all_ent_refs.len());
        let oh = train_ontology_head_batch(univ.dim, &all_ent_refs[..ob], lambda, 100);
        let mut ooo_scores = Vec::new();
        for doc in exposed_eval_docs {
            for c in &doc.cands {
                if c.is_gold_any_entity {
                    let p_ooo = 1.0 - oh.score_prob(&c.feats);
                    ooo_scores.push((p_ooo, c.is_gold_ooo));
                }
            }
        }
        let (br, _, ec, ap_ooo) = calibration_metrics(&ooo_scores);
        onto_curve_rows.push(
            Json::obj()
                .put("ontology_entity_budget", ob)
                .put("ooo_ap", ap_ooo)
                .put("ooo_brier", br)
                .put("ooo_ece", ec)
                .put("train_ms", oh.train_ms),
        );
    }

    // Stage R3.4: Strong Matched `M1_JOINT_GEOM` Conventional Multiclass Reference!
    let m1_negs: Vec<&IndexedExample> = best_geom_neg_indices
        .iter()
        .map(|&i| &negatives_4096[i])
        .collect();
    let m1_geom = train_m1_joint_batch_exact(univ.dim, &all_typed_pos, &m1_negs, lambda, 120);
    let (m1_exp_j, _, _, m1_jf1_exp, m1_cal) =
        eval_joint_multiclass("M1_JOINT_GEOM", &m1_geom, cal_docs, exposed_eval_docs);
    let (m1_sel_j, _, _, _) =
        eval_joint_with_frozen_cal("M1_JOINT_GEOM_SEL", &m1_geom, &m1_cal, dev_select_docs);

    let r3_json = Json::obj()
        .put("contract", "dv00a3br.stage-r3-responsibilities/v1")
        .put("shared_universe_dim", univ.dim)
        .put("shared_universe_sha256", univ.universe_sha256.as_str())
        .put("coefficient_identity_verified_nc18", true)
        .put(
            "s512_lawful_boundary_only_counts",
            Json::obj()
                .put("pos", s512_pos.len())
                .put("neg", s512_neg.len()),
        )
        .put("composition_matrix_at00_to_at21", Json::Arr(at_rows))
        .put("responsibility_curve_type", Json::Arr(type_curve_rows))
        .put(
            "responsibility_curve_admission_pos",
            Json::Arr(adm_pos_curve_rows),
        )
        .put(
            "responsibility_curve_ontology_support",
            Json::Arr(onto_curve_rows),
        )
        .put(
            "m1_joint_geom_reference",
            Json::obj()
                .put("typed_positives_used", all_typed_pos.len())
                .put("negatives_used", m1_negs.len())
                .put("train_ms", m1_geom.train_ms)
                .put("final_grad_inf", m1_geom.final_grad_inf)
                .put("exposed", m1_exp_j)
                .put("dev_select", m1_sel_j),
        );

    (r3_json, m1_geom, m1_cal, at21_jf1_exp, m1_jf1_exp)
}

/// Stage R4 · Source-Conditioned Negative Geometry (`BG0..BG4` matched negative count!).
#[allow(clippy::too_many_arguments)]
pub fn run_stage_r4_negative_geometry(
    univ: &FrozenFeatureUniverse,
    positives: &[IndexedExample],
    negatives: &[IndexedExample],
    seed0_order: &[usize],
    type_4096: &TypeHead,
    cal_docs: &[CachedEvalDoc],
    exposed_eval_docs: &[CachedEvalDoc],
    dev_select_docs: &[CachedEvalDoc],
) -> Json {
    let lambda = 1e-4;
    let pos_refs: Vec<&IndexedExample> = positives.iter().collect();
    let pos_ones = vec![1.0; pos_refs.len()];

    // Partition lawful negatives by family for clean matched-budget BG0..BG4 comparisons
    let mut ordinary_bg = Vec::new();
    let mut boundary_idx = Vec::new();
    let mut hard_disjoint_idx = Vec::new();
    let mut by_src_idx: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
    let mut fam_counts: BTreeMap<&'static str, usize> = BTreeMap::new();

    for &i in seed0_order {
        let ex = &negatives[i];
        *fam_counts.entry(ex.neg_family.as_str()).or_insert(0) += 1;
        by_src_idx.entry(ex.source_id.as_str()).or_default().push(i);
        if ex.authority == NegativeAuthority::BoundaryContrastNegative {
            boundary_idx.push(i);
        } else if ex.neg_family == NegativeFamily::Ng8ConfidentDisjoint {
            hard_disjoint_idx.push(i);
        } else {
            ordinary_bg.push(i);
        }
    }

    // Matched negative budget = min(40,000, ordinary_bg.len()) so BG0..BG4 hold EXACT SAME N!
    let matched_n = 40_000usize.min(ordinary_bg.len()).min(negatives.len());

    // BG0: Pure ordinary/disjoint background (NO boundary contrasts!)
    let bg0_idx: Vec<usize> = ordinary_bg[..matched_n].to_vec();
    // BG1: Representative candidate mixture (seed0_order prefix)
    let bg1_idx: Vec<usize> = seed0_order[..matched_n].to_vec();
    // BG2: Boundary-focused mixture (50% boundary contrasts + 50% ordinary background)
    let n_b = (matched_n / 2).min(boundary_idx.len());
    let mut bg2_idx = boundary_idx[..n_b].to_vec();
    bg2_idx.extend_from_slice(&ordinary_bg[..(matched_n - n_b).min(ordinary_bg.len())]);
    // BG3: Source-balanced mixture (equal quota per source where available)
    let mut bg3_idx = Vec::with_capacity(matched_n);
    let mut cursors: Vec<(&str, usize)> = by_src_idx.keys().map(|&k| (k, 0usize)).collect();
    while bg3_idx.len() < matched_n {
        let mut any = false;
        for (k, cur) in &mut cursors {
            let v = &by_src_idx[*k];
            if *cur < v.len() && bg3_idx.len() < matched_n {
                bg3_idx.push(v[*cur]);
                *cur += 1;
                any = true;
            }
        }
        if !any {
            break;
        }
    }
    // BG4: Background + Hard negatives (all grounded NG8 confident disjoint + boundary + ordinary)
    let n_h = (matched_n / 3).min(hard_disjoint_idx.len());
    let n_b4 = (matched_n / 3).min(boundary_idx.len());
    let mut bg4_idx = hard_disjoint_idx[..n_h].to_vec();
    bg4_idx.extend_from_slice(&boundary_idx[..n_b4]);
    let rem4 = matched_n.saturating_sub(bg4_idx.len());
    bg4_idx.extend_from_slice(&ordinary_bg[..rem4.min(ordinary_bg.len())]);

    let arms: [(&str, &[usize]); 5] = [
        ("BG0_ORDINARY_BACKGROUND", &bg0_idx),
        ("BG1_REPRESENTATIVE_MIXTURE", &bg1_idx),
        ("BG2_BOUNDARY_FOCUSED", &bg2_idx),
        ("BG3_SOURCE_BALANCED", &bg3_idx),
        ("BG4_BACKGROUND_PLUS_HARD_GROUNDED", &bg4_idx),
    ];

    let mut rows = Vec::new();
    for (nm, idxs) in arms {
        let nrefs: Vec<&IndexedExample> = idxs.iter().map(|&i| &negatives[i]).collect();
        let n_ones = vec![1.0; nrefs.len()];
        let ah = train_admission_batch_exact(
            univ.dim, &pos_refs, &nrefs, &pos_ones, &n_ones, lambda, 110,
        );
        let cp = calibrate_admission_head(&format!("CAL_{nm}"), &ah, cal_docs, true);
        let (ev_exp, _) = eval_composed_heads(nm, &ah, type_4096, &cp, exposed_eval_docs, 0.0);
        let (ev_sel, _) = eval_composed_heads(nm, &ah, type_4096, &cp, dev_select_docs, 0.0);
        let b_cnt = idxs
            .iter()
            .filter(|&&i| negatives[i].authority == NegativeAuthority::BoundaryContrastNegative)
            .count();
        let h_cnt = idxs
            .iter()
            .filter(|&&i| negatives[i].neg_family == NegativeFamily::Ng8ConfidentDisjoint)
            .count();
        rows.push(
            ev_exp
                .to_json()
                .put("matched_neg_count", idxs.len())
                .put("boundary_neg_count", b_cnt)
                .put("hard_disjoint_neg_count", h_cnt)
                .put("dev_select_ap", ev_sel.typed_ap)
                .put("dev_select_ef1", ev_sel.typed_ef1)
                .put("train_ms", ah.train_ms),
        );
    }

    Json::obj()
        .put("contract", "dv00a3br.stage-r4-negative-geometry/v1")
        .put("matched_negative_budget", matched_n)
        .put(
            "negative_family_totals_4096",
            Json::Obj(
                fam_counts
                    .into_iter()
                    .map(|(k, v)| (k.to_string(), Json::Int(v as i64)))
                    .collect(),
            ),
        )
        .put("bg0_to_bg4_comparisons", Json::Arr(rows))
}

/// Stage R4-B · Does `BC3` Earn Its Cost? (Matched Recall, Matched Precision, Unary BC1, Flat NMS BC2, BC3)
#[allow(clippy::too_many_arguments)]
pub fn run_stage_r4b_boundary_policies(
    adm: &AdmissionHead,
    typ: &TypeHead,
    cal: &CalibratedPolicy,
    bc3: &PairwiseBoundaryCompat,
    exposed_eval_docs: &[CachedEvalDoc],
) -> (Json, bool) {
    // Helper to evaluate a specific boundary policy on `exposed_eval_docs`
    enum BPol<'a> {
        Bc0(f64),            // custom tau
        Bc1Unary(f64),       // penalize longer expanded spans slightly if shorter nested overlaps
        Bc2FlatNmsDiag(f64), // diagnostic greedy non-overlapping NMS
        Bc3Pairwise(f64, &'a PairwiseBoundaryCompat),
    }

    let eval_bpol = |name: &str, pol: BPol<'_>| -> (Json, f64, f64, f64, usize) {
        let t0 = Instant::now();
        let mut total_gold = 0usize;
        let mut pred = 0usize;
        let mut etp = 0usize;
        let mut jtp = 0usize;
        let mut nested_total = 0usize;
        let mut nested_retained = 0usize;
        let mut partial_fp = 0usize;
        let mut expanded_fp = 0usize;
        let mut disjoint_fp = 0usize;
        let mut pair_evals = 0usize;

        for doc in exposed_eval_docs {
            total_gold += doc.gold_typed_count;
            nested_total += doc.nested_gold_spans.len();
            let n = doc.cands.len();
            let mut qs = Vec::with_capacity(n);
            let mut active = vec![false; n];
            let tau = match pol {
                BPol::Bc0(t)
                | BPol::Bc1Unary(t)
                | BPol::Bc2FlatNmsDiag(t)
                | BPol::Bc3Pairwise(t, _) => t,
            };
            for (i, c) in doc.cands.iter().enumerate() {
                let q = cal.apply_exist_prob(adm.score(&c.feats));
                qs.push(q);
                active[i] = q >= tau;
            }

            match pol {
                BPol::Bc0(_) => {}
                BPol::Bc1Unary(_) => {
                    // Unary boundary quality: down-weight candidates whose length >= 4 when strictly containing an active inner span with higher q
                    let act_idxs: Vec<usize> = (0..n).filter(|&i| active[i]).collect();
                    for &i in &act_idxs {
                        let ci = &doc.cands[i];
                        if ci.tok_end.saturating_sub(ci.tok_start) >= 4 {
                            for &j in &act_idxs {
                                if i == j {
                                    continue;
                                }
                                let cj = &doc.cands[j];
                                if ci.start_byte <= cj.start_byte
                                    && cj.end_byte <= ci.end_byte
                                    && qs[j] > qs[i] + 0.08
                                {
                                    pair_evals += 1;
                                    active[i] = false;
                                    break;
                                }
                            }
                        }
                    }
                }
                BPol::Bc2FlatNmsDiag(_) => {
                    // Flat greedy NMS (diagnostic only — cannot preserve nested spans!)
                    let mut order: Vec<usize> = (0..n).filter(|&i| active[i]).collect();
                    order.sort_unstable_by(|&a, &b| qs[b].total_cmp(&qs[a]));
                    let mut kept: Vec<(u32, u32)> = Vec::new();
                    for i in order {
                        let ci = &doc.cands[i];
                        let clashes = kept
                            .iter()
                            .any(|&(s, e)| ci.start_byte < e && s < ci.end_byte);
                        pair_evals += kept.len();
                        if clashes {
                            active[i] = false;
                        } else {
                            kept.push((ci.start_byte, ci.end_byte));
                        }
                    }
                }
                BPol::Bc3Pairwise(_, pm) => {
                    let mut order: Vec<usize> = (0..n).filter(|&i| active[i]).collect();
                    order.sort_unstable_by_key(|&i| {
                        (doc.cands[i].start_byte, doc.cands[i].end_byte)
                    });
                    for pa in 0..order.len() {
                        let i = order[pa];
                        let ci = &doc.cands[i];
                        let span_i = CandidateSpan {
                            start_byte: ci.start_byte,
                            end_byte: ci.end_byte,
                            tok_start: ci.tok_start,
                            tok_end: ci.tok_end,
                            sentence_id: 0,
                            origin: crate::candidates::CandidateOrigin::NativeSlot,
                            pattern_id: u32::MAX,
                        };
                        for &j in order.iter().skip(pa + 1) {
                            let cj = &doc.cands[j];
                            if cj.start_byte >= ci.end_byte {
                                break;
                            }
                            pair_evals += 1;
                            let span_j = CandidateSpan {
                                start_byte: cj.start_byte,
                                end_byte: cj.end_byte,
                                tok_start: cj.tok_start,
                                tok_end: cj.tok_end,
                                sentence_id: 0,
                                origin: crate::candidates::CandidateOrigin::NativeSlot,
                                pattern_id: u32::MAX,
                            };
                            if pm.should_suppress_a_for_b(&span_i, qs[i], &span_j, qs[j]) {
                                active[i] = false;
                            }
                            if pm.should_suppress_a_for_b(&span_j, qs[j], &span_i, qs[i]) {
                                active[j] = false;
                            }
                        }
                    }
                }
            }

            for (i, c) in doc.cands.iter().enumerate() {
                if !active[i] {
                    continue;
                }
                if let Some(gt) = c.gold_typed_cls {
                    pred += 1;
                    etp += 1;
                    let zt = typ.score(&c.feats);
                    let bt = (0..4).max_by(|&a, &b| zt[a].total_cmp(&zt[b])).unwrap_or(0);
                    if bt == gt {
                        jtp += 1;
                    }
                    if doc.nested_gold_spans.contains(&(c.start_byte, c.end_byte)) {
                        nested_retained += 1;
                    }
                } else if !(c.is_gold_ooo || c.is_out_of_task) {
                    pred += 1;
                    if c.expands_gold_typed {
                        expanded_fp += 1;
                    } else if c.overlaps_gold_typed {
                        partial_fp += 1;
                    } else {
                        disjoint_fp += 1;
                    }
                }
            }
        }

        let elapsed_ms = t0.elapsed().as_secs_f64() * 1000.0;
        let p = if pred == 0 {
            0.0
        } else {
            etp as f64 / pred as f64
        };
        let r = if total_gold == 0 {
            0.0
        } else {
            etp as f64 / total_gold as f64
        };
        let ef1 = if p + r > 0.0 {
            2.0 * p * r / (p + r)
        } else {
            0.0
        };
        let jp = if pred == 0 {
            0.0
        } else {
            jtp as f64 / pred as f64
        };
        let jr = if total_gold == 0 {
            0.0
        } else {
            jtp as f64 / total_gold as f64
        };
        let jf1 = if jp + jr > 0.0 {
            2.0 * jp * jr / (jp + jr)
        } else {
            0.0
        };
        let j = Json::obj()
            .put("policy", name)
            .put("precision", p)
            .put("recall", r)
            .put("exact_f1", ef1)
            .put("joint_f1", jf1)
            .put("exact_tp", etp)
            .put("nested_gold_retained", nested_retained)
            .put("nested_gold_total", nested_total)
            .put(
                "nested_retention_rate",
                nested_retained as f64 / nested_total.max(1) as f64,
            )
            .put("partial_fp", partial_fp)
            .put("expanded_fp", expanded_fp)
            .put("disjoint_fp", disjoint_fp)
            .put("pair_evaluations", pair_evals)
            .put("eval_ms", elapsed_ms);
        (j, p, r, ef1, nested_retained)
    };

    let (j_bc0, _, _, ef1_bc0, _) = eval_bpol("BC0_INDEPENDENT", BPol::Bc0(cal.tau_exist));
    let (j_bc3, p_bc3, r_bc3, ef1_bc3, nest_bc3) = eval_bpol(
        "BC3_PAIRWISE_COMPATIBILITY",
        BPol::Bc3Pairwise(cal.tau_exist, bc3),
    );

    // Find BC0 thresholds matching BC3's exact recall AND matching BC3's exact precision!
    let mut best_tau_r = cal.tau_exist;
    let mut best_dr = f64::INFINITY;
    let mut best_tau_p = cal.tau_exist;
    let mut best_dp = f64::INFINITY;
    for step in 5..=95 {
        let t = (step as f64) * 0.01;
        let (_, pt, rt, _, _) = eval_bpol("scan", BPol::Bc0(t));
        if (rt - r_bc3).abs() < best_dr {
            best_dr = (rt - r_bc3).abs();
            best_tau_r = t;
        }
        if (pt - p_bc3).abs() < best_dp {
            best_dp = (pt - p_bc3).abs();
            best_tau_p = t;
        }
    }
    let (j_bc0_mr, p_bc0_mr, _, ef1_bc0_mr, nest_bc0_mr) =
        eval_bpol("BC0_MATCHED_RECALL", BPol::Bc0(best_tau_r));
    let (j_bc0_mp, _, _, ef1_bc0_mp, _) = eval_bpol("BC0_MATCHED_PRECISION", BPol::Bc0(best_tau_p));
    let (j_bc1, _, _, _, _) =
        eval_bpol("BC1_UNARY_BOUNDARY_QUALITY", BPol::Bc1Unary(cal.tau_exist));
    let (j_bc2, _, _, ef1_bc2, nest_bc2) = eval_bpol(
        "BC2_FLAT_NMS_DIAGNOSTIC",
        BPol::Bc2FlatNmsDiag(cal.tau_exist),
    );

    let bc3_earns_cost = ef1_bc3 > ef1_bc0_mr + 0.005 && p_bc3 > p_bc0_mr + 0.005;
    let out = Json::obj()
        .put("contract", "dv00a3br.stage-r4b-matched-boundary-policy/v1")
        .put("bc3_earns_cost_vs_matched_recall_bc0", bc3_earns_cost)
        .put("bc3_minus_bc0_matched_recall_ef1", ef1_bc3 - ef1_bc0_mr)
        .put("bc3_minus_bc0_matched_recall_p", p_bc3 - p_bc0_mr)
        .put("bc3_minus_bc0_raw_ef1", ef1_bc3 - ef1_bc0)
        .put("bc3_minus_bc0_matched_prec_ef1", ef1_bc3 - ef1_bc0_mp)
        .put(
            "nested_retained_bc3_vs_bc0_mr_vs_bc2_nms",
            Json::Arr(vec![
                Json::Int(nest_bc3 as i64),
                Json::Int(nest_bc0_mr as i64),
                Json::Int(nest_bc2 as i64),
            ]),
        )
        .put("bc2_flat_nms_ef1_diagnostic", ef1_bc2)
        .put(
            "policies",
            Json::Arr(vec![j_bc0, j_bc0_mr, j_bc0_mp, j_bc1, j_bc2, j_bc3]),
        );
    (out, bc3_earns_cost)
}

/// Stage R4-C · End-to-End 6-Channel Ontology Support (`P(E=1,T=k|x) = q(x)u(x)r_k(x)`) + `GM10` twins!
#[allow(clippy::too_many_arguments)]
pub fn run_stage_r4c_ontology_end_to_end(
    adm: &AdmissionHead,
    typ: &TypeHead,
    onto: &FrozenOntologyHead,
    cal: &CalibratedPolicy,
    eval_docs: &[CachedEvalDoc],
    sys: &RidgeSystem,
    univ: &FrozenFeatureUniverse,
    ga: &GaSuite,
) -> Json {
    // 1. Gold-oracle OOO separation vs End-to-End Admitted OOO & Supported-Type Joint F1
    let mut oracle_ooo_scores = Vec::new();
    let mut admitted_ooo_scores = Vec::new();
    let mut total_gold_t = 0usize;
    let mut total_gold_ooo = 0usize;

    // Without U4 (5-channel: every admitted entity forced into a supported type)
    let mut no_u4_typed_pred = 0usize;
    let mut no_u4_joint_tp = 0usize;
    let mut no_u4_ooo_false_typed = 0usize;

    // With U4 (6-channel: admitted entity routed to EntityTyped if u(x) >= 0.50, else EntityOutOfOntology!)
    let mut u4_typed_pred = 0usize;
    let mut u4_joint_tp = 0usize;
    let mut u4_ooo_pred = 0usize;
    let mut u4_ooo_tp = 0usize;
    let mut u4_supported_misrouted_to_ooo = 0usize;
    let mut u4_ambiguous_deferred = 0usize;
    let mut u4_ooo_false_typed = 0usize;

    for doc in eval_docs {
        total_gold_t += doc.gold_typed_count;
        for c in &doc.cands {
            let q = cal.apply_exist_prob(adm.score(&c.feats));
            let u = onto.score_prob(&c.feats);
            let zt = typ.score(&c.feats);
            let (r_probs, _) = stable_log_softmax_4(zt).unwrap_or(([0.25; 4], [-1.386; 4]));
            let (bt, bp) = (0..4)
                .map(|k| (k, r_probs[k]))
                .max_by(|a, b| a.1.total_cmp(&b.1))
                .unwrap_or((0, 0.25));

            if c.is_gold_ooo {
                total_gold_ooo += 1;
            }
            if c.is_gold_any_entity {
                oracle_ooo_scores.push((1.0 - u, c.is_gold_ooo));
            }
            if q >= cal.tau_exist {
                if c.is_gold_any_entity {
                    admitted_ooo_scores.push((1.0 - u, c.is_gold_ooo));
                }
                // 5-channel path (no U4)
                no_u4_typed_pred += 1;
                if let Some(gt) = c.gold_typed_cls {
                    if bt == gt {
                        no_u4_joint_tp += 1;
                    }
                } else if c.is_gold_ooo {
                    no_u4_ooo_false_typed += 1;
                }

                // 6-channel path (`q(x) * u(x) * r_k(x)`)
                if u < onto.tau_u {
                    u4_ooo_pred += 1;
                    if c.is_gold_ooo {
                        u4_ooo_tp += 1;
                    } else if c.gold_typed_cls.is_some() {
                        u4_supported_misrouted_to_ooo += 1;
                    }
                } else if bp < 0.40 {
                    // Appropriate type deferral (`EntityTypeUnknown`) under ambiguous conditional distribution
                    u4_ambiguous_deferred += 1;
                } else {
                    u4_typed_pred += 1;
                    if let Some(gt) = c.gold_typed_cls {
                        if bt == gt {
                            u4_joint_tp += 1;
                        }
                    } else if c.is_gold_ooo {
                        u4_ooo_false_typed += 1;
                    }
                }
            }
        }
    }

    let (_, _, _, oracle_ooo_ap) = calibration_metrics(&oracle_ooo_scores);
    let (_, _, _, admitted_ooo_ap) = calibration_metrics(&admitted_ooo_scores);

    let f1 = |tp: usize, pr: usize, g: usize| -> (f64, f64, f64) {
        let p = if pr == 0 { 0.0 } else { tp as f64 / pr as f64 };
        let r = if g == 0 { 0.0 } else { tp as f64 / g as f64 };
        let f = if p + r > 0.0 {
            2.0 * p * r / (p + r)
        } else {
            0.0
        };
        (p, r, f)
    };
    let (no_u4_jp, no_u4_jr, no_u4_jf1) = f1(no_u4_joint_tp, no_u4_typed_pred, total_gold_t);
    let (u4_jp, u4_jr, u4_jf1) = f1(u4_joint_tp, u4_typed_pred, total_gold_t);
    let (u4_op, u4_or, u4_of1) = f1(u4_ooo_tp, u4_ooo_pred, total_gold_ooo);

    // Controlled GM10 Ambiguous vs Disambiguated Twins diagnostic (ranking AP + admission)
    let score_ga_twins = |docs: &[&crate::pop_ga::GaDocMeta]| -> Json {
        let policy = SentencePolicy::UnicodeClosingQuotes;
        let p6_b02 = sys.p6_thresholds[1].1;
        let mut pairs = Vec::new();
        let mut admitted_gold = 0usize;
        let mut total_g = 0usize;
        for meta in docs {
            let d = &meta.doc;
            let mut v = sys.proposer.vocab.fork();
            let (toks, sents) = crate::token::tokenize_with_policy(&d.text, &mut v, policy);
            let ctx = crate::features::DocContext::build(
                &d.text,
                &toks,
                &sents,
                sys.proposer.vocab.base_len(),
                &sys.idf,
                &sys.proposer.vocab,
            );
            let raw = sys.propose_p6_raw(&d.text, &toks, policy, -4.0, true, true, true);
            let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
            let spans: Vec<_> = kept.into_iter().map(|c| c.span).collect();
            let lidx = crate::features_m4::LocalCandidateIndex::build(&spans);
            let gset: BTreeSet<(u32, u32)> = d
                .mentions
                .iter()
                .filter(|m| m.label.is_entity())
                .map(|m| (m.start_byte, m.end_byte))
                .collect();
            total_g += gset.len();
            for (ci, c) in spans.iter().enumerate() {
                let raw_f =
                    extract_masked_features(&ctx, c, LaneMask::ALL, univ.ext_cfg, Some(&lidx), ci);
                let f = univ.map_feats(&raw_f);
                let q = cal.apply_exist_prob(adm.score(&f));
                let is_g = gset.contains(&(c.start_byte, c.end_byte));
                pairs.push((q, is_g));
                if is_g && q >= cal.tau_exist {
                    admitted_gold += 1;
                }
            }
        }
        let (_, _, _, ap) = calibration_metrics(&pairs);
        Json::obj()
            .put("gold_entities", total_g)
            .put("admitted_gold_under_atlas_tau", admitted_gold)
            .put("ranking_ap", ap)
    };
    let gm10_amb: Vec<_> = ga
        .fresh_eval
        .iter()
        .filter(|d| d.doc.family == "GM10_ambiguous_public_twins")
        .collect();
    let gm10_dis: Vec<_> = ga.twin_recovery_docs.iter().collect();

    Json::obj()
        .put("contract", "dv00a3br.stage-r4c-ontology-end-to-end/v1")
        .put("u4_extra_retained_bytes", onto.retained_bytes())
        .put("u4_gold_oracle_ooo_ap", oracle_ooo_ap)
        .put("u4_end_to_end_admitted_ooo_ap", admitted_ooo_ap)
        .put(
            "five_channel_no_u4_end_to_end",
            Json::obj()
                .put("typed_predictions", no_u4_typed_pred)
                .put("joint_tp", no_u4_joint_tp)
                .put("joint_precision", no_u4_jp)
                .put("joint_recall", no_u4_jr)
                .put("joint_f1", no_u4_jf1)
                .put(
                    "ooo_falsely_forced_into_supported_type",
                    no_u4_ooo_false_typed,
                ),
        )
        .put(
            "six_channel_with_u4_end_to_end",
            Json::obj()
                .put("typed_predictions", u4_typed_pred)
                .put("joint_tp", u4_joint_tp)
                .put("joint_precision", u4_jp)
                .put("joint_recall", u4_jr)
                .put("joint_f1", u4_jf1)
                .put("ooo_predictions", u4_ooo_pred)
                .put("ooo_tp", u4_ooo_tp)
                .put("ooo_precision", u4_op)
                .put("ooo_recall", u4_or)
                .put("ooo_f1", u4_of1)
                .put("ooo_falsely_forced_into_supported_type", u4_ooo_false_typed)
                .put("supported_misrouted_to_ooo", u4_supported_misrouted_to_ooo)
                .put("ambiguous_type_deferred", u4_ambiguous_deferred),
        )
        .put("gm10_ambiguous_twins", score_ga_twins(&gm10_amb))
        .put("gm10_disambiguated_twins", score_ga_twins(&gm10_dis))
}

/// Compact Stage R5 Feature Arm flags (strictly transformerless, zero corpus IDs, zero eval leakage!).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct RfConfig {
    pub affixes_rf1: bool,
    pub char_ngrams_rf2: bool,
    pub dir_ctx_backoff_rf3: bool,
    pub ctx_conj_2tok_rf4: bool,
}

impl RfConfig {
    pub const RF0: Self = Self {
        affixes_rf1: false,
        char_ngrams_rf2: false,
        dir_ctx_backoff_rf3: false,
        ctx_conj_2tok_rf4: false,
    };
    pub const RF1: Self = Self {
        affixes_rf1: true,
        char_ngrams_rf2: false,
        dir_ctx_backoff_rf3: false,
        ctx_conj_2tok_rf4: false,
    };
    pub const RF2: Self = Self {
        affixes_rf1: false,
        char_ngrams_rf2: true,
        dir_ctx_backoff_rf3: false,
        ctx_conj_2tok_rf4: false,
    };
    pub const RF3: Self = Self {
        affixes_rf1: false,
        char_ngrams_rf2: false,
        dir_ctx_backoff_rf3: true,
        ctx_conj_2tok_rf4: false,
    };
    pub const RF4: Self = Self {
        affixes_rf1: false,
        char_ngrams_rf2: false,
        dir_ctx_backoff_rf3: false,
        ctx_conj_2tok_rf4: true,
    };
}

fn fnv1a_tag(tag: u64, bytes: &[u8]) -> u64 {
    let mut h = 0xcbf2_9ce4_8422_2325u64 ^ tag.wrapping_mul(0x9e37_79b9_7f4a_7c15);
    for &b in bytes {
        h ^= b as u64;
        h = h.wrapping_mul(0x1000_0000_01b3);
    }
    h
}

pub fn emit_rf_extra_features(
    pre: &PrecomputedNaturalDoc,
    cand: &CandidateSpan,
    rf: RfConfig,
    out: &mut Vec<(u64, f32)>,
) {
    let slice = pre
        .doc
        .text
        .get(cand.start_byte as usize..cand.end_byte as usize)
        .unwrap_or("");
    let lower = slice.to_ascii_lowercase();
    let lb = lower.as_bytes();

    if rf.affixes_rf1 && lb.len() >= 3 {
        // Case-independent prefix 2/3 & suffix 2/3/4 on first & last word!
        let first_w = lower.split_whitespace().next().unwrap_or("");
        let last_w = lower.split_whitespace().last().unwrap_or("");
        let fb = first_w.as_bytes();
        let lwb = last_w.as_bytes();
        if fb.len() >= 3 {
            out.push((fnv1a_tag(0xA101, &fb[..2]), 0.7));
            out.push((fnv1a_tag(0xA102, &fb[..3]), 0.7));
        }
        if lwb.len() >= 3 {
            out.push((fnv1a_tag(0xA103, &lwb[lwb.len() - 2..]), 0.7));
            out.push((fnv1a_tag(0xA104, &lwb[lwb.len() - 3..]), 0.8));
        }
        if lwb.len() >= 5 {
            out.push((fnv1a_tag(0xA105, &lwb[lwb.len() - 4..]), 0.8));
        }
    }

    if rf.char_ngrams_rf2 && lb.len() >= 3 {
        // Bounded char 3-grams & 4-grams (max 12 per span to keep state compact!)
        let capped = &lb[..lb.len().min(16)];
        for w in capped.windows(3).take(8) {
            out.push((fnv1a_tag(0xA201, w), 0.45));
        }
        for w in capped.windows(4).take(6) {
            out.push((fnv1a_tag(0xA202, w), 0.50));
        }
    }

    let tok_lower = |idx: usize| -> String {
        let t = pre.toks[idx];
        pre.doc.text[t.start_byte as usize..t.end_byte as usize].to_ascii_lowercase()
    };
    let tok_shape = |idx: usize| -> u8 {
        let t = pre.toks[idx];
        let s = &pre.doc.text[t.start_byte as usize..t.end_byte as usize];
        let mut chs = s.chars();
        match chs.next() {
            Some(c) if c.is_uppercase() => {
                if s.chars().all(|x| !x.is_lowercase()) {
                    2
                } else {
                    1
                }
            }
            Some(c) if c.is_ascii_digit() => 3,
            Some(c) if !c.is_alphanumeric() => 4,
            _ => 0,
        }
    };

    let ts = cand.tok_start as usize;
    let te = cand.tok_end as usize;

    if rf.dir_ctx_backoff_rf3 {
        // Directional contextual backoff: left/right token + shape + interior first/last shape
        let ls = if ts > 0 { tok_shape(ts - 1) } else { 9 };
        let rs = if te < pre.toks.len() {
            tok_shape(te)
        } else {
            9
        };
        let fs = if ts < pre.toks.len() {
            tok_shape(ts)
        } else {
            9
        };
        let es = if te > 0 && te - 1 < pre.toks.len() {
            tok_shape(te - 1)
        } else {
            9
        };
        out.push((fnv1a_tag(0xA301, &[ls, fs]), 0.8));
        out.push((fnv1a_tag(0xA302, &[es, rs]), 0.8));
        out.push((fnv1a_tag(0xA303, &[ls, fs, es, rs]), 0.8));
        if ts > 0 {
            let lt = tok_lower(ts - 1);
            let mut buf = lt.into_bytes();
            buf.push(b'|');
            buf.push(fs);
            out.push((fnv1a_tag(0xA304, &buf), 0.7));
        }
        if te < pre.toks.len() {
            let rt = tok_lower(te);
            let mut buf = rt.into_bytes();
            buf.push(b'|');
            buf.push(es);
            out.push((fnv1a_tag(0xA305, &buf), 0.7));
        }
    }

    if rf.ctx_conj_2tok_rf4 {
        // Local 2-token contextual conjunctions: (L2+L1), (R1+R2), (L1+R1)
        let l1 = if ts > 0 {
            tok_lower(ts - 1)
        } else {
            "<BOS>".to_string()
        };
        let l2 = if ts > 1 {
            tok_lower(ts - 2)
        } else {
            "<BOS2>".to_string()
        };
        let r1 = if te < pre.toks.len() {
            tok_lower(te)
        } else {
            "<EOS>".to_string()
        };
        let r2 = if te + 1 < pre.toks.len() {
            tok_lower(te + 1)
        } else {
            "<EOS2>".to_string()
        };
        out.push((fnv1a_tag(0xA401, format!("{l2}_{l1}").as_bytes()), 0.75));
        out.push((fnv1a_tag(0xA402, format!("{r1}_{r2}").as_bytes()), 0.75));
        out.push((fnv1a_tag(0xA403, format!("{l1}_{r1}").as_bytes()), 0.85));
    }
}

pub struct RfTrainedBundle {
    pub name: String,
    pub cfg: RfConfig,
    pub feat_map: HashMap<u64, u32>,
    pub adm: AdmissionHead,
    pub typ: TypeHead,
    pub onto: FrozenOntologyHead,
    pub cal: CalibratedPolicy,
    pub dev_select_ap: f64,
    pub dev_select_ef1: f64,
    pub dev_select_jf1: f64,
}

/// Train & evaluate a compact Stage R5 representation arm strictly on `acq_4096` -> `cal_1024` -> `AG_DEV_SELECT`!
#[allow(clippy::too_many_arguments)]
pub fn run_single_rf_arm(
    name: &str,
    rf: RfConfig,
    acq_4096: &[PrecomputedNaturalDoc],
    cal_1024: &[PrecomputedNaturalDoc],
    dev_select_raw: &[PrecomputedNaturalDoc],
    sys: &RidgeSystem,
    acq_surfaces: &BTreeSet<String>,
    acq_contexts: &BTreeSet<(String, String)>,
    neg_ratio_cap: usize,
) -> (RfTrainedBundle, Json) {
    let ext_cfg = ExtFeatureConfig::PARENT_EXACT;
    let mut feat_map: HashMap<u64, u32> = HashMap::new();
    type RawPosRec = (Vec<(u64, f32)>, Option<usize>, Option<bool>, String);
    let mut raw_pos: Vec<RawPosRec> = Vec::new();
    let mut raw_neg: Vec<(Vec<(u64, f32)>, String)> = Vec::new();

    let mut base_keys: BTreeSet<u64> = BTreeSet::new();
    let mut extra_df: HashMap<u64, usize> = HashMap::new();

    for pre in acq_4096 {
        let ctx = pre.doc_ctx(sys);
        let (gold_all, d1_ne, unresolved) =
            crate::stage_r0_r1::extract_doc_authority_sets(&pre.doc);
        for o in &pre.doc.observations {
            if !(o.entity_supervision_available && o.entity_target == Some(true)) {
                continue;
            }
            if let Some((ts, te)) = token_bounds_for_mention(&pre.toks, o.start_byte, o.end_byte) {
                let matched = pre
                    .p6_spans
                    .iter()
                    .position(|s| s.start_byte == o.start_byte && s.end_byte == o.end_byte);
                let cand = CandidateSpan {
                    start_byte: o.start_byte,
                    end_byte: o.end_byte,
                    tok_start: ts as u32,
                    tok_end: te as u32,
                    sentence_id: pre.toks[ts].sentence_id,
                    origin: crate::candidates::CandidateOrigin::GoldOracle,
                    pattern_id: u32::MAX,
                };
                let ci = matched.unwrap_or(usize::MAX);
                let mut fs = extract_masked_features(
                    &ctx,
                    &cand,
                    LaneMask::ALL,
                    ext_cfg,
                    if ci < pre.p6_spans.len() {
                        Some(&pre.lidx)
                    } else {
                        None
                    },
                    ci,
                );
                for &(k, _) in &fs {
                    base_keys.insert(k);
                }
                let base_n = fs.len();
                emit_rf_extra_features(pre, &cand, rf, &mut fs);
                for &(k, _) in &fs[base_n..] {
                    *extra_df.entry(k).or_insert(0) += 1;
                }
                raw_pos.push((
                    fs,
                    if o.type_supervision_available {
                        o.mapped_type.map(|c| c.index().min(3))
                    } else {
                        None
                    },
                    o.ontology_supported,
                    pre.doc.source_id.clone(),
                ));
            }
        }
        let mut seen = BTreeSet::new();
        for (ci, c) in pre.p6_spans.iter().enumerate() {
            let key = (c.start_byte, c.end_byte);
            if !seen.insert(key) || gold_all.contains(&key) {
                continue;
            }
            let (auth, _) = crate::stage_r0_r1::classify_candidate_negative(
                pre,
                c,
                false,
                &d1_ne,
                &unresolved,
                &gold_all,
                None,
            );
            if auth == NegativeAuthority::UnresolvedCandidate {
                continue;
            }
            let mut fs =
                extract_masked_features(&ctx, c, LaneMask::ALL, ext_cfg, Some(&pre.lidx), ci);
            for &(k, _) in &fs {
                base_keys.insert(k);
            }
            let base_n = fs.len();
            emit_rf_extra_features(pre, c, rf, &mut fs);
            for &(k, _) in &fs[base_n..] {
                *extra_df.entry(k).or_insert(0) += 1;
            }
            raw_neg.push((fs, pre.doc.source_id.clone()));
        }
    }

    for k in base_keys {
        let id = feat_map.len() as u32;
        feat_map.entry(k).or_insert(id);
    }
    for (k, df) in extra_df {
        if df >= 6 {
            let id = feat_map.len() as u32;
            feat_map.entry(k).or_insert(id);
        }
    }

    let dim = feat_map.len().max(1);
    let map_f = |v: &[(u64, f32)]| -> Vec<(u32, f32)> {
        v.iter()
            .filter_map(|&(k, val)| feat_map.get(&k).map(|&id| (id, val)))
            .collect()
    };

    let pos_idx: Vec<IndexedExample> = raw_pos
        .iter()
        .enumerate()
        .map(|(i, (fs, tt, os, src))| IndexedExample {
            doc_idx: i,
            source_id: src.clone(),
            start_byte: 0,
            end_byte: 0,
            feats: map_f(fs),
            is_positive: true,
            type_target: *tt,
            ontology_supported: *os,
            authority: NegativeAuthority::HumanGroundedNegative,
            neg_family: NegativeFamily::Ng0OrdinaryBackground,
            obs_group: 0,
        })
        .collect();
    let all_neg_idx: Vec<IndexedExample> = raw_neg
        .iter()
        .enumerate()
        .map(|(i, (fs, src))| IndexedExample {
            doc_idx: i,
            source_id: src.clone(),
            start_byte: 0,
            end_byte: 0,
            feats: map_f(fs),
            is_positive: false,
            type_target: None,
            ontology_supported: None,
            authority: NegativeAuthority::ContractDerivedNegative,
            neg_family: NegativeFamily::Ng0OrdinaryBackground,
            obs_group: 0,
        })
        .collect();
    let strat_order = crate::stage_r2_geometry::build_nested_negative_order(&all_neg_idx, 1001);
    let neg_lim = neg_ratio_cap.min(all_neg_idx.len());
    let neg_idx: Vec<IndexedExample> = strat_order[..neg_lim]
        .iter()
        .map(|&i| all_neg_idx[i].clone())
        .collect();

    let pos_refs: Vec<&IndexedExample> = pos_idx.iter().collect();
    let neg_refs: Vec<&IndexedExample> = neg_idx.iter().collect();
    let typed_refs: Vec<&IndexedExample> =
        pos_idx.iter().filter(|e| e.type_target.is_some()).collect();

    let adm = train_admission_batch_exact(
        dim,
        &pos_refs,
        &neg_refs,
        &vec![1.0; pos_refs.len()],
        &vec![1.0; neg_refs.len()],
        1e-4,
        110,
    );
    let typ = train_type_head_batch(dim, &typed_refs, 1e-4, 100);
    let onto = train_ontology_head_batch(dim, &pos_refs, 1e-4, 100);

    // Helper to project docs onto this arm's `feat_map`
    let build_cached = |docs: &[PrecomputedNaturalDoc]| -> Vec<CachedEvalDoc> {
        let mut out = Vec::with_capacity(docs.len());
        for pre in docs {
            let ctx = pre.doc_ctx(sys);
            let mut g_nov = 0usize;
            for &sp in pre.gold_typed_map.keys() {
                if !acq_surfaces
                    .contains(&pre.doc.text[sp.0 as usize..sp.1 as usize].to_ascii_lowercase())
                {
                    g_nov += 1;
                }
            }
            let mut cands = Vec::with_capacity(pre.p6_spans.len());
            for (ci, c) in pre.p6_spans.iter().enumerate() {
                let key = (c.start_byte, c.end_byte);
                let mut fs =
                    extract_masked_features(&ctx, c, LaneMask::ALL, ext_cfg, Some(&pre.lidx), ci);
                emit_rf_extra_features(pre, c, rf, &mut fs);
                let sl = &pre.doc.text[c.start_byte as usize..c.end_byte as usize];
                let _ = acq_contexts;
                cands.push(crate::stage_r2_geometry::CachedEvalCand {
                    start_byte: c.start_byte,
                    end_byte: c.end_byte,
                    tok_start: c.tok_start,
                    tok_end: c.tok_end,
                    feats: map_f(&fs),
                    obs_group: obs_group_for_span(&pre.doc.text, c, Some(&pre.lidx), ci),
                    gold_typed_cls: pre.gold_typed_map.get(&key).map(|cls| cls.index().min(3)),
                    is_gold_any_entity: pre.gold_any_entity_set.contains(&key),
                    is_gold_ooo: pre.gold_ooo_set.contains(&key),
                    is_out_of_task: pre.out_of_task_spans.contains(&key),
                    overlaps_gold_typed: false,
                    expands_gold_typed: false,
                    is_novel_surface: !acq_surfaces.contains(&sl.to_ascii_lowercase()),
                    is_novel_context: false,
                });
            }
            out.push(CachedEvalDoc {
                doc_id: pre.doc.document_id.clone(),
                root_id: pre.doc.document_id.clone(),
                source_id: pre.doc.source_id.clone(),
                gold_typed_count: pre.gold_typed_map.len(),
                gold_typed_novel_count: g_nov,
                gold_all_count: pre.gold_any_entity_set.len(),
                gold_all_novel_count: g_nov,
                gold_typed_rep16_count: pre.gold_typed_map.len(),
                gold_all_rep16_count: pre.gold_any_entity_set.len(),
                nested_gold_spans: pre.nested_named_inner_set.clone(),
                cands,
            });
        }
        out
    };

    let cal_c = build_cached(cal_1024);
    let sel_c = build_cached(dev_select_raw);
    let cal = calibrate_admission_head(&format!("CAL_{name}"), &adm, &cal_c, true);
    let (ev_sel, _) = eval_composed_heads(name, &adm, &typ, &cal, &sel_c, 0.0);

    let est_state_bytes = dim * (12 + 8 + 32 + 8); // feat_map + w_e + W_t + w_u
    let j = ev_sel
        .to_json()
        .put("unique_features", dim)
        .put("feature_plus_coeff_bytes", est_state_bytes)
        .put("train_ms_adm", adm.train_ms)
        .put("train_ms_type", typ.train_ms);

    let bundle = RfTrainedBundle {
        name: name.to_string(),
        cfg: rf,
        feat_map,
        adm,
        typ,
        onto,
        cal,
        dev_select_ap: ev_sel.typed_ap,
        dev_select_ef1: ev_sel.typed_ef1,
        dev_select_jf1: ev_sel.typed_jf1,
    };
    (bundle, j)
}

/// Evaluate an `RfTrainedBundle` ONCE on fresh `AG_NATURAL_FRESH`!
pub fn eval_rf_bundle_on_fresh(
    bundle: &RfTrainedBundle,
    fresh_raw: &[PrecomputedNaturalDoc],
    sys: &RidgeSystem,
    acq_surfaces: &BTreeSet<String>,
) -> (
    crate::stage_r2_geometry::GeometryEvalMetrics,
    crate::stage_r0_r1::PrFeasibilityOracle,
) {
    let ext_cfg = ExtFeatureConfig::PARENT_EXACT;
    let map_f = |v: &[(u64, f32)]| -> Vec<(u32, f32)> {
        v.iter()
            .filter_map(|&(k, val)| bundle.feat_map.get(&k).map(|&id| (id, val)))
            .collect()
    };
    let mut cached = Vec::with_capacity(fresh_raw.len());
    for pre in fresh_raw {
        let ctx = pre.doc_ctx(sys);
        let mut g_nov = 0usize;
        for &sp in pre.gold_typed_map.keys() {
            if !acq_surfaces
                .contains(&pre.doc.text[sp.0 as usize..sp.1 as usize].to_ascii_lowercase())
            {
                g_nov += 1;
            }
        }
        let mut cands = Vec::with_capacity(pre.p6_spans.len());
        for (ci, c) in pre.p6_spans.iter().enumerate() {
            let key = (c.start_byte, c.end_byte);
            let mut fs =
                extract_masked_features(&ctx, c, LaneMask::ALL, ext_cfg, Some(&pre.lidx), ci);
            emit_rf_extra_features(pre, c, bundle.cfg, &mut fs);
            let sl = &pre.doc.text[c.start_byte as usize..c.end_byte as usize];
            let mut ov = false;
            let mut ex = false;
            if !pre.gold_typed_map.contains_key(&key) {
                for &(gs, ge) in pre.gold_typed_map.keys() {
                    if c.start_byte < ge && gs < c.end_byte {
                        ov = true;
                        if c.start_byte <= gs && c.end_byte >= ge {
                            ex = true;
                        }
                    }
                }
            }
            cands.push(crate::stage_r2_geometry::CachedEvalCand {
                start_byte: c.start_byte,
                end_byte: c.end_byte,
                tok_start: c.tok_start,
                tok_end: c.tok_end,
                feats: map_f(&fs),
                obs_group: obs_group_for_span(&pre.doc.text, c, Some(&pre.lidx), ci),
                gold_typed_cls: pre.gold_typed_map.get(&key).map(|cls| cls.index().min(3)),
                is_gold_any_entity: pre.gold_any_entity_set.contains(&key),
                is_gold_ooo: pre.gold_ooo_set.contains(&key),
                is_out_of_task: pre.out_of_task_spans.contains(&key),
                overlaps_gold_typed: ov,
                expands_gold_typed: ex,
                is_novel_surface: !acq_surfaces.contains(&sl.to_ascii_lowercase()),
                is_novel_context: false,
            });
        }
        cached.push(CachedEvalDoc {
            doc_id: pre.doc.document_id.clone(),
            root_id: pre.doc.document_id.clone(),
            source_id: pre.doc.source_id.clone(),
            gold_typed_count: pre.gold_typed_map.len(),
            gold_typed_novel_count: g_nov,
            gold_all_count: pre.gold_any_entity_set.len(),
            gold_all_novel_count: g_nov,
            gold_typed_rep16_count: pre.gold_typed_map.len(),
            gold_all_rep16_count: pre.gold_any_entity_set.len(),
            nested_gold_spans: pre.nested_named_inner_set.clone(),
            cands,
        });
    }
    eval_composed_heads(
        &bundle.name,
        &bundle.adm,
        &bundle.typ,
        &bundle.cal,
        &cached,
        0.0,
    )
}

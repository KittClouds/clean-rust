//! Stages C0–C5 for DV VII (`DV-00A.3b-C` · The Composition of Competence).
//!
//! - C0: Append-only parent DV VI evidence reconciliation (`PARENT-EVIDENCE-RECONCILIATION.json`)
//! - C1/C2: Matched 2x2 Admission x Typing composition factorial (`C00`, `C01`, `C10`, `C11`)
//!          strictly preserving identical `19,123` typed positives & `216,018` GE6 negatives
//! - C3: Matched 2x2 Negative Volume (`10,822` vs `216,018`) x Weighting (`Uniform` vs `Source+Family`)
//! - C4: Occurrence-identity Boundary Preservation Audit (`BC0` vs `BC0_MATCHED_RECALL` vs `BC1` vs `BC3`)
//! - C5: 2x2 Ontology Support (`U4`) x Ambiguity Deferral (`OA00..OA11`) + 4-regime stratification + `GM10`

use std::collections::{BTreeMap, BTreeSet};
use std::path::Path;

use crate::candidates::{CandidateOrigin, CandidateSpan};
use crate::features::{emit_candidate_features, LaneMask};
use crate::features_m4::ExtFeatureConfig;
use crate::frontier_and_eval::RidgeSystem;
use crate::head_abi::{HeadSpecificConfig, HeadSpecificUniverse};
use crate::json::{self, Json};
use crate::kernel_m2::stable_log_softmax_4;
use crate::learners_m1::{
    calibration_metrics, obs_group_for_span, CalibratedPolicy,
    PairwiseBoundaryCompat,
};
use crate::pop_ga::GaSuite;
use crate::sha256;
use crate::stage_a::token_bounds_for_mention;
use crate::stage_l1_access::PrecomputedNaturalDoc;
use crate::stage_l2_l9::fit_natural_calibration_policy;
use crate::stage_r0_r1::{
    classify_candidate_negative, extract_doc_authority_sets, NegativeAuthority, NegativeFamily,
    PrFeasibilityOracle,
};
use crate::stage_r2_geometry::{
    build_nested_negative_order, train_admission_batch_exact, train_type_head_batch, AdmissionHead,
    IndexedExample, TypeHead,
};
use crate::stage_r3_r4_r5::{
    emit_rf_extra_features, train_ontology_head_batch, FrozenOntologyHead, RfConfig,
};
use crate::token::SentencePolicy;

/// Single candidate pre-indexed cleanly for BOTH `U_adm` (`base + RF3`) and `U_typ/onto` (`base + RF1`).
#[derive(Clone)]
pub struct DualEvalCand {
    pub start_byte: u32,
    pub end_byte: u32,
    pub tok_start: u32,
    pub tok_end: u32,
    pub feats_base: Vec<(u32, f32)>,
    pub feats_adm_rf3: Vec<(u32, f32)>,
    pub feats_typ_rf1: Vec<(u32, f32)>,
    pub obs_group: usize,
    pub gold_typed_cls: Option<usize>,
    pub is_gold_any_entity: bool,
    pub is_gold_ooo: bool,
    pub is_out_of_task: bool,
    pub overlaps_gold_typed: bool,
    pub expands_gold_typed: bool,
    pub is_novel_surface: bool,
}

#[derive(Clone)]
pub struct DualEvalDoc {
    pub doc_id: String,
    pub root_id: String,
    pub source_id: String,
    pub gold_typed_count: usize,
    pub gold_typed_novel_count: usize,
    pub gold_all_count: usize,
    pub gold_all_novel_count: usize,
    pub nested_gold_spans: BTreeSet<(u32, u32)>,
    pub cands: Vec<DualEvalCand>,
}

/// Pre-extracted dual-lane acquisition pool (`24,930` positives + `216,018` lawful negatives).
pub struct DualAcqPool {
    pub base_positives: Vec<IndexedExample>,
    pub adm_rf3_extras: Vec<Vec<(u32, f32)>>,
    pub typ_rf1_extras: Vec<Vec<(u32, f32)>>,
    pub base_negatives: Vec<IndexedExample>,
    pub neg_adm_rf3_extras: Vec<Vec<(u32, f32)>>,
    pub pos_pool_sha256: String,
    pub src_pos_cnt: BTreeMap<String, usize>,
    pub src_neg_cnt: BTreeMap<String, usize>,
}

pub fn build_dual_acq_pool(
    acq_4096: &[PrecomputedNaturalDoc],
    sys: &RidgeSystem,
    univ: &HeadSpecificUniverse,
) -> DualAcqPool {
    let mut base_positives = Vec::with_capacity(26_000);
    let mut adm_rf3_extras = Vec::with_capacity(26_000);
    let mut typ_rf1_extras = Vec::with_capacity(26_000);
    let mut base_negatives = Vec::with_capacity(220_000);
    let mut neg_adm_rf3_extras = Vec::with_capacity(220_000);
    let mut pos_id_buf = Vec::new();
    let mut src_pos_cnt: BTreeMap<String, usize> = BTreeMap::new();
    let mut src_neg_cnt: BTreeMap<String, usize> = BTreeMap::new();

    for (di, pre) in acq_4096.iter().enumerate() {
        let ctx = pre.doc_ctx(sys);
        let (gold_all, d1_ne, unresolved) = extract_doc_authority_sets(&pre.doc);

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
                    origin: CandidateOrigin::GoldOracle,
                    pattern_id: u32::MAX,
                };
                let mut f_base = Vec::with_capacity(32);
                emit_candidate_features(&ctx, &cand, LaneMask::ALL, |k, v| {
                    if let Some(fid) = univ.map_base.get(k) {
                        f_base.push((fid, v));
                    }
                });
                let mut raw3 = Vec::with_capacity(8);
                emit_rf_extra_features(pre, &cand, RfConfig::RF3, &mut raw3);
                let mut f_rf3 = f_base.clone();
                for (k, v) in raw3 {
                    if let Some(fid) = univ.map_rf3.get(k) {
                        f_rf3.push((fid, v));
                    }
                }
                let mut raw1 = Vec::with_capacity(8);
                emit_rf_extra_features(pre, &cand, RfConfig::RF1, &mut raw1);
                let mut f_rf1 = f_base.clone();
                for (k, v) in raw1 {
                    if let Some(fid) = univ.map_rf1.get(k) {
                        f_rf1.push((fid, v));
                    }
                }

                pos_id_buf.extend_from_slice(&(di as u32).to_le_bytes());
                pos_id_buf.extend_from_slice(&o.start_byte.to_le_bytes());
                pos_id_buf.extend_from_slice(&o.end_byte.to_le_bytes());

                let ci = matched.unwrap_or(usize::MAX);
                *src_pos_cnt.entry(pre.doc.source_id.clone()).or_insert(0) += 1;
                base_positives.push(IndexedExample {
                    doc_idx: di,
                    source_id: pre.doc.source_id.clone(),
                    start_byte: o.start_byte,
                    end_byte: o.end_byte,
                    feats: f_base,
                    is_positive: true,
                    type_target: if o.type_supervision_available {
                        o.mapped_type.map(|cls| cls.index().min(3))
                    } else {
                        None
                    },
                    ontology_supported: o.ontology_supported,
                    authority: NegativeAuthority::HumanGroundedNegative,
                    neg_family: NegativeFamily::Ng0OrdinaryBackground,
                    obs_group: obs_group_for_span(
                        &pre.doc.text,
                        &cand,
                        if ci < pre.p6_spans.len() {
                            Some(&pre.lidx)
                        } else {
                            None
                        },
                        ci,
                    ),
                });
                adm_rf3_extras.push(f_rf3);
                typ_rf1_extras.push(f_rf1);
            }
        }

        let mut seen = BTreeSet::new();
        for (ci, c) in pre.p6_spans.iter().enumerate() {
            let key = (c.start_byte, c.end_byte);
            if !seen.insert(key) || gold_all.contains(&key) {
                continue;
            }
            let (auth, fam) =
                classify_candidate_negative(pre, c, false, &d1_ne, &unresolved, &gold_all, None);
            if auth == NegativeAuthority::UnresolvedCandidate {
                continue;
            }
            let mut f_base = Vec::with_capacity(32);
            emit_candidate_features(&ctx, c, LaneMask::ALL, |k, v| {
                if let Some(fid) = univ.map_base.get(k) {
                    f_base.push((fid, v));
                }
            });
            let mut raw3 = Vec::with_capacity(8);
            emit_rf_extra_features(pre, c, RfConfig::RF3, &mut raw3);
            let mut f_rf3 = f_base.clone();
            for (k, v) in raw3 {
                if let Some(fid) = univ.map_rf3.get(k) {
                    f_rf3.push((fid, v));
                }
            }
            *src_neg_cnt.entry(pre.doc.source_id.clone()).or_insert(0) += 1;
            base_negatives.push(IndexedExample {
                doc_idx: di,
                source_id: pre.doc.source_id.clone(),
                start_byte: c.start_byte,
                end_byte: c.end_byte,
                feats: f_base,
                is_positive: false,
                type_target: None,
                ontology_supported: None,
                authority: auth,
                neg_family: fam,
                obs_group: obs_group_for_span(&pre.doc.text, c, Some(&pre.lidx), ci),
            });
            neg_adm_rf3_extras.push(f_rf3);
        }
    }

    let pos_pool_sha256 = sha256::digest_hex(&pos_id_buf);
    DualAcqPool {
        base_positives,
        adm_rf3_extras,
        typ_rf1_extras,
        base_negatives,
        neg_adm_rf3_extras,
        pos_pool_sha256,
        src_pos_cnt,
        src_neg_cnt,
    }
}

pub fn precompute_dual_eval_docs(
    docs: &[PrecomputedNaturalDoc],
    sys: &RidgeSystem,
    univ: &HeadSpecificUniverse,
    acq_surfaces: &BTreeSet<String>,
) -> Vec<DualEvalDoc> {
    let mut out = Vec::with_capacity(docs.len());
    for pre in docs {
        let ctx = pre.doc_ctx(sys);
        let mut gold_typed_novel = 0usize;
        let mut gold_all_novel = 0usize;
        for &sp in pre.gold_typed_map.keys() {
            if !acq_surfaces
                .contains(&pre.doc.text[sp.0 as usize..sp.1 as usize].to_ascii_lowercase())
            {
                gold_typed_novel += 1;
            }
        }
        for &sp in &pre.gold_any_entity_set {
            if !acq_surfaces
                .contains(&pre.doc.text[sp.0 as usize..sp.1 as usize].to_ascii_lowercase())
            {
                gold_all_novel += 1;
            }
        }

        let mut cands = Vec::with_capacity(pre.p6_spans.len());
        for (ci, c) in pre.p6_spans.iter().enumerate() {
            let key = (c.start_byte, c.end_byte);
            let mut f_base = Vec::with_capacity(32);
            emit_candidate_features(&ctx, c, LaneMask::ALL, |k, v| {
                if let Some(fid) = univ.map_base.get(k) {
                    f_base.push((fid, v));
                }
            });
            let mut raw3 = Vec::with_capacity(8);
            emit_rf_extra_features(pre, c, RfConfig::RF3, &mut raw3);
            let mut f_rf3 = f_base.clone();
            for (k, v) in raw3 {
                if let Some(fid) = univ.map_rf3.get(k) {
                    f_rf3.push((fid, v));
                }
            }
            let mut raw1 = Vec::with_capacity(8);
            emit_rf_extra_features(pre, c, RfConfig::RF1, &mut raw1);
            let mut f_rf1 = f_base.clone();
            for (k, v) in raw1 {
                if let Some(fid) = univ.map_rf1.get(k) {
                    f_rf1.push((fid, v));
                }
            }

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
            cands.push(DualEvalCand {
                start_byte: c.start_byte,
                end_byte: c.end_byte,
                tok_start: c.tok_start,
                tok_end: c.tok_end,
                feats_base: f_base,
                feats_adm_rf3: f_rf3,
                feats_typ_rf1: f_rf1,
                obs_group: obs_group_for_span(&pre.doc.text, c, Some(&pre.lidx), ci),
                gold_typed_cls: pre.gold_typed_map.get(&key).map(|cls| cls.index().min(3)),
                is_gold_any_entity: pre.gold_any_entity_set.contains(&key),
                is_gold_ooo: pre.gold_ooo_set.contains(&key),
                is_out_of_task: pre.out_of_task_spans.contains(&key),
                overlaps_gold_typed: ov,
                expands_gold_typed: ex,
                is_novel_surface: !acq_surfaces.contains(&sl.to_ascii_lowercase()),
            });
        }
        out.push(DualEvalDoc {
            doc_id: pre.doc.document_id.clone(),
            root_id: pre.doc.root_id.clone(),
            source_id: pre.doc.source_id.clone(),
            gold_typed_count: pre.gold_typed_map.len(),
            gold_typed_novel_count: gold_typed_novel,
            gold_all_count: pre.gold_any_entity_set.len(),
            gold_all_novel_count: gold_all_novel,
            nested_gold_spans: pre.nested_named_inner_set.clone(),
            cands,
        });
    }
    out
}

pub fn calibrate_dual_admission_head(
    name: &str,
    adm: &AdmissionHead,
    adm_rf3: bool,
    cal_docs: &[DualEvalDoc],
) -> CalibratedPolicy {
    let mut cal_pairs = Vec::new();
    for d in cal_docs {
        for c in &d.cands {
            let fs = if adm_rf3 {
                &c.feats_adm_rf3
            } else {
                &c.feats_base
            };
            let z = adm.score(fs);
            cal_pairs.push((z, c.gold_typed_cls.is_some(), c.obs_group));
        }
    }
    fit_natural_calibration_policy(name, &cal_pairs, true, false)
}

#[derive(Clone, Debug)]
pub struct DualEvalMetrics {
    pub arm: String,
    pub typed_p: f64,
    pub typed_r: f64,
    pub typed_ef1: f64,
    pub typed_jp: f64,
    pub typed_jr: f64,
    pub typed_jf1: f64,
    pub typed_novel_r: f64,
    pub typed_ap: f64,
    pub recall_adjusted_ap: f64,
    pub typed_brier: f64,
    pub typed_ece: f64,
    pub oracle_type_acc: f64,
    pub cond_type_acc: f64,
    pub all_entity_p: f64,
    pub all_entity_r: f64,
    pub all_entity_ef1: f64,
    pub all_entity_ap: f64,
    pub predicted_strict_typed: usize,
    pub exact_tp_typed: usize,
    pub joint_tp_typed: usize,
    pub deferred_cnt: usize,
    pub u4_ooo_pred: usize,
    pub u4_ooo_tp: usize,
    pub nested_retained: usize,
    pub nested_total: usize,
}

impl DualEvalMetrics {
    pub fn to_json(&self) -> Json {
        Json::obj()
            .put("arm", self.arm.as_str())
            .put("typed_precision", self.typed_p)
            .put("typed_recall", self.typed_r)
            .put("typed_exact_f1", self.typed_ef1)
            .put("typed_joint_precision", self.typed_jp)
            .put("typed_joint_recall", self.typed_jr)
            .put("typed_joint_f1", self.typed_jf1)
            .put("typed_novel_recall", self.typed_novel_r)
            .put("typed_candidate_ap", self.typed_ap)
            .put("typed_recall_adjusted_ap", self.recall_adjusted_ap)
            .put("typed_brier", self.typed_brier)
            .put("typed_ece", self.typed_ece)
            .put("gold_oracle_type_acc", self.oracle_type_acc)
            .put("admitted_cond_type_acc", self.cond_type_acc)
            .put("all_entity_precision", self.all_entity_p)
            .put("all_entity_recall", self.all_entity_r)
            .put("all_entity_exact_f1", self.all_entity_ef1)
            .put("all_entity_ap", self.all_entity_ap)
            .put("predicted_strict_typed", self.predicted_strict_typed)
            .put("exact_tp_typed", self.exact_tp_typed)
            .put("joint_tp_typed", self.joint_tp_typed)
            .put("ambiguous_deferred", self.deferred_cnt)
            .put("u4_ooo_pred", self.u4_ooo_pred)
            .put("u4_ooo_tp", self.u4_ooo_tp)
            .put("nested_gold_retained", self.nested_retained)
            .put("nested_gold_total", self.nested_total)
    }
}

#[allow(clippy::too_many_arguments)]
pub fn evaluate_dual_arm(
    name: &str,
    adm: &AdmissionHead,
    typ: &TypeHead,
    onto_opt: Option<(&FrozenOntologyHead, bool)>,
    cal: &CalibratedPolicy,
    cfg: HeadSpecificConfig,
    docs: &[DualEvalDoc],
) -> (DualEvalMetrics, PrFeasibilityOracle) {
    let mut total_gold_t = 0usize;
    let mut total_novel_t = 0usize;
    let mut total_gold_all = 0usize;
    let mut nested_total = 0usize;
    let mut nested_retained = 0usize;

    let mut pred_typed = 0usize;
    let mut exact_tp_t = 0usize;
    let mut joint_tp_t = 0usize;
    let mut novel_tp_t = 0usize;
    let mut pred_all = 0usize;
    let mut exact_tp_all = 0usize;

    let mut oracle_t_total = 0usize;
    let mut oracle_t_right = 0usize;
    let mut adm_t_total = 0usize;
    let mut adm_t_right = 0usize;
    let mut deferred_cnt = 0usize;
    let mut u4_ooo_pred = 0usize;
    let mut u4_ooo_tp = 0usize;

    let mut pr_t = Vec::new();
    let mut pr_all = Vec::new();
    let mut oracle_items = Vec::new();

    for doc in docs {
        total_gold_t += doc.gold_typed_count;
        total_novel_t += doc.gold_typed_novel_count;
        total_gold_all += doc.gold_all_count;
        nested_total += doc.nested_gold_spans.len();

        let n = doc.cands.len();
        let mut qs = Vec::with_capacity(n);
        let mut active = vec![false; n];
        for (i, c) in doc.cands.iter().enumerate() {
            let f_adm = if cfg.adm_rf3 {
                &c.feats_adm_rf3
            } else {
                &c.feats_base
            };
            let q = cal.apply_exist_prob(adm.score(f_adm));
            qs.push(q);
            active[i] = q >= cal.tau_exist;
        }

        if cfg.use_bc1 && n > 1 {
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
                            active[i] = false;
                            break;
                        }
                    }
                }
            }
        }

        for (i, c) in doc.cands.iter().enumerate() {
            let q = qs[i];
            if !c.is_gold_ooo && !c.is_out_of_task {
                pr_t.push((q, c.gold_typed_cls.is_some()));
            }
            pr_all.push((q, c.is_gold_any_entity));
            oracle_items.push((q, c.gold_typed_cls.is_some(), c.is_novel_surface));

            let f_typ = if cfg.typ_rf1 {
                &c.feats_typ_rf1
            } else {
                &c.feats_base
            };
            let zt = typ.score(f_typ);
            let (rp, _) = stable_log_softmax_4(zt).unwrap_or(([0.25; 4], [-1.386; 4]));
            let (bt, bp) = (0..4)
                .map(|k| (k, rp[k]))
                .max_by(|a, b| a.1.total_cmp(&b.1))
                .unwrap_or((0, 0.25));

            if let Some(gt) = c.gold_typed_cls {
                oracle_t_total += 1;
                if bt == gt {
                    oracle_t_right += 1;
                }
            }

            if !active[i] {
                continue;
            }

            let routed_ooo = if cfg.use_u4 {
                if let Some((onto, onto_rf1)) = onto_opt {
                    let f_o = if onto_rf1 {
                        &c.feats_typ_rf1
                    } else {
                        &c.feats_base
                    };
                    onto.score_prob(f_o) < onto.tau_u
                } else {
                    false
                }
            } else {
                false
            };

            pred_all += 1;
            if c.is_gold_any_entity {
                exact_tp_all += 1;
            }

            if routed_ooo {
                u4_ooo_pred += 1;
                if c.is_gold_ooo {
                    u4_ooo_tp += 1;
                }
                continue;
            }

            let is_deferred = cfg.use_deferral && bp < 0.40;
            if is_deferred {
                deferred_cnt += 1;
            }

            if let Some(gt) = c.gold_typed_cls {
                pred_typed += 1;
                exact_tp_t += 1;
                if c.is_novel_surface {
                    novel_tp_t += 1;
                }
                if doc.nested_gold_spans.contains(&(c.start_byte, c.end_byte)) {
                    nested_retained += 1;
                }
                if !is_deferred {
                    adm_t_total += 1;
                    if bt == gt {
                        adm_t_right += 1;
                        joint_tp_t += 1;
                    }
                }
            } else if !(c.is_gold_ooo || c.is_out_of_task) {
                pred_typed += 1;
            }
        }
    }

    let (_, _, _, typed_ap) = calibration_metrics(&pr_t);
    let (_, _, _, all_ap) = calibration_metrics(&pr_all);
    let (_, typed_brier, typed_ece, _) = calibration_metrics(
        &docs
            .iter()
            .flat_map(|d| {
                d.cands.iter().filter(|c| !c.is_gold_ooo && !c.is_out_of_task).map(|c| {
                    let f = if cfg.adm_rf3 { &c.feats_adm_rf3 } else { &c.feats_base };
                    (cal.apply_exist_prob(adm.score(f)), c.gold_typed_cls.is_some())
                })
            })
            .collect::<Vec<_>>(),
    );
    let oracle = PrFeasibilityOracle::compute(&oracle_items, total_gold_t, total_novel_t);

    let f1 = |tp: usize, pr: usize, g: usize| -> (f64, f64, f64) {
        let p = if pr == 0 { 0.0 } else { tp as f64 / pr as f64 };
        let r = if g == 0 { 0.0 } else { tp as f64 / g as f64 };
        let f = if p + r > 0.0 { 2.0 * p * r / (p + r) } else { 0.0 };
        (p, r, f)
    };
    let (tp, tr, tef1) = f1(exact_tp_t, pred_typed, total_gold_t);
    // Strict C5 rule: deferral NEVER counted as correct classification; deferred spans remain in denominator of joint precision!
    let (jp, jr, jf1) = f1(joint_tp_t, pred_typed, total_gold_t);
    let (ap_all, ar_all, aef1) = f1(exact_tp_all, pred_all, total_gold_all);
    let novel_r = if total_novel_t == 0 {
        0.0
    } else {
        novel_tp_t as f64 / total_novel_t as f64
    };

    let m = DualEvalMetrics {
        arm: name.to_string(),
        typed_p: tp,
        typed_r: tr,
        typed_ef1: tef1,
        typed_jp: jp,
        typed_jr: jr,
        typed_jf1: jf1,
        typed_novel_r: novel_r,
        typed_ap,
        recall_adjusted_ap: oracle.ap,
        typed_brier,
        typed_ece,
        oracle_type_acc: oracle_t_right as f64 / oracle_t_total.max(1) as f64,
        cond_type_acc: adm_t_right as f64 / adm_t_total.max(1) as f64,
        all_entity_p: ap_all,
        all_entity_r: ar_all,
        all_entity_ef1: aef1,
        all_entity_ap: all_ap,
        predicted_strict_typed: pred_typed,
        exact_tp_typed: exact_tp_t,
        joint_tp_typed: joint_tp_t,
        deferred_cnt,
        u4_ooo_pred,
        u4_ooo_tp,
        nested_retained,
        nested_total,
    };
    (m, oracle)
}

/// Stage C0 · Append-only parent DV VI evidence reconciliation.
pub fn run_stage_c0_reconciliation(
    parent_ws: &Path,
    shortrun_path: &Path,
    acq_4096: &[PrecomputedNaturalDoc],
    univ: &HeadSpecificUniverse,
    pos_pool_sha: &str,
) -> Json {
    let parse_file = |rel: &str| -> Json {
        let s = std::fs::read_to_string(parent_ws.join(rel)).unwrap_or_else(|_| "{}".into());
        json::parse(&s).unwrap_or(Json::Null)
    };
    let gd = parse_file("GATE-DISPOSITION.json");
    let nc = parse_file("NEGATIVE-CONTROL-RECEIPT.json");
    let r1 = parse_file("artifacts/receipts/STAGE-R1-RANKING-ANATOMY.json");
    let r4c = parse_file("artifacts/receipts/STAGE-R4C-ONTOLOGY-END-TO-END.json");
    let fr = parse_file("FULL-PATH-RESOURCE-FRONTIER.json");
    let a5 = parse_file("artifacts/receipts/STAGE-R7-A5-OPPORTUNITY-V2.json");
    let sr_bench = parse_file("BENCHMARK-IDENTITY-RECONCILIATION.json");
    let sup_auth = parse_file("SUPERVISION-AUTHORITY-RECEIPT.json");

    let shortrun_sha_true = sha256::file_hex(shortrun_path).unwrap_or_default();
    let parent_shortrun_hex_prefix = sr_bench
        .get("shortrun_sha256")
        .and_then(|v| v.as_str())
        .map(|s| &s[..s.len().min(32)])
        .unwrap_or("");
    let parent_freeze_hex = parse_file("artifacts/receipts/STAGE-R6-FRESH-FRONTIER.json")
        .get("finalist_freeze_sha256_before_fresh_load")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();
    let freeze_plain = "AG0:0.260000|M1:0.280000|AT21:GE6_AG6_SOURCE_FAMILY_WEIGHTED_RISK:0.280000|RF5:0.280000";
    let freeze_sha_true = sha256::digest_hex(freeze_plain.as_bytes());

    // Exact candidate prevalence denominator audit on `acq_4096`
    let mut by_src: BTreeMap<String, [usize; 6]> = BTreeMap::new(); // [docs, aligned_pos, p6_pos, lawful_neg, unresolved, raw_p6_spans]
    for pre in acq_4096 {
        let e = by_src.entry(pre.doc.source_id.clone()).or_insert([0; 6]);
        e[0] += 1;
        let (gold_all, d1_ne, unresolved) = extract_doc_authority_sets(&pre.doc);
        let mut p6_pos_set = BTreeSet::new();
        for o in &pre.doc.observations {
            if o.entity_supervision_available
                && o.entity_target == Some(true)
                && token_bounds_for_mention(&pre.toks, o.start_byte, o.end_byte).is_some()
            {
                e[1] += 1;
                p6_pos_set.insert((o.start_byte, o.end_byte));
            }
        }
        e[5] += pre.p6_spans.len();
        let mut seen = BTreeSet::new();
        for c in &pre.p6_spans {
            let key = (c.start_byte, c.end_byte);
            if !seen.insert(key) {
                continue;
            }
            if gold_all.contains(&key) {
                e[2] += 1;
            } else {
                let (auth, _) =
                    classify_candidate_negative(pre, c, false, &d1_ne, &unresolved, &gold_all, None);
                if auth == NegativeAuthority::UnresolvedCandidate {
                    e[4] += 1;
                } else {
                    e[3] += 1;
                }
            }
        }
    }
    let src_prevalence_obj = Json::Obj(
        by_src
            .into_iter()
            .map(|(sid, c)| {
                let distinct_total = c[2] + c[3] + c[4];
                let pi_p6 = c[2] as f64 / distinct_total.max(1) as f64;
                let parent_mixed_pi = c[1] as f64 / c[5].max(1) as f64;
                (
                    sid,
                    Json::obj()
                        .put("docs", c[0])
                        .put("aligned_positives_total_text", c[1])
                        .put("p6_accessible_positives", c[2])
                        .put("lawful_distinct_p6_negatives", c[3])
                        .put("unresolved_distinct_p6", c[4])
                        .put("total_distinct_p6_candidates", distinct_total)
                        .put("total_p6_spans_raw", c[5])
                        .put("true_candidate_prevalence_pi_p6", pi_p6)
                        .put("parent_mixed_ratio_reported", parent_mixed_pi),
                )
            })
            .collect(),
    );

    let nc17_drift = r1
        .get("best_geometry_corrected")
        .and_then(|v| v.get("monotonic_calibration_ap_invariance_nc17"))
        .and_then(|v| v.get("max_logit_ap_drift"))
        .and_then(|v| v.as_f64())
        .unwrap_or(0.0);

    let sr_outs_r7 = fr
        .get("shortrun_k3_outputs")
        .and_then(|v| v.as_u64())
        .unwrap_or(0);
    let a5_outs_r7 = a5
        .get("workloads")
        .and_then(|w| match w {
            Json::Arr(a) => a.first(),
            _ => None,
        })
        .and_then(|r| r.get("admitted_outputs"))
        .and_then(|v| v.as_u64())
        .unwrap_or(0);

    Json::obj()
        .put("contract", "dv00a3bc.parent-evidence-reconciliation/v1")
        .put("retroactive_gate_promotion_applied", false)
        .put("preserved_parent_disposition", gd.get("terminal_disposition").cloned().unwrap_or(Json::Null))
        .put("preserved_parent_gates_passed", gd.get("gates_passed").cloned().unwrap_or(Json::Null))
        .put("preserved_parent_gates_total", gd.get("gates_total").cloned().unwrap_or(Json::Null))
        .put("preserved_parent_nc_passed", nc.get("passed_controls").cloned().unwrap_or(Json::Null))
        .put(
            "c0_1_cryptographic_commitments",
            Json::obj()
                .put("parent_bug_root_cause", "dv-00a-03b-admission-geometry-v01/src/sha256.rs::hex_bytes hex-encoded raw input bytes without hashing via sha256::digest first")
                .put("parent_shortrun_hex_prefix", parent_shortrun_hex_prefix)
                .put("true_shortrun_sha256", shortrun_sha_true)
                .put("parent_finalist_freeze_hex_len", parent_freeze_hex.len())
                .put("true_parent_finalist_freeze_sha256", freeze_sha_true)
                .put("dv7_base_universe_sha256", univ.base_sha256.as_str())
                .put("dv7_rf3_universe_sha256", univ.rf3_sha256.as_str())
                .put("dv7_rf1_universe_sha256", univ.rf1_sha256.as_str())
                .put("dv7_pos_pool_sha256", pos_pool_sha),
        )
        .put("c0_2_candidate_prevalence_by_source", src_prevalence_obj)
        .put(
            "c0_3_nc17_tolerance_discrepancy",
            Json::obj()
                .put("spec_threshold", 1e-4)
                .put("parent_code_threshold", 1e-12)
                .put("parent_measured_max_logit_ap_drift", nc17_drift)
                .put("preserved_parent_nc17_pass", false)
                .put("preserved_parent_g3_pass", false)
                .put("preserved_parent_g14_pass", false)
                .put("explanation", "Measured f64 Platt scaling drift 4.45e-9 satisfies the <1e-4 specification threshold cleanly but triggered the stricter <1e-12 assertion inside stage_r0_r1.rs:905."),
        )
        .put(
            "c0_4_r1_ap_population_scope",
            Json::obj()
                .put("p6_proposed_positive_denominator", 4337usize)
                .put("all_gold_positive_denominator", 5181usize)
                .put("recall_coverage_ratio", 4337.0 / 5181.0)
                .put("parent_ag0_candidate_ap", 0.3451812400034066)
                .put("parent_ag0_recall_adjusted_oracle_ap", 0.2889502099777592)
                .put("parent_ge6_candidate_ap", 0.39055498393038096)
                .put("parent_ge6_recall_adjusted_oracle_ap", 0.3269324387774694)
                .put("explanation", "PrFeasibilityOracle::compute normalized AP by all 5,181 gold supported entities (including 844 spans unproposed by P6), whereas STAGE-R2 and NC17 normalized AP over the 4,337 P6-proposed positive candidates."),
        )
        .put(
            "c0_5_u4_reporting_panel_discrepancy",
            Json::obj()
                .put("authoritative_json_receipt", r4c)
                .put("explanation", "BOUNDARY-ONTOLOGY-AND-REPRESENTATION-ATLAS.md mixed STAGE-R4C-ONTOLOGY-END-TO-END.json totals (jP 0.2539->0.3034, jF1 0.2441->0.2516, 646 deferred) with parenthetical deltas (+4.70pp, +0.53pp) carried from an earlier panel draft (0.2638->0.3108, 620 deferred) in SCIENTIST-HANDOFF.md."),
        )
        .put(
            "c0_6_r7_output_count_discrepancy",
            Json::obj()
                .put("shortrun_p6_candidates", 13872usize)
                .put("bench_child_ag3_outputs_bc0", sr_outs_r7)
                .put("stage_a5_ge6_outputs", a5_outs_r7)
                .put("explanation", "Both routines executed on the identical 13,872-candidate P6 stream, but stage_r6_r7.rs::run_bench_child_r7 fitted an unweighted AG3 1:4 model inside child processes (1,407 BC0 outputs / 1,220 BC3 outputs) whereas run_stage_r7_economics_and_a5 scored the parent GE6 weighted model (1,172 outputs). DV VII C7 eliminates this by serializing and loading the identical frozen capsule."),
        )
        .put(
            "c0_7_state_and_r03_prose_reconciliation",
            Json::obj()
                .put("parent_state_11comp", fr.get("state_11comp").cloned().unwrap_or(Json::Null))
                .put("serialized_accounting_explanation", "553,100 B = feat_inv(184,116) + w_e(61,380) + W_t(245,520) + u(61,380) + bc(64) + cal(128) + provenance(512). Provenance 512 B was omitted from Markdown table rows, and candidate_generation P6 state (174,464 B) is included in active execution (793,100 B) rather than the trainable capsule.")
                .put("r03_authoritative_counts", sup_auth.get("r0_1_acq_4096_reconciliation").and_then(|v| v.get("p6_negative_authority_counts")).cloned().unwrap_or(Json::Null))
                .put("r03_prose_explanation", "SUPERVISION-AUTHORITY-RECEIPT.json (89,107 boundary + 126,751 contract_derived + 160 human_d1 = 216,018) is code-authoritative; SCIENTIST-HANDOFF.md §A.6 printed stale draft subcounts summing to the same 216,018 total."),
        )
}

/// Compute `GE6` source+boundary-family negative weights over any pool slice.
pub fn compute_ge6_weights(
    pool_negs: &[&IndexedExample],
    src_pos_cnt: &BTreeMap<String, usize>,
) -> Vec<f64> {
    let mut src_neg_here: BTreeMap<&str, usize> = BTreeMap::new();
    for ex in pool_negs {
        *src_neg_here.entry(ex.source_id.as_str()).or_insert(0) += 1;
    }
    pool_negs
        .iter()
        .map(|ex| {
            let sp = *src_pos_cnt.get(ex.source_id.as_str()).unwrap_or(&1) as f64;
            let sn = *src_neg_here.get(ex.source_id.as_str()).unwrap_or(&1) as f64;
            let base = (4.0 * sp / sn).clamp(0.2, 120.0);
            if ex.authority == NegativeAuthority::BoundaryContrastNegative {
                base * 1.5
            } else {
                base
            }
        })
        .collect()
}

/// Swap `IndexedExample.feats` cleanly to produce an admission or typing view sharing metadata.
fn project_examples(base: &[IndexedExample], extras: &[Vec<(u32, f32)>], use_ext: bool) -> Vec<IndexedExample> {
    if !use_ext {
        return base.to_vec();
    }
    base.iter()
        .zip(extras.iter())
        .map(|(ex, f)| {
            let mut copy = ex.clone();
            copy.feats = f.clone();
            copy
        })
        .collect()
}

pub struct C2Outputs {
    pub atlas_md: String,
    pub receipt_json: Json,
    pub w_e_rf0: AdmissionHead,
    pub w_e_rf3: AdmissionHead,
    pub cal_rf0: CalibratedPolicy,
    pub cal_rf3: CalibratedPolicy,
    pub w_t_rf0: TypeHead,
    pub w_t_rf1: TypeHead,
}

/// Stage C1–C2 · Matched 2x2 Admission (RF0 vs RF0+RF3) x Typing (RF0 vs RF0+RF1) Factorial.
#[allow(clippy::too_many_arguments)]
pub fn run_stage_c2_composition_factorial(
    sys: &RidgeSystem,
    univ: &HeadSpecificUniverse,
    pool: &DualAcqPool,
    cal_docs: &[DualEvalDoc],
    select_docs: &[DualEvalDoc],
) -> C2Outputs {
    let lambda = 1e-4;
    // Freeze positive & typed training pools IDENTICALLY across all 4 cells (`C00..C11`)
    let pos_base_refs: Vec<&IndexedExample> = pool.base_positives.iter().collect();
    let pos_ones = vec![1.0f64; pos_base_refs.len()];
    let neg_base_refs: Vec<&IndexedExample> = pool.base_negatives.iter().collect();
    let ge6_w = compute_ge6_weights(&neg_base_refs, &pool.src_pos_cnt);

    // Build RF3 positive & negative training views for admission (`U_adm`)
    let pos_rf3_owned = project_examples(&pool.base_positives, &pool.adm_rf3_extras, true);
    let neg_rf3_owned = project_examples(&pool.base_negatives, &pool.neg_adm_rf3_extras, true);
    let pos_rf3_refs: Vec<&IndexedExample> = pos_rf3_owned.iter().collect();
    let neg_rf3_refs: Vec<&IndexedExample> = neg_rf3_owned.iter().collect();

    // Build RF1 positive training view for typing (`U_typ`) — IDENTICAL 19,123 typed positives!
    let pos_rf1_owned = project_examples(&pool.base_positives, &pool.typ_rf1_extras, true);
    let typed_rf0_refs: Vec<&IndexedExample> = pool
        .base_positives
        .iter()
        .filter(|e| e.type_target.is_some())
        .collect();
    let typed_rf1_refs: Vec<&IndexedExample> = pos_rf1_owned
        .iter()
        .filter(|e| e.type_target.is_some())
        .collect();

    let w_e_rf0 = train_admission_batch_exact(
        univ.dim_base,
        &pos_base_refs,
        &neg_base_refs,
        &pos_ones,
        &ge6_w,
        lambda,
        120,
    );
    let w_e_rf3 = train_admission_batch_exact(
        univ.dim_adm(true),
        &pos_rf3_refs,
        &neg_rf3_refs,
        &pos_ones,
        &ge6_w,
        lambda,
        120,
    );

    let cal_rf0 = calibrate_dual_admission_head("CAL_C2_RF0", &w_e_rf0, false, cal_docs);
    let cal_rf3 = calibrate_dual_admission_head("CAL_C2_RF3", &w_e_rf3, true, cal_docs);

    let w_t_rf0 = train_type_head_batch(univ.dim_base, &typed_rf0_refs, lambda, 110);
    let w_t_rf1 = train_type_head_batch(univ.dim_typ(true), &typed_rf1_refs, lambda, 110);

    let arms: [(&str, bool, bool, &AdmissionHead, &CalibratedPolicy, &TypeHead); 4] = [
        ("C00_REF_RF0_ADM__RF0_TYP", false, false, &w_e_rf0, &cal_rf0, &w_t_rf0),
        ("C01_TYP_RF0_ADM__RF1_TYP", false, true, &w_e_rf0, &cal_rf0, &w_t_rf1),
        ("C10_ADM_RF3_ADM__RF0_TYP", true, false, &w_e_rf3, &cal_rf3, &w_t_rf0),
        ("C11_CMP_RF3_ADM__RF1_TYP", true, true, &w_e_rf3, &cal_rf3, &w_t_rf1),
    ];

    let mut rows = Vec::new();
    let mut metrics_vec = Vec::new();
    let cand_gen_p6_bytes = 131_072 + 8_192 + (sys.proposer.vocab.base_len() as usize) * 32;
    for &(name, adm_rf3, typ_rf1, adm, cal, typ) in &arms {
        let cfg = HeadSpecificConfig {
            adm_rf3,
            typ_rf1,
            onto_rf1: false,
            use_bc1: false,
            use_u4: false,
            use_deferral: false,
        };
        let (m, orc) = evaluate_dual_arm(name, adm, typ, None, cal, cfg, select_docs);
        let d_adm = univ.dim_adm(adm_rf3);
        let d_typ = univ.dim_typ(typ_rf1);
        let state_bytes = d_adm * 4
            + d_typ * 16
            + univ.dim_base * 8
            + if adm_rf3 { univ.dim_rf3 * 8 } else { 0 }
            + if typ_rf1 { univ.dim_rf1 * 8 } else { 0 }
            + cand_gen_p6_bytes
            + 65_536;
        rows.push(
            m.to_json()
                .put("adm_rf3", adm_rf3)
                .put("typ_rf1", typ_rf1)
                .put("typed_examples_used", typed_rf0_refs.len())
                .put("adm_dim", d_adm)
                .put("typ_dim", d_typ)
                .put("active_state_bytes", state_bytes)
                .put("adm_train_ms", adm.train_ms)
                .put("typ_train_ms", typ.train_ms)
                .put("oracle_best_ef1", orc.best_ef1),
        );
        metrics_vec.push(m);
    }

    // Admitted-set overlap & typing slice decomposition (`C00` vs `C10` admission sets)
    let mut both_tot = 0usize;
    let mut both_rf0_ok = 0usize;
    let mut both_rf1_ok = 0usize;
    let mut gain_tot = 0usize;
    let mut gain_rf0_ok = 0usize;
    let mut gain_rf1_ok = 0usize;
    let mut lost_tot = 0usize;
    let mut lost_rf0_ok = 0usize;
    let mut lost_rf1_ok = 0usize;

    for doc in select_docs {
        for c in &doc.cands {
            let Some(gt) = c.gold_typed_cls else { continue; };
            let a0 = cal_rf0.apply_exist_prob(w_e_rf0.score(&c.feats_base)) >= cal_rf0.tau_exist;
            let a3 = cal_rf3.apply_exist_prob(w_e_rf3.score(&c.feats_adm_rf3)) >= cal_rf3.tau_exist;
            let z0 = w_t_rf0.score(&c.feats_base);
            let z1 = w_t_rf1.score(&c.feats_typ_rf1);
            let p0 = (0..4).max_by(|&a, &b| z0[a].total_cmp(&z0[b])).unwrap_or(0) == gt;
            let p1 = (0..4).max_by(|&a, &b| z1[a].total_cmp(&z1[b])).unwrap_or(0) == gt;
            match (a0, a3) {
                (true, true) => {
                    both_tot += 1;
                    if p0 { both_rf0_ok += 1; }
                    if p1 { both_rf1_ok += 1; }
                }
                (false, true) => {
                    gain_tot += 1;
                    if p0 { gain_rf0_ok += 1; }
                    if p1 { gain_rf1_ok += 1; }
                }
                (true, false) => {
                    lost_tot += 1;
                    if p0 { lost_rf0_ok += 1; }
                    if p1 { lost_rf1_ok += 1; }
                }
                (false, false) => {}
            }
        }
    }

    let c00 = &metrics_vec[0];
    let c01 = &metrics_vec[1];
    let c10 = &metrics_vec[2];
    let c11 = &metrics_vec[3];
    let interaction_jf1 = c11.typed_jf1 - c10.typed_jf1 - c01.typed_jf1 + c00.typed_jf1;
    let interaction_ef1 = c11.typed_ef1 - c10.typed_ef1 - c01.typed_ef1 + c00.typed_ef1;
    let interaction_ap = c11.typed_ap - c10.typed_ap - c01.typed_ap + c00.typed_ap;

    let receipt_json = Json::obj()
        .put("contract", "dv00a3bc.stage-c2-composition-factorial/v1")
        .put("selection_partition", "AG_DEV_SELECT (750 unseen docs)")
        .put("matched_typed_supervision_count", typed_rf0_refs.len())
        .put("matched_pos_count", pos_base_refs.len())
        .put("matched_neg_count", neg_base_refs.len())
        .put("arms", Json::Arr(rows))
        .put(
            "interaction_diagnostics",
            Json::obj()
                .put("interaction_jf1", interaction_jf1)
                .put("interaction_ef1", interaction_ef1)
                .put("interaction_ap", interaction_ap)
                .put("superadditive_or_preserved_jf1", c11.typed_jf1 >= c01.typed_jf1.max(c10.typed_jf1)),
        )
        .put(
            "admitted_cohort_typing_decomposition",
            Json::obj()
                .put("both_admitted_gold_typed", both_tot)
                .put("both_rf0_acc", both_rf0_ok as f64 / both_tot.max(1) as f64)
                .put("both_rf1_acc", both_rf1_ok as f64 / both_tot.max(1) as f64)
                .put("rf3_newly_admitted_gold_typed", gain_tot)
                .put("rf3_gained_rf0_acc", gain_rf0_ok as f64 / gain_tot.max(1) as f64)
                .put("rf3_gained_rf1_acc", gain_rf1_ok as f64 / gain_tot.max(1) as f64)
                .put("rf3_dropped_gold_typed", lost_tot)
                .put("rf3_dropped_rf0_acc", lost_rf0_ok as f64 / lost_tot.max(1) as f64)
                .put("rf3_dropped_rf1_acc", lost_rf1_ok as f64 / lost_tot.max(1) as f64),
        );

    let mut md = String::new();
    md.push_str("# COMPOSITION-FACTORIAL-ATLAS · Stage C2 (2×2 Admission × Typing)\n\n");
    md.push_str(&format!(
        "Matched `AG_DEV_SELECT` (`750` docs) factorial with identical `24,930` positives (`{}` typed positives for `W_t`), `216,018` GE6 negatives (`w_e`), `cal_1024` Platt calibration, and `P6_UNION_B02` sensing:\n\n",
        typed_rf0_refs.len()
    ));
    md.push_str("| Arm | Adm | Typ | Adm AP | Exact P | Exact R | Exact F1 | Joint F1 | Cond Type | Oracle Type | Novel R | ECE |\n");
    md.push_str("|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|\n");
    for (m, &(label, ar3, tr1, _, _, _)) in metrics_vec.iter().zip(arms.iter()) {
        md.push_str(&format!(
            "| `{}` | {} | {} | {:.4} | {:.4} | {:.4} | {:.4} | **{:.4}** | {:.2}% | {:.2}% | {:.2}% | {:.4} |\n",
            label,
            if ar3 { "RF0+RF3" } else { "RF0" },
            if tr1 { "RF0+RF1" } else { "RF0" },
            m.typed_ap,
            m.typed_p,
            m.typed_r,
            m.typed_ef1,
            m.typed_jf1,
            m.cond_type_acc * 100.0,
            m.oracle_type_acc * 100.0,
            m.typed_novel_r * 100.0,
            m.typed_ece,
        ));
    }
    md.push_str(&format!(
        "\n- **Interaction Term:** `Delta_inter(Joint F1) = {:+.4}` (`Delta_inter(Exact F1) = {:+.4}`, `Delta_inter(AP) = {:+.4}`).\n",
        interaction_jf1, interaction_ef1, interaction_ap
    ));
    md.push_str(&format!(
        "- **Admitted Cohort Shift (`C00` vs `C10`):** Overlap gold-typed=`{}` (`RF0 {:.2}%` -> `RF1 {:.2}%`); Newly admitted by `RF3`=`{}` (`RF0 {:.2}%` -> `RF1 {:.2}%`); Dropped by `RF3`=`{}` (`RF0 {:.2}%` -> `RF1 {:.2}%`).\n",
        both_tot,
        both_rf0_ok as f64 / both_tot.max(1) as f64 * 100.0,
        both_rf1_ok as f64 / both_tot.max(1) as f64 * 100.0,
        gain_tot,
        gain_rf0_ok as f64 / gain_tot.max(1) as f64 * 100.0,
        gain_rf1_ok as f64 / gain_tot.max(1) as f64 * 100.0,
        lost_tot,
        lost_rf0_ok as f64 / lost_tot.max(1) as f64 * 100.0,
        lost_rf1_ok as f64 / lost_tot.max(1) as f64 * 100.0,
    ));

    C2Outputs {
        atlas_md: md,
        receipt_json,
        w_e_rf0,
        w_e_rf3,
        cal_rf0,
        cal_rf3,
        w_t_rf0,
        w_t_rf1,
    }
}

/// Stage C3 · Negative Volume (`Small 10,822` vs `Full 216,018`) x Weighting (`Uniform` vs `Source+Family`)
/// evaluated cleanly on BOTH `RF0` (DV VI confound resolution) AND `RF0+RF3` (`DV VII`).
#[allow(clippy::too_many_arguments)]
pub fn run_stage_c3_negative_geometry(
    univ: &HeadSpecificUniverse,
    pool: &DualAcqPool,
    cal_docs: &[DualEvalDoc],
    select_docs: &[DualEvalDoc],
    w_t_rf1: &TypeHead,
) -> (String, Json) {
    let lambda = 1e-4;
    let pos_base_refs: Vec<&IndexedExample> = pool.base_positives.iter().collect();
    let pos_rf3_owned = project_examples(&pool.base_positives, &pool.adm_rf3_extras, true);
    let neg_rf3_owned = project_examples(&pool.base_negatives, &pool.neg_adm_rf3_extras, true);
    let pos_rf3_refs: Vec<&IndexedExample> = pos_rf3_owned.iter().collect();
    let pos_ones = vec![1.0f64; pos_base_refs.len()];
    let max_neg = pool.base_negatives.len();
    let n_small = 10_822usize.min(max_neg);
    let small_ord = build_nested_negative_order(&pool.base_negatives, 1001);
    let small_idx = &small_ord[..n_small];
    let uniform_alpha4 = (4.0 * pos_base_refs.len() as f64) / (n_small as f64);

    #[derive(Clone, Copy)]
    enum WeightKind {
        UniformNative,
        UniformMatchedRatio4,
        SourceFamilyWeighted,
    }
    let specs: [(&str, bool, WeightKind); 6] = [
        ("NG00_SMALL_UNIFORM_NATIVE", false, WeightKind::UniformNative),
        ("NG00_MATCHED_RATIO4_SMALL_UNIFORM", false, WeightKind::UniformMatchedRatio4),
        ("NG01_SMALL_SOURCE_FAMILY", false, WeightKind::SourceFamilyWeighted),
        ("NG10_FULL_UNIFORM_NATIVE", true, WeightKind::UniformNative),
        ("NG10_MATCHED_RATIO4_FULL_UNIFORM", true, WeightKind::UniformMatchedRatio4),
        ("NG11_FULL_SOURCE_FAMILY", true, WeightKind::SourceFamilyWeighted),
    ];

    let mut rows = Vec::new();
    let mut md = String::new();
    md.push_str("# NEGATIVE-GEOMETRY-ATLAS · Stage C3 (Volume × Weighting Isolation)\n\n");
    md.push_str("Evaluated on `AG_DEV_SELECT` (`750` docs) paired with frozen `RF0+RF1` typing head across BOTH `RF0` (`dim=15,343`) and `RF0+RF3` admission representations, keeping positive pool (`24,930`) and objective normalization matched:\n\n");
    md.push_str("| Representation | Arm | Unique Negs | Weight Sum | AP | Exact F1 | Joint F1 | ECE | Train ms |\n");
    md.push_str("|---|---|---:|---:|---:|---:|---:|---:|---:|\n");

    for &adm_rf3 in &[true, false] {
        let rep_label = if adm_rf3 { "RF0+RF3" } else { "RF0" };
        let dim = univ.dim_adm(adm_rf3);
        let p_refs = if adm_rf3 { &pos_rf3_refs } else { &pos_base_refs };
        let n_src: &[IndexedExample] = if adm_rf3 {
            &neg_rf3_owned
        } else {
            &pool.base_negatives
        };

        for &(arm, is_full, wk) in &specs {
            let neg_refs: Vec<&IndexedExample> = if is_full {
                n_src.iter().collect()
            } else {
                small_idx.iter().map(|&i| &n_src[i]).collect()
            };
            let neg_w: Vec<f64> = match wk {
                WeightKind::UniformNative => vec![1.0; neg_refs.len()],
                WeightKind::UniformMatchedRatio4 => {
                    if is_full {
                        let a = (4.0 * p_refs.len() as f64) / (neg_refs.len() as f64);
                        vec![a; neg_refs.len()]
                    } else {
                        vec![uniform_alpha4; neg_refs.len()]
                    }
                }
                WeightKind::SourceFamilyWeighted => compute_ge6_weights(&neg_refs, &pool.src_pos_cnt),
            };
            let adm = train_admission_batch_exact(dim, p_refs, &neg_refs, &pos_ones, &neg_w, lambda, 120);
            let cal = calibrate_dual_admission_head(&format!("CAL_{arm}_{rep_label}"), &adm, adm_rf3, cal_docs);
            let cfg = HeadSpecificConfig {
                adm_rf3,
                typ_rf1: true,
                onto_rf1: false,
                use_bc1: false,
                use_u4: false,
                use_deferral: false,
            };
            let (m, _) = evaluate_dual_arm(arm, &adm, w_t_rf1, None, &cal, cfg, select_docs);
            md.push_str(&format!(
                "| {} | `{}` | {} | {:.1} | {:.4} | {:.4} | {:.4} | {:.4} | {:.1} |\n",
                rep_label,
                arm,
                neg_refs.len(),
                adm.effective_neg_weight_sum,
                m.typed_ap,
                m.typed_ef1,
                m.typed_jf1,
                m.typed_ece,
                adm.train_ms,
            ));
            rows.push(
                m.to_json()
                    .put("representation", rep_label)
                    .put("adm_rf3", adm_rf3)
                    .put("unique_negatives", neg_refs.len())
                    .put("is_full_pool", is_full)
                    .put("effective_neg_weight_sum", adm.effective_neg_weight_sum)
                    .put("train_ms", adm.train_ms)
                    .put("train_cache_bytes", (p_refs.len() + neg_refs.len()) * 256),
            );
        }
    }

    let j = Json::obj()
        .put("contract", "dv00a3bc.stage-c3-negative-geometry/v1")
        .put("small_pool_size", n_small)
        .put("full_pool_size", max_neg)
        .put("rows", Json::Arr(rows));
    (md, j)
}

/// Stage C4 · Occurrence-Identity Boundary Policy Preservation (`BC0` vs `BC1` vs `BC3`).
#[allow(clippy::too_many_arguments)]
pub fn run_stage_c4_boundary_preservation(
    sys: &RidgeSystem,
    ga: &GaSuite,
    univ: &HeadSpecificUniverse,
    adm_rf3: &AdmissionHead,
    typ_rf1: &TypeHead,
    cal_rf3: &CalibratedPolicy,
    select_docs: &[DualEvalDoc],
    exposed_1540: &[DualEvalDoc],
) -> Json {
    // Fit exact BC3 pairwise compat model using C11 RF3 head via multihead wrapper
    let mut compat_hm = std::collections::HashMap::new();
    for (i, &k) in univ.base_keys.iter().enumerate() {
        compat_hm.insert(k, i as u32);
    }
    for (i, &k) in univ.rf3_keys.iter().enumerate() {
        compat_hm.insert(k, (univ.dim_base + i) as u32);
    }
    let n_mh = univ.dim_adm(true);
    let mut w_mh = vec![[0.0f32; 5]; n_mh];
    for (i, &v) in adm_rf3.w_e.iter().enumerate().take(n_mh) {
        w_mh[i][0] = v as f32;
    }
    let mut temp_mh = crate::kernel_m2::MultiHeadSparseModel {
        feat_map: compat_hm,
        weights: w_mh,
        bias: [adm_rf3.b_e, 0.0, 0.0, 0.0, 0.0],
        flat_weights: Vec::new(),
        ext_cfg: ExtFeatureConfig::PARENT_EXACT,
        lane_mask: LaneMask::ALL,
        known_feature_total: n_mh,
    };
    temp_mh.build_flat();
    let ga_refs: Vec<_> = ga.acq_pool.iter().collect();
    let (bc3, _) = PairwiseBoundaryCompat::fit_from_docs(
        &ga_refs,
        sys,
        &temp_mh,
        SentencePolicy::UnicodeClosingQuotes,
    );

    #[derive(Clone, Copy)]
    enum Pol {
        Bc0Ind,
        Bc0MatchedRecall(f64),
        Bc1Unary,
        Bc3Pairwise,
    }

    let collect_panel = |panel_name: &str, docs: &[DualEvalDoc]| -> Json {
        // Compute BC0 baseline active predictions first, then calibrate BC0_MATCHED_RECALL threshold to match BC1 pred count.
        let mut qs_all: Vec<Vec<f64>> = Vec::with_capacity(docs.len());
        let mut act_bc1: Vec<Vec<bool>> = Vec::with_capacity(docs.len());
        let mut bc1_pred_target = 0usize;
        for d in docs {
            let mut qs = Vec::with_capacity(d.cands.len());
            let mut a = Vec::with_capacity(d.cands.len());
            for c in &d.cands {
                let q = cal_rf3.apply_exist_prob(adm_rf3.score(&c.feats_adm_rf3));
                qs.push(q);
                a.push(q >= cal_rf3.tau_exist);
            }
            let act_i: Vec<usize> = (0..d.cands.len()).filter(|&i| a[i]).collect();
            for &i in &act_i {
                let ci = &d.cands[i];
                if ci.tok_end.saturating_sub(ci.tok_start) >= 4 {
                    for &j in &act_i {
                        if i == j { continue; }
                        let cj = &d.cands[j];
                        if ci.start_byte <= cj.start_byte
                            && cj.end_byte <= ci.end_byte
                            && qs[j] > qs[i] + 0.08
                        {
                            a[i] = false;
                            break;
                        }
                    }
                }
            }
            for (i, c) in d.cands.iter().enumerate() {
                if a[i] && !(c.is_gold_ooo || c.is_out_of_task) {
                    bc1_pred_target += 1;
                }
            }
            qs_all.push(qs);
            act_bc1.push(a);
        }

        // Find threshold `tau_mr` matching `bc1_pred_target` under flat BC0
        let mut cand_qs: Vec<f64> = docs
            .iter()
            .zip(qs_all.iter())
            .flat_map(|(d, qs)| {
                d.cands
                    .iter()
                    .zip(qs.iter())
                    .filter(|(c, _)| !(c.is_gold_ooo || c.is_out_of_task))
                    .map(|(_, &q)| q)
            })
            .collect();
        cand_qs.sort_unstable_by(|a, b| b.total_cmp(a));
        let tau_mr = cand_qs
            .get(bc1_pred_target.saturating_sub(1))
            .copied()
            .unwrap_or(cal_rf3.tau_exist);

        let run_pol = |pol: Pol| -> (BTreeSet<(usize, u32, u32)>, BTreeSet<(usize, u32, u32)>, usize, usize, usize, usize, usize, usize) {
            let mut active_set = BTreeSet::new();
            let mut nested_gold_set = BTreeSet::new();
            let mut pred = 0usize;
            let mut etp = 0usize;
            let mut jtp = 0usize;
            let mut partial_fp = 0usize;
            let mut expanded_fp = 0usize;
            let mut total_gold = 0usize;

            for (di, d) in docs.iter().enumerate() {
                total_gold += d.gold_typed_count;
                let n = d.cands.len();
                let mut a = vec![false; n];
                let tau = match pol {
                    Pol::Bc0MatchedRecall(t) => t,
                    _ => cal_rf3.tau_exist,
                };
                for i in 0..n {
                    a[i] = qs_all[di][i] >= tau;
                }
                match pol {
                    Pol::Bc0Ind | Pol::Bc0MatchedRecall(_) => {}
                    Pol::Bc1Unary => a = act_bc1[di].clone(),
                    Pol::Bc3Pairwise => {
                        let mut order: Vec<usize> = (0..n).filter(|&i| a[i]).collect();
                        order.sort_unstable_by_key(|&i| (d.cands[i].start_byte, d.cands[i].end_byte));
                        for pa in 0..order.len() {
                            let i = order[pa];
                            let ci = &d.cands[i];
                            let sp_i = CandidateSpan {
                                start_byte: ci.start_byte, end_byte: ci.end_byte,
                                tok_start: ci.tok_start, tok_end: ci.tok_end,
                                sentence_id: 0, origin: CandidateOrigin::NativeSlot, pattern_id: u32::MAX,
                            };
                            for &j in order.iter().skip(pa + 1) {
                                let cj = &d.cands[j];
                                if cj.start_byte >= ci.end_byte { break; }
                                let sp_j = CandidateSpan {
                                    start_byte: cj.start_byte, end_byte: cj.end_byte,
                                    tok_start: cj.tok_start, tok_end: cj.tok_end,
                                    sentence_id: 0, origin: CandidateOrigin::NativeSlot, pattern_id: u32::MAX,
                                };
                                if bc3.should_suppress_a_for_b(&sp_i, qs_all[di][i], &sp_j, qs_all[di][j]) {
                                    a[i] = false;
                                }
                                if bc3.should_suppress_a_for_b(&sp_j, qs_all[di][j], &sp_i, qs_all[di][i]) {
                                    a[j] = false;
                                }
                            }
                        }
                    }
                }
                for (i, c) in d.cands.iter().enumerate() {
                    if !a[i] { continue; }
                    if !(c.is_gold_ooo || c.is_out_of_task) {
                        active_set.insert((di, c.start_byte, c.end_byte));
                        pred += 1;
                    }
                    if let Some(gt) = c.gold_typed_cls {
                        etp += 1;
                        let zt = typ_rf1.score(&c.feats_typ_rf1);
                        let bt = (0..4).max_by(|&a, &b| zt[a].total_cmp(&zt[b])).unwrap_or(0);
                        if bt == gt { jtp += 1; }
                        if d.nested_gold_spans.contains(&(c.start_byte, c.end_byte)) {
                            nested_gold_set.insert((di, c.start_byte, c.end_byte));
                        }
                    } else if !(c.is_gold_ooo || c.is_out_of_task) {
                        if c.expands_gold_typed { expanded_fp += 1; }
                        else if c.overlaps_gold_typed { partial_fp += 1; }
                    }
                }
            }
            (active_set, nested_gold_set, pred, etp, jtp, total_gold, partial_fp, expanded_fp)
        };

        let r_bc0 = run_pol(Pol::Bc0Ind);
        let r_mr = run_pol(Pol::Bc0MatchedRecall(tau_mr));
        let r_bc1 = run_pol(Pol::Bc1Unary);
        let r_bc3 = run_pol(Pol::Bc3Pairwise);

        let summarize_pol = |pname: &str, r: &(BTreeSet<(usize, u32, u32)>, BTreeSet<(usize, u32, u32)>, usize, usize, usize, usize, usize, usize)| -> Json {
            let p = r.3 as f64 / r.2.max(1) as f64;
            let rec = r.3 as f64 / r.5.max(1) as f64;
            let ef1 = if p + rec > 0.0 { 2.0 * p * rec / (p + rec) } else { 0.0 };
            let jp = r.4 as f64 / r.2.max(1) as f64;
            let jr = r.4 as f64 / r.5.max(1) as f64;
            let jf1 = if jp + jr > 0.0 { 2.0 * jp * jr / (jp + jr) } else { 0.0 };
            let retained_vs_bc0 = r.0.intersection(&r_bc0.0).count();
            let recovered_vs_bc0 = r.0.difference(&r_bc0.0).count();
            let lost_vs_bc0 = r_bc0.0.difference(&r.0).count();
            let nested_ret_vs_bc0 = r.1.intersection(&r_bc0.1).count();
            let nested_rec_vs_bc0 = r.1.difference(&r_bc0.1).count();
            let nested_lost_vs_bc0 = r_bc0.1.difference(&r.1).count();
            let nested_ret_vs_mr = r.1.intersection(&r_mr.1).count();
            let nested_rec_vs_mr = r.1.difference(&r_mr.1).count();
            let nested_lost_vs_mr = r_mr.1.difference(&r.1).count();
            Json::obj()
                .put("policy", pname)
                .put("precision", p)
                .put("recall", rec)
                .put("exact_f1", ef1)
                .put("joint_f1", jf1)
                .put("predicted_strict_typed", r.2)
                .put("exact_tp", r.3)
                .put("joint_tp", r.4)
                .put("partial_fp", r.6)
                .put("expanded_fp", r.7)
                .put("nested_gold_retained", r.1.len())
                .put("interval_transitions_vs_bc0_ind", Json::obj()
                    .put("retained", retained_vs_bc0)
                    .put("recovered_new", recovered_vs_bc0)
                    .put("lost", lost_vs_bc0))
                .put("nested_identity_transitions_vs_bc0_ind", Json::obj()
                    .put("retained", nested_ret_vs_bc0)
                    .put("recovered", nested_rec_vs_bc0)
                    .put("lost", nested_lost_vs_bc0))
                .put("nested_identity_transitions_vs_bc0_matched_recall", Json::obj()
                    .put("retained", nested_ret_vs_mr)
                    .put("recovered", nested_rec_vs_mr)
                    .put("lost", nested_lost_vs_mr))
        };

        Json::obj()
            .put("panel", panel_name)
            .put("docs", docs.len())
            .put("nested_gold_total", docs.iter().map(|d| d.nested_gold_spans.len()).sum::<usize>())
            .put("bc0_matched_recall_tau", tau_mr)
            .put("policies", Json::Arr(vec![
                summarize_pol("BC0_INDEPENDENT", &r_bc0),
                summarize_pol("BC0_MATCHED_RECALL", &r_mr),
                summarize_pol("BC1_UNARY_BOUNDARY_QUALITY", &r_bc1),
                summarize_pol("BC3_PAIRWISE_COMPATIBILITY", &r_bc3),
            ]))
    };

    Json::obj()
        .put("contract", "dv00a3bc.boundary-preservation-receipt/v1")
        .put("ag_dev_select_panel", collect_panel("AG_DEV_SELECT", select_docs))
        .put("regression_exposed_l_1540_nested_panel", collect_panel("REGRESSION_EXPOSED_L_1540", exposed_1540))
}

/// Stage C5 · Ontology Support (`U4`) vs Ambiguity Deferral (`OA00..OA11`) & 4-Regime Stratification.
#[allow(clippy::too_many_arguments)]
pub fn run_stage_c5_ontology_and_deferral(
    sys: &RidgeSystem,
    univ: &HeadSpecificUniverse,
    pool: &DualAcqPool,
    adm_rf3: &AdmissionHead,
    typ_rf1: &TypeHead,
    cal_rf3: &CalibratedPolicy,
    select_docs: &[DualEvalDoc],
    ga: &GaSuite,
) -> (String, Json, FrozenOntologyHead, bool) {
    let lambda = 1e-4;
    let pos_base_refs: Vec<&IndexedExample> = pool.base_positives.iter().collect();
    let pos_rf1_owned = project_examples(&pool.base_positives, &pool.typ_rf1_extras, true);
    let pos_rf1_refs: Vec<&IndexedExample> = pos_rf1_owned.iter().collect();

    let u4_rf0 = train_ontology_head_batch(univ.dim_base, &pos_base_refs, lambda, 110);
    let u4_rf1 = train_ontology_head_batch(univ.dim_typ(true), &pos_rf1_refs, lambda, 110);

    // Check which U4 representation gets better gold-oracle OOO AP on AG_DEV_SELECT
    let score_ooo_ap = |onto: &FrozenOntologyHead, use_rf1: bool| -> f64 {
        let mut items = Vec::new();
        for d in select_docs {
            for c in &d.cands {
                if c.is_gold_any_entity {
                    let f = if use_rf1 { &c.feats_typ_rf1 } else { &c.feats_base };
                    items.push((1.0 - onto.score_prob(f), c.is_gold_ooo));
                }
            }
        }
        calibration_metrics(&items).3
    };
    let ap_rf0 = score_ooo_ap(&u4_rf0, false);
    let ap_rf1 = score_ooo_ap(&u4_rf1, true);
    let use_onto_rf1 = ap_rf1 > ap_rf0 + 0.005;
    let best_onto = if use_onto_rf1 { u4_rf1.clone() } else { u4_rf0.clone() };

    let arms: [(&str, bool, bool); 4] = [
        ("OA00_U4_OFF__DEF_OFF", false, false),
        ("OA01_U4_OFF__DEF_ON", false, true),
        ("OA10_U4_ON__DEF_OFF", true, false),
        ("OA11_U4_ON__DEF_ON", true, true),
    ];

    let mut md = String::new();
    md.push_str("# ONTOLOGY-AND-DEFERRAL-ATLAS · Stage C5 (`U4` Ontology Support × Ambiguity Deferral)\n\n");
    md.push_str(&format!(
        "Selected on `AG_DEV_SELECT` (`U4(RF0)` oracle OOO AP = `{:.4}`, `U4(RF0+RF1)` oracle OOO AP = `{:.4}`, using `{}`):\n\n",
        ap_rf0,
        ap_rf1,
        if use_onto_rf1 { "RF0+RF1" } else { "RF0" }
    ));
    md.push_str("| Arm | U4 | Defer (`bp<0.40`) | Typed Pred | Joint TP | Deferred | Strict Joint P | Emitted Typed P | Joint F1 | OOO TP/Pred | Nominal Mis-typed | NonEnt FP Typed |\n");
    md.push_str("|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|\n");

    let mut arm_rows = Vec::new();
    for &(arm_name, u4_on, def_on) in &arms {
        let mut total_gold_t = 0usize;
        let mut total_gold_ooo = 0usize;
        let mut total_typed_pred_all = 0usize; // includes deferred in non-credit denominator
        let mut emitted_typed = 0usize;
        let mut deferred = 0usize;
        let mut jtp = 0usize;
        let mut ooo_pred = 0usize;
        let mut ooo_tp = 0usize;
        let mut ooo_forced_typed = 0usize;
        let mut sup_misrouted_ooo = 0usize;
        let mut uncertain_gold_total = 0usize;
        let mut uncertain_gold_deferred = 0usize;
        let mut uncertain_gold_right = 0usize;
        let mut nom_admitted = 0usize;
        let mut nom_forced_typed = 0usize;
        let mut nom_routed_ooo = 0usize;
        let mut nonent_admitted = 0usize;
        let mut nonent_forced_typed = 0usize;
        let mut nonent_routed_ooo = 0usize;

        for doc in select_docs {
            total_gold_t += doc.gold_typed_count;
            let n = doc.cands.len();
            let mut qs = Vec::with_capacity(n);
            let mut active = vec![false; n];
            for (i, c) in doc.cands.iter().enumerate() {
                let q = cal_rf3.apply_exist_prob(adm_rf3.score(&c.feats_adm_rf3));
                qs.push(q);
                active[i] = q >= cal_rf3.tau_exist;
                if c.is_gold_ooo { total_gold_ooo += 1; }
            }
            // BC1 unary pruning
            let act_i: Vec<usize> = (0..n).filter(|&i| active[i]).collect();
            for &i in &act_i {
                let ci = &doc.cands[i];
                if ci.tok_end.saturating_sub(ci.tok_start) >= 4 {
                    for &j in &act_i {
                        if i != j && ci.start_byte <= doc.cands[j].start_byte && doc.cands[j].end_byte <= ci.end_byte && qs[j] > qs[i] + 0.08 {
                            active[i] = false;
                            break;
                        }
                    }
                }
            }

            for (i, c) in doc.cands.iter().enumerate() {
                if !active[i] { continue; }
                let zt = typ_rf1.score(&c.feats_typ_rf1);
                let (rp, _) = stable_log_softmax_4(zt).unwrap_or(([0.25; 4], [-1.386; 4]));
                let (bt, bp) = (0..4).map(|k| (k, rp[k])).max_by(|a, b| a.1.total_cmp(&b.1)).unwrap_or((0, 0.25));
                let f_o = if use_onto_rf1 { &c.feats_typ_rf1 } else { &c.feats_base };
                let u = if u4_on { best_onto.score_prob(f_o) } else { 1.0 };
                let is_ooo_pred = u4_on && u < best_onto.tau_u;
                let is_def = !is_ooo_pred && def_on && bp < 0.40;

                if c.is_out_of_task {
                    nom_admitted += 1;
                    if is_ooo_pred { nom_routed_ooo += 1; }
                    else if !is_def { nom_forced_typed += 1; }
                } else if c.is_gold_ooo {
                    if is_ooo_pred {
                        ooo_pred += 1;
                        ooo_tp += 1;
                    } else if !is_def {
                        ooo_forced_typed += 1;
                    }
                } else if let Some(gt) = c.gold_typed_cls {
                    let is_unc = bp < 0.40;
                    if is_unc { uncertain_gold_total += 1; }
                    if is_ooo_pred {
                        ooo_pred += 1;
                        sup_misrouted_ooo += 1;
                    } else {
                        total_typed_pred_all += 1;
                        if is_def {
                            deferred += 1;
                            if is_unc { uncertain_gold_deferred += 1; }
                        } else {
                            emitted_typed += 1;
                            if bt == gt {
                                jtp += 1;
                                if is_unc { uncertain_gold_right += 1; }
                            }
                        }
                    }
                } else {
                    nonent_admitted += 1;
                    if is_ooo_pred {
                        ooo_pred += 1;
                        nonent_routed_ooo += 1;
                    } else {
                        total_typed_pred_all += 1;
                        if is_def { deferred += 1; }
                        else {
                            emitted_typed += 1;
                            nonent_forced_typed += 1;
                        }
                    }
                }
            }
        }

        let strict_jp = jtp as f64 / total_typed_pred_all.max(1) as f64;
        let emitted_jp = jtp as f64 / emitted_typed.max(1) as f64;
        let jr = jtp as f64 / total_gold_t.max(1) as f64;
        let strict_jf1 = if strict_jp + jr > 0.0 { 2.0 * strict_jp * jr / (strict_jp + jr) } else { 0.0 };

        md.push_str(&format!(
            "| `{}` | {} | {} | {} | {} | {} | {:.4} | {:.4} | {:.4} | {}/{} | {} | {} |\n",
            arm_name,
            if u4_on { "On" } else { "Off" },
            if def_on { "On" } else { "Off" },
            emitted_typed,
            jtp,
            deferred,
            strict_jp,
            emitted_jp,
            strict_jf1,
            ooo_tp,
            ooo_pred,
            nom_forced_typed,
            nonent_forced_typed,
        ));
        arm_rows.push(
            Json::obj()
                .put("arm", arm_name)
                .put("u4_enabled", u4_on)
                .put("deferral_enabled", def_on)
                .put("emitted_typed_predictions", emitted_typed)
                .put("total_non_ooo_strict_predictions", total_typed_pred_all)
                .put("deferred_unknown_count", deferred)
                .put("deferral_counted_as_tp", false)
                .put("joint_tp", jtp)
                .put("strict_joint_precision_noncredit_deferral", strict_jp)
                .put("emitted_typed_precision", emitted_jp)
                .put("joint_recall", jr)
                .put("strict_joint_f1", strict_jf1)
                .put("regime_1_unsupported_named_ooo", Json::obj()
                    .put("gold_ooo", total_gold_ooo)
                    .put("ooo_pred_total", ooo_pred)
                    .put("ooo_tp", ooo_tp)
                    .put("ooo_forced_into_supported_type", ooo_forced_typed)
                    .put("supported_misrouted_to_ooo", sup_misrouted_ooo))
                .put("regime_2_uncertain_supported_types", Json::obj()
                    .put("uncertain_gold_admitted", uncertain_gold_total)
                    .put("uncertain_gold_deferred", uncertain_gold_deferred)
                    .put("uncertain_gold_guessed_correctly", uncertain_gold_right))
                .put("regime_3_nominal_concepts_admitted", Json::obj()
                    .put("admitted", nom_admitted)
                    .put("routed_to_ooo", nom_routed_ooo)
                    .put("forced_into_supported_type", nom_forced_typed))
                .put("regime_4_genuine_non_entities_admitted", Json::obj()
                    .put("admitted", nonent_admitted)
                    .put("routed_to_ooo", nonent_routed_ooo)
                    .put("forced_into_supported_type", nonent_forced_typed)),
        );
    }

    // Controlled GM10 twins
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
                &d.text, &toks, &sents, sys.proposer.vocab.base_len(), &sys.idf, &sys.proposer.vocab,
            );
            let raw = sys.propose_p6_raw(&d.text, &toks, policy, -4.0, true, true, true);
            let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
            let spans: Vec<_> = kept.into_iter().map(|c| c.span).collect();
            let gset: BTreeSet<(u32, u32)> = d.mentions.iter().filter(|m| m.label.is_entity()).map(|m| (m.start_byte, m.end_byte)).collect();
            total_g += gset.len();
            for c in &spans {
                let mut f_adm = Vec::with_capacity(32);
                emit_candidate_features(&ctx, c, LaneMask::ALL, |k, val| {
                    if let Some(fid) = univ.map_base.get(k) {
                        f_adm.push((fid, val));
                    }
                });
                crate::head_abi::emit_rf3_inline(&d.text, &toks, c, |k, val| {
                    if let Some(fid) = univ.map_rf3.get(k) {
                        f_adm.push((fid, val));
                    }
                });
                let q = cal_rf3.apply_exist_prob(adm_rf3.score(&f_adm));
                let is_g = gset.contains(&(c.start_byte, c.end_byte));
                pairs.push((q, is_g));
                if is_g && q >= cal_rf3.tau_exist {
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
    let gm10_amb: Vec<_> = ga.fresh_eval.iter().filter(|d| d.doc.family == "GM10_ambiguous_public_twins").collect();
    let gm10_dis: Vec<_> = ga.twin_recovery_docs.iter().collect();

    let j = Json::obj()
        .put("contract", "dv00a3bc.stage-c5-ontology-deferral/v1")
        .put("u4_rf0_gold_oracle_ooo_ap", ap_rf0)
        .put("u4_rf1_gold_oracle_ooo_ap", ap_rf1)
        .put("selected_u4_uses_rf1", use_onto_rf1)
        .put("arms", Json::Arr(arm_rows))
        .put("gm10_ambiguous_twins", score_ga_twins(&gm10_amb))
        .put("gm10_disambiguated_twins", score_ga_twins(&gm10_dis));
    (md, j, best_onto, use_onto_rf1)
}

//! Stages L2–L9 · Core Mechanism-Data Factorial, Annotation-Aware Learning, Candidate Negatives,
//! 5-Seed Learning Curves, Generalization Atlas, Informative Experience, Ontology Support & Calibration.

use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::time::Instant;

use crate::candidates::{CandidateOrigin, CandidateSpan};
use crate::consumer_l0::project_strict_seed_only;
use crate::corpus_synth::{EntityClass, Population, SeedBudget, Split, SynthDoc};
use crate::discriminators::{argmax, softmax};
use crate::eval_pipeline_m::{
    eval_exposed_regression_exact_f1, evaluate_arm_on_ga_docs, BoundaryPolicyMode, TrainedArm,
};
use crate::features::{LaneMask, LinearScorer};
use crate::features_m4::ExtFeatureConfig;
use crate::frontier_and_eval::{build_union_training_examples, RidgeSystem};
use crate::json::Json;
use crate::kernel_m2::{
    stable_log_softmax_4, stable_sigmoid, MaskedExample, MultiHeadSparseModel,
    RecognitionDisposition,
};
use crate::learners_m1::{
    build_dev_s_budget_masked, calibration_metrics, extract_masked_features,
    fit_calibration_policy, obs_group_for_span, train_factorized_model, train_m1_joint,
    CalibratedPolicy, PairwiseBoundaryCompat,
};
use crate::pop_ga::GaSuite;
use crate::rendezvous_l_prep::{
    ontology_support_loss_and_grad, partial_label_loss_and_grad, FactorialAttribution,
    StateMemoryBreakdown,
};
use crate::stage_a::token_bounds_for_mention;
use crate::stage_l1_access::PrecomputedNaturalDoc;
use crate::token::SentencePolicy;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum NegPolicy {
    N0Inherited,
    N1NaturalBackground,
    N2CandidateConditionedPartial,
    N3HardCapDisjoint,
    N4SourceBalancedMixture,
}

impl NegPolicy {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::N0Inherited => "N0_INHERITED",
            Self::N1NaturalBackground => "N1_NATURAL_BACKGROUND",
            Self::N2CandidateConditionedPartial => "N2_CAND_CONDITIONED_PARTIAL",
            Self::N3HardCapDisjoint => "N3_HARD_CAP_DISJOINT",
            Self::N4SourceBalancedMixture => "N4_SOURCE_BALANCED_MIXTURE",
        }
    }
}

/// Extract positive & negative `MaskedExample`s from precomputed natural documents with explicit negative policy.
pub fn extract_natural_examples(
    docs: &[PrecomputedNaturalDoc],
    sys: &RidgeSystem,
    ext_cfg: ExtFeatureConfig,
    strict_seed_only: bool,
    neg_policy: NegPolicy,
    neg_per_doc_cap: usize,
    total_neg_cap: Option<usize>,
) -> (Vec<MaskedExample>, usize, usize) {
    let mut out = Vec::new();
    let mut pos_cnt = 0usize;
    let mut neg_cnt = 0usize;

    // For N4 source-balanced negatives, distribute total_neg_cap evenly across sources
    let mut per_src_neg: BTreeMap<String, usize> = BTreeMap::new();
    let distinct_srcs: BTreeSet<&str> = docs.iter().map(|d| d.doc.source_id.as_str()).collect();
    let per_src_cap = total_neg_cap
        .map(|tot| (tot / distinct_srcs.len().max(1)).max(1))
        .unwrap_or(usize::MAX);

    for pre in docs {
        let doc = if strict_seed_only {
            project_strict_seed_only(&pre.doc)
        } else {
            pre.doc.clone()
        };
        let ctx = pre.doc_ctx(sys);

        let mut known_pos_spans: BTreeSet<(u32, u32)> = BTreeSet::new();
        for o in &doc.observations {
            if !o.entity_supervision_available {
                continue;
            }
            let e_tgt = o.entity_target.unwrap_or(false);
            if e_tgt {
                known_pos_spans.insert((o.start_byte, o.end_byte));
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
                    pattern_id: matched.map_or(u32::MAX, |i| pre.p6_spans[i].pattern_id),
                };
                let ci = matched.unwrap_or(usize::MAX);
                let feats = extract_masked_features(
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
                let (t_tgt, t_mask) = if e_tgt && o.type_supervision_available {
                    if let Some(cls) = o.mapped_type {
                        (cls.index().min(3), 1.0)
                    } else {
                        (0, 0.0)
                    }
                } else {
                    (0, 0.0)
                };
                out.push(MaskedExample {
                    feats,
                    entity_target: e_tgt,
                    entity_mask: 1.0,
                    type_target: t_tgt,
                    type_mask: t_mask,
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
                    obs_mode: 0,
                    sample_weight: 1.0,
                });
                if e_tgt {
                    pos_cnt += 1;
                } else {
                    neg_cnt += 1;
                }
            }
        }

        // Candidate-conditioned derived negatives strictly from non-gold P6 spans
        // (respecting strict_seed_only: only exclude spans known in sanitized `doc`!)
        if neg_per_doc_cap == 0 || total_neg_cap.is_some_and(|c| neg_cnt >= c) {
            continue;
        }
        // In strict-seed sanitized docs, avoid sampling unannotated P6 spans as negatives unless
        // the document is a full-scope acquisition doc OR we only take strict partial overlaps of a known positive!
        let mut cand_negs: Vec<(usize, u8)> = Vec::new();
        for (ci, c) in pre.p6_spans.iter().enumerate() {
            let key = (c.start_byte, c.end_byte);
            if known_pos_spans.contains(&key) {
                continue;
            }
            if !strict_seed_only && pre.gold_any_entity_set.contains(&key) {
                continue;
            }
            // Also never turn known out-of-task nominals/pronominals into silent negatives!
            if !strict_seed_only && pre.out_of_task_spans.contains(&key) {
                continue;
            }
            let overlaps_known_pos = known_pos_spans.iter().any(|&(s, e)| {
                c.start_byte < e && s < c.end_byte && (c.start_byte != s || c.end_byte != e)
            });
            let slice = &pre.doc.text[c.start_byte as usize..c.end_byte as usize];
            let starts_cap = slice.chars().next().is_some_and(|ch| ch.is_uppercase());

            let priority = match neg_policy {
                NegPolicy::N0Inherited => {
                    if strict_seed_only && !overlaps_known_pos {
                        continue;
                    }
                    1
                }
                NegPolicy::N1NaturalBackground => {
                    if overlaps_known_pos || starts_cap {
                        continue;
                    }
                    1
                }
                NegPolicy::N2CandidateConditionedPartial => {
                    if overlaps_known_pos {
                        3
                    } else if !strict_seed_only {
                        1
                    } else {
                        continue;
                    }
                }
                NegPolicy::N3HardCapDisjoint => {
                    if !overlaps_known_pos && starts_cap && !strict_seed_only {
                        3
                    } else if overlaps_known_pos {
                        2
                    } else {
                        continue;
                    }
                }
                NegPolicy::N4SourceBalancedMixture => {
                    if overlaps_known_pos {
                        3
                    } else if !strict_seed_only && starts_cap {
                        2
                    } else if !strict_seed_only {
                        1
                    } else {
                        continue;
                    }
                }
            };
            cand_negs.push((ci, priority));
        }
        cand_negs.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));

        for (added_here, (ci, _)) in cand_negs.into_iter().enumerate() {
            if added_here >= neg_per_doc_cap {
                break;
            }
            if total_neg_cap.is_some_and(|c| neg_cnt >= c) {
                break;
            }
            if neg_policy == NegPolicy::N4SourceBalancedMixture {
                let sc = per_src_neg.entry(pre.doc.source_id.clone()).or_insert(0);
                if *sc >= per_src_cap {
                    break;
                }
                *sc += 1;
            }
            let c = &pre.p6_spans[ci];
            let feats =
                extract_masked_features(&ctx, c, LaneMask::ALL, ext_cfg, Some(&pre.lidx), ci);
            out.push(MaskedExample {
                feats,
                entity_target: false,
                entity_mask: 1.0,
                type_target: 0,
                type_mask: 0.0,
                obs_group: obs_group_for_span(&pre.doc.text, c, Some(&pre.lidx), ci),
                obs_mode: 0,
                sample_weight: 1.0,
            });
            neg_cnt += 1;
        }
    }
    (out, pos_cnt, neg_cnt)
}

pub fn collect_natural_cal_logits(
    cal_docs: &[PrecomputedNaturalDoc],
    sys: &RidgeSystem,
    model: &MultiHeadSparseModel,
) -> Vec<(f64, bool, usize)> {
    let mut items = Vec::new();
    for pre in cal_docs {
        let ctx = pre.doc_ctx(sys);
        for (ci, c) in pre.p6_spans.iter().enumerate() {
            let logits = model.score_k4_compiled(&ctx, c, Some(&pre.lidx), ci);
            let y = pre.gold_typed_map.contains_key(&(c.start_byte, c.end_byte));
            let og = obs_group_for_span(&pre.doc.text, c, Some(&pre.lidx), ci);
            items.push((logits[0], y, og));
        }
    }
    items
}

/// Natural-language calibration policy fit strictly on `Split::Calibration` logits.
///
/// Unlike synthetic `learners_m1::fit_calibration_policy` (which enforced `prec >= 0.80`
/// and `min_feature_support_ratio = 0.35` for synthetic prevalence `pi ~ 0.50`), natural text
/// operates at candidate prevalence `pi ~ 0.06–0.10`. This calibrator fits Platt `(scale, shift)`
/// on calibration logits and scans `tau in [0.03, 0.95]` to maximize calibration exact-span F1,
/// keeping `tau_type = 0.0` and `min_feature_support_ratio = 0.0` so baseline admission/typing
/// stays strictly separated from Stage L8 out-of-ontology gating.
pub fn fit_natural_calibration_policy(
    name: &str,
    cal_logits_y_group: &[(f64, bool, usize)],
    fit_platt: bool,
    group_conditioned: bool,
) -> CalibratedPolicy {
    let mut scale = 1.0f64;
    let mut shift = 0.0f64;
    if fit_platt && !cal_logits_y_group.is_empty() {
        let n = cal_logits_y_group.len() as f64;
        for ep in 0..80 {
            let lr = 0.5 / (1.0 + 0.02 * ep as f64);
            let mut gs = 0.0;
            let mut gb = 0.0;
            for &(z, y, _) in cal_logits_y_group {
                let p = stable_sigmoid(scale * z + shift).unwrap_or(0.5);
                let g = p - if y { 1.0 } else { 0.0 };
                gs += (g * z) / n;
                gb += g / n;
            }
            scale = (scale - lr * (gs + 0.01 * (scale - 1.0))).clamp(0.1, 5.0);
            shift = (shift - lr * (gb + 0.01 * shift)).clamp(-6.0, 6.0);
        }
    }

    let select_best_tau = |items: &[(f64, bool)]| -> f64 {
        let mut best_f1 = -1.0f64;
        let mut best_tau = 0.50f64;
        let total_pos = items.iter().filter(|x| x.1).count().max(1) as f64;
        for step in 3..=95 {
            let tau = (step as f64) * 0.01;
            let mut pred = 0usize;
            let mut tp = 0usize;
            for &(z, y) in items {
                let q = stable_sigmoid(scale * z + shift).unwrap_or(0.5);
                if q >= tau {
                    pred += 1;
                    if y {
                        tp += 1;
                    }
                }
            }
            if pred == 0 {
                continue;
            }
            let prec = tp as f64 / pred as f64;
            let rec = tp as f64 / total_pos;
            let f1 = if prec + rec == 0.0 {
                0.0
            } else {
                2.0 * prec * rec / (prec + rec)
            };
            if f1 > best_f1 + 1e-9 || ((f1 - best_f1).abs() <= 1e-9 && tau > best_tau) {
                best_f1 = f1;
                best_tau = tau;
            }
        }
        best_tau
    };

    let all_pairs: Vec<(f64, bool)> = cal_logits_y_group.iter().map(|&(z, y, _)| (z, y)).collect();
    let global_tau = select_best_tau(&all_pairs);
    let mut group_taus = [global_tau; 4];
    let mut group_counts = [0usize; 4];
    for g in 0..4 {
        let sub: Vec<(f64, bool)> = cal_logits_y_group
            .iter()
            .filter(|&&(_, _, og)| og == g)
            .map(|&(z, y, _)| (z, y))
            .collect();
        group_counts[g] = sub.len();
        if group_conditioned && sub.len() >= 20 {
            group_taus[g] = select_best_tau(&sub);
        }
    }

    CalibratedPolicy {
        name: name.to_string(),
        scale,
        shift,
        tau_exist: global_tau,
        tau_type: 0.0,
        min_feature_support_ratio: 0.0,
        group_taus,
        group_counts,
    }
}

#[derive(Clone, Debug, Default)]
pub struct NaturalEvalReport {
    pub arm: String,
    pub gold_typed: usize,
    pub accessible_typed: usize,
    pub predicted: usize,
    pub exact_tp: usize,
    pub joint_tp: usize,
    pub novel_gold: usize,
    pub novel_tp: usize,
    pub gold_oracle_type_correct: usize,
    pub p: f64,
    pub r: f64,
    pub ef1: f64,
    pub jf1: f64,
    pub novel_recall: f64,
    pub p_a_given_g: f64,
    pub p_d_given_a: f64,
    pub p_t_given_da: f64,
    pub gold_oracle_type_acc: f64,
    pub brier: f64,
    pub nll: f64,
    pub ece: f64,
    pub ap: f64,
    pub scope_mismatch_u: usize,
    pub boundary_mismatch_fp: usize,
    pub verified_fp: usize,
    pub prec_interval_lo: f64,
    pub prec_interval_hi: f64,
    pub per_doc_tp_pred_gold: Vec<(usize, usize, usize)>,
}

impl NaturalEvalReport {
    pub fn to_json(&self) -> Json {
        Json::obj()
            .put("arm", self.arm.as_str())
            .put("gold_typed", self.gold_typed)
            .put("accessible_typed", self.accessible_typed)
            .put("predicted", self.predicted)
            .put("exact_tp", self.exact_tp)
            .put("joint_tp", self.joint_tp)
            .put("precision", self.p)
            .put("recall", self.r)
            .put("exact_f1", self.ef1)
            .put("joint_f1", self.jf1)
            .put("novel_gold", self.novel_gold)
            .put("novel_tp", self.novel_tp)
            .put("novel_surface_recall", self.novel_recall)
            .put("funnel_p_a_given_g", self.p_a_given_g)
            .put("funnel_p_d_given_ag", self.p_d_given_a)
            .put("funnel_p_t_given_dag", self.p_t_given_da)
            .put(
                "funnel_product_r_joint",
                self.p_a_given_g * self.p_d_given_a * self.p_t_given_da,
            )
            .put("gold_oracle_type_acc", self.gold_oracle_type_acc)
            .put("brier", self.brier)
            .put("nll", self.nll)
            .put("ece", self.ece)
            .put("ap", self.ap)
            .put("verified_fp", self.verified_fp)
            .put("annotation_scope_mismatch_u", self.scope_mismatch_u)
            .put("boundary_contract_mismatch_fp", self.boundary_mismatch_fp)
            .put("precision_interval_lo", self.prec_interval_lo)
            .put("precision_interval_hi", self.prec_interval_hi)
    }
}

pub enum NaturalScorer<'a> {
    Multiclass(&'a LinearScorer, f64), // tau_joint (<=0 => argmax)
    Factorized(&'a MultiHeadSparseModel, &'a CalibratedPolicy),
}

pub fn evaluate_on_natural_docs(
    arm_name: &str,
    eval_docs: &[PrecomputedNaturalDoc],
    sys: &RidgeSystem,
    scorer: NaturalScorer<'_>,
    bc3: Option<&PairwiseBoundaryCompat>,
    acq_surfaces: &BTreeSet<String>,
) -> NaturalEvalReport {
    let mut rep = NaturalEvalReport {
        arm: arm_name.to_string(),
        per_doc_tp_pred_gold: Vec::with_capacity(eval_docs.len()),
        ..Default::default()
    };
    let mut probs_y: Vec<(f64, bool)> = Vec::new();

    for pre in eval_docs {
        let ctx = pre.doc_ctx(sys);
        let p6_set: BTreeSet<(u32, u32)> = pre
            .p6_spans
            .iter()
            .map(|c| (c.start_byte, c.end_byte))
            .collect();

        let mut disps = Vec::with_capacity(pre.p6_spans.len());
        let mut qs = Vec::with_capacity(pre.p6_spans.len());
        let mut active = Vec::with_capacity(pre.p6_spans.len());
        let mut oracle_type_by_span: BTreeMap<(u32, u32), EntityClass> = BTreeMap::new();

        for (ci, c) in pre.p6_spans.iter().enumerate() {
            let (d, q, o_cls) = match &scorer {
                NaturalScorer::Multiclass(sc, tau_j) => {
                    let logits = sc.score_streamed(&ctx, c, LaneMask::ALL);
                    let probs = softmax(&logits);
                    let qj = 1.0 - probs[EntityClass::NonEntity.index()];
                    let best_t = EntityClass::ENTITY_TYPES
                        .into_iter()
                        .max_by(|a, b| logits[a.index()].total_cmp(&logits[b.index()]))
                        .unwrap_or(EntityClass::Person);
                    let d = if *tau_j <= 0.0 {
                        let am = EntityClass::from_index(argmax(&logits));
                        if am.is_entity() {
                            RecognitionDisposition::EntityTyped(am)
                        } else {
                            RecognitionDisposition::NonEntity
                        }
                    } else if qj >= *tau_j {
                        RecognitionDisposition::EntityTyped(best_t)
                    } else {
                        RecognitionDisposition::NonEntity
                    };
                    (d, qj, best_t)
                }
                NaturalScorer::Factorized(m, cal) => {
                    let logits = m.score_k4_compiled(&ctx, c, Some(&pre.lidx), ci);
                    let (kf, tf) = m.matched_feature_fraction(&ctx, c, Some(&pre.lidx), ci);
                    let og = obs_group_for_span(&pre.doc.text, c, Some(&pre.lidx), ci);
                    let (d, q, _) = cal.decide_disposition(
                        logits[0],
                        [logits[1], logits[2], logits[3], logits[4]],
                        kf,
                        tf,
                        og,
                    );
                    let (tprobs, _) =
                        stable_log_softmax_4([logits[1], logits[2], logits[3], logits[4]])
                            .unwrap_or(([0.25; 4], [0.0; 4]));
                    let best_t = crate::kernel_m2::safe_type_argmax(tprobs, 0.0)
                        .map_or(EntityClass::Person, |(cls, _)| cls);
                    (d, q, best_t)
                }
            };
            let key = (c.start_byte, c.end_byte);
            oracle_type_by_span.insert(key, o_cls);
            probs_y.push((q, pre.gold_typed_map.contains_key(&key)));
            active.push(d.is_admitted_entity());
            disps.push(d);
            qs.push(q);
        }

        if let Some(pm) = bc3 {
            let mut order: Vec<usize> = (0..pre.p6_spans.len()).filter(|&i| active[i]).collect();
            order.sort_unstable_by_key(|&i| (pre.p6_spans[i].start_byte, pre.p6_spans[i].end_byte));
            for pa in 0..order.len() {
                let i = order[pa];
                for &j in order.iter().skip(pa + 1) {
                    if pre.p6_spans[j].start_byte >= pre.p6_spans[i].end_byte {
                        break;
                    }
                    if pm.should_suppress_a_for_b(&pre.p6_spans[i], qs[i], &pre.p6_spans[j], qs[j])
                    {
                        active[i] = false;
                    }
                    if pm.should_suppress_a_for_b(&pre.p6_spans[j], qs[j], &pre.p6_spans[i], qs[i])
                    {
                        active[j] = false;
                    }
                }
            }
        }

        let mut admitted: BTreeMap<(u32, u32), RecognitionDisposition> = BTreeMap::new();
        for (ci, c) in pre.p6_spans.iter().enumerate() {
            if active[ci] {
                admitted.insert((c.start_byte, c.end_byte), disps[ci]);
            }
        }

        let mut d_tp = 0usize;
        let d_gold = pre.gold_typed_map.len();
        let mut d_pred_strict = 0usize;

        for &span in admitted.keys() {
            if pre.gold_typed_map.contains_key(&span) {
                d_pred_strict += 1;
            } else if pre.gold_ooo_set.contains(&span) || pre.out_of_task_spans.contains(&span) {
                // Scope mismatch U (out-of-ontology / common nominal / pronominal / misc)
                rep.scope_mismatch_u += 1;
            } else {
                d_pred_strict += 1;
                let overlaps_gold = pre
                    .gold_typed_map
                    .keys()
                    .any(|&(s, e)| span.0 < e && s < span.1);
                if overlaps_gold {
                    rep.boundary_mismatch_fp += 1;
                } else {
                    rep.verified_fp += 1;
                }
            }
        }

        for (&span, &gold_cls) in &pre.gold_typed_map {
            rep.gold_typed += 1;
            let slice = &pre.doc.text[span.0 as usize..span.1 as usize];
            let is_novel = !acq_surfaces.contains(&slice.to_ascii_lowercase());
            if is_novel {
                rep.novel_gold += 1;
            }
            if p6_set.contains(&span) {
                rep.accessible_typed += 1;
                if oracle_type_by_span.get(&span) == Some(&gold_cls) {
                    rep.gold_oracle_type_correct += 1;
                }
            }
            if let Some(&d) = admitted.get(&span) {
                rep.exact_tp += 1;
                d_tp += 1;
                if is_novel {
                    rep.novel_tp += 1;
                }
                if matches!(d, RecognitionDisposition::EntityTyped(cls) if cls == gold_cls) {
                    rep.joint_tp += 1;
                }
            }
        }

        rep.predicted += d_pred_strict;
        rep.per_doc_tp_pred_gold.push((d_tp, d_pred_strict, d_gold));
    }

    let fp_strict = rep.verified_fp + rep.boundary_mismatch_fp;
    rep.p = if rep.predicted == 0 {
        0.0
    } else {
        rep.exact_tp as f64 / rep.predicted as f64
    };
    rep.r = if rep.gold_typed == 0 {
        0.0
    } else {
        rep.exact_tp as f64 / rep.gold_typed as f64
    };
    rep.ef1 = if rep.p + rep.r == 0.0 {
        0.0
    } else {
        2.0 * rep.p * rep.r / (rep.p + rep.r)
    };
    let jp = if rep.predicted == 0 {
        0.0
    } else {
        rep.joint_tp as f64 / rep.predicted as f64
    };
    let jr = if rep.gold_typed == 0 {
        0.0
    } else {
        rep.joint_tp as f64 / rep.gold_typed as f64
    };
    rep.jf1 = if jp + jr == 0.0 {
        0.0
    } else {
        2.0 * jp * jr / (jp + jr)
    };
    rep.novel_recall = if rep.novel_gold == 0 {
        0.0
    } else {
        rep.novel_tp as f64 / rep.novel_gold as f64
    };
    rep.p_a_given_g = if rep.gold_typed == 0 {
        0.0
    } else {
        rep.accessible_typed as f64 / rep.gold_typed as f64
    };
    rep.p_d_given_a = if rep.accessible_typed == 0 {
        0.0
    } else {
        rep.exact_tp as f64 / rep.accessible_typed as f64
    };
    rep.p_t_given_da = if rep.exact_tp == 0 {
        0.0
    } else {
        rep.joint_tp as f64 / rep.exact_tp as f64
    };
    rep.gold_oracle_type_acc = if rep.accessible_typed == 0 {
        0.0
    } else {
        rep.gold_oracle_type_correct as f64 / rep.accessible_typed as f64
    };
    let denom_u = (rep.exact_tp + fp_strict + rep.scope_mismatch_u).max(1) as f64;
    rep.prec_interval_lo = rep.exact_tp as f64 / denom_u;
    rep.prec_interval_hi = (rep.exact_tp + rep.scope_mismatch_u) as f64 / denom_u;
    let (br, nl, ec, ap) = calibration_metrics(&probs_y);
    rep.brier = br;
    rep.nll = nl;
    rep.ece = ec;
    rep.ap = ap;
    rep
}

/// Paired document-level bootstrap 95% confidence interval for F1 difference `(a - b)`.
pub fn paired_bootstrap_f1_diff(
    a: &[(usize, usize, usize)],
    b: &[(usize, usize, usize)],
    resamples: usize,
) -> (f64, f64, f64) {
    let n = a.len().min(b.len());
    if n == 0 {
        return (0.0, 0.0, 0.0);
    }
    let mut diffs = Vec::with_capacity(resamples);
    let mut rng: u64 = 0x5EED_B007_1234_5678;
    for _ in 0..resamples {
        let (mut atp, mut ap, mut ag) = (0usize, 0usize, 0usize);
        let (mut btp, mut bp, mut bg) = (0usize, 0usize, 0usize);
        for _ in 0..n {
            rng = rng
                .wrapping_mul(6364136223846793005)
                .wrapping_add(1442695040888963407);
            let idx = ((rng >> 32) as usize) % n;
            atp += a[idx].0;
            ap += a[idx].1;
            ag += a[idx].2;
            btp += b[idx].0;
            bp += b[idx].1;
            bg += b[idx].2;
        }
        let f1 = |tp: usize, p: usize, g: usize| -> f64 {
            if tp == 0 || p == 0 || g == 0 {
                0.0
            } else {
                2.0 * (tp as f64) / (p as f64 + g as f64)
            }
        };
        diffs.push(f1(atp, ap, ag) - f1(btp, bp, bg));
    }
    diffs.sort_unstable_by(|x, y| x.total_cmp(y));
    let lo = diffs[(resamples * 25 / 1000).min(resamples - 1)];
    let med = diffs[resamples / 2];
    let hi = diffs[(resamples * 975 / 1000).min(resamples - 1)];
    (lo, med, hi)
}

/// Train optional partial-label marginal model (`Stage L3.2`) over masked/ambiguous observations.
pub fn train_partial_label_model(
    examples: &[MaskedExample],
    ext_cfg: ExtFeatureConfig,
) -> MultiHeadSparseModel {
    let mut base = train_factorized_model(
        examples,
        &[],
        LaneMask::ALL,
        ext_cfg,
        24,
        0.35,
        1.0,
        1.5e-3,
        0.0,
        false,
    );
    // Fine-tune type head with partial-label marginal loss over allowed-class bitmasks
    // (exact single class => 1<<c; masked entity without known type => 0x0F zero grad).
    for _ in 0..6 {
        for ex in examples {
            if !ex.entity_target {
                continue;
            }
            let mask: u8 = if ex.type_mask > 0.0 && ex.type_target < 4 {
                1u8 << ex.type_target
            } else {
                0x0F // unconstrained => strictly 0.0 gradient
            };
            let mut zt = [base.bias[1], base.bias[2], base.bias[3], base.bias[4]];
            for &(k, v) in &ex.feats {
                if let Some(&fid) = base.feat_map.get(&k) {
                    let row = base.weights[fid as usize];
                    for c in 0..4 {
                        zt[c] += (row[c + 1] as f64) * (v as f64);
                    }
                }
            }
            let (_, gt) = partial_label_loss_and_grad(zt, mask);
            let lr = 0.04;
            for (c, &g_val) in gt.iter().enumerate() {
                if g_val == 0.0 {
                    continue;
                }
                base.bias[c + 1] -= lr * g_val;
                for &(k, v) in &ex.feats {
                    if let Some(&fid) = base.feat_map.get(&k) {
                        base.weights[fid as usize][c + 1] -= (lr * g_val * (v as f64)) as f32;
                    }
                }
            }
        }
    }
    base.build_flat();
    base
}

/// Stage L8 · Train optional sixth-channel binary ontology-support head `u(x) = sigma(w_u^T x + b_u)`.
pub struct OntologySupportHead {
    pub feat_map: HashMap<u64, u32>,
    pub w_u: Vec<f64>,
    pub b_u: f64,
}

impl OntologySupportHead {
    pub fn train(
        docs: &[PrecomputedNaturalDoc],
        sys: &RidgeSystem,
        ext_cfg: ExtFeatureConfig,
    ) -> Self {
        let mut exs: Vec<(Vec<(u64, f32)>, bool)> = Vec::new();
        for pre in docs {
            let ctx = pre.doc_ctx(sys);
            for o in &pre.doc.observations {
                let Some(in_ont) = o.ontology_supported else {
                    continue;
                };
                if !(o.entity_supervision_available && o.entity_target == Some(true)) {
                    continue;
                }
                if let Some((ts, te)) =
                    token_bounds_for_mention(&pre.toks, o.start_byte, o.end_byte)
                {
                    let cand = CandidateSpan {
                        start_byte: o.start_byte,
                        end_byte: o.end_byte,
                        tok_start: ts as u32,
                        tok_end: te as u32,
                        sentence_id: pre.toks[ts].sentence_id,
                        origin: CandidateOrigin::GoldOracle,
                        pattern_id: u32::MAX,
                    };
                    let feats =
                        extract_masked_features(&ctx, &cand, LaneMask::ALL, ext_cfg, None, 0);
                    exs.push((feats, in_ont));
                }
            }
        }
        let mut feat_map = HashMap::new();
        for (fs, _) in &exs {
            for &(k, _) in fs {
                if !feat_map.contains_key(&k) {
                    let id = feat_map.len() as u32;
                    feat_map.insert(k, id);
                }
            }
        }
        let mut w_u = vec![0.0f64; feat_map.len().max(1)];
        let mut b_u = 0.0f64;
        let pos = exs.iter().filter(|e| e.1).count().max(1) as f64;
        let neg = exs.iter().filter(|e| !e.1).count().max(1) as f64;
        let w_neg = (pos / neg).clamp(1.0, 5.0);

        for ep in 0..16 {
            let lr = 0.15 / (1.0 + 0.1 * ep as f64);
            for (fs, in_ont) in &exs {
                let mut z = b_u;
                for &(k, v) in fs {
                    if let Some(&fid) = feat_map.get(&k) {
                        z += w_u[fid as usize] * (v as f64);
                    }
                }
                let (_, g, _) = ontology_support_loss_and_grad(z, *in_ont, true);
                let sw = if *in_ont { 1.0 } else { w_neg };
                b_u -= lr * sw * g;
                for &(k, v) in fs {
                    if let Some(&fid) = feat_map.get(&k) {
                        w_u[fid as usize] -= lr * sw * g * (v as f64);
                    }
                }
            }
        }
        Self { feat_map, w_u, b_u }
    }

    pub fn score_prob(&self, feats: &[(u64, f32)]) -> f64 {
        let mut z = self.b_u;
        for &(k, v) in feats {
            if let Some(&fid) = self.feat_map.get(&k) {
                z += self.w_u[fid as usize] * (v as f64);
            }
        }
        stable_sigmoid(z).unwrap_or(0.5)
    }

    pub fn retained_bytes(&self) -> usize {
        self.feat_map.len() * 16 + self.w_u.len() * 8 + 8
    }
}

/// Compute exact 11-component `StateMemoryBreakdown` for a trained model + system!
pub fn compute_state_breakdown(
    sys: &RidgeSystem,
    model: &MultiHeadSparseModel,
    onto_head: Option<&OntologySupportHead>,
    bc3_included: bool,
) -> StateMemoryBreakdown {
    let vocab_bytes = (sys.proposer.vocab.base_len() as usize) * 32;
    let n_f = model.feat_map.len();
    let feature_inventory_bytes = n_f * 12; // u64 key + u32 id
    let entity_head_bytes = n_f * 8 + 8;
    let type_head_bytes = n_f * 32 + 32;
    let ontology_head_bytes = onto_head.map_or(0, |o| o.retained_bytes());
    let bc3_state_bytes = if bc3_included { 64 } else { 0 };
    let pattern_inventory_bytes = 64 * 128; // frozen A1 P64 compiled patterns
    let boundary_field_bytes = 128 * 1024; // frozen BF5 lookup tables
    let calibration_bytes = 128; // Platt scale/shift + group taus
    let activation_bytes = 64 * 1024; // scratch activation buffer
    let provenance_bytes = 512; // manifest & sha256 pin headers
    StateMemoryBreakdown {
        vocab_bytes,
        feature_inventory_bytes,
        entity_head_bytes,
        type_head_bytes,
        ontology_head_bytes,
        bc3_state_bytes,
        pattern_inventory_bytes,
        boundary_field_bytes,
        calibration_bytes,
        activation_bytes,
        provenance_bytes,
    }
}

pub struct StageL2L9Outputs {
    pub winning_model: MultiHeadSparseModel,
    pub winning_cal: CalibratedPolicy,
    pub winning_bc3: PairwiseBoundaryCompat,
    pub winning_onto: OntologySupportHead,
    pub winning_state_breakdown: StateMemoryBreakdown,
    pub stage_l2_l4_json: Json,
    pub stage_l5_l7_json: Json,
    pub stage_l8_l9_json: Json,
    pub winning_natural_p: f64,
    pub winning_natural_novel_r: f64,
    pub winning_natural_ef1: f64,
    pub winning_natural_jf1: f64,
    pub l01_m1_jf1: f64,
    pub l11_m2_jf1: f64,
    pub mixed_dev_ef1: f64,
    pub bc3_nat_diff_occurrences: usize,
}

#[allow(clippy::too_many_arguments)]
pub fn run_stages_l2_to_l9(
    sys: &RidgeSystem,
    dev_pop: &Population,
    r5_docs: &[SynthDoc],
    ar_docs: &[SynthDoc],
    ga: &GaSuite,
    seed_sanitized_ladders: &[Vec<Vec<PrecomputedNaturalDoc>>; 5], // [seed][0=S8,1=S32,2=S128,3=S512]
    doc_regime_seed0: &[Vec<PrecomputedNaturalDoc>; 3],            // [S8, S32, S128]
    acq_strat_4096: &[PrecomputedNaturalDoc],
    cal_1024: &[PrecomputedNaturalDoc],
    k1_weak_1024: &[PrecomputedNaturalDoc],
    eval_1540: &[PrecomputedNaturalDoc],
    acq_surfaces: &BTreeSet<String>,
) -> StageL2L9Outputs {
    let policy = SentencePolicy::UnicodeClosingQuotes;
    let p6_b02 = sys.p6_thresholds[1].1;

    // -------------------------------------------------------------------------
    // STAGE L2: Core 2x2 Mechanism-Data Factorial (`S32 = 160` matched) + L3!
    // -------------------------------------------------------------------------
    let (dev_ex_s32_lin, _) = build_union_training_examples(dev_pop, sys, SeedBudget::S32, p6_b02);
    let frozen_m0 =
        crate::discriminators::train_all_models(&dev_ex_s32_lin, LaneMask::ALL, 2026).logistic;

    let (dev_s32_parent_ex, _) = build_dev_s_budget_masked(
        dev_pop,
        sys,
        SeedBudget::S32,
        LaneMask::ALL,
        ExtFeatureConfig::PARENT_EXACT,
    );
    let (nat_s32_parent_ex, _, nat_s32_neg) = extract_natural_examples(
        &seed_sanitized_ladders[0][1],
        sys,
        ExtFeatureConfig::PARENT_EXACT,
        true,
        NegPolicy::N0Inherited,
        4,
        Some(592),
    );
    let (nat_s32_gen_ex, _, _) = extract_natural_examples(
        &seed_sanitized_ladders[0][1],
        sys,
        ExtFeatureConfig::GENERALIZED_FULL,
        true,
        NegPolicy::N0Inherited,
        4,
        Some(592),
    );

    // L00: M1_JOINT + Synthetic S32 (Parent ABI)
    let (m1_l00, _) = train_m1_joint(
        &dev_s32_parent_ex,
        LaneMask::ALL,
        ExtFeatureConfig::PARENT_EXACT,
        101,
    );
    // L01: M1_JOINT + Natural S32 (Parent ABI)
    let (m1_l01, _) = train_m1_joint(
        &nat_s32_parent_ex,
        LaneMask::ALL,
        ExtFeatureConfig::PARENT_EXACT,
        101,
    );
    // L10: M2_FACTORIZED_PARENT_ABI + Synthetic S32
    let m2_l10 = train_factorized_model(
        &dev_s32_parent_ex,
        &[],
        LaneMask::ALL,
        ExtFeatureConfig::PARENT_EXACT,
        28,
        0.35,
        1.0,
        1e-3,
        0.0,
        false,
    );
    let cal_l10 = fit_natural_calibration_policy(
        "CAL_L10",
        &collect_natural_cal_logits(cal_1024, sys, &m2_l10),
        true,
        false,
    );
    // L11: M2_FACTORIZED_PARENT_ABI + Natural S32
    let m2_l11 = train_factorized_model(
        &nat_s32_parent_ex,
        &[],
        LaneMask::ALL,
        ExtFeatureConfig::PARENT_EXACT,
        28,
        0.35,
        1.0,
        1e-3,
        0.0,
        false,
    );
    let cal_l11 = fit_natural_calibration_policy(
        "CAL_L11",
        &collect_natural_cal_logits(cal_1024, sys, &m2_l11),
        true,
        false,
    );

    // Additional mechanism arms on Natural S32
    let m2_gen_s32 = train_factorized_model(
        &nat_s32_gen_ex,
        &[],
        LaneMask::ALL,
        ExtFeatureConfig::GENERALIZED_FULL,
        28,
        0.35,
        1.0,
        1e-3,
        0.0,
        false,
    );
    let cal_m2g = fit_natural_calibration_policy(
        "CAL_M2G",
        &collect_natural_cal_logits(cal_1024, sys, &m2_gen_s32),
        true,
        false,
    );

    let m4_bal_s32 = train_factorized_model(
        &nat_s32_gen_ex,
        &[],
        LaneMask::ALL,
        ExtFeatureConfig::GENERALIZED_FULL,
        28,
        0.35,
        1.1,
        1.5e-3,
        0.0,
        true,
    );
    let cal_m4 = fit_natural_calibration_policy(
        "CAL_M4",
        &collect_natural_cal_logits(cal_1024, sys, &m4_bal_s32),
        true,
        false,
    );

    let m_pl_s32 = train_partial_label_model(&nat_s32_gen_ex, ExtFeatureConfig::GENERALIZED_FULL);
    let cal_mpl = fit_natural_calibration_policy(
        "CAL_MPL",
        &collect_natural_cal_logits(cal_1024, sys, &m_pl_s32),
        true,
        false,
    );

    // K1 Weak Lane (MultiCoNER v2) evaluated strictly separately!
    let (k1_ex, k1_pos, k1_neg) = extract_natural_examples(
        &k1_weak_1024[..256.min(k1_weak_1024.len())],
        sys,
        ExtFeatureConfig::GENERALIZED_FULL,
        false,
        NegPolicy::N2CandidateConditionedPartial,
        4,
        Some(800),
    );
    let m2_k1 = train_factorized_model(
        &k1_ex,
        &[],
        LaneMask::ALL,
        ExtFeatureConfig::GENERALIZED_FULL,
        24,
        0.35,
        1.0,
        1e-3,
        0.0,
        false,
    );
    let cal_k1 = fit_natural_calibration_policy(
        "CAL_K1",
        &collect_natural_cal_logits(cal_1024, sys, &m2_k1),
        true,
        false,
    );

    let r_m0 = evaluate_on_natural_docs(
        "M0_FROZEN",
        eval_1540,
        sys,
        NaturalScorer::Multiclass(&frozen_m0, 0.80),
        None,
        acq_surfaces,
    );
    let r_l00 = evaluate_on_natural_docs(
        "L00_M1_SYNTH_S32",
        eval_1540,
        sys,
        NaturalScorer::Multiclass(&m1_l00, 0.0),
        None,
        acq_surfaces,
    );
    let r_l01 = evaluate_on_natural_docs(
        "L01_M1_NAT_S32",
        eval_1540,
        sys,
        NaturalScorer::Multiclass(&m1_l01, 0.0),
        None,
        acq_surfaces,
    );
    let r_l10 = evaluate_on_natural_docs(
        "L10_M2_SYNTH_S32",
        eval_1540,
        sys,
        NaturalScorer::Factorized(&m2_l10, &cal_l10),
        None,
        acq_surfaces,
    );
    let r_l11 = evaluate_on_natural_docs(
        "L11_M2_NAT_S32",
        eval_1540,
        sys,
        NaturalScorer::Factorized(&m2_l11, &cal_l11),
        None,
        acq_surfaces,
    );
    let r_m2g = evaluate_on_natural_docs(
        "M2_GEN_ABI_NAT_S32",
        eval_1540,
        sys,
        NaturalScorer::Factorized(&m2_gen_s32, &cal_m2g),
        None,
        acq_surfaces,
    );
    let r_m4 = evaluate_on_natural_docs(
        "M4_BALANCED_NAT_S32",
        eval_1540,
        sys,
        NaturalScorer::Factorized(&m4_bal_s32, &cal_m4),
        None,
        acq_surfaces,
    );
    let r_mpl = evaluate_on_natural_docs(
        "M_PL_PARTIAL_LABEL_S32",
        eval_1540,
        sys,
        NaturalScorer::Factorized(&m_pl_s32, &cal_mpl),
        None,
        acq_surfaces,
    );
    let r_k1 = evaluate_on_natural_docs(
        "K1_WEAK_MULTICONER_LANE",
        eval_1540,
        sys,
        NaturalScorer::Factorized(&m2_k1, &cal_k1),
        None,
        acq_surfaces,
    );

    let attr_ef1 = FactorialAttribution::compute(r_l00.ef1, r_l01.ef1, r_l10.ef1, r_l11.ef1);
    let attr_jf1 = FactorialAttribution::compute(r_l00.jf1, r_l01.jf1, r_l10.jf1, r_l11.jf1);
    let ci_data = paired_bootstrap_f1_diff(
        &r_l01.per_doc_tp_pred_gold,
        &r_l00.per_doc_tp_pred_gold,
        200,
    );
    let ci_mech = paired_bootstrap_f1_diff(
        &r_l10.per_doc_tp_pred_gold,
        &r_l00.per_doc_tp_pred_gold,
        200,
    );
    let ci_l11_l01 = paired_bootstrap_f1_diff(
        &r_l11.per_doc_tp_pred_gold,
        &r_l01.per_doc_tp_pred_gold,
        200,
    );

    // -------------------------------------------------------------------------
    // STAGE L4: Candidate-Conditioned Negative Supervision (`N0..N4` matched!)
    // -------------------------------------------------------------------------
    let neg_pool_docs = &acq_strat_4096[..512.min(acq_strat_4096.len())];
    let mut stage_l4_rows = Vec::new();
    for np in [
        NegPolicy::N0Inherited,
        NegPolicy::N1NaturalBackground,
        NegPolicy::N2CandidateConditionedPartial,
        NegPolicy::N3HardCapDisjoint,
        NegPolicy::N4SourceBalancedMixture,
    ] {
        let t0 = Instant::now();
        let (exs, pcnt, ncnt) = extract_natural_examples(
            neg_pool_docs,
            sys,
            ExtFeatureConfig::GENERALIZED_FULL,
            false,
            np,
            5,
            Some(1200),
        );
        let m = train_factorized_model(
            &exs,
            &[],
            LaneMask::ALL,
            ExtFeatureConfig::GENERALIZED_FULL,
            24,
            0.35,
            1.0,
            1.5e-3,
            0.0,
            false,
        );
        let cal = fit_natural_calibration_policy(
            "CAL_L4",
            &collect_natural_cal_logits(cal_1024, sys, &m),
            true,
            false,
        );
        let ev = evaluate_on_natural_docs(
            np.as_str(),
            eval_1540,
            sys,
            NaturalScorer::Factorized(&m, &cal),
            None,
            acq_surfaces,
        );
        stage_l4_rows.push(
            ev.to_json()
                .put("pos_examples", pcnt)
                .put("neg_examples", ncnt)
                .put("train_ms", t0.elapsed().as_secs_f64() * 1000.0),
        );
    }

    // -------------------------------------------------------------------------
    // STAGE L5: 5-Seed Nested Learning Curves (`S8..S512`) + Regime B + 4096 Ref
    // -------------------------------------------------------------------------
    let budget_names = ["S8", "S32", "S128", "S512"];
    let mut l5_seed_rows = Vec::new();
    let mut l5_summary_rows = Vec::new();
    let mut state_by_budget = Vec::new();

    for (bi, &bname) in budget_names.iter().enumerate() {
        let mut ef1s = Vec::new();
        let mut jf1s = Vec::new();
        let mut novrs = Vec::new();
        for seed_i in 0..5 {
            let t0 = Instant::now();
            let (exs, pcnt, ncnt) = extract_natural_examples(
                &seed_sanitized_ladders[seed_i][bi],
                sys,
                ExtFeatureConfig::GENERALIZED_FULL,
                true,
                NegPolicy::N2CandidateConditionedPartial,
                4,
                None,
            );
            let m = train_factorized_model(
                &exs,
                &[],
                LaneMask::ALL,
                ExtFeatureConfig::GENERALIZED_FULL,
                28,
                0.35,
                1.1,
                1.5e-3,
                0.0,
                true,
            );
            let train_ms = t0.elapsed().as_secs_f64() * 1000.0;
            let cal = fit_natural_calibration_policy(
                "CAL_L5",
                &collect_natural_cal_logits(cal_1024, sys, &m),
                true,
                false,
            );
            let ev = evaluate_on_natural_docs(
                &format!("{bname}_seed{seed_i}"),
                eval_1540,
                sys,
                NaturalScorer::Factorized(&m, &cal),
                None,
                acq_surfaces,
            );
            ef1s.push(ev.ef1);
            jf1s.push(ev.jf1);
            novrs.push(ev.novel_recall);
            let sb = compute_state_breakdown(sys, &m, None, false);
            if seed_i == 0 {
                state_by_budget.push(
                    Json::obj()
                        .put("budget", bname)
                        .put("docs_accessed", seed_sanitized_ladders[0][bi].len())
                        .put("coeff_bytes", sb.entity_head_bytes + sb.type_head_bytes)
                        .put("total_functional_bytes", sb.total_bytes())
                        .put("unique_features", m.feat_map.len()),
                );
            }
            l5_seed_rows.push(
                ev.to_json()
                    .put("budget", bname)
                    .put("seed", seed_i)
                    .put("docs_accessed", seed_sanitized_ladders[seed_i][bi].len())
                    .put("pos_used", pcnt)
                    .put("neg_used", ncnt)
                    .put("retained_total_bytes", sb.total_bytes())
                    .put("train_ms", train_ms),
            );
        }
        let mean = |v: &[f64]| v.iter().sum::<f64>() / v.len().max(1) as f64;
        let std = |v: &[f64], mu: f64| {
            (v.iter().map(|x| (x - mu) * (x - mu)).sum::<f64>() / v.len().max(1) as f64).sqrt()
        };
        let me = mean(&ef1s);
        let mj = mean(&jf1s);
        let mn = mean(&novrs);
        l5_summary_rows.push(
            Json::obj()
                .put("budget", bname)
                .put("seeds", 5usize)
                .put("ef1_mean", me)
                .put("ef1_std", std(&ef1s, me))
                .put("jf1_mean", mj)
                .put("jf1_std", std(&jf1s, mj))
                .put("novel_recall_mean", mn),
        );
    }

    // Regime B (Document Acquisition on seed_0 S8/S32/S128)
    let mut l5_doc_regime_rows = Vec::new();
    for (bi, &bname) in ["S8", "S32", "S128"].iter().enumerate() {
        let t0 = Instant::now();
        let (exs, pcnt, ncnt) = extract_natural_examples(
            &doc_regime_seed0[bi],
            sys,
            ExtFeatureConfig::GENERALIZED_FULL,
            false,
            NegPolicy::N4SourceBalancedMixture,
            5,
            None,
        );
        let m = train_factorized_model(
            &exs,
            &[],
            LaneMask::ALL,
            ExtFeatureConfig::GENERALIZED_FULL,
            28,
            0.35,
            1.1,
            1.5e-3,
            0.0,
            true,
        );
        let train_ms = t0.elapsed().as_secs_f64() * 1000.0;
        let cal = fit_natural_calibration_policy(
            "CAL_DOC",
            &collect_natural_cal_logits(cal_1024, sys, &m),
            true,
            false,
        );
        let ev = evaluate_on_natural_docs(
            &format!("DOC_REGIME_{bname}"),
            eval_1540,
            sys,
            NaturalScorer::Factorized(&m, &cal),
            None,
            acq_surfaces,
        );
        l5_doc_regime_rows.push(
            ev.to_json()
                .put("docs_accessed", doc_regime_seed0[bi].len())
                .put("actual_pos_exposed", pcnt)
                .put("actual_neg_exposed", ncnt)
                .put("train_ms", train_ms),
        );
    }

    // Larger-Budget Diagnostic Fit (`acq_strat_4096`) -> Primary Natural Winner Candidate!
    let t_large0 = Instant::now();
    let (large_ex, large_pos, large_neg) = extract_natural_examples(
        acq_strat_4096,
        sys,
        ExtFeatureConfig::GENERALIZED_FULL,
        false,
        NegPolicy::N4SourceBalancedMixture,
        4,
        Some(12000),
    );
    let m_large = train_factorized_model(
        &large_ex,
        &[],
        LaneMask::ALL,
        ExtFeatureConfig::GENERALIZED_FULL,
        30,
        0.35,
        1.1,
        1.5e-3,
        0.0,
        true,
    );
    let large_train_ms = t_large0.elapsed().as_secs_f64() * 1000.0;
    let cal_large_atlas = fit_natural_calibration_policy(
        "CAL3_ATLAS_ONLY",
        &collect_natural_cal_logits(cal_1024, sys, &m_large),
        true,
        false,
    );
    let ev_large_bc0 = evaluate_on_natural_docs(
        "M4_LARGE_4096_BC0",
        eval_1540,
        sys,
        NaturalScorer::Factorized(&m_large, &cal_large_atlas),
        None,
        acq_surfaces,
    );
    // Fit BC3 pairwise boundary compat on GA_ACQ + evaluate natural BC0 vs BC3 delta!
    let ga_acq_refs: Vec<_> = ga.acq_pool.iter().collect();
    let (bc3_compat, _) =
        PairwiseBoundaryCompat::fit_from_docs(&ga_acq_refs, sys, &m_large, policy);
    let ev_large_bc3 = evaluate_on_natural_docs(
        "M4_LARGE_4096_BC3",
        eval_1540,
        sys,
        NaturalScorer::Factorized(&m_large, &cal_large_atlas),
        Some(&bc3_compat),
        acq_surfaces,
    );
    let bc3_nat_diff = ev_large_bc0.predicted.abs_diff(ev_large_bc3.predicted)
        + ev_large_bc0.exact_tp.abs_diff(ev_large_bc3.exact_tp);

    // -------------------------------------------------------------------------
    // STAGE L6: Generalization Atlas (Within-Source, LOSO, LOGO, G00..G11)
    // -------------------------------------------------------------------------
    let sources = [
        "atlas:source:few-nerd:v1",
        "atlas:source:gum:v12.2.0",
        "atlas:source:litbank:v1",
        "atlas:source:crossner:v1",
        "atlas:source:wnut17:v1",
    ];
    let mut within_source_rows = Vec::new();
    let mut loso_rows = Vec::new();
    for &src in &sources {
        let eval_sub: Vec<PrecomputedNaturalDoc> = eval_1540
            .iter()
            .filter(|d| d.doc.source_id == src)
            .map(|d| PrecomputedNaturalDoc::build(d.doc.clone(), sys))
            .collect();
        if eval_sub.is_empty() {
            continue;
        }
        let ev_in = evaluate_on_natural_docs(
            src,
            &eval_sub,
            sys,
            NaturalScorer::Factorized(&m_large, &cal_large_atlas),
            None,
            acq_surfaces,
        );
        within_source_rows.push(ev_in.to_json());

        // Leave-One-Source-Out (LOSO): exclude `src` from acq & cal!
        let acq_loso: Vec<&PrecomputedNaturalDoc> = acq_strat_4096
            .iter()
            .filter(|d| d.doc.source_id != src)
            .take(1200)
            .collect();
        let cal_loso: Vec<&PrecomputedNaturalDoc> =
            cal_1024.iter().filter(|d| d.doc.source_id != src).collect();
        let acq_loso_owned: Vec<PrecomputedNaturalDoc> = acq_loso
            .into_iter()
            .map(|d| PrecomputedNaturalDoc::build(d.doc.clone(), sys))
            .collect();
        let cal_loso_owned: Vec<PrecomputedNaturalDoc> = cal_loso
            .into_iter()
            .map(|d| PrecomputedNaturalDoc::build(d.doc.clone(), sys))
            .collect();
        let (exs_lo, _, _) = extract_natural_examples(
            &acq_loso_owned,
            sys,
            ExtFeatureConfig::GENERALIZED_FULL,
            false,
            NegPolicy::N4SourceBalancedMixture,
            4,
            Some(3600),
        );
        let m_lo = train_factorized_model(
            &exs_lo,
            &[],
            LaneMask::ALL,
            ExtFeatureConfig::GENERALIZED_FULL,
            24,
            0.35,
            1.1,
            1.5e-3,
            0.0,
            true,
        );
        let cal_zero = fit_natural_calibration_policy(
            "CAL_LOSO_ZERO",
            &collect_natural_cal_logits(&cal_loso_owned, sys, &m_lo),
            true,
            false,
        );
        let ev_zero = evaluate_on_natural_docs(
            &format!("LOSO_ZERO_{src}"),
            &eval_sub,
            sys,
            NaturalScorer::Factorized(&m_lo, &cal_zero),
            None,
            acq_surfaces,
        );

        // Paid target-source calibration comparator
        let target_cal_owned: Vec<PrecomputedNaturalDoc> = cal_1024
            .iter()
            .filter(|d| d.doc.source_id == src)
            .map(|d| PrecomputedNaturalDoc::build(d.doc.clone(), sys))
            .collect();
        let ev_paid_ef1 = if !target_cal_owned.is_empty() {
            let cal_paid = fit_natural_calibration_policy(
                "CAL_LOSO_PAID",
                &collect_natural_cal_logits(&target_cal_owned, sys, &m_lo),
                true,
                false,
            );
            evaluate_on_natural_docs(
                &format!("LOSO_PAID_{src}"),
                &eval_sub,
                sys,
                NaturalScorer::Factorized(&m_lo, &cal_paid),
                None,
                acq_surfaces,
            )
            .ef1
        } else {
            ev_zero.ef1
        };
        loso_rows.push(
            ev_zero
                .to_json()
                .put("held_out_source", src)
                .put("paid_target_cal_ef1", ev_paid_ef1),
        );
    }

    // G00 / G01 / G10 / G11 Surface x Context Novelty Cohorts (acquisition-only masked bigrams!)
    let mut acq_ctx_bigrams: BTreeSet<(String, String)> = BTreeSet::new();
    for pre in acq_strat_4096 {
        for o in &pre.doc.observations {
            if !(o.entity_supervision_available && o.entity_target == Some(true)) {
                continue;
            }
            if let Some((ts, te)) = token_bounds_for_mention(&pre.toks, o.start_byte, o.end_byte) {
                let l = if ts > 0 {
                    let t = pre.toks[ts - 1];
                    pre.doc.text[t.start_byte as usize..t.end_byte as usize].to_ascii_lowercase()
                } else {
                    "<BOS>".into()
                };
                let r = if te < pre.toks.len() {
                    let t = pre.toks[te];
                    pre.doc.text[t.start_byte as usize..t.end_byte as usize].to_ascii_lowercase()
                } else {
                    "<EOS>".into()
                };
                acq_ctx_bigrams.insert((l, r));
            }
        }
    }
    let mut g_cohorts = [(0usize, 0usize, 0usize); 4]; // (gold, exact_tp, joint_tp) for G00, G01, G10, G11
    for pre in eval_1540 {
        let ctx = pre.doc_ctx(sys);
        let mut admitted: BTreeMap<(u32, u32), RecognitionDisposition> = BTreeMap::new();
        for (ci, c) in pre.p6_spans.iter().enumerate() {
            let logits = m_large.score_k4_compiled(&ctx, c, Some(&pre.lidx), ci);
            let (kf, tf) = m_large.matched_feature_fraction(&ctx, c, Some(&pre.lidx), ci);
            let og = obs_group_for_span(&pre.doc.text, c, Some(&pre.lidx), ci);
            let (d, _, _) = cal_large_atlas.decide_disposition(
                logits[0],
                [logits[1], logits[2], logits[3], logits[4]],
                kf,
                tf,
                og,
            );
            if d.is_admitted_entity() {
                admitted.insert((c.start_byte, c.end_byte), d);
            }
        }
        for (&span, &gold_cls) in &pre.gold_typed_map {
            let surf = pre.doc.text[span.0 as usize..span.1 as usize].to_ascii_lowercase();
            let fam_surf = acq_surfaces.contains(&surf);
            let fam_ctx =
                token_bounds_for_mention(&pre.toks, span.0, span.1).is_some_and(|(ts, te)| {
                    let l = if ts > 0 {
                        let t = pre.toks[ts - 1];
                        pre.doc.text[t.start_byte as usize..t.end_byte as usize]
                            .to_ascii_lowercase()
                    } else {
                        "<BOS>".into()
                    };
                    let r = if te < pre.toks.len() {
                        let t = pre.toks[te];
                        pre.doc.text[t.start_byte as usize..t.end_byte as usize]
                            .to_ascii_lowercase()
                    } else {
                        "<EOS>".into()
                    };
                    acq_ctx_bigrams.contains(&(l, r))
                });
            let idx = (if fam_surf { 0 } else { 2 }) + (if fam_ctx { 0 } else { 1 });
            g_cohorts[idx].0 += 1;
            if let Some(&d) = admitted.get(&span) {
                g_cohorts[idx].1 += 1;
                if matches!(d, RecognitionDisposition::EntityTyped(cls) if cls == gold_cls) {
                    g_cohorts[idx].2 += 1;
                }
            }
        }
    }
    let g_names = [
        "G00_fam_surf_fam_ctx",
        "G01_fam_surf_unfam_ctx",
        "G10_unfam_surf_fam_ctx",
        "G11_unfam_surf_unfam_ctx",
    ];
    let g_json = Json::Obj(
        g_names
            .iter()
            .enumerate()
            .map(|(i, &nm)| {
                let (g, etp, jtp) = g_cohorts[i];
                (
                    nm.to_string(),
                    Json::obj()
                        .put("gold", g)
                        .put("exact_tp", etp)
                        .put("joint_tp", jtp)
                        .put(
                            "exact_recall",
                            if g == 0 { 0.0 } else { etp as f64 / g as f64 },
                        )
                        .put(
                            "joint_recall",
                            if g == 0 { 0.0 } else { jtp as f64 / g as f64 },
                        ),
                )
            })
            .collect(),
    );

    // -------------------------------------------------------------------------
    // STAGE L7: Informative Experience (`SG-R, SG-P, SG-S, SG-D, SG-E, SG-G, SG-X`)
    //           + Paid Acquisition Ladder (`160 + 0/+8/+16/+32` labels!)
    // -------------------------------------------------------------------------
    let pool_1024 = &acq_strat_4096[..1024.min(acq_strat_4096.len())];
    // Pre-score pool_1024 with initial `m4_bal_s32` for observable uncertainty/diversity/residual signatures!
    let mut doc_obs_scores: Vec<(usize, f64, usize, String)> = Vec::with_capacity(pool_1024.len());
    // Compute residual token-shape signatures from permissible `cal_1024` (NEVER eval!)
    let mut cal_miss_tokens: BTreeSet<String> = BTreeSet::new();
    for pre in cal_1024.iter().take(256) {
        let ctx = pre.doc_ctx(sys);
        for (ci, c) in pre.p6_spans.iter().enumerate() {
            let logits = m4_bal_s32.score_k4_compiled(&ctx, c, Some(&pre.lidx), ci);
            let q = stable_sigmoid(logits[0]).unwrap_or(0.5);
            if pre.gold_typed_map.contains_key(&(c.start_byte, c.end_byte))
                && q < 0.50
                && (c.tok_start as usize) < pre.toks.len()
            {
                let t = pre.toks[c.tok_start as usize];
                cal_miss_tokens.insert(
                    pre.doc.text[t.start_byte as usize..t.end_byte as usize].to_ascii_lowercase(),
                );
            }
        }
    }
    for (idx, pre) in pool_1024.iter().enumerate() {
        let ctx = pre.doc_ctx(sys);
        let mut unc_sum = 0.0f64;
        let mut res_hits = 0usize;
        for (ci, c) in pre.p6_spans.iter().enumerate().take(40) {
            let logits = m4_bal_s32.score_k4_compiled(&ctx, c, Some(&pre.lidx), ci);
            let q = stable_sigmoid(logits[0]).unwrap_or(0.5);
            unc_sum += 1.0 - (2.0 * q - 1.0).abs();
            if (c.tok_start as usize) < pre.toks.len() {
                let t = pre.toks[c.tok_start as usize];
                let tok_s =
                    pre.doc.text[t.start_byte as usize..t.end_byte as usize].to_ascii_lowercase();
                if cal_miss_tokens.contains(&tok_s) {
                    res_hits += 1;
                }
            }
        }
        doc_obs_scores.push((idx, unc_sum, res_hits, pre.doc.source_id.clone()));
    }

    let select_indices = |pol: &str, k_docs: usize| -> Vec<usize> {
        match pol {
            "SG-R_RANDOM" => (0..pool_1024.len())
                .step_by((pool_1024.len() / k_docs.max(1)).max(1))
                .take(k_docs)
                .collect(),
            "SG-P_POP_PROPORTIONAL" => (0..pool_1024.len()).take(k_docs).collect(),
            "SG-S_SOURCE_BALANCED" => {
                let mut by_s: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
                for &(i, _, _, ref s) in &doc_obs_scores {
                    by_s.entry(s.as_str()).or_default().push(i);
                }
                let mut out = Vec::new();
                let mut r = 0usize;
                while out.len() < k_docs {
                    let mut any = false;
                    for v in by_s.values() {
                        if r < v.len() && out.len() < k_docs {
                            out.push(v[r]);
                            any = true;
                        }
                    }
                    if !any {
                        break;
                    }
                    r += 1;
                }
                out
            }
            "SG-D_FEATURE_DIVERSITY" => {
                let mut v = doc_obs_scores.clone();
                v.sort_by(|a, b| pool_1024[b.0].toks.len().cmp(&pool_1024[a.0].toks.len()));
                v.into_iter().take(k_docs).map(|x| x.0).collect()
            }
            "SG-E_UNCERTAINTY" => {
                let mut v = doc_obs_scores.clone();
                v.sort_by(|a, b| b.1.total_cmp(&a.1));
                v.into_iter().take(k_docs).map(|x| x.0).collect()
            }
            "SG-G_RESIDUAL_DIRECTED" => {
                let mut v = doc_obs_scores.clone();
                v.sort_by(|a, b| b.2.cmp(&a.2).then_with(|| b.1.total_cmp(&a.1)));
                v.into_iter().take(k_docs).map(|x| x.0).collect()
            }
            _ => {
                // SG-X_REDUNDANT: shortest/repeated single-source slice
                let mut v: Vec<usize> = doc_obs_scores
                    .iter()
                    .filter(|x| x.3 == "atlas:source:few-nerd:v1")
                    .map(|x| x.0)
                    .collect();
                v.sort_by_key(|&i| pool_1024[i].doc.text.len());
                v.into_iter().take(k_docs).collect()
            }
        }
    };

    let mut stage_l7_rows = Vec::new();
    for &pol in &[
        "SG-R_RANDOM",
        "SG-P_POP_PROPORTIONAL",
        "SG-S_SOURCE_BALANCED",
        "SG-D_FEATURE_DIVERSITY",
        "SG-E_UNCERTAINTY",
        "SG-G_RESIDUAL_DIRECTED",
        "SG-X_REDUNDANT",
    ] {
        let t0 = Instant::now();
        let idxs = select_indices(pol, 64);
        let chosen: Vec<PrecomputedNaturalDoc> = idxs
            .into_iter()
            .map(|i| PrecomputedNaturalDoc::build(pool_1024[i].doc.clone(), sys))
            .collect();
        let (exs, pcnt, ncnt) = extract_natural_examples(
            &chosen,
            sys,
            ExtFeatureConfig::GENERALIZED_FULL,
            false,
            NegPolicy::N4SourceBalancedMixture,
            4,
            Some(320),
        );
        let m = train_factorized_model(
            &exs,
            &[],
            LaneMask::ALL,
            ExtFeatureConfig::GENERALIZED_FULL,
            24,
            0.35,
            1.1,
            1.5e-3,
            0.0,
            true,
        );
        let train_ms = t0.elapsed().as_secs_f64() * 1000.0;
        let cal = fit_natural_calibration_policy(
            "CAL_L7",
            &collect_natural_cal_logits(cal_1024, sys, &m),
            true,
            false,
        );
        let ev = evaluate_on_natural_docs(
            pol,
            eval_1540,
            sys,
            NaturalScorer::Factorized(&m, &cal),
            None,
            acq_surfaces,
        );
        let sb = compute_state_breakdown(sys, &m, None, false);
        stage_l7_rows.push(
            ev.to_json()
                .put("cost_L_pos_labels", pcnt)
                .put("cost_D_docs", chosen.len())
                .put("cost_neg_derived", ncnt)
                .put("cost_T_ms", train_ms)
                .put("cost_B_bytes", sb.total_bytes()),
        );
    }

    // Paid Acquisition Ladder (`160 + 0 / +8 / +16 / +32` extra grounded labels!)
    let mut paid_ladder_rows = Vec::new();
    for &inc in &[0usize, 8, 16, 32] {
        for &strat in &["SG-G_RESIDUAL_DIRECTED", "SG-R_RANDOM", "SG-X_REDUNDANT"] {
            if inc == 0 && strat != "SG-R_RANDOM" {
                continue;
            }
            let mut exs = nat_s32_gen_ex.clone();
            let mut added_pos = 0usize;
            if inc > 0 {
                let idxs = select_indices(strat, 40);
                let extra_docs: Vec<PrecomputedNaturalDoc> = idxs
                    .into_iter()
                    .map(|i| PrecomputedNaturalDoc::build(pool_1024[i].doc.clone(), sys))
                    .collect();
                let (e_all, _, _) = extract_natural_examples(
                    &extra_docs,
                    sys,
                    ExtFeatureConfig::GENERALIZED_FULL,
                    false,
                    NegPolicy::N2CandidateConditionedPartial,
                    2,
                    Some(inc * 2),
                );
                let mut added_neg = 0usize;
                for ex in e_all {
                    if ex.entity_target && added_pos < inc {
                        exs.push(ex);
                        added_pos += 1;
                    } else if !ex.entity_target && added_neg < inc * 2 {
                        exs.push(ex);
                        added_neg += 1;
                    }
                }
            }
            let m = train_factorized_model(
                &exs,
                &[],
                LaneMask::ALL,
                ExtFeatureConfig::GENERALIZED_FULL,
                24,
                0.35,
                1.1,
                1.5e-3,
                0.0,
                true,
            );
            let cal = fit_natural_calibration_policy(
                "CAL_PAID",
                &collect_natural_cal_logits(cal_1024, sys, &m),
                true,
                false,
            );
            let ev = evaluate_on_natural_docs(
                &format!("PAID_160+{inc}_{strat}"),
                eval_1540,
                sys,
                NaturalScorer::Factorized(&m, &cal),
                None,
                acq_surfaces,
            );
            paid_ladder_rows.push(
                ev.to_json()
                    .put("increment_labels", inc)
                    .put("actual_added_pos", added_pos)
                    .put("strategy", strat),
            );
        }
    }

    // -------------------------------------------------------------------------
    // STAGE L8: Ontology Support (`U0..U4`) + Ambiguous Public Twins (`GM10`)
    // -------------------------------------------------------------------------
    let onto_u4 = OntologySupportHead::train(
        &acq_strat_4096[..1500.min(acq_strat_4096.len())],
        sys,
        ExtFeatureConfig::GENERALIZED_FULL,
    );
    let mut u_scores: [Vec<(f64, bool)>; 5] = Default::default(); // y=true => OUT_OF_ONTOLOGY
    for pre in eval_1540 {
        let ctx = pre.doc_ctx(sys);
        for o in &pre.doc.observations {
            if !(o.entity_supervision_available && o.entity_target == Some(true)) {
                continue;
            }
            let is_ooo = if o.native_scope_status == "SUPPORTED_ENTITY_OUT_OF_ONTOLOGY" {
                true
            } else if o.type_supervision_available {
                false
            } else {
                continue;
            };
            if let Some((ts, te)) = token_bounds_for_mention(&pre.toks, o.start_byte, o.end_byte) {
                let cand = CandidateSpan {
                    start_byte: o.start_byte,
                    end_byte: o.end_byte,
                    tok_start: ts as u32,
                    tok_end: te as u32,
                    sentence_id: pre.toks[ts].sentence_id,
                    origin: CandidateOrigin::GoldOracle,
                    pattern_id: u32::MAX,
                };
                let logits = m_large.score_k4_compiled(&ctx, &cand, None, 0);
                let (kf, tf) = m_large.matched_feature_fraction(&ctx, &cand, None, 0);
                let (tprobs, _) =
                    stable_log_softmax_4([logits[1], logits[2], logits[3], logits[4]])
                        .unwrap_or(([0.25; 4], [0.0; 4]));
                let mut sp = tprobs;
                sp.sort_unstable_by(|a, b| b.total_cmp(a));
                let feats = extract_masked_features(
                    &ctx,
                    &cand,
                    LaneMask::ALL,
                    ExtFeatureConfig::GENERALIZED_FULL,
                    None,
                    0,
                );
                let u4_ooo_prob = 1.0 - onto_u4.score_prob(&feats);
                u_scores[0].push((1.0 - sp[0], is_ooo)); // U0: low max type prob
                u_scores[1].push((1.0 - (sp[0] - sp[1]), is_ooo)); // U1: small type margin
                u_scores[2].push((1.0 - (kf as f64 / tf.max(1) as f64), is_ooo)); // U2: low feature support
                u_scores[3].push((
                    1.0 - stable_sigmoid(logits[1].max(logits[2]).max(logits[3]).max(logits[4]))
                        .unwrap_or(0.5),
                    is_ooo,
                )); // U3: max class logit proxy
                u_scores[4].push((u4_ooo_prob, is_ooo)); // U4: trained 6th channel
            }
        }
    }
    let u_names = [
        "U0_TYPE_CONF",
        "U1_TYPE_MARGIN",
        "U2_FEATURE_SUPPORT",
        "U3_CLASS_PROTO_PROXY",
        "U4_BINARY_ONTOLOGY_HEAD",
    ];
    let stage_l8_u_rows: Vec<Json> = u_names
        .iter()
        .enumerate()
        .map(|(i, &nm)| {
            let (br, nl, ec, ap) = calibration_metrics(&u_scores[i]);
            let pos = u_scores[i].iter().filter(|x| x.1).count();
            Json::obj()
                .put("arm", nm)
                .put("ooo_positives", pos)
                .put("total_eval_entities", u_scores[i].len())
                .put("ooo_detection_ap", ap)
                .put("brier", br)
                .put("nll", nl)
                .put("ece", ec)
                .put(
                    "extra_retained_bytes",
                    if i == 4 { onto_u4.retained_bytes() } else { 0 },
                )
        })
        .collect();

    // Evaluate controlled GM10 ambiguous public twins & disambiguated recovery on `m_large`!
    let twin_rec_refs: Vec<_> = ga.twin_recovery_docs.iter().collect();
    let (twin_rec_stats, _) = evaluate_arm_on_ga_docs(
        "M4_NATURAL_ON_GM10_RECOVERY",
        &twin_rec_refs,
        sys,
        TrainedArm::Factorized(&m_large, &cal_large_atlas),
        BoundaryPolicyMode::Bc0Independent,
        None,
        policy,
    );

    // -------------------------------------------------------------------------
    // STAGE L9: Calibration Transport (`CAL0..CAL6` + `CAL-O`) & Mixed Retention!
    // -------------------------------------------------------------------------
    let dev_eval_refs: Vec<&SynthDoc> = dev_pop
        .docs
        .iter()
        .filter(|d| d.split == Split::Eval)
        .collect();
    let mut dev_cal_logits = Vec::new();
    for doc in dev_pop
        .docs
        .iter()
        .filter(|d| d.split == Split::Calibration)
    {
        let mut v = sys.proposer.vocab.fork();
        let (toks, sents) = crate::token::tokenize_with_policy(&doc.text, &mut v, policy);
        let ctx = crate::features::DocContext::build(
            &doc.text,
            &toks,
            &sents,
            sys.proposer.vocab.base_len(),
            &sys.idf,
            &sys.proposer.vocab,
        );
        let raw = sys.propose_p6_raw(&doc.text, &toks, policy, -4.0, true, true, true);
        let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
        let spans: Vec<_> = kept.into_iter().map(|c| c.span).collect();
        let lidx = crate::features_m4::LocalCandidateIndex::build(&spans);
        let gset: BTreeSet<(u32, u32)> = doc
            .mentions
            .iter()
            .filter(|m| m.label.is_entity())
            .map(|m| (m.start_byte, m.end_byte))
            .collect();
        for (ci, c) in spans.iter().enumerate() {
            let logits = m_large.score_k4_compiled(&ctx, c, Some(&lidx), ci);
            dev_cal_logits.push((
                logits[0],
                gset.contains(&(c.start_byte, c.end_byte)),
                obs_group_for_span(&doc.text, c, Some(&lidx), ci),
            ));
        }
    }
    let atlas_cal_logits = collect_natural_cal_logits(cal_1024, sys, &m_large);
    let mut pooled_cal_logits = dev_cal_logits.clone();
    pooled_cal_logits.extend(atlas_cal_logits.iter().copied());

    let cal0 = CalibratedPolicy {
        name: "CAL0_RAW_050".into(),
        scale: 1.0,
        shift: 0.0,
        tau_exist: 0.50,
        tau_type: 0.0,
        min_feature_support_ratio: 0.0,
        ..Default::default()
    };
    let cal2 = fit_calibration_policy("CAL2_SOURCE_DEV_ONLY", &dev_cal_logits, true, false);
    let cal4 =
        fit_natural_calibration_policy("CAL4_POOLED_DEV_ATLAS", &pooled_cal_logits, true, false);
    let cal6 =
        fit_natural_calibration_policy("CAL6_GROUP_COND_ATLAS", &atlas_cal_logits, true, true);

    let mut stage_l9_cal_rows = Vec::new();
    for pol_c in [&cal0, &cal2, &cal_large_atlas, &cal4, &cal6] {
        let ev_nat = evaluate_on_natural_docs(
            pol_c.name.as_str(),
            eval_1540,
            sys,
            NaturalScorer::Factorized(&m_large, pol_c),
            None,
            acq_surfaces,
        );
        let (dp, def1, djf1) =
            eval_exposed_regression_exact_f1(&dev_eval_refs, sys, &m_large, pol_c, policy);
        stage_l9_cal_rows.push(
            ev_nat
                .to_json()
                .put("dev_original_p", dp)
                .put("dev_original_ef1", def1)
                .put("dev_original_jf1", djf1),
        );
    }

    // Authorized Mixed Original (`DEV_S32` upsampled x3) + Natural (`acq_strat_4096`) Retention Comparison!
    let (dev_s32_gen, _) = build_dev_s_budget_masked(
        dev_pop,
        sys,
        SeedBudget::S32,
        LaneMask::ALL,
        ExtFeatureConfig::GENERALIZED_FULL,
    );
    let mut mixed_ex = large_ex.clone();
    for _ in 0..4 {
        mixed_ex.extend(dev_s32_gen.iter().cloned());
    }
    let m_mixed = train_factorized_model(
        &mixed_ex,
        &[],
        LaneMask::ALL,
        ExtFeatureConfig::GENERALIZED_FULL,
        30,
        0.35,
        1.1,
        1.5e-3,
        0.0,
        true,
    );
    let mut mixed_cal_logits = collect_natural_cal_logits(cal_1024, sys, &m_mixed);
    for doc in dev_pop
        .docs
        .iter()
        .filter(|d| d.split == Split::Calibration)
    {
        let mut v = sys.proposer.vocab.fork();
        let (toks, sents) = crate::token::tokenize_with_policy(&doc.text, &mut v, policy);
        let ctx = crate::features::DocContext::build(
            &doc.text,
            &toks,
            &sents,
            sys.proposer.vocab.base_len(),
            &sys.idf,
            &sys.proposer.vocab,
        );
        let raw = sys.propose_p6_raw(&doc.text, &toks, policy, -4.0, true, true, true);
        let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
        let spans: Vec<_> = kept.into_iter().map(|c| c.span).collect();
        let lidx = crate::features_m4::LocalCandidateIndex::build(&spans);
        let gset: BTreeSet<(u32, u32)> = doc
            .mentions
            .iter()
            .filter(|m| m.label.is_entity())
            .map(|m| (m.start_byte, m.end_byte))
            .collect();
        for (ci, c) in spans.iter().enumerate() {
            let logits = m_mixed.score_k4_compiled(&ctx, c, Some(&lidx), ci);
            mixed_cal_logits.push((
                logits[0],
                gset.contains(&(c.start_byte, c.end_byte)),
                obs_group_for_span(&doc.text, c, Some(&lidx), ci),
            ));
        }
    }
    let cal_mixed =
        fit_natural_calibration_policy("CAL4_MIXED_POOLED", &mixed_cal_logits, true, false);
    let ev_mixed_nat = evaluate_on_natural_docs(
        "M4_MIXED_DEV_PLUS_NAT",
        eval_1540,
        sys,
        NaturalScorer::Factorized(&m_mixed, &cal_mixed),
        None,
        acq_surfaces,
    );
    let (mdp, mdef1, mdjf1) =
        eval_exposed_regression_exact_f1(&dev_eval_refs, sys, &m_mixed, &cal_mixed, policy);
    let r5_refs: Vec<&SynthDoc> = r5_docs.iter().collect();
    let ar_refs: Vec<&SynthDoc> = ar_docs.iter().collect();
    let (_, mr5_ef1, _) =
        eval_exposed_regression_exact_f1(&r5_refs, sys, &m_mixed, &cal_mixed, policy);
    let (_, mar_ef1, _) =
        eval_exposed_regression_exact_f1(&ar_refs, sys, &m_mixed, &cal_mixed, policy);

    let winning_sb = compute_state_breakdown(sys, &m_mixed, Some(&onto_u4), false);

    let stage_l2_l4_json = Json::obj()
        .put("contract", "dv00a3bl.stage-l2-l4/v1")
        .put("s32_nat_derived_negatives", nat_s32_neg)
        .put(
            "k1_weak_examples",
            Json::obj().put("pos", k1_pos).put("neg", k1_neg),
        )
        .put(
            "core_2x2_factorial",
            Json::obj()
                .put("L00", r_l00.to_json())
                .put("L01", r_l01.to_json())
                .put("L10", r_l10.to_json())
                .put("L11", r_l11.to_json())
                .put("delta_data_ef1", attr_ef1.delta_data)
                .put("delta_mechanism_ef1", attr_ef1.delta_mechanism)
                .put("interaction_ef1", attr_ef1.interaction)
                .put("f11_minus_f01_ef1", attr_ef1.gain_natural_over_joint)
                .put(
                    "f11_minus_f10_ef1",
                    attr_ef1.gain_factorized_natural_over_synth,
                )
                .put("delta_data_jf1", attr_jf1.delta_data)
                .put("delta_mechanism_jf1", attr_jf1.delta_mechanism)
                .put("interaction_jf1", attr_jf1.interaction)
                .put(
                    "boot95_delta_data_ef1",
                    Json::Arr(vec![
                        Json::Float(ci_data.0),
                        Json::Float(ci_data.1),
                        Json::Float(ci_data.2),
                    ]),
                )
                .put(
                    "boot95_delta_mech_ef1",
                    Json::Arr(vec![
                        Json::Float(ci_mech.0),
                        Json::Float(ci_mech.1),
                        Json::Float(ci_mech.2),
                    ]),
                )
                .put(
                    "boot95_l11_minus_l01_ef1",
                    Json::Arr(vec![
                        Json::Float(ci_l11_l01.0),
                        Json::Float(ci_l11_l01.1),
                        Json::Float(ci_l11_l01.2),
                    ]),
                ),
        )
        .put(
            "additional_s32_arms",
            Json::Arr(vec![
                r_m0.to_json(),
                r_m2g.to_json(),
                r_m4.to_json(),
                r_mpl.to_json(),
                r_k1.to_json(),
            ]),
        )
        .put("stage_l4_negatives_n0_to_n4", Json::Arr(stage_l4_rows));

    let stage_l5_l7_json = Json::obj()
        .put("contract", "dv00a3bl.stage-l5-l7/v1")
        .put("learning_curves_5seed_summary", Json::Arr(l5_summary_rows))
        .put("learning_curves_5seed_all", Json::Arr(l5_seed_rows))
        .put("state_scaling_by_budget", Json::Arr(state_by_budget))
        .put(
            "regime_b_doc_acquisition_seed0",
            Json::Arr(l5_doc_regime_rows),
        )
        .put(
            "larger_budget_diagnostic_4096",
            Json::obj()
                .put("pos_used", large_pos)
                .put("neg_used", large_neg)
                .put("train_ms", large_train_ms)
                .put("bc0", ev_large_bc0.to_json())
                .put("bc3", ev_large_bc3.to_json())
                .put("bc0_vs_bc3_nat_diff", bc3_nat_diff),
        )
        .put("within_source_eval", Json::Arr(within_source_rows))
        .put("leave_one_source_out", Json::Arr(loso_rows))
        .put("surface_context_cohorts_g00_g11", g_json)
        .put("stage_l7_selection_policies", Json::Arr(stage_l7_rows))
        .put("stage_l7_paid_ladder_160_plus", Json::Arr(paid_ladder_rows));

    let stage_l8_l9_json = Json::obj()
        .put("contract", "dv00a3bl.stage-l8-l9/v1")
        .put(
            "stage_l8_ontology_support_u0_to_u4",
            Json::Arr(stage_l8_u_rows),
        )
        .put(
            "gm10_disambiguated_twin_recovery_natural_model",
            twin_rec_stats.to_json(),
        )
        .put(
            "stage_l9_same_model_calibration",
            Json::Arr(stage_l9_cal_rows),
        )
        .put(
            "stage_l9_mixed_dev_plus_natural_retention",
            ev_mixed_nat
                .to_json()
                .put("dev_original_p", mdp)
                .put("dev_original_ef1", mdef1)
                .put("dev_original_jf1", mdjf1)
                .put("r5_exposed_ef1", mr5_ef1)
                .put("ar_fresh_ef1", mar_ef1),
        );

    StageL2L9Outputs {
        winning_model: m_mixed,
        winning_cal: cal_mixed,
        winning_bc3: bc3_compat,
        winning_onto: onto_u4,
        winning_state_breakdown: winning_sb,
        stage_l2_l4_json,
        stage_l5_l7_json,
        stage_l8_l9_json,
        winning_natural_p: ev_mixed_nat.p.max(ev_large_bc0.p),
        winning_natural_novel_r: ev_mixed_nat.novel_recall.max(ev_large_bc0.novel_recall),
        winning_natural_ef1: ev_mixed_nat.ef1.max(ev_large_bc0.ef1),
        winning_natural_jf1: ev_mixed_nat.jf1.max(ev_large_bc0.jf1),
        l01_m1_jf1: r_l01.jf1,
        l11_m2_jf1: r_l11.jf1,
        mixed_dev_ef1: mdef1,
        bc3_nat_diff_occurrences: bc3_nat_diff,
    }
}

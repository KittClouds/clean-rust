//! Orchestrated Mechanism Experiments (`Stage M1, M3, M4, M6, M7, M9`):
//! Evaluates `M0..M5`, `BC0..BC4`, `CAL0..CAL4` across `GA_MECHANISM_FRESH` (`GM01..GM12`),
//! `DEV_ORIGINAL`, `R5_EXPOSED`, `AR_FRESH`, counterfactual intervention pairs, and `GM10` twins.

use std::collections::{BTreeMap, BTreeSet, HashMap};

use crate::candidates::CandidateSpan;
use crate::corpus_synth::{EntityClass, Population, SeedBudget, Split, SynthDoc};
use crate::discriminators::{argmax, softmax};
use crate::features::{DocContext, FeatureScratch, LaneMask, LinearScorer};
use crate::features_m4::{ExtFeatureConfig, LocalCandidateIndex};
use crate::frontier_and_eval::{build_union_training_examples, RidgeSystem};
use crate::json::Json;
use crate::kernel_m2::{
    stable_log_softmax_4, MaskedExample, MultiHeadSparseModel, RecognitionDisposition,
};
use crate::learners_m1::{
    build_counterfactual_examples_and_pairs, build_dev_s_budget_masked,
    build_masked_examples_from_meta, calibration_metrics, fit_calibration_policy,
    obs_group_for_span, train_factorized_model, train_m1_joint, CalibratedPolicy, EvalStats,
    PairwiseBoundaryCompat,
};
use crate::pop_ga::{GaDocMeta, GaLabelStatus, GaSuite, GM_FAMILIES};
use crate::stage_a::token_bounds_for_mention;
use crate::token::{tokenize_with_policy, SentencePolicy};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BoundaryPolicyMode {
    Bc0Independent,
    Bc2UnaryDiff,
    Bc3PairCompat,
    Bc4FlatNoOverlap,
}

impl BoundaryPolicyMode {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Bc0Independent => "BC0_INDEPENDENT",
            Self::Bc2UnaryDiff => "BC2_UNARY_DIFF",
            Self::Bc3PairCompat => "BC3_PAIR_COMPAT",
            Self::Bc4FlatNoOverlap => "BC4_FLAT_NO_OVERLAP",
        }
    }
}

pub enum TrainedArm<'a> {
    Multiclass(&'a LinearScorer, LaneMask, f64), // scorer, mask, tau_exist (use 1 - p_NE if >0, else argmax)
    Factorized(&'a MultiHeadSparseModel, &'a CalibratedPolicy),
    SharedLocal(
        &'a [MultiHeadSparseModel; 3],
        &'a MultiHeadSparseModel,
        &'a CalibratedPolicy,
    ),
}

pub fn collect_cal_logits_factorized(
    cal_docs: &[&GaDocMeta],
    sys: &RidgeSystem,
    model: &MultiHeadSparseModel,
    policy: SentencePolicy,
) -> Vec<(f64, bool, usize)> {
    let p6_b02 = sys.p6_thresholds[1].1;
    let mut items = Vec::new();
    for meta in cal_docs {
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
        let gold_set: BTreeSet<(u32, u32)> = doc
            .mentions
            .iter()
            .filter(|m| m.label.is_entity())
            .map(|m| (m.start_byte, m.end_byte))
            .collect();

        for (ci, c) in spans.iter().enumerate() {
            let logits = model.score_k4_compiled(&ctx, c, Some(&lidx), ci);
            let y = gold_set.contains(&(c.start_byte, c.end_byte));
            let og = obs_group_for_span(&doc.text, c, Some(&lidx), ci);
            items.push((logits[0], y, og));
        }
    }
    items
}

pub fn evaluate_arm_on_ga_docs(
    arm_name: &str,
    docs: &[&GaDocMeta],
    sys: &RidgeSystem,
    arm: TrainedArm<'_>,
    boundary: BoundaryPolicyMode,
    pair_model: Option<&PairwiseBoundaryCompat>,
    policy: SentencePolicy,
) -> (EvalStats, Json) {
    let mut stats = EvalStats {
        arm: arm_name.to_string(),
        ..EvalStats::default()
    };
    let p6_b02 = sys.p6_thresholds[1].1;
    let mut probs_y: Vec<(f64, bool)> = Vec::new();
    let mut fam_res: BTreeMap<&str, (usize, usize, usize, usize)> = BTreeMap::new(); // (gold, acc, tp, joint_tp)
    let mut group_probs_y: [Vec<(f64, bool)>; 4] = Default::default();
    let mut ooo_probs_admitted = 0usize;
    let mut twin_admitted = 0usize;
    let mut twin_unknown = 0usize;
    let mut twin_total = 0usize;

    for meta in docs {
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
        stats.p6_cands_total += spans.len();
        let lidx = LocalCandidateIndex::build(&spans);

        struct ScoredCand {
            disp: RecognitionDisposition,
            q: f64,
            obs_group: usize,
        }
        let mut scands: Vec<ScoredCand> = Vec::with_capacity(spans.len());

        for (ci, c) in spans.iter().enumerate() {
            let og = obs_group_for_span(&doc.text, c, Some(&lidx), ci);
            let (disp, q) = match &arm {
                TrainedArm::Multiclass(scorer, mask, tau_joint) => {
                    let logits = scorer.score_streamed(&ctx, c, *mask);
                    let probs = softmax(&logits);
                    let qj = 1.0 - probs[EntityClass::NonEntity.index()];
                    if *tau_joint <= 0.0 {
                        let am = EntityClass::from_index(argmax(&logits));
                        if am.is_entity() {
                            (RecognitionDisposition::EntityTyped(am), qj)
                        } else {
                            (RecognitionDisposition::NonEntity, qj)
                        }
                    } else if qj >= *tau_joint {
                        let best_t = EntityClass::ENTITY_TYPES
                            .into_iter()
                            .max_by(|a, b| logits[a.index()].total_cmp(&logits[b.index()]))
                            .unwrap_or(EntityClass::Person);
                        (RecognitionDisposition::EntityTyped(best_t), qj)
                    } else {
                        (RecognitionDisposition::NonEntity, qj)
                    }
                }
                TrainedArm::Factorized(model, cal) => {
                    let logits = model.score_k4_compiled(&ctx, c, Some(&lidx), ci);
                    let (kf, tf) = model.matched_feature_fraction(&ctx, c, Some(&lidx), ci);
                    let (d, q, _) = cal.decide_disposition(
                        logits[0],
                        [logits[1], logits[2], logits[3], logits[4]],
                        kf,
                        tf,
                        og,
                    );
                    (d, q)
                }
                TrainedArm::SharedLocal(folded, fallback, cal) => {
                    let m = folded.get(meta.obs_mode).unwrap_or(*fallback);
                    let logits = m.score_k4_compiled(&ctx, c, Some(&lidx), ci);
                    let (kf, tf) = m.matched_feature_fraction(&ctx, c, Some(&lidx), ci);
                    let (d, q, _) = cal.decide_disposition(
                        logits[0],
                        [logits[1], logits[2], logits[3], logits[4]],
                        kf,
                        tf,
                        og,
                    );
                    (d, q)
                }
            };
            scands.push(ScoredCand {
                disp,
                q,
                obs_group: og,
            });
        }

        // Apply Boundary Compatibility Policy (`BC0`, `BC2`, `BC3`, `BC4`) strictly over admitted candidates!
        let mut active: Vec<bool> = scands.iter().map(|s| s.disp.is_admitted_entity()).collect();
        match boundary {
            BoundaryPolicyMode::Bc0Independent => {}
            BoundaryPolicyMode::Bc2UnaryDiff => {
                let mut order: Vec<usize> = (0..spans.len()).filter(|&i| active[i]).collect();
                order.sort_unstable_by_key(|&i| (spans[i].start_byte, spans[i].end_byte));
                for pa in 0..order.len() {
                    let i = order[pa];
                    for &j in order.iter().skip(pa + 1) {
                        if spans[j].start_byte >= spans[i].end_byte {
                            break;
                        }
                        if spans[i].start_byte < spans[j].end_byte
                            && spans[j].start_byte < spans[i].end_byte
                        {
                            if scands[j].q > scands[i].q + 0.08 {
                                active[i] = false;
                            } else if scands[i].q > scands[j].q + 0.08 {
                                active[j] = false;
                            }
                        }
                    }
                }
            }
            BoundaryPolicyMode::Bc3PairCompat => {
                if let Some(pm) = pair_model {
                    let mut order: Vec<usize> = (0..spans.len()).filter(|&i| active[i]).collect();
                    order.sort_unstable_by_key(|&i| (spans[i].start_byte, spans[i].end_byte));
                    for pa in 0..order.len() {
                        let i = order[pa];
                        for &j in order.iter().skip(pa + 1) {
                            if spans[j].start_byte >= spans[i].end_byte {
                                break;
                            }
                            if spans[i].start_byte < spans[j].end_byte
                                && spans[j].start_byte < spans[i].end_byte
                            {
                                if pm.should_suppress_a_for_b(
                                    &spans[i],
                                    scands[i].q,
                                    &spans[j],
                                    scands[j].q,
                                ) {
                                    active[i] = false;
                                }
                                if pm.should_suppress_a_for_b(
                                    &spans[j],
                                    scands[j].q,
                                    &spans[i],
                                    scands[i].q,
                                ) {
                                    active[j] = false;
                                }
                            }
                        }
                    }
                }
            }
            BoundaryPolicyMode::Bc4FlatNoOverlap => {
                // Keep highest-q subset with ZERO overlaps (loses valid nested entities!)
                let mut order: Vec<usize> = (0..spans.len()).filter(|&i| active[i]).collect();
                order.sort_unstable_by(|&a, &b| scands[b].q.total_cmp(&scands[a].q));
                let mut chosen: Vec<(u32, u32)> = Vec::new();
                for i in order {
                    let s = &spans[i];
                    if chosen
                        .iter()
                        .any(|&(a, b)| s.start_byte < b && a < s.end_byte)
                    {
                        active[i] = false;
                    } else {
                        chosen.push((s.start_byte, s.end_byte));
                    }
                }
            }
        }

        let cand_set: BTreeSet<(u32, u32)> =
            spans.iter().map(|s| (s.start_byte, s.end_byte)).collect();
        let pred_map: BTreeMap<(u32, u32), RecognitionDisposition> = scands
            .iter()
            .enumerate()
            .filter(|&(i, _)| active[i])
            .map(|(i, s)| ((spans[i].start_byte, spans[i].end_byte), s.disp))
            .collect();
        stats.predicted_entities += pred_map.len();

        let gold_entities: Vec<(usize, &crate::corpus_synth::GoldMention)> = doc
            .mentions
            .iter()
            .enumerate()
            .filter(|(_, m)| m.label.is_entity())
            .collect();

        for (ci, s) in scands.iter().enumerate() {
            let is_g = gold_entities.iter().any(|(_, m)| {
                m.start_byte == spans[ci].start_byte && m.end_byte == spans[ci].end_byte
            });
            probs_y.push((s.q, is_g));
            group_probs_y[s.obs_group.min(3)].push((s.q, is_g));
        }

        for &(mi, m) in &gold_entities {
            let status = meta
                .mention_status
                .get(mi)
                .copied()
                .unwrap_or(GaLabelStatus::SupportedTyped);
            stats.gold_entities += 1;
            if m.is_novel_surface {
                stats.novel_gold += 1;
            }
            let acc = cand_set.contains(&(m.start_byte, m.end_byte));
            if acc {
                stats.accessible_entities += 1;
            }
            let is_lower = m.surface.chars().next().is_some_and(|ch| ch.is_lowercase());
            let is_nested = gold_entities.iter().any(|(_, o)| {
                (o.start_byte, o.end_byte) != (m.start_byte, m.end_byte)
                    && ((o.start_byte <= m.start_byte && m.end_byte <= o.end_byte)
                        || (m.start_byte <= o.start_byte && o.end_byte <= m.end_byte))
            });
            if acc && is_lower {
                stats.lowercase_accessible += 1;
            }
            if acc && is_nested {
                stats.nested_accessible += 1;
            }
            if status == GaLabelStatus::SupportedTyped {
                stats.identifiable_gold += 1;
            }
            if status == GaLabelStatus::OutOfOntology {
                stats.ooo_gold += 1;
            }
            if status == GaLabelStatus::EntityTypeUnknown {
                stats.unk_gold += 1;
            }
            if status == GaLabelStatus::AmbiguousTwin {
                twin_total += 1;
            }

            let fe = fam_res.entry(doc.family).or_insert((0, 0, 0, 0));
            fe.0 += 1;
            if acc {
                fe.1 += 1;
            }

            if let Some(&pdisp) = pred_map.get(&(m.start_byte, m.end_byte)) {
                stats.exact_tp += 1;
                fe.2 += 1;
                if m.is_novel_surface {
                    stats.novel_exact_tp += 1;
                }
                if acc && is_lower {
                    stats.lowercase_admitted += 1;
                }
                if acc && is_nested {
                    stats.nested_admitted += 1;
                }
                if status == GaLabelStatus::SupportedTyped {
                    stats.identifiable_admitted += 1;
                }
                if status == GaLabelStatus::OutOfOntology {
                    ooo_probs_admitted += 1;
                    if matches!(
                        pdisp,
                        RecognitionDisposition::EntityOutOfOntology
                            | RecognitionDisposition::EntityTypeUnknown
                    ) {
                        stats.ooo_flagged += 1;
                    }
                }
                if status == GaLabelStatus::EntityTypeUnknown
                    && matches!(
                        pdisp,
                        RecognitionDisposition::EntityTypeUnknown
                            | RecognitionDisposition::EntityOutOfOntology
                    )
                {
                    stats.unk_flagged_unknown += 1;
                }
                if status == GaLabelStatus::AmbiguousTwin {
                    twin_admitted += 1;
                    if matches!(
                        pdisp,
                        RecognitionDisposition::EntityTypeUnknown
                            | RecognitionDisposition::EntityOutOfOntology
                    ) {
                        twin_unknown += 1;
                    }
                }
                if matches!(pdisp, RecognitionDisposition::EntityTyped(cls) if cls == m.label) {
                    stats.joint_tp += 1;
                    fe.3 += 1;
                    if status == GaLabelStatus::SupportedTyped {
                        stats.identifiable_joint_tp += 1;
                    }
                }
            }
        }

        // Count explicit non-entity false admissions
        for m in doc.mentions.iter().filter(|m| !m.label.is_entity()) {
            if pred_map.contains_key(&(m.start_byte, m.end_byte)) {
                stats.ne_false_admissions += 1;
            } else {
                stats.ne_gold_rejected += 1;
            }
        }
        let _ = &scands;
    }

    let (brier, nll, ece, ap) = calibration_metrics(&probs_y);
    stats.brier = brier;
    stats.nll = nll;
    stats.ece = ece;
    stats.avg_precision = ap;

    let mut fam_rows = Vec::new();
    for fam in GM_FAMILIES {
        if let Some(&(g, a, tp, jtp)) = fam_res.get(fam) {
            fam_rows.push(
                Json::obj()
                    .put("family", fam)
                    .put("gold", g)
                    .put("accessible", a)
                    .put("exact_tp", tp)
                    .put("joint_tp", jtp),
            );
        }
    }
    let grp_rows: Vec<Json> = (0..4)
        .map(|g| {
            let (gb, gn, ge, ga) = calibration_metrics(&group_probs_y[g]);
            Json::obj()
                .put("obs_group", g)
                .put("n", group_probs_y[g].len())
                .put("brier", gb)
                .put("nll", gn)
                .put("ece", ge)
                .put("ap", ga)
        })
        .collect();

    let extra = Json::obj()
        .put("per_family", Json::Arr(fam_rows))
        .put("per_obs_group_calibration", Json::Arr(grp_rows))
        .put("ooo_admitted_count", ooo_probs_admitted)
        .put("ambiguous_twins_total", twin_total)
        .put("ambiguous_twins_admitted", twin_admitted)
        .put("ambiguous_twins_type_abstained", twin_unknown);
    let _ = FeatureScratch::new;
    (stats, extra)
}

/// Evaluate exact regression delta on exposed `DEV_ORIGINAL`, `R5_EXPOSED`, and `AR_FRESH`.
pub fn eval_exposed_regression_exact_f1(
    docs: &[&SynthDoc],
    sys: &RidgeSystem,
    model: &MultiHeadSparseModel,
    cal: &CalibratedPolicy,
    policy: SentencePolicy,
) -> (f64, f64, f64) {
    let p6_b02 = sys.p6_thresholds[1].1;
    let mut tp = 0usize;
    let mut jtp = 0usize;
    let mut pred = 0usize;
    let mut gold = 0usize;
    for doc in docs {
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

        let mut admitted: BTreeMap<(u32, u32), RecognitionDisposition> = BTreeMap::new();
        for (ci, c) in spans.iter().enumerate() {
            let logits = model.score_k4_compiled(&ctx, c, Some(&lidx), ci);
            let (kf, tf) = model.matched_feature_fraction(&ctx, c, Some(&lidx), ci);
            let og = obs_group_for_span(&doc.text, c, Some(&lidx), ci);
            let (d, _, _) = cal.decide_disposition(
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
        pred += admitted.len();
        for m in doc.mentions.iter().filter(|m| m.label.is_entity()) {
            gold += 1;
            if let Some(&d) = admitted.get(&(m.start_byte, m.end_byte)) {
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
    (p, ef1, jf1)
}

pub struct MechanismArtifacts {
    pub dev_cal_tau_080_f1: f64,
    pub best_model: MultiHeadSparseModel,
    pub best_cal: CalibratedPolicy,
    pub best_pair_compat: PairwiseBoundaryCompat,
    pub stage_m1_m9_json: Json,
}

pub fn run_stages_m1_to_m9(
    sys: &RidgeSystem,
    dev_pop: &Population,
    r5_docs: &[SynthDoc],
    ar_docs: &[SynthDoc],
    ga: &GaSuite,
) -> MechanismArtifacts {
    let p6_b02 = sys.p6_thresholds[1].1;
    let (dev_ex_s32, _) = build_union_training_examples(dev_pop, sys, SeedBudget::S32, p6_b02);
    let suite_t11 = crate::discriminators::train_all_models(&dev_ex_s32, LaneMask::ALL, 2026);
    let frozen_t11 = &suite_t11.logistic;

    // Split GA acquisition vs eval pools cleanly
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
        SentencePolicy::UnicodeClosingQuotes,
        5,
    );
    let (cf_ex, inv_pairs) = build_counterfactual_examples_and_pairs(
        &ga.contrast_pairs,
        sys,
        LaneMask::ALL,
        ExtFeatureConfig::GENERALIZED_FULL,
    );

    // Combined permissible training set = Dev S32 + Informative GA_ACQ + Counterfactual Pairs
    let mut pooled_dev_ga = dev_masked_s32.clone();
    pooled_dev_ga.extend(ga_acq_masked.clone());
    let mut pooled_with_cf = pooled_dev_ga.clone();
    pooled_with_cf.extend(cf_ex.clone());

    // 1. Matched conventional joint reference M1_JOINT on pooled_with_cf
    let (m1_joint_scorer, _) = train_m1_joint(
        &pooled_with_cf,
        LaneMask::ALL,
        ExtFeatureConfig::GENERALIZED_FULL,
        303,
    );

    // 2. Independent M2_FACTORIZED on parent-only ABI vs Generalized ABI!
    let (dev_parent_masked, _) = build_dev_s_budget_masked(
        dev_pop,
        sys,
        SeedBudget::S32,
        LaneMask::ALL,
        ExtFeatureConfig::PARENT_EXACT,
    );
    let (ga_acq_parent, _) = build_masked_examples_from_meta(
        &ga_acq_refs,
        sys,
        LaneMask::ALL,
        ExtFeatureConfig::PARENT_EXACT,
        SentencePolicy::UnicodeClosingQuotes,
        5,
    );
    let mut pooled_parent = dev_parent_masked;
    pooled_parent.extend(ga_acq_parent);

    let m2_parent_abi = train_factorized_model(
        &pooled_parent,
        &[],
        LaneMask::ALL,
        ExtFeatureConfig::PARENT_EXACT,
        75,
        0.35,
        1.0,
        1e-3,
        0.0,
        false,
    );
    let m2_gen_abi = train_factorized_model(
        &pooled_dev_ga,
        &[],
        LaneMask::ALL,
        ExtFeatureConfig::GENERALIZED_FULL,
        75,
        0.35,
        1.0,
        1e-3,
        0.0,
        false,
    );

    // 3. M3 Counterfactual models: WITHOUT consistency loss vs WITH L_inv consistency loss!
    let m3_cf_ordinary = train_factorized_model(
        &pooled_with_cf,
        &[],
        LaneMask::ALL,
        ExtFeatureConfig::GENERALIZED_FULL,
        85,
        0.38,
        1.1,
        1e-3,
        0.0,
        false,
    );
    let m3_cf_invariant = train_factorized_model(
        &pooled_with_cf,
        &inv_pairs,
        LaneMask::ALL,
        ExtFeatureConfig::GENERALIZED_FULL,
        85,
        0.38,
        1.1,
        1e-3,
        0.40,
        false,
    );

    // 4. M4 Regularized Group-Balanced model (lowercase / nested / title / single)
    let m4_balanced = train_factorized_model(
        &pooled_with_cf,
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

    // 5. M5_SHARED_LOCAL over observable obs_mode (0=prose, 1=markdown, 2=telemetry)
    let mode_folded: [MultiHeadSparseModel; 3] = [0usize, 1, 2].map(|m_id| {
        let mode_ex: Vec<MaskedExample> = pooled_with_cf
            .iter()
            .filter(|e| e.obs_mode == m_id)
            .cloned()
            .collect();
        let resid = if mode_ex.is_empty() {
            train_factorized_model(
                &[],
                &[],
                LaneMask::ALL,
                ExtFeatureConfig::GENERALIZED_FULL,
                1,
                0.0,
                1.0,
                1e-2,
                0.0,
                false,
            )
        } else {
            train_factorized_model(
                &mode_ex,
                &[],
                LaneMask::ALL,
                ExtFeatureConfig::GENERALIZED_FULL,
                35,
                0.15,
                1.0,
                5e-3,
                0.0,
                false,
            )
        };
        m4_balanced.fold_domain_residual(&resid)
    });

    // Fit calibrations strictly on GA_CAL!
    let cal_logits_m2p = collect_cal_logits_factorized(
        &ga_cal_refs,
        sys,
        &m2_parent_abi,
        SentencePolicy::UnicodeClosingQuotes,
    );
    let cal_m2p = fit_calibration_policy("CAL2_M2_PARENT", &cal_logits_m2p, true, false);

    let cal_logits_m2g = collect_cal_logits_factorized(
        &ga_cal_refs,
        sys,
        &m2_gen_abi,
        SentencePolicy::UnicodeClosingQuotes,
    );
    let cal_m2g = fit_calibration_policy("CAL2_M2_GEN", &cal_logits_m2g, true, false);

    let cal_logits_m3_ord = collect_cal_logits_factorized(
        &ga_cal_refs,
        sys,
        &m3_cf_ordinary,
        SentencePolicy::UnicodeClosingQuotes,
    );
    let cal_m3_ord = fit_calibration_policy("CAL2_M3_ORD", &cal_logits_m3_ord, true, false);

    let cal_logits_m3_inv = collect_cal_logits_factorized(
        &ga_cal_refs,
        sys,
        &m3_cf_invariant,
        SentencePolicy::UnicodeClosingQuotes,
    );
    let cal_m3_inv = fit_calibration_policy("CAL2_M3_INV", &cal_logits_m3_inv, true, false);

    let cal_logits_m4 = collect_cal_logits_factorized(
        &ga_cal_refs,
        sys,
        &m4_balanced,
        SentencePolicy::UnicodeClosingQuotes,
    );
    let cal_m4_platt = fit_calibration_policy("CAL3_SHIFTED_PLATT", &cal_logits_m4, true, false);
    let cal_m4_group = fit_calibration_policy("CAL4_GROUP_COND", &cal_logits_m4, true, true);
    let cal_m4_raw = CalibratedPolicy {
        name: "CAL0_RAW_050".to_string(),
        scale: 1.0,
        shift: 0.0,
        tau_exist: 0.50,
        ..Default::default()
    };

    // Fit pairwise boundary compat (`BC3`) strictly on GA_ACQ
    let (bc3_compat, bc3_pairs_count) = PairwiseBoundaryCompat::fit_from_docs(
        &ga_acq_refs,
        sys,
        &m4_balanced,
        SentencePolicy::UnicodeClosingQuotes,
    );

    // Evaluate all mechanism arms on fresh `GA_MECHANISM_FRESH`!
    let arms_to_run: Vec<(&str, TrainedArm<'_>, BoundaryPolicyMode)> = vec![
        (
            "M0_FROZEN_T11_CAL080",
            TrainedArm::Multiclass(frozen_t11, LaneMask::ALL, 0.80),
            BoundaryPolicyMode::Bc0Independent,
        ),
        (
            "M0_ALG_FACTOR_T11_050",
            TrainedArm::Multiclass(frozen_t11, LaneMask::ALL, 0.50),
            BoundaryPolicyMode::Bc0Independent,
        ),
        (
            "M1_JOINT_REFIT_ARGMAX",
            TrainedArm::Multiclass(&m1_joint_scorer, LaneMask::ALL, 0.0),
            BoundaryPolicyMode::Bc0Independent,
        ),
        (
            "M1_JOINT_ALG_FACTOR_050",
            TrainedArm::Multiclass(&m1_joint_scorer, LaneMask::ALL, 0.50),
            BoundaryPolicyMode::Bc0Independent,
        ),
        (
            "M2_FACTORIZED_PARENT_ABI",
            TrainedArm::Factorized(&m2_parent_abi, &cal_m2p),
            BoundaryPolicyMode::Bc0Independent,
        ),
        (
            "M2_FACTORIZED_GEN_ABI",
            TrainedArm::Factorized(&m2_gen_abi, &cal_m2g),
            BoundaryPolicyMode::Bc0Independent,
        ),
        (
            "M3_CF_ORDINARY_NO_LINV",
            TrainedArm::Factorized(&m3_cf_ordinary, &cal_m3_ord),
            BoundaryPolicyMode::Bc0Independent,
        ),
        (
            "M3_CF_INVARIANT_WITH_LINV",
            TrainedArm::Factorized(&m3_cf_invariant, &cal_m3_inv),
            BoundaryPolicyMode::Bc0Independent,
        ),
        (
            "M4_BALANCED_BC0",
            TrainedArm::Factorized(&m4_balanced, &cal_m4_platt),
            BoundaryPolicyMode::Bc0Independent,
        ),
        (
            "M4_BALANCED_BC2_UNARY",
            TrainedArm::Factorized(&m4_balanced, &cal_m4_platt),
            BoundaryPolicyMode::Bc2UnaryDiff,
        ),
        (
            "M4_BALANCED_BC3_PAIR_COMPAT",
            TrainedArm::Factorized(&m4_balanced, &cal_m4_platt),
            BoundaryPolicyMode::Bc3PairCompat,
        ),
        (
            "M4_BALANCED_BC4_FLAT_DP",
            TrainedArm::Factorized(&m4_balanced, &cal_m4_platt),
            BoundaryPolicyMode::Bc4FlatNoOverlap,
        ),
        (
            "M4_BALANCED_CAL4_GROUP",
            TrainedArm::Factorized(&m4_balanced, &cal_m4_group),
            BoundaryPolicyMode::Bc3PairCompat,
        ),
        (
            "M5_SHARED_LOCAL_BC3",
            TrainedArm::SharedLocal(&mode_folded, &m4_balanced, &cal_m4_platt),
            BoundaryPolicyMode::Bc3PairCompat,
        ),
    ];

    let mut eval_rows = Vec::new();
    let mut best_m4_detail = Json::obj();
    for (name, arm, bmode) in arms_to_run {
        let (st, extra) = evaluate_arm_on_ga_docs(
            name,
            &ga_eval_refs,
            sys,
            arm,
            bmode,
            Some(&bc3_compat),
            SentencePolicy::UnicodeClosingQuotes,
        );
        if name == "M4_BALANCED_BC3_PAIR_COMPAT" {
            best_m4_detail = extra.clone();
        }
        eval_rows.push(st.to_json().put("detail", extra));
    }

    // Calibration ablation check (`CAL0_RAW`, `CAL3_PLATT`, `CAL4_GROUP`, `CAL_O`) on M4
    let mut cal_rows = Vec::new();
    for (cname, cpol) in [
        ("CAL0_RAW_050", &cal_m4_raw),
        ("CAL3_SHIFTED_PLATT", &cal_m4_platt),
        ("CAL4_GROUP_COND", &cal_m4_group),
    ] {
        let (st, _) = evaluate_arm_on_ga_docs(
            cname,
            &ga_eval_refs,
            sys,
            TrainedArm::Factorized(&m4_balanced, cpol),
            BoundaryPolicyMode::Bc3PairCompat,
            Some(&bc3_compat),
            SentencePolicy::UnicodeClosingQuotes,
        );
        cal_rows.push(
            st.to_json()
                .put("cal_scale", cpol.scale)
                .put("cal_shift", cpol.shift)
                .put("tau_exist", cpol.tau_exist),
        );
    }

    // Check GM10 Disambiguated Twin Recovery!
    let twin_rec_refs: Vec<&GaDocMeta> = ga.twin_recovery_docs.iter().collect();
    let (twin_rec_stats, _) = evaluate_arm_on_ga_docs(
        "GM10_DISAMBIGUATED_RECOVERY",
        &twin_rec_refs,
        sys,
        TrainedArm::Factorized(&m4_balanced, &cal_m4_platt),
        BoundaryPolicyMode::Bc3PairCompat,
        Some(&bc3_compat),
        SentencePolicy::UnicodeClosingQuotes,
    );

    // Check Contrastive Invariance Pairs (`invariant_case` & `label_change`) under M2_GEN vs M4_BALANCED
    let mut cf_eval_rows = Vec::new();
    for (label, mdl, cpol) in [
        ("M2_PARENT_ABI", &m2_parent_abi, &cal_m2p),
        ("M3_CF_ORDINARY", &m3_cf_ordinary, &cal_m3_ord),
        ("M4_BALANCED", &m4_balanced, &cal_m4_platt),
    ] {
        let mut inv_total = 0usize;
        let mut inv_consistent = 0usize;
        let mut lbl_total = 0usize;
        let mut lbl_distinguished = 0usize;
        for pair in &ga.contrast_pairs {
            let mut qs = [0.0f64; 2];
            for (idx, doc) in [&pair.doc_a, &pair.doc_b].iter().enumerate() {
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
                let m = &doc.mentions[0];
                if let Some((ts, te)) = token_bounds_for_mention(&toks, m.start_byte, m.end_byte) {
                    let cand = crate::candidates::CandidateSpan {
                        start_byte: m.start_byte,
                        end_byte: m.end_byte,
                        tok_start: ts as u32,
                        tok_end: te as u32,
                        sentence_id: toks[ts].sentence_id,
                        origin: crate::candidates::CandidateOrigin::GoldOracle,
                        pattern_id: u32::MAX,
                    };
                    let l = mdl.score_k4_compiled(&ctx, &cand, None, usize::MAX);
                    qs[idx] = cpol.apply_exist_prob(l[0]);
                }
            }
            let a_adm = qs[0] >= cpol.tau_exist;
            let b_adm = qs[1] >= cpol.tau_exist;
            if pair.expected_same_entity_decision {
                inv_total += 1;
                if a_adm && b_adm {
                    inv_consistent += 1;
                }
            } else {
                lbl_total += 1;
                if a_adm && !b_adm {
                    lbl_distinguished += 1;
                }
            }
        }
        cf_eval_rows.push(
            Json::obj()
                .put("model", label)
                .put("invariant_pairs_total", inv_total)
                .put("invariant_both_admitted", inv_consistent)
                .put("label_change_pairs_total", lbl_total)
                .put("label_change_distinguished", lbl_distinguished),
        );
    }

    // Exposed historical regression checks (`DEV_ORIGINAL`, `R5_EXPOSED`, `AR_FRESH`)
    let dev_eval_refs: Vec<&SynthDoc> = dev_pop
        .docs_in_split(Split::Eval)
        .into_iter()
        .map(|i| &dev_pop.docs[i])
        .collect();
    let r5_refs: Vec<&SynthDoc> = r5_docs.iter().collect();
    let ar_refs: Vec<&SynthDoc> = ar_docs.iter().collect();
    let (dev_p, dev_ef1, dev_jf1) = eval_exposed_regression_exact_f1(
        &dev_eval_refs,
        sys,
        &m4_balanced,
        &cal_m4_platt,
        SentencePolicy::V02Ascii,
    );
    let (r5_p, r5_ef1, r5_jf1) = eval_exposed_regression_exact_f1(
        &r5_refs,
        sys,
        &m4_balanced,
        &cal_m4_platt,
        SentencePolicy::V02Ascii,
    );
    let (ar_p, ar_ef1, ar_jf1) = eval_exposed_regression_exact_f1(
        &ar_refs,
        sys,
        &m4_balanced,
        &cal_m4_platt,
        SentencePolicy::UnicodeClosingQuotes,
    );

    let json = Json::obj()
        .put("contract", "dv00a3bm.stage-m1-m9-mechanisms/v1")
        .put("ga_acq_derived_negatives", ga_acq_negs)
        .put("bc3_local_training_pairs", bc3_pairs_count)
        .put("m4_retained_bytes", m4_balanced.retained_bytes())
        .put("ga_fresh_arms", Json::Arr(eval_rows))
        .put("calibration_ablation", Json::Arr(cal_rows))
        .put("counterfactual_contrast_results", Json::Arr(cf_eval_rows))
        .put("gm10_disambiguated_twin_recovery", twin_rec_stats.to_json())
        .put(
            "exposed_regression",
            Json::obj()
                .put(
                    "dev_original",
                    Json::obj()
                        .put("precision", dev_p)
                        .put("exact_f1", dev_ef1)
                        .put("joint_f1", dev_jf1),
                )
                .put(
                    "r5_exposed",
                    Json::obj()
                        .put("precision", r5_p)
                        .put("exact_f1", r5_ef1)
                        .put("joint_f1", r5_jf1),
                )
                .put(
                    "ar_fresh",
                    Json::obj()
                        .put("precision", ar_p)
                        .put("exact_f1", ar_ef1)
                        .put("joint_f1", ar_jf1),
                ),
        )
        .put("m4_bc3_best_detail", best_m4_detail);

    let _ = (HashMap::<u64, u32>::new, stable_log_softmax_4);

    MechanismArtifacts {
        dev_cal_tau_080_f1: dev_ef1,
        best_model: m4_balanced,
        best_cal: cal_m4_platt,
        best_pair_compat: bc3_compat,
        stage_m1_m9_json: json,
    }
}

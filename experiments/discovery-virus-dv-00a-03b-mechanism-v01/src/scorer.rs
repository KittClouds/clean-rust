//! Independent Exact-Span Scorer, Cohort/Family Residuals, Risk-Coverage Evaluator,
//! Accessibility Funnel, and 5,000-resample Paired Root Bootstrap Uncertainty Engine.

use std::collections::{BTreeMap, BTreeSet};

use crate::calibration::CalibratedThresholds;
use crate::candidates::{
    enumerate_exhaustive_1_to_6, extract_native_candidates, oracle_gold_candidates,
    CandidateOrigin, CandidateSpan, NativeProposer,
};
use crate::corpus_synth::{Cohort, EntityClass, Population, Split, FAMILIES};
use crate::discriminators::{argmax, score_margin, softmax, ModelKind, TrainedSuite};
use crate::features::{build_idf_table, DocContext, FeatureScratch};
use crate::json::Json;
use crate::token::SentencePolicy;

#[derive(Clone, Debug, Default)]
pub struct SpanCounts {
    pub gold: usize,
    pub predicted: usize,
    pub tp_unlabeled: usize,
    pub tp_joint: usize,
    pub span_matched_gold_entities: usize,
    pub cond_type_correct: usize,
}

impl SpanCounts {
    pub fn precision(&self) -> f64 {
        if self.predicted == 0 {
            0.0
        } else {
            self.tp_unlabeled as f64 / self.predicted as f64
        }
    }

    pub fn recall(&self) -> f64 {
        if self.gold == 0 {
            0.0
        } else {
            self.tp_unlabeled as f64 / self.gold as f64
        }
    }

    pub fn f1(&self) -> f64 {
        let (p, r) = (self.precision(), self.recall());
        if p + r == 0.0 {
            0.0
        } else {
            2.0 * p * r / (p + r)
        }
    }

    pub fn joint_precision(&self) -> f64 {
        if self.predicted == 0 {
            0.0
        } else {
            self.tp_joint as f64 / self.predicted as f64
        }
    }

    pub fn joint_recall(&self) -> f64 {
        if self.gold == 0 {
            0.0
        } else {
            self.tp_joint as f64 / self.gold as f64
        }
    }

    pub fn joint_f1(&self) -> f64 {
        let (p, r) = (self.joint_precision(), self.joint_recall());
        if p + r == 0.0 {
            0.0
        } else {
            2.0 * p * r / (p + r)
        }
    }

    pub fn cond_typing_acc(&self) -> f64 {
        if self.span_matched_gold_entities == 0 {
            0.0
        } else {
            self.cond_type_correct as f64 / self.span_matched_gold_entities as f64
        }
    }
}

#[derive(Clone, Debug)]
pub struct AccessibilityMetrics {
    pub total_gold_mentions: usize,
    pub total_gold_entities: usize,
    pub native_accessible_mentions: usize,
    pub native_slot_only_accessible: usize,
    pub train_lex_accessible: usize,
    pub exhaustive_accessible_mentions: usize,
    pub native_avg_candidates_per_doc: f64,
    pub exhaustive_avg_candidates_per_doc: f64,
    pub per_cohort: [(Cohort, usize, usize, usize); 4], // (cohort, gold, native, exhaustive)
    pub per_family: Vec<(String, usize, usize, usize)>,
}

pub fn measure_accessibility(
    pop: &Population,
    proposer: &NativeProposer,
    policy: SentencePolicy,
) -> AccessibilityMetrics {
    let eval_docs = pop.docs_in_split(Split::Eval);
    let mut total_gold = 0usize;
    let mut total_entities = 0usize;
    let mut nat_acc = 0usize;
    let mut slot_acc = 0usize;
    let mut lex_acc = 0usize;
    let mut exh_acc = 0usize;
    let mut tot_nat_cands = 0usize;
    let mut tot_exh_cands = 0usize;

    let mut cohort_stats = [(0usize, 0usize, 0usize); 4];
    let mut fam_stats: BTreeMap<&str, (usize, usize, usize)> = BTreeMap::new();

    for &di in &eval_docs {
        let doc = &pop.docs[di];
        let (toks, _, cands) = extract_native_candidates(proposer, &doc.text, policy);
        let exh = enumerate_exhaustive_1_to_6(&toks);
        tot_nat_cands += cands.len();
        tot_exh_cands += exh.len();

        let f_entry = fam_stats.entry(doc.family).or_insert((0, 0, 0));
        for m in &doc.mentions {
            total_gold += 1;
            if m.label.is_entity() {
                total_entities += 1;
            }
            let hit_any = cands
                .iter()
                .any(|c| c.start_byte == m.start_byte && c.end_byte == m.end_byte);
            let hit_slot = cands.iter().any(|c| {
                c.start_byte == m.start_byte
                    && c.end_byte == m.end_byte
                    && c.origin == CandidateOrigin::NativeSlot
            });
            let hit_lex = cands.iter().any(|c| {
                c.start_byte == m.start_byte
                    && c.end_byte == m.end_byte
                    && c.origin == CandidateOrigin::TrainLexicon
            });
            let hit_exh = exh
                .iter()
                .any(|c| c.start_byte == m.start_byte && c.end_byte == m.end_byte);

            if hit_any {
                nat_acc += 1;
            }
            if hit_slot {
                slot_acc += 1;
            }
            if hit_lex {
                lex_acc += 1;
            }
            if hit_exh {
                exh_acc += 1;
            }

            let ci = match m.cohort {
                Cohort::FsFc => 0,
                Cohort::FsUc => 1,
                Cohort::UsFc => 2,
                Cohort::UsUc => 3,
            };
            cohort_stats[ci].0 += 1;
            if hit_any {
                cohort_stats[ci].1 += 1;
            }
            if hit_exh {
                cohort_stats[ci].2 += 1;
            }

            f_entry.0 += 1;
            if hit_any {
                f_entry.1 += 1;
            }
            if hit_exh {
                f_entry.2 += 1;
            }
        }
    }

    let n_docs = eval_docs.len().max(1) as f64;
    AccessibilityMetrics {
        total_gold_mentions: total_gold,
        total_gold_entities: total_entities,
        native_accessible_mentions: nat_acc,
        native_slot_only_accessible: slot_acc,
        train_lex_accessible: lex_acc,
        exhaustive_accessible_mentions: exh_acc,
        native_avg_candidates_per_doc: tot_nat_cands as f64 / n_docs,
        exhaustive_avg_candidates_per_doc: tot_exh_cands as f64 / n_docs,
        per_cohort: [
            (
                Cohort::FsFc,
                cohort_stats[0].0,
                cohort_stats[0].1,
                cohort_stats[0].2,
            ),
            (
                Cohort::FsUc,
                cohort_stats[1].0,
                cohort_stats[1].1,
                cohort_stats[1].2,
            ),
            (
                Cohort::UsFc,
                cohort_stats[2].0,
                cohort_stats[2].1,
                cohort_stats[2].2,
            ),
            (
                Cohort::UsUc,
                cohort_stats[3].0,
                cohort_stats[3].1,
                cohort_stats[3].2,
            ),
        ],
        per_family: FAMILIES
            .iter()
            .map(|&f| {
                let s = fam_stats.get(f).copied().unwrap_or((0, 0, 0));
                (f.to_string(), s.0, s.1, s.2)
            })
            .collect(),
    }
}

#[derive(Clone, Debug)]
pub struct ModelEvalReport {
    pub name: String,
    pub mode: &'static str, // "native_candidates" | "gold_oracle"
    pub overall: SpanCounts,
    pub novel_gold: usize,
    pub novel_predicted: usize,
    pub novel_tp: usize,
    pub singleton_gold: usize,
    pub singleton_tp: usize,
    pub nonentity_total_eval: usize,
    pub nonentity_false_admissions: usize,
    pub cohorts: [(Cohort, SpanCounts); 4],
    pub families: Vec<(String, SpanCounts, usize, usize)>, // (family, counts, nonentity_tot, nonentity_fa)
    pub per_root_counts: BTreeMap<String, SpanCounts>,
    pub risk_coverage: Vec<(f64, f64, f64, f64, f64, usize)>, // (target_cov, actual_cov, abstention, exact_f1, joint_f1, nonentity_fa)
}

impl ModelEvalReport {
    pub fn novel_precision(&self) -> f64 {
        if self.novel_predicted == 0 {
            0.0
        } else {
            self.novel_tp as f64 / self.novel_predicted as f64
        }
    }

    pub fn novel_recall(&self) -> f64 {
        if self.novel_gold == 0 {
            0.0
        } else {
            self.novel_tp as f64 / self.novel_gold as f64
        }
    }

    pub fn singleton_recall(&self) -> f64 {
        if self.singleton_gold == 0 {
            0.0
        } else {
            self.singleton_tp as f64 / self.singleton_gold as f64
        }
    }

    pub fn nonentity_far(&self) -> f64 {
        if self.nonentity_total_eval == 0 {
            0.0
        } else {
            self.nonentity_false_admissions as f64 / self.nonentity_total_eval as f64
        }
    }
}

/// Evaluate unconditioned native A1 baseline (predicts every native candidate as a generic entity).
pub fn evaluate_a1_native_baseline(
    pop: &Population,
    proposer: &NativeProposer,
    policy: SentencePolicy,
) -> ModelEvalReport {
    evaluate_internal(
        pop,
        proposer,
        None,
        None,
        "A1_NATIVE_BASELINE",
        "native_candidates",
        policy,
        None,
    )
}

pub fn evaluate_model(
    pop: &Population,
    proposer: &NativeProposer,
    suite: &TrainedSuite,
    model: ModelKind,
    cal: Option<&CalibratedThresholds>,
    gold_oracle: bool,
    policy: SentencePolicy,
) -> ModelEvalReport {
    evaluate_internal(
        pop,
        proposer,
        Some((suite, model)),
        cal,
        model.as_str(),
        if gold_oracle {
            "gold_oracle"
        } else {
            "native_candidates"
        },
        policy,
        Some(gold_oracle),
    )
}

#[allow(clippy::too_many_arguments)]
fn evaluate_internal(
    pop: &Population,
    proposer: &NativeProposer,
    trained: Option<(&TrainedSuite, ModelKind)>,
    cal: Option<&CalibratedThresholds>,
    name: &str,
    mode: &'static str,
    policy: SentencePolicy,
    gold_oracle_opt: Option<bool>,
) -> ModelEvalReport {
    let gold_oracle = gold_oracle_opt.unwrap_or(false);
    let idf = build_idf_table(
        &proposer.df,
        proposer.vocab.base_len(),
        proposer.total_train_docs,
    );
    let mut non_eval_norm_surfaces = BTreeSet::new();
    for doc in &pop.docs {
        if doc.split != Split::Eval {
            for m in &doc.mentions {
                non_eval_norm_surfaces.insert(crate::normalize::normalize(&m.surface));
            }
        }
    }
    let eval_docs = pop.docs_in_split(Split::Eval);
    let mut scratch = FeatureScratch::new();

    let mut overall = SpanCounts::default();
    let mut novel_gold = 0usize;
    let mut novel_predicted = 0usize;
    let mut novel_tp = 0usize;
    let mut singleton_gold = 0usize;
    let mut singleton_tp = 0usize;
    let mut nonentity_total_eval = 0usize;
    let mut nonentity_false_admissions = 0usize;

    let mut cohorts: [SpanCounts; 4] = Default::default();
    let mut fam_map: BTreeMap<&str, (SpanCounts, usize, usize)> = BTreeMap::new();
    let mut root_map: BTreeMap<String, SpanCounts> = BTreeMap::new();

    // Also collect per-candidate `(margin, pred_entity, is_tp_unlabeled, is_tp_joint, is_nonentity_gold)` for CAL-frozen risk-coverage!
    let mut cal_eval_records: Vec<(f64, bool, bool, bool, bool)> = Vec::new();
    let mut total_eval_cands = 0usize;

    for &di in &eval_docs {
        let doc = &pop.docs[di];
        let (toks, sents, native_cands) = extract_native_candidates(proposer, &doc.text, policy);
        let cands: Vec<CandidateSpan> = if gold_oracle {
            oracle_gold_candidates(doc, &toks)
                .into_iter()
                .map(|(c, _)| c)
                .collect()
        } else {
            native_cands
        };

        let ctx = DocContext::build(
            &doc.text,
            &toks,
            &sents,
            proposer.vocab.base_len(),
            &idf,
            &proposer.vocab,
        );

        let f_entry = fam_map
            .entry(doc.family)
            .or_insert((SpanCounts::default(), 0, 0));
        let r_entry = root_map.entry(doc.root_id.clone()).or_default();

        let mut gold_ent_set: BTreeSet<(u32, u32)> = BTreeSet::new();
        for m in &doc.mentions {
            let ci = match m.cohort {
                Cohort::FsFc => 0,
                Cohort::FsUc => 1,
                Cohort::UsFc => 2,
                Cohort::UsUc => 3,
            };
            if m.label.is_entity() {
                gold_ent_set.insert((m.start_byte, m.end_byte));
                overall.gold += 1;
                cohorts[ci].gold += 1;
                f_entry.0.gold += 1;
                r_entry.gold += 1;
                if m.is_novel_surface {
                    novel_gold += 1;
                }
                if m.is_singleton {
                    singleton_gold += 1;
                }
            } else {
                nonentity_total_eval += 1;
                f_entry.1 += 1;
            }
        }

        // Document primary cohort for unlabeled negative predictions (variant index).
        let doc_cohort = doc.mentions.first().map_or(Cohort::FsFc, |m| m.cohort);
        let doc_ci = match doc_cohort {
            Cohort::FsFc => 0,
            Cohort::FsUc => 1,
            Cohort::UsFc => 2,
            Cohort::UsUc => 3,
        };

        for cand in cands {
            total_eval_cands += 1;
            let (pred_class, margin) = if let Some((suite, model)) = trained {
                let logits = suite.score_candidate_with_scratch(model, &ctx, &cand, &mut scratch);
                let pred = EntityClass::from_index(argmax(&logits));
                let temp = cal.map_or(1.0, |c| c.temperature);
                let scaled = [
                    logits[0] / temp,
                    logits[1] / temp,
                    logits[2] / temp,
                    logits[3] / temp,
                    logits[4] / temp,
                ];
                let probs = softmax(&scaled);
                (pred, score_margin(&probs))
            } else {
                // Unconditioned baseline A1_NATIVE predicts PERSON (generic entity admit all spans).
                (EntityClass::Person, 1.0)
            };

            let matched_gold = doc
                .mentions
                .iter()
                .find(|m| m.start_byte == cand.start_byte && m.end_byte == cand.end_byte);
            let is_gold_nonentity = matched_gold.is_some_and(|m| !m.label.is_entity());
            let is_gold_entity = matched_gold.is_some_and(|m| m.label.is_entity());

            let pred_is_ent = pred_class.is_entity();
            if pred_is_ent {
                overall.predicted += 1;
                f_entry.0.predicted += 1;
                r_entry.predicted += 1;
                let pred_ci = matched_gold.map_or(doc_ci, |m| match m.cohort {
                    Cohort::FsFc => 0,
                    Cohort::FsUc => 1,
                    Cohort::UsFc => 2,
                    Cohort::UsUc => 3,
                });
                cohorts[pred_ci].predicted += 1;
                let cand_surface_norm = crate::normalize::normalize(
                    doc.text
                        .get(cand.start_byte as usize..cand.end_byte as usize)
                        .unwrap_or(""),
                );
                let is_pred_novel = !non_eval_norm_surfaces.contains(&cand_surface_norm);
                if is_pred_novel {
                    novel_predicted += 1;
                }
            }

            if is_gold_nonentity && pred_is_ent {
                nonentity_false_admissions += 1;
                f_entry.2 += 1;
            }

            let mut tp_u = false;
            let mut tp_j = false;
            if let Some(m) = matched_gold {
                if m.label.is_entity() && pred_is_ent {
                    tp_u = true;
                    let ci = match m.cohort {
                        Cohort::FsFc => 0,
                        Cohort::FsUc => 1,
                        Cohort::UsFc => 2,
                        Cohort::UsUc => 3,
                    };
                    overall.tp_unlabeled += 1;
                    overall.span_matched_gold_entities += 1;
                    cohorts[ci].tp_unlabeled += 1;
                    cohorts[ci].span_matched_gold_entities += 1;
                    f_entry.0.tp_unlabeled += 1;
                    f_entry.0.span_matched_gold_entities += 1;
                    r_entry.tp_unlabeled += 1;
                    r_entry.span_matched_gold_entities += 1;

                    if m.is_novel_surface {
                        novel_tp += 1;
                    }
                    if m.is_singleton {
                        singleton_tp += 1;
                    }
                    if pred_class == m.label {
                        tp_j = true;
                        overall.tp_joint += 1;
                        overall.cond_type_correct += 1;
                        cohorts[ci].tp_joint += 1;
                        cohorts[ci].cond_type_correct += 1;
                        f_entry.0.tp_joint += 1;
                        f_entry.0.cond_type_correct += 1;
                        r_entry.tp_joint += 1;
                        r_entry.cond_type_correct += 1;
                    }
                } else if !m.label.is_entity() && !pred_is_ent {
                    // Valid NONENTITY rejection tracked in risk-coverage accuracy cleanly.
                    let _ = is_gold_entity;
                }
            }

            cal_eval_records.push((margin, pred_is_ent, tp_u, tp_j, is_gold_nonentity));
        }
    }

    // Apply CAL-frozen coverage thresholds onto locked Eval without any re-tuning.
    let mut risk_coverage = Vec::new();
    if let Some(cal_tbl) = cal {
        for &(target_cov, cutoff, _, _) in &cal_tbl.curve_cutoffs {
            let mut kept = 0usize;
            let mut pred_ent = 0usize;
            let mut tp_u = 0usize;
            let mut tp_j = 0usize;
            let mut ne_fa = 0usize;
            for &(margin, is_ent, u, j, is_ne) in &cal_eval_records {
                if margin >= cutoff {
                    kept += 1;
                    if is_ent {
                        pred_ent += 1;
                        if u {
                            tp_u += 1;
                        }
                        if j {
                            tp_j += 1;
                        }
                        if is_ne {
                            ne_fa += 1;
                        }
                    }
                }
            }
            let act_cov = kept as f64 / total_eval_cands.max(1) as f64;
            let abst = 1.0 - act_cov;
            let ef1 = span_f1(tp_u, pred_ent, overall.gold);
            let jf1 = span_f1(tp_j, pred_ent, overall.gold);
            risk_coverage.push((target_cov, act_cov, abst, ef1, jf1, ne_fa));
        }
    }

    ModelEvalReport {
        name: name.to_string(),
        mode,
        overall,
        novel_gold,
        novel_predicted,
        novel_tp,
        singleton_gold,
        singleton_tp,
        nonentity_total_eval,
        nonentity_false_admissions,
        cohorts: [
            (Cohort::FsFc, cohorts[0].clone()),
            (Cohort::FsUc, cohorts[1].clone()),
            (Cohort::UsFc, cohorts[2].clone()),
            (Cohort::UsUc, cohorts[3].clone()),
        ],
        families: FAMILIES
            .iter()
            .map(|&f| {
                let (c, nt, nfa) = fam_map.get(f).cloned().unwrap_or_default();
                (f.to_string(), c, nt, nfa)
            })
            .collect(),
        per_root_counts: root_map,
        risk_coverage,
    }
}

#[inline]
fn span_f1(tp: usize, pred: usize, gold: usize) -> f64 {
    if pred == 0 || gold == 0 || tp == 0 {
        return 0.0;
    }
    let p = tp as f64 / pred as f64;
    let r = tp as f64 / gold as f64;
    2.0 * p * r / (p + r)
}

#[derive(Clone, Debug)]
pub struct BootstrapCI {
    pub metric: &'static str,
    pub point_delta: f64,
    pub mean_delta: f64,
    pub ci95_low: f64,
    pub ci95_high: f64,
}

/// 5,000-resample paired root-level bootstrap comparing `lhs` minus `rhs` over all 240 Eval roots.
pub fn paired_root_bootstrap(
    lhs: &ModelEvalReport,
    rhs: &ModelEvalReport,
    resamples: usize,
    seed: u64,
) -> (BootstrapCI, BootstrapCI) {
    let roots: Vec<&String> = lhs.per_root_counts.keys().collect();
    let n = roots.len().max(1);
    let lhs_vec: Vec<&SpanCounts> = roots.iter().map(|k| &lhs.per_root_counts[*k]).collect();
    let rhs_vec: Vec<&SpanCounts> = roots.iter().map(|k| &rhs.per_root_counts[*k]).collect();

    let point_ef1 = lhs.overall.f1() - rhs.overall.f1();
    let point_jf1 = lhs.overall.joint_f1() - rhs.overall.joint_f1();

    let mut deltas_ef1 = Vec::with_capacity(resamples);
    let mut deltas_jf1 = Vec::with_capacity(resamples);
    let mut rng = seed | 1;

    for _ in 0..resamples {
        let (mut l_tp_u, mut l_tp_j, mut l_pr, mut l_g) = (0usize, 0usize, 0usize, 0usize);
        let (mut r_tp_u, mut r_tp_j, mut r_pr, mut r_g) = (0usize, 0usize, 0usize, 0usize);
        for _ in 0..n {
            rng ^= rng >> 12;
            rng ^= rng << 25;
            rng ^= rng >> 27;
            let idx = (rng.wrapping_mul(0x2545_F491_4F6C_DD1D) as usize) % n;
            let lc = lhs_vec[idx];
            let rc = rhs_vec[idx];
            l_tp_u += lc.tp_unlabeled;
            l_tp_j += lc.tp_joint;
            l_pr += lc.predicted;
            l_g += lc.gold;
            r_tp_u += rc.tp_unlabeled;
            r_tp_j += rc.tp_joint;
            r_pr += rc.predicted;
            r_g += rc.gold;
        }
        deltas_ef1.push(span_f1(l_tp_u, l_pr, l_g) - span_f1(r_tp_u, r_pr, r_g));
        deltas_jf1.push(span_f1(l_tp_j, l_pr, l_g) - span_f1(r_tp_j, r_pr, r_g));
    }

    deltas_ef1.sort_by(|a, b| a.total_cmp(b));
    deltas_jf1.sort_by(|a, b| a.total_cmp(b));
    let lo_idx = ((resamples as f64) * 0.025).floor() as usize;
    let hi_idx = ((resamples as f64) * 0.975).ceil() as usize;

    let ef1_ci = BootstrapCI {
        metric: "delta_exact_span_f1",
        point_delta: point_ef1,
        mean_delta: deltas_ef1.iter().sum::<f64>() / resamples.max(1) as f64,
        ci95_low: deltas_ef1[lo_idx.min(deltas_ef1.len() - 1)],
        ci95_high: deltas_ef1[hi_idx.min(deltas_ef1.len() - 1)],
    };
    let jf1_ci = BootstrapCI {
        metric: "delta_joint_typed_f1",
        point_delta: point_jf1,
        mean_delta: deltas_jf1.iter().sum::<f64>() / resamples.max(1) as f64,
        ci95_low: deltas_jf1[lo_idx.min(deltas_jf1.len() - 1)],
        ci95_high: deltas_jf1[hi_idx.min(deltas_jf1.len() - 1)],
    };
    (ef1_ci, jf1_ci)
}

pub fn eval_report_to_json(r: &ModelEvalReport) -> Json {
    Json::obj()
        .put("name", r.name.as_str())
        .put("mode", r.mode)
        .put("exact_precision", r.overall.precision())
        .put("exact_recall", r.overall.recall())
        .put("exact_f1", r.overall.f1())
        .put("joint_typed_precision", r.overall.joint_precision())
        .put("joint_typed_recall", r.overall.joint_recall())
        .put("joint_typed_f1", r.overall.joint_f1())
        .put("conditional_typing_acc", r.overall.cond_typing_acc())
        .put("novel_surface_precision", r.novel_precision())
        .put("novel_surface_recall", r.novel_recall())
        .put("singleton_recall", r.singleton_recall())
        .put("nonentity_eval_total", r.nonentity_total_eval)
        .put("nonentity_false_admissions", r.nonentity_false_admissions)
        .put("nonentity_false_admission_rate", r.nonentity_far())
        .put(
            "cohorts",
            Json::Arr(
                r.cohorts
                    .iter()
                    .map(|(coh, c)| {
                        Json::obj()
                            .put("cohort", coh.as_str())
                            .put("gold", c.gold)
                            .put("predicted", c.predicted)
                            .put("exact_f1", c.f1())
                            .put("joint_typed_f1", c.joint_f1())
                            .put("cond_typing_acc", c.cond_typing_acc())
                    })
                    .collect(),
            ),
        )
        .put(
            "families",
            Json::Arr(
                r.families
                    .iter()
                    .map(|(fam, c, nt, nfa)| {
                        Json::obj()
                            .put("family", fam.as_str())
                            .put("gold", c.gold)
                            .put("predicted", c.predicted)
                            .put("exact_f1", c.f1())
                            .put("joint_typed_f1", c.joint_f1())
                            .put("cond_typing_acc", c.cond_typing_acc())
                            .put("nonentity_total", *nt)
                            .put("nonentity_false_admissions", *nfa)
                    })
                    .collect(),
            ),
        )
        .put(
            "eval_risk_coverage",
            Json::Arr(
                r.risk_coverage
                    .iter()
                    .map(|&(tc, act_cov, abst, ef1, jf1, ne_fa)| {
                        Json::obj()
                            .put("cal_target_coverage", tc)
                            .put("eval_actual_coverage", act_cov)
                            .put("eval_abstention_rate", abst)
                            .put("eval_exact_f1", ef1)
                            .put("eval_joint_typed_f1", jf1)
                            .put("eval_nonentity_false_admissions", ne_fa)
                    })
                    .collect(),
            ),
        )
}

//! R1 — Occurrence-level Admission Residual Atlas.
//!
//! Classifies EVERY false positive and false negative occurrence on locked `Split::Eval`
//! (`960` docs, `S32`) across `A3_LOGISTIC`, `A3_PERCEPTRON`, `A2_GLOBAL_COSINE`, and all
//! four `A4` variants (`A4_GLOBAL`, `A4_CONTEXTUAL`, `A4_BACKOFF`, `A4_BOUNDED`), including
//! whether shifted-boundary FPs co-occur alongside the gold candidate or displace it.

use std::collections::BTreeSet;

use crate::candidates::{extract_native_candidates, NativeProposer};
use crate::corpus_synth::{EntityClass, Population, Split};
use crate::discriminators::{argmax, ModelKind, TrainedSuite};
use crate::features::{build_idf_table, DocContext, FeatureScratch};
use crate::json::Json;
use crate::token::SentencePolicy;

#[derive(Clone, Debug, Default)]
pub struct ResidualStats {
    pub model: String,
    pub gold_entities: usize,
    pub predicted_entities: usize,
    pub tp_joint: usize,
    pub tp_unlabeled: usize,

    // False positive categories (every predicted entity that fails joint exact entity match):
    pub fp_duplicate_output: usize,
    pub fp_conditional_typing_error: usize,
    pub fp_incorrect_admission_gold_nonentity: usize,
    pub fp_left_boundary_expansion: usize,
    pub fp_right_boundary_expansion: usize,
    pub fp_both_sides_expansion: usize,
    pub fp_partial_span: usize,
    pub fp_overlapping_competing: usize,
    pub fp_disjoint_false_positive: usize,

    // Additional occurrence-level diagnostics for boundary FPs:
    pub boundary_fp_cooccurs_with_gold_admitted: usize,
    pub boundary_fp_cooccurs_while_gold_rejected: usize,
    pub boundary_fp_without_gold_in_candidates: usize,

    // False negative categories (every gold entity missed in joint match):
    pub fn_accessibility_loss: usize,
    pub fn_incorrect_entity_rejection: usize,
    pub fn_conditional_typing_error_on_span: usize,

    pub sample_fps: Vec<String>,
    pub sample_fns: Vec<String>,
}

impl ResidualStats {
    pub fn total_fp_joint(&self) -> usize {
        self.fp_duplicate_output
            + self.fp_conditional_typing_error
            + self.fp_incorrect_admission_gold_nonentity
            + self.fp_left_boundary_expansion
            + self.fp_right_boundary_expansion
            + self.fp_both_sides_expansion
            + self.fp_partial_span
            + self.fp_overlapping_competing
            + self.fp_disjoint_false_positive
    }

    pub fn total_fn_joint(&self) -> usize {
        self.fn_accessibility_loss
            + self.fn_incorrect_entity_rejection
            + self.fn_conditional_typing_error_on_span
    }
}

pub fn analyze_model_residuals(
    pop: &Population,
    proposer: &NativeProposer,
    suite: &TrainedSuite,
    model: ModelKind,
    policy: SentencePolicy,
) -> ResidualStats {
    let idf = build_idf_table(
        &proposer.df,
        proposer.vocab.base_len(),
        proposer.total_train_docs,
    );
    let eval_docs = pop.docs_in_split(Split::Eval);
    let mut scratch = FeatureScratch::new();
    let mut stats = ResidualStats {
        model: model.as_str().to_string(),
        ..ResidualStats::default()
    };

    for &di in &eval_docs {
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

        let mut pred_entities: Vec<(u32, u32, EntityClass)> = Vec::new();
        for cand in &cands {
            let logits = suite.score_candidate_with_scratch(model, &ctx, cand, &mut scratch);
            let cls = EntityClass::from_index(argmax(&logits));
            if cls.is_entity() {
                pred_entities.push((cand.start_byte, cand.end_byte, cls));
            }
        }

        let mut seen_preds: BTreeSet<(u32, u32, usize)> = BTreeSet::new();
        let gold_entities: Vec<_> = doc
            .mentions
            .iter()
            .filter(|m| m.label.is_entity())
            .collect();
        let gold_admitted_spans: BTreeSet<(u32, u32)> = pred_entities
            .iter()
            .filter_map(|&(ps, pe, _)| {
                gold_entities
                    .iter()
                    .any(|g| g.start_byte == ps && g.end_byte == pe)
                    .then_some((ps, pe))
            })
            .collect();

        stats.gold_entities += gold_entities.len();
        stats.predicted_entities += pred_entities.len();

        // Audit every predicted entity occurrence.
        for &(ps, pe, pcls) in &pred_entities {
            if !seen_preds.insert((ps, pe, pcls.index())) {
                stats.fp_duplicate_output += 1;
                continue;
            }
            if let Some(exact_m) = doc
                .mentions
                .iter()
                .find(|m| m.start_byte == ps && m.end_byte == pe)
            {
                if exact_m.label.is_entity() {
                    stats.tp_unlabeled += 1;
                    if exact_m.label == pcls {
                        stats.tp_joint += 1;
                    } else {
                        stats.fp_conditional_typing_error += 1;
                        if stats.sample_fps.len() < 8 {
                            stats.sample_fps.push(format!(
                                "[COND_TYPE {} pred={} gold={}] '{}'",
                                doc.doc_id,
                                pcls.as_str(),
                                exact_m.label.as_str(),
                                &doc.text[ps as usize..pe as usize]
                            ));
                        }
                    }
                } else {
                    stats.fp_incorrect_admission_gold_nonentity += 1;
                    if stats.sample_fps.len() < 8 {
                        stats.sample_fps.push(format!(
                            "[NONENTITY_ADMIT {} pred={}] '{}'",
                            doc.doc_id,
                            pcls.as_str(),
                            &doc.text[ps as usize..pe as usize]
                        ));
                    }
                }
                continue;
            }

            // Not an exact match to any gold mention -> classify geometric relation vs overlapping mentions.
            let overlapping: Vec<_> = doc
                .mentions
                .iter()
                .filter(|m| !(pe <= m.start_byte || ps >= m.end_byte))
                .collect();

            if let Some(m) = overlapping.first() {
                let (gs, ge) = (m.start_byte, m.end_byte);
                let mut is_boundary_exp = false;
                if ps < gs && pe == ge {
                    stats.fp_left_boundary_expansion += 1;
                    is_boundary_exp = true;
                } else if ps == gs && pe > ge {
                    stats.fp_right_boundary_expansion += 1;
                    is_boundary_exp = true;
                } else if ps < gs && pe > ge {
                    stats.fp_both_sides_expansion += 1;
                    is_boundary_exp = true;
                } else if ps >= gs && pe <= ge {
                    stats.fp_partial_span += 1;
                    is_boundary_exp = true;
                } else {
                    stats.fp_overlapping_competing += 1;
                }

                if is_boundary_exp {
                    let gold_in_cands =
                        cands.iter().any(|c| c.start_byte == gs && c.end_byte == ge);
                    if !gold_in_cands {
                        stats.boundary_fp_without_gold_in_candidates += 1;
                    } else if gold_admitted_spans.contains(&(gs, ge)) {
                        stats.boundary_fp_cooccurs_with_gold_admitted += 1;
                    } else {
                        stats.boundary_fp_cooccurs_while_gold_rejected += 1;
                    }
                }

                if stats.sample_fps.len() < 8 {
                    let kind = if ps < gs && pe == ge {
                        "LEFT_EXP"
                    } else if ps == gs && pe > ge {
                        "RIGHT_EXP"
                    } else if ps < gs && pe > ge {
                        "BOTH_EXP"
                    } else if ps >= gs && pe <= ge {
                        "PARTIAL"
                    } else {
                        "OVERLAP"
                    };
                    stats.sample_fps.push(format!(
                        "[{kind} {} pred={} vs gold='{}'] '{}'",
                        doc.doc_id,
                        pcls.as_str(),
                        m.surface,
                        doc.text.get(ps as usize..pe as usize).unwrap_or("")
                    ));
                }
            } else {
                stats.fp_disjoint_false_positive += 1;
                if stats.sample_fps.len() < 8 {
                    stats.sample_fps.push(format!(
                        "[DISJOINT {} pred={}] '{}'",
                        doc.doc_id,
                        pcls.as_str(),
                        doc.text.get(ps as usize..pe as usize).unwrap_or("")
                    ));
                }
            }
        }

        // Audit every gold entity mention for FNs.
        for g in &gold_entities {
            let in_cands = cands
                .iter()
                .any(|c| c.start_byte == g.start_byte && c.end_byte == g.end_byte);
            let matching_pred = pred_entities
                .iter()
                .find(|&&(ps, pe, _)| ps == g.start_byte && pe == g.end_byte);
            match matching_pred {
                Some(&(_, _, pcls)) if pcls == g.label => {}
                Some(&(_, _, pcls)) => {
                    stats.fn_conditional_typing_error_on_span += 1;
                    if stats.sample_fns.len() < 8 {
                        stats.sample_fns.push(format!(
                            "[FN_TYPE {} gold={} pred={}] '{}'",
                            doc.doc_id,
                            g.label.as_str(),
                            pcls.as_str(),
                            g.surface
                        ));
                    }
                }
                None if !in_cands => {
                    stats.fn_accessibility_loss += 1;
                    if stats.sample_fns.len() < 8 {
                        stats
                            .sample_fns
                            .push(format!("[FN_ACCESS {}] '{}'", doc.doc_id, g.surface));
                    }
                }
                None => {
                    stats.fn_incorrect_entity_rejection += 1;
                    if stats.sample_fns.len() < 8 {
                        stats.sample_fns.push(format!(
                            "[FN_REJECT {} gold={}] '{}'",
                            doc.doc_id,
                            g.label.as_str(),
                            g.surface
                        ));
                    }
                }
            }
        }
    }

    stats
}

pub fn run_residual_atlas(pop: &Population) -> Json {
    let proposer = crate::candidates::build_native_proposer(
        pop,
        crate::corpus_synth::SeedBudget::S32,
        SentencePolicy::V02Ascii,
    );
    let idf = build_idf_table(
        &proposer.df,
        proposer.vocab.base_len(),
        proposer.total_train_docs,
    );
    let examples = crate::discriminators::build_training_examples(
        pop,
        &proposer,
        &idf,
        crate::corpus_synth::SeedBudget::S32,
        crate::features::LaneMask::ALL,
        SentencePolicy::V02Ascii,
    );
    let suite =
        crate::discriminators::train_all_models(&examples, crate::features::LaneMask::ALL, 101);

    let targets = [
        ModelKind::A3Logistic,
        ModelKind::A3Perceptron,
        ModelKind::A2GlobalCosine,
        ModelKind::A4Global,
        ModelKind::A4Contextual,
        ModelKind::A4Backoff,
        ModelKind::A4Bounded,
    ];

    let rows: Vec<Json> = targets
        .iter()
        .map(|&m| {
            let s = analyze_model_residuals(pop, &proposer, &suite, m, SentencePolicy::V02Ascii);
            Json::obj()
                .put("model", s.model.as_str())
                .put("gold_entities", s.gold_entities)
                .put("predicted_entities", s.predicted_entities)
                .put("tp_joint", s.tp_joint)
                .put("tp_unlabeled", s.tp_unlabeled)
                .put("total_fp_joint", s.total_fp_joint())
                .put("total_fn_joint", s.total_fn_joint())
                .put(
                    "fp_breakdown",
                    Json::obj()
                        .put("duplicate_output", s.fp_duplicate_output)
                        .put("conditional_typing_error", s.fp_conditional_typing_error)
                        .put(
                            "incorrect_admission_gold_nonentity",
                            s.fp_incorrect_admission_gold_nonentity,
                        )
                        .put("left_boundary_expansion", s.fp_left_boundary_expansion)
                        .put("right_boundary_expansion", s.fp_right_boundary_expansion)
                        .put("both_sides_expansion", s.fp_both_sides_expansion)
                        .put("partial_span", s.fp_partial_span)
                        .put("overlapping_competing_span", s.fp_overlapping_competing)
                        .put("disjoint_false_positive", s.fp_disjoint_false_positive),
                )
                .put(
                    "boundary_fp_occurrence_mechanism",
                    Json::obj()
                        .put(
                            "cooccurs_with_gold_admitted",
                            s.boundary_fp_cooccurs_with_gold_admitted,
                        )
                        .put(
                            "cooccurs_while_gold_rejected",
                            s.boundary_fp_cooccurs_while_gold_rejected,
                        )
                        .put(
                            "without_gold_in_candidates",
                            s.boundary_fp_without_gold_in_candidates,
                        ),
                )
                .put(
                    "fn_breakdown",
                    Json::obj()
                        .put("candidate_accessibility_loss", s.fn_accessibility_loss)
                        .put(
                            "incorrect_entity_rejection",
                            s.fn_incorrect_entity_rejection,
                        )
                        .put(
                            "conditional_typing_error_on_span",
                            s.fn_conditional_typing_error_on_span,
                        ),
                )
                .put(
                    "sample_fps",
                    Json::Arr(s.sample_fps.into_iter().map(Json::Str).collect()),
                )
                .put(
                    "sample_fns",
                    Json::Arr(s.sample_fns.into_iter().map(Json::Str).collect()),
                )
        })
        .collect();

    Json::obj()
        .put("contract", "dv00a2r.admission-residual-atlas/v1")
        .put("budget", "S32")
        .put("models", Json::Arr(rows))
}

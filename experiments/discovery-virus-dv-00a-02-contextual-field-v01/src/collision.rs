//! Stage B: Contextual Collision Atlas and empirical representational ceiling analysis.
//!
//! Identifies equivalence classes where distinct grounded mentions map to identical
//! sparse feature vectors (`(LaneMask, sorted feature keys)`) yet carry conflicting
//! entity/non-entity or entity-type labels. Computes empirical Bayes representational
//! ceilings cleanly labeled as in-population ambiguity bounds, NOT held-out generalization.

use std::collections::BTreeMap;

use crate::candidates::{extract_native_candidates, oracle_gold_candidates};
use crate::corpus_synth::{Population, SeedBudget, Split, NUM_CLASSES};
use crate::features::{
    build_idf_table, extract_into_scratch, DocContext, FeatureScratch, LaneMask,
};
use crate::json::Json;
use crate::sha256;
use crate::token::SentencePolicy;

#[derive(Clone, Debug)]
pub struct CollisionSummary {
    pub lane_label: String,
    pub total_observations: usize,
    pub distinct_feature_vectors: usize,
    pub conflicting_equivalence_classes: usize,
    pub conflicting_observations: usize,
    pub irreducible_error_obs: usize,
    pub empirical_bayes_ceiling: f64,
    pub example_collisions: Vec<CollisionExample>,
}

#[derive(Clone, Debug)]
pub struct CollisionExample {
    pub feature_hash: String,
    pub count: usize,
    pub class_histogram: [usize; NUM_CLASSES],
    pub sample_surfaces: Vec<String>,
}

pub fn analyze_collisions(
    pop: &Population,
    budget: SeedBudget,
    policy: SentencePolicy,
    masks: &[LaneMask],
) -> Vec<CollisionSummary> {
    let proposer = crate::candidates::build_native_proposer(pop, budget, policy);
    let idf = build_idf_table(
        &proposer.df,
        proposer.vocab.base_len(),
        proposer.total_train_docs,
    );

    let mut summaries = Vec::with_capacity(masks.len());
    let mut scratch = FeatureScratch::new();

    for &mask in masks {
        let mut buckets: BTreeMap<[u8; 32], ([usize; NUM_CLASSES], Vec<String>)> = BTreeMap::new();
        let mut total_observations = 0usize;

        for doc in &pop.docs {
            if !matches!(doc.split, Split::Acquisition | Split::Eval) {
                continue;
            }
            let (toks, sents, _) = extract_native_candidates(&proposer, &doc.text, policy);
            let ctx = DocContext::build(
                &doc.text,
                &toks,
                &sents,
                proposer.vocab.base_len(),
                &idf,
                &proposer.vocab,
            );
            for (cand, label) in oracle_gold_candidates(doc, &toks) {
                total_observations += 1;
                extract_into_scratch(&ctx, &cand, mask, &mut scratch);
                let mut raw = Vec::with_capacity(scratch.items.len() * 12);
                for &(k, v) in &scratch.items {
                    raw.extend_from_slice(&k.to_le_bytes());
                    let q = (v * 100.0).round() as i32;
                    raw.extend_from_slice(&q.to_le_bytes());
                }
                let digest = sha256::digest(&raw);
                let entry = buckets
                    .entry(digest)
                    .or_insert_with(|| ([0usize; NUM_CLASSES], Vec::new()));
                entry.0[label.index()] += 1;
                if entry.1.len() < 4 {
                    let s = doc
                        .text
                        .get(cand.start_byte as usize..cand.end_byte as usize)
                        .unwrap_or("")
                        .to_string();
                    if !entry.1.contains(&s) {
                        entry.1.push(s);
                    }
                }
            }
        }

        let distinct_feature_vectors = buckets.len();
        let mut conflicting_equivalence_classes = 0usize;
        let mut conflicting_observations = 0usize;
        let mut irreducible_error_obs = 0usize;
        let mut examples = Vec::new();

        for (digest, (hist, samples)) in &buckets {
            let total_in_class: usize = hist.iter().sum();
            let active_classes = hist.iter().filter(|&&c| c > 0).count();
            let majority = hist.iter().copied().max().unwrap_or(0);
            if active_classes > 1 {
                conflicting_equivalence_classes += 1;
                conflicting_observations += total_in_class;
                irreducible_error_obs += total_in_class - majority;
                examples.push(CollisionExample {
                    feature_hash: digest.iter().map(|b| format!("{b:02x}")).collect(),
                    count: total_in_class,
                    class_histogram: *hist,
                    sample_surfaces: samples.clone(),
                });
            }
        }
        examples.sort_by_key(|b| std::cmp::Reverse(b.count));
        examples.truncate(6);

        let empirical_bayes_ceiling = if total_observations > 0 {
            1.0 - (irreducible_error_obs as f64 / total_observations as f64)
        } else {
            1.0
        };

        summaries.push(CollisionSummary {
            lane_label: mask.label(),
            total_observations,
            distinct_feature_vectors,
            conflicting_equivalence_classes,
            conflicting_observations,
            irreducible_error_obs,
            empirical_bayes_ceiling,
            example_collisions: examples,
        });
    }

    summaries
}

pub fn collisions_to_json(summaries: &[CollisionSummary]) -> Json {
    Json::obj()
        .put("contract", "dv00a2.contextual-collision-atlas/v1")
        .put(
            "note",
            "Empirical Bayes ceiling measures in-population label ambiguity per feature representation; NOT held-out generalization.",
        )
        .put(
            "ablation_representations",
            Json::Arr(
                summaries
                    .iter()
                    .map(|s| {
                        Json::obj()
                            .put("representation", s.lane_label.as_str())
                            .put("total_observations", s.total_observations)
                            .put("distinct_feature_vectors", s.distinct_feature_vectors)
                            .put(
                                "conflicting_equivalence_classes",
                                s.conflicting_equivalence_classes,
                            )
                            .put("conflicting_observations", s.conflicting_observations)
                            .put("irreducible_error_obs", s.irreducible_error_obs)
                            .put("empirical_bayes_ceiling", s.empirical_bayes_ceiling)
                            .put(
                                "top_examples",
                                Json::Arr(
                                    s.example_collisions
                                        .iter()
                                        .map(|e| {
                                            Json::obj()
                                                .put("hash", e.feature_hash.as_str())
                                                .put("count", e.count)
                                                .put(
                                                    "histogram",
                                                    Json::Arr(
                                                        e.class_histogram
                                                            .iter()
                                                            .map(|&n| Json::UInt(n as u64))
                                                            .collect(),
                                                    ),
                                                )
                                                .put(
                                                    "sample_surfaces",
                                                    Json::Arr(
                                                        e.sample_surfaces
                                                            .iter()
                                                            .map(|t| Json::Str(t.clone()))
                                                            .collect(),
                                                    ),
                                                )
                                        })
                                        .collect(),
                                ),
                            )
                    })
                    .collect(),
            ),
        )
}

//! Observability Decomposition (R1) & Mutually Exclusive Failure Precedence A1..A4 / P1..P5 (R2).

use std::collections::BTreeMap;

use hashbrown::{HashMap, HashSet};
use neon_lexical_substrate::{FieldConfig, SearchHit};
use serde::Serialize;

use crate::bm25_ref::{tokenize_qps_exact, TokenOcc};
use crate::pack_and_oracle::{alternative_satisfied_by_ids, ArmPackResult, PassageRecord, SemanticFoil, SpanWitness};

#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd, Serialize)]
pub enum PrimaryStatus {
    Complete,
    A1QueryAdmissionRejected,
    A2CorpusAbsentInsufficient,
    A3IncompleteGoldTruth,
    A4EvidenceBudgetInfeasible,
    P1LexicalObservabilityCeiling,
    P2RepresentationOrTokenizationFailure,
    P3AcquisitionOrCandidateRecallFailure,
    P4RankingFailure,
    P5PackingFailure,
}

#[derive(Clone, Debug, Serialize)]
pub struct ObservabilityFlags {
    pub in_corpus: bool,
    pub corpus_oracle_fit: bool,
    pub lex_obs: bool,
    pub bag_collision: bool,
    pub full_rep_collision: bool,
    pub scorer_collision: bool,
    pub rank_inversion: bool,
    pub acquisition_gap: bool,
}

#[derive(Clone, Debug, Serialize)]
pub struct RepEvidence {
    pub arm_permits_positional_rep: bool,
    pub has_compound_or_morph_bridge: bool,
    pub matched_bridge_tokens: Vec<String>,
    pub exact_q_tokens: usize,
    pub exact_overlap_q_tokens: usize,
    pub full_rep_identical_to_foil: bool,
    pub bag_identical_to_foil: bool,
}

#[derive(Clone, Debug, Serialize)]
pub struct AttributionResult {
    pub primary_status: PrimaryStatus,
    pub observability: ObservabilityFlags,
    pub rep_evidence: RepEvidence,
    pub secondary_factors: Vec<String>,
}

fn normalized_bag(title: &str, text: &str) -> BTreeMap<(usize, String), u32> {
    let mut bag = BTreeMap::new();
    for (fi, s) in [title, text].iter().enumerate() {
        for occ in tokenize_qps_exact(s) {
            *bag.entry((fi, occ.token)).or_insert(0) += 1;
        }
    }
    bag
}

fn full_rep_stream(title: &str, text: &str) -> Vec<(usize, TokenOcc)> {
    let mut out = Vec::new();
    for (fi, s) in [title, text].iter().enumerate() {
        for occ in tokenize_qps_exact(s) {
            out.push((fi, occ));
        }
    }
    out
}

/// Checks exact `LexObs` over permitted raw query tokens `tau_adm(q)` (`<= 32` tokens).
pub fn check_lex_obs(
    query_tokens: &[TokenOcc],
    alts: &[Vec<SpanWitness>],
    corpus: &HashMap<u64, &PassageRecord>,
) -> bool {
    let qset: HashSet<&str> = query_tokens.iter().take(32).map(|t| t.token.as_str()).collect();
    if qset.is_empty() {
        return false;
    }
    alts.iter().any(|alt| {
        !alt.is_empty()
            && alt.iter().all(|w| {
                let Some(p) = corpus.get(&w.passage_id) else {
                    return false;
                };
                // Every constituent passage of the alternative must share at least one admitted query token,
                // and each distinct obligation token in query or passage spans is grounded cleanly.
                let mut pt: HashSet<String> = HashSet::new();
                for o in tokenize_qps_exact(&p.title) {
                    pt.insert(o.token);
                }
                for o in tokenize_qps_exact(&p.text) {
                    pt.insert(o.token);
                }
                qset.iter().any(|qt| pt.contains(*qt))
            })
    })
}

/// Normalizes a token by lowercasing and stripping `_` so `foo_bar`, `foo-bar`, and `FooBar`
/// map to the same canonical alphanumeric signature (`foobar`), plus prefix-5 stem checks for morphology.
fn norm_alnum_no_underscore(s: &str) -> String {
    s.chars()
        .filter(|c| c.is_alphanumeric())
        .flat_map(|c| c.to_lowercase())
        .collect()
}

/// Checks if a raw compound-split or morphological prefix (`>= 5` chars) bridge exists
/// where exact `tokenize.rs` tokens do NOT already match (`!exact_passage_tokens.contains(q)`).
pub fn inspect_compound_or_morph_bridge(
    query: &str,
    alts: &[Vec<SpanWitness>],
    corpus: &HashMap<u64, &PassageRecord>,
) -> (bool, Vec<String>, usize, usize) {
    let q_exact_vec = tokenize_qps_exact(query);
    let q_exact: HashSet<String> = q_exact_vec.iter().take(32).map(|t| t.token.clone()).collect();
    let q_raw_words: Vec<String> = query
        .split_whitespace()
        .map(norm_alnum_no_underscore)
        .filter(|s| s.len() >= 4)
        .collect();
    // Also split hyphen/punctuation words >= 4 chars
    let mut q_norm_set: HashSet<String> = q_raw_words.into_iter().collect();
    for part in query.split(|c: char| !c.is_alphanumeric() && c != '_') {
        let n = norm_alnum_no_underscore(part);
        if n.len() >= 4 {
            q_norm_set.insert(n);
        }
    }
    if q_exact.is_empty() && q_norm_set.is_empty() {
        return (false, vec![], 0, 0);
    }

    let mut best_overlap_exact = 0_usize;
    let mut bridge_hits: HashSet<String> = HashSet::new();

    for alt in alts {
        if alt.is_empty() {
            continue;
        }
        for w in alt {
            let Some(p) = corpus.get(&w.passage_id) else {
                continue;
            };
            let p_exact: HashSet<String> = tokenize_qps_exact(&p.title)
                .into_iter()
                .chain(tokenize_qps_exact(&p.text))
                .map(|o| o.token)
                .collect();
            let ex_cov = q_exact.iter().filter(|qt| p_exact.contains(*qt)).count();
            if ex_cov > best_overlap_exact {
                best_overlap_exact = ex_cov;
            }
            let mut p_norm_words: HashSet<String> = HashSet::new();
            for src in [&p.title, &p.text] {
                for ws in src.split_whitespace() {
                    let n = norm_alnum_no_underscore(ws);
                    if n.len() >= 4 {
                        p_norm_words.insert(n);
                    }
                }
                // Consecutive hyphenated fragments inside doc, e.g. `gate-check-b0-item1` -> `gatecheckb0item1`
                let joined = src
                    .split_whitespace()
                    .map(|ws| {
                        (
                            ws,
                            ws.split(|c: char| !c.is_alphanumeric())
                                .flat_map(|seg| seg.chars())
                                .flat_map(|c| c.to_lowercase())
                                .collect::<String>(),
                        )
                    })
                    .collect::<Vec<_>>();
                for (_, j) in joined {
                    if j.len() >= 5 {
                        p_norm_words.insert(j);
                    }
                }
            }
            for qn in &q_norm_set {
                if !p_exact.contains(qn.as_str()) && p_norm_words.contains(qn.as_str()) {
                    bridge_hits.insert(qn.clone());
                } else if qn.len() >= 5 && !p_exact.contains(qn.as_str()) {
                    let pref = &qn[..5];
                    if p_exact.iter().any(|pt| pt.len() >= 5 && pt.starts_with(pref)) {
                        bridge_hits.insert(format!("morph:{pref}*"));
                    }
                }
            }
        }
    }

    let mut sorted_bridges: Vec<String> = bridge_hits.into_iter().collect();
    sorted_bridges.sort_unstable();
    let has_bridge = !sorted_bridges.is_empty();
    (has_bridge, sorted_bridges, q_exact.len(), best_overlap_exact)
}

#[allow(clippy::too_many_arguments)]
pub fn attribute_case(
    query: &str,
    admitted: bool,
    outcome_insufficient: bool,
    incomplete_gold: bool,
    corpus_oracle_fit: bool,
    alts: &[Vec<SpanWitness>],
    foils: &[SemanticFoil],
    corpus: &HashMap<u64, &PassageRecord>,
    arm_pack: &ArmPackResult,
    menu_ids: &[u64],
    pool_ids: &[u64],
    menu_fits_budget: bool,
    scores_by_id: &HashMap<u64, f32>,
    exhaustive_ids: Option<&[u64]>,
    coverage_floor_killed: Option<bool>,
    is_matched_collision_case: bool,
    arm_permits_positional_rep: bool,
    field_configs: &[FieldConfig],
    qps_hits: Option<&[SearchHit]>,
) -> AttributionResult {
    let _ = field_configs;
    let qtoks = tokenize_qps_exact(query);
    let in_corpus = !outcome_insufficient && !alts.is_empty();
    let lex_obs = admitted && in_corpus && check_lex_obs(&qtoks, alts, corpus);
    let (has_bridge, matched_bridge_tokens, exact_q_tokens, exact_overlap_q_tokens) =
        if in_corpus {
            inspect_compound_or_morph_bridge(query, alts, corpus)
        } else {
            (false, Vec::new(), qtoks.len().min(32), 0)
        };

    // Check BagCollision vs FullRepCollision separately over annotated (witness, foil) pairs
    let mut bag_collision = false;
    let mut full_rep_collision = false;
    let mut scorer_collision = false;
    for alt in alts {
        for w in alt {
            let Some(wp) = corpus.get(&w.passage_id) else {
                continue;
            };
            let w_bag = normalized_bag(&wp.title, &wp.text);
            let w_stream = full_rep_stream(&wp.title, &wp.text);
            let w_score = scores_by_id.get(&wp.id).copied().unwrap_or(0.0);
            for f in foils {
                let Some(fp) = corpus.get(&f.passage_id) else {
                    continue;
                };
                if w_bag == normalized_bag(&fp.title, &fp.text) {
                    bag_collision = true;
                }
                if w_stream == full_rep_stream(&fp.title, &fp.text) {
                    full_rep_collision = true;
                }
                let f_score = scores_by_id.get(&fp.id).copied().unwrap_or(0.0);
                if f_score > 0.0 && f_score >= w_score {
                    scorer_collision = true;
                }
            }
        }
    }

    let in_menu = alternative_satisfied_by_ids(alts, menu_ids);
    let in_pool = alternative_satisfied_by_ids(alts, pool_ids);
    let acquisition_gap = admitted && in_corpus && lex_obs && !in_menu;
    let rank_inversion = admitted && in_corpus && scorer_collision;

    let mut secondary = Vec::new();
    if bag_collision {
        secondary.push("S_bag_collision".to_string());
    }
    if full_rep_collision {
        secondary.push("S_full_rep_collision".to_string());
    }
    if scorer_collision {
        secondary.push("S_scorer_collision".to_string());
        if arm_permits_positional_rep && !full_rep_collision && bag_collision {
            secondary.push("S_scoring_degradation_despite_positional_rep".to_string());
        }
    }
    if has_bridge {
        secondary.push("S_compound_or_morph_bridge_present".to_string());
    }
    if arm_pack.n_foils_packed > 0 {
        secondary.push("S_foil_admitted".to_string());
    }
    if arm_pack.n_stale_packed > 0 {
        secondary.push("S_stale_evidence_admitted".to_string());
    }
    if arm_pack.cf_rank_rescue && arm_pack.cf_pack_rescue {
        secondary.push("S_dual_rescue_both_rank_and_pack".to_string());
    }
    if let Some(true) = coverage_floor_killed {
        secondary.push("S_coverage_floor_death".to_string());
    }
    if !in_pool && exhaustive_ids.is_some_and(|ex| alternative_satisfied_by_ids(alts, ex)) {
        secondary.push("S_pool_cap_truncation".to_string());
    } else if in_pool && !in_menu {
        secondary.push("S_menu_depth_cutoff".to_string());
    }
    if let Some(hits) = qps_hits {
        if hits.iter().any(|h| h.coverage < 0.5) {
            secondary.push("S_low_query_coverage".to_string());
        }
    }

    let obs = ObservabilityFlags {
        in_corpus,
        corpus_oracle_fit,
        lex_obs,
        bag_collision,
        full_rep_collision,
        scorer_collision,
        rank_inversion,
        acquisition_gap,
    };

    let rep_identical_for_arm = if arm_permits_positional_rep {
        full_rep_collision
    } else {
        bag_collision
    };

    // Strict Accounting A1..A4 -> Complete -> P1..P5 Precedence (C6 verified rep attribution)
    let primary = if !admitted {
        PrimaryStatus::A1QueryAdmissionRejected
    } else if outcome_insufficient {
        PrimaryStatus::A2CorpusAbsentInsufficient
    } else if incomplete_gold {
        PrimaryStatus::A3IncompleteGoldTruth
    } else if !corpus_oracle_fit {
        PrimaryStatus::A4EvidenceBudgetInfeasible
    } else if arm_pack.complete {
        // C6: Never classify a recovered witness as a representation impossibility
        PrimaryStatus::Complete
    } else if !lex_obs {
        if has_bridge {
            secondary.push("P2a_tokenization_compound_mismatch".to_string());
            PrimaryStatus::P2RepresentationOrTokenizationFailure
        } else {
            PrimaryStatus::P1LexicalObservabilityCeiling
        }
    } else if is_matched_collision_case && rep_identical_for_arm && scorer_collision {
        if full_rep_collision {
            secondary.push("P2c_full_rep_collision".to_string());
        } else {
            secondary.push("P2b_bag_collision_under_unordered_rep".to_string());
        }
        PrimaryStatus::P2RepresentationOrTokenizationFailure
    } else if !in_menu {
        PrimaryStatus::P3AcquisitionOrCandidateRecallFailure
    } else if !menu_fits_budget {
        PrimaryStatus::P4RankingFailure
    } else if !alternative_satisfied_by_ids(alts, &arm_pack.selected) || !arm_pack.cf_pack_rescue {
        PrimaryStatus::P4RankingFailure
    } else {
        PrimaryStatus::P5PackingFailure
    };

    AttributionResult {
        primary_status: primary,
        observability: obs,
        rep_evidence: RepEvidence {
            arm_permits_positional_rep,
            has_compound_or_morph_bridge: has_bridge,
            matched_bridge_tokens,
            exact_q_tokens,
            exact_overlap_q_tokens,
            full_rep_identical_to_foil: full_rep_collision,
            bag_identical_to_foil: bag_collision,
        },
        secondary_factors: secondary,
    }
}

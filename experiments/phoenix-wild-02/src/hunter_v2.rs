//! Proof-Carrying Witness DAG (`PCW_Omega_v2`), evolutionary candidates (`V1`–`V5`),
//! and dual-track (`Ordinary` + `Adversarial`) evaluation harness.

use std::collections::BTreeMap;
use std::time::Instant;

use anyhow::{ensure, Result};
use hashbrown::{HashMap, HashSet};
use phoenix_lexical_qps::{
    DocumentInput, FieldConfig, QpsBuilder, QpsConfig, QpsIndex, SearchHit, SearchScratch,
};
use serde::{Deserialize, Serialize};

use crate::discourse::{
    assess_clause_scoped_role, compile_query_v2, contains_whole_token_cs, CompiledQueryV2,
};
use crate::proof_graph::{
    domain_compatible, extract_edge_features, find_dates_ms, preconditions_compatible,
    LearnedEdgeHead, NodeProfile, TypedEdgeKind, TypedGraphIndex,
};
use crate::schema::{
    Judgment, Outcome, Passage, Query, Shape, Track, Validity, Wild02Split, Workload, BYTE_BUDGET,
    INTERNAL_POOL_CAP, ITEM_BUDGET,
};

pub use phoenix_wild_01::eval::{
    best_obligation_coverage, is_complete_packed, minimum_bytes_in, pack_atomic, pack_std_proxy,
    set_available, witness_passage_recall_counts, FailureClass, PackedResult,
};

#[derive(Clone, Debug)]
pub struct HunterV2Config {
    pub id: String,
    pub description: String,
    pub use_typed_edge_guard: bool,
    pub use_alias_concept_graph: bool,
    pub use_bitemporal_algebra: bool,
    pub use_discourse_attribution: bool,
    pub learned_edge_head: Option<LearnedEdgeHead>,
    pub use_precondition_unifier: bool,
    pub use_counterevidence_audit: bool,
    pub use_obligation_qps: bool,
    pub use_graph_walk: bool,
    pub use_set_cover: bool,
    pub use_atomic_pack_and_prune: bool,
    pub use_kleene_gate: bool,
    pub kleene_tau: f64,
}

impl HunterV2Config {
    pub fn pcw_omega_v2() -> Self {
        Self {
            id: "PCW_Omega_v2".to_string(),
            description: "Proof-Carrying Witness DAG + Bitemporal Algebra + Discourse Attribution + Precondition Unification + Counterevidence Audit".to_string(),
            use_typed_edge_guard: true,
            use_alias_concept_graph: true,
            use_bitemporal_algebra: true,
            use_discourse_attribution: true,
            learned_edge_head: None,
            use_precondition_unifier: true,
            use_counterevidence_audit: true,
            use_obligation_qps: true,
            use_graph_walk: true,
            use_set_cover: true,
            use_atomic_pack_and_prune: true,
            use_kleene_gate: true,
            kleene_tau: 0.75,
        }
    }
}

pub struct WorkspaceV2<'a> {
    pub split: &'a Wild02Split,
    pub index: QpsIndex,
    pub graph: TypedGraphIndex,
    pub corpus: HashMap<u64, &'a Passage>,
    pub judgments: HashMap<&'a str, &'a Judgment>,
}

impl<'a> WorkspaceV2<'a> {
    pub fn build(split: &'a Wild02Split) -> Result<Self> {
        let mut builder = QpsBuilder::new(
            [FieldConfig::new("content", 1.0, 0.75, 0.0)],
            QpsConfig {
                maximum_candidate_pool: INTERNAL_POOL_CAP,
                ..QpsConfig::default()
            },
        )?;
        let mut passages: Vec<_> = split.workload.passages.iter().collect();
        passages.sort_unstable_by_key(|p| p.id);
        let corpus: HashMap<u64, &'a Passage> = passages.iter().map(|&p| (p.id, p)).collect();
        for p in passages {
            builder.insert(DocumentInput {
                external_id: p.id,
                fields: &[&p.text],
            })?;
        }
        let index = builder.build()?;
        let graph = TypedGraphIndex::build(&split.workload.passages);
        let judgments: HashMap<&'a str, &'a Judgment> = split
            .witnesses
            .judgments
            .iter()
            .map(|j| (j.query_id.as_str(), j))
            .collect();
        Ok(Self {
            split,
            index,
            graph,
            corpus,
            judgments,
        })
    }

    pub fn new_scratch(&self) -> SearchScratch {
        SearchScratch::with_document_capacity(self.corpus.len(), 32)
    }
}

#[derive(Clone, Debug)]
pub struct QueryExecV2 {
    pub internal_pool: Vec<u64>,
    pub returned_menu: Vec<u64>,
    pub emitted_order: Vec<u64>,
    pub sufficient_claim: bool,
    pub uses_atomic_pack: bool,
    pub total_ns: u64,
    pub extra_qps_calls: usize,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct TrackDepthMetrics {
    pub track: String,
    pub depth: usize,
    pub total_queries: usize,
    pub answerable_queries: usize,
    pub insufficient_queries: usize,
    pub internal_pool_availability: f64,
    pub menu_availability: f64,
    pub complete_delivery_packed: f64,
    pub complete_delivery_std_proxy: f64,
    pub conditional_delivery_given_fit: f64,
    pub obligation_recall: f64,
    pub sufficiency_offer_rate: f64,
    pub answerable_offer_rate: f64,
    pub false_sufficiency_count: usize,
    pub false_sufficiency_incomplete: usize,
    pub false_sufficiency_insufficient: usize,
    pub false_sufficiency_rate_queries: f64,
    pub false_sufficiency_rate_offers: f64,
    pub insufficient_abstention_rate: f64,
    pub mean_latency_us: f64,
    pub p50_latency_us: f64,
    pub p95_latency_us: f64,
    pub p99_latency_us: f64,
    pub by_regime: Vec<RegimeScoreRow>,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct RegimeScoreRow {
    pub regime: String,
    pub track: String,
    pub queries: usize,
    pub answerable: usize,
    pub menu_available: usize,
    pub complete_packed: usize,
    pub sufficient_claims: usize,
    pub false_sufficiency: usize,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct FailureRecordV2 {
    pub query_id: String,
    pub family: String,
    pub track: Track,
    pub regime: String,
    pub subcase: String,
    pub shape: Shape,
    pub outcome: Outcome,
    pub class: FailureClass,
    pub witness_in_pool: bool,
    pub witness_in_menu: bool,
    pub complete_packed: bool,
    pub complete_std_proxy: bool,
    pub sufficient_claim: bool,
    pub false_sufficiency: bool,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct SystemEvalV2 {
    pub system_id: String,
    pub description: String,
    pub split: String,
    pub artifact_bytes: usize,
    pub tracks: BTreeMap<String, BTreeMap<usize, TrackDepthMetrics>>, // "all" | "ordinary" | "adversarial"
}

fn check_validity_at(v: &Validity, t: i64) -> bool {
    t >= v.from_ms && v.to_ms.is_none_or(|end| t < end)
}

#[derive(Clone, Debug)]
struct CandInfo<'a> {
    id: u64,
    np: &'a NodeProfile,
    score: f64,
    subj_exact: bool,
    obj_exact: bool,
    sibling_only: bool,
    role_aligned: bool,
    valid_match: i8,
    has_revocation: bool,
    is_retroactive: bool,
    superseded_by_retro: bool,
    is_quoted_refuted: bool,
    is_foil_risk: bool,
    is_prior_bounded: bool,
    is_open_replacement: bool,
    byte_cost: usize,
}

type DiscoveryOutcome = (Vec<u64>, Vec<u64>, HashMap<u64, (f64, f64)>, usize);

fn discover_candidates_v2(
    cfg: &HunterV2Config,
    ws: &WorkspaceV2<'_>,
    q: &Query,
    cq: &CompiledQueryV2,
    depth: usize,
    scratch: &mut SearchScratch,
    hits_buf: &mut Vec<SearchHit>,
) -> Result<DiscoveryOutcome> {
    let mut pool_hits = Vec::with_capacity(INTERNAL_POOL_CAP);
    ws.index
        .search_evidence_into(&q.text, depth, scratch, &mut pool_hits)?;
    let internal_pool: Vec<u64> = pool_hits.iter().map(|h| h.external_id).collect();

    if !cfg.use_obligation_qps && !cfg.use_graph_walk {
        let mhits = &pool_hits[..pool_hits.len().min(depth)];
        let menu: Vec<u64> = mhits.iter().map(|h| h.external_id).collect();
        let mut sc = HashMap::with_capacity(menu.len());
        for (rk, h) in mhits.iter().enumerate() {
            sc.insert(h.external_id, (1.0 / (6.0 + rk as f64), h.lexical_score as f64));
        }
        return Ok((internal_pool, menu, sc, 0));
    }

    let mut rrf: HashMap<u64, f64> = HashMap::new();
    let mut lex: HashMap<u64, f64> = HashMap::new();
    let mut extra_calls = 0usize;

    for (rk, h) in pool_hits.iter().take(64).enumerate() {
        let np = &ws.graph.nodes[&h.external_id];
        let auth_m = if np.is_authoritative { 1.35 } else { 0.65 };
        *rrf.entry(h.external_id).or_insert(0.0) += auth_m / (6.0 + rk as f64);
        lex.insert(h.external_id, h.lexical_score as f64);
    }

    if cfg.use_obligation_qps {
        let mut subqs = Vec::new();
        if let Some(s) = &cq.target_subj {
            if let Some(o) = &cq.target_obj {
                subqs.push((format!("{s} {o}"), 0.90));
            } else {
                subqs.push((format!("{s} enacted policy rule"), 0.85));
            }
        }
        match q.shape {
            Shape::Transition => {
                if let Some(s) = &cq.target_subj {
                    subqs.push((format!("{s} prior baseline replaces effective"), 0.80));
                    subqs.push(("schedule decree ratification cutover effective terminates".to_string(), 0.85));
                }
            }
            Shape::Conflict => {
                if let Some(s) = &cq.target_subj {
                    subqs.push((format!("{s} requires mandate prohibits directive"), 0.85));
                }
            }
            Shape::Other => {
                if let Some(s) = &cq.target_subj {
                    subqs.push((format!("{s} cohort placement belongs assigned"), 0.90));
                    subqs.push(("cohort assigned allocation tier dispatch failover".to_string(), 0.85));
                }
            }
            Shape::SingleState => {
                if cq.is_negated {
                    if let Some(s) = &cq.target_subj {
                        subqs.push((format!("{s} denies prohibits rejected revocation"), 0.85));
                    }
                }
            }
        }

        // Counterevidence probe for active SingleState queries
        if cfg.use_counterevidence_audit {
            if let Some(s) = &cq.target_subj {
                subqs.push((format!("{s} emergency bulletin nullifies revokes rescinds abrogates cancels"), 0.90));
            }
        }

        // Alias & high-IDF concept-phrase sub-queries discovered from initial QPS seeds
        if cfg.use_alias_concept_graph {
            let mut extra_terms: Vec<(String, f64)> = Vec::new();
            for h in pool_hits.iter().take(12) {
                let np = &ws.graph.nodes[&h.external_id];
                if !np.is_authoritative {
                    continue;
                }
                for (prim, ali) in &np.discourse.aliases {
                    if cq.target_subj.as_deref() == Some(prim.as_str())
                        || cq.target_subj.as_deref() == Some(ali.as_str())
                    {
                        extra_terms.push((ali.clone(), 1.15));
                        extra_terms.push((format!("{ali} {prim}"), 0.90));
                    }
                }
                if np.codes.is_empty()
                    && cq
                        .target_subj
                        .as_deref()
                        .is_some_and(|s| contains_whole_token_cs(&ws.corpus[&h.external_id].text, s))
                {
                    for ng in np.discourse.concept_ngrams.iter().take(2) {
                        if !extra_terms.iter().any(|(t, _)| t == ng) {
                            extra_terms.push((ng.clone(), 1.05));
                        }
                    }
                }
            }
            subqs.extend(extra_terms.into_iter().take(4));
        }

        for (sq, weight) in subqs {
            extra_calls += 1;
            if ws.index.search_into(&sq, 24, scratch, hits_buf).is_ok() {
                for (rk, h) in hits_buf.iter().enumerate() {
                    let np = &ws.graph.nodes[&h.external_id];
                    let auth_m = if np.is_authoritative { 1.30 } else { 0.65 };
                    *rrf.entry(h.external_id).or_insert(0.0) += (weight * auth_m) / (6.0 + rk as f64);
                    lex.entry(h.external_id)
                        .and_modify(|v| *v = v.max(h.lexical_score as f64))
                        .or_insert(h.lexical_score as f64);
                }
            }
        }
    }

    if cfg.use_graph_walk {
        let mut seeds: Vec<(u64, f64)> = rrf.iter().map(|(&id, &s)| (id, s)).collect();
        seeds.sort_unstable_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));

        let top_seeds: Vec<u64> = seeds
            .into_iter()
            .filter(|(id, _)| {
                let p = ws.corpus[id];
                let np = &ws.graph.nodes[id];
                let ent_ok = cq
                    .target_subj
                    .as_deref()
                    .is_none_or(|e| contains_whole_token_cs(&p.text, e));
                np.is_authoritative && ent_ok
            })
            .take(6)
            .map(|(id, _)| id)
            .collect();

        let seed_set: HashSet<u64> = top_seeds.iter().copied().collect();
        let mut hop1_set: HashSet<u64> = HashSet::new();
        for sid in &top_seeds {
            if let Some(edges) = ws.graph.adj.get(sid) {
                for edge in edges {
                    let allow_edge = if cfg.use_typed_edge_guard {
                        let sym_ok = edge.accepted;
                        let learned_ok = cfg.learned_edge_head.as_ref().is_none_or(|lh| {
                            lh.score(extract_edge_features(
                                &ws.graph.nodes[&edge.from_id],
                                &ws.graph.nodes[&edge.to_id],
                                edge.kind,
                            )) > 0.0
                        });
                        let alias_ok = cfg.use_alias_concept_graph
                            || !matches!(
                                edge.kind,
                                TypedEdgeKind::AliasBridge | TypedEdgeKind::ConceptBridge
                            );
                        let ce_ok = cfg.use_counterevidence_audit
                            || edge.kind != TypedEdgeKind::CounterevidenceLink;
                        sym_ok && learned_ok && alias_ok && ce_ok
                    } else {
                        // Ablated untyped behavior (allows cross-org / cross-domain code edges!)
                        ws.graph.nodes[&edge.to_id].is_authoritative
                            && matches!(
                                edge.kind,
                                TypedEdgeKind::ScopedCodeRef | TypedEdgeKind::TemporalSuccession
                            )
                    };
                    if !allow_edge {
                        continue;
                    }
                    if hop1_set.insert(edge.to_id) {
                        *rrf.entry(edge.to_id).or_insert(0.0) += edge.score;
                        lex.entry(edge.to_id).or_insert(0.0);
                    }
                }
            }
            if cfg.use_counterevidence_audit {
                if let Some(ce_list) = ws.graph.counterevidence_by_target.get(sid) {
                    for &cid in ce_list {
                        *rrf.entry(cid).or_insert(0.0) += 0.28;
                        lex.entry(cid).or_insert(0.0);
                    }
                }
            }
        }

        // For 3-hop code-free concept chains (`p1 -> p2 -> p3`), also probe unseen concept ngrams (`c2`)
        // from 1-hop mid-tier (`/tiers/`) neighbors so `p3` enters the menu via QPS + 2-hop graph boost.
        if cfg.use_alias_concept_graph && q.shape == Shape::Other {
            let mut mid_ngrams: Vec<String> = Vec::new();
            for &h1 in &hop1_set {
                let np1 = &ws.graph.nodes[&h1];
                if !np1.source_bucket.contains("/tiers/") || !np1.codes.is_empty() {
                    continue;
                }
                for ng in &np1.discourse.concept_ngrams {
                    let already_in_seed = top_seeds
                        .iter()
                        .any(|sid| ws.graph.nodes[sid].discourse.concept_ngrams.contains(ng));
                    if !already_in_seed && !mid_ngrams.contains(ng) {
                        mid_ngrams.push(ng.clone());
                    }
                }
            }
            for sq in mid_ngrams.into_iter().take(4) {
                extra_calls += 1;
                if ws.index.search_into(&sq, 24, scratch, hits_buf).is_ok() {
                    for (rk, h) in hits_buf.iter().enumerate() {
                        let np = &ws.graph.nodes[&h.external_id];
                        let auth_m = if np.is_authoritative { 1.30 } else { 0.65 };
                        *rrf.entry(h.external_id).or_insert(0.0) += (1.25 * auth_m) / (6.0 + rk as f64);
                        lex.entry(h.external_id)
                            .and_modify(|v| *v = v.max(h.lexical_score as f64))
                            .or_insert(h.lexical_score as f64);
                    }
                }
            }
        }

        // Hop 2 (DAG-checked & deduplicated: never cycle back to seeds or multiply-boost cliques!)
        let mut hop2_set: HashSet<u64> = HashSet::new();
        for h1 in hop1_set {
            if let Some(edges) = ws.graph.adj.get(&h1) {
                for edge in edges {
                    if seed_set.contains(&edge.to_id) {
                        continue;
                    }
                    let allow = if cfg.use_typed_edge_guard {
                        edge.accepted
                            && edge.kind != TypedEdgeKind::CounterevidenceLink
                            && (cfg.use_alias_concept_graph
                                || !matches!(
                                    edge.kind,
                                    TypedEdgeKind::AliasBridge | TypedEdgeKind::ConceptBridge
                                ))
                    } else {
                        ws.graph.nodes[&edge.to_id].is_authoritative
                            && matches!(
                                edge.kind,
                                TypedEdgeKind::ScopedCodeRef | TypedEdgeKind::TemporalSuccession
                            )
                    };
                    if allow && hop2_set.insert(edge.to_id) {
                        let mult = if edge.kind == TypedEdgeKind::ConceptBridge {
                            0.90
                        } else {
                            0.75
                        };
                        *rrf.entry(edge.to_id).or_insert(0.0) += edge.score * mult;
                        lex.entry(edge.to_id).or_insert(0.0);
                    }
                }
            }
        }
    }

    let mut ranked: Vec<(u64, f64)> = rrf.iter().map(|(&id, &s)| (id, s)).collect();
    ranked.sort_unstable_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    let menu: Vec<u64> = ranked.into_iter().take(depth).map(|(id, _)| id).collect();
    let mut sc = HashMap::with_capacity(menu.len());
    for &id in &menu {
        sc.insert(id, (*rrf.get(&id).unwrap_or(&0.0), *lex.get(&id).unwrap_or(&0.0)));
    }
    Ok((internal_pool, menu, sc, extra_calls))
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum ObSlotV2 {
    PrimaryClaim,
    NegationWitness,
    TransitionPrior,
    TransitionReplacement,
    TransitionCutover,
    ConflictAff,
    ConflictNeg,
    SynLeg1,
    SynLeg2,
    SynLeg3,
}

fn required_slots_v2(q: &Query, cq: &CompiledQueryV2) -> Vec<ObSlotV2> {
    match q.shape {
        Shape::SingleState => {
            if cq.is_negated {
                vec![ObSlotV2::NegationWitness]
            } else {
                vec![ObSlotV2::PrimaryClaim]
            }
        }
        Shape::Transition => vec![
            ObSlotV2::TransitionPrior,
            ObSlotV2::TransitionReplacement,
            ObSlotV2::TransitionCutover,
        ],
        Shape::Conflict => vec![ObSlotV2::ConflictAff, ObSlotV2::ConflictNeg],
        Shape::Other => vec![ObSlotV2::SynLeg1, ObSlotV2::SynLeg2, ObSlotV2::SynLeg3],
    }
}

fn extract_query_domain_tokens(cq: &CompiledQueryV2) -> HashSet<String> {
    cq.domain_tokens.iter().cloned().collect()
}

pub fn execute_hunter_v2(
    cfg: &HunterV2Config,
    ws: &WorkspaceV2<'_>,
    q: &Query,
    depth: usize,
    scratch: &mut SearchScratch,
    hits_buf: &mut Vec<SearchHit>,
) -> Result<QueryExecV2> {
    let t_start = Instant::now();
    let cq = compile_query_v2(q);
    let q_dom = extract_query_domain_tokens(&cq);

    let (internal_pool, returned_menu, scores, extra_calls) =
        discover_candidates_v2(cfg, ws, q, &cq, depth, scratch, hits_buf)?;

    let as_of_ms = q.hints.as_of_ms.or_else(|| {
        if q.shape == Shape::SingleState {
            find_dates_ms(&q.text).first().map(|d| d.1)
        } else {
            None
        }
    });

    // Build Candidate structs with discourse, bitemporal, and revocation metadata
    let mut cands: Vec<CandInfo<'_>> = returned_menu
        .iter()
        .map(|&id| {
            let p = ws.corpus[&id];
            let np = &ws.graph.nodes[&id];
            let &(rrf, lex) = scores.get(&id).unwrap_or(&(0.0, 0.0));

            let subj_exact = cq.target_subj.as_deref().is_some_and(|s| {
                contains_whole_token_cs(&p.text, s)
                    || np.entities.iter().any(|e| e == s)
                    || (cfg.use_alias_concept_graph
                        && np
                            .discourse
                            .aliases
                            .iter()
                            .any(|(pr, al)| pr == s || al == s))
            });
            let obj_exact = cq
                .target_obj
                .as_deref()
                .is_some_and(|o| contains_whole_token_cs(&p.text, o) || np.entities.iter().any(|e| e == o));

            let sibling_only = cq.target_subj.as_deref().is_some_and(|s| {
                !subj_exact
                    && np
                        .entities
                        .iter()
                        .any(|e| e.starts_with(s) && e != s)
            });

            let eff_val = if cfg.use_bitemporal_algebra {
                &np.validity
            } else {
                &p.runtime.validity
            };
            let valid_match = match (as_of_ms, eff_val) {
                (Some(t), Some(v)) if check_validity_at(v, t) => 1,
                (Some(_), Some(_)) => -1,
                _ => 0,
            };

            let (role_score, raw_aligned, rev_flag, by_flag, wrong_rel_flag) =
                if cfg.use_discourse_attribution {
                    let ra = assess_clause_scoped_role(&cq, &np.discourse);
                    (ra.score, ra.aligned, ra.reversed, ra.bystander, ra.wrong_rel)
                } else {
                    (0.0, true, false, false, false)
                };

            let role_aligned = if cfg.use_discourse_attribution
                && cq.target_subj.is_some()
                && cq.target_obj.is_some()
            {
                raw_aligned
            } else {
                true
            };
            let unaligned_binary = cfg.use_discourse_attribution
                && cq.target_subj.is_some()
                && cq.target_obj.is_some()
                && subj_exact
                && obj_exact
                && !role_aligned;

            let is_quoted_refuted = cfg.use_discourse_attribution
                && !np.discourse.refuted_or_quoted_clauses.is_empty()
                && role_score <= 0.0;

            let is_open_replacement = np.validity.as_ref().is_some_and(|v| v.to_ms.is_none())
                && (p.text.to_lowercase().contains("replaces")
                    || p.text.to_lowercase().contains("updated ")
                    || p.text.to_lowercase().contains("supersedes"));
            let is_prior_bounded = !is_open_replacement
                && (np.validity.as_ref().is_some_and(|v| v.to_ms.is_some())
                    || (np.validity.is_none() && p.text.to_lowercase().contains("prior ")));

            let has_revocation = cfg.use_counterevidence_audit
                && ws
                    .graph
                    .counterevidence_by_target
                    .get(&id)
                    .is_some_and(|revs| {
                        revs.iter().any(|rid| {
                            ws.graph.nodes[rid].org_namespace == np.org_namespace
                        })
                    });

            let is_foil_risk = sibling_only
                || !np.is_authoritative
                || np.discourse.is_partial_pending
                || is_quoted_refuted
                || (as_of_ms.is_some() && valid_match == -1)
                || rev_flag
                || by_flag
                || wrong_rel_flag
                || unaligned_binary;

            let mut score = rrf * 3.0 + lex * 0.06 + role_score;
            if unaligned_binary && !rev_flag && !by_flag {
                score -= 3.0;
            }
            if np.is_authoritative {
                score += 2.4;
            } else {
                score -= 3.2;
            }
            if np.discourse.is_partial_pending {
                score -= 2.5;
            }
            if subj_exact {
                score += 1.6;
            }
            if sibling_only {
                score -= 3.5;
            }
            if as_of_ms.is_some() {
                match valid_match {
                    1 => score += 2.6,
                    -1 => score -= 3.2,
                    _ => {}
                }
            }
            if cfg.use_bitemporal_algebra && np.discourse.is_retroactive_correction {
                score += 2.0;
            }
            if has_revocation {
                score -= 3.5;
            }

            CandInfo {
                id,
                np,
                score,
                subj_exact,
                obj_exact,
                sibling_only,
                role_aligned,
                valid_match,
                has_revocation,
                is_retroactive: np.discourse.is_retroactive_correction,
                superseded_by_retro: false,
                is_quoted_refuted,
                is_foil_risk,
                is_prior_bounded,
                is_open_replacement,
                byte_cost: p.text.len() + p.attachment_bytes,
            }
        })
        .collect();

    // Bitemporal retroactive precedence: if two valid candidates cover `as_of_ms` for the same entity/org,
    // mark the one with strictly earlier `asserted_at_ms` as `superseded_by_retro`!
    if cfg.use_bitemporal_algebra && as_of_ms.is_some() {
        let max_asserted: i64 = cands
            .iter()
            .filter(|c| c.np.is_authoritative && c.subj_exact && c.valid_match == 1)
            .map(|c| c.np.asserted_at_ms)
            .max()
            .unwrap_or(0);
        let mut mark_superseded = vec![false; cands.len()];
        for (i, c) in cands.iter().enumerate() {
            if c.np.is_authoritative
                && c.subj_exact
                && c.valid_match == 1
                && c.np.asserted_at_ms < max_asserted
                && cands.iter().any(|other| {
                    other.id != c.id
                        && other.np.is_authoritative
                        && other.subj_exact
                        && other.valid_match == 1
                        && other.np.org_namespace == c.np.org_namespace
                        && (other.is_retroactive || other.np.asserted_at_ms > c.np.asserted_at_ms)
                })
            {
                mark_superseded[i] = true;
            }
        }
        for (i, c) in cands.iter_mut().enumerate() {
            if mark_superseded[i] {
                c.superseded_by_retro = true;
                c.is_foil_risk = true;
                c.score -= 3.8;
            }
        }
    }

    // Also check if a revocation bulletin in `cands` overrides an active `POL-*` candidate (`Adv6`)!
    let mut active_revocations: Vec<usize> = Vec::new();
    if cfg.use_counterevidence_audit {
        for (idx, c) in cands.iter().enumerate() {
            if c.np.discourse.is_revocation_bulletin && c.np.is_authoritative && c.subj_exact {
                active_revocations.push(idx);
            }
        }
        // Mark any candidate targeted by an active revocation bulletin in the same org
        let revoked_codes: HashSet<String> = active_revocations
            .iter()
            .flat_map(|&ri| cands[ri].np.codes.iter().cloned())
            .collect();
        for c in &mut cands {
            if !c.np.discourse.is_revocation_bulletin
                && c.np.codes.iter().any(|code| revoked_codes.contains(code))
            {
                c.has_revocation = true;
                c.is_foil_risk = true;
                c.score -= 4.0;
            }
        }
    }

    // Decide required obligation slots (switching SingleState -> NegationWitness when active negative revocation bulletin applies!)
    let mut slots = required_slots_v2(q, &cq);
    let revocation_triggers_explicit_neg = cfg.use_counterevidence_audit
        && q.shape == Shape::SingleState
        && !active_revocations.is_empty()
        && active_revocations
            .iter()
            .any(|&ri| cands[ri].np.discourse.is_negative_ruling && cands[ri].obj_exact);
    if revocation_triggers_explicit_neg {
        slots = vec![ObSlotV2::NegationWitness];
    }

    let mut covered = vec![false; slots.len()];
    let mut chosen: Vec<usize> = Vec::new();
    let mut rem_bytes = BYTE_BUDGET;

    let edge_or_bridge_ok = |prev: &CandInfo<'_>, cur: &CandInfo<'_>| -> bool {
        if cfg.use_typed_edge_guard {
            if prev.np.org_namespace != cur.np.org_namespace {
                return false;
            }
            if !domain_compatible(prev.np, cur.np) {
                return false;
            }
            if prev.np.discourse.is_partial_pending || cur.np.discourse.is_partial_pending {
                return false;
            }
            if !prev.np.is_authoritative || !cur.np.is_authoritative {
                return false;
            }
        }
        if cfg.use_precondition_unifier
            && !preconditions_compatible(&prev.np.discourse.preconditions, &cur.np.discourse.preconditions)
        {
            return false;
        }
        if let Some(lh) = &cfg.learned_edge_head {
            let kind = ws
                .graph
                .adj
                .get(&prev.id)
                .and_then(|es| es.iter().find(|e| e.to_id == cur.id))
                .map_or(TypedEdgeKind::ScopedCodeRef, |e| e.kind);
            if lh.score(extract_edge_features(prev.np, cur.np, kind)) <= 0.0 {
                return false;
            }
        }
        // Check structural connection: shared code OR alias/concept bridge (strictly for code-free passages) OR contiguous temporal edge
        let code_link = prev.np.codes.iter().any(|c| cur.np.codes.contains(c));
        let code_free_pair = prev.np.codes.is_empty() && cur.np.codes.is_empty();
        let alias_link = cfg.use_alias_concept_graph
            && (prev.np.codes.is_empty() || cur.np.codes.is_empty())
            && (prev
                .np
                .discourse
                .aliases
                .iter()
                .any(|(pr, al)| cur.np.entities.contains(pr) || cur.np.entities.contains(al))
                || cur
                    .np
                    .discourse
                    .aliases
                    .iter()
                    .any(|(pr, al)| prev.np.entities.contains(pr) || prev.np.entities.contains(al)));
        let concept_link = cfg.use_alias_concept_graph
            && code_free_pair
            && prev
                .np
                .discourse
                .concept_ngrams
                .iter()
                .any(|g| cur.np.discourse.concept_ngrams.contains(g));
        let shared_entity_or_alias = prev
            .np
            .entities
            .iter()
            .any(|e| cur.np.entities.contains(e))
            || alias_link;
        let temporal_link = shared_entity_or_alias
            && match (&prev.np.validity, &cur.np.validity) {
                (Some(va), Some(vb)) => va.to_ms == Some(vb.from_ms) || vb.to_ms == Some(va.from_ms),
                _ => false,
            };
        code_link || alias_link || concept_link || temporal_link
    };

    let candidate_matches_slot = |c: &CandInfo<'_>, slot: ObSlotV2, chosen_refs: &[&CandInfo<'_>]| -> f64 {
        if !c.np.is_authoritative || c.sibling_only || c.has_revocation || c.superseded_by_retro || c.is_quoted_refuted {
            return 0.0;
        }
        if cfg.use_typed_edge_guard {
            if c.np.discourse.is_partial_pending {
                return 0.0;
            }
            if !q_dom.is_empty() && !c.np.domain_sig.is_empty() && !q_dom.iter().any(|t| c.np.domain_sig.contains(t)) {
                // Allow revocation negative bulletins or cutovers only if domain matches or is empty
                if slot != ObSlotV2::NegationWitness {
                    return 0.0;
                }
            }
        }
        if cfg.use_precondition_unifier
            && chosen_refs.iter().any(|prev| {
                !preconditions_compatible(&prev.np.discourse.preconditions, &c.np.discourse.preconditions)
            })
        {
            return 0.0;
        }

        match slot {
            ObSlotV2::PrimaryClaim => {
                if !c.subj_exact || c.valid_match == -1 || c.is_foil_risk || c.np.discourse.is_revocation_bulletin {
                    return 0.0;
                }
                if cq.target_obj.is_some() && (!c.obj_exact || !c.role_aligned) {
                    return 0.0;
                }
                1.0 + c.score.max(0.0) * 0.1
            }
            ObSlotV2::NegationWitness => {
                if !c.subj_exact || !c.np.discourse.is_negative_ruling || c.valid_match == -1 {
                    return 0.0;
                }
                1.2 + c.score.max(0.0) * 0.1
            }
            ObSlotV2::TransitionPrior => {
                if c.is_prior_bounded
                    && !c.np.discourse.is_cutover_notice
                    && (c.subj_exact
                        || (cfg.use_alias_concept_graph
                            && !chosen_refs.is_empty()
                            && chosen_refs.iter().any(|prev| edge_or_bridge_ok(prev, c))))
                {
                    1.5
                } else {
                    0.0
                }
            }
            ObSlotV2::TransitionReplacement => {
                if c.is_open_replacement && !c.np.discourse.is_cutover_notice && c.subj_exact {
                    if chosen_refs.is_empty() || chosen_refs.iter().all(|prev| edge_or_bridge_ok(prev, c)) {
                        1.7
                    } else {
                        0.0
                    }
                } else {
                    0.0
                }
            }
            ObSlotV2::TransitionCutover => {
                if c.np.discourse.is_cutover_notice {
                    if !chosen_refs.is_empty() && chosen_refs.iter().any(|prev| edge_or_bridge_ok(prev, c)) {
                        1.6
                    } else {
                        0.0
                    }
                } else {
                    0.0
                }
            }
            ObSlotV2::ConflictAff => {
                if c.subj_exact && c.np.discourse.is_affirmative_ruling {
                    1.5
                } else {
                    0.0
                }
            }
            ObSlotV2::ConflictNeg => {
                if c.subj_exact && c.np.discourse.is_negative_ruling {
                    if !chosen_refs.is_empty()
                        && chosen_refs.iter().all(|prev| prev.np.source_bucket != c.np.source_bucket)
                    {
                        1.6
                    } else if chosen_refs.is_empty() {
                        0.8
                    } else {
                        0.0
                    }
                } else {
                    0.0
                }
            }
            ObSlotV2::SynLeg1 => {
                let has_bridge = c.np.codes.iter().any(|x| x.starts_with("Cohort-"))
                    || (cfg.use_alias_concept_graph && !c.np.discourse.concept_ngrams.is_empty());
                if c.subj_exact && has_bridge {
                    1.6
                } else {
                    0.0
                }
            }
            ObSlotV2::SynLeg2 => {
                let is_mid_doc = c.np.source_bucket.contains("/tiers/")
                    || (c.np.codes.iter().any(|x| x.starts_with("Cohort-"))
                        && c.np.codes.iter().any(|x| x.starts_with("Tier-")));
                if is_mid_doc
                    && !chosen_refs.is_empty()
                    && chosen_refs.iter().any(|prev| edge_or_bridge_ok(prev, c))
                {
                    1.5
                } else {
                    0.0
                }
            }
            ObSlotV2::SynLeg3 => {
                let is_term_doc = c.np.source_bucket.contains("/exceptions/")
                    || (c.np.codes.iter().any(|x| x.starts_with("Tier-"))
                        && !c.np.codes.iter().any(|x| x.starts_with("Cohort-")));
                if is_term_doc
                    && !c.subj_exact
                    && !chosen_refs.is_empty()
                    && chosen_refs.iter().any(|prev| edge_or_bridge_ok(prev, c))
                {
                    1.4
                } else {
                    0.0
                }
            }
        }
    };

    if cfg.use_set_cover {
        for _step in 0..ITEM_BUDGET {
            let chosen_refs: Vec<&CandInfo<'_>> = chosen.iter().map(|&i| &cands[i]).collect();
            let mut best: Option<(usize, f64)> = None;
            for (idx, c) in cands.iter().enumerate() {
                if chosen.contains(&idx) || c.byte_cost > rem_bytes {
                    continue;
                }
                let mut gain = 0.0;
                for (oi, &slot) in slots.iter().enumerate() {
                    if !covered[oi] {
                        gain += candidate_matches_slot(c, slot, &chosen_refs) * 6.0;
                    }
                }
                if gain <= 0.0 {
                    continue;
                }
                let util = (gain + c.score * 0.35) / (c.byte_cost as f64 / 1024.0).max(0.5);
                if best.is_none_or(|(_, bu)| util > bu) {
                    best = Some((idx, util));
                }
            }
            if let Some((bidx, _)) = best {
                let chosen_refs: Vec<&CandInfo<'_>> = chosen.iter().map(|&i| &cands[i]).collect();
                for (oi, &slot) in slots.iter().enumerate() {
                    if !covered[oi] && candidate_matches_slot(&cands[bidx], slot, &chosen_refs) > 0.5 {
                        covered[oi] = true;
                    }
                }
                rem_bytes -= cands[bidx].byte_cost;
                chosen.push(bidx);
                if covered.iter().all(|&x| x) {
                    break;
                }
            } else {
                break;
            }
        }
    }

    // Check bitemporal gap on Transition chains
    let mut unbridged_temporal_gap = false;
    if cfg.use_bitemporal_algebra && q.shape == Shape::Transition && chosen.len() >= 2 {
        let mut priors = chosen
            .iter()
            .filter_map(|&i| cands[i].np.validity.as_ref().and_then(|v| v.to_ms));
        let mut repls = chosen.iter().filter_map(|&i| {
            cands[i]
                .np
                .validity
                .as_ref()
                .filter(|v| v.to_ms.is_none())
                .map(|v| v.from_ms)
        });
        if let (Some(end_p), Some(start_r)) = (priors.next(), repls.next()) {
            if end_p < start_r {
                unbridged_temporal_gap = true;
            }
        }
    }

    // Check alias reachability for TransitionPrior when `Prior` only uses legacy alias (`ent_alias`)
    let mut rest: Vec<usize> = (0..cands.len()).filter(|i| !chosen.contains(i)).collect();
    rest.sort_unstable_by(|&a, &b| cands[b].score.total_cmp(&cands[a].score).then_with(|| cands[a].id.cmp(&cands[b].id)));

    let mut emitted_order: Vec<u64> = chosen.iter().map(|&i| cands[i].id).collect();
    if cfg.use_atomic_pack_and_prune {
        if !cfg.use_set_cover {
            let max_pad = if cfg.use_set_cover { 4 } else { ITEM_BUDGET };
            for idx in rest {
                if emitted_order.len() >= max_pad {
                    break;
                }
                let c = &cands[idx];
                if c.byte_cost <= rem_bytes {
                    rem_bytes -= c.byte_cost;
                    emitted_order.push(c.id);
                }
            }
        }
        if emitted_order.is_empty() {
            if let Some(&first) = returned_menu.first() {
                emitted_order.push(first);
            }
        }
    } else {
        for idx in rest {
            emitted_order.push(cands[idx].id);
        }
    }

    let packed = if cfg.use_atomic_pack_and_prune {
        pack_atomic(&emitted_order, &ws.corpus, ITEM_BUDGET, BYTE_BUDGET)
    } else {
        pack_std_proxy(&emitted_order, &ws.corpus, ITEM_BUDGET, BYTE_BUDGET)
    };

    // Sufficiency Gate (3-valued Kleene Proof Gate)
    let sufficient_claim = if cfg.use_kleene_gate {
        let all_cov = covered.iter().all(|&x| x);
        let all_packed = !chosen.is_empty()
            && chosen.iter().all(|&i| {
                let id = cands[i].id;
                let p = ws.corpus[&id];
                packed.packed_text.contains(&id)
                    && (p.attachment_bytes == 0 || packed.packed_attachments.contains(&id))
            });
        let no_revoked_chosen = !chosen.iter().any(|&i| cands[i].has_revocation);
        let no_bare_revocation_in_scope = !cfg.use_counterevidence_audit
            || q.shape != Shape::SingleState
            || active_revocations.is_empty()
            || revocation_triggers_explicit_neg;
        let time_ok = if q.shape == Shape::SingleState && as_of_ms.is_some() {
            chosen.iter().all(|&i| cands[i].valid_match == 1)
        } else {
            true
        };
        let min_chosen = chosen
            .iter()
            .map(|&i| cands[i].score)
            .fold(f64::INFINITY, f64::min);
        let max_foil = cands
            .iter()
            .enumerate()
            .filter(|(i, c)| !chosen.contains(i) && c.is_foil_risk && c.subj_exact && !c.superseded_by_retro)
            .map(|(_, c)| c.score)
            .fold(f64::NEG_INFINITY, f64::max);
        let margin_ok = if max_foil.is_finite() {
            (min_chosen - max_foil) >= cfg.kleene_tau
        } else {
            min_chosen >= cfg.kleene_tau
        };

        all_cov
            && all_packed
            && no_revoked_chosen
            && no_bare_revocation_in_scope
            && !unbridged_temporal_gap
            && time_ok
            && margin_ok
    } else {
        false
    };

    Ok(QueryExecV2 {
        internal_pool,
        returned_menu,
        emitted_order,
        sufficient_claim,
        uses_atomic_pack: cfg.use_atomic_pack_and_prune,
        total_ns: t_start.elapsed().as_nanos() as u64,
        extra_qps_calls: extra_calls,
    })
}

pub fn evaluate_v2<F>(
    ws: &WorkspaceV2<'_>,
    system_id: &str,
    description: &str,
    artifact_bytes: usize,
    mut run_q: F,
) -> Result<(SystemEvalV2, Vec<FailureRecordV2>)>
where
    F: FnMut(&Query, usize) -> Result<QueryExecV2>,
{
    let w: &Workload = &ws.split.workload;
    let mut tracks: BTreeMap<String, BTreeMap<usize, TrackDepthMetrics>> = BTreeMap::new();
    for tr_key in ["all", "ordinary", "adversarial"] {
        tracks.insert(tr_key.to_string(), BTreeMap::new());
    }
    let mut primary_records = Vec::with_capacity(w.queries.len());

    for &depth in &w.depths {
        let mut q_records_for_depth = Vec::with_capacity(w.queries.len());
        let mut lat_by_track: HashMap<&'static str, Vec<u64>> = HashMap::new();

        for q in &w.queries {
            let j = ws.judgments[q.id.as_str()];
            let qm = &ws.split.query_meta[q.id.as_str()];
            let exec = run_q(q, depth)?;

            ensure!(
                exec.returned_menu.len() <= depth && exec.internal_pool.len() <= INTERNAL_POOL_CAP,
                "cap violated on {}",
                q.id
            );
            let mset: HashSet<u64> = exec.returned_menu.iter().copied().collect();
            ensure!(
                exec.emitted_order.iter().all(|id| mset.contains(id)),
                "{} emitted item outside returned_menu for {}",
                system_id,
                q.id
            );

            let std_pack = pack_std_proxy(&exec.emitted_order, &ws.corpus, ITEM_BUDGET, BYTE_BUDGET);
            let used_pack = if exec.uses_atomic_pack {
                pack_atomic(&exec.emitted_order, &ws.corpus, ITEM_BUDGET, BYTE_BUDGET)
            } else {
                std_pack.clone()
            };
            ensure!(
                used_pack.packed_text.len() <= ITEM_BUDGET && used_pack.used_bytes <= BYTE_BUDGET,
                "budget violated on {}",
                q.id
            );

            let in_pool = set_available(j, &exec.internal_pool);
            let in_menu = set_available(j, &exec.returned_menu);
            let fits = minimum_bytes_in(j, &exec.returned_menu, &ws.corpus, ITEM_BUDGET)
                .is_some_and(|b| b <= BYTE_BUDGET);
            let comp_packed = is_complete_packed(j, &used_pack);
            let comp_std = is_complete_packed(j, &std_pack);
            let false_suff = exec.sufficient_claim && !comp_packed;

            let class = if j.outcome == Outcome::Insufficient {
                FailureClass::InsufficientInSnapshot
            } else if comp_packed {
                FailureClass::Complete
            } else if !in_menu {
                FailureClass::Discovery
            } else if !fits {
                FailureClass::ContextCannotFit
            } else if !set_available(j, &used_pack.selected)
                && !set_available(j, &used_pack.packed_text)
            {
                FailureClass::Selection
            } else {
                FailureClass::Packing
            };

            let (ob_h, ob_t) = best_obligation_coverage(j, &used_pack);
            lat_by_track.entry("all").or_default().push(exec.total_ns);
            lat_by_track
                .entry(qm.track.as_str())
                .or_default()
                .push(exec.total_ns);

            let rec = FailureRecordV2 {
                query_id: q.id.clone(),
                family: q.family.clone(),
                track: qm.track,
                regime: qm.regime.code().to_string(),
                subcase: qm.subcase.clone(),
                shape: q.shape,
                outcome: j.outcome,
                class,
                witness_in_pool: in_pool,
                witness_in_menu: in_menu,
                complete_packed: comp_packed,
                complete_std_proxy: comp_std,
                sufficient_claim: exec.sufficient_claim,
                false_sufficiency: false_suff,
            };
            if depth == w.primary_depth {
                primary_records.push(rec.clone());
            }
            q_records_for_depth.push((rec, fits, ob_h, ob_t, exec.total_ns));
        }

        for tr_filter in [None, Some(Track::Ordinary), Some(Track::Adversarial)] {
            let tr_key = match tr_filter {
                None => "all",
                Some(Track::Ordinary) => "ordinary",
                Some(Track::Adversarial) => "adversarial",
            };
            let mut tot = 0usize;
            let mut ans = 0usize;
            let mut ins = 0usize;
            let mut pool_av = 0usize;
            let mut menu_av = 0usize;
            let mut comp_p = 0usize;
            let mut comp_s = 0usize;
            let mut fit_c = 0usize;
            let mut cond_c = 0usize;
            let mut ob_h_sum = 0usize;
            let mut ob_t_sum = 0usize;
            let mut suff_cnt = 0usize;
            let mut ans_suff = 0usize;
            let mut fs_inc = 0usize;
            let mut fs_ins = 0usize;
            let mut ins_abstain = 0usize;
            let mut lats = Vec::new();
            let mut reg_map: BTreeMap<String, RegimeScoreRow> = BTreeMap::new();

            for (rec, fits, oh, ot, lat) in &q_records_for_depth {
                if let Some(tf) = tr_filter {
                    if rec.track != tf {
                        continue;
                    }
                }
                tot += 1;
                lats.push(*lat);
                if rec.sufficient_claim {
                    suff_cnt += 1;
                }
                let rrow = reg_map.entry(rec.regime.clone()).or_insert(RegimeScoreRow {
                    regime: rec.regime.clone(),
                    track: rec.track.as_str().to_string(),
                    queries: 0,
                    answerable: 0,
                    menu_available: 0,
                    complete_packed: 0,
                    sufficient_claims: 0,
                    false_sufficiency: 0,
                });
                rrow.queries += 1;
                if rec.sufficient_claim {
                    rrow.sufficient_claims += 1;
                }
                if rec.false_sufficiency {
                    rrow.false_sufficiency += 1;
                }

                if rec.outcome == Outcome::Insufficient {
                    ins += 1;
                    if rec.sufficient_claim {
                        fs_ins += 1;
                    } else {
                        ins_abstain += 1;
                    }
                } else {
                    ans += 1;
                    rrow.answerable += 1;
                    if rec.sufficient_claim {
                        ans_suff += 1;
                    }
                    if rec.false_sufficiency {
                        fs_inc += 1;
                    }
                    if rec.witness_in_pool {
                        pool_av += 1;
                    }
                    if rec.witness_in_menu {
                        menu_av += 1;
                        rrow.menu_available += 1;
                    }
                    if *fits {
                        fit_c += 1;
                        if rec.complete_packed {
                            cond_c += 1;
                        }
                    }
                    if rec.complete_packed {
                        comp_p += 1;
                        rrow.complete_packed += 1;
                    }
                    if rec.complete_std_proxy {
                        comp_s += 1;
                    }
                    ob_h_sum += *oh;
                    ob_t_sum += *ot;
                }
            }
            lats.sort_unstable();
            let n_f = tot.max(1) as f64;
            let (p50, p95, p99, mean) = if lats.is_empty() {
                (0.0, 0.0, 0.0, 0.0)
            } else {
                let p50 = lats[lats.len() / 2] as f64 / 1000.0;
                let p95 = lats[((lats.len() as f64 * 0.95).ceil() as usize)
                    .saturating_sub(1)
                    .min(lats.len() - 1)] as f64
                    / 1000.0;
                let p99 = lats[((lats.len() as f64 * 0.99).ceil() as usize)
                    .saturating_sub(1)
                    .min(lats.len() - 1)] as f64
                    / 1000.0;
                let mean = (lats.iter().sum::<u64>() as f64 / n_f) / 1000.0;
                (p50, p95, p99, mean)
            };
            let fs_tot = fs_inc + fs_ins;

            tracks.get_mut(tr_key).unwrap().insert(
                depth,
                TrackDepthMetrics {
                    track: tr_key.to_string(),
                    depth,
                    total_queries: tot,
                    answerable_queries: ans,
                    insufficient_queries: ins,
                    internal_pool_availability: pool_av as f64 / ans.max(1) as f64,
                    menu_availability: menu_av as f64 / ans.max(1) as f64,
                    complete_delivery_packed: comp_p as f64 / ans.max(1) as f64,
                    complete_delivery_std_proxy: comp_s as f64 / ans.max(1) as f64,
                    conditional_delivery_given_fit: if fit_c == 0 {
                        0.0
                    } else {
                        cond_c as f64 / fit_c as f64
                    },
                    obligation_recall: ob_h_sum as f64 / ob_t_sum.max(1) as f64,
                    sufficiency_offer_rate: suff_cnt as f64 / n_f,
                    answerable_offer_rate: ans_suff as f64 / ans.max(1) as f64,
                    false_sufficiency_count: fs_tot,
                    false_sufficiency_incomplete: fs_inc,
                    false_sufficiency_insufficient: fs_ins,
                    false_sufficiency_rate_queries: fs_tot as f64 / n_f,
                    false_sufficiency_rate_offers: if suff_cnt == 0 {
                        0.0
                    } else {
                        fs_tot as f64 / suff_cnt as f64
                    },
                    insufficient_abstention_rate: ins_abstain as f64 / ins.max(1) as f64,
                    mean_latency_us: mean,
                    p50_latency_us: p50,
                    p95_latency_us: p95,
                    p99_latency_us: p99,
                    by_regime: reg_map.into_values().collect(),
                },
            );
        }
    }

    Ok((
        SystemEvalV2 {
            system_id: system_id.to_string(),
            description: description.to_string(),
            split: ws.split.split.as_str().to_string(),
            artifact_bytes,
            tracks,
        },
        primary_records,
    ))
}

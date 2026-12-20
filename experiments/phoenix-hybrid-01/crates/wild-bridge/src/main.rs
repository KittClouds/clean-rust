use std::collections::{BTreeMap, HashMap, HashSet};
use std::io::{self, Read};

use anyhow::{Context, Result};
use phoenix_wild_01::relational::{assess_symbolic_role, compile_query_extended};
use phoenix_wild_01::schema::{Facts, Hints, Locator, Passage, Query, Shape};
use phoenix_wild_01::solver::CorpusGraphIndex;
use phoenix_wild_02::discourse::{analyze_discourse, compile_query_v2};
use phoenix_wild_02::proof_graph::TypedGraphIndex;
use serde::{Deserialize, Serialize};

#[derive(Debug, Deserialize)]
struct BridgeRequest {
    spans: Vec<InputSpan>,
    queries: Vec<InputQuery>,
    #[serde(default = "default_top_k")]
    top_k: usize,
}

fn default_top_k() -> usize {
    24
}

#[derive(Debug, Deserialize)]
struct InputSpan {
    numeric_id: u64,
    span_id: String,
    source_uri: String,
    namespace: String,
    authority_status: String,
    heading_path: String,
    start_byte: u64,
    text: String,
}

#[derive(Debug, Deserialize)]
struct InputQuery {
    id: String,
    text: String,
    regime: String,
}

#[derive(Debug, Serialize)]
struct BridgeOutput {
    schema: &'static str,
    wild01_graph_stats: Wild01GraphStats,
    wild02_graph_stats: Wild02GraphStats,
    per_query: Vec<QueryBridgeResult>,
}

#[derive(Debug, Serialize)]
struct Wild01GraphStats {
    passage_count: usize,
    edge_source_count: usize,
    total_directed_edges: usize,
    code_clusters: usize,
    entity_clusters: usize,
    build_us: f64,
}

#[derive(Debug, Serialize)]
struct Wild02GraphStats {
    node_count: usize,
    all_edges_evaluated: usize,
    accepted_edges: usize,
    rejected_edges: usize,
    rejected_reasons: BTreeMap<String, usize>,
    estimated_memory_bytes: usize,
    build_us: f64,
}

#[derive(Debug, Serialize)]
struct WildCandidateHit {
    numeric_id: u64,
    rank: usize,
    score: f64,
    route: String,
    reason: String,
}

#[derive(Debug, Serialize)]
struct QueryBridgeResult {
    query_id: String,
    wild01_compile: Wild01CompileDiag,
    wild02_compile: Wild02CompileDiag,
    wild01_hits: Vec<WildCandidateHit>,
    wild02_hits: Vec<WildCandidateHit>,
    obligation_subqueries: Vec<String>,
    #[serde(default)]
    obligation_elapsed_us: f64,
    #[serde(default)]
    wild01_elapsed_us: f64,
    #[serde(default)]
    wild02_elapsed_us: f64,
    elapsed_us: f64,
}

#[derive(Debug, Serialize)]
struct Wild01CompileDiag {
    is_negated: bool,
    is_passive: bool,
    target_subj: Option<String>,
    target_obj: Option<String>,
    entities: Vec<String>,
}

#[derive(Debug, Serialize)]
struct Wild02CompileDiag {
    is_negated: bool,
    is_passive: bool,
    entities: Vec<String>,
    relation_stems: Vec<String>,
    domain_tokens: Vec<String>,
}

fn infer_shape(regime: &str, text: &str) -> Shape {
    let lower = text.to_lowercase();
    if lower.contains("conflict") || lower.contains("contradiction") || lower.contains("versus") {
        Shape::Conflict
    } else if lower.contains("transition") || lower.contains("rollback") || lower.contains("replace")
    {
        Shape::Transition
    } else if regime == "multi_hop_graph" {
        Shape::Other
    } else {
        Shape::SingleState
    }
}

fn tokenize_lower(s: &str) -> Vec<String> {
    let stop = [
        "what", "which", "does", "why", "how", "when", "where", "from", "with", "that", "this",
        "into", "across", "their", "these", "while", "before", "after", "under", "about", "using",
        "only", "between", "without", "never", "must", "can", "are", "the", "for", "and",
    ];
    let mut out = Vec::new();
    for raw in s.split(|c: char| !c.is_alphanumeric() && c != '-' && c != '_') {
        let tok = raw.trim_matches(|c: char| c == '-' || c == '_').to_lowercase();
        if tok.len() >= 2 && !stop.contains(&tok.as_str()) {
            out.push(tok);
        }
    }
    out
}

fn bm25_like_overlap(query_toks: &[String], doc_text_lower: &str, idf: &HashMap<String, f64>) -> f64 {
    let mut score = 0.0;
    let mut seen = HashSet::new();
    for qt in query_toks {
        if !seen.insert(qt) {
            continue;
        }
        if doc_text_lower.contains(qt.as_str()) {
            let w = idf.get(qt).copied().unwrap_or(1.5);
            score += w;
        }
    }
    score
}

fn main() -> Result<()> {
    let mut input_str = String::new();
    io::stdin()
        .read_to_string(&mut input_str)
        .context("read BridgeRequest JSON from stdin")?;
    let req: BridgeRequest = serde_json::from_str(&input_str).context("parse BridgeRequest")?;

    let mut passages_w1: Vec<Passage> = Vec::with_capacity(req.spans.len());
    let mut passages_w2: Vec<phoenix_wild_02::schema::Passage> = Vec::with_capacity(req.spans.len());
    let mut lower_texts: HashMap<u64, String> = HashMap::with_capacity(req.spans.len());
    let mut span_by_id: HashMap<u64, &InputSpan> = HashMap::with_capacity(req.spans.len());

    // Build corpus IDF for lightweight obligation subquery & CSR scoring inside wild-bridge
    let mut df: HashMap<String, usize> = HashMap::new();
    for sp in &req.spans {
        span_by_id.insert(sp.numeric_id, sp);
        // Decorate source bucket with /ledger/ or /governance/ hints only when authorized open spec comes from verified_doc/research
        let mapped_src = if sp.authority_status == "verified" || sp.authority_status == "verified_doc" {
            format!("org-kammi/ledger/{}", sp.source_uri)
        } else {
            format!("org-kammi/agent/{}", sp.source_uri)
        };
        let combined_text = format!(
            "[{} | {}]\n{}",
            sp.namespace, sp.heading_path, sp.text
        );
        let lower = combined_text.to_lowercase();
        let unique: HashSet<String> = tokenize_lower(&lower).into_iter().collect();
        for tok in unique {
            *df.entry(tok).or_insert(0) += 1;
        }
        lower_texts.insert(sp.numeric_id, lower);

        passages_w1.push(Passage {
            id: sp.numeric_id,
            locator: Locator {
                source: mapped_src.clone(),
                version: "h0".to_string(),
                session: None,
                start_byte: sp.start_byte,
            },
            text: combined_text.clone(),
            attachment_bytes: 0,
            runtime: Facts::default(),
            development: Facts::default(),
        });
        passages_w2.push(phoenix_wild_02::schema::Passage {
            id: sp.numeric_id,
            locator: phoenix_wild_02::schema::Locator {
                source: mapped_src,
                version: "h0".to_string(),
                session: None,
                start_byte: sp.start_byte,
            },
            text: combined_text,
            attachment_bytes: 0,
            runtime: phoenix_wild_02::schema::Facts::default(),
            development: phoenix_wild_02::schema::Facts::default(),
        });
    }

    let n_docs = req.spans.len().max(1) as f64;
    let idf: HashMap<String, f64> = df
        .into_iter()
        .map(|(k, v)| (k, ((n_docs + 1.0) / (v as f64 + 1.0)).ln() + 1.0))
        .collect();

    let t_w1 = std::time::Instant::now();
    let w1_graph = CorpusGraphIndex::build(&passages_w1);
    let w1_build_us = t_w1.elapsed().as_secs_f64() * 1e6;
    let total_w1_edges: usize = w1_graph.edges.values().map(|v| v.len()).sum();

    let t_w2 = std::time::Instant::now();
    let w2_graph = TypedGraphIndex::build(&passages_w2);
    let w2_build_us = t_w2.elapsed().as_secs_f64() * 1e6;

    let mut accepted_edges = 0usize;
    let mut rejected_edges = 0usize;
    let mut rejected_reasons: BTreeMap<String, usize> = BTreeMap::new();
    for edge in &w2_graph.all_edges {
        if edge.accepted {
            accepted_edges += 1;
        } else {
            rejected_edges += 1;
            for r in &edge.reject_reasons {
                *rejected_reasons.entry((*r).to_string()).or_insert(0) += 1;
            }
        }
    }

    // Precompute discourse analysis for WILD-02 attribution
    let discourse_by_id: HashMap<u64, _> = passages_w2
        .iter()
        .map(|p| (p.id, analyze_discourse(p)))
        .collect();

    let mut per_query = Vec::with_capacity(req.queries.len());
    for q in &req.queries {
        let t_q = std::time::Instant::now();
        let t_obl = std::time::Instant::now();
        let shape = infer_shape(&q.regime, &q.text);
        let q1 = Query {
            id: q.id.clone(),
            family: "h0".to_string(),
            text: q.text.clone(),
            shape,
            hints: Hints::default(),
        };
        let q2 = phoenix_wild_02::schema::Query {
            id: q.id.clone(),
            family: "h0".to_string(),
            text: q.text.clone(),
            shape,
            hints: phoenix_wild_02::schema::Hints::default(),
        };

        let cq1 = compile_query_extended(&q1);
        let cq2 = compile_query_v2(&q2);
        let qtoks = tokenize_lower(&q.text);

        // Construct obligation-driven subqueries (from WILD-01/02 relational & discourse slots)
        let mut subqueries = vec![q.text.clone()];
        if let (Some(s), Some(o)) = (&cq1.target_subj, &cq1.target_obj) {
            subqueries.push(format!("{s} {o}"));
        } else if !cq2.relation_stems.is_empty() {
            let top_terms: Vec<_> = qtoks
                .iter()
                .map(|t| (t, idf.get(t).copied().unwrap_or(1.0)))
                .collect();
            let mut sorted = top_terms;
            sorted.sort_by(|a, b| b.1.total_cmp(&a.1));
            let rare_sub: Vec<String> = sorted.into_iter().take(4).map(|(t, _)| t.clone()).collect();
            if !rare_sub.is_empty() {
                subqueries.push(rare_sub.join(" "));
            }
        }
        if q.text.to_lowercase().contains("fail") || q.text.to_lowercase().contains("corrupt") || q.text.to_lowercase().contains("pain") {
            subqueries.push("pain_signal contradiction falsified block quarantine".to_string());
        }
        let obligation_elapsed_us = t_obl.elapsed().as_secs_f64() * 1e6;

        // Seed scores for WILD-01 (lex + role + obligation subquery + CSR 1-hop)
        let t_w1q = std::time::Instant::now();
        let mut w1_scores: HashMap<u64, (f64, String)> = HashMap::new();
        for p in &passages_w1 {
            let lower = &lower_texts[&p.id];
            let mut base = bm25_like_overlap(&qtoks, lower, &idf);
            for (idx, subq) in subqueries.iter().enumerate().skip(1) {
                let stoks = tokenize_lower(subq);
                base += 0.35 / (idx as f64) * bm25_like_overlap(&stoks, lower, &idf);
            }
            if base > 0.0 {
                let role = assess_symbolic_role(&cq1, p);
                let mut total = base + role.score.max(-0.5) * 0.25;
                if w1_graph.profiles.get(&p.id).is_some_and(|pr| pr.is_authoritative) {
                    total *= 1.05;
                }
                w1_scores.insert(p.id, (total, "w1_seed".to_string()));
            }
        }
        // CSR 1-hop expansion from top-8 WILD-01 seeds
        let mut w1_seed_vec: Vec<(u64, f64)> = w1_scores.iter().map(|(&id, (s, _))| (id, *s)).collect();
        w1_seed_vec.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
        for &(seed_id, seed_score) in w1_seed_vec.iter().take(8) {
            if let Some(nbrs) = w1_graph.edges.get(&seed_id) {
                for &(nbr_id, kind) in nbrs {
                    let boost = seed_score * 0.28;
                    w1_scores
                        .entry(nbr_id)
                        .and_modify(|(sc, route)| {
                            *sc += boost * 0.5;
                            if route == "w1_seed" {
                                *route = format!("w1_seed+csr_{kind:?}");
                            }
                        })
                        .or_insert_with(|| (boost, format!("w1_csr_{kind:?}")));
                }
            }
        }

        let mut w1_ranked: Vec<(u64, f64, String)> = w1_scores
            .into_iter()
            .map(|(id, (s, r))| (id, s, r))
            .collect();
        w1_ranked.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
        w1_ranked.truncate(req.top_k);
        let wild01_hits: Vec<WildCandidateHit> = w1_ranked
            .into_iter()
            .enumerate()
            .map(|(idx, (id, s, r))| WildCandidateHit {
                numeric_id: id,
                rank: idx + 1,
                score: s,
                route: r,
                reason: "WILD-01 obligation subquery + CorpusGraphIndex CSR".to_string(),
            })
            .collect();
        let wild01_elapsed_us = t_w1q.elapsed().as_secs_f64() * 1e6;

        // WILD-02: TypedGraphIndex (AliasBridge, ConceptBridge, ScopedCodeRef) + asserted discourse score
        let t_w2q = std::time::Instant::now();
        let mut w2_scores: HashMap<u64, (f64, String)> = HashMap::new();
        for p in &passages_w2 {
            let da = &discourse_by_id[&p.id];
            let asserted_lower = da.asserted_clauses.join(" ").to_lowercase();
            let base = bm25_like_overlap(&qtoks, &lower_texts[&p.id], &idf);
            let asserted_overlap = bm25_like_overlap(&qtoks, &asserted_lower, &idf);
            if base > 0.0 || asserted_overlap > 0.0 {
                let auth_mult = w2_graph
                    .nodes
                    .get(&p.id)
                    .map_or(1.0, |np| if np.is_authoritative { 1.12 } else { 0.92 });
                let total = (base * 0.75 + asserted_overlap * 0.45) * auth_mult;
                w2_scores.insert(p.id, (total, "w2_asserted_seed".to_string()));
            }
        }
        // Alias & Concept typed-edge propagation (accepted edges only)
        let mut w2_seed_vec: Vec<(u64, f64)> = w2_scores.iter().map(|(&id, (s, _))| (id, *s)).collect();
        w2_seed_vec.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
        for &(seed_id, seed_score) in w2_seed_vec.iter().take(10) {
            if let Some(edges) = w2_graph.adj.get(&seed_id) {
                for e in edges.iter().filter(|e| e.accepted) {
                    let boost = seed_score * e.score * 0.85;
                    w2_scores
                        .entry(e.to_id)
                        .and_modify(|(sc, route)| {
                            *sc += boost * 0.4;
                            if !route.contains("edge") {
                                *route = format!("{route}+w2_{:?}", e.kind);
                            }
                        })
                        .or_insert_with(|| (boost, format!("w2_typed_{:?}", e.kind)));
                }
            }
        }

        let mut w2_ranked: Vec<(u64, f64, String)> = w2_scores
            .into_iter()
            .map(|(id, (s, r))| (id, s, r))
            .collect();
        w2_ranked.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
        w2_ranked.truncate(req.top_k);
        let wild02_hits: Vec<WildCandidateHit> = w2_ranked
            .into_iter()
            .enumerate()
            .map(|(idx, (id, s, r))| WildCandidateHit {
                numeric_id: id,
                rank: idx + 1,
                score: s,
                route: r,
                reason: "WILD-02 TypedGraphIndex + discourse asserted clauses".to_string(),
            })
            .collect();

        let wild02_elapsed_us = t_w2q.elapsed().as_secs_f64() * 1e6;

        per_query.push(QueryBridgeResult {
            query_id: q.id.clone(),
            wild01_compile: Wild01CompileDiag {
                is_negated: cq1.is_negated,
                is_passive: cq1.is_passive_query,
                target_subj: cq1.target_subj,
                target_obj: cq1.target_obj,
                entities: cq1.query_entities,
            },
            wild02_compile: Wild02CompileDiag {
                is_negated: cq2.is_negated,
                is_passive: cq2.is_passive,
                entities: cq2.entities,
                relation_stems: cq2.relation_stems,
                domain_tokens: cq2.domain_tokens,
            },
            wild01_hits,
            wild02_hits,
            obligation_subqueries: subqueries,
            obligation_elapsed_us,
            wild01_elapsed_us,
            wild02_elapsed_us,
            elapsed_us: t_q.elapsed().as_secs_f64() * 1e6,
        });
    }

    let out = BridgeOutput {
        schema: "phoenix-hybrid-01.wild-bridge/v1",
        wild01_graph_stats: Wild01GraphStats {
            passage_count: passages_w1.len(),
            edge_source_count: w1_graph.edges.len(),
            total_directed_edges: total_w1_edges,
            code_clusters: w1_graph.code_to_passages.len(),
            entity_clusters: w1_graph.entity_to_passages.len(),
            build_us: w1_build_us,
        },
        wild02_graph_stats: Wild02GraphStats {
            node_count: w2_graph.nodes.len(),
            all_edges_evaluated: w2_graph.all_edges.len(),
            accepted_edges,
            rejected_edges,
            rejected_reasons,
            estimated_memory_bytes: w2_graph.estimated_memory_bytes,
            build_us: w2_build_us,
        },
        per_query,
    };
    println!("{}", serde_json::to_string_pretty(&out)?);
    Ok(())
}

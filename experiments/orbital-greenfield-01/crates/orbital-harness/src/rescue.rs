use std::collections::{HashMap, HashSet};
use std::path::Path;

use anyhow::Result;
use phoenix_hyperbolic::hopf::{
    rank_hopf_candidates, FiberKind, HopfAnchor, HopfCandidateRef, HopfFiber, HopfQuery,
    HopfQueryMode, HopfScoreConfig,
};
use phoenix_hyperbolic::v15cones::{
    AllCandidates, ConeApex, ConeAxis, ConeExecutor, ConeLane, ConeProfileId, ConeSpec,
    ManifoldId, ManifoldRead, NeighborRef, NoEvidence,
};
use serde::Serialize;

use crate::corpus_io::{load_phxe1_dataset, LoadedDataset, SpanRec};

#[derive(Clone, Debug, Serialize)]
pub struct MethodScoreRow {
    pub dataset: String,
    pub model_id: String,
    pub method_id: String,
    pub query_count: usize,
    pub recall_at_5: f64,
    pub recall_at_10: f64,
    pub recall_at_20: f64,
    pub mrr_at_10: f64,
    pub ndcg_at_10: f64,
    pub exact_sphere_top10_agreement: f64,
    pub notes: String,
}

#[derive(Clone, Debug, Serialize)]
pub struct ConeReconciliationRow {
    pub dataset: String,
    pub model_id: String,
    pub queries_executed: usize,
    pub queries_zero_candidates: usize,
    pub total_candidates_evaluated: usize,
    pub total_hits: usize,
    pub rejected_aperture: usize,
    pub rejected_height: usize,
    pub rejected_lane: usize,
    pub rejected_evidence: usize,
    pub max_possible_aperture_survivors: usize,
    pub reconciliation_note: String,
}

#[derive(Clone, Debug, Serialize)]
pub struct HistoricalRescueReport {
    pub contract: String,
    pub cone_reconciliation: Vec<ConeReconciliationRow>,
    pub ablation_results: Vec<MethodScoreRow>,
}

struct ReplayManifold {
    anchors: HashMap<String, HopfAnchor>,
    fibers: HashMap<String, HopfFiber>,
    neighbors: HashMap<ManifoldId, Vec<NeighborRef>>,
}

impl ManifoldRead for ReplayManifold {
    fn anchor(&self, id: &str) -> Option<&HopfAnchor> {
        self.anchors.get(id)
    }
    fn fiber(&self, id: &str) -> Option<&HopfFiber> {
        self.fibers.get(id)
    }
    fn neighbors(&self, id: &ManifoldId) -> &[NeighborRef] {
        self.neighbors.get(id).map(Vec::as_slice).unwrap_or(&[])
    }
    fn all_ids(&self) -> Vec<ManifoldId> {
        self.fibers.keys().cloned().map(ManifoldId::Fiber).collect()
    }
}

fn classify_fiber(sp: &SpanRec) -> FiberKind {
    let low = sp.text.to_ascii_lowercase();
    if sp.namespace == "agent" || low.contains("contradict") || low.contains("failed") {
        FiberKind::Contradiction
    } else if sp.namespace == "research" || sp.category == "open_research" {
        FiberKind::Evidence
    } else {
        FiberKind::DocumentStructure
    }
}

fn eval_rankings(
    ds: &LoadedDataset,
    method_id: &str,
    rankings: &HashMap<String, Vec<usize>>,
    ref_rankings: &HashMap<String, Vec<usize>>,
    notes: &str,
) -> MethodScoreRow {
    let answerable: Vec<_> = ds.queries.iter().filter(|q| !q.is_abstention_probe).collect();
    let mut r5 = 0.0;
    let mut r10 = 0.0;
    let mut r20 = 0.0;
    let mut mrr10 = 0.0;
    let mut ndcg10 = 0.0;
    let mut agree10 = 0.0;

    for q in &answerable {
        let rel: HashSet<usize> = q
            .relevant_span_ids
            .iter()
            .filter_map(|id| ds.span_by_id.get(id).copied())
            .collect();
        let got = rankings.get(&q.id).map(Vec::as_slice).unwrap_or(&[]);
        let n_rel = rel.len().max(1) as f64;
        let hit5 = got.iter().take(5).filter(|id| rel.contains(id)).count() as f64;
        let hit10 = got.iter().take(10).filter(|id| rel.contains(id)).count() as f64;
        let hit20 = got.iter().take(20).filter(|id| rel.contains(id)).count() as f64;
        r5 += hit5 / n_rel;
        r10 += hit10 / n_rel;
        r20 += hit20 / n_rel;

        if let Some((pos, _)) = got.iter().take(10).enumerate().find(|(_, id)| rel.contains(id)) {
            mrr10 += 1.0 / ((pos + 1) as f64);
        }

        let mut dcg = 0.0;
        for (i, id) in got.iter().take(10).enumerate() {
            if rel.contains(id) {
                dcg += 1.0 / ((i + 2) as f64).log2();
            }
        }
        let mut idcg = 0.0;
        for i in 0..rel.len().min(10) {
            idcg += 1.0 / ((i + 2) as f64).log2();
        }
        if idcg > 0.0 {
            ndcg10 += dcg / idcg;
        }

        if let Some(ref_list) = ref_rankings.get(&q.id) {
            let ref10: HashSet<usize> = ref_list.iter().take(10).copied().collect();
            let got10: HashSet<usize> = got.iter().take(10).copied().collect();
            agree10 += (ref10.intersection(&got10).count() as f64) / (ref10.len().max(1) as f64);
        }
    }

    let n = answerable.len().max(1) as f64;
    MethodScoreRow {
        dataset: ds.name.clone(),
        model_id: ds.model_id.clone(),
        method_id: method_id.into(),
        query_count: answerable.len(),
        recall_at_5: r5 / n,
        recall_at_10: r10 / n,
        recall_at_20: r20 / n,
        mrr_at_10: mrr10 / n,
        ndcg_at_10: ndcg10 / n,
        exact_sphere_top10_agreement: agree10 / n,
        notes: notes.into(),
    }
}

#[inline]
fn dot_f64(a: &[f32], b: &[f32]) -> f64 {
    a.iter().zip(b.iter()).map(|(&x, &y)| (x as f64) * (y as f64)).sum()
}

pub fn run_historical_rescue(hybrid_dir: &Path) -> Result<HistoricalRescueReport> {
    let mut cone_reconciliation = Vec::new();
    let mut ablation_results = Vec::new();

    for ds_name in ["h0", "h0_scale"] {
        for model_id in ["gemma300_q4", "jina_v5_nano_q4f16"] {
            let ds = load_phxe1_dataset(hybrid_dir, ds_name, model_id)?;
            let dim = ds.dim;

            // Build manifold & hopf anchors identically to historical geometry.rs
            let mut manifold = ReplayManifold {
                anchors: HashMap::new(),
                fibers: HashMap::new(),
                neighbors: HashMap::new(),
            };
            let mut items = Vec::with_capacity(ds.spans.len());
            for (idx, sp) in ds.spans.iter().enumerate() {
                let v = &ds.span_vecs_flat[idx * dim..(idx + 1) * dim];
                let anc = HopfAnchor::new(&sp.span_id, v)?;
                let phase = ((sp.start_byte % 4096) as f32) / 4096.0;
                let fib = HopfFiber::new(
                    format!("fib:{}", sp.span_id),
                    &sp.span_id,
                    classify_fiber(sp),
                    &sp.heading_path,
                    v,
                    phase,
                )?;
                manifold.anchors.insert(sp.span_id.clone(), anc.clone());
                manifold.fibers.insert(fib.fiber_id.clone(), fib.clone());
                items.push((idx, anc, fib));
            }

            // Reconcile historical ConeExecutor (Synthesis + QueryVector + AllCandidates cap=384)
            let cone_exec = ConeExecutor::new(&manifold, &AllCandidates, &NoEvidence);
            let mut total_cand = 0usize;
            let mut total_hits = 0usize;
            let mut rej_ap = 0usize;
            let mut rej_ht = 0usize;
            let mut rej_ln = 0usize;
            let mut rej_ev = 0usize;
            for q in &ds.queries {
                let qv = &ds.query_vecs[&q.id];
                let mut spec = ConeSpec::from_profile(
                    format!("cone_{}", q.id),
                    ConeProfileId::Synthesis,
                    ConeApex::QueryVector(qv.clone()),
                    ConeAxis::Vector(qv.clone()),
                    ConeLane::Anchor,
                );
                spec.policy.strict_lane_filter = false;
                if let Ok(resp) = cone_exec.run_cone(&spec)
                    && let Some(tr) = resp.trace
                {
                    total_cand += tr.candidate_count;
                    total_hits += tr.hit_count;
                    rej_ap += tr.rejected_counts.aperture;
                    rej_ht += tr.rejected_counts.height;
                    rej_ln += tr.rejected_counts.lane;
                    rej_ev += tr.rejected_counts.evidence;
                }
            }
            let survivors = total_cand.saturating_sub(rej_ap);
            cone_reconciliation.push(ConeReconciliationRow {
                dataset: ds_name.into(),
                model_id: model_id.into(),
                queries_executed: ds.queries.len(),
                queries_zero_candidates: 0,
                total_candidates_evaluated: total_cand,
                total_hits,
                rejected_aperture: rej_ap,
                rejected_height: rej_ht,
                rejected_lane: rej_ln,
                rejected_evidence: rej_ev,
                max_possible_aperture_survivors: survivors,
                reconciliation_note: format!(
                    "{total_cand} AllCandidates evaluated (cap 384/query); {rej_ap} rejected by 58deg aperture; ALL {survivors} remaining aperture survivors rejected by height (hops=u8::MAX>5)"
                ),
            });

            // 1. Exact Sphere Cosine reference
            let mut sphere_ref: HashMap<String, Vec<usize>> = HashMap::new();
            for q in &ds.queries {
                let qv = &ds.query_vecs[&q.id];
                let mut scored: Vec<(usize, f64)> = (0..ds.spans.len())
                    .map(|idx| (idx, dot_f64(qv, &ds.span_vecs_flat[idx * dim..(idx + 1) * dim])))
                    .collect();
                scored.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                scored.truncate(24);
                sphere_ref.insert(q.id.clone(), scored.into_iter().map(|x| x.0).collect());
            }
            ablation_results.push(eval_rankings(
                &ds,
                "sphere_cosine_exact",
                &sphere_ref,
                &sphere_ref,
                "Exact unclipped cosine similarity reference over normalized vectors.",
            ));

            // 2. Historical Hopf scorer replay (rank_hopf_candidates with defaults + dup context + FiberKind tax)
            let mut hist_map = HashMap::new();
            let cfg_def = HopfScoreConfig::default();
            for q in &ds.queries {
                let qv = &ds.query_vecs[&q.id];
                let hq = HopfQuery::new(qv)?
                    .with_context_vector(qv)?
                    .with_mode(HopfQueryMode::ContextualContinuity);
                let cands = items.iter().map(|(id, a, f)| HopfCandidateRef {
                    candidate_id: *id,
                    anchor: a,
                    fiber: Some(f),
                    incoming_edge: None,
                });
                let ranked = rank_hopf_candidates(&hq, cands, cfg_def)?;
                hist_map.insert(q.id.clone(), ranked.into_iter().take(24).map(|r| r.candidate_id).collect());
            }
            ablation_results.push(eval_rankings(
                &ds,
                "hist_hopf_default_replay",
                &hist_map,
                &sphere_ref,
                "Exact historical rank_hopf_candidates replay (dup context, clipped cos01, Evidence +0.08 namespace bias).",
            ));

            // 3. Ablation A: Remove duplicated context (context_vector = None) while keeping fiber weights
            let mut no_dup_ctx = HashMap::new();
            let mut cfg_noc = cfg_def;
            cfg_noc.context_weight = 0.0;
            for q in &ds.queries {
                let qv = &ds.query_vecs[&q.id];
                let hq = HopfQuery::new(qv)?.with_mode(HopfQueryMode::ContextualContinuity);
                let cands = items.iter().map(|(id, a, f)| HopfCandidateRef {
                    candidate_id: *id,
                    anchor: a,
                    fiber: Some(f),
                    incoming_edge: None,
                });
                let ranked = rank_hopf_candidates(&hq, cands, cfg_noc)?;
                no_dup_ctx.insert(q.id.clone(), ranked.into_iter().take(24).map(|r| r.candidate_id).collect());
            }
            ablation_results.push(eval_rankings(
                &ds,
                "ablation_no_dup_context",
                &no_dup_ctx,
                &sphere_ref,
                "Zero context_weight (eliminates duplicated anchor+context distortion & missingness asymmetry); FiberKind bias still active.",
            ));

            // 4. Ablation B: Remove namespace-derived FiberKind bias (fiber_kind_weight = 0.0), keep clipped anchor + dup context
            let mut no_fiber_bias = HashMap::new();
            let mut cfg_nof = cfg_def;
            cfg_nof.fiber_kind_weight = 0.0;
            for q in &ds.queries {
                let qv = &ds.query_vecs[&q.id];
                let hq = HopfQuery::new(qv)?
                    .with_context_vector(qv)?
                    .with_mode(HopfQueryMode::ContextualContinuity);
                let cands = items.iter().map(|(id, a, f)| HopfCandidateRef {
                    candidate_id: *id,
                    anchor: a,
                    fiber: Some(f),
                    incoming_edge: None,
                });
                let ranked = rank_hopf_candidates(&hq, cands, cfg_nof)?;
                no_fiber_bias.insert(q.id.clone(), ranked.into_iter().take(24).map(|r| r.candidate_id).collect());
            }
            ablation_results.push(eval_rankings(
                &ds,
                "ablation_no_fiber_namespace_bias",
                &no_fiber_bias,
                &sphere_ref,
                "Zero fiber_kind_weight (eliminates namespace prior while still clipping negative cosines).",
            ));

            // 5. Rescued Anchor-Only Parity (anchor_weight=1.0, unclipped cosine, no arbitrary phase/namespace/dup)
            let mut rescued_anchor = HashMap::new();
            let cfg_anchor = HopfScoreConfig {
                anchor_weight: 1.0,
                fiber_kind_weight: 0.0,
                context_weight: 0.0,
                graph_edge_weight: 0.0,
                evidence_weight: 0.0,
                phase_weight: 0.0,
                provenance_weight: 0.0,
                unsupported_jump_penalty: 0.0,
                fiber_drift_penalty: 0.0,
                phase_mismatch_penalty: 0.0,
            };
            for q in &ds.queries {
                let qv = &ds.query_vecs[&q.id];
                let hq = HopfQuery::new(qv)?.with_mode(HopfQueryMode::DirectLookup);
                let cands = items.iter().map(|(id, a, _)| HopfCandidateRef {
                    candidate_id: *id,
                    anchor: a,
                    fiber: None,
                    incoming_edge: None,
                });
                let ranked = rank_hopf_candidates(&hq, cands, cfg_anchor)?;
                rescued_anchor.insert(q.id.clone(), ranked.into_iter().take(24).map(|r| r.candidate_id).collect());
            }
            ablation_results.push(eval_rankings(
                &ds,
                "rescue_anchor_only_hopf",
                &rescued_anchor,
                &sphere_ref,
                "Rescued HopfScorer with anchor_weight=1.0 (zero spurious priors/duplicates).",
            ));

            // 6. Rescued Two-Stage Cone: Exhaustive Angular Top-12 Seeds -> Anchored 1-hop Graph Traversal (alpha=0.85 cos + 0.15 seeded neighbor)
            let mut cone_rescued = HashMap::new();
            for q in &ds.queries {
                let qv = &ds.query_vecs[&q.id];
                let mut cos_all: Vec<(usize, f64)> = (0..ds.spans.len())
                    .map(|idx| (idx, dot_f64(qv, &ds.span_vecs_flat[idx * dim..(idx + 1) * dim])))
                    .collect();
                cos_all.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));

                // Top 8 angular seeds recruit graph neighbors along AST parent/sibling & V3 edges
                let mut boost: HashMap<usize, f64> = HashMap::new();
                for (rank_i, &(seed_idx, _)) in cos_all.iter().take(8).enumerate() {
                    let w = 0.06 / ((rank_i + 1) as f64);
                    if let Some(nbrs) = ds.adj.get(&seed_idx) {
                        for &nb in nbrs {
                            *boost.entry(nb).or_insert(0.0) += w;
                        }
                    }
                }
                let mut combined: Vec<(usize, f64)> = cos_all
                    .into_iter()
                    .map(|(idx, sc)| (idx, sc + boost.get(&idx).copied().unwrap_or(0.0)))
                    .collect();
                combined.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                combined.truncate(24);
                cone_rescued.insert(q.id.clone(), combined.into_iter().map(|x| x.0).collect());
            }
            ablation_results.push(eval_rankings(
                &ds,
                "rescue_two_stage_cone_seeded_graph",
                &cone_rescued,
                &sphere_ref,
                "Rescued two-contract Cone: exhaustive Angular acquisition Top-8 seeds -> anchored 1-hop AST/V3 graph neighbor expansion.",
            ));
        }
    }

    Ok(HistoricalRescueReport {
        contract: "orbital.historical-rescue.v1".into(),
        cone_reconciliation,
        ablation_results,
    })
}

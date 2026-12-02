use std::collections::{BTreeMap, HashMap};
use std::time::Instant;

use anyhow::Result;
use phoenix_hyperbolic::ann_metric::AnnMetric;
use phoenix_hyperbolic::MetricF32;
use phoenix_hyperbolic::hopf::{
    rank_hopf_candidates, FiberKind, HopfAnchor, HopfCandidateRef, HopfFiber, HopfQuery,
    HopfQueryMode, HopfScoreConfig,
};
use phoenix_hyperbolic::hybrid_space::{
    busemann_signature, evaluate_relation_cone, BusemannConfig, BusemannPrototype,
    DepthMapping, HierarchyRelationKind, HybridPoint, HybridPointMetric, HybridSpaceConfig,
    InteriorGeometry, PrototypeFamily,
};
use phoenix_hyperbolic::lorentz_tree::{
    HyperboloidPoint, LorentzForest, LorentzForestIndex, LorentzNode, LorentzQueryMode,
    LorentzScoreConfig, LorentzTree, LorentzTreeKind, LorentzTreeQuery,
};
use phoenix_hyperbolic::poincare::poincare_distance;
use phoenix_hyperbolic::siegel_finsler::{
    run_siegel_finsler_kernel, SiegelEdgeInput, SiegelKernelRunRequest, SiegelTargetInput,
};
use phoenix_hyperbolic::sphere::{SphereDistance, SphereMetric};
use phoenix_hyperbolic::v15cones::{
    AllCandidates, ConeApex, ConeAxis, ConeExecutor, ConeLane, ConeProfileId, ConeSpec,
    ManifoldId, ManifoldRead, NeighborRef, NoEvidence,
};
use serde::{Deserialize, Serialize};

use crate::corpus::{AuthorizedCorpus, AuthorizedSpan, DevQuery, KammiV3AuthorizedGraph};
use crate::embed::LoadedModelVectors;
use crate::eval::{
    evaluate_method, summarize_latencies, PerQueryEvalRow, RankedSpanItem,
    RetrievalMetricsSummary,
};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CurvatureSaturationStats {
    pub curvature: f32,
    pub max_poincare_radius: f32,
    pub mean_poincare_radius: f32,
    pub p95_poincare_radius: f32,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct BusemannDiagnosticSummary {
    pub prototype_count: usize,
    pub spans_evaluated: usize,
    pub promotion_ready_count: usize,
    pub mean_margin: f32,
    pub mean_entropy: f32,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ConeEvaluationSummary {
    pub parent_child_edges_checked: usize,
    pub strong_parent_child_count: usize,
    pub weak_parent_child_count: usize,
    pub v15_cones_queries_run: usize,
    pub v15_cones_total_hits: usize,
    pub v15_cones_aperture_rejected: usize,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SiegelFinslerAuditSummary {
    pub projection_space: String,
    pub target_count: usize,
    pub directed_edge_count: usize,
    pub distance_evaluations: usize,
    pub asymmetric_pair_count: usize,
    pub hierarchy_violation_count: usize,
    pub parent_pairs: usize,
    pub backbone_pairs: usize,
    pub bridge_pairs: usize,
    pub estimated_bytes: usize,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct WorkstreamFReport {
    pub coordinate_honesty_note: String,
    pub curvature_sweep: Vec<CurvatureSaturationStats>,
    pub busemann_summary: BusemannDiagnosticSummary,
    pub cone_summary: ConeEvaluationSummary,
    pub siegel_finsler_audit: SiegelFinslerAuditSummary,
    pub method_summaries: Vec<RetrievalMetricsSummary>,
}

pub struct GeometryOutput {
    pub report: WorkstreamFReport,
    pub channel_rankings: HashMap<String, HashMap<String, Vec<RankedSpanItem>>>,
    pub per_query_evals: HashMap<String, Vec<PerQueryEvalRow>>,
}

struct HopfMemoryManifold {
    anchors: HashMap<String, HopfAnchor>,
    fibers: HashMap<String, HopfFiber>,
    neighbors: HashMap<ManifoldId, Vec<NeighborRef>>,
}

impl ManifoldRead for HopfMemoryManifold {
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

fn span_structural_depth(sp: &AuthorizedSpan) -> f32 {
    let h = sp.heading_level.max(1) as f32;
    let intra = ((sp.start_byte as f32) / 16_384.0).min(0.95);
    (h - 1.0) + intra
}

fn category_to_fiber_and_tree(sp: &AuthorizedSpan) -> (FiberKind, LorentzTreeKind, &'static str) {
    let low = sp.text.to_ascii_lowercase();
    if sp.namespace == "agent" || low.contains("contradict") || low.contains("failed") {
        (FiberKind::Contradiction, LorentzTreeKind::Contradiction, "contradiction")
    } else if sp.namespace == "research" || sp.category == "open_research" {
        (FiberKind::Evidence, LorentzTreeKind::Evidence, "evidence")
    } else {
        (
            FiberKind::DocumentStructure,
            LorentzTreeKind::DocumentStructure,
            "structure",
        )
    }
}

fn project_to_4d(v: &[f32], depth: f32) -> [f32; 4] {
    // Deterministic orthonormal-like chunked fold + radial structural depth coordinate
    let mut s = [0.0_f64; 3];
    for (i, &x) in v.iter().enumerate() {
        let lane = i % 3;
        let sign = if (i / 3) % 2 == 0 { 1.0 } else { -1.0 };
        s[lane] += sign * (x as f64);
    }
    let scale = ((v.len().max(1) as f64) / 3.0).sqrt();
    let mut arr = [
        (s[0] / scale) as f32,
        (s[1] / scale) as f32,
        (s[2] / scale) as f32,
        (depth * 0.25).clamp(0.05, 1.5),
    ];
    let n: f32 = arr.iter().map(|x| x * x).sum::<f32>().sqrt().max(1e-5);
    for x in &mut arr {
        *x /= n;
    }
    arr
}

fn to_ranked_list(
    raw: Vec<(u64, f64)>,
    channel_id: &str,
    by_num: &HashMap<u64, &AuthorizedSpan>,
) -> Vec<RankedSpanItem> {
    raw.into_iter()
        .filter_map(|(id, sc)| {
            let sp = by_num.get(&id)?;
            Some(RankedSpanItem {
                numeric_id: id,
                span_id: sp.span_id.clone(),
                doc_id: sp.doc_id.clone(),
                score: sc,
                channel_source: channel_id.to_string(),
                authoritative_provenance: sp.category == "kammi_v3_graph",
                inferred_provenance: false,
            })
        })
        .collect()
}

pub fn run_workstream_f(
    corpus: &AuthorizedCorpus,
    v3_graph: &KammiV3AuthorizedGraph,
    gemma: &LoadedModelVectors,
    queries: &[DevQuery],
    by_num: &HashMap<u64, &AuthorizedSpan>,
) -> Result<GeometryOutput> {
    let dim = gemma.report.dims;
    let vectors = &gemma.span_vectors_flat;
    let subj_ids = &gemma.span_subject_ids;

    let row_by_num: HashMap<u64, usize> = subj_ids
        .iter()
        .enumerate()
        .map(|(idx, &id)| (id, idx))
        .collect();

    let mut method_summaries = Vec::new();
    let mut channel_rankings = HashMap::new();
    let mut per_query_evals = HashMap::new();

    // 1. Sphere Cosine geometry baseline (semantic directions only)
    let sphere_metric = AnnMetric::Sphere(SphereMetric {
        distance: SphereDistance::Cosine,
    });
    let mut sphere_map = HashMap::new();
    let mut sc_cold = 0.0;
    let mut sc_warm = Vec::new();
    for sweep in 0..5 {
        for (qi, q) in queries.iter().enumerate() {
            let qv = &gemma.query_vectors[&q.id];
            let t0 = Instant::now();
            let mut scored: Vec<(u64, f64)> = subj_ids
                .iter()
                .enumerate()
                .map(|(row, &id)| {
                    let v = &vectors[row * dim..(row + 1) * dim];
                    let dist = sphere_metric.eval(qv, v) as f64;
                    (id, 1.0 - dist)
                })
                .collect();
            scored.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
            scored.truncate(24);
            let dt = t0.elapsed().as_secs_f64() * 1000.0;
            if sweep == 0 && qi == 0 {
                sc_cold = dt;
            } else if sweep > 0 {
                sc_warm.push(dt);
            }
            if sweep == 0 {
                sphere_map.insert(q.id.clone(), to_ranked_list(scored, "geom_sphere_cosine", by_num));
            }
        }
    }
    let (sp_sum, sp_rows) = evaluate_method(
        "geom_sphere_cosine",
        "geometry_sphere",
        queries,
        &sphere_map,
        None,
        by_num,
        summarize_latencies(sc_cold, &sc_warm),
        "AnnMetric::Sphere(Cosine) over mathematical 768-d unit Gemma directions.",
    );
    method_summaries.push(sp_sum);
    per_query_evals.insert("geom_sphere_cosine".into(), sp_rows);
    channel_rankings.insert("geom_sphere_cosine".into(), sphere_map);

    // 2. Poincare Ball curvature sweep (c = 0.25, 1.0, 2.0) + HybridInterior metric
    let mut curvature_sweep = Vec::new();
    let mut hybrid_pts_c1: Vec<(u64, HybridPoint)> = Vec::with_capacity(subj_ids.len());
    for &c in &[0.25_f32, 1.0_f32, 2.0_f32] {
        let cfg = HybridSpaceConfig {
            curvature: c,
            depth_scale: 0.45,
            depth_mapping: DepthMapping::Log1p,
            interior_geometry: InteriorGeometry::RadialDepth(DepthMapping::Log1p),
            ..HybridSpaceConfig::default()
        };
        let mut pts = Vec::with_capacity(subj_ids.len());
        let mut radii = Vec::with_capacity(subj_ids.len());
        for (row, &id) in subj_ids.iter().enumerate() {
            let sp = by_num[&id];
            let v = &vectors[row * dim..(row + 1) * dim];
            let depth = span_structural_depth(sp);
            let hp = HybridPoint::from_embedding_and_depth(v, depth, cfg)?;
            radii.push(hp.poincare_radius);
            pts.push((id, hp));
        }
        radii.sort_by(|a, b| a.total_cmp(b));
        curvature_sweep.push(CurvatureSaturationStats {
            curvature: c,
            max_poincare_radius: *radii.last().unwrap_or(&0.0),
            mean_poincare_radius: radii.iter().sum::<f32>() / radii.len().max(1) as f32,
            p95_poincare_radius: radii[((radii.len() as f32 * 0.95) as usize).min(radii.len().saturating_sub(1))],
        });
        if (c - 1.0).abs() < 1e-4 {
            hybrid_pts_c1 = pts.clone();
        }

        let mid = format!("geom_poincare_c{}", (c * 100.0) as u32);
        let mut p_map = HashMap::new();
        let mut pc = 0.0;
        let mut pw = Vec::new();
        for sweep in 0..3 {
            for (qi, q) in queries.iter().enumerate() {
                let qv = &gemma.query_vectors[&q.id];
                let q_hp = HybridPoint::from_embedding_and_depth(qv, 1.0, cfg)?;
                let t0 = Instant::now();
                let mut scored: Vec<(u64, f64)> = pts
                    .iter()
                    .map(|(id, hp)| {
                        let d = poincare_distance(&q_hp.poincare, &hp.poincare, c) as f64;
                        (*id, (-d).exp())
                    })
                    .collect();
                scored.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                scored.truncate(24);
                let dt = t0.elapsed().as_secs_f64() * 1000.0;
                if sweep == 0 && qi == 0 {
                    pc = dt;
                } else if sweep > 0 {
                    pw.push(dt);
                }
                if sweep == 0 {
                    p_map.insert(q.id.clone(), to_ranked_list(scored, &mid, by_num));
                }
            }
        }
        let (sum, rows) = evaluate_method(
            &mid,
            "geometry_poincare",
            queries,
            &p_map,
            None,
            by_num,
            summarize_latencies(pc, &pw),
            &format!("Poincare ball retrieval with curvature c={c} and structural section depth."),
        );
        method_summaries.push(sum);
        per_query_evals.insert(mid.clone(), rows);
        channel_rankings.insert(mid, p_map);
    }

    // HybridInteriorMetric ranking + Busemann commitment + HierarchyCone checks
    let hyb_cfg = HybridSpaceConfig::default();
    let hyb_metric = HybridPointMetric {
        semantic_weight: 0.72,
        hierarchy_weight: 0.28,
        curvature: 1.0,
    };
    let mut hyb_map = HashMap::new();
    let mut hc = 0.0;
    let mut hw = Vec::new();
    for sweep in 0..3 {
        for (qi, q) in queries.iter().enumerate() {
            let qv = &gemma.query_vectors[&q.id];
            let q_hp = HybridPoint::from_embedding_and_depth(qv, 0.5, hyb_cfg)?;
            let t0 = Instant::now();
            let mut scored: Vec<(u64, f64)> = hybrid_pts_c1
                .iter()
                .filter_map(|(id, hp)| {
                    let dist = hyb_metric.eval_points(&q_hp, hp).ok()? as f64;
                    Some((*id, 1.0 / (1.0 + dist)))
                })
                .collect();
            scored.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
            scored.truncate(24);
            let dt = t0.elapsed().as_secs_f64() * 1000.0;
            if sweep == 0 && qi == 0 {
                hc = dt;
            } else if sweep > 0 {
                hw.push(dt);
            }
            if sweep == 0 {
                hyb_map.insert(q.id.clone(), to_ranked_list(scored, "geom_hybrid_interior", by_num));
            }
        }
    }
    let (hsum, hrows) = evaluate_method(
        "geom_hybrid_interior",
        "geometry_hybrid_interior",
        queries,
        &hyb_map,
        None,
        by_num,
        summarize_latencies(hc, &hw),
        "HybridPointMetric combining angular direction (0.72) and Poincare hierarchy interior (0.28).",
    );
    method_summaries.push(hsum);
    per_query_evals.insert("geom_hybrid_interior".into(), hrows);
    channel_rankings.insert("geom_hybrid_interior".into(), hyb_map);

    // Ordinary Cosine + Depth Control (isolates hyperbolic geometry vs simple weighted depth bonus)
    let span_depths: Vec<(u64, &[f32], f32)> = subj_ids
        .iter()
        .enumerate()
        .map(|(row, &id)| {
            let sp = by_num[&id];
            let v = &vectors[row * dim..(row + 1) * dim];
            (id, v, span_structural_depth(sp))
        })
        .collect();
    let mut cos_ctrl_map = HashMap::new();
    let mut cc_cold = 0.0;
    let mut cc_warm = Vec::new();
    for sweep in 0..3 {
        for (qi, q) in queries.iter().enumerate() {
            let qv = &gemma.query_vectors[&q.id];
            let q_log_d = (1.0_f32 + 0.5_f32).ln();
            let t0 = Instant::now();
            let mut scored: Vec<(u64, f64)> = span_depths
                .iter()
                .map(|&(id, dv, d)| {
                    let cos: f64 = qv.iter().zip(dv).map(|(&a, &b)| (a as f64) * (b as f64)).sum();
                    let d_diff = (q_log_d - (1.0_f32 + d).ln()).abs() as f64;
                    let s = 0.72 * cos + 0.28 * (-d_diff).exp();
                    (id, s)
                })
                .collect();
            scored.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
            scored.truncate(24);
            let dt = t0.elapsed().as_secs_f64() * 1000.0;
            if sweep == 0 && qi == 0 {
                cc_cold = dt;
            } else if sweep > 0 {
                cc_warm.push(dt);
            }
            if sweep == 0 {
                cos_ctrl_map.insert(q.id.clone(), to_ranked_list(scored, "geom_cos_plus_depth_ctrl", by_num));
            }
        }
    }
    let (cc_sum, cc_rows) = evaluate_method(
        "geom_cos_plus_depth_ctrl",
        "geometry_control",
        queries,
        &cos_ctrl_map,
        None,
        by_num,
        summarize_latencies(cc_cold, &cc_warm),
        "Ordinary Euclidean control: 0.72*cos(q,d) + 0.28*exp(-|ln(1+dq)-ln(1+dd)|) using identical structural depths.",
    );
    method_summaries.push(cc_sum);
    per_query_evals.insert("geom_cos_plus_depth_ctrl".into(), cc_rows);
    channel_rankings.insert("geom_cos_plus_depth_ctrl".into(), cos_ctrl_map);

    // Busemann signature evaluation across corpus category centroids
    let mut cat_centroids: BTreeMap<String, Vec<f32>> = BTreeMap::new();
    let mut cat_counts: BTreeMap<String, usize> = BTreeMap::new();
    for (row, &id) in subj_ids.iter().enumerate() {
        let sp = by_num[&id];
        let v = &vectors[row * dim..(row + 1) * dim];
        let entry = cat_centroids
            .entry(sp.category.clone())
            .or_insert_with(|| vec![0.0_f32; dim]);
        for (a, b) in entry.iter_mut().zip(v) {
            *a += *b;
        }
        *cat_counts.entry(sp.category.clone()).or_insert(0) += 1;
    }
    let prototypes: Vec<BusemannPrototype> = cat_centroids
        .into_iter()
        .enumerate()
        .map(|(i, (cat, mut dir))| {
            let n = *cat_counts.get(&cat).unwrap_or(&1) as f32;
            for x in &mut dir {
                *x /= n;
            }
            BusemannPrototype {
                prototype_id: (i as u64) + 1,
                family: PrototypeFamily::ConceptDomain,
                direction: dir,
            }
        })
        .collect();
    let bus_cfg = BusemannConfig {
        family: PrototypeFamily::ConceptDomain,
        ..BusemannConfig::default()
    };
    let mut promo_cnt = 0usize;
    let mut margin_sum = 0.0_f32;
    let mut entropy_sum = 0.0_f32;
    for (_, hp) in &hybrid_pts_c1 {
        if let Ok(sig) = busemann_signature(&hp.poincare, 1.0, &prototypes, bus_cfg) {
            if sig.promotion_ready {
                promo_cnt += 1;
            }
            margin_sum += sig.margin;
            entropy_sum += sig.entropy;
        }
    }
    let bus_summary = BusemannDiagnosticSummary {
        prototype_count: prototypes.len(),
        spans_evaluated: hybrid_pts_c1.len(),
        promotion_ready_count: promo_cnt,
        mean_margin: margin_sum / hybrid_pts_c1.len().max(1) as f32,
        mean_entropy: entropy_sum / hybrid_pts_c1.len().max(1) as f32,
    };

    // Parent-child cone evaluations using validated AST heading-tree edges (fallback to sequential if no AST links)
    let has_ast_links = subj_ids
        .iter()
        .any(|id| by_num.get(id).and_then(|s| s.parent_numeric_id).is_some());
    let hp_by_num: HashMap<u64, &HybridPoint> =
        hybrid_pts_c1.iter().map(|(id, hp)| (*id, hp)).collect();
    let mut edges_checked = 0usize;
    let mut strong_pc = 0usize;
    let mut weak_pc = 0usize;
    if has_ast_links {
        for &id in subj_ids {
            let sp = by_num[&id];
            if let Some(pid) = sp.parent_numeric_id {
                if let (Some(&parent_hp), Some(&child_hp)) = (hp_by_num.get(&pid), hp_by_num.get(&id)) {
                    if let Ok(ev) = evaluate_relation_cone(parent_hp, child_hp, HierarchyRelationKind::DocumentContainment) {
                        edges_checked += 1;
                        if ev.is_strong_parent_child() {
                            strong_pc += 1;
                        } else if ev.is_parent_child() {
                            weak_pc += 1;
                        }
                    }
                }
            }
        }
    } else {
        let mut doc_groups: HashMap<&str, Vec<(u64, &HybridPoint)>> = HashMap::new();
        for (id, hp) in &hybrid_pts_c1 {
            let sp = by_num[id];
            doc_groups.entry(sp.doc_id.as_str()).or_default().push((*id, hp));
        }
        for list in doc_groups.values() {
            for win in list.windows(2) {
                let p0 = by_num[&win[0].0];
                let p1 = by_num[&win[1].0];
                let (parent_hp, child_hp) = if p0.heading_level <= p1.heading_level {
                    (win[0].1, win[1].1)
                } else {
                    (win[1].1, win[0].1)
                };
                if let Ok(ev) = evaluate_relation_cone(parent_hp, child_hp, HierarchyRelationKind::DocumentContainment) {
                    edges_checked += 1;
                    if ev.is_strong_parent_child() {
                        strong_pc += 1;
                    } else if ev.is_parent_child() {
                        weak_pc += 1;
                    }
                }
            }
        }
    }

    // 3. Lorentz H4 Multi-Hierarchy Forest
    let mut l_forest = LorentzForest::new();
    l_forest.add_tree(LorentzTree::new(
        "tree_docs",
        LorentzTreeKind::DocumentStructure,
        "Authorized Specification Hierarchy",
    ))?;
    l_forest.add_tree(LorentzTree::new(
        "tree_evidence",
        LorentzTreeKind::Evidence,
        "Research & Pain Evidence Tree",
    ))?;
    let origin_p = HyperboloidPoint::origin();
    l_forest.add_node(LorentzNode::new("root_docs", "Docs Root", origin_p)?)?;
    l_forest.add_node(LorentzNode::new("root_evid", "Evidence Root", origin_p)?)?;
    l_forest.attach_root("tree_docs", "root_docs")?;
    l_forest.attach_root("tree_evidence", "root_evid")?;

    let mut lnode_to_num: HashMap<String, u64> = HashMap::new();
    let mut lnode_tree: HashMap<String, &'static str> = HashMap::new();
    let mut attach_order: Vec<(usize, usize, u64)> = subj_ids
        .iter()
        .enumerate()
        .map(|(row, &id)| (by_num[&id].heading_level, row, id))
        .collect();
    attach_order.sort_unstable_by_key(|&(lvl, row, _)| (lvl, row));
    for (_, row, id) in attach_order {
        let sp = by_num[&id];
        let v = &vectors[row * dim..(row + 1) * dim];
        let depth = span_structural_depth(sp);
        let spatial = project_to_4d(v, depth);
        let pt = HyperboloidPoint::from_tangent(spatial, 1.0 + depth * 0.25)?;
        let node_id = sp.span_id.clone();
        lnode_to_num.insert(node_id.clone(), id);
        l_forest.add_node(LorentzNode::new(&node_id, &sp.doc_title, pt)?)?;
        let is_evid = sp.category == "kammi_v3_graph" || sp.category == "open_research";
        let (tree_id, default_root) = if is_evid {
            ("tree_evidence", "root_evid")
        } else {
            ("tree_docs", "root_docs")
        };
        let parent_id = sp
            .parent_span_id
            .as_deref()
            .filter(|pid| lnode_tree.get(*pid).copied() == Some(tree_id))
            .unwrap_or(default_root);
        lnode_tree.insert(node_id.clone(), tree_id);
        l_forest.attach_child(tree_id, parent_id, &node_id, id as u32)?;
    }
    let l_idx = LorentzForestIndex::from_forest(&l_forest)?;
    let l_cfg = LorentzScoreConfig::default();
    let mut lor_map = HashMap::new();
    let mut lc = 0.0;
    let mut lw = Vec::new();
    for sweep in 0..3 {
        for (qi, q) in queries.iter().enumerate() {
            let qv = &gemma.query_vectors[&q.id];
            let qt = HyperboloidPoint::from_tangent(project_to_4d(qv, 1.0), 1.0)?;
            let lq = LorentzTreeQuery::new(qt)?.with_mode(LorentzQueryMode::AnchorSearch);
            let t0 = Instant::now();
            let hits = l_idx.rank(&lq, l_cfg)?;
            let dt = t0.elapsed().as_secs_f64() * 1000.0;
            if sweep == 0 && qi == 0 {
                lc = dt;
            } else if sweep > 0 {
                lw.push(dt);
            }
            if sweep == 0 {
                let raw: Vec<(u64, f64)> = hits
                    .into_iter()
                    .filter_map(|h| lnode_to_num.get(&h.node_id).map(|&id| (id, h.score as f64)))
                    .take(24)
                    .collect();
                lor_map.insert(q.id.clone(), to_ranked_list(raw, "geom_lorentz_h4", by_num));
            }
        }
    }
    let (lsum, lrows) = evaluate_method(
        "geom_lorentz_h4",
        "geometry_lorentz_h4",
        queries,
        &lor_map,
        None,
        by_num,
        summarize_latencies(lc, &lw),
        "Lorentz H4 hyperboloid multi-tree forest over 4D orthogonal sketch + hierarchy level.",
    );
    method_summaries.push(lsum);
    per_query_evals.insert("geom_lorentz_h4".into(), lrows);
    channel_rankings.insert("geom_lorentz_h4".into(), lor_map);

    // 3b. Full-Dimensional Lorentz Hyperboloid Metric (`d + 1 = 769D`, zero 4D folding loss)
    let lorentz_full = AnnMetric::lorentz(1.0);
    let mut lor_full_pts: Vec<(u64, Vec<f32>)> = Vec::with_capacity(subj_ids.len());
    for (row, &id) in subj_ids.iter().enumerate() {
        let sp = by_num[&id];
        let v = &vectors[row * dim..(row + 1) * dim];
        let scale = 0.35_f32 + 0.25_f32 * (1.0_f32 + span_structural_depth(sp)).ln();
        let mut p = Vec::with_capacity(dim + 1);
        p.push(1.0);
        for &x in v {
            p.push(x * scale);
        }
        lorentz_full.project_to_ball(&mut p);
        lor_full_pts.push((id, p));
    }
    let mut lf_map = HashMap::new();
    let mut lfc = 0.0;
    let mut lfw = Vec::new();
    for sweep in 0..3 {
        for (qi, q) in queries.iter().enumerate() {
            let qv = &gemma.query_vectors[&q.id];
            let q_scale = 0.35_f32 + 0.25_f32 * (1.0_f32 + 0.5_f32).ln();
            let mut qp = Vec::with_capacity(dim + 1);
            qp.push(1.0);
            for &x in qv {
                qp.push(x * q_scale);
            }
            lorentz_full.project_to_ball(&mut qp);

            let t0 = Instant::now();
            let mut scored: Vec<(u64, f64)> = lor_full_pts
                .iter()
                .map(|(id, p)| {
                    let dist = lorentz_full.eval(&qp, p) as f64;
                    (*id, (-dist).exp())
                })
                .collect();
            scored.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
            scored.truncate(24);
            let dt = t0.elapsed().as_secs_f64() * 1000.0;
            if sweep == 0 && qi == 0 {
                lfc = dt;
            } else if sweep > 0 {
                lfw.push(dt);
            }
            if sweep == 0 {
                lf_map.insert(q.id.clone(), to_ranked_list(scored, "geom_lorentz_full_769d", by_num));
            }
        }
    }
    let (lf_sum, lf_rows) = evaluate_method(
        "geom_lorentz_full_769d",
        "geometry_lorentz_full",
        queries,
        &lf_map,
        None,
        by_num,
        summarize_latencies(lfc, &lfw),
        "Full-dimensional Lorentz hyperboloid metric (d+1=769D, c=1.0, zero 4D folding loss).",
    );
    method_summaries.push(lf_sum);
    per_query_evals.insert("geom_lorentz_full_769d".into(), lf_rows);
    channel_rankings.insert("geom_lorentz_full_769d".into(), lf_map);

    // 4. Hopf Fiber + v15Cones geometric search & executor audit
    let mut hopf_anchors = Vec::with_capacity(subj_ids.len());
    let mut manifold = HopfMemoryManifold {
        anchors: HashMap::new(),
        fibers: HashMap::new(),
        neighbors: HashMap::new(),
    };
    for (row, &id) in subj_ids.iter().enumerate() {
        let sp = by_num[&id];
        let v = &vectors[row * dim..(row + 1) * dim];
        let (fkind, _, _) = category_to_fiber_and_tree(sp);
        let anc = HopfAnchor::new(&sp.span_id, v)?;
        let phase = ((sp.start_byte % 4096) as f32) / 4096.0;
        let fib = HopfFiber::new(
            format!("fib:{}", sp.span_id),
            &sp.span_id,
            fkind,
            &sp.heading_path,
            v,
            phase,
        )?;
        manifold.anchors.insert(sp.span_id.clone(), anc.clone());
        manifold.fibers.insert(fib.fiber_id.clone(), fib.clone());
        hopf_anchors.push((id, anc, fib));
    }

    let hopf_cfg = HopfScoreConfig::default();
    let mut hopf_map = HashMap::new();
    let mut hpc = 0.0;
    let mut hpw = Vec::new();
    let mut v15_runs = 0usize;
    let mut v15_hits_total = 0usize;
    let mut v15_rejected_ap = 0usize;

    let cone_exec = ConeExecutor::new(&manifold, &AllCandidates, &NoEvidence);
    for sweep in 0..3 {
        for (qi, q) in queries.iter().enumerate() {
            let qv = &gemma.query_vectors[&q.id];
            let hq = HopfQuery::new(qv)?
                .with_context_vector(qv)?
                .with_mode(HopfQueryMode::ContextualContinuity);
            let t0 = Instant::now();
            let cands = hopf_anchors.iter().map(|(id, anc, fib)| HopfCandidateRef {
                candidate_id: *id,
                anchor: anc,
                fiber: Some(fib),
                incoming_edge: None,
            });
            let ranked = rank_hopf_candidates(&hq, cands, hopf_cfg)?;
            let dt = t0.elapsed().as_secs_f64() * 1000.0;
            if sweep == 0 && qi == 0 {
                hpc = dt;
            } else if sweep > 0 {
                hpw.push(dt);
            }
            if sweep == 0 {
                let raw: Vec<(u64, f64)> = ranked
                    .into_iter()
                    .take(24)
                    .map(|r| (r.candidate_id, r.score as f64))
                    .collect();
                hopf_map.insert(q.id.clone(), to_ranked_list(raw, "geom_hopf_v15cones", by_num));

                let mut spec = ConeSpec::from_profile(
                    format!("cone_{}", q.id),
                    ConeProfileId::Synthesis,
                    ConeApex::QueryVector(qv.clone()),
                    ConeAxis::Vector(qv.clone()),
                    ConeLane::Anchor,
                );
                spec.policy.strict_lane_filter = false;
                if let Ok(resp) = cone_exec.run_cone(&spec) {
                    v15_runs += 1;
                    v15_hits_total += resp.hits.len();
                    if let Some(tr) = resp.trace {
                        v15_rejected_ap += tr.rejected_counts.aperture;
                    }
                }
            }
        }
    }
    let (hp_sum, hp_rows) = evaluate_method(
        "geom_hopf_v15cones",
        "geometry_hopf_cones",
        queries,
        &hopf_map,
        None,
        by_num,
        summarize_latencies(hpc, &hpw),
        "Hopf anchor+fiber orbital scoring with v15cones Aperture/ConeExecutor validation.",
    );
    method_summaries.push(hp_sum);
    per_query_evals.insert("geom_hopf_v15cones".into(), hp_rows);
    channel_rankings.insert("geom_hopf_v15cones".into(), hopf_map);

    // 5. Siegel-Finsler Directed Metric Audit over Corpus Hierarchy + Kammi V3 Edges
    let mut siegel_targets = Vec::with_capacity(subj_ids.len());
    let mut doc_first_ord: HashMap<&str, u32> = HashMap::new();
    let mut v3_gid_to_ord: HashMap<u64, u32> = HashMap::new();
    let mut doc_v3_gid: HashMap<&str, u64> = HashMap::new();
    for d in &corpus.documents {
        if let Some(gid) = d.kammi_graph_id {
            doc_v3_gid.insert(&d.doc_id, gid);
        }
    }
    let mut num_to_ord: HashMap<u64, u32> = HashMap::with_capacity(subj_ids.len());
    for (ord_idx, &id) in subj_ids.iter().enumerate() {
        let sp = by_num[&id];
        let (_, _, lane) = category_to_fiber_and_tree(sp);
        let h_hash = u64::from_le_bytes(
            blake3::hash(sp.span_id.as_bytes()).as_bytes()[..8]
                .try_into()
                .unwrap(),
        );
        siegel_targets.push(SiegelTargetInput {
            stable_hash: h_hash,
            lane: lane.into(),
            hierarchy_depth: sp.heading_level as u16,
            confidence_milli: Some(if sp.authority_status == "verified" || sp.authority_status == "verified_doc" { 950 } else { 800 }),
        });
        num_to_ord.insert(id, ord_idx as u32);
        doc_first_ord.entry(sp.doc_id.as_str()).or_insert(ord_idx as u32);
        if let Some(&gid) = doc_v3_gid.get(sp.doc_id.as_str()) {
            v3_gid_to_ord.entry(gid).or_insert(ord_idx as u32);
        }
    }
    let mut siegel_edges = Vec::new();
    if has_ast_links {
        for (ord_idx, &id) in subj_ids.iter().enumerate() {
            let sp = by_num[&id];
            if let Some(pid) = sp.parent_numeric_id {
                if let Some(&p_ord) = num_to_ord.get(&pid) {
                    siegel_edges.push(SiegelEdgeInput {
                        from_ord: p_ord,
                        to_ord: ord_idx as u32,
                        kind: "parent".into(),
                        weight_milli: Some(900),
                    });
                }
            }
            if let Some(sid) = sp.prev_sibling_numeric_id {
                if let Some(&s_ord) = num_to_ord.get(&sid) {
                    siegel_edges.push(SiegelEdgeInput {
                        from_ord: s_ord,
                        to_ord: ord_idx as u32,
                        kind: "backbone".into(),
                        weight_milli: Some(750),
                    });
                }
            }
        }
    } else {
        let mut prev_by_doc: HashMap<&str, u32> = HashMap::new();
        for (ord_idx, &id) in subj_ids.iter().enumerate() {
            let sp = by_num[&id];
            if let Some(prev) = prev_by_doc.insert(sp.doc_id.as_str(), ord_idx as u32) {
                siegel_edges.push(SiegelEdgeInput {
                    from_ord: prev,
                    to_ord: ord_idx as u32,
                    kind: "parent".into(),
                    weight_milli: Some(900),
                });
            }
        }
    }
    for e in &v3_graph.edges {
        if let (Some(&u), Some(&v)) = (v3_gid_to_ord.get(&e.source), v3_gid_to_ord.get(&e.target)) {
            siegel_edges.push(SiegelEdgeInput {
                from_ord: u,
                to_ord: v,
                kind: "bridge".into(),
                weight_milli: Some(850),
            });
        }
    }
    let sf_receipt = run_siegel_finsler_kernel(&SiegelKernelRunRequest {
        genus: None,
        targets: siegel_targets,
        edges: siegel_edges,
        caps: None,
        config: None,
    });
    let _ = row_by_num;

    Ok(GeometryOutput {
        report: WorkstreamFReport {
            coordinate_honesty_note: "All manifold evaluations use mathematical 768-d semantic directions + corpus heading/byte structural depth ONLY. Display UI coordinates are excluded.".into(),
            curvature_sweep,
            busemann_summary: bus_summary,
            cone_summary: ConeEvaluationSummary {
                parent_child_edges_checked: edges_checked,
                strong_parent_child_count: strong_pc,
                weak_parent_child_count: weak_pc,
                v15_cones_queries_run: v15_runs,
                v15_cones_total_hits: v15_hits_total,
                v15_cones_aperture_rejected: v15_rejected_ap,
            },
            siegel_finsler_audit: SiegelFinslerAuditSummary {
                projection_space: sf_receipt.contract.projection_space,
                target_count: sf_receipt.contract.target_count,
                directed_edge_count: sf_receipt.contract.directed_edge_count,
                distance_evaluations: sf_receipt.contract.distance_evaluations,
                asymmetric_pair_count: sf_receipt.contract.asymmetric_pair_count,
                hierarchy_violation_count: sf_receipt.contract.hierarchy_violation_count,
                parent_pairs: sf_receipt.parent_pairs,
                backbone_pairs: sf_receipt.backbone_pairs,
                bridge_pairs: sf_receipt.bridge_pairs,
                estimated_bytes: sf_receipt.contract.estimated_bytes,
            },
            method_summaries,
        },
        channel_rankings,
        per_query_evals,
    })
}

//! R00: re-run the historical PHOENIX-HYBRID-01 geometry methods on the stored Gemma pages with the
//! inherited `phoenix-hyperbolic` kernels, plus explicitly labelled counterfactual arms.
//!
//! The method bodies below transcribe `experiments/phoenix-hybrid-01/src/geometry.rs`
//! (`span_structural_depth`, `run_workstream_f`). The historical binary itself is not executed
//! because it rewrites its own `reports/` directory.
//!
//! usage: r00_historical <repo-root> <out-dir>

use std::collections::BTreeMap;
use std::fs;
use std::io::Write as _;
use std::path::{Path, PathBuf};

use phoenix_hyperbolic::PoincareMetric;
use phoenix_hyperbolic::ann_metric::AnnMetric;
use phoenix_hyperbolic::hybrid_space::{
    derive_child_point, hybrid_exp_map, hybrid_mobius_translate, DepthMapping, HybridPoint,
    HybridPointMetric, HybridSpaceConfig, InteriorGeometry,
};
use phoenix_hyperbolic::poincare::poincare_distance;
use phoenix_hyperbolic::sphere::{SphereDistance, SphereMetric};
use phoenix_hyperbolic::MetricF32;
use phoenix_memory_embeddings::VerifiedEmbeddingPagesV1;
use serde_json::{json, Value};

struct Span {
    id: u64,
    span_id: String,
    depth: f32,
}

fn span_structural_depth(level: u64, start_byte: u64) -> f32 {
    let h = level.max(1) as f32;
    let intra = ((start_byte as f32) / 16_384.0).min(0.95);
    (h - 1.0) + intra
}

fn num(v: &Value) -> u64 {
    v.as_u64().or_else(|| v.as_str().and_then(|s| s.parse().ok())).expect("integer")
}

fn sweep_cfg(c: f32) -> HybridSpaceConfig {
    HybridSpaceConfig {
        curvature: c,
        depth_scale: 0.45,
        depth_mapping: DepthMapping::Log1p,
        interior_geometry: InteriorGeometry::RadialDepth(DepthMapping::Log1p),
        ..HybridSpaceConfig::default()
    }
}

struct Corpus {
    spans: Vec<Span>,
    dim: usize,
    vectors: Vec<f32>,
    queries: Vec<(String, Vec<f32>)>,
}

impl Corpus {
    fn row(&self, i: usize) -> &[f32] {
        &self.vectors[i * self.dim..(i + 1) * self.dim]
    }
}

fn load(exp: &Path, corpus_file: &str, query_file: &str, pages: &str) -> Corpus {
    let c: Value = serde_json::from_slice(&fs::read(exp.join(corpus_file)).unwrap()).unwrap();
    let q: Value = serde_json::from_slice(&fs::read(exp.join(query_file)).unwrap()).unwrap();
    let by_num: BTreeMap<u64, &Value> = c["spans"].as_array().unwrap().iter().map(|s| (num(&s["numeric_id"]), s)).collect();
    let sp = VerifiedEmbeddingPagesV1::open(exp.join(pages).join("gemma300_q4.spans.phxe1")).expect("span page");
    let qp = VerifiedEmbeddingPagesV1::open(exp.join(pages).join("gemma300_q4.queries.phxe1")).expect("query page");
    let dim = sp.header().dimension as usize;
    let rows = sp.rows().unwrap();
    assert_eq!(rows.len(), by_num.len(), "page rows != corpus spans");
    let spans = rows
        .iter()
        .map(|r| {
            let s = by_num[&r.subject_id];
            Span {
                id: r.subject_id,
                span_id: s["span_id"].as_str().unwrap().to_string(),
                depth: span_structural_depth(num(&s["heading_level"]), num(&s["start_byte"])),
            }
        })
        .collect();
    let qv = qp.vectors().unwrap();
    let queries = q["queries"]
        .as_array()
        .unwrap()
        .iter()
        .enumerate()
        .map(|(i, q)| (q["id"].as_str().unwrap().to_string(), qv[i * dim..(i + 1) * dim].to_vec()))
        .collect::<Vec<_>>();
    assert_eq!(qv.len(), queries.len() * dim);
    Corpus { spans, dim, vectors: sp.vectors().unwrap().to_vec(), queries }
}

/// Historical ordering: score descending, then numeric id; keep 24.
fn top24(c: &Corpus, scores: &[f64]) -> Vec<(u64, f64)> {
    let mut v: Vec<(u64, f64)> = c.spans.iter().zip(scores).map(|(s, &x)| (s.id, x)).collect();
    v.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    v.truncate(24);
    v
}

struct Out {
    rankings: BTreeMap<String, BTreeMap<String, Vec<String>>>,
    dir: PathBuf,
    tag: String,
}

impl Out {
    fn method(&mut self, c: &Corpus, name: &str, dump: bool, mut score: impl FnMut(usize, &[f32]) -> Vec<f64>) {
        let by_id: BTreeMap<u64, &str> = c.spans.iter().map(|s| (s.id, s.span_id.as_str())).collect();
        let mut all = Vec::new();
        for (qi, (qid, qv)) in c.queries.iter().enumerate() {
            let s = score(qi, qv);
            let ranked = top24(c, &s).iter().map(|(id, _)| by_id[id].to_string()).collect();
            self.rankings.entry(name.to_string()).or_default().insert(qid.clone(), ranked);
            if dump {
                all.extend(s.iter().flat_map(|x| x.to_le_bytes()));
            }
        }
        if dump {
            fs::write(self.dir.join(format!("{}-{name}.scores.f64", self.tag)), all).unwrap();
        }
    }
}

fn hybrid_scores(q: &HybridPoint, pts: &[HybridPoint], m: HybridPointMetric) -> Vec<f64> {
    pts.iter().map(|p| 1.0 / (1.0 + m.eval_points(q, p).unwrap() as f64)).collect()
}

fn points(c: &Corpus, cfg: HybridSpaceConfig, depth: impl Fn(usize) -> f32) -> Vec<HybridPoint> {
    (0..c.spans.len()).map(|i| HybridPoint::from_embedding_and_depth(c.row(i), depth(i), cfg).unwrap()).collect()
}

fn run(c: &Corpus, out: &mut Out) -> Value {
    let hist_metric = HybridPointMetric { semantic_weight: 0.72, hierarchy_weight: 0.28, curvature: 1.0 };
    let default_cfg = HybridSpaceConfig::default();
    let sphere = AnnMetric::Sphere(SphereMetric { distance: SphereDistance::Cosine });
    out.method(c, "geom_sphere_cosine", true, |_, q| {
        (0..c.spans.len()).map(|i| 1.0 - sphere.eval(q, c.row(i)) as f64).collect()
    });
    for &k in &[0.25_f32, 1.0, 2.0] {
        let cfg = sweep_cfg(k);
        let pts = points(c, cfg, |i| c.spans[i].depth);
        out.method(c, &format!("geom_poincare_c{}", (k * 100.0) as u32), k == 1.0, |_, q| {
            let qp = HybridPoint::from_embedding_and_depth(q, 1.0, cfg).unwrap();
            pts.iter().map(|p| (-(poincare_distance(&qp.poincare, &p.poincare, k) as f64)).exp()).collect()
        });
    }
    // Historical profile: documents built with the c=1 sweep config (depth_scale 0.45),
    // query built with HybridSpaceConfig::default() (depth_scale 1.0) at depth 0.5.
    let docs = points(c, sweep_cfg(1.0), |i| c.spans[i].depth);
    out.method(c, "geom_hybrid_interior", true, |_, q| {
        let qp = HybridPoint::from_embedding_and_depth(q, 0.5, default_cfg).unwrap();
        hybrid_scores(&qp, &docs, hist_metric)
    });
    out.method(c, "geom_cos_plus_depth_ctrl", true, |_, q| {
        let ql = (1.0_f32 + 0.5_f32).ln();
        (0..c.spans.len())
            .map(|i| {
                let cos: f64 = q.iter().zip(c.row(i)).map(|(&a, &b)| (a as f64) * (b as f64)).sum();
                let d = (ql - (1.0_f32 + c.spans[i].depth).ln()).abs() as f64;
                0.72 * cos + 0.28 * (-d).exp()
            })
            .collect()
    });

    // ---- Counterfactual arms (NOT historical) ----
    // Source-default weights 0.35/0.65 instead of the historical 0.72/0.28.
    out.method(c, "cf_hybrid_source_default_weights", false, |_, q| {
        let qp = HybridPoint::from_embedding_and_depth(q, 0.5, default_cfg).unwrap();
        hybrid_scores(&qp, &docs, HybridPointMetric::default())
    });
    // Query built with the same radial map as the documents.
    out.method(c, "cf_hybrid_matched_depth_map", false, |_, q| {
        let qp = HybridPoint::from_embedding_and_depth(q, 0.5, sweep_cfg(1.0)).unwrap();
        hybrid_scores(&qp, &docs, hist_metric)
    });
    // Depth-0 spans lifted off the origin to the source's own non-root floor.
    let floored = points(c, sweep_cfg(1.0), |i| c.spans[i].depth.max(1e-6));
    out.method(c, "cf_hybrid_no_origin_points", false, |_, q| {
        let qp = HybridPoint::from_embedding_and_depth(q, 0.5, default_cfg).unwrap();
        hybrid_scores(&qp, &floored, hist_metric)
    });
    // A3: every document and the query on one radius.
    for &(tag, r) in &[("a3_hybrid_constant_radius_h1", 1.0_f32), ("a3_hybrid_constant_radius_h_q", 0.5)] {
        let pts = points(c, sweep_cfg(1.0), |_| r);
        out.method(c, tag, false, |_, q| {
            let qp = HybridPoint::from_embedding_and_depth(q, r, sweep_cfg(1.0)).unwrap();
            hybrid_scores(&qp, &pts, hist_metric)
        });
    }
    out.method(c, "a3_poincare_only_constant_radius", true, |_, q| {
        let cfg = sweep_cfg(1.0);
        let qp = HybridPoint::from_embedding_and_depth(q, 1.0, cfg).unwrap();
        (0..c.spans.len())
            .map(|i| {
                let p = HybridPoint::from_embedding_and_depth(c.row(i), 1.0, cfg).unwrap();
                -(poincare_distance(&qp.poincare, &p.poincare, 1.0) as f64)
            })
            .collect()
    });
    // Depth assignment permuted across documents (deterministic), geometry unchanged.
    let n = c.spans.len();
    let shuffled = points(c, sweep_cfg(1.0), |i| c.spans[(i * 7919 + 13) % n].depth);
    out.method(c, "cf_hybrid_depth_permuted", false, |_, q| {
        let qp = HybridPoint::from_embedding_and_depth(q, 0.5, default_cfg).unwrap();
        hybrid_scores(&qp, &shuffled, hist_metric)
    });

    // Stored coordinates and radii for the independent FP64 reference.
    let mut f = fs::File::create(out.dir.join(format!("{}-hybrid-docs.f32", out.tag))).unwrap();
    for p in &docs {
        for v in &p.poincare {
            f.write_all(&v.to_le_bytes()).unwrap();
        }
    }
    let per_span: Vec<Value> = c
        .spans
        .iter()
        .zip(&docs)
        .map(|(s, p)| json!([s.id, s.span_id, s.depth, p.hyperbolic_radius, p.poincare_radius]))
        .collect();
    let q0 = HybridPoint::from_embedding_and_depth(&c.queries[0].1, 0.5, default_cfg).unwrap();
    let h_docs = &docs;
    let ann = PoincareMetric { curvature: 1.0 };
    let mut max_abs = 0.0_f64;
    for p in h_docs {
        let a = ann.eval(&q0.poincare, &p.poincare) as f64;
        let b = poincare_distance(&q0.poincare, &p.poincare, 1.0) as f64;
        max_abs = max_abs.max((a - b).abs());
    }
    json!({
        "dim": c.dim, "spans": per_span,
        "query_radius": {"hyperbolic": q0.hyperbolic_radius, "poincare": q0.poincare_radius},
        "max_abs_ann_vs_hybrid_kernel_on_query0": max_abs,
        "max_doc_poincare_radius": docs.iter().map(|p| p.poincare_radius).fold(0.0_f32, f32::max),
        "depth_zero_spans": c.spans.iter().filter(|s| s.depth == 0.0).count(),
    })
}

/// R00-B: apply the historical coordinate operators and measure what happens to the semantic channel.
fn mutation(c: &Corpus) -> Value {
    let cfg = sweep_cfg(1.0);
    let docs = points(c, cfg, |i| c.spans[i].depth);
    let metric = HybridPointMetric { semantic_weight: 0.72, hierarchy_weight: 0.28, curvature: 1.0 };
    let dot = |a: &[f32], b: &[f32]| -> f64 { a.iter().zip(b).map(|(&x, &y)| x as f64 * y as f64).sum() };
    let q = HybridPoint::from_embedding_and_depth(&c.queries[0].1, 0.5, HybridSpaceConfig::default()).unwrap();
    let delta: Vec<f32> = {
        // one fixed translation of norm 0.1 along the first document's direction
        docs[1].semantic_direction.iter().map(|v| v * 0.1).collect()
    };
    let parent = &docs[1];
    let mut out = serde_json::Map::new();
    let mut apply = |name: &str, f: &dyn Fn(usize, &HybridPoint) -> HybridPoint| {
        let mut cos_min = 1.0_f64;
        let mut cos_sum = 0.0;
        let mut cos_min_off_origin = 1.0_f64;
        let mut score_sum = 0.0;
        let mut score_max = 0.0_f64;
        for (i, p) in docs.iter().enumerate() {
            let m = f(i, p);
            let cs = dot(&m.semantic_direction, c.row(i));
            cos_min = cos_min.min(cs);
            if p.poincare_radius > 0.0 {
                cos_min_off_origin = cos_min_off_origin.min(cs);
            }
            cos_sum += cs;
            let d = (metric.eval_points(&q, &m).unwrap() - metric.eval_points(&q, p).unwrap()).abs() as f64;
            score_sum += d;
            score_max = score_max.max(d);
        }
        let n = docs.len() as f64;
        out.insert(name.to_string(), json!({"semantic_cos_to_original_mean": cos_sum / n, "semantic_cos_to_original_min": cos_min,
            "semantic_cos_min_excluding_origin_points": cos_min_off_origin,
            "hybrid_distance_abs_change_mean": score_sum / n, "hybrid_distance_abs_change_max": score_max}));
    };
    apply("identity_reconstruction_control", &|_, p| p.clone());
    apply("project_interior", &|_, p| {
        let mut m = p.clone();
        m.project_interior(cfg).unwrap();
        m
    });
    apply("from_poincare_interior", &|_, p| HybridPoint::from_poincare_interior(&p.poincare, p.depth, cfg).unwrap());
    apply("derive_child_point_pull_0.25", &|i, p| derive_child_point(parent, c.row(i), p.depth, 0.25, cfg).unwrap());
    apply("derive_child_point_pull_0.50", &|i, p| derive_child_point(parent, c.row(i), p.depth, 0.50, cfg).unwrap());
    apply("hybrid_mobius_translate_norm_0.1", &|_, p| hybrid_mobius_translate(p, &delta, cfg).unwrap());
    apply("hybrid_exp_map_norm_0.1", &|_, p| hybrid_exp_map(p, &delta, cfg).unwrap());
    Value::Object(out)
}

/// R00-A / R00-C: tiny constructed cases against the inherited kernels.
fn fixtures() -> Value {
    let cfg = sweep_cfg(1.0);
    let m = HybridPointMetric { semantic_weight: 0.72, hierarchy_weight: 0.28, curvature: 1.0 };
    let e = |a: f32| vec![a.cos(), a.sin(), 0.0, 0.0];
    let p = |v: &[f32], d: f32| HybridPoint::from_embedding_and_depth(v, d, cfg).unwrap();
    let q = p(&e(0.0), 1.0);
    let aligned_deep = m.eval_points(&q, &p(&e(0.0), 3.0)).unwrap();
    let oblique_same = m.eval_points(&q, &p(&e(std::f32::consts::FRAC_PI_3), 1.0)).unwrap();
    let dp = |a: &HybridPoint, b: &HybridPoint| poincare_distance(&a.poincare, &b.poincare, 1.0);
    let ann = PoincareMetric { curvature: 1.0 };
    let near = |r: f32, ang: f32| vec![r * ang.cos(), r * ang.sin()];
    let mut boundary = Vec::new();
    for &(r, ang) in &[(0.3_f32, 1e-3_f32), (0.3, 1e-5), (0.9999, 1e-3), (0.999999, 1e-3), (0.9999999, 1e-3)] {
        let a = near(r, 0.0);
        let b = near(r, ang);
        boundary.push(json!({"r": r, "angle": ang, "hybrid_kernel": poincare_distance(&a, &b, 1.0), "ann_kernel": ann.eval(&a, &b)}));
    }
    let nan = HybridPoint::from_embedding_and_depth(&[f32::NAN, 1.0], 1.0, cfg);
    let zero = HybridPoint::from_embedding_and_depth(&[0.0, 0.0], 1.0, cfg);
    json!({
        "identical_direction_different_depth": {"d_hyperbolic": dp(&p(&e(0.0), 0.5), &p(&e(0.0), 2.0)), "semantic_term": 0.0},
        "different_direction_same_depth": {"d_hyperbolic": dp(&p(&e(0.0), 1.0), &p(&e(1.0), 1.0))},
        "different_branches_same_direction_same_depth": {"d_hyperbolic": dp(&p(&e(0.3), 2.0), &p(&e(0.3), 2.0)),
            "note": "the historical coordinate has no branch input: identical direction and depth are one point"},
        "aligned_deep_vs_oblique_same_depth": {"aligned_depth3": aligned_deep, "cos_half_depth1": oblique_same,
            "aligned_ranked_below_oblique": aligned_deep > oblique_same},
        "origin_points_orthogonal_docs": {"d_between": dp(&p(&e(0.0), 0.0), &p(&e(1.5707964), 0.0)),
            "d_query_to_first": dp(&q, &p(&e(0.0), 0.0)), "d_query_to_second": dp(&q, &p(&e(1.5707964), 0.0))},
        "boundary_and_near_coincident": boundary,
        "dimension_mismatch_kernel": {"note": "poincare_distance truncates to the shorter vector instead of refusing",
            "d_2_vs_3": poincare_distance(&[0.1, 0.2], &[0.1, 0.2, 0.9], 1.0)},
        "nonfinite_embedding": nan.map(|h| json!({"accepted": true, "direction": h.semantic_direction})).unwrap_or(json!({"accepted": false})),
        "zero_embedding": zero.map(|h| json!({"accepted": true, "direction": h.semantic_direction})).unwrap_or(json!({"accepted": false})),
        "radius_saturation": {"h_cap": cfg.depth_to_hyperbolic_radius(1e30), "poincare_at_cap": cfg.depth_to_poincare_radius(1e30),
            "h_recovered_from_poincare": cfg.poincare_radius_to_hyperbolic_radius(cfg.depth_to_poincare_radius(1e30)),
            "default_cfg_r_at_h12_f32": HybridSpaceConfig::default().hyperbolic_radius_to_poincare_radius(12.0),
            "default_cfg_h_back": HybridSpaceConfig::default().poincare_radius_to_hyperbolic_radius(HybridSpaceConfig::default().hyperbolic_radius_to_poincare_radius(12.0))},
    })
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let repo = PathBuf::from(&args[1]);
    let dir = PathBuf::from(&args[2]);
    fs::create_dir_all(&dir).unwrap();
    let exp = repo.join("experiments/phoenix-hybrid-01");
    let mut report = serde_json::Map::new();
    for (tag, corpus, queries, pages) in [
        ("h0", "corpus/authorized_corpus.json", "queries/dev_queries_h0.json", "indexes/phxe1"),
        ("h0scale", "corpus/h0_scale_corpus.json", "queries/dev_queries_h0_scale.json", "indexes/h0_scale/phxe1"),
    ] {
        let c = load(&exp, corpus, queries, pages);
        let mut out = Out { rankings: BTreeMap::new(), dir: dir.clone(), tag: tag.to_string() };
        let meta = run(&c, &mut out);
        fs::write(dir.join(format!("{tag}-rankings.json")), serde_json::to_vec(&out.rankings).unwrap()).unwrap();
        fs::write(dir.join(format!("{tag}-meta.json")), serde_json::to_vec(&meta).unwrap()).unwrap();
        if tag == "h0scale" {
            report.insert("mutation_r00b".into(), mutation(&c));
        }
        eprintln!("{tag}: spans={} queries={}", c.spans.len(), c.queries.len());
    }
    report.insert("fixtures_r00ac".into(), fixtures());
    fs::write(dir.join("r00-mutation-fixtures.json"), serde_json::to_vec_pretty(&Value::Object(report)).unwrap()).unwrap();
}

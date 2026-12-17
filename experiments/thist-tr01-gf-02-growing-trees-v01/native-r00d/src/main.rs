//! R00-D: which product-manifold coordinates come from content, from structure, or from identifiers.
//! usage: thist-tr01-r00d <repo-root> <out-json>
use std::collections::BTreeMap;
use std::fs;
use std::path::PathBuf;

use phoenix_hyperbolic::product_manifold::{
    product_distance, ProductLanes, ProductManifoldConfig, ProductManifoldPoint, ProductQueryIntent,
};
use phoenix_memory_embeddings::VerifiedEmbeddingPagesV1;
use serde_json::{json, Value};

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let exp = PathBuf::from(&a[1]).join("experiments/phoenix-hybrid-01");
    let c: Value = serde_json::from_slice(&fs::read(exp.join("corpus/authorized_corpus.json")).unwrap()).unwrap();
    let sp = VerifiedEmbeddingPagesV1::open(exp.join("indexes/phxe1/gemma300_q4.spans.phxe1")).unwrap();
    let dim = sp.header().dimension as usize;
    let v = sp.vectors().unwrap();
    let rows = sp.rows().unwrap();
    let by_num: BTreeMap<u64, &Value> = c["spans"].as_array().unwrap().iter()
        .map(|s| (s["numeric_id"].as_u64().or_else(|| s["numeric_id"].as_str().and_then(|x| x.parse().ok())).unwrap(), s)).collect();
    let depth: Vec<f32> = rows.iter().map(|r| {
        let s = by_num[&r.subject_id];
        let n = |k: &str| s[k].as_u64().or_else(|| s[k].as_str().and_then(|x| x.parse().ok())).unwrap();
        (n("heading_level").max(1) as f32 - 1.0) + ((n("start_byte") as f32) / 16_384.0).min(0.95)
    }).collect();
    let cfg = ProductManifoldConfig::default();
    // depth 0 is refused by the source (radius 0), recorded below; probe with a small positive depth.
    let root_refusal = ProductManifoldPoint::project("root", &v[0..dim], ProductLanes::from_depths(0.0, 0.0, 0.0, 0.0, 0.0), cfg).map(|_| String::from("accepted")).unwrap_or_else(|e| e.to_string());
    let lanes = |d: f32| ProductLanes::from_depths(d.max(0.01), d.max(0.01), 0.0, 0.0, 0.0);
    let build = |prefix: &str| -> Vec<ProductManifoldPoint> {
        rows.iter().enumerate().map(|(i, r)| {
            ProductManifoldPoint::project(format!("{prefix}{}", by_num[&r.subject_id]["span_id"].as_str().unwrap()),
                &v[i * dim..(i + 1) * dim], lanes(depth[i]), cfg).unwrap()
        }).collect()
    };
    let p = build("");
    let renamed = build("renamed:");
    let top10 = |pts: &[ProductManifoldPoint], q: usize, intent| -> Vec<usize> {
        let mut d: Vec<(f32, usize)> = (0..pts.len()).filter(|&j| j != q)
            .map(|j| (product_distance(&pts[q], &pts[j], intent).unwrap(), j)).collect();
        d.sort_by(|a, b| a.0.total_cmp(&b.0).then(a.1.cmp(&b.1)));
        d.into_iter().take(10).map(|x| x.1).collect()
    };
    let queries: Vec<usize> = (0..p.len()).step_by(5).collect();
    let mut out = serde_json::Map::new();
    for intent in [ProductQueryIntent::Similar, ProductQueryIntent::Ancestors, ProductQueryIntent::Descendants,
        ProductQueryIntent::TimelineBefore, ProductQueryIntent::TimelineAfter, ProductQueryIntent::Causes, ProductQueryIntent::Effects] {
        let mut overlap = 0usize;
        for &q in &queries {
            let x = top10(&p, q, intent);
            let y = top10(&renamed, q, intent);
            overlap += x.iter().filter(|j| y.contains(j)).count();
        }
        out.insert(format!("{intent:?}"), json!({"mean_top10_overlap_after_renaming_ids": overlap as f64 / (10.0 * queries.len() as f64)}));
    }
    // Same content, same structure, different identifier.
    let twin_a = ProductManifoldPoint::project("node-a", &v[0..dim], lanes(1.0), cfg).unwrap();
    let twin_b = ProductManifoldPoint::project("node-b", &v[0..dim], lanes(1.0), cfg).unwrap();
    let mut before_after = 0.0_f32;
    let mut anc_desc = 0.0_f32;
    for &q in queries.iter().take(40) {
        for j in 0..50 {
            let d = |i| product_distance(&p[q], &p[j], i).unwrap();
            before_after = before_after.max((d(ProductQueryIntent::TimelineBefore) - d(ProductQueryIntent::TimelineAfter)).abs());
            anc_desc = anc_desc.max((d(ProductQueryIntent::Ancestors) - d(ProductQueryIntent::Descendants)).abs());
        }
    }
    let report = json!({
        "points": p.len(), "queries": queries.len(), "depth_zero_projection": root_refusal,
        "identical_content_and_structure_distance": product_distance(&twin_a, &twin_b, ProductQueryIntent::Similar).unwrap(),
        "self_distance": product_distance(&twin_a, &twin_a, ProductQueryIntent::Similar).unwrap(),
        "max_abs_before_minus_after": before_after,
        "max_abs_ancestors_minus_descendants": anc_desc,
        "intents": out,
    });
    fs::write(&a[2], serde_json::to_vec_pretty(&report).unwrap()).unwrap();
    println!("{}", serde_json::to_string_pretty(&report).unwrap());
}

//! Distortion frontier: smallest uniform tau (bisection) reaching a target max/min pair ratio,
//! and the root radius that scale costs. usage: r01_frontier <out-json>
use serde_json::json;
use thist_tr01::builders::*;
use thist_tr01::diag::for_each_pair;
use thist_tr01::tree::Tree;

fn distortion(tree: &Tree, dim: usize, tau: f64) -> f64 {
    let e = build(tree, Construction::SphericalCode, dim, tau).unwrap();
    let (mut lo, mut hi) = (f64::INFINITY, 0.0_f64);
    for_each_pair(tree, &e, |u, v, l, d| {
        let r = d / (tau * (tree.root_dist[u] + tree.root_dist[v] - 2.0 * tree.root_dist[l]));
        lo = lo.min(r);
        hi = hi.max(r);
    });
    if lo <= 1e-12 {
        f64::INFINITY
    } else {
        hi / lo
    }
}

fn main() {
    let out = std::env::args().nth(1).expect("out");
    let families: Vec<(&str, Tree)> = vec![
        ("binary_d8", Tree::complete(2, 8)),
        ("ternary_d4", Tree::complete(3, 4)),
        ("ternary_d6", Tree::complete(3, 6)),
        ("quaternary_d5", Tree::complete(4, 5)),
        ("8ary_d3", Tree::complete(8, 3)),
        ("16ary_d2", Tree::complete(16, 2)),
        ("star_64", Tree::star(64)),
        ("star_512", Tree::star(512)),
        ("caterpillar_d48_b3", Tree::caterpillar(48, 3)),
        ("random_1500_deg4", Tree::random(1500, 4, 11, false)),
        ("random_1500_deg16", Tree::random(1500, 16, 12, false)),
        ("random_1500_hetero", Tree::random(1500, 8, 13, true)),
    ];
    let mut rows = Vec::new();
    for (name, tree) in &families {
        let height = (0..tree.len()).map(|v| tree.root_dist[v]).fold(0.0, f64::max);
        for dim in [2usize, 3, 4, 8, 16] {
            for target in [2.0_f64, 1.25] {
                let (mut lo, mut hi) = (0.01_f64, 40.0_f64);
                let tau = if distortion(tree, dim, hi) > target {
                    None
                } else {
                    for _ in 0..14 {
                        let mid = (lo * hi).sqrt();
                        if distortion(tree, dim, mid) <= target {
                            hi = mid;
                        } else {
                            lo = mid;
                        }
                    }
                    Some(hi)
                };
                rows.push(json!({"tree": name, "nodes": tree.len(), "dim": dim, "target_distortion": target, "tau": tau,
                    "max_root_radius_bound": tau.map(|t| t * height)}));
            }
        }
        eprintln!("{name}");
    }
    std::fs::write(out, serde_json::to_vec_pretty(&rows).unwrap()).unwrap();
}

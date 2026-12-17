//! Exhaustive cross-frame measurement on the admitted GF02 joined heading tree (H0-SCALE, 8,488 nodes).
//!
//! Imports GF02's real tree export and GF02's spherical-code directions (tau = 2 per unit weight, dim 8), builds
//! GF03 canonical edges, and evaluates the relative observer on EVERY unordered node pair. ρ = d_H / (τ · d_T).
//!
//! usage: real_forest <tree.json> <out.json>

use std::fs;
use std::time::Instant;

use serde_json::{json, Value};
use thist_gf03::compile::{Scene, Scratch};
use thist_gf03::frame::Frame;
use thist_gf03::gf02;
use thist_gf03::tree::Tree;

const TAU_PER_WEIGHT: f64 = 2.0;
const DIM: usize = 8;

fn main() {
    // usage: real_forest <tree.json> <out.json> <GF02 recorded distortion> <GF02 recorded rho_min>
    // The reference numbers are copied from GF02 results/real.jsonl (joined tree, dim 8, tau 2).
    let args: Vec<String> = std::env::args().collect();
    let gf02_distortion: f64 = args[3].parse().unwrap();
    let gf02_rho_min: f64 = args[4].parse().unwrap();
    let raw: Value = serde_json::from_slice(&fs::read(&args[1]).expect("tree json")).expect("parse");
    let nodes: Vec<String> = raw["nodes"].as_array().unwrap().iter().map(|v| v.as_str().unwrap().to_string()).collect();
    let edges: Vec<(String, String, f64)> = raw["edges"]
        .as_array()
        .unwrap()
        .iter()
        .map(|e| (e[0].as_str().unwrap().to_string(), e[1].as_str().unwrap().to_string(), e[2].as_f64().unwrap()))
        .collect();
    let tree = Tree::new(&nodes, &edges).expect("tree admitted");
    let n = tree.len();
    let t0 = Instant::now();
    let dirs = gf02::spherical_directions(&tree, DIM);
    let mut frames = Vec::with_capacity(n);
    let mut worst_residual = 0.0_f64;
    let mut reflections = 0usize;
    let mut oriented_nodes = 0usize;
    for v in 0..n {
        if v == tree.root {
            frames.push(Frame::identity(DIM));
            continue;
        }
        let tau = tree.weight[v] * TAU_PER_WEIGHT;
        let f = gf02::gf02_edge(&dirs[v], tau);
        worst_residual = worst_residual.max(f.lorentz_residual());
        if f.is_orientation_preserving() {
            oriented_nodes += 1;
        } else {
            reflections += 1;
        }
        frames.push(f);
    }
    let build_s = t0.elapsed().as_secs_f64();
    let scene = Scene::new(tree.clone(), DIM, frames);

    // Structural class of a pair, from the tree alone.
    let doc_of = |v: usize| -> usize {
        let mut w = v;
        while tree.parent[w] != tree.root && w != tree.root {
            w = tree.parent[w];
        }
        w
    };
    let docs: Vec<usize> = (0..n).map(doc_of).collect();
    let mut scratch = Scratch::new(DIM);
    let t1 = Instant::now();
    let bins = 40_000usize;
    let hi = 2.0_f64;
    let mut hist = vec![0u64; bins + 1];
    let mut count = 0u64;
    let (mut rmin, mut rmax, mut rsum) = (f64::INFINITY, 0.0_f64, 0.0_f64);
    let mut worst_min = (0usize, 0usize);
    let mut worst_max = (0usize, 0usize);
    let mut expanded = 0u64;
    let mut collisions = 0u64;
    // per class: 0 ancestor, 1 sibling-or-cousin in same document, 2 cross-document
    let mut class_min = [f64::INFINITY; 3];
    let mut class_max = [0.0_f64; 3];
    let mut class_count = [0u64; 3];
    for x in 0..n {
        for y in x + 1..n {
            let d = scene.relative_distance_into(x, y, &mut scratch);
            let dt = tree.distance(x, y);
            let rho = d / (TAU_PER_WEIGHT * dt);
            count += 1;
            rsum += rho;
            if rho < rmin {
                rmin = rho;
                worst_min = (x, y);
            }
            if rho > rmax {
                rmax = rho;
                worst_max = (x, y);
            }
            if rho > 1.0 + 1e-9 {
                expanded += 1;
            }
            if rho < 1e-12 {
                collisions += 1;
            }
            let b = ((rho / hi) * bins as f64).clamp(0.0, bins as f64) as usize;
            hist[b] += 1;
            let l = tree.lca(x, y);
            let class = if l == x || l == y {
                0
            } else if docs[x] == docs[y] {
                1
            } else {
                2
            };
            class_count[class] += 1;
            class_min[class] = class_min[class].min(rho);
            class_max[class] = class_max[class].max(rho);
        }
    }
    let pair_s = t1.elapsed().as_secs_f64();
    let percentile = |q: f64| -> f64 {
        let target = (q * count as f64).ceil() as u64;
        let mut acc = 0u64;
        for (i, c) in hist.iter().enumerate() {
            acc += c;
            if acc >= target {
                return (i as f64 + 0.5) / bins as f64 * hi;
            }
        }
        hi
    };
    let distortion = rmax / rmin;
    let out = json!({
        "campaign": "thist-tr01-gf-03-moving-forest-v01",
        "receipt": "R02-B exhaustive cross-frame measurement on the admitted GF02 joined heading tree",
        "tree_source": "GF02 r01/h0scale-tree.json (exported joined tree; synthetic ROOT)",
        "nodes": n,
        "pairs_evaluated": count,
        "pairs_expected": (n as u64) * (n as u64 - 1) / 2,
        "dimension": DIM,
        "tau_per_unit_weight": TAU_PER_WEIGHT,
        "observer": "GF03 Scene::relative_distance_into (parent-relative, LCA-cancelled, FP64)",
        "rho_min": rmin, "rho_min_pair_node_indices": worst_min,
        "rho_max": rmax, "rho_max_pair_node_indices": worst_max,
        "rho_mean": rsum / count as f64,
        "rho_median_histogram_approx": percentile(0.5),
        "rho_p01_histogram_approx": percentile(0.01),
        "rho_p99_histogram_approx": percentile(0.99),
        "distortion_rho_max_over_min": distortion,
        "expanded_pairs_above_1e-9": expanded,
        "collision_pairs_below_1e-12": collisions,
        "class_counts": {"ancestor_descendant": class_count[0], "same_document_non_ancestor": class_count[1], "cross_document": class_count[2]},
        "class_rho_min": class_min, "class_rho_max": class_max,
        "edges_orientation_preserving": oriented_nodes,
        "edges_reflection": reflections,
        "worst_edge_lorentz_residual_relative": worst_residual,
        "gf02_recorded_distortion": gf02_distortion,
        "gf02_recorded_rho_min": gf02_rho_min,
        "distortion_difference_vs_gf02": distortion - gf02_distortion,
        "rho_min_difference_vs_gf02": rmin - gf02_rho_min,
        "build_seconds": build_s,
        "pair_seconds": pair_s,
        "pair_ns_mean": pair_s * 1e9 / count as f64,
    });
    fs::write(&args[2], serde_json::to_string_pretty(&out).unwrap()).expect("write");
    println!("{}", serde_json::to_string_pretty(&out).unwrap());
}

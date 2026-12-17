//! R02-D · Subtree relocation on the real GF02 joined tree (8,488 nodes).
//!
//! For sampled subtrees s and new parents q (q outside subtree(s)): a rigid attachment replacement of edge(s).
//! Checks (per trial):
//!  1. internal pairs (both endpoints in s) keep their distance (max abs difference over sampled pairs);
//!  2. lazy evaluation (relative observer on the relocated scene, no materialization) equals eager evaluation
//!     (absolute root-frame positions, then the stable polar formula);
//!  3. every pair whose distance changed lies in the dependency set (exactly one endpoint in s);
//!  4. the crossing-pair count equals s(N−s).
//! usage: lazy_study <tree.json> <out.json>

use std::fs;
use std::time::Instant;

use serde_json::{json, Value};
use thist_gf03::compile::{Scene, Scratch};
use thist_gf03::forest::{crossing_pairs, pair_depends_on_edge, Forest, Op, run_transaction};
use thist_gf03::frame::{stable_distance, Frame};
use thist_gf03::gf02;
use thist_gf03::tree::Tree;

struct Lcg(u64);
impl Lcg {
    fn next_u(&mut self, n: usize) -> usize {
        self.0 = self.0.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        ((self.0 >> 33) as usize) % n
    }
    fn unit(&mut self) -> f64 {
        self.0 = self.0.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        (self.0 >> 11) as f64 / (1u64 << 53) as f64
    }
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let raw: Value = serde_json::from_slice(&fs::read(&args[1]).unwrap()).unwrap();
    let nodes: Vec<String> = raw["nodes"].as_array().unwrap().iter().map(|v| v.as_str().unwrap().to_string()).collect();
    let edges: Vec<(String, String, f64)> = raw["edges"]
        .as_array()
        .unwrap()
        .iter()
        .map(|e| (e[0].as_str().unwrap().to_string(), e[1].as_str().unwrap().to_string(), e[2].as_f64().unwrap()))
        .collect();
    let tree = Tree::new(&nodes, &edges).unwrap();
    let n = tree.len();
    let dim = 8usize;
    let dirs = gf02::spherical_directions(&tree, dim);
    let frames: Vec<Frame> = (0..n)
        .map(|v| if v == tree.root { Frame::identity(dim) } else { gf02::gf02_edge(&dirs[v], 2.0 * tree.weight[v]) })
        .collect();
    let anchors: Vec<String> = nodes.iter().map(|s| format!("anchor:{s}")).collect();
    let base = Forest::new(tree.clone(), dim, frames, anchors.clone()).unwrap();
    let mut rng = Lcg(0x5EED_0007);
    let trials = 300usize;
    let pairs_per = 200usize;
    let t0 = Instant::now();
    let (mut ok_internal, mut ok_lazy_eager, mut ok_dep, mut trial_count) = (0u64, 0u64, 0u64, 0u64);
    let (mut max_internal, mut max_lazy_eager) = (0.0_f64, 0.0_f64);
    let (mut crossing_total, mut crossing_changed, mut crossing_expected_bad, mut dep_violations) = (0u64, 0u64, 0u64, 0u64);
    let mut refused_cycles = 0u64;
    let mut sizes = Vec::new();
    let mut scratch = Scratch::new(dim);
    for _ in 0..trials {
        // choose s (not root) and q outside subtree(s) without forming a cycle
        let s = loop {
            let c = rng.next_u(n);
            if c != tree.root {
                break c;
            }
        };
        let q = loop {
            let c = rng.next_u(n);
            if !base.tree.in_subtree(c, s) {
                break c;
            }
        };
        // attachment edge: small boost along a random axis with a random signed-permutation rotation
        let mut p = vec![0.0; dim];
        let axis = rng.next_u(dim);
        p[axis] = 0.3 * if rng.unit() < 0.5 { -1.0 } else { 1.0 };
        let mut r = vec![0.0; dim * dim];
        for i in 0..dim {
            r[i * dim + i] = if rng.unit() < 0.5 { 1.0 } else { -1.0 };
        }
        let att = Frame::edge(&p, &r).unwrap();
        // cycle refusal check: attaching s under one of its own descendants must be refused
        let desc: Vec<usize> = base.tree.subtree_nodes(s);
        if desc.len() > 1 {
            let inside = desc[rng.next_u(desc.len())];
            let ops = vec![Op::Relocate { s, q: inside, edge: att.clone(), expected_rev: None }];
            if run_transaction(&base, &ops, None).is_err() {
                refused_cycles += 1;
            }
        }
        let ops = vec![Op::Relocate { s, q, edge: att.clone(), expected_rev: None }];
        let moved = match run_transaction(&base, &ops, None) {
            Ok(f) => f,
            Err((e, _)) => panic!("admissible relocation refused: {e:?}"),
        };
        sizes.push(desc.len());
        let before = Scene::new(base.tree.clone(), dim, base.edge.clone());
        let after = Scene::new(moved.tree.clone(), dim, moved.edge.clone());
        let eager_pos = moved.materialize_all();
        let s_size = desc.len();
        crossing_total += crossing_pairs(&base.tree, s);
        assert_eq!(crossing_pairs(&base.tree, s), (s_size as u64) * ((n - s_size) as u64));
        trial_count += 1;
        let mut internal_ok = true;
        let mut lazy_ok = true;
        let mut dep_ok = true;
        for _ in 0..pairs_per {
            let x = rng.next_u(n);
            let y = rng.next_u(n);
            if x == y {
                continue;
            }
            let inx = base.tree.in_subtree(x, s);
            let iny = base.tree.in_subtree(y, s);
            let d_before = before.relative_distance_into(x, y, &mut scratch);
            let d_after = after.relative_distance_into(x, y, &mut scratch);
            if inx && iny {
                let e = (d_before - d_after).abs();
                max_internal = max_internal.max(e);
                if e > 1e-9 * (1.0 + d_before) {
                    internal_ok = false;
                }
            }
            if inx != iny {
                // dependency rule: changed pairs must depend on edge s
                let changed = (d_before - d_after).abs() > 1e-9 * (1.0 + d_before);
                if changed {
                    crossing_changed += 1;
                }
                if changed && !pair_depends_on_edge(&base.tree, x, y, s) {
                    dep_ok = false;
                    dep_violations += 1;
                }
                if !pair_depends_on_edge(&base.tree, x, y, s) {
                    crossing_expected_bad += 1;
                }
            }
            let lazy = d_after;
            let eager = stable_distance(&eager_pos[x], &eager_pos[y]);
            let e = (lazy - eager).abs();
            max_lazy_eager = max_lazy_eager.max(e);
            if e > 1e-8 * (1.0 + lazy) {
                lazy_ok = false;
            }
        }
        if internal_ok {
            ok_internal += 1;
        }
        if lazy_ok {
            ok_lazy_eager += 1;
        }
        if dep_ok {
            ok_dep += 1;
        }
    }
    let out = json!({
        "tree": "GF02 h0scale joined tree (exported), dim 8, tau 2 (GF03 frames)",
        "nodes": n,
        "trials": trial_count,
        "pairs_per_trial_sampled": pairs_per,
        "lazy_vs_eager_trials_passing": ok_lazy_eager,
        "lazy_vs_eager_max_abs_difference": max_lazy_eager,
        "internal_pair_trials_passing": ok_internal,
        "internal_pair_max_abs_difference": max_internal,
        "dependency_rule_trials_passing": ok_dep,
        "dependency_rule_violations_changed_outside_set": dep_violations,
        "crossing_pairs_theoretical_sum_s_times_N_minus_s": crossing_total,
        "crossing_pairs_sampled_changed": crossing_changed,
        "crossing_pairs_sampled_outside_dependency_set": crossing_expected_bad,
        "cycle_attempts_refused": refused_cycles,
        "subtree_size_min": sizes.iter().min(),
        "subtree_size_max": sizes.iter().max(),
        "seconds": t0.elapsed().as_secs_f64(),
        "note": "Sampled pairs, not exhaustive. Lazy = relative observer on relocated scene; eager = absolute root-frame positions then stable formula."
    });
    fs::write(&args[2], serde_json::to_string_pretty(&out).unwrap()).unwrap();
    println!("{}", serde_json::to_string_pretty(&out).unwrap());
}

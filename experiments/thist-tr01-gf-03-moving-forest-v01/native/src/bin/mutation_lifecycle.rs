//! R02-E · Mutation lifecycle on the real GF02 joined tree (8,488 nodes, H0-SCALE).
//!
//! Measured in one run, each under a stated rule:
//!  A. Single-move invalidation. (A1) a uniform 1000-pair sample: every changed pair must be dependent. (A2) targeted
//!     samples per move: 100 dependent pairs (exactly one endpoint in subtree(s)), 100 internal pairs (both in
//!     subtree(s)), 100 external pairs (both outside). Required: internal and external pairs never change; dependent
//!     pairs change (the count of unchanged dependent pairs is reported).
//!  B. Deferred observation cost. Timed sections contain only observer queries (dependency checks and scene
//!     construction are excluded). Lazy = relative observer on the mutated scene, no materialization. Eager =
//!     materialize every absolute position once, then the stable polar formula per pair. Break-even = the number of
//!     queries after which eager materialization pays for itself.
//!  C. Repeated mutation: K accepted moves in sequence on one evolving forest. Before each accepted move, six
//!     adversarial attempts are made (cycle, root, stale revision, non-Lorentz transform, dimension, out-of-range).
//!     Each must be refused with the matching error and leave the forest unchanged.
//!  D. Injected partial failure: a two-operation transaction, both operations valid on the current forest (checked by
//!     trial), failing after the first operation, must roll back to the exact prior state.
//!  E. Drift check: a forest rebuilt from the final structure and edges must reproduce the sentinel distances exactly.
//!  F. Exact crossing census of the full tree.
//! usage: mutation_lifecycle <h0scale-tree.json> <out.json> [K]

use std::fs;
use std::time::Instant;

use serde_json::{json, Value};
use thist_gf03::compile::{Scene, Scratch};
use thist_gf03::forest::{crossing_pairs, pair_depends_on_edge, run_transaction, Forest, ForestError, Op};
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

const DIM: usize = 8;

fn attachment(rng: &mut Lcg) -> Frame {
    let mut p = vec![0.0; DIM];
    let axis = rng.next_u(DIM);
    p[axis] = 0.3 * if rng.unit() < 0.5 { -1.0 } else { 1.0 };
    let mut r = vec![0.0; DIM * DIM];
    for i in 0..DIM {
        r[i * DIM + i] = if rng.unit() < 0.5 { 1.0 } else { -1.0 };
    }
    Frame::edge(&p, &r).unwrap()
}

fn same_state(a: &Forest, b: &Forest) -> bool {
    a.tree.parent == b.tree.parent && a.revision == b.revision && a.edge == b.edge
}

fn sample_pairs(rng: &mut Lcg, n: usize, count: usize) -> Vec<(usize, usize)> {
    let mut v = Vec::with_capacity(count);
    while v.len() < count {
        let x = rng.next_u(n);
        let y = rng.next_u(n);
        if x != y {
            v.push((x, y));
        }
    }
    v
}

fn pick_non_root(rng: &mut Lcg, n: usize, root: usize) -> usize {
    loop {
        let c = rng.next_u(n);
        if c != root {
            return c;
        }
    }
}

fn pick_outside(rng: &mut Lcg, tree: &Tree, s: usize) -> usize {
    loop {
        let c = rng.next_u(tree.len());
        if !tree.in_subtree(c, s) {
            return c;
        }
    }
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let raw: Value = serde_json::from_slice(&fs::read(&args[1]).unwrap()).unwrap();
    let k_moves: usize = args.get(3).map(|s| s.parse().unwrap()).unwrap_or(500);
    let nodes: Vec<String> = raw["nodes"].as_array().unwrap().iter().map(|v| v.as_str().unwrap().to_string()).collect();
    let edges: Vec<(String, String, f64)> = raw["edges"]
        .as_array()
        .unwrap()
        .iter()
        .map(|e| (e[0].as_str().unwrap().to_string(), e[1].as_str().unwrap().to_string(), e[2].as_f64().unwrap()))
        .collect();
    let tree = Tree::new(&nodes, &edges).unwrap();
    let n = tree.len();
    let dirs = gf02::spherical_directions(&tree, DIM);
    let frames: Vec<Frame> = (0..n)
        .map(|v| if v == tree.root { Frame::identity(DIM) } else { gf02::gf02_edge(&dirs[v], 2.0 * tree.weight[v]) })
        .collect();
    let anchors: Vec<String> = nodes.iter().map(|s| format!("anchor:{s}")).collect();
    let base = Forest::new(tree.clone(), DIM, frames, anchors.clone()).unwrap();
    let mut rng = Lcg(0x6C1F_E000_0001);

    // ------------------------------------------------------------------------------- A: single-move invalidation
    let scene_before = Scene::new(base.tree.clone(), DIM, base.edge.clone());
    let mut scratch = Scratch::new(DIM);
    let uniform = sample_pairs(&mut rng, n, 1000);
    let d_uniform: Vec<f64> = uniform.iter().map(|&(x, y)| scene_before.relative_distance_into(x, y, &mut scratch)).collect();
    let single_moves = 200usize;
    let (mut a1_dep, mut a1_changed, mut a1_changed_not_dep, mut a1_dep_unchanged) = (0u64, 0u64, 0u64, 0u64);
    let (mut a2_dep, mut a2_dep_changed, mut a2_internal, mut a2_internal_changed, mut a2_external, mut a2_external_changed) =
        (0u64, 0u64, 0u64, 0u64, 0u64, 0u64);
    let (mut lazy_q_ns, mut lazy_queries) = (0u128, 0u64);
    let (mut eager_build_ns, mut eager_lookup_ns, mut eager_queries) = (0u128, 0u128, 0u64);
    let mut predicted = Vec::new();
    let mut sizes = Vec::new();
    for _ in 0..single_moves {
        let s = pick_non_root(&mut rng, n, base.tree.root);
        let q = pick_outside(&mut rng, &base.tree, s);
        let att = attachment(&mut rng);
        let moved = match run_transaction(&base, &[Op::Relocate { s, q, edge: att, expected_rev: None }], None) {
            Ok(f) => f,
            Err((e, _)) => panic!("admissible move refused: {e:?}"),
        };
        predicted.push(crossing_pairs(&base.tree, s));
        let sub = base.tree.subtree_nodes(s);
        sizes.push(sub.len());
        let outside: Vec<usize> = (0..n).filter(|&v| !base.tree.in_subtree(v, s)).collect();
        let scene_after = Scene::new(moved.tree.clone(), DIM, moved.edge.clone());
        let mut sc = Scratch::new(DIM);
        // A1: uniform sample, dependency rule
        for (idx, &(x, y)) in uniform.iter().enumerate() {
            let dep = pair_depends_on_edge(&base.tree, x, y, s);
            let d_after = scene_after.relative_distance_into(x, y, &mut sc);
            let changed = (d_after - d_uniform[idx]).abs() > 1e-9 * (1.0 + d_uniform[idx]);
            if dep {
                a1_dep += 1;
            }
            if changed {
                a1_changed += 1;
                if !dep {
                    a1_changed_not_dep += 1;
                }
            } else if dep {
                a1_dep_unchanged += 1;
            }
        }
        // A2: targeted categories, distances before and after computed on the same pairs
        let mut cat_pairs: Vec<(u8, usize, usize)> = Vec::new();
        for _ in 0..100 {
            cat_pairs.push((0, sub[rng.next_u(sub.len())], outside[rng.next_u(outside.len())]));
            cat_pairs.push((1, sub[rng.next_u(sub.len())], sub[rng.next_u(sub.len())]));
            cat_pairs.push((2, outside[rng.next_u(outside.len())], outside[rng.next_u(outside.len())]));
        }
        for &(cat, x, y) in &cat_pairs {
            if x == y {
                continue;
            }
            let before = scene_before.relative_distance_into(x, y, &mut sc);
            let after = scene_after.relative_distance_into(x, y, &mut sc);
            let changed = (after - before).abs() > 1e-9 * (1.0 + before);
            match cat {
                0 => {
                    a2_dep += 1;
                    if changed {
                        a2_dep_changed += 1;
                    }
                }
                1 => {
                    a2_internal += 1;
                    if changed {
                        a2_internal_changed += 1;
                    }
                }
                _ => {
                    a2_external += 1;
                    if changed {
                        a2_external_changed += 1;
                    }
                }
            }
        }
        // B: observer query timing only (pairs for the lazy run are the uniform sample)
        let t0 = Instant::now();
        let mut acc = 0.0;
        for &(x, y) in &uniform {
            acc += scene_after.relative_distance_into(x, y, &mut sc);
        }
        lazy_q_ns += t0.elapsed().as_nanos();
        lazy_queries += uniform.len() as u64;
        std::hint::black_box(acc);
        let t1 = Instant::now();
        let eager = moved.materialize_all();
        eager_build_ns += t1.elapsed().as_nanos();
        let t2 = Instant::now();
        let mut acc2 = 0.0;
        for &(x, y) in &uniform {
            acc2 += stable_distance(&eager[x], &eager[y]);
        }
        eager_lookup_ns += t2.elapsed().as_nanos();
        eager_queries += uniform.len() as u64;
        std::hint::black_box(acc2);
    }
    let lazy_ns_q = lazy_q_ns as f64 / lazy_queries as f64;
    let eager_ns_q = eager_lookup_ns as f64 / eager_queries as f64;
    let eager_ms_build = eager_build_ns as f64 / single_moves as f64 / 1e6;
    let breakeven = if lazy_ns_q > eager_ns_q { Some((eager_build_ns as f64 / single_moves as f64) / (lazy_ns_q - eager_ns_q)) } else { None };
    let mean_pred_sample = predicted.iter().map(|&c| c as f64).sum::<f64>() / single_moves as f64 / ((n * (n - 1) / 2) as f64) * uniform.len() as f64;

    // ------------------------------------------------------------------------------- C: repeated mutation
    let mut forest = base.clone();
    let mut refusals = json!({"cycle": 0, "root": 0, "stale_revision": 0, "invalid_transform": 0, "dimension": 0, "node_out_of_range": 0});
    let mut attempted = 0u64;
    let mut violations = 0u64;
    let mut accepted = 0usize;
    let sentinels = sample_pairs(&mut rng, n, 400);
    let mut max_residual = 0.0_f64;
    let t_rep = Instant::now();
    for _ in 0..k_moves {
        let s = pick_non_root(&mut rng, n, forest.tree.root);
        let q = pick_outside(&mut rng, &forest.tree, s);
        let inside = forest.tree.subtree_nodes(s);
        let attempts: Vec<(&str, Op)> = vec![
            ("cycle", Op::Relocate { s, q: inside[rng.next_u(inside.len())], edge: attachment(&mut rng), expected_rev: None }),
            ("root", Op::Relocate { s: forest.tree.root, q, edge: attachment(&mut rng), expected_rev: None }),
            ("stale_revision", Op::Relocate { s, q, edge: attachment(&mut rng), expected_rev: Some(forest.revision[s] + 1) }),
            ("invalid_transform", Op::Relocate { s, q, edge: Frame { m: DIM, g: vec![2.0; (DIM + 1) * (DIM + 1)] }, expected_rev: None }),
            ("dimension", Op::Relocate { s, q, edge: Frame::identity(3), expected_rev: None }),
            ("node_out_of_range", Op::Relocate { s, q: n + 5, edge: attachment(&mut rng), expected_rev: None }),
        ];
        for (name, op) in attempts {
            attempted += 1;
            match run_transaction(&forest, &[op], None) {
                Err((e, rolled)) => {
                    let key = match e {
                        ForestError::Cycle { .. } => "cycle",
                        ForestError::RootCannotMove => "root",
                        ForestError::StaleRevision { .. } => "stale_revision",
                        ForestError::InvalidTransform(_) => "invalid_transform",
                        ForestError::DimensionMismatch { .. } => "dimension",
                        ForestError::NodeOutOfRange(_) => "node_out_of_range",
                        _ => "other",
                    };
                    if key != name {
                        violations += 1;
                    }
                    if !same_state(&rolled, &forest) {
                        violations += 1;
                    }
                    refusals[key] = json!(refusals[key].as_u64().unwrap_or(0) + 1);
                }
                Ok(_) => violations += 1,
            }
        }
        let before = forest.clone();
        forest = match run_transaction(&forest, &[Op::Relocate { s, q, edge: attachment(&mut rng), expected_rev: None }], None) {
            Ok(f) => f,
            Err((e, _)) => panic!("admissible move refused: {e:?}"),
        };
        accepted += 1;
        if same_state(&before, &forest) {
            violations += 1;
        }
        for v in 0..forest.edge.len() {
            if v != forest.tree.root {
                max_residual = max_residual.max(forest.edge[v].lorentz_residual());
            }
        }
    }
    let repeated_seconds = t_rep.elapsed().as_secs_f64();

    // ------------------------------------------------------------------------------- D: injected partial failure
    let s1 = pick_non_root(&mut rng, n, forest.tree.root);
    let q1 = pick_outside(&mut rng, &forest.tree, s1);
    let op1 = Op::Relocate { s: s1, q: q1, edge: attachment(&mut rng), expected_rev: None };
    let mid = run_transaction(&forest, std::slice::from_ref(&op1), None).expect("first op valid");
    let s2 = pick_non_root(&mut rng, n, mid.tree.root);
    let q2 = pick_outside(&mut rng, &mid.tree, s2);
    let op2 = Op::Relocate { s: s2, q: q2, edge: attachment(&mut rng), expected_rev: None };
    let (rolled_ok, injected_err) = match run_transaction(&forest, &[op1, op2], Some(1)) {
        Err((e, rolled)) => (same_state(&rolled, &forest), format!("{e:?}")),
        Ok(_) => (false, "no failure injected".into()),
    };

    // ------------------------------------------------------------------------------- E: drift / rebuild
    let fresh = Forest::new(forest.tree.clone(), DIM, forest.edge.clone(), anchors.clone()).unwrap();
    let s_scene = Scene::new(forest.tree.clone(), DIM, forest.edge.clone());
    let f_scene = Scene::new(fresh.tree.clone(), DIM, fresh.edge.clone());
    let mut sc = Scratch::new(DIM);
    let mut max_rebuild_diff = 0.0_f64;
    for &(x, y) in &sentinels {
        let a = s_scene.relative_distance_into(x, y, &mut sc);
        let b = f_scene.relative_distance_into(x, y, &mut sc);
        max_rebuild_diff = max_rebuild_diff.max((a - b).abs());
    }

    // ------------------------------------------------------------------------------- F: exact census
    let mut total_incidence: u128 = 0;
    let mut max_single = 0u64;
    for s in 0..n {
        if s != base.tree.root {
            let c = crossing_pairs(&base.tree, s);
            total_incidence += c as u128;
            max_single = max_single.max(c);
        }
    }

    let out = json!({
        "tree": {"nodes": n, "dimension": DIM, "tau": 2.0, "source": args[1]},
        "A1_uniform_sample_dependency_rule": {
            "moves": single_moves, "pairs_per_move": uniform.len(),
            "dependent_pair_observations": a1_dep, "changed_pair_observations": a1_changed,
            "changed_but_not_dependent_violations": a1_changed_not_dep,
            "dependent_but_unchanged": a1_dep_unchanged,
            "mean_predicted_dependent_pairs_per_move": mean_pred_sample,
        },
        "A2_targeted_categories": {
            "dependent_observations": a2_dep, "dependent_changed": a2_dep_changed,
            "internal_observations": a2_internal, "internal_changed (must be 0)": a2_internal_changed,
            "external_observations": a2_external, "external_changed (must be 0)": a2_external_changed,
            "subtree_size_min": sizes.iter().min(), "subtree_size_max": sizes.iter().max(),
        },
        "B_deferred_observation_cost": {
            "lazy_ns_per_query_relative_observer": lazy_ns_q,
            "eager_materialize_ms_per_move": eager_ms_build,
            "eager_lookup_ns_per_query_stable_formula": eager_ns_q,
            "breakeven_queries_before_eager_pays": breakeven,
            "note": "wall-clock on one machine; observer queries only; not a benchmark claim",
        },
        "C_repeated_mutation": {
            "accepted_moves": accepted, "adversarial_attempts": attempted, "refusals_by_kind": refusals,
            "adversarial_or_state_violations": violations,
            "max_lorentz_residual_stored_edges": max_residual, "seconds": repeated_seconds,
        },
        "D_injected_partial_failure": {"rolled_back_exactly": rolled_ok, "error": injected_err},
        "E_drift_rebuild": {"sentinel_pairs": sentinels.len(), "max_abs_diff_fresh_vs_mutated": max_rebuild_diff},
        "F_crossing_census_full_tree": {
            "sum_over_non_root_nodes_s_times_N_minus_s": total_incidence.to_string(),
            "max_single_node": max_single, "pairs_total": n * (n - 1) / 2,
        },
    });
    fs::write(&args[2], serde_json::to_string_pretty(&out).unwrap()).unwrap();
    println!("{}", serde_json::to_string_pretty(&out).unwrap());
}

//! R03-A: what the historical cone evaluator, bounded traversal and graph oracle actually guarantee.
//! usage: anatomy <out_dir>

use serde_json::{json, Value};
use thist_gf04::io;
use thist_gf04::legacy::{evaluate, Profile, DOCUMENT_CONTAINMENT, TYPE_HIERARCHY};
use thist_gf04::oracle::{Dag, Forest, NONE};
use thist_gf04::relation::{traverse, Budget};

fn polar(angle: f32, radius: f32) -> (Vec<f32>, f32) {
    (vec![angle.cos(), angle.sin()], radius)
}

/// Smallest chain a → b → c with both edges placements and a → c not.
fn nontransitive(p: &Profile) -> Value {
    for r1 in [0.3f32, 0.6, 1.0] {
        for i in 1..200 {
            let step = i as f32 * 0.01;
            let (a, b, c) = (polar(0.0, r1), polar(step, r1 + 0.5), polar(2.0 * step, r1 + 1.0));
            let (ab, bc, ac) = (evaluate(p, &a, &b), evaluate(p, &b, &c), evaluate(p, &a, &c));
            if ab.placement && bc.placement && !ac.placement {
                return json!({"profile": p.name, "found": true, "angle_step_rad": step, "radii": [r1, r1 + 0.5, r1 + 1.0],
                              "a_b": ab.placement, "b_c": bc.placement, "a_c": ac.placement, "a_c_contained": ac.contained});
            }
        }
    }
    json!({"profile": p.name, "found": false})
}

fn oracle_agreement(parent: Vec<usize>) -> Value {
    let f = io::forest(parent);
    let dag = Dag::new(f.parent.iter().map(|&p| if p == NONE { vec![] } else { vec![p] }).collect()).unwrap();
    let (mut pairs, mut walk, mut closure, mut anc) = (0u64, 0u64, 0u64, 0u64);
    for a in 0..f.len() {
        for b in 0..f.len() {
            if a != b {
                pairs += 1;
                let t = f.is_ancestor(a, b);
                anc += t as u64;
                walk += (t != f.is_ancestor_walk(a, b)) as u64;
                closure += (t != dag.is_ancestor(a, b)) as u64;
            }
        }
    }
    json!({"nodes": f.len(), "directed_pairs": pairs, "ancestor_pairs": anc, "disagree_parent_walk": walk, "disagree_closure": closure})
}

fn main() {
    let out = std::env::args().nth(1).expect("out dir");
    // v15 height limits: each call is bounded, so the reached relation is not transitive by construction.
    let chain: Vec<Vec<(usize, f64)>> = (0..6).map(|i| if i < 5 { vec![(i + 1, 0.2)] } else { vec![] }).collect();
    let b = Budget { max_hops: 2, max_results: 24, max_cost: 0.8 };
    let r = |s: usize| traverse(&chain, s, b).0;
    let bounded = json!({"budget": "max_hops 2, max_results 24, max_cost 0.80 (v15 Lookup height)",
        "reach_0": r(0), "reach_2": r(2), "node_4_from_2": r(2).contains(&4), "node_4_from_0": r(0).contains(&4),
        "reading": "a traversal budget, not an order: 0 reaches 2 and 2 reaches 4, but 0 does not reach 4"});
    // Multiple parents: tree intervals do not apply.
    let dag = Dag::new(vec![vec![], vec![0], vec![0], vec![1, 2], vec![3]]).unwrap();
    let dag_report = json!({"multi_parent_nodes": dag.tree_assumption_breaks(),
        "both_parents_are_ancestors_of_4": dag.is_ancestor(1, 4) && dag.is_ancestor(2, 4),
        "single_parent_tree_would_record_only_one": true,
        "cycle_refused": Dag::new(vec![vec![1], vec![0]]).is_err(),
        "forest_cycle_refused": Forest::new(vec![1, 0]).is_err()});
    let agreement: Vec<Value> = [
        io::kary(3, 4), io::kary(2, 7), io::chain(64), io::star(128), io::caterpillar(60),
        io::random_tree(300, 0, 5), io::random_tree(300, 3, 6),
    ]
    .into_iter()
    .map(oracle_agreement)
    .collect();
    let report = json!({"historical_predicate_nontransitivity": [nontransitive(&TYPE_HIERARCHY), nontransitive(&DOCUMENT_CONTAINMENT)],
        "bounded_traversal": bounded, "dag_controls": dag_report, "oracle_agreement": agreement});
    std::fs::write(format!("{out}/anatomy.json"), serde_json::to_string_pretty(&report).unwrap()).unwrap();
    println!("ok");
}

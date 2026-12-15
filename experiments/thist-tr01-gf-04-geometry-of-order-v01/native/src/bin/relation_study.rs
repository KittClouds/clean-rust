//! R03-E: typed composition, inverses, open-world answers and candidate traversal with authoritative validation.
//! usage: relation_study <out_dir> <h0-tree.json>

use std::time::Instant;

use serde_json::{json, Value};
use thist_gf04::cone::*;
use thist_gf04::io;
use thist_gf04::legacy;
use thist_gf04::oracle::{Forest, NONE};
use thist_gf04::place::*;
use thist_gf04::relation::*;

fn step(a: usize, rel: RelationId, b: usize, context: u32, evidence: &'static str) -> Assertion {
    Assertion { a, rel, b, context, evidence }
}

fn composition() -> Value {
    use RelationId::*;
    let mut table = Vec::new();
    let (mut admitted, mut refused) = (0, 0);
    for r1 in ALL {
        for r2 in ALL {
            match compose(&[step(0, r1, 1, 1, "e1"), step(1, r2, 2, 1, "e2")]) {
                Ok(i) => {
                    admitted += 1;
                    table.push(json!([r1, r2, i.rel]));
                }
                Err(Obstruction::NoCompositionRule(..)) => refused += 1,
                Err(e) => panic!("unexpected {e:?}"),
            }
        }
    }
    // Inverse coherence: r1∘r2 = r3 must imply inv(r2)∘inv(r1) = inv(r3).
    let (mut checked, mut incoherent) = (0, 0);
    for r1 in ALL {
        for &(r2, r3) in &contract(r1).composition_rules {
            if let (Some(a), Some(b), Some(c)) = (contract(r2).inverse, contract(r1).inverse, contract(r3).inverse) {
                checked += 1;
                let ok = compose(&[step(0, a, 1, 1, "x"), step(1, b, 2, 1, "y")]).map(|i| i.rel == c).unwrap_or(false);
                incoherent += (!ok) as u32;
            }
        }
    }
    let involution = ALL.iter().all(|&r| contract(r).inverse.map_or(true, |i| contract(i).inverse == Some(r)));
    let case = |p: &[Assertion]| match compose(p) {
        Ok(i) => json!({"inferred": i.rel, "provenance": i.provenance}),
        Err(e) => json!({"obstruction": format!("{e:?}")}),
    };
    let cases = json!({
        "before_before_same_timeline": case(&[step(0, Before, 1, 1, "t1"), step(1, Before, 2, 1, "t2")]),
        "before_before_two_timelines": case(&[step(0, Before, 1, 1, "t1"), step(1, Before, 2, 2, "t2")]),
        "is_a_across_taxonomies": case(&[step(0, IsA, 1, 1, "a"), step(1, IsA, 2, 2, "b")]),
        "supports_supports": case(&[step(0, Supports, 1, 1, "a"), step(1, Supports, 2, 1, "b")]),
        "supports_contradicts": case(&[step(0, Supports, 1, 1, "a"), step(1, Contradicts, 2, 1, "b")]),
        "causes_causes": case(&[step(0, Causes, 1, 1, "a"), step(1, Causes, 2, 1, "b")]),
        "similar_similar": case(&[step(0, Similar, 1, 1, "a"), step(1, Similar, 2, 1, "b")]),
        "mixed_before_causes": case(&[step(0, Before, 1, 1, "a"), step(1, Causes, 2, 1, "b")]),
        "missing_evidence": case(&[step(0, Parent, 1, 1, "a"), step(1, Parent, 2, 1, "")]),
        "disconnected": case(&[step(0, Parent, 1, 1, "a"), step(3, Parent, 2, 1, "b")]),
        "three_step_parent_chain": case(&[step(0, Parent, 1, 1, "a"), step(1, Parent, 2, 1, "b"), step(2, Parent, 3, 1, "c")]),
    });
    json!({"relations": ALL.len(), "ordered_pairs": ALL.len() * ALL.len(), "admitted": admitted, "refused": refused,
        "admitted_table": table, "inverse_coherence": {"checked": checked, "incoherent": incoherent, "inverse_is_involution": involution},
        "cases": cases})
}

fn open_world() -> Value {
    use RelationId::*;
    let mut s = Store::default();
    s.assert(0, Parent, 1);
    s.assert(0, Ancestor, 1);
    s.assert(0, Ancestor, 2);
    s.assert(4, Supports, 5);
    s.closed.insert(Ancestor, [0, 1, 2].into_iter().collect());
    s.domain.insert(Before, [6, 7].into_iter().collect());
    let q = |a, r, b| format!("{:?}", s.authority(a, r, b));
    json!({"admitted": q(0, Ancestor, 1), "inverse_admitted": q(1, Descendant, 0), "absent_inside_closed_scope": q(1, Ancestor, 2),
        "absent_outside_closed_scope": q(0, Ancestor, 9), "absent_parent_edge_not_closed": q(2, Parent, 1),
        "absent_support_is_not_false": q(5, Supports, 4), "outside_relation_domain": q(0, Before, 6),
        "note": "Geometric observations have their own type and never write into this store."})
}

fn caps_p2(f: &Forest, dim: usize, k: K) -> Vec<Option<Cap>> {
    distance_first(f, dim, 2.0).iter().map(|p| Cap::of(p, k)).collect()
}

/// "All descendants of x" answered by each route, for every non-root x.
fn traversal(f: &Forest, label: &str) -> Value {
    let n = f.len();
    let k: K = (2, 5);
    let adj: Vec<Vec<(usize, f64)>> = (0..n).map(|v| f.children[v].iter().map(|&c| (c, 0.2)).collect()).collect();
    let truth_total: u64 = (0..n).filter(|&x| !f.is_root(x)).map(|x| f.subtree(x).len() as u64 - 1).sum();
    let mut out = Vec::new();
    let mut run = |name: &str, candidates: &dyn Fn(usize) -> (Vec<usize>, u64), validate: bool| {
        let t = Instant::now();
        let (mut hits, mut false_pred, mut examined, mut validated, mut walk_steps) = (0u64, 0u64, 0u64, 0u64, 0u64);
        for x in 1..n {
            let (c, e) = candidates(x);
            examined += e;
            for y in c {
                if y == x {
                    continue;
                }
                let ok = f.is_ancestor(x, y);
                if validate {
                    // Authoritative check by parent walk; only admitted relations survive.
                    validated += 1;
                    let mut v = f.parent[y];
                    while v != NONE && v != x {
                        v = f.parent[v];
                        walk_steps += 1;
                    }
                    if v != x {
                        continue;
                    }
                }
                if ok {
                    hits += 1;
                } else {
                    false_pred += 1;
                }
            }
        }
        out.push(json!({"route": name, "true_pairs": truth_total, "found": hits, "omitted": truth_total - hits,
            "false_predictions": false_pred, "edges_or_pairs_examined": examined, "validations": validated,
            "validation_parent_steps": walk_steps, "total_ms": t.elapsed().as_secs_f64() * 1e3}));
    };
    let big = Budget { max_hops: usize::MAX, max_results: usize::MAX, max_cost: f64::INFINITY };
    run("exact_graph_traversal", &|x| traverse(&adj, x, big), false);
    for (nm, b) in [("bounded_lookup_h2_r24_c0.8", Budget { max_hops: 2, max_results: 24, max_cost: 0.8 }),
                    ("bounded_h4_r48_c2.0", Budget { max_hops: 4, max_results: 48, max_cost: 2.0 })] {
        run(nm, &|x| traverse(&adj, x, b), false);
    }
    let geo: [(&str, Vec<Option<Cap>>); 2] = [
        ("P2_distance_first_dim8", caps_p2(f, 8, k)),
        ("P3_cone_arc_sectors", {
            let c = cone_arc(f, k, 0.05, 0.95, true);
            (0..n).map(|v| if f.is_root(v) { None } else { Some(c[v].clone()) }).collect()
        }),
    ];
    for (nm, caps) in &geo {
        let cand = |x: usize| {
            let c: Vec<usize> = (1..n).filter(|&y| y != x && cap_obs(caps, x, y).accepts()).collect();
            (c, n as u64 - 2)
        };
        run(&format!("geometric_{nm}"), &cand, false);
        run(&format!("geometric_{nm}_validated"), &cand, true);
    }
    let pl = semantic_radial(f, 8, 0.35, 0.35, 17);
    for p in [legacy::TYPE_HIERARCHY, legacy::DOCUMENT_CONTAINMENT] {
        // Historical use: walk graph edges, continuing only where the parent-child cone places the child.
        let walk = |x: usize| {
            let (mut stack, mut got, mut e) = (vec![x], Vec::new(), 0u64);
            while let Some(v) = stack.pop() {
                for &c in &f.children[v] {
                    e += 1;
                    if legacy::evaluate(&p, &pl[v], &pl[c]).placement {
                        got.push(c);
                        stack.push(c);
                    }
                }
            }
            (got, e)
        };
        run(&format!("graph_walk_filtered_by_C0_{}", p.name), &walk, false);
    }
    json!({"tree": label, "nodes": n, "routes": out})
}

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let (out, h0) = (&a[1], &a[2]);
    let t121 = io::forest(io::kary(3, 4));
    let real = io::forest(io::load_gf02_tree(h0).1);
    // Geometric direction against logical direction: the cone runs from general to specific; is_a runs back.
    let f = &t121;
    let c = cone_arc(f, (2, 5), 0.05, 0.95, true);
    let (general, specific) = (f.children[0][0], f.children[f.children[0][0]][0]);
    let direction = json!({"cone_contains(general, specific)": cap_contains(&c[general], &c[specific]),
        "cone_contains(specific, general)": cap_contains(&c[specific], &c[general]),
        "logical_reading": "is_a(specific, general) is the inverse direction of the cone observation"});
    let report = json!({"composition": composition(), "open_world": open_world(), "direction": direction,
        "traversal": [traversal(&t121, "ternary121 synthetic"), traversal(&real, "h0 heading tree (real)")]});
    std::fs::write(format!("{out}/relation-study.json"), serde_json::to_string_pretty(&report).unwrap()).unwrap();
    println!("ok");
}

//! R05-E real anchors: the validity engines on GF02's h0scale AST tree with its admitted span anchors.
//! The angle of a pair is the angle between the two spans' anchor directions (the query is anchored: it is a
//! span, excluded from its own candidates).  No label, no quality claim: exactness and work only.
//! usage: e_real <h0scale-tree.json> <h0scale-docs.f32> <out.json> [seed]

use serde_json::{json, Value};
use std::collections::HashMap;
use thist_gf06::forest::{Field, Tree, NONE};
use thist_gf06::util::{timed, Rng};
use thist_gf06::validity::{stateless_front, top_k, LowerBound, Query, Ranking, Witness, Work};

const DIM: usize = 768;

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let seed: u64 = a.get(4).map_or(4040, |s| s.parse().unwrap());
    let tree: Value = serde_json::from_slice(&std::fs::read(&a[1]).unwrap()).unwrap();
    let names: Vec<&str> = tree["nodes"].as_array().unwrap().iter().map(|x| x.as_str().unwrap()).collect();
    let index: HashMap<&str, u32> = names.iter().enumerate().map(|(i, &s)| (s, i as u32)).collect();
    let mut parent = vec![NONE; names.len()];
    let mut len = vec![0.0; names.len()];
    for e in tree["edges"].as_array().unwrap() {
        let c = index[e[1].as_str().unwrap()] as usize;
        parent[c] = index[e[0].as_str().unwrap()];
        len[c] = e[2].as_f64().unwrap();
    }
    let t = Tree::new(parent, len);
    let bytes = std::fs::read(&a[2]).unwrap();
    let raw: Vec<f32> = bytes.chunks_exact(4).map(|c| f32::from_le_bytes(c.try_into().unwrap())).collect();
    let members = tree["membership"].as_array().unwrap();
    assert_eq!(raw.len(), members.len() * DIM);
    // a span at Poincare radius zero is stored as the zero vector: it has no direction, so no angle is defined
    let spans: Vec<(u32, Vec<f64>)> = members
        .iter()
        .filter_map(|m| {
            let row = m["numeric_id"].as_u64().unwrap() as usize - 1;
            let v = &raw[row * DIM..(row + 1) * DIM];
            let n = v.iter().map(|&x| (x as f64).powi(2)).sum::<f64>().sqrt();
            (n > 0.0).then(|| (index[m["node"].as_str().unwrap()], v.iter().map(|&x| x as f64 / n).collect()))
        })
        .collect();

    let mut rng = Rng::new(seed);
    let qs: Vec<Query> = (0..16)
        .map(|_| {
            let s = rng.below(spans.len());
            let (p, q) = &spans[s];
            let cands = spans
                .iter()
                .enumerate()
                .filter(|(i, _)| *i != s)
                .map(|(_, (v, x))| {
                    let dot: f64 = q.iter().zip(x).map(|(a, b)| a * b).sum();
                    // a zero angle is a legal observation; no floor is applied
                    (*v, dot.clamp(-1.0, 1.0).acos())
                })
                .collect();
            Query { p: *p, cands, k: 10 }
        })
        .collect();
    let mut all_theta: Vec<f64> = qs.iter().flat_map(|q| q.cands.iter().map(|c| c.1)).collect();
    all_theta.sort_by(|a, b| a.total_cmp(b));
    let max_depth = t.depth.iter().max().copied().unwrap_or(0);

    let mut out = vec![];
    for (wells, load) in [(64usize, "remote"), (64, "central"), (64, "mixed"), (512, "remote"), (512, "central"), (512, "mixed")] {
        let mut f = Field::new(t.n(), 3.0);
        while f.hubs().len() < wells {
            f.set(rng.below(t.n()) as u32, (1 + rng.below(47)) as f64 / 16.0);
        }
        let mut far: Vec<(f64, u32)> = (0..t.n() as u32)
            .map(|z| (qs.iter().map(|q| t.dist(q.p, z)).fold(f64::INFINITY, f64::min), z))
            .collect();
        far.sort_by(|a, b| b.0.total_cmp(&a.0));
        far.truncate(t.n() / 20);
        let mut field = f.clone();
        let script: Vec<(u32, f64)> = (0..60)
            .map(|i| {
                let z = match load {
                    "remote" => far[rng.below(far.len())].1,
                    "central" => qs[rng.below(qs.len())].p,
                    _ if i % 3 == 0 && !field.hubs().is_empty() => field.hubs()[rng.below(field.hubs().len())],
                    _ => rng.below(t.n()) as u32,
                };
                let m = if field.well[z as usize].is_finite() && rng.below(2) == 0 { 3.0 } else { (1 + rng.below(47)) as f64 / 16.0 };
                field.set(z, m);
                (z, m)
            })
            .collect();

        let mut base = Work::default();
        let mut field = f.clone();
        let (truth, t_front) = timed(|| {
            script
                .iter()
                .map(|&(z, m)| {
                    field.set(z, m);
                    qs.iter().map(|q| stateless_front(&t, &field, q, &mut base)).collect::<Vec<Ranking>>()
                })
                .collect::<Vec<_>>()
        });
        let mut engines = vec![json!({"engine": "stateless_front", "build_s": 0.0, "serve_s": t_front, "itineraries": base.itineraries, "wrong": 0})];
        {
            let mut field = f.clone();
            let mut w = Work::default();
            let (mut wrong, mut serve, mut skipped) = (0usize, 0.0, 0u64);
            let (mut ranks, build) = timed(|| qs.iter().map(|q| stateless_front(&t, &field, q, &mut w)).collect::<Vec<Ranking>>());
            for (step, &(z, m)) in script.iter().enumerate() {
                let (_, s) = timed(|| {
                    field.set(z, m);
                    for (r, q) in ranks.iter_mut().zip(&qs) {
                        if r.len() == q.k && t.dist(q.p, z) > r[q.k - 1].0 {
                            skipped += 1;
                        } else {
                            *r = stateless_front(&t, &field, q, &mut w);
                        }
                    }
                });
                serve += s;
                wrong += ranks.iter().zip(&truth[step]).filter(|(a, b)| a != b).count();
            }
            engines.push(json!({"engine": "front_immune_control", "build_s": build, "serve_s": serve, "itineraries": w.itineraries,
                "immune": skipped, "cache_bytes": 0, "wrong": wrong}));
        }
        for name in ["lower_bound_transport", "witness_adaptive", "lower_bound_front_build", "witness_front_build"] {
            let mut field = f.clone();
            let (mut w, mut wb) = (Work::default(), Work::default());
            let mut journal = vec![];
            let mut wrong = 0;
            let mut serve = 0.0;
            let build;
            if name.starts_with("lower_bound") {
                let (mut es, s) = timed(|| qs.iter().map(|q| if name.ends_with("front_build") { LowerBound::from_front(&t, &field, q, 0, &mut wb) } else { LowerBound::new(&t, &field, q, 0, &mut wb) }).collect::<Vec<_>>());
                build = s;
                for (step, &(z, m)) in script.iter().enumerate() {
                    let (got, s) = timed(|| {
                        journal.push((z, field.well[z as usize]));
                        field.set(z, m);
                        es.iter_mut().zip(&qs).map(|(e, q)| e.update(&t, &field, q, &journal, &mut w).clone()).collect::<Vec<_>>()
                    });
                    serve += s;
                    wrong += got.iter().zip(&truth[step]).filter(|(a, b)| a != b).count();
                }
            } else {
                let (mut es, s) = timed(|| qs.iter().map(|q| if name.ends_with("front_build") { Witness::from_front(&t, &field, q, 0, &mut wb) } else { Witness::new(&t, &field, q, 0, true, &mut wb) }).collect::<Vec<_>>());
                build = s;
                for e in &mut es {
                    e.lazy = true;
                    e.reseed_above = Some(4.0);
                }
                for (step, &(z, m)) in script.iter().enumerate() {
                    let (got, s) = timed(|| {
                        journal.push((z, field.well[z as usize]));
                        field.set(z, m);
                        es.iter_mut().zip(&qs).map(|(e, q)| e.update(&t, &field, q, &journal, &mut w).clone()).collect::<Vec<_>>()
                    });
                    serve += s;
                    wrong += got.iter().zip(&truth[step]).filter(|(a, b)| a != b).count();
                }
            }
            engines.push(json!({"engine": name, "build_s": build, "serve_s": serve, "itineraries": w.itineraries, "immune": w.immune,
                "repaired": w.repaired, "full": w.full, "rescans": w.candidate_rescans, "wrong": wrong}));
        }
        // how much the warped geometry departs from the two simple orderings it is built from (descriptive)
        let mut scratch = Work::default();
        let (mut vs_angle, mut vs_tree) = (0.0, 0.0);
        for q in &qs {
            let warped = stateless_front(&t, &f, q, &mut scratch);
            let angle = top_k(q.cands.iter().enumerate().map(|(i, c)| (c.1, i as u32)), q.k);
            let hop = top_k(q.cands.iter().enumerate().map(|(i, c)| (t.dist(q.p, c.0), i as u32)), q.k);
            let overlap = |other: &Ranking| warped.iter().filter(|x| other.iter().any(|y| y.1 == x.1)).count() as f64 / q.k as f64;
            vs_angle += overlap(&angle) / qs.len() as f64;
            vs_tree += overlap(&hop) / qs.len() as f64;
        }
        out.push(json!({"wells": wells, "load": load, "edits": script.len(), "queries": qs.len(), "engines": engines,
            "top10_overlap_with_angle_order": vs_angle, "top10_overlap_with_tree_order": vs_tree}));
    }
    let res = json!({"seed": seed, "nodes": t.n(), "spans": members.len(), "spans_with_a_direction": spans.len(), "spans_refused_zero_anchor": members.len() - spans.len(),
        "distinct_edge_lengths": t.len.iter().skip(1).map(|x| x.to_bits()).collect::<std::collections::BTreeSet<_>>().len(), "max_depth": max_depth,
        "theta": {"min": all_theta[0], "median": all_theta[all_theta.len() / 2], "max": all_theta[all_theta.len() - 1]},
        "runs": out});
    std::fs::write(&a[3], serde_json::to_string_pretty(&res).unwrap()).unwrap();
    println!("ok");
}

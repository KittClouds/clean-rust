//! R03-C: construction arms, order fidelity and distance fidelity on development populations.
//! usage: construction_atlas <out_dir>

use std::time::Instant;

use serde_json::{json, Value};
use thist_gf03::frame::stable_distance;
use thist_gf04::cone::*;
use thist_gf04::io;
use thist_gf04::legacy;
use thist_gf04::metrics::{distortion, evaluate, OrderReport};
use thist_gf04::oracle::Forest;
use thist_gf04::place::*;
use thist_gf04::region;

fn entry(arm: &str, params: Value, order: &OrderReport, dist: Value, bytes_per_node: usize, build_us: f64, observe_s: f64) -> Value {
    json!({"arm": arm, "params": params, "order": order, "distortion": dist, "bytes_per_node": bytes_per_node,
           "build_us": build_us, "evaluate_s": observe_s})
}

fn timed<T>(f: impl FnOnce() -> T) -> (T, f64) {
    let t = Instant::now();
    let v = f();
    (v, t.elapsed().as_secs_f64())
}


fn geo_dist(f: &Forest, pts: &[Vec<f64>]) -> Value {
    json!(distortion(f, 0, 0, |a, b| stable_distance(&pts[a], &pts[b])))
}

fn arm_p2(f: &Forest, dim: usize, tau: f64, k: K) -> Value {
    let (pts, build) = timed(|| distance_first(f, dim, tau));
    let o = origin(dim);
    let (order, t) = timed(|| evaluate(f, |x, y| c2_algebraic(&o, &pts[x], &pts[y], k, 0.0)));
    entry("P2_distance_first", json!({"dim": dim, "tau": tau, "k": kf(k), "observer": "C2"}), &order, geo_dist(f, &pts), 8 * (dim + 1), build * 1e6, t)
}

fn arm_p1(f: &Forest, p: &legacy::Profile) -> Vec<Value> {
    let (pl, build) = timed(|| semantic_radial(f, 8, 0.35, 0.35, 17));
    let polar = |a: usize, b: usize| {
        let c: f64 = pl[a].0.iter().zip(&pl[b].0).map(|(x, y)| (*x as f64) * (*y as f64)).sum();
        let (r, s) = (pl[a].1 as f64, pl[b].1 as f64);
        (r.cosh() * s.cosh() - r.sinh() * s.sinh() * c).max(1.0).acosh()
    };
    let dist = json!(distortion(f, 0, 0, polar));
    ["placement_verdict", "aperture_and_descent"]
        .iter()
        .map(|mode| {
            let (order, t) = timed(|| {
                evaluate(f, |x, y| {
                    let e = legacy::evaluate(p, &pl[x], &pl[y]);
                    let yes = if *mode == "placement_verdict" { e.placement } else { e.contained };
                    if yes { Obs::Inside } else { Obs::Outside }
                })
            });
            entry("P1_historical_C0", json!({"profile": p.name, "mode": mode, "anchors": "synthetic, seed 17", "dim": 8}), &order, dist.clone(), 8 * 4 + 4, build * 1e6, t)
        })
        .collect()
}

fn margins(f: &Forest, caps: &[Cap]) -> (f64, f64) {
    let (mut pos, mut neg) = (f64::INFINITY, f64::INFINITY);
    for x in 0..f.len() {
        for y in 0..f.len() {
            if x == y || f.is_root(x) || f.is_root(y) {
                continue;
            }
            let m = (caps[y].theta - caps[x].theta) - angle_between(&caps[x].u, &caps[y].u);
            if f.is_ancestor(x, y) {
                pos = pos.min(m);
            } else {
                neg = neg.min(-m);
            }
        }
    }
    (pos, neg)
}

fn arm_p3(f: &Forest, k: K, lo: f64, hi: f64, sectors: bool, exact: bool) -> Value {
    let (caps, build) = timed(|| cone_arc(f, k, lo, hi, sectors));
    let pts = cap_points(f, &caps, k);
    let oc: Vec<Option<Cap>> = (0..f.len()).map(|v| if f.is_root(v) { None } else { Some(caps[v].clone()) }).collect();
    let (order, t) = timed(|| evaluate(f, |x, y| cap_obs(&oc, x, y)));
    let dist = geo_dist(f, &pts);
    // The same coordinates read by observers that do not see the construction.
    let o = origin(2);
    let fp = evaluate(f, |x, y| c2_algebraic(&o, &pts[x], &pts[y], k, 0.0));
    let ex = exact.then(|| {
        let q: Vec<_> = pts.iter().map(|p| qpoint(&klein_of(p))).collect();
        evaluate(f, |x, y| klein_exact(&q[x], &q[y], k))
    });
    let (pm, nm) = margins(f, &caps);
    let hmax = (0..f.len()).map(|v| pts[v][0].acosh()).fold(0.0, f64::max);
    let mut e = entry("P3_cone_arc", json!({"k": kf(k), "theta_lo_frac": lo, "theta_hi_frac": hi, "sectors": sectors, "observer": "C3b cap"}), &order, dist, 8 * 3, build * 1e6, t);
    e["same_points_C2_fp64"] = json!({"recall": fp.recall_nonroot, "fp": fp.fp, "tp": fp.tp});
    e["same_points_C6k_exact"] = json!(ex.map(|r| json!({"recall": r.recall_nonroot, "fp": r.fp, "tp": r.tp})));
    e["min_margin_rad"] = json!({"true_pairs": pm, "false_pairs": nm});
    e["max_radius"] = json!(hmax);
    e
}

fn arm_p4(f: &Forest) -> Value {
    let (iv, build) = timed(|| laminar(f, 1));
    let (order, t) = timed(|| evaluate(f, |x, y| if anchor_in(iv[x], iv[y]) { Obs::Inside } else { Obs::Outside }));
    let dist = json!(distortion(f, 0, 0, |a, b| anchor_distance(iv[a], iv[b])));
    entry("P4_laminar", json!({"gap": 1, "arithmetic": "i128 exact"}), &order, dist, 16, build * 1e6, t)
}

fn arm_p5(f: &Forest) -> Value {
    let (l, build) = timed(|| product_labels(f));
    let (order, t) = timed(|| evaluate(f, |x, y| if l[x].0 < l[y].0 && l[x].1 < l[y].1 { Obs::Inside } else { Obs::Outside }));
    let dist = json!(distortion(f, 0, 0, |a, b| ((l[a].0 - l[b].0).powi(2) + (l[a].1 - l[b].1).powi(2)).sqrt()));
    entry("P5_product_order", json!({"labels": "preorder, reverse preorder"}), &order, dist, 8, build * 1e6, t)
}

fn arm_p6(f: &Forest, k: K, dim: usize, start: &str, lambda: f64, moves: usize, seed: u64) -> Value {
    let init: Vec<Cap> = if start == "distance_first" {
        distance_first(f, dim, 2.0).iter().map(|p| Cap::of(p, k).unwrap_or_else(|| {
            let mut u = vec![0.0; dim];
            u[0] = 1.0;
            Cap::from_arc(u, 0.05)
        })).collect()
    } else {
        cone_arc(f, k, 0.05, 0.95, false).into_iter().map(|c| {
            let mut u = c.u.clone();
            u.resize(dim, 0.0);
            Cap::from_arc(u, c.theta)
        }).collect()
    };
    let t = Instant::now();
    let mut j = Joint::new(f, k, lambda, init);
    let accepted = j.climb(moves, seed);
    let build = t.elapsed().as_secs_f64();
    let pts = cap_points(f, &j.caps, k);
    let oc: Vec<Option<Cap>> = (0..f.len()).map(|v| if f.is_root(v) { None } else { Some(j.caps[v].clone()) }).collect();
    let order = evaluate(f, |x, y| cap_obs(&oc, x, y));
    let mut e = entry("P6_joint_hillclimb", json!({"dim": dim, "start": start, "lambda": lambda, "moves": moves, "seed": seed, "k": kf(k)}), &order, geo_dist(f, &pts), 8 * (dim + 1), build * 1e6, 0.0);
    e["accepted_moves"] = json!(accepted);
    let q: Vec<_> = pts.iter().map(|p| qpoint(&klein_of(p))).collect();
    let ex = evaluate(f, |x, y| klein_exact(&q[x], &q[y], k));
    e["same_points_C6k_exact"] = json!({"recall": ex.recall_nonroot, "tp": ex.tp, "fp": ex.fp});
    e
}

/// Why distance-first placement loses nonroot ancestry: the aperture shrinks like 4K·e^(−h).
fn aperture_table(f: &Forest, tau: f64, k: K) -> Value {
    let pts = distance_first(f, 2, tau);
    let o = origin(2);
    let mut rows = Vec::new();
    for d in 1..*f.depth.iter().max().unwrap() {
        let (mut edges, mut inside, mut h, mut xi_sum) = (0u64, 0u64, 0.0, 0.0);
        for y in 0..f.len() {
            if f.depth[y] != d + 1 {
                continue;
            }
            let x = f.parent[y];
            let (a, b, c) = scores(&o, &pts[x], &pts[y]);
            edges += 1;
            inside += c2_algebraic(&o, &pts[x], &pts[y], k, 0.0).accepts() as u64;
            h += a.acosh();
            xi_sum += ((c - a * b) / ((a * a - 1.0) * (b * b - 1.0)).sqrt()).clamp(-1.0, 1.0).acos();
        }
        let h = h / edges as f64;
        rows.push(json!({"parent_depth": d, "edges": edges, "inside": inside, "parent_radius": h,
            "aperture_psi_rad": (2.0 * kf(k) / h.sinh()).min(1.0).asin(), "mean_child_angle_rad": xi_sum / edges as f64}));
    }
    json!({"tau": tau, "k": kf(k), "rows": rows})
}

/// Minimal radius growth if two siblings of equal edge length must both lie in the parent cone and be δ apart.
fn radius_growth(k: K, delta: f64, h1: f64) -> Value {
    let mut h = h1;
    let mut rows = Vec::new();
    for depth in 1..=14 {
        let psi = (2.0 * kf(k) / h.sinh()).min(1.0).asin();
        let s = ((delta / 2.0).sinh() / psi.sin()).asinh();
        let next = (h.cosh() * s.cosh()).acosh();
        rows.push(json!({"depth": depth, "radius": h, "psi": psi, "min_edge": s, "child_radius_lower_bound": next}));
        if !next.is_finite() || next > 709.0 {
            rows.push(json!({"depth": depth + 1, "note": "cosh(radius) is not finite in FP64 beyond about 709.8", "radius": next}));
            break;
        }
        h = next;
    }
    json!({"k": kf(k), "delta": delta, "h1": h1, "rows": rows})
}

/// Exact half-space containment against interval containment, and point membership against both.
fn region_parity(f: &Forest) -> Value {
    let iv = laminar(f, 1);
    let normals: Vec<_> = iv.iter().map(|&(l, r)| region::normal_of_interval(&qr(l, 1), &qr(r, 1))).collect();
    let anchors: Vec<_> = iv.iter().map(|&(l, r)| region::point(&qr(l + r, 2), &qr(r - l, 2))).collect();
    let (mut pairs, mut contain_bad, mut member_bad) = (0u64, 0u64, 0u64);
    for u in 0..f.len() {
        for v in 0..f.len() {
            if u == v {
                continue;
            }
            pairs += 1;
            let nested = iv[u].0 < iv[v].0 && iv[v].1 < iv[u].1;
            contain_bad += (region::contains(&normals[u], &normals[v]) != nested) as u64;
            member_bad += (region::member(&normals[u], &anchors[v]) != nested) as u64;
        }
    }
    // Overlapping (non-laminar) disks: a point can be a member while the region is not contained.
    let outer = region::normal(&qr(0, 1), &qr(2, 1));
    let other = region::normal(&qr(2, 1), &qr(1, 1));
    let inside_point = region::point(&qr(3, 2), &qr(1, 2));
    json!({"pairs": pairs, "containment_disagreements": contain_bad, "anchor_membership_disagreements": member_bad,
           "non_laminar_counterexample": {"point_in_outer": region::member(&outer, &inside_point),
               "point_in_other": region::member(&other, &inside_point), "other_contained_in_outer": region::contains(&outer, &other)}})
}

fn controls(f: &Forest) -> Value {
    let k: K = (2, 5);
    // Identifier permutation: the same structure under new identities gives the same counts.
    let (pp, _) = io::permute(&f.parent, 99);
    let g = io::forest(pp);
    let count = |h: &Forest| {
        let iv = laminar(h, 1);
        let p4 = evaluate(h, |x, y| if anchor_in(iv[x], iv[y]) { Obs::Inside } else { Obs::Outside });
        let pts = distance_first(h, 2, 2.0);
        let o = origin(2);
        let p2 = evaluate(h, |x, y| c2_algebraic(&o, &pts[x], &pts[y], k, 0.0));
        (p4.tp, p4.fp, p2.tp, p2.fp)
    };
    // Topology shuffle: geometry built for the tree, judged against a different tree on the same identities.
    let shuffled = {
        let mut rng = thist_gf04::rng::Rng::new(5);
        let mut ids: Vec<usize> = (1..f.len()).collect();
        rng.shuffle(&mut ids);
        let mut map = vec![0];
        map.extend(ids);
        let mut p = vec![thist_gf04::oracle::NONE; f.len()];
        for old in 1..f.len() {
            p[map[old]] = map[f.parent[old]];
        }
        io::forest(p)
    };
    let iv = laminar(f, 1);
    let wrong = evaluate(&shuffled, |x, y| if anchor_in(iv[x], iv[y]) { Obs::Inside } else { Obs::Outside });
    // Semantic-anchor permutation and byte conservation for the historical arm.
    let pl = semantic_radial(f, 8, 0.35, 0.35, 17);
    let hash = |p: &[(Vec<f32>, f32)]| p.iter().flat_map(|(d, r)| d.iter().chain(std::iter::once(r)).flat_map(|v| v.to_le_bytes())).fold(0xcbf29ce484222325u64, |h, b| (h ^ b as u64).wrapping_mul(0x100000001b3));
    let before = hash(&pl);
    let c0 = |a: &[(Vec<f32>, f32)]| evaluate(f, |x, y| if legacy::evaluate(&legacy::DOCUMENT_CONTAINMENT, &a[x], &a[y]).placement { Obs::Inside } else { Obs::Outside });
    let base = c0(&pl);
    let mut perm: Vec<usize> = (0..f.len()).collect();
    thist_gf04::rng::Rng::new(23).shuffle(&mut perm);
    let permuted: Vec<_> = (0..f.len()).map(|v| (pl[perm[v]].0.clone(), pl[v].1)).collect();
    let after = c0(&permuted);
    json!({"identifier_permutation": {"original_tp_fp_p4_p2": count(f), "permuted": count(&g)},
           "topology_shuffle_p4": {"tp": wrong.tp, "fp": wrong.fp, "true_ancestor": wrong.true_ancestor},
           "semantic_anchor_permutation_c0": {"tp_before": base.tp, "fp_before": base.fp, "tp_after": after.tp, "fp_after": after.fp},
           "semantic_anchor_bytes_unchanged": before == hash(&pl)})
}

fn main() {
    let out = std::env::args().nth(1).expect("out dir");
    let k04: K = (2, 5);
    let t121 = io::forest(io::kary(3, 4));
    let mut results = serde_json::Map::new();

    // The 20-cell edge-scale × aperture sweep on the ternary tree (reconstruction).
    let mut sweep = Vec::new();
    for tau in [0.5, 1.0, 2.0, 3.0] {
        for k in [(1u64, 40u64), (1, 20), (1, 10), (1, 5), (2, 5)] {
            sweep.push(arm_p2(&t121, 2, tau, k));
        }
    }
    // The same cell judged exactly on the rounded coordinates.
    let pts = distance_first(&t121, 2, 2.0);
    let q: Vec<_> = pts.iter().map(|p| qpoint(&poincare_of(p))).collect();
    let qo = qpoint(&[0.0, 0.0]);
    let exact_cell = evaluate(&t121, |x, y| c6_exact(&qo, &q[x], &q[y], k04));
    results.insert("ternary121_sweep".into(), json!({"cells": sweep, "tau2_k0.4_exact_on_rounded_poincare": exact_cell}));

    let populations: Vec<(&str, Vec<usize>)> = vec![
        ("ternary121", io::kary(3, 4)),
        ("binary255", io::kary(2, 7)),
        ("chain64", io::chain(64)),
        ("star128", io::star(128)),
        ("caterpillar121", io::caterpillar(60)),
        ("random200", io::random_tree(200, 0, 11)),
        ("random_deep200", io::random_tree(200, 3, 12)),
        ("broad273", io::kary(16, 2)),
    ];
    let mut pops = serde_json::Map::new();
    let mut edges = serde_json::Map::new();
    for (name, parent) in populations {
        let f = io::forest(parent);
        // The exact P2 edge inputs, for the high-precision reference (scripts/ref_distance_first.py).
        let parents: Vec<i64> = f.parent.iter().map(|&p| if p == thist_gf04::oracle::NONE { -1 } else { p as i64 }).collect();
        for dim in [2usize, 8] {
            let dirs = thist_gf03::gf02::spherical_directions(&gf03_tree(&f), dim);
            edges.insert(format!("{name}/dim{dim}"), json!({"parent": parents, "dir": dirs, "tau": 2.0, "k": [2, 5]}));
        }
        let mut arms = Vec::new();
        arms.extend(arm_p1(&f, &legacy::TYPE_HIERARCHY));
        arms.extend(arm_p1(&f, &legacy::DOCUMENT_CONTAINMENT));
        arms.push(arm_p2(&f, 2, 2.0, k04));
        arms.push(arm_p2(&f, 8, 2.0, k04));
        arms.push(arm_p2(&f, 8, 2.0, (1, 10)));
        arms.push(arm_p2(&f, 16, 2.0, k04));
        arms.push(arm_p2(&f, 4, 2.0, k04));
        for (lo, hi) in [(0.05, 0.95), (0.3, 0.7), (0.45, 0.55), (0.05, 0.999)] {
            arms.push(arm_p3(&f, k04, lo, hi, false, lo == 0.05 && hi == 0.95));
        }
        arms.push(arm_p3(&f, k04, 0.05, 0.95, true, true));
        arms.push(arm_p4(&f));
        arms.push(arm_p5(&f));
        let depth = f.depth.iter().max().unwrap();
        pops.insert(name.into(), json!({"nodes": f.len(), "max_depth": depth, "arms": arms}));
        eprintln!("population {name} done");
    }
    results.insert("populations".into(), Value::Object(pops));
    std::fs::write(format!("{out}/distance-first-edges.json"), serde_json::to_string(&Value::Object(edges)).unwrap()).unwrap();

    // Joint objective: hill climbing with a sweep of the distance weight.
    let mut joint = Vec::new();
    for dim in [2usize, 4] {
        for start in ["cone_arc", "distance_first"] {
            for lambda in [0.0, 0.1, 1.0, 10.0, 100.0] {
                joint.push(arm_p6(&t121, k04, dim, start, lambda, 60_000, 3));
            }
        }
        eprintln!("joint dim {dim} done");
    }
    results.insert("joint_ternary121".into(), Value::Array(joint));
    results.insert("aperture_decay".into(), json!([aperture_table(&t121, 2.0, k04), aperture_table(&t121, 0.5, k04), aperture_table(&t121, 2.0, (1, 40))]));
    results.insert("radius_growth".into(), json!([radius_growth(k04, 1.0, 2.0), radius_growth(k04, 0.1, 2.0), radius_growth((1, 10), 1.0, 2.0)]));
    results.insert("region_parity_ternary121".into(), region_parity(&t121));
    results.insert("controls_ternary121".into(), controls(&t121));
    std::fs::write(format!("{out}/construction-atlas.json"), serde_json::to_string_pretty(&Value::Object(results)).unwrap()).unwrap();
    println!("ok");
}

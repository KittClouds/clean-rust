//! R05-B, the warped forest. usage: e_forest <out.json> <reference-cases.json> [seed]

use serde_json::{json, Value};
use std::fs;
use std::hint::black_box;
use thist_gf06::dominance;
use thist_gf06::forest::{direct, distance, eval_front, fronts_from, random_tree, Field};
use thist_gf06::route::{homogeneous_cost, Route};
use thist_gf06::util::{timed, Rng};

fn dwell_filter(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let (mut cand, mut retained, mut improving, mut false_reject, mut reach_disagree) = (0u64, 0u64, 0u64, 0u64, 0u64);
    for _ in 0..20000 {
        let w = (1 + rng.below(8)) as f64 * 0.5;
        let l0 = (1 + rng.below(40)) as f64 * 0.25;
        let th = (1 + rng.below(128)) as f64 / 16.0;
        let f0 = l0.hypot(w * th);
        for _ in 0..10 {
            let m = (1 + rng.below(63)) as f64 / 64.0 * w;
            let lv = l0 + 2.0 * (1 + rng.below(40)) as f64 * 0.25;
            cand += 1;
            let cost = homogeneous_cost(lv, w, m, th);
            let better = cost < f0;
            // necessary condition: the excursion itself must reach its dwell regime
            let keep = m * m * (lv * lv + w * w * th * th) < w * w * w * w * th * th;
            if keep {
                retained += 1;
            }
            if better {
                improving += 1;
                if !keep {
                    false_reject += 1;
                }
            }
            // exact test: in the dwell regime the excursion wins iff lv < reach
            let reach = (f0 - m * th) / ((1.0 - m / w) * (1.0 + m / w)).sqrt();
            let exact = keep && lv < reach;
            if exact != better && (cost - f0).abs() > 1e-12 * f0 {
                reach_disagree += 1;
            }
        }
    }
    // a retained candidate that does not improve
    let (w, l0, lv, th, m) = (1.0f64, 1.0f64, 10.0f64, 10.0f64, 0.7f64);
    let example = json!({"W": w, "direct_length": l0, "excursion_length": lv, "theta": th, "m": m,
        "retained_by_necessary_condition": m*m*(lv*lv + w*w*th*th) < w*w*w*w*th*th,
        "direct_cost": l0.hypot(w*th), "excursion_cost": homogeneous_cost(lv, w, m, th)});
    json!({"candidates": cand, "retained_necessary": retained, "strictly_improving": improving,
        "improving_but_rejected": false_reject, "retained_but_not_improving": retained - improving,
        "reach_test_disagreements": reach_disagree, "counterexample_retained_not_improving": example})
}

fn heterogeneous_counterexample() -> Value {
    // p = q, so every itinerary is out and back: segment lengths are doubled
    let short = Route { segs: vec![(2.0, 100.0)], vertex_dwell: 1.0 };
    let long = Route { segs: vec![(0.4, 100.0), (2.0, 1.1)], vertex_dwell: 1.0 };
    let theta = 10.0;
    let a = short.certify(theta).unwrap();
    let b = long.certify(theta).unwrap();
    json!({"shorter_portal": [a.lo, a.hi], "longer_portal": [b.lo, b.hi], "longer_wins": b.hi < a.lo,
        "two_scalar_rule_would_drop_longer": long.length() >= short.length() && long.vertex_dwell >= short.vertex_dwell,
        "grid_certifies_short_dominates": dominance::grid(&short, &long, 64),
        "concave_order_certifies": dominance::concave_order(&short, &long)})
}

fn profile(rng: &mut Rng) -> Route {
    let k = 1 + rng.below(4);
    Route {
        segs: (0..k).map(|_| ((1 + rng.below(32)) as f64 / 8.0, (8 + rng.below(48)) as f64 / 8.0)).collect(),
        vertex_dwell: if rng.below(3) == 0 { f64::INFINITY } else { (1 + rng.below(24)) as f64 / 8.0 },
    }
}

fn dominance_study(seed: u64) -> Value {
    let mut rng = Rng::new(seed);
    let mut pairs = vec![];
    for i in 0..600 {
        let a = profile(&mut rng);
        // a third dominated by construction, a third near misses, a third independent
        let b = match i % 3 {
            0 => Route {
                segs: a.segs.iter().map(|&(l, w)| (l * (1.0 + rng.unit()), w * (1.0 + rng.unit()))).collect(),
                vertex_dwell: a.vertex_dwell * 1.25,
            },
            1 => Route {
                segs: a.segs.iter().map(|&(l, w)| (l * (0.8 + 0.5 * rng.unit()), w * (0.8 + 0.5 * rng.unit()))).collect(),
                vertex_dwell: a.vertex_dwell * (1.0 + 0.2 * rng.unit()),
            },
            _ => profile(&mut rng),
        };
        pairs.push((a, b));
    }
    // diagnostic: certified evaluation at many theta
    let thetas: Vec<f64> = (0..48).map(|k| 2f64.powi(k - 12) ).collect();
    let apparent: Vec<bool> = pairs
        .iter()
        .map(|(a, b)| thetas.iter().all(|&t| a.certify(t).unwrap().lo <= b.certify(t).unwrap().hi))
        .collect();
    let mut methods = vec![];
    type Cert = Box<dyn Fn(&Route, &Route) -> bool>;
    let list: Vec<(&str, Cert)> = vec![
        ("grid4", Box::new(|a, b| dominance::grid(a, b, 4))),
        ("grid8", Box::new(|a, b| dominance::grid(a, b, 8))),
        ("grid32", Box::new(|a, b| dominance::grid(a, b, 32))),
        ("warp_tail", Box::new(dominance::warp_tail)),
        ("concave_order", Box::new(dominance::concave_order)),
        ("warp_tail_f64", Box::new(dominance::warp_tail_f64)),
        ("concave_order_f64", Box::new(dominance::concave_order_f64)),
    ];
    let mut flags = vec![];
    for (name, f) in &list {
        let (res, secs) = timed(|| pairs.iter().map(|(a, b)| f(a, b)).collect::<Vec<bool>>());
        let certified = res.iter().filter(|x| **x).count();
        let unsound = res.iter().zip(&apparent).filter(|(c, a)| **c && !**a).count();
        methods.push(json!({"method": name, "certified": certified, "contradicted_by_diagnostic": unsound, "us_per_pair": 1e6 * secs / pairs.len() as f64}));
        flags.push(res);
    }
    let tail_not_concave = flags[3].iter().zip(&flags[4]).filter(|(t, c)| **t && !**c).count();
    let concave_not_grid = flags[4].iter().zip(&flags[2]).filter(|(c, g)| **c && !**g).count();
    let grid_not_concave = flags[2].iter().zip(&flags[4]).filter(|(g, c)| **g && !**c).count();
    let (_, t_eval) = timed(|| pairs.iter().map(|(a, b)| a.certify(1.0).unwrap().lo + b.certify(1.0).unwrap().lo).sum::<f64>());
    json!({"pairs": pairs.len(), "apparently_dominated": apparent.iter().filter(|x| **x).count(), "methods": methods,
        "warp_tail_without_concave_order": tail_not_concave, "concave_order_without_grid32": concave_not_grid,
        "grid32_without_concave_order": grid_not_concave,
        "us_to_evaluate_both_routes_at_one_theta": 1e6 * t_eval / pairs.len() as f64})
}

fn front_study(seed: u64, reference: &mut Vec<Value>) -> Value {
    let mut rows = vec![];
    for (n, shape, wells) in [(127usize, 0u32, 12usize), (1000, 0, 32), (1000, 1, 256), (1000, 2, 1000), (8000, 0, 32), (8000, 3, 512), (8000, 1, 8000)] {
        let mut rng = Rng::new(seed ^ (n as u64) << 3 ^ shape as u64 ^ wells as u64);
        let t = random_tree(n, shape, &mut rng);
        let mut f = Field::new(n, 3.0);
        for _ in 0..wells {
            f.set(rng.below(n) as u32, (1 + rng.below(47)) as f64 / 16.0);
        }
        let p = rng.below(n) as u32;
        let cands: Vec<(u32, f64)> = (0..n).map(|v| (v as u32, (1 + rng.below(200)) as f64 / 64.0)).collect();
        let (fronts, t_build) = timed(|| fronts_from(&t, &f, p));
        let (a, t_eval) = timed(|| {
            cands.iter().map(|&(v, th)| eval_front(&fronts[v as usize], direct(&t, &f, p, v, th), 0.0, f.w, th)).collect::<Vec<_>>()
        });
        let (b, t_enum) = timed(|| cands.iter().map(|&(v, th)| distance(&t, &f, p, v, th).0).collect::<Vec<_>>());
        let mismatch = a.iter().zip(&b).filter(|(x, y)| x != y).count();
        let sizes: Vec<usize> = fronts.iter().map(Vec::len).collect();
        rows.push(json!({"n": n, "shape": shape, "wells": f.hubs().len(), "mismatches": mismatch,
            "mean_front": sizes.iter().sum::<usize>() as f64 / n as f64, "max_front": sizes.iter().max(),
            "seconds_front_build": t_build, "seconds_front_eval": t_eval, "seconds_enumeration": t_enum}));
        if n == 127 {
            reference.push(json!({"kind": "forest", "parent": t.parent, "len": t.len, "W": f.w,
                "wells": f.hubs().iter().map(|&z| (z, f.well[z as usize])).collect::<Vec<_>>(), "p": p,
                "cands": cands, "values": b}));
        }
        black_box(&a);
    }
    json!(rows)
}

/// integral over [-1,1] of J ds / (w sqrt(w^2 - J^2)) with w = 1 + |s|^alpha: the displacement a flow at
/// multiplier J spreads across a smooth minimum.
fn capacity(alpha: f64, j: f64) -> f64 {
    let n = 1usize << 21;
    let q = 6.0;
    let mut s = 0.0;
    for i in 0..n {
        let t = (i as f64 + 0.5) / n as f64;
        let x = t.powf(q);
        let dx = q * t.powf(q - 1.0) / n as f64;
        let bump = x.powf(alpha);
        let gap = (1.0 - j) + bump; // w - J without cancellation
        let w = 1.0 + bump;
        s += j / (w * (gap * (w + j)).sqrt()) * dx;
    }
    2.0 * s
}

fn continuous() -> Value {
    let cap: Vec<Value> = [1.0, 1.5, 2.0, 4.0]
        .iter()
        .map(|&a| json!({"alpha": a, "theta_at_J": (2..=12).step_by(2).map(|k| json!([k, capacity(a, 1.0 - 10f64.powi(-k))])).collect::<Vec<_>>()}))
        .collect();
    // step enclosures of w(s) = 1 + 2 tanh^2(s) on [-2, 2]; w is monotone on each side of 0
    let w = |s: f64| 1.0 + 2.0 * s.tanh() * s.tanh();
    let steps: Vec<Value> = [4usize, 16, 64, 256, 1024, 4096]
        .iter()
        .map(|&n| {
            let h = 4.0 / n as f64;
            let build = |upper: bool| Route {
                segs: (0..n)
                    .map(|i| {
                        let (a, b) = (-2.0 + i as f64 * h, -2.0 + (i + 1) as f64 * h);
                        let (near, far) = if a.abs() < b.abs() { (a, b) } else { (b, a) };
                        (h, if upper { w(far) } else { w(near) })
                    })
                    .collect(),
                vertex_dwell: f64::INFINITY,
            };
            let lo = build(false).certify(5.0).unwrap().lo;
            let hi = build(true).certify(5.0).unwrap().hi;
            json!({"cells": n, "lower": lo, "upper": hi, "width": hi - lo})
        })
        .collect();
    json!({"flow_capacity_at_a_minimum": cap, "step_enclosure_theta5": steps})
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let seed: u64 = args.get(3).map_or(61, |s| s.parse().unwrap());
    let mut reference = vec![];
    let fr = front_study(seed + 2, &mut reference);
    let out = json!({"seed": seed, "dwell_filter": dwell_filter(seed), "heterogeneous": heterogeneous_counterexample(),
        "dominance": dominance_study(seed + 1), "fronts": fr, "continuous": continuous()});
    fs::write(&args[1], serde_json::to_string_pretty(&out).unwrap()).unwrap();
    fs::write(&args[2], serde_json::to_string(&Value::Array(reference)).unwrap()).unwrap();
    println!("ok");
}

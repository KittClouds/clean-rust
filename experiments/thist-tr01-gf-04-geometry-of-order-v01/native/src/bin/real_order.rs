//! Real heading trees (GF02 exports). Graph authority comes from the recorded parent relations only.
//! usage: real_order <tree.json> <label> <distortion sample, 0 = all pairs> <out_dir>

use std::time::Instant;

use serde_json::{json, Value};
use thist_gf03::frame::stable_distance;
use thist_gf04::cone::*;
use thist_gf04::io;
use thist_gf04::legacy;
use thist_gf04::metrics::{distortion, evaluate, OrderReport};
use thist_gf04::oracle::NONE;
use thist_gf04::place::*;
use thist_gf04::repair::{LaminarBody, RepairError};
use thist_gf04::rng::Rng;

fn timed<T>(f: impl FnOnce() -> T) -> (T, f64) {
    let t = Instant::now();
    let v = f();
    (v, t.elapsed().as_secs_f64())
}

fn arm(name: &str, order: (OrderReport, f64), dist: Value, bytes: usize, build_s: f64) -> Value {
    json!({"arm": name, "order": order.0, "evaluate_s": order.1, "distortion": dist, "bytes_per_node": bytes, "build_s": build_s})
}

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let (path, label, sample, out) = (&a[1], &a[2], a[3].parse::<usize>().unwrap(), &a[4]);
    let (names, parent) = io::load_gf02_tree(path);
    let (f, oracle_build) = timed(|| io::forest(parent.clone()));
    let n = f.len();
    let k: K = (2, 5);
    let mut arms = Vec::new();

    // P0 exact reference and its cost.
    let p0 = timed(|| evaluate(&f, |x, y| if f.is_ancestor(x, y) { Obs::Inside } else { Obs::Outside }));
    arms.push(arm("P0_dfs_intervals", p0, Value::Null, 16, oracle_build));

    let (pl, b1) = timed(|| semantic_radial(&f, 8, 0.35, 0.35, 17));
    for p in [legacy::TYPE_HIERARCHY, legacy::DOCUMENT_CONTAINMENT] {
        let e = timed(|| evaluate(&f, |x, y| if legacy::evaluate(&p, &pl[x], &pl[y]).placement { Obs::Inside } else { Obs::Outside }));
        arms.push(arm(&format!("P1_historical_C0_{}", p.name), e, Value::Null, 36, b1));
    }

    // P2 distance-first (GF02 construction).
    let mut p2 = Vec::new();
    let mut p2_pts = Vec::new();
    for dim in [2usize, 8] {
        let (pts, build) = timed(|| distance_first(&f, dim, 2.0));
        let o = origin(dim);
        let e = timed(|| evaluate(&f, |x, y| c2_algebraic(&o, &pts[x], &pts[y], k, 0.0)));
        let d = json!(distortion(&f, sample, 5, |a, b| stable_distance(&pts[a], &pts[b])));
        p2.push(arm(&format!("P2_distance_first_dim{dim}"), e, d, 8 * (dim + 1), build));
        p2_pts.push((dim, pts));
    }
    arms.extend(p2);

    let mut p3_caps = None;
    for sectors in [false, true] {
        let (caps, build) = timed(|| cone_arc(&f, k, 0.05, 0.95, sectors));
        let oc: Vec<Option<Cap>> = (0..n).map(|v| if f.is_root(v) { None } else { Some(caps[v].clone()) }).collect();
        let e = timed(|| evaluate(&f, |x, y| cap_obs(&oc, x, y)));
        let pts = cap_points(&f, &caps, k);
        let d = json!(distortion(&f, sample, 5, |a, b| stable_distance(&pts[a], &pts[b])));
        let o = origin(2);
        let fp = evaluate(&f, |x, y| c2_algebraic(&o, &pts[x], &pts[y], k, 0.0));
        let mut v = arm(if sectors { "P3_cone_arc_sectors" } else { "P3_cone_arc" }, e, d, 24, build);
        v["same_points_C2_fp64"] = json!({"recall": fp.recall_nonroot, "tp": fp.tp, "fp": fp.fp});
        arms.push(v);
        if !sectors {
            p3_caps = Some(pts);
        }
    }

    let (iv, b4) = timed(|| laminar(&f, 1));
    let e = timed(|| evaluate(&f, |x, y| if anchor_in(iv[x], iv[y]) { Obs::Inside } else { Obs::Outside }));
    let d = json!(distortion(&f, sample, 5, |a, b| anchor_distance(iv[a], iv[b])));
    arms.push(arm("P4_laminar", e, d, 16, b4));
    let (lab, b5) = timed(|| product_labels(&f));
    let e = timed(|| evaluate(&f, |x, y| if lab[x].0 < lab[y].0 && lab[x].1 < lab[y].1 { Obs::Inside } else { Obs::Outside }));
    arms.push(arm("P5_product_order", e, Value::Null, 8, b5));

    // Observation cost on a fixed pair stream.
    let mut rng = Rng::new(3);
    let stream: Vec<(usize, usize)> = (0..1 << 16).map(|_| (1 + rng.below(n - 1), 1 + rng.below(n - 1))).collect();
    let time_q = |f_: &dyn Fn(usize, usize) -> bool| {
        let t = Instant::now();
        let mut c = 0u64;
        for _ in 0..64 {
            for &(x, y) in &stream {
                c += std::hint::black_box(f_(x, y)) as u64;
            }
        }
        std::hint::black_box(c);
        t.elapsed().as_nanos() as f64 / (64.0 * stream.len() as f64)
    };
    let p3pts = p3_caps.unwrap();
    let p3caps: Vec<Option<Cap>> = p3pts.iter().map(|p| Cap::of(p, k)).collect();
    let pk: Vec<Vec<f64>> = p3pts.iter().map(|p| klein_of(p)).collect();
    let o2 = origin(2);
    let lookup = json!({"unit": "ns per query over 65,536 random non-root pairs x 64",
        "dfs_intervals": time_q(&|x, y| f.is_ancestor(x, y)),
        "parent_walk": time_q(&|x, y| f.is_ancestor_walk(x, y)),
        "laminar_i128": time_q(&|x, y| anchor_in(iv[x], iv[y])),
        "cap_dot": time_q(&|x, y| cap_obs(&p3caps, x, y).accepts()),
        "cone_C2": time_q(&|x, y| c2_algebraic(&o2, &p3pts[x], &p3pts[y], k, 0.0).accepts()),
        "klein_interval": time_q(&|x, y| klein_interval(&pk[x], &pk[y], k).accepts())});

    // Fallback rate of the interval certificate on the order-first coordinates.
    let (mut unresolved, mut wrong) = (0u64, 0u64);
    for &(x, y) in &stream {
        let r = klein_interval(&pk[x], &pk[y], k);
        if r == Obs::Unresolved {
            unresolved += 1;
        } else if x != y && r.accepts() != f.is_ancestor(x, y) {
            wrong += 1;
        }
    }

    // Repeated relocation with validated local repair; each step re-checked against the graph oracle.
    let mut body = LaminarBody::new(&f, &laminar(&f, 4));
    let mut rng = Rng::new(77);
    let moves = 60;
    let (mut done, mut refused_cycle, mut no_gap, mut rolled, mut moved_total, mut checks, mut violations) = (0u64, 0u64, 0u64, 0u64, 0u64, 0u64, 0u64);
    let mut repair_s = 0.0;
    let mut bits = Vec::new();
    let mut pending_refusals = 0u64;
    while done < moves {
        let s = 1 + rng.below(n - 1);
        // Prefer subtrees with children so that repair moves more than a leaf.
        let s = if rng.f() < 0.5 { body.parent[s].max(0) } else { s };
        let s = if s == 0 || body.parent[s] == NONE { 1 + rng.below(n - 1) } else { s };
        let p = 1 + rng.below(n - 1);
        match body.reparent(s, p) {
            Ok(()) => {}
            Err(RepairError::CycleRefused) => {
                refused_cycle += 1;
                continue;
            }
            Err(_) => continue,
        }
        pending_refusals += matches!(body.observe(s, p), Err(RepairError::PendingRepair)) as u64;
        let inject = done % 10 == 9 && rolled < 5;
        let t = Instant::now();
        let res = body.repair(if inject { Some(0) } else { None });
        repair_s += t.elapsed().as_secs_f64();
        match res {
            Ok(m) => moved_total += m as u64,
            Err(RepairError::InjectedFailure) => rolled += 1,
            Err(RepairError::NoFreeGap) => no_gap += 1,
            Err(e) => panic!("repair validation failed: {e:?}"),
        }
        done += 1;
        if done % 10 == 0 {
            let g = io::forest(body.parent.clone());
            for _ in 0..4000 {
                let x = 1 + rng.below(n - 1);
                // Half the checks are true ancestor pairs so the positive class is exercised.
                let y = if rng.f() < 0.5 { let sub = g.subtree(x); sub[rng.below(sub.len())] } else { 1 + rng.below(n - 1) };
                checks += 1;
                violations += (body.observe(x, y).unwrap() != g.is_ancestor(x, y)) as u64;
            }
            bits.push(body.max_bits());
        }
    }
    let (_, full_rebuild_s) = timed(|| {
        let g = io::forest(body.parent.clone());
        std::hint::black_box(laminar(&g, 4));
    });
    let repair = json!({"moves": done, "cycle_refusals": refused_cycle, "no_free_gap": no_gap, "injected_rollbacks": rolled,
        "observations_refused_while_pending": pending_refusals, "nodes_retransported_total": moved_total,
        "mean_nodes_per_move": moved_total as f64 / (done - rolled - no_gap).max(1) as f64,
        "mean_repair_ms": repair_s * 1e3 / done as f64, "full_rebuild_ms": full_rebuild_s * 1e3, "full_rebuild_nodes": n,
        "oracle_checks": checks, "violations": violations, "max_endpoint_bits_every_10_moves": bits});

    // Sample for the high-precision reference of the distance-first arms: every true non-root ancestor pair
    // and 100,000 random non-ancestor pairs, with this binary's FP64 verdicts.
    let mut pairs: Vec<(usize, usize)> = Vec::new();
    for y in 0..n {
        let mut x = f.parent[y];
        while x != NONE && f.parent[x] != NONE {
            pairs.push((x, y));
            x = f.parent[x];
        }
    }
    let positives = pairs.len();
    let mut rng = Rng::new(123);
    while pairs.len() < positives + 100_000 {
        let (x, y) = (1 + rng.below(n - 1), 1 + rng.below(n - 1));
        if x != y && !f.is_ancestor(x, y) {
            pairs.push((x, y));
        }
    }
    let tree = gf03_tree(&f);
    let mut sample_out = serde_json::Map::new();
    for (dim, pts) in &p2_pts {
        let o = origin(*dim);
        let verdicts: Vec<u8> = pairs.iter().map(|&(x, y)| c2_algebraic(&o, &pts[x], &pts[y], k, 0.0).accepts() as u8).collect();
        sample_out.insert(format!("dim{dim}"), json!({"parent": parent.iter().map(|&p| if p == NONE { -1i64 } else { p as i64 }).collect::<Vec<_>>(),
            "dir": thist_gf03::gf02::spherical_directions(&tree, *dim), "tau": 2.0, "k": [2, 5], "pairs": pairs, "fp64": verdicts}));
    }
    std::fs::write(format!("{out}/real-{label}-p2-sample.json"), serde_json::to_string(&Value::Object(sample_out)).unwrap()).unwrap();

    let depth = *f.depth.iter().max().unwrap();
    let max_branch = f.children.iter().map(Vec::len).max().unwrap();
    let report = json!({"tree": label, "source_path": path, "nodes": n, "distinct_identities": names.len(), "max_depth": depth,
        "max_branching": max_branch, "unordered_pairs": n * (n - 1) / 2, "directed_pairs": n * (n - 1),
        "distortion_sample": sample, "arms": arms, "lookup_cost": lookup,
        "interval_on_order_first": {"pairs": stream.len(), "unresolved": unresolved, "resolved_wrong": wrong},
        "laminar_repair": repair});
    std::fs::write(format!("{out}/real-{label}.json"), serde_json::to_string_pretty(&report).unwrap()).unwrap();
    println!("ok {label}");
}

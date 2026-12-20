//! Post-lock evaluation on freshly generated fixtures, plus remaining cost measurements. Seeds here are not used
//! by any development binary. usage: fresh_lock <out_dir>

use std::time::Instant;

use serde_json::{json, Value};
use thist_gf04::cone::*;
use thist_gf04::invalidate::{check, Dependency, Stamp};
use thist_gf04::io;
use thist_gf04::metrics::evaluate;
use thist_gf04::oracle::{Forest, NONE};
use thist_gf04::place::*;
use thist_gf04::region;
use thist_gf04::rng::Rng;

const SEED: u64 = 0x7E57_F00D_2026_1213;

fn forest_of_forests(trees: usize, size: usize, seed: u64) -> Vec<usize> {
    let mut p = Vec::new();
    for t in 0..trees {
        let base = p.len();
        p.extend(io::random_tree(size, t % 3, seed + t as u64).into_iter().map(|v| if v == NONE { NONE } else { v + base }));
    }
    p
}

fn order_arms(name: &str, f: &Forest, k: K) -> Value {
    let mut out = Vec::new();
    for sectors in [false, true] {
        let caps = cone_arc(f, k, 0.05, 0.95, sectors);
        let pts = cap_points(f, &caps, k);
        let oc: Vec<Option<Cap>> = (0..f.len()).map(|v| if f.is_root(v) { None } else { Some(caps[v].clone()) }).collect();
        let cap = evaluate(f, |x, y| cap_obs(&oc, x, y));
        let o = origin(2);
        let c2 = evaluate(f, |x, y| c2_algebraic(&o, &pts[x], &pts[y], k, 0.0));
        let kp: Vec<Vec<f64>> = pts.iter().map(|p| klein_of(p)).collect();
        let iv = evaluate(f, |x, y| klein_interval(&kp[x], &kp[y], k));
        out.push(json!({"arm": if sectors { "P3_sectors" } else { "P3" },
            "cap": {"true": cap.true_ancestor, "tp": cap.tp, "fp": cap.fp, "violations": cap.transitivity_violations},
            "C2_fp64": {"tp": c2.tp, "fp": c2.fp}, "C4k_interval": {"tp": iv.tp, "fp": iv.fp, "unresolved": iv.unresolved}}));
    }
    let iv = laminar(f, 1);
    let p4 = evaluate(f, |x, y| if anchor_in(iv[x], iv[y]) { Obs::Inside } else { Obs::Outside });
    out.push(json!({"arm": "P4", "cap": {"true": p4.true_ancestor, "tp": p4.tp, "fp": p4.fp, "violations": p4.transitivity_violations}}));
    json!({"population": name, "nodes": f.len(), "k": [k.0, k.1], "max_depth": f.depth.iter().max(), "arms": out})
}

/// Fresh random rational pairs concentrated near the cone boundary, at parameters not used in development.
fn observer_fuzz() -> Value {
    let mut rng = Rng::new(SEED ^ 0xABCD);
    let mut rows = Vec::new();
    for k in [(1u64, 100u64), (3, 10), (1, 1), (3, 1)] {
        let t = t0(k);
        let (mut n, mut inside, mut c5_wrong, mut fallbacks, mut cap_wrong, mut c2_wrong, mut klein_iv_wrong, mut klein_iv_unres) = (0u64, 0u64, 0u64, 0u64, 0u64, 0u64, 0u64, 0u64);
        while n < 4000 {
            let a = rng.f() * std::f64::consts::TAU;
            let rx = t + (1.0 - t) * rng.f() * 0.9;
            let ry = rx + (1.0 - rx) * rng.f() * 0.99;
            // Klein points; the angular offset is drawn around the cap half-width difference.
            let width = (t / ry).clamp(-1.0, 1.0).acos() - (t / rx).clamp(-1.0, 1.0).acos();
            let off = width * (1.0 + (rng.f() - 0.5) * [2.0, 1e-3, 1e-9][rng.below(3)]) * if rng.below(2) == 0 { 1.0 } else { -1.0 };
            let x = vec![rx * a.cos(), rx * a.sin()];
            let y = vec![ry * (a + off).cos(), ry * (a + off).sin()];
            if x == y {
                continue;
            }
            n += 1;
            let truth = klein_exact(&qpoint(&x), &qpoint(&y), k);
            inside += truth.accepts() as u64;
            let ki = klein_interval(&x, &y, k);
            klein_iv_unres += (ki == Obs::Unresolved) as u64;
            klein_iv_wrong += (ki != Obs::Unresolved && ki.accepts() != truth.accepts()) as u64;
            let c5 = if ki == Obs::Unresolved { fallbacks += 1; truth } else { ki };
            c5_wrong += (c5.accepts() != truth.accepts()) as u64;
            let lift = |p: &[f64]| {
                let g = 1.0 / (1.0 - p[0] * p[0] - p[1] * p[1]).sqrt();
                vec![g, g * p[0], g * p[1]]
            };
            let (hx, hy) = (lift(&x), lift(&y));
            c2_wrong += (c2_algebraic(&origin(2), &hx, &hy, k, 0.0).accepts() != truth.accepts()) as u64;
            let cap = match (Cap::of(&hx, k), Cap::of(&hy, k)) {
                (Some(p), Some(q)) => cap_contains(&p, &q),
                _ => false,
            };
            cap_wrong += (cap != truth.accepts()) as u64;
        }
        rows.push(json!({"k": format!("{}/{}", k.0, k.1), "pairs": n, "exact_inside": inside, "C2_fp64_wrong": c2_wrong,
            "cap_fp64_wrong": cap_wrong, "klein_interval_unresolved": klein_iv_unres, "klein_interval_wrong": klein_iv_wrong,
            "refined_fallbacks": fallbacks, "refined_wrong": c5_wrong}));
    }
    Value::Array(rows)
}

fn economics() -> Value {
    let f = io::forest(io::kary(3, 4));
    let iv = laminar(&f, 1);
    let normals: Vec<_> = iv.iter().map(|&(l, r)| region::normal_of_interval(&qr(l, 1), &qr(r, 1))).collect();
    let mut rng = Rng::new(9);
    let reps = 20_000;
    let t = Instant::now();
    let mut acc = 0u64;
    for _ in 0..reps {
        acc += region::contains(&normals[rng.below(121)], &normals[rng.below(121)]) as u64;
    }
    let contains_ns = t.elapsed().as_nanos() as f64 / reps as f64;
    let t = Instant::now();
    for _ in 0..reps {
        let (u, v) = (rng.below(121), rng.below(121));
        acc += (iv[u].0 < iv[v].0 && iv[v].1 < iv[u].1) as u64;
    }
    let interval_ns = t.elapsed().as_nanos() as f64 / reps as f64;
    let z = Stamp { motion: 0, revision: 0 };
    let dep = Dependency { origin: z, apex: z, target: z, k_revision: 1, contract_revision: 1 };
    let t = Instant::now();
    for i in 0..10_000_000u64 {
        let mut now = dep;
        now.apex.motion = i & 1;
        acc += matches!(check(&dep, std::hint::black_box(&now)), thist_gf04::invalidate::Verdict::Valid) as u64;
    }
    let check_ns = t.elapsed().as_nanos() as f64 / 1e7;
    std::hint::black_box(acc);
    json!({"halfspace_containment_exact_ns": contains_ns, "interval_label_containment_ns": interval_ns,
        "dependency_check_ns": check_ns, "dependency_record_bytes": std::mem::size_of::<Dependency>(),
        "cap_record_bytes_h2": 2 * 8 + 3 * 8, "laminar_record_bytes": 16, "dfs_label_bytes": 8})
}

fn main() {
    let out = std::env::args().nth(1).expect("out dir");
    let pops: Vec<(&str, Vec<usize>)> = vec![
        ("random_2000", io::random_tree(2000, 0, SEED)),
        ("random_deep_2000", io::random_tree(2000, 4, SEED + 1)),
        ("forest_8_trees", forest_of_forests(8, 120, SEED + 2)),
        ("chain_1500", io::chain(1500)),
        ("star_1500", io::star(1500)),
        ("broad_6_ary_depth3", io::kary(6, 3)),
        ("caterpillar_700", io::caterpillar(700)),
        ("permuted_random_1500", io::permute(&io::random_tree(1500, 1, SEED + 3), SEED + 4).0),
        ("random_8000", io::random_tree(8000, 1, SEED + 5)),
        ("random_20000", io::random_tree(20000, 0, SEED + 6)),
    ];
    let mut order = Vec::new();
    for (i, (name, parent)) in pops.into_iter().enumerate() {
        let f = io::forest(parent);
        let k = [(2u64, 5u64), (1, 10), (1, 1)][i % 3];
        order.push(order_arms(name, &f, k));
        eprintln!("{name}");
    }
    let report = json!({"seed": SEED, "order": order, "observer_fuzz": observer_fuzz(), "economics": economics()});
    std::fs::write(format!("{out}/fresh-lock.json"), serde_json::to_string_pretty(&report).unwrap()).unwrap();
    println!("ok");
}

//! Fixtures with this crate's answers, for the independent Python reference.
//! Usage: export_reference <out.json>

use serde_json::{json, Value};
use thist_gf04::rng::Rng;
use thist_gf05::dim2::*;
use thist_gf05::gen;
use thist_gf05::lorentz::*;

fn main() {
    let out = std::env::args().nth(1).expect("output path");
    let mut rng = Rng::new(0x0FEF_1213);
    let orders: Vec<Value> = (0..3000)
        .map(|i| {
            let n = 6 + i % 3;
            let p = 0.15 + 0.3 * rng.f();
            let g = gen::random_dag(n, p, &mut rng);
            let c = g.closure();
            let edges: Vec<(usize, usize)> = (0..n).flat_map(|u| g.succ[u].iter().map(move |&v| (u, v as usize))).collect();
            json!({"n": n, "edges": edges, "dim_le_2": matches!(recognize(&c), Dim2::Realizer { .. })})
        })
        .collect();
    let strings = |v: &[Q]| v.iter().map(Q::to_string).collect::<Vec<_>>();
    let frames: Vec<Value> = (0..60)
        .map(|i| {
            let m = 2 + i % 4;
            let k = 1 + rng.below(m + 2);
            let x: Vec<Vector> = (0..k).map(|_| random_point(m, &mut rng)).collect();
            let truth = Isometry::random(m, 1 + rng.below(m + 2), &mut rng);
            let y: Vec<Vector> = x.iter().map(|p| truth.apply(p)).collect();
            let a = align(&x, &y).expect("compatible");
            let f = a.map.matrix(m + 1);
            json!({"m": m, "x": x.iter().map(|v| strings(v)).collect::<Vec<_>>(),
                   "y": y.iter().map(|v| strings(v)).collect::<Vec<_>>(),
                   "matrix": f.0.iter().map(|r| strings(r)).collect::<Vec<_>>(),
                   "rank": a.rank, "proper_exists": a.proper.is_some(), "reflections": a.map.mirrors.len()})
        })
        .collect();
    std::fs::write(&out, serde_json::to_string(&json!({"orders": orders, "frames": frames})).unwrap()).unwrap();
    println!("written {out}");
}

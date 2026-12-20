//! R01 precision atlas: the same trees under several coordinate representations.
//! Emits sampled pairs with their edge-frame paths so that an independent high-precision
//! reference can compute the truth. usage: r01_precision <out-jsonl>
use std::io::Write as _;
use std::time::Instant;

use serde_json::json;
use thist_tr01::builders::*;
use thist_tr01::geom::*;
use thist_tr01::tree::Tree;

/// Edge-frame composition and stable polar distance entirely in f32 (rescaled to avoid overflow).
fn frame_f32(tree: &Tree, e: &Embedding, anc: usize, node: usize) -> (f32, Vec<f32>) {
    let mut v = vec![0.0_f32; e.dim + 1];
    v[0] = 1.0;
    let mut w = node;
    let mut ls = 0.0_f32;
    while w != anc {
        let (ch, sh) = ((e.tau[w] as f32).cosh(), (e.tau[w] as f32).sinh());
        let (t, x) = (v[0], v[1]);
        v[0] = ch * t + sh * x;
        v[1] = sh * t + ch * x;
        let h: Vec<f32> = (0..e.dim).map(|i| if i == 0 { 1.0 - e.dir[w][0] as f32 } else { -(e.dir[w][i] as f32) }).collect();
        let ww: f32 = h.iter().map(|a| a * a).sum();
        if ww > 1e-12 {
            let k = 2.0 * h.iter().zip(&v[1..]).map(|(a, b)| a * b).sum::<f32>() / ww;
            for (i, a) in h.iter().enumerate() {
                v[i + 1] -= k * a;
            }
        }
        w = tree.parent[w];
        if v[0] > 1e15 {
            let s = v[0];
            ls += s.ln();
            v.iter_mut().for_each(|x| *x /= s);
        }
    }
    let r = v[1..].iter().map(|x| x * x).sum::<f32>().sqrt();
    if r == 0.0 {
        let mut n = vec![0.0; e.dim];
        n[0] = 1.0;
        return (0.0, n);
    }
    let a = if ls > 0.0 { ls + r.ln() + std::f32::consts::LN_2 } else { r.asinh() };
    (a, v[1..].iter().map(|x| x / r).collect())
}

fn dist_f32(a: f32, n: &[f32], b: f32, m: &[f32]) -> f32 {
    let chord: f32 = n.iter().zip(m).map(|(p, q)| (p - q) * (p - q)).sum();
    if a.max(b) < 40.0 {
        let s = ((a - b) * 0.5).sinh();
        return 2.0 * (s * s + a.sinh() * b.sinh() * chord * 0.25).sqrt().asinh();
    }
    let ln_sinh = |x: f32| if x > 10.0 { x - std::f32::consts::LN_2 } else { x.sinh().ln() };
    let p = 2.0 * ln_sinh((a - b).abs() * 0.5);
    let q = ln_sinh(a) + ln_sinh(b) + (chord * 0.25).ln();
    let (hi, lo) = if p > q { (p, q) } else { (q, p) };
    if hi == f32::NEG_INFINITY {
        return 0.0;
    }
    let lx = hi + (lo - hi).exp().ln_1p();
    if lx > 20.0 {
        lx + 2.0 * std::f32::consts::LN_2
    } else {
        2.0 * (lx * 0.5).exp().asinh()
    }
}

fn main() {
    let out = std::env::args().nth(1).expect("out file");
    let mut f = std::io::BufWriter::new(std::fs::File::create(out).unwrap());
    for depth in [4usize, 8, 16, 32, 64, 128] {
        let tree = Tree::caterpillar(depth, 3);
        for dim in [2usize, 8] {
            for tau in [0.5_f64, 1.0, 2.0, 4.0] {
                let e = build(&tree, Construction::SphericalCode, dim, tau).unwrap();
                let global: Vec<Polar> = (0..tree.len()).map(|v| in_frame(&tree, &e, tree.root, v)).collect();
                let p64: Vec<Vec<f64>> = global.iter().map(to_poincare).collect();
                let l64: Vec<Vec<f64>> = global.iter().map(to_lorentz).collect();
                let p32: Vec<Vec<f32>> = p64.iter().map(|v| v.iter().map(|&x| x as f32).collect()).collect();
                let l32: Vec<Vec<f32>> = l64.iter().map(|v| v.iter().map(|&x| x as f32).collect()).collect();
                // Deterministic sample: deepest structures first, then a spread of random pairs.
                let n = tree.len();
                let deepest = tree.order[n - 1];
                let par = tree.parent[deepest];
                let mut pairs = vec![(par, deepest), (tree.root, deepest)];
                let kids = &tree.children[tree.parent[par]];
                if kids.len() > 1 {
                    pairs.push((kids[0], kids[1]));
                }
                let kids = &tree.children[par];
                for i in 1..kids.len() {
                    pairs.push((kids[0], kids[i]));
                }
                let mut s = 0x5851_F42D_4C95_7F2Du64 ^ (depth as u64 * 31 + dim as u64);
                let mut next = |m: usize| {
                    s = s.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
                    (s >> 33) as usize % m
                };
                while pairs.len() < 60 {
                    let (a, b) = (next(n), next(n));
                    if a != b {
                        pairs.push((a, b));
                    }
                }
                let t0 = Instant::now();
                let mut sink = 0.0;
                for _ in 0..50 {
                    for &(u, v) in &pairs {
                        let l = tree.lca(u, v);
                        sink += polar_distance(&in_frame(&tree, &e, l, u), &in_frame(&tree, &e, l, v));
                    }
                }
                let local_ns = t0.elapsed().as_nanos() as f64 / (50 * pairs.len()) as f64;
                let t0 = Instant::now();
                for _ in 0..50 {
                    for &(u, v) in &pairs {
                        sink += lorentz_distance_f64(&l64[u], &l64[v]);
                    }
                }
                let global_ns = t0.elapsed().as_nanos() as f64 / (50 * pairs.len()) as f64;
                std::hint::black_box(sink);
                let num = |x: f64| if x.is_finite() { json!(x) } else { json!(null) };
                let rows: Vec<_> = pairs
                    .iter()
                    .map(|&(u, v)| {
                        let l = tree.lca(u, v);
                        let path = |mut w: usize| {
                            let mut p = Vec::new();
                            while w != l {
                                p.push(json!([e.dir[w], e.tau[w]]));
                                w = tree.parent[w];
                            }
                            p
                        };
                        let (a, an) = frame_f32(&tree, &e, l, u);
                        let (b, bn) = frame_f32(&tree, &e, l, v);
                        json!({"tree_distance": tree.distance(u, v), "max_root_radius": global[u].a.max(global[v].a), "u": path(u), "v": path(v),
                            "local_f64": num(polar_distance(&in_frame(&tree, &e, l, u), &in_frame(&tree, &e, l, v))),
                            "local_f32": num(dist_f32(a, &an, b, &bn) as f64),
                            "global_poincare_f64": num(poincare_distance_f64(&p64[u], &p64[v])),
                            "global_poincare_f32": num(poincare_distance_f32(&p32[u], &p32[v]) as f64),
                            "global_lorentz_f64": num(lorentz_distance_f64(&l64[u], &l64[v])),
                            "global_lorentz_f32": num(lorentz_distance_f32(&l32[u], &l32[v]) as f64)})
                    })
                    .collect();
                writeln!(f, "{}", json!({"depth": depth, "dim": dim, "tau": tau, "nodes": n, "local_ns_per_pair": local_ns,
                    "global_ns_per_pair": global_ns, "pairs": rows})).unwrap();
            }
        }
    }
}

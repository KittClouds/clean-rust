//! Transcription of the GF02 spherical-code construction (`native/src/builders.rs` at commit 6b322297) and
//! of GF02's edge isometry (`native/src/geom.rs::apply_edge`), expressed as GF03 canonical edges.
//!
//! GF02 stores, per child, a unit direction `dir` in the parent's frame and a scalar `tau`. Its edge map is
//! "boost by tau along e1, then Householder reflection taking e1 to dir". Since H·B(e1,τ) = B(dir,τ)·H, the
//! same map is the canonical edge B(tanh(τ/2)·dir) · diag(1, H). The Householder block H has det −1 unless
//! dir = e1 (then H = I). The GF02 representation therefore carries a reflection, not an orientation-preserving
//! rotation, and its orientation is a deterministic function of `dir` (no independent frame is stored).

use crate::frame::Frame;
use crate::tree::Tree;

fn unit(v: &mut [f64]) {
    let n = v.iter().map(|x| x * x).sum::<f64>().sqrt();
    if n > 0.0 {
        v.iter_mut().for_each(|x| *x /= n);
    }
}

/// GF02 `spherical_code`, verbatim in its numerical steps.
pub fn spherical_code(dim: usize, k: usize) -> Vec<Vec<f64>> {
    if dim == 2 {
        return (1..=k)
            .map(|j| {
                let t = std::f64::consts::PI + 2.0 * std::f64::consts::PI * j as f64 / (k + 1) as f64;
                vec![t.cos(), t.sin()]
            })
            .collect();
    }
    let mut parent = vec![0.0; dim];
    parent[0] = -1.0;
    let mut s: u64 = 0x9E37_79B9_7F4A_7C15 ^ ((dim as u64) << 32) ^ k as u64;
    let mut rnd = move || {
        s = s.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        ((s >> 11) as f64 / (1u64 << 53) as f64) * 2.0 - 1.0
    };
    let mut pts: Vec<Vec<f64>> = (0..k)
        .map(|_| {
            let mut v: Vec<f64> = (0..dim).map(|_| rnd()).collect();
            unit(&mut v);
            v
        })
        .collect();
    let iters = if k > 64 { 200 } else { 800 };
    for it in 0..iters {
        let step = 0.2 * (1.0 - it as f64 / iters as f64) + 0.002;
        let sharp = 8.0 + 56.0 * it as f64 / iters as f64;
        for i in 0..k {
            let mut best = f64::INFINITY;
            let dist2 = |a: &[f64], b: &[f64]| a.iter().zip(b).map(|(x, y)| (x - y) * (x - y)).sum::<f64>();
            for j in 0..=k {
                if j != i {
                    let o = if j == k { &parent } else { &pts[j] };
                    best = best.min(dist2(&pts[i], o));
                }
            }
            let mut push = vec![0.0; dim];
            let mut total = 0.0;
            for j in 0..=k {
                if j != i {
                    let o = if j == k { &parent } else { &pts[j] };
                    let d2 = dist2(&pts[i], o);
                    let w = (-(d2 - best) * sharp).exp();
                    total += w;
                    let d = d2.sqrt().max(1e-9);
                    for t in 0..dim {
                        push[t] += w * (pts[i][t] - o[t]) / d;
                    }
                }
            }
            for t in 0..dim {
                pts[i][t] += step * push[t] / total.max(1e-12);
            }
            unit(&mut pts[i]);
        }
    }
    pts
}

/// Direction of every child, assigned as GF02 `build(SphericalCode)` does.
pub fn spherical_directions(tree: &Tree, dim: usize) -> Vec<Vec<f64>> {
    let n = tree.len();
    let mut dir = vec![{
        let mut e = vec![0.0; dim];
        e[0] = 1.0;
        e
    }; n];
    let mut cache: std::collections::BTreeMap<usize, Vec<Vec<f64>>> = Default::default();
    for &v in &tree.order {
        let kids = &tree.children[v];
        let k = kids.len();
        if k == 0 {
            continue;
        }
        let is_root = v == tree.root;
        if dim == 2 {
            // GF02 build(): in two dimensions the SphericalCode arm is the explicit equal-slot angle rule.
            for (j, &c) in kids.iter().enumerate() {
                let t = if is_root {
                    2.0 * std::f64::consts::PI * j as f64 / k as f64
                } else {
                    std::f64::consts::PI + 2.0 * std::f64::consts::PI * (j + 1) as f64 / (k + 1) as f64
                };
                dir[c] = vec![t.cos(), t.sin()];
            }
            continue;
        }
        let m = if is_root { k - 1 } else { k };
        let pts = cache.entry(m).or_insert_with(|| spherical_code(dim, m)).clone();
        for (j, &c) in kids.iter().enumerate() {
            dir[c] = if j < pts.len() {
                pts[j].clone()
            } else {
                let mut e = vec![0.0; dim];
                e[0] = -1.0;
                e
            };
        }
    }
    dir
}

/// Householder block H(dir) taking e1 to dir, exactly as GF02 `apply_edge` builds it (identity when dir = e1).
pub fn householder(dir: &[f64]) -> Vec<f64> {
    let m = dir.len();
    let w: Vec<f64> = dir.iter().enumerate().map(|(i, &d)| if i == 0 { 1.0 - d } else { -d }).collect();
    let ww: f64 = w.iter().map(|x| x * x).sum();
    let mut h = vec![0.0; m * m];
    for i in 0..m {
        h[i * m + i] = 1.0;
    }
    if ww > 1e-30 {
        for i in 0..m {
            for j in 0..m {
                h[i * m + j] -= 2.0 * w[i] * w[j] / ww;
            }
        }
    }
    h
}

/// GF02 edge as a GF03 canonical edge: B(tanh(τ/2)·dir) · diag(1, H(dir)).
pub fn gf02_edge(dir: &[f64], tau: f64) -> Frame {
    let p: Vec<f64> = dir.iter().map(|d| (tau * 0.5).tanh() * d).collect();
    let h = householder(dir);
    Frame::edge(&p, &h).expect("GF02 edge in range")
}

/// SO(m)-valued variant: H(dir) · F, F = diag(1,…,1,−1), which keeps the parent direction at −e1 in the child
/// frame (F fixes e1) and makes the spatial block orientation-preserving. Distances are identical to GF02.
pub fn gf02_edge_oriented(dir: &[f64], tau: f64) -> Frame {
    let m = dir.len();
    let p: Vec<f64> = dir.iter().map(|d| (tau * 0.5).tanh() * d).collect();
    let h = householder(dir);
    let mut f = vec![0.0; m * m];
    for i in 0..m {
        f[i * m + i] = if i == m - 1 { -1.0 } else { 1.0 };
    }
    let hf: Vec<f64> = (0..m * m)
        .map(|k| {
            let (i, j) = (k / m, k % m);
            (0..m).map(|t| h[i * m + t] * f[t * m + j]).sum()
        })
        .collect();
    Frame::edge(&p, &hf).expect("oriented GF02 edge in range")
}

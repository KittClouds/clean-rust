//! Populations, well fields and queries.  An occurrence is one admitted structural placement of a canonical
//! identity, with its own semantic anchor; rankings are over distinct identities (minimum over occurrences).

use crate::route::Warp;
use crate::tree::Tree;
use crate::util::{normalize_rows, Rng};

pub struct Pop {
    pub dim: usize,
    pub vecs: Vec<f32>,
    pub node: Vec<u32>,
    pub ident: Vec<u32>,
    pub n_ident: usize,
    /// occurrences at each tree node (CSR)
    pub at_off: Vec<u32>,
    pub at: Vec<u32>,
}

impl Pop {
    pub fn new(dim: usize, vecs: Vec<f32>, node: Vec<u32>, ident: Vec<u32>, tree_n: usize) -> Pop {
        let n = node.len();
        assert_eq!(vecs.len(), n * dim);
        let n_ident = ident.iter().map(|&i| i as usize + 1).max().unwrap_or(0);
        let mut cnt = vec![0u32; tree_n + 1];
        for &v in &node {
            cnt[v as usize + 1] += 1;
        }
        for i in 0..tree_n {
            cnt[i + 1] += cnt[i];
        }
        let mut fill = cnt.clone();
        let mut at = vec![0u32; n];
        for (o, &v) in node.iter().enumerate() {
            at[fill[v as usize] as usize] = o as u32;
            fill[v as usize] += 1;
        }
        Pop { dim, vecs, node, ident, n_ident, at_off: cnt, at }
    }
    pub fn len(&self) -> usize {
        self.node.len()
    }
    pub fn row(&self, o: usize) -> &[f32] {
        &self.vecs[o * self.dim..(o + 1) * self.dim]
    }
    pub fn occ_at(&self, v: u32) -> &[u32] {
        &self.at[self.at_off[v as usize] as usize..self.at_off[v as usize + 1] as usize]
    }
}

pub struct Field {
    pub warp: Warp,
    /// structural unit: integer length L means L * e
    pub e: f64,
    pub wells: Vec<(u32, f64)>,
}

impl Field {
    pub fn m_star(&self) -> f64 {
        self.wells.iter().map(|w| w.1).fold(self.warp.w, f64::min)
    }
}

#[derive(Clone)]
pub struct Query {
    pub p: u32,
    pub u: Vec<f32>,
    pub k: usize,
    /// admitted occurrences; None = all
    pub scope: Option<Vec<bool>>,
}

impl Query {
    #[inline]
    pub fn admits(&self, o: usize) -> bool {
        self.scope.as_ref().map_or(true, |s| s[o])
    }
}

/// Synthetic semantic populations. `diffuse`: isotropic unit vectors. `clustered`: Study II's planted
/// construction (0.45 noise + 0.7 topic centre + 0.55 shared direction, renormalised), 32 topics.
pub fn synthetic_vectors(n: usize, dim: usize, kind: &str, rng: &mut Rng) -> (Vec<f32>, Vec<f32>, Vec<u32>) {
    let mut gauss = |len: usize| -> Vec<f32> { (0..len).map(|_| rng.normal() as f32).collect() };
    let mut centres = gauss(32 * dim);
    normalize_rows(&mut centres, dim);
    let mut x = gauss(n * dim);
    normalize_rows(&mut x, dim);
    let labels: Vec<u32> = {
        let mut r = Rng::new(n as u64 ^ 0xC1u64);
        (0..n).map(|_| r.below(32) as u32).collect()
    };
    if kind == "clustered" {
        for i in 0..n {
            let c = labels[i] as usize;
            for j in 0..dim {
                x[i * dim + j] = 0.45 * x[i * dim + j] + 0.7 * centres[c * dim + j] + 0.55 * centres[j];
            }
        }
        normalize_rows(&mut x, dim);
    } else {
        assert_eq!(kind, "diffuse");
    }
    (x, centres, labels)
}

/// A query vector: diffuse = isotropic; clustered = 0.15 noise + 0.7 own topic + 0.55 shared, as Study II.
pub fn synthetic_query(dim: usize, kind: &str, centres: &[f32], topic: usize, rng: &mut Rng) -> Vec<f32> {
    let mut q: Vec<f32> = (0..dim).map(|_| rng.normal() as f32).collect();
    normalize_rows(&mut q, dim);
    if kind == "clustered" {
        for j in 0..dim {
            q[j] = 0.15 * q[j] + 0.7 * centres[topic * dim + j] + 0.55 * centres[j];
        }
        normalize_rows(&mut q, dim);
    }
    q
}

/// Wells at distinct random nodes, warps uniform in [lo, hi]; optionally one well at `pin` with warp `pin_m`.
pub fn random_wells(t: &Tree, count: usize, lo: f64, hi: f64, pin: Option<(u32, f64)>, rng: &mut Rng) -> Vec<(u32, f64)> {
    let mut used = vec![false; t.n];
    let mut out = vec![];
    if let Some((v, m)) = pin {
        used[v as usize] = true;
        out.push((v, m));
    }
    while out.len() < count.min(t.n) {
        let v = rng.below(t.n);
        if !used[v] {
            used[v] = true;
            out.push((v as u32, rng.uniform(lo, hi)));
        }
    }
    out
}

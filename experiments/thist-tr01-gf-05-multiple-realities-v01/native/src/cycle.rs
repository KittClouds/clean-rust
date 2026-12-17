//! Auditing transitions that claim path-independent coordinate equivalence.
//!
//! An edge (u, v, G) says: coordinates in frame u equal G applied to coordinates in frame v. Gauges H are
//! recovered along a spanning forest with H_v = H_u G, and each chord has residual H_u G H_v^-1.

use crate::lorentz::Matrix;

#[derive(Clone)]
pub struct Edge {
    pub u: usize,
    pub v: usize,
    pub g: Matrix,
}

/// Spanning forest, found from the topology alone.
pub struct Forest {
    pub parent: Vec<Option<(usize, usize)>>,
    pub order: Vec<usize>,
    pub depth: Vec<usize>,
    pub components: usize,
    pub chords: Vec<usize>,
}

pub fn forest(frames: usize, ends: &[(usize, usize)]) -> Forest {
    let mut adj = vec![Vec::new(); frames];
    for (e, &(u, v)) in ends.iter().enumerate() {
        adj[u].push((v, e));
        adj[v].push((u, e));
    }
    let mut parent = vec![None; frames];
    let mut depth = vec![0; frames];
    let mut seen = vec![false; frames];
    let mut used = vec![false; ends.len()];
    let mut order = Vec::new();
    let mut components = 0;
    for root in 0..frames {
        if seen[root] {
            continue;
        }
        components += 1;
        seen[root] = true;
        let mut head = order.len();
        order.push(root);
        while head < order.len() {
            let a = order[head];
            head += 1;
            for &(b, e) in &adj[a] {
                if !seen[b] {
                    seen[b] = true;
                    used[e] = true;
                    parent[b] = Some((a, e));
                    depth[b] = depth[a] + 1;
                    order.push(b);
                }
            }
        }
    }
    let chords = (0..ends.len()).filter(|&e| !used[e]).collect();
    Forest { parent, order, depth, components, chords }
}

pub struct Audit {
    /// Chords whose residual is not the identity, with the residual.
    pub witnesses: Vec<(usize, Matrix)>,
    pub chords: usize,
    pub components: usize,
    pub max_bits: u64,
}

impl Forest {
    /// Tree edges on the fundamental cycle of chord `c`, plus the chord.
    pub fn cycle(&self, ends: &[(usize, usize)], c: usize) -> Vec<usize> {
        let (mut a, mut b) = ends[c];
        let mut out = vec![c];
        while a != b {
            if self.depth[a] < self.depth[b] {
                std::mem::swap(&mut a, &mut b);
            }
            let (p, e) = self.parent[a].expect("same component");
            out.push(e);
            a = p;
        }
        out
    }

    /// For every edge, the chords whose fundamental cycle contains it: the syndrome of a single fault there.
    pub fn signatures(&self, ends: &[(usize, usize)]) -> Vec<Vec<usize>> {
        let mut sig = vec![Vec::new(); ends.len()];
        for &c in &self.chords {
            for e in self.cycle(ends, c) {
                sig[e].push(c);
            }
        }
        sig
    }

    /// Edges whose single corruption would produce exactly this set of violated chords. Under one fault the
    /// residual of a cycle through the faulty edge is a conjugate of the defect, so the syndrome is exact.
    pub fn suspects(&self, ends: &[(usize, usize)], violated: &[usize]) -> Vec<usize> {
        if violated.is_empty() {
            return Vec::new();
        }
        let mut want = violated.to_vec();
        want.sort_unstable();
        self.signatures(ends)
            .into_iter()
            .enumerate()
            .filter_map(|(e, mut s)| {
                s.sort_unstable();
                (s == want).then_some(e)
            })
            .collect()
    }
}

pub fn audit(frames: usize, edges: &[Edge]) -> Audit {
    let ends: Vec<_> = edges.iter().map(|e| (e.u, e.v)).collect();
    let f = forest(frames, &ends);
    let dim = edges.first().map_or(4, |e| e.g.0.len());
    let mut h = vec![Matrix::identity(dim); frames];
    for &v in &f.order {
        if let Some((p, e)) = f.parent[v] {
            let e = &edges[e];
            // Edge stored as (u, v): H_v = H_u G, and the other direction uses the inverse.
            h[v] = if e.u == p { h[p].mul(&e.g) } else { h[p].mul(&e.g.lorentz_inverse()) };
        }
    }
    let identity = Matrix::identity(dim);
    let mut witnesses = Vec::new();
    for &c in &f.chords {
        let e = &edges[c];
        let r = h[e.u].mul(&e.g).mul(&h[e.v].lorentz_inverse());
        if r != identity {
            witnesses.push((c, r));
        }
    }
    let max_bits = h.iter().map(Matrix::bits).max().unwrap_or(0);
    Audit { witnesses, chords: f.chords.len(), components: f.components, max_bits }
}

/// Classes of edges that no cycle separates: a non-bridge pair is in one class iff removing both disconnects.
/// Exhaustive, as an independent check of `Forest::suspects`.
pub fn series_classes(frames: usize, ends: &[(usize, usize)]) -> Vec<Vec<usize>> {
    let count = |skip: &[usize]| {
        let kept: Vec<_> =
            ends.iter().enumerate().filter(|(i, _)| !skip.contains(i)).map(|(_, &e)| e).collect();
        forest(frames, &kept).components
    };
    let base = count(&[]);
    let bridge: Vec<bool> = (0..ends.len()).map(|e| count(&[e]) > base).collect();
    let mut class: Vec<usize> = (0..ends.len()).collect();
    for e in 0..ends.len() {
        for f in 0..e {
            if !bridge[e] && !bridge[f] && class[e] == e && count(&[e, f]) > base {
                class[e] = class[f];
            }
        }
    }
    (0..ends.len())
        .map(|r| (0..ends.len()).filter(|&e| !bridge[e] && class[e] == r).collect::<Vec<_>>())
        .filter(|c| !c.is_empty())
        .collect()
}

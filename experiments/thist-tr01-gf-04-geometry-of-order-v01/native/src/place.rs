//! Construction arms. Each returns coordinates or labels only; none confers authority.
//! Hyperboloid points are about the standard origin; roots sit at the origin and are excluded by contract.

use crate::cone::{cap_contains, origin, theta_max, Cap, Obs, Why, K};
use crate::oracle::{Forest, NONE};
use crate::rng::Rng;
use thist_gf03::frame::{stable_distance, Frame};
use thist_gf03::gf02;
use thist_gf03::tree::{Tree, NONE as TNONE};

pub fn gf03_tree(f: &Forest) -> Tree {
    let n = f.len();
    let names = (0..n).map(|i| format!("n{i:07}")).collect();
    let parent = f.parent.iter().map(|&p| if p == NONE { TNONE } else { p }).collect();
    Tree::from_parents(names, parent, vec![1.0; n]).expect("single-rooted tree")
}

/// P2: distance-first. GF02's child directions and boost edges, rapidity `tau` per edge.
pub fn distance_first(f: &Forest, dim: usize, tau: f64) -> Vec<Vec<f64>> {
    let tree = gf03_tree(f);
    let dirs = gf02::spherical_directions(&tree, dim);
    let mut world: Vec<Frame> = (0..f.len()).map(|_| Frame::identity(dim)).collect();
    for &v in &tree.order {
        if v != tree.root {
            let e = gf02::gf02_edge(&dirs[v], tau);
            world[v] = world[tree.parent[v]].compose(&e);
        }
    }
    let o = origin(dim);
    world.iter().map(|w| w.apply(&o)).collect()
}

/// Label pair of the product (Euclidean coordinate-wise) order: u is an ancestor of v iff both are smaller.
pub fn product_labels(f: &Forest) -> Vec<(f64, f64)> {
    (0..f.len()).map(|v| (f.pre[v] as f64, f.pre_rev[v] as f64)).collect()
}

/// Top-level branch (child of a root) of each node; roots map to themselves.
pub fn top_branch(f: &Forest) -> Vec<usize> {
    (0..f.len())
        .map(|mut v| {
            while f.parent[v] != NONE && f.parent[f.parent[v]] != NONE {
                v = f.parent[v];
            }
            v
        })
        .collect()
}

/// Cap of the arc [−(lo + second·δ), lo + first·δ] about `centre`.
pub fn arc_cap(first: f64, second: f64, lo: f64, delta: f64, centre: f64) -> Cap {
    let (a, b) = (-(lo + second * delta), lo + first * delta);
    let mid: f64 = centre + (a + b) * 0.5;
    Cap::from_arc(vec![mid.cos(), mid.sin()], (b - a) * 0.5)
}

/// P3: constructive cone placement in H². Node v gets the arc [−(lo + pre_rev·δ), lo + pre·δ] about its sector
/// centre, so arc containment equals the product order, hence ancestry. With `sectors`, each top-level branch
/// gets its own centre and labels (larger δ, but arcs of different branches must then not nest).
pub fn cone_arc(f: &Forest, k: K, lo_frac: f64, hi_frac: f64, sectors: bool) -> Vec<Cap> {
    let n = f.len();
    let tmax = theta_max(k);
    let (lo, hi) = (lo_frac * tmax, hi_frac * tmax);
    let branch = top_branch(f);
    let mut tops: Vec<usize> = (0..n).filter(|&v| f.parent[v] != NONE && f.parent[f.parent[v]] == NONE).collect();
    tops.sort_by_key(|&v| f.pre[v]);
    let mut size = vec![0usize; n];
    for v in 0..n {
        size[branch[v]] += 1;
    }
    let mut centre = vec![0.0; n];
    for (i, &t) in tops.iter().enumerate() {
        centre[t] = 2.0 * std::f64::consts::PI * i as f64 / tops.len().max(1) as f64;
    }
    (0..n)
        .map(|v| {
            let b = branch[v];
            if sectors && f.parent[v] != NONE {
                // Arcs of two branches can nest only if (hi − lo) reaches the centre spacing 2π/branches.
                let top = hi.min(lo + 0.99 * std::f64::consts::TAU / tops.len().max(1) as f64);
                let delta = (top - lo) / size[b].max(1) as f64;
                let (p, r) = (f.pre[v] - f.pre[b], f.pre_rev[v] - f.pre_rev[b]);
                arc_cap(p as f64, r as f64, lo, delta, centre[b])
            } else {
                let delta = (hi - lo) / n as f64;
                arc_cap(f.pre[v] as f64, f.pre_rev[v] as f64, lo, delta, 0.0)
            }
        })
        .collect()
}

/// P4: laminar integer intervals [l, r]; children strictly inside with gaps of `gap`, leaves of width `gap`.
pub fn laminar(f: &Forest, gap: i64) -> Vec<(i64, i64)> {
    let n = f.len();
    let mut iv = vec![(0i64, 0i64); n];
    let mut cursor = 0i64;
    let mut stack: Vec<(usize, bool)> = (0..n).rev().filter(|&v| f.is_root(v)).map(|v| (v, false)).collect();
    while let Some((v, done)) = stack.pop() {
        cursor += gap;
        if done {
            iv[v].1 = cursor;
            continue;
        }
        iv[v].0 = cursor;
        stack.push((v, true));
        for &c in f.children[v].iter().rev() {
            stack.push((c, false));
        }
    }
    iv
}

/// Is node v's point anchor (c, s) inside node u's half-space? Exact in i128.
#[inline]
pub fn anchor_in(u: (i64, i64), v: (i64, i64)) -> bool {
    let (cu, su) = ((u.0 + u.1) as i128, (u.1 - u.0) as i128);
    let (cv, sv) = ((v.0 + v.1) as i128, (v.1 - v.0) as i128);
    (cv - cu) * (cv - cu) + sv * sv <= su * su
}

/// Hyperbolic distance between laminar anchors in the upper half-plane.
pub fn anchor_distance(u: (i64, i64), v: (i64, i64)) -> f64 {
    let (cu, su) = ((u.0 + u.1) as f64 * 0.5, (u.1 - u.0) as f64 * 0.5);
    let (cv, sv) = ((v.0 + v.1) as f64 * 0.5, (v.1 - v.0) as f64 * 0.5);
    let t = ((cu - cv).powi(2) + (su - sv).powi(2)) / (2.0 * su * sv);
    2.0 * (t * 0.5).sqrt().asinh()
}

/// P1: historical semantic/radial placement. No frozen embeddings exist for these trees, so anchors are
/// synthetic: a child direction is its parent's direction perturbed by `spread`. Returns (direction, radius).
pub fn semantic_radial(f: &Forest, dim: usize, step: f32, spread: f64, seed: u64) -> Vec<(Vec<f32>, f32)> {
    let mut rng = Rng::new(seed);
    let n = f.len();
    let mut dir = vec![vec![0.0f64; dim]; n];
    let mut order: Vec<usize> = (0..n).collect();
    order.sort_by_key(|&v| f.pre[v]);
    for &v in &order {
        let noise: Vec<f64> = (0..dim).map(|_| rng.f() * 2.0 - 1.0).collect();
        let mut d = if f.is_root(v) || f.is_root(f.parent[v]) {
            noise
        } else {
            dir[f.parent[v]].iter().zip(&noise).map(|(a, b)| a + spread * b).collect()
        };
        let s = d.iter().map(|x| x * x).sum::<f64>().sqrt();
        d.iter_mut().for_each(|x| *x /= s);
        dir[v] = d;
    }
    (0..n).map(|v| (dir[v].iter().map(|&x| x as f32).collect(), f.depth[v] as f32 * step)).collect()
}

/// Cap observer over a placed population. `None` caps are inside the excluded ball.
pub fn cap_obs(caps: &[Option<Cap>], x: usize, y: usize) -> Obs {
    match (&caps[x], &caps[y]) {
        (Some(a), Some(b)) => {
            if cap_contains(a, b) {
                Obs::Inside
            } else {
                Obs::Outside
            }
        }
        (None, _) => Obs::Inapplicable(Why::ApexInner),
        (_, None) => Obs::Inapplicable(Why::TargetInner),
    }
}

/// Points for a cap set; roots are placed at the origin.
pub fn cap_points(f: &Forest, caps: &[Cap], k: K) -> Vec<Vec<f64>> {
    let dim = caps[0].u.len();
    (0..f.len()).map(|v| if f.is_root(v) { origin(dim) } else { caps[v].point(k) }).collect()
}

/// P6: joint placement by seeded hill climbing over caps (direction, θ) of non-root nodes. Loss = order hinge
/// with margin `eta` over ordered non-root pairs + `lambda` × squared (d/s − d_tree) over unordered pairs.
pub struct Joint<'a> {
    pub f: &'a Forest,
    pub k: K,
    pub lambda: f64,
    pub eta: f64,
    pub scale: f64,
    pub caps: Vec<Cap>,
    pts: Vec<Vec<f64>>,
    anc: Vec<Vec<bool>>,
    td: Vec<Vec<f64>>,
}

impl<'a> Joint<'a> {
    pub fn new(f: &'a Forest, k: K, lambda: f64, caps: Vec<Cap>) -> Self {
        let n = f.len();
        let pts = caps.iter().map(|c| c.point(k)).collect();
        let anc = (0..n).map(|a| (0..n).map(|b| f.is_ancestor(a, b)).collect()).collect();
        let td = (0..n).map(|a| (0..n).map(|b| f.tree_dist(a, b) as f64).collect()).collect();
        let mut j = Joint { f, k, lambda, eta: 1e-3, scale: 1.0, caps, pts, anc, td };
        j.refit();
        j
    }
    fn refit(&mut self) {
        let (mut gt, mut tt) = (0.0, 0.0);
        for a in 0..self.f.len() {
            for b in a + 1..self.f.len() {
                if !self.f.is_root(a) && !self.f.is_root(b) {
                    let t = self.td[a][b];
                    gt += stable_distance(&self.pts[a], &self.pts[b]) * t;
                    tt += t * t;
                }
            }
        }
        self.scale = (gt / tt).max(1e-6);
    }
    fn hinge(&self, x: &Cap, y: &Cap, truth: bool) -> f64 {
        let m = (y.theta - x.theta) - crate::cone::angle_between(&x.u, &y.u);
        if truth {
            (self.eta - m).max(0.0)
        } else {
            (m + self.eta).max(0.0)
        }
    }
    fn node_loss(&self, v: usize, cap: &Cap, pt: &[f64]) -> f64 {
        let mut l = 0.0;
        for u in 0..self.f.len() {
            if u == v || self.f.is_root(u) {
                continue;
            }
            l += self.hinge(cap, &self.caps[u], self.anc[v][u]) + self.hinge(&self.caps[u], cap, self.anc[u][v]);
            if self.lambda > 0.0 {
                let e = stable_distance(pt, &self.pts[u]) / self.scale - self.td[v][u];
                l += self.lambda * e * e * 1e-3;
            }
        }
        l
    }
    /// `moves` single-node perturbations, each kept only if the node's loss drops. Returns the kept count.
    pub fn climb(&mut self, moves: usize, seed: u64) -> usize {
        let movable: Vec<usize> = (0..self.f.len()).filter(|&v| !self.f.is_root(v)).collect();
        let tmax = theta_max(self.k);
        let mut rng = Rng::new(seed);
        let mut accepted = 0;
        for it in 0..moves {
            if it % (moves / 20 + 1) == 0 {
                self.refit();
            }
            let v = movable[rng.below(movable.len())];
            let step = 0.3 * (1.0 - it as f64 / moves as f64).powi(2) + 0.002;
            let mut u: Vec<f64> = self.caps[v].u.iter().map(|x| x + step * (rng.f() * 2.0 - 1.0)).collect();
            let s = u.iter().map(|x| x * x).sum::<f64>().sqrt();
            u.iter_mut().for_each(|x| *x /= s);
            let theta = (self.caps[v].theta + step * (rng.f() * 2.0 - 1.0) * 0.5).clamp(0.02 * tmax, 0.999 * tmax);
            let cand = Cap::from_arc(u, theta);
            let pt = cand.point(self.k);
            if self.node_loss(v, &cand, &pt) < self.node_loss(v, &self.caps[v], &self.pts[v]) {
                self.caps[v] = cand;
                self.pts[v] = pt;
                accepted += 1;
            }
        }
        accepted
    }
}

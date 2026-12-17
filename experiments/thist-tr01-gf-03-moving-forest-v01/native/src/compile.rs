//! Transformation words, the symbolic compiler, and the observer families.
//!
//! A word is a product of primitive generators, read left to right: W = g1 g2 … gk acts on a point as
//! g1(g2(…gk(x))). The observable of a case is d(W1·o, W2·o) = d(o, W1⁻¹W2·o), o the origin.

use crate::frame::{dist_origin, from_poincare, mat_mul, stable_distance, to_poincare, Frame};
use crate::tree::Tree;

#[derive(Clone, Debug, PartialEq)]
pub enum Gen {
    /// Canonical boost B(p), p a Poincaré displacement with |p| < 1.
    Boost { p: Vec<f64> },
    /// Spatial rotation diag(1, R), R row-major m×m orthogonal.
    Rot { m: usize, r: Vec<f64> },
}

impl Gen {
    pub fn dim(&self) -> usize {
        match self {
            Gen::Boost { p } => p.len(),
            Gen::Rot { m, .. } => *m,
        }
    }

    pub fn to_frame(&self) -> Frame {
        match self {
            Gen::Boost { p } => Frame::boost(p).expect("generator in range"),
            Gen::Rot { m, r } => Frame::rotation(r, *m).expect("generator orthogonal"),
        }
    }

    pub fn inverse(&self) -> Gen {
        match self {
            Gen::Boost { p } => Gen::Boost { p: p.iter().map(|x| -x).collect() },
            Gen::Rot { m, r } => {
                let t: Vec<f64> = (0..m * m).map(|k| r[(k % m) * m + k / m]).collect();
                Gen::Rot { m: *m, r: t }
            }
        }
    }

    pub fn is_identity(&self) -> bool {
        match self {
            Gen::Boost { p } => p.iter().all(|x| *x == 0.0),
            Gen::Rot { m, r } => (0..m * m).all(|k| r[k] == if k / m == k % m { 1.0 } else { 0.0 }),
        }
    }
}

/// Inverse of a word: reverse order, invert each generator.
pub fn invert_word(w: &[Gen]) -> Vec<Gen> {
    w.iter().rev().map(Gen::inverse).collect()
}

/// Concatenate words (product order).
pub fn concat(parts: &[&[Gen]]) -> Vec<Gen> {
    parts.iter().flat_map(|p| p.iter().cloned()).collect()
}

/// Sequential FP64: apply each generator's matrix to a vector, rightmost first. No simplification.
pub fn apply_word(w: &[Gen], m: usize) -> Vec<f64> {
    let mut v = vec![0.0; m + 1];
    v[0] = 1.0;
    for g in w.iter().rev() {
        v = g.to_frame().apply(&v);
    }
    v
}

/// Accumulated matrix product FP64 (left to right), then applied to the origin.
pub fn product_word(w: &[Gen], m: usize) -> Vec<f64> {
    let n = m + 1;
    let mut acc = Frame::identity(m).g;
    for g in w {
        acc = mat_mul(&acc, &g.to_frame().g, n);
    }
    let mut o = vec![0.0; n];
    o[0] = 1.0;
    (0..n).map(|i| (0..n).map(|j| acc[i * n + j] * o[j]).sum()).collect()
}

#[derive(Clone, Debug, Default, PartialEq, serde::Serialize)]
pub struct CompileStats {
    pub ops_in: usize,
    pub ops_out: usize,
    pub identity_removed: usize,
    pub boosts_merged: usize,
    pub rotations_merged: usize,
    pub inverse_pairs_cancelled: usize,
}

/// Collinear combination of two boosts: if p and q are parallel, their rapidities add exactly:
/// p ⊕ q = (p + q)/(1 + pq) along the common axis. Returns None when not collinear.
pub fn boost_sum(p: &[f64], q: &[f64]) -> Option<Vec<f64>> {
    // Exact inverse pair, bitwise: the product is the identity, with no tolerance involved.
    if p.iter().zip(q).all(|(a, b)| *a == -*b) {
        return Some(vec![0.0; p.len()]);
    }
    let np = p.iter().map(|x| x * x).sum::<f64>().sqrt();
    let nq = q.iter().map(|x| x * x).sum::<f64>().sqrt();
    if np == 0.0 {
        return Some(q.to_vec());
    }
    if nq == 0.0 {
        return Some(p.to_vec());
    }
    let dot: f64 = p.iter().zip(q).map(|(a, b)| a * b).sum();
    if (dot / (np * nq)).abs() < 1.0 - 1e-15 {
        return None; // not collinear: no rule applies
    }
    // Signed scalars along p̂: a = |p|, b = q·p̂ (negative when antiparallel). Then p ⊕ q = (a+b)/(1+ab) along p̂.
    let a = np;
    let b = dot / np;
    let c = (a + b) / (1.0 + a * b);
    // Representability: a merged velocity at or beyond 1 - 1e-12 cannot be represented in the p-chart in FP64
    // (the rapidity is ~27.6 at the threshold). Refuse the merge; the boosts stay separate and exact in order.
    if !(c.abs() < 1.0 - 1e-12) {
        return None;
    }
    Some(p.iter().map(|x| x / np * c).collect())
}

fn is_identity_rot(m: usize, r: &[f64]) -> bool {
    (0..m * m).all(|k| r[k] == if k / m == k % m { 1.0 } else { 0.0 })
}

/// Symbolic reduction of adjacent generators only. Never reorders, never cancels across intervening operations.
/// Rules: identity removal; collinear boost merging (rapidities add, exact inverse pairs vanish);
/// rotation merging (matrix product, orthogonal); inverse rotation pairs vanish.
pub fn compile(word: &[Gen]) -> (Vec<Gen>, CompileStats) {
    let mut st = CompileStats { ops_in: word.len(), ..Default::default() };
    let mut out: Vec<Gen> = Vec::with_capacity(word.len());
    for g in word {
        if g.is_identity() {
            st.identity_removed += 1;
            continue;
        }
        let mut cur = g.clone();
        loop {
            let Some(last) = out.last().cloned() else { break };
            match (&last, &cur) {
                (Gen::Boost { p: a }, Gen::Boost { p: b }) => match boost_sum(a, b) {
                    Some(s) => {
                        out.pop();
                        let zero = s.iter().all(|x| x.abs() < 1e-300);
                        if zero || s.iter().all(|x| *x == 0.0) {
                            st.inverse_pairs_cancelled += 1;
                            cur = Gen::Boost { p: vec![0.0; a.len()] };
                        } else {
                            st.boosts_merged += 1;
                            cur = Gen::Boost { p: s };
                        }
                        if cur.is_identity() {
                            cur = Gen::Boost { p: vec![0.0; a.len()] };
                            break;
                        }
                        continue;
                    }
                    None => break,
                },
                (Gen::Rot { m, r: a }, Gen::Rot { r: b, .. }) => {
                    let n = *m;
                    let prod = mat_prod_small(a, b, n);
                    out.pop();
                    if is_identity_rot(n, &prod) {
                        st.inverse_pairs_cancelled += 1;
                        cur = Gen::Rot { m: n, r: prod };
                        if cur.is_identity() {
                            break;
                        }
                        continue;
                    }
                    st.rotations_merged += 1;
                    cur = Gen::Rot { m: n, r: prod };
                    continue;
                }
                _ => break,
            }
        }
        if !cur.is_identity() {
            out.push(cur);
        } else {
            st.identity_removed += 1;
        }
    }
    st.ops_out = out.len();
    (out, st)
}

fn mat_prod_small(a: &[f64], b: &[f64], m: usize) -> Vec<f64> {
    let mut c = vec![0.0; m * m];
    for i in 0..m {
        for j in 0..m {
            c[i * m + j] = (0..m).map(|k| a[i * m + k] * b[k * m + j]).sum();
        }
    }
    c
}

// ---------------------------------------------------------------------------------------------------------------
// Tree observers: distance between nodes of a parent-relative scene.

/// A forest of parent-relative edges. `edge[v]` = G(parent(v) ← v); `local[v]` = the node's own point (hyperboloid).
pub struct Scene {
    pub tree: Tree,
    pub m: usize,
    pub edge: Vec<Frame>,
    pub local: Vec<Vec<f64>>,
}

impl Scene {
    pub fn new(tree: Tree, m: usize, edge: Vec<Frame>) -> Self {
        let n = tree.len();
        let mut o = vec![0.0; m + 1];
        o[0] = 1.0;
        Scene { tree, m, edge, local: vec![o; n] }
    }

    /// P_v ℓ_v expressed in the frame of ancestor `anc`: edges applied bottom to top.
    pub fn to_ancestor(&self, v: usize, anc: usize) -> Vec<f64> {
        let mut x = self.local[v].clone();
        for c in self.tree.path_up(v, anc) {
            x = self.edge[c].apply(&x);
        }
        x
    }

    /// Relative observer (O2): w = P_x⁻¹ P_y ℓ_y in x's frame, then d(ℓ_x, w). No global position is materialized.
    pub fn relative_distance(&self, x: usize, y: usize) -> f64 {
        let a = self.tree.lca(x, y);
        let mut w = self.to_ancestor(y, a);
        // P_x⁻¹ = E_{c0}⁻¹ … E_{c_{k-1}}⁻¹: apply the top-most inverse first.
        for c in self.tree.path_up(x, a).into_iter().rev() {
            w = self.edge[c].inverse().apply(&w);
        }
        if self.local[x][1..].iter().all(|v| *v == 0.0) {
            return dist_origin(&w);
        }
        // d(ℓ_x, w) = d(o, T⁻¹ w) with T a boost taking o to ℓ_x.
        let t = Frame::boost(&to_poincare(&self.local[x])).expect("local point inside ball");
        dist_origin(&t.inverse().apply(&w))
    }

    /// Global materialization (O0): absolute Poincaré coordinates from the root, then the Poincaré distance formula.
    pub fn global_poincare_distance(&self, x: usize, y: usize) -> f64 {
        let root = self.tree.root;
        let px = to_poincare(&self.to_ancestor(x, root));
        let py = to_poincare(&self.to_ancestor(y, root));
        let du: f64 = px.iter().zip(&py).map(|(a, b)| (a - b) * (a - b)).sum();
        let nx: f64 = px.iter().map(|v| v * v).sum();
        let ny: f64 = py.iter().map(|v| v * v).sum();
        let den = (1.0 - nx) * (1.0 - ny);
        if !(den > 0.0) {
            return f64::INFINITY;
        }
        2.0 * (du / den).sqrt().asinh()
    }

    /// Global materialization with the stable polar formula (O1), hyperboloid coordinates from the root.
    pub fn global_stable_distance(&self, x: usize, y: usize) -> f64 {
        let root = self.tree.root;
        let gx = self.to_ancestor(x, root);
        let gy = self.to_ancestor(y, root);
        stable_distance(&gx, &gy)
    }

    /// Exact tree distance, the reference for structure (not for geometry).
    pub fn tree_distance(&self, x: usize, y: usize) -> f64 {
        self.tree.distance(x, y)
    }
}

/// Convenience: a Poincaré ball point as hyperboloid vector.
pub fn hyperboloid_of_poincare(p: &[f64]) -> Vec<f64> {
    from_poincare(p)
}

/// Reusable buffers for allocation-free relative observation over many pairs.
pub struct Scratch {
    a: Vec<f64>,
    b: Vec<f64>,
    path: Vec<usize>,
}

impl Scratch {
    pub fn new(m: usize) -> Self {
        Scratch { a: vec![0.0; m + 1], b: vec![0.0; m + 1], path: Vec::with_capacity(256) }
    }
}

impl Scene {
    /// Same observable as `relative_distance`, without heap allocation per pair.
    pub fn relative_distance_into(&self, x: usize, y: usize, s: &mut Scratch) -> f64 {
        let t = &self.tree;
        let a = t.lca(x, y);
        // w = P_y ℓ_y in the ancestor frame, bottom up
        s.a.copy_from_slice(&self.local[y]);
        let mut w = y;
        while w != a {
            self.edge[w].apply_into(&s.a, &mut s.b);
            std::mem::swap(&mut s.a, &mut s.b);
            w = t.parent[w];
        }
        // P_x⁻¹ w, top-most inverse first: collect x's path bottom-up, then apply in reverse
        s.path.clear();
        let mut u = x;
        while u != a {
            s.path.push(u);
            u = t.parent[u];
        }
        for &c in s.path.iter().rev() {
            self.edge[c].apply_inverse_into(&s.a, &mut s.b);
            std::mem::swap(&mut s.a, &mut s.b);
        }
        let lx = &self.local[x];
        if lx[1..].iter().all(|v| *v == 0.0) {
            return crate::frame::norm2(&s.a[1..]).asinh();
        }
        let tt = Frame::boost(&to_poincare(lx)).expect("local point inside ball");
        dist_origin(&tt.inverse().apply(&s.a))
    }
}

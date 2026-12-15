//! The warped forest: a metric tree, homogeneous edge warp W and positive vertex wells.
//! Single-excursion form:  D(p,q) = min( hypot(d(p,q), W theta),
//!                                      min over wells z of F(d(p,z) + d(z,q), w_z, theta) ),  w_z < W.
//! Each term depends on one well only.

use crate::route::homogeneous_cost;

pub const NONE: u32 = u32::MAX;

#[derive(Clone, Debug)]
pub struct Tree {
    pub parent: Vec<u32>,
    pub len: Vec<f64>,
    pub rdist: Vec<f64>,
    pub depth: Vec<u32>,
    /// vertices with every parent before its children
    pub order: Vec<u32>,
    pub tin: Vec<u32>,
    pub tout: Vec<u32>,
    first: Vec<u32>,
    sparse: Vec<Vec<u32>>,
}

impl Tree {
    /// `parent[root] == NONE`. Panics on anything that is not one rooted tree.
    pub fn new(parent: Vec<u32>, len: Vec<f64>) -> Tree {
        let n = parent.len();
        let mut head = vec![NONE; n];
        let mut next = vec![NONE; n];
        let mut root = NONE;
        for v in (0..n).rev() {
            let p = parent[v];
            if p == NONE {
                assert_eq!(root, NONE, "one root");
                root = v as u32;
            } else {
                assert!(len[v] > 0.0 && len[v].is_finite());
                next[v] = head[p as usize];
                head[p as usize] = v as u32;
            }
        }
        let mut order = Vec::with_capacity(n);
        let mut euler = Vec::with_capacity(2 * n);
        let (mut tin, mut tout, mut first) = (vec![0; n], vec![0; n], vec![0; n]);
        let (mut rdist, mut depth) = (vec![0.0; n], vec![0; n]);
        let mut stack = vec![(root, false)];
        let mut clock = 0u32;
        while let Some((v, done)) = stack.pop() {
            let vu = v as usize;
            if done {
                tout[vu] = clock;
                if parent[vu] != NONE {
                    euler.push(parent[vu]);
                }
                continue;
            }
            if parent[vu] != NONE {
                let p = parent[vu] as usize;
                rdist[vu] = rdist[p] + len[vu];
                depth[vu] = depth[p] + 1;
            }
            tin[vu] = clock;
            clock += 1;
            first[vu] = euler.len() as u32;
            euler.push(v);
            order.push(v);
            stack.push((v, true));
            let mut c = head[vu];
            while c != NONE {
                stack.push((c, false));
                c = next[c as usize];
            }
        }
        assert_eq!(order.len(), n, "cycle or forest");
        let mut sparse = vec![euler];
        let mut k = 1;
        while (1 << k) <= sparse[0].len() {
            let prev = &sparse[k - 1];
            let h = 1 << (k - 1);
            let row = (0..=sparse[0].len() - (1 << k))
                .map(|i| {
                    let (a, b) = (prev[i], prev[i + h]);
                    if depth[a as usize] <= depth[b as usize] {
                        a
                    } else {
                        b
                    }
                })
                .collect();
            sparse.push(row);
            k += 1;
        }
        Tree { parent, len, rdist, depth, order, tin, tout, first, sparse }
    }

    pub fn n(&self) -> usize {
        self.parent.len()
    }

    #[inline]
    pub fn lca(&self, a: u32, b: u32) -> u32 {
        let (mut i, mut j) = (self.first[a as usize] as usize, self.first[b as usize] as usize);
        if i > j {
            std::mem::swap(&mut i, &mut j);
        }
        let k = (usize::BITS - 1 - (j - i + 1).leading_zeros()) as usize;
        let (x, y) = (self.sparse[k][i], self.sparse[k][j + 1 - (1 << k)]);
        if self.depth[x as usize] <= self.depth[y as usize] {
            x
        } else {
            y
        }
    }

    #[inline]
    pub fn dist(&self, a: u32, b: u32) -> f64 {
        self.rdist[a as usize] + self.rdist[b as usize] - 2.0 * self.rdist[self.lca(a, b) as usize]
    }

    #[inline]
    pub fn in_subtree(&self, x: u32, r: u32) -> bool {
        self.tin[x as usize] >= self.tin[r as usize] && self.tin[x as usize] < self.tout[r as usize]
    }

    /// New structural generation with subtree r hung under `new_parent`.
    pub fn reattach(&self, r: u32, new_parent: u32, len: f64) -> Tree {
        assert!(!self.in_subtree(new_parent, r), "reattachment would create a cycle");
        let mut parent = self.parent.clone();
        let mut l = self.len.clone();
        parent[r as usize] = new_parent;
        l[r as usize] = len;
        Tree::new(parent, l)
    }
}

/// Pareto front of (length, well cost, well): lengths ascending, costs strictly descending.
pub type Front = Vec<(f64, f64, u32)>;

pub fn prune(mut v: Front) -> Front {
    v.sort_by(|a, b| a.0.total_cmp(&b.0).then(a.1.total_cmp(&b.1)));
    let mut out: Front = Vec::new();
    for (l, m, z) in v {
        if out.last().is_none_or(|&(_, pm, _)| m < pm) {
            out.push((l, m, z));
        }
    }
    out
}

#[derive(Clone, Debug)]
pub struct Field {
    pub w: f64,
    /// vertex well cost; INFINITY where there is none
    pub well: Vec<f64>,
    hubs: Vec<u32>,
    slot: Vec<u32>,
}

impl Field {
    pub fn new(n: usize, w: f64) -> Field {
        Field { w, well: vec![f64::INFINITY; n], hubs: Vec::new(), slot: vec![NONE; n] }
    }
    pub fn set(&mut self, v: u32, m: f64) {
        assert!(m > 0.0);
        let vu = v as usize;
        let active = m < self.w;
        self.well[vu] = if active { m } else { f64::INFINITY };
        let s = self.slot[vu];
        if active && s == NONE {
            self.slot[vu] = self.hubs.len() as u32;
            self.hubs.push(v);
        } else if !active && s != NONE {
            let last = self.hubs.pop().expect("non-empty");
            if last != v {
                self.hubs[s as usize] = last;
                self.slot[last as usize] = s;
            }
            self.slot[vu] = NONE;
        }
    }
    pub fn hubs(&self) -> &[u32] {
        &self.hubs
    }
}

#[inline]
pub fn direct(t: &Tree, f: &Field, p: u32, q: u32, theta: f64) -> f64 {
    t.dist(p, q).hypot(f.w * theta)
}

/// Cost of the itinerary through well z with cost m (INFINITY when z is not a well).
#[inline]
pub fn via(t: &Tree, f: &Field, p: u32, q: u32, z: u32, m: f64, theta: f64) -> f64 {
    if m < f.w {
        homogeneous_cost(t.dist(p, z) + t.dist(z, q), f.w, m, theta)
    } else {
        f64::INFINITY
    }
}

/// Exhaustive minimum over all wells. Returns (distance, witness well or NONE).
pub fn distance(t: &Tree, f: &Field, p: u32, q: u32, theta: f64) -> (f64, u32) {
    let mut best = (direct(t, f, p, q, theta), NONE);
    for &z in f.hubs() {
        let c = via(t, f, p, q, z, f.well[z as usize], theta);
        if c < best.0 {
            best = (c, z);
        }
    }
    best
}

fn shifted(front: &[(f64, f64, u32)], by: f64) -> impl Iterator<Item = (f64, f64, u32)> + '_ {
    front.iter().map(move |&(l, m, z)| (l + by, m, z))
}

/// For every vertex v: the front of (d(p,z) + d(z,v), w_z) over all wells z. Independent of theta.
pub fn fronts_from(t: &Tree, f: &Field, p: u32) -> Vec<Front> {
    let n = t.n();
    let mut up: Vec<Front> = vec![Vec::new(); n];
    for &v in t.order.iter().rev() {
        let vu = v as usize;
        if f.well[vu].is_finite() {
            up[vu].push((t.dist(p, v), f.well[vu], v));
        }
        if up[vu].is_empty() {
            continue;
        }
        let own = prune(std::mem::take(&mut up[vu]));
        let par = t.parent[vu];
        if par != NONE {
            let items: Front = shifted(&own, t.len[vu]).collect();
            up[par as usize].extend(items);
        }
        up[vu] = own;
    }
    let mut full = up;
    for &v in &t.order {
        let vu = v as usize;
        let par = t.parent[vu];
        if par == NONE || full[par as usize].is_empty() {
            continue;
        }
        let mut merged = std::mem::take(&mut full[vu]);
        merged.extend(shifted(&full[par as usize], t.len[vu]));
        full[vu] = prune(merged);
    }
    full
}

#[inline]
pub fn eval_front(front: &[(f64, f64, u32)], direct_value: f64, extra: f64, w: f64, theta: f64) -> f64 {
    front.iter().fold(direct_value, |best, &(l, m, _)| best.min(homogeneous_cost(l + extra, w, m, theta)))
}

/// Exterior seen from the boundary of subtree(r): front of (2 d(r,z), w_z) over wells outside the subtree.
/// For p, q inside: D(p,q) = min(D_internal(p,q), eval_front(portal, B_r(p,q))), B_r = d(p,r) + d(q,r).
pub fn portal_front(t: &Tree, f: &Field, r: u32) -> Front {
    prune(f.hubs().iter().filter(|&&z| !t.in_subtree(z, r)).map(|&z| (2.0 * t.dist(r, z), f.well[z as usize], z)).collect())
}

pub fn internal_distance(t: &Tree, f: &Field, r: u32, p: u32, q: u32, theta: f64) -> f64 {
    f.hubs()
        .iter()
        .filter(|&&z| t.in_subtree(z, r))
        .fold(direct(t, f, p, q, theta), |best, &z| best.min(via(t, f, p, q, z, f.well[z as usize], theta)))
}

/// Seeded random tree: `shape` 0 = uniform recursive, 1 = binary, 2 = caterpillar, 3 = broom (wide).
pub fn random_tree(n: usize, shape: u32, rng: &mut crate::util::Rng) -> Tree {
    let mut parent = vec![NONE; n];
    let mut len = vec![0.0; n];
    let hubs = (n / 50).max(1);
    for v in 1..n {
        parent[v] = match shape {
            0 => rng.below(v) as u32,
            1 => ((v - 1) / 2) as u32,
            2 => (if v % 4 == 0 { v - 4 } else { v - v % 4 }) as u32,
            _ => (if v <= hubs { 0 } else { 1 + rng.below(hubs) }) as u32,
        };
        // quarter-integer lengths keep every path length exact in f64
        len[v] = (1 + rng.below(8)) as f64 * 0.25;
    }
    Tree::new(parent, len)
}

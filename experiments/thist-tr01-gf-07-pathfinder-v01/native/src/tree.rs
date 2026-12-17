//! A rooted tree with positive integer edge weights. Every structural length in Pathfinder is an integer
//! number of weight units, multiplied once by a scale `e` when it meets the warped formula, so every arm sees
//! bit-identical structural lengths and no structural comparison depends on rounding.

pub const NONE: u32 = u32::MAX;

pub struct Tree {
    pub n: usize,
    pub parent: Vec<u32>,
    /// weight of the edge to the parent (0 for the root)
    pub w: Vec<u32>,
    /// weighted depth from the root
    pub depth: Vec<u64>,
    /// undirected adjacency in CSR form: (neighbour, weight)
    pub off: Vec<u32>,
    pub adj: Vec<(u32, u32)>,
    /// preorder position and subtree end: the subtree of v is preorder[tin[v]..tout[v]]
    pub tin: Vec<u32>,
    pub tout: Vec<u32>,
    pub preorder: Vec<u32>,
    first: Vec<u32>,
    sparse: Vec<Vec<u32>>,
    /// endpoints of one diameter; eccentricity(p) = max(d(p,a), d(p,b))
    pub diam_a: u32,
    pub diam_b: u32,
}

impl Tree {
    pub fn new(parent: Vec<u32>, w: Vec<u32>) -> Tree {
        let n = parent.len();
        let root = (0..n).find(|&v| parent[v] == NONE).expect("no root") as u32;
        let mut deg = vec![0u32; n + 1];
        for v in 0..n {
            if parent[v] != NONE {
                assert!(w[v] > 0, "edge weights must be positive");
                deg[v] += 1;
                deg[parent[v] as usize] += 1;
            }
        }
        let mut off = vec![0u32; n + 1];
        for v in 0..n {
            off[v + 1] = off[v] + deg[v];
        }
        let mut fill = off.clone();
        let mut adj = vec![(0u32, 0u32); off[n] as usize];
        for v in 0..n {
            let p = parent[v];
            if p != NONE {
                adj[fill[v] as usize] = (p, w[v]);
                fill[v] += 1;
                adj[fill[p as usize] as usize] = (v as u32, w[v]);
                fill[p as usize] += 1;
            }
        }
        // iterative DFS: preorder, depth, Euler tour
        let mut depth = vec![0u64; n];
        let mut tin = vec![0u32; n];
        let mut tout = vec![0u32; n];
        let mut preorder = Vec::with_capacity(n);
        let mut first = vec![0u32; n];
        let mut euler = Vec::with_capacity(2 * n);
        let mut stack: Vec<(u32, u32)> = vec![(root, off[root as usize])];
        tin[root as usize] = 0;
        preorder.push(root);
        first[root as usize] = 0;
        euler.push(root);
        let mut seen = 0usize;
        while let Some(&mut (v, ref mut it)) = stack.last_mut() {
            let end = off[v as usize + 1];
            let mut pushed = false;
            while *it < end {
                let (u, wu) = adj[*it as usize];
                *it += 1;
                if u != parent[v as usize] {
                    debug_assert_eq!(parent[u as usize], v);
                    depth[u as usize] = depth[v as usize] + wu as u64;
                    tin[u as usize] = preorder.len() as u32;
                    preorder.push(u);
                    first[u as usize] = euler.len() as u32;
                    euler.push(u);
                    stack.push((u, off[u as usize]));
                    pushed = true;
                    break;
                }
            }
            if !pushed {
                stack.pop();
                tout[v as usize] = preorder.len() as u32;
                seen += 1;
                if let Some(&(pv, _)) = stack.last() {
                    euler.push(pv);
                }
            }
        }
        assert_eq!(seen, n, "parent array is not a single tree");
        // sparse table over the Euler tour keyed by weighted depth, which strictly increases along root paths
        let m = euler.len();
        let mut sparse = vec![euler.clone()];
        let mut j = 1;
        while (1 << j) <= m {
            let prev = &sparse[j - 1];
            let half = 1 << (j - 1);
            let row: Vec<u32> = (0..m + 1 - (1 << j))
                .map(|i| {
                    let (a, b) = (prev[i], prev[i + half]);
                    if depth[a as usize] <= depth[b as usize] { a } else { b }
                })
                .collect();
            sparse.push(row);
            j += 1;
        }
        let mut t = Tree { n, parent, w, depth, off, adj, tin, tout, preorder, first, sparse, diam_a: root, diam_b: root };
        let d0 = t.sssp(root);
        let a = (0..n).max_by_key(|&v| (d0[v], std::cmp::Reverse(v))).unwrap() as u32;
        let da = t.sssp(a);
        let b = (0..n).max_by_key(|&v| (da[v], std::cmp::Reverse(v))).unwrap() as u32;
        t.diam_a = a;
        t.diam_b = b;
        t
    }

    pub fn lca(&self, a: u32, b: u32) -> u32 {
        let (mut l, mut r) = (self.first[a as usize] as usize, self.first[b as usize] as usize);
        if l > r {
            std::mem::swap(&mut l, &mut r);
        }
        let k = (usize::BITS - 1 - (r - l + 1).leading_zeros()) as usize;
        let (x, y) = (self.sparse[k][l], self.sparse[k][r + 1 - (1 << k)]);
        if self.depth[x as usize] <= self.depth[y as usize] { x } else { y }
    }

    /// integer structural distance
    pub fn dist(&self, a: u32, b: u32) -> u64 {
        let c = self.lca(a, b);
        self.depth[a as usize] + self.depth[b as usize] - 2 * self.depth[c as usize]
    }

    /// single-source integer distances by one traversal
    pub fn sssp(&self, s: u32) -> Vec<u64> {
        let mut d = vec![u64::MAX; self.n];
        d[s as usize] = 0;
        let mut stack = vec![s];
        while let Some(v) = stack.pop() {
            let dv = d[v as usize];
            for &(u, wu) in &self.adj[self.off[v as usize] as usize..self.off[v as usize + 1] as usize] {
                if d[u as usize] == u64::MAX {
                    d[u as usize] = dv + wu as u64;
                    stack.push(u);
                }
            }
        }
        d
    }

    pub fn eccentricity(&self, p: u32) -> u64 {
        self.dist(p, self.diam_a).max(self.dist(p, self.diam_b))
    }

    pub fn diameter(&self) -> u64 {
        self.dist(self.diam_a, self.diam_b)
    }

    /// Nodes within integer budget `b` of `p`, with their distances, by one pruned traversal.
    /// `visits` counts every node whose distance was computed (including those found to lie outside).
    pub fn ball(&self, p: u32, b: u64, out: &mut Vec<(u32, u64)>, visits: &mut u64) {
        out.clear();
        let mut stack = vec![(p, NONE, 0u64)];
        while let Some((v, from, dv)) = stack.pop() {
            *visits += 1;
            out.push((v, dv));
            for &(u, wu) in &self.adj[self.off[v as usize] as usize..self.off[v as usize + 1] as usize] {
                if u != from {
                    let du = dv + wu as u64;
                    if du <= b {
                        stack.push((u, v, du));
                    } else {
                        *visits += 1;
                    }
                }
            }
        }
    }

    /// Weighted multi-source distance transform: out[x] = min_s (init_s + d(s,x)), O(n).
    /// `init` holds u64::MAX for non-sources.
    pub fn transform(&self, init: &mut [u64]) {
        for &v in self.preorder.iter().rev() {
            let p = self.parent[v as usize];
            if p != NONE {
                let c = init[v as usize].saturating_add(self.w[v as usize] as u64);
                if c < init[p as usize] {
                    init[p as usize] = c;
                }
            }
        }
        for &v in &self.preorder {
            let p = self.parent[v as usize];
            if p != NONE {
                let c = init[p as usize].saturating_add(self.w[v as usize] as u64);
                if c < init[v as usize] {
                    init[v as usize] = c;
                }
            }
        }
    }

    /// d(v, subtree(r)): 0 when v lies in the subtree, otherwise d(v, r)
    pub fn dist_to_subtree(&self, v: u32, r: u32) -> u64 {
        let tv = self.tin[v as usize];
        if self.tin[r as usize] <= tv && tv < self.tout[r as usize] { 0 } else { self.dist(v, r) }
    }
}

/// Heap-numbered complete binary tree with unit edges (Study I/II skeleton).
pub fn binary_tree(n: usize) -> Tree {
    let parent = (0..n).map(|v| if v == 0 { NONE } else { ((v - 1) / 2) as u32 }).collect();
    let w = (0..n).map(|v| if v == 0 { 0 } else { 1 }).collect();
    Tree::new(parent, w)
}

/// Random recursive tree with a depth bias and integer weights in 1..=wmax.
pub fn random_tree(n: usize, wmax: u32, bias: u32, rng: &mut crate::util::Rng) -> Tree {
    let mut parent = vec![NONE; n];
    let mut w = vec![0u32; n];
    for v in 1..n {
        // bias > 0 prefers recent nodes, which makes deeper, more irregular trees
        let lo = if bias > 0 { v.saturating_sub(v / (bias as usize + 1) + 1) } else { 0 };
        parent[v] = (lo + rng.below(v - lo)) as u32;
        w[v] = 1 + rng.below(wmax as usize) as u32;
    }
    Tree::new(parent, w)
}

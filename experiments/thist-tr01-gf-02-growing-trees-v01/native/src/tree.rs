//! Admitted structural trees. Topology comes only from declared edges; nothing here reads content.

use std::collections::BTreeMap;

pub const NONE: usize = usize::MAX;

#[derive(Debug, PartialEq)]
pub enum TreeError {
    Empty,
    DuplicateNode(String),
    UnknownNode(String),
    SelfLoop(String),
    MultipleParents(String),
    Cycle,
    NotSingleRoot(usize),
    BadWeight(String),
}

impl std::fmt::Display for TreeError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}

#[derive(Clone, Debug)]
pub struct Tree {
    pub names: Vec<String>,
    pub parent: Vec<usize>,
    /// Length of the edge to the parent (0 for the root).
    pub weight: Vec<f64>,
    /// Children in canonical structural order (independent of identifiers).
    pub children: Vec<Vec<usize>>,
    pub root: usize,
    /// Nodes in breadth-first order from the root.
    pub order: Vec<usize>,
    pub depth: Vec<usize>,
    /// Weighted distance from the root.
    pub root_dist: Vec<f64>,
    pub leaves: Vec<usize>,
}

impl Tree {
    /// `edges` are (parent, child, weight). Refuses anything that is not one rooted tree.
    pub fn new(nodes: &[String], edges: &[(String, String, f64)]) -> Result<Self, TreeError> {
        if nodes.is_empty() {
            return Err(TreeError::Empty);
        }
        let mut index = BTreeMap::new();
        for (i, n) in nodes.iter().enumerate() {
            if index.insert(n.as_str(), i).is_some() {
                return Err(TreeError::DuplicateNode(n.clone()));
            }
        }
        let n = nodes.len();
        let mut parent = vec![NONE; n];
        let mut weight = vec![0.0; n];
        for (p, c, w) in edges {
            let &pi = index.get(p.as_str()).ok_or_else(|| TreeError::UnknownNode(p.clone()))?;
            let &ci = index.get(c.as_str()).ok_or_else(|| TreeError::UnknownNode(c.clone()))?;
            if pi == ci {
                return Err(TreeError::SelfLoop(c.clone()));
            }
            if parent[ci] != NONE {
                return Err(TreeError::MultipleParents(c.clone()));
            }
            if !(w.is_finite() && *w > 0.0) {
                return Err(TreeError::BadWeight(c.clone()));
            }
            parent[ci] = pi;
            weight[ci] = *w;
        }
        Self::from_parents(nodes.to_vec(), parent, weight)
    }

    pub fn from_parents(names: Vec<String>, parent: Vec<usize>, weight: Vec<f64>) -> Result<Self, TreeError> {
        let n = names.len();
        let roots: Vec<usize> = (0..n).filter(|&i| parent[i] == NONE).collect();
        if roots.len() != 1 {
            return Err(if roots.is_empty() { TreeError::Cycle } else { TreeError::NotSingleRoot(roots.len()) });
        }
        let root = roots[0];
        let mut children = vec![Vec::new(); n];
        for i in 0..n {
            if i != root {
                if !(weight[i].is_finite() && weight[i] > 0.0) {
                    return Err(TreeError::BadWeight(names[i].clone()));
                }
                children[parent[i]].push(i);
            }
        }
        let mut order = vec![root];
        let mut head = 0;
        while head < order.len() {
            let v = order[head];
            head += 1;
            order.extend_from_slice(&children[v]);
        }
        if order.len() != n {
            return Err(TreeError::Cycle);
        }
        // Canonical code per subtree (AHU, with edge lengths): sibling order depends on shape only.
        let mut code_of: BTreeMap<(Vec<(u64, usize)>, u64), usize> = BTreeMap::new();
        let mut code = vec![0usize; n];
        let mut size = vec![1usize; n];
        let mut height = vec![0usize; n];
        let mut leaves = vec![0usize; n];
        for &v in order.iter().rev() {
            if children[v].is_empty() {
                leaves[v] = 1;
            }
            let mut key: Vec<(u64, usize)> = children[v].iter().map(|&c| (weight[c].to_bits(), code[c])).collect();
            key.sort_unstable();
            let next = code_of.len();
            code[v] = *code_of.entry((key, 0)).or_insert(next);
            let p = parent[v];
            if p != NONE {
                size[p] += size[v];
                height[p] = height[p].max(height[v] + 1);
                leaves[p] += leaves[v];
            }
        }
        for list in &mut children {
            list.sort_by(|&a, &b| {
                size[b].cmp(&size[a]).then(height[b].cmp(&height[a])).then(code[a].cmp(&code[b])).then(weight[a].total_cmp(&weight[b]))
            });
        }
        let mut order = vec![root];
        let mut head = 0;
        while head < order.len() {
            let v = order[head];
            head += 1;
            order.extend_from_slice(&children[v]);
        }
        let mut depth = vec![0; n];
        let mut root_dist = vec![0.0; n];
        for &v in &order[1..] {
            depth[v] = depth[parent[v]] + 1;
            root_dist[v] = root_dist[parent[v]] + weight[v];
        }
        Ok(Self { names, parent, weight, children, root, order, depth, root_dist, leaves })
    }

    pub fn len(&self) -> usize {
        self.parent.len()
    }

    pub fn is_empty(&self) -> bool {
        self.parent.is_empty()
    }

    pub fn lca(&self, mut a: usize, mut b: usize) -> usize {
        while self.depth[a] > self.depth[b] {
            a = self.parent[a];
        }
        while self.depth[b] > self.depth[a] {
            b = self.parent[b];
        }
        while a != b {
            a = self.parent[a];
            b = self.parent[b];
        }
        a
    }

    /// Exact weighted tree distance.
    pub fn distance(&self, a: usize, b: usize) -> f64 {
        self.root_dist[a] + self.root_dist[b] - 2.0 * self.root_dist[self.lca(a, b)]
    }

    /// Squared Euclidean distance between path-incidence vectors: sum of weights on the symmetric difference.
    pub fn path_incidence_sq(&self, a: usize, b: usize) -> f64 {
        let edges = |mut v: usize| {
            let mut s = std::collections::BTreeSet::new();
            while self.parent[v] != NONE {
                s.insert(v);
                v = self.parent[v];
            }
            s
        };
        edges(a).symmetric_difference(&edges(b)).map(|&e| self.weight[e]).sum()
    }

    fn named(n: usize, parent: Vec<usize>, weight: Vec<f64>) -> Self {
        Self::from_parents((0..n).map(|i| format!("n{i:06}")).collect(), parent, weight).expect("generator yields a tree")
    }

    /// Complete `b`-ary tree with `depth` levels below the root and unit edges.
    pub fn complete(b: usize, depth: usize) -> Self {
        let mut parent = vec![NONE];
        let mut frontier = vec![0];
        for _ in 0..depth {
            let mut next = Vec::new();
            for &p in &frontier {
                for _ in 0..b {
                    parent.push(p);
                    next.push(parent.len() - 1);
                }
            }
            frontier = next;
        }
        let n = parent.len();
        let mut w = vec![1.0; n];
        w[0] = 0.0;
        Self::named(n, parent, w)
    }

    pub fn chain(n: usize) -> Self {
        let parent = (0..n).map(|i| if i == 0 { NONE } else { i - 1 }).collect();
        let mut w = vec![1.0; n];
        w[0] = 0.0;
        Self::named(n, parent, w)
    }

    pub fn star(leaves: usize) -> Self {
        let parent = (0..=leaves).map(|i| if i == 0 { NONE } else { 0 }).collect();
        let mut w = vec![1.0; leaves + 1];
        w[0] = 0.0;
        Self::named(leaves + 1, parent, w)
    }

    /// A spine of `depth` nodes, each carrying `b - 1` extra leaves: deep and strongly unbalanced.
    pub fn caterpillar(depth: usize, b: usize) -> Self {
        let mut parent = vec![NONE];
        let mut spine = 0;
        for _ in 0..depth {
            for _ in 1..b {
                parent.push(spine);
            }
            parent.push(spine);
            spine = parent.len() - 1;
        }
        let n = parent.len();
        let mut w = vec![1.0; n];
        w[0] = 0.0;
        Self::named(n, parent, w)
    }

    /// Seeded random recursive tree with a degree cap; `hetero` draws edge lengths in [0.5, 1.5].
    pub fn random(n: usize, max_degree: usize, seed: u64, hetero: bool) -> Self {
        let mut s = seed;
        let mut next = move || {
            s = s.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
            (s >> 33) as usize
        };
        let mut parent = vec![NONE];
        let mut deg = vec![0usize];
        let mut w = vec![0.0];
        for i in 1..n {
            let p = loop {
                let c = next() % i;
                if deg[c] < max_degree {
                    break c;
                }
            };
            deg[p] += 1;
            deg.push(0);
            parent.push(p);
            w.push(if hetero { 0.5 + (next() % 1001) as f64 / 1000.0 } else { 1.0 });
        }
        Self::named(n, parent, w)
    }

    /// Same degree structure, node positions permuted: a topology-shuffled control over the same identities.
    pub fn shuffled_positions(&self, seed: u64) -> Vec<usize> {
        let mut perm: Vec<usize> = (0..self.len()).collect();
        let mut s = seed;
        for i in (1..perm.len()).rev() {
            s = s.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
            perm.swap(i, (s >> 33) as usize % (i + 1));
        }
        perm
    }
}

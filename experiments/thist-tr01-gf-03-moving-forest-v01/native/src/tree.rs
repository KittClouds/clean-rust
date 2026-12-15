//! Rooted weighted trees. Construction and canonical sibling order are transcribed from the GF02 predecessor
//! (`experiments/thist-tr01-gf-02-growing-trees-v01/native/src/tree.rs` at commit 6b322297), so that the
//! same directions are assigned to the same children.

use std::collections::BTreeMap;

pub const NONE: usize = usize::MAX;

#[derive(Debug, Clone, PartialEq)]
pub enum TreeError {
    Empty,
    DuplicateNode(String),
    UnknownNode(String),
    SelfLoop(String),
    MultipleParents(String),
    NotSingleRoot(usize),
    Cycle,
    BadWeight(String),
    /// Parent, weight or name arrays have different lengths.
    Shape { names: usize, parents: usize, weights: usize },
    /// A parent index is outside 0..n and is not the root marker.
    ParentOutOfRange { node: usize, parent: usize },
}

#[derive(Debug, Clone)]
pub struct Tree {
    pub names: Vec<String>,
    pub parent: Vec<usize>,
    pub weight: Vec<f64>,
    pub children: Vec<Vec<usize>>,
    pub root: usize,
    pub order: Vec<usize>,
    pub depth: Vec<usize>,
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
        if parent.len() != n || weight.len() != n {
            return Err(TreeError::Shape { names: n, parents: parent.len(), weights: weight.len() });
        }
        if n == 0 {
            return Err(TreeError::Empty);
        }
        for (i, &p) in parent.iter().enumerate() {
            if p != NONE && p >= n {
                return Err(TreeError::ParentOutOfRange { node: i, parent: p });
            }
        }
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
        let mut code_of: BTreeMap<Vec<(u64, usize)>, usize> = BTreeMap::new();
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
            code[v] = *code_of.entry(key).or_insert(next);
            let p = parent[v];
            if p != NONE {
                size[p] += size[v];
                height[p] = height[p].max(height[v] + 1);
                leaves[p] += leaves[v];
            }
        }
        for list in &mut children {
            list.sort_by(|&a, &b| {
                size[b]
                    .cmp(&size[a])
                    .then(height[b].cmp(&height[a]))
                    .then(code[a].cmp(&code[b]))
                    .then(weight[a].total_cmp(&weight[b]))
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

    /// Exact tree distance Σ weights along the unique path.
    pub fn distance(&self, a: usize, b: usize) -> f64 {
        let l = self.lca(a, b);
        self.root_dist[a] + self.root_dist[b] - 2.0 * self.root_dist[l]
    }

    /// Nodes from `v` up to (excluding) `anc`, bottom first.
    pub fn path_up(&self, v: usize, anc: usize) -> Vec<usize> {
        let mut out = Vec::new();
        let mut w = v;
        while w != anc {
            assert!(w != NONE, "ancestor not on path");
            out.push(w);
            w = self.parent[w];
        }
        out
    }

    /// Is `x` in the subtree rooted at `s` (inclusive)?
    pub fn in_subtree(&self, x: usize, s: usize) -> bool {
        let mut w = x;
        loop {
            if w == s {
                return true;
            }
            if w == self.root || w == NONE {
                return false;
            }
            w = self.parent[w];
        }
    }

    /// Nodes of the subtree rooted at `s`, in canonical order.
    pub fn subtree_nodes(&self, s: usize) -> Vec<usize> {
        let mut out = vec![s];
        let mut head = 0;
        while head < out.len() {
            let v = out[head];
            head += 1;
            out.extend_from_slice(&self.children[v]);
        }
        out
    }
}

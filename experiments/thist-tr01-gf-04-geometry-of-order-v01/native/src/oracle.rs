//! OrderAuthorityOracle: exact graph order from admitted parent relations. No coordinate is read here.

pub const NONE: usize = usize::MAX;

#[derive(Debug, Clone, PartialEq)]
pub enum GraphError {
    ParentOutOfRange { node: usize, parent: usize },
    Cycle,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Kin {
    Same,
    /// The first argument is the parent of the second.
    Parent,
    /// The first argument is a strict, non-parent ancestor of the second.
    Ancestor,
    Child,
    Descendant,
    Sibling,
    /// Same top-level branch, neither ancestral nor sibling.
    Cousin,
    /// Lowest common ancestor is a root, or no common ancestor.
    Unrelated,
}

#[derive(Debug, Clone)]
pub struct Forest {
    pub parent: Vec<usize>,
    pub children: Vec<Vec<usize>>,
    pub depth: Vec<usize>,
    pub tin: Vec<usize>,
    pub tout: Vec<usize>,
    /// Preorder rank with children in stored order.
    pub pre: Vec<usize>,
    /// Preorder rank with children (and roots) in reverse order.
    pub pre_rev: Vec<usize>,
}

impl Forest {
    pub fn new(parent: Vec<usize>) -> Result<Self, GraphError> {
        let n = parent.len();
        let mut children = vec![Vec::new(); n];
        let mut roots = Vec::new();
        for (i, &p) in parent.iter().enumerate() {
            if p == NONE {
                roots.push(i);
            } else if p >= n {
                return Err(GraphError::ParentOutOfRange { node: i, parent: p });
            } else {
                children[p].push(i);
            }
        }
        let mut tin = vec![0; n];
        let mut tout = vec![0; n];
        let mut pre = vec![0; n];
        let mut depth = vec![0; n];
        let mut clock = 0usize;
        let mut rank = 0usize;
        let mut seen = 0usize;
        let mut stack: Vec<(usize, bool)> = roots.iter().rev().map(|&r| (r, false)).collect();
        while let Some((v, done)) = stack.pop() {
            clock += 1;
            if done {
                tout[v] = clock;
                continue;
            }
            tin[v] = clock;
            pre[v] = rank;
            rank += 1;
            seen += 1;
            stack.push((v, true));
            for &c in children[v].iter().rev() {
                depth[c] = depth[v] + 1;
                stack.push((c, false));
            }
        }
        if seen != n {
            return Err(GraphError::Cycle);
        }
        let mut pre_rev = vec![0; n];
        let mut rank = 0usize;
        let mut stack: Vec<usize> = roots.clone();
        while let Some(v) = stack.pop() {
            pre_rev[v] = rank;
            rank += 1;
            stack.extend(children[v].iter().copied());
        }
        Ok(Forest { parent, children, depth, tin, tout, pre, pre_rev })
    }

    pub fn len(&self) -> usize {
        self.parent.len()
    }
    pub fn is_empty(&self) -> bool {
        self.parent.is_empty()
    }
    pub fn is_root(&self, v: usize) -> bool {
        self.parent[v] == NONE
    }
    /// Strict ancestry by DFS intervals.
    pub fn is_ancestor(&self, a: usize, b: usize) -> bool {
        self.tin[a] < self.tin[b] && self.tout[b] < self.tout[a]
    }
    /// Independent reference: walk parents of `b`.
    pub fn is_ancestor_walk(&self, a: usize, b: usize) -> bool {
        let mut v = self.parent[b];
        while v != NONE {
            if v == a {
                return true;
            }
            v = self.parent[v];
        }
        false
    }
    pub fn lca(&self, a: usize, b: usize) -> Option<usize> {
        let mut x = a;
        loop {
            if x == b || self.is_ancestor(x, b) {
                return Some(x);
            }
            x = self.parent[x];
            if x == NONE {
                return None;
            }
        }
    }
    pub fn kin(&self, a: usize, b: usize) -> Kin {
        if a == b {
            return Kin::Same;
        }
        if self.is_ancestor(a, b) {
            return if self.parent[b] == a { Kin::Parent } else { Kin::Ancestor };
        }
        if self.is_ancestor(b, a) {
            return if self.parent[a] == b { Kin::Child } else { Kin::Descendant };
        }
        if self.parent[a] != NONE && self.parent[a] == self.parent[b] {
            return Kin::Sibling;
        }
        match self.lca(a, b) {
            Some(l) if !self.is_root(l) => Kin::Cousin,
            _ => Kin::Unrelated,
        }
    }
    pub fn subtree(&self, s: usize) -> Vec<usize> {
        let mut out = vec![s];
        let mut i = 0;
        while i < out.len() {
            let v = out[i];
            out.extend_from_slice(&self.children[v]);
            i += 1;
        }
        out
    }
    /// Unweighted tree distance in edges.
    pub fn tree_dist(&self, a: usize, b: usize) -> usize {
        match self.lca(a, b) {
            Some(l) => self.depth[a] + self.depth[b] - 2 * self.depth[l],
            None => usize::MAX,
        }
    }
}

/// Multiple-parent reference. Closure is exact; tree intervals do not apply to nodes with two parents.
pub struct Dag {
    pub parents: Vec<Vec<usize>>,
    anc: Vec<Vec<u64>>,
}

impl Dag {
    pub fn new(parents: Vec<Vec<usize>>) -> Result<Self, GraphError> {
        let n = parents.len();
        let w = n.div_ceil(64);
        let mut indeg = vec![0usize; n];
        let mut kids = vec![Vec::new(); n];
        for (c, ps) in parents.iter().enumerate() {
            for &p in ps {
                if p >= n {
                    return Err(GraphError::ParentOutOfRange { node: c, parent: p });
                }
                kids[p].push(c);
                indeg[c] += 1;
            }
        }
        let mut queue: Vec<usize> = (0..n).filter(|&v| indeg[v] == 0).collect();
        let mut anc = vec![vec![0u64; w]; n];
        let mut i = 0;
        while i < queue.len() {
            let v = queue[i];
            i += 1;
            for &c in &kids[v] {
                let from = anc[v].clone();
                for (d, s) in anc[c].iter_mut().zip(from) {
                    *d |= s;
                }
                anc[c][v / 64] |= 1 << (v % 64);
                indeg[c] -= 1;
                if indeg[c] == 0 {
                    queue.push(c);
                }
            }
        }
        if queue.len() != n {
            return Err(GraphError::Cycle);
        }
        Ok(Dag { parents, anc })
    }
    pub fn is_ancestor(&self, a: usize, b: usize) -> bool {
        self.anc[b][a / 64] >> (a % 64) & 1 == 1
    }
    pub fn tree_assumption_breaks(&self) -> Vec<usize> {
        (0..self.parents.len()).filter(|&v| self.parents[v].len() > 1).collect()
    }
}

use crate::csr::{CsrEdge, CsrGraph};
use crate::resource::{admit_bytes, checked_bytes, ResourceError, MAX_CANDIDATE_BYTES};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ForestPolicy {
    LowestParentId,
    HighestParentId,
    LowestEdgeWeight,
    HighestEdgeWeight,
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ForestError {
    Cycle,
    CyclicGraph,
    EndpointOutOfRange,
    MultipleParents(usize),
    SelfParent,
    Resource(ResourceError),
    Allocation,
    DistanceOverflow,
}
impl From<ResourceError> for ForestError {
    fn from(v: ResourceError) -> Self {
        Self::Resource(v)
    }
}
#[derive(Clone, Debug)]
pub struct RootedForest {
    parent: Box<[Option<u32>]>,
    edge_weight: Box<[u64]>,
    roots: Box<[u32]>,
    tin: Box<[u32]>,
    tout: Box<[u32]>,
    depth: Box<[u32]>,
    root_of: Box<[u32]>,
    prefix_weight: Box<[u64]>,
    levels: usize,
    up: Box<[u32]>,
}
impl RootedForest {
    pub fn from_parent_edges(node_count: usize, edges: &[CsrEdge]) -> Result<Self, ForestError> {
        let mut parent = vec![None; node_count];
        let mut weights = vec![0u64; node_count];
        for e in edges {
            let p = e.from as usize;
            let c = e.to as usize;
            if p >= node_count || c >= node_count {
                return Err(ForestError::EndpointOutOfRange);
            }
            if p == c {
                return Err(ForestError::SelfParent);
            }
            if parent[c].replace(e.from).is_some() {
                return Err(ForestError::MultipleParents(c));
            }
            weights[c] = e.weight as u64;
        }
        Self::from_parent_weights(parent, weights)
    }
    pub fn from_graph(graph: &CsrGraph, policy: ForestPolicy) -> Result<Self, ForestError> {
        let topo = graph.topological_order().ok_or(ForestError::CyclicGraph)?;
        let n = graph.node_count();
        let mut parent = vec![None; n];
        let mut weights = vec![0u64; n];
        for &v in topo {
            let v = v as usize;
            let best = graph.incoming(v).min_by(|a, b| match policy {
                ForestPolicy::LowestParentId => a.from.cmp(&b.from),
                ForestPolicy::HighestParentId => b.from.cmp(&a.from),
                ForestPolicy::LowestEdgeWeight => a.weight.cmp(&b.weight).then(a.from.cmp(&b.from)),
                ForestPolicy::HighestEdgeWeight => {
                    b.weight.cmp(&a.weight).then(a.from.cmp(&b.from))
                }
            });
            if let Some(e) = best {
                parent[v] = Some(e.from);
                weights[v] = e.weight as u64;
            }
        }
        Self::from_parent_weights(parent, weights)
    }
    fn from_parent_weights(
        parent: Vec<Option<u32>>,
        weights: Vec<u64>,
    ) -> Result<Self, ForestError> {
        let n = parent.len();
        if n > u32::MAX as usize {
            return Err(ForestError::EndpointOutOfRange);
        }
        let levels = if n <= 1 {
            1
        } else {
            usize::BITS as usize - (n - 1).leading_zeros() as usize + 1
        };
        let cells = n.checked_mul(levels).ok_or(ResourceError::SizeOverflow)?;
        admit_bytes(checked_bytes::<u32>(cells)?, MAX_CANDIDATE_BYTES)?;
        let mut first = vec![u32::MAX; n];
        let mut sibling = vec![u32::MAX; n];
        let mut roots = Vec::new();
        for (child, p) in parent.iter().enumerate() {
            if let Some(p) = p {
                let p = *p as usize;
                if p >= n {
                    return Err(ForestError::EndpointOutOfRange);
                }
                sibling[child] = first[p];
                first[p] = child as u32;
            } else {
                roots.push(child as u32)
            }
        }
        let mut tin = vec![0u32; n];
        let mut tout = vec![0u32; n];
        let mut depth = vec![0u32; n];
        let mut root_of = vec![0u32; n];
        let mut prefix = vec![0u64; n];
        let mut up = vec![0u32; cells];
        let mut timer = 0u32;
        for &root in &roots {
            root_of[root as usize] = root;
            tin[root as usize] = timer;
            timer += 1;
            up[root as usize] = root;
            let mut stack = vec![(root, first[root as usize])];
            while let Some((node, next)) = stack.last_mut() {
                if *next != u32::MAX {
                    let child = *next as usize;
                    *next = sibling[child];
                    let p = *node as usize;
                    depth[child] = depth[p]
                        .checked_add(1)
                        .ok_or(ForestError::DistanceOverflow)?;
                    root_of[child] = root;
                    prefix[child] = prefix[p]
                        .checked_add(weights[child])
                        .ok_or(ForestError::DistanceOverflow)?;
                    up[child] = p as u32;
                    tin[child] = timer;
                    timer += 1;
                    stack.push((child as u32, first[child]));
                } else {
                    tout[*node as usize] = timer;
                    stack.pop();
                }
            }
        }
        if timer as usize != n {
            return Err(ForestError::Cycle);
        }
        for level in 1..levels {
            let base = level * n;
            let prev = (level - 1) * n;
            for v in 0..n {
                up[base + v] = up[prev + up[prev + v] as usize];
            }
        }
        Ok(Self {
            parent: parent.into_boxed_slice(),
            edge_weight: weights.into_boxed_slice(),
            roots: roots.into_boxed_slice(),
            tin: tin.into_boxed_slice(),
            tout: tout.into_boxed_slice(),
            depth: depth.into_boxed_slice(),
            root_of: root_of.into_boxed_slice(),
            prefix_weight: prefix.into_boxed_slice(),
            levels,
            up: up.into_boxed_slice(),
        })
    }
    pub fn node_count(&self) -> usize {
        self.parent.len()
    }
    pub fn roots(&self) -> &[u32] {
        &self.roots
    }
    pub fn component_root(&self, node: usize) -> Option<u32> {
        self.root_of.get(node).copied()
    }
    pub fn depth(&self, node: usize) -> Option<u32> {
        self.depth.get(node).copied()
    }
    pub fn parent(&self, node: usize) -> Option<usize> {
        self.parent.get(node).copied().flatten().map(|x| x as usize)
    }
    pub fn is_ancestor(&self, a: usize, d: usize) -> bool {
        a < self.node_count()
            && d < self.node_count()
            && self.root_of[a] == self.root_of[d]
            && self.tin[a] <= self.tin[d]
            && self.tout[d] <= self.tout[a]
    }
    pub fn is_ancestor_polynomial(&self, ancestor: usize, descendant: usize) -> bool {
        if ancestor >= self.node_count()
            || descendant >= self.node_count()
            || self.root_of[ancestor] != self.root_of[descendant]
        {
            return false;
        }
        let l = self.tin[ancestor] as i128;
        let r = self.tout[ancestor] as i128 - 1;
        let t = self.tin[descendant] as i128;
        let z = 2 * t;
        (z - (2 * l - 1)) * ((2 * r + 1) - z) > 0
    }
    pub fn interval(&self, node: usize) -> Option<(u32, u32)> {
        (node < self.node_count()).then(|| (self.tin[node], self.tout[node]))
    }
    pub fn lca(&self, mut a: usize, b: usize) -> Option<usize> {
        if a >= self.node_count() || b >= self.node_count() || self.root_of[a] != self.root_of[b] {
            return None;
        }
        if self.is_ancestor(a, b) {
            return Some(a);
        }
        if self.is_ancestor(b, a) {
            return Some(b);
        }
        for k in (0..self.levels).rev() {
            let p = self.up[k * self.node_count() + a] as usize;
            if !self.is_ancestor(p, b) {
                a = p;
            }
        }
        self.parent[a].map(|x| x as usize)
    }
    pub fn weighted_distance(&self, a: usize, b: usize) -> Option<u64> {
        let c = self.lca(a, b)?;
        self.prefix_weight[a]
            .checked_add(self.prefix_weight[b])?
            .checked_sub(self.prefix_weight[c].checked_mul(2)?)
    }
    pub fn edge_weight(&self, node: usize) -> Option<u64> {
        self.edge_weight.get(node).copied()
    }
    pub fn preorder(&self) -> &[u32] {
        &self.tin
    }
    pub fn is_selected_edge(&self, e: &CsrEdge) -> bool {
        self.parent.get(e.to as usize).copied().flatten() == Some(e.from)
    }
    pub fn estimated_bytes(&self) -> usize {
        self.parent.len()
            * (std::mem::size_of::<Option<u32>>()
                + std::mem::size_of::<u64>() * 2
                + std::mem::size_of::<u32>() * 4)
            + self.up.len() * 4
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn binary_lca_matches_parent_walk_for_forest() {
        let es = [
            CsrEdge {
                from: 0,
                to: 1,
                relation: 1,
                weight: 2,
                source_id: 1,
            },
            CsrEdge {
                from: 0,
                to: 2,
                relation: 1,
                weight: 3,
                source_id: 2,
            },
            CsrEdge {
                from: 1,
                to: 3,
                relation: 1,
                weight: 5,
                source_id: 3,
            },
            CsrEdge {
                from: 1,
                to: 4,
                relation: 1,
                weight: 7,
                source_id: 4,
            },
            CsrEdge {
                from: 5,
                to: 6,
                relation: 1,
                weight: 11,
                source_id: 5,
            },
        ];
        let f = RootedForest::from_parent_edges(7, &es).unwrap();
        assert_eq!(f.lca(3, 4), Some(1));
        assert_eq!(f.lca(3, 6), None);
        assert_eq!(f.weighted_distance(3, 4), Some(12));
        assert!(f.is_ancestor(0, 4));
        assert!(!f.is_ancestor(2, 4));
    }
}

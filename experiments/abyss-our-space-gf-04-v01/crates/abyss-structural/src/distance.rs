use crate::forest::RootedForest;
use crate::resource::{admit_bytes, checked_bytes, ResourceError, MAX_CANDIDATE_BYTES};

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum WeightedDistanceError {
    Resource(ResourceError),
    Allocation,
}
impl From<ResourceError> for WeightedDistanceError {
    fn from(v: ResourceError) -> Self {
        Self::Resource(v)
    }
}
#[derive(Clone, Debug)]
pub struct LcaIndex {
    forest: RootedForest,
}
impl LcaIndex {
    pub fn new(forest: RootedForest) -> Self {
        Self { forest }
    }
    pub fn lca(&self, a: usize, b: usize) -> Option<usize> {
        self.forest.lca(a, b)
    }
    pub fn distance(&self, a: usize, b: usize) -> Option<u64> {
        self.forest.weighted_distance(a, b)
    }
    pub fn storage_bytes(&self) -> usize {
        self.forest.estimated_bytes()
    }
}
/// Root-path edge incidence rows. Within one forest component, L1 on the
/// symmetric difference is the exact weighted tree path metric. Cross-component
/// distance is undefined; zero-weight edges yield a component-wise pseudometric.
#[derive(Clone, Debug)]
pub struct SparseIncidence {
    offsets: Box<[u32]>,
    edge_ids: Box<[u32]>,
    edge_weights: Box<[u64]>,
    component_roots: Box<[u32]>,
    nodes: usize,
}
impl SparseIncidence {
    pub fn build(forest: &RootedForest) -> Result<Self, WeightedDistanceError> {
        let n = forest.node_count();
        let mut total = 0usize;
        for v in 0..n {
            total = total
                .checked_add(forest.depth(v).unwrap_or(0) as usize)
                .ok_or(ResourceError::SizeOverflow)?;
        }
        let offset_and_component_bytes =
            checked_bytes::<u32>(n.checked_add(1).ok_or(ResourceError::SizeOverflow)?)?
                .checked_add(checked_bytes::<u32>(n)?)
                .ok_or(ResourceError::SizeOverflow)?;
        let bytes = offset_and_component_bytes
            .checked_add(checked_bytes::<u32>(total)?)
            .and_then(|x| x.checked_add(checked_bytes::<u64>(total).ok()?))
            .ok_or(ResourceError::SizeOverflow)?;
        admit_bytes(bytes, MAX_CANDIDATE_BYTES)?;
        let mut offsets = Vec::new();
        offsets
            .try_reserve_exact(n + 1)
            .map_err(|_| WeightedDistanceError::Allocation)?;
        offsets.push(0);
        let mut ids = Vec::new();
        let mut weights = Vec::new();
        let mut component_roots = Vec::new();
        component_roots
            .try_reserve_exact(n)
            .map_err(|_| WeightedDistanceError::Allocation)?;
        ids.try_reserve_exact(total)
            .map_err(|_| WeightedDistanceError::Allocation)?;
        weights
            .try_reserve_exact(total)
            .map_err(|_| WeightedDistanceError::Allocation)?;
        for v in 0..n {
            component_roots.push(
                forest
                    .component_root(v)
                    .ok_or(ResourceError::SizeOverflow)?,
            );
            let mut path = Vec::new();
            let mut x = v;
            while let Some(p) = forest.parent(x) {
                path.push(x as u32);
                x = p;
            }
            path.sort_unstable();
            for id in path {
                ids.push(id);
                weights.push(forest.edge_weight(id as usize).unwrap_or(0));
            }
            offsets.push(ids.len() as u32);
        }
        Ok(Self {
            offsets: offsets.into_boxed_slice(),
            edge_ids: ids.into_boxed_slice(),
            edge_weights: weights.into_boxed_slice(),
            component_roots: component_roots.into_boxed_slice(),
            nodes: n,
        })
    }
    pub fn weighted_l1(&self, a: usize, b: usize) -> Option<u64> {
        if a >= self.nodes || b >= self.nodes || self.component_roots[a] != self.component_roots[b]
        {
            return None;
        }
        let (mut i, mut j) = (self.offsets[a] as usize, self.offsets[b] as usize);
        let (ie, je) = (self.offsets[a + 1] as usize, self.offsets[b + 1] as usize);
        let mut sum = 0u64;
        while i < ie || j < je {
            if j == je || (i < ie && self.edge_ids[i] < self.edge_ids[j]) {
                sum = sum.checked_add(self.edge_weights[i])?;
                i += 1
            } else if i == ie || self.edge_ids[j] < self.edge_ids[i] {
                sum = sum.checked_add(self.edge_weights[j])?;
                j += 1
            } else {
                i += 1;
                j += 1;
            }
        }
        Some(sum)
    }
    /// Squared L2 over sqrt(weight)-scaled edge coordinates. This is a distinct
    /// structural score, not the tree path metric; floating-point rounding applies.
    pub fn weighted_l2_squared(&self, a: usize, b: usize) -> Option<f64> {
        if a >= self.nodes || b >= self.nodes || self.component_roots[a] != self.component_roots[b]
        {
            return None;
        }
        let (mut i, mut j) = (self.offsets[a] as usize, self.offsets[b] as usize);
        let (ie, je) = (self.offsets[a + 1] as usize, self.offsets[b + 1] as usize);
        let mut sum = 0.0;
        while i < ie || j < je {
            if j == je || (i < ie && self.edge_ids[i] < self.edge_ids[j]) {
                sum += self.edge_weights[i] as f64;
                i += 1
            } else if i == ie || self.edge_ids[j] < self.edge_ids[i] {
                sum += self.edge_weights[j] as f64;
                j += 1
            } else {
                i += 1;
                j += 1;
            }
        }
        Some(sum)
    }
    pub fn storage_bytes(&self) -> usize {
        self.offsets.len() * 4
            + self.edge_ids.len() * 4
            + self.edge_weights.len() * 8
            + self.component_roots.len() * 4
    }
    pub fn incidence_nnz(&self) -> usize {
        self.edge_ids.len()
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    use crate::csr::CsrEdge;
    use crate::forest::RootedForest;
    #[test]
    fn sparse_l1_matches_lca_and_zero_weights_are_pseudometric() {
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
                weight: 0,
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
                from: 2,
                to: 4,
                relation: 1,
                weight: 7,
                source_id: 4,
            },
        ];
        let f = RootedForest::from_parent_edges(5, &es).unwrap();
        let ix = SparseIncidence::build(&f).unwrap();
        for a in 0..5 {
            for b in 0..5 {
                assert_eq!(ix.weighted_l1(a, b), f.weighted_distance(a, b));
            }
        }
        assert_eq!(ix.weighted_l1(0, 2), Some(0));
    }

    #[test]
    fn cross_component_distance_is_undefined() {
        let es = [CsrEdge {
            from: 0,
            to: 1,
            relation: 1,
            weight: 3,
            source_id: 1,
        }];
        let forest = RootedForest::from_parent_edges(3, &es).unwrap();
        let ix = SparseIncidence::build(&forest).unwrap();
        assert_eq!(ix.weighted_l1(0, 2), None);
        assert_eq!(ix.weighted_l2_squared(0, 2), None);
        assert_eq!(ix.weighted_l1(0, 1), Some(3));
        assert_eq!(ix.weighted_l2_squared(0, 1), Some(3.0));
    }
}

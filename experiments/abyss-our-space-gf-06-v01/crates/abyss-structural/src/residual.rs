use crate::csr::CsrGraph;
use crate::forest::RootedForest;
use crate::resource::{admit_bytes, checked_bytes, ResourceError, MAX_CANDIDATE_BYTES};
use crate::simd::{any_and, or_assign};
use hashbrown::HashMap;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ResidualKind {
    EdgeIndexed,
    HeadGrouped,
    TailGrouped,
    Asymmetric,
}
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct ResidualStats {
    pub residual_edges: usize,
    pub redundant_edges: usize,
    pub unique_tails: usize,
    pub unique_heads: usize,
    pub signature_groups: usize,
    pub signature_words: usize,
    pub storage_bytes: usize,
    pub max_forward_cardinality: usize,
    pub max_backward_cardinality: usize,
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ResidualError {
    CyclicGraph,
    Resource(ResourceError),
    Allocation,
    InconsistentForest,
}
impl From<ResourceError> for ResidualError {
    fn from(v: ResourceError) -> Self {
        Self::Resource(v)
    }
}
#[derive(Clone, Debug)]
pub struct ResidualIndex {
    kind: ResidualKind,
    nodes: usize,
    groups: usize,
    words: usize,
    forward: Box<[u64]>,
    backward: Option<Box<[u64]>>,
    backward_sparse: Option<Box<[Box<[u32]>]>>,
    forest: RootedForest,
    stats: ResidualStats,
}
fn merge_rows(storage: &mut [u64], dst_row: usize, src_row: usize, words: usize) {
    if words == 0 || dst_row == src_row {
        return;
    }
    let dst = dst_row * words;
    let src = src_row * words;
    if dst < src {
        let (left, right) = storage.split_at_mut(src);
        or_assign(&mut left[dst..dst + words], &right[..words]);
    } else {
        let (left, right) = storage.split_at_mut(dst);
        or_assign(&mut right[..words], &left[src..src + words]);
    }
}
impl ResidualIndex {
    pub fn build(
        graph: &CsrGraph,
        forest: RootedForest,
        kind: ResidualKind,
    ) -> Result<Self, ResidualError> {
        let topo = graph
            .topological_order()
            .ok_or(ResidualError::CyclicGraph)?;
        let n = graph.node_count();
        if forest.node_count() != n {
            return Err(ResidualError::InconsistentForest);
        }
        let mut residual = Vec::new();
        let mut redundant = 0usize;
        for e in graph.edges() {
            if forest.is_selected_edge(e) {
                continue;
            }
            if forest.is_ancestor(e.from as usize, e.to as usize) {
                redundant += 1
            } else {
                residual.push(*e)
            }
        }
        let mut tails: Vec<u32> = residual.iter().map(|e| e.from).collect();
        tails.sort_unstable();
        tails.dedup();
        let mut heads: Vec<u32> = residual.iter().map(|e| e.to).collect();
        heads.sort_unstable();
        heads.dedup();
        let head_index: HashMap<u32, usize> =
            heads.iter().enumerate().map(|(i, &v)| (v, i)).collect();
        let tail_index: HashMap<u32, usize> =
            tails.iter().enumerate().map(|(i, &v)| (v, i)).collect();
        let keys: Vec<u32> = match kind {
            ResidualKind::EdgeIndexed | ResidualKind::Asymmetric => {
                (0..residual.len() as u32).collect()
            }
            ResidualKind::HeadGrouped => heads.clone(),
            ResidualKind::TailGrouped => tails.clone(),
        };
        let groups = keys.len();
        let words = groups.div_ceil(64);
        let cells = n.checked_mul(words).ok_or(ResourceError::SizeOverflow)?;
        let one = checked_bytes::<u64>(cells)?;
        let both = one.checked_mul(2).ok_or(ResourceError::SizeOverflow)?;
        admit_bytes(
            both.checked_add(forest.estimated_bytes())
                .ok_or(ResourceError::SizeOverflow)?,
            MAX_CANDIDATE_BYTES,
        )?;
        let mut f = Vec::new();
        let mut b = Vec::new();
        f.try_reserve_exact(cells)
            .map_err(|_| ResidualError::Allocation)?;
        b.try_reserve_exact(cells)
            .map_err(|_| ResidualError::Allocation)?;
        f.resize(cells, 0);
        b.resize(cells, 0);
        for (i, e) in residual.iter().enumerate() {
            let k = match kind {
                ResidualKind::EdgeIndexed | ResidualKind::Asymmetric => i,
                ResidualKind::HeadGrouped => *head_index.get(&e.to).expect("head index"),
                ResidualKind::TailGrouped => *tail_index.get(&e.from).expect("tail index"),
            };
            f[e.from as usize * words + k / 64] |= 1u64 << (k % 64);
            b[e.to as usize * words + k / 64] |= 1u64 << (k % 64);
        }
        for &u32 in topo.iter().rev() {
            let u = u32 as usize;
            for e in graph.outgoing(u) {
                merge_rows(&mut f, u, e.to as usize, words);
            }
        }
        for &u32 in topo {
            let u = u32 as usize;
            for e in graph.outgoing(u) {
                merge_rows(&mut b, e.to as usize, u, words);
            }
        }
        let mut max_f = 0usize;
        let mut max_b = 0usize;
        if words > 0 {
            for row in f.chunks(words) {
                max_f = max_f.max(row.iter().map(|w| w.count_ones() as usize).sum());
            }
            for row in b.chunks(words) {
                max_b = max_b.max(row.iter().map(|w| w.count_ones() as usize).sum());
            }
        }
        let backward_sparse = if kind == ResidualKind::Asymmetric {
            let mut rows = Vec::new();
            rows.try_reserve_exact(n)
                .map_err(|_| ResidualError::Allocation)?;
            let mut total = 0usize;
            for row in b.chunks(words.max(1)).take(n) {
                let mut ids = Vec::new();
                if words > 0 {
                    for (wi, &word) in row.iter().enumerate() {
                        let mut bits = word;
                        while bits != 0 {
                            let bit = bits.trailing_zeros() as usize;
                            let id = wi * 64 + bit;
                            if id < groups {
                                ids.push(id as u32)
                            }
                            bits &= bits - 1;
                        }
                    }
                }
                total = total
                    .checked_add(ids.len())
                    .ok_or(ResourceError::SizeOverflow)?;
                let sparse_bytes = checked_bytes::<u32>(total)?
                    .checked_add(n * std::mem::size_of::<Box<[u32]>>())
                    .ok_or(ResourceError::SizeOverflow)?;
                admit_bytes(
                    both.checked_add(sparse_bytes)
                        .ok_or(ResourceError::SizeOverflow)?,
                    MAX_CANDIDATE_BYTES,
                )?;
                rows.push(ids.into_boxed_slice());
            }
            while rows.len() < n {
                rows.push(Box::new([]));
            }
            Some(rows.into_boxed_slice())
        } else {
            None
        };
        let backward = if backward_sparse.is_some() {
            None
        } else {
            Some(b.into_boxed_slice())
        };
        let group_bytes = checked_bytes::<u32>(groups)?;
        let sparse_bytes = backward_sparse.as_ref().map_or(one, |rows| {
            rows.iter().map(|r| r.len() * 4).sum::<usize>() + n * std::mem::size_of::<Box<[u32]>>()
        });
        let storage = one + sparse_bytes + group_bytes + forest.estimated_bytes();
        let stats = ResidualStats {
            residual_edges: residual.len(),
            redundant_edges: redundant,
            unique_tails: tails.len(),
            unique_heads: heads.len(),
            signature_groups: groups,
            signature_words: words,
            storage_bytes: storage,
            max_forward_cardinality: max_f,
            max_backward_cardinality: max_b,
        };
        Ok(Self {
            kind,
            nodes: n,
            groups,
            words,
            forward: f.into_boxed_slice(),
            backward,
            backward_sparse,
            forest,
            stats,
        })
    }
    pub fn contains(&self, source: usize, target: usize) -> bool {
        if source >= self.nodes || target >= self.nodes {
            return false;
        }
        if self.forest.is_ancestor(source, target) {
            return true;
        }
        if self.groups == 0 {
            return false;
        }
        let fr = &self.forward[source * self.words..(source + 1) * self.words];
        if let Some(back) = &self.backward {
            return any_and(fr, &back[target * self.words..(target + 1) * self.words]);
        }
        self.backward_sparse.as_ref().is_some_and(|rows| {
            rows[target]
                .iter()
                .any(|&id| fr[id as usize / 64] & (1u64 << (id % 64)) != 0)
        })
    }
    pub fn kind(&self) -> ResidualKind {
        self.kind
    }
    pub fn stats(&self) -> ResidualStats {
        self.stats
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    use crate::csr::{AdmittedScope, CsrEdge, RelationComposition};
    use crate::forest::ForestPolicy;
    #[test]
    fn every_signature_variant_matches_bfs_on_multiresidual_dag() {
        let pairs = [
            (0, 1),
            (0, 2),
            (1, 3),
            (2, 3),
            (3, 4),
            (1, 5),
            (5, 6),
            (2, 6),
        ];
        let es: Vec<_> = pairs
            .iter()
            .enumerate()
            .map(|(i, &(from, to))| CsrEdge {
                from,
                to,
                relation: 1,
                weight: 1,
                source_id: i as u32 + 1,
            })
            .collect();
        let g = CsrGraph::new(7, &es, &AdmittedScope::new(RelationComposition::single(1))).unwrap();
        for kind in [
            ResidualKind::EdgeIndexed,
            ResidualKind::HeadGrouped,
            ResidualKind::TailGrouped,
            ResidualKind::Asymmetric,
        ] {
            let f = RootedForest::from_graph(&g, ForestPolicy::LowestParentId).unwrap();
            let ix = ResidualIndex::build(&g, f, kind).unwrap();
            for a in 0..7 {
                for b in 0..7 {
                    assert_eq!(
                        ix.contains(a, b),
                        g.reachable(a, b, true),
                        "{kind:?} {a}->{b}"
                    );
                }
            }
        }
    }
}

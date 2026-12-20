use crate::csr::CsrGraph;
use crate::resource::{admit_bytes, checked_bytes, ResourceError, MAX_CANDIDATE_BYTES};

const MAX_CHAIN_WORK: u64 = 100_000_000;
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct ChainStats {
    pub chain_count: usize,
    pub max_chain_len: usize,
    pub mean_chain_len_milli: u64,
    pub storage_bytes: usize,
    pub work_units: u64,
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ChainError {
    CyclicGraph,
    Resource(ResourceError),
    Allocation,
    WorkBudgetExceeded { requested: u64, limit: u64 },
}
impl From<ResourceError> for ChainError {
    fn from(v: ResourceError) -> Self {
        Self::Resource(v)
    }
}
#[derive(Clone, Debug)]
pub struct ChainSuffixIndex {
    chain_of: Box<[u32]>,
    position: Box<[u32]>,
    suffix: Box<[u32]>,
    chain_count: usize,
    stats: ChainStats,
}
impl ChainSuffixIndex {
    pub fn build(graph: &CsrGraph) -> Result<Self, ChainError> {
        let topo = graph.topological_order().ok_or(ChainError::CyclicGraph)?;
        let n = graph.node_count();
        let mut order = topo.to_vec();
        let mut pos = vec![0u32; n];
        for (i, &v) in order.iter().enumerate() {
            pos[v as usize] = i as u32;
        }
        // Deterministic greedy path cover: consume the earliest still-unclaimed successor.
        let mut succ = vec![u32::MAX; n];
        let mut pred = vec![u32::MAX; n];
        for &u32 in &order {
            let u = u32 as usize;
            let mut best = None;
            for e in graph.outgoing(u) {
                let v = e.to as usize;
                if pred[v] == u32::MAX {
                    let key = (pos[v], v);
                    if match best {
                        None => true,
                        Some(b) => key < b,
                    } {
                        best = Some(key);
                    }
                }
            }
            if let Some((_, v)) = best {
                succ[u] = v as u32;
                pred[v] = u as u32;
            }
        }
        let mut chain_of = vec![u32::MAX; n];
        let mut chain_count = 0u32;
        let mut lengths = Vec::new();
        for (start, &predecessor) in pred.iter().enumerate() {
            if predecessor != u32::MAX {
                continue;
            }
            let mut at = start;
            let mut p = 0u32;
            loop {
                chain_of[at] = chain_count;
                pos[at] = p;
                p += 1;
                if succ[at] == u32::MAX {
                    break;
                }
                at = succ[at] as usize;
            }
            lengths.push(p as usize);
            chain_count += 1;
        }
        if chain_of.contains(&u32::MAX) {
            return Err(ChainError::CyclicGraph);
        }
        let k = chain_count as usize;
        let cells = n.checked_mul(k).ok_or(ResourceError::SizeOverflow)?;
        let storage = checked_bytes::<u32>(cells)?;
        admit_bytes(storage, MAX_CANDIDATE_BYTES)?;
        let work = (n as u64)
            .saturating_mul(k as u64)
            .saturating_add((graph.edge_count() as u64).saturating_mul(k as u64));
        if work > MAX_CHAIN_WORK {
            return Err(ChainError::WorkBudgetExceeded {
                requested: work,
                limit: MAX_CHAIN_WORK,
            });
        }
        let mut suffix = vec![u32::MAX; cells];
        for &u32 in topo.iter().rev() {
            let u = u32 as usize;
            let row = u * k;
            let c = chain_of[u] as usize;
            suffix[row + c] = pos[u];
            for e in graph.outgoing(u) {
                let v = e.to as usize;
                let vr = v * k;
                for chain in 0..k {
                    suffix[row + chain] = suffix[row + chain].min(suffix[vr + chain]);
                }
            }
        }
        let max_chain_len = lengths.iter().copied().max().unwrap_or(0);
        let stats = ChainStats {
            chain_count: k,
            max_chain_len,
            mean_chain_len_milli: if k == 0 {
                0
            } else {
                (n as u64 * 1000) / (k as u64)
            },
            storage_bytes: storage + 2 * n * 4,
            work_units: work,
        };
        order.shrink_to_fit();
        Ok(Self {
            chain_of: chain_of.into_boxed_slice(),
            position: pos.into_boxed_slice(),
            suffix: suffix.into_boxed_slice(),
            chain_count: k,
            stats,
        })
    }
    pub fn contains(&self, source: usize, target: usize) -> bool {
        if source >= self.chain_of.len() || target >= self.chain_of.len() {
            return false;
        }
        let c = self.chain_of[target] as usize;
        self.suffix[source * self.chain_count + c] <= self.position[target]
    }
    pub fn enumerate(&self, source: usize) -> Option<Vec<u32>> {
        if source >= self.chain_of.len() {
            return None;
        }
        Some(
            (0..self.chain_of.len())
                .filter(|&v| self.contains(source, v))
                .map(|v| v as u32)
                .collect(),
        )
    }
    pub fn stats(&self) -> ChainStats {
        self.stats
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    use crate::csr::{AdmittedScope, CsrEdge, RelationComposition};
    #[test]
    fn suffix_matches_bfs_on_branching_dag() {
        let es = [(0, 1), (0, 2), (1, 3), (2, 3), (3, 4), (1, 5)].map(|(from, to)| CsrEdge {
            from,
            to,
            relation: 1,
            weight: 1,
            source_id: from * 10 + to,
        });
        let g = CsrGraph::new(6, &es, &AdmittedScope::new(RelationComposition::single(1))).unwrap();
        let ix = ChainSuffixIndex::build(&g).unwrap();
        for a in 0..6 {
            for b in 0..6 {
                assert_eq!(ix.contains(a, b), g.reachable(a, b, true), "{a}->{b}");
            }
        }
    }
}

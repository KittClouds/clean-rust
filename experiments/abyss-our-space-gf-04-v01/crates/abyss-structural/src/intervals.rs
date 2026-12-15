use crate::csr::CsrGraph;
use crate::resource::{admit_bytes, checked_bytes, ResourceError, MAX_CANDIDATE_BYTES};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct IntervalRun {
    pub start: u32,
    pub end_exclusive: u32,
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum IntervalError {
    CyclicGraph,
    Resource(ResourceError),
    Allocation,
    WorkBudgetExceeded,
}
impl From<ResourceError> for IntervalError {
    fn from(v: ResourceError) -> Self {
        Self::Resource(v)
    }
}
const MAX_INTERVAL_WORK: u64 = 100_000_000;

#[derive(Clone, Debug)]
pub struct IntervalIndex {
    order: Box<[u32]>,
    position: Box<[u32]>,
    rows: Box<[Box<[IntervalRun]>]>,
    runs: usize,
    max_runs: usize,
    work_units: u64,
}
impl IntervalIndex {
    pub fn build(graph: &CsrGraph) -> Result<Self, IntervalError> {
        let topo = graph
            .topological_order()
            .ok_or(IntervalError::CyclicGraph)?;
        let n = graph.node_count();
        let mut order = topo.to_vec();
        let mut position = vec![0u32; n];
        for (i, &v) in order.iter().enumerate() {
            position[v as usize] = i as u32;
        }
        let mut rows: Vec<Box<[IntervalRun]>> = vec![Box::new([]); n];
        let mut runs = 0usize;
        let mut max_runs = 0usize;
        let mut work = 0u64;
        for &u32 in topo.iter().rev() {
            let u = u32 as usize;
            let mut count = 1usize;
            for e in graph.outgoing(u) {
                count = count
                    .checked_add(rows[e.to as usize].len())
                    .ok_or(ResourceError::SizeOverflow)?;
            }
            work = work.saturating_add(count as u64);
            if work > MAX_INTERVAL_WORK {
                return Err(IntervalError::WorkBudgetExceeded);
            }
            let bytes = checked_bytes::<IntervalRun>(count)?;
            admit_bytes(bytes, MAX_CANDIDATE_BYTES)?;
            let mut ranges = Vec::new();
            ranges
                .try_reserve_exact(count)
                .map_err(|_| IntervalError::Allocation)?;
            let p = position[u];
            ranges.push((p, p + 1));
            for e in graph.outgoing(u) {
                for r in rows[e.to as usize].iter() {
                    ranges.push((r.start, r.end_exclusive));
                }
            }
            ranges.sort_unstable();
            let mut merged: Vec<(u32, u32)> = Vec::with_capacity(ranges.len());
            for (a, b) in ranges {
                if let Some(last) = merged.last_mut() {
                    if a <= last.1 {
                        last.1 = last.1.max(b);
                        continue;
                    }
                }
                merged.push((a, b));
            }
            let mut row = Vec::new();
            row.try_reserve_exact(merged.len())
                .map_err(|_| IntervalError::Allocation)?;
            row.extend(
                merged
                    .into_iter()
                    .map(|(start, end_exclusive)| IntervalRun {
                        start,
                        end_exclusive,
                    }),
            );
            runs = runs
                .checked_add(row.len())
                .ok_or(ResourceError::SizeOverflow)?;
            admit_bytes(checked_bytes::<IntervalRun>(runs)?, MAX_CANDIDATE_BYTES)?;
            max_runs = max_runs.max(row.len());
            rows[u] = row.into_boxed_slice();
        }
        order.shrink_to_fit();
        Ok(Self {
            order: order.into_boxed_slice(),
            position: position.into_boxed_slice(),
            rows: rows.into_boxed_slice(),
            runs,
            max_runs,
            work_units: work,
        })
    }
    pub fn contains(&self, source: usize, target: usize) -> bool {
        if source >= self.rows.len() || target >= self.position.len() {
            return false;
        }
        let p = self.position[target];
        self.rows[source]
            .binary_search_by(|r| {
                if p < r.start {
                    std::cmp::Ordering::Greater
                } else if p >= r.end_exclusive {
                    std::cmp::Ordering::Less
                } else {
                    std::cmp::Ordering::Equal
                }
            })
            .is_ok()
    }
    pub fn enumerate(&self, source: usize) -> Option<Vec<u32>> {
        let ranges = self.rows.get(source)?;
        let mut out = Vec::new();
        for r in ranges {
            out.extend_from_slice(&self.order[r.start as usize..r.end_exclusive as usize]);
        }
        Some(out)
    }
    pub fn run_count(&self) -> usize {
        self.runs
    }
    pub fn max_runs(&self) -> usize {
        self.max_runs
    }
    pub fn work_units(&self) -> u64 {
        self.work_units
    }
    pub fn node_count(&self) -> usize {
        self.rows.len()
    }
    pub fn storage_bytes(&self) -> usize {
        self.runs * std::mem::size_of::<IntervalRun>()
            + self.rows.len() * std::mem::size_of::<Box<[IntervalRun]>>()
            + self.order.len() * 4
            + self.position.len() * 4
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    use crate::csr::{AdmittedScope, CsrEdge, RelationComposition};
    #[test]
    fn direct_interval_union_matches_dag_bfs() {
        let es = [
            CsrEdge {
                from: 0,
                to: 1,
                relation: 1,
                weight: 1,
                source_id: 1,
            },
            CsrEdge {
                from: 0,
                to: 2,
                relation: 1,
                weight: 1,
                source_id: 2,
            },
            CsrEdge {
                from: 1,
                to: 3,
                relation: 1,
                weight: 1,
                source_id: 3,
            },
            CsrEdge {
                from: 2,
                to: 3,
                relation: 1,
                weight: 1,
                source_id: 4,
            },
        ];
        let g = CsrGraph::new(4, &es, &AdmittedScope::new(RelationComposition::single(1))).unwrap();
        let ix = IntervalIndex::build(&g).unwrap();
        for a in 0..4 {
            for b in 0..4 {
                assert_eq!(ix.contains(a, b), g.reachable(a, b, true));
            }
        }
    }
}

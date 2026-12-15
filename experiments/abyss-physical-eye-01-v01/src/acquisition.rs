use bitvec::prelude::*;
use std::collections::VecDeque;

#[derive(Clone, Debug)]
pub struct DependencyDag {
    edges: Vec<Vec<u32>>,
}

impl DependencyDag {
    pub fn new(edges: Vec<Vec<u32>>) -> Result<Self, &'static str> {
        if edges.len() > crate::MAX_OBJECTS {
            return Err("RESOURCE_REFUSED_COUNT");
        }
        let n = edges.len();
        if edges.iter().flatten().any(|&v| v as usize >= n) {
            return Err("INVALID_DEPENDENCY_ID");
        }
        Ok(Self { edges })
    }

    pub fn len(&self) -> usize {
        self.edges.len()
    }
    pub fn is_empty(&self) -> bool {
        self.edges.is_empty()
    }

    pub fn weighted_cost(&self, seeds: &[u32], weights: &[u64]) -> Result<u64, &'static str> {
        if weights.len() != self.edges.len() {
            return Err("WEIGHT_LENGTH_MISMATCH");
        }
        self.closure(seeds)?.iter().try_fold(0u64, |sum, &id| {
            sum.checked_add(weights[id as usize]).ok_or("COST_OVERFLOW")
        })
    }

    pub fn closure(&self, seeds: &[u32]) -> Result<Vec<u32>, &'static str> {
        if seeds.iter().any(|&v| v as usize >= self.edges.len()) {
            return Err("INVALID_REQUEST_ID");
        }
        let mut seen = bitvec![0; self.edges.len()];
        let mut todo = VecDeque::with_capacity(seeds.len().min(4096));
        for &seed in seeds {
            let i = seed as usize;
            if !seen[i] {
                seen.set(i, true);
                todo.push_back(seed);
            }
        }
        while let Some(id) = todo.pop_front() {
            for &dep in &self.edges[id as usize] {
                let i = dep as usize;
                if !seen[i] {
                    seen.set(i, true);
                    todo.push_back(dep);
                }
            }
        }
        Ok(seen.iter_ones().map(|i| i as u32).collect())
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct BlockRun {
    pub start: u64,
    pub end_exclusive: u64,
}

impl BlockRun {
    pub fn block_count(self) -> u64 {
        self.end_exclusive - self.start
    }
}

pub fn record_blocks(
    offset: u64,
    len: u64,
    block_bytes: u64,
    total_bytes: u64,
) -> Result<Vec<u64>, &'static str> {
    if block_bytes == 0 {
        return Err("INVALID_BLOCK_SIZE");
    }
    let end = offset.checked_add(len).ok_or("OFFSET_OVERFLOW")?;
    if end > total_bytes {
        return Err("RANGE_OUT_OF_BOUNDS");
    }
    if len == 0 {
        return Ok(Vec::new());
    }
    let first = offset / block_bytes;
    let last = (end - 1) / block_bytes;
    let count = usize::try_from(last - first + 1).map_err(|_| "RESOURCE_REFUSED_COUNT")?;
    if count > crate::MAX_OBJECTS {
        return Err("RESOURCE_REFUSED_COUNT");
    }
    Ok((first..=last).collect())
}

pub fn blocks_for_records(
    offsets: &[u64],
    lengths: &[u64],
    block_bytes: u64,
    total_bytes: u64,
) -> Result<Vec<u64>, &'static str> {
    if offsets.len() != lengths.len() {
        return Err("LENGTH_MISMATCH");
    }
    let estimate = offsets
        .len()
        .saturating_mul(2)
        .min(crate::MAX_AUX_BYTES / 8);
    let mut blocks = Vec::with_capacity(estimate);
    for (&o, &n) in offsets.iter().zip(lengths) {
        let one = record_blocks(o, n, block_bytes, total_bytes)?;
        if blocks.len().saturating_add(one.len()) > crate::MAX_AUX_BYTES / 8 {
            return Err("RESOURCE_REFUSED_BLOCK_LEDGER");
        }
        blocks.extend(one);
    }
    blocks.sort_unstable();
    blocks.dedup();
    Ok(blocks)
}

pub fn coalesce(
    blocks: &[u64],
    block_bytes: u64,
    setup_byte_equiv: u64,
    permitted: &[bool],
) -> Result<Vec<BlockRun>, &'static str> {
    if block_bytes == 0 {
        return Err("INVALID_BLOCK_SIZE");
    }
    if blocks.len() > crate::MAX_OBJECTS {
        return Err("RESOURCE_REFUSED_BLOCK_COUNT");
    }
    if blocks.windows(2).any(|w| w[0] >= w[1]) {
        return Err("BLOCKS_NOT_SORTED_UNIQUE");
    }
    let mut runs = Vec::with_capacity(blocks.len());
    let Some(&first) = blocks.first() else {
        return Ok(runs);
    };
    let mut start = first;
    let mut end = first.checked_add(1).ok_or("BLOCK_ID_OVERFLOW")?;
    for &next in &blocks[1..] {
        let gap = next.checked_sub(end).ok_or("BLOCK_ORDER")?;
        let gap_cost = gap.checked_mul(block_bytes).ok_or("COST_OVERFLOW")?;
        let allowed = if gap == 0 {
            true
        } else {
            usize::try_from(end)
                .ok()
                .and_then(|start| {
                    usize::try_from(next)
                        .ok()
                        .and_then(|finish| permitted.get(start..finish))
                })
                .is_some_and(|scope| scope.iter().all(|&allowed| allowed))
        };
        if gap_cost <= setup_byte_equiv && allowed {
            end = next.checked_add(1).ok_or("BLOCK_ID_OVERFLOW")?;
        } else {
            runs.push(BlockRun {
                start,
                end_exclusive: end,
            });
            start = next;
            end = next.checked_add(1).ok_or("BLOCK_ID_OVERFLOW")?;
        }
    }
    runs.push(BlockRun {
        start,
        end_exclusive: end,
    });
    Ok(runs)
}

pub fn transfer_bytes(runs: &[BlockRun], block_bytes: u64) -> Result<u64, &'static str> {
    runs.iter().try_fold(0u64, |sum, r| {
        sum.checked_add(
            r.block_count()
                .checked_mul(block_bytes)
                .ok_or("COST_OVERFLOW")?,
        )
        .ok_or("COST_OVERFLOW")
    })
}

pub type AcquisitionClosureCompiler = DependencyDag;
pub type BlockFootprintLedger = fn(u64, u64, u64, u64) -> Result<Vec<u64>, &'static str>;
pub type GapCoalescer = fn(&[u64], u64, u64, &[bool]) -> Result<Vec<BlockRun>, &'static str>;

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn closure_is_transitive_and_deduplicated() {
        let g = DependencyDag::new(vec![vec![1, 2], vec![3], vec![3], vec![]]).unwrap();
        assert_eq!(g.closure(&[0, 1]).unwrap(), vec![0, 1, 2, 3]);
    }
    #[test]
    fn footprint_handles_misalignment_and_straddling() {
        assert_eq!(record_blocks(4090, 20, 4096, 9000).unwrap(), vec![0, 1]);
        assert_eq!(record_blocks(4096, 4096, 4096, 8192).unwrap(), vec![1]);
        assert_eq!(
            record_blocks(8192, 0, 4096, 8192).unwrap(),
            Vec::<u64>::new()
        );
    }
    #[test]
    fn coalescer_uses_exact_tie_rule_and_respects_scope() {
        let blocks = [1, 4];
        let allowed = [false, true, true, true, false];
        assert_eq!(
            coalesce(&blocks, 4, 8, &allowed).unwrap(),
            vec![BlockRun {
                start: 1,
                end_exclusive: 5
            }]
        );
        let denied = [false, true, false, false, false];
        assert_eq!(coalesce(&blocks, 4, 100, &denied).unwrap().len(), 2);
    }
    #[test]
    fn invalid_ranges_fail_closed() {
        assert_eq!(
            record_blocks(u64::MAX, 2, 4, u64::MAX),
            Err("OFFSET_OVERFLOW")
        );
        assert_eq!(record_blocks(0, 1, 0, 1), Err("INVALID_BLOCK_SIZE"));
    }
}

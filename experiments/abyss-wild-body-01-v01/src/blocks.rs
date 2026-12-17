use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, Eq, PartialEq, Ord, PartialOrd, Serialize, Deserialize)]
pub struct ByteRange {
    pub start: u64,
    pub end: u64,
}

impl ByteRange {
    pub fn new(start: u64, end: u64) -> Result<Self, &'static str> {
        if start >= end {
            return Err("range must be nonempty and ordered");
        }
        Ok(Self { start, end })
    }
    pub fn len(self) -> u64 {
        self.end - self.start
    }
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize)]
pub struct Footprint {
    pub distinct_blocks: Vec<u64>,
    pub requested_bytes: u64,
    pub materialized_block_bytes: u64,
}

pub fn block_footprint(ranges: &[ByteRange], block_size: u64) -> Result<Footprint, &'static str> {
    if block_size == 0 {
        return Err("block size must be nonzero");
    }
    let mut blocks = Vec::new();
    let mut requested = 0_u64;
    for range in ranges {
        if range.start >= range.end {
            return Err("invalid range");
        }
        requested = requested
            .checked_add(range.len())
            .ok_or("requested byte overflow")?;
        let first = range.start / block_size;
        let last = (range.end - 1) / block_size;
        for block in first..=last {
            blocks.push(block);
        }
    }
    blocks.sort_unstable();
    blocks.dedup();
    let materialized = (blocks.len() as u64)
        .checked_mul(block_size)
        .ok_or("block byte overflow")?;
    Ok(Footprint {
        distinct_blocks: blocks,
        requested_bytes: requested,
        materialized_block_bytes: materialized,
    })
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize)]
pub struct CoalesceResult {
    pub ranges: Vec<ByteRange>,
    pub acquired_bytes: u64,
    pub setup_count: usize,
    pub total_cost_units: u128,
    pub gap_bytes: u64,
}

/// Exact for sorted disjoint ranges, fixed setup, constant byte cost, and authorized gaps.
/// The per-gap decision is separable: merge iff gap bytes cost no more than one saved setup.
pub fn coalesce_exact(
    input: &[ByteRange],
    setup_equivalent_bytes: u64,
    gaps_authorized: bool,
) -> Result<CoalesceResult, &'static str> {
    let mut ranges = input.to_vec();
    ranges.sort_unstable();
    for pair in ranges.windows(2) {
        if pair[0].end > pair[1].start {
            return Err("input ranges overlap");
        }
    }
    if !gaps_authorized {
        let acquired = ranges
            .iter()
            .try_fold(0_u64, |s, r| s.checked_add(r.len()).ok_or("byte overflow"))?;
        let setups = ranges.len();
        return Ok(CoalesceResult {
            ranges,
            acquired_bytes: acquired,
            setup_count: setups,
            total_cost_units: acquired as u128 + setups as u128 * setup_equivalent_bytes as u128,
            gap_bytes: 0,
        });
    }
    let mut output: Vec<ByteRange> = Vec::with_capacity(ranges.len());
    let mut gaps = 0_u64;
    for range in ranges {
        if let Some(last) = output.last_mut() {
            let gap = range.start - last.end;
            if gap <= setup_equivalent_bytes {
                last.end = range.end;
                gaps = gaps.checked_add(gap).ok_or("gap byte overflow")?;
                continue;
            }
        }
        output.push(range);
    }
    let acquired = output
        .iter()
        .try_fold(0_u64, |s, r| s.checked_add(r.len()).ok_or("byte overflow"))?;
    let setups = output.len();
    let cost = acquired as u128 + setups as u128 * setup_equivalent_bytes as u128;
    Ok(CoalesceResult {
        ranges: output,
        acquired_bytes: acquired,
        setup_count: setups,
        total_cost_units: cost,
        gap_bytes: gaps,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn reference_cost(ranges: &[ByteRange], setup: u64) -> u128 {
        let n = ranges.len();
        if n == 0 {
            return 0;
        }
        let mut best = u128::MAX;
        for cuts in 0..(1_usize << n.saturating_sub(1)) {
            let mut start = 0;
            let mut total = 0_u128;
            for i in 0..n - 1 {
                if cuts & (1 << i) != 0 {
                    total += (ranges[i].end - ranges[start].start) as u128 + setup as u128;
                    start = i + 1;
                }
            }
            total += (ranges[n - 1].end - ranges[start].start) as u128 + setup as u128;
            best = best.min(total);
        }
        best
    }

    #[test]
    fn block_intersection_handles_misaligned_and_straddling_records() {
        let ranges = [
            ByteRange::new(3, 9).unwrap(),
            ByteRange::new(15, 17).unwrap(),
        ];
        let got = block_footprint(&ranges, 8).unwrap();
        assert_eq!(got.distinct_blocks, [0, 1, 2]);
        assert_eq!(got.requested_bytes, 8);
        assert_eq!(got.materialized_block_bytes, 24);
    }

    #[test]
    fn greedy_coalescer_matches_exhaustive_partition_reference() {
        for n in 0..=7 {
            let max_mask = 1_u32 << 12;
            for mask in 0..max_mask {
                let mut ranges = Vec::new();
                for i in 0..12 {
                    if mask & (1 << i) != 0 {
                        ranges.push(ByteRange::new((i * 3) as u64, (i * 3 + 1) as u64).unwrap());
                    }
                }
                if ranges.len() != n {
                    continue;
                }
                for setup in 0..=8 {
                    let got = coalesce_exact(&ranges, setup, true).unwrap();
                    assert_eq!(got.total_cost_units, reference_cost(&ranges, setup));
                }
            }
        }
    }

    #[test]
    fn unauthorized_gaps_are_never_coalesced() {
        let rs = [ByteRange::new(0, 3).unwrap(), ByteRange::new(4, 7).unwrap()];
        let got = coalesce_exact(&rs, 100, false).unwrap();
        assert_eq!(got.setup_count, 2);
        assert_eq!(got.acquired_bytes, 6);
        assert_eq!(got.gap_bytes, 0);
    }
}

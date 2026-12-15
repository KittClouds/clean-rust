//! The inherited numerical fixture of II-02B, reproduced for First Breath.
//!
//! Ported from `experiments/memory-ascent-ii-02b-persistent-geometry-20261204/src/fixture.rs`:
//! `synthetic_vectors`, `synthetic_sources`, `normalize`, `SplitMix64` and the constants, with the
//! same arithmetic. It is an algorithmic reproduction. The II-02B and II-02C receipts record no
//! digest of this population, so it is verified here by determinism and by the organ's own
//! whole-population digest, not by comparison with a recorded predecessor value.

pub const ROWS: usize = 4096;
pub const DIMENSION: usize = 768;
pub const SOURCE_COUNT: usize = 64;
pub const ROWS_PER_SOURCE: usize = ROWS / SOURCE_COUNT;
pub const QUERY_COUNT: usize = 16;

#[derive(Clone, Copy)]
struct SplitMix64(u64);

impl SplitMix64 {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9e37_79b9_7f4a_7c15);
        let mut value = self.0;
        value = (value ^ (value >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
        value = (value ^ (value >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
        value ^ (value >> 31)
    }

    fn unit_component(&mut self) -> f32 {
        ((self.next() >> 40) as i32 - (1 << 23)) as f32 / (1 << 23) as f32
    }
}

fn normalize(values: &mut [f32]) {
    let norm = values
        .iter()
        .map(|value| f64::from(*value).powi(2))
        .sum::<f64>()
        .sqrt();
    for value in values {
        *value = (f64::from(*value) / norm) as f32;
    }
}

/// Row-major population: `ROWS` unit rows of `DIMENSION` f32 values.
pub fn vectors() -> Vec<f32> {
    let mut vectors = Vec::with_capacity(ROWS * DIMENSION);
    for row in 0..ROWS {
        let mut rng =
            SplitMix64(0x9e37_79b9_7f4a_7c15 ^ (row as u64).wrapping_mul(0xd6e8_feb8_6659_fd93));
        let start = vectors.len();
        for _ in 0..DIMENSION {
            vectors.push(rng.unit_component());
        }
        normalize(&mut vectors[start..]);
    }
    vectors
}

/// The query set: `QUERY_COUNT` unit vectors, drawn from a separate stream.
pub fn queries() -> Vec<Vec<f32>> {
    (0..QUERY_COUNT)
        .map(|index| {
            let mut rng = SplitMix64(
                0xa076_1d64_78bd_642f ^ (index as u64).wrapping_mul(0xe703_7ed1_a0b4_28db),
            );
            let mut query: Vec<f32> = (0..DIMENSION).map(|_| rng.unit_component()).collect();
            normalize(&mut query);
            query
        })
        .collect()
}

/// The bytes of every source: `ROWS_PER_SOURCE` evidence lines. All sources share these bytes,
/// as in the predecessor.
pub fn source_bytes() -> Vec<u8> {
    let mut bytes = Vec::new();
    for occurrence in 0..ROWS_PER_SOURCE {
        bytes.extend_from_slice(
            format!("Occurrence {occurrence:02}: bounded source evidence.\r\n").as_bytes(),
        );
    }
    bytes
}

/// Index of the source that holds `row`.
pub fn source_index(row: usize) -> usize {
    row / ROWS_PER_SOURCE
}

/// Byte interval `(start, end)` of each row inside its source. Row 1 deliberately takes the first
/// line's interval, so two typed occurrences share one interval, as in the predecessor.
pub fn intervals(bytes: &[u8]) -> Vec<(u64, u64)> {
    let mut lines = Vec::with_capacity(ROWS_PER_SOURCE);
    let mut start = 0_u64;
    for line in bytes.split_inclusive(|byte| *byte == b'\n') {
        let end = start + line.len() as u64;
        lines.push((start, end));
        start = end;
    }
    (0..ROWS)
        .map(|row| {
            if row == 1 {
                lines[0]
            } else {
                lines[row % ROWS_PER_SOURCE]
            }
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn population_is_deterministic_and_unit_normalized() {
        let first = vectors();
        assert_eq!(
            first,
            vectors(),
            "the population is a pure function of the constants"
        );
        assert_eq!(first.len(), ROWS * DIMENSION);
        for row in first.chunks_exact(DIMENSION) {
            let norm_squared: f64 = row.iter().map(|value| f64::from(*value).powi(2)).sum();
            assert!((norm_squared - 1.0).abs() < 1e-5, "row norm {norm_squared}");
        }
    }

    #[test]
    fn intervals_follow_the_predecessor_layout() {
        let bytes = source_bytes();
        let spans = intervals(&bytes);
        assert_eq!(spans.len(), ROWS);
        assert_eq!(spans[1], spans[0], "row 1 shares row 0's interval");
        assert_eq!(
            spans[2].0,
            2 * spans[0].1,
            "every line has one length, so row 2 starts after two lines"
        );
        assert_eq!(
            &bytes[spans[0].0 as usize..spans[0].1 as usize],
            b"Occurrence 00: bounded source evidence.\r\n"
        );
        assert_eq!(source_index(ROWS - 1), SOURCE_COUNT - 1);
    }
}

pub mod disclosure;
pub mod frontier;
pub mod horizon;
pub mod io;
pub mod lifecycle;

use serde::{Deserialize, Serialize};
use std::time::Instant;
use wide::i32x8;

pub const MAX_CANDIDATES: usize = 16_384;
pub const MAX_DIMENSION: usize = 128;
pub const MAX_ACTIONS: usize = 256;
pub const MAX_FIXTURE_BYTES: usize = 64 * 1024 * 1024;
pub const MAX_ESTIMATED_WORKING_SET_BYTES: u64 = 512 * 1024 * 1024;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PopulationFixture {
    pub schema: String,
    pub role: String,
    pub seed: u64,
    pub dimension: usize,
    pub candidate_vectors: Vec<Vec<i32>>,
    pub initial_active: Vec<usize>,
    pub query: Vec<i32>,
    pub topk: usize,
    pub reserve: usize,
    pub actions: Vec<RankAction>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum RankAction {
    Insert {
        step: usize,
        candidate_id: usize,
        vector: Vec<i32>,
        #[serde(default = "complete_default")]
        complete: bool,
    },
    Update {
        step: usize,
        candidate_id: usize,
        vector: Vec<i32>,
        #[serde(default = "complete_default")]
        complete: bool,
    },
    Delete {
        step: usize,
        candidate_id: usize,
        #[serde(default = "complete_default")]
        complete: bool,
    },
}

fn complete_default() -> bool {
    true
}

impl RankAction {
    pub fn step(&self) -> usize {
        match self {
            Self::Insert { step, .. } | Self::Update { step, .. } | Self::Delete { step, .. } => {
                *step
            }
        }
    }
}

pub fn validate_fixture(f: &PopulationFixture) -> Result<(), &'static str> {
    let n = f.candidate_vectors.len();
    if f.schema != "gf05r.ranking.fixture.v1"
        || f.role.is_empty()
        || n == 0
        || n > MAX_CANDIDATES
        || f.dimension == 0
        || f.dimension > MAX_DIMENSION
        || f.query.len() != f.dimension
        || f.candidate_vectors.iter().any(|v| v.len() != f.dimension)
        || f.topk == 0
        || f.topk > n
        || f.reserve > n - f.topk
        || f.initial_active.is_empty()
        || f.initial_active.len() > n
        || f.initial_active.iter().any(|&id| id >= n)
        || f.initial_active.windows(2).any(|w| w[0] >= w[1])
        || f.actions.len() > MAX_ACTIONS
        || f.actions
            .iter()
            .enumerate()
            .any(|(i, action)| action.step() != i)
    {
        return Err("population dimensions or frozen identity contract");
    }
    if estimate_working_set_bytes(f) > MAX_ESTIMATED_WORKING_SET_BYTES {
        return Err("estimated working set exceeds 512 MiB admission guard");
    }
    for action in &f.actions {
        match action {
            RankAction::Insert {
                candidate_id,
                vector,
                ..
            }
            | RankAction::Update {
                candidate_id,
                vector,
                ..
            } => {
                if *candidate_id >= n || vector.len() != f.dimension {
                    return Err("action candidate or dimension");
                }
            }
            RankAction::Delete { candidate_id, .. } if *candidate_id >= n => {
                return Err("delete candidate");
            }
            RankAction::Delete { .. } => {}
        }
    }
    Ok(())
}

pub fn estimate_working_set_bytes(f: &PopulationFixture) -> u64 {
    let n = f.candidate_vectors.len() as u64;
    let d = f.dimension as u64;
    let k = f.topk as u64;
    let action_values: u64 = f
        .actions
        .iter()
        .map(|a| match a {
            RankAction::Insert { vector, .. } | RankAction::Update { vector, .. } => {
                vector.capacity() as u64 * std::mem::size_of::<i32>() as u64
            }
            RankAction::Delete { .. } => 0,
        })
        .sum();
    let authoritative_vectors = f
        .candidate_vectors
        .iter()
        .map(|v| v.capacity() as u64 * std::mem::size_of::<i32>() as u64)
        .sum::<u64>();
    let active_and_ids =
        f.initial_active.capacity() as u64 * std::mem::size_of::<usize>() as u64 + n * 2;
    // Fixture + oracle clone + one candidate clone, full-scan temporary keys,
    // expected outputs, mutable action vectors and per-row Vec headers.
    authoritative_vectors
        .saturating_mul(3)
        .saturating_add(action_values)
        .saturating_add(n * std::mem::size_of::<Vec<i32>>() as u64 * 3)
        .saturating_add(n * std::mem::size_of::<i128>() as u64)
        .saturating_add(n * std::mem::size_of::<i128>() as u64)
        .saturating_add(f.query.capacity() as u64 * std::mem::size_of::<i32>() as u64 * 2)
        .saturating_add(active_and_ids)
        .saturating_add(f.actions.capacity() as u64 * std::mem::size_of::<RankAction>() as u64)
        .saturating_add(f.actions.len() as u64 * k * std::mem::size_of::<usize>() as u64)
        .saturating_add(d * 8)
}

/// SIMD exact score for the frozen i8 domain, with an i128 scalar fallback.
/// Eight i32 lanes accumulate products; the validated dimension cap and i8
/// operand bound keep every lane far below i32 overflow.
pub fn score_simd(query: &[i32], vector: &[i32]) -> Result<i128, &'static str> {
    if query.len() != vector.len() {
        return Err("query/vector dimension mismatch");
    }
    if query
        .iter()
        .chain(vector)
        .any(|&x| !(-128..=127).contains(&x))
    {
        return score_scalar(query, vector);
    }
    let mut acc = i32x8::new([0; 8]);
    let mut q_chunks = query.chunks_exact(8);
    let mut v_chunks = vector.chunks_exact(8);
    for (q, v) in q_chunks.by_ref().zip(v_chunks.by_ref()) {
        let qa = [q[0], q[1], q[2], q[3], q[4], q[5], q[6], q[7]];
        let va = [v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7]];
        acc = acc + i32x8::new(qa) * i32x8::new(va);
    }
    let mut total: i128 = acc.to_array().into_iter().map(i128::from).sum();
    for (&q, &v) in q_chunks.remainder().iter().zip(v_chunks.remainder()) {
        total += i128::from(q) * i128::from(v);
    }
    Ok(total)
}

/// Independent scalar arithmetic oracle used for candidate parity and receipts.
pub fn score_scalar(query: &[i32], vector: &[i32]) -> Result<i128, &'static str> {
    if query.len() != vector.len() {
        return Err("query/vector dimension mismatch");
    }
    query.iter().zip(vector).try_fold(0i128, |sum, (&q, &v)| {
        sum.checked_add(i128::from(q) * i128::from(v))
            .ok_or("i128 score overflow")
    })
}

pub fn now_ns(start: Instant) -> u128 {
    start.elapsed().as_nanos()
}

#[cfg(test)]
mod score_tests {
    use super::*;

    #[test]
    fn simd_matches_scalar_for_frozen_domain_and_tail_lengths() {
        for len in 1..=128 {
            let q: Vec<i32> = (0..len).map(|i| ((i * 37 % 255) as i32) - 127).collect();
            let v: Vec<i32> = (0..len).map(|i| ((i * 73 % 255) as i32) - 127).collect();
            assert_eq!(score_simd(&q, &v).unwrap(), score_scalar(&q, &v).unwrap());
        }
    }

    #[test]
    fn wide_operands_take_checked_scalar_fallback() {
        assert_eq!(
            score_simd(&[i32::MAX, i32::MIN], &[i32::MAX, i32::MIN]).unwrap(),
            score_scalar(&[i32::MAX, i32::MIN], &[i32::MAX, i32::MIN]).unwrap()
        );
    }
}

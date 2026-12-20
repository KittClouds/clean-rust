use crate::fixture::{MAX_N, NumericFixture};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct ScoredId {
    pub id: u32,
    pub score: i128,
}

#[derive(Debug, Eq, PartialEq)]
pub enum ScoreError {
    Dimension,
    CandidateCount,
    Overflow,
    InvalidK,
}

pub fn dot_i128(a: &[i16], b: &[i16]) -> Result<i128, ScoreError> {
    if a.len() != b.len() {
        return Err(ScoreError::Dimension);
    }
    let mut total = 0i128;
    let mut a_chunks = a.chunks_exact(4);
    let mut b_chunks = b.chunks_exact(4);
    for (x, y) in a_chunks.by_ref().zip(b_chunks.by_ref()) {
        let ax = wide::i32x4::new([
            i32::from(x[0]),
            i32::from(x[1]),
            i32::from(x[2]),
            i32::from(x[3]),
        ]);
        let by = wide::i32x4::new([
            i32::from(y[0]),
            i32::from(y[1]),
            i32::from(y[2]),
            i32::from(y[3]),
        ]);
        // Each i16 product fits i32; lanes are widened before accumulation to preserve the exact i128 contract.
        for product in (ax * by).to_array() {
            total = total
                .checked_add(i128::from(product))
                .ok_or(ScoreError::Overflow)?;
        }
    }
    for (&x, &y) in a_chunks.remainder().iter().zip(b_chunks.remainder()) {
        total = total
            .checked_add(i128::from(x) * i128::from(y))
            .ok_or(ScoreError::Overflow)?;
    }
    Ok(total)
}

pub fn exact_scores(
    vectors: &[i16],
    n: usize,
    d: usize,
    query: &[i16],
) -> Result<Vec<ScoredId>, ScoreError> {
    if n > MAX_N
        || vectors.len() != n.checked_mul(d).ok_or(ScoreError::CandidateCount)?
        || query.len() != d
    {
        return Err(ScoreError::CandidateCount);
    }
    vectors
        .chunks_exact(d)
        .enumerate()
        .map(|(id, row)| {
            Ok(ScoredId {
                id: u32::try_from(id).map_err(|_| ScoreError::CandidateCount)?,
                score: dot_i128(row, query)?,
            })
        })
        .collect()
}

pub fn top_k(mut scores: Vec<ScoredId>, k: usize) -> Result<Vec<ScoredId>, ScoreError> {
    if k == 0 || k > scores.len() {
        return Err(ScoreError::InvalidK);
    }
    scores.sort_unstable_by(rank_cmp);
    scores.truncate(k);
    Ok(scores)
}

pub fn rank_cmp(a: &ScoredId, b: &ScoredId) -> std::cmp::Ordering {
    b.score.cmp(&a.score).then_with(|| a.id.cmp(&b.id))
}

pub fn permitted_candidates(f: &NumericFixture, consumer: usize) -> Vec<u32> {
    let root = (f.n + consumer) as u32;
    let kinds: &[u16] = match consumer {
        0 => &[1, 2],
        1 => &[2, 3],
        2 => &[1, 3],
        _ => &[],
    };
    let mut ids: Vec<u32> = f
        .edges()
        .iter()
        .filter(|e| e.source == root && kinds.contains(&e.kind) && (e.target as usize) < f.n)
        .map(|e| e.target)
        .collect();
    ids.sort_unstable();
    ids.dedup();
    ids
}

pub fn exact_permitted_top_k(
    f: &NumericFixture,
    consumer: usize,
    query_id: usize,
    k: usize,
) -> Result<Vec<ScoredId>, ScoreError> {
    if consumer > 2 {
        return Err(ScoreError::CandidateCount);
    }
    let q = f.query(query_id).ok_or(ScoreError::Dimension)?;
    let mut rows = Vec::with_capacity(f.n.min(4096));
    for id in permitted_candidates(f, consumer) {
        let row = f.vector(id as usize).ok_or(ScoreError::Dimension)?;
        rows.push(ScoredId {
            id,
            score: dot_i128(row, q)?,
        });
    }
    top_k(rows, k)
}

pub fn witness_kind(f: &NumericFixture, consumer: usize, candidate: u32) -> Option<u16> {
    let root = (f.n + consumer) as u32;
    let kinds: &[u16] = match consumer {
        0 => &[1, 2],
        1 => &[2, 3],
        2 => &[1, 3],
        _ => &[],
    };
    f.edges()
        .iter()
        .find(|e| e.source == root && e.target == candidate && kinds.contains(&e.kind))
        .map(|e| e.kind)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn exact_dot_and_tie_contract() {
        assert_eq!(dot_i128(&[2, -3], &[4, 5]).unwrap(), -7);
        let got = top_k(
            vec![
                ScoredId { id: 3, score: 4 },
                ScoredId { id: 2, score: 4 },
                ScoredId { id: 0, score: 3 },
            ],
            2,
        )
        .unwrap();
        assert_eq!(got.iter().map(|s| s.id).collect::<Vec<_>>(), vec![2, 3]);
    }
}

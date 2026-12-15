use std::collections::HashSet;
use std::f64::consts::PI;

use serde::{Deserialize, Serialize};

use crate::orbit::{dot_f64, projective_similarity};

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ScoredCandidate {
    pub index: usize,
    pub score: f64,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct CertifiedApertureResult {
    pub hits: Vec<ScoredCandidate>,
    pub union_size: usize,
    pub m_directions: usize,
    pub per_dir_limit: usize,
    pub cos_grid_factor: f64,
    pub max_dir_threshold: f64,
    pub omitted_upper_bound: f64,
    pub kth_score: f64,
    pub certified_global_exact: bool,
}

pub fn exhaustive_cosine_topk(query: &[f32], candidates_flat: &[f32], dim: usize, top_k: usize) -> Vec<ScoredCandidate> {
    let n = candidates_flat.len() / dim;
    let mut scores: Vec<ScoredCandidate> = (0..n)
        .map(|i| ScoredCandidate {
            index: i,
            score: dot_f64(query, &candidates_flat[i * dim..(i + 1) * dim]),
        })
        .collect();
    sort_and_take(&mut scores, top_k);
    scores
}

pub fn exhaustive_projective_topk(
    query: &[f32],
    j_query: &[f32],
    candidates_flat: &[f32],
    dim: usize,
    top_k: usize,
) -> Vec<ScoredCandidate> {
    let n = candidates_flat.len() / dim;
    let mut scores: Vec<ScoredCandidate> = (0..n)
        .map(|i| ScoredCandidate {
            index: i,
            score: projective_similarity(query, j_query, &candidates_flat[i * dim..(i + 1) * dim]),
        })
        .collect();
    sort_and_take(&mut scores, top_k);
    scores
}

/// Finite M-direction acquisition along fiber `q_j = cos(theta_j) q + sin(theta_j) Jq`
/// with exact omitted-candidate upper bound `max_j t_j / cos(pi / M)` (for exact directional top-L).
pub fn certified_orbital_topk(
    query: &[f32],
    j_query: &[f32],
    candidates_flat: &[f32],
    dim: usize,
    m_directions: usize,
    per_dir_limit: usize,
    top_k: usize,
) -> CertifiedApertureResult {
    let m = m_directions.max(3);
    let n = candidates_flat.len() / dim;
    let l = per_dir_limit.clamp(1, n.max(1));

    // Precompute real dots a_i = q . y_i and b_i = (Jq) . y_i once in streaming pass,
    // or scan each direction directly. Computing (a_i, b_i) models querying 2 orthogonal channels,
    // while per-direction scans model M directional index lookups cleanly!
    let mut ab = Vec::with_capacity(n);
    for i in 0..n {
        let y = &candidates_flat[i * dim..(i + 1) * dim];
        ab.push((dot_f64(query, y), dot_f64(j_query, y)));
    }

    let mut union = HashSet::new();
    let mut max_dir_threshold = f64::NEG_INFINITY;

    for j in 0..m {
        let theta = (2.0 * PI * (j as f64)) / (m as f64);
        let c = theta.cos();
        let s = theta.sin();
        let mut dir_scores: Vec<(usize, f64)> = ab
            .iter()
            .enumerate()
            .map(|(idx, &(a, b))| (idx, c * a + s * b))
            .collect();
        if l < dir_scores.len() {
            dir_scores.select_nth_unstable_by(l - 1, |x, y| y.1.total_cmp(&x.1).then_with(|| x.0.cmp(&y.0)));
            dir_scores.truncate(l);
        }
        dir_scores.sort_by(|x, y| y.1.total_cmp(&x.1).then_with(|| x.0.cmp(&y.0)));
        if let Some(last) = dir_scores.last() {
            max_dir_threshold = max_dir_threshold.max(last.1);
        }
        for &(idx, _) in &dir_scores {
            union.insert(idx);
        }
    }

    let mut refined: Vec<ScoredCandidate> = union
        .iter()
        .map(|&idx| ScoredCandidate {
            index: idx,
            score: ab[idx].0.hypot(ab[idx].1),
        })
        .collect();
    sort_and_take(&mut refined, top_k);

    let cos_grid_factor = (PI / (m as f64)).cos();
    let omitted_upper_bound = if l >= n {
        0.0
    } else if max_dir_threshold <= 0.0 {
        // Bound applies directly when thresholds are positive; if <= 0 only fallback bound holds.
        f64::INFINITY
    } else {
        max_dir_threshold / cos_grid_factor
    };
    let kth_score = refined.get(top_k.saturating_sub(1)).map_or(0.0, |r| r.score);
    let certified_global_exact = refined.len() >= top_k && kth_score > omitted_upper_bound;

    CertifiedApertureResult {
        hits: refined,
        union_size: union.len(),
        m_directions: m,
        per_dir_limit: l,
        cos_grid_factor,
        max_dir_threshold,
        omitted_upper_bound,
        kth_score,
        certified_global_exact,
    }
}

fn sort_and_take(scores: &mut Vec<ScoredCandidate>, top_k: usize) {
    if top_k < scores.len() && top_k > 0 {
        scores.select_nth_unstable_by(top_k - 1, |a, b| b.score.total_cmp(&a.score).then_with(|| a.index.cmp(&b.index)));
        scores.truncate(top_k);
    }
    scores.sort_by(|a, b| b.score.total_cmp(&a.score).then_with(|| a.index.cmp(&b.index)));
    scores.truncate(top_k);
}

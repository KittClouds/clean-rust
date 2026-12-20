use std::cmp::Reverse;
use std::collections::BinaryHeap;

use serde::{Deserialize, Serialize};

use crate::orbit::{dot_f64, projective_similarity};

/// Conservative upward rounding to next positive float32 step or tiny f64 margin
/// for storing and evaluating deterministic residual bounds.
#[inline]
pub fn round_up_f64(val: f64) -> f64 {
    if !val.is_finite() || val <= 0.0 {
        return 0.0;
    }
    val + f64::EPSILON * val.abs() * 4.0 + 1e-12
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ResidualCertifiedOutcome {
    pub top_indices: Vec<usize>,
    pub exact_refinements: usize,
    pub quantized_scans: usize,
    pub certified_all_omitted: bool,
    pub mean_upper_bound: f64,
}

#[derive(Clone, Copy, Debug)]
struct UpperCand {
    upper: f64,
    row: usize,
}

impl PartialEq for UpperCand {
    fn eq(&self, other: &Self) -> bool {
        self.upper.to_bits() == other.upper.to_bits() && self.row == other.row
    }
}
impl Eq for UpperCand {}
impl PartialOrd for UpperCand {
    fn partial_cmp(&self, other: &Self) -> Option<std::cmp::Ordering> {
        Some(self.cmp(other))
    }
}
impl Ord for UpperCand {
    fn cmp(&self, other: &Self) -> std::cmp::Ordering {
        self.upper.total_cmp(&other.upper).then_with(|| other.row.cmp(&self.row))
    }
}

/// Exact two-projection (or scalar) residual-certified best-first refinement:
/// Takes `(approx_score_i, upper_slack_i)` per row, processes descending `upper = approx + slack`,
/// evaluates exact `projective_similarity` (or `dot_f64` if `j_query` is None) for top-K and then
/// stops immediately once `next_upper < tau_exact_kth` (strictly covering all remaining omitted items).
pub fn refine_with_residual_bounds(
    query: &[f32],
    j_query: Option<&[f32]>,
    exact_vecs_flat: &[f32],
    dim: usize,
    approx_scores: &[f64],
    upper_slacks: &[f64],
    top_k: usize,
) -> ResidualCertifiedOutcome {
    let n = approx_scores.len();
    if n == 0 || top_k == 0 {
        return ResidualCertifiedOutcome {
            top_indices: vec![],
            exact_refinements: 0,
            quantized_scans: 0,
            certified_all_omitted: true,
            mean_upper_bound: 0.0,
        };
    }
    let k_eff = top_k.min(n);
    let mut order: Vec<UpperCand> = (0..n)
        .map(|i| UpperCand {
            upper: approx_scores[i] + round_up_f64(upper_slacks[i]),
            row: i,
        })
        .collect();
    order.sort_by(|a, b| b.cmp(a));
    let mean_ub = order.iter().map(|c| c.upper).sum::<f64>() / (n as f64);

    // Min-heap holding current exact top-K lowest score at peek
    #[derive(Clone, Copy, PartialEq)]
    struct MinExact(f64, usize);
    impl Eq for MinExact {}
    impl PartialOrd for MinExact {
        fn partial_cmp(&self, other: &Self) -> Option<std::cmp::Ordering> {
            Some(self.cmp(other))
        }
    }
    impl Ord for MinExact {
        fn cmp(&self, other: &Self) -> std::cmp::Ordering {
            self.0.total_cmp(&other.0).then_with(|| self.1.cmp(&other.1))
        }
    }

    let mut heap: BinaryHeap<Reverse<MinExact>> = BinaryHeap::with_capacity(k_eff + 1);
    let mut exact_refinements = 0usize;

    for cand in &order {
        if heap.len() == k_eff {
            let tau_k = heap.peek().expect("non-empty heap").0 .0;
            if cand.upper < tau_k {
                // Every remaining candidate has exact score <= upper < tau_k!
                break;
            }
        }
        let d = &exact_vecs_flat[cand.row * dim..(cand.row + 1) * dim];
        let exact_sc = match j_query {
            Some(jq) => projective_similarity(query, jq, d),
            None => dot_f64(query, d),
        };
        exact_refinements += 1;
        heap.push(Reverse(MinExact(exact_sc, cand.row)));
        if heap.len() > k_eff {
            heap.pop();
        }
    }

    let mut top: Vec<(f64, usize)> = heap.into_iter().map(|r| (r.0 .0, r.0 .1)).collect();
    top.sort_by(|a, b| b.0.total_cmp(&a.0).then_with(|| a.1.cmp(&b.1)));

    ResidualCertifiedOutcome {
        top_indices: top.into_iter().map(|(_, idx)| idx).collect(),
        exact_refinements,
        quantized_scans: n,
        certified_all_omitted: true,
        mean_upper_bound: mean_ub,
    }
}

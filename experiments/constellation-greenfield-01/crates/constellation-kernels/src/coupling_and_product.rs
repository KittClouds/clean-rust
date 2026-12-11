use serde::{Deserialize, Serialize};
use thiserror::Error;

#[derive(Debug, Error)]
pub enum CouplingError {
    #[error("dimension mismatch: expected {expected}, got {got}")]
    DimensionMismatch { expected: usize, got: usize },
    #[error("zero-norm vector or weights")]
    ZeroNorm,
    #[error("coupling spectral norm {norm:.6} violates bound < 1.0")]
    CouplingExceedsUnitBound { norm: f64 },
}

/// Same-space query-head compiler and independent multi-block query assembler.
///
/// Always separates full construction cost from dot-product scan cost.
pub struct ProductQueryCompiler;

impl ProductQueryCompiler {
    /// Exact same-space fusion `q_* = sum_i w_i q_i`, optionally unit-normalized
    /// for ranking while guarding against zero-norm cancellation.
    pub fn fuse_same_space(
        heads: &[&[f32]],
        weights: &[f32],
        normalize_output: bool,
    ) -> Result<Vec<f32>, CouplingError> {
        if heads.is_empty() || heads.len() != weights.len() {
            return Err(CouplingError::DimensionMismatch {
                expected: heads.len(),
                got: weights.len(),
            });
        }
        let dim = heads[0].len();
        if dim == 0 || heads.iter().any(|h| h.len() != dim) {
            return Err(CouplingError::DimensionMismatch {
                expected: dim,
                got: heads.iter().map(|h| h.len()).find(|&d| d != dim).unwrap_or(0),
            });
        }
        let mut out = vec![0.0_f32; dim];
        for (h, &w) in heads.iter().zip(weights.iter()) {
            for (dst, &val) in out.iter_mut().zip(h.iter()) {
                *dst += w * val;
            }
        }
        let norm_sq: f64 = out.iter().map(|&v| (v as f64) * (v as f64)).sum();
        if norm_sq <= 1e-24 || !norm_sq.is_finite() {
            return Err(CouplingError::ZeroNorm);
        }
        if normalize_output {
            let inv = (1.0 / norm_sq.sqrt()) as f32;
            for v in &mut out {
                *v *= inv;
            }
        }
        Ok(out)
    }

    /// Assemble query-side weighted multi-block vector `Q_w = [w_1 q_1; ...; w_m q_m]`
    /// to dot directly against stored fixed unit blocks `Phi(y) = [y_1; ...; y_m]`
    /// without duplicating candidate storage per weighting.
    pub fn compile_weighted_blocks(
        query_blocks: &[&[f32]],
        weights: &[f32],
    ) -> Result<Vec<f32>, CouplingError> {
        if query_blocks.len() != weights.len() || query_blocks.is_empty() {
            return Err(CouplingError::DimensionMismatch {
                expected: query_blocks.len(),
                got: weights.len(),
            });
        }
        let total_dim: usize = query_blocks.iter().map(|b| b.len()).sum();
        let mut out = Vec::with_capacity(total_dim);
        for (blk, &w) in query_blocks.iter().zip(weights.iter()) {
            for &v in *blk {
                out.push(w * v);
            }
        }
        Ok(out)
    }
}

/// Bounded cross-factor coupling safety contract & low-rank interaction scorer:
/// For whitened metric `G' = [[I, K], [K^T, I]]`, enforces `||K||_2 < 1.0`,
/// guaranteeing SPD and eigenvalues inside `[1 - ||K||_2, 1 + ||K||_2]`.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct BoundedFactorCoupling {
    pub d_s: usize,
    pub d_h: usize,
    pub k_flat: Vec<f64>,
    pub spectral_norm_k: f64,
    pub min_eigen_bound: f64,
    pub max_eigen_bound: f64,
}

impl BoundedFactorCoupling {
    /// Compute operator 2-norm `||K||_2` via deterministic power iteration + safety bound.
    pub fn new(d_s: usize, d_h: usize, k_flat: Vec<f64>) -> Result<Self, CouplingError> {
        if k_flat.len() != d_s * d_h || d_s == 0 || d_h == 0 {
            return Err(CouplingError::DimensionMismatch {
                expected: d_s * d_h,
                got: k_flat.len(),
            });
        }
        let sn = estimate_spectral_norm(&k_flat, d_s, d_h);
        if !sn.is_finite() || sn >= 1.0 {
            return Err(CouplingError::CouplingExceedsUnitBound { norm: sn });
        }
        Ok(Self {
            d_s,
            d_h,
            k_flat,
            spectral_norm_k: sn,
            min_eigen_bound: 1.0 - sn,
            max_eigen_bound: 1.0 + sn,
        })
    }

    #[inline]
    pub fn eval_whitened_quad(&self, vs: &[f64], vh: &[f64]) -> Result<f64, CouplingError> {
        if vs.len() != self.d_s || vh.len() != self.d_h {
            return Err(CouplingError::DimensionMismatch {
                expected: self.d_s,
                got: vs.len(),
            });
        }
        let vs2: f64 = vs.iter().map(|&x| x * x).sum();
        let vh2: f64 = vh.iter().map(|&x| x * x).sum();
        let mut cross = 0.0_f64;
        for (i, &vsi) in vs.iter().enumerate() {
            let row = &self.k_flat[i * self.d_h..(i + 1) * self.d_h];
            let mut acc = 0.0_f64;
            for (&rj, &vhj) in row.iter().zip(vh.iter()) {
                acc += rj * vhj;
            }
            cross += vsi * acc;
        }
        Ok(vs2 + vh2 + 2.0 * cross)
    }

    /// Low-rank bilinear scoring supplement `v_s^T K v_h` to add to additive score S_0.
    #[inline]
    pub fn eval_bilinear(&self, vs: &[f64], vh: &[f64]) -> Result<f64, CouplingError> {
        if vs.len() != self.d_s || vh.len() != self.d_h {
            return Err(CouplingError::DimensionMismatch {
                expected: self.d_s,
                got: vs.len(),
            });
        }
        let mut cross = 0.0_f64;
        for (i, &vsi) in vs.iter().enumerate() {
            let row = &self.k_flat[i * self.d_h..(i + 1) * self.d_h];
            let mut acc = 0.0_f64;
            for (&rj, &vhj) in row.iter().zip(vh.iter()) {
                acc += rj * vhj;
            }
            cross += vsi * acc;
        }
        Ok(cross)
    }
}

fn estimate_spectral_norm(mat: &[f64], rows: usize, cols: usize) -> f64 {
    let mut v = vec![1.0 / ((cols as f64).sqrt()); cols];
    let mut sigma = 0.0_f64;
    for _ in 0..64 {
        let mut u = vec![0.0_f64; rows];
        for i in 0..rows {
            let mut acc = 0.0;
            for j in 0..cols {
                acc += mat[i * cols + j] * v[j];
            }
            u[i] = acc;
        }
        let un: f64 = u.iter().map(|x| x * x).sum::<f64>().sqrt();
        if un <= 1e-18 {
            return 0.0;
        }
        for x in &mut u {
            *x /= un;
        }
        let mut v_next = vec![0.0_f64; cols];
        for i in 0..rows {
            for j in 0..cols {
                v_next[j] += mat[i * cols + j] * u[i];
            }
        }
        let vn: f64 = v_next.iter().map(|x| x * x).sum::<f64>().sqrt();
        sigma = vn;
        if vn <= 1e-18 {
            return 0.0;
        }
        for j in 0..cols {
            v[j] = v_next[j] / vn;
        }
    }
    sigma
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct FactorCostSpec {
    pub factor_id: String,
    pub cost_us: f64,
    pub expected_marginal_gain: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ActivationDecision {
    pub factor_id: String,
    pub activate: bool,
    pub benefit_per_cost: f64,
    pub reason: String,
}

/// Marginal-computational-value acquisition controller.
/// Recruits unevaluated factors when `(marginal_gain / cost_us)` clears threshold
/// and remaining interval bounds have not yet separated the candidate cutoff.
pub struct FactorActivationPolicy {
    pub min_gain_per_us: f64,
}

impl FactorActivationPolicy {
    pub fn decide_next(
        &self,
        candidates: &[FactorCostSpec],
        already_active: &[bool],
        margin_uncertainty_overlap: bool,
    ) -> Option<ActivationDecision> {
        if !margin_uncertainty_overlap {
            return None;
        }
        let mut best: Option<(usize, f64)> = None;
        for (i, c) in candidates.iter().enumerate() {
            if i < already_active.len() && !already_active[i] {
                let ratio = c.expected_marginal_gain / c.cost_us.max(1e-6);
                if ratio >= self.min_gain_per_us && best.is_none_or(|(_, r)| ratio > r) {
                    best = Some((i, ratio));
                }
            }
        }
        best.map(|(idx, ratio)| ActivationDecision {
            factor_id: candidates[idx].factor_id.clone(),
            activate: true,
            benefit_per_cost: ratio,
            reason: "interval_overlap_unresolved_and_marginal_gain_exceeds_cost_threshold".into(),
        })
    }
}

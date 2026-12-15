//! Stream III: Anchored Projective Acquisition (`S(q, y) = c + sqrt(a^2 + b^2)` and two-band `S_lambda`),
//! local subspace complex structures (`J_V^T = -J_V`, `J_V^2 = -P_V`), and multi-angle directional queries.

use serde::{Deserialize, Serialize};

use orbital_kernels_v2::orbit::dot_f64;

use crate::{FusionError, Result};

/// Orthonormal subspace `V` (`rank` contiguous rows of length `dim`) equipped with
/// an orthogonal skew-symmetric local complex structure `J_sub` (`J_sub^T = -J_sub`, `J_sub^2 = -I_rank`).
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct LocalComplexStructure {
    pub dim: usize,
    pub rank: usize,
    pub basis_rows: Vec<f64>,
    pub j_sub: Vec<f64>,
}

impl LocalComplexStructure {
    pub fn validate(&self) -> Result<f64> {
        let d = self.dim;
        let k = self.rank;
        if self.basis_rows.len() != d * k || self.j_sub.len() != k * k {
            return Err(FusionError::DimMismatch {
                expected: d * k,
                got: self.basis_rows.len(),
            });
        }
        let mut max_err = 0.0_f64;
        // Check J_sub^T + J_sub == 0 and J_sub^2 + I == 0
        for r in 0..k {
            for c in 0..k {
                let skew = (self.j_sub[r * k + c] + self.j_sub[c * k + r]).abs();
                max_err = max_err.max(skew);
                let mut sq = 0.0_f64;
                for m in 0..k {
                    sq += self.j_sub[r * k + m] * self.j_sub[m * k + c];
                }
                let target = if r == c { -1.0 } else { 0.0 };
                max_err = max_err.max((sq - target).abs());
            }
        }
        Ok(max_err)
    }

    /// Decomposes query `x` (assumed finite, optionally non-unit) into orthogonal three-part frame:
    /// `q_perp`, `q_par`, and `jq_par = J_V q_par`, plus exact active & complementary norms.
    pub fn decompose_query(&self, x: &[f32]) -> Result<AnchoredQuery> {
        if x.len() != self.dim {
            return Err(FusionError::DimMismatch {
                expected: self.dim,
                got: x.len(),
            });
        }
        let d = self.dim;
        let k = self.rank;
        let mut p = vec![0.0_f64; k];
        for (c, pc) in p.iter_mut().enumerate() {
            let v_row = &self.basis_rows[c * d..(c + 1) * d];
            *pc = v_row.iter().zip(x.iter()).map(|(&vb, &xi)| vb * (xi as f64)).sum();
        }
        let mut jp = vec![0.0_f64; k];
        for (r, jpr) in jp.iter_mut().enumerate() {
            let row = &self.j_sub[r * k..(r + 1) * k];
            *jpr = row.iter().zip(p.iter()).map(|(&j, &pj)| j * pj).sum();
        }
        let mut q_par64 = vec![0.0_f64; d];
        let mut jq_par64 = vec![0.0_f64; d];
        for c in 0..k {
            let v_row = &self.basis_rows[c * d..(c + 1) * d];
            let pc = p[c];
            let jpc = jp[c];
            for i in 0..d {
                q_par64[i] += pc * v_row[i];
                jq_par64[i] += jpc * v_row[i];
            }
        }
        let mut q_perp = vec![0.0_f32; d];
        let mut q_par = vec![0.0_f32; d];
        let mut jq_par = vec![0.0_f32; d];
        let mut norm_perp_sq = 0.0_f64;
        let mut norm_par_sq = 0.0_f64;
        for i in 0..d {
            let xp = (x[i] as f64) - q_par64[i];
            norm_perp_sq += xp * xp;
            norm_par_sq += q_par64[i] * q_par64[i];
            q_perp[i] = xp as f32;
            q_par[i] = q_par64[i] as f32;
            jq_par[i] = jq_par64[i] as f32;
        }
        Ok(AnchoredQuery {
            q_perp,
            q_par,
            jq_par,
            norm_perp: norm_perp_sq.sqrt(),
            norm_par: norm_par_sq.sqrt(),
        })
    }
}

#[derive(Clone, Debug)]
pub struct AnchoredQuery {
    pub q_perp: Vec<f32>,
    pub q_par: Vec<f32>,
    pub jq_par: Vec<f32>,
    pub norm_perp: f64,
    pub norm_par: f64,
}

impl AnchoredQuery {
    /// Exact unnormalized anchored score `S_lambda(q, y) = lambda_perp * c + lambda_par * sqrt(a^2 + b^2)`.
    #[inline]
    pub fn score_candidate(&self, y: &[f32], lambda_perp: f64, lambda_par: f64) -> (f64, f64, f64, f64) {
        let c = dot_f64(&self.q_perp, y);
        let a = dot_f64(&self.q_par, y);
        let b = dot_f64(&self.jq_par, y);
        let s = lambda_perp * c + lambda_par * a.hypot(b);
        (s, c, a, b)
    }

    /// Exact normalized two-band anchored cosine: divides by invariant query norm
    /// `sqrt(lambda_perp^2 ||q_perp||^2 + lambda_par^2 ||q_par||^2)` and `||y||_2`.
    #[inline]
    pub fn score_candidate_normalized(&self, y_unit: &[f32], lambda_perp: f64, lambda_par: f64) -> f64 {
        let (raw, _, _, _) = self.score_candidate(y_unit, lambda_perp, lambda_par);
        let q_norm = (lambda_perp * self.norm_perp).hypot(lambda_par * self.norm_par).max(1e-12);
        raw / q_norm
    }

    /// Synthesizes unit directional vector for angle `theta` along the local orbital cone:
    /// `q_dir(theta) = norm(lambda_perp * q_perp + lambda_par * (cos(theta) * q_par + sin(theta) * jq_par))`.
    pub fn build_directional_query(&self, theta: f64, lambda_perp: f64, lambda_par: f64, out: &mut [f32]) {
        let lc = lambda_par * theta.cos();
        let ls = lambda_par * theta.sin();
        let q_norm = (lambda_perp * self.norm_perp).hypot(lambda_par * self.norm_par).max(1e-12);
        let inv = q_norm.recip();
        for (dst, ((&p, &a), &b)) in out
            .iter_mut()
            .zip(self.q_perp.iter().zip(self.q_par.iter()).zip(self.jq_par.iter()))
        {
            *dst = ((lambda_perp * (p as f64) + lc * (a as f64) + ls * (b as f64)) * inv) as f32;
        }
    }
}

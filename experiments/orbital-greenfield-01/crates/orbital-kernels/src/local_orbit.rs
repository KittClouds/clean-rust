use serde::{Deserialize, Serialize};

use crate::orbit::{dot_f64, SubspaceComplexStructure};

/// Localized orbital transform:
/// `R = I + V (cos(theta) * I_k + sin(theta) * J_k - I_k) V^T`.
/// Leaves all components orthogonal to `V` unmodified and preserves unit norms.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct LocalOrbitalTransform {
    pub theta_rad: f64,
    pub structure: SubspaceComplexStructure,
}

impl LocalOrbitalTransform {
    /// Applies `R x` in `O(D*k + k^2)` operations without materializing `D x D`.
    pub fn apply(&self, x: &[f32]) -> Vec<f32> {
        let k = self.structure.rank;
        let dim = self.structure.dim.min(x.len());
        let mut proj = vec![0.0_f64; k];
        for (i, &xi_f) in x.iter().enumerate().take(dim) {
            let xi = xi_f as f64;
            let basis_row = &self.structure.basis[i * k..(i + 1) * k];
            for (p, &b) in proj.iter_mut().zip(basis_row) {
                *p += b * xi;
            }
        }
        let cos_m1 = self.theta_rad.cos() - 1.0;
        let sin_t = self.theta_rad.sin();

        let mut delta = vec![0.0_f64; k];
        for (r, d_r) in delta.iter_mut().enumerate() {
            let j_row = &self.structure.j_sub[r * k..(r + 1) * k];
            let j_proj: f64 = j_row.iter().zip(proj.iter()).map(|(&j, &p)| j * p).sum();
            *d_r = cos_m1 * proj[r] + sin_t * j_proj;
        }

        let mut out = x.to_vec();
        for (i, out_i) in out.iter_mut().enumerate().take(dim) {
            let basis_row = &self.structure.basis[i * k..(i + 1) * k];
            let add: f64 = basis_row.iter().zip(delta.iter()).map(|(&b, &d)| b * d).sum();
            *out_i = (*out_i as f64 + add) as f32;
        }
        out
    }

    /// Relation participation coefficient `p_r(x) = ||V^T x||^2 / ||x||^2`.
    pub fn participation_coeff(&self, x: &[f32]) -> f64 {
        let norm_sq = dot_f64(x, x).max(1e-12);
        let k = self.structure.rank;
        let dim = self.structure.dim.min(x.len());
        let mut p_sq = 0.0_f64;
        for r in 0..k {
            let mut c = 0.0;
            for (i, &xi_f) in x.iter().enumerate().take(dim) {
                c += self.structure.basis[i * k + r] * (xi_f as f64);
            }
            p_sq += c * c;
        }
        (p_sq / norm_sq).clamp(0.0, 1.0)
    }
}

use serde::{Deserialize, Serialize};

/// Evaluates `a . b` in f64 for high numerical precision.
#[inline]
pub fn dot_f64(a: &[f32], b: &[f32]) -> f64 {
    a.iter()
        .zip(b.iter())
        .map(|(&x, &y)| (x as f64) * (y as f64))
        .sum()
}

/// Evaluates `(cos theta * x + sin theta * jx) . y` directly in real coordinates.
#[inline]
pub fn phase_conditioned_dot(x: &[f32], jx: &[f32], y: &[f32], theta: f64) -> f64 {
    let a = dot_f64(x, y);
    let b = dot_f64(jx, y);
    a * theta.cos() + b * theta.sin()
}

/// Exact projective similarity `s_H(x, y) = sqrt((x.y)^2 + ((Jx).y)^2)` without complex buffers.
#[inline]
pub fn projective_similarity(x: &[f32], jx: &[f32], y: &[f32]) -> f64 {
    let a = dot_f64(x, y);
    let b = dot_f64(jx, y);
    a.hypot(b)
}

/// Applies the canonical adjacent-pair complex structure `J_0`:
/// `(x_{2j}, x_{2j+1}) -> (-x_{2j+1}, x_{2j})`.
pub fn apply_canonical_j(x: &[f32]) -> Vec<f32> {
    let mut out = vec![0.0_f32; x.len()];
    for j in 0..(x.len() / 2) {
        out[2 * j] = -x[2 * j + 1];
        out[2 * j + 1] = x[2 * j];
    }
    if x.len() % 2 == 1 {
        out[x.len() - 1] = 0.0;
    }
    out
}

/// Normalizes a vector in f64 into unit length f32.
pub fn normalize_f32(x: &[f32]) -> Vec<f32> {
    let n: f64 = x.iter().map(|&v| (v as f64) * (v as f64)).sum::<f64>().sqrt();
    if !n.is_finite() || n <= 1e-12 {
        let mut z = vec![0.0_f32; x.len().max(1)];
        z[0] = 1.0;
        return z;
    }
    let inv = n.recip();
    x.iter().map(|&v| ((v as f64) * inv) as f32).collect()
}

/// Subspace-factorized or full-space orthogonal complex structure:
/// `J = V J_k V^T` on active subspace (or full orthogonal matrix if `k == D`).
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct SubspaceComplexStructure {
    pub dim: usize,
    pub rank: usize,
    /// Orthonormal columns stored row-major `dim x rank` (`basis[i * rank + r]`).
    pub basis: Vec<f64>,
    /// Skew-symmetric orthogonal `rank x rank` operator `J_k` satisfying `J_k^T = -J_k`, `J_k^2 = -I_k`.
    pub j_sub: Vec<f64>,
}

impl SubspaceComplexStructure {
    /// Applies `J` (within active subspace) to vector `x`: `x -> V (J_k (V^T x))`.
    pub fn apply(&self, x: &[f32]) -> Vec<f32> {
        let mut proj = vec![0.0_f64; self.rank];
        for (i, &xi_f) in x.iter().enumerate().take(self.dim) {
            let xi = xi_f as f64;
            let basis_row = &self.basis[i * self.rank..(i + 1) * self.rank];
            for (p, &b) in proj.iter_mut().zip(basis_row) {
                *p += b * xi;
            }
        }
        let mut rot = vec![0.0_f64; self.rank];
        for (r, rot_r) in rot.iter_mut().enumerate() {
            let j_row = &self.j_sub[r * self.rank..(r + 1) * self.rank];
            *rot_r = j_row.iter().zip(proj.iter()).map(|(&j, &p)| j * p).sum();
        }
        let mut out = vec![0.0_f32; self.dim];
        for (i, out_i) in out.iter_mut().enumerate() {
            let basis_row = &self.basis[i * self.rank..(i + 1) * self.rank];
            let acc: f64 = basis_row.iter().zip(rot.iter()).map(|(&b, &rt)| b * rt).sum();
            *out_i = acc as f32;
        }
        out
    }

    /// Computes `(||J_k + J_k^T||_F, ||J_k^2 + I_k||_F, ||V^T V - I_k||_F)` diagnostics.
    pub fn constraint_residuals(&self) -> (f64, f64, f64) {
        let k = self.rank;
        let mut skew_sq = 0.0;
        let mut j2_sq = 0.0;
        for i in 0..k {
            for j in 0..k {
                let s = self.j_sub[i * k + j] + self.j_sub[j * k + i];
                skew_sq += s * s;

                let mut prod = 0.0;
                for m in 0..k {
                    prod += self.j_sub[i * k + m] * self.j_sub[m * k + j];
                }
                let target = if i == j { -1.0 } else { 0.0 };
                let diff = prod - target;
                j2_sq += diff * diff;
            }
        }
        let mut vtv_sq = 0.0;
        for a in 0..k {
            for b in 0..k {
                let mut acc = 0.0;
                for d in 0..self.dim {
                    acc += self.basis[d * k + a] * self.basis[d * k + b];
                }
                let target = if a == b { 1.0 } else { 0.0 };
                let diff = acc - target;
                vtv_sq += diff * diff;
            }
        }
        (skew_sq.sqrt(), j2_sq.sqrt(), vtv_sq.sqrt())
    }
}

/// Analytical shared rotation angle `theta = atan2(sum (Jx_i).y_i, sum x_i.y_i)`.
pub fn fit_shared_angle<'a>(pairs: impl IntoIterator<Item = (&'a [f32], &'a [f32], &'a [f32])>) -> f64 {
    let mut a_sum = 0.0_f64;
    let mut b_sum = 0.0_f64;
    for (x, jx, y) in pairs {
        a_sum += dot_f64(x, y);
        b_sum += dot_f64(jx, y);
    }
    b_sum.atan2(a_sum)
}

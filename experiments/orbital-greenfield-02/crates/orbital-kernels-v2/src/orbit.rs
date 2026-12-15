use serde::{Deserialize, Serialize};

#[inline]
pub fn dot_f64(a: &[f32], b: &[f32]) -> f64 {
    a.iter().zip(b.iter()).map(|(&x, &y)| (x as f64) * (y as f64)).sum()
}

#[inline]
pub fn projective_similarity(x: &[f32], jx: &[f32], y: &[f32]) -> f64 {
    dot_f64(x, y).hypot(dot_f64(jx, y))
}

pub fn apply_canonical_j(x: &[f32]) -> Vec<f32> {
    let mut out = vec![0.0_f32; x.len()];
    for j in 0..(x.len() / 2) {
        out[2 * j] = -x[2 * j + 1];
        out[2 * j + 1] = x[2 * j];
    }
    out
}

pub fn normalize_f32(x: &[f32]) -> Vec<f32> {
    let n = dot_f64(x, x).sqrt();
    if !n.is_finite() || n <= 1e-12 {
        let mut z = vec![0.0_f32; x.len().max(1)];
        z[0] = 1.0;
        return z;
    }
    let inv = n.recip();
    x.iter().map(|&v| ((v as f64) * inv) as f32).collect()
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct SubspaceComplexStructure {
    pub dim: usize,
    pub rank: usize,
    pub basis: Vec<f64>,
    pub j_sub: Vec<f64>,
}

impl SubspaceComplexStructure {
    pub fn apply(&self, x: &[f32]) -> Vec<f32> {
        let mut proj = vec![0.0_f64; self.rank];
        for (i, &xi_f) in x.iter().enumerate().take(self.dim) {
            let xi = xi_f as f64;
            let row = &self.basis[i * self.rank..(i + 1) * self.rank];
            for (p, &b) in proj.iter_mut().zip(row) {
                *p += b * xi;
            }
        }
        let mut rot = vec![0.0_f64; self.rank];
        for (r, rot_r) in rot.iter_mut().enumerate() {
            let row = &self.j_sub[r * self.rank..(r + 1) * self.rank];
            *rot_r = row.iter().zip(proj.iter()).map(|(&j, &p)| j * p).sum();
        }
        let mut out = vec![0.0_f32; self.dim];
        for (i, out_i) in out.iter_mut().enumerate() {
            let row = &self.basis[i * self.rank..(i + 1) * self.rank];
            let acc: f64 = row.iter().zip(rot.iter()).map(|(&b, &rt)| b * rt).sum();
            *out_i = acc as f32;
        }
        out
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct LocalOrbitalTransform {
    pub theta_rad: f64,
    pub structure: SubspaceComplexStructure,
}

impl LocalOrbitalTransform {
    pub fn apply(&self, x: &[f32]) -> Vec<f32> {
        let k = self.structure.rank;
        let dim = self.structure.dim.min(x.len());
        let mut proj = vec![0.0_f64; k];
        for (i, &xi_f) in x.iter().enumerate().take(dim) {
            let xi = xi_f as f64;
            let row = &self.structure.basis[i * k..(i + 1) * k];
            for (p, &b) in proj.iter_mut().zip(row) {
                *p += b * xi;
            }
        }
        let cos_m1 = self.theta_rad.cos() - 1.0;
        let sin_t = self.theta_rad.sin();
        let mut delta = vec![0.0_f64; k];
        for (r, dr) in delta.iter_mut().enumerate() {
            let row = &self.structure.j_sub[r * k..(r + 1) * k];
            let jp: f64 = row.iter().zip(proj.iter()).map(|(&j, &p)| j * p).sum();
            *dr = cos_m1 * proj[r] + sin_t * jp;
        }
        let mut out = x.to_vec();
        for (i, out_i) in out.iter_mut().enumerate().take(dim) {
            let row = &self.structure.basis[i * k..(i + 1) * k];
            let add: f64 = row.iter().zip(delta.iter()).map(|(&b, &d)| b * d).sum();
            *out_i = (*out_i as f64 + add) as f32;
        }
        out
    }
}

/// General subspace affine/shift-plus-rotation operator supporting BOTH
/// exact complement-preserving block normalization (`x_perp + V (||p||/||z||) z`)
/// and global normalization modes (`normalize(x + V(R_k p - p + b_r))`).
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct SubspaceShiftRotation {
    pub dim: usize,
    pub rank: usize,
    /// Orthonormal active columns `dim x rank` (`basis[i * rank + r]`).
    pub basis: Vec<f64>,
    /// Linear `rank x rank` map `m_sub` inside active block (`R_k` or `W_k`).
    pub m_sub: Vec<f64>,
    /// Optional local shift vector `b_r` of length `rank`.
    pub shift_sub: Vec<f64>,
}

impl SubspaceShiftRotation {
    /// Block-normalized: leaves `x_perp` and total unit norm exact (`||z||>0`),
    /// returning pure `x` if active energy `||p|| == 0` or `||z|| <= 1e-12`.
    pub fn apply_block_normalized(&self, x: &[f32]) -> Vec<f32> {
        let k = self.rank;
        let dim = self.dim.min(x.len());
        let mut p = vec![0.0_f64; k];
        for (i, &xi_f) in x.iter().enumerate().take(dim) {
            let xi = xi_f as f64;
            let row = &self.basis[i * k..(i + 1) * k];
            for (pr, &b) in p.iter_mut().zip(row) {
                *pr += b * xi;
            }
        }
        let p_norm = p.iter().map(|&v| v * v).sum::<f64>().sqrt();
        if p_norm <= 1e-12 {
            return x.to_vec();
        }
        let mut z = vec![0.0_f64; k];
        for (r, zr) in z.iter_mut().enumerate() {
            let row = &self.m_sub[r * k..(r + 1) * k];
            let lin: f64 = row.iter().zip(p.iter()).map(|(&m, &pv)| m * pv).sum();
            *zr = lin + self.shift_sub[r];
        }
        let z_norm = z.iter().map(|&v| v * v).sum::<f64>().sqrt();
        if z_norm <= 1e-12 {
            return x.to_vec();
        }
        let scale = p_norm / z_norm;
        let mut delta = vec![0.0_f64; k];
        for r in 0..k {
            delta[r] = scale * z[r] - p[r];
        }
        let mut out = x.to_vec();
        for (i, out_i) in out.iter_mut().enumerate().take(dim) {
            let row = &self.basis[i * k..(i + 1) * k];
            let add: f64 = row.iter().zip(delta.iter()).map(|(&b, &d)| b * d).sum();
            *out_i = (*out_i as f64 + add) as f32;
        }
        out
    }

    pub fn apply_globally_normalized(&self, x: &[f32]) -> Vec<f32> {
        let k = self.rank;
        let dim = self.dim.min(x.len());
        let mut p = vec![0.0_f64; k];
        for (i, &xi_f) in x.iter().enumerate().take(dim) {
            let xi = xi_f as f64;
            let row = &self.basis[i * k..(i + 1) * k];
            for (pr, &b) in p.iter_mut().zip(row) {
                *pr += b * xi;
            }
        }
        let mut delta = vec![0.0_f64; k];
        for (r, dr) in delta.iter_mut().enumerate() {
            let row = &self.m_sub[r * k..(r + 1) * k];
            let lin: f64 = row.iter().zip(p.iter()).map(|(&m, &pv)| m * pv).sum();
            *dr = lin + self.shift_sub[r] - p[r];
        }
        let mut out = x.to_vec();
        for (i, out_i) in out.iter_mut().enumerate().take(dim) {
            let row = &self.basis[i * k..(i + 1) * k];
            let add: f64 = row.iter().zip(delta.iter()).map(|(&b, &d)| b * d).sum();
            *out_i = (*out_i as f64 + add) as f32;
        }
        normalize_f32(&out)
    }
}

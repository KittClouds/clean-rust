use serde::{Deserialize, Serialize};
use thiserror::Error;

#[derive(Debug, Error)]
pub enum SidecarError {
    #[error("dimension mismatch: expected {expected}, got {got}")]
    DimensionMismatch { expected: usize, got: usize },
    #[error("invalid spatial coordinate norm or non-finite value")]
    InvalidCoordinate,
}

/// IEEE-754 f32 -> f16 truncation/rounding into u16 (matching Transit/Orbital helpers).
#[inline]
pub fn f32_to_f16_bits(val: f32) -> u16 {
    let bits = val.to_bits();
    let sign = ((bits >> 16) & 0x8000) as u16;
    let exp = ((bits >> 23) & 0xff) as i32;
    let mant = bits & 0x007f_ffff;
    if exp == 0xff {
        return if mant == 0 {
            sign | 0x7c00
        } else {
            sign | 0x7e00
        };
    }
    let exp16 = exp - 127 + 15;
    if exp16 >= 31 {
        return sign | 0x7c00;
    }
    if exp16 <= 0 {
        if exp16 < -10 {
            return sign;
        }
        let m = (mant | 0x0080_0000) >> (14 - exp16);
        return sign | (m as u16);
    }
    sign | ((exp16 as u16) << 10) | ((mant >> 13) as u16)
}

#[inline]
pub fn f16_bits_to_f32(bits: u16) -> f32 {
    let sign = ((bits & 0x8000) as u32) << 16;
    let exp = ((bits >> 10) & 0x1f) as u32;
    let mant = (bits & 0x03ff) as u32;
    if exp == 0 {
        if mant == 0 {
            return f32::from_bits(sign);
        }
        let mut e = 127 - 14;
        let mut m = mant;
        while (m & 0x0400) == 0 {
            m <<= 1;
            e -= 1;
        }
        m &= 0x03ff;
        return f32::from_bits(sign | (e << 23) | (m << 13));
    }
    if exp == 31 {
        return f32::from_bits(sign | 0x7f80_0000 | (mant << 13));
    }
    f32::from_bits(sign | ((exp + 127 - 15) << 23) | (mant << 13))
}

/// Compact FP16 structural sidecar storing independent Lorentz hyperboloid
/// coordinates `p = (x_0, x_1, ..., x_k)` with `k` spatial dimensions
/// (`2 * (k + 1)` bytes per object). Zero semantic coordinate duplication.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct StructuralSidecarF16 {
    pub num_items: usize,
    pub spatial_dim: usize,
    pub coord_dim: usize, // spatial_dim + 1
    pub data_f16: Vec<u16>,
    pub curvature_kappa: f32,
}

impl StructuralSidecarF16 {
    pub fn from_spatial_f32(
        spatial_flat: &[f32],
        num_items: usize,
        spatial_dim: usize,
        curvature_kappa: f32,
    ) -> Result<Self, SidecarError> {
        if spatial_flat.len() != num_items * spatial_dim {
            return Err(SidecarError::DimensionMismatch {
                expected: num_items * spatial_dim,
                got: spatial_flat.len(),
            });
        }
        let coord_dim = spatial_dim + 1;
        let mut data_f16 = Vec::with_capacity(num_items * coord_dim);
        for row in 0..num_items {
            let sl = &spatial_flat[row * spatial_dim..(row + 1) * spatial_dim];
            let mut norm_sq = 0.0_f64;
            for &v in sl {
                if !v.is_finite() {
                    return Err(SidecarError::InvalidCoordinate);
                }
                norm_sq += (v as f64) * (v as f64);
            }
            let x0 = (1.0 + norm_sq).sqrt() as f32;
            data_f16.push(f32_to_f16_bits(x0));
            for &v in sl {
                data_f16.push(f32_to_f16_bits(v));
            }
        }
        Ok(Self {
            num_items,
            spatial_dim,
            coord_dim,
            data_f16,
            curvature_kappa,
        })
    }

    pub fn raw_bytes(&self) -> usize {
        self.data_f16.len() * 2
    }

    /// Scan all objects with query-side Lorentz J-transformed vector
    /// `J q = (-q_0, q_1, ..., q_k)`, returning monotonic Lorentz inner-product
    /// scores `-<p_i, q>_L = -(J q)^T p_i` (smaller = closer, or negated = higher).
    pub fn scan_lorentz_neg_inner(&self, jq_f32: &[f32], out_scores: &mut Vec<f32>) -> Result<(), SidecarError> {
        if jq_f32.len() != self.coord_dim {
            return Err(SidecarError::DimensionMismatch {
                expected: self.coord_dim,
                got: jq_f32.len(),
            });
        }
        out_scores.clear();
        out_scores.reserve(self.num_items);
        let d = self.coord_dim;
        for i in 0..self.num_items {
            let base = i * d;
            let mut acc = 0.0_f32;
            for (slot, &jq_val) in jq_f32.iter().enumerate().take(d) {
                acc += f16_bits_to_f32(self.data_f16[base + slot]) * jq_val;
            }
            // <p, q>_L = (J q)^T p, and cosh(k d_H) = -<p, q>_L -> larger inner = closer!
            // Return negative cosh approximation (-cosh) or raw <p, q>_L (monotone increasing similarity)
            out_scores.push(acc);
        }
        Ok(())
    }

    /// Exact calibrated distance similarity `1 / (1 + d_H(p_i, q))`
    pub fn scan_lorentz_distance_utility(&self, jq_f32: &[f32], out_scores: &mut Vec<f32>) -> Result<(), SidecarError> {
        if jq_f32.len() != self.coord_dim {
            return Err(SidecarError::DimensionMismatch {
                expected: self.coord_dim,
                got: jq_f32.len(),
            });
        }
        out_scores.clear();
        out_scores.reserve(self.num_items);
        let d = self.coord_dim;
        let inv_k = 1.0_f32 / self.curvature_kappa.abs().max(1e-6);
        for i in 0..self.num_items {
            let base = i * d;
            let mut acc = 0.0_f32;
            for (slot, &jq_val) in jq_f32.iter().enumerate().take(d) {
                acc += f16_bits_to_f32(self.data_f16[base + slot]) * jq_val;
            }
            let cosh_val = (-acc).max(1.0_f32);
            let dh = cosh_val.acosh() * inv_k;
            out_scores.push(1.0_f32 / (1.0_f32 + dh));
        }
        Ok(())
    }
}

/// Compiles an ambient structural spatial vector `v` (or `(h, unit_u)`)
/// into the `J`-flipped Lorentz query `J q = (-cosh(r), sinh(r) u)` so
/// ordinary linear dot `(J q)^T p` evaluates `<p, q>_L` directly.
pub struct LorentzQueryCompiler;

impl LorentzQueryCompiler {
    pub fn compile_from_spatial(v: &[f32]) -> Vec<f32> {
        let mut norm_sq = 0.0_f64;
        for &x in v {
            norm_sq += (x as f64) * (x as f64);
        }
        let x0 = (1.0 + norm_sq).sqrt() as f32;
        let mut out = Vec::with_capacity(v.len() + 1);
        out.push(-x0); // J sign flip
        out.extend_from_slice(v);
        out
    }

    pub fn compile_from_radius_and_dir(radius: f64, kappa: f64, unit_dir: &[f32]) -> Vec<f32> {
        let r = (kappa * radius).max(0.0);
        let x0 = r.cosh() as f32;
        let sh = r.sinh() as f32;
        let mut out = Vec::with_capacity(unit_dir.len() + 1);
        out.push(-x0);
        for &u in unit_dir {
            out.push(sh * u);
        }
        out
    }
}

/// Exact rooted-tree distance `d_tree(u, v) = depth(u) + depth(v) - 2 * depth(LCA(u, v))`
/// from canonical integer-path slices. Mandatory non-hyperbolic exact control.
#[inline]
pub fn exact_tree_distance(path_u: &[u32], path_v: &[u32]) -> u32 {
    let mut lca = 0usize;
    for (a, b) in path_u.iter().zip(path_v.iter()) {
        if a == b {
            lca += 1;
        } else {
            break;
        }
    }
    (path_u.len() + path_v.len() - 2 * lca) as u32
}

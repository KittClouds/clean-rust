//! Stream I: Query-side warped relational operator `q* = W * L_lambda * f_r(x)`,
//! exact spectral Woodbury `W = (C_T + eta I)^{-1}`, candidate norm sidecars (`FP32` / `FP16`),
//! allocation-free query workspace, and cold TQ4 numerator shortlist + weighted reranking.

use serde::{Deserialize, Serialize};

use orbital_kernels_v2::orbit::dot_f64;

use crate::{FusionError, Result};

/// Exact low-rank Woodbury representation of `W = (C_T + eta * I)^{-1}`:
/// `W v = (1/eta) * v - sum_{k=0..r-1} ((sigma_k / (eta * (sigma_k + eta))) * (u_k . v)) * u_k`.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct WoodburyMetricW {
    pub dim: usize,
    pub rank: usize,
    pub eta: f64,
    pub inv_eta: f64,
    /// Contiguous row-major eigenvectors `[rank * dim]`, row `k` is unit vector `u_k`.
    pub u_rows: Vec<f64>,
    /// Precomputed `sigma_k / (eta * (sigma_k + eta))` for each mode `k`.
    pub woodbury_scale: Vec<f64>,
}

impl WoodburyMetricW {
    pub fn from_eigen(dim: usize, eta: f64, eigvecs_row_major: Vec<f64>, eigvals: &[f64]) -> Result<Self> {
        let rank = eigvals.len();
        if eigvecs_row_major.len() != rank * dim {
            return Err(FusionError::DimMismatch {
                expected: rank * dim,
                got: eigvecs_row_major.len(),
            });
        }
        if eta <= 0.0 || !eta.is_finite() {
            return Err(FusionError::InvalidInput("eta must be positive finite".into()));
        }
        let inv_eta = eta.recip();
        let woodbury_scale = eigvals
            .iter()
            .map(|&s| {
                let s_pos = s.max(0.0);
                s_pos * inv_eta / (s_pos + eta)
            })
            .collect();
        Ok(Self {
            dim,
            rank,
            eta,
            inv_eta,
            u_rows: eigvecs_row_major,
            woodbury_scale,
        })
    }

    /// Allocation-free `out = W * v`, using `proj_buf` (`len >= self.rank`).
    #[inline]
    pub fn apply_into(&self, v: &[f64], out: &mut [f64], proj_buf: &mut [f64]) {
        for (k, pk) in proj_buf[..self.rank].iter_mut().enumerate() {
            let u = &self.u_rows[k * self.dim..(k + 1) * self.dim];
            let dot: f64 = u.iter().zip(v.iter()).map(|(&ui, &vi)| ui * vi).sum();
            *pk = dot * self.woodbury_scale[k];
        }
        let inv_eta = self.inv_eta;
        for (i, &vi) in v.iter().enumerate() {
            out[i] = vi * inv_eta;
        }
        for (k, &wk) in proj_buf[..self.rank].iter().enumerate() {
            if wk.abs() <= 1e-18 {
                continue;
            }
            let u = &self.u_rows[k * self.dim..(k + 1) * self.dim];
            for (o, &ui) in out.iter_mut().zip(u.iter()) {
                *o -= wk * ui;
            }
        }
    }

    /// Computes candidate norm `sqrt(y^T W y)` cleanly without forming W dense.
    #[inline]
    pub fn candidate_w_norm(&self, y: &[f32]) -> f64 {
        let mut norm_sq = self.inv_eta * dot_f64(y, y);
        for k in 0..self.rank {
            let u = &self.u_rows[k * self.dim..(k + 1) * self.dim];
            let dot: f64 = u.iter().zip(y.iter()).map(|(&ui, &yi)| ui * (yi as f64)).sum();
            norm_sq -= self.woodbury_scale[k] * dot * dot;
        }
        norm_sq.max(1e-15).sqrt()
    }
}

/// Shift-plus-rotation relation transform inside orthonormal basis `V` (`rank * dim` row-major).
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RelationalSubspaceModel {
    pub dim: usize,
    pub rank: usize,
    pub relation_names: Vec<String>,
    /// Shared orthonormal basis `V` stored as `rank` contiguous rows of length `dim`.
    pub basis_rows: Vec<f64>,
    /// Per-relation `[rank * rank]` rotation matrices (row-major).
    pub r_mats: Vec<Vec<f64>>,
    /// Per-relation `[rank]` bias shifts inside `V`.
    pub b_shifts: Vec<Vec<f64>>,
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct TwoBandWeights {
    pub lambda_par: f64,
    pub lambda_perp: f64,
}

impl Default for TwoBandWeights {
    fn default() -> Self {
        Self {
            lambda_par: 1.0,
            lambda_perp: 1.0,
        }
    }
}

/// Zero-allocation reusable workspace for `FusionQueryPreparer`.
pub struct FusionWorkspace {
    pub dim: usize,
    pub rank_v: usize,
    pub rank_w: usize,
    pub p: Vec<f64>,
    pub tp: Vec<f64>,
    pub l_vec: Vec<f64>,
    pub q_star: Vec<f64>,
    pub w_proj: Vec<f64>,
    pub q_unit_f32: Vec<f32>,
}

impl FusionWorkspace {
    pub fn new(dim: usize, rank_v: usize, rank_w: usize) -> Self {
        Self {
            dim,
            rank_v,
            rank_w,
            p: vec![0.0; rank_v],
            tp: vec![0.0; rank_v],
            l_vec: vec![0.0; dim],
            q_star: vec![0.0; dim],
            w_proj: vec![0.0; rank_w],
            q_unit_f32: vec![0.0; dim],
        }
    }
}

#[derive(Clone, Debug)]
pub struct PreparedWarpedQuery {
    /// Unit-normalized Euclidean search vector `q_star / ||q_star||_2` for unmodified TQ4 scanning.
    pub q_unit: Vec<f32>,
    /// Raw `q_star = W * L_lambda * f_r(x)` magnitude `||q_star||_2` (`s_W_num(x, y) = ||q_star||_2 * (q_unit . y)`).
    pub q_star_l2_norm: f64,
    /// `||L_lambda z||_W = sqrt(z_lambda^T W z_lambda)` denominator for exact weighted cosine `s_W`.
    pub z_w_norm: f64,
    /// Participation `||P_V x||_2^2` observed before applying transform.
    pub participation: f64,
}

impl RelationalSubspaceModel {
    /// Prepares fused `q* = W * L_lambda * normalize_unit(f_r(x))` without heap allocation inside workspace.
    /// When `use_transform` is false, uses raw `x` directly (still decomposing along `V` if `two_band` differs from 1,1).
    pub fn prepare_into(
        &self,
        x: &[f32],
        rel_idx: Option<usize>,
        weights: TwoBandWeights,
        metric_w: Option<&WoodburyMetricW>,
        ws: &mut FusionWorkspace,
    ) -> (f64, f64, f64) {
        let d = self.dim;
        let k = self.rank;

        // 1. p = V * x and participation ||p||^2
        let mut part = 0.0_f64;
        for (c, pc) in ws.p[..k].iter_mut().enumerate() {
            let v_row = &self.basis_rows[c * d..(c + 1) * d];
            let dot: f64 = v_row.iter().zip(x.iter()).map(|(&vb, &xi)| vb * (xi as f64)).sum();
            *pc = dot;
            part += dot * dot;
        }

        // 2. z = f_r(x) = normalize(x + V^T (tp - p))
        if let Some(ri) = rel_idx {
            let r_mat = &self.r_mats[ri];
            let b_vec = &self.b_shifts[ri];
            for r in 0..k {
                let r_row = &r_mat[r * k..(r + 1) * k];
                let mut acc = b_vec[r];
                for (&rm, &pc) in r_row.iter().zip(ws.p[..k].iter()) {
                    acc += rm * pc;
                }
                ws.tp[r] = acc;
            }
        } else {
            ws.tp[..k].copy_from_slice(&ws.p[..k]);
        }

        // Accumulate x + V^T (tp - p) and compute its norm
        for (dst, &src) in ws.l_vec[..d].iter_mut().zip(x.iter()) {
            *dst = src as f64;
        }
        for c in 0..k {
            let delta = ws.tp[c] - ws.p[c];
            if delta.abs() <= 1e-18 {
                continue;
            }
            let v_row = &self.basis_rows[c * d..(c + 1) * d];
            for (lv, &vb) in ws.l_vec.iter_mut().zip(v_row.iter()) {
                *lv += delta * vb;
            }
        }
        let z_norm = ws.l_vec.iter().map(|&v| v * v).sum::<f64>().sqrt().max(1e-12);
        let z_inv = z_norm.recip();
        for lv in &mut ws.l_vec {
            *lv *= z_inv;
        }

        // 3. Apply two-band weighting L_lambda on normalized z:
        //    L_lambda z = lambda_perp * z + (lambda_par - lambda_perp) * V^T (V z)
        //    Wait: since z already came from normalized(x + V^T(tp-p)), (V z) = tp * z_inv!
        let diff_lam = weights.lambda_par - weights.lambda_perp;
        for lv in &mut ws.l_vec {
            *lv *= weights.lambda_perp;
        }
        if diff_lam.abs() > 1e-18 {
            for c in 0..k {
                let vz_c = ws.tp[c] * z_inv;
                let coeff = diff_lam * vz_c;
                let v_row = &self.basis_rows[c * d..(c + 1) * d];
                for (lv, &vb) in ws.l_vec.iter_mut().zip(v_row.iter()) {
                    *lv += coeff * vb;
                }
            }
        }

        // 4. Apply W (or identity if None): q_star = W * l_vec, z_w_norm = sqrt(l_vec . q_star)
        if let Some(w) = metric_w {
            w.apply_into(&ws.l_vec, &mut ws.q_star, &mut ws.w_proj);
        } else {
            ws.q_star.copy_from_slice(&ws.l_vec);
        }
        let z_w_norm_sq: f64 = ws.l_vec.iter().zip(ws.q_star.iter()).map(|(&a, &b)| a * b).sum();
        let z_w_norm = z_w_norm_sq.max(1e-15).sqrt();
        let q_star_l2_norm = ws.q_star.iter().map(|&v| v * v).sum::<f64>().sqrt().max(1e-15);
        let q_inv = q_star_l2_norm.recip();
        for (dst, &src) in ws.q_unit_f32.iter_mut().zip(ws.q_star.iter()) {
            *dst = (src * q_inv) as f32;
        }
        (part, q_star_l2_norm, z_w_norm)
    }
}

/// Exact IEEE-754 binary16 bit conversions (no external crate needed).
#[inline]
pub fn f32_to_f16_bits(val: f32) -> u16 {
    let bits = val.to_bits();
    let sign = ((bits >> 16) & 0x8000) as u16;
    let exp = ((bits >> 23) & 0xff) as i32;
    let mant = bits & 0x7fffff;
    if exp == 255 {
        return sign | 0x7c00 | if mant != 0 { 0x0200 } else { 0 };
    }
    let exp16 = exp - 127 + 15;
    if exp16 >= 31 {
        return sign | 0x7c00;
    }
    if exp16 <= 0 {
        if exp16 < -10 {
            return sign;
        }
        let m = (mant | 0x800000) >> (14 - exp16);
        return sign | (m as u16);
    }
    sign | ((exp16 as u16) << 10) | ((mant >> 13) as u16)
}

#[inline]
pub fn f16_bits_to_f32(h: u16) -> f32 {
    let sign = ((h & 0x8000) as u32) << 16;
    let exp = ((h >> 10) & 0x1f) as u32;
    let mant = (h & 0x03ff) as u32;
    if exp == 0 {
        if mant == 0 {
            return f32::from_bits(sign);
        }
        let mut e = 127_u32 - 14;
        let mut m = mant << 13;
        while (m & 0x0080_0000) == 0 {
            m <<= 1;
            e -= 1;
        }
        m &= 0x007f_ffff;
        return f32::from_bits(sign | (e << 23) | m);
    }
    if exp == 31 {
        return f32::from_bits(sign | (0xff << 23) | (mant << 13));
    }
    let e = exp + (127 - 15);
    f32::from_bits(sign | (e << 23) | (mant << 13))
}

#[derive(Clone, Debug)]
pub enum CandidateNormSidecar {
    Fp32(Vec<f32>),
    Fp16(Vec<u16>),
}

impl CandidateNormSidecar {
    pub fn from_woodbury(w: &WoodburyMetricW, normalized_vectors_flat: &[f32], fp16: bool) -> Self {
        let d = w.dim;
        let n = normalized_vectors_flat.len() / d;
        if fp16 {
            let mut vals = Vec::with_capacity(n);
            for r in 0..n {
                let ny = w.candidate_w_norm(&normalized_vectors_flat[r * d..(r + 1) * d]);
                vals.push(f32_to_f16_bits(ny as f32));
            }
            Self::Fp16(vals)
        } else {
            let mut vals = Vec::with_capacity(n);
            for r in 0..n {
                let ny = w.candidate_w_norm(&normalized_vectors_flat[r * d..(r + 1) * d]);
                vals.push(ny as f32);
            }
            Self::Fp32(vals)
        }
    }

    #[inline]
    pub fn get(&self, row: usize) -> f64 {
        match self {
            Self::Fp32(v) => v[row] as f64,
            Self::Fp16(v) => f16_bits_to_f32(v[row]) as f64,
        }
    }

    pub fn byte_len(&self) -> usize {
        match self {
            Self::Fp32(v) => v.len() * 4,
            Self::Fp16(v) => v.len() * 2,
        }
    }
}

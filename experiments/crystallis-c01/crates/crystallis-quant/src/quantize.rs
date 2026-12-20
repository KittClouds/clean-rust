use half::f16;
use rayon::prelude::*;
use serde::{Deserialize, Serialize};

use crystallis_core::F32LinearWeight;

use crate::codebook::{CodebookKind, ScalarCodebook};
use crate::rotation::{SignedBlockHadamard, SplitMix64};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum ScaleOptMode {
    /// Initial RMS (for Lloyd-Max) or AbsMax (for Uniform).
    DirectInitial,
    /// Alternating centroid assignment and exact MSE scale `a* = (c^T z)/(c^T c)`.
    AlternatingMse,
    /// Alternating diagonal activation-weighted scale `a* = (c^T diag(Sigma_rot) z)/(c^T diag(Sigma_rot) c)`.
    ActivationDiag,
    /// Exact block-covariance scale `a* = (c^T Sigma_rot z)/(c^T Sigma_rot c)` + greedy CD assignment.
    ActivationBlockCov,
}

impl ScaleOptMode {
    pub fn label(self) -> &'static str {
        match self {
            Self::DirectInitial => "direct_initial",
            Self::AlternatingMse => "opt_scale",
            Self::ActivationDiag => "act_diag",
            Self::ActivationBlockCov => "act_block_cov",
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct QuantConfig {
    pub bits: u8,
    pub group_size: usize,
    pub rotate: bool,
    pub codebook_kind: CodebookKind,
    pub scale_mode: ScaleOptMode,
    pub opt_iters: usize,
    pub qjl_residual: bool,
    pub round_scale_to_f16: bool,
    pub seed: u64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct MatrixQuantStats {
    pub weights_count: usize,
    pub groups_count: usize,
    pub relative_mse_initial: f64,
    pub relative_mse_final_f32: f64,
    pub relative_mse_final_f16_scale: f64,
    pub max_abs_weight_before: f64,
    pub max_abs_weight_after_rot: f64,
    pub kurtosis_before: f64,
    pub kurtosis_after_rot: f64,
    pub zero_groups: usize,
    pub degenerate_denoms: usize,
    pub nonfinite_inputs: usize,
    pub mean_opt_iters: f64,
    pub packed_bytes: usize,
}

/// Quantized representation of one dense matrix `[out_dim, in_dim]` in group chunks.
/// Capable of decoding back to reconstructed rotated/unrotated weights for C2-C10 fake-quant eval
/// AND executing direct bit-packed CPU/GPU kernels without full matrix materialization!
#[derive(Clone, Debug)]
pub struct QuantizedLinear {
    pub out_dim: usize,
    pub in_dim: usize,
    pub bits: u8,
    pub group_size: usize,
    pub rotated: bool,
    pub codebook: ScalarCodebook,
    pub scale_mode: ScaleOptMode,
    /// Per-group packed quantized codes:
    /// - 4-bit: 2 indices per byte (lo nibble = even idx, hi nibble = odd idx) -> group_size / 2 bytes/group
    /// - 2-bit: 4 indices per byte (or bit-planes extracted lazily/packed) -> group_size / 4 bytes/group
    /// - 3-bit: dense packed or byte-per-elem for clean decode + bitpacked byte count tracked
    /// - 8-bit: 1 byte per weight
    pub packed_codes: Vec<u8>,
    /// FP16 scale `a*` per group (`[out_dim * (in_dim / group_size)]`)
    pub scales_f16: Vec<u16>,
    /// Optional 1-bit QJL residual correction: signs (`sign(S (z - a c))`) and residual norm (`f16`)
    pub qjl_signs: Option<Vec<u64>>,
    pub qjl_res_norm_f16: Option<Vec<u16>>,
    pub stats: MatrixQuantStats,
}

impl QuantizedLinear {
    pub fn n_groups_per_row(&self) -> usize {
        self.in_dim / self.group_size
    }

    pub fn packed_payload_bytes(&self) -> usize {
        let g = self.out_dim * self.n_groups_per_row();
        let data_bytes = self.out_dim * self.in_dim * (self.bits as usize) / 8;
        let scale_bytes = g * 2;
        let qjl_bytes = if let Some(ref norms) = self.qjl_res_norm_f16 {
            norms.len() * 2 + self.qjl_signs.as_ref().map(|s| s.len() * 8).unwrap_or(0)
        } else {
            0
        };
        data_bytes + scale_bytes + qjl_bytes
    }

    /// Reconstructs the matrix row `[0..in_dim]` into `dst` in the *rotated* basis
    /// (or unrotated basis if `self.rotated == false`) without retaining the full matrix.
    pub fn decode_row_into(&self, row: usize, dst: &mut [f32]) {
        assert_eq!(dst.len(), self.in_dim);
        let ng = self.n_groups_per_row();
        let gsz = self.group_size;
        let cents = &self.codebook.centroids;
        let bits = self.bits;
        let stride_bytes = group_packed_bytes(gsz, bits);
        for g in 0..ng {
            let gi = row * ng + g;
            let scale = f16::from_bits(self.scales_f16[gi]).to_f32();
            let src = &self.packed_codes[gi * stride_bytes..(gi + 1) * stride_bytes];
            let out = &mut dst[g * gsz..(g + 1) * gsz];
            decode_group(src, bits, cents, scale, out);
        }
    }

    /// Returns a dense `[out_dim, in_dim]` weight matrix in the *original* basis (undoing rotation
    /// if rotated) for fake-quant evaluation vs `F32LinearWeight`!
    pub fn reconstruct_unrotated_f32(&self, rot: Option<&SignedBlockHadamard>) -> F32LinearWeight {
        let mut data = vec![0.0f32; self.out_dim * self.in_dim];
        data.par_chunks_mut(self.in_dim)
            .enumerate()
            .for_each(|(row, dst)| {
                self.decode_row_into(row, dst);
                if self.rotated {
                    if let Some(r) = rot {
                        r.inverse_f32(dst);
                    }
                }
            });
        F32LinearWeight {
            out_dim: self.out_dim,
            in_dim: self.in_dim,
            data,
        }
    }

    /// Converts 4-bit or 2-bit packed representation into 2-bit Sign/Magnitude bitplanes
    /// `S0_mask`, `S1_mask`, returning `(sign_words, mag_words, a_f32, b_minus_a_f32)` for §22 kernel.
    pub fn extract_2bit_bitplanes(&self) -> (Vec<u64>, Vec<u64>, f32, f32) {
        assert_eq!(self.bits, 2);
        // Symmetric 2-bit centroids: [-b, -a, +a, +b] mapped to indices 0,1,2,3
        // idx 0 (-b): sign_neg=1, mag=1
        // idx 1 (-a): sign_neg=1, mag=0
        // idx 2 (+a): sign_neg=0, mag=0
        // idx 3 (+b): sign_neg=0, mag=1
        let a = self.codebook.centroids[2].abs();
        let b = self.codebook.centroids[3].abs();
        let n_words = (self.out_dim * self.in_dim) / 64;
        let mut sign_neg = vec![0u64; n_words];
        let mut mag = vec![0u64; n_words];
        let ng = self.n_groups_per_row();
        let gsz = self.group_size;
        let stride = group_packed_bytes(gsz, 2);
        let words_per_grp = gsz / 64;
        for row in 0..self.out_dim {
            for g in 0..ng {
                let gi = row * ng + g;
                let src = &self.packed_codes[gi * stride..(gi + 1) * stride];
                let w_off = gi * words_per_grp;
                for w in 0..words_per_grp {
                    let mut s_word = 0u64;
                    let mut m_word = 0u64;
                    for byte_i in 0..16 {
                        let packed = src[w * 16 + byte_i];
                        for lane in 0..4 {
                            let code = (packed >> (lane * 2)) & 0x3;
                            let bit_pos = byte_i * 4 + lane;
                            if code < 2 {
                                s_word |= 1u64 << bit_pos;
                            }
                            if code == 0 || code == 3 {
                                m_word |= 1u64 << bit_pos;
                            }
                        }
                    }
                    sign_neg[w_off + w] = s_word;
                    mag[w_off + w] = m_word;
                }
            }
        }
        (sign_neg, mag, a, b - a)
    }
}

pub fn group_packed_bytes(group_size: usize, bits: u8) -> usize {
    match bits {
        2 => group_size / 4,
        3 => (group_size * 3) / 8,
        4 => group_size / 2,
        8 => group_size,
        _ => panic!("unsupported bits {bits}"),
    }
}

pub fn pack_group_codes(codes: &[u8], bits: u8, out: &mut [u8]) {
    match bits {
        8 => out.copy_from_slice(codes),
        4 => {
            for (dst, pair) in out.iter_mut().zip(codes.chunks_exact(2)) {
                *dst = (pair[0] & 0x0F) | ((pair[1] & 0x0F) << 4);
            }
        }
        2 => {
            for (dst, quad) in out.iter_mut().zip(codes.chunks_exact(4)) {
                *dst = (quad[0] & 3)
                    | ((quad[1] & 3) << 2)
                    | ((quad[2] & 3) << 4)
                    | ((quad[3] & 3) << 6);
            }
        }
        3 => {
            // Pack 8 x 3-bit indices into 3 bytes cleanly
            for (dst, oct) in out.chunks_exact_mut(3).zip(codes.chunks_exact(8)) {
                let mut acc = 0u32;
                for (i, &c) in oct.iter().enumerate() {
                    acc |= u32::from(c & 0x07) << (i * 3);
                }
                dst[0] = (acc & 0xFF) as u8;
                dst[1] = ((acc >> 8) & 0xFF) as u8;
                dst[2] = ((acc >> 16) & 0xFF) as u8;
            }
        }
        _ => panic!("unsupported bits {bits}"),
    }
}

pub fn decode_group(src: &[u8], bits: u8, centroids: &[f32], scale: f32, dst: &mut [f32]) {
    match bits {
        8 => {
            for (o, &c) in dst.iter_mut().zip(src) {
                *o = scale * centroids[c as usize];
            }
        }
        4 => {
            for (pair, &b) in dst.chunks_exact_mut(2).zip(src) {
                pair[0] = scale * centroids[(b & 0x0F) as usize];
                pair[1] = scale * centroids[(b >> 4) as usize];
            }
        }
        2 => {
            for (quad, &b) in dst.chunks_exact_mut(4).zip(src) {
                quad[0] = scale * centroids[(b & 3) as usize];
                quad[1] = scale * centroids[((b >> 2) & 3) as usize];
                quad[2] = scale * centroids[((b >> 4) & 3) as usize];
                quad[3] = scale * centroids[((b >> 6) & 3) as usize];
            }
        }
        3 => {
            for (oct, s3) in dst.chunks_exact_mut(8).zip(src.chunks_exact(3)) {
                let acc = u32::from(s3[0]) | (u32::from(s3[1]) << 8) | (u32::from(s3[2]) << 16);
                for (i, o) in oct.iter_mut().enumerate() {
                    let c = ((acc >> (i * 3)) & 0x07) as usize;
                    *o = scale * centroids[c];
                }
            }
        }
        _ => panic!("unsupported bits {bits}"),
    }
}

/// Generates a deterministic Rademacher sign matrix row `S` for QJL residual projection.
#[inline]
pub fn qjl_dot_sign(residual: &[f32], group_seed: u64) -> u64 {
    debug_assert_eq!(residual.len(), 64);
    let mut rng = SplitMix64::new(group_seed);
    let mut packed = 0u64;
    for r in 0..64 {
        let mut s = 0.0f64;
        // 64 Rademacher projections of 64-element residual segment
        let bits = rng.next_u64();
        for (i, &val) in residual.iter().enumerate() {
            let sign = if (bits >> i) & 1 == 0 { 1.0f64 } else { -1.0f64 };
            s += sign * f64::from(val);
        }
        if s >= 0.0 {
            packed |= 1u64 << r;
        }
    }
    packed
}

pub fn distribution_stats(values: &[f32]) -> (f64, f64) {
    let mut max_abs = 0.0f64;
    let mut m2 = 0.0f64;
    let mut m4 = 0.0f64;
    let mut cnt = 0usize;
    for &v in values {
        if !v.is_finite() {
            continue;
        }
        let d = f64::from(v);
        max_abs = max_abs.max(d.abs());
        let d2 = d * d;
        m2 += d2;
        m4 += d2 * d2;
        cnt += 1;
    }
    let n = cnt.max(1) as f64;
    let var = m2 / n;
    let kurt = if var > 1e-24 { (m4 / n) / (var * var) } else { 0.0 };
    (max_abs, kurt)
}

pub fn quantize_linear_matrix(
    w: &F32LinearWeight,
    cfg: &QuantConfig,
    rot: Option<&SignedBlockHadamard>,
    codebook: ScalarCodebook,
    diag_sigma_rot: Option<&[f64]>,
    block_cov_rot: Option<&[Vec<f64>]>,
) -> QuantizedLinear {
    let in_dim = w.in_dim;
    let out_dim = w.out_dim;
    let gsz = cfg.group_size;
    assert_eq!(in_dim % gsz, 0);
    let ng = in_dim / gsz;
    let stride = group_packed_bytes(gsz, cfg.bits);
    let total_groups = out_dim * ng;

    let (_, _) = (cfg.rotate, rot);
    let mut work = w.data.clone();
    let (max_before, kurt_before) = distribution_stats(&work);

    if cfg.rotate {
        let r = rot.expect("rotation required when cfg.rotate=true");
        work.par_chunks_mut(in_dim).for_each(|row| {
            r.forward_f32(row);
        });
    }
    let (max_after, kurt_after) = distribution_stats(&work);

    let norm_rows = if cfg.qjl_residual { Some(ng * (gsz / 64)) } else { None };
    let words_per_row = norm_rows.unwrap_or(0);

    #[derive(Default)]
    struct RowRes {
        codes: Vec<u8>,
        scales: Vec<u16>,
        qjl_signs: Vec<u64>,
        qjl_norms: Vec<u16>,
        sse_init: f64,
        sse_f32: f64,
        sse_f16: f64,
        norm_sq: f64,
        zero_groups: usize,
        degen: usize,
        nonfinite: usize,
        iters_sum: usize,
    }

    let cents = &codebook.centroids_f64;
    let is_uniform = matches!(codebook.kind, CodebookKind::UniformSymmetric);
    let bounds: Vec<f64> = cents.windows(2).map(|x| 0.5 * (x[0] + x[1])).collect();

    let row_results: Vec<RowRes> = work
        .par_chunks(in_dim)
        .enumerate()
        .map(|(row_idx, row_w)| {
            let mut rr = RowRes {
                codes: vec![0u8; ng * stride],
                scales: vec![0u16; ng],
                qjl_signs: if cfg.qjl_residual { Vec::with_capacity(words_per_row) } else { Vec::new() },
                qjl_norms: if cfg.qjl_residual { Vec::with_capacity(ng) } else { Vec::new() },
                ..Default::default()
            };
            let mut idx_buf = vec![0u8; gsz];
            let mut res_buf = vec![0.0f32; gsz];
            for g in 0..ng {
                let z_slice = &row_w[g * gsz..(g + 1) * gsz];
                let mut norm_sq = 0.0f64;
                let mut max_abs = 0.0f64;
                let mut has_nonfinite = false;
                for &v in z_slice {
                    if !v.is_finite() {
                        has_nonfinite = true;
                        rr.nonfinite += 1;
                    } else {
                        let d = f64::from(v);
                        norm_sq += d * d;
                        max_abs = max_abs.max(d.abs());
                    }
                }
                rr.norm_sq += norm_sq;
                if has_nonfinite || norm_sq <= 1e-24 || max_abs <= 1e-18 {
                    rr.zero_groups += 1;
                    let zero_idx = (cents.len() / 2).min(cents.len() - 1) as u8;
                    idx_buf.fill(zero_idx);
                    pack_group_codes(
                        &idx_buf,
                        cfg.bits,
                        &mut rr.codes[g * stride..(g + 1) * stride],
                    );
                    rr.scales[g] = f16::ZERO.to_bits();
                    if cfg.qjl_residual {
                        rr.qjl_norms.push(f16::ZERO.to_bits());
                        rr.qjl_signs.extend(std::iter::repeat_n(0u64, gsz / 64));
                    }
                    continue;
                }

                let rms = (norm_sq / (gsz as f64)).sqrt();
                let mut scale = if is_uniform { max_abs } else { rms };

                // Initial assignment
                for (i, &zv) in z_slice.iter().enumerate() {
                    let t = if zv.is_finite() { f64::from(zv) / scale } else { 0.0 };
                    idx_buf[i] = bounds.partition_point(|&b| t > b) as u8;
                }
                let compute_sse = |sc: f64, codes: &[u8]| -> f64 {
                    let mut s = 0.0f64;
                    for (&zv, &ci) in z_slice.iter().zip(codes) {
                        let z = if zv.is_finite() { f64::from(zv) } else { 0.0 };
                        let d = z - sc * cents[ci as usize];
                        s += d * d;
                    }
                    s
                };
                rr.sse_init += compute_sse(scale, &idx_buf);

                let g_off = g * gsz;
                let iters = match cfg.scale_mode {
                    ScaleOptMode::DirectInitial => 0,
                    ScaleOptMode::AlternatingMse => {
                        let mut it = 0usize;
                        for step in 0..cfg.opt_iters.max(1) {
                            it = step + 1;
                            let mut cz = 0.0f64;
                            let mut cc = 0.0f64;
                            for (&zv, &ci) in z_slice.iter().zip(&idx_buf) {
                                let z = if zv.is_finite() { f64::from(zv) } else { 0.0 };
                                let c = cents[ci as usize];
                                cz += c * z;
                                cc += c * c;
                            }
                            if cc <= 1e-24 {
                                rr.degen += 1;
                                break;
                            }
                            let next_sc = (cz / cc).max(1e-12);
                            let mut changed = false;
                            for (i, &zv) in z_slice.iter().enumerate() {
                                let z = if zv.is_finite() { f64::from(zv) } else { 0.0 };
                                let ni = bounds.partition_point(|&b| (z / next_sc) > b) as u8;
                                if ni != idx_buf[i] {
                                    idx_buf[i] = ni;
                                    changed = true;
                                }
                            }
                            scale = next_sc;
                            if !changed {
                                break;
                            }
                        }
                        it
                    }
                    ScaleOptMode::ActivationDiag => {
                        let d_w = diag_sigma_rot
                            .map(|d| &d[g_off..g_off + gsz])
                            .expect("diag_sigma_rot required for ActivationDiag");
                        let mut it = 0usize;
                        for step in 0..cfg.opt_iters.max(1) {
                            it = step + 1;
                            let mut cz = 0.0f64;
                            let mut cc = 0.0f64;
                            for ((&zv, &ci), &wgt) in z_slice.iter().zip(&idx_buf).zip(d_w) {
                                let z = if zv.is_finite() { f64::from(zv) } else { 0.0 };
                                let c = cents[ci as usize];
                                let wp = wgt.max(1e-12);
                                cz += wp * c * z;
                                cc += wp * c * c;
                            }
                            if cc <= 1e-24 {
                                rr.degen += 1;
                                break;
                            }
                            let next_sc = (cz / cc).max(1e-12);
                            let mut changed = false;
                            for (i, &zv) in z_slice.iter().enumerate() {
                                let z = if zv.is_finite() { f64::from(zv) } else { 0.0 };
                                let ni = bounds.partition_point(|&b| (z / next_sc) > b) as u8;
                                if ni != idx_buf[i] {
                                    idx_buf[i] = ni;
                                    changed = true;
                                }
                            }
                            scale = next_sc;
                            if !changed {
                                break;
                            }
                        }
                        it
                    }
                    ScaleOptMode::ActivationBlockCov => {
                        // Exact block covariance within the `H_b` block containing this group,
                        // regularized with 5% diagonal ridge shrinkage to prevent rank-deficient
                        // calibration nullspace overshoot.
                        let blk_covs = block_cov_rot.expect("block_cov_rot required");
                        let blk_sz = (blk_covs[0].len() as f64).sqrt() as usize;
                        let blk_idx = g_off / blk_sz;
                        let in_blk_off = g_off % blk_sz;
                        let cov = &blk_covs[blk_idx];
                        let mut diag_sum = 0.0f64;
                        for i in 0..gsz {
                            diag_sum += cov[(in_blk_off + i) * blk_sz + in_blk_off + i].max(0.0);
                        }
                        let damp = 0.05 * (diag_sum / (gsz as f64)).max(1e-12);
                        let init_scale = scale;
                        let init_idx = idx_buf.clone();
                        let cov_obj = |sc: f64, codes: &[u8]| -> f64 {
                            let mut e = vec![0.0f64; gsz];
                            for i in 0..gsz {
                                e[i] = sc * cents[codes[i] as usize] - f64::from(z_slice[i]);
                            }
                            let mut loss = 0.0f64;
                            for i in 0..gsz {
                                let rbase = (in_blk_off + i) * blk_sz + in_blk_off;
                                let mut s = damp * e[i];
                                for j in 0..gsz {
                                    s += cov[rbase + j] * e[j];
                                }
                                loss += e[i] * s;
                            }
                            loss
                        };
                        let init_loss = cov_obj(scale, &idx_buf);
                        let mut it = 0usize;
                        for step in 0..cfg.opt_iters.max(1) {
                            it = step + 1;
                            // Compute (Sigma_damp c) and c^T Sigma_damp c, c^T Sigma_damp z
                            let mut num = 0.0f64;
                            let mut den = 0.0f64;
                            for i in 0..gsz {
                                let ci = cents[idx_buf[i] as usize];
                                let rbase = (in_blk_off + i) * blk_sz + in_blk_off;
                                let mut s_c = damp * ci;
                                let mut s_z = damp * f64::from(z_slice[i]);
                                for j in 0..gsz {
                                    let sig_ij = cov[rbase + j];
                                    s_c += sig_ij * cents[idx_buf[j] as usize];
                                    s_z += sig_ij * f64::from(z_slice[j]);
                                }
                                den += ci * s_c;
                                num += ci * s_z;
                            }
                            if den <= 1e-24 {
                                rr.degen += 1;
                                break;
                            }
                            let next_sc = (num / den).max(1e-12);
                            // One damped coordinate-descent sweep minimizing e^T Sigma_damp e
                            let mut changed = false;
                            let mut err = vec![0.0f64; gsz];
                            for i in 0..gsz {
                                err[i] = next_sc * cents[idx_buf[i] as usize] - f64::from(z_slice[i]);
                            }
                            let mut h_e = vec![0.0f64; gsz];
                            for i in 0..gsz {
                                let rbase = (in_blk_off + i) * blk_sz + in_blk_off;
                                let mut s = damp * err[i];
                                for j in 0..gsz {
                                    s += cov[rbase + j] * err[j];
                                }
                                h_e[i] = s;
                            }
                            for i in 0..gsz {
                                let sig_ii = (cov[(in_blk_off + i) * blk_sz + in_blk_off + i] + damp).max(1e-12);
                                let old_q = next_sc * cents[idx_buf[i] as usize];
                                let rest_grad = h_e[i] - sig_ii * err[i];
                                let target = f64::from(z_slice[i]) - rest_grad / sig_ii;
                                let ni = bounds.partition_point(|&b| (target / next_sc) > b) as u8;
                                if ni != idx_buf[i] {
                                    let new_q = next_sc * cents[ni as usize];
                                    let delta = new_q - old_q;
                                    idx_buf[i] = ni;
                                    err[i] += delta;
                                    h_e[i] += damp * delta;
                                    let rbase = (in_blk_off + i) * blk_sz + in_blk_off;
                                    for j in 0..gsz {
                                        h_e[j] += cov[rbase + j] * delta;
                                    }
                                    changed = true;
                                }
                            }
                            scale = next_sc;
                            if !changed {
                                break;
                            }
                        }
                        if cov_obj(scale, &idx_buf) > init_loss {
                            scale = init_scale;
                            idx_buf = init_idx;
                        }
                        it
                    }
                };
                rr.iters_sum += iters;
                rr.sse_f32 += compute_sse(scale, &idx_buf);
                let sc_f16 = f16::from_f32(scale as f32);
                let sc_eff = if cfg.round_scale_to_f16 {
                    f64::from(sc_f16.to_f32())
                } else {
                    scale
                };
                rr.sse_f16 += compute_sse(sc_eff, &idx_buf);
                rr.scales[g] = sc_f16.to_bits();
                pack_group_codes(
                    &idx_buf,
                    cfg.bits,
                    &mut rr.codes[g * stride..(g + 1) * stride],
                );
                if cfg.qjl_residual {
                    let mut rn_sq = 0.0f64;
                    for (i, &zv) in z_slice.iter().enumerate() {
                        let r = f64::from(zv) - sc_eff * cents[idx_buf[i] as usize];
                        res_buf[i] = r as f32;
                        rn_sq += r * r;
                    }
                    rr.qjl_norms.push(f16::from_f32(rn_sq.sqrt() as f32).to_bits());
                    for seg in 0..(gsz / 64) {
                        let seed = cfg.seed ^ ((row_idx as u64) << 24) ^ ((g as u64) << 8) ^ (seg as u64);
                        rr.qjl_signs.push(qjl_dot_sign(&res_buf[seg * 64..(seg + 1) * 64], seed));
                    }
                }
            }
            rr
        })
        .collect();

    let mut packed_codes = Vec::with_capacity(total_groups * stride);
    let mut scales_f16 = Vec::with_capacity(total_groups);
    let mut qjl_signs = if cfg.qjl_residual { Some(Vec::with_capacity(out_dim * words_per_row)) } else { None };
    let mut qjl_res_norm_f16 = if cfg.qjl_residual { Some(Vec::with_capacity(total_groups)) } else { None };

    let mut sse_init = 0.0f64;
    let mut sse_f32 = 0.0f64;
    let mut sse_f16 = 0.0f64;
    let mut norm_sq = 0.0f64;
    let mut zero_groups = 0usize;
    let mut degen = 0usize;
    let mut nonfinite = 0usize;
    let mut iters_sum = 0usize;

    for rr in row_results {
        packed_codes.extend_from_slice(&rr.codes);
        scales_f16.extend_from_slice(&rr.scales);
        if let Some(ref mut qs) = qjl_signs {
            qs.extend_from_slice(&rr.qjl_signs);
        }
        if let Some(ref mut qn) = qjl_res_norm_f16 {
            qn.extend_from_slice(&rr.qjl_norms);
        }
        sse_init += rr.sse_init;
        sse_f32 += rr.sse_f32;
        sse_f16 += rr.sse_f16;
        norm_sq += rr.norm_sq;
        zero_groups += rr.zero_groups;
        degen += rr.degen;
        nonfinite += rr.nonfinite;
        iters_sum += rr.iters_sum;
    }

    let denom = norm_sq.max(1e-30);
    let data_bytes = out_dim * in_dim * (cfg.bits as usize) / 8;
    let scale_bytes = total_groups * 2;
    let qjl_bytes = qjl_res_norm_f16.as_ref().map(|x| x.len() * 2).unwrap_or(0)
        + qjl_signs.as_ref().map(|x| x.len() * 8).unwrap_or(0);

    QuantizedLinear {
        out_dim,
        in_dim,
        bits: cfg.bits,
        group_size: gsz,
        rotated: cfg.rotate,
        codebook,
        scale_mode: cfg.scale_mode,
        packed_codes,
        scales_f16,
        qjl_signs,
        qjl_res_norm_f16,
        stats: MatrixQuantStats {
            weights_count: out_dim * in_dim,
            groups_count: total_groups,
            relative_mse_initial: sse_init / denom,
            relative_mse_final_f32: sse_f32 / denom,
            relative_mse_final_f16_scale: sse_f16 / denom,
            max_abs_weight_before: max_before,
            max_abs_weight_after_rot: max_after,
            kurtosis_before: kurt_before,
            kurtosis_after_rot: kurt_after,
            zero_groups,
            degenerate_denoms: degen,
            nonfinite_inputs: nonfinite,
            mean_opt_iters: iters_sum as f64 / total_groups.max(1) as f64,
            packed_bytes: data_bytes + scale_bytes + qjl_bytes,
        },
    }
}

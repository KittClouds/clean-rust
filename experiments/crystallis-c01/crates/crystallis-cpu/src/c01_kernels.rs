//! CRYSTALLIS C01 · Camp 03 & 04 CPU Crystal Kernels + Integer Safety Audit.
//!
//! Preserves the exact frozen Q4 representation (`packed_codes` + `scales_f16` + codebook)
//! while testing multi-row register tiling (`M2N4`, `M4N2`, `M8N1`), finite/saturation-safe
//! integer arithmetic, tile-local F32 reconstruction, projection-local SGEMM, and bounded
//! paired activation-product LUTs.
use std::cell::RefCell;

use half::f16;
use rayon::prelude::*;
use serde::{Deserialize, Serialize};

use crystallis_core::{F32LayerWeights, HIDDEN_SIZE, NUM_LAYERS, ProjKind};
use crystallis_quant::{QuantizedLinear, SignedBlockHadamard};

use crate::kernels::CpuPackedLinear;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum C01CpuFlavor {
    P1C00I8,
    P2AuditedI8,
    P3I8M2N4,
    P3I8M4N2,
    P3I8M8N1,
    P4TileF32M4N2,
    P5ProjLocalF32,
    P6PairActLut,
}

impl C01CpuFlavor {
    pub fn label(self) -> &'static str {
        match self {
            Self::P1C00I8 => "P1_c00_avx2_i8",
            Self::P2AuditedI8 => "P2_audited_i8",
            Self::P3I8M2N4 => "P3_i8_m2n4",
            Self::P3I8M4N2 => "P3_i8_m4n2",
            Self::P3I8M8N1 => "P3_i8_m8n1",
            Self::P4TileF32M4N2 => "P4_tile_f32_m4n2",
            Self::P5ProjLocalF32 => "P5_proj_local_f32",
            Self::P6PairActLut => "P6_pair_act_lut",
        }
    }
}

#[derive(Clone, Debug, Serialize)]
pub struct IntegerSafetyReceipts {
    pub abs_sign_max_centroid_i8: i8,
    pub abs_sign_max_act_i8: i8,
    pub abs_sign_worst_pair_mag: i32,
    pub i16_positive_limit: i32,
    pub abs_sign_safe: bool,
    pub group_256_max_lane_i32: i32,
    pub i32_limit: i32,
    pub group_256_i32_safe: bool,
    pub offset_u_cap64_worst_pair: i32,
    pub offset_u_cap64_safe: bool,
    pub offset_u_cap127_worst_pair: i32,
    pub offset_u_cap127_saturates: bool,
    pub nan_row_isolated_p2: bool,
    pub inf_row_isolated_p2: bool,
    pub exhaustive_256_worst_case_rel_err: f64,
}

pub fn audit_integer_safety(q: &QuantizedLinear) -> IntegerSafetyReceipts {
    let base = CpuPackedLinear::from_quantized(q, crate::kernels::CpuKernelFlavor::Avx2Int8Shuffle);
    let max_c = base.centroids_i8.iter().map(|&c| c.unsigned_abs() as i32).max().unwrap_or(0);
    let worst_pair = 2 * 127 * max_c;
    let group_lane_max = 32 * 127 * max_c; // 8 lanes in ymm, 256/8 = 32 elems per lane

    // Test exhaustive worst-case alternating max +/-127 activation on real packed Q4 row 0
    let mut x_ext = vec![0.0f32; q.in_dim];
    for (j, v) in x_ext.iter_mut().enumerate() {
        *v = if j % 2 == 0 { 100.0 } else { -100.0 };
    }
    let mut c01 = C01PackedLinear::from_quantized(q, C01CpuFlavor::P2AuditedI8);
    let mut y_p2 = vec![0.0f32; q.out_dim];
    c01.matmul_into(&x_ext, 1, &mut y_p2, 4);

    // Exact i64 reference of same quantized int8 operands
    let mut x_q = vec![0i8; q.in_dim];
    let mut x_sc = vec![0.0f32; q.in_dim / q.group_size];
    quantize_x_i8(&x_ext, 1, q.in_dim, q.group_size, base.i8_cent_scale, &mut x_q, &mut x_sc);
    let mut max_rel = 0.0f64;
    let ng = q.in_dim / q.group_size;
    for r in 0..q.out_dim.min(64) {
        let mut ref_sum = 0.0f64;
        for g in 0..ng {
            let mut acc = 0i64;
            let src = &q.packed_codes[(r * ng + g) * 128..(r * ng + g + 1) * 128];
            for j in 0..256 {
                let z = if j % 2 == 0 { src[j / 2] & 15 } else { src[j / 2] >> 4 } as usize;
                acc += i64::from(base.centroids_i8[z]) * i64::from(x_q[g * 256 + j]);
            }
            ref_sum += (acc as f64) * f64::from(f16::from_bits(q.scales_f16[r * ng + g]).to_f32()) * f64::from(x_sc[g]);
        }
        let rel = (f64::from(y_p2[r]) - ref_sum).abs() / ref_sum.abs().max(1e-9);
        max_rel = max_rel.max(rel);
    }

    // NaN / Inf isolation test (M=4, row 1 poisoned)
    let mut x_nan = vec![0.5f32; 4 * q.in_dim];
    for j in 0..q.in_dim { x_nan[q.in_dim + j] = f32::NAN; }
    let mut y_nan = vec![0.0f32; 4 * q.out_dim];
    c01.matmul_into(&x_nan, 4, &mut y_nan, 4);
    let nan_ok = y_nan[q.out_dim..2 * q.out_dim].iter().all(|v| v.is_nan())
        && y_nan[0..q.out_dim].iter().all(|v| v.is_finite())
        && y_nan[2 * q.out_dim..4 * q.out_dim].iter().all(|v| v.is_finite());

    let mut x_inf = vec![0.5f32; 4 * q.in_dim];
    for j in 0..q.in_dim { x_inf[2 * q.in_dim + j] = f32::INFINITY; }
    let mut y_inf = vec![0.0f32; 4 * q.out_dim];
    c01.matmul_into(&x_inf, 4, &mut y_inf, 4);
    let inf_ok = y_inf[2 * q.out_dim..3 * q.out_dim].iter().all(|v| v.is_nan())
        && y_inf[0..2 * q.out_dim].iter().all(|v| v.is_finite())
        && y_inf[3 * q.out_dim..4 * q.out_dim].iter().all(|v| v.is_finite());
    let _ = &mut c01;

    IntegerSafetyReceipts {
        abs_sign_max_centroid_i8: max_c as i8,
        abs_sign_max_act_i8: 127,
        abs_sign_worst_pair_mag: worst_pair,
        i16_positive_limit: 32767,
        abs_sign_safe: worst_pair <= 32767,
        group_256_max_lane_i32: group_lane_max,
        i32_limit: i32::MAX,
        group_256_i32_safe: group_lane_max < i32::MAX / 8,
        offset_u_cap64_worst_pair: 2 * 254 * 64,
        offset_u_cap64_safe: (2 * 254 * 64) <= 32767,
        offset_u_cap127_worst_pair: 2 * 254 * 127,
        offset_u_cap127_saturates: (2 * 254 * 127) > 32767,
        nan_row_isolated_p2: nan_ok,
        inf_row_isolated_p2: inf_ok,
        exhaustive_256_worst_case_rel_err: max_rel,
    }
}

pub struct C01PackedLinear {
    pub out_dim: usize,
    pub in_dim: usize,
    pub group_size: usize,
    pub flavor: C01CpuFlavor,
    pub base: CpuPackedLinear,
    /// `[ng, out_dim, 128]` for cache-sequential group access, or `[out_dim, ng, 128]`
    pub codes: Vec<u8>,
    pub scales_f32: Vec<f32>,
    pub centroids_f32: [f32; 16],
    pub centroids_i8: [i8; 16],
    pub i8_cent_scale: f32,
}

impl C01PackedLinear {
    pub fn from_quantized(q: &QuantizedLinear, flavor: C01CpuFlavor) -> Self {
        let base = CpuPackedLinear::from_quantized(
            q,
            if matches!(flavor, C01CpuFlavor::P4TileF32M4N2 | C01CpuFlavor::P5ProjLocalF32 | C01CpuFlavor::P6PairActLut) {
                crate::kernels::CpuKernelFlavor::F32RegLut
            } else {
                crate::kernels::CpuKernelFlavor::Avx2Int8Shuffle
            },
        );
        let mut c32 = [0.0f32; 16];
        c32[..q.codebook.centroids.len().min(16)].copy_from_slice(&q.codebook.centroids[..q.codebook.centroids.len().min(16)]);
        Self {
            out_dim: q.out_dim,
            in_dim: q.in_dim,
            group_size: q.group_size,
            flavor,
            codes: q.packed_codes.clone(),
            scales_f32: base.scales_f32.clone(),
            centroids_f32: c32,
            centroids_i8: base.centroids_i8,
            i8_cent_scale: base.i8_cent_scale,
            base,
        }
    }

    pub fn active_bytes(&self) -> usize {
        self.codes.len() + self.scales_f32.len() * 4
    }

    pub fn matmul_into(&self, x_rot: &[f32], t_rows: usize, out: &mut [f32], num_threads: usize) {
        assert_eq!(x_rot.len(), t_rows * self.in_dim);
        assert_eq!(out.len(), t_rows * self.out_dim);
        match self.flavor {
            C01CpuFlavor::P1C00I8 => self.base.matmul_into(x_rot, t_rows, out, num_threads),
            C01CpuFlavor::P2AuditedI8 => self.run_i8_tiled(x_rot, t_rows, out, num_threads, 4, 1),
            C01CpuFlavor::P3I8M2N4 => self.run_i8_tiled(x_rot, t_rows, out, num_threads, 2, 4),
            C01CpuFlavor::P3I8M4N2 => self.run_i8_tiled(x_rot, t_rows, out, num_threads, 4, 2),
            C01CpuFlavor::P3I8M8N1 => self.run_i8_tiled(x_rot, t_rows, out, num_threads, 8, 1),
            C01CpuFlavor::P4TileF32M4N2 => self.run_f32_tiled(x_rot, t_rows, out, num_threads),
            C01CpuFlavor::P5ProjLocalF32 => self.run_proj_local_f32(x_rot, t_rows, out, num_threads),
            C01CpuFlavor::P6PairActLut => self.run_pair_act_lut(x_rot, t_rows, out, num_threads),
        }
    }

    fn run_i8_tiled(&self, x: &[f32], t_rows: usize, out: &mut [f32], num_threads: usize, m_tile: usize, n_tile: usize) {
        let in_dim = self.in_dim;
        let out_dim = self.out_dim;
        let gsz = self.group_size;
        let ng = in_dim / gsz;
        let stride = gsz / 2;

        // Reuse thread-local x_i8 + x_scales buffers to eliminate per-projection heap allocations!
        thread_local! {
            static BUF: RefCell<(Vec<i8>, Vec<f32>)> = const { RefCell::new((Vec::new(), Vec::new())) };
        }
        BUF.with(|cell| {
            let mut b = cell.borrow_mut();
            let (ref mut x_i8, ref mut x_sc) = *b;
            if x_i8.len() < t_rows * in_dim { x_i8.resize(t_rows * in_dim, 0); }
            if x_sc.len() < t_rows * ng { x_sc.resize(t_rows * ng, 0.0); }
            let xi = &mut x_i8[..t_rows * in_dim];
            let xs = &mut x_sc[..t_rows * ng];
            quantize_x_i8(x, t_rows, in_dim, gsz, self.i8_cent_scale, xi, xs);

            let out_ptr = out.as_mut_ptr() as usize;
            let n_blocks = out_dim.div_ceil(n_tile);
            let workers = num_threads.max(1).min(n_blocks);
            let blk_per_w = n_blocks.div_ceil(workers);
            let run_w = |b0: usize, b1: usize| {
                for nb in b0..b1 {
                    let n = nb * n_tile;
                    let n_rem = (out_dim - n).min(n_tile);
                    if n_rem == n_tile {
                        let mut t = 0usize;
                        while t + m_tile <= t_rows {
                            unsafe {
                                match (m_tile, n_tile) {
                                    (2, 4) => i8_m2n4(&self.codes, &self.scales_f32, &self.centroids_i8, ng, stride, gsz, in_dim, out_dim, n, t, xi, xs, out_ptr),
                                    (4, 2) => i8_m4n2(&self.codes, &self.scales_f32, &self.centroids_i8, ng, stride, gsz, in_dim, out_dim, n, t, xi, xs, out_ptr),
                                    (8, 1) => i8_m8n1(&self.codes, &self.scales_f32, &self.centroids_i8, ng, stride, gsz, in_dim, out_dim, n, t, xi, xs, out_ptr),
                                    _ => i8_m4n1(&self.codes, &self.scales_f32, &self.centroids_i8, ng, stride, gsz, in_dim, out_dim, n, t, xi, xs, out_ptr),
                                }
                            }
                            t += m_tile;
                        }
                        while t < t_rows {
                            for ni in 0..n_tile {
                                unsafe { i8_m1n1(&self.codes, &self.scales_f32, &self.centroids_i8, ng, stride, gsz, in_dim, out_dim, n + ni, t, xi, xs, out_ptr); }
                            }
                            t += 1;
                        }
                    } else {
                        for ni in 0..n_rem {
                            for t in 0..t_rows {
                                unsafe { i8_m1n1(&self.codes, &self.scales_f32, &self.centroids_i8, ng, stride, gsz, in_dim, out_dim, n + ni, t, xi, xs, out_ptr); }
                            }
                        }
                    }
                }
            };
            if workers <= 1 {
                run_w(0, n_blocks);
            } else {
                (0..workers).into_par_iter().for_each(|w| {
                    let b0 = w * blk_per_w;
                    let b1 = ((w + 1) * blk_per_w).min(n_blocks);
                    if b0 < b1 { run_w(b0, b1); }
                });
            }
        });
    }

    fn run_f32_tiled(&self, x: &[f32], t_rows: usize, out: &mut [f32], num_threads: usize) {
        let in_dim = self.in_dim;
        let out_dim = self.out_dim;
        let gsz = self.group_size;
        let ng = in_dim / gsz;
        let stride = gsz / 2;
        let out_ptr = out.as_mut_ptr() as usize;
        let n_blocks = out_dim.div_ceil(2);
        let workers = num_threads.max(1).min(n_blocks);
        let blk_per_w = n_blocks.div_ceil(workers);
        let run_w = |b0: usize, b1: usize| {
            for nb in b0..b1 {
                let n = nb * 2;
                if n + 2 <= out_dim {
                    let mut t = 0usize;
                    while t + 4 <= t_rows {
                        unsafe { f32_m4n2(&self.codes, &self.scales_f32, &self.centroids_f32, ng, stride, gsz, in_dim, out_dim, n, t, x, out_ptr); }
                        t += 4;
                    }
                    while t < t_rows {
                        for ni in 0..2 {
                            let y = scalar_f32_dot(&self.codes, &self.scales_f32, &self.centroids_f32, ng, stride, gsz, in_dim, n + ni, &x[t * in_dim..(t + 1) * in_dim]);
                            unsafe { *(out_ptr as *mut f32).add(t * out_dim + n + ni) = y; }
                        }
                        t += 1;
                    }
                } else {
                    for t in 0..t_rows {
                        let y = scalar_f32_dot(&self.codes, &self.scales_f32, &self.centroids_f32, ng, stride, gsz, in_dim, n, &x[t * in_dim..(t + 1) * in_dim]);
                        unsafe { *(out_ptr as *mut f32).add(t * out_dim + n) = y; }
                    }
                }
            }
        };
        if workers <= 1 { run_w(0, n_blocks); } else {
            (0..workers).into_par_iter().for_each(|w| {
                let b0 = w * blk_per_w;
                let b1 = ((w + 1) * blk_per_w).min(n_blocks);
                if b0 < b1 { run_w(b0, b1); }
            });
        }
    }

    /// P5: Projection-local temporary decode of `[out_dim, in_dim]` FP32 weights, then AVX2 FMA SGEMM.
    fn run_proj_local_f32(&self, x: &[f32], t_rows: usize, out: &mut [f32], num_threads: usize) {
        let in_dim = self.in_dim;
        let out_dim = self.out_dim;
        let ng = in_dim / self.group_size;
        let stride = self.group_size / 2;
        thread_local! {
            static WBUF: RefCell<Vec<f32>> = const { RefCell::new(Vec::new()) };
        }
        WBUF.with(|cell| {
            let mut wbuf = cell.borrow_mut();
            if wbuf.len() < out_dim * in_dim { wbuf.resize(out_dim * in_dim, 0.0); }
            let w_slice = &mut wbuf[..out_dim * in_dim];
            w_slice.par_chunks_mut(in_dim).enumerate().for_each(|(r, dst)| {
                for g in 0..ng {
                    let s = self.scales_f32[r * ng + g];
                    let src = &self.codes[(r * ng + g) * stride..(r * ng + g + 1) * stride];
                    let outg = &mut dst[g * 256..(g + 1) * 256];
                    for (pair, &b) in outg.chunks_exact_mut(2).zip(src) {
                        pair[0] = s * self.centroids_f32[(b & 0x0F) as usize];
                        pair[1] = s * self.centroids_f32[(b >> 4) as usize];
                    }
                }
            });
            let out_ptr = out.as_mut_ptr() as usize;
            let n_blocks = out_dim.div_ceil(4);
            let workers = num_threads.max(1).min(n_blocks);
            let blk_per_w = n_blocks.div_ceil(workers);
            let run_w = |b0: usize, b1: usize| {
                for nb in b0..b1 {
                    let n = nb * 4;
                    if n + 4 <= out_dim {
                        let mut t = 0usize;
                        while t + 2 <= t_rows {
                            unsafe { sgemm_m2n4(w_slice, in_dim, out_dim, n, t, x, out_ptr); }
                            t += 2;
                        }
                        while t < t_rows {
                            for ni in 0..4 {
                                let y: f32 = w_slice[(n + ni) * in_dim..(n + ni + 1) * in_dim].iter().zip(&x[t * in_dim..(t + 1) * in_dim]).map(|(a, b)| a * b).sum();
                                unsafe { *(out_ptr as *mut f32).add(t * out_dim + n + ni) = y; }
                            }
                            t += 1;
                        }
                    } else {
                        for ni in 0..(out_dim - n) {
                            for t in 0..t_rows {
                                let y: f32 = w_slice[(n + ni) * in_dim..(n + ni + 1) * in_dim].iter().zip(&x[t * in_dim..(t + 1) * in_dim]).map(|(a, b)| a * b).sum();
                                unsafe { *(out_ptr as *mut f32).add(t * out_dim + n + ni) = y; }
                            }
                        }
                    }
                }
            };
            if workers <= 1 { run_w(0, n_blocks); } else {
                (0..workers).into_par_iter().for_each(|w| {
                    let b0 = w * blk_per_w;
                    let b1 = ((w + 1) * blk_per_w).min(n_blocks);
                    if b0 < b1 { run_w(b0, b1); }
                });
            }
        });
    }

    /// P6: Bounded paired activation-product LUT `P_j[u] = x[2j]*c[u%16] + x[2j+1]*c[u/16]`
    /// materialized per 256-coord group (128 * 256 * 4 = 128 KiB per token row in tile).
    fn run_pair_act_lut(&self, x: &[f32], t_rows: usize, out: &mut [f32], num_threads: usize) {
        let in_dim = self.in_dim;
        let out_dim = self.out_dim;
        let ng = in_dim / 256;
        out.fill(0.0);
        let mut p_lut = vec![0.0f32; 128 * 256];
        for t in 0..t_rows {
            let xr = &x[t * in_dim..(t + 1) * in_dim];
            let yr = &mut out[t * out_dim..(t + 1) * out_dim];
            for g in 0..ng {
                let xg = &xr[g * 256..(g + 1) * 256];
                for j in 0..128 {
                    let x0 = xg[2 * j];
                    let x1 = xg[2 * j + 1];
                    let dst = &mut p_lut[j * 256..(j + 1) * 256];
                    for u in 0..256 {
                        dst[u] = x0 * self.centroids_f32[u & 15] + x1 * self.centroids_f32[u >> 4];
                    }
                }
                let run_rows = |n0: usize, n1: usize, out_slice: &mut [f32]| {
                    for (local_n, yv) in out_slice.iter_mut().enumerate() {
                        let n = n0 + local_n;
                        let src = &self.codes[(n * ng + g) * 128..(n * ng + g + 1) * 128];
                        let mut acc = 0.0f32;
                        for (j, &u) in src.iter().enumerate() {
                            acc += unsafe { *p_lut.get_unchecked(j * 256 + u as usize) };
                        }
                        *yv += self.scales_f32[n * ng + g] * acc;
                    }
                };
                if num_threads <= 1 {
                    run_rows(0, out_dim, yr);
                } else {
                    let ch = out_dim.div_ceil(num_threads);
                    yr.par_chunks_mut(ch).enumerate().for_each(|(ci, s)| {
                        run_rows(ci * ch, ci * ch + s.len(), s);
                    });
                }
            }
        }
    }
}

fn quantize_x_i8(x: &[f32], t_rows: usize, in_dim: usize, gsz: usize, i8_cent_scale: f32, x_i8: &mut [i8], x_sc: &mut [f32]) {
    let ng = in_dim / gsz;
    for t in 0..t_rows {
        let mut row_bad = false;
        for g in 0..ng {
            let src = &x[t * in_dim + g * gsz..t * in_dim + (g + 1) * gsz];
            let mut m = 0.0f32;
            for &v in src {
                if !v.is_finite() { row_bad = true; break; }
                let a = v.abs();
                if a > m { m = a; }
            }
            if row_bad { break; }
            let sc = if m > 1e-12 { m / 127.0 } else { 0.0 };
            x_sc[t * ng + g] = sc * i8_cent_scale;
            let dst = &mut x_i8[t * in_dim + g * gsz..t * in_dim + (g + 1) * gsz];
            if sc > 0.0 {
                let inv = 1.0 / sc;
                for (d, &s) in dst.iter_mut().zip(src) {
                    *d = (s * inv).round().clamp(-127.0, 127.0) as i8;
                }
            } else {
                dst.fill(0);
            }
        }
        if row_bad {
            for g in 0..ng { x_sc[t * ng + g] = f32::NAN; }
        }
    }
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2")]
unsafe fn hsum32(v: std::arch::x86_64::__m256i) -> i32 {
    use std::arch::x86_64::*;
    let lo = _mm256_castsi256_si128(v);
    let hi = _mm256_extracti128_si256(v, 1);
    let t1 = _mm_add_epi32(lo, hi);
    let t2 = _mm_hadd_epi32(t1, t1);
    let t3 = _mm_hadd_epi32(t2, t2);
    _mm_cvtsi128_si32(t3)
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2")]
unsafe fn unpack_w64_i8(
    ptr: *const u8,
    lut_256: std::arch::x86_64::__m256i,
    low_nib: std::arch::x86_64::__m256i,
) -> (std::arch::x86_64::__m256i, std::arch::x86_64::__m256i, std::arch::x86_64::__m256i, std::arch::x86_64::__m256i) {
    use std::arch::x86_64::*;
    let p32 = _mm256_loadu_si256(ptr as *const __m256i);
    let we = _mm256_shuffle_epi8(lut_256, _mm256_and_si256(p32, low_nib));
    let wo = _mm256_shuffle_epi8(lut_256, _mm256_and_si256(_mm256_srli_epi16(p32, 4), low_nib));
    let wl = _mm256_unpacklo_epi8(we, wo);
    let wh = _mm256_unpackhi_epi8(we, wo);
    let wa = _mm256_permute2x128_si256(wl, wh, 0x20);
    let wb = _mm256_permute2x128_si256(wl, wh, 0x31);
    (wa, wb, _mm256_abs_epi8(wa), _mm256_abs_epi8(wb))
}

#[allow(clippy::too_many_arguments)]
unsafe fn i8_m1n1(codes: &[u8], scales: &[f32], cents: &[i8; 16], ng: usize, stride: usize, gsz: usize, in_dim: usize, out_dim: usize, n: usize, t: usize, xi: &[i8], xs: &[f32], out_ptr: usize) {
    use std::arch::x86_64::*;
    let lut_256 = _mm256_broadcastsi128_si256(_mm_loadu_si128(cents.as_ptr() as *const __m128i));
    let low_nib = _mm256_set1_epi8(0x0F);
    let ones = _mm256_set1_epi16(1);
    let mut sum = 0.0f32;
    for g in 0..ng {
        let cp = codes.as_ptr().add((n * ng + g) * stride);
        let xp = xi.as_ptr().add(t * in_dim + g * gsz);
        let mut a = _mm256_setzero_si256();
        let mut k = 0usize;
        while k + 64 <= gsz {
            let (wa, wb, waa, wba) = unpack_w64_i8(cp.add(k / 2), lut_256, low_nib);
            let xa = _mm256_loadu_si256(xp.add(k) as *const __m256i);
            let xb = _mm256_loadu_si256(xp.add(k + 32) as *const __m256i);
            let pa = _mm256_maddubs_epi16(waa, _mm256_sign_epi8(xa, wa));
            let pb = _mm256_maddubs_epi16(wba, _mm256_sign_epi8(xb, wb));
            a = _mm256_add_epi32(a, _mm256_add_epi32(_mm256_madd_epi16(pa, ones), _mm256_madd_epi16(pb, ones)));
            k += 64;
        }
        sum += (hsum32(a) as f32) * scales[n * ng + g] * xs[t * ng + g];
    }
    *(out_ptr as *mut f32).add(t * out_dim + n) = sum;
}

#[allow(clippy::too_many_arguments)]
unsafe fn i8_m4n1(codes: &[u8], scales: &[f32], cents: &[i8; 16], ng: usize, stride: usize, gsz: usize, in_dim: usize, out_dim: usize, n: usize, t: usize, xi: &[i8], xs: &[f32], out_ptr: usize) {
    use std::arch::x86_64::*;
    let lut_256 = _mm256_broadcastsi128_si256(_mm_loadu_si128(cents.as_ptr() as *const __m128i));
    let low_nib = _mm256_set1_epi8(0x0F);
    let ones = _mm256_set1_epi16(1);
    let (mut s0, mut s1, mut s2, mut s3) = (0.0f32, 0.0f32, 0.0f32, 0.0f32);
    for g in 0..ng {
        let cp = codes.as_ptr().add((n * ng + g) * stride);
        let p0 = xi.as_ptr().add(t * in_dim + g * gsz);
        let p1 = p0.add(in_dim); let p2 = p1.add(in_dim); let p3 = p2.add(in_dim);
        let (mut a0, mut a1, mut a2, mut a3) = (_mm256_setzero_si256(), _mm256_setzero_si256(), _mm256_setzero_si256(), _mm256_setzero_si256());
        let mut k = 0usize;
        while k + 64 <= gsz {
            let (wa, wb, waa, wba) = unpack_w64_i8(cp.add(k / 2), lut_256, low_nib);
            macro_rules! step { ($p:expr, $a:expr) => {{
                let xa = _mm256_loadu_si256($p.add(k) as *const __m256i);
                let xb = _mm256_loadu_si256($p.add(k + 32) as *const __m256i);
                $a = _mm256_add_epi32($a, _mm256_add_epi32(
                    _mm256_madd_epi16(_mm256_maddubs_epi16(waa, _mm256_sign_epi8(xa, wa)), ones),
                    _mm256_madd_epi16(_mm256_maddubs_epi16(wba, _mm256_sign_epi8(xb, wb)), ones),
                ));
            }}; }
            step!(p0, a0); step!(p1, a1); step!(p2, a2); step!(p3, a3);
            k += 64;
        }
        let ws = scales[n * ng + g];
        s0 += (hsum32(a0) as f32) * ws * xs[t * ng + g];
        s1 += (hsum32(a1) as f32) * ws * xs[(t + 1) * ng + g];
        s2 += (hsum32(a2) as f32) * ws * xs[(t + 2) * ng + g];
        s3 += (hsum32(a3) as f32) * ws * xs[(t + 3) * ng + g];
    }
    let op = out_ptr as *mut f32;
    *op.add(t * out_dim + n) = s0; *op.add((t + 1) * out_dim + n) = s1;
    *op.add((t + 2) * out_dim + n) = s2; *op.add((t + 3) * out_dim + n) = s3;
}

#[allow(clippy::too_many_arguments)]
unsafe fn i8_m2n4(codes: &[u8], scales: &[f32], cents: &[i8; 16], ng: usize, stride: usize, gsz: usize, in_dim: usize, out_dim: usize, n: usize, t: usize, xi: &[i8], xs: &[f32], out_ptr: usize) {
    use std::arch::x86_64::*;
    let lut_256 = _mm256_broadcastsi128_si256(_mm_loadu_si128(cents.as_ptr() as *const __m128i));
    let low_nib = _mm256_set1_epi8(0x0F);
    let ones = _mm256_set1_epi16(1);
    let mut s = [0.0f32; 8]; // [m=0..2][n=0..4]
    for g in 0..ng {
        let c0 = codes.as_ptr().add((n * ng + g) * stride);
        let c1 = codes.as_ptr().add(((n + 1) * ng + g) * stride);
        let c2 = codes.as_ptr().add(((n + 2) * ng + g) * stride);
        let c3 = codes.as_ptr().add(((n + 3) * ng + g) * stride);
        let p0 = xi.as_ptr().add(t * in_dim + g * gsz);
        let p1 = p0.add(in_dim);
        let mut a = [_mm256_setzero_si256(); 8];
        let mut k = 0usize;
        while k + 64 <= gsz {
            let x0a = _mm256_loadu_si256(p0.add(k) as *const __m256i);
            let x0b = _mm256_loadu_si256(p0.add(k + 32) as *const __m256i);
            let x1a = _mm256_loadu_si256(p1.add(k) as *const __m256i);
            let x1b = _mm256_loadu_si256(p1.add(k + 32) as *const __m256i);
            macro_rules! do_n { ($cp:expr, $idx:expr) => {{
                let (wa, wb, waa, wba) = unpack_w64_i8($cp.add(k / 2), lut_256, low_nib);
                a[$idx] = _mm256_add_epi32(a[$idx], _mm256_add_epi32(
                    _mm256_madd_epi16(_mm256_maddubs_epi16(waa, _mm256_sign_epi8(x0a, wa)), ones),
                    _mm256_madd_epi16(_mm256_maddubs_epi16(wba, _mm256_sign_epi8(x0b, wb)), ones),
                ));
                a[$idx + 4] = _mm256_add_epi32(a[$idx + 4], _mm256_add_epi32(
                    _mm256_madd_epi16(_mm256_maddubs_epi16(waa, _mm256_sign_epi8(x1a, wa)), ones),
                    _mm256_madd_epi16(_mm256_maddubs_epi16(wba, _mm256_sign_epi8(x1b, wb)), ones),
                ));
            }}; }
            do_n!(c0, 0); do_n!(c1, 1); do_n!(c2, 2); do_n!(c3, 3);
            k += 64;
        }
        let xs0 = xs[t * ng + g];
        let xs1 = xs[(t + 1) * ng + g];
        for ni in 0..4 {
            let ws = scales[(n + ni) * ng + g];
            s[ni] += (hsum32(a[ni]) as f32) * ws * xs0;
            s[4 + ni] += (hsum32(a[4 + ni]) as f32) * ws * xs1;
        }
    }
    let op = out_ptr as *mut f32;
    for ni in 0..4 {
        *op.add(t * out_dim + n + ni) = s[ni];
        *op.add((t + 1) * out_dim + n + ni) = s[4 + ni];
    }
}

#[allow(clippy::too_many_arguments)]
unsafe fn i8_m4n2(codes: &[u8], scales: &[f32], cents: &[i8; 16], ng: usize, stride: usize, gsz: usize, in_dim: usize, out_dim: usize, n: usize, t: usize, xi: &[i8], xs: &[f32], out_ptr: usize) {
    use std::arch::x86_64::*;
    let lut_256 = _mm256_broadcastsi128_si256(_mm_loadu_si128(cents.as_ptr() as *const __m128i));
    let low_nib = _mm256_set1_epi8(0x0F);
    let ones = _mm256_set1_epi16(1);
    let mut s = [0.0f32; 8];
    for g in 0..ng {
        let c0 = codes.as_ptr().add((n * ng + g) * stride);
        let c1 = codes.as_ptr().add(((n + 1) * ng + g) * stride);
        let p0 = xi.as_ptr().add(t * in_dim + g * gsz);
        let p1 = p0.add(in_dim); let p2 = p1.add(in_dim); let p3 = p2.add(in_dim);
        let mut a = [_mm256_setzero_si256(); 8];
        let mut k = 0usize;
        while k + 64 <= gsz {
            let (wa0, wb0, waa0, wba0) = unpack_w64_i8(c0.add(k / 2), lut_256, low_nib);
            let (wa1, wb1, waa1, wba1) = unpack_w64_i8(c1.add(k / 2), lut_256, low_nib);
            macro_rules! step { ($p:expr, $m:expr) => {{
                let xa = _mm256_loadu_si256($p.add(k) as *const __m256i);
                let xb = _mm256_loadu_si256($p.add(k + 32) as *const __m256i);
                a[$m * 2] = _mm256_add_epi32(a[$m * 2], _mm256_add_epi32(
                    _mm256_madd_epi16(_mm256_maddubs_epi16(waa0, _mm256_sign_epi8(xa, wa0)), ones),
                    _mm256_madd_epi16(_mm256_maddubs_epi16(wba0, _mm256_sign_epi8(xb, wb0)), ones),
                ));
                a[$m * 2 + 1] = _mm256_add_epi32(a[$m * 2 + 1], _mm256_add_epi32(
                    _mm256_madd_epi16(_mm256_maddubs_epi16(waa1, _mm256_sign_epi8(xa, wa1)), ones),
                    _mm256_madd_epi16(_mm256_maddubs_epi16(wba1, _mm256_sign_epi8(xb, wb1)), ones),
                ));
            }}; }
            step!(p0, 0); step!(p1, 1); step!(p2, 2); step!(p3, 3);
            k += 64;
        }
        let ws0 = scales[n * ng + g]; let ws1 = scales[(n + 1) * ng + g];
        for m in 0..4 {
            let xsm = xs[(t + m) * ng + g];
            s[m * 2] += (hsum32(a[m * 2]) as f32) * ws0 * xsm;
            s[m * 2 + 1] += (hsum32(a[m * 2 + 1]) as f32) * ws1 * xsm;
        }
    }
    let op = out_ptr as *mut f32;
    for m in 0..4 {
        *op.add((t + m) * out_dim + n) = s[m * 2];
        *op.add((t + m) * out_dim + n + 1) = s[m * 2 + 1];
    }
}

#[allow(clippy::too_many_arguments)]
unsafe fn i8_m8n1(codes: &[u8], scales: &[f32], cents: &[i8; 16], ng: usize, stride: usize, gsz: usize, in_dim: usize, out_dim: usize, n: usize, t: usize, xi: &[i8], xs: &[f32], out_ptr: usize) {
    use std::arch::x86_64::*;
    let lut_256 = _mm256_broadcastsi128_si256(_mm_loadu_si128(cents.as_ptr() as *const __m128i));
    let low_nib = _mm256_set1_epi8(0x0F);
    let ones = _mm256_set1_epi16(1);
    let mut s = [0.0f32; 8];
    for g in 0..ng {
        let cp = codes.as_ptr().add((n * ng + g) * stride);
        let pbase = xi.as_ptr().add(t * in_dim + g * gsz);
        let mut a = [_mm256_setzero_si256(); 8];
        let mut k = 0usize;
        while k + 64 <= gsz {
            let (wa, wb, waa, wba) = unpack_w64_i8(cp.add(k / 2), lut_256, low_nib);
            for m in 0..8 {
                let p = pbase.add(m * in_dim);
                let xa = _mm256_loadu_si256(p.add(k) as *const __m256i);
                let xb = _mm256_loadu_si256(p.add(k + 32) as *const __m256i);
                a[m] = _mm256_add_epi32(a[m], _mm256_add_epi32(
                    _mm256_madd_epi16(_mm256_maddubs_epi16(waa, _mm256_sign_epi8(xa, wa)), ones),
                    _mm256_madd_epi16(_mm256_maddubs_epi16(wba, _mm256_sign_epi8(xb, wb)), ones),
                ));
            }
            k += 64;
        }
        let ws = scales[n * ng + g];
        for m in 0..8 {
            s[m] += (hsum32(a[m]) as f32) * ws * xs[(t + m) * ng + g];
        }
    }
    let op = out_ptr as *mut f32;
    for m in 0..8 { *op.add((t + m) * out_dim + n) = s[m]; }
}

fn scalar_f32_dot(codes: &[u8], scales: &[f32], lut: &[f32; 16], ng: usize, stride: usize, gsz: usize, _in_dim: usize, n: usize, x: &[f32]) -> f32 {
    let mut sum = 0.0f32;
    for g in 0..ng {
        let c = &codes[(n * ng + g) * stride..(n * ng + g + 1) * stride];
        let xg = &x[g * gsz..(g + 1) * gsz];
        let mut gs = 0.0f32;
        for (p, &b) in xg.chunks_exact(2).zip(c) {
            gs += lut[(b & 15) as usize] * p[0] + lut[(b >> 4) as usize] * p[1];
        }
        sum += scales[n * ng + g] * gs;
    }
    sum
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2", enable = "fma")]
unsafe fn hsum_ps(v: std::arch::x86_64::__m256) -> f32 {
    use std::arch::x86_64::*;
    let lo = _mm256_castps256_ps128(v);
    let hi = _mm256_extractf128_ps(v, 1);
    let s1 = _mm_add_ps(lo, hi);
    let s2 = _mm_hadd_ps(s1, s1);
    let s3 = _mm_hadd_ps(s2, s2);
    _mm_cvtss_f32(s3)
}

#[allow(clippy::too_many_arguments)]
#[target_feature(enable = "avx2", enable = "fma")]
unsafe fn f32_m4n2(codes: &[u8], scales: &[f32], lut: &[f32; 16], ng: usize, stride: usize, gsz: usize, in_dim: usize, out_dim: usize, n: usize, t: usize, x: &[f32], out_ptr: usize) {
    use std::arch::x86_64::*;
    let lut_lo = _mm256_loadu_ps(lut.as_ptr());
    let lut_hi = _mm256_loadu_ps(lut.as_ptr().add(8));
    let low_mask = _mm256_set1_epi32(0x0F);
    let mask_b3 = _mm256_set1_epi32(8);
    let mut tot = [_mm256_setzero_ps(); 8];
    for g in 0..ng {
        let c0 = codes.as_ptr().add((n * ng + g) * stride);
        let c1 = codes.as_ptr().add(((n + 1) * ng + g) * stride);
        let p0 = x.as_ptr().add(t * in_dim + g * gsz);
        let p1 = p0.add(in_dim); let p2 = p1.add(in_dim); let p3 = p2.add(in_dim);
        let mut a = [_mm256_setzero_ps(); 8];
        let mut k = 0usize;
        let dec = |cp: *const u8, kk: usize| -> (__m256, __m256) {
            let raw8 = _mm_loadl_epi64(cp.add(kk / 2) as *const __m128i);
            let b32 = _mm256_cvtepu8_epi32(raw8);
            let ie = _mm256_and_si256(b32, low_mask);
            let io = _mm256_srli_epi32(b32, 4);
            let we = _mm256_blendv_ps(_mm256_permutevar8x32_ps(lut_lo, ie), _mm256_permutevar8x32_ps(lut_hi, ie), _mm256_castsi256_ps(_mm256_cmpeq_epi32(_mm256_and_si256(ie, mask_b3), mask_b3)));
            let wo = _mm256_blendv_ps(_mm256_permutevar8x32_ps(lut_lo, io), _mm256_permutevar8x32_ps(lut_hi, io), _mm256_castsi256_ps(_mm256_cmpeq_epi32(_mm256_and_si256(io, mask_b3), mask_b3)));
            let l128 = _mm256_unpacklo_ps(we, wo);
            let h128 = _mm256_unpackhi_ps(we, wo);
            (_mm256_permute2f128_ps(l128, h128, 0x20), _mm256_permute2f128_ps(l128, h128, 0x31))
        };
        while k + 16 <= gsz {
            let (w0a, w0b) = dec(c0, k);
            let (w1a, w1b) = dec(c1, k);
            macro_rules! fma_m { ($p:expr, $m:expr) => {{
                let xv0 = _mm256_loadu_ps($p.add(k));
                let xv1 = _mm256_loadu_ps($p.add(k + 8));
                a[$m * 2] = _mm256_fmadd_ps(w0a, xv0, a[$m * 2]);
                a[$m * 2] = _mm256_fmadd_ps(w0b, xv1, a[$m * 2]);
                a[$m * 2 + 1] = _mm256_fmadd_ps(w1a, xv0, a[$m * 2 + 1]);
                a[$m * 2 + 1] = _mm256_fmadd_ps(w1b, xv1, a[$m * 2 + 1]);
            }}; }
            fma_m!(p0, 0); fma_m!(p1, 1); fma_m!(p2, 2); fma_m!(p3, 3);
            k += 16;
        }
        let s0 = _mm256_set1_ps(scales[n * ng + g]);
        let s1 = _mm256_set1_ps(scales[(n + 1) * ng + g]);
        for m in 0..4 {
            tot[m * 2] = _mm256_fmadd_ps(a[m * 2], s0, tot[m * 2]);
            tot[m * 2 + 1] = _mm256_fmadd_ps(a[m * 2 + 1], s1, tot[m * 2 + 1]);
        }
    }
    let op = out_ptr as *mut f32;
    for m in 0..4 {
        *op.add((t + m) * out_dim + n) = hsum_ps(tot[m * 2]);
        *op.add((t + m) * out_dim + n + 1) = hsum_ps(tot[m * 2 + 1]);
    }
}

#[target_feature(enable = "avx2", enable = "fma")]
unsafe fn sgemm_m2n4(w: &[f32], in_dim: usize, out_dim: usize, n: usize, t: usize, x: &[f32], out_ptr: usize) {
    use std::arch::x86_64::*;
    let w0 = w.as_ptr().add(n * in_dim);
    let w1 = w0.add(in_dim); let w2 = w1.add(in_dim); let w3 = w2.add(in_dim);
    let x0 = x.as_ptr().add(t * in_dim); let x1 = x0.add(in_dim);
    let mut a = [_mm256_setzero_ps(); 8];
    let mut k = 0usize;
    while k + 8 <= in_dim {
        let xv0 = _mm256_loadu_ps(x0.add(k));
        let xv1 = _mm256_loadu_ps(x1.add(k));
        let wv0 = _mm256_loadu_ps(w0.add(k)); let wv1 = _mm256_loadu_ps(w1.add(k));
        let wv2 = _mm256_loadu_ps(w2.add(k)); let wv3 = _mm256_loadu_ps(w3.add(k));
        a[0] = _mm256_fmadd_ps(wv0, xv0, a[0]); a[1] = _mm256_fmadd_ps(wv1, xv0, a[1]);
        a[2] = _mm256_fmadd_ps(wv2, xv0, a[2]); a[3] = _mm256_fmadd_ps(wv3, xv0, a[3]);
        a[4] = _mm256_fmadd_ps(wv0, xv1, a[4]); a[5] = _mm256_fmadd_ps(wv1, xv1, a[5]);
        a[6] = _mm256_fmadd_ps(wv2, xv1, a[6]); a[7] = _mm256_fmadd_ps(wv3, xv1, a[7]);
        k += 8;
    }
    let op = out_ptr as *mut f32;
    for ni in 0..4 {
        *op.add(t * out_dim + n + ni) = hsum_ps(a[ni]);
        *op.add((t + 1) * out_dim + n + ni) = hsum_ps(a[4 + ni]);
    }
}

pub fn build_c01_cpu_layers(
    qls: &[(QuantizedLinear, QuantizedLinear, QuantizedLinear, QuantizedLinear, QuantizedLinear, QuantizedLinear, QuantizedLinear)],
    fp16: &[F32LayerWeights],
    flavor: C01CpuFlavor,
) -> (Vec<C01PackedLayer>, usize) {
    let mut out = Vec::with_capacity(NUM_LAYERS);
    let mut bytes = 0usize;
    for l in 0..NUM_LAYERS {
        let (ref q, ref k, ref v, ref o, ref g, ref u, ref d) = qls[l];
        let pq = C01PackedLinear::from_quantized(q, flavor);
        let pk = C01PackedLinear::from_quantized(k, flavor);
        let pv = C01PackedLinear::from_quantized(v, flavor);
        let po = C01PackedLinear::from_quantized(o, flavor);
        let pg = C01PackedLinear::from_quantized(g, flavor);
        let pu = C01PackedLinear::from_quantized(u, flavor);
        let pd = C01PackedLinear::from_quantized(d, flavor);
        bytes += pq.active_bytes() + pk.active_bytes() + pv.active_bytes()
            + po.active_bytes() + pg.active_bytes() + pu.active_bytes() + pd.active_bytes()
            + HIDDEN_SIZE * 4 * 2;
        out.push(C01PackedLayer {
            in_norm: fp16[l].in_norm.clone(),
            q: pq, k: pk, v: pv, o: po,
            post_norm: fp16[l].post_norm.clone(),
            gate: pg, up: pu, down: pd,
        });
    }
    (out, bytes)
}

pub struct C01PackedLayer {
    pub in_norm: Vec<f32>,
    pub q: C01PackedLinear,
    pub k: C01PackedLinear,
    pub v: C01PackedLinear,
    pub o: C01PackedLinear,
    pub post_norm: Vec<f32>,
    pub gate: C01PackedLinear,
    pub up: C01PackedLinear,
    pub down: C01PackedLinear,
}

impl C01PackedLayer {
    pub fn proj(&self, kind: ProjKind) -> &C01PackedLinear {
        match kind {
            ProjKind::Q => &self.q,
            ProjKind::K => &self.k,
            ProjKind::V => &self.v,
            ProjKind::O => &self.o,
            ProjKind::Gate => &self.gate,
            ProjKind::Up => &self.up,
            ProjKind::Down => &self.down,
        }
    }
}

#[allow(dead_code)]
fn _check_rot(_: &SignedBlockHadamard) {}

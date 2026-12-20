use half::f16;
use rayon::prelude::*;
use serde::{Deserialize, Serialize};

use crystallis_core::F32LinearWeight;
use crystallis_quant::{group_packed_bytes, QuantizedLinear, SignedBlockHadamard};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum CpuKernelFlavor {
    /// Exact F32 register LUT (`vpermps` + `vblendvps`) tiled across up to 4 token rows
    F32RegLut,
    /// AVX2 `vpshufb` int8 LUT + `vpmaddubs_epi16` + `vpmaddwd` (group-wise i8 activation quant)
    Avx2Int8Shuffle,
    /// 2-bit algebraic bit-plane dot product `a * S0 + (b - a) * S1` (§22)
    Q2SignMagBitPlane,
    /// 2-bit register LUT
    Q2RegLut,
    /// 3-bit packed decode
    Q3Packed,
    /// 8-bit scalar quantized
    Q8Scalar,
}

impl CpuKernelFlavor {
    pub fn label(self) -> &'static str {
        match self {
            Self::F32RegLut => "q4_f32_reg_lut",
            Self::Avx2Int8Shuffle => "q4_avx2_i8_vpshufb",
            Self::Q2SignMagBitPlane => "q2_sign_mag_bitplane",
            Self::Q2RegLut => "q2_f32_reg_lut",
            Self::Q3Packed => "q3_packed_lut",
            Self::Q8Scalar => "q8_scalar",
        }
    }
}

/// CPU-native quantized linear matrix stored specifically for fast multi-row L3 streaming
/// without full-matrix dequantization.
pub struct CpuPackedLinear {
    pub out_dim: usize,
    pub in_dim: usize,
    pub bits: u8,
    pub group_size: usize,
    pub rotated: bool,
    pub flavor: CpuKernelFlavor,
    pub packed_codes: Vec<u8>,
    pub scales_f32: Vec<f32>,
    pub centroids_f32: Vec<f32>,
    /// Pre-quantized symmetric int8 centroids [-127..127] + float multiplier for Avx2Int8Shuffle
    pub centroids_i8: [i8; 16],
    pub i8_cent_scale: f32,
    /// Sign/magnitude 64-bit planes for Q2SignMagBitPlane
    pub q2_sign_neg: Vec<u64>,
    pub q2_mag: Vec<u64>,
    pub q2_a: f32,
    pub q2_b_minus_a: f32,
}

impl CpuPackedLinear {
    pub fn from_quantized(q: &QuantizedLinear, flavor: CpuKernelFlavor) -> Self {
        let scales_f32: Vec<f32> = q
            .scales_f16
            .iter()
            .map(|&bits| f16::from_bits(bits).to_f32())
            .collect();
        let mut centroids_i8 = [0i8; 16];
        let max_c = q
            .codebook
            .centroids
            .iter()
            .map(|v| v.abs())
            .fold(0.0f32, f32::max)
            .max(1e-6);
        let i8_cent_scale = max_c / 127.0;
        for (i, &c) in q.codebook.centroids.iter().take(16).enumerate() {
            centroids_i8[i] = (c / i8_cent_scale).round().clamp(-127.0, 127.0) as i8;
        }
        let (q2_sign_neg, q2_mag, q2_a, q2_b_minus_a) = if q.bits == 2 {
            q.extract_2bit_bitplanes()
        } else {
            (Vec::new(), Vec::new(), 0.0, 0.0)
        };
        Self {
            out_dim: q.out_dim,
            in_dim: q.in_dim,
            bits: q.bits,
            group_size: q.group_size,
            rotated: q.rotated,
            flavor,
            packed_codes: q.packed_codes.clone(),
            scales_f32,
            centroids_f32: q.codebook.centroids.clone(),
            centroids_i8,
            i8_cent_scale,
            q2_sign_neg,
            q2_mag,
            q2_a,
            q2_b_minus_a,
        }
    }

    pub fn active_bytes(&self) -> usize {
        self.packed_codes.len()
            + self.scales_f32.len() * 4
            + self.q2_sign_neg.len() * 8
            + self.q2_mag.len() * 8
    }

    /// Computes `Y[T, N] = X_rot[T, K] @ W^T[K, N]` into `out[T * N]` (zero full-matrix alloc!).
    /// `x_rot` already has `SignedBlockHadamard` applied if `self.rotated == true`.
    pub fn matmul_into(&self, x_rot: &[f32], t_rows: usize, out: &mut [f32], num_threads: usize) {
        assert_eq!(x_rot.len(), t_rows * self.in_dim);
        assert_eq!(out.len(), t_rows * self.out_dim);
        match self.flavor {
            CpuKernelFlavor::Avx2Int8Shuffle => {
                self.matmul_q4_avx2_i8(x_rot, t_rows, out, num_threads);
            }
            CpuKernelFlavor::F32RegLut => {
                self.matmul_q4_f32_lut(x_rot, t_rows, out, num_threads);
            }
            CpuKernelFlavor::Q2SignMagBitPlane => {
                self.matmul_q2_bitplane(x_rot, t_rows, out, num_threads);
            }
            CpuKernelFlavor::Q2RegLut | CpuKernelFlavor::Q3Packed | CpuKernelFlavor::Q8Scalar => {
                self.matmul_generic_tiled(x_rot, t_rows, out, num_threads);
            }
        }
    }

    fn matmul_q4_f32_lut(&self, x: &[f32], t_rows: usize, out: &mut [f32], num_threads: usize) {
        let in_dim = self.in_dim;
        let out_dim = self.out_dim;
        let gsz = self.group_size;
        let ng = in_dim / gsz;
        let stride = gsz / 2;
        let mut lut16 = [0.0f32; 16];
        lut16[..self.centroids_f32.len().min(16)]
            .copy_from_slice(&self.centroids_f32[..self.centroids_f32.len().min(16)]);

        // Tile 4 output rows at a time in parallel (chunk output rows along transpose-friendly N tiles)
        // Wait: `out` is [T, N], so par across N slices writes into strided positions, OR compute
        // into per-task N-slice or par_chunks over rows of W and scatter. To keep zero allocs cleanly,
        // compute `[N_chunk, T]` local or process T=1 directly into out[n], and for T>1 write row-wise:
        // Wait: transpose `out` vs direct strided writes: for `T <= 512`, a N-block of 64 outputs writes
        // 64 * 4 = 256 bytes per token row sequentially! Even simpler: write row-by-row for a chunk of N,
        // wait - Rust `par_chunks_mut` on `out` can split by `t` when `T >= num_threads * 4`, OR collect
        // N-chunks across threads when `T` is small! Let's split N chunks into thread-local `[chunk_n]` or
        // for small T (`<= 64`) fill `[T, out_dim]` via small stack/scratch tile `[chunk_n, T]`? No, better:
        // `out` has rows `[T, out_dim]`. If we parallelize over **N output columns**, each worker needs to
        // write `out[t * out_dim + n]`, which in safe Rust cannot share `&mut out`. So we compute
        // `[out_dim, T]` first in a preallocated buffer? Wait: transpose `[N, T] -> [T, N]` for 3072*512 is just 6 MB and ultra cache-friendly!
        // Wait: even better, process T in chunks of up to 4 rows, or store `out` sequentially per worker into `cols`?
        // Actually in `scope`: split `n_chunks` cleanly using unsafe `SyncPtr`? No unsafe slice aliasing!
        // Because `t * out_dim + (n_start..n_end)` for disjoint `n_start..n_end` are strictly disjoint across all `t`!
        let n_chunks = out_dim.div_ceil(32);
        let worker_count = num_threads.max(1).min(n_chunks);
        let chunk_per_worker = out_dim.div_ceil(worker_count);
        // Transpose X_rot [T, K] to blocks of 4 tokens cleanly when T > 1? No, x[t*K + k] for 4 sequential t is fine in L2!
        let out_ptr_usize = out.as_mut_ptr() as usize;
        let run_range = |n0: usize, n1: usize| {
            for n in n0..n1 {
                let row_codes = &self.packed_codes[n * ng * stride..(n + 1) * ng * stride];
                let row_scales = &self.scales_f32[n * ng..(n + 1) * ng];
                let mut t = 0usize;
                while t + 4 <= t_rows {
                    let x0 = &x[t * in_dim..(t + 1) * in_dim];
                    let x1 = &x[(t + 1) * in_dim..(t + 2) * in_dim];
                    let x2 = &x[(t + 2) * in_dim..(t + 3) * in_dim];
                    let x3 = &x[(t + 3) * in_dim..(t + 4) * in_dim];
                    let (y0, y1, y2, y3) =
                        dot_q4_f32_row4(row_codes, row_scales, &lut16, gsz, x0, x1, x2, x3);
                    unsafe {
                        let ptr = out_ptr_usize as *mut f32;
                        *ptr.add(t * out_dim + n) = y0;
                        *ptr.add((t + 1) * out_dim + n) = y1;
                        *ptr.add((t + 2) * out_dim + n) = y2;
                        *ptr.add((t + 3) * out_dim + n) = y3;
                    }
                    t += 4;
                }
                while t < t_rows {
                    let x0 = &x[t * in_dim..(t + 1) * in_dim];
                    let y0 = dot_q4_f32_row1(row_codes, row_scales, &lut16, gsz, x0);
                    unsafe {
                        let ptr = out_ptr_usize as *mut f32;
                        *ptr.add(t * out_dim + n) = y0;
                    }
                    t += 1;
                }
            }
        };

        if worker_count <= 1 {
            run_range(0, out_dim);
        } else {
            (0..worker_count).into_par_iter().for_each(|w| {
                let n0 = w * chunk_per_worker;
                let n1 = ((w + 1) * chunk_per_worker).min(out_dim);
                if n0 < n1 {
                    run_range(n0, n1);
                }
            });
        }
    }

    fn matmul_q4_avx2_i8(&self, x: &[f32], t_rows: usize, out: &mut [f32], num_threads: usize) {
        let in_dim = self.in_dim;
        let out_dim = self.out_dim;
        let gsz = self.group_size;
        let ng = in_dim / gsz;
        let stride = gsz / 2;

        // Dynamically quantize activation matrix X[T, K] to symmetric int8 + per-(t,g) f32 scale
        let mut x_i8 = vec![0i8; t_rows * in_dim];
        let mut x_scales = vec![0.0f32; t_rows * ng];
        for t in 0..t_rows {
            for g in 0..ng {
                let src = &x[t * in_dim + g * gsz..t * in_dim + (g + 1) * gsz];
                let dst = &mut x_i8[t * in_dim + g * gsz..t * in_dim + (g + 1) * gsz];
                let mut m = 0.0f32;
                for &v in src {
                    m = m.max(v.abs());
                }
                let sc = if m > 1e-12 { m / 127.0 } else { 0.0 };
                x_scales[t * ng + g] = sc * self.i8_cent_scale;
                if sc > 0.0 {
                    let inv = 1.0 / sc;
                    for (d, &s) in dst.iter_mut().zip(src) {
                        *d = (s * inv).round().clamp(-127.0, 127.0) as i8;
                    }
                }
            }
        }

        let worker_count = num_threads.max(1).min(out_dim);
        let chunk_per_worker = out_dim.div_ceil(worker_count);
        let out_ptr_usize = out.as_mut_ptr() as usize;
        let run_range = |n0: usize, n1: usize| {
            for n in n0..n1 {
                let row_codes = &self.packed_codes[n * ng * stride..(n + 1) * ng * stride];
                let row_scales = &self.scales_f32[n * ng..(n + 1) * ng];
                let mut t = 0usize;
                while t + 4 <= t_rows {
                    let y = dot_q4_i8_row4(
                        row_codes,
                        row_scales,
                        &self.centroids_i8,
                        gsz,
                        &x_i8[t * in_dim..(t + 1) * in_dim],
                        &x_i8[(t + 1) * in_dim..(t + 2) * in_dim],
                        &x_i8[(t + 2) * in_dim..(t + 3) * in_dim],
                        &x_i8[(t + 3) * in_dim..(t + 4) * in_dim],
                        &x_scales[t * ng..(t + 1) * ng],
                        &x_scales[(t + 1) * ng..(t + 2) * ng],
                        &x_scales[(t + 2) * ng..(t + 3) * ng],
                        &x_scales[(t + 3) * ng..(t + 4) * ng],
                    );
                    unsafe {
                        let ptr = out_ptr_usize as *mut f32;
                        *ptr.add(t * out_dim + n) = y.0;
                        *ptr.add((t + 1) * out_dim + n) = y.1;
                        *ptr.add((t + 2) * out_dim + n) = y.2;
                        *ptr.add((t + 3) * out_dim + n) = y.3;
                    }
                    t += 4;
                }
                while t < t_rows {
                    let xr = &x_i8[t * in_dim..(t + 1) * in_dim];
                    let xs = &x_scales[t * ng..(t + 1) * ng];
                    let y = dot_q4_i8_row1(row_codes, row_scales, &self.centroids_i8, gsz, xr, xs);
                    unsafe {
                        let ptr = out_ptr_usize as *mut f32;
                        *ptr.add(t * out_dim + n) = y;
                    }
                    t += 1;
                }
            }
        };

        if worker_count <= 1 {
            run_range(0, out_dim);
        } else {
            (0..worker_count).into_par_iter().for_each(|w| {
                let n0 = w * chunk_per_worker;
                let n1 = ((w + 1) * chunk_per_worker).min(out_dim);
                if n0 < n1 {
                    run_range(n0, n1);
                }
            });
        }
    }

    fn matmul_q2_bitplane(&self, x: &[f32], t_rows: usize, out: &mut [f32], num_threads: usize) {
        let in_dim = self.in_dim;
        let out_dim = self.out_dim;
        let gsz = self.group_size;
        let ng = in_dim / gsz;
        let words_per_grp = gsz / 64;
        let worker_count = num_threads.max(1).min(out_dim);
        let chunk_per_worker = out_dim.div_ceil(worker_count);
        let out_ptr_usize = out.as_mut_ptr() as usize;
        let a = self.q2_a;
        let b_m_a = self.q2_b_minus_a;

        let run_range = |n0: usize, n1: usize| {
            for n in n0..n1 {
                let row_scales = &self.scales_f32[n * ng..(n + 1) * ng];
                let w_off = n * ng * words_per_grp;
                let row_s = &self.q2_sign_neg[w_off..w_off + ng * words_per_grp];
                let row_m = &self.q2_mag[w_off..w_off + ng * words_per_grp];
                for t in 0..t_rows {
                    let xr = &x[t * in_dim..(t + 1) * in_dim];
                    let mut total = 0.0f32;
                    for g in 0..ng {
                        let xg = &xr[g * gsz..(g + 1) * gsz];
                        let sg = &row_s[g * words_per_grp..(g + 1) * words_per_grp];
                        let mg = &row_m[g * words_per_grp..(g + 1) * words_per_grp];
                        let (s0, s1) = dot_q2_bitplane_group(sg, mg, xg);
                        total += row_scales[g] * (a * s0 + b_m_a * s1);
                    }
                    unsafe {
                        let ptr = out_ptr_usize as *mut f32;
                        *ptr.add(t * out_dim + n) = total;
                    }
                }
            }
        };

        if worker_count <= 1 {
            run_range(0, out_dim);
        } else {
            (0..worker_count).into_par_iter().for_each(|w| {
                let n0 = w * chunk_per_worker;
                let n1 = ((w + 1) * chunk_per_worker).min(out_dim);
                if n0 < n1 {
                    run_range(n0, n1);
                }
            });
        }
    }

    fn matmul_generic_tiled(&self, x: &[f32], t_rows: usize, out: &mut [f32], num_threads: usize) {
        let in_dim = self.in_dim;
        let out_dim = self.out_dim;
        let gsz = self.group_size;
        let ng = in_dim / gsz;
        let stride = group_packed_bytes(gsz, self.bits);
        let cents = &self.centroids_f32;
        let worker_count = num_threads.max(1).min(out_dim);
        let chunk_per_worker = out_dim.div_ceil(worker_count);
        let out_ptr_usize = out.as_mut_ptr() as usize;

        let run_range = |n0: usize, n1: usize| {
            for n in n0..n1 {
                let row_codes = &self.packed_codes[n * ng * stride..(n + 1) * ng * stride];
                let row_scales = &self.scales_f32[n * ng..(n + 1) * ng];
                for t in 0..t_rows {
                    let xr = &x[t * in_dim..(t + 1) * in_dim];
                    let mut sum = 0.0f32;
                    for g in 0..ng {
                        let xg = &xr[g * gsz..(g + 1) * gsz];
                        let src = &row_codes[g * stride..(g + 1) * stride];
                        let mut gsum = 0.0f32;
                        match self.bits {
                            2 => {
                                for (quad, &b) in xg.chunks_exact(4).zip(src) {
                                    gsum += cents[(b & 3) as usize] * quad[0]
                                        + cents[((b >> 2) & 3) as usize] * quad[1]
                                        + cents[((b >> 4) & 3) as usize] * quad[2]
                                        + cents[((b >> 6) & 3) as usize] * quad[3];
                                }
                            }
                            3 => {
                                for (oct, s3) in xg.chunks_exact(8).zip(src.chunks_exact(3)) {
                                    let acc = u32::from(s3[0])
                                        | (u32::from(s3[1]) << 8)
                                        | (u32::from(s3[2]) << 16);
                                    for i in 0..8 {
                                        gsum += cents[((acc >> (i * 3)) & 0x07) as usize] * oct[i];
                                    }
                                }
                            }
                            8 => {
                                for (&xv, &c) in xg.iter().zip(src) {
                                    gsum += cents[c as usize] * xv;
                                }
                            }
                            _ => unreachable!(),
                        }
                        sum += row_scales[g] * gsum;
                    }
                    unsafe {
                        let ptr = out_ptr_usize as *mut f32;
                        *ptr.add(t * out_dim + n) = sum;
                    }
                }
            }
        };

        if worker_count <= 1 {
            run_range(0, out_dim);
        } else {
            (0..worker_count).into_par_iter().for_each(|w| {
                let n0 = w * chunk_per_worker;
                let n1 = ((w + 1) * chunk_per_worker).min(out_dim);
                if n0 < n1 {
                    run_range(n0, n1);
                }
            });
        }
    }
}

#[inline]
fn dot_q4_f32_row1(
    row_codes: &[u8],
    row_scales: &[f32],
    lut: &[f32; 16],
    gsz: usize,
    x: &[f32],
) -> f32 {
    #[cfg(target_arch = "x86_64")]
    if is_x86_feature_detected!("avx2") && is_x86_feature_detected!("fma") {
        return unsafe { dot_q4_f32_row1_avx2(row_codes, row_scales, lut, gsz, x) };
    }
    let stride = gsz / 2;
    let mut sum = 0.0f32;
    for (g, &scale) in row_scales.iter().enumerate() {
        let codes = &row_codes[g * stride..(g + 1) * stride];
        let xg = &x[g * gsz..(g + 1) * gsz];
        let mut gsum = 0.0f32;
        for (pair, &b) in xg.chunks_exact(2).zip(codes) {
            gsum += lut[(b & 0x0F) as usize] * pair[0] + lut[(b >> 4) as usize] * pair[1];
        }
        sum += scale * gsum;
    }
    sum
}

#[inline]
fn dot_q4_f32_row4(
    row_codes: &[u8],
    row_scales: &[f32],
    lut: &[f32; 16],
    gsz: usize,
    x0: &[f32],
    x1: &[f32],
    x2: &[f32],
    x3: &[f32],
) -> (f32, f32, f32, f32) {
    #[cfg(target_arch = "x86_64")]
    if is_x86_feature_detected!("avx2") && is_x86_feature_detected!("fma") {
        return unsafe { dot_q4_f32_row4_avx2(row_codes, row_scales, lut, gsz, x0, x1, x2, x3) };
    }
    (
        dot_q4_f32_row1(row_codes, row_scales, lut, gsz, x0),
        dot_q4_f32_row1(row_codes, row_scales, lut, gsz, x1),
        dot_q4_f32_row1(row_codes, row_scales, lut, gsz, x2),
        dot_q4_f32_row1(row_codes, row_scales, lut, gsz, x3),
    )
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2", enable = "fma")]
unsafe fn hsum256_ps(v: std::arch::x86_64::__m256) -> f32 {
    use std::arch::x86_64::*;
    let lo = _mm256_castps256_ps128(v);
    let hi = _mm256_extractf128_ps(v, 1);
    let s1 = _mm_add_ps(lo, hi);
    let s2 = _mm_hadd_ps(s1, s1);
    let s3 = _mm_hadd_ps(s2, s2);
    _mm_cvtss_f32(s3)
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2", enable = "fma")]
unsafe fn lookup16_f32_8lanes(
    lut_lo: std::arch::x86_64::__m256,
    lut_hi: std::arch::x86_64::__m256,
    nibbles: std::arch::x86_64::__m256i,
) -> std::arch::x86_64::__m256 {
    use std::arch::x86_64::*;
    let mask_bit3 = _mm256_set1_epi32(8);
    let a = _mm256_permutevar8x32_ps(lut_lo, nibbles);
    let b = _mm256_permutevar8x32_ps(lut_hi, nibbles);
    let cmp = _mm256_cmpeq_epi32(_mm256_and_si256(nibbles, mask_bit3), mask_bit3);
    _mm256_blendv_ps(a, b, _mm256_castsi256_ps(cmp))
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2", enable = "fma")]
unsafe fn dot_q4_f32_row1_avx2(
    row_codes: &[u8],
    row_scales: &[f32],
    lut: &[f32; 16],
    gsz: usize,
    x: &[f32],
) -> f32 {
    use std::arch::x86_64::*;
    let lut_lo = _mm256_loadu_ps(lut.as_ptr());
    let lut_hi = _mm256_loadu_ps(lut.as_ptr().add(8));
    let low_mask = _mm256_set1_epi32(0x0F);
    let stride = gsz / 2;
    let mut total = _mm256_setzero_ps();

    for (g, &scale) in row_scales.iter().enumerate() {
        let cptr = row_codes.as_ptr().add(g * stride);
        let xptr = x.as_ptr().add(g * gsz);
        let mut gacc = _mm256_setzero_ps();
        // Process 16 weights = 8 packed bytes per iter (evens -> 8 f32, odds -> 8 f32).
        //Wait: byte j holds w[2j] in low nibble and w[2j+1] in high nibble.
        // We can unpack 4 bytes -> 4 even + 4 odd, OR 8 bytes:
        // Broadcast 8 bytes? Wait: `_mm256_cvtepu8_epi32` loads 8 bytes -> 8 ints!
        let mut k = 0usize;
        while k + 16 <= gsz {
            let raw8 = _mm_loadl_epi64(cptr.add(k / 2) as *const __m128i);
            let bytes32 = _mm256_cvtepu8_epi32(raw8); // bytes [b0, b1, ..., b7] in 8 lanes
            let idx_even = _mm256_and_si256(bytes32, low_mask);
            let idx_odd = _mm256_srli_epi32(bytes32, 4);
            let w_even = lookup16_f32_8lanes(lut_lo, lut_hi, idx_even);
            let w_odd = lookup16_f32_8lanes(lut_lo, lut_hi, idx_odd);
            // Unpack [e0,o0, e1,o1, e2,o2, e3,o3] and [e4,o4, ...]
            let lo_128 = _mm256_unpacklo_ps(w_even, w_odd); // [e0,o0,e1,o1 | e4,o4,e5,o5]
            let hi_128 = _mm256_unpackhi_ps(w_even, w_odd); // [e2,o2,e3,o3 | e6,o6,e7,o7]
            let w_0_7 = _mm256_permute2f128_ps(lo_128, hi_128, 0x20);
            let w_8_15 = _mm256_permute2f128_ps(lo_128, hi_128, 0x31);
            let xv0 = _mm256_loadu_ps(xptr.add(k));
            let xv1 = _mm256_loadu_ps(xptr.add(k + 8));
            gacc = _mm256_fmadd_ps(w_0_7, xv0, gacc);
            gacc = _mm256_fmadd_ps(w_8_15, xv1, gacc);
            k += 16;
        }
        total = _mm256_fmadd_ps(gacc, _mm256_set1_ps(scale), total);
    }
    hsum256_ps(total)
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2", enable = "fma")]
unsafe fn dot_q4_f32_row4_avx2(
    row_codes: &[u8],
    row_scales: &[f32],
    lut: &[f32; 16],
    gsz: usize,
    x0: &[f32],
    x1: &[f32],
    x2: &[f32],
    x3: &[f32],
) -> (f32, f32, f32, f32) {
    use std::arch::x86_64::*;
    let lut_lo = _mm256_loadu_ps(lut.as_ptr());
    let lut_hi = _mm256_loadu_ps(lut.as_ptr().add(8));
    let low_mask = _mm256_set1_epi32(0x0F);
    let stride = gsz / 2;

    let mut tot0 = _mm256_setzero_ps();
    let mut tot1 = _mm256_setzero_ps();
    let mut tot2 = _mm256_setzero_ps();
    let mut tot3 = _mm256_setzero_ps();

    for (g, &scale) in row_scales.iter().enumerate() {
        let cptr = row_codes.as_ptr().add(g * stride);
        let p0 = x0.as_ptr().add(g * gsz);
        let p1 = x1.as_ptr().add(g * gsz);
        let p2 = x2.as_ptr().add(g * gsz);
        let p3 = x3.as_ptr().add(g * gsz);
        let mut a0 = _mm256_setzero_ps();
        let mut a1 = _mm256_setzero_ps();
        let mut a2 = _mm256_setzero_ps();
        let mut a3 = _mm256_setzero_ps();
        let mut k = 0usize;
        while k + 16 <= gsz {
            let raw8 = _mm_loadl_epi64(cptr.add(k / 2) as *const __m128i);
            let bytes32 = _mm256_cvtepu8_epi32(raw8);
            let w_even = lookup16_f32_8lanes(lut_lo, lut_hi, _mm256_and_si256(bytes32, low_mask));
            let w_odd = lookup16_f32_8lanes(lut_lo, lut_hi, _mm256_srli_epi32(bytes32, 4));
            let lo_128 = _mm256_unpacklo_ps(w_even, w_odd);
            let hi_128 = _mm256_unpackhi_ps(w_even, w_odd);
            let w0 = _mm256_permute2f128_ps(lo_128, hi_128, 0x20);
            let w1 = _mm256_permute2f128_ps(lo_128, hi_128, 0x31);

            a0 = _mm256_fmadd_ps(w0, _mm256_loadu_ps(p0.add(k)), a0);
            a0 = _mm256_fmadd_ps(w1, _mm256_loadu_ps(p0.add(k + 8)), a0);
            a1 = _mm256_fmadd_ps(w0, _mm256_loadu_ps(p1.add(k)), a1);
            a1 = _mm256_fmadd_ps(w1, _mm256_loadu_ps(p1.add(k + 8)), a1);
            a2 = _mm256_fmadd_ps(w0, _mm256_loadu_ps(p2.add(k)), a2);
            a2 = _mm256_fmadd_ps(w1, _mm256_loadu_ps(p2.add(k + 8)), a2);
            a3 = _mm256_fmadd_ps(w0, _mm256_loadu_ps(p3.add(k)), a3);
            a3 = _mm256_fmadd_ps(w1, _mm256_loadu_ps(p3.add(k + 8)), a3);
            k += 16;
        }
        let sc = _mm256_set1_ps(scale);
        tot0 = _mm256_fmadd_ps(a0, sc, tot0);
        tot1 = _mm256_fmadd_ps(a1, sc, tot1);
        tot2 = _mm256_fmadd_ps(a2, sc, tot2);
        tot3 = _mm256_fmadd_ps(a3, sc, tot3);
    }
    (
        hsum256_ps(tot0),
        hsum256_ps(tot1),
        hsum256_ps(tot2),
        hsum256_ps(tot3),
    )
}

#[inline]
#[allow(clippy::too_many_arguments)]
fn dot_q4_i8_row4(
    row_codes: &[u8],
    row_scales: &[f32],
    cents_i8: &[i8; 16],
    gsz: usize,
    x0: &[i8],
    x1: &[i8],
    x2: &[i8],
    x3: &[i8],
    xs0: &[f32],
    xs1: &[f32],
    xs2: &[f32],
    xs3: &[f32],
) -> (f32, f32, f32, f32) {
    #[cfg(target_arch = "x86_64")]
    if is_x86_feature_detected!("avx2") {
        return unsafe { dot_q4_i8_row4_avx2(row_codes, row_scales, cents_i8, gsz, x0, x1, x2, x3, xs0, xs1, xs2, xs3) };
    }
    (
        dot_q4_i8_row1(row_codes, row_scales, cents_i8, gsz, x0, xs0),
        dot_q4_i8_row1(row_codes, row_scales, cents_i8, gsz, x1, xs1),
        dot_q4_i8_row1(row_codes, row_scales, cents_i8, gsz, x2, xs2),
        dot_q4_i8_row1(row_codes, row_scales, cents_i8, gsz, x3, xs3),
    )
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2")]
#[allow(clippy::too_many_arguments)]
unsafe fn dot_q4_i8_row4_avx2(
    row_codes: &[u8],
    row_scales: &[f32],
    cents_i8: &[i8; 16],
    gsz: usize,
    x0: &[i8],
    x1: &[i8],
    x2: &[i8],
    x3: &[i8],
    xs0: &[f32],
    xs1: &[f32],
    xs2: &[f32],
    xs3: &[f32],
) -> (f32, f32, f32, f32) {
    use std::arch::x86_64::*;
    let lut_128 = _mm_loadu_si128(cents_i8.as_ptr() as *const __m128i);
    let lut_256 = _mm256_broadcastsi128_si256(lut_128);
    let low_nib = _mm256_set1_epi8(0x0F);
    let ones_16 = _mm256_set1_epi16(1);
    let stride = gsz / 2;
    let mut s0 = 0.0f32;
    let mut s1 = 0.0f32;
    let mut s2 = 0.0f32;
    let mut s3 = 0.0f32;

    let hsum32 = |v: __m256i| -> i32 {
        let lo = _mm256_castsi256_si128(v);
        let hi = _mm256_extracti128_si256(v, 1);
        let t1 = _mm_add_epi32(lo, hi);
        let t2 = _mm_hadd_epi32(t1, t1);
        let t3 = _mm_hadd_epi32(t2, t2);
        _mm_cvtsi128_si32(t3)
    };

    for (g, &ws) in row_scales.iter().enumerate() {
        let cptr = row_codes.as_ptr().add(g * stride);
        let p0 = x0.as_ptr().add(g * gsz);
        let p1 = x1.as_ptr().add(g * gsz);
        let p2 = x2.as_ptr().add(g * gsz);
        let p3 = x3.as_ptr().add(g * gsz);
        let mut a0 = _mm256_setzero_si256();
        let mut a1 = _mm256_setzero_si256();
        let mut a2 = _mm256_setzero_si256();
        let mut a3 = _mm256_setzero_si256();
        let mut k = 0usize;
        while k + 64 <= gsz {
            let p32 = _mm256_loadu_si256(cptr.add(k / 2) as *const __m256i);
            let idx_even = _mm256_and_si256(p32, low_nib);
            let idx_odd = _mm256_and_si256(_mm256_srli_epi16(p32, 4), low_nib);
            let w_even = _mm256_shuffle_epi8(lut_256, idx_even);
            let w_odd = _mm256_shuffle_epi8(lut_256, idx_odd);
            let w_lo = _mm256_unpacklo_epi8(w_even, w_odd);
            let w_hi = _mm256_unpackhi_epi8(w_even, w_odd);
            let w_a = _mm256_permute2x128_si256(w_lo, w_hi, 0x20);
            let w_b = _mm256_permute2x128_si256(w_lo, w_hi, 0x31);
            let w_a_abs = _mm256_abs_epi8(w_a);
            let w_b_abs = _mm256_abs_epi8(w_b);

            macro_rules! acc_row {
                ($ptr:expr, $acc:expr) => {{
                    let xa = _mm256_loadu_si256($ptr.add(k) as *const __m256i);
                    let xb = _mm256_loadu_si256($ptr.add(k + 32) as *const __m256i);
                    let pa = _mm256_maddubs_epi16(w_a_abs, _mm256_sign_epi8(xa, w_a));
                    let pb = _mm256_maddubs_epi16(w_b_abs, _mm256_sign_epi8(xb, w_b));
                    $acc = _mm256_add_epi32($acc, _mm256_add_epi32(_mm256_madd_epi16(pa, ones_16), _mm256_madd_epi16(pb, ones_16)));
                }};
            }
            acc_row!(p0, a0);
            acc_row!(p1, a1);
            acc_row!(p2, a2);
            acc_row!(p3, a3);
            k += 64;
        }
        s0 += (hsum32(a0) as f32) * ws * xs0[g];
        s1 += (hsum32(a1) as f32) * ws * xs1[g];
        s2 += (hsum32(a2) as f32) * ws * xs2[g];
        s3 += (hsum32(a3) as f32) * ws * xs3[g];
    }
    (s0, s1, s2, s3)
}

#[inline]
fn dot_q4_i8_row1(
    row_codes: &[u8],
    row_scales: &[f32],
    cents_i8: &[i8; 16],
    gsz: usize,
    x_i8: &[i8],
    x_scales: &[f32],
) -> f32 {
    #[cfg(target_arch = "x86_64")]
    if is_x86_feature_detected!("avx2") {
        return unsafe { dot_q4_i8_row1_avx2(row_codes, row_scales, cents_i8, gsz, x_i8, x_scales) };
    }
    let stride = gsz / 2;
    let mut sum = 0.0f32;
    for (g, (&ws, &xs)) in row_scales.iter().zip(x_scales).enumerate() {
        let codes = &row_codes[g * stride..(g + 1) * stride];
        let xg = &x_i8[g * gsz..(g + 1) * gsz];
        let mut gacc = 0i32;
        for (pair, &b) in xg.chunks_exact(2).zip(codes) {
            gacc += i32::from(cents_i8[(b & 0x0F) as usize]) * i32::from(pair[0])
                + i32::from(cents_i8[(b >> 4) as usize]) * i32::from(pair[1]);
        }
        sum += (gacc as f32) * ws * xs;
    }
    sum
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2")]
unsafe fn dot_q4_i8_row1_avx2(
    row_codes: &[u8],
    row_scales: &[f32],
    cents_i8: &[i8; 16],
    gsz: usize,
    x_i8: &[i8],
    x_scales: &[f32],
) -> f32 {
    use std::arch::x86_64::*;
    let lut_128 = _mm_loadu_si128(cents_i8.as_ptr() as *const __m128i);
    let lut_256 = _mm256_broadcastsi128_si256(lut_128);
    let low_nib = _mm256_set1_epi8(0x0F);
    let ones_16 = _mm256_set1_epi16(1);
    let stride = gsz / 2;
    let mut sum = 0.0f32;

    for (g, (&ws, &xs)) in row_scales.iter().zip(x_scales).enumerate() {
        let cptr = row_codes.as_ptr().add(g * stride);
        let xptr = x_i8.as_ptr().add(g * gsz);
        let mut acc32 = _mm256_setzero_si256();
        let mut k = 0usize;
        while k + 64 <= gsz {
            // Load 32 packed bytes = 64 4-bit weights
            let p32 = _mm256_loadu_si256(cptr.add(k / 2) as *const __m256i);
            let idx_even = _mm256_and_si256(p32, low_nib);
            let idx_odd = _mm256_and_si256(_mm256_srli_epi16(p32, 4), low_nib);
            let w_even = _mm256_shuffle_epi8(lut_256, idx_even);
            let w_odd = _mm256_shuffle_epi8(lut_256, idx_odd);
            // Interleave bytes cleanly per 128-bit lane
            let w_lo = _mm256_unpacklo_epi8(w_even, w_odd); // [w0..w15 | w32..w47]
            let w_hi = _mm256_unpackhi_epi8(w_even, w_odd); // [w16..w31 | w48..w63]
            let w_a = _mm256_permute2x128_si256(w_lo, w_hi, 0x20); // w0..w31
            let w_b = _mm256_permute2x128_si256(w_lo, w_hi, 0x31); // w32..w63

            let x_a = _mm256_loadu_si256(xptr.add(k) as *const __m256i);
            let x_b = _mm256_loadu_si256(xptr.add(k + 32) as *const __m256i);

            // Signed * Signed via _mm256_sign_epi8: |w_a| as unsigned * sign(x_a, w_a)
            let w_a_abs = _mm256_abs_epi8(w_a);
            let x_a_sgd = _mm256_sign_epi8(x_a, w_a);
            let p16_a = _mm256_maddubs_epi16(w_a_abs, x_a_sgd);

            let w_b_abs = _mm256_abs_epi8(w_b);
            let x_b_sgd = _mm256_sign_epi8(x_b, w_b);
            let p16_b = _mm256_maddubs_epi16(w_b_abs, x_b_sgd);

            // Sum pairs into int32 (Note: max 2*|127*127| = 32258 fits in i16! Add after madd!)
            let p32_a = _mm256_madd_epi16(p16_a, ones_16);
            let p32_b = _mm256_madd_epi16(p16_b, ones_16);
            acc32 = _mm256_add_epi32(acc32, _mm256_add_epi32(p32_a, p32_b));
            k += 64;
        }
        let lo = _mm256_castsi256_si128(acc32);
        let hi = _mm256_extracti128_si256(acc32, 1);
        let s1 = _mm_add_epi32(lo, hi);
        let s2 = _mm_hadd_epi32(s1, s1);
        let s3 = _mm_hadd_epi32(s2, s2);
        let iacc = _mm_cvtsi128_si32(s3);
        sum += (iacc as f32) * ws * xs;
    }
    sum
}

#[inline]
fn dot_q2_bitplane_group(sign_neg: &[u64], mag: &[u64], x: &[f32]) -> (f32, f32) {
    #[cfg(target_arch = "x86_64")]
    if is_x86_feature_detected!("avx2") {
        return unsafe { dot_q2_bitplane_group_avx2(sign_neg, mag, x) };
    }
    let mut s0 = 0.0f32;
    let mut s1 = 0.0f32;
    for (wi, (&sw, &mw)) in sign_neg.iter().zip(mag).enumerate() {
        let xg = &x[wi * 64..(wi + 1) * 64];
        for bit in 0..64 {
            let v = xg[bit];
            let sv = if ((sw >> bit) & 1) == 1 { -v } else { v };
            s0 += sv;
            if ((mw >> bit) & 1) == 1 {
                s1 += sv;
            }
        }
    }
    (s0, s1)
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2")]
unsafe fn dot_q2_bitplane_group_avx2(sign_neg: &[u64], mag: &[u64], x: &[f32]) -> (f32, f32) {
    use std::arch::x86_64::*;
    let sign_mask = _mm256_set1_epi32(0x8000_0000u32 as i32);
    let bit_sel = _mm256_setr_epi32(1, 2, 4, 8, 16, 32, 64, 128);
    let mut a0 = _mm256_setzero_ps();
    let mut a1 = _mm256_setzero_ps();

    for (wi, (&sw, &mw)) in sign_neg.iter().zip(mag).enumerate() {
        let xp = x.as_ptr().add(wi * 64);
        for b in 0..8 {
            let s_byte = ((sw >> (b * 8)) & 0xFF) as i32;
            let m_byte = ((mw >> (b * 8)) & 0xFF) as i32;
            let sv = _mm256_cmpeq_epi32(_mm256_and_si256(_mm256_set1_epi32(s_byte), bit_sel), bit_sel);
            let mv = _mm256_cmpeq_epi32(_mm256_and_si256(_mm256_set1_epi32(m_byte), bit_sel), bit_sel);
            let xv = _mm256_loadu_ps(xp.add(b * 8));
            let signed_x = _mm256_xor_ps(xv, _mm256_castsi256_ps(_mm256_and_si256(sv, sign_mask)));
            a0 = _mm256_add_ps(a0, signed_x);
            a1 = _mm256_add_ps(a1, _mm256_and_ps(signed_x, _mm256_castsi256_ps(mv)));
        }
    }
    (hsum256_ps(a0), hsum256_ps(a1))
}

#[allow(dead_code)]
fn _check_used(_: &F32LinearWeight, _: &SignedBlockHadamard) {}

use serde::{Deserialize, Serialize};

pub const DEFAULT_ROTATION_SEED: u64 = 0x4352_5953_5441_4C4C; // "CRYSTALL"
pub const ALT_ROTATION_SEED_1: u64 = 0x7A11_5EED_D15C_A11E;
pub const ALT_ROTATION_SEED_2: u64 = 0x517C_C1B7_2722_0A95;

#[derive(Clone, Copy, Debug)]
pub struct SplitMix64 {
    state: u64,
}

impl SplitMix64 {
    pub const fn new(seed: u64) -> Self {
        Self { state: seed }
    }

    pub fn next_u64(&mut self) -> u64 {
        self.state = self.state.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.state;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }
}

/// Block-diagonal randomized Hadamard orthogonal matrix:
/// `R = diag(R_0, R_1, ..., R_{k-1})` where `R_j = (1 / sqrt(B)) * H_B * D_j`.
///
/// Notice `(H_B D_j)^T = D_j H_B` and `R^T R = I`.
/// Applying `apply_forward` to BOTH weights `W_nk` (rows along `K`) and activations `x`
/// yields exact inner products `(R w) . (R x) = w^T R^T R x = w . x`.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SignedBlockHadamard {
    pub dim: usize,
    pub block_size: usize,
    pub seed: u64,
    /// +1.0 or -1.0 signs for each coordinate [0..dim].
    pub signs_f32: Vec<f32>,
    /// FP64 signs for mathematically exact reference control.
    pub signs_f64: Vec<f64>,
    /// Bit-packed sign mask (`1` -> negative `-1.0`, `0` -> positive `+1.0`) for fast XOR flip.
    pub sign_flip_u32: Vec<u32>,
    pub inv_sqrt_block_f32: f32,
    pub inv_sqrt_block_f64: f64,
}

impl SignedBlockHadamard {
    pub fn new(dim: usize, block_size: usize, seed: u64) -> Self {
        assert!(block_size.is_power_of_two() && block_size >= 8);
        assert_eq!(dim % block_size, 0, "dim {dim} must be divisible by block_size {block_size}");
        let mut rng = SplitMix64::new(seed ^ ((dim as u64) << 16) ^ (block_size as u64));
        let mut signs_f32 = Vec::with_capacity(dim);
        let mut signs_f64 = Vec::with_capacity(dim);
        let mut sign_flip_u32 = Vec::with_capacity(dim);
        for _ in 0..dim {
            if rng.next_u64() & 1 == 0 {
                signs_f32.push(1.0);
                signs_f64.push(1.0);
                sign_flip_u32.push(0);
            } else {
                signs_f32.push(-1.0);
                signs_f64.push(-1.0);
                sign_flip_u32.push(0x8000_0000);
            }
        }
        Self {
            dim,
            block_size,
            seed,
            signs_f32,
            signs_f64,
            sign_flip_u32,
            inv_sqrt_block_f32: 1.0f32 / (block_size as f32).sqrt(),
            inv_sqrt_block_f64: 1.0f64 / (block_size as f64).sqrt(),
        }
    }

    /// Exact FP64 forward transform: `y = R x = (1/sqrt(B)) H_B (D x)`.
    pub fn forward_f64(&self, buf: &mut [f64]) {
        assert_eq!(buf.len(), self.dim);
        for (v, &s) in buf.iter_mut().zip(&self.signs_f64) {
            *v *= s;
        }
        for blk in buf.chunks_exact_mut(self.block_size) {
            fwht_inplace_f64(blk);
            for v in blk.iter_mut() {
                *v *= self.inv_sqrt_block_f64;
            }
        }
    }

    /// Exact FP64 inverse/transpose transform: `x = R^T y = (1/sqrt(B)) D (H_B y)`.
    pub fn inverse_f64(&self, buf: &mut [f64]) {
        assert_eq!(buf.len(), self.dim);
        for blk in buf.chunks_exact_mut(self.block_size) {
            fwht_inplace_f64(blk);
            for v in blk.iter_mut() {
                *v *= self.inv_sqrt_block_f64;
            }
        }
        for (v, &s) in buf.iter_mut().zip(&self.signs_f64) {
            *v *= s;
        }
    }

    /// Transforms an entire FP32 matrix `[rows, dim]` into rotated coordinates (or inverse if transpose=false/true).
    pub fn forward_f32(&self, buf: &mut [f32]) {
        assert_eq!(buf.len(), self.dim);
        #[cfg(target_arch = "x86_64")]
        if self.block_size == 256 && is_x86_feature_detected!("avx2") {
            unsafe {
                self.forward_256_avx2(buf);
            }
            return;
        }
        for (v, &s) in buf.iter_mut().zip(&self.signs_f32) {
            *v *= s;
        }
        for blk in buf.chunks_exact_mut(self.block_size) {
            fwht_inplace_f32(blk);
            for v in blk.iter_mut() {
                *v *= self.inv_sqrt_block_f32;
            }
        }
    }

    /// Inverse/transpose FP32 transform `R^T`: applies `H_B` then `D_j`.
    pub fn inverse_f32(&self, buf: &mut [f32]) {
        assert_eq!(buf.len(), self.dim);
        for blk in buf.chunks_exact_mut(self.block_size) {
            fwht_inplace_f32(blk);
            for v in blk.iter_mut() {
                *v *= self.inv_sqrt_block_f32;
            }
        }
        for (v, &s) in buf.iter_mut().zip(&self.signs_f32) {
            *v *= s;
        }
    }

    #[cfg(target_arch = "x86_64")]
    #[target_feature(enable = "avx2")]
    pub unsafe fn forward_256_avx2(&self, buf: &mut [f32]) {
        use std::arch::x86_64::*;
        let inv_scale = _mm256_set1_ps(self.inv_sqrt_block_f32);
        let n_blocks = self.dim / 256;
        for blk_idx in 0..n_blocks {
            let base = blk_idx * 256;
            let ptr = buf.as_mut_ptr().add(base);
            let sptr = self.sign_flip_u32.as_ptr().add(base) as *const __m256i;

            // Step 1: XOR sign bits & run intra-vector stages (stride 1, 2, 4) across 32 ymm regs
            for r in 0..32 {
                let p = ptr.add(r * 8);
                let flip = _mm256_loadu_si256(sptr.add(r));
                let v = _mm256_xor_ps(_mm256_loadu_ps(p), _mm256_castsi256_ps(flip));

                // Stage h = 1 (pair adjacent lanes 0<->1, 2<->3, 4<->5, 6<->7)
                // Permute pairs with shuffle [0xB1 = 10_11_00_01 -> swaps even/odd inside 128-bit lanes]
                let v_swp1 = _mm256_permute_ps(v, 0xB1);
                let diff1 = _mm256_sub_ps(v_swp1, v); // odd gets v[even]-v[odd], even gets v[odd]-v[even]
                let sum1 = _mm256_add_ps(v, v_swp1);  // both get v[even]+v[odd]
                // blend: even bits (0b01010101 = 0x55) take sum1, odd bits take diff1
                let v1 = _mm256_blend_ps(sum1, diff1, 0xAA);

                // Stage h = 2 (swap pairs [0,1]<->[2,3] via 0x4E = 01_00_11_10)
                let v_swp2 = _mm256_permute_ps(v1, 0x4E);
                let sum2 = _mm256_add_ps(v1, v_swp2);
                let diff2 = _mm256_sub_ps(v_swp2, v1);
                let v2 = _mm256_blend_ps(sum2, diff2, 0xCC);

                // Stage h = 4 (swap low/high 128-bit lanes)
                let v_swp4 = _mm256_permute2f128_ps(v2, v2, 0x01);
                let sum4 = _mm256_add_ps(v2, v_swp4);
                let diff4 = _mm256_sub_ps(v_swp4, v2);
                let v4 = _mm256_blend_ps(sum4, diff4, 0xF0);

                _mm256_storeu_ps(p, v4);
            }

            // Stages h = 8, 16, 32, 64, 128 operate purely on full 8-float ymm vectors!
            for r_step in [1usize, 2, 4, 8] {
                let mut i = 0;
                while i < 32 {
                    for off in 0..r_step {
                        let p0 = ptr.add((i + off) * 8);
                        let p1 = ptr.add((i + off + r_step) * 8);
                        let a = _mm256_loadu_ps(p0);
                        let b = _mm256_loadu_ps(p1);
                        _mm256_storeu_ps(p0, _mm256_add_ps(a, b));
                        _mm256_storeu_ps(p1, _mm256_sub_ps(a, b));
                    }
                    i += r_step * 2;
                }
            }
            // Final stage r_step = 16: fuse 1/sqrt(256) scaling!
            for off in 0..16 {
                let p0 = ptr.add(off * 8);
                let p1 = ptr.add((off + 16) * 8);
                let a = _mm256_loadu_ps(p0);
                let b = _mm256_loadu_ps(p1);
                _mm256_storeu_ps(p0, _mm256_mul_ps(_mm256_add_ps(a, b), inv_scale));
                _mm256_storeu_ps(p1, _mm256_mul_ps(_mm256_sub_ps(a, b), inv_scale));
            }
        }
    }

    /// Computes exact block-rotated covariance `Sigma_rot_block = R_blk Sigma_blk R_blk^T`
    /// for one `block_size x block_size` diagonal block.
    pub fn rotate_covariance_block_f64(&self, blk_idx: usize, cov_blk: &[f64]) -> Vec<f64> {
        let b = self.block_size;
        assert_eq!(cov_blk.len(), b * b);
        let sign_off = blk_idx * b;
        let signs = &self.signs_f64[sign_off..sign_off + b];
        let mut mid = cov_blk.to_vec();
        // Right-multiply by R^T = (D H_b / sqrt(b)) -> transform each row via forward (D then H)
        for row in mid.chunks_exact_mut(b) {
            for (v, &s) in row.iter_mut().zip(signs) {
                *v *= s;
            }
            fwht_inplace_f64(row);
            for v in row.iter_mut() {
                *v *= self.inv_sqrt_block_f64;
            }
        }
        // Left-multiply by R -> transpose to transform columns
        let mut out = vec![0.0f64; b * b];
        let mut col = vec![0.0f64; b];
        for c in 0..b {
            for r in 0..b {
                col[r] = mid[r * b + c] * signs[r];
            }
            fwht_inplace_f64(&mut col);
            for r in 0..b {
                out[r * b + c] = col[r] * self.inv_sqrt_block_f64;
            }
        }
        out
    }
}

pub fn fwht_inplace_f64(blk: &mut [f64]) {
    let n = blk.len();
    let mut h = 1;
    while h < n {
        let mut base = 0;
        while base < n {
            for lane in 0..h {
                let a = blk[base + lane];
                let b = blk[base + lane + h];
                blk[base + lane] = a + b;
                blk[base + lane + h] = a - b;
            }
            base += h * 2;
        }
        h *= 2;
    }
}

pub fn fwht_inplace_f32(blk: &mut [f32]) {
    let n = blk.len();
    let mut h = 1;
    while h < n {
        let mut base = 0;
        while base < n {
            for lane in 0..h {
                let a = blk[base + lane];
                let b = blk[base + lane + h];
                blk[base + lane] = a + b;
                blk[base + lane + h] = a - b;
            }
            base += h * 2;
        }
        h *= 2;
    }
}

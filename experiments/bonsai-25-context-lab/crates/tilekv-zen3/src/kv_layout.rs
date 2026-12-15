use serde::{Deserialize, Serialize};
use thiserror::Error;

pub const N_FULL_ATTN_LAYERS: usize = 16;
pub const N_Q_HEADS: usize = 24;
pub const N_KV_HEADS: usize = 4;
pub const HEAD_DIM: usize = 256;
pub const GQA_RATIO: usize = N_Q_HEADS / N_KV_HEADS; // 6:1
pub const MAX_CONTEXT: usize = 262_144;
pub const Q_BLOCK_SIZE: usize = 32;

#[derive(Debug, Error)]
pub enum KvLayoutError {
    #[error("invalid KV shape: expected {expected}, got {got}")]
    ShapeMismatch { expected: usize, got: usize },
    #[error("token index {token} exceeds allocated capacity {cap}")]
    CapacityExceeded { token: usize, cap: usize },
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub enum KvFormat {
    /// IEEE-754 half precision: 512 bytes / kv_head / token (65,536 B/tok across 16L x 4H)
    Fp16,
    /// GGML-compatible Q8_0 (block-32 i8 + fp16 scale): 272 B / kv_head / token
    Q8_0,
    /// GGML-compatible Q4_0 (block-32 nibbles + fp16 scale): 144 B / kv_head / token (18 KiB/tok across 16L x 4H)
    Q4_0,
}

impl KvFormat {
    /// Bytes stored per single vector of dimension `HEAD_DIM = 256` (either K or V).
    pub const fn bytes_per_head_vec(self) -> usize {
        match self {
            Self::Fp16 => HEAD_DIM * 2,                  // 512 B
            Self::Q8_0 => (HEAD_DIM / 32) * (2 + 32),   // 8 * 34 = 272 B
            Self::Q4_0 => (HEAD_DIM / 32) * (2 + 16),   // 8 * 18 = 144 B
        }
    }

    /// Total bytes per token across all 16 full-attention layers, 4 KV heads, K + V.
    pub const fn bytes_per_token_model(self) -> usize {
        N_FULL_ATTN_LAYERS * N_KV_HEADS * 2 * self.bytes_per_head_vec()
    }
}

#[inline]
pub fn f32_to_f16(val: f32) -> u16 {
    let bits = val.to_bits();
    let sign = ((bits >> 16) & 0x8000) as u16;
    let exp = ((bits >> 23) & 0xff) as i32;
    let mant = bits & 0x007f_ffff;
    if exp == 0xff {
        return if mant == 0 { sign | 0x7c00 } else { sign | 0x7e00 };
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
pub fn f16_to_f32(bits: u16) -> f32 {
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

/// Optional PrismML key-cache mean-centering calibration (`B25-B1` / `kv-bias.gguf`).
/// Subtracting `k_mean[h_kv]` prior to low-bit quantization removes asymmetric offset bias,
/// while exact query correction `q . k_mean[h_kv]` is added once per query head outside the token loop.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct KeyMeanBias {
    /// `[N_KV_HEADS][HEAD_DIM]`
    pub k_mean_per_kv_head: Vec<Vec<f32>>,
}

impl KeyMeanBias {
    pub fn zero() -> Self {
        Self {
            k_mean_per_kv_head: vec![vec![0.0_f32; HEAD_DIM]; N_KV_HEADS],
        }
    }
}

/// Single-layer head-major TileKV CPU store for Bonsai 2.5's 4 KV heads (`HEAD_DIM = 256`).
/// Layout: separate contiguous buffers per `(k_or_v, kv_head)` so each thread scanning a KV
/// head streams sequential cache lines (no cross-head stride waste).
#[derive(Clone, Debug)]
pub struct TileKvLayerStore {
    pub format: KvFormat,
    pub len_tokens: usize,
    pub capacity_tokens: usize,
    /// `[N_KV_HEADS][capacity * bytes_per_head_vec]`
    pub k_heads: Vec<Vec<u8>>,
    pub v_heads: Vec<Vec<u8>>,
    pub k_bias: KeyMeanBias,
}

impl TileKvLayerStore {
    pub fn new(format: KvFormat, capacity_tokens: usize, k_bias: KeyMeanBias) -> Self {
        let stride = format.bytes_per_head_vec();
        // Pad by 64 bytes for clean cache alignment
        let head_bytes = capacity_tokens * stride + 64;
        Self {
            format,
            len_tokens: 0,
            capacity_tokens,
            k_heads: vec![vec![0u8; head_bytes]; N_KV_HEADS],
            v_heads: vec![vec![0u8; head_bytes]; N_KV_HEADS],
            k_bias,
        }
    }

    pub fn used_bytes(&self) -> usize {
        self.len_tokens * N_KV_HEADS * 2 * self.format.bytes_per_head_vec()
    }

    /// Quantize & append one token across all `N_KV_HEADS = 4` KV heads (`[4][256]`).
    pub fn push_token(&mut self, k_f32: &[f32], v_f32: &[f32]) -> Result<(), KvLayoutError> {
        let expected = N_KV_HEADS * HEAD_DIM;
        if k_f32.len() != expected || v_f32.len() != expected {
            return Err(KvLayoutError::ShapeMismatch {
                expected,
                got: k_f32.len(),
            });
        }
        if self.len_tokens >= self.capacity_tokens {
            return Err(KvLayoutError::CapacityExceeded {
                token: self.len_tokens,
                cap: self.capacity_tokens,
            });
        }
        let t = self.len_tokens;
        let stride = self.format.bytes_per_head_vec();
        let mut centered = [0.0_f32; HEAD_DIM];
        for h in 0..N_KV_HEADS {
            let ks = &k_f32[h * HEAD_DIM..(h + 1) * HEAD_DIM];
            let vs = &v_f32[h * HEAD_DIM..(h + 1) * HEAD_DIM];
            let bias = &self.k_bias.k_mean_per_kv_head[h];
            for d in 0..HEAD_DIM {
                centered[d] = ks[d] - bias[d];
            }
            let off = t * stride;
            encode_vec_into(self.format, &centered, &mut self.k_heads[h][off..off + stride]);
            encode_vec_into(self.format, vs, &mut self.v_heads[h][off..off + stride]);
        }
        self.len_tokens += 1;
        Ok(())
    }

    /// Pack an entire `[len_tokens * N_KV_HEADS * HEAD_DIM]` tensor cleanly.
    pub fn push_batch(&mut self, k_flat: &[f32], v_flat: &[f32], n_tokens: usize) -> Result<(), KvLayoutError> {
        let tok_stride = N_KV_HEADS * HEAD_DIM;
        if k_flat.len() != n_tokens * tok_stride || v_flat.len() != n_tokens * tok_stride {
            return Err(KvLayoutError::ShapeMismatch {
                expected: n_tokens * tok_stride,
                got: k_flat.len(),
            });
        }
        for t in 0..n_tokens {
            self.push_token(
                &k_flat[t * tok_stride..(t + 1) * tok_stride],
                &v_flat[t * tok_stride..(t + 1) * tok_stride],
            )?;
        }
        Ok(())
    }
}

fn encode_vec_into(fmt: KvFormat, src: &[f32], dst: &mut [u8]) {
    match fmt {
        KvFormat::Fp16 => {
            for (i, &v) in src.iter().enumerate() {
                let bits = f32_to_f16(v).to_le_bytes();
                dst[i * 2] = bits[0];
                dst[i * 2 + 1] = bits[1];
            }
        }
        KvFormat::Q8_0 => {
            // 8 blocks x (2-byte f16 scale + 32 i8 values) = 272 bytes
            for b in 0..(HEAD_DIM / Q_BLOCK_SIZE) {
                let blk = &src[b * Q_BLOCK_SIZE..(b + 1) * Q_BLOCK_SIZE];
                let max_abs = blk.iter().fold(0.0_f32, |m, &x| m.max(x.abs()));
                let d = max_abs / 127.0;
                let id = if d > 0.0 { 1.0 / d } else { 0.0 };
                let out = &mut dst[b * 34..(b + 1) * 34];
                let db = f32_to_f16(d).to_le_bytes();
                out[0] = db[0];
                out[1] = db[1];
                for (i, &v) in blk.iter().enumerate() {
                    let q = (v * id).round().clamp(-127.0, 127.0) as i8;
                    out[2 + i] = q as u8;
                }
            }
        }
        KvFormat::Q4_0 => {
            // 8 blocks x (2-byte f16 scale + 16 packed bytes = 32 nibbles in [-8, +7])
            // Packing follows GGML convention: low nibbles = indices 0..15, high nibbles = indices 16..31
            for b in 0..(HEAD_DIM / Q_BLOCK_SIZE) {
                let blk = &src[b * Q_BLOCK_SIZE..(b + 1) * Q_BLOCK_SIZE];
                let mut amax = 0.0_f32;
                let mut signed_max = 0.0_f32;
                for &v in blk {
                    if v.abs() > amax {
                        amax = v.abs();
                        signed_max = v;
                    }
                }
                let d = signed_max / -8.0;
                let id = if d != 0.0 { 1.0 / d } else { 0.0 };
                let out = &mut dst[b * 18..(b + 1) * 18];
                let db = f32_to_f16(d).to_le_bytes();
                out[0] = db[0];
                out[1] = db[1];
                for j in 0..16 {
                    let q0 = ((blk[j] * id + 8.5) as i32).clamp(0, 15) as u8;
                    let q1 = ((blk[j + 16] * id + 8.5) as i32).clamp(0, 15) as u8;
                    out[2 + j] = (q0 & 0x0f) | ((q1 & 0x0f) << 4);
                }
            }
        }
    }
}

/// Host RAM KV Parking container (`B25-C0`) storing inactive multi-layer session caches cleanly in host memory.
#[derive(Clone, Debug)]
pub struct ParkedSessionKv {
    pub session_id: String,
    pub layers: Vec<TileKvLayerStore>,
}

impl ParkedSessionKv {
    pub fn allocate(session_id: impl Into<String>, fmt: KvFormat, cap_tokens: usize, bias: &KeyMeanBias) -> Self {
        let layers = (0..N_FULL_ATTN_LAYERS)
            .map(|_| TileKvLayerStore::new(fmt, cap_tokens, bias.clone()))
            .collect();
        Self {
            session_id: session_id.into(),
            layers,
        }
    }

    pub fn total_used_bytes(&self) -> usize {
        self.layers.iter().map(TileKvLayerStore::used_bytes).sum()
    }
}

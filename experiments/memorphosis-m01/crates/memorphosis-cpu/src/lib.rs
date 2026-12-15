use std::fs::{File, OpenOptions};
use std::io::{Read, Write};
use std::path::PathBuf;
use std::time::Instant;

use anyhow::{Result, bail};
use half::f16;
use memorphosis_core::{
    GgufFile, PTQ1_0_BLOCK_BYTES, PTQ1_0_BLOCK_ELEMS, Q8_1_BLOCK_BYTES, RawMeasurement,
    dequantize_ptq1_0_row, quantize_q8_1_row,
};
use rayon::prelude::*;
use serde::{Deserialize, Serialize};

pub const HEAD_DIM: usize = 256;
pub const N_KV_HEADS: usize = 4;
pub const N_Q_HEADS: usize = 24;
pub const GQA_GROUP: usize = N_Q_HEADS / N_KV_HEADS; // 6
pub const N_FULL_LAYERS: usize = 16;
pub const TILE_TOKENS: usize = 32;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub enum CpuKvFormat {
    Fp16,
    Q8,
}

#[derive(Clone)]
pub struct Fp16Tile {
    pub len: usize, // <= TILE_TOKENS
    // Contiguous per-token: [TILE_TOKENS * HEAD_DIM] f16 bits
    pub k_bits: Vec<u16>,
    pub v_bits: Vec<u16>,
}

#[derive(Clone)]
pub struct Q8Tile {
    pub len: usize,
    // Per token: 256 / 32 = 8 blocks of 34 bytes? Wait: Q8 symmetric i8 + f32 scale:
    // HEAD_DIM = 256 -> 8 blocks x (32 i8 + 1 f16/f32 scale). Here we use Q8_1-like symmetric 256-dim scale (1 f32 + 256 i8 = 260 B/vec -> compact!)
    pub k_i8: Vec<i8>,
    pub k_scale: Vec<f32>,
    pub v_i8: Vec<i8>,
    pub v_scale: Vec<f32>,
}

pub enum LayerHeadTiles {
    Fp16(Vec<Fp16Tile>),
    Q8(Vec<Q8Tile>),
}

/// Cache-tiled prefix KV store on CPU designed to test L3 survival on Ryzen 7 5800X3D (96 MiB 3D V-Cache).
pub struct CpuPrefixKvCache {
    pub format: CpuKvFormat,
    pub n_layers: usize,
    pub n_kv_heads: usize,
    pub head_dim: usize,
    pub n_tokens: usize,
    // [layer * n_kv_heads + kv_head]
    pub heads: Vec<LayerHeadTiles>,
}

impl CpuPrefixKvCache {
    pub fn new(format: CpuKvFormat, n_layers: usize, n_kv_heads: usize, head_dim: usize) -> Self {
        let total = n_layers * n_kv_heads;
        let heads = (0..total)
            .map(|_| match format {
                CpuKvFormat::Fp16 => LayerHeadTiles::Fp16(Vec::new()),
                CpuKvFormat::Q8 => LayerHeadTiles::Q8(Vec::new()),
            })
            .collect();
        Self {
            format,
            n_layers,
            n_kv_heads,
            head_dim,
            n_tokens: 0,
            heads,
        }
    }

    pub fn memory_bytes(&self) -> usize {
        self.heads
            .iter()
            .map(|h| match h {
                LayerHeadTiles::Fp16(tiles) => {
                    tiles.iter().map(|t| (t.k_bits.len() + t.v_bits.len()) * 2).sum::<usize>()
                }
                LayerHeadTiles::Q8(tiles) => tiles
                    .iter()
                    .map(|t| t.k_i8.len() + t.v_i8.len() + (t.k_scale.len() + t.v_scale.len()) * 4)
                    .sum::<usize>(),
            })
            .sum()
    }

    /// Appends one token `[n_kv_heads * head_dim]` K and V for a given full-attention layer (`0..16`).
    pub fn append_token_layer(&mut self, full_layer_idx: usize, k_f16: &[u16], v_f16: &[u16]) -> Result<()> {
        if full_layer_idx >= self.n_layers {
            bail!("layer out of range");
        }
        if k_f16.len() != self.n_kv_heads * self.head_dim || v_f16.len() != self.n_kv_heads * self.head_dim {
            bail!("kv length mismatch");
        }
        for h in 0..self.n_kv_heads {
            let ks = &k_f16[h * self.head_dim..(h + 1) * self.head_dim];
            let vs = &v_f16[h * self.head_dim..(h + 1) * self.head_dim];
            let slot = &mut self.heads[full_layer_idx * self.n_kv_heads + h];
            match slot {
                LayerHeadTiles::Fp16(tiles) => {
                    let need_new = tiles.last().map(|t| t.len >= TILE_TOKENS).unwrap_or(true);
                    if need_new {
                        tiles.push(Fp16Tile {
                            len: 0,
                            k_bits: Vec::with_capacity(TILE_TOKENS * self.head_dim),
                            v_bits: Vec::with_capacity(TILE_TOKENS * self.head_dim),
                        });
                    }
                    let t = tiles.last_mut().unwrap();
                    t.k_bits.extend_from_slice(ks);
                    t.v_bits.extend_from_slice(vs);
                    t.len += 1;
                }
                LayerHeadTiles::Q8(tiles) => {
                    let need_new = tiles.last().map(|t| t.len >= TILE_TOKENS).unwrap_or(true);
                    if need_new {
                        tiles.push(Q8Tile {
                            len: 0,
                            k_i8: Vec::with_capacity(TILE_TOKENS * self.head_dim),
                            k_scale: Vec::with_capacity(TILE_TOKENS),
                            v_i8: Vec::with_capacity(TILE_TOKENS * self.head_dim),
                            v_scale: Vec::with_capacity(TILE_TOKENS),
                        });
                    }
                    let t = tiles.last_mut().unwrap();
                    let (kq, ksc) = quantize_vec_f16_to_q8(ks);
                    let (vq, vsc) = quantize_vec_f16_to_q8(vs);
                    t.k_i8.extend_from_slice(&kq);
                    t.k_scale.push(ksc);
                    t.v_i8.extend_from_slice(&vq);
                    t.v_scale.push(vsc);
                    t.len += 1;
                }
            }
        }
        if full_layer_idx + 1 == self.n_layers {
            self.n_tokens += 1;
        }
        Ok(())
    }

    pub fn set_n_tokens(&mut self, n: usize) {
        self.n_tokens = n;
    }

    /// Truncates prefix KV length back to `target_tokens` (used on speculative mismatch / rollback).
    pub fn truncate(&mut self, target_tokens: usize) {
        if target_tokens >= self.n_tokens {
            return;
        }
        for slot in &mut self.heads {
            match slot {
                LayerHeadTiles::Fp16(tiles) => {
                    let keep_tiles = target_tokens.div_ceil(TILE_TOKENS);
                    tiles.truncate(keep_tiles);
                    if let Some(last) = tiles.last_mut() {
                        let rem = target_tokens % TILE_TOKENS;
                        if rem != 0 {
                            last.len = rem;
                            last.k_bits.truncate(rem * self.head_dim);
                            last.v_bits.truncate(rem * self.head_dim);
                        }
                    }
                }
                LayerHeadTiles::Q8(tiles) => {
                    let keep_tiles = target_tokens.div_ceil(TILE_TOKENS);
                    tiles.truncate(keep_tiles);
                    if let Some(last) = tiles.last_mut() {
                        let rem = target_tokens % TILE_TOKENS;
                        if rem != 0 {
                            last.len = rem;
                            last.k_i8.truncate(rem * self.head_dim);
                            last.k_scale.truncate(rem);
                            last.v_i8.truncate(rem * self.head_dim);
                            last.v_scale.truncate(rem);
                        }
                    }
                }
            }
        }
        self.n_tokens = target_tokens;
    }

    /// Computes exact prefix partial attention `(partial_o: [n_q_heads * head_dim], lse: [n_q_heads])`
    /// for `full_layer_idx`, parallelized over the `n_kv_heads = 4` GQA groups.
    /// Returns zero-contribution `lse = -inf` when prefix has 0 tokens.
    pub fn prefix_attention_partial(
        &self,
        full_layer_idx: usize,
        q_f32: &[f32],
        scale: f32,
    ) -> Result<(Vec<f32>, Vec<f32>)> {
        if full_layer_idx >= self.n_layers {
            bail!("layer out of range");
        }
        let n_q = self.n_kv_heads * GQA_GROUP;
        if q_f32.len() != n_q * self.head_dim {
            bail!("Q vector length mismatch");
        }
        let has_avx2 = is_x86_feature_detected!("avx2")
            && is_x86_feature_detected!("fma")
            && is_x86_feature_detected!("f16c");

        let mut out_o = vec![0.0f32; n_q * self.head_dim];
        let mut out_lse = vec![f32::NEG_INFINITY; n_q];

        let results: Vec<(Vec<f32>, Vec<f32>)> = (0..self.n_kv_heads)
            .into_par_iter()
            .map(|kvh| {
                let slot = &self.heads[full_layer_idx * self.n_kv_heads + kvh];
                let q_grp = &q_f32[kvh * GQA_GROUP * self.head_dim..(kvh + 1) * GQA_GROUP * self.head_dim];
                let mut o_grp = vec![0.0f32; GQA_GROUP * self.head_dim];
                let mut lse_grp = vec![f32::NEG_INFINITY; GQA_GROUP];
                match slot {
                    LayerHeadTiles::Fp16(tiles) => {
                        if tiles.is_empty() {
                            return (o_grp, lse_grp);
                        }
                        if has_avx2 {
                            #[cfg(target_arch = "x86_64")]
                            unsafe {
                                gqa_fp16_tiles_avx2(tiles, q_grp, self.head_dim, scale, &mut o_grp, &mut lse_grp);
                            }
                            #[cfg(not(target_arch = "x86_64"))]
                            gqa_fp16_tiles_scalar(tiles, q_grp, self.head_dim, scale, &mut o_grp, &mut lse_grp);
                        } else {
                            gqa_fp16_tiles_scalar(tiles, q_grp, self.head_dim, scale, &mut o_grp, &mut lse_grp);
                        }
                    }
                    LayerHeadTiles::Q8(tiles) => {
                        if tiles.is_empty() {
                            return (o_grp, lse_grp);
                        }
                        if has_avx2 {
                            #[cfg(target_arch = "x86_64")]
                            unsafe {
                                gqa_q8_tiles_avx2(tiles, q_grp, self.head_dim, scale, &mut o_grp, &mut lse_grp);
                            }
                            #[cfg(not(target_arch = "x86_64"))]
                            gqa_q8_tiles_scalar(tiles, q_grp, self.head_dim, scale, &mut o_grp, &mut lse_grp);
                        } else {
                            gqa_q8_tiles_scalar(tiles, q_grp, self.head_dim, scale, &mut o_grp, &mut lse_grp);
                        }
                    }
                }
                (o_grp, lse_grp)
            })
            .collect();

        for (kvh, (o_grp, lse_grp)) in results.into_iter().enumerate() {
            let o_dst = &mut out_o[kvh * GQA_GROUP * self.head_dim..(kvh + 1) * GQA_GROUP * self.head_dim];
            o_dst.copy_from_slice(&o_grp);
            let l_dst = &mut out_lse[kvh * GQA_GROUP..(kvh + 1) * GQA_GROUP];
            l_dst.copy_from_slice(&lse_grp);
        }
        Ok((out_o, out_lse))
    }
}

fn quantize_vec_f16_to_q8(xs: &[u16]) -> (Vec<i8>, f32) {
    let mut tmp = vec![0.0f32; xs.len()];
    let mut amax = 0.0f32;
    for (i, &b) in xs.iter().enumerate() {
        let v = f16::from_bits(b).to_f32();
        tmp[i] = v;
        amax = amax.max(v.abs());
    }
    let sc = amax / 127.0;
    let inv = if sc > 0.0 { 127.0 / amax } else { 0.0 };
    let q = tmp.iter().map(|&v| (v * inv).round().clamp(-127.0, 127.0) as i8).collect();
    (q, sc)
}

fn gqa_fp16_tiles_scalar(
    tiles: &[Fp16Tile],
    q_grp: &[f32],
    head_dim: usize,
    scale: f32,
    o_grp: &mut [f32],
    lse_grp: &mut [f32],
) {
    let mut m = [f32::NEG_INFINITY; GQA_GROUP];
    let mut l = [0.0f32; GQA_GROUP];
    for tile in tiles {
        for t in 0..tile.len {
            let k_vec = &tile.k_bits[t * head_dim..(t + 1) * head_dim];
            let v_vec = &tile.v_bits[t * head_dim..(t + 1) * head_dim];
            for g in 0..GQA_GROUP {
                let q = &q_grp[g * head_dim..(g + 1) * head_dim];
                let mut dot = 0.0f32;
                for d in 0..head_dim {
                    dot += q[d] * f16::from_bits(k_vec[d]).to_f32();
                }
                let s = dot * scale;
                let m_new = m[g].max(s);
                let exp_old = if m[g].is_finite() { (m[g] - m_new).exp() } else { 0.0 };
                let p = (s - m_new).exp();
                let og = &mut o_grp[g * head_dim..(g + 1) * head_dim];
                for d in 0..head_dim {
                    og[d] = og[d] * exp_old + p * f16::from_bits(v_vec[d]).to_f32();
                }
                l[g] = l[g] * exp_old + p;
                m[g] = m_new;
            }
        }
    }
    for g in 0..GQA_GROUP {
        if l[g] > 0.0 {
            let inv_l = 1.0 / l[g];
            let og = &mut o_grp[g * head_dim..(g + 1) * head_dim];
            for ov in og.iter_mut().take(head_dim) {
                *ov *= inv_l;
            }
            lse_grp[g] = m[g] + l[g].ln();
        }
    }
}

fn gqa_q8_tiles_scalar(
    tiles: &[Q8Tile],
    q_grp: &[f32],
    head_dim: usize,
    scale: f32,
    o_grp: &mut [f32],
    lse_grp: &mut [f32],
) {
    let mut m = [f32::NEG_INFINITY; GQA_GROUP];
    let mut l = [0.0f32; GQA_GROUP];
    for tile in tiles {
        for t in 0..tile.len {
            let k_vec = &tile.k_i8[t * head_dim..(t + 1) * head_dim];
            let v_vec = &tile.v_i8[t * head_dim..(t + 1) * head_dim];
            let ksc = tile.k_scale[t] * scale;
            let vsc = tile.v_scale[t];
            for g in 0..GQA_GROUP {
                let q = &q_grp[g * head_dim..(g + 1) * head_dim];
                let mut dot = 0.0f32;
                for d in 0..head_dim {
                    dot += q[d] * (k_vec[d] as f32);
                }
                let s = dot * ksc;
                let m_new = m[g].max(s);
                let exp_old = if m[g].is_finite() { (m[g] - m_new).exp() } else { 0.0 };
                let p = (s - m_new).exp();
                let pv = p * vsc;
                let og = &mut o_grp[g * head_dim..(g + 1) * head_dim];
                for d in 0..head_dim {
                    og[d] = og[d] * exp_old + pv * (v_vec[d] as f32);
                }
                l[g] = l[g] * exp_old + p;
                m[g] = m_new;
            }
        }
    }
    for g in 0..GQA_GROUP {
        if l[g] > 0.0 {
            let inv_l = 1.0 / l[g];
            let og = &mut o_grp[g * head_dim..(g + 1) * head_dim];
            for ov in og.iter_mut().take(head_dim) {
                *ov *= inv_l;
            }
            lse_grp[g] = m[g] + l[g].ln();
        }
    }
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2,fma,f16c")]
unsafe fn gqa_fp16_tiles_avx2(
    tiles: &[Fp16Tile],
    q_grp: &[f32],
    head_dim: usize,
    scale: f32,
    o_grp: &mut [f32],
    lse_grp: &mut [f32],
) {
    use std::arch::x86_64::*;
    let mut m = [f32::NEG_INFINITY; GQA_GROUP];
    let mut l = [0.0f32; GQA_GROUP];
    let mut k_buf = [0.0f32; HEAD_DIM];
    let mut v_buf = [0.0f32; HEAD_DIM];

    for tile in tiles {
        for t in 0..tile.len {
            let kp = unsafe { tile.k_bits.as_ptr().add(t * head_dim) };
            let vp = unsafe { tile.v_bits.as_ptr().add(t * head_dim) };
            let mut d = 0usize;
            while d + 8 <= head_dim {
                let kh = unsafe { _mm_loadu_si128(kp.add(d) as *const __m128i) };
                let vh = unsafe { _mm_loadu_si128(vp.add(d) as *const __m128i) };
                unsafe {
                    _mm256_storeu_ps(k_buf.as_mut_ptr().add(d), _mm256_cvtph_ps(kh));
                    _mm256_storeu_ps(v_buf.as_mut_ptr().add(d), _mm256_cvtph_ps(vh));
                }
                d += 8;
            }
            for g in 0..GQA_GROUP {
                let qp = unsafe { q_grp.as_ptr().add(g * head_dim) };
                let mut acc0 = _mm256_setzero_ps();
                let mut acc1 = _mm256_setzero_ps();
                let mut dd = 0usize;
                while dd + 16 <= head_dim {
                    let q0 = unsafe { _mm256_loadu_ps(qp.add(dd)) };
                    let q1 = unsafe { _mm256_loadu_ps(qp.add(dd + 8)) };
                    let k0 = unsafe { _mm256_loadu_ps(k_buf.as_ptr().add(dd)) };
                    let k1 = unsafe { _mm256_loadu_ps(k_buf.as_ptr().add(dd + 8)) };
                    acc0 = _mm256_fmadd_ps(q0, k0, acc0);
                    acc1 = _mm256_fmadd_ps(q1, k1, acc1);
                    dd += 16;
                }
                let sum8 = _mm256_add_ps(acc0, acc1);
                let hi = _mm256_extractf128_ps(sum8, 1);
                let lo = _mm256_castps256_ps128(sum8);
                let s4 = _mm_add_ps(lo, hi);
                let s2 = _mm_add_ps(s4, _mm_movehl_ps(s4, s4));
                let s1 = _mm_add_ss(s2, _mm_shuffle_ps(s2, s2, 1));
                let dot = _mm_cvtss_f32(s1);
                let s = dot * scale;

                let m_new = m[g].max(s);
                let exp_old = if m[g].is_finite() { (m[g] - m_new).exp() } else { 0.0 };
                let p = (s - m_new).exp();
                let eo_v = _mm256_set1_ps(exp_old);
                let p_v = _mm256_set1_ps(p);
                let op = unsafe { o_grp.as_mut_ptr().add(g * head_dim) };
                let mut vd = 0usize;
                while vd + 8 <= head_dim {
                    let ov = unsafe { _mm256_loadu_ps(op.add(vd)) };
                    let vv = unsafe { _mm256_loadu_ps(v_buf.as_ptr().add(vd)) };
                    let nv = _mm256_fmadd_ps(p_v, vv, _mm256_mul_ps(ov, eo_v));
                    unsafe { _mm256_storeu_ps(op.add(vd), nv) };
                    vd += 8;
                }
                l[g] = l[g] * exp_old + p;
                m[g] = m_new;
            }
        }
    }
    for g in 0..GQA_GROUP {
        if l[g] > 0.0 {
            let inv_l = 1.0 / l[g];
            let inv_v = _mm256_set1_ps(inv_l);
            let op = unsafe { o_grp.as_mut_ptr().add(g * head_dim) };
            let mut d = 0usize;
            while d + 8 <= head_dim {
                let ov = unsafe { _mm256_loadu_ps(op.add(d)) };
                unsafe { _mm256_storeu_ps(op.add(d), _mm256_mul_ps(ov, inv_v)) };
                d += 8;
            }
            lse_grp[g] = m[g] + l[g].ln();
        }
    }
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2,fma")]
unsafe fn gqa_q8_tiles_avx2(
    tiles: &[Q8Tile],
    q_grp: &[f32],
    head_dim: usize,
    scale: f32,
    o_grp: &mut [f32],
    lse_grp: &mut [f32],
) {
    use std::arch::x86_64::*;
    let mut m = [f32::NEG_INFINITY; GQA_GROUP];
    let mut l = [0.0f32; GQA_GROUP];
    let mut k_buf = [0.0f32; HEAD_DIM];
    let mut v_buf = [0.0f32; HEAD_DIM];

    for tile in tiles {
        for t in 0..tile.len {
            let kp = unsafe { tile.k_i8.as_ptr().add(t * head_dim) };
            let vp = unsafe { tile.v_i8.as_ptr().add(t * head_dim) };
            let mut d = 0usize;
            while d + 8 <= head_dim {
                let ki8 = unsafe { _mm_loadl_epi64(kp.add(d) as *const __m128i) };
                let vi8 = unsafe { _mm_loadl_epi64(vp.add(d) as *const __m128i) };
                let ki32 = _mm256_cvtepi8_epi32(ki8);
                let vi32 = _mm256_cvtepi8_epi32(vi8);
                unsafe {
                    _mm256_storeu_ps(k_buf.as_mut_ptr().add(d), _mm256_cvtepi32_ps(ki32));
                    _mm256_storeu_ps(v_buf.as_mut_ptr().add(d), _mm256_cvtepi32_ps(vi32));
                }
                d += 8;
            }
            let ksc = tile.k_scale[t] * scale;
            let vsc = tile.v_scale[t];
            for g in 0..GQA_GROUP {
                let qp = unsafe { q_grp.as_ptr().add(g * head_dim) };
                let mut acc0 = _mm256_setzero_ps();
                let mut acc1 = _mm256_setzero_ps();
                let mut dd = 0usize;
                while dd + 16 <= head_dim {
                    let q0 = unsafe { _mm256_loadu_ps(qp.add(dd)) };
                    let q1 = unsafe { _mm256_loadu_ps(qp.add(dd + 8)) };
                    let k0 = unsafe { _mm256_loadu_ps(k_buf.as_ptr().add(dd)) };
                    let k1 = unsafe { _mm256_loadu_ps(k_buf.as_ptr().add(dd + 8)) };
                    acc0 = _mm256_fmadd_ps(q0, k0, acc0);
                    acc1 = _mm256_fmadd_ps(q1, k1, acc1);
                    dd += 16;
                }
                let sum8 = _mm256_add_ps(acc0, acc1);
                let hi = _mm256_extractf128_ps(sum8, 1);
                let lo = _mm256_castps256_ps128(sum8);
                let s4 = _mm_add_ps(lo, hi);
                let s2 = _mm_add_ps(s4, _mm_movehl_ps(s4, s4));
                let s1 = _mm_add_ss(s2, _mm_shuffle_ps(s2, s2, 1));
                let s = _mm_cvtss_f32(s1) * ksc;

                let m_new = m[g].max(s);
                let exp_old = if m[g].is_finite() { (m[g] - m_new).exp() } else { 0.0 };
                let p = (s - m_new).exp();
                let eo_v = _mm256_set1_ps(exp_old);
                let pv_v = _mm256_set1_ps(p * vsc);
                let op = unsafe { o_grp.as_mut_ptr().add(g * head_dim) };
                let mut vd = 0usize;
                while vd + 8 <= head_dim {
                    let ov = unsafe { _mm256_loadu_ps(op.add(vd)) };
                    let vv = unsafe { _mm256_loadu_ps(v_buf.as_ptr().add(vd)) };
                    let nv = _mm256_fmadd_ps(pv_v, vv, _mm256_mul_ps(ov, eo_v));
                    unsafe { _mm256_storeu_ps(op.add(vd), nv) };
                    vd += 8;
                }
                l[g] = l[g] * exp_old + p;
                m[g] = m_new;
            }
        }
    }
    for g in 0..GQA_GROUP {
        if l[g] > 0.0 {
            let inv_l = 1.0 / l[g];
            let inv_v = _mm256_set1_ps(inv_l);
            let op = unsafe { o_grp.as_mut_ptr().add(g * head_dim) };
            let mut d = 0usize;
            while d + 8 <= head_dim {
                let ov = unsafe { _mm256_loadu_ps(op.add(d)) };
                unsafe { _mm256_storeu_ps(op.add(d), _mm256_mul_ps(ov, inv_v)) };
                d += 8;
            }
            lse_grp[g] = m[g] + l[g].ln();
        }
    }
}

/// CPU-resident `PTQ1_0` token embedding table (`248,320 x 5,120`, 265 MiB) saving 265 MiB VRAM.
pub struct CpuPtq1Embedding {
    pub vocab_size: usize,
    pub hidden_size: usize,
    pub row_bytes: usize,
    pub raw_bytes: Vec<u8>,
}

impl CpuPtq1Embedding {
    pub fn from_gguf(gguf: &GgufFile) -> Result<Self> {
        let info = gguf.tensor("token_embd.weight")?;
        let raw_bytes = gguf.tensor_bytes(info);
        let hidden_size = info.dims[0] as usize;
        let vocab_size = info.dims[1] as usize;
        let nb = hidden_size / PTQ1_0_BLOCK_ELEMS;
        let row_bytes = nb * PTQ1_0_BLOCK_BYTES;
        if raw_bytes.len() != vocab_size * row_bytes {
            bail!("unexpected token_embd size");
        }
        Ok(Self {
            vocab_size,
            hidden_size,
            row_bytes,
            raw_bytes: raw_bytes.to_vec(),
        })
    }

    pub fn lookup_row(&self, token_id: usize, out: &mut [f32]) -> Result<()> {
        if token_id >= self.vocab_size || out.len() != self.hidden_size {
            bail!("token_id {token_id} out of range");
        }
        let off = token_id * self.row_bytes;
        dequantize_ptq1_0_row(&self.raw_bytes[off..off + self.row_bytes], out)
    }
}

/// Quantizes `hidden_size = 5120` f32 activations into GGUF `Q8_1` blocks (benchmark helper).
pub fn quantize_q8_1_vec(x: &[f32]) -> Vec<u8> {
    let mut out = vec![0u8; (x.len() / 32) * Q8_1_BLOCK_BYTES];
    let _ = quantize_q8_1_row(x, &mut out);
    out
}

fn p50_p95(vals: &[f64]) -> (f64, f64) {
    let mut s = vals.to_vec();
    s.sort_by(|a, b| a.total_cmp(b));
    let n = s.len();
    (s[n / 2], s[(((n as f64) * 0.95) as usize).min(n.saturating_sub(1))])
}

fn sweep_cache_thrash(buf: &mut [u64]) -> u64 {
    // Stride 64 bytes (8 u64s) across the thrash buffer so every cache line is touched!
    let mut acc = 0u64;
    let mut i = 0usize;
    while i < buf.len() {
        buf[i] = buf[i].wrapping_add(1);
        acc = acc.wrapping_add(buf[i]);
        i += 8;
    }
    std::hint::black_box(acc)
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CpuObservatorySummary {
    pub cpu_l3_bw_gb_s: f64,
    pub cpu_dram_bw_gb_s: f64,
    pub measurements: Vec<RawMeasurement>,
}

/// Runs Expedition B CPU-side physical memory & L3 survival observatory (>=30 replicates).
pub fn run_cpu_observatory(replicates: usize, model_path: Option<&std::path::Path>) -> Result<CpuObservatorySummary> {
    let reps = replicates.max(30);
    let mut meas = Vec::new();

    // 1. CPU L3 (32 MiB) vs DDR4 DRAM (192 MiB) parallel AVX2 read bandwidth
    let bw_sizes = [
        ("cpu_bw_32mib_l3_fit", 32usize * 1024 * 1024),
        ("cpu_bw_192mib_dram_spill", 192usize * 1024 * 1024),
    ];
    let mut l3_bw = 0.0;
    let mut dram_bw = 0.0;
    for (arm, bytes) in bw_sizes {
        let len = bytes / 4;
        let data = vec![1.0001f32; len];
        let mut gbs = Vec::with_capacity(reps);
        for _ in 0..reps {
            let t0 = Instant::now();
            let sum: f64 = data
                .par_chunks(len / rayon::current_num_threads().max(1))
                .map(|c| {
                    let mut s = 0.0f64;
                    for &v in c {
                        s += v as f64;
                    }
                    s
                })
                .sum();
            std::hint::black_box(sum);
            let dt = t0.elapsed().as_secs_f64();
            gbs.push((bytes as f64 / 1e9) / dt);
        }
        let (p50, p95) = p50_p95(&gbs);
        if arm.contains("l3") { l3_bw = p50; } else { dram_bw = p50; }
        meas.push(RawMeasurement {
            suite: "B6_cpu_memory_bw".into(),
            trial_idx: reps,
            arm: arm.into(),
            metric: "bandwidth_gb_s".into(),
            value: p50,
            unit: "GB/s".into(),
            p50: Some(p50),
            p95: Some(p95),
            host_cpu_pct: None,
            gpu_vram_used_mib: None,
            notes: format!("parallel AVX2 reduction across {} MiB", bytes / (1024 * 1024)),
        });
    }

    // 2. Realistic L3 Cache Survival for 16-layer GQA Prefix Attention (with and without cache thrash!)
    let mut thrash_32m = vec![1u64; (32 * 1024 * 1024) / 8];
    let mut thrash_128m = vec![1u64; (128 * 1024 * 1024) / 8];
    let q_f32 = vec![0.02f32; N_Q_HEADS * HEAD_DIM];
    let k_tok = vec![f16::from_f32(0.1).to_bits(); N_KV_HEADS * HEAD_DIM];
    let v_tok = vec![f16::from_f32(0.05).to_bits(); N_KV_HEADS * HEAD_DIM];
    let scale = 1.0 / (HEAD_DIM as f32).sqrt();

    for &(fmt, n_tok, label) in &[
        (CpuKvFormat::Fp16, 1024usize, "fp16_1024tok_64mib"),
        (CpuKvFormat::Q8, 2048usize, "q8_2048tok_65mib"),
        (CpuKvFormat::Fp16, 2048usize, "fp16_2048tok_128mib"),
    ] {
        let mut cache = CpuPrefixKvCache::new(fmt, N_FULL_LAYERS, N_KV_HEADS, HEAD_DIM);
        for l in 0..N_FULL_LAYERS {
            for _ in 0..n_tok {
                cache.append_token_layer(l, &k_tok, &v_tok)?;
            }
        }
        cache.set_n_tokens(n_tok);
        let mem_mib = cache.memory_bytes() as f64 / (1024.0 * 1024.0);

        for pollution in ["isolated_warm", "polluted_32mib", "polluted_128mib"] {
            let mut lat_ms = Vec::with_capacity(reps);
            for _ in 0..reps {
                if pollution == "polluted_32mib" {
                    sweep_cache_thrash(&mut thrash_32m);
                } else if pollution == "polluted_128mib" {
                    sweep_cache_thrash(&mut thrash_128m);
                }
                let t0 = Instant::now();
                let mut acc = 0.0f32;
                for l in 0..N_FULL_LAYERS {
                    let (o, lse) = cache.prefix_attention_partial(l, &q_f32, scale)?;
                    acc += o[0] + lse[0];
                }
                std::hint::black_box(acc);
                lat_ms.push(t0.elapsed().as_secs_f64() * 1e3);
            }
            let (p50, p95) = p50_p95(&lat_ms);
            meas.push(RawMeasurement {
                suite: "B7_cpu_l3_survival".into(),
                trial_idx: reps,
                arm: format!("{label}__{pollution}"),
                metric: "latency_ms".into(),
                value: p50,
                unit: "ms".into(),
                p50: Some(p50),
                p95: Some(p95),
                host_cpu_pct: None,
                gpu_vram_used_mib: None,
                notes: format!(
                    "16 layers parallel GQA 6:1, footprint={mem_mib:.1} MiB, eff_bw={:.1} GB/s",
                    (cache.memory_bytes() as f64 / 1e9) / (p50 / 1000.0)
                ),
            });
        }
    }

    // 3. CPU PTQ1_0 token_embd lookup latency (saves 265 MiB VRAM when placed on Host!)
    if let Some(mp) = model_path.filter(|p| p.exists()) {
        let gguf = GgufFile::open(mp)?;
        let emb = CpuPtq1Embedding::from_gguf(&gguf)?;
        let mut out = vec![0.0f32; emb.hidden_size];
        let mut us = Vec::with_capacity(reps);
        for i in 0..reps {
            let tok = (i * 7919 + 760) % emb.vocab_size;
            let t0 = Instant::now();
            emb.lookup_row(tok, &mut out)?;
            std::hint::black_box(&out);
            us.push(t0.elapsed().as_secs_f64() * 1e6);
        }
        let (p50, p95) = p50_p95(&us);
        meas.push(RawMeasurement {
            suite: "B8_cpu_ptq1_embd".into(),
            trial_idx: reps,
            arm: "cpu_host_ptq1_token_embd_lookup".into(),
            metric: "latency_us".into(),
            value: p50,
            unit: "us".into(),
            p50: Some(p50),
            p95: Some(p95),
            host_cpu_pct: None,
            gpu_vram_used_mib: None,
            notes: "5120-dim PTQ1_0 dequant on CPU (frees 265 MiB VRAM)".into(),
        });
    }

    // 4. Session Checkpoint RAM Clone vs NVMe File Park+Restore (224 MiB session blob)
    let blob_bytes = 224usize * 1024 * 1024;
    let src_blob = vec![0x5Au8; blob_bytes];
    let mut dst_blob = vec![0u8; blob_bytes];
    let tmp_path: PathBuf = std::env::temp_dir().join("memorphosis_m00_ckpt_bench.bin");
    let mut ram_ms = Vec::with_capacity(10);
    let mut disk_ms = Vec::with_capacity(5);
    for _ in 0..10 {
        let t0 = Instant::now();
        dst_blob.copy_from_slice(&src_blob);
        std::hint::black_box(&dst_blob);
        ram_ms.push(t0.elapsed().as_secs_f64() * 1e3);
    }
    for _ in 0..5 {
        let t0 = Instant::now();
        {
            let mut f = OpenOptions::new().create(true).write(true).truncate(true).open(&tmp_path)?;
            f.write_all(&src_blob)?;
            f.flush()?;
        }
        {
            let mut f = File::open(&tmp_path)?;
            f.read_exact(&mut dst_blob)?;
        }
        disk_ms.push(t0.elapsed().as_secs_f64() * 1e3);
    }
    let _ = std::fs::remove_file(&tmp_path);
    let (r_p50, r_p95) = p50_p95(&ram_ms);
    let (d_p50, d_p95) = p50_p95(&disk_ms);
    meas.push(RawMeasurement {
        suite: "B9_session_suspend".into(),
        trial_idx: 10,
        arm: "pinned_ram_memcpy_224mib".into(),
        metric: "latency_ms".into(),
        value: r_p50,
        unit: "ms".into(),
        p50: Some(r_p50),
        p95: Some(r_p95),
        host_cpu_pct: None,
        gpu_vram_used_mib: None,
        notes: format!("RAM suspend/restore {:.1} GB/s", (blob_bytes as f64 / 1e9) / (r_p50 / 1000.0)),
    });
    meas.push(RawMeasurement {
        suite: "B9_session_suspend".into(),
        trial_idx: 5,
        arm: "nvme_file_write_read_224mib".into(),
        metric: "latency_ms".into(),
        value: d_p50,
        unit: "ms".into(),
        p50: Some(d_p50),
        p95: Some(d_p95),
        host_cpu_pct: None,
        gpu_vram_used_mib: None,
        notes: format!("OS page-cached/disk write+read roundtrip {:.1} GB/s", (2.0 * blob_bytes as f64 / 1e9) / (d_p50 / 1000.0)),
    });

    Ok(CpuObservatorySummary {
        cpu_l3_bw_gb_s: l3_bw,
        cpu_dram_bw_gb_s: dram_bw,
        measurements: meas,
    })
}

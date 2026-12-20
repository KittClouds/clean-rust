pub mod c01_kernels;
pub mod kernels;

use std::time::Instant;

use half::f16;
use rayon::prelude::*;
use serde::{Deserialize, Serialize};

use crystallis_core::{
    ATTN_SCALE, F32LayerWeights, F32LinearWeight, HALF_HEAD_DIM, HEAD_DIM, HIDDEN_SIZE,
    INTERMEDIATE_SIZE, JinaFp16Checkpoint, NUM_HEADS, NUM_LAYERS, ProjKind, RMS_EPS,
};
use crystallis_quant::SignedBlockHadamard;
pub use c01_kernels::{C01CpuFlavor, C01PackedLayer, C01PackedLinear};
pub use kernels::{CpuKernelFlavor, CpuPackedLinear};

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct LayerActCov {
    pub samples: usize,
    pub diag_x2: Vec<f64>,
    pub block_size: usize,
    pub block_covs: Vec<Vec<f64>>,
}

impl LayerActCov {
    pub fn new(dim: usize, block_size: usize) -> Self {
        let nb = dim / block_size;
        Self {
            samples: 0,
            diag_x2: vec![0.0; dim],
            block_size,
            block_covs: (0..nb).map(|_| vec![0.0; block_size * block_size]).collect(),
        }
    }

    pub fn observe_rows(&mut self, rows: &[f32], dim: usize) {
        let bsz = self.block_size;
        let nb = dim / bsz;
        for row in rows.chunks_exact(dim) {
            self.samples += 1;
            for (d, &x) in self.diag_x2.iter_mut().zip(row) {
                let xf = f64::from(x);
                *d += xf * xf;
            }
            for b in 0..nb {
                let xr = &row[b * bsz..(b + 1) * bsz];
                let cov = &mut self.block_covs[b];
                for i in 0..bsz {
                    let xi = f64::from(xr[i]);
                    let rbase = i * bsz;
                    for j in 0..bsz {
                        cov[rbase + j] += xi * f64::from(xr[j]);
                    }
                }
            }
        }
    }

    pub fn finalized_diag_and_blocks(&self) -> (Vec<f64>, Vec<Vec<f64>>) {
        let inv = 1.0 / self.samples.max(1) as f64;
        let diag = self.diag_x2.iter().map(|&v| v * inv).collect();
        let blks = self
            .block_covs
            .iter()
            .map(|c| c.iter().map(|&v| v * inv).collect())
            .collect();
        (diag, blks)
    }
}

/// Collects activation second moments across all 12 layers x 4 input buses:
/// - `attn_in` (inputs to q/k/v)
/// - `o_in` (input to o_proj)
/// - `mlp_in` (inputs to gate/up)
/// - `down_in` (input to down_proj)
pub struct CalibrationStats {
    pub layers: Vec<[LayerActCov; 4]>,
}

impl Default for CalibrationStats {
    fn default() -> Self {
        Self::new()
    }
}

impl CalibrationStats {
    pub fn new() -> Self {
        let mut layers = Vec::with_capacity(NUM_LAYERS);
        for _ in 0..NUM_LAYERS {
            layers.push([
                LayerActCov::new(HIDDEN_SIZE, 256),
                LayerActCov::new(HIDDEN_SIZE, 256),
                LayerActCov::new(HIDDEN_SIZE, 256),
                LayerActCov::new(INTERMEDIATE_SIZE, 256),
            ]);
        }
        Self { layers }
    }

    pub fn for_proj(&self, layer: usize, kind: ProjKind) -> &LayerActCov {
        let idx = match kind {
            ProjKind::Q | ProjKind::K | ProjKind::V => 0,
            ProjKind::O => 1,
            ProjKind::Gate | ProjKind::Up => 2,
            ProjKind::Down => 3,
        };
        &self.layers[layer][idx]
    }
}

/// Complete packed CPU Crystal weights (zero full-trunk dequantized allocation).
pub struct CpuPackedLayer {
    pub in_norm: Vec<f32>,
    pub q: CpuPackedLinear,
    pub k: CpuPackedLinear,
    pub v: CpuPackedLinear,
    pub o: CpuPackedLinear,
    pub post_norm: Vec<f32>,
    pub gate: CpuPackedLinear,
    pub up: CpuPackedLinear,
    pub down: CpuPackedLinear,
}

pub enum CpuTrunk<'a> {
    ExactOrReconstructed(&'a [F32LayerWeights]),
    PackedNative(&'a [CpuPackedLayer]),
    C01Packed(&'a [C01PackedLayer]),
}

#[derive(Clone, Debug, Default)]
pub struct CpuScratch {
    pub residual: Vec<f32>,
    pub normed: Vec<f32>,
    pub rot_hidden: Vec<f32>,
    pub q: Vec<f32>,
    pub k: Vec<f32>,
    pub v: Vec<f32>,
    pub attn_out: Vec<f32>,
    pub delta: Vec<f32>,
    pub gate: Vec<f32>,
    pub up: Vec<f32>,
    pub mlp_mid: Vec<f32>,
    pub rot_inter: Vec<f32>,
}

impl CpuScratch {
    pub fn ensure(&mut self, t: usize) {
        let h = t * HIDDEN_SIZE;
        let m = t * INTERMEDIATE_SIZE;
        if self.residual.len() < h {
            self.residual.resize(h, 0.0);
            self.normed.resize(h, 0.0);
            self.rot_hidden.resize(h, 0.0);
            self.q.resize(h, 0.0);
            self.k.resize(h, 0.0);
            self.v.resize(h, 0.0);
            self.attn_out.resize(h, 0.0);
            self.delta.resize(h, 0.0);
        }
        if self.gate.len() < m {
            self.gate.resize(m, 0.0);
            self.up.resize(m, 0.0);
            self.mlp_mid.resize(m, 0.0);
            self.rot_inter.resize(m, 0.0);
        }
    }
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct CpuForwardBreakdown {
    pub embed_norm_ms: f64,
    pub linear_ms: f64,
    pub rotation_ms: f64,
    pub attention_ms: f64,
    pub norm_swiglu_ms: f64,
    pub pool_norm_ms: f64,
    pub total_ms: f64,
}

/// Host FP16 token embeddings + shared RoPE tables + final norm + optional block Hadamard rotations.
pub struct CpuHostModel {
    pub embed_tokens_f16: Vec<u16>,
    pub cos_cache: Vec<f32>,
    pub sin_cache: Vec<f32>,
    pub final_norm: Vec<f32>,
    pub rot_768: Option<SignedBlockHadamard>,
    pub rot_3072: Option<SignedBlockHadamard>,
}

impl CpuHostModel {
    pub fn from_checkpoint(
        ckpt: &JinaFp16Checkpoint,
        rot_768: Option<SignedBlockHadamard>,
        rot_3072: Option<SignedBlockHadamard>,
    ) -> Result<Self, crystallis_core::CrystallisCoreError> {
        let embed_tokens_f16 = ckpt.load_embed_table_f16()?;
        let cos_cache = ckpt.read_f16_as_f32("cos_cache")?;
        let sin_cache = ckpt.read_f16_as_f32("sin_cache")?;
        let final_norm = ckpt.read_f16_as_f32("model.layers.12.final_norm_layernorm.weight")?;
        Ok(Self {
            embed_tokens_f16,
            cos_cache,
            sin_cache,
            final_norm,
            rot_768,
            rot_3072,
        })
    }

    pub fn forward_varlen(
        &self,
        trunk: CpuTrunk<'_>,
        seqs: &[&[u32]],
        target_dim: usize,
        num_threads: usize,
        scratch: &mut CpuScratch,
        mut cal: Option<&mut CalibrationStats>,
        mut layer_trace: Option<&mut Vec<Vec<f32>>>,
    ) -> (Vec<f32>, CpuForwardBreakdown) {
        let t_total = Instant::now();
        let mut bd = CpuForwardBreakdown::default();
        let batch_len = seqs.len();
        let total_tokens: usize = seqs.iter().map(|s| s.len().max(1)).sum();
        scratch.ensure(total_tokens);

        let mut cu_seqlens = Vec::with_capacity(batch_len + 1);
        cu_seqlens.push(0usize);
        let mut pos_ids = Vec::with_capacity(total_tokens);
        let mut cursor = 0usize;

        let t_emb = Instant::now();
        let in_norm_0 = match trunk {
            CpuTrunk::ExactOrReconstructed(ls) => &ls[0].in_norm,
            CpuTrunk::PackedNative(ls) => &ls[0].in_norm,
            CpuTrunk::C01Packed(ls) => &ls[0].in_norm,
        };
        for &s in seqs {
            let slen = s.len().max(1);
            for pos in 0..slen {
                let tok = if s.is_empty() { 0usize } else { s[pos] as usize };
                let emb_off = tok * HIDDEN_SIZE;
                let dst_off = (cursor + pos) * HIDDEN_SIZE;
                gather_f16_row_to_f32(
                    &self.embed_tokens_f16[emb_off..emb_off + HIDDEN_SIZE],
                    &mut scratch.residual[dst_off..dst_off + HIDDEN_SIZE],
                );
                rmsnorm_row(
                    &scratch.residual[dst_off..dst_off + HIDDEN_SIZE],
                    in_norm_0,
                    &mut scratch.normed[dst_off..dst_off + HIDDEN_SIZE],
                );
                pos_ids.push(pos);
            }
            cursor += slen;
            cu_seqlens.push(cursor);
        }
        bd.embed_norm_ms += t_emb.elapsed().as_secs_f64() * 1e3;

        for l in 0..NUM_LAYERS {
            let nrm = &scratch.normed[..total_tokens * HIDDEN_SIZE];
            if let Some(ref mut c) = cal {
                c.layers[l][0].observe_rows(nrm, HIDDEN_SIZE);
            }

            let t_rot = Instant::now();
            let qkv_in = match &trunk {
                CpuTrunk::PackedNative(ls) if ls[l].q.rotated => {
                    let r = self.rot_768.as_ref().expect("rot_768 required");
                    scratch.rot_hidden[..total_tokens * HIDDEN_SIZE].copy_from_slice(nrm);
                    for row in scratch.rot_hidden[..total_tokens * HIDDEN_SIZE].chunks_exact_mut(HIDDEN_SIZE) {
                        r.forward_f32(row);
                    }
                    &scratch.rot_hidden[..total_tokens * HIDDEN_SIZE]
                }
                CpuTrunk::C01Packed(_) => {
                    let r = self.rot_768.as_ref().expect("rot_768 required");
                    scratch.rot_hidden[..total_tokens * HIDDEN_SIZE].copy_from_slice(nrm);
                    for row in scratch.rot_hidden[..total_tokens * HIDDEN_SIZE].chunks_exact_mut(HIDDEN_SIZE) {
                        r.forward_f32(row);
                    }
                    &scratch.rot_hidden[..total_tokens * HIDDEN_SIZE]
                }
                _ => nrm,
            };
            bd.rotation_ms += t_rot.elapsed().as_secs_f64() * 1e3;

            let t_lin = Instant::now();
            match &trunk {
                CpuTrunk::ExactOrReconstructed(ls) => {
                    linear_f32(&ls[l].q, qkv_in, total_tokens, &mut scratch.q[..total_tokens * HIDDEN_SIZE], num_threads);
                    linear_f32(&ls[l].k, qkv_in, total_tokens, &mut scratch.k[..total_tokens * HIDDEN_SIZE], num_threads);
                    linear_f32(&ls[l].v, qkv_in, total_tokens, &mut scratch.v[..total_tokens * HIDDEN_SIZE], num_threads);
                }
                CpuTrunk::PackedNative(ls) => {
                    ls[l].q.matmul_into(qkv_in, total_tokens, &mut scratch.q[..total_tokens * HIDDEN_SIZE], num_threads);
                    ls[l].k.matmul_into(qkv_in, total_tokens, &mut scratch.k[..total_tokens * HIDDEN_SIZE], num_threads);
                    ls[l].v.matmul_into(qkv_in, total_tokens, &mut scratch.v[..total_tokens * HIDDEN_SIZE], num_threads);
                }
                CpuTrunk::C01Packed(ls) => {
                    ls[l].q.matmul_into(qkv_in, total_tokens, &mut scratch.q[..total_tokens * HIDDEN_SIZE], num_threads);
                    ls[l].k.matmul_into(qkv_in, total_tokens, &mut scratch.k[..total_tokens * HIDDEN_SIZE], num_threads);
                    ls[l].v.matmul_into(qkv_in, total_tokens, &mut scratch.v[..total_tokens * HIDDEN_SIZE], num_threads);
                }
            }
            bd.linear_ms += t_lin.elapsed().as_secs_f64() * 1e3;

            let t_attn = Instant::now();
            rope_qk_inplace(
                &mut scratch.q[..total_tokens * HIDDEN_SIZE],
                &mut scratch.k[..total_tokens * HIDDEN_SIZE],
                &pos_ids,
                &self.cos_cache,
                &self.sin_cache,
            );
            varlen_bidir_attention(
                &scratch.q[..total_tokens * HIDDEN_SIZE],
                &scratch.k[..total_tokens * HIDDEN_SIZE],
                &scratch.v[..total_tokens * HIDDEN_SIZE],
                &cu_seqlens,
                &mut scratch.attn_out[..total_tokens * HIDDEN_SIZE],
                num_threads,
            );
            bd.attention_ms += t_attn.elapsed().as_secs_f64() * 1e3;

            let aout = &scratch.attn_out[..total_tokens * HIDDEN_SIZE];
            if let Some(ref mut c) = cal {
                c.layers[l][1].observe_rows(aout, HIDDEN_SIZE);
            }

            let t_rot2 = Instant::now();
            let o_in = match &trunk {
                CpuTrunk::PackedNative(ls) if ls[l].o.rotated => {
                    let r = self.rot_768.as_ref().expect("rot_768 required");
                    scratch.rot_hidden[..total_tokens * HIDDEN_SIZE].copy_from_slice(aout);
                    for row in scratch.rot_hidden[..total_tokens * HIDDEN_SIZE].chunks_exact_mut(HIDDEN_SIZE) {
                        r.forward_f32(row);
                    }
                    &scratch.rot_hidden[..total_tokens * HIDDEN_SIZE]
                }
                CpuTrunk::C01Packed(_) => {
                    let r = self.rot_768.as_ref().expect("rot_768 required");
                    scratch.rot_hidden[..total_tokens * HIDDEN_SIZE].copy_from_slice(aout);
                    for row in scratch.rot_hidden[..total_tokens * HIDDEN_SIZE].chunks_exact_mut(HIDDEN_SIZE) {
                        r.forward_f32(row);
                    }
                    &scratch.rot_hidden[..total_tokens * HIDDEN_SIZE]
                }
                _ => aout,
            };
            bd.rotation_ms += t_rot2.elapsed().as_secs_f64() * 1e3;

            let t_lin2 = Instant::now();
            match &trunk {
                CpuTrunk::ExactOrReconstructed(ls) => {
                    linear_f32(&ls[l].o, o_in, total_tokens, &mut scratch.delta[..total_tokens * HIDDEN_SIZE], num_threads);
                }
                CpuTrunk::PackedNative(ls) => {
                    ls[l].o.matmul_into(o_in, total_tokens, &mut scratch.delta[..total_tokens * HIDDEN_SIZE], num_threads);
                }
                CpuTrunk::C01Packed(ls) => {
                    ls[l].o.matmul_into(o_in, total_tokens, &mut scratch.delta[..total_tokens * HIDDEN_SIZE], num_threads);
                }
            }
            bd.linear_ms += t_lin2.elapsed().as_secs_f64() * 1e3;

            let t_ns = Instant::now();
            let post_norm_w = match &trunk {
                CpuTrunk::ExactOrReconstructed(ls) => &ls[l].post_norm,
                CpuTrunk::PackedNative(ls) => &ls[l].post_norm,
                CpuTrunk::C01Packed(ls) => &ls[l].post_norm,
            };
            skip_rmsnorm(
                &mut scratch.residual[..total_tokens * HIDDEN_SIZE],
                &scratch.delta[..total_tokens * HIDDEN_SIZE],
                post_norm_w,
                &mut scratch.normed[..total_tokens * HIDDEN_SIZE],
            );
            bd.norm_swiglu_ms += t_ns.elapsed().as_secs_f64() * 1e3;

            let mlp_nrm = &scratch.normed[..total_tokens * HIDDEN_SIZE];
            if let Some(ref mut c) = cal {
                c.layers[l][2].observe_rows(mlp_nrm, HIDDEN_SIZE);
            }

            let t_rot3 = Instant::now();
            let gu_in = match &trunk {
                CpuTrunk::PackedNative(ls) if ls[l].gate.rotated => {
                    let r = self.rot_768.as_ref().expect("rot_768 required");
                    scratch.rot_hidden[..total_tokens * HIDDEN_SIZE].copy_from_slice(mlp_nrm);
                    for row in scratch.rot_hidden[..total_tokens * HIDDEN_SIZE].chunks_exact_mut(HIDDEN_SIZE) {
                        r.forward_f32(row);
                    }
                    &scratch.rot_hidden[..total_tokens * HIDDEN_SIZE]
                }
                CpuTrunk::C01Packed(_) => {
                    let r = self.rot_768.as_ref().expect("rot_768 required");
                    scratch.rot_hidden[..total_tokens * HIDDEN_SIZE].copy_from_slice(mlp_nrm);
                    for row in scratch.rot_hidden[..total_tokens * HIDDEN_SIZE].chunks_exact_mut(HIDDEN_SIZE) {
                        r.forward_f32(row);
                    }
                    &scratch.rot_hidden[..total_tokens * HIDDEN_SIZE]
                }
                _ => mlp_nrm,
            };
            bd.rotation_ms += t_rot3.elapsed().as_secs_f64() * 1e3;

            let t_lin3 = Instant::now();
            match &trunk {
                CpuTrunk::ExactOrReconstructed(ls) => {
                    linear_f32(&ls[l].gate, gu_in, total_tokens, &mut scratch.gate[..total_tokens * INTERMEDIATE_SIZE], num_threads);
                    linear_f32(&ls[l].up, gu_in, total_tokens, &mut scratch.up[..total_tokens * INTERMEDIATE_SIZE], num_threads);
                }
                CpuTrunk::PackedNative(ls) => {
                    ls[l].gate.matmul_into(gu_in, total_tokens, &mut scratch.gate[..total_tokens * INTERMEDIATE_SIZE], num_threads);
                    ls[l].up.matmul_into(gu_in, total_tokens, &mut scratch.up[..total_tokens * INTERMEDIATE_SIZE], num_threads);
                }
                CpuTrunk::C01Packed(ls) => {
                    ls[l].gate.matmul_into(gu_in, total_tokens, &mut scratch.gate[..total_tokens * INTERMEDIATE_SIZE], num_threads);
                    ls[l].up.matmul_into(gu_in, total_tokens, &mut scratch.up[..total_tokens * INTERMEDIATE_SIZE], num_threads);
                }
            }
            bd.linear_ms += t_lin3.elapsed().as_secs_f64() * 1e3;

            let t_sw = Instant::now();
            swiglu(
                &scratch.gate[..total_tokens * INTERMEDIATE_SIZE],
                &scratch.up[..total_tokens * INTERMEDIATE_SIZE],
                &mut scratch.mlp_mid[..total_tokens * INTERMEDIATE_SIZE],
            );
            bd.norm_swiglu_ms += t_sw.elapsed().as_secs_f64() * 1e3;

            let mid = &scratch.mlp_mid[..total_tokens * INTERMEDIATE_SIZE];
            if let Some(ref mut c) = cal {
                c.layers[l][3].observe_rows(mid, INTERMEDIATE_SIZE);
            }

            let t_rot4 = Instant::now();
            let d_in = match &trunk {
                CpuTrunk::PackedNative(ls) if ls[l].down.rotated => {
                    let r = self.rot_3072.as_ref().expect("rot_3072 required");
                    scratch.rot_inter[..total_tokens * INTERMEDIATE_SIZE].copy_from_slice(mid);
                    for row in scratch.rot_inter[..total_tokens * INTERMEDIATE_SIZE].chunks_exact_mut(INTERMEDIATE_SIZE) {
                        r.forward_f32(row);
                    }
                    &scratch.rot_inter[..total_tokens * INTERMEDIATE_SIZE]
                }
                CpuTrunk::C01Packed(_) => {
                    let r = self.rot_3072.as_ref().expect("rot_3072 required");
                    scratch.rot_inter[..total_tokens * INTERMEDIATE_SIZE].copy_from_slice(mid);
                    for row in scratch.rot_inter[..total_tokens * INTERMEDIATE_SIZE].chunks_exact_mut(INTERMEDIATE_SIZE) {
                        r.forward_f32(row);
                    }
                    &scratch.rot_inter[..total_tokens * INTERMEDIATE_SIZE]
                }
                _ => mid,
            };
            bd.rotation_ms += t_rot4.elapsed().as_secs_f64() * 1e3;

            let t_lin4 = Instant::now();
            match &trunk {
                CpuTrunk::ExactOrReconstructed(ls) => {
                    linear_f32(&ls[l].down, d_in, total_tokens, &mut scratch.delta[..total_tokens * HIDDEN_SIZE], num_threads);
                }
                CpuTrunk::PackedNative(ls) => {
                    ls[l].down.matmul_into(d_in, total_tokens, &mut scratch.delta[..total_tokens * HIDDEN_SIZE], num_threads);
                }
                CpuTrunk::C01Packed(ls) => {
                    ls[l].down.matmul_into(d_in, total_tokens, &mut scratch.delta[..total_tokens * HIDDEN_SIZE], num_threads);
                }
            }
            bd.linear_ms += t_lin4.elapsed().as_secs_f64() * 1e3;

            if l + 1 < NUM_LAYERS {
                let t_ns2 = Instant::now();
                let next_w = match &trunk {
                    CpuTrunk::ExactOrReconstructed(ls) => &ls[l + 1].in_norm,
                    CpuTrunk::PackedNative(ls) => &ls[l + 1].in_norm,
                    CpuTrunk::C01Packed(ls) => &ls[l + 1].in_norm,
                };
                skip_rmsnorm(
                    &mut scratch.residual[..total_tokens * HIDDEN_SIZE],
                    &scratch.delta[..total_tokens * HIDDEN_SIZE],
                    next_w,
                    &mut scratch.normed[..total_tokens * HIDDEN_SIZE],
                );
                if let Some(ref mut tr) = layer_trace {
                    let last_tok = cu_seqlens[1] - 1;
                    tr.push(scratch.residual[last_tok * HIDDEN_SIZE..(last_tok + 1) * HIDDEN_SIZE].to_vec());
                }
                bd.norm_swiglu_ms += t_ns2.elapsed().as_secs_f64() * 1e3;
            }
        }

        let t_pool = Instant::now();
        let mut out = vec![0.0f32; batch_len * target_dim];
        for b in 0..batch_len {
            let last_tok = cu_seqlens[b + 1] - 1;
            let res_row = &scratch.residual[last_tok * HIDDEN_SIZE..(last_tok + 1) * HIDDEN_SIZE];
            let del_row = &scratch.delta[last_tok * HIDDEN_SIZE..(last_tok + 1) * HIDDEN_SIZE];
            let mut sum = [0.0f32; HIDDEN_SIZE];
            let mut sq = 0.0f32;
            for i in 0..HIDDEN_SIZE {
                let v = res_row[i] + del_row[i];
                sum[i] = v;
                sq += v * v;
            }
            let inv_rms = 1.0f32 / (sq / (HIDDEN_SIZE as f32) + RMS_EPS).sqrt();
            let mut full = [0.0f32; HIDDEN_SIZE];
            for i in 0..HIDDEN_SIZE {
                full[i] = sum[i] * inv_rms * self.final_norm[i];
            }
            if let Some(ref mut tr) = layer_trace {
                if b == 0 {
                    tr.push(full.to_vec());
                }
            }
            let mut norm_sq = 0.0f32;
            for &v in &full[..target_dim] {
                norm_sq += v * v;
            }
            let inv_l2 = 1.0f32 / norm_sq.sqrt().max(1e-12);
            for i in 0..target_dim {
                out[b * target_dim + i] = full[i] * inv_l2;
            }
        }
        bd.pool_norm_ms += t_pool.elapsed().as_secs_f64() * 1e3;
        bd.total_ms = t_total.elapsed().as_secs_f64() * 1e3;
        (out, bd)
    }
}

#[inline]
pub fn gather_f16_row_to_f32(src: &[u16], dst: &mut [f32]) {
    #[cfg(target_arch = "x86_64")]
    if is_x86_feature_detected!("f16c") && is_x86_feature_detected!("avx2") {
        unsafe {
            use std::arch::x86_64::*;
            let mut i = 0;
            while i + 8 <= src.len() {
                let h = _mm_loadu_si128(src.as_ptr().add(i) as *const __m128i);
                let f = _mm256_cvtph_ps(h);
                _mm256_storeu_ps(dst.as_mut_ptr().add(i), f);
                i += 8;
            }
        }
        return;
    }
    for (d, &bits) in dst.iter_mut().zip(src) {
        *d = f16::from_bits(bits).to_f32();
    }
}

#[inline]
fn rmsnorm_row(x: &[f32], weight: &[f32], out: &mut [f32]) {
    let mut sq = 0.0f32;
    for &v in x {
        sq += v * v;
    }
    let inv = 1.0f32 / (sq / (x.len() as f32) + RMS_EPS).sqrt();
    for ((o, &v), &w) in out.iter_mut().zip(x).zip(weight) {
        *o = v * inv * w;
    }
}

fn skip_rmsnorm(residual: &mut [f32], delta: &[f32], weight: &[f32], normed: &mut [f32]) {
    for ((r_row, d_row), n_row) in residual
        .chunks_exact_mut(HIDDEN_SIZE)
        .zip(delta.chunks_exact(HIDDEN_SIZE))
        .zip(normed.chunks_exact_mut(HIDDEN_SIZE))
    {
        let mut sq = 0.0f32;
        for (r, &d) in r_row.iter_mut().zip(d_row) {
            let v = *r + d;
            *r = v;
            sq += v * v;
        }
        let inv = 1.0f32 / (sq / (HIDDEN_SIZE as f32) + RMS_EPS).sqrt();
        for ((n, &r), &w) in n_row.iter_mut().zip(r_row.iter()).zip(weight) {
            *n = r * inv * w;
        }
    }
}

fn swiglu(gate: &[f32], up: &[f32], out: &mut [f32]) {
    for ((o, &g), &u) in out.iter_mut().zip(gate).zip(up) {
        let sig = 1.0f32 / (1.0f32 + (-g).exp());
        *o = (g * sig) * u;
    }
}

fn rope_qk_inplace(q: &mut [f32], k: &mut [f32], pos_ids: &[usize], cos_c: &[f32], sin_c: &[f32]) {
    for (t, &pos) in pos_ids.iter().enumerate() {
        let cs = &cos_c[pos * HALF_HEAD_DIM..(pos + 1) * HALF_HEAD_DIM];
        let sn = &sin_c[pos * HALF_HEAD_DIM..(pos + 1) * HALF_HEAD_DIM];
        let qt = &mut q[t * HIDDEN_SIZE..(t + 1) * HIDDEN_SIZE];
        let kt = &mut k[t * HIDDEN_SIZE..(t + 1) * HIDDEN_SIZE];
        for h in 0..NUM_HEADS {
            let qh = &mut qt[h * HEAD_DIM..(h + 1) * HEAD_DIM];
            let kh = &mut kt[h * HEAD_DIM..(h + 1) * HEAD_DIM];
            for i in 0..HALF_HEAD_DIM {
                let c = cs[i];
                let s = sn[i];
                let q0 = qh[i];
                let q1 = qh[i + HALF_HEAD_DIM];
                qh[i] = q0 * c - q1 * s;
                qh[i + HALF_HEAD_DIM] = q0 * s + q1 * c;

                let k0 = kh[i];
                let k1 = kh[i + HALF_HEAD_DIM];
                kh[i] = k0 * c - k1 * s;
                kh[i + HALF_HEAD_DIM] = k0 * s + k1 * c;
            }
        }
    }
}

fn varlen_bidir_attention(
    q: &[f32],
    k: &[f32],
    v: &[f32],
    cu_seqlens: &[usize],
    out: &mut [f32],
    num_threads: usize,
) {
    let run_seq = |s_start: usize, s_end: usize, out_slice: &mut [f32]| {
        let slen = s_end - s_start;
        let mut scores = vec![0.0f32; slen];
        for local_t in 0..slen {
            let t = s_start + local_t;
            let qt = &q[t * HIDDEN_SIZE..(t + 1) * HIDDEN_SIZE];
            let ot = &mut out_slice[local_t * HIDDEN_SIZE..(local_t + 1) * HIDDEN_SIZE];
            for h in 0..NUM_HEADS {
                let h_off = h * HEAD_DIM;
                let qh = &qt[h_off..h_off + HEAD_DIM];
                let mut m_i = f32::NEG_INFINITY;
                for ks in 0..slen {
                    let kt = s_start + ks;
                    let kh = &k[kt * HIDDEN_SIZE + h_off..kt * HIDDEN_SIZE + h_off + HEAD_DIM];
                    let s = dot_f32_avx2(qh, kh) * ATTN_SCALE;
                    scores[ks] = s;
                    if s > m_i {
                        m_i = s;
                    }
                }
                let mut l_i = 0.0f32;
                for s in &mut scores {
                    let e = (*s - m_i).exp();
                    *s = e;
                    l_i += e;
                }
                let inv_l = 1.0f32 / l_i.max(1e-12);
                let oh = &mut ot[h_off..h_off + HEAD_DIM];
                oh.fill(0.0);
                for (ks, &w_raw) in scores.iter().enumerate() {
                    let w = w_raw * inv_l;
                    let vt = s_start + ks;
                    let vh = &v[vt * HIDDEN_SIZE + h_off..vt * HIDDEN_SIZE + h_off + HEAD_DIM];
                    for (od, &vv) in oh.iter_mut().zip(vh) {
                        *od += w * vv;
                    }
                }
            }
        }
    };

    if num_threads <= 1 || cu_seqlens.len() <= 2 {
        for s in 0..cu_seqlens.len() - 1 {
            let a = cu_seqlens[s];
            let b = cu_seqlens[s + 1];
            run_seq(a, b, &mut out[a * HIDDEN_SIZE..b * HIDDEN_SIZE]);
        }
    } else {
        let out_ptr = out.as_mut_ptr() as usize;
        (0..cu_seqlens.len() - 1).into_par_iter().for_each(|s| {
            let a = cu_seqlens[s];
            let b = cu_seqlens[s + 1];
            let slice = unsafe {
                std::slice::from_raw_parts_mut(
                    (out_ptr as *mut f32).add(a * HIDDEN_SIZE),
                    (b - a) * HIDDEN_SIZE,
                )
            };
            run_seq(a, b, slice);
        });
    }
}

fn linear_f32(w: &F32LinearWeight, x: &[f32], t_rows: usize, out: &mut [f32], num_threads: usize) {
    let k = w.in_dim;
    let n = w.out_dim;
    let out_ptr = out.as_mut_ptr() as usize;
    let worker_count = num_threads.max(1).min(n);
    let chunk = n.div_ceil(worker_count);
    let run_range = |n0: usize, n1: usize| {
        for out_r in n0..n1 {
            let wr = &w.data[out_r * k..(out_r + 1) * k];
            for t in 0..t_rows {
                let xr = &x[t * k..(t + 1) * k];
                let d = dot_f32_avx2(wr, xr);
                unsafe {
                    *((out_ptr as *mut f32).add(t * n + out_r)) = d;
                }
            }
        }
    };
    if worker_count <= 1 {
        run_range(0, n);
    } else {
        (0..worker_count).into_par_iter().for_each(|wid| {
            let n0 = wid * chunk;
            let n1 = ((wid + 1) * chunk).min(n);
            if n0 < n1 {
                run_range(n0, n1);
            }
        });
    }
}

#[inline]
pub fn dot_f32_avx2(a: &[f32], b: &[f32]) -> f32 {
    #[cfg(target_arch = "x86_64")]
    if is_x86_feature_detected!("avx2") && is_x86_feature_detected!("fma") {
        return unsafe { dot_f32_avx2_inner(a, b) };
    }
    a.iter().zip(b).map(|(x, y)| x * y).sum()
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2", enable = "fma")]
unsafe fn dot_f32_avx2_inner(a: &[f32], b: &[f32]) -> f32 {
    use std::arch::x86_64::*;
    let len = a.len();
    let mut acc0 = _mm256_setzero_ps();
    let mut acc1 = _mm256_setzero_ps();
    let mut i = 0;
    while i + 16 <= len {
        let va0 = _mm256_loadu_ps(a.as_ptr().add(i));
        let vb0 = _mm256_loadu_ps(b.as_ptr().add(i));
        acc0 = _mm256_fmadd_ps(va0, vb0, acc0);
        let va1 = _mm256_loadu_ps(a.as_ptr().add(i + 8));
        let vb1 = _mm256_loadu_ps(b.as_ptr().add(i + 8));
        acc1 = _mm256_fmadd_ps(va1, vb1, acc1);
        i += 16;
    }
    acc0 = _mm256_add_ps(acc0, acc1);
    while i + 8 <= len {
        let va = _mm256_loadu_ps(a.as_ptr().add(i));
        let vb = _mm256_loadu_ps(b.as_ptr().add(i));
        acc0 = _mm256_fmadd_ps(va, vb, acc0);
        i += 8;
    }
    let lo = _mm256_castps256_ps128(acc0);
    let hi = _mm256_extractf128_ps(acc0, 1);
    let s1 = _mm_add_ps(lo, hi);
    let s2 = _mm_hadd_ps(s1, s1);
    let s3 = _mm_hadd_ps(s2, s2);
    let mut sum = _mm_cvtss_f32(s3);
    while i < len {
        sum += a[i] * b[i];
        i += 1;
    }
    sum
}

#[cfg(test)]
mod tests {
    use super::*;
    use crystallis_quant::{
        quantize_linear_matrix, CodebookKind, QuantConfig, ScalarCodebook, ScaleOptMode,
        DEFAULT_ROTATION_SEED,
    };

    #[test]
    fn cpu_packed_kernels_match_reconstructed_matmul() {
        let in_dim = 768;
        let out_dim = 64;
        let w_data: Vec<f32> = (0..out_dim * in_dim)
            .map(|i| ((i * 29 % 199) as f32 - 99.0) * 0.005)
            .collect();
        let w = F32LinearWeight { out_dim, in_dim, data: w_data };
        let rot = SignedBlockHadamard::new(in_dim, 256, DEFAULT_ROTATION_SEED);
        let t_rows = 5;
        let x: Vec<f32> = (0..t_rows * in_dim)
            .map(|i| ((i * 17 % 131) as f32 - 65.0) * 0.02)
            .collect();
        let mut x_rot = x.clone();
        for r in x_rot.chunks_exact_mut(in_dim) {
            rot.forward_f32(r);
        }

        // Q4 F32RegLut vs reconstructed
        let cfg4 = QuantConfig {
            bits: 4,
            group_size: 256,
            rotate: true,
            codebook_kind: CodebookKind::GaussianLloydMax,
            scale_mode: ScaleOptMode::AlternatingMse,
            opt_iters: 6,
            qjl_residual: false,
            round_scale_to_f16: true,
            seed: DEFAULT_ROTATION_SEED,
        };
        let q4 = quantize_linear_matrix(&w, &cfg4, Some(&rot), ScalarCodebook::gaussian_lloyd_max(4), None, None);
        let w4_rec = q4.reconstruct_unrotated_f32(Some(&rot));
        let mut y_ref = vec![0.0f32; t_rows * out_dim];
        linear_f32(&w4_rec, &x, t_rows, &mut y_ref, 2);

        let p4_f32 = CpuPackedLinear::from_quantized(&q4, CpuKernelFlavor::F32RegLut);
        let mut y_f32 = vec![0.0f32; t_rows * out_dim];
        p4_f32.matmul_into(&x_rot, t_rows, &mut y_f32, 2);
        let max_err_f32 = y_ref.iter().zip(&y_f32).map(|(a, b)| (a - b).abs()).fold(0.0f32, f32::max);
        assert!(max_err_f32 < 1e-4, "F32RegLut max_err={max_err_f32}");

        let p4_i8 = CpuPackedLinear::from_quantized(&q4, CpuKernelFlavor::Avx2Int8Shuffle);
        let mut y_i8 = vec![0.0f32; t_rows * out_dim];
        p4_i8.matmul_into(&x_rot, t_rows, &mut y_i8, 2);
        let max_err_i8 = y_ref.iter().zip(&y_i8).map(|(a, b)| (a - b).abs()).fold(0.0f32, f32::max);
        // Compute cosine similarity between y_ref and y_i8 as well as exact scalar i8 match
        let dot_r_i8: f64 = y_ref.iter().zip(&y_i8).map(|(a, b)| f64::from(*a) * f64::from(*b)).sum();
        let nr: f64 = y_ref.iter().map(|a| f64::from(*a) * f64::from(*a)).sum::<f64>().sqrt();
        let ni: f64 = y_i8.iter().map(|b| f64::from(*b) * f64::from(*b)).sum::<f64>().sqrt();
        let cos_i8 = dot_r_i8 / (nr * ni);
        assert!(cos_i8 > 0.9997 && max_err_i8 < 0.35, "Avx2Int8Shuffle cos={cos_i8} max_err={max_err_i8}");

        // Q2 SignMagBitPlane exact parity vs F32 LUT
        let cfg2 = QuantConfig { bits: 2, ..cfg4 };
        let q2 = quantize_linear_matrix(&w, &cfg2, Some(&rot), ScalarCodebook::gaussian_lloyd_max(2), None, None);
        let p2_lut = CpuPackedLinear::from_quantized(&q2, CpuKernelFlavor::Q2RegLut);
        let p2_plane = CpuPackedLinear::from_quantized(&q2, CpuKernelFlavor::Q2SignMagBitPlane);
        let mut y_2l = vec![0.0f32; t_rows * out_dim];
        let mut y_2p = vec![0.0f32; t_rows * out_dim];
        p2_lut.matmul_into(&x_rot, t_rows, &mut y_2l, 2);
        p2_plane.matmul_into(&x_rot, t_rows, &mut y_2p, 2);
        let err_2 = y_2l.iter().zip(&y_2p).map(|(a, b)| (a - b).abs()).fold(0.0f32, f32::max);
        assert!(err_2 < 1e-4, "Q2 plane vs lut err={err_2}");
    }
}

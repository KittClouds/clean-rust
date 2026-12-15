use std::collections::HashSet;
use std::ffi::c_void;
use std::sync::Arc;

use anyhow::{Result, bail};
use memorphosis_core::{GgmlType, GgufFile, PTQ1_0_BLOCK_BYTES, PTQ1_0_BLOCK_ELEMS};
use memorphosis_cpu::CpuPtq1Embedding;
use memorphosis_cuda::{CudaApi, CudaContext, DevMem};
use rayon::prelude::*;

pub struct GpuSoaMatrix {
    pub d_soa: DevMem, // [nb, 7, n_rows] u32
    pub n_rows: usize,
    pub k_cols: usize,
    pub use_hadamard: bool,
}

impl GpuSoaMatrix {
    pub fn ptr(&self) -> *mut c_void {
        self.d_soa.ptr
    }
}

pub struct DeltaNetLayerWeights {
    pub attn_norm: DevMem,           // [5120] f32
    pub attn_qkv: GpuSoaMatrix,      // [10240 x 5120]
    pub attn_gate: GpuSoaMatrix,     // [6144 x 5120]
    pub ssm_conv1d: DevMem,          // [10240, 4] f32 (ggml dims=(4, 10240))
    pub ssm_alpha: DevMem,           // [48, 5120] f32
    pub ssm_beta: DevMem,            // [48, 5120] f32
    pub ssm_dt_bias: DevMem,         // [48] f32
    pub ssm_a: DevMem,               // [48] f32
    pub ssm_norm: DevMem,            // [128] f32
    pub ssm_out: GpuSoaMatrix,       // [5120 x 6144]
    pub post_attention_norm: DevMem, // [5120] f32
    pub ffn_gate: GpuSoaMatrix,      // [17408 x 5120]
    pub ffn_up: GpuSoaMatrix,        // [17408 x 5120]
    pub ffn_down: GpuSoaMatrix,      // [5120 x 17408]
}

pub struct FullAttnLayerWeights {
    pub attn_norm: DevMem,           // [5120] f32
    pub attn_q: GpuSoaMatrix,        // [12288 x 5120]
    pub attn_k: GpuSoaMatrix,        // [1024 x 5120]
    pub attn_v: GpuSoaMatrix,        // [1024 x 5120]
    pub attn_q_norm: DevMem,         // [256] f32
    pub attn_k_norm: DevMem,         // [256] f32
    pub attn_output: GpuSoaMatrix,   // [5120 x 6144]
    pub post_attention_norm: DevMem, // [5120] f32
    pub ffn_gate: GpuSoaMatrix,      // [17408 x 5120]
    pub ffn_up: GpuSoaMatrix,        // [17408 x 5120]
    pub ffn_down: GpuSoaMatrix,      // [5120 x 17408]
}

pub struct MtpLayerWeights {
    pub enorm: DevMem,               // [5120] f32
    pub hnorm: DevMem,               // [5120] f32
    pub eh_proj: DevMem,             // Q4_0 [5120 x 10240]
    pub attn_norm: DevMem,           // [5120] f32
    pub attn_q: DevMem,              // Q4_0 [12288 x 5120]
    pub attn_k: DevMem,              // Q4_0 [1024 x 5120]
    pub attn_v: DevMem,              // Q4_0 [1024 x 5120]
    pub attn_q_norm: DevMem,         // [256] f32
    pub attn_k_norm: DevMem,         // [256] f32
    pub attn_output: DevMem,         // Q4_0 [5120 x 6144]
    pub post_attention_norm: DevMem, // [5120] f32
    pub ffn_gate: DevMem,            // Q4_0 [17408 x 5120]
    pub ffn_up: DevMem,              // Q4_0 [17408 x 5120]
    pub ffn_down: DevMem,            // Q4_0 [5120 x 17408]
    pub shared_head_norm: DevMem,    // [5120] f32
}

pub enum LayerWeights {
    DeltaNet(DeltaNetLayerWeights),
    FullAttn(FullAttnLayerWeights),
}

pub struct BonsaiWeights {
    pub cpu_token_embd: CpuPtq1Embedding,
    pub signs_5120_i32: Vec<i32>,
    pub d_signs_5120: DevMem,
    pub d_signs_6144: DevMem,
    pub d_signs_17408: DevMem,
    pub layers: Vec<LayerWeights>,
    pub output_norm: DevMem,
    pub output_weight: GpuSoaMatrix,
    pub mtp: Option<MtpLayerWeights>,
    pub vram_weights_bytes: usize,
}

fn repack_ptq1_soa_parallel(src_rows: &[u8], n_rows: usize, k_cols: usize, scratch: &mut Vec<u32>) -> Result<()> {
    let nb = k_cols / PTQ1_0_BLOCK_ELEMS;
    if src_rows.len() != n_rows * nb * PTQ1_0_BLOCK_BYTES {
        bail!(
            "PTQ1_0 byte mismatch for ({n_rows}x{k_cols}): got {}",
            src_rows.len()
        );
    }
    let total_words = nb * 7 * n_rows;
    scratch.resize(total_words, 0);
    // Chunk along K-blocks `b` so writes to `scratch[(b*7 + w)*n_rows + r]` are completely disjoint!
    let block_stride = 7 * n_rows;
    scratch
        .par_chunks_mut(block_stride)
        .enumerate()
        .for_each(|(b, dst_blk)| {
            for r in 0..n_rows {
                let off = (r * nb + b) * 28;
                for w in 0..7 {
                    let word = u32::from_le_bytes([
                        src_rows[off + w * 4],
                        src_rows[off + w * 4 + 1],
                        src_rows[off + w * 4 + 2],
                        src_rows[off + w * 4 + 3],
                    ]);
                    dst_blk[w * n_rows + r] = word;
                }
            }
        });
    Ok(())
}

fn upload_raw(api: &Arc<CudaApi>, gguf: &GgufFile, name: &str, expected_type: GgmlType) -> Result<(DevMem, usize)> {
    let info = gguf.tensor(name)?;
    if info.ggml_type != expected_type {
        bail!("tensor {name} expected {:?}, got {:?}", expected_type, info.ggml_type);
    }
    let bytes = gguf.tensor_bytes(info);
    let dev = DevMem::alloc(Arc::clone(api), bytes.len())?;
    dev.copy_h2d(bytes)?;
    Ok((dev, bytes.len()))
}

fn upload_soa(
    api: &Arc<CudaApi>,
    gguf: &GgufFile,
    name: &str,
    had_set: &HashSet<&str>,
    scratch: &mut Vec<u32>,
) -> Result<(GpuSoaMatrix, usize)> {
    let info = gguf.tensor(name)?;
    if info.ggml_type != GgmlType::Ptq1_0 {
        bail!("tensor {name} expected Ptq1_0, got {:?}", info.ggml_type);
    }
    let k_cols = info.dims[0] as usize;
    let n_rows = info.dims[1] as usize;
    let bytes = gguf.tensor_bytes(info);
    repack_ptq1_soa_parallel(bytes, n_rows, k_cols, scratch)?;
    let byte_len = scratch.len() * 4;
    let dev = DevMem::alloc(Arc::clone(api), byte_len)?;
    dev.copy_h2d(unsafe { std::slice::from_raw_parts(scratch.as_ptr() as *const u8, byte_len) })?;
    Ok((
        GpuSoaMatrix {
            d_soa: dev,
            n_rows,
            k_cols,
            use_hadamard: had_set.contains(name),
        },
        byte_len,
    ))
}

fn upload_signs_f32(api: &Arc<CudaApi>, vals: &[i32]) -> Result<(DevMem, usize)> {
    let fvals: Vec<f32> = vals.iter().map(|&v| v as f32).collect();
    let len = fvals.len() * 4;
    let dev = DevMem::alloc(Arc::clone(api), len)?;
    dev.copy_h2d(unsafe { std::slice::from_raw_parts(fvals.as_ptr() as *const u8, len) })?;
    Ok((dev, len))
}

impl BonsaiWeights {
    pub fn load(ctx: &CudaContext, gguf: &GgufFile, load_mtp: bool) -> Result<Self> {
        let api = &ctx.api;
        let cpu_token_embd = CpuPtq1Embedding::from_gguf(gguf)?;
        let had_set: HashSet<&str> = gguf.hadamard.weight_names.iter().map(|s| s.as_str()).collect();
        let signs_5120_i32 = gguf
            .hadamard
            .sign_values_by_width
            .get(&5120)
            .ok_or_else(|| anyhow::anyhow!("missing 5120 hadamard signs"))?
            .clone();
        let s6144 = gguf
            .hadamard
            .sign_values_by_width
            .get(&6144)
            .ok_or_else(|| anyhow::anyhow!("missing 6144 hadamard signs"))?;
        let s17408 = gguf
            .hadamard
            .sign_values_by_width
            .get(&17408)
            .ok_or_else(|| anyhow::anyhow!("missing 17408 hadamard signs"))?;

        let mut total_vram = 0usize;
        let (d_signs_5120, b0) = upload_signs_f32(api, &signs_5120_i32)?;
        let (d_signs_6144, b1) = upload_signs_f32(api, s6144)?;
        let (d_signs_17408, b2) = upload_signs_f32(api, s17408)?;
        total_vram += b0 + b1 + b2;

        let mut scratch = Vec::<u32>::new();
        let mut layers = Vec::with_capacity(64);
        for il in 0..64 {
            let is_full = (il + 1) % 4 == 0;
            if !is_full {
                let (attn_norm, b_an) = upload_raw(api, gguf, &format!("blk.{il}.attn_norm.weight"), GgmlType::F32)?;
                let (attn_qkv, b_qkv) = upload_soa(api, gguf, &format!("blk.{il}.attn_qkv.weight"), &had_set, &mut scratch)?;
                let (attn_gate, b_ag) = upload_soa(api, gguf, &format!("blk.{il}.attn_gate.weight"), &had_set, &mut scratch)?;
                let (ssm_conv1d, b_cv) = upload_raw(api, gguf, &format!("blk.{il}.ssm_conv1d.weight"), GgmlType::F32)?;
                let (ssm_alpha, b_al) = upload_raw(api, gguf, &format!("blk.{il}.ssm_alpha.weight"), GgmlType::F32)?;
                let (ssm_beta, b_be) = upload_raw(api, gguf, &format!("blk.{il}.ssm_beta.weight"), GgmlType::F32)?;
                let (ssm_dt_bias, b_dt) = upload_raw(api, gguf, &format!("blk.{il}.ssm_dt.bias"), GgmlType::F32)?;
                let (ssm_a, b_sa) = upload_raw(api, gguf, &format!("blk.{il}.ssm_a"), GgmlType::F32)?;
                let (ssm_norm, b_sn) = upload_raw(api, gguf, &format!("blk.{il}.ssm_norm.weight"), GgmlType::F32)?;
                let (ssm_out, b_so) = upload_soa(api, gguf, &format!("blk.{il}.ssm_out.weight"), &had_set, &mut scratch)?;
                let (post_attention_norm, b_pn) =
                    upload_raw(api, gguf, &format!("blk.{il}.post_attention_norm.weight"), GgmlType::F32)?;
                let (ffn_gate, b_fg) = upload_soa(api, gguf, &format!("blk.{il}.ffn_gate.weight"), &had_set, &mut scratch)?;
                let (ffn_up, b_fu) = upload_soa(api, gguf, &format!("blk.{il}.ffn_up.weight"), &had_set, &mut scratch)?;
                let (ffn_down, b_fd) = upload_soa(api, gguf, &format!("blk.{il}.ffn_down.weight"), &had_set, &mut scratch)?;
                total_vram += b_an + b_qkv + b_ag + b_cv + b_al + b_be + b_dt + b_sa + b_sn + b_so + b_pn + b_fg + b_fu + b_fd;
                layers.push(LayerWeights::DeltaNet(DeltaNetLayerWeights {
                    attn_norm,
                    attn_qkv,
                    attn_gate,
                    ssm_conv1d,
                    ssm_alpha,
                    ssm_beta,
                    ssm_dt_bias,
                    ssm_a,
                    ssm_norm,
                    ssm_out,
                    post_attention_norm,
                    ffn_gate,
                    ffn_up,
                    ffn_down,
                }));
            } else {
                let (attn_norm, b_an) = upload_raw(api, gguf, &format!("blk.{il}.attn_norm.weight"), GgmlType::F32)?;
                let (attn_q, b_q) = upload_soa(api, gguf, &format!("blk.{il}.attn_q.weight"), &had_set, &mut scratch)?;
                let (attn_k, b_k) = upload_soa(api, gguf, &format!("blk.{il}.attn_k.weight"), &had_set, &mut scratch)?;
                let (attn_v, b_v) = upload_soa(api, gguf, &format!("blk.{il}.attn_v.weight"), &had_set, &mut scratch)?;
                let (attn_q_norm, b_qn) = upload_raw(api, gguf, &format!("blk.{il}.attn_q_norm.weight"), GgmlType::F32)?;
                let (attn_k_norm, b_kn) = upload_raw(api, gguf, &format!("blk.{il}.attn_k_norm.weight"), GgmlType::F32)?;
                let (attn_output, b_ao) = upload_soa(api, gguf, &format!("blk.{il}.attn_output.weight"), &had_set, &mut scratch)?;
                let (post_attention_norm, b_pn) =
                    upload_raw(api, gguf, &format!("blk.{il}.post_attention_norm.weight"), GgmlType::F32)?;
                let (ffn_gate, b_fg) = upload_soa(api, gguf, &format!("blk.{il}.ffn_gate.weight"), &had_set, &mut scratch)?;
                let (ffn_up, b_fu) = upload_soa(api, gguf, &format!("blk.{il}.ffn_up.weight"), &had_set, &mut scratch)?;
                let (ffn_down, b_fd) = upload_soa(api, gguf, &format!("blk.{il}.ffn_down.weight"), &had_set, &mut scratch)?;
                total_vram += b_an + b_q + b_k + b_v + b_qn + b_kn + b_ao + b_pn + b_fg + b_fu + b_fd;
                layers.push(LayerWeights::FullAttn(FullAttnLayerWeights {
                    attn_norm,
                    attn_q,
                    attn_k,
                    attn_v,
                    attn_q_norm,
                    attn_k_norm,
                    attn_output,
                    post_attention_norm,
                    ffn_gate,
                    ffn_up,
                    ffn_down,
                }));
            }
        }

        let (output_norm, b_on) = upload_raw(api, gguf, "output_norm.weight", GgmlType::F32)?;
        let (output_weight, b_ow) = upload_soa(api, gguf, "output.weight", &had_set, &mut scratch)?;
        total_vram += b_on + b_ow;

        let mtp = if load_mtp && gguf.tensor("blk.64.nextn.eh_proj.weight").is_ok() {
            let (enorm, b1) = upload_raw(api, gguf, "blk.64.nextn.enorm.weight", GgmlType::F32)?;
            let (hnorm, b2) = upload_raw(api, gguf, "blk.64.nextn.hnorm.weight", GgmlType::F32)?;
            let (eh_proj, b3) = upload_raw(api, gguf, "blk.64.nextn.eh_proj.weight", GgmlType::Q4_0)?;
            let (attn_norm, b4) = upload_raw(api, gguf, "blk.64.attn_norm.weight", GgmlType::F32)?;
            let (attn_q, b5) = upload_raw(api, gguf, "blk.64.attn_q.weight", GgmlType::Q4_0)?;
            let (attn_k, b6) = upload_raw(api, gguf, "blk.64.attn_k.weight", GgmlType::Q4_0)?;
            let (attn_v, b7) = upload_raw(api, gguf, "blk.64.attn_v.weight", GgmlType::Q4_0)?;
            let (attn_q_norm, b8) = upload_raw(api, gguf, "blk.64.attn_q_norm.weight", GgmlType::F32)?;
            let (attn_k_norm, b9) = upload_raw(api, gguf, "blk.64.attn_k_norm.weight", GgmlType::F32)?;
            let (attn_output, b10) = upload_raw(api, gguf, "blk.64.attn_output.weight", GgmlType::Q4_0)?;
            let (post_attention_norm, b11) =
                upload_raw(api, gguf, "blk.64.post_attention_norm.weight", GgmlType::F32)?;
            let (ffn_gate, b12) = upload_raw(api, gguf, "blk.64.ffn_gate.weight", GgmlType::Q4_0)?;
            let (ffn_up, b13) = upload_raw(api, gguf, "blk.64.ffn_up.weight", GgmlType::Q4_0)?;
            let (ffn_down, b14) = upload_raw(api, gguf, "blk.64.ffn_down.weight", GgmlType::Q4_0)?;
            let (shared_head_norm, b15) =
                upload_raw(api, gguf, "blk.64.nextn.shared_head_norm.weight", GgmlType::F32)?;
            total_vram += b1 + b2 + b3 + b4 + b5 + b6 + b7 + b8 + b9 + b10 + b11 + b12 + b13 + b14 + b15;
            Some(MtpLayerWeights {
                enorm,
                hnorm,
                eh_proj,
                attn_norm,
                attn_q,
                attn_k,
                attn_v,
                attn_q_norm,
                attn_k_norm,
                attn_output,
                post_attention_norm,
                ffn_gate,
                ffn_up,
                ffn_down,
                shared_head_norm,
            })
        } else {
            None
        };

        Ok(Self {
            cpu_token_embd,
            signs_5120_i32,
            d_signs_5120,
            d_signs_6144,
            d_signs_17408,
            layers,
            output_norm,
            output_weight,
            mtp,
            vram_weights_bytes: total_vram,
        })
    }
}

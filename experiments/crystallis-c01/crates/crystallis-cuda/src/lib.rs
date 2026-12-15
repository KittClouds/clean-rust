pub mod arith;
pub mod tensor_crystal;

use std::collections::HashMap;
use std::env;
use std::ffi::{c_char, c_int, c_uint, c_void, CStr, CString};
use std::fs;
use std::path::{Path, PathBuf};
use std::ptr;
use std::sync::Arc;
use std::time::Instant;

use half::f16;
use libloading::Library;
use serde::{Deserialize, Serialize};

use crystallis_core::{
    ATTN_SCALE, F32LayerWeights, HIDDEN_SIZE, INTERMEDIATE_SIZE, JinaFp16Checkpoint,
    NUM_HEADS, NUM_LAYERS, RMS_EPS,
};
use crystallis_quant::{QuantizedLinear, SignedBlockHadamard};

const CUDA_MEMCPY_HOST_TO_DEVICE: c_int = 1;
const CUDA_MEMCPY_DEVICE_TO_HOST: c_int = 2;
const CUDA_STREAM_NON_BLOCKING: c_uint = 1;
const CUDA_STREAM_CAPTURE_MODE_GLOBAL: c_int = 0;
const CU_DEVICE_ATTRIBUTE_COMPUTE_CAPABILITY_MAJOR: c_int = 75;
const CU_DEVICE_ATTRIBUTE_COMPUTE_CAPABILITY_MINOR: c_int = 76;
const CU_DEVICE_ATTRIBUTE_MULTIPROCESSOR_COUNT: c_int = 16;

const DEFAULT_WS_TOKENS: usize = 4096;
const CUDA_GRAPH_MAX_TOKENS: usize = 1024;
const CUDA_GRAPH_MAX_BATCH: usize = 32;

const CRYSTALLIS_CUDA_SRC: &str = r#"
__device__ __forceinline__ float h2f(unsigned short h) {
    float f;
    asm("cvt.f32.f16 %0, %1;" : "=f"(f) : "h"(h));
    return f;
}

__device__ __forceinline__ unsigned short f2h(float f) {
    unsigned short h;
    asm("cvt.rn.f16.f32 %0, %1;" : "=h"(h) : "f"(f));
    return h;
}

__device__ __forceinline__ float warp_sum(float val) {
    val += __shfl_xor_sync(0xffffffffu, val, 16);
    val += __shfl_xor_sync(0xffffffffu, val, 8);
    val += __shfl_xor_sync(0xffffffffu, val, 4);
    val += __shfl_xor_sync(0xffffffffu, val, 2);
    val += __shfl_xor_sync(0xffffffffu, val, 1);
    return val;
}

// 1. Gather FP16 device embeddings -> residual[T, 768] + RMSNorm -> normed[T, 768] + fused D*FWHT256 -> normed_rot[T, 768]
// Grid: (total_tokens), Block: 256 threads (each thread handles 3 elems: c0, c1=c0+256, c2=c0+512, matching the 3x256 blocks!).
extern "C" __global__ void crystallis_embed_rmsnorm_fwht256(
    const int* __restrict__ flat_ids,
    const unsigned short* __restrict__ embed_table,
    const unsigned short* __restrict__ norm_weight,
    const float* __restrict__ signs_768,
    unsigned short* __restrict__ residual_out,
    unsigned short* __restrict__ normed_rot_out,
    int total_tokens,
    float eps
) {
    int t = blockIdx.x;
    if (t >= total_tokens) return;
    int tid = threadIdx.x;
    int tok_id = flat_ids[t];
    const unsigned short* emb = embed_table + ((long long)tok_id) * 768LL;

    int c0 = tid;
    int c1 = tid + 256;
    int c2 = tid + 512;

    unsigned short h0 = emb[c0];
    unsigned short h1 = emb[c1];
    unsigned short h2 = emb[c2];

    unsigned short* res_row = residual_out + ((long long)t) * 768LL;
    res_row[c0] = h0;
    res_row[c1] = h1;
    res_row[c2] = h2;

    float f0 = h2f(h0);
    float f1 = h2f(h1);
    float f2 = h2f(h2);
    float sq = warp_sum(f0 * f0 + f1 * f1 + f2 * f2);

    __shared__ float warp_sums[8];
    __shared__ float smem[768];
    int wid = tid >> 5;
    int lane = tid & 31;
    if (lane == 0) warp_sums[wid] = sq;
    __syncthreads();

    if (wid == 0) {
        float tot = (lane < 8) ? warp_sums[lane] : 0.0f;
        tot = warp_sum(tot);
        if (lane == 0) warp_sums[0] = rsqrtf(tot * (1.0f / 768.0f) + eps);
    }
    __syncthreads();
    float inv = warp_sums[0];

    // Normalized activations multiplied by Hadamard signs D_j directly into shared memory for 3x FWHT-256!
    smem[c0] = (f0 * inv * h2f(norm_weight[c0])) * signs_768[c0];
    smem[c1] = (f1 * inv * h2f(norm_weight[c1])) * signs_768[c1];
    smem[c2] = (f2 * inv * h2f(norm_weight[c2])) * signs_768[c2];
    __syncthreads();

    // Parallel 3x FWHT-256 across 128 pairs per block (threads 0..127 do pairs, wait: 256 threads can run 3 chunks simultaneously with 0 divergence using chunks!)
    for (int h = 1; h < 256; h <<= 1) {
        if (tid < 128) {
            int grp = tid / h;
            int off = tid - grp * h;
            int i0 = grp * (2 * h) + off;
            int i1 = i0 + h;
            float a0 = smem[i0],       b0 = smem[i1];
            float a1 = smem[256 + i0], b1 = smem[256 + i1];
            float a2 = smem[512 + i0], b2 = smem[512 + i1];
            smem[i0] = a0 + b0; smem[i1] = a0 - b0;
            smem[256 + i0] = a1 + b1; smem[256 + i1] = a1 - b1;
            smem[512 + i0] = a2 + b2; smem[512 + i1] = a2 - b2;
        }
        __syncthreads();
    }

    unsigned short* nrm_row = normed_rot_out + ((long long)t) * 768LL;
    const float inv16 = 1.0f / 16.0f;
    nrm_row[c0] = f2h(smem[c0] * inv16);
    nrm_row[c1] = f2h(smem[c1] * inv16);
    nrm_row[c2] = f2h(smem[c2] * inv16);
}

// Host-pinned pre-gathered FP16 embeddings version: residual_in already uploaded from host!
extern "C" __global__ void crystallis_hostemb_rmsnorm_fwht256(
    const unsigned short* __restrict__ residual,
    const unsigned short* __restrict__ norm_weight,
    const float* __restrict__ signs_768,
    unsigned short* __restrict__ normed_rot_out,
    int total_tokens,
    float eps
) {
    int t = blockIdx.x;
    if (t >= total_tokens) return;
    int tid = threadIdx.x;
    int c0 = tid, c1 = tid + 256, c2 = tid + 512;
    const unsigned short* res_row = residual + ((long long)t) * 768LL;
    float f0 = h2f(res_row[c0]), f1 = h2f(res_row[c1]), f2 = h2f(res_row[c2]);
    float sq = warp_sum(f0 * f0 + f1 * f1 + f2 * f2);

    __shared__ float warp_sums[8];
    __shared__ float smem[768];
    int wid = tid >> 5, lane = tid & 31;
    if (lane == 0) warp_sums[wid] = sq;
    __syncthreads();
    if (wid == 0) {
        float tot = (lane < 8) ? warp_sums[lane] : 0.0f;
        tot = warp_sum(tot);
        if (lane == 0) warp_sums[0] = rsqrtf(tot * (1.0f / 768.0f) + eps);
    }
    __syncthreads();
    float inv = warp_sums[0];
    smem[c0] = (f0 * inv * h2f(norm_weight[c0])) * signs_768[c0];
    smem[c1] = (f1 * inv * h2f(norm_weight[c1])) * signs_768[c1];
    smem[c2] = (f2 * inv * h2f(norm_weight[c2])) * signs_768[c2];
    __syncthreads();

    for (int h = 1; h < 256; h <<= 1) {
        if (tid < 128) {
            int grp = tid / h;
            int off = tid - grp * h;
            int i0 = grp * (2 * h) + off;
            int i1 = i0 + h;
            float a0 = smem[i0], b0 = smem[i1];
            float a1 = smem[256 + i0], b1 = smem[256 + i1];
            float a2 = smem[512 + i0], b2 = smem[512 + i1];
            smem[i0] = a0 + b0; smem[i1] = a0 - b0;
            smem[256 + i0] = a1 + b1; smem[256 + i1] = a1 - b1;
            smem[512 + i0] = a2 + b2; smem[512 + i1] = a2 - b2;
        }
        __syncthreads();
    }
    unsigned short* nrm_row = normed_rot_out + ((long long)t) * 768LL;
    const float inv16 = 1.0f / 16.0f;
    nrm_row[c0] = f2h(smem[c0] * inv16);
    nrm_row[c1] = f2h(smem[c1] * inv16);
    nrm_row[c2] = f2h(smem[c2] * inv16);
}

// 2. Standalone 256-pt signed FWHT over dim=768 (3 chunks) or dim=3072 (12 chunks)
// Grid: (total_tokens, dim / 256), Block: 128 threads.
extern "C" __global__ void crystallis_signs_fwht256(
    const unsigned short* __restrict__ x_in,
    const float* __restrict__ signs,
    unsigned short* __restrict__ x_out,
    int dim
) {
    int t = blockIdx.x;
    int chunk = blockIdx.y;
    int tid = threadIdx.x; // 0..127
    int base = chunk * 256;
    long long row_off = ((long long)t) * dim + base;

    __shared__ float smem[256];
    int i0 = tid;
    int i1 = tid + 128;
    smem[i0] = h2f(x_in[row_off + i0]) * signs[base + i0];
    smem[i1] = h2f(x_in[row_off + i1]) * signs[base + i1];
    __syncthreads();

    for (int h = 1; h < 256; h <<= 1) {
        int grp = tid / h;
        int off = tid - grp * h;
        int idx0 = grp * (2 * h) + off;
        int idx1 = idx0 + h;
        float a = smem[idx0];
        float b = smem[idx1];
        __syncthreads();
        smem[idx0] = a + b;
        smem[idx1] = a - b;
        __syncthreads();
    }
    const float inv16 = 1.0f / 16.0f;
    x_out[row_off + i0] = f2h(smem[i0] * inv16);
    x_out[row_off + i1] = f2h(smem[i1] * inv16);
}

// 3. Fused skip_rmsnorm + signed FWHT-256 (eliminates extra launch before QKV and GateUp!)
extern "C" __global__ void crystallis_skip_rmsnorm_fwht256(
    unsigned short* __restrict__ residual,
    const unsigned short* __restrict__ delta,
    const unsigned short* __restrict__ weight,
    const float* __restrict__ signs_768,
    unsigned short* __restrict__ normed_rot_out,
    int total_tokens,
    float eps
) {
    int t = blockIdx.x;
    if (t >= total_tokens) return;
    int tid = threadIdx.x;
    long long base = ((long long)t) * 768LL;
    int c0 = tid, c1 = tid + 256, c2 = tid + 512;

    float f0 = h2f(residual[base + c0]) + h2f(delta[base + c0]);
    float f1 = h2f(residual[base + c1]) + h2f(delta[base + c1]);
    float f2 = h2f(residual[base + c2]) + h2f(delta[base + c2]);
    unsigned short r0 = f2h(f0), r1 = f2h(f1), r2 = f2h(f2);
    residual[base + c0] = r0;
    residual[base + c1] = r1;
    residual[base + c2] = r2;
    f0 = h2f(r0); f1 = h2f(r1); f2 = h2f(r2);

    float sq = warp_sum(f0 * f0 + f1 * f1 + f2 * f2);
    __shared__ float warp_sums[8];
    __shared__ float smem[768];
    int wid = tid >> 5, lane = tid & 31;
    if (lane == 0) warp_sums[wid] = sq;
    __syncthreads();
    if (wid == 0) {
        float tot = (lane < 8) ? warp_sums[lane] : 0.0f;
        tot = warp_sum(tot);
        if (lane == 0) warp_sums[0] = rsqrtf(tot * (1.0f / 768.0f) + eps);
    }
    __syncthreads();
    float inv = warp_sums[0];

    smem[c0] = (f0 * inv * h2f(weight[c0])) * signs_768[c0];
    smem[c1] = (f1 * inv * h2f(weight[c1])) * signs_768[c1];
    smem[c2] = (f2 * inv * h2f(weight[c2])) * signs_768[c2];
    __syncthreads();

    for (int h = 1; h < 256; h <<= 1) {
        if (tid < 128) {
            int grp = tid / h;
            int off = tid - grp * h;
            int i0 = grp * (2 * h) + off;
            int i1 = i0 + h;
            float a0 = smem[i0], b0 = smem[i1];
            float a1 = smem[256 + i0], b1 = smem[256 + i1];
            float a2 = smem[512 + i0], b2 = smem[512 + i1];
            smem[i0] = a0 + b0; smem[i1] = a0 - b0;
            smem[256 + i0] = a1 + b1; smem[256 + i1] = a1 - b1;
            smem[512 + i0] = a2 + b2; smem[512 + i1] = a2 - b2;
        }
        __syncthreads();
    }
    const float inv16 = 1.0f / 16.0f;
    normed_rot_out[base + c0] = f2h(smem[c0] * inv16);
    normed_rot_out[base + c1] = f2h(smem[c1] * inv16);
    normed_rot_out[base + c2] = f2h(smem[c2] * inv16);
}

// 4. Representation-Native Coalesced SoA 4-Bit Codebook GEMM (Tiles up to 8 token rows per CTA!)
// Weight SoA layout for [out_dim, in_dim] with group_size=256 (ng = in_dim / 256):
// - `w_u32`: [ng, out_dim, 32] -> word `u` in [0..31] holds weights `8*u .. 8*u+7` of group `g`, output row `n`!
//   Within each warp of 32 threads (`lane = 0..31`), thread `lane` reads word `u = lane` for output row `n`!
//   And `w_scales`: [ng, out_dim] FP16.
// Notice EVERY warp loads 32 contiguous uint32 (= 128 bytes = 1 exact cacheline) for one (group g, out_row n)!
// For `M` tokens (t_block = 0..ceil(M/8)), up to 8 tokens are staged in SMEM `x_smem[8][256]` per group g!
// Grid: (ceil(out_dim / 4), ceil(total_tokens / 8)), Block: 128 threads (4 warps -> 4 output rows/CTA).
extern "C" __global__ void crystallis_q4_soa_gemm_f16(
    const unsigned int* __restrict__ w_u32,    // [ng, out_dim, 32]
    const unsigned short* __restrict__ w_sc,   // [ng, out_dim]
    const float* __restrict__ centroids16,     // [16]
    const unsigned short* __restrict__ x_rot,  // [total_tokens, in_dim]
    unsigned short* __restrict__ y_out,        // [total_tokens, out_dim]
    int total_tokens,
    int out_dim,
    int in_dim
) {
    int wid = threadIdx.x >> 5;   // 0..3
    int lane = threadIdx.x & 31;  // 0..31
    int n = blockIdx.x * 4 + wid;
    int t_base = blockIdx.y * 8;
    int t_count = total_tokens - t_base;
    if (t_count > 8) t_count = 8;
    int ng = in_dim >> 8; // in_dim / 256

    __shared__ float c_lut[16];
    if (threadIdx.x < 16) c_lut[threadIdx.x] = centroids16[threadIdx.x];

    __shared__ float x_tile[8][256];

    float acc[8] = {0.f, 0.f, 0.f, 0.f, 0.f, 0.f, 0.f, 0.f};

    for (int g = 0; g < ng; ++g) {
        // Load up to 8 tokens x 256 coords cooperatively across all 128 threads (2 coords/thread per token)
        int k_off = g * 256;
        for (int ti = 0; ti < t_count; ++ti) {
            long long xb = ((long long)(t_base + ti)) * in_dim + k_off;
            x_tile[ti][threadIdx.x]       = h2f(x_rot[xb + threadIdx.x]);
            x_tile[ti][threadIdx.x + 128] = h2f(x_rot[xb + threadIdx.x + 128]);
        }
        __syncthreads();

        if (n < out_dim) {
            long long sc_idx = ((long long)g) * out_dim + n;
            float sc = h2f(w_sc[sc_idx]);
            unsigned int packed = w_u32[sc_idx * 32LL + lane];
            int cbase = lane * 8;

            float w0 = sc * c_lut[packed & 0xF];
            float w1 = sc * c_lut[(packed >> 4) & 0xF];
            float w2 = sc * c_lut[(packed >> 8) & 0xF];
            float w3 = sc * c_lut[(packed >> 12) & 0xF];
            float w4 = sc * c_lut[(packed >> 16) & 0xF];
            float w5 = sc * c_lut[(packed >> 20) & 0xF];
            float w6 = sc * c_lut[(packed >> 24) & 0xF];
            float w7 = sc * c_lut[(packed >> 28) & 0xF];

            for (int ti = 0; ti < t_count; ++ti) {
                const float* xr = &x_tile[ti][cbase];
                acc[ti] += w0 * xr[0] + w1 * xr[1] + w2 * xr[2] + w3 * xr[3]
                         + w4 * xr[4] + w5 * xr[5] + w6 * xr[6] + w7 * xr[7];
            }
        }
        __syncthreads();
    }

    if (n < out_dim) {
        for (int ti = 0; ti < t_count; ++ti) {
            float sum = warp_sum(acc[ti]);
            if (lane == 0) {
                y_out[((long long)(t_base + ti)) * out_dim + n] = f2h(sum);
            }
        }
    }
}

// Reused Donor Kernels from Sovereign EuroBERT (RoPE, varlen FlashAttention, SwiGLU, final_pool_mrl_l2norm)
extern "C" __global__ void rope_qk_inplace(
    unsigned short* __restrict__ qkv,
    const int* __restrict__ pos_ids,
    const unsigned short* __restrict__ cos_cache,
    const unsigned short* __restrict__ sin_cache,
    int total_tokens
) {
    int t = blockIdx.x, h = blockIdx.y;
    if (t >= total_tokens) return;
    int tid = threadIdx.x, is_k = tid >> 5, i = tid & 31, pos = pos_ids[t];
    float c = h2f(cos_cache[((long long)pos) * 32LL + i]);
    float s = h2f(sin_cache[((long long)pos) * 32LL + i]);
    long long base = ((long long)t) * 2304LL + (long long)(is_k * 768 + h * 64);
    float x0 = h2f(qkv[base + i]), x1 = h2f(qkv[base + 32 + i]);
    qkv[base + i] = f2h(x0 * c - x1 * s);
    qkv[base + 32 + i] = f2h(x0 * s + x1 * c);
}

extern "C" __global__ void varlen_flash_attn(
    const unsigned short* __restrict__ qkv,
    const int* __restrict__ seq_of_tok,
    const int* __restrict__ cu_seqlens,
    unsigned short* __restrict__ attn_out,
    int total_tokens,
    float scale
) {
    int t = blockIdx.x;
    if (t >= total_tokens) return;
    int wid = threadIdx.x >> 5, lane = threadIdx.x & 31, h = blockIdx.y * 4 + wid;
    if (h >= 12) return;
    int s_idx = seq_of_tok[t];
    if (s_idx < 0) return;
    int s_start = cu_seqlens[s_idx], s_end = cu_seqlens[s_idx + 1];
    int d0 = lane, d1 = lane + 32;
    long long q_base = ((long long)t) * 2304LL + (long long)(h * 64);
    float q0 = h2f(qkv[q_base + d0]) * scale, q1 = h2f(qkv[q_base + d1]) * scale;
    float m_i = -1e30f, l_i = 0.0f, acc0 = 0.0f, acc1 = 0.0f;
    long long h_kv = (long long)(h * 64);
    for (int kt = s_start; kt < s_end; ++kt) {
        long long k_base = ((long long)kt) * 2304LL + 768LL + h_kv;
        float score = warp_sum(q0 * h2f(qkv[k_base + d0]) + q1 * h2f(qkv[k_base + d1]));
        float m_new = fmaxf(m_i, score);
        float exp_old = expf(m_i - m_new), exp_p = expf(score - m_new);
        l_i = l_i * exp_old + exp_p;
        long long v_base = ((long long)kt) * 2304LL + 1536LL + h_kv;
        acc0 = acc0 * exp_old + exp_p * h2f(qkv[v_base + d0]);
        acc1 = acc1 * exp_old + exp_p * h2f(qkv[v_base + d1]);
        m_i = m_new;
    }
    float inv_l = (l_i > 0.0f) ? (1.0f / l_i) : 0.0f;
    long long o_base = ((long long)t) * 768LL + (long long)(h * 64);
    attn_out[o_base + d0] = f2h(acc0 * inv_l);
    attn_out[o_base + d1] = f2h(acc1 * inv_l);
}

extern "C" __global__ void fused_swiglu(
    const unsigned short* __restrict__ gate_up,
    unsigned short* __restrict__ mlp_mid,
    int total_tokens
) {
    int t = blockIdx.x;
    if (t >= total_tokens) return;
    int j = blockIdx.y * 256 + threadIdx.x;
    if (j >= 3072) return;
    long long gu_base = ((long long)t) * 6144LL;
    float g = h2f(gate_up[gu_base + j]);
    float u = h2f(gate_up[gu_base + 3072 + j]);
    float sig = 1.0f / (1.0f + expf(-g));
    mlp_mid[((long long)t) * 3072LL + j] = f2h((g * sig) * u);
}

extern "C" __global__ void final_pool_mrl_l2norm(
    const unsigned short* __restrict__ residual,
    const unsigned short* __restrict__ delta,
    const unsigned short* __restrict__ weight,
    const int* __restrict__ cu_seqlens,
    float* __restrict__ out,
    int batch_len,
    int target_dim,
    float eps
) {
    int b = blockIdx.x;
    if (b >= batch_len) return;
    int tid = threadIdx.x;
    int last_tok = cu_seqlens[b + 1] - 1;
    long long base = ((long long)last_tok) * 768LL;
    int c0 = tid, c1 = tid + 256, c2 = tid + 512;
    float f0 = h2f(f2h(h2f(residual[base + c0]) + h2f(delta[base + c0])));
    float f1 = h2f(f2h(h2f(residual[base + c1]) + h2f(delta[base + c1])));
    float f2 = h2f(f2h(h2f(residual[base + c2]) + h2f(delta[base + c2])));
    float sq = warp_sum(f0 * f0 + f1 * f1 + f2 * f2);
    __shared__ float warp_sums[8];
    int wid = tid >> 5, lane = tid & 31;
    if (lane == 0) warp_sums[wid] = sq;
    __syncthreads();
    if (wid == 0) {
        float tot = (lane < 8) ? warp_sums[lane] : 0.0f;
        tot = warp_sum(tot);
        if (lane == 0) warp_sums[0] = rsqrtf(tot * (1.0f / 768.0f) + eps);
    }
    __syncthreads();
    float inv = warp_sums[0];
    float v0 = h2f(f2h(f0 * inv * h2f(weight[c0])));
    float v1 = h2f(f2h(f1 * inv * h2f(weight[c1])));
    float v2 = h2f(f2h(f2 * inv * h2f(weight[c2])));
    float mrl_sq = 0.0f;
    if (c0 < target_dim) mrl_sq += v0 * v0;
    if (c1 < target_dim) mrl_sq += v1 * v1;
    if (c2 < target_dim) mrl_sq += v2 * v2;
    mrl_sq = warp_sum(mrl_sq);
    if (lane == 0) warp_sums[wid] = mrl_sq;
    __syncthreads();
    if (wid == 0) {
        float tot = (lane < 8) ? warp_sums[lane] : 0.0f;
        tot = warp_sum(tot);
        if (lane == 0) warp_sums[0] = rsqrtf(fmaxf(tot, 1e-24f));
    }
    __syncthreads();
    float inv_l2 = warp_sums[0];
    long long o_base = ((long long)b) * target_dim;
    if (c0 < target_dim) out[o_base + c0] = v0 * inv_l2;
    if (c1 < target_dim) out[o_base + c1] = v1 * inv_l2;
    if (c2 < target_dim) out[o_base + c2] = v2 * inv_l2;
}
"#;

type _CuContext = *mut c_void;
type CuModule = *mut c_void;
type CuFunction = *mut c_void;
type CudaStream = *mut c_void;
type CudaGraph = *mut c_void;
type CudaGraphExec = *mut c_void;
type NvrtcProgram = *mut c_void;
type CuDevicePtr = u64;

#[derive(Debug, thiserror::Error)]
pub enum CrystallisCudaError {
    #[error("CUDA error: {0}")]
    Cuda(String),
}

struct CudaApi {
    _driver: Library,
    _cudart: Library,
    _nvrtc: Library,
    cu_device_get_attribute: unsafe extern "C" fn(*mut c_int, c_int, c_int) -> c_int,
    cu_module_load_data: unsafe extern "C" fn(*mut CuModule, *const c_void) -> c_int,
    cu_module_unload: unsafe extern "C" fn(CuModule) -> c_int,
    cu_module_get_function: unsafe extern "C" fn(*mut CuFunction, CuModule, *const c_char) -> c_int,
    cu_launch_kernel: unsafe extern "C" fn(
        CuFunction, c_uint, c_uint, c_uint, c_uint, c_uint, c_uint, c_uint, CudaStream, *mut *mut c_void, *mut *mut c_void,
    ) -> c_int,
    _cuda_set_device: unsafe extern "C" fn(c_int) -> c_int,
    cuda_mem_get_info: unsafe extern "C" fn(*mut usize, *mut usize) -> c_int,
    cuda_malloc: unsafe extern "C" fn(*mut *mut c_void, usize) -> c_int,
    cuda_free: unsafe extern "C" fn(*mut c_void) -> c_int,
    cuda_malloc_host: unsafe extern "C" fn(*mut *mut c_void, usize) -> c_int,
    cuda_free_host: unsafe extern "C" fn(*mut c_void) -> c_int,
    cuda_memcpy: unsafe extern "C" fn(*mut c_void, *const c_void, usize, c_int) -> c_int,
    cuda_memcpy_async: unsafe extern "C" fn(*mut c_void, *const c_void, usize, c_int, CudaStream) -> c_int,
    cuda_stream_create_with_flags: unsafe extern "C" fn(*mut CudaStream, c_uint) -> c_int,
    cuda_stream_destroy: unsafe extern "C" fn(CudaStream) -> c_int,
    cuda_stream_synchronize: unsafe extern "C" fn(CudaStream) -> c_int,
    cuda_stream_begin_capture: unsafe extern "C" fn(CudaStream, c_int) -> c_int,
    cuda_stream_end_capture: unsafe extern "C" fn(CudaStream, *mut CudaGraph) -> c_int,
    cuda_graph_instantiate_with_flags: unsafe extern "C" fn(*mut CudaGraphExec, CudaGraph, u64) -> c_int,
    cuda_graph_launch: unsafe extern "C" fn(CudaGraphExec, CudaStream) -> c_int,
    cuda_graph_destroy: unsafe extern "C" fn(CudaGraph) -> c_int,
    cuda_graph_exec_destroy: unsafe extern "C" fn(CudaGraphExec) -> c_int,
    nvrtc_create_program: unsafe extern "C" fn(*mut NvrtcProgram, *const c_char, *const c_char, c_int, *const *const c_char, *const *const c_char) -> c_int,
    nvrtc_compile_program: unsafe extern "C" fn(NvrtcProgram, c_int, *const *const c_char) -> c_int,
    nvrtc_get_ptx_size: unsafe extern "C" fn(NvrtcProgram, *mut usize) -> c_int,
    nvrtc_get_ptx: unsafe extern "C" fn(NvrtcProgram, *mut c_char) -> c_int,
    nvrtc_get_program_log_size: unsafe extern "C" fn(NvrtcProgram, *mut usize) -> c_int,
    nvrtc_get_program_log: unsafe extern "C" fn(NvrtcProgram, *mut c_char) -> c_int,
    nvrtc_destroy_program: unsafe extern "C" fn(*mut NvrtcProgram) -> c_int,
}

fn find_cuda_lib_dir() -> Option<PathBuf> {
    let mut cands = Vec::new();
    if let Ok(d) = env::var("PHOENIX_CUDA_LIB_DIR") { cands.push(PathBuf::from(d)); }
    if let Ok(d) = env::var("CUDA_PATH") { cands.push(PathBuf::from(d).join("bin")); }
    if let Ok(la) = env::var("LOCALAPPDATA") {
        let base = PathBuf::from(la).join("Programs").join("Python");
        if let Ok(ents) = fs::read_dir(base) {
            for e in ents.flatten() {
                cands.push(e.path().join("Lib").join("site-packages").join("torch").join("lib"));
            }
        }
    }
    cands.into_iter().find(|d| d.join("cudart64_12.dll").is_file() && d.join("nvrtc64_120_0.dll").is_file())
}

impl CudaApi {
    fn load() -> Result<Self, CrystallisCudaError> {
        if let Some(dir) = find_cuda_lib_dir() {
            let ds = dir.to_string_lossy();
            let cur = env::var_os("PATH").unwrap_or_default().to_string_lossy().into_owned();
            if !cur.contains(ds.as_ref()) {
                unsafe { env::set_var("PATH", format!("{ds};{cur}")) };
            }
        }
        unsafe {
            let driver = Library::new("nvcuda.dll").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?;
            let cudart = Library::new("cudart64_12.dll").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?;
            let nvrtc = Library::new("nvrtc64_120_0.dll").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?;
            let cu_init: unsafe extern "C" fn(c_uint) -> c_int = *driver.get(b"cuInit\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?;
            let rc = cu_init(0);
            if rc != 0 { return Err(CrystallisCudaError::Cuda(format!("cuInit={rc}"))); }
            let cuda_set_device: unsafe extern "C" fn(c_int) -> c_int = *cudart.get(b"cudaSetDevice\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?;
            let rc = cuda_set_device(0);
            if rc != 0 { return Err(CrystallisCudaError::Cuda(format!("cudaSetDevice={rc}"))); }
            // Ensure primary context active via cudaFree(0)
            let cuda_free: unsafe extern "C" fn(*mut c_void) -> c_int = *cudart.get(b"cudaFree\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?;
            let _ = cuda_free(ptr::null_mut());

            Ok(Self {
                cu_device_get_attribute: *driver.get(b"cuDeviceGetAttribute\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                cu_module_load_data: *driver.get(b"cuModuleLoadData\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                cu_module_unload: *driver.get(b"cuModuleUnload\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                cu_module_get_function: *driver.get(b"cuModuleGetFunction\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                cu_launch_kernel: *driver.get(b"cuLaunchKernel\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                _cuda_set_device: cuda_set_device,
                cuda_mem_get_info: *cudart.get(b"cudaMemGetInfo\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                cuda_malloc: *cudart.get(b"cudaMalloc\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                cuda_free,
                cuda_malloc_host: *cudart.get(b"cudaMallocHost\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                cuda_free_host: *cudart.get(b"cudaFreeHost\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                cuda_memcpy: *cudart.get(b"cudaMemcpy\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                cuda_memcpy_async: *cudart.get(b"cudaMemcpyAsync\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                cuda_stream_create_with_flags: *cudart.get(b"cudaStreamCreateWithFlags\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                cuda_stream_destroy: *cudart.get(b"cudaStreamDestroy\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                cuda_stream_synchronize: *cudart.get(b"cudaStreamSynchronize\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                cuda_stream_begin_capture: *cudart.get(b"cudaStreamBeginCapture\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                cuda_stream_end_capture: *cudart.get(b"cudaStreamEndCapture\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                cuda_graph_instantiate_with_flags: *cudart.get(b"cudaGraphInstantiateWithFlags\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                cuda_graph_launch: *cudart.get(b"cudaGraphLaunch\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                cuda_graph_destroy: *cudart.get(b"cudaGraphDestroy\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                cuda_graph_exec_destroy: *cudart.get(b"cudaGraphExecDestroy\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                nvrtc_create_program: *nvrtc.get(b"nvrtcCreateProgram\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                nvrtc_compile_program: *nvrtc.get(b"nvrtcCompileProgram\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                nvrtc_get_ptx_size: *nvrtc.get(b"nvrtcGetPTXSize\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                nvrtc_get_ptx: *nvrtc.get(b"nvrtcGetPTX\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                nvrtc_get_program_log_size: *nvrtc.get(b"nvrtcGetProgramLogSize\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                nvrtc_get_program_log: *nvrtc.get(b"nvrtcGetProgramLog\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                nvrtc_destroy_program: *nvrtc.get(b"nvrtcDestroyProgram\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                _driver: driver,
                _cudart: cudart,
                _nvrtc: nvrtc,
            })
        }
    }

    pub fn free_and_total_vram(&self) -> (usize, usize) {
        let mut free = 0usize;
        let mut tot = 0usize;
        unsafe { let _ = (self.cuda_mem_get_info)(&mut free, &mut tot); }
        (free, tot)
    }
}

fn check(rc: c_int, lbl: &str) -> Result<(), CrystallisCudaError> {
    if rc == 0 { Ok(()) } else { Err(CrystallisCudaError::Cuda(format!("{lbl}: rc={rc}"))) }
}

struct DevBuf {
    api: Arc<CudaApi>,
    ptr: *mut c_void,
    bytes: usize,
}
impl DevBuf {
    fn alloc_upload(api: Arc<CudaApi>, data: &[u8]) -> Result<Self, CrystallisCudaError> {
        let b = Self::alloc(api, data.len())?;
        unsafe { check((b.api.cuda_memcpy)(b.ptr, data.as_ptr().cast(), data.len(), CUDA_MEMCPY_HOST_TO_DEVICE), "H2D")?; }
        Ok(b)
    }
    fn alloc(api: Arc<CudaApi>, bytes: usize) -> Result<Self, CrystallisCudaError> {
        let mut ptr: *mut c_void = ptr::null_mut();
        unsafe { check((api.cuda_malloc)(&mut ptr, bytes.max(1)), "cudaMalloc")?; }
        Ok(Self { api, ptr, bytes })
    }
    fn u64(&self) -> CuDevicePtr { self.ptr as usize as u64 }
}
impl Drop for DevBuf {
    fn drop(&mut self) { if !self.ptr.is_null() { unsafe { let _ = (self.api.cuda_free)(self.ptr); } self.ptr = ptr::null_mut(); } }
}

struct Pinned<T> { api: Arc<CudaApi>, ptr: *mut T, _cap: usize }
impl<T: Copy> Pinned<T> {
    fn alloc(api: Arc<CudaApi>, cap: usize) -> Result<Self, CrystallisCudaError> {
        let mut p: *mut c_void = ptr::null_mut();
        unsafe { check((api.cuda_malloc_host)(&mut p, cap.max(1) * std::mem::size_of::<T>()), "cudaMallocHost")?; }
        Ok(Self { api, ptr: p.cast(), _cap: cap.max(1) })
    }
    fn slice_mut(&mut self, n: usize) -> &mut [T] { unsafe { std::slice::from_raw_parts_mut(self.ptr, n) } }
    fn slice(&self, n: usize) -> &[T] { unsafe { std::slice::from_raw_parts(self.ptr, n) } }
}
impl<T> Drop for Pinned<T> {
    fn drop(&mut self) { if !self.ptr.is_null() { unsafe { let _ = (self.api.cuda_free_host)(self.ptr.cast()); } self.ptr = ptr::null_mut(); } }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum GpuEmbedPlacement {
    DeviceResidentF16,
    HostPinnedAsyncF16,
}

/// Concatenated quantized matrix in coalesced SoA `[ng, out_dim, 32]` u32 words + `[ng, out_dim]` f16 scales.
struct GpuSoaQ4Matrix {
    w_u32: DevBuf,
    w_sc: DevBuf,
    cents: DevBuf,
    _out_dim: usize,
    _in_dim: usize,
    bytes: usize,
}

fn upload_soa_q4_concat(api: &Arc<CudaApi>, mats: &[&QuantizedLinear]) -> Result<GpuSoaQ4Matrix, CrystallisCudaError> {
    let in_dim = mats[0].in_dim;
    let gsz = mats[0].group_size;
    assert_eq!(gsz, 256);
    let ng = in_dim / 256;
    let out_dim: usize = mats.iter().map(|m| m.out_dim).sum();
    let stride_bytes = 128usize; // 256 * 4 bits / 8 = 32 u32 words = 128 bytes
    let mut words = vec![0u32; ng * out_dim * 32];
    let mut scales = vec![0u16; ng * out_dim];

    let mut row_off = 0usize;
    for m in mats {
        assert_eq!(m.in_dim, in_dim);
        assert_eq!(m.bits, 4);
        assert_eq!(m.group_size, 256);
        for n_local in 0..m.out_dim {
            let n_glob = row_off + n_local;
            for g in 0..ng {
                scales[g * out_dim + n_glob] = m.scales_f16[n_local * ng + g];
                let src = &m.packed_codes[(n_local * ng + g) * stride_bytes..(n_local * ng + g + 1) * stride_bytes];
                let dst_base = (g * out_dim + n_glob) * 32;
                for w in 0..32 {
                    let b = &src[w * 4..(w + 1) * 4];
                    words[dst_base + w] = u32::from_le_bytes([b[0], b[1], b[2], b[3]]);
                }
            }
        }
        row_off += m.out_dim;
    }

    let cents_vec: &[f32] = &mats[0].codebook.centroids;
    let w_u32 = DevBuf::alloc_upload(Arc::clone(api), bytemuck::cast_slice(&words))?;
    let w_sc = DevBuf::alloc_upload(Arc::clone(api), bytemuck::cast_slice(&scales))?;
    let cents = DevBuf::alloc_upload(Arc::clone(api), bytemuck::cast_slice(cents_vec))?;
    let bytes = w_u32.bytes + w_sc.bytes + cents.bytes;
    Ok(GpuSoaQ4Matrix { w_u32, w_sc, cents, _out_dim: out_dim, _in_dim: in_dim, bytes })
}

struct GpuCrystalLayer {
    in_norm: DevBuf,
    qkv: GpuSoaQ4Matrix,
    o: GpuSoaQ4Matrix,
    post_norm: DevBuf,
    gate_up: GpuSoaQ4Matrix,
    down: GpuSoaQ4Matrix,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct GpuVramTelemetry {
    pub placement: String,
    pub total_vram_bytes: usize,
    pub free_vram_before_load: usize,
    pub free_vram_after_load: usize,
    pub trunk_weight_vram_bytes: usize,
    pub embed_vram_bytes: usize,
    pub workspace_vram_bytes: usize,
    pub load_ms: f64,
    pub sm_count: i32,
}

pub struct GpuCrystalEngine {
    api: Arc<CudaApi>,
    module: CuModule,
    fn_emb_nrm_fwht: CuFunction,
    fn_hostemb_nrm_fwht: CuFunction,
    fn_signs_fwht: CuFunction,
    fn_skip_nrm_fwht: CuFunction,
    fn_q4_gemm: CuFunction,
    fn_rope: CuFunction,
    fn_flash: CuFunction,
    fn_swiglu: CuFunction,
    fn_final: CuFunction,
    placement: GpuEmbedPlacement,
    embed_dev: Option<DevBuf>,
    embed_host: Option<Vec<u16>>,
    cos_cache: DevBuf,
    sin_cache: DevBuf,
    final_norm: DevBuf,
    signs_768: DevBuf,
    signs_3072: DevBuf,
    layers: Vec<GpuCrystalLayer>,
    stream: CudaStream,
    graphs: HashMap<(usize, usize, usize), CudaGraphExec>,
    d_flat_ids: DevBuf,
    d_pos_ids: DevBuf,
    d_seq_of_tok: DevBuf,
    d_cu_seqlens: DevBuf,
    d_residual: DevBuf,
    d_normed_rot: DevBuf,
    d_qkv: DevBuf,
    d_attn_out: DevBuf,
    d_mlp_mid: DevBuf,
    d_gate_up: DevBuf,
    d_out_f32: DevBuf,
    h_flat_ids: Pinned<i32>,
    h_pos_ids: Pinned<i32>,
    h_seq_of_tok: Pinned<i32>,
    h_cu_seqlens: Pinned<i32>,
    h_residual: Pinned<u16>,
    h_out_f32: Pinned<f32>,
    pub telemetry: GpuVramTelemetry,
}

unsafe impl Send for GpuCrystalEngine {}
unsafe impl Sync for GpuCrystalEngine {}

impl Drop for GpuCrystalEngine {
    fn drop(&mut self) {
        unsafe {
            let _ = (self.api.cuda_stream_synchronize)(self.stream);
            for (_, g) in self.graphs.drain() { let _ = (self.api.cuda_graph_exec_destroy)(g); }
            let _ = (self.api.cuda_stream_destroy)(self.stream);
            let _ = (self.api.cu_module_unload)(self.module);
        }
    }
}

impl GpuCrystalEngine {
    pub fn load(
        ckpt: &JinaFp16Checkpoint,
        q_layers: &[(QuantizedLinear, QuantizedLinear, QuantizedLinear, QuantizedLinear, QuantizedLinear, QuantizedLinear, QuantizedLinear)],
        fp16_layers: &[F32LayerWeights],
        rot_768: &SignedBlockHadamard,
        rot_3072: &SignedBlockHadamard,
        placement: GpuEmbedPlacement,
        ptx_cache_dir: &Path,
    ) -> Result<Self, CrystallisCudaError> {
        let t0 = Instant::now();
        let api = Arc::new(CudaApi::load()?);
        let (free_before, total_vram) = api.free_and_total_vram();
        let mut major = 8; let mut minor = 6; let mut sm_count = 0;
        unsafe {
            let _ = (api.cu_device_get_attribute)(&mut major, CU_DEVICE_ATTRIBUTE_COMPUTE_CAPABILITY_MAJOR, 0);
            let _ = (api.cu_device_get_attribute)(&mut minor, CU_DEVICE_ATTRIBUTE_COMPUTE_CAPABILITY_MINOR, 0);
            let _ = (api.cu_device_get_attribute)(&mut sm_count, CU_DEVICE_ATTRIBUTE_MULTIPROCESSOR_COUNT, 0);
        }
        let sm = major * 10 + minor;
        let ptx_hash = blake3::hash(CRYSTALLIS_CUDA_SRC.as_bytes()).to_hex().to_string();
        let ptx_file = ptx_cache_dir.join(format!("crystallis_sm{sm}_{}.ptx", &ptx_hash[..16]));
        let ptx = if let Ok(b) = fs::read(&ptx_file) {
            CString::new(b).map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?
        } else {
            let compiled = compile_nvrtc(&api, sm)?;
            let _ = fs::create_dir_all(ptx_cache_dir);
            let _ = fs::write(&ptx_file, compiled.as_bytes());
            compiled
        };

        let mut module: CuModule = ptr::null_mut();
        unsafe { check((api.cu_module_load_data)(&mut module, ptx.as_ptr().cast()), "cuModuleLoadData")?; }
        let get_fn = |name: &CStr| -> Result<CuFunction, CrystallisCudaError> {
            let mut f: CuFunction = ptr::null_mut();
            unsafe { check((api.cu_module_get_function)(&mut f, module, name.as_ptr()), "cuModuleGetFunction")?; }
            Ok(f)
        };

        let fn_emb_nrm_fwht = get_fn(c"crystallis_embed_rmsnorm_fwht256")?;
        let fn_hostemb_nrm_fwht = get_fn(c"crystallis_hostemb_rmsnorm_fwht256")?;
        let fn_signs_fwht = get_fn(c"crystallis_signs_fwht256")?;
        let fn_skip_nrm_fwht = get_fn(c"crystallis_skip_rmsnorm_fwht256")?;
        let fn_q4_gemm = get_fn(c"crystallis_q4_soa_gemm_f16")?;
        let fn_rope = get_fn(c"rope_qk_inplace")?;
        let fn_flash = get_fn(c"varlen_flash_attn")?;
        let fn_swiglu = get_fn(c"fused_swiglu")?;
        let fn_final = get_fn(c"final_pool_mrl_l2norm")?;

        let embed_f16_u16 = ckpt.load_embed_table_f16().map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?;
        let (embed_dev, embed_host, embed_vram_bytes) = match placement {
            GpuEmbedPlacement::DeviceResidentF16 => {
                let d = DevBuf::alloc_upload(Arc::clone(&api), bytemuck::cast_slice(&embed_f16_u16))?;
                let bytes = d.bytes;
                (Some(d), None, bytes)
            }
            GpuEmbedPlacement::HostPinnedAsyncF16 => (None, Some(embed_f16_u16), 0usize),
        };

        let cos_cache = DevBuf::alloc_upload(Arc::clone(&api), ckpt.tensor_bytes("cos_cache").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?)?;
        let sin_cache = DevBuf::alloc_upload(Arc::clone(&api), ckpt.tensor_bytes("sin_cache").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?)?;
        let final_norm = DevBuf::alloc_upload(Arc::clone(&api), ckpt.tensor_bytes("model.layers.12.final_norm_layernorm.weight").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?)?;
        let signs_768 = DevBuf::alloc_upload(Arc::clone(&api), bytemuck::cast_slice(&rot_768.signs_f32))?;
        let signs_3072 = DevBuf::alloc_upload(Arc::clone(&api), bytemuck::cast_slice(&rot_3072.signs_f32))?;

        let f32_to_f16_bytes = |v: &[f32]| -> Vec<u8> {
            let mut out = Vec::with_capacity(v.len() * 2);
            for &x in v { out.extend_from_slice(&f16::from_f32(x).to_le_bytes()); }
            out
        };

        let mut layers = Vec::with_capacity(NUM_LAYERS);
        let mut trunk_weight_vram_bytes = 0usize;
        for l in 0..NUM_LAYERS {
            let (ref q, ref k, ref v, ref o, ref g, ref u, ref d) = q_layers[l];
            let in_norm = DevBuf::alloc_upload(Arc::clone(&api), &f32_to_f16_bytes(&fp16_layers[l].in_norm))?;
            let post_norm = DevBuf::alloc_upload(Arc::clone(&api), &f32_to_f16_bytes(&fp16_layers[l].post_norm))?;
            let qkv = upload_soa_q4_concat(&api, &[q, k, v])?;
            let o_mat = upload_soa_q4_concat(&api, &[o])?;
            let gate_up = upload_soa_q4_concat(&api, &[g, u])?;
            let down = upload_soa_q4_concat(&api, &[d])?;
            trunk_weight_vram_bytes += in_norm.bytes + post_norm.bytes + qkv.bytes + o_mat.bytes + gate_up.bytes + down.bytes;
            layers.push(GpuCrystalLayer { in_norm, qkv, o: o_mat, post_norm, gate_up, down });
        }

        let mut stream: CudaStream = ptr::null_mut();
        unsafe { check((api.cuda_stream_create_with_flags)(&mut stream, CUDA_STREAM_NON_BLOCKING), "streamCreate")?; }
        let d_flat_ids = DevBuf::alloc(Arc::clone(&api), DEFAULT_WS_TOKENS * 4)?;
        let d_pos_ids = DevBuf::alloc(Arc::clone(&api), DEFAULT_WS_TOKENS * 4)?;
        let d_seq_of_tok = DevBuf::alloc(Arc::clone(&api), DEFAULT_WS_TOKENS * 4)?;
        let d_cu_seqlens = DevBuf::alloc(Arc::clone(&api), 257 * 4)?;
        let d_residual = DevBuf::alloc(Arc::clone(&api), DEFAULT_WS_TOKENS * HIDDEN_SIZE * 2)?;
        let d_normed_rot = DevBuf::alloc(Arc::clone(&api), DEFAULT_WS_TOKENS * HIDDEN_SIZE * 2)?;
        let d_qkv = DevBuf::alloc(Arc::clone(&api), DEFAULT_WS_TOKENS * HIDDEN_SIZE * 3 * 2)?;
        let d_attn_out = DevBuf::alloc(Arc::clone(&api), DEFAULT_WS_TOKENS * HIDDEN_SIZE * 2)?;
        let d_mlp_mid = DevBuf::alloc(Arc::clone(&api), DEFAULT_WS_TOKENS * INTERMEDIATE_SIZE * 2)?;
        let d_gate_up = DevBuf::alloc(Arc::clone(&api), DEFAULT_WS_TOKENS * INTERMEDIATE_SIZE * 2 * 2)?;
        let d_out_f32 = DevBuf::alloc(Arc::clone(&api), 256 * HIDDEN_SIZE * 4)?;
        let workspace_vram_bytes = d_flat_ids.bytes + d_pos_ids.bytes + d_seq_of_tok.bytes + d_cu_seqlens.bytes
            + d_residual.bytes + d_normed_rot.bytes + d_qkv.bytes + d_attn_out.bytes
            + d_mlp_mid.bytes + d_gate_up.bytes + d_out_f32.bytes;

        let h_flat_ids = Pinned::alloc(Arc::clone(&api), DEFAULT_WS_TOKENS)?;
        let h_pos_ids = Pinned::alloc(Arc::clone(&api), DEFAULT_WS_TOKENS)?;
        let h_seq_of_tok = Pinned::alloc(Arc::clone(&api), DEFAULT_WS_TOKENS)?;
        let h_cu_seqlens = Pinned::alloc(Arc::clone(&api), 257)?;
        let h_residual = Pinned::alloc(Arc::clone(&api), DEFAULT_WS_TOKENS * HIDDEN_SIZE)?;
        let h_out_f32 = Pinned::alloc(Arc::clone(&api), 256 * HIDDEN_SIZE)?;

        let (free_after, _) = api.free_and_total_vram();
        let telemetry = GpuVramTelemetry {
            placement: match placement {
                GpuEmbedPlacement::DeviceResidentF16 => "device_resident_f16".into(),
                GpuEmbedPlacement::HostPinnedAsyncF16 => "host_pinned_async_f16".into(),
            },
            total_vram_bytes: total_vram,
            free_vram_before_load: free_before,
            free_vram_after_load: free_after,
            trunk_weight_vram_bytes,
            embed_vram_bytes,
            workspace_vram_bytes,
            load_ms: t0.elapsed().as_secs_f64() * 1e3,
            sm_count,
        };

        Ok(Self {
            api,
            module,
            fn_emb_nrm_fwht,
            fn_hostemb_nrm_fwht,
            fn_signs_fwht,
            fn_skip_nrm_fwht,
            fn_q4_gemm,
            fn_rope,
            fn_flash,
            fn_swiglu,
            fn_final,
            placement,
            embed_dev,
            embed_host,
            cos_cache,
            sin_cache,
            final_norm,
            signs_768,
            signs_3072,
            layers,
            stream,
            graphs: HashMap::new(),
            d_flat_ids,
            d_pos_ids,
            d_seq_of_tok,
            d_cu_seqlens,
            d_residual,
            d_normed_rot,
            d_qkv,
            d_attn_out,
            d_mlp_mid,
            d_gate_up,
            d_out_f32,
            h_flat_ids,
            h_pos_ids,
            h_seq_of_tok,
            h_cu_seqlens,
            h_residual,
            h_out_f32,
            telemetry,
        })
    }

    pub fn run_varlen(
        &mut self,
        seqs: &[&[u32]],
        target_dim: usize,
        use_cuda_graph: bool,
    ) -> Result<Vec<f32>, CrystallisCudaError> {
        let batch_len = seqs.len();
        let total_tokens: usize = seqs.iter().map(|s| s.len().max(1)).sum();
        let graph_t = if use_cuda_graph && batch_len <= CUDA_GRAPH_MAX_BATCH && total_tokens <= CUDA_GRAPH_MAX_TOKENS {
            [16usize, 32, 64, 128, 256, 512, 1024].into_iter().find(|&b| total_tokens <= b)
        } else { None };
        let t_exec = graph_t.unwrap_or(total_tokens);
        if t_exec > DEFAULT_WS_TOKENS || batch_len > 256 {
            return Err(CrystallisCudaError::Cuda("batch exceeds workspace cap".into()));
        }

        let mut cursor = 0usize;
        self.h_cu_seqlens.slice_mut(batch_len + 1)[0] = 0;
        for (b, &s) in seqs.iter().enumerate() {
            let slen = s.len().max(1);
            for pos in 0..slen {
                let tok = if s.is_empty() { 0i32 } else { s[pos] as i32 };
                self.h_flat_ids.slice_mut(t_exec)[cursor] = tok;
                self.h_pos_ids.slice_mut(t_exec)[cursor] = pos as i32;
                self.h_seq_of_tok.slice_mut(t_exec)[cursor] = b as i32;
                if let Some(ref host_emb) = self.embed_host {
                    let e_off = (tok as usize) * HIDDEN_SIZE;
                    let d_off = cursor * HIDDEN_SIZE;
                    self.h_residual.slice_mut(t_exec * HIDDEN_SIZE)[d_off..d_off + HIDDEN_SIZE]
                        .copy_from_slice(&host_emb[e_off..e_off + HIDDEN_SIZE]);
                }
                cursor += 1;
            }
            self.h_cu_seqlens.slice_mut(batch_len + 1)[b + 1] = cursor as i32;
        }
        if t_exec > total_tokens {
            self.h_flat_ids.slice_mut(t_exec)[total_tokens..t_exec].fill(0);
            self.h_pos_ids.slice_mut(t_exec)[total_tokens..t_exec].fill(0);
            self.h_seq_of_tok.slice_mut(t_exec)[total_tokens..t_exec].fill(-1);
        }

        let out_elems = batch_len * target_dim;
        unsafe {
            if let Some(tc) = graph_t {
                let key = (batch_len, tc, target_dim);
                let exec = if let Some(&e) = self.graphs.get(&key) {
                    e
                } else {
                    check((self.api.cuda_stream_begin_capture)(self.stream, CUDA_STREAM_CAPTURE_MODE_GLOBAL), "beginCapture")?;
                    let res = self.record_pass(tc, batch_len, target_dim);
                    let mut gr: CudaGraph = ptr::null_mut();
                    let end_rc = (self.api.cuda_stream_end_capture)(self.stream, &mut gr);
                    res?;
                    check(end_rc, "endCapture")?;
                    let mut ex: CudaGraphExec = ptr::null_mut();
                    let inst_rc = (self.api.cuda_graph_instantiate_with_flags)(&mut ex, gr, 0);
                    let _ = (self.api.cuda_graph_destroy)(gr);
                    check(inst_rc, "instantiateGraph")?;
                    self.graphs.insert(key, ex);
                    ex
                };
                check((self.api.cuda_graph_launch)(exec, self.stream), "graphLaunch")?;
            } else {
                self.record_pass(t_exec, batch_len, target_dim)?;
            }
            check((self.api.cuda_stream_synchronize)(self.stream), "streamSync")?;
            Ok(self.h_out_f32.slice(out_elems).to_vec())
        }
    }

    unsafe fn record_pass(&self, t_exec: usize, batch_len: usize, target_dim: usize) -> Result<(), CrystallisCudaError> {
        let s = self.stream;
        check((self.api.cuda_memcpy_async)(self.d_pos_ids.ptr, self.h_pos_ids.ptr.cast(), t_exec * 4, CUDA_MEMCPY_HOST_TO_DEVICE, s), "H2D pos")?;
        check((self.api.cuda_memcpy_async)(self.d_seq_of_tok.ptr, self.h_seq_of_tok.ptr.cast(), t_exec * 4, CUDA_MEMCPY_HOST_TO_DEVICE, s), "H2D sot")?;
        check((self.api.cuda_memcpy_async)(self.d_cu_seqlens.ptr, self.h_cu_seqlens.ptr.cast(), (batch_len + 1) * 4, CUDA_MEMCPY_HOST_TO_DEVICE, s), "H2D cu")?;

        let mut p_pos = self.d_pos_ids.u64();
        let mut p_sot = self.d_seq_of_tok.u64();
        let mut p_cu = self.d_cu_seqlens.u64();
        let mut p_cos = self.cos_cache.u64();
        let mut p_sin = self.sin_cache.u64();
        let mut p_res = self.d_residual.u64();
        let mut p_nrm = self.d_normed_rot.u64();
        let mut p_qkv = self.d_qkv.u64();
        let mut p_attn = self.d_attn_out.u64();
        let mut p_mid = self.d_mlp_mid.u64();
        let mut p_gu = self.d_gate_up.u64();
        let mut p_out = self.d_out_f32.u64();
        let mut p_s768 = self.signs_768.u64();
        let mut p_s3072 = self.signs_3072.u64();
        let mut t_i = t_exec as c_int;
        let mut b_i = batch_len as c_int;
        let mut td_i = target_dim as c_int;
        let mut eps = RMS_EPS;
        let mut scale = ATTN_SCALE;
        let mut h768_i = HIDDEN_SIZE as c_int;
        let mut h3072_i = INTERMEDIATE_SIZE as c_int;
        let mut qkv_out_i = (HIDDEN_SIZE * 3) as c_int;
        let mut gu_out_i = (INTERMEDIATE_SIZE * 2) as c_int;
        let t_blk8 = t_exec.div_ceil(8) as c_uint;

        let mut p_norm0 = self.layers[0].in_norm.u64();
        match self.placement {
            GpuEmbedPlacement::DeviceResidentF16 => {
                check((self.api.cuda_memcpy_async)(self.d_flat_ids.ptr, self.h_flat_ids.ptr.cast(), t_exec * 4, CUDA_MEMCPY_HOST_TO_DEVICE, s), "H2D ids")?;
                let mut p_ids = self.d_flat_ids.u64();
                let mut p_emb = self.embed_dev.as_ref().unwrap().u64();
                let mut args: [*mut c_void; 8] = [
                    ptr::addr_of_mut!(p_ids).cast(), ptr::addr_of_mut!(p_emb).cast(),
                    ptr::addr_of_mut!(p_norm0).cast(), ptr::addr_of_mut!(p_s768).cast(),
                    ptr::addr_of_mut!(p_res).cast(), ptr::addr_of_mut!(p_nrm).cast(),
                    ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(eps).cast(),
                ];
                check((self.api.cu_launch_kernel)(self.fn_emb_nrm_fwht, t_exec as c_uint, 1, 1, 256, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "emb_nrm_fwht")?;
            }
            GpuEmbedPlacement::HostPinnedAsyncF16 => {
                check((self.api.cuda_memcpy_async)(self.d_residual.ptr, self.h_residual.ptr.cast(), t_exec * HIDDEN_SIZE * 2, CUDA_MEMCPY_HOST_TO_DEVICE, s), "H2D hostemb")?;
                let mut args: [*mut c_void; 6] = [
                    ptr::addr_of_mut!(p_res).cast(), ptr::addr_of_mut!(p_norm0).cast(),
                    ptr::addr_of_mut!(p_s768).cast(), ptr::addr_of_mut!(p_nrm).cast(),
                    ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(eps).cast(),
                ];
                check((self.api.cu_launch_kernel)(self.fn_hostemb_nrm_fwht, t_exec as c_uint, 1, 1, 256, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "hostemb_nrm_fwht")?;
            }
        }

        for l in 0..NUM_LAYERS {
            let lw = &self.layers[l];
            // QKV [T, 768] @ [768, 2304]
            {
                let mut pw = lw.qkv.w_u32.u64(); let mut psc = lw.qkv.w_sc.u64(); let mut pc = lw.qkv.cents.u64();
                let mut args: [*mut c_void; 8] = [
                    ptr::addr_of_mut!(pw).cast(), ptr::addr_of_mut!(psc).cast(), ptr::addr_of_mut!(pc).cast(),
                    ptr::addr_of_mut!(p_nrm).cast(), ptr::addr_of_mut!(p_qkv).cast(),
                    ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(qkv_out_i).cast(), ptr::addr_of_mut!(h768_i).cast(),
                ];
                check((self.api.cu_launch_kernel)(self.fn_q4_gemm, ((HIDDEN_SIZE * 3).div_ceil(4)) as c_uint, t_blk8, 1, 128, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "qkv_q4")?;
            }
            // RoPE + FlashAttn
            {
                let mut args: [*mut c_void; 5] = [ptr::addr_of_mut!(p_qkv).cast(), ptr::addr_of_mut!(p_pos).cast(), ptr::addr_of_mut!(p_cos).cast(), ptr::addr_of_mut!(p_sin).cast(), ptr::addr_of_mut!(t_i).cast()];
                check((self.api.cu_launch_kernel)(self.fn_rope, t_exec as c_uint, NUM_HEADS as c_uint, 1, 64, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "rope")?;
                let mut args_a: [*mut c_void; 6] = [ptr::addr_of_mut!(p_qkv).cast(), ptr::addr_of_mut!(p_sot).cast(), ptr::addr_of_mut!(p_cu).cast(), ptr::addr_of_mut!(p_attn).cast(), ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(scale).cast()];
                check((self.api.cu_launch_kernel)(self.fn_flash, t_exec as c_uint, 3, 1, 128, 1, 1, 0, s, args_a.as_mut_ptr(), ptr::null_mut()), "flash")?;
            }
            // Rotate attn_out -> normed_rot, then O_proj -> d_qkv (reuse d_qkv as delta!)
            {
                let mut args_r: [*mut c_void; 4] = [ptr::addr_of_mut!(p_attn).cast(), ptr::addr_of_mut!(p_s768).cast(), ptr::addr_of_mut!(p_nrm).cast(), ptr::addr_of_mut!(h768_i).cast()];
                check((self.api.cu_launch_kernel)(self.fn_signs_fwht, t_exec as c_uint, 3, 1, 128, 1, 1, 0, s, args_r.as_mut_ptr(), ptr::null_mut()), "fwht_o")?;
                let mut pw = lw.o.w_u32.u64(); let mut psc = lw.o.w_sc.u64(); let mut pc = lw.o.cents.u64();
                let mut args: [*mut c_void; 8] = [
                    ptr::addr_of_mut!(pw).cast(), ptr::addr_of_mut!(psc).cast(), ptr::addr_of_mut!(pc).cast(),
                    ptr::addr_of_mut!(p_nrm).cast(), ptr::addr_of_mut!(p_qkv).cast(),
                    ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(h768_i).cast(), ptr::addr_of_mut!(h768_i).cast(),
                ];
                check((self.api.cu_launch_kernel)(self.fn_q4_gemm, (HIDDEN_SIZE.div_ceil(4)) as c_uint, t_blk8, 1, 128, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "o_q4")?;
            }
            // Fused skip_rmsnorm + FWHT-256 -> normed_rot
            {
                let mut p_post = lw.post_norm.u64();
                let mut args: [*mut c_void; 7] = [ptr::addr_of_mut!(p_res).cast(), ptr::addr_of_mut!(p_qkv).cast(), ptr::addr_of_mut!(p_post).cast(), ptr::addr_of_mut!(p_s768).cast(), ptr::addr_of_mut!(p_nrm).cast(), ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(eps).cast()];
                check((self.api.cu_launch_kernel)(self.fn_skip_nrm_fwht, t_exec as c_uint, 1, 1, 256, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "skip_nrm_fwht_post")?;
            }
            // Gate+Up -> d_gate_up, SwiGLU -> d_mlp_mid
            {
                let mut pw = lw.gate_up.w_u32.u64(); let mut psc = lw.gate_up.w_sc.u64(); let mut pc = lw.gate_up.cents.u64();
                let mut args: [*mut c_void; 8] = [
                    ptr::addr_of_mut!(pw).cast(), ptr::addr_of_mut!(psc).cast(), ptr::addr_of_mut!(pc).cast(),
                    ptr::addr_of_mut!(p_nrm).cast(), ptr::addr_of_mut!(p_gu).cast(),
                    ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(gu_out_i).cast(), ptr::addr_of_mut!(h768_i).cast(),
                ];
                check((self.api.cu_launch_kernel)(self.fn_q4_gemm, ((INTERMEDIATE_SIZE * 2).div_ceil(4)) as c_uint, t_blk8, 1, 128, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "gu_q4")?;
                let mut args_s: [*mut c_void; 3] = [ptr::addr_of_mut!(p_gu).cast(), ptr::addr_of_mut!(p_mid).cast(), ptr::addr_of_mut!(t_i).cast()];
                check((self.api.cu_launch_kernel)(self.fn_swiglu, t_exec as c_uint, 12, 1, 256, 1, 1, 0, s, args_s.as_mut_ptr(), ptr::null_mut()), "swiglu")?;
            }
            // Rotate mlp_mid (3072 -> reuse first half of d_gate_up as scratch!) -> Down -> d_qkv
            {
                let mut args_r: [*mut c_void; 4] = [ptr::addr_of_mut!(p_mid).cast(), ptr::addr_of_mut!(p_s3072).cast(), ptr::addr_of_mut!(p_gu).cast(), ptr::addr_of_mut!(h3072_i).cast()];
                check((self.api.cu_launch_kernel)(self.fn_signs_fwht, t_exec as c_uint, 12, 1, 128, 1, 1, 0, s, args_r.as_mut_ptr(), ptr::null_mut()), "fwht_down")?;
                let mut pw = lw.down.w_u32.u64(); let mut psc = lw.down.w_sc.u64(); let mut pc = lw.down.cents.u64();
                let mut args: [*mut c_void; 8] = [
                    ptr::addr_of_mut!(pw).cast(), ptr::addr_of_mut!(psc).cast(), ptr::addr_of_mut!(pc).cast(),
                    ptr::addr_of_mut!(p_gu).cast(), ptr::addr_of_mut!(p_qkv).cast(),
                    ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(h768_i).cast(), ptr::addr_of_mut!(h3072_i).cast(),
                ];
                check((self.api.cu_launch_kernel)(self.fn_q4_gemm, (HIDDEN_SIZE.div_ceil(4)) as c_uint, t_blk8, 1, 128, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "down_q4")?;
            }
            if l + 1 < NUM_LAYERS {
                let mut p_next = self.layers[l + 1].in_norm.u64();
                let mut args: [*mut c_void; 7] = [ptr::addr_of_mut!(p_res).cast(), ptr::addr_of_mut!(p_qkv).cast(), ptr::addr_of_mut!(p_next).cast(), ptr::addr_of_mut!(p_s768).cast(), ptr::addr_of_mut!(p_nrm).cast(), ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(eps).cast()];
                check((self.api.cu_launch_kernel)(self.fn_skip_nrm_fwht, t_exec as c_uint, 1, 1, 256, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "skip_nrm_fwht_next")?;
            } else {
                let mut p_fin = self.final_norm.u64();
                let mut args: [*mut c_void; 8] = [ptr::addr_of_mut!(p_res).cast(), ptr::addr_of_mut!(p_qkv).cast(), ptr::addr_of_mut!(p_fin).cast(), ptr::addr_of_mut!(p_cu).cast(), ptr::addr_of_mut!(p_out).cast(), ptr::addr_of_mut!(b_i).cast(), ptr::addr_of_mut!(td_i).cast(), ptr::addr_of_mut!(eps).cast()];
                check((self.api.cu_launch_kernel)(self.fn_final, batch_len as c_uint, 1, 1, 256, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "final")?;
            }
        }
        check((self.api.cuda_memcpy_async)(self.h_out_f32.ptr.cast(), self.d_out_f32.ptr, batch_len * target_dim * 4, CUDA_MEMCPY_DEVICE_TO_HOST, s), "D2H out")?;
        Ok(())
    }
}

fn compile_nvrtc(api: &CudaApi, sm: c_int) -> Result<CString, CrystallisCudaError> {
    let src = CString::new(CRYSTALLIS_CUDA_SRC).map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?;
    let name = c"crystallis.cu";
    let arch = CString::new(format!("--gpu-architecture=compute_{sm}")).unwrap();
    let opts = [arch.as_ptr()];
    unsafe {
        let mut prog: NvrtcProgram = ptr::null_mut();
        check((api.nvrtc_create_program)(&mut prog, src.as_ptr(), name.as_ptr(), 0, ptr::null(), ptr::null()), "nvrtcCreate")?;
        let rc = (api.nvrtc_compile_program)(prog, 1, opts.as_ptr());
        if rc != 0 {
            let mut lsz = 0usize;
            let _ = (api.nvrtc_get_program_log_size)(prog, &mut lsz);
            let mut log = vec![0u8; lsz.max(1)];
            let _ = (api.nvrtc_get_program_log)(prog, log.as_mut_ptr().cast());
            let _ = (api.nvrtc_destroy_program)(&mut prog);
            return Err(CrystallisCudaError::Cuda(format!("nvrtc={rc}: {}", String::from_utf8_lossy(&log))));
        }
        let mut psz = 0usize;
        check((api.nvrtc_get_ptx_size)(prog, &mut psz), "nvrtcGetPTXSize")?;
        let mut ptx = vec![0u8; psz];
        check((api.nvrtc_get_ptx)(prog, ptx.as_mut_ptr().cast()), "nvrtcGetPTX")?;
        let _ = (api.nvrtc_destroy_program)(&mut prog);
        if let Some(nul) = ptx.iter().position(|&b| b == 0) { ptx.truncate(nul); }
        CString::new(ptx).map_err(|e| CrystallisCudaError::Cuda(e.to_string()))
    }
}

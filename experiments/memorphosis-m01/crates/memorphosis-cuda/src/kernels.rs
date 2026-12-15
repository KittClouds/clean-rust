pub const CUDA_KERNELS_SRC: &str = r#"
extern "C" {

__device__ __forceinline__ float warp_sum(float val) {
    val += __shfl_xor_sync(0xffffffffu, val, 16);
    val += __shfl_xor_sync(0xffffffffu, val, 8);
    val += __shfl_xor_sync(0xffffffffu, val, 4);
    val += __shfl_xor_sync(0xffffffffu, val, 2);
    val += __shfl_xor_sync(0xffffffffu, val, 1);
    return val;
}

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

// ---------------------------------------------------------------------------
// 1. RMSNorm & Fused RMSNorm + Explicit Signs + FWHT-1024 Butterfly
// ---------------------------------------------------------------------------

// Generic RMSNorm for dim divisible by 256 (or head_dim=256).
// Grid: (n_vecs), Block: 256 threads.
__global__ void rmsnorm_f32(
    const float* __restrict__ x,
    const float* __restrict__ w,
    float* __restrict__ out,
    int dim,
    int w_stride_mask, // dim-1 for per-head shared weight (e.g. 255), or >= dim for full
    float eps
) {
    int v = blockIdx.x;
    int tid = threadIdx.x;
    const float* xv = x + ((long long)v) * dim;
    float* ov = out + ((long long)v) * dim;

    float sq = 0.0f;
    for (int i = tid; i < dim; i += 256) {
        float val = xv[i];
        sq += val * val;
    }
    sq = warp_sum(sq);
    __shared__ float wsum[8];
    int wid = tid >> 5;
    int lane = tid & 31;
    if (lane == 0) wsum[wid] = sq;
    __syncthreads();
    if (wid == 0) {
        float tot = (lane < 8) ? wsum[lane] : 0.0f;
        tot = warp_sum(tot);
        if (lane == 0) wsum[0] = rsqrtf(tot / (float)dim + eps);
    }
    __syncthreads();
    float inv = wsum[0];
    for (int i = tid; i < dim; i += 256) {
        int wi = w_stride_mask ? (i % w_stride_mask) : i;
        ov[i] = xv[i] * inv * w[wi];
    }
}

// Standalone normalized 1024-pt FWHT + optional explicit sign multiplication.
// mode == 0: out = FWHT(signs * x)  [forward fold]
// mode == 1: out = signs * FWHT(x)  [inverse fold for token_embd]
// mode == 2: out = FWHT(x)          [no signs]
// Grid: (n_rows, dim / 1024), Block: 512 threads.
__global__ void fwht1024_signs_f32(
    const float* __restrict__ x,
    const float* __restrict__ signs, // [dim] as float (+1/-1) or nullptr
    float* __restrict__ out,
    int dim,
    int mode
) {
    int row = blockIdx.x;
    int chunk = blockIdx.y;
    int tid = threadIdx.x; // 0..511
    int base = chunk * 1024;
    long long row_off = ((long long)row) * dim + base;

    __shared__ float smem[1024];
    int i0 = tid;
    int i1 = tid + 512;
    float v0 = x[row_off + i0];
    float v1 = x[row_off + i1];
    if (mode == 0 && signs != nullptr) {
        v0 *= signs[base + i0];
        v1 *= signs[base + i1];
    }
    smem[i0] = v0;
    smem[i1] = v1;
    __syncthreads();

    for (int h = 1; h < 1024; h <<= 1) {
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

    float s0 = smem[i0] * (1.0f / 32.0f);
    float s1 = smem[i1] * (1.0f / 32.0f);
    if (mode == 1 && signs != nullptr) {
        s0 *= signs[base + i0];
        s1 *= signs[base + i1];
    }
    out[row_off + i0] = s0;
    out[row_off + i1] = s1;
}

// FUSED RMSNorm + Weight + Explicit Signs + 5x 1024-pt FWHT for hidden=5120 in ONE launch!
// Also writes unrotated normed output if `norm_out != nullptr` (useful when ssm_alpha/beta need raw attn_norm!).
// Grid: (n_rows), Block: 512 threads, Shared Mem: 5120 * 4 = 20 KiB.
__global__ void fused_rmsnorm_signs_fwht_5120(
    const float* __restrict__ x,
    const float* __restrict__ w,
    const float* __restrict__ signs, // [5120]
    float* __restrict__ norm_out,    // optional [n_rows, 5120] (can be nullptr)
    float* __restrict__ fwht_out,    // [n_rows, 5120]
    float eps
) {
    int row = blockIdx.x;
    int tid = threadIdx.x; // 0..511
    long long base = ((long long)row) * 5120LL;
    __shared__ float smem[5120];
    __shared__ float wsum[16];

    float sq = 0.0f;
    #pragma unroll
    for (int k = 0; k < 10; ++k) {
        int c = k * 512 + tid;
        float v = x[base + c];
        smem[c] = v;
        sq += v * v;
    }
    sq = warp_sum(sq);
    int wid = tid >> 5;
    int lane = tid & 31;
    if (lane == 0) wsum[wid] = sq;
    __syncthreads();

    if (wid == 0) {
        float tot = (lane < 16) ? wsum[lane] : 0.0f;
        tot = warp_sum(tot);
        if (lane == 0) wsum[0] = rsqrtf(tot * (1.0f / 5120.0f) + eps);
    }
    __syncthreads();
    float inv = wsum[0];

    #pragma unroll
    for (int k = 0; k < 10; ++k) {
        int c = k * 512 + tid;
        float nval = smem[c] * inv * w[c];
        if (norm_out != nullptr) norm_out[base + c] = nval;
        smem[c] = nval * signs[c];
    }
    __syncthreads();

    // Run 5 independent 1024-pt FWHTs sequentially in smem? Even better: 102 threads per chunk?
    // With 512 threads, running chunk 0..4 sequentially wastes 0 threads: wait - 5 chunks * 512 = 2560 butterflies -> each thread handles 1 butterfly per chunk?
    // Better: 5 chunks x 512 pairs = 2560 pairs; with 512 threads, each thread runs 5 pairs per stage -> ZERO wasted threads!
    for (int h = 1; h < 1024; h <<= 1) {
        int grp = tid / h;
        int off = tid - grp * h;
        int i0 = grp * (2 * h) + off;
        int i1 = i0 + h;
        float a0 = smem[i0], b0 = smem[i1];
        float a1 = smem[1024 + i0], b1 = smem[1024 + i1];
        float a2 = smem[2048 + i0], b2 = smem[2048 + i1];
        float a3 = smem[3072 + i0], b3 = smem[3072 + i1];
        float a4 = smem[4096 + i0], b4 = smem[4096 + i1];
        __syncthreads();
        smem[i0] = a0 + b0; smem[i1] = a0 - b0;
        smem[1024 + i0] = a1 + b1; smem[1024 + i1] = a1 - b1;
        smem[2048 + i0] = a2 + b2; smem[2048 + i1] = a2 - b2;
        smem[3072 + i0] = a3 + b3; smem[3072 + i1] = a3 - b3;
        smem[4096 + i0] = a4 + b4; smem[4096 + i1] = a4 - b4;
        __syncthreads();
    }

    #pragma unroll
    for (int k = 0; k < 10; ++k) {
        int c = k * 512 + tid;
        fwht_out[base + c] = smem[c] * (1.0f / 32.0f);
    }
}

// Baseline dense 1024x1024 Hadamard matrix multiply (simulating stock llama.cpp MUL_MAT(prism.hadamard.1024))
// Grid: (dim / 1024, n_rows * (1024 / 128)), Block: 128 threads (4 warps, 1 row of H per warp = 4 out elems/block)
__global__ void dense_hadamard_1024_bench(
    const float* __restrict__ h_mat, // [1024, 1024]
    const float* __restrict__ x,     // [n_rows, dim]
    float* __restrict__ out,
    int dim
) {
    int chunk = blockIdx.x;
    int block_row = blockIdx.y; // 0..255
    int out_c = block_row * 4 + (threadIdx.x >> 5);
    int lane = threadIdx.x & 31;
    if (out_c >= 1024) return;
    int base = chunk * 1024;
    const float* hrow = h_mat + ((long long)out_c) * 1024LL;
    float acc = 0.0f;
    for (int k = lane; k < 1024; k += 32) {
        acc += hrow[k] * x[base + k];
    }
    acc = warp_sum(acc);
    if (lane == 0) out[base + out_c] = acc;
}

// ---------------------------------------------------------------------------
// 2. Native GGUF PTQ1_0 GEMV (28 B/128) vs Coalesced Bit-Sliced K-Major GEMV
// ---------------------------------------------------------------------------

// Native row-major 28-byte block_ptq1_0 GEMV (reads unmodified GGUF bytes directly).
// Grid: (ceil(n_rows / 4), n_cols), Block: 128 threads (4 warps -> 4 output rows/CTA).
// Dynamically caches x_act[K] via shared memory chunked per 1024 elements? No: K<=17408 -> L1 cache holds x,
// or if K <= 8192 load x into shared mem!
__global__ void ptq1_native_gemv_f32(
    const unsigned char* __restrict__ w_bytes, // [n_rows, nb * 28]
    const float* __restrict__ x,               // [n_cols, k_cols]
    float* __restrict__ y,                     // [n_cols, n_rows]
    int n_rows,
    int k_cols
) {
    int row = blockIdx.x * 4 + (threadIdx.x >> 5);
    int col = blockIdx.y;
    int lane = threadIdx.x & 31;
    if (row >= n_rows) return;

    int nb = k_cols / 128;
    const unsigned char* row_ptr = w_bytes + ((long long)row) * ((long long)nb * 28LL);
    const float* x_col = x + ((long long)col) * k_cols;

    const unsigned char pow3[5] = {1, 3, 9, 27, 81};
    float acc = 0.0f;

    // 1 warp processes nb blocks cleanly: thread `lane` handles block `b = lane, lane+32, ...`
    for (int b = lane; b < nb; b += 32) {
        const unsigned char* blk = row_ptr + b * 28;
        unsigned short d_bits = ((unsigned short)blk[26]) | (((unsigned short)blk[27]) << 8);
        float d = h2f(d_bits);
        const float* xb = x_col + b * 128;
        float bsum = 0.0f;
        int e = 0;
        // Stage c=16 (bytes 0..15, 5 trits)
        for (int n = 0; n < 5; ++n) {
            unsigned char p3 = pow3[n];
            for (int m = 0; m < 16; ++m) {
                unsigned char q = (unsigned char)(blk[m] * p3);
                int xi = (((unsigned int)q * 3u) >> 8) - 1;
                bsum += (float)xi * xb[e++];
            }
        }
        // Stage c=8 (bytes 16..23, 5 trits)
        for (int n = 0; n < 5; ++n) {
            unsigned char p3 = pow3[n];
            for (int m = 0; m < 8; ++m) {
                unsigned char q = (unsigned char)(blk[16 + m] * p3);
                int xi = (((unsigned int)q * 3u) >> 8) - 1;
                bsum += (float)xi * xb[e++];
            }
        }
        // Stage qh (bytes 24..25, 4 trits)
        for (int n = 0; n < 4; ++n) {
            unsigned char p3 = pow3[n];
            for (int h = 0; h < 2; ++h) {
                unsigned char q = (unsigned char)(blk[24 + h] * p3);
                int xi = (((unsigned int)q * 3u) >> 8) - 1;
                bsum += (float)xi * xb[e++];
            }
        }
        acc += bsum * d;
    }
    acc = warp_sum(acc);
    if (lane == 0) {
        y[((long long)col) * n_rows + row] = acc;
    }
}

// Memory-Native Coalesced Bit-Sliced K-Major Ternary GEMV (`M-H02` hypothesis):
// Weight layout is `[nb_chunks, 4_words, n_rows]` for `pos` and `neg` u32 planes, plus `[nb_chunks, n_rows]` f16 scales!
// Wait: every warp of 32 threads executes 32 adjacent output rows simultaneously, hitting 100% coalesced 128B transactions,
// caching activation blocks [128 floats] in shared memory for 100% warp broadcast reuse and ZERO intra-warp reductions!
// Grid: (ceil(n_rows / 128), n_cols), Block: 128 threads.
__global__ void ptq1_bitsliced_k_major_gemv_f32(
    const unsigned int* __restrict__ pos_kmajor,   // [nb, 4, n_rows]
    const unsigned int* __restrict__ neg_kmajor,   // [nb, 4, n_rows]
    const unsigned short* __restrict__ d_kmajor,   // [nb, n_rows]
    const float* __restrict__ x,                   // [n_cols, k_cols]
    float* __restrict__ y,                         // [n_cols, n_rows]
    int n_rows,
    int k_cols
) {
    int row = blockIdx.x * 128 + threadIdx.x;
    int col = blockIdx.y;
    int tid = threadIdx.x;
    bool valid = row < n_rows;

    int nb = k_cols / 128;
    const float* x_col = x + ((long long)col) * k_cols;
    __shared__ float xs[128];

    float acc = 0.0f;
    for (int b = 0; b < nb; ++b) {
        __syncthreads();
        xs[tid] = x_col[b * 128 + tid];
        __syncthreads();
        if (valid) {
            float d = h2f(d_kmajor[((long long)b) * n_rows + row]);
            float bsum = 0.0f;
            #pragma unroll
            for (int w = 0; w < 4; ++w) {
                long long idx = (((long long)b * 4 + w) * n_rows) + row;
                unsigned int pw = pos_kmajor[idx];
                unsigned int nw = neg_kmajor[idx];
                int base_e = w * 32;
                #pragma unroll
                for (int bit = 0; bit < 32; ++bit) {
                    int s = (int)((pw >> bit) & 1u) - (int)((nw >> bit) & 1u);
                    if (s != 0) bsum += (float)s * xs[base_e + bit];
                }
            }
            acc += bsum * d;
        }
    }
    if (valid) {
        y[((long long)col) * n_rows + row] = acc;
    }
}

// Fast Branchless Shared-X Row-Major Bit-Sliced Ternary GEMV (1 warp per row or 1 thread per row with K-major float/f16):
// Uses integer masked add/sub without `if (s != 0)` divergence!
__global__ void ptq1_bitsliced_k_major_branchless_f32(
    const unsigned int* __restrict__ pos_kmajor,
    const unsigned int* __restrict__ neg_kmajor,
    const unsigned short* __restrict__ d_kmajor,
    const float* __restrict__ x,
    float* __restrict__ y,
    int n_rows,
    int k_cols
) {
    int row = blockIdx.x * 128 + threadIdx.x;
    int col = blockIdx.y;
    int tid = threadIdx.x;
    bool valid = row < n_rows;

    int nb = k_cols / 128;
    const float* x_col = x + ((long long)col) * k_cols;
    __shared__ float xs[128];

    float acc = 0.0f;
    for (int b = 0; b < nb; ++b) {
        __syncthreads();
        xs[tid] = x_col[b * 128 + tid];
        __syncthreads();
        if (valid) {
            float d = h2f(d_kmajor[((long long)b) * n_rows + row]);
            float bsum = 0.0f;
            #pragma unroll
            for (int w = 0; w < 4; ++w) {
                long long idx = (((long long)b * 4 + w) * n_rows) + row;
                unsigned int pw = pos_kmajor[idx];
                unsigned int nw = neg_kmajor[idx];
                int base_e = w * 32;
                #pragma unroll
                for (int bit = 0; bit < 32; ++bit) {
                    float s = (float)((int)((pw >> bit) & 1u) - (int)((nw >> bit) & 1u));
                    bsum = fmaf(s, xs[base_e + bit], bsum);
                }
            }
            acc = fmaf(bsum, d, acc);
        }
    }
    if (valid) {
        y[((long long)col) * n_rows + row] = acc;
    }
}

// Quantize activation vector [n_cols, k_cols] -> packed K-major int8 words [n_cols, k_cols/4] + per-128 scale [n_cols, nb]
// Notice this uses per-128 dynamic scale so 4 elements pack into 1 int32 word for SM 8.6 __dp4a!
__global__ void quantize_act_i8_k128(
    const float* __restrict__ x,      // [n_cols, k_cols]
    int* __restrict__ x_i8x4,         // [n_cols, k_cols / 4]
    float* __restrict__ x_scale128,   // [n_cols, k_cols / 128]
    int k_cols
) {
    int col = blockIdx.x;
    int b = blockIdx.y;
    int tid = threadIdx.x; // 0..31 (each thread handles 4 consecutive elements: tid*4 .. +3)
    int nb = k_cols / 128;
    const float* xb = x + ((long long)col * k_cols + b * 128);

    float v0 = xb[tid * 4 + 0];
    float v1 = xb[tid * 4 + 1];
    float v2 = xb[tid * 4 + 2];
    float v3 = xb[tid * 4 + 3];
    float amax = fmaxf(fmaxf(fabsf(v0), fabsf(v1)), fmaxf(fabsf(v2), fabsf(v3)));
    for (int off = 16; off > 0; off >>= 1) {
        amax = fmaxf(amax, __shfl_xor_sync(0xffffffffu, amax, off));
    }
    float d = amax / 127.0f;
    float id = (d > 0.0f) ? (127.0f / amax) : 0.0f;
    if (tid == 0) {
        x_scale128[((long long)col * nb) + b] = d;
    }
    int q0 = __float2int_rn(v0 * id) & 0xff;
    int q1 = __float2int_rn(v1 * id) & 0xff;
    int q2 = __float2int_rn(v2 * id) & 0xff;
    int q3 = __float2int_rn(v3 * id) & 0xff;
    int packed = q0 | (q1 << 8) | (q2 << 16) | (q3 << 24);
    x_i8x4[((long long)col * (k_cols / 4)) + b * 32 + tid] = packed;
}

// Memory-Native Coalesced Bit-Sliced SM 8.6 __dp4a GEMV (`M-H02` peak candidate):
// Uses 2-bit-per-weight coalesced [nb, 4, n_rows] planes + warp-broadcast int32 activation blocks in shared mem
// + byte-expansion lookup into SM 8.6 __dp4a (4 INT8 MACs per cycle) + K-split tiling for full SM occupancy!
__global__ void ptq1_bitsliced_k_major_dp4a(
    const unsigned int* __restrict__ pos_kmajor,   // [nb, 4, n_rows]
    const unsigned int* __restrict__ neg_kmajor,   // [nb, 4, n_rows]
    const unsigned short* __restrict__ d_kmajor,   // [nb, n_rows]
    const int* __restrict__ x_i8x4,                // [n_cols, k_cols / 4]
    const float* __restrict__ x_scale128,          // [n_cols, nb]
    float* __restrict__ y,                         // [n_cols, n_rows]
    int n_rows,
    int k_cols
) {
    int row = blockIdx.x * 128 + threadIdx.x;
    int col = blockIdx.y;
    int tid = threadIdx.x;
    bool valid = row < n_rows;

    int nb = k_cols / 128;
    const int* x_col = x_i8x4 + ((long long)col) * (k_cols / 4);
    const float* s_col = x_scale128 + ((long long)col) * nb;
    __shared__ int xs[32];
    __shared__ float x_d;

    float acc = 0.0f;
    for (int b = 0; b < nb; ++b) {
        __syncthreads();
        if (tid < 32) xs[tid] = x_col[b * 32 + tid];
        if (tid == 0) x_d = s_col[b];
        __syncthreads();
        if (valid) {
            float dw = h2f(d_kmajor[((long long)b) * n_rows + row]) * x_d;
            int isum = 0;
            #pragma unroll
            for (int w = 0; w < 4; ++w) {
                long long idx = (((long long)b * 4 + w) * n_rows) + row;
                unsigned int pw = pos_kmajor[idx];
                unsigned int nw = neg_kmajor[idx];
                #pragma unroll
                for (int g = 0; g < 8; ++g) {
                    int shift = g * 4;
                    unsigned int pm = (pw >> shift) & 0x0fu;
                    unsigned int nm = (nw >> shift) & 0x0fu;
                    // Expand 4-bit masks into 4 signed bytes {0, +1, -1} using __byte_perm-free math:
                    // bit k in [0..3] maps to byte k: 0x01 if p, 0xff (-1) if n!
                    int p_bytes = (int)(((pm & 1u)      ) | (((pm & 2u) >> 1) << 8) | (((pm & 4u) >> 2) << 16) | (((pm & 8u) >> 3) << 24));
                    int n_bytes = (int)(((nm & 1u)      ) | (((nm & 2u) >> 1) << 8) | (((nm & 4u) >> 2) << 16) | (((nm & 8u) >> 3) << 24));
                    int xv = xs[w * 8 + g];
                    int ip = __dp4a(p_bytes, xv, 0);
                    int in = __dp4a(n_bytes, xv, 0);
                    isum += (ip - in);
                }
            }
            acc = fmaf((float)isum, dw, acc);
        }
    }
    if (valid) {
        y[((long long)col) * n_rows + row] = acc;
    }
}

// Q4_0 GEMV for blk.64 MTP layer weights
__global__ void q4_0_gemv_f32(
    const unsigned char* __restrict__ w_bytes,
    const float* __restrict__ x,
    float* __restrict__ y,
    int n_rows,
    int k_cols
) {
    int row = blockIdx.x * 4 + (threadIdx.x >> 5);
    int col = blockIdx.y;
    int lane = threadIdx.x & 31;
    if (row >= n_rows) return;
    int nb = k_cols / 32;
    const unsigned char* row_ptr = w_bytes + ((long long)row) * ((long long)nb * 18LL);
    const float* x_col = x + ((long long)col) * k_cols;
    float acc = 0.0f;
    for (int b = lane; b < nb; b += 32) {
        const unsigned char* blk = row_ptr + b * 18;
        unsigned short d_bits = ((unsigned short)blk[0]) | (((unsigned short)blk[1]) << 8);
        float d = h2f(d_bits);
        const float* xb = x_col + b * 32;
        float bsum = 0.0f;
        #pragma unroll
        for (int j = 0; j < 16; ++j) {
            unsigned char byte = blk[2 + j];
            int x0 = (int)(byte & 0x0f) - 8;
            int x1 = (int)(byte >> 4) - 8;
            bsum = fmaf((float)x0, xb[j], bsum);
            bsum = fmaf((float)x1, xb[j + 16], bsum);
        }
        acc = fmaf(bsum, d, acc);
    }
    acc = warp_sum(acc);
    if (lane == 0) y[((long long)col) * n_rows + row] = acc;
}

// ---------------------------------------------------------------------------
// 3. Vocab Projection: Fused Block Argmax vs Standalone Argmax
// ---------------------------------------------------------------------------

__global__ void argmax_f32(
    const float* __restrict__ logits, // [n_cols, n_vocab]
    float* __restrict__ blk_max_val,
    int* __restrict__ blk_max_idx,
    int n_vocab
) {
    int blk = blockIdx.x;
    int col = blockIdx.y;
    int tid = threadIdx.x;
    const float* lcol = logits + ((long long)col) * n_vocab;

    float best_v = -1e30f;
    int best_i = -1;
    for (int i = blk * 256 + tid; i < n_vocab; i += gridDim.x * 256) {
        float v = lcol[i];
        if (v > best_v) { best_v = v; best_i = i; }
    }
    for (int off = 16; off > 0; off >>= 1) {
        float ov = __shfl_xor_sync(0xffffffffu, best_v, off);
        int oi = __shfl_xor_sync(0xffffffffu, best_i, off);
        if (ov > best_v || (ov == best_v && oi >= 0 && (best_i < 0 || oi < best_i))) {
            best_v = ov; best_i = oi;
        }
    }
    __shared__ float sm_v[8];
    __shared__ int sm_i[8];
    int wid = tid >> 5;
    int lane = tid & 31;
    if (lane == 0) { sm_v[wid] = best_v; sm_i[wid] = best_i; }
    __syncthreads();
    if (wid == 0) {
        float bv = (lane < 8) ? sm_v[lane] : -1e30f;
        int bi = (lane < 8) ? sm_i[lane] : -1;
        for (int off = 4; off > 0; off >>= 1) {
            float ov = __shfl_xor_sync(0xffffffffu, bv, off);
            int oi = __shfl_xor_sync(0xffffffffu, bi, off);
            if (ov > bv || (ov == bv && oi >= 0 && (bi < 0 || oi < bi))) {
                bv = ov; bi = oi;
            }
        }
        if (lane == 0) {
            long long out_off = ((long long)col) * gridDim.x + blk;
            blk_max_val[out_off] = bv;
            blk_max_idx[out_off] = bi;
        }
    }
}

// Fused LM-Head K-Major Bit-Sliced Ternary Projection + Block Argmax Epilogue:
// NEVER writes 248,320 FP32 logits to global VRAM (~993 KB eliminated per token)!
// Grid: (ceil(n_vocab / 128), n_cols), Block: 128 threads.
__global__ void ptq1_lm_head_fused_argmax(
    const unsigned int* __restrict__ pos_kmajor,
    const unsigned int* __restrict__ neg_kmajor,
    const unsigned short* __restrict__ d_kmajor,
    const float* __restrict__ x,
    float* __restrict__ blk_max_val, // [n_cols, gridDim.x]
    int* __restrict__ blk_max_idx,   // [n_cols, gridDim.x]
    int n_vocab,
    int k_cols
) {
    int row = blockIdx.x * 128 + threadIdx.x;
    int col = blockIdx.y;
    int tid = threadIdx.x;
    bool valid = row < n_vocab;

    int nb = k_cols / 128;
    const float* x_col = x + ((long long)col) * k_cols;
    __shared__ float xs[128];

    float acc = 0.0f;
    for (int b = 0; b < nb; ++b) {
        __syncthreads();
        xs[tid] = x_col[b * 128 + tid];
        __syncthreads();
        if (valid) {
            float d = h2f(d_kmajor[((long long)b) * n_vocab + row]);
            float bsum = 0.0f;
            #pragma unroll
            for (int w = 0; w < 4; ++w) {
                long long idx = (((long long)b * 4 + w) * n_vocab) + row;
                unsigned int pw = pos_kmajor[idx];
                unsigned int nw = neg_kmajor[idx];
                int base_e = w * 32;
                #pragma unroll
                for (int bit = 0; bit < 32; ++bit) {
                    float s = (float)((int)((pw >> bit) & 1u) - (int)((nw >> bit) & 1u));
                    bsum = fmaf(s, xs[base_e + bit], bsum);
                }
            }
            acc = fmaf(bsum, d, acc);
        }
    }

    float best_v = valid ? acc : -1e30f;
    int best_i = valid ? row : -1;
    for (int off = 16; off > 0; off >>= 1) {
        float ov = __shfl_xor_sync(0xffffffffu, best_v, off);
        int oi = __shfl_xor_sync(0xffffffffu, best_i, off);
        if (ov > best_v || (ov == best_v && oi >= 0 && (best_i < 0 || oi < best_i))) {
            best_v = ov; best_i = oi;
        }
    }
    __shared__ float sm_v[4];
    __shared__ int sm_i[4];
    int wid = tid >> 5;
    int lane = tid & 31;
    if (lane == 0) { sm_v[wid] = best_v; sm_i[wid] = best_i; }
    __syncthreads();
    if (wid == 0) {
        float bv = (lane < 4) ? sm_v[lane] : -1e30f;
        int bi = (lane < 4) ? sm_i[lane] : -1;
        for (int off = 2; off > 0; off >>= 1) {
            float ov = __shfl_xor_sync(0xffffffffu, bv, off);
            int oi = __shfl_xor_sync(0xffffffffu, bi, off);
            if (ov > bv || (ov == bv && oi >= 0 && (bi < 0 || oi < bi))) {
                bv = ov; bi = oi;
            }
        }
        if (lane == 0) {
            long long out_off = ((long long)col) * gridDim.x + blockIdx.x;
            blk_max_val[out_off] = bv;
            blk_max_idx[out_off] = bi;
        }
    }
}

// ---------------------------------------------------------------------------
// 4. Fused Gated DeltaNet Ops + Conv1D + Attention + Residual Ops
// ---------------------------------------------------------------------------

// Fused Conv1D (depthwise kernel=4) + SiLU + per-head L2_NORM on Q/K (first 32*128 = 4096 dims).
// `conv_state` is [3, 10240] rolling buffer. If `commit_state != 0`, updates conv_state for single-token step;
// otherwise evaluates non-destructively (safe for speculative verification!).
// Grid: (10240 / 256 = 40), Block: 256 threads.
__global__ void fused_conv1d_silu_step(
    const float* __restrict__ qkv_cur,      // [10240]
    float* __restrict__ conv_state,         // [3, 10240]
    const float* __restrict__ conv_w,       // [4, 10240] -> GGML layout [4, 10240] stride 4 per col! Check layout!
    float* __restrict__ qkv_silu_out,       // [10240]
    int conv_w_row_major,                   // 1 if [10240, 4] (ggml ne0=4, ne1=10240 -> 4 consecutive per channel!), 0 if [4, 10240]
    int commit_state
) {
    int c = blockIdx.x * 256 + threadIdx.x;
    if (c >= 10240) return;

    float s0 = conv_state[0 * 10240 + c];
    float s1 = conv_state[1 * 10240 + c];
    float s2 = conv_state[2 * 10240 + c];
    float x3 = qkv_cur[c];

    float w0, w1, w2, w3;
    if (conv_w_row_major) {
        w0 = conv_w[c * 4 + 0];
        w1 = conv_w[c * 4 + 1];
        w2 = conv_w[c * 4 + 2];
        w3 = conv_w[c * 4 + 3];
    } else {
        w0 = conv_w[0 * 10240 + c];
        w1 = conv_w[1 * 10240 + c];
        w2 = conv_w[2 * 10240 + c];
        w3 = conv_w[3 * 10240 + c];
    }

    float raw = s0 * w0 + s1 * w1 + s2 * w2 + x3 * w3;
    float silu = raw / (1.0f + expf(-raw));
    qkv_silu_out[c] = silu;

    if (commit_state) {
        conv_state[0 * 10240 + c] = s1;
        conv_state[1 * 10240 + c] = s2;
        conv_state[2 * 10240 + c] = x3;
    }
}

// Per-head L2 norm across Q (16 heads) and K (16 heads), dims 0..4096 of qkv_silu_out.
// Grid: (32), Block: 128 threads (1 head of 128 dims per block).
__global__ void l2_norm_qk_gdn_inplace(
    float* __restrict__ qkv_silu, // [10240]
    float eps
) {
    int h = blockIdx.x; // 0..31
    int tid = threadIdx.x; // 0..127
    float v = qkv_silu[h * 128 + tid];
    float sq = warp_sum(v * v);
    __shared__ float wsum[4];
    int wid = tid >> 5;
    int lane = tid & 31;
    if (lane == 0) wsum[wid] = sq;
    __syncthreads();
    if (wid == 0) {
        float tot = (lane < 4) ? wsum[lane] : 0.0f;
        tot = warp_sum(tot);
        if (lane == 0) wsum[0] = rsqrtf(fmaxf(tot, eps * eps));
    }
    __syncthreads();
    qkv_silu[h * 128 + tid] = v * wsum[0];
}

// Fused Gated DeltaNet Recurrent Step + Head RMSNorm + SwiGLU(z) + GDN-V Permutation!
// Eliminates PERMUTE + CONT + RMS_NORM + SWIGLU + CPY node overhead in stock ggml.
// Note: qkv_silu holds [Q:16*128, K:16*128, V:48*128].
// Grid: (48 heads), Block: 256 threads (each thread handles 64 elems of 128x128 S, or 1 warp = 2 columns = 4 warps = 8 cols -> loops 16 chunks of 8 cols, wait: 128 threads = 4 warps = 4 cols per iter x 32 iters!).
// Even cleaner: Grid: (48 heads), Block: 128 threads = 4 warps, each warp handles 32 columns sequentially in registers?
// Actually: 128 threads, each thread owns COLUMN `col = tid` (`0..127`) or ROW `row = tid`?
// If thread `row = tid` (`0..127`)? No, `1` thread per col would do loop over 128 rows = 128 regs.
// With Grid (48 heads, 16 col_groups), Block (256 threads = 8 warps -> 8 columns/CTA? Wait: 48 * 16 = 768 CTAs!):
// Each CTA handles 8 columns (`1 warp per column`, `lane = 0..31`, `rows_per_lane = 4` -> ONLY 4 floats per thread!!).
// If `commit_state == 0`, reads `state_in` without writing back to `state_out` (transactional isolation!).
__global__ void gdn_recurrent_step_tiles_f32(
    const float* __restrict__ qkv_silu,   // [10240]
    const float* __restrict__ alpha_raw,  // [48]
    const float* __restrict__ beta_raw,   // [48]
    const float* __restrict__ dt_bias,    // [48]
    const float* __restrict__ a_param,    // [48]
    const float* __restrict__ state_in,   // [48, 128, 128] ([head, col, row])
    float* __restrict__ state_out,        // [48, 128, 128] (can equal state_in on commit)
    float* __restrict__ attn_out_raw,     // [48, 128]
    int commit_state
) {
    int h = blockIdx.x; // 0..47
    int wid = threadIdx.x >> 5; // 0..7
    int lane = threadIdx.x & 31;
    int col = blockIdx.y * 8 + wid; // 0..127
    if (col >= 128) return;

    int hk = h % 16;
    const float* q = qkv_silu + hk * 128;
    const float* k = qkv_silu + 2048 + hk * 128;
    const float* v = qkv_silu + 4096 + h * 128;

    float a_x = alpha_raw[h] + dt_bias[h];
    float sp = (a_x > 20.0f) ? a_x : logf(1.0f + expf(a_x));
    float g_val = expf(a_param[h] * sp);
    float beta_val = 1.0f / (1.0f + expf(-beta_raw[h]));
    float q_scale = 1.0f / sqrtf(128.0f);

    long long col_off = (((long long)h * 128LL) + col) * 128LL;
    float s0 = state_in[col_off + lane];
    float s1 = state_in[col_off + 32 + lane];
    float s2 = state_in[col_off + 64 + lane];
    float s3 = state_in[col_off + 96 + lane];

    float k0 = k[lane];
    float k1 = k[32 + lane];
    float k2 = k[64 + lane];
    float k3 = k[96 + lane];

    float kv_part = s0 * k0 + s1 * k1 + s2 * k2 + s3 * k3;
    float kv_col = warp_sum(kv_part);
    float delta_col = (v[col] - g_val * kv_col) * beta_val;

    s0 = g_val * s0 + k0 * delta_col;
    s1 = g_val * s1 + k1 * delta_col;
    s2 = g_val * s2 + k2 * delta_col;
    s3 = g_val * s3 + k3 * delta_col;

    if (commit_state) {
        state_out[col_off + lane] = s0;
        state_out[col_off + 32 + lane] = s1;
        state_out[col_off + 64 + lane] = s2;
        state_out[col_off + 96 + lane] = s3;
    }

    float o_part = (s0 * q[lane] + s1 * q[32 + lane] + s2 * q[64 + lane] + s3 * q[96 + lane]) * q_scale;
    float o_col = warp_sum(o_part);
    if (lane == 0) {
        attn_out_raw[h * 128 + col] = o_col;
    }
}

// Fused Post-GDN: Head RMSNorm(attn_out_raw) * ssm_norm * SiLU(z) -> gdn_v_perm [128,16,3]->[128,3,16]
// + explicit signs[6144] + normalized FWHT-1024 across all 6 chunks!
// Grid: (1), Block: 512 threads? Wait: 6144 floats is 24 KiB smem! Each block can do 1024 or 1 block (512 threads) does all 6144 (12 floats/thread)!
// Let's keep RMSNorm + SwiGLU + Permute + Signs separate from fwht1024_signs_f32 (`6144 / 1024 = 6` blocks) for clean generality across 1..N tokens!
// Grid: (48 heads, n_cols), Block: 128 threads.
__global__ void fused_gdn_norm_swiglu_perm_signs(
    const float* __restrict__ attn_raw,  // [n_cols, 48, 128]
    const float* __restrict__ z_gate,    // [n_cols, 48, 128]
    const float* __restrict__ ssm_norm,  // [128]
    const float* __restrict__ signs6144, // [6144] or nullptr
    float* __restrict__ out_6144,        // [n_cols, 6144] permuted + signed ready for FWHT-1024
    float eps
) {
    int h = blockIdx.x; // 0..47
    int col = blockIdx.y;
    int tid = threadIdx.x; // 0..127
    long long c_off = ((long long)col) * 6144LL;
    float v = attn_raw[c_off + h * 128 + tid];
    float sq = warp_sum(v * v);
    __shared__ float wsum[4];
    int wid = tid >> 5;
    int lane = tid & 31;
    if (lane == 0) wsum[wid] = sq;
    __syncthreads();
    if (wid == 0) {
        float tot = (lane < 4) ? wsum[lane] : 0.0f;
        tot = warp_sum(tot);
        if (lane == 0) wsum[0] = rsqrtf(tot * (1.0f / 128.0f) + eps);
    }
    __syncthreads();
    float normed = v * wsum[0] * ssm_norm[tid];
    float zv = z_gate[c_off + h * 128 + tid];
    float z_silu = zv / (1.0f + expf(-zv));
    float val = normed * z_silu;

    // gdn_v_perm: input layout {128, 16, 3} -> h = r * 16 + k -> output {128, 3, 16} -> dst_head = k * 3 + r
    int r_idx = h / 16;
    int k_idx = h - r_idx * 16;
    int dst_idx = (k_idx * 3 + r_idx) * 128 + tid;
    if (signs6144 != nullptr) val *= signs6144[dst_idx];
    out_6144[c_off + dst_idx] = val;
}

// ---------------------------------------------------------------------------
// 5. Full-Attention QK-Norm, Partial M-RoPE (64 dims), GQA Attention & Merge
// ---------------------------------------------------------------------------

// Splits q_full [24, 512] -> q_normed_roped [24, 256] + gate [24, 256],
// normalizes K [4, 256] + applies partial RoPE (n_rot=64, theta=1e7), and optionally writes KV cache FP16!
__global__ void full_attn_qkv_prep_f32(
    const float* __restrict__ q_full,    // [24 * 512] = [24 heads, (256 q + 256 gate)]
    const float* __restrict__ k_in,      // [4 * 256]
    const float* __restrict__ v_in,      // [4 * 256]
    const float* __restrict__ q_norm_w,  // [256]
    const float* __restrict__ k_norm_w,  // [256]
    float* __restrict__ q_out,           // [24 * 256]
    float* __restrict__ gate_out,        // [24 * 256]
    unsigned short* __restrict__ k_cache_f16, // [max_ctx, 4, 256] (if non-null)
    unsigned short* __restrict__ v_cache_f16, // [max_ctx, 4, 256] (if non-null)
    int pos,
    int n_rot,
    float rope_freq_base,
    float eps
) {
    int h = blockIdx.x; // 0..27 (0..23 Q heads, 24..27 K/V heads)
    int tid = threadIdx.x; // 0..255
    __shared__ float wsum[8];
    int wid = tid >> 5;
    int lane = tid & 31;

    if (h < 24) {
        float qv = q_full[h * 512 + tid];
        float gv = q_full[h * 512 + 256 + tid];
        gate_out[h * 256 + tid] = gv;
        float sq = warp_sum(qv * qv);
        if (lane == 0) wsum[wid] = sq;
        __syncthreads();
        if (wid == 0) {
            float tot = (lane < 8) ? wsum[lane] : 0.0f;
            tot = warp_sum(tot);
            if (lane == 0) wsum[0] = rsqrtf(tot * (1.0f / 256.0f) + eps);
        }
        __syncthreads();
        float normed = qv * wsum[0] * q_norm_w[tid];
        // NeoX half-split rotary on dims 0..n_rot (pairs (i, i + n_rot/2) for i < n_rot/2)
        int half_rot = n_rot >> 1;
        __shared__ float sm_q[256];
        sm_q[tid] = normed;
        __syncthreads();
        if (tid < half_rot) {
            float freq = powf(rope_freq_base, -(float)(2 * tid) / (float)n_rot);
            float ang = (float)pos * freq;
            float c = cosf(ang);
            float s = sinf(ang);
            float x0 = sm_q[tid];
            float x1 = sm_q[tid + half_rot];
            q_out[h * 256 + tid] = x0 * c - x1 * s;
            q_out[h * 256 + tid + half_rot] = x0 * s + x1 * c;
        } else if (tid >= n_rot) {
            q_out[h * 256 + tid] = normed;
        }
    } else {
        int kh = h - 24;
        float kv = k_in[kh * 256 + tid];
        float vv = v_in[kh * 256 + tid];
        float sq = warp_sum(kv * kv);
        if (lane == 0) wsum[wid] = sq;
        __syncthreads();
        if (wid == 0) {
            float tot = (lane < 8) ? wsum[lane] : 0.0f;
            tot = warp_sum(tot);
            if (lane == 0) wsum[0] = rsqrtf(tot * (1.0f / 256.0f) + eps);
        }
        __syncthreads();
        float normed = kv * wsum[0] * k_norm_w[tid];
        int half_rot = n_rot >> 1;
        __shared__ float sm_k[256];
        sm_k[tid] = normed;
        __syncthreads();
        float k_fin = normed;
        if (tid < half_rot) {
            float freq = powf(rope_freq_base, -(float)(2 * tid) / (float)n_rot);
            float ang = (float)pos * freq;
            float c = cosf(ang);
            float s = sinf(ang);
            k_fin = sm_k[tid] * c - sm_k[tid + half_rot] * s;
        } else if (tid < n_rot) {
            int i0 = tid - half_rot;
            float freq = powf(rope_freq_base, -(float)(2 * i0) / (float)n_rot);
            float ang = (float)pos * freq;
            float c = cosf(ang);
            float s = sinf(ang);
            k_fin = sm_k[i0] * s + sm_k[tid] * c;
        }
        long long dst_off = (((long long)pos * 4LL) + kh) * 256LL + tid;
        if (k_cache_f16 != nullptr) k_cache_f16[dst_off] = f2h(k_fin);
        if (v_cache_f16 != nullptr) v_cache_f16[dst_off] = f2h(vv);
    }
}

// GPU GQA Partial/Full Attention (FP16 KV cache, 24 Q / 4 KV, d=256)
// Outputs either normalized gated output (if `m_out == nullptr`) OR partial LSE (m_max, l_sum, out_num).
// Grid: (24 Q heads), Block: 256 threads (1 thread per head_dim element `d = 0..255`).
__global__ void gqa_flash_decode_fp16_f32(
    const float* __restrict__ q,          // [24, 256]
    const float* __restrict__ gate,       // [24, 256] (if apply_gate != 0)
    const unsigned short* __restrict__ k_cache_f16, // [n_kv, 4, 256]
    const unsigned short* __restrict__ v_cache_f16, // [n_kv, 4, 256]
    float* __restrict__ out,              // [24, 256]
    float* __restrict__ m_out,            // [24] or nullptr
    float* __restrict__ l_out,            // [24] or nullptr
    int t_start,
    int t_end,
    float scale,
    int apply_gate_finalize
) {
    int qh = blockIdx.x;
    int kh = qh / 6;
    int tid = threadIdx.x; // 0..255
    int wid = tid >> 5;
    int lane = tid & 31;

    float qv = q[qh * 256 + tid] * scale;
    float m_max = -1e30f;
    float l_sum = 0.0f;
    float acc = 0.0f;
    __shared__ float wsum[8];

    for (int t = t_start; t < t_end; ++t) {
        long long kv_off = (((long long)t * 4LL) + kh) * 256LL + tid;
        float kv = h2f(k_cache_f16[kv_off]);
        float vv = h2f(v_cache_f16[kv_off]);
        float p = warp_sum(qv * kv);
        if (lane == 0) wsum[wid] = p;
        __syncthreads();
        if (wid == 0) {
            float tot = (lane < 8) ? wsum[lane] : 0.0f;
            tot = warp_sum(tot);
            if (lane == 0) wsum[0] = tot;
        }
        __syncthreads();
        float logit = wsum[0];
        float m_new = fmaxf(m_max, logit);
        float alpha = (l_sum > 0.0f) ? expf(m_max - m_new) : 0.0f;
        float w = expf(logit - m_new);
        acc = acc * alpha + w * vv;
        l_sum = l_sum * alpha + w;
        m_max = m_new;
    }

    if (apply_gate_finalize) {
        float inv_l = (l_sum > 0.0f) ? (1.0f / l_sum) : 0.0f;
        float gv = gate[qh * 256 + tid];
        float sig = 1.0f / (1.0f + expf(-gv));
        out[qh * 256 + tid] = (acc * inv_l) * sig;
    } else {
        out[qh * 256 + tid] = acc;
        if (tid == 0) {
            if (m_out != nullptr) m_out[qh] = m_max;
            if (l_out != nullptr) l_out[qh] = l_sum;
        }
    }
}

// Exact LSE Partition Merge + Gate Epilogue (`Expedition C` sufficiency composition on GPU)
// Merges GPU suffix partial (m_a, l_a, out_num_a) + CPU prefix partial (m_b, l_b, out_num_b) and applies sigmoid gate!
// Grid: (24 Q heads), Block: 256 threads.
__global__ void merge_partial_lse_gated_f32(
    const float* __restrict__ out_a,
    const float* __restrict__ m_a,
    const float* __restrict__ l_a,
    const float* __restrict__ out_b,
    const float* __restrict__ m_b,
    const float* __restrict__ l_b,
    const float* __restrict__ gate,
    float* __restrict__ out_final
) {
    int qh = blockIdx.x;
    int tid = threadIdx.x;
    float ma = m_a[qh], mb = m_b[qh];
    float la = l_a[qh], lb = l_b[qh];
    float m_new = fmaxf(ma, mb);
    float wa = (la > 0.0f) ? expf(ma - m_new) : 0.0f;
    float wb = (lb > 0.0f) ? expf(mb - m_new) : 0.0f;
    float l_new = wa * la + wb * lb;
    float inv_l = (l_new > 0.0f) ? (1.0f / l_new) : 0.0f;
    float num = wa * out_a[qh * 256 + tid] + wb * out_b[qh * 256 + tid];
    float sig = 1.0f / (1.0f + expf(-gate[qh * 256 + tid]));
    out_final[qh * 256 + tid] = (num * inv_l) * sig;
}

// Elementwise SwiGLU(gate, up) = silu(gate) * up
__global__ void swiglu_f32(
    const float* __restrict__ gate,
    const float* __restrict__ up,
    float* __restrict__ out,
    int n
) {
    int i = blockIdx.x * 256 + threadIdx.x;
    if (i >= n) return;
    float g = gate[i];
    out[i] = (g / (1.0f + expf(-g))) * up[i];
}

// Residual add: a[i] += b[i]
__global__ void add_inplace_f32(float* __restrict__ a, const float* __restrict__ b, int n) {
    int i = blockIdx.x * 256 + threadIdx.x;
    if (i < n) a[i] += b[i];
}

// Memory-Native Coalesced K-Major PTQ1_0 SoA GEMV (`1.75 bpw`, ZERO VRAM overhead):
// Layout is `[nb, 7, n_rows]` u32 words: each 28-byte block packed as 7 coalesced u32 reads across 32 adjacent rows!
// Grid: (ceil(n_rows / 128), n_cols), Block: 128 threads.
__global__ void ptq1_soa_k_major_f32(
    const unsigned int* __restrict__ w_soa, // [nb, 7, n_rows]
    const float* __restrict__ x,            // [n_cols, k_cols]
    float* __restrict__ y,                  // [n_cols, n_rows]
    int n_rows,
    int k_cols
) {
    int row = blockIdx.x * 128 + threadIdx.x;
    int col = blockIdx.y;
    int tid = threadIdx.x;
    bool valid = row < n_rows;

    int nb = k_cols / 128;
    const float* x_col = x + ((long long)col) * k_cols;
    __shared__ float xs[128];
    const unsigned char pow3[5] = {1, 3, 9, 27, 81};

    float acc = 0.0f;
    for (int b = 0; b < nb; ++b) {
        __syncthreads();
        xs[tid] = x_col[b * 128 + tid];
        __syncthreads();
        if (valid) {
            long long base_idx = ((long long)b * 7LL) * n_rows + row;
            unsigned int w0 = w_soa[base_idx + 0LL * n_rows];
            unsigned int w1 = w_soa[base_idx + 1LL * n_rows];
            unsigned int w2 = w_soa[base_idx + 2LL * n_rows];
            unsigned int w3 = w_soa[base_idx + 3LL * n_rows];
            unsigned int w4 = w_soa[base_idx + 4LL * n_rows];
            unsigned int w5 = w_soa[base_idx + 5LL * n_rows];
            unsigned int w6 = w_soa[base_idx + 6LL * n_rows];
            float d = h2f((unsigned short)(w6 >> 16));
            unsigned int ws[6] = {w0, w1, w2, w3, w4, w5};
            float bsum = 0.0f;
            int e = 0;
            #pragma unroll
            for (int n = 0; n < 5; ++n) {
                unsigned int p3 = pow3[n];
                #pragma unroll
                for (int w = 0; w < 4; ++w) {
                    unsigned int uw = ws[w];
                    #pragma unroll
                    for (int s = 0; s < 4; ++s) {
                        unsigned char byte_val = (unsigned char)((uw >> (s * 8)) & 0xffu);
                        unsigned char q = (unsigned char)(byte_val * p3);
                        int xi = (int)(((unsigned int)q * 3u) >> 8) - 1;
                        bsum = fmaf((float)xi, xs[e++], bsum);
                    }
                }
            }
            #pragma unroll
            for (int n = 0; n < 5; ++n) {
                unsigned int p3 = pow3[n];
                #pragma unroll
                for (int w = 4; w < 6; ++w) {
                    unsigned int uw = ws[w];
                    #pragma unroll
                    for (int s = 0; s < 4; ++s) {
                        unsigned char byte_val = (unsigned char)((uw >> (s * 8)) & 0xffu);
                        unsigned char q = (unsigned char)(byte_val * p3);
                        int xi = (int)(((unsigned int)q * 3u) >> 8) - 1;
                        bsum = fmaf((float)xi, xs[e++], bsum);
                    }
                }
            }
            #pragma unroll
            for (int n = 0; n < 4; ++n) {
                unsigned int p3 = pow3[n];
                for (int h = 0; h < 2; ++h) {
                    unsigned char byte_val = (unsigned char)((w6 >> (h * 8)) & 0xffu);
                    unsigned char q = (unsigned char)(byte_val * p3);
                    int xi = (int)(((unsigned int)q * 3u) >> 8) - 1;
                    bsum = fmaf((float)xi, xs[e++], bsum);
                }
            }
            acc = fmaf(bsum, d, acc);
        }
    }
    if (valid) {
        y[((long long)col) * n_rows + row] = acc;
    }
}

// High-Occupancy 4-Warp K-Parallel 1.75 bpw SoA Ternary GEMV:
// Each CTA handles 32 adjacent output rows (`lane = 0..31` -> 100% coalesced 128B transactions)
// with 4 warps (`wid = 0..3`, 128 threads/CTA) splitting K blocks (`b = wid, wid+4, ...`), maximizing
// SM occupancy across 68 SMs even on N=5120 (160 CTAs) and N=6144 (192 CTAs)!
// Supports N_COLS>=1 via grid.y = n_cols.
// Grid: (ceil(n_rows / 32), n_cols), Block: 128 threads.
__global__ void ptq1_soa_k_major_4warp_f32(
    const unsigned int* __restrict__ w_soa, // [nb, 7, n_rows]
    const float* __restrict__ x,            // [n_cols, k_cols]
    float* __restrict__ y,                  // [n_cols, n_rows]
    int n_rows,
    int k_cols
) {
    int lane = threadIdx.x & 31;
    int wid  = threadIdx.x >> 5; // 0..3
    int row  = blockIdx.x * 32 + lane;
    int col  = blockIdx.y;
    bool valid = row < n_rows;

    int nb = k_cols / 128;
    const float* x_col = x + ((long long)col) * k_cols;
    __shared__ float xs[4][128]; // 2 KiB total (one 128-float activation block per warp)
    __shared__ float reduce_smem[4][32];
    const unsigned char pow3[5] = {1, 3, 9, 27, 81};

    float acc = 0.0f;
    for (int b = wid; b < nb; b += 4) {
        // Each warp's 32 threads load 4 floats each for its own activation block xs[wid][0..127]!
        const float* xb = x_col + b * 128;
        xs[wid][lane]       = xb[lane];
        xs[wid][lane + 32]  = xb[lane + 32];
        xs[wid][lane + 64]  = xb[lane + 64];
        xs[wid][lane + 96]  = xb[lane + 96];
        __syncwarp();

        if (valid) {
            long long base_idx = ((long long)b * 7LL) * n_rows + row;
            unsigned int w0 = w_soa[base_idx + 0LL * n_rows];
            unsigned int w1 = w_soa[base_idx + 1LL * n_rows];
            unsigned int w2 = w_soa[base_idx + 2LL * n_rows];
            unsigned int w3 = w_soa[base_idx + 3LL * n_rows];
            unsigned int w4 = w_soa[base_idx + 4LL * n_rows];
            unsigned int w5 = w_soa[base_idx + 5LL * n_rows];
            unsigned int w6 = w_soa[base_idx + 6LL * n_rows];
            float d = h2f((unsigned short)(w6 >> 16));
            unsigned int ws[6] = {w0, w1, w2, w3, w4, w5};
            float bsum = 0.0f;
            int e = 0;
            #pragma unroll
            for (int n = 0; n < 5; ++n) {
                unsigned int p3 = pow3[n];
                #pragma unroll
                for (int w = 0; w < 4; ++w) {
                    unsigned int uw = ws[w];
                    #pragma unroll
                    for (int s = 0; s < 4; ++s) {
                        unsigned char byte_val = (unsigned char)((uw >> (s * 8)) & 0xffu);
                        unsigned char q = (unsigned char)(byte_val * p3);
                        int xi = (int)(((unsigned int)q * 3u) >> 8) - 1;
                        bsum = fmaf((float)xi, xs[wid][e++], bsum);
                    }
                }
            }
            #pragma unroll
            for (int n = 0; n < 5; ++n) {
                unsigned int p3 = pow3[n];
                #pragma unroll
                for (int w = 4; w < 6; ++w) {
                    unsigned int uw = ws[w];
                    #pragma unroll
                    for (int s = 0; s < 4; ++s) {
                        unsigned char byte_val = (unsigned char)((uw >> (s * 8)) & 0xffu);
                        unsigned char q = (unsigned char)(byte_val * p3);
                        int xi = (int)(((unsigned int)q * 3u) >> 8) - 1;
                        bsum = fmaf((float)xi, xs[wid][e++], bsum);
                    }
                }
            }
            #pragma unroll
            for (int n = 0; n < 4; ++n) {
                unsigned int p3 = pow3[n];
                for (int h = 0; h < 2; ++h) {
                    unsigned char byte_val = (unsigned char)((w6 >> (h * 8)) & 0xffu);
                    unsigned char q = (unsigned char)(byte_val * p3);
                    int xi = (int)(((unsigned int)q * 3u) >> 8) - 1;
                    bsum = fmaf((float)xi, xs[wid][e++], bsum);
                }
            }
            acc = fmaf(bsum, d, acc);
        }
    }
    reduce_smem[wid][lane] = acc;
    __syncthreads();
    if (wid == 0 && valid) {
        float sum = reduce_smem[0][lane] + reduce_smem[1][lane] + reduce_smem[2][lane] + reduce_smem[3][lane];
        y[((long long)col) * n_rows + row] = sum;
    }
}

// Fused 1.75 bpw SoA LM-Head + Block Argmax Epilogue (zero logit buffer + zero weight bloat!)
// Grid: (ceil(n_vocab / 128), n_cols), Block: 128 threads.
__global__ void ptq1_soa_lm_head_fused_argmax(
    const unsigned int* __restrict__ w_soa, // [nb, 7, n_vocab]
    const float* __restrict__ x,            // [n_cols, k_cols]
    float* __restrict__ blk_max_val,        // [n_cols, gridDim.x]
    int* __restrict__ blk_max_idx,          // [n_cols, gridDim.x]
    int n_vocab,
    int k_cols
) {
    int row = blockIdx.x * 128 + threadIdx.x;
    int col = blockIdx.y;
    int tid = threadIdx.x;
    bool valid = row < n_vocab;

    int nb = k_cols / 128;
    const float* x_col = x + ((long long)col) * k_cols;
    __shared__ float xs[128];
    const unsigned char pow3[5] = {1, 3, 9, 27, 81};

    float acc = 0.0f;
    for (int b = 0; b < nb; ++b) {
        __syncthreads();
        xs[tid] = x_col[b * 128 + tid];
        __syncthreads();
        if (valid) {
            long long base_idx = ((long long)b * 7LL) * n_vocab + row;
            unsigned int w0 = w_soa[base_idx + 0LL * n_vocab];
            unsigned int w1 = w_soa[base_idx + 1LL * n_vocab];
            unsigned int w2 = w_soa[base_idx + 2LL * n_vocab];
            unsigned int w3 = w_soa[base_idx + 3LL * n_vocab];
            unsigned int w4 = w_soa[base_idx + 4LL * n_vocab];
            unsigned int w5 = w_soa[base_idx + 5LL * n_vocab];
            unsigned int w6 = w_soa[base_idx + 6LL * n_vocab];
            float d = h2f((unsigned short)(w6 >> 16));
            unsigned int ws[6] = {w0, w1, w2, w3, w4, w5};
            float bsum = 0.0f;
            int e = 0;
            #pragma unroll
            for (int n = 0; n < 5; ++n) {
                unsigned int p3 = pow3[n];
                #pragma unroll
                for (int w = 0; w < 4; ++w) {
                    unsigned int uw = ws[w];
                    #pragma unroll
                    for (int s = 0; s < 4; ++s) {
                        unsigned char byte_val = (unsigned char)((uw >> (s * 8)) & 0xffu);
                        unsigned char q = (unsigned char)(byte_val * p3);
                        int xi = (int)(((unsigned int)q * 3u) >> 8) - 1;
                        bsum = fmaf((float)xi, xs[e++], bsum);
                    }
                }
            }
            #pragma unroll
            for (int n = 0; n < 5; ++n) {
                unsigned int p3 = pow3[n];
                #pragma unroll
                for (int w = 4; w < 6; ++w) {
                    unsigned int uw = ws[w];
                    #pragma unroll
                    for (int s = 0; s < 4; ++s) {
                        unsigned char byte_val = (unsigned char)((uw >> (s * 8)) & 0xffu);
                        unsigned char q = (unsigned char)(byte_val * p3);
                        int xi = (int)(((unsigned int)q * 3u) >> 8) - 1;
                        bsum = fmaf((float)xi, xs[e++], bsum);
                    }
                }
            }
            #pragma unroll
            for (int n = 0; n < 4; ++n) {
                unsigned int p3 = pow3[n];
                for (int h = 0; h < 2; ++h) {
                    unsigned char byte_val = (unsigned char)((w6 >> (h * 8)) & 0xffu);
                    unsigned char q = (unsigned char)(byte_val * p3);
                    int xi = (int)(((unsigned int)q * 3u) >> 8) - 1;
                    bsum = fmaf((float)xi, xs[e++], bsum);
                }
            }
            acc = fmaf(bsum, d, acc);
        }
    }

    float v = valid ? acc : -1e30f;
    int idx = valid ? row : -1;
    for (int off = 16; off > 0; off >>= 1) {
        float ov = __shfl_xor_sync(0xffffffffu, v, off);
        int oi = __shfl_xor_sync(0xffffffffu, idx, off);
        if (ov > v || (ov == v && oi >= 0 && (idx < 0 || oi < idx))) {
            v = ov; idx = oi;
        }
    }
    __shared__ float sm_v[4];
    __shared__ int sm_i[4];
    int wid = tid >> 5;
    int lane = tid & 31;
    if (lane == 0) { sm_v[wid] = v; sm_i[wid] = idx; }
    __syncthreads();
    if (wid == 0) {
        float bv = (lane < 4) ? sm_v[lane] : -1e30f;
        int bi = (lane < 4) ? sm_i[lane] : -1;
        for (int off = 2; off > 0; off >>= 1) {
            float ov = __shfl_xor_sync(0xffffffffu, bv, off);
            int oi = __shfl_xor_sync(0xffffffffu, bi, off);
            if (ov > bv || (ov == bv && oi >= 0 && (bi < 0 || oi < bi))) {
                bv = ov; bi = oi;
            }
        }
        if (lane == 0) {
            long long out_off = ((long long)col) * gridDim.x + blockIdx.x;
            blk_max_val[out_off] = bv;
            blk_max_idx[out_off] = bi;
        }
    }
}

// F32 GEMV / small batched MatMul (e.g. ssm_alpha / ssm_beta [48 x 5120]).
// Grid: (ceil(n_rows / 4), n_cols), Block: 128 threads (4 warps).
__global__ void f32_gemv_f32(
    const float* __restrict__ w, // [n_rows, k_cols]
    const float* __restrict__ x, // [n_cols, k_cols]
    float* __restrict__ y,       // [n_cols, n_rows]
    int n_rows,
    int k_cols
) {
    int row = blockIdx.x * 4 + (threadIdx.x >> 5);
    int col = blockIdx.y;
    int lane = threadIdx.x & 31;
    if (row >= n_rows) return;
    const float* wr = w + ((long long)row) * k_cols;
    const float* xc = x + ((long long)col) * k_cols;
    float acc = 0.0f;
    for (int k = lane; k < k_cols; k += 32) {
        acc = fmaf(wr[k], xc[k], acc);
    }
    acc = warp_sum(acc);
    if (lane == 0) y[((long long)col) * n_rows + row] = acc;
}

// Single-block final argmax reduction from [n_cols, n_blocks] block-max pairs -> out_idx[n_cols].
// Grid: (1, n_cols), Block: 256 threads.
__global__ void reduce_block_argmax_f32(
    const float* __restrict__ blk_max_val,
    const int* __restrict__ blk_max_idx,
    int* __restrict__ out_idx,
    int n_blocks
) {
    int col = blockIdx.y;
    int tid = threadIdx.x;
    const float* bv = blk_max_val + ((long long)col) * n_blocks;
    const int* bi = blk_max_idx + ((long long)col) * n_blocks;
    float best_v = -1e30f;
    int best_i = -1;
    for (int i = tid; i < n_blocks; i += 256) {
        float v = bv[i];
        int ix = bi[i];
        if (v > best_v || (v == best_v && ix >= 0 && (best_i < 0 || ix < best_i))) {
            best_v = v;
            best_i = ix;
        }
    }
    for (int off = 16; off > 0; off >>= 1) {
        float ov = __shfl_xor_sync(0xffffffffu, best_v, off);
        int oi = __shfl_xor_sync(0xffffffffu, best_i, off);
        if (ov > best_v || (ov == best_v && oi >= 0 && (best_i < 0 || oi < best_i))) {
            best_v = ov;
            best_i = oi;
        }
    }
    __shared__ float sm_v[8];
    __shared__ int sm_i[8];
    int wid = tid >> 5;
    int lane = tid & 31;
    if (lane == 0) { sm_v[wid] = best_v; sm_i[wid] = best_i; }
    __syncthreads();
    if (wid == 0) {
        float v = (lane < 8) ? sm_v[lane] : -1e30f;
        int ix = (lane < 8) ? sm_i[lane] : -1;
        for (int off = 4; off > 0; off >>= 1) {
            float ov = __shfl_xor_sync(0xffffffffu, v, off);
            int oi = __shfl_xor_sync(0xffffffffu, ix, off);
            if (ov > v || (ov == v && oi >= 0 && (ix < 0 || oi < ix))) {
                v = ov; ix = oi;
            }
        }
        if (lane == 0) out_idx[col] = ix;
    }
}

// Dynamic-position variants for immutable CUDA Graph decode across growing context `pos`:
__global__ void full_attn_qkv_prep_dyn_f32(
    const float* __restrict__ q_full,
    const float* __restrict__ k_in,
    const float* __restrict__ v_in,
    const float* __restrict__ q_norm_w,
    const float* __restrict__ k_norm_w,
    float* __restrict__ q_out,
    float* __restrict__ gate_out,
    unsigned short* __restrict__ k_cache_f16,
    unsigned short* __restrict__ v_cache_f16,
    const int* __restrict__ pos_dev,
    int n_rot,
    float rope_freq_base,
    float eps
) {
    int pos = *pos_dev;
    int h = blockIdx.x;
    int tid = threadIdx.x;
    __shared__ float wsum[8];
    int wid = tid >> 5;
    int lane = tid & 31;

    if (h < 24) {
        float qv = q_full[h * 512 + tid];
        float gv = q_full[h * 512 + 256 + tid];
        gate_out[h * 256 + tid] = gv;
        float sq = warp_sum(qv * qv);
        if (lane == 0) wsum[wid] = sq;
        __syncthreads();
        if (wid == 0) {
            float tot = (lane < 8) ? wsum[lane] : 0.0f;
            tot = warp_sum(tot);
            if (lane == 0) wsum[0] = rsqrtf(tot * (1.0f / 256.0f) + eps);
        }
        __syncthreads();
        float normed = qv * wsum[0] * q_norm_w[tid];
        int half_rot = n_rot >> 1;
        __shared__ float sm_q[256];
        sm_q[tid] = normed;
        __syncthreads();
        if (tid < half_rot) {
            float freq = powf(rope_freq_base, -(float)(2 * tid) / (float)n_rot);
            float ang = (float)pos * freq;
            float c = cosf(ang);
            float s = sinf(ang);
            float x0 = sm_q[tid];
            float x1 = sm_q[tid + half_rot];
            q_out[h * 256 + tid] = x0 * c - x1 * s;
            q_out[h * 256 + tid + half_rot] = x0 * s + x1 * c;
        } else if (tid >= n_rot) {
            q_out[h * 256 + tid] = normed;
        }
    } else {
        int kh = h - 24;
        float kv = k_in[kh * 256 + tid];
        float vv = v_in[kh * 256 + tid];
        float sq = warp_sum(kv * kv);
        if (lane == 0) wsum[wid] = sq;
        __syncthreads();
        if (wid == 0) {
            float tot = (lane < 8) ? wsum[lane] : 0.0f;
            tot = warp_sum(tot);
            if (lane == 0) wsum[0] = rsqrtf(tot * (1.0f / 256.0f) + eps);
        }
        __syncthreads();
        float normed = kv * wsum[0] * k_norm_w[tid];
        int half_rot = n_rot >> 1;
        __shared__ float sm_k[256];
        sm_k[tid] = normed;
        __syncthreads();
        float k_fin = normed;
        if (tid < half_rot) {
            float freq = powf(rope_freq_base, -(float)(2 * tid) / (float)n_rot);
            float ang = (float)pos * freq;
            float c = cosf(ang);
            float s = sinf(ang);
            k_fin = sm_k[tid] * c - sm_k[tid + half_rot] * s;
        } else if (tid < n_rot) {
            int i0 = tid - half_rot;
            float freq = powf(rope_freq_base, -(float)(2 * i0) / (float)n_rot);
            float ang = (float)pos * freq;
            float c = cosf(ang);
            float s = sinf(ang);
            k_fin = sm_k[i0] * s + sm_k[tid] * c;
        }
        long long dst_off = (((long long)pos * 4LL) + kh) * 256LL + tid;
        if (k_cache_f16 != nullptr) k_cache_f16[dst_off] = f2h(k_fin);
        if (v_cache_f16 != nullptr) v_cache_f16[dst_off] = f2h(vv);
    }
}

__global__ void gqa_flash_decode_dyn_fp16_f32(
    const float* __restrict__ q,
    const float* __restrict__ gate,
    const unsigned short* __restrict__ k_cache_f16,
    const unsigned short* __restrict__ v_cache_f16,
    float* __restrict__ out,
    const int* __restrict__ t_end_dev,
    int t_start,
    float scale
) {
    int t_end = *t_end_dev;
    int qh = blockIdx.x;
    int kh = qh / 6;
    int tid = threadIdx.x;
    int wid = tid >> 5;
    int lane = tid & 31;

    float qv = q[qh * 256 + tid] * scale;
    float m_max = -1e30f;
    float l_sum = 0.0f;
    float acc = 0.0f;
    __shared__ float wsum[8];

    for (int t = t_start; t < t_end; ++t) {
        long long kv_off = (((long long)t * 4LL) + kh) * 256LL + tid;
        float kv = h2f(k_cache_f16[kv_off]);
        float vv = h2f(v_cache_f16[kv_off]);
        float p = warp_sum(qv * kv);
        if (lane == 0) wsum[wid] = p;
        __syncthreads();
        if (wid == 0) {
            float tot = (lane < 8) ? wsum[lane] : 0.0f;
            tot = warp_sum(tot);
            if (lane == 0) wsum[0] = tot;
        }
        __syncthreads();
        float logit = wsum[0];
        float m_new = fmaxf(m_max, logit);
        float alpha = (l_sum > 0.0f) ? expf(m_max - m_new) : 0.0f;
        float w = expf(logit - m_new);
        acc = acc * alpha + w * vv;
        l_sum = l_sum * alpha + w;
        m_max = m_new;
    }

    float inv_l = (l_sum > 0.0f) ? (1.0f / l_sum) : 0.0f;
    float gv = gate[qh * 256 + tid];
    float sig = 1.0f / (1.0f + expf(-gv));
    out[qh * 256 + tid] = (acc * inv_l) * sig;
}

// ---------------------------------------------------------------------------
// 6. MONOID Attention (`MEMORPHOSIS M01 Seam I`)
//    Context-parallel, GQA-aware FP16 KV decode + associative (m, l, u) merge
// ---------------------------------------------------------------------------

// Helper macro-free inline dot against 8 fp16 values packed in uint4
__device__ __forceinline__ float dot8_q_k_u4(
    float q0, float q1, float q2, float q3, float q4, float q5, float q6, float q7,
    uint4 ku
) {
    float sum = 0.0f;
    sum = fmaf(q0, h2f((unsigned short)(ku.x & 0xffffu)), sum);
    sum = fmaf(q1, h2f((unsigned short)(ku.x >> 16)),     sum);
    sum = fmaf(q2, h2f((unsigned short)(ku.y & 0xffffu)), sum);
    sum = fmaf(q3, h2f((unsigned short)(ku.y >> 16)),     sum);
    sum = fmaf(q4, h2f((unsigned short)(ku.z & 0xffffu)), sum);
    sum = fmaf(q5, h2f((unsigned short)(ku.z >> 16)),     sum);
    sum = fmaf(q6, h2f((unsigned short)(ku.w & 0xffffu)), sum);
    sum = fmaf(q7, h2f((unsigned short)(ku.w >> 16)),     sum);
    return sum;
}

__device__ __forceinline__ void accum8_v_u4(
    float w, uint4 vu,
    float& u0, float& u1, float& u2, float& u3,
    float& u4, float& u5, float& u6, float& u7
) {
    u0 = fmaf(w, h2f((unsigned short)(vu.x & 0xffffu)), u0);
    u1 = fmaf(w, h2f((unsigned short)(vu.x >> 16)),     u1);
    u2 = fmaf(w, h2f((unsigned short)(vu.y & 0xffffu)), u2);
    u3 = fmaf(w, h2f((unsigned short)(vu.y >> 16)),     u3);
    u4 = fmaf(w, h2f((unsigned short)(vu.z & 0xffffu)), u4);
    u5 = fmaf(w, h2f((unsigned short)(vu.z >> 16)),     u5);
    u6 = fmaf(w, h2f((unsigned short)(vu.w & 0xffffu)), u6);
    u7 = fmaf(w, h2f((unsigned short)(vu.w >> 16)),     u7);
}

// Arm A1 (r = 1): Context-split, independent query heads, 1 warp (32 threads) per CTA, zero SMEM/barriers.
// Grid: (4 kv_heads, p_stride, 6 q_per_kv), Block: (32, 1, 1).
__global__ void monoid_attn_stage_a_r1_fp16(
    const float* __restrict__ q,                    // [24, 256]
    const unsigned short* __restrict__ k_cache_f16, // [L, 4, 256]
    const unsigned short* __restrict__ v_cache_f16, // [L, 4, 256]
    float* __restrict__ partial_m,                  // [24, p_stride]
    float* __restrict__ partial_l,                  // [24, p_stride]
    float* __restrict__ partial_u,                  // [24, p_stride, 256]
    const int* __restrict__ t_end_dev,              // optional device live t_end
    int t_end_scalar,
    int tile_c,
    int p_stride,
    float scale
) {
    int kvh = blockIdx.x;
    int p = blockIdx.y;
    int q_sub = blockIdx.z;
    int qh = kvh * 6 + q_sub;
    int lane = threadIdx.x; // 0..31

    int t_end = (t_end_dev != nullptr) ? *t_end_dev : t_end_scalar;
    int t0 = p * tile_c;
    int t1 = t0 + tile_c;
    if (t1 > t_end) t1 = t_end;

    long long ml_idx = ((long long)qh) * p_stride + p;
    if (t0 >= t1) {
        if (lane == 0) {
            partial_m[ml_idx] = __int_as_float(0xff800000);
            partial_l[ml_idx] = 0.0f;
        }
        return;
    }

    const float* q_ptr = q + ((long long)qh) * 256LL + lane * 8;
    float4 qa = *reinterpret_cast<const float4*>(q_ptr);
    float4 qb = *reinterpret_cast<const float4*>(q_ptr + 4);
    float q0 = qa.x * scale, q1 = qa.y * scale, q2 = qa.z * scale, q3 = qa.w * scale;
    float q4 = qb.x * scale, q5 = qb.y * scale, q6 = qb.z * scale, q7 = qb.w * scale;

    float m_max = __int_as_float(0xff800000);
    float l_sum = 0.0f;
    float u0 = 0.0f, u1 = 0.0f, u2 = 0.0f, u3 = 0.0f;
    float u4 = 0.0f, u5 = 0.0f, u6 = 0.0f, u7 = 0.0f;

    for (int t = t0; t < t1; ++t) {
        long long kv_off = (((long long)t * 4LL) + kvh) * 256LL + lane * 8;
        uint4 ku = *reinterpret_cast<const uint4*>(k_cache_f16 + kv_off);
        uint4 vu = *reinterpret_cast<const uint4*>(v_cache_f16 + kv_off);
        float p_dot = dot8_q_k_u4(q0, q1, q2, q3, q4, q5, q6, q7, ku);
        float logit = warp_sum(p_dot);

        if (l_sum == 0.0f) {
            m_max = logit;
            l_sum = 1.0f;
            u0 = h2f((unsigned short)(vu.x & 0xffffu));
            u1 = h2f((unsigned short)(vu.x >> 16));
            u2 = h2f((unsigned short)(vu.y & 0xffffu));
            u3 = h2f((unsigned short)(vu.y >> 16));
            u4 = h2f((unsigned short)(vu.z & 0xffffu));
            u5 = h2f((unsigned short)(vu.z >> 16));
            u6 = h2f((unsigned short)(vu.w & 0xffffu));
            u7 = h2f((unsigned short)(vu.w >> 16));
        } else {
            float m_new = fmaxf(m_max, logit);
            float alpha = expf(m_max - m_new);
            float w = expf(logit - m_new);
            u0 *= alpha; u1 *= alpha; u2 *= alpha; u3 *= alpha;
            u4 *= alpha; u5 *= alpha; u6 *= alpha; u7 *= alpha;
            accum8_v_u4(w, vu, u0, u1, u2, u3, u4, u5, u6, u7);
            l_sum = l_sum * alpha + w;
            m_max = m_new;
        }
    }

    if (lane == 0) {
        partial_m[ml_idx] = m_max;
        partial_l[ml_idx] = l_sum;
    }
    float* u_out = partial_u + ml_idx * 256LL + lane * 8;
    *reinterpret_cast<float4*>(u_out)     = make_float4(u0, u1, u2, u3);
    *reinterpret_cast<float4*>(u_out + 4) = make_float4(u4, u5, u6, u7);
}

// Arms A2, A3, A4 (`r in {2, 3, 6}`): Context-split GQA-aware shared-KV subtile kernel.
// Cooperative 16-token KV subtiles loaded into 16 KiB shared memory across `r` warps (`32 * r` threads).
// Grid: (4 kv_heads, p_stride, 6 / r), Block: (32 * r, 1, 1).
__global__ void monoid_attn_stage_a_grouped_fp16(
    const float* __restrict__ q,                    // [24, 256]
    const unsigned short* __restrict__ k_cache_f16, // [L, 4, 256]
    const unsigned short* __restrict__ v_cache_f16, // [L, 4, 256]
    float* __restrict__ partial_m,                  // [24, p_stride]
    float* __restrict__ partial_l,                  // [24, p_stride]
    float* __restrict__ partial_u,                  // [24, p_stride, 256]
    const int* __restrict__ t_end_dev,
    int t_end_scalar,
    int tile_c,
    int p_stride,
    int r_group,                                    // 2, 3, or 6
    float scale
) {
    int kvh = blockIdx.x;
    int p = blockIdx.y;
    int grp = blockIdx.z;
    int wid = threadIdx.x >> 5;
    int lane = threadIdx.x & 31;
    int qh = kvh * 6 + grp * r_group + wid;

    int t_end = (t_end_dev != nullptr) ? *t_end_dev : t_end_scalar;
    int t0 = p * tile_c;
    int t1 = t0 + tile_c;
    if (t1 > t_end) t1 = t_end;

    long long ml_idx = ((long long)qh) * p_stride + p;
    if (t0 >= t1) {
        if (lane == 0) {
            partial_m[ml_idx] = __int_as_float(0xff800000);
            partial_l[ml_idx] = 0.0f;
        }
        return;
    }

    __shared__ __align__(16) unsigned short k_smem[16 * 256]; // 8 KiB
    __shared__ __align__(16) unsigned short v_smem[16 * 256]; // 8 KiB

    const float* q_ptr = q + ((long long)qh) * 256LL + lane * 8;
    float4 qa = *reinterpret_cast<const float4*>(q_ptr);
    float4 qb = *reinterpret_cast<const float4*>(q_ptr + 4);
    float q0 = qa.x * scale, q1 = qa.y * scale, q2 = qa.z * scale, q3 = qa.w * scale;
    float q4 = qb.x * scale, q5 = qb.y * scale, q6 = qb.z * scale, q7 = qb.w * scale;

    float m_max = __int_as_float(0xff800000);
    float l_sum = 0.0f;
    float u0 = 0.0f, u1 = 0.0f, u2 = 0.0f, u3 = 0.0f;
    float u4 = 0.0f, u5 = 0.0f, u6 = 0.0f, u7 = 0.0f;

    for (int tb = t0; tb < t1; tb += 16) {
        int chunk = t1 - tb;
        if (chunk > 16) chunk = 16;

        // Cooperatively load `chunk` KV vectors (each warp loads 512B/token coalesced!)
        for (int s = wid; s < chunk; s += r_group) {
            long long kv_off = (((long long)(tb + s) * 4LL) + kvh) * 256LL + lane * 8;
            *reinterpret_cast<uint4*>(k_smem + s * 256 + lane * 8) =
                *reinterpret_cast<const uint4*>(k_cache_f16 + kv_off);
            *reinterpret_cast<uint4*>(v_smem + s * 256 + lane * 8) =
                *reinterpret_cast<const uint4*>(v_cache_f16 + kv_off);
        }
        __syncthreads();

        for (int s = 0; s < chunk; ++s) {
            uint4 ku = *reinterpret_cast<const uint4*>(k_smem + s * 256 + lane * 8);
            uint4 vu = *reinterpret_cast<const uint4*>(v_smem + s * 256 + lane * 8);
            float p_dot = dot8_q_k_u4(q0, q1, q2, q3, q4, q5, q6, q7, ku);
            float logit = warp_sum(p_dot);

            if (l_sum == 0.0f) {
                m_max = logit;
                l_sum = 1.0f;
                u0 = h2f((unsigned short)(vu.x & 0xffffu));
                u1 = h2f((unsigned short)(vu.x >> 16));
                u2 = h2f((unsigned short)(vu.y & 0xffffu));
                u3 = h2f((unsigned short)(vu.y >> 16));
                u4 = h2f((unsigned short)(vu.z & 0xffffu));
                u5 = h2f((unsigned short)(vu.z >> 16));
                u6 = h2f((unsigned short)(vu.w & 0xffffu));
                u7 = h2f((unsigned short)(vu.w >> 16));
            } else {
                float m_new = fmaxf(m_max, logit);
                float alpha = expf(m_max - m_new);
                float w = expf(logit - m_new);
                u0 *= alpha; u1 *= alpha; u2 *= alpha; u3 *= alpha;
                u4 *= alpha; u5 *= alpha; u6 *= alpha; u7 *= alpha;
                accum8_v_u4(w, vu, u0, u1, u2, u3, u4, u5, u6, u7);
                l_sum = l_sum * alpha + w;
                m_max = m_new;
            }
        }
        __syncthreads();
    }

    if (lane == 0) {
        partial_m[ml_idx] = m_max;
        partial_l[ml_idx] = l_sum;
    }
    float* u_out = partial_u + ml_idx * 256LL + lane * 8;
    *reinterpret_cast<float4*>(u_out)     = make_float4(u0, u1, u2, u3);
    *reinterpret_cast<float4*>(u_out + 4) = make_float4(u4, u5, u6, u7);
}

// Arm A6 (Multi-row b in 1..=4): Reuses loaded 16-token KV subtile across `r` heads AND `n_rows` query rows.
// Grid: (4 kv_heads, p_stride, 6 / r), Block: (32 * r, 1, 1).
__global__ void monoid_attn_stage_a_multirow_fp16(
    const float* __restrict__ q,                    // [n_rows, 24, 256]
    const unsigned short* __restrict__ k_cache_f16, // [L, 4, 256]
    const unsigned short* __restrict__ v_cache_f16, // [L, 4, 256]
    float* __restrict__ partial_m,                  // [n_rows, 24, p_stride]
    float* __restrict__ partial_l,                  // [n_rows, 24, p_stride]
    float* __restrict__ partial_u,                  // [n_rows, 24, p_stride, 256]
    const int* __restrict__ t_end_dev,
    int t_end_scalar,
    int tile_c,
    int p_stride,
    int r_group,
    int n_rows,                                     // 1..=4
    int causal_rows,                                // 0=all attend [0..t_end), 1=row r attends [0..t_end-(n_rows-1-r))
    float scale
) {
    int kvh = blockIdx.x;
    int p = blockIdx.y;
    int grp = blockIdx.z;
    int wid = threadIdx.x >> 5;
    int lane = threadIdx.x & 31;
    int qh = kvh * 6 + grp * r_group + wid;

    int t_end = (t_end_dev != nullptr) ? *t_end_dev : t_end_scalar;
    int t0 = p * tile_c;
    int t1 = t0 + tile_c;
    if (t1 > t_end) t1 = t_end;

    if (t0 >= t1) {
        if (lane == 0) {
            for (int r = 0; r < n_rows; ++r) {
                long long ml_idx = ((long long)(r * 24 + qh)) * p_stride + p;
                partial_m[ml_idx] = __int_as_float(0xff800000);
                partial_l[ml_idx] = 0.0f;
            }
        }
        return;
    }

    __shared__ __align__(16) unsigned short k_smem[16 * 256];
    __shared__ __align__(16) unsigned short v_smem[16 * 256];

    float q_r[4][8];
    float u_r[4][8];
    float m_r[4];
    float l_r[4];
    for (int r = 0; r < n_rows; ++r) {
        const float* qp = q + (((long long)r * 24LL + qh) * 256LL) + lane * 8;
        float4 qa = *reinterpret_cast<const float4*>(qp);
        float4 qb = *reinterpret_cast<const float4*>(qp + 4);
        q_r[r][0] = qa.x * scale; q_r[r][1] = qa.y * scale; q_r[r][2] = qa.z * scale; q_r[r][3] = qa.w * scale;
        q_r[r][4] = qb.x * scale; q_r[r][5] = qb.y * scale; q_r[r][6] = qb.z * scale; q_r[r][7] = qb.w * scale;
        m_r[r] = __int_as_float(0xff800000);
        l_r[r] = 0.0f;
        for (int e = 0; e < 8; ++e) u_r[r][e] = 0.0f;
    }

    for (int tb = t0; tb < t1; tb += 16) {
        int chunk = t1 - tb;
        if (chunk > 16) chunk = 16;
        for (int s = wid; s < chunk; s += r_group) {
            long long kv_off = (((long long)(tb + s) * 4LL) + kvh) * 256LL + lane * 8;
            *reinterpret_cast<uint4*>(k_smem + s * 256 + lane * 8) =
                *reinterpret_cast<const uint4*>(k_cache_f16 + kv_off);
            *reinterpret_cast<uint4*>(v_smem + s * 256 + lane * 8) =
                *reinterpret_cast<const uint4*>(v_cache_f16 + kv_off);
        }
        __syncthreads();

        for (int s = 0; s < chunk; ++s) {
            uint4 ku = *reinterpret_cast<const uint4*>(k_smem + s * 256 + lane * 8);
            uint4 vu = *reinterpret_cast<const uint4*>(v_smem + s * 256 + lane * 8);
            float kf[8] = {
                h2f((unsigned short)(ku.x & 0xffffu)), h2f((unsigned short)(ku.x >> 16)),
                h2f((unsigned short)(ku.y & 0xffffu)), h2f((unsigned short)(ku.y >> 16)),
                h2f((unsigned short)(ku.z & 0xffffu)), h2f((unsigned short)(ku.z >> 16)),
                h2f((unsigned short)(ku.w & 0xffffu)), h2f((unsigned short)(ku.w >> 16)),
            };
            float vf[8] = {
                h2f((unsigned short)(vu.x & 0xffffu)), h2f((unsigned short)(vu.x >> 16)),
                h2f((unsigned short)(vu.y & 0xffffu)), h2f((unsigned short)(vu.y >> 16)),
                h2f((unsigned short)(vu.z & 0xffffu)), h2f((unsigned short)(vu.z >> 16)),
                h2f((unsigned short)(vu.w & 0xffffu)), h2f((unsigned short)(vu.w >> 16)),
            };
            for (int r = 0; r < n_rows; ++r) {
                int row_end = causal_rows ? (t_end - (n_rows - 1 - r)) : t_end;
                if (tb + s >= row_end) {
                    continue;
                }
                float pd = 0.0f;
                #pragma unroll
                for (int e = 0; e < 8; ++e) pd = fmaf(q_r[r][e], kf[e], pd);
                float logit = warp_sum(pd);
                if (l_r[r] == 0.0f) {
                    m_r[r] = logit;
                    l_r[r] = 1.0f;
                    #pragma unroll
                    for (int e = 0; e < 8; ++e) u_r[r][e] = vf[e];
                } else {
                    float m_new = fmaxf(m_r[r], logit);
                    float alpha = expf(m_r[r] - m_new);
                    float w = expf(logit - m_new);
                    #pragma unroll
                    for (int e = 0; e < 8; ++e) u_r[r][e] = fmaf(w, vf[e], u_r[r][e] * alpha);
                    l_r[r] = l_r[r] * alpha + w;
                    m_r[r] = m_new;
                }
            }
        }
        __syncthreads();
    }

    for (int r = 0; r < n_rows; ++r) {
        long long ml_idx = ((long long)(r * 24 + qh)) * p_stride + p;
        if (lane == 0) {
            partial_m[ml_idx] = m_r[r];
            partial_l[ml_idx] = l_r[r];
        }
        float* u_out = partial_u + ml_idx * 256LL + lane * 8;
        *reinterpret_cast<float4*>(u_out)     = make_float4(u_r[r][0], u_r[r][1], u_r[r][2], u_r[r][3]);
        *reinterpret_cast<float4*>(u_out + 4) = make_float4(u_r[r][4], u_r[r][5], u_r[r][6], u_r[r][7]);
    }
}

// Stage B: Exact Monoid Composition + Normalization + Sigmoid Gate Epilogue (`MI-07`, `MI-08`).
// Grid: (24 query_heads, n_rows, 1), Block: (256, 1, 1).
__global__ void monoid_attn_stage_b_merge_gate_fp16(
    const float* __restrict__ partial_m, // [n_rows, 24, p_stride]
    const float* __restrict__ partial_l, // [n_rows, 24, p_stride]
    const float* __restrict__ partial_u, // [n_rows, 24, p_stride, 256]
    const float* __restrict__ gate,      // [n_rows, 24, 256]
    float* __restrict__ out,             // [n_rows, 24, 256]
    const int* __restrict__ t_end_dev,
    int t_end_scalar,
    int tile_c,
    int p_stride
) {
    int qh = blockIdx.x;
    int row = blockIdx.y;
    int tid = threadIdx.x; // 0..255

    int t_end = (t_end_dev != nullptr) ? *t_end_dev : t_end_scalar;
    int p_active = (t_end > 0) ? ((t_end + tile_c - 1) / tile_c) : 0;
    if (p_active > p_stride) p_active = p_stride;

    float m_acc = __int_as_float(0xff800000);
    float l_acc = 0.0f;
    float u_acc = 0.0f;

    long long head_base = ((long long)(row * 24 + qh)) * p_stride;
    for (int p = 0; p < p_active; ++p) {
        long long idx = head_base + p;
        float lp = partial_l[idx];
        if (lp <= 0.0f) continue; // Exact identity skip (avoids -inf - (-inf))
        float mp = partial_m[idx];
        float up = partial_u[idx * 256LL + tid];
        if (l_acc <= 0.0f) {
            m_acc = mp;
            l_acc = lp;
            u_acc = up;
        } else {
            float m_new = fmaxf(m_acc, mp);
            float wa = expf(m_acc - m_new);
            float wb = expf(mp - m_new);
            u_acc = wa * u_acc + wb * up;
            l_acc = wa * l_acc + wb * lp;
            m_acc = m_new;
        }
    }

    long long out_off = (((long long)row * 24LL + qh) * 256LL) + tid;
    float res = 0.0f;
    if (l_acc > 0.0f) {
        float normed = u_acc / l_acc;
        float gv = gate[out_off];
        float sig = 1.0f / (1.0f + expf(-gv));
        res = normed * sig;
    }
    out[out_off] = res;
}

// System-scope mapped-memory ping probe (`Expedition B` coherence control!)
// Writes payload value, fences system-wide, then increments atomic/volatile sequence flag.
__global__ void mapped_poll_ping_probe(
    volatile unsigned int* seq_flag,
    volatile float* payload_slot,
    unsigned int next_seq,
    float val
) {
    if (threadIdx.x == 0 && blockIdx.x == 0) {
        *payload_slot = val;
        __threadfence_system();
        *seq_flag = next_seq;
        __threadfence_system();
    }
}

} // extern "C"
"#;

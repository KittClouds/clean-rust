// Pure standalone CUDA C++ compiled via NVRTC (nvrtc64_130_0.dll) -> crystallis_ner.ptx.
// Zero external CUDA SDK headers, zero cuBLAS/cuBLASLt/cuDNN, zero ORT.

typedef unsigned char      u8;
typedef unsigned short     u16;
typedef unsigned int       u32;
typedef unsigned long long u64;

__device__ __forceinline__ float h2f(u16 h) {
    float f;
    asm("cvt.f32.f16 %0, %1;" : "=f"(f) : "h"(h));
    return f;
}

__device__ __forceinline__ u16 f2h(float f) {
    u16 h;
    asm("cvt.rn.f16.f32 %0, %1;" : "=h"(h) : "f"(f));
    return h;
}

__device__ __forceinline__ u32 pack_h2(u16 lo, u16 hi) {
    return ((u32)hi << 16) | (u32)lo;
}

__device__ __forceinline__ float warp_sum(float v) {
    for (int off = 16; off > 0; off >>= 1) v += __shfl_xor_sync(0xffffffff, v, off);
    return v;
}

__device__ __forceinline__ float warp_max(float v) {
    for (int off = 16; off > 0; off >>= 1) v = fmaxf(v, __shfl_xor_sync(0xffffffff, v, off));
    return v;
}

// ── 1. Embedding LayerNorm + Mask (FP16 / Q8_0 staged active rows) ─────────────────────

extern "C" __global__ void k_embed_ln_f16(
    const u16*   __restrict__ staged_emb, // [N_tok, 384] f16
    const int*   __restrict__ attn_mask,  // [N_tok]
    const float* __restrict__ ln_w,       // [384]
    const float* __restrict__ ln_b,       // [384]
    u16*         __restrict__ out_x,      // [N_tok, 384] f16
    int N_tok
) {
    int row = blockIdx.x;
    if (row >= N_tok) return;
    int tid = threadIdx.x; // 128 threads, 3 elements each -> 384
    const u16* x_row = staged_emb + row * 384;
    u16* dst_row = out_x + row * 384;

    float v0 = h2f(x_row[tid]);
    float v1 = h2f(x_row[tid + 128]);
    float v2 = h2f(x_row[tid + 256]);

    __shared__ float s_buf[4];
    float local_sum = v0 + v1 + v2;
    float w_sum = warp_sum(local_sum);
    if ((tid & 31) == 0) s_buf[tid >> 5] = w_sum;
    __syncthreads();
    float mean = (s_buf[0] + s_buf[1] + s_buf[2] + s_buf[3]) / 384.0f;
    __syncthreads();

    float d0 = v0 - mean, d1 = v1 - mean, d2 = v2 - mean;
    float sq_sum = warp_sum(d0 * d0 + d1 * d1 + d2 * d2);
    if ((tid & 31) == 0) s_buf[tid >> 5] = sq_sum;
    __syncthreads();
    float var = (s_buf[0] + s_buf[1] + s_buf[2] + s_buf[3]) / 384.0f;
    float inv_std = rsqrtf(var + 1e-7f);
    float m = (attn_mask[row] != 0) ? 1.0f : 0.0f;

    dst_row[tid]       = f2h((d0 * inv_std * ln_w[tid]       + ln_b[tid])       * m);
    dst_row[tid + 128] = f2h((d1 * inv_std * ln_w[tid + 128] + ln_b[tid + 128]) * m);
    dst_row[tid + 256] = f2h((d2 * inv_std * ln_w[tid + 256] + ln_b[tid + 256]) * m);
}

extern "C" __global__ void k_embed_ln_q8(
    const signed char* __restrict__ staged_q8,     // [N_tok, 384]
    const float*       __restrict__ staged_scales, // [N_tok]
    const int*         __restrict__ attn_mask,     // [N_tok]
    const float*       __restrict__ ln_w,          // [384]
    const float*       __restrict__ ln_b,          // [384]
    u16*               __restrict__ out_x,         // [N_tok, 384] f16
    int N_tok
) {
    int row = blockIdx.x;
    if (row >= N_tok) return;
    int tid = threadIdx.x; // 128 threads
    const signed char* q_row = staged_q8 + row * 384;
    u16* dst_row = out_x + row * 384;
    float sc = staged_scales[row];

    float v0 = (float)q_row[tid] * sc;
    float v1 = (float)q_row[tid + 128] * sc;
    float v2 = (float)q_row[tid + 256] * sc;

    __shared__ float s_buf[4];
    float w_sum = warp_sum(v0 + v1 + v2);
    if ((tid & 31) == 0) s_buf[tid >> 5] = w_sum;
    __syncthreads();
    float mean = (s_buf[0] + s_buf[1] + s_buf[2] + s_buf[3]) / 384.0f;
    __syncthreads();

    float d0 = v0 - mean, d1 = v1 - mean, d2 = v2 - mean;
    float sq_sum = warp_sum(d0 * d0 + d1 * d1 + d2 * d2);
    if ((tid & 31) == 0) s_buf[tid >> 5] = sq_sum;
    __syncthreads();
    float var = (s_buf[0] + s_buf[1] + s_buf[2] + s_buf[3]) / 384.0f;
    float inv_std = rsqrtf(var + 1e-7f);
    float m = (attn_mask[row] != 0) ? 1.0f : 0.0f;

    dst_row[tid]       = f2h((d0 * inv_std * ln_w[tid]       + ln_b[tid])       * m);
    dst_row[tid + 128] = f2h((d1 * inv_std * ln_w[tid + 128] + ln_b[tid + 128]) * m);
    dst_row[tid + 256] = f2h((d2 * inv_std * ln_w[tid + 256] + ln_b[tid + 256]) * m);
}

// ── 2. DeBERTa Relative Position Buckets ───────────────────────────────────────────────

__device__ __forceinline__ int make_log_bucket(int rel) {
    int sign = (rel > 0) ? 1 : ((rel < 0) ? -1 : 0);
    int mid = 128;
    int abs_pos = (rel < mid && rel > -mid) ? (mid - 1) : (rel < 0 ? -rel : rel);
    if (abs_pos <= mid) return rel;
    float ratio = logf((float)abs_pos / 128.0f) / 1.38436581294f; // log(511/128)
    int log_pos = (int)ceilf(ratio * 127.0f) + mid;
    return log_pos * sign;
}

extern "C" __global__ void k_build_rel_pos(
    int* __restrict__ c2p_pos,   // [S, S]
    int* __restrict__ p2c_t_pos, // [S, S] indexed by [q * S + k] = clamp(-bucket(k - q) + 256, 0, 511)
    int S
) {
    int q = blockIdx.y * blockDim.y + threadIdx.y;
    int k = blockIdx.x * blockDim.x + threadIdx.x;
    if (q >= S || k >= S) return;

    int bp_qk = make_log_bucket(q - k);
    int c2p = bp_qk + 256;
    if (c2p < 0) c2p = 0; else if (c2p > 511) c2p = 511;
    c2p_pos[q * S + k] = c2p;

    // p2c gathers K[k] with -bucket(k - q) + 256, then transposes [k, q] -> [q, k]
    int bp_kq = make_log_bucket(k - q);
    int p2c = -bp_kq + 256;
    if (p2c < 0) p2c = 0; else if (p2c > 511) p2c = 511;
    p2c_t_pos[q * S + k] = p2c;
}

// ── 3. Hadamard-128 Rotation + Sign Flip (Phase 2 Q4 Activation Transform) ─────────────
// grid=(M, K/128), block=32 threads. Each thread holds 4 elements (lane*4 .. lane*4+3) or strided.
// Cleanest layout: thread t (0..31) holds indices: t, t+32, t+64, t+96!

extern "C" __global__ void k_fwht_128_sign_f16(
    const u16* __restrict__ x_in,      // [M, K] f16
    const u32* __restrict__ sign_bits, // [K / 32]
    u16*       __restrict__ x_rot,     // [M, K] f16
    int M, int K
) {
    int m = blockIdx.x;
    int g = blockIdx.y;
    int t = threadIdx.x; // 0..31
    if (m >= M) return;

    int base = g * 128;
    const u16* row = x_in + m * K + base;
    u16* dst = x_rot + m * K + base;

    // Load 4 strided elements (spacing 32) and apply D sign flip
    u32 w0 = sign_bits[g * 4 + 0];
    u32 w1 = sign_bits[g * 4 + 1];
    u32 w2 = sign_bits[g * 4 + 2];
    u32 w3 = sign_bits[g * 4 + 3];

    float a0 = h2f(row[t])      * (((w0 >> t) & 1u) ? -1.0f : 1.0f);
    float a1 = h2f(row[t + 32]) * (((w1 >> t) & 1u) ? -1.0f : 1.0f);
    float a2 = h2f(row[t + 64]) * (((w2 >> t) & 1u) ? -1.0f : 1.0f);
    float a3 = h2f(row[t + 96]) * (((w3 >> t) & 1u) ? -1.0f : 1.0f);

    // 5-stage warp butterfly across t (strides 1, 2, 4, 8, 16) for each of 4 registers
    for (int mask = 1; mask < 32; mask <<= 1) {
        int sgn = (t & mask) ? -1 : 1;
        float p0 = __shfl_xor_sync(0xffffffff, a0, mask);
        float p1 = __shfl_xor_sync(0xffffffff, a1, mask);
        float p2 = __shfl_xor_sync(0xffffffff, a2, mask);
        float p3 = __shfl_xor_sync(0xffffffff, a3, mask);
        a0 = (sgn > 0) ? (a0 + p0) : (p0 - a0);
        a1 = (sgn > 0) ? (a1 + p1) : (p1 - a1);
        a2 = (sgn > 0) ? (a2 + p2) : (p2 - a2);
        a3 = (sgn > 0) ? (a3 + p3) : (p3 - a3);
    }

    // 2-stage local butterfly across {0, 32, 64, 96}
    float b0 = a0 + a1, b1 = a0 - a1;
    float b2 = a2 + a3, b3 = a2 - a3;
    float c0 = (b0 + b2) * 0.08838834764831845f; // 1 / sqrt(128)
    float c1 = (b1 + b3) * 0.08838834764831845f;
    float c2 = (b0 - b2) * 0.08838834764831845f;
    float c3 = (b1 - b3) * 0.08838834764831845f;

    dst[t]      = f2h(c0);
    dst[t + 32] = f2h(c1);
    dst[t + 64] = f2h(c2);
    dst[t + 96] = f2h(c3);
}

// ── 4. Tensor Core m16n8k16 GEMM (FP16 and Q4) ─────────────────────────────────────────
// Y[M, N] = X[M, K] @ W[N, K]^T + bias[N]
// Each block: 4 warps stacked on N (4*8 = 32 cols per block) x 1 warp on M (16 rows? No: 2x2 warps -> 32x16 tile!)
// Using 128 threads (4 warps: warp_id 0..3 -> 2x2 grid of 16x8 = 32 rows x 16 cols per block).
// Wait: EVEN SIMPLER & zero boundary bugs:
// Each warp handles a 16 (M) x 8 (N) tile directly! Block has 4 warps arranged as 2 along M (32) x 2 along N (16),
// OR 4 warps along N (16 x 32 tile) loading A[16, 16] once into shared memory!
// Let's do 4 warps = (1 M-tile x 4 N-tiles) -> block tile = 16 rows x 32 cols!
// Shared memory: s_A[16][16] (512 bytes) + s_B[32][16] (1024 bytes) = 1.5 KB! Super clean!

__device__ __forceinline__ void mma_m16n8k16(
    float& c0, float& c1, float& c2, float& c3,
    u32 a0, u32 a1, u32 a2, u32 a3,
    u32 b0, u32 b1
) {
    asm volatile(
        "mma.sync.aligned.m16n8k16.row.col.f32.f16.f16.f32 "
        "{%0, %1, %2, %3}, {%4, %5, %6, %7}, {%8, %9}, {%0, %1, %2, %3};\n"
        : "+f"(c0), "+f"(c1), "+f"(c2), "+f"(c3)
        : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0), "r"(b1)
    );
}

extern "C" __global__ void k_gemm_f16_mma(
    const u16*   __restrict__ X,     // [M, K] f16
    const u16*   __restrict__ W,     // [N, K] f16
    const float* __restrict__ bias,  // [N] f32 (nullable)
    u16*         __restrict__ Y,     // [M, N] f16
    int M, int N, int K,
    int apply_gelu
) {
    int tid = threadIdx.x; // 0..127
    int warp = tid >> 5;   // 0..3
    int lane = tid & 31;
    int grp  = lane >> 2;  // 0..7
    int sub  = lane & 3;   // 0..3

    int row_base = blockIdx.y * 16;
    int col_base = blockIdx.x * 32;

    __shared__ u16 sA[16][16];
    __shared__ u16 sB[32][16];

    float c0 = 0.0f, c1 = 0.0f, c2 = 0.0f, c3 = 0.0f;

    for (int k0 = 0; k0 < K; k0 += 16) {
        // Collaborative load sA[16][16] (256 u16 -> 128 threads x 2 each)
        int rA = tid >> 3;         // 0..15
        int cA = (tid & 7) * 2;    // 0,2..14
        int g_rA = row_base + rA;
        if (g_rA < M && k0 + cA + 1 < K) {
            sA[rA][cA]     = X[g_rA * K + k0 + cA];
            sA[rA][cA + 1] = X[g_rA * K + k0 + cA + 1];
        } else {
            sA[rA][cA]     = (g_rA < M && k0 + cA < K)     ? X[g_rA * K + k0 + cA]     : 0;
            sA[rA][cA + 1] = (g_rA < M && k0 + cA + 1 < K) ? X[g_rA * K + k0 + cA + 1] : 0;
        }

        // Collaborative load sB[32][16] (512 u16 -> 128 threads x 4 each = 2 pairs)
        for (int p = 0; p < 2; ++p) {
            int idx = tid + p * 128;
            int rB = idx >> 3;      // 0..31
            int cB = (idx & 7) * 2; // 0..14
            int g_rB = col_base + rB;
            if (g_rB < N && k0 + cB + 1 < K) {
                sB[rB][cB]     = W[g_rB * K + k0 + cB];
                sB[rB][cB + 1] = W[g_rB * K + k0 + cB + 1];
            } else {
                sB[rB][cB]     = (g_rB < N && k0 + cB < K)     ? W[g_rB * K + k0 + cB]     : 0;
                sB[rB][cB + 1] = (g_rB < N && k0 + cB + 1 < K) ? W[g_rB * K + k0 + cB + 1] : 0;
            }
        }
        __syncthreads();

        u32 a0 = pack_h2(sA[grp][sub * 2],     sA[grp][sub * 2 + 1]);
        u32 a1 = pack_h2(sA[grp + 8][sub * 2], sA[grp + 8][sub * 2 + 1]);
        u32 a2 = pack_h2(sA[grp][sub * 2 + 8], sA[grp][sub * 2 + 9]);
        u32 a3 = pack_h2(sA[grp + 8][sub * 2 + 8], sA[grp + 8][sub * 2 + 9]);

        int b_row = warp * 8 + grp;
        u32 b0 = pack_h2(sB[b_row][sub * 2],     sB[b_row][sub * 2 + 1]);
        u32 b1 = pack_h2(sB[b_row][sub * 2 + 8], sB[b_row][sub * 2 + 9]);

        mma_m16n8k16(c0, c1, c2, c3, a0, a1, a2, a3, b0, b1);
        __syncthreads();
    }

    int c_col0 = col_base + warp * 8 + sub * 2;
    int c_col1 = c_col0 + 1;
    int r0 = row_base + grp;
    int r1 = row_base + grp + 8;

    float b0v = (bias && c_col0 < N) ? bias[c_col0] : 0.0f;
    float b1v = (bias && c_col1 < N) ? bias[c_col1] : 0.0f;

    c0 += b0v; c1 += b1v; c2 += b0v; c3 += b1v;
    if (apply_gelu) {
        c0 = 0.5f * c0 * (1.0f + erff(c0 * 0.7071067811865475f));
        c1 = 0.5f * c1 * (1.0f + erff(c1 * 0.7071067811865475f));
        c2 = 0.5f * c2 * (1.0f + erff(c2 * 0.7071067811865475f));
        c3 = 0.5f * c3 * (1.0f + erff(c3 * 0.7071067811865475f));
    }

    if (r0 < M) {
        if (c_col0 < N) Y[r0 * N + c_col0] = f2h(c0);
        if (c_col1 < N) Y[r0 * N + c_col1] = f2h(c1);
    }
    if (r1 < M) {
        if (c_col0 < N) Y[r1 * N + c_col0] = f2h(c2);
        if (c_col1 < N) Y[r1 * N + c_col1] = f2h(c3);
    }
}

extern "C" __global__ void k_gemm_q8_mma(
    const u16*         __restrict__ X,        // [M, K] f16 (no Hadamard needed)
    const signed char* __restrict__ W_q8,     // [N, K] i8
    const float*       __restrict__ W_scales, // [N, K/128] f32
    const float*       __restrict__ bias,     // [N] f32
    u16*               __restrict__ Y,        // [M, N] f16
    int M, int N, int K,
    int apply_gelu
) {
    int tid = threadIdx.x; // 0..127
    int warp = tid >> 5;
    int lane = tid & 31;
    int grp  = lane >> 2;
    int sub  = lane & 3;

    int row_base = blockIdx.y * 16;
    int col_base = blockIdx.x * 32;
    int ng = K >> 7;

    __shared__ u16 sA[16][16];
    __shared__ u16 sB[32][16];

    float c0 = 0.0f, c1 = 0.0f, c2 = 0.0f, c3 = 0.0f;

    for (int k0 = 0; k0 < K; k0 += 16) {
        int rA = tid >> 3;
        int cA = (tid & 7) * 2;
        int g_rA = row_base + rA;
        if (g_rA < M) {
            sA[rA][cA]     = X[g_rA * K + k0 + cA];
            sA[rA][cA + 1] = X[g_rA * K + k0 + cA + 1];
        } else {
            sA[rA][cA] = 0; sA[rA][cA + 1] = 0;
        }

        int grp_idx = k0 >> 7;
        for (int p = 0; p < 2; ++p) {
            int idx = tid + p * 128; // 0..255 pairs = 32 rows x 8 pairs (16 cols)
            int rB = idx >> 3;
            int pair_c = idx & 7;
            int g_rB = col_base + rB;
            if (g_rB < N) {
                float sc = W_scales[g_rB * ng + grp_idx];
                sB[rB][pair_c * 2]     = f2h((float)W_q8[g_rB * K + k0 + pair_c * 2]     * sc);
                sB[rB][pair_c * 2 + 1] = f2h((float)W_q8[g_rB * K + k0 + pair_c * 2 + 1] * sc);
            } else {
                sB[rB][pair_c * 2]     = 0;
                sB[rB][pair_c * 2 + 1] = 0;
            }
        }
        __syncthreads();

        u32 a0 = pack_h2(sA[grp][sub * 2],     sA[grp][sub * 2 + 1]);
        u32 a1 = pack_h2(sA[grp + 8][sub * 2], sA[grp + 8][sub * 2 + 1]);
        u32 a2 = pack_h2(sA[grp][sub * 2 + 8], sA[grp][sub * 2 + 9]);
        u32 a3 = pack_h2(sA[grp + 8][sub * 2 + 8], sA[grp + 8][sub * 2 + 9]);

        int b_row = warp * 8 + grp;
        u32 b0 = pack_h2(sB[b_row][sub * 2],     sB[b_row][sub * 2 + 1]);
        u32 b1 = pack_h2(sB[b_row][sub * 2 + 8], sB[b_row][sub * 2 + 9]);

        mma_m16n8k16(c0, c1, c2, c3, a0, a1, a2, a3, b0, b1);
        __syncthreads();
    }

    int c_col0 = col_base + warp * 8 + sub * 2;
    int c_col1 = c_col0 + 1;
    int r0 = row_base + grp;
    int r1 = row_base + grp + 8;

    float b0v = (bias && c_col0 < N) ? bias[c_col0] : 0.0f;
    float b1v = (bias && c_col1 < N) ? bias[c_col1] : 0.0f;

    c0 += b0v; c1 += b1v; c2 += b0v; c3 += b1v;
    if (apply_gelu) {
        c0 = 0.5f * c0 * (1.0f + erff(c0 * 0.7071067811865475f));
        c1 = 0.5f * c1 * (1.0f + erff(c1 * 0.7071067811865475f));
        c2 = 0.5f * c2 * (1.0f + erff(c2 * 0.7071067811865475f));
        c3 = 0.5f * c3 * (1.0f + erff(c3 * 0.7071067811865475f));
    }

    if (r0 < M) {
        if (c_col0 < N) Y[r0 * N + c_col0] = f2h(c0);
        if (c_col1 < N) Y[r0 * N + c_col1] = f2h(c1);
    }
    if (r1 < M) {
        if (c_col0 < N) Y[r1 * N + c_col0] = f2h(c2);
        if (c_col1 < N) Y[r1 * N + c_col1] = f2h(c3);
    }
}

extern "C" __global__ void k_gemm_q4_mma(
    const u16*   __restrict__ X_rot,    // [M, K] f16 (after FWHT_128 + D)
    const u8*    __restrict__ W_packed, // [N, K/2] u8 nibbles
    const float* __restrict__ W_scales, // [N, K/128] f32
    const float* __restrict__ codebook, // [16] f32
    const float* __restrict__ bias,     // [N] f32
    u16*         __restrict__ Y,        // [M, N] f16
    int M, int N, int K,
    int apply_gelu
) {
    int tid = threadIdx.x; // 0..127
    int warp = tid >> 5;
    int lane = tid & 31;
    int grp  = lane >> 2;
    int sub  = lane & 3;

    int row_base = blockIdx.y * 16;
    int col_base = blockIdx.x * 32;
    int ng = K >> 7;
    int half_K = K >> 1;

    __shared__ float sCB[16];
    if (tid < 16) sCB[tid] = codebook[tid];
    __shared__ u16 sA[16][16];
    __shared__ u16 sB[32][16];
    __syncthreads();

    float c0 = 0.0f, c1 = 0.0f, c2 = 0.0f, c3 = 0.0f;

    for (int k0 = 0; k0 < K; k0 += 16) {
        int rA = tid >> 3;
        int cA = (tid & 7) * 2;
        int g_rA = row_base + rA;
        if (g_rA < M) {
            sA[rA][cA]     = X_rot[g_rA * K + k0 + cA];
            sA[rA][cA + 1] = X_rot[g_rA * K + k0 + cA + 1];
        } else {
            sA[rA][cA] = 0; sA[rA][cA + 1] = 0;
        }

        // Unpack Q4 nibbles for sB[32][16] (512 weights -> 256 bytes -> 128 threads x 2 bytes)
        int grp_idx = k0 >> 7;
        for (int p = 0; p < 2; ++p) {
            int idx = tid + p * 128; // 0..255 bytes -> 32 rows x 8 bytes (16 cols)
            int rB = idx >> 3;       // 0..31
            int byte_col = idx & 7;  // 0..7 -> cols 2*byte_col, +1
            int g_rB = col_base + rB;
            if (g_rB < N) {
                u8 byte_val = W_packed[g_rB * half_K + (k0 >> 1) + byte_col];
                float sc = W_scales[g_rB * ng + grp_idx];
                sB[rB][byte_col * 2]     = f2h(sCB[byte_val & 0x0f] * sc);
                sB[rB][byte_col * 2 + 1] = f2h(sCB[byte_val >> 4]   * sc);
            } else {
                sB[rB][byte_col * 2]     = 0;
                sB[rB][byte_col * 2 + 1] = 0;
            }
        }
        __syncthreads();

        u32 a0 = pack_h2(sA[grp][sub * 2],     sA[grp][sub * 2 + 1]);
        u32 a1 = pack_h2(sA[grp + 8][sub * 2], sA[grp + 8][sub * 2 + 1]);
        u32 a2 = pack_h2(sA[grp][sub * 2 + 8], sA[grp][sub * 2 + 9]);
        u32 a3 = pack_h2(sA[grp + 8][sub * 2 + 8], sA[grp + 8][sub * 2 + 9]);

        int b_row = warp * 8 + grp;
        u32 b0 = pack_h2(sB[b_row][sub * 2],     sB[b_row][sub * 2 + 1]);
        u32 b1 = pack_h2(sB[b_row][sub * 2 + 8], sB[b_row][sub * 2 + 9]);

        mma_m16n8k16(c0, c1, c2, c3, a0, a1, a2, a3, b0, b1);
        __syncthreads();
    }

    int c_col0 = col_base + warp * 8 + sub * 2;
    int c_col1 = c_col0 + 1;
    int r0 = row_base + grp;
    int r1 = row_base + grp + 8;

    float b0v = (bias && c_col0 < N) ? bias[c_col0] : 0.0f;
    float b1v = (bias && c_col1 < N) ? bias[c_col1] : 0.0f;

    c0 += b0v; c1 += b1v; c2 += b0v; c3 += b1v;
    if (apply_gelu) {
        c0 = 0.5f * c0 * (1.0f + erff(c0 * 0.7071067811865475f));
        c1 = 0.5f * c1 * (1.0f + erff(c1 * 0.7071067811865475f));
        c2 = 0.5f * c2 * (1.0f + erff(c2 * 0.7071067811865475f));
        c3 = 0.5f * c3 * (1.0f + erff(c3 * 0.7071067811865475f));
    }

    if (r0 < M) {
        if (c_col0 < N) Y[r0 * N + c_col0] = f2h(c0);
        if (c_col1 < N) Y[r0 * N + c_col1] = f2h(c1);
    }
    if (r1 < M) {
        if (c_col0 < N) Y[r1 * N + c_col0] = f2h(c2);
        if (c_col1 < N) Y[r1 * N + c_col1] = f2h(c3);
    }
}

// ── 5. Encoder Residual + LayerNorm (eps=1e-7) & Conversion Helpers ────────────────────

extern "C" __global__ void k_residual_ln_f16(
    const u16*   __restrict__ x_res, // [N_tok, 384] f16
    const u16*   __restrict__ x_add, // [N_tok, 384] f16
    const float* __restrict__ ln_w,  // [384] f32
    const float* __restrict__ ln_b,  // [384] f32
    u16*         __restrict__ out_x, // [N_tok, 384] f16
    int N_tok
) {
    int row = blockIdx.x;
    if (row >= N_tok) return;
    int tid = threadIdx.x; // 128 threads -> 3 elements each
    const u16* r_ptr = x_res + row * 384;
    const u16* a_ptr = x_add + row * 384;
    u16* dst = out_x + row * 384;

    float v0 = h2f(r_ptr[tid])       + h2f(a_ptr[tid]);
    float v1 = h2f(r_ptr[tid + 128]) + h2f(a_ptr[tid + 128]);
    float v2 = h2f(r_ptr[tid + 256]) + h2f(a_ptr[tid + 256]);

    __shared__ float s_buf[4];
    float w_sum = warp_sum(v0 + v1 + v2);
    if ((tid & 31) == 0) s_buf[tid >> 5] = w_sum;
    __syncthreads();
    float mean = (s_buf[0] + s_buf[1] + s_buf[2] + s_buf[3]) / 384.0f;
    __syncthreads();

    float d0 = v0 - mean, d1 = v1 - mean, d2 = v2 - mean;
    float sq_sum = warp_sum(d0 * d0 + d1 * d1 + d2 * d2);
    if ((tid & 31) == 0) s_buf[tid >> 5] = sq_sum;
    __syncthreads();
    float var = (s_buf[0] + s_buf[1] + s_buf[2] + s_buf[3]) / 384.0f;
    float inv_std = rsqrtf(var + 1e-7f);

    dst[tid]       = f2h(d0 * inv_std * ln_w[tid]       + ln_b[tid]);
    dst[tid + 128] = f2h(d1 * inv_std * ln_w[tid + 128] + ln_b[tid + 128]);
    dst[tid + 256] = f2h(d2 * inv_std * ln_w[tid + 256] + ln_b[tid + 256]);
}

extern "C" __global__ void k_f32_to_f16(const float* src, u16* dst, int n) {
    int i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i < n) dst[i] = f2h(src[i]);
}

extern "C" __global__ void k_f16_to_f32(const u16* src, float* dst, int n) {
    int i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i < n) dst[i] = h2f(src[i]);
}

// ── 6. DeBERTa Disentangled Self-Attention (c2c + c2p + p2c) + Context ─────────────────
// Precompute C2P_tbl[B, 6, S, 512] = Q[b, q, h, 64] . rk[p, h, 64]
// and       P2C_tbl[B, 6, S, 512] = K[b, k, h, 64] . rq[p, h, 64]
// 1 block computes 16 pos entries for 1 (b, q, h): 16 warps? No: 1 warp computes 4 pos! Or block=128 (4 warps) per (b*S, h, pos_blk)!
// Let's launch grid = (512/16 = 32, B*S, 6), block = 128 (4 warps -> 4 pos entries/warp): 1 warp dot-products Q[64] with rk[p, h, 64] (2 elements per lane!).

extern "C" __global__ void k_deberta_rel_proj_mma(
    const u16* __restrict__ X_qkv,   // [BS, 384] f16 (Q or K)
    const u16* __restrict__ R_proj,  // [512, 384] f16 (rk or rq)
    float*     __restrict__ out_tbl, // [BS, H_sub, 512] f32
    int BS, int h_off, int H_sub
) {
    int tid = threadIdx.x; // 0..127
    int warp = tid >> 5;   // 0..3
    int lane = tid & 31;
    int grp  = lane >> 2;
    int sub  = lane & 3;

    int col_base = blockIdx.x * 32; // p0..p0+31
    int row_base = blockIdx.y * 16; // tok0..tok0+15
    int h_loc    = blockIdx.z;      // 0..H_sub-1
    int h        = h_off + h_loc;   // 0..5

    __shared__ u16 sA[16][16];
    __shared__ u16 sB[32][16];

    float c0 = 0.0f, c1 = 0.0f, c2 = 0.0f, c3 = 0.0f;

    for (int k0 = 0; k0 < 64; k0 += 16) {
        int rA = tid >> 3;
        int cA = (tid & 7) * 2;
        int g_rA = row_base + rA;
        if (g_rA < BS) {
            sA[rA][cA]     = X_qkv[g_rA * 384 + h * 64 + k0 + cA];
            sA[rA][cA + 1] = X_qkv[g_rA * 384 + h * 64 + k0 + cA + 1];
        } else {
            sA[rA][cA] = 0; sA[rA][cA + 1] = 0;
        }

        for (int p = 0; p < 2; ++p) {
            int idx = tid + p * 128;
            int rB = idx >> 3;
            int cB = (idx & 7) * 2;
            int g_rB = col_base + rB;
            if (g_rB < 512) {
                sB[rB][cB]     = R_proj[g_rB * 384 + h * 64 + k0 + cB];
                sB[rB][cB + 1] = R_proj[g_rB * 384 + h * 64 + k0 + cB + 1];
            } else {
                sB[rB][cB] = 0; sB[rB][cB + 1] = 0;
            }
        }
        __syncthreads();

        u32 a0 = pack_h2(sA[grp][sub * 2],     sA[grp][sub * 2 + 1]);
        u32 a1 = pack_h2(sA[grp + 8][sub * 2], sA[grp + 8][sub * 2 + 1]);
        u32 a2 = pack_h2(sA[grp][sub * 2 + 8], sA[grp][sub * 2 + 9]);
        u32 a3 = pack_h2(sA[grp + 8][sub * 2 + 8], sA[grp + 8][sub * 2 + 9]);

        int b_row = warp * 8 + grp;
        u32 b0 = pack_h2(sB[b_row][sub * 2],     sB[b_row][sub * 2 + 1]);
        u32 b1 = pack_h2(sB[b_row][sub * 2 + 8], sB[b_row][sub * 2 + 9]);

        mma_m16n8k16(c0, c1, c2, c3, a0, a1, a2, a3, b0, b1);
        __syncthreads();
    }

    int c_col0 = col_base + warp * 8 + sub * 2;
    int c_col1 = c_col0 + 1;
    int r0 = row_base + grp;
    int r1 = row_base + grp + 8;

    if (r0 < BS) {
        if (c_col0 < 512) out_tbl[(r0 * H_sub + h_loc) * 512 + c_col0] = c0;
        if (c_col1 < 512) out_tbl[(r0 * H_sub + h_loc) * 512 + c_col1] = c1;
    }
    if (r1 < BS) {
        if (c_col0 < 512) out_tbl[(r1 * H_sub + h_loc) * 512 + c_col0] = c2;
        if (c_col1 < 512) out_tbl[(r1 * H_sub + h_loc) * 512 + c_col1] = c3;
    }
}

extern "C" __global__ void k_deberta_qk_scores_mma(
    const u16*   __restrict__ Q,          // [B*S, 384] f16
    const u16*   __restrict__ K,          // [B*S, 384] f16
    const float* __restrict__ c2p_tbl,    // [B*S, H_sub, 512] f32
    const float* __restrict__ p2c_tbl,    // [B*S, H_sub, 512] f32
    const int*   __restrict__ c2p_pos,    // [S, S]
    const int*   __restrict__ p2c_t_pos,  // [S, S]
    const int*   __restrict__ mask,       // [B, S]
    float*       __restrict__ scores_f32, // [B, H_sub, S, S] f32
    int B, int S, int h_off, int H_sub
) {
    int tid = threadIdx.x; // 0..127
    int warp = tid >> 5;
    int lane = tid & 31;
    int grp  = lane >> 2;
    int sub  = lane & 3;

    int k_base = blockIdx.x * 32;
    int q_base = blockIdx.y * 16;
    int bh     = blockIdx.z;
    int b      = bh / H_sub;
    int h_loc  = bh % H_sub;
    int h      = h_off + h_loc;
    if (b >= B) return;

    const u16* Q_b = Q + b * S * 384 + h * 64;
    const u16* K_b = K + b * S * 384 + h * 64;

    __shared__ u16 sA[16][16];
    __shared__ u16 sB[32][16];

    float c0 = 0.0f, c1 = 0.0f, c2 = 0.0f, c3 = 0.0f;

    for (int k0 = 0; k0 < 64; k0 += 16) {
        int rA = tid >> 3;
        int cA = (tid & 7) * 2;
        int g_q = q_base + rA;
        if (g_q < S) {
            sA[rA][cA]     = Q_b[g_q * 384 + k0 + cA];
            sA[rA][cA + 1] = Q_b[g_q * 384 + k0 + cA + 1];
        } else {
            sA[rA][cA] = 0; sA[rA][cA + 1] = 0;
        }

        for (int p = 0; p < 2; ++p) {
            int idx = tid + p * 128;
            int rB = idx >> 3;
            int cB = (idx & 7) * 2;
            int g_k = k_base + rB;
            if (g_k < S) {
                sB[rB][cB]     = K_b[g_k * 384 + k0 + cB];
                sB[rB][cB + 1] = K_b[g_k * 384 + k0 + cB + 1];
            } else {
                sB[rB][cB] = 0; sB[rB][cB + 1] = 0;
            }
        }
        __syncthreads();

        u32 a0 = pack_h2(sA[grp][sub * 2],     sA[grp][sub * 2 + 1]);
        u32 a1 = pack_h2(sA[grp + 8][sub * 2], sA[grp + 8][sub * 2 + 1]);
        u32 a2 = pack_h2(sA[grp][sub * 2 + 8], sA[grp][sub * 2 + 9]);
        u32 a3 = pack_h2(sA[grp + 8][sub * 2 + 8], sA[grp + 8][sub * 2 + 9]);

        int b_row = warp * 8 + grp;
        u32 b0 = pack_h2(sB[b_row][sub * 2],     sB[b_row][sub * 2 + 1]);
        u32 b1 = pack_h2(sB[b_row][sub * 2 + 8], sB[b_row][sub * 2 + 9]);

        mma_m16n8k16(c0, c1, c2, c3, a0, a1, a2, a3, b0, b1);
        __syncthreads();
    }

    int c_col0 = k_base + warp * 8 + sub * 2;
    int c_col1 = c_col0 + 1;
    int r0 = q_base + grp;
    int r1 = q_base + grp + 8;

    const float inv_sqrt_192 = 0.07216878364870322f;
    float* dst_base = scores_f32 + (b * H_sub + h_loc) * S * S;

    int mk0 = (c_col0 < S) ? mask[b * S + c_col0] : 0;
    int mk1 = (c_col1 < S) ? mask[b * S + c_col1] : 0;

    if (r0 < S) {
        int mq0 = mask[b * S + r0];
        int bq0 = b * S + r0;
        if (c_col0 < S) {
            float sv = -65504.0f;
            if (mq0 && mk0) {
                sv = (c0 + c2p_tbl[(bq0 * H_sub + h_loc) * 512 + c2p_pos[r0 * S + c_col0]]
                         + p2c_tbl[((b * S + c_col0) * H_sub + h_loc) * 512 + p2c_t_pos[r0 * S + c_col0]]) * inv_sqrt_192;
            }
            dst_base[r0 * S + c_col0] = sv;
        }
        if (c_col1 < S) {
            float sv = -65504.0f;
            if (mq0 && mk1) {
                sv = (c1 + c2p_tbl[(bq0 * H_sub + h_loc) * 512 + c2p_pos[r0 * S + c_col1]]
                         + p2c_tbl[((b * S + c_col1) * H_sub + h_loc) * 512 + p2c_t_pos[r0 * S + c_col1]]) * inv_sqrt_192;
            }
            dst_base[r0 * S + c_col1] = sv;
        }
    }
    if (r1 < S) {
        int mq1 = mask[b * S + r1];
        int bq1 = b * S + r1;
        if (c_col0 < S) {
            float sv = -65504.0f;
            if (mq1 && mk0) {
                sv = (c2 + c2p_tbl[(bq1 * H_sub + h_loc) * 512 + c2p_pos[r1 * S + c_col0]]
                         + p2c_tbl[((b * S + c_col0) * H_sub + h_loc) * 512 + p2c_t_pos[r1 * S + c_col0]]) * inv_sqrt_192;
            }
            dst_base[r1 * S + c_col0] = sv;
        }
        if (c_col1 < S) {
            float sv = -65504.0f;
            if (mq1 && mk1) {
                sv = (c3 + c2p_tbl[(bq1 * H_sub + h_loc) * 512 + c2p_pos[r1 * S + c_col1]]
                         + p2c_tbl[((b * S + c_col1) * H_sub + h_loc) * 512 + p2c_t_pos[r1 * S + c_col1]]) * inv_sqrt_192;
            }
            dst_base[r1 * S + c_col1] = sv;
        }
    }
}

extern "C" __global__ void k_deberta_softmax_inplace(
    const float* __restrict__ scores_f32, // [B, H_sub, S, S] f32
    u16*         __restrict__ probs,      // [B, H_sub, S, S] f16
    const int*   __restrict__ mask,       // [B, S]
    int B, int S, int H_sub
) {
    int q = blockIdx.x;
    int h_loc = blockIdx.y;
    int b = blockIdx.z;
    if (b >= B || h_loc >= H_sub || q >= S) return;
    int tid = threadIdx.x; // 0..127

    const float* in_row = scores_f32 + ((b * H_sub + h_loc) * S + q) * S;
    u16* out_row = probs + ((b * H_sub + h_loc) * S + q) * S;
    if (mask[b * S + q] == 0) {
        for (int k = tid; k < S; k += 128) out_row[k] = 0;
        return;
    }

    __shared__ float s_scores[512];
    __shared__ float s_red[4];

    float local_max = -1e30f;
    for (int k = tid; k < S; k += 128) {
        float val = in_row[k];
        s_scores[k] = val;
        local_max = fmaxf(local_max, val);
    }
    float wm = warp_max(local_max);
    if ((tid & 31) == 0) s_red[tid >> 5] = wm;
    __syncthreads();
    float row_max = fmaxf(fmaxf(s_red[0], s_red[1]), fmaxf(s_red[2], s_red[3]));
    __syncthreads();

    float local_sum = 0.0f;
    for (int k = tid; k < S; k += 128) {
        float e = expf(s_scores[k] - row_max);
        s_scores[k] = e;
        local_sum += e;
    }
    float ws = warp_sum(local_sum);
    if ((tid & 31) == 0) s_red[tid >> 5] = ws;
    __syncthreads();
    float inv_sum = 1.0f / (s_red[0] + s_red[1] + s_red[2] + s_red[3] + 1e-12f);

    for (int k = tid; k < S; k += 128) {
        out_row[k] = f2h(s_scores[k] * inv_sum);
    }
}

extern "C" __global__ void k_deberta_pv_mma(
    const u16* __restrict__ probs, // [B, H_sub, S, S] f16
    const u16* __restrict__ V,     // [B*S, 384] f16
    u16*       __restrict__ ctx,   // [B*S, 384] f16
    int B, int S, int h_off, int H_sub
) {
    int tid = threadIdx.x; // 0..127
    int warp = tid >> 5;
    int lane = tid & 31;
    int grp  = lane >> 2;
    int sub  = lane & 3;

    int col_base = blockIdx.x * 32; // d: 0 or 32
    int q_base   = blockIdx.y * 16;
    int bh       = blockIdx.z;
    int b        = bh / H_sub;
    int h_loc    = bh % H_sub;
    int h        = h_off + h_loc;
    if (b >= B) return;

    const u16* P_bh = probs + (b * H_sub + h_loc) * S * S;
    const u16* V_bh = V + b * S * 384 + h * 64;

    __shared__ u16 sA[16][16];
    __shared__ u16 sB[32][17]; // +1 pad avoids bank conflicts

    float c0 = 0.0f, c1 = 0.0f, c2 = 0.0f, c3 = 0.0f;

    for (int k0 = 0; k0 < S; k0 += 16) {
        int rA = tid >> 3;
        int cA = (tid & 7) * 2;
        int g_q = q_base + rA;
        if (g_q < S && k0 + cA + 1 < S) {
            sA[rA][cA]     = P_bh[g_q * S + k0 + cA];
            sA[rA][cA + 1] = P_bh[g_q * S + k0 + cA + 1];
        } else {
            sA[rA][cA]     = (g_q < S && k0 + cA < S)     ? P_bh[g_q * S + k0 + cA]     : 0;
            sA[rA][cA + 1] = (g_q < S && k0 + cA + 1 < S) ? P_bh[g_q * S + k0 + cA + 1] : 0;
        }

        // Coalesced load of V[k0..k0+15][col_base..col_base+31] into transposed sB[d][k]
        for (int p = 0; p < 2; ++p) {
            int idx = tid + p * 128;
            int k_loc  = idx >> 4;        // 0..15
            int d_pair = (idx & 15) * 2;  // 0,2..30
            int g_k    = k0 + k_loc;
            int g_d    = col_base + d_pair;
            if (g_k < S && g_d + 1 < 64) {
                sB[d_pair][k_loc]     = V_bh[g_k * 384 + g_d];
                sB[d_pair + 1][k_loc] = V_bh[g_k * 384 + g_d + 1];
            } else {
                sB[d_pair][k_loc]     = (g_k < S && g_d < 64)     ? V_bh[g_k * 384 + g_d]     : 0;
                sB[d_pair + 1][k_loc] = (g_k < S && g_d + 1 < 64) ? V_bh[g_k * 384 + g_d + 1] : 0;
            }
        }
        __syncthreads();

        u32 a0 = pack_h2(sA[grp][sub * 2],     sA[grp][sub * 2 + 1]);
        u32 a1 = pack_h2(sA[grp + 8][sub * 2], sA[grp + 8][sub * 2 + 1]);
        u32 a2 = pack_h2(sA[grp][sub * 2 + 8], sA[grp][sub * 2 + 9]);
        u32 a3 = pack_h2(sA[grp + 8][sub * 2 + 8], sA[grp + 8][sub * 2 + 9]);

        int b_row = warp * 8 + grp;
        u32 b0 = pack_h2(sB[b_row][sub * 2],     sB[b_row][sub * 2 + 1]);
        u32 b1 = pack_h2(sB[b_row][sub * 2 + 8], sB[b_row][sub * 2 + 9]);

        mma_m16n8k16(c0, c1, c2, c3, a0, a1, a2, a3, b0, b1);
        __syncthreads();
    }

    int c_col0 = col_base + warp * 8 + sub * 2;
    int c_col1 = c_col0 + 1;
    int r0 = q_base + grp;
    int r1 = q_base + grp + 8;

    u16* ctx_bh = ctx + b * S * 384 + h * 64;
    if (r0 < S) {
        if (c_col0 < 64) ctx_bh[r0 * 384 + c_col0] = f2h(c0);
        if (c_col1 < 64) ctx_bh[r0 * 384 + c_col1] = f2h(c1);
    }
    if (r1 < S) {
        if (c_col0 < 64) ctx_bh[r1 * 384 + c_col0] = f2h(c2);
        if (c_col1 < 64) ctx_bh[r1 * 384 + c_col1] = f2h(c3);
    }
}

extern "C" __global__ void k_deberta_rel_proj_scores(
    const u16* __restrict__ X_qkv,   // [B*S, 384] f16 (Q or K)
    const u16* __restrict__ R_proj,  // [512, 384] f16 (rk or rq)
    float*     __restrict__ out_tbl, // [B*S, 6, 512] f32 (stride [6, 512] per token, or [6, B*S, 512])
    int BS
) {
    int tok = blockIdx.y;
    int h   = blockIdx.z;
    int p0  = blockIdx.x * 16; // 16 positions per block (0..511)
    if (tok >= BS) return;

    int warp = threadIdx.x >> 5; // 0..3 -> 4 positions per warp
    int lane = threadIdx.x & 31; // 0..31 -> 2 dims per lane (d = lane*2, lane*2+1)

    const u16* v_ptr = X_qkv + tok * 384 + h * 64 + lane * 2;
    float q0 = h2f(v_ptr[0]);
    float q1 = h2f(v_ptr[1]);

    for (int i = 0; i < 4; ++i) {
        int p = p0 + warp * 4 + i;
        if (p < 512) {
            const u16* r_ptr = R_proj + p * 384 + h * 64 + lane * 2;
            float s = warp_sum(q0 * h2f(r_ptr[0]) + q1 * h2f(r_ptr[1]));
            if (lane == 0) {
                out_tbl[((tok * 6 + h) * 512) + p] = s;
            }
        }
    }
}

// Compute c2c + c2p + p2c, scale by 1/sqrt(192), mask, softmax -> probs[B, 6, S, S] f16
// grid = (S, 6, B), block = 128 threads (4 warps cooperate over S <= 512, or loop stride 128!)
extern "C" __global__ void k_deberta_attn_softmax(
    const u16*   __restrict__ Q,        // [B*S, 384] f16
    const u16*   __restrict__ K,        // [B*S, 384] f16
    const float* __restrict__ c2p_tbl,  // [B*S, 6, 512] f32
    const float* __restrict__ p2c_tbl,  // [B*S, 6, 512] f32
    const int*   __restrict__ c2p_pos,  // [S, S]
    const int*   __restrict__ p2c_t_pos,// [S, S]
    const int*   __restrict__ mask,     // [B, S]
    u16*         __restrict__ probs,    // [B, 6, S, S] f16
    int B, int S
) {
    int q = blockIdx.x;
    int h = blockIdx.y;
    int b = blockIdx.z;
    if (b >= B || h >= 6 || q >= S) return;

    int tid = threadIdx.x; // 0..127
    __shared__ float s_q[64];
    __shared__ float s_scores[512];
    __shared__ float s_red[4];

    int bq = b * S + q;
    const u16* q_ptr = Q + bq * 384 + h * 64;
    if (tid < 64) s_q[tid] = h2f(q_ptr[tid]);
    __syncthreads();

    int m_q = mask[bq];
    const float inv_sqrt_192 = 0.07216878364870322f;
    const float* c2p_row = c2p_tbl + (bq * 6 + h) * 512;

    float local_max = -1e30f;
    for (int k = tid; k < S; k += 128) {
        int bk = b * S + k;
        float val;
        if (m_q == 0 || mask[bk] == 0) {
            val = -65504.0f;
        } else {
            const u16* k_ptr = K + bk * 384 + h * 64;
            float c2c = 0.0f;
            #pragma unroll 8
            for (int d = 0; d < 64; ++d) c2c += s_q[d] * h2f(k_ptr[d]);
            float c2p = c2p_row[c2p_pos[q * S + k]];
            float p2c = p2c_tbl[(bk * 6 + h) * 512 + p2c_t_pos[q * S + k]];
            val = (c2c + c2p + p2c) * inv_sqrt_192;
        }
        s_scores[k] = val;
        local_max = fmaxf(local_max, val);
    }

    float wm = warp_max(local_max);
    if ((tid & 31) == 0) s_red[tid >> 5] = wm;
    __syncthreads();
    float row_max = fmaxf(fmaxf(s_red[0], s_red[1]), fmaxf(s_red[2], s_red[3]));
    __syncthreads();

    float local_sum = 0.0f;
    for (int k = tid; k < S; k += 128) {
        float e = expf(s_scores[k] - row_max);
        s_scores[k] = e;
        local_sum += e;
    }
    float ws = warp_sum(local_sum);
    if ((tid & 31) == 0) s_red[tid >> 5] = ws;
    __syncthreads();
    float inv_sum = 1.0f / (s_red[0] + s_red[1] + s_red[2] + s_red[3] + 1e-12f);

    u16* out_row = probs + ((b * 6 + h) * S + q) * S;
    for (int k = tid; k < S; k += 128) {
        out_row[k] = f2h(s_scores[k] * inv_sum);
    }
}

// Context = probs @ V -> [B*S, 384] f16. grid = (S, 6, B), block = 64 threads (1 per d in 0..63).
extern "C" __global__ void k_deberta_attn_context(
    const u16* __restrict__ probs, // [B, 6, S, S] f16
    const u16* __restrict__ V,     // [B*S, 384] f16
    u16*       __restrict__ ctx,   // [B*S, 384] f16
    int B, int S
) {
    int q = blockIdx.x;
    int h = blockIdx.y;
    int b = blockIdx.z;
    int d = threadIdx.x; // 0..63
    if (b >= B || h >= 6 || q >= S || d >= 64) return;

    const u16* p_row = probs + ((b * 6 + h) * S + q) * S;
    const u16* v_base = V + b * S * 384 + h * 64 + d;
    float acc = 0.0f;
    for (int k = 0; k < S; ++k) {
        acc += h2f(p_row[k]) * h2f(v_base[k * 384]);
    }
    ctx[(b * S + q) * 384 + h * 64 + d] = f2h(acc);
}

// ── 7. General FP32 Linear GEMM (for small exact Boundary Head) ────────────────────────
// Y[M, N] = X[M, K] @ W[N, K]^T + bias[N]
// Tiled 16x16 threads (each thread computes 1 element) — ultra clean, exact IEEE FP32!
extern "C" __global__ void k_linear_f32(
    const float* __restrict__ X,    // [M, K]
    const float* __restrict__ W,    // [N, K]
    const float* __restrict__ bias, // [N] or null
    float*       __restrict__ Y,    // [M, N]
    int M, int N, int K
) {
    __shared__ float sX[16][16];
    __shared__ float sW[16][16]; // sW[local_n][local_k]
    int lx = threadIdx.x; // 0..15
    int ly = threadIdx.y; // 0..15
    int m = blockIdx.y * 16 + ly;
    int n = blockIdx.x * 16 + lx;
    int n_load = blockIdx.x * 16 + ly; // load row n_load along lx=k

    float acc = 0.0f;
    for (int k0 = 0; k0 < K; k0 += 16) {
        sX[ly][lx] = (m < M && k0 + lx < K) ? X[m * K + k0 + lx] : 0.0f;
        sW[ly][lx] = (n_load < N && k0 + lx < K) ? W[n_load * K + k0 + lx] : 0.0f;
        __syncthreads();
        #pragma unroll
        for (int k = 0; k < 16; ++k) {
            acc += sX[ly][k] * sW[lx][k];
        }
        __syncthreads();
    }
    if (m < M && n < N) {
        Y[m * N + n] = acc + (bias ? bias[n] : 0.0f);
    }
}

// ── 8. Boundary Head Parameterized Kernels (L as runtime argument) ────────────────────

extern "C" __global__ void k_ln_f32(
    const float* __restrict__ X,
    const float* __restrict__ ln_w,
    const float* __restrict__ ln_b,
    float*       __restrict__ Y,
    int rows, int D, float eps
) {
    int r = blockIdx.x;
    if (r >= rows) return;
    int tid = threadIdx.x; // 64 or 128 threads (D=64 or 128)
    const float* xr = X + r * D;
    float* yr = Y + r * D;

    __shared__ float s_buf[4];
    float v = (tid < D) ? xr[tid] : 0.0f;
    float w_sum = warp_sum(v);
    if ((tid & 31) == 0) s_buf[tid >> 5] = w_sum;
    __syncthreads();
    float total_sum = 0.0f;
    int nw = (blockDim.x + 31) >> 5;
    for (int i = 0; i < nw; ++i) total_sum += s_buf[i];
    float mean = total_sum / (float)D;
    __syncthreads();

    float d = (tid < D) ? (v - mean) : 0.0f;
    float w_sq = warp_sum(d * d);
    if ((tid & 31) == 0) s_buf[tid >> 5] = w_sq;
    __syncthreads();
    float total_sq = 0.0f;
    for (int i = 0; i < nw; ++i) total_sq += s_buf[i];
    float inv_std = rsqrtf(total_sq / (float)D + eps);

    if (tid < D) yr[tid] = d * inv_std * ln_w[tid] + ln_b[tid];
}

extern "C" __global__ void k_bh_gather_lr(
    const float* __restrict__ hidden,     // [B, S, 384]
    const int*   __restrict__ word_idx,   // [B, W]
    const int*   __restrict__ word_mask,  // [B, W]
    const int*   __restrict__ query_idx,  // [B, Q]
    const int*   __restrict__ query_mask, // [B, Q]
    const float* __restrict__ bos_state,  // [384]
    const float* __restrict__ eos_state,  // [384]
    const int*   __restrict__ num_words,  // [B]
    float*       __restrict__ word_h,     // [B, W, 384]
    float*       __restrict__ query_h,    // [B, Q, 384]
    float*       __restrict__ left_in,    // [B, W+1, 384]
    float*       __restrict__ right_in,   // [B, W+1, 384]
    int B, int S, int W, int Q
) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    int total_b = B * (W + 1) * 384;
    if (tid < total_b) {
        int d = tid % 384;
        int pos = (tid / 384) % (W + 1);
        int b = tid / ((W + 1) * 384);
        int nw = num_words[b];
        if (nw > W) nw = W;

        // Gather word_h at pos < W
        if (pos < W) {
            int wm = word_mask[b * W + pos];
            int wi = word_idx[b * W + pos];
            if (wi < 0) wi = 0; else if (wi >= S) wi = S - 1;
            float wh = wm ? hidden[(b * S + wi) * 384 + d] : 0.0f;
            word_h[(b * W + pos) * 384 + d] = wh;
        }
        // left_in: pos==0 -> bos, pos in 1..W -> word_h[pos-1]
        float lv = 0.0f;
        if (pos == 0) {
            lv = bos_state[d];
        } else {
            int wm = word_mask[b * W + (pos - 1)];
            int wi = word_idx[b * W + (pos - 1)];
            if (wi < 0) wi = 0; else if (wi >= S) wi = S - 1;
            lv = wm ? hidden[(b * S + wi) * 384 + d] : 0.0f;
        }
        left_in[tid] = lv;

        // right_in: pos == W or pos == nw -> eos, pos < W -> word_h[pos]
        float rv = 0.0f;
        if (pos == W || pos == nw) {
            rv = eos_state[d];
        } else {
            int wm = word_mask[b * W + pos];
            int wi = word_idx[b * W + pos];
            if (wi < 0) wi = 0; else if (wi >= S) wi = S - 1;
            rv = wm ? hidden[(b * S + wi) * 384 + d] : 0.0f;
        }
        right_in[tid] = rv;
    }

    int total_q = B * Q * 384;
    if (tid < total_q) {
        int d = tid % 384;
        int q = (tid / 384) % Q;
        int b = tid / (Q * 384);
        int qm = query_mask[b * Q + q];
        int qi = query_idx[b * Q + q];
        if (qi < 0) qi = 0; else if (qi >= S) qi = S - 1;
        query_h[tid] = qm ? hidden[(b * S + qi) * 384 + d] : 0.0f;
    }
}

// Combine left_proj[B*(W+1), 128] and right_proj[B*(W+1), 128] into cat[B*(W+1), 256]
extern "C" __global__ void k_concat_2x128(
    const float* __restrict__ A,
    const float* __restrict__ B_in,
    float*       __restrict__ out_cat,
    int rows
) {
    int i = blockIdx.x * blockDim.x + threadIdx.x;
    int total = rows * 256;
    if (i >= total) return;
    int r = i / 256;
    int c = i % 256;
    out_cat[i] = (c < 128) ? A[r * 128 + c] : B_in[r * 128 + (c - 128)];
}

// 4-head window-128 SDPA for boundary encoder (L_b = W + 1 <= 513)
// grid = (W+1, 4, B), block = 128
extern "C" __global__ void k_bh_attn_sdpa(
    const float* __restrict__ qkv,       // [B, W+1, 384] (3 * 4 * 32)
    const int*   __restrict__ num_words, // [B]
    float*       __restrict__ ctx,       // [B, W+1, 128]
    int B, int Lb
) {
    int i = blockIdx.x;
    int h = blockIdx.y;
    int b = blockIdx.z;
    if (b >= B || h >= 4 || i >= Lb) return;
    int tid = threadIdx.x; // 0..127

    int nw = num_words[b];
    if (nw >= Lb) nw = Lb - 1;
    bool valid_i = (i <= nw);

    __shared__ float s_q[32];
    __shared__ float s_scores[514];
    __shared__ float s_red[4];

    const float scale = 0.4204482138156891f; // 32^-0.25
    const float* q_ptr = qkv + (b * Lb + i) * 384 + 0 * 128 + h * 32;
    if (tid < 32) s_q[tid] = q_ptr[tid] * scale;
    __syncthreads();

    float local_max = -1e30f;
    for (int j = tid; j < Lb; j += 128) {
        int dist = i - j; if (dist < 0) dist = -dist;
        bool allow = ((j <= nw) && (dist <= 128)) || (i == j);
        float s;
        if (!allow) {
            s = -3.4028234663852886e+38f;
        } else {
            const float* k_ptr = qkv + (b * Lb + j) * 384 + 128 + h * 32;
            float dot = 0.0f;
            #pragma unroll 8
            for (int d = 0; d < 32; ++d) dot += s_q[d] * (k_ptr[d] * scale);
            s = dot;
        }
        s_scores[j] = s;
        local_max = fmaxf(local_max, s);
    }
    float wm = warp_max(local_max);
    if ((tid & 31) == 0) s_red[tid >> 5] = wm;
    __syncthreads();
    float rmax = fmaxf(fmaxf(s_red[0], s_red[1]), fmaxf(s_red[2], s_red[3]));
    __syncthreads();

    float local_sum = 0.0f;
    for (int j = tid; j < Lb; j += 128) {
        float e = (s_scores[j] < -1e30f) ? 0.0f : expf(s_scores[j] - rmax);
        s_scores[j] = e;
        local_sum += e;
    }
    float ws = warp_sum(local_sum);
    if ((tid & 31) == 0) s_red[tid >> 5] = ws;
    __syncthreads();
    float denom = s_red[0] + s_red[1] + s_red[2] + s_red[3];
    float inv_sum = (denom > 0.0f) ? (1.0f / denom) : 0.0f;
    for (int j = tid; j < Lb; j += 128) s_scores[j] *= inv_sum;
    __syncthreads();

    if (tid < 32) {
        float acc = 0.0f;
        for (int j = 0; j < Lb; ++j) {
            float v = qkv[(b * Lb + j) * 384 + 256 + h * 32 + tid];
            acc += s_scores[j] * v;
        }
        ctx[(b * Lb + i) * 128 + h * 32 + tid] = valid_i ? acc : 0.0f;
    }
}

extern "C" __global__ void k_add_masked_f32(
    const float* __restrict__ res,
    const float* __restrict__ branch,
    const int*   __restrict__ num_words,
    float*       __restrict__ dst,
    int B, int Lb, int D
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int total = B * Lb * D;
    if (idx >= total) return;
    int pos = (idx / D) % Lb;
    int b = idx / (Lb * D);
    int nw = num_words[b];
    if (nw >= Lb) nw = Lb - 1;
    dst[idx] = (pos <= nw) ? (res[idx] + branch[idx]) : 0.0f;
}

// SwiGLU: out[r, 0..255] = in[r, 0..255] * silu(in[r, 256..511])
extern "C" __global__ void k_swiglu_256(const float* in512, float* out256, int rows) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int total = rows * 256;
    if (idx >= total) return;
    int r = idx / 256;
    int c = idx % 256;
    float a = in512[r * 512 + c];
    float b = in512[r * 512 + 256 + c];
    float silu_b = b / (1.0f + expf(-b));
    out256[idx] = a * silu_b;
}

// Compute start_scores[B, Q, W+1], end_scores[B, Q, W+1], inside_prefix[B, Q, W+1], inside_mean[B, Q]
// Plus amax_s[B, W+1], amax_e[B, W+1]
// grid = (Q, B), block = 128 threads
extern "C" __global__ void k_bh_query_scores(
    const float* __restrict__ sb,         // [B, W+1, 128]
    const float* __restrict__ sq,         // [B, Q, 128]
    const float* __restrict__ eb,         // [B, W+1, 128]
    const float* __restrict__ eq,         // [B, Q, 128]
    const float* __restrict__ it,         // [B, W, 128]
    const float* __restrict__ iq,         // [B, Q, 128]
    const int*   __restrict__ word_mask,  // [B, W]
    const int*   __restrict__ query_mask, // [B, Q]
    const int*   __restrict__ num_words,  // [B]
    float*       __restrict__ start_sc,   // [B, Q, W+1]
    float*       __restrict__ end_sc,     // [B, Q, W+1]
    float*       __restrict__ inside_pref,// [B, Q, W+1]
    float*       __restrict__ inside_mean,// [B, Q]
    int B, int W, int Q
) {
    int q = blockIdx.x;
    int b = blockIdx.y;
    if (b >= B || q >= Q) return;
    int tid = threadIdx.x;
    int Lb = W + 1;
    int qm = query_mask[b * Q + q];
    int nw = num_words[b]; if (nw > W) nw = W;

    __shared__ float s_sq[128], s_eq[128], s_iq[128];
    s_sq[tid] = sq[(b * Q + q) * 128 + tid];
    s_eq[tid] = eq[(b * Q + q) * 128 + tid];
    s_iq[tid] = iq[(b * Q + q) * 128 + tid];
    __syncthreads();

    const float scale = 0.0883883461356163f; // 1/sqrt(128)
    __shared__ float s_in[514];
    __shared__ float s_red[4];

    float local_in_sum = 0.0f;
    for (int l = tid; l < Lb; l += 128) {
        bool bv = (l <= nw) && (qm != 0);
        if (bv) {
            float ds = 0.0f, de = 0.0f;
            const float* sb_p = sb + (b * Lb + l) * 128;
            const float* eb_p = eb + (b * Lb + l) * 128;
            #pragma unroll 8
            for (int d = 0; d < 128; ++d) {
                ds += sb_p[d] * s_sq[d];
                de += eb_p[d] * s_eq[d];
            }
            start_sc[(b * Q + q) * Lb + l] = ds * scale;
            end_sc[(b * Q + q) * Lb + l]   = de * scale;
        } else {
            start_sc[(b * Q + q) * Lb + l] = -10000.0f;
            end_sc[(b * Q + q) * Lb + l]   = -10000.0f;
        }

        if (l < W) {
            bool wv = (word_mask[b * W + l] != 0) && (qm != 0);
            float di = 0.0f;
            if (wv) {
                const float* it_p = it + (b * W + l) * 128;
                #pragma unroll 8
                for (int d = 0; d < 128; ++d) di += it_p[d] * s_iq[d];
                di *= scale;
                local_in_sum += di;
            }
            s_in[l] = di;
        }
    }

    float ws = warp_sum(local_in_sum);
    if ((tid & 31) == 0) s_red[tid >> 5] = ws;
    __syncthreads();
    int valid_cnt = (qm != 0 && nw > 0) ? nw : 1;
    float mean_v = (s_red[0] + s_red[1] + s_red[2] + s_red[3]) / (float)valid_cnt;
    if (tid == 0) {
        inside_mean[b * Q + q] = mean_v;
        float acc = 0.0f;
        inside_pref[(b * Q + q) * Lb + 0] = 0.0f;
        for (int l = 0; l < W; ++l) {
            bool wv = (word_mask[b * W + l] != 0) && (qm != 0);
            if (wv) acc += (s_in[l] - mean_v);
            inside_pref[(b * Q + q) * Lb + l + 1] = acc;
        }
    }
}

// Parallel 512-thread bitonic sort (descending by val, tie-break ascending key)
__device__ __forceinline__ void bitonic_sort_1024_desc(float* s_val, int* s_key, int tid) {
    for (int k = 2; k <= 1024; k <<= 1) {
        for (int j = k >> 1; j > 0; j >>= 1) {
            int i = ((tid & ~(j - 1)) << 1) | (tid & (j - 1));
            int p = i | j;
            bool desc = ((i & k) == 0);
            float vi = s_val[i], vp = s_val[p];
            int ki = s_key[i], kp = s_key[p];
            bool do_swap = desc ? (vi < vp || (vi == vp && ki > kp)) : (vi > vp || (vi == vp && ki < kp));
            if (do_swap) {
                s_val[i] = vp; s_val[p] = vi;
                s_key[i] = kp; s_key[p] = ki;
            }
            __syncthreads();
        }
    }
}

// Pool builder: 1 block of 512 threads per batch item b.
// All 1024 pairs from distinct (top_s[32], top_e[32]) are already unique -> zero O(N^2) dedup!
extern "C" __global__ void k_bh_pool_builder(
    const float* __restrict__ start_sc,   // [B, Q, W+1]
    const float* __restrict__ end_sc,     // [B, Q, W+1]
    const float* __restrict__ pb_s,       // [B, W+1, 128]
    const float* __restrict__ pb_e,       // [B, W+1, 128]
    const int*   __restrict__ query_mask, // [B, Q]
    const int*   __restrict__ num_words,  // [B]
    int*         __restrict__ cand_s,     // [B, 192]
    int*         __restrict__ cand_e,     // [B, 192]
    u8*          __restrict__ cand_valid, // [B, 192]
    float*       __restrict__ cand_prior, // [B, 192]
    int B, int W, int Q
) {
    int b = blockIdx.x;
    if (b >= B) return;
    int tid = threadIdx.x; // 0..511
    int Lb = W + 1;
    int nw = num_words[b]; if (nw > W) nw = W;

    bool any_q = false;
    for (int q = 0; q < Q; ++q) if (query_mask[b * Q + q] != 0) any_q = true;

    __shared__ float s_amax_s[514], s_amax_e[514];
    for (int l = tid; l < Lb; l += 512) {
        float ms = -10000.0f, me = -10000.0f;
        for (int q = 0; q < Q; ++q) {
            float sv = start_sc[(b * Q + q) * Lb + l];
            float ev = end_sc[(b * Q + q) * Lb + l];
            if (sv > ms) ms = sv;
            if (ev > me) me = ev;
        }
        s_amax_s[l] = ms;
        s_amax_e[l] = me;
    }
    __syncthreads();

    __shared__ float s_sort_val[1024];
    __shared__ int   s_sort_key[1024];
    __shared__ int   s_top_s[32], s_top_e[32];
    __shared__ u8    s_val_s[32], s_val_e[32];

    // 1. Parallel top-32 starts via bitonic sort on 1024 entries
    int Kb = (Lb < 32) ? Lb : 32;
    for (int idx = tid; idx < 1024; idx += 512) {
        bool valid_pos = (idx <= nw) && any_q;
        s_sort_val[idx] = (idx < Lb) ? (valid_pos ? s_amax_s[idx] : -10000.0f) : -1e30f;
        s_sort_key[idx] = idx;
    }
    __syncthreads();
    bitonic_sort_1024_desc(s_sort_val, s_sort_key, tid);
    if (tid < 32) {
        bool ok_s = (tid < Kb) && (s_sort_key[tid] <= nw) && any_q;
        s_top_s[tid] = ok_s ? s_sort_key[tid] : 0;
        s_val_s[tid] = ok_s ? 1 : 0;
    }
    __syncthreads();

    // 2. Parallel top-32 ends via bitonic sort
    for (int idx = tid; idx < 1024; idx += 512) {
        bool valid_pos = (idx <= nw) && any_q;
        s_sort_val[idx] = (idx < Lb) ? (valid_pos ? s_amax_e[idx] : -10000.0f) : -1e30f;
        s_sort_key[idx] = idx;
    }
    __syncthreads();
    bitonic_sort_1024_desc(s_sort_val, s_sort_key, tid);
    if (tid < 32) {
        bool ok_e = (tid < Kb) && (s_sort_key[tid] <= nw) && any_q;
        s_top_e[tid] = ok_e ? s_sort_key[tid] : 0;
        s_val_e[tid] = ok_e ? 1 : 0;
    }
    __syncthreads();

    __shared__ float s_grid_pdot[1024];
    __shared__ float s_eff_prio[1024];
    __shared__ u8    s_grid_valid[1024];
    const float inv_sqrt_128 = 1.0f / 11.313708305358887f;

    // 3. Parallel 1024 pair_dot + global_prior (2 pairs per thread!)
    for (int idx = tid; idx < 1024; idx += 512) {
        int i = idx >> 5;
        int j = idx & 31;
        int ss = s_top_s[i];
        int ee = s_top_e[j];
        bool vp = (i < Kb) && (j < Kb) && (s_val_s[i] != 0) && (s_val_e[j] != 0) && (ee > ss);
        float pd = 0.0f;
        if (vp) {
            const float* ps_p = pb_s + (b * Lb + ss) * 128;
            const float* pe_p = pb_e + (b * Lb + ee) * 128;
            #pragma unroll 8
            for (int d = 0; d < 128; ++d) pd += ps_p[d] * pe_p[d];
            pd *= inv_sqrt_128;
        }
        s_grid_pdot[idx]  = pd;
        s_grid_valid[idx] = vp ? 1 : 0;
        s_eff_prio[idx]   = vp ? (pd + s_amax_s[ss] + s_amax_e[ee]) : -1e30f;
    }
    __syncthreads();

    // 4. Parallel per-query top-8 priority boost (sort 1024 per query -> top 8)
    for (int q = 0; q < Q; ++q) {
        if (query_mask[b * Q + q] == 0) continue;
        for (int idx = tid; idx < 1024; idx += 512) {
            if (s_grid_valid[idx]) {
                int ss = s_top_s[idx >> 5];
                int ee = s_top_e[idx & 31];
                s_sort_val[idx] = start_sc[(b * Q + q) * Lb + ss] + end_sc[(b * Q + q) * Lb + ee] + s_grid_pdot[idx];
            } else {
                s_sort_val[idx] = -1e30f;
            }
            s_sort_key[idx] = idx;
        }
        __syncthreads();
        bitonic_sort_1024_desc(s_sort_val, s_sort_key, tid);
        if (tid < 8) {
            int g_idx = s_sort_key[tid];
            if (s_grid_valid[g_idx]) {
                float pr = 5000.0f + (float)(8 - tid);
                // atomicMax or simple compare since all 8 indices g_idx are distinct!
                if (pr > s_eff_prio[g_idx]) s_eff_prio[g_idx] = pr;
            }
        }
        __syncthreads();
    }

    // 5. Final parallel bitonic sort of s_eff_prio -> exact top 192 candidates
    for (int idx = tid; idx < 1024; idx += 512) {
        s_sort_val[idx] = s_eff_prio[idx];
        s_sort_key[idx] = idx;
    }
    __syncthreads();
    bitonic_sort_1024_desc(s_sort_val, s_sort_key, tid);

    if (tid < 192) {
        int g_idx = s_sort_key[tid];
        if (s_grid_valid[g_idx]) {
            cand_s[b * 192 + tid]     = s_top_s[g_idx >> 5];
            cand_e[b * 192 + tid]     = s_top_e[g_idx & 31];
            cand_valid[b * 192 + tid] = 1;
            cand_prior[b * 192 + tid] = s_grid_pdot[g_idx];
        } else {
            cand_s[b * 192 + tid]     = 0;
            cand_e[b * 192 + tid]     = 0;
            cand_valid[b * 192 + tid] = 0;
            cand_prior[b * 192 + tid] = 0.0f;
        }
    }
}

// Compute val_prefix[B, W+1, 64] = cumsum(word_mask ? val_c[B, W, 64] : 0) -> grid=(64, B), block=1
extern "C" __global__ void k_bh_val_prefix(
    const float* __restrict__ val_c,     // [B, W, 64]
    const int*   __restrict__ word_mask, // [B, W]
    float*       __restrict__ val_pref,  // [B, W+1, 64]
    int B, int W
) {
    int d = blockIdx.x * blockDim.x + threadIdx.x;
    int b = blockIdx.y;
    if (b >= B || d >= 64) return;
    int Lb = W + 1;
    float acc = 0.0f;
    val_pref[(b * Lb + 0) * 64 + d] = 0.0f;
    for (int l = 0; l < W; ++l) {
        if (word_mask[b * W + l] != 0) acc += val_c[(b * W + l) * 64 + d];
        val_pref[(b * Lb + l + 1) * 64 + d] = acc;
    }
}

// Build cand_raw_rep[B, 192, 128] = f_start + f_end + f_len + f_prior + f_content,
// BEFORE candidate_norm (run k_ln_f32 afterward!).
// grid = (192, B), block = 128 threads
extern "C" __global__ void k_bh_cand_features(
    const float* __restrict__ sc_s,      // [B, W+1, 128]
    const float* __restrict__ sc_e,      // [B, W+1, 128]
    const float* __restrict__ val_pref,  // [B, W+1, 64]
    const float* __restrict__ len_w,     // [128, 3]
    const float* __restrict__ len_b,     // [128]
    const float* __restrict__ pri_w,     // [128, 1]
    const float* __restrict__ pri_b,     // [128]
    const float* __restrict__ cln_w,     // [64]
    const float* __restrict__ cln_b,     // [64]
    const float* __restrict__ cp_w,      // [128, 64]
    const float* __restrict__ cp_b,      // [128]
    const int*   __restrict__ cand_s,    // [B, 192]
    const int*   __restrict__ cand_e,    // [B, 192]
    const u8*    __restrict__ cand_valid,// [B, 192]
    const float* __restrict__ cand_prior,// [B, 192]
    const int*   __restrict__ num_words, // [B]
    float*       __restrict__ out_cand,  // [B, 192, 128]
    int B, int W
) {
    int c = blockIdx.x;
    int b = blockIdx.y;
    int d = threadIdx.x; // 0..127
    if (b >= B || c >= 192 || d >= 128) return;

    int Lb = W + 1;
    int ss = cand_s[b * 192 + c];
    int ee = cand_e[b * 192 + c];
    if (ss < 0) ss = 0; else if (ss > W) ss = W;
    if (ee < 0) ee = 0; else if (ee > W) ee = W;

    int span_i = ee - ss; if (span_i < 1) span_i = 1;
    float span_f = (float)span_i;
    int nw = num_words[b]; if (nw < 1) nw = 1;

    float lf0 = log1pf(span_f);
    float lf1 = span_f / (float)nw;
    float lf2 = rsqrtf(span_f);

    float f_s = sc_s[(b * Lb + ss) * 128 + d];
    float f_e = sc_e[(b * Lb + ee) * 128 + d];
    float f_l = len_w[d * 3 + 0] * lf0 + len_w[d * 3 + 1] * lf1 + len_w[d * 3 + 2] * lf2 + len_b[d];
    float f_p = pri_w[d] * cand_prior[b * 192 + c] + pri_b[d];

    __shared__ float s_mc[64];
    __shared__ float s_red[2];
    if (d < 64) {
        s_mc[d] = (val_pref[(b * Lb + ee) * 64 + d] - val_pref[(b * Lb + ss) * 64 + d]) / span_f;
    }
    __syncthreads();

    if (d < 64) {
        float mv = warp_sum(s_mc[d]);
        if ((d & 31) == 0) s_red[d >> 5] = mv;
    }
    __syncthreads();
    if (d < 64) {
        float mean = (s_red[0] + s_red[1]) / 64.0f;
        float dv = s_mc[d] - mean;
        s_mc[d] = dv;
    }
    __syncthreads();
    if (d < 64) {
        float dv = s_mc[d];
        float sv = warp_sum(dv * dv);
        if ((d & 31) == 0) s_red[d >> 5] = sv;
    }
    __syncthreads();
    if (d < 64) {
        float var = (s_red[0] + s_red[1]) / 64.0f;
        s_mc[d] = s_mc[d] * rsqrtf(var + 1e-5f) * cln_w[d] + cln_b[d];
    }
    __syncthreads();

    float f_c = cp_b[d];
    #pragma unroll 8
    for (int i = 0; i < 64; ++i) f_c += cp_w[d * 64 + i] * s_mc[i];

    out_cand[(b * 192 + c) * 128 + d] = f_s + f_e + f_l + f_p + f_c;
}

// Final FiLM + endpoint/inside scorer: grid = (192, B), block = 128 threads (1 warp per 2? No: 128 handles d=0..127 and loops over q!)
extern "C" __global__ void k_bh_final_score(
    const float* __restrict__ cand_rep,   // [B, 192, 128] (post candidate_norm!)
    const float* __restrict__ q_rep,      // [B, Q, 128]
    const float* __restrict__ film_params,// [B, Q, 256] (gamma=0..127, beta=128..255)
    const float* __restrict__ fo0_w,      // [64, 128]
    const float* __restrict__ fo0_b,      // [64]
    const float* __restrict__ fo3_w,      // [1, 64]
    const float* __restrict__ fo3_b,      // [1]
    const float* __restrict__ start_sc,   // [B, Q, W+1]
    const float* __restrict__ end_sc,     // [B, Q, W+1]
    const float* __restrict__ inside_pref,// [B, Q, W+1]
    const float* __restrict__ inside_mean,// [B, Q]
    const int*   __restrict__ cand_s,     // [B, 192]
    const int*   __restrict__ cand_e,     // [B, 192]
    const u8*    __restrict__ cand_valid, // [B, 192]
    const int*   __restrict__ query_mask, // [B, Q]
    float*       __restrict__ pair_logits,// [B, Q, 192]
    int B, int W, int Q
) {
    int c = blockIdx.x;
    int b = blockIdx.y;
    int d = threadIdx.x; // 0..127
    if (b >= B || c >= 192 || d >= 128) return;

    bool cv = (cand_valid[b * 192 + c] != 0);
    int ss = cand_s[b * 192 + c];
    int ee = cand_e[b * 192 + c];
    if (ss < 0) ss = 0; else if (ss > W) ss = W;
    if (ee < 0) ee = 0; else if (ee > W) ee = W;
    int span = ee - ss; if (span < 1) span = 1;
    float inv_sqrt_span = rsqrtf((float)span);
    int Lb = W + 1;

    float cr = cv ? cand_rep[(b * 192 + c) * 128 + d] : 0.0f;

    __shared__ float s_mod[128];
    __shared__ float s_red[4];
    __shared__ float s_h64[64];

    const float inv_sqrt_128 = 1.0f / 11.313708305358887f;

    for (int q = 0; q < Q; ++q) {
        if (!cv || query_mask[b * Q + q] == 0) {
            if (d == 0) pair_logits[(b * Q + q) * 192 + c] = -10000.0f;
            continue;
        }
        float qr = q_rep[(b * Q + q) * 128 + d];
        float dw = warp_sum(cr * qr);
        if ((d & 31) == 0) s_red[d >> 5] = dw;

        float gamma = film_params[(b * Q + q) * 256 + d];
        float beta  = film_params[(b * Q + q) * 256 + 128 + d];
        s_mod[d] = cr * (1.0f + gamma) + beta;
        __syncthreads();

        float dot_cq = (s_red[0] + s_red[1] + s_red[2] + s_red[3]) * inv_sqrt_128;

        if (d < 64) {
            float z = fo0_b[d];
            #pragma unroll 8
            for (int i = 0; i < 128; ++i) z += fo0_w[d * 128 + i] * s_mod[i];
            float gelu = 0.5f * z * (1.0f + erff(z * 0.7071067811865475f));
            s_h64[d] = gelu * fo3_w[d];
        }
        __syncthreads();

        if (d < 64) {
            float sw = warp_sum(s_h64[d]);
            if ((d & 31) == 0) s_red[d >> 5] = sw;
        }
        __syncthreads();

        if (d == 0) {
            float mlp = s_red[0] + s_red[1] + fo3_b[0];
            float s_t = start_sc[(b * Q + q) * Lb + ss];
            float e_t = end_sc[(b * Q + q) * Lb + ee];
            float in_s = inside_pref[(b * Q + q) * Lb + ee] - inside_pref[(b * Q + q) * Lb + ss]
                       + inside_mean[b * Q + q] * (float)(ee - ss);
            float i_t = in_s * inv_sqrt_span;
            pair_logits[(b * Q + q) * 192 + c] = dot_cq + mlp + s_t + e_t + i_t;
        }
        __syncthreads();
    }
}

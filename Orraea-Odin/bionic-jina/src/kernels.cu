// Standalone CUDA C++ kernels for Orraea-Odin/bionic-jina compiled to PTX 8.7 (sm_86) via CUDA 12.8 NVRTC.
// Zero cuBLAS, zero cuBLASLt, zero cudart, zero ORT.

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

__device__ __forceinline__ float warp_sum(float v) {
    v += __shfl_xor_sync(0xffffffffu, v, 16);
    v += __shfl_xor_sync(0xffffffffu, v, 8);
    v += __shfl_xor_sync(0xffffffffu, v, 4);
    v += __shfl_xor_sync(0xffffffffu, v, 2);
    v += __shfl_xor_sync(0xffffffffu, v, 1);
    return v;
}

__device__ __forceinline__ void mma16816(float* c, u32 a0, u32 a1, u32 a2, u32 a3, u32 b0, u32 b1) {
    asm volatile(
        "mma.sync.aligned.m16n8k16.row.col.f32.f16.f16.f32 "
        "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};\n"
        : "+f"(c[0]), "+f"(c[1]), "+f"(c[2]), "+f"(c[3])
        : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0), "r"(b1)
    );
}

// ── 1. Host-Pinned Async Embed + RMSNorm + Fused 3x FWHT-256 (F16 & Q8_Row) ───────────────

__device__ __forceinline__ void rmsnorm_fwht768_body(
    int tid,
    float f0, float f1, float f2,
    const u16* __restrict__ norm_weight,
    const float* __restrict__ signs_768,
    u16* __restrict__ residual_row,
    u16* __restrict__ normed_rot_row,
    float eps
) {
    int c0 = tid;
    int c1 = tid + 256;
    int c2 = tid + 512;

    float sq = warp_sum(f0 * f0 + f1 * f1 + f2 * f2);

    __shared__ float warp_sums[8];
    __shared__ float smem[768];
    int wid  = tid >> 5;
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
            float a0 = smem[i0],       b0 = smem[i1];
            float a1 = smem[256 + i0], b1 = smem[256 + i1];
            float a2 = smem[512 + i0], b2 = smem[512 + i1];
            smem[i0]       = a0 + b0; smem[i1]       = a0 - b0;
            smem[256 + i0] = a1 + b1; smem[256 + i1] = a1 - b1;
            smem[512 + i0] = a2 + b2; smem[512 + i1] = a2 - b2;
        }
        __syncthreads();
    }

    const float inv16 = 0.0625f;
    normed_rot_row[c0] = f2h(smem[c0] * inv16);
    normed_rot_row[c1] = f2h(smem[c1] * inv16);
    normed_rot_row[c2] = f2h(smem[c2] * inv16);
    (void)residual_row;
}

extern "C" __global__ void k_embed_rmsnorm_fwht_f16(
    const u16*   __restrict__ residual_in_out, // [T, 768] already H2D copied from pinned staging
    const u16*   __restrict__ norm_weight,     // [768] f16
    const float* __restrict__ signs_768,       // [768] f32
    u16*         __restrict__ normed_rot_out,  // [T, 768] f16
    int total_tokens,
    float eps
) {
    int t = blockIdx.x;
    if (t >= total_tokens) return;
    int tid = threadIdx.x;
    long long base = (long long)t * 768LL;
    const u16* rr = residual_in_out + base;
    float f0 = h2f(rr[tid]);
    float f1 = h2f(rr[tid + 256]);
    float f2 = h2f(rr[tid + 512]);
    rmsnorm_fwht768_body(tid, f0, f1, f2, norm_weight, signs_768, 0, normed_rot_out + base, eps);
}

extern "C" __global__ void k_embed_rmsnorm_fwht_q8(
    const signed char* __restrict__ emb_q8,      // [T, 768] i8
    const u16*         __restrict__ emb_scales,  // [T] f16
    const u16*         __restrict__ norm_weight, // [768] f16
    const float*       __restrict__ signs_768,   // [768] f32
    u16*               __restrict__ residual_out,// [T, 768] f16
    u16*               __restrict__ normed_rot_out, // [T, 768] f16
    int total_tokens,
    float eps
) {
    int t = blockIdx.x;
    if (t >= total_tokens) return;
    int tid = threadIdx.x;
    long long base = (long long)t * 768LL;
    const signed char* qr = emb_q8 + base;
    float sc = h2f(emb_scales[t]);

    u16 r0 = f2h((float)qr[tid]       * sc);
    u16 r1 = f2h((float)qr[tid + 256] * sc);
    u16 r2 = f2h((float)qr[tid + 512] * sc);

    u16* res = residual_out + base;
    res[tid]       = r0;
    res[tid + 256] = r1;
    res[tid + 512] = r2;

    rmsnorm_fwht768_body(tid, h2f(r0), h2f(r1), h2f(r2), norm_weight, signs_768, res, normed_rot_out + base, eps);
}

// ── 2. Skip-Residual + RMSNorm + Fused 3x FWHT-256 ────────────────────────────────────────

extern "C" __global__ void k_skip_rmsnorm_fwht(
    u16*         __restrict__ residual,       // [T, 768]
    const u16*   __restrict__ delta,          // [T, 768]
    const u16*   __restrict__ weight,         // [768]
    const float* __restrict__ signs_768,      // [768]
    u16*         __restrict__ normed_rot_out, // [T, 768]
    int total_tokens,
    float eps
) {
    int t = blockIdx.x;
    if (t >= total_tokens) return;
    int tid = threadIdx.x;
    long long base = (long long)t * 768LL;
    int c0 = tid, c1 = tid + 256, c2 = tid + 512;

    u16 r0 = f2h(h2f(residual[base + c0]) + h2f(delta[base + c0]));
    u16 r1 = f2h(h2f(residual[base + c1]) + h2f(delta[base + c1]));
    u16 r2 = f2h(h2f(residual[base + c2]) + h2f(delta[base + c2]));
    residual[base + c0] = r0;
    residual[base + c1] = r1;
    residual[base + c2] = r2;

    rmsnorm_fwht768_body(tid, h2f(r0), h2f(r1), h2f(r2), weight, signs_768, residual + base, normed_rot_out + base, eps);
}

// ── 3. Standalone 256-pt Signed FWHT (post-attention -> O_proj input) ──────────────────────

extern "C" __global__ void k_fwht_256_inplace(
    const u16*   __restrict__ x_in,
    const float* __restrict__ signs,
    u16*         __restrict__ x_out,
    int dim
) {
    int t = blockIdx.x;
    int chunk = blockIdx.y;
    int tid = threadIdx.x; // 0..127
    int base = chunk * 256;
    long long row_off = (long long)t * dim + base;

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
    const float inv16 = 0.0625f;
    x_out[row_off + i0] = f2h(smem[i0] * inv16);
    x_out[row_off + i1] = f2h(smem[i1] * inv16);
}

// ── 4. Fused SwiGLU + 12x Signed FWHT-256 -> mlp_mid_rot ─────────────────────────────────
// Grid: (total_tokens, 12), Block: 128 threads. Each thread holds tid and tid+128 inside a 256-dim chunk.

extern "C" __global__ void k_fused_swiglu_fwht(
    const u16*   __restrict__ gate_up,     // [T, 6144]
    const float* __restrict__ signs_3072,  // [3072]
    u16*         __restrict__ mlp_mid_rot, // [T, 3072]
    int total_tokens
) {
    int t = blockIdx.x;
    if (t >= total_tokens) return;
    int chunk = blockIdx.y; // 0..11
    int tid = threadIdx.x;  // 0..127
    int base = chunk * 256;
    long long gu_base = (long long)t * 6144LL;

    int j0 = base + tid;
    int j1 = base + tid + 128;

    float g0 = h2f(gate_up[gu_base + j0]);
    float u0 = h2f(gate_up[gu_base + 3072 + j0]);
    float v0 = (g0 / (1.0f + expf(-g0))) * u0;

    float g1 = h2f(gate_up[gu_base + j1]);
    float u1 = h2f(gate_up[gu_base + 3072 + j1]);
    float v1 = (g1 / (1.0f + expf(-g1))) * u1;

    __shared__ float smem[256];
    smem[tid]       = v0 * signs_3072[j0];
    smem[tid + 128] = v1 * signs_3072[j1];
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

    const float inv16 = 0.0625f;
    long long out_base = (long long)t * 3072LL;
    mlp_mid_rot[out_base + j0] = f2h(smem[tid]       * inv16);
    mlp_mid_rot[out_base + j1] = f2h(smem[tid + 128] * inv16);
}

// ── 5. G5 Tensor Crystal Fragment-Native Q4 MMA Kernels (sm: WM=1,NT=1; lg: WM=2,NT=2) ─────

#define MMA_Q4_KERNEL(FN_NAME, WM, NT) \
extern "C" __global__ void __launch_bounds__(128) FN_NAME( \
    const u32* __restrict__ w, \
    const u16* __restrict__ sc, \
    const u16* __restrict__ cbh, \
    const u16* __restrict__ x, \
    u16*       __restrict__ y, \
    int M, int N, int K \
) { \
    const int TM = 16 * (WM); \
    const int XS = 264; \
    __shared__ __align__(16) u16 xt[TM * XS]; \
    __shared__ u32 lut[256]; \
    const int tid = threadIdx.x, lane = tid & 31, warp = tid >> 5; \
    const int gid = lane >> 2, tq = lane & 3; \
    const int m0 = blockIdx.y * TM; \
    const int ntiles = N >> 3; \
    const int nt0 = blockIdx.x * ((NT) * 4) + warp * (NT); \
    const int ng = K >> 8; \
    for (int u = tid; u < 256; u += 128) { \
        lut[u] = (u32)cbh[u & 15] | ((u32)cbh[u >> 4] << 16); \
    } \
    float acc[WM][NT][4]; \
    for (int a = 0; a < (WM); ++a) \
        for (int b = 0; b < (NT); ++b) \
            for (int c = 0; c < 4; ++c) acc[a][b][c] = 0.0f; \
    for (int g = 0; g < ng; ++g) { \
        __syncthreads(); \
        for (int idx = tid; idx < TM * 128; idx += 128) { \
            int r = idx >> 7, c = idx & 127; \
            int gr = m0 + r; \
            u32 v = 0; \
            if (gr < M) v = *(const u32*)(x + (size_t)gr * K + g * 256 + c * 2); \
            *(u32*)(xt + r * XS + c * 2) = v; \
        } \
        __syncthreads(); \
        float accg[WM][NT][4]; \
        for (int a = 0; a < (WM); ++a) \
            for (int b = 0; b < (NT); ++b) \
                for (int c = 0; c < 4; ++c) accg[a][b][c] = 0.0f; \
        u32 wr[NT][8]; \
        for (int nt = 0; nt < (NT); ++nt) { \
            int ntc = min(nt0 + nt, ntiles - 1); \
            const u32* p = w + (((size_t)g * ntiles + ntc) * 32 + lane) * 8; \
            for (int i = 0; i < 8; ++i) wr[nt][i] = __ldg(p + i); \
        } \
        for (int ks = 0; ks < 16; ++ks) { \
            u32 a[WM][4]; \
            int col = ks * 16 + tq * 2; \
            for (int wm = 0; wm < (WM); ++wm) { \
                int r0 = wm * 16 + gid; \
                a[wm][0] = *(const u32*)(xt + r0 * XS + col); \
                a[wm][1] = *(const u32*)(xt + (r0 + 8) * XS + col); \
                a[wm][2] = *(const u32*)(xt + r0 * XS + col + 8); \
                a[wm][3] = *(const u32*)(xt + (r0 + 8) * XS + col + 8); \
            } \
            for (int nt = 0; nt < (NT); ++nt) { \
                u32 word = wr[nt][ks >> 1]; \
                u32 byte0 = (word >> (8 * ((ks & 1) * 2))) & 255u; \
                u32 byte1 = (word >> (8 * ((ks & 1) * 2 + 1))) & 255u; \
                u32 b0 = lut[byte0], b1 = lut[byte1]; \
                for (int wm = 0; wm < (WM); ++wm) { \
                    mma16816(accg[wm][nt], a[wm][0], a[wm][1], a[wm][2], a[wm][3], b0, b1); \
                } \
            } \
        } \
        for (int nt = 0; nt < (NT); ++nt) { \
            int ntc = min(nt0 + nt, ntiles - 1); \
            u32 sraw = *(const u32*)(sc + (size_t)g * N + ntc * 8 + 2 * tq); \
            float sA = h2f((u16)(sraw & 0xffffu)), sB = h2f((u16)(sraw >> 16)); \
            for (int wm = 0; wm < (WM); ++wm) { \
                acc[wm][nt][0] += sA * accg[wm][nt][0]; \
                acc[wm][nt][1] += sB * accg[wm][nt][1]; \
                acc[wm][nt][2] += sA * accg[wm][nt][2]; \
                acc[wm][nt][3] += sB * accg[wm][nt][3]; \
            } \
        } \
    } \
    for (int nt = 0; nt < (NT); ++nt) { \
        if (nt0 + nt >= ntiles) continue; \
        int n_c = (nt0 + nt) * 8 + 2 * tq; \
        for (int wm = 0; wm < (WM); ++wm) { \
            int r0 = m0 + wm * 16 + gid, r1 = r0 + 8; \
            if (r0 < M) *(u32*)(y + (size_t)r0 * N + n_c) = (u32)f2h(acc[wm][nt][0]) | ((u32)f2h(acc[wm][nt][1]) << 16); \
            if (r1 < M) *(u32*)(y + (size_t)r1 * N + n_c) = (u32)f2h(acc[wm][nt][2]) | ((u32)f2h(acc[wm][nt][3]) << 16); \
        } \
    } \
}

MMA_Q4_KERNEL(k_gemm_c6b_q4_mma_sm, 1, 1)
MMA_Q4_KERNEL(k_gemm_c6b_q4_mma_lg, 2, 2)

// ── 6. Non-interleaved RoPE on Q/K slices of qkv[T, 2304] ────────────────────────────────

extern "C" __global__ void k_rope_qk_inplace(
    u16*       __restrict__ qkv,
    const int* __restrict__ pos_ids,
    const u16* __restrict__ cos_cache,
    const u16* __restrict__ sin_cache,
    int total_tokens
) {
    int t = blockIdx.x;
    int h = blockIdx.y;
    if (t >= total_tokens) return;
    int tid = threadIdx.x;
    int is_k = tid >> 5;
    int i = tid & 31;
    int pos = pos_ids[t];
    if (pos < 0) pos = 0;
    float c = h2f(cos_cache[(long long)pos * 32LL + i]);
    float s = h2f(sin_cache[(long long)pos * 32LL + i]);
    long long base = (long long)t * 2304LL + (long long)(is_k * 768 + h * 64);
    float x0 = h2f(qkv[base + i]);
    float x1 = h2f(qkv[base + 32 + i]);
    qkv[base + i]      = f2h(x0 * c - x1 * s);
    qkv[base + 32 + i] = f2h(x0 * s + x1 * c);
}

// ── 7. Shared-Memory Tiled Varlen FlashAttention-2 ────────────────────────────────────────
// Grid: (ceil(total_tokens / 16), 12), Block: 256 threads (8 warps = 8 queries per pass, 2 passes = 16 queries/CTA).
// Cooperatively tiles K[32][64] and V[32][64] into SMEM (~8 KiB) for 16x KV global read reduction!

extern "C" __global__ void __launch_bounds__(256) k_varlen_flash_attn_v2(
    const u16* __restrict__ qkv,
    const int* __restrict__ seq_of_tok,
    const int* __restrict__ cu_seqlens,
    u16*       __restrict__ attn_out,
    int total_tokens,
    float scale
) {
    const int h = blockIdx.y;
    if (h >= 12) return;
    const int q_block_base = blockIdx.x * 16;
    const int tid = threadIdx.x;   // 0..255
    const int wid = tid >> 5;      // 0..7
    const int lane = tid & 31;     // 0..31

    const int qt0 = q_block_base + wid;
    const int qt1 = q_block_base + wid + 8;

    int s0 = (qt0 < total_tokens) ? seq_of_tok[qt0] : -1;
    int s1 = (qt1 < total_tokens) ? seq_of_tok[qt1] : -1;
    int s0_start = (s0 >= 0) ? cu_seqlens[s0] : 0;
    int s0_end   = (s0 >= 0) ? cu_seqlens[s0 + 1] : 0;
    int s1_start = (s1 >= 0) ? cu_seqlens[s1] : 0;
    int s1_end   = (s1 >= 0) ? cu_seqlens[s1 + 1] : 0;

    // Reduce block-wide min/max key token range over all 8 warps cleanly
    __shared__ int b_min, b_max;
    if (tid == 0) {
        b_min = 0x3fffffff;
        b_max = 0;
    }
    __syncthreads();
    if (lane == 0) {
        if (s0 >= 0) {
            atomicMin(&b_min, s0_start);
            atomicMax(&b_max, s0_end);
        }
        if (s1 >= 0) {
            atomicMin(&b_min, s1_start);
            atomicMax(&b_max, s1_end);
        }
    }
    __syncthreads();

    int k_lo = b_min;
    int k_hi = b_max;
    if (k_lo >= k_hi) return;

    const int d0 = lane;
    const int d1 = lane + 32;
    float q0_a = 0.0f, q1_a = 0.0f, q0_b = 0.0f, q1_b = 0.0f;
    if (s0 >= 0) {
        long long qb = (long long)qt0 * 2304LL + (long long)(h * 64);
        q0_a = h2f(qkv[qb + d0]) * scale;
        q1_a = h2f(qkv[qb + d1]) * scale;
    }
    if (s1 >= 0) {
        long long qb = (long long)qt1 * 2304LL + (long long)(h * 64);
        q0_b = h2f(qkv[qb + d0]) * scale;
        q1_b = h2f(qkv[qb + d1]) * scale;
    }

    float m_a = -1e30f, l_a = 0.0f, acc0_a = 0.0f, acc1_a = 0.0f;
    float m_b = -1e30f, l_b = 0.0f, acc0_b = 0.0f, acc1_b = 0.0f;

    __shared__ u16 K_tile[32][64];
    __shared__ u16 V_tile[32][64];
    const long long h_kv = (long long)(h * 64);

    for (int kt_base = k_lo; kt_base < k_hi; kt_base += 32) {
        // 256 threads load 32x64 K and 32x64 V (each thread loads 8 elements -> 256*8 = 2048)
        int tile_rows = min(32, k_hi - kt_base);
        for (int idx = tid; idx < tile_rows * 64; idx += 256) {
            int kr = idx >> 6;
            int kc = idx & 63;
            long long tok = (long long)(kt_base + kr);
            K_tile[kr][kc] = qkv[tok * 2304LL + 768LL  + h_kv + kc];
            V_tile[kr][kc] = qkv[tok * 2304LL + 1536LL + h_kv + kc];
        }
        __syncthreads();

        for (int kr = 0; kr < tile_rows; ++kr) {
            int k_tok = kt_base + kr;
            float k0 = h2f(K_tile[kr][d0]);
            float k1 = h2f(K_tile[kr][d1]);
            float v0 = h2f(V_tile[kr][d0]);
            float v1 = h2f(V_tile[kr][d1]);

            if (s0 >= 0) {
                float sc0 = warp_sum(q0_a * k0 + q1_a * k1);
                if (k_tok >= s0_start && k_tok < s0_end) {
                    float m_new = fmaxf(m_a, sc0);
                    float eo = expf(m_a - m_new);
                    float ep = expf(sc0 - m_new);
                    l_a = l_a * eo + ep;
                    acc0_a = acc0_a * eo + ep * v0;
                    acc1_a = acc1_a * eo + ep * v1;
                    m_a = m_new;
                }
            }
            if (s1 >= 0) {
                float sc1 = warp_sum(q0_b * k0 + q1_b * k1);
                if (k_tok >= s1_start && k_tok < s1_end) {
                    float m_new = fmaxf(m_b, sc1);
                    float eo = expf(m_b - m_new);
                    float ep = expf(sc1 - m_new);
                    l_b = l_b * eo + ep;
                    acc0_b = acc0_b * eo + ep * v0;
                    acc1_b = acc1_b * eo + ep * v1;
                    m_b = m_new;
                }
            }
        }
        __syncthreads();
    }

    if (s0 >= 0) {
        float inv_la = (l_a > 0.0f) ? (1.0f / l_a) : 0.0f;
        long long ob = (long long)qt0 * 768LL + (long long)(h * 64);
        attn_out[ob + d0] = f2h(acc0_a * inv_la);
        attn_out[ob + d1] = f2h(acc1_a * inv_la);
    }
    if (s1 >= 0) {
        float inv_lb = (l_b > 0.0f) ? (1.0f / l_b) : 0.0f;
        long long ob = (long long)qt1 * 768LL + (long long)(h * 64);
        attn_out[ob + d0] = f2h(acc0_b * inv_lb);
        attn_out[ob + d1] = f2h(acc1_b * inv_lb);
    }
}

// ── 8. Final Last-Token Pool + MRL + Unit-L2Norm + Fused bionic-quant TQ4/BQ1 Epilogue ────

__constant__ float BQ_THRESHOLDS[15] = {
    -0.086614369906f, -0.066504332744f, -0.051840132872f,
    -0.039650743029f, -0.028837853266f, -0.018841094378f,
    -0.009312828582f,  0.0f,
     0.009312828582f,  0.018841094378f,  0.028837853266f,
     0.039650743029f,  0.051840132872f,  0.066504332744f,
     0.086614369906f,
};

extern "C" __global__ void k_final_pool_mrl_l2norm(
    const u16* __restrict__ residual,
    const u16* __restrict__ delta,
    const u16* __restrict__ weight,
    const int* __restrict__ cu_seqlens,
    float*     __restrict__ out_f32,
    int batch_len,
    int target_dim,
    float eps
) {
    int b = blockIdx.x;
    if (b >= batch_len) return;
    int tid = threadIdx.x;
    int last_tok = cu_seqlens[b + 1] - 1;
    long long base = (long long)last_tok * 768LL;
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

    long long o_base = (long long)b * target_dim;
    if (c0 < target_dim) out_f32[o_base + c0] = v0 * inv_l2;
    if (c1 < target_dim) out_f32[o_base + c1] = v1 * inv_l2;
    if (c2 < target_dim) out_f32[o_base + c2] = v2 * inv_l2;
}

// Fused exact-768 Pool + MRL + L2Norm + bionic-quant (space_id-seeded H*D FWHT-256 + Lloyd-Max TQ4 + BQ1)
// Grid: (batch_len), Block: 256 threads.
extern "C" __global__ void k_final_pool_mrl_and_tq4(
    const u16*   __restrict__ residual,
    const u16*   __restrict__ delta,
    const u16*   __restrict__ weight,
    const int*   __restrict__ cu_seqlens,
    const float* __restrict__ bq_signs_768, // [768] +/-1.0
    float*       __restrict__ out_f32,      // [B, 768] (nullable)
    u8*          __restrict__ out_tq4,      // [B, 384] packed lo/hi nibbles
    u8*          __restrict__ out_bq1,      // [B, 96] sign plane
    int batch_len,
    float eps
) {
    int b = blockIdx.x;
    if (b >= batch_len) return;
    int tid = threadIdx.x;
    int last_tok = cu_seqlens[b + 1] - 1;
    long long base = (long long)last_tok * 768LL;
    int c0 = tid, c1 = tid + 256, c2 = tid + 512;

    float f0 = h2f(f2h(h2f(residual[base + c0]) + h2f(delta[base + c0])));
    float f1 = h2f(f2h(h2f(residual[base + c1]) + h2f(delta[base + c1])));
    float f2 = h2f(f2h(h2f(residual[base + c2]) + h2f(delta[base + c2])));

    float sq = warp_sum(f0 * f0 + f1 * f1 + f2 * f2);
    __shared__ float warp_sums[8];
    __shared__ float smem[768];
    __shared__ u8 q_codes[768];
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

    float mrl_sq = warp_sum(v0 * v0 + v1 * v1 + v2 * v2);
    if (lane == 0) warp_sums[wid] = mrl_sq;
    __syncthreads();
    if (wid == 0) {
        float tot = (lane < 8) ? warp_sums[lane] : 0.0f;
        tot = warp_sum(tot);
        if (lane == 0) warp_sums[0] = rsqrtf(fmaxf(tot, 1e-24f));
    }
    __syncthreads();
    float inv_l2 = warp_sums[0];

    float u0 = v0 * inv_l2;
    float u1 = v1 * inv_l2;
    float u2 = v2 * inv_l2;

    if (out_f32 != 0) {
        long long o_base = (long long)b * 768LL;
        out_f32[o_base + c0] = u0;
        out_f32[o_base + c1] = u1;
        out_f32[o_base + c2] = u2;
    }

    // Apply H * D for bionic-quant space_id signs
    smem[c0] = u0 * bq_signs_768[c0];
    smem[c1] = u1 * bq_signs_768[c1];
    smem[c2] = u2 * bq_signs_768[c2];
    __syncthreads();

    for (int h = 1; h < 256; h <<= 1) {
        if (tid < 128) {
            int grp = tid / h;
            int off = tid - grp * h;
            int i0 = grp * (2 * h) + off;
            int i1 = i0 + h;
            float a0 = smem[i0],       b0 = smem[i1];
            float a1 = smem[256 + i0], b1 = smem[256 + i1];
            float a2 = smem[512 + i0], b2 = smem[512 + i1];
            smem[i0]       = a0 + b0; smem[i1]       = a0 - b0;
            smem[256 + i0] = a1 + b1; smem[256 + i1] = a1 - b1;
            smem[512 + i0] = a2 + b2; smem[512 + i1] = a2 - b2;
        }
        __syncthreads();
    }

    const float inv16 = 0.0625f;
    float r0 = smem[c0] * inv16;
    float r1 = smem[c1] * inv16;
    float r2 = smem[c2] * inv16;

    int code0 = 0, code1 = 0, code2 = 0;
    for (int ti = 0; ti < 15; ++ti) {
        float th = BQ_THRESHOLDS[ti];
        code0 += (r0 >= th) ? 1 : 0;
        code1 += (r1 >= th) ? 1 : 0;
        code2 += (r2 >= th) ? 1 : 0;
    }
    q_codes[c0] = (u8)code0;
    q_codes[c1] = (u8)code1;
    q_codes[c2] = (u8)code2;
    __syncthreads();

    // Threads 0..255 pack 384 bytes (tid < 128: pairs 0..127, 128..255, 256..383)
    if (tid < 128) {
        long long t_off = (long long)b * 384LL;
        int p0 = tid;
        int p1 = tid + 128;
        int p2 = tid + 256;
        out_tq4[t_off + p0] = (u8)(q_codes[p0 * 2] | (q_codes[p0 * 2 + 1] << 4));
        out_tq4[t_off + p1] = (u8)(q_codes[p1 * 2] | (q_codes[p1 * 2 + 1] << 4));
        out_tq4[t_off + p2] = (u8)(q_codes[p2 * 2] | (q_codes[p2 * 2 + 1] << 4));
    }

    // Threads 0..95 pack 96 BQ1 bytes (code >= 8 -> bit = 1)
    if (tid < 96 && out_bq1 != 0) {
        u8 mask = 0;
        int d_base = tid * 8;
        for (int bi = 0; bi < 8; ++bi) {
            if (q_codes[d_base + bi] >= 8) mask |= (u8)(1u << bi);
        }
        out_bq1[(long long)b * 96LL + tid] = mask;
    }
}

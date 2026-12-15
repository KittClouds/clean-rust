use std::collections::HashMap;
use std::env;
use std::ffi::{c_char, c_int, c_uint, c_void, CStr, CString};
use std::fs;
use std::path::{Path, PathBuf};
use std::ptr;
use std::sync::{Arc, Mutex, OnceLock};

use half::f16;
use libloading::Library;
use tokenizers::Encoding;

use crate::{OrtTextEmbedError, TextEmbeddingProfile};

const HIDDEN_SIZE: usize = 768;
const INTERMEDIATE_SIZE: usize = 3072;
const NUM_HEADS: usize = 12;
const HALF_HEAD_DIM: usize = 32;
const NUM_LAYERS: usize = 12;
const RMS_EPS: f32 = 1e-5;
const ATTN_SCALE: f32 = 0.125;
const DEFAULT_WORKSPACE_TOKENS: usize = 8192;
const CUDA_GRAPH_MAX_TOKENS: usize = 1024;
const CUDA_GRAPH_MAX_BATCH: usize = 32;

const CUDA_MEMCPY_HOST_TO_DEVICE: c_int = 1;
const CUDA_MEMCPY_DEVICE_TO_HOST: c_int = 2;
const CUDA_STREAM_NON_BLOCKING: c_uint = 1;
const CUDA_STREAM_CAPTURE_MODE_GLOBAL: c_int = 0;
const CUDA_R_16F: c_int = 2;
const CUBLAS_OP_N: c_int = 0;
const CUBLAS_COMPUTE_32F: c_int = 68;
const CUBLAS_GEMM_DEFAULT_TENSOR_OP: c_int = 99;
const CU_DEVICE_ATTRIBUTE_COMPUTE_CAPABILITY_MAJOR: c_int = 75;
const CU_DEVICE_ATTRIBUTE_COMPUTE_CAPABILITY_MINOR: c_int = 76;

const KERNEL_SOURCE: &str = r#"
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

// 1 block = 256 threads per token t (each thread handles 3 elements of hidden=768).
// Gathers embed_tokens[flat_ids[t]] -> residual[t], writes RMSNorm -> normed[t].
extern "C" __global__ void embed_rmsnorm(
    const int* __restrict__ flat_ids,
    const unsigned short* __restrict__ embed_table,
    const unsigned short* __restrict__ norm_weight,
    unsigned short* __restrict__ residual_out,
    unsigned short* __restrict__ normed_out,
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
    float sq = f0 * f0 + f1 * f1 + f2 * f2;
    sq = warp_sum(sq);

    __shared__ float warp_sums[8];
    int warp_id = tid >> 5;
    int lane = tid & 31;
    if (lane == 0) warp_sums[warp_id] = sq;
    __syncthreads();

    float total_sq = 0.0f;
    if (warp_id == 0) {
        total_sq = (lane < 8) ? warp_sums[lane] : 0.0f;
        total_sq = warp_sum(total_sq);
        if (lane == 0) warp_sums[0] = rsqrtf(total_sq * (1.0f / 768.0f) + eps);
    }
    __syncthreads();

    float inv = warp_sums[0];
    unsigned short* nrm_row = normed_out + ((long long)t) * 768LL;
    nrm_row[c0] = f2h(f0 * inv * h2f(norm_weight[c0]));
    nrm_row[c1] = f2h(f1 * inv * h2f(norm_weight[c1]));
    nrm_row[c2] = f2h(f2 * inv * h2f(norm_weight[c2]));
}

// Applies non-interleaved RoPE in place to Q and K slices of qkv[total_tokens, 2304].
// Grid: (total_tokens, 12), Block: 64 threads (0..31 for Q pairs, 32..63 for K pairs).
extern "C" __global__ void rope_qk_inplace(
    unsigned short* __restrict__ qkv,
    const int* __restrict__ pos_ids,
    const unsigned short* __restrict__ cos_cache,
    const unsigned short* __restrict__ sin_cache,
    int total_tokens
) {
    int t = blockIdx.x;
    int h = blockIdx.y;
    if (t >= total_tokens) return;
    int tid = threadIdx.x;
    int is_k = tid >> 5; // 0 = Q, 1 = K
    int i = tid & 31;    // 0..31 within 64-dim head
    int pos = pos_ids[t];
    float c = h2f(cos_cache[((long long)pos) * 32LL + i]);
    float s = h2f(sin_cache[((long long)pos) * 32LL + i]);
    long long base = ((long long)t) * 2304LL + (long long)(is_k * 768 + h * 64);
    float x0 = h2f(qkv[base + i]);
    float x1 = h2f(qkv[base + 32 + i]);
    qkv[base + i]      = f2h(x0 * c - x1 * s);
    qkv[base + 32 + i] = f2h(x0 * s + x1 * c);
}

// Zero-padding varlen online FlashAttention.
// Grid: (total_tokens, 3), Block: 128 threads = 4 warps (4 heads per block -> 3*4 = 12 heads).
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
    int warp_id = threadIdx.x >> 5;
    int lane = threadIdx.x & 31;
    int h = blockIdx.y * 4 + warp_id;
    if (h >= 12) return;

    int s_idx = seq_of_tok[t];
    if (s_idx < 0) return;
    int s_start = cu_seqlens[s_idx];
    int s_end = cu_seqlens[s_idx + 1];

    int d0 = lane;
    int d1 = lane + 32;
    long long q_base = ((long long)t) * 2304LL + (long long)(h * 64);
    float q0 = h2f(qkv[q_base + d0]) * scale;
    float q1 = h2f(qkv[q_base + d1]) * scale;

    float m_i = -1e30f;
    float l_i = 0.0f;
    float acc0 = 0.0f;
    float acc1 = 0.0f;

    long long head_kv_off = (long long)(h * 64);
    for (int k_tok = s_start; k_tok < s_end; ++k_tok) {
        long long k_base = ((long long)k_tok) * 2304LL + 768LL + head_kv_off;
        float k0 = h2f(qkv[k_base + d0]);
        float k1 = h2f(qkv[k_base + d1]);
        float score = q0 * k0 + q1 * k1;
        score = warp_sum(score);

        float m_new = fmaxf(m_i, score);
        float exp_old = expf(m_i - m_new);
        float exp_p = expf(score - m_new);
        l_i = l_i * exp_old + exp_p;

        long long v_base = ((long long)k_tok) * 2304LL + 1536LL + head_kv_off;
        float v0 = h2f(qkv[v_base + d0]);
        float v1 = h2f(qkv[v_base + d1]);
        acc0 = acc0 * exp_old + exp_p * v0;
        acc1 = acc1 * exp_old + exp_p * v1;
        m_i = m_new;
    }

    float inv_l = (l_i > 0.0f) ? (1.0f / l_i) : 0.0f;
    long long o_base = ((long long)t) * 768LL + (long long)(h * 64);
    attn_out[o_base + d0] = f2h(acc0 * inv_l);
    attn_out[o_base + d1] = f2h(acc1 * inv_l);
}

// Residual update + RMSNorm: residual[t] += delta[t], normed[t] = rmsnorm(residual[t]) * weight.
// Grid: (total_tokens), Block: 256 threads.
extern "C" __global__ void skip_rmsnorm(
    unsigned short* __restrict__ residual,
    const unsigned short* __restrict__ delta,
    const unsigned short* __restrict__ weight,
    unsigned short* __restrict__ normed_out,
    int total_tokens,
    float eps
) {
    int t = blockIdx.x;
    if (t >= total_tokens) return;
    int tid = threadIdx.x;
    long long base = ((long long)t) * 768LL;

    int c0 = tid;
    int c1 = tid + 256;
    int c2 = tid + 512;

    float f0 = h2f(residual[base + c0]) + h2f(delta[base + c0]);
    float f1 = h2f(residual[base + c1]) + h2f(delta[base + c1]);
    float f2 = h2f(residual[base + c2]) + h2f(delta[base + c2]);

    unsigned short r0 = f2h(f0);
    unsigned short r1 = f2h(f1);
    unsigned short r2 = f2h(f2);
    residual[base + c0] = r0;
    residual[base + c1] = r1;
    residual[base + c2] = r2;

    // Match SkipSimplifiedLayerNormalization FP16 residual + FP32 variance stash.
    f0 = h2f(r0);
    f1 = h2f(r1);
    f2 = h2f(r2);
    float sq = warp_sum(f0 * f0 + f1 * f1 + f2 * f2);

    __shared__ float warp_sums[8];
    int warp_id = tid >> 5;
    int lane = tid & 31;
    if (lane == 0) warp_sums[warp_id] = sq;
    __syncthreads();

    if (warp_id == 0) {
        float total_sq = (lane < 8) ? warp_sums[lane] : 0.0f;
        total_sq = warp_sum(total_sq);
        if (lane == 0) warp_sums[0] = rsqrtf(total_sq * (1.0f / 768.0f) + eps);
    }
    __syncthreads();

    float inv = warp_sums[0];
    normed_out[base + c0] = f2h(f0 * inv * h2f(weight[c0]));
    normed_out[base + c1] = f2h(f1 * inv * h2f(weight[c1]));
    normed_out[base + c2] = f2h(f2 * inv * h2f(weight[c2]));
}

// Fused SwiGLU on gate_up[total_tokens, 6144] -> mlp_mid[total_tokens, 3072].
// Grid: (total_tokens, 12), Block: 256 threads (12 * 256 = 3072).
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

// Final fused kernel on ONLY the B sequence last-tokens:
// residual[last] + delta[last] -> RMSNorm -> MRL truncate(target_dim) -> FP32 L2-norm -> out[B, target_dim].
// Grid: (batch_len), Block: 256 threads.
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

    int c0 = tid;
    int c1 = tid + 256;
    int c2 = tid + 512;

    float f0 = h2f(f2h(h2f(residual[base + c0]) + h2f(delta[base + c0])));
    float f1 = h2f(f2h(h2f(residual[base + c1]) + h2f(delta[base + c1])));
    float f2 = h2f(f2h(h2f(residual[base + c2]) + h2f(delta[base + c2])));

    float sq = warp_sum(f0 * f0 + f1 * f1 + f2 * f2);
    __shared__ float warp_sums[8];
    int warp_id = tid >> 5;
    int lane = tid & 31;
    if (lane == 0) warp_sums[warp_id] = sq;
    __syncthreads();

    if (warp_id == 0) {
        float total_sq = (lane < 8) ? warp_sums[lane] : 0.0f;
        total_sq = warp_sum(total_sq);
        if (lane == 0) warp_sums[0] = rsqrtf(total_sq * (1.0f / 768.0f) + eps);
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
    if (lane == 0) warp_sums[warp_id] = mrl_sq;
    __syncthreads();

    if (warp_id == 0) {
        float total = (lane < 8) ? warp_sums[lane] : 0.0f;
        total = warp_sum(total);
        if (lane == 0) warp_sums[0] = 1.0f / fmaxf(sqrtf(total), 1e-12f);
    }
    __syncthreads();

    float inv_l2 = warp_sums[0];
    float* dst = out + ((long long)b) * ((long long)target_dim);
    if (c0 < target_dim) dst[c0] = v0 * inv_l2;
    if (c1 < target_dim) dst[c1] = v1 * inv_l2;
    if (c2 < target_dim) dst[c2] = v2 * inv_l2;
}
"#;

type CuDevicePtr = u64;
type CuModule = *mut c_void;
type CuFunction = *mut c_void;
type CudaStream = *mut c_void;
type CudaGraph = *mut c_void;
type CudaGraphExec = *mut c_void;
type CublasHandle = *mut c_void;
type NvrtcProgram = *mut c_void;

#[allow(dead_code)]
struct CudaApi {
    _nvcuda: Library,
    _cudart: Library,
    _cublas: Library,
    _nvrtc: Library,
    _nvrtc_builtins: Option<Library>,
    _cublas_lt: Option<Library>,

    cu_init: unsafe extern "C" fn(c_uint) -> c_int,
    cu_device_get_attribute: unsafe extern "C" fn(*mut c_int, c_int, c_int) -> c_int,
    cu_module_load_data: unsafe extern "C" fn(*mut CuModule, *const c_void) -> c_int,
    cu_module_unload: unsafe extern "C" fn(CuModule) -> c_int,
    cu_module_get_function: unsafe extern "C" fn(*mut CuFunction, CuModule, *const c_char) -> c_int,
    cu_launch_kernel: unsafe extern "C" fn(
        CuFunction,
        c_uint,
        c_uint,
        c_uint,
        c_uint,
        c_uint,
        c_uint,
        c_uint,
        CudaStream,
        *mut *mut c_void,
        *mut *mut c_void,
    ) -> c_int,

    cuda_set_device: unsafe extern "C" fn(c_int) -> c_int,
    cuda_free: unsafe extern "C" fn(*mut c_void) -> c_int,
    cuda_malloc: unsafe extern "C" fn(*mut *mut c_void, usize) -> c_int,
    cuda_memcpy: unsafe extern "C" fn(*mut c_void, *const c_void, usize, c_int) -> c_int,
    cuda_memcpy_async:
        unsafe extern "C" fn(*mut c_void, *const c_void, usize, c_int, CudaStream) -> c_int,
    cuda_stream_create_with_flags: unsafe extern "C" fn(*mut CudaStream, c_uint) -> c_int,
    cuda_stream_synchronize: unsafe extern "C" fn(CudaStream) -> c_int,
    cuda_stream_destroy: unsafe extern "C" fn(CudaStream) -> c_int,
    cuda_stream_begin_capture: unsafe extern "C" fn(CudaStream, c_int) -> c_int,
    cuda_stream_end_capture: unsafe extern "C" fn(CudaStream, *mut CudaGraph) -> c_int,
    cuda_graph_instantiate_with_flags:
        unsafe extern "C" fn(*mut CudaGraphExec, CudaGraph, u64) -> c_int,
    cuda_graph_launch: unsafe extern "C" fn(CudaGraphExec, CudaStream) -> c_int,
    cuda_graph_destroy: unsafe extern "C" fn(CudaGraph) -> c_int,
    cuda_graph_exec_destroy: unsafe extern "C" fn(CudaGraphExec) -> c_int,
    cuda_malloc_host: unsafe extern "C" fn(*mut *mut c_void, usize) -> c_int,
    cuda_free_host: unsafe extern "C" fn(*mut c_void) -> c_int,

    cublas_create_v2: unsafe extern "C" fn(*mut CublasHandle) -> c_int,
    cublas_destroy_v2: unsafe extern "C" fn(CublasHandle) -> c_int,
    cublas_set_stream_v2: unsafe extern "C" fn(CublasHandle, CudaStream) -> c_int,
    cublas_gemm_ex: unsafe extern "C" fn(
        CublasHandle,
        c_int,
        c_int,
        c_int,
        c_int,
        c_int,
        *const c_void,
        *const c_void,
        c_int,
        c_int,
        *const c_void,
        c_int,
        c_int,
        *const c_void,
        *mut c_void,
        c_int,
        c_int,
        c_int,
        c_int,
    ) -> c_int,

    nvrtc_create_program: unsafe extern "C" fn(
        *mut NvrtcProgram,
        *const c_char,
        *const c_char,
        c_int,
        *const *const c_char,
        *const *const c_char,
    ) -> c_int,
    nvrtc_compile_program: unsafe extern "C" fn(NvrtcProgram, c_int, *const *const c_char) -> c_int,
    nvrtc_get_ptx_size: unsafe extern "C" fn(NvrtcProgram, *mut usize) -> c_int,
    nvrtc_get_ptx: unsafe extern "C" fn(NvrtcProgram, *mut c_char) -> c_int,
    nvrtc_get_program_log_size: unsafe extern "C" fn(NvrtcProgram, *mut usize) -> c_int,
    nvrtc_get_program_log: unsafe extern "C" fn(NvrtcProgram, *mut c_char) -> c_int,
    nvrtc_destroy_program: unsafe extern "C" fn(*mut NvrtcProgram) -> c_int,
}

unsafe impl Send for CudaApi {}
unsafe impl Sync for CudaApi {}

impl CudaApi {
    fn load() -> Result<Self, OrtTextEmbedError> {
        let cuda_dir = find_cuda_lib_dir().ok_or_else(|| {
            OrtTextEmbedError::ModelLoad(
                "CUDA libraries (cudart64_12.dll, cublas64_12.dll, nvrtc64_120_0.dll) not found; set PHOENIX_CUDA_LIB_DIR"
                    .to_owned(),
            )
        })?;
        prepend_path_dir(&cuda_dir);
        unsafe {
            let nvcuda = Library::new("nvcuda.dll")
                .map_err(|e| OrtTextEmbedError::ModelLoad(format!("load nvcuda.dll: {e}")))?;
            let cublas_lt = Library::new(cuda_dir.join("cublasLt64_12.dll")).ok();
            let nvrtc_builtins = Library::new(cuda_dir.join("nvrtc-builtins64_128.dll"))
                .or_else(|_| Library::new(cuda_dir.join("nvrtc-builtins64_126.dll")))
                .ok();
            let cudart = Library::new(cuda_dir.join("cudart64_12.dll"))
                .map_err(|e| OrtTextEmbedError::ModelLoad(format!("load cudart64_12.dll: {e}")))?;
            let cublas = Library::new(cuda_dir.join("cublas64_12.dll"))
                .map_err(|e| OrtTextEmbedError::ModelLoad(format!("load cublas64_12.dll: {e}")))?;
            let nvrtc = Library::new(cuda_dir.join("nvrtc64_120_0.dll")).map_err(|e| {
                OrtTextEmbedError::ModelLoad(format!("load nvrtc64_120_0.dll: {e}"))
            })?;

            let api = Self {
                cu_init: *nvcuda.get(b"cuInit\0").map_err(sym_err)?,
                cu_device_get_attribute: *nvcuda.get(b"cuDeviceGetAttribute\0").map_err(sym_err)?,
                cu_module_load_data: *nvcuda.get(b"cuModuleLoadData\0").map_err(sym_err)?,
                cu_module_unload: *nvcuda.get(b"cuModuleUnload\0").map_err(sym_err)?,
                cu_module_get_function: *nvcuda.get(b"cuModuleGetFunction\0").map_err(sym_err)?,
                cu_launch_kernel: *nvcuda.get(b"cuLaunchKernel\0").map_err(sym_err)?,
                cuda_set_device: *cudart.get(b"cudaSetDevice\0").map_err(sym_err)?,
                cuda_free: *cudart.get(b"cudaFree\0").map_err(sym_err)?,
                cuda_malloc: *cudart.get(b"cudaMalloc\0").map_err(sym_err)?,
                cuda_memcpy: *cudart.get(b"cudaMemcpy\0").map_err(sym_err)?,
                cuda_memcpy_async: *cudart.get(b"cudaMemcpyAsync\0").map_err(sym_err)?,
                cuda_stream_create_with_flags: *cudart
                    .get(b"cudaStreamCreateWithFlags\0")
                    .map_err(sym_err)?,
                cuda_stream_synchronize: *cudart
                    .get(b"cudaStreamSynchronize\0")
                    .map_err(sym_err)?,
                cuda_stream_destroy: *cudart.get(b"cudaStreamDestroy\0").map_err(sym_err)?,
                cuda_stream_begin_capture: *cudart
                    .get(b"cudaStreamBeginCapture\0")
                    .map_err(sym_err)?,
                cuda_stream_end_capture: *cudart.get(b"cudaStreamEndCapture\0").map_err(sym_err)?,
                cuda_graph_instantiate_with_flags: *cudart
                    .get(b"cudaGraphInstantiateWithFlags\0")
                    .map_err(sym_err)?,
                cuda_graph_launch: *cudart.get(b"cudaGraphLaunch\0").map_err(sym_err)?,
                cuda_graph_destroy: *cudart.get(b"cudaGraphDestroy\0").map_err(sym_err)?,
                cuda_graph_exec_destroy: *cudart.get(b"cudaGraphExecDestroy\0").map_err(sym_err)?,
                cuda_malloc_host: *cudart.get(b"cudaMallocHost\0").map_err(sym_err)?,
                cuda_free_host: *cudart.get(b"cudaFreeHost\0").map_err(sym_err)?,
                cublas_create_v2: *cublas.get(b"cublasCreate_v2\0").map_err(sym_err)?,
                cublas_destroy_v2: *cublas.get(b"cublasDestroy_v2\0").map_err(sym_err)?,
                cublas_set_stream_v2: *cublas.get(b"cublasSetStream_v2\0").map_err(sym_err)?,
                cublas_gemm_ex: *cublas.get(b"cublasGemmEx\0").map_err(sym_err)?,
                nvrtc_create_program: *nvrtc.get(b"nvrtcCreateProgram\0").map_err(sym_err)?,
                nvrtc_compile_program: *nvrtc.get(b"nvrtcCompileProgram\0").map_err(sym_err)?,
                nvrtc_get_ptx_size: *nvrtc.get(b"nvrtcGetPTXSize\0").map_err(sym_err)?,
                nvrtc_get_ptx: *nvrtc.get(b"nvrtcGetPTX\0").map_err(sym_err)?,
                nvrtc_get_program_log_size: *nvrtc
                    .get(b"nvrtcGetProgramLogSize\0")
                    .map_err(sym_err)?,
                nvrtc_get_program_log: *nvrtc.get(b"nvrtcGetProgramLog\0").map_err(sym_err)?,
                nvrtc_destroy_program: *nvrtc.get(b"nvrtcDestroyProgram\0").map_err(sym_err)?,
                _nvcuda: nvcuda,
                _cudart: cudart,
                _cublas: cublas,
                _nvrtc: nvrtc,
                _nvrtc_builtins: nvrtc_builtins,
                _cublas_lt: cublas_lt,
            };
            check_cu((api.cu_init)(0), "cuInit")?;
            check_cuda((api.cuda_set_device)(0), "cudaSetDevice")?;
            check_cuda((api.cuda_free)(ptr::null_mut()), "cudaFree(0)")?;
            Ok(api)
        }
    }
}

fn sym_err(err: libloading::Error) -> OrtTextEmbedError {
    OrtTextEmbedError::ModelLoad(format!("cuda symbol load: {err}"))
}

fn check_cuda(rc: c_int, label: &str) -> Result<(), OrtTextEmbedError> {
    if rc == 0 {
        Ok(())
    } else {
        Err(OrtTextEmbedError::Inference(format!(
            "{label} failed: cuda error {rc}"
        )))
    }
}

fn check_cu(rc: c_int, label: &str) -> Result<(), OrtTextEmbedError> {
    if rc == 0 {
        Ok(())
    } else {
        Err(OrtTextEmbedError::Inference(format!(
            "{label} failed: cu error {rc}"
        )))
    }
}

fn check_cublas(rc: c_int, label: &str) -> Result<(), OrtTextEmbedError> {
    if rc == 0 {
        Ok(())
    } else {
        Err(OrtTextEmbedError::Inference(format!(
            "{label} failed: cublas error {rc}"
        )))
    }
}

fn find_cuda_lib_dir() -> Option<PathBuf> {
    let mut candidates = Vec::new();
    if let Ok(explicit) = env::var("PHOENIX_CUDA_LIB_DIR") {
        candidates.push(PathBuf::from(explicit));
    }
    if let Ok(exe) = env::current_exe() {
        if let Some(dir) = exe.parent() {
            candidates.push(dir.to_path_buf());
        }
    }
    if let Ok(cuda_path) = env::var("CUDA_PATH") {
        candidates.push(PathBuf::from(cuda_path).join("bin"));
    }
    if let Ok(local_app) = env::var("LOCALAPPDATA") {
        let base = PathBuf::from(local_app).join("Programs").join("Python");
        if let Ok(entries) = fs::read_dir(base) {
            for entry in entries.flatten() {
                candidates.push(
                    entry
                        .path()
                        .join("Lib")
                        .join("site-packages")
                        .join("torch")
                        .join("lib"),
                );
            }
        }
    }
    candidates.into_iter().find(|dir| {
        dir.join("cudart64_12.dll").is_file()
            && dir.join("cublas64_12.dll").is_file()
            && dir.join("nvrtc64_120_0.dll").is_file()
    })
}

fn prepend_path_dir(dir: &Path) {
    let dir_str = dir.to_string_lossy();
    let current = env::var_os("PATH").unwrap_or_default();
    let current_str = current.to_string_lossy();
    if current_str.contains(dir_str.as_ref()) {
        return;
    }
    let updated = if current_str.is_empty() {
        dir_str.into_owned()
    } else {
        format!("{dir_str};{current_str}")
    };
    unsafe { env::set_var("PATH", updated) };
}

struct DevBuf {
    api: Arc<CudaApi>,
    ptr: *mut c_void,
    bytes: usize,
}

unsafe impl Send for DevBuf {}

impl DevBuf {
    fn alloc(api: Arc<CudaApi>, bytes: usize) -> Result<Self, OrtTextEmbedError> {
        let mut ptr: *mut c_void = ptr::null_mut();
        unsafe {
            check_cuda((api.cuda_malloc)(&mut ptr, bytes.max(1)), "cudaMalloc")?;
        }
        Ok(Self { api, ptr, bytes })
    }

    fn upload_slice(&self, host: &[u8]) -> Result<(), OrtTextEmbedError> {
        if host.len() > self.bytes {
            return Err(OrtTextEmbedError::Inference(
                "upload_slice overflow".to_owned(),
            ));
        }
        unsafe {
            check_cuda(
                (self.api.cuda_memcpy)(
                    self.ptr,
                    host.as_ptr().cast(),
                    host.len(),
                    CUDA_MEMCPY_HOST_TO_DEVICE,
                ),
                "cudaMemcpy H2D",
            )
        }
    }

    fn as_ptr_u64(&self) -> CuDevicePtr {
        self.ptr as usize as u64
    }
}

impl Drop for DevBuf {
    fn drop(&mut self) {
        if !self.ptr.is_null() {
            unsafe {
                let _ = (self.api.cuda_free)(self.ptr);
            }
            self.ptr = ptr::null_mut();
        }
    }
}

struct PinnedHost<T> {
    api: Arc<CudaApi>,
    ptr: *mut T,
    cap: usize,
}

unsafe impl<T: Send> Send for PinnedHost<T> {}

impl<T: Default + Copy> PinnedHost<T> {
    fn alloc(api: Arc<CudaApi>, cap: usize) -> Result<Self, OrtTextEmbedError> {
        let bytes = cap.max(1) * std::mem::size_of::<T>();
        let mut raw: *mut c_void = ptr::null_mut();
        unsafe {
            check_cuda((api.cuda_malloc_host)(&mut raw, bytes), "cudaMallocHost")?;
        }
        Ok(Self {
            api,
            ptr: raw.cast(),
            cap: cap.max(1),
        })
    }

    fn ensure(&mut self, needed: usize) -> Result<(), OrtTextEmbedError> {
        if needed <= self.cap {
            return Ok(());
        }
        let next = needed.next_power_of_two();
        *self = Self::alloc(Arc::clone(&self.api), next)?;
        Ok(())
    }

    fn slice_mut(&mut self, len: usize) -> &mut [T] {
        unsafe { std::slice::from_raw_parts_mut(self.ptr, len) }
    }

    fn slice(&self, len: usize) -> &[T] {
        unsafe { std::slice::from_raw_parts(self.ptr, len) }
    }
}

impl<T> Drop for PinnedHost<T> {
    fn drop(&mut self) {
        if !self.ptr.is_null() {
            unsafe {
                let _ = (self.api.cuda_free_host)(self.ptr.cast());
            }
            self.ptr = ptr::null_mut();
        }
    }
}

struct LayerWeights {
    in_norm: DevBuf,
    w_qkv: DevBuf,
    w_o: DevBuf,
    post_norm: DevBuf,
    w_gate_up: DevBuf,
    w_down: DevBuf,
}

struct Workspace {
    stream: CudaStream,
    cublas: CublasHandle,
    cap_tokens: usize,
    cap_batch: usize,
    graphs: HashMap<(usize, usize, usize), CudaGraphExec>,
    d_flat_ids: DevBuf,
    d_pos_ids: DevBuf,
    d_seq_of_tok: DevBuf,
    d_cu_seqlens: DevBuf,
    d_residual: DevBuf,
    d_normed: DevBuf,
    d_qkv: DevBuf,
    d_attn_out: DevBuf,
    d_mlp_mid: DevBuf,
    d_gate_up: DevBuf,
    d_out_f32: DevBuf,
    h_flat_ids: PinnedHost<i32>,
    h_pos_ids: PinnedHost<i32>,
    h_seq_of_tok: PinnedHost<i32>,
    h_cu_seqlens: PinnedHost<i32>,
    h_out_f32: PinnedHost<f32>,
}

unsafe impl Send for Workspace {}

impl Workspace {
    fn new(
        api: Arc<CudaApi>,
        cap_tokens: usize,
        cap_batch: usize,
    ) -> Result<Self, OrtTextEmbedError> {
        let mut stream: CudaStream = ptr::null_mut();
        let mut cublas: CublasHandle = ptr::null_mut();
        unsafe {
            check_cuda(
                (api.cuda_stream_create_with_flags)(&mut stream, CUDA_STREAM_NON_BLOCKING),
                "cudaStreamCreateWithFlags",
            )?;
            check_cublas((api.cublas_create_v2)(&mut cublas), "cublasCreate_v2")?;
            check_cublas(
                (api.cublas_set_stream_v2)(cublas, stream),
                "cublasSetStream_v2",
            )?;
        }
        let f16_sz = std::mem::size_of::<u16>();
        let i32_sz = std::mem::size_of::<i32>();
        let f32_sz = std::mem::size_of::<f32>();
        Ok(Self {
            d_flat_ids: DevBuf::alloc(Arc::clone(&api), cap_tokens * i32_sz)?,
            d_pos_ids: DevBuf::alloc(Arc::clone(&api), cap_tokens * i32_sz)?,
            d_seq_of_tok: DevBuf::alloc(Arc::clone(&api), cap_tokens * i32_sz)?,
            d_cu_seqlens: DevBuf::alloc(Arc::clone(&api), (cap_batch + 1) * i32_sz)?,
            d_residual: DevBuf::alloc(Arc::clone(&api), cap_tokens * HIDDEN_SIZE * f16_sz)?,
            d_normed: DevBuf::alloc(Arc::clone(&api), cap_tokens * HIDDEN_SIZE * f16_sz)?,
            d_qkv: DevBuf::alloc(Arc::clone(&api), cap_tokens * HIDDEN_SIZE * 3 * f16_sz)?,
            d_attn_out: DevBuf::alloc(Arc::clone(&api), cap_tokens * HIDDEN_SIZE * f16_sz)?,
            d_mlp_mid: DevBuf::alloc(Arc::clone(&api), cap_tokens * INTERMEDIATE_SIZE * f16_sz)?,
            d_gate_up: DevBuf::alloc(
                Arc::clone(&api),
                cap_tokens * INTERMEDIATE_SIZE * 2 * f16_sz,
            )?,
            d_out_f32: DevBuf::alloc(Arc::clone(&api), cap_batch * HIDDEN_SIZE * f32_sz)?,
            h_flat_ids: PinnedHost::alloc(Arc::clone(&api), cap_tokens)?,
            h_pos_ids: PinnedHost::alloc(Arc::clone(&api), cap_tokens)?,
            h_seq_of_tok: PinnedHost::alloc(Arc::clone(&api), cap_tokens)?,
            h_cu_seqlens: PinnedHost::alloc(Arc::clone(&api), cap_batch + 1)?,
            h_out_f32: PinnedHost::alloc(Arc::clone(&api), cap_batch * HIDDEN_SIZE)?,
            stream,
            cublas,
            cap_tokens,
            cap_batch,
            graphs: HashMap::new(),
        })
    }

    fn clear_graphs(&mut self) {
        if self.graphs.is_empty() {
            return;
        }
        unsafe {
            let _ = (self.d_residual.api.cuda_stream_synchronize)(self.stream);
            for (_, exec) in self.graphs.drain() {
                if !exec.is_null() {
                    let _ = (self.d_residual.api.cuda_graph_exec_destroy)(exec);
                }
            }
        }
    }

    fn ensure_capacity(
        &mut self,
        api: &Arc<CudaApi>,
        tokens: usize,
        batch: usize,
    ) -> Result<(), OrtTextEmbedError> {
        let f16_sz = std::mem::size_of::<u16>();
        let i32_sz = std::mem::size_of::<i32>();
        let f32_sz = std::mem::size_of::<f32>();
        if tokens > self.cap_tokens {
            self.clear_graphs();
            let cap = tokens.next_power_of_two();
            self.d_flat_ids = DevBuf::alloc(Arc::clone(api), cap * i32_sz)?;
            self.d_pos_ids = DevBuf::alloc(Arc::clone(api), cap * i32_sz)?;
            self.d_seq_of_tok = DevBuf::alloc(Arc::clone(api), cap * i32_sz)?;
            self.d_residual = DevBuf::alloc(Arc::clone(api), cap * HIDDEN_SIZE * f16_sz)?;
            self.d_normed = DevBuf::alloc(Arc::clone(api), cap * HIDDEN_SIZE * f16_sz)?;
            self.d_qkv = DevBuf::alloc(Arc::clone(api), cap * HIDDEN_SIZE * 3 * f16_sz)?;
            self.d_attn_out = DevBuf::alloc(Arc::clone(api), cap * HIDDEN_SIZE * f16_sz)?;
            self.d_mlp_mid = DevBuf::alloc(Arc::clone(api), cap * INTERMEDIATE_SIZE * f16_sz)?;
            self.d_gate_up = DevBuf::alloc(Arc::clone(api), cap * INTERMEDIATE_SIZE * 2 * f16_sz)?;
            self.h_flat_ids.ensure(cap)?;
            self.h_pos_ids.ensure(cap)?;
            self.h_seq_of_tok.ensure(cap)?;
            self.cap_tokens = cap;
        }
        if batch > self.cap_batch {
            self.clear_graphs();
            let cap_b = batch.next_power_of_two();
            self.d_cu_seqlens = DevBuf::alloc(Arc::clone(api), (cap_b + 1) * i32_sz)?;
            self.d_out_f32 = DevBuf::alloc(Arc::clone(api), cap_b * HIDDEN_SIZE * f32_sz)?;
            self.h_cu_seqlens.ensure(cap_b + 1)?;
            self.h_out_f32.ensure(cap_b * HIDDEN_SIZE)?;
            self.cap_batch = cap_b;
        }
        Ok(())
    }
}

impl Drop for Workspace {
    fn drop(&mut self) {
        self.clear_graphs();
        if !self.cublas.is_null() {
            unsafe {
                let _ = (self.d_residual.api.cublas_destroy_v2)(self.cublas);
            }
            self.cublas = ptr::null_mut();
        }
        if !self.stream.is_null() {
            unsafe {
                let _ = (self.d_residual.api.cuda_stream_destroy)(self.stream);
            }
            self.stream = ptr::null_mut();
        }
    }
}

pub(crate) struct CudaEuroBertEngine {
    api: Arc<CudaApi>,
    module: CuModule,
    fn_embed_rmsnorm: CuFunction,
    fn_rope_qk: CuFunction,
    fn_flash_attn: CuFunction,
    fn_skip_rmsnorm: CuFunction,
    fn_swiglu: CuFunction,
    fn_final_pool: CuFunction,
    embed_tokens: DevBuf,
    cos_cache: DevBuf,
    sin_cache: DevBuf,
    final_norm: DevBuf,
    layers: Vec<LayerWeights>,
    workspace: Mutex<Workspace>,
    vocab_size: usize,
    max_positions: usize,
}

unsafe impl Send for CudaEuroBertEngine {}
unsafe impl Sync for CudaEuroBertEngine {}

impl Drop for CudaEuroBertEngine {
    fn drop(&mut self) {
        if !self.module.is_null() {
            unsafe {
                let _ = (self.api.cu_module_unload)(self.module);
            }
            self.module = ptr::null_mut();
        }
    }
}

impl CudaEuroBertEngine {
    pub(crate) fn load(onnx_path: &Path) -> Result<Self, OrtTextEmbedError> {
        let api = Arc::new(CudaApi::load()?);
        let ptx = load_or_compile_ptx(&api)?;
        let mut module: CuModule = ptr::null_mut();
        let mut fn_embed_rmsnorm: CuFunction = ptr::null_mut();
        let mut fn_rope_qk: CuFunction = ptr::null_mut();
        let mut fn_flash_attn: CuFunction = ptr::null_mut();
        let mut fn_skip_rmsnorm: CuFunction = ptr::null_mut();
        let mut fn_swiglu: CuFunction = ptr::null_mut();
        let mut fn_final_pool: CuFunction = ptr::null_mut();
        unsafe {
            check_cu(
                (api.cu_module_load_data)(&mut module, ptx.as_ptr().cast()),
                "cuModuleLoadData",
            )?;
            for (dst, name) in [
                (&mut fn_embed_rmsnorm, c"embed_rmsnorm".as_ptr()),
                (&mut fn_rope_qk, c"rope_qk_inplace".as_ptr()),
                (&mut fn_flash_attn, c"varlen_flash_attn".as_ptr()),
                (&mut fn_skip_rmsnorm, c"skip_rmsnorm".as_ptr()),
                (&mut fn_swiglu, c"fused_swiglu".as_ptr()),
                (&mut fn_final_pool, c"final_pool_mrl_l2norm".as_ptr()),
            ] {
                check_cu(
                    (api.cu_module_get_function)(dst, module, name),
                    "cuModuleGetFunction",
                )?;
            }
        }

        let onnx_bytes = fs::read(onnx_path).map_err(|e| {
            OrtTextEmbedError::ModelLoad(format!("read {}: {e}", onnx_path.display()))
        })?;
        let tensors = parse_fp16_onnx_tensors(&onnx_bytes)?;
        let data_path = resolve_external_data_path(onnx_path, &tensors)?;
        // Single sequential read beats 109 small seeks across model_fp16.onnx_data (~405 MiB).
        let data_bytes = fs::read(&data_path).map_err(|e| {
            OrtTextEmbedError::ModelLoad(format!("read {}: {e}", data_path.display()))
        })?;

        let embed_meta = require_tensor(&tensors, "model.embed_tokens.weight", &[0, HIDDEN_SIZE])?;
        let vocab_size = embed_meta.dims[0];
        let embed_tokens = upload_tensor(&api, &data_bytes, embed_meta)?;

        let cos_meta = require_tensor(&tensors, "cos_cache", &[0, HALF_HEAD_DIM])?;
        let sin_meta = require_tensor(&tensors, "sin_cache", &[0, HALF_HEAD_DIM])?;
        let max_positions = cos_meta.dims[0].min(sin_meta.dims[0]);
        let cos_cache = upload_tensor(&api, &data_bytes, cos_meta)?;
        let sin_cache = upload_tensor(&api, &data_bytes, sin_meta)?;

        let final_norm_meta = require_tensor(
            &tensors,
            "model.layers.12.final_norm_layernorm.weight",
            &[HIDDEN_SIZE],
        )?;
        let final_norm = upload_tensor(&api, &data_bytes, final_norm_meta)?;

        let mut layers = Vec::with_capacity(NUM_LAYERS);
        let mut packed_qkv = vec![0u8; HIDDEN_SIZE * HIDDEN_SIZE * 3 * 2];
        let mut packed_gu = vec![0u8; HIDDEN_SIZE * INTERMEDIATE_SIZE * 2 * 2];

        for l in 0..NUM_LAYERS {
            let in_norm_m = require_tensor(
                &tensors,
                &format!("model.layers.{l}.input_layernorm.weight"),
                &[HIDDEN_SIZE],
            )?;
            let q_m = require_tensor(
                &tensors,
                &format!("model.layers.{l}.attn.q_proj.MatMul.weight"),
                &[HIDDEN_SIZE, HIDDEN_SIZE],
            )?;
            let k_m = require_tensor(
                &tensors,
                &format!("model.layers.{l}.attn.k_proj.MatMul.weight"),
                &[HIDDEN_SIZE, HIDDEN_SIZE],
            )?;
            let v_m = require_tensor(
                &tensors,
                &format!("model.layers.{l}.attn.v_proj.MatMul.weight"),
                &[HIDDEN_SIZE, HIDDEN_SIZE],
            )?;
            let o_m = require_tensor(
                &tensors,
                &format!("model.layers.{l}.attn.o_proj.MatMul.weight"),
                &[HIDDEN_SIZE, HIDDEN_SIZE],
            )?;
            let post_norm_m = require_tensor(
                &tensors,
                &format!("model.layers.{l}.post_attention_layernorm.weight"),
                &[HIDDEN_SIZE],
            )?;
            let gate_m = require_tensor(
                &tensors,
                &format!("model.layers.{l}.mlp.gate_proj.MatMul.weight"),
                &[HIDDEN_SIZE, INTERMEDIATE_SIZE],
            )?;
            let up_m = require_tensor(
                &tensors,
                &format!("model.layers.{l}.mlp.up_proj.MatMul.weight"),
                &[HIDDEN_SIZE, INTERMEDIATE_SIZE],
            )?;
            let down_m = require_tensor(
                &tensors,
                &format!("model.layers.{l}.mlp.down_proj.MatMul.weight"),
                &[INTERMEDIATE_SIZE, HIDDEN_SIZE],
            )?;

            pack_3_row_major(
                tensor_slice(&data_bytes, q_m)?,
                tensor_slice(&data_bytes, k_m)?,
                tensor_slice(&data_bytes, v_m)?,
                HIDDEN_SIZE,
                HIDDEN_SIZE * 2,
                &mut packed_qkv,
            );
            let w_qkv = DevBuf::alloc(Arc::clone(&api), packed_qkv.len())?;
            w_qkv.upload_slice(&packed_qkv)?;

            pack_2_row_major(
                tensor_slice(&data_bytes, gate_m)?,
                tensor_slice(&data_bytes, up_m)?,
                HIDDEN_SIZE,
                INTERMEDIATE_SIZE * 2,
                &mut packed_gu,
            );
            let w_gate_up = DevBuf::alloc(Arc::clone(&api), packed_gu.len())?;
            w_gate_up.upload_slice(&packed_gu)?;

            layers.push(LayerWeights {
                in_norm: upload_tensor(&api, &data_bytes, in_norm_m)?,
                w_qkv,
                w_o: upload_tensor(&api, &data_bytes, o_m)?,
                post_norm: upload_tensor(&api, &data_bytes, post_norm_m)?,
                w_gate_up,
                w_down: upload_tensor(&api, &data_bytes, down_m)?,
            });
        }

        let workspace = Workspace::new(Arc::clone(&api), DEFAULT_WORKSPACE_TOKENS, 256)?;
        // Validate f16 crate linkage stays clean for host inspection/debug if needed.
        let _ = f16::ONE;
        Ok(Self {
            api,
            module,
            fn_embed_rmsnorm,
            fn_rope_qk,
            fn_flash_attn,
            fn_skip_rmsnorm,
            fn_swiglu,
            fn_final_pool,
            embed_tokens,
            cos_cache,
            sin_cache,
            final_norm,
            layers,
            workspace: Mutex::new(workspace),
            vocab_size,
            max_positions,
        })
    }

    pub(crate) fn run_packed_encodings(
        &self,
        encodings: &[Encoding],
        indexes: &[usize],
        profile: TextEmbeddingProfile,
        out_values: &mut Vec<f32>,
    ) -> Result<(), OrtTextEmbedError> {
        if indexes.is_empty() {
            return Ok(());
        }
        let target_dim = profile.target_dim();
        if target_dim > HIDDEN_SIZE {
            return Err(OrtTextEmbedError::EmbeddingDimension {
                expected: target_dim,
                actual: HIDDEN_SIZE,
                profile: profile.label(),
            });
        }
        let batch_len = indexes.len();
        let total_tokens: usize = indexes.iter().map(|&idx| encodings[idx].len().max(1)).sum();
        let graph_t_cap = if cuda_graph_enabled() {
            graph_token_bucket(batch_len, total_tokens)
        } else {
            None
        };
        let t_exec = graph_t_cap.unwrap_or(total_tokens);

        let mut ws = self
            .workspace
            .lock()
            .map_err(|_| OrtTextEmbedError::Inference("cuda workspace lock poisoned".to_owned()))?;
        ws.ensure_capacity(&self.api, t_exec, batch_len)?;
        let ws = &mut *ws;

        // Pack variable-length token sequences tightly into 1D host pinned buffers (0% padding,
        // or safe pad tokens in CUDA Graph bucket mode with seq_of_tok = -1).
        {
            let flat_ids = ws.h_flat_ids.slice_mut(t_exec);
            let mut cursor = 0usize;
            for &idx in indexes {
                let ids = encodings[idx].get_ids();
                if ids.is_empty() {
                    flat_ids[cursor] = 0;
                    cursor += 1;
                } else {
                    for &id in ids {
                        let id_usize = id as usize;
                        if id_usize >= self.vocab_size {
                            return Err(OrtTextEmbedError::Inference(format!(
                                "token id {id_usize} exceeds vocab_size {}",
                                self.vocab_size
                            )));
                        }
                        flat_ids[cursor] = id as i32;
                        cursor += 1;
                    }
                }
            }
            if t_exec > total_tokens {
                flat_ids[total_tokens..t_exec].fill(0);
            }
        }
        {
            let pos_ids = ws.h_pos_ids.slice_mut(t_exec);
            let seq_of_tok = ws.h_seq_of_tok.slice_mut(t_exec);
            let cu_seqlens = ws.h_cu_seqlens.slice_mut(batch_len + 1);
            let mut cursor = 0usize;
            cu_seqlens[0] = 0;
            for (b, &idx) in indexes.iter().enumerate() {
                let len = encodings[idx].len().max(1);
                if len > self.max_positions {
                    return Err(OrtTextEmbedError::Inference(format!(
                        "sequence length {len} exceeds rope cache {}",
                        self.max_positions
                    )));
                }
                for pos in 0..len {
                    pos_ids[cursor + pos] = pos as i32;
                    seq_of_tok[cursor + pos] = b as i32;
                }
                cursor += len;
                cu_seqlens[b + 1] = cursor as i32;
            }
            if t_exec > total_tokens {
                pos_ids[total_tokens..t_exec].fill(0);
                // seq_of_tok = -1 makes varlen_flash_attn return immediately on graph pad slots.
                seq_of_tok[total_tokens..t_exec].fill(-1);
            }
        }

        let stream = ws.stream;
        let out_elems = batch_len * target_dim;
        unsafe {
            if let Some(t_cap) = graph_t_cap {
                let key = (batch_len, t_cap, target_dim);
                let graph_exec = if let Some(&exec) = ws.graphs.get(&key) {
                    exec
                } else {
                    check_cuda(
                        (self.api.cuda_stream_begin_capture)(
                            stream,
                            CUDA_STREAM_CAPTURE_MODE_GLOBAL,
                        ),
                        "cudaStreamBeginCapture",
                    )?;
                    let record_res = self.record_forward_pass(ws, t_cap, batch_len, target_dim);
                    let mut graph: CudaGraph = ptr::null_mut();
                    let end_rc = (self.api.cuda_stream_end_capture)(stream, &mut graph);
                    record_res?;
                    check_cuda(end_rc, "cudaStreamEndCapture")?;
                    let mut exec: CudaGraphExec = ptr::null_mut();
                    let inst_rc = (self.api.cuda_graph_instantiate_with_flags)(&mut exec, graph, 0);
                    let _ = (self.api.cuda_graph_destroy)(graph);
                    check_cuda(inst_rc, "cudaGraphInstantiateWithFlags")?;
                    ws.graphs.insert(key, exec);
                    exec
                };
                check_cuda(
                    (self.api.cuda_graph_launch)(graph_exec, stream),
                    "cudaGraphLaunch",
                )?;
            } else {
                self.record_forward_pass(ws, total_tokens, batch_len, target_dim)?;
            }
            check_cuda(
                (self.api.cuda_stream_synchronize)(stream),
                "cudaStreamSynchronize",
            )?;
            out_values.extend_from_slice(ws.h_out_f32.slice(out_elems));
        }

        Ok(())
    }

    unsafe fn record_forward_pass(
        &self,
        ws: &Workspace,
        total_tokens: usize,
        batch_len: usize,
        target_dim: usize,
    ) -> Result<(), OrtTextEmbedError> {
        let stream = ws.stream;
        let cublas = ws.cublas;
        check_cuda(
            (self.api.cuda_memcpy_async)(
                ws.d_flat_ids.ptr,
                ws.h_flat_ids.ptr.cast(),
                total_tokens * std::mem::size_of::<i32>(),
                CUDA_MEMCPY_HOST_TO_DEVICE,
                stream,
            ),
            "H2D flat_ids",
        )?;
        check_cuda(
            (self.api.cuda_memcpy_async)(
                ws.d_pos_ids.ptr,
                ws.h_pos_ids.ptr.cast(),
                total_tokens * std::mem::size_of::<i32>(),
                CUDA_MEMCPY_HOST_TO_DEVICE,
                stream,
            ),
            "H2D pos_ids",
        )?;
        check_cuda(
            (self.api.cuda_memcpy_async)(
                ws.d_seq_of_tok.ptr,
                ws.h_seq_of_tok.ptr.cast(),
                total_tokens * std::mem::size_of::<i32>(),
                CUDA_MEMCPY_HOST_TO_DEVICE,
                stream,
            ),
            "H2D seq_of_tok",
        )?;
        check_cuda(
            (self.api.cuda_memcpy_async)(
                ws.d_cu_seqlens.ptr,
                ws.h_cu_seqlens.ptr.cast(),
                (batch_len + 1) * std::mem::size_of::<i32>(),
                CUDA_MEMCPY_HOST_TO_DEVICE,
                stream,
            ),
            "H2D cu_seqlens",
        )?;

        let mut p_flat = ws.d_flat_ids.as_ptr_u64();
        let mut p_pos = ws.d_pos_ids.as_ptr_u64();
        let mut p_sot = ws.d_seq_of_tok.as_ptr_u64();
        let mut p_cu = ws.d_cu_seqlens.as_ptr_u64();
        let mut p_emb = self.embed_tokens.as_ptr_u64();
        let mut p_cos = self.cos_cache.as_ptr_u64();
        let mut p_sin = self.sin_cache.as_ptr_u64();
        let mut p_res = ws.d_residual.as_ptr_u64();
        let mut p_nrm = ws.d_normed.as_ptr_u64();
        let mut p_qkv = ws.d_qkv.as_ptr_u64();
        let mut p_attn = ws.d_attn_out.as_ptr_u64();
        let mut p_mid = ws.d_mlp_mid.as_ptr_u64();
        let mut p_gu = ws.d_gate_up.as_ptr_u64();
        let mut p_out = ws.d_out_f32.as_ptr_u64();
        let mut total_i = total_tokens as c_int;
        let mut batch_i = batch_len as c_int;
        let mut tdim_i = target_dim as c_int;
        let mut eps = RMS_EPS;
        let mut scale = ATTN_SCALE;
        let alpha = 1.0f32;
        let beta = 0.0f32;

        // Layer 0 input embed + RMSNorm.
        let mut p_norm0 = self.layers[0].in_norm.as_ptr_u64();
        let mut params_emb: [*mut c_void; 7] = [
            ptr::addr_of_mut!(p_flat).cast(),
            ptr::addr_of_mut!(p_emb).cast(),
            ptr::addr_of_mut!(p_norm0).cast(),
            ptr::addr_of_mut!(p_res).cast(),
            ptr::addr_of_mut!(p_nrm).cast(),
            ptr::addr_of_mut!(total_i).cast(),
            ptr::addr_of_mut!(eps).cast(),
        ];
        check_cu(
            (self.api.cu_launch_kernel)(
                self.fn_embed_rmsnorm,
                total_tokens as c_uint,
                1,
                1,
                256,
                1,
                1,
                0,
                stream,
                params_emb.as_mut_ptr(),
                ptr::null_mut(),
            ),
            "launch embed_rmsnorm",
        )?;

        for l in 0..NUM_LAYERS {
            let lw = &self.layers[l];
            // 1. QKV GEMM: [T, 768] @ [768, 2304] -> [T, 2304]
            gemm_f16(
                &self.api,
                cublas,
                total_tokens,
                HIDDEN_SIZE * 3,
                HIDDEN_SIZE,
                &alpha,
                lw.w_qkv.ptr,
                ws.d_normed.ptr,
                &beta,
                ws.d_qkv.ptr,
            )?;

            // 2. RoPE Q & K in place
            let mut params_rope: [*mut c_void; 5] = [
                ptr::addr_of_mut!(p_qkv).cast(),
                ptr::addr_of_mut!(p_pos).cast(),
                ptr::addr_of_mut!(p_cos).cast(),
                ptr::addr_of_mut!(p_sin).cast(),
                ptr::addr_of_mut!(total_i).cast(),
            ];
            check_cu(
                (self.api.cu_launch_kernel)(
                    self.fn_rope_qk,
                    total_tokens as c_uint,
                    NUM_HEADS as c_uint,
                    1,
                    64,
                    1,
                    1,
                    0,
                    stream,
                    params_rope.as_mut_ptr(),
                    ptr::null_mut(),
                ),
                "launch rope_qk_inplace",
            )?;

            // 3. Zero-padding varlen FlashAttention
            let mut params_attn: [*mut c_void; 6] = [
                ptr::addr_of_mut!(p_qkv).cast(),
                ptr::addr_of_mut!(p_sot).cast(),
                ptr::addr_of_mut!(p_cu).cast(),
                ptr::addr_of_mut!(p_attn).cast(),
                ptr::addr_of_mut!(total_i).cast(),
                ptr::addr_of_mut!(scale).cast(),
            ];
            check_cu(
                (self.api.cu_launch_kernel)(
                    self.fn_flash_attn,
                    total_tokens as c_uint,
                    3,
                    1,
                    128,
                    1,
                    1,
                    0,
                    stream,
                    params_attn.as_mut_ptr(),
                    ptr::null_mut(),
                ),
                "launch varlen_flash_attn",
            )?;

            // 4. O projection: attn_out[T, 768] @ w_o -> d_qkv (scratch delta [T, 768])
            gemm_f16(
                &self.api,
                cublas,
                total_tokens,
                HIDDEN_SIZE,
                HIDDEN_SIZE,
                &alpha,
                lw.w_o.ptr,
                ws.d_attn_out.ptr,
                &beta,
                ws.d_qkv.ptr,
            )?;

            // 5. Residual + post-attention RMSNorm -> d_normed
            let mut p_post = lw.post_norm.as_ptr_u64();
            let mut params_post: [*mut c_void; 6] = [
                ptr::addr_of_mut!(p_res).cast(),
                ptr::addr_of_mut!(p_qkv).cast(),
                ptr::addr_of_mut!(p_post).cast(),
                ptr::addr_of_mut!(p_nrm).cast(),
                ptr::addr_of_mut!(total_i).cast(),
                ptr::addr_of_mut!(eps).cast(),
            ];
            check_cu(
                (self.api.cu_launch_kernel)(
                    self.fn_skip_rmsnorm,
                    total_tokens as c_uint,
                    1,
                    1,
                    256,
                    1,
                    1,
                    0,
                    stream,
                    params_post.as_mut_ptr(),
                    ptr::null_mut(),
                ),
                "launch skip_rmsnorm post",
            )?;

            // 6. Gate + Up GEMM: d_normed[T, 768] @ w_gate_up[768, 6144] -> d_gate_up[T, 6144]
            gemm_f16(
                &self.api,
                cublas,
                total_tokens,
                INTERMEDIATE_SIZE * 2,
                HIDDEN_SIZE,
                &alpha,
                lw.w_gate_up.ptr,
                ws.d_normed.ptr,
                &beta,
                ws.d_gate_up.ptr,
            )?;

            // 7. Fused SwiGLU: d_gate_up -> d_mlp_mid[T, 3072]
            let mut params_swiglu: [*mut c_void; 3] = [
                ptr::addr_of_mut!(p_gu).cast(),
                ptr::addr_of_mut!(p_mid).cast(),
                ptr::addr_of_mut!(total_i).cast(),
            ];
            check_cu(
                (self.api.cu_launch_kernel)(
                    self.fn_swiglu,
                    total_tokens as c_uint,
                    12,
                    1,
                    256,
                    1,
                    1,
                    0,
                    stream,
                    params_swiglu.as_mut_ptr(),
                    ptr::null_mut(),
                ),
                "launch fused_swiglu",
            )?;

            // 8. Down projection: d_mlp_mid[T, 3072] @ w_down[3072, 768] -> d_qkv (delta [T, 768])
            gemm_f16(
                &self.api,
                cublas,
                total_tokens,
                HIDDEN_SIZE,
                INTERMEDIATE_SIZE,
                &alpha,
                lw.w_down.ptr,
                ws.d_mlp_mid.ptr,
                &beta,
                ws.d_qkv.ptr,
            )?;

            if l + 1 < NUM_LAYERS {
                // Residual + next layer's input_layernorm -> d_normed
                let mut p_next = self.layers[l + 1].in_norm.as_ptr_u64();
                let mut params_next: [*mut c_void; 6] = [
                    ptr::addr_of_mut!(p_res).cast(),
                    ptr::addr_of_mut!(p_qkv).cast(),
                    ptr::addr_of_mut!(p_next).cast(),
                    ptr::addr_of_mut!(p_nrm).cast(),
                    ptr::addr_of_mut!(total_i).cast(),
                    ptr::addr_of_mut!(eps).cast(),
                ];
                check_cu(
                    (self.api.cu_launch_kernel)(
                        self.fn_skip_rmsnorm,
                        total_tokens as c_uint,
                        1,
                        1,
                        256,
                        1,
                        1,
                        0,
                        stream,
                        params_next.as_mut_ptr(),
                        ptr::null_mut(),
                    ),
                    "launch skip_rmsnorm next",
                )?;
            } else {
                // Final layer: norm + LastToken gather + MRL truncate + L2 normalize -> d_out_f32[B, target_dim]
                let mut p_final = self.final_norm.as_ptr_u64();
                let mut params_final: [*mut c_void; 8] = [
                    ptr::addr_of_mut!(p_res).cast(),
                    ptr::addr_of_mut!(p_qkv).cast(),
                    ptr::addr_of_mut!(p_final).cast(),
                    ptr::addr_of_mut!(p_cu).cast(),
                    ptr::addr_of_mut!(p_out).cast(),
                    ptr::addr_of_mut!(batch_i).cast(),
                    ptr::addr_of_mut!(tdim_i).cast(),
                    ptr::addr_of_mut!(eps).cast(),
                ];
                check_cu(
                    (self.api.cu_launch_kernel)(
                        self.fn_final_pool,
                        batch_len as c_uint,
                        1,
                        1,
                        256,
                        1,
                        1,
                        0,
                        stream,
                        params_final.as_mut_ptr(),
                        ptr::null_mut(),
                    ),
                    "launch final_pool_mrl_l2norm",
                )?;
            }
        }

        let out_elems = batch_len * target_dim;
        check_cuda(
            (self.api.cuda_memcpy_async)(
                ws.h_out_f32.ptr.cast(),
                ws.d_out_f32.ptr,
                out_elems * std::mem::size_of::<f32>(),
                CUDA_MEMCPY_DEVICE_TO_HOST,
                stream,
            ),
            "D2H out_f32",
        )?;
        Ok(())
    }
}

fn cuda_graph_enabled() -> bool {
    static ENABLED: OnceLock<bool> = OnceLock::new();
    *ENABLED.get_or_init(|| {
        env::var("PHOENIX_EMBED_CUDA_GRAPH")
            .ok()
            .map(|v| v != "0" && !v.eq_ignore_ascii_case("false"))
            .unwrap_or(true)
    })
}

fn graph_token_bucket(batch_len: usize, total_tokens: usize) -> Option<usize> {
    if batch_len == 0 || batch_len > CUDA_GRAPH_MAX_BATCH || total_tokens > CUDA_GRAPH_MAX_TOKENS {
        return None;
    }
    const BUCKETS: [usize; 7] = [16, 32, 64, 128, 256, 512, 1024];
    BUCKETS.into_iter().find(|&b| total_tokens <= b)
}

#[allow(clippy::too_many_arguments)]
unsafe fn gemm_f16(
    api: &CudaApi,
    cublas: CublasHandle,
    m_rows: usize,
    n_cols: usize,
    k_inner: usize,
    alpha: &f32,
    w_rm: *mut c_void,
    x_rm: *mut c_void,
    beta: &f32,
    y_rm: *mut c_void,
) -> Result<(), OrtTextEmbedError> {
    // Row-major Y[M, N] = X[M, K] * W[K, N] == Col-major Y[N, M] = W[N, K] * X[K, M].
    check_cublas(
        (api.cublas_gemm_ex)(
            cublas,
            CUBLAS_OP_N,
            CUBLAS_OP_N,
            n_cols as c_int,
            m_rows as c_int,
            k_inner as c_int,
            (alpha as *const f32).cast(),
            w_rm,
            CUDA_R_16F,
            n_cols as c_int,
            x_rm,
            CUDA_R_16F,
            k_inner as c_int,
            (beta as *const f32).cast(),
            y_rm,
            CUDA_R_16F,
            n_cols as c_int,
            CUBLAS_COMPUTE_32F,
            CUBLAS_GEMM_DEFAULT_TENSOR_OP,
        ),
        "cublasGemmEx",
    )
}

fn load_or_compile_ptx(api: &CudaApi) -> Result<CString, OrtTextEmbedError> {
    let mut major = 8;
    let mut minor = 6;
    unsafe {
        let _ = (api.cu_device_get_attribute)(
            &mut major,
            CU_DEVICE_ATTRIBUTE_COMPUTE_CAPABILITY_MAJOR,
            0,
        );
        let _ = (api.cu_device_get_attribute)(
            &mut minor,
            CU_DEVICE_ATTRIBUTE_COMPUTE_CAPABILITY_MINOR,
            0,
        );
    }
    let sm = major * 10 + minor;
    let src_hash = fnv1a_hex(KERNEL_SOURCE.as_bytes());
    if let Some(local_app) = env::var_os("LOCALAPPDATA") {
        let cache_dir = PathBuf::from(local_app).join("phoenix-embed").join("ptx");
        let cache_file = cache_dir.join(format!("eurobert_sm{sm}_{src_hash}.ptx"));
        if let Ok(bytes) = fs::read(&cache_file) {
            if let Ok(cstr) = CString::new(bytes) {
                return Ok(cstr);
            }
        }
        let ptx = compile_nvrtc(api, sm)?;
        let _ = fs::create_dir_all(&cache_dir);
        let _ = fs::write(&cache_file, ptx.as_bytes());
        return Ok(ptx);
    }
    compile_nvrtc(api, sm)
}

fn compile_nvrtc(api: &CudaApi, sm: c_int) -> Result<CString, OrtTextEmbedError> {
    let src = CString::new(KERNEL_SOURCE)
        .map_err(|e| OrtTextEmbedError::ModelLoad(format!("kernel source cstring: {e}")))?;
    let name = c"eurobert.cu";
    let arch_flag = CString::new(format!("--gpu-architecture=compute_{sm}")).unwrap();
    let opts = [arch_flag.as_ptr()];
    unsafe {
        let mut prog: NvrtcProgram = ptr::null_mut();
        let rc = (api.nvrtc_create_program)(
            &mut prog,
            src.as_ptr(),
            name.as_ptr(),
            0,
            ptr::null(),
            ptr::null(),
        );
        if rc != 0 {
            return Err(OrtTextEmbedError::ModelLoad(format!(
                "nvrtcCreateProgram failed: {rc}"
            )));
        }
        let compile_rc = (api.nvrtc_compile_program)(prog, opts.len() as c_int, opts.as_ptr());
        if compile_rc != 0 {
            let mut log_sz = 0usize;
            let _ = (api.nvrtc_get_program_log_size)(prog, &mut log_sz);
            let mut log = vec![0u8; log_sz.max(1)];
            let _ = (api.nvrtc_get_program_log)(prog, log.as_mut_ptr().cast());
            let _ = (api.nvrtc_destroy_program)(&mut prog);
            let msg = CStr::from_bytes_until_nul(&log)
                .map(|s| s.to_string_lossy().into_owned())
                .unwrap_or_default();
            return Err(OrtTextEmbedError::ModelLoad(format!(
                "nvrtcCompileProgram failed ({compile_rc}): {msg}"
            )));
        }
        let mut ptx_sz = 0usize;
        let rc_sz = (api.nvrtc_get_ptx_size)(prog, &mut ptx_sz);
        if rc_sz != 0 || ptx_sz == 0 {
            let _ = (api.nvrtc_destroy_program)(&mut prog);
            return Err(OrtTextEmbedError::ModelLoad(format!(
                "nvrtcGetPTXSize failed: {rc_sz}"
            )));
        }
        let mut ptx = vec![0u8; ptx_sz];
        let rc_get = (api.nvrtc_get_ptx)(prog, ptx.as_mut_ptr().cast());
        let _ = (api.nvrtc_destroy_program)(&mut prog);
        if rc_get != 0 {
            return Err(OrtTextEmbedError::ModelLoad(format!(
                "nvrtcGetPTX failed: {rc_get}"
            )));
        }
        if let Some(nul) = ptx.iter().position(|&b| b == 0) {
            ptx.truncate(nul);
        }
        CString::new(ptx)
            .map_err(|e| OrtTextEmbedError::ModelLoad(format!("nvrtc ptx cstring: {e}")))
    }
}

fn fnv1a_hex(bytes: &[u8]) -> String {
    let mut h: u64 = 0xcbf29ce484222325;
    for &b in bytes {
        h ^= u64::from(b);
        h = h.wrapping_mul(0x100000001b3);
    }
    format!("{h:016x}")
}

#[derive(Clone, Debug)]
struct OnnxTensorMeta {
    dims: Vec<usize>,
    data_type: u64,
    location: Option<String>,
    offset: u64,
    length: usize,
}

fn parse_varint(buf: &[u8], i: &mut usize) -> Result<u64, OrtTextEmbedError> {
    let mut shift = 0u32;
    let mut val = 0u64;
    loop {
        if *i >= buf.len() {
            return Err(OrtTextEmbedError::ModelLoad(
                "truncated onnx varint".to_owned(),
            ));
        }
        let b = buf[*i];
        *i += 1;
        val |= u64::from(b & 0x7f) << shift;
        if (b & 0x80) == 0 {
            return Ok(val);
        }
        shift += 7;
        if shift >= 64 {
            return Err(OrtTextEmbedError::ModelLoad(
                "overflow onnx varint".to_owned(),
            ));
        }
    }
}

type ProtoField<'a> = (u64, u8, &'a [u8], u64);

fn next_proto_field<'a>(
    buf: &'a [u8],
    i: &mut usize,
) -> Result<Option<ProtoField<'a>>, OrtTextEmbedError> {
    if *i >= buf.len() {
        return Ok(None);
    }
    let tag = parse_varint(buf, i)?;
    let fn_num = tag >> 3;
    let wt = (tag & 7) as u8;
    match wt {
        0 => {
            let v = parse_varint(buf, i)?;
            Ok(Some((fn_num, wt, &[], v)))
        }
        1 => {
            if *i + 8 > buf.len() {
                return Err(OrtTextEmbedError::ModelLoad("truncated fixed64".to_owned()));
            }
            let slice = &buf[*i..*i + 8];
            *i += 8;
            Ok(Some((fn_num, wt, slice, 0)))
        }
        2 => {
            let len = parse_varint(buf, i)? as usize;
            if *i + len > buf.len() {
                return Err(OrtTextEmbedError::ModelLoad("truncated bytes".to_owned()));
            }
            let slice = &buf[*i..*i + len];
            *i += len;
            Ok(Some((fn_num, wt, slice, 0)))
        }
        5 => {
            if *i + 4 > buf.len() {
                return Err(OrtTextEmbedError::ModelLoad("truncated fixed32".to_owned()));
            }
            let slice = &buf[*i..*i + 4];
            *i += 4;
            Ok(Some((fn_num, wt, slice, 0)))
        }
        _ => Err(OrtTextEmbedError::ModelLoad(format!(
            "unsupported onnx protobuf wire type {wt}"
        ))),
    }
}

fn decode_tensor_proto(buf: &[u8]) -> Result<(String, OnnxTensorMeta), OrtTextEmbedError> {
    let mut name = String::new();
    let mut dims = Vec::new();
    let mut data_type = 0u64;
    let mut location = None;
    let mut offset = 0u64;
    let mut length = 0usize;

    let mut i = 0;
    while let Some((fn_num, wt, bytes, val)) = next_proto_field(buf, &mut i)? {
        match (fn_num, wt) {
            (1, 0) => dims.push(val as usize),
            (1, 2) => {
                let mut pi = 0;
                while pi < bytes.len() {
                    dims.push(parse_varint(bytes, &mut pi)? as usize);
                }
            }
            (2, 0) => data_type = val,
            (8, 2) => name = String::from_utf8_lossy(bytes).into_owned(),
            (13, 2) => {
                let mut si = 0;
                let mut k = String::new();
                let mut v = String::new();
                while let Some((sfn, swt, sb, _)) = next_proto_field(bytes, &mut si)? {
                    if swt == 2 {
                        if sfn == 1 {
                            k = String::from_utf8_lossy(sb).into_owned();
                        } else if sfn == 2 {
                            v = String::from_utf8_lossy(sb).into_owned();
                        }
                    }
                }
                match k.as_str() {
                    "location" => location = Some(v),
                    "offset" => offset = v.parse().unwrap_or(0),
                    "length" => length = v.parse().unwrap_or(0),
                    _ => {}
                }
            }
            _ => {}
        }
    }
    Ok((
        name,
        OnnxTensorMeta {
            dims,
            data_type,
            location,
            offset,
            length,
        },
    ))
}

fn parse_fp16_onnx_tensors(
    data: &[u8],
) -> Result<HashMap<String, OnnxTensorMeta>, OrtTextEmbedError> {
    let mut out = HashMap::new();
    let mut i = 0;
    while let Some((fn_num, wt, graph_bytes, _)) = next_proto_field(data, &mut i)? {
        if fn_num == 7 && wt == 2 {
            let mut gi = 0;
            while let Some((gfn, gwt, t_bytes, _)) = next_proto_field(graph_bytes, &mut gi)? {
                if gfn == 5 && gwt == 2 {
                    let (name, meta) = decode_tensor_proto(t_bytes)?;
                    if !name.is_empty() {
                        out.insert(name, meta);
                    }
                }
            }
        }
    }
    Ok(out)
}

fn resolve_external_data_path(
    onnx_path: &Path,
    tensors: &HashMap<String, OnnxTensorMeta>,
) -> Result<PathBuf, OrtTextEmbedError> {
    let loc = tensors
        .values()
        .find_map(|m| m.location.as_ref())
        .ok_or_else(|| {
            OrtTextEmbedError::ModelLoad(format!(
                "{} has no external_data weights",
                onnx_path.display()
            ))
        })?;
    let parent = onnx_path
        .parent()
        .ok_or_else(|| OrtTextEmbedError::ModelLoad("onnx path has no parent".to_owned()))?;
    let path = parent.join(loc);
    if !path.is_file() {
        return Err(OrtTextEmbedError::ModelLoad(format!(
            "missing external weight data {}",
            path.display()
        )));
    }
    Ok(path)
}

fn require_tensor<'a>(
    tensors: &'a HashMap<String, OnnxTensorMeta>,
    name: &str,
    expected_dims: &[usize],
) -> Result<&'a OnnxTensorMeta, OrtTextEmbedError> {
    let meta = tensors.get(name).ok_or_else(|| {
        OrtTextEmbedError::ModelLoad(format!(
            "CUDA EuroBERT runner requires FP16 graph; missing tensor {name}"
        ))
    })?;
    if meta.data_type != 10 {
        return Err(OrtTextEmbedError::ModelLoad(format!(
            "tensor {name} has dtype {} (expected FP16=10)",
            meta.data_type
        )));
    }
    if meta.dims.len() != expected_dims.len()
        || meta
            .dims
            .iter()
            .zip(expected_dims)
            .any(|(&a, &b)| b != 0 && a != b)
    {
        return Err(OrtTextEmbedError::ModelLoad(format!(
            "tensor {name} shape {:?} does not match expected {:?}",
            meta.dims, expected_dims
        )));
    }
    let elem_count: usize = meta.dims.iter().product();
    let expected_bytes = elem_count * 2;
    if meta.length != expected_bytes {
        return Err(OrtTextEmbedError::ModelLoad(format!(
            "tensor {name} length {} != expected {expected_bytes}",
            meta.length
        )));
    }
    Ok(meta)
}

fn tensor_slice<'a>(data: &'a [u8], meta: &OnnxTensorMeta) -> Result<&'a [u8], OrtTextEmbedError> {
    let start = usize::try_from(meta.offset)
        .map_err(|_| OrtTextEmbedError::ModelLoad("tensor offset overflow".to_owned()))?;
    let end = start
        .checked_add(meta.length)
        .ok_or_else(|| OrtTextEmbedError::ModelLoad("tensor end overflow".to_owned()))?;
    data.get(start..end).ok_or_else(|| {
        OrtTextEmbedError::ModelLoad(format!(
            "tensor slice {start}..{end} out of bounds for {} bytes",
            data.len()
        ))
    })
}

fn upload_tensor(
    api: &Arc<CudaApi>,
    data: &[u8],
    meta: &OnnxTensorMeta,
) -> Result<DevBuf, OrtTextEmbedError> {
    let slice = tensor_slice(data, meta)?;
    let dev = DevBuf::alloc(Arc::clone(api), meta.length)?;
    dev.upload_slice(slice)?;
    Ok(dev)
}

fn pack_2_row_major(a: &[u8], b: &[u8], rows: usize, row_bytes: usize, out: &mut [u8]) {
    let stride = row_bytes * 2;
    for r in 0..rows {
        let dst = &mut out[r * stride..(r + 1) * stride];
        dst[..row_bytes].copy_from_slice(&a[r * row_bytes..(r + 1) * row_bytes]);
        dst[row_bytes..].copy_from_slice(&b[r * row_bytes..(r + 1) * row_bytes]);
    }
}

fn pack_3_row_major(a: &[u8], b: &[u8], c: &[u8], rows: usize, row_bytes: usize, out: &mut [u8]) {
    let stride = row_bytes * 3;
    for r in 0..rows {
        let dst = &mut out[r * stride..(r + 1) * stride];
        dst[..row_bytes].copy_from_slice(&a[r * row_bytes..(r + 1) * row_bytes]);
        dst[row_bytes..row_bytes * 2].copy_from_slice(&b[r * row_bytes..(r + 1) * row_bytes]);
        dst[row_bytes * 2..].copy_from_slice(&c[r * row_bytes..(r + 1) * row_bytes]);
    }
}

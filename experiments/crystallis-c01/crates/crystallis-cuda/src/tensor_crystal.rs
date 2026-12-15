//! CRYSTALLIS C01 · Integrated Tensor Crystal GPU Engine (`G1`, `G2`, `G2Baked`, `G3`, `G5`).
//!
//! Uses the exact donor attention, RoPE, SwiGLU, RMSNorm+FWHT256, and MRL pooling pipeline
//! from C00 (`CRYSTALLIS_CUDA_SRC`) combined with the C01 `ARITH_SRC` MMA / decode kernels
//! and `cublasGemmEx` so all attribution and end-to-end arms run under matched conditions.
use super::*;
use super::arith::ARITH_SRC;

type CudaEvent = *mut c_void;
type CublasHandle = *mut c_void;

const CUBLAS_OP_N: c_int = 0;
const CUBLAS_OP_T: c_int = 1;
const CUDA_R_16F: c_int = 2;
const CUBLAS_COMPUTE_32F: c_int = 68;
const CUBLAS_GEMM_DEFAULT_TENSOR_OP: c_int = 99;

const UNROT_NORM_SRC: &str = r#"
typedef unsigned short u16;
__device__ __forceinline__ float h2f_u(u16 h) { float f; asm("cvt.f32.f16 %0, %1;" : "=f"(f) : "h"(h)); return f; }
__device__ __forceinline__ u16 f2h_u(float f) { u16 h; asm("cvt.rn.f16.f32 %0, %1;" : "=h"(h) : "f"(f)); return h; }
__device__ __forceinline__ float wsum_u(float v) {
    v += __shfl_xor_sync(0xffffffffu, v, 16);
    v += __shfl_xor_sync(0xffffffffu, v, 8);
    v += __shfl_xor_sync(0xffffffffu, v, 4);
    v += __shfl_xor_sync(0xffffffffu, v, 2);
    v += __shfl_xor_sync(0xffffffffu, v, 1);
    return v;
}

extern "C" __global__ void crystallis_hostemb_rmsnorm_only(
    const u16* __restrict__ residual, const u16* __restrict__ norm_weight,
    u16* __restrict__ normed_out, int total_tokens, float eps)
{
    int t = blockIdx.x;
    if (t >= total_tokens) return;
    int tid = threadIdx.x, wid = tid >> 5, lane = tid & 31;
    int c0 = tid, c1 = tid + 256, c2 = tid + 512;
    const u16* rr = residual + (long long)t * 768LL;
    float f0 = h2f_u(rr[c0]), f1 = h2f_u(rr[c1]), f2 = h2f_u(rr[c2]);
    float sq = wsum_u(f0 * f0 + f1 * f1 + f2 * f2);
    __shared__ float ws[8];
    if (lane == 0) ws[wid] = sq;
    __syncthreads();
    if (wid == 0) {
        float tot = (lane < 8) ? ws[lane] : 0.0f;
        tot = wsum_u(tot);
        if (lane == 0) ws[0] = rsqrtf(tot * (1.0f / 768.0f) + eps);
    }
    __syncthreads();
    float inv = ws[0];
    u16* nr = normed_out + (long long)t * 768LL;
    nr[c0] = f2h_u(f0 * inv * h2f_u(norm_weight[c0]));
    nr[c1] = f2h_u(f1 * inv * h2f_u(norm_weight[c1]));
    nr[c2] = f2h_u(f2 * inv * h2f_u(norm_weight[c2]));
}

extern "C" __global__ void crystallis_skip_rmsnorm_only(
    u16* __restrict__ residual, const u16* __restrict__ delta,
    const u16* __restrict__ weight, u16* __restrict__ normed_out,
    int total_tokens, float eps)
{
    int t = blockIdx.x;
    if (t >= total_tokens) return;
    int tid = threadIdx.x, wid = tid >> 5, lane = tid & 31;
    long long base = (long long)t * 768LL;
    int c0 = tid, c1 = tid + 256, c2 = tid + 512;
    float f0 = h2f_u(residual[base + c0]) + h2f_u(delta[base + c0]);
    float f1 = h2f_u(residual[base + c1]) + h2f_u(delta[base + c1]);
    float f2 = h2f_u(residual[base + c2]) + h2f_u(delta[base + c2]);
    u16 r0 = f2h_u(f0), r1 = f2h_u(f1), r2 = f2h_u(f2);
    residual[base + c0] = r0; residual[base + c1] = r1; residual[base + c2] = r2;
    f0 = h2f_u(r0); f1 = h2f_u(r1); f2 = h2f_u(r2);
    float sq = wsum_u(f0 * f0 + f1 * f1 + f2 * f2);
    __shared__ float ws[8];
    if (lane == 0) ws[wid] = sq;
    __syncthreads();
    if (wid == 0) {
        float tot = (lane < 8) ? ws[lane] : 0.0f;
        tot = wsum_u(tot);
        if (lane == 0) ws[0] = rsqrtf(tot * (1.0f / 768.0f) + eps);
    }
    __syncthreads();
    float inv = ws[0];
    normed_out[base + c0] = f2h_u(f0 * inv * h2f_u(weight[c0]));
    normed_out[base + c1] = f2h_u(f1 * inv * h2f_u(weight[c1]));
    normed_out[base + c2] = f2h_u(f2 * inv * h2f_u(weight[c2]));
}
"#;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum GpuArithMode {
    G1Simt,
    G2ReconCublas,
    G2BakedCublas,
    G3ProjLocal,
    G5TensorCrystal,
}

impl GpuArithMode {
    pub fn label(self) -> &'static str {
        match self {
            Self::G1Simt => "G1_simt_c00",
            Self::G2ReconCublas => "G2_recon_fp16_cublas",
            Self::G2BakedCublas => "G2b_baked_fp16_cublas",
            Self::G3ProjLocal => "G3_projlocal_decode_cublas",
            Self::G5TensorCrystal => "G5_tensor_crystal_mma",
        }
    }
}

#[derive(Clone, Debug, Default, Serialize)]
pub struct StageAttributionMs {
    pub h2d_embed_norm_fwht_ms: f64,
    pub proj_qkv_ms: f64,
    pub rope_flash_ms: f64,
    pub fwht_o_ms: f64,
    pub proj_o_ms: f64,
    pub skip_norm_fwht_ms: f64,
    pub proj_gate_up_ms: f64,
    pub swiglu_ms: f64,
    pub fwht_down_ms: f64,
    pub proj_down_ms: f64,
    pub final_pool_d2h_ms: f64,
    pub total_sum_ms: f64,
}

struct MatrixRep {
    w_soa: Option<DevBuf>,
    w_frag: Option<DevBuf>,
    w_sc: Option<DevBuf>,
    cents_f32: Option<DevBuf>,
    cb_h: Option<DevBuf>,
    w_f16: Option<DevBuf>,
    bytes: usize,
}

struct TcLayer {
    in_norm: DevBuf,
    post_norm: DevBuf,
    qkv: MatrixRep,
    o: MatrixRep,
    gate_up: MatrixRep,
    down: MatrixRep,
}

struct CublasApi {
    _cublas: Library,
    _cudart: Library,
    handle: CublasHandle,
    _ws: DevBuf,
    event_create: unsafe extern "C" fn(*mut CudaEvent) -> c_int,
    event_record: unsafe extern "C" fn(CudaEvent, CudaStream) -> c_int,
    event_sync: unsafe extern "C" fn(CudaEvent) -> c_int,
    event_elapsed: unsafe extern "C" fn(*mut f32, CudaEvent, CudaEvent) -> c_int,
    event_destroy: unsafe extern "C" fn(CudaEvent) -> c_int,
    cublas_destroy: unsafe extern "C" fn(CublasHandle) -> c_int,
    cublas_gemm_ex: unsafe extern "C" fn(
        CublasHandle, c_int, c_int, c_int, c_int, c_int, *const c_void,
        *const c_void, c_int, c_int, *const c_void, c_int, c_int, *const c_void,
        *mut c_void, c_int, c_int, c_int, c_int,
    ) -> c_int,
}

pub struct TensorCrystalEngine {
    api: Arc<CudaApi>,
    cb: CublasApi,
    mode: GpuArithMode,
    placement: GpuEmbedPlacement,
    mod_donor: CuModule,
    mod_mma_small: CuModule,
    mod_mma_large: CuModule,
    mod_unrot: CuModule,
    fn_emb_nrm_fwht: CuFunction,
    fn_hostemb_nrm_fwht: CuFunction,
    fn_hostemb_nrm_only: CuFunction,
    fn_signs_fwht: CuFunction,
    fn_skip_nrm_fwht: CuFunction,
    fn_skip_nrm_only: CuFunction,
    fn_q4_simt: CuFunction,
    fn_decode_f16: CuFunction,
    fn_mma_small: CuFunction,
    fn_mma_large: CuFunction,
    fn_rope: CuFunction,
    fn_flash: CuFunction,
    fn_swiglu: CuFunction,
    fn_final: CuFunction,
    embed_dev: Option<DevBuf>,
    embed_host: Option<Vec<u16>>,
    cos_cache: DevBuf,
    sin_cache: DevBuf,
    final_norm: DevBuf,
    signs_768: DevBuf,
    signs_3072: DevBuf,
    layers: Vec<TcLayer>,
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
    d_proj_tmp: Option<DevBuf>,
    h_flat_ids: Pinned<i32>,
    h_pos_ids: Pinned<i32>,
    h_seq_of_tok: Pinned<i32>,
    h_cu_seqlens: Pinned<i32>,
    h_residual: Pinned<u16>,
    h_out_f32: Pinned<f32>,
    pub telemetry: GpuVramTelemetry,
}

unsafe impl Send for TensorCrystalEngine {}
unsafe impl Sync for TensorCrystalEngine {}

impl Drop for TensorCrystalEngine {
    fn drop(&mut self) {
        unsafe {
            let _ = (self.api.cuda_stream_synchronize)(self.stream);
            for (_, g) in self.graphs.drain() { let _ = (self.api.cuda_graph_exec_destroy)(g); }
            let _ = (self.cb.cublas_destroy)(self.cb.handle);
            let _ = (self.api.cuda_stream_destroy)(self.stream);
            let _ = (self.api.cu_module_unload)(self.mod_donor);
            let _ = (self.api.cu_module_unload)(self.mod_mma_small);
            let _ = (self.api.cu_module_unload)(self.mod_mma_large);
            let _ = (self.api.cu_module_unload)(self.mod_unrot);
        }
    }
}

fn compile_defs(api: &CudaApi, src: &str, sm: c_int, defs: &[&str]) -> Result<CString, CrystallisCudaError> {
    let csrc = CString::new(src).map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?;
    let name = c"tc.cu";
    let mut owned = vec![CString::new(format!("--gpu-architecture=compute_{sm}")).unwrap()];
    for d in defs { owned.push(CString::new(format!("-D{d}")).unwrap()); }
    let ptrs: Vec<*const c_char> = owned.iter().map(|c| c.as_ptr()).collect();
    unsafe {
        let mut prog: NvrtcProgram = ptr::null_mut();
        check((api.nvrtc_create_program)(&mut prog, csrc.as_ptr(), name.as_ptr(), 0, ptr::null(), ptr::null()), "nvrtcCreate")?;
        let rc = (api.nvrtc_compile_program)(prog, ptrs.len() as c_int, ptrs.as_ptr());
        if rc != 0 {
            let mut lsz = 0usize;
            let _ = (api.nvrtc_get_program_log_size)(prog, &mut lsz);
            let mut log = vec![0u8; lsz.max(1)];
            let _ = (api.nvrtc_get_program_log)(prog, log.as_mut_ptr().cast());
            let _ = (api.nvrtc_destroy_program)(&mut prog);
            return Err(CrystallisCudaError::Cuda(format!("nvrtc={rc}: {}", String::from_utf8_lossy(&log))));
        }
        let mut psz = 0usize;
        check((api.nvrtc_get_ptx_size)(prog, &mut psz), "ptxSize")?;
        let mut ptx = vec![0u8; psz];
        check((api.nvrtc_get_ptx)(prog, ptx.as_mut_ptr().cast()), "getPtx")?;
        let _ = (api.nvrtc_destroy_program)(&mut prog);
        if let Some(nul) = ptx.iter().position(|&b| b == 0) { ptx.truncate(nul); }
        CString::new(ptx).map_err(|e| CrystallisCudaError::Cuda(e.to_string()))
    }
}

fn load_mod(api: &CudaApi, src: &str, sm: c_int, defs: &[&str], cache_dir: &Path, tag: &str) -> Result<CuModule, CrystallisCudaError> {
    let key = format!("{}_{}_{}", tag, sm, &blake3::hash(format!("{src}{defs:?}").as_bytes()).to_hex()[..12]);
    let path = cache_dir.join(format!("{key}.ptx"));
    let ptx = if let Ok(b) = fs::read(&path) {
        CString::new(b).map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?
    } else {
        let c = compile_defs(api, src, sm, defs)?;
        let _ = fs::create_dir_all(cache_dir);
        let _ = fs::write(&path, c.as_bytes());
        c
    };
    let mut m: CuModule = ptr::null_mut();
    unsafe { check((api.cu_module_load_data)(&mut m, ptx.as_ptr().cast()), "loadMod")?; }
    Ok(m)
}

fn upload_rep(
    api: &Arc<CudaApi>,
    mats: &[&QuantizedLinear],
    rot: &SignedBlockHadamard,
    mode: GpuArithMode,
) -> Result<MatrixRep, CrystallisCudaError> {
    let k = mats[0].in_dim;
    let ng = k / 256;
    let n: usize = mats.iter().map(|m| m.out_dim).sum();
    match mode {
        GpuArithMode::G1Simt | GpuArithMode::G3ProjLocal => {
            let m = upload_soa_q4_concat(api, mats)?;
            let bytes = m.bytes;
            Ok(MatrixRep {
                w_soa: Some(m.w_u32), w_frag: None, w_sc: Some(m.w_sc),
                cents_f32: Some(m.cents), cb_h: None, w_f16: None, bytes,
            })
        }
        GpuArithMode::G5TensorCrystal => {
            let mut frag = vec![0u8; ng * n * 128];
            let mut scales = vec![0u16; ng * n];
            let mut row_off = 0usize;
            for m in mats {
                for nl in 0..m.out_dim {
                    let ng_ = row_off + nl;
                    for g in 0..ng {
                        scales[g * n + ng_] = m.scales_f16[nl * ng + g];
                        let src = &m.packed_codes[(nl * ng + g) * 128..(nl * ng + g + 1) * 128];
                        let nt = ng_ / 8;
                        let nloc = ng_ % 8;
                        for q in 0..4usize {
                            let lane = 4 * nloc + q;
                            let base = (((g * (n / 8) + nt) * 32) + lane) * 32;
                            for j in 0..32usize {
                                let kk = 16 * (j >> 1) + 2 * q + 8 * (j & 1);
                                frag[base + j] = src[kk / 2];
                            }
                        }
                    }
                }
                row_off += m.out_dim;
            }
            let cb_h: Vec<u16> = mats[0].codebook.centroids.iter().map(|&c| f16::from_f32(c).to_bits()).collect();
            let w_frag = DevBuf::alloc_upload(Arc::clone(api), &frag)?;
            let w_sc = DevBuf::alloc_upload(Arc::clone(api), bytemuck::cast_slice(&scales))?;
            let cb_h_b = DevBuf::alloc_upload(Arc::clone(api), bytemuck::cast_slice(&cb_h))?;
            let bytes = w_frag.bytes + w_sc.bytes + cb_h_b.bytes;
            Ok(MatrixRep {
                w_soa: None, w_frag: Some(w_frag), w_sc: Some(w_sc),
                cents_f32: None, cb_h: Some(cb_h_b), w_f16: None, bytes,
            })
        }
        GpuArithMode::G2ReconCublas | GpuArithMode::G2BakedCublas => {
            let baked = matches!(mode, GpuArithMode::G2BakedCublas);
            let mut w16 = vec![0u16; n * k];
            let mut row_off = 0usize;
            for m in mats {
                let mut tmp = vec![0.0f32; k];
                for r in 0..m.out_dim {
                    m.decode_row_into(r, &mut tmp);
                    if baked { rot.inverse_f32(&mut tmp); }
                    let dst = &mut w16[(row_off + r) * k..(row_off + r + 1) * k];
                    for (d, &v) in dst.iter_mut().zip(&tmp) {
                        *d = f16::from_f32(v).to_bits();
                    }
                }
                row_off += m.out_dim;
            }
            let w_f16 = DevBuf::alloc_upload(Arc::clone(api), bytemuck::cast_slice(&w16))?;
            let bytes = w_f16.bytes;
            Ok(MatrixRep { w_soa: None, w_frag: None, w_sc: None, cents_f32: None, cb_h: None, w_f16: Some(w_f16), bytes })
        }
    }
}

impl TensorCrystalEngine {
    pub fn load(
        ckpt: &JinaFp16Checkpoint,
        q_layers: &[(QuantizedLinear, QuantizedLinear, QuantizedLinear, QuantizedLinear, QuantizedLinear, QuantizedLinear, QuantizedLinear)],
        fp16_layers: &[F32LayerWeights],
        rot_768: &SignedBlockHadamard,
        rot_3072: &SignedBlockHadamard,
        mode: GpuArithMode,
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

        let mut stream: CudaStream = ptr::null_mut();
        unsafe { check((api.cuda_stream_create_with_flags)(&mut stream, CUDA_STREAM_NON_BLOCKING), "streamCreate")?; }

        let cb = unsafe {
            let cudart = Library::new("cudart64_12.dll").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?;
            let cublas = Library::new("cublas64_12.dll").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?;
            let cublas_create: unsafe extern "C" fn(*mut CublasHandle) -> c_int = *cublas.get(b"cublasCreate_v2\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?;
            let cublas_set_stream: unsafe extern "C" fn(CublasHandle, CudaStream) -> c_int = *cublas.get(b"cublasSetStream_v2\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?;
            let cublas_set_ws: unsafe extern "C" fn(CublasHandle, *mut c_void, usize) -> c_int = *cublas.get(b"cublasSetWorkspace_v2\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?;
            let mut h: CublasHandle = ptr::null_mut();
            let rc = cublas_create(&mut h);
            if rc != 0 { return Err(CrystallisCudaError::Cuda(format!("cublasCreate={rc}"))); }
            check(cublas_set_stream(h, stream), "cublasSetStream")?;
            let ws_bytes = if matches!(mode, GpuArithMode::G2ReconCublas | GpuArithMode::G2BakedCublas | GpuArithMode::G3ProjLocal) { 8 << 20 } else { 4096 };
            let ws = DevBuf::alloc(Arc::clone(&api), ws_bytes)?;
            if ws_bytes >= (1 << 20) { check(cublas_set_ws(h, ws.ptr, ws.bytes), "cublasSetWs")?; }
            CublasApi {
                handle: h, _ws: ws,
                event_create: *cudart.get(b"cudaEventCreate\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                event_record: *cudart.get(b"cudaEventRecord\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                event_sync: *cudart.get(b"cudaEventSynchronize\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                event_elapsed: *cudart.get(b"cudaEventElapsedTime\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                event_destroy: *cudart.get(b"cudaEventDestroy\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                cublas_destroy: *cublas.get(b"cublasDestroy_v2\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                cublas_gemm_ex: *cublas.get(b"cublasGemmEx\0").map_err(|e| CrystallisCudaError::Cuda(e.to_string()))?,
                _cublas: cublas, _cudart: cudart,
            }
        };

        let mod_donor = load_mod(&api, CRYSTALLIS_CUDA_SRC, sm, &[], ptx_cache_dir, "tc_donor")?;
        let mod_mma_small = load_mod(&api, ARITH_SRC, sm, &["WM=1", "NT=1", "NWARP=4", "LAYOUT=1", "SCALE_AFTER=1", "SPLITK=1"], ptx_cache_dir, "tc_mma_sm")?;
        let mod_mma_large = load_mod(&api, ARITH_SRC, sm, &["WM=2", "NT=2", "NWARP=4", "LAYOUT=1", "SCALE_AFTER=1", "SPLITK=1"], ptx_cache_dir, "tc_mma_lg")?;
        let mod_unrot = load_mod(&api, UNROT_NORM_SRC, sm, &[], ptx_cache_dir, "tc_unrot")?;

        let get_fn = |m: CuModule, name: &CStr| -> Result<CuFunction, CrystallisCudaError> {
            let mut f: CuFunction = ptr::null_mut();
            unsafe { check((api.cu_module_get_function)(&mut f, m, name.as_ptr()), "getFn")?; }
            Ok(f)
        };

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
            let qkv = upload_rep(&api, &[q, k, v], rot_768, mode)?;
            let o_mat = upload_rep(&api, &[o], rot_768, mode)?;
            let gate_up = upload_rep(&api, &[g, u], rot_768, mode)?;
            let down = upload_rep(&api, &[d], rot_3072, mode)?;
            trunk_weight_vram_bytes += in_norm.bytes + post_norm.bytes + qkv.bytes + o_mat.bytes + gate_up.bytes + down.bytes;
            layers.push(TcLayer { in_norm, post_norm, qkv, o: o_mat, gate_up, down });
        }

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
        let d_proj_tmp = if matches!(mode, GpuArithMode::G3ProjLocal) {
            Some(DevBuf::alloc(Arc::clone(&api), (INTERMEDIATE_SIZE * 2) * HIDDEN_SIZE * 2)?)
        } else { None };
        let workspace_vram_bytes = d_flat_ids.bytes + d_pos_ids.bytes + d_seq_of_tok.bytes + d_cu_seqlens.bytes
            + d_residual.bytes + d_normed_rot.bytes + d_qkv.bytes + d_attn_out.bytes
            + d_mlp_mid.bytes + d_gate_up.bytes + d_out_f32.bytes
            + d_proj_tmp.as_ref().map(|b| b.bytes).unwrap_or(0)
            + cb._ws.bytes;

        let h_flat_ids = Pinned::alloc(Arc::clone(&api), DEFAULT_WS_TOKENS)?;
        let h_pos_ids = Pinned::alloc(Arc::clone(&api), DEFAULT_WS_TOKENS)?;
        let h_seq_of_tok = Pinned::alloc(Arc::clone(&api), DEFAULT_WS_TOKENS)?;
        let h_cu_seqlens = Pinned::alloc(Arc::clone(&api), 257)?;
        let h_residual = Pinned::alloc(Arc::clone(&api), DEFAULT_WS_TOKENS * HIDDEN_SIZE)?;
        let h_out_f32 = Pinned::alloc(Arc::clone(&api), 256 * HIDDEN_SIZE)?;

        let (free_after, _) = api.free_and_total_vram();
        let telemetry = GpuVramTelemetry {
            placement: format!("{}:{}", mode.label(), match placement {
                GpuEmbedPlacement::DeviceResidentF16 => "device",
                GpuEmbedPlacement::HostPinnedAsyncF16 => "host_pinned",
            }),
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
            fn_emb_nrm_fwht: get_fn(mod_donor, c"crystallis_embed_rmsnorm_fwht256")?,
            fn_hostemb_nrm_fwht: get_fn(mod_donor, c"crystallis_hostemb_rmsnorm_fwht256")?,
            fn_hostemb_nrm_only: get_fn(mod_unrot, c"crystallis_hostemb_rmsnorm_only")?,
            fn_signs_fwht: get_fn(mod_donor, c"crystallis_signs_fwht256")?,
            fn_skip_nrm_fwht: get_fn(mod_donor, c"crystallis_skip_rmsnorm_fwht256")?,
            fn_skip_nrm_only: get_fn(mod_unrot, c"crystallis_skip_rmsnorm_only")?,
            fn_q4_simt: get_fn(mod_donor, c"crystallis_q4_soa_gemm_f16")?,
            fn_decode_f16: get_fn(mod_mma_small, c"crystallis_decode_to_f16")?,
            fn_mma_small: get_fn(mod_mma_small, c"crystallis_q4_mma")?,
            fn_mma_large: get_fn(mod_mma_large, c"crystallis_q4_mma")?,
            fn_rope: get_fn(mod_donor, c"rope_qk_inplace")?,
            fn_flash: get_fn(mod_donor, c"varlen_flash_attn")?,
            fn_swiglu: get_fn(mod_donor, c"fused_swiglu")?,
            fn_final: get_fn(mod_donor, c"final_pool_mrl_l2norm")?,
            api, cb, mode, placement, mod_donor, mod_mma_small, mod_mma_large, mod_unrot,
            embed_dev, embed_host, cos_cache, sin_cache, final_norm, signs_768, signs_3072,
            layers, stream, graphs: HashMap::new(),
            d_flat_ids, d_pos_ids, d_seq_of_tok, d_cu_seqlens, d_residual, d_normed_rot,
            d_qkv, d_attn_out, d_mlp_mid, d_gate_up, d_out_f32, d_proj_tmp,
            h_flat_ids, h_pos_ids, h_seq_of_tok, h_cu_seqlens, h_residual, h_out_f32, telemetry,
        })
    }

    unsafe fn run_proj(&self, mat: &MatrixRep, x: u64, y: u64, m: usize, out_dim: usize, in_dim: usize) -> Result<(), CrystallisCudaError> {
        match self.mode {
            GpuArithMode::G1Simt => {
                let mut pw = mat.w_soa.as_ref().unwrap().u64();
                let mut psc = mat.w_sc.as_ref().unwrap().u64();
                let mut pc = mat.cents_f32.as_ref().unwrap().u64();
                let mut px = x; let mut py = y;
                let (mut mi, mut ni, mut ki) = (m as c_int, out_dim as c_int, in_dim as c_int);
                let mut args: [*mut c_void; 8] = [
                    ptr::addr_of_mut!(pw).cast(), ptr::addr_of_mut!(psc).cast(), ptr::addr_of_mut!(pc).cast(),
                    ptr::addr_of_mut!(px).cast(), ptr::addr_of_mut!(py).cast(),
                    ptr::addr_of_mut!(mi).cast(), ptr::addr_of_mut!(ni).cast(), ptr::addr_of_mut!(ki).cast(),
                ];
                check((self.api.cu_launch_kernel)(self.fn_q4_simt, out_dim.div_ceil(4) as c_uint, m.div_ceil(8) as c_uint, 1, 128, 1, 1, 0, self.stream, args.as_mut_ptr(), ptr::null_mut()), "g1_proj")
            }
            GpuArithMode::G5TensorCrystal => {
                let mut pw = mat.w_frag.as_ref().unwrap().u64();
                let mut psc = mat.w_sc.as_ref().unwrap().u64();
                let mut pcb = mat.cb_h.as_ref().unwrap().u64();
                let mut px = x; let mut py = y; let mut pp = 0u64;
                let (mut mi, mut ni, mut ki) = (m as c_int, out_dim as c_int, in_dim as c_int);
                let mut args: [*mut c_void; 9] = [
                    ptr::addr_of_mut!(pw).cast(), ptr::addr_of_mut!(psc).cast(), ptr::addr_of_mut!(pcb).cast(),
                    ptr::addr_of_mut!(px).cast(), ptr::addr_of_mut!(py).cast(), ptr::addr_of_mut!(pp).cast(),
                    ptr::addr_of_mut!(mi).cast(), ptr::addr_of_mut!(ni).cast(), ptr::addr_of_mut!(ki).cast(),
                ];
                let (fn_m, tm, tn) = if m <= 32 { (self.fn_mma_small, 16usize, 32usize) } else { (self.fn_mma_large, 32usize, 64usize) };
                check((self.api.cu_launch_kernel)(fn_m, out_dim.div_ceil(tn) as c_uint, m.div_ceil(tm) as c_uint, 1, 128, 1, 1, 0, self.stream, args.as_mut_ptr(), ptr::null_mut()), "g5_mma")
            }
            GpuArithMode::G2ReconCublas | GpuArithMode::G2BakedCublas => {
                let w = mat.w_f16.as_ref().unwrap().ptr;
                self.cublas_f16(w, x as usize as *const c_void, y as usize as *mut c_void, m, out_dim, in_dim)
            }
            GpuArithMode::G3ProjLocal => {
                let tmp = self.d_proj_tmp.as_ref().unwrap();
                let mut pw = mat.w_soa.as_ref().unwrap().u64();
                let mut psc = mat.w_sc.as_ref().unwrap().u64();
                let mut pc = mat.cents_f32.as_ref().unwrap().u64();
                let mut po = tmp.u64();
                let (mut ni, mut ki) = (out_dim as c_int, in_dim as c_int);
                let mut args: [*mut c_void; 6] = [
                    ptr::addr_of_mut!(pw).cast(), ptr::addr_of_mut!(psc).cast(), ptr::addr_of_mut!(pc).cast(),
                    ptr::addr_of_mut!(po).cast(), ptr::addr_of_mut!(ni).cast(), ptr::addr_of_mut!(ki).cast(),
                ];
                let tot = (in_dim / 256) * out_dim * 32;
                check((self.api.cu_launch_kernel)(self.fn_decode_f16, tot.div_ceil(256) as c_uint, 1, 1, 256, 1, 1, 0, self.stream, args.as_mut_ptr(), ptr::null_mut()), "g3_dec")?;
                self.cublas_f16(tmp.ptr, x as usize as *const c_void, y as usize as *mut c_void, m, out_dim, in_dim)
            }
        }
    }

    unsafe fn cublas_f16(&self, w16: *const c_void, x: *const c_void, y: *mut c_void, m: usize, n: usize, k: usize) -> Result<(), CrystallisCudaError> {
        let alpha = 1.0f32;
        let beta = 0.0f32;
        let rc = (self.cb.cublas_gemm_ex)(
            self.cb.handle, CUBLAS_OP_T, CUBLAS_OP_N, n as c_int, m as c_int, k as c_int,
            (&alpha as *const f32).cast(), w16, CUDA_R_16F, k as c_int, x, CUDA_R_16F, k as c_int,
            (&beta as *const f32).cast(), y, CUDA_R_16F, n as c_int, CUBLAS_COMPUTE_32F, CUBLAS_GEMM_DEFAULT_TENSOR_OP,
        );
        if rc != 0 { return Err(CrystallisCudaError::Cuda(format!("cublasGemmEx={rc}"))); }
        Ok(())
    }

    fn stage_inputs(&mut self, seqs: &[&[u32]], use_cuda_graph: bool) -> Result<(usize, usize, Option<usize>), CrystallisCudaError> {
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
        Ok((batch_len, t_exec, graph_t))
    }

    pub fn run_varlen(&mut self, seqs: &[&[u32]], target_dim: usize, use_cuda_graph: bool) -> Result<Vec<f32>, CrystallisCudaError> {
        let (batch_len, t_exec, graph_t) = self.stage_inputs(seqs, use_cuda_graph)?;
        let out_elems = batch_len * target_dim;
        unsafe {
            if let Some(tc) = graph_t {
                let key = (batch_len, tc, target_dim);
                let exec = if let Some(&e) = self.graphs.get(&key) { e } else {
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

    /// Runs un-graphed with per-stage CUDA event timers across all 12 layers.
    pub fn run_varlen_attributed(&mut self, seqs: &[&[u32]], target_dim: usize) -> Result<(Vec<f32>, StageAttributionMs), CrystallisCudaError> {
        let (batch_len, t_exec, _) = self.stage_inputs(seqs, false)?;
        let mut att = StageAttributionMs::default();
        unsafe {
            let (mut e0, mut e1): (CudaEvent, CudaEvent) = (ptr::null_mut(), ptr::null_mut());
            check((self.cb.event_create)(&mut e0), "ev0")?;
            check((self.cb.event_create)(&mut e1), "ev1")?;
            let time_step = |acc: &mut f64, f: &mut dyn FnMut() -> Result<(), CrystallisCudaError>| -> Result<(), CrystallisCudaError> {
                check((self.cb.event_record)(e0, self.stream), "rec0")?;
                f()?;
                check((self.cb.event_record)(e1, self.stream), "rec1")?;
                check((self.cb.event_sync)(e1), "sync")?;
                let mut ms = 0f32;
                check((self.cb.event_elapsed)(&mut ms, e0, e1), "el")?;
                *acc += ms as f64;
                Ok(())
            };
            let s = self.stream;
            let unrot = matches!(self.mode, GpuArithMode::G2BakedCublas);
            let mut p_pos = self.d_pos_ids.u64(); let mut p_sot = self.d_seq_of_tok.u64(); let mut p_cu = self.d_cu_seqlens.u64();
            let mut p_cos = self.cos_cache.u64(); let mut p_sin = self.sin_cache.u64();
            let mut p_res = self.d_residual.u64(); let mut p_nrm = self.d_normed_rot.u64();
            let mut p_qkv = self.d_qkv.u64(); let mut p_attn = self.d_attn_out.u64();
            let mut p_mid = self.d_mlp_mid.u64(); let mut p_gu = self.d_gate_up.u64();
            let mut p_out = self.d_out_f32.u64(); let mut p_s768 = self.signs_768.u64(); let mut p_s3072 = self.signs_3072.u64();
            let (mut t_i, mut b_i, mut td_i) = (t_exec as c_int, batch_len as c_int, target_dim as c_int);
            let (mut eps, mut scale) = (RMS_EPS, ATTN_SCALE);
            let (mut h768_i, mut h3072_i) = (HIDDEN_SIZE as c_int, INTERMEDIATE_SIZE as c_int);

            time_step(&mut att.h2d_embed_norm_fwht_ms, &mut || {
                check((self.api.cuda_memcpy_async)(self.d_pos_ids.ptr, self.h_pos_ids.ptr.cast(), t_exec * 4, CUDA_MEMCPY_HOST_TO_DEVICE, s), "pos")?;
                check((self.api.cuda_memcpy_async)(self.d_seq_of_tok.ptr, self.h_seq_of_tok.ptr.cast(), t_exec * 4, CUDA_MEMCPY_HOST_TO_DEVICE, s), "sot")?;
                check((self.api.cuda_memcpy_async)(self.d_cu_seqlens.ptr, self.h_cu_seqlens.ptr.cast(), (batch_len + 1) * 4, CUDA_MEMCPY_HOST_TO_DEVICE, s), "cu")?;
                let mut p_n0 = self.layers[0].in_norm.u64();
                match self.placement {
                    GpuEmbedPlacement::DeviceResidentF16 => {
                        check((self.api.cuda_memcpy_async)(self.d_flat_ids.ptr, self.h_flat_ids.ptr.cast(), t_exec * 4, CUDA_MEMCPY_HOST_TO_DEVICE, s), "ids")?;
                        let mut p_ids = self.d_flat_ids.u64();
                        let mut p_emb = self.embed_dev.as_ref().unwrap().u64();
                        let mut args: [*mut c_void; 8] = [ptr::addr_of_mut!(p_ids).cast(), ptr::addr_of_mut!(p_emb).cast(), ptr::addr_of_mut!(p_n0).cast(), ptr::addr_of_mut!(p_s768).cast(), ptr::addr_of_mut!(p_res).cast(), ptr::addr_of_mut!(p_nrm).cast(), ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(eps).cast()];
                        check((self.api.cu_launch_kernel)(self.fn_emb_nrm_fwht, t_exec as c_uint, 1, 1, 256, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "emb")
                    }
                    GpuEmbedPlacement::HostPinnedAsyncF16 => {
                        check((self.api.cuda_memcpy_async)(self.d_residual.ptr, self.h_residual.ptr.cast(), t_exec * HIDDEN_SIZE * 2, CUDA_MEMCPY_HOST_TO_DEVICE, s), "hostemb")?;
                        if unrot {
                            let mut args: [*mut c_void; 5] = [ptr::addr_of_mut!(p_res).cast(), ptr::addr_of_mut!(p_n0).cast(), ptr::addr_of_mut!(p_nrm).cast(), ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(eps).cast()];
                            check((self.api.cu_launch_kernel)(self.fn_hostemb_nrm_only, t_exec as c_uint, 1, 1, 256, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "h_only")
                        } else {
                            let mut args: [*mut c_void; 6] = [ptr::addr_of_mut!(p_res).cast(), ptr::addr_of_mut!(p_n0).cast(), ptr::addr_of_mut!(p_s768).cast(), ptr::addr_of_mut!(p_nrm).cast(), ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(eps).cast()];
                            check((self.api.cu_launch_kernel)(self.fn_hostemb_nrm_fwht, t_exec as c_uint, 1, 1, 256, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "h_fwht")
                        }
                    }
                }
            })?;

            for l in 0..NUM_LAYERS {
                let lw = &self.layers[l];
                time_step(&mut att.proj_qkv_ms, &mut || self.run_proj(&lw.qkv, p_nrm, p_qkv, t_exec, HIDDEN_SIZE * 3, HIDDEN_SIZE))?;
                time_step(&mut att.rope_flash_ms, &mut || {
                    let mut args: [*mut c_void; 5] = [ptr::addr_of_mut!(p_qkv).cast(), ptr::addr_of_mut!(p_pos).cast(), ptr::addr_of_mut!(p_cos).cast(), ptr::addr_of_mut!(p_sin).cast(), ptr::addr_of_mut!(t_i).cast()];
                    check((self.api.cu_launch_kernel)(self.fn_rope, t_exec as c_uint, NUM_HEADS as c_uint, 1, 64, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "rope")?;
                    let mut args_a: [*mut c_void; 6] = [ptr::addr_of_mut!(p_qkv).cast(), ptr::addr_of_mut!(p_sot).cast(), ptr::addr_of_mut!(p_cu).cast(), ptr::addr_of_mut!(p_attn).cast(), ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(scale).cast()];
                    check((self.api.cu_launch_kernel)(self.fn_flash, t_exec as c_uint, 3, 1, 128, 1, 1, 0, s, args_a.as_mut_ptr(), ptr::null_mut()), "flash")
                })?;
                if !unrot {
                    time_step(&mut att.fwht_o_ms, &mut || {
                        let mut args_r: [*mut c_void; 4] = [ptr::addr_of_mut!(p_attn).cast(), ptr::addr_of_mut!(p_s768).cast(), ptr::addr_of_mut!(p_nrm).cast(), ptr::addr_of_mut!(h768_i).cast()];
                        check((self.api.cu_launch_kernel)(self.fn_signs_fwht, t_exec as c_uint, 3, 1, 128, 1, 1, 0, s, args_r.as_mut_ptr(), ptr::null_mut()), "fwht_o")
                    })?;
                }
                let o_in = if unrot { p_attn } else { p_nrm };
                time_step(&mut att.proj_o_ms, &mut || self.run_proj(&lw.o, o_in, p_qkv, t_exec, HIDDEN_SIZE, HIDDEN_SIZE))?;
                time_step(&mut att.skip_norm_fwht_ms, &mut || {
                    let mut p_post = lw.post_norm.u64();
                    if unrot {
                        let mut args: [*mut c_void; 6] = [ptr::addr_of_mut!(p_res).cast(), ptr::addr_of_mut!(p_qkv).cast(), ptr::addr_of_mut!(p_post).cast(), ptr::addr_of_mut!(p_nrm).cast(), ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(eps).cast()];
                        check((self.api.cu_launch_kernel)(self.fn_skip_nrm_only, t_exec as c_uint, 1, 1, 256, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "skip_only")
                    } else {
                        let mut args: [*mut c_void; 7] = [ptr::addr_of_mut!(p_res).cast(), ptr::addr_of_mut!(p_qkv).cast(), ptr::addr_of_mut!(p_post).cast(), ptr::addr_of_mut!(p_s768).cast(), ptr::addr_of_mut!(p_nrm).cast(), ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(eps).cast()];
                        check((self.api.cu_launch_kernel)(self.fn_skip_nrm_fwht, t_exec as c_uint, 1, 1, 256, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "skip_fwht")
                    }
                })?;
                time_step(&mut att.proj_gate_up_ms, &mut || self.run_proj(&lw.gate_up, p_nrm, p_gu, t_exec, INTERMEDIATE_SIZE * 2, HIDDEN_SIZE))?;
                time_step(&mut att.swiglu_ms, &mut || {
                    let mut args_s: [*mut c_void; 3] = [ptr::addr_of_mut!(p_gu).cast(), ptr::addr_of_mut!(p_mid).cast(), ptr::addr_of_mut!(t_i).cast()];
                    check((self.api.cu_launch_kernel)(self.fn_swiglu, t_exec as c_uint, 12, 1, 256, 1, 1, 0, s, args_s.as_mut_ptr(), ptr::null_mut()), "swiglu")
                })?;
                if !unrot {
                    time_step(&mut att.fwht_down_ms, &mut || {
                        let mut args_r: [*mut c_void; 4] = [ptr::addr_of_mut!(p_mid).cast(), ptr::addr_of_mut!(p_s3072).cast(), ptr::addr_of_mut!(p_gu).cast(), ptr::addr_of_mut!(h3072_i).cast()];
                        check((self.api.cu_launch_kernel)(self.fn_signs_fwht, t_exec as c_uint, 12, 1, 128, 1, 1, 0, s, args_r.as_mut_ptr(), ptr::null_mut()), "fwht_d")
                    })?;
                }
                let d_in = if unrot { p_mid } else { p_gu };
                time_step(&mut att.proj_down_ms, &mut || self.run_proj(&lw.down, d_in, p_qkv, t_exec, HIDDEN_SIZE, INTERMEDIATE_SIZE))?;
                if l + 1 < NUM_LAYERS {
                    time_step(&mut att.skip_norm_fwht_ms, &mut || {
                        let mut p_next = self.layers[l + 1].in_norm.u64();
                        if unrot {
                            let mut args: [*mut c_void; 6] = [ptr::addr_of_mut!(p_res).cast(), ptr::addr_of_mut!(p_qkv).cast(), ptr::addr_of_mut!(p_next).cast(), ptr::addr_of_mut!(p_nrm).cast(), ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(eps).cast()];
                            check((self.api.cu_launch_kernel)(self.fn_skip_nrm_only, t_exec as c_uint, 1, 1, 256, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "skip_n_only")
                        } else {
                            let mut args: [*mut c_void; 7] = [ptr::addr_of_mut!(p_res).cast(), ptr::addr_of_mut!(p_qkv).cast(), ptr::addr_of_mut!(p_next).cast(), ptr::addr_of_mut!(p_s768).cast(), ptr::addr_of_mut!(p_nrm).cast(), ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(eps).cast()];
                            check((self.api.cu_launch_kernel)(self.fn_skip_nrm_fwht, t_exec as c_uint, 1, 1, 256, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "skip_n_fwht")
                        }
                    })?;
                } else {
                    time_step(&mut att.final_pool_d2h_ms, &mut || {
                        let mut p_fin = self.final_norm.u64();
                        let mut args: [*mut c_void; 8] = [ptr::addr_of_mut!(p_res).cast(), ptr::addr_of_mut!(p_qkv).cast(), ptr::addr_of_mut!(p_fin).cast(), ptr::addr_of_mut!(p_cu).cast(), ptr::addr_of_mut!(p_out).cast(), ptr::addr_of_mut!(b_i).cast(), ptr::addr_of_mut!(td_i).cast(), ptr::addr_of_mut!(eps).cast()];
                        check((self.api.cu_launch_kernel)(self.fn_final, batch_len as c_uint, 1, 1, 256, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "final")?;
                        check((self.api.cuda_memcpy_async)(self.h_out_f32.ptr.cast(), self.d_out_f32.ptr, batch_len * target_dim * 4, CUDA_MEMCPY_DEVICE_TO_HOST, s), "d2h")
                    })?;
                }
            }
            let _ = (self.cb.event_destroy)(e0);
            let _ = (self.cb.event_destroy)(e1);
            att.total_sum_ms = att.h2d_embed_norm_fwht_ms + att.proj_qkv_ms + att.rope_flash_ms
                + att.fwht_o_ms + att.proj_o_ms + att.skip_norm_fwht_ms + att.proj_gate_up_ms
                + att.swiglu_ms + att.fwht_down_ms + att.proj_down_ms + att.final_pool_d2h_ms;
            Ok((self.h_out_f32.slice(batch_len * target_dim).to_vec(), att))
        }
    }

    unsafe fn record_pass(&self, t_exec: usize, batch_len: usize, target_dim: usize) -> Result<(), CrystallisCudaError> {
        let s = self.stream;
        let unrot = matches!(self.mode, GpuArithMode::G2BakedCublas);
        check((self.api.cuda_memcpy_async)(self.d_pos_ids.ptr, self.h_pos_ids.ptr.cast(), t_exec * 4, CUDA_MEMCPY_HOST_TO_DEVICE, s), "H2D pos")?;
        check((self.api.cuda_memcpy_async)(self.d_seq_of_tok.ptr, self.h_seq_of_tok.ptr.cast(), t_exec * 4, CUDA_MEMCPY_HOST_TO_DEVICE, s), "H2D sot")?;
        check((self.api.cuda_memcpy_async)(self.d_cu_seqlens.ptr, self.h_cu_seqlens.ptr.cast(), (batch_len + 1) * 4, CUDA_MEMCPY_HOST_TO_DEVICE, s), "H2D cu")?;

        let mut p_pos = self.d_pos_ids.u64(); let mut p_sot = self.d_seq_of_tok.u64(); let mut p_cu = self.d_cu_seqlens.u64();
        let mut p_cos = self.cos_cache.u64(); let mut p_sin = self.sin_cache.u64();
        let mut p_res = self.d_residual.u64(); let mut p_nrm = self.d_normed_rot.u64();
        let mut p_qkv = self.d_qkv.u64(); let mut p_attn = self.d_attn_out.u64();
        let mut p_mid = self.d_mlp_mid.u64(); let mut p_gu = self.d_gate_up.u64();
        let mut p_out = self.d_out_f32.u64(); let mut p_s768 = self.signs_768.u64(); let mut p_s3072 = self.signs_3072.u64();
        let (mut t_i, mut b_i, mut td_i) = (t_exec as c_int, batch_len as c_int, target_dim as c_int);
        let (mut eps, mut scale) = (RMS_EPS, ATTN_SCALE);
        let (mut h768_i, mut h3072_i) = (HIDDEN_SIZE as c_int, INTERMEDIATE_SIZE as c_int);

        let mut p_norm0 = self.layers[0].in_norm.u64();
        match self.placement {
            GpuEmbedPlacement::DeviceResidentF16 => {
                check((self.api.cuda_memcpy_async)(self.d_flat_ids.ptr, self.h_flat_ids.ptr.cast(), t_exec * 4, CUDA_MEMCPY_HOST_TO_DEVICE, s), "H2D ids")?;
                let mut p_ids = self.d_flat_ids.u64();
                let mut p_emb = self.embed_dev.as_ref().unwrap().u64();
                let mut args: [*mut c_void; 8] = [ptr::addr_of_mut!(p_ids).cast(), ptr::addr_of_mut!(p_emb).cast(), ptr::addr_of_mut!(p_norm0).cast(), ptr::addr_of_mut!(p_s768).cast(), ptr::addr_of_mut!(p_res).cast(), ptr::addr_of_mut!(p_nrm).cast(), ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(eps).cast()];
                check((self.api.cu_launch_kernel)(self.fn_emb_nrm_fwht, t_exec as c_uint, 1, 1, 256, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "emb_nrm_fwht")?;
            }
            GpuEmbedPlacement::HostPinnedAsyncF16 => {
                check((self.api.cuda_memcpy_async)(self.d_residual.ptr, self.h_residual.ptr.cast(), t_exec * HIDDEN_SIZE * 2, CUDA_MEMCPY_HOST_TO_DEVICE, s), "H2D hostemb")?;
                if unrot {
                    let mut args: [*mut c_void; 5] = [ptr::addr_of_mut!(p_res).cast(), ptr::addr_of_mut!(p_norm0).cast(), ptr::addr_of_mut!(p_nrm).cast(), ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(eps).cast()];
                    check((self.api.cu_launch_kernel)(self.fn_hostemb_nrm_only, t_exec as c_uint, 1, 1, 256, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "hostemb_only")?;
                } else {
                    let mut args: [*mut c_void; 6] = [ptr::addr_of_mut!(p_res).cast(), ptr::addr_of_mut!(p_norm0).cast(), ptr::addr_of_mut!(p_s768).cast(), ptr::addr_of_mut!(p_nrm).cast(), ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(eps).cast()];
                    check((self.api.cu_launch_kernel)(self.fn_hostemb_nrm_fwht, t_exec as c_uint, 1, 1, 256, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "hostemb_fwht")?;
                }
            }
        }

        for l in 0..NUM_LAYERS {
            let lw = &self.layers[l];
            self.run_proj(&lw.qkv, p_nrm, p_qkv, t_exec, HIDDEN_SIZE * 3, HIDDEN_SIZE)?;
            let mut args: [*mut c_void; 5] = [ptr::addr_of_mut!(p_qkv).cast(), ptr::addr_of_mut!(p_pos).cast(), ptr::addr_of_mut!(p_cos).cast(), ptr::addr_of_mut!(p_sin).cast(), ptr::addr_of_mut!(t_i).cast()];
            check((self.api.cu_launch_kernel)(self.fn_rope, t_exec as c_uint, NUM_HEADS as c_uint, 1, 64, 1, 1, 0, s, args.as_mut_ptr(), ptr::null_mut()), "rope")?;
            let mut args_a: [*mut c_void; 6] = [ptr::addr_of_mut!(p_qkv).cast(), ptr::addr_of_mut!(p_sot).cast(), ptr::addr_of_mut!(p_cu).cast(), ptr::addr_of_mut!(p_attn).cast(), ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(scale).cast()];
            check((self.api.cu_launch_kernel)(self.fn_flash, t_exec as c_uint, 3, 1, 128, 1, 1, 0, s, args_a.as_mut_ptr(), ptr::null_mut()), "flash")?;
            if !unrot {
                let mut args_r: [*mut c_void; 4] = [ptr::addr_of_mut!(p_attn).cast(), ptr::addr_of_mut!(p_s768).cast(), ptr::addr_of_mut!(p_nrm).cast(), ptr::addr_of_mut!(h768_i).cast()];
                check((self.api.cu_launch_kernel)(self.fn_signs_fwht, t_exec as c_uint, 3, 1, 128, 1, 1, 0, s, args_r.as_mut_ptr(), ptr::null_mut()), "fwht_o")?;
            }
            self.run_proj(&lw.o, if unrot { p_attn } else { p_nrm }, p_qkv, t_exec, HIDDEN_SIZE, HIDDEN_SIZE)?;
            let mut p_post = lw.post_norm.u64();
            if unrot {
                let mut args_sk: [*mut c_void; 6] = [ptr::addr_of_mut!(p_res).cast(), ptr::addr_of_mut!(p_qkv).cast(), ptr::addr_of_mut!(p_post).cast(), ptr::addr_of_mut!(p_nrm).cast(), ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(eps).cast()];
                check((self.api.cu_launch_kernel)(self.fn_skip_nrm_only, t_exec as c_uint, 1, 1, 256, 1, 1, 0, s, args_sk.as_mut_ptr(), ptr::null_mut()), "skip_only")?;
            } else {
                let mut args_sk: [*mut c_void; 7] = [ptr::addr_of_mut!(p_res).cast(), ptr::addr_of_mut!(p_qkv).cast(), ptr::addr_of_mut!(p_post).cast(), ptr::addr_of_mut!(p_s768).cast(), ptr::addr_of_mut!(p_nrm).cast(), ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(eps).cast()];
                check((self.api.cu_launch_kernel)(self.fn_skip_nrm_fwht, t_exec as c_uint, 1, 1, 256, 1, 1, 0, s, args_sk.as_mut_ptr(), ptr::null_mut()), "skip_fwht")?;
            }
            self.run_proj(&lw.gate_up, p_nrm, p_gu, t_exec, INTERMEDIATE_SIZE * 2, HIDDEN_SIZE)?;
            let mut args_s: [*mut c_void; 3] = [ptr::addr_of_mut!(p_gu).cast(), ptr::addr_of_mut!(p_mid).cast(), ptr::addr_of_mut!(t_i).cast()];
            check((self.api.cu_launch_kernel)(self.fn_swiglu, t_exec as c_uint, 12, 1, 256, 1, 1, 0, s, args_s.as_mut_ptr(), ptr::null_mut()), "swiglu")?;
            if !unrot {
                let mut args_r: [*mut c_void; 4] = [ptr::addr_of_mut!(p_mid).cast(), ptr::addr_of_mut!(p_s3072).cast(), ptr::addr_of_mut!(p_gu).cast(), ptr::addr_of_mut!(h3072_i).cast()];
                check((self.api.cu_launch_kernel)(self.fn_signs_fwht, t_exec as c_uint, 12, 1, 128, 1, 1, 0, s, args_r.as_mut_ptr(), ptr::null_mut()), "fwht_down")?;
            }
            self.run_proj(&lw.down, if unrot { p_mid } else { p_gu }, p_qkv, t_exec, HIDDEN_SIZE, INTERMEDIATE_SIZE)?;
            if l + 1 < NUM_LAYERS {
                let mut p_next = self.layers[l + 1].in_norm.u64();
                if unrot {
                    let mut args_sk: [*mut c_void; 6] = [ptr::addr_of_mut!(p_res).cast(), ptr::addr_of_mut!(p_qkv).cast(), ptr::addr_of_mut!(p_next).cast(), ptr::addr_of_mut!(p_nrm).cast(), ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(eps).cast()];
                    check((self.api.cu_launch_kernel)(self.fn_skip_nrm_only, t_exec as c_uint, 1, 1, 256, 1, 1, 0, s, args_sk.as_mut_ptr(), ptr::null_mut()), "skip_n_only")?;
                } else {
                    let mut args_sk: [*mut c_void; 7] = [ptr::addr_of_mut!(p_res).cast(), ptr::addr_of_mut!(p_qkv).cast(), ptr::addr_of_mut!(p_next).cast(), ptr::addr_of_mut!(p_s768).cast(), ptr::addr_of_mut!(p_nrm).cast(), ptr::addr_of_mut!(t_i).cast(), ptr::addr_of_mut!(eps).cast()];
                    check((self.api.cu_launch_kernel)(self.fn_skip_nrm_fwht, t_exec as c_uint, 1, 1, 256, 1, 1, 0, s, args_sk.as_mut_ptr(), ptr::null_mut()), "skip_n_fwht")?;
                }
            } else {
                let mut p_fin = self.final_norm.u64();
                let mut args_f: [*mut c_void; 8] = [ptr::addr_of_mut!(p_res).cast(), ptr::addr_of_mut!(p_qkv).cast(), ptr::addr_of_mut!(p_fin).cast(), ptr::addr_of_mut!(p_cu).cast(), ptr::addr_of_mut!(p_out).cast(), ptr::addr_of_mut!(b_i).cast(), ptr::addr_of_mut!(td_i).cast(), ptr::addr_of_mut!(eps).cast()];
                check((self.api.cu_launch_kernel)(self.fn_final, batch_len as c_uint, 1, 1, 256, 1, 1, 0, s, args_f.as_mut_ptr(), ptr::null_mut()), "final")?;
            }
        }
        check((self.api.cuda_memcpy_async)(self.h_out_f32.ptr.cast(), self.d_out_f32.ptr, batch_len * target_dim * 4, CUDA_MEMCPY_DEVICE_TO_HOST, s), "D2H out")?;
        Ok(())
    }
}

//! CRYSTALLIS C01 · Arithmetic Observatory (GPU).
//!
//! Primitive projection arms for the frozen packed-Q4 representation:
//!   G1  existing C00 SIMT LUT kernel (`crystallis_q4_soa_gemm_f16`)
//!   G2  persistent same-Q4 reconstructed FP16 weights through cuBLAS (diagnostic control)
//!   G3  projection-local decode of the packed weights into a bounded FP16 temp, then cuBLAS
//!   G4  tile-local FP16 reconstruction + Tensor Core MMA from the existing SoA layout
//!   G5  same MMA core fed by an offline fragment-native weight layout
//! plus scale-before / scale-after and split-K switches.
use super::*;

type CudaEvent = *mut c_void;
type CublasHandle = *mut c_void;

const CUBLAS_OP_N: c_int = 0;
const CUBLAS_OP_T: c_int = 1;
const CUDA_R_16F: c_int = 2;
const CUBLAS_COMPUTE_32F: c_int = 68;
const CUBLAS_GEMM_DEFAULT_TENSOR_OP: c_int = 99;

pub const ARITH_SRC: &str = r#"
typedef unsigned short u16;
typedef unsigned int u32;

__device__ __forceinline__ float h2f(u16 h) { float f; asm("cvt.f32.f16 %0, %1;" : "=f"(f) : "h"(h)); return f; }
__device__ __forceinline__ u16 f2h(float f) { u16 h; asm("cvt.rn.f16.f32 %0, %1;" : "=h"(h) : "f"(f)); return h; }
__device__ __forceinline__ u32 hmul2(u32 a, u32 b) { u32 r; asm("mul.rn.f16x2 %0, %1, %2;" : "=r"(r) : "r"(a), "r"(b)); return r; }

__device__ __forceinline__ void mma16816(float* c, u32 a0, u32 a1, u32 a2, u32 a3, u32 b0, u32 b1) {
    asm volatile("mma.sync.aligned.m16n8k16.row.col.f32.f16.f16.f32 {%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};\n"
        : "+f"(c[0]), "+f"(c[1]), "+f"(c[2]), "+f"(c[3])
        : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0), "r"(b1));
}

#ifndef WM
#define WM 2
#endif
#ifndef NT
#define NT 2
#endif
#ifndef NWARP
#define NWARP 4
#endif
#ifndef LAYOUT
#define LAYOUT 1
#endif
#ifndef SCALE_AFTER
#define SCALE_AFTER 1
#endif
#ifndef SPLITK
#define SPLITK 1
#endif
#define TM (16 * WM)
#define XS 264

// Weights:
//  LAYOUT 0: existing C00 SoA [ng][N][32] u32 words (word u = weights 8u..8u+7, lo nibble first)
//  LAYOUT 1: fragment-native  [ng][N/8][32 lanes][8 u32]; lane = 4*(n%8) + q holds the 32 bytes
//            whose byte j = (ks=j>>1, h=j&1) is the (k,k+1) nibble pair at k = 16*ks + 2*q + 8*h.
extern "C" __global__ void __launch_bounds__(NWARP * 32) crystallis_q4_mma(
    const u32* __restrict__ w, const u16* __restrict__ sc, const u16* __restrict__ cbh,
    const u16* __restrict__ x, u16* __restrict__ y, float* __restrict__ yp,
    int M, int N, int K)
{
    __shared__ __align__(16) u16 xt[TM * XS];
    __shared__ u32 lut[256];
    const int tid = threadIdx.x, lane = tid & 31, warp = tid >> 5;
    const int gid = lane >> 2, tq = lane & 3;
    const int m0 = blockIdx.y * TM;
    const int ntiles = N >> 3;
    const int nt0 = blockIdx.x * (NT * NWARP) + warp * NT;
    const int ng = K >> 8;
    const int g_per = (ng + SPLITK - 1) / SPLITK;
    const int g_lo = blockIdx.z * g_per;
    const int g_hi = min(ng, g_lo + g_per);

    for (int u = tid; u < 256; u += NWARP * 32) lut[u] = (u32)cbh[u & 15] | ((u32)cbh[u >> 4] << 16);

    float acc[WM][NT][4];
#pragma unroll
    for (int a = 0; a < WM; ++a)
#pragma unroll
        for (int b = 0; b < NT; ++b)
#pragma unroll
            for (int c = 0; c < 4; ++c) acc[a][b][c] = 0.f;

    for (int g = g_lo; g < g_hi; ++g) {
        __syncthreads();
        for (int idx = tid; idx < TM * 128; idx += NWARP * 32) {
            int r = idx >> 7, c = idx & 127;
            int gr = m0 + r;
            u32 v = 0;
            if (gr < M) v = *(const u32*)(x + (size_t)gr * K + g * 256 + c * 2);
            *(u32*)(xt + r * XS + c * 2) = v;
        }
        __syncthreads();

#if SCALE_AFTER
        float accg[WM][NT][4];
#pragma unroll
        for (int a = 0; a < WM; ++a)
#pragma unroll
            for (int b = 0; b < NT; ++b)
#pragma unroll
                for (int c = 0; c < 4; ++c) accg[a][b][c] = 0.f;
#endif
#if LAYOUT == 1
        u32 wr[NT][8];
#pragma unroll
        for (int nt = 0; nt < NT; ++nt) {
            int ntc = min(nt0 + nt, ntiles - 1);
            const u32* p = w + (((size_t)g * ntiles + ntc) * 32 + lane) * 8;
#pragma unroll
            for (int i = 0; i < 8; ++i) wr[nt][i] = __ldg(p + i);
        }
#endif
#if !SCALE_AFTER
        u32 s2[NT];
#pragma unroll
        for (int nt = 0; nt < NT; ++nt) {
            int ntc = min(nt0 + nt, ntiles - 1);
            u32 s = (u32)sc[(size_t)g * N + ntc * 8 + gid];
            s2[nt] = s | (s << 16);
        }
#endif
#pragma unroll
        for (int ks = 0; ks < 16; ++ks) {
            u32 a[WM][4];
            int col = ks * 16 + tq * 2;
#pragma unroll
            for (int wm = 0; wm < WM; ++wm) {
                int r0 = wm * 16 + gid;
                a[wm][0] = *(const u32*)(xt + r0 * XS + col);
                a[wm][1] = *(const u32*)(xt + (r0 + 8) * XS + col);
                a[wm][2] = *(const u32*)(xt + r0 * XS + col + 8);
                a[wm][3] = *(const u32*)(xt + (r0 + 8) * XS + col + 8);
            }
#pragma unroll
            for (int nt = 0; nt < NT; ++nt) {
                u32 byte0, byte1;
#if LAYOUT == 1
                u32 word = wr[nt][ks >> 1];
                byte0 = (word >> (8 * ((ks & 1) * 2))) & 255u;
                byte1 = (word >> (8 * ((ks & 1) * 2 + 1))) & 255u;
#else
                int ntc = min(nt0 + nt, ntiles - 1);
                const unsigned char* wb = (const unsigned char*)w + ((size_t)g * N + ntc * 8 + gid) * 128;
                byte0 = __ldg(wb + (2 * ks) * 4 + tq);
                byte1 = __ldg(wb + (2 * ks + 1) * 4 + tq);
#endif
                u32 b0 = lut[byte0], b1 = lut[byte1];
#if !SCALE_AFTER
                b0 = hmul2(b0, s2[nt]);
                b1 = hmul2(b1, s2[nt]);
#endif
#pragma unroll
                for (int wm = 0; wm < WM; ++wm) {
#if SCALE_AFTER
                    mma16816(accg[wm][nt], a[wm][0], a[wm][1], a[wm][2], a[wm][3], b0, b1);
#else
                    mma16816(acc[wm][nt], a[wm][0], a[wm][1], a[wm][2], a[wm][3], b0, b1);
#endif
                }
            }
        }
#if SCALE_AFTER
#pragma unroll
        for (int nt = 0; nt < NT; ++nt) {
            int ntc = min(nt0 + nt, ntiles - 1);
            u32 sraw = *(const u32*)(sc + (size_t)g * N + ntc * 8 + 2 * tq);
            float sA = h2f((u16)(sraw & 0xffffu)), sB = h2f((u16)(sraw >> 16));
#pragma unroll
            for (int wm = 0; wm < WM; ++wm) {
                acc[wm][nt][0] += sA * accg[wm][nt][0];
                acc[wm][nt][1] += sB * accg[wm][nt][1];
                acc[wm][nt][2] += sA * accg[wm][nt][2];
                acc[wm][nt][3] += sB * accg[wm][nt][3];
            }
        }
#endif
    }

#pragma unroll
    for (int nt = 0; nt < NT; ++nt) {
        if (nt0 + nt >= ntiles) continue;
        int n_c = (nt0 + nt) * 8 + 2 * tq;
#pragma unroll
        for (int wm = 0; wm < WM; ++wm) {
            int r0 = m0 + wm * 16 + gid, r1 = r0 + 8;
#if SPLITK == 1
            if (r0 < M) *(u32*)(y + (size_t)r0 * N + n_c) = (u32)f2h(acc[wm][nt][0]) | ((u32)f2h(acc[wm][nt][1]) << 16);
            if (r1 < M) *(u32*)(y + (size_t)r1 * N + n_c) = (u32)f2h(acc[wm][nt][2]) | ((u32)f2h(acc[wm][nt][3]) << 16);
#else
            size_t pb = (size_t)blockIdx.z * M * N;
            if (r0 < M) { yp[pb + (size_t)r0 * N + n_c] = acc[wm][nt][0]; yp[pb + (size_t)r0 * N + n_c + 1] = acc[wm][nt][1]; }
            if (r1 < M) { yp[pb + (size_t)r1 * N + n_c] = acc[wm][nt][2]; yp[pb + (size_t)r1 * N + n_c + 1] = acc[wm][nt][3]; }
#endif
        }
    }
}

extern "C" __global__ void crystallis_splitk_reduce(const float* __restrict__ yp, u16* __restrict__ y, int M, int N, int S) {
    size_t i = blockIdx.x * (size_t)blockDim.x + threadIdx.x;
    size_t tot = (size_t)M * N;
    if (i >= tot) return;
    float s = 0.f;
    for (int z = 0; z < S; ++z) s += yp[(size_t)z * tot + i];
    y[i] = f2h(s);
}

// G3: decode packed SoA Q4 -> FP16 [N, K] (operand = RN_f16(f32(scale) * f32(centroid)))
extern "C" __global__ void crystallis_decode_to_f16(
    const u32* __restrict__ w, const u16* __restrict__ sc, const float* __restrict__ cents,
    u16* __restrict__ out, int N, int K)
{
    size_t idx = blockIdx.x * (size_t)blockDim.x + threadIdx.x;
    size_t total = (size_t)(K >> 8) * N * 32;
    if (idx >= total) return;
    int word = (int)(idx & 31);
    size_t gn = idx >> 5;
    int n = (int)(gn % N);
    int g = (int)(gn / N);
    u32 p = w[idx];
    float s = h2f(sc[gn]);
    u32* o = (u32*)(out + (size_t)n * K + g * 256 + word * 8);
#pragma unroll
    for (int i = 0; i < 4; ++i) {
        u16 lo = f2h(s * cents[(p >> (8 * i)) & 15u]);
        u16 hi = f2h(s * cents[(p >> (8 * i + 4)) & 15u]);
        o[i] = (u32)lo | ((u32)hi << 16);
    }
}
"#;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct MmaCfg {
    pub wm: u32,
    pub nt: u32,
    pub nwarp: u32,
    pub frag_layout: bool,
    pub scale_after: bool,
    pub splitk: u32,
}

impl MmaCfg {
    pub fn tm(&self) -> usize { 16 * self.wm as usize }
    pub fn tn(&self) -> usize { 8 * (self.nt * self.nwarp) as usize }
    pub fn label(&self) -> String {
        format!(
            "mma_{}_{}_wm{}_nt{}_w{}_sk{}",
            if self.frag_layout { "frag" } else { "soa" },
            if self.scale_after { "sA" } else { "sB" },
            self.wm, self.nt, self.nwarp, self.splitk
        )
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Arm {
    G1Simt,
    G2Cublas,
    G3DecodeCublas,
    Mma(MmaCfg),
}

#[derive(Clone, Debug, Serialize)]
pub struct KernelResources {
    pub regs_per_thread: i32,
    pub local_bytes_per_thread: i32,
    pub static_smem_bytes: i32,
    pub max_threads_per_block: i32,
    pub block_threads: i32,
    pub active_blocks_per_sm: i32,
}

#[derive(Clone, Debug, Serialize)]
pub struct DeviceInfo {
    pub name_hint: &'static str,
    pub sm_count: i32,
    pub cc_major: i32,
    pub cc_minor: i32,
    pub regs_per_sm: i32,
    pub max_threads_per_sm: i32,
    pub smem_per_sm_bytes: i32,
    pub l2_bytes: i32,
    pub core_clock_khz: i32,
    pub mem_clock_khz: i32,
    pub mem_bus_bits: i32,
}

struct Extra {
    _cudart: Library,
    _driver: Library,
    _cublas: Library,
    event_create: unsafe extern "C" fn(*mut CudaEvent) -> c_int,
    event_record: unsafe extern "C" fn(CudaEvent, CudaStream) -> c_int,
    event_sync: unsafe extern "C" fn(CudaEvent) -> c_int,
    event_elapsed: unsafe extern "C" fn(*mut f32, CudaEvent, CudaEvent) -> c_int,
    event_destroy: unsafe extern "C" fn(CudaEvent) -> c_int,
    func_get_attr: unsafe extern "C" fn(*mut c_int, c_int, CuFunction) -> c_int,
    occ_blocks: unsafe extern "C" fn(*mut c_int, CuFunction, c_int, usize) -> c_int,
    cublas_create: unsafe extern "C" fn(*mut CublasHandle) -> c_int,
    cublas_destroy: unsafe extern "C" fn(CublasHandle) -> c_int,
    cublas_set_stream: unsafe extern "C" fn(CublasHandle, CudaStream) -> c_int,
    cublas_set_workspace: unsafe extern "C" fn(CublasHandle, *mut c_void, usize) -> c_int,
    cublas_gemm_ex: unsafe extern "C" fn(
        CublasHandle, c_int, c_int, c_int, c_int, c_int, *const c_void,
        *const c_void, c_int, c_int, *const c_void, c_int, c_int, *const c_void,
        *mut c_void, c_int, c_int, c_int, c_int,
    ) -> c_int,
}

/// Opaque device buffer handle exposed to the harness.
pub struct Dev(DevBuf);
impl Dev {
    pub fn bytes(&self) -> usize { self.0.bytes }
}

pub struct MatSet {
    pub n: usize,
    pub k: usize,
    pub soa: Dev,
    pub frag: Dev,
    pub sc: Dev,
    pub cents_f32: Dev,
    pub cb_h: Dev,
    pub w16: Dev,
    pub packed_bytes_soa: usize,
    pub packed_bytes_frag: usize,
}

struct CompiledMma {
    module: CuModule,
    f_mma: CuFunction,
    f_reduce: CuFunction,
}

pub struct ArithCtx {
    api: Arc<CudaApi>,
    ex: Extra,
    stream: CudaStream,
    ev0: CudaEvent,
    ev1: CudaEvent,
    cublas: CublasHandle,
    cublas_ws: DevBuf,
    base_module: CuModule,
    f_decode: CuFunction,
    f_reduce: CuFunction,
    g1_module: CuModule,
    f_g1: CuFunction,
    compiled: HashMap<MmaCfg, CompiledMma>,
    tmp_w16: Option<DevBuf>,
    tmp_part: Option<DevBuf>,
    pub device: DeviceInfo,
    sm: c_int,
}

unsafe impl Send for ArithCtx {}

fn le<T: std::fmt::Display>(e: T) -> CrystallisCudaError { CrystallisCudaError::Cuda(e.to_string()) }

fn compile_src(api: &CudaApi, src: &str, sm: c_int, defines: &[String]) -> Result<CString, CrystallisCudaError> {
    let csrc = CString::new(src).map_err(le)?;
    let name = c"arith.cu";
    let mut owned: Vec<CString> = vec![CString::new(format!("--gpu-architecture=compute_{sm}")).unwrap()];
    for d in defines { owned.push(CString::new(format!("-D{d}")).unwrap()); }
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
            return Err(le(format!("nvrtc={rc}: {}", String::from_utf8_lossy(&log))));
        }
        let mut psz = 0usize;
        check((api.nvrtc_get_ptx_size)(prog, &mut psz), "ptxSize")?;
        let mut ptx = vec![0u8; psz];
        check((api.nvrtc_get_ptx)(prog, ptx.as_mut_ptr().cast()), "getPtx")?;
        let _ = (api.nvrtc_destroy_program)(&mut prog);
        if let Some(nul) = ptx.iter().position(|&b| b == 0) { ptx.truncate(nul); }
        CString::new(ptx).map_err(le)
    }
}

impl ArithCtx {
    pub fn new() -> Result<Self, CrystallisCudaError> {
        let api = Arc::new(CudaApi::load()?);
        unsafe {
            let cudart = Library::new("cudart64_12.dll").map_err(le)?;
            let driver = Library::new("nvcuda.dll").map_err(le)?;
            let cublas = Library::new("cublas64_12.dll").map_err(le)?;
            macro_rules! sym { ($lib:expr, $n:expr) => { *$lib.get($n).map_err(le)? }; }
            let ex = Extra {
                event_create: sym!(cudart, b"cudaEventCreate\0"),
                event_record: sym!(cudart, b"cudaEventRecord\0"),
                event_sync: sym!(cudart, b"cudaEventSynchronize\0"),
                event_elapsed: sym!(cudart, b"cudaEventElapsedTime\0"),
                event_destroy: sym!(cudart, b"cudaEventDestroy\0"),
                func_get_attr: sym!(driver, b"cuFuncGetAttribute\0"),
                occ_blocks: sym!(driver, b"cuOccupancyMaxActiveBlocksPerMultiprocessor\0"),
                cublas_create: sym!(cublas, b"cublasCreate_v2\0"),
                cublas_destroy: sym!(cublas, b"cublasDestroy_v2\0"),
                cublas_set_stream: sym!(cublas, b"cublasSetStream_v2\0"),
                cublas_set_workspace: sym!(cublas, b"cublasSetWorkspace_v2\0"),
                cublas_gemm_ex: sym!(cublas, b"cublasGemmEx\0"),
                _cudart: cudart,
                _driver: driver,
                _cublas: cublas,
            };
            let attr = |a: c_int| -> i32 { let mut v = 0; let _ = (api.cu_device_get_attribute)(&mut v, a, 0); v };
            let major = attr(CU_DEVICE_ATTRIBUTE_COMPUTE_CAPABILITY_MAJOR);
            let minor = attr(CU_DEVICE_ATTRIBUTE_COMPUTE_CAPABILITY_MINOR);
            let sm = major * 10 + minor;
            let device = DeviceInfo {
                name_hint: "CUDA device 0",
                sm_count: attr(CU_DEVICE_ATTRIBUTE_MULTIPROCESSOR_COUNT),
                cc_major: major,
                cc_minor: minor,
                regs_per_sm: attr(82),
                max_threads_per_sm: attr(39),
                smem_per_sm_bytes: attr(81),
                l2_bytes: attr(38),
                core_clock_khz: attr(13),
                mem_clock_khz: attr(36),
                mem_bus_bits: attr(37),
            };
            let mut stream: CudaStream = ptr::null_mut();
            check((api.cuda_stream_create_with_flags)(&mut stream, CUDA_STREAM_NON_BLOCKING), "stream")?;
            let (mut ev0, mut ev1): (CudaEvent, CudaEvent) = (ptr::null_mut(), ptr::null_mut());
            check((ex.event_create)(&mut ev0), "ev0")?;
            check((ex.event_create)(&mut ev1), "ev1")?;
            let mut h: CublasHandle = ptr::null_mut();
            let rc = (ex.cublas_create)(&mut h);
            if rc != 0 { return Err(le(format!("cublasCreate rc={rc}"))); }
            check((ex.cublas_set_stream)(h, stream), "cublasSetStream")?;
            let cublas_ws = DevBuf::alloc(Arc::clone(&api), 32 << 20)?;
            let rc = (ex.cublas_set_workspace)(h, cublas_ws.ptr, cublas_ws.bytes);
            if rc != 0 { return Err(le(format!("cublasSetWorkspace rc={rc}"))); }

            let base_ptx = compile_src(&api, ARITH_SRC, sm, &["WM=2".into()])?;
            let mut base_module: CuModule = ptr::null_mut();
            check((api.cu_module_load_data)(&mut base_module, base_ptx.as_ptr().cast()), "load base")?;
            let get = |m: CuModule, n: &CStr| -> Result<CuFunction, CrystallisCudaError> {
                let mut f: CuFunction = ptr::null_mut();
                check((api.cu_module_get_function)(&mut f, m, n.as_ptr()), "getfn")?;
                Ok(f)
            };
            let f_decode = get(base_module, c"crystallis_decode_to_f16")?;
            let f_reduce = get(base_module, c"crystallis_splitk_reduce")?;
            let g1_ptx = compile_src(&api, CRYSTALLIS_CUDA_SRC, sm, &[])?;
            let mut g1_module: CuModule = ptr::null_mut();
            check((api.cu_module_load_data)(&mut g1_module, g1_ptx.as_ptr().cast()), "load g1")?;
            let f_g1 = get(g1_module, c"crystallis_q4_soa_gemm_f16")?;
            Ok(Self {
                api, ex, stream, ev0, ev1, cublas: h, cublas_ws, base_module, f_decode, f_reduce,
                g1_module, f_g1, compiled: HashMap::new(), tmp_w16: None, tmp_part: None, device, sm,
            })
        }
    }

    pub fn free_vram(&self) -> (usize, usize) { self.api.free_and_total_vram() }
    pub fn cublas_workspace_bytes(&self) -> usize { self.cublas_ws.bytes }

    pub fn upload(&self, bytes: &[u8]) -> Result<Dev, CrystallisCudaError> {
        Ok(Dev(DevBuf::alloc_upload(Arc::clone(&self.api), bytes)?))
    }
    pub fn alloc(&self, bytes: usize) -> Result<Dev, CrystallisCudaError> {
        Ok(Dev(DevBuf::alloc(Arc::clone(&self.api), bytes)?))
    }
    pub fn download(&self, d: &Dev, out: &mut [u8]) -> Result<(), CrystallisCudaError> {
        unsafe {
            check((self.api.cuda_stream_synchronize)(self.stream), "sync")?;
            check((self.api.cuda_memcpy)(out.as_mut_ptr().cast(), d.0.ptr, out.len(), CUDA_MEMCPY_DEVICE_TO_HOST), "D2H")
        }
    }

    /// Build all device representations of a concatenated frozen Q4 matrix set.
    /// `w16` is the FP16 weight matrix `[N, K]` (row-major) used by the cuBLAS arms.
    pub fn make_matset(&self, mats: &[&QuantizedLinear], w16: &[u16]) -> Result<MatSet, CrystallisCudaError> {
        let k = mats[0].in_dim;
        let ng = k / 256;
        let n: usize = mats.iter().map(|m| m.out_dim).sum();
        assert_eq!(w16.len(), n * k);
        let mut soa = vec![0u32; ng * n * 32];
        let mut scales = vec![0u16; ng * n];
        let mut frag = vec![0u8; ng * n * 128];
        let mut row_off = 0usize;
        for m in mats {
            assert_eq!(m.in_dim, k);
            assert_eq!(m.bits, 4);
            assert_eq!(m.group_size, 256);
            for nl in 0..m.out_dim {
                let ng_ = row_off + nl;
                for g in 0..ng {
                    scales[g * n + ng_] = m.scales_f16[nl * ng + g];
                    let src = &m.packed_codes[(nl * ng + g) * 128..(nl * ng + g + 1) * 128];
                    for w in 0..32 {
                        soa[(g * n + ng_) * 32 + w] = u32::from_le_bytes([src[4 * w], src[4 * w + 1], src[4 * w + 2], src[4 * w + 3]]);
                    }
                    // fragment-native: byte j of lane (n%8, q) holds pair at k = 16*(j>>1) + 2q + 8*(j&1)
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
        let cents: &[f32] = &mats[0].codebook.centroids;
        let cb_h: Vec<u16> = cents.iter().map(|&c| f16::from_f32(c).to_bits()).collect();
        let soa_b: &[u8] = bytemuck::cast_slice(&soa);
        let sc_b: &[u8] = bytemuck::cast_slice(&scales);
        Ok(MatSet {
            n, k,
            soa: self.upload(soa_b)?,
            frag: self.upload(&frag)?,
            sc: self.upload(sc_b)?,
            cents_f32: self.upload(bytemuck::cast_slice(cents))?,
            cb_h: self.upload(bytemuck::cast_slice(&cb_h))?,
            w16: self.upload(bytemuck::cast_slice(w16))?,
            packed_bytes_soa: soa_b.len() + sc_b.len(),
            packed_bytes_frag: frag.len() + sc_b.len(),
        })
    }

    fn ensure_compiled(&mut self, cfg: MmaCfg) -> Result<(), CrystallisCudaError> {
        if self.compiled.contains_key(&cfg) { return Ok(()); }
        let defs = vec![
            format!("WM={}", cfg.wm), format!("NT={}", cfg.nt), format!("NWARP={}", cfg.nwarp),
            format!("LAYOUT={}", cfg.frag_layout as u32), format!("SCALE_AFTER={}", cfg.scale_after as u32),
            format!("SPLITK={}", cfg.splitk),
        ];
        let ptx = compile_src(&self.api, ARITH_SRC, self.sm, &defs)?;
        let mut module: CuModule = ptr::null_mut();
        unsafe {
            check((self.api.cu_module_load_data)(&mut module, ptx.as_ptr().cast()), "load mma")?;
            let mut f_mma: CuFunction = ptr::null_mut();
            check((self.api.cu_module_get_function)(&mut f_mma, module, c"crystallis_q4_mma".as_ptr()), "get mma")?;
            self.compiled.insert(cfg, CompiledMma { module, f_mma, f_reduce: self.f_reduce });
        }
        Ok(())
    }

    pub fn prepare(&mut self, arm: Arm) -> Result<(), CrystallisCudaError> {
        if let Arm::Mma(c) = arm { self.ensure_compiled(c)?; }
        Ok(())
    }

    pub fn resources(&mut self, arm: Arm) -> Result<Option<KernelResources>, CrystallisCudaError> {
        let (f, block, dynsmem) = match arm {
            Arm::G1Simt => (self.f_g1, 128, 0usize),
            Arm::Mma(c) => { self.ensure_compiled(c)?; (self.compiled[&c].f_mma, (c.nwarp * 32) as i32, 0usize) }
            _ => return Ok(None),
        };
        let get = |attr: c_int| -> i32 { let mut v = 0; unsafe { let _ = (self.ex.func_get_attr)(&mut v, attr, f); } v };
        let mut occ = 0;
        unsafe { let _ = (self.ex.occ_blocks)(&mut occ, f, block, dynsmem); }
        Ok(Some(KernelResources {
            regs_per_thread: get(4),
            local_bytes_per_thread: get(3),
            static_smem_bytes: get(1),
            max_threads_per_block: get(0),
            block_threads: block,
            active_blocks_per_sm: occ,
        }))
    }

    /// Number of CTAs launched for the arm (1 for pure-library arms).
    pub fn cta_count(&self, arm: Arm, m: usize, n: usize) -> usize {
        match arm {
            Arm::G1Simt => n.div_ceil(4) * m.div_ceil(8),
            Arm::Mma(c) => n.div_ceil(c.tn()) * m.div_ceil(c.tm()) * c.splitk as usize,
            _ => 0,
        }
    }

    unsafe fn launch(&self, f: CuFunction, grid: (u32, u32, u32), block: u32, args: &mut [*mut c_void]) -> Result<(), CrystallisCudaError> {
        check((self.api.cu_launch_kernel)(f, grid.0, grid.1, grid.2, block, 1, 1, 0, self.stream, args.as_mut_ptr(), ptr::null_mut()), "launch")
    }

    unsafe fn gemm(&self, w16: *const c_void, x: *const c_void, y: *mut c_void, m: usize, n: usize, k: usize) -> Result<(), CrystallisCudaError> {
        let alpha = 1.0f32;
        let beta = 0.0f32;
        let rc = (self.ex.cublas_gemm_ex)(
            self.cublas, CUBLAS_OP_T, CUBLAS_OP_N, n as c_int, m as c_int, k as c_int,
            (&alpha as *const f32).cast(), w16, CUDA_R_16F, k as c_int, x, CUDA_R_16F, k as c_int,
            (&beta as *const f32).cast(), y, CUDA_R_16F, n as c_int, CUBLAS_COMPUTE_32F, CUBLAS_GEMM_DEFAULT_TENSOR_OP,
        );
        if rc != 0 { return Err(le(format!("cublasGemmEx rc={rc}"))); }
        Ok(())
    }

    /// Enqueue one projection `Y[m,n] = X'[m,k] * W^T` on the context stream.
    pub fn run(&mut self, arm: Arm, ms: &MatSet, x: &Dev, y: &Dev, m: usize) -> Result<(), CrystallisCudaError> {
        let (n, k) = (ms.n, ms.k);
        match arm {
            Arm::G1Simt => unsafe {
                let (mut pw, mut psc, mut pc) = (ms.soa.0.u64(), ms.sc.0.u64(), ms.cents_f32.0.u64());
                let (mut px, mut py) = (x.0.u64(), y.0.u64());
                let (mut mi, mut ni, mut ki) = (m as c_int, n as c_int, k as c_int);
                let mut args: [*mut c_void; 8] = [
                    ptr::addr_of_mut!(pw).cast(), ptr::addr_of_mut!(psc).cast(), ptr::addr_of_mut!(pc).cast(),
                    ptr::addr_of_mut!(px).cast(), ptr::addr_of_mut!(py).cast(),
                    ptr::addr_of_mut!(mi).cast(), ptr::addr_of_mut!(ni).cast(), ptr::addr_of_mut!(ki).cast(),
                ];
                self.launch(self.f_g1, (n.div_ceil(4) as u32, m.div_ceil(8) as u32, 1), 128, &mut args)
            },
            Arm::G2Cublas => unsafe { self.gemm(ms.w16.0.ptr, x.0.ptr, y.0.ptr, m, n, k) },
            Arm::G3DecodeCublas => unsafe {
                if self.tmp_w16.as_ref().map_or(true, |b| b.bytes < n * k * 2) {
                    self.tmp_w16 = Some(DevBuf::alloc(Arc::clone(&self.api), n * k * 2)?);
                }
                let tmp = self.tmp_w16.as_ref().unwrap();
                let (mut pw, mut psc, mut pc, mut po) = (ms.soa.0.u64(), ms.sc.0.u64(), ms.cents_f32.0.u64(), tmp.u64());
                let (mut ni, mut ki) = (n as c_int, k as c_int);
                let mut args: [*mut c_void; 6] = [
                    ptr::addr_of_mut!(pw).cast(), ptr::addr_of_mut!(psc).cast(), ptr::addr_of_mut!(pc).cast(),
                    ptr::addr_of_mut!(po).cast(), ptr::addr_of_mut!(ni).cast(), ptr::addr_of_mut!(ki).cast(),
                ];
                let total = (k / 256) * n * 32;
                self.launch(self.f_decode, (total.div_ceil(256) as u32, 1, 1), 256, &mut args)?;
                self.gemm(tmp.ptr, x.0.ptr, y.0.ptr, m, n, k)
            },
            Arm::Mma(c) => unsafe {
                self.ensure_compiled(c)?;
                let (f_mma, f_red) = { let cm = &self.compiled[&c]; (cm.f_mma, cm.f_reduce) };
                if c.splitk > 1 && self.tmp_part.as_ref().map_or(true, |b| b.bytes < c.splitk as usize * m * n * 4) {
                    self.tmp_part = Some(DevBuf::alloc(Arc::clone(&self.api), c.splitk as usize * m * n * 4)?);
                }
                let part = self.tmp_part.as_ref().map(|b| b.u64()).unwrap_or(0);
                let wptr = if c.frag_layout { ms.frag.0.u64() } else { ms.soa.0.u64() };
                let (mut pw, mut psc, mut pcb, mut px, mut py, mut pp) = (wptr, ms.sc.0.u64(), ms.cb_h.0.u64(), x.0.u64(), y.0.u64(), part);
                let (mut mi, mut ni, mut ki) = (m as c_int, n as c_int, k as c_int);
                let mut args: [*mut c_void; 9] = [
                    ptr::addr_of_mut!(pw).cast(), ptr::addr_of_mut!(psc).cast(), ptr::addr_of_mut!(pcb).cast(),
                    ptr::addr_of_mut!(px).cast(), ptr::addr_of_mut!(py).cast(), ptr::addr_of_mut!(pp).cast(),
                    ptr::addr_of_mut!(mi).cast(), ptr::addr_of_mut!(ni).cast(), ptr::addr_of_mut!(ki).cast(),
                ];
                let grid = (n.div_ceil(c.tn()) as u32, m.div_ceil(c.tm()) as u32, c.splitk);
                self.launch(f_mma, grid, c.nwarp * 32, &mut args)?;
                if c.splitk > 1 {
                    let (mut pp2, mut py2) = (part, y.0.u64());
                    let (mut mi2, mut ni2, mut si) = (m as c_int, n as c_int, c.splitk as c_int);
                    let mut args2: [*mut c_void; 5] = [
                        ptr::addr_of_mut!(pp2).cast(), ptr::addr_of_mut!(py2).cast(),
                        ptr::addr_of_mut!(mi2).cast(), ptr::addr_of_mut!(ni2).cast(), ptr::addr_of_mut!(si).cast(),
                    ];
                    self.launch(f_red, ((m * n).div_ceil(256) as u32, 1, 1), 256, &mut args2)?;
                }
                Ok(())
            },
        }
    }

    pub fn sync(&self) -> Result<(), CrystallisCudaError> {
        unsafe { check((self.api.cuda_stream_synchronize)(self.stream), "sync") }
    }

    /// Time `batch` back-to-back projections, cycling through distinct weight copies so the
    /// weight working set exceeds L2. Returns milliseconds per projection (event-timed; includes
    /// every launch of the arm, e.g. decode + GEMM for G3).
    pub fn time_batch(&mut self, arm: Arm, sets: &[MatSet], x: &Dev, y: &Dev, m: usize, batch: usize) -> Result<f64, CrystallisCudaError> {
        unsafe { check((self.ex.event_record)(self.ev0, self.stream), "rec0")?; }
        for i in 0..batch {
            self.run(arm, &sets[i % sets.len()], x, y, m)?;
        }
        unsafe {
            check((self.ex.event_record)(self.ev1, self.stream), "rec1")?;
            check((self.ex.event_sync)(self.ev1), "evsync")?;
            let mut t = 0f32;
            check((self.ex.event_elapsed)(&mut t, self.ev0, self.ev1), "elapsed")?;
            Ok(t as f64 / batch as f64)
        }
    }

    /// Time one enqueue of `run` with CUDA events (milliseconds).
    pub fn time_once(&mut self, arm: Arm, ms: &MatSet, x: &Dev, y: &Dev, m: usize) -> Result<f64, CrystallisCudaError> {
        unsafe {
            check((self.ex.event_record)(self.ev0, self.stream), "rec0")?;
        }
        self.run(arm, ms, x, y, m)?;
        unsafe {
            check((self.ex.event_record)(self.ev1, self.stream), "rec1")?;
            check((self.ex.event_sync)(self.ev1), "evsync")?;
            let mut t = 0f32;
            check((self.ex.event_elapsed)(&mut t, self.ev0, self.ev1), "elapsed")?;
            Ok(t as f64)
        }
    }
}

impl Drop for ArithCtx {
    fn drop(&mut self) {
        unsafe {
            let _ = (self.api.cuda_stream_synchronize)(self.stream);
            let _ = (self.ex.cublas_destroy)(self.cublas);
            let _ = (self.ex.event_destroy)(self.ev0);
            let _ = (self.ex.event_destroy)(self.ev1);
            for (_, c) in self.compiled.drain() { let _ = (self.api.cu_module_unload)(c.module); }
            let _ = (self.api.cu_module_unload)(self.base_module);
            let _ = (self.api.cu_module_unload)(self.g1_module);
            let _ = (self.api.cuda_stream_destroy)(self.stream);
        }
    }
}

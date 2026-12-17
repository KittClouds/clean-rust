use std::env;
use std::ffi::{CStr, CString, c_char, c_int, c_uint, c_void};
use std::fs;
use std::path::{Path, PathBuf};
use std::ptr;
use std::sync::Arc;

use anyhow::{Result, bail};
use libloading::Library;
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct DeviceProperties {
    pub cc_major: i32,
    pub cc_minor: i32,
    pub sm_count: i32,
    pub warp_size: i32,
    pub max_threads_per_sm: i32,
    pub max_regs_per_sm: i32,
    pub max_smem_per_sm: i32,
    pub max_blocks_per_sm: i32,
    pub l2_cache_bytes: i32,
    pub core_clk_khz: i32,
    pub mem_clk_khz: i32,
    pub bus_width_bits: i32,
    pub peak_mem_bw_gb_s: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct KernelResourceInfo {
    pub kernel_name: String,
    pub block_size: i32,
    pub dynamic_smem_bytes: usize,
    pub regs_per_thread: i32,
    pub static_smem_bytes: i32,
    pub const_bytes: i32,
    pub local_mem_bytes: i32,
    pub max_threads_per_block: i32,
    pub active_blocks_per_sm: i32,
    pub active_warps_per_sm: i32,
    pub max_warps_per_sm: i32,
    pub theoretical_occupancy_pct: f64,
}

pub const CUDA_MEMCPY_HOST_TO_DEVICE: c_int = 1;
pub const CUDA_MEMCPY_DEVICE_TO_HOST: c_int = 2;
pub const CUDA_MEMCPY_DEVICE_TO_DEVICE: c_int = 3;
pub const CUDA_STREAM_NON_BLOCKING: c_uint = 1;
pub const CUDA_STREAM_CAPTURE_MODE_GLOBAL: c_int = 0;
pub const CUDA_EVENT_DISABLE_TIMING: c_uint = 2;
pub const CUDA_HOST_ALLOC_MAPPED: c_uint = 2;

#[allow(clippy::too_many_arguments)]
pub struct CudaApi {
    cu_init: unsafe extern "C" fn(c_uint) -> c_int,
    cu_device_get_attribute: unsafe extern "C" fn(*mut c_int, c_int, c_int) -> c_int,
    cu_module_load_data: unsafe extern "C" fn(*mut *mut c_void, *const c_void) -> c_int,
    cu_module_unload: unsafe extern "C" fn(*mut c_void) -> c_int,
    cu_module_get_function: unsafe extern "C" fn(*mut *mut c_void, *mut c_void, *const c_char) -> c_int,
    cu_func_get_attribute: unsafe extern "C" fn(*mut c_int, c_int, *mut c_void) -> c_int,
    cu_occupancy_max_active_blocks_per_multiprocessor:
        unsafe extern "C" fn(*mut c_int, *mut c_void, c_int, usize) -> c_int,
    cu_launch_kernel: unsafe extern "C" fn(
        *mut c_void,
        c_uint,
        c_uint,
        c_uint,
        c_uint,
        c_uint,
        c_uint,
        c_uint,
        *mut c_void,
        *mut *mut c_void,
        *mut *mut c_void,
    ) -> c_int,
    pub cuda_set_device: unsafe extern "C" fn(c_int) -> c_int,
    pub cuda_mem_get_info: unsafe extern "C" fn(*mut usize, *mut usize) -> c_int,
    pub cuda_malloc: unsafe extern "C" fn(*mut *mut c_void, usize) -> c_int,
    pub cuda_free: unsafe extern "C" fn(*mut c_void) -> c_int,
    pub cuda_malloc_host: unsafe extern "C" fn(*mut *mut c_void, usize) -> c_int,
    pub cuda_host_alloc: unsafe extern "C" fn(*mut *mut c_void, usize, c_uint) -> c_int,
    pub cuda_host_get_device_pointer: unsafe extern "C" fn(*mut *mut c_void, *mut c_void, c_uint) -> c_int,
    pub cuda_free_host: unsafe extern "C" fn(*mut c_void) -> c_int,
    pub cuda_memcpy: unsafe extern "C" fn(*mut c_void, *const c_void, usize, c_int) -> c_int,
    pub cuda_memcpy_async: unsafe extern "C" fn(*mut c_void, *const c_void, usize, c_int, *mut c_void) -> c_int,
    pub cuda_memset_async: unsafe extern "C" fn(*mut c_void, c_int, usize, *mut c_void) -> c_int,
    pub cuda_stream_create_with_flags: unsafe extern "C" fn(*mut *mut c_void, c_uint) -> c_int,
    pub cuda_stream_synchronize: unsafe extern "C" fn(*mut c_void) -> c_int,
    pub cuda_stream_destroy: unsafe extern "C" fn(*mut c_void) -> c_int,
    pub cuda_event_create_with_flags: unsafe extern "C" fn(*mut *mut c_void, c_uint) -> c_int,
    pub cuda_event_record: unsafe extern "C" fn(*mut c_void, *mut c_void) -> c_int,
    pub cuda_event_synchronize: unsafe extern "C" fn(*mut c_void) -> c_int,
    pub cuda_event_elapsed_time: unsafe extern "C" fn(*mut f32, *mut c_void, *mut c_void) -> c_int,
    pub cuda_event_destroy: unsafe extern "C" fn(*mut c_void) -> c_int,
    pub cuda_stream_begin_capture: unsafe extern "C" fn(*mut c_void, c_int) -> c_int,
    pub cuda_stream_end_capture: unsafe extern "C" fn(*mut c_void, *mut *mut c_void) -> c_int,
    pub cuda_graph_instantiate_with_flags: unsafe extern "C" fn(*mut *mut c_void, *mut c_void, u64) -> c_int,
    pub cuda_graph_launch: unsafe extern "C" fn(*mut c_void, *mut c_void) -> c_int,
    pub cuda_graph_destroy: unsafe extern "C" fn(*mut c_void) -> c_int,
    pub cuda_graph_exec_destroy: unsafe extern "C" fn(*mut c_void) -> c_int,
    nvrtc_create_program: unsafe extern "C" fn(
        *mut *mut c_void,
        *const c_char,
        *const c_char,
        c_int,
        *const *const c_char,
        *const *const c_char,
    ) -> c_int,
    nvrtc_compile_program: unsafe extern "C" fn(*mut c_void, c_int, *const *const c_char) -> c_int,
    nvrtc_get_ptx_size: unsafe extern "C" fn(*mut c_void, *mut usize) -> c_int,
    nvrtc_get_ptx: unsafe extern "C" fn(*mut c_void, *mut c_char) -> c_int,
    nvrtc_get_program_log_size: unsafe extern "C" fn(*mut c_void, *mut usize) -> c_int,
    nvrtc_get_program_log: unsafe extern "C" fn(*mut c_void, *mut c_char) -> c_int,
    nvrtc_destroy_program: unsafe extern "C" fn(*mut *mut c_void) -> c_int,
    _nvcuda: Library,
    _cudart: Library,
    _nvrtc: Library,
    _nvrtc_builtins: Option<Library>,
}

unsafe impl Send for CudaApi {}
unsafe impl Sync for CudaApi {}

fn sym_err(e: libloading::Error) -> anyhow::Error {
    anyhow::anyhow!("cuda symbol error: {e}")
}

pub fn check_cu(rc: c_int, label: &str) -> Result<()> {
    if rc == 0 {
        Ok(())
    } else {
        bail!("{label} failed with CUresult {rc}")
    }
}

pub fn check_cuda(rc: c_int, label: &str) -> Result<()> {
    if rc == 0 {
        Ok(())
    } else {
        bail!("{label} failed with cudaError_t {rc}")
    }
}

fn find_cuda_lib_dir() -> Option<PathBuf> {
    let mut candidates = Vec::new();
    if let Ok(p) = env::var("MEMORPHOSIS_CUDA_LIB_DIR") {
        candidates.push(PathBuf::from(p));
    }
    if let Ok(p) = env::var("CUDA_PATH") {
        candidates.push(PathBuf::from(p).join("bin"));
    }
    if let Ok(local_app) = env::var("LOCALAPPDATA") {
        let base = PathBuf::from(local_app).join("Programs").join("Python");
        if let Ok(entries) = fs::read_dir(base) {
            for e in entries.flatten() {
                candidates.push(e.path().join("Lib").join("site-packages").join("torch").join("lib"));
            }
        }
    }
    candidates.into_iter().find(|d| {
        d.join("cudart64_12.dll").is_file() && d.join("nvrtc64_120_0.dll").is_file()
    })
}

fn prepend_path(dir: &Path) {
    let s = dir.to_string_lossy();
    let cur = env::var_os("PATH").unwrap_or_default();
    let cur_s = cur.to_string_lossy();
    if cur_s.contains(s.as_ref()) {
        return;
    }
    let next = if cur_s.is_empty() {
        s.into_owned()
    } else {
        format!("{s};{cur_s}")
    };
    unsafe { env::set_var("PATH", next) };
}

impl CudaApi {
    pub fn load() -> Result<Arc<Self>> {
        let cuda_dir = find_cuda_lib_dir()
            .ok_or_else(|| anyhow::anyhow!("Unable to locate cudart64_12.dll + nvrtc64_120_0.dll"))?;
        prepend_path(&cuda_dir);
        unsafe {
            let nvcuda = Library::new("nvcuda.dll")?;
            let nvrtc_builtins = Library::new(cuda_dir.join("nvrtc-builtins64_128.dll"))
                .or_else(|_| Library::new(cuda_dir.join("nvrtc-builtins64_126.dll")))
                .ok();
            let cudart = Library::new(cuda_dir.join("cudart64_12.dll"))?;
            let nvrtc = Library::new(cuda_dir.join("nvrtc64_120_0.dll"))?;

            let api = Arc::new(Self {
                cu_init: *nvcuda.get(b"cuInit\0").map_err(sym_err)?,
                cu_device_get_attribute: *nvcuda.get(b"cuDeviceGetAttribute\0").map_err(sym_err)?,
                cu_module_load_data: *nvcuda.get(b"cuModuleLoadData\0").map_err(sym_err)?,
                cu_module_unload: *nvcuda.get(b"cuModuleUnload\0").map_err(sym_err)?,
                cu_module_get_function: *nvcuda.get(b"cuModuleGetFunction\0").map_err(sym_err)?,
                cu_func_get_attribute: *nvcuda.get(b"cuFuncGetAttribute\0").map_err(sym_err)?,
                cu_occupancy_max_active_blocks_per_multiprocessor: *nvcuda
                    .get(b"cuOccupancyMaxActiveBlocksPerMultiprocessor\0")
                    .map_err(sym_err)?,
                cu_launch_kernel: *nvcuda.get(b"cuLaunchKernel\0").map_err(sym_err)?,
                cuda_set_device: *cudart.get(b"cudaSetDevice\0").map_err(sym_err)?,
                cuda_mem_get_info: *cudart.get(b"cudaMemGetInfo\0").map_err(sym_err)?,
                cuda_malloc: *cudart.get(b"cudaMalloc\0").map_err(sym_err)?,
                cuda_free: *cudart.get(b"cudaFree\0").map_err(sym_err)?,
                cuda_malloc_host: *cudart.get(b"cudaMallocHost\0").map_err(sym_err)?,
                cuda_host_alloc: *cudart.get(b"cudaHostAlloc\0").map_err(sym_err)?,
                cuda_host_get_device_pointer: *cudart.get(b"cudaHostGetDevicePointer\0").map_err(sym_err)?,
                cuda_free_host: *cudart.get(b"cudaFreeHost\0").map_err(sym_err)?,
                cuda_memcpy: *cudart.get(b"cudaMemcpy\0").map_err(sym_err)?,
                cuda_memcpy_async: *cudart.get(b"cudaMemcpyAsync\0").map_err(sym_err)?,
                cuda_memset_async: *cudart.get(b"cudaMemsetAsync\0").map_err(sym_err)?,
                cuda_stream_create_with_flags: *cudart.get(b"cudaStreamCreateWithFlags\0").map_err(sym_err)?,
                cuda_stream_synchronize: *cudart.get(b"cudaStreamSynchronize\0").map_err(sym_err)?,
                cuda_stream_destroy: *cudart.get(b"cudaStreamDestroy\0").map_err(sym_err)?,
                cuda_event_create_with_flags: *cudart.get(b"cudaEventCreateWithFlags\0").map_err(sym_err)?,
                cuda_event_record: *cudart.get(b"cudaEventRecord\0").map_err(sym_err)?,
                cuda_event_synchronize: *cudart.get(b"cudaEventSynchronize\0").map_err(sym_err)?,
                cuda_event_elapsed_time: *cudart.get(b"cudaEventElapsedTime\0").map_err(sym_err)?,
                cuda_event_destroy: *cudart.get(b"cudaEventDestroy\0").map_err(sym_err)?,
                cuda_stream_begin_capture: *cudart.get(b"cudaStreamBeginCapture\0").map_err(sym_err)?,
                cuda_stream_end_capture: *cudart.get(b"cudaStreamEndCapture\0").map_err(sym_err)?,
                cuda_graph_instantiate_with_flags: *cudart.get(b"cudaGraphInstantiateWithFlags\0").map_err(sym_err)?,
                cuda_graph_launch: *cudart.get(b"cudaGraphLaunch\0").map_err(sym_err)?,
                cuda_graph_destroy: *cudart.get(b"cudaGraphDestroy\0").map_err(sym_err)?,
                cuda_graph_exec_destroy: *cudart.get(b"cudaGraphExecDestroy\0").map_err(sym_err)?,
                nvrtc_create_program: *nvrtc.get(b"nvrtcCreateProgram\0").map_err(sym_err)?,
                nvrtc_compile_program: *nvrtc.get(b"nvrtcCompileProgram\0").map_err(sym_err)?,
                nvrtc_get_ptx_size: *nvrtc.get(b"nvrtcGetPTXSize\0").map_err(sym_err)?,
                nvrtc_get_ptx: *nvrtc.get(b"nvrtcGetPTX\0").map_err(sym_err)?,
                nvrtc_get_program_log_size: *nvrtc.get(b"nvrtcGetProgramLogSize\0").map_err(sym_err)?,
                nvrtc_get_program_log: *nvrtc.get(b"nvrtcGetProgramLog\0").map_err(sym_err)?,
                nvrtc_destroy_program: *nvrtc.get(b"nvrtcDestroyProgram\0").map_err(sym_err)?,
                _nvcuda: nvcuda,
                _cudart: cudart,
                _nvrtc: nvrtc,
                _nvrtc_builtins: nvrtc_builtins,
            });
            check_cu((api.cu_init)(0), "cuInit")?;
            check_cuda((api.cuda_set_device)(0), "cudaSetDevice")?;
            check_cuda((api.cuda_free)(ptr::null_mut()), "cudaFree(0)")?;
            Ok(api)
        }
    }

    pub fn compute_capability(&self) -> Result<(i32, i32)> {
        let mut major = 0;
        let mut minor = 0;
        unsafe {
            check_cu((self.cu_device_get_attribute)(&mut major, 75, 0), "major")?;
            check_cu((self.cu_device_get_attribute)(&mut minor, 76, 0), "minor")?;
        }
        Ok((major, minor))
    }

    pub fn device_attribute(&self, attr: c_int) -> Result<i32> {
        let mut val = 0;
        unsafe {
            check_cu((self.cu_device_get_attribute)(&mut val, attr, 0), "cuDeviceGetAttribute")?;
        }
        Ok(val)
    }

    pub fn device_properties(&self) -> Result<DeviceProperties> {
        let (cc_major, cc_minor) = self.compute_capability()?;
        let sm_count = self.device_attribute(16)?;
        let warp_size = self.device_attribute(10)?;
        let max_threads_per_sm = self.device_attribute(39)?;
        let max_regs_per_sm = self.device_attribute(82)?;
        let max_smem_per_sm = self.device_attribute(81)?;
        let max_blocks_per_sm = self.device_attribute(106)?;
        let l2_cache_bytes = self.device_attribute(74).unwrap_or(0);
        let core_clk_khz = self.device_attribute(13)?;
        let mem_clk_khz = self.device_attribute(36)?;
        let bus_width_bits = self.device_attribute(37)?;
        // DDR GDDR6X on 3080 runs 2x data rate relative to mem_clk_khz reported by driver
        let peak_mem_bw_gb_s =
            (mem_clk_khz as f64) * 1e3 * 2.0 * ((bus_width_bits as f64) / 8.0) / 1e9;
        Ok(DeviceProperties {
            cc_major,
            cc_minor,
            sm_count,
            warp_size,
            max_threads_per_sm,
            max_regs_per_sm,
            max_smem_per_sm,
            max_blocks_per_sm,
            l2_cache_bytes,
            core_clk_khz,
            mem_clk_khz,
            bus_width_bits,
            peak_mem_bw_gb_s,
        })
    }

    pub fn mem_info(&self) -> Result<(usize, usize)> {
        let mut free = 0usize;
        let mut total = 0usize;
        unsafe {
            check_cuda((self.cuda_mem_get_info)(&mut free, &mut total), "cudaMemGetInfo")?;
        }
        Ok((free, total))
    }

    pub fn compile_ptx(&self, name: &str, src: &str, arch_flag: &str) -> Result<Vec<u8>> {
        let c_src = CString::new(src)?;
        let c_name = CString::new(name)?;
        let opt_arch = CString::new(arch_flag)?;
        let opt_fmad = CString::new("--fmad=true")?;
        let opts = [opt_arch.as_ptr(), opt_fmad.as_ptr()];
        unsafe {
            let mut prog: *mut c_void = ptr::null_mut();
            let rc = (self.nvrtc_create_program)(
                &mut prog,
                c_src.as_ptr(),
                c_name.as_ptr(),
                0,
                ptr::null(),
                ptr::null(),
            );
            if rc != 0 {
                bail!("nvrtcCreateProgram failed: {rc}");
            }
            let comp_rc = (self.nvrtc_compile_program)(prog, opts.len() as c_int, opts.as_ptr());
            if comp_rc != 0 {
                let mut log_sz = 0usize;
                let _ = (self.nvrtc_get_program_log_size)(prog, &mut log_sz);
                let mut buf = vec![0u8; log_sz.max(1)];
                let _ = (self.nvrtc_get_program_log)(prog, buf.as_mut_ptr() as *mut c_char);
                let log_str = CStr::from_bytes_until_nul(&buf)
                    .map(|s| s.to_string_lossy().into_owned())
                    .unwrap_or_default();
                let _ = (self.nvrtc_destroy_program)(&mut prog);
                bail!("NVRTC compile failed ({comp_rc}):\n{log_str}");
            }
            let mut ptx_sz = 0usize;
            (self.nvrtc_get_ptx_size)(prog, &mut ptx_sz);
            let mut ptx = vec![0u8; ptx_sz];
            (self.nvrtc_get_ptx)(prog, ptx.as_mut_ptr() as *mut c_char);
            (self.nvrtc_destroy_program)(&mut prog);
            Ok(ptx)
        }
    }
}

pub struct CudaModule {
    api: Arc<CudaApi>,
    module: *mut c_void,
}

unsafe impl Send for CudaModule {}
unsafe impl Sync for CudaModule {}

impl CudaModule {
    pub fn from_ptx(api: Arc<CudaApi>, ptx: &[u8]) -> Result<Self> {
        let mut module: *mut c_void = ptr::null_mut();
        unsafe {
            check_cu((api.cu_module_load_data)(&mut module, ptx.as_ptr() as *const c_void), "cuModuleLoadData")?;
        }
        Ok(Self { api, module })
    }

    pub fn function(&self, name: &str) -> Result<*mut c_void> {
        let cname = CString::new(name)?;
        let mut func: *mut c_void = ptr::null_mut();
        unsafe {
            check_cu(
                (self.api.cu_module_get_function)(&mut func, self.module, cname.as_ptr()),
                name,
            )?;
        }
        Ok(func)
    }

    pub fn kernel_resources(
        &self,
        name: &str,
        block_size: i32,
        dynamic_smem_bytes: usize,
        props: &DeviceProperties,
    ) -> Result<KernelResourceInfo> {
        let func = self.function(name)?;
        let mut max_threads = 0;
        let mut static_smem = 0;
        let mut const_bytes = 0;
        let mut local_bytes = 0;
        let mut regs = 0;
        let mut active_blocks_per_sm = 0;
        unsafe {
            check_cu((self.api.cu_func_get_attribute)(&mut max_threads, 0, func), "attr max_threads")?;
            check_cu((self.api.cu_func_get_attribute)(&mut static_smem, 1, func), "attr static_smem")?;
            check_cu((self.api.cu_func_get_attribute)(&mut const_bytes, 2, func), "attr const_bytes")?;
            check_cu((self.api.cu_func_get_attribute)(&mut local_bytes, 3, func), "attr local_bytes")?;
            check_cu((self.api.cu_func_get_attribute)(&mut regs, 4, func), "attr regs")?;
            check_cu(
                (self.api.cu_occupancy_max_active_blocks_per_multiprocessor)(
                    &mut active_blocks_per_sm,
                    func,
                    block_size,
                    dynamic_smem_bytes,
                ),
                "cuOccupancyMaxActiveBlocksPerMultiprocessor",
            )?;
        }
        let warps_per_block = (block_size as usize).div_ceil(props.warp_size.max(32) as usize) as i32;
        let max_warps_per_sm = props.max_threads_per_sm / props.warp_size.max(32);
        let active_warps_per_sm = active_blocks_per_sm * warps_per_block;
        let theoretical_occupancy_pct = if max_warps_per_sm > 0 {
            100.0 * (active_warps_per_sm as f64) / (max_warps_per_sm as f64)
        } else {
            0.0
        };
        Ok(KernelResourceInfo {
            kernel_name: name.to_owned(),
            block_size,
            dynamic_smem_bytes,
            regs_per_thread: regs,
            static_smem_bytes: static_smem,
            const_bytes,
            local_mem_bytes: local_bytes,
            max_threads_per_block: max_threads,
            active_blocks_per_sm,
            active_warps_per_sm,
            max_warps_per_sm,
            theoretical_occupancy_pct,
        })
    }

    /// # Safety
    /// Caller must ensure kernel parameters match `func`'s signature and point to valid device memory for `stream`.
    #[allow(clippy::too_many_arguments)]
    pub unsafe fn launch(
        &self,
        func: *mut c_void,
        grid: (u32, u32, u32),
        block: (u32, u32, u32),
        shared_mem: u32,
        stream: *mut c_void,
        params: &mut [*mut c_void],
    ) -> Result<()> {
        unsafe {
            check_cu(
                (self.api.cu_launch_kernel)(
                    func,
                    grid.0,
                    grid.1,
                    grid.2,
                    block.0,
                    block.1,
                    block.2,
                    shared_mem,
                    stream,
                    params.as_mut_ptr(),
                    ptr::null_mut(),
                ),
                "cuLaunchKernel",
            )
        }
    }
}

impl Drop for CudaModule {
    fn drop(&mut self) {
        if !self.module.is_null() {
            unsafe {
                let _ = (self.api.cu_module_unload)(self.module);
            }
        }
    }
}

pub struct DevMem {
    api: Arc<CudaApi>,
    pub ptr: *mut c_void,
    pub bytes: usize,
}

unsafe impl Send for DevMem {}
unsafe impl Sync for DevMem {}

impl DevMem {
    pub fn alloc(api: Arc<CudaApi>, bytes: usize) -> Result<Self> {
        let mut ptr = ptr::null_mut();
        unsafe {
            check_cuda((api.cuda_malloc)(&mut ptr, bytes.max(1)), "cudaMalloc")?;
        }
        Ok(Self { api, ptr, bytes })
    }

    pub fn copy_h2d(&self, src: &[u8]) -> Result<()> {
        unsafe {
            check_cuda(
                (self.api.cuda_memcpy)(self.ptr, src.as_ptr() as *const c_void, src.len(), CUDA_MEMCPY_HOST_TO_DEVICE),
                "cudaMemcpy H2D",
            )
        }
    }

    pub fn copy_d2h(&self, dst: &mut [u8]) -> Result<()> {
        unsafe {
            check_cuda(
                (self.api.cuda_memcpy)(dst.as_mut_ptr() as *mut c_void, self.ptr, dst.len(), CUDA_MEMCPY_DEVICE_TO_HOST),
                "cudaMemcpy D2H",
            )
        }
    }

    #[allow(clippy::not_unsafe_ptr_arg_deref)]
    pub fn copy_h2d_async(&self, src: *const c_void, len: usize, stream: *mut c_void) -> Result<()> {
        unsafe {
            check_cuda(
                (self.api.cuda_memcpy_async)(self.ptr, src, len, CUDA_MEMCPY_HOST_TO_DEVICE, stream),
                "cudaMemcpyAsync H2D",
            )
        }
    }

    #[allow(clippy::not_unsafe_ptr_arg_deref)]
    pub fn copy_d2h_async(&self, dst: *mut c_void, len: usize, stream: *mut c_void) -> Result<()> {
        unsafe {
            check_cuda(
                (self.api.cuda_memcpy_async)(dst, self.ptr, len, CUDA_MEMCPY_DEVICE_TO_HOST, stream),
                "cudaMemcpyAsync D2H",
            )
        }
    }

    #[allow(clippy::not_unsafe_ptr_arg_deref)]
    pub fn copy_d2d_async(&self, src: *const c_void, len: usize, stream: *mut c_void) -> Result<()> {
        unsafe {
            check_cuda(
                (self.api.cuda_memcpy_async)(self.ptr, src, len, CUDA_MEMCPY_DEVICE_TO_DEVICE, stream),
                "cudaMemcpyAsync D2D",
            )
        }
    }
}

impl Drop for DevMem {
    fn drop(&mut self) {
        if !self.ptr.is_null() {
            unsafe {
                let _ = (self.api.cuda_free)(self.ptr);
            }
        }
    }
}

pub struct PinnedHostMem {
    api: Arc<CudaApi>,
    pub ptr: *mut c_void,
    pub dev_ptr: *mut c_void,
    pub bytes: usize,
}

unsafe impl Send for PinnedHostMem {}
unsafe impl Sync for PinnedHostMem {}

impl PinnedHostMem {
    pub fn alloc_mapped(api: Arc<CudaApi>, bytes: usize) -> Result<Self> {
        let mut ptr = ptr::null_mut();
        let mut dev_ptr = ptr::null_mut();
        unsafe {
            check_cuda((api.cuda_host_alloc)(&mut ptr, bytes.max(1), CUDA_HOST_ALLOC_MAPPED), "cudaHostAlloc")?;
            check_cuda((api.cuda_host_get_device_pointer)(&mut dev_ptr, ptr, 0), "cudaHostGetDevicePointer")?;
        }
        Ok(Self {
            api,
            ptr,
            dev_ptr,
            bytes,
        })
    }
}

impl Drop for PinnedHostMem {
    fn drop(&mut self) {
        if !self.ptr.is_null() {
            unsafe {
                let _ = (self.api.cuda_free_host)(self.ptr);
            }
        }
    }
}

pub struct CudaStream {
    api: Arc<CudaApi>,
    pub raw: *mut c_void,
}

unsafe impl Send for CudaStream {}
unsafe impl Sync for CudaStream {}

impl CudaStream {
    pub fn new(api: Arc<CudaApi>) -> Result<Self> {
        let mut raw = ptr::null_mut();
        unsafe {
            check_cuda((api.cuda_stream_create_with_flags)(&mut raw, CUDA_STREAM_NON_BLOCKING), "cudaStreamCreate")?;
        }
        Ok(Self { api, raw })
    }

    pub fn sync(&self) -> Result<()> {
        unsafe { check_cuda((self.api.cuda_stream_synchronize)(self.raw), "cudaStreamSynchronize") }
    }
}

impl Drop for CudaStream {
    fn drop(&mut self) {
        if !self.raw.is_null() {
            unsafe {
                let _ = (self.api.cuda_stream_destroy)(self.raw);
            }
        }
    }
}

pub struct CudaGraphExec {
    api: Arc<CudaApi>,
    pub graph: *mut c_void,
    pub exec: *mut c_void,
}

unsafe impl Send for CudaGraphExec {}
unsafe impl Sync for CudaGraphExec {}

impl CudaGraphExec {
    pub fn capture<F>(api: Arc<CudaApi>, stream: &CudaStream, f: F) -> Result<Self>
    where
        F: FnOnce() -> Result<()>,
    {
        unsafe {
            check_cuda((api.cuda_stream_begin_capture)(stream.raw, CUDA_STREAM_CAPTURE_MODE_GLOBAL), "beginCapture")?;
        }
        let body_res = f();
        let mut graph = ptr::null_mut();
        let end_rc = unsafe { (api.cuda_stream_end_capture)(stream.raw, &mut graph) };
        body_res?;
        check_cuda(end_rc, "endCapture")?;
        let mut exec = ptr::null_mut();
        unsafe {
            check_cuda((api.cuda_graph_instantiate_with_flags)(&mut exec, graph, 0), "graphInstantiate")?;
        }
        Ok(Self { api, graph, exec })
    }

    pub fn launch(&self, stream: &CudaStream) -> Result<()> {
        unsafe { check_cuda((self.api.cuda_graph_launch)(self.exec, stream.raw), "cudaGraphLaunch") }
    }
}

impl Drop for CudaGraphExec {
    fn drop(&mut self) {
        unsafe {
            if !self.exec.is_null() {
                let _ = (self.api.cuda_graph_exec_destroy)(self.exec);
            }
            if !self.graph.is_null() {
                let _ = (self.api.cuda_graph_destroy)(self.graph);
            }
        }
    }
}

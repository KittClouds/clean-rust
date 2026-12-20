package kitsune_cuda

import "core:fmt"
import win "core:sys/windows"

CUresult    :: distinct i32
CUdevice    :: distinct i32
CUcontext   :: distinct rawptr
CUmodule    :: distinct rawptr
CUfunction  :: distinct rawptr
CUstream    :: distinct rawptr
CUgraph     :: distinct rawptr
CUgraphExec :: distinct rawptr
CUdeviceptr :: distinct u64

CUDA_SUCCESS :: CUresult(0)
CU_MEMHOSTALLOC_PORTABLE :: u32(0x01)
CU_STREAM_NON_BLOCKING :: u32(0x01)
CU_STREAM_CAPTURE_MODE_THREAD_LOCAL :: u32(1)
CU_GRAPH_INSTANTIATE_FLAG_AUTO_FREE_ON_LAUNCH :: u64(1)

Driver_Procs :: struct {
	dll:                         win.HMODULE,
	cuInit:                      proc "system" (flags: u32) -> CUresult,
	cuDeviceGet:                 proc "system" (dev: ^CUdevice, ordinal: i32) -> CUresult,
	cuDeviceGetName:             proc "system" (name: [^]u8, len: i32, dev: CUdevice) -> CUresult,
	cuDevicePrimaryCtxRetain:    proc "system" (pctx: ^CUcontext, dev: CUdevice) -> CUresult,
	cuDevicePrimaryCtxRelease:   proc "system" (dev: CUdevice) -> CUresult,
	cuCtxSetCurrent:             proc "system" (ctx: CUcontext) -> CUresult,
	cuMemGetInfo_v2:             proc "system" (free: ^u64, total: ^u64) -> CUresult,
	cuModuleLoadData:            proc "system" (mod: ^CUmodule, image: rawptr) -> CUresult,
	cuModuleUnload:              proc "system" (mod: CUmodule) -> CUresult,
	cuModuleGetFunction:         proc "system" (hfunc: ^CUfunction, hmod: CUmodule, name: cstring) -> CUresult,
	cuMemAlloc_v2:               proc "system" (dptr: ^CUdeviceptr, bytesize: u64) -> CUresult,
	cuMemFree_v2:                proc "system" (dptr: CUdeviceptr) -> CUresult,
	cuMemsetD8Async:             proc "system" (dstDevice: CUdeviceptr, uc: u8, N: u64, hStream: CUstream) -> CUresult,
	cuMemHostAlloc:              proc "system" (pp: ^rawptr, bytesize: u64, flags: u32) -> CUresult,
	cuMemFreeHost:               proc "system" (p: rawptr) -> CUresult,
	cuMemcpyHtoDAsync_v2:        proc "system" (dstDevice: CUdeviceptr, srcHost: rawptr, ByteCount: u64, hStream: CUstream) -> CUresult,
	cuMemcpyDtoHAsync_v2:        proc "system" (dstHost: rawptr, srcDevice: CUdeviceptr, ByteCount: u64, hStream: CUstream) -> CUresult,
	cuMemcpyDtoDAsync_v2:        proc "system" (dstDevice: CUdeviceptr, srcDevice: CUdeviceptr, ByteCount: u64, hStream: CUstream) -> CUresult,
	cuStreamCreate:              proc "system" (phStream: ^CUstream, flags: u32) -> CUresult,
	cuStreamDestroy_v2:          proc "system" (hStream: CUstream) -> CUresult,
	cuStreamSynchronize:         proc "system" (hStream: CUstream) -> CUresult,
	cuLaunchKernel:              proc "system" (
		f: CUfunction,
		gridDimX, gridDimY, gridDimZ: u32,
		blockDimX, blockDimY, blockDimZ: u32,
		sharedMemBytes: u32,
		hStream: CUstream,
		kernelParams: [^]rawptr,
		extra: [^]rawptr,
	) -> CUresult,
	cuStreamBeginCapture_v2:     proc "system" (hStream: CUstream, mode: u32) -> CUresult,
	cuStreamEndCapture:          proc "system" (hStream: CUstream, phGraph: ^CUgraph) -> CUresult,
	cuGraphInstantiateWithFlags: proc "system" (phGraphExec: ^CUgraphExec, hGraph: CUgraph, flags: u64) -> CUresult,
	cuGraphLaunch:               proc "system" (hGraphExec: CUgraphExec, hStream: CUstream) -> CUresult,
	cuGraphExecDestroy:          proc "system" (hGraphExec: CUgraphExec) -> CUresult,
	cuGraphDestroy:              proc "system" (hGraph: CUgraph) -> CUresult,
}

Driver_Ctx :: struct {
	procs:       Driver_Procs,
	dev:         CUdevice,
	ctx:         CUcontext,
	module:      CUmodule,
	stream:      CUstream,
	device_name: string,
	initialized: bool,
}

@(private)
load_proc :: proc(dll: win.HMODULE, name: cstring, target: ^$T) -> bool {
	p := win.GetProcAddress(dll, name)
	if p == nil {
		fmt.eprintfln("kitsune-cuda: missing CUDA driver proc %s", name)
		return false
	}
	target^ = cast(T)p
	return true
}

driver_load_ptx :: proc(d: ^Driver_Ctx, ptx_bytes: []u8) -> bool {
	if len(ptx_bytes) == 0 do return true
	if d.module != nil {
		_ = d.procs.cuModuleUnload(d.module)
		d.module = nil
	}
	ptx_z := make([]u8, len(ptx_bytes) + 1, context.temp_allocator)
	copy(ptx_z, ptx_bytes)
	ptx_z[len(ptx_bytes)] = 0
	if rc := d.procs.cuModuleLoadData(&d.module, raw_data(ptx_z)); rc != CUDA_SUCCESS {
		fmt.eprintfln("kitsune-cuda: cuModuleLoadData failed (rc=%d)", rc)
		return false
	}
	return true
}

load_func :: proc(d: ^Driver_Ctx, h: ^CUfunction, name: cstring) -> bool {
	if d.module == nil do return false
	rc := d.procs.cuModuleGetFunction(h, d.module, name)
	if rc != CUDA_SUCCESS {
		fmt.eprintfln("kitsune-cuda: missing PTX kernel %s (rc=%d)", name, rc)
		return false
	}
	return true
}

driver_init :: proc(d: ^Driver_Ctx, ptx_bytes: []u8 = nil, ordinal: i32 = 0, allocator := context.allocator) -> bool {
	context.allocator = allocator
	dll_name := win.utf8_to_wstring("nvcuda.dll", context.temp_allocator)
	dll := win.LoadLibraryW(dll_name)
	if dll == nil {
		fmt.eprintln("kitsune-cuda: failed to load nvcuda.dll")
		return false
	}
	d.procs.dll = dll

	ok := true
	ok &= load_proc(dll, "cuInit", &d.procs.cuInit)
	ok &= load_proc(dll, "cuDeviceGet", &d.procs.cuDeviceGet)
	ok &= load_proc(dll, "cuDeviceGetName", &d.procs.cuDeviceGetName)
	ok &= load_proc(dll, "cuDevicePrimaryCtxRetain", &d.procs.cuDevicePrimaryCtxRetain)
	ok &= load_proc(dll, "cuDevicePrimaryCtxRelease", &d.procs.cuDevicePrimaryCtxRelease)
	ok &= load_proc(dll, "cuCtxSetCurrent", &d.procs.cuCtxSetCurrent)
	ok &= load_proc(dll, "cuMemGetInfo_v2", &d.procs.cuMemGetInfo_v2)
	ok &= load_proc(dll, "cuModuleLoadData", &d.procs.cuModuleLoadData)
	ok &= load_proc(dll, "cuModuleUnload", &d.procs.cuModuleUnload)
	ok &= load_proc(dll, "cuModuleGetFunction", &d.procs.cuModuleGetFunction)
	ok &= load_proc(dll, "cuMemAlloc_v2", &d.procs.cuMemAlloc_v2)
	ok &= load_proc(dll, "cuMemFree_v2", &d.procs.cuMemFree_v2)
	ok &= load_proc(dll, "cuMemsetD8Async", &d.procs.cuMemsetD8Async)
	ok &= load_proc(dll, "cuMemHostAlloc", &d.procs.cuMemHostAlloc)
	ok &= load_proc(dll, "cuMemFreeHost", &d.procs.cuMemFreeHost)
	ok &= load_proc(dll, "cuMemcpyHtoDAsync_v2", &d.procs.cuMemcpyHtoDAsync_v2)
	ok &= load_proc(dll, "cuMemcpyDtoHAsync_v2", &d.procs.cuMemcpyDtoHAsync_v2)
	ok &= load_proc(dll, "cuMemcpyDtoDAsync_v2", &d.procs.cuMemcpyDtoDAsync_v2)
	ok &= load_proc(dll, "cuStreamCreate", &d.procs.cuStreamCreate)
	ok &= load_proc(dll, "cuStreamDestroy_v2", &d.procs.cuStreamDestroy_v2)
	ok &= load_proc(dll, "cuStreamSynchronize", &d.procs.cuStreamSynchronize)
	ok &= load_proc(dll, "cuLaunchKernel", &d.procs.cuLaunchKernel)
	ok &= load_proc(dll, "cuStreamBeginCapture_v2", &d.procs.cuStreamBeginCapture_v2)
	ok &= load_proc(dll, "cuStreamEndCapture", &d.procs.cuStreamEndCapture)
	ok &= load_proc(dll, "cuGraphInstantiateWithFlags", &d.procs.cuGraphInstantiateWithFlags)
	ok &= load_proc(dll, "cuGraphLaunch", &d.procs.cuGraphLaunch)
	ok &= load_proc(dll, "cuGraphExecDestroy", &d.procs.cuGraphExecDestroy)
	ok &= load_proc(dll, "cuGraphDestroy", &d.procs.cuGraphDestroy)
	if !ok {
		win.FreeLibrary(dll)
		d^ = {}
		return false
	}

	if d.procs.cuInit(0) != CUDA_SUCCESS {
		win.FreeLibrary(dll)
		d^ = {}
		return false
	}
	if d.procs.cuDeviceGet(&d.dev, ordinal) != CUDA_SUCCESS {
		win.FreeLibrary(dll)
		d^ = {}
		return false
	}
	if d.procs.cuDevicePrimaryCtxRetain(&d.ctx, d.dev) != CUDA_SUCCESS {
		win.FreeLibrary(dll)
		d^ = {}
		return false
	}
	if d.procs.cuCtxSetCurrent(d.ctx) != CUDA_SUCCESS {
		_ = d.procs.cuDevicePrimaryCtxRelease(d.dev)
		win.FreeLibrary(dll)
		d^ = {}
		return false
	}

	name_buf: [128]u8
	if d.procs.cuDeviceGetName(raw_data(name_buf[:]), len(name_buf), d.dev) == CUDA_SUCCESS {
		n := 0
		for n < len(name_buf) && name_buf[n] != 0 { n += 1 }
		if n > 0 {
			out := make([]u8, n, allocator)
			copy(out, name_buf[:n])
			d.device_name = string(out)
		}
	}

	if len(ptx_bytes) > 0 && !driver_load_ptx(d, ptx_bytes) {
		driver_destroy(d, allocator)
		return false
	}

	if rc := d.procs.cuStreamCreate(&d.stream, CU_STREAM_NON_BLOCKING); rc != CUDA_SUCCESS {
		driver_destroy(d, allocator)
		return false
	}

	d.initialized = true
	return true
}

driver_destroy :: proc(d: ^Driver_Ctx, allocator := context.allocator) {
	context.allocator = allocator
	if d.procs.dll != nil {
		if d.ctx != nil {
			_ = d.procs.cuCtxSetCurrent(d.ctx)
		}
		if d.stream != nil {
			_ = d.procs.cuStreamDestroy_v2(d.stream)
		}
		if d.module != nil {
			_ = d.procs.cuModuleUnload(d.module)
		}
		if d.ctx != nil {
			_ = d.procs.cuDevicePrimaryCtxRelease(d.dev)
		}
		win.FreeLibrary(d.procs.dll)
	}
	if len(d.device_name) > 0 {
		delete(d.device_name, allocator)
	}
	d^ = {}
}

cu_alloc :: proc(d: ^Driver_Ctx, bytes: u64) -> (CUdeviceptr, bool) {
	ptr: CUdeviceptr
	rc := d.procs.cuMemAlloc_v2(&ptr, max(bytes, 4))
	return ptr, rc == CUDA_SUCCESS
}

cu_free :: proc(d: ^Driver_Ctx, ptr: ^CUdeviceptr) {
	if ptr^ != 0 {
		_ = d.procs.cuMemFree_v2(ptr^)
		ptr^ = 0
	}
}

pinned_alloc :: proc(d: ^Driver_Ctx, nbytes: u64) -> (rawptr, bool) {
	p: rawptr
	rc := d.procs.cuMemHostAlloc(&p, max(nbytes, 16), CU_MEMHOSTALLOC_PORTABLE)
	return p, rc == CUDA_SUCCESS
}

pinned_free :: proc(d: ^Driver_Ctx, p: ^rawptr) {
	if p^ != nil {
		_ = d.procs.cuMemFreeHost(p^)
		p^ = nil
	}
}

dev_alloc_upload :: proc(d: ^Driver_Ctx, data: []$T, bytes_counter: ^u64) -> (CUdeviceptr, bool) {
	nbytes := u64(len(data) * size_of(T))
	ptr, ok := cu_alloc(d, nbytes)
	if !ok do return 0, false
	if d.procs.cuMemcpyHtoDAsync_v2(ptr, raw_data(data), nbytes, d.stream) != CUDA_SUCCESS {
		cu_free(d, &ptr)
		return 0, false
	}
	if bytes_counter != nil {
		bytes_counter^ += nbytes
	}
	return ptr, true
}

dev_alloc_track :: proc(d: ^Driver_Ctx, nbytes: u64, bytes_counter: ^u64) -> (CUdeviceptr, bool) {
	ptr, ok := cu_alloc(d, nbytes)
	if !ok do return 0, false
	if bytes_counter != nil {
		bytes_counter^ += nbytes
	}
	return ptr, true
}

cu_launch :: #force_inline proc(
	d: ^Driver_Ctx,
	fn: CUfunction,
	gx, gy, gz: u32,
	bx, by, bz: u32,
	params: []rawptr,
	shared_bytes: u32 = 0,
) -> bool {
	rc := d.procs.cuLaunchKernel(fn, gx, gy, gz, bx, by, bz, shared_bytes, d.stream, raw_data(params), nil)
	return rc == CUDA_SUCCESS
}

stream_sync :: #force_inline proc(d: ^Driver_Ctx) -> bool {
	return d.procs.cuStreamSynchronize(d.stream) == CUDA_SUCCESS
}

package graph_render_v2_bench

import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"
import windows "core:sys/windows"
import gr "../src"
import wgpu "vendor:wgpu"

// ---------------------------------------------------------------------------
// Allocation counting (Odin allocator only; WGPU/native driver excluded)

Persistent_Alloc_State :: struct {
	backing: mem.Allocator,
	allocs:  u64,
	resizes: u64,
	bytes:   u64,
}

Persistent_Alloc_Telemetry :: struct {
	allocs:  u64,
	resizes: u64,
	bytes:   u64,
}

persistent_count_alloc :: proc(
	allocator_data: rawptr,
	mode: mem.Allocator_Mode,
	size, alignment: int,
	old_memory: rawptr,
	old_size: int,
	location := #caller_location,
) -> ([]byte, mem.Allocator_Error) {
	state := cast(^Persistent_Alloc_State)allocator_data
	switch mode {
	case .Alloc, .Alloc_Non_Zeroed:
		state.allocs += 1
		state.bytes += u64(size)
	case .Resize, .Resize_Non_Zeroed:
		state.resizes += 1
		state.bytes += u64(size)
	case .Free, .Free_All, .Query_Features, .Query_Info:
	}
	return state.backing.procedure(state.backing.data, mode, size, alignment, old_memory, old_size, location)
}

// ---------------------------------------------------------------------------
// Instrumented GPU session (heap-allocated so callback userdata stays stable)

Bench_Gpu :: struct {
	instance:         wgpu.Instance,
	adapter:          wgpu.Adapter,
	device:           wgpu.Device,
	queue:            wgpu.Queue,
	request:          gr.Gpu_Request_Result,
	errors:           gr.Gpu_Error_Telemetry,
	timestamps:       bool,
	adapter_name:     [128]u8,
	adapter_name_len: int,
}

bench_gpu_open :: proc(backend: wgpu.BackendType) -> (gpu: ^Bench_Gpu, ok: bool) {
	gpu = new(Bench_Gpu)
	gpu.instance = wgpu.CreateInstance()
	if gpu.instance == nil { free(gpu); return nil, false }
	options := wgpu.RequestAdapterOptions{featureLevel=.Core, powerPreference=.HighPerformance, backendType=backend}
	_ = wgpu.InstanceRequestAdapter(gpu.instance, &options, {mode=.AllowProcessEvents, callback=gr.gpu_adapter_callback, userdata1=&gpu.request})
	if !gr.gpu_wait_process_events(gpu.instance, &gpu.request.adapter_done) || gpu.request.adapter_status != .Success || gpu.request.adapter == nil {
		bench_gpu_close(gpu)
		return nil, false
	}
	gpu.adapter = gpu.request.adapter
	info, info_status := wgpu.AdapterGetInfo(gpu.adapter)
	if info_status == .Success {
		gpu.adapter_name_len = min(len(info.device), len(gpu.adapter_name))
		copy(gpu.adapter_name[:], transmute([]u8)info.device)
		wgpu.AdapterInfoFreeMembers(info)
	}
	gpu.device, gpu.timestamps = gr.gpu_request_instrumented_device(gpu.instance, gpu.adapter, &gpu.request, &gpu.errors)
	if gpu.device == nil {
		bench_gpu_close(gpu)
		return nil, false
	}
	gpu.queue = wgpu.DeviceGetQueue(gpu.device)
	return gpu, gpu.queue != nil
}

bench_gpu_close :: proc(gpu: ^Bench_Gpu) {
	if gpu == nil do return
	if gpu.queue != nil do wgpu.QueueRelease(gpu.queue)
	if gpu.device != nil {
		wgpu.DeviceRelease(gpu.device)
		wgpu.InstanceProcessEvents(gpu.instance)
	}
	if gpu.adapter != nil do wgpu.AdapterRelease(gpu.adapter)
	if gpu.instance != nil do wgpu.InstanceRelease(gpu.instance)
	free(gpu)
}

bench_gpu_adapter_name :: proc(gpu: ^Bench_Gpu) -> string {
	return string(gpu.adapter_name[:gpu.adapter_name_len])
}

// Error counts carried from every instrumented device of the run.
Run_Error_Totals :: struct {
	surface_smoke:    gr.Gpu_Error_Telemetry,
	depth_probe:      gr.Gpu_Error_Telemetry,
	persistent:       gr.Gpu_Error_Telemetry,
	control_expected: u32,
	control_counted:  u32,
}

// Positive control on a throwaway device: one deliberately invalid buffer
// (MapRead together with Storage is not a legal usage) must be counted once.
run_error_counter_control :: proc(backend: wgpu.BackendType, totals: ^Run_Error_Totals) -> bool {
	gpu, ok := bench_gpu_open(backend)
	if !ok do return false
	defer bench_gpu_close(gpu)
	bad := wgpu.DeviceCreateBuffer(gpu.device, &wgpu.BufferDescriptor{label="pass-3 deliberate validation error", usage={.MapRead, .Storage}, size=256})
	if bad != nil do wgpu.BufferRelease(bad)
	_ = wgpu.DevicePoll(gpu.device, true)
	for _ in 0..<64 do wgpu.InstanceProcessEvents(gpu.instance)
	totals.control_expected = 1
	totals.control_counted = gr.gpu_error_total(gpu.errors)
	fmt.printf("Validation-error counter control on %v: expected=1 counted=%d (validation=%d)\n", backend, totals.control_counted, gpu.errors.validation)
	return gpu.errors.validation == 1 && totals.control_counted == 1
}

// ---------------------------------------------------------------------------
// Surface smoke and depth probe (a002 checks, now on instrumented devices)

surface_smoke_wndproc :: proc "system" (hwnd: windows.HWND, message: windows.UINT, wparam: windows.WPARAM, lparam: windows.LPARAM) -> windows.LRESULT {
	return windows.DefWindowProcW(hwnd, message, wparam, lparam)
}

run_surface_smoke :: proc(backend: wgpu.BackendType, totals: ^Run_Error_Totals) -> bool {
	gpu, gpu_ok := bench_gpu_open(backend)
	if !gpu_ok do return false
	defer bench_gpu_close(gpu)
	defer totals.surface_smoke = gpu.errors
	instance, device, queue := gpu.instance, gpu.device, gpu.queue
	hinstance := windows.GetModuleHandleW(nil)
	hinstance_handle := cast(windows.HANDLE)hinstance
	class_name: [64]u16
	class_wide := windows.utf8_to_wstring_buf(class_name[:], "GraphRenderV2SurfaceSmoke")
	window_name: [64]u16
	window_wide := windows.utf8_to_wstring_buf(window_name[:], "Graph Render V2 Surface Smoke")
	window_class := windows.WNDCLASSEXW{
		cbSize = size_of(windows.WNDCLASSEXW),
		style = windows.CS_HREDRAW | windows.CS_VREDRAW,
		lpfnWndProc = surface_smoke_wndproc,
		hInstance = hinstance_handle,
		lpszClassName = class_wide,
	}
	if windows.RegisterClassExW(&window_class) == 0 do return false
	defer windows.UnregisterClassW(class_wide, hinstance_handle)
	hwnd := windows.CreateWindowExW(0, class_wide, window_wide, windows.WS_OVERLAPPEDWINDOW, windows.CW_USEDEFAULT, windows.CW_USEDEFAULT, 640, 360, nil, nil, hinstance_handle, nil)
	if hwnd == nil do return false
	defer windows.DestroyWindow(hwnd)
	_ = windows.ShowWindow(hwnd, windows.SW_HIDE)
	surface, surface_format, surface_err := gr.surface_create_from_hwnd(instance, gpu.adapter, device, rawptr(hinstance), rawptr(hwnd), 640, 360)
	if surface_err != .None { fmt.eprintln("HWND surface creation failed:", surface_err); return false }
	defer gr.surface_destroy(&surface)
	engine, engine_err := gr.engine_create(device, queue, surface_format, ARCHIVES[1], "shaders/v2_cull_bricks.wgsl", "shaders/v2_render_bricks.wgsl", .Compact_48MiB, 8, false)
	if engine_err != .None { fmt.eprintln("surface smoke engine failed:", engine_err); return false }
	defer gr.engine_destroy(&engine)
	archive, archive_err := gr.archive_open(ARCHIVES[1])
	if archive_err != .None do return false
	defer gr.archive_close(&archive)
	camera, camera_err := gr.camera_focus_archive(archive.header, {0,0,0}, 1250, 2200, 0.5, 640, 360)
	if camera_err != .None do return false
	depth_texture := surface_depth_texture(device, 640, 360)
	if depth_texture == nil do return false
	depth_view := wgpu.TextureCreateView(depth_texture)
	if depth_view == nil do return false
	defer {
		if depth_view != nil do wgpu.TextureViewRelease(depth_view)
		if depth_texture != nil do wgpu.TextureRelease(depth_texture)
	}
	for frame_idx in 0..<10 {
		if frame_idx == 5 {
			if gr.surface_resize(&surface, 800, 450) != .None do return false
			wgpu.TextureViewRelease(depth_view)
			wgpu.TextureRelease(depth_texture)
			depth_view = nil
			depth_texture = nil
			depth_texture = surface_depth_texture(device, 800, 450)
			if depth_texture == nil do return false
			depth_view = wgpu.TextureCreateView(depth_texture)
			if depth_view == nil do return false
		}
		frame, acquire_err := gr.surface_acquire_frame(&surface)
		if acquire_err != .None { fmt.eprintln("surface texture acquire failed:", frame_idx, acquire_err); return false }
		encoder := wgpu.DeviceCreateCommandEncoder(device)
		if encoder == nil { _ = gr.surface_present_frame(&surface, &frame); return false }
		_, prep_err := gr.engine_prepare_frame(&engine, encoder, camera, surface.config.width, surface.config.height, true, 1, 32)
		if prep_err != .None { wgpu.CommandEncoderRelease(encoder); _ = gr.surface_present_frame(&surface, &frame); return false }
		colors := [1]wgpu.RenderPassColorAttachment{{view=frame.view, depthSlice=wgpu.DEPTH_SLICE_UNDEFINED, loadOp=.Clear, storeOp=.Store, clearValue={0.002,0.004,0.02,1}}}
		depth_attachment := wgpu.RenderPassDepthStencilAttachment{view=depth_view, depthLoadOp=.Clear, depthStoreOp=.Store, depthClearValue=1}
		pass := wgpu.CommandEncoderBeginRenderPass(encoder, &wgpu.RenderPassDescriptor{colorAttachmentCount=1, colorAttachments=raw_data(colors[:]), depthStencilAttachment=&depth_attachment})
		if pass == nil { wgpu.CommandEncoderRelease(encoder); _ = gr.surface_present_frame(&surface, &frame); return false }
		_ = gr.engine_render_in_pass(&engine, pass, true)
		wgpu.RenderPassEncoderEnd(pass)
		wgpu.RenderPassEncoderRelease(pass)
		command := wgpu.CommandEncoderFinish(encoder)
		wgpu.CommandEncoderRelease(encoder)
		if command == nil { _ = gr.surface_present_frame(&surface, &frame); return false }
		commands := [1]wgpu.CommandBuffer{command}
		wgpu.QueueSubmit(queue, commands[:])
		wgpu.CommandBufferRelease(command)
		if gr.surface_present_frame(&surface, &frame) != .None || !gr.gpu_wait_queue(instance, device, queue) do return false
	}
	fmt.printf("Hidden HWND surface smoke passed on %v: 10 frames, 640x360 -> 800x450 resize, present/acquire/destroy clean; errors=%d\n", backend, gr.gpu_error_total(gpu.errors))
	return gr.gpu_error_total(gpu.errors) == 0
}

surface_depth_texture :: proc(device: wgpu.Device, width, height: u32) -> wgpu.Texture {
	return wgpu.DeviceCreateTexture(device, &wgpu.TextureDescriptor{usage={.RenderAttachment}, dimension=._2D, size={width=width,height=height,depthOrArrayLayers=1}, format=.Depth32Float, mipLevelCount=1, sampleCount=1})
}

run_depth_occlusion_probe :: proc(backend: wgpu.BackendType, totals: ^Run_Error_Totals) -> bool {
	gpu, gpu_ok := bench_gpu_open(backend)
	if !gpu_ok do return false
	defer bench_gpu_close(gpu)
	defer totals.depth_probe = gpu.errors
	instance, device, queue := gpu.instance, gpu.device, gpu.queue
	engine, create_err := gr.engine_create(device, queue, .RGBA8Unorm, ARCHIVES[1], "shaders/v2_cull_bricks.wgsl", "shaders/v2_render_bricks.wgsl", .Compact_48MiB, 8, false)
	if create_err != .None { fmt.eprintln("depth probe engine create failed:", create_err); return false }
	defer gr.engine_destroy(&engine)
	for i in 0..<len(engine.archive.bricks) {
		engine.archive.bricks[i].node_count = 0
		engine.archive.bricks[i].proxy_radius = 0
	}
	probe_brick := engine.archive.bricks[0]
	probe_brick.aabb_min = {-1,-1,-1}
	probe_brick.aabb_max = {1,1,1}
	probe_brick.centroid = {0,0,0}
	probe_brick.proxy_radius = 2
	probe_brick.node_count = 2
	probe_brick.edge_count = 0
	engine.archive.bricks[0] = probe_brick
	wgpu.QueueWriteBuffer(queue, engine.brick_buffer, 0, raw_data(engine.archive.bricks), uint(len(engine.archive.bricks)*size_of(gr.Brick_Meta)))
	color := wgpu.DeviceCreateTexture(device, &wgpu.TextureDescriptor{usage={.RenderAttachment,.CopySrc}, dimension=._2D, size={width=64,height=64,depthOrArrayLayers=1}, format=.RGBA8Unorm, mipLevelCount=1, sampleCount=1})
	if color == nil do return false
	defer wgpu.TextureRelease(color)
	color_view := wgpu.TextureCreateView(color)
	if color_view == nil do return false
	defer wgpu.TextureViewRelease(color_view)
	depth := wgpu.DeviceCreateTexture(device, &wgpu.TextureDescriptor{usage={.RenderAttachment}, dimension=._2D, size={width=64,height=64,depthOrArrayLayers=1}, format=.Depth32Float, mipLevelCount=1, sampleCount=1})
	if depth == nil do return false
	defer wgpu.TextureRelease(depth)
	depth_view := wgpu.TextureCreateView(depth)
	if depth_view == nil do return false
	defer wgpu.TextureViewRelease(depth_view)
	readback := wgpu.DeviceCreateBuffer(device, &wgpu.BufferDescriptor{usage={.MapRead,.CopyDst}, size=64*64*4})
	if readback == nil do return false
	defer wgpu.BufferRelease(readback)
	camera, camera_err := gr.camera_orthographic({0,0,0}, 1, 2, 1, engine.archive.header.brick_count, 64, 64)
	if camera_err != .None do return false
	camera.mode_flags[1] = 0
	camera.viewport_params[3] = 8
	encoder := wgpu.DeviceCreateCommandEncoder(device)
	if encoder == nil do return false
	_, prep_err := gr.engine_prepare_frame(&engine, encoder, camera, 64, 64, false, 1, 1)
	if prep_err != .None { wgpu.CommandEncoderRelease(encoder); return false }
	if engine.pool.brick_to_slot[0] == gr.NOT_RESIDENT { wgpu.CommandEncoderRelease(encoder); return false }
	near_node := gr.Node_Hot{qx=32768, qy=32768, qz=45874, qrad=10000, color_rgba8=gr.pack_rgba8(1,0.02,0.02,1)}
	far_node := gr.Node_Hot{qx=32768, qy=32768, qz=19660, qrad=10000, color_rgba8=gr.pack_rgba8(0.02,0.02,1,1)}
	nodes := [2]gr.Node_Hot{near_node, far_node}
	slot := engine.pool.brick_to_slot[0]
	wgpu.QueueWriteBuffer(queue, engine.node_pool, u64(slot)*gr.NODES_PER_BRICK*gr.NODE_HOT_BYTES, raw_data(nodes[:]), size_of(nodes))
	colors := [1]wgpu.RenderPassColorAttachment{{view=color_view, depthSlice=wgpu.DEPTH_SLICE_UNDEFINED, loadOp=.Clear, storeOp=.Store, clearValue={0,0,0,1}}}
	depth_attachment := wgpu.RenderPassDepthStencilAttachment{view=depth_view, depthLoadOp=.Clear, depthStoreOp=.Store, depthClearValue=1}
	pass := wgpu.CommandEncoderBeginRenderPass(encoder, &wgpu.RenderPassDescriptor{colorAttachmentCount=1, colorAttachments=raw_data(colors[:]), depthStencilAttachment=&depth_attachment})
	if pass == nil { wgpu.CommandEncoderRelease(encoder); return false }
	if gr.engine_render_in_pass(&engine, pass, false) != .None { wgpu.RenderPassEncoderEnd(pass); wgpu.RenderPassEncoderRelease(pass); wgpu.CommandEncoderRelease(encoder); return false }
	wgpu.RenderPassEncoderEnd(pass)
	wgpu.RenderPassEncoderRelease(pass)
	wgpu.CommandEncoderCopyTextureToBuffer(encoder, &wgpu.TexelCopyTextureInfo{texture=color, mipLevel=0, aspect=.All}, &wgpu.TexelCopyBufferInfo{layout={offset=0,bytesPerRow=256,rowsPerImage=64},buffer=readback}, &wgpu.Extent3D{width=64,height=64,depthOrArrayLayers=1})
	command := wgpu.CommandEncoderFinish(encoder)
	wgpu.CommandEncoderRelease(encoder)
	if command == nil do return false
	commands := [1]wgpu.CommandBuffer{command}
	wgpu.QueueSubmit(queue, commands[:])
	wgpu.CommandBufferRelease(command)
	if !gr.gpu_wait_queue(instance, device, queue) do return false
	request: gr.Gpu_Request_Result
	_ = wgpu.BufferMapAsync(readback, {.Read}, 0, 64*64*4, {mode=.AllowProcessEvents,callback=gr.gpu_map_callback,userdata1=&request})
	_ = wgpu.DevicePoll(device, true)
	if !gr.gpu_wait_process_events(instance, &request.map_result.done) || request.map_result.status != .Success do return false
	pixels := wgpu.BufferGetConstMappedRange(readback, 0, 64*64*4)
	if len(pixels) < 64*64*4 { wgpu.BufferUnmap(readback); return false }
	center := (([^]u8)(raw_data(pixels)))[(32*64+32)*4:]
	red, blue := center[0], center[2]
	wgpu.BufferUnmap(readback)
	if red <= blue {
		fmt.eprintln("Depth32Float occlusion probe failed: center pixel RGB red/blue=", red, blue)
		return false
	}
	fmt.printf("Depth32Float micro-node occlusion passed on %v: center RGB red=%d blue=%d; errors=%d\n", backend, red, blue, gr.gpu_error_total(gpu.errors))
	return gr.gpu_error_total(gpu.errors) == 0
}

// ---------------------------------------------------------------------------
// Persistent validation

POSE_FRAMES :: 120

Persistent_Pose_Stats :: struct {
	name:         string,
	prepare_ms:   [POSE_FRAMES]f64,
	frame_ms:     [POSE_FRAMES]f64, // CPU submit to fence (DevicePoll wait)
	gpu_frame_ms: [POSE_FRAMES]f64, // GPU timestamps: cull begin to render end
	gpu_compute_ms: [POSE_FRAMES]f64,
	gpu_render_ms:  [POSE_FRAMES]f64,
	gpu_frames:     int,
	gpu_ordered:    int,
	counters:     gr.Indirect_Counters,
	stream:       gr.Pool_Stream_Telemetry,
	allocs:       u64,
	resizes:      u64,
	alloc_bytes:  u64,
	warmup:       u32,
	converged:    bool,
	pixels_first: gr.Gpu_Pixel_Readback,
	pixels_again: gr.Gpu_Pixel_Readback,
	diff_pixels:  u64, // pixels whose RGBA differs between the two readbacks
	diff_max:     u8,  // largest per-channel absolute difference
	micro_same_set:   bool, // micro_list of the two repeat frames: same (brick, slot) multiset
	micro_same_order: bool, // ... and same sequence
	vram_after:   gr.Gpu_Vram_Sample,
}

Vram_Tier_Sample :: struct {
	tier:        gr.Vram_Pool_Tier,
	pool_bytes:  u64,
	sample:      gr.Gpu_Vram_Sample,
}

Persistent_Context :: struct {
	gpu:          ^Bench_Gpu,
	engine:       ^gr.Brick_Engine_V2,
	color:        wgpu.Texture,
	color_view:   wgpu.TextureView,
	depth_view:   wgpu.TextureView,
	timer:        gr.Gpu_Frame_Timer,
	vram:         gr.Gpu_Vram_Probe,
	vram_ok:      bool,
	vram_peak:    u64,
}

persistent_vram_sample :: proc(ctx: ^Persistent_Context) -> gr.Gpu_Vram_Sample {
	if !ctx.vram_ok do return {}
	sample := gr.gpu_vram_sample(&ctx.vram)
	if sample.ok && sample.local_usage > ctx.vram_peak do ctx.vram_peak = sample.local_usage
	return sample
}

run_persistent_validation :: proc(backend: wgpu.BackendType, totals: ^Run_Error_Totals) -> bool {
	gpu, gpu_ok := bench_gpu_open(backend)
	if !gpu_ok do return false
	defer bench_gpu_close(gpu)
	defer totals.persistent = gpu.errors
	ctx := Persistent_Context{gpu = gpu}
	ctx.vram, ctx.vram_ok = gr.gpu_vram_probe_open(bench_gpu_adapter_name(gpu))
	defer if ctx.vram_ok do gr.gpu_vram_probe_close(&ctx.vram)
	vram_device_only := persistent_vram_sample(&ctx)
	if gpu.timestamps {
		timer, timer_ok := gr.gpu_frame_timer_create(gpu.device, gpu.queue)
		if !timer_ok { fmt.eprintln("GPU timestamp timer creation failed"); return false }
		ctx.timer = timer
	}
	defer gr.gpu_frame_timer_destroy(&ctx.timer)

	engine, engine_err := gr.engine_create(gpu.device, gpu.queue, .RGBA8Unorm, ARCHIVES[1], "shaders/v2_cull_bricks.wgsl", "shaders/v2_render_bricks.wgsl", .Compact_48MiB, 8, false)
	if engine_err != .None {
		fmt.eprintln("persistent engine creation failed:", engine_err)
		return false
	}
	defer gr.engine_destroy(&engine)
	ctx.engine = &engine
	if !gr.gpu_wait_queue(gpu.instance, gpu.device, gpu.queue) do return false
	vram_engine_compact := persistent_vram_sample(&ctx)

	tier_samples: [4]Vram_Tier_Sample
	tier_sequence := [4]gr.Vram_Pool_Tier{.Standard_96MiB, .Ultra_192MiB, .Compact_48MiB, .Standard_96MiB}
	for tier, i in tier_sequence {
		if gr.engine_set_pool_tier(&engine, tier) != .None {
			fmt.eprintln("persistent tier reallocation failed:", tier)
			return false
		}
		if !gr.gpu_wait_queue(gpu.instance, gpu.device, gpu.queue) do return false
		nodes, edges := gr.gpu_pool_buffer_sizes(tier)
		tier_samples[i] = Vram_Tier_Sample{tier = tier, pool_bytes = nodes + edges, sample = persistent_vram_sample(&ctx)}
	}

	ctx.color = wgpu.DeviceCreateTexture(gpu.device, &wgpu.TextureDescriptor{
		label = "persistent 120-frame color target",
		usage = {.RenderAttachment, .CopySrc},
		dimension = ._2D,
		size = {width=1920, height=1080, depthOrArrayLayers=1},
		format = .RGBA8Unorm,
		mipLevelCount = 1,
		sampleCount = 1,
	})
	if ctx.color == nil do return false
	defer wgpu.TextureRelease(ctx.color)
	ctx.color_view = wgpu.TextureCreateView(ctx.color)
	if ctx.color_view == nil do return false
	defer wgpu.TextureViewRelease(ctx.color_view)
	depth := wgpu.DeviceCreateTexture(gpu.device, &wgpu.TextureDescriptor{
		label = "persistent 120-frame Depth32Float target",
		usage = {.RenderAttachment},
		dimension = ._2D,
		size = {width=1920, height=1080, depthOrArrayLayers=1},
		format = .Depth32Float,
		mipLevelCount = 1,
		sampleCount = 1,
	})
	if depth == nil do return false
	defer wgpu.TextureRelease(depth)
	ctx.depth_view = wgpu.TextureCreateView(depth)
	if ctx.depth_view == nil do return false
	defer wgpu.TextureViewRelease(ctx.depth_view)

	archive, archive_err := gr.archive_open(ARCHIVES[1])
	if archive_err != .None do return false
	defer gr.archive_close(&archive)
	pose_a, err_a := gr.camera_fit_archive(archive.header, 1920, 1080)
	pose_b, err_b := gr.camera_focus_archive(archive.header, {0,0,0}, 1250, 2200, 0.5, 1920, 1080)
	pose_c, err_c := gr.camera_focus_archive(archive.header, {-1350,-630,-1350}, 160, 300, 5, 1920, 1080)
	if err_a != .None || err_b != .None || err_c != .None do return false

	stats := new([5]Persistent_Pose_Stats)
	defer free(stats)
	stats[0].name = "C"
	stats[1].name = "A"
	stats[2].name = "B"
	stats[3].name = "D_upload_8"
	stats[4].name = "D_upload_16"
	if !run_persistent_fixed_pose(&ctx, pose_c, 32, &stats[0]) { fmt.eprintln("persistent Pose C failed"); return false }
	if stats[0].counters.micro_brick_count != 256 || stats[0].counters.micro_node_instance_count != 1_048_576 || stats[0].counters.micro_edge_instance_count != 1_048_576 { fmt.eprintln("persistent Pose C counters off"); return false }
	if !run_persistent_fixed_pose(&ctx, pose_a, 32, &stats[1]) { fmt.eprintln("persistent Pose A failed"); return false }
	if !run_persistent_fixed_pose(&ctx, pose_b, 32, &stats[2]) { fmt.eprintln("persistent Pose B failed"); return false }
	if !run_persistent_flythrough(&ctx, &archive, 8, &stats[3]) { fmt.eprintln("persistent Pose D max_uploads=8 failed"); return false }
	if !run_persistent_flythrough(&ctx, &archive, 16, &stats[4]) { fmt.eprintln("persistent Pose D max_uploads=16 failed"); return false }
	_ = gr.gpu_wait_queue(gpu.instance, gpu.device, gpu.queue)
	wgpu.InstanceProcessEvents(gpu.instance)

	pmc: windows.PROCESS_MEMORY_COUNTERS
	pmc.cb = size_of(windows.PROCESS_MEMORY_COUNTERS)
	if !windows.GetProcessMemoryInfo(windows.GetCurrentProcess(), &pmc, pmc.cb) do return false
	for s in stats {
		fmt.printf("Persistent %v Pose %s: micro=%d CPU fence p50/p99=%.3f/%.3f ms GPU frame p50/p99=%.3f/%.3f ms (ordered %d/%d) pixels stable=%t diff=%d max=%d micro same set/order=%t/%t nonbg=%d\n",
			backend, s.name, s.counters.micro_brick_count, s.frame_ms[59], s.frame_ms[118], s.gpu_frame_ms[59], s.gpu_frame_ms[118], s.gpu_ordered, s.gpu_frames,
			s.pixels_first.ok && s.pixels_again.ok && s.pixels_first.blake3 == s.pixels_again.blake3, s.diff_pixels, s.diff_max, s.micro_same_set, s.micro_same_order, s.pixels_first.non_background)
	}
	write_a003_receipt(backend, &ctx, stats, tier_samples[:], vram_device_only, vram_engine_compact, u64(pmc.PeakWorkingSetSize), &gpu.errors)
	return gr.gpu_error_total(gpu.errors) == 0
}

persistent_read_gpu_times :: proc(ctx: ^Persistent_Context, stats: ^Persistent_Pose_Stats) -> bool {
	if !ctx.gpu.timestamps do return true
	times: [gr.GPU_TIMER_MAX_FRAMES]gr.Gpu_Frame_Times
	count, ok := gr.gpu_frame_timer_read(&ctx.timer, ctx.gpu.instance, ctx.gpu.device, ctx.gpu.queue, times[:])
	if !ok || count != POSE_FRAMES do return false
	stats.gpu_frames = count
	for i in 0..<count {
		if times[i].ordered do stats.gpu_ordered += 1
		stats.gpu_frame_ms[i] = times[i].frame_ms
		stats.gpu_compute_ms[i] = times[i].compute_ms
		stats.gpu_render_ms[i] = times[i].render_ms
	}
	slice.sort(stats.gpu_frame_ms[:])
	slice.sort(stats.gpu_compute_ms[:])
	slice.sort(stats.gpu_render_ms[:])
	return true
}

// After the measured frames: read the color target (last measured frame), render
// one more frame of the same pose, read again. Equal digests = stable output.
persistent_read_pose_pixels :: proc(ctx: ^Persistent_Context, camera: gr.V2_Camera_Uniform, max_uploads: u32, stats: ^Persistent_Pose_Stats) -> bool {
	gpu := ctx.gpu
	first := make([]u8, 1920*1080*4)
	defer delete(first)
	again := make([]u8, 1920*1080*4)
	defer delete(again)
	stats.pixels_first = gr.gpu_readback_rgba8(gpu.instance, gpu.device, gpu.queue, ctx.color, 1920, 1080, first)
	micro_first, micro_again: [512]u32
	if !read_buffer_u32(gpu, ctx.engine.micro_buffer, micro_first[:]) do return false
	_, _, _, err, _ := persistent_submit_frame(ctx, camera, max_uploads, false)
	if err != .None do return false
	stats.pixels_again = gr.gpu_readback_rgba8(gpu.instance, gpu.device, gpu.queue, ctx.color, 1920, 1080, again)
	if !read_buffer_u32(gpu, ctx.engine.micro_buffer, micro_again[:]) do return false
	used := int(min(stats.counters.micro_brick_count, 256))
	stats.micro_same_order = slice.equal(micro_first[:used*2], micro_again[:used*2])
	pairs_first, pairs_again: [256]u64
	for i in 0..<used {
		pairs_first[i] = u64(micro_first[2*i]) << 32 | u64(micro_first[2*i+1])
		pairs_again[i] = u64(micro_again[2*i]) << 32 | u64(micro_again[2*i+1])
	}
	slice.sort(pairs_first[:used])
	slice.sort(pairs_again[:used])
	stats.micro_same_set = slice.equal(pairs_first[:used], pairs_again[:used])
	for px := 0; px < len(first); px += 4 {
		differs := false
		for ch in 0..<4 {
			a, b := first[px+ch], again[px+ch]
			delta := a - b if a > b else b - a
			if delta != 0 do differs = true
			if delta > stats.diff_max do stats.diff_max = delta
		}
		if differs do stats.diff_pixels += 1
	}
	stats.vram_after = persistent_vram_sample(ctx)
	return stats.pixels_first.ok && stats.pixels_again.ok
}

run_persistent_fixed_pose :: proc(ctx: ^Persistent_Context, camera: gr.V2_Camera_Uniform, max_uploads: u32, stats: ^Persistent_Pose_Stats) -> bool {
	for _ in 0..<64 {
		_, _, telemetry, err, allocation := persistent_submit_frame(ctx, camera, max_uploads, false)
		if err != .None do return false
		add_persistent_alloc_telemetry(stats, allocation)
		if allocation.allocs != 0 || allocation.resizes != 0 || allocation.bytes != 0 do return false
		stats.warmup += 1
		add_stream_telemetry(&stats.stream, telemetry)
		if telemetry.pending_stream_bricks == 0 { stats.converged = true; break }
	}
	if !stats.converged do return false
	for i in 0..<POSE_FRAMES {
		prepare, elapsed, telemetry, err, allocation := persistent_submit_frame(ctx, camera, max_uploads, true)
		if err != .None || telemetry.pending_stream_bricks != 0 do return false
		add_persistent_alloc_telemetry(stats, allocation)
		if allocation.allocs != 0 || allocation.resizes != 0 || allocation.bytes != 0 do return false
		stats.prepare_ms[i] = prepare
		stats.frame_ms[i] = elapsed
		add_stream_telemetry(&stats.stream, telemetry)
	}
	if !persistent_read_gpu_times(ctx, stats) do return false
	if !read_persistent_counters(ctx.gpu, ctx.engine.indirect_buffer, &stats.counters) do return false
	if !persistent_read_pose_pixels(ctx, camera, max_uploads, stats) do return false
	slice.sort(stats.prepare_ms[:])
	slice.sort(stats.frame_ms[:])
	return true
}

run_persistent_flythrough :: proc(ctx: ^Persistent_Context, archive: ^gr.Graph_Archive, max_uploads: u32, stats: ^Persistent_Pose_Stats) -> bool {
	// Force a fresh Standard pool so the 8-upload and 16-upload trials start equally cold.
	if gr.engine_set_pool_tier(ctx.engine, .Ultra_192MiB) != .None || gr.engine_set_pool_tier(ctx.engine, .Standard_96MiB) != .None do return false
	for frame_idx in 0..<POSE_FRAMES {
		cluster := u32((frame_idx / 8) % 16)
		center := [3]f32{
			f32(i32(cluster%4)*900 - 1350),
			f32(i32((cluster/4)%4)*420 - 630),
			-1350,
		}
		camera, camera_err := gr.camera_focus_archive(archive.header, center, 160, 300, 5, 1920, 1080)
		if camera_err != .None do return false
		prepare, elapsed, telemetry, err, allocation := persistent_submit_frame(ctx, camera, max_uploads, true)
		if err != .None do return false
		add_persistent_alloc_telemetry(stats, allocation)
		if allocation.allocs != 0 || allocation.resizes != 0 || allocation.bytes != 0 do return false
		stats.prepare_ms[frame_idx] = prepare
		stats.frame_ms[frame_idx] = elapsed
		add_stream_telemetry(&stats.stream, telemetry)
	}
	if !persistent_read_gpu_times(ctx, stats) do return false
	final_cluster := u32(15)
	final_center := [3]f32{f32(i32(final_cluster%4)*900 - 1350), f32(i32((final_cluster/4)%4)*420 - 630), -1350}
	final_camera, camera_err := gr.camera_focus_archive(archive.header, final_center, 160, 300, 5, 1920, 1080)
	if camera_err != .None do return false
	for _ in 0..<256 {
		_, _, telemetry, err, allocation := persistent_submit_frame(ctx, final_camera, max_uploads, false)
		if err != .None do return false
		add_persistent_alloc_telemetry(stats, allocation)
		if allocation.allocs != 0 || allocation.resizes != 0 || allocation.bytes != 0 do return false
		stats.warmup += 1
		add_stream_telemetry(&stats.stream, telemetry)
		if telemetry.pending_stream_bricks == 0 { stats.converged = true; break }
	}
	if !read_persistent_counters(ctx.gpu, ctx.engine.indirect_buffer, &stats.counters) do return false
	if !persistent_read_pose_pixels(ctx, final_camera, max_uploads, stats) do return false
	slice.sort(stats.prepare_ms[:])
	slice.sort(stats.frame_ms[:])
	return stats.converged
}

add_stream_telemetry :: proc(sum: ^gr.Pool_Stream_Telemetry, b: gr.Pool_Stream_Telemetry) {
	sum.uploaded_bricks += b.uploaded_bricks
	sum.evicted_bricks += b.evicted_bricks
	sum.pending_stream_bricks = b.pending_stream_bricks
	sum.nvme_read_ms += b.nvme_read_ms
	sum.queue_write_ms += b.queue_write_ms
}

add_persistent_alloc_telemetry :: proc(stats: ^Persistent_Pose_Stats, telemetry: Persistent_Alloc_Telemetry) {
	stats.allocs += telemetry.allocs
	stats.resizes += telemetry.resizes
	stats.alloc_bytes += telemetry.bytes
}

read_buffer_u32 :: proc(gpu: ^Bench_Gpu, source: wgpu.Buffer, out: []u32) -> bool {
	bytes := u64(len(out) * size_of(u32))
	readback := wgpu.DeviceCreateBuffer(gpu.device, &wgpu.BufferDescriptor{usage={.MapRead,.CopyDst}, size=bytes})
	if readback == nil do return false
	defer wgpu.BufferRelease(readback)
	encoder := wgpu.DeviceCreateCommandEncoder(gpu.device)
	if encoder == nil do return false
	wgpu.CommandEncoderCopyBufferToBuffer(encoder, source, 0, readback, 0, bytes)
	command := wgpu.CommandEncoderFinish(encoder)
	wgpu.CommandEncoderRelease(encoder)
	if command == nil do return false
	commands := [1]wgpu.CommandBuffer{command}
	wgpu.QueueSubmit(gpu.queue, commands[:])
	wgpu.CommandBufferRelease(command)
	if !gr.gpu_wait_queue(gpu.instance, gpu.device, gpu.queue) do return false
	request: gr.Gpu_Request_Result
	_ = wgpu.BufferMapAsync(readback, {.Read}, 0, uint(bytes), {mode=.AllowProcessEvents,callback=gr.gpu_map_callback,userdata1=&request})
	_ = wgpu.DevicePoll(gpu.device, true)
	if !gr.gpu_wait_process_events(gpu.instance, &request.map_result.done) || request.map_result.status != .Success do return false
	mapped := wgpu.BufferGetConstMappedRange(readback, 0, uint(bytes))
	if len(mapped) < int(bytes) { wgpu.BufferUnmap(readback); return false }
	mem.copy(raw_data(out), raw_data(mapped), int(bytes))
	wgpu.BufferUnmap(readback)
	return true
}

read_persistent_counters :: proc(gpu: ^Bench_Gpu, indirect: wgpu.Buffer, counters: ^gr.Indirect_Counters) -> bool {
	readback := wgpu.DeviceCreateBuffer(gpu.device, &wgpu.BufferDescriptor{usage={.MapRead,.CopyDst}, size=size_of(gr.Indirect_Counters)})
	if readback == nil do return false
	defer wgpu.BufferRelease(readback)
	encoder := wgpu.DeviceCreateCommandEncoder(gpu.device)
	if encoder == nil do return false
	wgpu.CommandEncoderCopyBufferToBuffer(encoder, indirect, 0, readback, 0, size_of(gr.Indirect_Counters))
	command := wgpu.CommandEncoderFinish(encoder)
	wgpu.CommandEncoderRelease(encoder)
	if command == nil do return false
	commands := [1]wgpu.CommandBuffer{command}
	wgpu.QueueSubmit(gpu.queue, commands[:])
	wgpu.CommandBufferRelease(command)
	if !gr.gpu_wait_queue(gpu.instance, gpu.device, gpu.queue) do return false
	request: gr.Gpu_Request_Result
	_ = wgpu.BufferMapAsync(readback, {.Read}, 0, size_of(gr.Indirect_Counters), {mode=.AllowProcessEvents,callback=gr.gpu_map_callback,userdata1=&request})
	_ = wgpu.DevicePoll(gpu.device, true)
	if !gr.gpu_wait_process_events(gpu.instance, &request.map_result.done) || request.map_result.status != .Success do return false
	mapped := wgpu.BufferGetConstMappedRange(readback, 0, size_of(gr.Indirect_Counters))
	if len(mapped) < size_of(gr.Indirect_Counters) { wgpu.BufferUnmap(readback); return false }
	mem.copy(counters, raw_data(mapped), size_of(gr.Indirect_Counters))
	wgpu.BufferUnmap(readback)
	return true
}

persistent_submit_frame :: proc(
	ctx: ^Persistent_Context,
	camera: gr.V2_Camera_Uniform,
	max_uploads: u32,
	timed: bool,
) -> (prepare_ms, elapsed_ms: f64, telemetry: gr.Pool_Stream_Telemetry, err: gr.Brick_Engine_Error, allocation: Persistent_Alloc_Telemetry) {
	gpu := ctx.gpu
	engine := ctx.engine
	use_timer := timed && gpu.timestamps
	start := time.now()
	encoder := wgpu.DeviceCreateCommandEncoder(gpu.device)
	if encoder == nil do return 0, 0, {}, .Pipeline, {}
	engine.compute_timestamp_writes = &ctx.timer.compute_writes if use_timer else nil
	defer engine.compute_timestamp_writes = nil
	prepare_start := time.now()
	previous_allocator := context.allocator
	alloc_state := Persistent_Alloc_State{backing=previous_allocator}
	context.allocator = mem.Allocator{procedure=persistent_count_alloc, data=&alloc_state}
	frame_telemetry, prep_err := gr.engine_prepare_frame(engine, encoder, camera, 1920, 1080, true, 1, max_uploads)
	telemetry = frame_telemetry
	prepare_ms = time.duration_milliseconds(time.since(prepare_start))
	context.allocator = previous_allocator
	allocation = Persistent_Alloc_Telemetry{allocs=alloc_state.allocs,resizes=alloc_state.resizes,bytes=alloc_state.bytes}
	if prep_err != .None {
		wgpu.CommandEncoderRelease(encoder)
		return prepare_ms, 0, telemetry, prep_err, allocation
	}
	color_attachment := [1]wgpu.RenderPassColorAttachment{{
		view = ctx.color_view,
		depthSlice = wgpu.DEPTH_SLICE_UNDEFINED,
		loadOp = .Clear,
		storeOp = .Store,
		clearValue = {0.002,0.004,0.02,1},
	}}
	depth_attachment := wgpu.RenderPassDepthStencilAttachment{
		view = ctx.depth_view,
		depthLoadOp = .Clear,
		depthStoreOp = .Store,
		depthClearValue = 1,
	}
	pass := wgpu.CommandEncoderBeginRenderPass(encoder, &wgpu.RenderPassDescriptor{
		label = "persistent PHXG2 render pass",
		colorAttachmentCount = 1,
		colorAttachments = raw_data(color_attachment[:]),
		depthStencilAttachment = &depth_attachment,
		timestampWrites = &ctx.timer.render_writes if use_timer else nil,
	})
	if pass == nil { wgpu.CommandEncoderRelease(encoder); return prepare_ms, 0, telemetry, .Pipeline, allocation }
	context.allocator = mem.Allocator{procedure=persistent_count_alloc, data=&alloc_state}
	render_err := gr.engine_render_in_pass(engine, pass, true)
	context.allocator = previous_allocator
	allocation = Persistent_Alloc_Telemetry{allocs=alloc_state.allocs,resizes=alloc_state.resizes,bytes=alloc_state.bytes}
	if render_err != .None {
		wgpu.RenderPassEncoderEnd(pass)
		wgpu.RenderPassEncoderRelease(pass)
		wgpu.CommandEncoderRelease(encoder)
		return prepare_ms, 0, telemetry, .Pipeline, allocation
	}
	wgpu.RenderPassEncoderEnd(pass)
	wgpu.RenderPassEncoderRelease(pass)
	if use_timer && !gr.gpu_frame_timer_resolve(&ctx.timer, encoder) {
		wgpu.CommandEncoderRelease(encoder)
		return prepare_ms, 0, telemetry, .Pipeline, allocation
	}
	command := wgpu.CommandEncoderFinish(encoder)
	wgpu.CommandEncoderRelease(encoder)
	if command == nil do return prepare_ms, 0, telemetry, .Pipeline, allocation
	commands := [1]wgpu.CommandBuffer{command}
	wgpu.QueueSubmit(gpu.queue, commands[:])
	wgpu.CommandBufferRelease(command)
	if !gr.gpu_wait_queue(gpu.instance, gpu.device, gpu.queue) do return prepare_ms, 0, telemetry, .Pipeline, allocation
	return prepare_ms, time.duration_milliseconds(time.since(start)), telemetry, .None, allocation
}

// ---------------------------------------------------------------------------
// Receipt

hex32 :: proc(b: ^strings.Builder, digest: [32]u8) {
	for byte_value in digest do fmt.sbprintf(b, "%02x", byte_value)
}

write_a003_receipt :: proc(
	backend: wgpu.BackendType,
	ctx: ^Persistent_Context,
	stats: ^[5]Persistent_Pose_Stats,
	tiers: []Vram_Tier_Sample,
	vram_device_only, vram_engine_compact: gr.Gpu_Vram_Sample,
	peak_working_set: u64,
	errors: ^gr.Gpu_Error_Telemetry,
) {
	name := "vulkan" if backend == .Vulkan else "dx12"
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	fmt.sbprintf(&b, "{{\n  \"schema\":\"graph-render-v2-a003-persistent-v1\",\n  \"status\":\"measured\",\n  \"backend\":\"%s\",\n  \"adapter\":\"%s\",\n  \"archive\":\"%s\",\n  \"resolution\":[1920,1080],\n  \"frames_per_pose\":%d,\n", name, bench_gpu_adapter_name(ctx.gpu), ARCHIVES[1], POSE_FRAMES)
	fmt.sbprintf(&b, "  \"fence_wait\":\"QueueOnSubmittedWorkDone + DevicePoll(wait=true); event loop yields with SwitchToThread (a002 slept 1 ms per poll)\",\n")
	fmt.sbprintf(&b, "  \"gpu_timestamps\":{{\"enabled\":%t,\"period_ns\":%.6f,\"span\":\"cull compute pass begin to render pass end, per frame\"}},\n", ctx.gpu.timestamps, ctx.timer.period_ns)
	fmt.sbprintf(&b, "  \"odin_allocator_scope\":\"engine_prepare_frame + engine_render_in_pass; WGPU/native driver excluded\",\n")
	fmt.sbprintf(&b, "  \"peak_process_working_set_bytes\":%d,\n", peak_working_set)
	fmt.sbprintf(&b, "  \"vram\":{{\n    \"source\":\"DXGI IAdapter3::QueryVideoMemoryInfo, node 0, current-process usage\",\n    \"probe_available\":%t,\n", ctx.vram_ok)
	fmt.sbprintf(&b, "    \"device_only_local_bytes\":%d,\n    \"engine_compact_local_bytes\":%d,\n    \"local_budget_bytes\":%d,\n    \"peak_sampled_local_bytes\":%d,\n    \"tiers\":[", vram_device_only.local_usage, vram_engine_compact.local_usage, vram_engine_compact.local_budget, ctx.vram_peak)
	for t, i in tiers {
		fmt.sbprintf(&b, "%s{{\"tier\":\"%v\",\"pool_bytes\":%d,\"local_bytes\":%d,\"non_local_bytes\":%d}}", "" if i == 0 else ",", t.tier, t.pool_bytes, t.sample.local_usage, t.sample.non_local_usage)
	}
	fmt.sbprintf(&b, "]\n  }},\n")
	fmt.sbprintf(&b, "  \"errors\":{{\"validation\":%d,\"out_of_memory\":%d,\"internal\":%d,\"unknown\":%d,\"device_lost\":%d,\"first_message\":\"%s\"}},\n",
		errors.validation, errors.out_of_memory, errors.internal, errors.unknown, errors.device_lost, string(errors.first_message[:errors.first_message_len]))
	fmt.sbprintf(&b, "  \"poses\":{{\n")
	for &s, i in stats {
		fmt.sbprintf(&b, "    \"%s\":{{\"macro\":%d,\"culled\":%d,\"micro_bricks\":%d,\"micro_nodes\":%d,\"warmup_frames\":%d,\"converged\":%t,", s.name, s.counters.macro_instance_count, s.counters.culled_bricks, s.counters.micro_brick_count, s.counters.micro_node_instance_count, s.warmup, s.converged)
		fmt.sbprintf(&b, "\"uploaded\":%d,\"evicted\":%d,\"pending_after\":%d,\"nvme_read_ms\":%.6f,\"queue_write_ms\":%.6f,", s.stream.uploaded_bricks, s.stream.evicted_bricks, s.stream.pending_stream_bricks, s.stream.nvme_read_ms, s.stream.queue_write_ms)
		fmt.sbprintf(&b, "\"odin_allocator_allocs\":%d,\"odin_allocator_resizes\":%d,\"odin_allocator_bytes\":%d,", s.allocs, s.resizes, s.alloc_bytes)
		fmt.sbprintf(&b, "\"prepare_ms_p50_p95_p99\":[%.6f,%.6f,%.6f],\"cpu_frame_to_fence_ms_p50_p95_p99\":[%.6f,%.6f,%.6f],", s.prepare_ms[59], s.prepare_ms[113], s.prepare_ms[118], s.frame_ms[59], s.frame_ms[113], s.frame_ms[118])
		fmt.sbprintf(&b, "\"gpu_frames\":%d,\"gpu_ordered_frames\":%d,\"gpu_frame_ms_p50_p95_p99\":[%.6f,%.6f,%.6f],\"gpu_cull_ms_p50_p99\":[%.6f,%.6f],\"gpu_render_ms_p50_p99\":[%.6f,%.6f],", s.gpu_frames, s.gpu_ordered, s.gpu_frame_ms[59], s.gpu_frame_ms[113], s.gpu_frame_ms[118], s.gpu_compute_ms[59], s.gpu_compute_ms[118], s.gpu_render_ms[59], s.gpu_render_ms[118])
		fmt.sbprintf(&b, "\"pixel_blake3\":\"")
		hex32(&b, s.pixels_first.blake3)
		fmt.sbprintf(&b, "\",\"pixel_blake3_repeat\":\"")
		hex32(&b, s.pixels_again.blake3)
		fmt.sbprintf(&b, "\",\"pixels_stable\":%t,\"repeat_diff_pixels\":%d,\"repeat_diff_max_channel\":%d,\"repeat_micro_same_set\":%t,\"repeat_micro_same_order\":%t,\"non_background_pixels\":%d,\"local_vram_after_bytes\":%d}}%s\n", s.pixels_first.ok && s.pixels_again.ok && s.pixels_first.blake3 == s.pixels_again.blake3, s.diff_pixels, s.diff_max, s.micro_same_set, s.micro_same_order, s.pixels_first.non_background, s.vram_after.local_usage, "," if i < len(stats)-1 else "")
	}
	fmt.sbprintf(&b, "  }}\n}}\n")
	path := fmt.aprintf("{}/RENDER-V2-100M-RECEIPT-A003-PERSISTENT-%s.json", TARGET_ROOT, name)
	defer delete(path)
	if os.write_entire_file(path, b.buf[:]) != nil { fmt.eprintln("a003 receipt write failed:", path); return }
	fmt.println("Wrote a003 persistent receipt:", path)
}

write_error_receipt :: proc(backend: wgpu.BackendType, totals: ^Run_Error_Totals, ok: bool) {
	name := "vulkan" if backend == .Vulkan else "dx12"
	path := fmt.aprintf("{}/RENDER-V2-A003-VALIDATION-ERRORS-%s.json", TARGET_ROOT, name)
	defer delete(path)
	json := fmt.aprintf(
		"{{\n  \"schema\":\"graph-render-v2-a003-validation-errors-v1\",\n  \"backend\":\"%s\",\n  \"source\":\"WGPU uncaptured-error callback + device-lost callback on every instrumented device\",\n  \"positive_control\":{{\"deliberate_errors\":%d,\"counted\":%d}},\n  \"surface_smoke_errors\":%d,\n  \"depth_probe_errors\":%d,\n  \"persistent_run_errors\":%d,\n  \"all_runs_passed\":%t\n}}\n",
		name, totals.control_expected, totals.control_counted,
		gr.gpu_error_total(totals.surface_smoke), gr.gpu_error_total(totals.depth_probe), gr.gpu_error_total(totals.persistent), ok,
	)
	defer delete(json)
	if os.write_entire_file(path, transmute([]byte)json) != nil { fmt.eprintln("error receipt write failed:", path); return }
	fmt.println("Wrote a003 validation-error receipt:", path)
}

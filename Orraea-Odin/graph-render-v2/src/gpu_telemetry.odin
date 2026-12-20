package graph_render_v2

// Pass 3 GPU telemetry: uncaptured-error / device-lost counting, GPU timestamp
// frame timers, process-attributed adapter memory through DXGI, blocking fence
// waits and RGBA8 pixel readback. None of these run inside engine_prepare_frame
// or engine_render_in_pass, which stay allocation-free.

import "core:mem"
import dxgi "vendor:directx/dxgi"
import wgpu "vendor:wgpu"
import sub "../../pharos-substrate/src"

// ---------------------------------------------------------------------------
// Errors

Gpu_Error_Telemetry :: struct {
	validation:        u32,
	out_of_memory:     u32,
	internal:          u32,
	unknown:           u32,
	device_lost:       u32,
	first_message:     [256]u8,
	first_message_len: int,
}

gpu_error_total :: #force_inline proc "contextless" (telemetry: Gpu_Error_Telemetry) -> u32 {
	return telemetry.validation + telemetry.out_of_memory + telemetry.internal + telemetry.unknown + telemetry.device_lost
}

gpu_record_error_message :: proc "contextless" (telemetry: ^Gpu_Error_Telemetry, message: string) {
	if telemetry.first_message_len > 0 do return
	n := min(len(message), len(telemetry.first_message))
	for i in 0..<n {
		ch := message[i]
		// Keep the receipt JSON-safe: drop quotes, backslashes and control bytes.
		if ch == '"' || ch == '\\' || ch < 0x20 || ch >= 0x7F do ch = ' '
		telemetry.first_message[i] = ch
	}
	telemetry.first_message_len = n
}

gpu_uncaptured_error_callback :: proc "c" (device: ^wgpu.Device, type: wgpu.ErrorType, message: wgpu.StringView, userdata1, userdata2: rawptr) {
	_ = device
	_ = userdata2
	telemetry := cast(^Gpu_Error_Telemetry)userdata1
	if telemetry == nil do return
	switch type {
	case .NoError:     return
	case .Validation:  telemetry.validation += 1
	case .OutOfMemory: telemetry.out_of_memory += 1
	case .Internal:    telemetry.internal += 1
	case .Unknown:     telemetry.unknown += 1
	}
	gpu_record_error_message(telemetry, message)
}

gpu_device_lost_callback :: proc "c" (device: ^wgpu.Device, reason: wgpu.DeviceLostReason, message: wgpu.StringView, userdata1, userdata2: rawptr) {
	_ = device
	_ = userdata2
	telemetry := cast(^Gpu_Error_Telemetry)userdata1
	if telemetry == nil || reason == .Destroyed || reason == .CallbackCancelled do return
	telemetry.device_lost += 1
	gpu_record_error_message(telemetry, message)
}

// Requests a device whose uncaptured errors and losses are counted into
// telemetry, with TimestampQuery enabled when the adapter offers it.
gpu_request_instrumented_device :: proc(
	instance: wgpu.Instance,
	adapter: wgpu.Adapter,
	request: ^Gpu_Request_Result,
	telemetry: ^Gpu_Error_Telemetry,
) -> (device: wgpu.Device, timestamps: bool) {
	if instance == nil || adapter == nil || request == nil || telemetry == nil do return nil, false
	features: [1]wgpu.FeatureName
	feature_count := 0
	if wgpu.AdapterHasFeature(adapter, .TimestampQuery) {
		features[0] = .TimestampQuery
		feature_count = 1
	}
	descriptor := wgpu.DeviceDescriptor{
		label = "graph-render-v2 pass-3 instrumented device",
		requiredFeatureCount = uint(feature_count),
		requiredFeatures = raw_data(features[:]),
		deviceLostCallbackInfo = {mode = .AllowProcessEvents, callback = gpu_device_lost_callback, userdata1 = telemetry},
		uncapturedErrorCallbackInfo = {callback = gpu_uncaptured_error_callback, userdata1 = telemetry},
	}
	request.device_done = false
	_ = wgpu.AdapterRequestDevice(adapter, &descriptor, {mode = .AllowProcessEvents, callback = gpu_device_callback, userdata1 = request})
	if !gpu_wait_process_events(instance, &request.device_done) || request.device_status != .Success || request.device == nil do return nil, false
	return request.device, feature_count == 1 && bool(wgpu.DeviceHasFeature(request.device, .TimestampQuery))
}

// ---------------------------------------------------------------------------
// Waiting

Gpu_Queue_Done :: struct {
	done:   bool,
	status: wgpu.QueueWorkDoneStatus,
}

gpu_queue_done_callback :: proc "c" (status: wgpu.QueueWorkDoneStatus, message: wgpu.StringView, userdata1, userdata2: rawptr) {
	_ = message
	_ = userdata2
	result := cast(^Gpu_Queue_Done)userdata1
	result.status = status
	result.done = true
}

// Blocks on the device fence (DevicePoll wait=true) instead of sleeping, so
// frame-to-fence times are not quantized by the OS timer.
gpu_wait_queue :: proc(instance: wgpu.Instance, device: wgpu.Device, queue: wgpu.Queue) -> bool {
	if instance == nil || device == nil || queue == nil do return false
	result: Gpu_Queue_Done
	_ = wgpu.QueueOnSubmittedWorkDone(queue, {mode = .AllowProcessEvents, callback = gpu_queue_done_callback, userdata1 = &result})
	_ = wgpu.DevicePoll(device, true)
	return gpu_wait_process_events(instance, &result.done) && result.status == .Success
}

// ---------------------------------------------------------------------------
// GPU timestamps: per frame, compute pass begin/end and render pass begin/end.

GPU_TIMER_MAX_FRAMES :: 128
GPU_TIMER_QUERIES    :: 4
GPU_TIMER_SLOT_BYTES :: 256 // resolveQuerySet destination offsets must be 256-aligned

Gpu_Frame_Times :: struct {
	compute_ms: f64,
	render_ms:  f64,
	frame_ms:   f64, // compute begin to render end
	ordered:    bool,
}

Gpu_Frame_Timer :: struct {
	query_set:      wgpu.QuerySet,
	resolve:        wgpu.Buffer,
	readback:       wgpu.Buffer,
	period_ns:      f32,
	frames:         u32,
	compute_writes: wgpu.PassTimestampWrites,
	render_writes:  wgpu.PassTimestampWrites,
}

gpu_frame_timer_create :: proc(device: wgpu.Device, queue: wgpu.Queue) -> (timer: Gpu_Frame_Timer, ok: bool) {
	if device == nil || queue == nil do return {}, false
	timer.query_set = wgpu.DeviceCreateQuerySet(device, &wgpu.QuerySetDescriptor{label = "graph-render-v2 frame timestamps", type = .Timestamp, count = GPU_TIMER_QUERIES})
	bytes := u64(GPU_TIMER_MAX_FRAMES * GPU_TIMER_SLOT_BYTES)
	timer.resolve = wgpu.DeviceCreateBuffer(device, &wgpu.BufferDescriptor{label = "graph-render-v2 timestamp resolve", usage = {.QueryResolve, .CopySrc}, size = bytes})
	timer.readback = wgpu.DeviceCreateBuffer(device, &wgpu.BufferDescriptor{label = "graph-render-v2 timestamp readback", usage = {.MapRead, .CopyDst}, size = bytes})
	if timer.query_set == nil || timer.resolve == nil || timer.readback == nil {
		gpu_frame_timer_destroy(&timer)
		return {}, false
	}
	timer.period_ns = wgpu.QueueGetTimestampPeriod(queue)
	timer.compute_writes = {querySet = timer.query_set, beginningOfPassWriteIndex = 0, endOfPassWriteIndex = 1}
	timer.render_writes = {querySet = timer.query_set, beginningOfPassWriteIndex = 2, endOfPassWriteIndex = 3}
	return timer, timer.period_ns > 0
}

gpu_frame_timer_destroy :: proc(timer: ^Gpu_Frame_Timer) {
	if timer == nil do return
	if timer.readback != nil do wgpu.BufferRelease(timer.readback)
	if timer.resolve != nil do wgpu.BufferRelease(timer.resolve)
	if timer.query_set != nil do wgpu.QuerySetRelease(timer.query_set)
	timer^ = {}
}

// Resolves this frame's four timestamps into the next slot. Call after the
// render pass ends, in the same encoder. Returns false when the slots are full.
gpu_frame_timer_resolve :: proc(timer: ^Gpu_Frame_Timer, encoder: wgpu.CommandEncoder) -> bool {
	if timer == nil || encoder == nil || timer.frames >= GPU_TIMER_MAX_FRAMES do return false
	wgpu.CommandEncoderResolveQuerySet(encoder, timer.query_set, 0, GPU_TIMER_QUERIES, timer.resolve, u64(timer.frames) * GPU_TIMER_SLOT_BYTES)
	timer.frames += 1
	return true
}

// Copies and maps the resolved slots and converts them to milliseconds.
gpu_frame_timer_read :: proc(timer: ^Gpu_Frame_Timer, instance: wgpu.Instance, device: wgpu.Device, queue: wgpu.Queue, out: []Gpu_Frame_Times) -> (count: int, ok: bool) {
	if timer == nil || timer.frames == 0 do return 0, false
	frames := int(timer.frames)
	if len(out) < frames do return 0, false
	bytes := u64(frames * GPU_TIMER_SLOT_BYTES)
	encoder := wgpu.DeviceCreateCommandEncoder(device)
	if encoder == nil do return 0, false
	wgpu.CommandEncoderCopyBufferToBuffer(encoder, timer.resolve, 0, timer.readback, 0, bytes)
	command := wgpu.CommandEncoderFinish(encoder)
	wgpu.CommandEncoderRelease(encoder)
	if command == nil do return 0, false
	commands := [1]wgpu.CommandBuffer{command}
	wgpu.QueueSubmit(queue, commands[:])
	wgpu.CommandBufferRelease(command)
	if !gpu_wait_queue(instance, device, queue) do return 0, false
	request: Gpu_Request_Result
	_ = wgpu.BufferMapAsync(timer.readback, {.Read}, 0, uint(bytes), {mode = .AllowProcessEvents, callback = gpu_map_callback, userdata1 = &request})
	_ = wgpu.DevicePoll(device, true)
	if !gpu_wait_process_events(instance, &request.map_result.done) || request.map_result.status != .Success do return 0, false
	mapped := wgpu.BufferGetConstMappedRange(timer.readback, 0, uint(bytes))
	if len(mapped) < int(bytes) {
		wgpu.BufferUnmap(timer.readback)
		return 0, false
	}
	period := f64(timer.period_ns)
	for frame in 0..<frames {
		stamps: [GPU_TIMER_QUERIES]u64
		mem.copy(&stamps, &mapped[frame * GPU_TIMER_SLOT_BYTES], size_of(stamps))
		ordered := stamps[0] <= stamps[1] && stamps[1] <= stamps[2] && stamps[2] <= stamps[3] && stamps[0] != 0
		out[frame] = Gpu_Frame_Times{
			compute_ms = f64(stamps[1] - stamps[0]) * period / 1e6 if ordered else 0,
			render_ms  = f64(stamps[3] - stamps[2]) * period / 1e6 if ordered else 0,
			frame_ms   = f64(stamps[3] - stamps[0]) * period / 1e6 if ordered else 0,
			ordered    = ordered,
		}
	}
	wgpu.BufferUnmap(timer.readback)
	timer.frames = 0
	return frames, true
}

// ---------------------------------------------------------------------------
// Process-attributed adapter memory (DXGI QueryVideoMemoryInfo). The video
// memory manager accounts per process and per adapter regardless of API, so
// the same probe serves the Vulkan and D3D12 backends.

Gpu_Vram_Probe :: struct {
	factory: ^dxgi.IFactory1,
	adapter: ^dxgi.IAdapter3,
}

Gpu_Vram_Sample :: struct {
	local_usage:     u64,
	non_local_usage: u64,
	local_budget:    u64,
	ok:              bool,
}

gpu_vram_probe_open :: proc(adapter_name: string) -> (probe: Gpu_Vram_Probe, ok: bool) {
	factory: rawptr
	if dxgi.CreateDXGIFactory1(dxgi.IFactory1_UUID, &factory) < 0 || factory == nil do return {}, false
	probe.factory = cast(^dxgi.IFactory1)factory
	for index: u32 = 0; index < 16; index += 1 {
		adapter1: ^dxgi.IAdapter1
		if probe.factory->EnumAdapters1(index, &adapter1) < 0 || adapter1 == nil do break
		desc: dxgi.ADAPTER_DESC1
		matched := false
		if adapter1->GetDesc1(&desc) >= 0 && len(adapter_name) > 0 && len(adapter_name) < len(desc.Description) {
			matched = desc.Description[len(adapter_name)] == 0
			for i in 0..<len(adapter_name) {
				if u16(adapter_name[i]) != desc.Description[i] { matched = false; break }
			}
		}
		if matched {
			adapter3: rawptr
			hr := adapter1->QueryInterface(dxgi.IAdapter3_UUID, &adapter3)
			adapter1->Release()
			if hr >= 0 && adapter3 != nil {
				probe.adapter = cast(^dxgi.IAdapter3)adapter3
				return probe, true
			}
			break
		}
		adapter1->Release()
	}
	gpu_vram_probe_close(&probe)
	return {}, false
}

gpu_vram_probe_close :: proc(probe: ^Gpu_Vram_Probe) {
	if probe == nil do return
	if probe.adapter != nil do probe.adapter->Release()
	if probe.factory != nil do probe.factory->Release()
	probe^ = {}
}

gpu_vram_sample :: proc(probe: ^Gpu_Vram_Probe) -> (sample: Gpu_Vram_Sample) {
	if probe == nil || probe.adapter == nil do return {}
	local, non_local: dxgi.QUERY_VIDEO_MEMORY_INFO
	if probe.adapter->QueryVideoMemoryInfo(0, .LOCAL, &local) < 0 do return {}
	if probe.adapter->QueryVideoMemoryInfo(0, .NON_LOCAL, &non_local) < 0 do return {}
	return Gpu_Vram_Sample{local_usage = local.CurrentUsage, non_local_usage = non_local.CurrentUsage, local_budget = local.Budget, ok = true}
}

// ---------------------------------------------------------------------------
// Pixel readback

Gpu_Pixel_Readback :: struct {
	blake3:         [32]u8,
	non_background: u64,
	ok:             bool,
}

// Copies an RGBA8 texture to a mapped buffer and hashes the tightly packed
// pixels (row padding excluded), with the same background rule as
// gpu_render_archive.
// When keep has width*height*4 bytes, the packed pixels are also copied into it.
gpu_readback_rgba8 :: proc(instance: wgpu.Instance, device: wgpu.Device, queue: wgpu.Queue, texture: wgpu.Texture, width, height: u32, keep: []u8 = nil) -> (result: Gpu_Pixel_Readback) {
	if instance == nil || device == nil || queue == nil || texture == nil || width == 0 || height == 0 do return {}
	row_bytes := ((width*4 + 255) / 256) * 256
	bytes := u64(row_bytes) * u64(height)
	buffer := wgpu.DeviceCreateBuffer(device, &wgpu.BufferDescriptor{label = "graph-render-v2 pose pixel readback", usage = {.MapRead, .CopyDst}, size = bytes})
	if buffer == nil do return {}
	defer wgpu.BufferRelease(buffer)
	encoder := wgpu.DeviceCreateCommandEncoder(device)
	if encoder == nil do return {}
	source := wgpu.TexelCopyTextureInfo{texture = texture, mipLevel = 0, aspect = .All}
	destination := wgpu.TexelCopyBufferInfo{layout = {offset = 0, bytesPerRow = row_bytes, rowsPerImage = height}, buffer = buffer}
	extent := wgpu.Extent3D{width = width, height = height, depthOrArrayLayers = 1}
	wgpu.CommandEncoderCopyTextureToBuffer(encoder, &source, &destination, &extent)
	command := wgpu.CommandEncoderFinish(encoder)
	wgpu.CommandEncoderRelease(encoder)
	if command == nil do return {}
	commands := [1]wgpu.CommandBuffer{command}
	wgpu.QueueSubmit(queue, commands[:])
	wgpu.CommandBufferRelease(command)
	if !gpu_wait_queue(instance, device, queue) do return {}
	request: Gpu_Request_Result
	_ = wgpu.BufferMapAsync(buffer, {.Read}, 0, uint(bytes), {mode = .AllowProcessEvents, callback = gpu_map_callback, userdata1 = &request})
	_ = wgpu.DevicePoll(device, true)
	if !gpu_wait_process_events(instance, &request.map_result.done) || request.map_result.status != .Success do return {}
	mapped := wgpu.BufferGetConstMappedRange(buffer, 0, uint(bytes))
	if len(mapped) < int(bytes) {
		wgpu.BufferUnmap(buffer)
		return {}
	}
	packed := make([]u8, int(width*height*4), context.allocator)
	defer delete(packed)
	for y in 0..<int(height) {
		row := mapped[y*int(row_bytes):][:int(width*4)]
		copy(packed[y*int(width*4):], row)
		for x in 0..<int(width) {
			at := x*4
			if row[at] > 2 || row[at+1] > 2 || row[at+2] > 5 do result.non_background += 1
		}
	}
	wgpu.BufferUnmap(buffer)
	if len(keep) == len(packed) do copy(keep, packed)
	result.blake3 = sub.blake3_hash(packed)
	result.ok = true
	return result
}

package graph_render_v2

import "core:mem"
import "core:os"
import "core:sys/windows"
import "core:time"
import wgpu "vendor:wgpu"
import sub "../../pharos-substrate/src"

Map_Result :: struct {
	status: wgpu.MapAsyncStatus,
	done:   bool,
}

Gpu_Request_Result :: struct {
	adapter_status: wgpu.RequestAdapterStatus,
	adapter:        wgpu.Adapter,
	adapter_done:   bool,
	device_status:  wgpu.RequestDeviceStatus,
	device:         wgpu.Device,
	device_done:    bool,
	map_result:     Map_Result,
}

Gpu_Render_Error :: enum u8 {
	None,
	Archive,
	Instance,
	Adapter,
	Device,
	Limits,
	Shader_Read,
	Shader_Module,
	Pipeline,
	Buffer,
	Bind_Group,
	Render_Target,
	Render_Pipeline,
	Dispatch,
	Map,
	Frame_Write,
	Counter_Mismatch,
	Blank_Frame,
}

Gpu_Render_Receipt :: struct {
	macro_bricks:         u32,
	micro_bricks:         u32,
	micro_nodes:          u32,
	micro_edges:          u32,
	culled_bricks:        u32,
	width:                u32,
	height:               u32,
	non_background_pixels: u64,
	frame_elapsed_ms:     f64,
	pixel_blake3:         [32]u8,
	adapter_name:         [128]u8,
	adapter_name_len:     u8,
	backend:              wgpu.BackendType,
	max_buffer_bytes:     u64,
	max_storage_binding_bytes: u64,
}

gpu_adapter_callback :: proc "c" (
	status: wgpu.RequestAdapterStatus,
	adapter: wgpu.Adapter,
	message: wgpu.StringView,
	userdata1, userdata2: rawptr,
) {
	_ = message
	_ = userdata2
	result := cast(^Gpu_Request_Result)userdata1
	result.adapter_status = status
	result.adapter = adapter
	result.adapter_done = true
}

gpu_device_callback :: proc "c" (
	status: wgpu.RequestDeviceStatus,
	device: wgpu.Device,
	message: wgpu.StringView,
	userdata1, userdata2: rawptr,
) {
	_ = message
	_ = userdata2
	result := cast(^Gpu_Request_Result)userdata1
	result.device_status = status
	result.device = device
	result.device_done = true
}

gpu_map_callback :: proc "c" (
	status: wgpu.MapAsyncStatus,
	message: wgpu.StringView,
	userdata1, userdata2: rawptr,
) {
	_ = message
	_ = userdata2
	result := cast(^Gpu_Request_Result)userdata1
	result.map_result.status = status
	result.map_result.done = true
}

// Pass 3: polls with a thread yield instead of Sleep(1). On Windows Sleep(1)
// rounds up to the ~15.6 ms scheduler tick, which inflated a002 frame-to-fence
// and readback timings. Times out after 10 s, as before.
gpu_wait_process_events :: proc(instance: wgpu.Instance, done: ^bool) -> bool {
	deadline := time.tick_now()
	for !done^ {
		wgpu.InstanceProcessEvents(instance)
		if done^ do break
		if time.tick_since(deadline) > 10*time.Second do return false
		windows.SwitchToThread()
	}
	return true
}

gpu_buffer :: proc(device: wgpu.Device, label: string, size: u64, usage: wgpu.BufferUsageFlags) -> wgpu.Buffer {
	if size == 0 do return nil
	return wgpu.DeviceCreateBuffer(device, &wgpu.BufferDescriptor{
		label = label,
		usage = usage,
		size = size,
		mappedAtCreation = false,
	})
}

// Executes the frozen v2 cull and macro-splat shaders, then reads back indirect counters
// and rendered pixels from a headless RGBA8 target. Graph data remains on the archive path.
gpu_render_archive :: proc(archive: ^Graph_Archive, cam: V2_Camera_Uniform, cull_shader_path, render_shader_path, pixel_output_path: string, width, height: u32, requested_backend := wgpu.BackendType.Undefined) -> (receipt: Gpu_Render_Receipt, err: Gpu_Render_Error) {
	if archive == nil || len(archive.bricks) == 0 do return {}, .Archive
	if width == 0 || height == 0 || cam.mode_flags[2] != archive.header.brick_count do return {}, .Render_Target

	instance := wgpu.CreateInstance()
	if instance == nil do return {}, .Instance
	defer wgpu.InstanceRelease(instance)

	options := wgpu.RequestAdapterOptions{
		featureLevel = .Core,
		powerPreference = .HighPerformance,
		forceFallbackAdapter = false,
		backendType = requested_backend,
	}
	request: Gpu_Request_Result
	adapter_future := wgpu.InstanceRequestAdapter(instance, &options, {
		mode = .AllowProcessEvents,
		callback = gpu_adapter_callback,
		userdata1 = &request,
	})
	_ = adapter_future
	if !gpu_wait_process_events(instance, &request.adapter_done) || request.adapter_status != .Success || request.adapter == nil {
		return {}, .Adapter
	}
	defer wgpu.AdapterRelease(request.adapter)

	device_future := wgpu.AdapterRequestDevice(request.adapter, nil, {
		mode = .AllowProcessEvents,
		callback = gpu_device_callback,
		userdata1 = &request,
	})
	_ = device_future
	if !gpu_wait_process_events(instance, &request.device_done) || request.device_status != .Success || request.device == nil {
		return {}, .Device
	}
	device := request.device
	defer wgpu.DeviceRelease(device)
	queue := wgpu.DeviceGetQueue(device)
	defer wgpu.QueueRelease(queue)

	limits, limits_status := wgpu.DeviceGetLimits(device)
	if limits_status != .Success do return {}, .Limits
	adapter_info, info_status := wgpu.AdapterGetInfo(request.adapter)
	if info_status != .Success do return {}, .Limits
	adapter_name: [128]u8
	adapter_name_len := min(len(adapter_info.device), len(adapter_name))
	copy(adapter_name[:], transmute([]u8)adapter_info.device)
	backend := adapter_info.backendType
	wgpu.AdapterInfoFreeMembers(adapter_info)

	shader_bytes, read_err := os.read_entire_file(cull_shader_path, context.allocator)
	if read_err != nil do return {}, .Shader_Read
	defer delete(shader_bytes)
	wgsl := wgpu.ShaderSourceWGSL{code = string(shader_bytes)}
	wgsl.chain.sType = .ShaderSourceWGSL
	shader := wgpu.DeviceCreateShaderModule(device, &wgpu.ShaderModuleDescriptor{
		nextInChain = &wgsl.chain,
		label = "PHXG2 V2 cull shader",
	})
	if shader == nil do return {}, .Shader_Module
	defer wgpu.ShaderModuleRelease(shader)

	pipeline := wgpu.DeviceCreateComputePipeline(device, &wgpu.ComputePipelineDescriptor{
		label = "PHXG2 v2 brick cull",
		compute = wgpu.ComputeState{module = shader, entryPoint = "cs_cull_bricks"},
	})
	if pipeline == nil do return {}, .Pipeline
	defer wgpu.ComputePipelineRelease(pipeline)
	bind_layout := wgpu.ComputePipelineGetBindGroupLayout(pipeline, 0)
	if bind_layout == nil do return {}, .Pipeline
	defer wgpu.BindGroupLayoutRelease(bind_layout)

	brick_bytes := (([^]u8)(raw_data(archive.bricks)))[:len(archive.bricks)*BRICK_META_BYTES]
	brick_buffer := gpu_buffer(device, "PHXG2 BrickMeta", u64(len(brick_bytes)), {.Storage, .CopyDst})
	residency_bytes := len(archive.bricks)*size_of(u32)
	residency_buffer := gpu_buffer(device, "PHXG2 residency map", u64(residency_bytes), {.Storage, .CopyDst})
	macro_buffer := gpu_buffer(device, "PHXG2 macro list", u64(len(archive.bricks)*size_of(u32)), {.Storage, .CopyDst})
	micro_buffer := gpu_buffer(device, "PHXG2 micro list", 256*2*size_of(u32), {.Storage, .CopyDst})
	cross_bytes := archive.header.cross_edge_count * CROSS_EDGE_HOT_BYTES
	cross_buffer := gpu_buffer(device, "PHXG2 cross edges", max(cross_bytes, CROSS_EDGE_HOT_BYTES), {.Storage, .CopyDst})
	selector: Brick_Selector
	if !brick_selector_init(&selector, 256) do return {}, .Buffer
	defer brick_selector_destroy(&selector)
	micro_count := brick_selector_select(&selector, archive.bricks, cam)
	pool_slots := max(micro_count, 1)
	node_pool_bytes := u64(pool_slots * NODES_PER_BRICK * size_of(Node_Hot))
	edge_pool_bytes := u64(pool_slots * EDGES_PER_BRICK_CAP * size_of(Edge_Hot))
	storage_sizes := [8]u64{
		u64(len(brick_bytes)),
		u64(residency_bytes),
		u64(len(archive.bricks)*size_of(u32)),
		256*2*size_of(u32),
		max(cross_bytes, CROSS_EDGE_HOT_BYTES),
		node_pool_bytes,
		edge_pool_bytes,
		size_of(Indirect_Counters),
	}
	for size in storage_sizes {
		if size > limits.maxBufferSize || size > limits.maxStorageBufferBindingSize do return {}, .Limits
	}
	node_buffer := gpu_buffer(device, "PHXG2 resident node pool", node_pool_bytes, {.Storage, .CopyDst})
	edge_buffer := gpu_buffer(device, "PHXG2 resident edge pool", edge_pool_bytes, {.Storage, .CopyDst})
	indirect_buffer := gpu_buffer(device, "PHXG2 indirect counters", size_of(Indirect_Counters), {.Storage, .CopySrc, .CopyDst, .Indirect})
	uniform_buffer := gpu_buffer(device, "PHXG2 camera uniform", size_of(V2_Camera_Uniform), {.Uniform, .CopyDst})
	readback_buffer := gpu_buffer(device, "PHXG2 indirect readback", size_of(Indirect_Counters), {.MapRead, .CopyDst})
	if brick_buffer == nil || residency_buffer == nil || macro_buffer == nil || micro_buffer == nil || cross_buffer == nil || node_buffer == nil || edge_buffer == nil || indirect_buffer == nil || uniform_buffer == nil || readback_buffer == nil {
		return {}, .Buffer
	}
	defer wgpu.BufferRelease(brick_buffer)
	defer wgpu.BufferRelease(residency_buffer)
	defer wgpu.BufferRelease(macro_buffer)
	defer wgpu.BufferRelease(micro_buffer)
	defer wgpu.BufferRelease(cross_buffer)
	defer wgpu.BufferRelease(node_buffer)
	defer wgpu.BufferRelease(edge_buffer)
	defer wgpu.BufferRelease(indirect_buffer)
	defer wgpu.BufferRelease(uniform_buffer)
	defer wgpu.BufferRelease(readback_buffer)

	residency := make([]u32, len(archive.bricks), context.allocator)
	defer delete(residency)
	for i in 0..<len(residency) { residency[i] = NOT_RESIDENT }
	node_pool := make([]Node_Hot, pool_slots*NODES_PER_BRICK, context.allocator)
	defer delete(node_pool)
	edge_pool := make([]Edge_Hot, pool_slots*EDGES_PER_BRICK_CAP, context.allocator)
	defer delete(edge_pool)
	node_scratch: [NODES_PER_BRICK]Node_Hot
	edge_scratch: [EDGES_PER_BRICK_CAP]Edge_Hot
	for slot in 0..<micro_count {
		brick_id := selector.items[slot].brick_id
		meta := archive.bricks[brick_id]
		node_count, node_err := archive_read_brick_nodes(archive, brick_id, node_scratch[:])
		edge_count, edge_err := archive_read_brick_edges(archive, brick_id, edge_scratch[:])
		if node_err != .None || edge_err != .None || node_count != int(meta.node_count) || edge_count != int(meta.edge_count) do return {}, .Archive
		base := slot*NODES_PER_BRICK
		copy(node_pool[base:base+node_count], node_scratch[:node_count])
		base = slot*EDGES_PER_BRICK_CAP
		copy(edge_pool[base:base+edge_count], edge_scratch[:edge_count])
		residency[brick_id] = u32(slot)
	}
	cross_edges := make([]Cross_Edge_Hot, int(archive.header.cross_edge_count), context.allocator)
	defer delete(cross_edges)
	cross_count, cross_err := archive_read_cross_edges(archive, cross_edges)
	if cross_err != .None || u64(cross_count) != archive.header.cross_edge_count do return {}, .Archive
	counters := Indirect_Counters{
		macro_vertex_count = 4,
		micro_node_vertex_count = 4,
		micro_edge_vertex_count = 2,
	}
	wgpu.QueueWriteBuffer(queue, brick_buffer, 0, raw_data(brick_bytes), uint(len(brick_bytes)))
	wgpu.QueueWriteBuffer(queue, residency_buffer, 0, raw_data(residency), uint(residency_bytes))
	if micro_count > 0 {
		wgpu.QueueWriteBuffer(queue, node_buffer, 0, raw_data(node_pool), uint(u64(micro_count)*NODES_PER_BRICK*NODE_HOT_BYTES))
		wgpu.QueueWriteBuffer(queue, edge_buffer, 0, raw_data(edge_pool), uint(u64(micro_count)*EDGES_PER_BRICK_CAP*EDGE_HOT_BYTES))
	}
	if cross_count > 0 {
		wgpu.QueueWriteBuffer(queue, cross_buffer, 0, raw_data(cross_edges), uint(cross_bytes))
	}
	wgpu.QueueWriteBuffer(queue, indirect_buffer, 0, &counters, size_of(counters))
	camera_uniform := cam
	wgpu.QueueWriteBuffer(queue, uniform_buffer, 0, &camera_uniform, size_of(camera_uniform))

	entries: [6]wgpu.BindGroupEntry
	entries[0] = {binding=0, buffer=uniform_buffer, size=size_of(V2_Camera_Uniform)}
	entries[1] = {binding=1, buffer=brick_buffer, size=u64(len(brick_bytes))}
	entries[2] = {binding=2, buffer=residency_buffer, size=u64(residency_bytes)}
	entries[3] = {binding=3, buffer=macro_buffer, size=u64(len(archive.bricks)*size_of(u32))}
	entries[4] = {binding=4, buffer=micro_buffer, size=256*2*size_of(u32)}
	entries[5] = {binding=5, buffer=indirect_buffer, size=size_of(Indirect_Counters)}
	bind_group := wgpu.DeviceCreateBindGroup(device, &wgpu.BindGroupDescriptor{
		label = "PHXG2 cull bindings",
		layout = bind_layout,
		entryCount = len(entries),
		entries = raw_data(entries[:]),
	})
	if bind_group == nil do return {}, .Bind_Group
	defer wgpu.BindGroupRelease(bind_group)

	render_bytes, render_read_err := os.read_entire_file(render_shader_path, context.allocator)
	if render_read_err != nil do return {}, .Shader_Read
	defer delete(render_bytes)
	render_wgsl := wgpu.ShaderSourceWGSL{code=string(render_bytes)}
	render_wgsl.chain.sType = .ShaderSourceWGSL
	render_shader := wgpu.DeviceCreateShaderModule(device, &wgpu.ShaderModuleDescriptor{
		nextInChain = &render_wgsl.chain,
		label = "PHXG2 V2 render shader",
	})
	if render_shader == nil do return {}, .Shader_Module
	defer wgpu.ShaderModuleRelease(render_shader)

	render_layout_entries: [8]wgpu.BindGroupLayoutEntry
	render_layout_entries[0] = {
		binding = 0,
		visibility = {.Vertex},
		buffer = {type=.Uniform, minBindingSize=size_of(V2_Camera_Uniform)},
	}
	for binding in 1..<8 {
		render_layout_entries[binding] = {
			binding = u32(binding),
			visibility = {.Vertex},
			buffer = {type=.ReadOnlyStorage},
		}
	}
	render_bind_layout := wgpu.DeviceCreateBindGroupLayout(device, &wgpu.BindGroupLayoutDescriptor{
		label = "PHXG2 render bindings",
		entryCount = len(render_layout_entries),
		entries = raw_data(render_layout_entries[:]),
	})
	if render_bind_layout == nil do return {}, .Render_Pipeline
	defer wgpu.BindGroupLayoutRelease(render_bind_layout)
	render_layouts := [1]wgpu.BindGroupLayout{render_bind_layout}
	render_pipeline_layout := wgpu.DeviceCreatePipelineLayout(device, &wgpu.PipelineLayoutDescriptor{
		label = "PHXG2 render pipeline layout",
		bindGroupLayoutCount = 1,
		bindGroupLayouts = raw_data(render_layouts[:]),
	})
	if render_pipeline_layout == nil do return {}, .Render_Pipeline
	defer wgpu.PipelineLayoutRelease(render_pipeline_layout)

	color_target := wgpu.ColorTargetState{
		format = .RGBA8Unorm,
		blend = &wgpu.BlendState{
			color = {operation=.Add, srcFactor=.One, dstFactor=.One},
			alpha = {operation=.Add, srcFactor=.One, dstFactor=.OneMinusSrcAlpha},
		},
		writeMask = wgpu.ColorWriteMaskFlags_All,
	}
	macro_depth := wgpu.DepthStencilState{
		format = .Depth32Float,
		depthWriteEnabled = .False,
		depthCompare = .LessEqual,
		stencilReadMask = 0xFFFF_FFFF,
		stencilWriteMask = 0xFFFF_FFFF,
	}
	vertex_state := wgpu.VertexState{module=render_shader, entryPoint="vs_macro_splat"}
	fragment_state := wgpu.FragmentState{
		module = render_shader,
		entryPoint = "fs_macro_splat",
		targetCount = 1,
		targets = &color_target,
	}
	render_pipeline := wgpu.DeviceCreateRenderPipeline(device, &wgpu.RenderPipelineDescriptor{
		label = "PHXG2 macro density splat",
		layout = render_pipeline_layout,
		vertex = vertex_state,
		primitive = {topology=.TriangleStrip, frontFace=.CCW, cullMode=.None},
		depthStencil = &macro_depth,
		multisample = {count=1, mask=0xFFFF_FFFF},
		fragment = &fragment_state,
	})
	if render_pipeline == nil do return {}, .Render_Pipeline
	defer wgpu.RenderPipelineRelease(render_pipeline)

	render_entries: [8]wgpu.BindGroupEntry
	render_entries[0] = {binding=0, buffer=uniform_buffer, size=size_of(V2_Camera_Uniform)}
	render_entries[1] = {binding=1, buffer=brick_buffer, size=u64(len(brick_bytes))}
	render_entries[2] = {binding=2, buffer=macro_buffer, size=u64(len(archive.bricks)*size_of(u32))}
	render_entries[3] = {binding=3, buffer=micro_buffer, size=256*2*size_of(u32)}
	render_entries[4] = {binding=4, buffer=node_buffer, size=node_pool_bytes}
	render_entries[5] = {binding=5, buffer=edge_buffer, size=edge_pool_bytes}
	render_entries[6] = {binding=6, buffer=cross_buffer, size=max(cross_bytes, CROSS_EDGE_HOT_BYTES)}
	render_entries[7] = {binding=7, buffer=residency_buffer, size=u64(residency_bytes)}
	render_group := wgpu.DeviceCreateBindGroup(device, &wgpu.BindGroupDescriptor{
		label = "PHXG2 macro render bindings",
		layout = render_bind_layout,
		entryCount = len(render_entries),
		entries = raw_data(render_entries[:]),
	})
	if render_group == nil do return {}, .Bind_Group
	defer wgpu.BindGroupRelease(render_group)

	edge_blend := wgpu.BlendState{
		color = {operation=.Add, srcFactor=.SrcAlpha, dstFactor=.OneMinusSrcAlpha},
		alpha = {operation=.Add, srcFactor=.One, dstFactor=.OneMinusSrcAlpha},
	}
	edge_target := wgpu.ColorTargetState{
		format = .RGBA8Unorm,
		blend = &edge_blend,
		writeMask = wgpu.ColorWriteMaskFlags_All,
	}
	edge_depth := wgpu.DepthStencilState{
		format = .Depth32Float,
		depthWriteEnabled = .False,
		depthCompare = .LessEqual,
		stencilReadMask = 0xFFFF_FFFF,
		stencilWriteMask = 0xFFFF_FFFF,
	}
	edge_vertex_state := wgpu.VertexState{module=render_shader, entryPoint="vs_cross_edge"}
	edge_fragment_state := wgpu.FragmentState{
		module = render_shader,
		entryPoint = "fs_edge",
		targetCount = 1,
		targets = &edge_target,
	}
	edge_pipeline := wgpu.DeviceCreateRenderPipeline(device, &wgpu.RenderPipelineDescriptor{
		label = "PHXG2 cross-brick edge pipeline",
		layout = render_pipeline_layout,
		vertex = edge_vertex_state,
		primitive = {topology=.LineList, frontFace=.CCW, cullMode=.None},
		depthStencil = &edge_depth,
		multisample = {count=1, mask=0xFFFF_FFFF},
		fragment = &edge_fragment_state,
	})
	if edge_pipeline == nil do return {}, .Render_Pipeline
	defer wgpu.RenderPipelineRelease(edge_pipeline)
	micro_edge_vertex_state := wgpu.VertexState{module=render_shader, entryPoint="vs_micro_edge"}
	micro_edge_fragment_state := wgpu.FragmentState{
		module = render_shader,
		entryPoint = "fs_edge",
		targetCount = 1,
		targets = &edge_target,
	}
	micro_edge_pipeline := wgpu.DeviceCreateRenderPipeline(device, &wgpu.RenderPipelineDescriptor{
		label = "PHXG2 micro intra-brick edge pipeline",
		layout = render_pipeline_layout,
		vertex = micro_edge_vertex_state,
		primitive = {topology=.LineList, frontFace=.CCW, cullMode=.None},
		depthStencil = &edge_depth,
		multisample = {count=1, mask=0xFFFF_FFFF},
		fragment = &micro_edge_fragment_state,
	})
	if micro_edge_pipeline == nil do return {}, .Render_Pipeline
	defer wgpu.RenderPipelineRelease(micro_edge_pipeline)

	node_blend := wgpu.BlendState{
		color = {operation=.Add, srcFactor=.SrcAlpha, dstFactor=.OneMinusSrcAlpha},
		alpha = {operation=.Add, srcFactor=.One, dstFactor=.OneMinusSrcAlpha},
	}
	node_target := wgpu.ColorTargetState{
		format = .RGBA8Unorm,
		blend = &node_blend,
		writeMask = wgpu.ColorWriteMaskFlags_All,
	}
	node_vertex_state := wgpu.VertexState{module=render_shader, entryPoint="vs_micro_node"}
	node_fragment_state := wgpu.FragmentState{
		module = render_shader,
		entryPoint = "fs_micro_node",
		targetCount = 1,
		targets = &node_target,
	}
	node_pipeline := wgpu.DeviceCreateRenderPipeline(device, &wgpu.RenderPipelineDescriptor{
		label = "PHXG2 micro SDF node pipeline",
		layout = render_pipeline_layout,
		vertex = node_vertex_state,
		primitive = {topology=.TriangleStrip, frontFace=.CCW, cullMode=.None},
		depthStencil = &wgpu.DepthStencilState{
			format = .Depth32Float,
			depthWriteEnabled = .True,
			depthCompare = .LessEqual,
			stencilReadMask = 0xFFFF_FFFF,
			stencilWriteMask = 0xFFFF_FFFF,
		},
		multisample = {count=1, mask=0xFFFF_FFFF},
		fragment = &node_fragment_state,
	})
	if node_pipeline == nil do return {}, .Render_Pipeline
	defer wgpu.RenderPipelineRelease(node_pipeline)

	const_render_width :: u32(1920)
	const_render_height :: u32(1080)
	if width != const_render_width || height != const_render_height do return {}, .Render_Target
	texture := wgpu.DeviceCreateTexture(device, &wgpu.TextureDescriptor{
		label = "PHXG2 headless RGBA8 render target",
		usage = {.RenderAttachment, .CopySrc},
		dimension = ._2D,
		size = {width=width, height=height, depthOrArrayLayers=1},
		format = .RGBA8Unorm,
		mipLevelCount = 1,
		sampleCount = 1,
	})
	if texture == nil do return {}, .Render_Target
	defer wgpu.TextureRelease(texture)
	texture_view := wgpu.TextureCreateView(texture)
	if texture_view == nil do return {}, .Render_Target
	defer wgpu.TextureViewRelease(texture_view)
	depth_texture := wgpu.DeviceCreateTexture(device, &wgpu.TextureDescriptor{
		label = "PHXG2 Depth32Float depth attachment",
		usage = {.RenderAttachment},
		dimension = ._2D,
		size = {width=width, height=height, depthOrArrayLayers=1},
		format = .Depth32Float,
		mipLevelCount = 1,
		sampleCount = 1,
	})
	if depth_texture == nil do return {}, .Render_Target
	defer wgpu.TextureRelease(depth_texture)
	depth_view := wgpu.TextureCreateView(depth_texture)
	if depth_view == nil do return {}, .Render_Target
	defer wgpu.TextureViewRelease(depth_view)
	row_bytes := ((width*4 + 255) / 256) * 256
	pixel_bytes := u64(row_bytes) * u64(height)
	if pixel_bytes > limits.maxBufferSize do return {}, .Limits
	pixel_readback := gpu_buffer(device, "PHXG2 rendered pixel readback", pixel_bytes, {.MapRead, .CopyDst})
	if pixel_readback == nil do return {}, .Buffer
	defer wgpu.BufferRelease(pixel_readback)

	render_start := time.now()
	encoder := wgpu.DeviceCreateCommandEncoder(device)
	if encoder == nil do return {}, .Dispatch
	defer wgpu.CommandEncoderRelease(encoder)
	pass := wgpu.CommandEncoderBeginComputePass(encoder)
	if pass == nil do return {}, .Dispatch
	wgpu.ComputePassEncoderSetPipeline(pass, pipeline)
	wgpu.ComputePassEncoderSetBindGroup(pass, 0, bind_group)
	workgroups := u32((len(archive.bricks)+63)/64)
	wgpu.ComputePassEncoderDispatchWorkgroups(pass, workgroups, 1, 1)
	wgpu.ComputePassEncoderEnd(pass)
	wgpu.ComputePassEncoderRelease(pass)
	color_attachments := [1]wgpu.RenderPassColorAttachment{{
		view = texture_view,
		depthSlice = wgpu.DEPTH_SLICE_UNDEFINED,
		loadOp = .Clear,
		storeOp = .Store,
		clearValue = {0.002, 0.004, 0.02, 1.0},
	}}
	depth_attachment := wgpu.RenderPassDepthStencilAttachment{
		view = depth_view,
		depthLoadOp = .Clear,
		depthStoreOp = .Store,
		depthClearValue = 1.0,
		stencilLoadOp = .Undefined,
		stencilStoreOp = .Undefined,
	}
	render_pass := wgpu.CommandEncoderBeginRenderPass(encoder, &wgpu.RenderPassDescriptor{
		label = "PHXG2 macro headless render pass",
		colorAttachmentCount = 1,
		colorAttachments = raw_data(color_attachments[:]),
		depthStencilAttachment = &depth_attachment,
	})
	if render_pass == nil do return {}, .Dispatch
	wgpu.RenderPassEncoderSetPipeline(render_pass, render_pipeline)
	wgpu.RenderPassEncoderSetBindGroup(render_pass, 0, render_group)
	wgpu.RenderPassEncoderDrawIndirect(render_pass, indirect_buffer, 0)
	if cross_count > 0 {
		wgpu.RenderPassEncoderSetPipeline(render_pass, edge_pipeline)
		wgpu.RenderPassEncoderDraw(render_pass, 2, u32(cross_count), 0, 0)
	}
	if micro_count > 0 {
		wgpu.RenderPassEncoderSetPipeline(render_pass, micro_edge_pipeline)
		wgpu.RenderPassEncoderDrawIndirect(render_pass, indirect_buffer, 32)
		wgpu.RenderPassEncoderSetPipeline(render_pass, node_pipeline)
		wgpu.RenderPassEncoderDrawIndirect(render_pass, indirect_buffer, 16)
	}
	wgpu.RenderPassEncoderEnd(render_pass)
	wgpu.RenderPassEncoderRelease(render_pass)
	wgpu.CommandEncoderCopyBufferToBuffer(encoder, indirect_buffer, 0, readback_buffer, 0, size_of(Indirect_Counters))
	source_texture := wgpu.TexelCopyTextureInfo{texture=texture, mipLevel=0, aspect=.All}
	destination_pixels := wgpu.TexelCopyBufferInfo{
		layout = {offset=0, bytesPerRow=row_bytes, rowsPerImage=height},
		buffer = pixel_readback,
	}
	copy_extent := wgpu.Extent3D{width=width, height=height, depthOrArrayLayers=1}
	wgpu.CommandEncoderCopyTextureToBuffer(encoder, &source_texture, &destination_pixels, &copy_extent)
	command_buffer := wgpu.CommandEncoderFinish(encoder)
	if command_buffer == nil do return {}, .Dispatch
	command_buffers := [1]wgpu.CommandBuffer{command_buffer}
	wgpu.QueueSubmit(queue, command_buffers[:])
	wgpu.CommandBufferRelease(command_buffer)

	map_future := wgpu.BufferMapAsync(readback_buffer, {.Read}, 0, size_of(Indirect_Counters), {
		mode = .AllowProcessEvents,
		callback = gpu_map_callback,
		userdata1 = &request,
	})
	_ = map_future
	if !gpu_wait_process_events(instance, &request.map_result.done) || request.map_result.status != .Success do return {}, .Map
	mapped := wgpu.BufferGetConstMappedRange(readback_buffer, 0, size_of(Indirect_Counters))
	if len(mapped) < size_of(Indirect_Counters) {
		wgpu.BufferUnmap(readback_buffer)
		return {}, .Map
	}
	mem.copy(&counters, raw_data(mapped), size_of(Indirect_Counters))
	wgpu.BufferUnmap(readback_buffer)
	if counters.macro_instance_count > archive.header.brick_count ||
	   counters.culled_bricks > archive.header.brick_count ||
	   counters.micro_brick_count != u32(micro_count) ||
	   counters.micro_node_instance_count != u32(micro_count*NODES_PER_BRICK) ||
	   counters.micro_edge_instance_count != u32(micro_count*EDGES_PER_BRICK_CAP) {
		return Gpu_Render_Receipt{macro_bricks=counters.macro_instance_count, culled_bricks=counters.culled_bricks}, .Counter_Mismatch
	}
	request.map_result = {}
	pixel_future := wgpu.BufferMapAsync(pixel_readback, {.Read}, 0, uint(pixel_bytes), {
		mode = .AllowProcessEvents,
		callback = gpu_map_callback,
		userdata1 = &request,
	})
	_ = pixel_future
	if !gpu_wait_process_events(instance, &request.map_result.done) || request.map_result.status != .Success do return {}, .Map
	mapped_pixels := wgpu.BufferGetConstMappedRange(pixel_readback, 0, uint(pixel_bytes))
	if len(mapped_pixels) < int(pixel_bytes) {
		wgpu.BufferUnmap(pixel_readback)
		return {}, .Map
	}
	pixels := (([^]u8)(raw_data(mapped_pixels)))[:int(pixel_bytes)]
	non_background: u64
	for y in 0..<int(height) {
		row := y*int(row_bytes)
		for x in 0..<int(width) {
			at := row + x*4
			if pixels[at] > 2 || pixels[at+1] > 2 || pixels[at+2] > 5 {
				non_background += 1
			}
		}
	}
	pixel_digest := sub.blake3_hash(pixels)
	if pixel_output_path != "" && os.write_entire_file(pixel_output_path, pixels) != nil {
		wgpu.BufferUnmap(pixel_readback)
		return {}, .Frame_Write
	}
	wgpu.BufferUnmap(pixel_readback)
	if non_background == 0 do return {}, .Blank_Frame
	return Gpu_Render_Receipt{
		macro_bricks = counters.macro_instance_count,
		micro_bricks = counters.micro_brick_count,
		micro_nodes = counters.micro_node_instance_count,
		micro_edges = counters.micro_edge_instance_count,
		culled_bricks = counters.culled_bricks,
		width = width,
		height = height,
		non_background_pixels = non_background,
		frame_elapsed_ms = time.duration_milliseconds(time.since(render_start)),
		pixel_blake3 = pixel_digest,
		adapter_name = adapter_name,
		adapter_name_len = u8(adapter_name_len),
		backend = backend,
		max_buffer_bytes = limits.maxBufferSize,
		max_storage_binding_bytes = limits.maxStorageBufferBindingSize,
	}, .None
}

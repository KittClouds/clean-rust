package graph_render_v2

import "core:os"
import wgpu "vendor:wgpu"

Brick_Engine_Error :: enum u8 {
	None,
	Archive,
	Invalid_Argument,
	Pool,
	Limits,
	Buffer,
	Shader,
	Pipeline,
	Bind_Group,
}

Engine_Pool_Upload_Context :: struct {
	queue:       wgpu.Queue,
	node_buffer: wgpu.Buffer,
	edge_buffer: wgpu.Buffer,
	capacity:    u32,
}

Brick_Engine_V2 :: struct {
	device:             wgpu.Device,
	queue:              wgpu.Queue,
	surface_format:     wgpu.TextureFormat,
	archive:            Graph_Archive,
	pool:               Brick_Residency_Pool,
	node_pool:          wgpu.Buffer,
	edge_pool:          wgpu.Buffer,
	brick_buffer:       wgpu.Buffer,
	residency_buffer:   wgpu.Buffer,
	macro_buffer:       wgpu.Buffer,
	micro_buffer:       wgpu.Buffer,
	cross_buffer:       wgpu.Buffer,
	indirect_buffer:    wgpu.Buffer,
	uniform_buffer:     wgpu.Buffer,
	compute_pipeline:   wgpu.ComputePipeline,
	compute_bind_group: wgpu.BindGroup,
	render_bind_layout: wgpu.BindGroupLayout,
	render_bind_group:  wgpu.BindGroup,
	macro_pipeline:     wgpu.RenderPipeline,
	cross_pipeline:     wgpu.RenderPipeline,
	micro_edge_pipeline: wgpu.RenderPipeline,
	micro_node_pipeline: wgpu.RenderPipeline,
	max_micro_bricks:   u32,
	sse_threshold_px:   f32,
	lod_debug:          u32,
	frame_index:        u64,
	initialized:        bool,
	// Pass 3: optional GPU timestamps for the cull pass (nil = none).
	compute_timestamp_writes: ^wgpu.PassTimestampWrites,
}

gpu_pool_buffer_sizes :: #force_inline proc "contextless" (tier: Vram_Pool_Tier) -> (nodes, edges: u64) {
	capacity := u64(vram_pool_capacity(tier))
	return capacity*NODES_PER_BRICK*NODE_HOT_BYTES, capacity*EDGES_PER_BRICK_CAP*EDGE_HOT_BYTES
}

engine_gpu_buffer :: proc(device: wgpu.Device, label: string, bytes: u64, usage: wgpu.BufferUsageFlags) -> wgpu.Buffer {
	if bytes == 0 do return nil
	return wgpu.DeviceCreateBuffer(device, &wgpu.BufferDescriptor{
		label = label,
		usage = usage,
		size = bytes,
		mappedAtCreation = false,
	})
}

engine_make_pool_buffers :: proc(device: wgpu.Device, tier: Vram_Pool_Tier, limits: wgpu.Limits) -> (nodes, edges: wgpu.Buffer, ok: bool) {
	node_bytes, edge_bytes := gpu_pool_buffer_sizes(tier)
	if node_bytes == 0 || edge_bytes == 0 || node_bytes >= 256*1024*1024 || edge_bytes >= 256*1024*1024 do return nil, nil, false
	if node_bytes > limits.maxBufferSize || edge_bytes > limits.maxBufferSize || node_bytes > limits.maxStorageBufferBindingSize || edge_bytes > limits.maxStorageBufferBindingSize do return nil, nil, false
	nodes = engine_gpu_buffer(device, "PHXG2 fixed-tier node residency pool", node_bytes, {.Storage, .CopyDst})
	if nodes == nil do return nil, nil, false
	edges = engine_gpu_buffer(device, "PHXG2 fixed-tier edge residency pool", edge_bytes, {.Storage, .CopyDst})
	if edges == nil {
		wgpu.BufferRelease(nodes)
		return nil, nil, false
	}
	return nodes, edges, true
}

engine_create :: proc(
	device: wgpu.Device,
	queue: wgpu.Queue,
	surface_format: wgpu.TextureFormat,
	archive_path, cull_shader_path, render_shader_path: string,
	tier: Vram_Pool_Tier,
	sse_threshold_px: f32,
	lod_debug: bool,
) -> (engine: Brick_Engine_V2, err: Brick_Engine_Error) {
	if device == nil || queue == nil || surface_format == .Undefined || sse_threshold_px < 0 do return {}, .Invalid_Argument
	engine.device = device
	engine.queue = queue
	engine.surface_format = surface_format
	engine.max_micro_bricks = 256
	engine.sse_threshold_px = sse_threshold_px
	engine.lod_debug = 1 if lod_debug else 0
	defer if err != .None do engine_destroy(&engine)
	opened_archive, archive_error := archive_open(archive_path)
	engine.archive = opened_archive
	if archive_error != .None do return {}, .Archive
	if !pool_init(&engine.pool, len(engine.archive.bricks), tier) do return {}, .Pool
	limits, limits_status := wgpu.DeviceGetLimits(device)
	if limits_status != .Success do return {}, .Limits
	node_pool, edge_pool, pool_buffers_ok := engine_make_pool_buffers(device, tier, limits)
	if !pool_buffers_ok do return {}, .Limits
	engine.node_pool = node_pool
	engine.edge_pool = edge_pool
	brick_bytes := u64(len(engine.archive.bricks))*BRICK_META_BYTES
	residency_bytes := u64(len(engine.archive.bricks))*size_of(u32)
	macro_bytes := u64(len(engine.archive.bricks))*size_of(u32)
	micro_bytes := u64(engine.max_micro_bricks)*2*size_of(u32)
	cross_bytes := engine.archive.header.cross_edge_count*CROSS_EDGE_HOT_BYTES
	engine.brick_buffer = engine_gpu_buffer(device, "PHXG2 persistent brick directory", brick_bytes, {.Storage, .CopyDst})
	engine.residency_buffer = engine_gpu_buffer(device, "PHXG2 persistent residency map", residency_bytes, {.Storage, .CopyDst})
	engine.macro_buffer = engine_gpu_buffer(device, "PHXG2 persistent macro list", macro_bytes, {.Storage, .CopyDst})
	engine.micro_buffer = engine_gpu_buffer(device, "PHXG2 persistent micro list", micro_bytes, {.Storage, .CopyDst, .CopySrc}) // CopySrc: pass-3 order diagnostics
	engine.cross_buffer = engine_gpu_buffer(device, "PHXG2 persistent cross edges", max(cross_bytes, CROSS_EDGE_HOT_BYTES), {.Storage, .CopyDst})
	engine.indirect_buffer = engine_gpu_buffer(device, "PHXG2 persistent indirect counters", size_of(Indirect_Counters), {.Storage, .CopySrc, .CopyDst, .Indirect})
	engine.uniform_buffer = engine_gpu_buffer(device, "PHXG2 persistent camera uniform", size_of(V2_Camera_Uniform), {.Uniform, .CopyDst})
	if engine.brick_buffer == nil || engine.residency_buffer == nil || engine.macro_buffer == nil || engine.micro_buffer == nil || engine.cross_buffer == nil || engine.indirect_buffer == nil || engine.uniform_buffer == nil do return {}, .Buffer
	if brick_bytes > limits.maxStorageBufferBindingSize || residency_bytes > limits.maxStorageBufferBindingSize || macro_bytes > limits.maxStorageBufferBindingSize || cross_bytes > limits.maxStorageBufferBindingSize do return {}, .Limits
	wgpu.QueueWriteBuffer(queue, engine.brick_buffer, 0, raw_data(engine.archive.bricks), uint(brick_bytes))
	residency_init := make([]u32, len(engine.pool.brick_to_slot))
	defer delete(residency_init)
	for i in 0..<len(residency_init) { residency_init[i] = NOT_RESIDENT }
	wgpu.QueueWriteBuffer(queue, engine.residency_buffer, 0, raw_data(residency_init), uint(residency_bytes))
	if cross_bytes > 0 {
		cross := make([]Cross_Edge_Hot, int(engine.archive.header.cross_edge_count))
		defer delete(cross)
		count, read_err := archive_read_cross_edges(&engine.archive, cross)
		if read_err != .None || u64(count) != engine.archive.header.cross_edge_count do return {}, .Archive
		wgpu.QueueWriteBuffer(queue, engine.cross_buffer, 0, raw_data(cross), uint(cross_bytes))
	}
	if !engine_create_pipelines(&engine, cull_shader_path, render_shader_path) do return {}, .Pipeline
	engine.initialized = true
	return engine, .None
}

engine_create_pipelines :: proc(engine: ^Brick_Engine_V2, cull_shader_path, render_shader_path: string) -> bool {
	device := engine.device
	cull_bytes, cull_err := os.read_entire_file(cull_shader_path, context.allocator)
	if cull_err != nil do return false
	defer delete(cull_bytes)
	cull_source := wgpu.ShaderSourceWGSL{code=string(cull_bytes)}
	cull_source.chain.sType = .ShaderSourceWGSL
	cull_shader := wgpu.DeviceCreateShaderModule(device, &wgpu.ShaderModuleDescriptor{
		nextInChain = &cull_source.chain,
		label = "PHXG2 persistent cull shader",
	})
	if cull_shader == nil do return false
	defer wgpu.ShaderModuleRelease(cull_shader)
	engine.compute_pipeline = wgpu.DeviceCreateComputePipeline(device, &wgpu.ComputePipelineDescriptor{
		label = "PHXG2 persistent brick culler",
		compute = {module=cull_shader, entryPoint="cs_cull_bricks"},
	})
	if engine.compute_pipeline == nil do return false
	cull_layout := wgpu.ComputePipelineGetBindGroupLayout(engine.compute_pipeline, 0)
	if cull_layout == nil do return false
	defer wgpu.BindGroupLayoutRelease(cull_layout)
	compute_entries: [6]wgpu.BindGroupEntry
	compute_entries[0] = {binding=0, buffer=engine.uniform_buffer, size=size_of(V2_Camera_Uniform)}
	compute_entries[1] = {binding=1, buffer=engine.brick_buffer, size=u64(len(engine.archive.bricks))*BRICK_META_BYTES}
	compute_entries[2] = {binding=2, buffer=engine.residency_buffer, size=u64(len(engine.archive.bricks))*size_of(u32)}
	compute_entries[3] = {binding=3, buffer=engine.macro_buffer, size=u64(len(engine.archive.bricks))*size_of(u32)}
	compute_entries[4] = {binding=4, buffer=engine.micro_buffer, size=u64(engine.max_micro_bricks)*2*size_of(u32)}
	compute_entries[5] = {binding=5, buffer=engine.indirect_buffer, size=size_of(Indirect_Counters)}
	engine.compute_bind_group = wgpu.DeviceCreateBindGroup(device, &wgpu.BindGroupDescriptor{
		label = "PHXG2 persistent cull bindings",
		layout = cull_layout,
		entryCount = len(compute_entries),
		entries = raw_data(compute_entries[:]),
	})
	if engine.compute_bind_group == nil do return false

	render_bytes, render_err := os.read_entire_file(render_shader_path, context.allocator)
	if render_err != nil do return false
	defer delete(render_bytes)
	render_source := wgpu.ShaderSourceWGSL{code=string(render_bytes)}
	render_source.chain.sType = .ShaderSourceWGSL
	render_shader := wgpu.DeviceCreateShaderModule(device, &wgpu.ShaderModuleDescriptor{
		nextInChain = &render_source.chain,
		label = "PHXG2 persistent render shader",
	})
	if render_shader == nil do return false
	defer wgpu.ShaderModuleRelease(render_shader)
	render_layout_entries: [8]wgpu.BindGroupLayoutEntry
	render_layout_entries[0] = {binding=0, visibility={.Vertex}, buffer={type=.Uniform, minBindingSize=size_of(V2_Camera_Uniform)}}
	for binding in 1..<8 {
		render_layout_entries[binding] = {binding=u32(binding), visibility={.Vertex}, buffer={type=.ReadOnlyStorage}}
	}
	render_layout := wgpu.DeviceCreateBindGroupLayout(device, &wgpu.BindGroupLayoutDescriptor{
		label = "PHXG2 persistent render bind layout",
		entryCount = len(render_layout_entries),
		entries = raw_data(render_layout_entries[:]),
	})
	if render_layout == nil do return false
	engine.render_bind_layout = render_layout
	render_layouts := [1]wgpu.BindGroupLayout{render_layout}
	render_pipeline_layout := wgpu.DeviceCreatePipelineLayout(device, &wgpu.PipelineLayoutDescriptor{
		label = "PHXG2 persistent render pipeline layout",
		bindGroupLayoutCount = 1,
		bindGroupLayouts = raw_data(render_layouts[:]),
	})
	if render_pipeline_layout == nil do return false
	defer wgpu.PipelineLayoutRelease(render_pipeline_layout)

	macro_blend := wgpu.BlendState{
		color = {operation=.Add, srcFactor=.One, dstFactor=.One},
		alpha = {operation=.Add, srcFactor=.One, dstFactor=.OneMinusSrcAlpha},
	}
	alpha_blend := wgpu.BlendState{
		color = {operation=.Add, srcFactor=.SrcAlpha, dstFactor=.OneMinusSrcAlpha},
		alpha = {operation=.Add, srcFactor=.One, dstFactor=.OneMinusSrcAlpha},
	}
	macro_depth := wgpu.DepthStencilState{format=.Depth32Float, depthWriteEnabled=.False, depthCompare=.LessEqual, stencilReadMask=0xFFFF_FFFF, stencilWriteMask=0xFFFF_FFFF}
	edge_depth := wgpu.DepthStencilState{format=.Depth32Float, depthWriteEnabled=.False, depthCompare=.LessEqual, stencilReadMask=0xFFFF_FFFF, stencilWriteMask=0xFFFF_FFFF}
	node_depth := wgpu.DepthStencilState{format=.Depth32Float, depthWriteEnabled=.True, depthCompare=.LessEqual, stencilReadMask=0xFFFF_FFFF, stencilWriteMask=0xFFFF_FFFF}
	engine.macro_pipeline = engine_make_render_pipeline(device, render_pipeline_layout, render_shader, "PHXG2 persistent macro pipeline", "vs_macro_splat", "fs_macro_splat", engine.surface_format, macro_blend, .TriangleStrip, macro_depth)
	engine.cross_pipeline = engine_make_render_pipeline(device, render_pipeline_layout, render_shader, "PHXG2 persistent cross-edge pipeline", "vs_cross_edge", "fs_edge", engine.surface_format, alpha_blend, .LineList, edge_depth)
	engine.micro_edge_pipeline = engine_make_render_pipeline(device, render_pipeline_layout, render_shader, "PHXG2 persistent micro-edge pipeline", "vs_micro_edge", "fs_edge", engine.surface_format, alpha_blend, .LineList, edge_depth)
	engine.micro_node_pipeline = engine_make_render_pipeline(device, render_pipeline_layout, render_shader, "PHXG2 persistent micro-node pipeline", "vs_micro_node", "fs_micro_node", engine.surface_format, alpha_blend, .TriangleStrip, node_depth)
	if engine.macro_pipeline == nil || engine.cross_pipeline == nil || engine.micro_edge_pipeline == nil || engine.micro_node_pipeline == nil do return false
	return engine_create_render_bind_group(engine)
}

engine_create_render_bind_group :: proc(engine: ^Brick_Engine_V2) -> bool {
	if engine == nil || engine.render_bind_layout == nil do return false
	node_bytes, edge_bytes := gpu_pool_buffer_sizes(engine.pool.tier)
	entries: [8]wgpu.BindGroupEntry
	entries[0] = {binding=0, buffer=engine.uniform_buffer, size=size_of(V2_Camera_Uniform)}
	entries[1] = {binding=1, buffer=engine.brick_buffer, size=u64(len(engine.archive.bricks))*BRICK_META_BYTES}
	entries[2] = {binding=2, buffer=engine.macro_buffer, size=u64(len(engine.archive.bricks))*size_of(u32)}
	entries[3] = {binding=3, buffer=engine.micro_buffer, size=u64(engine.max_micro_bricks)*2*size_of(u32)}
	entries[4] = {binding=4, buffer=engine.node_pool, size=node_bytes}
	entries[5] = {binding=5, buffer=engine.edge_pool, size=edge_bytes}
	entries[6] = {binding=6, buffer=engine.cross_buffer, size=max(engine.archive.header.cross_edge_count*CROSS_EDGE_HOT_BYTES, CROSS_EDGE_HOT_BYTES)}
	entries[7] = {binding=7, buffer=engine.residency_buffer, size=u64(len(engine.archive.bricks))*size_of(u32)}
	new_group := wgpu.DeviceCreateBindGroup(engine.device, &wgpu.BindGroupDescriptor{
		label = "PHXG2 persistent render bindings",
		layout = engine.render_bind_layout,
		entryCount = len(entries),
		entries = raw_data(entries[:]),
	})
	if new_group == nil do return false
	if engine.render_bind_group != nil do wgpu.BindGroupRelease(engine.render_bind_group)
	engine.render_bind_group = new_group
	return true
}

engine_make_render_pipeline :: proc(
	device: wgpu.Device,
	layout: wgpu.PipelineLayout,
	shader: wgpu.ShaderModule,
	label, vertex_entry, fragment_entry: string,
	format: wgpu.TextureFormat,
	blend: wgpu.BlendState,
	topology: wgpu.PrimitiveTopology,
	depth: wgpu.DepthStencilState,
) -> wgpu.RenderPipeline {
	blend_value := blend
	depth_value := depth
	target := wgpu.ColorTargetState{format=format, blend=&blend_value, writeMask=wgpu.ColorWriteMaskFlags_All}
	fragment := wgpu.FragmentState{module=shader, entryPoint=fragment_entry, targetCount=1, targets=&target}
	vertex := wgpu.VertexState{module=shader, entryPoint=vertex_entry}
	return wgpu.DeviceCreateRenderPipeline(device, &wgpu.RenderPipelineDescriptor{
		label = label,
		layout = layout,
		vertex = vertex,
		primitive = {topology=topology, frontFace=.CCW, cullMode=.None},
		depthStencil = &depth_value,
		multisample = {count=1, mask=0xFFFF_FFFF},
		fragment = &fragment,
	})
}

engine_pool_upload :: proc(slot, brick_id: u32, staging: []u8, node_bytes, edge_bytes: u32, userdata: rawptr) -> bool {
	_ = brick_id
	upload := cast(^Engine_Pool_Upload_Context)userdata
	if upload == nil || upload.queue == nil || slot >= upload.capacity || len(staging) < 96*1024 || node_bytes > NODES_PER_BRICK*NODE_HOT_BYTES || edge_bytes > EDGES_PER_BRICK_CAP*EDGE_HOT_BYTES do return false
	node_offset := u64(slot)*NODES_PER_BRICK*NODE_HOT_BYTES
	edge_offset := u64(slot)*EDGES_PER_BRICK_CAP*EDGE_HOT_BYTES
	if node_bytes > 0 do wgpu.QueueWriteBuffer(upload.queue, upload.node_buffer, node_offset, raw_data(staging[:node_bytes]), uint(node_bytes))
	if edge_bytes > 0 do wgpu.QueueWriteBuffer(upload.queue, upload.edge_buffer, edge_offset, raw_data(staging[NODES_PER_BRICK*NODE_HOT_BYTES:NODES_PER_BRICK*NODE_HOT_BYTES+int(edge_bytes)]), uint(edge_bytes))
	return true
}

engine_prepare_frame :: proc(
	engine: ^Brick_Engine_V2,
	encoder: wgpu.CommandEncoder,
	camera: V2_Camera_Uniform,
	width, height: u32,
	show_edges: bool,
	edge_opacity: f32,
	max_uploads_per_frame: u32,
) -> (telemetry: Pool_Stream_Telemetry, err: Brick_Engine_Error) {
	if engine == nil || !engine.initialized || encoder == nil || width == 0 || height == 0 do return {}, .Invalid_Argument
	engine.frame_index += 1
	cam := camera
	cam.viewport_params[0] = f32(width)
	cam.viewport_params[1] = f32(height)
	cam.viewport_params[3] = engine.sse_threshold_px
	cam.lod_params[2] = edge_opacity
	cam.mode_flags = {engine.lod_debug, 1 if show_edges else 0, engine.archive.header.brick_count, engine.max_micro_bricks}
	upload_context := Engine_Pool_Upload_Context{queue=engine.queue, node_buffer=engine.node_pool, edge_buffer=engine.edge_pool, capacity=u32(engine.pool.capacity)}
	telemetry = pool_stream_for_camera(&engine.pool, &engine.archive, cam, engine.frame_index, max_uploads_per_frame, engine_pool_upload, &upload_context)
	engine_upload_dirty_residency(engine)
	counters := Indirect_Counters{macro_vertex_count=4, micro_node_vertex_count=4, micro_edge_vertex_count=2}
	wgpu.QueueWriteBuffer(engine.queue, engine.indirect_buffer, 0, &counters, size_of(counters))
	wgpu.QueueWriteBuffer(engine.queue, engine.uniform_buffer, 0, &cam, size_of(cam))
	compute_descriptor := wgpu.ComputePassDescriptor{label = "PHXG2 persistent brick cull", timestampWrites = engine.compute_timestamp_writes}
	compute_pass := wgpu.CommandEncoderBeginComputePass(encoder, &compute_descriptor)
	if compute_pass == nil do return telemetry, .Pipeline
	wgpu.ComputePassEncoderSetPipeline(compute_pass, engine.compute_pipeline)
	wgpu.ComputePassEncoderSetBindGroup(compute_pass, 0, engine.compute_bind_group)
	workgroups := u32((len(engine.archive.bricks)+63)/64)
	wgpu.ComputePassEncoderDispatchWorkgroups(compute_pass, workgroups, 1, 1)
	wgpu.ComputePassEncoderEnd(compute_pass)
	wgpu.ComputePassEncoderRelease(compute_pass)
	return telemetry, .None
}

engine_upload_dirty_residency :: proc(engine: ^Brick_Engine_V2) {
	pool := &engine.pool
	for i := 1; i < pool.dirty_brick_count; i += 1 {
		value := pool.dirty_bricks[i]
		j := i
		for j > 0 && pool.dirty_bricks[j-1] > value {
			pool.dirty_bricks[j] = pool.dirty_bricks[j-1]
			j -= 1
		}
		pool.dirty_bricks[j] = value
	}
	i := 0
	for i < pool.dirty_brick_count {
		first := int(pool.dirty_bricks[i])
		last := first
		i += 1
		for i < pool.dirty_brick_count && int(pool.dirty_bricks[i]) == last+1 {
			last += 1
			i += 1
		}
		values := pool.brick_to_slot[first:last+1]
		wgpu.QueueWriteBuffer(engine.queue, engine.residency_buffer, u64(first)*size_of(u32), raw_data(values), uint(len(values)*size_of(u32)))
	}
	pool_clear_dirty(pool)
}

engine_render_in_pass :: proc(engine: ^Brick_Engine_V2, render_pass: wgpu.RenderPassEncoder, show_edges: bool) -> Brick_Engine_Error {
	if engine == nil || !engine.initialized || render_pass == nil do return .Invalid_Argument
	wgpu.RenderPassEncoderSetBindGroup(render_pass, 0, engine.render_bind_group)
	wgpu.RenderPassEncoderSetPipeline(render_pass, engine.macro_pipeline)
	wgpu.RenderPassEncoderDrawIndirect(render_pass, engine.indirect_buffer, 0)
	if show_edges && engine.archive.header.cross_edge_count > 0 {
		wgpu.RenderPassEncoderSetPipeline(render_pass, engine.cross_pipeline)
		wgpu.RenderPassEncoderDraw(render_pass, 2, u32(engine.archive.header.cross_edge_count), 0, 0)
	}
	if engine.max_micro_bricks > 0 {
		if show_edges {
			wgpu.RenderPassEncoderSetPipeline(render_pass, engine.micro_edge_pipeline)
			wgpu.RenderPassEncoderDrawIndirect(render_pass, engine.indirect_buffer, 32)
		}
		wgpu.RenderPassEncoderSetPipeline(render_pass, engine.micro_node_pipeline)
		wgpu.RenderPassEncoderDrawIndirect(render_pass, engine.indirect_buffer, 16)
	}
	return .None
}

engine_set_pool_tier :: proc(engine: ^Brick_Engine_V2, tier: Vram_Pool_Tier) -> Brick_Engine_Error {
	if engine == nil || !engine.initialized do return .Invalid_Argument
	limits, status := wgpu.DeviceGetLimits(engine.device)
	if status != .Success do return .Limits
	if tier == engine.pool.tier do return .None
	new_nodes, new_edges, ok := engine_make_pool_buffers(engine.device, tier, limits)
	if !ok do return .Limits
	new_pool: Brick_Residency_Pool
	if !pool_init(&new_pool, len(engine.archive.bricks), tier) {
		wgpu.BufferRelease(new_nodes)
		wgpu.BufferRelease(new_edges)
		return .Pool
	}
	old_nodes := engine.node_pool
	old_edges := engine.edge_pool
	old_pool := engine.pool
	engine.node_pool = new_nodes
	engine.edge_pool = new_edges
	engine.pool = new_pool
	if !engine_create_render_bind_group(engine) {
		engine.node_pool = old_nodes
		engine.edge_pool = old_edges
		engine.pool = old_pool
		pool_destroy(&new_pool)
		wgpu.BufferRelease(new_nodes)
		wgpu.BufferRelease(new_edges)
		return .Bind_Group
	}
	for i in 0..<len(engine.pool.brick_to_slot) { engine.pool.brick_to_slot[i] = NOT_RESIDENT }
	wgpu.QueueWriteBuffer(engine.queue, engine.residency_buffer, 0, raw_data(engine.pool.brick_to_slot), uint(len(engine.pool.brick_to_slot)*size_of(u32)))
	pool_destroy(&old_pool)
	wgpu.BufferRelease(old_nodes)
	wgpu.BufferRelease(old_edges)
	return .None
}

engine_destroy :: proc(engine: ^Brick_Engine_V2) {
	if engine == nil do return
	if engine.render_bind_group != nil do wgpu.BindGroupRelease(engine.render_bind_group)
	if engine.compute_bind_group != nil do wgpu.BindGroupRelease(engine.compute_bind_group)
	if engine.render_bind_layout != nil do wgpu.BindGroupLayoutRelease(engine.render_bind_layout)
	if engine.macro_pipeline != nil do wgpu.RenderPipelineRelease(engine.macro_pipeline)
	if engine.cross_pipeline != nil do wgpu.RenderPipelineRelease(engine.cross_pipeline)
	if engine.micro_edge_pipeline != nil do wgpu.RenderPipelineRelease(engine.micro_edge_pipeline)
	if engine.micro_node_pipeline != nil do wgpu.RenderPipelineRelease(engine.micro_node_pipeline)
	if engine.compute_pipeline != nil do wgpu.ComputePipelineRelease(engine.compute_pipeline)
	if engine.brick_buffer != nil do wgpu.BufferRelease(engine.brick_buffer)
	if engine.residency_buffer != nil do wgpu.BufferRelease(engine.residency_buffer)
	if engine.macro_buffer != nil do wgpu.BufferRelease(engine.macro_buffer)
	if engine.micro_buffer != nil do wgpu.BufferRelease(engine.micro_buffer)
	if engine.cross_buffer != nil do wgpu.BufferRelease(engine.cross_buffer)
	if engine.indirect_buffer != nil do wgpu.BufferRelease(engine.indirect_buffer)
	if engine.uniform_buffer != nil do wgpu.BufferRelease(engine.uniform_buffer)
	if engine.node_pool != nil do wgpu.BufferRelease(engine.node_pool)
	if engine.edge_pool != nil do wgpu.BufferRelease(engine.edge_pool)
	pool_destroy(&engine.pool)
	archive_close(&engine.archive)
	engine^ = {}
}

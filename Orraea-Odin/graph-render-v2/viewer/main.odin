package graph_render_v2_viewer

import "core:os"
import windows "core:sys/windows"
import gr "../src"
import wgpu "vendor:wgpu"

DEFAULT_ARCHIVE :: "C:/orraenix-data/graph-v2-lab/orraenix-live.phxg2"

main :: proc() {
	archive_path := DEFAULT_ARCHIVE
	selected_backend := wgpu.BackendType.Vulkan
	i := 1
	for i < len(os.args) {
		if os.args[i] == "--archive" && i+1 < len(os.args) {
			archive_path = os.args[i+1]
			i += 1
		} else if os.args[i] == "--backend" && i+1 < len(os.args) {
			switch os.args[i+1] {
			case "vulkan": selected_backend = .Vulkan
			case "dx12": selected_backend = .D3D12
			case:
				viewer_error("--backend must be vulkan or dx12.")
				return
			}
			i += 1
		}
		i += 1
	}
	if !run_viewer(archive_path, selected_backend) do os.exit(1)
}

run_viewer :: proc(archive_path: string, selected_backend: wgpu.BackendType) -> bool {
	hinstance := cast(windows.HINSTANCE)windows.GetModuleHandleW(nil)
	if hinstance == nil {
		viewer_error("Windows could not identify the viewer process.")
		return false
	}
	parent, canvas, ui_ok := viewer_ui_create(hinstance)
	if !ui_ok {
		viewer_error("Could not create the Pharos Graph Studio window.")
		return false
	}
	defer viewer_ui_destroy(parent, hinstance)

	instance := wgpu.CreateInstance()
	if instance == nil {
		viewer_error("WebGPU could not create an instance.")
		return false
	}
	defer wgpu.InstanceRelease(instance)

	request: gr.Gpu_Request_Result
	options := wgpu.RequestAdapterOptions{
		featureLevel = .Core,
		powerPreference = .HighPerformance,
		backendType = selected_backend,
	}
	_ = wgpu.InstanceRequestAdapter(instance, &options, {
		mode = .AllowProcessEvents,
		callback = gr.gpu_adapter_callback,
		userdata1 = &request,
	})
	if !gr.gpu_wait_process_events(instance, &request.adapter_done) || request.adapter_status != .Success || request.adapter == nil {
		viewer_error("No WebGPU adapter was available for the selected backend.")
		return false
	}
	adapter := request.adapter
	defer wgpu.AdapterRelease(adapter)
	adapter_info, adapter_info_status := wgpu.AdapterGetInfo(adapter)
	if adapter_info_status == .Success {
		viewer_state.adapter_name_len = min(len(adapter_info.device), len(viewer_state.adapter_name))
		copy(viewer_state.adapter_name[:], transmute([]u8)adapter_info.device)
		wgpu.AdapterInfoFreeMembers(adapter_info)
	}

	telemetry: gr.Gpu_Error_Telemetry
	device, _ := gr.gpu_request_instrumented_device(instance, adapter, &request, &telemetry)
	if device == nil {
		viewer_error("WebGPU could not create a device.")
		return false
	}
	defer wgpu.DeviceRelease(device)
	queue := wgpu.DeviceGetQueue(device)
	if queue == nil {
		viewer_error("WebGPU could not create a command queue.")
		return false
	}
	defer wgpu.QueueRelease(queue)

	client: windows.RECT
	if !windows.GetClientRect(canvas, &client) {
		viewer_error("Windows could not measure the render canvas.")
		return false
	}
	width := u32(max(client.right-client.left, 1))
	height := u32(max(client.bottom-client.top, 1))
	surface, surface_format, surface_err := gr.surface_create_from_hwnd(
		instance,
		adapter,
		device,
		rawptr(hinstance),
		rawptr(canvas),
		width,
		height,
	)
	if surface_err != .None {
		viewer_error("Could not connect the WGPU renderer to the canvas.")
		return false
	}
	defer gr.surface_destroy(&surface)

	executable_dir, path_err := os.get_executable_directory(context.allocator)
	if path_err != nil {
		viewer_error("Could not locate the viewer's shader directory.")
		return false
	}
	defer delete(executable_dir)
	cull_path, cull_path_err := os.join_path({executable_dir, "shaders", "v2_cull_bricks.wgsl"}, context.allocator)
	if cull_path_err != nil {
		viewer_error("Could not build the cull shader path.")
		return false
	}
	defer delete(cull_path)
	render_path, render_path_err := os.join_path({executable_dir, "shaders", "v2_render_bricks.wgsl"}, context.allocator)
	if render_path_err != nil {
		viewer_error("Could not build the render shader path.")
		return false
	}
	defer delete(render_path)

	engine, engine_err := gr.engine_create(
		device,
		queue,
		surface_format,
		archive_path,
		cull_path,
		render_path,
		viewer_state.backend,
		8,
		false,
	)
	if engine_err != .None {
		viewer_error("The Odin render engine could not load this archive or initialize its pipelines.")
		return false
	}
	defer gr.engine_destroy(&engine)

	header := engine.archive.header
	viewer_state.archive_name = archive_path
	viewer_state.node_count = u64(header.node_count)
	viewer_state.edge_count = u64(header.intra_edge_count + header.cross_edge_count)
	viewer_state.brick_count = u64(header.brick_count)
	viewer_state.backend = engine.pool.tier
	viewer_state.ready = true

	cam, camera_err := gr.camera_fit_archive(header, width, height)
	if camera_err != .None {
		viewer_error("The archive has no valid camera bounds.")
		return false
	}
	viewer_state.center = {
		(header.world_min[0] + header.world_max[0]) * 0.5,
		(header.world_min[1] + header.world_max[1]) * 0.5,
		(header.world_min[2] + header.world_max[2]) * 0.5,
	}
	viewer_state.initial_center = viewer_state.center
	viewer_state.base_half_y = cam.viewport_params[1] / (2 * cam.viewport_params[2])
	viewer_state.half_depth = max((header.world_max[2] - header.world_min[2]) * 0.55, 1)
	viewer_state.zoom = 1
	viewer_state.world_per_pixel = 2 * viewer_state.base_half_y / f32(height)
	viewer_ui_refresh()

	depth_texture := create_depth_texture(device, width, height)
	if depth_texture == nil {
		viewer_error("Could not create the render canvas depth buffer.")
		return false
	}
	defer if depth_texture != nil do wgpu.TextureRelease(depth_texture)
	depth_view := wgpu.TextureCreateView(depth_texture)
	if depth_view == nil {
		viewer_error("Could not create the depth-buffer view.")
		return false
	}
	defer if depth_view != nil do wgpu.TextureViewRelease(depth_view)

	message: windows.MSG
	quit := false
	was_e_down := false
	was_r_down := false
	previous_width, previous_height := width, height
	for !quit {
		for windows.PeekMessageW(&message, nil, 0, 0, windows.PM_REMOVE) {
			if message.message == windows.WM_QUIT {
				quit = true
				break
			}
			_ = windows.TranslateMessage(&message)
			_ = windows.DispatchMessageW(&message)
		}
		if quit do break

		if windows.GetForegroundWindow() == parent {
			if key_down(windows.VK_ESCAPE) {
				_ = windows.DestroyWindow(parent)
				continue
			}
			e_down := key_down(cast(windows.INT)'E')
			if e_down && !was_e_down {
				viewer_state.show_edges = !viewer_state.show_edges
				viewer_ui_refresh()
			}
			was_e_down = e_down
			r_down := key_down(cast(windows.INT)'R')
			if r_down && !was_r_down {
				viewer_state.center = viewer_state.initial_center
				viewer_state.zoom = 1
				viewer_ui_refresh()
			}
			was_r_down = r_down
			pan := viewer_state.base_half_y * 0.018 / viewer_state.zoom
			if key_down(windows.VK_LEFT) || key_down(cast(windows.INT)'A') do viewer_state.center[0] -= pan
			if key_down(windows.VK_RIGHT) || key_down(cast(windows.INT)'D') do viewer_state.center[0] += pan
			if key_down(windows.VK_UP) || key_down(cast(windows.INT)'W') do viewer_state.center[1] += pan
			if key_down(windows.VK_DOWN) || key_down(cast(windows.INT)'S') do viewer_state.center[1] -= pan
			if key_down(windows.VK_ADD) || key_down(windows.VK_OEM_PLUS) do viewer_state.zoom = min(viewer_state.zoom * 1.02, 20)
			if key_down(windows.VK_SUBTRACT) || key_down(windows.VK_OEM_MINUS) do viewer_state.zoom = max(viewer_state.zoom / 1.02, 0.05)
		}
		if viewer_state.pending_pool {
			viewer_state.pending_pool = false
			if gr.engine_set_pool_tier(&engine, viewer_state.requested_pool) == .None {
				viewer_state.backend = engine.pool.tier
				viewer_ui_refresh()
			} else {
				viewer_error("That residency tier does not fit the current adapter limits.")
			}
		}

		client = {}
		if !windows.GetClientRect(canvas, &client) do continue
		width = u32(max(client.right-client.left, 0))
		height = u32(max(client.bottom-client.top, 0))
		if width == 0 || height == 0 || windows.IsIconic(parent) {
			windows.SwitchToThread()
			continue
		}
		if width != previous_width || height != previous_height {
			if gr.surface_resize(&surface, width, height) != .None {
				viewer_error("The WGPU canvas could not resize.")
				return false
			}
			if depth_view != nil do wgpu.TextureViewRelease(depth_view)
			if depth_texture != nil do wgpu.TextureRelease(depth_texture)
			depth_view = nil
			depth_texture = create_depth_texture(device, width, height)
			if depth_texture == nil {
				viewer_error("Could not resize the depth buffer.")
				return false
			}
			depth_view = wgpu.TextureCreateView(depth_texture)
			if depth_view == nil {
				viewer_error("Could not recreate the depth-buffer view.")
				return false
			}
			previous_width, previous_height = width, height
		}

		half_y := viewer_state.base_half_y / viewer_state.zoom
		viewer_state.world_per_pixel = 2 * half_y / f32(height)
		cam, camera_err = gr.camera_orthographic(
			viewer_state.center,
			half_y,
			viewer_state.half_depth,
			2 * viewer_state.half_depth * viewer_state.zoom,
			header.brick_count,
			width,
			height,
		)
		if camera_err != .None {
			viewer_error("The renderer camera became invalid.")
			return false
		}
		frame, frame_err := gr.surface_acquire_frame(&surface)
		if frame_err != .None {
			viewer_error("The WGPU canvas could not acquire a frame.")
			return false
		}
		encoder := wgpu.DeviceCreateCommandEncoder(device)
		if encoder == nil {
			_ = gr.surface_present_frame(&surface, &frame)
			viewer_error("The renderer could not create a command encoder.")
			return false
		}
		_, prepare_err := gr.engine_prepare_frame(&engine, encoder, cam, width, height, viewer_state.show_edges, 1, 32)
		if prepare_err != .None {
			wgpu.CommandEncoderRelease(encoder)
			_ = gr.surface_present_frame(&surface, &frame)
			viewer_error("The Odin render engine failed while preparing a frame.")
			return false
		}
		colors := [1]wgpu.RenderPassColorAttachment{{
			view = frame.view,
			depthSlice = wgpu.DEPTH_SLICE_UNDEFINED,
			loadOp = .Clear,
			storeOp = .Store,
			clearValue = {0.004, 0.008, 0.022, 1},
		}}
		depth_attachment := wgpu.RenderPassDepthStencilAttachment{
			view = depth_view,
			depthLoadOp = .Clear,
			depthStoreOp = .Store,
			depthClearValue = 1,
		}
		pass := wgpu.CommandEncoderBeginRenderPass(encoder, &wgpu.RenderPassDescriptor{
			label = "Odin Pass 3 Pharos canvas",
			colorAttachmentCount = 1,
			colorAttachments = raw_data(colors[:]),
			depthStencilAttachment = &depth_attachment,
		})
		if pass == nil {
			wgpu.CommandEncoderRelease(encoder)
			_ = gr.surface_present_frame(&surface, &frame)
			viewer_error("The renderer could not begin its canvas pass.")
			return false
		}
		render_err := gr.engine_render_in_pass(&engine, pass, viewer_state.show_edges)
		wgpu.RenderPassEncoderEnd(pass)
		wgpu.RenderPassEncoderRelease(pass)
		if render_err != .None {
			wgpu.CommandEncoderRelease(encoder)
			_ = gr.surface_present_frame(&surface, &frame)
			viewer_error("The Odin render engine failed while drawing.")
			return false
		}
		command := wgpu.CommandEncoderFinish(encoder)
		wgpu.CommandEncoderRelease(encoder)
		if command == nil {
			_ = gr.surface_present_frame(&surface, &frame)
			viewer_error("The renderer could not finish its command buffer.")
			return false
		}
		commands := [1]wgpu.CommandBuffer{command}
		wgpu.QueueSubmit(queue, commands[:])
		wgpu.CommandBufferRelease(command)
		if gr.surface_present_frame(&surface, &frame) != .None {
			viewer_error("The renderer could not present its frame.")
			return false
		}
		wgpu.InstanceProcessEvents(instance)
	}

	if gr.gpu_error_total(telemetry) > 0 {
		message_text := "The WebGPU device reported a renderer error."
		if telemetry.first_message_len > 0 do message_text = string(telemetry.first_message[:telemetry.first_message_len])
		viewer_error(message_text)
		return false
	}
	return true
}

key_down :: #force_inline proc(key: windows.INT) -> bool {
	return (cast(u16)windows.GetAsyncKeyState(key) & 0x8000) != 0
}

create_depth_texture :: proc(device: wgpu.Device, width, height: u32) -> wgpu.Texture {
	return wgpu.DeviceCreateTexture(device, &wgpu.TextureDescriptor{
		label = "Pharos Graph Studio depth",
		usage = {.RenderAttachment},
		dimension = ._2D,
		size = {width=width, height=height, depthOrArrayLayers=1},
		format = .Depth32Float,
		mipLevelCount = 1,
		sampleCount = 1,
	})
}

viewer_error :: proc(message: string) {
	text_storage: [1024]u16
	caption_storage: [64]u16
	text_wide := windows.utf8_to_wstring_buf(text_storage[:], message)
	caption := windows.utf8_to_wstring_buf(caption_storage[:], "Pharos Graph Studio")
	_ = windows.MessageBoxW(nil, text_wide, caption, windows.MB_OK | windows.MB_ICONERROR)
}

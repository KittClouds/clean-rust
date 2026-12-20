package graph_render_v2

import wgpu "vendor:wgpu"

Surface_Error :: enum u8 {
	None,
	Invalid_Handle,
	Create_Failed,
	Capabilities_Failed,
	Unsupported_Format,
	Invalid_Size,
	Acquire_Failed,
	Present_Failed,
}

Surface_Context :: struct {
	surface: wgpu.Surface,
	config:  wgpu.SurfaceConfiguration,
}

Surface_Frame :: struct {
	texture: wgpu.Texture,
	view:    wgpu.TextureView,
}

surface_create_from_hwnd :: proc(
	instance: wgpu.Instance,
	adapter: wgpu.Adapter,
	device: wgpu.Device,
	hinstance, hwnd: rawptr,
	width, height: u32,
) -> (ctx: Surface_Context, format: wgpu.TextureFormat, err: Surface_Error) {
	if instance == nil || adapter == nil || device == nil || hinstance == nil || hwnd == nil do return {}, .Undefined, .Invalid_Handle
	if width == 0 || height == 0 do return {}, .Undefined, .Invalid_Size
	surface := wgpu.InstanceCreateSurface(instance, &wgpu.SurfaceDescriptor{
		label = "graph-render-v2 HWND surface",
		nextInChain = &wgpu.SurfaceSourceWindowsHWND{
			chain = {sType=.SurfaceSourceWindowsHWND},
			hinstance = hinstance,
			hwnd = hwnd,
		},
	})
	if surface == nil do return {}, .Undefined, .Create_Failed
	capabilities, cap_status := wgpu.SurfaceGetCapabilities(surface, adapter)
	if cap_status != .Success {
		wgpu.SurfaceRelease(surface)
		return {}, .Undefined, .Capabilities_Failed
	}
	defer wgpu.SurfaceCapabilitiesFreeMembers(capabilities)
	chosen := wgpu.TextureFormat.Undefined
	for candidate in capabilities.formats[:int(capabilities.formatCount)] {
		if candidate == .RGBA8Unorm {
			chosen = candidate
			break
		}
	}
	if chosen == .Undefined && capabilities.formatCount > 0 do chosen = capabilities.formats[0]
	if chosen == .Undefined {
		wgpu.SurfaceRelease(surface)
		return {}, .Undefined, .Unsupported_Format
	}
	alpha_mode := wgpu.CompositeAlphaMode.Opaque
	if capabilities.alphaModeCount > 0 do alpha_mode = capabilities.alphaModes[0]
	present_mode := wgpu.PresentMode.Fifo
	for mode in capabilities.presentModes[:int(capabilities.presentModeCount)] {
		if mode == .Fifo {
			present_mode = mode
			break
		}
	}
	ctx.surface = surface
	ctx.config = wgpu.SurfaceConfiguration{
		device = device,
		format = chosen,
		usage = {.RenderAttachment},
		width = width,
		height = height,
		alphaMode = alpha_mode,
		presentMode = present_mode,
	}
	wgpu.SurfaceConfigure(surface, &ctx.config)
	return ctx, chosen, .None
}

surface_resize :: proc(ctx: ^Surface_Context, width, height: u32) -> Surface_Error {
	if ctx == nil || ctx.surface == nil do return .Invalid_Handle
	if width == 0 || height == 0 do return .Invalid_Size
	ctx.config.width = width
	ctx.config.height = height
	wgpu.SurfaceConfigure(ctx.surface, &ctx.config)
	return .None
}

surface_acquire_frame :: proc(ctx: ^Surface_Context) -> (frame: Surface_Frame, err: Surface_Error) {
	if ctx == nil || ctx.surface == nil do return {}, .Invalid_Handle
	current := wgpu.SurfaceGetCurrentTexture(ctx.surface)
	if current.status != .SuccessOptimal && current.status != .SuccessSuboptimal {
		return {}, .Acquire_Failed
	}
	view := wgpu.TextureCreateView(current.texture)
	if view == nil {
		wgpu.TextureRelease(current.texture)
		return {}, .Acquire_Failed
	}
	return Surface_Frame{texture=current.texture, view=view}, .None
}

surface_present_frame :: proc(ctx: ^Surface_Context, frame: ^Surface_Frame) -> Surface_Error {
	if ctx == nil || ctx.surface == nil || frame == nil || frame.texture == nil || frame.view == nil do return .Invalid_Handle
	status := wgpu.SurfacePresent(ctx.surface)
	wgpu.TextureViewRelease(frame.view)
	wgpu.TextureRelease(frame.texture)
	frame^ = {}
	if status != .Success do return .Present_Failed
	return .None
}

surface_destroy :: proc(ctx: ^Surface_Context) {
	if ctx == nil do return
	if ctx.surface != nil {
		wgpu.SurfaceUnconfigure(ctx.surface)
		wgpu.SurfaceRelease(ctx.surface)
	}
	ctx^ = {}
}

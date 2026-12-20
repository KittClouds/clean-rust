package graph_render_v2

V2_Camera_Uniform :: struct {
	view_proj:         [4][4]f32,
	eye_pos:           [4]f32,
	view_right:        [4]f32,
	view_up:           [4]f32,
	viewport_params:   [4]f32,
	frustum_planes:    [6][4]f32,
	highlight_pos_rad: [4]f32,
	selected_pos_rad:  [4]f32,
	lod_params:        [4]f32,
	mode_flags:        [4]u32,
}
#assert(size_of(V2_Camera_Uniform) == 288)

Camera_Error :: enum u8 {
	None,
	Invalid_Viewport,
	Invalid_Bounds,
	Invalid_View,
}

camera_fit_archive :: proc(header: Archive_Header, width, height: u32) -> (cam: V2_Camera_Uniform, err: Camera_Error) {
	if width == 0 || height == 0 do return {}, .Invalid_Viewport
	for axis in 0..<3 {
		if header.world_min[axis] >= header.world_max[axis] do return {}, .Invalid_Bounds
	}
	center := [3]f32{
		(header.world_min[0] + header.world_max[0]) * 0.5,
		(header.world_min[1] + header.world_max[1]) * 0.5,
		(header.world_min[2] + header.world_max[2]) * 0.5,
	}
	aspect := f32(width) / f32(height)
	half_y := max(
		(header.world_max[1] - header.world_min[1]) * 0.55,
		(header.world_max[0] - header.world_min[0]) * 0.55 / aspect,
	)
	half_depth := (header.world_max[2] - header.world_min[2]) * 0.55
	return camera_orthographic(center, half_y, half_depth, 2.0*half_depth, header.brick_count, width, height)
}

// A focus camera is useful for close micro-detail views. ortho_distance is the LOD
// distance supplied by the host view; it is intentionally separate from the clip depth.
camera_focus_archive :: proc(header: Archive_Header, center: [3]f32, half_y, half_depth, ortho_distance: f32, width, height: u32) -> (cam: V2_Camera_Uniform, err: Camera_Error) {
	if width == 0 || height == 0 do return {}, .Invalid_Viewport
	for axis in 0..<3 {
		if header.world_min[axis] >= header.world_max[axis] do return {}, .Invalid_Bounds
	}
	if half_y <= 0 || half_depth <= 0 || ortho_distance <= 0 do return {}, .Invalid_View
	return camera_orthographic(center, half_y, half_depth, ortho_distance, header.brick_count, width, height)
}

camera_orthographic :: proc(center: [3]f32, half_y, half_depth, ortho_distance: f32, brick_count, width, height: u32) -> (cam: V2_Camera_Uniform, err: Camera_Error) {
	if width == 0 || height == 0 do return {}, .Invalid_Viewport
	if half_y <= 0 || half_depth <= 0 || ortho_distance <= 0 do return {}, .Invalid_View
	aspect := f32(width) / f32(height)
	half_x := half_y * aspect
	near_x, far_x := center[0]-half_x, center[0]+half_x
	near_y, far_y := center[1]-half_y, center[1]+half_y
	near_z, far_z := center[2]-half_depth, center[2]+half_depth

	cam.view_proj[0][0] = 1.0 / half_x
	cam.view_proj[1][1] = 1.0 / half_y
	cam.view_proj[2][2] = 1.0 / half_depth
	cam.view_proj[3][0] = -center[0] / half_x
	cam.view_proj[3][1] = -center[1] / half_y
	cam.view_proj[3][2] = -center[2] / half_depth
	cam.view_proj[3][3] = 1
	cam.eye_pos = {center[0], center[1], center[2]+2.0*half_depth, 2.5*half_depth}
	cam.view_right = {1, 0, 0, 2.0*half_y/f32(height)}
	cam.view_up = {0, 1, 0, 1}
	cam.viewport_params = {f32(width), f32(height), f32(height)/(2.0*half_y), 8}
	cam.lod_params = {16, ortho_distance, 1, 0}
	cam.frustum_planes = {
		{1, 0, 0, -near_x},
		{-1, 0, 0, far_x},
		{0, 1, 0, -near_y},
		{0, -1, 0, far_y},
		{0, 0, 1, -near_z},
		{0, 0, -1, far_z},
	}
	cam.mode_flags = {0, 1, brick_count, 256}
	return cam, .None
}

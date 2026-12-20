package graph_render_v2

import "core:math"
import "core:testing"
import "core:mem"

Pool_Count_State :: struct {
	backing: mem.Allocator,
	allocs:  int,
	resizes: int,
	bytes:   int,
}

graph_pool_count_alloc :: proc(
	allocator_data: rawptr,
	mode: mem.Allocator_Mode,
	size, alignment: int,
	old_memory: rawptr,
	old_size: int,
	location := #caller_location,
) -> ([]byte, mem.Allocator_Error) {
	state := cast(^Pool_Count_State)allocator_data
	switch mode {
	case .Alloc, .Alloc_Non_Zeroed:
		state.allocs += 1
		state.bytes += size
	case .Resize, .Resize_Non_Zeroed:
		state.resizes += 1
		state.bytes += size
	case .Free, .Free_All, .Query_Features, .Query_Info:
	}
	return state.backing.procedure(state.backing.data, mode, size, alignment, old_memory, old_size, location)
}

@(test)
test_camera_uniform_fits_phxg2_bounds_and_frustum :: proc(t: ^testing.T) {
	header := Archive_Header{
		world_min = {-2000, -1000, -2000},
		world_max = {2000, 1000, 2000},
		brick_count = 24_415,
	}
	cam, err := camera_fit_archive(header, 1920, 1080)
	testing.expect_value(t, err, Camera_Error.None)
	testing.expect_value(t, size_of(cam), 288)
	testing.expect_value(t, cam.mode_flags[2], u32(24_415))
	testing.expect(t, cam.view_proj[0][0] > 0 && cam.view_proj[1][1] > 0, "orthographic projection has positive scale")
	testing.expect(t, cam.frustum_planes[0][3] > 0 && cam.frustum_planes[1][3] > 0, "horizontal planes contain world origin")
	_, err = camera_fit_archive(header, 1920, 0)
	testing.expect_value(t, err, Camera_Error.Invalid_Viewport)
}

@(test)
test_brick_selector_returns_nearest_visible_candidates :: proc(t: ^testing.T) {
	header := Archive_Header{
		world_min = {-2000, -1000, -2000},
		world_max = {2000, 1000, 2000},
		brick_count = 4,
	}
	cam, camera_err := camera_focus_archive(header, {0,0,0}, 100, 100, 1, 1920, 1080)
	testing.expect_value(t, camera_err, Camera_Error.None)
	bricks: [4]Brick_Meta
	positions := [4][3]f32{{0,0,0}, {10,0,0}, {-10,0,0}, {1000,0,0}}
	for i in 0..<len(bricks) {
		p := positions[i]
		bricks[i] = Brick_Meta{
			aabb_min = {p[0]-1, p[1]-1, p[2]-1},
			aabb_max = {p[0]+1, p[1]+1, p[2]+1},
			centroid = p,
			proxy_radius = 14,
			node_count = 4096,
		}
	}
	selector: Brick_Selector
	testing.expect(t, brick_selector_init(&selector, 2), "selector allocates its fixed heap once")
	defer brick_selector_destroy(&selector)
	count := brick_selector_select(&selector, bricks[:], cam)
	testing.expect_value(t, count, 2)
	testing.expect_value(t, selector.items[0].brick_id, u32(0))
	testing.expect_value(t, selector.items[1].brick_id, u32(1))
}

@(test)
test_vram_tiers_and_streaming_budget :: proc(t: ^testing.T) {
	testing.expect_value(t, vram_pool_capacity(.Compact_48MiB), 512)
	testing.expect_value(t, vram_pool_capacity(.Standard_96MiB), 1024)
	testing.expect_value(t, vram_pool_capacity(.Ultra_192MiB), 2048)

	path := "C:/orraea-odin-target/graph-render-v2/phxg2-pool-test.phxg2"
	gen_err := generate_phxg2_streamed(path, 8193, 25, 5)
	testing.expect_value(t, gen_err, Generate_Error.None)
	if gen_err != .None do return
	archive, open_err := archive_open(path)
	testing.expect_value(t, open_err, Archive_Error.None)
	if open_err != .None do return
	defer archive_close(&archive)

	cam, cam_err := camera_fit_archive(archive.header, 1920, 1080)
	testing.expect_value(t, cam_err, Camera_Error.None)
	first_meta := archive.bricks[0]
	cam.eye_pos = {first_meta.centroid[0], first_meta.centroid[1], first_meta.centroid[2]+50, 100}
	cam.viewport_params[2] = 100
	cam.viewport_params[3] = 0
	cam.lod_params[1] = 50
	cam.view_up[3] = 0
	cam.frustum_planes = {
		{1, 0, 0, -(first_meta.aabb_min[0]-1)},
		{-1, 0, 0, first_meta.aabb_max[0]+1},
		{0, 1, 0, -(first_meta.aabb_min[1]-1)},
		{0, -1, 0, first_meta.aabb_max[1]+1},
		{0, 0, 1, -(first_meta.aabb_min[2]-1)},
		{0, 0, -1, first_meta.aabb_max[2]+1},
	}
	pool: Brick_Residency_Pool
	testing.expect(t, pool_init(&pool, len(archive.bricks), .Compact_48MiB), "fixed tier pool initializes its metadata and staging once")
	defer pool_destroy(&pool)

	first := pool_stream_for_camera(&pool, &archive, cam, 1, 1)
	testing.expect(t, first.uploaded_bricks <= 1, "per-frame upload budget is enforced")
	testing.expect(t, first.pending_stream_bricks <= first.selected_bricks, "unloaded selected bricks remain pending")
	second := pool_stream_for_camera(&pool, &archive, cam, 2, 256)
	testing.expect_value(t, second.pending_stream_bricks, u32(0))
	third := pool_stream_for_camera(&pool, &archive, cam, 3, 256)
	testing.expect_value(t, third.uploaded_bricks, u32(0))
	testing.expect(t, third.selected_bricks > 0, "test view selects archive bricks")
	for brick_id in pool.selector.items[:int(third.selected_bricks)] {
		testing.expect(t, pool.brick_to_slot[brick_id.brick_id] != NOT_RESIDENT, "selected brick is resident after stream convergence")
	}
	count_state := Pool_Count_State{backing=context.allocator}
	count_allocator := mem.Allocator{procedure=graph_pool_count_alloc, data=&count_state}
	previous_allocator := context.allocator
	context.allocator = count_allocator
	for frame in 4..<14 {
		_ = pool_stream_for_camera(&pool, &archive, cam, u64(frame), 256)
	}
	context.allocator = previous_allocator
	testing.expectf(t, count_state.allocs == 0 && count_state.resizes == 0 && count_state.bytes == 0,
		"steady stream path allocates nothing: alloc=%d resize=%d bytes=%d",
		count_state.allocs, count_state.resizes, count_state.bytes)
	pool_clear_dirty(&pool)
	testing.expect_value(t, pool.dirty_slot_count, 0)
}

@(test)
test_phxg2_wire_sizes_and_indirect_offsets :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Archive_Header), 144)
	testing.expect_value(t, size_of(Brick_Meta), 64)
	testing.expect_value(t, size_of(Node_Hot), 16)
	testing.expect_value(t, size_of(Edge_Hot), 8)
	testing.expect_value(t, size_of(Cross_Edge_Hot), 32)
	testing.expect_value(t, size_of(Indirect_Counters), 64)

	// The three draw commands occupy 0, 16, and 32, as in v2_cull_bricks.wgsl.
	counters := Indirect_Counters{
		macro_vertex_count = 4,
		micro_node_vertex_count = 4,
		micro_edge_vertex_count = 2,
		culled_bricks = 9,
	}
	bytes: [64]u8
	mem.copy(&bytes[0], &counters, size_of(counters))
	testing.expect_value(t, u32(bytes[0]) | u32(bytes[1]) << 8 | u32(bytes[2]) << 16 | u32(bytes[3]) << 24, u32(4))
	testing.expect_value(t, u32(bytes[16]) | u32(bytes[17]) << 8 | u32(bytes[18]) << 16 | u32(bytes[19]) << 24, u32(4))
	testing.expect_value(t, u32(bytes[32]) | u32(bytes[33]) << 8 | u32(bytes[34]) << 16 | u32(bytes[35]) << 24, u32(2))
}

@(test)
test_phxg2_layout_uses_legacy_64_byte_sections :: proc(t: ^testing.T) {
	h := Archive_Header{
		magic = ARCHIVE_MAGIC,
		version = ARCHIVE_VERSION,
		nodes_per_brick = NODES_PER_BRICK,
		node_count = 1,
		brick_count = 1,
		bricks_offset = 192,
		nodes_offset = 256,
		intra_edges_offset = 320,
		cross_edges_offset = 320,
	}
	layout, err := phxg2_layout(h, 320)
	testing.expect_value(t, err, Archive_Error.None)
	testing.expect_value(t, layout.bricks_bytes, 64)
	testing.expect_value(t, layout.nodes_bytes, 16)
	testing.expect_value(t, layout.file_minimum, 320)

	_, err = phxg2_layout(h, 319)
	testing.expect_value(t, err, Archive_Error.Out_Of_Range)

	h.bricks_offset = 256
	_, err = phxg2_layout(h, 384)
	testing.expect_value(t, err, Archive_Error.Bad_Layout)
}

@(test)
test_phxg2_rejects_overflow_and_section_overlap :: proc(t: ^testing.T) {
	h := Archive_Header{
		magic = ARCHIVE_MAGIC,
		version = ARCHIVE_VERSION,
		nodes_per_brick = NODES_PER_BRICK,
		node_count = 1,
		brick_count = 1,
		bricks_offset = 192,
		nodes_offset = 256,
		intra_edges_offset = 320,
		cross_edges_offset = 320,
	}
	h.node_count = 0xFFFF_FFFF_FFFF_FFFF
	_, err := phxg2_layout(h, 0xFFFF_FFFF_FFFF_FFFF)
	testing.expect_value(t, err, Archive_Error.Bad_Layout)

	h.node_count = 1
	h.intra_edges_offset = 256
	_, err = phxg2_layout(h, 384)
	testing.expect_value(t, err, Archive_Error.Bad_Layout)
}

@(test)
test_phxg2_brick_bounds_and_radius_decode :: proc(t: ^testing.T) {
	h := Archive_Header{node_count = 4096, intra_edge_count = 4096}
	b := Brick_Meta{
		aabb_min = {-1, -2, -3},
		aabb_max = {1, 2, 3},
		node_count = 4096,
		edge_count = 4096,
	}
	n := Node_Hot{qx = 0, qy = 32768, qz = 65535, qrad = 32768}
	p := dequantize_position(b, n)
	testing.expect(t, abs(p[0] + 1) < 1e-6, "low quantized coordinate maps to AABB minimum")
	testing.expect(t, abs(p[1]) < 1e-4, "middle coordinate maps near center")
	testing.expect(t, abs(p[2] - 3) < 1e-6, "high quantized coordinate maps to AABB maximum")
	testing.expect(t, abs(dequantize_radius(0) - 0.08) < 1e-6, "radius floor matches shader")
	testing.expect(t, abs(dequantize_radius(65535) - 6.08) < 1e-5, "radius ceiling matches shader")
	testing.expect(t, validate_brick(b, h), "maximum brick counts remain valid")
	b.edge_count += 1
	testing.expect(t, !validate_brick(b, h), "over-cap brick is rejected before upload")
}

@(test)
test_100m_archive_edge_allocation_has_no_cap_overflow :: proc(t: ^testing.T) {
	full_bricks := u64(100_000_000 / NODES_PER_BRICK)
	tail_nodes := u64(100_000_000 % NODES_PER_BRICK)
	brick_count := full_bricks + 1
	testing.expect_value(t, brick_count, 24_415)
	testing.expect_value(t, tail_nodes, 256)

	base_edges := u64(99_500_000 / full_bricks)
	extra_bricks := u64(99_500_000 % full_bricks)
	testing.expect_value(t, base_edges, 4075)
	testing.expect_value(t, extra_bricks, 12_950)
	testing.expect(t, base_edges+1 <= EDGES_PER_BRICK_CAP, "distributed intra edges stay below brick capacity")
	testing.expect_value(t, base_edges*full_bricks+extra_bricks, 99_500_000)
	testing.expect_value(t, 99_500_000+500_000, 100_000_000)
}

@(test)
test_streamed_generator_roundtrips_through_positional_reader :: proc(t: ^testing.T) {
	path := "C:/orraea-odin-target/graph-render-v2/phxg2-roundtrip.phxg2"
	gen_err := generate_phxg2_streamed(path, 8193, 25, 5)
	testing.expect_value(t, gen_err, Generate_Error.None)
	if gen_err != .None do return

	archive, open_err := archive_open(path)
	testing.expect_value(t, open_err, Archive_Error.None)
	if open_err != .None do return
	defer archive_close(&archive)

	testing.expect_value(t, archive.header.node_count, u64(8193))
	testing.expect_value(t, archive.header.intra_edge_count, u64(20))
	testing.expect_value(t, archive.header.cross_edge_count, u64(5))
	testing.expect_value(t, archive.header.brick_count, u32(3))
	testing.expect_value(t, archive.bricks[0].edge_count, u32(10))
	testing.expect_value(t, archive.bricks[1].edge_count, u32(10))
	testing.expect_value(t, archive.bricks[2].node_count, u32(1))
	testing.expect_value(t, archive.bricks[2].edge_count, u32(0))

	nodes: [NODES_PER_BRICK]Node_Hot
	count, read_err := archive_read_brick_nodes(&archive, 2, nodes[:])
	testing.expect_value(t, read_err, Archive_Error.None)
	testing.expect_value(t, count, 1)

	cross: [8]Cross_Edge_Hot
	cross_count, cross_err := archive_read_cross_edges(&archive, cross[:])
	testing.expect_value(t, cross_err, Archive_Error.None)
	testing.expect_value(t, cross_count, 5)

	bvh := &archive.bvh
	testing.expect(t, bvh.cluster_count > 0, "archive_open builds the compact picker index")
	scratch: Ray_Pick_Scratch
	_, first_node_err := archive_read_brick_nodes(&archive, 0, scratch.nodes[:])
	testing.expect_value(t, first_node_err, Archive_Error.None)
	node := scratch.nodes[0]
	position := dequantize_position(archive.bricks[0], node)
	origin := [3]f32{position[0], position[1], position[2]+100}
	direction := [3]f32{0, 0, -1}
	linear_hit, linear_found, linear_pick_err := ray_pick_nodes_linear(&archive, origin, direction, &scratch)
	bvh_hit, bvh_found, bvh_pick_err := ray_pick_nodes_bvh(bvh, &archive, origin, direction, &scratch)
	testing.expect_value(t, linear_pick_err, Ray_Pick_Error.None)
	testing.expect_value(t, bvh_pick_err, Ray_Pick_Error.None)
	testing.expect_value(t, bvh_found, linear_found)
	testing.expect(t, linear_found, "ray through an exact node center returns a semantic node hit")
	if linear_found && bvh_found {
		testing.expect_value(t, bvh_hit.node_id, linear_hit.node_id)
		testing.expect_value(t, bvh_hit.position, linear_hit.position)
		testing.expect_value(t, bvh_hit.radius, linear_hit.radius)
		testing.expect_value(t, bvh_hit.distance, linear_hit.distance)
	}
}

@(test)
test_two_level_bvh_matches_linear_brick_picker :: proc(t: ^testing.T) {
	bricks: [256]Brick_Meta
	for i in 0..<len(bricks) {
		x := f32(i%8)*40 - 140
		y := f32((i/8)%8)*40 - 140
		z := f32(i/64)*40 - 60
		bricks[i] = Brick_Meta{
			aabb_min = {x-5, y-5, z-5},
			aabb_max = {x+5, y+5, z+5},
			centroid = {x, y, z},
			node_count = 1,
			flags = u32(i%4),
		}
	}
	bvh, ok := spatial_bvh_build(bricks[:], {-100,-100,-100}, {100,100,100})
	testing.expect(t, ok, "BVH build succeeds")
	testing.expect_value(t, bvh.cluster_count, u32(SPATIAL_CLUSTER_CAP))
	testing.expect(t, size_of(bvh) < 8*1024, "two-level BVH stays below 8 KiB")
	defer spatial_bvh_destroy(&bvh)

	for ray_idx in 0..<500 {
		target := ray_idx % len(bricks)
		origin := [3]f32{
			bricks[target].centroid[0],
			bricks[target].centroid[1],
			bricks[target].centroid[2] + 20,
		}
		direction := [3]f32{0, 0, -1}
		if ray_idx % 11 == 0 {
			origin[0] = 500
			direction = {1, 0, 0}
		}
		linear_id, linear_t, linear_hit := ray_pick_brick_linear(bricks[:], origin, direction)
		bvh_id, bvh_t, bvh_hit := ray_pick_brick_bvh(&bvh, bricks[:], origin, direction)
		testing.expect_value(t, bvh_hit, linear_hit)
		if linear_hit {
			testing.expect_value(t, bvh_id, linear_id)
			testing.expect_value(t, bvh_t, linear_t)
		}
	}

	fallback_bricks := bricks
	for i in 0..<len(fallback_bricks) {
		fallback_bricks[i].flags = u32((i*i + 3*i) % 17)
	}
	fallback, fallback_ok := spatial_bvh_build(fallback_bricks[:], {-200,-200,-100}, {200,200,100})
	testing.expect(t, fallback_ok, "non-regular metadata uses bounded contiguous-range fallback")
	testing.expect_value(t, fallback.cluster_count, u32(SPATIAL_CLUSTER_CAP))
	defer spatial_bvh_destroy(&fallback)
	for ray_idx in 0..<64 {
		target := ray_idx % len(fallback_bricks)
		origin := [3]f32{fallback_bricks[target].centroid[0], fallback_bricks[target].centroid[1], fallback_bricks[target].centroid[2]+20}
		direction := [3]f32{0,0,-1}
		if ray_idx%11 == 0 { origin[0] = 500; direction = {1,0,0} }
		linear_id, linear_t, linear_hit := ray_pick_brick_linear(fallback_bricks[:], origin, direction)
		bvh_id, bvh_t, bvh_hit := ray_pick_brick_bvh(&fallback, fallback_bricks[:], origin, direction)
		testing.expect_value(t, bvh_hit, linear_hit)
		if linear_hit { testing.expect_value(t, bvh_id, linear_id); testing.expect_value(t, bvh_t, linear_t) }
	}
}

@(test)
test_pass3_simd_picker_matches_scalar_reference :: proc(t: ^testing.T) {
	path := "C:/orraea-odin-target/graph-render-v2/phxg2-pass3-picker.phxg2"
	gen_err := generate_phxg2_streamed(path, 3*NODES_PER_BRICK+77, 64, 9)
	testing.expect_value(t, gen_err, Generate_Error.None)
	if gen_err != .None do return
	archive, open_err := archive_open(path)
	testing.expect_value(t, open_err, Archive_Error.None)
	if open_err != .None do return
	defer archive_close(&archive)
	scratch := new(Ray_Pick_Scratch)
	defer free(scratch)
	audit: Ray_Prefilter_Audit
	hits := 0
	for mode in 0..<2 {
		if mode == 1 do testing.expect(t, archive_map_nodes(&archive), "node section maps read-only")
		for ray_idx in 0..<240 {
			brick := u32(ray_idx % len(archive.bricks))
			count, read_err := archive_read_brick_nodes(&archive, brick, scratch.nodes[:])
			testing.expect_value(t, read_err, Archive_Error.None)
			if read_err != .None || count == 0 do return
			meta := archive.bricks[brick]
			node := scratch.nodes[(ray_idx*131) % count]
			center := dequantize_position(meta, node)
			radius := dequantize_radius(node.qrad)
			origin := [3]f32{center[0] + f32(ray_idx%7)*90 - 270, center[1] + 400, center[2] - f32(ray_idx%5)*60}
			target := center
			// Every third ray grazes the sphere: aimed at a point offset by the radius.
			if ray_idx % 3 == 1 do target[0] += radius
			if ray_idx % 3 == 2 do target[0] += radius * 1.0000005
			direction := [3]f32{target[0]-origin[0], target[1]-origin[1], target[2]-origin[2]}
			if ray_idx % 4 == 0 {
				norm := math.sqrt(direction[0]*direction[0] + direction[1]*direction[1] + direction[2]*direction[2])
				direction = {direction[0]/norm, direction[1]/norm, direction[2]/norm}
			}
			for b in 0..<len(archive.bricks) {
				n, _ := archive_read_brick_nodes(&archive, u32(b), scratch.nodes[:])
				ray_prefilter_audit_brick(archive.bricks[b], scratch.nodes[:n], origin, direction, &audit)
			}
			linear, linear_found, linear_err := ray_pick_nodes_linear(&archive, origin, direction, scratch)
			fast, fast_found, fast_err := ray_pick_nodes_bvh(&archive.bvh, &archive, origin, direction, scratch)
			testing.expect_value(t, linear_err, Ray_Pick_Error.None)
			testing.expect_value(t, fast_err, Ray_Pick_Error.None)
			testing.expect_value(t, fast_found, linear_found)
			if linear_found && fast_found {
				hits += 1
				testing.expect_value(t, fast.node_id, linear.node_id)
				testing.expect_value(t, fast.position, linear.position)
				testing.expect_value(t, fast.radius, linear.radius)
				testing.expect_value(t, fast.distance, linear.distance)
			}
		}
	}
	testing.expect(t, hits > 300, "most pass-3 rays hit a node")
	testing.expect_value(t, audit.missed_accepts, u64(0))
	testing.expect(t, audit.scalar_accepts > 0, "audit saw scalar accepts")
}

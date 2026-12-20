package graph_render_v2

import "core:math"
import "base:intrinsics"
import "core:simd"

SPATIAL_CLUSTER_CAP :: 128

Spatial_Cluster :: struct {
	aabb_min: [3]f32,
	aabb_max: [3]f32,
	first:    u32,
	stride:   u32,
	count:    u32,
	flags:    u32,
}

Spatial_BVH :: struct {
	clusters:     [SPATIAL_CLUSTER_CAP]Spatial_Cluster,
	cluster_count: u32,
}

#assert(size_of(Spatial_BVH) <= 8*1024)

spatial_bvh_build :: proc(bricks: []Brick_Meta, world_min, world_max: [3]f32) -> (bvh: Spatial_BVH, ok: bool) {
	if len(bricks) == 0 do return {}, false
	_ = world_min
	_ = world_max
	regular_groups := true
	for brick, brick_id in bricks {
		cluster_idx := -1
		for i in 0..<int(bvh.cluster_count) {
			if bvh.clusters[i].flags == brick.flags { cluster_idx = i; break }
		}
		if cluster_idx < 0 {
			if bvh.cluster_count >= SPATIAL_CLUSTER_CAP { regular_groups = false; break }
			cluster_idx = int(bvh.cluster_count)
			cluster := &bvh.clusters[cluster_idx]
			cluster.aabb_min = brick.aabb_min
			cluster.aabb_max = brick.aabb_max
			cluster.first = u32(brick_id)
			cluster.stride = 0
			cluster.count = 1
			cluster.flags = brick.flags
			bvh.cluster_count += 1
			continue
		}

		cluster := &bvh.clusters[cluster_idx]
		next_rank := cluster.count
		if next_rank == 1 {
			cluster.stride = u32(brick_id) - cluster.first
		} else if u32(brick_id) != cluster.first + next_rank*cluster.stride {
			regular_groups = false
		}
		cluster.count += 1
		for axis in 0..<3 {
			cluster.aabb_min[axis] = min(cluster.aabb_min[axis], brick.aabb_min[axis])
			cluster.aabb_max[axis] = max(cluster.aabb_max[axis], brick.aabb_max[axis])
		}
	}

	if regular_groups {
		for cluster_idx in 0..<int(bvh.cluster_count) {
			cluster := &bvh.clusters[cluster_idx]
			if cluster.count == 1 do cluster.stride = 1
		}
		group_count := int(bvh.cluster_count)
		segments_per_group := max(1, SPATIAL_CLUSTER_CAP/group_count)
		expanded: [SPATIAL_CLUSTER_CAP]Spatial_Cluster
		expanded_count := 0
		for group_idx in 0..<group_count {
			group := bvh.clusters[group_idx]
			segments := min(segments_per_group, int(group.count))
			for segment in 0..<segments {
				rank_first := int(group.count)*segment/segments
				rank_end := int(group.count)*(segment+1)/segments
				cluster := &expanded[expanded_count]
				cluster.first = group.first + u32(rank_first)*group.stride
				cluster.stride = group.stride
				cluster.count = u32(rank_end-rank_first)
				cluster.flags = group.flags
				cluster.aabb_min = {1e30, 1e30, 1e30}
				cluster.aabb_max = {-1e30, -1e30, -1e30}
				for rank in rank_first..<rank_end {
					brick := bricks[group.first + u32(rank)*group.stride]
					for axis in 0..<3 {
						cluster.aabb_min[axis] = min(cluster.aabb_min[axis], brick.aabb_min[axis])
						cluster.aabb_max[axis] = max(cluster.aabb_max[axis], brick.aabb_max[axis])
					}
				}
				expanded_count += 1
			}
		}
		bvh.clusters = expanded
		bvh.cluster_count = u32(expanded_count)
		return bvh, true
	}

	// Generic fallback keeps the same 5 KiB structure for archives whose flags
	// do not describe regular interleaved clusters. Each cluster is a contiguous
	// brick range; broad bounds may reduce pruning, but never lose candidates.
	bvh = {}
	base := len(bricks) / SPATIAL_CLUSTER_CAP
	extra := len(bricks) % SPATIAL_CLUSTER_CAP
	first := 0
	for cluster_idx in 0..<SPATIAL_CLUSTER_CAP {
		count := base
		if cluster_idx < extra do count += 1
		if count == 0 do break
		cluster := &bvh.clusters[cluster_idx]
		cluster.first = u32(first)
		cluster.stride = 1
		cluster.count = u32(count)
		cluster.aabb_min = {1e30, 1e30, 1e30}
		cluster.aabb_max = {-1e30, -1e30, -1e30}
		for brick in bricks[first:first+count] {
			for axis in 0..<3 {
				cluster.aabb_min[axis] = min(cluster.aabb_min[axis], brick.aabb_min[axis])
				cluster.aabb_max[axis] = max(cluster.aabb_max[axis], brick.aabb_max[axis])
			}
		}
		first += count
		bvh.cluster_count += 1
	}
	return bvh, true
}

spatial_bvh_destroy :: proc(bvh: ^Spatial_BVH) {
	if bvh == nil do return
	bvh^ = {}
}

ray_aabb_distance :: #force_inline proc "contextless" (origin, direction, lo, hi: [3]f32) -> (t_near: f32, hit: bool) {
	t_min: f32 = 0
	t_max: f32 = 1e30
	for axis in 0..<3 {
		if abs(direction[axis]) < 1e-20 {
			if origin[axis] < lo[axis] || origin[axis] > hi[axis] do return 0, false
			continue
		}
		inv := 1.0 / direction[axis]
		a := (lo[axis] - origin[axis]) * inv
		b := (hi[axis] - origin[axis]) * inv
		if a > b {
			tmp := a
			a = b
			b = tmp
		}
		t_min = max(t_min, a)
		t_max = min(t_max, b)
		if t_max < t_min do return 0, false
	}
	return t_min, t_max >= 0
}

ray_node_aabb_distance :: #force_inline proc "contextless" (origin, direction, lo, hi: [3]f32) -> (t_near: f32, hit: bool) {
	// qrad is decoded to at most 6.08 world units. Expand the broad phase so
	// ordering/pruning remains valid even when a sphere extends past its brick box.
	margin := f32(6.08)
	expanded_min := [3]f32{lo[0]-margin, lo[1]-margin, lo[2]-margin}
	expanded_max := [3]f32{hi[0]+margin, hi[1]+margin, hi[2]+margin}
	return ray_aabb_distance(origin, direction, expanded_min, expanded_max)
}

ray_pick_brick_linear :: proc(bricks: []Brick_Meta, origin, direction: [3]f32) -> (brick_id: u32, distance: f32, hit: bool) {
	distance = 1e30
	brick_id = NOT_RESIDENT
	for brick, i in bricks {
		t, ok := ray_aabb_distance(origin, direction, brick.aabb_min, brick.aabb_max)
		if ok && (t < distance || (t == distance && u32(i) < brick_id)) {
			brick_id = u32(i)
			distance = t
			hit = true
		}
	}
	return
}

ray_pick_brick_bvh :: proc(bvh: ^Spatial_BVH, bricks: []Brick_Meta, origin, direction: [3]f32) -> (brick_id: u32, distance: f32, hit: bool) {
	distance = 1e30
	brick_id = NOT_RESIDENT
	if bvh == nil do return
	for cluster in bvh.clusters[:bvh.cluster_count] {
		if cluster.count == 0 do continue
		cluster_t, cluster_hit := ray_aabb_distance(origin, direction, cluster.aabb_min, cluster.aabb_max)
		if !cluster_hit || cluster_t > distance do continue
		for rank in 0..<cluster.count {
			idx := cluster.first + rank*cluster.stride
			brick := bricks[idx]
			t, ok := ray_aabb_distance(origin, direction, brick.aabb_min, brick.aabb_max)
			if ok && (t < distance || (t == distance && idx < brick_id)) {
				brick_id = idx
				distance = t
				hit = true
			}
		}
	}
	return
}

Ray_Pick_Hit :: struct {
	node_id:  u64,
	brick_id: u32,
	position: [3]f32,
	radius:   f32,
	distance: f32,
}

Ray_Pick_Error :: enum u8 {
	None,
	Invalid_Input,
	Archive_Read,
}

MAX_RAY_CLUSTER_BRICKS :: 256

Ray_Brick_Candidate :: struct {
	brick_id: u32,
	near:     f32,
}

Ray_Cluster_Candidate :: struct {
	cluster_idx: u32,
	near:        f32,
}

Ray_Pick_Scratch :: struct {
	nodes:             [NODES_PER_BRICK]Node_Hot,
	brick_candidates: [MAX_RAY_CLUSTER_BRICKS]Ray_Brick_Candidate,
	// Diagnostic: bricks whose nodes were read since the caller last reset it.
	bricks_read:      u32,
	prefilter_passes: u32,
	clusters_visited: u32,
	brick_aabb_tests: u32,
}

ray_sphere_distance_with_a :: #force_inline proc "contextless" (origin, direction, center: [3]f32, direction_a, radius: f32) -> (distance: f32, hit: bool) {
	ox, oy, oz := origin[0]-center[0], origin[1]-center[1], origin[2]-center[2]
	if direction_a <= 1e-20 do return 0, false
	half_b := ox*direction[0] + oy*direction[1] + oz*direction[2]
	c := ox*ox + oy*oy + oz*oz - radius*radius
	disc := half_b*half_b - direction_a*c
	if disc < 0 do return 0, false
	root := math.sqrt(disc)
	t := (-half_b-root)/direction_a
	if t < 0 do t = (-half_b+root)/direction_a
	return t, t >= 0
}

ray_test_brick_nodes :: proc(
	archive: ^Graph_Archive,
	brick_id: u32,
	origin, direction: [3]f32,
	direction_a: f32,
	scratch: ^Ray_Pick_Scratch,
	best: ^Ray_Pick_Hit,
	found: ^bool,
) -> Ray_Pick_Error {
	if archive == nil || scratch == nil || best == nil || found == nil || brick_id >= u32(len(archive.bricks)) do return .Invalid_Input
	count, err := archive_read_brick_nodes(archive, brick_id, scratch.nodes[:])
	if err != .None || count != int(archive.bricks[brick_id].node_count) do return .Archive_Read
	scratch.bricks_read += 1
	return ray_test_brick_nodes_preloaded(archive, brick_id, origin, direction, direction_a, scratch, best, found)
}

// Tests the nodes already in scratch.nodes for brick_id (no archive read).
ray_test_brick_nodes_preloaded :: proc(
	archive: ^Graph_Archive,
	brick_id: u32,
	origin, direction: [3]f32,
	direction_a: f32,
	scratch: ^Ray_Pick_Scratch,
	best: ^Ray_Pick_Hit,
	found: ^bool,
) -> Ray_Pick_Error {
	if archive == nil || scratch == nil || best == nil || found == nil || brick_id >= u32(len(archive.bricks)) do return .Invalid_Input
	meta := archive.bricks[brick_id]
	count := int(meta.node_count)
	for local in 0..<count {
		ray_test_one_node(meta, brick_id, scratch.nodes[local], local, origin, direction, direction_a, best, found)
	}
	return .None
}

// Exact scalar node test shared by the reference path and the SIMD prefilter.
ray_test_one_node :: #force_inline proc "contextless" (
	meta: Brick_Meta,
	brick_id: u32,
	node: Node_Hot,
	local: int,
	origin, direction: [3]f32,
	direction_a: f32,
	best: ^Ray_Pick_Hit,
	found: ^bool,
) {
	position := dequantize_position(meta, node)
	radius := dequantize_radius(node.qrad)
	t, hit := ray_sphere_distance_with_a(origin, direction, position, direction_a, radius)
	global_id := u64(meta.node_offset) + u64(local)
	if hit && (!found^ || t < best.distance || (t == best.distance && global_id < best.node_id)) {
		best^ = Ray_Pick_Hit{node_id=global_id, brick_id=brick_id, position=position, radius=radius, distance=t}
		found^ = true
	}
}

RAY_SIMD_LANES :: 8
Ray_F32x8 :: #simd[RAY_SIMD_LANES]f32

// Pass 3 node test. An 8-lane prefilter loads eight 16-byte nodes as one
// vector, shuffles out the quantized fields and evaluates the discriminant with
// the same operation sequence as dequantize_position, dequantize_radius and
// ray_sphere_distance_with_a (plain IEEE f32 multiply/add, no fused ops), so in
// the absence of contraction each lane's value equals the scalar one bit for bit.
// A safety band of RAY_PREFILTER_ULPS unit roundoffs of the operand magnitude is
// added anyway, which makes the accepted set a superset of the scalar hits even
// if a compiler fused some lanes. Only accepted lanes run ray_test_one_node,
// which decides the hit, its distance and its tie-break as the reference does.
RAY_PREFILTER_ULPS :: f32(8.0 / 16777216.0) // 8 * 2^-24

Ray_U16x64 :: #simd[64]u16
Ray_U32x8  :: #simd[8]u32

Ray_Lane_Fields :: struct {
	qx, qy, qz, qr: Ray_F32x8,
}

ray_load_lane_fields :: #force_inline proc "contextless" (nodes: []Node_Hot, base: int) -> Ray_Lane_Fields {
	raw := intrinsics.unaligned_load(cast(^Ray_U16x64)&nodes[base])
	return {
		qx = cast(Ray_F32x8)cast(Ray_U32x8)simd.shuffle(raw, raw, 0, 8, 16, 24, 32, 40, 48, 56),
		qy = cast(Ray_F32x8)cast(Ray_U32x8)simd.shuffle(raw, raw, 1, 9, 17, 25, 33, 41, 49, 57),
		qz = cast(Ray_F32x8)cast(Ray_U32x8)simd.shuffle(raw, raw, 2, 10, 18, 26, 34, 42, 50, 58),
		qr = cast(Ray_F32x8)cast(Ray_U32x8)simd.shuffle(raw, raw, 3, 11, 19, 27, 35, 43, 51, 59),
	}
}

// Returns the lanes whose discriminant may be >= 0 (prefilter mask), and the
// unpadded discriminant itself for audits.
ray_prefilter_lanes :: #force_inline proc "contextless" (
	f: Ray_Lane_Fields,
	min_x, min_y, min_z, ext_x, ext_y, ext_z, org_x, org_y, org_z, dir_x, dir_y, dir_z, a: Ray_F32x8,
) -> (maybe: bit_set[0..<8], disc: Ray_F32x8) {
	inv := Ray_F32x8(1.0 / 65535.0)
	px := min_x + ext_x * (f.qx * inv)
	py := min_y + ext_y * (f.qy * inv)
	pz := min_z + ext_z * (f.qz * inv)
	radius := f.qr * Ray_F32x8(6.0 / 65535.0) + Ray_F32x8(0.08)
	ox, oy, oz := org_x - px, org_y - py, org_z - pz
	half_b := ox*dir_x + oy*dir_y + oz*dir_z
	c := ox*ox + oy*oy + oz*oz - radius*radius
	hb2 := half_b*half_b
	ac := a*c
	disc = hb2 - ac
	band := (hb2 + simd.abs(ac)) * Ray_F32x8(RAY_PREFILTER_ULPS)
	maybe = simd.extract_msbs(simd.lanes_ge(disc + band, Ray_F32x8(0)))
	return
}

ray_test_brick_nodes_simd :: proc(
	archive: ^Graph_Archive,
	brick_id: u32,
	nodes: []Node_Hot,
	origin, direction: [3]f32,
	direction_a: f32,
	best: ^Ray_Pick_Hit,
	found: ^bool,
) -> (prefilter_passes: u32, err: Ray_Pick_Error) {
	if archive == nil || best == nil || found == nil || brick_id >= u32(len(archive.bricks)) do return 0, .Invalid_Input
	if direction_a <= 1e-20 do return 0, .None
	meta := archive.bricks[brick_id]
	count := int(meta.node_count)
	if len(nodes) < count do return 0, .Invalid_Input
	min_x, min_y, min_z := Ray_F32x8(meta.aabb_min[0]), Ray_F32x8(meta.aabb_min[1]), Ray_F32x8(meta.aabb_min[2])
	ext_x := Ray_F32x8(meta.aabb_max[0] - meta.aabb_min[0])
	ext_y := Ray_F32x8(meta.aabb_max[1] - meta.aabb_min[1])
	ext_z := Ray_F32x8(meta.aabb_max[2] - meta.aabb_min[2])
	org_x, org_y, org_z := Ray_F32x8(origin[0]), Ray_F32x8(origin[1]), Ray_F32x8(origin[2])
	dir_x, dir_y, dir_z := Ray_F32x8(direction[0]), Ray_F32x8(direction[1]), Ray_F32x8(direction[2])
	a := Ray_F32x8(direction_a)
	full := count - count % RAY_SIMD_LANES
	base := 0
	for ; base < full; base += RAY_SIMD_LANES {
		maybe, _ := ray_prefilter_lanes(ray_load_lane_fields(nodes, base), min_x, min_y, min_z, ext_x, ext_y, ext_z, org_x, org_y, org_z, dir_x, dir_y, dir_z, a)
		if maybe == {} do continue
		for lane in maybe {
			prefilter_passes += 1
			local := base + lane
			ray_test_one_node(meta, brick_id, nodes[local], local, origin, direction, direction_a, best, found)
		}
	}
	// Tail (fewer than eight nodes): exact scalar path.
	for local in base..<count {
		prefilter_passes += 1
		ray_test_one_node(meta, brick_id, nodes[local], local, origin, direction, direction_a, best, found)
	}
	return prefilter_passes, .None
}

// Audit: for every full 8-lane block, checks that each node the scalar path
// accepts (disc >= 0) is in the prefilter mask, and counts lanes whose SIMD and
// scalar discriminants differ bitwise. Used by tests and the bench receipt.
Ray_Prefilter_Audit :: struct {
	lanes:            u64,
	scalar_accepts:   u64,
	missed_accepts:   u64,
	bitwise_mismatch: u64,
}

ray_prefilter_audit_brick :: proc(meta: Brick_Meta, nodes: []Node_Hot, origin, direction: [3]f32, audit: ^Ray_Prefilter_Audit) {
	count := int(meta.node_count)
	if len(nodes) < count || audit == nil do return
	direction_a := direction[0]*direction[0] + direction[1]*direction[1] + direction[2]*direction[2]
	min_x, min_y, min_z := Ray_F32x8(meta.aabb_min[0]), Ray_F32x8(meta.aabb_min[1]), Ray_F32x8(meta.aabb_min[2])
	ext_x := Ray_F32x8(meta.aabb_max[0] - meta.aabb_min[0])
	ext_y := Ray_F32x8(meta.aabb_max[1] - meta.aabb_min[1])
	ext_z := Ray_F32x8(meta.aabb_max[2] - meta.aabb_min[2])
	org_x, org_y, org_z := Ray_F32x8(origin[0]), Ray_F32x8(origin[1]), Ray_F32x8(origin[2])
	dir_x, dir_y, dir_z := Ray_F32x8(direction[0]), Ray_F32x8(direction[1]), Ray_F32x8(direction[2])
	a := Ray_F32x8(direction_a)
	for base := 0; base + RAY_SIMD_LANES <= count; base += RAY_SIMD_LANES {
		maybe, disc := ray_prefilter_lanes(ray_load_lane_fields(nodes, base), min_x, min_y, min_z, ext_x, ext_y, ext_z, org_x, org_y, org_z, dir_x, dir_y, dir_z, a)
		lanes := simd.to_array(disc)
		for lane in 0..<RAY_SIMD_LANES {
			node := nodes[base+lane]
			position := dequantize_position(meta, node)
			radius := dequantize_radius(node.qrad)
			ox, oy, oz := origin[0]-position[0], origin[1]-position[1], origin[2]-position[2]
			half_b := ox*direction[0] + oy*direction[1] + oz*direction[2]
			c := ox*ox + oy*oy + oz*oz - radius*radius
			scalar_disc := half_b*half_b - direction_a*c
			audit.lanes += 1
			if transmute(u32)scalar_disc != transmute(u32)lanes[lane] do audit.bitwise_mismatch += 1
			if scalar_disc >= 0 {
				audit.scalar_accepts += 1
				if lane not_in maybe do audit.missed_accepts += 1
			}
		}
	}
}

ray_pick_nodes_linear :: proc(
	archive: ^Graph_Archive,
	origin, direction: [3]f32,
	scratch: ^Ray_Pick_Scratch,
) -> (best: Ray_Pick_Hit, hit: bool, err: Ray_Pick_Error) {
	if archive == nil || scratch == nil do return {}, false, .Invalid_Input
	best.distance = 1e30
	direction_a := direction[0]*direction[0] + direction[1]*direction[1] + direction[2]*direction[2]
	for meta, brick_id in archive.bricks {
		near, intersects := ray_node_aabb_distance(origin, direction, meta.aabb_min, meta.aabb_max)
		if !intersects || near > best.distance do continue
		if ray_test_brick_nodes(archive, u32(brick_id), origin, direction, direction_a, scratch, &best, &hit) != .None {
			return {}, false, .Archive_Read
		}
	}
	return best, hit, .None
}

// Gets one brick's nodes (mapped view when present, else a read) and runs the
// SIMD-prefiltered exact test.
ray_test_brick_nodes_fast :: proc(
	archive: ^Graph_Archive,
	brick_id: u32,
	origin, direction: [3]f32,
	direction_a: f32,
	scratch: ^Ray_Pick_Scratch,
	best: ^Ray_Pick_Hit,
	found: ^bool,
) -> Ray_Pick_Error {
	if archive == nil || scratch == nil || best == nil || found == nil || brick_id >= u32(len(archive.bricks)) do return .Invalid_Input
	meta := archive.bricks[brick_id]
	nodes: []Node_Hot
	if len(archive.mapped_nodes) > 0 {
		first := int(meta.node_offset)
		last := first + int(meta.node_count)
		if last > len(archive.mapped_nodes) do return .Archive_Read
		nodes = archive.mapped_nodes[first:last]
	} else {
		count, err := archive_read_brick_nodes(archive, brick_id, scratch.nodes[:])
		if err != .None || count != int(meta.node_count) do return .Archive_Read
		nodes = scratch.nodes[:count]
	}
	scratch.bricks_read += 1
	passes, test_err := ray_test_brick_nodes_simd(archive, brick_id, nodes, origin, direction, direction_a, best, found)
	scratch.prefilter_passes += passes
	return test_err
}

ray_pick_nodes_bvh :: proc(
	bvh: ^Spatial_BVH,
	archive: ^Graph_Archive,
	origin, direction: [3]f32,
	scratch: ^Ray_Pick_Scratch,
) -> (best: Ray_Pick_Hit, hit: bool, err: Ray_Pick_Error) {
	if bvh == nil || archive == nil || scratch == nil do return {}, false, .Invalid_Input
	best.distance = 1e30
	direction_a := direction[0]*direction[0] + direction[1]*direction[1] + direction[2]*direction[2]
	cluster_candidates: [SPATIAL_CLUSTER_CAP]Ray_Cluster_Candidate
	cluster_candidate_count := 0
	for cluster_idx in 0..<int(bvh.cluster_count) {
		cluster := bvh.clusters[cluster_idx]
		if cluster.count == 0 do continue
		near, intersects := ray_node_aabb_distance(origin, direction, cluster.aabb_min, cluster.aabb_max)
		if !intersects do continue
		at := cluster_candidate_count
		for at > 0 && near < cluster_candidates[at-1].near {
			cluster_candidates[at] = cluster_candidates[at-1]
			at -= 1
		}
		cluster_candidates[at] = Ray_Cluster_Candidate{cluster_idx=u32(cluster_idx), near=near}
		cluster_candidate_count += 1
	}

	for ordered_cluster in cluster_candidates[:cluster_candidate_count] {
		if hit && ordered_cluster.near > best.distance do break
		cluster := bvh.clusters[ordered_cluster.cluster_idx]
		scratch.clusters_visited += 1
		scratch.brick_aabb_tests += cluster.count
		candidate_count := 0
		if cluster.count > MAX_RAY_CLUSTER_BRICKS {
			for rank in 0..<cluster.count {
				brick_id := cluster.first + rank*cluster.stride
				meta := archive.bricks[brick_id]
				brick_near, brick_hit := ray_node_aabb_distance(origin, direction, meta.aabb_min, meta.aabb_max)
				if !brick_hit || (hit && brick_near > best.distance) do continue
				if ray_test_brick_nodes_fast(archive, brick_id, origin, direction, direction_a, scratch, &best, &hit) != .None { return {}, false, .Archive_Read }
			}
			continue
		}

		for rank in 0..<cluster.count {
			brick_id := cluster.first + rank*cluster.stride
			meta := archive.bricks[brick_id]
			brick_near, brick_hit := ray_node_aabb_distance(origin, direction, meta.aabb_min, meta.aabb_max)
			if !brick_hit do continue
			at := candidate_count
			for at > 0 && brick_near < scratch.brick_candidates[at-1].near {
				scratch.brick_candidates[at] = scratch.brick_candidates[at-1]
				at -= 1
			}
			scratch.brick_candidates[at] = Ray_Brick_Candidate{brick_id=brick_id, near=brick_near}
			candidate_count += 1
		}
		for candidate in scratch.brick_candidates[:candidate_count] {
			if hit && candidate.near > best.distance do break
			if ray_test_brick_nodes_fast(archive, candidate.brick_id, origin, direction, direction_a, scratch, &best, &hit) != .None { return {}, false, .Archive_Read }
		}
	}
	return best, hit, .None
}

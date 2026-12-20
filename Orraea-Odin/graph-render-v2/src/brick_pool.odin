package graph_render_v2

import "core:math"
import "core:time"

Brick_Candidate :: struct {
	brick_id: u32,
	distance: f32,
}

Brick_Selector :: struct {
	items: []Brick_Candidate,
}

brick_selector_init :: proc(selector: ^Brick_Selector, capacity: int, allocator := context.allocator) -> bool {
	if selector == nil || capacity <= 0 do return false
	selector.items = make([]Brick_Candidate, capacity, allocator)
	return true
}

brick_selector_destroy :: proc(selector: ^Brick_Selector) {
	if selector == nil do return
	if len(selector.items) > 0 do delete(selector.items)
	selector^ = {}
}

brick_candidate_worse :: #force_inline proc "contextless" (a, b: Brick_Candidate) -> bool {
	return a.distance > b.distance || (a.distance == b.distance && a.brick_id > b.brick_id)
}

brick_candidate_better :: #force_inline proc "contextless" (a, b: Brick_Candidate) -> bool {
	return a.distance < b.distance || (a.distance == b.distance && a.brick_id < b.brick_id)
}

brick_in_camera_frustum :: #force_inline proc "contextless" (brick: Brick_Meta, cam: V2_Camera_Uniform) -> bool {
	for plane in cam.frustum_planes {
		px := brick.aabb_max[0] if plane[0] >= 0 else brick.aabb_min[0]
	py := brick.aabb_max[1] if plane[1] >= 0 else brick.aabb_min[1]
		pz := brick.aabb_max[2] if plane[2] >= 0 else brick.aabb_min[2]
		if plane[0]*px + plane[1]*py + plane[2]*pz + plane[3] < 0 do return false
	}
	return true
}

brick_selector_select :: proc(selector: ^Brick_Selector, bricks: []Brick_Meta, cam: V2_Camera_Uniform) -> int {
	if selector == nil || len(selector.items) == 0 do return 0
	capacity := len(selector.items)
	count := 0
	max_dist := max(cam.eye_pos[3], 0)
	for brick, brick_id in bricks {
		if !brick_in_camera_frustum(brick, cam) do continue
		dx := brick.centroid[0] - cam.eye_pos[0]
		dy := brick.centroid[1] - cam.eye_pos[1]
		dz := brick.centroid[2] - cam.eye_pos[2]
		distance := math.sqrt(dx*dx + dy*dy + dz*dz)
		if distance > max_dist do continue
		effective_distance := distance
		if cam.view_up[3] > 0.5 do effective_distance = max(cam.lod_params[1], 0.25)
		projected_px := (brick.proxy_radius / effective_distance) * cam.viewport_params[2]
		if projected_px < cam.viewport_params[3] do continue
		candidate := Brick_Candidate{brick_id=u32(brick_id), distance=distance}

		if count < capacity {
			selector.items[count] = candidate
			at := count
			count += 1
			for at > 0 {
				parent := (at-1)/2
				if !brick_candidate_worse(selector.items[at], selector.items[parent]) do break
				tmp := selector.items[at]
				selector.items[at] = selector.items[parent]
				selector.items[parent] = tmp
				at = parent
			}
			continue
		}
		if !brick_candidate_better(candidate, selector.items[0]) do continue
		selector.items[0] = candidate
		at := 0
		for {
			left := at*2+1
			if left >= count do break
			right := left+1
			worst := left
			if right < count && brick_candidate_worse(selector.items[right], selector.items[left]) do worst = right
			if !brick_candidate_worse(selector.items[worst], selector.items[at]) do break
			tmp := selector.items[at]
			selector.items[at] = selector.items[worst]
			selector.items[worst] = tmp
			at = worst
		}
	}

	// Sort only the bounded output for deterministic near-to-far uploads.
	for i in 1..<count {
		value := selector.items[i]
		j := i
		for j > 0 && brick_candidate_better(value, selector.items[j-1]) {
			selector.items[j] = selector.items[j-1]
			j -= 1
		}
		selector.items[j] = value
	}
	return count
}

Vram_Pool_Tier :: enum u8 {
	Compact_48MiB,
	Standard_96MiB,
	Ultra_192MiB,
}

vram_pool_capacity :: #force_inline proc "contextless" (tier: Vram_Pool_Tier) -> int {
	switch tier {
	case .Compact_48MiB:  return 512
	case .Standard_96MiB: return 1024
	case .Ultra_192MiB:   return 2048
	}
	return 0
}

Pool_Upload_Callback :: #type proc(slot, brick_id: u32, staging: []u8, node_bytes, edge_bytes: u32, userdata: rawptr) -> bool

Pool_Stream_Telemetry :: struct {
	selected_bricks:       u32,
	uploaded_bricks:       u32,
	evicted_bricks:        u32,
	pending_stream_bricks: u32,
	nvme_read_ms:          f64,
	queue_write_ms:        f64,
}

Brick_Residency_Pool :: struct {
	tier:             Vram_Pool_Tier,
	capacity:         int,
	selector:         Brick_Selector,
	brick_to_slot:    []u32,
	slot_to_brick:    []u32,
	last_used_frame:  []u64,
	staging:          []u8,
	dirty_slots:      [512]u32,
	dirty_slot_count: int,
	dirty_bricks:     [512]u32,
	dirty_brick_count: int,
}

pool_init :: proc(pool: ^Brick_Residency_Pool, brick_count: int, tier: Vram_Pool_Tier, allocator := context.allocator) -> bool {
	if pool == nil || brick_count <= 0 do return false
	pool^ = {}
	capacity := vram_pool_capacity(tier)
	if capacity == 0 do return false
	pool.tier = tier
	pool.capacity = capacity
	pool.selector.items = make([]Brick_Candidate, min(256, capacity), allocator)
	pool.brick_to_slot = make([]u32, brick_count, allocator)
	pool.slot_to_brick = make([]u32, capacity, allocator)
	pool.last_used_frame = make([]u64, capacity, allocator)
	pool.staging = make([]u8, 96*1024, allocator)
	if len(pool.brick_to_slot) != brick_count || len(pool.slot_to_brick) != capacity || len(pool.last_used_frame) != capacity || len(pool.staging) != 96*1024 {
		pool_destroy(pool)
		return false
	}
	for i in 0..<len(pool.brick_to_slot) { pool.brick_to_slot[i] = NOT_RESIDENT }
	for i in 0..<len(pool.slot_to_brick) { pool.slot_to_brick[i] = NOT_RESIDENT }
	return true
}

pool_destroy :: proc(pool: ^Brick_Residency_Pool) {
	if pool == nil do return
	if len(pool.selector.items) > 0 do delete(pool.selector.items)
	if len(pool.brick_to_slot) > 0 do delete(pool.brick_to_slot)
	if len(pool.slot_to_brick) > 0 do delete(pool.slot_to_brick)
	if len(pool.last_used_frame) > 0 do delete(pool.last_used_frame)
	if len(pool.staging) > 0 do delete(pool.staging)
	pool^ = {}
}

pool_mark_dirty_brick :: #force_inline proc(pool: ^Brick_Residency_Pool, brick_id: u32) {
	for i in 0..<pool.dirty_brick_count {
		if pool.dirty_bricks[i] == brick_id do return
	}
	if pool.dirty_brick_count < len(pool.dirty_bricks) {
		pool.dirty_bricks[pool.dirty_brick_count] = brick_id
		pool.dirty_brick_count += 1
	}
}

pool_stream_for_camera :: proc(
	pool: ^Brick_Residency_Pool,
	archive: ^Graph_Archive,
	cam: V2_Camera_Uniform,
	frame: u64,
	max_uploads_per_frame: u32,
	upload: Pool_Upload_Callback = nil,
	userdata: rawptr = nil,
) -> Pool_Stream_Telemetry {
	telemetry: Pool_Stream_Telemetry
	if pool == nil || archive == nil || pool.capacity == 0 || len(pool.brick_to_slot) != len(archive.bricks) do return telemetry
	selected := brick_selector_select(&pool.selector, archive.bricks, cam)
	telemetry.selected_bricks = u32(selected)
	for i in 0..<selected {
		brick_id := pool.selector.items[i].brick_id
		slot := pool.brick_to_slot[brick_id]
		if slot != NOT_RESIDENT {
			pool.last_used_frame[slot] = frame
			continue
		}
		if telemetry.uploaded_bricks >= max_uploads_per_frame {
			telemetry.pending_stream_bricks += 1
			continue
		}
		read_start := time.now()
		node_ptr := cast(^[NODES_PER_BRICK]Node_Hot)raw_data(pool.staging[:NODES_PER_BRICK*NODE_HOT_BYTES])
		edge_ptr := cast(^[EDGES_PER_BRICK_CAP]Edge_Hot)raw_data(pool.staging[NODES_PER_BRICK*NODE_HOT_BYTES:])
		node_count, node_err := archive_read_brick_nodes(archive, brick_id, node_ptr[:])
		edge_count, edge_err := archive_read_brick_edges(archive, brick_id, edge_ptr[:])
		telemetry.nvme_read_ms += time.duration_milliseconds(time.since(read_start))
		if node_err != .None || edge_err != .None || node_count != int(archive.bricks[brick_id].node_count) || edge_count != int(archive.bricks[brick_id].edge_count) {
			telemetry.pending_stream_bricks += 1
			continue
		}
		slot = NOT_RESIDENT
		for candidate_slot in 0..<pool.capacity {
			if pool.slot_to_brick[candidate_slot] == NOT_RESIDENT {
				slot = u32(candidate_slot)
				break
			}
		}
		if slot == NOT_RESIDENT {
			oldest_frame := u64(0xFFFF_FFFF_FFFF_FFFF)
			oldest_slot := 0
			for candidate_slot in 0..<pool.capacity {
				if pool.last_used_frame[candidate_slot] < oldest_frame {
					oldest_frame = pool.last_used_frame[candidate_slot]
					oldest_slot = candidate_slot
				}
			}
			slot = u32(oldest_slot)
		}
		upload_start := time.now()
		if upload != nil && !upload(slot, brick_id, pool.staging, u32(node_count*NODE_HOT_BYTES), u32(edge_count*EDGE_HOT_BYTES), userdata) {
			telemetry.queue_write_ms += time.duration_milliseconds(time.since(upload_start))
			telemetry.pending_stream_bricks += 1
			continue
		}
		telemetry.queue_write_ms += time.duration_milliseconds(time.since(upload_start))
		old_brick := pool.slot_to_brick[slot]
		if old_brick != NOT_RESIDENT {
			pool.brick_to_slot[old_brick] = NOT_RESIDENT
			pool_mark_dirty_brick(pool, old_brick)
			telemetry.evicted_bricks += 1
		}
		pool.slot_to_brick[slot] = brick_id
		pool.brick_to_slot[brick_id] = slot
		pool.last_used_frame[slot] = frame
		if pool.dirty_slot_count < len(pool.dirty_slots) {
			pool.dirty_slots[pool.dirty_slot_count] = slot
			pool.dirty_slot_count += 1
		}
		pool_mark_dirty_brick(pool, brick_id)
		telemetry.uploaded_bricks += 1
	}
	return telemetry
}

pool_clear_dirty :: #force_inline proc(pool: ^Brick_Residency_Pool) {
	if pool == nil do return
	pool.dirty_slot_count = 0
	pool.dirty_brick_count = 0
}

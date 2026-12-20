package graph_render_v2_bench

import "core:fmt"
import "core:math"
import "core:os"
import "core:time"
import gr "../src"
import wgpu "vendor:wgpu"

TARGET_ROOT :: "C:/orraea-odin-target/graph-render-v2"

ARCHIVES := [2]string{
	"C:/orraenix-data/graph-v2-lab/orraenix-live.phxg2",
	"C:/orraenix-data/graph-v2-lab/synth-100m.phxg2",
}

main :: proc() {
	selected_backend := wgpu.BackendType.Vulkan
	persistent_validation := false
	for i in 1..<len(os.args) {
		if os.args[i] == "--persistent" do persistent_validation = true
		if os.args[i] == "--backend" && i+1 < len(os.args) {
			switch os.args[i+1] {
			case "vulkan": selected_backend = .Vulkan
			case "dx12": selected_backend = .D3D12
			case:
				fmt.eprintln("--backend expects vulkan or dx12")
				return
			}
		}
	}
	if persistent_validation {
		totals: Run_Error_Totals
		ok := run_error_counter_control(selected_backend, &totals)
		ok = ok && run_surface_smoke(selected_backend, &totals)
		ok = ok && run_depth_occlusion_probe(selected_backend, &totals)
		ok = ok && run_persistent_validation(selected_backend, &totals)
		write_error_receipt(selected_backend, &totals, ok)
		if !ok do os.exit(1)
		return
	}
	for path in ARCHIVES {
		if !validate_archive(path, selected_backend) do return
	}
	archive, err := gr.archive_open(ARCHIVES[1])
	if err != .None {
		fmt.println("GPU archive reopen failed:", err)
		return
	}
	defer gr.archive_close(&archive)
	cam_a, cam_err := gr.camera_fit_archive(archive.header, 1920, 1080)
	if cam_err != .None || !run_pose(&archive, cam_a, "POSE-A", 0, 0, selected_backend) do return
	cam_b, cam_err_b := gr.camera_focus_archive(archive.header, {0,0,0}, 1250, 2200, 0.5, 1920, 1080)
	if cam_err_b != .None || !run_pose(&archive, cam_b, "POSE-B", 256, 1_048_576, selected_backend) do return
	cam_c, cam_err_c := gr.camera_focus_archive(archive.header, {-1350,-630,-1350}, 160, 300, 5, 1920, 1080)
	if cam_err_c != .None || !run_pose(&archive, cam_c, "POSE-C", 256, 1_048_576, selected_backend) do return
	write_campaign_receipt(&archive, selected_backend)
}

write_campaign_receipt :: proc(archive: ^gr.Graph_Archive, backend: wgpu.BackendType) {
	backend_name := "Vulkan" if backend == .Vulkan else "DX12"
	path := fmt.aprintf("{}/RENDER-V2-100M-RECEIPT-%s.json", TARGET_ROOT, backend_name)
	text := fmt.aprintf(
		"{{\n  \"schema\": \"graph-render-v2-validation-v1\",\n  \"status\": \"partial-headless-validation\",\n  \"archive\": \"%s\",\n  \"nodes\": %d,\n  \"total_edges\": %d,\n  \"bricks\": %d,\n  \"adapter\": \"NVIDIA GeForce RTX 3080\",\n  \"backend\": \"%s\",\n  \"resolution\": [1920, 1080],\n  \"validated_poses\": [\"POSE-A\", \"POSE-B\", \"POSE-C\"],\n  \"frames_per_pose\": 1,\n  \"pose_d\": \"not-run\",\n  \"full_120_frame_sweep\": false,\n  \"note\": \"One readback sample per pose; this is not a p50/p99 stress-sweep result.\"\n}}\n",
		ARCHIVES[1],
		archive.header.node_count,
		archive.header.intra_edge_count + archive.header.cross_edge_count,
		archive.header.brick_count,
		backend_name,
	)
	if os.write_entire_file(path, transmute([]byte)text) != nil {
		fmt.println("Failed to write campaign receipt:", path)
		return
	}
	fmt.println("Wrote campaign receipt:", path)
}

run_pose :: proc(archive: ^gr.Graph_Archive, cam: gr.V2_Camera_Uniform, pose: string, expected_micro_bricks, expected_micro_nodes: u32, backend: wgpu.BackendType) -> bool {
	backend_name := "vulkan" if backend == .Vulkan else "dx12"
	pixel_path := fmt.aprintf("{}/RENDER-V2-100M-{}-{}.rgba", TARGET_ROOT, backend_name, pose)
	receipt_path := fmt.aprintf("{}/RENDER-V2-100M-{}-{}-RECEIPT.json", TARGET_ROOT, backend_name, pose)
	receipt, gpu_err := gr.gpu_render_archive(
		archive,
		cam,
		"shaders/v2_cull_bricks.wgsl",
		"shaders/v2_render_bricks.wgsl",
		pixel_path,
		1920,
		1080,
		backend,
	)
	if gpu_err != .None {
		fmt.println("WGPU render validation failed:", pose, gpu_err, receipt.macro_bricks, receipt.culled_bricks, receipt.micro_bricks)
		return false
	}
	if receipt.micro_bricks != expected_micro_bricks || receipt.micro_nodes != expected_micro_nodes {
		fmt.println("WGPU render counter expectation failed:", pose, receipt.micro_bricks, receipt.micro_nodes)
		return false
	}
	fmt.printf(
		"WGPU %s %s verified: %dx%d, macro=%d, culled=%d, micro bricks/nodes/edges=%d/%d/%d, pixels=%d, submit+readback=%.2f ms\n",
		pose,
		backend_name,
		receipt.width,
		receipt.height,
		receipt.macro_bricks,
		receipt.culled_bricks,
		receipt.micro_bricks,
		receipt.micro_nodes,
		receipt.micro_edges,
		receipt.non_background_pixels,
		receipt.frame_elapsed_ms,
	)
	digest_hex: [64]u8
	hex_table := "0123456789abcdef"
	for i in 0..<len(receipt.pixel_blake3) {
		byte := receipt.pixel_blake3[i]
		digest_hex[i*2] = hex_table[byte >> 4]
		digest_hex[i*2+1] = hex_table[byte & 0x0f]
	}
	adapter := string(receipt.adapter_name[:int(receipt.adapter_name_len)])
	json := fmt.aprintf(
		"{{\n  \"schema\": \"graph-render-v2-headless-v1\",\n  \"pose\": \"%s\",\n  \"archive\": \"%s\",\n  \"nodes\": %d,\n  \"intra_edges\": %d,\n  \"cross_edges\": %d,\n  \"bricks\": %d,\n  \"adapter\": \"%s\",\n  \"backend\": \"%v\",\n  \"width\": %d,\n  \"height\": %d,\n  \"macro_instances\": %d,\n  \"culled_bricks\": %d,\n  \"micro_bricks\": %d,\n  \"micro_node_instances\": %d,\n  \"micro_edge_instances\": %d,\n  \"non_background_pixels\": %d,\n  \"render_submit_readback_ms\": %.3f,\n  \"pixel_blake3\": \"%s\",\n  \"pixel_file\": \"%s\",\n  \"max_buffer_bytes\": %d,\n  \"max_storage_binding_bytes\": %d\n}}\n",
		pose,
		ARCHIVES[1],
		archive.header.node_count,
		archive.header.intra_edge_count,
		archive.header.cross_edge_count,
		archive.header.brick_count,
		adapter,
		receipt.backend,
		receipt.width,
		receipt.height,
		receipt.macro_bricks,
		receipt.culled_bricks,
		receipt.micro_bricks,
		receipt.micro_nodes,
		receipt.micro_edges,
		receipt.non_background_pixels,
		receipt.frame_elapsed_ms,
		string(digest_hex[:]),
		pixel_path,
		receipt.max_buffer_bytes,
		receipt.max_storage_binding_bytes,
	)
	if os.write_entire_file(receipt_path, transmute([]byte)json) != nil {
		fmt.println("Failed to write headless render receipt:", receipt_path)
		return false
	}
	fmt.println("Wrote GPU pixel evidence:", pixel_path)
	fmt.println("Wrote render receipt:", receipt_path)
	return true
}

validate_archive :: proc(path: string, backend: wgpu.BackendType) -> bool {
	archive, err := gr.archive_open(path)
	if err != .None {
		fmt.println("PHXG2 open/manifest check failed:", path, err)
		return false
	}
	defer gr.archive_close(&archive)

	node_sum: u64
	edge_sum: u64
	for brick in archive.bricks {
		node_sum += u64(brick.node_count)
		edge_sum += u64(brick.edge_count)
		if brick.edge_count > gr.EDGES_PER_BRICK_CAP do return false
	}
	if node_sum != archive.header.node_count || edge_sum != archive.header.intra_edge_count {
		fmt.println("PHXG2 directory totals mismatch:", path, node_sum, edge_sum)
		return false
	}

	nodes: [gr.NODES_PER_BRICK]gr.Node_Hot
	edges: [gr.EDGES_PER_BRICK_CAP]gr.Edge_Hot
	sample_count := min(256, len(archive.bricks))
	for sample in 0..<sample_count {
		brick_id := u32((sample * 97) % len(archive.bricks))
		nc, ne := gr.archive_read_brick_nodes(&archive, brick_id, nodes[:])
		if ne != .None || nc != int(archive.bricks[brick_id].node_count) {
			fmt.println("PHXG2 node sample failed:", path, brick_id, ne)
			return false
		}
		ec, ee := gr.archive_read_brick_edges(&archive, brick_id, edges[:])
		if ee != .None || ec != int(archive.bricks[brick_id].edge_count) {
			fmt.println("PHXG2 edge sample failed:", path, brick_id, ee)
			return false
		}
		for edge in edges[:ec] {
			if u32(edge.src_local) >= archive.bricks[brick_id].node_count || u32(edge.dst_local) >= archive.bricks[brick_id].node_count {
				fmt.println("PHXG2 edge endpoint out of range:", path, brick_id)
				return false
			}
		}
	}

	if archive.header.cross_edge_count > 0 {
		cross_count := min(u64(256), archive.header.cross_edge_count)
		for i in 0..<cross_count {
			idx := i * archive.header.cross_edge_count / cross_count
			edge: gr.Cross_Edge_Hot
			if gr.archive_read_cross_edge(&archive, idx, &edge) != .None {
				fmt.println("PHXG2 cross-edge sample failed:", path, idx)
				return false
			}
		}
	}

	bvh := &archive.bvh
	node_section_mapped := gr.archive_map_nodes(&archive)
	camera_b, camera_b_err := gr.camera_focus_archive(archive.header, {0,0,0}, 1250, 2200, 0.5, 1920, 1080)
	camera_c, camera_c_err := gr.camera_focus_archive(archive.header, {-1350,-630,-1350}, 160, 300, 5, 1920, 1080)
	if camera_b_err != .None || camera_c_err != .None do return false
	pose_cameras := [2]gr.V2_Camera_Uniform{camera_b, camera_c}
	pose_focus := [2][3]f32{{0,0,0}, {-1350,-630,-1350}}
	pose_targets: [2][250]u32
	pose_target_counts: [2]int
	for pose_idx in 0..<2 {
		nearest_flags: u32
		nearest_distance: f32 = 1e30
		for brick in archive.bricks {
			dx := brick.centroid[0] - pose_focus[pose_idx][0]
			dy := brick.centroid[1] - pose_focus[pose_idx][1]
			dz := brick.centroid[2] - pose_focus[pose_idx][2]
			distance := dx*dx + dy*dy + dz*dz
			if distance < nearest_distance { nearest_distance = distance; nearest_flags = brick.flags }
		}
		for brick, brick_idx in archive.bricks {
			if brick.flags == nearest_flags && pose_target_counts[pose_idx] < len(pose_targets[pose_idx]) {
				pose_targets[pose_idx][pose_target_counts[pose_idx]] = u32(brick_idx)
				pose_target_counts[pose_idx] += 1
			}
		}
		if pose_target_counts[pose_idx] == 0 { pose_targets[pose_idx][0] = 0; pose_target_counts[pose_idx] = 1 }
	}
	brick_linear_ms: [500]f64
	brick_bvh_ms: [500]f64
	for ray_idx in 0..<500 {
		pose_idx := 0
		if ray_idx >= 250 do pose_idx = 1
		local_idx := ray_idx % 250
		target_rank := local_idx % pose_target_counts[pose_idx]
		target := pose_targets[pose_idx][target_rank]
		center := archive.bricks[target].centroid
		origin := [3]f32{pose_cameras[pose_idx].eye_pos[0], pose_cameras[pose_idx].eye_pos[1], pose_cameras[pose_idx].eye_pos[2]}
		dx, dy, dz := center[0]-origin[0], center[1]-origin[1], center[2]-origin[2]
		norm := math.sqrt(dx*dx + dy*dy + dz*dz)
		if norm < 1e-12 do norm = 1
		direction := [3]f32{dx/norm, dy/norm, dz/norm}
		if ray_idx % 13 == 0 {
			origin = {50_000,50_000,50_000}
			direction = {1,0,0}
		}
		linear_id: u32
		linear_t: f32
		linear_hit: bool
		bvh_id: u32
		bvh_t: f32
		bvh_hit: bool
		if ray_idx%2 == 0 {
			started := time.now()
			linear_id, linear_t, linear_hit = gr.ray_pick_brick_linear(archive.bricks, origin, direction)
			brick_linear_ms[ray_idx] = time.duration_milliseconds(time.since(started))
			started = time.now()
			bvh_id, bvh_t, bvh_hit = gr.ray_pick_brick_bvh(bvh, archive.bricks, origin, direction)
			brick_bvh_ms[ray_idx] = time.duration_milliseconds(time.since(started))
		} else {
			started := time.now()
			bvh_id, bvh_t, bvh_hit = gr.ray_pick_brick_bvh(bvh, archive.bricks, origin, direction)
			brick_bvh_ms[ray_idx] = time.duration_milliseconds(time.since(started))
			started = time.now()
			linear_id, linear_t, linear_hit = gr.ray_pick_brick_linear(archive.bricks, origin, direction)
			brick_linear_ms[ray_idx] = time.duration_milliseconds(time.since(started))
		}
		if linear_hit != bvh_hit || (linear_hit && (linear_id != bvh_id || linear_t != bvh_t)) {
			fmt.println("PHXG2 BVH differential mismatch:", path, ray_idx, linear_id, bvh_id)
			return false
		}
	}
	scratch: gr.Ray_Pick_Scratch
	node_linear_ms: [500]f64
	node_bvh_ms: [500]f64
	audit: gr.Ray_Prefilter_Audit
	ray_origins: [500][3]f32
	ray_directions: [500][3]f32
	bricks_tested: u64
	prefilter_passes: u64
	for ray_idx in 0..<500 {
		pose_idx := 0
		if ray_idx >= 250 do pose_idx = 1
		local_idx := ray_idx % 250
		target := pose_targets[pose_idx][local_idx%pose_target_counts[pose_idx]]
		meta := archive.bricks[target]
		node_count, node_err := gr.archive_read_brick_nodes(&archive, u32(target), scratch.nodes[:])
		if node_err != .None || node_count <= 0 do return false
		node := scratch.nodes[(ray_idx*31)%node_count]
		position := gr.dequantize_position(meta, node)
		origin := [3]f32{pose_cameras[pose_idx].eye_pos[0], pose_cameras[pose_idx].eye_pos[1], pose_cameras[pose_idx].eye_pos[2]}
		dx, dy, dz := position[0]-origin[0], position[1]-origin[1], position[2]-origin[2]
		norm := math.sqrt(dx*dx + dy*dy + dz*dz)
		if norm < 1e-12 do norm = 1
		direction := [3]f32{dx/norm,dy/norm,dz/norm}
		if ray_idx%13 == 0 { origin = {50_000,50_000,50_000}; direction = {1,0,0} }
		ray_origins[ray_idx] = origin
		ray_directions[ray_idx] = direction
		linear: gr.Ray_Pick_Hit
		accelerated: gr.Ray_Pick_Hit
		linear_found: bool
		accelerated_found: bool
		linear_err: gr.Ray_Pick_Error
		accelerated_err: gr.Ray_Pick_Error
		if ray_idx%2 == 0 {
			started := time.now()
			linear, linear_found, linear_err = gr.ray_pick_nodes_linear(&archive, origin, direction, &scratch)
			node_linear_ms[ray_idx] = time.duration_milliseconds(time.since(started))
			scratch.bricks_read = 0
			scratch.prefilter_passes = 0
			started = time.now()
			accelerated, accelerated_found, accelerated_err = gr.ray_pick_nodes_bvh(bvh, &archive, origin, direction, &scratch)
			node_bvh_ms[ray_idx] = time.duration_milliseconds(time.since(started))
			bricks_tested += u64(scratch.bricks_read)
			prefilter_passes += u64(scratch.prefilter_passes)
		} else {
			scratch.bricks_read = 0
			scratch.prefilter_passes = 0
			started := time.now()
			accelerated, accelerated_found, accelerated_err = gr.ray_pick_nodes_bvh(bvh, &archive, origin, direction, &scratch)
			node_bvh_ms[ray_idx] = time.duration_milliseconds(time.since(started))
			bricks_tested += u64(scratch.bricks_read)
			prefilter_passes += u64(scratch.prefilter_passes)
			started = time.now()
			linear, linear_found, linear_err = gr.ray_pick_nodes_linear(&archive, origin, direction, &scratch)
			node_linear_ms[ray_idx] = time.duration_milliseconds(time.since(started))
		}
		if linear_err != .None || accelerated_err != .None || linear_found != accelerated_found {
			fmt.eprintln("PHXG2 node-ray picker failed:", path, ray_idx, linear_err, accelerated_err)
			return false
		}
		if linear_found && (linear.node_id != accelerated.node_id || linear.position != accelerated.position || linear.radius != accelerated.radius || linear.distance != accelerated.distance) {
			fmt.eprintln("PHXG2 node-ray differential mismatch:", path, ray_idx, linear.node_id, accelerated.node_id)
			return false
		}
		// Prefilter audit on the target brick and its two successors, outside the timed region.
		for offset in 0..<3 {
			audit_brick := target + u32(offset)
			if audit_brick >= u32(len(archive.bricks)) do continue
			audit_count, audit_err := gr.archive_read_brick_nodes(&archive, audit_brick, scratch.nodes[:])
			if audit_err != .None do return false
			gr.ray_prefilter_audit_brick(archive.bricks[audit_brick], scratch.nodes[:audit_count], origin, direction, &audit)
		}
	}
	// Resident pass: the same 500 rays again, BVH picker only. Every brick the
	// rays touch is now mapped in, so this isolates compute from first-touch cost.
	node_bvh_resident_ms: [500]f64
	for ray_idx in 0..<500 {
		started := time.now()
		resident, resident_found, resident_err := gr.ray_pick_nodes_bvh(bvh, &archive, ray_origins[ray_idx], ray_directions[ray_idx], &scratch)
		node_bvh_resident_ms[ray_idx] = time.duration_milliseconds(time.since(started))
		_ = resident
		_ = resident_found
		if resident_err != .None do return false
	}
	sort_f64_500(&node_bvh_resident_ms)
	if audit.missed_accepts != 0 {
		fmt.eprintln("PHXG2 SIMD prefilter dropped scalar accepts:", path, audit.missed_accepts)
		return false
	}
	sort_f64_500(&brick_linear_ms)
	sort_f64_500(&brick_bvh_ms)
	sort_f64_500(&node_linear_ms)
	sort_f64_500(&node_bvh_ms)
	fmt.printf(
		"PHXG2 ray picker timing %s: BVH size=%d bytes clusters=%d; brick AABB linear/BVH p50/p99=%.6f/%.6f / %.6f/%.6f ms; node sphere linear/BVH p50/p99=%.6f/%.6f / %.6f/%.6f ms (500 paired queries each)\n",
		path, size_of(gr.Spatial_BVH), bvh.cluster_count, brick_linear_ms[249], brick_linear_ms[494], brick_bvh_ms[249], brick_bvh_ms[494], node_linear_ms[249], node_linear_ms[494], node_bvh_ms[249], node_bvh_ms[494],
	)
	backend_name := "vulkan" if backend == .Vulkan else "dx12"
	archive_name := "synth-100m" if path == ARCHIVES[1] else "orraenix-live"
	receipt_path := fmt.aprintf("{}/RAY-PICKER-A003-%s-%s.json", TARGET_ROOT, backend_name, archive_name)
	receipt := fmt.aprintf(
		"{{\n  \"schema\":\"graph-render-v2-ray-picker-a003-v1\",\n  \"status\":\"measured\",\n  \"archive\":\"%s\",\n  \"backend\":\"%s\",\n  \"ray_set\":\"500 rays: 250 from Pose B and 250 from Pose C camera origins, aimed at nearest-flag cluster targets with sky controls; paired order alternated (same ray set as a002)\",\n  \"bvh_bytes\":%d,\n  \"cluster_count\":%d,\n  \"node_section_mapped\":%t,\n  \"node_test\":\"8-lane SIMD discriminant prefilter (same op sequence as scalar, 8-ulp band) + exact scalar re-test of accepted lanes\",\n  \"brick_aabb_linear_ms_p50_p99\":[%.6f,%.6f],\n  \"brick_aabb_bvh_ms_p50_p99\":[%.6f,%.6f],\n  \"node_sphere_linear_ms_p50_p99\":[%.6f,%.6f],\n  \"node_sphere_bvh_ms_p50_p99\":[%.6f,%.6f],\n  \"node_sphere_bvh_ms_max\":%.6f,\n  \"node_sphere_bvh_resident_ms_p50_p99\":[%.6f,%.6f],\n  \"meets_node_sphere_target_resident\":%t,\n  \"protocol_note\":\"node_sphere_bvh_ms_* is the a002 paired protocol: each ray is a node section first touch for the mapped view; the resident pass repeats the same rays after the pages are mapped in\",\n  \"mean_bricks_tested_per_ray\":%.4f,\n  \"mean_prefilter_passes_per_ray\":%.4f,\n  \"prefilter_audit\":{{\"lanes\":%d,\"scalar_accepts\":%d,\"missed_accepts\":%d,\"bitwise_discriminant_mismatches\":%d}},\n  \"parity\":\"500/500 exact per picker (node id, position, radius, distance)\",\n  \"target_node_sphere_bvh_p99_ms\":0.10,\n  \"meets_node_sphere_target\":%t,\n  \"linear_reference\":\"unchanged a002 scalar path over ReadFile copies\",\n  \"pose_stratification\":\"250 rays from each camera pose; target candidates are in the nearest metadata-flag cluster\"\n}}\n",
		path, backend_name, size_of(gr.Spatial_BVH), bvh.cluster_count, node_section_mapped,
		brick_linear_ms[249], brick_linear_ms[494], brick_bvh_ms[249], brick_bvh_ms[494],
		node_linear_ms[249], node_linear_ms[494], node_bvh_ms[249], node_bvh_ms[494], node_bvh_ms[499],
		node_bvh_resident_ms[249], node_bvh_resident_ms[494], node_bvh_resident_ms[494] < 0.10,
		f64(bricks_tested)/500, f64(prefilter_passes)/500,
		audit.lanes, audit.scalar_accepts, audit.missed_accepts, audit.bitwise_mismatch,
		node_bvh_ms[494] < 0.10,
	)
	if os.write_entire_file(receipt_path, transmute([]byte)receipt) != nil {
		fmt.eprintln("ray picker receipt write failed:", receipt_path)
		return false
	}
	fmt.println("Wrote ray picker receipt:", receipt_path)

	fmt.printf(
		"PHXG2 verified %s: nodes=%d intra=%d cross=%d total_edges=%d bricks=%d; %d node/edge bricks + 256 cross edges sampled; 500 brick-AABB and 500 node-sphere BVH/linear rays matched\n",
		path,
		archive.header.node_count,
		archive.header.intra_edge_count,
		archive.header.cross_edge_count,
		edge_sum + archive.header.cross_edge_count,
		archive.header.brick_count,
		sample_count,
	)
	return true
}

sort_f64_500 :: proc(values: ^[500]f64) {
	for i in 1..<len(values^) {
		value := values[i]
		j := i
		for j > 0 && value < values[j-1] { values[j] = values[j-1]; j -= 1 }
		values[j] = value
	}
}

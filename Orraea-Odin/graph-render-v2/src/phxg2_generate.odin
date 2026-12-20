package graph_render_v2

import "core:mem"
import "core:sys/windows"
import sub "../../pharos-substrate/src"

Generate_Error :: enum u8 {
	None,
	Invalid_Counts,
	Invalid_Path,
	Io_Open,
	Io_Write,
	Io_Flush,
	Io_Rename,
}

GEN_WORLD_MIN :: [3]f32{-2000, -1000, -2000}
GEN_WORLD_MAX :: [3]f32{ 2000,  1000,  2000}

splitmix64 :: #force_inline proc "contextless" (x: u64) -> u64 {
	z := x + 0x9e37_79b9_7f4a_7c15
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

cluster_color :: #force_inline proc "contextless" (cluster: u32) -> u32 {
	switch cluster & 7 {
	case 0: return pack_rgba8(0.20, 0.92, 0.70, 1)
	case 1: return pack_rgba8(0.28, 0.80, 0.98, 1)
	case 2: return pack_rgba8(0.80, 0.44, 0.98, 1)
	case 3: return pack_rgba8(0.96, 0.78, 0.30, 1)
	case 4: return pack_rgba8(0.96, 0.44, 0.70, 1)
	case 5: return pack_rgba8(0.40, 0.62, 0.98, 1)
	case 6: return pack_rgba8(0.48, 0.86, 0.76, 1)
	case:  return pack_rgba8(0.95, 0.40, 0.36, 1)
	}
}

gen_write_all :: proc(h: windows.HANDLE, bytes: []u8) -> bool {
	total := 0
	for total < len(bytes) {
		chunk: windows.DWORD = windows.DWORD(min(len(bytes)-total, 0x4000_0000))
		written: windows.DWORD
		if !windows.WriteFile(h, raw_data(bytes[total:]), chunk, &written, nil) do return false
		if written == 0 do return false
		total += int(written)
	}
	return true
}

gen_write_zero_pad :: proc(h: windows.HANDLE, count: u64) -> bool {
	zeros: [64]u8
	remaining := count
	for remaining > 0 {
		chunk := int(min(remaining, u64(len(zeros))))
		if !gen_write_all(h, zeros[:chunk]) do return false
		remaining -= u64(chunk)
	}
	return true
}

// Writes a deterministic PHXG2 archive using bounded staging buffers and no memory mapping.
// The digest covers the zero-digest 144-byte header followed by the Brick_Meta table, matching
// the existing Rust writer; the table's 48-byte file-alignment gap is not part of that digest.
generate_phxg2_streamed :: proc(path: string, node_count, total_edges, cross_count: u64) -> Generate_Error {
	if len(path) < 1 || len(path) > 4000 do return .Invalid_Path
	if node_count == 0 || node_count > 0xFFFF_FFFF || total_edges < cross_count do return .Invalid_Counts
	brick_count := (node_count + NODES_PER_BRICK - 1) / NODES_PER_BRICK
	if brick_count == 0 || brick_count > 0xFFFF_FFFF do return .Invalid_Counts
	full_bricks := node_count / NODES_PER_BRICK
	if full_bricks == 0 && total_edges > cross_count do return .Invalid_Counts
	intra_count := total_edges - cross_count
	base_edges: u64
	extra_bricks: u64
	if full_bricks > 0 {
		base_edges = intra_count / full_bricks
		extra_bricks = intra_count % full_bricks
	}
	if base_edges > EDGES_PER_BRICK_CAP || (extra_bricks > 0 && base_edges == EDGES_PER_BRICK_CAP) do return .Invalid_Counts

	bricks_offset := align64(ARCHIVE_HEADER_BYTES)
	brick_bytes := brick_count * BRICK_META_BYTES
	nodes_offset := align64(bricks_offset + brick_bytes)
	node_bytes := node_count * NODE_HOT_BYTES
	intra_offset := align64(nodes_offset + node_bytes)
	edge_bytes := intra_count * EDGE_HOT_BYTES
	cross_offset := align64(intra_offset + edge_bytes)
	if cross_count > (0xFFFF_FFFF_FFFF_FFFF-cross_offset) / CROSS_EDGE_HOT_BYTES do return .Invalid_Counts

	meta_prefix_size := u64(ARCHIVE_HEADER_BYTES) + brick_bytes
	prefix := make([]u8, int(meta_prefix_size), context.allocator)
	defer delete(prefix)
	metadata := (([^]Brick_Meta)(&prefix[ARCHIVE_HEADER_BYTES]))[:int(brick_count)]

	for i in 0..<int(brick_count) {
		cluster := u32(i % 64)
		ordinal := i / 64
		grid_x := ordinal % 25
		grid_y := (ordinal / 25) % 16
		grid_z := ordinal / 400
		cx := f32(i32(cluster%4)*900 - 1350) + f32(i32(grid_x)-12)*18
		cy := f32(i32((cluster/4)%4)*420 - 630) + f32(i32(grid_y)-7)*18
		cz := f32(i32(cluster/16)*900 - 1350) + f32(i32(grid_z)-0)*18
		cx = clamp(cx, GEN_WORLD_MIN[0]+10, GEN_WORLD_MAX[0]-10)
		cy = clamp(cy, GEN_WORLD_MIN[1]+10, GEN_WORLD_MAX[1]-10)
		cz = clamp(cz, GEN_WORLD_MIN[2]+10, GEN_WORLD_MAX[2]-10)
		start := u64(i) * NODES_PER_BRICK
		count := min(NODES_PER_BRICK, int(node_count-start))
		edge_count := u64(0)
		if u64(i) < full_bricks do edge_count = base_edges + (1 if u64(i) < extra_bricks else 0)
		metadata[i] = Brick_Meta{
			aabb_min = {cx-10, cy-10, cz-10},
			node_offset = u32(start),
			aabb_max = {cx+10, cy+10, cz+10},
			node_count = u32(count),
			centroid = {cx, cy, cz},
			proxy_radius = 14.0,
			proxy_color = cluster_color(cluster),
			edge_offset = u32(min(u64(i)*base_edges + min(u64(i), extra_bricks), intra_count)),
			edge_count = u32(edge_count),
			flags = cluster,
		}
	}

	header := Archive_Header{
		magic = ARCHIVE_MAGIC,
		version = ARCHIVE_VERSION,
		nodes_per_brick = NODES_PER_BRICK,
		node_count = node_count,
		intra_edge_count = intra_count,
		cross_edge_count = cross_count,
		brick_count = u32(brick_count),
		world_min = GEN_WORLD_MIN,
		world_max = GEN_WORLD_MAX,
		bricks_offset = bricks_offset,
		nodes_offset = nodes_offset,
		intra_edges_offset = intra_offset,
		cross_edges_offset = cross_offset,
	}
	mem.copy(&prefix[0], &header, ARCHIVE_HEADER_BYTES)
	header.source_blake3 = sub.blake3_hash(prefix[:])
	mem.copy(&prefix[0], &header, ARCHIVE_HEADER_BYTES)
	metadata_bytes := (([^]u8)(raw_data(metadata)))[:int(brick_bytes)]

	tmp_path_buf: [4096]u8
	copy(tmp_path_buf[:], transmute([]u8)path)
	copy(tmp_path_buf[len(path):], transmute([]u8)string(".tmp"))
	tmp_path := string(tmp_path_buf[:len(path)+4])
	tmp_wide: [4096]u16
	final_wide: [4096]u16
	tmp_w := windows.utf8_to_wstring_buf(tmp_wide[:], tmp_path)
	final_w := windows.utf8_to_wstring_buf(final_wide[:], path)
	if tmp_w == nil || final_w == nil do return .Invalid_Path

	h := windows.CreateFileW(
		tmp_w,
		windows.GENERIC_WRITE,
		0,
		nil,
		windows.CREATE_ALWAYS,
		windows.FILE_ATTRIBUTE_NORMAL | windows.FILE_FLAG_SEQUENTIAL_SCAN,
		nil,
	)
	if h == nil || h == windows.INVALID_HANDLE_VALUE do return .Io_Open

	ok := gen_write_all(h, prefix[:ARCHIVE_HEADER_BYTES])
	if ok do ok = gen_write_zero_pad(h, bricks_offset-ARCHIVE_HEADER_BYTES)
	if ok do ok = gen_write_all(h, metadata_bytes)
	if ok do ok = gen_write_zero_pad(h, nodes_offset-(bricks_offset+brick_bytes))

	node_scratch: [NODES_PER_BRICK]Node_Hot
	for brick_idx in 0..<int(brick_count) {
		meta := metadata[brick_idx]
		for local in 0..<int(meta.node_count) {
			gid := u64(meta.node_offset) + u64(local)
			hash := splitmix64(gid ~ u64(0x6a09_e667_f3bc_c909))
			hash2 := splitmix64(hash)
			node_scratch[local] = Node_Hot{
				qx = u16(hash),
				qy = u16(hash >> 16),
				qz = u16(hash >> 32),
				qrad = u16(4_000 + hash2 % 60_000),
				color_rgba8 = cluster_color(meta.flags),
				kind_flags = meta.flags << 16,
			}
		}
		node_raw := (([^]u8)(raw_data(node_scratch[:meta.node_count])))[:int(meta.node_count)*NODE_HOT_BYTES]
		if ok do ok = gen_write_all(h, node_raw)
		if !ok { break }
	}
	if ok do ok = gen_write_zero_pad(h, intra_offset-(nodes_offset+node_bytes))

	edge_scratch: [EDGES_PER_BRICK_CAP]Edge_Hot
	for brick_idx in 0..<int(full_bricks) {
		count := int(metadata[brick_idx].edge_count)
		for ei in 0..<count {
			hash := splitmix64(u64(brick_idx)*1_000_003 + u64(ei))
			src := u16(hash & (NODES_PER_BRICK-1))
			delta := u16(1 + ((hash >> 16) % (NODES_PER_BRICK-1)))
			dst := (src + delta) & 0x0fff
			edge_scratch[ei] = Edge_Hot{src_local=src, dst_local=dst, color_rgba8=0x704d89c8}
		}
		edge_raw := (([^]u8)(raw_data(edge_scratch[:count])))[:count*EDGE_HOT_BYTES]
		if ok do ok = gen_write_all(h, edge_raw)
		if !ok { break }
	}
	if ok do ok = gen_write_zero_pad(h, cross_offset-(intra_offset+edge_bytes))

	cross_scratch: [2048]Cross_Edge_Hot
	written_cross: u64
	for ok && written_cross < cross_count {
		batch := int(min(u64(len(cross_scratch)), cross_count-written_cross))
		for j in 0..<batch {
			i := written_cross + u64(j)
			a_idx := int(i % brick_count)
			b_idx := int((i*37 + 1) % brick_count)
			a := metadata[a_idx]
			b := metadata[b_idx]
			cross_scratch[j] = Cross_Edge_Hot{
				src_pos = a.centroid,
				color_rgba8 = (a.proxy_color & 0x00ff_ffff) | (96 << 24),
				dst_pos = b.centroid,
				width_flags = 1,
			}
		}
		cross_raw := (([^]u8)(raw_data(cross_scratch[:batch])))[:batch*CROSS_EDGE_HOT_BYTES]
		ok = gen_write_all(h, cross_raw)
		written_cross += u64(batch)
	}
	if ok && !windows.FlushFileBuffers(h) do ok = false
	windows.CloseHandle(h)
	if !ok {
		windows.DeleteFileW(tmp_w)
		return .Io_Write
	}
	if !windows.MoveFileExW(tmp_w, final_w, windows.MOVEFILE_REPLACE_EXISTING | windows.MOVEFILE_WRITE_THROUGH) {
		windows.DeleteFileW(tmp_w)
		return .Io_Rename
	}
	return .None
}

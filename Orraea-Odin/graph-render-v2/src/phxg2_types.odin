package graph_render_v2

ARCHIVE_MAGIC       :: [8]u8{'P', 'H', 'X', 'G', '2', 0, 0, 0}
ARCHIVE_VERSION     :: u32(2)
ARCHIVE_HEADER_BYTES :: 144
BRICK_META_BYTES    :: 64
NODE_HOT_BYTES      :: 16
EDGE_HOT_BYTES      :: 8
CROSS_EDGE_HOT_BYTES :: 32
NODES_PER_BRICK     :: 4096
EDGES_PER_BRICK_CAP :: 4096
PHXG2_ALIGNMENT     :: u64(64)
NOT_RESIDENT        :: u32(0xFFFF_FFFF)

Archive_Header :: struct {
	magic:              [8]u8,
	version:            u32,
	nodes_per_brick:    u32,
	node_count:         u64,
	intra_edge_count:   u64,
	cross_edge_count:   u64,
	brick_count:        u32,
	_pad0:              u32,
	world_min:          [3]f32,
	_pad1:              f32,
	world_max:          [3]f32,
	_pad2:              f32,
	bricks_offset:      u64,
	nodes_offset:       u64,
	intra_edges_offset: u64,
	cross_edges_offset: u64,
	source_blake3:      [32]u8,
}
#assert(size_of(Archive_Header) == ARCHIVE_HEADER_BYTES)

Brick_Meta :: struct {
	aabb_min:     [3]f32,
	node_offset:  u32,
	aabb_max:     [3]f32,
	node_count:   u32,
	centroid:     [3]f32,
	proxy_radius: f32,
	proxy_color:  u32,
	edge_offset:  u32,
	edge_count:   u32,
	flags:        u32,
}
#assert(size_of(Brick_Meta) == BRICK_META_BYTES)

Node_Hot :: struct {
	qx:          u16,
	qy:          u16,
	qz:          u16,
	qrad:        u16,
	color_rgba8: u32,
	kind_flags:  u32,
}
#assert(size_of(Node_Hot) == NODE_HOT_BYTES)

Edge_Hot :: struct {
	src_local:   u16,
	dst_local:   u16,
	color_rgba8: u32,
}
#assert(size_of(Edge_Hot) == EDGE_HOT_BYTES)

Cross_Edge_Hot :: struct {
	src_pos:     [3]f32,
	color_rgba8: u32,
	dst_pos:     [3]f32,
	width_flags: u32,
}
#assert(size_of(Cross_Edge_Hot) == CROSS_EDGE_HOT_BYTES)

Indirect_Counters :: struct {
	macro_vertex_count:        u32,
	macro_instance_count:      u32,
	macro_first_vertex:        u32,
	macro_first_instance:      u32,
	micro_node_vertex_count:   u32,
	micro_node_instance_count: u32,
	micro_node_first_vertex:   u32,
	micro_node_first_instance: u32,
	micro_edge_vertex_count:   u32,
	micro_edge_instance_count: u32,
	micro_edge_first_vertex:   u32,
	micro_edge_first_instance: u32,
	culled_bricks:             u32,
	micro_brick_count:         u32,
	_pad0:                     u32,
	_pad1:                     u32,
}
#assert(size_of(Indirect_Counters) == 64)

Archive_Error :: enum u8 {
	None,
	Io_Open,
	Io_Read,
	Bad_Header,
	Bad_Magic,
	Bad_Version,
	Bad_Layout,
	Bad_Brick,
	Bad_Digest,
	Out_Of_Range,
	Short_Buffer,
}

Archive_Layout :: struct {
	bricks_bytes: u64,
	nodes_bytes:  u64,
	edges_bytes:  u64,
	cross_bytes:  u64,
	file_minimum: u64,
}

align64 :: #force_inline proc "contextless" (n: u64) -> u64 {
	return (n + 63) & ~u64(63)
}

phxg2_layout :: proc(header: Archive_Header, file_size: u64) -> (layout: Archive_Layout, err: Archive_Error) {
	if header.magic != ARCHIVE_MAGIC do return {}, .Bad_Magic
	if header.version != ARCHIVE_VERSION || header.nodes_per_brick != NODES_PER_BRICK do return {}, .Bad_Version
	if header.brick_count == 0 || header.node_count == 0 do return {}, .Bad_Header
	max_u64 := u64(0xFFFF_FFFF_FFFF_FFFF)
	if u64(header.brick_count) > max_u64 / BRICK_META_BYTES ||
	   header.node_count > max_u64 / NODE_HOT_BYTES ||
	   header.intra_edge_count > max_u64 / EDGE_HOT_BYTES ||
	   header.cross_edge_count > max_u64 / CROSS_EDGE_HOT_BYTES {
		return {}, .Bad_Layout
	}

	layout.bricks_bytes = u64(header.brick_count) * BRICK_META_BYTES
	layout.nodes_bytes = header.node_count * NODE_HOT_BYTES
	layout.edges_bytes = header.intra_edge_count * EDGE_HOT_BYTES
	layout.cross_bytes = header.cross_edge_count * CROSS_EDGE_HOT_BYTES

	if header.bricks_offset % PHXG2_ALIGNMENT != 0 ||
	   header.nodes_offset % PHXG2_ALIGNMENT != 0 ||
	   header.intra_edges_offset % PHXG2_ALIGNMENT != 0 ||
	   header.cross_edges_offset % PHXG2_ALIGNMENT != 0 {
		return {}, .Bad_Layout
	}
	if header.bricks_offset < ARCHIVE_HEADER_BYTES || header.bricks_offset > max_u64-layout.bricks_bytes do return {}, .Bad_Layout
	if header.nodes_offset < align64(header.bricks_offset + layout.bricks_bytes) || header.nodes_offset > max_u64-layout.nodes_bytes do return {}, .Bad_Layout
	if header.intra_edges_offset < align64(header.nodes_offset + layout.nodes_bytes) || header.intra_edges_offset > max_u64-layout.edges_bytes do return {}, .Bad_Layout
	if header.cross_edges_offset < align64(header.intra_edges_offset + layout.edges_bytes) || header.cross_edges_offset > max_u64-layout.cross_bytes do return {}, .Bad_Layout

	layout.file_minimum = header.cross_edges_offset + layout.cross_bytes
	if layout.file_minimum > file_size do return {}, .Out_Of_Range
	return layout, .None
}

validate_brick :: proc(brick: Brick_Meta, header: Archive_Header) -> bool {
	if brick.node_count == 0 || brick.node_count > NODES_PER_BRICK do return false
	if brick.edge_count > EDGES_PER_BRICK_CAP do return false
	if u64(brick.node_offset) + u64(brick.node_count) > header.node_count do return false
	if u64(brick.edge_offset) + u64(brick.edge_count) > header.intra_edge_count do return false
	for axis in 0..<3 {
		if brick.aabb_min[axis] > brick.aabb_max[axis] do return false
	}
	return true
}

dequantize_position :: #force_inline proc "contextless" (brick: Brick_Meta, node: Node_Hot) -> [3]f32 {
	const_inv := f32(1.0 / 65535.0)
	return {
		brick.aabb_min[0] + (brick.aabb_max[0] - brick.aabb_min[0]) * (f32(node.qx) * const_inv),
		brick.aabb_min[1] + (brick.aabb_max[1] - brick.aabb_min[1]) * (f32(node.qy) * const_inv),
		brick.aabb_min[2] + (brick.aabb_max[2] - brick.aabb_min[2]) * (f32(node.qz) * const_inv),
	}
}

// Matches the frozen v2 render shader's qrad interpretation.
dequantize_radius :: #force_inline proc "contextless" (qrad: u16) -> f32 {
	return f32(qrad) * (6.0 / 65535.0) + 0.08
}

pack_rgba8 :: #force_inline proc "contextless" (r, g, b, a: f32) -> u32 {
	ri := u32(clamp(r, 0, 1) * 255.0 + 0.5)
	gi := u32(clamp(g, 0, 1) * 255.0 + 0.5)
	bi := u32(clamp(b, 0, 1) * 255.0 + 0.5)
	ai := u32(clamp(a, 0, 1) * 255.0 + 0.5)
	return ri | (gi << 8) | (bi << 16) | (ai << 24)
}

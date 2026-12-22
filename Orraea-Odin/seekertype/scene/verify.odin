package seeker_scene

// Reads a written PHXG2 archive back through the renderer's own reader and checks that
// every edge the engine will draw joins exactly the two nodes the scene says it joins:
// intra-brick edges through their local node indices (as vs_micro_edge resolves them),
// cross-brick edges through their absolute endpoints (as vs_cross_edge draws them).

import "core:slice"
import gr "../../graph-render-v2/src"

Archive_Check :: struct {
	edges_scene:     int,
	edges_archive:   int,
	intra:           int,
	cross:           int,
	bad_local:       int, // intra edge whose local index is past its brick's node count
	unmatched:       int, // archive edge with no scene edge between the same two nodes
	missing:         int, // scene edge the archive does not draw
	off_node:        int, // cross endpoint that is not at its node's draw position
	max_offset:      f32, // largest |endpoint - node draw position| over every drawn edge
}

scene_verify_archive :: proc(s: ^Scene, sp: Space, path: string) -> (c: Archive_Check, ok: bool) {
	arch, err := gr.archive_open(path)
	if err != .None do return {}, false
	defer gr.archive_close(&arch)
	draw := s.draw[sp]
	c.edges_scene = len(s.edges)
	key :: proc "contextless" (a, b: u32) -> u64 {return u64(a) << 32 | u64(b)}
	want := make([dynamic]u64, 0, len(s.edges), context.temp_allocator)
	for e in s.edges do append(&want, key(e.src, e.dst))
	got := make([dynamic]u64, 0, len(s.edges), context.temp_allocator)
	dist :: proc "contextless" (a, b: v3) -> f32 {
		d := a - b
		return max(abs(d.x), abs(d.y), abs(d.z))
	}
	hot := make([]gr.Node_Hot, gr.NODES_PER_BRICK, context.temp_allocator)
	edges := make([]gr.Edge_Hot, gr.EDGES_PER_BRICK_CAP, context.temp_allocator)
	for b, bi in arch.bricks {
		nc, nerr := gr.archive_read_brick_nodes(&arch, u32(bi), hot)
		ec, eerr := gr.archive_read_brick_edges(&arch, u32(bi), edges)
		if nerr != .None || eerr != .None do return c, false
		for e in edges[:ec] {
			c.intra += 1
			if int(e.src_local) >= nc || int(e.dst_local) >= nc {
				c.bad_local += 1
				continue
			}
			sa, sb := hot[e.src_local], hot[e.dst_local]
			a, bb := sa.kind_flags, sb.kind_flags
			c.max_offset = max(c.max_offset, dist(gr.dequantize_position(b, sa), draw[a]), dist(gr.dequantize_position(b, sb), draw[bb]))
			append(&got, key(a, bb))
		}
	}
	if arch.header.cross_edge_count > 0 {
		cross := make([]gr.Cross_Edge_Hot, int(arch.header.cross_edge_count), context.temp_allocator)
		cc, cerr := gr.archive_read_cross_edges(&arch, cross)
		if cerr != .None do return c, false
		// endpoints resolve to scene edges in file order (the writer emits cross edges in scene order)
		cross_scene := make([dynamic]Scene_Edge, 0, cc, context.temp_allocator)
		intra_seen := make(map[u64]int, len(got), context.temp_allocator)
		for g in got do intra_seen[g] += 1
		for e in s.edges {
			k := key(e.src, e.dst)
			if intra_seen[k] > 0 {
				intra_seen[k] -= 1
				continue
			}
			append(&cross_scene, e)
		}
		for ce, i in cross[:cc] {
			c.cross += 1
			if i >= len(cross_scene) {
				c.unmatched += 1
				continue
			}
			e := cross_scene[i]
			da, db := dist(ce.src_pos, draw[e.src]), dist(ce.dst_pos, draw[e.dst])
			c.max_offset = max(c.max_offset, da, db)
			if da > 1e-5 || db > 1e-5 do c.off_node += 1
			append(&got, key(e.src, e.dst))
		}
	}
	c.edges_archive = c.intra + c.cross
	slice.sort(want[:])
	slice.sort(got[:])
	i, j := 0, 0
	for i < len(want) && j < len(got) {
		switch {
		case want[i] == got[j]:
			i += 1
			j += 1
		case want[i] < got[j]:
			c.missing += 1
			i += 1
		case:
			c.unmatched += 1
			j += 1
		}
	}
	c.missing += len(want) - i
	c.unmatched += len(got) - j
	return c, true
}

archive_check_clean :: proc(c: Archive_Check) -> bool {
	return c.edges_archive == c.edges_scene && c.bad_local == 0 && c.unmatched == 0 && c.missing == 0 && c.off_node == 0 && c.max_offset <= 1e-5
}

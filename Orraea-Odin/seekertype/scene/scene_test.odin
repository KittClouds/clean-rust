package seeker_scene

import "core:math"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:log"
import "core:testing"
import gr "../../graph-render-v2/src"

@(private = "file")
TESTDATA :: #directory + "testdata/"

@(private = "file")
load_fixture :: proc(t: ^testing.T) -> (nodes: [dynamic]Layout_Node, ok: bool) {
	data, err := os.read_entire_file(TESTDATA + "layout_fixture.txt", context.temp_allocator)
	if !testing.expect(t, err == nil, "fixture missing") do return
	nodes = make([dynamic]Layout_Node, 0, 64, context.temp_allocator)
	s := string(data)
	for line in strings.split_lines_iterator(&s) {
		if len(line) == 0 || line[0] == '#' do continue
		f: [9]i64
		k := 0
		rest := line
		for tok in strings.fields_iterator(&rest) {
			v, _ := strconv.parse_i64(tok)
			f[k] = v
			k += 1
		}
		append(&nodes, Layout_Node{
			stable_id = u64(f[0]), role = Caps_Role(f[1]), kind = Visual_Kind(f[2]), parent = i32(f[3]),
			family_slot = u16(f[4]), degree = u32(f[5]), lane = Hybrid_Lane(f[6]),
			sibling_rank = u32(f[7]), sibling_count = u32(f[8]),
		})
	}
	return nodes, true
}

// Parity with R08: positions from the Rust Phoenix native compiler for the same fixture
// (testdata/layout_expected.txt, produced by tools/layout-oracle). Tolerance covers libm
// differences between Rust and Odin trig, not algorithm drift.
@(test)
test_spaces_match_r08_compiler :: proc(t: ^testing.T) {
	nodes, ok := load_fixture(t)
	if !ok do return
	// sibling assignment reproduces the fixture's ranks
	check := make([]Layout_Node, len(nodes), context.temp_allocator)
	copy(check, nodes[:])
	scene_assign_siblings(check)
	for n, i in check {
		testing.expectf(t, n.sibling_rank == nodes[i].sibling_rank && n.sibling_count == nodes[i].sibling_count, "sibling %d", i)
	}
	data, err := os.read_entire_file(TESTDATA + "layout_expected.txt", context.temp_allocator)
	if !testing.expect(t, err == nil, "expected positions missing") do return
	got: [Space][]v3
	for sp in Space {
		got[sp] = make([]v3, len(nodes), context.temp_allocator)
		layout_space(sp, nodes[:], got[sp])
	}
	s := string(data)
	compared := 0
	worst: f32 = 0
	for line in strings.split_lines_iterator(&s) {
		if len(line) == 0 do continue
		parts := strings.fields(line, context.temp_allocator)
		sp: Space
		found := false
		for name, x in SPACE_NAMES do if name == parts[0] {sp = x; found = true}
		if !testing.expect(t, found) do return
		i, _ := strconv.parse_int(parts[1])
		want: v3
		for k in 0 ..< 3 {
			v, _ := strconv.parse_f32(parts[2 + k])
			want[k] = v
		}
		have := got[sp][i]
		for k in 0 ..< 3 {
			d := abs(have[k] - want[k])
			tol := 1e-3 + 1e-4 * abs(want[k])
			if sp == .Hopf do tol = 2e-3 + 2e-3 * abs(want[k]) // 1/(1-x4) amplifies trig ulp differences
			worst = max(worst, d)
			testing.expectf(t, d <= tol, "%v node %d axis %d: odin %v rust %v", SPACE_NAMES[sp], i, k, have[k], want[k])
		}
		compared += 1
	}
	testing.expectf(t, compared == 6 * len(nodes), "compared %d of %d", compared, 6 * len(nodes))
	log.infof("R08 layout parity: %d positions (%d coordinates), worst |odin - rust| = %v", compared, compared * 3, worst)
}

@(test)
test_archive_round_trips_through_renderer :: proc(t: ^testing.T) {
	s: Scene
	scene_init(&s)
	defer scene_destroy(&s)
	doc := scene_add_node(&s, 11, .Document, NO_PARENT, "Chronicle", 0.9)
	ch := scene_add_node(&s, 12, .Chapter, i32(doc), "Chapter One", 0.7)
	paras: [40]u32
	for i in 0 ..< len(paras) {
		paras[i] = scene_add_node(&s, u64(100 + i), .Paragraph, i32(ch), "¶", 0.35)
		scene_add_edge(&s, ch, paras[i], .Structural)
	}
	scene_add_edge(&s, doc, ch, .Structural)
	kinds := [4]Visual_Kind{.Entity_Character, .Entity_Location, .Entity_Network, .Entity_Event}
	for i in 0 ..< 12 {
		e := scene_add_node(&s, u64(1000 + i), kinds[i % 4], NO_PARENT, "entity", 0.6)
		scene_add_edge(&s, paras[(i * 7) % len(paras)], e, .Observation)
		if i > 0 do scene_add_edge(&s, e, e - 1, .Co_Occurrence, 2)
	}
	testing.expect(t, scene_compile(&s))
	tmp_root, _ := os.lookup_env("TEMP", context.temp_allocator)
	dir := strings.concatenate({tmp_root, "\\seekertype-scene-test"}, context.temp_allocator)
	_ = os.make_directory_all(dir)
	for sp in Space {
		path := strings.concatenate({dir, "\\", SPACE_NAMES[sp], ".phxg2"}, context.temp_allocator)
		info, ok := scene_write_phxg2(&s, sp, path)
		if !testing.expectf(t, ok, "write %v", sp) do continue
		arch, err := gr.archive_open(path)
		if !testing.expectf(t, err == .None, "archive_open %v: %v", sp, err) do continue
		testing.expect(t, arch.header.node_count == u64(len(s.nodes)))
		testing.expect(t, arch.header.intra_edge_count + arch.header.cross_edge_count == u64(len(s.edges)))
		testing.expect(t, arch.header.source_blake3 == info.digest)
		// every drawn edge joins exactly the two nodes the scene edge joins, at their draw positions
		chk, vok := scene_verify_archive(&s, sp, path)
		testing.expectf(t, vok && archive_check_clean(chk), "%v edge round trip: %+v", sp, chk)
		// every node reads back at the recorded draw position, carrying its scene slot
		hot := make([]gr.Node_Hot, gr.NODES_PER_BRICK, context.temp_allocator)
		seen := 0
		for b, bi in arch.bricks {
			cnt, rerr := gr.archive_read_brick_nodes(&arch, u32(bi), hot)
			testing.expect(t, rerr == .None && cnt == int(b.node_count))
			for k in 0 ..< cnt {
				slot := int(hot[k].kind_flags)
				p := gr.dequantize_position(b, hot[k])
				testing.expectf(t, p == s.draw[sp][slot], "%v slot %d draw position", sp, slot)
				q := s.pos[sp][slot]
				ext := b.aabb_max - b.aabb_min
				for axis in 0 ..< 3 do testing.expect(t, abs(p[axis] - q[axis]) <= ext[axis] / 65535 + 1e-5)
				seen += 1
			}
		}
		testing.expect(t, seen == len(s.nodes))
		gr.archive_close(&arch)
		_ = os.remove(path)
	}
	// deterministic: compiling the same scene twice gives the same layout bits
	first := make([]v3, len(s.nodes), context.temp_allocator)
	copy(first, s.pos[.Caps])
	testing.expect(t, scene_compile(&s))
	for p, i in s.pos[.Caps] do testing.expect(t, p == first[i])
	_ = math.PI
}

@(test)
test_compile_rejects_bad_hierarchy :: proc(t: ^testing.T) {
	s: Scene
	scene_init(&s)
	defer scene_destroy(&s)
	p := scene_add_node(&s, 5, .Paragraph, NO_PARENT, "p", 0.3)
	_ = scene_add_node(&s, 6, .Chapter, i32(p), "c", 0.3) // chapter under a paragraph
	testing.expect(t, !scene_compile(&s))
}

@(test)
test_lazy_space_compile_matches_full_compile :: proc(t: ^testing.T) {
	nodes, ok := load_fixture(t)
	if !ok do return
	s_full: Scene
	scene_init(&s_full)
	defer scene_destroy(&s_full)
	s_lazy: Scene
	scene_init(&s_lazy)
	defer scene_destroy(&s_lazy)
	for nd in nodes {
		scene_add_node(&s_full, nd.stable_id, nd.kind, nd.parent, "n", 0.4)
		scene_add_node(&s_lazy, nd.stable_id, nd.kind, nd.parent, "n", 0.4)
	}
	for nd, i in nodes {
		if nd.parent >= 0 {
			scene_add_edge(&s_full, u32(nd.parent), u32(i), .Structural)
			scene_add_edge(&s_lazy, u32(nd.parent), u32(i), .Structural)
		}
	}
	testing.expect(t, scene_compile(&s_full))
	testing.expect(t, scene_compile_space(&s_lazy, .Hybrid))
	for sp in Space {
		testing.expect(t, scene_ensure_space(&s_lazy, sp))
		testing.expect_value(t, len(s_lazy.pos[sp]), len(s_full.pos[sp]))
		for p, i in s_full.pos[sp] {
			testing.expect(t, s_lazy.pos[sp][i] == p)
		}
		testing.expect(t, s_lazy.bounds[sp] == s_full.bounds[sp])
	}
	// Second lazy compile exercises cached torus BLAKE3 jitter
	testing.expect(t, scene_compile_space(&s_lazy, .Torus))
	for p, i in s_full.pos[.Torus] {
		testing.expect(t, s_lazy.pos[.Torus][i] == p)
	}
}

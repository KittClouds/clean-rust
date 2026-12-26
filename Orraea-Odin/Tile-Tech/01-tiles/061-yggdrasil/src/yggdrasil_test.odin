package yggdrasil

import "core:testing"

// Refusals and extremes. The arithmetic itself is checked in gates/, against slower definitions.

@(private = "file")
refused :: proc(t: ^testing.T, r: Ygg_Receipt_64, loc := #caller_location) {
	testing.expect(t, r.status == .REFUSED_DOMAIN && r.result_u64 == 0 && r.aux_u64 == 0 && r.rel_kind == .UNRESOLVED, loc = loc)
}

@(test)
test_receipt_every_bit_counts :: proc(t: ^testing.T) {
	c := chain_begin()
	r := seal(&c, .ZOOM, .CERTIFIED_EXACT, .CERTIFIED, 1, 2, 3, {4, 5, 6, -7}, 1)
	testing.expect(t, receipt_verify(r, YGG_ORIGIN) && !receipt_verify(r, YGG_ORIGIN + 1))
	raw := transmute([8]u64)r
	for word in 0..<8 { for bit in uint(0)..<64 {
		if word == 7 && bit < 24 { continue } // the three enums; the snapshot loader checks those as bytes
		bad := raw
		bad[word] ~= u64(1) << bit
		testing.expectf(t, !receipt_verify(transmute(Ygg_Receipt_64)bad, YGG_ORIGIN), "word %d bit %d", word, bit)
	} }
	next := seal(&c, .SEEK, .UNRESOLVED, .UNRESOLVED, 0, 0)
	testing.expect(t, next.seq == 1 && receipt_verify(next, r.origin_root))
}

@(test)
test_radicle_rhizome_refusals :: proc(t: ^testing.T) {
	c := chain_begin()
	refused(t, op_depth(&c, 1, 2, 0))
	refused(t, op_depth(&c, 1, 2, 65))
	refused(t, op_depth(&c, 0, 1 << 16, 16))
	refused(t, op_join(&c, {0b100, 2}, {0, 1})) // prefix has bits outside the ball
	refused(t, op_join(&c, {0, 65}, {0, 1}))
	testing.expect(t, op_depth(&c, max(u64), max(u64) >> 1, 64).result_u64 == 63)
	testing.expect(t, op_join(&c, {5, 64}, {5, 64}).aux_u64 == 64)
	// 21 whole digits of 3 bits do not fill 64 bits, and 2^log2_b = 4 does not divide 10
	for bad in ([4][2]int{{2, 10}, {-1, 64}, {7, 64}, {1, 0}}) { refused(t, op_depth_radix(&c, 0, 1, bad[0], bad[1])) }
	for bad in ([][]int{{}, {0}, {3, -1}, {60, 5}, {65}}) {
		_, ok := branching_make(bad)
		testing.expect(t, !ok)
	}
	whole, ok := branching_make({64})
	testing.expect(t, ok && depth_var(whole, 0, 1 << 63) == 0 && depth_var(whole, 7, 7) == 1)
	threes, _ := branching_make({3, 3, 3})
	refused(t, op_depth_var(&c, threes, 512, 0))
	refused(t, op_depth_var(&c, {}, 0, 0))
}

@(test)
test_seek_refusals :: proc(t: ^testing.T) {
	c := chain_begin()
	keys := [2]u64{3, 4}
	_, ok := seek_build(keys[:], 2)
	testing.expect(t, !ok, "4 does not fit in 2 bits")
	_, ok = seek_build(keys[:], 0)
	testing.expect(t, !ok)
	s, good := seek_build(keys[:], 3)
	defer seek_destroy(&s)
	testing.expect(t, good)
	refused(t, op_ball_slice(&c, &s, 8, 1))
	refused(t, op_ball_slice(&c, &s, 1, -1))
	refused(t, op_nearest(&c, &s, 8))
}

@(test)
test_hensel_and_isqrt_extremes :: proc(t: ^testing.T) {
	for a in ([4]u64{1, max(u64) - 6, 1 << 63 | 1, 17}) {
		x, ok := sqrt64(a)
		testing.expect(t, ok && x * x == a && x & 3 == 1 && x < 1 << 63)
	}
	x, ok := inv64(max(u64))
	testing.expect(t, ok && x == max(u64))
	for r in ([6]i64{1, 2, 3, 65_535, 1 << 22, 3_037_000_499}) {
		testing.expect(t, isqrt_floor(r * r) == r && isqrt_floor(r * r - 1) == r - 1 && isqrt_ceil(r * r) == r && isqrt_ceil(r * r + 1) == r + 1)
	}
	testing.expect(t, isqrt_floor(0) == 0 && isqrt_ceil(0) == 0 && isqrt_floor(max(i64)) == 3_037_000_499)
}

@(test)
test_genesis_and_zoom_edges :: proc(t: ^testing.T) {
	c := chain_begin()
	out: [4]Hit
	front: [16]Front
	bad := [2]i32{0, 32_768}
	low := [2]i32{min(i32), 0}
	refuse_points := [6]Points{{bad[:], 2, 1}, {low[:], 1, 2}, {bad[:1], 2, 1}, {bad[:1], 1, 0}, {nil, -1, 1}, {nil, 0, 5_000}}
	for p in refuse_points {
		_, r := genesis_build(&c, p)
		refused(t, r)
	}
	one := [2]i32{-32_768, 32_767}
	_, r := genesis_build(&c, {one[:], 2, 1}, 65)
	refused(t, r)
	_, r = genesis_build(&c, {one[:], 2, 1}, 8, 0)
	refused(t, r)

	empty, er := genesis_build(&c, {nil, 0, 3})
	testing.expect(t, er.status == .CERTIFIED_EXACT && len(empty.nodes) == 0)
	z, ok := zoom_topk(&empty, {1, 2, 3}, 4, front[:], out[:])
	testing.expect(t, ok && z.count == 0 && z.unexplored == max(i64))
	tree_destroy(&empty)

	tree, _ := genesis_build(&c, {one[:], 2, 1}, 8, 1) // two leaves of one point
	testing.expect(t, len(tree.nodes) == 3 && tree.addrs[0] != tree.addrs[1])
	f := forest_make(tree)
	defer forest_destroy(&f)
	z, r = forest_query(&c, &f, {32_767}, 1, front[:], out[:])
	testing.expect(t, z.count == 1 && out[0] == {0, 1} && z.pt_evals == 1 && z.unexplored == 65_535 * 65_535)
	z, _ = forest_query(&c, &f, {0}, 9, front[:], out[:])
	testing.expect(t, z.count == 2 && out[0].id == 1 && out[1].id == 0)
	z, r = forest_query(&c, &f, {0}, 0, front[:], out[:])
	testing.expect(t, z.count == 0 && r.status == .CERTIFIED_EXACT)
	_, r = forest_query(&c, &f, {0}, 2, front[:], out[:1]) // no room for two hits
	refused(t, r)
	_, r = forest_query(&c, &f, {0}, 2, front[:2], out[:])
	refused(t, r)
	_, r = forest_query(&c, &f, {40_000}, 2, front[:], out[:])
	refused(t, r)
	_, r = forest_query(&c, &f, {0}, -1, front[:], out[:])
	refused(t, r)
}

@(test)
test_rent_keeps_no_old_credit :: proc(t: ^testing.T) {
	coords: [256]i32
	for &x, i in coords { x = i32(i * 100) }
	c := chain_begin()
	tree, _ := genesis_build(&c, {coords[:], 256, 1}, 8, 8)
	front := make([]Front, len(tree.nodes))
	defer delete(front)
	f := forest_make(tree)
	defer forest_destroy(&f)
	out: [256]Hit
	for i in 0..<1_000 { _, _ = forest_query(&c, &f, {i32(i * 25)}, 2, front, out[:]) }
	testing.expect(t, f.materialized && f.balance == 256)
	addresses := f.tree.addrs[200]
	turns := 0
	for ; f.materialized && turns < 100; turns += 1 { _, _ = forest_query(&c, &f, {0}, 256, front, out[:]) } // nothing can be skipped
	testing.expect(t, turns <= 4 && f.epoch == 2 && f.tree.addrs[200] == addresses && f.tree.nodes == nil)
	z, r := forest_query(&c, &f, {12_345}, 2, front, out[:])
	testing.expect(t, r.status == .DEMATERIALIZED_FALLBACK && r.net_rent_delta == 0 && z.pt_evals == 256 && out[0].id == 123)
}

@(test)
test_grove_edges :: proc(t: ^testing.T) {
	c := chain_begin()
	for bad in ([5]Edge{{0, 0, 1}, {0, 3, 1}, {-1, 0, 1}, {0, 1, 17}, {0, 1, -1}}) {
		e := [1]Edge{bad}
		_, ok := grove_build(e[:], 3, 16)
		testing.expect(t, !ok)
	}
	edges := [5]Edge{{0, 1, 8}, {2, 1, 8}, {2, 0, 0}, {1, 0, 3}, {4, 3, 2}}
	g, ok := grove_build(edges[:], 6, 16)
	defer grove_destroy(&g)
	testing.expect(t, ok)
	path: [6]i32
	w, r := op_witness(&c, &g, 0, 2, path[:]) // seen at depth 0 although the closure implies 8
	testing.expect(t, w.rel == .DIRECT && w.depth == 0 && w.closure == 8 && w.hops == 2 && path[1] == 1 && r.flags == FLAG_CONFLICT && r.status == .CERTIFIED_EXACT)
	w, r = op_witness(&c, &g, 1, 0, path[:])
	testing.expect(t, w.rel == .DIRECT && w.depth == 8 && r.flags == 0)
	w, _ = op_witness(&c, &g, 5, 5, path[:])
	testing.expect(t, w.rel == .CERTIFIED && w.depth == 16 && path[0] == 5)
	_, r = op_witness(&c, &g, 0, 4, path[:])
	testing.expect(t, r.status == .UNRESOLVED && r.rel_kind == .UNRESOLVED)
	_, r = op_witness(&c, &g, 0, 2, path[:2]) // the path needs three places
	refused(t, r)
	refused(t, op_triple(&c, -1, 0, 0))
}

@(test)
test_arrays_need_a_power_of_two :: proc(t: ^testing.T) {
	c := chain_begin()
	x: [12]i64
	refused(t, op_haar(&c, x[:0]))
	refused(t, op_haar(&c, x[:12]))
	x[0] = 5
	testing.expect(t, op_haar(&c, x[:1]).aux_u64 == 0 && x[0] == 5)
	space: [8]i64
	kappa := [3]i64{1, 2, 3}
	_, r := op_chorus(&c, x[:4], kappa[:2], space[:])
	refused(t, r)
	_, r = op_chorus(&c, x[:4], kappa[:], space[:7])
	refused(t, r)
	g, ops, ok := chorus(x[:1], kappa[2:], space[:2])
	testing.expect(t, ok && g[0] == 15 && ops == 1)
	_, _, ok = radial_check(x[:9], 3, kappa[:])
	testing.expect(t, !ok)
}

@(test)
test_summary_refusals_change_nothing :: proc(t: ^testing.T) {
	c := chain_begin()
	values: [256]i32
	for &v, i in values { v = i32(i) }
	s: Summary_Tree
	testing.expect(t, !summary_init(&s, values[:255]) && summary_init(&s, values[:]))
	before := s
	for bad in ([5][3]int{{2, 1, 1}, {0, 0, 0}, {9, 0, 1}, {-1, 0, 1}, {2, 0, 4}}) { refused(t, op_graft(&c, &s, bad[0], u64(bad[1]), u64(bad[2]))) }
	testing.expect(t, s == before)
	_, ok := summary_handle(&s, 3, 8)
	testing.expect(t, !ok)
	refused(t, op_summary(&c, &s, {1, 0}, .SUM))
	refused(t, op_summary(&c, &s, {1, 512}, .SUM))
}

@(test)
test_order_of_equals :: proc(t: ^testing.T) {
	testing.expect(t, sooner({0, 3, 9}, {0, 1, 1}) && !sooner({0, 1, 1}, {0, 3, 9}), "deeper first")
	testing.expect(t, sooner({0, 9, 9}, {1, 9, 1}) && sooner({0, 1, 1}, {0, 1, 2}), "lower bound, then lower number")
	// 0 and 2 seed the groups, and 1 is equally far from both: it joins the left one, which 2 started
	coords := [3]i32{0, 1, 2}
	c := chain_begin()
	tree, _ := genesis_build(&c, {coords[:], 3, 1}, 1, 1)
	defer tree_destroy(&tree)
	testing.expect(t, tree.addrs[0] == 1 && tree.addrs[1] == 0 && tree.addrs[2] == 0)
}

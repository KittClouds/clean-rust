package gates

import ygg "../src"

// One chain through every faculty, refusals included. This is what the snapshot store keeps in the tests.
// Returns false if any receipt is not what it should be.
tour :: proc(j: ^Journal) -> (ok: bool) {
	c := ygg.chain_begin()
	ok = true
	expect :: proc(j: ^Journal, ok: ^bool, r: ygg.Ygg_Receipt_64, status: ygg.Status, result: u64, aux: u64 = 0) {
		keep(j, r)
		ok^ &&= r.status == status && r.result_u64 == result && r.aux_u64 == aux
	}
	expect(j, &ok, ygg.op_depth(&c, 0b0101, 0b1101, 64), .CERTIFIED_EXACT, 3)
	expect(j, &ok, ygg.op_depth(&c, 9, 9, 16), .CERTIFIED_EXACT, 16)
	expect(j, &ok, ygg.op_depth(&c, 256, 0, 8), .REFUSED_DOMAIN, 0)
	expect(j, &ok, ygg.op_join(&c, {0b101, 3}, {0b001, 3}), .CERTIFIED_EXACT, 1, 2)
	expect(j, &ok, ygg.op_depth_radix(&c, 1, 2, 1, 16), .CERTIFIED_EXACT, 0)
	expect(j, &ok, ygg.op_depth_radix(&c, 1, 2, 2, 63), .REFUSED_DOMAIN, 0)
	widths := [4]int{2, 3, 1, 3}
	br, _ := ygg.branching_make(widths[:])
	expect(j, &ok, ygg.op_depth_var(&c, br, 0b01, 0b10001), .CERTIFIED_EXACT, 1)

	keys := [6]u64{0, 1, 5, 5, max(u64), 1 << 63}
	s, _ := ygg.seek_build(keys[:], 64)
	defer ygg.seek_destroy(&s)
	expect(j, &ok, ygg.op_ball_slice(&c, &s, max(u64), 1), .CERTIFIED_EXACT, 2, 6)
	expect(j, &ok, ygg.op_nearest(&c, &s, 5), .CERTIFIED_EXACT, 64, 3 | 2 << 32)
	none, _ := ygg.seek_build(nil, 64)
	expect(j, &ok, ygg.op_nearest(&c, &none, 5), .UNRESOLVED, 0)

	expect(j, &ok, ygg.op_tri(&c, 1, 8), .CERTIFIED_EXACT, 0b1011)
	expect(j, &ok, ygg.op_tri(&c, 0b1011, 8, true), .CERTIFIED_EXACT, 1)
	expect(j, &ok, ygg.op_sibling_swap(&c, 1, 3, 1, 5), .CERTIFIED_EXACT, 5)
	expect(j, &ok, ygg.op_sibling_swap(&c, 1, 3, 1, 0), .REFUSED_DOMAIN, 0)
	expect(j, &ok, ygg.op_ergod(&c, 3, 16), .CERTIFIED_EXACT, 16)
	expect(j, &ok, ygg.op_inv64(&c, 3), .CERTIFIED_EXACT, 0xAAAA_AAAA_AAAA_AAAB)
	expect(j, &ok, ygg.op_inv64(&c, 4), .REFUSED_DOMAIN, 0)
	expect(j, &ok, ygg.op_sqrt64(&c, 25), .CERTIFIED_EXACT, 5)
	expect(j, &ok, ygg.op_sqrt64(&c, 3), .REFUSED_DOMAIN, 0)

	// a hierarchy that pays, and one that cannot
	for world in ([2]World{.Clustered, .All_Identical}) {
		scene := scene_make(world, 8, SEED)
		defer scene_destroy(&scene)
		t, built := ygg.genesis_build(&c, scene.points)
		keep(j, built)
		front := make([]ygg.Front, len(t.nodes))
		defer delete(front)
		f := ygg.forest_make(t)
		defer ygg.forest_destroy(&f)
		out: [TOP]ygg.Hit
		for i in 0..<10 {
			_, r := ygg.forest_query(&c, &f, scene.queries[i * 8:][:8], TOP, front, out[:])
			keep(j, r)
			ok &&= r.status == (.DEMATERIALIZED_FALLBACK if world == .All_Identical && i >= ygg.RENT_WARMUP else .CERTIFIED_EXACT)
		}
		_, r := ygg.forest_query(&c, &f, scene.queries[:7], TOP, front, out[:])
		expect(j, &ok, r, .REFUSED_DOMAIN, 0)
	}

	expect(j, &ok, ygg.op_triple(&c, 8, 8, 0), .CERTIFIED_EXACT, 1, 8)
	edges := [4]ygg.Edge{{0, 1, 8}, {1, 2, 8}, {0, 2, 0}, {2, 3, 5}}
	g, _ := ygg.grove_build(edges[:], 5, 16)
	defer ygg.grove_destroy(&g)
	path: [5]i32
	statuses := [4]ygg.Status{.CERTIFIED_EXACT, .CLOSURE_WITNESSED, .UNRESOLVED, .REFUSED_DOMAIN}
	rels := [4]ygg.Rel_Kind{.DIRECT, .CLOSURE, .UNRESOLVED, .UNRESOLVED}
	for pair, i in ([4][2]int{{0, 2}, {0, 3}, {0, 4}, {0, 9}}) {
		_, r := ygg.op_witness(&c, &g, pair[0], pair[1], path[:])
		keep(j, r)
		ok &&= r.status == statuses[i] && r.rel_kind == rels[i]
	}

	tables: ygg.Aegis_Tables
	ygg.aegis_tables(&tables)
	code := keep(j, ygg.op_protect(&c, 0xBEEF)).result_u64
	expect(j, &ok, ygg.op_recover(&c, &tables, code ~ 0b1000_0000_1000_0001), .CERTIFIED_EXACT, 0xBEEF, 0b1000_0000_1000_0001)
	ok &&= keep(j, ygg.op_recover(&c, &tables, code ~ 0b11_0011)).status == .UNRESOLVED
	expect(j, &ok, ygg.op_recover(&c, &tables, 1 << 43), .REFUSED_DOMAIN, 0)

	x := [8]i64{1, 2, 1, 2, 1, 2, 1, 2}
	ok &&= keep(j, ygg.op_haar(&c, x[:])).aux_u64 == 1
	expect(j, &ok, ygg.op_haar(&c, x[:7]), .REFUSED_DOMAIN, 0)

	values: [256]i32
	for &v, a in values { v = i32(a) - 100 }
	st: ygg.Summary_Tree
	_ = ygg.summary_init(&st, values[:])
	old, _ := ygg.summary_handle(&st, 0, 0)
	expect(j, &ok, ygg.op_summary(&c, &st, old, .SUM), .CERTIFIED_EXACT, 7040)
	keep(j, ygg.op_edit(&c, &st, 3, 1000))
	expect(j, &ok, ygg.op_summary(&c, &st, old, .INTERVAL), .CERTIFIED_EXACT, max(u64) - 99, 1000)
	expect(j, &ok, ygg.op_graft(&c, &st, 2, 1, 3), .CERTIFIED_EXACT, 2, 1)
	expect(j, &ok, ygg.op_summary(&c, &st, old, .SUM), .STALE_EPOCH_REJECTED, 0, 1)
	expect(j, &ok, ygg.op_graft(&c, &st, 2, 1, 1), .REFUSED_DOMAIN, 0)

	f := [4]i64{1, 2, 3, 4}
	kappa := [3]i64{1, 10, 100}
	space: [8]i64
	got, r := ygg.op_chorus(&c, f[:], kappa[:], space[:])
	keep(j, r)
	ok &&= got[0] == 100 + 30 + 6 && got[3] == 400 + 20 + 4
	_, r = ygg.op_chorus(&c, f[:3], kappa[:], space[:])
	expect(j, &ok, r, .REFUSED_DOMAIN, 0)

	root := ygg.YGG_ORIGIN
	for receipt, i in j.items[:j.len] {
		ok &&= ygg.receipt_verify(receipt, root) && int(receipt.seq) == i
		root = receipt.origin_root
	}
	return ok
}

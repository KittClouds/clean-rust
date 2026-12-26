package ferryman

import "core:testing"

// Refusals, extremes and small cases worked out by hand. The gates cover the rest against slower methods.

@(private = "file")
fresh :: proc(n: int, forbidden: []u64 = nil) -> (s: State) {
	assert(state_init(&s, n, forbidden))
	return s
}

@(test)
test_sizes :: proc(t: ^testing.T) {
	s: State
	testing.expect(t, !state_init(&s, 0) && !state_init(&s, 65) && !state_init(&s, 2, {0}))
	c := chain_begin()
	testing.expect_value(t, op_lapjv(&c, &s, nil).status, Status.REFUSED_CAPACITY)
	s = fresh(1)
	r := op_lapjv(&c, &s, {min(i32)})
	testing.expect(t, r.status == .OK_EXACT && r.objective_i64 == i64(min(i32)) && r.state_epoch == 1)
	s = fresh(1, {1}) // nothing is allowed
	r = op_lapjv(&c, &s, {0})
	testing.expect(t, r.status == .REFUSED_INFEASIBLE && r.hall_left_mask_u64 == 1 && r.hall_right_mask_u64 == 0)
	s = fresh(2)
	short: [1]u8
	before := s
	testing.expect_value(t, op_lapjv(&c, &s, {1, 2, 3, 4}, short[:]).status, Status.UNRESOLVED_CORRESPONDENCE)
	testing.expect(t, s == before)
}

@(test)
test_full_size_at_both_ends_of_i32 :: proc(t: ^testing.T) {
	c := chain_begin()
	cost: [MAX_N * MAX_N]i32 = max(i32)
	for i in 0..<MAX_N { cost[i * MAX_N + (i * 5 + 3) & 63] = min(i32) }
	s := fresh(MAX_N)
	for r in ([4]Ferryman_Receipt_64{op_lapjv(&c, &s, cost[:]), op_current_jv(&c, &s, cost[:]), op_auction(&c, &s, cost[:]), op_rent_auction_repair(&c, &s, cost[:])}) {
		testing.expect(t, r.status == .OK_EXACT && r.objective_i64 == 64 * i64(min(i32)))
	}
	for i in 0..<MAX_N { testing.expect_value(t, int(s.row_assign[i]), (i * 5 + 3) & 63) }
}

@(test)
test_a_refusal_changes_nothing :: proc(t: ^testing.T) {
	c := chain_begin()
	cost := [4]i32{1, 5, 4, 2}
	s := fresh(2)
	_ = op_lapjv(&c, &s, cost[:])
	before := s
	testing.expect_value(t, op_auction(&c, &s, cost[:], budget = 0).status, Status.REFUSED_BUDGET)
	testing.expect_value(t, op_lapjv(&c, &s, cost[:3]).status, Status.REFUSED_CAPACITY)
	testing.expect_value(t, op_auction(&c, &s, []i64{1, 2, 3, min(i64)}).status, Status.REFUSED_OVERFLOW)
	testing.expect(t, s == before)
}

@(test)
test_warm_start_after_an_edge_is_taken_away :: proc(t: ^testing.T) {
	c := chain_begin()
	cost := [9]i32{0, 9, 9, 9, 0, 9, 9, 9, 0}
	for auction in ([2]bool{false, true}) {
		s := fresh(3)
		_ = op_lapjv(&c, &s, cost[:])
		s.forbidden_mask[1] = 0b010
		r := op_rent_auction_repair(&c, &s, cost[:]) if auction else op_current_jv(&c, &s, cost[:])
		testing.expect(t, r.objective_i64 == 18 && s.row_assign[1] != 1)
	}
}

@(test)
test_warm_start_from_auction_prices :: proc(t: ^testing.T) {
	c := chain_begin()
	cost := [9]i32{4, 1, 4, 2, 0, 5, 3, 2, 2}
	s := fresh(3)
	_ = op_auction(&c, &s, cost[:])
	testing.expect_value(t, s.price_shift, 2)
	r := op_current_jv(&c, &s, cost[:])
	testing.expect(t, r.status == .OK_EXACT && r.objective_i64 == 5 && r.solver_used == .CURRENT_JV && s.price_shift == 0)
	testing.expect(t, min(s.prices[0], s.prices[1], s.prices[2]) == 0)
	// the prices are worth keeping: with the same costs, few rows have to move
	large: [32 * 32]i32
	for &x, i in large { x = i32(mix64(u64(i)) & 1023) }
	s = fresh(32)
	_ = op_auction(&c, &s, large[:])
	r = op_current_jv(&c, &s, large[:], ANY_FREE)
	testing.expectf(t, r.status == .OK_EXACT && r.free_rows_u16 <= 16, "%d rows moved", r.free_rows_u16)
}

@(test)
test_repair_of_a_small_debt :: proc(t: ^testing.T) {
	c := chain_begin()
	cost := [16]i32{7, 3, 9, 5, 2, 8, 6, 4, 9, 1, 3, 8, 5, 6, 2, 7}
	s := fresh(4)
	_ = op_auction(&c, &s, cost[:])
	for &p, j in s.prices[:4] { p += i64(j) * 3 } // less than one cost unit, which is 8, for the next column
	r := op_rent_auction_repair(&c, &s, cost[:])
	testing.expect(t, r.status == .OK_EXACT && r.solver_used == .AUCTION)
	for i in 0..<4 { // every row is within 1 of its best offer again
		best := max(i64)
		for j in 0..<4 { best = min(best, i64(cost[i * 4 + j]) << s.price_shift + s.prices[j]) }
		testing.expect(t, i64(cost[i * 4 + int(s.row_assign[i])]) << s.price_shift + s.prices[s.row_assign[i]] <= best + 1)
	}
}

@(test)
test_admission_of_a_warm_start :: proc(t: ^testing.T) {
	c := chain_begin()
	cost, moved: [64]i32
	for i in 0..<8 { for j in 0..<8 { cost[i * 8 + j], moved[i * 8 + j] = 0 if i == j else 50, 0 if i == j ~ 1 else 50 } }
	s := fresh(8)
	_ = op_lapjv(&c, &s, cost[:])
	warm := s
	r := op_current_jv(&c, &warm, moved[:]) // more than 6 of 8 rows are broken
	testing.expect(t, r.solver_used == .LAPJV && r.flags == FLAG_COLD && r.free_rows_u16 == 7 && r.objective_i64 == 0)
	warm = s
	r = op_current_jv(&c, &warm, moved[:], ANY_FREE)
	testing.expect(t, r.solver_used == .CURRENT_JV && r.flags == 0 && r.objective_i64 == 0)
	testing.expect_value(t, r.free_rows_u16, 7) // the old duals still hold for one row
	testing.expect_value(t, r.bids_or_augs_u32, 7)
	warm = s
	r = op_rent_auction_repair(&c, &warm, moved[:])
	testing.expect(t, r.solver_used == .LAPJV && r.flags == FLAG_COLD && r.objective_i64 == 0)
	r = op_rent_auction_repair(&c, &warm, moved[:])
	testing.expect(t, r.solver_used == .AUCTION && r.bids_or_augs_u32 == 0 && r.evals_u32 == 64) // only the scan
}

@(test)
test_certificate_refuses_what_is_wrong :: proc(t: ^testing.T) {
	cost := [4]i32{1, 5, 4, 2}
	none := [2]u64{}
	good := certify(cost[:], 2, none[:], {0, 1}, {1, 2}, {0, 0})
	testing.expect(t, good.proven && good.objective == 3 && good.ambiguous == 0)
	testing.expect(t, !certify(cost[:], 2, none[:], {1, 0}, {1, 2}, {0, 0}).proven) // not the cheapest
	testing.expect(t, !certify(cost[:], 2, none[:], {0, 0}, {1, 2}, {0, 0}).proven)
	testing.expect(t, !certify([]i32{1, 5, 1, 5}, 2, none[:], {0, 0}, {1, 1}, {0, 0}).proven) // column 0 twice, at the price the duals give
	testing.expect(t, !certify(cost[:], 2, none[:], {0, 1}, {0, 2}, {0, 0}).proven) // duals add up to less
	testing.expect(t, !certify(cost[:], 2, none[:], {1, 0}, {4, 5}, {0, 0}).proven) // duals above the costs
	testing.expect(t, !certify(cost[:], 2, {1, 0}, {0, 1}, {1, 2}, {0, 0}).proven)  // a forbidden edge
	for far in ([4]i64{1 << 62, -(1 << 62), max(i64), min(i64)}) { // adds up to the cost, but not safely
		testing.expect(t, !certify([]i32{0}, 1, none[:1], {0}, {far}, {-far}).proven && !certify([]i64{far}, 1, none[:1], {0}, {far}, {0}).proven)
	}
	testing.expect(t, certify([]i64{1 << 61}, 1, none[:1], {0}, {1 << 61}, {0}).proven)
	u, v: [2]i64
	testing.expect(t, !exact_duals(cost[:], 2, none[:], {1, 0}, u[:], v[:]))
	testing.expect(t, exact_duals(cost[:], 2, none[:], {0, 1}, u[:], v[:]))
	testing.expect(t, !hall_holds(2, none[:], 0b11, 0b01) && !hall_holds(2, none[:], 0b11, 0b11) && !hall_holds(2, none[:], 0b01, 0b11) && !hall_holds(1, none[:], 0b10, 0))
}

@(test)
test_long_cycle :: proc(t: ^testing.T) { // one cycle through all 64 rows, and a tail that leads into it
	next: [MAX_N]u64
	a, b: [MAX_N]u8
	for i in 0..<MAX_N {
		next[i] = bit((i + 1) & 63)
		a[i] = u8(i)
	}
	testing.expect_value(t, on_cycles(&next, MAX_N), max(u64))
	testing.expect(t, other_optimum(&next, a[:], 5, b[:]))
	for i in 0..<MAX_N { testing.expect_value(t, int(b[i]), (i + 1) & 63) }
	next[63] = bit(60)
	testing.expect_value(t, on_cycles(&next, MAX_N), u64(0xF) << 60)
	testing.expect(t, !other_optimum(&next, a[:], 5, b[:]))
	next[63] = 0
	testing.expect_value(t, on_cycles(&next, MAX_N), 0)
}

@(test)
test_partial_edges :: proc(t: ^testing.T) {
	c := chain_begin()
	out: Partial
	r := op_partial(&c, nil, nil, {4, 5}, &out)
	testing.expect(t, r.status == .OK_EXACT && r.objective_i64 == 9 && out.created == 0b11)
	r = op_partial(&c, nil, {4, 5}, nil, &out)
	testing.expect(t, r.status == .OK_EXACT && r.objective_i64 == 9 && out.destroyed == 0b11)
	testing.expect_value(t, op_partial(&c, nil, nil, nil, &out).status, Status.REFUSED_CAPACITY)
	r = op_partial(&c, {1}, {9}, {9}, &out, {1}) // the only edge is not allowed
	testing.expect(t, r.objective_i64 == 18 && out.destroyed == 1 && out.created == 1)
	big: [33 * 32]i32
	testing.expect_value(t, op_partial(&c, big[:], big[:33], big[:32], &out).status, Status.REFUSED_CAPACITY)
}

@(test)
test_flow_edges :: proc(t: ^testing.T) {
	c := chain_begin()
	f := new(Flow)
	defer free(f)
	r := op_estuary(&c, {0, 0}, {0}, {1, 2}, f)
	testing.expect(t, r.status == .OK_EXACT && r.objective_i64 == 0)
	r = op_estuary(&c, {max(i64)}, {max(i64)}, {1}, f)
	testing.expect(t, r.status == .OK_EXACT && r.objective_i64 == max(i64) && r.bids_or_augs_u32 == 1)
	testing.expect_value(t, op_estuary(&c, {1}, {1}, {1, 2}, f).status, Status.REFUSED_CAPACITY)
	testing.expect_value(t, op_estuary(&c, nil, nil, nil, f).status, Status.REFUSED_CAPACITY)
	// a plan that is not the cheapest has a cycle, and its certificate fails
	cost := [4]i32{1, 5, 4, 2}
	testing.expect(t, flow_has_negative_cycle(cost[:], 2, 2, {0, 3, 3, 0}) && !flow_has_negative_cycle(cost[:], 2, 2, {3, 0, 0, 3}))
	_ = op_estuary(&c, {3, 3}, {3, 3}, cost[:], f)
	f.amount[0], f.amount[1], f.amount[2], f.amount[3] = 0, 3, 3, 0
	f.from[0], f.from[1] = 2, 1
	_, ok := flow_certify({3, 3}, {3, 3}, cost[:], f)
	testing.expect(t, !ok)
}

@(test)
test_tide_edges :: proc(t: ^testing.T) {
	c := chain_begin()
	tide := new(Tide)
	defer free(tide)
	moves: [8]Move
	testing.expect_value(t, op_relocate(&c, tide, .SUPPLY, 0, 0, 0).status, Status.REFUSED_CAPACITY) // never set up
	_, r := op_plan(&c, tide, moves[:])
	testing.expect_value(t, r.status, Status.REFUSED_CAPACITY)
	testing.expect_value(t, op_tide_init(&c, tide, 1, {0, 0, 1, -1}, {1, 0}, {0, 1}).status, Status.REFUSED_CAPACITY)
	testing.expect_value(t, op_tide_init(&c, tide, 1, {0, 0, 1, 1}, {-1, 1}, {0, 0}).status, Status.REFUSED_CAPACITY)
	testing.expect_value(t, op_tide_init(&c, tide, 1, {0, 0, 1, 1}, {1 << 62, 0}, {0, 1 << 62}).status, Status.REFUSED_OVERFLOW)
	testing.expect_value(t, op_tide_init(&c, tide, 11, nil, nil, nil).status, Status.REFUSED_CAPACITY)
	r = op_tide_init(&c, tide, 1, {0, 0, 3, 4}, {6, 0}, {0, 6})
	testing.expect_value(t, r.objective_i64, 42)
	for bad in ([4][3]int{{0, 2, 1}, {-1, 0, 1}, {0, 1, 7}, {0, 1, -1}}) {
		testing.expect_value(t, op_relocate(&c, tide, .SUPPLY, bad[0], bad[1], i64(bad[2])).status, Status.REFUSED_CAPACITY)
	}
	_, r = op_plan(&c, tide, moves[:3])
	testing.expect_value(t, r.status, Status.REFUSED_CAPACITY)
	testing.expect(t, tide.epoch == 1 && tide.work == 42)
}

@(test)
test_receipt_chain :: proc(t: ^testing.T) {
	c := chain_begin()
	s := fresh(1)
	r := op_lapjv(&c, &s, {3})
	testing.expect(t, receipt_verify(r, FERRYMAN_ORIGIN) && c.root == r.origin_root)
	raw := transmute([64]u8)r
	for i in 0..<64 {
		if i >= 60 && i < 62 { continue } // enums; the snapshot test covers them
		damaged := raw
		damaged[i] ~= 1
		testing.expectf(t, !receipt_verify(transmute(Ferryman_Receipt_64)damaged, FERRYMAN_ORIGIN), "byte %d", i)
	}
}

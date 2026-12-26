package gates

import fm "../src"

Journal :: struct {
	items: [64]fm.Ferryman_Receipt_64,
	len:   int,
	ok:    bool,
}

// One chain through every operation and every status. This is what the snapshot store keeps in the tests.
// Returns false if any receipt is not what it should be.
tour :: proc(j: ^Journal) -> bool {
	c := fm.chain_begin()
	j^ = {ok = true}
	expect :: proc(j: ^Journal, r: fm.Ferryman_Receipt_64, status: fm.Status, objective: i64, solver: fm.Solver, unsure: u64 = 0, left: u64 = 0, right: u64 = 0) {
		j.items[j.len] = r
		j.len += 1
		j.ok &&= r.status == status && r.objective_i64 == objective && r.solver_used == solver
		j.ok &&= r.ambiguous_mask_u64 == unsure && r.hall_left_mask_u64 == left && r.hall_right_mask_u64 == right
	}
	s: fm.State
	cost := [9]i32{4, 1, 4, 2, 0, 5, 3, 2, 2}
	_ = fm.state_init(&s, 3)
	_, asked := fm.op_partner(&c, &s, 0)
	expect(j, asked, .UNRESOLVED_CORRESPONDENCE, 0, .CURRENT_JV)
	expect(j, fm.op_lapjv(&c, &s, cost[:]), .OK_EXACT, 5, .LAPJV)
	column: int
	column, asked = fm.op_partner(&c, &s, 0)
	expect(j, asked, .OK_EXACT, 5, .CURRENT_JV)
	j.ok &&= column == 1
	expect(j, fm.op_auction(&c, &s, cost[:]), .OK_EXACT, 5, .AUCTION)
	expect(j, fm.op_auction(&c, &s, cost[:], .JACOBI), .OK_EXACT, 5, .AUCTION)
	cost[1] = 2 // rows 0 and 1 can now trade columns 0 and 1
	expect(j, fm.op_current_jv(&c, &s, cost[:]), .OK_EXACT_MULTIPLE_OPTIMA, 6, .CURRENT_JV, 0b011)
	_, asked = fm.op_partner(&c, &s, 1)
	expect(j, asked, .UNRESOLVED_CORRESPONDENCE, 0, .CURRENT_JV, 0b011)
	_, asked = fm.op_partner(&c, &s, 3)
	expect(j, asked, .REFUSED_CAPACITY, 0, .CURRENT_JV)
	cost[8] = 3 // and now giving column 2 to row 0 costs no more either
	expect(j, fm.op_rent_auction_repair(&c, &s, cost[:]), .OK_EXACT_MULTIPLE_OPTIMA, 7, .AUCTION, 0b111)
	expect(j, fm.op_rent_auction_repair(&c, &s, cost[:], {max_invalid = -1}), .OK_EXACT_MULTIPLE_OPTIMA, 7, .LAPJV, 0b111)
	expect(j, fm.op_current_jv(&c, &s, cost[:], -1), .OK_EXACT_MULTIPLE_OPTIMA, 7, .LAPJV, 0b111)
	expect(j, fm.op_auction(&c, &s, cost[:], budget = 2), .REFUSED_BUDGET, 0, .AUCTION)
	huge := [9]i64{0 = 1 << 62}
	expect(j, fm.op_auction(&c, &s, huge[:]), .REFUSED_OVERFLOW, 0, .AUCTION)
	expect(j, fm.op_lapjv(&c, &s, cost[:8]), .REFUSED_CAPACITY, 0, .LAPJV)
	s.forbidden_mask[0], s.forbidden_mask[2] = 0b110, 0b110 // both only column 0
	expect(j, fm.op_current_jv(&c, &s, cost[:]), .REFUSED_INFEASIBLE, 0, .CURRENT_JV, 0, 0b101, 0b001)

	out: fm.Partial
	expect(j, fm.op_partial(&c, {1, 9, 9, 9}, {5, 5}, {3, 3}, &out), .OK_EXACT, 9, .LAPJV)
	j.ok &&= out.row_to[0] == 0 && out.destroyed == 2 && out.created == 2
	expect(j, fm.op_partial(&c, {1, 9, 9, 8}, {5, 5}, {3, 3}, &out), .OK_EXACT_MULTIPLE_OPTIMA, 9, .LAPJV, 0b10)

	f := new(fm.Flow)
	defer free(f)
	expect(j, fm.op_estuary(&c, {30, 20}, {10, 25, 15}, {8, 6, -10, 9, 12, 13}, f), .OK_EXACT, 150, .ESTUARY_FLOW)
	expect(j, fm.op_estuary(&c, {1, 1}, {1, 1}, {1, 2, 3, 4}, f), .OK_EXACT_MULTIPLE_OPTIMA, 5, .ESTUARY_FLOW, 0b11)
	expect(j, fm.op_estuary(&c, {30, 20}, {10, 25, 16}, {8, 6, 10, 9, 12, 13}, f), .REFUSED_UNBALANCED, 0, .ESTUARY_FLOW)

	t := new(fm.Tide)
	defer free(t)
	expect(j, fm.op_tide_init(&c, t, 2, {0, 0, 1, 1, 10, 10, 10, 10}, {5, 0, 0, 0}, {0, 0, 0, 5}), .OK_EXACT, 110, .TREE_TIDE)
	expect(j, fm.op_relocate(&c, t, .SUPPLY, 0, 1, 2), .OK_EXACT, 106, .TREE_TIDE)
	moves: [8]fm.Move
	plan, r := fm.op_plan(&c, t, moves[:])
	expect(j, r, .OK_EXACT, 106, .TREE_TIDE)
	j.ok &&= len(plan) == 2
	expect(j, fm.op_relocate(&c, t, .DEMAND, 0, 1, 1), .REFUSED_CAPACITY, 0, .TREE_TIDE)
	expect(j, fm.op_tide_init(&c, t, 0, {0, 0}, {1}, {2}), .REFUSED_UNBALANCED, 0, .TREE_TIDE)
	return j.ok
}

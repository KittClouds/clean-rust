package aeon_forge_a003

import "core:mem"
import "core:testing"

@(test)
test_af3_struct_layouts :: proc(t: ^testing.T) {
	testing.expect(t, size_of(Expr_Node_16) == 16 && align_of(Expr_Node_16) == 16)
	testing.expect(t, size_of(Macro_Template_64) == 64 && align_of(Macro_Template_64) == 64)
	testing.expect(t, size_of(Search_Gauge_16) == 16 && align_of(Search_Gauge_16) == 16)
}

@(test)
test_af3_exact_cert_soundness :: proc(t: ^testing.T) {
	bank := af3_build_macro_bank()
	// True AST for eq_ab (fn=24): ~(A ^ B) = XOR(XOR(A, B), 1)
	ok_ast: Frozen_AST
	ok_ast.nodes[0] = {op = .Atom, arg0 = ATOM_A}
	ok_ast.nodes[1] = {op = .Atom, arg0 = ATOM_B}
	ok_ast.nodes[2] = {op = .Atom, arg0 = ATOM_ONES}
	ok_ast.nodes[3] = {op = .Xor, arity = 2, arg0 = 0, arg1 = 1}
	ok_ast.nodes[4] = {op = .Xor, arity = 2, arg0 = 3, arg1 = 2}
	ok_ast.count = 5; ok_ast.root = 4
	k1, r1 := af3_certify_exact(&ok_ast, 24, bank[:])
	testing.expect(t, k1 == .Exact_Certified && r1 == 4)

	// True AST for d2_a (fn=23): M_D2(A)
	d2_ast: Frozen_AST
	d2_ast.nodes[0] = {op = .Atom, arg0 = ATOM_A}
	d2_ast.nodes[1] = {op = .D2, arity = 1, arg0 = 0}
	d2_ast.count = 2; d2_ast.root = 1
	k2, r2 := af3_certify_exact(&d2_ast, 23, bank[:])
	testing.expect(t, k2 == .Exact_Certified && r2 == 4)

	// False AST for fn=23: M_D3(A) must produce Counterexample!
	bad_ast: Frozen_AST
	bad_ast.nodes[0] = {op = .Atom, arg0 = ATOM_A}
	bad_ast.nodes[1] = {op = .D3, arity = 1, arg0 = 0}
	bad_ast.count = 2; bad_ast.root = 1
	k3, _ := af3_certify_exact(&bad_ast, 23, bank[:])
	testing.expect(t, k3 == .Counterexample)

	// Spurious shift-constant edge case: S1(S1(S1(ONES))) != S1(S1(ONES)) at t=2 (zero-fill boundary)!
	sc_ast: Frozen_AST
	sc_ast.nodes[0] = {op = .Atom, arg0 = ATOM_ONES}
	sc_ast.nodes[1] = {op = .S1, arity = 1, arg0 = 0}
	sc_ast.nodes[2] = {op = .S1, arity = 1, arg0 = 1}
	sc_ast.nodes[3] = {op = .S1, arity = 1, arg0 = 2}
	sc_ast.nodes[4] = {op = .Xor, arity = 2, arg0 = 2, arg1 = 3}
	sc_ast.nodes[5] = {op = .Xor, arity = 2, arg0 = 4, arg1 = 0}
	sc_ast.count = 6; sc_ast.root = 5
	// At t=3 this equals ONES (1^1^1=1), at t=2 it equals 1^0^1=0!
	k4, _ := af3_certify_exact(&sc_ast, 4, bank[:])
	testing.expect(t, k4 == .Counterexample)
}

@(test)
test_af3_mode_p_and_zero_warm_alloc :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	alloc := mem.tracking_allocator(&track)

	arena: Search_Arena
	search_arena_init(&arena, alloc)
	defer search_arena_destroy(&arena, alloc)

	e3 := af3_make_env3(20261220, 0)
	t0 := task_truth(24, {e3.w[0][0], e3.w[1][0], e3.w[2][0], e3.w[3][0], e3.w[4][0], e3.w[5][0]}) & VALID_MASK
	t1 := task_truth(24, {e3.w[0][1], e3.w[1][1], e3.w[2][1], e3.w[3][1], e3.w[4][1], e3.w[5][1]}) & VALID_MASK
	t2 := task_truth(24, {e3.w[0][2], e3.w[1][2], e3.w[2][2], e3.w[3][2], e3.w[4][2], e3.w[5][2]}) & VALID_MASK

	cfg := Search_Cfg{
		weights = {6, 6, 9, 6, 6, 9}, w_core = 4, horizon = 48, budget = B_MODE_P,
		rank_comm = true, pull_delay_up = true, full32_dedup = true, pop_time_win = true,
	}
	so := af3_search(&arena, e3, t0, t1, t2, &cfg)
	testing.expect(t, so.ok && so.win_cost == 6 && af3_ast_used_mask(&so.ast) != 0)
	ck, _ := af3_certify_exact(&so.ast, 24, arena.bank[:])
	testing.expect(t, ck == .Exact_Certified)

	// 256 warm search cycles => 0 allocs, 0 reallocs, 0 bytes!
	c0 := track.total_allocation_count
	b0 := track.total_memory_allocated
	for _ in 0..<256 {
		_ = af3_search(&arena, e3, t0, t1, t2, &cfg)
	}
	testing.expect(t, track.total_allocation_count == c0)
	testing.expect(t, track.total_memory_allocated == b0)
	testing.expect(t, len(track.bad_free_array) == 0)
}

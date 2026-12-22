package warper_lab

import "core:mem"
import "core:testing"

@(test)
test_wl_struct_abi :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Transport_Law_4), 4)
	testing.expect_value(t, align_of(Transport_Law_4), 4)
	testing.expect_value(t, size_of(Transport_Table_64), 64)
	testing.expect_value(t, align_of(Transport_Table_64), 64)
	testing.expect_value(t, size_of(Warper_Capsule_128), 128)
	testing.expect_value(t, align_of(Warper_Capsule_128), 64)
}

@(test)
test_wl_stage3_seam_and_transport :: proc(t: ^testing.T) {
	ws := new(WL_Math_WS)
	defer free(ws)
	wl_build_math_ws(ws)

	testing.expect_value(t, ws.guard_cnt, 275)
	testing.expect_value(t, ws.r2_cnt, 41)
	testing.expect_value(t, ws.deep_and_cnt, 120)
	testing.expect_value(t, ws.deep_xnor_cnt, 120)
	testing.expect_value(t, ws.deep_or_cnt, 120)
	testing.expect_value(t, ws.deep_comp_cnt, 120)
	testing.expect_value(t, ws.deep_lit_cnt, 60)

	rep := wl_discover_transport(ws)
	// Exact mathematical resolution of the owner's pi_AND / pi_OR seam catch
	testing.expect(t, rep.seam.pi_and_preserves_and_raw, "pi_AND preserves AND raw")
	testing.expect(t, rep.seam.pi_and_preserves_or_raw, "pi_AND preserves OR raw")
	testing.expect(t, rep.seam.pi_and_preserves_xor_raw, "pi_AND preserves XOR raw")
	testing.expect(t, !rep.seam.pi_and_preserves_not_raw, "pi_AND does NOT preserve NOT raw")
	testing.expect(t, !rep.seam.pi_or_preserves_xor_raw, "pi_OR does NOT preserve XOR raw")
	testing.expect(t, rep.seam.pi_or_preserves_and_raw, "pi_OR preserves AND raw")
	testing.expect(t, rep.seam.pi_or_preserves_or_raw, "pi_OR preserves OR raw")
	testing.expect(t, !rep.seam.pi_or_preserves_not_raw, "pi_OR does NOT preserve NOT raw")

	testing.expect(t, rep.all_16_ok, "all 16 (proj, op) transport laws discovered")
	testing.expect_value(t, rep.tv32k_errs, 0)
	// Relative complement under pi_AND must be g ^ u (cost 1)
	testing.expect_value(t, rep.table.laws[int(Proj_Kind.Pi_And)][int(Bool_Op.Not)].comb, Comb_ID.G_Xor_U)
	// Transported XOR under pi_OR must be (u ^ v) | g (cost 2)
	testing.expect_value(t, rep.table.laws[int(Proj_Kind.Pi_Or)][int(Bool_Op.Xor)].comb, Comb_ID.Xor_Join_G)
	// XNOR and IMP survive raw under pi_OR
	testing.expect_value(t, rep.table.laws[int(Proj_Kind.Pi_Or)][int(Bool_Op.Xnor)].raw_survived, u8(1))
	testing.expect_value(t, rep.table.laws[int(Proj_Kind.Pi_Or)][int(Bool_Op.Imp)].raw_survived, u8(1))
}

@(test)
test_wl_stage4_and_zero_warm_alloc :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	ws := new(WL_Math_WS)
	defer free(ws)
	wl_build_math_ws(ws)
	disc := wl_discover_transport(ws)
	s4 := wl_run_stage4(ws, &disc.table)

	testing.expect_value(t, s4.deep_and.solved, 120)
	testing.expect_value(t, s4.deep_and.recover_errors, 0)
	testing.expect_value(t, s4.deep_xnor.solved, 120)
	testing.expect_value(t, s4.deep_xnor.recover_errors, 0)
	testing.expect_value(t, s4.deep_or_dual.solved, 120)
	testing.expect_value(t, s4.deep_or_dual.recover_errors, 0)
	testing.expect_value(t, s4.deep_comp.solved, 120)
	testing.expect_value(t, s4.deep_comp.recover_errors, 0)
	testing.expect_value(t, s4.deep_lit.solved, 0)
	testing.expect_value(t, s4.deep_or_with_pi_and_fail, 120)
	testing.expect_value(t, s4.deep_or_with_raw_xor_fail, 120)

	// 256 warm cycles must perform 0 heap allocations / 0 bytes
	c0 := track.total_allocation_count
	b0 := track.total_memory_allocated
	sink: u64 = 0
	for _ in 0..<256 {
		d := wl_discover_transport(ws)
		r := run_suite(ws, "warm", ws.deep_xnor[:4], &d.table, .Pi_And, true, false, false)
		sink += u64(r.solved) + u64(d.search_ops)
	}
	testing.expect(t, sink > 0, "sink alive")
	testing.expect_value(t, track.total_allocation_count - c0, i64(0))
	testing.expect_value(t, track.total_memory_allocated - b0, i64(0))
	testing.expect_value(t, len(track.bad_free_array), 0)
}

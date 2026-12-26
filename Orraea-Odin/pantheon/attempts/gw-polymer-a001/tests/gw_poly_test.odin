package pantheon_gw_polymer_tests

import "core:mem"
import "core:testing"
import gwp "../src"
import gw "../../../../glasswing-tempest-a002/src"

@(test)
test_gwp_abi_and_struct_sizes :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(gwp.Gw_Poly_Receipt_64), 64)
	testing.expect_value(t, align_of(gwp.Gw_Poly_Receipt_64), 64)
	testing.expect(t, size_of(gw.GW_BoolTensor12) > 0, "GW_BoolTensor12 size > 0")
	testing.expect(t, size_of(gw.GW_SupportLut6) > 0, "GW_SupportLut6 size > 0")
	testing.expect(t, size_of(gwp.Gw_Series_Stage) > size_of(gw.GW_SupportLut6), "Gw_Series_Stage wraps GW_SupportLut6")
	testing.expect(t, size_of(gwp.Gw_Fano_Lattice) > 0, "Gw_Fano_Lattice size > 0")
}

@(test)
test_gwp_pair_coverage_exact :: proc(t: ^testing.T) {
	c_oct, t_oct := gwp.gwp_cov_octant_2x2x2()
	testing.expect_value(t, c_oct, u32(224))
	testing.expect_value(t, t_oct, u32(2016))

	c_ax, t_ax := gwp.gwp_cov_axis_slice_4x4x4()
	testing.expect_value(t, c_ax, u32(1152))
	testing.expect_value(t, t_ax, u32(2016))

	c_st, t_st := gwp.gwp_cov_steiner11()
	testing.expect_value(t, c_st, u32(2016))
	testing.expect_value(t, t_st, u32(2016))

	c_py, t_py := gwp.gwp_cov_pyramid3()
	testing.expect_value(t, c_py, u32(708))
	testing.expect_value(t, t_py, u32(1540))

	c_fn, t_fn := gwp.gwp_cov_fano7()
	testing.expect_value(t, c_fn, u32(1540))
	testing.expect_value(t, t_fn, u32(1540))
}

@(test)
test_gwp_conflict_gate_math :: proc(t: ^testing.T) {
	st: gwp.Gw_Series_Stage
	vars := [6]u8{0, 1, 2, 3, 4, 5}
	gw.gw_lut6_init_support(&st.lut, vars[:], 6)
	// Row 0: 80% majority at 10% noise -> bal = 6, cnt = 10
	k := gw.gw_lut6_key(&st.lut, 0)
	st.lut.bal[k] = 6
	st.cnt[k] = 10
	testing.expect(t, !gwp.gwp_stage_row_conflict(&st, 0, false), "1/2 gate must NOT escalate bal=6, cnt=10")
	testing.expect(t, gwp.gwp_stage_row_conflict(&st, 0, true), "7/8 strict gate MUST escalate bal=6, cnt=10")

	// Exact tie: bal = 0, cnt = 10 -> both must escalate
	st.lut.bal[k] = 0
	st.cnt[k] = 10
	testing.expect(t, gwp.gwp_stage_row_conflict(&st, 0, false), "1/2 gate must escalate tie")
	testing.expect(t, gwp.gwp_stage_row_conflict(&st, 0, true), "7/8 gate must escalate tie")

	// Unseen row: cnt = 0 -> both must escalate
	st.cnt[k] = 0
	testing.expect(t, gwp.gwp_stage_row_conflict(&st, 0, false), "unseen row must escalate")
}

@(test)
test_gwp_zero_warm_allocs_10k :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	cs: gwp.Gw_Series_Cascade
	gwp.gwp_series_reset(&cs, 2, false)
	vars := [6]u8{0, 1, 2, 3, 4, 5}
	gw.gw_lut6_init_support(&cs.stages[0].lut, vars[:], 6)
	gw.gw_lut6_init_support(&cs.stages[1].lut, vars[:], 6)
	gwp.gwp_stage_observe(&cs.stages[0], 0x15, 1)
	gwp.gwp_stage_observe(&cs.stages[1], 0x15, -1)

	th: gwp.Gw_Poly_Thread
	rec: gwp.Gw_Poly_Receipt_64
	for i in 0 ..< 10_000 {
		x := u32(i) & 0x00FF_FFFF
		_, _ = gwp.gwp_series_predict(&cs, x)
		rec = {}
		rec.allotrope = .SERIES_2_SAFE
		rec.status = .OK_EXACT
		rec.acc_permille = 1000
		gwp.gwp_receipt_seal(&th, &rec)
	}
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, track.total_memory_allocated, i64(0))
	testing.expect_value(t, len(track.bad_free_array), 0)
}

@(test)
test_gwp_receipt_chain_integrity :: proc(t: ^testing.T) {
	th: gwp.Gw_Poly_Thread
	buf: [64 * 4]u8
	for i in 0 ..< 4 {
		rec := gwp.Gw_Poly_Receipt_64{
			allotrope = .FANO_7_2W_APEX,
			status = .OK_EXACT,
			acc_permille = 1000,
			n_tiles = 8,
			input_bits = 56,
		}
		gwp.gwp_receipt_seal(&th, &rec)
		mem.copy(&buf[i * 64], &rec, 64)
	}
	ok, root, count := gwp.gwp_verify_chain_bytes(buf[:])
	testing.expect(t, ok, "clean chain verifies")
	testing.expect_value(t, count, 4)
	testing.expect_value(t, root, th.root)

	// Flip a single byte -> must fail
	buf[100] ~= 0x01
	ok2, _, _ := gwp.gwp_verify_chain_bytes(buf[:])
	testing.expect(t, !ok2, "tampered chain must fail")
}

@(test)
test_gwp_permille_helper :: proc(t: ^testing.T) {
	testing.expect_value(t, gwp.gwp_permille(0, 100), u32(0))
	testing.expect_value(t, gwp.gwp_permille(100, 100), u32(1000))
	testing.expect_value(t, gwp.gwp_permille(1, 2), u32(500))
	testing.expect_value(t, gwp.gwp_permille(2047, 2048), u32(999))
	testing.expect_value(t, gwp.gwp_permille(15, 64), u32(234))
	testing.expect_value(t, gwp.gwp_permille(5, 0), u32(0))
}

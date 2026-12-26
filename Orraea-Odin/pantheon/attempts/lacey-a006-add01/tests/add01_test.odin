package lacey_a006_add01_tests

import "core:mem"
import "core:testing"
import a1 "../src"
import z2 "../../zeta-a002/zeta_tile_a002/src"

@(test)
test_zeta_a002_three_kernels_live_and_separated :: proc(t: ^testing.T) {
	// Kernel 1: zeta_arith_core
	ct: z2.Char_Tables; vt: z2.Val_Tables
	z2.char_tables_init(&ct); z2.val_tables_init(&vt)
	f := z2.char_fp_v3_barrett_lut(18480, &ct)
	v := z2.val_vec_v2_exact_inv(18480, &vt)
	testing.expect(t, z2.val_vec_is_complete(v), "18480 smooth in val_16")
	testing.expect_value(t, f.zero_mask, u64(0x0f))

	// Kernel 2: zeta_observer (hierarchical M02 Rx_Class resolves cleanly!)
	ot: z2.Obs_Tables; z2.obs_tables_init(&ot)
	n := 64
	origins := make([]u64, n); codes := make([]u8, z2.OBS_FEAT_COUNT * n); b_idx := make([]u32, n); rxs := make([]u8, n)
	defer delete(origins); defer delete(codes); defer delete(b_idx); defer delete(rxs)
	for i := 0; i < n; i += 1 {
		origins[i] = u64(i + 1)
		rxs[i] = a1.m02_rx_class_of(origins[i], &ct, &vt, true)
	}
	ws := z2.Obs_Workspace{n = n, origins = origins, feat_codes = codes, b_idx = b_idx}
	z2.obs_workspace_populate(&ws, &ct, &vt)
	for ti := 0; ti < n; ti += 1 {
		rh := a1.m02_run_query(&ws, rxs, &ct, &vt, ti, .Hier_Rx_Minimax, true)
		hh := a1.m02_run_query(&ws, rxs, &ct, &vt, ti, .Hier_Hyp_Minimax, true)
		testing.expect(t, rh.resolved_ok && !rh.refused, "Hier_Rx must resolve")
		testing.expect(t, hh.resolved_ok && !hh.refused, "Hier_Hyp must resolve")
		testing.expect(t, rh.queries <= hh.queries, "Rx minimax must use <= hyp minimax queries")
	}

	// Kernel 3: zeta_exterior
	w, ok := z2.wedge2_d4([4]i128{1, 2, 3, 5}, [4]i128{1, 2, 3, 102})
	testing.expect(t, ok && z2.wedge2_vp_max_minor(w, 97) == 1, "wedge2 live")
}

@(test)
test_zero_warm_allocs_transition_stream :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	tm := a1.sim_transition_600(.Reliability_Conditioned, 0xADD1_0001)
	testing.expect(t, tm.tot_ticks == 600 && tm.wedge_calls > 0, "ran 600 ticks with live wedge2 calls")
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	testing.expect_value(t, track.total_allocation_count, 0)
}

package heph_m3_credit

import "core:mem"
import "core:testing"
import tw  "../../tilewires/src"
import tw2 "../../tilewires-a002/src"
import hfm "../../heph-fano-mind-a001/src"

@(test)
test_m3_abi_and_all_11_geoms_drc :: proc(t: ^testing.T) {
	testing.expect(t, size_of(M3_Task_32) == 32, "M3_Task_32 must be 32 B")
	testing.expect(t, size_of(M3_Result_32) == 32, "M3_Result_32 must be 32 B")
	testing.expect(t, size_of(hfm.Wire_Graph_208) == 208, "Wire_Graph_208 must be 208 B")

	chip := new(tw.TileChip)
	defer free(chip)
	org: hfm.Hfm_Mind_Organs
	cs := hfm.Conn_Spec{"CRC_D1_W1", 1, 1, 1}
	for g in u32(0) ..< hfm.HFM_NUM_GEOMS {
		_, _, drc := hfm.hfm_build_and_compile_graph(chip, &org, hfm.Geom_Kind(g), cs)
		testing.expect(t, drc, "Every inherited geometry must pass live TileWires-a002 DRC")
	}
}

@(test)
test_m3_cpu_credit_dynamics_and_zero_leaks :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer {
		testing.expect(t, len(track.allocation_map) == 0, "Zero memory leaks")
		testing.expect(t, len(track.bad_free_array) == 0, "Zero bad frees")
		mem.tracking_allocator_destroy(&track)
	}
	context.allocator = mem.tracking_allocator(&track)

	chip := new(tw.TileChip)
	defer free(chip)
	org: hfm.Hfm_Mind_Organs
	cs := hfm.Conn_Spec{"TUB_D1_W1", 4, 1, 1}
	gr, _, drc := hfm.hfm_build_and_compile_graph(chip, &org, .FANO_CYCLIC_21, cs)
	testing.expect(t, drc, "FANO_CYCLIC_21 DRC ok")

	// H2 Cooperative XOR: C6 & C7 should discover non-zero cooperative synergy!
	tk_c6 := M3_Task_32{graph_idx = 0, latent_kind = 0, credit_kind = 6, habitat = 2, seed = 0x1234_5678, conn_flags = 4 | (1 << 8) | (1 << 16), ticks = M3_TICKS}
	r_c6 := m3_run_episode_cpu(0, tk_c6, &gr)
	testing.expect(t, r_c6.eval_all == 112, "112 evaluated ticks")
	testing.expect(t, (r_c6.resp_a_b_pack >> 24) > 0, "C6 must discover cooperative synergy on H2_COOPERATIVE_XOR")

	// H3 ABA switch: Organ A responsibility drops in Regime B and recovers in Return-A!
	tk_sw := M3_Task_32{graph_idx = 0, latent_kind = 2, credit_kind = 7, habitat = 3, seed = 0x1234_5678, conn_flags = 4 | (1 << 8) | (1 << 16), ticks = M3_TICKS}
	r_sw := m3_run_episode_cpu(0, tk_sw, &gr)
	ra := r_sw.resp_a_b_pack & 0xFF
	rb := (r_sw.resp_a_b_pack >> 8) & 0xFF
	rc := (r_sw.resp_a_b_pack >> 16) & 0xFF
	testing.expect(t, ra > rb, "Organ A responsibility must drop during Regime B")
	testing.expect(t, rc > rb, "Organ A responsibility must recover on Return-A")

	// H4 L4 decoherence over classical wire must explicitly abstain (0 matches)
	tk_dec := M3_Task_32{graph_idx = 0, latent_kind = 4, credit_kind = 3, habitat = 4, seed = 0x1234_5678, conn_flags = 1 | (1 << 8) | (1 << 16), ticks = M3_TICKS}
	r_dec := m3_run_episode_cpu(0, tk_dec, &gr)
	testing.expect(t, r_dec.correct_all == 0, "L4 over classical wire must abstain on H4")

	// Ensure tw2 import stays active for sanity check
	_ = tw2.tw2_capture_anatomy(chip)
}

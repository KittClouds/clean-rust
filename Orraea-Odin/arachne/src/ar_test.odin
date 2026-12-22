package arachne

import "core:mem"
import "core:os"
import "core:testing"

@(test)
test_ar1_g1_abi_and_stack :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Plastic_Edge_32), 32)
	testing.expect_value(t, align_of(Plastic_Edge_32), 32)
	testing.expect_value(t, size_of(Rim_Portal_16), 16)
	testing.expect_value(t, size_of(Pareto_Label_8), 8)
	testing.expect_value(t, size_of(Web_Node_32), 32)
	testing.expect_value(t, size_of(Arachne_Core_State), 4608)
	testing.expect(t, size_of(Arachne_Core_State) <= 32768, "core exceeds 32 KiB")
}

@(test)
test_ar1_g2_wavefront_and_pareto4 :: proc(t: ^testing.T) {
	r := run_ar1_g2_wavefront()
	testing.expect_value(t, r.kind_violations, u32(0))
	testing.expect_value(t, r.c_phys_mutations, u32(0))
	testing.expect_value(t, r.bwd_retreat_pops, u32(0))
	testing.expect(t, r.witness_rt6_lex_failed && r.witness_rt6_p4_passed, "r_t=6 witness failed")
	testing.expect_value(t, r.rand_1000_graphs, u32(1000))
	testing.expect(t, r.lex_false_exclusions > 350, "expected lex failures > 35%")
	testing.expect_value(t, r.pareto4_false_exclusions, u32(0))
}

@(test)
test_ar1_g3_movement_hubs_grid_and_rut :: proc(t: ^testing.T) {
	r := run_ar1_g3_movement()
	testing.expect_value(t, r.hub_ht_deg24, u32(4))
	testing.expect(t, r.toxic_naive_chose_hub && r.toxic_arachne_detoured, "toxic hub failed")
	testing.expect(t, r.civ_deg_only_detoured && r.civ_arachne_took_hub, "civ hub failed")
	testing.expect(t, r.betrayal_reset_clean_ok, "camouflaged hub betrayal reset failed")
	testing.expect_value(t, r.well_floor_w3, u16(1))
	testing.expect_value(t, r.asc4_event_only_stuck, u16(3))
	testing.expect_value(t, r.asc4_dual_clock_relaxed, u16(11))
	testing.expect(t, r.belnap_opp_blocks_support, "Belnap interference failed")
	testing.expect_value(t, r.grid128_mismatches, u32(0))
	testing.expect(t, r.grid128_mean_touch_x100 < 1000, "grid mean touch >= 10%")
	testing.expect_value(t, r.asc2_repaired, u32(16))
	testing.expect_value(t, r.asc2_nav_unresolved, u32(5))
}

@(test)
test_ar1_g4_g5_g6_silk_rim_and_joint :: proc(t: ^testing.T) {
	sr := run_ar1_g4_g5_silk_rim()
	testing.expect(t, sr.rt5_1piton_refused && sr.rt5_2piton_expendable && sr.rt6_1piton_sustainable, "AS-C3 piton check failed")
	testing.expect(t, sr.unstable_anchor_refused && sr.loud_stealth_refused, "AS-C3 anchor/stealth failed")
	testing.expect_value(t, sr.obligation_pins_recorded, u32(2))
	testing.expect(t, sr.asc1_clipped_unresolved && sr.asc1_unfolded_nontrivial && sr.asc1_inchart_trivial, "AS-C1 holonomy failed")

	jt := run_ar1_g6_joint_crucible()
	testing.expect(t, jt.full_beats_all_4, "full arm must beat all 4 ablated arms")
	testing.expect(t, jt.zero_trips_all_arms, "0 trips required")
	testing.expect(t, jt.phys_silk_dividend > 0 && jt.syzygy_dividend > 0 && jt.arachne_dividend > 0, "positive dividends required")
}

@(test)
test_ar1_g7_cold_h_folded_web :: proc(t: ^testing.T) {
	tmp := "G:\\arachne-target\\unit_cold_h_tmp"
	st := ar_build_sample_core()
	wr := ar_cold_h_write(tmp, &st)
	defer if os.exists(tmp) { _ = os.remove_all(tmp) }
	testing.expect(t, wr.ok, "Cold-H write failed")
	rd, _ := ar_cold_h_verify(tmp)
	testing.expect(t, rd.ok, "Cold-H verify failed")
	testing.expect_value(t, rd.reopen_payload_bytes, u64(0))
	testing.expect_value(t, rd.reopen_payload_sha_checks, u64(0))
	testing.expect_value(t, rd.obligation_pins_preserved, u32(2))
	testing.expect_value(t, rd.state_digest_hex, wr.state_digest_hex)
}

@(test)
test_ar1_g8_zero_warm_allocs_256_cycles :: proc(t: ^testing.T) {
	st := ar_build_sample_core()
	portal := st.portals[0]
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	prev := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = prev }

	acc: u64 = 0
	for cyc in 0..<256 {
		hp := hub_penalty_eff(&st.nodes[0])
		rl := silk_relax(&st.edges[0], u32(140 + cyc), 5)
		hv := eval_loop_holonomy(true, (cyc & 1) == 0, false)
		pv := admit_phys_silk(5, 1, 2, 1, 1, 1, 2, true, 10, true, &portal)
		acc += u64(hp) + u64(rl) + u64(hv) + u64(pv)
	}
	testing.expect(t, acc > 0, "warm loop smoke")
	testing.expect_value(t, track.total_allocation_count, i64(0))
	testing.expect_value(t, track.total_free_count, i64(0))
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}

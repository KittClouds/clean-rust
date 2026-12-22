package phase_warper

import "core:mem"
import "core:os"
import "core:testing"

// ── Project PHASE WARPER a001 Gate Test Suite (PW1-G1 through PW1-G8) ────────

@(test)
test_pw1_g1_struct_abi_and_zero_disparity :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Hot_Record_64), 64)
	testing.expect_value(t, align_of(Hot_Record_64), 64)
	testing.expect_value(t, size_of(Tombstone_16), 16)
	testing.expect_value(t, size_of(Prefix_Hint_16), 16)
	testing.expect_value(t, size_of(Clock_Fiber_32), 32)
	testing.expect_value(t, size_of(Mirror_Gov_128), 128)
	testing.expect_value(t, size_of(Unfolded_Zone), 1152)
	testing.expect_value(t, size_of(Folded_Ckpt_Zone), 1152)
	testing.expect_value(t, size_of(Folded_Raw_Zone), 1152)
	testing.expect_value(t, size_of(Mnemosyne_Mirror_3328), 3328)
	testing.expect_value(t, align_of(Mnemosyne_Mirror_3328), 64)
}

@(test)
test_pw1_g2_boxes_fault_twins_and_oracle :: proc(t: ^testing.T) {
	rep := run_pw1_g2_boxes()
	testing.expect_value(t, rep.churn_non_monotone_gaps, u32(0))
	testing.expect(t, rep.clock_fault_caught && rep.clock_fault_arrival_ok, "Clock_Fault_Box failed")
	testing.expect_value(t, rep.twins_pairs_tested, u32(1024))
	testing.expect_value(t, rep.twins_future_refused, u32(1024))
	testing.expect_value(t, rep.oracle_answers_checked, u32(82944))
	testing.expect_value(t, rep.oracle_mismatches, u32(0))
}

@(test)
test_pw1_g3_phase_warper_v4_fiber :: proc(t: ^testing.T) {
	rep := run_pw1_g3_warper()
	testing.expect_value(t, rep.model_count, u32(123))
	testing.expect(t, rep.clock_fiber_32_exact, "Clock_Fiber_32 != 32 B")
	testing.expect_value(t, rep.luz_survivors, u32(5))
	testing.expect_value(t, rep.luz_t_min, u64(9))
	testing.expect_value(t, rep.luz_t_max, u64(10))
	testing.expect(t, rep.luz_verdict_8_refuse && rep.luz_verdict_9_unresolved && rep.luz_verdict_10_admit, "Luz 3-way verdicts failed")
	testing.expect_value(t, rep.hidden_base_survivors, u32(33))
	testing.expect_value(t, rep.hidden_base_lo_bits, u32(16))
	testing.expect_value(t, rep.hidden_base_hi_bits, u32(17))
	testing.expect_value(t, rep.hidden_base_t_min, u64(7))
	testing.expect_value(t, rep.hidden_base_t_max, u64(9))
	testing.expect_value(t, rep.brute_1000_mismatches, u32(0))
	testing.expect(t, rep.no_alias_uni_vs_alt && rep.alt_scale1_eq_scale4, "aliasing/scale check failed")
	testing.expect(t, rep.skew85_all_5_phases_match && rep.skew85_disjoint_from_uni, "Skew85 phase check failed")
	testing.expect_value(t, rep.jitter_snap_66667_g0, u64(6))
	testing.expect(t, rep.jitter_snap_alt_recovered, "Jitter snap alt (1,2,1,2,1) failed")
	testing.expect(t, rep.green_law1_admit_vs_refuse, "Green Law I failed")
	testing.expect(t, rep.clock_fault_lane_ok, "CLOCK_FAULT_LANE failed")
	testing.expect_value(t, rep.ofa_s256_mismatches, u32(0))
}

@(test)
test_pw1_g4_mirror_and_leases :: proc(t: ^testing.T) {
	rep := run_pw1_g4_mirror()
	testing.expect(t, rep.mirror_bytes_exact && rep.hot_record_64_exact && rep.poly_zones_1152_exact, "ABI mismatch")
	// Stride-256 avalanche check: naive mod-256 hits 1 bucket; uniform avalanche hits ~162 buckets (>=140)
	testing.expect(t, rep.avalanche_unique_low8 >= 140, "mix_u64 avalanche failed on stride-256 keys")
	testing.expect_value(t, rep.forced_collision_false_hits, u32(0))
	testing.expect_value(t, rep.ema_after_96_protocol, u16(0))
	testing.expect(t, rep.full_pin_refused_replace && rep.nested_pin_protected, "pin safety failed")
	testing.expect(t, rep.tier0_clean_delivered && rep.tier0_pinned_refused && rep.tier0_dirty_refused, "Tier-0 failed")
	testing.expect_value(t, rep.dblbuf_preserved_both_orders, u32(2))
	testing.expect(t, rep.single_buf_lost_order2, "single-buf control failed")
	testing.expect(t, rep.stale_inc_refused, "stale inc must refuse")
	testing.expect(t, rep.stale_dom_gen_refused >= 6144, "stale dom/gen count low")
	testing.expect(t, rep.aff_mask_refused >= 3072, "aff mask count low")
	testing.expect(t, rep.wrap_exhaustion_refused, "wrap exhaustion must fail closed")
}

@(test)
test_pw1_g5_staging_drift :: proc(t: ^testing.T) {
	rep := run_pw1_g5_staging()
	testing.expect(t, rep.decay_probe_beats_c1, "Decaying_Probe_8 must win c_shadow=1")
	testing.expect(t, rep.decay_probe_beats_c2, "Decaying_Probe_8 must win c_shadow=2")
	testing.expect(t, rep.decay_probe_late_waste < rep.shadow_only_late_waste, "Decaying_Probe_8 must cut late waste")
}

@(test)
test_pw1_g6_ettin_boundary_and_aspect :: proc(t: ^testing.T) {
	rep := run_pw1_g6_ettin()
	testing.expect(t, rep.knife_reversal_exact, "knife {7,8,9} reversal failed")
	testing.expect_value(t, rep.sweep_total_cells, u32(1680))
	testing.expect(t, rep.sweep_fused_wins > 0 && rep.sweep_bicam_wins > 0, "sweep must show mixed dominance")
	testing.expect(t, rep.pin_drain_17_refused, "17/17 pinned must refuse unfold")
	testing.expect(t, rep.actual_log_clean_kept && rep.actual_log_dirty_bumped, "Actual_Log reconciliation failed")
	testing.expect(t, rep.asym_beats_all_static, "Ettin_Asym_1_8 must beat all static topologies")
	ai := int(Ettin_Rival.Ettin_Asym_1_8)
	sy := int(Ettin_Rival.Ettin_Sym4)
	nh := int(Ettin_Rival.NoHyst_Thrash)
	testing.expect(t, rep.grand_missed_dl[ai] * 4 <= rep.grand_missed_dl[sy], "missed dl must drop >=4x vs Sym4")
	testing.expect(t, rep.grand_missed_dl[ai] * 2 <= rep.grand_missed_dl[nh], "missed dl must drop >=2x vs NoHyst_Thrash")
}

@(test)
test_pw1_g7_crucible_and_cold_h :: proc(t: ^testing.T) {
	bx := run_pw1_g2_boxes()
	wp := run_pw1_g3_warper()
	mr := run_pw1_g4_mirror()
	st := run_pw1_g5_staging()
	et := run_pw1_g6_ettin()

	tmp_dir := "G:\\phase-warper-target\\unit_cold_h_tmp"
	sample := pw_build_sample_mirror()
	wr := pw_cold_h_write(tmp_dir, &sample)
	defer if os.exists(tmp_dir) { _ = os.remove_all(tmp_dir) }
	testing.expect(t, wr.ok, "Cold-H write failed")
	rd, _ := pw_cold_h_reboot_verify(tmp_dir)
	testing.expect(t, rd.ok, "Cold-H reboot verify failed")
	testing.expect_value(t, rd.reopen_payload_bytes, u64(0))
	testing.expect_value(t, rd.reopen_payload_sha_checks, u64(0))
	testing.expect_value(t, rd.incarnation_before, u64(1))
	testing.expect_value(t, rd.incarnation_after, u64(2))
	testing.expect_value(t, rd.state_digest_hex, wr.state_digest_hex)

	cruc := run_pw1_g7_crucible(bx, wp, mr, st, et, rd)
	testing.expect_value(t, cruc.oracle_mismatches, u32(0))
	for r in 0..<5 {
		testing.expect_value(t, cruc.oracle_answers_per_rival[r], u32(82944))
	}
	// Verify Exact_GCD + Sturmian unification achieves 100% theoretical max hits (2232/2304) on Dependency!
	v4f := int(Six_Box_Rival.V4_Fiber_Fused)
	testing.expect_value(t, cruc.per_box_hits[v4f][int(Box_Kind.Dependency)], u32(2232))
	testing.expect_value(t, cruc.bets[7].verdict, PW_Bet_Verdict.BOUNDED_MIXED)
}

@(test)
test_pw1_g8_zero_warm_allocs_256_cycles :: proc(t: ^testing.T) {
	models := build_sturmian_models()
	m := pw_build_sample_mirror()
	luz := [8]u64{0, 1, 2, 3, 5, 6, 7, 8}
	sluz := [8]i64{0, 1, 2, 3, 5, 6, 7, 8}
	fk := m.poly.folded_ckpt.hot[0].canon_key
	kh := m.poly.folded_ckpt.hot[0].key_hash

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	prev := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = prev }

	acc: u64 = 0
	for cyc in 0..<256 {
		ft := phase_warper_v4_normalize(&models, luz[:], sluz[:], 1)
		dv := deadline_verdict(9, ft.t_min, ft.t_max)
		idx := hot_lookup_exact(m.poly.folded_ckpt.hot[:], kh, fk)
		t0v := t0_deliver(&m.poly.folded_ckpt.hot[0], 10)
		ls := lease_validate(&m.gov, {incarnation = 1, domain_id = 7, warp_gen = 10, req_bit = 1})
		mirror_update_churn_ema(&m.gov, (cyc & 1) == 0)
		acc += u64(dv) + u64(idx + 1) + u64(t0v) + u64(ls) + u64(m.gov.churn_ema_q8)
	}
	testing.expect(t, acc > 0, "warm loop smoke")
	testing.expect_value(t, track.total_allocation_count, i64(0))
	testing.expect_value(t, track.total_free_count, i64(0))
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}

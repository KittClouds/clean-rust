package praxis

import "core:mem"
import "core:os"
import "core:testing"

// ── PRAXIS a001 Comprehensive Gate Test Suite (PR1-G1 through PR1-G8) ─────────

@(test)
test_pr1_g1_stack_and_abi_contracts :: proc(t: ^testing.T) {
	testing.expect(t, size_of(Praxis_Core_State) <= 32768, "Praxis_Core_State must be <= 32 KiB")
	testing.expect_value(t, size_of(Belnap_Guard_256), 64)
	testing.expect_value(t, align_of(Belnap_Guard_256), 64)
	testing.expect_value(t, size_of(S15_Playbook_128), 128)
	testing.expect_value(t, align_of(S15_Playbook_128), 64)
	testing.expect_value(t, size_of(Catalyst_Entry_64), 64)
	testing.expect_value(t, size_of(Blocked_Scar), 64)
	testing.expect_value(t, size_of(Volatility_Tombstone), 16)
	testing.expect_value(t, size_of(Metabolic_Sketch), 16)
	testing.expect_value(t, size_of(Ring16_Slot), 16)
	testing.expect_value(t, size_of(Policy_Unit), 16)
}

@(test)
test_pr1_g2_canonical_ir_and_s256 :: proc(t: ^testing.T) {
	rep := run_pr1_g2_canonicalizer()
	testing.expect_value(t, rep.pathological_mismatches, u32(0))
	testing.expect_value(t, rep.random_4000_mismatches, u32(0))
	testing.expect_value(t, rep.s256_digest_mismatches, u32(0))
	testing.expect_value(t, rep.sort_leak, u32(0))
	testing.expect_value(t, rep.coupling_leak, u32(0))
	testing.expect(t, rep.empty_support_lane_ok, "empty support constant lane failed")
	testing.expect(t, rep.pathological_max_nodes <= 96 && rep.random_max_nodes <= 96, "IR node budget exceeded 96")
}

@(test)
test_pr1_g3_belnap_guard_256 :: proc(t: ^testing.T) {
	rep := run_pr1_g3_belnap_guard()
	testing.expect_value(t, rep.parity_valid_popcnt, u128(128))
	testing.expect_value(t, rep.parity_errors, u32(0))
	testing.expect(t, rep.partial_eval_ambiguous, "partial obs (0,1,?) must be Ambiguous")
	testing.expect_value(t, rep.ec2_picked_bit, 2)
	testing.expect_value(t, rep.ec2_gain, u128(1024))
	testing.expect_value(t, rep.ec2_total_conf, u128(1024))
	testing.expect_value(t, rep.po_false_admissions, u32(0))
	testing.expect(t, !rep.po_sibling_poisoned, "partial obs must not poison siblings")
	testing.expect(t, rep.po_recovered_exact, "singleton recovery failed")
}

@(test)
test_pr1_g4_two_shelves_and_credits :: proc(t: ^testing.T) {
	rep := run_pr1_g4_two_shelves()
	testing.expect(t, rep.playbook_128_exact, "S15_Playbook_128 ABI failed")
	testing.expect(t, rep.catalyst_64_exact, "Catalyst_Entry_64 ABI failed")
	testing.expect_value(t, rep.catalyst_online_match_tax, u32(0))
	testing.expect_value(t, rep.chain_l1_credit, i64(45))
	testing.expect_value(t, rep.chain_l2_credit, i64(45))
	testing.expect_value(t, rep.dual_init_l1_credit, i64(0))
	testing.expect_value(t, rep.dual_init_l2_credit, i64(0))
	testing.expect_value(t, rep.dual_evicted_count, u32(1))
	testing.expect_value(t, rep.dual_survivor_l2_credit, i64(90))
	testing.expect(t, rep.gestation_protected_new, "gestation probation failed")
	testing.expect(t, rep.descendant_kept_runtime_ok, "descendant authority lost")
	testing.expect_value(t, rep.fuzz_dags_checked, u32(500))
	testing.expect_value(t, rep.fuzz_conservation_violations, u32(0))
}

@(test)
test_pr1_g5_decide_compile_and_df01 :: proc(t: ^testing.T) {
	rep := run_pr1_g5_decide_and_compile()
	testing.expect(t, rep.d0_safe_prefix_ok, "D0 safe prefix failed")
	testing.expect(t, rep.d0_skew_cliff_blocked, "D0 8/5 cliff must be blocked")
	testing.expect_value(t, rep.d1_blocked_physical, u32(1))
	testing.expect_value(t, rep.d1_blocked_temporal, u32(1))
	testing.expect_value(t, rep.d1_temp_lhs, u128(40))
	testing.expect_value(t, rep.d1_temp_rhs, u128(52))
	testing.expect_value(t, rep.d1_chosen_id, u8(3))
	testing.expect_value(t, rep.d2_picked_bit, 2)
	testing.expect(t, rep.df01_final_match_trace_diff, "DF01 trace diff must be refused")
	testing.expect(t, rep.df01_full_match_accepted, "DF01 full match must be accepted")
	testing.expect_value(t, rep.trace_commutation_violations, u32(0))
}

@(test)
test_pr1_g6_anamnesis_and_govern :: proc(t: ^testing.T) {
	rep := run_pr1_g6_anamnesis_and_govern()
	testing.expect(t, rep.metabolic_sketch_16_exact, "Metabolic_Sketch != 16 B")
	testing.expect(t, rep.blocked_scar_64_exact, "Blocked_Scar != 64 B")
	testing.expect(t, rep.tombstone_16_exact, "Volatility_Tombstone != 16 B")
	testing.expect(t, rep.backdate_clock_rejected, "backdated tau < i must be rejected")
	testing.expect(t, rep.phys_auth_from_scar_rejected, "scar physical auth must be rejected")
	testing.expect_value(t, rep.stale_physical_resurrections, u32(0))
	testing.expect(t, rep.hop1_idem_ok && rep.hop2_absorb_ok && rep.trace_2hop_ok, "2-hop idem absorption failed")
	testing.expect(t, rep.anamnesis_net_savings_vs_r0 > 0, "ANAMNESIS must beat R0 net of bills")
	testing.expect(t, rep.winter_backoff_reached >= 5, "backoff must rise in winter")
	testing.expect(t, rep.spring_woke_cleanly && rep.spring_backoff_after_wake == 0, "Spring wake failed")
	testing.expect_value(t, rep.tombstone_cooldown_1, u32(26)) // 10 + (8 << 1)
	testing.expect_value(t, rep.tombstone_cooldown_2, u32(58)) // 26 + (8 << 2)
	testing.expect(t, rep.tombstone_blocked_recompiles > 0, "tombstone must block thrashing")
	testing.expect_value(t, rep.constitutional_blocks, u32(4))
}

@(test)
test_pr1_g7_crucible_and_cold_h :: proc(t: ^testing.T) {
	can := run_pr1_g2_canonicalizer()
	grd := run_pr1_g3_belnap_guard()
	shl := run_pr1_g4_two_shelves()
	dec := run_pr1_g5_decide_and_compile()
	ana := run_pr1_g6_anamnesis_and_govern()

	tmp_dir := "G:\\praxis-target\\unit_cold_h_tmp"
	sample := praxis_build_sample_cold_state()
	wr := praxis_cold_h_write(tmp_dir, &sample)
	defer if os.exists(tmp_dir) { _ = os.remove_all(tmp_dir) }
	testing.expect(t, wr.ok, "Cold-H write failed")
	testing.expect_value(t, wr.unverified_auth_persisted, u32(0))
	rd, rebuilt := praxis_cold_h_verify_reopen(tmp_dir)
	testing.expect(t, rd.ok, "Cold-H reopen failed")
	testing.expect_value(t, rd.reopen_payload_bytes, u64(0))
	testing.expect_value(t, rd.reopen_payload_sha_checks, u64(0))
	testing.expect_value(t, rd.tombstones_recovered, u32(1))
	testing.expect_value(t, rd.state_digest_hex, wr.state_digest_hex)
	testing.expect(t, tombstone_is_blocked(&rebuilt.tombstones, 0x9999_0001, 225), "tombstone lost on reopen!")

	rep := run_pr1_g7_crucible(can, grd, shl, dec, ana, rd)
	testing.expect(t, rep.praxis_full_beats_all, "PRAXIS_Full must beat all rivals on grand total")
	testing.expect(t, rep.winter_matches_artisan, "EmptyWinter must match Artisan within 3%")
	testing.expect(t, rep.no_ecology_return_penalty > 0, "NoEcology ablation must incur penalty")
	testing.expect_value(t, rep.grand_total_trips[int(Rival_Id.PRAXIS_Full)], u32(0))
}

@(test)
test_pr1_g8_zero_warm_allocs_256_cycles :: proc(t: ^testing.T) {
	// Warm once
	st := praxis_build_sample_cold_state()
	g := st.exec_shelf[0].guard
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	prev := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = prev }

	// 256 hot cycles of guard eval + EC^2 + bloom + wakefulness + D0 braking + tombstone check
	acc: u64 = 0
	for cyc in 0..<256 {
		ev := guard_eval_partial(&g, 0b011, 0b010)
		b, _, _ := guard_best_aporia_bit(&g, 0b011, 0b010)
		bh := bloom_hash_key(st.exec_shelf[0].key)
		_ = wakefulness_observe(&st.ring16, &st.sketch, u64(cyc), u32(cyc), (cyc & 1) == 0)
		ok_d0 := prefix_braking_ok(14, 2, 2, 3, 1, 8, 5)
		tb := tombstone_is_blocked(&st.tombstones, 0x9999_0001, u32(cyc))
		acc += u64(ev) + u64(b) + (bh & 1) + u64(ok_d0) + u64(tb)
	}
	testing.expect(t, acc > 0, "hot loop smoke")
	testing.expect_value(t, track.total_allocation_count, i64(0))
	testing.expect_value(t, track.total_free_count, i64(0))
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}

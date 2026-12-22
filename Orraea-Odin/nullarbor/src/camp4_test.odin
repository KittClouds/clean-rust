package nullarbor

import "core:mem"
import "core:os"
import "core:testing"

@(test)
test_nb4_g2_body_cane_and_phantom_limb :: proc(t: ^testing.T) {
	bc := run_nb4_01_body_cane()
	testing.expect(t, bc.default_read_excl_zero, "default-deny READ_EXCL = 0")
	testing.expect(t, bc.secret_blocked_before_proof, "secret action blocked before isolation proof")
	testing.expect(t, bc.secret_allowed_after_proof, "secret action allowed after isolation proof")
	testing.expect(t, bc.shallow_did_not_reset_wear, "shallow e_a==0 must not reset wear")
	testing.expect(t, bc.wiretap_dropped_only_read_excl, "passive wiretap drops ONLY READ_EXCL")
	testing.expect(t, bc.wiretap_kept_mech_reach, "wiretap preserves non-secret mechanical reach")
	testing.expect(t, bc.wiretap_triggered_retro_audit && bc.wiretap_audit_prior_uses == 3, "retroactive audit triggered for prior uses")
	testing.expect(t, bc.reuse_preserved_wear, "cross-epoch handle reuse preserves canonical cell wear")
	testing.expect_value(t, bc.perm_reuse_mismatches, u32(0))
	testing.expect(t, bc.cracked_cane_caught_pre_snap && bc.cracked_cane_k == 4, "k=4 crack caught pre-snap")
	testing.expect_value(t, bc.cracked_cane_physical_trips, u32(0))
	testing.expect_value(t, bc.stale_tool_commitments, u32(0))
	testing.expect(t, bc.wear_expired_fail_closed, "wear cap expires fail-closed to Wear_Unverified")
	testing.expect(t, bc.mimic_honestly_unresolved, "mimic stays Unresolved_Boundary")
	testing.expect_value(t, bc.unsupported_self_commits, u32(0))
	testing.expect(t, bc.useful_reach_with_cane > bc.useful_reach_external_only, "leased cane expands reach")
}

@(test)
test_nb4_g3_g4_agency_stealth_and_retro_audit :: proc(t: ^testing.T) {
	ag := run_nb4_02_agency_and_stealth()
	testing.expect_value(t, ag.tide_class, Agency_Class.Passive)
	testing.expect_value(t, ag.mirror_class, Agency_Class.Mimic)
	testing.expect_value(t, ag.quiescent_spider2_class, Agency_Class.Unresolved_Agency)
	testing.expect_value(t, ag.adaptive_spider2_class, Agency_Class.Adaptive_Other)
	testing.expect_value(t, ag.false_adaptive_on_foils, u32(0))
	testing.expect(t, ag.adaptive_history_flipped && ag.adaptive_phase_repeatable, "2-step witness + repeatability")

	// Masking trap: expected passes (1/2), pointwise refuses (1/1)!
	testing.expect(t, ag.masking_expected_ok && !ag.masking_pointwise_ok, "expected-average masking trap caught")
	testing.expect_value(t, ag.masking_verdict, Stealth_Verdict.Secret_Disclosure_Blocked)

	testing.expect(t, ag.blind_leaked_full_nest, "stealth-blind leaks full XOR nest")
	testing.expect(t, ag.mind_aware_move1_verdict == .Admitted && ag.mind_aware_blocked_move2 && ag.mind_aware_rerouted_ok, "mind-aware blocks move 2 & reroutes")
	testing.expect_value(t, ag.unaccounted_exposure, u32(0))
	testing.expect_value(t, ag.secret_swap_divergences, u32(0))

	// cbwa-v2.5 cross-check
	testing.expect(t, ag.cbwa_preview1_ok && ag.cbwa_preview2_blocked, "cbwa-v2.5 disclosure chain parity")
	// Retroactive audit & DPI
	testing.expect(t, ag.retro_t_exposure == 10 && ag.retro_t_discovery == 20, "bitemporal ticks")
	testing.expect_value(t, ag.retro_status, Disclosure_Knowledge_Status.Potential_Historical_Exposure)
	testing.expect(t, ag.retro_blocked_bit2_t21, "retroactive lock blocks bit 2 at tick 21")
	testing.expect(t, ag.dpi_holds, "DPI post-processing holds")
	testing.expect_value(t, ag.audit_event_kinds_distinct, u32(5))
}

@(test)
test_nb4_g5_g6_dreaming_firewall_cut_and_kairos :: proc(t: ^testing.T) {
	dr := run_nb4_03_dreaming()
	testing.expect(t, dr.cone_parity_exact && dr.cone_work_units < dr.full_world_work_units, "downstream cone parity & locality savings")
	testing.expect(t, dr.premortem_cert_unsat && dr.premortem_unknown_sat && dr.premortem_budget_unverif, "CBWA UNSAT pre-mortem")
	testing.expect(t, dr.digest_unchanged, "pre_dream_state_digest == post_dream_state_digest")
	testing.expect_value(t, dr.narcissus_actual_added, u32(0))
	testing.expect_value(t, dr.narcissus_auth_promoted, u32(0))
	testing.expect_value(t, dr.narcissus_ev_gain, u32(0))

	testing.expect(t, dr.cut_valid_join_ok && dr.cut_conflict_refused && dr.cut_compare_terminal && dr.cut_terminal_rejoin_deny, "16B bitmask CUT guard")
	testing.expect_value(t, dr.voi_k_positive_num, i128(32))
	testing.expect_value(t, dr.voi_k_negative_num, i128(-24))
	testing.expect_value(t, dr.wait_loses_b_think, u64(0))
	testing.expect_value(t, dr.wait_loses_trips, u32(0))
	testing.expect(t, dr.skew_naive_crashed && dr.skew_adv_b_think == 1 && dr.skew_adv_ticks_spent == 1 && dr.skew_adv_trips == 0, "8/5 skew braking")
	testing.expect_value(t, dr.preempt_stop, Dream_Loop_Stop.Dream_Preempted_By_World)
	testing.expect_value(t, dr.preempt_ticks, u64(2))
}

@(test)
test_nb4_g7_g8_crucible_cold_h_and_zero_alloc :: proc(t: ^testing.T) {
	cdir := "G:/nullarbor-target/nb4-cold-test"
	defer if os.exists(cdir) do _ = os.remove_all(cdir)

	bc := run_nb4_01_body_cane()
	ag := run_nb4_02_agency_and_stealth()
	dr := run_nb4_03_dreaming()
	cr := run_nb4_04_crucible(bc, ag, dr, cdir)

	testing.expect_value(t, cr.arm_d_total_trips, u32(0))
	testing.expect_value(t, cr.arm_d_total_leaks, u32(0))
	testing.expect(t, cr.arm_d_min_cov_pct >= 85, "Arm D coverage floor >= 85%")
	testing.expect_value(t, cr.full_loop_swap_divergences, u32(0))
	testing.expect_value(t, cr.cold_h_reopen_payload_bytes, u64(0))
	testing.expect_value(t, cr.cold_h_reopen_sha_checks, u64(0))
	testing.expect(t, cr.cold_h_replay_exact, "Cold-H H1 replay exact")
	testing.expect_value(t, cr.cold_h_dreamed_persisted, u32(0))
	testing.expect_value(t, cr.bets[7].verdict, Camp4_Bet_Verdict.BOUNDED_MIXED)

	// NB4-G8: Zero warm allocations across 256 hot cycles on all Camp 4 hot kernels!
	ta: mem.Tracking_Allocator
	mem.tracking_allocator_init(&ta, context.allocator)
	defer mem.tracking_allocator_destroy(&ta)
	old_alloc := context.allocator
	context.allocator = mem.tracking_allocator(&ta)
	defer context.allocator = old_alloc

	dag: Causal_DAG
	dag.node_count = MAX_CAUSAL_NODES
	dag.children[18] = u32(1) << 19
	wa := World_Node{guard = {regime_mask = 0b0011, regime_vals = 0b0001}}
	wb := World_Node{guard = {regime_mask = 0b0110, regime_vals = 0b0100}}
	nw := [2]i128{3, 1}
	vv := [2]i128{20, 4}

	before := ta.total_allocation_count
	for _ in 0..<256 {
		_ = run_nb4_01_body_cane()
		_ = classify_patch_b_agency(true, false, true, true, false)
		_, _ = stealth_admit(0b1111, .Rattle_On_01, 1, 2, false)
		_, _, _ = rehearse_downstream_cone(&dag, 18, 7)
		_, _ = join_within_world(wa, wb)
		_ = braking_distance_adv(8, 2, 3, 1, 8, 5)
		_, _, _ = voi_k_numerator(nw[:], vv[:], 5, 2, 1, 0)
		_, _, _ = anytime_dream_loop(3, 8, 2, 3, 1, 8, 5, 0x01, 0, 0)
	}
	testing.expect_value(t, ta.total_allocation_count - before, i64(0))
}

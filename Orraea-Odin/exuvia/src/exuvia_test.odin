package exuvia

import "core:mem"
import "core:os"
import "core:testing"

@(test)
test_ex1_g2_chorus_isolation_and_latch_gate :: proc(t: ^testing.T) {
	ch := run_trial1_chorus()
	testing.expect_value(t, ch.max_skins, u32(7))
	testing.expect_value(t, ch.cross_branch_contamination, u32(0))
	testing.expect_value(t, ch.shadow_to_phys_promotions, u32(0))
	testing.expect(t, ch.parent_reach_verified, "parent reach verified")
	testing.expect(t, ch.a_arms_c_conditioned_ok && ch.a_arms_c_blocked_skin1 && ch.a_arms_c_safe_for_skin7, "A-arms-C trap")
	testing.expect(t, ch.unconditional_step1_ok, "step-1 unconditional receipt")
	testing.expect_value(t, ch.focus_tax_k1, i64(2))
	testing.expect_value(t, ch.focus_tax_k7, i64(35))
	testing.expect(t, ch.dedup_fused_count == 1 && ch.dedup_refunded_tax > 0, "confluent dedup refunds focus tax")
	testing.expect(t, ch.clock_collision_rejected && ch.noise_sponge_quarantined && ch.real_latch_graduated, "clock & latch gates")
}

@(test)
test_ex1_g3_negative_vault_abelian_and_non_abelian :: proc(t: ^testing.T) {
	va := run_trial2_negative_vault()
	testing.expect_value(t, va.tree_kind, Void_Trichotomy.Tree_Open_Corridor)
	testing.expect_value(t, va.fog_kind, Void_Trichotomy.Unmapped_Fog_Flat)
	testing.expect_value(t, va.fog_hallucinated_vaults, u32(0))
	testing.expect_value(t, va.z2_twist_kind, Void_Trichotomy.True_Abelian_Vault)
	testing.expect_value(t, va.z2_twist_defect, i128(1))
	testing.expect_value(t, va.double_wound_kind, Void_Trichotomy.True_Abelian_Vault)
	testing.expect_value(t, va.double_wound_defect, i128(2))
	testing.expect(t, va.s3_abelian_sum == 0 && va.s3_holonomy_non_id && va.non_abelian_vault_caught, "S_3 commutator vault")
	testing.expect_value(t, va.forged_roofs_admitted, u32(0))
	testing.expect(t, va.valid_roof_accepted, "interior-homotopy certified roof accepted")
}

@(test)
test_ex1_g4_sympathetic_pluck_and_false_analogy_foil :: proc(t: ^testing.T) {
	pl := run_trial3_sympathetic_pluck()
	testing.expect_value(t, pl.max_passports, u32(16))
	testing.expect_value(t, pl.unverified_auth_promoted, u32(0))
	testing.expect(t, pl.res_scrambled_matched && pl.res_skew_2x_matched, "scale-free match survives 2x/8-5 skew")
	testing.expect_value(t, pl.res_skew_b_think_adv, u64(1))
	testing.expect(t, pl.res_c_exp_transfer < pl.res_c_exp_cold && pl.res_physical_trips == 0, "resonant transfer beats cold")
	testing.expect(t, pl.foil_caught_pre_trip && pl.foil_status == .Analogy_Refuted && pl.foil_retry_blocked && pl.foil_physical_trips == 0, "false-analogy foil refuted pre-trip")
	testing.expect_value(t, pl.perm_s256_mismatches, u32(0))
}

@(test)
test_ex1_g5_devour_homology_splice_and_meals :: proc(t: ^testing.T) {
	dv := run_trial4_devour()
	testing.expect_value(t, dv.max_macros, u32(8))
	testing.expect(t, dv.grade_distinct, "3 evolution grades distinct")
	testing.expect(t, dv.splice_shift_exact && dv.splice_holonomy_exact && dv.devoured_obstructions_lost == 0, "mixed-alphabet splice preserves homology")
	testing.expect(t, dv.baffle_invalidated_macro, "unioned 24B dep catches void_6 baffle")
	testing.expect_value(t, dv.prefix_abort_tau_req, u64(6))
	testing.expect(t, dv.rent_positive_admitted && dv.rent_negative_regurg, "branching-taxed rent & regurgitation")
	testing.expect(t, dv.meal1_n12_ops < 12 && dv.meal1_n12_val == 531440, "Meal 1 affine binary squaring")
	testing.expect(t, dv.meal1_clamp_caught && dv.meal1_ovf_caught, "Meal 1 clamp & i128 overflow guards")
	testing.expect(t, dv.meal2_exuvia_twist_traps == 0 && dv.meal2_artisan_twist_traps == 1, "Meal 2 beats Artisan")
	testing.expect_value(t, dv.stale_macro_commits, u32(0))
}

@(test)
test_ex1_g6_g7_g8_crucible_cross_swap_cold_h_and_zero_alloc :: proc(t: ^testing.T) {
	cdir := "D:/exuvia-target/ex1-cold-test"
	defer if os.exists(cdir) do _ = os.remove_all(cdir)

	ch := run_trial1_chorus()
	va := run_trial2_negative_vault()
	pl := run_trial3_sympathetic_pluck()
	dv := run_trial4_devour()
	cr := run_trial5_crucible(ch, va, pl, dv, cdir)

	testing.expect(t, cr.core_state_bytes <= 32768, "core fixed-stack state <= 32 KiB")
	testing.expect(t, cr.neg1_forks_suppressed && cr.neg2_regurgitated_cleanly && cr.neg2_stale_commits == 0, "restraint negative controls")
	testing.expect(t, cr.swap_res_dg1_utility > cr.swap_res_d0_utility, "resonant cross-swap gain")
	testing.expect_value(t, cr.swap_status, Cross_Swap_Status.Meta_Overfitting_Detected)
	testing.expect(t, cr.cold_h.ok && cr.cold_h.reopen_payload_bytes == 0 && cr.cold_h.reopen_payload_sha == 0 && cr.cold_h.replay_exact, "Cold-H 0-payload reopen")
	testing.expect_value(t, cr.unverified_auth_persisted, u32(0))
	testing.expect_value(t, cr.bets[7].verdict, Ex_Bet_Verdict.BOUNDED_MIXED)

	// EX1-G8: Zero warm allocations across 256 hot cycles!
	ta: mem.Tracking_Allocator
	mem.tracking_allocator_init(&ta, context.allocator)
	defer mem.tracking_allocator_destroy(&ta)
	old_alloc := context.allocator
	context.allocator = mem.tracking_allocator(&ta)
	defer context.allocator = old_alloc

	before := ta.total_allocation_count
	for _ in 0..<256 {
		_ = run_trial1_chorus()
		_ = run_trial2_negative_vault()
		_ = run_trial3_sympathetic_pluck()
		_ = run_trial4_devour()
	}
	testing.expect_value(t, ta.total_allocation_count - before, i64(0))
}

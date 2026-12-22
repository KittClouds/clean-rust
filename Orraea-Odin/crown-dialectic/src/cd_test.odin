package crown_dialectic

import "core:testing"

@(test)
test_cd1_g1_abi_sizes :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Echo_Manifest_64), 64)
	testing.expect_value(t, align_of(Echo_Manifest_64), 64)
	testing.expect(t, size_of(Crown_Core_State) <= 16384, "Crown_Core_State exceeds 16 KiB")
	testing.expect_value(t, BODILY_MOUNT_MASK, OCELLUS_BIT_DARK | OCELLUS_BIT_DIALECTIC)
	testing.expect_value(t, BODILY_MOUNT_MASK & SPECIALIST_SPELL_MASK, u8(0))
}

@(test)
test_cd1_g2_ariadne_and_oracles :: proc(t: ^testing.T) {
	r := run_cd1_g2_ariadne()
	testing.expect_value(t, r.xor_d1_verdict, Crown_Verdict_Kind.Stay_Blind_Rent_Optimal)
	testing.expect_value(t, r.xor_d1_cost, i64(200))
	testing.expect_value(t, r.xor_d2_probe, i8(1)) // P_y first!
	testing.expect_value(t, r.xor_d2_cost, i64(16))
	testing.expect_value(t, r.fl08_verdict, Crown_Verdict_Kind.Stay_Blind_Rent_Optimal)
	testing.expect_value(t, r.fl08_cost, i64(8))
	testing.expect_value(t, r.arm_read_probe, i8(0))
	testing.expect_value(t, r.arm_read_cost, i64(8))
	testing.expect_value(t, r.arm_tight_verdict, Crown_Verdict_Kind.Controlled_Retreat)
	testing.expect_value(t, r.cycle_verdict, Crown_Verdict_Kind.Controlled_Retreat)
	testing.expect_value(t, r.unsafe_blocked_cost, i64(48))
	testing.expect_value(t, r.leak_blocked_cost, i64(48))
	testing.expect(t, r.overflow_rejected, "overflow check failed")
	testing.expect_value(t, r.oracle_cases, u32(4096))
	testing.expect_value(t, r.oracle_mismatches, u32(0))
	testing.expect_value(t, r.adv_oracle_cases, u32(1024))
	testing.expect_value(t, r.adv_oracle_mismatches, u32(0))
	testing.expect(t, r.d3_cost_match, "depth-3 alpha-beta diverged")
	testing.expect(t, r.d3_pruned_nodes <= r.d3_naive_nodes, "pruning increased nodes")
	testing.expect(t, r.fl08_stay_blind_at > 0, "FL-08 knee missing")
}

@(test)
test_cd1_g3_arbiter_narcissus_fiber :: proc(t: ^testing.T) {
	r := run_cd1_g3_arbiter()
	testing.expect_value(t, r.narcissus_perms_checked, u32(24))
	testing.expect_value(t, r.narcissus_order_flips, u32(0))
	testing.expect_value(t, r.narcissus_d_testimony, u32(2))
	testing.expect(t, r.narcissus_same_conflict, "missing same-root conflict")
	testing.expect(t, r.narcissus_contested, "missing contested flag")
	testing.expect_value(t, r.clone100_d_testimony, u32(1))
	testing.expect(t, r.clone100_echo_unanchored, "100 clones must stay Flat_Unanchored")
	testing.expect(t, r.clone100_dark_override, "Dark Eye dissenter must contest 100 clones")
	testing.expect_value(t, r.polarity_vetoes_ok, r.polarity_vetoes_total)
	testing.expect(t, r.polarity_weak_allowed, "optional weakening blocked")
	testing.expect(t, r.polarity_mdl_subsumed_ok, "MDL subsumption failed")
	testing.expect_value(t, r.fiber_pairs_total, u32(65536))
	testing.expect_value(t, r.fiber_invariant_01, u32(25740))
	testing.expect_value(t, r.fiber_align_dep_01, u32(39796))
}

@(test)
test_cd1_g4_g5_court_and_veil :: proc(t: ^testing.T) {
	r := run_cd1_g4_court()
	run_cd1_g5_veil(&r)
	testing.expect(t, r.optimist.trap_deaths > 1000, "Optimist_First should hit traps")
	testing.expect_value(t, r.blind_sc.total_cost, i64(31477))
	testing.expect_value(t, r.two_phase_untrimmed.total_cost, i64(31854))
	testing.expect_value(t, r.refined_two_phase.total_cost, i64(28887))
	testing.expect_value(t, r.refined_two_phase.trap_deaths, u32(0))
	testing.expect_value(t, r.direct_inline_equiv.total_cost, i64(28887))
	testing.expect_value(t, r.axis_spoof_raw_ham, u32(4))
	testing.expect_value(t, r.axis_spoof_diff, u32(1))
	testing.expect(t, r.axis_spoof_blocked, "7 vs 8 rollover not blocked")
	testing.expect_value(t, r.axis_heretic_diff, u32(4))
	testing.expect(t, r.axis_heretic_admitted, "Heretic rejected")
	testing.expect(t, r.vconst_valid_approved, "valid proposal refused")
	testing.expect_value(t, r.vconst_blocked, r.vconst_injected)
	testing.expect(t, r.stealth_adaptive_leak, "adaptive leak not caught")
	testing.expect(t, r.stealth_adaptive_block, "adaptive outcome leak not caught")
	testing.expect(t, r.veil_exact_tie, "veil inline vs echo mismatch")
}

@(test)
test_cd1_g6_cold_h_inproc :: proc(t: ^testing.T) {
	dir := "G:\\crown-dialectic-target\\unit_cold_h"
	st := cd_build_sample_core()
	wr := cd_cold_h_write(dir, &st)
	testing.expect(t, wr.ok, "Cold-H write failed")
	rd, rebuilt := cd_cold_h_verify(dir)
	testing.expect(t, rd.ok, "Cold-H verify failed")
	testing.expect_value(t, rd.incarnation_written, u32(1))
	testing.expect_value(t, rd.incarnation_reopened, u32(2))
	testing.expect_value(t, rd.stale_leases_revoked, u32(2))
	testing.expect_value(t, rd.reopen_payload_bytes, u64(0))
	testing.expect_value(t, rd.reopen_payload_sha_checks, u64(0))
	testing.expect_value(t, rd.max_live_handles, u32(0))
	testing.expect_value(t, string(wr.state_digest_hex[:]), string(rd.state_digest_hex[:]))
	testing.expect_value(t, rebuilt.mounted_mask, BODILY_MOUNT_MASK)
}

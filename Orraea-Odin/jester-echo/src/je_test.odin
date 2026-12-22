package jester_echo

import "core:testing"

@(test)
test_je1_g1_g2_arena_last_child :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Echo_Manifest_64), 64)
	testing.expect_value(t, align_of(Echo_Manifest_64), 64)
	testing.expect_value(t, size_of(Spell_AST_32), 32)
	testing.expect_value(t, align_of(Spell_AST_32), 32)
	testing.expect_value(t, size_of(Jester_Court_Arena_7872), 7872)
	testing.expect_value(t, align_of(Jester_Court_Arena_7872), 64)

	r := run_je1_g2_arena()
	testing.expect_value(t, r.unreachable_pool_bytes, u32(0))
	testing.expect_value(t, r.perms_checked, u32(5040))
	testing.expect_value(t, r.slot6_survived, u32(5040))
	testing.expect(t, r.stale_gen_refused, "stale gen accepted")
	testing.expect(t, r.corrupt_digest_refused, "corrupt digest accepted")
	testing.expect(t, r.oversized_513_dropped, "513 B not dropped")
	testing.expect(t, r.sticky_hazard_flag, "sticky hazard flag missing")
	testing.expect(t, r.non_hazard_drop_flagged, "non-hazard drop not flagged")
	testing.expect(t, r.delta_e_echo_zero, "Echo changed event_clock")
	testing.expect(t, r.math_not_phys_isolated, "Echo granted physical auth")
	testing.expect(t, r.dark_touch_anchors, "Dark touch failed to anchor")
}

@(test)
test_je1_g5_covers_and_block4 :: proc(t: ^testing.T) {
	rep, _, _, ok := run_je1_g5_covers()
	testing.expect(t, ok, "cover synthesis failed")
	testing.expect_value(t, rep.c1_checked, u32(32))
	testing.expect_value(t, rep.c2_checked, u32(496))
	testing.expect_value(t, rep.c3_checked, u32(4960))
	testing.expect_value(t, rep.c3_blind_4parities, u32(1240))
	testing.expect(t, rep.c3_foil_x0123_all_zero, "x0123 foil visible on c3")
	testing.expect(t, rep.c4_baseline_len <= 98, "baseline CA(4) > 98 rows")
	testing.expect_value(t, rep.c4_baseline_checked, u32(35960))
	testing.expect(t, rep.c4_zero_row_locked, "row 0 != 0")
	testing.expect(t, rep.c4_q_max_bound <= 262, "Q_max > 262")
	testing.expect(t, rep.k5_mixed_silent_escapes > 0, "expected k=5 mixed silent escapes")
	testing.expect(t, rep.block4_len <= 40, "Block-4 > 40 rows")
	testing.expect(t, rep.block4_bytes <= 160, "Block-4 > 160 B")
	testing.expect_value(t, rep.block4_intra_checked, u32(280))
	testing.expect(t, rep.block4_verifier_in_512b, "Block-4 exceeded 512 B scratch")
}

@(test)
test_je1_g3_acquire_drift_and_refusals :: proc(t: ^testing.T) {
	_, ca4, _, ok := run_je1_g5_covers()
	testing.expect(t, ok, "cover synthesis failed")
	sc := new(Acquire_Scratch)
	defer free(sc)
	foil := Black_Box{sup = {0, 1, 2, 3, 0, 0, 0, 0}, sup_len = 4, table = 0x6996}
	fr := je_learn(&foil, sc, 32, 4, &ca4, Recipe_4B{0, 1, 0, 1}, 640, true, HC_O1_BUCKET)
	testing.expect_value(t, fr.status, Acquire_Status.Certified_Complete)
	testing.expect(t, je_verify_laws_equal(foil.sup[:4], 0x6996, fr.support[:fr.sup_len], fr.table), "foil mismatch")

	da := Black_Box{sup = {0, 0, 0, 0, 0, 0, 0, 0}, sup_len = 1, table = 0b10, drift_at = 8}
	ra := je_learn(&da, sc, 32, 4, &ca4, Recipe_4B{0, 1, 0, 1}, 640, true, HC_NONE)
	testing.expect_value(t, ra.status, Acquire_Status.Non_Stationary_Drift_Detected)
	testing.expect_value(t, je_learn(&foil, sc, 32, 0, &ca4, Recipe_4B{}, 640, false, HC_NONE).status, Acquire_Status.No_Bound_Refused)
	testing.expect_value(t, je_learn(&foil, sc, 32, 4, &ca4, Recipe_4B{}, 32,  false, HC_NONE).status, Acquire_Status.Unresolved)
}

@(test)
test_je1_g6_jester_spell_witness :: proc(t: ^testing.T) {
	r := run_je1_g6_jester()
	testing.expect(t, r.shallow_r1b_leaks, "expected shallow leak")
	testing.expect_value(t, r.transitive_t_elig_l2, u64(9))
	testing.expect(t, r.transitive_r1b_blocked, "transitive R1-B failed")
	testing.expect(t, r.r2_minimax_active, "R2 missing")
	testing.expect(t, r.r2_catalyst_credit_zero, "catalyst credit leak")
	testing.expect(t, r.false_chorus_unique_ok, "unique fiber failed")
	testing.expect(t, r.false_chorus_inv_ok, "invariant fiber failed")
	testing.expect(t, r.false_chorus_ambig_refused, "ambig fiber accepted")
	testing.expect_value(t, r.fiber_pairs_total, u32(65536))
	testing.expect_value(t, r.fiber_invariant_01, u32(25740))
	testing.expect_value(t, r.fiber_align_dep_01, u32(39796))
	testing.expect(t, r.adapt_mux_stealth_blocked, "Adapt_Mux leak accepted")
	testing.expect_value(t, r.wp_timeout_status, Witness_Status.Budget_Exhausted_Unresolved)
	testing.expect_value(t, r.wp_static_imp_status, Witness_Status.Certified_Static_Impossible)
	testing.expect_value(t, r.wp_interv_split_status, Witness_Status.Requires_Intervention)
}

@(test)
test_je1_g7_cold_h_inproc :: proc(t: ^testing.T) {
	_, ca4, blk4, ok := run_je1_g5_covers()
	testing.expect(t, ok, "cover synthesis failed")
	dir := "G:\\jester-echo-target\\unit_cold_h"
	gene := Recipe_4B{0, 1, 1, 1}
	wr := je_cold_h_write(dir, gene, &ca4, &blk4)
	testing.expect(t, wr.ok, "Cold-H write failed")
	rd, rgene, rca4, rblk4 := je_cold_h_verify(dir)
	testing.expect(t, rd.ok, "Cold-H verify failed")
	testing.expect(t, rd.pe_zeroed, "P_e not zeroed")
	testing.expect_value(t, rd.ca4_reverified, u32(35960))
	testing.expect_value(t, rgene, gene)
	testing.expect_value(t, rca4.len, ca4.len)
	testing.expect_value(t, rblk4.len, blk4.len)
	testing.expect_value(t, rd.reopen_payload_bytes, u64(0))
	testing.expect_value(t, rd.max_live_handles, u32(0))
	testing.expect_value(t, string(wr.state_digest_hex[:]), string(rd.state_digest_hex[:]))
}

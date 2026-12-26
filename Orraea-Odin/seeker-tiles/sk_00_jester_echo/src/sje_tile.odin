package sk_jester_echo

import je "../../../jester-echo/src"

Sje_Outcome :: struct {
	mother:                 Sje_Mother_64,
	receipt:                Sje_Receipt_64,
	state:                  Sje_State_64,
	snap:                   [8]u64,
	all_ok:                 bool,
	donor_abi_ok:           bool,
	arena_ok:               bool,
	covers_ok:              bool,
	acquire_ok:             bool,
	jester_ok:              bool,
	refusal_probe_ok:       bool,
	c3_blind_4parities:     u32,
	c4_q_max_bound:         u32,
	k5_mixed_escapes:       u32,
	drift_detected:         bool,
	no_bound_refused:       bool,
	budget_unresolved:      bool,
	stale_gen_refused:      bool,
	corrupt_digest_refused: bool,
	ambig_fiber_refused:    bool,
	stealth_leak_blocked:   bool,
}

sje_run_tile :: proc() -> (out: Sje_Outcome) {
	out.donor_abi_ok = size_of(je.Echo_Manifest_64) == 64 &&
		align_of(je.Echo_Manifest_64) == 64 &&
		size_of(je.Spell_AST_32) == 32 &&
		align_of(je.Spell_AST_32) == 32 &&
		size_of(je.Jester_Court_Arena_7872) == 7872 &&
		align_of(je.Jester_Court_Arena_7872) == 64

	// 1. Real Jester Echo arena + 5,040 permutation survival + isolation checks.
	ar := je.run_je1_g2_arena()
	out.stale_gen_refused = ar.stale_gen_refused
	out.corrupt_digest_refused = ar.corrupt_digest_refused
	out.arena_ok = out.donor_abi_ok &&
		ar.unreachable_pool_bytes == 0 &&
		ar.perms_checked == 5040 &&
		ar.slot6_survived == 5040 &&
		ar.stale_gen_refused &&
		ar.corrupt_digest_refused &&
		ar.oversized_513_dropped &&
		ar.sticky_hazard_flag &&
		ar.non_hazard_drop_flagged &&
		ar.delta_e_echo_zero &&
		ar.math_not_phys_isolated &&
		ar.dark_touch_anchors

	// 2. Real cover synthesis (C1..C4 + k=5 honesty + Block-4 in 512 B scratch).
	cov, ca4, _, cov_ok := je.run_je1_g5_covers()
	out.c3_blind_4parities = cov.c3_blind_4parities
	out.c4_q_max_bound = cov.c4_q_max_bound
	out.k5_mixed_escapes = cov.k5_mixed_silent_escapes
	out.covers_ok = cov_ok &&
		cov.c1_checked == 32 &&
		cov.c2_checked == 496 &&
		cov.c3_checked == 4960 &&
		cov.c3_blind_4parities == 1240 &&
		cov.c3_foil_x0123_all_zero &&
		cov.c4_baseline_len <= 98 &&
		cov.c4_baseline_checked == 35960 &&
		cov.c4_zero_row_locked &&
		cov.c4_q_max_bound <= 262 &&
		cov.k5_mixed_silent_escapes > 0 &&
		cov.block4_len <= 40 &&
		cov.block4_bytes <= 160 &&
		cov.block4_intra_checked == 280 &&
		cov.block4_verifier_in_512b

	// 3. Real active acquisition: 4-var parity foil + drift + fail-closed refusals.
	sc := new(je.Acquire_Scratch)
	defer free(sc)
	foil := je.Black_Box{sup = {0, 1, 2, 3, 0, 0, 0, 0}, sup_len = 4, table = 0x6996}
	fr := je.je_learn(&foil, sc, 32, 4, &ca4, je.Recipe_4B{0, 1, 0, 1}, 640, true, je.HC_O1_BUCKET)
	foil_eq := je.je_verify_laws_equal(foil.sup[:4], 0x6996, fr.support[:fr.sup_len], fr.table)

	da := je.Black_Box{sup = {0, 0, 0, 0, 0, 0, 0, 0}, sup_len = 1, table = 0b10, drift_at = 8}
	ra := je.je_learn(&da, sc, 32, 4, &ca4, je.Recipe_4B{0, 1, 0, 1}, 640, true, je.HC_NONE)
	rb := je.je_learn(&foil, sc, 32, 0, &ca4, je.Recipe_4B{}, 640, false, je.HC_NONE)
	ru := je.je_learn(&foil, sc, 32, 4, &ca4, je.Recipe_4B{}, 32, false, je.HC_NONE)

	out.drift_detected = ra.status == .Non_Stationary_Drift_Detected
	out.no_bound_refused = rb.status == .No_Bound_Refused
	out.budget_unresolved = ru.status == .Unresolved
	out.acquire_ok = fr.status == .Certified_Complete && foil_eq &&
		out.drift_detected && out.no_bound_refused && out.budget_unresolved

	// 4. Real transitive Jester + Spell_AST_32 False Chorus + witness pair verifier.
	js := je.run_je1_g6_jester()
	out.ambig_fiber_refused = js.false_chorus_ambig_refused
	out.stealth_leak_blocked = js.adapt_mux_stealth_blocked
	out.jester_ok = js.shallow_r1b_leaks &&
		js.transitive_t_elig_l2 == 9 &&
		js.transitive_r1b_blocked &&
		js.r2_minimax_active &&
		js.r2_catalyst_credit_zero &&
		js.false_chorus_unique_ok &&
		js.false_chorus_inv_ok &&
		js.false_chorus_ambig_refused &&
		js.fiber_pairs_total == 65536 &&
		js.fiber_invariant_01 == 25740 &&
		js.fiber_align_dep_01 == 39796 &&
		js.adapt_mux_stealth_blocked &&
		js.wp_timeout_status == .Budget_Exhausted_Unresolved &&
		js.wp_static_imp_status == .Certified_Static_Impossible &&
		js.wp_interv_split_status == .Requires_Intervention

	refusals := u8(0)
	if out.stale_gen_refused { refusals += 1 }
	if out.corrupt_digest_refused { refusals += 1 }
	if out.drift_detected { refusals += 1 }
	if out.no_bound_refused { refusals += 1 }
	if out.budget_unresolved { refusals += 1 }
	if out.ambig_fiber_refused { refusals += 1 }
	if out.stealth_leak_blocked { refusals += 1 }
	out.refusal_probe_ok = refusals == 7

	out.all_ok = out.arena_ok && out.covers_ok && out.acquire_ok && out.jester_ok && out.refusal_probe_ok

	flags := u32(0)
	if out.arena_ok { flags |= SJE_FLAG_ARENA_OK }
	if out.covers_ok { flags |= SJE_FLAG_COVERS_OK }
	if out.acquire_ok { flags |= SJE_FLAG_ACQUIRE_OK }
	if out.jester_ok { flags |= SJE_FLAG_JESTER_OK }
	if out.refusal_probe_ok { flags |= SJE_FLAG_REFUSAL_OK }

	out.mother = sje_make_mother(flags, ar.arena_bytes, ar.manifest_bytes, ar.ast_bytes, cov.block4_bytes)
	out.receipt = Sje_Receipt_64{
		magic_ver            = SJE_MAGIC,
		belnap               = SJE_BELNAP_TRUE if out.all_ok else SJE_BELNAP_FALSE,
		all_ok               = 1 if out.all_ok else 0,
		ocellus_slots_added  = 0,
		refusals_verified    = refusals,
		perms_checked        = ar.perms_checked,
		slot6_survived       = ar.slot6_survived,
		c4_baseline_len      = u32(cov.c4_baseline_len),
		c4_baseline_checked  = cov.c4_baseline_checked,
		block4_len           = u32(cov.block4_len),
		block4_intra_checked = cov.block4_intra_checked,
		foil_queries         = fr.queries,
		fiber_pairs_total    = js.fiber_pairs_total,
		fiber_invariant_01   = js.fiber_invariant_01,
		fiber_align_dep_01   = js.fiber_align_dep_01,
		k5_mixed_escapes     = cov.k5_mixed_silent_escapes,
		transitive_t_elig    = js.transitive_t_elig_l2,
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = sje_crc32_bytes(raw_r[:60])

	out.state = Sje_State_64{
		step_clk            = u64(ar.perms_checked) + u64(cov.c4_baseline_checked),
		flags               = flags,
		ocellus_slots_added = 0,
		all_ok              = 1 if out.all_ok else 0,
		checks_passed       = 4,
		refusals_seen       = u32(refusals),
		last_digest_lo      = u64(cov.c4_baseline_checked) | (u64(cov.block4_intra_checked) << 32),
		last_digest_hi      = u64(js.fiber_invariant_01) ~ (u64(out.receipt.checksum_crc32) << 16),
		rng_state           = 0x534A_455F_3230_3236,
	}
	out.snap = [8]u64{
		u64(ar.perms_checked),
		u64(ar.slot6_survived),
		u64(cov.c4_baseline_checked),
		u64(cov.block4_intra_checked),
		u64(fr.queries),
		u64(js.fiber_invariant_01),
		u64(js.fiber_align_dep_01),
		u64(out.receipt.checksum_crc32),
	}
	return out
}

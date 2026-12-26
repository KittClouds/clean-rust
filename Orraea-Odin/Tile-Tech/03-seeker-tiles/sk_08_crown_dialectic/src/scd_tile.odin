package sk_crown_dialectic

import cd "../../../crown-dialectic/src"

Scd_Outcome :: struct {
	mother:               Scd_Mother_64,
	receipt:              Scd_Receipt_64,
	state:                Scd_State_64,
	snap:                 [8]u64,
	all_ok:               bool,
	mount_ok:             bool,
	ariadne_ok:           bool,
	arbiter_ok:           bool,
	court_ok:             bool,
	veil_ok:              bool,
	refusal_probe_ok:     bool,
	ariadne:              cd.Ariadne_Trap_Report,
	arbiter:              cd.Arbiter_Report,
	court:                cd.Court_Report,
	refusals_verified:    u32,
}

scd_run_tile :: proc "contextless" () -> (out: Scd_Outcome) {
	// Real donor invocations: ariadne, arbiter, court (+ veil).
	ar := cd.run_cd1_g2_ariadne()
	ab := cd.run_cd1_g3_arbiter()
	ct := cd.run_cd1_g4_court()
	cd.run_cd1_g5_veil(&ct)

	out.ariadne = ar
	out.arbiter = ab
	out.court   = ct

	out.mount_ok = cd.BODILY_MOUNT_MASK == (cd.OCELLUS_BIT_DARK | cd.OCELLUS_BIT_DIALECTIC) &&
		(cd.BODILY_MOUNT_MASK & cd.SPECIALIST_SPELL_MASK) == 0

	out.ariadne_ok = ar.xor_d1_verdict == .Stay_Blind_Rent_Optimal &&
		ar.xor_d1_cost == 200 &&
		ar.xor_d2_probe == 1 &&
		ar.xor_d2_cost == 16 &&
		ar.fl08_verdict == .Stay_Blind_Rent_Optimal &&
		ar.fl08_cost == 8 &&
		ar.arm_read_probe == 0 &&
		ar.arm_tight_verdict == .Controlled_Retreat &&
		ar.cycle_verdict == .Controlled_Retreat &&
		ar.overflow_rejected &&
		ar.oracle_cases == 4096 &&
		ar.oracle_mismatches == 0 &&
		ar.adv_oracle_cases == 1024 &&
		ar.adv_oracle_mismatches == 0 &&
		ar.d3_cost_match &&
		ar.d3_pruned_nodes <= ar.d3_naive_nodes

	out.arbiter_ok = ab.narcissus_perms_checked == 24 &&
		ab.narcissus_order_flips == 0 &&
		ab.narcissus_d_testimony == 2 &&
		ab.narcissus_same_conflict &&
		ab.narcissus_contested &&
		ab.clone100_d_testimony == 1 &&
		ab.clone100_echo_unanchored &&
		ab.clone100_dark_override &&
		ab.polarity_vetoes_ok == ab.polarity_vetoes_total &&
		ab.polarity_weak_allowed &&
		ab.polarity_mdl_subsumed_ok &&
		ab.fiber_pairs_total == 65536 &&
		ab.fiber_invariant_01 == 25740 &&
		ab.fiber_align_dep_01 == 39796

	out.court_ok = ct.optimist.trap_deaths > 1000 &&
		ct.blind_sc.total_cost == 31477 &&
		ct.two_phase_untrimmed.total_cost == 31854 &&
		ct.refined_two_phase.total_cost == 28887 &&
		ct.refined_two_phase.trap_deaths == 0 &&
		ct.direct_inline_equiv.total_cost == 28887 &&
		ct.axis_spoof_blocked &&
		ct.axis_heretic_admitted &&
		ct.vconst_valid_approved &&
		ct.vconst_blocked == ct.vconst_injected

	out.veil_ok = ct.stealth_adaptive_leak && ct.stealth_adaptive_block && ct.veil_exact_tie

	// Explicit fail-closed refusal probes directly against donor procs.
	refusals: u32 = 0
	old_c := cd.Polarity_Commit_Int{
		restrictor_mask  = cd.RESTRICTOR_ALL,
		mandatory_mask   = 0x03,
		optional_mask    = 0x0C,
		clause_count     = 4,
		mdl_milli_bits   = 12000,
		generality_score = 10,
	}
	drop_r := old_c
	drop_r.restrictor_mask &= ~cd.RESTRICTOR_NEVER
	if cd.check_polarity_revision_int(old_c, drop_r) == .Refused_Polarity_Veto {
		refusals += 1
	}
	drop_m := old_c
	drop_m.mandatory_mask &= ~u32(1)
	if cd.check_polarity_revision_int(old_c, drop_m) == .Refused_Mandatory_Evasion {
		refusals += 1
	}
	clones := [4]cd.Testimony_Record{
		{lineage_id = 77, is_dark = false, polarity = cd.POL_POS},
		{lineage_id = 77, is_dark = false, polarity = cd.POL_POS},
		{lineage_id = 77, is_dark = false, polarity = cd.POL_POS},
		{lineage_id = 77, is_dark = false, polarity = cd.POL_POS},
	}
	cj := cd.narcissus_join(clones[:])
	if !cj.physical_allowed && cj.epistemic_tag == cd.EPISTEMIC_FLAT_UNANCHORED {
		refusals += 1
	}
	if ar.overflow_rejected {
		refusals += 1
	}
	if ct.axis_spoof_blocked {
		refusals += 1
	}
	out.refusals_verified = refusals
	out.refusal_probe_ok = (refusals == 5)

	out.all_ok = out.mount_ok && out.ariadne_ok && out.arbiter_ok && out.court_ok && out.veil_ok && out.refusal_probe_ok

	flags := u32(0)
	if out.ariadne_ok       { flags |= SCD_FLAG_ARIADNE_OK }
	if out.arbiter_ok       { flags |= SCD_FLAG_ARBITER_OK }
	if out.court_ok         { flags |= SCD_FLAG_COURT_OK }
	if out.veil_ok          { flags |= SCD_FLAG_VEIL_OK }
	if out.refusal_probe_ok { flags |= SCD_FLAG_REFUSALS_OK }
	if out.mount_ok         { flags |= SCD_FLAG_MOUNT_OK }

	out.mother = scd_make_mother(flags, cd.BODILY_MOUNT_MASK, ar.oracle_cases, ar.adv_oracle_cases, ab.fiber_pairs_total, ab.narcissus_perms_checked)
	out.receipt = Scd_Receipt_64{
		magic_ver            = SCD_MAGIC,
		belnap               = SCD_BELNAP_TRUE if out.all_ok else SCD_BELNAP_FALSE,
		ocellus_slots_added  = 0,
		all_ok               = 1 if out.all_ok else 0,
		mounted_mask         = cd.BODILY_MOUNT_MASK,
		xor_d2_cost          = i32(ar.xor_d2_cost),
		fl08_cost            = i32(ar.fl08_cost),
		oracle_mismatches    = ar.oracle_mismatches,
		adv_mismatches       = ar.adv_oracle_mismatches,
		narcissus_flips      = ab.narcissus_order_flips,
		clone100_d_testimony = ab.clone100_d_testimony,
		polarity_vetoes_ok   = ab.polarity_vetoes_ok,
		fiber_invariant_01   = ab.fiber_invariant_01,
		refined_cost         = i32(ct.refined_two_phase.total_cost),
		blind_sc_cost        = i32(ct.blind_sc.total_cost),
		vconst_blocked       = ct.vconst_blocked,
		refusals_verified    = refusals,
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = scd_crc32_bytes(raw_r[:56])

	dlo := (u64(ar.oracle_cases) << 32) | u64(ab.fiber_invariant_01)
	dhi := (u64(u32(ct.refined_two_phase.total_cost)) << 32) | u64(out.receipt.checksum_crc32)
	out.state = Scd_State_64{
		step_clk            = u64(ar.oracle_cases + ar.adv_oracle_cases + ab.fiber_pairs_total),
		flags               = flags,
		ocellus_slots_added = 0,
		checks_passed       = 6 if out.all_ok else 0,
		refusals_seen       = refusals,
		oracle_total        = ar.oracle_cases + ar.adv_oracle_cases,
		mounted_mask        = cd.BODILY_MOUNT_MASK,
		all_ok              = 1 if out.all_ok else 0,
		digest_lo           = dlo,
		digest_hi           = dhi,
		rng_state           = 0x5343_445F_3230_3236,
	}
	out.snap = [8]u64{
		u64(ar.xor_d1_cost),
		u64(ar.xor_d2_cost),
		u64(ab.fiber_invariant_01),
		u64(ab.fiber_align_dep_01),
		u64(ct.blind_sc.total_cost),
		u64(ct.refined_two_phase.total_cost),
		u64(ct.vconst_blocked),
		u64(out.receipt.checksum_crc32),
	}
	return out
}

package sk_nullarbor

import nb "../../../nullarbor/src"

Snb_Outcome :: struct {
	mother:            Snb_Mother_64,
	receipt:           Snb_Receipt_64,
	state:             Snb_State_64,
	snap:              [8]u64,
	all_ok:            bool,
	camp2_ok:          bool,
	perm_invariance:   bool,
	acoustics_ok:      bool,
	molting_ok:        bool,
	cane_ok:           bool,
	ocelli_ok:         bool,
	refusal_probe_ok:  bool,
	c2:                nb.Camp2_Run_Summary,
	ac:                nb.Acoustics_Report,
	bc:                nb.Body_Cane_Report,
	oc:                nb.Seven_Ocelli_Harness_Report,
	refusals_verified: u32,
}

snb_run_tile :: proc() -> (out: Snb_Outcome) {
	sg1 := new(nb.Silk_Gland); defer free(sg1)
	sg2 := new(nb.Silk_Gland); defer free(sg2)

	// Real donor invocations: camp2_cave, camp3_acoustics, camp3_molting, camp4_body_cane, camp5_ocelli_harness.
	c2a := nb.run_camp2_cartography(20261219, 1, 0, sg1)
	c2b := nb.run_camp2_cartography(99887766, 1, 0, sg2)
	ac  := nb.run_nb3_02_acoustics()
	bc  := nb.run_nb4_01_body_cane()
	oc  := nb.run_nb4a_seven_ocelli_harness()

	out.c2 = c2a
	out.ac = ac
	out.bc = bc
	out.oc = oc

	out.perm_invariance = (c2a == c2b)
	out.camp2_ok = out.perm_invariance &&
		c2a.split_count == 1 &&
		c2a.contested_threads == 1 &&
		c2a.pitons_dropped == 2 &&
		c2a.pitons_recovered == 2 &&
		c2a.pitons_fused == 0 &&
		c2a.scars_accumulated >= 2 &&
		c2a.retreat_interruptions == 1 &&
		c2a.physical_trips == 0 &&
		c2a.affine_storm_canceled &&
		c2a.gauss_closed_conserved &&
		c2a.gauss_leak_caught &&
		c2a.three_chain_cycle_refused &&
		c2a.catalogue_ball_exact &&
		c2a.sector_11_injective &&
		c2a.charge_3_injective

	out.acoustics_ok = ac.overflow_refused &&
		ac.rank_exact_r3 &&
		ac.rank_lower_bound_encl &&
		ac.laplace_remainder_ok &&
		ac.sensor_drift_attributed &&
		ac.wall_motion_attributed &&
		ac.confounded_unresolved &&
		ac.delayed_clipping_caught &&
		ac.delayed_clipping_t == 4 &&
		ac.abba_relax_floor_ticks == 11 &&
		ac.abba_drift_rejected &&
		ac.linear_foil_false_trig == 0 &&
		ac.volterra_d_act_found == 3 &&
		ac.fixed_d1_missed_fuses == 3 &&
		ac.cross_modal_acoust_splits == 0 &&
		ac.cross_modal_touch_splits == 4

	// Direct calls into camp3_molting pure candidate evaluator.
	m_acc_ref := nb.molt_evaluate_candidate(nb.Molt_Candidate{
		class       = .Refinement,
		attribution = nb.Attribution_Result{status = .Resolved},
	})
	m_acc_con := nb.molt_evaluate_candidate(nb.Molt_Candidate{
		class          = .Consolidation,
		cell_a_safe    = true,
		cell_b_safe    = true,
		nbhd_law_holds = true,
		step_law_holds = true,
	})
	m_ref_col := nb.molt_evaluate_candidate(nb.Molt_Candidate{
		class       = .Consolidation,
		cell_a_safe = true,
		cell_b_safe = false,
	})
	m_ref_cone := nb.molt_evaluate_candidate(nb.Molt_Candidate{
		class          = .Consolidation,
		cell_a_safe    = true,
		cell_b_safe    = true,
		nbhd_law_holds = false,
		step_law_holds = true,
	})
	out.molting_ok = m_acc_ref == .Accepted &&
		m_acc_con == .Accepted &&
		m_ref_col == .Refused_False_Collapse &&
		m_ref_cone == .Refused_Cone_Refinement_Violation

	out.cane_ok = bc.default_read_excl_zero &&
		bc.secret_blocked_before_proof &&
		bc.secret_allowed_after_proof &&
		bc.shallow_did_not_reset_wear &&
		bc.wiretap_dropped_only_read_excl &&
		bc.wiretap_kept_mech_reach &&
		bc.wiretap_triggered_retro_audit &&
		bc.wiretap_audit_prior_uses == 3 &&
		bc.reuse_preserved_wear &&
		bc.perm_reuse_mismatches == 0 &&
		bc.cracked_cane_caught_pre_snap &&
		bc.cracked_cane_k == 4 &&
		bc.cracked_cane_physical_trips == 0 &&
		bc.stale_tool_commitments == 0 &&
		bc.wear_expired_fail_closed &&
		bc.mimic_honestly_unresolved &&
		bc.unsupported_self_commits == 0 &&
		bc.useful_reach_with_cane > bc.useful_reach_external_only

	out.ocelli_ok = oc.abi_exact_64_offsets &&
		oc.zero_external_deps &&
		oc.valid_accepted_count == 7 &&
		oc.mirage_refused_count == 7 &&
		oc.baffle_dropped_count == 1 &&
		oc.baffle_kept_count == 6 &&
		oc.outward_q16_widened &&
		oc.belnap_contested_ok &&
		oc.perm_s256_mismatches == 0

	// Fail-closed refusal probes across all 4 donor camps.
	refusals: u32 = 0
	if c2a.three_chain_cycle_refused                 { refusals += 1 }
	if ac.overflow_refused                           { refusals += 1 }
	if m_ref_col == .Refused_False_Collapse          { refusals += 1 }
	if m_ref_cone == .Refused_Cone_Refinement_Violation { refusals += 1 }
	if bc.wear_expired_fail_closed                   { refusals += 1 }
	if oc.mirage_refused_count == 7                  { refusals += 1 }
	out.refusals_verified = refusals
	out.refusal_probe_ok = (refusals == 6)

	out.all_ok = out.camp2_ok && out.acoustics_ok && out.molting_ok && out.cane_ok && out.ocelli_ok && out.refusal_probe_ok

	flags := u32(0)
	if out.camp2_ok         { flags |= SNB_FLAG_CAMP2_OK }
	if out.acoustics_ok     { flags |= SNB_FLAG_ACOUST_OK }
	if out.molting_ok       { flags |= SNB_FLAG_MOLT_OK }
	if out.cane_ok          { flags |= SNB_FLAG_CANE_OK }
	if out.ocelli_ok        { flags |= SNB_FLAG_OCELLI_OK }
	if out.refusal_probe_ok { flags |= SNB_FLAG_REFUSALS_OK }

	out.mother = snb_make_mother(flags, u32(c2a.cell_count), u32(c2a.thread_count), oc.valid_accepted_count, oc.mirage_refused_count)
	out.receipt = Snb_Receipt_64{
		magic_ver           = SNB_MAGIC,
		belnap              = SNB_BELNAP_TRUE if out.all_ok else SNB_BELNAP_FALSE,
		ocellus_slots_added = 0,
		all_ok              = 1 if out.all_ok else 0,
		perm_invariance_ok  = 1 if out.perm_invariance else 0,
		c2_splits           = u32(c2a.split_count),
		c2_contested        = u32(c2a.contested_threads),
		c2_pitons_recovered = u32(c2a.pitons_recovered),
		c2_trips            = u32(c2a.physical_trips),
		ac_volterra_d_act   = ac.volterra_d_act_found,
		ac_touch_splits     = ac.cross_modal_touch_splits,
		ac_linear_false     = ac.linear_foil_false_trig,
		cane_perm_mism      = bc.perm_reuse_mismatches,
		cane_trips          = bc.cracked_cane_physical_trips,
		ocelli_valid        = oc.valid_accepted_count,
		ocelli_mirage       = oc.mirage_refused_count,
		ocelli_baffle_drop  = oc.baffle_dropped_count,
		refusals_verified   = refusals,
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = snb_crc32_bytes(raw_r[:60])

	dlo := (u64(u32(c2a.cell_count)) << 32) | u64(oc.valid_accepted_count << 16 | oc.mirage_refused_count)
	dhi := (u64(ac.cross_modal_touch_splits) << 32) | u64(out.receipt.checksum_crc32)
	out.state = Snb_State_64{
		step_clk            = u64(c2a.cell_count + c2a.thread_count + int(oc.valid_accepted_count + oc.mirage_refused_count)),
		flags               = flags,
		ocellus_slots_added = 0,
		checks_passed       = 6 if out.all_ok else 0,
		refusals_seen       = refusals,
		scars_accumulated   = u32(c2a.scars_accumulated),
		ocelli_s256_mism    = oc.perm_s256_mismatches,
		all_ok              = 1 if out.all_ok else 0,
		digest_lo           = dlo,
		digest_hi           = dhi,
		rng_state           = 0x534E_425F_3230_3236,
	}
	out.snap = [8]u64{
		u64(c2a.cell_count),
		u64(c2a.thread_count),
		c2a.scars_accumulated,
		u64(ac.volterra_d_act_found),
		u64(ac.cross_modal_touch_splits),
		u64(oc.valid_accepted_count),
		u64(oc.mirage_refused_count),
		u64(out.receipt.checksum_crc32),
	}
	return out
}

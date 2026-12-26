package sk_praxis

import px "../../../praxis/src"

Spx_Outcome :: struct {
	mother:           Spx_Mother_64,
	receipt:          Spx_Receipt_64,
	state:            Spx_State_64,
	snap:             [8]u64,
	all_ok:           bool,
	canon_ok:         bool,
	guard_ok:         bool,
	shelves_ok:       bool,
	decide_ok:        bool,
	anamnesis_ok:     bool,
	refusal_probe_ok: bool,
	canon:            px.Canonical_Report,
	guard:            px.Guard_Report,
	shelves:          px.Shelves_Report,
	decide:           px.Decide_Compile_Report,
	anamnesis:        px.Anamnesis_Govern_Report,
	refusals_verified: u32,
}

spx_run_tile :: proc() -> (out: Spx_Outcome) {
	// Real donor invocations: canonical, guard, shelves, decide_compile, anamnesis_govern.
	can := px.run_pr1_g2_canonicalizer()
	grd := px.run_pr1_g3_belnap_guard()
	shl := px.run_pr1_g4_two_shelves()
	dec := px.run_pr1_g5_decide_and_compile()
	ana := px.run_pr1_g6_anamnesis_and_govern()

	out.canon     = can
	out.guard     = grd
	out.shelves   = shl
	out.decide    = dec
	out.anamnesis = ana

	out.canon_ok = can.pathological_mismatches == 0 &&
		can.random_4000_mismatches == 0 &&
		can.s256_digest_mismatches == 0 &&
		can.sort_leak == 0 &&
		can.coupling_leak == 0 &&
		can.empty_support_lane_ok &&
		can.pathological_max_nodes <= 96 &&
		can.random_max_nodes <= 96

	out.guard_ok = grd.parity_valid_popcnt == 128 &&
		grd.parity_errors == 0 &&
		grd.partial_eval_ambiguous &&
		grd.ec2_picked_bit == 2 &&
		grd.ec2_gain == 1024 &&
		grd.ec2_total_conf == 1024 &&
		grd.po_false_admissions == 0 &&
		!grd.po_sibling_poisoned &&
		grd.po_recovered_exact

	out.shelves_ok = shl.playbook_128_exact &&
		shl.catalyst_64_exact &&
		shl.catalyst_online_match_tax == 0 &&
		shl.chain_l1_credit == 45 &&
		shl.chain_l2_credit == 45 &&
		shl.dual_init_l1_credit == 0 &&
		shl.dual_init_l2_credit == 0 &&
		shl.dual_evicted_count == 1 &&
		shl.dual_survivor_l2_credit == 90 &&
		shl.gestation_protected_new &&
		shl.descendant_kept_runtime_ok &&
		shl.fuzz_dags_checked == 500 &&
		shl.fuzz_conservation_violations == 0

	out.decide_ok = dec.d0_safe_prefix_ok &&
		dec.d0_skew_cliff_blocked &&
		dec.d1_blocked_physical == 1 &&
		dec.d1_blocked_temporal == 1 &&
		dec.d1_chosen_id == 3 &&
		dec.d2_picked_bit == 2 &&
		dec.df01_final_match_trace_diff &&
		dec.df01_full_match_accepted &&
		dec.trace_commutation_violations == 0

	out.anamnesis_ok = ana.metabolic_sketch_16_exact &&
		ana.blocked_scar_64_exact &&
		ana.tombstone_16_exact &&
		ana.backdate_clock_rejected &&
		ana.phys_auth_from_scar_rejected &&
		ana.stale_physical_resurrections == 0 &&
		ana.hop1_idem_ok && ana.hop2_absorb_ok && ana.trace_2hop_ok &&
		ana.anamnesis_net_savings_vs_r0 > 0 &&
		ana.winter_backoff_reached >= 5 &&
		ana.spring_woke_cleanly && ana.spring_backoff_after_wake == 0 &&
		ana.tombstone_cooldown_1 == 26 &&
		ana.tombstone_cooldown_2 == 58 &&
		ana.tombstone_blocked_recompiles > 0 &&
		ana.constitutional_blocks == 4

	// Explicit fail-closed refusal probes directly against donor procs.
	refusals: u32 = 0
	if !px.prefix_braking_ok(8, 2, 2, 3, 1, 8, 5) { refusals += 1 }
	if dec.d0_skew_cliff_blocked                  { refusals += 1 }
	if dec.df01_final_match_trace_diff            { refusals += 1 }
	if ana.backdate_clock_rejected                { refusals += 1 }
	if ana.phys_auth_from_scar_rejected           { refusals += 1 }
	if ana.constitutional_blocks == 4             { refusals += 1 }
	out.refusals_verified = refusals
	out.refusal_probe_ok = (refusals == 6)

	out.all_ok = out.canon_ok && out.guard_ok && out.shelves_ok && out.decide_ok && out.anamnesis_ok && out.refusal_probe_ok

	flags := u32(0)
	if out.canon_ok         { flags |= SPX_FLAG_CANON_OK }
	if out.guard_ok         { flags |= SPX_FLAG_GUARD_OK }
	if out.shelves_ok       { flags |= SPX_FLAG_SHELVES_OK }
	if out.decide_ok        { flags |= SPX_FLAG_DECIDE_OK }
	if out.anamnesis_ok     { flags |= SPX_FLAG_ANAMN_OK }
	if out.refusal_probe_ok { flags |= SPX_FLAG_REFUSALS_OK }

	out.mother = spx_make_mother(flags, shl.fuzz_dags_checked, ana.constitutional_blocks, u32(grd.parity_valid_popcnt))
	out.receipt = Spx_Receipt_64{
		magic_ver             = SPX_MAGIC,
		belnap                = SPX_BELNAP_TRUE if out.all_ok else SPX_BELNAP_FALSE,
		ocellus_slots_added   = 0,
		all_ok                = 1 if out.all_ok else 0,
		empty_support_ok      = 1 if can.empty_support_lane_ok else 0,
		canon_mismatches      = can.pathological_mismatches + can.random_4000_mismatches + can.s256_digest_mismatches,
		parity_errors         = grd.parity_errors,
		po_false_admissions   = grd.po_false_admissions,
		fuzz_violations       = shl.fuzz_conservation_violations,
		chain_l1_credit       = i32(shl.chain_l1_credit),
		dual_survivor_credit  = i32(shl.dual_survivor_l2_credit),
		d1_chosen_id          = u32(dec.d1_chosen_id),
		trace_comm_violations = dec.trace_commutation_violations,
		stale_resurrections   = ana.stale_physical_resurrections,
		tombstone_cd1         = ana.tombstone_cooldown_1,
		tombstone_cd2         = ana.tombstone_cooldown_2,
		constitutional_blocks = ana.constitutional_blocks,
		refusals_verified     = refusals,
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = spx_crc32_bytes(raw_r[:60])

	dlo := (u64(shl.fuzz_dags_checked) << 32) | u64(ana.tombstone_cooldown_2)
	dhi := (u64(u32(ana.anamnesis_net_savings_vs_r0)) << 32) | u64(out.receipt.checksum_crc32)
	out.state = Spx_State_64{
		step_clk            = u64(4000 + shl.fuzz_dags_checked),
		flags               = flags,
		ocellus_slots_added = 0,
		checks_passed       = 6 if out.all_ok else 0,
		refusals_seen       = refusals,
		pathological_max    = can.pathological_max_nodes,
		random_max          = can.random_max_nodes,
		all_ok              = 1 if out.all_ok else 0,
		digest_lo           = dlo,
		digest_hi           = dhi,
		rng_state           = 0x5350_585F_3230_3236,
	}
	out.snap = [8]u64{
		u64(can.pathological_max_nodes),
		u64(can.random_max_nodes),
		u64(grd.parity_valid_popcnt),
		u64(shl.dual_survivor_l2_credit),
		u64(dec.d1_temp_lhs),
		u64(dec.d1_temp_rhs),
		u64(ana.anamnesis_net_savings_vs_r0),
		u64(out.receipt.checksum_crc32),
	}
	return out
}

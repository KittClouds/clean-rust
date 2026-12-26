package sk_exuvia

import ex "../../../exuvia/src"

Sex_Run_Out :: struct {
	mother:               Sex_Mother_64,
	receipt:              Sex_Receipt_64,
	state:                Sex_State_64,
	snap:                 [8]u64,
	aporia_ec2_qa_gain:   u128,
	chorus_focus_k1:      i64,
	chorus_focus_k7:      i64,
	ebch_bilinear_max:    u32,
	devour_meal1_val:     i128,
	devour_meal1_ops:     u32,
	devour_artisan_traps: u32,
	pluck_perm_mm:        u32,
	refusal_probe_ok:     bool,
	checks_ok:            bool,
}

sex_run_tile :: proc() -> (out: Sex_Run_Out) {
	ap := ex.run_da_g5_g6_aporia_and_polymath()
	ch := ex.run_trial1_chorus()
	da := ex.run_da_g1_abi_and_veto()
	eb := ex.run_da_g2_ebch_and_bilinear()
	dv := ex.run_trial4_devour()
	pl := ex.run_trial3_sympathetic_pluck()

	// Cross-check theorem verifier against fast exhaustive (real dark_ebch call)
	tbl: ex.Ebch_Tables
	ex.ebch_tables_init(&tbl)
	th_tot, th_ops, th_can := ex.ebch_verify_k1_5_theorem(&tbl)

	// Fail-closed refusal probes across secret-blind veto, false-analogy foil, k=6 scope cap, and clock collision
	out.refusal_probe_ok = da.veto_secret_refused && pl.foil_caught_pre_trip && pl.foil_retry_blocked && eb.k6_scope_flag_set && ch.clock_collision_rejected

	ap_ok := ap.taxonomy_states_count == 5 && ap.indist_no_false_imposs && ap.ec2_qb_gain == 2500 && ap.ec2_qa_gain == 1875 && ap.spec_compiled_ok && ap.pi_q_solved && ap.polymath_passive_profitable && ap.do_nothing_won
	ch_ok := ch.max_skins == 7 && ch.cross_branch_contamination == 0 && ch.shadow_to_phys_promotions == 0 && ch.dedup_fused_count == 1 && ch.real_latch_graduated
	da_ok := da.size_64_exact && da.full_64bit_consult_kept && da.k_ge_3_contract_ok && da.veto_public_ok && da.secret_swap_divergences == 0 && da.perm_s256_mismatches == 0
	eb_ok := eb.rom_bytes == 104 && eb.k1_5_subsets_checked == 8_303_632 && eb.k1_5_cancellations == 0 && eb.k_le_2_unique_ok == 2_081 && eb.k_le_2_mismatches == 0 && eb.all_2016_latches_ok == 2_016 && th_tot == eb.k1_5_subsets_checked && th_ops == 2_080 && th_can == 0
	dv_ok := dv.max_macros == 8 && dv.splice_shift_exact && dv.splice_holonomy_exact && dv.devoured_obstructions_lost == 0 && dv.baffle_invalidated_macro && dv.meal2_exuvia_twist_traps == 0 && dv.stale_macro_commits == 0
	pl_ok := pl.max_passports == 16 && pl.unverified_auth_promoted == 0 && pl.res_scrambled_matched && pl.res_skew_2x_matched && pl.foil_physical_trips == 0 && pl.perm_s256_mismatches == 0

	flags: u32 = 0
	checks_passed: u32 = 0
	if ap_ok { flags |= SEX_FLAG_APORIA_OK; checks_passed += 1 }
	if ch_ok { flags |= SEX_FLAG_CHORUS_OK; checks_passed += 1 }
	if da_ok { flags |= SEX_FLAG_DARK_ABI_OK; checks_passed += 1 }
	if eb_ok { flags |= SEX_FLAG_EBCH_OK; checks_passed += 1 }
	if dv_ok { flags |= SEX_FLAG_DEVOUR_OK; checks_passed += 1 }
	if pl_ok { flags |= SEX_FLAG_PLUCK_OK; checks_passed += 1 }
	if out.refusal_probe_ok { flags |= SEX_FLAG_REFUSAL_OK; checks_passed += 1 }
	all_ok := ap_ok && ch_ok && da_ok && eb_ok && dv_ok && pl_ok && out.refusal_probe_ok

	out.checks_ok = all_ok
	out.aporia_ec2_qa_gain = ap.ec2_qa_gain
	out.chorus_focus_k1 = ch.focus_tax_k1
	out.chorus_focus_k7 = ch.focus_tax_k7
	out.ebch_bilinear_max = eb.bilinear_probes_max
	out.devour_meal1_val = dv.meal1_n12_val
	out.devour_meal1_ops = u32(dv.meal1_n12_ops)
	out.devour_artisan_traps = dv.meal2_artisan_twist_traps
	out.pluck_perm_mm = pl.perm_s256_mismatches

	out.mother = sex_make_mother(flags)
	out.receipt = Sex_Receipt_64{
		magic_ver            = SEX_MAGIC,
		belnap               = SEX_BELNAP_TRUE if all_ok else SEX_BELNAP_FALSE,
		ocellus_slots_added  = 0,
		refusals_verified    = 4 if out.refusal_probe_ok else 0,
		all_ok               = 1 if all_ok else 0,
		chorus_max_skins     = ch.max_skins,
		chorus_contam        = ch.cross_branch_contamination,
		dark_abi_secret_div  = da.secret_swap_divergences,
		ebch_rom_bytes       = eb.rom_bytes,
		ebch_k1_5_cancel     = eb.k1_5_cancellations,
		ebch_k_le_2_ok       = eb.k_le_2_unique_ok,
		ebch_latches_ok      = eb.all_2016_latches_ok,
		aporia_ec2_qb_gain   = u32(ap.ec2_qb_gain),
		devour_max_macros    = dv.max_macros,
		devour_stale_commits = dv.stale_macro_commits,
		pluck_max_passports  = pl.max_passports,
		pluck_foil_trips     = pl.foil_physical_trips,
		ebch_k1_5_subsets    = u32(eb.k1_5_subsets_checked),
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = sex_crc32_bytes(raw_r[:60])

	out.state = Sex_State_64{
		step_clk       = 6,
		flags          = flags,
		checks_passed  = checks_passed,
		refusals_seen  = 4 if out.refusal_probe_ok else 0,
		all_ok         = 1 if all_ok else 0,
		last_digest_lo = eb.k1_5_subsets_checked ~ (u64(eb.k_le_2_unique_ok) << 32),
		last_digest_hi = u64(ap.ec2_qb_gain) ~ (u64(eb.all_2016_latches_ok) << 16) ~ (u64(th_ops) << 32),
		rng_state      = out.mother.seed_root,
	}
	out.snap = [8]u64{
		eb.k1_5_subsets_checked,
		u64(eb.k_le_2_unique_ok),
		u64(eb.all_2016_latches_ok),
		u64(ap.ec2_qb_gain),
		u64(ch.max_skins),
		u64(dv.max_macros),
		u64(pl.max_passports),
		u64(out.receipt.checksum_crc32),
	}
	return out
}

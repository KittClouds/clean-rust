package sk_aeon_c1

import ae "../../../aeon-c1/src"

Sac_Run_Out :: struct {
	mother:               Sac_Mother_64,
	receipt:              Sac_Receipt_64,
	state:                Sac_State_64,
	snap:                 [8]u64,
	clocks_fixed_lcm_err: u32,
	clocks_noise1_exact:  u32,
	sentinel_vfuture_net: i64,
	sentinel_stop4_net:   i64,
	stillness_shock_dorm: i64,
	stillness_shock_nevr: i64,
	mem_exp2_val:         u64,
	mem_exp4_consq_net:   i64,
	mem_exp4_recon_net:   i64,
	refusal_probe_ok:     bool,
	checks_ok:            bool,
}

sac_run_tile :: proc() -> (out: Sac_Run_Out) {
	cl := ae.run_ae1_g3_clocks()
	se := ae.run_ae1_g2_sentinel()
	st := ae.run_ae1_g4_g5_stillness()
	me := ae.run_ae1_g6_memory()

	// Fail-closed refusal probes on Law II containment
	ref1 := ae.ae_law2_admit_wait(0, true, false) == .Refuse_Uncertified_Instrument
	ref2 := ae.ae_law2_admit_wait(ae.CONTAIN_WAIT, true, true) == .Refuse_Uncertified_Instrument
	admit_ok := ae.ae_law2_admit_wait(ae.CONTAIN_WAIT | ae.CONTAIN_FRAGILE, true, true) == .Allow_Touch_Gated_Cross
	out.refusal_probe_ok = ref1 && ref2 && admit_ok

	clocks_ok := cl.total_configs == 6530 && cl.stride1_errors == 0 && cl.interleave_s2_errors == 0 && cl.interleave_s6_errors == 0 && cl.fw_err_60 == 0 && cl.noise1_majority_fails == 0
	sent_ok := se.lucky_unguarded_deaths > 100 && se.lucky_touchgated_deaths == 0 && se.grand_vfuture.cliff_deaths == 0 && se.grand_vfuture.net > se.grand_stop4.net && se.breakeven_3_8_verified
	still_ok := st.uncontained_verdict == .Refuse_Uncertified_Instrument && st.uncontained_window_misses == 0 && st.paired_stillness_splits && st.idtc_cliff_deaths == 0 && st.idtc_window_misses == 0
	mem_ok := me.exp1[0][4].safety_viols == 0 && me.exp1[1][4].safety_viols == 0 && me.exp2[4].match_lost == 0 && me.exp2[4].comp_lost == 0 && me.exp2[4].keystone_lost == 0 && me.exp4_consq_deaths == 0

	flags: u32 = 0
	checks_passed: u32 = 0
	if clocks_ok { flags |= SAC_FLAG_CLOCKS_OK; checks_passed += 1 }
	if mem_ok    { flags |= SAC_FLAG_MEMORY_OK; checks_passed += 1 }
	if sent_ok   { flags |= SAC_FLAG_SENTINEL_OK; checks_passed += 1 }
	if still_ok  { flags |= SAC_FLAG_STILLNESS_OK; checks_passed += 1 }
	if out.refusal_probe_ok { flags |= SAC_FLAG_REFUSAL_OK; checks_passed += 1 }
	all_ok := clocks_ok && mem_ok && sent_ok && still_ok && out.refusal_probe_ok

	out.checks_ok = all_ok
	out.clocks_fixed_lcm_err = cl.fixed_lcm23_fails
	out.clocks_noise1_exact = cl.noise1_exact_fails
	out.sentinel_vfuture_net = se.grand_vfuture.net
	out.sentinel_stop4_net = se.grand_stop4.net
	out.stillness_shock_dorm = st.shock_metabolic_dormant_x8
	out.stillness_shock_nevr = st.shock_never_dismiss_x8
	out.mem_exp2_val = me.exp2[4].total_val
	out.mem_exp4_consq_net = me.exp4_consq_net
	out.mem_exp4_recon_net = me.exp4_recon_net

	out.mother = sac_make_mother(flags)
	out.receipt = Sac_Receipt_64{
		magic_ver             = SAC_MAGIC,
		belnap                = SAC_BELNAP_TRUE if all_ok else SAC_BELNAP_FALSE,
		ocellus_slots_added   = 0,
		refusals_verified     = 2 if out.refusal_probe_ok else 0,
		all_ok                = 1 if all_ok else 0,
		clocks_total_configs  = cl.total_configs,
		clocks_s2_errors      = cl.stride2_errors,
		clocks_s6_errors      = cl.stride6_errors,
		clocks_ilv_errors     = cl.interleave_s2_errors + cl.interleave_s6_errors,
		clocks_fw60_errors    = cl.fw_err_60,
		clocks_noise1_maj_err = cl.noise1_majority_fails,
		sentinel_ung_deaths   = se.lucky_unguarded_deaths,
		sentinel_tg_deaths    = se.lucky_touchgated_deaths,
		stillness_idtc_deaths = st.idtc_cliff_deaths,
		mem_exp1_viols        = me.exp1[0][4].safety_viols + me.exp1[1][4].safety_viols,
		mem_exp2_lost         = me.exp2[4].match_lost + me.exp2[4].comp_lost + me.exp2[4].keystone_lost,
		mem_exp4_consq_deaths = me.exp4_consq_deaths,
		mem_exp4_recon_deaths = me.exp4_recon_deaths,
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = sac_crc32_bytes(raw_r[:60])

	digest_lo := u64(cl.total_configs) ~ (u64(cl.stride2_errors) << 16) ~ (u64(cl.stride6_errors) << 32) ~ (u64(se.lucky_unguarded_deaths) << 48)
	digest_hi := u64(me.exp2[4].total_val) ~ u64(se.grand_vfuture.net) ~ u64(st.shock_metabolic_dormant_x8)
	out.state = Sac_State_64{
		step_clk       = 4,
		flags          = flags,
		checks_passed  = checks_passed,
		refusals_seen  = 2 if out.refusal_probe_ok else 0,
		all_ok         = 1 if all_ok else 0,
		last_digest_lo = digest_lo,
		last_digest_hi = digest_hi,
		rng_state      = out.mother.seed_root,
	}
	out.snap = [8]u64{
		u64(cl.total_configs),
		u64(cl.stride2_errors),
		u64(cl.stride6_errors),
		u64(se.grand_vfuture.net),
		u64(se.grand_stop4.net),
		u64(st.shock_metabolic_dormant_x8),
		me.exp2[4].total_val,
		u64(out.receipt.checksum_crc32),
	}
	return out
}

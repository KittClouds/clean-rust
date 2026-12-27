package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import pfa "../../shared"
import w2 ".."

f4_comp_name :: proc(c: w2.F4_Comparator_Id) -> string {
	switch c {
	case .C0_XOR_ADDITIVE_3BIT:   return "C0_XOR_ADDITIVE_3BIT"
	case .C1_EXACT_DFA_8STATE:    return "C1_EXACT_DFA_8STATE"
	case .C2_Z8_ABELIAN:          return "C2_Z8_ABELIAN"
	case .C3_S3_NONABELIAN:       return "C3_S3_NONABELIAN"
	case .C4_Q8_CONJ_ONLY:        return "C4_Q8_CONJ_ONLY"
	case .C5_Q8_ANCHORED_REF:     return "C5_Q8_ANCHORED_REF"
	case .C6_D4_NONABELIAN:       return "C6_D4_NONABELIAN"
	case .C7_EXACT_SEQ_UPPER:     return "C7_EXACT_SEQ_UPPER"
	case .C8_ANYONICA_FIB2_BRAID: return "C8_ANYONICA_FIB2_BRAID"
	case .C9_ANYONICA_ISING_BRAID:return "C9_ANYONICA_ISING_BRAID"
	}
	return "UNKNOWN"
}

f4_enum_name :: proc(e: w2.F4_Enum_System_Id) -> string {
	switch e {
	case .ENUM_Z8:       return "Z8"
	case .ENUM_S3:       return "S3"
	case .ENUM_Q8_CONJ:  return "Q8_CONJ"
	case .ENUM_Q8_1R:    return "Q8_1R"
	case .ENUM_Q8_2R:    return "Q8_2R"
	case .ENUM_D4:       return "D4"
	case .ENUM_XOR_3BIT: return "XOR3"
	case .ENUM_OR_3BIT:  return "OR3"
	case .ENUM_ADD_3BIT: return "ADD3"
	}
	return "UNKNOWN"
}

f5_arch_name :: proc(a: w2.F5_Arch_Id) -> string {
	switch a {
	case .M0_FULL_TAPE:             return "M0_FULL_TAPE"
	case .M1_CHECKPOINT_RECOMP:     return "M1_CHECKPOINT_RECOMP"
	case .M2_INVERSE_RECON:         return "M2_INVERSE_RECON"
	case .M3_COUNTERFACTUAL_CREDIT: return "M3_COUNTERFACTUAL_CREDIT"
	case .M4_TRUNCATED_TRACE:       return "M4_TRUNCATED_TRACE"
	case .M5_FWD_ELIGIBILITY:       return "M5_FWD_ELIGIBILITY"
	case .M6_IRREV_OVERWRITE_NEG:   return "M6_IRREV_OVERWRITE_NEG"
	}
	return "UNKNOWN"
}

f6_arm_name :: proc(a: w2.F6_Arm_Id) -> string {
	switch a {
	case .T0_FIXED_CRYSTALLINE: return "T0_FIXED_CRYSTALLINE"
	case .T1_FIXED_MOLTEN:      return "T1_FIXED_MOLTEN"
	case .T2_STATIC_DUAL_BANK:  return "T2_STATIC_DUAL_BANK"
	case .T3_ADAPT_INPLACE:     return "T3_ADAPT_INPLACE"
	case .T4_CHECKED_ATOMIC:    return "T4_CHECKED_ATOMIC"
	case .T5_CHECKED_ROLLBACK:  return "T5_CHECKED_ROLLBACK"
	}
	return "UNKNOWN"
}

f7_pol_name :: proc(p: w2.F7_Obs_Policy) -> string {
	switch p {
	case .OBS_ALL:          return "OBS_ALL"
	case .FALSE_ZERO_ERROR: return "FALSE_ZERO_ERROR"
	case .MASK_AS_MISSING:  return "MASK_AS_MISSING"
	case .SAMPLE_AND_HOLD:  return "SAMPLE_AND_HOLD"
	}
	return "UNKNOWN"
}

main :: proc() {
	out_dir := "."
	if len(os.args) >= 2 { out_dir = os.args[1] }

	r4 := new(w2.F4_Report); defer free(r4)
	r5 := new(w2.F5_Report); defer free(r5)
	r6 := new(w2.F6_Report); defer free(r6)
	r7 := new(w2.F7_Report); defer free(r7)

	t0 := time.now()
	w2.run_f4_chronographia(r4); t1 := time.now()
	w2.run_f5_palin_credit(r5);  t2 := time.now()
	w2.run_f6_metamorphosis(r6); t3 := time.now()
	w2.run_f7_diacrisis(r7);     t4 := time.now()

	ms4 := i64(time.duration_milliseconds(time.diff(t0, t1)))
	ms5 := i64(time.duration_milliseconds(time.diff(t1, t2)))
	ms6 := i64(time.duration_milliseconds(time.diff(t2, t3)))
	ms7 := i64(time.duration_milliseconds(time.diff(t3, t4)))

	fmt.printf("==================================================================================\n")
	fmt.printf("PANTHEON FRONTIER ASCENSION · WAVE II (F4, F5, F6, F7) | elapsed=%d/%d/%d/%d ms\n", ms4, ms5, ms6, ms7)
	fmt.printf("  F4 CHRONOGRAPHIA: rm_axioms=%v conj_blind=%d/8 ref1R=%d/8 ref2R=%d/8 | anc=%d best3b=%d gain=%d | overall=%s\n",
		r4.red_marker.axioms_ok, r4.red_marker.conj_blind_count, r4.red_marker.ref_1r_rescue_count, r4.red_marker.ref_2r_full_rescue,
		r4.q8_anchored_pm, r4.strongest_3bit_pm, r4.credit_gain_pm, pfa.disposition_str(r4.overall_gate))
	for ai in 0 ..< w2.F4_N_ARMS {
		a := r4.arms[ai]
		fmt.printf("    %-24s | clean=%4d loop=%4d gauge=%4d (med=%4d) shake=%4d neg=%4d | B=%3d refB=%2d\n",
			f4_comp_name(a.arm), a.clean_ab_ba_pm, a.loop_repeat_pm, a.gauge_perturbed_pm, a.gauge_perturbed_med_pm,
			a.shake_crossing_pm, a.neg_order_insens_pm, a.state_bytes, a.ref_bytes)
	}

	fmt.printf("  F5 PALIN-CREDIT: m2_exact=%v m3_zero_mm=%v min_ratio_ge256=%d(x100) m6_irrev_fail=%v | overall=%s\n",
		r5.m2_all_exact_1000, r5.m3_zero_credit_mismatch, r5.min_byte_ratio_x100_ge256, r5.m6_irrev_fails, pfa.disposition_str(r5.overall_gate))
	for hi in 0 ..< w2.F5_NUM_HORIZONS {
		m0 := r5.grid[hi][0]; m1 := r5.grid[hi][1]; m2 := r5.grid[hi][2]; m3 := r5.grid[hi][3]; m6 := r5.grid[hi][6]
		fmt.printf("    T=%4d | M0=%6d B | M1=%5d B (mm=%d) | M2=%4d B (ex=%4d, ratio=%.2fx) | M3=%4d B (mm=%d) | M6_irrev_ex=%d\n",
			m0.horizon, m0.peak_bytes, m1.peak_bytes, m1.credit_mismatches, m2.peak_bytes, m2.exact_state_pm,
			f64(m2.byte_ratio_x100) / 100.0, m3.peak_bytes, m3.credit_mismatches, m6.exact_state_pm)
	}

	fmt.printf("  F6 METAMORPHOSIS: transport=%s dual=%s rev_drop=%d tamper_safe=%v mimic_lim=%v | overall=%s\n",
		pfa.disposition_str(r6.transport_gate), pfa.disposition_str(r6.dual_attack_gate), r6.rev_order_drop_pm,
		r6.tamper_safe_ok, r6.mimic_exposes_lim, pfa.disposition_str(r6.overall_gate))
	for ai in 0 ..< 6 {
		a := r6.arms[ai]
		fmt.printf("    %-21s | pre=%4d cs=%4d osc=%4d dual=%4d(g95=%4d) rev=%4d tamp=%4d mimic=%4d B=%d\n",
			f6_arm_name(a.arm), a.pre_g_pm, a.calm_storm_pm, a.osc_regime_pm, a.dual_attack_pm,
			a.g95_conf_pass_pm, a.rev_order_pm, a.tampered_log_pm, a.mimic_poison_pm, a.state_bytes)
	}

	fmt.printf("  F7 DIACRISIS: r2=%s d3=%s d4=%s d5=%s | signed_mism=%dpm unb_mism=%dpm sp_raw=%d->cov=%d | overall=%s\n",
		pfa.disposition_str(r7.r2_gate), pfa.disposition_str(r7.d3_gate), pfa.disposition_str(r7.d4_gate),
		pfa.disposition_str(r7.d5_gate), r7.d4_signed_shift_mismatch_pm, r7.d4_unbiased_shift_mismatch_pm,
		r7.d4_spatial_raw_pm, r7.d4_spatial_cov_pm, pfa.disposition_str(r7.overall_gate))
	for di in 0 ..< 5 {
		d := r7.d4_decoders[di]
		fmt.printf("    D4 %-22s | T0..3=%4d T4..7=%4d cov=%4d unk_rej=%4d null_diff=%d\n",
			d.decoder, d.t0_t3_phase_pm, d.t4_t7_geom_pm, d.in_family_cov_pm, d.unk_reject_pm, d.null_pair_diff)
	}
	fmt.printf("==================================================================================\n")

	b: strings.Builder
	strings.builder_init(&b); defer strings.builder_destroy(&b)
	strings.write_string(&b, "{\n  \"campaign\": \"pantheon-frontier-ascension-v01\",\n  \"attempt\": \"a001\",\n  \"wave\": \"wave2\",\n  \"standing\": \"proposed\",\n  \"qualification\": \"HOLD\",\n")
	fmt.sbprintf(&b, "  \"total_ops\": %d,\n", r4.ops + r5.ops + r6.ops + r7.ops)

	// F4 JSON
	strings.write_string(&b, "  \"f4\": {\n")
	fmt.sbprintf(&b, "    \"overall\": \"%s\", \"axioms_ok\": %s, \"conj_blind\": %d, \"ref1r_rescue\": %d, \"ref2r_rescue\": %d, \"q8_anchored_pm\": %d, \"strongest_3bit_pm\": %d, \"credit_gain_pm\": %d, \"fib2_yb\": %s, \"ising_yb\": %s, \"fib2_ft_claimed\": %s,\n",
		pfa.disposition_str(r4.overall_gate), "true" if r4.red_marker.axioms_ok else "false",
		r4.red_marker.conj_blind_count, r4.red_marker.ref_1r_rescue_count, r4.red_marker.ref_2r_full_rescue,
		r4.q8_anchored_pm, r4.strongest_3bit_pm, r4.credit_gain_pm,
		"true" if r4.fib2_yb_ok else "false", "true" if r4.ising_yb_ok else "false", "true" if r4.fib2_fault_tolerance_claimed else "false")
	strings.write_string(&b, "    \"word_enum\": [")
	for ei in 0 ..< w2.F4_N_ENUM_SYS {
		e := r4.word_enum[ei]
		if ei > 0 { strings.write_byte(&b, ',') }
		strings.write_byte(&b, '{')
		fmt.sbprintf(&b, "\"sys\":\"%s\",\"bin_states\":%d,\"bin_coll\":%d,\"tern_states\":%d,\"tern_coll\":%d",
			f4_enum_name(e.sys), e.bin_reachable_states, e.bin_excess_collisions, e.tern_reachable_states, e.tern_excess_collisions)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "],\n    \"arms\": [")
	for ai in 0 ..< w2.F4_N_ARMS {
		a := r4.arms[ai]
		if ai > 0 { strings.write_byte(&b, ',') }
		strings.write_byte(&b, '{')
		fmt.sbprintf(&b, "\"arm\":\"%s\",\"clean\":%d,\"loop\":%d,\"gauge\":%d,\"gauge_med\":%d,\"shake\":%d,\"neg_insens\":%d,\"bytes\":%d,\"ref_bytes\":%d,\"ops\":%d,\"galois_bits\":%d,\"unitary\":%s",
			f4_comp_name(a.arm), a.clean_ab_ba_pm, a.loop_repeat_pm, a.gauge_perturbed_pm, a.gauge_perturbed_med_pm,
			a.shake_crossing_pm, a.neg_order_insens_pm, a.state_bytes, a.ref_bytes, a.ops, a.max_galois_bits, "true" if a.unitary_ok else "false")
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "]\n  },\n")

	// F5 JSON
	strings.write_string(&b, "  \"f5\": {\n")
	fmt.sbprintf(&b, "    \"overall\": \"%s\", \"m2_exact\": %s, \"m3_zero_mm\": %s, \"min_ratio_x100\": %d, \"m6_irrev_fails\": %s, \"charged_t256_m0_b\": %d, \"charged_t256_m2_b\": %d, \"charged_t256_ratio_x100\": %d,\n",
		pfa.disposition_str(r5.overall_gate), "true" if r5.m2_all_exact_1000 else "false",
		"true" if r5.m3_zero_credit_mismatch else "false", r5.min_byte_ratio_x100_ge256,
		"true" if r5.m6_irrev_fails else "false",
		r5.audit.charged_log_t256_m0_bytes, r5.audit.charged_log_t256_m2_bytes, r5.audit.charged_log_t256_ratio_x100)
	strings.write_string(&b, "    \"grid\": [")
	fg5 := true
	for hi in 0 ..< w2.F5_NUM_HORIZONS {
		for ai in 0 ..< w2.F5_NUM_ARCHS {
			c := r5.grid[hi][ai]
			if !fg5 { strings.write_byte(&b, ',') }
			fg5 = false
			strings.write_byte(&b, '{')
			fmt.sbprintf(&b, "\"T\":%d,\"arch\":\"%s\",\"bytes\":%d,\"ratio_x100\":%d,\"exact_pm\":%d,\"mm\":%d,\"mean_ops\":%d",
				c.horizon, f5_arch_name(c.arch), c.peak_bytes, c.byte_ratio_x100, c.exact_state_pm, c.credit_mismatches, c.mean_total_ops)
			strings.write_byte(&b, '}')
		}
	}
	strings.write_string(&b, "]\n  },\n")

	// F6 JSON
	strings.write_string(&b, "  \"f6\": {\n")
	fmt.sbprintf(&b, "    \"overall\": \"%s\", \"transport\": \"%s\", \"dual\": \"%s\", \"rev_drop\": %d, \"tamper_safe\": %s, \"mimic_lim\": %s,\n",
		pfa.disposition_str(r6.overall_gate), pfa.disposition_str(r6.transport_gate), pfa.disposition_str(r6.dual_attack_gate),
		r6.rev_order_drop_pm, "true" if r6.tamper_safe_ok else "false", "true" if r6.mimic_exposes_lim else "false")
	strings.write_string(&b, "    \"transports\": [")
	for ti in 0 ..< 5 {
		tr := r6.transports[ti]
		if ti > 0 { strings.write_byte(&b, ',') }
		strings.write_byte(&b, '{')
		fmt.sbprintf(&b, "\"name\":\"%s\",\"cur\":%d,\"h1\":%d,\"h32\":%d,\"admit\":%s,\"ok\":%s",
			tr.test_name, tr.commute_cur, tr.commute_h1, tr.commute_h32,
			"true" if tr.actually_admit else "false", "true" if tr.verdict_correct else "false")
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "],\n    \"arms\": [")
	for ai in 0 ..< 6 {
		a := r6.arms[ai]
		if ai > 0 { strings.write_byte(&b, ',') }
		strings.write_byte(&b, '{')
		fmt.sbprintf(&b, "\"arm\":\"%s\",\"pre\":%d,\"cs\":%d,\"osc\":%d,\"dual\":%d,\"g95\":%d,\"rheal\":%d,\"rev\":%d,\"tamp\":%d,\"off\":%d,\"mimic\":%d,\"bytes\":%d",
			f6_arm_name(a.arm), a.pre_g_pm, a.calm_storm_pm, a.osc_regime_pm, a.dual_attack_pm,
			a.g95_conf_pass_pm, a.rule_healed_pm, a.rev_order_pm, a.tampered_log_pm, a.offlog_dmg_pm, a.mimic_poison_pm, a.state_bytes)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "]\n  },\n")

	// F7 JSON
	strings.write_string(&b, "  \"f7\": {\n")
	fmt.sbprintf(&b, "    \"overall\": \"%s\", \"r2\": \"%s\", \"d3\": \"%s\", \"d4\": \"%s\", \"d5\": \"%s\", \"signed_mism\": %d, \"unb_mism\": %d, \"sp_raw\": %d, \"sp_cov\": %d,\n",
		pfa.disposition_str(r7.overall_gate), pfa.disposition_str(r7.r2_gate), pfa.disposition_str(r7.d3_gate),
		pfa.disposition_str(r7.d4_gate), pfa.disposition_str(r7.d5_gate),
		r7.d4_signed_shift_mismatch_pm, r7.d4_unbiased_shift_mismatch_pm, r7.d4_spatial_raw_pm, r7.d4_spatial_cov_pm)
	strings.write_string(&b, "    \"r2_rows\": [")
	for ri in 0 ..< 20 {
		rr := r7.r2_rows[ri]
		if ri > 0 { strings.write_byte(&b, ',') }
		strings.write_byte(&b, '{')
		fmt.sbprintf(&b, "\"scen\":\"%s\",\"pol\":\"%s\",\"acc\":%d,\"tox\":%d,\"tox_red\":%d,\"lock\":%d,\"spur\":%d",
			rr.scenario, f7_pol_name(rr.policy), rr.acc_med_pm, rr.toxic_upd_med, rr.toxic_red_pm, rr.lock_exact_pm, rr.lock_spurious_pm)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "],\n    \"d3_rows\": [")
	for i in 0 ..< 3 {
		d3 := r7.d3_rows[i]
		if i > 0 { strings.write_byte(&b, ',') }
		strings.write_byte(&b, '{')
		fmt.sbprintf(&b, "\"mode\":\"%s\",\"bytes\":%d,\"evals\":%d,\"det\":%d,\"alias\":%d,\"ret\":%d",
			d3.probe_mode, d3.extra_obs_bytes, d3.probe_evals, d3.mimic_detect_pm, d3.rem_alias_pm, d3.retained_g_pm)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "],\n    \"d4_decoders\": [")
	for di in 0 ..< 5 {
		d := r7.d4_decoders[di]
		if di > 0 { strings.write_byte(&b, ',') }
		strings.write_byte(&b, '{')
		fmt.sbprintf(&b, "\"dec\":\"%s\",\"bytes\":%d,\"t0_t3\":%d,\"t4_t7\":%d,\"cov\":%d,\"unk_rej\":%d,\"null_diff\":%d",
			d.decoder, d.feat_bytes, d.t0_t3_phase_pm, d.t4_t7_geom_pm, d.in_family_cov_pm, d.unk_reject_pm, d.null_pair_diff)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "],\n    \"d5_rows\": [")
	for i in 0 ..< 3 {
		d5 := r7.d5_rows[i]
		if i > 0 { strings.write_byte(&b, ',') }
		strings.write_byte(&b, '{')
		fmt.sbprintf(&b, "\"prot\":\"%s\",\"reused\":%d,\"fresh\":%d,\"abst\":%d,\"adm_acc\":%d,\"seal_acc\":%d,\"bias\":%d",
			d5.protocol, d5.reused_queries, d5.fresh_queries, d5.abstain_pm, d5.adm_sel_acc_pm, d5.sealed_acc_pm, d5.early_stop_bias)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "]\n  }\n}\n")

	out_path := fmt.tprintf("%s/w2_results.json", out_dir)
	err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	if err != nil {
		fmt.eprintf("ERROR writing %s: %v\n", out_path, err)
		os.exit(1)
	}
	fmt.printf("Wrote %s\n", out_path)
}

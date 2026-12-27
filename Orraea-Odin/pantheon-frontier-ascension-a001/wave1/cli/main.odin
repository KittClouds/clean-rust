package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import pfa "../../shared"
import w1 ".."

f1_arm_name :: proc(a: w1.F1_Arm_Id) -> string {
	switch a {
	case .A0_COLD_UNIFORM:        return "A0_COLD_UNIFORM"
	case .A1_MASS_UNIFORM:        return "A1_MASS_UNIFORM"
	case .A2_MASS_RANDOM:         return "A2_MASS_RANDOM"
	case .A3_TEACHER_RING_REF:    return "A3_TEACHER_RING_REF"
	case .A4_ENGINEERED_RING_REF: return "A4_ENGINEERED_RING_REF"
	case .A5_LOCAL_HEBBIAN_NOISE: return "A5_LOCAL_HEBBIAN_NOISE"
	case .A6_GLOBAL_OPZO:         return "A6_GLOBAL_OPZO"
	case .A7_LOCAL_3FACTOR:       return "A7_LOCAL_3FACTOR"
	case .A8_SYM_LOCKED:          return "A8_SYM_LOCKED"
	case .A9_DAG_LOCKED:          return "A9_DAG_LOCKED"
	case .A10_SCRAMBLED_ROW:      return "A10_SCRAMBLED_ROW"
	case .A11_RANDOM_SEARCH:      return "A11_RANDOM_SEARCH"
	}
	return "UNKNOWN"
}

f2_comp_name :: proc(c: w1.F2_Competitor_Id) -> string {
	switch c {
	case .C0_NO_UPDATE:             return "C0_NO_UPDATE"
	case .C1_LOCAL_ELIG_3FACTOR:    return "C1_LOCAL_ELIG_3FACTOR"
	case .C2_RANDOM_MATCHED:        return "C2_RANDOM_MATCHED"
	case .C3_COORDINATE_PERTURB:    return "C3_COORDINATE_PERTURB"
	case .C4_OPZO_JOINT_UPPER:      return "C4_OPZO_JOINT_UPPER"
	case .C5_LINEAR_EXACT_RATIONAL: return "C5_LINEAR_EXACT_RATIONAL"
	case .C6_LUT_PERCEPTRON_MATCHED:return "C6_LUT_PERCEPTRON_MATCHED"
	case .C7_SEQ_NAIVE:             return "C7_SEQ_NAIVE"
	case .C8_SEQ_PROTECTED:         return "C8_SEQ_PROTECTED"
	}
	return "UNKNOWN"
}

f2_scen_name :: proc(s: w1.F2_Seq_Scenario_Id) -> string {
	switch s {
	case .SEQ_FORWARD:         return "SEQ_FORWARD"
	case .SEQ_REVERSE:         return "SEQ_REVERSE"
	case .SEQ_CHAIN:           return "SEQ_CHAIN"
	case .SEQ_SAME_S_CONFLICT: return "SEQ_SAME_S_CONFLICT"
	}
	return "UNKNOWN"
}

f3_arm_name :: proc(a: w1.F3_Arm_Id) -> string {
	switch a {
	case .E0_NO_PROBE:                return "E0_NO_PROBE"
	case .E1_CLASSICAL_DIRECT:        return "E1_CLASSICAL_DIRECT"
	case .E2_CLASSICAL_LOW_CLEAN:     return "E2_CLASSICAL_LOW_CLEAN"
	case .E2_CLASSICAL_LOW_NOISY:     return "E2_CLASSICAL_LOW_NOISY"
	case .E2_CLASSICAL_LOW_HAIR_FAIL: return "E2_CLASSICAL_LOW_HAIR_FAIL"
	case .E3_CLASSICAL_ADAPTIVE:      return "E3_CLASSICAL_ADAPTIVE"
	case .E4_EV1993_SINGLE_PASS:      return "E4_EV1993_SINGLE_PASS"
	case .E5_ZENO_N:                  return "E5_ZENO_N"
	}
	return "UNKNOWN"
}

w_i32_arr :: proc(b: ^strings.Builder, a: []i32) {
	strings.write_byte(b, '[')
	for i := 0; i < len(a); i += 1 {
		if i > 0 { strings.write_byte(b, ',') }
		fmt.sbprintf(b, "%d", a[i])
	}
	strings.write_byte(b, ']')
}

w_i64_arr :: proc(b: ^strings.Builder, a: []i64) {
	strings.write_byte(b, '[')
	for i := 0; i < len(a); i += 1 {
		if i > 0 { strings.write_byte(b, ',') }
		fmt.sbprintf(b, "%d", a[i])
	}
	strings.write_byte(b, ']')
}

w_u32_arr :: proc(b: ^strings.Builder, a: []u32) {
	strings.write_byte(b, '[')
	for i := 0; i < len(a); i += 1 {
		if i > 0 { strings.write_byte(b, ',') }
		fmt.sbprintf(b, "%d", a[i])
	}
	strings.write_byte(b, ']')
}

main :: proc() {
	out_dir := "."
	if len(os.args) >= 2 { out_dir = os.args[1] }

	r1 := new(w1.F1_Report); defer free(r1)
	r2 := new(w1.F2_Report); defer free(r2)
	r3 := new(w1.F3_Report); defer free(r3)

	t0 := time.now()
	w1.run_f1_mnemogenesis(r1)
	t1 := time.now()
	fmt.printf("[wave1] F1 finished in %d ms\n", i64(time.duration_milliseconds(time.diff(t0, t1))))
	w1.run_f2_polymorphia(r2)
	t2 := time.now()
	fmt.printf("[wave1] F2 finished in %d ms\n", i64(time.duration_milliseconds(time.diff(t1, t2))))
	w1.run_f3_ghost_tomography(r3)
	t3 := time.now()
	fmt.printf("[wave1] F3 finished in %d ms\n", i64(time.duration_milliseconds(time.diff(t2, t3))))

	ms1 := i64(time.duration_milliseconds(time.diff(t0, t1)))
	ms2 := i64(time.duration_milliseconds(time.diff(t1, t2)))
	ms3 := i64(time.duration_milliseconds(time.diff(t2, t3)))

	fmt.printf("==================================================================================\n")
	fmt.printf("PANTHEON FRONTIER ASCENSION · WAVE I (F1, F2, F3) | elapsed=%d/%d/%d ms\n", ms1, ms2, ms3)
	fmt.printf("  F1 MNEMOGENESIS: preflight_ok=%v extinct_t=%d | cfl_ok=%v rest_ok=%v nc=%d | conf_pass=%d pm | adv=%d pm\n",
		r1.preflight_ok, r1.preflight_extinct, r1.cfl_ok, r1.silent_rest_ok, r1.neg_clamps,
		r1.conf_pass_pm, r1.paired_adv_vs_ctrl_pm)
	fmt.printf("    F1 Tiers: M1=%s M2=%s M3=%s(blind=%d clk=%d) M4=%s(%d) M5=%s(%d->%d) M6=%s(%d) M7=%s(%d)\n",
		pfa.disposition_str(r1.tiers.m1_gate), pfa.disposition_str(r1.tiers.m2_gate),
		pfa.disposition_str(r1.tiers.m3_gate), r1.tiers.m3_blind_dec_pm, r1.tiers.m3_clock_dec_pm,
		pfa.disposition_str(r1.tiers.m4_gate), r1.tiers.m4_overlap_pm,
		pfa.disposition_str(r1.tiers.m5_gate), r1.tiers.m5_damaged_pm, r1.tiers.m5_regrown_pm,
		pfa.disposition_str(r1.tiers.m6_gate), r1.tiers.m6_aba_a2_pm,
		pfa.disposition_str(r1.tiers.m7_gate), r1.tiers.m7_integ_pm)
	for ai in 0 ..< 12 {
		a := r1.arms[ai]
		fmt.printf("    %-22s | pass=%3d/160 | med12=%4d med24=%4d med64=%4d | ext=%3d cyc=%4d pm | evals=%d\n",
			f1_arm_name(a.arm), a.pass_m1_count, a.med_gap12_pm, a.med_gap24_pm, a.med_gap64_pm, a.med_extinct_t, a.cyc_frac_pm, a.eval_rollouts)
	}

	fmt.printf("  F2 POLYMORPHIA: mux0_ok=%v | cfl_ok=%v nc=%d\n", r2.mux0.reconcile_ok, r2.cfl_ok, r2.neg_clamps)
	fmt.printf("    3x3 C1(3fac)=%d/16 C4(OPZO)=%d/16 P3=%d/8 | 4x4 C4(OPZO)=%d/16 P3=%d/8\n",
		r2.lattice_3x3.rows[1].learned_2in, r2.lattice_3x3.rows[4].learned_2in, r2.lattice_3x3.rows[4].parity3_hits,
		r2.lattice_4x4.rows[4].learned_2in, r2.lattice_4x4.rows[4].parity3_hits)
	for si in 0 ..< 4 {
		sc := r2.seq[si]
		c4 := sc.comps[4]; c7 := sc.comps[7]; c8 := sc.comps[8]
		fmt.printf("    %-19s | joint_C4=%4d | naive_C7=%4d | seq_C8=%4d(dev=%4d rob_a1=%4d rob_t1=%4d) | gate=%s\n",
			f2_scen_name(sc.scenario), c4.conf_both_pm, c7.conf_both_pm, c8.conf_both_pm, c8.dev_both_pm, c8.rob_amp_pm1_pm, c8.rob_tick_pm1_pm, pfa.disposition_str(sc.c8_gate))
	}

	fmt.printf("  F3 GHOST TOMOGRAPHY: cfl=%v prob=%v rest=%v | res_hi=%s res_lo=%s semi_hi=%s semi_lo=%s jit=%s | overall=%s\n",
		r3.cfl_ok, r3.prob_cons_ok, r3.silent_rest_ok,
		pfa.disposition_str(r3.pareto_resonant_hi_gate), pfa.disposition_str(r3.pareto_resonant_lo_gate),
		pfa.disposition_str(r3.pareto_semitrans_hi_gate), pfa.disposition_str(r3.pareto_semitrans_lo_gate),
		pfa.disposition_str(r3.jitter_ceiling_gate), pfa.disposition_str(r3.overall_disposition))
	for ai in 0 ..< 8 {
		r := r3.arms[0][0][ai]
		fmt.printf("    RES_HI %-26s | F1=%4d rec=%4d fp=%3d | dK=%4d seams=%3d | fret=%4d abs=%4d\n",
			f3_arm_name(r.arm), r.f1_med_pm, r.rec_med_pm, r.cold_fp_med_pm, r.scar_dk_med, r.seams_scarred_med, r.func_ret_med_pm, r.absorbed_med)
	}
	fmt.printf("==================================================================================\n")

	b: strings.Builder
	strings.builder_init(&b); defer strings.builder_destroy(&b)
	strings.write_string(&b, "{\n  \"campaign\": \"pantheon-frontier-ascension-v01\",\n  \"attempt\": \"a001\",\n  \"wave\": \"wave1\",\n  \"standing\": \"proposed\",\n  \"qualification\": \"HOLD\",\n")
	fmt.sbprintf(&b, "  \"total_ops\": %d,\n", r1.ops + r2.ops + r3.ops)

	// F1 JSON
	strings.write_string(&b, "  \"f1\": {\n")
	fmt.sbprintf(&b, "    \"preflight_ok\": %s, \"preflight_extinct\": %d, \"cfl_ok\": %s, \"silent_rest_ok\": %s, \"neg_clamps\": %d, \"dev_pass_pm\": %d, \"conf_pass_pm\": %d, \"paired_adv_vs_ctrl_pm\": %d, \"a7_vs_ctrl_pm\": %d,\n",
		"true" if r1.preflight_ok else "false", r1.preflight_extinct,
		"true" if r1.cfl_ok else "false", "true" if r1.silent_rest_ok else "false",
		r1.neg_clamps, r1.dev_pass_pm, r1.conf_pass_pm, r1.paired_adv_vs_ctrl_pm, r1.a7_vs_ctrl_pm)
	strings.write_string(&b, "    \"preflight\": [")
	for i in 0 ..< 6 {
		if i > 0 { strings.write_byte(&b, ',') }
		strings.write_byte(&b, '{')
		fmt.sbprintf(&b, "\"tick\":%d,\"mass\":%d,\"peak\":%d", r1.preflight[i].tick, r1.preflight[i].mass, r1.preflight[i].peak_node)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "],\n    \"tiers\": {")
	fmt.sbprintf(&b, "\"m1\":\"%s\",\"m2\":\"%s\",\"m2_pm\":%d,\"m3\":\"%s\",\"m3_blind\":%d,\"m3_clock\":%d,\"m4\":\"%s\",\"m4_pm\":%d,\"m5\":\"%s\",\"m5_dmg\":%d,\"m5_reg\":%d,\"m6\":\"%s\",\"m6_pm\":%d,\"m7\":\"%s\",\"m7_pm\":%d",
		pfa.disposition_str(r1.tiers.m1_gate), pfa.disposition_str(r1.tiers.m2_gate), r1.tiers.m2_relab_amp_pm,
		pfa.disposition_str(r1.tiers.m3_gate), r1.tiers.m3_blind_dec_pm, r1.tiers.m3_clock_dec_pm,
		pfa.disposition_str(r1.tiers.m4_gate), r1.tiers.m4_overlap_pm,
		pfa.disposition_str(r1.tiers.m5_gate), r1.tiers.m5_damaged_pm, r1.tiers.m5_regrown_pm,
		pfa.disposition_str(r1.tiers.m6_gate), r1.tiers.m6_aba_a2_pm,
		pfa.disposition_str(r1.tiers.m7_gate), r1.tiers.m7_integ_pm)
	strings.write_string(&b, "},\n    \"topos\": [")
	for ti in 0 ..< 5 {
		t := r1.topos[ti]
		if ti > 0 { strings.write_byte(&b, ',') }
		strings.write_byte(&b, '{')
		fmt.sbprintf(&b, "\"name\":\"%s\",\"mass\":%d,\"g4\":%d,\"g8\":%d,\"g12\":%d,\"g24\":%d,\"g32\":%d,\"g64\":%d,\"sep12\":%d,\"sep24\":%d,\"ext\":%d,\"cons_t\":%d",
			t.name, t.mass, t.gap4_pm, t.gap8_pm, t.gap12_pm, t.gap24_pm, t.gap32_pm, t.gap64_pm, t.sep12, t.sep24, t.extinct_t, t.cons_t)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "],\n    \"arms\": [\n")
	for ai in 0 ..< 12 {
		a := r1.arms[ai]
		if ai > 0 { strings.write_string(&b, ",\n") }
		strings.write_string(&b, "      {")
		fmt.sbprintf(&b, "\"arm\":\"%s\",\"n_seeds\":%d,\"pass_m1\":%d,\"mean_mass\":%d,\"mean_hot\":%d,\"mean_max_cyc\":%d,\"cyc_pm\":%d,\"g4\":%d,\"g8\":%d,\"g12\":%d,\"q25_12\":%d,\"q75_12\":%d,\"g16\":%d,\"g24\":%d,\"q25_24\":%d,\"q75_24\":%d,\"g32\":%d,\"g64\":%d,\"sep24\":%d,\"ext\":%d,\"bytes\":%d,\"evals\":%d,\"ops\":%d",
			f1_arm_name(a.arm), a.n_seeds, a.pass_m1_count, a.mean_mass, a.mean_hot, a.mean_max_cyc, a.cyc_frac_pm,
			a.med_gap4_pm, a.med_gap8_pm, a.med_gap12_pm, a.q25_gap12_pm, a.q75_gap12_pm,
			a.med_gap16_pm, a.med_gap24_pm, a.q25_gap24_pm, a.q75_gap24_pm,
			a.med_gap32_pm, a.med_gap64_pm, a.med_sep24, a.med_extinct_t, a.state_bytes, a.eval_rollouts, a.ops)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "\n    ]\n  },\n")

	// F2 JSON
	strings.write_string(&b, "  \"f2\": {\n")
	fmt.sbprintf(&b, "    \"cfl_ok\": %s, \"neg_clamps\": %d, \"mux0_ok\": %s, \"mux0_k\": ",
		"true" if r2.cfl_ok else "false", r2.neg_clamps, "true" if r2.mux0.reconcile_ok else "false")
	w_u32_arr(&b, r2.mux0.k[:])
	strings.write_string(&b, ", \"mux0_z32\": "); w_i32_arr(&b, r2.mux0.z_32[:])
	strings.write_string(&b, ", \"mux0_z128\": "); w_i32_arr(&b, r2.mux0.z_128[:])
	strings.write_string(&b, ",\n    \"tiers\": {")
	fmt.sbprintf(&b, "\"reconcile\":\"%s\",\"acq3\":\"%s\",\"acq4\":\"%s\",\"seq_fwd\":\"%s\",\"seq_rev\":\"%s\",\"seq_chain\":\"%s\",\"seq_conflict\":\"%s\",\"interf\":\"%s\"",
		pfa.disposition_str(r2.tiers.reconcile_gate), pfa.disposition_str(r2.tiers.acq_3x3_gate),
		pfa.disposition_str(r2.tiers.acq_4x4_gate), pfa.disposition_str(r2.tiers.seq_forward_gate),
		pfa.disposition_str(r2.tiers.seq_reverse_gate), pfa.disposition_str(r2.tiers.seq_chain_gate),
		pfa.disposition_str(r2.tiers.seq_conflict_gate), pfa.disposition_str(r2.tiers.interference_gate))
	strings.write_string(&b, "},\n    \"lattice_3x3\": [")
	for ci in 0 ..< 9 {
		row := r2.lattice_3x3.rows[ci]
		if ci > 0 { strings.write_byte(&b, ',') }
		strings.write_byte(&b, '{')
		fmt.sbprintf(&b, "\"comp\":\"%s\",\"l2\":%d,\"xor\":%s,\"xnor\":%s,\"xor_nat\":%s,\"maj3\":%d,\"p3\":%d,\"bytes\":%d,\"evals\":%d",
			f2_comp_name(row.comp), row.learned_2in, "true" if row.xor_ok else "false",
			"true" if row.xnor_ok else "false", "true" if row.xor_nat_ok else "false",
			row.maj3_hits, row.parity3_hits, row.state_bytes, row.evals)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "],\n    \"lattice_4x4\": [")
	for ci in 0 ..< 9 {
		row := r2.lattice_4x4.rows[ci]
		if ci > 0 { strings.write_byte(&b, ',') }
		strings.write_byte(&b, '{')
		fmt.sbprintf(&b, "\"comp\":\"%s\",\"l2\":%d,\"xor\":%s,\"xnor\":%s,\"xor_nat\":%s,\"maj3\":%d,\"p3\":%d,\"bytes\":%d,\"evals\":%d",
			f2_comp_name(row.comp), row.learned_2in, "true" if row.xor_ok else "false",
			"true" if row.xnor_ok else "false", "true" if row.xor_nat_ok else "false",
			row.maj3_hits, row.parity3_hits, row.state_bytes, row.evals)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "],\n    \"seq_scenarios\": [\n")
	for si in 0 ..< 4 {
		sc := r2.seq[si]
		if si > 0 { strings.write_string(&b, ",\n") }
		strings.write_string(&b, "      {")
		fmt.sbprintf(&b, "\"scenario\":\"%s\",\"gate\":\"%s\",\"delta_c8_c7\":%d,\"comps\":[",
			f2_scen_name(sc.scenario), pfa.disposition_str(sc.c8_gate), sc.c8_vs_c7_delta_pm)
		for ci in 0 ..< 9 {
			c := sc.comps[ci]
			if ci > 0 { strings.write_byte(&b, ',') }
			strings.write_byte(&b, '{')
			fmt.sbprintf(&b, "\"comp\":\"%s\",\"continual\":%s,\"dev_both\":%d,\"conf_a\":%d,\"conf_b\":%d,\"conf_both\":%d,\"conf_all3\":%d,\"rank_inv\":%d,\"rob_a1\":%d,\"rob_t1\":%d,\"bytes\":%d,\"prot_bytes\":%d,\"evals\":%d",
				f2_comp_name(c.comp), "true" if c.is_continual else "false", c.dev_both_pm,
				c.conf_a_pm, c.conf_b_pm, c.conf_both_pm, c.conf_all3_pm, c.rank_inv_pm,
				c.rob_amp_pm1_pm, c.rob_tick_pm1_pm, c.state_bytes, c.extra_prot_bytes, c.mean_evals)
			strings.write_byte(&b, '}')
		}
		strings.write_string(&b, "]}")
	}
	strings.write_string(&b, "\n    ],\n    \"interference\": {")
	inf := r2.interference
	fmt.sbprintf(&b, "\"base\":%d,\"q8_both\":%d,\"q32_both\":%d,\"q128_both\":%d,\"s16_both\":%d,\"blind_best\":%d,\"scaled_ctx\":%d",
		inf.baseline_both_pm, inf.live8_both_pm, inf.live32_both_pm, inf.live128_both_pm, inf.s16_both_pm, inf.blind_ctx_best_pm, inf.scaled_ctx_pm)
	strings.write_string(&b, "}\n  },\n")

	// F3 JSON
	strings.write_string(&b, "  \"f3\": {\n")
	fmt.sbprintf(&b, "    \"cfl_ok\": %s, \"prob_cons_ok\": %s, \"silent_rest_ok\": %s, \"neg_clamps\": %d, \"quantum_advantage_claimed\": %s, \"overall\": \"%s\",\n",
		"true" if r3.cfl_ok else "false", "true" if r3.prob_cons_ok else "false",
		"true" if r3.silent_rest_ok else "false", r3.neg_clamps,
		"true" if r3.quantum_advantage_claimed else "false", pfa.disposition_str(r3.overall_disposition))
	strings.write_string(&b, "    \"gates\": {")
	fmt.sbprintf(&b, "\"res_hi\":\"%s\",\"res_lo\":\"%s\",\"semi_hi\":\"%s\",\"semi_lo\":\"%s\",\"jitter\":\"%s\"",
		pfa.disposition_str(r3.pareto_resonant_hi_gate), pfa.disposition_str(r3.pareto_resonant_lo_gate),
		pfa.disposition_str(r3.pareto_semitrans_hi_gate), pfa.disposition_str(r3.pareto_semitrans_lo_gate),
		pfa.disposition_str(r3.jitter_ceiling_gate))
	strings.write_string(&b, "},\n")
	strings.write_string(&b, "    \"arms\": [\n")
	first_f3 := true
	for cp in 0 ..< 2 {
		for th in 0 ..< 2 {
			for ai in 0 ..< 8 {
				r := r3.arms[cp][th][ai]
				if !first_f3 { strings.write_string(&b, ",\n") }
				first_f3 = false
				strings.write_string(&b, "      {")
				fmt.sbprintf(&b, "\"cp\":%d,\"th\":%d,\"arm\":\"%s\",\"f1_med\":%d,\"f1_mean\":%d,\"rec_med\":%d,\"prec_med\":%d,\"fp_med\":%d,\"abst_med\":%d,\"rx_bef\":%d,\"rx_aft\":%d,\"fret_med\":%d,\"drift_med\":%d,\"dk_med\":%d,\"seams_med\":%d,\"abs_med\":%d,\"cyc_med\":%d,\"ret_med\":%d,\"ops\":%d,\"bits_med\":%d,\"bits_dk\":%d,\"acc90_pm\":%d,\"pareto_pm\":%d",
					cp, th, f3_arm_name(r.arm), r.f1_med_pm, r.f1_mean_pm, r.rec_med_pm, r.prec_med_pm, r.cold_fp_med_pm, r.abstain_med_pm,
					r.rx_before_med, r.rx_after_med, r.func_ret_med_pm, r.func_drift_med_ppm, r.scar_dk_med, r.seams_scarred_med,
					r.absorbed_med, r.cycles_med, r.retries_med, r.ops_mean, r.info_mbits_med, r.mbits_per_dk_med, r.acc90_pass_pm, r.pareto_pass_pm)
				strings.write_byte(&b, '}')
			}
		}
	}
	strings.write_string(&b, "\n    ],\n    \"crossovers\": [\n")
	first_cr := true
	for cp in 0 ..< 2 {
		for th in 0 ..< 2 {
			for ji in 0 ..< 4 {
				c := r3.crossovers[cp][th][ji]
				if !first_cr { strings.write_string(&b, ",\n") }
				first_cr = false
				strings.write_string(&b, "      {")
				fmt.sbprintf(&b, "\"cp\":%d,\"th\":%d,\"jit\":%d,\"n_vs_e1\":%d,\"n_vs_e3\":%d,\"star_n\":%d,\"star_f1\":%d,\"star_dk\":%d,\"star_drift\":%d",
					cp, th, ji, c.crossover_n_vs_e1, c.crossover_n_vs_e3, c.goldilocks_n_star, c.goldilocks_f1_med_pm, c.goldilocks_scar_dk_med, c.goldilocks_drift_ppm)
				strings.write_byte(&b, '}')
			}
		}
	}
	strings.write_string(&b, "\n    ]\n  }\n}\n")

	out_path := fmt.tprintf("%s/w1_results.json", out_dir)
	err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	if err != nil {
		fmt.eprintf("ERROR writing %s: %v\n", out_path, err)
		os.exit(1)
	}
	fmt.printf("Wrote %s\n", out_path)
}

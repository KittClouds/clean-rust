package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import sc4 "../src"

arm_name :: proc(a: sc4.Arm_Id) -> string {
	switch a {
	case .M0_OPEN:         return "M0_OPEN"
	case .M1_PREDEF:       return "M1_PREDEF"
	case .M2_A003_WALL:    return "M2_A003_WALL"
	case .M3_A003_SELECT:  return "M3_A003_SELECT"
	case .M4_REV_SYM:      return "M4_REV_SYM"
	case .M5_REV_ASYM:     return "M5_REV_ASYM"
	case .M6_RETAIN_K:     return "M6_RETAIN_K"
	case .M7_BOUNDED_REL:  return "M7_BOUNDED_REL"
	case .M8_K_ONLY_MATCH: return "M8_K_ONLY_MATCH"
	case .M9_ORACLE_BOUND: return "M9_ORACLE_BOUND"
	}
	return "UNKNOWN"
}

ctrl_name :: proc(cid: u8) -> string {
	switch cid {
	case 0: return "C0_VIRGIN_M6"
	case 1: return "C1_REACQ_M6"
	case 2: return "C2_DISS_ONLY"
	case 3: return "C3_ABLATE_K"
	case 4: return "C4_ABLATE_S"
	case 5: return "C5_SCRAMBLE_K"
	case 6: return "C6_UNRELATED_M6"
	case 7: return "C7_POS_CTRL"
	case 8: return "M5_C1_DESTR_K"
	case 9: return "M4_C1_SYM_DESTR"
	}
	return "UNKNOWN"
}

w_pool_stats :: proc(b: ^strings.Builder, s: sc4.Pool_Stats, label: string) {
	strings.write_byte(b, '{')
	fmt.sbprintf(b, "\"label\":\"%s\",\"exact\":%d,\"total_hits\":%d,\"mem_edges\":%d,\"formations\":%d,\"dissolutions\":%d,\"oscillations\":%d,\"false_flips\":%d,\"k_displacement\":%d,\"cross_flux\":%d,\"ops\":%d,\"energy_in\":%d,\"lerr\":%d",
		label, s.exact, s.total_hits, s.mem_edges, s.formations, s.dissolutions,
		s.oscillations, s.false_flips, s.k_displacement, s.cross_flux, s.ops, s.energy_in, s.lerr)
	strings.write_byte(b, '}')
}

w_noise_row :: proc(b: ^strings.Builder, r: sc4.Noise_Row) {
	strings.write_byte(b, '{')
	fmt.sbprintf(b, "\"noise_pct\":%d,\"n_seeds\":%d,\"sym_acc_pm\":%d,\"asym_acc_pm\":%d,\"sym_osc_x10\":%d,\"asym_osc_x10\":%d,\"sym_false_x10\":%d,\"asym_false_x10\":%d",
		r.noise_pct, r.n_seeds, r.sym_acc_pm, r.asym_acc_pm, r.sym_osc_x10, r.asym_osc_x10, r.sym_false_x10, r.asym_false_x10)
	strings.write_byte(b, '}')
}

main :: proc() {
	out_dir := "."
	if len(os.args) >= 2 { out_dir = os.args[1] }

	rep := new(sc4.Sc4_Report); defer free(rep)
	p1 := new(sc4.Pool4); defer free(p1)
	p2 := new(sc4.Pool4); defer free(p2)

	t0 := time.now()
	sc4.run_stem_cell_a004_suite(rep, p1, p2)
	elapsed_ms := i64(time.duration_milliseconds(time.diff(t0, time.now())))

	fmt.printf("==================================================================================\n")
	fmt.printf("STEM-CELL-A004 · Reversible Morphogenesis (Cloned GMN, 0-bit Cells, 10 Arms)\n")
	fmt.printf("  elapsed=%d ms | ops=%d | max_lerr=%d | neg_clamps=%d | stress_ovf=%d | eval_scars=%d | wave_leaks=%d\n",
		elapsed_ms, rep.total_ops, rep.max_lerr, rep.total_neg_clamps, rep.total_stress_ovf, rep.total_eval_scars, rep.total_wave_leaks)
	fmt.printf("  origin_root=0x%016x | g0_all_clean=%v\n", rep.origin_root, rep.g0_all_clean)
	fmt.printf("  PREDICTIONS: P1_irrev_detrimental=%v | P2_rev_beats_perm=%v | P3_dev_memory=%v | P4_asym_beats_sym=%v\n",
		rep.predictions.p1_irrev_detrimental, rep.predictions.p2_rev_beats_perm,
		rep.predictions.p3_dev_memory_savings, rep.predictions.p4_asym_beats_sym)

	fmt.printf("  G0 A003 Baseline: N4_open=%d/4 N4_sel=%d/4 N8_sel=%d/8 Coop_sel=%d/4\n",
		rep.g0_a003_n4_open, rep.g0_a003_n4_sel, rep.g0_a003_n8_sel, rep.g0_a003_coop_sel)

	fmt.printf("  G1 Reversible Proof (0 -> formed -> dissolved -> reformed):\n")
	for gi in 0 ..< 4 {
		r := rep.g1_rev[gi]
		fmt.printf("    %-15s | phA=%2d phB=%2d phC=%2d | form=%2d diss=%2d | verified=%v\n",
			arm_name(r.arm), r.phase_a_mem, r.phase_b_mem, r.phase_c_mem, r.formations, r.dissolutions, r.verified_cycle)
	}

	fmt.printf("  G2 Stationary Scaling & G3 Compete<->Coop & G4 Recurrent:\n")
	for ai in 0 ..< 10 {
		nm := arm_name(sc4.Arm_Id(ai))
		g2n4 := rep.g2_n4[ai]
		g3 := rep.g3_cc[ai]
		g4 := rep.g4_rec[ai]
		fmt.printf("    %-15s | N2=%d/2 N4=%d/4(m=%2d) | H2=%d->%d/4(sm=%d) H3=%d/3 | H4 A1=%d B=%d A2=%d (Tv=%2d Tr=%4d cen=%v)\n",
			nm, rep.g2_n2[ai].exact, g2n4.exact, g2n4.mem_edges,
			g3.h2_start, g3.h2_after, g3.h2_seam_mem, g3.h3_ret_comp,
			g4.h4_a1, g4.h4_b, g4.h4_a2, g4.h4_t_virg, g4.h4_t_reacq, g4.h4_censored)
	}
	fmt.printf("  G2 N8(M0,M3,M6,M8)=[%d,%d,%d,%d]/8 | N16(M0,M6)=[%d,%d]/16 | H1_Ident4=[%d,%d,%d,%d]/4\n",
		rep.g2_n8_m0_m3_m6[0].exact, rep.g2_n8_m0_m3_m6[1].exact, rep.g2_n8_m0_m3_m6[2].exact, rep.g2_n8_m0_m3_m6[3].exact,
		rep.g2_n16_m0_m6[0].exact, rep.g2_n16_m0_m6[1].exact,
		rep.g2_h1_ident_4[0].exact, rep.g2_h1_ident_4[1].exact, rep.g2_h1_ident_4[2].exact, rep.g2_h1_ident_4[3].exact)

	fmt.printf("  G5 Crucible (256 seeds):\n")
	for ci in 0 ..< 10 {
		c := rep.g5_crucible[ci]
		fmt.printf("    %-15s | cen=%3d/256 comp_before=%3d/160 | mean_smp=%4d(/10) | D_x1000=%5d\n",
			ctrl_name(c.ctrl_id), c.n_censored, c.comp_before, c.mean_samples, c.savings_d_x1000)
	}

	fmt.printf("  G6 Three Clocks (fast vs matched vs slow, 32 seeds/pt, fast_wins=%d/9):\n", rep.g6_three_clock_ratio_fast_wins)
	for ti in 0 ..< 9 {
		p := rep.g6_clocks[ti]
		fmt.printf("    tau_E=%4d | fast=%4d mat=%4d slow=%4d | flips_f=%3d(/10)\n",
			p.tau_e, p.mean_acc_fast, p.mean_acc_mat, p.mean_acc_slow, p.mean_flips_f)
	}

	fmt.printf("  G7 Noise Hysteresis (256 seeds + 4096-seed Stress):\n")
	for li in 0 ..< 6 {
		n := rep.g7_noise_sweep[li]
		fmt.printf("    noise=%2d%% (n=%3d) | sym_acc=%4d asym_acc=%4d | sym_osc=%3d asym_osc=%3d | sym_fls=%3d asym_fls=%3d\n",
			n.noise_pct, n.n_seeds, n.sym_acc_pm, n.asym_acc_pm, n.sym_osc_x10, n.asym_osc_x10, n.sym_false_x10, n.asym_false_x10)
	}
	fmt.printf("    STRESS 20%% (n=%4d) | sym_acc=%4d asym_acc=%4d | sym_osc=%3d asym_osc=%3d | sym_fls=%3d asym_fls=%3d\n",
		rep.g7_stress_4096_20.n_seeds, rep.g7_stress_4096_20.sym_acc_pm, rep.g7_stress_4096_20.asym_acc_pm,
		rep.g7_stress_4096_20.sym_osc_x10, rep.g7_stress_4096_20.asym_osc_x10,
		rep.g7_stress_4096_20.sym_false_x10, rep.g7_stress_4096_20.asym_false_x10)
	fmt.printf("    STRESS 30%% (n=%4d) | sym_acc=%4d asym_acc=%4d | sym_osc=%3d asym_osc=%3d | sym_fls=%3d asym_fls=%3d\n",
		rep.g7_stress_4096_30.n_seeds, rep.g7_stress_4096_30.sym_acc_pm, rep.g7_stress_4096_30.asym_acc_pm,
		rep.g7_stress_4096_30.sym_osc_x10, rep.g7_stress_4096_30.asym_osc_x10,
		rep.g7_stress_4096_30.sym_false_x10, rep.g7_stress_4096_30.asym_false_x10)

	fmt.printf("  G8 Damage & G9 Held-Out: stat(m2=%d m6=%d m8=%d)/400 | cycle(m2=%d m6=%d m8=%d)/400 | rot_n2_m6=%d/2\n",
		rep.g9_held_m2_acc, rep.g9_held_m6_acc, rep.g9_held_m8_acc,
		rep.g9_held_cycle_m2, rep.g9_held_cycle_m6, rep.g9_held_cycle_m8, rep.g9_rotated_n2_m6)
	fmt.printf("==================================================================================\n")

	b: strings.Builder
	strings.builder_init(&b); defer strings.builder_destroy(&b)
	strings.write_string(&b, "{\n")
	fmt.sbprintf(&b, "  \"campaign\": \"stem-cell-v01\",\n  \"attempt\": \"stem-cell-a004\",\n  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"review\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n  \"g0_all_clean\": %s,\n  \"max_lerr\": %d,\n  \"total_neg_clamps\": %d,\n  \"total_stress_ovf\": %d,\n  \"total_eval_scars\": %d,\n  \"total_wave_leaks\": %d,\n  \"total_ops\": %d,\n",
		rep.origin_root, "true" if rep.g0_all_clean else "false",
		rep.max_lerr, rep.total_neg_clamps, rep.total_stress_ovf, rep.total_eval_scars, rep.total_wave_leaks, rep.total_ops)

	strings.write_string(&b, "  \"predictions\": { ")
	fmt.sbprintf(&b, "\"p1_irrev_detrimental\": %s, \"p2_rev_beats_perm\": %s, \"p3_dev_memory_savings\": %s, \"p4_asym_beats_sym\": %s ",
		"true" if rep.predictions.p1_irrev_detrimental else "false",
		"true" if rep.predictions.p2_rev_beats_perm else "false",
		"true" if rep.predictions.p3_dev_memory_savings else "false",
		"true" if rep.predictions.p4_asym_beats_sym else "false")
	strings.write_string(&b, "},\n")

	strings.write_string(&b, "  \"g0_baseline\": { ")
	fmt.sbprintf(&b, "\"n4_open\": %d, \"n4_sel\": %d, \"n8_sel\": %d, \"coop_sel\": %d ",
		rep.g0_a003_n4_open, rep.g0_a003_n4_sel, rep.g0_a003_n8_sel, rep.g0_a003_coop_sel)
	strings.write_string(&b, "},\n")

	strings.write_string(&b, "  \"g1_rev\": [\n")
	for gi in 0 ..< 4 {
		r := rep.g1_rev[gi]
		if gi > 0 { strings.write_string(&b, ",\n") }
		strings.write_string(&b, "    {")
		fmt.sbprintf(&b, "\"arm\":\"%s\",\"phase_a_mem\":%d,\"phase_b_mem\":%d,\"phase_c_mem\":%d,\"formations\":%d,\"dissolutions\":%d,\"verified_cycle\":%s",
			arm_name(r.arm), r.phase_a_mem, r.phase_b_mem, r.phase_c_mem, r.formations, r.dissolutions, "true" if r.verified_cycle else "false")
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "\n  ],\n")

	strings.write_string(&b, "  \"g2_n2\": [\n")
	for ai in 0 ..< 10 {
		if ai > 0 { strings.write_string(&b, ",\n") }
		strings.write_string(&b, "    "); w_pool_stats(&b, rep.g2_n2[ai], arm_name(sc4.Arm_Id(ai)))
	}
	strings.write_string(&b, "\n  ],\n  \"g2_n4\": [\n")
	for ai in 0 ..< 10 {
		if ai > 0 { strings.write_string(&b, ",\n") }
		strings.write_string(&b, "    "); w_pool_stats(&b, rep.g2_n4[ai], arm_name(sc4.Arm_Id(ai)))
	}
	strings.write_string(&b, "\n  ],\n  \"g2_n8\": [\n")
	n8_lbls := [4]string{"M0_OPEN", "M3_A003_SELECT", "M6_RETAIN_K", "M8_K_ONLY_MATCH"}
	for i in 0 ..< 4 {
		if i > 0 { strings.write_string(&b, ",\n") }
		strings.write_string(&b, "    "); w_pool_stats(&b, rep.g2_n8_m0_m3_m6[i], n8_lbls[i])
	}
	strings.write_string(&b, "\n  ],\n  \"g2_n16\": [\n    ")
	w_pool_stats(&b, rep.g2_n16_m0_m6[0], "M0_OPEN")
	strings.write_string(&b, ",\n    ")
	w_pool_stats(&b, rep.g2_n16_m0_m6[1], "M6_RETAIN_K")
	strings.write_string(&b, "\n  ],\n  \"g2_h1_ident_4\": [\n")
	for i in 0 ..< 4 {
		if i > 0 { strings.write_string(&b, ",\n") }
		strings.write_string(&b, "    "); w_pool_stats(&b, rep.g2_h1_ident_4[i], n8_lbls[i])
	}
	strings.write_string(&b, "\n  ],\n")

	strings.write_string(&b, "  \"g3_comp_coop\": [\n")
	for ai in 0 ..< 10 {
		c := rep.g3_cc[ai]
		if ai > 0 { strings.write_string(&b, ",\n") }
		strings.write_string(&b, "    {")
		fmt.sbprintf(&b, "\"arm\":\"%s\",\"h2_start\":%d,\"h2_after\":%d,\"h2_z\":[%d,%d,%d,%d],\"h2_seam_mem\":%d,\"h3_ret_comp\":%d,\"h2_novel_arr\":%d,\"dissolutions\":%d",
			arm_name(c.arm), c.h2_start, c.h2_after, c.h2_z[0], c.h2_z[1], c.h2_z[2], c.h2_z[3],
			c.h2_seam_mem, c.h3_ret_comp, c.h2_novel_arr, c.dissolutions)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "\n  ],\n")

	strings.write_string(&b, "  \"g4_recurrent\": [\n")
	for ai in 0 ..< 10 {
		g := rep.g4_rec[ai]
		if ai > 0 { strings.write_string(&b, ",\n") }
		strings.write_string(&b, "    {")
		fmt.sbprintf(&b, "\"arm\":\"%s\",\"h4_a1\":%d,\"h4_b\":%d,\"h4_a2\":%d,\"h4_t_virg\":%d,\"h4_t_reacq\":%d,\"h4_censored\":%s,\"h5_a_end\":%d,\"h7_grad\":%d,\"h8_abrupt\":%d",
			arm_name(g.arm), g.h4_a1, g.h4_b, g.h4_a2, g.h4_t_virg, g.h4_t_reacq,
			"true" if g.h4_censored else "false", g.h5_a_end, g.h7_grad, g.h8_abrupt)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "\n  ],\n")

	strings.write_string(&b, "  \"g5_crucible\": [\n")
	for ci in 0 ..< 10 {
		c := rep.g5_crucible[ci]
		if ci > 0 { strings.write_string(&b, ",\n") }
		strings.write_string(&b, "    {")
		fmt.sbprintf(&b, "\"ctrl\":\"%s\",\"ctrl_id\":%d,\"arm\":\"%s\",\"n_seeds\":%d,\"n_censored\":%d,\"comp_before_x10\":%d,\"mean_samples_x10\":%d,\"mean_ticks\":%d,\"mean_ops\":%d,\"mean_energy\":%d,\"savings_d_x1000\":%d",
			ctrl_name(c.ctrl_id), c.ctrl_id, arm_name(c.arm), c.n_seeds, c.n_censored, c.comp_before, c.mean_samples, c.mean_ticks, c.mean_ops, c.mean_energy, c.savings_d_x1000)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "\n  ],\n")

	strings.write_string(&b, "  \"g6_three_clocks\": {\n    \"fast_wins\": ")
	fmt.sbprintf(&b, "%d,\n    \"surface\": [\n", rep.g6_three_clock_ratio_fast_wins)
	for ti in 0 ..< 9 {
		p := rep.g6_clocks[ti]
		if ti > 0 { strings.write_string(&b, ",\n") }
		strings.write_string(&b, "      {")
		fmt.sbprintf(&b, "\"tau_e\":%d,\"mean_acc_fast\":%d,\"mean_acc_mat\":%d,\"mean_acc_slow\":%d,\"mean_flips_f_x10\":%d",
			p.tau_e, p.mean_acc_fast, p.mean_acc_mat, p.mean_acc_slow, p.mean_flips_f)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "\n    ]\n  },\n")

	strings.write_string(&b, "  \"g7_noise_sweep\": [\n")
	for li in 0 ..< 6 {
		if li > 0 { strings.write_string(&b, ",\n") }
		strings.write_string(&b, "    "); w_noise_row(&b, rep.g7_noise_sweep[li])
	}
	strings.write_string(&b, "\n  ],\n  \"g7_stress_4096_20\": ")
	w_noise_row(&b, rep.g7_stress_4096_20)
	strings.write_string(&b, ",\n  \"g7_stress_4096_30\": ")
	w_noise_row(&b, rep.g7_stress_4096_30)
	strings.write_string(&b, ",\n")

	strings.write_string(&b, "  \"g8_damage\": [\n")
	for di in 0 ..< 5 {
		d := rep.g8_damage[di]
		if di > 0 { strings.write_string(&b, ",\n") }
		strings.write_string(&b, "    {")
		fmt.sbprintf(&b, "\"arm\":\"%s\",\"pre_exact\":%d,\"damaged_hits\":%d,\"regen_exact\":%d,\"regen_hits\":%d,\"regen_smps\":%d",
			arm_name(d.arm), d.pre_exact, d.damaged_hits, d.regen_exact, d.regen_hits, d.regen_smps)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "\n  ],\n")

	strings.write_string(&b, "  \"g9_heldout\": { ")
	fmt.sbprintf(&b, "\"held_m2_acc\": %d, \"held_m6_acc\": %d, \"held_m8_acc\": %d, \"held_cycle_m2\": %d, \"held_cycle_m6\": %d, \"held_cycle_m8\": %d, \"rotated_n2_m6\": %d ",
		rep.g9_held_m2_acc, rep.g9_held_m6_acc, rep.g9_held_m8_acc,
		rep.g9_held_cycle_m2, rep.g9_held_cycle_m6, rep.g9_held_cycle_m8, rep.g9_rotated_n2_m6)
	strings.write_string(&b, "},\n")

	strings.write_string(&b, "  \"g10_pareto\": [\n")
	for ai in 0 ..< 10 {
		pr := rep.g10_pareto[ai]
		if ai > 0 { strings.write_string(&b, ",\n") }
		strings.write_string(&b, "    {")
		fmt.sbprintf(&b, "\"arm\":\"%s\",\"cell_bits\":%d,\"k_bits_pack\":%d,\"mem_bits\":%d,\"stress_bits\":%d,\"wave_bits\":%d,\"struct_bytes\":%d,\"stat_n4_exact\":%d,\"h2_coop_hits\":%d,\"h4_da_x1000\":%d,\"mean_ops\":%d,\"mean_energy\":%d",
			arm_name(pr.arm), pr.cell_bits, pr.k_bits_pack, pr.mem_bits, pr.stress_bits, pr.wave_bits,
			pr.struct_bytes, pr.stat_n4_exact, pr.h2_coop_hits, pr.h4_da_x1000, pr.mean_ops, pr.mean_energy)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "\n  ]\n}\n")

	out_path := fmt.tprintf("%s/sc4_a004_results.json", out_dir)
	err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	if err != nil {
		fmt.eprintf("ERROR: failed to write %s (%v)\n", out_path, err)
		os.exit(1)
	}
	fmt.printf("Wrote %s\n", out_path)
}

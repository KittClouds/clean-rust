package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import gmn "../../gmn-a001/src"
import sc2 "../src"

w_u32_arr :: proc(b: ^strings.Builder, a: []u32) {
	strings.write_byte(b, '[')
	for i := 0; i < len(a); i += 1 {
		if i > 0 { strings.write_byte(b, ',') }
		fmt.sbprintf(b, "%d", a[i])
	}
	strings.write_byte(b, ']')
}

w_i32_arr :: proc(b: ^strings.Builder, a: []i32) {
	strings.write_byte(b, '[')
	for i := 0; i < len(a); i += 1 {
		if i > 0 { strings.write_byte(b, ',') }
		fmt.sbprintf(b, "%d", a[i])
	}
	strings.write_byte(b, ']')
}

w_u8_arr :: proc(b: ^strings.Builder, a: []u8) {
	strings.write_byte(b, '[')
	for i := 0; i < len(a); i += 1 {
		if i > 0 { strings.write_byte(b, ',') }
		fmt.sbprintf(b, "%d", a[i])
	}
	strings.write_byte(b, ']')
}

w_hab :: proc(b: ^strings.Builder, h: sc2.Habitat_Result) {
	hv := h
	strings.write_byte(b, '{')
	fmt.sbprintf(b, "\"n_cells\":%d,\"cell_bits\":%d,\"n_inputs\":%d,\"all_exact\":%s,\"exact_cells\":%d,\"distinct_exact\":%d,\"rounds_used\":%d,\"shared_edges\":%d,\"cell_hits\":",
		hv.n_cells, hv.cell_bits, hv.n_inputs, "true" if hv.all_exact else "false", hv.exact_cells, hv.distinct_exact, hv.rounds_used, hv.shared_edges)
	w_u8_arr(b, hv.cell_hits[:int(hv.n_cells)])
	strings.write_byte(b, '}')
}

w_trans :: proc(b: ^strings.Builder, t: sc2.Transplant_Matrix) {
	strings.write_byte(b, '{')
	fmt.sbprintf(b, "\"baseline_c0\":%d,\"baseline_c1\":%d,\"swap_state_c0_f0\":%d,\"swap_state_c1_f1\":%d,\"swap_state_c0_f1\":%d,\"swap_pos_c0_f1\":%d,\"swap_pos_c1_f0\":%d,\"reset_k_c0_f0\":%d,\"reset_k_c1_f1\":%d,\"transp_k_c0_f0\":%d,\"transp_k_c1_f1\":%d,\"mirror_k_c0_f1\":%d,\"mirror_k_c1_f0\":%d",
		t.baseline_c0, t.baseline_c1, t.swap_state_c0_f0, t.swap_state_c1_f1, t.swap_state_c0_f1,
		t.swap_pos_c0_f1, t.swap_pos_c1_f0, t.reset_k_c0_f0, t.reset_k_c1_f1,
		t.transp_k_c0_f0, t.transp_k_c1_f1, t.mirror_k_c0_f1, t.mirror_k_c1_f0)
	strings.write_byte(b, '}')
}

main :: proc() {
	out_dir := "."
	if len(os.args) >= 2 { out_dir = os.args[1] }

	rep := new(sc2.Sc2_Report); defer free(rep)
	mesh := new(gmn.Gmn_Mesh); defer free(mesh)

	t0 := time.now()
	sc2.run_stem_cell_a002_suite(rep, mesh)
	elapsed_ms := i64(time.duration_milliseconds(time.diff(t0, time.now())))

	arm_names := [7]string{"M0_LINEAR", "M1_FLUX_Q", "M2_FLR_DM", "M3_FRZ_INT", "M4_PHYSIS", "M5_TERO", "M6_HYBRID"}
	op_names := [7]string{"T_POL", "T_PERM", "T_INHIB", "T_THR", "T_TGATE", "T_POLxPERM", "T_BANK"}
	cs_names := [7]string{"NO_LOCK", "FIRST_S1", "SAT_S3", "SAT_S7", "REV_CONF", "COV_8B", "MAT_HYB"}

	fmt.printf("==========================================================================\n")
	fmt.printf("STEM-CELL-A002 · Morphogenesis: Raw Inputs, Shared Material\n")
	fmt.printf("  elapsed=%d ms | ops=%d | max_lerr=%d | neg_clamps=%d | eval_scars=%d | wave_leaks=%d | root=0x%016x\n",
		elapsed_ms, rep.total_ops, rep.max_lerr, rep.total_neg_clamps, rep.total_eval_scars, rep.total_wave_leaks, rep.origin_root)
	fmt.printf("  PREDICTIONS: P1=%v | P2=%v | P3=%v | P4=%v\n",
		rep.p1_confirmed, rep.p2_confirmed, rep.p3_confirmed, rep.p4_confirmed)
	fmt.printf("  SC2-G0: exact_ok=%v | M7_k2=%d/16 | M7_PAR=%d/8\n", rep.g0_exact_ok, rep.g0_m7_k2_cnt, rep.g0_m7_par_acc8)
	fmt.printf("  SC2-G1 (Substrate Elimination M0..M6):\n")
	for ai in 0 ..< 7 {
		r := rep.g1_arms[ai]
		fmt.printf("    %-10s wit_gam=%4d wit_xor=%-5v | k2_fix=%2d/16 k2_enm=%2d/16 xor_f=%2d xor_e=%3d | k3_enm=%3d/256 (P=%d M=%d X=%d)\n",
			arm_names[ai], r.wit_gamma, r.wit_xor_ok, r.k2_fixed_vocab, r.k2_enum_vocab,
			r.k2_xor_fixed, r.k2_xor_enum, r.k3_enum_vocab, r.k3_parity_cnt, r.k3_maj_cnt, r.k3_mux_cnt)
	}
	fmt.printf("  SC2-G2: expr_m0=%d/8 expr_m3=%d/8(b1=%d/16) | acq_hebb=%d/8 acq_3fac=%d/8(xor=%v@%d) | k3(P=%v M=%v X=%v) | ret(phy=%d hyb=%d q16=%d)\n",
		rep.g2.expr_m0_k2_b0, rep.g2.expr_m3_k2_b0, rep.g2.expr_m3_k2_b1,
		rep.g2.acq_hebb_k2_b0, rep.g2.acq_3fac_k2_b0, rep.g2.acq_3fac_xor_ok, rep.g2.acq_3fac_xor_stp,
		rep.g2.acq_3fac_k3_par, rep.g2.acq_3fac_k3_maj, rep.g2.acq_3fac_k3_mux,
		rep.g2.ret_live_physis, rep.g2.ret_live_hybrid, rep.g2.ret_quiet_16)
	fmt.printf("  SC2-G3 (Shared 5x5 Morphogenesis):\n")
	fmt.printf("    N1(XOR b0)=%v(%d) | H0(OR,OR)=%v(%d) | H1(OR,AND b0)=%v(dist=%d,rd=%d,sh=%d)\n",
		rep.g3_n1_single.all_exact, rep.g3_n1_single.rounds_used, rep.g3_h0_sym.all_exact, rep.g3_h0_sym.rounds_used,
		rep.g3_h1_or_and.all_exact, rep.g3_h1_or_and.distinct_exact, rep.g3_h1_or_and.rounds_used, rep.g3_h1_or_and.shared_edges)
	fmt.printf("    H2(XOR,XNOR) b0=%v(hits=%v) b1=%v(dist=%d,rd=%d) | H3(PAR,MAJ b0)=%v(hits=%v) | H4(MUX,PAR b0)=%v(hits=%v)\n",
		rep.g3_h2_xor_xnor_b0.all_exact, rep.g3_h2_xor_xnor_b0.cell_hits[:2],
		rep.g3_h2_xor_xnor_b1.all_exact, rep.g3_h2_xor_xnor_b1.distinct_exact, rep.g3_h2_xor_xnor_b1.rounds_used,
		rep.g3_h3_par_maj.all_exact, rep.g3_h3_par_maj.cell_hits[:2],
		rep.g3_h4_mux_par.all_exact, rep.g3_h4_mux_par.cell_hits[:2])
	fmt.printf("    H5(4-cell b0)=%v(exact=%d/4,dist=%d,hits=%v) | N8(8-cell b0): exact=%d/8 dist=%d\n",
		rep.g3_h5_four_b0.all_exact, rep.g3_h5_four_b0.exact_cells, rep.g3_h5_four_b0.distinct_exact, rep.g3_h5_four_b0.cell_hits[:4],
		rep.g3_h5_eight_b0.exact_cells, rep.g3_h5_eight_b0.distinct_exact)
	fmt.printf("  SC2-G4 (Transplant): H1_b0 base=%d,%d sw_st=%d,%d sw_pos=%d,%d rstK=%d,%d trK=%d,%d mirK=%d,%d | H2_b1 base=%d,%d sw_st_c0f1=%d sw_pos=%d,%d rstK=%d,%d\n",
		rep.g4_mat_h1_b0.baseline_c0, rep.g4_mat_h1_b0.baseline_c1, rep.g4_mat_h1_b0.swap_state_c0_f0, rep.g4_mat_h1_b0.swap_state_c1_f1,
		rep.g4_mat_h1_b0.swap_pos_c0_f1, rep.g4_mat_h1_b0.swap_pos_c1_f0, rep.g4_mat_h1_b0.reset_k_c0_f0, rep.g4_mat_h1_b0.reset_k_c1_f1,
		rep.g4_mat_h1_b0.transp_k_c0_f0, rep.g4_mat_h1_b0.transp_k_c1_f1, rep.g4_mat_h1_b0.mirror_k_c0_f1, rep.g4_mat_h1_b0.mirror_k_c1_f0,
		rep.g4_ind_h2_b1.baseline_c0, rep.g4_ind_h2_b1.baseline_c1, rep.g4_ind_h2_b1.swap_state_c0_f1,
		rep.g4_ind_h2_b1.swap_pos_c0_f1, rep.g4_ind_h2_b1.swap_pos_c1_f0, rep.g4_ind_h2_b1.reset_k_c0_f0, rep.g4_ind_h2_b1.reset_k_c1_f1)
	fmt.printf("  SC2-G5 (Reg Algebra):\n")
	for oi in 0 ..< 7 {
		o := rep.g5_ops[oi]
		fmt.printf("    %-10s bits=%d | k2_orb=%.1f(max=%d) k3_orb=%.1f(max=%d) inv=%v\n",
			op_names[oi], o.bits_used, f64(o.k2_mean_orb_x10)/10.0, o.k2_max_orb, f64(o.k3_mean_orb_x10)/10.0, o.k3_max_orb, o.invertible)
	}
	fmt.printf("  SC2-G6 (Consolidation P3=%v):\n", rep.p3_confirmed)
	for ci in 0 ..< 7 {
		c := rep.g6_cons[ci]
		fmt.printf("    %-10s bits=%d irr=%-5v | norm=%d/8 adv_rep=%d/8 rare=%d/8 noise=%d/8 flip=%d/8 broken=%v\n",
			cs_names[ci], c.lock_bits, c.irreversible, c.normal_acc8, c.adv_rep_acc8, c.delayed_rare_8, c.noise_acc8, c.regime_flip_8, c.p3_broken)
	}
	fmt.printf("  SC2-G7 (Temporal P4=%v): delay=%d/15(fl=%d) coinc=%d/15(hit=%d vs fl_hit=%d) seq10=%d/15(hit=%d vs fl_hit=%d) | rpar b0=%d/15 b1=%d/15\n",
		rep.p4_confirmed, rep.g7_temp.delay_b0_pers, rep.g7_temp.delay_b0_flush,
		rep.g7_temp.coinc_b0_pers, rep.g7_temp.coinc_hit_pers, rep.g7_temp.coinc_hit_flush,
		rep.g7_temp.seq10_b0_pers, rep.g7_temp.seq10_hit_pers, rep.g7_temp.seq10_hit_flush,
		rep.g7_temp.rpar_b0_pers, rep.g7_temp.rpar_b1_cell)
	fmt.printf("  SC2-G8 (H6/H7): rev=(%d/4,%d/4 @%d rd) | live_drift=(%d/4,%d/4) | pert_pm2=%d/24\n",
		rep.g8_h6_rev_c0, rep.g8_h6_rev_c1, rep.g8_h6_rev_rounds, rep.g8_h7_live_c0, rep.g8_h7_live_c1, rep.g8_h7_pert_ok)
	fmt.printf("==========================================================================\n")

	// Emit clean deterministic JSON
	b: strings.Builder
	strings.builder_init(&b); defer strings.builder_destroy(&b)
	strings.write_string(&b, "{\n")
	fmt.sbprintf(&b, "  \"campaign\": \"stem-cell-v01\",\n  \"attempt\": \"stem-cell-a002\",\n  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"review\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n  \"max_lerr\": %d,\n  \"total_neg_clamps\": %d,\n  \"total_eval_scars\": %d,\n  \"total_wave_leaks\": %d,\n  \"total_ops\": %d,\n",
		rep.origin_root, rep.max_lerr, rep.total_neg_clamps, rep.total_eval_scars, rep.total_wave_leaks, rep.total_ops)
	strings.write_string(&b, "  \"predictions\": { ")
	fmt.sbprintf(&b, "\"P1\": %s, \"P2\": %s, \"P3\": %s, \"P4\": %s ",
		"true" if rep.p1_confirmed else "false", "true" if rep.p2_confirmed else "false",
		"true" if rep.p3_confirmed else "false", "true" if rep.p4_confirmed else "false")
	strings.write_string(&b, "},\n")

	// G0
	strings.write_string(&b, "  \"sc2_g0\": { ")
	fmt.sbprintf(&b, "\"exact_ok\": %s, \"two_bit_ok\": %d, \"m7_k2_cnt\": %d, \"m7_par_acc8\": %d, \"ep1\": ",
		"true" if rep.g0_exact_ok else "false", rep.g0_two_bit_ok, rep.g0_m7_k2_cnt, rep.g0_m7_par_acc8)
	w_u32_arr(&b, rep.g0_ep1_hist[:])
	strings.write_string(&b, ", \"ep2\": "); w_u32_arr(&b, rep.g0_ep2_hist[:])
	strings.write_string(&b, ", \"ep4\": "); w_u32_arr(&b, rep.g0_ep4_hist[:])
	strings.write_string(&b, " },\n")

	// G1
	strings.write_string(&b, "  \"sc2_g1\": [\n")
	for ai in 0 ..< 7 {
		r := rep.g1_arms[ai]
		strings.write_string(&b, "    { ")
		fmt.sbprintf(&b, "\"arm\": \"%s\", \"wit_gamma\": %d, \"wit_xor_ok\": %s, \"k2_fixed_vocab\": %d, \"k2_enum_vocab\": %d, \"k2_xor_fixed\": %d, \"k2_xor_enum\": %d, \"k2_xnor_enum\": %d, \"k2_mean_abs_gam\": %d, \"k3_enum_vocab\": %d, \"k3_parity_cnt\": %d, \"k3_maj_cnt\": %d, \"k3_mux_cnt\": %d, \"wit_z\": ",
			arm_names[ai], r.wit_gamma, "true" if r.wit_xor_ok else "false",
			r.k2_fixed_vocab, r.k2_enum_vocab, r.k2_xor_fixed, r.k2_xor_enum, r.k2_xnor_enum, r.k2_mean_abs_gam,
			r.k3_enum_vocab, r.k3_parity_cnt, r.k3_maj_cnt, r.k3_mux_cnt)
		w_i32_arr(&b, r.wit_z[:])
		strings.write_string(&b, " }" if ai == 6 else " },\n")
	}
	strings.write_string(&b, "\n  ],\n")

	// G2
	strings.write_string(&b, "  \"sc2_g2\": { ")
	fmt.sbprintf(&b, "\"expr_m0_k2_b0\": %d, \"expr_m3_k2_b0\": %d, \"expr_m3_k2_b1\": %d, \"acq_hebb_k2_b0\": %d, \"acq_3fac_k2_b0\": %d, \"acq_3fac_k2_b1\": %d, \"acq_3fac_xor_ok\": %s, \"acq_3fac_xor_stp\": %d, \"acq_3fac_k3_par\": %s, \"acq_3fac_k3_maj\": %s, \"acq_3fac_k3_mux\": %s, \"ret_live_physis\": %d, \"ret_live_hybrid\": %d, \"ret_quiet_16\": %d ",
		rep.g2.expr_m0_k2_b0, rep.g2.expr_m3_k2_b0, rep.g2.expr_m3_k2_b1,
		rep.g2.acq_hebb_k2_b0, rep.g2.acq_3fac_k2_b0, rep.g2.acq_3fac_k2_b1,
		"true" if rep.g2.acq_3fac_xor_ok else "false", rep.g2.acq_3fac_xor_stp,
		"true" if rep.g2.acq_3fac_k3_par else "false", "true" if rep.g2.acq_3fac_k3_maj else "false", "true" if rep.g2.acq_3fac_k3_mux else "false",
		rep.g2.ret_live_physis, rep.g2.ret_live_hybrid, rep.g2.ret_quiet_16)
	strings.write_string(&b, "},\n")

	// G3
	strings.write_string(&b, "  \"sc2_g3\": {\n    \"n1_single\": "); w_hab(&b, rep.g3_n1_single)
	strings.write_string(&b, ",\n    \"h0_sym\": "); w_hab(&b, rep.g3_h0_sym)
	strings.write_string(&b, ",\n    \"h1_or_and\": "); w_hab(&b, rep.g3_h1_or_and)
	strings.write_string(&b, ",\n    \"h2_xor_xnor_b0\": "); w_hab(&b, rep.g3_h2_xor_xnor_b0)
	strings.write_string(&b, ",\n    \"h2_xor_xnor_b1\": "); w_hab(&b, rep.g3_h2_xor_xnor_b1)
	strings.write_string(&b, ",\n    \"h3_par_maj\": "); w_hab(&b, rep.g3_h3_par_maj)
	strings.write_string(&b, ",\n    \"h4_mux_par\": "); w_hab(&b, rep.g3_h4_mux_par)
	strings.write_string(&b, ",\n    \"h5_four_b0\": "); w_hab(&b, rep.g3_h5_four_b0)
	strings.write_string(&b, ",\n    \"h5_eight_b0\": "); w_hab(&b, rep.g3_h5_eight_b0)
	strings.write_string(&b, "\n  },\n")

	// G4
	strings.write_string(&b, "  \"sc2_g4\": {\n    \"h1_b0\": "); w_trans(&b, rep.g4_mat_h1_b0)
	strings.write_string(&b, ",\n    \"h2_b1\": "); w_trans(&b, rep.g4_ind_h2_b1)
	strings.write_string(&b, "\n  },\n")

	// G5
	strings.write_string(&b, "  \"sc2_g5\": [\n")
	for oi in 0 ..< 7 {
		o := rep.g5_ops[oi]
		strings.write_string(&b, "    { ")
		fmt.sbprintf(&b, "\"op\": \"%s\", \"bits\": %d, \"k2_mean_orb_x10\": %d, \"k2_max_orb\": %d, \"k3_mean_orb_x10\": %d, \"k3_max_orb\": %d, \"invertible\": %s, \"interference\": %d, \"select_ops\": %d ",
			op_names[oi], o.bits_used, o.k2_mean_orb_x10, o.k2_max_orb, o.k3_mean_orb_x10, o.k3_max_orb,
			"true" if o.invertible else "false", o.interference, o.select_ops)
		strings.write_string(&b, "}" if oi == 6 else "},\n")
	}
	strings.write_string(&b, "\n  ],\n")

	// G6
	strings.write_string(&b, "  \"sc2_g6\": [\n")
	for ci in 0 ..< 7 {
		c := rep.g6_cons[ci]
		strings.write_string(&b, "    { ")
		fmt.sbprintf(&b, "\"strat\": \"%s\", \"lock_bits\": %d, \"irreversible\": %s, \"normal_acc8\": %d, \"adv_rep_acc8\": %d, \"delayed_rare_8\": %d, \"noise_acc8\": %d, \"regime_flip_8\": %d, \"p3_broken\": %s ",
			cs_names[ci], c.lock_bits, "true" if c.irreversible else "false",
			c.normal_acc8, c.adv_rep_acc8, c.delayed_rare_8, c.noise_acc8, c.regime_flip_8,
			"true" if c.p3_broken else "false")
		strings.write_string(&b, "}" if ci == 6 else "},\n")
	}
	strings.write_string(&b, "\n  ],\n")

	// G7
	strings.write_string(&b, "  \"sc2_g7\": { ")
	fmt.sbprintf(&b, "\"n_steps\": %d, \"delay_b0_pers\": %d, \"delay_b0_flush\": %d, \"coinc_b0_pers\": %d, \"coinc_b0_flush\": %d, \"coinc_hit_pers\": %d, \"coinc_hit_flush\": %d, \"seq10_b0_pers\": %d, \"seq10_b0_flush\": %d, \"seq10_hit_pers\": %d, \"seq10_hit_flush\": %d, \"rpar_b0_pers\": %d, \"rpar_b1_cell\": %d ",
		rep.g7_temp.n_steps, rep.g7_temp.delay_b0_pers, rep.g7_temp.delay_b0_flush,
		rep.g7_temp.coinc_b0_pers, rep.g7_temp.coinc_b0_flush, rep.g7_temp.coinc_hit_pers, rep.g7_temp.coinc_hit_flush,
		rep.g7_temp.seq10_b0_pers, rep.g7_temp.seq10_b0_flush, rep.g7_temp.seq10_hit_pers, rep.g7_temp.seq10_hit_flush,
		rep.g7_temp.rpar_b0_pers, rep.g7_temp.rpar_b1_cell)
	strings.write_string(&b, "},\n")

	// G8
	strings.write_string(&b, "  \"sc2_g8\": { ")
	fmt.sbprintf(&b, "\"h6_rev_c0\": %d, \"h6_rev_c1\": %d, \"h6_rev_rounds\": %d, \"h7_live_c0\": %d, \"h7_live_c1\": %d, \"h7_pert_ok\": %d ",
		rep.g8_h6_rev_c0, rep.g8_h6_rev_c1, rep.g8_h6_rev_rounds, rep.g8_h7_live_c0, rep.g8_h7_live_c1, rep.g8_h7_pert_ok)
	strings.write_string(&b, "},\n")

	// G9
	p_names := [9]string{"ISO_B0", "ISO_B1", "ISO_B4", "ISO_B8", "M3_RAW_B0", "M3_RAW_B1", "SHARED_5x5_B0", "SHARED_5x5_B1", "M7_A001_B0"}
	strings.write_string(&b, "  \"sc2_g9_pareto\": [\n")
	for pi in 0 ..< 9 {
		p := rep.g9_pareto[pi]
		strings.write_string(&b, "    { ")
		fmt.sbprintf(&b, "\"arch\": \"%s\", \"cell_bits\": %d, \"perm_bits_pack\": %d, \"perm_bits_raw\": %d, \"vol_wave_bits\": %d, \"prog_bytes_est\": %d, \"k2_diversity\": %d, \"concurrent_cap\": %d, \"train_ops\": %d, \"eval_ops\": %d, \"comm_energy\": %d, \"teacher_bits\": %d, \"acq_latency\": %d ",
			p_names[pi], p.cell_bits, p.perm_bits_pack, p.perm_bits_raw, p.vol_wave_bits, p.prog_bytes_est,
			p.k2_diversity, p.concurrent_cap, p.train_ops, p.eval_ops, p.comm_energy, p.teacher_bits, p.acq_latency)
		strings.write_string(&b, "}" if pi == 8 else "},\n")
	}
	strings.write_string(&b, "\n  ]\n}\n")

	out_path := fmt.tprintf("%s/sc2_a002_results.json", out_dir)
	if err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b)); err != nil {
		fmt.eprintf("ERROR: failed to write %s (%v)\n", out_path, err)
		os.exit(1)
	}
}

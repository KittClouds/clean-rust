package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import sc "../src"

fmt_arr_u32 :: proc(b: ^strings.Builder, a: []u32) {
	strings.write_byte(b, '[')
	for i := 0; i < len(a); i += 1 {
		if i > 0 { strings.write_byte(b, ',') }
		fmt.sbprintf(b, "%d", a[i])
	}
	strings.write_byte(b, ']')
}

fmt_arr_u8 :: proc(b: ^strings.Builder, a: []u8) {
	strings.write_byte(b, '[')
	for i := 0; i < len(a); i += 1 {
		if i > 0 { strings.write_byte(b, ',') }
		fmt.sbprintf(b, "%d", a[i])
	}
	strings.write_byte(b, ']')
}

fmt_acct :: proc(b: ^strings.Builder, a: sc.Budget_Accounting) {
	strings.write_byte(b, '{')
	fmt.sbprintf(
		b,
		"\"cell_bits\":%d,\"sub_active_bits\":%d,\"sub_total_bits_packed\":%d,\"sub_total_bits_raw\":%d,\"volatile_bits_flushed\":%d,\"train_ops\":%d,\"eval_ops\":%d,\"train_ticks\":%d,\"eval_ticks\":%d,\"comm_train\":%d,\"comm_eval\":%d,\"eval_scars\":%d",
		a.cell_bits, a.sub_active_bits, a.sub_total_bits_packed, a.sub_total_bits_raw, a.volatile_bits_flushed,
		a.train_ops, a.eval_ops, a.train_ticks, a.eval_ticks, a.comm_train, a.comm_eval, a.eval_scars,
	)
	strings.write_byte(b, '}')
}

main :: proc() {
	out_dir := "."
	if len(os.args) >= 2 { out_dir = os.args[1] }

	rep := new(sc.Sc_Report); defer free(rep)
	gs1 := new(sc.Gmn_Sub); defer free(gs1)
	gs2 := new(sc.Gmn_Sub); defer free(gs2)

	t0 := time.now()
	sc.run_stem_cell_a001_suite(rep, gs1, gs2)
	elapsed_ms := i64(time.duration_milliseconds(time.diff(t0, time.now())))

	fmt.printf("==========================================================================\n")
	fmt.printf("STEM-CELL-A001 · The First Bit (0..8 Bits & Native GMN vs Ref Substrate)\n")
	fmt.printf("  elapsed=%d ms | ops=%d | max_lerr=%d | neg_clamps=%d | eval_scars=%d | wave_leaks=%d | root=0x%016x\n",
		elapsed_ms, rep.total_ops, rep.max_lerr, rep.total_neg_clamps, rep.total_eval_scars, rep.total_wave_leaks, rep.origin_root)
	fmt.printf("  SC-G0: exact_match=%v | ep1=%v | ep2=%v | ep4=%v | 2bit=%d/%d\n",
		rep.g0_exact_match, rep.g0_ep1_hist, rep.g0_ep2_hist, rep.g0_ep4_hist, rep.g0_two_bit_exact, rep.g0_two_bit_total)
	fmt.printf("  SC-G1 (k=2, b=0..8): iso=%v | ref_pre=%v | gmn_pre=%v | gmn_physis=%v\n",
		rep.g1_iso_k2, rep.g1_ref_fixed_pre_k2, rep.g1_gmn_frozen_pre_k2, rep.g1_gmn_physis_k2)
	fmt.printf("  SC-G2 (PARITY b=0): ref_fix=%d/8 ref_adp=%d/8 | gmn_frz=%d/8 gmn_phy=%d/8 gmn_hyb=%d/8 (min_on=%d max_off=%d eval_scars=%d)\n",
		rep.g2_ref_fixed_acc8, rep.g2_ref_adapt_acc8, rep.g2_gmn_frozen_acc8, rep.g2_gmn_physis_acc8, rep.g2_gmn_hybrid_acc8,
		rep.g2_gmn_min_on_rx, rep.g2_gmn_max_off_rx, rep.g2_gmn_eval_scars)
	fmt.printf("  SC-G3 (Transplant): b0_self=%d/8 b0_cell_only=%d/8 b0_mat_only=%d/8 | comp(~PARITY->PARITY): b0=%d/8 mem1b=%d/8 reg1b=%d/8 | ortho(MUX->PARITY) reg1b=%d/8\n",
		rep.g3_b0_self_gmn, rep.g3_b0_cell_only_gmn, rep.g3_b0_mat_only_gmn,
		rep.g3_comp_b0_gmn, rep.g3_comp_mem1b_gmn, rep.g3_comp_reg1b_gmn, rep.g3_ortho_reg1b_gmn)
	fmt.printf("  SC-G4 (16 2-in): iso=%v | gmn_physis=%v | order_invar_b0=%v\n",
		rep.g4_iso_by_b, rep.g4_gmn_physis_by_b, rep.g4_gmn_order_invar_b0)
	fmt.printf("  SC-G5 (3-in): perc4b(P=%d M=%d X=%d) | ref_b0(P=%d M=%d X=%d) | gmn_b0(P=%d M=%d X=%d)\n",
		rep.g5_perc_4b_parity, rep.g5_perc_4b_maj, rep.g5_perc_4b_mux,
		rep.g5_ref_b0_parity, rep.g5_ref_b0_maj, rep.g5_ref_b0_mux,
		rep.g5_gmn_b0_parity, rep.g5_gmn_b0_maj, rep.g5_gmn_b0_mux)
	fmt.printf("  SC-G6 (Retention): phy_sil=%v | phy_act2048=%d/8 | hyb_sil2048=%d/8 | hyb_act2048=%d/8 | noise(b0=%d/8 lock1b=%d/8 prem=%d/8)\n",
		rep.g6_gmn_physis_curve, rep.g6_gmn_physis_act2048, rep.g6_gmn_hybrid_sil2048, rep.g6_gmn_hybrid_act2048,
		rep.g6_noise_b0_gmn, rep.g6_noise_reg1b_lock, rep.g6_noise_premature_b1)
	fmt.printf("  SC-G7A (PARITY<->~PARITY): b0_nowipe=%d/8 b0_wipe_t2=%d/8 b0_wipe_ret=%d/8 | reg1b_frz=%d/8(ret=%d/8) | reg1b_adp(c1=%d/8 z0=%d/8) | reg2b_adp_z0=%d/8(ret=%d/8)\n",
		rep.g7a_b0_no_wipe_t2, rep.g7a_b0_wipe_t2, rep.g7a_b0_wipe_t1_ret,
		rep.g7a_reg1b_frozen_t2, rep.g7a_reg1b_frozen_ret,
		rep.g7a_reg1b_adapt_c1_t2, rep.g7a_reg1b_adapt_z0_t2,
		rep.g7a_reg2b_adapt_z0_t2, rep.g7a_reg2b_adapt_ret)
	fmt.printf("  SC-G7B (OR/XOR->AND 2-Bank): b0=%d/4 | reg1b_OR_AND=%d/4(OR_kept=%d/4) | reg1b_XOR_AND(c1=%d/4 x3_contam=%d/4) | reg2b_x3=%d/4 | iso4b=%d/4(OR_kept=%d/4)\n",
		rep.g7b_b0_or_to_and, rep.g7b_reg1b_bank_and, rep.g7b_reg1b_bank_or_kept,
		rep.g7b_reg1b_xor_and_c1, rep.g7b_reg1b_xor_and_x3, rep.g7b_reg2b_xor_and_x3,
		rep.g7b_iso4b_or_to_and, rep.g7b_iso4b_or_kept)
	fmt.printf("==========================================================================\n")

	b: strings.Builder
	strings.builder_init(&b); defer strings.builder_destroy(&b)
	strings.write_string(&b, "{\n")
	fmt.sbprintf(&b, "  \"campaign\": \"stem-cell-v01\",\n  \"attempt\": \"stem-cell-a001\",\n  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"review\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n  \"max_lerr\": %d,\n  \"total_neg_clamps\": %d,\n  \"total_eval_scars\": %d,\n  \"total_wave_leaks\": %d,\n  \"total_ops\": %d,\n",
		rep.origin_root, rep.max_lerr, rep.total_neg_clamps, rep.total_eval_scars, rep.total_wave_leaks, rep.total_ops)

	// G0
	strings.write_string(&b, "  \"sc_g0\": { \"exact_match\": ")
	strings.write_string(&b, "true" if rep.g0_exact_match else "false")
	strings.write_string(&b, ", \"ep1_hist\": "); fmt_arr_u32(&b, rep.g0_ep1_hist[:])
	strings.write_string(&b, ", \"ep2_hist\": "); fmt_arr_u32(&b, rep.g0_ep2_hist[:])
	strings.write_string(&b, ", \"ep4_hist\": "); fmt_arr_u32(&b, rep.g0_ep4_hist[:])
	fmt.sbprintf(&b, ", \"two_bit_exact\": %d, \"two_bit_total\": %d },\n", rep.g0_two_bit_exact, rep.g0_two_bit_total)

	// G1
	strings.write_string(&b, "  \"sc_g1\": {\n    \"theo_k1\": "); fmt_arr_u32(&b, rep.g1_theo_k1[:])
	strings.write_string(&b, ",\n    \"theo_k2\": "); fmt_arr_u32(&b, rep.g1_theo_k2[:])
	strings.write_string(&b, ",\n    \"theo_k3\": "); fmt_arr_u32(&b, rep.g1_theo_k3[:])
	strings.write_string(&b, ",\n    \"iso_k1\": "); fmt_arr_u32(&b, rep.g1_iso_k1[:])
	strings.write_string(&b, ",\n    \"iso_k2\": "); fmt_arr_u32(&b, rep.g1_iso_k2[:])
	strings.write_string(&b, ",\n    \"iso_k3\": "); fmt_arr_u32(&b, rep.g1_iso_k3[:])
	strings.write_string(&b, ",\n    \"ref_fixed_blank_k2\": "); fmt_arr_u32(&b, rep.g1_ref_fixed_blank_k2[:])
	strings.write_string(&b, ",\n    \"ref_fixed_pre_k2\": "); fmt_arr_u32(&b, rep.g1_ref_fixed_pre_k2[:])
	strings.write_string(&b, ",\n    \"ref_adapt_k2\": "); fmt_arr_u32(&b, rep.g1_ref_adapt_k2[:])
	strings.write_string(&b, ",\n    \"ref_adapt_k3\": "); fmt_arr_u32(&b, rep.g1_ref_adapt_k3[:])
	strings.write_string(&b, ",\n    \"gmn_frozen_blank_k2\": "); fmt_arr_u32(&b, rep.g1_gmn_frozen_blank_k2[:])
	strings.write_string(&b, ",\n    \"gmn_frozen_pre_k2\": "); fmt_arr_u32(&b, rep.g1_gmn_frozen_pre_k2[:])
	strings.write_string(&b, ",\n    \"gmn_physis_k2\": "); fmt_arr_u32(&b, rep.g1_gmn_physis_k2[:])
	strings.write_string(&b, "\n  },\n")

	// G2
	strings.write_string(&b, "  \"sc_g2\": { ")
	fmt.sbprintf(&b, "\"ref_fixed\": %d, \"ref_adapt\": %d, \"gmn_frozen\": %d, \"gmn_physis\": %d, \"gmn_hybrid\": %d, \"gmn_min_on_rx\": %d, \"gmn_max_off_rx\": %d, \"gmn_eval_scars\": %d ",
		rep.g2_ref_fixed_acc8, rep.g2_ref_adapt_acc8, rep.g2_gmn_frozen_acc8, rep.g2_gmn_physis_acc8, rep.g2_gmn_hybrid_acc8,
		rep.g2_gmn_min_on_rx, rep.g2_gmn_max_off_rx, rep.g2_gmn_eval_scars)
	strings.write_string(&b, "},\n")

	// G3
	strings.write_string(&b, "  \"sc_g3\": { ")
	fmt.sbprintf(&b, "\"b0_self_gmn\": %d, \"b0_cell_only_gmn\": %d, \"b0_mat_only_gmn\": %d, \"b8_cell_only_iso\": %d, \"b8_mat_only_iso\": %d, \"comp_b0_gmn\": %d, \"comp_mem1b_gmn\": %d, \"comp_reg1b_gmn\": %d, \"ortho_reg1b_gmn\": %d, \"b0_mat_only_ref\": %d, \"comp_reg1b_ref\": %d ",
		rep.g3_b0_self_gmn, rep.g3_b0_cell_only_gmn, rep.g3_b0_mat_only_gmn, rep.g3_b8_cell_only_iso, rep.g3_b8_mat_only_iso,
		rep.g3_comp_b0_gmn, rep.g3_comp_mem1b_gmn, rep.g3_comp_reg1b_gmn, rep.g3_ortho_reg1b_gmn,
		rep.g3_b0_mat_only_ref, rep.g3_comp_reg1b_ref)
	strings.write_string(&b, "},\n")

	// G4
	strings.write_string(&b, "  \"sc_g4\": { \"iso_by_b\": "); fmt_arr_u32(&b, rep.g4_iso_by_b[:])
	strings.write_string(&b, ", \"ref_adapt_by_b\": "); fmt_arr_u32(&b, rep.g4_ref_adapt_by_b[:])
	strings.write_string(&b, ", \"gmn_physis_by_b\": "); fmt_arr_u32(&b, rep.g4_gmn_physis_by_b[:])
	strings.write_string(&b, ", \"gmn_order_invar_b0\": ")
	strings.write_string(&b, "true" if rep.g4_gmn_order_invar_b0 else "false")
	strings.write_string(&b, " },\n")

	// G5
	strings.write_string(&b, "  \"sc_g5\": { \"iso_tab_parity\": "); fmt_arr_u8(&b, rep.g5_iso_tab_parity[:])
	strings.write_string(&b, ", \"iso_tab_maj\": "); fmt_arr_u8(&b, rep.g5_iso_tab_maj[:])
	strings.write_string(&b, ", \"iso_tab_mux\": "); fmt_arr_u8(&b, rep.g5_iso_tab_mux[:])
	fmt.sbprintf(&b, ", \"perc_4b\": [%d,%d,%d], \"perc_8b\": [%d,%d,%d], \"ref_b0\": [%d,%d,%d], \"gmn_b0\": [%d,%d,%d] },\n",
		rep.g5_perc_4b_parity, rep.g5_perc_4b_maj, rep.g5_perc_4b_mux,
		rep.g5_perc_8b_parity, rep.g5_perc_8b_maj, rep.g5_perc_8b_mux,
		rep.g5_ref_b0_parity, rep.g5_ref_b0_maj, rep.g5_ref_b0_mux,
		rep.g5_gmn_b0_parity, rep.g5_gmn_b0_maj, rep.g5_gmn_b0_mux)

	// G6
	strings.write_string(&b, "  \"sc_g6\": { \"iso_8b_2048\": ")
	fmt.sbprintf(&b, "%d, \"gmn_frozen_2048\": %d, \"gmn_physis_curve\": ", rep.g6_iso_8b_2048, rep.g6_gmn_frozen_2048)
	fmt_arr_u8(&b, rep.g6_gmn_physis_curve[:])
	fmt.sbprintf(&b, ", \"gmn_physis_act2048\": %d, \"gmn_hybrid_sil2048\": %d, \"gmn_hybrid_act2048\": %d, \"noise_b0_gmn\": %d, \"noise_reg1b_lock\": %d, \"noise_premature_b1\": %d },\n",
		rep.g6_gmn_physis_act2048, rep.g6_gmn_hybrid_sil2048, rep.g6_gmn_hybrid_act2048,
		rep.g6_noise_b0_gmn, rep.g6_noise_reg1b_lock, rep.g6_noise_premature_b1)

	// G7
	strings.write_string(&b, "  \"sc_g7\": { ")
	fmt.sbprintf(&b, "\"a_b0_no_wipe_t2\": %d, \"a_b0_wipe_t2\": %d, \"a_b0_wipe_t1_ret\": %d, \"a_reg1b_frozen_t2\": %d, \"a_reg1b_frozen_ret\": %d, \"a_reg1b_adapt_c1_t2\": %d, \"a_reg1b_adapt_z0_t2\": %d, \"a_reg2b_adapt_z0_t2\": %d, \"a_reg2b_adapt_ret\": %d, \"b_b0_or_to_and\": %d, \"b_reg1b_bank_and\": %d, \"b_reg1b_bank_or_kept\": %d, \"b_reg1b_xor_and_c1\": %d, \"b_reg1b_xor_and_x3\": %d, \"b_reg2b_xor_and_x3\": %d, \"b_iso4b_or_to_and\": %d, \"b_iso4b_or_kept\": %d ",
		rep.g7a_b0_no_wipe_t2, rep.g7a_b0_wipe_t2, rep.g7a_b0_wipe_t1_ret,
		rep.g7a_reg1b_frozen_t2, rep.g7a_reg1b_frozen_ret,
		rep.g7a_reg1b_adapt_c1_t2, rep.g7a_reg1b_adapt_z0_t2,
		rep.g7a_reg2b_adapt_z0_t2, rep.g7a_reg2b_adapt_ret,
		rep.g7b_b0_or_to_and, rep.g7b_reg1b_bank_and, rep.g7b_reg1b_bank_or_kept,
		rep.g7b_reg1b_xor_and_c1, rep.g7b_reg1b_xor_and_x3, rep.g7b_reg2b_xor_and_x3,
		rep.g7b_iso4b_or_to_and, rep.g7b_iso4b_or_kept)
	strings.write_string(&b, "},\n")

	// G8
	strings.write_string(&b, "  \"sc_g8\": {\n    \"iso_b0\": "); fmt_acct(&b, rep.g8_iso_b0)
	strings.write_string(&b, ",\n    \"iso_b4\": "); fmt_acct(&b, rep.g8_iso_b4)
	strings.write_string(&b, ",\n    \"iso_b8\": "); fmt_acct(&b, rep.g8_iso_b8)
	strings.write_string(&b, ",\n    \"ref_b0\": "); fmt_acct(&b, rep.g8_ref_b0)
	strings.write_string(&b, ",\n    \"gmn_b0\": "); fmt_acct(&b, rep.g8_gmn_b0)
	strings.write_string(&b, ",\n    \"gmn_b1_reg\": "); fmt_acct(&b, rep.g8_gmn_b1_reg)
	strings.write_string(&b, ",\n    \"gmn_b2_reg\": "); fmt_acct(&b, rep.g8_gmn_b2_reg)
	strings.write_string(&b, "\n  }\n}\n")

	out_path := fmt.tprintf("%s/sc_a001_results.json", out_dir)
	if err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b)); err != nil {
		fmt.eprintf("ERROR: failed to write %s (%v)\n", out_path, err)
		os.exit(1)
	}
}

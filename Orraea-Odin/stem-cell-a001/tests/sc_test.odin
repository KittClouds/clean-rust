package stem_cell_a001_tests

import "core:testing"
import sc "../src"

@(test)
test_stem_cell_a001_all_gates :: proc(t: ^testing.T) {
	rep := new(sc.Sc_Report); defer free(rep)
	gs1 := new(sc.Gmn_Sub); defer free(gs1)
	gs2 := new(sc.Gmn_Sub); defer free(gs2)

	sc.run_stem_cell_a001_suite(rep, gs1, gs2)

	// Global physics & hygiene invariants
	testing.expect(t, rep.max_lerr == 0, "GMN energy ledger error must be 0")
	testing.expect(t, rep.total_neg_clamps == 0, "GMN negative clamps must be 0")
	testing.expect(t, rep.total_eval_scars == 0, "Frozen eval scars must be 0")
	testing.expect(t, rep.total_wave_leaks == 0, "Pre-eval wave leaks must be 0")

	// SC-G0 exact Lacey baseline match
	testing.expect(t, rep.g0_exact_match, "SC-G0 must exactly reproduce Lacey Act 1 counts")
	testing.expect(t, rep.g0_two_bit_exact == 1016 && rep.g0_two_bit_total == 1016, "SC-G0 2-bit control 1016/1016")

	// SC-G1 state-count bounds and substrate lifting
	for bi := 0; bi < sc.SC_BUDGET_COUNT; bi += 1 {
		testing.expect(t, rep.g1_iso_k1[bi] == rep.g1_theo_k1[bi], "SC-G1 iso k=1 bound")
		testing.expect(t, rep.g1_iso_k2[bi] == rep.g1_theo_k2[bi], "SC-G1 iso k=2 bound")
		testing.expect(t, rep.g1_iso_k3[bi] == rep.g1_theo_k3[bi], "SC-G1 iso k=3 bound")
		testing.expect(t, rep.g1_ref_fixed_blank_k2[bi] == rep.g1_iso_k2[bi], "Fixed blank Ref adds 0 diversity")
		testing.expect(t, rep.g1_gmn_frozen_blank_k2[bi] == rep.g1_iso_k2[bi], "Frozen blank GMN adds 0 diversity")
		testing.expect(t, rep.g1_gmn_physis_k2[bi] == 16, "Adaptive GMN attains 16/16 for all b=0..8")
	}
	testing.expect(t, rep.g1_gmn_frozen_pre_k2[0] == 1 && rep.g1_gmn_frozen_pre_k2[1] == 2, "1-bit polarity regulator doubles diversity on frozen trained GMN")

	// SC-G2 fixed vs adaptive parity & zero crosstalk
	testing.expect(t, rep.g2_gmn_frozen_acc8 == 4 && rep.g2_gmn_physis_acc8 == 8 && rep.g2_gmn_hybrid_acc8 == 8, "SC-G2 fixed vs adaptive")
	testing.expect(t, rep.g2_gmn_max_off_rx == 0 && rep.g2_gmn_eval_scars == 0, "SC-G2 zero crosstalk and zero eval scars")

	// SC-G3 transplantation & complement test
	testing.expect(t, rep.g3_b0_self_gmn == 8 && rep.g3_b0_cell_only_gmn == 4 && rep.g3_b0_mat_only_gmn == 8, "SC-G3 0-bit material localization")
	testing.expect(t, rep.g3_comp_b0_gmn == 0 && rep.g3_comp_reg1b_gmn == 8, "SC-G3 1-bit polarity regulator recovers 8/8 on complement substrate")
	testing.expect(t, rep.g3_ortho_reg1b_gmn == 4, "SC-G3 honest negative control on orthogonal substrate")

	// SC-G4 all 16 two-input functions + 3-order invariance
	testing.expect(t, rep.g4_gmn_order_invar_b0, "SC-G4 16/16 across all 3 presentation orders at b=0")

	// SC-G5 3-input PARITY, MAJORITY, MUX
	testing.expect(t, rep.g5_perc_4b_maj == 8 && rep.g5_perc_4b_parity < 8 && rep.g5_perc_4b_mux < 8, "SC-G5 4-bit perceptron separates MAJORITY from PARITY/MUX")
	testing.expect(t, rep.g5_gmn_b0_parity == 8 && rep.g5_gmn_b0_maj == 8 && rep.g5_gmn_b0_mux == 8, "SC-G5 0-bit cell + GMN solves all 3")

	// SC-G6 retention & use-it-or-lose-it HYBRID law + 1-bit lock gate
	testing.expect(t, rep.g6_gmn_frozen_2048 == 8, "SC-G6 GMN FROZEN holds 8/8")
	testing.expect(t, rep.g6_gmn_physis_act2048 == 4 && rep.g6_gmn_hybrid_sil2048 == 4 && rep.g6_gmn_hybrid_act2048 == 8, "SC-G6 HYBRID use-it-or-lose-it law")
	testing.expect(t, rep.g6_noise_b0_gmn < 8 && rep.g6_noise_reg1b_lock == 8 && rep.g6_noise_premature_b1 < 8, "SC-G6 1-bit lock gate & premature-lock boundary")

	// SC-G7 sequential respecialization & catastrophic forgetting
	testing.expect(t, rep.g7a_b0_no_wipe_t2 == 4 && rep.g7a_b0_wipe_t2 == 8 && rep.g7a_b0_wipe_t1_ret == 0, "SC-G7A b=0 interference & wipe forgetting")
	testing.expect(t, rep.g7a_reg1b_frozen_t2 == 8 && rep.g7a_reg1b_frozen_ret == 8, "SC-G7A 1-bit regulator on frozen GMN")
	testing.expect(t, rep.g7a_reg1b_adapt_c1_t2 == 8 && rep.g7a_reg1b_adapt_z0_t2 == 7, "SC-G7A 1-bit adaptive order boundary")
	testing.expect(t, rep.g7a_reg2b_adapt_z0_t2 == 8 && rep.g7a_reg2b_adapt_ret == 8, "SC-G7A 2-bit lock+polarity order-invariant recovery")
	testing.expect(t, rep.g7b_b0_or_to_and == 2 && rep.g7b_reg1b_bank_and == 4 && rep.g7b_reg1b_bank_or_kept == 4, "SC-G7B 1-bit bank selector prevents catastrophic forgetting on OR->AND")
	testing.expect(t, rep.g7b_reg1b_xor_and_c1 == 4 && rep.g7b_reg1b_xor_and_x3 == 3 && rep.g7b_reg2b_xor_and_x3 == 4, "SC-G7B 1-bit bank boundary & 2-bit lock+bank closure")
	testing.expect(t, rep.g7b_iso4b_or_to_and == 4 && rep.g7b_iso4b_or_kept == 2, "SC-G7B isolated 4-bit catastrophic forgetting")

	// SC-G8 exact accounting non-zero & zero-carve 1-bit switch
	testing.expect(t, rep.g8_gmn_b0.sub_total_bits_packed == 3360 && rep.g8_gmn_b1_reg.train_ticks == 0, "SC-G8 accounting")
}

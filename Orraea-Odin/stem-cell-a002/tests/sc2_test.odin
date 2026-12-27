package stem_cell_a002_tests

import "core:testing"
import gmn "../../gmn-a001/src"
import sc2 "../src"

@(test)
test_stem_cell_a002_all_gates :: proc(t: ^testing.T) {
	rep := new(sc2.Sc2_Report); defer free(rep)
	mesh := new(gmn.Gmn_Mesh); defer free(mesh)

	sc2.run_stem_cell_a002_suite(rep, mesh)

	// Global physics & anti-leakage invariants
	testing.expect(t, rep.max_lerr == 0, "GMN ledger error must be 0")
	testing.expect(t, rep.total_neg_clamps == 0, "Negative clamps must be 0")
	testing.expect(t, rep.total_eval_scars == 0, "M7 frozen eval scars must be 0")
	testing.expect(t, rep.total_wave_leaks == 0, "Pre-eval wave leaks must be 0")

	// SC2-G0: exact A001 controls reproduced
	testing.expect(t, rep.g0_exact_ok, "SC2-G0 exact A001 & M7 parity")

	// SC2-G1 & P1: exact linear ref fails XOR (0/2048, Gamma==0) while M3 frozen int expresses XOR with b=0!
	testing.expect(t, rep.g1_arms[0].wit_gamma == 0 && !rep.g1_arms[0].wit_xor_ok && rep.g1_arms[0].k2_xor_enum == 0, "M0 linear reference fails XOR")
	testing.expect(t, rep.g1_arms[3].wit_xor_ok && rep.g1_arms[3].wit_gamma == -8, "M3 frozen integer witness expresses XOR")
	testing.expect(t, rep.p1_confirmed, "P1 must be confirmed")

	// SC2-G2: M0 expressivity strictly < M3 expressivity (XOR gap); local 3-factor acquires XOR!
	testing.expect(t, rep.g2.expr_m0_k2_b0 < rep.g2.expr_m3_k2_b0, "M3 beats M0 linear ceiling")
	testing.expect(t, rep.g2.acq_3fac_xor_ok, "Autonomous local 3-factor acquires XOR from uniform K=32")

	// SC2-G3 & P2: zero-bit shared-tissue concurrent differentiation (H1 OR+AND) + b=1 H2 (XOR+XNOR)
	testing.expect(t, rep.g3_h1_or_and.all_exact && rep.g3_h1_or_and.distinct_exact == 2 && rep.g3_h1_or_and.shared_edges > 0, "P2 H1 shared-tissue 0-bit differentiation")
	testing.expect(t, !rep.g3_h2_xor_xnor_b0.all_exact && rep.g3_h2_xor_xnor_b1.all_exact, "H2 b=0 f(00)=1 boundary vs b=1 polarity differentiation")
	testing.expect(t, rep.p2_confirmed, "P2 must be confirmed")

	// SC2-G4: Causal localization — H1 (b=0) follows material (reset breaks it, transplant preserves it, swap_pos transfers it);
	//         H2 (b=1) follows individual x material (state swap flips C0 from XOR to XNOR!)
	testing.expect(t, rep.g4_mat_h1_b0.baseline_c0 == 4 && rep.g4_mat_h1_b0.baseline_c1 == 4, "G4 H1 baseline")
	testing.expect(t, rep.g4_mat_h1_b0.swap_state_c0_f0 == 4 && rep.g4_mat_h1_b0.swap_pos_c0_f1 == 4, "G4 H1 follows location x material, not cell state")
	testing.expect(t, rep.g4_mat_h1_b0.transp_k_c0_f0 == 4 && rep.g4_mat_h1_b0.transp_k_c1_f1 == 4, "G4 H1 transfers via sculpted K")
	testing.expect(t, rep.g4_mat_h1_b0.reset_k_c0_f0 < 4 || rep.g4_mat_h1_b0.reset_k_c1_f1 < 4, "G4 H1 reset K destroys specialization")
	testing.expect(t, rep.g4_ind_h2_b1.swap_state_c0_f1 == 4, "G4 H2 b=1 state swap swaps XOR <-> XNOR!")

	// SC2-G5: Regulatory algebra orbits
	testing.expect(t, rep.g5_ops[0].k2_mean_orb_x10 == 20 && rep.g5_ops[5].k3_max_orb == 6, "G5 regulatory orbit checks")

	// SC2-G6 & P3: All irreversible finite-streak strategies broken by adversarial repeat-before-rare; reversible & coverage survive!
	testing.expect(t, rep.p3_confirmed, "P3 irreversible finite-streak ceiling must be confirmed")
	testing.expect(t, rep.g6_cons[4].adv_rep_acc8 == 8 && rep.g6_cons[4].regime_flip_8 == 8, "Reversible confidence recovers from adversarial order & regime flip")
	testing.expect(t, rep.g6_cons[5].adv_rep_acc8 == 8 && rep.g6_cons[5].delayed_rare_8 == 8, "Coverage tracking immune to adversarial repeat order")

	// SC2-G7 & P4: Persistent volatile wave enables b=0 delay/coincidence/seq10 that disappear when flushed; running parity needs b=1!
	testing.expect(t, rep.p4_confirmed, "P4 volatile material memory must be confirmed")
	testing.expect(t, rep.g7_temp.delay_b0_pers == 15 && rep.g7_temp.delay_b0_flush < 10, "G7 delay persistent vs flushed")
	testing.expect(t, rep.g7_temp.coinc_b0_pers == 15 && rep.g7_temp.coinc_hit_flush == 0, "G7 coincidence persistent vs flushed")
	testing.expect(t, rep.g7_temp.rpar_b1_cell == 15 && rep.g7_temp.rpar_b0_pers < 15, "G7 running parity b=1 vs b=0 wall")
}

package pfa_wave1_tests

import "core:testing"
import pfa "../../shared"
import w1 ".."

@(test)
test_f1_preflight_and_hygiene :: proc(t: ^testing.T) {
	r1 := new(w1.F1_Report); defer free(r1)
	w1.run_f1_mnemogenesis(r1)
	testing.expect(t, r1.preflight_ok, "a001_k integer preflight trajectory check")
	testing.expect(t, r1.cfl_ok, "F1 strict CFL conservation failed")
	testing.expect(t, r1.silent_rest_ok, "F1 silent rest post-reset check failed")
	testing.expect(t, r1.neg_clamps == 0, "F1 negative flux clamp detected")
	testing.expect(t, r1.arms[6].med_gap12_pm > r1.arms[0].med_gap12_pm && r1.tiers.m1_gate == pfa.Disposition.PASS, "F1 A6 OPZO must outperform nonlearned controls cleanly")
}

@(test)
test_f2_mux0_and_cfl :: proc(t: ^testing.T) {
	r2 := new(w1.F2_Report); defer free(r2)
	w1.run_f2_polymorphia(r2)
	testing.expect(t, r2.cfl_ok && r2.neg_clamps == 0, "F2 CFL / zero neg clamps check")
	testing.expect(t, r2.mux0.reconcile_ok, "F2 frontier-a001 MUX0 witness reconciliation failed")
	testing.expect(t, r2.mux0.lin_exact_4x && r2.mux0.lin_gamma_zero && !r2.mux0.lin_rank_inv, "F2 linear exact rational impossibility check failed")
	testing.expect(t, r2.lattice_3x3.rows[4].learned_2in >= 12, "F2 3x3 OPZO should retain >=12/16")
}

@(test)
test_f3_unitarity_and_conservation :: proc(t: ^testing.T) {
	r3 := new(w1.F3_Report); defer free(r3)
	w1.run_f3_ghost_tomography(r3)
	testing.expect(t, r3.cfl_ok && r3.neg_clamps == 0, "F3 CFL / zero neg clamps check")
	testing.expect(t, r3.prob_cons_ok, "F3 Pythagorean unitary probability conservation violated")
	testing.expect(t, r3.silent_rest_ok, "F3 silent rest check failed")
	testing.expect(t, !r3.quantum_advantage_claimed, "F3 must never claim physical quantum advantage")
}

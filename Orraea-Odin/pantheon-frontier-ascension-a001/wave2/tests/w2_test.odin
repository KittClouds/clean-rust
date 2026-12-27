package pfa_wave2_tests

import "core:testing"
import pfa "../../shared"
import w2 ".."

@(test)
test_f4_chronographia_red_marker :: proc(t: ^testing.T) {
	r4 := new(w2.F4_Report); defer free(r4)
	w2.run_f4_chronographia(r4)
	testing.expect(t, r4.red_marker.axioms_ok, "Q8 group axioms failed")
	testing.expect(t, r4.red_marker.conj_blind_count == 8, "Conjugacy-only Wilson loop must honestly alias AB/BA across all 8 gauge choices")
	testing.expect(t, r4.red_marker.ref_1r_rescue_count == 8, "Co-transforming reference R_k must distinguish AB vs BA across all 8 gauges")
	testing.expect(t, r4.red_marker.ref_2r_full_rescue == 8, "2-axis reference must preserve all 8 Q8 elements")
	testing.expect(t, !r4.fib2_fault_tolerance_claimed, "Must not claim physical topological fault-tolerance")
	testing.expect(t, r4.overall_gate == pfa.Disposition.PASS, "F4 overall gate must pass")
}

@(test)
test_f5_palin_credit_reversible :: proc(t: ^testing.T) {
	r5 := new(w2.F5_Report); defer free(r5)
	w2.run_f5_palin_credit(r5)
	testing.expect(t, r5.m2_all_exact_1000, "Reversible inverse reconstruction must be bit-exact 1000pm")
	testing.expect(t, r5.m3_zero_credit_mismatch, "Counterfactual credit must match full tape reference with 0 mismatches")
	testing.expect(t, r5.min_byte_ratio_x100_ge256 >= 400, "Must achieve >=4x peak byte reduction at T>=256")
	testing.expect(t, r5.m6_irrev_fails, "Irreversible counterexample must honestly fail exact reconstruction")
}

@(test)
test_f6_and_f7_integrity :: proc(t: ^testing.T) {
	r6 := new(w2.F6_Report); defer free(r6)
	r7 := new(w2.F7_Report); defer free(r7)
	w2.run_f6_metamorphosis(r6)
	w2.run_f7_diacrisis(r7)
	testing.expect(t, r6.transport_gate == pfa.Disposition.PASS, "F6 Warper commuting transport gate must pass")
	testing.expect(t, r6.tamper_safe_ok, "F6 tampered rollback log must fail closed")
	testing.expect(t, r6.overall_gate == pfa.Disposition.PASS, "F6 overall gate must pass")
	testing.expect(t, r7.d4_decoders[4].null_pair_diff == 0, "F7 T8==T9 disconnected cavity nullspace must hold")
	testing.expect(t, r7.overall_gate == pfa.Disposition.PASS, "F7 Diacrisis overall gate must pass")
}

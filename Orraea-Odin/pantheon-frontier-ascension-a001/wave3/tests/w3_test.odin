package pfa_wave3_tests

import "core:testing"
import pfa "../../shared"
import w3 ".."

@(test)
test_f8_economia_gates :: proc(t: ^testing.T) {
	r8 := new(w3.F8_Report); defer free(r8)
	w3.run_f8_economia(r8)
	for i in 0 ..< 5 {
		testing.expect(t, r8.attr_games[i].perm_mismatch == 0, "Shapley 5040 perm mismatch must be 0")
	}
	testing.expect(t, r8.attr_games[3].causal_eff_p1_pm < 0, "Forked freeloader must have negative causal net value")
	testing.expect(t, r8.shapley_gate == pfa.Disposition.PASS, "Shapley gate must pass")
	testing.expect(t, r8.warper_gate == pfa.Disposition.PASS, "Warper gate must pass")
	testing.expect(t, r8.overall_gate == pfa.Disposition.PASS, "F8 overall gate must pass")
}

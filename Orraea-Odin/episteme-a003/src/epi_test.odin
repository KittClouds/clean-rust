package episteme_a003

import "core:testing"

@(test)
test_episteme_a003_full_and_ntile :: proc(t: ^testing.T) {
	suite := run_episteme_suite()
	testing.expect(t, suite.n_configs == 7, "7 N-tile configurations tested")
	testing.expect(t, suite.empty_court_proven, "Jester's Empty Court prevents false-law lock-in on all-wrong world")
	testing.expect(t, suite.mx_y_c_stratified, "Full 6-var Mx^y=c separates same-jurisdiction conflict from disjoint stratification")
	testing.expect(t, suite.zero_priv_credit_ok, "Privileged-free CREDIT repair & empirical world verify succeed")
	testing.expect(t, suite.multi_cbwa_gain_ok, "Distributed N-CBWA placement across Percept, Court & Credit operates live")
	testing.expect(t, suite.full_beats_baseline, "Full 15-tile distributed EPISTEME beats baseline cleanly")
}

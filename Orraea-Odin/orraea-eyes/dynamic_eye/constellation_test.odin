package dynamic_eye

import "core:testing"

@(test)
test_constellation_detects_three_way_complementarity :: proc(t: ^testing.T) {
	problem := Constellation_Problem{lane_payoff = [3][3]f64{
		{0.85,0.85,0.00},
		{0.00,0.85,0.85},
		{0.85,0.00,0.85},
	}}
	full, deltas := constellation_leave_one_out(problem)
	testing.expect(t, full.valid, "three-lane max-min program has a feasible solution")
	testing.expect(t, abs(full.gamma-(0.85*2.0/3.0)) < 1.0e-9, "equal mixture reaches the cyclic three-way target")
	for weight in full.weights {
		testing.expect(t, abs(weight-1.0/3.0) < 1.0e-8, "symmetric optimum assigns equal lane weights")
	}
	for delta in deltas {
		testing.expect(t, delta > 0.14 && delta < 0.15, "each lane has positive leave-one-out contribution")
	}
}

@(test)
test_constellation_redundant_clone_has_zero_marginal_delta :: proc(t: ^testing.T) {
	problem := Constellation_Problem{lane_payoff = [3][3]f64{
		{0.85,0.85,0.00},
		{0.85,0.85,0.00},
		{0.00,0.85,0.85},
	}}
	full, deltas := constellation_leave_one_out(problem)
	without_clone := constellation_solve(problem, 0b101)
	testing.expect(t, full.valid && without_clone.valid, "clone and reduced problems are feasible")
	testing.expect(t, abs(full.gamma-without_clone.gamma) < 1.0e-10, "removing duplicate strategy does not change value")
	testing.expect(t, deltas[1] < 1.0e-10, "redundant clone has zero marginal contribution")
}

@(test)
test_two_lane_simplex_and_invalid_inputs :: proc(t: ^testing.T) {
	problem := Constellation_Problem{lane_payoff = [3][3]f64{
		{1.0,0.0,0.5},
		{0.0,1.0,0.5},
		{0.2,0.2,0.2},
	}}
	result := constellation_solve(problem, 0b011)
	testing.expect(t, result.valid, "two-lane line search is feasible")
	testing.expect(t, abs(result.gamma-0.5) < 1.0e-9, "two complementary lanes balance the first two outcomes")
	invalid := constellation_solve(problem, 0)
	testing.expect(t, !invalid.valid, "empty active lane set is rejected")
}

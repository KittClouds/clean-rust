package mnemosyne_bc01

import "core:testing"

A003_A009_FIXTURE_1K :: "experiments/mnemosyne-bc01/attempts/a009/formal-run-02/cold-H/layout-1024B/cold_H.bin"

@(private)
q40_contains_rat :: proc(interval: Prob_Interval, exact: Rat128) -> bool {
	lo := u128(interval.lo)*exact.den
	actual := exact.num*u128(Q40_ONE)
	hi := u128(interval.hi)*exact.den
	return lo <= actual && actual <= hi
}

@(test)
test_a003_rat128_coupled_history_retraction_and_overflow :: proc(t: ^testing.T) {
	first_posterior, first_prediction, first_status := latent_history_probe(1, 0)
	second_posterior, second_prediction, second_status := latent_history_probe(0, 1)
	_, retracted_prediction, retracted_status := latent_history_probe(0, -1)
	testing.expect(t, first_status == .Ok && rat_equal(first_posterior, Rat128{5, 14}), "success-then-failure yields exact 5/14 coupled posterior")
	testing.expect(t, second_status == .Ok && rat_equal(second_posterior, Rat128{9, 14}), "failure-then-success yields exact 9/14 coupled posterior")
	testing.expect(t, rat_equal(first_prediction, Rat128{13, 28}) && rat_equal(second_prediction, Rat128{15, 28}), "order-sensitive continuation forecasts match exact a009 values")
	testing.expect(t, retracted_status == .Ok && rat_equal(retracted_prediction, Rat128{15, 32}), "selective suffix replay after retraction matches exact 15/32")
	before, _ := rat_cmp(second_prediction, Rat128{1, 2})
	after, _ := rat_cmp(retracted_prediction, Rat128{1, 2})
	testing.expect(t, before > 0 && after < 0, "retraction flips viability at one half")
	_, overflow := rat_mul(Rat128{max(u128), 1}, Rat128{2, 1})
	testing.expect(t, overflow == .Rational_Overflow, "Rat128 overflow is reported instead of wrapping")
}

@(test)
test_a003_q40_updates_outward_enclose_exact_ratios :: proc(t: ^testing.T) {
	p := Q40_ONE_HALF
	status: Prob_Status
	p, status = q40_bayes_z1(p, 0)
	testing.expect(t, status == .Ok && q40_contains_rat(p, Rat128{1, 4}), "Q40 failure update encloses exact one-quarter posterior")
	p, status = q40_transition_z1(p)
	testing.expect(t, status == .Ok && q40_contains_rat(p, Rat128{3, 8}), "Q40 Markov update encloses exact three-eighths posterior")
	p, status = q40_bayes_z1(p, 1)
	testing.expect(t, status == .Ok && q40_contains_rat(p, Rat128{9, 14}), "Q40 success update encloses exact nine-fourteenths posterior")
	prediction, prediction_status := q40_predictive_success(p)
	testing.expect(t, prediction_status == .Ok && q40_contains_rat(prediction, Rat128{15, 28}), "Q40 predictive interval encloses exact fifteen-twenty-eighths probability")
}

@(test)
test_a003_q40_stream_reconstitutes_from_positional_cold_h :: proc(t: ^testing.T) {
	result := q40_cold_h_stream_probe(A003_A009_FIXTURE_1K, 16, 512)
	testing.expect(t, result.status == .Ok, "Q40 stream replay consumes the frozen a009 cold-H fixture")
	testing.expect(t, result.observations == 1000 && result.retractions == 50, "Q40 stream sees all observations and retractions")
	testing.expect(t, result.ambiguous_reconstitutions > 0 && result.retraction_reconstitutions == 50, "ambiguous decisions and every retraction reconstitute from cold H")
	testing.expect(t, result.warm_query_allocations == 0, "Q40 selective replay allocates nothing on warm query paths")
}

@(test)
test_a003_survival_and_tick_valid_cost_quotients :: proc(t: ^testing.T) {
	result := run_quotient_gate()
	testing.expect(t, result.status == .Ok, "survival and directed-cost quotient gate passes")
	testing.expect(t, result.full_states == 486 && result.z_conditioned_quotient_states == 324, "coupled survival quotient has 486 to 324 state reduction")
	testing.expect(t, result.concrete_transition_checks == 1674 && result.z_conditioned_lumpable, "Z-stratified quotient transition checks are exact")
	testing.expect(t, result.z_blind_counterexample_found, "Z-blind quotient retains the expected coupling counterexample")
	testing.expect(t, result.coupled_survival_parity && result.plain_survival_parity, "receding-horizon viability fixed points match their quotients")
	testing.expect(t, result.symmetric_quotient_states == 162 && result.symmetric_tick0_checks == 39366 && result.symmetric_tick2_checks == 39366, "symmetric tick-valid metric quotient preserves directed distances")
	testing.expect(t, result.coarse_tick0_concrete_distance == 5 && result.coarse_tick0_quotient_distance == 14, "asymmetric tick-zero coarse quotient exposes its expected counterexample")
	testing.expect(t, result.coarse_tick2_concrete_distance == 6 && result.coarse_tick2_quotient_distance == METRIC_INF, "asymmetric tick-two coarse quotient exposes unreachable mismatch")
	testing.expect(t, result.refined_quotient_states == 243 && result.refined_tick0_checks == 59049 && result.refined_tick2_checks == 59049, "asymmetric cost refinement reaches singleton exact quotients")
	testing.expect(t, result.tick_stale_refused, "expired cost quotient stamps fail closed")
}

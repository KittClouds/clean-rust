package main

import "core:fmt"
import "core:os"
import mnemosyne "../src"

A003_A009_FIXTURE_1K :: "experiments/mnemosyne-bc01/attempts/a009/formal-run-02/cold-H/layout-1024B/cold_H.bin"

main :: proc() {
	continuation := mnemosyne.run_continuation_gate(A003_A009_FIXTURE_1K)
	quotients := mnemosyne.run_quotient_gate()
	if continuation.status != .Ok || quotients.status != .Ok do os.exit(1)
	if continuation.q40.status != .Ok || continuation.q40.warm_query_allocations != 0 do os.exit(2)
	fmt.println("schema=mnemosyne-bc01-a003-functional-v1")
	fmt.println("status=PASS")
	fmt.printf("posterior_success_failure=%d/%d\n", continuation.posterior_success_failure_z1.num, continuation.posterior_success_failure_z1.den)
	fmt.printf("posterior_failure_success=%d/%d\n", continuation.posterior_failure_success_z1.num, continuation.posterior_failure_success_z1.den)
	fmt.printf("prediction_success_failure=%d/%d\n", continuation.prediction_success_failure.num, continuation.prediction_success_failure.den)
	fmt.printf("prediction_failure_success=%d/%d\n", continuation.prediction_failure_success.num, continuation.prediction_failure_success.den)
	fmt.printf("prediction_after_retraction=%d/%d\n", continuation.prediction_after_retraction.num, continuation.prediction_after_retraction.den)
	fmt.printf("viability_flipped=%v\n", continuation.viability_flipped)
	fmt.printf("rat128_overflow_status=%v\n", continuation.overflow_status)
	fmt.printf("q40_observations=%d\n", continuation.q40.observations)
	fmt.printf("q40_retractions=%d\n", continuation.q40.retractions)
	fmt.printf("q40_ambiguous_reconstitutions=%d\n", continuation.q40.ambiguous_reconstitutions)
	fmt.printf("q40_retraction_reconstitutions=%d\n", continuation.q40.retraction_reconstitutions)
	fmt.printf("q40_posterior_z1_lo=%d\n", continuation.q40.final_posterior_z1.lo)
	fmt.printf("q40_posterior_z1_hi=%d\n", continuation.q40.final_posterior_z1.hi)
	fmt.printf("q40_predictive_lo=%d\n", continuation.q40.final_predictive_success.lo)
	fmt.printf("q40_predictive_hi=%d\n", continuation.q40.final_predictive_success.hi)
	fmt.printf("q40_warm_query_allocations=%d\n", continuation.q40.warm_query_allocations)
	fmt.printf("coupled_full_states=%d\n", quotients.full_states)
	fmt.printf("coupled_z_conditioned_states=%d\n", quotients.z_conditioned_quotient_states)
	fmt.printf("coupled_transition_checks=%d\n", quotients.concrete_transition_checks)
	fmt.printf("coupled_z_conditioned_lumpable=%v\n", quotients.z_conditioned_lumpable)
	fmt.printf("coupled_z_blind_counterexample=%v\n", quotients.z_blind_counterexample_found)
	fmt.printf("coupled_viability_parity=%v\n", quotients.coupled_survival_parity)
	fmt.printf("coupled_viability_live_states=%d\n", quotients.coupled_viability_live_states)
	fmt.printf("coupled_viability_fixedpoint_rounds=%d\n", quotients.coupled_viability_fixedpoint_rounds)
	fmt.printf("plain_viability_parity=%v\n", quotients.plain_survival_parity)
	fmt.printf("symmetric_quotient_states=%d\n", quotients.symmetric_quotient_states)
	fmt.printf("symmetric_tick0_checks=%d\n", quotients.symmetric_tick0_checks)
	fmt.printf("symmetric_tick2_checks=%d\n", quotients.symmetric_tick2_checks)
	fmt.printf("asymmetric_tick0_concrete=%d\n", quotients.coarse_tick0_concrete_distance)
	fmt.printf("asymmetric_tick0_quotient=%d\n", quotients.coarse_tick0_quotient_distance)
	fmt.printf("asymmetric_tick2_concrete=%d\n", quotients.coarse_tick2_concrete_distance)
	fmt.printf("asymmetric_tick2_quotient=%d\n", quotients.coarse_tick2_quotient_distance)
	fmt.printf("refined_quotient_states=%d\n", quotients.refined_quotient_states)
	fmt.printf("refined_tick0_checks=%d\n", quotients.refined_tick0_checks)
	fmt.printf("refined_tick2_checks=%d\n", quotients.refined_tick2_checks)
	fmt.printf("cost_tick_stale_refused=%v\n", quotients.tick_stale_refused)
}

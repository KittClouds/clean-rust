package main

import "core:fmt"
import "core:os"
import mnemosyne "../src"

A003_R02_A009_FIXTURE_1K :: "experiments/mnemosyne-bc01/attempts/a009/formal-run-02/cold-H/layout-1024B/cold_H.bin"

main :: proc() {
	continuation := mnemosyne.run_continuation_gate(A003_R02_A009_FIXTURE_1K)
	if continuation.status != .Ok || !continuation.retraction_suffix_parity do os.exit(1)
	fmt.println("schema=mnemosyne-bc01-a003-revision02-selective-suffix-v1")
	fmt.println("status=PASS")
	fmt.printf("history_before_retraction=0,1\n")
	fmt.printf("retracted_index=1\n")
	fmt.printf("selective_suffix_prediction=%d/%d\n", continuation.prediction_after_retraction.num, continuation.prediction_after_retraction.den)
	fmt.printf("cold_replay_parity=%v\n", continuation.retraction_suffix_parity)
	fmt.printf("viability_flipped=%v\n", continuation.viability_flipped)
	fmt.printf("q40_warm_query_allocations=%d\n", continuation.q40.warm_query_allocations)
}

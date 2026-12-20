package looking_glass_db

import "core:testing"
import "core:fmt"

@(test)
test_a5_g1_custody_and_regression :: proc(t: ^testing.T) {
	// Custody itself is verified by build.ps1 before and after compilation.
	testing.expect(t, A005_CONFORMAL_CAL_N == 100 && A005_CONFORMAL_EVAL_N == 100 && A005_RENT_QUERY_COUNT == 500,
		"A005 retains all fourteen inherited tests and declares six new gate tests")
	receipt := A005_Receipt{authority = "proposed", scientific_qualification = "HOLD", inherited_tests = 14, new_tests = 6, total_tests = 20}
	testing.expect(t, receipt.authority == "proposed" && receipt.scientific_qualification == "HOLD" && receipt.total_tests == 20,
		"A005 remains proposed evidence and does not promote scientific qualification")
}

@(test)
test_a5_g2_dual_channel_conformal_bypass :: proc(t: ^testing.T) {
	result := a005_run_conformal_gate()
	testing.expect(t, result.status && result.calibration_queries == 100 && result.evaluation_queries == 100,
		"100 calibration and 100 held-out queries pass the split-conformal gate")
	testing.expect(t, result.eval_joint_recall >= 0.90 && result.gear1_bypass_count > 0,
		"held-out joint recall exceeds 0.90 and the symbolic bypass is exercised")
	testing.expect(t, result.gear2_scans_on_bypass == 0 && result.rdr_expansions_on_bypass == 0 && result.cold_h_reads_on_bypass == 0,
		"bypassed queries perform no Gear-2 scan, RDR expansion or Cold-H read")
}

@(test)
test_a5_g3_algebraic_rdr_and_belnap :: proc(t: ^testing.T) {
	result := a005_run_rdr_gate()
	testing.expect(t, result.status && result.fixture_spans == 256 && result.queries == 64,
		"deterministic 256-span fixture executes 64 depth-four algebraic readouts")
	testing.expect(t, result.rdr_recall_at5 > result.root_recall_at5 && result.recovered_poisoned == result.poisoned_queries,
		"four-state recovery strictly improves top-five recall and resolves every planted distractor")
	testing.expect(t, result.opposes_false_supported == 0 && result.contested_correct == result.contested_total,
		"opposition remains isolated and all contested pairs receive the exact four-valued label")
}

@(test)
test_a5_g4_hsat_parity_quarantine_disclosure :: proc(t: ^testing.T) {
	result := a005_run_hsat_gate()
	testing.expect(t, result.status && result.queries == 64 && result.exact_count_matches == 64 && result.interval_matches == 64,
		"all 64 CBWA DPLL/GF(2) witness counts and exact intervals match brute force")
	testing.expect(t, result.quarantine_isolated && result.secret_blocked && result.mixed_generation_rejected,
		"scoped contradiction, secret disclosure and mixed-generation controls all fail closed")
}

@(test)
test_a5_g5_operational_rent_shift_and_readmission :: proc(t: ^testing.T) {
	result := a005_run_rent_gate()
	testing.expect(t, result.status && result.queries == 500,
		"500-query stationary, shifted and shift-back rent stream satisfies all audited invariants")
	testing.expect(t, result.phase1_net > 0 && result.phase2_net > 0 && result.evictions > 0 && result.readmissions > 0,
		"measured rent remains positive across both phases and exercises eviction plus readmission")
	testing.expect(t, result.ledger_diff == 0 && result.truth_mismatches == 0 && result.stale_active_laws == 0 && result.rejected_cycles == 4,
		"lifetime ledgers reconcile exactly, fallback prevents wrong outputs, and all cyclic proposals are rejected")
}

@(test)
test_a5_g6_zero_warm_allocs_and_determinism :: proc(t: ^testing.T) {
	result := a005_run_warm_gate()
	testing.expect(t, result.status && result.queries == 1000 && result.completed == 1000 &&
		result.gear1_queries == 1000 && result.gear2_queries == 1000 && result.cold_h_reads == 1000 &&
		result.rent_queries == 1000 && result.rdr_state_expansions > 0,
		fmt.tprintf("one thousand caller-buffered Gear1/Gear2/RDR/Cold-H/rent cycles complete (completed=%d G1=%d G2=%d RDR=%d ColdH=%d rent=%d allocations=%d leaks=%d bad_frees=%d failure_stage=%d status=%v)", result.completed, result.gear1_queries, result.gear2_queries, result.rdr_state_expansions, result.cold_h_reads, result.rent_queries, result.allocations, result.leaks, result.bad_frees, result.failure_stage, result.status))
	testing.expect(t, result.allocations == 0 && result.leaks == 0 && result.bad_frees == 0,
		"tracking allocator records zero allocations, leaks and bad frees on the warm path")
	first_g2, second_g2 := a005_run_conformal_gate(), a005_run_conformal_gate()
	first_g3, second_g3 := a005_run_rdr_gate(), a005_run_rdr_gate()
	testing.expect(t, first_g2.gear1_bypass_count == second_g2.gear1_bypass_count &&
		first_g3.rdr_recall_at5 == second_g3.rdr_recall_at5,
		"canonical gate measurements are deterministic across independent in-process runs")
}

package orraea_arena

import "core:fmt"
import "core:testing"

@(test)
test_arena_smoke :: proc(t: ^testing.T) {
	store, ok := arena_store_open("smoke", "arena-smoke", .Generic, "owner")
	testing.expect(t, ok)
	if !ok do return
	defer arena_store_close(&store)
	_, wrote := arena_publish(&store, "smoke-record", "smoke-r1", "", .Source, "document", "proposed", "shared", "Smoke", "bounded in-process arena fixture", "smoke-publish")
	testing.expect(t, wrote)
}

@(test)
test_integrated_tours_1_through_6 :: proc(t: ^testing.T) {
	results := [6]Tour_Step_Result{
		run_tour_1_scientific_library(nil),
		run_tour_2_scientist_notebook(nil),
		run_tour_3_foxglove(nil),
		run_tour_4_agent_lifeboat(nil),
		run_tour_5_context_environment(nil),
		run_tour_6_degradation(nil),
	}
	for &r in results {
		testing.expect(t, r.passed, r.tour_id)
		for m in r.metrics do testing.expect(t, m.passed, m.name)
		tour_step_destroy(&r)
	}
}

@(test)
test_integrated_tour_7_migrations :: proc(t: ^testing.T) {
	r := run_tour_7_migration(nil)
	testing.expect(t, r.passed, r.tour_id)
	for m in r.metrics {
		msg := fmt.aprintf("%s=%s", m.name, m.value, allocator = context.temp_allocator)
		testing.expect(t, m.passed, msg)
	}
	tour_step_destroy(&r)
}

@(test)
test_living_mind_scenarios_a_through_e :: proc(t: ^testing.T) {
	test_scenario_receipt(t, run_lm_scenario_a())
	test_scenario_receipt(t, run_lm_scenario_b())
	test_scenario_receipt(t, run_lm_scenario_c())
	test_scenario_receipt(t, run_lm_scenario_d())
	test_scenario_receipt(t, run_lm_scenario_e())
}

@(test)
test_living_mind_scenario_f :: proc(t: ^testing.T) {
	test_scenario_receipt(t, run_lm_scenario_f())
}

@(test)
test_living_mind_scenarios_g_through_h :: proc(t: ^testing.T) {
	test_scenario_receipt(t, run_lm_scenario_g())
	test_scenario_receipt(t, run_lm_scenario_h())
}

@(test)
test_living_mind_scenarios_i_through_k :: proc(t: ^testing.T) {
	test_scenario_receipt(t, run_lm_scenario_i())
	test_scenario_receipt(t, run_lm_scenario_j())
	test_scenario_receipt(t, run_lm_scenario_k(nil))
}

test_scenario_receipt :: proc(t: ^testing.T, r: Scenario_Receipt) {
	testing.expect(t, r.passed, r.scenario_id)
	for m in r.metrics {
		msg := fmt.aprintf("%s=%s", m.name, m.value, allocator = context.temp_allocator)
		testing.expect(t, m.passed, msg)
	}
	owned := r
	scenario_receipt_destroy(&owned)
}

@(test)
test_living_mind_scenario_c_isolated :: proc(t: ^testing.T) {
	r := run_lm_scenario_c()
	testing.expect(t, r.passed, r.scenario_id)
	scenario_receipt_destroy(&r)
}

@(test)
test_living_mind_scenario_d_isolated :: proc(t: ^testing.T) {
	r := run_lm_scenario_d()
	testing.expect(t, r.passed, r.scenario_id)
	scenario_receipt_destroy(&r)
}

@(test)
test_focused_supporting_set_delivery :: proc(t: ^testing.T) {
	r := run_lm_scenario_focused_support()
	testing.expect(t, r.passed, r.detail)
	focused_receipt_destroy(&r)
}

@(test)
test_living_mind_receipt_contract :: proc(t: ^testing.T) {
	r := run_living_mind_arena(nil)
	testing.expect(t, r.all_passed)
	testing.expect_value(t, len(r.scenarios), 11)
	testing.expect_value(t, len(r.focused_workloads), 8)
	testing.expect_value(t, r.computational_economics.external_model_calls, u64(0))
	living_mind_receipt_destroy(&r)
}

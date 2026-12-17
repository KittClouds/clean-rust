package orraea_arena

import "core:time"
import "core:strings"

INTEGRATED_TOURS_CONTRACT :: "orraea.arena.integrated_tours/v2"
LIVING_MIND_ARENA_CONTRACT :: "orraea.living-mind.arena-receipt/v1"

Tour_Metric :: struct {
	name:   string,
	value:  string,
	passed: bool,
}

Tour_Step_Result :: struct {
	tour_id:    string,
	passed:     bool,
	elapsed_ms: f64,
	summary:    string,
	metrics:    []Tour_Metric,
}

Integrated_Tours_Receipt :: struct {
	contract:           string,
	all_passed:         bool,
	total_elapsed_ms:   f64,
	plug_ep:            string,
	plug_passport_json: string,
	plug_space_id:      string,
	joining_job_json:   string,
	tours:              []Tour_Step_Result,
}

Scenario_Receipt :: struct {
	scenario_id: string,
	name:        string,
	passed:      bool,
	elapsed_us:  u64,
	summary:     string,
	metrics:     []Tour_Metric,
}

Focused_Workload_Receipt :: struct {
	workload_id: string,
	passed:      bool,
	elapsed_us:  u64,
	detail:      string,
	metrics:     []Tour_Metric,
}

Computational_Economics_Summary :: struct {
	consolidation_new_us:       u64,
	consolidation_duplicate_us: u64,
	closure_revalidation_us:    u64,
	closure_dirty_nodes:        u64,
	full_recompute_oracle_us:   u64,
	oracle_agreement_rate:      f64,
	view_initial_build_us:      u64,
	view_staleness_check_us:    u64,
	view_refresh_us:            u64,
	capability_fresh_exec_us:   u64,
	capability_reused_exec_us:  u64,
	maintenance_tick_us:        u64,
	lifeboat_recruit_us:        u64,
	sqlite_file_bytes:          u64,
	bc0_bytes:                  u64,
	external_model_calls:       u64,
}

Living_Mind_Arena_Receipt :: struct {
	contract:                string,
	all_passed:              bool,
	total_elapsed_ms:        f64,
	scenarios:               []Scenario_Receipt,
	focused_workloads:       []Focused_Workload_Receipt,
	computational_economics:  Computational_Economics_Summary,
}

Tour_Run_State :: struct {
	started:   time.Tick,
	passed:    bool,
	metrics:   [dynamic]Tour_Metric,
	summary:   string,
}

tour_state_init :: proc(summary: string) -> Tour_Run_State {
	return Tour_Run_State{started = time.tick_now(), passed = true, summary = strings.clone(summary, context.allocator)}
}

tour_check :: proc(s: ^Tour_Run_State, ok: bool, name: string, value: string = "") {
	if s == nil do return
	if !ok do s.passed = false
	append(&s.metrics, Tour_Metric{
		name = strings.clone(name, context.allocator),
		value = strings.clone(value, context.allocator),
		passed = ok,
	})
}

tour_state_destroy :: proc(s: ^Tour_Run_State) {
	if s == nil do return
	for &m in s.metrics {
		delete(m.name)
		delete(m.value)
	}
	delete(s.metrics)
	delete(s.summary)
	s^ = {}
}

tour_step_destroy :: proc(r: ^Tour_Step_Result) {
	if r == nil do return
	delete(r.summary)
	for &m in r.metrics {
		delete(m.name)
		delete(m.value)
	}
	delete(r.metrics)
	r^ = {}
}

integrated_tours_receipt_destroy :: proc(r: ^Integrated_Tours_Receipt) {
	if r == nil do return
	for &t in r.tours do tour_step_destroy(&t)
	delete(r.tours)
	r^ = {}
}

living_mind_receipt_destroy :: proc(r: ^Living_Mind_Arena_Receipt) {
	if r == nil do return
	for &s in r.scenarios do scenario_receipt_destroy(&s)
	for &w in r.focused_workloads do focused_receipt_destroy(&w)
	delete(r.scenarios)
	delete(r.focused_workloads)
	r^ = {}
}

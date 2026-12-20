package orraea_arena

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import om "../../orraea-memory/src"

json_text :: proc(s: string) -> json.Value {
	return json.String(strings.clone(s, context.allocator))
}

json_set :: proc(obj: ^json.Object, key: string, value: json.Value) {
	obj[strings.clone(key, context.allocator)] = value
}

metric_json_value :: proc(m: Tour_Metric) -> json.Value {
	if len(m.value) == 0 do return json.Boolean(m.passed)
	if m.value == "true" do return json.Boolean(true)
	if m.value == "false" do return json.Boolean(false)
	if n, ok := strconv.parse_i64_of_base(m.value, 10); ok do return json.Integer(n)
	if f, ok := strconv.parse_f64(m.value); ok do return json.Float(f)
	return json_text(m.value)
}

metrics_json :: proc(metrics: []Tour_Metric) -> json.Value {
	obj := make(json.Object, len(metrics), context.allocator)
	for m in metrics do json_set(&obj, m.name, metric_json_value(m))
	return obj
}

tour_json :: proc(r: Tour_Step_Result) -> json.Value {
	obj := make(json.Object, 5, context.allocator)
	json_set(&obj, "tour_id", json_text(r.tour_id))
	json_set(&obj, "passed", json.Boolean(r.passed))
	json_set(&obj, "elapsed_ms", json.Float(r.elapsed_ms))
	json_set(&obj, "summary", json_text(r.summary))
	json_set(&obj, "metrics", metrics_json(r.metrics))
	return obj
}

scenario_json :: proc(r: Scenario_Receipt) -> json.Value {
	obj := make(json.Object, 6, context.allocator)
	json_set(&obj, "scenario_id", json_text(r.scenario_id))
	json_set(&obj, "name", json_text(r.name))
	json_set(&obj, "passed", json.Boolean(r.passed))
	json_set(&obj, "elapsed_us", json.Integer(i64(r.elapsed_us)))
	json_set(&obj, "summary", json_text(r.summary))
	json_set(&obj, "metrics", metrics_json(r.metrics))
	return obj
}

workload_json :: proc(r: Focused_Workload_Receipt) -> json.Value {
	obj := make(json.Object, 5, context.allocator)
	json_set(&obj, "workload_id", json_text(r.workload_id))
	json_set(&obj, "passed", json.Boolean(r.passed))
	json_set(&obj, "elapsed_us", json.Integer(i64(r.elapsed_us)))
	json_set(&obj, "detail", json_text(r.detail))
	json_set(&obj, "metrics", metrics_json(r.metrics))
	return obj
}

integrated_tours_json :: proc(r: Integrated_Tours_Receipt) -> json.Value {
	obj := make(json.Object, 8, context.allocator)
	tours := make(json.Array, 0, len(r.tours), context.allocator)
	for t in r.tours do append(&tours, tour_json(t))
	json_set(&obj, "contract", json_text(r.contract))
	json_set(&obj, "all_passed", json.Boolean(r.all_passed))
	json_set(&obj, "total_elapsed_ms", json.Float(r.total_elapsed_ms))
	json_set(&obj, "plug_ep", json_text(r.plug_ep))
	json_set(&obj, "plug_passport", json.Null(nil))
	json_set(&obj, "plug_space_id", json.Null(nil))
	json_set(&obj, "joining_job_self_test", json.Null(nil))
	json_set(&obj, "tours", tours)
	return obj
}

living_mind_json :: proc(r: Living_Mind_Arena_Receipt) -> json.Value {
	obj := make(json.Object, 6, context.allocator)
	scenarios := make(json.Array, 0, len(r.scenarios), context.allocator)
	workloads := make(json.Array, 0, len(r.focused_workloads), context.allocator)
	for s in r.scenarios do append(&scenarios, scenario_json(s))
	for w in r.focused_workloads do append(&workloads, workload_json(w))
	e := r.computational_economics
	econ := make(json.Object, 16, context.allocator)
	json_set(&econ, "consolidation_new_us", json.Integer(i64(e.consolidation_new_us)))
	json_set(&econ, "consolidation_duplicate_us", json.Integer(i64(e.consolidation_duplicate_us)))
	json_set(&econ, "closure_revalidation_us", json.Integer(i64(e.closure_revalidation_us)))
	json_set(&econ, "closure_dirty_nodes", json.Integer(i64(e.closure_dirty_nodes)))
	json_set(&econ, "full_recompute_oracle_us", json.Integer(i64(e.full_recompute_oracle_us)))
	json_set(&econ, "oracle_agreement_rate", json.Float(e.oracle_agreement_rate))
	json_set(&econ, "view_initial_build_us", json.Integer(i64(e.view_initial_build_us)))
	json_set(&econ, "view_staleness_check_us", json.Integer(i64(e.view_staleness_check_us)))
	json_set(&econ, "view_refresh_us", json.Integer(i64(e.view_refresh_us)))
	json_set(&econ, "capability_fresh_exec_us", json.Integer(i64(e.capability_fresh_exec_us)))
	json_set(&econ, "capability_reused_exec_us", json.Integer(i64(e.capability_reused_exec_us)))
	json_set(&econ, "maintenance_tick_us", json.Integer(i64(e.maintenance_tick_us)))
	json_set(&econ, "lifeboat_recruit_us", json.Integer(i64(e.lifeboat_recruit_us)))
	json_set(&econ, "sqlite_file_bytes", json.Integer(i64(e.sqlite_file_bytes)))
	json_set(&econ, "bc0_bytes", json.Integer(i64(e.bc0_bytes)))
	json_set(&econ, "external_model_calls", json.Integer(i64(e.external_model_calls)))
	json_set(&obj, "contract", json_text(r.contract))
	json_set(&obj, "all_passed", json.Boolean(r.all_passed))
	json_set(&obj, "total_elapsed_ms", json.Float(r.total_elapsed_ms))
	json_set(&obj, "scenarios", scenarios)
	json_set(&obj, "focused_workloads", workloads)
	json_set(&obj, "computational_economics", econ)
	return obj
}

write_receipt_json :: proc(path: string, value: json.Value) -> bool {
	defer json.destroy_value(value, context.allocator)
	data, marshal_err := json.unparse(value, json.Marshal_Options{spec = .JSON, pretty = true, sort_maps_by_key = true}, context.allocator)
	if marshal_err != nil do return false
	defer delete(data)
	if os.make_directory_all("C:\\orraea-arena-target") != nil do return false
	if os.write_entire_file(path, data) != nil do return false
	digest := om.sha256_hex(transmute([]u8)data, context.allocator)
	defer delete(digest)
	sidecar_path := fmt.aprintf("%s.sha256", path, allocator = context.allocator)
	defer delete(sidecar_path)
	sidecar := fmt.aprintf("%s  %s\n", digest, path, allocator = context.allocator)
	defer delete(sidecar)
	return os.write_entire_file(sidecar_path, sidecar) == nil
}

integrated_tours_receipt_write :: proc(path: string, r: Integrated_Tours_Receipt) -> bool {
	return write_receipt_json(path, integrated_tours_json(r))
}

living_mind_receipt_write :: proc(path: string, r: Living_Mind_Arena_Receipt) -> bool {
	return write_receipt_json(path, living_mind_json(r))
}

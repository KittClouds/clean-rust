package main

import "core:encoding/json"
import "core:fmt"
import "core:os"
import lg "../src"

// Dedicated Path A CLI for looking-glass-db-a008 (leaves cli-a008/main.odin untouched).
// Emits deterministic JSON receipt (NO timings!) on stdout, and optional timings
// to --timing-out <path> so two receipt runs are byte-identical!

Deterministic_Arm :: struct {
	name:                        string,
	queries_ok:                  u32,
	judged_total:                u32,
	dense_hits_at10:             u32,
	active_graph_hits_at10:      u32,
	matched_root_hits_at10:      u32,
	matched_rdr_hits_at10:       u32,
	full_pipeline_rdr_hits_at10: u32,
	gold_in_union:               u32,
	exactness_mismatches:        u32,
	mean_items_considered:       f64,
	mean_groups_skipped:         f64,
	mean_bridge_count:           f64,
	mean_hub_degree_traversed:   f64,
	abstention_probes:           u32,
	abstention_max_support:      f64,
	abstention_unknown_count:    u32,
}

Deterministic_Receipt :: struct {
	schema:                 string,
	campaign:               string,
	attempt:                string,
	authority:              string,
	scientific_qualification: string,
	status:                 bool,
	failure_stage:          u32,
	device:                 string,
	spans:                  u32,
	graph_nodes:            u32,
	entity_nodes:           u32,
	raw_graptor_edges:      u32,
	csr_directed_edges:     u32,
	judged_queries:         u32,
	abstention_probes:      u32,
	frozen_jina_hits_at10:  u32,
	frozen_jina_total:      u32,
	jina_query_prefix:      string,
	jina_document_prefix:   string,
	arm0_raw_unprefixed:    Deterministic_Arm,
	arm1_clean_prefix_ctrl: Deterministic_Arm,
	arm2_passive_69k:       Deterministic_Arm,
	arm3a_degree_idf:       Deterministic_Arm,
	arm3b_optical_active:   Deterministic_Arm,
	top_optical_walls:      []lg.A008_Hub_Report,
	top_optical_wells:      []lg.A008_Hub_Report,
}

Timing_Sidecar :: struct {
	schema:        string,
	device:        string,
	seconds_total: f64,
	arm0_seconds:  f64,
	arm1_seconds:  f64,
	arm2_seconds:  f64,
	arm3a_seconds: f64,
	arm3b_seconds: f64,
}

to_det_arm :: proc(a: lg.A008_Arm_Metrics) -> Deterministic_Arm {
	return Deterministic_Arm{
		name                        = a.name,
		queries_ok                  = a.queries_ok,
		judged_total                = a.judged_total,
		dense_hits_at10             = a.dense_hits_at10,
		active_graph_hits_at10      = a.active_graph_hits_at10,
		matched_root_hits_at10      = a.matched_root_hits_at10,
		matched_rdr_hits_at10       = a.matched_rdr_hits_at10,
		full_pipeline_rdr_hits_at10 = a.full_pipeline_rdr_hits_at10,
		gold_in_union               = a.gold_in_union,
		exactness_mismatches        = a.exactness_mismatches,
		mean_items_considered       = a.mean_items_considered,
		mean_groups_skipped         = a.mean_groups_skipped,
		mean_bridge_count           = a.mean_bridge_count,
		mean_hub_degree_traversed   = a.mean_hub_degree_traversed,
		abstention_probes           = a.abstention_probes,
		abstention_max_support      = a.abstention_max_support,
		abstention_unknown_count    = a.abstention_unknown_count,
	}
}

arg_val :: proc(flag: string) -> (string, bool) {
	for i in 1..<len(os.args) - 1 {
		if os.args[i] == flag do return os.args[i + 1], true
	}
	return "", false
}

main :: proc() {
	out_dir, ok_d := arg_val("--output-dir")
	if !ok_d {
		fmt.eprintln("usage: looking-glass-db-a008-cli --output-dir <dir> [--timing-out <json>]")
		os.exit(1)
	}
	res := new(lg.A008_Ablation_Receipt)
	defer { lg.a008_ablation_receipt_destroy(res); free(res) }
	lg.a008_run_five_arm_ablation(out_dir, res)

	det := Deterministic_Receipt{
		schema                   = "looking-glass-db-a008-alpf-receipt-v1",
		campaign                 = "ginger-kitsune-odin-lab-v01",
		attempt                  = "looking-glass-db-a008",
		authority                = "proposed",
		scientific_qualification = "HOLD",
		status                   = res.status,
		failure_stage            = res.failure_stage,
		device                   = res.device,
		spans                    = res.spans,
		graph_nodes              = res.graph_nodes,
		entity_nodes             = res.entity_nodes,
		raw_graptor_edges        = res.raw_graptor_edges,
		csr_directed_edges       = res.csr_directed_edges,
		judged_queries           = res.judged_queries,
		abstention_probes        = res.abstention_probes,
		frozen_jina_hits_at10    = res.frozen_jina_hits_at10,
		frozen_jina_total        = res.frozen_jina_total,
		jina_query_prefix        = lg.A008_JINA_QUERY_PREFIX,
		jina_document_prefix     = lg.A008_JINA_DOCUMENT_PREFIX,
		arm0_raw_unprefixed      = to_det_arm(res.arm0_raw_unprefixed),
		arm1_clean_prefix_ctrl   = to_det_arm(res.arm1_clean_prefix_ctrl),
		arm2_passive_69k         = to_det_arm(res.arm2_passive_69k),
		arm3a_degree_idf         = to_det_arm(res.arm3a_degree_idf),
		arm3b_optical_active     = to_det_arm(res.arm3b_optical_active),
		top_optical_walls        = res.top_optical_walls[:int(res.top_wall_count)],
		top_optical_wells        = res.top_optical_wells[:int(res.top_well_count)],
	}
	data, err := json.marshal(det, {pretty = true})
	if err != nil { fmt.eprintln("json marshal failed"); os.exit(1) }
	defer delete(data)
	fmt.println(string(data))

	if timing_path, ok_t := arg_val("--timing-out"); ok_t {
		ts := Timing_Sidecar{
			schema        = "looking-glass-db-a008-timing-sidecar-v1",
			device        = res.device,
			seconds_total = res.seconds_total,
			arm0_seconds  = res.arm0_raw_unprefixed.seconds,
			arm1_seconds  = res.arm1_clean_prefix_ctrl.seconds,
			arm2_seconds  = res.arm2_passive_69k.seconds,
			arm3a_seconds = res.arm3a_degree_idf.seconds,
			arm3b_seconds = res.arm3b_optical_active.seconds,
		}
		tb, terr := json.marshal(ts, {pretty = true})
		if terr == nil {
			_ = os.write_entire_file(timing_path, tb)
			delete(tb)
		}
	}
	if !res.status do os.exit(1)
}

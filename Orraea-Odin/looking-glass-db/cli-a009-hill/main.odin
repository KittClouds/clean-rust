package main

import "core:encoding/json"
import "core:fmt"
import "core:os"
import lg "../src"

// Dedicated Hillclimb CLI for looking-glass-db-a009.
// Emits deterministic JSON receipt (NO timings!) on stdout, and optional
// timings to --timing-out <path> so two receipt runs are byte-identical!

Deterministic_Receipt :: struct {
	schema:                   string,
	campaign:                 string,
	attempt:                  string,
	authority:                string,
	scientific_qualification: string,
	status:                   bool,
	failure_stage:            u32,
	device:                   string,
	spans:                    u32,
	graph_nodes:              u32,
	entity_nodes:             u32,
	raw_graptor_edges:        u32,
	csr_directed_edges:       u32,
	judged_queries:           u32,
	abstention_probes:        u32,
	frozen_jina_hits_at10:    u32,
	frozen_jina_total:        u32,
	dense_hits_at10:          u32,
	promoted_well_count:      u32,
	jina_query_prefix:        string,
	jina_document_prefix:     string,
	grid:                     [4]lg.A009_Grid_Row_Metrics,
	masked_edge:              lg.A009_Masked_Edge_Report,
	plasticity:               lg.A009_Plasticity_Report,
}

Timing_Sidecar :: struct {
	schema:              string,
	device:              string,
	seconds_total:       f64,
	seconds_h0_prep:     f64,
	seconds_grid:        f64,
	seconds_masked_edge: f64,
	seconds_plasticity:  f64,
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
		fmt.eprintln("usage: looking-glass-db-a009-cli --output-dir <dir> [--timing-out <json>]")
		os.exit(1)
	}
	res := new(lg.A009_Hill_Receipt)
	defer free(res)
	lg.a009_run_hillclimb(out_dir, res)

	det := Deterministic_Receipt{
		schema                   = "looking-glass-db-a009-hill-receipt-v1",
		campaign                 = "ginger-kitsune-odin-lab-v01",
		attempt                  = "looking-glass-db-a009",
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
		dense_hits_at10          = res.dense_hits_at10,
		promoted_well_count      = res.promoted_well_count,
		jina_query_prefix        = lg.A008_JINA_QUERY_PREFIX,
		jina_document_prefix     = lg.A008_JINA_DOCUMENT_PREFIX,
		grid                     = res.grid,
		masked_edge              = res.masked_edge,
		plasticity               = res.plasticity,
	}
	data, err := json.marshal(det, {pretty = true})
	if err != nil { fmt.eprintln("json marshal failed"); os.exit(1) }
	defer delete(data)
	fmt.println(string(data))

	if timing_path, ok_t := arg_val("--timing-out"); ok_t {
		ts := Timing_Sidecar{
			schema              = "looking-glass-db-a009-timing-sidecar-v1",
			device              = res.device,
			seconds_total       = res.seconds_total,
			seconds_h0_prep     = res.seconds_h0_prep,
			seconds_grid        = res.seconds_grid,
			seconds_masked_edge = res.seconds_masked_edge,
			seconds_plasticity  = res.seconds_plasticity,
		}
		tb, terr := json.marshal(ts, {pretty = true})
		if terr == nil {
			_ = os.write_entire_file(timing_path, tb)
			delete(tb)
		}
	}
	if !res.status do os.exit(1)
}

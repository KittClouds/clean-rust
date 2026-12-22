package main

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:time"
import lg "../src"

// A008 CLI. Every mode prints exactly one JSON object on stdout and exits 0 on
// success, 1 on failure. Large result structs are heap-allocated.

arg_value :: proc(name: string) -> (string, bool) {
	for i in 1..<len(os.args)-1 { if os.args[i] == name do return os.args[i+1], true }
	return "", false
}

has_flag :: proc(name: string) -> bool {
	for a in os.args[1:] { if a == name do return true }
	return false
}

emit :: proc(v: any) {
	data, err := json.marshal(v, {})
	if err != nil { fmt.eprintln("json marshal failed"); os.exit(1) }
	fmt.println(string(data))
}

prefix_arg :: proc() -> lg.A008_Prefix_Mode {
	p, _ := arg_value("--prefix")
	return .Jina_V5 if p == "jina-v5" else .None
}

Legacy_Run :: struct {
	status: bool,
	failure_stage: u32,
	device: string,
	spans, a005_queries_ok: u32,
	judged_relevant_at10, judged_relevant_total: u32,
	store: lg.A007_H0_Store_Result,
	seconds_total: f64,
	memory: lg.A008_Process_Memory,
}

Score_Arms :: struct {
	pre_fix: ^lg.A008_Run_Result,
	post_fix: ^lg.A008_Run_Result,
}

main :: proc() {
	if len(os.args) < 2 { fmt.eprintln("usage: --run|--run-legacy|--import-only|--diagnose|--compare-devices|--verify-store|--compare-snapshots|--score-arms"); os.exit(1) }
	mode := os.args[1]
	output_dir, _ := arg_value("--output-dir")
	switch mode {
	case "--run":
		out := new(lg.A008_Run_Result)
		lg.a008_run_h0(lg.A008_Run_Options{output_dir = output_dir, prefix = prefix_arg(), device = .Cuda_Then_Cpu, score = false, persist = !has_flag("--no-persist")}, out)
		emit(out^)
		if !out.status do os.exit(1)
	case "--score-arms":
		// The single preregistered scoring event: pre-fix (no prompt prefixes)
		// and post-fix (Jina v5 prefixes), each a fresh full pipeline run.
		pre_dir, _ := arg_value("--output-dir-pre")
		post_dir, _ := arg_value("--output-dir-post")
		arms := Score_Arms{new(lg.A008_Run_Result), new(lg.A008_Run_Result)}
		lg.a008_run_h0(lg.A008_Run_Options{output_dir = pre_dir, prefix = .None, device = .Cuda_Then_Cpu, score = true, persist = true}, arms.pre_fix)
		lg.a008_run_h0(lg.A008_Run_Options{output_dir = post_dir, prefix = .Jina_V5, device = .Cuda_Then_Cpu, score = true, persist = true}, arms.post_fix)
		fmt.print(`{"pre_fix":`)
		data, _ := json.marshal(arms.pre_fix^, {})
		fmt.print(string(data))
		fmt.print(`,"post_fix":`)
		data2, _ := json.marshal(arms.post_fix^, {})
		fmt.print(string(data2))
		fmt.println("}")
		if !arms.pre_fix.status || !arms.post_fix.status do os.exit(1)
	case "--run-legacy":
		tick := time.tick_now()
		result := lg.a006_run_h0_dev(persist_a007 = true, a007_output_dir = output_dir)
		out := new(Legacy_Run)
		out.status, out.failure_stage, out.device = result.status, result.failure_stage, result.device
		out.spans, out.a005_queries_ok = result.spans, result.a005_queries_ok
		out.judged_relevant_at10, out.judged_relevant_total = result.judged_relevant_at10, result.judged_relevant_total
		out.store = result.a007_store
		out.seconds_total = time.duration_seconds(time.tick_since(tick))
		out.memory = lg.a008_process_memory()
		emit(out^)
		if !out.status do os.exit(1)
	case "--import-only":
		which, _ := arg_value("--mode")
		limit_text, _ := arg_value("--span-limit")
		limit, _ := strconv.parse_int(limit_text)
		format_text, _ := arg_value("--cold-format")
		cold_format := lg.LGCS_FORMAT_V1_CHUNK_ALIGNED if format_text == "1" else lg.LGCS_FORMAT_V2_PACKED
		out := new(lg.A008_Import_Measure)
		if which == "legacy" { lg.a008_measure_legacy_import(output_dir, cold_format, out) } else { lg.a008_measure_stream_import(output_dir, limit, cold_format, out) }
		emit(out^)
		if !out.status do os.exit(1)
	case "--diagnose":
		out := new(lg.A008_Diagnosis)
		lg.a008_diagnose_labelfree(output_dir, out)
		emit(out^)
		if !out.status do os.exit(1)
	case "--compare-devices":
		out := new(lg.A008_Device_Compare)
		lg.a008_compare_devices(output_dir, prefix_arg(), out)
		emit(out^)
		if !out.status do os.exit(1)
	case "--verify-store":
		dir, _ := arg_value("--store")
		out := new(lg.A008_Store_Verify)
		lg.a008_verify_store(dir, out)
		emit(out^)
		if !out.status do os.exit(1)
	case "--compare-snapshots":
		a, _ := arg_value("--a")
		b, _ := arg_value("--b")
		out := new(lg.A008_Snapshot_Compare)
		lg.a008_compare_snapshots(a, b, out)
		emit(out^)
		if !out.status do os.exit(1)
	case:
		fmt.eprintln("unknown mode ", mode)
		os.exit(1)
	}
}

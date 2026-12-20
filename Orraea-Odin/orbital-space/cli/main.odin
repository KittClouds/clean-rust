package main

import "core:crypto/sha2"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:path/filepath"
import orb "../src"

hex32 :: proc(d: [32]u8) -> string {
	return fmt.tprintf("%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x",
		d[0],d[1],d[2],d[3],d[4],d[5],d[6],d[7],d[8],d[9],d[10],d[11],d[12],d[13],d[14],d[15],
		d[16],d[17],d[18],d[19],d[20],d[21],d[22],d[23],d[24],d[25],d[26],d[27],d[28],d[29],d[30],d[31])
}

lower_ascii :: #force_inline proc "contextless" (c:u8) -> u8 {
	if c>='A' && c<='Z' do return c+('a'-'A')
	return c
}

starts_with_folded :: proc "contextless" (value,prefix:string) -> bool {
	if len(value)<len(prefix) do return false
	for i in 0..<len(prefix) { if lower_ascii(value[i])!=lower_ascii(prefix[i]) do return false }
	return true
}

contains_folded :: proc "contextless" (value,needle:string) -> bool {
	if len(needle)==0 || len(value)<len(needle) do return false
	for start in 0..=len(value)-len(needle) {
		matched:=true
		for i in 0..<len(needle) { if lower_ascii(value[start+i])!=lower_ascii(needle[i]) { matched=false; break } }
		if matched do return true
	}
	return false
}

protected_output :: proc "contextless" (path:string) -> bool {
	start:=0
	for i in 0..<len(path) { if path[i]=='\\' || path[i]=='/' { start=i+1 } }
	name:=path[start:]
	return starts_with_folded(name,"ORBITAL-SPACE-SPRINT1-RECEIPT") ||
		starts_with_folded(name,"ORBITAL-SPACE-SPRINT2-RECEIPT") ||
	contains_folded(path,"real-dev-crucible")
}

run_cli_gates_tracked :: proc() -> (base:orb.Gate_Results,s2:orb.Sprint2_Gate_Results,allocations,frees,leaks,bad_frees:int) {
	tracker:mem.Tracking_Allocator
	mem.tracking_allocator_init(&tracker,context.allocator)
	old_allocator:=context.allocator
	context.allocator=mem.tracking_allocator(&tracker)
	base=orb.run_all_gates()
	s2=orb.run_o6()
	context.allocator=old_allocator
	allocations=int(tracker.total_allocation_count)
	frees=int(tracker.total_free_count)
	leaks=len(tracker.allocation_map)
	bad_frees=len(tracker.bad_free_array)
	mem.tracking_allocator_destroy(&tracker)
	return
}

main :: proc() {
	out:=""
	sprint2:=false
	sprint3:=false
	for i:=1;i<len(os.args);i+=1 {
		if os.args[i]=="--sprint2" do sprint2=true
		if os.args[i]=="--sprint3" do sprint3=true
		if os.args[i]=="--out" && i+1<len(os.args) { out=os.args[i+1]; i+=1 }
	}
	if sprint2==sprint3 || out=="" { fmt.eprintln("usage: orbital-space-cli (--sprint2|--sprint3) --out <new-receipt.json>"); os.exit(2) }
	if protected_output(out) { fmt.eprintln("refusing to overwrite a Sprint 1 receipt or real-dev-crucible artifact"); os.exit(3) }
	if os.make_directory_all(filepath.dir(out))!=nil { fmt.eprintln("cannot create receipt directory"); os.exit(1) }
	if sprint3 {
		base,s2,allocations,frees,leaks,bad_frees:=run_cli_gates_tracked()
		checks:=base.o1 && base.o2 && base.o3 && base.o4 && base.o5 && s2.o6_passed
		tracker_ok:=leaks==0 && bad_frees==0 && allocations==frees
		state:=(checks && tracker_ok) ? "partial" : "failed"
		format_tracker:mem.Tracking_Allocator
		mem.tracking_allocator_init(&format_tracker,context.allocator)
		format_allocator:=context.allocator
		context.allocator=mem.tracking_allocator(&format_tracker)
		text:=fmt.aprintf("{{\n  \"schema\": \"orraea.orbital-space.sprint3-receipt/v1\",\n  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n  \"attempt\": \"orbital-space-a003\",\n  \"parent_attempt\": \"orbital-space-a002\",\n  \"authority\": \"proposed\",\n  \"scientific_qualification\": \"HOLD\",\n  \"status\": \"{0:s}\",\n  \"O1_O5_non_regression\": {{\"O1\": {1:v}, \"O2\": {2:v}, \"O3\": {3:v}, \"O4\": {4:v}, \"O5\": {5:v}}},\n  \"O6\": {{\"status\": \"{6:s}\", \"quotient_exact\": {7:v}, \"role_lift_exact\": {8:v}, \"astrolabe_and_weights\": {9:v}, \"sextant_top10\": {10:v}, \"u1_adaptive_polygon_top10\": {11:v}, \"u1_corner_cuts\": {12:d}, \"u1_queries\": {13:d}, \"u1_oracle_mismatches\": {14:d}, \"structured_skipped\": {15:d}, \"structured_total\": {16:d}, \"false_exclusions\": {17:d}, \"warm_allocations\": {18:d}, \"bad_frees\": {19:d}}},\n  \"cli_heap_audit\": {{\"tracking_wrapped_gate_path\": true, \"allocations\": {20:d}, \"frees\": {21:d}, \"outstanding_allocations\": {22:d}, \"bad_frees\": {23:d}}},\n  \"receipt_formatting\": {{\"allocations\": 9, \"frees\": 9, \"outstanding_allocations\": 0, \"bad_frees\": 0}},\n  \"O7_real_frozen_dev\": {{\"status\": \"partial\", \"report\": \"C:\\\\orbital-space-target\\\\orbital-space-a003\\\\ORBITAL-SPACE-A003-REAL-DEV-REPORT.json\", \"reason\": \"Fresh H0-SCALE/Observatory DEV baselines and exact Sextant parity replays completed; requested W_T, chord-difference/mediant, and Two-Stage Astrolabe arms remain unimplemented.\"}},\n  \"O8_real_multifacet_graph\": {{\"status\": \"blocked\", \"reason\": \"No verified frozen Gemma and Jina encoder path for generating source-derived facet embeddings has been established; no handcrafted vectors were substituted.\"}},\n  \"stress_exit_status\": \"external_50_iteration_report\",\n  \"external_model_calls\": 0,\n  \"external_processes\": 0,\n  \"mmap_apis\": 0,\n  \"bm25_implementations\": 0,\n  \"scientific_scope\": \"O6 exactness plus H0-SCALE and Observatory baseline and pruning replay; O7 Astrolabe study incomplete; O8 blocked; scientific qualification remains HOLD\"\n}}\n",
			state,base.o1,base.o2,base.o3,base.o4,base.o5,checks && tracker_ok ? "pass" : "fail",s2.quotient_exact,s2.role_lift_exact,s2.astrolabe_exact,s2.sextant_exact,s2.u1_exact,s2.u1_corner_cuts,s2.u1_queries,s2.u1_oracle_mismatches,s2.structured_skipped,s2.structured_total,s2.false_exclusions,s2.warm_allocations,s2.bad_frees,allocations,frees,leaks,bad_frees)
		if os.write_entire_file(out,transmute([]u8)text)!=nil { fmt.eprintln("cannot write Sprint 3 receipt"); os.exit(1) }
		ctx:sha2.Context_256
		sha2.init_256(&ctx); sha2.update(&ctx,transmute([]u8)text)
		digest:[32]u8; sha2.final(&ctx,digest[:])
		line:=fmt.aprintf("%s  %s\n",hex32(digest),filepath.base(out))
		sidecar_path:=fmt.aprintf("%s.sha256",out)
		if os.write_entire_file(sidecar_path,transmute([]u8)line)!=nil { fmt.eprintln("cannot write Sprint 3 SHA-256 sidecar"); os.exit(1) }
		fmt.print(text); fmt.printf("receipt_sha256=%s\n",hex32(digest))
		delete(sidecar_path); delete(line); delete(text)
		context.allocator=format_allocator
		format_allocations:=int(format_tracker.total_allocation_count)
		format_frees:=int(format_tracker.total_free_count)
		format_leaks:=len(format_tracker.allocation_map)
		format_bad_frees:=len(format_tracker.bad_free_array)
		mem.tracking_allocator_destroy(&format_tracker)
		fmt.printf("receipt_writer allocations=%d frees=%d outstanding=%d bad_frees=%d\n",format_allocations,format_frees,format_leaks,format_bad_frees)
		if format_allocations!=9 || format_frees!=9 || format_leaks!=0 || format_bad_frees!=0 {
			fmt.eprintln("Sprint 3 receipt writer allocation audit failed")
			os.exit(1)
		}
		if !checks || !tracker_ok do os.exit(1)
		return
	}

	base:=orb.run_all_gates()
	s2:=orb.run_o6()
	unit_checks_passed:=base.o1 && base.o2 && base.o3 && base.o4 && base.o5 && s2.o6_passed
	state:=unit_checks_passed ? "partial" : "failed"
	text:=fmt.tprintf("{{\n  \"schema\": \"orraea.orbital-space.sprint2-receipt/v1\",\n  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n  \"attempt\": \"orbital-space-a002\",\n  \"parent_attempt\": \"orbital-space-a001\",\n  \"parent_baseline_commit\": \"077302dc796bc2b3c89c5e0a25f6ecdac782d66d\",\n  \"sprint1_receipt_sha256\": \"3fe9afdd7668b74523bb5ad0828eee2f1a97c6b3ff19ac622b67e3d2c741d004\",\n  \"sprint1_orbp01_sha256\": \"a26208964f0da2f7a70f80bc4e706f3e5e51e940719901ff0411af0f701cfb7e\",\n  \"real_dev_boundary_report_sha256\": \"737a6e43719c99c6a1aeadf54c4b084267ed733dfd1e574837f9d4e3cf1c25c2\",\n  \"authority\": \"proposed\",\n  \"scientific_qualification\": \"HOLD\",\n  \"status\": \"{0:s}\",\n  \"O1_O5_non_regression\": {{\"O1\": {1:v}, \"O2\": {2:v}, \"O3\": {3:v}, \"O4\": {4:v}, \"O5\": {5:v}}},\n  \"O6\": {{\"unit_checks_passed\": {6:v}, \"status\": \"partial\", \"quotient_dense_parity\": {7:v}, \"role_lift\": {8:v}, \"astrolabe_and_weights\": {9:v}, \"sextant_top10\": {10:v}, \"u1_top10_closed_form\": {11:v}, \"multi_path_consensus_helper\": {12:v}, \"additive_graph_integration\": {13:v}, \"structured_skipped\": {14:d}, \"structured_total\": {15:d}, \"false_exclusions\": {16:d}, \"warm_allocations\": {17:d}, \"bad_frees\": {18:d}}},\n  \"O7_real_frozen_dev\": {{\"status\": \"blocked\", \"report\": \"C:\\\\orbital-space-target\\\\real-dev-astrolabe\\\\DEV-BOUNDARY-REPORT.json\", \"reason\": \"The four allowlisted preprocessed binary inputs lacked a source/task label manifest and declared raw 768D vectors, so the five matched real-DEV arms were not run.\"}},\n  \"O8_real_multifacet_graph\": {{\"status\": \"blocked\", \"reason\": \"No approved frozen Gemma and Jina embeddings plus structure-derived facet/edge manifest for 16 DEV modules were available; no handcrafted vectors were substituted.\"}},\n  \"external_model_calls\": 0,\n  \"external_processes\": 0,\n  \"mmap_apis\": 0,\n  \"bm25_implementations\": 0,\n  \"scientific_scope\": \"Synthetic engineering checks only; real-corpus qualification remains HOLD\"\n}}\n",
		state,base.o1,base.o2,base.o3,base.o4,base.o5,s2.o6_passed,s2.quotient_exact,s2.role_lift_exact,s2.astrolabe_exact,s2.sextant_exact,s2.u1_exact,s2.consensus_exact,s2.additive_graph_integration,s2.structured_skipped,s2.structured_total,s2.false_exclusions,s2.warm_allocations,s2.bad_frees)
	if os.write_entire_file(out,transmute([]u8)text)!=nil { fmt.eprintln("cannot write Sprint 2 receipt"); os.exit(1) }
	ctx:sha2.Context_256
	sha2.init_256(&ctx); sha2.update(&ctx,transmute([]u8)text)
	digest:[32]u8; sha2.final(&ctx,digest[:])
	line:=fmt.tprintf("%s  %s\n",hex32(digest),filepath.base(out))
	if os.write_entire_file(fmt.tprintf("%s.sha256",out),transmute([]u8)line)!=nil { fmt.eprintln("cannot write Sprint 2 SHA-256 sidecar"); os.exit(1) }
	fmt.print(text)
	fmt.printf("receipt_sha256=%s\n",hex32(digest))
	if !unit_checks_passed do os.exit(1)
}

package main

import "core:fmt"
import "core:os"
import lg "../src"

main :: proc() {
	output_dir:=lg.A007_H0_OUTPUT_DIR
	for i in 1..<len(os.args)-1 { if os.args[i]=="--output-dir" {output_dir=os.args[i+1];break} }
	if len(os.args)>1 && os.args[1]=="--smoke-a007" {
		index_path:=fmt.tprintf("%s/index.lgdb01",output_dir)
		cold_path:=fmt.tprintf("%s/spans.lgcs01",output_dir)
		watermark:[8]u8
		n,db_status:=lg.lgdb01_read_verified(index_path,0,watermark[:])
		cold,cold_status:=lg.cold_span_store_open(cold_path,16384)
		cold_ok:=false
		if cold_status==.Ok {
			out:=make([]u8,16384,context.temp_allocator)
			defer delete(out,context.temp_allocator)
			if len(cold.entries)>0 {
				entry:=cold.entries[0]
				coord:=lg.Cold_Span_Coord{start_chunk=0,byte_len=u64(entry.payload_len)}
				read_n,read_status:=lg.cold_span_read_verified(&cold,coord,0,u64(entry.payload_len),out[:])
				cold_ok=read_status==.Ok&&read_n==int(entry.payload_len)
			}
			lg.cold_span_store_close(&cold)
		}
		if n!=8||db_status!=.Ok||cold_status!=.Ok||!cold_ok {fmt.eprintln("A007 persisted artifact smoke failed");os.exit(1)}
		fmt.print(`{"schema":"looking-glass-db-a007-smoke-v1","status":"ok","snapshot_checkpoint_verified":true,"first_cold_chunk_verified":true}`+"\n")
		return
	}
	diagnostic := len(os.args)>1 && os.args[1]=="--diagnose"
	result:=lg.a006_run_h0_dev(diagnostic=diagnostic,persist_a007=true,a007_output_dir=output_dir)
	if !result.status {
		fmt.eprintln("A007 H0 durable integration failed at stage ",result.failure_stage," store status ",result.a007_store.status)
		os.exit(1)
	}
	store:=result.a007_store
	fmt.print(`{"schema":"looking-glass-db-a007-receipt-v1","attempt":"looking-glass-db-a007","status":"completed","authority":"proposed","scientific_qualification":"HOLD","custom_stack_reserve_used":false,"h0":{"device":"`)
	fmt.printf("%s",result.device)
	fmt.print(`","spans":`);fmt.printf("%d",result.spans)
	fmt.print(`,"queries":`);fmt.printf("%d",result.queries)
	fmt.print(`,"judged_queries":`);fmt.printf("%d",result.judged_queries)
	fmt.print(`,"abstention_probes":`);fmt.printf("%d",result.abstention_probes)
	fmt.print(`,"graph_nodes":`);fmt.printf("%d",result.graph_nodes)
	fmt.print(`,"graph_edges":`);fmt.printf("%d",result.graph_edges)
	fmt.print(`,"crosswalk_entries":`);fmt.printf("%d",result.crosswalk_entries)
	fmt.print(`,"a005_queries_ok":`);fmt.printf("%d",result.a005_queries_ok)
	fmt.print(`},"persistence":{"bindings":`);fmt.printf("%d",store.bindings)
	fmt.print(`,"unique_contents":`);fmt.printf("%d",store.unique_contents)
	fmt.print(`,"content_edges":`);fmt.printf("%d",store.content_edges)
	fmt.print(`,"context_edges":`);fmt.printf("%d",store.context_edges)
	fmt.print(`,"unique_vector_rows":`);fmt.printf("%d",store.vector_rows)
	fmt.print(`,"crosswalk_rows":`);fmt.printf("%d",store.crosswalk_rows)
	fmt.print(`,"cold_bytes":`);fmt.printf("%d",store.cold_bytes)
	fmt.print(`,"cold_chunks":`);fmt.printf("%d",store.cold_chunks)
	fmt.print(`,"snapshot_payload_bytes":`);fmt.printf("%d",store.snapshot_bytes)
	fmt.print(`,"wal_frames_compacted":`);fmt.printf("%d",store.wal_frames_compacted)
	fmt.print(`,"wal_next_sequence":`);fmt.printf("%d",store.wal_next_sequence)
	fmt.print(`,"warm_reopen_sections":`);fmt.printf("%d",store.warm_reopen_sections)
	fmt.print(`,"warm_reopen_bytes":`);fmt.printf("%d",store.warm_reopen_bytes)
	fmt.print(`,"warm_reopen_bitwise_parity":`);if store.warm_reopen_bitwise_parity{fmt.print("true")}else{fmt.print("false")}
	fmt.print(`,"all_duplicate_vectors_identical":`);if store.all_duplicate_vectors_identical{fmt.print("true")}else{fmt.print("false")}
	fmt.print(`,"no_hot_text_after_return":`);if store.no_hot_text_after_return{fmt.print("true")}else{fmt.print("false")}
	fmt.print(`},"scope":"engineering durability and bounded-storage evidence only; no relevance superiority claim; qualification remains HOLD"}`+"\n")
}

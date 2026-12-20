package main

import "core:fmt"
import "core:os"
import lg "../src"

main :: proc() {
	if len(os.args) > 1 && os.args[1] == "--smoke-a006" {
		if !lg.a006_smoke() { fmt.eprintln("A006 linked smoke failed"); os.exit(1) }
		fmt.print(`{"schema":"looking-glass-db-a006-smoke-v1","status":"ok"}`+"\n")
		return
	}
	diagnostic := len(os.args) > 1 && os.args[1] == "--diagnose"
	result := lg.a006_run_h0_dev(diagnostic = diagnostic)
	if !result.status {
		fmt.eprintln("A006 H0 integration failed at stage ", result.failure_stage)
		os.exit(1)
	}
	fmt.print(`{"schema":"looking-glass-db-a006-receipt-v1","attempt":"looking-glass-db-a006","status":"completed","authority":"proposed","scientific_qualification":"HOLD","h0":{"device":"`)
	fmt.printf("%s", result.device)
	fmt.print(`","spans":`); fmt.printf("%d", result.spans)
	fmt.print(`,"queries":`); fmt.printf("%d", result.queries)
	fmt.print(`,"judged_queries":`); fmt.printf("%d", result.judged_queries)
	fmt.print(`,"abstention_probes":`); fmt.printf("%d", result.abstention_probes)
	fmt.print(`,"graph_nodes":`); fmt.printf("%d", result.graph_nodes)
	fmt.print(`,"graph_entity_nodes":`); fmt.printf("%d", result.graph_entity_nodes)
	fmt.print(`,"graph_edges":`); fmt.printf("%d", result.graph_edges)
	fmt.print(`,"parent_links":`); fmt.printf("%d", result.parent_links)
	fmt.print(`,"cross_chapter_links":`); fmt.printf("%d", result.cross_chapter_links)
	fmt.print(`,"crosswalk_entries":`); fmt.printf("%d", result.crosswalk_entries)
	fmt.print(`,"embedded_rows_including_duplicate_probe":`); fmt.printf("%d", result.embedded_rows)
	fmt.print(`,"token_truncated_rows":`); fmt.printf("%d", result.token_truncated_rows)
	fmt.print(`,"duplicate_embedding_bitwise_identical":`)
	if result.duplicate_embedding_bitwise_identical { fmt.print("true") } else { fmt.print("false") }
	fmt.print(`,"duplicate_embedding_max_abs_delta":`); fmt.printf("%.9g", result.duplicate_embedding_max_abs_delta)
	fmt.print(`,"a005_queries_ok":`); fmt.printf("%d", result.a005_queries_ok)
	fmt.print(`,"judged_relevant_at10":`); fmt.printf("%d", result.judged_relevant_at10)
	fmt.print(`,"judged_relevant_total":`); fmt.printf("%d", result.judged_relevant_total)
	fmt.print(`},"scope":"developmental integration and exactness only; no relevance superiority claim; qualification remains HOLD"}`+"\n")
}

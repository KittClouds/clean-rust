package foundry_syntax

import "core:testing"
import fc "../../foundry-catalog/src"
import pg "../../pharos-graph/src"

@(test)
test_fdr03_extract_diff_and_pharos_delta_patch :: proc(t: ^testing.T) {
	sr := syntax_resolver_init()
	defer syntax_resolver_destroy(sr)

	g := pg.graph_init(1)
	defer pg.graph_destroy(&g)

	lib_src := `package lib
compute :: proc(x: int) -> int { return x * 2 }
`
	app_v1 := `package app
run_job :: proc() -> int {
	return compute(21)
}
`
	app_ws := `package app
// comment added without AST change
run_job :: proc() -> int {
	return compute(21)
}
`
	app_body_only := `package app
run_job :: proc() -> int {
	v := compute(21)
	return v + 1
}
`
	app_call_change := `package app
helper :: proc(z: int) -> int { return z }
run_job :: proc() -> int {
	return helper(10)
}
`

	s_lib := syntax_extract_file(fc.File_Id(1), "lib.odin", .Odin, 0x01, lib_src)
	_ = syntax_resolver_upsert_and_patch(sr, &g, s_lib)

	s_app1 := syntax_extract_file(fc.File_Id(2), "app.odin", .Odin, 0x01, app_v1)
	l1 := syntax_resolver_upsert_and_patch(sr, &g, s_app1)
	testing.expect(t, l1.dirty_chrysalis && l1.dirty_graph, "initial insert dirties all")

	// Verify compute() has caller run_job() in Pharos_Graph
	compute_id := sr.sym_by_name["compute"][0]
	run_id := sr.sym_by_name["run_job"][0]
	sc := pg.traversal_scratch_init(64, 128)
	defer pg.traversal_scratch_destroy(&sc)
	res := pg.traversal_result_init()
	defer pg.traversal_result_destroy(&res)

	pg.pharos_impact(&g, &sc, &res, "compute", 2, 16, 0x01)
	found_caller := false
	for ev in res.edges {
		if ev.src_stable_id == run_id || ev.src_name == "run_job" do found_caller = true
	}
	testing.expect(t, found_caller, "compute() impact must include run_job()")

	// Whitespace/comment-only edit -> ast_equivalent == true, 0 dirty lanes!
	s_ws := syntax_extract_file(fc.File_Id(2), "app.odin", .Odin, 0x01, app_ws)
	l_ws := syntax_resolver_upsert_and_patch(sr, &g, s_ws)
	testing.expect(t, l_ws.ast_equivalent && !l_ws.dirty_lexical && !l_ws.dirty_semantic && !l_ws.dirty_graph, "comment edit must be ast_equivalent")

	// Body-only edit (same signature, same call set) -> dirty_lexical only, E1 semantic reused!
	s_body := syntax_extract_file(fc.File_Id(2), "app.odin", .Odin, 0x01, app_body_only)
	l_body := syntax_resolver_upsert_and_patch(sr, &g, s_body)
	testing.expect(t, !l_body.ast_equivalent && l_body.dirty_lexical && !l_body.dirty_semantic && !l_body.dirty_graph, "body-only edit reuses E1 embedding")

	// Call-changing edit -> patches partition 2 in Pharos_Graph so compute() no longer shows run_job() as caller!
	s_call := syntax_extract_file(fc.File_Id(2), "app.odin", .Odin, 0x01, app_call_change)
	l_call := syntax_resolver_upsert_and_patch(sr, &g, s_call)
	testing.expect(t, l_call.dirty_graph, "call change dirties graph")

	pg.traversal_result_clear(&res)
	pg.pharos_impact(&g, &sc, &res, "compute", 2, 16, 0x01)
	still_caller := false
	for ev in res.edges {
		if ev.src_stable_id == run_id || ev.src_name == "run_job" do still_caller = true
	}
	testing.expect(t, !still_caller, "Delta-CSR++ patch must remove stale compute->run_job edge")
	_ = compute_id
	free_all(context.temp_allocator)
}

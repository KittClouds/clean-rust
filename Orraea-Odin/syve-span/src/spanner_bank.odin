package syve_span

import df "../../dragonfly-spanner/src"
import sy "../../syve/src"
import sw "../../syve-weave/src"

SPAN_CLASS_PATIENT :: u8(0)
SPAN_CLASS_AUX     :: u8(1)
SPAN_CLASS_VERB    :: u8(2)
SPAN_CLASS_AGENT   :: u8(3)
SPAN_CLASS_BREAK   :: u8(4)
SPAN_CLASS_BY      :: u8(5)

SPAN_SCOPE_OPEN  :: u8(62)
SPAN_SCOPE_CLOSE :: u8(63)

// Compile the fixed structural grammar once per workspace. Query-specific
// role anchors are represented as token classes, never as dynamically built
// per-query automata.
span_compile_bank :: proc(ws: ^Span_Workspace) -> Span_Init_Status {
	if ws == nil do return .Spanner_Compile_Failed
	ws.spanner_arena = df.pat_arena_init()
	pa := &ws.spanner_arena

	// Clause-local patient ... passive auxiliary ... predicate ... by ...
	// query-agent. Synthetic punctuation/conjunction tokens carry BREAK and are
	// excluded both by Gap_Without and the enclosing Not_Contains guard.
	passive_core := df.pat_seq(pa, []df.Pat_Id{
		df.pat_class(pa, SPAN_CLASS_PATIENT),
		df.pat_gap_without(pa, 0, 2, u64(1) << SPAN_CLASS_BREAK),
		df.pat_class(pa, SPAN_CLASS_AUX),
		df.pat_gap(pa, 0, 2),
		df.pat_class(pa, SPAN_CLASS_VERB),
		df.pat_gap_without(pa, 0, 6, u64(1) << SPAN_CLASS_BREAK),
		df.pat_class(pa, SPAN_CLASS_BY),
		df.pat_gap(pa, 0, 3),
		df.pat_class(pa, SPAN_CLASS_AGENT),
	})
	forbidden_clause := df.pat_class(pa, SPAN_CLASS_BREAK)
	guarded := df.pat_not_contains(pa, passive_core, forbidden_clause)
	pattern := df.pat_same_scope(pa, guarded)
	rules := []df.Rule{{id = 1, pattern = pattern}}
	cfg := df.Scope_Config{enabled = true, open_class = SPAN_SCOPE_OPEN, close_class = SPAN_SCOPE_CLOSE}
	program, cerr := df.compile_program(rules, pa, df.DEFAULT_COMPILE_LIMITS, cfg)
	if cerr.status != .Ok {
		df.pat_arena_destroy(pa)
		return .Spanner_Compile_Failed
	}
	ws.spanner = program
	ws.spanner_compile_count += 1
	return .Ok
}

span_workspace_init :: proc(
	num_docs: u32,
	max_k: int,
	max_tokens: int,
) -> (ws: Span_Workspace, status: Span_Init_Status) {
	if max_k < 1 || max_tokens < 1 do return ws, .Invalid_Capacity
	ws.ring2 = sw.weave_workspace_init(num_docs, max(max_k,R3_POOL_DEPTH), true)
	ws.candidates = make([dynamic]Span_Candidate, 0, R3_POOL_DEPTH)
	ws.output = make([dynamic]sy.Scored_Hit, 0, max(R3_POOL_DEPTH, max_k))
	ws.tokens = make([dynamic]df.Token, 0, max_tokens)
	ws.regions = make([dynamic]df.Region, 0, max_tokens)
	ws.token_groups = make([dynamic]Span_Token_Groups, 0, max_tokens)
	ws.group_sets = make([dynamic]Span_Group_Set, 0, MAX_SPAN_GROUPS)
	ws.spanner_scratch = df.scratch_init()
	ws.spanner_matches = df.matches_init()
	if span_compile_bank(&ws) != .Ok {
		span_workspace_destroy(&ws)
		return {}, .Spanner_Compile_Failed
	}
	return ws, .Ok
}

span_workspace_destroy :: proc(ws: ^Span_Workspace) {
	if ws == nil do return
	sw.weave_workspace_destroy(&ws.ring2)
	delete(ws.candidates)
	delete(ws.output)
	delete(ws.tokens)
	delete(ws.regions)
	delete(ws.token_groups)
	delete(ws.group_sets)
	df.program_destroy(&ws.spanner)
	df.pat_arena_destroy(&ws.spanner_arena)
	df.scratch_destroy(&ws.spanner_scratch)
	df.matches_destroy(&ws.spanner_matches)
	ws^ = {}
}

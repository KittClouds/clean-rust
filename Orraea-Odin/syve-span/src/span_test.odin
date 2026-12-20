package syve_span

import "core:testing"
import sy "../../syve/src"
import sw "../../syve-weave/src"
import ph "../../pharos-substrate/src"
import df "../../dragonfly-spanner/src"

run_spanner_test_case :: proc(ws: ^Span_Workspace, tokens: []df.Token) -> int {
	input := df.Prepared_Input{
		tokens = tokens,
		regions = []df.Region{{first = 0, end = u32(len(tokens))}},
		normalization = 1,
		generation = 1,
	}
	err := df.scan(&ws.spanner, &input, &ws.spanner_scratch, &ws.spanner_matches)
	if err.status != .Ok || ws.spanner_matches.status.kind != .Complete do return -1
	return df.matches_len(&ws.spanner_matches)
}

append_structural_test_token :: proc(
	ws: ^Span_Workspace,
	id, start, end: u32,
	classes: u64,
	group: int,
) {
	tg := Span_Token_Groups{}
	if group >= 0 do span_set_group(&tg, group)
	append(&ws.tokens, df.Token{id = id, start = start, end = end, classes = classes})
	append(&ws.token_groups, tg)
}

make_two_group_plan :: proc() -> sw.Query_Plan {
	p := sw.Query_Plan{total_groups = 2, visible_groups = 2}
	p.groups[0] = sw.Concept_Group{group_id = 0, role = .Content, visible = true, w_info = 1, exp_count = 1}
	p.groups[1] = sw.Concept_Group{group_id = 1, role = .Content, visible = true, w_info = 1, exp_count = 1}
	return p
}

@(test)
test_quantum_concentration_and_ordered_direction :: proc(t: ^testing.T) {
	plan := make_two_group_plan()
	masks: [MAX_SPAN_GROUPS]u64
	masses: [MAX_SPAN_GROUPS]f32
	infos: [MAX_SPAN_GROUPS]f32
	matched: [MAX_SPAN_GROUPS]bool
	masks[0], masks[1] = 0b001, 0b010
	masses[0], masses[1] = 1, 1
	infos[0], infos[1] = 1, 1
	matched[0], matched[1] = true, true
	score := quantum_score_masks(&plan, 3, masks, masses, infos, matched)
	testing.expect(t, score.conc1p <= score.conc2p, "Conc1P <= Conc2P")
	testing.expect(t, score.conc2p <= 1, "Conc2P <= 1")
	testing.expect(t, score.winner_first == 0 && score.winner_second == 1, "stable low-index winners")
	testing.expect(t, score.conc1p == 0.5 && score.conc2p == 1, "matched-mass one-plus-one concentration")
	testing.expect(t, score.q_sdm == 1, "same/next quantum is ordered and nearby")

	masks[0], masks[1] = 0b010, 0b001
	reverse := quantum_score_masks(&plan, 3, masks, masses, infos, matched)
	testing.expect(t, reverse.q_sdm == 0.4, "reverse direction is nearby but not ordered")
	testing.expect(t, reverse.conc1p <= reverse.conc2p && reverse.conc2p <= 1, "reverse concentration bounds")
}

@(test)
test_quantum_spam_duplication_and_short_gate :: proc(t: ^testing.T) {
	plan := make_two_group_plan()
	masks: [MAX_SPAN_GROUPS]u64
	masses: [MAX_SPAN_GROUPS]f32
	infos: [MAX_SPAN_GROUPS]f32
	matched: [MAX_SPAN_GROUPS]bool
	// Aspect A is repeated over thirty quanta, but remains one query group and
	// therefore contributes one unit of matched mass, not thirty.
	masks[0] = (u64(1) << 30) - 1
	masks[1] = 1
	masses[0], masses[1] = 1, 1
	infos[0], infos[1] = 1, 1
	matched[0], matched[1] = true, true
	score := quantum_score_masks(&plan, 30, masks, masses, infos, matched)
	testing.expect(t, score.conc1p == 1 && score.conc2p == 1, "repeated aspect has zero incremental second-passage mass")
	testing.expect(t, score.winner_first == 0, "repeated aspect stable winner")

	short := quantum_score_masks(&plan, 2, masks, masses, infos, matched)
	testing.expect(t, short.phi == 0 && short.conc1p == 0 && short.q_sdm == 0, "Q<=2 exact zero bypass")
}

@(test)
test_long_document_sidecar_is_sparse_and_exact :: proc(t: ^testing.T) {
	st := ph.source_table_init()
	defer ph.source_table_destroy(&st)
	short_title := "brief"
	short_body := "alpha beta gamma."
	body_buf := make([dynamic]u8, 0, 24_000)
	defer delete(body_buf)
	for _ in 0 ..< 220 {
		append(&body_buf, "alpha beta gamma delta epsilon zeta eta theta iota kappa.\n\n")
	}
	long_body := transmute(string)body_buf[:]

	docs: [2]sw.Weave_Doc_Input
	docs[0] = sw.Weave_Doc_Input{ext_doc_id = 10, acl_mask = max(u64)}
	docs[0].fields[0] = short_title
	docs[0].fields[BODY_FIELD] = short_body
	docs[1] = sw.Weave_Doc_Input{ext_doc_id = 20, acl_mask = max(u64)}
	docs[1].fields[0] = "long"
	docs[1].fields[BODY_FIELD] = long_body

	inputs: [2]Span_Doc_Input
	inputs[0].index_doc = docs[0]
	inputs[1].index_doc = docs[1]
	for di in 0 ..< len(docs) {
		for f in 0 ..< sy.MAX_FIELDS {
			text := docs[di].fields[f]
			if len(text) == 0 do continue
			storage_id := ph.Source_Id(1 + di*sy.MAX_FIELDS + f)
			rev, _, ok := ph.source_put_revision(&st, storage_id, transmute([]u8)text)
			testing.expect(t, ok, "source revision accepted")
			inputs[di].fields[f] = ph.Text_Handle{rev_id = rev, start_byte = 0, end_byte = u32(len(text))}
		}
	}

	weights := [sy.MAX_FIELDS]f32{1, 1, 1, 1}
	wi := sw.weave_build_index(docs[:], weights, .O_LXQ_Plus)
	defer sw.weave_index_destroy(&wi)
	sidecar := quantum_sidecar_init()
	defer quantum_sidecar_destroy(&sidecar)
	status := quantum_sidecar_build(&wi, &st, inputs[:], &sidecar)
	testing.expect(t, status == .Ok, "quantum sidecar build status")
	testing.expect(t, len(sidecar.long_docs) == 1, "only Q>=3 document retained")
	_, short_kept := quantum_doc_for_id(&sidecar, 10)
	long_doc, long_kept := quantum_doc_for_id(&sidecar, 20)
	testing.expect(t, !short_kept && long_kept, "short document adds no sidecar record")
	if long_kept {
		testing.expect(t, long_doc.quantum_count >= 3 && long_doc.quantum_count <= MAX_QUANTA, "long document quanta bounded")
		testing.expect(t, len(long_doc.spans) >= int(long_doc.body_quanta), "body quantum spans retained")
	}
	plan := sw.weave_compile_query(&wi, "alpha beta", sw.COV_LINEAR)
	if long_kept {
		score := quantum_score_plan(&plan, long_doc)
		testing.expect(t, score.conc1p <= score.conc2p && score.conc2p <= 1, "built sidecar score bounds")
		testing.expect(t, score.matched_groups == 2, "two matched query content groups")
	}
}

@(test)
test_spanner_bank_passive_and_non_agentive_guards :: proc(t: ^testing.T) {
	ws, init_status := span_workspace_init(1, 8, 64)
	testing.expect(t, init_status == .Ok, "static spanner bank initializes")
	defer span_workspace_destroy(&ws)
	testing.expect(t, ws.spanner_compile_count == 1, "bank compiled exactly once")

	valid := []df.Token{
		{id = 1, start = 0, end = 6, classes = u64(1) << SPAN_CLASS_PATIENT},
		{id = 2, start = 7, end = 9, classes = u64(1) << SPAN_CLASS_AUX},
		{id = 3, start = 10, end = 18, classes = u64(1) << SPAN_CLASS_VERB},
		{id = 4, start = 19, end = 21, classes = u64(1) << SPAN_CLASS_BY},
		{id = 5, start = 22, end = 27, classes = u64(1) << SPAN_CLASS_AGENT},
	}
	testing.expect(t, run_spanner_test_case(&ws, valid) == 1, "patient is approved by query-agent matches")

	no_aux := []df.Token{
		{id = 1, start = 0, end = 7, classes = u64(1) << SPAN_CLASS_PATIENT},
		{id = 2, start = 8, end = 12, classes = u64(1) << SPAN_CLASS_VERB},
		{id = 3, start = 13, end = 15, classes = u64(1) << SPAN_CLASS_BY},
		{id = 4, start = 16, end = 21, classes = u64(1) << SPAN_CLASS_AGENT},
	}
	testing.expect(t, run_spanner_test_case(&ws, no_aux) == 0, "locative by without passive auxiliary is rejected")

	no_agent_anchor := []df.Token{
		{id = 1, start = 0, end = 10, classes = u64(1) << SPAN_CLASS_PATIENT},
		{id = 2, start = 11, end = 14, classes = u64(1) << SPAN_CLASS_AUX},
		{id = 3, start = 15, end = 21, classes = u64(1) << SPAN_CLASS_VERB},
		{id = 4, start = 22, end = 24, classes = u64(1) << SPAN_CLASS_BY},
		{id = 5, start = 25, end = 28},
	}
	testing.expect(t, run_spanner_test_case(&ws, no_agent_anchor) == 0, "temporal by without query-agent anchor is rejected")

	clause_break := []df.Token{
		{id = 1, start = 0, end = 6, classes = u64(1) << SPAN_CLASS_PATIENT},
		{id = 2, start = 7, end = 9, classes = u64(1) << SPAN_CLASS_AUX},
		{id = 3, start = 10, end = 18, classes = u64(1) << SPAN_CLASS_VERB},
		{id = 0, start = 18, end = 19, classes = u64(1) << SPAN_CLASS_BREAK},
		{id = 4, start = 20, end = 22, classes = u64(1) << SPAN_CLASS_BY},
		{id = 5, start = 23, end = 28, classes = u64(1) << SPAN_CLASS_AGENT},
	}
	testing.expect(t, run_spanner_test_case(&ws, clause_break) == 0, "clause break prevents cross-clause inversion")
}

@(test)
test_structural_scores_active_and_passive_symmetrically :: proc(t: ^testing.T) {
	ws, init_status := span_workspace_init(1, 8, 64)
	testing.expect(t, init_status == .Ok, "workspace initialized")
	defer span_workspace_destroy(&ws)
	ws.query_order[0], ws.query_order[1], ws.query_order[2] = 0, 1, 2
	ws.query_order_count = 3
	ws.agent_group = 0
	ws.patient_group = 2

	append_structural_test_token(&ws, 1, 0, 5, u64(1) << SPAN_CLASS_AGENT, 0)
	append_structural_test_token(&ws, 2, 6, 14, u64(1) << SPAN_CLASS_VERB, 1)
	append_structural_test_token(&ws, 3, 15, 21, u64(1) << SPAN_CLASS_PATIENT, 2)
	append(&ws.regions, df.Region{first = 0, end = 3})
	active := span_structural_score(&ws)
	testing.expect(t, active.role_order == 1 && !active.passive_found, "active canonical role order")
	testing.expect(t, active.span_tightness == 1 && active.exact_phrase == 1, "active adjacent phrase and tight span")

	clear(&ws.tokens)
	clear(&ws.token_groups)
	clear(&ws.regions)
	append_structural_test_token(&ws, 3, 30, 36, u64(1) << SPAN_CLASS_PATIENT, 2)
	append_structural_test_token(&ws, 4, 37, 39, u64(1) << SPAN_CLASS_AUX, -1)
	append_structural_test_token(&ws, 2, 40, 48, u64(1) << SPAN_CLASS_VERB, 1)
	append_structural_test_token(&ws, 5, 49, 51, u64(1) << SPAN_CLASS_BY, -1)
	append_structural_test_token(&ws, 1, 52, 57, u64(1) << SPAN_CLASS_AGENT, 0)
	append(&ws.regions, df.Region{first = 0, end = 5})
	passive := span_structural_score(&ws)
	testing.expect(t, passive.role_order == 1 && passive.passive_found, "passive correspondence maps to canonical roles")
	testing.expect(t, passive.exact_phrase == 0 && passive.span_tightness > 0, "passive surface order remains distinct from exact phrase")
}

@(test)
test_ring2_to_ring3_short_corpus_smoke :: proc(t: ^testing.T) {
	docs: [3]sw.Weave_Doc_Input
	texts := [3]string{
		"agent approved target.",
		"target was approved by agent.",
		"archive sits by index.",
	}
	for i in 0 ..< len(docs) {
		docs[i].ext_doc_id = u32(100 + i)
		docs[i].acl_mask = max(u64)
		docs[i].fields[BODY_FIELD] = texts[i]
	}

	idx := Span_Index{}
	idx.weave = sw.weave_build_index(docs[:], [sy.MAX_FIELDS]f32{1, 1, 1, 1}, .O_LXQ_Plus)
	defer span_index_destroy(&idx)
	idx.quantum = quantum_sidecar_init()

	st := ph.source_table_init()
	defer ph.source_table_destroy(&st)
	inputs: [3]Span_Doc_Input
	bindings: [3]Span_Source_Binding
	subs: [3]ph.Structural_Substrate
	sc := ph.substrate_scratch_init()
	defer ph.substrate_scratch_destroy(&sc)
	for i in 0 ..< len(docs) {
		inputs[i].index_doc = docs[i]
		rev, _, ok := ph.source_put_revision(&st, ph.Source_Id(i+1), transmute([]u8)texts[i])
		testing.expect(t, ok, "source revision saved")
		h := ph.Text_Handle{rev_id = rev, start_byte = 0, end_byte = u32(len(texts[i]))}
		inputs[i].fields[BODY_FIELD] = h
		subs[i] = ph.structural_substrate_init()
		status := ph.parse_structural_substrate(&st, rev, ph.DEFAULT_CHUNKER_CONFIG, &sc, &subs[i])
		testing.expect(t, status == .Ok, "body structure parsed")
		bindings[i] = Span_Source_Binding{ext_doc_id = docs[i].ext_doc_id, fields = inputs[i].fields, structure = &subs[i]}
	}
	defer {
		for &sub in subs do ph.structural_substrate_destroy(&sub)
	}
	testing.expect(t, quantum_sidecar_build(&idx.weave, &st, inputs[:], &idx.quantum) == .Ok, "sidecar build succeeds")

	ws, init_status := span_workspace_init(3, 3, 256)
	testing.expect(t, init_status == .Ok, "Ring 3 workspace initializes")
	defer span_workspace_destroy(&ws)
	plan := sw.weave_compile_query(&idx.weave, "agent approved target", sw.COV_LINEAR)
	hits := make([dynamic]sy.Scored_Hit, 0, 3)
	baseline_hits := make([dynamic]sy.Scored_Hit, 0, 3)
	direct_hits := make([dynamic]sy.Scored_Hit, 0, 3)
	defer { delete(hits); delete(baseline_hits); delete(direct_hits) }
	ctx := Span_Search_Context{sources = &st, bindings = bindings[:], structures = subs[:]}
	stats := span_search_plan(&idx, &ws, &ctx, &plan, "agent approved target", max(u64), 3, .O_LXQ_Plus, sw.COV_LINEAR, .Group_TAAT, .R3_C, &hits)
	testing.expect(t, len(hits) == 2, "only the two posting-universe witnesses returned")
	testing.expect(t, stats.certificate.scope == .Corpus_Exact && stats.corpus_exact, "small corpus certificate is exact")
	testing.expect(t, stats.structural_load_failures == 0 && stats.spanner_evaluated == 2, "both short candidate texts examined")
	if len(hits) >= 2 do testing.expect(t, hits[0].doc_id == 100 && hits[1].doc_id == 101, "active and passive witnesses outrank unrelated by-control")
	_ = span_search_plan(&idx, &ws, &ctx, &plan, "agent approved target", max(u64), 3, .O_LXQ_Plus, sw.COV_LINEAR, .Group_TAAT, .R3_0, &baseline_hits)
	_, _ = sw.weave_search_text(&idx.weave, &ws.ring2, "agent approved target", max(u64), 3, .O_LXQ_Plus, sw.COV_LINEAR, .Group_TAAT, &direct_hits)
	testing.expect(t, len(baseline_hits) == len(direct_hits), "R3-0 preserves Ring 2 hit count")
	for i in 0 ..< min(len(baseline_hits), len(direct_hits)) {
		testing.expect(t, baseline_hits[i].doc_id == direct_hits[i].doc_id && transmute(u32)baseline_hits[i].score == transmute(u32)direct_hits[i].score, "R3-0 preserves exact Ring 2 score bits and order")
	}
}

@(test)
test_structural_load_keeps_field_boundaries :: proc(t: ^testing.T) {
	doc := sw.Weave_Doc_Input{ext_doc_id = 900, acl_mask = max(u64)}
	doc.fields[0] = "agent."
	doc.fields[BODY_FIELD] = "approved target."
	wi := sw.weave_build_index([]sw.Weave_Doc_Input{doc}, [sy.MAX_FIELDS]f32{1, 1, 1, 1}, .O_LXQ_Plus)
	defer sw.weave_index_destroy(&wi)

	st := ph.source_table_init()
	defer ph.source_table_destroy(&st)
	meta_rev, _, meta_ok := ph.source_put_revision(&st, ph.Source_Id(901), transmute([]u8)doc.fields[0])
	body_rev, _, body_ok := ph.source_put_revision(&st, ph.Source_Id(902), transmute([]u8)doc.fields[BODY_FIELD])
	testing.expect(t, meta_ok && body_ok, "field revisions retained")
	meta := ph.Text_Handle{rev_id = meta_rev, start_byte = 0, end_byte = u32(len(doc.fields[0]))}
	body := ph.Text_Handle{rev_id = body_rev, start_byte = 0, end_byte = u32(len(doc.fields[BODY_FIELD]))}

	sc := ph.substrate_scratch_init()
	defer ph.substrate_scratch_destroy(&sc)
	structures: [2]ph.Structural_Substrate
	structures[0] = ph.structural_substrate_init()
	structures[1] = ph.structural_substrate_init()
	defer {
		for &sub in structures do ph.structural_substrate_destroy(&sub)
	}
	testing.expect(t, ph.parse_structural_substrate(&st, meta_rev, ph.DEFAULT_CHUNKER_CONFIG, &sc, &structures[0]) == .Ok, "metadata structure parsed")
	testing.expect(t, ph.parse_structural_substrate(&st, body_rev, ph.DEFAULT_CHUNKER_CONFIG, &sc, &structures[1]) == .Ok, "body structure parsed")

	binding := Span_Source_Binding{ext_doc_id = 900}
	binding.fields[0] = meta
	binding.fields[BODY_FIELD] = body
	binding.field_structures[0] = &structures[0]
	binding.field_structures[BODY_FIELD] = &structures[1]
	ctx := Span_Search_Context{sources = &st, bindings = []Span_Source_Binding{binding}}
	ws, status := span_workspace_init(1, 1, 32)
	testing.expect(t, status == .Ok, "workspace initialized")
	defer span_workspace_destroy(&ws)
	plan := sw.weave_compile_query(&wi, "agent approved target", sw.COV_LINEAR)
	ok := span_load_selected_text(&ws, &wi, &st, &binding, nil, {}, &plan, "agent approved target")
	testing.expect(t, ok && len(ws.tokens) == 3, "metadata and body tokens are both available")
	testing.expect(t, len(ws.regions) == 2, "field/sentence boundaries remain distinct regions")
	_ = ctx
}


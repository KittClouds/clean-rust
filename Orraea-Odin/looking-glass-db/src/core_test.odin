package looking_glass_db

import "core:testing"
import cbwa "../../cbwa-v2/src"
import mn "../../mnemosyne-bc01/src"
import th "../../thist-space/src"

@(test)
test_three_coordinates_remain_independent :: proc(t: ^testing.T) {
	a := Three_Coordinate_State{
		continuation = Continuation_Fiber{cluster_id = 7, posterior = {5, 14}, probability = {5*Q40_ONE/14, 5*Q40_ONE/14}},
		viability = .Viable,
		directed = {cost_lower = 5, cost_upper = 5, valid_from_tick = 2, next_change_tick = 9, reachable = true},
	}
	b := a
	b.continuation.posterior = Exact_Rational{9, 14}
	b.continuation.probability = Q40_Probability_Interval{lo = 9*Q40_ONE/14, hi = 9*Q40_ONE/14}
	testing.expect(t, three_coordinate_valid(a) && three_coordinate_valid(b), "each coordinate state validates")
	testing.expect(t, a.viability == b.viability && a.directed.cost_lower == b.directed.cost_lower, "same survival and cost do not merge distinct posteriors")
	testing.expect(t, a.continuation.posterior.num != b.continuation.posterior.num, "exact histories remain distinct")
	testing.expect(t, !vantage_contains_tick(2, 9, 9) && vantage_contains_tick(2, 9, 8), "validity uses a half-open interval")
}

@(test)
test_exact_rat128_history_factor_separation :: proc(t: ^testing.T) {
	p_a1, a1_ok := exact_observe(mn.Rat128{1, 2}, 1)
	p_a2, a2_ok := exact_transition(p_a1)
	p_a, a3_ok := exact_observe(p_a2, 0)
	q_a, pred_a_ok := exact_predict(p_a)
	p_b1, b1_ok := exact_observe(mn.Rat128{1, 2}, 0)
	p_b2, b2_ok := exact_transition(p_b1)
	p_b, b3_ok := exact_observe(p_b2, 1)
	q_b, pred_b_ok := exact_predict(p_b)
	p_r1, r1_ok := exact_observe(mn.Rat128{1, 2}, 0)
	p_r, r2_ok := exact_transition(p_r1)
	q_retracted, pred_retracted_ok := exact_predict(p_r)
	testing.expect(t, a1_ok && a2_ok && a3_ok && b1_ok && b2_ok && b3_ok && r1_ok && r2_ok && pred_a_ok && pred_b_ok && pred_retracted_ok,
		"exact transitions complete without floating point")
	testing.expect(t, mn.rat_equal(p_a, mn.Rat128{5, 14}) && mn.rat_equal(p_b, mn.Rat128{9, 14}), "coupled histories with the same counts keep distinct exact posteriors")
	testing.expect(t, mn.rat_equal(q_a, mn.Rat128{13, 28}) && mn.rat_equal(q_b, mn.Rat128{15, 28}) && mn.rat_equal(q_retracted, mn.Rat128{15, 32}),
		"next-component predictions and retraction replay match the exact Rat128 oracle")
}

@(test)
test_directed_lawvere_cost_and_window :: proc(t: ^testing.T) {
	radius := cbwa.Irreversibility_Radius{undo_cost = 3, undo_window_ticks = 8}
	arcs := [4]Directed_Arc{
		{from = 0, to = 1, base_cost = 2, valid_from_tick = 0, next_change_tick = 20, radius = radius, committed_tick = 0, requires_undo = true},
		{from = 1, to = 2, base_cost = 1, valid_from_tick = 0, next_change_tick = 20},
		{from = 2, to = 1, base_cost = 4, valid_from_tick = 0, next_change_tick = 20},
		{from = 1, to = 0, base_cost = 1, valid_from_tick = 0, next_change_tick = 20},
	}
	distance: [3]u64
	window: [3]u64
	settled: [3]bool
	forward := lawvere_shortest_path(3, arcs[:], 0, 2, 2, distance[:], window[:], settled[:])
	backward := lawvere_shortest_path(3, arcs[:], 2, 0, 2, distance[:], window[:], settled[:])
	testing.expect(t, forward.status == .Ok && forward.cost == 6, "forward path cost includes CBWA undo cost")
	testing.expect(t, backward.status == .Ok && backward.cost == 5, "reverse path uses its own directed arcs")
	testing.expect(t, forward.cost != backward.cost, "distance is genuinely asymmetric")
	outside := lawvere_shortest_path(3, arcs[:], 0, 2, 8, distance[:], window[:], settled[:])
	testing.expect(t, outside.status == .Unreachable, "expired undo window fails closed")
}

@(test)
test_directed_quotient_blocks_cost_window_and_transition_labels :: proc(t: ^testing.T) {
	unsafe := [2]Directed_Quotient_Item{
		{block_id = 0, key = {transition_class = 1, undo_cost_class = 1, remaining_window_class = 1, transition_signature = 11}},
		{block_id = 0, key = {transition_class = 1, undo_cost_class = 2, remaining_window_class = 3, transition_signature = 11}},
	}
	refined := [2]Directed_Quotient_Item{
		{block_id = 0, key = {transition_class = 1, undo_cost_class = 1, remaining_window_class = 1, transition_signature = 11}},
		{block_id = 1, key = {transition_class = 1, undo_cost_class = 2, remaining_window_class = 3, transition_signature = 11}},
	}
	testing.expect(t, !directed_quotient_labels_compatible(unsafe[:]), "same block with different undo/window classes is rejected")
	testing.expect(t, directed_quotient_labels_compatible(refined[:]), "label-refined blocks pass the quotient guard")
	testing.expect(t, directed_group_lower_bound(9, 5) == 14, "directed group bound composes outbound minima")
}

@(test)
test_cbwa_disclosure_preview_keeps_secret_check_and_cas :: proc(t: ^testing.T) {
	state := cbwa.cond_state_init(2)
	defer cbwa.cond_state_destroy(&state)
	x, y := cbwa.f_var(&state, 0), cbwa.f_var(&state, 1)
	not_x, not_y := cbwa.f_not(&state, x), cbwa.f_not(&state, y)
	and_xy := cbwa.f_and(&state, x, y)
	event_a := cbwa.f_not(&state, and_xy)
	event_b := cbwa.f_or(&state, and_xy, cbwa.f_and(&state, not_x, not_y))
	secret := cbwa.f_or(&state, cbwa.f_and(&state, x, not_y), cbwa.f_and(&state, not_x, y))
	events := [2]cbwa.Cbwa_Event{
		{id = 0, r_mask = 1, clock = cbwa.Causal_Clock{history_generation = 0}},
		{id = 1, r_mask = 2, clock = cbwa.Causal_Clock{history_generation = 0}},
	}
	ledger := cbwa.other_mind_ledger_init()
	defer cbwa.other_mind_ledger_destroy(&ledger)
	first := cbwa.other_mind_disclose_minimal(&ledger, events[:], 77, 0, 1, 0)
	second := cbwa.other_mind_disclose_minimal(&ledger, events[:], 77, 1, 2, 1)
	testing.expect(t, first.status == .Disclosed && second.status == .Disclosed, "CBWA event-read attestations are created")
	features := [2]cbwa.Formula_Id{cbwa.Formula_Id(event_a), cbwa.Formula_Id(event_b)}
	secrets := [1]cbwa.Formula_Id{cbwa.Formula_Id(secret)}
	obs_a := [1]cbwa.Disclosure_Observation{{event_id = 0, feature_bit = 0, value = true}}
	obs_b := [1]cbwa.Disclosure_Observation{{event_id = 1, feature_bit = 1, value = true}}
	belief := cbwa.observer_belief_init(77, cbwa.Formula_Id(cbwa.f_true()), 0)
	preview_a := disclosure_preview(&state, &ledger, events[:], &belief, obs_a[:], features[:], secrets[:])
	testing.expect(t, preview_a.status == .Ok && disclosure_commit(&belief, preview_a), "safe first disclosure passes preview and explicit CAS")
	preview_b := disclosure_preview(&state, &ledger, events[:], &belief, obs_b[:], features[:], secrets[:])
	testing.expect(t, preview_b.status == .Secret_Disclosure_Blocked && belief.revision == 1, "second chained disclosure cannot reveal protected secret")
}

@(test)
test_cbwa_missing_distinction_witness_keeps_history_provenance :: proc(t: ^testing.T) {
	state := cbwa.cond_state_init(2)
	defer cbwa.cond_state_destroy(&state)
	success := cbwa.Observed_Outcome{sample_id = 501, source_id = 7, state_bits = 1, observed_mask = 3, outcome = true,
		observed_signature_hash = 0x1122334455667788, gen_id = 9, causal_height = 4, history_digest = 700}
	counterexample := cbwa.Observed_Outcome{sample_id = 502, source_id = 8, state_bits = 1, observed_mask = 3, outcome = false,
		observed_signature_hash = 0x1122334455667788, gen_id = 9, causal_height = 12, history_digest = 900}
	vars := [2]u16{0, 1}
	bits := [2]u8{0, 1}
	results := [1]cbwa.Observed_Outcome{success}
	synth := missing_distinction_synthesis(&state, vars[:], bits[:], results[:], counterexample, 3)
	testing.expect(t, synth.status == .Missing_Distinction, "CBWA identifies missing present-state distinction")
	testing.expect(t, synth.witness.origin_class == .Historical_Continuation_Divergence && synth.witness.history_digest_a == 700 && synth.witness.history_digest_b == 900,
		"history-aware witness preserves both provenance digests")
}

@(test)
test_mnemosyne_cold_h_a009_4096b_read_and_retraction_overlay :: proc(t: ^testing.T) {
	path := "C:/code land/clean-rust/experiments/mnemosyne-bc01/attempts/a009/formal-run-02/cold-H/layout-4096B/cold_H.bin"
	session, open_status := cold_h_session_open(path, 2, nil)
	if open_status != .Ok {
		testing.expect(t, false, "pinned non-reserved 4096B Cold-H fixture opens")
		return
	}
	defer cold_h_session_close(&session)
	cursor := u64(session.reader.header.record_count)
	testing.expect(t, session.reader.header.payload_chunk_cap == 4096 && cursor == 1050,
		"fixture is the expected 4096B 1000-observation 50-retraction stream")
	testing.expect(t, cold_h_sync_overlay(&session, cursor) == .Ok, "MNEMOSYNE reader verifies and overlays the full prefix")
	visible, hidden, markers: u32
	seq_by_item := make([]u64, 1050, context.temp_allocator)
	defer delete(seq_by_item, context.temp_allocator)
	for &seq in seq_by_item do seq = max(u64)
	first_item_id := i32(-1)
	for seq in u64(0)..<cursor {
		record, result := cold_h_read_at_vantage(&session, seq, cursor)
		switch result {
		case .Visible_Observation: visible += 1
		case .Retracted_Observation: hidden += 1
		case .Retraction_Marker: markers += 1
		case .Out_Of_Vantage, .Failure: testing.expect(t, false, "every fixture record resolves through the overlay")
		}
		if record.kind == mn.OBSERVATION_KIND && record.item_id < u32(len(seq_by_item)) {
			seq_by_item[int(record.item_id)] = seq
			if first_item_id < 0 do first_item_id = i32(record.item_id)
		}
		_ = record
	}
	testing.expect(t, visible == 950 && hidden == 50 && markers == 50,
		"exact active view preserves 950 observations and 50 retraction markers")
	testing.expect(t, session.reader.telemetry.query_sha_checks > 0, "Cold-H reads pass through the pinned digest verifier")
	// Exercise the real Thist builder and grouped Pathfinder against three records
	// from the frozen Cold-H fixture. The slot map keeps Thist's result IDs aligned
	// with the fixture's item IDs without claiming a corpus-scale skip measurement.
	candidate_seq_by_slot: [3]u64
	candidate_count := 0
	for item_id in 0 ..< len(seq_by_item) {
		if seq_by_item[item_id] != max(u64) && candidate_count < len(candidate_seq_by_slot) {
			candidate_seq_by_slot[candidate_count] = seq_by_item[item_id]
			candidate_count += 1
		}
	}
	testing.expect(t, candidate_count == len(candidate_seq_by_slot) && first_item_id >= 0,
		"fixture supplies three observed items for the Thist candidate fixture")
	tree: th.Forest
	forest_status := th.forest_init(&tree, 2, 1.0, 4)
	if forest_status != .None {
		testing.expect(t, false, "small Thist forest initializes")
		return
	}
	defer th.forest_destroy(&tree)
	root, root_status := th.forest_add_root(&tree)
	query_nodes: [3]i32
	branch_lengths := [3]f64{0.1, 2.0, 3.0}
	branch_dirs: [3]th.Dir
	branch_dirs[0][0] = 1
	branch_dirs[1][1] = 1
	branch_dirs[2][0] = -1
	branches_ok := root_status == .None
	for i in 0 ..< len(query_nodes) {
		branch_node, branch_status := th.forest_add_child(&tree, root, branch_lengths[i], branch_dirs[i], th.rot_identity())
		query_nodes[i] = branch_node
		if branch_status != .None do branches_ok = false
	}
	testing.expect(t, branches_ok && th.forest_rebuild_euler(&tree), "Thist fixture forest and Euler index build")
	depth_rates := [2]f64{0.5, 1.0}
	pathfinder: th.Pathfinder
	pf_status := th.pf_init_tree(&pathfinder, &tree, 1.0, depth_rates[:])
	testing.expect(t, pf_status == .None, "Thist grouped Pathfinder initializes")
	semantics: [3]th.Group_Semantic
	for &semantic in semantics do semantic[0] = 1
	query_semantic: th.Group_Semantic
	query_semantic[0] = 1
	cells, cells_status := th.build_product_cells(&pathfinder, query_nodes[:], semantics[:], 3, 1)
	if cells_status != .None {
		testing.expect(t, false, "Thist product cells build for real fixture candidates")
		return
	}
	defer th.group_cells_destroy(&cells)
	workspace := new(th.Group_Search_Workspace, context.temp_allocator)
	if workspace == nil { testing.expect(t, false, "Thist search workspace allocates off stack"); return }
	defer free(workspace, context.temp_allocator)
	hot := th.pathfinder_search_grouped_topk(&pathfinder, &cells, query_nodes[:], semantics[:], query_nodes[0],
		&query_semantic, 1, th.Group_Search_Options{best_first = true, exact_floor = true, use_dual = true}, workspace)
	testing.expect(t, hot.ok && hot.count == 1 && hot.ids[0] == 0,
		"actual Thist grouped top-k result supplies the candidate to the Cold-H adapter")
	_, no_read := cold_h_boundary_read_for_candidate(&session, hot, 0, candidate_seq_by_slot[:], cursor,
		mn.Prob_Interval{lo = mn.Q40_ONE, hi = mn.Q40_ONE}, mn.Q40_ONE/2)
	testing.expect(t, no_read.status == .No_Read_Safe && no_read.reader_calls == 0,
		"a safely separated Thist hot candidate leaves Cold-H untouched")
	_, boundary := cold_h_boundary_read_for_candidate(&session, hot, 0, candidate_seq_by_slot[:], cursor,
		mn.Prob_Interval{lo = mn.Q40_ONE/2, hi = mn.Q40_ONE/2}, mn.Q40_ONE/2)
	testing.expect(t, boundary.status == .Cold_H_Resolved && boundary.reader_calls == 1 &&
		boundary.groups_skipped == u32(hot.groups_skipped) && boundary.items_skipped == u32(hot.items_skipped),
		"only a Q40 boundary candidate pulls and resolves its Cold-H chunk")
	exact := cold_h_exact_stream(&session)
	testing.expect(t, exact.status == .Ok && exact.full_replay_matches, "exact Cold-H Rat128 stream matches a fresh full prefix replay")
	testing.expect(t, exact.observations == 1000 && exact.retractions == 50 && exact.reconstitutions == 50,
		"exact stream processes all 1000 observations and 50 idempotent-overlay retractions")
	q40 := mn.q40_cold_h_stream_probe(path, 16, 512)
	testing.expect(t, q40.status == .Ok && q40.observations == 1000 && q40.retractions == 50 &&
		q40.ambiguous_reconstitutions > 0 && q40.retraction_reconstitutions == 50 && q40.warm_query_allocations == 0,
		"the frozen MNEMOSYNE Q40 stream also passes its full reconstitution and zero-allocation gate")
}

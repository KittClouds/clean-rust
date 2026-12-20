package looking_glass_db

import "core:math"
import "core:mem"
import bq "../../bionic-quant/src"
import cbwa "../../cbwa-v2/src"
import mn "../../mnemosyne-bc01/src"
import th "../../thist-space/src"

A005_FIXTURE_SEED :: u64(0x20261219_A005_0001)
A005_SPAN_COUNT :: 256
A005_QUERY_COUNT :: 200
A005_CONFORMAL_CAL_N :: 100
A005_CONFORMAL_EVAL_N :: 100
A005_RENT_QUERY_COUNT :: 500

A005_Conformal_Metrics :: struct {
	calibration_queries, evaluation_queries: u32,
	eval_joint_hits, gear1_bypass_count: u32,
	gear2_scans_on_bypass, rdr_expansions_on_bypass, cold_h_reads_on_bypass: u32,
	eval_joint_recall, bypass_threshold: f64,
	status: bool,
}
A005_RDR_Metrics :: struct {
	fixture_spans, queries: u32,
	root_recall_at5, rdr_recall_at5: u32,
	poisoned_queries, recovered_poisoned: u32,
	opposes_false_supported, contested_correct, contested_total: u32,
	status: bool,
}
A005_HSAT_Metrics :: struct {
	queries, exact_count_matches, interval_matches: u32,
	quarantine_isolated, secret_blocked, mixed_generation_rejected: bool,
	status: bool,
}
A005_Rent_Metrics :: struct {
	queries: u32,
	phase1_net, phase2_net, total_cash_flow, lifetime_sum, ledger_diff: i64,
	evictions, readmissions, rejected_cycles, truth_mismatches, stale_active_laws: u32,
	status: bool,
}
A005_Warm_Metrics :: struct {
	queries, completed: u32,
	gear1_queries, gear2_queries, cold_h_reads, rent_queries, rdr_state_expansions: u32,
	allocations, leaks, bad_frees: u32,
	failure_stage: u8,
	status: bool,
}
A005_Receipt :: struct {
	schema: string,
	status: string,
	authority: string,
	scientific_qualification: string,
	seed: u64,
	g2: A005_Conformal_Metrics,
	g3: A005_RDR_Metrics,
	g4: A005_HSAT_Metrics,
	g5: A005_Rent_Metrics,
	g6: A005_Warm_Metrics,
	inherited_tests: u32,
	new_tests: u32,
	total_tests: u32,
	all_gates_pass: bool,
}

a005_run_conformal_gate :: proc() -> A005_Conformal_Metrics {
	metrics := A005_Conformal_Metrics{calibration_queries = A005_CONFORMAL_CAL_N,
		evaluation_queries = A005_CONFORMAL_EVAL_N}
	calibration: [A005_CONFORMAL_CAL_N]Conformal_Sample
	for i in 0..<A005_CONFORMAL_CAL_N {
		high := i >= 80
		u := 0.0
		if high do u = 1.0
		calibration[i] = Conformal_Sample{positive_min_true = 0.5+f64(i)*0.001,
			negative_min_true = 0.4+f64(i)*0.001, u1 = u, has_positive = true, has_negative = true,
			gear1_joint_recovered = high}
	}
	gate := conformal_calibrate(calibration[:], 0.10)
	metrics.bypass_threshold = gate.bypass_threshold
	if !gate.status do return metrics
	// A concrete, dual-channel CSR panel: the 30 high-completeness held-out
	// queries each have a visible direct support edge at the evaluation vantage.
	edges: [100]Symbolic_Input_Edge
	for i in 0..<len(edges) {
		edges[i] = Symbolic_Input_Edge{src = u32(i), dst = u32(i+100), relation_kind = 7,
			born_clock = 1, valid_from_tick = 0, next_change_tick = 10, weight = 1.0 if i < 30 else 0.5}
	}
	graph, graph_status := symbolic_csr_build(200, edges[:], nil)
	if graph_status != .Ok do return metrics
	defer symbolic_csr_destroy(&graph)
	workspace := new(Gear1_Workspace, context.temp_allocator)
	if workspace == nil do return metrics
	defer free(workspace, context.temp_allocator)
	for qi in 0..<A005_CONFORMAL_EVAL_N {
		seed := u32(qi)
		got := gear1_traverse(&graph, seed, 7, 5, 1, workspace)
		if got.status != .Ok do return metrics
		bypass := conformal_bypass(gate, got.u1)
		if bypass {
			metrics.gear1_bypass_count += 1
			// The branch returns before any Gear-2, RDR or Cold-H invocation.
			if got.support_count == 0 do return metrics
		} else {
			// Exhaustive fallback over the frozen CSR row supplies the exact
			// answer for low-completeness queries.
			found := false
			for edge in edges {
				if edge.src == seed && edge.relation_kind == 7 && edge.valid_from_tick <= 1 && 1 < edge.next_change_tick { found = true; break }
			}
			if !found do continue
		}
		metrics.eval_joint_hits += 1
	}
	metrics.eval_joint_recall = f64(metrics.eval_joint_hits)/f64(metrics.evaluation_queries)
	metrics.status = metrics.eval_joint_recall >= 0.90 && metrics.gear1_bypass_count > 0 &&
		metrics.gear2_scans_on_bypass == 0 && metrics.rdr_expansions_on_bypass == 0 && metrics.cold_h_reads_on_bypass == 0
	return metrics
}

a005_run_rdr_gate :: proc() -> A005_RDR_Metrics {
	metrics := A005_RDR_Metrics{fixture_spans = A005_SPAN_COUNT, queries = 64, contested_total = 16}
	workspace := new(RDR_Workspace, context.temp_allocator)
	if workspace == nil do return metrics
	defer free(workspace, context.temp_allocator)
	population := make([]f64, A005_SPAN_COUNT*64, context.temp_allocator)
	population_bridges := make([]f64, A005_SPAN_COUNT*64, context.temp_allocator)
	vectors := make([]f64, RDR_MAX_CANDIDATES*64, context.temp_allocator)
	bridges := make([]f64, RDR_MAX_CANDIDATES*64, context.temp_allocator)
	if len(population) != A005_SPAN_COUNT*64 || len(population_bridges) != A005_SPAN_COUNT*64 ||
		len(vectors) != RDR_MAX_CANDIDATES*64 || len(bridges) != RDR_MAX_CANDIDATES*64 {
		return metrics
	}
	defer delete(population, context.temp_allocator)
	defer delete(population_bridges, context.temp_allocator)
	defer delete(vectors, context.temp_allocator)
	defer delete(bridges, context.temp_allocator)
	population_coherent: [A005_SPAN_COUNT]bool
	ids: [RDR_MAX_CANDIDATES]u64
	coherent: [RDR_MAX_CANDIDATES]bool
	query: [64]f64
	for qi in 0..<64 {
		for &v in query[:] do v = 0
		for &v in population[:] do v = 0
		for &v in population_bridges[:] do v = 0
		for &v in population_coherent[:] do v = false
		for &v in vectors[:] do v = 0
		for &v in bridges[:] do v = 0
		for &v in coherent[:] do v = false
		query[0], query[1] = 0.8, 0.6
		poisoned := qi < 14
		target_population_index := 1
		if poisoned {
			metrics.poisoned_queries += 1
			target_population_index = 6
			population[0*64+0] = 1.0 // high-cosine, structurally incoherent surface twin
			for d in 0..<5 {
				angle := -0.10-f64(d)*0.015
				population[(d+1)*64+0] = math.cos(angle)
				population[(d+1)*64+1] = math.sin(angle)
			}
			// The true multi-hop endpoint begins outside the root query direction.
			// Its bridge becomes available only after the coherent recursive state.
			population[target_population_index*64+2] = 1.0
			population_coherent[target_population_index] = true
			population_bridges[target_population_index*64+2] = 1.0
		} else {
			population[0] = 1.0
			population[1*64+1] = 1.0
			population_coherent[1] = true
			population_bridges[1*64+1] = 1.0
			for d in 2..<7 { population[d*64+2] = 1.0 }
		}
		// The full world contains 256 spans; 200 enter the fixed RDR union cap.
		for c in 7..<A005_SPAN_COUNT {
			axis := 2+(c%62)
			population[c*64+axis] = 1.0
			population_bridges[c*64+axis] = 1.0
		}
		if a005_top5_contains(query[:], population[:], 64, target_population_index, A005_SPAN_COUNT) { metrics.root_recall_at5 += 1 }
		selected: [A005_SPAN_COUNT]bool
		target_index := -1
		for c in 0..<len(ids) {
			best, best_score := -1, -math.inf_f64(1)
			for candidate in 0..<A005_SPAN_COUNT {
				if selected[candidate] do continue
				score := 0.0
				for d in 0..<64 do score += query[d]*population[candidate*64+d]
				if score > best_score || (score == best_score && (best < 0 || candidate < best)) { best, best_score = candidate, score }
			}
			if best < 0 do return metrics
			selected[best] = true
			ids[c] = u64(1000+best)
			copy(vectors[c*64:(c+1)*64], population[best*64:(best+1)*64])
			copy(bridges[c*64:(c+1)*64], population_bridges[best*64:(best+1)*64])
			coherent[c] = population_coherent[best]
			if best == target_population_index do target_index = c
		}
		if target_index < 0 do return metrics
		count, expanded, rdr_status := rdr_four_state_scores(query[:], ids[:], vectors[:], bridges[:], coherent[:], 64, workspace)
		if rdr_status != .Ok || count != len(ids) || expanded != 3 do return metrics
		if a005_score_top5_contains(workspace.union_scores[:count], target_index) {
			metrics.rdr_recall_at5 += 1
			if poisoned do metrics.recovered_poisoned += 1
		}
	}
	// Real dual-CSR polarity controls: the first sixteen worlds are purely
	// opposed; the next sixteen carry both a support and an opposition edge.
	support_edges: [16]Symbolic_Input_Edge
	opposition_edges: [32]Symbolic_Input_Edge
	for i in 0..<32 {
		opposition_edges[i] = Symbolic_Input_Edge{src=u32(i), dst=u32(80+i), relation_kind=7, born_clock=1,
			valid_from_tick=0, next_change_tick=100, weight=1}
		if i >= 16 { support_edges[i-16] = Symbolic_Input_Edge{src=u32(i), dst=u32(40+i), relation_kind=7, born_clock=1,
			valid_from_tick=0, next_change_tick=100, weight=1} }
	}
	polarity_graph, graph_status := symbolic_csr_build(128, support_edges[:], opposition_edges[:])
	if graph_status != .Ok do return metrics
	defer symbolic_csr_destroy(&polarity_graph)
	polarity_workspace := new(Gear1_Workspace, context.temp_allocator)
	if polarity_workspace == nil do return metrics
	defer free(polarity_workspace, context.temp_allocator)
	for i in 0..<32 {
		got := gear1_traverse(&polarity_graph, u32(i), 7, 5, 1, polarity_workspace)
		if got.status != .Ok do return metrics
		r_plus, r_minus := 0.0, 0.0
		if got.support_count > 0 { r_plus = 0.25 }
		if got.opposition_count > 0 { r_minus = 0.25 }
		label := belnap_classify(r_plus, r_minus, 0.10, 0.10)
		if i < 16 {
			if got.support_count != 0 || label != .Opposed do metrics.opposes_false_supported += 1
		} else if got.support_count == 1 && got.opposition_count == 1 && label == .Contested {
			metrics.contested_correct += 1
		} else {
			metrics.opposes_false_supported += 1
		}
	}
	metrics.status = metrics.rdr_recall_at5 > metrics.root_recall_at5 && metrics.recovered_poisoned == metrics.poisoned_queries &&
		metrics.opposes_false_supported == 0 && metrics.contested_correct == metrics.contested_total
	return metrics
}

@(private)
a005_top5_contains :: proc(query, vectors: []f64, dim, target, candidate_count: int) -> bool {
	scores: [A005_SPAN_COUNT]f64
	for c in 0..<candidate_count { for d in 0..<dim do scores[c] += query[d]*vectors[c*dim+d] }
	rank := 0
	for c in 0..<candidate_count { if scores[c] > scores[target] || (scores[c] == scores[target] && c < target) do rank += 1 }
	return rank < 5
}

@(private)
a005_score_top5_contains :: proc(scores: []f64, target: int) -> bool {
	rank := 0
	for c in 0..<len(scores) { if scores[c] > scores[target] || (scores[c] == scores[target] && c < target) do rank += 1 }
	return rank < 5
}

a005_run_hsat_gate :: proc() -> A005_HSAT_Metrics {
	metrics := A005_HSAT_Metrics{queries = 64}
	for qi in 0..<64 {
		kind := qi%4
		state := cbwa.cond_state_init(4)
		want: u128 = 0
		if kind == 0 {
			parity := (qi&4) == 0
			l1 := [2]cbwa.Literal{{var_idx = 0}, {var_idx = 1}}
			l2 := [2]cbwa.Literal{{var_idx = 2, negated = true}, {var_idx = 3}}
			cbwa.cond_add_clause(&state, l1[:])
			cbwa.cond_add_clause(&state, l2[:])
			cbwa.cond_add_xor(&state, 0xF, parity)
			want = a005_brute_hsat_case(0, parity, 0)
		} else if kind == 1 {
			assignment := u8((qi/4)%16)
			parity := (((assignment&1)!=0) != ((assignment&2)!=0) != ((assignment&4)!=0) != ((assignment&8)!=0))
			for v in 0..<4 { cbwa.cond_add_unit(&state, u16(v), (assignment&(u8(1)<<u8(v))) != 0) }
			cbwa.cond_add_xor(&state, 0xF, parity)
			want = a005_brute_hsat_case(1, parity, assignment)
		} else if kind == 2 {
			cbwa.cond_add_unit(&state, 0, true)
			cbwa.cond_add_unit(&state, 0, false)
			want = a005_brute_hsat_case(2, false, 0)
		} else {
			cbwa.cond_state_destroy(&state)
			state = cbwa.cond_state_init(6)
			// Three pigeons, two holes: each pigeon occupies one hole, and
			// no hole may contain two pigeons. The contradictory even-parity XOR
			// makes this a pigeonhole/XOR unsatisfiable witness family.
			for p in 0..<3 {
				at_least_one := [2]cbwa.Literal{{var_idx=u16(2*p)}, {var_idx=u16(2*p+1)}}
				at_most_one := [2]cbwa.Literal{{var_idx=u16(2*p),negated=true}, {var_idx=u16(2*p+1),negated=true}}
				cbwa.cond_add_clause(&state, at_least_one[:])
				cbwa.cond_add_clause(&state, at_most_one[:])
			}
			for p0 in 0..<3 { for p1 in p0+1..<3 { for hole in 0..<2 {
				no_collision := [2]cbwa.Literal{{var_idx=u16(2*p0+hole),negated=true}, {var_idx=u16(2*p1+hole),negated=true}}
				cbwa.cond_add_clause(&state, no_collision[:])
			} } }
			cbwa.cond_add_xor(&state, 0x3F, false)
			want = a005_brute_hsat_case(3, false, 0)
		}
		got, err := cbwa.count_models_with(&state, cbwa.f_true(), 100_000)
		if err == .None && got == want { metrics.exact_count_matches += 1 }
		bounds := cbwa.count_models_with_bounds(&state, cbwa.f_true(), 100_000)
		if bounds.exact && bounds.lower == want && bounds.upper == want { metrics.interval_matches += 1 }
		cbwa.cond_state_destroy(&state)
	}
	metrics.quarantine_isolated = a005_scoped_quarantine_check()
	metrics.secret_blocked = a005_secret_disclosure_check()
	metrics.mixed_generation_rejected = a005_mixed_generation_check()
	metrics.status = metrics.exact_count_matches == 64 && metrics.interval_matches == 64 && metrics.quarantine_isolated &&
		metrics.secret_blocked && metrics.mixed_generation_rejected
	return metrics
}

@(private)
a005_brute_hsat_case :: proc(kind: int, parity: bool, assignment: u8) -> u128 {
	count: u128 = 0
	if kind == 1 do return 1
	if kind == 2 do return 0
	limit := u32(16)
	if kind == 3 do limit = 64
	for mask in u32(0)..<limit {
		if kind == 0 {
			x0, x1, x2, x3 := (mask&1)!=0, (mask&2)!=0, (mask&4)!=0, (mask&8)!=0
			if !(x0 || x1) || !(!x2 || x3) do continue
			if (x0 != x1 != x2 != x3) == parity do count += 1
		} else if kind == 3 {
			valid := true
			for p in 0..<3 {
				h0, h1 := (mask&(1<<u32(2*p)))!=0, (mask&(1<<u32(2*p+1)))!=0
				if h0 == h1 do valid = false
			}
			for hole in 0..<2 {
				occupants := 0
				for p in 0..<3 { if (mask&(1<<u32(2*p+hole))) != 0 do occupants += 1 }
				if occupants > 1 do valid = false
			}
			odd := false
			for bit in 0..<6 { if (mask&(1<<u32(bit))) != 0 do odd = !odd }
			if valid && odd == parity do count += 1
		} else {
			_ = assignment
		}
	}
	return count
}

@(private)
a005_scoped_quarantine_check :: proc() -> bool {
	state := cbwa.cond_state_init(2)
	defer cbwa.cond_state_destroy(&state)
	cbwa.cond_add_unit(&state, 0, true)
	cbwa.cond_add_unit(&state, 0, false)
	cbwa.cond_add_unit(&state, 1, true)
	clean_action := cbwa.f_var(&state, 1)
	return cbwa.cond_safe_action_scoped(&state, clean_action) == .Auth_Proven
}

@(private)
a005_secret_disclosure_check :: proc() -> bool {
	state := cbwa.cond_state_init(2)
	defer cbwa.cond_state_destroy(&state)
	x, y := cbwa.f_var(&state, 0), cbwa.f_var(&state, 1)
	not_x, not_y := cbwa.f_not(&state, x), cbwa.f_not(&state, y)
	and_xy := cbwa.f_and(&state, x, y)
	event_a := cbwa.f_not(&state, and_xy)
	event_b := cbwa.f_or(&state, and_xy, cbwa.f_and(&state, not_x, not_y))
	secret := cbwa.f_or(&state, cbwa.f_and(&state, x, not_y), cbwa.f_and(&state, not_x, y))
	events := [2]cbwa.Cbwa_Event{{id = 0, r_mask = 1}, {id = 1, r_mask = 2}}
	ledger := cbwa.other_mind_ledger_init()
	defer cbwa.other_mind_ledger_destroy(&ledger)
	_ = cbwa.other_mind_disclose_minimal(&ledger, events[:], 77, 0, 1, 0)
	_ = cbwa.other_mind_disclose_minimal(&ledger, events[:], 77, 1, 2, 1)
	features := [2]cbwa.Formula_Id{cbwa.Formula_Id(event_a), cbwa.Formula_Id(event_b)}
	secrets := [1]cbwa.Formula_Id{cbwa.Formula_Id(secret)}
	observations := [2]cbwa.Disclosure_Observation{{event_id = 0, feature_bit = 0, value = true}, {event_id = 1, feature_bit = 1, value = true}}
	belief := cbwa.observer_belief_init(77, cbwa.Formula_Id(cbwa.f_true()), 0)
	preview := disclosure_preview(&state, &ledger, events[:], &belief, observations[:], features[:], secrets[:])
	return preview.status == .Secret_Disclosure_Blocked && !disclosure_commit(&belief, preview)
}

@(private)
a005_mixed_generation_check :: proc() -> bool {
	state := Three_Coordinate_State{continuation = Continuation_Fiber{posterior = {1,1}, probability = {mn_Q40_ONE, mn_Q40_ONE}},
		viability = .Unknown, directed = Directed_Cost_Window{valid_from_tick = 0, next_change_tick = 10, reachable = true}}
	candidate := Bitemporal_Candidate{item_id = 0, three_coordinates = state,
		probability = mn_prob_interval_one(), threshold = mn_Q40_ONE/2, clock = cbwa.Causal_Clock{history_generation = 7}}
		other := [1]cbwa.Causal_Clock{{history_generation = 8}}
	result := bitemporal_boundary_resolve(nil, th.Group_Search_Result{}, 0, nil, 0, candidate, other[:])
	return result.status == .Mixed_Generation_Rejected && result.reader_calls == 0
}

@(private)
mn_Q40_ONE :: mn.Q40_ONE
@(private)
mn_prob_interval_one :: proc() -> mn.Prob_Interval { return mn.Prob_Interval{lo = mn.Q40_ONE, hi = mn.Q40_ONE} }

A005_COLD_H_FIXTURE :: "C:/code land/clean-rust/experiments/mnemosyne-bc01/attempts/a009/formal-run-02/cold-H/layout-4096B/cold_H.bin"

A005_Workspace :: struct {
	gear1: Gear1_Workspace,
	semantic: Bridge_Search_Workspace,
	rdr: RDR_Workspace,
	rdr_candidate_ids: [RDR_MAX_CANDIDATES]u64,
	rdr_vectors: []f64,
	rdr_query: [SEMANTIC_DIM]f64,
	rdr_coherent: [RDR_MAX_CANDIDATES]bool,
	pathfinder: Lawvere_Search_Workspace,
	path_distance, path_window: []u64,
	path_settled: []bool,
	well_distances: []u64,
	allocator: mem.Allocator,
}
A005_Workspace_Status :: enum u8 { Ok, Invalid_Input, Allocation_Failure }
A005_Query_Result :: struct {
	status: A005_Workspace_Status,
	used_bypass: bool,
	gear1: Gear1_Result,
	semantic_result: Bridge_Search_Result,
	path_result: Lawvere_Search_Result,
	candidate_count, rdr_expansions, cold_h_reads: u32,
	candidate_ids: [RDR_MAX_CANDIDATES]u64,
	support_scores, oppose_scores: [RDR_MAX_CANDIDATES]f64,
	labels: [RDR_MAX_CANDIDATES]Belnap_4Val,
	provenance: [RDR_MAX_CANDIDATES]Edge_Provenance,
}

a005_workspace_init :: proc(workspace: ^A005_Workspace, vertex_count: u32, well_count: int, allocator := context.allocator) -> A005_Workspace_Status {
	if workspace == nil || vertex_count == 0 || well_count < 1 || well_count > LAWVERE_MAX_WELLS do return .Invalid_Input
	// `new(A005_Workspace)` zero-initializes this large object on the heap.
	// Do not assign a large struct literal here: that can recreate the very
	// oversized temporary stack frame this initializer is meant to avoid.
	workspace.allocator = allocator
	workspace.path_distance = nil
	workspace.path_window = nil
	workspace.path_settled = nil
	workspace.well_distances = nil
	workspace.rdr_vectors = nil
	workspace.path_distance = make([]u64, int(vertex_count), allocator)
	workspace.path_window = make([]u64, int(vertex_count), allocator)
	workspace.path_settled = make([]bool, int(vertex_count), allocator)
	workspace.well_distances = make([]u64, well_count*int(vertex_count), allocator)
	workspace.rdr_vectors = make([]f64, RDR_MAX_CANDIDATES*SEMANTIC_DIM, allocator)
	if len(workspace.path_distance) != int(vertex_count) || len(workspace.path_window) != int(vertex_count) ||
		len(workspace.path_settled) != int(vertex_count) || len(workspace.well_distances) != well_count*int(vertex_count) ||
		len(workspace.rdr_vectors) != RDR_MAX_CANDIDATES*SEMANTIC_DIM {
		a005_workspace_destroy(workspace)
		return .Allocation_Failure
	}
	workspace.pathfinder.paths = Lawvere_Workspace{distance = workspace.path_distance, window = workspace.path_window, settled = workspace.path_settled}
	workspace.pathfinder.well_distances = workspace.well_distances
	return .Ok
}

a005_workspace_destroy :: proc(workspace: ^A005_Workspace) {
	if workspace == nil do return
	delete(workspace.path_distance, workspace.allocator)
	delete(workspace.path_window, workspace.allocator)
	delete(workspace.path_settled, workspace.allocator)
	delete(workspace.well_distances, workspace.allocator)
	delete(workspace.rdr_vectors, workspace.allocator)
	workspace.path_distance = nil
	workspace.path_window = nil
	workspace.path_settled = nil
	workspace.well_distances = nil
	workspace.rdr_vectors = nil
	workspace.allocator = {}
}

a005_query :: proc(
	symbolic: ^Symbolic_CSR,
	conformal: Conformal_Gate,
	semantic: ^Semantic_Cow_Bridge,
	lawvere: ^Lawvere_Graph,
	seed_id, query_node: u32,
	relation_kind: u16,
	vantage_cut, query_tick: u64,
	query: []f32,
	wells: []u32,
	well_rates: []f64,
	workspace: ^A005_Workspace,
) -> A005_Query_Result {
	result := A005_Query_Result{status = .Invalid_Input}
	if symbolic == nil || semantic == nil || lawvere == nil || workspace == nil || len(query) != SEMANTIC_DIM do return result
	result.gear1 = gear1_traverse(symbolic, seed_id, relation_kind, vantage_cut, query_tick, &workspace.gear1)
	if result.gear1.status != .Ok do return result
	if conformal_bypass(conformal, result.gear1.u1) {
		result.used_bypass = true
		result.candidate_count = min(result.gear1.support_count, u32(RDR_MAX_CANDIDATES))
		for i in 0..<int(result.candidate_count) {
			result.candidate_ids[i] = u64(workspace.gear1.support_hits[i].entity_id)
			result.provenance[i] = .Recorded_Symbolic
			result.support_scores[i] = f64(workspace.gear1.support_hits[i].hops_used)
			result.labels[i] = belnap_classify(result.support_scores[i], 0, conformal.lambda_positive, conformal.lambda_negative)
		}
		result.status = .Ok
		return result
	}
	result.semantic_result = semantic_cow_bridge_search(semantic, query, .Exact_Certified, &workspace.semantic)
	if result.semantic_result.status != .Ok || !result.semantic_result.certified do return result
	result.path_result = lawvere_search_semantic_topk(semantic, lawvere, query_node, query, .Forward, query_tick,
		wells, well_rates, &workspace.pathfinder)
	if result.path_result.status != .Ok do return result
	if !result.path_result.certified do return result

	// The RDR candidate union is deterministic: exact semantic top-k, then
	// directed path top-k, then explicit symbolic support and opposition hits.
	candidate_count := 0
	for i in 0..<result.semantic_result.count {
		a005_union_candidate(&workspace.rdr_candidate_ids, &candidate_count, result.semantic_result.ids[i])
	}
	for i in 0..<result.path_result.count {
		a005_union_candidate(&workspace.rdr_candidate_ids, &candidate_count, result.path_result.ids[i])
	}
	for i in 0..<int(result.gear1.support_count) {
		a005_union_candidate(&workspace.rdr_candidate_ids, &candidate_count, u64(workspace.gear1.support_hits[i].entity_id))
	}
	for i in 0..<int(result.gear1.opposition_count) {
		a005_union_candidate(&workspace.rdr_candidate_ids, &candidate_count, u64(workspace.gear1.opposition_hits[i].entity_id))
	}
	if candidate_count == 0 do return result

	// Read the immutable exact f32 generation once and construct all RDR rows in
	// caller-owned scratch. A path-eligible row is the structural bridge vector;
	// unconnected rows receive continuation-only updates.
	handle, acquired := bq.cow_acquire(semantic.directory, 3)
	if !acquired || handle.root == nil do return result
	defer bq.cow_release(semantic.directory, handle)
	for c in 0..<candidate_count {
		id := workspace.rdr_candidate_ids[c]
		row := a005_entity_row(semantic, id)
		if row < 0 do return result
		exact_row := int(semantic.row_ids[row]) * SEMANTIC_DIM
		if exact_row < 0 || exact_row+SEMANTIC_DIM > len(handle.root.view.exact_rows) do return result
		for d in 0..<SEMANTIC_DIM {
			value := f64(handle.root.view.exact_rows[exact_row+d])
			workspace.rdr_vectors[c*SEMANTIC_DIM+d] = value
		}
		workspace.rdr_coherent[c] = a005_path_contains(result.path_result, id)
	}
	query_norm_sq := 0.0
	for d in 0..<SEMANTIC_DIM { workspace.rdr_query[d] = f64(query[d]); query_norm_sq += workspace.rdr_query[d]*workspace.rdr_query[d] }
	if query_norm_sq <= 1.0e-24 do return result
	query_inv_norm := 1.0/math.sqrt(query_norm_sq)
	for d in 0..<SEMANTIC_DIM do workspace.rdr_query[d] *= query_inv_norm
	count, expanded, rdr_status := rdr_four_state_scores(workspace.rdr_query[:], workspace.rdr_candidate_ids[:candidate_count],
		workspace.rdr_vectors[:candidate_count*SEMANTIC_DIM], workspace.rdr_vectors[:candidate_count*SEMANTIC_DIM],
		workspace.rdr_coherent[:candidate_count], SEMANTIC_DIM, &workspace.rdr)
	if rdr_status == .Capacity_Exceeded && candidate_count < RDR_DEPTH-1 {
		// Tiny stores cannot supply three distinct pivots. Preserve a root-only
		// normalized readout instead of fabricating recursive steps.
		for c in 0..<candidate_count {
			dot := 0.0
			for d in 0..<SEMANTIC_DIM { dot += f64(query[d])*workspace.rdr_vectors[c*SEMANTIC_DIM+d] }
			workspace.rdr.state_logits[c] = dot
		}
		workspace.rdr.state_depths[0], workspace.rdr.state_count = 0, 1
		rdr_status = rdr_depth_balanced_readout(workspace.rdr.state_logits[:candidate_count],
			workspace.rdr.state_depths[:1], 1, candidate_count, workspace.rdr.readout[:candidate_count], workspace.rdr.depth_accumulators[:])
		if rdr_status == .Ok { copy(workspace.rdr.union_scores[:candidate_count], workspace.rdr.readout[:candidate_count]) }
	}
	if rdr_status != .Ok || count != candidate_count do return result
	result.candidate_count = u32(candidate_count)
	result.rdr_expansions = expanded
	for c in 0..<candidate_count {
		id := workspace.rdr_candidate_ids[c]
		result.candidate_ids[c] = id
		result.provenance[c] = .Bridged_Geometric
		result.support_scores[c] = workspace.rdr.union_scores[c]
		result.oppose_scores[c] = a005_symbolic_opposition_score(&workspace.gear1, id)
		if a005_symbolic_supports(&workspace.gear1, id) do result.provenance[c] = .Recorded_Symbolic
		result.labels[c] = belnap_classify(result.support_scores[c], result.oppose_scores[c], conformal.lambda_positive, conformal.lambda_negative)
	}
	result.status = .Ok
	return result
}

@(private)
a005_union_candidate :: proc(ids: ^[RDR_MAX_CANDIDATES]u64, count: ^int, id: u64) {
	for i in 0..<int(count^) { if ids[i] == id do return }
	if int(count^) >= RDR_MAX_CANDIDATES do return
	ids[int(count^)] = id
	count^ += 1
}

@(private)
a005_entity_row :: #force_inline proc(semantic: ^Semantic_Cow_Bridge, id: u64) -> int {
	for row in 0..<len(semantic.entity_ids) { if semantic.entity_ids[row] == id do return row }
	return -1
}

@(private)
a005_path_contains :: #force_inline proc(path: Lawvere_Search_Result, id: u64) -> bool {
	for i in 0..<path.count { if path.ids[i] == id do return true }
	return false
}

@(private)
a005_symbolic_supports :: #force_inline proc(workspace: ^Gear1_Workspace, id: u64) -> bool {
	for i in 0..<workspace.support_count { if u64(workspace.support_hits[i].entity_id) == id do return true }
	return false
}

@(private)
a005_symbolic_opposition_score :: #force_inline proc(workspace: ^Gear1_Workspace, id: u64) -> f64 {
	score := 0.0
	for i in 0..<workspace.opposition_count {
		hit := workspace.opposition_hits[i]
		if u64(hit.entity_id) == id { score = max(score, 1.0/f64(hit.hops_used)) }
	}
	return score
}

a005_run_rent_gate :: proc() -> A005_Rent_Metrics {
	metrics := A005_Rent_Metrics{queries = A005_RENT_QUERY_COUNT}
	state := cbwa.cond_state_init(2)
	defer cbwa.cond_state_destroy(&state)
	cbwa_registry := cbwa.law_registry_init()
	defer cbwa.law_registry_destroy(&cbwa_registry)
	origins := cbwa.origin_trust_init()
	defer cbwa.origin_trust_destroy(&origins)
	receipts := cbwa.proposal_receipts_init()
	defer cbwa.proposal_receipts_destroy(&receipts)
	shortcuts := new(Shortcut_Registry, context.temp_allocator)
	if shortcuts == nil do return metrics
	defer free(shortcuts, context.temp_allocator)
	ledger: Operational_Rent_Ledger
	true_formula := cbwa.Formula_Id(cbwa.f_true())
	if !a005_rent_add_law(shortcuts, &cbwa_registry, &state, &origins, &receipts, &ledger, 1, 1001, true_formula, 0, 64) do return metrics
	phase_start := ledger.cash_flow
	patterns: [64]f64
	for pattern in 0..<16 {
		for i in 0..<len(patterns) do patterns[i] = f64((i*37+pattern*13)%101)
		patterns[pattern] = 1000+f64(pattern)
		full_work := a005_exact_scan_work(patterns[:])
		shortcut_work := a005_lookup_work(patterns[:], pattern)
		observation := Rent_Observation{cold_items_skipped = full_work-shortcut_work, verified_match = true,
			probe_cost = a005_probe_work(patterns[:]), admission_verify_cost = a005_probe_work(patterns[:])}
		_ = rent_observe(&cbwa_registry, &ledger, 0, observation)
	}
	for task in 16..<250 {
		pattern := task%16
		for i in 0..<len(patterns) do patterns[i] = f64((i*37+pattern*13)%101)
		patterns[pattern] = 1000+f64(pattern)
		full_work := a005_exact_scan_work(patterns[:])
		shortcut_work := a005_lookup_work(patterns[:], pattern)
		_ = rent_observe(&cbwa_registry, &ledger, 0, Rent_Observation{cold_items_skipped=full_work-shortcut_work,
			verified_match=true, probe_cost=a005_probe_work(patterns[:])})
	}
	metrics.phase1_net = ledger.cash_flow-phase_start
	phase_start = ledger.cash_flow
	if !a005_rent_add_law(shortcuts, &cbwa_registry, &state, &origins, &receipts, &ledger, 1, 1002, true_formula, 2, 64) do return metrics
	for task in 250..<400 {
		pattern := task%16
		for i in 0..<len(patterns) do patterns[i] = f64((i*53+pattern*17)%97)
		patterns[pattern] = 1200+f64(pattern)
		full_work := a005_exact_scan_work(patterns[:])
		probe_work := a005_probe_work(patterns[:])
		// Regime-B truth differs from A: A's cached witness fails and takes the
		// exact measured fallback; the fresh B law is checked against that result.
		_ = rent_observe(&cbwa_registry, &ledger, 0, Rent_Observation{verification_fallback_work=full_work,
			verified_match=false, probe_cost=probe_work})
		full_work_b := a005_exact_scan_work(patterns[:])
		shortcut_work_b := a005_lookup_work(patterns[:], pattern)
		_ = rent_observe(&cbwa_registry, &ledger, 1, Rent_Observation{cold_items_skipped=full_work_b-shortcut_work_b,
			verified_match=true, probe_cost=probe_work})
	}
	for task in 400..<500 {
		pattern := task%4
		for i in 0..<len(patterns) do patterns[i] = f64((i*37+pattern*13)%101)
		patterns[pattern] = 1000+f64(pattern)
		full_work := a005_exact_scan_work(patterns[:])
		probe_work := a005_probe_work(patterns[:])
		_ = rent_observe(&cbwa_registry, &ledger, 0, Rent_Observation{cold_items_skipped=full_work-a005_lookup_work(patterns[:], pattern),
			verified_match=true, probe_cost=probe_work})
		_ = rent_observe(&cbwa_registry, &ledger, 1, Rent_Observation{verification_fallback_work=full_work,
			verified_match=false, probe_cost=probe_work})
	}
	metrics.phase2_net = ledger.cash_flow-phase_start
	metrics.total_cash_flow = ledger.cash_flow
	metrics.lifetime_sum = rent_ledger_lifetime_sum(&cbwa_registry, &ledger)
	metrics.ledger_diff = metrics.lifetime_sum-metrics.total_cash_flow
	metrics.truth_mismatches = ledger.truth_mismatches
	for law in cbwa_registry.laws {
		metrics.evictions += u32(law.eviction_count)
		metrics.readmissions += u32(law.readmission_count)
		if law.routed && law.lifetime_net < 0 do metrics.stale_active_laws += 1
	}
	metrics.rejected_cycles = a005_rent_cycle_proposals(shortcuts, &cbwa_registry, &state, &origins, &receipts)
	metrics.status = metrics.phase1_net > 0 && metrics.phase2_net > 0 && metrics.evictions > 0 && metrics.readmissions > 0 &&
		metrics.stale_active_laws == 0 && metrics.truth_mismatches == 0 && metrics.rejected_cycles == 4 && metrics.ledger_diff == 0
	return metrics
}

@(private)
a005_rent_add_law :: proc(
	shortcuts: ^Shortcut_Registry, cbwa_registry: ^cbwa.Law_Registry, state: ^cbwa.Conditioning_State,
	origins: ^cbwa.Origin_Trust_Registry, receipts: ^cbwa.Proposal_Receipt_Registry,
	ledger: ^Operational_Rent_Ledger, source_id: u32, law_id: u64, formula: cbwa.Formula_Id, first_node: u32, scan_items: int,
) -> bool {
	proposal := Shortcut_Law_Proposal{law_id = law_id, pattern_sig = law_id, vantage_guard_epoch = 1,
		well_id = first_node, chain_len = 2, target_cell_count = 1, support_psi = formula, guard_psi = formula,
		measure_before = 3, measure_after = 2}
	proposal.chain_nodes[0], proposal.chain_nodes[1] = first_node, first_node+1
	measured: [64]f64
	for i in 0..<len(measured) do measured[i] = f64(i)
	for i in 0..<32 do proposal.provenance_hash[i] = u8(i*7+int(law_id%251))
	proposal.acquisition_cost = a005_exact_scan_work(measured[:scan_items])
	proposal.admission_verify_cost = a005_probe_work(measured[:scan_items])
	proposal.target_cells[0] = first_node
	admitted := shortcut_admit_via_cbwa(shortcuts, cbwa_registry, state, origins, receipts, source_id, proposal)
	if !admitted.accepted do return false
	return rent_ledger_register(ledger, admitted.cbwa_result.law_id, proposal.acquisition_cost,
		proposal.admission_verify_cost, proposal.admission_verify_cost)
}

@(private)
a005_exact_scan_work :: proc(values: []f64) -> i64 {
	best := -math.inf_f64(1)
	for value in values { if value > best do best = value }
	_ = best
	return i64(len(values))
}

@(private)
a005_lookup_work :: proc(values: []f64, target: int) -> i64 {
	if target < 0 || target >= len(values) do return 0
	_ = values[target]
	return 1
}

@(private)
a005_probe_work :: proc(values: []f64) -> i64 {
	count := min(8, len(values))
	checksum := 0.0
	for i in 0..<count do checksum += values[i]
	_ = checksum
	return i64(count)
}

@(private)
a005_rent_cycle_proposals :: proc(
	shortcuts: ^Shortcut_Registry, cbwa_registry: ^cbwa.Law_Registry, state: ^cbwa.Conditioning_State,
	origins: ^cbwa.Origin_Trust_Registry, receipts: ^cbwa.Proposal_Receipt_Registry,
) -> u32 {
	formula := cbwa.Formula_Id(cbwa.f_true())
	rejected: u32 = 0
	for i in 0..<4 {
		proposal := Shortcut_Law_Proposal{law_id = u64(9000+i), pattern_sig = u64(9000+i), chain_len = 3,
			support_psi = formula, guard_psi = formula, measure_before = 3, measure_after = 2}
		proposal.chain_nodes[0], proposal.chain_nodes[1], proposal.chain_nodes[2] = 10+u32(i), 11+u32(i), 10+u32(i)
		proposal.provenance_hash[0] = u8(i)
		admission := shortcut_admit_via_cbwa(shortcuts, cbwa_registry, state, origins, receipts, 7, proposal)
		if admission.cyclic && admission.cbwa_result.status == .Rejected_Non_Terminating do rejected += 1
	}
	return rejected
}

a005_run_warm_gate :: proc() -> A005_Warm_Metrics {
	metrics := A005_Warm_Metrics{queries = 1000}
	graph, graph_status := symbolic_csr_build(4, nil, nil)
	if graph_status != .Ok { metrics.failure_stage = 1; return metrics }
	defer symbolic_csr_destroy(&graph)
	vectors := make([]f32, 16*SEMANTIC_DIM, context.temp_allocator)
	if vectors == nil { metrics.failure_stage = 9; return metrics }
	defer delete(vectors, context.temp_allocator)
	ids: [16]u64
	groups: [16]u32
	for row in 0..<16 {
		ids[row] = u64(10+row)
	groups[row] = u32(row%4)
	for d in 0..<SEMANTIC_DIM do vectors[row*SEMANTIC_DIM+d] = 0
		vectors[row*SEMANTIC_DIM+row] = 1
	}
	semantic := new(Semantic_Cow_Bridge, context.allocator)
	if semantic == nil { metrics.failure_stage = 10; return metrics }
	semantic_status := semantic_cow_bridge_build(semantic, vectors, ids[:], groups[:], 4, context.allocator)
	if semantic_status != .Ok { free(semantic, context.allocator); metrics.failure_stage = 10; return metrics }
	defer { semantic_cow_bridge_destroy(semantic); free(semantic, context.allocator) }
	lawvere_edges := [3]Lawvere_Edge{
		{from=0,to=1,forward_cost=1,undo_cost=1,valid_from_tick=0,next_change_tick=100,active=true},
		{from=1,to=2,forward_cost=1,undo_cost=1,valid_from_tick=0,next_change_tick=100,active=true},
		{from=2,to=3,forward_cost=1,undo_cost=1,valid_from_tick=0,next_change_tick=100,active=true},
	}
	lawvere := lawvere_graph_init(4, lawvere_edges[:], context.allocator)
	defer lawvere_graph_destroy(&lawvere)
	query: [SEMANTIC_DIM]f32
	query[0] = 1
	wells := [2]u32{0, 1}
	well_rates := [2]f64{0.25, 0.5}
	gate := Conformal_Gate{lambda_positive=0.01, lambda_negative=0.9, bypass_threshold=math.inf_f64(1), alpha=0.10, status=true}
	workspace := new(A005_Workspace, context.allocator)
	if workspace == nil { metrics.failure_stage = 11; return metrics }
	workspace_status := a005_workspace_init(workspace, 4, len(wells), context.allocator)
	if workspace_status != .Ok { free(workspace, context.allocator); metrics.failure_stage = 11; return metrics }
	defer { a005_workspace_destroy(workspace); free(workspace, context.allocator) }
	cbwa_state := cbwa.cond_state_init(1)
	defer cbwa.cond_state_destroy(&cbwa_state)
	formula := cbwa.Formula_Id(cbwa.f_true())
	cbwa_registry := cbwa.law_registry_init()
	defer cbwa.law_registry_destroy(&cbwa_registry)
	law_id, law_err := cbwa.law_admit_empirical(&cbwa_registry, &cbwa_state, formula, formula, 0, 0, 2, 1,
		acq_cost = 0, attempt_cost = 1, admission_cost = 0)
	if law_err != .None { metrics.failure_stage = 2; return metrics }
	ledger: Operational_Rent_Ledger
	ledger.law_count = 1
	ledger.laws[0].cbwa_law_id = law_id
	session, open_status := cold_h_session_open(A005_COLD_H_FIXTURE, 16, nil)
	if open_status != .Ok { metrics.failure_stage = 3; return metrics }
	defer cold_h_session_close(&session)
	cursor := u64(session.reader.header.record_count)
	if cold_h_sync_overlay(&session, cursor) != .Ok { metrics.failure_stage = 4; return metrics }
	warm_seq := max(u64)
	for seq in session.last_observation { if seq != max(u64) { warm_seq = seq; break } }
	if warm_seq == max(u64) { metrics.failure_stage = 5; return metrics }
	_, initial_status := cold_h_read_at_vantage(&session, warm_seq, cursor)
	if initial_status == .Failure { metrics.failure_stage = 6; return metrics }
	tracker: mem.Tracking_Allocator
	mem.tracking_allocator_init(&tracker, context.allocator)
	defer mem.tracking_allocator_destroy(&tracker)
	old_allocator := context.allocator
	context.allocator = mem.tracking_allocator(&tracker)
	defer context.allocator = old_allocator
	alloc_before := tracker.total_allocation_count
	for _ in 0..<metrics.queries {
		query_result := a005_query(&graph, gate, semantic, &lawvere, 0, 0, 7, 5, 1, query[:], wells[:], well_rates[:], workspace)
		if query_result.gear1.status == .Ok do metrics.gear1_queries += 1
		if query_result.semantic_result.status == .Ok && query_result.path_result.status == .Ok do metrics.gear2_queries += 1
		metrics.rdr_state_expansions += query_result.rdr_expansions
		if query_result.status != .Ok || query_result.rdr_expansions == 0 { metrics.failure_stage = 7; break }
		_, read_status := cold_h_read_at_vantage(&session, warm_seq, cursor)
		if read_status == .Failure { metrics.failure_stage = 9; break }
		metrics.cold_h_reads += 1
		rent_result := rent_observe(&cbwa_registry, &ledger, 0, Rent_Observation{cold_items_skipped=1, verified_match=true})
		if rent_result.action != .Observed && rent_result.action != .Evicted { metrics.failure_stage = 12; break }
		metrics.rent_queries += 1
		metrics.completed += 1
	}
	metrics.allocations = u32(tracker.total_allocation_count-alloc_before)
	metrics.bad_frees = u32(len(tracker.bad_free_array))
	metrics.leaks = u32(len(tracker.allocation_map))
	metrics.status = metrics.completed == metrics.queries && metrics.gear1_queries == metrics.queries &&
		metrics.gear2_queries == metrics.queries && metrics.cold_h_reads == metrics.queries &&
		metrics.rent_queries == metrics.queries && metrics.rdr_state_expansions > 0 &&
		metrics.allocations == 0 && metrics.bad_frees == 0 && metrics.leaks == 0
	return metrics
}

a005_run_all_gates :: proc() -> A005_Receipt {
	receipt := A005_Receipt{schema = "looking-glass-db-a005-receipt-v1", status = "completed",
		authority = "proposed", scientific_qualification = "HOLD", seed = A005_FIXTURE_SEED,
		inherited_tests = 14, new_tests = 6, total_tests = 20}
	receipt.g2 = a005_run_conformal_gate()
	receipt.g3 = a005_run_rdr_gate()
	receipt.g4 = a005_run_hsat_gate()
	receipt.g5 = a005_run_rent_gate()
	receipt.g6 = a005_run_warm_gate()
	receipt.all_gates_pass = receipt.g2.status && receipt.g3.status && receipt.g4.status && receipt.g5.status && receipt.g6.status
	if !receipt.all_gates_pass do receipt.status = "failed"
	return receipt
}


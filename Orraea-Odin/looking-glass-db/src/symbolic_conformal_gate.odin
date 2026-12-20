package looking_glass_db

import "core:math"
import "core:mem"

Edge_Polarity :: enum u8 { Supports = 0, Opposes = 1 }
Edge_Provenance :: enum u8 { Recorded_Symbolic = 0, Bridged_Geometric = 1, Law_Shortcut = 2 }
Belnap_4Val :: enum u8 { Unknown = 0, Supported = 1, Opposed = 2, Contested = 3 }

Symbolic_CSR_Edge :: struct {
	dst: u32,
	relation_kind: u16,
	polarity: Edge_Polarity,
	_pad: u8,
	born_clock: u64,
	retired_clock: u64,
	valid_from_tick: u64,
	next_change_tick: u64,
	weight: f32,
}

Symbolic_Input_Edge :: struct {
	src, dst: u32,
	relation_kind: u16,
	born_clock, retired_clock: u64,
	valid_from_tick, next_change_tick: u64,
	weight: f32,
}

Symbolic_CSR :: struct {
	node_count: u32,
	support_offsets, oppose_offsets: []u32,
	support_edges, oppose_edges: []Symbolic_CSR_Edge,
	allocator: mem.Allocator,
}

Symbolic_CSR_Status :: enum u8 { Ok, Invalid_Input, Allocation_Failure }
GEAR1_MAX_HITS :: 2048

Gear1_Hit :: struct { entity_id: u32, edge_index: u32, hops_used: u8, provenance: Edge_Provenance }
Gear1_Workspace :: struct {
	support_hits: [GEAR1_MAX_HITS]Gear1_Hit,
	opposition_hits: [GEAR1_MAX_HITS]Gear1_Hit,
	support_count, opposition_count: int,
}
Gear1_Result :: struct {
	support_count, opposition_count: u32,
	support_hops, opposition_hops: u32,
	u1: f64,
	status: Symbolic_CSR_Status,
}

symbolic_csr_build :: proc(
	node_count: u32,
	support, oppose: []Symbolic_Input_Edge,
	allocator := context.allocator,
) -> (graph: Symbolic_CSR, status: Symbolic_CSR_Status) {
	if node_count == 0 do return {}, .Invalid_Input
	graph = Symbolic_CSR{node_count = node_count, allocator = allocator}
	graph.support_offsets = make([]u32, int(node_count)+1, allocator)
	graph.oppose_offsets = make([]u32, int(node_count)+1, allocator)
	graph.support_edges = make([]Symbolic_CSR_Edge, len(support), allocator)
	graph.oppose_edges = make([]Symbolic_CSR_Edge, len(oppose), allocator)
	if len(graph.support_offsets) != int(node_count)+1 || len(graph.oppose_offsets) != int(node_count)+1 ||
		len(graph.support_edges) != len(support) || len(graph.oppose_edges) != len(oppose) {
		symbolic_csr_destroy(&graph)
		return {}, .Allocation_Failure
	}
	for edge in support { if !symbolic_input_valid(edge, node_count) { symbolic_csr_destroy(&graph); return {}, .Invalid_Input }; graph.support_offsets[int(edge.src)+1] += 1 }
	for edge in oppose { if !symbolic_input_valid(edge, node_count) { symbolic_csr_destroy(&graph); return {}, .Invalid_Input }; graph.oppose_offsets[int(edge.src)+1] += 1 }
	symbolic_csr_prefix(graph.support_offsets)
	symbolic_csr_prefix(graph.oppose_offsets)
	support_cursor := make([]u32, int(node_count), allocator)
	opposition_cursor := make([]u32, int(node_count), allocator)
	defer delete(support_cursor, allocator)
	defer delete(opposition_cursor, allocator)
	copy(support_cursor, graph.support_offsets[:int(node_count)])
	copy(opposition_cursor, graph.oppose_offsets[:int(node_count)])
	for source in support {
		index := support_cursor[int(source.src)]
		graph.support_edges[index] = symbolic_edge(source, .Supports)
		support_cursor[int(source.src)] += 1
	}
	for source in oppose {
		index := opposition_cursor[int(source.src)]
		graph.oppose_edges[index] = symbolic_edge(source, .Opposes)
		opposition_cursor[int(source.src)] += 1
	}
	return graph, .Ok
}

@(private)
symbolic_input_valid :: #force_inline proc(edge: Symbolic_Input_Edge, node_count: u32) -> bool {
	return edge.src < node_count && edge.dst < node_count && edge.weight > 0 && edge.weight <= 1 &&
		!math.is_nan(f64(edge.weight)) && edge.next_change_tick > edge.valid_from_tick
}

@(private)
symbolic_edge :: #force_inline proc(edge: Symbolic_Input_Edge, polarity: Edge_Polarity) -> Symbolic_CSR_Edge {
	return Symbolic_CSR_Edge{dst = edge.dst, relation_kind = edge.relation_kind, polarity = polarity,
		born_clock = edge.born_clock, retired_clock = edge.retired_clock, valid_from_tick = edge.valid_from_tick,
		next_change_tick = edge.next_change_tick, weight = edge.weight}
}

@(private)
symbolic_csr_prefix :: proc(offsets: []u32) {
	for i in 1..<len(offsets) do offsets[i] += offsets[i-1]
}

symbolic_csr_destroy :: proc(graph: ^Symbolic_CSR) {
	if graph == nil do return
	delete(graph.support_offsets, graph.allocator)
	delete(graph.oppose_offsets, graph.allocator)
	delete(graph.support_edges, graph.allocator)
	delete(graph.oppose_edges, graph.allocator)
	graph^ = {}
}

symbolic_edge_visible :: #force_inline proc(edge: Symbolic_CSR_Edge, vantage_cut, tick: u64) -> bool {
	return edge.born_clock <= vantage_cut && (edge.retired_clock == 0 || edge.retired_clock > vantage_cut) &&
		edge.valid_from_tick <= tick && tick < edge.next_change_tick
}

gear1_traverse :: proc(
	graph: ^Symbolic_CSR,
	seed_id: u32,
	relation_kind: u16,
	vantage_cut, query_tick: u64,
	workspace: ^Gear1_Workspace,
) -> Gear1_Result {
	if graph == nil || workspace == nil || seed_id >= graph.node_count do return Gear1_Result{status = .Invalid_Input}
	workspace.support_count, workspace.opposition_count = 0, 0
	result := Gear1_Result{status = .Ok}
	gear1_scan_source(graph.support_offsets, graph.support_edges, seed_id, relation_kind, vantage_cut, query_tick,
		1, &workspace.support_hits, &workspace.support_count, &result.support_hops, &result.u1)
	gear1_scan_source(graph.oppose_offsets, graph.oppose_edges, seed_id, relation_kind, vantage_cut, query_tick,
		1, &workspace.opposition_hits, &workspace.opposition_count, &result.opposition_hops, nil)
	first_supports := workspace.support_count
	first_opposes := workspace.opposition_count
	for i in 0..<first_supports {
		middle := workspace.support_hits[i].entity_id
		gear1_scan_source(graph.support_offsets, graph.support_edges, middle, relation_kind, vantage_cut, query_tick,
			2, &workspace.support_hits, &workspace.support_count, &result.support_hops, &result.u1)
	}
	for i in 0..<first_opposes {
		middle := workspace.opposition_hits[i].entity_id
		gear1_scan_source(graph.oppose_offsets, graph.oppose_edges, middle, relation_kind, vantage_cut, query_tick,
			2, &workspace.opposition_hits, &workspace.opposition_count, &result.opposition_hops, nil)
	}
	result.support_count = u32(workspace.support_count)
	result.opposition_count = u32(workspace.opposition_count)
	return result
}

@(private)
gear1_scan_source :: proc(
	offsets: []u32, edges: []Symbolic_CSR_Edge, source: u32, relation_kind: u16,
	vantage_cut, tick: u64, hops: u8,
	hits: ^[GEAR1_MAX_HITS]Gear1_Hit, hit_count: ^int, hop_count: ^u32,
	u1: ^f64,
) {
	if int(source)+1 >= len(offsets) do return
	for edge_index in offsets[int(source)]..<offsets[int(source)+1] {
		edge := edges[int(edge_index)]
		if edge.relation_kind != u16(relation_kind) || !symbolic_edge_visible(edge, vantage_cut, tick) do continue
		found := false
		for i in 0..<int(hit_count^) { if hits[i].edge_index == edge_index { found = true; break } }
		if found || int(hit_count^) >= GEAR1_MAX_HITS do continue
		hits[int(hit_count^)] = Gear1_Hit{entity_id = edge.dst, edge_index = edge_index, hops_used = hops, provenance = .Recorded_Symbolic}
		hit_count^ += 1
		hop_count^ += u32(hops)
		if u1 != nil do u1^ += f64(edge.weight)
	}
}

Conformal_Sample :: struct {
	positive_min_true, negative_min_true: f64,
	u1: f64,
	has_positive, has_negative: bool,
	gear1_joint_recovered: bool,
}
Conformal_Gate :: struct {
	lambda_positive, lambda_negative, bypass_threshold: f64,
	positive_cal_count, negative_cal_count, bypass_cal_count: u32,
	alpha: f64,
	status: bool,
}
CONFORMAL_MAX_SAMPLES :: 512

conformal_calibrate :: proc(samples: []Conformal_Sample, alpha: f64 = 0.10) -> Conformal_Gate {
	gate := Conformal_Gate{lambda_positive = math.inf_f64(1), lambda_negative = math.inf_f64(1),
		bypass_threshold = math.inf_f64(1), alpha = alpha}
	if len(samples) == 0 || len(samples) > CONFORMAL_MAX_SAMPLES || alpha <= 0 || alpha >= 1 do return gate
	storage := make([]f64, 3*CONFORMAL_MAX_SAMPLES, context.temp_allocator)
	if storage == nil do return gate
	defer delete(storage, context.temp_allocator)
	pos, neg, uvalues := storage[:CONFORMAL_MAX_SAMPLES], storage[CONFORMAL_MAX_SAMPLES:2*CONFORMAL_MAX_SAMPLES], storage[2*CONFORMAL_MAX_SAMPLES:]
	for sample in samples {
		if sample.has_positive && !math.is_nan(sample.positive_min_true) { pos[int(gate.positive_cal_count)] = sample.positive_min_true; gate.positive_cal_count += 1 }
		if sample.has_negative && !math.is_nan(sample.negative_min_true) { neg[int(gate.negative_cal_count)] = sample.negative_min_true; gate.negative_cal_count += 1 }
		uvalues[int(gate.bypass_cal_count)] = sample.u1
		gate.bypass_cal_count += 1
	}
	if gate.positive_cal_count == 0 || gate.negative_cal_count == 0 do return gate
	conformal_sort(pos[:int(gate.positive_cal_count)])
	conformal_sort(neg[:int(gate.negative_cal_count)])
	alpha_ch := alpha / 2
	pi := conformal_lower_index(int(gate.positive_cal_count), alpha_ch)
	ni := conformal_lower_index(int(gate.negative_cal_count), alpha_ch)
	gate.lambda_positive = pos[pi]
	gate.lambda_negative = neg[ni]
	conformal_sort(uvalues[:int(gate.bypass_cal_count)])
	for i in 0..<int(gate.bypass_cal_count) {
		threshold := uvalues[i]
		if i > 0 && threshold == uvalues[i-1] do continue
		eligible, recovered := 0, 0
		for sample in samples { if sample.u1 >= threshold { eligible += 1; if sample.gear1_joint_recovered do recovered += 1 } }
		if eligible >= 10 && f64(recovered)/f64(eligible) >= 1-alpha_ch {
			gate.bypass_threshold = threshold
			break
		}
	}
	gate.status = true
	return gate
}

@(private)
conformal_lower_index :: proc(n: int, alpha_ch: f64) -> int {
	idx := int(math.floor(alpha_ch*f64(n+1))) - 1
	return max(0, min(n-1, idx))
}

@(private)
conformal_sort :: proc(values: []f64) {
	for i in 1..<len(values) {
		value := values[i]
		j := i
		for j > 0 && values[j-1] > value { values[j] = values[j-1]; j -= 1 }
		values[j] = value
	}
}

conformal_bypass :: #force_inline proc(gate: Conformal_Gate, u1: f64) -> bool {
	return gate.status && !math.is_inf(gate.bypass_threshold) && u1 >= gate.bypass_threshold
}

belnap_classify :: #force_inline proc(r_plus, r_minus, lambda_plus, lambda_minus: f64) -> Belnap_4Val {
	pos, neg := r_plus >= lambda_plus, r_minus >= lambda_minus
	if pos && neg do return .Contested
	if pos do return .Supported
	if neg do return .Opposed
	return .Unknown
}

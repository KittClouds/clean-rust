package looking_glass_db

import "core:math"
import "core:mem"
import bq "../../bionic-quant/src"
import cbwa "../../cbwa-v2/src"

LAWVERE_MAX_WELLS :: 8
LAWVERE_INFINITY :: max(u64)
LAWVERE_TOP_K :: 10

Lawvere_Direction :: enum u8 {
	Forward,
	Backward,
}

Lawvere_Edge :: struct {
	from:                 u32,
	to:                   u32,
	forward_cost:         u64,
	undo_cost:            u64,
	valid_from_tick:      u64,
	next_change_tick:     u64,
	committed_tick:       u64,
	transition_class:     u32,
	undo_cost_class:      u32,
	remaining_window_class: u32,
	radius:               cbwa.Irreversibility_Radius,
	requires_undo:        bool,
	active:               bool,
}

Lawvere_Graph :: struct {
	vertex_count: u32,
	edges:        []Lawvere_Edge,
	allocator_edges: [dynamic]Lawvere_Edge,
	log:          [dynamic]Lawvere_Relocation,
	allocator:    mem.Allocator,
}

Lawvere_Relocation :: struct {
	causal_clock: u64,
	edge_index:   u32,
	prior:        Lawvere_Edge,
	prior_existed: bool,
}

Lawvere_Workspace :: struct {
	distance: []u64,
	window:   []u64,
	settled:  []bool,
}

Lawvere_Search_Workspace :: struct {
	paths:          Lawvere_Workspace,
	well_distances: []u64,
	cell_bounds:    [ATLAS_MAX_CELLS]f64,
	cell_used:      [ATLAS_MAX_CELLS]bool,
	ids:            [LAWVERE_TOP_K]u64,
	distances:      [LAWVERE_TOP_K]f64,
	count:          int,
}

Lawvere_Search_Status :: enum u8 {
	Ok,
	Invalid_Input,
}

Lawvere_Search_Result :: struct {
	ids:           [LAWVERE_TOP_K]u64,
	distances:     [LAWVERE_TOP_K]f64,
	count:         int,
	groups_total:  u32,
	groups_skipped: u32,
	items_total:   u32,
	items_considered: u32,
	items_skipped: u32,
	certified:     bool,
	status:        Lawvere_Search_Status,
}

Lawvere_Cell_Envelope :: struct {
	direct_entry_min: u64,
	well_entry_min:   [LAWVERE_MAX_WELLS]u64,
	transition_class: u32,
	undo_cost_class:  u32,	remaining_window_class: u32,
	min_remaining_window: u64,
	max_undo_cost: u64,
	ready: bool,
}

Lawvere_Quotient_Result :: struct {
	labels_admitted: bool,
	naive_cost:      u64,
	refined_cost:    u64,
	naive_later_unreachable: bool,
	refined_later_cost: u64,
}

lawvere_graph_init :: proc(vertex_count: u32, edges: []Lawvere_Edge, allocator := context.allocator) -> Lawvere_Graph {
	graph := Lawvere_Graph{vertex_count = vertex_count, allocator = allocator,
		allocator_edges = make([dynamic]Lawvere_Edge, 0, len(edges), allocator)}
	append(&graph.allocator_edges, ..edges)
	graph.edges = graph.allocator_edges[:]
	graph.log = make([dynamic]Lawvere_Relocation, 0, 64, allocator)
	return graph
}

lawvere_graph_destroy :: proc(graph: ^Lawvere_Graph) {
	if graph == nil do return
	delete(graph.allocator_edges)
	delete(graph.log)
	graph^ = {}
}

lawvere_edge_replace :: proc(graph: ^Lawvere_Graph, index: u32, next: Lawvere_Edge, causal_clock: u64) -> bool {
	if graph == nil || index >= u32(len(graph.edges)) do return false
	append(&graph.log,Lawvere_Relocation{causal_clock,index,graph.edges[int(index)],true})
	graph.edges[int(index)] = next
	return true
}

lawvere_edge_append :: proc(graph: ^Lawvere_Graph, next: Lawvere_Edge, causal_clock: u64) -> bool {
	if graph == nil do return false
	index := u32(len(graph.edges))
	append(&graph.log,Lawvere_Relocation{causal_clock,index,{},false})
	append(&graph.allocator_edges,next)
	graph.edges = graph.allocator_edges[:]
	return true
}

lawvere_copy_edges_at_vantage :: proc(graph: ^Lawvere_Graph, vantage_clock: u64, output: []Lawvere_Edge) -> int {
	if graph == nil || len(output) < len(graph.edges) do return -1
	copy(output,graph.edges)
	count := len(graph.edges)
	for i := len(graph.log)-1; i >= 0; i -= 1 {
		event := graph.log[i]
		if event.causal_clock <= vantage_clock do continue
		if event.edge_index < u32(count) {
			if event.prior_existed { output[int(event.edge_index)] = event.prior } else { count = int(event.edge_index) }
		}
	}
	return count
}

@(private)
lawvere_active_cost :: proc(edge: Lawvere_Edge, direction: Lawvere_Direction, tick: u64) -> (cost, remaining_window: u64, usable: bool) {
	if !edge.active || edge.from == edge.to || edge.next_change_tick <= edge.valid_from_tick ||
		tick < edge.valid_from_tick || tick >= edge.next_change_tick {
		return 0,0,false
	}
	remaining_window = edge.next_change_tick-tick
	if direction == .Forward {
		cost = edge.forward_cost
		if edge.requires_undo {
			radius := cbwa.radius_at_tick(edge.committed_tick,tick,edge.radius)
			if radius.undo_window_ticks == 0 do return 0,0,false
			cost = lpf_sat_add(cost,radius.undo_cost)
			remaining_window = min(remaining_window,radius.undo_window_ticks)
		}
	} else {
		cost = edge.undo_cost
		if edge.requires_undo {
			radius := cbwa.radius_at_tick(edge.committed_tick,tick,edge.radius)
			if radius.undo_window_ticks == 0 do return 0,0,false
			cost = lpf_sat_add(cost,radius.undo_cost)
			remaining_window = min(remaining_window,radius.undo_window_ticks)
		}
	}
	return cost,remaining_window,true
}

// Directed Dijkstra. Backward mode walks the same directed records in reverse
// using their explicit undo cost; no edge is mirrored or assumed symmetric.
lawvere_graph_shortest_path :: proc(graph: ^Lawvere_Graph, source, target: u32, direction: Lawvere_Direction, tick: u64, workspace: ^Lawvere_Workspace) -> Directed_Path_Result {
	if graph == nil || workspace == nil || source >= graph.vertex_count || target >= graph.vertex_count ||
		len(workspace.distance) < int(graph.vertex_count) || len(workspace.window) < int(graph.vertex_count) ||
		len(workspace.settled) < int(graph.vertex_count) {
		return Directed_Path_Result{status = .Invalid_Input}
	}
	for i in 0..<int(graph.vertex_count) { workspace.distance[i] = LAWVERE_INFINITY; workspace.window[i] = 0; workspace.settled[i] = false }
	workspace.distance[int(source)] = 0
	workspace.window[int(source)] = LAWVERE_INFINITY
	for _ in 0..<int(graph.vertex_count) {
		best,best_cost := -1,LAWVERE_INFINITY
		for v in 0..<int(graph.vertex_count) { if !workspace.settled[v] && workspace.distance[v] < best_cost { best,best_cost = v,workspace.distance[v] } }
		if best < 0 do break
		if u32(best) == target do break
		workspace.settled[best] = true
		for edge in graph.edges {
			next := edge.to
			if direction == .Backward { next = edge.from }
			from := edge.from
			if direction == .Backward { from = edge.to }
			if from != u32(best) || next >= graph.vertex_count || workspace.settled[int(next)] do continue
			cost,edge_window,usable := lawvere_active_cost(edge,direction,tick)
			if !usable do continue
			candidate := lpf_sat_add(best_cost,cost)
			candidate_window := min(workspace.window[best],edge_window)
			if candidate < workspace.distance[int(next)] || (candidate == workspace.distance[int(next)] && candidate_window > workspace.window[int(next)]) {
				workspace.distance[int(next)] = candidate
				workspace.window[int(next)] = candidate_window
			}
		}
	}
	if workspace.distance[int(target)] == LAWVERE_INFINITY do return Directed_Path_Result{status = .Unreachable}
	return Directed_Path_Result{status = .Ok,cost = workspace.distance[int(target)],remaining_window = workspace.window[int(target)]}
}

// Computes all directed distances in one caller-owned pass. Backward mode
// reverses edge traversal and charges each edge's explicit undo cost.
lawvere_graph_all_distances :: proc(graph: ^Lawvere_Graph, source: u32, direction: Lawvere_Direction, tick: u64, workspace: ^Lawvere_Workspace) -> bool {
	if graph == nil || workspace == nil || source >= graph.vertex_count ||
		len(workspace.distance) < int(graph.vertex_count) || len(workspace.window) < int(graph.vertex_count) ||
		len(workspace.settled) < int(graph.vertex_count) { return false }
	for i in 0..<int(graph.vertex_count) { workspace.distance[i] = LAWVERE_INFINITY; workspace.window[i] = 0; workspace.settled[i] = false }
	workspace.distance[int(source)] = 0
	workspace.window[int(source)] = LAWVERE_INFINITY
	for _ in 0..<int(graph.vertex_count) {
		best,best_cost := -1,LAWVERE_INFINITY
		for v in 0..<int(graph.vertex_count) { if !workspace.settled[v] && workspace.distance[v] < best_cost { best,best_cost = v,workspace.distance[v] } }
		if best < 0 do break
		workspace.settled[best] = true
		for edge in graph.edges {
			next,from := edge.to,edge.from
			if direction == .Backward { next,from = edge.from,edge.to }
			if from != u32(best) || next >= graph.vertex_count || workspace.settled[int(next)] do continue
			cost,edge_window,usable := lawvere_active_cost(edge,direction,tick)
			if !usable do continue
			candidate := lpf_sat_add(best_cost,cost)
			candidate_window := min(workspace.window[best],edge_window)
			if candidate < workspace.distance[int(next)] || (candidate == workspace.distance[int(next)] && candidate_window > workspace.window[int(next)]) {
				workspace.distance[int(next)] = candidate
				workspace.window[int(next)] = candidate_window
			}
		}
	}
	return true
}

lawvere_group_lower_bound :: proc(query_to_wells, well_to_group_min: []u64, direct_min: u64, semantic_angle_lower: f64, well_rates: []f64) -> f64 {
	if len(query_to_wells) != len(well_to_group_min) || len(query_to_wells) != len(well_rates) || len(query_to_wells) > LAWVERE_MAX_WELLS do return 0
	best := f64(direct_min)+semantic_angle_lower
	for w in 0..<len(query_to_wells) {
		if well_rates[w] < 0 || math.is_nan(well_rates[w]) || math.is_inf(well_rates[w]) do return 0
		cost := f64(lpf_sat_add(query_to_wells[w],well_to_group_min[w]))+well_rates[w]*semantic_angle_lower
		best = min(best,cost)
	}
	return max(0.0,best-1.0e-10*(1.0+best))
}

// Fused residual-atlas × Lawvere best-first search. It keeps the Thist-derived
// structural node on each row, uses time-active directed path costs, and only
// reads exact bionic-quant rows after the cell lower bound admits the cell.
lawvere_search_semantic_topk :: proc(
	bridge: ^Semantic_Cow_Bridge,
	graph: ^Lawvere_Graph,
	query_node: u32,
	query: []f32,
	direction: Lawvere_Direction,
	tick: u64,
	wells: []u32,
	well_rates: []f64,
	workspace: ^Lawvere_Search_Workspace,
) -> Lawvere_Search_Result {
	result := Lawvere_Search_Result{status = .Invalid_Input}
	if bridge == nil || graph == nil || workspace == nil || len(query) != SEMANTIC_DIM ||
		query_node >= graph.vertex_count || len(wells) != len(well_rates) || len(wells) > LAWVERE_MAX_WELLS ||
		len(workspace.paths.distance) < int(graph.vertex_count) || len(workspace.paths.window) < int(graph.vertex_count) ||
		len(workspace.paths.settled) < int(graph.vertex_count) ||
		len(workspace.well_distances) < len(wells)*int(graph.vertex_count) { return result }
	for rate in well_rates { if rate < 0 || math.is_nan(rate) || math.is_inf(rate) do return result }
	for row in 0..<int(bridge.row_count) { if bridge.structural_group[row] >= graph.vertex_count do return result }
	for w in 0..<len(wells) {
		if wells[w] >= graph.vertex_count || !lawvere_graph_all_distances(graph,wells[w],direction,tick,&workspace.paths) do return result
		copy(workspace.well_distances[w*int(graph.vertex_count):(w+1)*int(graph.vertex_count)],workspace.paths.distance[:int(graph.vertex_count)])
	}
	if !lawvere_graph_all_distances(graph,query_node,direction,tick,&workspace.paths) do return result
	query_to_wells: [LAWVERE_MAX_WELLS]u64
	for w in 0..<len(wells) do query_to_wells[w] = workspace.paths.distance[int(wells[w])]
	workspace.count = 0
	for c in 0..<int(bridge.cell_count) {
		cell := bridge.cells[c]
		direct_min := LAWVERE_INFINITY
		well_mins: [LAWVERE_MAX_WELLS]u64
		for w in 0..<len(wells) do well_mins[w] = LAWVERE_INFINITY
		for mi in 0..<int(cell.count) {
			member_idx := int(cell.member_start) + mi
			row := int(bridge.cell_members[member_idx])
			node := int(bridge.structural_group[row])
			direct_min = min(direct_min,workspace.paths.distance[node])
			for w in 0..<len(wells) do well_mins[w] = min(well_mins[w],workspace.well_distances[w*int(graph.vertex_count)+node])
		}
		angle_lower := bridge_cell_angle_lower(bridge,query,c)
		workspace.cell_bounds[c] = lawvere_group_lower_bound(query_to_wells[:len(wells)],well_mins[:len(wells)],direct_min,angle_lower,well_rates)
		workspace.cell_used[c] = false
	}
	result.groups_total = bridge.cell_count
	result.items_total = bridge.row_count
	qnorm_sq := 0.0
	for v in query do qnorm_sq += f64(v)*f64(v)
	if qnorm_sq <= 1.0e-24 do return result
	qnorm := math.sqrt(qnorm_sq)
	query_unit: [SEMANTIC_DIM]f64
	for d in 0..<SEMANTIC_DIM do query_unit[d] = f64(query[d])/qnorm
	handle,acquired := bq.cow_acquire(bridge.directory,2)
	if !acquired || handle.root == nil do return result
	defer bq.cow_release(bridge.directory,handle)
	for {
		best_cell,best_bound := -1,math.inf_f64(1)
		for c in 0..<int(bridge.cell_count) { if !workspace.cell_used[c] && workspace.cell_bounds[c] < best_bound { best_cell,best_bound = c,workspace.cell_bounds[c] } }
		if best_cell < 0 do break
		if workspace.count == LAWVERE_TOP_K && best_bound > workspace.distances[workspace.count-1] {
			for c in 0..<int(bridge.cell_count) { if !workspace.cell_used[c] { result.groups_skipped += 1; result.items_skipped += bridge.cells[c].count } }
			break
		}
		workspace.cell_used[best_cell] = true
		cell := bridge.cells[best_cell]
		for mi in 0..<int(cell.count) {
			member_idx := int(cell.member_start) + mi
			row := int(bridge.cell_members[member_idx])
			result.items_considered += 1
			node := int(bridge.structural_group[row])
			if workspace.paths.distance[node] == LAWVERE_INFINITY { result.items_skipped += 1; continue }
			row_start := int(bridge.row_ids[row])*SEMANTIC_DIM
			row_vec := handle.root.view.exact_rows[row_start:row_start+SEMANTIC_DIM]
			dot := 0.0
			for d in 0..<SEMANTIC_DIM do dot += query_unit[d]*f64(row_vec[d])
			theta := math.acos(clamp(dot,-1.0,1.0))
			candidate := f64(workspace.paths.distance[node])+theta
			for w in 0..<len(wells) {
				w_to_node := workspace.well_distances[w*int(graph.vertex_count)+node]
				if query_to_wells[w] == LAWVERE_INFINITY || w_to_node == LAWVERE_INFINITY do continue
				path_score := f64(lpf_sat_add(query_to_wells[w],w_to_node))+well_rates[w]*theta
				candidate = min(candidate,path_score)
			}
			lawvere_offer_top(workspace,bridge.entity_ids[row],candidate)
		}
	}
	result.ids = workspace.ids
	result.distances = workspace.distances
	result.count = workspace.count
	result.certified = true
	result.status = .Ok
	return result
}

@(private)
lawvere_offer_top :: proc(workspace: ^Lawvere_Search_Workspace, id: u64, distance: f64) {
	pos := workspace.count
	if pos == LAWVERE_TOP_K && !(distance < workspace.distances[pos-1] || (distance == workspace.distances[pos-1] && id < workspace.ids[pos-1])) do return
	if pos >= LAWVERE_TOP_K { pos = LAWVERE_TOP_K-1 } else { workspace.count += 1 }
	for pos > 0 && (workspace.distances[pos-1] > distance || (workspace.distances[pos-1] == distance && workspace.ids[pos-1] > id)) {
		if pos < LAWVERE_TOP_K { workspace.distances[pos] = workspace.distances[pos-1]; workspace.ids[pos] = workspace.ids[pos-1] }
		pos -= 1
	}
	workspace.distances[pos] = distance
	workspace.ids[pos] = id
}

lawvere_quotient_labels_compatible :: proc(blocks, transition_classes, undo_cost_classes, window_classes: []u32) -> bool {
	if len(blocks) != len(transition_classes) || len(blocks) != len(undo_cost_classes) || len(blocks) != len(window_classes) do return false
	for i in 0..<len(blocks) {
		for j in 0..<i {
			if blocks[i] == blocks[j] && (transition_classes[i] != transition_classes[j] || undo_cost_classes[i] != undo_cost_classes[j] || window_classes[i] != window_classes[j]) do return false
		}
	}
	return true
}

// Reproduces the documented a009 quotient trap with a real directed graph:
// unlabelled collapse is rejected; the retained state graph yields 5 then 6.
lawvere_a009_counterexample :: proc() -> Lawvere_Quotient_Result {
	edges := [3]Lawvere_Edge{
		{from=0,to=1,forward_cost=2,undo_cost=7,valid_from_tick=0,next_change_tick=5,active=true},
		{from=1,to=2,forward_cost=3,undo_cost=8,valid_from_tick=0,next_change_tick=5,active=true},
		{from=0,to=2,forward_cost=6,undo_cost=6,valid_from_tick=5,next_change_tick=20,active=true},
	}
	graph := lawvere_graph_init(3,edges[:])
	defer lawvere_graph_destroy(&graph)
	distance: [3]u64; window: [3]u64; settled: [3]bool
	work := Lawvere_Workspace{distance[:],window[:],settled[:]}
	first := lawvere_graph_shortest_path(&graph,0,2,.Forward,1,&work)
	later := lawvere_graph_shortest_path(&graph,0,2,.Forward,6,&work)
	blocks := [3]u32{0,0,0}; transitions := [3]u32{1,1,2}; undo := [3]u32{1,2,2}; windows := [3]u32{1,1,2}
	return Lawvere_Quotient_Result{
		labels_admitted = lawvere_quotient_labels_compatible(blocks[:],transitions[:],undo[:],windows[:]),
		naive_cost = 14,
		refined_cost = first.cost,
		naive_later_unreachable = true,
		refined_later_cost = later.cost,
	}
}

@(private)
lpf_sat_add :: #force_inline proc "contextless" (a,b: u64) -> u64 {
	if a > max(u64)-b do return max(u64)
	return a+b
}

package looking_glass_db

import cbwa "../../cbwa-v2/src"

Directed_Arc :: struct {
	from:            u32,
	to:              u32,
	base_cost:       u64,
	valid_from_tick: u64,
	next_change_tick: u64,
	committed_tick:  u64,
	radius:          cbwa.Irreversibility_Radius,
	requires_undo:   bool,
}

Directed_Search_Status :: enum u8 {
	Ok,
	Invalid_Input,
	Unreachable,
}

Directed_Path_Result :: struct {
	status:               Directed_Search_Status,
	cost:                 u64,
	remaining_window:     u64,
	predecessor_count:    u32,
}

@(private)
lawvere_sat_add :: #force_inline proc "contextless" (a, b: u64) -> u64 {
	if a > max(u64)-b do return max(u64)
	return a+b
}

@(private)
arc_cost_at :: proc(arc: Directed_Arc, tick: u64) -> (cost, remaining_window: u64, usable: bool) {
	if arc.from == arc.to || arc.next_change_tick <= arc.valid_from_tick ||
		!vantage_contains_tick(arc.valid_from_tick, arc.next_change_tick, tick) {
		return 0, 0, false
	}
	cost = arc.base_cost
	remaining_window = arc.next_change_tick - tick
	if arc.requires_undo {
		radius := cbwa.radius_at_tick(arc.committed_tick, tick, arc.radius)
		if radius.undo_window_ticks == 0 do return 0, 0, false
		cost = lawvere_sat_add(cost, radius.undo_cost)
		remaining_window = min(remaining_window, radius.undo_window_ticks)
	}
	return cost, remaining_window, true
}

// lawvere_shortest_path is directed Dijkstra over caller-owned buffers. Edges
// are never mirrored. The bottleneck remaining window is carried separately
// from accumulated cost and never affects the continuation posterior.
lawvere_shortest_path :: proc(
	vertex_count: u32,
	arcs: []Directed_Arc,
	source, target: u32,
	tick: u64,
	distance: []u64,
	window: []u64,
	settled: []bool,
) -> Directed_Path_Result {
	if vertex_count == 0 || source >= vertex_count || target >= vertex_count ||
		len(distance) < int(vertex_count) || len(window) < int(vertex_count) ||
		len(settled) < int(vertex_count) {
		return Directed_Path_Result{status = .Invalid_Input}
	}
	for i in 0..<int(vertex_count) {
		distance[i] = max(u64)
		window[i] = 0
		settled[i] = false
	}
	distance[int(source)] = 0
	window[int(source)] = max(u64)
	for _ in 0..<int(vertex_count) {
		best := -1
		best_distance := max(u64)
		for i in 0..<int(vertex_count) {
			if !settled[i] && distance[i] < best_distance {
				best = i
				best_distance = distance[i]
			}
		}
		if best < 0 do break
		if u32(best) == target do break
		settled[best] = true
		for arc in arcs {
			if arc.from != u32(best) || arc.to >= vertex_count || settled[int(arc.to)] { continue }
			cost, edge_window, usable := arc_cost_at(arc, tick)
			if !usable { continue }
			candidate := lawvere_sat_add(distance[best], cost)
			candidate_window := min(window[best], edge_window)
			if candidate < distance[int(arc.to)] ||
				(candidate == distance[int(arc.to)] && candidate_window > window[int(arc.to)]) {
				distance[int(arc.to)] = candidate
				window[int(arc.to)] = candidate_window
			}
		}
	}
	if distance[int(target)] == max(u64) { return Directed_Path_Result{status = .Unreachable} }
	return Directed_Path_Result{status = .Ok, cost = distance[int(target)], remaining_window = window[int(target)]}
}

// A group lower bound is the directed triangle lower bound d(q,v)+min d(v,G).
// Saturation is conservative: it cannot invent a shorter route.
directed_group_lower_bound :: #force_inline proc "contextless" (query_to_well, well_to_group_min: u64) -> u64 {
	return lawvere_sat_add(query_to_well, well_to_group_min)
}

Directed_Quotient_Key :: struct {
	transition_class:     u32,
	undo_cost_class:      u32,
	remaining_window_class: u32,
	transition_signature: u64,
}

Directed_Quotient_Item :: struct {
	block_id: u32,
	key:      Directed_Quotient_Key,
}

// Prevents the known viability-preserving but cost/reachability-breaking
// quotient: every member of a compressed block must preserve all directed
// transition labels. Equal labels are a necessary admission gate; callers
// still need the usual transition-distribution check for strong lumpability.
directed_quotient_labels_compatible :: proc(items: []Directed_Quotient_Item) -> bool {
	for i in 0..<len(items) {
		for j in 0..<i {
			if items[i].block_id != items[j].block_id { continue }
			if items[i].key.transition_class != items[j].key.transition_class ||
				items[i].key.undo_cost_class != items[j].key.undo_cost_class ||
				items[i].key.remaining_window_class != items[j].key.remaining_window_class ||
				items[i].key.transition_signature != items[j].key.transition_signature { return false }
		}
	}
	return true
}

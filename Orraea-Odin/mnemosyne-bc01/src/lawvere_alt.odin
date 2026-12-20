package mnemosyne_bc01

import "core:math"
import cbwa "../../cbwa-v2/src"

LAWVERE_MAX_LANDMARKS :: 16
VIABILITY_MAX_NODES :: 256
VIABILITY_Q40 :: u64(1)<<40

Lawvere_Input_Edge :: struct {
	src:          u32,
	dst:          u32,
	base_cost:    f64,
	component_id: u32,	// binds the edge to an imported cbwa undo-radius record
}

Lawvere_Edge :: struct {
	dst:          u32,
	component_id: u32,
	cost:         f64,
}

Lawvere_ALT_Error :: enum u8 {
	None,
	Invalid_Graph,
	Invalid_Landmark,
	Allocation_Failed,
	Cost_Quotient_Tick_Stale,
	Unreachable,
	Scratch_Mismatch,
}

Lawvere_ALT_Index :: struct {
	node_count:       u32,
	edge_count:       u32,
	landmark_count:   u32,
	valid_from_tick:  u64,
	next_change_tick: u64,
	forward_offsets: []u32,
	forward_edges:   []Lawvere_Edge,
	reverse_offsets: []u32,
	reverse_edges:   []Lawvere_Edge,
	landmark_nodes:  []u32,
	from_landmark:   []f64,	// d(L -> v), row-major by landmark
	to_landmark:     []f64,	// d(v -> L), row-major by landmark
	radii:           []cbwa.Irreversibility_Radius,
}

Lawvere_ALT_Scratch :: struct {
	dist:       []f64,
	visit_stamp:[]u32,
	seen_stamp: []u32,
	heap_nodes: []u32,
	heap_keys:  []f64,
	heap_pos:   []i32,
	heap_len:   u32,
	stamp:      u32,
}

Lawvere_ALT_Result :: struct {
	distance:       f64,
	settled_nodes:  u32,
	status:         Lawvere_ALT_Error,
}

lawvere_index_init :: proc(
	index: ^Lawvere_ALT_Index,
	node_count: int,
	input_edges: []Lawvere_Input_Edge,
	radii: []cbwa.Irreversibility_Radius,
	landmarks: []u32,
	valid_from_tick, next_change_tick: u64,
	allocator := context.allocator,
) -> Lawvere_ALT_Error {
	if index == nil || node_count < 2 || len(input_edges) == 0 || len(landmarks) == 0 || len(landmarks) > LAWVERE_MAX_LANDMARKS || next_change_tick <= valid_from_tick do return .Invalid_Graph
	for e in input_edges {
		if e.src >= u32(node_count) || e.dst >= u32(node_count) || e.component_id >= u32(len(radii)) || math.is_nan(e.base_cost) || math.is_inf(e.base_cost) || e.base_cost < 0 do return .Invalid_Graph
	}
	for l in landmarks do if l >= u32(node_count) do return .Invalid_Landmark
	effective_next_tick := next_change_tick
	for radius in radii {
		// A finite remaining window changes at the next world tick. A static ALT
		// table must be rebuilt at that boundary; infinite and already-locked
		// windows do not force a refresh by themselves.
		if radius.undo_window_ticks > 0 && radius.undo_window_ticks < max(u64) {
			boundary := valid_from_tick+1
			if boundary <= valid_from_tick do return .Invalid_Graph
			effective_next_tick=min(effective_next_tick,boundary)
		}
	}
	if effective_next_tick <= valid_from_tick do return .Invalid_Graph
	index^ = {}
	index.node_count, index.edge_count = u32(node_count), u32(len(input_edges))
	index.landmark_count = u32(len(landmarks))
	index.valid_from_tick, index.next_change_tick = valid_from_tick, effective_next_tick
	index.forward_offsets = make([]u32, node_count+1, allocator)
	index.reverse_offsets = make([]u32, node_count+1, allocator)
	index.forward_edges = make([]Lawvere_Edge, len(input_edges), allocator)
	index.reverse_edges = make([]Lawvere_Edge, len(input_edges), allocator)
	index.landmark_nodes = make([]u32, len(landmarks), allocator)
	index.from_landmark = make([]f64, len(landmarks)*node_count, allocator)
	index.to_landmark = make([]f64, len(landmarks)*node_count, allocator)
	index.radii = make([]cbwa.Irreversibility_Radius, len(radii), allocator)
	for i in 0..<len(radii) do index.radii[i] = radii[i]
	for i in 0..<len(landmarks) do index.landmark_nodes[i] = landmarks[i]
	for e in input_edges {
		index.forward_offsets[int(e.src)+1] += 1
		index.reverse_offsets[int(e.dst)+1] += 1
	}
	for i in 1..<len(index.forward_offsets) {
		index.forward_offsets[i] += index.forward_offsets[i-1]
		index.reverse_offsets[i] += index.reverse_offsets[i-1]
	}
	fwd_cursor := make([]u32, node_count, allocator)
	rev_cursor := make([]u32, node_count, allocator)
	defer delete(fwd_cursor, allocator)
	defer delete(rev_cursor, allocator)
	for i in 0..<node_count { fwd_cursor[i] = index.forward_offsets[i]; rev_cursor[i] = index.reverse_offsets[i] }
	for e in input_edges {
		fi := fwd_cursor[int(e.src)]
		ri := rev_cursor[int(e.dst)]
		index.forward_edges[int(fi)] = Lawvere_Edge{dst=e.dst, component_id=e.component_id, cost=e.base_cost}
		index.reverse_edges[int(ri)] = Lawvere_Edge{dst=e.src, component_id=e.component_id, cost=e.base_cost}
		fwd_cursor[int(e.src)] += 1
		rev_cursor[int(e.dst)] += 1
	}
	// Precompute exact directed landmark maps using deterministic O(N^2 + E) Dijkstra.
	tmp_dist := make([]f64, node_count, allocator)
	tmp_done := make([]bool, node_count, allocator)
	defer delete(tmp_dist, allocator)
	defer delete(tmp_done, allocator)
	for li in 0..<len(landmarks) {
		lawvere_dijkstra_dense(index.forward_offsets, index.forward_edges, landmarks[li], tmp_dist, tmp_done)
		copy(index.from_landmark[li*node_count:(li+1)*node_count], tmp_dist)
		lawvere_dijkstra_dense(index.reverse_offsets, index.reverse_edges, landmarks[li], tmp_dist, tmp_done)
		copy(index.to_landmark[li*node_count:(li+1)*node_count], tmp_dist)
	}
	return .None
}

lawvere_index_destroy :: proc(index: ^Lawvere_ALT_Index, allocator := context.allocator) {
	if index == nil do return
	delete(index.forward_offsets, allocator); delete(index.forward_edges, allocator)
	delete(index.reverse_offsets, allocator); delete(index.reverse_edges, allocator)
	delete(index.landmark_nodes, allocator); delete(index.from_landmark, allocator)
	delete(index.to_landmark, allocator); delete(index.radii, allocator)
	index^ = {}
}

lawvere_scratch_init :: proc(scratch: ^Lawvere_ALT_Scratch, node_count: int, allocator := context.allocator) -> bool {
	if scratch == nil || node_count < 1 do return false
	scratch^ = {}
	scratch.dist = make([]f64, node_count, allocator)
	scratch.visit_stamp = make([]u32, node_count, allocator)
	scratch.seen_stamp = make([]u32, node_count, allocator)
	scratch.heap_nodes = make([]u32, node_count, allocator)
	scratch.heap_keys = make([]f64, node_count, allocator)
	scratch.heap_pos = make([]i32, node_count, allocator)
	return true
}

lawvere_scratch_destroy :: proc(scratch: ^Lawvere_ALT_Scratch, allocator := context.allocator) {
	if scratch == nil do return
	delete(scratch.dist, allocator); delete(scratch.visit_stamp, allocator)
	delete(scratch.seen_stamp, allocator); delete(scratch.heap_nodes, allocator)
	delete(scratch.heap_keys, allocator); delete(scratch.heap_pos, allocator)
	scratch^ = {}
}

@(private)
lawvere_dijkstra_dense :: proc(offsets: []u32, edges: []Lawvere_Edge, source: u32, dist: []f64, done: []bool) {
	n := len(offsets)-1
	for i in 0..<n { dist[i] = math.inf_f64(1); done[i] = false }
	dist[int(source)] = 0
	for _ in 0..<n {
		best := -1
		for i in 0..<n { if !done[i] && (best < 0 || dist[i] < dist[best]) do best = i }
		if best < 0 || math.is_inf(dist[best]) do break
		done[best] = true
		for ei in int(offsets[best])..<int(offsets[best+1]) {
			e := edges[ei]
			candidate := dist[best]+e.cost
			if candidate < dist[int(e.dst)] do dist[int(e.dst)] = candidate
		}
	}
}

@(private)
lawvere_less :: proc(ak: f64, an: u32, bk: f64, bn: u32) -> bool {
	return ak < bk || (ak == bk && an < bn)
}

@(private)
lawvere_heap_swap :: proc(s: ^Lawvere_ALT_Scratch, a, b: int) {
	s.heap_nodes[a], s.heap_nodes[b] = s.heap_nodes[b], s.heap_nodes[a]
	s.heap_keys[a], s.heap_keys[b] = s.heap_keys[b], s.heap_keys[a]
	s.heap_pos[int(s.heap_nodes[a])], s.heap_pos[int(s.heap_nodes[b])] = i32(a), i32(b)
}

@(private)
lawvere_heap_up :: proc(s: ^Lawvere_ALT_Scratch, at: int) {
	i := at
	for i > 0 {
		p := (i-1)/2
		if !lawvere_less(s.heap_keys[i], s.heap_nodes[i], s.heap_keys[p], s.heap_nodes[p]) do break
		lawvere_heap_swap(s, i, p)
		i = p
	}
}

@(private)
lawvere_heap_down :: proc(s: ^Lawvere_ALT_Scratch, at: int) {
	i := at
	for {
		l := i*2+1
		if l >= int(s.heap_len) do break
		r := l+1
		b := l
		if r < int(s.heap_len) && lawvere_less(s.heap_keys[r], s.heap_nodes[r], s.heap_keys[l], s.heap_nodes[l]) do b = r
		if !lawvere_less(s.heap_keys[b], s.heap_nodes[b], s.heap_keys[i], s.heap_nodes[i]) do break
		lawvere_heap_swap(s, i, b)
		i = b
	}
}

@(private)
lawvere_heap_decrease :: proc(s: ^Lawvere_ALT_Scratch, node: u32, key: f64) -> bool {
	pos := s.heap_pos[int(node)]
	if pos < 0 {
		if int(s.heap_len) >= len(s.heap_nodes) do return false
		pos = i32(s.heap_len)
		s.heap_len += 1
		s.heap_nodes[int(pos)], s.heap_keys[int(pos)] = node, key
		s.heap_pos[int(node)] = pos
	} else {
		if key >= s.heap_keys[int(pos)] do return true
		s.heap_keys[int(pos)] = key
	}
	lawvere_heap_up(s, int(pos))
	return true
}

@(private)
lawvere_heap_pop :: proc(s: ^Lawvere_ALT_Scratch) -> (node: u32, key: f64, ok: bool) {
	if s.heap_len == 0 do return
	node, key, ok = s.heap_nodes[0], s.heap_keys[0], true
	s.heap_pos[int(node)] = -1
	s.heap_len -= 1
	if s.heap_len > 0 {
		s.heap_nodes[0], s.heap_keys[0] = s.heap_nodes[int(s.heap_len)], s.heap_keys[int(s.heap_len)]
		s.heap_pos[int(s.heap_nodes[0])] = 0
		lawvere_heap_down(s, 0)
	}
	return node, key, ok
}

@(private)
lawvere_alt_heuristic :: proc(index: ^Lawvere_ALT_Index, node, target: u32) -> f64 {
	h: f64 = 0
	n := int(index.node_count)
	for li in 0..<int(index.landmark_count) {
		base := li*n
		lt, ln := index.from_landmark[base+int(target)], index.from_landmark[base+int(node)]
		nl, tl := index.to_landmark[base+int(node)], index.to_landmark[base+int(target)]
		if !math.is_inf(lt) && !math.is_inf(ln) do h = max(h, lt-ln)
		if !math.is_inf(nl) && !math.is_inf(tl) do h = max(h, nl-tl)
	}
	return max(0.0, h)
}

lawvere_alt_query :: proc(index: ^Lawvere_ALT_Index, scratch: ^Lawvere_ALT_Scratch, source, target: u32, tick: u64) -> Lawvere_ALT_Result {
	result := Lawvere_ALT_Result{status=.Invalid_Graph}
	if index == nil || scratch == nil || source >= index.node_count || target >= index.node_count || len(scratch.dist) != int(index.node_count) do return result
	if tick < index.valid_from_tick || tick >= index.next_change_tick { result.status=.Cost_Quotient_Tick_Stale; return result }
	for ri in 0..<len(index.radii) {
		// Refuse if a finite undo window changed since this index was built, even
		// when a caller supplied an over-wide external next-change stamp.
		current := cbwa.radius_at_tick(index.valid_from_tick,tick,index.radii[ri])
		baseline := index.radii[ri]
		if current.undo_cost != baseline.undo_cost || current.undo_window_ticks != baseline.undo_window_ticks ||
			current.escaped_microbits_lower != baseline.escaped_microbits_lower || current.escaped_microbits_upper != baseline.escaped_microbits_upper {
			result.status=.Cost_Quotient_Tick_Stale
			return result
		}
	}
	scratch.stamp += 1
	if scratch.stamp == 0 {
		for i in 0..<len(scratch.seen_stamp) { scratch.seen_stamp[i]=0; scratch.visit_stamp[i]=0 }
		scratch.stamp = 1
	}
	stamp := scratch.stamp
	scratch.heap_len = 0
	for i in 0..<len(scratch.heap_pos) { scratch.heap_pos[i] = -1 }
	scratch.dist[int(source)] = 0
	scratch.seen_stamp[int(source)] = stamp
	if !lawvere_heap_decrease(scratch, source, lawvere_alt_heuristic(index, source, target)) { result.status=.Scratch_Mismatch; return result }
	for scratch.heap_len > 0 {
		node, _, ok := lawvere_heap_pop(scratch)
		if !ok do break
		if scratch.visit_stamp[int(node)] == stamp do continue
		scratch.visit_stamp[int(node)] = stamp
		result.settled_nodes += 1
		if node == target { result.distance=scratch.dist[int(node)]; result.status=.None; return result }
		for ei in int(index.forward_offsets[int(node)])..<int(index.forward_offsets[int(node)+1]) {
			e := index.forward_edges[ei]
			if scratch.visit_stamp[int(e.dst)] == stamp do continue
			cand := scratch.dist[int(node)]+e.cost
			if scratch.seen_stamp[int(e.dst)] != stamp || cand < scratch.dist[int(e.dst)] {
				scratch.dist[int(e.dst)] = cand
				scratch.seen_stamp[int(e.dst)] = stamp
				if !lawvere_heap_decrease(scratch, e.dst, cand+lawvere_alt_heuristic(index, e.dst, target)) { result.status=.Scratch_Mismatch; return result }
			}
		}
	}
	result.status = .Unreachable
	return result
}

Viability_Edge :: struct { src: u16, dst: u16, p_q40: u64 }
Viability_Error :: enum u8 { None, Invalid_Model, No_Convergence }

// Exact Q40 receding-horizon greatest fixed point. Directed-cost routing is independent.
viability_greatest_fixed_point :: proc(
	node_count: int,
	edges: []Viability_Edge,
	horizon: int,
	delta_q40: u64,
	initial_allowed: []bool,
	viable_out: []bool,
	max_outer_iterations: int,
) -> Viability_Error {
	if node_count < 1 || node_count > VIABILITY_MAX_NODES || horizon < 1 || len(initial_allowed) < node_count || len(viable_out) < node_count || delta_q40 > VIABILITY_Q40 || max_outer_iterations < 1 do return .Invalid_Model
	row_sums: [VIABILITY_MAX_NODES]u128
	for e in edges {
		if int(e.src) >= node_count || int(e.dst) >= node_count || e.p_q40 > VIABILITY_Q40 do return .Invalid_Model
		row_sums[int(e.src)] += u128(e.p_q40)
	}
	for i in 0..<node_count do if row_sums[i] != u128(VIABILITY_Q40) do return .Invalid_Model
	for i in 0..<node_count do viable_out[i] = initial_allowed[i]
	v0, v1: [VIABILITY_MAX_NODES]u64
	for outer in 0..<max_outer_iterations {
		changed := false
		for i in 0..<node_count do v0[i] = 0 if !viable_out[i] else VIABILITY_Q40
		for _ in 0..<horizon {
			v1 = {}
			row_mass: [VIABILITY_MAX_NODES]u128
			for e in edges {
				if viable_out[int(e.src)] do row_mass[int(e.src)] += u128(e.p_q40)*u128(v0[int(e.dst)])
			}
			for i in 0..<node_count do v1[i] = u64(row_mass[i]/u128(VIABILITY_Q40))
			v0 = v1
		}
		for s in 0..<node_count {
			if viable_out[s] && v0[s] < VIABILITY_Q40-delta_q40 { viable_out[s]=false; changed=true }
		}
		if !changed do return .None
		if outer == max_outer_iterations-1 do return .No_Convergence
	}
	return .No_Convergence
}

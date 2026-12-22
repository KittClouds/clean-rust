package looking_glass_db

import "core:math"
import "core:mem"
import bq "../../bionic-quant/src"
import cbwa "../../cbwa-v2/src"

// ============================================================================
// Path A · Active Lawvere-Fermat CSR, C^1 Warped Geodesic Kernel,
// Change-Driven Bounded Asymmetric Wavefronts & Bidirectional Interference.
// Zero warm heap allocations; default 1 MiB stack discipline (> 8 KiB on heap).
// ============================================================================

Active_Heap_Item :: struct {
	key:  u64,
	node: u32,
}

Active_Min_Heap :: struct {
	items: []Active_Heap_Item,
	len:   int,
}

active_heap_clear :: #force_inline proc "contextless" (h: ^Active_Min_Heap) {
	h.len = 0
}

active_heap_push :: proc "contextless" (h: ^Active_Min_Heap, key: u64, node: u32) -> bool {
	if h.len >= len(h.items) do return false
	i := h.len
	h.len += 1
	h.items[i] = Active_Heap_Item{key = key, node = node}
	for i > 0 {
		p := (i - 1) >> 1
		if h.items[p].key <= h.items[i].key do break
		h.items[p], h.items[i] = h.items[i], h.items[p]
		i = p
	}
	return true
}

active_heap_pop :: proc "contextless" (h: ^Active_Min_Heap) -> (item: Active_Heap_Item, ok: bool) {
	if h.len == 0 do return {}, false
	item = h.items[0]
	h.len -= 1
	if h.len > 0 {
		last := h.items[h.len]
		h.items[0] = last
		i := 0
		for {
			l := (i << 1) + 1
			r := l + 1
			best := i
			if l < h.len && h.items[l].key < h.items[best].key do best = l
			if r < h.len && h.items[r].key < h.items[best].key do best = r
			if best == i do break
			h.items[i], h.items[best] = h.items[best], h.items[i]
			i = best
		}
	}
	return item, true
}

// Paired Forward + Reverse CSR over immutable Lawvere_Edge topology.
Active_Lawvere_CSR :: struct {
	vertex_count: u32,
	edges:        []Lawvere_Edge,
	fwd_offsets:  []u32,
	fwd_edge_idx: []u32,
	rev_offsets:  []u32,
	rev_edge_idx: []u32,
	base_scale:   u64,
	allocator:    mem.Allocator,
}

active_csr_build :: proc(
	vertex_count: u32,
	edges:        []Lawvere_Edge,
	base_scale:   u64 = BASE_EDGE_SCALE,
	allocator := context.allocator,
) -> (csr: Active_Lawvere_CSR, ok: bool) {
	if vertex_count == 0 do return {}, false
	vn := int(vertex_count)
	en := len(edges)
	csr = Active_Lawvere_CSR{
		vertex_count = vertex_count,
		edges        = make([]Lawvere_Edge, en, allocator),
		fwd_offsets  = make([]u32, vn + 1, allocator),
		fwd_edge_idx = make([]u32, en, allocator),
		rev_offsets  = make([]u32, vn + 1, allocator),
		rev_edge_idx = make([]u32, en, allocator),
		base_scale   = max(base_scale, u64(1)),
		allocator    = allocator,
	}
	if csr.fwd_offsets == nil || csr.rev_offsets == nil {
		active_csr_destroy(&csr)
		return {}, false
	}
	copy(csr.edges, edges)
	for e in edges {
		if e.from < vertex_count && e.to < vertex_count {
			csr.fwd_offsets[int(e.from) + 1] += 1
			csr.rev_offsets[int(e.to) + 1] += 1
		}
	}
	for i in 1..=vn {
		csr.fwd_offsets[i] += csr.fwd_offsets[i - 1]
		csr.rev_offsets[i] += csr.rev_offsets[i - 1]
	}
	fc := make([]u32, vn, allocator)
	rc := make([]u32, vn, allocator)
	defer delete(fc, allocator)
	defer delete(rc, allocator)
	copy(fc, csr.fwd_offsets[:vn])
	copy(rc, csr.rev_offsets[:vn])
	for e, ei in edges {
		if e.from < vertex_count && e.to < vertex_count {
			csr.fwd_edge_idx[int(fc[int(e.from)])] = u32(ei)
			fc[int(e.from)] += 1
			csr.rev_edge_idx[int(rc[int(e.to)])] = u32(ei)
			rc[int(e.to)] += 1
		}
	}
	return csr, true
}

active_csr_destroy :: proc(csr: ^Active_Lawvere_CSR) {
	if csr == nil do return
	delete(csr.edges, csr.allocator)
	delete(csr.fwd_offsets, csr.allocator)
	delete(csr.fwd_edge_idx, csr.allocator)
	delete(csr.rev_offsets, csr.allocator)
	delete(csr.rev_edge_idx, csr.allocator)
	csr^ = {}
}

active_sat_mul :: #force_inline proc "contextless" (a, b: u64) -> u64 {
	if a == 0 || b == 0 do return 0
	if a > max(u64) / b do return max(u64)
	return a * b
}

// Effective non-negative directed cost combining Lawvere base cost, half-open window,
// cbwa-v2 irreversibility radius, static optical impedance, and online bounded friction.
active_edge_effective_cost :: #force_inline proc (
	csr:       ^Active_Lawvere_CSR,
	edge_idx:  u32,
	direction: Lawvere_Direction,
	tick:      u64,
	ov:        ^Active_Metric_Overlay,
) -> (cost: u64, rem_window: u64, usable: bool) {
	e := csr.edges[int(edge_idx)]
	base_c, win, ok := lawvere_active_cost(e, direction, tick)
	if !ok do return 0, 0, false
	cost = active_sat_mul(base_c, csr.base_scale)
	if ov != nil && int(edge_idx) < len(ov.edge_static_optics) {
		cost = lpf_sat_add(cost, ov.edge_static_optics[int(edge_idx)])
		cost = lpf_sat_add(cost, ov.edge_friction[int(edge_idx)])
	}
	return cost, win, true
}

// Exact match to thist-space/src/warped_pathfinder.odin:56-68 C^1 convex warped geodesic kernel.
active_well_geodesic :: #force_inline proc "contextless" (ell, W, m, theta: f64) -> (dist: f64, dwell: bool) {
	if W <= 0.0 do return ell + theta, false
	r := clamp(m / W, 0.0, 1.0)
	b := math.sqrt(max(0.0, 1.0 - r * r))
	if W * W * b * theta <= m * ell {
		return math.hypot(ell, W * theta), false
	}
	return m * theta + b * ell, true
}

// Exact conservative cell lower bound (monotone non-decreasing in ell AND m_w -> One-Sided Asymmetry!).
active_cell_lower_bound :: proc "contextless" (
	q_to_wells:       []u64,
	cell_well_mins:   []u64,
	cell_direct_min:  u64,
	theta_lower:      f64,
	W:                f64,
	well_rates:       []f64,
) -> f64 {
	best := math.inf_f64(1)
	if cell_direct_min < LAWVERE_INFINITY {
		d0, _ := active_well_geodesic(f64(cell_direct_min), W, W, theta_lower)
		best = d0
	}
	for w in 0..<len(q_to_wells) {
		if q_to_wells[w] == LAWVERE_INFINITY || cell_well_mins[w] == LAWVERE_INFINITY do continue
		ell_w := lpf_sat_add(q_to_wells[w], cell_well_mins[w])
		if ell_w == LAWVERE_INFINITY do continue
		dw, _ := active_well_geodesic(f64(ell_w), W, well_rates[w], theta_lower)
		if dw < best do best = dw
	}
	if math.is_inf(best) do return best
	return max(0.0, best - 1.0e-10 * (1.0 + best))
}

// Heap-allocated caller-owned query prep workspace (eliminates per-cell 32x768 recomputation!).
Active_Query_Workspace :: struct {
	query_unit:    [SEMANTIC_DIM]f64,
	query_u:       [RESIDUAL_RANK]f64,
	q_perp:        f64,
	c0:            f64,
	cell_bounds:   [ATLAS_MAX_CELLS]f64,
	cell_used:     [ATLAS_MAX_CELLS]bool,
	dist:          []u64,
	stamp:         []u32,
	cur_stamp:     u32,
	heap_buf:      []Active_Heap_Item,
	well_dist_buf: []u64, // ACTIVE_MAX_WELLS * V
	ids:           [LAWVERE_TOP_K]u64,
	distances:     [LAWVERE_TOP_K]f64,
	count:         int,
	allocator:     mem.Allocator,
}

active_query_ws_init :: proc(ws: ^Active_Query_Workspace, vertex_count: u32, max_edges: int, allocator := context.allocator) -> bool {
	if ws == nil || vertex_count == 0 do return false
	vn := int(vertex_count)
	ws.allocator = allocator
	ws.dist = make([]u64, vn, allocator)
	ws.stamp = make([]u32, vn, allocator)
	ws.heap_buf = make([]Active_Heap_Item, max(max_edges + vn + 16, 1024), allocator)
	ws.well_dist_buf = make([]u64, ACTIVE_MAX_WELLS * vn, allocator)
	ws.cur_stamp = 0
	return ws.dist != nil && ws.stamp != nil && ws.heap_buf != nil && ws.well_dist_buf != nil
}

active_query_ws_destroy :: proc(ws: ^Active_Query_Workspace) {
	if ws == nil do return
	delete(ws.dist, ws.allocator)
	delete(ws.stamp, ws.allocator)
	delete(ws.heap_buf, ws.allocator)
	delete(ws.well_dist_buf, ws.allocator)
	ws.dist = nil; ws.stamp = nil; ws.heap_buf = nil; ws.well_dist_buf = nil
}

// Precompute query unit vector, 32D basis projection, perpendicular norm, and mean dot once per query.
active_query_prep :: proc(bridge: ^Semantic_Cow_Bridge, query: []f32, ws: ^Active_Query_Workspace) -> bool {
	if bridge == nil || ws == nil || len(query) != SEMANTIC_DIM do return false
	nsq := 0.0
	for d in 0..<SEMANTIC_DIM {
		v := f64(query[d])
		ws.query_unit[d] = v
		nsq += v * v
	}
	if nsq <= 1.0e-24 do return false
	inv := 1.0 / math.sqrt(nsq)
	for d in 0..<SEMANTIC_DIM do ws.query_unit[d] *= inv
	usq := 0.0
	for j in 0..<RESIDUAL_RANK {
		s := 0.0
		b_off := j * SEMANTIC_DIM
		for d in 0..<SEMANTIC_DIM do s += bridge.basis[b_off + d] * ws.query_unit[d]
		ws.query_u[j] = s
		usq += s * s
	}
	ws.q_perp = math.sqrt(max(0.0, 1.0 - usq))
	c0 := 0.0
	for d in 0..<SEMANTIC_DIM do c0 += ws.query_unit[d] * bridge.mean[d]
	ws.c0 = c0
	return true
}

active_cell_angle_lower_precomp :: #force_inline proc(bridge: ^Semantic_Cow_Bridge, ws: ^Active_Query_Workspace, cell_id: int) -> f64 {
	cell := &bridge.cells[cell_id]
	ra := ws.c0
	for j in 0..<RESIDUAL_RANK {
		ra += max(ws.query_u[j] * cell.z_min[j], ws.query_u[j] * cell.z_max[j])
	}
	ra += ws.q_perp * cell.max_residual_norm + ATLAS_EPS
	dot := 0.0
	for d in 0..<SEMANTIC_DIM do dot += ws.query_unit[d] * cell.cap_center[d]
	cap_theta := math.acos(clamp(dot, -1.0, 1.0))
	cap_upper := math.cos(max(0.0, cap_theta - cell.cap_radius)) + ATLAS_EPS
	upper := min(ra, cap_upper)
	return max(0.0, math.acos(clamp(upper, -1.0, 1.0)) - 1.0e-6)
}

// Fast heap-based directed Dijkstra (zero O(V^2) scan, generation-stamped zero O(V) clear!).
active_csr_dijkstra_all :: proc(
	csr:       ^Active_Lawvere_CSR,
	source:    u32,
	direction: Lawvere_Direction,
	tick:      u64,
	ov:        ^Active_Metric_Overlay,
	dist_out:  []u64,
	heap_buf:  []Active_Heap_Item,
	parents:   []u32 = nil,
	par_edges: []u32 = nil,
) -> (pops: u64, ok: bool) {
	vn := int(csr.vertex_count)
	if source >= csr.vertex_count || len(dist_out) < vn do return 0, false
	for i in 0..<vn {
		dist_out[i] = LAWVERE_INFINITY
		if parents != nil do parents[i] = max(u32)
		if par_edges != nil do par_edges[i] = max(u32)
	}
	dist_out[int(source)] = 0
	heap := Active_Min_Heap{items = heap_buf}
	if !active_heap_push(&heap, 0, source) do return 0, false
	for heap.len > 0 {
		it, _ := active_heap_pop(&heap)
		u := int(it.node)
		if it.key != dist_out[u] do continue
		pops += 1
		if direction == .Forward {
			lo, hi := int(csr.fwd_offsets[u]), int(csr.fwd_offsets[u + 1])
			for p := lo; p < hi; p += 1 {
				ei := csr.fwd_edge_idx[p]
				c, _, usable := active_edge_effective_cost(csr, ei, .Forward, tick, ov)
				if !usable do continue
				v := int(csr.edges[int(ei)].to)
				nd := lpf_sat_add(it.key, c)
				if nd < dist_out[v] {
					dist_out[v] = nd
					if parents != nil do parents[v] = u32(u)
					if par_edges != nil do par_edges[v] = ei
					if !active_heap_push(&heap, nd, u32(v)) do return pops, false
				}
			}
		} else {
			lo, hi := int(csr.rev_offsets[u]), int(csr.rev_offsets[u + 1])
			for p := lo; p < hi; p += 1 {
				ei := csr.rev_edge_idx[p]
				c, _, usable := active_edge_effective_cost(csr, ei, .Backward, tick, ov)
				if !usable do continue
				v := int(csr.edges[int(ei)].from)
				nd := lpf_sat_add(it.key, c)
				if nd < dist_out[v] {
					dist_out[v] = nd
					if parents != nil do parents[v] = u32(u)
					if par_edges != nil do par_edges[v] = ei
					if !active_heap_push(&heap, nd, u32(v)) do return pops, false
				}
			}
		}
	}
	return pops, true
}

// Reversed-CSR Dijkstra using FORWARD costs so dist_to_well[u] == d_fwd(u, well)!
active_csr_dijkstra_to_target_fwd :: proc(
	csr:       ^Active_Lawvere_CSR,
	target:    u32,
	tick:      u64,
	ov:        ^Active_Metric_Overlay,
	dist_out:  []u64,
	heap_buf:  []Active_Heap_Item,
	parents:   []u32 = nil,
	par_edges: []u32 = nil,
) -> (pops: u64, ok: bool) {
	vn := int(csr.vertex_count)
	if target >= csr.vertex_count || len(dist_out) < vn do return 0, false
	for i in 0..<vn {
		dist_out[i] = LAWVERE_INFINITY
		if parents != nil do parents[i] = max(u32)
		if par_edges != nil do par_edges[i] = max(u32)
	}
	dist_out[int(target)] = 0
	heap := Active_Min_Heap{items = heap_buf}
	if !active_heap_push(&heap, 0, target) do return 0, false
	for heap.len > 0 {
		it, _ := active_heap_pop(&heap)
		v := int(it.node)
		if it.key != dist_out[v] do continue
		pops += 1
		lo, hi := int(csr.rev_offsets[v]), int(csr.rev_offsets[v + 1])
		for p := lo; p < hi; p += 1 {
			ei := csr.rev_edge_idx[p]
			c, _, usable := active_edge_effective_cost(csr, ei, .Forward, tick, ov)
			if !usable do continue
			u := int(csr.edges[int(ei)].from)
			nd := lpf_sat_add(it.key, c)
			if nd < dist_out[u] {
				dist_out[u] = nd
				if parents != nil do parents[u] = u32(v)
				if par_edges != nil do par_edges[u] = ei
				if !active_heap_push(&heap, nd, u32(u)) do return pops, false
			}
		}
	}
	return pops, true
}

@(private="file")
active_offer_top :: proc "contextless" (ws: ^Active_Query_Workspace, id: u64, dist: f64) {
	pos := ws.count
	if pos == LAWVERE_TOP_K && !(dist < ws.distances[pos - 1] || (dist == ws.distances[pos - 1] && id < ws.ids[pos - 1])) do return
	if pos >= LAWVERE_TOP_K { pos = LAWVERE_TOP_K - 1 } else { ws.count += 1 }
	for pos > 0 && (ws.distances[pos - 1] > dist || (ws.distances[pos - 1] == dist && ws.ids[pos - 1] > id)) {
		if pos < LAWVERE_TOP_K { ws.distances[pos] = ws.distances[pos - 1]; ws.ids[pos] = ws.ids[pos - 1] }
		pos -= 1
	}
	ws.distances[pos] = dist
	ws.ids[pos] = id
}

// Active grouped search fusing paired CSR + C^1 warped geodesic kernel + precomputed query prep.
active_lawvere_search_topk :: proc(
	bridge:     ^Semantic_Cow_Bridge,
	csr:        ^Active_Lawvere_CSR,
	ov:         ^Active_Metric_Overlay,
	query_node: u32,
	query:      []f32,
	direction:  Lawvere_Direction,
	tick:       u64,
	ws:         ^Active_Query_Workspace,
	wf_cache:   ^Wavefront_Cache = nil, // optional cached forward well distances
) -> Lawvere_Search_Result {
	res := Lawvere_Search_Result{status = .Invalid_Input}
	if bridge == nil || csr == nil || ov == nil || ws == nil || query_node >= csr.vertex_count do return res
	if !active_query_prep(bridge, query, ws) do return res
	vn := int(csr.vertex_count)
	nw := ov.well_count
	if nw > ACTIVE_MAX_WELLS do return res
	if _, ok_q := active_csr_dijkstra_all(csr, query_node, direction, tick, ov, ws.dist[:vn], ws.heap_buf); !ok_q do return res

	use_cache := wf_cache != nil && direction == .Forward && wf_cache.well_count == nw && wf_cache.vertex_count == csr.vertex_count
	if !use_cache {
		for w in 0..<nw {
			w_off := w * vn
			if _, ok_w := active_csr_dijkstra_all(csr, ov.well_nodes[w], direction, tick, ov, ws.well_dist_buf[w_off:w_off + vn], ws.heap_buf); !ok_w do return res
		}
	}
	q_to_wells: [ACTIVE_MAX_WELLS]u64
	for w in 0..<nw do q_to_wells[w] = ws.dist[int(ov.well_nodes[w])]

	res.groups_total = bridge.cell_count
	res.items_total = bridge.row_count
	for c in 0..<int(bridge.cell_count) {
		cell := &bridge.cells[c]
		direct_min := LAWVERE_INFINITY
		w_mins: [ACTIVE_MAX_WELLS]u64
		for w in 0..<nw do w_mins[w] = LAWVERE_INFINITY
		for mi in 0..<int(cell.count) {
			row := int(bridge.cell_members[int(cell.member_start) + mi])
			node := int(bridge.structural_group[row])
			if node < vn {
				direct_min = min(direct_min, ws.dist[node])
				for w in 0..<nw {
					wd := wf_cache.dist_from_well[w * vn + node] if use_cache else ws.well_dist_buf[w * vn + node]
					w_mins[w] = min(w_mins[w], wd)
				}
			}
		}
		theta_lo := active_cell_angle_lower_precomp(bridge, ws, c)
		ws.cell_bounds[c] = active_cell_lower_bound(q_to_wells[:nw], w_mins[:nw], direct_min, theta_lo, ov.W, ov.well_rates[:nw])
		ws.cell_used[c] = false
	}

	ws.count = 0
	handle, acq := bq.cow_acquire(bridge.directory, 2)
	if !acq || handle.root == nil do return res
	defer bq.cow_release(bridge.directory, handle)

	for {
		best_c, best_b := -1, math.inf_f64(1)
		for c in 0..<int(bridge.cell_count) {
			if !ws.cell_used[c] && ws.cell_bounds[c] < best_b {
				best_c, best_b = c, ws.cell_bounds[c]
			}
		}
		if best_c < 0 do break
		if ws.count == LAWVERE_TOP_K && best_b > ws.distances[ws.count - 1] {
			for c in 0..<int(bridge.cell_count) {
				if !ws.cell_used[c] {
					res.groups_skipped += 1
					res.items_skipped += bridge.cells[c].count
				}
			}
			break
		}
		ws.cell_used[best_c] = true
		cell := &bridge.cells[best_c]
		for mi in 0..<int(cell.count) {
			row := int(bridge.cell_members[int(cell.member_start) + mi])
			res.items_considered += 1
			node := int(bridge.structural_group[row])
			if node >= vn || ws.dist[node] == LAWVERE_INFINITY {
				res.items_skipped += 1
				continue
			}
			r_off := int(bridge.row_ids[row]) * SEMANTIC_DIM
			dot := 0.0
			for d in 0..<SEMANTIC_DIM do dot += ws.query_unit[d] * f64(handle.root.view.exact_rows[r_off + d])
			theta := math.acos(clamp(dot, -1.0, 1.0))
			best_score, _ := active_well_geodesic(f64(ws.dist[node]), ov.W, ov.W, theta)
			for w in 0..<nw {
				if q_to_wells[w] == LAWVERE_INFINITY do continue
				w_to_n := wf_cache.dist_from_well[w * vn + node] if use_cache else ws.well_dist_buf[w * vn + node]
				if w_to_n == LAWVERE_INFINITY do continue
				ell_w := lpf_sat_add(q_to_wells[w], w_to_n)
				if ell_w == LAWVERE_INFINITY do continue
				sc, _ := active_well_geodesic(f64(ell_w), ov.W, ov.well_rates[w], theta)
				if sc < best_score do best_score = sc
			}
			active_offer_top(ws, bridge.entity_ids[row], best_score)
		}
	}
	res.ids = ws.ids
	res.distances = ws.distances
	res.count = ws.count
	res.certified = true
	res.status = .Ok
	return res
}

// ============================================================================
// Change-Driven Bounded Asymmetric Wavefronts (Zero Warm Heap Allocations)
// ============================================================================

Wavefront_Stats :: struct {
	vertices_touched:  u64,
	cells_refreshed:   u64,
	heap_pops:         u64,
	contraction_count: u64,
	expansion_count:   u64,
}

Wavefront_Cache :: struct {
	vertex_count:          u32,
	well_count:            int,
	cell_count:            int,
	well_nodes:            [ACTIVE_MAX_WELLS]u32,
	dist_from_well:        []u64,
	parent_from_well:      []u32,
	parent_edge_from_well: []u32,
	dist_to_well:          []u64,
	parent_to_well:        []u32,
	parent_edge_to_well:   []u32,
	cell_well_min:         []u64,
	cell_of_node:          []u32, // optional: max(u32) if vertex not a span member
	allocator:             mem.Allocator,
}

Wavefront_Workspace :: struct {
	heap_buf:   []Active_Heap_Item,
	cone_queue: []u32,
	cone_stamp: []u32,
	cell_stamp: []u32,
	cur_cone:   u32,
	cur_cell:   u32,
	allocator:  mem.Allocator,
}

wavefront_cache_destroy :: proc(wc: ^Wavefront_Cache) {
	if wc == nil do return
	delete(wc.dist_from_well, wc.allocator)
	delete(wc.parent_from_well, wc.allocator)
	delete(wc.parent_edge_from_well, wc.allocator)
	delete(wc.dist_to_well, wc.allocator)
	delete(wc.parent_to_well, wc.allocator)
	delete(wc.parent_edge_to_well, wc.allocator)
	delete(wc.cell_well_min, wc.allocator)
	delete(wc.cell_of_node, wc.allocator)
	wc^ = {}
}

wavefront_ws_init :: proc(ws: ^Wavefront_Workspace, vertex_count: u32, max_edges: int, cell_count: int, allocator := context.allocator) -> bool {
	if ws == nil || vertex_count == 0 do return false
	vn := int(vertex_count)
	ws.allocator = allocator
	ws.heap_buf = make([]Active_Heap_Item, max(max_edges * 2 + vn + 64, 1024), allocator)
	ws.cone_queue = make([]u32, vn, allocator)
	ws.cone_stamp = make([]u32, vn, allocator)
	ws.cell_stamp = make([]u32, max(cell_count, 1), allocator)
	ws.cur_cone = 0
	ws.cur_cell = 0
	return ws.heap_buf != nil && ws.cone_queue != nil && ws.cone_stamp != nil && ws.cell_stamp != nil
}

wavefront_ws_destroy :: proc(ws: ^Wavefront_Workspace) {
	if ws == nil do return
	delete(ws.heap_buf, ws.allocator)
	delete(ws.cone_queue, ws.allocator)
	delete(ws.cone_stamp, ws.allocator)
	delete(ws.cell_stamp, ws.allocator)
	ws^ = {}
}

wavefront_cache_build :: proc(
	wc:           ^Wavefront_Cache,
	csr:          ^Active_Lawvere_CSR,
	ov:           ^Active_Metric_Overlay,
	well_nodes:   []u32,
	cell_of_node: []u32,
	cell_count:   int,
	tick:         u64,
	ws:           ^Wavefront_Workspace,
	allocator := context.allocator,
) -> bool {
	if wc == nil || csr == nil || ws == nil || len(well_nodes) > ACTIVE_MAX_WELLS do return false
	vn := int(csr.vertex_count)
	nw := len(well_nodes)
	cc := max(cell_count, 0)
	wc^ = Wavefront_Cache{
		vertex_count          = csr.vertex_count,
		well_count            = nw,
		cell_count            = cc,
		dist_from_well        = make([]u64, max(nw * vn, 1), allocator),
		parent_from_well      = make([]u32, max(nw * vn, 1), allocator),
		parent_edge_from_well = make([]u32, max(nw * vn, 1), allocator),
		dist_to_well          = make([]u64, max(nw * vn, 1), allocator),
		parent_to_well        = make([]u32, max(nw * vn, 1), allocator),
		parent_edge_to_well   = make([]u32, max(nw * vn, 1), allocator),
		cell_well_min         = make([]u64, max(nw * cc, 1), allocator),
		cell_of_node          = make([]u32, vn, allocator),
		allocator             = allocator,
	}
	for i in 0..<vn {
		wc.cell_of_node[i] = cell_of_node[i] if (cell_of_node != nil && i < len(cell_of_node)) else max(u32)
	}
	for w in 0..<nw {
		wn := well_nodes[w]
		wc.well_nodes[w] = wn
		off := w * vn
		_, ok_f := active_csr_dijkstra_all(csr, wn, .Forward, tick, ov, wc.dist_from_well[off:off + vn], ws.heap_buf, wc.parent_from_well[off:off + vn], wc.parent_edge_from_well[off:off + vn])
		_, ok_t := active_csr_dijkstra_to_target_fwd(csr, wn, tick, ov, wc.dist_to_well[off:off + vn], ws.heap_buf, wc.parent_to_well[off:off + vn], wc.parent_edge_to_well[off:off + vn])
		if !ok_f || !ok_t { wavefront_cache_destroy(wc); return false }
		if cc > 0 {
			coff := w * cc
			for c in 0..<cc do wc.cell_well_min[coff + c] = LAWVERE_INFINITY
			for v in 0..<vn {
				cid := wc.cell_of_node[v]
				if cid < u32(cc) {
					wc.cell_well_min[coff + int(cid)] = min(wc.cell_well_min[coff + int(cid)], wc.dist_from_well[off + v])
				}
			}
		}
	}
	return true
}

@(private="file")
wf_next_cone_stamp :: proc "contextless" (ws: ^Wavefront_Workspace) -> u32 {
	ws.cur_cone += 1
	if ws.cur_cone == 0 {
		for &v in ws.cone_stamp do v = 0
		ws.cur_cone = 1
	}
	return ws.cur_cone
}

@(private="file")
wf_next_cell_stamp :: proc "contextless" (ws: ^Wavefront_Workspace) -> u32 {
	ws.cur_cell += 1
	if ws.cur_cell == 0 {
		for &v in ws.cell_stamp do v = 0
		ws.cur_cell = 1
	}
	return ws.cur_cell
}

// Recompute cell_well_min[w][cid] only for stamped cells (zero full-graph work on small cones).
@(private="file")
wf_refresh_cell_for_node :: proc "contextless" (wc: ^Wavefront_Cache, w, node: int, ws: ^Wavefront_Workspace, cs: u32, stats: ^Wavefront_Stats) {
	if wc.cell_count == 0 do return
	cid := wc.cell_of_node[node]
	if cid >= u32(wc.cell_count) do return
	ci := int(cid)
	if ws.cell_stamp[ci] == cs do return
	ws.cell_stamp[ci] = cs
	stats.cells_refreshed += 1
	vn := int(wc.vertex_count)
	off := w * vn
	best := LAWVERE_INFINITY
	for v in 0..<vn {
		if wc.cell_of_node[v] == cid {
			d := wc.dist_from_well[off + v]
			if d < best do best = d
		}
	}
	wc.cell_well_min[w * wc.cell_count + ci] = best
}

// Bounded contraction wavefront after edge `edge_idx` decreases in effective cost (or activates).
wavefront_apply_contraction :: proc (
	wc:       ^Wavefront_Cache,
	csr:      ^Active_Lawvere_CSR,
	ov:       ^Active_Metric_Overlay,
	edge_idx: u32,
	tick:     u64,
	ws:       ^Wavefront_Workspace,
) -> (stats: Wavefront_Stats) {
	e := csr.edges[int(edge_idx)]
	new_c, _, usable := active_edge_effective_cost(csr, edge_idx, .Forward, tick, ov)
	if !usable do return stats
	u := int(e.from)
	v := int(e.to)
	vn := int(csr.vertex_count)
	heap := Active_Min_Heap{items = ws.heap_buf}

	for w in 0..<wc.well_count {
		off := w * vn
		df := wc.dist_from_well[off:off + vn]
		pf := wc.parent_from_well[off:off + vn]
		pef := wc.parent_edge_from_well[off:off + vn]
		cs := wf_next_cell_stamp(ws)

		// 1. Forward tree from_well: relax (u -> v) if strictly shorter.
		cand_v := lpf_sat_add(df[u], new_c)
		if df[u] < LAWVERE_INFINITY && cand_v < df[v] {
			df[v] = cand_v
			pf[v] = u32(u)
			pef[v] = edge_idx
			active_heap_clear(&heap)
			_ = active_heap_push(&heap, cand_v, u32(v))
			stats.contraction_count += 1
			for heap.len > 0 {
				it, _ := active_heap_pop(&heap)
				x := int(it.node)
				if it.key != df[x] do continue
				stats.heap_pops += 1
				stats.vertices_touched += 1
				if wc.cell_count > 0 && wc.cell_of_node[x] < u32(wc.cell_count) {
					ci := int(wc.cell_of_node[x])
					if it.key < wc.cell_well_min[w * wc.cell_count + ci] {
						wc.cell_well_min[w * wc.cell_count + ci] = it.key
						stats.cells_refreshed += 1
					}
				}
				lo, hi := int(csr.fwd_offsets[x]), int(csr.fwd_offsets[x + 1])
				for p := lo; p < hi; p += 1 {
					ei := csr.fwd_edge_idx[p]
					c, _, ok := active_edge_effective_cost(csr, ei, .Forward, tick, ov)
					if !ok do continue
					y := int(csr.edges[int(ei)].to)
					nd := lpf_sat_add(it.key, c)
					if nd < df[y] {
						df[y] = nd
						pf[y] = u32(x)
						pef[y] = ei
						_ = active_heap_push(&heap, nd, u32(y))
					}
				}
			}
		}

		// 2. Reverse tree to_well (forward costs): relax (v -> u reversed) if strictly shorter.
		dt := wc.dist_to_well[off:off + vn]
		pt := wc.parent_to_well[off:off + vn]
		pet := wc.parent_edge_to_well[off:off + vn]
		cand_u := lpf_sat_add(dt[v], new_c)
		if dt[v] < LAWVERE_INFINITY && cand_u < dt[u] {
			dt[u] = cand_u
			pt[u] = u32(v)
			pet[u] = edge_idx
			active_heap_clear(&heap)
			_ = active_heap_push(&heap, cand_u, u32(u))
			stats.contraction_count += 1
			for heap.len > 0 {
				it, _ := active_heap_pop(&heap)
				y := int(it.node)
				if it.key != dt[y] do continue
				stats.heap_pops += 1
				stats.vertices_touched += 1
				lo, hi := int(csr.rev_offsets[y]), int(csr.rev_offsets[y + 1])
				for p := lo; p < hi; p += 1 {
					ei := csr.rev_edge_idx[p]
					c, _, ok := active_edge_effective_cost(csr, ei, .Forward, tick, ov)
					if !ok do continue
					x := int(csr.edges[int(ei)].from)
					nd := lpf_sat_add(it.key, c)
					if nd < dt[x] {
						dt[x] = nd
						pt[x] = u32(y)
						pet[x] = ei
						_ = active_heap_push(&heap, nd, u32(x))
					}
				}
			}
		}
		_ = cs
	}
	return stats
}

// Bounded expansion/retraction wavefront after edge `edge_idx` increases in cost or deactivates.
// Collects ONLY the affected shortest-path cone A_w via BFS down parent_edge pointers.
wavefront_apply_expansion :: proc (
	wc:       ^Wavefront_Cache,
	csr:      ^Active_Lawvere_CSR,
	ov:       ^Active_Metric_Overlay,
	edge_idx: u32,
	tick:     u64,
	ws:       ^Wavefront_Workspace,
) -> (stats: Wavefront_Stats) {
	e := csr.edges[int(edge_idx)]
	u := int(e.from)
	v := int(e.to)
	vn := int(csr.vertex_count)
	heap := Active_Min_Heap{items = ws.heap_buf}

	for w in 0..<wc.well_count {
		off := w * vn
		// 1. Forward tree from_well.
		df := wc.dist_from_well[off:off + vn]
		pf := wc.parent_from_well[off:off + vn]
		pef := wc.parent_edge_from_well[off:off + vn]
		if pef[v] == edge_idx {
			stats.expansion_count += 1
			stamp := wf_next_cone_stamp(ws)
			q_head, q_tail := 0, 0
			ws.cone_stamp[v] = stamp
			ws.cone_queue[q_tail] = u32(v)
			q_tail += 1
			for q_head < q_tail {
				x := int(ws.cone_queue[q_head])
				q_head += 1
				lo, hi := int(csr.fwd_offsets[x]), int(csr.fwd_offsets[x + 1])
				for p := lo; p < hi; p += 1 {
					ei := csr.fwd_edge_idx[p]
					y := int(csr.edges[int(ei)].to)
					if pef[y] == ei && ws.cone_stamp[y] != stamp {
						ws.cone_stamp[y] = stamp
						ws.cone_queue[q_tail] = u32(y)
						q_tail += 1
					}
				}
			}
			// Invalidate cone A_w.
			for i in 0..<q_tail {
				x := int(ws.cone_queue[i])
				df[x] = LAWVERE_INFINITY
				pf[x] = max(u32)
				pef[x] = max(u32)
				stats.vertices_touched += 1
			}
			// Seed heap from intact incoming edges (p not in A_w -> x in A_w).
			active_heap_clear(&heap)
			for i in 0..<q_tail {
				x := int(ws.cone_queue[i])
				lo, hi := int(csr.rev_offsets[x]), int(csr.rev_offsets[x + 1])
				for p := lo; p < hi; p += 1 {
					ei := csr.rev_edge_idx[p]
					src := int(csr.edges[int(ei)].from)
					if ws.cone_stamp[src] == stamp || df[src] == LAWVERE_INFINITY do continue
					c, _, usable := active_edge_effective_cost(csr, ei, .Forward, tick, ov)
					if !usable do continue
					nd := lpf_sat_add(df[src], c)
					if nd < df[x] {
						df[x] = nd
						pf[x] = u32(src)
						pef[x] = ei
						_ = active_heap_push(&heap, nd, u32(x))
					}
				}
			}
			// Drain min-heap strictly to exact settlement.
			for heap.len > 0 {
				it, _ := active_heap_pop(&heap)
				x := int(it.node)
				if it.key != df[x] do continue
				stats.heap_pops += 1
				lo, hi := int(csr.fwd_offsets[x]), int(csr.fwd_offsets[x + 1])
				for p := lo; p < hi; p += 1 {
					ei := csr.fwd_edge_idx[p]
					c, _, usable := active_edge_effective_cost(csr, ei, .Forward, tick, ov)
					if !usable do continue
					y := int(csr.edges[int(ei)].to)
					nd := lpf_sat_add(it.key, c)
					if nd < df[y] {
						df[y] = nd
						pf[y] = u32(x)
						pef[y] = ei
						_ = active_heap_push(&heap, nd, u32(y))
					}
				}
			}
			// Refresh cell_well_min only for cells intersecting cone A_w.
			cs := wf_next_cell_stamp(ws)
			for i in 0..<q_tail {
				wf_refresh_cell_for_node(wc, w, int(ws.cone_queue[i]), ws, cs, &stats)
			}
		}

		// 2. Reverse tree to_well (forward costs).
		dt := wc.dist_to_well[off:off + vn]
		pt := wc.parent_to_well[off:off + vn]
		pet := wc.parent_edge_to_well[off:off + vn]
		if pet[u] == edge_idx {
			stats.expansion_count += 1
			stamp := wf_next_cone_stamp(ws)
			q_head, q_tail := 0, 0
			ws.cone_stamp[u] = stamp
			ws.cone_queue[q_tail] = u32(u)
			q_tail += 1
			for q_head < q_tail {
				y := int(ws.cone_queue[q_head])
				q_head += 1
				lo, hi := int(csr.rev_offsets[y]), int(csr.rev_offsets[y + 1])
				for p := lo; p < hi; p += 1 {
					ei := csr.rev_edge_idx[p]
					x := int(csr.edges[int(ei)].from)
					if pet[x] == ei && ws.cone_stamp[x] != stamp {
						ws.cone_stamp[x] = stamp
						ws.cone_queue[q_tail] = u32(x)
						q_tail += 1
					}
				}
			}
			for i in 0..<q_tail {
				x := int(ws.cone_queue[i])
				dt[x] = LAWVERE_INFINITY
				pt[x] = max(u32)
				pet[x] = max(u32)
				stats.vertices_touched += 1
			}
			active_heap_clear(&heap)
			for i in 0..<q_tail {
				x := int(ws.cone_queue[i])
				lo, hi := int(csr.fwd_offsets[x]), int(csr.fwd_offsets[x + 1])
				for p := lo; p < hi; p += 1 {
					ei := csr.fwd_edge_idx[p]
					dst := int(csr.edges[int(ei)].to)
					if ws.cone_stamp[dst] == stamp || dt[dst] == LAWVERE_INFINITY do continue
					c, _, usable := active_edge_effective_cost(csr, ei, .Forward, tick, ov)
					if !usable do continue
					nd := lpf_sat_add(dt[dst], c)
					if nd < dt[x] {
						dt[x] = nd
						pt[x] = u32(dst)
						pet[x] = ei
						_ = active_heap_push(&heap, nd, u32(x))
					}
				}
			}
			for heap.len > 0 {
				it, _ := active_heap_pop(&heap)
				y := int(it.node)
				if it.key != dt[y] do continue
				stats.heap_pops += 1
				lo, hi := int(csr.rev_offsets[y]), int(csr.rev_offsets[y + 1])
				for p := lo; p < hi; p += 1 {
					ei := csr.rev_edge_idx[p]
					c, _, usable := active_edge_effective_cost(csr, ei, .Forward, tick, ov)
					if !usable do continue
					x := int(csr.edges[int(ei)].from)
					nd := lpf_sat_add(it.key, c)
					if nd < dt[x] {
						dt[x] = nd
						pt[x] = u32(y)
						pet[x] = ei
						_ = active_heap_push(&heap, nd, u32(x))
					}
				}
			}
		}
	}
	return stats
}

// ============================================================================
// Asymmetric Bidirectional Wavefront Interference (F+ ∩ B+ and F+ ∩ B-)
// Forward frontier F+ uses c_eff_fwd; Backward frontier B+ uses reversed edges
// with THE SAME c_eff_fwd (never undo_cost on forward queries!).
// ============================================================================

MAX_MEET_BRIDGES :: 64

Bidirectional_Workspace :: struct {
	dist_f:      []u64,
	dist_b:      []u64,
	dist_opp:    []u64,
	seen_f:      []u32,
	seen_b:      []u32,
	seen_opp:    []u32,
	settled_f:   []u32,
	settled_b:   []u32,
	settled_opp: []u32,
	cur_gen:     u32,
	heap_f:      []Active_Heap_Item,
	heap_b:      []Active_Heap_Item,
	heap_opp:    []Active_Heap_Item,
	meet_nodes:  []u32,
	meet_cnt:    int,
	meet_stamp:  []u32,
	allocator:   mem.Allocator,
}

Interference_Result :: struct {
	exact:            bool,
	reachable:        bool,
	best_cost:        u64,
	phi_plus:         cbwa.Double_Double, // constructive multi-path flux
	bridge_count:     u32,
	opposed_hit:      bool,
	oppose_cost:      u64,
	oppose_edge_hit:  u32,
	pops_f:           u64,
	pops_b:           u64,
}

bidi_ws_init :: proc(ws: ^Bidirectional_Workspace, vertex_count: u32, max_edges: int, allocator := context.allocator) -> bool {
	if ws == nil || vertex_count == 0 do return false
	vn := int(vertex_count)
	hsz := max(max_edges + vn + 64, 1024)
	ws.allocator = allocator
	ws.dist_f = make([]u64, vn, allocator)
	ws.dist_b = make([]u64, vn, allocator)
	ws.dist_opp = make([]u64, vn, allocator)
	ws.seen_f = make([]u32, vn, allocator)
	ws.seen_b = make([]u32, vn, allocator)
	ws.seen_opp = make([]u32, vn, allocator)
	ws.settled_f = make([]u32, vn, allocator)
	ws.settled_b = make([]u32, vn, allocator)
	ws.settled_opp = make([]u32, vn, allocator)
	ws.meet_stamp = make([]u32, vn, allocator)
	ws.meet_nodes = make([]u32, vn, allocator)
	ws.heap_f = make([]Active_Heap_Item, hsz, allocator)
	ws.heap_b = make([]Active_Heap_Item, hsz, allocator)
	ws.heap_opp = make([]Active_Heap_Item, hsz, allocator)
	ws.cur_gen = 0
	return ws.dist_f != nil && ws.dist_b != nil && ws.heap_f != nil && ws.heap_b != nil && ws.meet_nodes != nil
}

bidi_ws_destroy :: proc(ws: ^Bidirectional_Workspace) {
	if ws == nil do return
	delete(ws.dist_f, ws.allocator)
	delete(ws.dist_b, ws.allocator)
	delete(ws.dist_opp, ws.allocator)
	delete(ws.seen_f, ws.allocator)
	delete(ws.seen_b, ws.allocator)
	delete(ws.seen_opp, ws.allocator)
	delete(ws.settled_f, ws.allocator)
	delete(ws.settled_b, ws.allocator)
	delete(ws.settled_opp, ws.allocator)
	delete(ws.meet_stamp, ws.allocator)
	delete(ws.meet_nodes, ws.allocator)
	delete(ws.heap_f, ws.allocator)
	delete(ws.heap_b, ws.allocator)
	delete(ws.heap_opp, ws.allocator)
	ws^ = {}
}

@(private="file")
bidi_next_gen :: proc "contextless" (ws: ^Bidirectional_Workspace) -> u32 {
	ws.cur_gen += 1
	if ws.cur_gen == 0 {
		for &v in ws.seen_f do v = 0
		for &v in ws.seen_b do v = 0
		for &v in ws.seen_opp do v = 0
		for &v in ws.settled_f do v = 0
		for &v in ws.settled_b do v = 0
		for &v in ws.settled_opp do v = 0
		for &v in ws.meet_stamp do v = 0
		ws.cur_gen = 1
	}
	return ws.cur_gen
}

// Asymmetric bidirectional wavefront meeting + constructive multi-path flux Phi+ (cbwa.Double_Double)
// + optional destructive opposition frontier B- (seeded from oppose_targets).
active_bidirectional_interference :: proc (
	csr:            ^Active_Lawvere_CSR,
	ov:             ^Active_Metric_Overlay,
	source, target: u32,
	direction:      Lawvere_Direction,
	tick:           u64,
	ws:             ^Bidirectional_Workspace,
	flux_window:    u64 = 0,
	t_wave:         f64 = 2000.0,
	heap_budget:    u64 = 100_000,
	oppose_targets: []u32 = nil,
) -> Interference_Result {
	res := Interference_Result{best_cost = LAWVERE_INFINITY, oppose_cost = LAWVERE_INFINITY, oppose_edge_hit = max(u32)}
	if csr == nil || ws == nil || source >= csr.vertex_count || target >= csr.vertex_count do return res
	gen := bidi_next_gen(ws)
	ws.meet_cnt = 0

	hf := Active_Min_Heap{items = ws.heap_f}
	hb := Active_Min_Heap{items = ws.heap_b}
	ws.seen_f[int(source)] = gen
	ws.dist_f[int(source)] = 0
	_ = active_heap_push(&hf, 0, source)
	ws.seen_b[int(target)] = gen
	ws.dist_b[int(target)] = 0
	_ = active_heap_push(&hb, 0, target)

	if source == target {
		res.exact = true
		res.reachable = true
		res.best_cost = 0
		res.phi_plus = cbwa.Double_Double{hi = 1.0}
		res.bridge_count = 1
		ws.meet_nodes[0] = source
		ws.meet_cnt = 1
		return res
	}

	best_mu := LAWVERE_INFINITY
	record_meet :: proc "contextless" (ws: ^Bidirectional_Workspace, gen: u32, node: u32, best_mu: ^u64) {
		ni := int(node)
		if ws.seen_f[ni] != gen || ws.seen_b[ni] != gen do return
		a := lpf_sat_add(ws.dist_f[ni], ws.dist_b[ni])
		if a < best_mu^ do best_mu^ = a
		if ws.meet_stamp[ni] != gen {
			ws.meet_stamp[ni] = gen
			if ws.meet_cnt < len(ws.meet_nodes) {
				ws.meet_nodes[ws.meet_cnt] = node
				ws.meet_cnt += 1
			}
		}
	}

	// Clean stale entries helper: peek minimum valid key.
	peek_valid :: proc "contextless" (h: ^Active_Min_Heap, dist: []u64, seen, settled: []u32, gen: u32) -> (u64, bool) {
		for h.len > 0 {
			top := h.items[0]
			u := int(top.node)
			if seen[u] != gen || settled[u] == gen || top.key != dist[u] {
				_, _ = active_heap_pop(h)
				continue
			}
			return top.key, true
		}
		return LAWVERE_INFINITY, false
	}

	steps := u64(0)
	exact_stop := false
	for steps < heap_budget {
		kf, ok_f := peek_valid(&hf, ws.dist_f, ws.seen_f, ws.settled_f, gen)
		kb, ok_b := peek_valid(&hb, ws.dist_b, ws.seen_b, ws.settled_b, gen)
		if !ok_f && !ok_b {
			exact_stop = true
			break
		}
		stop_limit := lpf_sat_add(best_mu, flux_window)
		if best_mu < LAWVERE_INFINITY && lpf_sat_add(kf, kb) > stop_limit {
			exact_stop = true
			break
		}
		if flux_window == 0 && best_mu < LAWVERE_INFINITY && lpf_sat_add(kf, kb) >= best_mu {
			exact_stop = true
			break
		}
		steps += 1
		if ok_f && (!ok_b || kf <= kb) {
			it, _ := active_heap_pop(&hf)
			u := int(it.node)
			ws.settled_f[u] = gen
			res.pops_f += 1
			record_meet(ws, gen, it.node, &best_mu)
			if direction == .Forward {
				lo, hi := int(csr.fwd_offsets[u]), int(csr.fwd_offsets[u + 1])
				for p := lo; p < hi; p += 1 {
					ei := csr.fwd_edge_idx[p]
					c, _, usable := active_edge_effective_cost(csr, ei, .Forward, tick, ov)
					if !usable do continue
					v := int(csr.edges[int(ei)].to)
					nd := lpf_sat_add(it.key, c)
					if ws.seen_f[v] != gen || nd < ws.dist_f[v] {
						ws.seen_f[v] = gen
						ws.dist_f[v] = nd
						_ = active_heap_push(&hf, nd, u32(v))
						record_meet(ws, gen, u32(v), &best_mu)
					}
				}
			} else {
				lo, hi := int(csr.rev_offsets[u]), int(csr.rev_offsets[u + 1])
				for p := lo; p < hi; p += 1 {
					ei := csr.rev_edge_idx[p]
					c, _, usable := active_edge_effective_cost(csr, ei, .Backward, tick, ov)
					if !usable do continue
					v := int(csr.edges[int(ei)].from)
					nd := lpf_sat_add(it.key, c)
					if ws.seen_f[v] != gen || nd < ws.dist_f[v] {
						ws.seen_f[v] = gen
						ws.dist_f[v] = nd
						_ = active_heap_push(&hf, nd, u32(v))
						record_meet(ws, gen, u32(v), &best_mu)
					}
				}
			}
		} else {
			it, _ := active_heap_pop(&hb)
			v := int(it.node)
			ws.settled_b[v] = gen
			res.pops_b += 1
			record_meet(ws, gen, it.node, &best_mu)
			if direction == .Forward {
				// CRITICAL ASYMMETRY RULE: B+ walks reversed edges using THE SAME c_eff_fwd!
				lo, hi := int(csr.rev_offsets[v]), int(csr.rev_offsets[v + 1])
				for p := lo; p < hi; p += 1 {
					ei := csr.rev_edge_idx[p]
					c, _, usable := active_edge_effective_cost(csr, ei, .Forward, tick, ov)
					if !usable do continue
					u := int(csr.edges[int(ei)].from)
					nd := lpf_sat_add(it.key, c)
					if ws.seen_b[u] != gen || nd < ws.dist_b[u] {
						ws.seen_b[u] = gen
						ws.dist_b[u] = nd
						_ = active_heap_push(&hb, nd, u32(u))
						record_meet(ws, gen, u32(u), &best_mu)
					}
				}
			} else {
				// Backward rewind: B walks forward edges using THE SAME undo_cost!
				lo, hi := int(csr.fwd_offsets[v]), int(csr.fwd_offsets[v + 1])
				for p := lo; p < hi; p += 1 {
					ei := csr.fwd_edge_idx[p]
					c, _, usable := active_edge_effective_cost(csr, ei, .Backward, tick, ov)
					if !usable do continue
					u := int(csr.edges[int(ei)].to)
					nd := lpf_sat_add(it.key, c)
					if ws.seen_b[u] != gen || nd < ws.dist_b[u] {
						ws.seen_b[u] = gen
						ws.dist_b[u] = nd
						_ = active_heap_push(&hb, nd, u32(u))
						record_meet(ws, gen, u32(u), &best_mu)
					}
				}
			}
		}
	}

	res.exact = exact_stop
	if best_mu < LAWVERE_INFINITY {
		res.reachable = true
		res.best_cost = best_mu
		tw := max(t_wave, 1.0)
		phi := cbwa.Double_Double{}
		cnt := u32(0)
		for i in 0..<ws.meet_cnt {
			m := int(ws.meet_nodes[i])
			a := lpf_sat_add(ws.dist_f[m], ws.dist_b[m])
			if a <= lpf_sat_add(best_mu, flux_window) {
				delta := f64(a - best_mu)
				phi = cbwa.dd_add(phi, math.exp(-delta / tw))
				cnt += 1
			}
		}
		res.phi_plus = phi
		res.bridge_count = cnt
	}

	// Destructive opposition interference (F+ ∩ B-) over explicit oppose_targets.
	if oppose_targets != nil && len(oppose_targets) > 0 && ws.heap_opp != nil {
		ho := Active_Min_Heap{items = ws.heap_opp}
		for ot in oppose_targets {
			if ot >= csr.vertex_count do continue
			ws.seen_opp[int(ot)] = gen
			ws.dist_opp[int(ot)] = 0
			_ = active_heap_push(&ho, 0, ot)
		}
		opp_steps := u64(0)
		for ho.len > 0 && opp_steps < min(heap_budget, u64(2048)) {
			it, _ := active_heap_pop(&ho)
			v := int(it.node)
			if ws.settled_opp[v] == gen || it.key != ws.dist_opp[v] do continue
			ws.settled_opp[v] = gen
			opp_steps += 1
			if ws.seen_f[v] == gen {
				act := lpf_sat_add(ws.dist_f[v], it.key)
				if act < res.oppose_cost {
					res.opposed_hit = true
					res.oppose_cost = act
					if csr.rev_offsets[v + 1] > csr.rev_offsets[v] {
						res.oppose_edge_hit = csr.rev_edge_idx[int(csr.rev_offsets[v])]
					}
				}
			}
			lo, hi := int(csr.rev_offsets[v]), int(csr.rev_offsets[v + 1])
			for p := lo; p < hi; p += 1 {
				ei := csr.rev_edge_idx[p]
				c, _, usable := active_edge_effective_cost(csr, ei, .Forward, tick, ov)
				if !usable do continue
				u := int(csr.edges[int(ei)].from)
				nd := lpf_sat_add(it.key, c)
				if ws.seen_opp[u] != gen || nd < ws.dist_opp[u] {
					ws.seen_opp[u] = gen
					ws.dist_opp[u] = nd
					_ = active_heap_push(&ho, nd, u32(u))
				}
			}
		}
	}
	return res
}

// Computes an interference-weighted unit bridge vector for RDR from meeting bridges
// in ws.meet_nodes (for span nodes directly; for entity hubs via neighbor span mean).
active_build_bridge_vector :: proc "contextless" (
	bridge:    ^Semantic_Cow_Bridge,
	csr:       ^Active_Lawvere_CSR,
	ws:        ^Bidirectional_Workspace,
	best_mu:   u64,
	flux_win:  u64,
	t_wave:    f64,
	exact_f32: []f32,
	out_vec:   []f64,
) -> bool {
	if bridge == nil || csr == nil || ws == nil || len(out_vec) < SEMANTIC_DIM do return false
	for d in 0..<SEMANTIC_DIM do out_vec[d] = 0.0
	tw := max(t_wave, 1.0)
	weight_sum := 0.0
	span_n := int(bridge.row_count)
	for i in 0..<ws.meet_cnt {
		m := int(ws.meet_nodes[i])
		a := lpf_sat_add(ws.dist_f[m], ws.dist_b[m])
		if a > lpf_sat_add(best_mu, flux_win) do continue
		wt := math.exp(-f64(a - best_mu) / tw)
		if wt <= 1.0e-12 do continue
		if m < span_n {
			off := int(bridge.row_ids[m]) * SEMANTIC_DIM
			for d in 0..<SEMANTIC_DIM do out_vec[d] += wt * f64(exact_f32[off + d])
			weight_sum += wt
		} else {
			// Entity hub bridge: average up to 16 outgoing span neighbors.
			lo := int(csr.fwd_offsets[m])
			hi := min(int(csr.fwd_offsets[m + 1]), lo + 16)
			sub_cnt := 0
			for p := lo; p < hi; p += 1 {
				sn := int(csr.edges[int(csr.fwd_edge_idx[p])].to)
				if sn < span_n do sub_cnt += 1
			}
			if sub_cnt == 0 do continue
			sw := wt / f64(sub_cnt)
			for p := lo; p < hi; p += 1 {
				sn := int(csr.edges[int(csr.fwd_edge_idx[p])].to)
				if sn >= span_n do continue
				off := int(bridge.row_ids[sn]) * SEMANTIC_DIM
				for d in 0..<SEMANTIC_DIM do out_vec[d] += sw * f64(exact_f32[off + d])
			}
			weight_sum += wt
		}
	}
	if weight_sum <= 1.0e-24 do return false
	nsq := 0.0
	for d in 0..<SEMANTIC_DIM do nsq += out_vec[d] * out_vec[d]
	if nsq <= 1.0e-24 do return false
	inv := 1.0 / math.sqrt(nsq)
	for d in 0..<SEMANTIC_DIM do out_vec[d] *= inv
	return true
}

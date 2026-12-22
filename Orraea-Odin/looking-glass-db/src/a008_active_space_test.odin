package looking_glass_db

import "core:fmt"
import "core:math"
import "core:mem"
import "core:testing"
import bq "../../bionic-quant/src"
import th "../../thist-space/src"

// ============================================================================
// Path A · looking-glass-db-a008 Tests (Gates A8-G2 .. A8-G7)
// Heap discipline: all workspaces > 8 KiB live on heap via new(T).
// Zero edits to inherited 35 + 5 tests -> 47/47 total!
// ============================================================================

@(private="file")
a8_rng :: proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x ~= x >> 12
	x ~= x << 25
	x ~= x >> 27
	s^ = x
	return x * 0x2545_F491_4F6C_DD1D
}

@(private="file")
a8_rng_f64 :: proc "contextless" (s: ^u64) -> f64 {
	return f64(a8_rng(s) >> 11) * (1.0 / 9007199254740992.0)
}

@(private="file")
a8_rng_normal :: proc "contextless" (s: ^u64) -> f64 {
	acc := 0.0
	for _ in 0..<12 do acc += a8_rng_f64(s)
	return acc - 6.0
}

@(private="file")
a8_make_unit_f32 :: proc(s: ^u64, dst: []f32) {
	nsq := 0.0
	for d in 0..<SEMANTIC_DIM {
		v := a8_rng_normal(s)
		dst[d] = f32(v)
		nsq += v * v
	}
	inv := 1.0 / math.sqrt(max(nsq, 1e-24))
	for d in 0..<SEMANTIC_DIM do dst[d] = f32(f64(dst[d]) * inv)
}

// A8-G2: Optical Dispersion Separation (R_bar_mu lens vs stopword black hole, zero stoplist).
@(test)
a8_g2_optical_dispersion_separates_lens_from_noise_hub :: proc(t: ^testing.T) {
	seed := u64(0xA8_02_2026_1220)
	SPANS :: 128
	NOISE_HUB :: u32(SPANS)
	LENS_HUB :: u32(SPANS + 1)
	TOTAL_V :: u32(SPANS + 2)

	vecs := make([]f32, SPANS * SEMANTIC_DIM)
	ids := make([]u64, SPANS)
	groups := make([]u32, SPANS)
	defer { delete(vecs); delete(ids); delete(groups) }

	// First 32 spans: incoherent uniform directions on S^767 (noise hub neighbors).
	for r in 0..<32 {
		a8_make_unit_f32(&seed, vecs[r * SEMANTIC_DIM:(r + 1) * SEMANTIC_DIM])
		ids[r] = u64(r); groups[r] = u32(r)
	}
	// Next 32 spans: tightly focused cone around a random anchor (conceptual lens neighbors).
	anchor := make([]f32, SEMANTIC_DIM)
	defer delete(anchor)
	a8_make_unit_f32(&seed, anchor)
	for r in 32..<64 {
		dst := vecs[r * SEMANTIC_DIM:(r + 1) * SEMANTIC_DIM]
		nsq := 0.0
		for d in 0..<SEMANTIC_DIM {
			// anchor is unit in R^768 (coord RMS ~0.036); jitter 0.025/coord yields a coherent cone on S^767.
			v := f64(anchor[d]) + 0.025 * a8_rng_normal(&seed)
			dst[d] = f32(v)
			nsq += v * v
		}
		inv := 1.0 / math.sqrt(nsq)
		for d in 0..<SEMANTIC_DIM do dst[d] = f32(f64(dst[d]) * inv)
		ids[r] = u64(r); groups[r] = u32(r)
	}
	// Remaining 64 spans: balanced background so corpus mean stays near origin.
	for r in 64..<SPANS {
		a8_make_unit_f32(&seed, vecs[r * SEMANTIC_DIM:(r + 1) * SEMANTIC_DIM])
		ids[r] = u64(r); groups[r] = u32(r)
	}

	bridge := new(Semantic_Cow_Bridge)
	defer { semantic_cow_bridge_destroy(bridge); free(bridge) }
	testing.expect(t, semantic_cow_bridge_build(bridge, vecs, ids, groups, 8) == .Ok, "bridge built")

	edges := make([dynamic]Lawvere_Edge, 0, 128)
	defer delete(edges)
	for r in 0..<u32(32) {
		append(&edges, Lawvere_Edge{from = NOISE_HUB, to = r, forward_cost = 1, undo_cost = 1, valid_from_tick = 0, next_change_tick = max(u64), active = true})
		append(&edges, Lawvere_Edge{from = r, to = NOISE_HUB, forward_cost = 1, undo_cost = 1, valid_from_tick = 0, next_change_tick = max(u64), active = true})
	}
	for r in 32..<u32(64) {
		append(&edges, Lawvere_Edge{from = LENS_HUB, to = r, forward_cost = 1, undo_cost = 1, valid_from_tick = 0, next_change_tick = max(u64), active = true})
		append(&edges, Lawvere_Edge{from = r, to = LENS_HUB, forward_cost = 1, undo_cost = 1, valid_from_tick = 0, next_change_tick = max(u64), active = true})
	}

	ov: Active_Metric_Overlay
	field: Optical_Field_Result
	defer { overlay_destroy(&ov); optical_field_destroy(&field) }
	labels := make([]string, int(TOTAL_V))
	defer delete(labels)
	labels[int(NOISE_HUB)] = "The"
	labels[int(LENS_HUB)] = "Cold_H_Lens"

	testing.expect(t, compute_optical_field(bridge, TOTAL_V, edges[:], labels, .Optical_Active, &ov, &field), "optical field ok")
	noise_h := field.hubs[0]
	lens_h := field.hubs[1]
	testing.expect(t, lens_h.r_bar_mu > noise_h.r_bar_mu, "lens concentration exceeds noise hub")
	testing.expect(t, noise_h.delta_optics > 5 * lens_h.delta_optics, "noise hub refractive wall > 5x lens")
	testing.expect(t, ov.well_count == 1 && ov.well_nodes[0] == LENS_HUB, "only coherent lens promoted to well")
	fmt.printf("A8-G2 optics: noise(R=%.4f, d=%d) lens(R=%.4f, d=%d) wells=%d\n",
		noise_h.r_bar_mu, noise_h.delta_optics, lens_h.r_bar_mu, lens_h.delta_optics, ov.well_count)
}

// A8-G3: Asymmetric CSR + thist-space C^1 kernel exactness, a009 trap, One-Sided Asymmetry.
@(test)
a8_g3_asymmetric_csr_warped_kernel_exact_and_one_sided_asymmetry :: proc(t: ^testing.T) {
	// 1. Exact parity with thist-space::well_geodesic across Direct & Dwell regimes.
	for W in ([3]f64{1.0, 100.0, 1000.0}) {
		for m_fac in ([4]f64{0.25, 0.5, 0.8, 1.0}) {
			m := W * m_fac
			for ell in ([4]f64{0.0, 50.0, 1000.0, 5000.0}) {
				for th_v in ([4]f64{0.0, 0.2, 0.8, 1.5}) {
					got, dw := active_well_geodesic(ell, W, m, th_v)
					ref, br := th.well_geodesic(ell, W, m, th_v)
					testing.expect(t, abs(got - ref) <= 1e-12 && dw == (br == .Dwell), "exact thist-space well_geodesic parity")
				}
			}
		}
	}

	// 2. Reproduce a009 243->162 exact directed costs 5 and 6 via Active_Lawvere_CSR (base_scale=1).
	a9_edges := [3]Lawvere_Edge{
		{from = 0, to = 1, forward_cost = 2, undo_cost = 7, valid_from_tick = 0, next_change_tick = 5, active = true},
		{from = 1, to = 2, forward_cost = 3, undo_cost = 8, valid_from_tick = 0, next_change_tick = 5, active = true},
		{from = 0, to = 2, forward_cost = 6, undo_cost = 6, valid_from_tick = 5, next_change_tick = 20, active = true},
	}
	csr9, ok9 := active_csr_build(3, a9_edges[:], 1)
	defer active_csr_destroy(&csr9)
	testing.expect(t, ok9, "csr9 ok")
	d9: [3]u64
	hb9: [32]Active_Heap_Item
	_, ok_t1 := active_csr_dijkstra_all(&csr9, 0, .Forward, 1, nil, d9[:], hb9[:])
	testing.expect(t, ok_t1 && d9[2] == 5, "a009 tick 1 == 5")
	_, ok_t6 := active_csr_dijkstra_all(&csr9, 0, .Forward, 6, nil, d9[:], hb9[:])
	testing.expect(t, ok_t6 && d9[2] == 6, "a009 tick 6 == 6")
	// Backward rewind uses undo_cost (7 + 8 = 15 at tick 1, never forward 5!).
	_, ok_b1 := active_csr_dijkstra_all(&csr9, 2, .Backward, 1, nil, d9[:], hb9[:])
	testing.expect(t, ok_b1 && d9[0] == 15, "a009 backward tick 1 == 15")

	// 3. 64 forward & backward asymmetric queries matching exhaustive brute-force top-10 (0 mismatches)
	//    + One-Sided Certificate Asymmetry (inflating impedance preserves old bounds with 0 false exclusions).
	seed := u64(0xA8_03_2026)
	N :: 64
	vecs := make([]f32, N * SEMANTIC_DIM)
	ids := make([]u64, N)
	groups := make([]u32, N)
	defer { delete(vecs); delete(ids); delete(groups) }
	for r in 0..<N {
		a8_make_unit_f32(&seed, vecs[r * SEMANTIC_DIM:(r + 1) * SEMANTIC_DIM])
		ids[r] = u64(r); groups[r] = u32(r)
	}
	bridge := new(Semantic_Cow_Bridge)
	defer { semantic_cow_bridge_destroy(bridge); free(bridge) }
	testing.expect(t, semantic_cow_bridge_build(bridge, vecs, ids, groups, 8) == .Ok, "bridge64 ok")

	edges := make([dynamic]Lawvere_Edge, 0, 256)
	defer delete(edges)
	for i in 0..<u32(N) {
		append(&edges, Lawvere_Edge{from = i, to = (i + 1) % N, forward_cost = 1 + u64(a8_rng(&seed) % 5), undo_cost = 2 + u64(a8_rng(&seed) % 7), valid_from_tick = 0, next_change_tick = 100, active = true})
		for _ in 0..<3 {
			dst := u32(a8_rng(&seed) % N)
			if dst == i do continue
			append(&edges, Lawvere_Edge{from = i, to = dst, forward_cost = 1 + u64(a8_rng(&seed) % 8), undo_cost = 1 + u64(a8_rng(&seed) % 9), valid_from_tick = 0, next_change_tick = 50 + (a8_rng(&seed) % 60), active = true})
		}
	}
	csr, okc := active_csr_build(N, edges[:], BASE_EDGE_SCALE)
	defer active_csr_destroy(&csr)
	testing.expect(t, okc, "csr64 ok")
	ov: Active_Metric_Overlay
	defer overlay_destroy(&ov)
	testing.expect(t, overlay_init_empty(&ov, len(edges), .Optical_Active), "ov ok")
	ov.well_count = 2
	ov.well_nodes[0] = 0; ov.well_rates[0] = 400.0
	ov.well_nodes[1] = 17; ov.well_rates[1] = 600.0

	q_ws := new(Active_Query_Workspace)
	defer { active_query_ws_destroy(q_ws); free(q_ws) }
	testing.expect(t, active_query_ws_init(q_ws, N, len(edges)), "q_ws ok")

	handle, acq := bq.cow_acquire(bridge.directory, 0)
	defer bq.cow_release(bridge.directory, handle)
	testing.expect(t, acq, "acq ok")

	mm := 0
	for qi in 0..<64 {
		dir := Lawvere_Direction.Forward if (qi & 1) == 0 else .Backward
		tk := u64(5 + (qi % 70))
		qnode := u32(qi % N)
		qvec := vecs[(qi % N) * SEMANTIC_DIM:((qi % N) + 1) * SEMANTIC_DIM]
		res := active_lawvere_search_topk(bridge, &csr, &ov, qnode, qvec, dir, tk, q_ws)
		testing.expect(t, res.status == .Ok && res.certified, "active search ok")
		// Brute-force check using exact dijkstra distances for query & wells.
		bf_d: [2 * N]u64
		for w in 0..<ov.well_count {
			_, _ = active_csr_dijkstra_all(&csr, ov.well_nodes[w], dir, tk, &ov, bf_d[w * N:(w + 1) * N], q_ws.heap_buf)
		}
		bf_q: [N]u64
		_, _ = active_csr_dijkstra_all(&csr, qnode, dir, tk, &ov, bf_q[:], q_ws.heap_buf)
		bf_ids: [LAWVERE_TOP_K]u64
		a008_ab_bruteforce_active_top10(bridge, handle.root.view.exact_rows, &ov, bf_q[:], bf_d[:], N, q_ws.query_unit[:], &bf_ids)
		for k in 0..<res.count do if res.ids[k] != bf_ids[k] do mm += 1
	}
	testing.expect_value(t, mm, 0)

	// One-Sided Certificate Asymmetry: old cell lower bounds <= true distances after inflating impedance & raising m_w!
	qvec0 := vecs[:SEMANTIC_DIM]
	_ = active_lawvere_search_topk(bridge, &csr, &ov, 0, qvec0, .Forward, 1, q_ws)
	saved_bounds: [ATLAS_MAX_CELLS]f64
	copy(saved_bounds[:], q_ws.cell_bounds[:])
	for ei in 0..<len(edges) do _, _, _ = plasticity_record_trap_friction(&ov, u32(ei), 500, 10)
	ov.well_rates[0] = 950.0; ov.well_rates[1] = 1000.0
	// Recompute true item distances strictly under inflated overlay; every saved cell bound must stay <= item true dist!
	inf_q: [N]u64
	inf_w: [2 * N]u64
	_, _ = active_csr_dijkstra_all(&csr, 0, .Forward, 1, &ov, inf_q[:], q_ws.heap_buf)
	for w in 0..<2 do _, _ = active_csr_dijkstra_all(&csr, ov.well_nodes[w], .Forward, 1, &ov, inf_w[w * N:(w + 1) * N], q_ws.heap_buf)
	asym_viol := 0
	for c in 0..<int(bridge.cell_count) {
		cell := bridge.cells[c]
		for mi in 0..<int(cell.count) {
			row := int(bridge.cell_members[int(cell.member_start) + mi])
			ro := int(bridge.row_ids[row]) * SEMANTIC_DIM
			dot := 0.0
			for d in 0..<SEMANTIC_DIM do dot += q_ws.query_unit[d] * f64(handle.root.view.exact_rows[ro + d])
			th_v := math.acos(clamp(dot, -1.0, 1.0))
			if inf_q[row] == LAWVERE_INFINITY do continue
			td, _ := active_well_geodesic(f64(inf_q[row]), ov.W, ov.W, th_v)
			for w in 0..<2 {
				if inf_q[int(ov.well_nodes[w])] < LAWVERE_INFINITY && inf_w[w * N + row] < LAWVERE_INFINITY {
					sc, _ := active_well_geodesic(f64(lpf_sat_add(inf_q[int(ov.well_nodes[w])], inf_w[w * N + row])), ov.W, ov.well_rates[w], th_v)
					if sc < td do td = sc
				}
			}
			if saved_bounds[c] > td + 1e-9 do asym_viol += 1
		}
	}
	testing.expect_value(t, asym_viol, 0)
}

// A8-G4: Bounded Wavefront Soundness & Locality (100 mixed pulses on 512-vertex graph) + curvature rewind!
@(test)
a8_g4_bounded_wavefronts_100_pulses_and_rewind :: proc(t: ^testing.T) {
	seed := u64(0xA8_04_2026)
	V :: 512
	edges := make([dynamic]Lawvere_Edge, 0, V * 4)
	defer delete(edges)
	// Sparse directed mesh-like graph + local shortcuts so updates remain tightly bounded in Voronoi cones.
	for u in 0..<u32(V) {
		append(&edges, Lawvere_Edge{from = u, to = (u + 1) % V, forward_cost = 5, undo_cost = 7, valid_from_tick = 0, next_change_tick = max(u64), active = true})
		append(&edges, Lawvere_Edge{from = u, to = (u + 16) % V, forward_cost = 5, undo_cost = 7, valid_from_tick = 0, next_change_tick = max(u64), active = true})
		// Add occasional reverse chord.
		if (u & 3) == 0 {
			append(&edges, Lawvere_Edge{from = u, to = (u + V - 1) % V, forward_cost = 6, undo_cost = 6, valid_from_tick = 0, next_change_tick = max(u64), active = true})
		}
	}
	csr, okc := active_csr_build(V, edges[:], BASE_EDGE_SCALE)
	defer active_csr_destroy(&csr)
	testing.expect(t, okc, "csr512 ok")

	ov: Active_Metric_Overlay
	defer overlay_destroy(&ov)
	testing.expect(t, overlay_init_empty(&ov, len(edges), .Optical_Active), "ov512 ok")
	ov.well_count = 2
	ov.well_nodes[0] = 0; ov.well_rates[0] = 500.0
	ov.well_nodes[1] = 256; ov.well_rates[1] = 500.0

	wf_ws := new(Wavefront_Workspace)
	wc := new(Wavefront_Cache)
	defer { wavefront_ws_destroy(wf_ws); free(wf_ws); wavefront_cache_destroy(wc); free(wc) }
	testing.expect(t, wavefront_ws_init(wf_ws, V, len(edges), 16), "wf_ws ok")
	cell_of := make([]u32, V)
	defer delete(cell_of)
	for i in 0..<V do cell_of[i] = u32(i / 32)
	testing.expect(t, wavefront_cache_build(wc, &csr, &ov, ov.well_nodes[:2], cell_of, 16, 1, wf_ws), "wc build ok")

	ref_f := make([]u64, V)
	ref_t := make([]u64, V)
	ref_h := make([]Active_Heap_Item, len(edges) * 2 + V + 64)
	defer { delete(ref_f); delete(ref_t); delete(ref_h) }

	// Track zero allocations inside Wavefront_Workspace across 100 alternating contraction/expansion pulses!
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	saved_alloc := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer context.allocator = saved_alloc
	allocs0 := track.total_allocation_count

	// Snapshot 16 historical vantages for exact curvature rewind verification.
	snap_fric: [16][]u64
	snap_rates: [16][ACTIVE_MAX_WELLS]f64
	for s in 0..<16 { snap_fric[s] = make([]u64, len(edges), saved_alloc) }
	defer { for s in 0..<16 do delete(snap_fric[s], saved_alloc) }

	total_touched := u64(0)
	dist_mm := 0
	for p in 0..<100 {
		// Pick an edge away from well root to test local cone / Voronoi behavior.
		ei := u32(1 + (a8_rng(&seed) % u64(len(edges) - 1)))
		st: Wavefront_Stats
		clk := u64(p + 1)
		if (p & 1) == 0 {
			// Expansion (friction increase)!
			old_f := ov.edge_friction[int(ei)]
			new_f := min(ov.delta_c_max, old_f + 3000)
			ov.edge_friction[int(ei)] = new_f
			append(&ov.log, Metric_Plasticity_Event{causal_clock = clk, epoch = clk, is_well = false, index = ei, prior_u64 = old_f})
			st = wavefront_apply_expansion(wc, &csr, &ov, ei, 1, wf_ws)
		} else {
			// Contraction (friction drop)!
			old_f := ov.edge_friction[int(ei)]
			new_f := old_f / 2
			ov.edge_friction[int(ei)] = new_f
			append(&ov.log, Metric_Plasticity_Event{causal_clock = clk, epoch = clk, is_well = false, index = ei, prior_u64 = old_f})
			st = wavefront_apply_contraction(wc, &csr, &ov, ei, 1, wf_ws)
		}
		total_touched += st.vertices_touched
		if p < 16 {
			copy(snap_fric[p], ov.edge_friction)
			snap_rates[p] = ov.well_rates
		}
		// Exact parity vs fresh Dijkstra for ALL wells (both from_well and to_well!).
		for w in 0..<2 {
			_, _ = active_csr_dijkstra_all(&csr, ov.well_nodes[w], .Forward, 1, &ov, ref_f, ref_h)
			_, _ = active_csr_dijkstra_to_target_fwd(&csr, ov.well_nodes[w], 1, &ov, ref_t, ref_h)
			off := w * V
			for v in 0..<V {
				if wc.dist_from_well[off + v] != ref_f[v] || wc.dist_to_well[off + v] != ref_t[v] {
					dist_mm += 1
				}
			}
		}
	}
	testing.expect_value(t, track.total_allocation_count - allocs0, 0)
	testing.expect_value(t, dist_mm, 0)
	mean_pct := (f64(total_touched) / (100.0 * 4.0 * f64(V))) * 100.0
	fmt.printf("A8-G4 wavefront: mean_vertices_touched=%.2f%% of V (across 100 pulses x 2 wells x 2 dirs)\n", mean_pct)
	testing.expect(t, mean_pct < 15.0, "bounded Voronoi/cone locality < 15% of V")

	// Exact curvature rewind across 16 historical vantages (zero warm heap allocs!).
	rew_f := make([]u64, len(edges), saved_alloc)
	rew_r: [ACTIVE_MAX_WELLS]f64
	defer delete(rew_f, saved_alloc)
	rew_mm := 0
	for s in 0..<16 {
		if !plasticity_rewind_at_clock(&ov, u64(s + 1), rew_f, rew_r[:2]) { rew_mm += 1; continue }
		for i in 0..<len(edges) do if rew_f[i] != snap_fric[s][i] do rew_mm += 1
		for w in 0..<2 do if rew_r[w] != snap_rates[s][w] do rew_mm += 1
	}
	testing.expect_value(t, rew_mm, 0)
}

// A8-G5: Asymmetric Bidirectional Interference, Multi-Path Flux Phi+, Opposition F+∩B-, RDR Bridge Rescue.
@(test)
a8_g5_bidirectional_interference_and_rdr_bridge_rescue :: proc(t: ^testing.T) {
	// Asymmetric directed graph: 0=query, 1=stopword_shortcut(high optics!), 2,3=coherent 2-path (4-cycle) bridges, 4=target, 5=oppose_sink.
	// Deliberately set undo_cost = 1 everywhere and forward_cost = 5 so using undo_cost on forward queries would FAIL!
	edges := [10]Lawvere_Edge{
		{from = 0, to = 1, forward_cost = 2, undo_cost = 1, valid_from_tick = 0, next_change_tick = 100, active = true},
		{from = 1, to = 4, forward_cost = 2, undo_cost = 1, valid_from_tick = 0, next_change_tick = 100, active = true},
		{from = 0, to = 2, forward_cost = 3, undo_cost = 1, valid_from_tick = 0, next_change_tick = 100, active = true},
		{from = 2, to = 4, forward_cost = 3, undo_cost = 1, valid_from_tick = 0, next_change_tick = 100, active = true},
		{from = 0, to = 3, forward_cost = 3, undo_cost = 1, valid_from_tick = 0, next_change_tick = 100, active = true},
		{from = 3, to = 4, forward_cost = 3, undo_cost = 1, valid_from_tick = 0, next_change_tick = 100, active = true},
		// Asymmetric decoy edge 4 -> 0 with cheap forward cost 1 (reverse trap!).
		{from = 4, to = 0, forward_cost = 1, undo_cost = 1, valid_from_tick = 0, next_change_tick = 100, active = true},
		// Opposition branch reachable from 0 -> 2 -> 5.
		{from = 2, to = 5, forward_cost = 2, undo_cost = 1, valid_from_tick = 0, next_change_tick = 100, active = true},
		// Extra edges for target isolation.
		{from = 0, to = 6, forward_cost = 20, undo_cost = 1, valid_from_tick = 0, next_change_tick = 100, active = true},
		{from = 6, to = 4, forward_cost = 20, undo_cost = 1, valid_from_tick = 0, next_change_tick = 100, active = true},
	}
	csr, okc := active_csr_build(7, edges[:], BASE_EDGE_SCALE)
	defer active_csr_destroy(&csr)
	testing.expect(t, okc, "csr7 ok")

	ov: Active_Metric_Overlay
	defer overlay_destroy(&ov)
	testing.expect(t, overlay_init_empty(&ov, len(edges), .Optical_Active), "ov7 ok")

	bidi_ws := new(Bidirectional_Workspace)
	defer { bidi_ws_destroy(bidi_ws); free(bidi_ws) }
	testing.expect(t, bidi_ws_init(bidi_ws, 7, len(edges)), "bidi_ws ok")

	// 1. Exact bidirectional vs unidirectional Dijkstra (flux_window=0 -> stop shortcut 0->1->4 = 4000!).
	dref: [7]u64; hb: [64]Active_Heap_Item
	_, _ = active_csr_dijkstra_all(&csr, 0, .Forward, 1, &ov, dref[:], hb[:])
	ir_exact := active_bidirectional_interference(&csr, &ov, 0, 4, .Forward, 1, bidi_ws, 0, 2000.0, 1000)
	testing.expect(t, ir_exact.exact && ir_exact.reachable && ir_exact.best_cost == dref[4] && dref[4] == 4000, "exact asymmetric bidi matches Dijkstra == 4000")

	// 2. Raise optical impedance on stopword node 1 -> 2-path (4-cycle) coherent bridge {2,3} wins with higher Phi+!
	ir_single := active_bidirectional_interference(&csr, &ov, 0, 4, .Forward, 1, bidi_ws, 0, 2000.0, 1000)
	ov.edge_static_optics[0] = 10_000 // stopword hub wall on 0 -> 1
	opp_tgts := [1]u32{5}
	ir_dual := active_bidirectional_interference(&csr, &ov, 0, 4, .Forward, 1, bidi_ws, 2000, 2000.0, 1000, opp_tgts[:])
	testing.expect(t, ir_dual.exact && ir_dual.best_cost == 6000 && ir_dual.bridge_count >= 2, "2-path bridge selected around refractive wall")
	phi_s := ir_single.phi_plus.hi + ir_single.phi_plus.lo
	phi_d := ir_dual.phi_plus.hi + ir_dual.phi_plus.lo
	testing.expect(t, phi_d > phi_s, "2-path constructive flux Phi+ exceeds single-edge shortcut")
	testing.expect(t, ir_dual.opposed_hit && ir_dual.oppose_edge_hit != max(u32), "F+ n B- flags opposition branch")
	// Feed opposition back into friction overlay!
	new_f, _, ok_fr := plasticity_record_trap_friction(&ov, ir_dual.oppose_edge_hit, 1500, 2)
	testing.expect(t, ok_fr && new_f == 1500, "opposition raises edge friction")

	// 3. Real interference bridge_vectors fed into rdr_four_state_scores beat bridge == pivot Recall@5 on multi-hop fixture!
	// Query = e0; decoy pivot 0 = e0 (high root cosine!); hidden multi-hop gold = e1 (orthogonal to e0, connected via bridge=e1!).
	cand_ids := [8]u64{0, 1, 2, 3, 4, 5, 6, 7}
	cand_vecs := make([]f64, 8 * SEMANTIC_DIM)
	bridge_real := make([]f64, 8 * SEMANTIC_DIM)
	coh := [8]bool{true, true, false, false, false, false, false, false}
	q := make([]f64, SEMANTIC_DIM)
	defer { delete(cand_vecs); delete(bridge_real); delete(q) }
	q[0] = 1.0
	// Candidate 0 (pivot) aligns strongly with query; its real bridge points sharply toward gold (axis 1)!
	cand_vecs[0 * SEMANTIC_DIM + 0] = 0.99; cand_vecs[0 * SEMANTIC_DIM + 1] = 0.141067
	bridge_real[0 * SEMANTIC_DIM + 1] = 1.0
	// Candidate 1 (multi-hop gold) aligns with bridge axis 1 (orthogonal to query!).
	cand_vecs[1 * SEMANTIC_DIM + 1] = 1.0
	bridge_real[1 * SEMANTIC_DIM + 1] = 1.0
	// Decoys 2..7 sit slightly along query axis 0 so bridge==pivot keeps them ahead of gold 1!
	for c in 2..<8 {
		cand_vecs[c * SEMANTIC_DIM + 0] = 0.35 - f64(c) * 0.02
		cand_vecs[c * SEMANTIC_DIM + c] = math.sqrt(1.0 - cand_vecs[c * SEMANTIC_DIM + 0] * cand_vecs[c * SEMANTIC_DIM + 0])
		bridge_real[c * SEMANTIC_DIM + c] = 1.0
	}
	rdr_ws := new(RDR_Workspace)
	defer free(rdr_ws)
	_, _, st_bad := rdr_four_state_scores(q, cand_ids[:], cand_vecs, cand_vecs, coh[:], SEMANTIC_DIM, rdr_ws)
	testing.expect(t, st_bad == .Ok, "rdr bridge==pivot ok")
	gold_rank_bad := 0
	for c in 0..<8 do if rdr_ws.union_scores[c] > rdr_ws.union_scores[1] do gold_rank_bad += 1

	_, _, st_good := rdr_four_state_scores(q, cand_ids[:], cand_vecs, bridge_real, coh[:], SEMANTIC_DIM, rdr_ws)
	testing.expect(t, st_good == .Ok, "rdr real bridge ok")
	gold_rank_good := 0
	for c in 0..<8 do if rdr_ws.union_scores[c] > rdr_ws.union_scores[1] do gold_rank_good += 1

	testing.expect(t, gold_rank_good < 5 && gold_rank_good < gold_rank_bad, "real bridge_vectors rescue multi-hop gold into top-5")
}

// A8-G6a: Plasticity Circuit Breaker bounds & mismatch refusal.
@(test)
a8_g6_plasticity_circuit_breaker :: proc(t: ^testing.T) {
	ov: Active_Metric_Overlay
	defer overlay_destroy(&ov)
	testing.expect(t, overlay_init_empty(&ov, 4, .Optical_Active, 1000.0, 5000), "ov init ok")
	ov.well_count = 1; ov.well_nodes[0] = 0; ov.well_rates[0] = 300.0

	// Friction ceiling clamp.
	nf, cl, ok := plasticity_record_trap_friction(&ov, 0, 99999, 1)
	testing.expect(t, ok && cl && nf == 5000 && ov.circuit_breaker_clamps == 1, "friction clamped at delta_c_max")

	// Truth mismatch MUST block deepening & relax well rate toward W!
	contracted, cl2, ok2 := plasticity_record_verified_rent(&ov, 0, 1, 100, 1, 2)
	testing.expect(t, ok2 && !contracted && cl2 && ov.well_rates[0] == 350.0 && ov.edge_friction[1] == 1000, "truth mismatch blocks deepening and relaxes well")

	// Repeated positive rent clamps cleanly at m_min = 250.0 and bumps contraction_epoch!
	ce0 := ov.contraction_epoch
	for step in 0..<20 {
		_, _, _ = plasticity_record_verified_rent(&ov, 0, 1, 100, 0, u64(3 + step))
	}
	testing.expect(t, ov.well_rates[0] == 250.0 && ov.contraction_epoch > ce0 && ov.circuit_breaker_clamps >= 3, "m_min clamp and contraction_epoch bump")
}

// A8-G7: 1,000 warm active queries under Budgeted_Tracking_Allocator == 0 warm allocs, 0 leaks, 0 bad frees!
@(test)
a8_g7_zero_warm_query_allocations :: proc(t: ^testing.T) {
	seed := u64(0xA8_07_2026)
	N :: 64
	vecs := make([]f32, N * SEMANTIC_DIM)
	ids := make([]u64, N)
	groups := make([]u32, N)
	defer { delete(vecs); delete(ids); delete(groups) }
	for r in 0..<N {
		a8_make_unit_f32(&seed, vecs[r * SEMANTIC_DIM:(r + 1) * SEMANTIC_DIM])
		ids[r] = u64(r); groups[r] = u32(r)
	}
	bridge := new(Semantic_Cow_Bridge)
	defer { semantic_cow_bridge_destroy(bridge); free(bridge) }
	testing.expect(t, semantic_cow_bridge_build(bridge, vecs, ids, groups, 8) == .Ok, "bridge ok")

	edges := make([dynamic]Lawvere_Edge, 0, 128)
	defer delete(edges)
	for i in 0..<u32(N) {
		append(&edges, Lawvere_Edge{from = i, to = (i + 1) % N, forward_cost = 1, undo_cost = 2, valid_from_tick = 0, next_change_tick = max(u64), active = true})
		append(&edges, Lawvere_Edge{from = i, to = (i + 7) % N, forward_cost = 2, undo_cost = 3, valid_from_tick = 0, next_change_tick = max(u64), active = true})
	}
	csr, okc := active_csr_build(N, edges[:], BASE_EDGE_SCALE)
	defer active_csr_destroy(&csr)
	testing.expect(t, okc, "csr ok")
	ov: Active_Metric_Overlay
	defer overlay_destroy(&ov)
	testing.expect(t, overlay_init_empty(&ov, len(edges), .Optical_Active), "ov ok")
	ov.well_count = 2; ov.well_nodes[0] = 0; ov.well_rates[0] = 500.0; ov.well_nodes[1] = 32; ov.well_rates[1] = 500.0

	q_ws := new(Active_Query_Workspace)
	bidi_ws := new(Bidirectional_Workspace)
	rdr_ws := new(RDR_Workspace)
	rdr_vecs := make([]f64, 10 * SEMANTIC_DIM)
	rdr_br := make([]f64, 10 * SEMANTIC_DIM)
	rdr_coh := [10]bool{}
	cids := [10]u64{0, 1, 2, 3, 4, 5, 6, 7, 8, 9}
	wf_ws := new(Wavefront_Workspace)
	wc := new(Wavefront_Cache)
	defer {
		active_query_ws_destroy(q_ws); free(q_ws)
		bidi_ws_destroy(bidi_ws); free(bidi_ws)
		free(rdr_ws)
		delete(rdr_vecs); delete(rdr_br)
		wavefront_ws_destroy(wf_ws); free(wf_ws)
		wavefront_cache_destroy(wc); free(wc)
	}
	testing.expect(t, active_query_ws_init(q_ws, N, len(edges)) && bidi_ws_init(bidi_ws, N, len(edges)) && wavefront_ws_init(wf_ws, N, len(edges), 0), "ws init ok")
	testing.expect(t, wavefront_cache_build(wc, &csr, &ov, ov.well_nodes[:2], nil, 0, 1, wf_ws), "wc ok")

	handle, acq := bq.cow_acquire(bridge.directory, 0)
	defer bq.cow_release(bridge.directory, handle)
	testing.expect(t, acq, "acq ok")
	for c in 0..<10 {
		for d in 0..<SEMANTIC_DIM do rdr_vecs[c * SEMANTIC_DIM + d] = f64(handle.root.view.exact_rows[c * SEMANTIC_DIM + d])
	}

	budget: Budgeted_Tracking_Allocator
	budgeted_tracking_allocator_init(&budget, 1 << 24)
	saved := context.allocator
	context.allocator = budgeted_tracking_allocator(&budget)
	defer context.allocator = saved

	sink := 0
	for i in 0..<1000 {
		qv := vecs[(i % N) * SEMANTIC_DIM:((i % N) + 1) * SEMANTIC_DIM]
		ar := active_lawvere_search_topk(bridge, &csr, &ov, u32(i % N), qv, .Forward, 1, q_ws, wc)
		ir := active_bidirectional_interference(&csr, &ov, u32(i % N), u32((i + 5) % N), .Forward, 1, bidi_ws, 2000, 2000.0, 512)
		_ = active_build_bridge_vector(bridge, &csr, bidi_ws, ir.best_cost, 2000, 2000.0, handle.root.view.exact_rows, rdr_br[:SEMANTIC_DIM])
		rc, _, rs := rdr_four_state_scores(q_ws.query_unit[:], cids[:], rdr_vecs, rdr_br, rdr_coh[:], SEMANTIC_DIM, rdr_ws)
		if ar.status == .Ok && ir.reachable && rs == .Ok && rc == 10 do sink += 1
	}
	testing.expect(t, sink > 0, "1000 warm cycles ran")
	testing.expect_value(t, budget.alloc_count, u64(0))
	testing.expect_value(t, budget.resize_count, u64(0))
	testing.expect_value(t, budget.live_bytes, u64(0))
	testing.expect_value(t, budget.bad_free_count, u64(0))
}

// A8-G6b: Exact Jina-v5-Nano prefix constants and exact 1x hub-entry optical charge on span1 -> hub -> span2.
@(test)
a8_g6b_jina_prefixes_and_single_hub_transit_charge :: proc(t: ^testing.T) {
	testing.expect(t, A008_JINA_QUERY_PREFIX == "Query: " && a008_query_prefix(.Jina_V5) == A008_JINA_QUERY_PREFIX, "exact Query prefix")
	testing.expect(t, A008_JINA_DOCUMENT_PREFIX == "Document: " && a008_doc_prefix(.Jina_V5) == A008_JINA_DOCUMENT_PREFIX, "exact Document prefix")

	seed := u64(0xA8_6B_2026)
	SPANS :: 16
	HUB :: u32(SPANS)
	vecs := make([]f32, SPANS * SEMANTIC_DIM)
	ids := make([]u64, SPANS)
	groups := make([]u32, SPANS)
	defer { delete(vecs); delete(ids); delete(groups) }
	for r in 0..<SPANS {
		a8_make_unit_f32(&seed, vecs[r * SEMANTIC_DIM:(r + 1) * SEMANTIC_DIM])
		ids[r] = u64(r); groups[r] = u32(r)
	}
	bridge := new(Semantic_Cow_Bridge)
	defer { semantic_cow_bridge_destroy(bridge); free(bridge) }
	testing.expect(t, semantic_cow_bridge_build(bridge, vecs, ids, groups, 4) == .Ok, "bridge ok")

	edges := make([dynamic]Lawvere_Edge, 0, SPANS * 2)
	defer delete(edges)
	for r in 0..<u32(SPANS) {
		append(&edges, Lawvere_Edge{from = HUB, to = r, forward_cost = 1, undo_cost = 1, valid_from_tick = 0, next_change_tick = max(u64), active = true})
		append(&edges, Lawvere_Edge{from = r, to = HUB, forward_cost = 1, undo_cost = 1, valid_from_tick = 0, next_change_tick = max(u64), active = true})
	}
	ov: Active_Metric_Overlay
	field: Optical_Field_Result
	defer { overlay_destroy(&ov); optical_field_destroy(&field) }
	testing.expect(t, compute_optical_field(bridge, SPANS + 1, edges[:], nil, .Optical_Active, &ov, &field), "field ok")
	csr, okc := active_csr_build(SPANS + 1, edges[:], BASE_EDGE_SCALE)
	defer active_csr_destroy(&csr)
	testing.expect(t, okc, "csr ok")
	dist: [SPANS + 1]u64
	hbuf: [64]Active_Heap_Item
	_, okd := active_csr_dijkstra_all(&csr, 0, .Forward, 1, &ov, dist[:], hbuf[:])
	expected := 2 * BASE_EDGE_SCALE + field.hubs[0].delta_optics
	testing.expect(t, okd && field.hubs[0].delta_optics > 0 && dist[1] == expected, "2-hop span->hub->span charges exact 1x delta_optics")
}

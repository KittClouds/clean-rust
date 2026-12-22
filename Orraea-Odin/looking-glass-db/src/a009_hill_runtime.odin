package looking_glass_db

import "core:math"
import "core:time"
import bq "../../bionic-quant/src"
import cbwa "../../cbwa-v2/src"

// ============================================================================
// looking-glass-db-a009 · Hillclimb Runtime:
// 1. Predeclared 4-row H0-SCALE Vacuum-Optical RDR sensitivity grid with
//    honest Leave-One-Out (LOO) calibration for theta_vac and lambda_hat_plus.
// 2. Real H0-SCALE 32-pair cross-doc/cross-heading masked-edge 2-hop lens test.
// 3. 200-query online streaming active plasticity crucible (regime shift at 100,
//    partial shift-back at 160) driven by cbwa-v2 rent ledger + wavefronts.
//
// Zero H1, zero eval_final_reserved, zero quarantined docs/ novels.
// Zero warm heap allocations inside query/wavefront paths.
// ============================================================================

A009_MAX_MASKED_PAIRS :: 32
A009_STREAM_QUERIES   :: 200

A009_Grid_Row_Metrics :: struct {
	name:                        string,
	alpha_flux:                  f64,
	alpha_well:                  f64,
	alpha_recip:                 f64,
	theta_floor:                 f64,
	theta_vac_all24:             f64,
	lambda_hat_plus_all24:       f64,
	queries_ok:                  u32,
	judged_total:                u32,
	dense_hits_at10:             u32,
	active_graph_hits_at10:      u32,
	gold_in_union:               u32,
	matched_rdr_hits_at10:       u32,
	full_pipeline_rdr_hits_at10: u32,
	rescued_into_top10:          u32,
	displaced_from_top10:        u32,
	mrr_at10:                    f64,
	ndcg_at10:                   f64,
	abst_probes:                 u32,
	abst_unknown_count:          u32,
	abst_mean_p_vac:             f64,
	abst_max_support:            f64,
	judged_mean_p_vac:           f64,
	judged_false_abstentions:    u32,
	exactness_mismatches:        u32,
	loo_zero_peeking_ok:         bool,
}

A009_Masked_Arm_Metrics :: struct {
	name:          string,
	pair_count:    u32,
	recall_at5:    u32,
	recall_at10:   u32,
	mrr_at10:      f64,
	gold_in_union: u32,
}

A009_Masked_Edge_Report :: struct {
	pair_count:            u32,
	mean_shared_lenses:    f64,
	mean_target_dense_cos: f64,
	arm_a_dense_only:      A009_Masked_Arm_Metrics,
	arm_b_passive_69k:     A009_Masked_Arm_Metrics,
	arm_c_optical_graph:   A009_Masked_Arm_Metrics,
	arm_c_optical_rdr:     A009_Masked_Arm_Metrics,
}

A009_Stream_Window :: struct {
	name:              string,
	start_query:       u32,
	end_query_excl:    u32,
	static_recall_at5: f64,
	live_recall_at5:   f64,
	static_mean_items: f64,
	live_mean_items:   f64,
}

A009_Plasticity_Report :: struct {
	queries_total:          u32,
	early_0_24:             A009_Stream_Window,
	late_a_75_99:           A009_Stream_Window,
	post_shift_100_124:     A009_Stream_Window,
	adapted_b_135_159:      A009_Stream_Window,
	shift_back_160_199:     A009_Stream_Window,
	mean_wavefront_pct:     f64,
	exactness_mismatches:   u32,
	wavefront_mismatches:   u32,
	rent_ledger_lifetime:   i64,
	rent_cash_flow:         i64,
	rent_ledger_diff:       i64,
	truth_mismatches:       u32,
	circuit_breaker_clamps: u64,
	warm_wavefront_allocs:  u64,
	clamp_bounds_ok:        bool,
	climb_verified:         bool,
}

A009_Hill_Receipt :: struct {
	status:                bool,
	failure_stage:         u32,
	device:                string,
	spans:                 u32,
	graph_nodes:           u32,
	entity_nodes:          u32,
	raw_graptor_edges:     u32,
	csr_directed_edges:    u32,
	judged_queries:        u32,
	abstention_probes:     u32,
	frozen_jina_hits_at10: u32,
	frozen_jina_total:     u32,
	dense_hits_at10:       u32,
	promoted_well_count:   u32,
	grid:                  [4]A009_Grid_Row_Metrics,
	masked_edge:           A009_Masked_Edge_Report,
	plasticity:            A009_Plasticity_Report,
	seconds_total:         f64,
	seconds_h0_prep:       f64,
	seconds_grid:          f64,
	seconds_masked_edge:   f64,
	seconds_plasticity:    f64,
}

// ============================================================================
// Internal Helpers
// ============================================================================

@(private="file")
a9_rng :: proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x ~= x >> 12
	x ~= x << 25
	x ~= x >> 27
	s^ = x
	return x * 0x2545_F491_4F6C_DD1D
}

@(private="file")
a9_rng_f64 :: proc "contextless" (s: ^u64) -> f64 {
	return f64(a9_rng(s) >> 11) * (1.0 / 9007199254740992.0)
}

@(private="file")
a9_rng_normal :: proc "contextless" (s: ^u64) -> f64 {
	acc := 0.0
	for _ in 0..<12 do acc += a9_rng_f64(s)
	return acc - 6.0
}

@(private="file")
a9_make_unit_f32 :: proc(s: ^u64, dst: []f32) {
	nsq := 0.0
	for d in 0..<SEMANTIC_DIM {
		v := a9_rng_normal(s)
		dst[d] = f32(v)
		nsq += v * v
	}
	inv := 1.0 / math.sqrt(max(nsq, 1e-24))
	for d in 0..<SEMANTIC_DIM do dst[d] = f32(f64(dst[d]) * inv)
}

@(private="file")
a9_flat_topk :: proc(
	exact_rows: []f32,
	bridge:     ^Semantic_Cow_Bridge,
	query:      []f32,
	exclude_id: u64,
	has_excl:   bool,
	top_ids:    []u64,
	top_rows:   []int,
	top_scores: []f64,
) -> (got: int, ok: bool) {
	k := len(top_ids)
	if k <= 0 || len(top_rows) < k || len(top_scores) < k do return 0, false
	qn := 0.0
	for d in 0..<SEMANTIC_DIM do qn += f64(query[d]) * f64(query[d])
	if qn <= 1.0e-24 do return 0, false
	qinv := 1.0 / math.sqrt(qn)
	for i in 0..<k { top_scores[i] = -math.inf_f64(1); top_ids[i] = 0; top_rows[i] = -1 }
	for r in 0..<int(bridge.row_count) {
		id := bridge.entity_ids[r]
		if has_excl && id == exclude_id do continue
		ro := int(bridge.row_ids[r]) * SEMANTIC_DIM
		s := 0.0
		for d in 0..<SEMANTIC_DIM do s += f64(query[d]) * qinv * f64(exact_rows[ro + d])
		if got == k && (s < top_scores[k - 1] || (s == top_scores[k - 1] && id >= top_ids[k - 1])) do continue
		pos := got
		if pos >= k { pos = k - 1 } else { got += 1 }
		for pos > 0 && (s > top_scores[pos - 1] || (s == top_scores[pos - 1] && id < top_ids[pos - 1])) {
			top_scores[pos] = top_scores[pos - 1]
			top_ids[pos] = top_ids[pos - 1]
			top_rows[pos] = top_rows[pos - 1]
			pos -= 1
		}
		top_scores[pos] = s; top_ids[pos] = id; top_rows[pos] = r
	}
	return got, true
}

@(private="file")
a9_add_cand :: proc(ids: ^[RDR_MAX_CANDIDATES]u64, rows: ^[RDR_MAX_CANDIDATES]int, cnt: ^int, id: u64, row: int) {
	for i in 0..<cnt^ do if ids[i] == id do return
	if cnt^ >= RDR_MAX_CANDIDATES do return
	ids[cnt^] = id
	rows[cnt^] = row
	cnt^ += 1
}

@(private="file")
a9_sort_desc :: proc(order: []int, scores: []f64, ids: []u64, cnt: int) {
	for i in 0..<cnt do order[i] = i
	for i in 1..<cnt {
		j := i
		for j > 0 {
			a, b := order[j - 1], order[j]
			if scores[a] > scores[b] || (scores[a] == scores[b] && ids[a] <= ids[b]) do break
			order[j - 1], order[j] = b, a
			j -= 1
		}
	}
}

// Compute well_affinity[c] (max shared promoted well (1 - m_w / W) across top-3 query anchors)
// and recip_bonus[c] (fraction of candidate c's coherent optical hubs reaching query top-16).
@(private="file")
a9_compute_well_and_recip :: proc(
	bridge:        ^Semantic_Cow_Bridge,
	csr:           ^Active_Lawvere_CSR,
	ov:            ^Active_Metric_Overlay,
	field:         ^Optical_Field_Result,
	q_top16_rows:  []int,
	q_top3_rows:   []int,
	cand_row:      int,
	well_member:   []u32, // ACTIVE_MAX_WELLS * span_n packed bitmask or byte flags? use u16 bitmask per span!
) -> (well_aff: f64, recip: f64) {
	span_n := int(bridge.row_count)
	c_mask := well_member[cand_row]
	if c_mask != 0 && ov.well_count > 0 && ov.W > 0.0 {
		for w in 0..<ov.well_count {
			if (c_mask & (u32(1) << u32(w))) == 0 do continue
			shared := false
			for qr in q_top3_rows {
				if qr >= 0 && qr < span_n && (well_member[qr] & (u32(1) << u32(w))) != 0 {
					shared = true
					break
				}
			}
			if shared {
				aff := clamp(1.0 - ov.well_rates[w] / ov.W, 0.0, 1.0)
				if aff > well_aff do well_aff = aff
			}
		}
	}

	// Reciprocal optical bridge consistency over candidate's coherent hubs (R_bar_mu >= 0.45).
	coh_hubs := 0
	recip_hubs := 0
	lo, hi := int(csr.fwd_offsets[cand_row]), int(csr.fwd_offsets[cand_row + 1])
	for p := lo; p < hi && coh_hubs < 16; p += 1 {
		hub := int(csr.edges[int(csr.fwd_edge_idx[p])].to)
		if hub < span_n || hub >= int(csr.vertex_count) do continue
		entry := field.hubs[hub - span_n]
		if entry.r_bar_mu < OPTICAL_WELL_MIN_R do continue
		coh_hubs += 1
		// Check whether this coherent hub reaches any span in query top-16 (excluding cand_row).
		h_lo, h_hi := int(csr.fwd_offsets[hub]), int(csr.fwd_offsets[hub + 1])
		hit_q := false
		for hp := h_lo; hp < h_hi && !hit_q; hp += 1 {
			dst := int(csr.edges[int(csr.fwd_edge_idx[hp])].to)
			if dst == cand_row || dst >= span_n do continue
			for qr in q_top16_rows {
				if qr == dst { hit_q = true; break }
			}
		}
		if hit_q do recip_hubs += 1
	}
	if coh_hubs > 0 do recip = f64(recip_hubs) / f64(coh_hubs)
	return well_aff, recip
}

@(private="file")
a9_build_well_membership :: proc(
	bridge: ^Semantic_Cow_Bridge,
	csr:    ^Active_Lawvere_CSR,
	ov:     ^Active_Metric_Overlay,
	out:    []u32,
) {
	span_n := int(bridge.row_count)
	for i in 0..<span_n do out[i] = 0
	for w in 0..<ov.well_count {
		wn := int(ov.well_nodes[w])
		bit := u32(1) << u32(w)
		if wn < span_n {
			out[wn] |= bit
			continue
		}
		lo, hi := int(csr.fwd_offsets[wn]), int(csr.fwd_offsets[wn + 1])
		for p := lo; p < hi; p += 1 {
			dst := int(csr.edges[int(csr.fwd_edge_idx[p])].to)
			if dst < span_n do out[dst] |= bit
		}
	}
}

@(private="file")
a9_predeclared_grid :: proc() -> [4]Optical_Fusion_Config {
	return [4]Optical_Fusion_Config{
		{name = "grid_0_vacuum_only",  alpha_flux = 0.00, alpha_well = 0.00, alpha_recip = 0.00, theta_floor = OPT_FLUX_DEFAULT_THETA_FLOOR, temperature = RDR_TEMPERATURE},
		{name = "grid_1_conservative", alpha_flux = 0.08, alpha_well = 0.04, alpha_recip = 0.04, theta_floor = OPT_FLUX_DEFAULT_THETA_FLOOR, temperature = RDR_TEMPERATURE},
		{name = "grid_2_moderate",     alpha_flux = 0.14, alpha_well = 0.07, alpha_recip = 0.06, theta_floor = OPT_FLUX_DEFAULT_THETA_FLOOR, temperature = RDR_TEMPERATURE},
		{name = "grid_3_strong",       alpha_flux = 0.22, alpha_well = 0.10, alpha_recip = 0.08, theta_floor = OPT_FLUX_DEFAULT_THETA_FLOOR, temperature = RDR_TEMPERATURE},
	}
}

// ============================================================================
// Part A: Online Streaming Active Plasticity Crucible (A9-G4)
// 512-span multi-cluster graph, 16 conceptual wells (0..7 Regime A, 8..15 B),
// 4 noise hubs, 4 cheap distractor traps; 200 queries with regime shift at 100
// and partial shift-back at 160. Driven by cbwa-v2 rent ledger + wavefronts.
// ============================================================================

@(private="file")
a9_window_finalize :: proc(name: string, s, e: u32, sh, lh: f64, si, li: f64) -> A009_Stream_Window {
	n := max(f64(e - s), 1.0)
	return A009_Stream_Window{
		name              = name,
		start_query       = s,
		end_query_excl    = e,
		static_recall_at5 = sh / n,
		live_recall_at5   = lh / n,
		static_mean_items = si / n,
		live_mean_items   = li / n,
	}
}

a009_run_streaming_plasticity_crucible :: proc(out: ^A009_Plasticity_Report, allocator := context.allocator) -> bool {
	if out == nil do return false
	out^ = A009_Plasticity_Report{queries_total = A009_STREAM_QUERIES, clamp_bounds_ok = true}

	SPANS :: 512
	NUM_WELLS :: 16
	SPANS_PER_WELL :: 32
	NOISE_HUBS :: 4
	TRAP_HUBS :: 4
	WELL_BASE :: u32(SPANS)                // 512..527
	NOISE_BASE :: u32(SPANS + NUM_WELLS)   // 528..531
	TRAP_BASE :: u32(NOISE_BASE + NOISE_HUBS) // 532..535
	TOTAL_V :: u32(TRAP_BASE + TRAP_HUBS)  // 536

	seed := u64(0xA9_04_2026_1220)
	vecs := make([]f32, SPANS * SEMANTIC_DIM, allocator)
	ids := make([]u64, SPANS, allocator)
	groups := make([]u32, SPANS, allocator)
	well_anchors := make([]f32, NUM_WELLS * SEMANTIC_DIM, allocator)
	defer {
		delete(vecs, allocator); delete(ids, allocator); delete(groups, allocator); delete(well_anchors, allocator)
	}

	// Build 16 well-separated cluster directions on S^767.
	for w in 0..<NUM_WELLS {
		a9_make_unit_f32(&seed, well_anchors[w * SEMANTIC_DIM:(w + 1) * SEMANTIC_DIM])
	}
	for w in 0..<NUM_WELLS {
		anc := well_anchors[w * SEMANTIC_DIM:(w + 1) * SEMANTIC_DIM]
		for j in 0..<SPANS_PER_WELL {
			r := w * SPANS_PER_WELL + j
			dst := vecs[r * SEMANTIC_DIM:(r + 1) * SEMANTIC_DIM]
			nsq := 0.0
			for d in 0..<SEMANTIC_DIM {
				v := f64(anc[d]) + 0.020 * a9_rng_normal(&seed)
				dst[d] = f32(v)
				nsq += v * v
			}
			inv := 1.0 / math.sqrt(max(nsq, 1e-24))
			for d in 0..<SEMANTIC_DIM do dst[d] = f32(f64(dst[d]) * inv)
			ids[r] = u64(r)
			groups[r] = u32(r)
		}
	}

	bridge := new(Semantic_Cow_Bridge, allocator)
	defer { semantic_cow_bridge_destroy(bridge); free(bridge, allocator) }
	if semantic_cow_bridge_build(bridge, vecs, ids, groups, 16, allocator) != .Ok do return false

	edges := make([dynamic]Lawvere_Edge, 0, SPANS * 6, allocator)
	defer delete(edges)

	// Record well-entry edge index for each well (first outgoing span->well edge, wait: better
	// record hub->span? No, plasticity_record_verified_rent updates well_rates[w] AND edge_friction[ei]).
	// For each span, connect span <-> own well (base forward cost 3 -> total 2-hop = 6000).
	well_entry_edge: [NUM_WELLS]u32
	for w in 0..<NUM_WELLS {
		wn := WELL_BASE + u32(w)
		for j in 0..<SPANS_PER_WELL {
			sr := u32(w * SPANS_PER_WELL + j)
			if j == 0 do well_entry_edge[w] = u32(len(edges))
			append(&edges, Lawvere_Edge{from = sr, to = wn, forward_cost = 3, undo_cost = 4, valid_from_tick = 0, next_change_tick = max(u64), active = true})
			append(&edges, Lawvere_Edge{from = wn, to = sr, forward_cost = 3, undo_cost = 4, valid_from_tick = 0, next_change_tick = max(u64), active = true})
		}
	}
	// 4 random-direction noise hubs (high degree, scattered directions).
	for nh in 0..<NOISE_HUBS {
		hn := NOISE_BASE + u32(nh)
		for _ in 0..<48 {
			sr := u32(a9_rng(&seed) % SPANS)
			append(&edges, Lawvere_Edge{from = sr, to = hn, forward_cost = 3, undo_cost = 3, valid_from_tick = 0, next_change_tick = max(u64), active = true})
			append(&edges, Lawvere_Edge{from = hn, to = sr, forward_cost = 3, undo_cost = 3, valid_from_tick = 0, next_change_tick = max(u64), active = true})
		}
	}
	// 4 cheap distractor trap hubs connecting source clusters (w) to wrong-cluster decoys ((w + 5) % 16)
	// with cost 1 (2-hop = 2000 << 6000!), luring static frozen space into distractors!
	trap_edge_by_well: [NUM_WELLS][5]u32 // first 5 decoy edges from trap_hub -> wrong cluster (or src->trap)
	trap_edge_cnt: [NUM_WELLS]int
	for w in 0..<NUM_WELLS {
		th := TRAP_BASE + u32(w % TRAP_HUBS)
		wrong_w := (w + 5) % NUM_WELLS
		// Connect query entry span (w*32 + 0..3) -> trap hub at cost 1, and trap hub -> 5 wrong-cluster decoys at cost 1.
		for j in 0..<4 {
			sr := u32(w * SPANS_PER_WELL + j)
			ei := u32(len(edges))
			append(&edges, Lawvere_Edge{from = sr, to = th, forward_cost = 1, undo_cost = 2, valid_from_tick = 0, next_change_tick = max(u64), active = true})
			if trap_edge_cnt[w] < 5 {
				trap_edge_by_well[w][trap_edge_cnt[w]] = ei
				trap_edge_cnt[w] += 1
			}
		}
		for j in 0..<5 {
			dr := u32(wrong_w * SPANS_PER_WELL + 10 + j)
			append(&edges, Lawvere_Edge{from = th, to = dr, forward_cost = 1, undo_cost = 2, valid_from_tick = 0, next_change_tick = max(u64), active = true})
		}
	}

	csr, okc := active_csr_build(TOTAL_V, edges[:], BASE_EDGE_SCALE, allocator)
	if !okc do return false
	defer active_csr_destroy(&csr)

	// Static Frozen Control & Live Streaming Active Space start from IDENTICAL optical initial state
	// (exact same 16 promoted wells starting at W = 1000.0 so ONLY online plasticity differs!).
	ov_static := new(Active_Metric_Overlay, allocator)
	ov_live := new(Active_Metric_Overlay, allocator)
	defer { overlay_destroy(ov_static); free(ov_static, allocator); overlay_destroy(ov_live); free(ov_live, allocator) }
	if !overlay_init_empty(ov_static, len(edges), .Optical_Active, OPTICAL_DEFAULT_W, OPTICAL_DEFAULT_DELTA_MAX, allocator) ||
	   !overlay_init_empty(ov_live, len(edges), .Optical_Active, OPTICAL_DEFAULT_W, OPTICAL_DEFAULT_DELTA_MAX, allocator) {
		return false
	}
	// Compute optical impedance once for honest baseline walls (noise hubs get high impedance, wells stay low).
	opt_field: Optical_Field_Result
	tmp_ov: Active_Metric_Overlay
	if !compute_optical_field(bridge, TOTAL_V, edges[:], nil, .Optical_Active, &tmp_ov, &opt_field, OPTICAL_DEFAULT_W, OPTICAL_DEFAULT_DELTA_MAX, allocator) {
		return false
	}
	defer { optical_field_destroy(&opt_field); overlay_destroy(&tmp_ov) }
	copy(ov_static.edge_static_optics, tmp_ov.edge_static_optics)
	copy(ov_live.edge_static_optics, tmp_ov.edge_static_optics)
	ov_static.well_count = NUM_WELLS
	ov_live.well_count = NUM_WELLS
	for w in 0..<NUM_WELLS {
		ov_static.well_nodes[w] = WELL_BASE + u32(w)
		ov_static.well_rates[w] = OPTICAL_DEFAULT_W // frozen W
		ov_live.well_nodes[w] = WELL_BASE + u32(w)
		ov_live.well_rates[w] = OPTICAL_DEFAULT_W   // starts identical to static!
	}

	// Map each span node -> cell ID so Wavefront_Cache maintains cell_well_min cleanly.
	cell_of := make([]u32, TOTAL_V, allocator)
	defer delete(cell_of, allocator)
	for i in 0..<int(TOTAL_V) do cell_of[i] = max(u32)
	for c in 0..<int(bridge.cell_count) {
		cell := bridge.cells[c]
		for mi in 0..<int(cell.count) {
			row := int(bridge.cell_members[int(cell.member_start) + mi])
			cell_of[row] = u32(c)
		}
	}

	q_ws := new(Active_Query_Workspace, allocator)
	wf_ws := new(Wavefront_Workspace, allocator)
	wc_static := new(Wavefront_Cache, allocator)
	wc_live := new(Wavefront_Cache, allocator)
	defer {
		active_query_ws_destroy(q_ws); free(q_ws, allocator)
		wavefront_ws_destroy(wf_ws); free(wf_ws, allocator)
		wavefront_cache_destroy(wc_static); free(wc_static, allocator)
		wavefront_cache_destroy(wc_live); free(wc_live, allocator)
	}
	if !active_query_ws_init(q_ws, TOTAL_V, len(edges), allocator) ||
	   !wavefront_ws_init(wf_ws, TOTAL_V, len(edges), int(bridge.cell_count), allocator) ||
	   !wavefront_cache_build(wc_static, &csr, ov_static, ov_static.well_nodes[:NUM_WELLS], cell_of, int(bridge.cell_count), 1, wf_ws, allocator) ||
	   !wavefront_cache_build(wc_live, &csr, ov_live, ov_live.well_nodes[:NUM_WELLS], cell_of, int(bridge.cell_count), 1, wf_ws, allocator) {
		return false
	}

	// cbwa-v2 Rent Ledger: 1 empirical law per well (16 laws).
	cs := cbwa.cond_state_init(8, allocator)
	cbwa_reg := cbwa.law_registry_init(allocator)
	rent_ledger := new(Operational_Rent_Ledger, allocator)
	defer {
		cbwa.law_registry_destroy(&cbwa_reg)
		cbwa.cond_state_destroy(&cs)
		free(rent_ledger, allocator)
	}
	for _ in 0..<NUM_WELLS {
		lid, lerr := cbwa.law_admit_empirical(&cbwa_reg, &cs, cbwa.Formula_Id(1), cbwa.Formula_Id(1), 0, 0, 2, 1, 0, 1, 0)
		if lerr != .None do return false
		if !rent_ledger_register(rent_ledger, lid, 0, 0, 0) do return false
	}

	// Scratch for exact Dijkstra verification of Wavefront_Cache (allocated outside tracking).
	ref_f := make([]u64, int(TOTAL_V), allocator)
	ref_t := make([]u64, int(TOTAL_V), allocator)
	ref_h := make([]Active_Heap_Item, len(edges) * 2 + int(TOTAL_V) + 64, allocator)
	q_mixed := make([]f32, SEMANTIC_DIM, allocator)
	defer { delete(ref_f, allocator); delete(ref_t, allocator); delete(ref_h, allocator); delete(q_mixed, allocator) }

	// Window accumulators: [0]=early(0..24), [1]=late_a(75..99), [2]=post_shift(100..124), [3]=adapted_b(135..159), [4]=shift_back(160..199).
	w_sh, w_lh, w_si, w_li: [5]f64
	total_wf_touched := u64(0)
	total_wf_updates := u64(0)
	warm_allocs := u64(0)

	budget: Budgeted_Tracking_Allocator
	budgeted_tracking_allocator_init(&budget, 1 << 24)
	saved_alloc := context.allocator

	for t in 0..<A009_STREAM_QUERIES {
		w := 0
		if t < 100 {
			w = t % 8 // Regime A: wells 0..7
		} else if t < 160 {
			w = 8 + (t % 8) // Hard regime shift to Regime B: wells 8..15
		} else {
			// Partial shift-back: half Regime A (0..3), half Regime B (8..11).
			w = (t / 2) % 4 if (t & 1) == 0 else 8 + ((t / 2) % 4)
		}
		q_row := u32(w * SPANS_PER_WELL + (t % 4))
		// Oracle query vector leans toward true cluster anchor + moderate noise toward the decoy cluster
		// (simulating ambiguous lexical overlap where graph distance breaks the tie!).
		wrong_w := (w + 5) % NUM_WELLS
		q_anc := well_anchors[w * SEMANTIC_DIM:(w + 1) * SEMANTIC_DIM]
		d_anc := well_anchors[wrong_w * SEMANTIC_DIM:(wrong_w + 1) * SEMANTIC_DIM]
		qnsq := 0.0
		for d in 0..<SEMANTIC_DIM {
			v := 0.65 * f64(q_anc[d]) + 0.72 * f64(d_anc[d])
			q_mixed[d] = f32(v)
			qnsq += v * v
		}
		qinv := 1.0 / math.sqrt(max(qnsq, 1e-24))
		for d in 0..<SEMANTIC_DIM do q_mixed[d] = f32(f64(q_mixed[d]) * qinv)

		// Track zero allocations during query + wavefront step!
		context.allocator = budgeted_tracking_allocator(&budget)
		sr_static := active_lawvere_search_topk(bridge, &csr, ov_static, q_row, q_mixed, .Forward, 1, q_ws, wc_static)
		sr_live := active_lawvere_search_topk(bridge, &csr, ov_live, q_row, q_mixed, .Forward, 1, q_ws, wc_live)
		context.allocator = saved_alloc

		if sr_static.status != .Ok || sr_live.status != .Ok {
			out.exactness_mismatches += 1
			return false
		}

		// Score Recall@5: gold spans are members of true cluster w (excluding q_row itself, range [w*32+4 .. w*32+31]).
		gold_lo, gold_hi := u64(w * SPANS_PER_WELL), u64((w + 1) * SPANS_PER_WELL)
		wrong_lo, wrong_hi := u64(wrong_w * SPANS_PER_WELL), u64((wrong_w + 1) * SPANS_PER_WELL)
		s_hits, l_hits, l_traps := 0, 0, 0
		for k in 0..<min(sr_static.count, 5) {
			id := sr_static.ids[k]
			if id >= gold_lo && id < gold_hi && id != u64(q_row) do s_hits += 1
		}
		for k in 0..<min(sr_live.count, 5) {
			id := sr_live.ids[k]
			if id >= gold_lo && id < gold_hi && id != u64(q_row) do l_hits += 1
			if id >= wrong_lo && id < wrong_hi do l_traps += 1
		}
		s_r5 := f64(s_hits) / 5.0
		l_r5 := f64(l_hits) / 5.0

		if t < 25 {
			w_sh[0] += s_r5; w_lh[0] += l_r5; w_si[0] += f64(sr_static.items_considered); w_li[0] += f64(sr_live.items_considered)
		} else if t >= 75 && t < 100 {
			w_sh[1] += s_r5; w_lh[1] += l_r5; w_si[1] += f64(sr_static.items_considered); w_li[1] += f64(sr_live.items_considered)
		} else if t >= 100 && t < 125 {
			w_sh[2] += s_r5; w_lh[2] += l_r5; w_si[2] += f64(sr_static.items_considered); w_li[2] += f64(sr_live.items_considered)
		} else if t >= 135 && t < 160 {
			w_sh[3] += s_r5; w_lh[3] += l_r5; w_si[3] += f64(sr_static.items_considered); w_li[3] += f64(sr_live.items_considered)
		} else if t >= 160 {
			w_sh[4] += s_r5; w_lh[4] += l_r5; w_si[4] += f64(sr_static.items_considered); w_li[4] += f64(sr_live.items_considered)
		}

		// Online streaming plasticity driven by verified feedback & cbwa-v2 rent ledger.
		clk := u64(t + 1)
		// 1. If a cheap distractor trap poisoned top-5, inflate trap friction + bounded expansion wavefront!
		if l_traps > 0 {
			ei := trap_edge_by_well[w][t % 4]
			_, _, _ = plasticity_record_trap_friction(ov_live, ei, 2500, clk)
			context.allocator = budgeted_tracking_allocator(&budget)
			st := wavefront_apply_expansion(wc_live, &csr, ov_live, ei, 1, wf_ws)
			context.allocator = saved_alloc
			total_wf_touched += st.vertices_touched
			total_wf_updates += 1
		}
		// 2. Feed verified well observation to cbwa-v2 rent ledger (using real items_skipped savings!).
		obs := Rent_Observation{
			cold_items_skipped = i64(max(u32(1), sr_live.items_skipped)),
			verified_match     = (l_hits > 0),
			verification_fallback_work = i64(max(l_traps * 2, 1)),
			probe_cost         = 1,
		}
		rr := rent_observe(&cbwa_reg, rent_ledger, w, obs)
		prior_f := ov_live.edge_friction[int(well_entry_edge[w])]
		contracted, _, ok_p := plasticity_record_verified_rent(ov_live, w, well_entry_edge[w], rr.marginal_net, 0, clk)
		if !ok_p do return false
		if contracted && ov_live.edge_friction[int(well_entry_edge[w])] < prior_f {
			context.allocator = budgeted_tracking_allocator(&budget)
			st := wavefront_apply_contraction(wc_live, &csr, ov_live, well_entry_edge[w], 1, wf_ws)
			context.allocator = saved_alloc
			total_wf_touched += st.vertices_touched
			total_wf_updates += 1
		}

		// Periodically (every 20 queries + final query) verify Wavefront_Cache == fresh Dijkstra across ALL 16 wells!
		if t % 20 == 19 || t == A009_STREAM_QUERIES - 1 {
			for ww in 0..<NUM_WELLS {
				_, _ = active_csr_dijkstra_all(&csr, ov_live.well_nodes[ww], .Forward, 1, ov_live, ref_f, ref_h)
				_, _ = active_csr_dijkstra_to_target_fwd(&csr, ov_live.well_nodes[ww], 1, ov_live, ref_t, ref_h)
				off := ww * int(TOTAL_V)
				for v in 0..<int(TOTAL_V) {
					if wc_live.dist_from_well[off + v] != ref_f[v] || wc_live.dist_to_well[off + v] != ref_t[v] {
						out.wavefront_mismatches += 1
					}
				}
			}
		}

		// Circuit breaker clamp check.
		for ww in 0..<NUM_WELLS {
			r := ov_live.well_rates[ww]
			if r < ov_live.m_min || r > ov_live.W || math.is_nan(r) do out.clamp_bounds_ok = false
		}
		for fr in ov_live.edge_friction {
			if fr > ov_live.delta_c_max do out.clamp_bounds_ok = false
		}
	}

	warm_allocs = budget.alloc_count + budget.resize_count
	out.warm_wavefront_allocs = warm_allocs
	out.early_0_24 = a9_window_finalize("early_0_24", 0, 25, w_sh[0], w_lh[0], w_si[0], w_li[0])
	out.late_a_75_99 = a9_window_finalize("late_a_75_99", 75, 100, w_sh[1], w_lh[1], w_si[1], w_li[1])
	out.post_shift_100_124 = a9_window_finalize("post_shift_100_124", 100, 125, w_sh[2], w_lh[2], w_si[2], w_li[2])
	out.adapted_b_135_159 = a9_window_finalize("adapted_b_135_159", 135, 160, w_sh[3], w_lh[3], w_si[3], w_li[3])
	out.shift_back_160_199 = a9_window_finalize("shift_back_160_199", 160, 200, w_sh[4], w_lh[4], w_si[4], w_li[4])

	if total_wf_updates > 0 {
		out.mean_wavefront_pct = (f64(total_wf_touched) / (f64(total_wf_updates) * 2.0 * f64(NUM_WELLS) * f64(TOTAL_V))) * 100.0
	}
	out.rent_ledger_lifetime = rent_ledger_lifetime_sum(&cbwa_reg, rent_ledger)
	out.rent_cash_flow = rent_ledger.cash_flow
	out.rent_ledger_diff = out.rent_ledger_lifetime - out.rent_cash_flow
	out.truth_mismatches = rent_ledger.truth_mismatches
	out.circuit_breaker_clamps = ov_live.circuit_breaker_clamps

	late_a_ok := (out.late_a_75_99.live_recall_at5 > out.late_a_75_99.static_recall_at5 + 1e-6) ||
		(out.late_a_75_99.live_recall_at5 >= out.late_a_75_99.static_recall_at5 - 1e-6 && out.late_a_75_99.live_mean_items < out.late_a_75_99.static_mean_items)
	adapted_b_ok := (out.adapted_b_135_159.live_recall_at5 > out.adapted_b_135_159.static_recall_at5 + 1e-6) ||
		(out.adapted_b_135_159.live_recall_at5 >= out.adapted_b_135_159.static_recall_at5 - 1e-6 && out.adapted_b_135_159.live_mean_items < out.adapted_b_135_159.static_mean_items)
	out.climb_verified = late_a_ok && adapted_b_ok && out.wavefront_mismatches == 0 && out.rent_ledger_diff == 0 && out.truth_mismatches == 0 && out.clamp_bounds_ok && out.mean_wavefront_pct < 15.0 && warm_allocs == 0
	return true
}

// ============================================================================
// Part B: Full Real H0-SCALE Hillclimb Driver (4-Row Grid + 32 Masked-Edge + Stream)
// ============================================================================

@(private="file")
a9_h0_has_direct_span_edge :: proc(csr: ^Active_Lawvere_CSR, a, b: u32) -> bool {
	lo, hi := int(csr.fwd_offsets[int(a)]), int(csr.fwd_offsets[int(a) + 1])
	for p := lo; p < hi; p += 1 do if csr.edges[int(csr.fwd_edge_idx[p])].to == b do return true
	lo2, hi2 := int(csr.fwd_offsets[int(b)]), int(csr.fwd_offsets[int(b) + 1])
	for p := lo2; p < hi2; p += 1 do if csr.edges[int(csr.fwd_edge_idx[p])].to == a do return true
	return false
}

@(private="file")
a9_eval_masked_edge_benchmark :: proc(
	imp:         ^A008_Import,
	bridge:      ^Semantic_Cow_Bridge,
	csr:         ^Active_Lawvere_CSR,
	ov_pass:     ^Active_Metric_Overlay,
	ov_opt:      ^Active_Metric_Overlay,
	opt_field:   ^Optical_Field_Result,
	wc_pass:     ^Wavefront_Cache,
	wc_opt:      ^Wavefront_Cache,
	well_member: []u32,
	exact_rows:  []f32,
	embedded:    []f32,
	theta_vac:   f64,
	q_ws:        ^Active_Query_Workspace,
	bidi_ws:     ^Bidirectional_Workspace,
	opt_rdr_ws:  ^Optical_RDR_Workspace,
	rdr_vecs:    []f64,
	rdr_bridges: []f64,
	rdr_coh:     []bool,
	rdr_phi:     []f64,
	rdr_wa:      []f64,
	rdr_rb:      []f64,
	rdr_q:       []f64,
	out:         ^A009_Masked_Edge_Report,
	allocator := context.allocator,
) -> bool {
	span_n := int(bridge.row_count)
	out^ = A009_Masked_Edge_Report{
		arm_a_dense_only    = {name = "arm_a_dense_only"},
		arm_b_passive_69k   = {name = "arm_b_passive_69k"},
		arm_c_optical_graph = {name = "arm_c_optical_graph"},
		arm_c_optical_rdr   = {name = "arm_c_optical_flux_rdr"},
	}

	// Deterministically mine 32 real cross-doc / cross-heading 2-hop pairs sharing >= 2 coherent
	// optical lenses (R_bar_mu >= 0.45, hub_deg <= 64), target strictly outside raw Dense@5!
	seed_rows: [A009_MAX_MASKED_PAIRS]int
	target_rows: [A009_MAX_MASKED_PAIRS]int
	shared_counts := make([]u16, span_n, allocator)
	touched := make([]u32, span_n, allocator)
	touch_stamp := make([]u32, span_n, allocator)
	defer { delete(shared_counts, allocator); delete(touched, allocator); delete(touch_stamp, allocator) }
	cur_stamp := u32(0)

	top5_ids: [5]u64; top5_rows: [5]int; top5_sc: [5]f64
	top10_ids: [10]u64; top10_rows: [10]int; top10_sc: [10]f64
	top16_ids: [16]u64; top16_rows: [16]int; top16_sc: [16]f64
	pair_cnt := 0
	sum_shared, sum_cos := 0.0, 0.0

	for s := 0; s < span_n && pair_cnt < A009_MAX_MASKED_PAIRS; s += 7 {
		cur_stamp += 1
		if cur_stamp == 0 { for &v in touch_stamp do v = 0; cur_stamp = 1 }
		t_cnt := 0
		lo, hi := int(csr.fwd_offsets[s]), int(csr.fwd_offsets[s + 1])
		for p := lo; p < hi; p += 1 {
			hub := int(csr.edges[int(csr.fwd_edge_idx[p])].to)
			if hub < span_n || hub >= int(csr.vertex_count) do continue
			entry := opt_field.hubs[hub - span_n]
			if entry.r_bar_mu < OPTICAL_WELL_MIN_R || entry.degree > 64 do continue
			h_lo, h_hi := int(csr.fwd_offsets[hub]), int(csr.fwd_offsets[hub + 1])
			for hp := h_lo; hp < h_hi; hp += 1 {
				dst := int(csr.edges[int(csr.fwd_edge_idx[hp])].to)
				if dst == s || dst >= span_n do continue
				if touch_stamp[dst] != cur_stamp {
					touch_stamp[dst] = cur_stamp
					shared_counts[dst] = 1
					touched[t_cnt] = u32(dst)
					t_cnt += 1
				} else {
					shared_counts[dst] += 1
				}
			}
		}
		if t_cnt == 0 do continue

		s_vec := embedded[s * SEMANTIC_DIM:(s + 1) * SEMANTIC_DIM]
		got5, ok5 := a9_flat_topk(exact_rows, bridge, s_vec, u64(s), true, top5_ids[:], top5_rows[:], top5_sc[:])
		if !ok5 || got5 < 5 do continue

		best_t := -1
		best_sh := u16(1)
		s_doc := imp.builder.rows[s].doc_index
		s_hd := imp.builder.rows[s].heading_index
		for ti in 0..<t_cnt {
			cand := int(touched[ti])
			sh := shared_counts[cand]
			if sh < 2 do continue
			// Must be cross-doc or cross-heading AND no direct span-span edge.
			if imp.builder.rows[cand].doc_index == s_doc && imp.builder.rows[cand].heading_index == s_hd do continue
			if a9_h0_has_direct_span_edge(csr, u32(s), u32(cand)) do continue
			in_top5 := false
			for k in 0..<5 do if top5_rows[k] == cand { in_top5 = true; break }
			if in_top5 do continue
			if sh > best_sh || (sh == best_sh && (best_t < 0 || cand < best_t)) {
				best_sh = sh
				best_t = cand
			}
		}
		if best_t < 0 do continue
		seed_rows[pair_cnt] = s
		target_rows[pair_cnt] = best_t
		sum_shared += f64(best_sh)
		// Measure exact dense cosine between seed s and target best_t for honest reporting.
		s_off := int(bridge.row_ids[s]) * SEMANTIC_DIM
		t_off := int(bridge.row_ids[best_t]) * SEMANTIC_DIM
		cd := 0.0
		for d in 0..<SEMANTIC_DIM do cd += f64(exact_rows[s_off + d]) * f64(exact_rows[t_off + d])
		sum_cos += cd
		pair_cnt += 1
	}

	out.pair_count = u32(pair_cnt)
	if pair_cnt == 0 do return true
	out.mean_shared_lenses = sum_shared / f64(pair_cnt)
	out.mean_target_dense_cos = sum_cos / f64(pair_cnt)
	out.arm_a_dense_only.pair_count = u32(pair_cnt)
	out.arm_b_passive_69k.pair_count = u32(pair_cnt)
	out.arm_c_optical_graph.pair_count = u32(pair_cnt)
	out.arm_c_optical_rdr.pair_count = u32(pair_cnt)

	// Predeclared grid_2_moderate (zero tuning on masked-edge pairs!).
	cfg_mod := Optical_Fusion_Config{
		name            = "grid_2_moderate",
		alpha_flux      = 0.14,
		alpha_well      = 0.07,
		alpha_recip     = 0.06,
		theta_floor     = OPT_FLUX_DEFAULT_THETA_FLOOR,
		theta_vac       = theta_vac,
		lambda_hat_plus = 0.0,
		temperature     = RDR_TEMPERATURE,
	}

	cand_ids: [RDR_MAX_CANDIDATES]u64
	cand_rows: [RDR_MAX_CANDIDATES]int
	rdr_order := make([]int, RDR_MAX_CANDIDATES, allocator)
	defer delete(rdr_order, allocator)

	for pi in 0..<pair_cnt {
		s := seed_rows[pi]
		tgt := u64(target_rows[pi])
		s_vec := embedded[s * SEMANTIC_DIM:(s + 1) * SEMANTIC_DIM]

		// Arm A: Dense-only top-10 (excluding seed s itself).
		_, _ = a9_flat_topk(exact_rows, bridge, s_vec, u64(s), true, top10_ids[:], top10_rows[:], top10_sc[:])
		got16, _ := a9_flat_topk(exact_rows, bridge, s_vec, u64(s), true, top16_ids[:], top16_rows[:], top16_sc[:])
		for k in 0..<10 {
			if top10_ids[k] == tgt {
				if k < 5 do out.arm_a_dense_only.recall_at5 += 1
				out.arm_a_dense_only.recall_at10 += 1
				out.arm_a_dense_only.mrr_at10 += 1.0 / f64(k + 1)
				out.arm_a_dense_only.gold_in_union += 1
				break
			}
		}

		// Arm B: Passive 69k active_lawvere_search_topk (excluding seed s from ranked output).
		ar_pass := active_lawvere_search_topk(bridge, csr, ov_pass, u32(s), s_vec, .Forward, 1, q_ws, wc_pass)
		rank_p := 0
		for k in 0..<ar_pass.count {
			if ar_pass.ids[k] == u64(s) do continue
			rank_p += 1
			if ar_pass.ids[k] == tgt {
				if rank_p <= 5 do out.arm_b_passive_69k.recall_at5 += 1
				if rank_p <= 10 {
					out.arm_b_passive_69k.recall_at10 += 1
					out.arm_b_passive_69k.mrr_at10 += 1.0 / f64(rank_p)
					out.arm_b_passive_69k.gold_in_union += 1
				}
				break
			}
		}

		// Arm C: Optical active graph top-10 + Optical Flux Vacuum RDR (excluding seed s!).
		ar_opt := active_lawvere_search_topk(bridge, csr, ov_opt, u32(s), s_vec, .Forward, 1, q_ws, wc_opt)
		rank_o := 0
		for k in 0..<ar_opt.count {
			if ar_opt.ids[k] == u64(s) do continue
			rank_o += 1
			if ar_opt.ids[k] == tgt {
				if rank_o <= 5 do out.arm_c_optical_graph.recall_at5 += 1
				if rank_o <= 10 {
					out.arm_c_optical_graph.recall_at10 += 1
					out.arm_c_optical_graph.mrr_at10 += 1.0 / f64(rank_o)
					out.arm_c_optical_graph.gold_in_union += 1
				}
				break
			}
		}

		// Build union = Dense top-10 + Optical graph top-10 (excluding seed s).
		c_cnt := 0
		for k in 0..<10 do a9_add_cand(&cand_ids, &cand_rows, &c_cnt, top10_ids[k], top10_rows[k])
		for k in 0..<ar_opt.count {
			id := ar_opt.ids[k]
			if id == u64(s) do continue
			a9_add_cand(&cand_ids, &cand_rows, &c_cnt, id, int(id))
		}
		in_union := false
		for c in 0..<c_cnt do if cand_ids[c] == tgt { in_union = true; break }
		if in_union do out.arm_c_optical_rdr.gold_in_union += 1

		for c in 0..<c_cnt {
			sr := cand_rows[c]
			ro := int(bridge.row_ids[sr]) * SEMANTIC_DIM
			for d in 0..<SEMANTIC_DIM do rdr_vecs[c * SEMANTIC_DIM + d] = f64(exact_rows[ro + d])
			ir := active_bidirectional_interference(csr, ov_opt, u32(s), u32(sr), .Forward, 1, bidi_ws, 2000, 2000.0, 4096)
			rdr_phi[c] = (ir.phi_plus.hi + ir.phi_plus.lo) if ir.reachable else 0.0
			rdr_wa[c], rdr_rb[c] = a9_compute_well_and_recip(bridge, csr, ov_opt, opt_field, top16_rows[:got16], top10_rows[:min(3, got16)], sr, well_member)
			b_ok := ir.reachable && active_build_bridge_vector(bridge, csr, bidi_ws, ir.best_cost, 2000, 2000.0, exact_rows, rdr_bridges[c * SEMANTIC_DIM:(c + 1) * SEMANTIC_DIM])
			if b_ok {
				rdr_coh[c] = true
			} else {
				copy(rdr_bridges[c * SEMANTIC_DIM:(c + 1) * SEMANTIC_DIM], rdr_vecs[c * SEMANTIC_DIM:(c + 1) * SEMANTIC_DIM])
				rdr_coh[c] = false
			}
		}
		copy(rdr_q, q_ws.query_unit[:])
		_, _, rst := optical_fused_rdr_scores(rdr_q, cand_ids[:c_cnt], rdr_vecs[:c_cnt * SEMANTIC_DIM], rdr_bridges[:c_cnt * SEMANTIC_DIM], rdr_coh[:c_cnt], rdr_phi[:c_cnt], rdr_wa[:c_cnt], rdr_rb[:c_cnt], SEMANTIC_DIM, cfg_mod, opt_rdr_ws)
		if rst != .Ok do return false
		a9_sort_desc(rdr_order, opt_rdr_ws.rdr.union_scores[:c_cnt], cand_ids[:c_cnt], c_cnt)
		for k in 0..<min(c_cnt, 10) {
			if cand_ids[rdr_order[k]] == tgt {
				if k < 5 do out.arm_c_optical_rdr.recall_at5 += 1
				out.arm_c_optical_rdr.recall_at10 += 1
				out.arm_c_optical_rdr.mrr_at10 += 1.0 / f64(k + 1)
				break
			}
		}
	}
	inv_p := 1.0 / f64(pair_cnt)
	out.arm_a_dense_only.mrr_at10 *= inv_p
	out.arm_b_passive_69k.mrr_at10 *= inv_p
	out.arm_c_optical_graph.mrr_at10 *= inv_p
	out.arm_c_optical_rdr.mrr_at10 *= inv_p
	return true
}

// Cached per-query H0-SCALE inputs so all 4 grid rows evaluate on exact identical candidates!
@(private="file")
A9_Cached_Query :: struct {
	is_abst:      bool,
	q_unit:       [SEMANTIC_DIM]f64,
	top1_cos:     f64,
	dense_ids:    [10]u64,
	active_ids:   [LAWVERE_TOP_K]u64,
	active_cnt:   int,
	exact_ok:     bool,
	cand_ids:     [RDR_MAX_CANDIDATES]u64,
	cand_cnt:     int,
	cand_vecs:    []f64,
	bridge_vecs:  []f64,
	coherent:     []bool,
	phi_plus:     []f64,
	well_aff:     []f64,
	recip_bonus:  []f64,
	gold_ids:     [dynamic]u64,
}

a009_run_hillclimb :: proc(output_dir: string, out: ^A009_Hill_Receipt, allocator := context.allocator) {
	out^ = {}
	t_all := time.tick_now()
	t_prep := time.tick_now()

	imp := new(A008_Import, allocator)
	if imp == nil { out.failure_stage = 1; return }
	defer { a008_import_destroy(imp); free(imp, allocator) }
	if !a008_import_stream(imp, a008_import_options_h0(output_dir), allocator) { out.failure_stage = 2; return }
	out.spans = u32(A006_H0_SPANS)
	out.graph_nodes = u32(len(imp.index.nodes))
	out.entity_nodes = imp.index.entity_nodes
	out.raw_graptor_edges = u32(len(imp.index.edges))
	out.judged_queries = imp.stats.judged_queries
	out.abstention_probes = imp.stats.abstention_probes

	embed_pfx := new(A008_Embedder, allocator)
	if embed_pfx == nil { out.failure_stage = 3; return }
	defer { a008_embedder_destroy(embed_pfx); free(embed_pfx, allocator) }
	if !a008_embedder_init(embed_pfx, A006_BIONIC_CRYSTAL, .Cuda_Then_Cpu, A006_H0_SPANS + A006_H0_QUERIES + 1, allocator) {
		out.failure_stage = 4; return
	}
	out.device = embed_pfx.device
	if _, _, ok1 := a008_embed_import(embed_pfx, imp, .Jina_V5); !ok1 { out.failure_stage = 5; return }

	// Frozen Jina-v5-Nano reference check (read-only).
	frozen_sp := a008_read_f32_file(A006_H0_VECTORS_JINA, A006_H0_SPANS * SEMANTIC_DIM, allocator)
	frozen_q := a008_read_f32_file(A006_H0_QUERIES_JINA, A006_H0_QUERIES * SEMANTIC_DIM, allocator)
	defer { delete(frozen_sp, allocator); delete(frozen_q, allocator) }
	if frozen_sp == nil || frozen_q == nil { out.failure_stage = 6; return }
	frozen_sp_norm := a008_normalized_matrix(frozen_sp, A006_H0_SPANS, allocator)
	defer delete(frozen_sp_norm, allocator)
	fq_norm := make([]f64, SEMANTIC_DIM, allocator)
	defer delete(fq_norm, allocator)

	ids := make([]u64, A006_H0_SPANS, allocator)
	groups := make([]u32, A006_H0_SPANS, allocator)
	defer { delete(ids, allocator); delete(groups, allocator) }
	for r in 0..<A006_H0_SPANS {
		ids[r] = u64(imp.index.nodes[r].id)
		groups[r] = u32(r)
	}
	bridge := new(Semantic_Cow_Bridge, allocator)
	defer { semantic_cow_bridge_destroy(bridge); free(bridge, allocator) }
	if semantic_cow_bridge_build(bridge, embed_pfx.vectors[:A006_H0_SPANS * SEMANTIC_DIM], ids, groups, 32, allocator) != .Ok {
		out.failure_stage = 7; return
	}

	dir_edges := make([dynamic]Lawvere_Edge, 0, len(imp.index.edges) * 2, allocator)
	defer delete(dir_edges)
	for edge in imp.index.edges {
		if edge.src == edge.dst do continue
		append(&dir_edges, Lawvere_Edge{from = edge.src, to = edge.dst, forward_cost = 1, undo_cost = 1, valid_from_tick = 0, next_change_tick = max(u64), transition_class = u32(edge.kind), active = true})
		if edge.kind == .Entity_Mention {
			append(&dir_edges, Lawvere_Edge{from = edge.dst, to = edge.src, forward_cost = 1, undo_cost = 1, valid_from_tick = 0, next_change_tick = max(u64), transition_class = u32(edge.kind), active = true})
		}
	}
	out.csr_directed_edges = u32(len(dir_edges))
	node_labels := make([]string, len(imp.index.nodes), allocator)
	defer delete(node_labels, allocator)
	for n, i in imp.index.nodes do node_labels[i] = n.entity_label

	csr, ok_csr := active_csr_build(u32(len(imp.index.nodes)), dir_edges[:], BASE_EDGE_SCALE, allocator)
	if !ok_csr { out.failure_stage = 8; return }
	defer active_csr_destroy(&csr)

	ov_pass := new(Active_Metric_Overlay, allocator)
	ov_opt := new(Active_Metric_Overlay, allocator)
	defer { overlay_destroy(ov_pass); free(ov_pass, allocator); overlay_destroy(ov_opt); free(ov_opt, allocator) }
	pass_field: Optical_Field_Result
	opt_field: Optical_Field_Result
	defer { optical_field_destroy(&pass_field); optical_field_destroy(&opt_field) }
	if !compute_optical_field(bridge, csr.vertex_count, csr.edges, node_labels, .Flat_Passive, ov_pass, &pass_field, OPTICAL_DEFAULT_W, OPTICAL_DEFAULT_DELTA_MAX, allocator) ||
	   !compute_optical_field(bridge, csr.vertex_count, csr.edges, node_labels, .Optical_Active, ov_opt, &opt_field, OPTICAL_DEFAULT_W, OPTICAL_DEFAULT_DELTA_MAX, allocator) {
		out.failure_stage = 9; return
	}
	out.promoted_well_count = u32(ov_opt.well_count)

	q_ws := new(Active_Query_Workspace, allocator)
	wf_ws := new(Wavefront_Workspace, allocator)
	bidi_ws := new(Bidirectional_Workspace, allocator)
	opt_rdr_ws := new(Optical_RDR_Workspace, allocator)
	wc_pass := new(Wavefront_Cache, allocator)
	wc_opt := new(Wavefront_Cache, allocator)
	defer {
		active_query_ws_destroy(q_ws); free(q_ws, allocator)
		wavefront_ws_destroy(wf_ws); free(wf_ws, allocator)
		bidi_ws_destroy(bidi_ws); free(bidi_ws, allocator)
		free(opt_rdr_ws, allocator)
		wavefront_cache_destroy(wc_pass); free(wc_pass, allocator)
		wavefront_cache_destroy(wc_opt); free(wc_opt, allocator)
	}
	if !active_query_ws_init(q_ws, csr.vertex_count, len(dir_edges), allocator) ||
	   !wavefront_ws_init(wf_ws, csr.vertex_count, len(dir_edges), 0, allocator) ||
	   !bidi_ws_init(bidi_ws, csr.vertex_count, len(dir_edges), allocator) ||
	   !wavefront_cache_build(wc_pass, &csr, ov_pass, ov_pass.well_nodes[:ov_pass.well_count], nil, 0, 1, wf_ws, allocator) ||
	   !wavefront_cache_build(wc_opt, &csr, ov_opt, ov_opt.well_nodes[:ov_opt.well_count], nil, 0, 1, wf_ws, allocator) {
		out.failure_stage = 10; return
	}

	well_member := make([]u32, A006_H0_SPANS, allocator)
	defer delete(well_member, allocator)
	a9_build_well_membership(bridge, &csr, ov_opt, well_member)

	handle, acq := bq.cow_acquire(bridge.directory, 0)
	if !acq || handle.root == nil { out.failure_stage = 11; return }
	defer bq.cow_release(bridge.directory, handle)
	exact_rows := handle.root.view.exact_rows
	vn := int(csr.vertex_count)

	// Precompute per-query candidates, interference Phi+, real bridge_vectors, well_affinity & recip_bonus ONCE.
	nq_total := len(imp.queries)
	cached := make([]A9_Cached_Query, nq_total, allocator)
	defer {
		for &cq in cached {
			delete(cq.cand_vecs, allocator)
			delete(cq.bridge_vecs, allocator)
			delete(cq.coherent, allocator)
			delete(cq.phi_plus, allocator)
			delete(cq.well_aff, allocator)
			delete(cq.recip_bonus, allocator)
			delete(cq.gold_ids)
		}
		delete(cached, allocator)
	}

	judged_top1_cos := make([dynamic]f64, 0, nq_total, allocator)
	defer delete(judged_top1_cos)
	top10_ids: [10]u64; top10_rows: [10]int; top10_sc: [10]f64
	top16_ids: [16]u64; top16_rows: [16]int; top16_sc: [16]f64
	dense_hits_total := u32(0)

	for query, qi in imp.queries {
		qvec := embed_pfx.vectors[(A006_H0_SPANS + qi) * SEMANTIC_DIM:(A006_H0_SPANS + qi + 1) * SEMANTIC_DIM]
		got10, ok10 := a9_flat_topk(exact_rows, bridge, qvec, 0, false, top10_ids[:], top10_rows[:], top10_sc[:])
		got16, ok16 := a9_flat_topk(exact_rows, bridge, qvec, 0, false, top16_ids[:], top16_rows[:], top16_sc[:])
		if !ok10 || !ok16 || got10 < 10 { out.failure_stage = 12; return }

		query_node := u32(top10_rows[0])
		ares := active_lawvere_search_topk(bridge, &csr, ov_opt, query_node, qvec, .Forward, 1, q_ws, wc_opt)
		if ares.status != .Ok || !ares.certified { out.failure_stage = 13; return }
		bf_ids: [LAWVERE_TOP_K]u64
		a008_ab_bruteforce_active_top10(bridge, exact_rows, ov_opt, q_ws.dist[:vn], wc_opt.dist_from_well, vn, q_ws.query_unit[:], &bf_ids)
		ex_ok := true
		for k in 0..<min(ares.count, LAWVERE_TOP_K) do if ares.ids[k] != bf_ids[k] do ex_ok = false

		cq := &cached[qi]
		cq.is_abst = query.is_abstention_probe
		cq.q_unit = q_ws.query_unit
		cq.top1_cos = top10_sc[0]
		cq.dense_ids = top10_ids
		cq.active_ids = ares.ids
		cq.active_cnt = ares.count
		cq.exact_ok = ex_ok

		cand_rows: [RDR_MAX_CANDIDATES]int
		c_cnt := 0
		for k in 0..<10 do a9_add_cand(&cq.cand_ids, &cand_rows, &c_cnt, top10_ids[k], top10_rows[k])
		for k in 0..<ares.count do a9_add_cand(&cq.cand_ids, &cand_rows, &c_cnt, ares.ids[k], int(ares.ids[k]))
		cq.cand_cnt = c_cnt

		cq.cand_vecs = make([]f64, c_cnt * SEMANTIC_DIM, allocator)
		cq.bridge_vecs = make([]f64, c_cnt * SEMANTIC_DIM, allocator)
		cq.coherent = make([]bool, c_cnt, allocator)
		cq.phi_plus = make([]f64, c_cnt, allocator)
		cq.well_aff = make([]f64, c_cnt, allocator)
		cq.recip_bonus = make([]f64, c_cnt, allocator)
		cq.gold_ids = make([dynamic]u64, 0, len(query.relevant_span_ids), allocator)

		for c in 0..<c_cnt {
			sr := cand_rows[c]
			ro := int(bridge.row_ids[sr]) * SEMANTIC_DIM
			for d in 0..<SEMANTIC_DIM do cq.cand_vecs[c * SEMANTIC_DIM + d] = f64(exact_rows[ro + d])
			ir := active_bidirectional_interference(&csr, ov_opt, query_node, u32(sr), .Forward, 1, bidi_ws, 2000, 2000.0, 4096)
			cq.phi_plus[c] = (ir.phi_plus.hi + ir.phi_plus.lo) if ir.reachable else 0.0
			cq.well_aff[c], cq.recip_bonus[c] = a9_compute_well_and_recip(bridge, &csr, ov_opt, &opt_field, top16_rows[:got16], top10_rows[:3], sr, well_member)
			b_ok := ir.reachable && active_build_bridge_vector(bridge, &csr, bidi_ws, ir.best_cost, 2000, 2000.0, exact_rows, cq.bridge_vecs[c * SEMANTIC_DIM:(c + 1) * SEMANTIC_DIM])
			if b_ok {
				cq.coherent[c] = true
			} else {
				copy(cq.bridge_vecs[c * SEMANTIC_DIM:(c + 1) * SEMANTIC_DIM], cq.cand_vecs[c * SEMANTIC_DIM:(c + 1) * SEMANTIC_DIM])
				cq.coherent[c] = false
			}
		}

		if !cq.is_abst {
			append(&judged_top1_cos, cq.top1_cos)
			a008_normalize_row(frozen_q[qi * SEMANTIC_DIM:(qi + 1) * SEMANTIC_DIM], fq_norm)
			ft_rows: [10]int
			a008_flat_top10(frozen_sp_norm, A006_H0_SPANS, fq_norm, &ft_rows)
			for gold in query.relevant_span_ids {
				out.frozen_jina_total += 1
				grow, found := imp.builder.span_lookup[gold]
				if !found do continue
				gid := u64(imp.index.nodes[grow].id)
				append(&cq.gold_ids, gid)
				for r in 0..<10 do if top10_ids[r] == gid { dense_hits_total += 1; break }
				for r in 0..<10 do if ft_rows[r] == int(grow) { out.frozen_jina_hits_at10 += 1; break }
			}
		}
	}
	out.dense_hits_at10 = dense_hits_total
	out.seconds_h0_prep = time.duration_seconds(time.tick_since(t_prep))

	// Honest LOO theta_vac calibration strictly from judged queries (zero peeking at target or abstention probes!).
	nj := len(judged_top1_cos)
	if nj < 4 { out.failure_stage = 14; return }
	q_scratch := make([]f64, nj, allocator)
	loo_buf := make([]f64, nj, allocator)
	defer { delete(q_scratch, allocator); delete(loo_buf, allocator) }
	q10_all, ok_qall := opt_flux_lower_quantile(judged_top1_cos[:], OPT_FLUX_LOO_ALPHA, q_scratch)
	if !ok_qall { out.failure_stage = 15; return }
	theta_vac_all := clamp(q10_all - OPT_FLUX_VAC_MARGIN, 0.15, 0.90)

	// Per-query LOO theta_vac (for judged query idx j, strictly from the other nj-1 judged queries!).
	theta_vac_of_q := make([]f64, nq_total, allocator)
	defer delete(theta_vac_of_q, allocator)
	j_idx := 0
	loo_ok := true
	for qi in 0..<nq_total {
		if cached[qi].is_abst {
			theta_vac_of_q[qi] = theta_vac_all
			continue
		}
		m := 0
		for k in 0..<nj {
			if k == j_idx do continue
			loo_buf[m] = judged_top1_cos[k]
			m += 1
		}
		qv, okq := opt_flux_lower_quantile(loo_buf[:m], OPT_FLUX_LOO_ALPHA, q_scratch)
		if !okq { loo_ok = false; break }
		theta_vac_of_q[qi] = clamp(qv - OPT_FLUX_VAC_MARGIN, 0.15, 0.90)
		j_idx += 1
	}
	if !loo_ok { out.failure_stage = 16; return }

	// Evaluate all 4 predeclared parameter grid points side-by-side!
	t_grid := time.tick_now()
	grid_cfgs := a9_predeclared_grid()
	rdr_order := make([]int, RDR_MAX_CANDIDATES, allocator)
	q_max_sup := make([]f64, nq_total, allocator)
	q_p_vac := make([]f64, nq_total, allocator)
	j_max_sup := make([]f64, nj, allocator)
	defer { delete(rdr_order, allocator); delete(q_max_sup, allocator); delete(q_p_vac, allocator); delete(j_max_sup, allocator) }

	for gi in 0..<4 {
		cfg := grid_cfgs[gi]
		gm := &out.grid[gi]
		gm^ = A009_Grid_Row_Metrics{
			name                = cfg.name,
			alpha_flux          = cfg.alpha_flux,
			alpha_well          = cfg.alpha_well,
			alpha_recip         = cfg.alpha_recip,
			theta_floor         = cfg.theta_floor,
			theta_vac_all24     = theta_vac_all,
			loo_zero_peeking_ok = true,
		}

		// Pass 1: run Vacuum-Optical RDR for each query with its LOO theta_vac (or all-24 for abst probes).
		// Note: ranking & p_vac do NOT depend on lambda_hat_plus!
		jc := 0
		for qi in 0..<nq_total {
			cq := &cached[qi]
			cfg_q := cfg
			cfg_q.theta_vac = theta_vac_of_q[qi]
			cfg_q.lambda_hat_plus = 0.0
			_, _, rst := optical_fused_rdr_scores(
				cq.q_unit[:], cq.cand_ids[:cq.cand_cnt], cq.cand_vecs, cq.bridge_vecs,
				cq.coherent, cq.phi_plus, cq.well_aff, cq.recip_bonus, SEMANTIC_DIM, cfg_q, opt_rdr_ws,
			)
			if rst != .Ok { out.failure_stage = 17; return }
			q_max_sup[qi] = opt_rdr_ws.max_support
			q_p_vac[qi] = opt_rdr_ws.p_vac
			if !cq.is_abst {
				j_max_sup[jc] = opt_rdr_ws.max_support
				jc += 1
			}
		}

		// Calibrate lambda_hat_plus_all24 strictly from judged queries (zero peeking at abst probes!).
		lam_all, ok_la := opt_flux_lower_quantile(j_max_sup[:nj], OPT_FLUX_LOO_ALPHA, q_scratch)
		if !ok_la { out.failure_stage = 18; return }
		gm.lambda_hat_plus_all24 = lam_all

		// Pass 2: compute exact ranking, rescue/displacement, MRR@10, nDCG@10, and LOO abstention metrics.
		jc = 0
		sum_mrr, sum_ndcg := 0.0, 0.0
		sum_abst_pv, sum_j_pv := 0.0, 0.0
		for qi in 0..<nq_total {
			cq := &cached[qi]
			lam_q := lam_all
			if !cq.is_abst {
				m := 0
				for k in 0..<nj {
					if k == jc do continue
					loo_buf[m] = j_max_sup[k]
					m += 1
				}
				lq, okl := opt_flux_lower_quantile(loo_buf[:m], OPT_FLUX_LOO_ALPHA, q_scratch)
				if !okl { out.failure_stage = 19; return }
				lam_q = lq
				jc += 1
			}
			cfg_q := cfg
			cfg_q.theta_vac = theta_vac_of_q[qi]
			cfg_q.lambda_hat_plus = lam_q
			_, _, rst := optical_fused_rdr_scores(
				cq.q_unit[:], cq.cand_ids[:cq.cand_cnt], cq.cand_vecs, cq.bridge_vecs,
				cq.coherent, cq.phi_plus, cq.well_aff, cq.recip_bonus, SEMANTIC_DIM, cfg_q, opt_rdr_ws,
			)
			if rst != .Ok { out.failure_stage = 20; return }
			gm.queries_ok += 1
			if !cq.exact_ok do gm.exactness_mismatches += 1
			a9_sort_desc(rdr_order, opt_rdr_ws.rdr.union_scores[:cq.cand_cnt], cq.cand_ids[:cq.cand_cnt], cq.cand_cnt)

			if cq.is_abst {
				gm.abst_probes += 1
				sum_abst_pv += opt_rdr_ws.p_vac
				if opt_rdr_ws.max_support > gm.abst_max_support do gm.abst_max_support = opt_rdr_ws.max_support
				if opt_rdr_ws.query_abstained do gm.abst_unknown_count += 1
				continue
			}

			sum_j_pv += opt_rdr_ws.p_vac
			if opt_rdr_ws.query_abstained do gm.judged_false_abstentions += 1

			first_rr := 0.0
			dcg := 0.0
			for gid in cq.gold_ids {
				gm.judged_total += 1
				in_dense := false
				in_union := false
				in_rdr := false
				for k in 0..<10 do if cq.dense_ids[k] == gid { in_dense = true; break }
				for k in 0..<min(cq.active_cnt, 10) do if cq.active_ids[k] == gid { gm.active_graph_hits_at10 += 1; break }
				for c in 0..<cq.cand_cnt do if cq.cand_ids[c] == gid { in_union = true; break }
				for k in 0..<min(cq.cand_cnt, 10) {
					if cq.cand_ids[rdr_order[k]] == gid {
						in_rdr = true
						rr := 1.0 / f64(k + 1)
						if rr > first_rr do first_rr = rr
						dcg += 1.0 / math.log2(f64(k + 2))
						break
					}
				}
				if in_dense do gm.dense_hits_at10 += 1
				if in_union do gm.gold_in_union += 1
				if in_rdr {
					gm.matched_rdr_hits_at10 += 1
					if !opt_rdr_ws.query_abstained do gm.full_pipeline_rdr_hits_at10 += 1
				}
				if !in_dense && in_union && in_rdr do gm.rescued_into_top10 += 1
				if in_dense && !in_rdr do gm.displaced_from_top10 += 1
			}
			idcg := 0.0
			rel_k := min(len(cq.gold_ids), 10)
			for k in 0..<rel_k do idcg += 1.0 / math.log2(f64(k + 2))
			sum_mrr += first_rr
			if idcg > 0.0 do sum_ndcg += dcg / idcg
		}
		gm.mrr_at10 = sum_mrr / f64(nj)
		gm.ndcg_at10 = sum_ndcg / f64(nj)
		gm.judged_mean_p_vac = sum_j_pv / f64(nj)
		if gm.abst_probes > 0 do gm.abst_mean_p_vac = sum_abst_pv / f64(gm.abst_probes)
	}
	out.seconds_grid = time.duration_seconds(time.tick_since(t_grid))

	// Real H0-SCALE 32-pair masked-edge 2-hop lens benchmark (zero tuning!).
	t_mask := time.tick_now()
	rdr_vecs := make([]f64, RDR_MAX_CANDIDATES * SEMANTIC_DIM, allocator)
	rdr_bridges := make([]f64, RDR_MAX_CANDIDATES * SEMANTIC_DIM, allocator)
	rdr_coh := make([]bool, RDR_MAX_CANDIDATES, allocator)
	rdr_phi := make([]f64, RDR_MAX_CANDIDATES, allocator)
	rdr_wa := make([]f64, RDR_MAX_CANDIDATES, allocator)
	rdr_rb := make([]f64, RDR_MAX_CANDIDATES, allocator)
	rdr_q := make([]f64, SEMANTIC_DIM, allocator)
	defer {
		delete(rdr_vecs, allocator); delete(rdr_bridges, allocator); delete(rdr_coh, allocator)
		delete(rdr_phi, allocator); delete(rdr_wa, allocator); delete(rdr_rb, allocator); delete(rdr_q, allocator)
	}
	if !a9_eval_masked_edge_benchmark(
		imp, bridge, &csr, ov_pass, ov_opt, &opt_field, wc_pass, wc_opt, well_member,
		exact_rows, embed_pfx.vectors[:], theta_vac_all, q_ws, bidi_ws, opt_rdr_ws,
		rdr_vecs, rdr_bridges, rdr_coh, rdr_phi, rdr_wa, rdr_rb, rdr_q, &out.masked_edge, allocator,
	) {
		out.failure_stage = 21; return
	}
	out.seconds_masked_edge = time.duration_seconds(time.tick_since(t_mask))

	// 200-query online streaming active plasticity crucible.
	t_pl := time.tick_now()
	if !a009_run_streaming_plasticity_crucible(&out.plasticity, allocator) {
		out.failure_stage = 22; return
	}
	out.seconds_plasticity = time.duration_seconds(time.tick_since(t_pl))

	out.seconds_total = time.duration_seconds(time.tick_since(t_all))
	out.status = true
}

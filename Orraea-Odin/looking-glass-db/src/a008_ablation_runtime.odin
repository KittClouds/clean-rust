package looking_glass_db

import "core:math"
import "core:mem"
import "core:strings"
import "core:time"
import bq "../../bionic-quant/src"

// ============================================================================
// Path A · 5-Arm Real H0-SCALE Ablation Runtime (looking-glass-db-a008)
// Strictly H0-SCALE only (5,040 spans, 24 judged DEV + 4 abstention probes).
// Zero H1, zero eval_final_reserved, zero quarantined docs/ novels.
// Exact Jina-v5-Nano prefixes verified from phoenix-embed/src/config.rs:5-6.
// ============================================================================

A008_JINA_QUERY_PREFIX    :: "Query: "
A008_JINA_DOCUMENT_PREFIX :: "Document: "

A008_Hub_Report :: struct {
	vertex_id:    u32,
	label:        string,
	degree:       u32,
	r_bar_mu:     f64,
	delta_deg:    u64,
	delta_optics: u64,
	well_rate:    f64,
	well_score:   f64,
}

A008_Arm_Metrics :: struct {
	name:                        string,
	queries_ok:                  u32,
	judged_total:                u32,
	dense_hits_at10:             u32,
	active_graph_hits_at10:      u32,
	matched_root_hits_at10:      u32,
	matched_rdr_hits_at10:       u32,
	full_pipeline_rdr_hits_at10: u32,
	gold_in_union:               u32,
	exactness_mismatches:        u32,
	mean_items_considered:       f64,
	mean_groups_skipped:         f64,
	mean_bridge_count:           f64,
	mean_hub_degree_traversed:   f64,
	abstention_probes:           u32,
	abstention_max_support:      f64,
	abstention_unknown_count:    u32,
	seconds:                     f64,
}

A008_Ablation_Receipt :: struct {
	status:                 bool,
	failure_stage:          u32,
	device:                 string,
	spans:                  u32,
	graph_nodes:            u32,
	entity_nodes:           u32,
	raw_graptor_edges:      u32,
	csr_directed_edges:     u32,
	judged_queries:         u32,
	abstention_probes:      u32,
	frozen_jina_hits_at10:  u32,
	frozen_jina_total:      u32,
	arm0_raw_unprefixed:    A008_Arm_Metrics,
	arm1_clean_prefix_ctrl: A008_Arm_Metrics,
	arm2_passive_69k:       A008_Arm_Metrics,
	arm3a_degree_idf:       A008_Arm_Metrics,
	arm3b_optical_active:   A008_Arm_Metrics,
	top_optical_walls:      [10]A008_Hub_Report,
	top_wall_count:         u32,
	top_optical_wells:      [ACTIVE_MAX_WELLS]A008_Hub_Report,
	top_well_count:         u32,
	seconds_total:          f64,
	allocator:              mem.Allocator,
}

a008_ablation_receipt_destroy :: proc(r: ^A008_Ablation_Receipt) {
	if r == nil do return
	for i in 0..<int(r.top_wall_count) do delete(r.top_optical_walls[i].label, r.allocator)
	for i in 0..<int(r.top_well_count) do delete(r.top_optical_wells[i].label, r.allocator)
	r^ = {}
}

@(private="file")
a008_ab_flat_top10 :: proc(
	exact_rows: []f32,
	bridge:     ^Semantic_Cow_Bridge,
	query:      []f32,
	top_ids:    ^[10]u64,
	top_rows:   ^[10]int,
	top_scores: ^[10]f64,
) -> bool {
	qn := 0.0
	for d in 0..<SEMANTIC_DIM do qn += f64(query[d]) * f64(query[d])
	if qn <= 1.0e-24 do return false
	qinv := 1.0 / math.sqrt(qn)
	for i in 0..<10 { top_scores[i] = -math.inf_f64(1); top_ids[i] = 0; top_rows[i] = -1 }
	for r in 0..<int(bridge.row_count) {
		ro := int(bridge.row_ids[r]) * SEMANTIC_DIM
		s := 0.0
		for d in 0..<SEMANTIC_DIM do s += f64(query[d]) * qinv * f64(exact_rows[ro + d])
		id := bridge.entity_ids[r]
		if s < top_scores[9] || (s == top_scores[9] && id >= top_ids[9]) do continue
		pos := 9
		for pos > 0 && (s > top_scores[pos - 1] || (s == top_scores[pos - 1] && id < top_ids[pos - 1])) {
			top_scores[pos] = top_scores[pos - 1]
			top_ids[pos] = top_ids[pos - 1]
			top_rows[pos] = top_rows[pos - 1]
			pos -= 1
		}
		top_scores[pos] = s; top_ids[pos] = id; top_rows[pos] = r
	}
	return true
}

@(private="file")
a008_ab_add_cand :: proc(ids: ^[RDR_MAX_CANDIDATES]u64, rows: ^[RDR_MAX_CANDIDATES]int, cnt: ^int, id: u64, row: int) {
	for i in 0..<cnt^ do if ids[i] == id do return
	if cnt^ >= RDR_MAX_CANDIDATES do return
	ids[cnt^] = id
	rows[cnt^] = row
	cnt^ += 1
}

@(private)
a008_ab_bruteforce_active_top10 :: proc(
	bridge:     ^Semantic_Cow_Bridge,
	exact_rows: []f32,
	ov:         ^Active_Metric_Overlay,
	q_dist:     []u64,
	well_dists: []u64,
	vn:         int,
	q_unit:     []f64,
	out_ids:    ^[LAWVERE_TOP_K]u64,
) {
	nw := ov.well_count
	q_to_wells: [ACTIVE_MAX_WELLS]u64
	for w in 0..<nw do q_to_wells[w] = q_dist[int(ov.well_nodes[w])]
	dists: [LAWVERE_TOP_K]f64
	cnt := 0
	for row in 0..<int(bridge.row_count) {
		node := int(bridge.structural_group[row])
		if node >= vn || q_dist[node] == LAWVERE_INFINITY do continue
		ro := int(bridge.row_ids[row]) * SEMANTIC_DIM
		dot := 0.0
		for d in 0..<SEMANTIC_DIM do dot += q_unit[d] * f64(exact_rows[ro + d])
		theta := math.acos(clamp(dot, -1.0, 1.0))
		best, _ := active_well_geodesic(f64(q_dist[node]), ov.W, ov.W, theta)
		for w in 0..<nw {
			if q_to_wells[w] == LAWVERE_INFINITY do continue
			wd := well_dists[w * vn + node]
			if wd == LAWVERE_INFINITY do continue
			ell := lpf_sat_add(q_to_wells[w], wd)
			if ell == LAWVERE_INFINITY do continue
			sc, _ := active_well_geodesic(f64(ell), ov.W, ov.well_rates[w], theta)
			if sc < best do best = sc
		}
		id := bridge.entity_ids[row]
		pos := cnt
		if pos == LAWVERE_TOP_K && !(best < dists[pos - 1] || (best == dists[pos - 1] && id < out_ids[pos - 1])) do continue
		if pos >= LAWVERE_TOP_K { pos = LAWVERE_TOP_K - 1 } else { cnt += 1 }
		for pos > 0 && (dists[pos - 1] > best || (dists[pos - 1] == best && out_ids[pos - 1] > id)) {
			if pos < LAWVERE_TOP_K { dists[pos] = dists[pos - 1]; out_ids[pos] = out_ids[pos - 1] }
			pos -= 1
		}
		dists[pos] = best; out_ids[pos] = id
	}
}

@(private="file")
a008_ab_eval_graph_arm :: proc(
	name:        string,
	mode:        Plasticity_Mode,
	imp:         ^A008_Import,
	bridge:      ^Semantic_Cow_Bridge,
	csr:         ^Active_Lawvere_CSR,
	embedded:    []f32,
	node_labels: []string,
	q_ws:        ^Active_Query_Workspace,
	wf_ws:       ^Wavefront_Workspace,
	bidi_ws:     ^Bidirectional_Workspace,
	rdr_ws:      ^RDR_Workspace,
	rdr_vecs:    []f64,
	rdr_bridges: []f64,
	rdr_coh:     []bool,
	rdr_q:       []f64,
	out_arm:     ^A008_Arm_Metrics,
	field_save:  ^Optical_Field_Result = nil,
	allocator := context.allocator,
) -> bool {
	t0 := time.tick_now()
	out_arm^ = A008_Arm_Metrics{name = name}
	ov := new(Active_Metric_Overlay, allocator)
	defer { overlay_destroy(ov); free(ov, allocator) }
	local_field: Optical_Field_Result
	f_ptr := field_save if field_save != nil else &local_field
	if !compute_optical_field(bridge, csr.vertex_count, csr.edges, node_labels, mode, ov, f_ptr, OPTICAL_DEFAULT_W, OPTICAL_DEFAULT_DELTA_MAX, allocator) {
		return false
	}
	defer if field_save == nil do optical_field_destroy(&local_field)

	// Cache well forward trees once for the arm (shared across all 28 queries).
	wc := new(Wavefront_Cache, allocator)
	defer { wavefront_cache_destroy(wc); free(wc, allocator) }
	if !wavefront_cache_build(wc, csr, ov, ov.well_nodes[:ov.well_count], nil, 0, 1, wf_ws, allocator) {
		return false
	}

	// Build exact f32 lookup access via CoW handle.
	handle, acq := bq.cow_acquire(bridge.directory, 0)
	if !acq || handle.root == nil do return false
	defer bq.cow_release(bridge.directory, handle)
	exact_rows := handle.root.view.exact_rows
	vn := int(csr.vertex_count)

	cand_ids: [RDR_MAX_CANDIDATES]u64
	cand_rows: [RDR_MAX_CANDIDATES]int
	root_order := make([]int, RDR_MAX_CANDIDATES, allocator)
	rdr_order := make([]int, RDR_MAX_CANDIDATES, allocator)
	defer { delete(root_order, allocator); delete(rdr_order, allocator) }

	sum_items, sum_groups, sum_bridges, sum_hub_deg := 0.0, 0.0, 0.0, 0.0
	hub_deg_samples := 0
	abst_max_sup := 0.0
	abst_unk := u32(0)

	for query, qi in imp.queries {
		qvec := embedded[(A006_H0_SPANS + qi) * SEMANTIC_DIM:(A006_H0_SPANS + qi + 1) * SEMANTIC_DIM]
		dense_ids: [10]u64
		dense_rows: [10]int
		dense_sc: [10]f64
		if !a008_ab_flat_top10(exact_rows, bridge, qvec, &dense_ids, &dense_rows, &dense_sc) do return false
		// Arm 1+ control fix: query_node = top-1 semantic span row (not hash of query id!).
		query_node := u32(dense_rows[0])

		ares := active_lawvere_search_topk(bridge, csr, ov, query_node, qvec, .Forward, 1, q_ws, wc)
		if ares.status != .Ok || !ares.certified do return false
		out_arm.queries_ok += 1
		sum_items += f64(ares.items_considered)
		sum_groups += f64(ares.groups_skipped)

		// Verify active grouped search exactness vs brute force over all 5,040 spans!
		bf_ids: [LAWVERE_TOP_K]u64
		a008_ab_bruteforce_active_top10(bridge, exact_rows, ov, q_ws.dist[:vn], wc.dist_from_well, vn, q_ws.query_unit[:], &bf_ids)
		exact_ok := true
		for k in 0..<min(ares.count, LAWVERE_TOP_K) {
			if ares.ids[k] != bf_ids[k] do exact_ok = false
		}
		if !exact_ok do out_arm.exactness_mismatches += 1

		// Build deterministic matched-candidate union: dense top-10 + active graph top-10.
		c_cnt := 0
		for k in 0..<10 do a008_ab_add_cand(&cand_ids, &cand_rows, &c_cnt, dense_ids[k], dense_rows[k])
		for k in 0..<ares.count {
			id := ares.ids[k]
			// entity_id == node_id (0..5039)
			a008_ab_add_cand(&cand_ids, &cand_rows, &c_cnt, id, int(id))
		}

		// Populate RDR candidate vectors and REAL bidirectional-interference bridge_vectors!
		for c in 0..<c_cnt {
			sr := cand_rows[c]
			ro := int(bridge.row_ids[sr]) * SEMANTIC_DIM
			for d in 0..<SEMANTIC_DIM do rdr_vecs[c * SEMANTIC_DIM + d] = f64(exact_rows[ro + d])
			if mode == .Optical_Active {
				ir := active_bidirectional_interference(csr, ov, query_node, u32(sr), .Forward, 1, bidi_ws, 2000, 2000.0, 4096)
				sum_bridges += f64(ir.bridge_count)
				// Measure mean degree of entity hubs touched in meet_nodes.
				for mi in 0..<bidi_ws.meet_cnt {
					mn := bidi_ws.meet_nodes[mi]
					if mn >= bridge.row_count {
						sum_hub_deg += f64(f_ptr.hubs[int(mn - bridge.row_count)].degree)
						hub_deg_samples += 1
					}
				}
				b_ok := ir.reachable && active_build_bridge_vector(bridge, csr, bidi_ws, ir.best_cost, 2000, 2000.0, exact_rows, rdr_bridges[c * SEMANTIC_DIM:(c + 1) * SEMANTIC_DIM])
				if b_ok {
					rdr_coh[c] = true
				} else {
					copy(rdr_bridges[c * SEMANTIC_DIM:(c + 1) * SEMANTIC_DIM], rdr_vecs[c * SEMANTIC_DIM:(c + 1) * SEMANTIC_DIM])
					rdr_coh[c] = false
				}
			} else {
				// Non-optical baselines: bridge == pivot (or passive interference degree probe for Arm 2/3a).
				copy(rdr_bridges[c * SEMANTIC_DIM:(c + 1) * SEMANTIC_DIM], rdr_vecs[c * SEMANTIC_DIM:(c + 1) * SEMANTIC_DIM])
				rdr_coh[c] = false
				if c < 4 {
					ir := active_bidirectional_interference(csr, ov, query_node, u32(sr), .Forward, 1, bidi_ws, 0, 2000.0, 2048)
					sum_bridges += f64(ir.bridge_count)
					for mi in 0..<bidi_ws.meet_cnt {
						mn := bidi_ws.meet_nodes[mi]
						if mn >= bridge.row_count {
							sum_hub_deg += f64(f_ptr.hubs[int(mn - bridge.row_count)].degree)
							hub_deg_samples += 1
						}
					}
				}
			}
		}

		// Normalized query for RDR.
		copy(rdr_q, q_ws.query_unit[:])
		rcnt, _, r_st := rdr_four_state_scores(rdr_q, cand_ids[:c_cnt], rdr_vecs[:c_cnt * SEMANTIC_DIM], rdr_bridges[:c_cnt * SEMANTIC_DIM], rdr_coh[:c_cnt], SEMANTIC_DIM, rdr_ws)
		if r_st != .Ok || rcnt != c_cnt do return false

		// Sort matched-candidate menu by Root (depth 0 cosine) AND by Active-RDR (depth-balanced readout).
		for i in 0..<c_cnt { root_order[i] = i; rdr_order[i] = i }
		for i in 1..<c_cnt {
			j := i
			for j > 0 {
				a, b := root_order[j - 1], root_order[j]
				if rdr_ws.state_logits[a] > rdr_ws.state_logits[b] || (rdr_ws.state_logits[a] == rdr_ws.state_logits[b] && cand_ids[a] <= cand_ids[b]) do break
				root_order[j - 1], root_order[j] = b, a; j -= 1
			}
		}
		for i in 1..<c_cnt {
			j := i
			for j > 0 {
				a, b := rdr_order[j - 1], rdr_order[j]
				if rdr_ws.union_scores[a] > rdr_ws.union_scores[b] || (rdr_ws.union_scores[a] == rdr_ws.union_scores[b] && cand_ids[a] <= cand_ids[b]) do break
				rdr_order[j - 1], rdr_order[j] = b, a; j -= 1
			}
		}

		if query.is_abstention_probe {
			out_arm.abstention_probes += 1
			top_sup := rdr_ws.union_scores[rdr_order[0]]
			if top_sup > abst_max_sup do abst_max_sup = top_sup
			// Simple Belnap Unknown count when top-1 support < 0.25 (uncalibrated probe threshold).
			if top_sup < 0.25 do abst_unk += 1
			continue
		}

		for gold in query.relevant_span_ids {
			out_arm.judged_total += 1
			grow, found := imp.builder.span_lookup[gold]
			if !found do continue
			gid := u64(imp.index.nodes[grow].id)
			for r in 0..<10 do if dense_ids[r] == gid { out_arm.dense_hits_at10 += 1; break }
			for r in 0..<min(ares.count, 10) do if ares.ids[r] == gid { out_arm.active_graph_hits_at10 += 1; break }
			for r in 0..<min(c_cnt, 10) do if cand_ids[root_order[r]] == gid { out_arm.matched_root_hits_at10 += 1; break }
			for r in 0..<min(c_cnt, 10) {
				if cand_ids[rdr_order[r]] == gid {
					out_arm.matched_rdr_hits_at10 += 1
					out_arm.full_pipeline_rdr_hits_at10 += 1
					break
				}
			}
			for i in 0..<c_cnt do if cand_ids[i] == gid { out_arm.gold_in_union += 1; break }
		}
	}

	nq := max(f64(out_arm.queries_ok), 1.0)
	out_arm.mean_items_considered = sum_items / nq
	out_arm.mean_groups_skipped = sum_groups / nq
	out_arm.mean_bridge_count = sum_bridges / nq
	if hub_deg_samples > 0 do out_arm.mean_hub_degree_traversed = sum_hub_deg / f64(hub_deg_samples)
	out_arm.abstention_max_support = abst_max_sup
	out_arm.abstention_unknown_count = abst_unk
	out_arm.seconds = time.duration_seconds(time.tick_since(t0))
	return true
}

// Complete deterministic 5-Arm H0-SCALE Ablation. Caller allocates `out` on heap.
a008_run_five_arm_ablation :: proc(output_dir: string, out: ^A008_Ablation_Receipt, allocator := context.allocator) {
	out^ = {}
	t_all := time.tick_now()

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

	// Embed BOTH Arm 0 (unprefixed) and Arm 1+ (exact Jina-v5-Nano prefixes) live on cuda_sm86.
	embed_unp := new(A008_Embedder, allocator)
	embed_pfx := new(A008_Embedder, allocator)
	if embed_unp == nil || embed_pfx == nil { out.failure_stage = 3; return }
	defer { a008_embedder_destroy(embed_unp); free(embed_unp, allocator); a008_embedder_destroy(embed_pfx); free(embed_pfx, allocator) }
	if !a008_embedder_init(embed_unp, A006_BIONIC_CRYSTAL, .Cuda_Then_Cpu, A006_H0_SPANS + A006_H0_QUERIES + 1, allocator) { out.failure_stage = 4; return }
	out.device = embed_unp.device
	if _, _, ok0 := a008_embed_import(embed_unp, imp, .None); !ok0 { out.failure_stage = 5; return }
	if !a008_embedder_init(embed_pfx, A006_BIONIC_CRYSTAL, .Cuda_Then_Cpu, A006_H0_SPANS + A006_H0_QUERIES + 1, allocator) { out.failure_stage = 6; return }
	if _, _, ok1 := a008_embed_import(embed_pfx, imp, .Jina_V5); !ok1 { out.failure_stage = 7; return }

	// Frozen Jina-v5-Nano dense reference check (read-only).
	frozen_sp := a008_read_f32_file(A006_H0_VECTORS_JINA, A006_H0_SPANS * SEMANTIC_DIM, allocator)
	frozen_q := a008_read_f32_file(A006_H0_QUERIES_JINA, A006_H0_QUERIES * SEMANTIC_DIM, allocator)
	defer { delete(frozen_sp, allocator); delete(frozen_q, allocator) }
	if frozen_sp == nil || frozen_q == nil { out.failure_stage = 8; return }

	// Build immutable Semantic_Cow_Bridge for Arm 0 (unprefixed) and Arm 1+ (prefixed, structural_group[row] = row!).
	ids := make([]u64, A006_H0_SPANS, allocator)
	groups := make([]u32, A006_H0_SPANS, allocator)
	defer { delete(ids, allocator); delete(groups, allocator) }
	for r in 0..<A006_H0_SPANS {
		ids[r] = u64(imp.index.nodes[r].id)
		groups[r] = u32(r) // Control fix: exact span vertex id, never doc_hash % 32!
	}

	bridge_unp := new(Semantic_Cow_Bridge, allocator)
	bridge_pfx := new(Semantic_Cow_Bridge, allocator)
	defer { semantic_cow_bridge_destroy(bridge_unp); free(bridge_unp, allocator); semantic_cow_bridge_destroy(bridge_pfx); free(bridge_pfx, allocator) }
	if semantic_cow_bridge_build(bridge_unp, embed_unp.vectors[:A006_H0_SPANS * SEMANTIC_DIM], ids, groups, 32, allocator) != .Ok { out.failure_stage = 9; return }
	if semantic_cow_bridge_build(bridge_pfx, embed_pfx.vectors[:A006_H0_SPANS * SEMANTIC_DIM], ids, groups, 32, allocator) != .Ok { out.failure_stage = 10; return }

	// Arm 0 & Arm 1 dense scoring + frozen Jina dense reference.
	h0, acq0 := bq.cow_acquire(bridge_unp.directory, 0)
	h1, acq1 := bq.cow_acquire(bridge_pfx.directory, 0)
	if !acq0 || !acq1 { out.failure_stage = 11; return }
	defer { bq.cow_release(bridge_unp.directory, h0); bq.cow_release(bridge_pfx.directory, h1) }

	// Normalize frozen reference once for cosine comparison.
	frozen_sp_norm := a008_normalized_matrix(frozen_sp, A006_H0_SPANS, allocator)
	defer delete(frozen_sp_norm, allocator)
	fq_norm := make([]f64, SEMANTIC_DIM, allocator)
	defer delete(fq_norm, allocator)

	out.arm0_raw_unprefixed.name = "arm0_a006_raw_unprefixed"
	out.arm1_clean_prefix_ctrl.name = "arm1_clean_prefix_control"
	t_d0 := time.tick_now()
	for query, qi in imp.queries {
		q0 := embed_unp.vectors[(A006_H0_SPANS + qi) * SEMANTIC_DIM:(A006_H0_SPANS + qi + 1) * SEMANTIC_DIM]
		q1 := embed_pfx.vectors[(A006_H0_SPANS + qi) * SEMANTIC_DIM:(A006_H0_SPANS + qi + 1) * SEMANTIC_DIM]
		t0_ids, t1_ids: [10]u64
		t0_rows, t1_rows: [10]int
		t0_sc, t1_sc: [10]f64
		if !a008_ab_flat_top10(h0.root.view.exact_rows, bridge_unp, q0, &t0_ids, &t0_rows, &t0_sc) { out.failure_stage = 12; return }
		if !a008_ab_flat_top10(h1.root.view.exact_rows, bridge_pfx, q1, &t1_ids, &t1_rows, &t1_sc) { out.failure_stage = 13; return }
		out.arm0_raw_unprefixed.queries_ok += 1
		out.arm1_clean_prefix_ctrl.queries_ok += 1
		if query.is_abstention_probe {
			out.arm0_raw_unprefixed.abstention_probes += 1
			out.arm1_clean_prefix_ctrl.abstention_probes += 1
			out.arm0_raw_unprefixed.abstention_max_support = max(out.arm0_raw_unprefixed.abstention_max_support, t0_sc[0])
			out.arm1_clean_prefix_ctrl.abstention_max_support = max(out.arm1_clean_prefix_ctrl.abstention_max_support, t1_sc[0])
			continue
		}
		a008_normalize_row(frozen_q[qi * SEMANTIC_DIM:(qi + 1) * SEMANTIC_DIM], fq_norm)
		ft_rows: [10]int
		a008_flat_top10(frozen_sp_norm, A006_H0_SPANS, fq_norm, &ft_rows)
		for gold in query.relevant_span_ids {
			out.arm0_raw_unprefixed.judged_total += 1
			out.arm1_clean_prefix_ctrl.judged_total += 1
			out.frozen_jina_total += 1
			grow, found := imp.builder.span_lookup[gold]
			if !found do continue
			gid := u64(imp.index.nodes[grow].id)
			for r in 0..<10 {
				if t0_ids[r] == gid { out.arm0_raw_unprefixed.dense_hits_at10 += 1; break }
			}
			for r in 0..<10 {
				if t1_ids[r] == gid { out.arm1_clean_prefix_ctrl.dense_hits_at10 += 1; break }
			}
			for r in 0..<10 {
				if ft_rows[r] == int(grow) { out.frozen_jina_hits_at10 += 1; break }
			}
		}
	}
	dt_d0 := time.duration_seconds(time.tick_since(t_d0))
	out.arm0_raw_unprefixed.seconds = dt_d0 * 0.5
	out.arm1_clean_prefix_ctrl.seconds = dt_d0 * 0.5

	// Admit ALL 69,099 Graptor edges into Active_Lawvere_CSR (bidirectional Entity_Mention span<->entity!).
	dir_edges := make([dynamic]Lawvere_Edge, 0, len(imp.index.edges) * 2, allocator)
	defer delete(dir_edges)
	for edge in imp.index.edges {
		if edge.src == edge.dst do continue
		append(&dir_edges, Lawvere_Edge{
			from             = edge.src,
			to               = edge.dst,
			forward_cost     = 1,
			undo_cost        = 1,
			valid_from_tick  = 0,
			next_change_tick = max(u64),
			transition_class = u32(edge.kind),
			active           = true,
		})
		if edge.kind == .Entity_Mention {
			// Span <-> Entity bidirectional link (0 edges deleted!).
			append(&dir_edges, Lawvere_Edge{
				from             = edge.dst,
				to               = edge.src,
				forward_cost     = 1,
				undo_cost        = 1,
				valid_from_tick  = 0,
				next_change_tick = max(u64),
				transition_class = u32(edge.kind),
				active           = true,
			})
		}
	}
	out.csr_directed_edges = u32(len(dir_edges))

	node_labels := make([]string, len(imp.index.nodes), allocator)
	defer delete(node_labels, allocator)
	for n, i in imp.index.nodes do node_labels[i] = n.entity_label

	csr, ok_csr := active_csr_build(u32(len(imp.index.nodes)), dir_edges[:], BASE_EDGE_SCALE, allocator)
	if !ok_csr { out.failure_stage = 14; return }
	defer active_csr_destroy(&csr)

	// Shared heap workspaces across Arms 2, 3a, 3b (zero warm allocs!).
	q_ws := new(Active_Query_Workspace, allocator)
	wf_ws := new(Wavefront_Workspace, allocator)
	bidi_ws := new(Bidirectional_Workspace, allocator)
	rdr_ws := new(RDR_Workspace, allocator)
	rdr_vecs := make([]f64, RDR_MAX_CANDIDATES * SEMANTIC_DIM, allocator)
	rdr_bridges := make([]f64, RDR_MAX_CANDIDATES * SEMANTIC_DIM, allocator)
	rdr_coh := make([]bool, RDR_MAX_CANDIDATES, allocator)
	rdr_q := make([]f64, SEMANTIC_DIM, allocator)
	defer {
		active_query_ws_destroy(q_ws); free(q_ws, allocator)
		wavefront_ws_destroy(wf_ws); free(wf_ws, allocator)
		bidi_ws_destroy(bidi_ws); free(bidi_ws, allocator)
		free(rdr_ws, allocator)
		delete(rdr_vecs, allocator); delete(rdr_bridges, allocator); delete(rdr_coh, allocator); delete(rdr_q, allocator)
	}
	if !active_query_ws_init(q_ws, csr.vertex_count, len(dir_edges), allocator) ||
	   !wavefront_ws_init(wf_ws, csr.vertex_count, len(dir_edges), 0, allocator) ||
	   !bidi_ws_init(bidi_ws, csr.vertex_count, len(dir_edges), allocator) {
		out.failure_stage = 15; return
	}

	if !a008_ab_eval_graph_arm("arm2_passive_full_graptor_69k", .Flat_Passive, imp, bridge_pfx, &csr, embed_pfx.vectors[:], node_labels, q_ws, wf_ws, bidi_ws, rdr_ws, rdr_vecs, rdr_bridges, rdr_coh, rdr_q, &out.arm2_passive_69k, nil, allocator) {
		out.failure_stage = 16; return
	}
	if !a008_ab_eval_graph_arm("arm3a_degree_idf_only", .Degree_IDF_Only, imp, bridge_pfx, &csr, embed_pfx.vectors[:], node_labels, q_ws, wf_ws, bidi_ws, rdr_ws, rdr_vecs, rdr_bridges, rdr_coh, rdr_q, &out.arm3a_degree_idf, nil, allocator) {
		out.failure_stage = 17; return
	}
	opt_field: Optical_Field_Result
	defer optical_field_destroy(&opt_field)
	if !a008_ab_eval_graph_arm("arm3b_optical_active_lawvere_fermat", .Optical_Active, imp, bridge_pfx, &csr, embed_pfx.vectors[:], node_labels, q_ws, wf_ws, bidi_ws, rdr_ws, rdr_vecs, rdr_bridges, rdr_coh, rdr_q, &out.arm3b_optical_active, &opt_field, allocator) {
		out.failure_stage = 18; return
	}

	// Record top-10 highest-impedance optical walls & top-16 promoted wells!
	// Clone labels so receipt owns them safely after imp is destroyed.
	out.allocator = allocator
	out.top_wall_count = u32(opt_field.top_wall_cnt)
	for i in 0..<opt_field.top_wall_cnt {
		h := opt_field.top_walls[i]
		lbl := strings.clone(h.label, allocator)
		out.top_optical_walls[i] = A008_Hub_Report{h.vertex_id, lbl, h.degree, h.r_bar_mu, h.delta_deg, h.delta_optics, h.well_rate, h.well_score}
	}
	out.top_well_count = u32(opt_field.top_well_cnt)
	for i in 0..<opt_field.top_well_cnt {
		h := opt_field.top_wells[i]
		lbl := strings.clone(h.label, allocator)
		out.top_optical_wells[i] = A008_Hub_Report{h.vertex_id, lbl, h.degree, h.r_bar_mu, h.delta_deg, h.delta_optics, h.well_rate, h.well_score}
	}

	out.seconds_total = time.duration_seconds(time.tick_since(t_all))
	out.status = true
}

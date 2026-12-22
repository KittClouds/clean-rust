package looking_glass_db

import "core:fmt"
import "core:math"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"
import bq "../../bionic-quant/src"

// ============================================================================
// looking-glass-db-a011 · Disjoint Multi-Space Belnap Join
// (Frozen Gemma-300M Q4 x Live Bionic-Jina Q8V; ZERO cross-space dot products)
// + Rank-Space Dwell RRF Closure (k_rrf = 20, closing a010's 6/32 seam).
// ============================================================================

MS_RANK_DEPTH    :: 64
MS_RRF_K         :: 20.0
MS_RBO_P         :: 0.85
MS_BELNAP_SUP_K  :: 15
MS_BELNAP_HIGH_K :: 5
MS_BELNAP_LOW_K  :: 50

MultiSpace_Agreement :: struct {
	jaccard_top10:   f64,
	overlap_top20:   u32,
	rbo_top20:       f64,
	supported_count: u32,
	contested_count: u32,
	unknown_count:   u32,
	fused_ids:       [MS_RANK_DEPTH]u64,
	fused_scores:    [MS_RANK_DEPTH]f64,
	fused_labels:    [MS_RANK_DEPTH]Belnap_4Val,
	fused_count:     int,
}

@(private="file")
ms_find_rank :: #force_inline proc "contextless" (ids: []u64, id: u64) -> int {
	for i in 0..<len(ids) do if ids[i] == id do return i
	return 999
}

// Disjoint rank/set-level Belnap join between two strictly separate vector spaces.
// ZERO cross-space dot products or coordinate mixing!
multispace_belnap_fuse :: proc(
	ids_a: []u64, // Space A (Frozen Gemma-300M Q4), sorted descending by score A
	ids_b: []u64, // Space B (Live Bionic-Jina Q8V), sorted descending by score B
	out:   ^MultiSpace_Agreement,
) {
	out^ = {}
	na := min(len(ids_a), MS_RANK_DEPTH)
	nb := min(len(ids_b), MS_RANK_DEPTH)
	if na == 0 && nb == 0 do return

	// 1. Jaccard@10
	k10_a := min(na, 10)
	k10_b := min(nb, 10)
	inter10 := 0
	for i in 0..<k10_a {
		for j in 0..<k10_b {
			if ids_a[i] == ids_b[j] { inter10 += 1; break }
		}
	}
	union10 := k10_a + k10_b - inter10
	if union10 > 0 do out.jaccard_top10 = f64(inter10) / f64(union10)

	// 2. Overlap@20 and deterministic normalized RBO@20 (p = 0.85)
	k20_a := min(na, 20)
	k20_b := min(nb, 20)
	max20 := max(k20_a, k20_b)
	w_pow := 1.0
	rbo_num := 0.0
	rbo_den := 0.0
	inter20 := 0
	for d in 1..=max20 {
		da := min(d, k20_a)
		db := min(d, k20_b)
		ov := 0
		for i in 0..<da {
			for j in 0..<db {
				if ids_a[i] == ids_b[j] { ov += 1; break }
			}
		}
		if d == max20 do inter20 = ov
		rbo_num += w_pow * (f64(ov) / f64(d))
		rbo_den += w_pow
		w_pow *= MS_RBO_P
	}
	out.overlap_top20 = u32(inter20)
	if rbo_den > 0.0 do out.rbo_top20 = rbo_num / rbo_den

	// 3. Union across Top20_A U Top20_B, assign Belnap 4-valued label + Multi-Space RRF score.
	cnt := 0
	offer_id :: proc(id: u64, ids_a: []u64, ids_b: []u64, out: ^MultiSpace_Agreement, cnt: ^int) {
		for k in 0..<cnt^ do if out.fused_ids[k] == id do return
		if cnt^ >= MS_RANK_DEPTH do return
		ra := ms_find_rank(ids_a, id)
		rb := ms_find_rank(ids_b, id)
		lbl := Belnap_4Val.Unknown
		if ra < MS_BELNAP_SUP_K && rb < MS_BELNAP_SUP_K {
			lbl = .Supported
			out.supported_count += 1
		} else if (ra < MS_BELNAP_HIGH_K && rb >= MS_BELNAP_LOW_K) || (rb < MS_BELNAP_HIGH_K && ra >= MS_BELNAP_LOW_K) {
			lbl = .Contested
			out.contested_count += 1
		} else {
			out.unknown_count += 1
		}
		sc := 0.0
		if ra < MS_RANK_DEPTH do sc += 1.0 / (MS_RRF_K + f64(ra + 1))
		if rb < MS_RANK_DEPTH do sc += 1.0 / (MS_RRF_K + f64(rb + 1))
		out.fused_ids[cnt^] = id
		out.fused_scores[cnt^] = sc
		out.fused_labels[cnt^] = lbl
		cnt^ += 1
	}
	for i in 0..<k20_a do offer_id(ids_a[i], ids_a[:na], ids_b[:nb], out, &cnt)
	for j in 0..<k20_b do offer_id(ids_b[j], ids_a[:na], ids_b[:nb], out, &cnt)
	out.fused_count = cnt

	// Stable descending sort by RRF score (tie-break Belnap priority, then smaller entity id).
	for i in 1..<cnt {
		j := i
		for j > 0 {
			sa, sb := out.fused_scores[j], out.fused_scores[j - 1]
			pa, pb := belnap_priority(out.fused_labels[j]), belnap_priority(out.fused_labels[j - 1])
			ia, ib := out.fused_ids[j], out.fused_ids[j - 1]
			better := (sa > sb) || (sa == sb && pa < pb) || (sa == sb && pa == pb && ia < ib)
			if !better do break
			out.fused_ids[j], out.fused_ids[j - 1] = out.fused_ids[j - 1], out.fused_ids[j]
			out.fused_scores[j], out.fused_scores[j - 1] = out.fused_scores[j - 1], out.fused_scores[j]
			out.fused_labels[j], out.fused_labels[j - 1] = out.fused_labels[j - 1], out.fused_labels[j]
			j -= 1
		}
	}
}

// Rank-Space Dwell RRF Closure (k_rrf = 20):
//   RRF_dwell(c) = 1.0/(20 + rank_opt_graph) + 0.6/(20 + rank_relay_rdr) + 0.4/(20 + rank_flux).
// Zero additive cosine cliff! Zero warm heap allocations!
dwell_rank_space_rrf :: proc "contextless" (
	cand_ids:       []u64,
	graph_rank:     []i32, // 0..9 if in arm_c_optical_graph top-10, else -1
	relay_rdr_rank: []i32, // 0..count-1 from Relay-Coherence RDR descending order
	flux_scores:    []f64, // multi-path Phi+ (ties broken by smaller cand_id)
	out_scores:     []f64,
	out_order:      []int,
	flux_order:     []int,
) {
	n := len(cand_ids)
	if n == 0 do return
	for i in 0..<n do flux_order[i] = i
	for i in 1..<n {
		j := i
		for j > 0 {
			a, b := flux_order[j - 1], flux_order[j]
			if flux_scores[a] > flux_scores[b] || (flux_scores[a] == flux_scores[b] && cand_ids[a] <= cand_ids[b]) do break
			flux_order[j - 1], flux_order[j] = b, a
			j -= 1
		}
	}
	for c in 0..<n {
		// Find flux rank.
		rf := n
		for k in 0..<n do if flux_order[k] == c { rf = k; break }
		s := 0.0
		if graph_rank != nil && c < len(graph_rank) && graph_rank[c] >= 0 {
			s += 1.0 / (MS_RRF_K + f64(graph_rank[c]))
		}
		if relay_rdr_rank != nil && c < len(relay_rdr_rank) && relay_rdr_rank[c] >= 0 {
			s += 0.6 / (MS_RRF_K + f64(relay_rdr_rank[c]))
		}
		if flux_scores[c] > 0.0 {
			s += 0.4 / (MS_RRF_K + f64(rf))
		}
		out_scores[c] = s
		out_order[c] = c
	}
	for i in 1..<n {
		j := i
		for j > 0 {
			a, b := out_order[j - 1], out_order[j]
			if out_scores[a] > out_scores[b] || (out_scores[a] == out_scores[b] && cand_ids[a] <= cand_ids[b]) do break
			out_order[j - 1], out_order[j] = b, a
			j -= 1
		}
	}
}

// Check unused-math guard in package cleanly? Keep mem import for A011 receipt types below.
A011_Quant_Report :: struct {
	model:                 string,
	rows:                  u32,
	mean_e_fovea:          f64,
	mean_e_perp:           f64,
	mean_e_flat:           f64,
	shrinkage_ratio:       f64,
	iron_fovea_reads_mean: f64,
	iron_flat_reads_mean:  f64,
	iron_reads_saved_pct:  f64,
	iron_bracket_viol:     u64,
	iron_top10_mismatches: u32,
	razor_bias_flat:       f64,
	razor_rmse_flat:       f64,
	razor_bias_tq4:        f64,
	razor_rmse_tq4:        f64,
	razor_bias_qjl:        f64,
	razor_rmse_qjl:        f64,
	razor_top10_ov_flat:   f64,
	razor_top10_ov_tq4:    f64,
	razor_top10_ov_qjl:    f64,
}

A011_Compressed_RDR_Report :: struct {
	queries:              u32,
	raw_f32_reads:        u64,
	top10_overlap_vs_f32: f64,
	pairwise_checked:     u32,
	pairwise_tighter:     u32,
	pairwise_sign_flips:  u32,
	mean_indiv_lut_bound: f64,
	mean_pair_lut_bound:  f64,
}

A011_MultiSpace_Probe :: struct {
	query_id:      string,
	is_abstention: bool,
	jaccard_top10: f64,
	overlap_top20: u32,
	rbo_top20:     f64,
	jina_v_conf:   f64,
	comb_score:    f64,
	abstain_rbo:   bool,
	abstain_comb:  bool,
}

A011_MultiSpace_Report :: struct {
	gemma_hits_at10:       u32,
	jina_hits_at10:        u32,
	joined_rrf_hits_at10:  u32,
	judged_total:          u32,
	mean_rbo_judged:       f64,
	mean_rbo_abst:         f64,
	rbo_vac_hat_all24:     f64,
	comb_vac_hat_all24:    f64,
	abst_caught_rbo:       u32,
	abst_caught_comb:      u32,
	false_abst_rbo:        u32,
	false_abst_comb:       u32,
	abst_probes:           [4]A011_MultiSpace_Probe,
	abst_probe_cnt:        u32,
	bottom_judged:         [4]A011_MultiSpace_Probe,
	bottom_judged_cnt:     u32,
}

A011_Dwell_RRF_Report :: struct {
	h0_natural_mrr_at10:      f64,
	h0_natural_ndcg_at10:     f64,
	h0_natural_matched_r10:   u32,
	h0_direct_judged:         u32,
	h0_dwell_judged:          u32,
	h0_vacuum_judged:         u32,
	masked_pair_count:        u32,
	masked_dense_r10:         u32,
	masked_passive_r10:       u32,
	masked_opt_graph_r10:     u32,
	masked_natural_rrf_r5:    u32,
	masked_natural_rrf_r10:   u32,
	masked_natural_rrf_mrr10: f64,
	masked_explicit_rrf_r5:   u32,
	masked_explicit_rrf_r10:  u32,
	masked_explicit_rrf_mrr10: f64,
}

A011_Receipt :: struct {
	status:                bool,
	failure_stage:         u32,
	device:                string,
	spans:                 u32,
	judged_queries:        u32,
	abstention_probes:     u32,
	gemma_quant:           A011_Quant_Report,
	jina_quant:            A011_Quant_Report,
	compressed_rdr:        A011_Compressed_RDR_Report,
	multispace:            A011_MultiSpace_Report,
	dwell_rrf:             A011_Dwell_RRF_Report,
	seconds_total:         f64,
	allocator:             mem.Allocator,
}

// Helper: verify top-k membership overlap fraction.
a11_overlap_frac :: proc "contextless" (a, b: []int, k: int) -> f64 {
	m := min(k, min(len(a), len(b)))
	if m == 0 do return 0.0
	hits := 0
	for i in 0..<m do for j in 0..<m do if a[i] == b[j] { hits += 1; break }
	return f64(hits) / f64(m)
}

a011_receipt_destroy :: proc(r: ^A011_Receipt) {
	if r == nil do return
	for i in 0..<int(r.multispace.abst_probe_cnt) do delete(r.multispace.abst_probes[i].query_id, r.allocator)
	for i in 0..<int(r.multispace.bottom_judged_cnt) do delete(r.multispace.bottom_judged[i].query_id, r.allocator)
	r^ = {}
}

@(private="file")
a11_flat_topk_any :: proc(
	exact_rows: []f32,
	row_ids:    []u32,
	entity_ids: []u64,
	row_count:  int,
	query:      []f32,
	exclude_id: u64,
	has_excl:   bool,
	top_ids:    []u64,
	top_rows:   []int,
	top_scores: []f64,
) -> (got: int, ok: bool) {
	k := len(top_ids)
	qn := 0.0
	for d in 0..<SFQ_DIM do qn += f64(query[d]) * f64(query[d])
	if qn <= 1.0e-24 do return 0, false
	qinv := 1.0 / math.sqrt(qn)
	for i in 0..<k { top_scores[i] = -math.inf_f64(1); top_ids[i] = 0; top_rows[i] = -1 }
	for r in 0..<row_count {
		id := entity_ids[r]
		if has_excl && id == exclude_id do continue
		ro := int(row_ids[r]) * SFQ_DIM
		s := 0.0
		for d in 0..<SFQ_DIM do s += f64(query[d]) * qinv * f64(exact_rows[ro + d])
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

@(private)
a11_eval_quant_model :: proc(
	name:       string,
	bridge:     ^Semantic_Cow_Bridge,
	sfq:        ^Spectral_Fovea_Index,
	exact_rows: []f32, // contiguous row_count * 768 matching row order 0..N-1
	queries:    []f32, // q_count * 768
	q_count:    int,
	allocator := context.allocator,
) -> (rep: A011_Quant_Report, ok: bool) {
	n := sfq.row_count
	rep = A011_Quant_Report{
		model           = name,
		rows            = u32(n),
		mean_e_fovea    = sfq.mean_e_fovea,
		mean_e_perp     = sfq.mean_e_perp,
		mean_e_flat     = sfq.mean_e_flat,
		shrinkage_ratio = sfq.mean_e_perp / max(sfq.mean_e_flat, 1.0e-12),
	}
	lut := new(Per_Block_LUT, allocator)
	flat_lut := new(Per_Block_LUT, allocator)
	hi_buf := make([]f64, n, allocator)
	lo_buf := make([]f64, n, allocator)
	ord_buf := make([]int, n, allocator)
	ex_scores := make([]f64, n, allocator)
	flat_scores := make([]f64, n, allocator)
	tq4_scores := make([]f64, n, allocator)
	qjl_scores := make([]f64, n, allocator)
	idx_ex := make([]int, n, allocator)
	idx_fl := make([]int, n, allocator)
	idx_tq := make([]int, n, allocator)
	idx_qj := make([]int, n, allocator)
	defer {
		free(lut, allocator); free(flat_lut, allocator)
		delete(hi_buf, allocator); delete(lo_buf, allocator); delete(ord_buf, allocator)
		delete(ex_scores, allocator); delete(flat_scores, allocator)
		delete(tq4_scores, allocator); delete(qjl_scores, allocator)
		delete(idx_ex, allocator); delete(idx_fl, allocator); delete(idx_tq, allocator); delete(idx_qj, allocator)
	}

	top10_insert :: proc "contextless" (ids: ^[10]int, scs: ^[10]f64, cnt: ^int, id: int, sc: f64) {
		pos := cnt^
		if pos == 10 && !(sc > scs[9] || (sc == scs[9] && id < ids[9])) do return
		if pos >= 10 { pos = 9 } else { cnt^ += 1 }
		for pos > 0 && (scs[pos - 1] < sc || (scs[pos - 1] == sc && ids[pos - 1] > id)) {
			if pos < 10 { scs[pos] = scs[pos - 1]; ids[pos] = ids[pos - 1] }
			pos -= 1
		}
		scs[pos] = sc; ids[pos] = id
	}

	sum_fov_reads, sum_flat_reads := u64(0), u64(0)
	b_fl, b_tq, b_qj := 0.0, 0.0, 0.0
	sq_fl, sq_tq, sq_qj := 0.0, 0.0, 0.0
	ov_fl, ov_tq, ov_qj := 0.0, 0.0, 0.0
	tot_pairs := u64(0)

	for qi in 0..<q_count {
		qv := queries[qi * SFQ_DIM:(qi + 1) * SFQ_DIM]
		if !sfq_prepare_query(sfq, qv, lut, flat_lut) do return rep, false

		ir_fov := sfq_iron_search_top10(sfq, lut, qv, exact_rows, false, hi_buf, lo_buf, ord_buf)
		ir_fl := sfq_iron_search_top10(sfq, flat_lut, qv, exact_rows, true, hi_buf, lo_buf, ord_buf)
		sum_fov_reads += ir_fov.exact_f32_reads
		sum_flat_reads += ir_fl.exact_f32_reads
		rep.iron_bracket_viol += ir_fov.bracket_violations + ir_fl.bracket_violations

		// Exhaustive exact f32 oracle + error statistics.
		qn := 0.0
		for d in 0..<SFQ_DIM do qn += f64(qv[d]) * f64(qv[d])
		qinv := 1.0 / math.sqrt(max(qn, 1.0e-24))

		ex_top: [10]int; ex_ts: [10]f64; ex_c := 0
		fl_top: [10]int; fl_ts: [10]f64; fl_c := 0
		tq_top: [10]int; tq_ts: [10]f64; tq_c := 0
		qj_top: [10]int; qj_ts: [10]f64; qj_c := 0
		for r in 0..<n {
			xr := exact_rows[r * SFQ_DIM:(r + 1) * SFQ_DIM]
			ex := 0.0
			for d in 0..<SFQ_DIM do ex += f64(qv[d]) * qinv * f64(xr[d])
			sh_fl, _ := sfq_score_flat_row(sfq, flat_lut, r)
			sh_tq, _, qcorr := sfq_score_row(sfq, lut, r)
			sh_qj := sh_tq + qcorr

			efl := sh_fl - ex
			etq := sh_tq - ex
			eqj := sh_qj - ex
			b_fl += efl; sq_fl += efl * efl
			b_tq += etq; sq_tq += etq * etq
			b_qj += eqj; sq_qj += eqj * eqj
			tot_pairs += 1

			top10_insert(&ex_top, &ex_ts, &ex_c, r, ex)
			top10_insert(&fl_top, &fl_ts, &fl_c, r, sh_fl)
			top10_insert(&tq_top, &tq_ts, &tq_c, r, sh_tq)
			top10_insert(&qj_top, &qj_ts, &qj_c, r, sh_qj)
		}
		for k in 0..<10 {
			if ir_fov.top_ids[k] != ex_top[k] do rep.iron_top10_mismatches += 1
			if ir_fl.top_ids[k] != ex_top[k] do rep.iron_top10_mismatches += 1
		}
		ov_fl += a11_overlap_frac(fl_top[:], ex_top[:], 10)
		ov_tq += a11_overlap_frac(tq_top[:], ex_top[:], 10)
		ov_qj += a11_overlap_frac(qj_top[:], ex_top[:], 10)
	}
	inv_q := 1.0 / f64(q_count)
	inv_p := 1.0 / f64(max(tot_pairs, 1))
	rep.iron_fovea_reads_mean = f64(sum_fov_reads) * inv_q
	rep.iron_flat_reads_mean = f64(sum_flat_reads) * inv_q
	if rep.iron_flat_reads_mean > 0.0 {
		rep.iron_reads_saved_pct = (1.0 - rep.iron_fovea_reads_mean / rep.iron_flat_reads_mean) * 100.0
	}
	rep.razor_bias_flat = b_fl * inv_p
	rep.razor_rmse_flat = math.sqrt(sq_fl * inv_p)
	rep.razor_bias_tq4 = b_tq * inv_p
	rep.razor_rmse_tq4 = math.sqrt(sq_tq * inv_p)
	rep.razor_bias_qjl = b_qj * inv_p
	rep.razor_rmse_qjl = math.sqrt(sq_qj * inv_p)
	rep.razor_top10_ov_flat = ov_fl * inv_q
	rep.razor_top10_ov_tq4 = ov_tq * inv_q
	rep.razor_top10_ov_qjl = ov_qj * inv_q
	_ = bridge
	return rep, true
}

@(private="file")
a11_has_direct_span_edge :: proc(csr: ^Active_Lawvere_CSR, a, b: u32) -> bool {
	lo, hi := int(csr.fwd_offsets[int(a)]), int(csr.fwd_offsets[int(a) + 1])
	for p := lo; p < hi; p += 1 do if csr.edges[int(csr.fwd_edge_idx[p])].to == b do return true
	lo2, hi2 := int(csr.fwd_offsets[int(b)]), int(csr.fwd_offsets[int(b) + 1])
	for p := lo2; p < hi2; p += 1 do if csr.edges[int(csr.fwd_edge_idx[p])].to == a do return true
	return false
}

a011_run_full_suite :: proc(output_dir: string, out: ^A011_Receipt, allocator := context.allocator) {
	out^ = {allocator = allocator}
	t_all := time.tick_now()

	// 1. Stream H0-SCALE & embed live bionic-jina prefixed on cuda_sm86.
	imp := new(A008_Import, allocator)
	if imp == nil { out.failure_stage = 1; return }
	defer { a008_import_destroy(imp); free(imp, allocator) }
	if !a008_import_stream(imp, a008_import_options_h0(output_dir), allocator) { out.failure_stage = 2; return }
	out.spans = u32(A006_H0_SPANS)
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

	// 2. Load Frozen Gemma-300M Q4 (strictly disjoint Space A!).
	g_sp_bytes, g_sp_err := os.read_entire_file(A006_H0_VECTORS_GEMMA, allocator)
	g_q_bytes, g_q_err := os.read_entire_file(A006_H0_QUERIES_GEMMA, allocator)
	defer { delete(g_sp_bytes, allocator); delete(g_q_bytes, allocator) }
	if g_sp_err != nil || g_q_err != nil || len(g_sp_bytes) != A006_H0_SPANS * SFQ_DIM * 4 || len(g_q_bytes) != A006_H0_QUERIES * SFQ_DIM * 4 {
		fmt.eprintf("stage6 gemma read failed: sp_err=%v sp_len=%d q_err=%v q_len=%d\n", g_sp_err, len(g_sp_bytes), g_q_err, len(g_q_bytes))
		out.failure_stage = 6
		return
	}
	gemma_sp_raw := slice.reinterpret([]f32, g_sp_bytes)
	gemma_q_raw := slice.reinterpret([]f32, g_q_bytes)

	gemma_sp := make([]f32, A006_H0_SPANS * SFQ_DIM, allocator)
	defer delete(gemma_sp, allocator)
	for r in 0..<A006_H0_SPANS {
		nsq := 0.0
		ro := r * SFQ_DIM
		for d in 0..<SFQ_DIM do nsq += f64(gemma_sp_raw[ro + d]) * f64(gemma_sp_raw[ro + d])
		inv := 1.0 / math.sqrt(max(nsq, 1.0e-24))
		for d in 0..<SFQ_DIM do gemma_sp[ro + d] = f32(f64(gemma_sp_raw[ro + d]) * inv)
	}

	// Build disjoint Semantic_Cow_Bridge for Gemma AND live Jina.
	ids := make([]u64, A006_H0_SPANS, allocator)
	groups := make([]u32, A006_H0_SPANS, allocator)
	defer { delete(ids, allocator); delete(groups, allocator) }
	for r in 0..<A006_H0_SPANS { ids[r] = u64(imp.index.nodes[r].id); groups[r] = u32(r) }

	br_gemma := new(Semantic_Cow_Bridge, allocator)
	br_jina := new(Semantic_Cow_Bridge, allocator)
	defer {
		semantic_cow_bridge_destroy(br_gemma); free(br_gemma, allocator)
		semantic_cow_bridge_destroy(br_jina); free(br_jina, allocator)
	}
	if semantic_cow_bridge_build(br_gemma, gemma_sp, ids, groups, 32, allocator) != .Ok ||
	   semantic_cow_bridge_build(br_jina, embed_pfx.vectors[:A006_H0_SPANS * SFQ_DIM], ids, groups, 32, allocator) != .Ok {
		out.failure_stage = 7; return
	}

	hg, acqg := bq.cow_acquire(br_gemma.directory, 0)
	hj, acqj := bq.cow_acquire(br_jina.directory, 0)
	if !acqg || !acqj { out.failure_stage = 8; return }
	defer { bq.cow_release(br_gemma.directory, hg); bq.cow_release(br_jina.directory, hj) }
	exact_g := hg.root.view.exact_rows
	exact_j := hj.root.view.exact_rows

	// 3. Build Fovea+Periphery Spectral Quantizers for BOTH Gemma and Jina!
	sfq_g := new(Spectral_Fovea_Index, allocator)
	sfq_j := new(Spectral_Fovea_Index, allocator)
	defer { sfq_destroy(sfq_g); free(sfq_g, allocator); sfq_destroy(sfq_j); free(sfq_j, allocator) }
	if !sfq_build(br_gemma.mean, br_gemma.basis, exact_g, A006_H0_SPANS, 0xA011_0001, sfq_g, allocator) ||
	   !sfq_build(br_jina.mean, br_jina.basis, exact_j, A006_H0_SPANS, 0xA011_0002, sfq_j, allocator) {
		out.failure_stage = 9; return
	}
	g_ok, j_ok: bool
	out.gemma_quant, g_ok = a11_eval_quant_model("h0_gemma300_q4", br_gemma, sfq_g, exact_g, gemma_q_raw, A006_H0_QUERIES, allocator)
	out.jina_quant, j_ok = a11_eval_quant_model("h0_bionic_jina_live", br_jina, sfq_j, exact_j, embed_pfx.vectors[A006_H0_SPANS * SFQ_DIM:], A006_H0_QUERIES, allocator)
	if !g_ok || !j_ok { out.failure_stage = 10; return }

	// 4. Compressed-Domain RDR Algebra & Pairwise Residual Cancellation on live Jina H0-SCALE.
	comp_ws := new(Compressed_RDR_Workspace, allocator)
	f32_rdr_ws := new(RDR_Workspace, allocator)
	lut_j := new(Per_Block_LUT, allocator)
	defer { free(comp_ws, allocator); free(f32_rdr_ws, allocator); free(lut_j, allocator) }

	nq_total := len(imp.queries)
	top64_g_ids: [MS_RANK_DEPTH]u64; top64_g_rows: [MS_RANK_DEPTH]int; top64_g_sc: [MS_RANK_DEPTH]f64
	top64_j_ids: [MS_RANK_DEPTH]u64; top64_j_rows: [MS_RANK_DEPTH]int; top64_j_sc: [MS_RANK_DEPTH]f64
	c_rows_u32: [20]u32
	c_ids_u64: [20]u64
	c_coh: [20]bool
	c_vecs := make([]f64, 20 * SFQ_DIM, allocator)
	q_f64 := make([]f64, SFQ_DIM, allocator)
	defer { delete(c_vecs, allocator); delete(q_f64, allocator) }

	// Track Multi-Space & Router profiles across all 28 queries.
	rt_ws := new(Optical_Router_Workspace, allocator)
	defer free(rt_ws, allocator)
	prof_vecs := make([]f64, OPT_ROUTER_PROFILE_M * SFQ_DIM, allocator)
	defer delete(prof_vecs, allocator)

	ms_ag := make([]MultiSpace_Agreement, nq_total, allocator)
	j_profs := make([]Query_Optical_Profile, nq_total, allocator)
	defer { delete(ms_ag, allocator); delete(j_profs, allocator) }

	judged_rbo := make([dynamic]f64, 0, nq_total, allocator)
	judged_comb := make([dynamic]f64, 0, nq_total, allocator)
	judged_profs := make([dynamic]Query_Optical_Profile, 0, nq_total, allocator)
	defer { delete(judged_rbo); delete(judged_comb); delete(judged_profs) }

	comp_ov_sum := 0.0
	comp_q_cnt := u32(0)
	pair_chk, pair_tight, pair_flips := u32(0), u32(0), u32(0)
	sum_ilut, sum_plut := 0.0, 0.0

	for query, qi in imp.queries {
		qg := gemma_q_raw[qi * SFQ_DIM:(qi + 1) * SFQ_DIM]
		qj := embed_pfx.vectors[(A006_H0_SPANS + qi) * SFQ_DIM:(A006_H0_SPANS + qi + 1) * SFQ_DIM]
		_, _ = a11_flat_topk_any(exact_g, br_gemma.row_ids, br_gemma.entity_ids, A006_H0_SPANS, qg, 0, false, top64_g_ids[:], top64_g_rows[:], top64_g_sc[:])
		got_j, _ := a11_flat_topk_any(exact_j, br_jina.row_ids, br_jina.entity_ids, A006_H0_SPANS, qj, 0, false, top64_j_ids[:], top64_j_rows[:], top64_j_sc[:])

		// Disjoint Multi-Space Belnap Join (ZERO cross-space dot products!).
		multispace_belnap_fuse(top64_g_ids[:], top64_j_ids[:], &ms_ag[qi])

		// Jina 2D profile over top-32.
		qn := 0.0
		for d in 0..<SFQ_DIM { q_f64[d] = f64(qj[d]); qn += f64(qj[d]) * f64(qj[d]) }
		qinv := 1.0 / math.sqrt(max(qn, 1.0e-24))
		for d in 0..<SFQ_DIM do q_f64[d] *= qinv
		for r in 0..<min(got_j, OPT_ROUTER_PROFILE_M) {
			ro := int(br_jina.row_ids[top64_j_rows[r]]) * SFQ_DIM
			for d in 0..<SFQ_DIM do prof_vecs[r * SFQ_DIM + d] = f64(exact_j[ro + d])
		}
		j_profs[qi] = router_compute_profile(q_f64, br_jina.mean, prof_vecs, min(got_j, OPT_ROUTER_PROFILE_M), SFQ_DIM, rt_ws)

		// Pairwise residual cancellation on top-10 pairs (up to 1,000 total close pairs).
		if pair_chk < 1000 && sfq_prepare_query(sfq_j, qj, lut_j, nil) {
			for a := 0; a < 10 && pair_chk < 1000; a += 1 {
				ra := top64_j_rows[a]
				exa := 0.0
				roa := ra * SFQ_DIM
				for d in 0..<SFQ_DIM do exa += q_f64[d] * f64(exact_j[roa + d])
				for b := a + 1; b < 10 && pair_chk < 1000; b += 1 {
					rb := top64_j_rows[b]
					exb := 0.0
					rob := rb * SFQ_DIM
					for d in 0..<SFQ_DIM do exb += q_f64[d] * f64(exact_j[rob + d])
					pcm := pairwise_cancel_margin(sfq_j, lut_j, ra, rb)
					sum_ilut += pcm.indiv_lut_bound
					sum_plut += pcm.pair_lut_bound
					if pcm.strictly_tighter do pair_tight += 1
					if pcm.sign_certified {
						exd := exa - exb
						if (pcm.certified_sign > 0 && exd <= 0.0) || (pcm.certified_sign < 0 && exd >= 0.0) {
							pair_flips += 1
						}
					}
					pair_chk += 1
				}
			}
		}

		if !query.is_abstention_probe {
			append(&judged_rbo, ms_ag[qi].rbo_top20)
			append(&judged_comb, 0.5 * ms_ag[qi].rbo_top20 + 0.5 * j_profs[qi].v_conf)
			append(&judged_profs, j_profs[qi])

			// Compressed-domain RDR vs exact f32 RDR over top-20 Jina candidates (0 raw f32 reads!).
			for c in 0..<20 {
				sr := top64_j_rows[c]
				c_rows_u32[c] = u32(sr)
				c_ids_u64[c] = u64(sr)
				c_coh[c] = false
				ro := sr * SFQ_DIM
				for d in 0..<SFQ_DIM do c_vecs[c * SFQ_DIM + d] = f64(exact_j[ro + d])
			}
			_, _, stc := compressed_rdr_four_state(sfq_j, qj, c_rows_u32[:], nil, c_coh[:], 0.35, comp_ws)
			_, _, stf := rdr_four_state_scores(q_f64, c_ids_u64[:], c_vecs, c_vecs, c_coh[:], SFQ_DIM, f32_rdr_ws)
			if stc == .Ok && stf == .Ok {
				out.compressed_rdr.raw_f32_reads += comp_ws.raw_f32_reads
				ord_c, ord_f: [20]int
				for i in 0..<20 { ord_c[i] = i; ord_f[i] = i }
				for i in 1..<20 {
					j := i
					for j > 0 && comp_ws.rdr.union_scores[ord_c[j]] > comp_ws.rdr.union_scores[ord_c[j - 1]] { ord_c[j], ord_c[j - 1] = ord_c[j - 1], ord_c[j]; j -= 1 }
					j = i
					for j > 0 && f32_rdr_ws.union_scores[ord_f[j]] > f32_rdr_ws.union_scores[ord_f[j - 1]] { ord_f[j], ord_f[j - 1] = ord_f[j - 1], ord_f[j]; j -= 1 }
				}
				comp_ov_sum += a11_overlap_frac(ord_c[:], ord_f[:], 10)
				comp_q_cnt += 1
			}

			// Multi-space recall@10.
			for gold in query.relevant_span_ids {
				out.multispace.judged_total += 1
				grow, found := imp.builder.span_lookup[gold]
				if !found do continue
				gid := u64(imp.index.nodes[grow].id)
				for k in 0..<10 do if top64_g_ids[k] == gid { out.multispace.gemma_hits_at10 += 1; break }
				for k in 0..<10 do if top64_j_ids[k] == gid { out.multispace.jina_hits_at10 += 1; break }
				for k in 0..<min(10, ms_ag[qi].fused_count) do if ms_ag[qi].fused_ids[k] == gid { out.multispace.joined_rrf_hits_at10 += 1; break }
			}
		}
	}
	out.compressed_rdr.queries = comp_q_cnt
	if comp_q_cnt > 0 do out.compressed_rdr.top10_overlap_vs_f32 = comp_ov_sum / f64(comp_q_cnt)
	out.compressed_rdr.pairwise_checked = pair_chk
	out.compressed_rdr.pairwise_tighter = pair_tight
	out.compressed_rdr.pairwise_sign_flips = pair_flips
	if pair_chk > 0 {
		out.compressed_rdr.mean_indiv_lut_bound = sum_ilut / f64(pair_chk)
		out.compressed_rdr.mean_pair_lut_bound = sum_plut / f64(pair_chk)
	}

	// 5. LOO zero-peeking cross-model abstention diagnostics (QS25..QS28 + bottom-4 judged).
	nj := len(judged_rbo)
	sc := make([]f64, nj, allocator)
	loo_f := make([]f64, nj, allocator)
	loo_p := make([]Query_Optical_Profile, nj, allocator)
	defer { delete(sc, allocator); delete(loo_f, allocator); delete(loo_p, allocator) }

	rbo_hat_all, _ := opt_flux_lower_quantile(judged_rbo[:], OPT_FLUX_LOO_ALPHA, sc)
	comb_hat_all, _ := opt_flux_lower_quantile(judged_comb[:], OPT_FLUX_LOO_ALPHA, sc)
	out.multispace.rbo_vac_hat_all24 = rbo_hat_all
	out.multispace.comb_vac_hat_all24 = comb_hat_all

	th_all := router_calibrate_thresholds(judged_profs[:], sc)
	sum_rj, sum_ra := 0.0, 0.0
	jc := 0
	for query, qi in imp.queries {
		rbo_v := ms_ag[qi].rbo_top20
		comb_v := 0.5 * rbo_v + 0.5 * j_profs[qi].v_conf
		if query.is_abstention_probe {
			sum_ra += rbo_v
			ab_r := rbo_v < rbo_hat_all
			ab_c := comb_v < comb_hat_all
			if ab_r do out.multispace.abst_caught_rbo += 1
			if ab_c do out.multispace.abst_caught_comb += 1
			if int(out.multispace.abst_probe_cnt) < 4 {
				out.multispace.abst_probes[out.multispace.abst_probe_cnt] = A011_MultiSpace_Probe{
					query_id      = strings.clone(query.id, allocator),
					is_abstention = true,
					jaccard_top10 = ms_ag[qi].jaccard_top10,
					overlap_top20 = ms_ag[qi].overlap_top20,
					rbo_top20     = rbo_v,
					jina_v_conf   = j_profs[qi].v_conf,
					comb_score    = comb_v,
					abstain_rbo   = ab_r,
					abstain_comb  = ab_c,
				}
				out.multispace.abst_probe_cnt += 1
			}
		} else {
			sum_rj += rbo_v
			m := 0
			for k in 0..<nj do if k != jc { loo_f[m] = judged_rbo[k]; m += 1 }
			rh, _ := opt_flux_lower_quantile(loo_f[:m], OPT_FLUX_LOO_ALPHA, sc)
			m = 0
			for k in 0..<nj do if k != jc { loo_f[m] = judged_comb[k]; m += 1 }
			ch, _ := opt_flux_lower_quantile(loo_f[:m], OPT_FLUX_LOO_ALPHA, sc)
			if rbo_v < rh do out.multispace.false_abst_rbo += 1
			if comb_v < ch do out.multispace.false_abst_comb += 1
			jc += 1
		}
	}
	out.multispace.mean_rbo_judged = sum_rj / f64(max(nj, 1))
	if out.multispace.abst_probe_cnt > 0 do out.multispace.mean_rbo_abst = sum_ra / f64(out.multispace.abst_probe_cnt)

	// Record bottom-4 lowest-RBO judged queries verbatim.
	bj_idx := make([dynamic]int, 0, nj, allocator)
	defer delete(bj_idx)
	for qi in 0..<nq_total do if !imp.queries[qi].is_abstention_probe do append(&bj_idx, qi)
	for i in 1..<len(bj_idx) {
		j := i
		for j > 0 && ms_ag[bj_idx[j]].rbo_top20 < ms_ag[bj_idx[j - 1]].rbo_top20 {
			bj_idx[j], bj_idx[j - 1] = bj_idx[j - 1], bj_idx[j]
			j -= 1
		}
	}
	for bi in 0..<min(4, len(bj_idx)) {
		qi := bj_idx[bi]
		rbo_v := ms_ag[qi].rbo_top20
		comb_v := 0.5 * rbo_v + 0.5 * j_profs[qi].v_conf
		out.multispace.bottom_judged[out.multispace.bottom_judged_cnt] = A011_MultiSpace_Probe{
			query_id      = strings.clone(imp.queries[qi].id, allocator),
			is_abstention = false,
			jaccard_top10 = ms_ag[qi].jaccard_top10,
			overlap_top20 = ms_ag[qi].overlap_top20,
			rbo_top20     = rbo_v,
			jina_v_conf   = j_profs[qi].v_conf,
			comb_score    = comb_v,
			abstain_rbo   = rbo_v < rbo_hat_all,
			abstain_comb  = comb_v < comb_hat_all,
		}
		out.multispace.bottom_judged_cnt += 1
	}

	// 6. Rank-Space Dwell RRF Closure (1-hop H0-SCALE + 32-pair real masked-edge 2-hop suite!).
	dir_edges := make([dynamic]Lawvere_Edge, 0, len(imp.index.edges) * 2, allocator)
	defer delete(dir_edges)
	for edge in imp.index.edges {
		if edge.src == edge.dst do continue
		append(&dir_edges, Lawvere_Edge{from = edge.src, to = edge.dst, forward_cost = 1, undo_cost = 1, valid_from_tick = 0, next_change_tick = max(u64), transition_class = u32(edge.kind), active = true})
		if edge.kind == .Entity_Mention {
			append(&dir_edges, Lawvere_Edge{from = edge.dst, to = edge.src, forward_cost = 1, undo_cost = 1, valid_from_tick = 0, next_change_tick = max(u64), transition_class = u32(edge.kind), active = true})
		}
	}
	node_labels := make([]string, len(imp.index.nodes), allocator)
	defer delete(node_labels, allocator)
	for n, i in imp.index.nodes do node_labels[i] = n.entity_label
	csr, ok_csr := active_csr_build(u32(len(imp.index.nodes)), dir_edges[:], BASE_EDGE_SCALE, allocator)
	if !ok_csr { out.failure_stage = 11; return }
	defer active_csr_destroy(&csr)

	ov_pass := new(Active_Metric_Overlay, allocator)
	ov_opt := new(Active_Metric_Overlay, allocator)
	defer { overlay_destroy(ov_pass); free(ov_pass, allocator); overlay_destroy(ov_opt); free(ov_opt, allocator) }
	pass_field, opt_field: Optical_Field_Result
	defer { optical_field_destroy(&pass_field); optical_field_destroy(&opt_field) }
	if !compute_optical_field(br_jina, csr.vertex_count, csr.edges, node_labels, .Flat_Passive, ov_pass, &pass_field, OPTICAL_DEFAULT_W, OPTICAL_DEFAULT_DELTA_MAX, allocator) ||
	   !compute_optical_field(br_jina, csr.vertex_count, csr.edges, node_labels, .Optical_Active, ov_opt, &opt_field, OPTICAL_DEFAULT_W, OPTICAL_DEFAULT_DELTA_MAX, allocator) {
		out.failure_stage = 12; return
	}
	lens_c := new(Optical_Lens_Centroids, allocator)
	defer { optical_lens_centroids_destroy(lens_c); free(lens_c, allocator) }
	if !optical_lens_centroids_build(br_jina, &csr, &opt_field, lens_c, allocator) { out.failure_stage = 13; return }

	q_ws := new(Active_Query_Workspace, allocator)
	wf_ws := new(Wavefront_Workspace, allocator)
	bidi_ws := new(Bidirectional_Workspace, allocator)
	wc_pass := new(Wavefront_Cache, allocator)
	wc_opt := new(Wavefront_Cache, allocator)
	defer {
		active_query_ws_destroy(q_ws); free(q_ws, allocator)
		wavefront_ws_destroy(wf_ws); free(wf_ws, allocator)
		bidi_ws_destroy(bidi_ws); free(bidi_ws, allocator)
		wavefront_cache_destroy(wc_pass); free(wc_pass, allocator)
		wavefront_cache_destroy(wc_opt); free(wc_opt, allocator)
	}
	if !active_query_ws_init(q_ws, csr.vertex_count, len(dir_edges), allocator) ||
	   !wavefront_ws_init(wf_ws, csr.vertex_count, len(dir_edges), 0, allocator) ||
	   !bidi_ws_init(bidi_ws, csr.vertex_count, len(dir_edges), allocator) ||
	   !wavefront_cache_build(wc_pass, &csr, ov_pass, ov_pass.well_nodes[:ov_pass.well_count], nil, 0, 1, wf_ws, allocator) ||
	   !wavefront_cache_build(wc_opt, &csr, ov_opt, ov_opt.well_nodes[:ov_opt.well_count], nil, 0, 1, wf_ws, allocator) {
		out.failure_stage = 14; return
	}

	dr := &out.dwell_rrf
	cfg_bal := Branch_Mode_Config{
		name = "a011_bal",
		direct_alpha_flux = 0.14, direct_alpha_well = 0.07, direct_alpha_recip = 0.06,
		dwell_alpha_flux = 0.25, dwell_alpha_well = 0.14, dwell_alpha_recip = 0.10, dwell_alpha_graph = 0.20,
		theta_relay_floor = OPT_ROUTER_RELAY_FLOOR, theta_vac_fallback = 0.40,
		temperature = RDR_TEMPERATURE, use_relay_coherence = true, lock_direct_top3 = true,
	}
	th_rank := th_all
	th_rank.v_conf_vac_hat = -1.0; th_rank.z_vac_hat = -100.0; th_rank.c0_vac_hat = -100.0; th_rank.r_cloud_vac_hat = -1.0

	cand_ids: [RDR_MAX_CANDIDATES]u64
	cand_rows: [RDR_MAX_CANDIDATES]int
	rdr_vecs := make([]f64, RDR_MAX_CANDIDATES * SFQ_DIM, allocator)
	rdr_br := make([]f64, RDR_MAX_CANDIDATES * SFQ_DIM, allocator)
	rdr_coh := make([]bool, RDR_MAX_CANDIDATES, allocator)
	rdr_phi := make([]f64, RDR_MAX_CANDIDATES, allocator)
	rdr_wa := make([]f64, RDR_MAX_CANDIDATES, allocator)
	rdr_rb := make([]f64, RDR_MAX_CANDIDATES, allocator)
	rdr_rc := make([]f64, RDR_MAX_CANDIDATES, allocator)
	rdr_gr := make([]i32, RDR_MAX_CANDIDATES, allocator)
	rdr_rrank := make([]i32, RDR_MAX_CANDIDATES, allocator)
	rrf_sc := make([]f64, RDR_MAX_CANDIDATES, allocator)
	rrf_ord := make([]int, RDR_MAX_CANDIDATES, allocator)
	flux_ord := make([]int, RDR_MAX_CANDIDATES, allocator)
	defer {
		delete(rdr_vecs, allocator); delete(rdr_br, allocator); delete(rdr_coh, allocator)
		delete(rdr_phi, allocator); delete(rdr_wa, allocator); delete(rdr_rb, allocator)
		delete(rdr_rc, allocator); delete(rdr_gr, allocator); delete(rdr_rrank, allocator)
		delete(rrf_sc, allocator); delete(rrf_ord, allocator); delete(flux_ord, allocator)
	}

	// 1-hop H0-SCALE (24 judged): Direct keeps top-3 MRR shield; Dwell uses rank-space RRF!
	sum_mrr, sum_ndcg := 0.0, 0.0
	jc = 0
	for query, qi in imp.queries {
		if query.is_abstention_probe do continue
		m := 0
		for k in 0..<nj do if k != jc { loo_p[m] = judged_profs[k]; m += 1 }
		th_q := router_calibrate_thresholds(loo_p[:m], sc)
		jc += 1

		qj := embed_pfx.vectors[(A006_H0_SPANS + qi) * SFQ_DIM:(A006_H0_SPANS + qi + 1) * SFQ_DIM]
		top10_ids: [10]u64; top10_rows: [10]int; top10_sc: [10]f64
		_, _ = a11_flat_topk_any(exact_j, br_jina.row_ids, br_jina.entity_ids, A006_H0_SPANS, qj, 0, false, top10_ids[:], top10_rows[:], top10_sc[:])
		ares := active_lawvere_search_topk(br_jina, &csr, ov_opt, u32(top10_rows[0]), qj, .Forward, 1, q_ws, wc_opt)
		router_gather_query_lenses(&csr, lens_c, q_ws.query_unit[:], top10_rows[:3], SFQ_DIM, rt_ws)

		c_cnt := 0
		offer_c :: proc(ids: ^[RDR_MAX_CANDIDATES]u64, rows: ^[RDR_MAX_CANDIDATES]int, cnt: ^int, id: u64, row: int) {
			for i in 0..<cnt^ do if ids[i] == id do return
			ids[cnt^] = id; rows[cnt^] = row; cnt^ += 1
		}
		for k in 0..<10 do offer_c(&cand_ids, &cand_rows, &c_cnt, top10_ids[k], top10_rows[k])
		for k in 0..<ares.count do offer_c(&cand_ids, &cand_rows, &c_cnt, ares.ids[k], int(ares.ids[k]))
		for c in 0..<c_cnt {
			sr := cand_rows[c]
			ro := sr * SFQ_DIM
			cv := rdr_vecs[c * SFQ_DIM:(c + 1) * SFQ_DIM]
			for d in 0..<SFQ_DIM do cv[d] = f64(exact_j[ro + d])
			ir := active_bidirectional_interference(&csr, ov_opt, u32(top10_rows[0]), u32(sr), .Forward, 1, bidi_ws, 2000, 2000.0, 4096)
			rdr_phi[c] = (ir.phi_plus.hi + ir.phi_plus.lo) if ir.reachable else 0.0
			rdr_wa[c], rdr_rb[c] = 0.0, 0.0
			rdr_rc[c] = router_candidate_relay_cos(&csr, lens_c, sr, cv, SFQ_DIM, rt_ws)
			gr := i32(-1)
			for k in 0..<ares.count do if ares.ids[k] == cand_ids[c] { gr = i32(k); break }
			rdr_gr[c] = gr
			if ir.reachable && active_build_bridge_vector(br_jina, &csr, bidi_ws, ir.best_cost, 2000, 2000.0, exact_j, rdr_br[c * SFQ_DIM:(c + 1) * SFQ_DIM]) {
				rdr_coh[c] = true
			} else {
				copy(rdr_br[c * SFQ_DIM:(c + 1) * SFQ_DIM], cv); rdr_coh[c] = false
			}
		}
		_, _ = router_route_and_score(q_ws.query_unit[:], cand_ids[:c_cnt], rdr_vecs[:c_cnt * SFQ_DIM], rdr_br[:c_cnt * SFQ_DIM], rdr_coh[:c_cnt], rdr_phi[:c_cnt], rdr_wa[:c_cnt], rdr_rb[:c_cnt], rdr_rc[:c_cnt], rdr_gr[:c_cnt], SFQ_DIM, j_profs[qi], th_q, cfg_bal, rt_ws)
		switch rt_ws.branch {
		case .Direct: dr.h0_direct_judged += 1
		case .Dwell:
			dr.h0_dwell_judged += 1
			for k in 0..<c_cnt do rdr_rrank[rt_ws.out_order[k]] = i32(k)
			dwell_rank_space_rrf(cand_ids[:c_cnt], rdr_gr[:c_cnt], rdr_rrank[:c_cnt], rdr_phi[:c_cnt], rrf_sc[:c_cnt], rt_ws.out_order[:c_cnt], flux_ord[:c_cnt])
		case .Vacuum: dr.h0_vacuum_judged += 1
		}
		first_rr, dcg := 0.0, 0.0
		for gold in query.relevant_span_ids {
			grow, found := imp.builder.span_lookup[gold]
			if !found do continue
			gid := u64(imp.index.nodes[grow].id)
			for k in 0..<min(c_cnt, 10) {
				if cand_ids[rt_ws.out_order[k]] == gid {
					dr.h0_natural_matched_r10 += 1
					rr := 1.0 / f64(k + 1)
					if rr > first_rr do first_rr = rr
					dcg += 1.0 / math.log2(f64(k + 2))
					break
				}
			}
		}
		idcg := 0.0
		for k in 0..<min(len(query.relevant_span_ids), 10) do idcg += 1.0 / math.log2(f64(k + 2))
		sum_mrr += first_rr
		if idcg > 0.0 do sum_ndcg += dcg / idcg
	}
	dr.h0_natural_mrr_at10 = sum_mrr / f64(max(nj, 1))
	dr.h0_natural_ndcg_at10 = sum_ndcg / f64(max(nj, 1))

	// Exact 32-pair real H0-SCALE masked-edge 2-hop lens suite (same deterministic mining as a009/a010!).
	span_n := A006_H0_SPANS
	seed_rows: [A009_MAX_MASKED_PAIRS]int
	target_rows: [A009_MAX_MASKED_PAIRS]int
	shared_counts := make([]u16, span_n, allocator)
	touched := make([]u32, span_n, allocator)
	touch_stamp := make([]u32, span_n, allocator)
	defer { delete(shared_counts, allocator); delete(touched, allocator); delete(touch_stamp, allocator) }
	cur_stamp := u32(0)
	pair_cnt := 0
	top5_ids: [5]u64; top5_rows: [5]int; top5_sc: [5]f64
	top32_ids: [OPT_ROUTER_PROFILE_M]u64; top32_rows: [OPT_ROUTER_PROFILE_M]int; top32_sc: [OPT_ROUTER_PROFILE_M]f64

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
				if touch_stamp[dst] != cur_stamp { touch_stamp[dst] = cur_stamp; shared_counts[dst] = 1; touched[t_cnt] = u32(dst); t_cnt += 1 }
				else { shared_counts[dst] += 1 }
			}
		}
		if t_cnt == 0 do continue
		s_vec := embed_pfx.vectors[s * SFQ_DIM:(s + 1) * SFQ_DIM]
		got5, ok5 := a11_flat_topk_any(exact_j, br_jina.row_ids, br_jina.entity_ids, span_n, s_vec, u64(s), true, top5_ids[:], top5_rows[:], top5_sc[:])
		if !ok5 || got5 < 5 do continue
		best_t, best_sh := -1, u16(1)
		s_doc, s_hd := imp.builder.rows[s].doc_index, imp.builder.rows[s].heading_index
		for ti in 0..<t_cnt {
			cand := int(touched[ti])
			sh := shared_counts[cand]
			if sh < 2 do continue
			if imp.builder.rows[cand].doc_index == s_doc && imp.builder.rows[cand].heading_index == s_hd do continue
			if a11_has_direct_span_edge(&csr, u32(s), u32(cand)) do continue
			in_top5 := false
			for k in 0..<5 do if top5_rows[k] == cand { in_top5 = true; break }
			if in_top5 do continue
			if sh > best_sh || (sh == best_sh && (best_t < 0 || cand < best_t)) { best_sh = sh; best_t = cand }
		}
		if best_t < 0 do continue
		seed_rows[pair_cnt] = s; target_rows[pair_cnt] = best_t; pair_cnt += 1
	}

	dr.masked_pair_count = u32(pair_cnt)
	for pi in 0..<pair_cnt {
		s := seed_rows[pi]
		tgt := u64(target_rows[pi])
		s_vec := embed_pfx.vectors[s * SFQ_DIM:(s + 1) * SFQ_DIM]
		got32, _ := a11_flat_topk_any(exact_j, br_jina.row_ids, br_jina.entity_ids, span_n, s_vec, u64(s), true, top32_ids[:], top32_rows[:], top32_sc[:])
		for k in 0..<10 do if top32_ids[k] == tgt { dr.masked_dense_r10 += 1; break }

		ar_pass := active_lawvere_search_topk(br_jina, &csr, ov_pass, u32(s), s_vec, .Forward, 1, q_ws, wc_pass)
		rp := 0
		for k in 0..<ar_pass.count {
			if ar_pass.ids[k] == u64(s) do continue
			rp += 1
			if ar_pass.ids[k] == tgt && rp <= 10 { dr.masked_passive_r10 += 1; break }
		}
		ar_opt := active_lawvere_search_topk(br_jina, &csr, ov_opt, u32(s), s_vec, .Forward, 1, q_ws, wc_opt)
		ro_g := 0
		for k in 0..<ar_opt.count {
			if ar_opt.ids[k] == u64(s) do continue
			ro_g += 1
			if ar_opt.ids[k] == tgt && ro_g <= 10 { dr.masked_opt_graph_r10 += 1; break }
		}
		for r in 0..<got32 {
			off := top32_rows[r] * SFQ_DIM
			for d in 0..<SFQ_DIM do prof_vecs[r * SFQ_DIM + d] = f64(exact_j[off + d])
		}
		prof := router_compute_profile(q_ws.query_unit[:], br_jina.mean, prof_vecs, got32, SFQ_DIM, rt_ws)
		router_gather_query_lenses(&csr, lens_c, q_ws.query_unit[:], top32_rows[:3], SFQ_DIM, rt_ws)

		c_cnt := 0
		offer_m :: proc(ids: ^[RDR_MAX_CANDIDATES]u64, rows: ^[RDR_MAX_CANDIDATES]int, cnt: ^int, id: u64, row: int) {
			for i in 0..<cnt^ do if ids[i] == id do return
			ids[cnt^] = id; rows[cnt^] = row; cnt^ += 1
		}
		for k in 0..<10 do offer_m(&cand_ids, &cand_rows, &c_cnt, top32_ids[k], top32_rows[k])
		for k in 0..<ar_opt.count {
			if ar_opt.ids[k] == u64(s) do continue
			offer_m(&cand_ids, &cand_rows, &c_cnt, ar_opt.ids[k], int(ar_opt.ids[k]))
		}
		for c in 0..<c_cnt {
			sr := cand_rows[c]
			off := sr * SFQ_DIM
			cv := rdr_vecs[c * SFQ_DIM:(c + 1) * SFQ_DIM]
			for d in 0..<SFQ_DIM do cv[d] = f64(exact_j[off + d])
			ir := active_bidirectional_interference(&csr, ov_opt, u32(s), u32(sr), .Forward, 1, bidi_ws, 2000, 2000.0, 4096)
			rdr_phi[c] = (ir.phi_plus.hi + ir.phi_plus.lo) if ir.reachable else 0.0
			rdr_wa[c], rdr_rb[c] = 0.0, 0.0
			rdr_rc[c] = router_candidate_relay_cos(&csr, lens_c, sr, cv, SFQ_DIM, rt_ws)
			gr := i32(-1)
			rg := 0
			for k in 0..<ar_opt.count {
				if ar_opt.ids[k] == u64(s) do continue
				if ar_opt.ids[k] == cand_ids[c] { gr = i32(rg); break }
				rg += 1
			}
			rdr_gr[c] = gr
			if ir.reachable && active_build_bridge_vector(br_jina, &csr, bidi_ws, ir.best_cost, 2000, 2000.0, exact_j, rdr_br[c * SFQ_DIM:(c + 1) * SFQ_DIM]) {
				rdr_coh[c] = true
			} else {
				copy(rdr_br[c * SFQ_DIM:(c + 1) * SFQ_DIM], cv); rdr_coh[c] = false
			}
		}

		// (a) Natural 3-Branch routing with Dwell RRF.
		_, _ = router_route_and_score(q_ws.query_unit[:], cand_ids[:c_cnt], rdr_vecs[:c_cnt * SFQ_DIM], rdr_br[:c_cnt * SFQ_DIM], rdr_coh[:c_cnt], rdr_phi[:c_cnt], rdr_wa[:c_cnt], rdr_rb[:c_cnt], rdr_rc[:c_cnt], rdr_gr[:c_cnt], SFQ_DIM, prof, th_rank, cfg_bal, rt_ws)
		if rt_ws.branch == .Dwell {
			for k in 0..<c_cnt do rdr_rrank[rt_ws.out_order[k]] = i32(k)
			dwell_rank_space_rrf(cand_ids[:c_cnt], rdr_gr[:c_cnt], rdr_rrank[:c_cnt], rdr_phi[:c_cnt], rrf_sc[:c_cnt], rt_ws.out_order[:c_cnt], flux_ord[:c_cnt])
		}
		for k in 0..<min(c_cnt, 10) {
			if cand_ids[rt_ws.out_order[k]] == tgt {
				if k < 5 do dr.masked_natural_rrf_r5 += 1
				dr.masked_natural_rrf_r10 += 1
				dr.masked_natural_rrf_mrr10 += 1.0 / f64(k + 1)
				break
			}
		}

		// (b) Explicit multi-hop Dwell RRF mode (force Dwell profile on all 32 pairs).
		prof_dwell := prof
		prof_dwell.z_peak = th_rank.z_direct_hat - 0.5
		_, _ = router_route_and_score(q_ws.query_unit[:], cand_ids[:c_cnt], rdr_vecs[:c_cnt * SFQ_DIM], rdr_br[:c_cnt * SFQ_DIM], rdr_coh[:c_cnt], rdr_phi[:c_cnt], rdr_wa[:c_cnt], rdr_rb[:c_cnt], rdr_rc[:c_cnt], rdr_gr[:c_cnt], SFQ_DIM, prof_dwell, th_rank, cfg_bal, rt_ws)
		for k in 0..<c_cnt do rdr_rrank[rt_ws.out_order[k]] = i32(k)
		dwell_rank_space_rrf(cand_ids[:c_cnt], rdr_gr[:c_cnt], rdr_rrank[:c_cnt], rdr_phi[:c_cnt], rrf_sc[:c_cnt], rrf_ord[:c_cnt], flux_ord[:c_cnt])
		for k in 0..<min(c_cnt, 10) {
			if cand_ids[rrf_ord[k]] == tgt {
				if k < 5 do dr.masked_explicit_rrf_r5 += 1
				dr.masked_explicit_rrf_r10 += 1
				dr.masked_explicit_rrf_mrr10 += 1.0 / f64(k + 1)
				break
			}
		}
	}
	if pair_cnt > 0 {
		dr.masked_natural_rrf_mrr10 /= f64(pair_cnt)
		dr.masked_explicit_rrf_mrr10 /= f64(pair_cnt)
	}

	out.seconds_total = time.duration_seconds(time.tick_since(t_all))
	out.status = true
}

package main

// Gate K3-Real (v1.3 / a018): Side-by-Side v1.2 vs. v1.3 Graded-Relevance Shootout + Paired Bootstrap CIs
// Evaluates identical unigram tokenization & locked w = [4.0, 2.0, 1.5, 1.0] across:
//   1. NEON S01 (150 docs, 40 queries, 6,000 frozen judgments)
//   2. Gate 4 V02 R2.3 (200 docs, 56 corpus-present queries excluding Q24, Q27, Q52, Q53)
//   3. GEN-00 v02 exposed packets (ordinary_dev_v02, transfer_dev_v02, diagnostic_ge_v02; observable queries)
// Plus quarantined DIAGNOSTIC_ONLY sensitivity rows (DIAG_ib_delta_0p00, DIAG_mlm_gamma_4p0).

import "core:encoding/json"
import "core:fmt"
import "core:math"
import "core:os"
import "core:slice"
import "core:strings"
import sy "../src"

BOOTSTRAP_RESAMPLES :: 10_000
BOOTSTRAP_SEED      :: u64(0x57AE_B007_57A9_1337)

K3R_NUM_PRIMARY :: 13 // 3 Opponents + 5 v1.2 + 5 v1.3

@(private)
Real_Doc_Json :: struct {
	doc_id:      string,
	title:       string,
	origin_path: string,
	text:        string,
}

@(private)
Real_Corpus_Json :: struct {
	docs: []Real_Doc_Json,
}

@(private)
S01_Query_Json :: struct {
	query_id:   string,
	query_text: string,
}

@(private)
S01_Queries_Json :: struct {
	queries: []S01_Query_Json,
}

@(private)
R23_Queries_Json :: struct {
	questions: []S01_Query_Json,
}

@(private)
Real_Qrel_Json :: struct {
	query_id: string,
	doc_id:   string,
	grade:    f64,
}

@(private)
S01_Qrels_Json :: struct {
	judgments: []Real_Qrel_Json,
}

@(private)
R23_Qrels_Json :: struct {
	qrels: []Real_Qrel_Json,
}

// GEN-00 v02 packet schemas
@(private)
Gen00_Allowlist_Entry :: struct {
	packet_id:       string,
	split_label:     string,
	path:            string,
	exposure_status: string,
}

@(private)
Gen00_Allowlist_Json :: struct {
	packets: []Gen00_Allowlist_Entry,
}

@(private)
Gen00_Passage_Json :: struct {
	id:    u32,
	title: string,
	text:  string,
}

@(private)
Gen00_Witness_Json :: struct {
	passage_id: u32,
}

@(private)
Gen00_Query_Json :: struct {
	query_id:             string,
	sub_type:             string,
	text:                 string,
	witness_alternatives: [][]Gen00_Witness_Json,
}

@(private)
Gen00_Packet_Json :: struct {
	packet_id: string,
	passages:  []Gen00_Passage_Json,
	queries:   []Gen00_Query_Json,
}

@(private)
Bootstrap_Pair :: struct {
	v13_arm:         string,
	opp_arm:         string,
	wins:            int,
	ties:            int,
	losses:          int,
	delta_ndcg10:    f64,
	ndcg_ci95_lo:    f64,
	ndcg_ci95_hi:    f64,
	delta_recall10:  f64,
	rec_ci95_lo:     f64,
	rec_ci95_hi:     f64,
}

@(private)
k3r_primary_name :: proc(i: int) -> string {
	names := [K3R_NUM_PRIMARY]string{
		"Opp0_BM25F_Collapsed",
		"Opp1_BM25F_Zaragoza",
		"Opp2_BM25F_Plus",
		"V12_O_SLGD_F_Plus",
		"V12_ZF_SPL_F_Plus",
		"V12_O_ZFX",
		"V12_O_LXQ_Plus",
		"V12_ZF_BXQ_Plus",
		"V13_O_SLGD_F_Plus",
		"V13_ZF_SPL_F_Plus",
		"V13_O_ZFX",
		"V13_O_LXQ_Plus",
		"V13_ZF_BXQ_Plus",
	}
	return names[i]
}

@(private)
v13_scorer_short_name :: proc(i: int) -> string {
	names := [5]string{"O_SLGD_F_Plus", "ZF_SPL_F_Plus", "O_ZFX", "O_LXQ_Plus", "ZF_BXQ_Plus"}
	return names[i]
}

@(private)
is_tok_byte :: #force_inline proc "contextless" (b: u8) -> bool {
	return (b >= 'a' && b <= 'z') ||
		(b >= 'A' && b <= 'Z') ||
		(b >= '0' && b <= '9') ||
		b == '_' ||
		b >= 0x80
}

@(private)
tokenize_field :: proc(
	text:      string,
	field_idx: int,
	term_map:  ^map[string]u32,
	term_list: ^[dynamic]string,
	doc_tf:    ^map[u32][sy.MAX_FIELDS]u16,
	scratch:   ^[dynamic]u8,
) -> u32 {
	n := len(text)
	i := 0
	tok_count: u32 = 0
	for i < n {
		for i < n && !is_tok_byte(text[i]) {
			i += 1
		}
		if i >= n do break
		clear(scratch)
		for i < n && is_tok_byte(text[i]) {
			b := text[i]
			if b >= 'A' && b <= 'Z' {
				b += 32
			}
			append(scratch, b)
			i += 1
		}
		if len(scratch) == 0 do continue
		tok_str := string(scratch[:])
		tid, ok := term_map^[tok_str]
		if !ok {
			tid = u32(len(term_list^))
			owned := strings.clone(tok_str)
			append(term_list, owned)
			term_map^[owned] = tid
		}
		cur := doc_tf^[tid]
		if cur[field_idx] < max(u16) {
			cur[field_idx] += 1
		}
		doc_tf^[tid] = cur
		tok_count += 1
	}
	return tok_count
}

@(private)
tokenize_query :: proc(
	text:     string,
	term_map: ^map[string]u32,
	scratch:  ^[dynamic]u8,
	out:      ^[dynamic]sy.Query_Term,
) {
	clear(out)
	n := len(text)
	i := 0
	for i < n {
		for i < n && !is_tok_byte(text[i]) {
			i += 1
		}
		if i >= n do break
		clear(scratch)
		for i < n && is_tok_byte(text[i]) {
			b := text[i]
			if b >= 'A' && b <= 'Z' {
				b += 32
			}
			append(scratch, b)
			i += 1
		}
		if len(scratch) == 0 do continue
		tok_str := string(scratch[:])
		tid, ok := term_map^[tok_str]
		if !ok do continue

		merged := false
		for &qt in out^ {
			if qt.term_id == tid {
				qt.q_weight += 1.0
				merged = true
				break
			}
		}
		if !merged && len(out^) < sy.MAX_QUERY_TERMS {
			append(out, sy.Query_Term{term_id = tid, q_weight = 1.0})
		}
	}
}

@(private)
fnv1a_hash64 :: proc "contextless" (s: string) -> u64 {
	h: u64 = 14695981039346656037
	for i in 0 ..< len(s) {
		h ~= u64(s[i])
		h *= 1099511628211
	}
	if h == 0 do h = 1
	return h
}

@(private)
compute_paired_bootstrap :: proc(
	v13_ndcg: []f64, opp_ndcg: []f64,
	v13_rec:  []f64, opp_rec:  []f64,
	v13_name: string, opp_name: string,
	seed:     u64,
) -> Bootstrap_Pair {
	n := len(v13_ndcg)
	bp := Bootstrap_Pair{v13_arm = v13_name, opp_arm = opp_name}
	if n == 0 do return bp

	d_ndcg := make([]f64, n, context.temp_allocator)
	d_rec  := make([]f64, n, context.temp_allocator)
	sum_nd: f64 = 0.0
	sum_rc: f64 = 0.0
	for i in 0 ..< n {
		dn := v13_ndcg[i] - opp_ndcg[i]
		dr := v13_rec[i] - opp_rec[i]
		d_ndcg[i] = dn
		d_rec[i] = dr
		sum_nd += dn
		sum_rc += dr
		if dn > 1.0e-9 {
			bp.wins += 1
		} else if dn < -1.0e-9 {
			bp.losses += 1
		} else {
			bp.ties += 1
		}
	}
	bp.delta_ndcg10 = sum_nd / f64(n)
	bp.delta_recall10 = sum_rc / f64(n)

	boot_nd := make([]f64, BOOTSTRAP_RESAMPLES)
	boot_rc := make([]f64, BOOTSTRAP_RESAMPLES)
	defer { delete(boot_nd); delete(boot_rc) }

	rng := seed
	n_u64 := u64(n)
	inv_n := 1.0 / f64(n)
	for r in 0 ..< BOOTSTRAP_RESAMPLES {
		acc_n: f64 = 0.0
		acc_r: f64 = 0.0
		for _ in 0 ..< n {
			idx := int(xorshift64(&rng) % n_u64)
			acc_n += d_ndcg[idx]
			acc_r += d_rec[idx]
		}
		boot_nd[r] = acc_n * inv_n
		boot_rc[r] = acc_r * inv_n
	}
	slice.sort(boot_nd)
	slice.sort(boot_rc)
	bp.ndcg_ci95_lo = boot_nd[int(f64(BOOTSTRAP_RESAMPLES) * 0.025)]
	bp.ndcg_ci95_hi = boot_nd[int(f64(BOOTSTRAP_RESAMPLES) * 0.975)]
	bp.rec_ci95_lo  = boot_rc[int(f64(BOOTSTRAP_RESAMPLES) * 0.025)]
	bp.rec_ci95_hi  = boot_rc[int(f64(BOOTSTRAP_RESAMPLES) * 0.975)]
	return bp
}

@(private)
Dataset_Eval_Result :: struct {
	n_docs:        int,
	total_queries: int,
	n_queries:     int,
	primary:       [K3R_NUM_PRIMARY]Regime_Metrics,
	bootstraps:    [10]Bootstrap_Pair, // 5 v1.3 arms x (Opp1, Opp2)
	diag_d000:     [5]Regime_Metrics,  // DIAGNOSTIC_ONLY: ib_delta = 0.00
	diag_g400:     [5]Regime_Metrics,  // DIAGNOSTIC_ONLY: mlm_gamma_dir = 4.0
}

@(private)
eval_real_dataset_v13 :: proc(
	docs_in:           []Real_Doc_Json,
	queries_in:        []S01_Query_Json,
	qrels_in:          []Real_Qrel_Json,
	exclude_ids:       map[string]struct{},
	filter_unobs_zero: bool,
	run_diagnostics:   bool,
) -> (res: Dataset_Eval_Result) {
	n_docs := len(docs_in)
	res.n_docs = n_docs
	res.total_queries = len(queries_in)

	doc_id_map := make(map[string]u32, n_docs * 2)
	defer delete(doc_id_map)

	term_map := make(map[string]u32, 8192)
	term_list := make([dynamic]string, 0, 8192)
	defer {
		delete(term_map)
		for s in term_list do delete(s)
		delete(term_list)
	}

	raw_docs := make([]sy.Raw_Doc, n_docs)
	defer delete(raw_docs)

	doc_tfs := make([]map[u32][sy.MAX_FIELDS]u16, n_docs)
	defer {
		for &m in doc_tfs do delete(m)
		delete(doc_tfs)
	}

	tok_scratch := make([dynamic]u8, 0, 128)
	defer delete(tok_scratch)

	for d, di in docs_in {
		doc_id_map[d.doc_id] = u32(di)
		doc_tfs[di] = make(map[u32][sy.MAX_FIELDS]u16, 128)
		fl0 := tokenize_field(d.title, 0, &term_map, &term_list, &doc_tfs[di], &tok_scratch)
		fl2 := tokenize_field(d.origin_path, 2, &term_map, &term_list, &doc_tfs[di], &tok_scratch)
		fl3 := tokenize_field(d.text, 3, &term_map, &term_list, &doc_tfs[di], &tok_scratch)
		raw_docs[di] = sy.Raw_Doc{
			ext_doc_id = u32(di),
			acl_mask   = 1,
			field_len  = {fl0, 0, fl2, fl3},
		}
	}

	n_terms := len(term_list)
	post_lists := make([][dynamic]sy.Raw_Posting, n_terms)
	defer {
		for &pl in post_lists do delete(pl)
		delete(post_lists)
	}
	for di in 0 ..< n_docs {
		for tid, tf_arr in doc_tfs[di] {
			append(&post_lists[tid], sy.Raw_Posting{ext_doc_id = u32(di), tf = tf_arr})
		}
	}

	raw_terms := make([]sy.Raw_Term_Input, n_terms)
	defer delete(raw_terms)
	for ti in 0 ..< n_terms {
		raw_terms[ti] = sy.Raw_Term_Input{
			term_hash = fnv1a_hash64(term_list[ti]),
			postings  = post_lists[ti][:],
		}
	}

	// Build qrel lookup per query_id first
	qrel_by_qid := make(map[string]map[u32]f64, len(queries_in) * 2)
	defer {
		for _, &m in qrel_by_qid do delete(m)
		delete(qrel_by_qid)
	}
	for qr in qrels_in {
		if qr.grade <= 0 do continue
		di, ok_d := doc_id_map[qr.doc_id]
		if !ok_d do continue
		if !(qr.query_id in qrel_by_qid) {
			qrel_by_qid[qr.query_id] = make(map[u32]f64, 8)
		}
		m := &qrel_by_qid[qr.query_id]
		if prev, has := m^[di]; !has || qr.grade > prev {
			m^[di] = qr.grade
		}
	}

	qbuf := make([dynamic]sy.Query_Term, 0, sy.MAX_QUERY_TERMS)
	defer delete(qbuf)

	q_tokenized := make([dynamic][]sy.Query_Term, 0, len(queries_in))
	rels := make([dynamic]map[u32]f64, 0, len(queries_in))
	defer {
		for qt in q_tokenized do delete(qt)
		delete(q_tokenized)
		delete(rels)
	}

	for q in queries_in {
		if exclude_ids != nil && (q.query_id in exclude_ids) {
			continue
		}
		rmap, has_rel := qrel_by_qid[q.query_id]
		if !has_rel || len(rmap) == 0 do continue

		tokenize_query(q.query_text, &term_map, &tok_scratch, &qbuf)
		if filter_unobs_zero {
			if len(qbuf) == 0 do continue
			has_overlap := false
			for did, _ in rmap {
				for qt in qbuf {
					if qt.term_id in doc_tfs[did] {
						has_overlap = true
						break
					}
				}
				if has_overlap do break
			}
			if !has_overlap do continue
		}
		qt_copy := make([]sy.Query_Term, len(qbuf))
		copy(qt_copy, qbuf[:])
		append(&q_tokenized, qt_copy)
		append(&rels, rmap)
	}
	n_queries := len(q_tokenized)
	res.n_queries = n_queries
	if n_queries == 0 do return

	weights := [sy.MAX_FIELDS]f32{4.0, 2.0, 1.5, 1.0}
	o_idx := opp_build_index(raw_docs, raw_terms, weights)
	defer opp_index_destroy(&o_idx)
	idx_v12 := sy.syve_build_index(raw_docs, raw_terms, weights, .ZF_BXQ_Plus, sy.DEFAULT_INDEX_CONFIG_V12)
	defer sy.syve_index_destroy(&idx_v12)
	idx_v13 := sy.syve_build_index(raw_docs, raw_terms, weights, .ZF_BXQ_Plus, sy.DEFAULT_INDEX_CONFIG_V13)
	defer sy.syve_index_destroy(&idx_v13)

	ws := sy.workspace_init(u32(n_docs), sy.MAX_QUERY_TERMS)
	defer sy.workspace_destroy(&ws)
	hits := make([dynamic]sy.Scored_Hit, 0, 32)
	defer delete(hits)
	empty_decoys := make(map[u32]struct{})
	defer delete(empty_decoys)

	// Per-query metric storage for paired bootstrap
	per_q_ndcg := make([][K3R_NUM_PRIMARY]f64, n_queries)
	per_q_rec  := make([][K3R_NUM_PRIMARY]f64, n_queries)
	defer { delete(per_q_ndcg); delete(per_q_rec) }

	// Arms 0..2: BM25F opponents
	opps := [3]Opponent_Kind{.Opp_BM25F_Collapsed, .Opp_BM25F_Zaragoza, .Opp_BM25F_Plus}
	for opp, oi in opps {
		for qi in 0 ..< n_queries {
			opp_search(&o_idx, &ws, q_tokenized[qi], 1, 10, opp, &hits)
			nd, rc, mr, _ := eval_ranked_list(hits[:], rels[qi], empty_decoys, 10)
			per_q_ndcg[qi][oi] = nd
			per_q_rec[qi][oi] = rc
			res.primary[oi].ndcg10 += nd / f64(n_queries)
			res.primary[oi].recall10 += rc / f64(n_queries)
			res.primary[oi].mrr10 += mr / f64(n_queries)
		}
	}

	v_arms := [5]sy.Scorer_Kind{.O_SLGD_F_Plus, .ZF_SPL_F_Plus, .O_ZFX, .O_LXQ_Plus, .ZF_BXQ_Plus}

	// Arms 3..7: v1.2 (0.50, 1.2, 1.5)
	for sc, ci in v_arms {
		sy.syve_retune_scorer(&idx_v12, sc)
		slot := 3 + ci
		for qi in 0 ..< n_queries {
			_ = sy.syve_search(&idx_v12, &ws, q_tokenized[qi], 1, 10, sc, .Exhaustive_TAAT, &hits)
			nd, rc, mr, _ := eval_ranked_list(hits[:], rels[qi], empty_decoys, 10)
			per_q_ndcg[qi][slot] = nd
			per_q_rec[qi][slot] = rc
			res.primary[slot].ndcg10 += nd / f64(n_queries)
			res.primary[slot].recall10 += rc / f64(n_queries)
			res.primary[slot].mrr10 += mr / f64(n_queries)
		}
	}

	// Arms 8..12: v1.3 (0.10, 1.0, 1.5)
	for sc, ci in v_arms {
		sy.syve_retune_scorer(&idx_v13, sc)
		slot := 8 + ci
		for qi in 0 ..< n_queries {
			_ = sy.syve_search(&idx_v13, &ws, q_tokenized[qi], 1, 10, sc, .Exhaustive_TAAT, &hits)
			nd, rc, mr, _ := eval_ranked_list(hits[:], rels[qi], empty_decoys, 10)
			per_q_ndcg[qi][slot] = nd
			per_q_rec[qi][slot] = rc
			res.primary[slot].ndcg10 += nd / f64(n_queries)
			res.primary[slot].recall10 += rc / f64(n_queries)
			res.primary[slot].mrr10 += mr / f64(n_queries)
		}
	}

	// Compute 10,000-resample paired bootstrap CIs for all 5 v1.3 arms vs Opp1 and Opp2
	a_nd := make([]f64, n_queries)
	b_nd := make([]f64, n_queries)
	a_rc := make([]f64, n_queries)
	b_rc := make([]f64, n_queries)
	defer { delete(a_nd); delete(b_nd); delete(a_rc); delete(b_rc) }

	b_idx := 0
	for ci in 0 ..< 5 {
		v_slot := 8 + ci
		for qi in 0 ..< n_queries {
			a_nd[qi] = per_q_ndcg[qi][v_slot]
			a_rc[qi] = per_q_rec[qi][v_slot]
		}
		for opp_slot in ([2]int{1, 2}) {
			for qi in 0 ..< n_queries {
				b_nd[qi] = per_q_ndcg[qi][opp_slot]
				b_rc[qi] = per_q_rec[qi][opp_slot]
			}
			seed := BOOTSTRAP_SEED ~ (u64(b_idx + 1) * 0x9E37_79B9_7F4A_7C15)
			res.bootstraps[b_idx] = compute_paired_bootstrap(a_nd, b_nd, a_rc, b_rc, k3r_primary_name(v_slot), k3r_primary_name(opp_slot), seed)
			b_idx += 1
		}
	}

	// Quarantined DIAGNOSTIC_ONLY sensitivity rows
	if run_diagnostics {
		cfg_d000 := sy.Index_Config{ib_delta = 0.00, ib_c = 1.0, zfspl_k0 = 1.0, mlm_gamma_dir = 1.5}
		cfg_g400 := sy.Index_Config{ib_delta = 0.10, ib_c = 1.0, zfspl_k0 = 1.0, mlm_gamma_dir = 4.0}
		idx_d000 := sy.syve_build_index(raw_docs, raw_terms, weights, .ZF_BXQ_Plus, cfg_d000)
		defer sy.syve_index_destroy(&idx_d000)
		idx_g400 := sy.syve_build_index(raw_docs, raw_terms, weights, .ZF_BXQ_Plus, cfg_g400)
		defer sy.syve_index_destroy(&idx_g400)

		for sc, ci in v_arms {
			sy.syve_retune_scorer(&idx_d000, sc)
			sy.syve_retune_scorer(&idx_g400, sc)
			for qi in 0 ..< n_queries {
				_ = sy.syve_search(&idx_d000, &ws, q_tokenized[qi], 1, 10, sc, .Exhaustive_TAAT, &hits)
				nd0, rc0, mr0, _ := eval_ranked_list(hits[:], rels[qi], empty_decoys, 10)
				res.diag_d000[ci].ndcg10 += nd0 / f64(n_queries)
				res.diag_d000[ci].recall10 += rc0 / f64(n_queries)
				res.diag_d000[ci].mrr10 += mr0 / f64(n_queries)

				_ = sy.syve_search(&idx_g400, &ws, q_tokenized[qi], 1, 10, sc, .Exhaustive_TAAT, &hits)
				nd4, rc4, mr4, _ := eval_ranked_list(hits[:], rels[qi], empty_decoys, 10)
				res.diag_g400[ci].ndcg10 += nd4 / f64(n_queries)
				res.diag_g400[ci].recall10 += rc4 / f64(n_queries)
				res.diag_g400[ci].mrr10 += mr4 / f64(n_queries)
			}
		}
	}
	return
}

@(private)
print_eval_suite_json :: proc(name: string, ev: ^Dataset_Eval_Result, has_diag: bool, tail: string) {
	fmt.printf("  {{\"suite\":\"%s\",\"docs\":%d,\"total_queries\":%d,\"queries\":%d,\"weights\":[4.0,2.0,1.5,1.0],\"bootstrap_resamples\":%d,\"bootstrap_seed\":\"0x%X\",\"arms\":[",
		name, ev.n_docs, ev.total_queries, ev.n_queries, BOOTSTRAP_RESAMPLES, BOOTSTRAP_SEED)
	for a in 0 ..< K3R_NUM_PRIMARY {
		m := ev.primary[a]
		comma := "," if a < K3R_NUM_PRIMARY - 1 else ""
		fmt.printf("{{\"arm\":\"%s\",\"ndcg10\":%.4f,\"recall10\":%.4f,\"mrr10\":%.4f}}%s",
			k3r_primary_name(a), m.ndcg10, m.recall10, m.mrr10, comma)
	}
	fmt.print("],\"paired_bootstrap\":[")
	for bi in 0 ..< 10 {
		b := ev.bootstraps[bi]
		comma := "," if bi < 9 else ""
		fmt.printf("{{\"v13_arm\":\"%s\",\"opp_arm\":\"%s\",\"wins\":%d,\"ties\":%d,\"losses\":%d,\"delta_ndcg10\":%.4f,\"ndcg_ci95\":[%.4f,%.4f],\"delta_recall10\":%.4f,\"recall_ci95\":[%.4f,%.4f]}}%s",
			b.v13_arm, b.opp_arm, b.wins, b.ties, b.losses,
			b.delta_ndcg10, b.ndcg_ci95_lo, b.ndcg_ci95_hi,
			b.delta_recall10, b.rec_ci95_lo, b.rec_ci95_hi, comma)
	}
	fmt.print("]")
	if has_diag {
		fmt.print(",\"diagnostic_only\":{\"DIAG_ib_delta_0p00\":[")
		for ci in 0 ..< 5 {
			m := ev.diag_d000[ci]
			comma := "," if ci < 4 else ""
			fmt.printf("{{\"arm\":\"DIAG_d000_%s\",\"ndcg10\":%.4f,\"recall10\":%.4f,\"mrr10\":%.4f}}%s",
				v13_scorer_short_name(ci), m.ndcg10, m.recall10, m.mrr10, comma)
		}
		fmt.print("],\"DIAG_mlm_gamma_4p0\":[")
		for ci in 0 ..< 5 {
			m := ev.diag_g400[ci]
			comma := "," if ci < 4 else ""
			fmt.printf("{{\"arm\":\"DIAG_g400_%s\",\"ndcg10\":%.4f,\"recall10\":%.4f,\"mrr10\":%.4f}}%s",
				v13_scorer_short_name(ci), m.ndcg10, m.recall10, m.mrr10, comma)
		}
		fmt.print("]}")
	}
	fmt.printf("}}%s\n", tail)
}

@(private)
eval_gen00_packet :: proc(path: string) -> (ev: Dataset_Eval_Result, ok: bool) {
	raw, err := os.read_entire_file(path, context.allocator)
	if err != nil do return ev, false
	defer delete(raw)

	pkt: Gen00_Packet_Json
	if json.unmarshal(raw, &pkt) != nil do return ev, false
	defer { delete(pkt.passages); delete(pkt.queries) }

	docs := make([]Real_Doc_Json, len(pkt.passages))
	id_strs := make([]string, len(pkt.passages))
	defer {
		for s in id_strs do delete(s)
		delete(id_strs)
		delete(docs)
	}
	for p, i in pkt.passages {
		id_strs[i] = fmt.aprintf("%d", p.id)
		docs[i] = Real_Doc_Json{doc_id = id_strs[i], title = p.title, origin_path = "", text = p.text}
	}

	queries := make([]S01_Query_Json, len(pkt.queries))
	qrels := make([dynamic]Real_Qrel_Json, 0, len(pkt.queries) * 2)
	qrel_doc_strs := make([dynamic]string, 0, len(pkt.queries) * 2)
	defer {
		delete(queries)
		delete(qrels)
		for s in qrel_doc_strs do delete(s)
		delete(qrel_doc_strs)
	}
	for q, qi in pkt.queries {
		queries[qi] = S01_Query_Json{query_id = q.query_id, query_text = q.text}
		for alt in q.witness_alternatives {
			for w in alt {
				ds := fmt.aprintf("%d", w.passage_id)
				append(&qrel_doc_strs, ds)
				append(&qrels, Real_Qrel_Json{query_id = q.query_id, doc_id = ds, grade = 1.0})
			}
		}
	}

	ev = eval_real_dataset_v13(docs, queries, qrels[:], nil, true, false)
	return ev, true
}

print_k3_real_report :: proc() {
	// 1. NEON S01
	s01_c_bytes, err1 := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\neon-standalone\\instrument\\s01_exhaustive_corpus.json", context.allocator)
	s01_q_bytes, err2 := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\neon-standalone\\instrument\\s01_exhaustive_queries.json", context.allocator)
	s01_r_bytes, err3 := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\neon-standalone\\instrument\\s01_exhaustive_qrels_frozen.json", context.allocator)
	assert(err1 == nil && err2 == nil && err3 == nil, "Failed to read NEON S01 frozen JSON files")
	defer { delete(s01_c_bytes); delete(s01_q_bytes); delete(s01_r_bytes) }

	s01_c: Real_Corpus_Json
	s01_q: S01_Queries_Json
	s01_r: S01_Qrels_Json
	assert(json.unmarshal(s01_c_bytes, &s01_c) == nil, "S01 corpus JSON unmarshal failed")
	assert(json.unmarshal(s01_q_bytes, &s01_q) == nil, "S01 queries JSON unmarshal failed")
	assert(json.unmarshal(s01_r_bytes, &s01_r) == nil, "S01 qrels JSON unmarshal failed")
	defer { delete(s01_c.docs); delete(s01_q.queries); delete(s01_r.judgments) }

	s01_ev := eval_real_dataset_v13(s01_c.docs, s01_q.queries, s01_r.judgments, nil, false, true)

	// 2. Gate 4 V02 R2.3 (excluding Q24, Q27, Q52, Q53 -> n=56)
	r23_c_bytes, err4 := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\genesis-gen-04\\gen-engine\\gate4-v02\\selection_v02\\G4V2_CORPUS_V01.json", context.allocator)
	r23_q_bytes, err5 := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\genesis-gen-04\\gen-engine\\gate4-v02\\questions_v02\\QUESTION_SET_R23_FROZEN.json", context.allocator)
	r23_r_bytes, err6 := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\genesis-gen-04\\gen-engine\\gate4-v02\\judgments_v02\\FINAL_QRELS_R23.json", context.allocator)
	assert(err4 == nil && err5 == nil && err6 == nil, "Failed to read Gate 4 V02 R2.3 frozen JSON files")
	defer { delete(r23_c_bytes); delete(r23_q_bytes); delete(r23_r_bytes) }

	r23_c: Real_Corpus_Json
	r23_q: R23_Queries_Json
	r23_r: R23_Qrels_Json
	assert(json.unmarshal(r23_c_bytes, &r23_c) == nil, "R23 corpus JSON unmarshal failed")
	assert(json.unmarshal(r23_q_bytes, &r23_q) == nil, "R23 queries JSON unmarshal failed")
	assert(json.unmarshal(r23_r_bytes, &r23_r) == nil, "R23 qrels JSON unmarshal failed")
	defer { delete(r23_c.docs); delete(r23_q.questions); delete(r23_r.qrels) }

	excl := make(map[string]struct{}, 8)
	defer delete(excl)
	excl["Q24"] = {}
	excl["Q27"] = {}
	excl["Q52"] = {}
	excl["Q53"] = {}

	r23_ev := eval_real_dataset_v13(r23_c.docs, r23_q.questions, r23_r.qrels, excl, false, true)

	// 3. Optional GEN-00 v02 exposed packets
	gen00_status := "GEN00_V02_FILES_ABSENT"
	gen00_names := make([dynamic]string)
	gen00_evs   := make([dynamic]Dataset_Eval_Result)
	defer { delete(gen00_names); delete(gen00_evs) }

	allow_bytes, err_al := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\genesis-gen-00\\data\\packet_allowlist_v02.json", context.allocator)
	if err_al == nil {
		defer delete(allow_bytes)
		al: Gen00_Allowlist_Json
		if json.unmarshal(allow_bytes, &al) == nil {
			defer delete(al.packets)
			wanted := [3]string{"ordinary_dev_v02", "transfer_dev_v02", "diagnostic_ge_v02"}
			for w_lbl in wanted {
				for pkt in al.packets {
					if pkt.split_label == w_lbl {
						if ev, ok := eval_gen00_packet(pkt.path); ok {
							append(&gen00_names, pkt.split_label)
							append(&gen00_evs, ev)
						}
						break
					}
				}
			}
			if len(gen00_evs) > 0 {
				gen00_status = "GEN00_V02_EVALUATED"
			}
		}
	}

	// 4. Quarantined DIAGNOSTIC_ONLY sensitivity on K3-Synthetic R2_Long_Prose
	diag_r2_d000 := run_gate_k3_regime_diagnostic(1, sy.Index_Config{ib_delta = 0.00, ib_c = 1.0, zfspl_k0 = 1.0, mlm_gamma_dir = 1.5})
	diag_r2_g400 := run_gate_k3_regime_diagnostic(1, sy.Index_Config{ib_delta = 0.10, ib_c = 1.0, zfspl_k0 = 1.0, mlm_gamma_dir = 4.0})

	fmt.printf("{{\"gen00_v02_status\":\"%s\",\"k3_real_suites\":[\n", gen00_status)
	print_eval_suite_json("NEON_S01_Exhaustive", &s01_ev, true, ",")
	r23_tail := "," if len(gen00_evs) > 0 else ""
	print_eval_suite_json("Gate4_V02_R23", &r23_ev, true, r23_tail)
	for gi in 0 ..< len(gen00_evs) {
		g_tail := "," if gi < len(gen00_evs) - 1 else ""
		print_eval_suite_json(fmt.tprintf("GEN00_V02_%s", gen00_names[gi]), &gen00_evs[gi], false, g_tail)
	}
	fmt.print("],\"diagnostic_only_r2_long_prose\":{\"DIAG_ib_delta_0p00\":[")
	for ci in 0 ..< 5 {
		m := diag_r2_d000[ci]
		comma := "," if ci < 4 else ""
		fmt.printf("{{\"arm\":\"DIAG_d000_%s\",\"ndcg10\":%.4f,\"recall10\":%.4f,\"mrr10\":%.4f,\"decoy_rate\":%.4f}}%s",
			v13_scorer_short_name(ci), m.ndcg10, m.recall10, m.mrr10, m.decoy_rate, comma)
	}
	fmt.print("],\"DIAG_mlm_gamma_4p0\":[")
	for ci in 0 ..< 5 {
		m := diag_r2_g400[ci]
		comma := "," if ci < 4 else ""
		fmt.printf("{{\"arm\":\"DIAG_g400_%s\",\"ndcg10\":%.4f,\"recall10\":%.4f,\"mrr10\":%.4f,\"decoy_rate\":%.4f}}%s",
			v13_scorer_short_name(ci), m.ndcg10, m.recall10, m.mrr10, m.decoy_rate, comma)
	}
	fmt.println("]}}")
}

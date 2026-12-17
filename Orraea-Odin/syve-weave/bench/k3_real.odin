package main

// Gate R2-K3: Real-Corpus Causal Ablation Ladder + 10,000-Resample Paired Bootstrap
// Evaluates R2-0, R2-A, R2-B, R2-C, R2-D (I_ctf control), R2-E (RIDF ablation),
// and quarantined R2-H (alpha-hyphen DIAGNOSTIC_ONLY) over locked Ring 1 V13_O_LXQ_Plus & V13_ZF_BXQ_Plus,
// alongside BM25F Zaragoza & BM25F+ opponents on:
//   1. NEON S01 (150 docs, 40 queries)
//   2. Gate 4 V02 R2.3 (200 docs, 56 corpus-present queries incl. Q43)
//   3. GEN-00 v02 (ordinary_dev_v02, transfer_dev_v02, diagnostic_ge_v02)

import "core:encoding/json"
import "core:fmt"
import "core:math"
import "core:os"
import "core:slice"
import "core:strings"
import sy "../../syve/src"
import sw "../src"

R2_BOOT_RESAMPLES :: 10_000
R2_BOOT_SEED      :: u64(0x2202_B007_57A9_2026)

R2_NUM_ARMS :: 14
// 0: Opp1_BM25F_Zaragoza
// 1: Opp2_BM25F_Plus
// 2: R2_0_OLXQ   (Ring 1 unigram baseline)
// 3: R2_0_ZFBXQ  (Ring 1 unigram baseline)
// 4: R2_A_OLXQ   (OP-02 + COMPOUND_V02 + M04.2b, gamma=1.0)
// 5: R2_A_ZFBXQ
// 6: R2_B_OLXQ   (I_doc linear 0.50, p=1.0)
// 7: R2_B_ZFBXQ
// 8: R2_C_OLXQ   (I_doc quadratic 0.25, p=2.0)
// 9: R2_C_ZFBXQ
// 10: R2_D_OLXQ  (I_ctf control 0.25, p=2.0)
// 11: R2_D_ZFBXQ
// 12: R2_E_OLXQ  (RIDF-tilted I_doc linear 0.50, p=1.0)
// 13: R2_E_ZFBXQ

r2_arm_name :: proc(i: int) -> string {
	names := [R2_NUM_ARMS]string{
		"Opp1_BM25F_Zaragoza",
		"Opp2_BM25F_Plus",
		"R2_0_OLXQ",
		"R2_0_ZFBXQ",
		"R2_A_OLXQ",
		"R2_A_ZFBXQ",
		"R2_B_OLXQ",
		"R2_B_ZFBXQ",
		"R2_C_OLXQ",
		"R2_C_ZFBXQ",
		"R2_D_OLXQ_ICTF_CTRL",
		"R2_D_ZFBXQ_ICTF_CTRL",
		"R2_E_OLXQ_RIDF",
		"R2_E_ZFBXQ_RIDF",
	}
	return names[i]
}

Arm_Metrics :: struct {
	ndcg10:      f64,
	recall10:    f64,
	mrr10:       f64,
	foil_at1:    f64, // Fraction of queries with a semantic_foil at rank 1 (GEN-00 v02)
}

Boot_Row :: struct {
	cand_arm:       string,
	base_arm:       string,
	wins:           int,
	ties:           int,
	losses:         int,
	delta_ndcg10:   f64,
	ndcg_ci95_lo:   f64,
	ndcg_ci95_hi:   f64,
	delta_recall10: f64,
	rec_ci95_lo:    f64,
	rec_ci95_hi:    f64,
}

@(private)
Real_Doc_Json :: struct {
	doc_id:      string,
	title:       string,
	origin_path: string,
	text:        string,
}
@(private) Real_Corpus_Json :: struct { docs: []Real_Doc_Json }
@(private) S01_Query_Json   :: struct { query_id: string, query_text: string }
@(private) S01_Queries_Json :: struct { queries: []S01_Query_Json }
@(private) R23_Queries_Json :: struct { questions: []S01_Query_Json }
@(private) Real_Qrel_Json   :: struct { query_id: string, doc_id: string, grade: f64 }
@(private) S01_Qrels_Json   :: struct { judgments: []Real_Qrel_Json }
@(private) R23_Qrels_Json   :: struct { qrels: []Real_Qrel_Json }

@(private) Gen00_Allow_Entry :: struct { packet_id, split_label, path: string }
@(private) Gen00_Allow_Json  :: struct { packets: []Gen00_Allow_Entry }
@(private) Gen00_Passage     :: struct { id: u32, title, text: string }
@(private) Gen00_Witness     :: struct { passage_id: u32 }
@(private) Gen00_Foil        :: struct { passage_id: u32 }
@(private) Gen00_Query       :: struct {
	query_id:             string,
	text:                 string,
	witness_alternatives: [][]Gen00_Witness,
	semantic_foils:       []Gen00_Foil,
}
@(private) Gen00_Packet :: struct { passages: []Gen00_Passage, queries: []Gen00_Query }

@(private)
eval_hits_list :: proc(hits: []sy.Scored_Hit, rel_set: map[u32]f64, foil_set: map[u32]struct{}, k: int) -> (ndcg, rec, mrr, foil1: f64) {
	dcg: f64 = 0.0
	lim := min(k, len(hits))
	for i in 0 ..< lim {
		if r, ok := rel_set[hits[i].doc_id]; ok && r > 0 {
			dcg += (math.pow(2.0, r) - 1.0) / math.log2(f64(i) + 2.0)
		}
	}
	rels := make([]f64, len(rel_set), context.temp_allocator)
	ri := 0
	for _, r in rel_set { rels[ri] = r; ri += 1 }
	for a in 1 ..< len(rels) {
		key := rels[a]; j := a - 1
		for j >= 0 && rels[j] < key { rels[j + 1] = rels[j]; j -= 1 }
		rels[j + 1] = key
	}
	idcg: f64 = 0.0
	ilim := min(k, len(rels))
	for i in 0 ..< ilim do idcg += (math.pow(2.0, rels[i]) - 1.0) / math.log2(f64(i) + 2.0)
	ndcg = dcg / idcg if idcg > 0 else 0.0

	found := 0
	rr: f64 = 0.0
	for i in 0 ..< lim {
		if r, ok := rel_set[hits[i].doc_id]; ok && r > 0 {
			found += 1
			if rr == 0.0 do rr = 1.0 / f64(i + 1)
		}
	}
	rec = f64(found) / f64(max(1, len(rel_set)))
	mrr = rr
	if len(hits) > 0 && foil_set != nil && (hits[0].doc_id in foil_set) {
		foil1 = 1.0
	}
	return
}

@(private)
run_bootstrap :: proc(cand_n, base_n, cand_r, base_r: []f64, c_name, b_name: string, seed: u64) -> (br: Boot_Row) {
	br.cand_arm = c_name
	br.base_arm = b_name
	n := len(cand_n)
	if n == 0 do return br

	dn := make([]f64, n, context.temp_allocator)
	dr := make([]f64, n, context.temp_allocator)
	sn, sr: f64 = 0.0, 0.0
	for i in 0 ..< n {
		d1 := cand_n[i] - base_n[i]
		d2 := cand_r[i] - base_r[i]
		dn[i] = d1; dr[i] = d2
		sn += d1; sr += d2
		if d1 > 1.0e-9 do br.wins += 1
		else if d1 < -1.0e-9 do br.losses += 1
		else do br.ties += 1
	}
	br.delta_ndcg10 = sn / f64(n)
	br.delta_recall10 = sr / f64(n)

	bn := make([]f64, R2_BOOT_RESAMPLES)
	bre := make([]f64, R2_BOOT_RESAMPLES)
	defer { delete(bn); delete(bre) }
	rng := seed
	nu := u64(n)
	inv_n := 1.0 / f64(n)
	for r in 0 ..< R2_BOOT_RESAMPLES {
		an, ar: f64 = 0.0, 0.0
		for _ in 0 ..< n {
			idx := int(xorshift64(&rng) % nu)
			an += dn[idx]; ar += dr[idx]
		}
		bn[r] = an * inv_n
		bre[r] = ar * inv_n
	}
	slice.sort(bn)
	slice.sort(bre)
	br.ndcg_ci95_lo = bn[int(f64(R2_BOOT_RESAMPLES) * 0.025)]
	br.ndcg_ci95_hi = bn[int(f64(R2_BOOT_RESAMPLES) * 0.975)]
	br.rec_ci95_lo  = bre[int(f64(R2_BOOT_RESAMPLES) * 0.025)]
	br.rec_ci95_hi  = bre[int(f64(R2_BOOT_RESAMPLES) * 0.975)]
	return br
}

// Ring 1 unigram tokenizer (identical to syve a018 for Opp1/Opp2 and R2-0 exact baseline)
@(private)
r1_is_tok :: #force_inline proc "contextless" (b: u8) -> bool {
	return (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_' || b >= 0x80
}

@(private)
r1_tokenize_field :: proc(text: string, f: int, tm: ^map[string]u32, tl: ^[dynamic]string, dtf: ^map[u32][sy.MAX_FIELDS]u16, scr: ^[dynamic]u8) -> u32 {
	i, n := 0, len(text)
	cnt: u32 = 0
	for i < n {
		for i < n && !r1_is_tok(text[i]) do i += 1
		if i >= n do break
		clear(scr)
		for i < n && r1_is_tok(text[i]) {
			b := text[i]
			if b >= 'A' && b <= 'Z' do b += 32
			append(scr, b)
			i += 1
		}
		if len(scr) == 0 do continue
		ts := string(scr[:])
		tid, ok := tm^[ts]
		if !ok {
			tid = u32(len(tl^))
			owned := strings.clone(ts)
			append(tl, owned)
			tm^[owned] = tid
		}
		cur := dtf^[tid]
		if cur[f] < max(u16) do cur[f] += 1
		dtf^[tid] = cur
		cnt += 1
	}
	return cnt
}

@(private)
r1_tokenize_query :: proc(text: string, tm: ^map[string]u32, scr: ^[dynamic]u8, out: ^[dynamic]sy.Query_Term) {
	clear(out)
	i, n := 0, len(text)
	for i < n {
		for i < n && !r1_is_tok(text[i]) do i += 1
		if i >= n do break
		clear(scr)
		for i < n && r1_is_tok(text[i]) {
			b := text[i]
			if b >= 'A' && b <= 'Z' do b += 32
			append(scr, b)
			i += 1
		}
		if len(scr) == 0 do continue
		tid, ok := tm^[string(scr[:])]
		if !ok do continue
		merged := false
		for &qt in out^ {
			if qt.term_id == tid { qt.q_weight += 1.0; merged = true; break }
		}
		if !merged && len(out^) < sy.MAX_QUERY_TERMS {
			append(out, sy.Query_Term{term_id = tid, q_weight = 1.0})
		}
	}
}

Suite_Report :: struct {
	name:             string,
	docs:             int,
	queries:          int,
	q43_groups:       int,
	lit_terms:        u32,
	stem_merged:      u32,
	stem_aliases:     u32,
	comp_merged:      u32,
	comp_aliases:     u32,
	arms:             [R2_NUM_ARMS]Arm_Metrics,
	diag_r2h:         [2]Arm_Metrics, // DIAGNOSTIC_ONLY: R2_H_OLXQ, R2_H_ZFBXQ (alpha-hyphen splitting)
	boots:            [16]Boot_Row,   // (R2_A, R2_B, R2_C, R2_E) x (OLXQ, ZFBXQ) vs (R2_0, Opp1)
}

@(private)
eval_r2_suite :: proc(
	name:       string,
	docs_in:    []Real_Doc_Json,
	queries_in: []S01_Query_Json,
	qrels_in:   []Real_Qrel_Json,
	foils_by_q: map[string]map[u32]struct{},
	excl:       map[string]struct{},
) -> (rep: Suite_Report) {
	rep.name = name
	n_docs := len(docs_in)
	rep.docs = n_docs

	doc_id_map := make(map[string]u32, n_docs * 2)
	defer delete(doc_id_map)
	w_docs := make([]sw.Weave_Doc_Input, n_docs)
	defer delete(w_docs)
	for d, di in docs_in {
		doc_id_map[d.doc_id] = u32(di)
		w_docs[di] = sw.Weave_Doc_Input{
			ext_doc_id = u32(di),
			acl_mask   = 1,
			fields     = {d.title, "", d.origin_path, d.text},
		}
	}

	// Build qrel lookup
	qrel_map := make(map[string]map[u32]f64, len(queries_in) * 2)
	defer {
		for _, &m in qrel_map do delete(m)
		delete(qrel_map)
	}
	for qr in qrels_in {
		if qr.grade <= 0 do continue
		di, ok := doc_id_map[qr.doc_id]
		if !ok do continue
		if !(qr.query_id in qrel_map) do qrel_map[qr.query_id] = make(map[u32]f64, 8)
		m := &qrel_map[qr.query_id]
		if prev, has := m^[di]; !has || qr.grade > prev do m^[di] = qr.grade
	}

	act_q := make([dynamic]S01_Query_Json, 0, len(queries_in))
	rels  := make([dynamic]map[u32]f64, 0, len(queries_in))
	foils := make([dynamic]map[u32]struct{}, 0, len(queries_in))
	defer { delete(act_q); delete(rels); delete(foils) }

	for q in queries_in {
		if excl != nil && (q.query_id in excl) do continue
		rm, ok := qrel_map[q.query_id]
		if !ok || len(rm) == 0 do continue
		append(&act_q, q)
		append(&rels, rm)
		fm: map[u32]struct{}
		if foils_by_q != nil {
			if f_found, okf := foils_by_q[q.query_id]; okf do fm = f_found
		}
		append(&foils, fm)
	}
	n_q := len(act_q)
	rep.queries = n_q
	if n_q == 0 do return rep

	weights := [sy.MAX_FIELDS]f32{4.0, 2.0, 1.5, 1.0}

	// 1. Build Ring 1 unigram index for Opp1, Opp2, and R2-0 (exact a018 baseline)
	r1_tm := make(map[string]u32, 8192)
	r1_tl := make([dynamic]string, 0, 8192)
	defer { delete(r1_tm); for s in r1_tl do delete(s); delete(r1_tl) }
	r1_docs := make([]sy.Raw_Doc, n_docs)
	defer delete(r1_docs)
	r1_dtf := make([]map[u32][sy.MAX_FIELDS]u16, n_docs)
	defer { for &m in r1_dtf do delete(m); delete(r1_dtf) }
	scr := make([dynamic]u8, 0, 128)
	defer delete(scr)

	for d, di in docs_in {
		r1_dtf[di] = make(map[u32][sy.MAX_FIELDS]u16, 64)
		fl0 := r1_tokenize_field(d.title, 0, &r1_tm, &r1_tl, &r1_dtf[di], &scr)
		fl2 := r1_tokenize_field(d.origin_path, 2, &r1_tm, &r1_tl, &r1_dtf[di], &scr)
		fl3 := r1_tokenize_field(d.text, 3, &r1_tm, &r1_tl, &r1_dtf[di], &scr)
		r1_docs[di] = sy.Raw_Doc{ext_doc_id = u32(di), acl_mask = 1, field_len = {fl0, 0, fl2, fl3}}
	}
	r1_pl := make([][dynamic]sy.Raw_Posting, len(r1_tl))
	defer { for &p in r1_pl do delete(p); delete(r1_pl) }
	for di in 0 ..< n_docs {
		for tid, tf in r1_dtf[di] do append(&r1_pl[tid], sy.Raw_Posting{ext_doc_id = u32(di), tf = tf})
	}
	r1_terms := make([]sy.Raw_Term_Input, len(r1_tl))
	defer delete(r1_terms)
	for ti in 0 ..< len(r1_tl) do r1_terms[ti] = sy.Raw_Term_Input{term_hash = u64(ti + 1), postings = r1_pl[ti][:]}

	o_idx := opp_build(r1_docs, r1_terms, weights)
	defer opp_destroy(&o_idx)
	r1_idx := sy.syve_build_index(r1_docs, r1_terms, weights, .O_LXQ_Plus, sy.DEFAULT_INDEX_CONFIG_V13)
	defer sy.syve_index_destroy(&r1_idx)
	r1_ws := sy.workspace_init(u32(n_docs), 64)
	defer sy.workspace_destroy(&r1_ws)

	// 2. Build Ring 2 Weave_Index (pure COMPOUND_V02 + M04.2b) & optional R2-H diagnostic index
	wi := sw.weave_build_index(w_docs, weights, .O_LXQ_Plus, sw.DEFAULT_WEAVE_BUILD_OPTIONS)
	defer sw.weave_index_destroy(&wi)
	rep.lit_terms    = wi.literal_terms
	rep.stem_merged  = wi.stem_merged_terms
	rep.stem_aliases = wi.stem_alias_count
	rep.comp_merged  = wi.compound_merged
	rep.comp_aliases = wi.compound_aliases

	opts_h := sw.DEFAULT_WEAVE_BUILD_OPTIONS
	opts_h.enable_alpha_hyphen_split = true
	wi_h := sw.weave_build_index(w_docs, weights, .O_LXQ_Plus, opts_h)
	defer sw.weave_index_destroy(&wi_h)

	ws := sw.weave_workspace_init(u32(n_docs), 64, true)
	defer sw.weave_workspace_destroy(&ws)
	hits := make([dynamic]sy.Scored_Hit, 0, 32)
	defer delete(hits)
	qbuf := make([dynamic]sy.Query_Term, 0, sy.MAX_QUERY_TERMS)
	defer delete(qbuf)

	pq_ndcg := make([][R2_NUM_ARMS]f64, n_q)
	pq_rec  := make([][R2_NUM_ARMS]f64, n_q)
	defer { delete(pq_ndcg); delete(pq_rec) }

	inv_nq := 1.0 / f64(n_q)

	// Arms 0..1: BM25F Zaragoza & BM25F+
	for qi in 0 ..< n_q {
		r1_tokenize_query(act_q[qi].query_text, &r1_tm, &scr, &qbuf)
		opp_search(&o_idx, qbuf[:], 10, .Opp1_BM25F_Zaragoza, &hits)
		n1, r1, m1, f1 := eval_hits_list(hits[:], rels[qi], foils[qi], 10)
		pq_ndcg[qi][0] = n1; pq_rec[qi][0] = r1
		rep.arms[0].ndcg10 += n1 * inv_nq; rep.arms[0].recall10 += r1 * inv_nq; rep.arms[0].mrr10 += m1 * inv_nq; rep.arms[0].foil_at1 += f1 * inv_nq

		opp_search(&o_idx, qbuf[:], 10, .Opp2_BM25F_Plus, &hits)
		n2, r2, m2, f2 := eval_hits_list(hits[:], rels[qi], foils[qi], 10)
		pq_ndcg[qi][1] = n2; pq_rec[qi][1] = r2
		rep.arms[1].ndcg10 += n2 * inv_nq; rep.arms[1].recall10 += r2 * inv_nq; rep.arms[1].mrr10 += m2 * inv_nq; rep.arms[1].foil_at1 += f2 * inv_nq
	}

	// Arms 2..3: R2-0 (Ring 1 unigram baseline)
	for sc, si in ([2]sy.Scorer_Kind{.O_LXQ_Plus, .ZF_BXQ_Plus}) {
		sy.syve_retune_scorer(&r1_idx, sc)
		slot := 2 + si
		for qi in 0 ..< n_q {
			r1_tokenize_query(act_q[qi].query_text, &r1_tm, &scr, &qbuf)
			_ = sy.syve_search(&r1_idx, &r1_ws, qbuf[:], 1, 10, sc, .Exhaustive_TAAT, &hits)
			nd, rc, mr, fl := eval_hits_list(hits[:], rels[qi], foils[qi], 10)
			pq_ndcg[qi][slot] = nd; pq_rec[qi][slot] = rc
			rep.arms[slot].ndcg10 += nd * inv_nq; rep.arms[slot].recall10 += rc * inv_nq; rep.arms[slot].mrr10 += mr * inv_nq; rep.arms[slot].foil_at1 += fl * inv_nq
		}
	}

	// Arms 4..13: R2-A, R2-B, R2-C, R2-D (I_ctf ctrl), R2-E (RIDF ablation) x (OLXQ, ZFBXQ)
	cov_list := [5]sw.Coverage_Config{sw.COV_DISABLED, sw.COV_LINEAR, sw.COV_QUADRATIC, sw.COV_ICTF_CTRL, sw.COV_RIDF_LIN}
	for sc, si in ([2]sy.Scorer_Kind{.O_LXQ_Plus, .ZF_BXQ_Plus}) {
		sw.weave_retune_scorer(&wi, sc)
		for cov, ci in cov_list {
			slot := 4 + ci * 2 + si
			for qi in 0 ..< n_q {
				plan, _ := sw.weave_search_text(&wi, &ws, act_q[qi].query_text, 1, 10, sc, cov, .Group_TAAT, &hits)
				if ci == 0 && si == 0 && act_q[qi].query_id == "Q43" {
					rep.q43_groups = plan.visible_groups
				}
				nd, rc, mr, fl := eval_hits_list(hits[:], rels[qi], foils[qi], 10)
				pq_ndcg[qi][slot] = nd; pq_rec[qi][slot] = rc
				rep.arms[slot].ndcg10 += nd * inv_nq; rep.arms[slot].recall10 += rc * inv_nq; rep.arms[slot].mrr10 += mr * inv_nq; rep.arms[slot].foil_at1 += fl * inv_nq
			}
		}
	}

	// Quarantined DIAGNOSTIC_ONLY R2-H (alpha-hyphen splitting + COV_LINEAR)
	for sc, si in ([2]sy.Scorer_Kind{.O_LXQ_Plus, .ZF_BXQ_Plus}) {
		sw.weave_retune_scorer(&wi_h, sc)
		for qi in 0 ..< n_q {
			_, _ = sw.weave_search_text(&wi_h, &ws, act_q[qi].query_text, 1, 10, sc, sw.COV_LINEAR, .Group_TAAT, &hits)
			nd, rc, mr, fl := eval_hits_list(hits[:], rels[qi], foils[qi], 10)
			rep.diag_r2h[si].ndcg10 += nd * inv_nq; rep.diag_r2h[si].recall10 += rc * inv_nq; rep.diag_r2h[si].mrr10 += mr * inv_nq; rep.diag_r2h[si].foil_at1 += fl * inv_nq
		}
	}

	// Paired Bootstrap (10,000 resamples): (R2_A, R2_B, R2_C, R2_E) x (OLXQ, ZFBXQ) vs matched R2_0 and vs Opp1
	cn := make([]f64, n_q); bn := make([]f64, n_q)
	cr := make([]f64, n_q); br := make([]f64, n_q)
	defer { delete(cn); delete(bn); delete(cr); delete(br) }

	cand_slots := [8]int{4, 5, 6, 7, 8, 9, 12, 13}
	bi := 0
	for c_slot in cand_slots {
		for qi in 0 ..< n_q { cn[qi] = pq_ndcg[qi][c_slot]; cr[qi] = pq_rec[qi][c_slot] }
		r20_slot := 2 + (c_slot & 1) // matched Ring 1 baseline (OLXQ or ZFBXQ)
		for b_slot in ([2]int{r20_slot, 0}) {
			for qi in 0 ..< n_q { bn[qi] = pq_ndcg[qi][b_slot]; br[qi] = pq_rec[qi][b_slot] }
			seed := R2_BOOT_SEED ~ (u64(bi + 1) * 0x9E37_79B9_7F4A_7C15)
			rep.boots[bi] = run_bootstrap(cn, bn, cr, br, r2_arm_name(c_slot), r2_arm_name(b_slot), seed)
			bi += 1
		}
	}
	return rep
}

@(private)
print_suite_report_json :: proc(rep: ^Suite_Report, tail: string) {
	fmt.printf("  {{\"suite\":\"%s\",\"docs\":%d,\"queries\":%d,\"q43_visible_groups\":%d,\"index_stats\":{{\"literal_terms\":%d,\"stem_merged\":%d,\"stem_aliases\":%d,\"compound_merged\":%d,\"compound_aliases\":%d}},\"bootstrap_resamples\":%d,\"bootstrap_seed\":\"0x%X\",\"arms\":[",
		rep.name, rep.docs, rep.queries, rep.q43_groups,
		rep.lit_terms, rep.stem_merged, rep.stem_aliases, rep.comp_merged, rep.comp_aliases,
		R2_BOOT_RESAMPLES, R2_BOOT_SEED)
	for a in 0 ..< R2_NUM_ARMS {
		m := rep.arms[a]
		comma := "," if a < R2_NUM_ARMS - 1 else ""
		fmt.printf("{{\"arm\":\"%s\",\"ndcg10\":%.4f,\"recall10\":%.4f,\"mrr10\":%.4f,\"foil_at1\":%.4f}}%s",
			r2_arm_name(a), m.ndcg10, m.recall10, m.mrr10, m.foil_at1, comma)
	}
	fmt.print("],\"diagnostic_only_r2h\":[")
	for si in 0 ..< 2 {
		m := rep.diag_r2h[si]
		nm := "DIAG_R2H_OLXQ" if si == 0 else "DIAG_R2H_ZFBXQ"
		comma := "," if si == 0 else ""
		fmt.printf("{{\"arm\":\"%s\",\"ndcg10\":%.4f,\"recall10\":%.4f,\"mrr10\":%.4f,\"foil_at1\":%.4f}}%s",
			nm, m.ndcg10, m.recall10, m.mrr10, m.foil_at1, comma)
	}
	fmt.print("],\"paired_bootstrap\":[")
	for bi in 0 ..< 16 {
		b := rep.boots[bi]
		comma := "," if bi < 15 else ""
		fmt.printf("{{\"cand\":\"%s\",\"base\":\"%s\",\"wins\":%d,\"ties\":%d,\"losses\":%d,\"delta_ndcg10\":%.4f,\"ndcg_ci95\":[%.4f,%.4f],\"delta_recall10\":%.4f,\"recall_ci95\":[%.4f,%.4f]}}%s",
			b.cand_arm, b.base_arm, b.wins, b.ties, b.losses,
			b.delta_ndcg10, b.ndcg_ci95_lo, b.ndcg_ci95_hi,
			b.delta_recall10, b.rec_ci95_lo, b.rec_ci95_hi, comma)
	}
	fmt.printf("]}}%s\n", tail)
}

@(private)
eval_gen00_r2 :: proc(split_name, path: string) -> (rep: Suite_Report, ok: bool) {
	raw, err := os.read_entire_file(path, context.allocator)
	if err != nil do return rep, false
	defer delete(raw)
	pkt: Gen00_Packet
	if json.unmarshal(raw, &pkt) != nil do return rep, false
	defer { delete(pkt.passages); delete(pkt.queries) }

	docs := make([]Real_Doc_Json, len(pkt.passages))
	id_strs := make([]string, len(pkt.passages))
	id_to_idx := make(map[u32]u32, len(pkt.passages) * 2)
	defer { for s in id_strs do delete(s); delete(id_strs); delete(docs); delete(id_to_idx) }
	for p, i in pkt.passages {
		id_strs[i] = fmt.aprintf("%d", p.id)
		id_to_idx[p.id] = u32(i)
		docs[i] = Real_Doc_Json{doc_id = id_strs[i], title = p.title, text = p.text}
	}

	queries := make([]S01_Query_Json, len(pkt.queries))
	qrels := make([dynamic]Real_Qrel_Json, 0, len(pkt.queries) * 2)
	qr_strs := make([dynamic]string, 0, len(pkt.queries) * 2)
	foils_by_q := make(map[string]map[u32]struct{}, len(pkt.queries) * 2)
	defer {
		delete(queries); delete(qrels)
		for s in qr_strs do delete(s); delete(qr_strs)
		for _, &fm in foils_by_q do delete(fm)
		delete(foils_by_q)
	}

	for q, qi in pkt.queries {
		queries[qi] = S01_Query_Json{query_id = q.query_id, query_text = q.text}
		for alt in q.witness_alternatives {
			for w in alt {
				ds := fmt.aprintf("%d", w.passage_id)
				append(&qr_strs, ds)
				append(&qrels, Real_Qrel_Json{query_id = q.query_id, doc_id = ds, grade = 1.0})
			}
		}
		if len(q.semantic_foils) > 0 {
			fm := make(map[u32]struct{}, len(q.semantic_foils))
			for fl in q.semantic_foils {
				if di, has := id_to_idx[fl.passage_id]; has do fm[di] = {}
			}
			foils_by_q[q.query_id] = fm
		}
	}
	rep = eval_r2_suite(fmt.tprintf("GEN00_V02_%s", split_name), docs, queries, qrels[:], foils_by_q, nil)
	return rep, true
}

print_r2_k3_real_report :: proc() {
	// 1. NEON S01
	b1, e1 := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\neon-standalone\\instrument\\s01_exhaustive_corpus.json", context.allocator)
	b2, e2 := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\neon-standalone\\instrument\\s01_exhaustive_queries.json", context.allocator)
	b3, e3 := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\neon-standalone\\instrument\\s01_exhaustive_qrels_frozen.json", context.allocator)
	assert(e1 == nil && e2 == nil && e3 == nil, "Failed to read NEON S01")
	defer { delete(b1); delete(b2); delete(b3) }
	s01_c: Real_Corpus_Json; s01_q: S01_Queries_Json; s01_r: S01_Qrels_Json
	assert(json.unmarshal(b1, &s01_c) == nil && json.unmarshal(b2, &s01_q) == nil && json.unmarshal(b3, &s01_r) == nil)
	defer { delete(s01_c.docs); delete(s01_q.queries); delete(s01_r.judgments) }
	s01_rep := eval_r2_suite("NEON_S01_Exhaustive", s01_c.docs, s01_q.queries, s01_r.judgments, nil, nil)

	// 2. Gate 4 V02 R2.3 (n=56 ex Q24/Q27/Q52/Q53, includes Q43!)
	b4, e4 := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\genesis-gen-04\\gen-engine\\gate4-v02\\selection_v02\\G4V2_CORPUS_V01.json", context.allocator)
	b5, e5 := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\genesis-gen-04\\gen-engine\\gate4-v02\\questions_v02\\QUESTION_SET_R23_FROZEN.json", context.allocator)
	b6, e6 := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\genesis-gen-04\\gen-engine\\gate4-v02\\judgments_v02\\FINAL_QRELS_R23.json", context.allocator)
	assert(e4 == nil && e5 == nil && e6 == nil, "Failed to read R2.3")
	defer { delete(b4); delete(b5); delete(b6) }
	r23_c: Real_Corpus_Json; r23_q: R23_Queries_Json; r23_r: R23_Qrels_Json
	assert(json.unmarshal(b4, &r23_c) == nil && json.unmarshal(b5, &r23_q) == nil && json.unmarshal(b6, &r23_r) == nil)
	defer { delete(r23_c.docs); delete(r23_q.questions); delete(r23_r.qrels) }
	excl := make(map[string]struct{}, 8)
	defer delete(excl)
	excl["Q24"] = {}; excl["Q27"] = {}; excl["Q52"] = {}; excl["Q53"] = {}
	r23_rep := eval_r2_suite("Gate4_V02_R23", r23_c.docs, r23_q.questions, r23_r.qrels, nil, excl)

	// 3. GEN-00 v02 exposed packets (ordinary_dev_v02, transfer_dev_v02, diagnostic_ge_v02)
	g00_reps := make([dynamic]Suite_Report)
	defer delete(g00_reps)
	al_b, e_al := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\genesis-gen-00\\data\\packet_allowlist_v02.json", context.allocator)
	if e_al == nil {
		defer delete(al_b)
		al: Gen00_Allow_Json
		if json.unmarshal(al_b, &al) == nil {
			defer delete(al.packets)
			for w_lbl in ([3]string{"ordinary_dev_v02", "transfer_dev_v02", "diagnostic_ge_v02"}) {
				for p in al.packets {
					if p.split_label == w_lbl {
						if gr, ok := eval_gen00_r2(w_lbl, p.path); ok {
							append(&g00_reps, gr)
						}
						break
					}
				}
			}
		}
	}

	fmt.println("{\"r2_k3_real_suites\":[")
	print_suite_report_json(&s01_rep, ",")
	r23_tail := "," if len(g00_reps) > 0 else ""
	print_suite_report_json(&r23_rep, r23_tail)
	for gi in 0 ..< len(g00_reps) {
		gt := "," if gi < len(g00_reps) - 1 else ""
		print_suite_report_json(&g00_reps[gi], gt)
	}
	fmt.println("]}")
}

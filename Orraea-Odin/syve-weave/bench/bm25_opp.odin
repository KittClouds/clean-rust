package main

// Isolated bench-only BM25F / BM25F+ comparator (NEVER imported by src/).
import "core:math"
import "core:slice"
import sy "../../syve/src"

Opp_Kind :: enum {
	Opp1_BM25F_Zaragoza,
	Opp2_BM25F_Plus,
}

Opp_Posting :: struct {
	doc_id: u32,
	tf:     [sy.MAX_FIELDS]u16,
}

Opp_Index :: struct {
	num_docs: u32,
	weights:  [sy.MAX_FIELDS]f32,
	avg_dl:   [sy.MAX_FIELDS]f32,
	doc_len:  [][sy.MAX_FIELDS]u32,
	doc_ext:  []u32,
	terms:    [][]Opp_Posting,
}

opp_destroy :: proc(idx: ^Opp_Index) {
	delete(idx.doc_len)
	delete(idx.doc_ext)
	for pl in idx.terms do delete(pl)
	delete(idx.terms)
	idx^ = {}
}

opp_build :: proc(docs: []sy.Raw_Doc, raw_terms: []sy.Raw_Term_Input, weights: [sy.MAX_FIELDS]f32) -> (idx: Opp_Index) {
	n := len(docs)
	idx.num_docs = u32(n)
	idx.weights = weights
	idx.doc_len = make([][sy.MAX_FIELDS]u32, n)
	idx.doc_ext = make([]u32, n)
	ext_to_i := make(map[u32]u32, max(16, n * 2))
	defer delete(ext_to_i)

	f_sum: [sy.MAX_FIELDS]f64
	f_cnt: [sy.MAX_FIELDS]f64
	for d, i in docs {
		idx.doc_len[i] = d.field_len
		idx.doc_ext[i] = d.ext_doc_id
		ext_to_i[d.ext_doc_id] = u32(i)
		for f in 0 ..< sy.MAX_FIELDS {
			if d.field_len[f] > 0 {
				f_sum[f] += f64(d.field_len[f])
				f_cnt[f] += 1.0
			}
		}
	}
	for f in 0 ..< sy.MAX_FIELDS {
		idx.avg_dl[f] = f32(f_sum[f] / f_cnt[f]) if f_cnt[f] > 0 else 1.0
	}

	idx.terms = make([][]Opp_Posting, len(raw_terms))
	for rt, ti in raw_terms {
		pl := make([dynamic]Opp_Posting, 0, len(rt.postings))
		for rp in rt.postings {
			if di, ok := ext_to_i[rp.ext_doc_id]; ok {
				append(&pl, Opp_Posting{doc_id = di, tf = rp.tf})
			}
		}
		idx.terms[ti] = pl[:]
	}
	return idx
}

opp_search :: proc(idx: ^Opp_Index, qterms: []sy.Query_Term, k: int, kind: Opp_Kind, out: ^[dynamic]sy.Scored_Hit) {
	clear(out)
	if idx.num_docs == 0 || len(qterms) == 0 do return
	scores := make([]f32, idx.num_docs, context.temp_allocator)
	touched := make([]bool, idx.num_docs, context.temp_allocator)
	n_f := f32(idx.num_docs)
	K1 :: f32(1.2)
	b_f := [sy.MAX_FIELDS]f32{0.50, 0.50, 0.50, 0.75}
	DELTA_PLUS :: f32(0.5)

	for qt in qterms {
		if int(qt.term_id) >= len(idx.terms) do continue
		pl := idx.terms[qt.term_id]
		df := f32(len(pl))
		if df <= 0 do continue
		idf := math.ln(((n_f - df + 0.5) / (df + 0.5)) + 1.0)
		for p in pl {
			d := p.doc_id
			dl := idx.doc_len[d]
			tf_norm: f32 = 0.0
			for f in 0 ..< sy.MAX_FIELDS {
				if p.tf[f] == 0 || dl[f] == 0 do continue
				denom := 1.0 - b_f[f] + b_f[f] * (f32(dl[f]) / idx.avg_dl[f])
				tf_norm += idx.weights[f] * (f32(p.tf[f]) / max(f32(1e-6), denom))
			}
			if tf_norm <= 0 do continue
			s_tf := ((K1 + 1.0) * tf_norm) / (K1 + tf_norm)
			if kind == .Opp2_BM25F_Plus {
				s_tf += DELTA_PLUS
			}
			scores[d] += qt.q_weight * idf * s_tf
			touched[d] = true
		}
	}

	all_hits := make([dynamic]sy.Scored_Hit, 0, 64, context.temp_allocator)
	for d in u32(0) ..< idx.num_docs {
		if !touched[d] do continue
		s := scores[d]
		append(&all_hits, sy.Scored_Hit{doc_id = idx.doc_ext[d], score = s, order_key = sy.score_order_key(s)})
	}
	slice.sort_by(all_hits[:], proc(a, b: sy.Scored_Hit) -> bool {
		return sy.hit_beats(a, b)
	})
	lim := min(k, len(all_hits))
	for i in 0 ..< lim do append(out, all_hits[i])
}

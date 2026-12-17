package main

// Harness-only BM25F opponents (NEVER imported by src/ package `syve`).

import "core:math"
import "core:slice"
import sy "../src"

Opponent_Kind :: enum u8 {
	Opp_BM25F_Collapsed = 0, // Exact GenesisV11 formula (canonical.rs:483-529)
	Opp_BM25F_Zaragoza  = 1, // Per-field b_f=0.75 normalization -> single k1=1.2 saturation
	Opp_BM25F_Plus      = 2, // Lv & Zhai BM25F+ with lower-bound floor delta=0.5
}

Opp_Term_Index :: struct {
	df:       u32,
	idf:      f32,
	postings: []Opp_Posting,
}

Opp_Posting :: struct {
	doc_id: u32, // external doc id (= raw index)
	tf:     [sy.MAX_FIELDS]u16,
}

Opp_BM25_Index :: struct {
	num_docs:    u32,
	weights:     [sy.MAX_FIELDS]f32,
	avg_dl:      [sy.MAX_FIELDS]f32,
	avg_w_dl:    f32,
	acl_masks:   []u64,
	field_lens:  [][sy.MAX_FIELDS]u32,
	weighted_dl: []f32,
	terms:       []Opp_Term_Index,
	post_arena:  []Opp_Posting,
}

opp_index_destroy :: proc(o: ^Opp_BM25_Index) {
	if o == nil do return
	delete(o.acl_masks)
	delete(o.field_lens)
	delete(o.weighted_dl)
	delete(o.terms)
	delete(o.post_arena)
	o^ = {}
}

opp_build_index :: proc(
	docs:    []sy.Raw_Doc,
	terms:   []sy.Raw_Term_Input,
	weights: [sy.MAX_FIELDS]f32,
) -> Opp_BM25_Index {
	n := len(docs)
	out := Opp_BM25_Index{
		num_docs    = u32(n),
		weights     = weights,
		acl_masks   = make([]u64, n),
		field_lens  = make([][sy.MAX_FIELDS]u32, n),
		weighted_dl = make([]f32, n),
		terms       = make([]Opp_Term_Index, len(terms)),
	}
	if n == 0 do return out

	fsum: [sy.MAX_FIELDS]f64
	fcnt: [sy.MAX_FIELDS]u64
	sum_wdl: f64 = 0.0
	for d, i in docs {
		out.acl_masks[i] = d.acl_mask
		out.field_lens[i] = d.field_len
		wdl: f64 = 0.0
		for f in 0 ..< sy.MAX_FIELDS {
			fl := d.field_len[f]
			wdl += f64(fl) * f64(weights[f])
			if fl > 0 {
				fsum[f] += f64(fl)
				fcnt[f] += 1
			}
		}
		out.weighted_dl[i] = f32(wdl)
		sum_wdl += wdl
	}
	out.avg_w_dl = f32(max(1.0, sum_wdl / f64(n)))
	for f in 0 ..< sy.MAX_FIELDS {
		if fcnt[f] > 0 {
			out.avg_dl[f] = f32(fsum[f] / f64(fcnt[f]))
		}
	}

	tot_p := 0
	for rt in terms do tot_p += len(rt.postings)
	out.post_arena = make([]Opp_Posting, tot_p)
	off := 0
	n_f64 := f64(max(1, n))

	for rt, ti in terms {
		cnt := len(rt.postings)
		dst := out.post_arena[off : off + cnt]
		for rp, pi in rt.postings {
			dst[pi] = Opp_Posting{doc_id = rp.ext_doc_id, tf = rp.tf}
		}
		df_f64 := f64(max(1, cnt))
		idf := f32(math.ln(((n_f64 - df_f64 + 0.5) / (df_f64 + 0.5)) + 1.0))
		out.terms[ti] = Opp_Term_Index{
			df       = u32(cnt),
			idf      = idf,
			postings = dst,
		}
		off += cnt
	}
	return out
}

opp_search :: proc(
	idx:            ^Opp_BM25_Index,
	ws:             ^sy.Scorer_Workspace,
	qterms:         []sy.Query_Term,
	query_acl_mask: u64,
	k:              int,
	kind:           Opponent_Kind,
	out:            ^[dynamic]sy.Scored_Hit,
) {
	clear(out)
	clear(&ws.acc_touched)
	ws.cur_stamp += 1
	if ws.cur_stamp == 0 {
		for i in 0 ..< len(ws.acc_stamp) do ws.acc_stamp[i] = 0
		ws.cur_stamp = 1
	}
	stamp := ws.cur_stamp

	K1 :: f32(1.2)
	B  :: f32(0.75)
	DELTA :: f32(0.5)

	for qt in qterms {
		if int(qt.term_id) >= len(idx.terms) do continue
		t := &idx.terms[qt.term_id]
		if len(t.postings) == 0 do continue

		for p in t.postings {
			d := p.doc_id
			if (idx.acl_masks[d] & query_acl_mask) == 0 do continue

			sc: f32 = 0.0
			switch kind {
			case .Opp_BM25F_Collapsed:
				tf_p: f32 = 0.0
				for f in 0 ..< sy.MAX_FIELDS {
					tf_p += f32(p.tf[f]) * idx.weights[f]
				}
				if tf_p > 0 {
					denom := tf_p + K1 * (1.0 - B + B * (idx.weighted_dl[d] / idx.avg_w_dl))
					sc = t.idf * ((tf_p * (K1 + 1.0)) / denom)
				}
			case .Opp_BM25F_Zaragoza, .Opp_BM25F_Plus:
				pseudo_tf: f32 = 0.0
				fls := idx.field_lens[d]
				for f in 0 ..< sy.MAX_FIELDS {
					if p.tf[f] == 0 || fls[f] == 0 || idx.avg_dl[f] <= 0 do continue
					norm_f := (1.0 - B) + B * (f32(fls[f]) / idx.avg_dl[f])
					pseudo_tf += idx.weights[f] * (f32(p.tf[f]) / norm_f)
				}
				if pseudo_tf > 0 {
					sat := (pseudo_tf * (K1 + 1.0)) / (K1 + pseudo_tf)
					if kind == .Opp_BM25F_Plus {
						sat += DELTA
					}
					sc = t.idf * sat
				}
			}

			gain := qt.q_weight * sc
			if ws.acc_stamp[d] != stamp {
				ws.acc_stamp[d] = stamp
				ws.acc_score[d] = gain
				append(&ws.acc_touched, d)
			} else {
				ws.acc_score[d] += gain
			}
		}
	}

	for d in ws.acc_touched {
		s := ws.acc_score[d]
		append(out, sy.Scored_Hit{doc_id = d, score = s, order_key = sy.score_order_key(s)})
	}
	slice.sort_by(out^[:], proc(a, b: sy.Scored_Hit) -> bool {
		return sy.hit_beats(a, b)
	})
	if len(out^) > k {
		resize(out, k)
	}
}

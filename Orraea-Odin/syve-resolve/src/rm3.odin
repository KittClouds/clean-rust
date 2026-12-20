package syve_resolve

// R4-R: clarity-gated, passage-anchored Info-RM3 (Route E).
// Dual channel: Ring 2's coverage C_info(d) and prior_weight stay locked to G_orig;
// the m <= 8 expansion terms run only through Ring 1's pure-IB positive scorer
// (ZF_SPL_F_Plus, prior_scale == 0.0) with full ACL enforcement, and enter the
// final score through a 0.30 channel anchored at 0.70 * S_R2.

import "core:math"
import "core:slice"
import sy "../../syve/src"
import sw "../../syve-weave/src"
import sp "../../syve-span/src"

@(private)
rm3_reset_table :: proc(ws: ^Resolve_Workspace) {
	for s in ws.rm3_touched {
		ws.rm3_key[s] = 0
		ws.rm3_acc[s] = 0
		ws.rm3_tf[s] = 0
	}
	clear(&ws.rm3_touched)
	clear(&ws.rm3_doc)
}

@(private)
rm3_is_orig :: #force_inline proc "contextless" (ws: ^Resolve_Workspace, tid: u32) -> bool {
	for i in 0 ..< ws.orig_n do if ws.orig_tids[i] == tid do return true
	return false
}

@(private)
rm3_bump :: proc(ws: ^Resolve_Workspace, tid: u32, stats: ^Rm3_Stats) {
	key := tid + 1
	mask := u32(R4_RM3_TABLE - 1)
	h := (tid * 2654435761) & mask
	for _ in 0 ..< R4_RM3_TABLE {
		k := ws.rm3_key[h]
		if k == key {
			if ws.rm3_tf[h] == 0 do append(&ws.rm3_doc, h)
			ws.rm3_tf[h] += 1
			return
		}
		if k == 0 {
			if len(ws.rm3_touched) >= (R4_RM3_TABLE * 3) / 4 {
				stats.table_overflow += 1
				return
			}
			ws.rm3_key[h] = key
			ws.rm3_tf[h] = 1
			append(&ws.rm3_touched, h)
			append(&ws.rm3_doc, h)
			return
		}
		h = (h + 1) & mask
	}
	stats.table_overflow += 1
}

// Tokenize one window, counting non-G_orig indexed literal terms; returns |d_win| tokens.
@(private)
rm3_harvest_window :: proc(wi: ^sw.Weave_Index, ws: ^Resolve_Workspace, text: string, stats: ^Rm3_Stats) -> u32 {
	low: [sw.MAX_TOK_LEN]u8
	pos := 0
	n: u32 = 0
	for {
		tok, ok := sw.next_raw_token(text, &pos)
		if !ok do break
		n += 1
		l := sw.write_lowercased(text[tok.start:tok.end], &low)
		if l == 0 do continue
		tid, found := wi.ns_term_map[sw.ns_hash64(sw.NS_LITERAL, low[:l])]
		if !found do continue
		if wi.core.terms[tid].block_count == 0 do continue
		if rm3_is_orig(ws, tid) do continue
		rm3_bump(ws, tid, stats)
	}
	return n
}

@(private)
rm3_term_beats :: #force_inline proc "contextless" (a, b: Rm3_Term) -> bool {
	if a.raw != b.raw do return a.raw > b.raw
	return a.term_hash < b.term_hash
}

collect_orig_tids :: proc(ws: ^Resolve_Workspace, plan: ^sw.Query_Plan) {
	ws.orig_n = 0
	for gi in 0 ..< plan.visible_groups {
		g := &plan.groups[gi]
		for ei in 0 ..< int(g.exp_count) {
			if ws.orig_n < len(ws.orig_tids) {
				ws.orig_tids[ws.orig_n] = g.exps[ei].term_id
				ws.orig_n += 1
			}
		}
	}
}

// Select the Info-RM3 expansion terms from the Pass-1 feedback set. Returns m.
rm3_select_terms :: proc(
	ctx:        ^Resolve_Context,
	ws:         ^Resolve_Workspace,
	plan:       ^sw.Query_Plan,
	t_q:        f32,
	whole_doc:  bool,
	stats:      ^Rm3_Stats,
) -> int {
	wi := ctx.weave
	idx := &wi.core
	hits := ws.pass1[:]
	ws.rm3_m = 0
	if len(hits) < 2 do return 0
	collect_orig_tids(ws, plan)
	rm3_reset_table(ws)

	k_fb := min(len(hits), R4_RM3_FB_DOCS)
	stats.fb_docs = k_fb
	t := f64(max(R4_EPS, t_q))
	p: [R4_RM3_FB_DOCS]f64
	p_sum: f64 = 0
	for i in 0 ..< k_fb {
		p[i] = math.exp(-f64(hits[0].score - hits[i].score) / t)
		p_sum += p[i]
	}
	for i in 0 ..< k_fb do p[i] /= p_sum

	for i in 0 ..< k_fb {
		ext := hits[i].doc_id
		clear(&ws.rm3_doc)
		win_tokens: u32 = 0
		anchored := false
		if !whole_doc && ctx.sidecar != nil && ctx.sources != nil {
			qdoc, has := sp.quantum_doc_for_id(ctx.sidecar, ext)
			if has && int(qdoc.quantum_count) >= R4_RM3_LONG_Q {
				qs := sp.quantum_score_plan(plan, qdoc)
				b1 := qs.winner_first
				b2 := qs.winner_second
				if qs.matched_groups < 2 {
					// Fewer than two matched groups: anchor on the lowest quantum carrying any G_orig term.
					best := u8(255)
					for j in 0 ..< ws.orig_n {
						m, ok := sp.quantum_mask_for_term(qdoc, ws.orig_tids[j])
						if ok && m != 0 {
							b := u8(0)
							for (m & (u64(1) << b)) == 0 do b += 1
							best = min(best, b)
						}
					}
					if best == 255 do best = 0
					b1, b2 = best, best
				}
				for span in qdoc.spans {
					if span.quantum != b1 && span.quantum != b2 do continue
					text, ok := sp.text_for_handle(ctx.sources, span.handle)
					if !ok do continue
					win_tokens += rm3_harvest_window(wi, ws, text, stats)
				}
				anchored = true
				stats.anchored_docs += 1
			}
		}
		if !anchored {
			if int(ext) < len(ctx.body_text) {
				win_tokens += rm3_harvest_window(wi, ws, ctx.body_text[ext], stats)
			}
			stats.excerpt_docs += 1
		}
		inv := p[i] / f64(max(u32(1), win_tokens))
		for s in ws.rm3_doc {
			ws.rm3_acc[s] += inv * f64(ws.rm3_tf[s])
			ws.rm3_tf[s] = 0
		}
		clear(&ws.rm3_doc)
	}

	n_f := f32(idx.num_docs)
	m := 0
	for s in ws.rm3_touched {
		tid := ws.rm3_key[s] - 1
		tm := &idx.terms[tid]
		if tm.df < R4_RM3_MIN_DF do continue
		if f32(tm.df) / n_f > R4_RM3_MAX_DF_FRAC do continue
		raw := f64(tm.log2_1p_rho) * ws.rm3_acc[s]
		if raw <= 0 do continue
		cand := Rm3_Term{term_id = tid, term_hash = tm.term_hash, raw = raw}
		if m < R4_RM3_MAX_TERMS {
			ws.rm3_terms[m] = cand
			m += 1
		} else if rm3_term_beats(cand, ws.rm3_terms[m - 1]) {
			ws.rm3_terms[m - 1] = cand
		} else {
			continue
		}
		// keep sorted (insertion)
		j := m - 1
		for j > 0 && rm3_term_beats(ws.rm3_terms[j], ws.rm3_terms[j - 1]) {
			ws.rm3_terms[j], ws.rm3_terms[j - 1] = ws.rm3_terms[j - 1], ws.rm3_terms[j]
			j -= 1
		}
	}
	sum: f64 = 0
	for i in 0 ..< m do sum += ws.rm3_terms[i].raw
	for i in 0 ..< m {
		ws.rm3_terms[i].q_weight = f32(ws.rm3_terms[i].raw / sum)
		ws.rm3_qt[i] = sy.Query_Term{term_id = ws.rm3_terms[i].term_id, q_weight = ws.rm3_terms[i].q_weight, group_id = u8(i)}
	}
	ws.rm3_m = m
	stats.terms = m
	return m
}

// Pure-IB expansion score of internal doc d (prior_scale 0.0 for ZF_SPL_F_Plus).
eval_doc_expansion :: proc(idx: ^sy.Syve_Index, ws: ^Resolve_Workspace, d: u32) -> f32 {
	s: f32 = 0
	for i in 0 ..< ws.rm3_m {
		qt := ws.rm3_qt[i]
		slot, mask, ok := probe_term(idx, ws, qt.term_id, d)
		if !ok do continue
		s += qt.q_weight * sy.score_posting(idx, d, &ws.probe_tfs, slot, mask, &idx.terms[qt.term_id], R4_RM3_EXP_SCORER)
	}
	return s
}

@(private)
cand_beats :: proc(a, b: Resolve_Candidate) -> bool {
	ha := sy.Scored_Hit{doc_id = a.ext_id, score = a.score, order_key = sy.score_order_key(a.score)}
	hb := sy.Scored_Hit{doc_id = b.ext_id, score = b.score, order_key = sy.score_order_key(b.score)}
	return sy.hit_beats(ha, hb)
}

// Pass 2 (dual channel). Requires rm3_select_terms first. Fills ws.cands and ws.ranked.
rm3_pass2 :: proc(
	ctx:     ^Resolve_Context,
	ws:      ^Resolve_Workspace,
	plan:    ^sw.Query_Plan,
	profile: Resolve_Profile,
	acl:     u64,
	stats:   ^Rm3_Stats,
) -> bool {
	wi := ctx.weave
	idx := &wi.core
	if ws.rm3_m == 0 || len(ws.pass1) < 2 do return false
	_ = sy.syve_search(idx, &ws.r1, ws.rm3_qt[:ws.rm3_m], acl, R4_K_P, R4_RM3_EXP_SCORER, .Adaptive, &ws.pass2)

	prior_weight := plan.sum_vis_group_mult
	if ws.faults.f2_rm3_into_prior_weight do prior_weight += f32(ws.rm3_m)

	clear(&ws.cands)
	for h in ws.pass1 {
		d, ok := idx.ext_to_int[h.doc_id]
		if !ok do continue
		ev := eval_doc_ring2(wi, ws, plan, profile, d, nil, prior_weight)
		append(&ws.cands, Resolve_Candidate{ext_id = h.doc_id, int_id = d, s_r2 = ev.s_r2, s_pos = ev.s_pos, c_info = ev.c_info, in_pass1 = true})
	}
	for h in ws.pass2 {
		dup := false
		for c in ws.cands do if c.ext_id == h.doc_id { dup = true; break }
		if dup do continue
		d, ok := idx.ext_to_int[h.doc_id]
		if !ok do continue
		if (idx.docs_hot[d].acl_mask & acl) == 0 do continue // defensive: Pass 2 is ACL-filtered already
		ev := eval_doc_ring2(wi, ws, plan, profile, d, nil, prior_weight)
		append(&ws.cands, Resolve_Candidate{ext_id = h.doc_id, int_id = d, s_r2 = ev.s_r2, s_pos = ev.s_pos, c_info = ev.c_info, in_pass1 = false})
		stats.new_candidates += 1
	}
	max_exp_fb: f32 = 0
	k_fb := min(len(ws.pass1), R4_RM3_FB_DOCS)
	for &c, i in ws.cands {
		c.s_exp = eval_doc_expansion(idx, ws, c.int_id)
		if i < k_fb && c.s_exp > max_exp_fb do max_exp_fb = c.s_exp
	}
	s_pos_1 := ws.cands[0].s_pos if len(ws.cands) > 0 else 0
	kappa := max(R4_EPS, s_pos_1) / max(R4_EPS, max_exp_fb)
	stats.kappa = kappa
	for &c in ws.cands {
		c.score = R4_RM3_ANCHOR * c.s_r2 + (1 - R4_RM3_ANCHOR) * kappa * c.s_exp
	}
	slice.sort_by(ws.cands[:], cand_beats)
	clear(&ws.ranked)
	for c, i in ws.cands {
		if i >= R4_K_P do break
		append(&ws.ranked, sy.Scored_Hit{doc_id = c.ext_id, score = c.score, order_key = sy.score_order_key(c.score)})
	}
	stats.ran = true
	return true
}

package syve_resolve

// R4-A: complementary evidence assembly over the top K_M <= 32 menu candidates.
// Redundancy is measured on NON-query body shingles (a 32-slot bottom-hash sketch of
// 3-word shingles that excludes every G_orig token), so witnesses that share only the
// bridging query entity are not penalised. Cost is total bytes (text + attachment when
// atomic) and never reads gold fields.

import "core:math"
import sy "../../syve/src"
import sw "../../syve-weave/src"

@(private)
mix64 :: #force_inline proc "contextless" (x_in: u64) -> u64 {
	x := x_in
	x ~= x >> 30
	x *= 0xbf58476d1ce4e5b9
	x ~= x >> 27
	x *= 0x94d049bb133111eb
	x ~= x >> 31
	return x
}

// Record query-token surfaces (literal + stem hashes) that the sketch must exclude.
prepare_query_surface :: proc(ws: ^Resolve_Workspace, query_text: string) {
	ws.q_lit_n = 0
	low: [sw.MAX_TOK_LEN]u8
	stem: [sw.MAX_TOK_LEN]u8
	pos := 0
	for {
		tok, ok := sw.next_raw_token(query_text, &pos)
		if !ok do break
		if ws.q_lit_n >= R4_MAX_GROUPS do break
		raw := query_text[tok.start:tok.end]
		l := sw.write_lowercased(raw, &low)
		if l == 0 do continue
		ws.q_lit[ws.q_lit_n] = sw.ns_hash64(sw.NS_LITERAL, low[:l])
		ws.q_stem[ws.q_lit_n] = 0
		if sl, elig := sw.stem_ascii_inflection(raw, &stem); elig && sl > 0 {
			ws.q_stem[ws.q_lit_n] = sw.ns_hash64(sw.NS_STEM, stem[:sl])
		}
		ws.q_lit_n += 1
	}
}

@(private)
is_query_token :: proc(ws: ^Resolve_Workspace, raw: string, low: ^[sw.MAX_TOK_LEN]u8, stem: ^[sw.MAX_TOK_LEN]u8) -> bool {
	l := sw.write_lowercased(raw, low)
	if l == 0 do return false
	h := sw.ns_hash64(sw.NS_LITERAL, low[:l])
	sh: u64 = 0
	if sl, elig := sw.stem_ascii_inflection(raw, stem); elig && sl > 0 do sh = sw.ns_hash64(sw.NS_STEM, stem[:sl])
	for i in 0 ..< ws.q_lit_n {
		if ws.q_lit[i] == h do return true
		if sh != 0 && (ws.q_stem[i] == sh || ws.q_lit[i] == sh) do return true
		if ws.q_stem[i] != 0 && ws.q_stem[i] == sh do return true
	}
	return false
}

// Build the bottom-k sketch of 3-word body shingles excluding G_orig tokens. Returns sketch size.
build_shingle_sketch :: proc(ws: ^Resolve_Workspace, text: string, out: ^[R4_SKETCH_K]u64) -> int {
	low: [sw.MAX_TOK_LEN]u8
	stem: [sw.MAX_TOK_LEN]u8
	n := 0
	w0, w1: u64
	have := 0 // consecutive non-query tokens currently in the window
	pos := 0
	for {
		tok, ok := sw.next_raw_token(text, &pos)
		if !ok do break
		raw := text[tok.start:tok.end]
		if !ws.faults.f3_query_terms_in_sketch && is_query_token(ws, raw, &low, &stem) {
			have = 0 // any shingle spanning a G_orig token is dropped
			continue
		}
		l := sw.write_lowercased(raw, &low)
		h := sw.ns_hash64(sw.NS_LITERAL, low[:l])
		if have >= 2 {
			sh := mix64(w0 ~ mix64(w1 + 0x9e3779b97f4a7c15) ~ mix64(h + 0x3c6ef372fe94f82a))
			// insert into ascending bottom-k (distinct)
			dup := false
			for i in 0 ..< n do if out[i] == sh { dup = true; break }
			if !dup {
				if n < R4_SKETCH_K {
					out[n] = sh
					n += 1
				} else if sh < out[n - 1] {
					out[n - 1] = sh
				} else {
					dup = true
				}
				if !dup {
					j := n - 1
					for j > 0 && out[j] < out[j - 1] {
						out[j], out[j - 1] = out[j - 1], out[j]
						j -= 1
					}
				}
			}
		}
		w0, w1 = w1, h
		have = min(have + 1, 2)
	}
	return n
}

// Bottom-k Jaccard estimate (exact when both sketches hold every shingle).
sketch_jaccard :: proc "contextless" (a: []u64, b: []u64) -> f32 {
	if len(a) == 0 || len(b) == 0 do return 0
	k := R4_SKETCH_K
	i, j, u, both := 0, 0, 0, 0
	for u < k && (i < len(a) || j < len(b)) {
		if j >= len(b) || (i < len(a) && a[i] < b[j]) {
			i += 1
		} else if i >= len(a) || b[j] < a[i] {
			j += 1
		} else {
			both += 1
			i += 1
			j += 1
		}
		u += 1
	}
	if u == 0 do return 0
	return f32(both) / f32(u)
}

// Populate the menu from a ranked list. Requires `plan` for q_g(d) and the query surface.
assembly_prepare_menu :: proc(
	ctx:     ^Resolve_Context,
	ws:      ^Resolve_Workspace,
	plan:    ^sw.Query_Plan,
	profile: Resolve_Profile,
	ranked:  []sy.Scored_Hit,
	k_m:     int,
	budget:  Assembly_Budget,
) {
	wi := ctx.weave
	idx := &wi.core
	km := min(min(k_m, R4_KM_MAX), len(ranked))
	ws.menu_n = 0
	costs: [R4_KM_MAX]u64
	for i in 0 ..< km {
		ext := ranked[i].doc_id
		mi := &ws.menu[ws.menu_n]
		mi^ = {}
		mi.ext_id = ext
		mi.rank = i
		mi.score = ranked[i].score
		meta := Resolve_Doc_Meta{}
		if int(ext) < len(ctx.meta) do meta = ctx.meta[ext]
		mi.cost_bytes = u64(meta.text_bytes) + (u64(meta.attachment_bytes) if budget.atomic_objects else 0)
		mi.tokens = u64(meta.text_tokens)
		costs[ws.menu_n] = max(u64(R4_COST_FLOOR), mi.cost_bytes)
		d, ok := idx.ext_to_int[ext]
		qrow := ws.qg[ws.menu_n][:]
		for gi in 0 ..< R4_MAX_GROUPS do qrow[gi] = 0
		if ok do _ = eval_doc_ring2(wi, ws, plan, profile, d, qrow)
		text := ctx.body_text[ext] if int(ext) < len(ctx.body_text) else ""
		mi.sketch_n = build_shingle_sketch(ws, text, &ws.sketch[ws.menu_n])
		ws.menu_n += 1
	}
	// median menu cost (insertion sort of <= 32 values)
	n := ws.menu_n
	for a in 1 ..< n {
		key := costs[a]
		j := a - 1
		for j >= 0 && costs[j] > key {
			costs[j + 1] = costs[j]
			j -= 1
		}
		costs[j + 1] = key
	}
	median: f64 = 64
	if n > 0 {
		median = f64(costs[n / 2]) if n % 2 == 1 else 0.5 * (f64(costs[n / 2 - 1]) + f64(costs[n / 2]))
	}
	median = max(64, median)
	for i in 0 ..< n {
		cb := f64(max(u64(R4_COST_FLOOR), ws.menu[i].cost_bytes))
		ws.menu[i].cost_norm = f32(math.sqrt(cb / median))
	}

	// Pairs over the top P <= 12 highest-w_info visible groups.
	order: [R4_MAX_GROUPS]u8
	nv := plan.visible_groups
	for gi in 0 ..< nv do order[gi] = u8(gi)
	for a in 1 ..< nv {
		key := order[a]
		j := a - 1
		for j >= 0 && (plan.groups[order[j]].w_info < plan.groups[key].w_info || (plan.groups[order[j]].w_info == plan.groups[key].w_info && order[j] > key)) {
			order[j + 1] = order[j]
			j -= 1
		}
		order[j + 1] = key
	}
	p := min(nv, R4_PAIR_GROUPS)
	ws.pair_n = 0
	for a in 0 ..< p {
		for b in a + 1 ..< p {
			gi := order[a]
			gj := order[b]
			ws.pair_i[ws.pair_n] = gi
			ws.pair_j[ws.pair_n] = gj
			ws.pair_w[ws.pair_n] = min(plan.groups[gi].w_info, plan.groups[gj].w_info)
			ws.pair_n += 1
		}
	}
}

// Greedy complementary assembly over the prepared menu.
assembly_run :: proc(ws: ^Resolve_Workspace, plan: ^sw.Query_Plan, budget: Assembly_Budget) -> (res: Assembly_Result) {
	n := ws.menu_n
	if n == 0 || budget.item_budget <= 0 do return res
	for i in 0 ..< n do ws.menu[i].selected = false
	nv := plan.visible_groups
	for gi in 0 ..< nv do ws.c1[gi] = 0
	for pi in 0 ..< ws.pair_n do ws.c2[pi] = 0
	w_vis := max(R4_EPS, plan.total_vis_info)
	w_pairs: f32 = 0
	for pi in 0 ..< ws.pair_n do w_pairs += ws.pair_w[pi]
	s_max := ws.menu[0].score
	s_min := ws.menu[0].score
	for i in 0 ..< n {
		s_max = max(s_max, ws.menu[i].score)
		s_min = min(s_min, ws.menu[i].score)
	}

	fits :: proc "contextless" (mi: ^Menu_Item, res: ^Assembly_Result, budget: Assembly_Budget) -> bool {
		if res.count >= budget.item_budget do return false
		if res.bytes + mi.cost_bytes > budget.byte_budget do return false
		if res.tokens + mi.tokens > budget.token_budget do return false
		return true
	}

	take :: proc(ws: ^Resolve_Workspace, plan: ^sw.Query_Plan, res: ^Assembly_Result, i: int, u: f32) {
		mi := &ws.menu[i]
		mi.selected = true
		res.ids[res.count] = mi.ext_id
		res.u_marg[res.count] = u
		res.count += 1
		res.bytes += mi.cost_bytes
		res.tokens += mi.tokens
		for gi in 0 ..< plan.visible_groups do ws.c1[gi] = max(ws.c1[gi], ws.qg[i][gi])
		for pi in 0 ..< ws.pair_n {
			v := min(ws.qg[i][ws.pair_i[pi]], ws.qg[i][ws.pair_j[pi]])
			ws.c2[pi] = max(ws.c2[pi], v)
		}
	}

	marg :: proc(ws: ^Resolve_Workspace, plan: ^sw.Query_Plan, i: int, s_min, s_max, w_vis, w_pairs: f32) -> f32 {
		mi := &ws.menu[i]
		r_hat := clamp((mi.score - s_min) / max(R4_EPS, s_max - s_min), 0, 1)
		d1: f32 = 0
		for gi in 0 ..< plan.visible_groups {
			d1 += plan.groups[gi].w_info * max(0, ws.qg[i][gi] - ws.c1[gi])
		}
		d1 = clamp(d1 / w_vis, 0, 1)
		d2: f32 = 0
		for pi in 0 ..< ws.pair_n {
			v := min(ws.qg[i][ws.pair_i[pi]], ws.qg[i][ws.pair_j[pi]])
			d2 += ws.pair_w[pi] * max(0, v - ws.c2[pi])
		}
		d2 = clamp(d2 / max(R4_EPS, w_pairs), 0, 1)
		red: f32 = 0
		for j in 0 ..< ws.menu_n {
			if !ws.menu[j].selected do continue
			red = max(red, sketch_jaccard(ws.sketch[i][:mi.sketch_n], ws.sketch[j][:ws.menu[j].sketch_n]))
		}
		novelty := R4_NOVELTY_FLOOR + (1 - R4_NOVELTY_FLOOR) * (1 - red)
		return (R4_W_RANK * r_hat + R4_W_D1 * d1 + R4_W_D2 * d2) * novelty
	}

	// Anchor: highest-ranked budget-fitting candidate.
	anchor := -1
	for i in 0 ..< n {
		if fits(&ws.menu[i], &res, budget) {
			anchor = i
			break
		}
	}
	if anchor < 0 do return res
	take(ws, plan, &res, anchor, marg(ws, plan, anchor, s_min, s_max, w_vis, w_pairs))

	for {
		best := -1
		best_ratio: f32 = -1
		best_u: f32 = 0
		for i in 0 ..< n {
			mi := &ws.menu[i]
			if mi.selected || !fits(mi, &res, budget) do continue
			u := marg(ws, plan, i, s_min, s_max, w_vis, w_pairs)
			ratio := u / max(R4_EPS, mi.cost_norm)
			if ratio > best_ratio {
				best_ratio = ratio
				best = i
				best_u = u
			}
		}
		if best < 0 do break
		if budget.adaptive_stop && best_u < R4_ADAPTIVE_STOP {
			res.stopped_adaptive = true
			break
		}
		take(ws, plan, &res, best, best_u)
	}
	return res
}

// Marginal body redundancy of `a` against the single item `b` (exposed for tests).
red_body_pair :: proc(ws: ^Resolve_Workspace, text_a, text_b: string) -> f32 {
	sa, sb: [R4_SKETCH_K]u64
	na := build_shingle_sketch(ws, text_a, &sa)
	nb := build_shingle_sketch(ws, text_b, &sb)
	return sketch_jaccard(sa[:na], sb[:nb])
}

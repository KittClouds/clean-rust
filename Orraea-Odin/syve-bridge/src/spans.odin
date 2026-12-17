package syve_bridge

// Lazy span-level Text_Handles (v0.3).
//
// Ranking is unchanged: Stage 1 scores whole documents exactly as in v0.1/v0.2, and no span postings are indexed.
// After ranking, each of the final top-k hits is parsed by pharos-substrate (parse_structural_substrate) and its
// paragraphs are scored against the compiled Ring 2 query plan. A paragraph's score is the information mass of the
// distinct visible query groups it covers: sum over covered groups g of w_info(g) * q_group_mult(g).
// Span tokens are mapped through the same namespaces as the plan (literal, sep-norm and fused for compound
// identifiers, protected stem otherwise), so a paragraph matches exactly the terms the document was ranked on.
// The best paragraph (ties: earliest) becomes hit.span; a hit with no covering paragraph keeps the whole-document
// span. Work is O(k * document bytes) per query, and the workspace is reused (0 steady-state allocations once warm).

import sw "../../syve-weave/src"
import sub "../../pharos-substrate/src"
import ing "../../pharos-ingest/src"

Span_Kind :: enum u8 {
	Document  = 0, // whole-document handle (not refined, or no paragraph covers a query group)
	Paragraph = 1, // structural paragraph from pharos-substrate
}

// Same query as bridge_query, then refines each returned hit to its best paragraph.
bridge_query_spans :: proc(
	b:         ^Bridge_Index,
	bws:       ^Bridge_Workspace,
	st:        ^sub.Source_Table,
	view:      ^ing.Reader_Cohort_View,
	query:     string,
	principal: u64,
	k:         int,
	policy:    sub.Read_Policy,
) -> []Bridge_Hit {
	hits := bridge_query(b, bws, st, view, query, principal, k, policy)
	if len(hits) == 0 || hits[0].status == .Cohort_Mismatch do return hits
	bws.plan = sw.weave_compile_query(&b.weave, query, BRIDGE_COVERAGE)
	for &h in hits do refine_hit_span(b, bws, st, &h)
	return hits
}

@(private = "file")
refine_hit_span :: proc(b: ^Bridge_Index, bws: ^Bridge_Workspace, st: ^sub.Source_Table, h: ^Bridge_Hit) {
	h.span = h.handle
	h.span_kind = .Document
	h.span_groups = 0
	if bws.plan.visible_groups == 0 do return
	if sub.parse_structural_substrate(st, h.rev_id, sub.DEFAULT_CHUNKER_CONFIG, &bws.span_sc, &bws.span_sub) != .Ok do return
	bytes, ok := sub.source_get_bytes(st, h.rev_id)
	if !ok do return

	best := -1
	best_score: f32 = 0
	best_groups: u16 = 0
	for pi in 0 ..< len(bws.span_sub.paragraphs) {
		ph := bws.span_sub.paragraphs[pi].handle
		if ph.end_byte <= ph.start_byte || int(ph.end_byte) > len(bytes) do continue
		score, groups := score_span_text(&b.weave, &bws.plan, string(bytes[ph.start_byte:ph.end_byte]))
		if score > best_score {
			best, best_score, best_groups = pi, score, groups
		}
	}
	if best >= 0 {
		h.span = bws.span_sub.paragraphs[best].handle
		h.span_kind = .Paragraph
		h.span_groups = best_groups
	}
}

// Information mass of the distinct visible query groups covered by `text`.
score_span_text :: proc(wi: ^sw.Weave_Index, plan: ^sw.Query_Plan, text: string) -> (score: f32, groups: u16) {
	covered: [sw.MAX_WEAVE_GROUPS / 64]u64
	low_buf, sep_buf, fus_buf, stem_buf: [sw.MAX_TOK_LEN]u8

	pos := 0
	for {
		sp, ok := sw.next_raw_token(text, &pos)
		if !ok do break
		raw := text[sp.start:sp.end]
		ll := sw.write_lowercased(raw, &low_buf)
		if ll == 0 do continue

		tids: [3]u32
		nt := 0
		if tid, found := wi.ns_term_map[sw.ns_hash64(sw.NS_LITERAL, low_buf[:ll])]; found {
			tids[nt] = tid
			nt += 1
		}
		if wi.opts.enable_compound_v02 && sw.is_compound_identifier(raw) {
			if sl := sw.write_sep_normalized(raw, &sep_buf); sl > 0 {
				if tid, found := wi.ns_term_map[sw.ns_hash64(sw.NS_SEP_NORM, sep_buf[:sl])]; found {
					tids[nt] = tid
					nt += 1
				}
			}
			if fl := sw.write_fused_canonical(raw, &fus_buf); fl > 0 {
				if tid, found := wi.ns_term_map[sw.ns_hash64(sw.NS_FUSED, fus_buf[:fl])]; found {
					tids[nt] = tid
					nt += 1
				}
			}
		} else if wi.opts.enable_stemming {
			if stl, elig := sw.stem_ascii_inflection(raw, &stem_buf); elig {
				if tid, found := wi.ns_term_map[sw.ns_hash64(sw.NS_STEM, stem_buf[:stl])]; found {
					tids[nt] = tid
					nt += 1
				}
			}
		}
		if nt == 0 do continue

		for gi in 0 ..< plan.total_groups {
			word, bit := gi / 64, u64(1) << u64(gi % 64)
			if covered[word] & bit != 0 do continue
			g := &plan.groups[gi]
			if !g.visible do continue
			hit := false
			for e in 0 ..< int(g.exp_count) {
				for ti in 0 ..< nt do if g.exps[e].term_id == tids[ti] do hit = true
			}
			if hit {
				covered[word] |= bit
				w := g.w_info if g.w_info > 0 else 1
				score += w * g.q_group_mult
				groups += 1
			}
		}
	}
	return score, groups
}

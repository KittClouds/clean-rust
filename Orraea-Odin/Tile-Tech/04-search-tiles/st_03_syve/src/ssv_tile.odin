package st_syve

// Wraps syve (index_build, block_codec, traverse, wtaat, scorers) read-only.
//
// The oracle here is exhaustive: it scores every document with its own loop,
// its own query-term normalisation and its own sort, using the donor's scalar
// score_posting for the per-posting gain and the donor's prior scale. It
// therefore checks traversal, pruning, ACL filtering, aggregation, top-k and
// tie order, and SIMD-versus-scalar parity. It does NOT re-derive the scoring
// formulas, so it says nothing about ranking quality or formula correctness.
//
// Scores are compared bit for bit.

import sv "syv:."
import "core:slice"

// ---- deterministic RNG + tally ----

Ssv_Rng :: struct { s: u64 }

ssv_rng_next :: proc "contextless" (r: ^Ssv_Rng) -> u64 {
	x := r.s
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	r.s = x
	return x
}

ssv_rng_below :: proc "contextless" (r: ^Ssv_Rng, n: int) -> int {
	return int(ssv_rng_next(r) % u64(n))
}

Ssv_Section :: enum u8 { Search, Router, Codec, Refusal }

Ssv_Tally :: struct {
	cases:          u32,
	mismatches:     u32,
	comparisons:    u64,
	first_bad_case: i32,
}

Ssv_Ctx :: struct {
	tally:            [Ssv_Section]Ssv_Tally,
	digest:           u64,
	queries:          u32,
	searches:         u32,
	hits_compared:    u64,
	scorer_mask:      u32,
	pruned_runs:      u32, // searches that really ran BMW, BMM or windowed TAAT
	bound_skips:      u64, // blocks or windows those runs skipped on a score bound
	tie_queries:      u32, // queries whose top-k held at least two equal scores
	router_modes:     u32, // bit per Traversal_Mode chosen by Adaptive on the large corpus
}

ssv_mix :: proc "contextless" (c: ^Ssv_Ctx, v: u64) {
	c.digest = (c.digest ~ v) * 0x100000001b3
}

ssv_check :: proc "contextless" (c: ^Ssv_Ctx, sec: Ssv_Section, case_idx: int, ok: bool) {
	t := &c.tally[sec]
	t.comparisons += 1
	if !ok {
		if t.mismatches == 0 {
			t.first_bad_case = i32(case_idx)
		}
		t.mismatches += 1
	}
}

// ---- corpus generation ----

SSV_SCORERS :: 13

Ssv_Corpus :: struct {
	docs:     [dynamic]sv.Raw_Doc,
	postings: [dynamic]sv.Raw_Posting, // all terms back to back
	spans:    [dynamic][2]int,         // per term: offset, count
	terms:    [dynamic]sv.Raw_Term_Input,
}

@(private)
ssv_corpus_destroy :: proc(k: ^Ssv_Corpus) {
	delete(k.docs)
	delete(k.postings)
	delete(k.spans)
	delete(k.terms)
}

// Small value sets for lengths and term frequencies make exact score ties common.
@(private)
ssv_gen_corpus :: proc(rng: ^Ssv_Rng, k: ^Ssv_Corpus, n_docs, n_terms: int) {
	clear(&k.docs)
	clear(&k.postings)
	clear(&k.spans)
	clear(&k.terms)
	varied := ssv_rng_below(rng, 3) == 0
	id := u32(ssv_rng_below(rng, 50))
	for _ in 0 ..< n_docs {
		d := sv.Raw_Doc{ext_doc_id = id}
		id += 1 + u32(ssv_rng_below(rng, 3))
		d.acl_mask = u64(1) << uint(ssv_rng_below(rng, 4))
		if ssv_rng_below(rng, 4) == 0 { d.acl_mask |= u64(1) << 7 }
		for f in 0 ..< sv.MAX_FIELDS {
			if f == 2 && ssv_rng_below(rng, 3) == 0 { continue }
			d.field_len[f] = u32(8 << uint(ssv_rng_below(rng, 3)))
			if varied { d.field_len[f] = u32(4 + ssv_rng_below(rng, 900)) }
		}
		append(&k.docs, d)
	}
	// external ids are shuffled so input order, id order and internal order differ
	for i := len(k.docs) - 1; i > 0; i -= 1 {
		j := ssv_rng_below(rng, i + 1)
		k.docs[i].ext_doc_id, k.docs[j].ext_doc_id = k.docs[j].ext_doc_id, k.docs[i].ext_doc_id
	}
	for t in 0 ..< n_terms {
		off := len(k.postings)
		every := 1 + ssv_rng_below(rng, 6) // 1 = in every document
		if t == n_terms - 1 && ssv_rng_below(rng, 4) == 0 { every = n_docs + 7 } // may be empty
		for d in k.docs {
			if ssv_rng_below(rng, every) != 0 { continue }
			p := sv.Raw_Posting{ext_doc_id = d.ext_doc_id}
			f := ssv_rng_below(rng, sv.MAX_FIELDS)
			p.tf[f] = u16(1 + ssv_rng_below(rng, 3))
			p.tf[3] = u16(ssv_rng_below(rng, 4))
			if ssv_rng_below(rng, 300) == 0 { p.tf[3] = u16(255 + ssv_rng_below(rng, 500)) } // overflow lane
			append(&k.postings, p)
		}
		append(&k.spans, [2]int{off, len(k.postings) - off})
	}
	for s, t in k.spans {
		append(&k.terms, sv.Raw_Term_Input{term_hash = u64(t + 1) * 0x9E37_79B9, postings = k.postings[s[0] : s[0] + s[1]]})
	}
}

@(private)
ssv_weights := [sv.MAX_FIELDS]f32{3.0, 2.0, 1.5, 1.0}

// ---- exhaustive oracle ----

Ssv_Oracle :: struct {
	score:   []f32,
	seen:    []bool,
	touched: [dynamic]u32,
	hits:    [dynamic]sv.Scored_Hit,
	q:       [sv.MAX_QUERY_TERMS]sv.Query_Term,
}

@(private)
ssv_oracle_destroy :: proc(o: ^Ssv_Oracle) {
	delete(o.score)
	delete(o.seen)
	delete(o.touched)
	delete(o.hits)
}

@(private)
ssv_oracle_search :: proc(o: ^Ssv_Oracle, idx: ^sv.Syve_Index, k: ^Ssv_Corpus, terms: []sv.Query_Term, acl: u64, top: int, scorer: sv.Scorer_Kind) {
	clear(&o.hits)
	if top <= 0 || acl == 0 { return }
	if len(o.score) < int(idx.num_docs) {
		delete(o.score)
		delete(o.seen)
		o.score = make([]f32, idx.num_docs)
		o.seen = make([]bool, idx.num_docs)
	}

	// query normalisation: drop unknown ids, non-positive weight means 1, merge repeats
	n := 0
	sum: f32 = 0
	for qt in terms {
		if int(qt.term_id) >= len(k.spans) { continue }
		if n >= sv.MAX_QUERY_TERMS { break }
		w: f32 = qt.q_weight
		if !(w > 0) { w = 1 }
		merged := false
		for j in 0 ..< n {
			if o.q[j].term_id == qt.term_id && o.q[j].group_id == qt.group_id {
				o.q[j].q_weight += w
				merged = true
				break
			}
		}
		if !merged {
			o.q[n] = sv.Query_Term{term_id = qt.term_id, q_weight = w, group_id = qt.group_id}
			n += 1
		}
		sum += w
	}

	prior := sv.scorer_prior_scale(idx, scorer) * sum
	tfs: [sv.MAX_FIELDS][sv.BLOCK_SIZE]u16
	clear(&o.touched)
	for qt in o.q[:n] {
		span := k.spans[qt.term_id]
		meta := &idx.terms[qt.term_id]
		for p in k.postings[span[0] : span[0] + span[1]] {
			d := idx.ext_to_int[p.ext_doc_id]
			mask := u8(0)
			indexed := false
			for f in 0 ..< sv.MAX_FIELDS {
				tfs[f][0] = p.tf[f]
				if p.tf[f] > 0 {
					mask |= u8(1) << uint(f)
					if idx.docs_cold[d].field_len[f] > 0 { indexed = true }
				}
			}
			dh := &idx.docs_hot[d]
			if !indexed || (dh.acl_mask & acl) == 0 { continue }
			gain := qt.q_weight * sv.score_posting(idx, d, &tfs, 0, mask, meta, scorer)
			if !o.seen[d] {
				o.seen[d] = true
				o.score[d] = prior * dh.log2_beta + gain
				append(&o.touched, d)
			} else {
				o.score[d] += gain
			}
		}
	}
	for d in o.touched {
		o.seen[d] = false
		s := o.score[d]
		append(&o.hits, sv.Scored_Hit{doc_id = idx.docs_hot[d].ext_doc_id, score = s, order_key = sv.score_order_key(s)})
	}
	slice.sort_by(o.hits[:], proc(a, b: sv.Scored_Hit) -> bool {
		if a.order_key != b.order_key { return a.order_key > b.order_key }
		return a.doc_id < b.doc_id
	})
	if len(o.hits) > top { resize(&o.hits, top) }
}

@(private)
ssv_hits_equal :: proc "contextless" (a, b: []sv.Scored_Hit) -> bool {
	if len(a) != len(b) { return false }
	for i in 0 ..< len(a) {
		if a[i].doc_id != b[i].doc_id || a[i].order_key != b[i].order_key { return false }
		if transmute(u32)a[i].score != transmute(u32)b[i].score { return false }
	}
	return true
}

@(private)
ssv_note_oracle :: proc "contextless" (c: ^Ssv_Ctx, hits: []sv.Scored_Hit) {
	c.queries += 1
	h := u64(len(hits))
	tie := false
	for x, i in hits {
		h = h * 1099511628211 + (u64(x.doc_id) << 32 | u64(x.order_key))
		if i > 0 && hits[i - 1].order_key == x.order_key { tie = true }
	}
	if tie { c.tie_queries += 1 }
	ssv_mix(c, h)
}

@(private)
ssv_compare_mode :: proc(
	c: ^Ssv_Ctx, sec: Ssv_Section, ci: int,
	idx: ^sv.Syve_Index, ws: ^sv.Scorer_Workspace, terms: []sv.Query_Term,
	acl: u64, top: int, scorer: sv.Scorer_Kind, mode: sv.Traversal_Mode,
	want: []sv.Scored_Hit, out: ^[dynamic]sv.Scored_Hit,
) -> sv.Search_Stats {
	stats := sv.syve_search(idx, ws, terms, acl, top, scorer, mode, out)
	ssv_check(c, sec, ci, ssv_hits_equal(out[:], want))
	c.searches += 1
	c.hits_compared += u64(len(want))
	if stats.mode_used == .Block_Max_WAND || stats.mode_used == .Block_Max_MaxScore || stats.mode_used == .Windowed_TAAT {
		c.pruned_runs += 1
		c.bound_skips += stats.blocks_bound_skipped
	}
	return stats
}

@(private)
ssv_gen_query :: proc(rng: ^Ssv_Rng, buf: []sv.Query_Term, n_terms: int) -> int {
	n := 1 + ssv_rng_below(rng, 6)
	if ssv_rng_below(rng, 8) == 0 { n = 13 + ssv_rng_below(rng, 6) } // long query, many repeats
	for i in 0 ..< n {
		t := u32(ssv_rng_below(rng, n_terms))
		if ssv_rng_below(rng, 10) == 0 { t = u32(n_terms + ssv_rng_below(rng, 3)) } // unknown id
		w: f32 = 1
		switch ssv_rng_below(rng, 6) {
		case 0: w = 0.25
		case 1: w = 2.5
		case 2: w = 0 // treated as 1
		}
		buf[i] = sv.Query_Term{term_id = t, q_weight = w, group_id = u8(ssv_rng_below(rng, 2))}
	}
	return n
}

// ---- Section A: every traversal mode against the exhaustive oracle ----

@(private)
ssv_section_search :: proc(c: ^Ssv_Ctx) {
	rng := Ssv_Rng{s = SSV_SEED_ROOT ~ 0xA1}
	k: Ssv_Corpus
	o: Ssv_Oracle
	out: [dynamic]sv.Scored_Hit
	defer {
		ssv_corpus_destroy(&k)
		ssv_oracle_destroy(&o)
		delete(out)
	}
	ws := new(sv.Scorer_Workspace)
	defer free(ws)
	ws^ = sv.workspace_init(1, 64)
	defer sv.workspace_destroy(ws)
	qbuf: [32]sv.Query_Term

	modes := [5]sv.Traversal_Mode{.Exhaustive_TAAT, .Block_Max_WAND, .Block_Max_MaxScore, .Windowed_TAAT, .Adaptive}

	for ci in 0 ..< SSV_CASE_TARGET {
		c.tally[.Search].cases += 1
		n_docs := 1 + ssv_rng_below(&rng, 120)
		if ci % 2 == 0 { n_docs = 300 + ssv_rng_below(&rng, 500) } // several 128-posting blocks
		n_terms := 2 + ssv_rng_below(&rng, 7)
		ssv_gen_corpus(&rng, &k, n_docs, n_terms)
		scorer := sv.Scorer_Kind(ci % SSV_SCORERS)
		build_with := scorer
		if ci % 5 == 0 { build_with = sv.Scorer_Kind((ci + 7) % SSV_SCORERS) }
		cfg := sv.DEFAULT_INDEX_CONFIG_V13 if ci % 3 != 0 else sv.DEFAULT_INDEX_CONFIG_V12
		idx := sv.syve_build_index(k.docs[:], k.terms[:], ssv_weights, build_with, cfg)
		defer sv.syve_index_destroy(&idx)
		defer free_all(context.temp_allocator)

		if build_with != scorer {
			// bounds tuned for another scorer: pruned modes must fall back to exhaustive
			one := [1]sv.Query_Term{{term_id = 0, q_weight = 1}}
			st := sv.syve_search(&idx, ws, one[:], 0xFF, 5, scorer, .Block_Max_WAND, &out)
			ssv_check(c, .Search, ci, st.mode_used == .Exhaustive_TAAT)
			sv.syve_retune_scorer(&idx, scorer)
		}
		c.scorer_mask |= u32(1) << uint(scorer)
		idx.adaptive_cfg.wtaat_window = 64 << uint(ssv_rng_below(&rng, 3))

		for _ in 0 ..< 6 {
			nq := ssv_gen_query(&rng, qbuf[:], n_terms)
			acl := u64(0xFF)
			switch ssv_rng_below(&rng, 4) {
			case 0: acl = u64(1) << uint(ssv_rng_below(&rng, 4))
			case 1: acl = u64(1) << 7
			}
			top := 1 + ssv_rng_below(&rng, 12)
			if ssv_rng_below(&rng, 10) == 0 { top = n_docs + 5 }
			ssv_oracle_search(&o, &idx, &k, qbuf[:nq], acl, top, scorer)
			ssv_note_oracle(c, o.hits[:])
			for mode in modes {
				_ = ssv_compare_mode(c, .Search, ci, &idx, ws, qbuf[:nq], acl, top, scorer, mode, o.hits[:], &out)
			}
		}
	}
}

// ---- Section B: the Adaptive router needs at least 32768 documents to leave TAAT ----

SSV_ROUTER_DOCS :: 33_000

@(private)
ssv_section_router :: proc(c: ^Ssv_Ctx) {
	rng := Ssv_Rng{s = SSV_SEED_ROOT ~ 0xB2}
	k: Ssv_Corpus
	o: Ssv_Oracle
	out: [dynamic]sv.Scored_Hit
	defer {
		ssv_corpus_destroy(&k)
		ssv_oracle_destroy(&o)
		delete(out)
	}
	clear(&k.docs)
	for i in 0 ..< SSV_ROUTER_DOCS {
		d := sv.Raw_Doc{ext_doc_id = u32(i), acl_mask = 1 | (u64(1) << uint(1 + ssv_rng_below(&rng, 3)))}
		for f in 0 ..< sv.MAX_FIELDS { d.field_len[f] = u32(8 << uint(ssv_rng_below(&rng, 3))) }
		append(&k.docs, d)
	}
	// 16 sparse terms, each about 1 document in 40
	for t in 0 ..< 16 {
		off := len(k.postings)
		for i := ssv_rng_below(&rng, 40); i < SSV_ROUTER_DOCS; i += 1 + ssv_rng_below(&rng, 79) {
			p := sv.Raw_Posting{ext_doc_id = u32(i)}
			p.tf[3] = u16(1 + ssv_rng_below(&rng, 3 + t % 3))
			append(&k.postings, p)
		}
		append(&k.spans, [2]int{off, len(k.postings) - off})
	}
	for s, t in k.spans {
		append(&k.terms, sv.Raw_Term_Input{term_hash = u64(t + 1), postings = k.postings[s[0] : s[0] + s[1]]})
	}

	ws := new(sv.Scorer_Workspace)
	defer free(ws)
	ws^ = sv.workspace_init(SSV_ROUTER_DOCS, 64)
	defer sv.workspace_destroy(ws)
	idx := sv.syve_build_index(k.docs[:], k.terms[:], ssv_weights, .ZF_BXQ_Plus)
	defer sv.syve_index_destroy(&idx)
	defer free_all(context.temp_allocator)
	qbuf: [16]sv.Query_Term

	for ci in 0 ..< 24 {
		c.tally[.Router].cases += 1
		nq := 0
		switch ci % 3 {
		case 0: nq = 1 + ssv_rng_below(&rng, 4)  // short
		case 1: nq = 5 + ssv_rng_below(&rng, 8)  // middle
		case 2: nq = 13 + ssv_rng_below(&rng, 4) // long
		}
		first := ssv_rng_below(&rng, 16)
		for i in 0 ..< nq { qbuf[i] = sv.Query_Term{term_id = u32((first + i) % 16), q_weight = 1} }
		acl := u64(1) if ci % 4 != 3 else u64(1) << 2 // universal bit, or a restricted one
		top := 1 + ssv_rng_below(&rng, 20)
		ssv_oracle_search(&o, &idx, &k, qbuf[:nq], acl, top, .ZF_BXQ_Plus)
		ssv_note_oracle(c, o.hits[:])
		st := ssv_compare_mode(c, .Router, ci, &idx, ws, qbuf[:nq], acl, top, .ZF_BXQ_Plus, .Adaptive, o.hits[:], &out)
		c.router_modes |= u32(1) << uint(st.mode_used)
		for mode in ([3]sv.Traversal_Mode{.Block_Max_WAND, .Block_Max_MaxScore, .Windowed_TAAT}) {
			_ = ssv_compare_mode(c, .Router, ci, &idx, ws, qbuf[:nq], acl, top, .ZF_BXQ_Plus, mode, o.hits[:], &out)
		}
	}
}

// ---- Section C: posting block codec round trip, every delta width 0..32 ----

@(private)
ssv_section_codec :: proc(c: ^Ssv_Ctx) {
	rng := Ssv_Rng{s = SSV_SEED_ROOT ~ 0xC3}
	arena: [dynamic]u8
	defer delete(arena)
	docs: [sv.BLOCK_SIZE]u32
	tfs: [sv.BLOCK_SIZE][sv.MAX_FIELDS]u16
	out_docs: [sv.BLOCK_SIZE]u32
	out_tfs: [sv.MAX_FIELDS][sv.BLOCK_SIZE]u16

	CASES :: 33 * 24
	for ci in 0 ..< CASES {
		c.tally[.Codec].cases += 1
		w := ci % 33
		n := 1 + ssv_rng_below(&rng, sv.BLOCK_SIZE)
		if ci % 11 == 0 { n = sv.BLOCK_SIZE }
		if w > 0 && n < 2 { n = 2 }
		limit := (u64(1) << uint(w)) - 1
		// one delta of exactly w bits; the rest small enough that the ids stay in u32
		small := max(u64(1), min(limit, (u64(1) << 32) / 400))
		wide_at := 1 + ssv_rng_below(&rng, max(1, n - 1))
		cur := u64(ssv_rng_below(&rng, 1000))
		if w == 32 { cur = 0 }
		for i in 0 ..< n {
			if i > 0 && w > 0 {
				d := 1 + ssv_rng_next(&rng) % small
				if i == wide_at {
					d = u64(1) << uint(w - 1)
					room := u64(max(u32)) - cur - u64(n) * small
					if d < limit && room > d { d += ssv_rng_next(&rng) % min(room - d, limit - d + 1) }
				}
				cur += min(d, limit)
			}
			docs[i] = u32(cur)
		}
		field_bits := ssv_rng_below(&rng, 16)
		for i in 0 ..< n {
			tfs[i] = {}
			for f in 0 ..< sv.MAX_FIELDS {
				if (field_bits & (1 << uint(f))) == 0 { continue }
				tfs[i][f] = u16(ssv_rng_below(&rng, 5))
				if ssv_rng_below(&rng, 12) == 0 { tfs[i][f] = u16(253 + ssv_rng_below(&rng, 4)) }
				if ssv_rng_below(&rng, 40) == 0 { tfs[i][f] = max(u16) }
			}
		}
		mask := u8(0)
		for i in 0 ..< n {
			for f in 0 ..< sv.MAX_FIELDS {
				if tfs[i][f] > 0 { mask |= u8(1) << uint(f) }
			}
		}

		// a random prefix checks that payload_offset is honoured
		clear(&arena)
		for _ in 0 ..< ssv_rng_below(&rng, 9) { append(&arena, u8(ssv_rng_next(&rng))) }
		hdr: sv.Posting_Block_Header
		sv.encode_posting_block(&arena, docs[:n], tfs[:n], &hdr)
		got := sv.decode_posting_block(arena[:], &hdr, &out_docs, &out_tfs)

		ssv_check(c, .Codec, ci, got == n && int(hdr.doc_count) == n && hdr.min_doc_id == docs[0] && hdr.max_doc_id == docs[n - 1])
		ssv_check(c, .Codec, ci, hdr.active_fields_mask == mask && (n < 2 || int(hdr.delta_width_bits) == w))
		same := true
		for i in 0 ..< n {
			if out_docs[i] != docs[i] { same = false }
			for f in 0 ..< sv.MAX_FIELDS {
				if (mask & (u8(1) << uint(f))) != 0 && out_tfs[f][i] != tfs[i][f] { same = false }
			}
		}
		ssv_check(c, .Codec, ci, same)
		ssv_mix(c, u64(len(arena)) << 16 | u64(hdr.delta_width_bits) << 8 | u64(mask))
	}
}

// ---- fail-closed refusals ----

SSV_REFUSALS_EXPECTED :: u8(8)

@(private)
ssv_refusals :: proc(c: ^Ssv_Ctx) -> (n: u8) {
	c.tally[.Refusal].cases += 1
	docs := [2]sv.Raw_Doc{
		{ext_doc_id = 1, acl_mask = 1, field_len = {4, 4, 4, 4}},
		{ext_doc_id = 2, acl_mask = 2, field_len = {4, 4, 4, 4}},
	}
	posts := [2]sv.Raw_Posting{{ext_doc_id = 1, tf = {0, 0, 0, 1}}, {ext_doc_id = 2, tf = {0, 0, 0, 1}}}
	ghost := [1]sv.Raw_Posting{{ext_doc_id = 99, tf = {0, 0, 0, 1}}}
	raw := [2]sv.Raw_Term_Input{{term_hash = 1, postings = posts[:]}, {term_hash = 2, postings = ghost[:]}}
	idx := sv.syve_build_index(docs[:], raw[:], ssv_weights)
	defer sv.syve_index_destroy(&idx)
	empty := sv.syve_build_index(nil, raw[:], ssv_weights)
	defer sv.syve_index_destroy(&empty)
	defer free_all(context.temp_allocator)

	ws := new(sv.Scorer_Workspace)
	defer free(ws)
	ws^ = sv.workspace_init(2, 8)
	defer sv.workspace_destroy(ws)
	out: [dynamic]sv.Scored_Hit
	defer delete(out)
	q := [1]sv.Query_Term{{term_id = 0, q_weight = 1}}
	unknown := [1]sv.Query_Term{{term_id = 50, q_weight = 1}}
	ghosted := [1]sv.Query_Term{{term_id = 1, q_weight = 1}}

	// k <= 0, empty ACL, no terms, unknown term, posting for an unknown document, empty index
	_ = sv.syve_search(&idx, ws, q[:], 3, 0, .BXQ_Plus, .Exhaustive_TAAT, &out)
	if len(out) == 0 { n += 1 }
	_ = sv.syve_search(&idx, ws, q[:], 0, 5, .BXQ_Plus, .Exhaustive_TAAT, &out)
	if len(out) == 0 { n += 1 }
	_ = sv.syve_search(&idx, ws, nil, 3, 5, .BXQ_Plus, .Block_Max_WAND, &out)
	if len(out) == 0 { n += 1 }
	_ = sv.syve_search(&idx, ws, unknown[:], 3, 5, .BXQ_Plus, .Block_Max_MaxScore, &out)
	if len(out) == 0 { n += 1 }
	_ = sv.syve_search(&idx, ws, ghosted[:], 3, 5, .BXQ_Plus, .Windowed_TAAT, &out)
	if len(out) == 0 { n += 1 }
	_ = sv.syve_search(&empty, ws, q[:], 3, 5, .BXQ_Plus, .Exhaustive_TAAT, &out)
	if len(out) == 0 { n += 1 }
	_ = sv.syve_search(nil, ws, q[:], 3, 5, .BXQ_Plus, .Exhaustive_TAAT, &out)
	if len(out) == 0 { n += 1 }
	// a principal that may see only doc 2 never receives doc 1
	_ = sv.syve_search(&idx, ws, q[:], 2, 5, .BXQ_Plus, .Block_Max_WAND, &out)
	if len(out) == 1 && out[0].doc_id == 2 { n += 1 }
	ssv_check(c, .Refusal, 0, n == SSV_REFUSALS_EXPECTED)
	return n
}

// ---- tile ----

Ssv_Outcome :: struct {
	mother:       Ssv_Mother_64,
	receipt:      Ssv_Receipt_64,
	state:        Ssv_State_64,
	snap:         [8]u64,
	all_ok:       bool,
	tally:        [Ssv_Section]Ssv_Tally,
	refusals:     u8,
	pruned_runs:  u32,
	bound_skips:  u64,
	tie_queries:  u32,
	router_modes: u32,
}

ssv_run_tile :: proc() -> (out: Ssv_Outcome) {
	c := Ssv_Ctx{digest = 0xcbf29ce484222325}

	ssv_section_search(&c)
	ssv_section_router(&c)
	ssv_section_codec(&c)
	out.refusals = ssv_refusals(&c)
	out.tally = c.tally
	out.pruned_runs = c.pruned_runs
	out.bound_skips = c.bound_skips
	out.tie_queries = c.tie_queries
	out.router_modes = c.router_modes

	cases, mism: u32
	comps: u64
	flags := u32(0)
	checks := u32(0)
	for sec in Ssv_Section {
		t := c.tally[sec]
		cases += t.cases
		mism += t.mismatches
		comps += t.comparisons
		if t.mismatches == 0 && t.comparisons > 0 {
			flags |= u32(1) << uint(sec)
			checks += 1
		}
	}
	out.all_ok = mism == 0 && out.refusals == SSV_REFUSALS_EXPECTED && checks == u32(len(Ssv_Section))
	belnap := SSV_BELNAP_TRUE if out.all_ok else SSV_BELNAP_FALSE

	covered := u32(0)
	for m := c.scorer_mask; m != 0; m &= m - 1 { covered += 1 }

	out.mother = ssv_make_mother(flags, u32(size_of(sv.Syve_Index)), u32(size_of(sv.Scorer_Workspace)))
	out.receipt = Ssv_Receipt_64{
		magic_ver         = SSV_MAGIC,
		belnap            = belnap,
		all_ok            = 1 if out.all_ok else 0,
		refusals_verified = out.refusals,
		defects_recorded  = 0,
		cases_checked     = cases,
		mismatches        = mism,
		search_cases      = c.tally[.Search].cases,
		router_cases      = c.tally[.Router].cases,
		codec_cases       = c.tally[.Codec].cases,
		queries           = c.queries,
		searches          = c.searches,
		scorers_covered   = covered,
		hits_compared     = c.hits_compared,
		output_digest     = c.digest,
		comparisons       = u32(comps),
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = ssv_crc32_bytes(raw_r[:60])

	out.state = Ssv_State_64{
		step_clk       = comps,
		flags          = flags,
		all_ok         = 1 if out.all_ok else 0,
		checks_passed  = checks,
		refusals_seen  = u32(out.refusals),
		last_digest_lo = c.digest,
		last_digest_hi = u64(out.receipt.checksum_crc32),
		rng_state      = SSV_SEED_ROOT,
	}
	out.snap = [8]u64{
		u64(cases),
		u64(mism),
		comps,
		c.digest,
		u64(out.refusals),
		u64(c.queries) | u64(c.searches) << 32,
		c.hits_compared,
		u64(out.receipt.checksum_crc32),
	}
	return out
}

package st_dragonfly_spanner

// Wraps dragonfly-spanner (types, glushkov_compile, spanner_scan, oracle)
// read-only. Every scan is compared with the donor's own oracle_scan; for the
// simple pattern subset (literal, class, any, seq, alt, optional, repeat, gap,
// non-nested capture, region boundary) it is also compared with a backtracking
// matcher written here that shares no code with the donor.
//
// a002 wraps dragonfly-spanner-a002. The wide section now also runs captures
// between long gaps at 64 positions or fewer, and the layer-2 section now also
// runs rules whose states differ only in registers; a001 had to leave both out.

import sp "dfs:."
import "core:slice"

// ---- deterministic RNG + tally ----

Sds_Rng :: struct { s: u64 }

sds_rng_next :: proc "contextless" (r: ^Sds_Rng) -> u64 {
	x := r.s
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	r.s = x
	return x
}

sds_rng_below :: proc "contextless" (r: ^Sds_Rng, n: int) -> int {
	return int(sds_rng_next(r) % u64(n))
}

Sds_Section :: enum u8 { Simple, Layer2, Wide, Limits, Refusal }

Sds_Tally :: struct {
	cases:          u32,
	mismatches:     u32,
	comparisons:    u64,
	first_bad_case: i32,
	known_defect:   u32,
}

Sds_Ctx :: struct {
	tally:          [Sds_Section]Sds_Tally,
	digest:         u64,
	oracle_matches: u64,
	compile_skips:  u32,
}

sds_mix :: proc "contextless" (c: ^Sds_Ctx, v: u64) {
	c.digest = (c.digest ~ v) * 0x100000001b3
}

sds_check :: proc "contextless" (c: ^Sds_Ctx, sec: Sds_Section, case_idx: int, ok: bool) {
	t := &c.tally[sec]
	t.comparisons += 1
	if !ok {
		if t.mismatches == 0 {
			t.first_bad_case = i32(case_idx)
		}
		t.mismatches += 1
	}
}

// ---- own pattern tree for the simple subset ----

Sds_Kind :: enum u8 { Literal, Class, Any, Seq, Alt, Optional, Repeat, Gap, Capture, Region_Start, Region_End }

Sds_Node :: struct {
	kind:     Sds_Kind,
	arg:      u32, // literal id, class id or capture slot
	min, max: u32,
	kids:     [4]int,
	nk:       int,
}

@(private)
sds_add :: proc(pool: ^[dynamic]Sds_Node, n: Sds_Node) -> int {
	append(pool, n)
	return len(pool) - 1
}

SDS_VOCAB   :: 5
SDS_CLASSES :: 4
SDS_SLOTS   :: 3

@(private)
sds_gen_atom :: proc(rng: ^Sds_Rng, pool: ^[dynamic]Sds_Node) -> int {
	switch sds_rng_below(rng, 5) {
	case 0, 1:
		return sds_add(pool, Sds_Node{kind = .Literal, arg = u32(sds_rng_below(rng, SDS_VOCAB))})
	case 2, 3:
		return sds_add(pool, Sds_Node{kind = .Class, arg = u32(sds_rng_below(rng, SDS_CLASSES))})
	}
	return sds_add(pool, Sds_Node{kind = .Any})
}

@(private)
sds_gen :: proc(rng: ^Sds_Rng, pool: ^[dynamic]Sds_Node, depth: int, in_cap: bool) -> int {
	pick := sds_rng_below(rng, 14)
	if depth >= 3 || pick < 4 { return sds_gen_atom(rng, pool) }
	switch pick {
	case 4, 5, 6:
		n := Sds_Node{kind = .Seq, nk = 2 + sds_rng_below(rng, 2)}
		for i in 0 ..< n.nk { n.kids[i] = sds_gen(rng, pool, depth + 1, in_cap) }
		return sds_add(pool, n)
	case 7:
		n := Sds_Node{kind = .Alt, nk = 2 + sds_rng_below(rng, 2)}
		for i in 0 ..< n.nk { n.kids[i] = sds_gen(rng, pool, depth + 1, in_cap) }
		return sds_add(pool, n)
	case 8:
		n := Sds_Node{kind = .Optional, nk = 1}
		n.kids[0] = sds_gen(rng, pool, depth + 1, in_cap)
		return sds_add(pool, n)
	case 9:
		lo := u32(sds_rng_below(rng, 3))
		n := Sds_Node{kind = .Repeat, nk = 1, min = lo, max = lo + u32(sds_rng_below(rng, 3))}
		n.kids[0] = sds_gen(rng, pool, depth + 1, in_cap)
		return sds_add(pool, n)
	case 10:
		lo := u32(sds_rng_below(rng, 3))
		return sds_add(pool, Sds_Node{kind = .Gap, min = lo, max = lo + u32(sds_rng_below(rng, 3))})
	case 11, 12:
		if !in_cap {
			n := Sds_Node{kind = .Capture, nk = 1, arg = u32(sds_rng_below(rng, SDS_SLOTS))}
			n.kids[0] = sds_gen(rng, pool, depth + 1, true)
			return sds_add(pool, n)
		}
	case 13:
		// a boundary next to an atom
		n := Sds_Node{kind = .Seq, nk = 2}
		atom := sds_gen_atom(rng, pool)
		if sds_rng_below(rng, 2) == 0 {
			n.kids[0] = sds_add(pool, Sds_Node{kind = .Region_Start})
			n.kids[1] = atom
		} else {
			n.kids[0] = atom
			n.kids[1] = sds_add(pool, Sds_Node{kind = .Region_End})
		}
		return sds_add(pool, n)
	}
	return sds_gen_atom(rng, pool)
}

@(private)
sds_min_tokens :: proc(pool: []Sds_Node, id: int) -> int {
	n := pool[id]
	switch n.kind {
	case .Literal, .Class, .Any: return 1
	case .Region_Start, .Region_End, .Optional: return 0
	case .Gap: return int(n.min)
	case .Capture: return sds_min_tokens(pool, n.kids[0])
	case .Repeat: return int(n.min) * sds_min_tokens(pool, n.kids[0])
	case .Seq:
		s := 0
		for i in 0 ..< n.nk { s += sds_min_tokens(pool, n.kids[i]) }
		return s
	case .Alt:
		m := sds_min_tokens(pool, n.kids[0])
		for i in 1 ..< n.nk { m = min(m, sds_min_tokens(pool, n.kids[i])) }
		return m
	}
	return 0
}

@(private)
sds_slot_count :: proc(pool: []Sds_Node, id: int) -> int {
	n := pool[id]
	m := 0
	if n.kind == .Capture { m = int(n.arg) + 1 }
	for i in 0 ..< n.nk { m = max(m, sds_slot_count(pool, n.kids[i])) }
	return m
}

// translate own tree to the donor's pattern arena
@(private)
sds_to_donor :: proc(a: ^sp.Pattern_Arena, pool: []Sds_Node, id: int) -> sp.Pat_Id {
	n := pool[id]
	switch n.kind {
	case .Literal:      return sp.pat_literal(a, n.arg)
	case .Class:        return sp.pat_class(a, u8(n.arg))
	case .Any:          return sp.pat_any(a)
	case .Region_Start: return sp.pat_boundary(a, .Region_Start)
	case .Region_End:   return sp.pat_boundary(a, .Region_End)
	case .Gap:          return sp.pat_gap(a, n.min, n.max)
	case .Optional:     return sp.pat_optional(a, sds_to_donor(a, pool, n.kids[0]))
	case .Repeat:       return sp.pat_repeat(a, sds_to_donor(a, pool, n.kids[0]), n.min, n.max)
	case .Capture:      return sp.pat_capture(a, u8(n.arg), sds_to_donor(a, pool, n.kids[0]))
	case .Seq, .Alt:
		ids: [4]sp.Pat_Id
		for i in 0 ..< n.nk { ids[i] = sds_to_donor(a, pool, n.kids[i]) }
		if n.kind == .Seq { return sp.pat_seq(a, ids[:n.nk]) }
		return sp.pat_alt(a, ids[:n.nk])
	}
	return sp.PAT_INVALID
}

// ---- token input ----

Sds_Input :: struct {
	tokens:  [dynamic]sp.Token,
	regions: [dynamic]sp.Region,
}

@(private)
sds_input_destroy :: proc(in_: ^Sds_Input) {
	delete(in_.tokens)
	delete(in_.regions)
}

@(private)
sds_gen_input :: proc(rng: ^Sds_Rng, in_: ^Sds_Input, count, vocab: int, scope: bool) -> sp.Prepared_Input {
	clear(&in_.tokens)
	clear(&in_.regions)
	pos := u32(0)
	for _ in 0 ..< count {
		pos += u32(sds_rng_below(rng, 3))
		ln := u32(sds_rng_below(rng, 5)) // zero-width tokens allowed
		classes := u64(0)
		for b in 0 ..< SDS_CLASSES {
			if sds_rng_below(rng, 3) == 0 { classes |= u64(1) << uint(b) }
		}
		if scope {
			switch sds_rng_below(rng, 6) {
			case 0: classes |= u64(1) << 6 // open
			case 1: classes |= u64(1) << 7 // close
			case 2: classes |= u64(1) << 5 // separator used by gap_without / unordered
			}
		}
		append(&in_.tokens, sp.Token{id = u32(sds_rng_below(rng, vocab)), start = pos, end = pos + ln, classes = classes})
		pos += ln
	}
	first := 0
	for first < count {
		ln := count - first
		if sds_rng_below(rng, 3) == 0 { ln = 1 + sds_rng_below(rng, ln) }
		append(&in_.regions, sp.Region{first = u32(first), end = u32(first + ln)})
		first += ln
	}
	return sp.Prepared_Input{tokens = in_.tokens[:], regions = in_.regions[:], normalization = u32(sds_rng_below(rng, 9)), generation = sds_rng_next(rng)}
}

// ---- own backtracking matcher ----

Sds_Cap :: struct { has: bool, start, end: u32 }

Sds_Hit :: struct {
	rule, region, s, e, bs, be: u32,
	slots:                      int,
	caps:                       [sp.CAPTURE_SLOTS]sp.Capture_Span,
}

Sds_Cont_Kind :: enum u8 { Node, Seq_Rest, Repeat, Cap_End }

Sds_Cont :: struct {
	kind:  Sds_Cont_Kind,
	node:  int,
	count: u32, // next child (Seq_Rest) or iterations done (Repeat)
	start: u32, // capture start
	next:  ^Sds_Cont,
}

Sds_Run :: struct {
	pool:   []Sds_Node,
	tokens: []sp.Token,
	region: sp.Region,
	rule:   u32,
	ridx:   u32,
	start:  u32,
	slots:  int,
	hits:   ^[dynamic]Sds_Hit,
}

@(private)
sds_cap_span :: proc "contextless" (m: ^Sds_Run, c: Sds_Cap) -> sp.Capture_Span {
	if !c.has { return {} }
	out := sp.Capture_Span{has_value = true, token_start = c.start, token_end = c.end}
	if c.start < c.end {
		out.byte_start = m.tokens[c.start].start
		out.byte_end = m.tokens[c.end - 1].end
	} else if c.start < m.region.end {
		out.byte_start = m.tokens[c.start].start
		out.byte_end = out.byte_start
	} else {
		out.byte_start = m.tokens[c.start - 1].end
		out.byte_end = out.byte_start
	}
	return out
}

@(private)
sds_record :: proc(m: ^Sds_Run, pos: u32, caps: [sp.CAPTURE_SLOTS]Sds_Cap) {
	if pos <= m.start { return }
	h := Sds_Hit{rule = m.rule, region = m.ridx, s = m.start, e = pos, bs = m.tokens[m.start].start, be = m.tokens[pos - 1].end, slots = m.slots}
	for i in 0 ..< m.slots { h.caps[i] = sds_cap_span(m, caps[i]) }
	for i := len(m.hits) - 1; i >= 0; i -= 1 {
		o := &m.hits[i]
		if o.rule != h.rule || o.s != h.s { break }
		if o^ == h { return }
	}
	append(m.hits, h)
}

@(private)
sds_step :: proc(m: ^Sds_Run, k: ^Sds_Cont, pos: u32, caps: [sp.CAPTURE_SLOTS]Sds_Cap) {
	if k == nil {
		sds_record(m, pos, caps)
		return
	}
	n := m.pool[k.node]
	switch k.kind {
	case .Seq_Rest:
		if int(k.count) >= n.nk {
			sds_step(m, k.next, pos, caps)
			return
		}
		rest := Sds_Cont{kind = .Seq_Rest, node = k.node, count = k.count + 1, next = k.next}
		child := Sds_Cont{kind = .Node, node = n.kids[k.count], next = &rest}
		sds_step(m, &child, pos, caps)
	case .Repeat:
		if k.count >= n.min { sds_step(m, k.next, pos, caps) }
		if k.count < n.max {
			again := Sds_Cont{kind = .Repeat, node = k.node, count = k.count + 1, next = k.next}
			child := Sds_Cont{kind = .Node, node = n.kids[0], next = &again}
			sds_step(m, &child, pos, caps)
		}
	case .Cap_End:
		c2 := caps
		c2[n.arg] = Sds_Cap{has = true, start = k.start, end = pos}
		sds_step(m, k.next, pos, c2)
	case .Node:
		switch n.kind {
		case .Literal:
			if pos < m.region.end && m.tokens[pos].id == n.arg { sds_step(m, k.next, pos + 1, caps) }
		case .Class:
			if pos < m.region.end && (m.tokens[pos].classes & (u64(1) << n.arg)) != 0 { sds_step(m, k.next, pos + 1, caps) }
		case .Any:
			if pos < m.region.end { sds_step(m, k.next, pos + 1, caps) }
		case .Region_Start:
			if pos == m.region.first { sds_step(m, k.next, pos, caps) }
		case .Region_End:
			if pos == m.region.end { sds_step(m, k.next, pos, caps) }
		case .Gap:
			for g in n.min ..= n.max {
				if pos + g <= m.region.end { sds_step(m, k.next, pos + g, caps) }
			}
		case .Seq:
			c := Sds_Cont{kind = .Seq_Rest, node = k.node, next = k.next}
			sds_step(m, &c, pos, caps)
		case .Alt:
			for i in 0 ..< n.nk {
				c := Sds_Cont{kind = .Node, node = n.kids[i], next = k.next}
				sds_step(m, &c, pos, caps)
			}
		case .Optional:
			sds_step(m, k.next, pos, caps)
			c := Sds_Cont{kind = .Node, node = n.kids[0], next = k.next}
			sds_step(m, &c, pos, caps)
		case .Repeat:
			c := Sds_Cont{kind = .Repeat, node = k.node, next = k.next}
			sds_step(m, &c, pos, caps)
		case .Capture:
			done := Sds_Cont{kind = .Cap_End, node = k.node, start = pos, next = k.next}
			child := Sds_Cont{kind = .Node, node = n.kids[0], next = &done}
			sds_step(m, &child, pos, caps)
		}
	}
}

// (token_start, token_end, rule, captures); unset captures sort first
@(private)
sds_hit_less :: proc(a, b: Sds_Hit) -> bool {
	if a.s != b.s { return a.s < b.s }
	if a.e != b.e { return a.e < b.e }
	if a.rule != b.rule { return a.rule < b.rule }
	for i in 0 ..< min(a.slots, b.slots) {
		x := a.caps[i]
		y := b.caps[i]
		if x.has_value != y.has_value { return !x.has_value }
		if x.token_start != y.token_start { return x.token_start < y.token_start }
		if x.token_end != y.token_end { return x.token_end < y.token_end }
		if x.byte_start != y.byte_start { return x.byte_start < y.byte_start }
		if x.byte_end != y.byte_end { return x.byte_end < y.byte_end }
	}
	return a.slots < b.slots
}

Sds_Rule :: struct {
	id:   u32,
	root: int,
}

@(private)
sds_own_scan :: proc(pool: []Sds_Node, rules: []Sds_Rule, input: ^sp.Prepared_Input, hits: ^[dynamic]Sds_Hit) {
	clear(hits)
	for r in rules {
		slots := sds_slot_count(pool, r.root)
		for reg, ri in input.regions {
			for s in reg.first ..< reg.end {
				m := Sds_Run{pool = pool, tokens = input.tokens, region = reg, rule = r.id, ridx = u32(ri), start = s, slots = slots, hits = hits}
				top := Sds_Cont{kind = .Node, node = r.root}
				sds_step(&m, &top, s, {})
			}
		}
	}
	slice.sort_by(hits[:], sds_hit_less)
}

// ---- comparisons ----

@(private)
sds_view_is :: proc "contextless" (v: sp.Match_View, h: Sds_Hit) -> bool {
	if v.rule != h.rule || v.region != h.region || v.token_start != h.s || v.token_end != h.e { return false }
	if v.byte_start != h.bs || v.byte_end != h.be || len(v.captures) != h.slots { return false }
	for i in 0 ..< h.slots {
		if v.captures[i] != h.caps[i] { return false }
	}
	return true
}

@(private)
sds_equals_own :: proc "contextless" (m: ^sp.Matches, hits: []Sds_Hit) -> bool {
	if sp.matches_len(m) != len(hits) { return false }
	for h, i in hits {
		if !sds_view_is(sp.matches_get(m, i), h) { return false }
	}
	return true
}

@(private)
sds_views_equal :: proc "contextless" (a, b: sp.Match_View) -> bool {
	if a.rule != b.rule || a.region != b.region || a.token_start != b.token_start || a.token_end != b.token_end { return false }
	if a.byte_start != b.byte_start || a.byte_end != b.byte_end || len(a.captures) != len(b.captures) { return false }
	for i in 0 ..< len(a.captures) {
		if a.captures[i] != b.captures[i] { return false }
	}
	return true
}

sds_matches_equal :: proc "contextless" (a, b: ^sp.Matches) -> bool {
	if sp.matches_len(a) != sp.matches_len(b) || a.status.kind != b.status.kind { return false }
	if a.normalization != b.normalization || a.generation != b.generation { return false }
	for i in 0 ..< sp.matches_len(a) {
		if !sds_views_equal(sp.matches_get(a, i), sp.matches_get(b, i)) { return false }
	}
	return true
}

// every record of `part` occurs in `full`
@(private)
sds_is_subset :: proc "contextless" (part, full: ^sp.Matches) -> bool {
	for i in 0 ..< sp.matches_len(part) {
		v := sp.matches_get(part, i)
		found := false
		for j in 0 ..< sp.matches_len(full) {
			if sds_views_equal(v, sp.matches_get(full, j)) {
				found = true
				break
			}
		}
		if !found { return false }
	}
	return true
}

@(private)
sds_hash_matches :: proc "contextless" (c: ^Sds_Ctx, m: ^sp.Matches) {
	h := u64(sp.matches_len(m))
	for i in 0 ..< sp.matches_len(m) {
		v := sp.matches_get(m, i)
		h = h * 1099511628211 + (u64(v.rule) << 48 ~ u64(v.token_start) << 24 ~ u64(v.token_end))
		for cap in v.captures {
			h = h * 31 + (u64(cap.token_start) << 20 ~ u64(cap.token_end) ~ (u64(1) << 40 if cap.has_value else 0))
		}
	}
	sds_mix(c, h)
	c.oracle_matches += u64(sp.matches_len(m))
}

// ---- Sections A + C: simple subset, three-way comparison ----

Sds_Work :: struct {
	pool:       [dynamic]Sds_Node,
	hits:       [dynamic]Sds_Hit,
	input:      Sds_Input,
	sc:         sp.Scratch,
	got:        sp.Matches,
	want:       sp.Matches,
	part:       sp.Matches,
}

@(private)
sds_work_init :: proc(w: ^Sds_Work) {
	w.sc = sp.scratch_init()
	w.got = sp.matches_init()
	w.want = sp.matches_init()
	w.part = sp.matches_init()
}

@(private)
sds_work_destroy :: proc(w: ^Sds_Work) {
	delete(w.pool)
	delete(w.hits)
	sds_input_destroy(&w.input)
	sp.scratch_destroy(&w.sc)
	sp.matches_destroy(&w.got)
	sp.matches_destroy(&w.want)
	sp.matches_destroy(&w.part)
}

// Wraps a nullable tree with a mandatory atom before or after it.
@(private)
sds_non_nullable :: proc(rng: ^Sds_Rng, pool: ^[dynamic]Sds_Node, root: int) -> int {
	if sds_min_tokens(pool[:], root) > 0 { return root }
	atom := sds_add(pool, Sds_Node{kind = .Literal, arg = u32(sds_rng_below(rng, SDS_VOCAB))} if sds_rng_below(rng, 2) == 0 else Sds_Node{kind = .Class, arg = u32(sds_rng_below(rng, SDS_CLASSES))})
	n := Sds_Node{kind = .Seq, nk = 2}
	before := sds_rng_below(rng, 2) == 0
	n.kids[0] = atom if before else root
	n.kids[1] = root if before else atom
	return sds_add(pool, n)
}

@(private)
sds_section_simple :: proc(c: ^Sds_Ctx) {
	rng := Sds_Rng{s = SDS_SEED_ROOT ~ 0xA1}
	w: Sds_Work
	sds_work_init(&w)
	defer sds_work_destroy(&w)

	CASES :: 1200
	for ci in 0 ..< CASES {
		clear(&w.pool)
		arena := sp.pat_arena_init()
		defer sp.pat_arena_destroy(&arena)
		defer free_all(context.temp_allocator)

		rules: [3]Sds_Rule
		donor: [3]sp.Rule
		ids := [3]u32{30, 10, 20}
		nr := 1 + sds_rng_below(&rng, 3)
		for i in 0 ..< nr {
			root := sds_non_nullable(&rng, &w.pool, sds_gen(&rng, &w.pool, 0, false))
			rules[i] = Sds_Rule{id = ids[i], root = root}
			donor[i] = sp.Rule{id = ids[i], pattern = sds_to_donor(&arena, w.pool[:], root)}
		}
		prog, cerr := sp.compile_program(donor[:nr], &arena)
		if cerr.status != .Ok {
			// only documented size limits may reject a generated rule set
			c.compile_skips += 1
			sds_check(c, .Simple, ci, cerr.status == .Match_Too_Long || cerr.status == .Program_Too_Large)
			continue
		}
		defer sp.program_destroy(&prog)
		c.tally[.Simple].cases += 1

		input := sds_gen_input(&rng, &w.input, 1 + sds_rng_below(&rng, 24), SDS_VOCAB, false)
		sds_own_scan(w.pool[:], rules[:nr], &input, &w.hits)

		serr := sp.scan(&prog, &input, &w.sc, &w.got)
		oerr := sp.oracle_scan(donor[:nr], &arena, &input, {}, sp.DEFAULT_SCAN_LIMITS, &w.want)
		sds_check(c, .Simple, ci, serr.status == .Ok && oerr.status == .Ok)
		sds_check(c, .Simple, ci, sds_equals_own(&w.got, w.hits[:]))
		sds_check(c, .Simple, ci, sds_equals_own(&w.want, w.hits[:]))
		sds_check(c, .Simple, ci, w.got.status.kind == .Complete && w.got.normalization == input.normalization && w.got.generation == input.generation)
		sds_hash_matches(c, &w.got)
	}
}

// Rules with more than 64 positions take the donor's wide fallback. Every third
// case stays at 64 or fewer, which takes the capture walk that SDS-D1 was about.
@(private)
sds_section_wide :: proc(c: ^Sds_Ctx) {
	rng := Sds_Rng{s = SDS_SEED_ROOT ~ 0xC3}
	w: Sds_Work
	sds_work_init(&w)
	defer sds_work_destroy(&w)

	for ci in 0 ..< SDS_CASE_TARGET {
		clear(&w.pool)
		arena := sp.pat_arena_init()
		defer sp.pat_arena_destroy(&arena)
		defer free_all(context.temp_allocator)

		// atom (gap{0,28} | gap{0,28}) (atom | atom) (gap{0,28} | gap{0,28}) atom
		narrow := ci % 3 == 2
		gap_alt :: proc(pool: ^[dynamic]Sds_Node, narrow: bool) -> int {
			if narrow { return sds_add(pool, Sds_Node{kind = .Gap, min = 0, max = 28}) }
			n := Sds_Node{kind = .Alt, nk = 2}
			n.kids[0] = sds_add(pool, Sds_Node{kind = .Gap, min = 0, max = 28})
			n.kids[1] = sds_add(pool, Sds_Node{kind = .Gap, min = 0, max = 28})
			return sds_add(pool, n)
		}
		head := sds_gen_atom(&rng, &w.pool)
		g1 := gap_alt(&w.pool, narrow)
		alt := Sds_Node{kind = .Alt, nk = 2}
		alt.kids[0] = sds_gen_atom(&rng, &w.pool)
		alt.kids[1] = sds_gen_atom(&rng, &w.pool)
		mid := sds_add(&w.pool, alt)
		cap := Sds_Node{kind = .Capture, nk = 1, arg = 0}
		cap.kids[0] = mid
		capped := sds_add(&w.pool, cap) if ci % 2 == 0 else mid
		g2 := gap_alt(&w.pool, narrow)
		tail := sds_gen_atom(&rng, &w.pool)
		left := Sds_Node{kind = .Seq, nk = 3}
		left.kids[0] = head
		left.kids[1] = g1
		left.kids[2] = capped
		l := sds_add(&w.pool, left)
		right := Sds_Node{kind = .Seq, nk = 3}
		right.kids[0] = l
		right.kids[1] = g2
		right.kids[2] = tail
		root := sds_add(&w.pool, right)

		rules := [1]Sds_Rule{{id = 7, root = root}}
		donor := [1]sp.Rule{{id = 7, pattern = sds_to_donor(&arena, w.pool[:], root)}}
		prog, cerr := sp.compile_program(donor[:], &arena)
		sds_check(c, .Wide, ci, cerr.status == .Ok && (prog.total_positions > 64) != narrow)
		if cerr.status != .Ok { continue }
		defer sp.program_destroy(&prog)
		c.tally[.Wide].cases += 1

		input := sds_gen_input(&rng, &w.input, 4 + sds_rng_below(&rng, 40), SDS_VOCAB, false)
		sds_own_scan(w.pool[:], rules[:], &input, &w.hits)
		serr := sp.scan(&prog, &input, &w.sc, &w.got)
		oerr := sp.oracle_scan(donor[:], &arena, &input, {}, sp.DEFAULT_SCAN_LIMITS, &w.want)
		sds_check(c, .Wide, ci, serr.status == .Ok && oerr.status == .Ok)
		sds_check(c, .Wide, ci, sds_equals_own(&w.got, w.hits[:]))
		sds_check(c, .Wide, ci, sds_equals_own(&w.want, w.hits[:]))
		sds_hash_matches(c, &w.got)
	}
}

// ---- Section B: layer-2 constructs, donor scan vs donor oracle ----
// Includes anchorless rules whose evaluation states differ only in register
// contents, the shape of SDS-D2.

@(private)
sds_gen_l2 :: proc(rng: ^Sds_Rng, a: ^sp.Pattern_Arena) -> sp.Pat_Id {
	lit :: proc(rng: ^Sds_Rng, a: ^sp.Pattern_Arena) -> sp.Pat_Id {
		if sds_rng_below(rng, 4) == 0 { return sp.pat_class(a, u8(sds_rng_below(rng, SDS_CLASSES))) }
		return sp.pat_literal(a, u32(sds_rng_below(rng, 4)))
	}
	sep := u64(1) << 5
	items: [4]sp.Pat_Id
	switch sds_rng_below(rng, 9) {
	case 0:
		items[0] = lit(rng, a)
		items[1] = sp.pat_balanced_skip(a, 0, u32(1 + sds_rng_below(rng, 8)))
		items[2] = lit(rng, a)
		return sp.pat_seq(a, items[:3])
	case 1:
		items[0] = lit(rng, a)
		items[1] = sp.pat_gap(a, 0, u32(sds_rng_below(rng, 5)))
		items[2] = lit(rng, a)
		return sp.pat_same_scope(a, sp.pat_seq(a, items[:3]))
	case 2:
		items[0] = lit(rng, a)
		items[1] = sp.pat_gap_without(a, u32(sds_rng_below(rng, 2)), u32(2 + sds_rng_below(rng, 4)), sep)
		items[2] = sp.pat_capture(a, 0, lit(rng, a))
		return sp.pat_seq(a, items[:3])
	case 3:
		x := lit(rng, a)
		y := sp.pat_capture(a, 0, lit(rng, a)) if sds_rng_below(rng, 2) == 0 else lit(rng, a)
		return sp.pat_unordered(a, x, y, u32(sds_rng_below(rng, 4)), sep if sds_rng_below(rng, 2) == 0 else 0)
	case 4:
		items[0] = lit(rng, a)
		items[1] = sp.pat_gap(a, 0, u32(1 + sds_rng_below(rng, 4)))
		items[2] = lit(rng, a)
		return sp.pat_not_contains(a, sp.pat_seq(a, items[:3]), lit(rng, a))
	case 5:
		items[0] = sp.pat_bind(a, 0, sp.pat_any(a))
		items[1] = sp.pat_gap(a, 0, u32(sds_rng_below(rng, 4)))
		items[2] = sp.pat_eq(a, 0) if sds_rng_below(rng, 2) == 0 else sp.pat_neq(a, 0)
		return sp.pat_seq(a, items[:3])
	case 6, 7:
		// both arms accept the same token but fill different registers
		arms := [2]sp.Pat_Id{
			sp.pat_bind(a, 0, sp.pat_any(a)),
			sp.pat_bind(a, 1, sp.pat_any(a) if sds_rng_below(rng, 2) == 0 else lit(rng, a)),
		}
		both := sp.pat_alt(a, arms[:])
		if sds_rng_below(rng, 2) == 0 { return both }
		items[0] = both
		items[1] = sp.pat_gap(a, 0, u32(sds_rng_below(rng, 3)))
		items[2] = sp.pat_any(a)
		return sp.pat_seq(a, items[:3])
	}
	// bind inside one arm of an alternation, then a test of the register
	arm: [2]sp.Pat_Id
	arm[0] = sp.pat_bind(a, 0, sp.pat_any(a))
	arm[1] = lit(rng, a)
	items[0] = sp.pat_seq(a, arm[:])
	items[1] = lit(rng, a)
	items[2] = sp.pat_eq(a, 0)
	return sp.pat_seq(a, items[:3])
}

@(private)
sds_section_layer2 :: proc(c: ^Sds_Ctx) {
	rng := Sds_Rng{s = SDS_SEED_ROOT ~ 0xB2}
	w: Sds_Work
	sds_work_init(&w)
	defer sds_work_destroy(&w)
	scope := sp.Scope_Config{enabled = true, open_class = 6, close_class = 7}

	CASES :: 1200
	for ci in 0 ..< CASES {
		arena := sp.pat_arena_init()
		defer sp.pat_arena_destroy(&arena)
		defer free_all(context.temp_allocator)
		donor: [3]sp.Rule
		ids := [3]u32{30, 10, 20}
		nr := 1 + sds_rng_below(&rng, 3)
		for i in 0 ..< nr { donor[i] = sp.Rule{id = ids[i], pattern = sds_gen_l2(&rng, &arena)} }
		prog, cerr := sp.compile_program(donor[:nr], &arena, sp.DEFAULT_COMPILE_LIMITS, scope)
		sds_check(c, .Layer2, ci, cerr.status == .Ok)
		if cerr.status != .Ok { continue }
		defer sp.program_destroy(&prog)
		c.tally[.Layer2].cases += 1

		input := sds_gen_input(&rng, &w.input, 2 + sds_rng_below(&rng, 24), 4, true)
		serr := sp.scan(&prog, &input, &w.sc, &w.got)
		oerr := sp.oracle_scan(donor[:nr], &arena, &input, scope, sp.DEFAULT_SCAN_LIMITS, &w.want)
		sds_check(c, .Layer2, ci, serr.status == .Ok && oerr.status == .Ok)
		sds_check(c, .Layer2, ci, sds_matches_equal(&w.got, &w.want))
		sds_hash_matches(c, &w.want)
	}
}

// ---- Section D: scan limits must be reported, and partial output must be sound ----

@(private)
sds_section_limits :: proc(c: ^Sds_Ctx) {
	rng := Sds_Rng{s = SDS_SEED_ROOT ~ 0xD4}
	w: Sds_Work
	sds_work_init(&w)
	defer sds_work_destroy(&w)

	for ci in 0 ..< SDS_CASE_TARGET {
		arena := sp.pat_arena_init()
		defer sp.pat_arena_destroy(&arena)
		defer free_all(context.temp_allocator)
		items: [3]sp.Pat_Id
		items[0] = sp.pat_class(&arena, 0)
		items[1] = sp.pat_gap(&arena, 0, u32(1 + sds_rng_below(&rng, 4)))
		items[2] = sp.pat_capture(&arena, 0, sp.pat_any(&arena)) if ci % 2 == 0 else sp.pat_any(&arena)
		donor := [1]sp.Rule{{id = 1, pattern = sp.pat_seq(&arena, items[:])}}
		prog, cerr := sp.compile_program(donor[:], &arena)
		sds_check(c, .Limits, ci, cerr.status == .Ok)
		if cerr.status != .Ok { continue }
		defer sp.program_destroy(&prog)
		c.tally[.Limits].cases += 1

		input := sds_gen_input(&rng, &w.input, 8 + sds_rng_below(&rng, 24), SDS_VOCAB, false)
		_ = sp.scan(&prog, &input, &w.sc, &w.want)
		total := sp.matches_len(&w.want)

		limits := sp.DEFAULT_SCAN_LIMITS
		limits.max_matches = sds_rng_below(&rng, total + 2)
		serr := sp.scan(&prog, &input, &w.sc, &w.part, limits)
		cut := total > limits.max_matches
		sds_check(c, .Limits, ci, serr.status == .Ok && sp.matches_len(&w.part) == min(total, limits.max_matches) && (w.part.status.kind == .Incomplete) == cut && (!cut || w.part.status.reason == .Matches) && sds_is_subset(&w.part, &w.want))

		limits = sp.DEFAULT_SCAN_LIMITS
		limits.max_work = u64(sds_rng_below(&rng, 24))
		serr = sp.scan(&prog, &input, &w.sc, &w.part, limits)
		complete_ok := w.part.status.kind == .Complete && sds_matches_equal(&w.part, &w.want)
		stopped_ok := w.part.status.kind == .Incomplete && w.part.status.reason == .Work && sds_is_subset(&w.part, &w.want)
		sds_check(c, .Limits, ci, serr.status == .Ok && (complete_ok || stopped_ok))
		sds_hash_matches(c, &w.part)
	}
}

// ---- fail-closed refusals ----

SDS_REFUSALS_EXPECTED :: u8(16)

@(private)
sds_compile_status :: proc(a: ^sp.Pattern_Arena, p: sp.Pat_Id) -> sp.Compile_Status {
	rules := [1]sp.Rule{{id = 1, pattern = p}}
	prog, err := sp.compile_program(rules[:], a)
	if err.status == .Ok { sp.program_destroy(&prog) }
	return err.status
}

@(private)
sds_refusals :: proc(c: ^Sds_Ctx) -> (n: u8) {
	a := sp.pat_arena_init()
	defer sp.pat_arena_destroy(&a)
	defer free_all(context.temp_allocator)

	if sds_compile_status(&a, sp.pat_class(&a, 64)) == .Class_Out_Of_Range { n += 1 }
	if sds_compile_status(&a, sp.pat_capture(&a, 8, sp.pat_any(&a))) == .Capture_Out_Of_Range { n += 1 }
	if sds_compile_status(&a, sp.pat_capture(&a, 0, sp.pat_capture(&a, 1, sp.pat_any(&a)))) == .Nested_Capture { n += 1 }
	if sds_compile_status(&a, sp.pat_alt(&a, nil)) == .Empty_Alternation { n += 1 }
	if sds_compile_status(&a, sp.pat_gap(&a, 5, 2)) == .Inverted_Bounds { n += 1 }
	if sds_compile_status(&a, sp.pat_repeat(&a, sp.pat_any(&a), 1, 65)) == .Repetition_Too_Large { n += 1 }
	if sds_compile_status(&a, sp.pat_optional(&a, sp.pat_literal(&a, 1))) == .Nullable_Rule { n += 1 }
	long := [2]sp.Pat_Id{sp.pat_gap(&a, 1, 40), sp.pat_gap(&a, 1, 40)}
	if sds_compile_status(&a, sp.pat_seq(&a, long[:])) == .Match_Too_Long { n += 1 }
	if sds_compile_status(&a, sp.pat_eq(&a, 4)) == .Reg_Out_Of_Range { n += 1 }
	if sds_compile_status(&a, sp.pat_balanced_skip(&a, 0, 4)) == .Invalid_Pattern { n += 1 } // no scope config

	dup := [2]sp.Rule{{id = 5, pattern = sp.pat_any(&a)}, {id = 5, pattern = sp.pat_any(&a)}}
	prog, derr := sp.compile_program(dup[:], &a)
	if derr.status == .Duplicate_Rule { n += 1 }
	if derr.status == .Ok { sp.program_destroy(&prog) }

	one := [1]sp.Rule{{id = 1, pattern = sp.pat_any(&a)}}
	p2, e2 := sp.compile_program(one[:], &a)
	if e2.status != .Ok { return n }
	defer sp.program_destroy(&p2)
	sc := sp.scratch_init()
	defer sp.scratch_destroy(&sc)
	out := sp.matches_init()
	defer sp.matches_destroy(&out)

	toks := [2]sp.Token{{id = 1, start = 0, end = 2}, {id = 2, start = 2, end = 3}}
	bad_tok := [1]sp.Token{{id = 1, start = 3, end = 1}}
	disorder := [2]sp.Token{{id = 1, start = 4, end = 6}, {id = 2, start = 1, end = 2}}
	all := [1]sp.Region{{first = 0, end = 2}}
	first_one := [1]sp.Region{{first = 0, end = 1}}

	limits := sp.DEFAULT_SCAN_LIMITS
	limits.max_input_tokens = 1
	in1 := sp.Prepared_Input{tokens = toks[:], regions = all[:]}
	if sp.scan(&p2, &in1, &sc, &out, limits).status == .Too_Many_Tokens { n += 1 }
	in2 := sp.Prepared_Input{tokens = bad_tok[:], regions = first_one[:]}
	if sp.scan(&p2, &in2, &sc, &out).status == .Invalid_Token { n += 1 }
	in3 := sp.Prepared_Input{tokens = disorder[:], regions = all[:]}
	if sp.scan(&p2, &in3, &sc, &out).status == .Tokens_Out_Of_Order { n += 1 }
	in4 := sp.Prepared_Input{tokens = toks[:], regions = first_one[:]}
	if sp.scan(&p2, &in4, &sc, &out).status == .Regions_Not_Partition { n += 1 }
	if sp.oracle_scan(one[:], &a, &in4, {}, sp.DEFAULT_SCAN_LIMITS, &out).status == .Regions_Not_Partition { n += 1 }
	sds_check(c, .Refusal, 0, n == SDS_REFUSALS_EXPECTED)
	return n
}

// ---- probes for the defects found by a001 (minimal cases; a set bit means the defect is back) ----

SDS_DEFECT_CAPTURE_PATHS :: u32(1 << 0)
SDS_DEFECT_REG_DUPLICATES :: u32(1 << 1)
SDS_PROBE_WORK :: u64(4_000_000)

Sds_Defects :: struct {
	mask:            u32,
	count:           u8,
	paths_expected:  u32, // matches by the own matcher (and the donor oracle)
	paths_oracle:    u32,
	paths_returned:  u32, // matches scan() returned before its work limit
	paths_work_stop: bool,
	control_ok:      bool, // same shape with gap{0,4} completes and agrees
	dup_scan:        u32, // records from scan() for alt(bind r0 any, bind r1 any) on one token
	dup_oracle:      u32, // records from oracle_scan() for the same input (1)
}

// alt(bind(r0, any), bind(r1, any)) on a single token: one match exists
@(private)
sds_probe_duplicates :: proc() -> (scanned, oracle: int) {
	arena := sp.pat_arena_init()
	defer sp.pat_arena_destroy(&arena)
	defer free_all(context.temp_allocator)
	arms := [2]sp.Pat_Id{sp.pat_bind(&arena, 0, sp.pat_any(&arena)), sp.pat_bind(&arena, 1, sp.pat_any(&arena))}
	rules := [1]sp.Rule{{id = 1, pattern = sp.pat_alt(&arena, arms[:])}}
	prog, cerr := sp.compile_program(rules[:], &arena)
	if cerr.status != .Ok { return }
	defer sp.program_destroy(&prog)
	tokens := [1]sp.Token{{id = 1, start = 0, end = 1}}
	regions := [1]sp.Region{{first = 0, end = 1}}
	input := sp.Prepared_Input{tokens = tokens[:], regions = regions[:]}
	sc := sp.scratch_init()
	defer sp.scratch_destroy(&sc)
	got := sp.matches_init()
	defer sp.matches_destroy(&got)
	want := sp.matches_init()
	defer sp.matches_destroy(&want)
	_ = sp.scan(&prog, &input, &sc, &got)
	_ = sp.oracle_scan(rules[:], &arena, &input, {}, sp.DEFAULT_SCAN_LIMITS, &want)
	return sp.matches_len(&got), sp.matches_len(&want)
}

// class0 gap{0,g} capture(any) gap{0,g} class0 over n tokens that all carry class 0
@(private)
sds_probe_paths :: proc(gap: u32, n: int, max_work: u64) -> (expected, oracle, returned: int, work_stop, agree: bool) {
	pool: [dynamic]Sds_Node
	hits: [dynamic]Sds_Hit
	tokens: [dynamic]sp.Token
	defer { delete(pool); delete(hits); delete(tokens) }
	defer free_all(context.temp_allocator)

	head := sds_add(&pool, Sds_Node{kind = .Class, arg = 0})
	g1 := sds_add(&pool, Sds_Node{kind = .Gap, min = 0, max = gap})
	cap := Sds_Node{kind = .Capture, nk = 1, arg = 0}
	cap.kids[0] = sds_add(&pool, Sds_Node{kind = .Any})
	mid := sds_add(&pool, cap)
	g2 := sds_add(&pool, Sds_Node{kind = .Gap, min = 0, max = gap})
	tail := sds_add(&pool, Sds_Node{kind = .Class, arg = 0})
	left := Sds_Node{kind = .Seq, nk = 3}
	left.kids[0] = head
	left.kids[1] = g1
	left.kids[2] = mid
	l := sds_add(&pool, left)
	right := Sds_Node{kind = .Seq, nk = 3}
	right.kids[0] = l
	right.kids[1] = g2
	right.kids[2] = tail
	root := sds_add(&pool, right)

	for i in 0 ..< n {
		append(&tokens, sp.Token{id = 0, start = u32(i), end = u32(i + 1), classes = 1})
	}
	regions := [1]sp.Region{{first = 0, end = u32(n)}}
	input := sp.Prepared_Input{tokens = tokens[:], regions = regions[:]}

	arena := sp.pat_arena_init()
	defer sp.pat_arena_destroy(&arena)
	rules := [1]Sds_Rule{{id = 1, root = root}}
	donor := [1]sp.Rule{{id = 1, pattern = sds_to_donor(&arena, pool[:], root)}}
	prog, cerr := sp.compile_program(donor[:], &arena)
	if cerr.status != .Ok { return }
	defer sp.program_destroy(&prog)
	sc := sp.scratch_init()
	defer sp.scratch_destroy(&sc)
	got := sp.matches_init()
	defer sp.matches_destroy(&got)
	want := sp.matches_init()
	defer sp.matches_destroy(&want)

	sds_own_scan(pool[:], rules[:], &input, &hits)
	_ = sp.oracle_scan(donor[:], &arena, &input, {}, sp.DEFAULT_SCAN_LIMITS, &want)
	limits := sp.DEFAULT_SCAN_LIMITS
	limits.max_work = max_work
	_ = sp.scan(&prog, &input, &sc, &got, limits)

	expected = len(hits)
	oracle = sp.matches_len(&want)
	returned = sp.matches_len(&got)
	work_stop = got.status.kind == .Incomplete && got.status.reason == .Work
	agree = got.status.kind == .Complete && sds_equals_own(&got, hits[:]) && sds_equals_own(&want, hits[:])
	return
}

@(private)
sds_run_defects :: proc() -> (d: Sds_Defects) {
	_, _, _, _, control := sds_probe_paths(4, 24, SDS_PROBE_WORK)
	d.control_ok = control
	expected, oracle, returned, work_stop, agree := sds_probe_paths(24, 24, SDS_PROBE_WORK)
	d.paths_expected = u32(expected)
	d.paths_oracle = u32(oracle)
	d.paths_returned = u32(returned)
	d.paths_work_stop = work_stop
	if !agree { d.mask |= SDS_DEFECT_CAPTURE_PATHS }
	dup_scan, dup_oracle := sds_probe_duplicates()
	d.dup_scan = u32(dup_scan)
	d.dup_oracle = u32(dup_oracle)
	if dup_oracle != 1 || dup_scan != 1 { d.mask |= SDS_DEFECT_REG_DUPLICATES }
	m := d.mask
	for m != 0 {
		m &= m - 1
		d.count += 1
	}
	return d
}

// ---- tile ----

Sds_Outcome :: struct {
	mother:    Sds_Mother_64,
	receipt:   Sds_Receipt_64,
	state:     Sds_State_64,
	snap:      [8]u64,
	all_ok:    bool,
	checks_ok: bool,
	tally:     [Sds_Section]Sds_Tally,
	refusals:  u8,
	defects:   Sds_Defects,
}

sds_run_tile :: proc() -> (out: Sds_Outcome) {
	c := Sds_Ctx{digest = 0xcbf29ce484222325}

	sds_section_simple(&c)
	sds_section_layer2(&c)
	sds_section_wide(&c)
	sds_section_limits(&c)
	out.refusals = sds_refusals(&c)
	out.defects = sds_run_defects()
	out.tally = c.tally

	cases, mism, known: u32
	comps: u64
	flags := u32(0)
	checks := u32(0)
	for sec in Sds_Section {
		t := c.tally[sec]
		cases += t.cases
		mism += t.mismatches
		comps += t.comparisons
		known += t.known_defect
		if t.mismatches == 0 && t.comparisons > 0 {
			flags |= u32(1) << uint(sec)
			checks += 1
		}
	}
	out.checks_ok = mism == known && out.refusals == SDS_REFUSALS_EXPECTED && out.defects.control_ok
	out.all_ok = mism == 0 && out.refusals == SDS_REFUSALS_EXPECTED && checks == u32(len(Sds_Section)) && out.defects.count == 0

	belnap := SDS_BELNAP_FALSE
	if out.all_ok {
		belnap = SDS_BELNAP_TRUE
	} else if out.checks_ok {
		belnap = SDS_BELNAP_CONTESTED
	}

	out.mother = sds_make_mother(flags, u32(size_of(sp.Program)), u32(size_of(sp.Scratch)))
	out.receipt = Sds_Receipt_64{
		magic_ver               = SDS_MAGIC,
		belnap                  = belnap,
		all_ok                  = 1 if out.all_ok else 0,
		refusals_verified       = out.refusals,
		defects_recorded        = out.defects.count,
		cases_checked           = cases,
		mismatches              = mism,
		simple_cases            = c.tally[.Simple].cases,
		layer2_cases            = c.tally[.Layer2].cases,
		wide_cases              = c.tally[.Wide].cases,
		limit_cases             = c.tally[.Limits].cases,
		known_defect_mismatches = known,
		compile_skips           = c.compile_skips,
		oracle_matches          = c.oracle_matches,
		output_digest           = c.digest,
		comparisons             = u32(comps),
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = sds_crc32_bytes(raw_r[:60])

	out.state = Sds_State_64{
		step_clk       = comps,
		flags          = flags,
		all_ok         = 1 if out.all_ok else 0,
		reserved0      = u8(out.defects.mask),
		checks_passed  = checks,
		refusals_seen  = u32(out.refusals),
		last_digest_lo = c.digest,
		last_digest_hi = u64(out.receipt.checksum_crc32),
		rng_state      = SDS_SEED_ROOT,
	}
	out.snap = [8]u64{
		u64(cases),
		u64(mism) | u64(known) << 32,
		comps,
		c.digest,
		u64(out.refusals),
		u64(out.defects.mask),
		c.oracle_matches,
		u64(out.receipt.checksum_crc32),
	}
	return out
}

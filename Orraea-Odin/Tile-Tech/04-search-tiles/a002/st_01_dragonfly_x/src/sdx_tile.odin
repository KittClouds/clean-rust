package st_dragonfly_x

// Wraps dragonfly-x (radix_dw, scan_engine, mlp_scan, dynamic_slp_ac) read-only
// and checks every scan path against a naive scanner written here.
//
// Contract checked (as stated by the donor's own tests):
//   overlapping: ordered by end position, longest first at the same end;
//   leftmost:    leftmost start, then longest, non-overlapping.
// Boundary rules use word bytes [A-Za-z0-9_]; case fold maps A-Z to a-z.
// Patterns are unique under the active fold, so there are no id ties.
//
// a002 wraps dragonfly-x-a002. The dynamic section now reuses deleted ids and the
// compressed section now uses boundary rules; a001 had to leave both out.

import dx "dfx:."
import slp "kitsune_origin_slp:."
import "core:slice"
import "core:unicode/utf8"

// ---- deterministic RNG + tally ----

Sdx_Rng :: struct { s: u64 }

sdx_rng_next :: proc "contextless" (r: ^Sdx_Rng) -> u64 {
	x := r.s
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	r.s = x
	return x
}

sdx_rng_below :: proc "contextless" (r: ^Sdx_Rng, n: int) -> int {
	return int(sdx_rng_next(r) % u64(n))
}

Sdx_Section :: enum u8 { Overlap, Leftmost, Mlp, Long, Dynamic, Slp, Refusal }

Sdx_Tally :: struct {
	cases:          u32,
	mismatches:     u32,
	comparisons:    u64,
	first_bad_case: i32,
}

Sdx_Ctx :: struct {
	reused_ids, slp_ruled: u32,
	tally:          [Sdx_Section]Sdx_Tally,
	digest:         u64,
	oracle_matches: u64,
}

sdx_mix :: proc "contextless" (c: ^Sdx_Ctx, v: u64) {
	c.digest = (c.digest ~ v) * 0x100000001b3
}

sdx_check :: proc "contextless" (c: ^Sdx_Ctx, sec: Sdx_Section, case_idx: int, ok: bool) {
	t := &c.tally[sec]
	t.comparisons += 1
	if !ok {
		if t.mismatches == 0 {
			t.first_bad_case = i32(case_idx)
		}
		t.mismatches += 1
	}
}

// ---- naive oracle ----

Sdx_Pat :: struct {
	off:  int,
	n:    int,
	id:   u32,
	rule: dx.Boundary_Rule,
	live: bool,
}

Sdx_Set :: struct {
	pool: [dynamic]u8,
	pats: [dynamic]Sdx_Pat,
	fold: bool,
}

@(private)
sdx_set_destroy :: proc(s: ^Sdx_Set) {
	delete(s.pool)
	delete(s.pats)
}

@(private)
sdx_set_clear :: proc(s: ^Sdx_Set, fold: bool) {
	clear(&s.pool)
	clear(&s.pats)
	s.fold = fold
}

@(private)
sdx_fold :: proc "contextless" (fold: bool, b: u8) -> u8 {
	if fold && b >= 'A' && b <= 'Z' { return b + 32 }
	return b
}

@(private)
sdx_is_word :: proc "contextless" (b: u8) -> bool {
	return (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_'
}

@(private)
sdx_pat_bytes :: proc(s: ^Sdx_Set, p: Sdx_Pat) -> []u8 {
	return s.pool[p.off : p.off + p.n]
}

// Appends a pattern unless a live pattern already has the same folded bytes.
@(private)
sdx_set_add :: proc(s: ^Sdx_Set, bytes: []u8, id: u32, rule: dx.Boundary_Rule) -> bool {
	for p in s.pats {
		if !p.live || p.n != len(bytes) { continue }
		same := true
		for i in 0 ..< p.n {
			if sdx_fold(s.fold, s.pool[p.off + i]) != sdx_fold(s.fold, bytes[i]) {
				same = false
				break
			}
		}
		if same { return false }
	}
	off := len(s.pool)
	append(&s.pool, ..bytes)
	append(&s.pats, Sdx_Pat{off = off, n = len(bytes), id = id, rule = rule, live = true})
	return true
}

@(private)
sdx_occurs :: proc "contextless" (pool: []u8, p: Sdx_Pat, fold: bool, hay: []u8, start: int) -> bool {
	if start < 0 || start + p.n > len(hay) { return false }
	for i in 0 ..< p.n {
		if sdx_fold(fold, pool[p.off + i]) != sdx_fold(fold, hay[start + i]) { return false }
	}
	end := start + p.n
	if p.rule == .Left_Word || p.rule == .Both_Word {
		if start > 0 && sdx_is_word(hay[start - 1]) { return false }
	}
	if p.rule == .Right_Word || p.rule == .Both_Word {
		if end < len(hay) && sdx_is_word(hay[end]) { return false }
	}
	return true
}

// live patterns, longest first
@(private)
sdx_order :: proc(s: ^Sdx_Set, order: ^[dynamic]Sdx_Pat) {
	clear(order)
	for p in s.pats {
		if p.live { append(order, p) }
	}
	slice.sort_by(order[:], proc(a, b: Sdx_Pat) -> bool {
		if a.n != b.n { return a.n > b.n }
		return a.id < b.id
	})
}

@(private)
sdx_naive_overlapping :: proc(s: ^Sdx_Set, order: []Sdx_Pat, hay: []u8, out: ^[dynamic]dx.Match) {
	clear(out)
	for end in 1 ..= len(hay) {
		for p in order {
			if sdx_occurs(s.pool[:], p, s.fold, hay, end - p.n) {
				append(out, dx.Match{start = u32(end - p.n), end = u32(end), id = p.id})
			}
		}
	}
}

@(private)
sdx_naive_leftmost :: proc(s: ^Sdx_Set, order: []Sdx_Pat, hay: []u8, out: ^[dynamic]dx.Match) {
	clear(out)
	pos := 0
	for pos < len(hay) {
		advanced := false
		for p in order {
			if sdx_occurs(s.pool[:], p, s.fold, hay, pos) {
				append(out, dx.Match{start = u32(pos), end = u32(pos + p.n), id = p.id})
				pos += p.n
				advanced = true
				break
			}
		}
		if !advanced { pos += 1 }
	}
}

// ---- collecting donor output ----

Sdx_Sink :: struct {
	out:        [dynamic]dx.Match,
	stop_after: int, // 0 = never cancel
}

@(private)
sdx_collect :: proc(m: dx.Match, user: rawptr) -> dx.Control {
	s := (^Sdx_Sink)(user)
	append(&s.out, m)
	if s.stop_after > 0 && len(s.out) >= s.stop_after { return .Stop }
	return .Continue
}

@(private)
sdx_sink_reset :: proc(s: ^Sdx_Sink, stop_after: int) {
	clear(&s.out)
	s.stop_after = stop_after
}

@(private)
sdx_matches_eq :: proc "contextless" (a, b: []dx.Match) -> bool {
	if len(a) != len(b) { return false }
	for i in 0 ..< len(a) {
		if a[i] != b[i] { return false }
	}
	return true
}

@(private)
sdx_complete :: proc "contextless" (rep: dx.Scan_Report, err: dx.Scan_Error, n: int) -> bool {
	return err == .None && rep.completion.kind == .Complete && rep.matches == u64(n)
}

@(private)
sdx_hash_matches :: proc "contextless" (c: ^Sdx_Ctx, m: []dx.Match) {
	h := u64(len(m))
	for x in m { h = h * 1099511628211 + (u64(x.start) << 40 ~ u64(x.end) << 16 ~ u64(x.id)) }
	sdx_mix(c, h)
	c.oracle_matches += u64(len(m))
}

// ---- generators ----

@(private)
sdx_alpha := [8]u8{'a', 'b', 'a', 'b', ' ', 'A', '_', 0xC3}

@(private)
sdx_gen_byte :: proc(rng: ^Sdx_Rng, width: int) -> u8 {
	return sdx_alpha[sdx_rng_below(rng, width)]
}

// width picks how much of sdx_alpha is used: 4 = {a,b}, 8 = with space, case, underscore, high byte
@(private)
sdx_gen_set :: proc(rng: ^Sdx_Rng, s: ^Sdx_Set, width, count, max_len: int, rules: bool) {
	buf: [64]u8
	id := u32(1)
	for _ in 0 ..< count {
		n := 1 + sdx_rng_below(rng, max_len)
		if sdx_rng_below(rng, 10) == 0 { n = 9 + sdx_rng_below(rng, 24) } // long tails
		for i in 0 ..< n { buf[i] = sdx_gen_byte(rng, width) }
		rule := dx.Boundary_Rule.None
		if rules && sdx_rng_below(rng, 3) == 0 {
			rule = dx.Boundary_Rule(1 + sdx_rng_below(rng, 3))
		}
		if sdx_set_add(s, buf[:n], id, rule) { id += 1 }
	}
}

// random or periodic text with patterns planted, including one at each end
@(private)
sdx_gen_hay :: proc(rng: ^Sdx_Rng, s: ^Sdx_Set, width, n: int, periodic: bool, hay: ^[dynamic]u8) {
	clear(hay)
	unit: [5]u8
	un := 1 + sdx_rng_below(rng, 5)
	for i in 0 ..< un { unit[i] = sdx_gen_byte(rng, width) }
	for i in 0 ..< n {
		append(hay, unit[i % un] if periodic else sdx_gen_byte(rng, width))
	}
	plants := n / 40 + 1
	for k in 0 ..< plants + 2 {
		p := s.pats[sdx_rng_below(rng, len(s.pats))]
		if p.n > n { continue }
		at := 0 if k == 0 else (n - p.n if k == 1 else sdx_rng_below(rng, n - p.n + 1))
		for i in 0 ..< p.n {
			b := s.pool[p.off + i]
			if s.fold && sdx_rng_below(rng, 4) == 0 && b >= 'a' && b <= 'z' { b -= 32 }
			hay[at + i] = b
		}
	}
}

@(private)
sdx_donor_patterns :: proc(s: ^Sdx_Set, out: ^[dynamic]dx.Pattern) {
	clear(out)
	for p in s.pats {
		if p.live { append(out, dx.Pattern{bytes = sdx_pat_bytes(s, p), id = p.id, rule = p.rule}) }
	}
}

// ---- Sections A-D: static automaton engines ----

Sdx_Static_Kind :: enum u8 { Overlap, Leftmost, Mlp, Long }

@(private)
sdx_section_static :: proc(c: ^Sdx_Ctx, kind: Sdx_Static_Kind) {
	sec: Sdx_Section
	cases := SDX_CASE_TARGET
	switch kind {
	case .Overlap:  sec = .Overlap
	case .Leftmost: sec = .Leftmost
	case .Mlp:      sec = .Mlp
	case .Long:
		sec = .Long
		cases = 16
	}
	rng := Sdx_Rng{s = SDX_SEED_ROOT ~ (0xA1 + u64(kind) * 0x1111)}
	set: Sdx_Set
	sink: Sdx_Sink
	order: [dynamic]Sdx_Pat
	pats: [dynamic]dx.Pattern
	hay: [dynamic]u8
	exp_o, exp_l, got_o: [dynamic]dx.Match
	defer {
		sdx_set_destroy(&set)
		delete(sink.out); delete(order); delete(pats); delete(hay)
		delete(exp_o); delete(exp_l); delete(got_o)
	}
	sc := dx.scratch_init()
	defer dx.scratch_destroy(&sc)

	for ci in 0 ..< cases {
		c.tally[sec].cases += 1
		fold := sdx_rng_below(&rng, 4) == 0
		width := 4 if sdx_rng_below(&rng, 2) == 0 else 8
		rules := sdx_rng_below(&rng, 3) == 0
		sdx_set_clear(&set, fold)
		limits := dx.DEFAULT_LIMITS
		n := 0
		switch kind {
		case .Overlap, .Leftmost:
			sdx_gen_set(&rng, &set, width, 1 + sdx_rng_below(&rng, 24), 6, rules)
			n = 0 if ci % 32 == 0 else 1 + sdx_rng_below(&rng, 220)
		case .Mlp:
			count := 1 + sdx_rng_below(&rng, 12)
			if ci % 8 == 0 { count = 64 } // too many for the SIMD prefilter
			sdx_gen_set(&rng, &set, width, count, 6, rules)
			n = 4096 + sdx_rng_below(&rng, 257)
		case .Long:
			limits.max_pattern_bytes = 700
			long: [700]u8
			ln := 508 + sdx_rng_below(&rng, 120)
			for i in 0 ..< ln { long[i] = 'a' }
			if ci % 2 == 1 { long[ln - 1] = 'b' }
			_ = sdx_set_add(&set, long[:ln], 1000, .None)
			_ = sdx_set_add(&set, long[:1 + sdx_rng_below(&rng, 3)], 1001, .None)
			short := [2]u8{'b', 'a'}
			_ = sdx_set_add(&set, short[:], 1002, .None)
			n = 4096 + sdx_rng_below(&rng, 2048)
		}
		periodic := sdx_rng_below(&rng, 4) == 0 || kind == .Long
		if kind == .Long {
			// mostly 'a' with rare breaks, so long matches straddle the lane seams
			clear(&hay)
			for _ in 0 ..< n { append(&hay, 'b' if sdx_rng_below(&rng, 1500) == 0 else 'a') }
		} else {
			sdx_gen_hay(&rng, &set, width, n, periodic, &hay)
		}

		sdx_order(&set, &order)
		sdx_naive_overlapping(&set, order[:], hay[:], &exp_o)
		sdx_naive_leftmost(&set, order[:], hay[:], &exp_l)

		sdx_donor_patterns(&set, &pats)
		a, berr := dx.build_automaton(pats[:], limits, dx.Build_Options{ascii_case_fold = fold, enable_teddy = ci % 5 != 0, enable_bigram = ci % 7 != 0})
		sdx_check(c, sec, ci, berr.status == .Ok)
		if berr.status != .Ok { continue }

		if kind == .Overlap {
			sdx_hash_matches(c, exp_o[:])
			sdx_sink_reset(&sink, 0)
			rep, err := dx.scan_overlapping_single(&a, hay[:], dx.UNLIMITED_BUDGET, sdx_collect, &sink)
			sdx_check(c, sec, ci, sdx_complete(rep, err, len(exp_o)) && sdx_matches_eq(sink.out[:], exp_o[:]))

			// match budget returns an exact prefix and says it is incomplete
			k := sdx_rng_below(&rng, len(exp_o) + 2)
			sdx_sink_reset(&sink, 0)
			rep, err = dx.scan_overlapping_single(&a, hay[:], dx.Budget{max_matches = u64(k)}, sdx_collect, &sink)
			want := min(k, len(exp_o))
			truncated := len(exp_o) > k
			sdx_check(c, sec, ci, err == .None && sdx_matches_eq(sink.out[:], exp_o[:want]) && (rep.completion.kind == .Incomplete) == truncated && (!truncated || rep.completion.reason == .Match_Budget))

			if len(exp_o) > 0 {
				stop := 1 + sdx_rng_below(&rng, len(exp_o))
				sdx_sink_reset(&sink, stop)
				rep, err = dx.scan_overlapping_single(&a, hay[:], dx.UNLIMITED_BUDGET, sdx_collect, &sink)
				sdx_check(c, sec, ci, err == .None && sdx_matches_eq(sink.out[:], exp_o[:stop]) && rep.completion.kind == .Incomplete && rep.completion.reason == .Cancelled)
			}
		}
		if kind == .Leftmost {
			sdx_hash_matches(c, exp_l[:])
			sdx_sink_reset(&sink, 0)
			rep, err := dx.scan_leftmost_single(&a, hay[:], &sc, dx.UNLIMITED_BUDGET, sdx_collect, &sink)
			sdx_check(c, sec, ci, sdx_complete(rep, err, len(exp_l)) && sdx_matches_eq(sink.out[:], exp_l[:]))

			k := sdx_rng_below(&rng, len(exp_l) + 2)
			sdx_sink_reset(&sink, 0)
			rep, err = dx.scan_leftmost_single(&a, hay[:], &sc, dx.Budget{max_matches = u64(k)}, sdx_collect, &sink)
			want := min(k, len(exp_l))
			truncated := len(exp_l) > k
			sdx_check(c, sec, ci, err == .None && sdx_matches_eq(sink.out[:], exp_l[:want]) && (rep.completion.kind == .Incomplete) == truncated && (!truncated || rep.completion.reason == .Match_Budget))
		}
		if kind == .Mlp || kind == .Long {
			sdx_hash_matches(c, exp_o[:])
			sdx_hash_matches(c, exp_l[:])

			sdx_sink_reset(&sink, 0)
			rep, err := dx.scan_overlapping_mlp(&a, hay[:], &sc, dx.UNLIMITED_BUDGET, sdx_collect, &sink)
			sdx_check(c, sec, ci, sdx_complete(rep, err, len(exp_o)) && sdx_matches_eq(sink.out[:], exp_o[:]))
			clear(&got_o)
			append(&got_o, ..sink.out[:])

			sdx_sink_reset(&sink, 0)
			rep, err = dx.scan_overlapping_single(&a, hay[:], dx.UNLIMITED_BUDGET, sdx_collect, &sink)
			sdx_check(c, sec, ci, sdx_complete(rep, err, len(exp_o)) && sdx_matches_eq(sink.out[:], got_o[:]))

			sdx_sink_reset(&sink, 0)
			rep, err = dx.scan_leftmost_mlp(&a, hay[:], &sc, dx.UNLIMITED_BUDGET, sdx_collect, &sink)
			sdx_check(c, sec, ci, sdx_complete(rep, err, len(exp_l)) && sdx_matches_eq(sink.out[:], exp_l[:]))

			sdx_sink_reset(&sink, 0)
			rep, err = dx.scan_leftmost_single(&a, hay[:], &sc, dx.UNLIMITED_BUDGET, sdx_collect, &sink)
			sdx_check(c, sec, ci, sdx_complete(rep, err, len(exp_l)) && sdx_matches_eq(sink.out[:], exp_l[:]))
		}
		dx.automaton_destroy(&a)
	}
}

// ---- Section E: dynamic tiers under insert / delete ----

@(private)
sdx_section_dynamic :: proc(c: ^Sdx_Ctx) {
	rng := Sdx_Rng{s = SDX_SEED_ROOT ~ 0xE5}
	set: Sdx_Set
	sink: Sdx_Sink
	order: [dynamic]Sdx_Pat
	dead: [dynamic]u32 // ids of deleted patterns
	hay: [dynamic]u8
	exp: [dynamic]dx.Match
	defer {
		sdx_set_destroy(&set)
		delete(sink.out); delete(order); delete(hay); delete(exp); delete(dead)
	}
	sc := dx.scratch_init()
	defer dx.scratch_destroy(&sc)
	buf: [64]u8

	for ci in 0 ..< SDX_CASE_TARGET {
		c.tally[.Dynamic].cases += 1
		fold := sdx_rng_below(&rng, 4) == 0
		width := 4 if sdx_rng_below(&rng, 2) == 0 else 8
		rules := sdx_rng_below(&rng, 3) == 0
		sdx_set_clear(&set, fold)
		d := dx.dyn_init(dx.DEFAULT_LIMITS, dx.Build_Options{ascii_case_fold = fold, enable_teddy = true, enable_bigram = true})
		next_id := u32(1)
		clear(&dead)

		rounds := 4
		for round in 0 ..< rounds {
			adds := 1 + sdx_rng_below(&rng, 14)
			if ci % 4 == 0 { adds = 24 + sdx_rng_below(&rng, 30) } // forces carry merges past the 32-pattern stage tier
			for _ in 0 ..< adds {
				n := 1 + sdx_rng_below(&rng, 7)
				if sdx_rng_below(&rng, 8) == 0 { n = 8 + sdx_rng_below(&rng, 20) }
				for i in 0 ..< n { buf[i] = sdx_gen_byte(&rng, width) }
				rule := dx.Boundary_Rule.None
				if rules && sdx_rng_below(&rng, 3) == 0 { rule = dx.Boundary_Rule(1 + sdx_rng_below(&rng, 3)) }
				reuse := len(dead) > 0 && sdx_rng_below(&rng, 3) != 0
				pick := sdx_rng_below(&rng, len(dead)) if reuse else 0
				id := dead[pick] if reuse else next_id
				if !sdx_set_add(&set, buf[:n], id, rule) { continue }
				err := dx.dyn_insert(&d, buf[:n], id, rule)
				sdx_check(c, .Dynamic, ci, err.status == .Ok)
				if reuse {
					unordered_remove(&dead, pick)
					c.reused_ids += 1
				} else {
					next_id += 1
				}
			}
			if round > 0 {
				for &p in set.pats {
					if p.live && sdx_rng_below(&rng, 4) == 0 {
						p.live = false
						append(&dead, p.id)
						sdx_check(c, .Dynamic, ci, dx.dyn_delete(&d, p.id))
						sdx_check(c, .Dynamic, ci, !dx.dyn_delete(&d, p.id))
					}
				}
			}
			sdx_order(&set, &order)
			sdx_gen_hay(&rng, &set, width, 1 + sdx_rng_below(&rng, 200), sdx_rng_below(&rng, 4) == 0, &hay)
			sdx_naive_leftmost(&set, order[:], hay[:], &exp)
			sdx_hash_matches(c, exp[:])
			sdx_sink_reset(&sink, 0)
			rep, err := dx.dyn_scan_leftmost(&d, hay[:], &sc, dx.UNLIMITED_BUDGET, sdx_collect, &sink)
			sdx_check(c, .Dynamic, ci, sdx_complete(rep, err, len(exp)) && sdx_matches_eq(sink.out[:], exp[:]))
		}
		dx.dyn_destroy(&d)
	}
}

// ---- Section F: compressed (SLP) scanning vs naive on the expansion ----

@(private)
sdx_section_slp :: proc(c: ^Sdx_Ctx) {
	rng := Sdx_Rng{s = SDX_SEED_ROOT ~ 0xF6}
	set: Sdx_Set
	order: [dynamic]Sdx_Pat
	pats: [dynamic]dx.Pattern
	exp: [dynamic]dx.Match
	texts: [dynamic][dynamic]u8
	roots: [dynamic]u32
	defer {
		sdx_set_destroy(&set)
		delete(order); delete(pats); delete(exp)
		for t in texts { delete(t) }
		delete(texts); delete(roots)
	}
	runes := [8]rune{'a', 'b', 'a', 'b', 0xE9, 0x20AC, ' ', '_'}

	for ci in 0 ..< SDX_CASE_TARGET {
		c.tally[.Slp].cases += 1
		width := 4 if ci % 3 == 0 else 8
		ruled := ci % 4 != 0
		if ruled { c.slp_ruled += 1 }
		sdx_set_clear(&set, false)
		np := 1 + sdx_rng_below(&rng, 12)
		for i in 0 ..< np {
			enc: [96]u8
			n := 0
			units := 1 + sdx_rng_below(&rng, 6)
			if sdx_rng_below(&rng, 8) == 0 { units = 10 + sdx_rng_below(&rng, 14) }
			for _ in 0 ..< units {
				b, w := utf8.encode_rune(runes[sdx_rng_below(&rng, width)])
				for j in 0 ..< w {
					enc[n] = b[j]
					n += 1
				}
			}
			_ = sdx_set_add(&set, enc[:n], u32(i + 1), dx.Boundary_Rule(sdx_rng_below(&rng, 4)) if ruled else .None)
		}

		dag := slp.slp_dag_init()
		for t in texts { delete(t) }
		clear(&texts)
		clear(&roots)
		// a few base pieces, then repeated concatenation so nodes are shared
		for _ in 0 ..< 3 {
			piece: [40]rune
			pn := 1 + sdx_rng_below(&rng, 40)
			for i in 0 ..< pn { piece[i] = runes[sdx_rng_below(&rng, width)] }
			root, serr := slp.slp_from_runes(&dag, piece[:pn])
			sdx_check(c, .Slp, ci, serr == .None)
			t: [dynamic]u8
			for r in piece[:pn] {
				b, w := utf8.encode_rune(r)
				append(&t, ..b[:w])
			}
			append(&roots, root)
			append(&texts, t)
		}
		steps := 2 + sdx_rng_below(&rng, 10)
		for _ in 0 ..< steps {
			i := sdx_rng_below(&rng, len(roots))
			j := len(roots) - 1 if sdx_rng_below(&rng, 2) == 0 else sdx_rng_below(&rng, len(roots))
			if len(texts[i]) + len(texts[j]) > 4000 { continue }
			root, serr := slp.slp_concat(&dag, roots[i], roots[j])
			sdx_check(c, .Slp, ci, serr == .None)
			t: [dynamic]u8
			append(&t, ..texts[i][:])
			append(&t, ..texts[j][:])
			append(&roots, root)
			append(&texts, t)
		}
		top := len(roots) - 1
		text := texts[top][:]

		sdx_order(&set, &order)
		sdx_naive_overlapping(&set, order[:], text, &exp)
		sdx_hash_matches(c, exp[:])
		sdx_donor_patterns(&set, &pats)
		a, berr := dx.build_automaton(pats[:])
		sdx_check(c, .Slp, ci, berr.status == .Ok)
		if berr.status == .Ok {
			rep, err := dx.slp_scan_ac(&a, &dag, roots[top])
			sdx_check(c, .Slp, ci, err == .None && rep.expanded_bytes == u64(len(text)) && rep.match_count == u64(len(exp)))
			sdx_check(c, .Slp, ci, rep.has_first_match == (len(exp) > 0))
			if len(exp) > 0 {
				sdx_check(c, .Slp, ci, rep.first_match_start == u64(exp[0].start) && rep.first_match_end == u64(exp[0].end) && rep.first_match_id == exp[0].id)
			}
			dx.automaton_destroy(&a)
		}
		slp.slp_dag_destroy(&dag)
	}
}

// ---- fail-closed refusals ----

SDX_REFUSALS_EXPECTED :: u8(13)

@(private)
sdx_build_status :: proc(pats: []dx.Pattern, limits: dx.Limits, fold: bool) -> dx.Build_Status {
	a, err := dx.build_automaton(pats, limits, dx.Build_Options{ascii_case_fold = fold})
	if err.status == .Ok { dx.automaton_destroy(&a) }
	return err.status
}

@(private)
sdx_refusals :: proc(c: ^Sdx_Ctx) -> (n: u8) {
	ab := [2]u8{'a', 'b'}
	up := [2]u8{'A', 'B'}
	empty := [1]dx.Pattern{{bytes = nil, id = 1}}
	dup := [2]dx.Pattern{{bytes = ab[:], id = 1}, {bytes = ab[:], id = 2}}
	fold_dup := [2]dx.Pattern{{bytes = ab[:], id = 1}, {bytes = up[:], id = 2}}
	reserved := [1]dx.Pattern{{bytes = ab[:], id = dx.NONE}}

	if sdx_build_status(empty[:], dx.DEFAULT_LIMITS, false) == .Empty_Pattern { n += 1 }
	if sdx_build_status(dup[:], dx.DEFAULT_LIMITS, false) == .Duplicate_Pattern { n += 1 }
	if sdx_build_status(fold_dup[:], dx.DEFAULT_LIMITS, true) == .Duplicate_Pattern { n += 1 }
	if sdx_build_status(reserved[:], dx.DEFAULT_LIMITS, false) == .Identifier_Reserved { n += 1 }
	short := dx.DEFAULT_LIMITS
	short.max_pattern_bytes = 1
	if sdx_build_status(dup[:1], short, false) == .Pattern_Too_Long { n += 1 }
	few := dx.DEFAULT_LIMITS
	few.max_patterns = 1
	if sdx_build_status(dup[:], few, false) == .Too_Many_Patterns { n += 1 }

	d := dx.dyn_init()
	defer dx.dyn_destroy(&d)
	if dx.dyn_insert(&d, nil, 1).status == .Empty_Pattern { n += 1 }
	if dx.dyn_insert(&d, ab[:], dx.NONE).status == .Identifier_Reserved { n += 1 }
	big: [dx.MAX_PATTERN_BYTES + 1]u8
	if dx.dyn_insert(&d, big[:], 2).status == .Pattern_Too_Long { n += 1 }
	if !dx.dyn_delete(&d, 77) { n += 1 }
	// an id that is still live cannot be inserted again
	if dx.dyn_insert(&d, ab[:], 5).status == .Ok && dx.dyn_insert(&d, up[:], 5).status == .Duplicate_Pattern { n += 1 }

	zero: dx.Automaton
	sink: Sdx_Sink
	defer delete(sink.out)
	_, err := dx.scan_overlapping_single(&zero, ab[:], dx.UNLIMITED_BUDGET, sdx_collect, &sink)
	if err == .Invalid_Automaton && len(sink.out) == 0 { n += 1 }

	one := [1]dx.Pattern{{bytes = ab[:], id = 1}}
	a, berr := dx.build_automaton(one[:])
	if berr.status == .Ok {
		dag := slp.slp_dag_init()
		_, serr := dx.slp_scan_ac(&a, &dag, slp.SLP_EMPTY)
		if serr == .Invalid_Automaton { n += 1 }
		slp.slp_dag_destroy(&dag)
		dx.automaton_destroy(&a)
	}
	sdx_check(c, .Refusal, 0, n == SDX_REFUSALS_EXPECTED)
	return n
}

// ---- probes for the defects found by a001 (minimal cases; a set bit means the defect is back) ----

Sdx_Defects :: struct {
	mask:               u32,
	count:              u8,
	reuse_matches:      u32, // expected 1
	reuse_first_start:  u32, // expected 4
	reuse_same_bytes_error: bool, // delete + reinsert the same bytes and id makes the scan fail
	slp_rule_count:     u64, // expected 0
	static_rule_count:  u64,
}

@(private)
sdx_run_defects :: proc() -> (d: Sdx_Defects) {
	abc := [3]u8{'a', 'b', 'c'}
	xyz := [3]u8{'x', 'y', 'z'}
	hay := [7]u8{'a', 'b', 'c', ' ', 'x', 'y', 'z'}
	sc := dx.scratch_init()
	defer dx.scratch_destroy(&sc)
	sink: Sdx_Sink
	defer delete(sink.out)
	{
		// insert abc as id 1, delete id 1, insert xyz as id 1: only xyz may match
		dyn := dx.dyn_init()
		defer dx.dyn_destroy(&dyn)
		_ = dx.dyn_insert(&dyn, abc[:], 1)
		_, _ = dx.dyn_scan_leftmost(&dyn, hay[:], &sc, dx.UNLIMITED_BUDGET, sdx_collect, &sink)
		_ = dx.dyn_delete(&dyn, 1)
		_ = dx.dyn_insert(&dyn, xyz[:], 1)
		sdx_sink_reset(&sink, 0)
		_, _ = dx.dyn_scan_leftmost(&dyn, hay[:], &sc, dx.UNLIMITED_BUDGET, sdx_collect, &sink)
		d.reuse_matches = u32(len(sink.out))
		if len(sink.out) > 0 { d.reuse_first_start = sink.out[0].start }
		if d.reuse_matches != 1 || d.reuse_first_start != 4 { d.mask |= SDX_DEFECT_DYN_ID_REUSE }
	}
	{
		// same, but re-inserting identical bytes
		dyn := dx.dyn_init()
		defer dx.dyn_destroy(&dyn)
		_ = dx.dyn_insert(&dyn, abc[:], 1)
		sdx_sink_reset(&sink, 0)
		_, _ = dx.dyn_scan_leftmost(&dyn, hay[:], &sc, dx.UNLIMITED_BUDGET, sdx_collect, &sink)
		_ = dx.dyn_delete(&dyn, 1)
		_ = dx.dyn_insert(&dyn, abc[:], 1)
		sdx_sink_reset(&sink, 0)
		_, err := dx.dyn_scan_leftmost(&dyn, hay[:], &sc, dx.UNLIMITED_BUDGET, sdx_collect, &sink)
		d.reuse_same_bytes_error = err != .None
		if d.reuse_same_bytes_error { d.mask |= SDX_DEFECT_DYN_ID_REUSE }
	}
	{
		// pattern "a" with Both_Word on "aaa": no match is allowed
		a_byte := [1]u8{'a'}
		one := [1]dx.Pattern{{bytes = a_byte[:], id = 1, rule = .Both_Word}}
		a, berr := dx.build_automaton(one[:])
		if berr.status == .Ok {
			text := [3]u8{'a', 'a', 'a'}
			sdx_sink_reset(&sink, 0)
			rep, _ := dx.scan_overlapping_single(&a, text[:], dx.UNLIMITED_BUDGET, sdx_collect, &sink)
			d.static_rule_count = rep.matches
			dag := slp.slp_dag_init()
			rs := [3]rune{'a', 'a', 'a'}
			root, _ := slp.slp_from_runes(&dag, rs[:])
			srep, _ := dx.slp_scan_ac(&a, &dag, root)
			d.slp_rule_count = srep.match_count
			if d.slp_rule_count != 0 || d.static_rule_count != 0 { d.mask |= SDX_DEFECT_SLP_BOUNDARY }
			slp.slp_dag_destroy(&dag)
			dx.automaton_destroy(&a)
		}
	}
	m := d.mask
	for m != 0 {
		m &= m - 1
		d.count += 1
	}
	return d
}

// ---- tile ----

Sdx_Outcome :: struct {
	mother:    Sdx_Mother_64,
	receipt:   Sdx_Receipt_64,
	state:     Sdx_State_64,
	snap:      [8]u64,
	all_ok:    bool,
	checks_ok: bool, // no oracle mismatch and every refusal seen
	tally:     [Sdx_Section]Sdx_Tally,
	refusals:  u8,
	defects:   Sdx_Defects,
	reused_ids: u32, // inserts that used the id of a deleted pattern
	slp_ruled:  u32, // compressed cases with boundary rules
}

sdx_run_tile :: proc() -> (out: Sdx_Outcome) {
	c := Sdx_Ctx{digest = 0xcbf29ce484222325}

	sdx_section_static(&c, .Overlap)
	sdx_section_static(&c, .Leftmost)
	sdx_section_static(&c, .Mlp)
	sdx_section_static(&c, .Long)
	sdx_section_dynamic(&c)
	sdx_section_slp(&c)
	out.refusals = sdx_refusals(&c)
	out.defects = sdx_run_defects()
	out.reused_ids = c.reused_ids
	out.slp_ruled = c.slp_ruled
	out.tally = c.tally

	cases, mism: u32
	comps: u64
	flags := u32(0)
	checks := u32(0)
	for sec in Sdx_Section {
		t := c.tally[sec]
		cases += t.cases
		mism += t.mismatches
		comps += t.comparisons
		if t.mismatches == 0 && t.comparisons > 0 {
			flags |= u32(1) << uint(sec)
			checks += 1
		}
	}
	out.checks_ok = mism == 0 && out.refusals == SDX_REFUSALS_EXPECTED && checks == u32(len(Sdx_Section))
	out.all_ok = out.checks_ok && out.defects.count == 0

	belnap := SDX_BELNAP_FALSE
	if out.all_ok {
		belnap = SDX_BELNAP_TRUE
	} else if out.checks_ok {
		belnap = SDX_BELNAP_CONTESTED
	}

	out.mother = sdx_make_mother(flags, u32(size_of(dx.Automaton)), u32(size_of(dx.Dynamic_Dragonfly)))
	out.receipt = Sdx_Receipt_64{
		magic_ver         = SDX_MAGIC,
		belnap            = belnap,
		all_ok            = 1 if out.all_ok else 0,
		refusals_verified = out.refusals,
		defects_recorded  = out.defects.count,
		cases_checked     = cases,
		mismatches        = mism,
		overlap_cases     = c.tally[.Overlap].cases,
		leftmost_cases    = c.tally[.Leftmost].cases,
		mlp_cases         = c.tally[.Mlp].cases,
		long_cases        = c.tally[.Long].cases,
		dynamic_cases     = c.tally[.Dynamic].cases,
		slp_cases         = c.tally[.Slp].cases,
		oracle_matches    = c.oracle_matches,
		output_digest     = c.digest,
		comparisons       = u32(comps),
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = sdx_crc32_bytes(raw_r[:60])

	out.state = Sdx_State_64{
		step_clk       = comps,
		flags          = flags,
		all_ok         = 1 if out.all_ok else 0,
		reserved0      = u8(out.defects.mask),
		checks_passed  = checks,
		refusals_seen  = u32(out.refusals),
		last_digest_lo = c.digest,
		last_digest_hi = u64(out.receipt.checksum_crc32),
		rng_state      = SDX_SEED_ROOT,
	}
	out.snap = [8]u64{
		u64(cases),
		u64(mism),
		comps,
		c.digest,
		u64(out.refusals),
		u64(out.defects.mask),
		c.oracle_matches,
		u64(out.receipt.checksum_crc32),
	}
	return out
}

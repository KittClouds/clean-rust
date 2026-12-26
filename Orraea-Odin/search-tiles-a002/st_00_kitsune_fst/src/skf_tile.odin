package st_kitsune_fst

// Wraps kitsune-fst (eba, lazy_fst, lens_rope) read-only and checks it against
// brute-force oracles written here.
//
// a002 wraps kitsune-fst-a002. The random sections include the shapes that a001
// had to leave out: more than 64 atoms, fixed output in front of copied output,
// and compose nested up to four deep. SKF-D1 to SKF-D4 are still probed one by
// one, and all four must stay fixed.

import kf "kitsune_a002:."
import "core:slice"

// ---- deterministic RNG + tally ----

Skf_Rng :: struct { s: u64 }

skf_rng_next :: proc "contextless" (r: ^Skf_Rng) -> u64 {
	x := r.s
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	r.s = x
	return x
}

skf_rng_below :: proc "contextless" (r: ^Skf_Rng, n: int) -> int {
	return int(skf_rng_next(r) % u64(n))
}

Skf_Section :: enum u8 { Eba, Dict, Regex, Equiv, Compose, Lens, Rope, Refusal }

Skf_Tally :: struct {
	cases:          u32,
	mismatches:     u32,
	comparisons:    u64,
	first_bad_case: i32,
	known_defect:   u32, // always 0 in a002: no mismatch is excused
}

Skf_Ctx :: struct {
	tally:  [Skf_Section]Skf_Tally,
	digest: u64,
}

skf_mix :: proc "contextless" (c: ^Skf_Ctx, v: u64) {
	c.digest = (c.digest ~ v) * 0x100000001b3
}

skf_check :: proc "contextless" (c: ^Skf_Ctx, sec: Skf_Section, case_idx: int, ok: bool) {
	t := &c.tally[sec]
	t.comparisons += 1
	if !ok {
		if t.mismatches == 0 {
			t.first_bad_case = i32(case_idx)
		}
		t.mismatches += 1
	}
}

skf_runes_eq :: proc "contextless" (a, b: []rune) -> bool {
	if len(a) != len(b) { return false }
	for i in 0 ..< len(a) {
		if a[i] != b[i] { return false }
	}
	return true
}

// ---- Section A: effective boolean algebra vs membership brute force ----

@(private)
skf_gen_ranges :: proc(rng: ^Skf_Rng, out: ^[dynamic]kf.Char_Range) {
	clear(out)
	n := skf_rng_below(rng, 6)
	for _ in 0 ..< n {
		lo := rune(skf_rng_below(rng, 220))
		if skf_rng_below(rng, 8) == 0 {
			lo = kf.RUNE_MAX - rune(skf_rng_below(rng, 48))
		}
		// width -3..39: negative widths exercise the lo > hi drop path
		hi := lo + rune(skf_rng_below(rng, 43) - 3)
		append(out, kf.Char_Range{lo = lo, hi = hi})
	}
}

@(private)
skf_member :: proc "contextless" (raw: []kf.Char_Range, x: rune) -> bool {
	if x < kf.RUNE_MIN || x > kf.RUNE_MAX { return false }
	for r in raw {
		if r.lo <= x && x <= r.hi { return true }
	}
	return false
}

@(private)
skf_canonical :: proc "contextless" (p: kf.Pred) -> bool {
	for r, i in p.ranges {
		if r.lo > r.hi || r.lo < kf.RUNE_MIN || r.hi > kf.RUNE_MAX { return false }
		if i > 0 && r.lo <= p.ranges[i - 1].hi + 1 { return false }
	}
	return true
}

@(private)
skf_section_eba :: proc(c: ^Skf_Ctx) {
	rng := Skf_Rng{s = SKF_SEED_ROOT ~ 0xA1}
	probes := make([dynamic]rune)
	defer delete(probes)
	for x in 0 ..< 300 { append(&probes, rune(x)) }
	for x in 0 ..< 64 { append(&probes, kf.RUNE_MAX - rune(x)) }

	ra := make([dynamic]kf.Char_Range)
	rb := make([dynamic]kf.Char_Range)
	defer { delete(ra); delete(rb) }

	for ci in 0 ..< SKF_CASE_TARGET {
		c.tally[.Eba].cases += 1
		skf_gen_ranges(&rng, &ra)
		skf_gen_ranges(&rng, &rb)
		a := kf.pred_from_ranges(ra[:])
		b := kf.pred_from_ranges(rb[:])
		p_not := kf.pred_not(a)
		p_or := kf.pred_or(a, b)
		p_ro := kf.pred_or(b, a)
		p_and := kf.pred_and(a, b)
		p_diff := kf.pred_diff(a, b)

		skf_check(c, .Eba, ci, skf_canonical(a) && skf_canonical(p_not) && skf_canonical(p_or) && skf_canonical(p_and) && skf_canonical(p_diff))
		skf_check(c, .Eba, ci, kf.pred_equals(p_or, p_ro))

		agree := true
		for x in probes {
			ma := skf_member(ra[:], x)
			mb := skf_member(rb[:], x)
			if kf.pred_matches(a, x) != ma { agree = false }
			if kf.pred_matches(p_not, x) != !ma { agree = false }
			if kf.pred_matches(p_or, x) != (ma || mb) { agree = false }
			if kf.pred_matches(p_and, x) != (ma && mb) { agree = false }
			if kf.pred_matches(p_diff, x) != (ma && !mb) { agree = false }
		}
		skf_check(c, .Eba, ci, agree)

		// minterm partition over 2..6 predicates
		k := 2 + skf_rng_below(&rng, 5)
		raws: [6][dynamic]kf.Char_Range
		preds: [6]kf.Pred
		for i in 0 ..< k {
			raws[i] = make([dynamic]kf.Char_Range)
			skf_gen_ranges(&rng, &raws[i])
			preds[i] = kf.pred_from_ranges(raws[i][:])
		}
		ms := kf.pred_minterms(preds[:k])
		part := true
		for x in probes {
			hits := 0
			mask := u64(0)
			for m in ms {
				if kf.pred_matches(m.pred, x) {
					hits += 1
					mask = m.mask
				}
			}
			want := u64(0)
			for i in 0 ..< k {
				if skf_member(raws[i][:], x) { want |= u64(1) << uint(i) }
			}
			if hits != 1 || mask != want { part = false }
		}
		skf_check(c, .Eba, ci, part)
		skf_mix(c, u64(len(ms)) << 32 | u64(len(p_or.ranges)))

		kf.minterms_destroy(ms)
		for i in 0 ..< k {
			delete(raws[i])
			kf.pred_destroy(&preds[i])
		}
		kf.pred_destroy(&a)
		kf.pred_destroy(&b)
		kf.pred_destroy(&p_not)
		kf.pred_destroy(&p_or)
		kf.pred_destroy(&p_ro)
		kf.pred_destroy(&p_and)
		kf.pred_destroy(&p_diff)
	}
}

// ---- shared: run all three donor transduction paths against one expectation ----

Skf_Engines :: struct {
	u:     ^kf.Universe,
	root:  kf.Expr_Id,
	lazy:  kf.Lazy_sFT,
	eager: kf.Eager_sFT,
}

@(private)
skf_engines_init :: proc(u: ^kf.Universe, root: kf.Expr_Id) -> Skf_Engines {
	return Skf_Engines{u = u, root = root, lazy = kf.lazy_sft_init(u, root), eager = kf.eager_compile(u, root)}
}

@(private)
skf_engines_destroy :: proc(e: ^Skf_Engines) {
	kf.lazy_sft_destroy(&e.lazy)
	kf.eager_sft_destroy(&e.eager)
}

// Returns the deriv-path acceptance so callers can enumerate.
@(private)
skf_engines_check :: proc(c: ^Skf_Ctx, sec: Skf_Section, ci: int, e: ^Skf_Engines, input: []rune, exp_ok: bool, exp: []rune) -> bool {
	o1, ok1 := kf.lazy_transduce(e.u, e.root, input)
	o2, ok2 := kf.lazy_sft_transduce(e.u, &e.lazy, input)
	o3, ok3 := kf.eager_transduce(e.u, &e.eager, input)
	skf_check(c, sec, ci, ok1 == exp_ok && (!ok1 || skf_runes_eq(o1, exp)))
	skf_check(c, sec, ci, ok2 == exp_ok && (!ok2 || skf_runes_eq(o2, exp)))
	skf_check(c, sec, ci, ok3 == exp_ok && (!ok3 || skf_runes_eq(o3, exp)))
	h := u64(1) if ok1 else u64(0)
	for r in o1 { h = h * 31 + u64(r) }
	skf_mix(c, h)
	if ok1 { delete(o1) }
	if ok2 { delete(o2) }
	if ok3 { delete(o3) }
	return ok1
}

// ---- Section B: dictionary lookup + enumeration vs a plain sorted list ----

SKF_WORD_MAX :: 5

Skf_Word :: struct {
	n:  int,
	ch: [8]rune,
}

@(private)
skf_word_less :: proc(a, b: Skf_Word) -> bool {
	for i in 0 ..< min(a.n, b.n) {
		if a.ch[i] != b.ch[i] { return a.ch[i] < b.ch[i] }
	}
	return a.n < b.n
}

@(private)
skf_word_find :: proc(list: []Skf_Word, w: Skf_Word) -> int {
	lo := 0
	hi := len(list)
	for lo < hi {
		mid := (lo + hi) / 2
		if skf_word_less(list[mid], w) {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	if lo < len(list) && !skf_word_less(w, list[lo]) { return lo }
	return -1
}

@(private)
skf_dict_query :: proc(c: ^Skf_Ctx, ci: int, e: ^Skf_Engines, list: []Skf_Word, w: Skf_Word) -> bool {
	w_local := w
	idx := skf_word_find(list, w)
	exp: [16]rune
	n := 0
	if idx >= 0 {
		for i in 0 ..< w.n { exp[i] = w.ch[i] }
		exp[w.n] = '='
		exp[w.n + 1] = rune('0' + idx)
		n = w.n + 2
	}
	return skf_engines_check(c, .Dict, ci, e, w_local.ch[:w_local.n], idx >= 0, exp[:n])
}

// pre-order walk over {a,b,c,d}^0..3 visits strings in lexicographic order
@(private)
skf_dict_walk :: proc(c: ^Skf_Ctx, ci: int, e: ^Skf_Engines, list: []Skf_Word, w: Skf_Word, accepted: ^[dynamic]Skf_Word) {
	if skf_dict_query(c, ci, e, list, w) {
		append(accepted, w)
	}
	if w.n >= 3 { return }
	for ch in 'a' ..= 'd' {
		nxt := w
		nxt.ch[nxt.n] = ch
		nxt.n += 1
		skf_dict_walk(c, ci, e, list, nxt, accepted)
	}
}

@(private)
skf_section_dict :: proc(c: ^Skf_Ctx) {
	rng := Skf_Rng{s = SKF_SEED_ROOT ~ 0xB2}
	list := make([dynamic]Skf_Word)
	accepted := make([dynamic]Skf_Word)
	defer { delete(list); delete(accepted) }

	for ci in 0 ..< SKF_CASE_TARGET {
		c.tally[.Dict].cases += 1
		clear(&list)
		want := 1 + skf_rng_below(&rng, 8 if ci % 4 != 0 else 40)
		for len(list) < want {
			w: Skf_Word
			w.n = 1 + skf_rng_below(&rng, SKF_WORD_MAX)
			for i in 0 ..< w.n { w.ch[i] = 'a' + rune(skf_rng_below(&rng, 4)) }
			dup := false
			for o in list {
				if o == w { dup = true }
			}
			if !dup { append(&list, w) }
		}
		slice.sort_by(list[:], skf_word_less)

		u := kf.universe_init()
		exprs: [40]kf.Expr_Id
		for w, wi in list {
			tag := [2]rune{'=', rune('0' + wi)}
			e := kf.expr_eps(&u, kf.intern_const_out(&u, tag[:]))
			for j := w.n - 1; j >= 0; j -= 1 {
				atom := kf.expr_atom(&u, kf.pred_single(w.ch[j]), kf.Output_Fn{kind = .Echo})
				e = kf.expr_concat(&u, atom, e)
			}
			exprs[wi] = e
		}
		root := kf.expr_union(&u, ..exprs[:len(list)])
		engines := skf_engines_init(&u, root)

		clear(&accepted)
		skf_dict_walk(c, ci, &engines, list[:], Skf_Word{}, &accepted)

		// enumeration: accepted set up to length 3 == sorted list filtered to length 3
		j := 0
		same := true
		for w in list {
			if w.n > 3 { continue }
			if j >= len(accepted) || accepted[j] != w { same = false }
			j += 1
		}
		skf_check(c, .Dict, ci, same && j == len(accepted))

		for w in list { _ = skf_dict_query(c, ci, &engines, list[:], w) }
		for _ in 0 ..< 8 {
			w: Skf_Word
			w.n = skf_rng_below(&rng, 8)
			for i in 0 ..< w.n {
				w.ch[i] = 'z' if skf_rng_below(&rng, 12) == 0 else 'a' + rune(skf_rng_below(&rng, 4))
			}
			_ = skf_dict_query(c, ci, &engines, list[:], w)
		}

		skf_engines_destroy(&engines)
		kf.universe_destroy(&u)
	}
}

// ---- Section C: random transducers vs an independent position-set matcher ----

Skf_Rx_Kind :: enum u8 { Atom, Cat, Alt, Star }

Skf_Rx :: struct {
	kind:   Skf_Rx_Kind,
	lo, hi: rune,
	a, b:   int,
}

@(private)
skf_rx_add :: proc(pool: ^[dynamic]Skf_Rx, n: Skf_Rx) -> int {
	append(pool, n)
	return len(pool) - 1
}

@(private)
skf_rx_gen :: proc(rng: ^Skf_Rng, pool: ^[dynamic]Skf_Rx, depth: int) -> int {
	pick := skf_rng_below(rng, 8)
	if depth >= 3 || pick < 2 {
		lo := 'a' + rune(skf_rng_below(rng, 3))
		hi := lo + rune(skf_rng_below(rng, int('c' - lo) + 1))
		return skf_rx_add(pool, Skf_Rx{kind = .Atom, lo = lo, hi = hi})
	}
	if pick < 7 {
		kind := Skf_Rx_Kind.Cat if pick < 5 else Skf_Rx_Kind.Alt
		a := skf_rx_gen(rng, pool, depth + 1)
		b := skf_rx_gen(rng, pool, depth + 1)
		return skf_rx_add(pool, Skf_Rx{kind = kind, a = a, b = b})
	}
	a := skf_rx_gen(rng, pool, depth + 1)
	return skf_rx_add(pool, Skf_Rx{kind = .Star, a = a})
}

@(private)
skf_rx_build :: proc(u: ^kf.Universe, pool: []Skf_Rx, id: int) -> kf.Expr_Id {
	n := pool[id]
	switch n.kind {
	case .Atom:
		return kf.expr_atom(u, kf.pred_range(n.lo, n.hi), kf.Output_Fn{kind = .Echo})
	case .Cat:
		l := skf_rx_build(u, pool, n.a)
		r := skf_rx_build(u, pool, n.b)
		return kf.expr_concat(u, l, r)
	case .Alt:
		l := skf_rx_build(u, pool, n.a)
		r := skf_rx_build(u, pool, n.b)
		return kf.expr_union(u, l, r)
	case .Star:
		return kf.expr_star(u, skf_rx_build(u, pool, n.a))
	}
	return kf.EXPR_EMPTY
}

// Set of end positions (bit j = input[i:j] is in the language of node id). len(input) <= 63.
@(private)
skf_rx_ends :: proc(pool: []Skf_Rx, id: int, input: []rune, i: int) -> u64 {
	n := pool[id]
	switch n.kind {
	case .Atom:
		if i < len(input) && n.lo <= input[i] && input[i] <= n.hi {
			return u64(1) << uint(i + 1)
		}
		return 0
	case .Cat:
		mids := skf_rx_ends(pool, n.a, input, i)
		out := u64(0)
		for j in i ..= len(input) {
			if (mids & (u64(1) << uint(j))) != 0 {
				out |= skf_rx_ends(pool, n.b, input, j)
			}
		}
		return out
	case .Alt:
		return skf_rx_ends(pool, n.a, input, i) | skf_rx_ends(pool, n.b, input, i)
	case .Star:
		set := u64(1) << uint(i)
		for j in i ..= len(input) {
			if (set & (u64(1) << uint(j))) != 0 {
				more := skf_rx_ends(pool, n.a, input, j)
				for k in j + 1 ..= len(input) {
					set |= more & (u64(1) << uint(k))
				}
			}
		}
		return set
	}
	return 0
}

@(private)
skf_rx_accepts :: proc(pool: []Skf_Rx, id: int, input: []rune) -> bool {
	return (skf_rx_ends(pool, id, input, 0) & (u64(1) << uint(len(input)))) != 0
}

// Fills buf with the x-th string of length n over 'a'.. (base symbols).
@(private)
skf_nth_string :: proc "contextless" (buf: []rune, n, x, base: int) {
	v := x
	for i := n - 1; i >= 0; i -= 1 {
		buf[i] = 'a' + rune(v % base)
		v /= base
	}
}

@(private)
skf_pow :: proc "contextless" (b, e: int) -> int {
	r := 1
	for _ in 0 ..< e { r *= b }
	return r
}

@(private)
skf_section_regex :: proc(c: ^Skf_Ctx) {
	rng := Skf_Rng{s = SKF_SEED_ROOT ~ 0xC3}
	pool := make([dynamic]Skf_Rx)
	defer delete(pool)
	buf: [64]rune

	for ci in 0 ..< SKF_CASE_TARGET {
		c.tally[.Regex].cases += 1
		clear(&pool)
		top := skf_rx_gen(&rng, &pool, 0)
		u := kf.universe_init()
		root := skf_rx_build(&u, pool[:], top)
		engines := skf_engines_init(&u, root)

		for n in 0 ..= 4 {
			for x in 0 ..< skf_pow(3, n) {
				skf_nth_string(buf[:n], n, x, 3)
				ok := skf_rx_accepts(pool[:], top, buf[:n])
				_ = skf_engines_check(c, .Regex, ci, &engines, buf[:n], ok, buf[:n])
			}
		}
		// length >= 32 drives lazy_transduce through its memoised path
		for _ in 0 ..< 4 {
			n := 32 + skf_rng_below(&rng, 16)
			for i in 0 ..< n { buf[i] = 'a' + rune(skf_rng_below(&rng, 3)) }
			ok := skf_rx_accepts(pool[:], top, buf[:n])
			_ = skf_engines_check(c, .Regex, ci, &engines, buf[:n], ok, buf[:n])
		}

		skf_engines_destroy(&engines)
		kf.universe_destroy(&u)
	}
}

// expr_equiv vs exhaustive comparison over all strings up to length 7.
@(private)
skf_section_equiv :: proc(c: ^Skf_Ctx) -> (unwitnessed: u32) {
	rng := Skf_Rng{s = SKF_SEED_ROOT ~ 0xD4}
	pool := make([dynamic]Skf_Rx)
	defer delete(pool)
	buf: [8]rune

	for ci in 0 ..< SKF_CASE_TARGET {
		c.tally[.Equiv].cases += 1
		clear(&pool)
		a := skf_rx_gen(&rng, &pool, 1)
		x, y: int
		switch ci % 4 {
		case 0:
			x = a
			y = skf_rx_gen(&rng, &pool, 1)
		case 1:
			b := skf_rx_gen(&rng, &pool, 1)
			x = skf_rx_add(&pool, Skf_Rx{kind = .Alt, a = a, b = b})
			y = skf_rx_add(&pool, Skf_Rx{kind = .Alt, a = b, b = a})
		case 2:
			// a a* and a* a are the same language with different shapes
			star := skf_rx_add(&pool, Skf_Rx{kind = .Star, a = a})
			x = skf_rx_add(&pool, Skf_Rx{kind = .Cat, a = a, b = star})
			y = skf_rx_add(&pool, Skf_Rx{kind = .Cat, a = star, b = a})
		case 3:
			x = skf_rx_add(&pool, Skf_Rx{kind = .Star, a = a})
			y = a
		}
		u := kf.universe_init()
		ex := skf_rx_build(&u, pool[:], x)
		ey := skf_rx_build(&u, pool[:], y)
		got := kf.expr_equiv(&u, ex, ey)

		differ := false
		for n := 0; n <= 7 && !differ; n += 1 {
			for k in 0 ..< skf_pow(3, n) {
				skf_nth_string(buf[:n], n, k, 3)
				if skf_rx_accepts(pool[:], x, buf[:n]) != skf_rx_accepts(pool[:], y, buf[:n]) {
					differ = true
					break
				}
			}
		}
		// "equivalent" must have no witness; "different" without a witness is counted, not failed
		skf_check(c, .Equiv, ci, !(got && differ))
		if ci % 4 == 1 || ci % 4 == 2 {
			skf_check(c, .Equiv, ci, got)
		}
		if !got && !differ { unwitnessed += 1 }
		skf_mix(c, u64(2) if got else u64(3))
		kf.universe_destroy(&u)
	}
	return unwitnessed
}

// ---- Section D: compose of two to four stages, nested either way, vs direct per-rune mapping ----

Skf_Map :: struct {
	live:   bool,
	n:      int,
	out:    [3]rune,
}

@(private)
skf_compose_stage :: proc(u: ^kf.Universe, rng: ^Skf_Rng, table: ^[4]Skf_Map) -> kf.Expr_Id {
	table^ = {}
	atoms: [4]kf.Expr_Id
	na := 0
	lo := 0
	for lo < 4 {
		span := 1 + skf_rng_below(rng, 4 - lo)
		hi := lo + span - 1
		kind := skf_rng_below(rng, 5)
		if kind == 4 && na > 0 {
			lo = hi + 1 // hole: these runes are outside this stage's domain
			continue
		}
		p := kf.pred_range('a' + rune(lo), 'a' + rune(hi))
		ofn: kf.Output_Fn
		konst: [2]rune
		kn := 0
		delta := 0
		switch kind {
		case 0, 4:
			ofn = kf.Output_Fn{kind = .Echo}
		case 1:
			delta = skf_rng_below(rng, 4 - hi + lo) - lo // keeps lo+delta..hi+delta inside a..d
			ofn = kf.Output_Fn{kind = .Offset, delta = i32(delta)}
		case 2:
			ofn = kf.Output_Fn{kind = .Drop}
		case 3:
			kn = 1 + skf_rng_below(rng, 2)
			for i in 0 ..< kn { konst[i] = 'a' + rune(skf_rng_below(rng, 4)) }
			ofn = kf.intern_const_out(u, konst[:kn])
		}
		first := [1]rune{'a' + rune(skf_rng_below(rng, 4))}
		prefixed := skf_rng_below(rng, 4) == 0
		for x in lo ..= hi {
			m := Skf_Map{live = true}
			switch kind {
			case 0, 4:
				m.n = 1
				m.out[0] = 'a' + rune(x)
			case 1:
				m.n = 1
				m.out[0] = 'a' + rune(x + delta)
			case 3:
				m.n = kn
				m.out[0] = konst[0]
				m.out[1] = konst[1]
			}
			if prefixed {
				m.out = {first[0], m.out[0], m.out[1]}
				m.n += 1
			}
			table[x] = m
		}
		atoms[na] = kf.expr_atom(u, p, ofn)
		if prefixed { atoms[na] = kf.expr_concat(u, kf.expr_eps(u, kf.intern_const_out(u, first[:])), atoms[na]) }
		na += 1
		lo = hi + 1
	}
	return kf.expr_star(u, kf.expr_union(u, ..atoms[:na]))
}

@(private)
skf_compose_expect :: proc(stages: [][4]Skf_Map, input: []rune, tmp, out: ^[dynamic]rune) -> bool {
	clear(out)
	append(out, ..input)
	for &stage in stages {
		clear(tmp)
		append(tmp, ..out[:])
		clear(out)
		for r in tmp {
			m := stage[int(r - 'a')]
			if !m.live { return false }
			for i in 0 ..< m.n { append(out, m.out[i]) }
		}
	}
	return true
}

@(private)
skf_section_compose :: proc(c: ^Skf_Ctx) {
	rng := Skf_Rng{s = SKF_SEED_ROOT ~ 0xE5}
	exp := make([dynamic]rune)
	tmp := make([dynamic]rune)
	defer { delete(exp); delete(tmp) }
	buf: [64]rune

	for ci in 0 ..< SKF_CASE_TARGET {
		c.tally[.Compose].cases += 1
		u := kf.universe_init()
		maps: [4][4]Skf_Map
		parts: [4]kf.Expr_Id
		ns := 2 + ci % 3
		for i in 0 ..< ns { parts[i] = skf_compose_stage(&u, &rng, &maps[i]) }
		// join two neighbours at a time, in a random order, so both nestings occur
		for np := ns; np > 1; np -= 1 {
			at := skf_rng_below(&rng, np - 1)
			parts[at] = kf.expr_compose(&u, parts[at], parts[at + 1])
			for i in at + 1 ..< np - 1 { parts[i] = parts[i + 1] }
		}
		root := parts[0]
		engines := skf_engines_init(&u, root)

		for n in 0 ..= 3 {
			for x in 0 ..< skf_pow(4, n) {
				skf_nth_string(buf[:n], n, x, 4)
				ok := skf_compose_expect(maps[:ns], buf[:n], &tmp, &exp)
				_ = skf_engines_check(c, .Compose, ci, &engines, buf[:n], ok, exp[:])
			}
		}
		// long inputs: draw only accepted runes when there are any, so the accept path runs
		good: [4]rune
		ng := 0
		for x in 0 ..< 4 {
			one := [1]rune{'a' + rune(x)}
			if skf_compose_expect(maps[:ns], one[:], &tmp, &exp) {
				good[ng] = one[0]
				ng += 1
			}
		}
		for _ in 0 ..< 4 {
			n := 32 + skf_rng_below(&rng, 16)
			for i in 0 ..< n {
				buf[i] = good[skf_rng_below(&rng, ng)] if ng > 0 else 'a' + rune(skf_rng_below(&rng, 4))
			}
			ok := skf_compose_expect(maps[:ns], buf[:n], &tmp, &exp)
			_ = skf_engines_check(c, .Compose, ci, &engines, buf[:n], ok, exp[:])
		}

		skf_engines_destroy(&engines)
		kf.universe_destroy(&u)
	}
}

// ---- Section E: bidirectional lenses (GetPut / PutGet / Create) ----

@(private)
skf_upper :: proc(b: u8) -> u8 { return b - 32 }
@(private)
skf_lower :: proc(b: u8) -> u8 { return b + 32 }

@(private)
skf_bytes_eq :: proc "contextless" (a, b: []u8) -> bool {
	if len(a) != len(b) { return false }
	for i in 0 ..< len(a) {
		if a[i] != b[i] { return false }
	}
	return true
}

@(private)
skf_push_run :: proc(rng: ^Skf_Rng, out: ^[dynamic]u8, base: u8, span, n: int) {
	for _ in 0 ..< n { append(out, base + u8(skf_rng_below(rng, span))) }
}

@(private)
skf_section_lens :: proc(c: ^Skf_Ctx) {
	rng := Skf_Rng{s = SKF_SEED_ROOT ~ 0xF6}
	lower_cls, space_cls, digit_cls, tag_cls: kf.Byte_Class
	for ch in 'a' ..= 'z' { lower_cls += {u8(ch)} }
	space_cls += {' '}
	for ch in '0' ..= '9' { digit_cls += {u8(ch)} }
	tag_cls += {' ', '#'}
	seps := [3]string{":", "=", "->"}

	key, sp, num, tail, src, view, key2, num2, view2, want, bad: [dynamic]u8
	defer {
		delete(key); delete(sp); delete(num); delete(tail); delete(src); delete(view)
		delete(key2); delete(num2); delete(view2); delete(want); delete(bad)
	}

	for ci in 0 ..< SKF_CASE_TARGET {
		c.tally[.Lens].cases += 1
		sep := transmute([]u8)seps[skf_rng_below(&rng, 3)]
		def_sp := []u8{' '}
		def_tag := []u8{' ', '#'}
		l := kf.lens_concat(
			kf.lens_map_byte(lower_cls, skf_upper, skf_lower),
			kf.lens_concat(
				kf.lens_del(space_cls, def_sp),
				kf.lens_concat(
					kf.lens_ins(sep),
					kf.lens_concat(kf.lens_copy(digit_cls), kf.lens_del(tag_cls, def_tag)),
				),
			),
		)

		clear(&key); clear(&sp); clear(&num); clear(&tail); clear(&key2); clear(&num2)
		skf_push_run(&rng, &key, 'a', 26, 1 + skf_rng_below(&rng, 6))
		for _ in 0 ..< 1 + skf_rng_below(&rng, 4) { append(&sp, u8(' ')) }
		skf_push_run(&rng, &num, '0', 10, 1 + skf_rng_below(&rng, 5))
		for _ in 0 ..< skf_rng_below(&rng, 4) { append(&tail, '#' if skf_rng_below(&rng, 2) == 0 else ' ') }
		skf_push_run(&rng, &key2, 'a', 26, 1 + skf_rng_below(&rng, 6))
		skf_push_run(&rng, &num2, '0', 10, 1 + skf_rng_below(&rng, 5))

		clear(&src)
		append(&src, ..key[:]); append(&src, ..sp[:]); append(&src, ..num[:]); append(&src, ..tail[:])
		clear(&view)
		for b in key { append(&view, b - 32) }
		append(&view, ..sep); append(&view, ..num[:])
		clear(&view2)
		for b in key2 { append(&view2, b - 32) }
		append(&view2, ..sep); append(&view2, ..num2[:])

		got, ok := kf.lens_get(l, src[:])
		skf_check(c, .Lens, ci, ok && skf_bytes_eq(got, view[:]))

		back, ok_gp := kf.lens_put(l, src[:], view[:]) // GetPut
		skf_check(c, .Lens, ci, ok_gp && skf_bytes_eq(back, src[:]))

		// put of an edited view keeps the old spacing and tail
		clear(&want)
		append(&want, ..key2[:]); append(&want, ..sp[:]); append(&want, ..num2[:]); append(&want, ..tail[:])
		upd, ok_p := kf.lens_put(l, src[:], view2[:])
		skf_check(c, .Lens, ci, ok_p && skf_bytes_eq(upd, want[:]))

		got2, ok_g2 := kf.lens_get(l, upd) // PutGet
		skf_check(c, .Lens, ci, ok_g2 && skf_bytes_eq(got2, view2[:]))

		// Create: no prior source, defaults are used
		clear(&want)
		append(&want, ..key2[:]); append(&want, ..def_sp); append(&want, ..num2[:]); append(&want, ..def_tag)
		made, ok_c := kf.lens_put(l, nil, view2[:])
		skf_check(c, .Lens, ci, ok_c && skf_bytes_eq(made, want[:]))

		// fail-closed: foreign byte in source, missing separator, junk after view
		clear(&bad)
		append(&bad, ..src[:])
		bad[skf_rng_below(&rng, len(bad))] = '!'
		rb, ok_b := kf.lens_get(l, bad[:])
		skf_check(c, .Lens, ci, !ok_b)
		clear(&bad)
		for b in key { append(&bad, b - 32) }
		append(&bad, ..num[:])
		rm, ok_m := kf.lens_put(l, src[:], bad[:])
		skf_check(c, .Lens, ci, !ok_m)
		clear(&bad)
		append(&bad, ..view[:]); append(&bad, u8('!'))
		rj, ok_j := kf.lens_put(l, src[:], bad[:])
		skf_check(c, .Lens, ci, !ok_j)

		h := u64(0)
		for b in upd { h = h * 131 + u64(b) }
		skf_mix(c, h)

		delete(got); delete(back); delete(upd); delete(got2); delete(made)
		delete(rb); delete(rm); delete(rj)
		kf.lens_destroy(l)
	}
}

// ---- Section F: transition-monoid rope under random edits vs a flat buffer ----

// own flat run of the DFA, independent of the donor's dfa_transduce_eager
@(private)
skf_flat_run :: proc(dfa: ^kf.DFA_Transducer, input: []u8, out: ^[dynamic]u8) -> u8 {
	clear(out)
	st := dfa.init_state
	for b in input {
		if dfa.emits[st][b] != 0 { append(out, dfa.out_byte[st][b]) }
		st = dfa.next_state[st][b]
	}
	return st
}

@(private)
skf_section_rope :: proc(c: ^Skf_Ctx) {
	rng := Skf_Rng{s = SKF_SEED_ROOT ~ 0x1F}
	alphabet := [6]u8{'a', 'b', ' ', '#', '\n', 0xFF}
	flat, patch, exp: [dynamic]u8
	defer { delete(flat); delete(patch); delete(exp) }
	dfa := new(kf.DFA_Transducer)
	defer free(dfa)

	for ci in 0 ..< SKF_CASE_TARGET {
		c.tally[.Rope].cases += 1
		q := 1 + skf_rng_below(&rng, 8)
		dfa.num_states = u8(q)
		dfa.init_state = u8(skf_rng_below(&rng, q))
		for s in 0 ..< q {
			for b in alphabet {
				dfa.next_state[s][b] = u8(skf_rng_below(&rng, q))
				dfa.emits[s][b] = u8(skf_rng_below(&rng, 2))
				dfa.out_byte[s][b] = u8(skf_rng_next(&rng))
			}
		}
		clear(&flat)
		start := 0 if ci % 8 == 0 else skf_rng_below(&rng, 300)
		for _ in 0 ..< start { append(&flat, alphabet[skf_rng_below(&rng, 6)]) }
		rope := kf.rope_init(dfa, flat[:])

		for step in 0 ..= 24 {
			if step > 0 {
				n := len(flat)
				if skf_rng_below(&rng, 2) == 0 || n == 0 {
					pos := skf_rng_below(&rng, n + 4) // past-the-end positions clamp
					plen := 1 + skf_rng_below(&rng, 16)
					if skf_rng_below(&rng, 8) == 0 { plen = 65 + skf_rng_below(&rng, 90) }
					clear(&patch)
					for _ in 0 ..< plen { append(&patch, alphabet[skf_rng_below(&rng, 6)]) }
					kf.rope_insert(&rope, u32(pos), patch[:])
					at := min(pos, n)
					resize(&flat, n + plen)
					copy(flat[at + plen:], flat[at:n])
					copy(flat[at:at + plen], patch[:])
				} else {
					pos := skf_rng_below(&rng, n + 4) // out-of-range delete is a no-op
					count := skf_rng_below(&rng, 90)
					kf.rope_delete(&rope, u32(pos), u32(count))
					if pos < n && count > 0 {
						end := min(pos + count, n)
						copy(flat[pos:], flat[end:n])
						resize(&flat, n - (end - pos))
					}
				}
			}
			st := skf_flat_run(dfa, flat[:], &exp)
			rst, rlen := kf.rope_summary_query(&rope)
			out := kf.rope_transduce(&rope)
			ref, ref_st := kf.dfa_transduce_eager(dfa, flat[:])
			skf_check(c, .Rope, ci, int(kf.rope_len(&rope)) == len(flat) && rst == st && int(rlen) == len(exp))
			skf_check(c, .Rope, ci, skf_bytes_eq(out, exp[:]))
			skf_check(c, .Rope, ci, ref_st == st && skf_bytes_eq(ref, exp[:]))
			skf_mix(c, u64(len(out)) << 8 | u64(rst))
			delete(out)
			delete(ref)
		}
		kf.rope_destroy(&rope)
	}
}

// ---- fail-closed refusals ----

SKF_REFUSALS_EXPECTED :: u8(5)

@(private)
skf_refusals :: proc(c: ^Skf_Ctx) -> (n: u8) {
	u := kf.universe_init()
	defer kf.universe_destroy(&u)

	inverted := kf.pred_range('z', 'a')
	if !kf.pred_is_sat(inverted) && !kf.pred_matches(inverted, 'm') { n += 1 }

	if kf.expr_atom(&u, kf.pred_empty(), kf.Output_Fn{kind = .Echo}) == kf.EXPR_EMPTY { n += 1 }

	a := kf.expr_atom(&u, kf.pred_range('a', 'z'), kf.Output_Fn{kind = .Echo})
	root := kf.expr_concat(&u, a, a)

	// foreign rune, negative rune, and a truncated (non-final) input are all rejected on every path
	engines := skf_engines_init(&u, root)
	defer skf_engines_destroy(&engines)
	alien := [2]rune{'a', '!'}
	negative := [2]rune{'a', rune(-1)}
	short := [1]rune{'a'}
	bad := [3][]rune{alien[:], negative[:], short[:]}
	for input in bad {
		o1, ok1 := kf.lazy_transduce(&u, root, input)
		o2, ok2 := kf.lazy_sft_transduce(&u, &engines.lazy, input)
		o3, ok3 := kf.eager_transduce(&u, &engines.eager, input)
		if !ok1 && !ok2 && !ok3 && o1 == nil && o2 == nil && o3 == nil { n += 1 }
	}
	skf_check(c, .Refusal, 0, n == SKF_REFUSALS_EXPECTED)
	return n
}

// ---- probes for the defects found by a001 (minimal cases; a set bit means the defect is back) ----

Skf_Path_Probe :: struct {
	expected: [2]rune,
	n:        int,
	deriv_ok: bool, // lazy_transduce, short input (direct derivative path)
	sft_ok:   bool, // lazy_sft_transduce (memoised)
	eager_ok: bool, // eager_compile + eager_transduce
}

@(private)
skf_probe :: proc(u: ^kf.Universe, root: kf.Expr_Id, input: []rune, expected: []rune) -> (p: Skf_Path_Probe) {
	p.n = len(expected)
	for r, i in expected { p.expected[i] = r }
	engines := skf_engines_init(u, root)
	defer skf_engines_destroy(&engines)
	o1, ok1 := kf.lazy_transduce(u, root, input)
	o2, ok2 := kf.lazy_sft_transduce(u, &engines.lazy, input)
	o3, ok3 := kf.eager_transduce(u, &engines.eager, input)
	p.deriv_ok = ok1 && skf_runes_eq(o1, expected)
	p.sft_ok = ok2 && skf_runes_eq(o2, expected)
	p.eager_ok = ok3 && skf_runes_eq(o3, expected)
	delete(o1); delete(o2); delete(o3)
	return p
}

@(private)
skf_probe_ok :: proc "contextless" (p: Skf_Path_Probe) -> bool { return p.deriv_ok && p.sft_ok && p.eager_ok }

Skf_Defects :: struct {
	mask:                u32,
	count:               u8,
	atom_preds:          u32, // predicates collected from a 65-atom literal
	atom_distinct:       u32,
	eager_multirange:    Skf_Path_Probe,
	frozen_output:       Skf_Path_Probe,
	nested_compose:      Skf_Path_Probe,
}

// concat of n copies of atom 'a'
skf_build_literal :: proc(u: ^kf.Universe, n: int) -> kf.Expr_Id {
	e := kf.EXPR_EPS
	for _ in 0 ..< n {
		e = kf.expr_concat(u, kf.expr_atom(u, kf.pred_single('a'), kf.Output_Fn{kind = .Echo}), e)
	}
	return e
}

// Runs lazy_sft_init on an n-atom literal. a001 asserted here with n > 64.
skf_atom_limit_probe :: proc(n: int) -> bool {
	u := kf.universe_init()
	defer kf.universe_destroy(&u)
	root := skf_build_literal(&u, n)
	g := kf.lazy_sft_init(&u, root)
	defer kf.lazy_sft_destroy(&g)
	input := make([]rune, n)
	defer delete(input)
	for i in 0 ..< n { input[i] = 'a' }
	out, ok := kf.lazy_sft_transduce(&u, &g, input)
	defer delete(out)
	return ok && skf_runes_eq(out, input)
}

// n different one-rune atoms, each shifted by one: also more than 64 distinct predicates.
skf_distinct_probe :: proc(n: int) -> bool {
	u := kf.universe_init()
	defer kf.universe_destroy(&u)
	e := kf.EXPR_EPS
	input := make([]rune, n)
	want := make([]rune, n)
	defer { delete(input); delete(want) }
	for i := n - 1; i >= 0; i -= 1 {
		input[i] = rune(40 + i * 5)
		want[i] = input[i] + 1
		e = kf.expr_concat(&u, kf.expr_atom(&u, kf.pred_single(input[i]), kf.Output_Fn{kind = .Offset, delta = 1}), e)
	}
	engines := skf_engines_init(&u, e)
	defer skf_engines_destroy(&engines)
	o2, ok2 := kf.lazy_sft_transduce(&u, &engines.lazy, input)
	o3, ok3 := kf.eager_transduce(&u, &engines.eager, input)
	defer { delete(o2); delete(o3) }
	return ok2 && ok3 && skf_runes_eq(o2, want) && skf_runes_eq(o3, want)
}

@(private)
skf_run_defects :: proc() -> (d: Skf_Defects) {
	{
		u := kf.universe_init()
		defer kf.universe_destroy(&u)
		root := skf_build_literal(&u, 65)
		preds := make([dynamic]kf.Pred)
		kf.collect_input_preds(&u, root, &preds)
		d.atom_preds = u32(len(preds))
		distinct_n := 0
		for p, i in preds {
			seen := false
			for q in preds[:i] {
				if kf.pred_equals(p, q) { seen = true }
			}
			if !seen { distinct_n += 1 }
		}
		d.atom_distinct = u32(distinct_n)
		for &p in preds { kf.pred_destroy(&p) }
		delete(preds)
		if !skf_atom_limit_probe(65) || !skf_distinct_probe(300) { d.mask |= SKF_DEFECT_ATOM_LIMIT }
	}
	{
		// [b-b] Echo | [a-c] Echo; input "c" must give "c"
		u := kf.universe_init()
		defer kf.universe_destroy(&u)
		narrow := kf.expr_atom(&u, kf.pred_single('b'), kf.Output_Fn{kind = .Echo})
		wide := kf.expr_atom(&u, kf.pred_range('a', 'c'), kf.Output_Fn{kind = .Echo})
		root := kf.expr_union(&u, narrow, wide)
		input := [1]rune{'c'}
		d.eager_multirange = skf_probe(&u, root, input[:], input[:])
		if !skf_probe_ok(d.eager_multirange) { d.mask |= SKF_DEFECT_EAGER_MULTI }
	}
	{
		// eps/"x" then [a-b] Echo; input "b" must give "xb"
		u := kf.universe_init()
		defer kf.universe_destroy(&u)
		x := [1]rune{'x'}
		pre := kf.expr_eps(&u, kf.intern_const_out(&u, x[:]))
		root := kf.expr_concat(&u, pre, kf.expr_atom(&u, kf.pred_range('a', 'b'), kf.Output_Fn{kind = .Echo}))
		input := [1]rune{'b'}
		want := [2]rune{'x', 'b'}
		d.frozen_output = skf_probe(&u, root, input[:], want[:])
		if !skf_probe_ok(d.frozen_output) { d.mask |= SKF_DEFECT_FROZEN_OUTPUT }
	}
	{
		// (([a-b] Echo) o ([a-b] +2)) o (c->"x" | d->"z"); input "b" must give "z"
		u := kf.universe_init()
		defer kf.universe_destroy(&u)
		x := [1]rune{'x'}
		z := [1]rune{'z'}
		s1 := kf.expr_atom(&u, kf.pred_range('a', 'b'), kf.Output_Fn{kind = .Echo})
		s2 := kf.expr_atom(&u, kf.pred_range('a', 'b'), kf.Output_Fn{kind = .Offset, delta = 2})
		c1 := kf.expr_atom(&u, kf.pred_single('c'), kf.intern_const_out(&u, x[:]))
		c2 := kf.expr_atom(&u, kf.pred_single('d'), kf.intern_const_out(&u, z[:]))
		root := kf.expr_compose(&u, kf.expr_compose(&u, s1, s2), kf.expr_union(&u, c1, c2))
		input := [1]rune{'b'}
		d.nested_compose = skf_probe(&u, root, input[:], z[:])
		if !skf_probe_ok(d.nested_compose) { d.mask |= SKF_DEFECT_NESTED_COMPOSE }
	}
	m := d.mask
	for m != 0 {
		m &= m - 1
		d.count += 1
	}
	return d
}

// ---- tile ----

Skf_Outcome :: struct {
	mother:        Skf_Mother_64,
	receipt:       Skf_Receipt_64,
	state:         Skf_State_64,
	snap:          [8]u64,
	all_ok:        bool,
	checks_ok:     bool, // no mismatch, all refusals seen
	tally:         [Skf_Section]Skf_Tally,
	refusals:      u8,
	defects:       Skf_Defects,
}

skf_run_tile :: proc() -> (out: Skf_Outcome) {
	c := Skf_Ctx{digest = 0xcbf29ce484222325}

	skf_section_eba(&c)
	skf_section_dict(&c)
	skf_section_regex(&c)
	unwitnessed := skf_section_equiv(&c)
	skf_section_compose(&c)
	skf_section_lens(&c)
	skf_section_rope(&c)
	out.refusals = skf_refusals(&c)
	out.defects = skf_run_defects()
	out.tally = c.tally

	cases, mism, known: u32
	comps: u64
	for sec in Skf_Section {
		cases += c.tally[sec].cases
		mism += c.tally[sec].mismatches
		comps += c.tally[sec].comparisons
		known += c.tally[sec].known_defect
	}

	flags := u32(0)
	checks := u32(0)
	sections := [8]Skf_Section{.Eba, .Dict, .Regex, .Equiv, .Compose, .Lens, .Rope, .Refusal}
	for sec, i in sections {
		if c.tally[sec].mismatches == 0 && c.tally[sec].comparisons > 0 {
			flags |= u32(1) << uint(i)
			checks += 1
		}
	}
	out.checks_ok = mism == 0 && out.refusals == SKF_REFUSALS_EXPECTED
	out.all_ok = mism == 0 && out.refusals == SKF_REFUSALS_EXPECTED && checks == 8 && out.defects.count == 0

	belnap := SKF_BELNAP_FALSE
	if out.all_ok {
		belnap = SKF_BELNAP_TRUE
	} else if out.checks_ok {
		belnap = SKF_BELNAP_CONTESTED
	}

	out.mother = skf_make_mother(flags, u32(size_of(kf.Universe)), u32(size_of(kf.Rope_Node)))
	out.receipt = Skf_Receipt_64{
		magic_ver         = SKF_MAGIC,
		belnap            = belnap,
		all_ok            = 1 if out.all_ok else 0,
		refusals_verified = out.refusals,
		defects_recorded  = out.defects.count,
		cases_checked     = cases,
		mismatches        = mism,
		eba_cases         = c.tally[.Eba].cases,
		dict_cases        = c.tally[.Dict].cases,
		regex_cases       = c.tally[.Regex].cases,
		compose_cases     = c.tally[.Compose].cases,
		lens_cases        = c.tally[.Lens].cases,
		rope_cases        = c.tally[.Rope].cases,
		known_defect_mismatches = known,
		equiv_unwitnessed = unwitnessed,
		output_digest     = c.digest,
		comparisons       = u32(comps),
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = skf_crc32_bytes(raw_r[:60])

	out.state = Skf_State_64{
		step_clk       = comps,
		flags          = flags,
		all_ok         = 1 if out.all_ok else 0,
		reserved0      = u8(out.defects.mask),
		checks_passed  = checks,
		refusals_seen  = u32(out.refusals),
		last_digest_lo = c.digest,
		last_digest_hi = u64(out.receipt.checksum_crc32),
		rng_state      = SKF_SEED_ROOT,
	}
	out.snap = [8]u64{
		u64(cases),
		u64(mism) | u64(known) << 32,
		comps,
		c.digest,
		u64(out.refusals),
		u64(out.defects.mask),
		u64(out.defects.atom_preds),
		u64(out.receipt.checksum_crc32),
	}
	return out
}

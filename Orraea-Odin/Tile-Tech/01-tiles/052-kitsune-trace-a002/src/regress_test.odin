package kitsune_trace_a002

import "core:fmt"
import "core:testing"
import kitsune "kitsune_a002:."

// Tests for the Kitsune defects that reached this package through Lazy_sFT.

// ---- random pipelines with a table for each stage as the independent reference ----

@(private = "file") LETTERS :: 6 // 'a' ..= 'f'
@(private = "file") Stage_Map :: [LETTERS]struct { n: int, out: [3]rune }

// A total one-state stage: each letter range is copied, shifted, dropped or replaced, sometimes with a fixed letter first.
@(private = "file")
random_stage :: proc(u: ^kitsune.Universe, rng: ^TRng, m: ^Stage_Map) -> kitsune.Expr_Id {
	atoms: [LETTERS]kitsune.Expr_Id
	na, lo := 0, 0
	for lo < LETTERS {
		hi := lo + int(trng_next(rng) % u64(LETTERS - lo))
		kind := trng_next(rng) % 5
		delta := int(trng_next(rng) % u64(LETTERS - hi + lo)) - lo
		word := [2]rune{'a' + rune(trng_next(rng) % LETTERS), 'a' + rune(trng_next(rng) % LETTERS)}
		first := [1]rune{'a' + rune(trng_next(rng) % LETTERS)}
		prefixed := trng_next(rng) % 3 == 0
		f: kitsune.Output_Fn
		switch kind {
		case 0: f = {kind = .Drop}
		case 1: f = {kind = .Offset, delta = i32(delta)}
		case 2: f = kitsune.intern_const_out(u, word[:])
		case: f = {kind = .Echo}
		}
		for x in lo ..= hi {
			e := &m[x]
			e^ = {}
			if prefixed { e.out[0] = first[0]; e.n = 1 }
			switch kind {
			case 0:
			case 1: e.out[e.n] = 'a' + rune(x + delta); e.n += 1
			case 2: e.out[e.n] = word[0]; e.out[e.n + 1] = word[1]; e.n += 2
			case: e.out[e.n] = 'a' + rune(x); e.n += 1
			}
		}
		atoms[na] = kitsune.expr_atom(u, kitsune.pred_range('a' + rune(lo), 'a' + rune(hi)), f)
		if prefixed { atoms[na] = kitsune.expr_concat(u, kitsune.expr_eps(u, kitsune.intern_const_out(u, first[:])), atoms[na]) }
		na += 1
		lo = hi + 1
	}
	return kitsune.expr_star(u, kitsune.expr_union(u, ..atoms[:na]))
}

// One to four stages composed in a random order. The last one adds "fe" at the end of the text.
@(private = "file")
random_pipeline :: proc(u: ^kitsune.Universe, rng: ^TRng, maps: ^[4]Stage_Map) -> (root: kitsune.Expr_Id, n: int) {
	n = 1 + int(trng_next(rng) % 4)
	parts: [4]kitsune.Expr_Id
	for i in 0 ..< n { parts[i] = random_stage(u, rng, &maps[i]) }
	tail := [2]rune{'f', 'e'}
	parts[n - 1] = kitsune.expr_concat(u, parts[n - 1], kitsune.expr_eps(u, kitsune.intern_const_out(u, tail[:])))
	for left := n; left > 1; left -= 1 {
		at := int(trng_next(rng) % u64(left - 1))
		parts[at] = kitsune.expr_compose(u, parts[at], parts[at + 1])
		for i in at + 1 ..< left - 1 { parts[i] = parts[i + 1] }
	}
	return parts[0], n
}

@(private = "file")
apply_stages :: proc(maps: []Stage_Map, r: rune, out: ^[dynamic]rune) {
	if len(maps) == 0 { append(out, r); return }
	e := maps[0][int(r - 'a')]
	for i in 0 ..< e.n { apply_stages(maps[1:], e.out[i], out) }
}

@(private = "file")
shared_oracle :: proc(_: rawptr, _: rune) -> Footprint { return Footprint{writes = 1} }

// Every event uses the same resource, so the order is kept and the output can be compared letter by letter.
@(private = "file")
run_in_order :: proc(u: ^kitsune.Universe, root: kitsune.Expr_Id, input: []rune) -> (out: [dynamic]rune, ok: bool, mixed: bool) {
	lt: Lazy_Trace_sFT
	lt.u = u
	lt.dfa = kitsune.lazy_sft_init(u, root)
	lt.in_oracle = {fn = shared_oracle}
	lt.out_oracle = {fn = shared_oracle}
	defer lazy_trace_destroy(&lt)
	evs := make([]Trace_Event, len(input), context.temp_allocator)
	for r, i in input { evs[i] = {op = u16(r), payload = u64(i), footprint = {writes = 1}} }
	res, good, _ := lazy_trace_transduce(&lt, evs)
	defer trace_slice_destroy(res)
	out = make([dynamic]rune, context.temp_allocator)
	for e in res { append(&out, rune(e.op)) }
	for tr in lt.dfa.delta { mixed |= tr.out_kind == .Template }
	return out, good, mixed
}

@(test)
test_a002_known_defects :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	u := kitsune.universe_init()
	defer kitsune.universe_destroy(&u)
	echo := kitsune.Output_Fn{kind = .Echo}
	pre := kitsune.expr_concat(&u, kitsune.expr_eps(&u, kitsune.intern_const_out(&u, {'x'})), kitsune.expr_atom(&u, kitsune.pred_range('a', 'b'), echo))
	got, ok, _ := run_in_order(&u, pre, {'b'})
	testing.expectf(t, ok && fmt.tprint(got[:]) == fmt.tprint([]rune{'x', 'b'}), "got %v", got)

	e := kitsune.EXPR_EPS
	input: [200]rune
	for i := 199; i >= 0; i -= 1 {
		input[i] = rune(40 + i * 3)
		e = kitsune.expr_concat(&u, kitsune.expr_atom(&u, kitsune.pred_single(input[i]), echo), e)
	}
	got, ok, _ = run_in_order(&u, e, input[:])
	testing.expect(t, ok && len(got) == 200 && got[199] == input[199])
}

@(private = "file")
each_letter_own_resource :: proc(_: rawptr, r: rune) -> Footprint { return Footprint{writes = u64(1) << (u32(r) & 63)} }

// a -> x and b -> z through three stages. a and b are independent but their outputs are not, so the order
// shows. Kitsune used to treat a and b as one letter here, and the prover then never compared them.
@(test)
test_a002_prover_sees_through_nested_compose :: proc(t: ^testing.T) {
	u := kitsune.universe_init()
	defer kitsune.universe_destroy(&u)
	ab :: proc(u: ^kitsune.Universe, f: kitsune.Output_Fn) -> kitsune.Expr_Id { return kitsune.expr_star(u, kitsune.expr_atom(u, kitsune.pred_range('a', 'b'), f)) }
	last := kitsune.expr_star(&u, kitsune.expr_union(&u, kitsune.expr_atom(&u, kitsune.pred_single('c'), kitsune.intern_const_out(&u, {'x'})), kitsune.expr_atom(&u, kitsune.pred_single('d'), kitsune.intern_const_out(&u, {'z'}))))
	root := kitsune.expr_compose(&u, kitsune.expr_compose(&u, ab(&u, {kind = .Echo}), ab(&u, {kind = .Offset, delta = 2})), last)
	rep := verify_diamond_confluence(&u, root, {fn = each_letter_own_resource}, {fn = shared_oracle})
	testing.expect_value(t, rep.status, Confluence_Status.Output_Divergence)
	rep = verify_diamond_confluence(&u, root, {fn = each_letter_own_resource}, {fn = each_letter_own_resource})
	testing.expect_value(t, rep.status, Confluence_Status.Confluent)
}

@(test)
test_a002_random_pipelines :: proc(t: ^testing.T) {
	rng := TRng{s = 0xa002_0031_1234_5678}
	checked, mixed_cases := 0, 0
	for ci in 0 ..< 3000 {
		defer free_all(context.temp_allocator)
		u := kitsune.universe_init()
		defer kitsune.universe_destroy(&u)
		maps: [4]Stage_Map
		root, n := random_pipeline(&u, &rng, &maps)
		buf: [40]rune
		text := buf[:trng_next(&rng) % 41]
		want := make([dynamic]rune, context.temp_allocator)
		for &r in text { r = 'a' + rune(trng_next(&rng) % LETTERS); apply_stages(maps[:n], r, &want) }
		append(&want, 'f', 'e')
		got, ok, mixed := run_in_order(&u, root, text)
		good := ok && len(got) == len(want)
		for i := 0; good && i < len(want); i += 1 { good = got[i] == want[i] }
		testing.expectf(t, good, "case %d on %v: got %v %v, want %v", ci, text, got, ok, want)
		if t.error_count > 0 { return }
		checked += len(want)
		mixed_cases += 1 if mixed else 0
	}
	testing.expectf(t, checked > 100_000 && mixed_cases > 400, "weak test: outputs=%d mixed=%d", checked, mixed_cases)
}

// ---- the confluence checker ----

@(test)
test_a002_checker_compares_letters_inside_one_range :: proc(t: ^testing.T) {
	u := kitsune.universe_init()
	defer kitsune.universe_destroy(&u)
	root := kitsune.expr_star(&u, kitsune.expr_atom(&u, kitsune.pred_range('a', 'b'), {kind = .Echo}))
	rep := verify_diamond_confluence(&u, root, {fn = each_letter_own_resource}, {fn = shared_oracle})
	testing.expect_value(t, rep.status, Confluence_Status.Output_Divergence)
	testing.expect(t, rep.counterexample.witness_a != rep.counterexample.witness_b)
	rep = verify_diamond_confluence(&u, root, {fn = each_letter_own_resource}, {fn = each_letter_own_resource})
	testing.expect_value(t, rep.status, Confluence_Status.Confluent)

	// Only one pair far inside a large range is independent.
	odd_one :: proc(_: rawptr, r: rune) -> Footprint { return Footprint{writes = 2 if r == 0x4321 else 1} }
	wide := kitsune.expr_star(&u, kitsune.expr_atom(&u, kitsune.pred_range('a', 0xFFFF), {kind = .Echo}))
	rep = verify_diamond_confluence(&u, wide, {fn = odd_one}, {fn = shared_oracle})
	testing.expect_value(t, rep.status, Confluence_Status.Output_Divergence)
	testing.expect(t, rep.counterexample.witness_a == 0x4321 || rep.counterexample.witness_b == 0x4321)
	rep = verify_diamond_confluence(&u, wide, {fn = odd_one}, {fn = odd_one})
	testing.expect_value(t, rep.status, Confluence_Status.Confluent)

	// Too many different resources to compare: never called safe.
	own :: proc(_: rawptr, r: rune) -> Footprint { return footprint_make(0, 0, nil, {u64(r) + 64}) }
	rep = verify_diamond_confluence(&u, wide, {fn = own}, {fn = own}, 4096, 200_000)
	testing.expect_value(t, rep.status, Confluence_Status.Budget_Exceeded)
}

@(test)
test_a002_checker_compares_later_output :: proc(t: ^testing.T) {
	// a and b are independent of each other, but not of c
	c_uses_both :: proc(_: rawptr, r: rune) -> Footprint { return Footprint{writes = 1 if r == 'a' else 2 if r == 'b' else 3} }
	u := kitsune.universe_init()
	defer kitsune.universe_destroy(&u)
	atom :: proc(u: ^kitsune.Universe, r: rune, f: kitsune.Output_Fn) -> kitsune.Expr_Id { return kitsune.expr_atom(u, kitsune.pred_single(r), f) }
	order :: proc(u: ^kitsune.Universe, x, y: rune, last: kitsune.Expr_Id) -> kitsune.Expr_Id {
		return kitsune.expr_concat(u, atom(u, x, {kind = .Drop}), kitsune.expr_concat(u, atom(u, y, {kind = .Drop}), last))
	}
	// "abc" gives x and "bac" gives y, although both are accepted
	c1 := atom(&u, 'c', kitsune.intern_const_out(&u, {'x'}))
	c2 := atom(&u, 'c', kitsune.intern_const_out(&u, {'y'}))
	rep := verify_diamond_confluence(&u, kitsune.expr_union(&u, order(&u, 'a', 'b', c1), order(&u, 'b', 'a', c2)), {fn = c_uses_both}, {fn = c_uses_both})
	testing.expect_value(t, rep.status, Confluence_Status.State_Divergence)
	rep = verify_diamond_confluence(&u, kitsune.expr_union(&u, order(&u, 'a', 'b', c1), order(&u, 'b', 'a', c1)), {fn = c_uses_both}, {fn = c_uses_both})
	testing.expect_value(t, rep.status, Confluence_Status.Confluent)
}

@(private = "file")
Random_Footprints :: struct {
	reads, writes: [16]u8,
	ext:           bool,
}

@(private = "file")
table_oracle :: proc(data: rawptr, r: rune) -> Footprint {
	fp := (^Random_Footprints)(data)
	i := u32(r) % 16
	if !fp.ext { return Footprint{reads = u64(fp.reads[i]), writes = u64(fp.writes[i])} }
	rd, wr: [4]u64
	nr, nw := 0, 0
	for b in 0 ..< 4 {
		if fp.reads[i] >> uint(b) & 1 != 0 { rd[nr] = u64(100 + b); nr += 1 }
		if fp.writes[i] >> uint(b) & 1 != 0 { wr[nw] = u64(100 + b); nw += 1 }
	}
	return footprint_make(0, 0, rd[:nr], wr[:nw])
}

@(private = "file")
random_footprints :: proc(rng: ^TRng) -> (fp: Random_Footprints) {
	sparse := trng_next(rng) % 4 // how often a letter touches a resource
	for i in 0 ..< 16 {
		for b in 0 ..< uint(4) {
			if trng_next(rng) % (2 + sparse * 2) == 0 { fp.writes[i] |= 1 << b } else if trng_next(rng) % (2 + sparse) == 0 { fp.reads[i] |= 1 << b }
		}
	}
	fp.ext = trng_next(rng) % 4 == 0
	return fp
}

@(private = "file")
Run :: struct {
	ok:  bool,
	out: [dynamic]rune,
}

// Runs one text without tables.
@(private = "file")
run_plain :: proc(u: ^kitsune.Universe, root: kitsune.Expr_Id, text: []rune) -> (r: Run) {
	r.out = make([dynamic]rune, context.temp_allocator)
	cur := root
	for ch in text { cur, r.ok = kitsune.deriv_step(u, cur, ch, &r.out); if !r.ok { return } }
	r.ok = kitsune.expr_nullable(u, cur, &r.out)
	return
}

// Is there a text of 2..max_len letters where swapping two neighbours that do not conflict can be noticed?
@(private = "file")
brute_force_differs :: proc(u: ^kitsune.Universe, root: kitsune.Expr_Id, letters, max_len: int, in_o, out_o: Footprint_Oracle) -> bool {
	normal :: proc(r: Run, o: Footprint_Oracle) -> Foata_Normalizer {
		fn := fnf_init(false, 4)
		for ch in r.out {
			ev := Trace_Event{op = u16(ch), payload = u64(ch), footprint = eval_footprint_oracle(o, ch)}
			fnf_push(&fn, ev)
			footprint_destroy(&ev.footprint)
		}
		return fn
	}
	free := make([][16]bool, letters, context.temp_allocator)
	for a in 0 ..< letters {
		for b in 0 ..< letters {
			x, y := eval_footprint_oracle(in_o, 'a' + rune(a)), eval_footprint_oracle(in_o, 'a' + rune(b))
			free[a][b] = a != b && !footprints_conflict(x, y)
			footprint_destroy(&x); footprint_destroy(&y)
		}
	}
	total := letters
	for n in 2 ..= max_len {
		total *= letters
		for code in 0 ..< total {
			text: [8]rune
			v := code
			for i in 0 ..< n { text[i] = 'a' + rune(v % letters); v /= letters }
			first: Run
			have := false
			for i in 0 ..< n - 1 {
				a, b := int(text[i] - 'a'), int(text[i + 1] - 'a')
				if a > b || !free[a][b] { continue }
				if !have { first = run_plain(u, root, text[:n]); have = true }
				other := text
				other[i], other[i + 1] = text[i + 1], text[i]
				second := run_plain(u, root, other[:n])
				if first.ok != second.ok { return true }
				if !first.ok { continue }
				f1, f2 := normal(first, out_o), normal(second, out_o)
				same := fnf_equal(&f1, &f2)
				fnf_destroy(&f1); fnf_destroy(&f2)
				if !same { return true }
			}
		}
	}
	return false
}

// One-state programs: two letters decide everything, so both answers must agree exactly.
@(test)
test_a002_checker_exact_on_pipelines :: proc(t: ^testing.T) {
	rng := TRng{s = 0xa002_0041_1234_5678}
	yes, no := 0, 0
	for ci in 0 ..< 6000 {
		defer free_all(context.temp_allocator)
		u := kitsune.universe_init()
		defer kitsune.universe_destroy(&u)
		maps: [4]Stage_Map
		root, _ := random_pipeline(&u, &rng, &maps)
		fi, fo := random_footprints(&rng), random_footprints(&rng)
		if ci % 3 == 0 { fo = fi }
		in_o, out_o := Footprint_Oracle{table_oracle, &fi}, Footprint_Oracle{table_oracle, &fo}
		rep := verify_diamond_confluence(&u, root, in_o, out_o)
		differs := brute_force_differs(&u, root, LETTERS, 2, in_o, out_o)
		testing.expectf(t, (rep.status != .Confluent) == differs, "case %d: checker says %v, brute force differs=%v", ci, rep, differs)
		if t.error_count > 0 { return }
		if differs { no += 1 } else { yes += 1 }
	}
	testing.expectf(t, yes > 1000 && no > 1000, "weak test: confluent=%d not=%d", yes, no)
}

@(private = "file")
random_program :: proc(u: ^kitsune.Universe, rng: ^TRng, depth: int) -> kitsune.Expr_Id {
	pick := trng_next(rng) % 9
	if depth == 0 || pick < 2 {
		lo := rune('a') + rune(trng_next(rng) % 4)
		f: kitsune.Output_Fn
		switch trng_next(rng) % 6 {
		case 0: f = {kind = .Drop}
		case 1: f = {kind = .Offset, delta = i32(trng_next(rng) % 3)}
		case 2: f = kitsune.intern_const_out(u, {'a' + rune(trng_next(rng) % 4)})
		case: f = {kind = .Echo}
		}
		return kitsune.expr_atom(u, kitsune.pred_range(lo, min('d', lo + rune(trng_next(rng) % 4))), f)
	}
	x, y := random_program(u, rng, depth - 1), random_program(u, rng, depth - 1)
	switch pick {
	case 2, 3: return kitsune.expr_concat(u, x, y)
	case 4, 5: return kitsune.expr_union(u, x, y)
	case 6, 7: return kitsune.expr_star(u, x)
	}
	return kitsune.expr_compose(u, kitsune.expr_star(u, x), kitsune.expr_star(u, y))
}

// Programs with many states: "Confluent" must never be contradicted by any text of up to five letters.
@(test)
test_a002_checker_never_wrongly_safe :: proc(t: ^testing.T) {
	rng := TRng{s = 0xa002_0042_1234_5678}
	safe, confirmed, cautious, hard_unseen, skipped := 0, 0, 0, 0, 0
	for ci in 0 ..< 5000 {
		defer free_all(context.temp_allocator)
		u := kitsune.universe_init()
		defer kitsune.universe_destroy(&u)
		root := random_program(&u, &rng, 3)
		fi, fo := random_footprints(&rng), random_footprints(&rng)
		if ci % 2 == 0 { fo = fi }
		in_o, out_o := Footprint_Oracle{table_oracle, &fi}, Footprint_Oracle{table_oracle, &fo}
		rep := verify_diamond_confluence(&u, root, in_o, out_o, 200)
		if rep.status == .Budget_Exceeded { skipped += 1; continue }
		differs := brute_force_differs(&u, root, 4, 5 if rep.status == .Confluent || ci % 4 == 0 else 4, in_o, out_o)
		if rep.status == .Confluent {
			testing.expectf(t, !differs, "case %d: called safe, but brute force found a difference", ci)
			if t.error_count > 0 { return }
			safe += 1
		} else if differs || brute_force_differs(&u, root, 4, 7, in_o, out_o) {
			confirmed += 1
		} else if rep.status == .State_Divergence {
			cautious += 1
		} else {
			hard_unseen += 1
		}
	}
	fmt.eprintfln("confluence checker: safe=%d divergence confirmed=%d state-divergence not seen=%d other not seen=%d too many states=%d", safe, confirmed, cautious, hard_unseen, skipped)
	testing.expect(t, safe > 1000 && confirmed > 1000)
	testing.expect_value(t, hard_unseen, 0) // these two kinds of divergence are always real
}

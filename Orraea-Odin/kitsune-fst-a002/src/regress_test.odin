package kitsune_fst_a002

import "core:slice"
import "core:testing"

// Regression tests for the defects fixed in a002.

@(private = "file")
ECHO :: Output_Fn{kind = .Echo}

// Reference: one derivative per rune, with no tables.
@(private = "file")
ref_transduce :: proc(u: ^Universe, root: Expr_Id, input: []rune) -> ([]rune, bool) {
	out := make([dynamic]rune)
	cur, ok := root, true
	for r in input {
		cur, ok = deriv_step(u, cur, r, &out)
		if !ok { break }
	}
	if ok { ok = expr_nullable(u, cur, &out) }
	if !ok {
		delete(out)
		return nil, false
	}
	return out[:], true
}

@(private = "file")
expect_all :: proc(t: ^testing.T, u: ^Universe, root: Expr_Id, input, want: []rune, want_ok: bool, loc := #caller_location) {
	lazy := lazy_sft_init(u, root)
	defer lazy_sft_destroy(&lazy)
	eager := eager_compile(u, root)
	defer eager_sft_destroy(&eager)
	for path in 0 ..< 4 {
		got: []rune
		ok: bool
		switch path {
		case 0: got, ok = ref_transduce(u, root, input)
		case 1: got, ok = lazy_transduce(u, root, input)
		case 2: got, ok = lazy_sft_transduce(u, &lazy, input)
		case 3: got, ok = eager_transduce(u, &eager, input)
		}
		testing.expectf(t, ok == want_ok && slice.equal(got, want), "path %d on %v: got %v %v, want %v %v", path, input, got, ok, want, want_ok, loc = loc)
		delete(got)
	}
}

@(test)
test_a002_output_depends_on_input :: proc(t: ^testing.T) {
	u := universe_init()
	defer universe_destroy(&u)
	// [b] Echo | [a-c] Echo: the minterm {a, c} starts with a single rune
	split := expr_union(&u, expr_atom(&u, pred_single('b'), ECHO), expr_atom(&u, pred_range('a', 'c'), ECHO))
	for r in 'a' ..= 'c' { expect_all(t, &u, split, {r}, {r}, true) }
	expect_all(t, &u, split, {'d'}, nil, false)

	// eps/"x" then [a-b] Echo: a fixed rune followed by a copied one
	pre := expr_concat(&u, expr_eps(&u, intern_const_out(&u, {'x'})), expr_atom(&u, pred_range('a', 'b'), ECHO))
	expect_all(t, &u, pre, {'a'}, {'x', 'a'}, true)
	expect_all(t, &u, pre, {'b'}, {'x', 'b'}, true)
	many := expr_star(&u, pre)
	input, want: [40]rune
	for i in 0 ..< 20 { input[i] = 'a' + rune(i % 2); want[2 * i] = 'x'; want[2 * i + 1] = input[i] }
	expect_all(t, &u, many, input[:20], want[:], true)
}

@(test)
test_a002_nested_compose :: proc(t: ^testing.T) {
	u := universe_init()
	defer universe_destroy(&u)
	ab :: proc(u: ^Universe, f: Output_Fn) -> Expr_Id { return expr_atom(u, pred_range('a', 'b'), f) }
	last := expr_union(&u,
		expr_atom(&u, pred_single('c'), intern_const_out(&u, {'x'})),
		expr_atom(&u, pred_single('d'), intern_const_out(&u, {'z'})))
	shift := Output_Fn{kind = .Offset, delta = 2}
	for e in ([]Expr_Id{
		expr_compose(&u, expr_compose(&u, ab(&u, ECHO), ab(&u, shift)), last),
		expr_compose(&u, ab(&u, ECHO), expr_compose(&u, ab(&u, shift), last)),
	}) {
		expect_all(t, &u, e, {'a'}, {'x'}, true)
		expect_all(t, &u, e, {'b'}, {'z'}, true)
		expect_all(t, &u, e, {'c'}, nil, false)
	}
	// equivalence must look through the shift as well
	only_a := expr_compose(&u, ab(&u, shift), expr_atom(&u, pred_single('c'), ECHO))
	only_b := expr_compose(&u, ab(&u, shift), expr_atom(&u, pred_single('d'), ECHO))
	testing.expect(t, !expr_equiv(&u, only_a, only_b))
	testing.expect(t, !expr_equiv(&u, only_a, ab(&u, ECHO)))
	testing.expect(t, expr_equiv(&u, only_a, expr_atom(&u, pred_single('a'), ECHO)))
}

@(test)
test_a002_more_than_64_predicates :: proc(t: ^testing.T) {
	u := universe_init()
	defer universe_destroy(&u)
	same := EXPR_EPS
	for _ in 0 ..< 65 { same = expr_concat(&u, expr_atom(&u, pred_single('a'), ECHO), same) }
	as: [66]rune
	slice.fill(as[:], 'a')
	expect_all(t, &u, same, as[:65], as[:65], true)
	expect_all(t, &u, same, as[:64], nil, false)
	expect_all(t, &u, same, as[:], nil, false)

	// 300 different one-rune words, ASCII and not, each shifted by one
	items: [300]Expr_Id
	for &e, i in items { e = expr_atom(&u, pred_single(rune(40 + i * 7)), Output_Fn{kind = .Offset, delta = 1}) }
	words := expr_star(&u, expr_union(&u, ..items[:]))
	input, want: [300]rune
	for i in 0 ..< 300 { input[i] = rune(40 + ((i * 37) % 300) * 7); want[i] = input[i] + 1 }
	expect_all(t, &u, words, input[:], want[:], true)
	input[299] += 1
	expect_all(t, &u, words, input[:], nil, false)
	testing.expect(t, expr_equiv(&u, words, expr_star(&u, words)))
	testing.expect(t, !expr_equiv(&u, words, expr_star(&u, expr_union(&u, ..items[1:]))))

	// the wide partition agrees with direct membership
	preds: [100]Pred
	for &p, i in preds { p = pred_range(rune(i * 3), rune(i * 3 + 1 + (i * i) % 50)) }
	defer { for &p in preds { pred_destroy(&p) } }
	ms := pred_minterms(preds[:])
	defer minterms_destroy(ms)
	for r in rune(0) ..< 420 {
		hits := 0
		for m in ms {
			if !pred_matches(m.pred, r) { continue }
			hits += 1
			w, _ := pred_witness(m.pred)
			for p, i in preds {
				testing.expect(t, pred_matches(p, r) == pred_matches(p, w))
				if i < 64 { testing.expect(t, (m.mask >> uint(i)) & 1 == (1 if pred_matches(p, r) else 0)) }
			}
		}
		testing.expect_value(t, hits, 1)
	}
}

@(test)
test_a002_rejected_branch_leaves_no_output :: proc(t: ^testing.T) {
	u := universe_init()
	defer universe_destroy(&u)
	// On empty input the first branch writes "a", then fails because "b" is missing. Only "z" may come out.
	a := expr_atom(&u, pred_single('a'), ECHO)
	b := expr_atom(&u, pred_single('b'), ECHO)
	fails := expr_compose(&u, expr_eps(&u, intern_const_out(&u, {'a'})), expr_concat(&u, a, b))
	expect_all(t, &u, expr_union(&u, fails, expr_eps(&u, intern_const_out(&u, {'z'}))), {}, {'z'}, true)
}

@(private = "file")
random_expr :: proc(u: ^Universe, rng: ^Test_Rng, depth: int) -> Expr_Id {
	pick := trng_next(rng) % 10
	if depth == 0 || pick < 3 {
		lo := rune('a') + rune(trng_next(rng) % 6)
		p := pred_range(lo, lo + rune(trng_next(rng) % 3))
		if trng_next(rng) % 2 == 0 {
			extra := pred_single('a' + rune(trng_next(rng) % 8) if trng_next(rng) % 3 != 0 else 0xE9)
			joined := pred_or(p, extra)
			pred_destroy(&p)
			pred_destroy(&extra)
			p = joined
		}
		f: Output_Fn
		switch trng_next(rng) % 6 {
		case 0: f = {kind = .Drop}
		case 1: f = {kind = .Offset, delta = i32(trng_next(rng) % 5) - 2}
		case 2: f = intern_const_out(u, {'a' + rune(trng_next(rng) % 6), 'c'})
		case: f = ECHO
		}
		return expr_atom(u, p, f)
	}
	switch pick {
	case 3: return expr_eps(u, intern_const_out(u, {'a' + rune(trng_next(rng) % 6)}))
	case 4, 5: return expr_concat(u, random_expr(u, rng, depth - 1), random_expr(u, rng, depth - 1))
	case 6, 7: return expr_union(u, random_expr(u, rng, depth - 1), random_expr(u, rng, depth - 1))
	case 8: return expr_star(u, random_expr(u, rng, depth - 1))
	}
	return expr_compose(u, expr_star(u, random_expr(u, rng, depth - 1)), expr_star(u, random_expr(u, rng, depth - 1)))
}

@(test)
test_a002_random_expressions :: proc(t: ^testing.T) {
	rng := Test_Rng{s = 0xa002_0001_5eed_1234}
	accepted, templates := 0, 0
	for ci in 0 ..< 40_000 {
		u := universe_init()
		defer universe_destroy(&u)
		root := random_expr(&u, &rng, 2)
		for _ in 0 ..< trng_next(&rng) % 3 { root = expr_compose(&u, root, expr_star(&u, random_expr(&u, &rng, 1))) }
		lazy := lazy_sft_init(&u, root)
		defer lazy_sft_destroy(&lazy)
		eager := eager_compile(&u, root)
		defer eager_sft_destroy(&eager)
		for _ in 0 ..< 40 {
			buf: [6]rune
			n := int(trng_next(&rng) % 7)
			for &r in buf[:n] { r = 'a' + rune(trng_next(&rng) % 9) if trng_next(&rng) % 8 != 0 else 0xE9 }
			want, want_ok := ref_transduce(&u, root, buf[:n])
			l, l_ok := lazy_sft_transduce(&u, &lazy, buf[:n])
			e, e_ok := eager_transduce(&u, &eager, buf[:n])
			testing.expectf(t, l_ok == want_ok && slice.equal(l, want), "case %d lazy on %v: %v %v, want %v %v", ci, buf[:n], l, l_ok, want, want_ok)
			testing.expectf(t, e_ok == want_ok && slice.equal(e, want), "case %d eager on %v: %v %v, want %v %v", ci, buf[:n], e, e_ok, want, want_ok)
			accepted += 1 if want_ok else 0
			delete(want); delete(l); delete(e)
		}
		templates += 1 if len(lazy.tmpl_pool) > 0 else 0
		if t.error_count > 0 { return }
	}
	testing.expectf(t, accepted > 80_000 && templates > 100, "weak test: accepted=%d templates=%d", accepted, templates)
}

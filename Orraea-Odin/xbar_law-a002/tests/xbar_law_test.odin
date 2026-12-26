package xbar_law_test

import xl "../src"
import "../cold"
import "core:testing"

Rng :: struct {
	s: u64,
}
below :: proc(r: ^Rng, n: int) -> int {
	r.s += 0x9e3779b97f4a7c15
	return int((xl.mix64(r.s) >> 32) * u64(n) >> 32)
}
between :: proc(r: ^Rng, lo, hi: int) -> int {return lo + below(r, hi - lo + 1)}
any_law :: proc(r: ^Rng) -> (a: xl.Law_Atom) {
	a = {grammar = u8(below(r, 4)), var_idx = u8(below(r, 2)), mask = u8(below(r, 16)), lo = i8(between(r, -12, 12)), m = i8(between(r, -5, 5)), b = i8(between(r, -20, 20))}
	a.hi = i8(int(a.lo) + between(r, -1, 12))
	a.flag = u8(below(r, 3 if a.grammar == xl.GRAM_C3_BILINEAR else 2))
	return
}
c0 :: proc(lo, m, b: i8) -> xl.Law_Atom {return {grammar = xl.GRAM_C0_HALFSPACE, lo = lo, m = m, b = b}}

N :: 128
World :: struct {
	xs0, xs1: [N]i32,
	ctxs:     [N]u8,
	a, b:     [N / 2]int,
	pool:     xl.Shared_Pool,
	resid:    [N]i32,
}
SMALL :: xl.Interval_16{-8, 8}
F, G, H, P, B, S :: 0, 1, 2, 3, 4, 5
bank :: proc() -> [6]xl.Law_Atom {
	return {
		c0(-2, 2, 4), c0(4, 2, -8), {grammar = xl.GRAM_C1_INTERVAL, lo = 4, hi = 29, b = 17}, {grammar = xl.GRAM_C2_PARITY, mask = 13, flag = 1, b = 11},
		{grammar = xl.GRAM_C3_BILINEAR, lo = -8, m = 1, flag = 1}, c0(-9, 3, 2),
	}
}
make_world :: proc(t: ^testing.T, seed: u64) -> ^World {
	w := new(World)
	r := Rng{seed}
	for i in 0 ..< N {w.xs0[i], w.xs1[i], w.ctxs[i] = i32(between(&r, -8, 8)), i32(between(&r, -8, 8)), u8(below(&r, 16))}
	for i in 0 ..< N / 2 {w.a[i], w.b[i] = 2 * i, 2 * i + 1}
	laws := bank()
	bnds := [2]xl.Sub_Bnd_Atom{{grammar = xl.BND_B0_AXIS}, {grammar = xl.BND_B1_OBLIQUE, p0 = 1, p1 = 1}}
	testing.expect(t, xl.build_shared_pool(&w.pool, laws[:], bnds[:], w.xs0[:], w.xs1[:], w.ctxs[:], SMALL, SMALL))
	return w
}
target :: proc(w: ^World, wiring: xl.Wiring) -> (y: [N]i32) {
	for i in 0 ..< N {y[i] = i32(xl.eval_wiring(wiring, w.pool.laws[:6], w.pool.bnds[:2], i64(w.xs0[i]), i64(w.xs1[i]), w.ctxs[i]))}
	return
}
compile :: proc(w: ^World, y: [N]i32, budget: u8 = 6, tol: i64 = 0) -> xl.Composition {
	ys := y
	return xl.compile_from_pool(&w.pool, ys[:], w.a[:], w.b[:], budget, tol, w.resid[:])
}

// The range of a law is exactly what trying every input gives.
@(test)
ranges_are_tight :: proc(t: ^testing.T) {
	r := Rng{11}
	for _ in 0 ..< 3000 {
		a := any_law(&r)
		d0 := xl.Interval_16{i64(between(&r, -14, 6)), 0}
		d1 := xl.Interval_16{i64(between(&r, -14, 6)), 0}
		d0.hi, d1.hi = d0.lo + i64(below(&r, 9)), d1.lo + i64(below(&r, 9))
		lo, hi := max(i64), min(i64)
		for x0 in d0.lo ..= d0.hi {
			for x1 in d1.lo ..= d1.hi {
				for c in 0 ..< 16 {
					v := xl.eval_law(a, x0, x1, u8(c))
					lo, hi = min(lo, v), max(hi, v)
				}
			}
		}
		got := xl.law_output_interval(a, d0, d1)
		if !testing.expect(t, got == {lo, hi}) {break}
	}
	testing.expect(t, xl.law_output_interval(c0(0, 1, 1), {3, 2}, {}) == {})
}

// A pipeline let through never gives a value outside its stated range, whichever variable each stage reads.
@(test)
let_through_means_in_range :: proc(t: ^testing.T) {
	r := Rng{12}
	passed, dead, over := 0, 0, 0
	for _ in 0 ..< 4000 {
		laws := [3]xl.Law_Atom{any_law(&r), any_law(&r), any_law(&r)}
		for &a in laws {if below(&r, 3) == 0 {a.m = i8(between(&r, -127, 127))}}
		got := xl.drc_check_chain3(laws[:], 0, 1, 2, SMALL, SMALL)
		if got.status == .DRC_REFUSED_OVERFLOW {over += 1}
		for x0 in i64(-8) ..= 8 {
			for x1 := i64(-8); x1 <= 8; x1 += 4 {
				for c in u8(0) ..< 16 {
					v := [3]i64{xl.eval_law(laws[0], x0, x1, c), xl.eval_chain2(laws[0], laws[1], x0, x1, c), xl.eval_chain3(laws[0], laws[1], laws[2], x0, x1, c)}
					for s in 0 ..< got.stages {
						if !testing.expect(t, v[s] >= got.range[s].lo && v[s] <= got.range[s].hi) {return}
					}
				}
			}
		}
		if got.status == .DRC_OK {passed += 1}
		if got.status == .DRC_REFUSED_DEAD_WIRE {dead += 1}
	}
	testing.expectf(t, passed > 500 && dead > 100 && over > 50, "%d %d %d", passed, dead, over)
}

@(test)
static_refusals :: proc(t: ^testing.T) {
	laws := bank()
	testing.expect_value(t, xl.drc_check_chain2(laws[:], F, F, SMALL, SMALL).status, xl.Drc_Status.DRC_REFUSED_CYCLE)
	testing.expect_value(t, xl.drc_check_chain3(laws[:], F, G, F, SMALL, SMALL).status, xl.Drc_Status.DRC_REFUSED_CYCLE)
	testing.expect_value(t, xl.drc_check_chain3(laws[:], G, F, F, SMALL, SMALL).status, xl.Drc_Status.DRC_REFUSED_CYCLE)
	testing.expect_value(t, xl.drc_check_chain2(laws[:], F, G, {0, xl.SAFE_VAL_CEIL + 1}, SMALL).status, xl.Drc_Status.DRC_REFUSED_OVERFLOW)
	testing.expect_value(t, xl.drc_check_chain2(laws[:], F, G, {5, 4}, SMALL).status, xl.Drc_Status.DRC_REFUSED_OVERFLOW)
	// The ceiling itself is allowed, one more is not, on both sides.
	edge := [2]xl.Law_Atom{c0(0, 1, 0), c0(0, -1, 0)}
	for a in edge {
		one := [2]xl.Law_Atom{a, c0(-128, 1, 0)}
		testing.expect_value(t, xl.drc_check_chain2(one[:], 0, 1, {0, xl.SAFE_VAL_CEIL}, SMALL).status, xl.Drc_Status.DRC_OK)
		one[1].b = 1 if a.m > 0 else -1
		one[1].flag = 0 if a.m > 0 else 1
		one[1].lo = -128 if a.m > 0 else 127
		testing.expect_value(t, xl.drc_check_chain2(one[:], 0, 1, {0, xl.SAFE_VAL_CEIL}, SMALL).status, xl.Drc_Status.DRC_REFUSED_OVERFLOW)
	}
}

// A stage takes the wire in the variable it reads, and the product law takes it as x0.
@(test)
where_the_wire_goes :: proc(t: ^testing.T) {
	f, on_x1 := c0(-128, 1, 3), c0(-128, 10, 0)
	on_x1.var_idx = 1
	testing.expect_value(t, xl.eval_chain2(f, on_x1, 2, 7, 0), 50)
	testing.expect_value(t, xl.eval_chain2(f, {grammar = xl.GRAM_C3_BILINEAR, var_idx = 1, lo = -100, m = 2}, 2, 7, 0), 70)
	testing.expect_value(t, xl.eval_modulate(c0(3, 0, 1), f, 2, 0, 0), 0)
	testing.expect_value(t, xl.eval_modulate(c0(3, 0, 1), f, 3, 0, 0), 6)
}

@(test)
order_audits :: proc(t: ^testing.T) {
	w := make_world(t, 21)
	defer free(w)
	a, b, c := c0(-128, 1, 3), c0(-128, 1, 5), c0(-128, 1, -7)
	d, ok := xl.commutator_defect(a, b, w.xs0[:], w.xs1[:], w.ctxs[:])
	testing.expect(t, ok && d == 0)
	three := xl.perm3_commutator_audit(a, b, c, w.xs0[:], w.xs1[:], w.ctxs[:])
	testing.expect(t, three.ok && three.max_defect == 0 && three.tag == {1, 1, 1, 1, 1, 1})
	// By hand: G(F(1)) = 2(2+4)-8 = 4, F(G(1)) = F(0) = 4; G(F(4)) = 16, F(G(4)) = F(0) = 4.
	x, zero, ctx := [2]i32{1, 4}, [2]i32{}, [2]u8{}
	d, ok = xl.commutator_defect(c0(-2, 2, 4), c0(4, 2, -8), x[:], zero[:], ctx[:])
	testing.expect(t, ok && d == 12)
	// An order that leaves the safe range is unknown, not false.
	big := [1]i32{1 << 19}
	loud := xl.perm3_commutator_audit(c0(0, 1, 0), c0(0, 2, 0), c0(0, 127, 0), big[:], zero[:1], ctx[:1])
	testing.expect(t, !loud.ok && loud.tag[0] == xl.BELNAP_UNKNOWN)
	_, ok = xl.commutator_defect(c0(0, 2, 0), c0(0, 2, 0), big[:], zero[:1], ctx[:1])
	testing.expect(t, !ok)
}

@(test)
interference :: proc(t: ^testing.T) {
	f, g := [4]i32{4, 4, 0, 5}, [4]i32{-4, 4, 9, 0}
	r := xl.additive_interference_audit(f[:], g[:]) // overlap: 8 against 0, 8 against 8
	testing.expect(t, r.overlap == 2 && r.abs_sum == 16 && r.net_sum == 8 && !r.downgrade_to_switch) // exactly twice is allowed
	g[1] = 3
	r = xl.additive_interference_audit(f[:], g[:])
	testing.expect(t, r.abs_sum == 15 && r.net_sum == 7 && r.downgrade_to_switch)
	none := [4]i32{}
	testing.expect(t, !xl.additive_interference_audit(f[:], none[:]).downgrade_to_switch)
}

// No observed violation is ever inside, and no longer band exists.
@(test)
bands_and_circles :: proc(t: ^testing.T) {
	r := Rng{31}
	circles := 0
	for _ in 0 ..< 300 {
		dear, cheap, x0, x1: [64]i32
		odds := between(&r, 2, 30)
		for i in 0 ..< 64 {
			x0[i], x1[i] = i32(between(&r, -8, 8)), i32(between(&r, -8, 8))
			dear[i] = i32(below(&r, 3)) // within a tolerance of 2
			if below(&r, odds) == 0 {dear[i] = 3}
		}
		band := xl.certify_localized_substitution(dear[:], cheap[:], x0[:], x1[:], 0, 2)
		longest := 0
		for lo in i32(-8) ..= 8 {
			for hi in lo ..= 8 {
				count := 0
				for x, i in x0 {
					if x < lo || x > hi {continue}
					if dear[i] > 2 {count = -1000}
					count += 1
				}
				longest = max(longest, count)
			}
		}
		if !testing.expect(t, band.covered == longest && band.ok == (longest > 0)) {return}
		region := xl.certify_localized_sub_2d(dear[:], cheap[:], x0[:], x1[:], 2)
		inside := 0
		for x, i in x0 {
			if !region.ok || !xl.eval_bnd(region.bnd, i64(x), i64(x1[i])) {continue}
			inside += 1
			if !testing.expect(t, dear[i] <= 2) {return}
		}
		testing.expect(t, inside == region.covered && region.covered >= band.covered)
		circles += int(region.bnd.grammar == xl.BND_B5_OUT_CIRC)
	}
	testing.expect(t, circles > 20)
	// Too wide for the packed form: cut short, still counted right.
	dear, cheap := [3]i32{}, [3]i32{}
	x := [3]i32{0, 10, 40000}
	wide := xl.certify_localized_substitution(dear[:], cheap[:], x[:], cheap[:], 0, 0)
	testing.expect(t, wide.ok && wide.covered == 2 && wide.bnd.p1 == max(i16))
	dear = 1
	testing.expect(t, !xl.certify_localized_sub_2d(dear[:], cheap[:], x[:], cheap[:], 0).ok)
}

@(test)
regions_are_checked_again :: proc(t: ^testing.T) {
	dear, cheap := [4]i32{0, 0, 0, 7}, [4]i32{}
	x0, x1 := [4]i32{0, 1, 2, 3}, [4]i32{}
	n, ok := xl.recheck({grammar = xl.BND_B5_OUT_CIRC, theta = 4}, dear[:], cheap[:], x0[:], x1[:], 0)
	testing.expect(t, ok && n == 3)
	_, ok = xl.recheck({grammar = xl.BND_B5_OUT_CIRC, theta = 9}, dear[:], cheap[:], x0[:], x1[:], 0)
	testing.expect(t, !ok)
	_, ok = xl.recheck({grammar = xl.BND_B2_OUT_BAND, p1 = 5, theta = 90}, dear[:], cheap[:], x0[:], x1[:], 0)
	testing.expect(t, !ok) // nothing inside
	// Far apart along x1 only: a band of x1 holds three, a band of x0 none, every circle fewer than three.
	dear = {0, 0, 0, 7}
	x0, x1 = {0, 0, 0, 0}, {20, 40, 60, 10}
	s := xl.certify_localized_sub_2d(dear[:], cheap[:], x0[:], x1[:], 0)
	testing.expect(t, s.ok && s.covered == 3 && s.bnd == {xl.BND_B2_OUT_BAND, 1, 50, 11})
}

// What the certificate does not say: a violation nobody observed can sit inside.
@(test)
unobserved_inputs_are_not_covered :: proc(t: ^testing.T) {
	dear, cheap := [2]i32{}, [2]i32{} // they differ at x0 = 0, which is not among the observations
	x0, x1 := [2]i32{-3, 3}, [2]i32{}
	s := xl.certify_localized_substitution(dear[:], cheap[:], x0[:], x1[:], 0, 0)
	testing.expect(t, s.ok && s.covered == 2 && xl.eval_bnd(s.bnd, 0, 0))
}

@(test)
holdout_gate :: proc(t: ^testing.T) {
	y, p: [40]i32
	idx: [40]int
	for i in 0 ..< 40 {idx[i] = i}
	set :: proc(y, p: ^[40]i32, right, wrong: int, size: i32) {
		y^, p^ = {}, {}
		for i in 0 ..< right + wrong {p[i], y[i] = 10, size if i < right else -1}
	}
	pass :: proc(y, p: ^[40]i32, idx: []int) -> bool {
		ok, _ := xl.holdout_verify_preds(p[:], y[:], idx)
		return ok
	}
	set(&y, &p, 10, 0, 10)
	testing.expect(t, pass(&y, &p, idx[:])) // ten, all exact
	set(&y, &p, 9, 0, 10)
	testing.expect(t, !pass(&y, &p, idx[:]))
	set(&y, &p, 10, 0, 11)
	testing.expect(t, pass(&y, &p, idx[:])) // the same ten points gained in full, though y is not matched exactly
	set(&y, &p, 10, 0, 9)
	testing.expect(t, !pass(&y, &p, idx[:])) // too few for signs, not exact
	set(&y, &p, 16, 0, 9)
	testing.expect(t, pass(&y, &p, idx[:])) // sixteen the same way: four sigma
	set(&y, &p, 28, 4, 10)
	testing.expect(t, pass(&y, &p, idx[:])) // 24 squared against 16 times 32
	set(&y, &p, 27, 5, 10)
	testing.expect(t, !pass(&y, &p, idx[:]))
	set(&y, &p, 40, 0, 6)
	testing.expect(t, !pass(&y, &p, idx[:])) // right signs, but only a fifth of what is predicted is there
	y = {}
	testing.expect(t, !pass(&y, &p, idx[:]))
}

@(test)
upgrade_gate :: proc(t: ^testing.T) {
	y, old, new_: [40]i32
	idx: [40]int
	for i in 0 ..< 40 {idx[i] = i}
	for i in 0 ..< 6 {y[i], new_[i] = 5, 5}
	testing.expect(t, xl.holdout_diff_upgrade_ok(new_[:], old[:], y[:], idx[:]))
	new_[5] = 0
	testing.expect(t, !xl.holdout_diff_upgrade_ok(new_[:], old[:], y[:], idx[:])) // five differences are too few
	for i in 0 ..< 28 {y[i], new_[i] = 5, 5}
	for i in 28 ..< 33 {new_[i] = 5}
	testing.expect(t, xl.holdout_diff_upgrade_ok(new_[:], old[:], y[:], idx[:])) // 28 to 5: 23 squared is 529, 16 times 33 is 528
	new_[33] = 5
	testing.expect(t, !xl.holdout_diff_upgrade_ok(new_[:], old[:], y[:], idx[:])) // 28 to 6
	new_[32], new_[33] = 0, 0
	new_[28] = 50 // one loss as large as a third of the gain
	testing.expect(t, !xl.holdout_diff_upgrade_ok(new_[:], old[:], y[:], idx[:]))
	testing.expect(t, !xl.holdout_diff_upgrade_ok(old[:], old[:], y[:], idx[:]))
}

WANTS := [?]xl.Wiring{{.COMP_SINGLE, F, -1, -1}, {.COMP_ADD, F, P, -1}, {.COMP_CHAIN2, F, G, -1}, {.COMP_MODULATE, P, B, -1}, {.COMP_SWITCH, P, S, 0}, {.COMP_CHAIN3, F, G, H}}

// Ten places in half A and ten in half B, the cheaper one wrong by 2 everywhere: 40 is left, and six average places are 12.
@(test)
worth_gate :: proc(t: ^testing.T) {
	y, old, new_: [20]i32
	a, b: [10]int
	for i in 0 ..< 10 {a[i], b[i] = i, 10 + i}
	for &v in y {v = 2}
	for i in 0 ..< 6 {new_[i] = 2}
	testing.expect(t, xl.worth_the_price(new_[:], old[:], y[:], a[:], b[:])) // half B sees no difference
	new_[5] = 1
	testing.expect(t, !xl.worth_the_price(new_[:], old[:], y[:], a[:], b[:])) // 11 of the 12
	new_[5], new_[6], new_[10] = 2, 2, -1
	testing.expect(t, !xl.worth_the_price(new_[:], old[:], y[:], a[:], b[:])) // 13 saved, but half B speaks against it
	new_[11] = 1
	testing.expect(t, xl.worth_the_price(new_[:], old[:], y[:], a[:], b[:])) // and now half B is even
	testing.expect(t, !xl.worth_the_price(old[:], old[:], y[:], a[:], b[:]))
	testing.expect(t, !xl.worth_the_price(old[:], y[:], y[:], a[:], b[:]))
	testing.expect(t, !xl.worth_the_price(y[:], y[:], y[:], a[:], b[:])) // nothing left, nothing to save
}

// Without noise nothing is left over when the truth is on offer and speaks on ten observations of half B: it saves
// everything, so it passes both ways of being let in.
@(test)
exact_without_noise :: proc(t: ^testing.T) {
	few := 0
	for seed in u64(100) ..< 200 {
		w := make_world(t, seed)
		defer free(w)
		for want in WANTS {
			y := target(w, want)
			speaks := 0
			for i in w.b {speaks += int(y[i] != 0)}
			if speaks < 10 {
				few += 1
				continue
			}
			testing.expect_value(t, compile(w, y).resid_l1, 0)
		}
	}
	testing.expect(t, few < 60)
}

// Eight wild values in half A leave so much under any composition that the second law cannot save its worth. Counting
// wins over half B lets it in all the same.
@(test)
wins_count_under_wild_values :: proc(t: ^testing.T) {
	w := make_world(t, 45)
	defer free(w)
	want := xl.Wiring{.COMP_ADD, P, S, -1}
	y := target(w, want)
	for i in w.a[:8] {y[i] += 3000}
	c := compile(w, y)
	testing.expect_value(t, c.wiring, want)
	single := w.pool.base[S]
	sum: [N]i32
	for i in 0 ..< N {sum[i] = single[i] + w.pool.base[P][i]}
	testing.expect(t, !xl.worth_the_price(sum[:], single[:N], y[:], w.a[:], w.b[:]))
}

// Half B explained in full is not enough to stop while half A is not.
@(test)
both_halves_stop_the_search :: proc(t: ^testing.T) {
	w := make_world(t, 44)
	defer free(w)
	for i in w.b {w.xs0[i] = abs(w.xs0[i])}
	laws := [2]xl.Law_Atom{c0(0, 3, 2), {grammar = xl.GRAM_C1_INTERVAL, lo = -8, hi = 0, b = 17}} // the second speaks in half A only
	testing.expect(t, xl.build_shared_pool(&w.pool, laws[:], nil, w.xs0[:], w.xs1[:], w.ctxs[:], SMALL, SMALL))
	y: [N]i32
	for i in 0 ..< N {y[i] = w.pool.base[0][i] + w.pool.base[1][i]}
	c := compile(w, y)
	testing.expect(t, c.kind == .COMP_ADD && c.resid_l1 == 0)
	half := i64(0)
	for i in w.a {half += xl.abs64(i64(w.pool.base[1][i]))}
	testing.expect_value(t, compile(w, y, 6, half).kind, xl.Comp_Kind.COMP_SINGLE)
	testing.expect_value(t, compile(w, y, 6, half - 1).kind, xl.Comp_Kind.COMP_ADD)
}

@(test)
exact_targets_and_prices :: proc(t: ^testing.T) {
	w := make_world(t, 40)
	defer free(w)
	for want in WANTS {
		y := target(w, want)
		c := compile(w, y)
		testing.expect_value(t, c.wiring, want)
		testing.expect(t, c.resid_l1 == 0 && c.drift == 0 && c.status == .OK_EXACT && c.cost == xl.COST_OF[want.kind])
		cheaper := compile(w, y, c.cost - 1)
		testing.expect(t, cheaper.cost < c.cost && cheaper.resid_l1 > 0)
		// Any tolerance wide enough for everything takes the cheapest thing that is let in at all.
		loose := compile(w, y, 6, max(i64))
		testing.expect(t, loose.cost <= c.cost)
	}
	loose := compile(w, target(w, {.COMP_ADD, S, P, -1}), 6, 100_000)
	testing.expect(t, loose.kind == .COMP_SINGLE && loose.resid_l1 > 0 && loose.status == .OK_WITH_RESIDUAL)
	testing.expect_value(t, compile(w, target(w, {.COMP_ADD, S, P, -1})).kind, xl.Comp_Kind.COMP_ADD)
	silent := compile(w, {})
	testing.expect(t, silent.kind == .COMP_ABSTAIN && silent.resid_l1 == 0)
}

// One observation of half B changed: half A alone still chooses.
@(test)
half_b_only_judges :: proc(t: ^testing.T) {
	w := make_world(t, 42)
	defer free(w)
	y := target(w, {.COMP_SINGLE, S, -1, -1})
	other := target(w, {.COMP_SINGLE, F, -1, -1})
	for i in w.b {y[i] = other[i]} // B follows another law than A
	c := compile(w, y, 1)
	testing.expect(t, c.wiring.f != F) // never F, which only B speaks for
}

// Two laws alike on half A: half B parts them, whichever comes first.
@(test)
half_b_parts_equals :: proc(t: ^testing.T) {
	w := make_world(t, 48)
	defer free(w)
	for i in w.a {w.xs0[i] = abs(w.xs0[i])}
	laws := [2]xl.Law_Atom{c0(-9, 3, 2), c0(0, 3, 2)} // they differ below 0, which only half B has
	for _, k in laws {
		testing.expect(t, xl.build_shared_pool(&w.pool, laws[:], nil, w.xs0[:], w.xs1[:], w.ctxs[:], SMALL, SMALL))
		y := w.pool.base[k]
		c := xl.compile_from_pool(&w.pool, y[:N], w.a[:], w.b[:], 1, 0, w.resid[:])
		testing.expect(t, int(c.f) == k && c.resid_l1 == 0)
	}
}

@(test)
conservation_is_checked :: proc(t: ^testing.T) {
	w := make_world(t, 43)
	defer free(w)
	y := target(w, {.COMP_SINGLE, S, -1, -1})
	w.pool.base[S][3] += 1 // a damaged shared table no longer agrees with the law itself
	y[3] += 1
	c := compile(w, y)
	testing.expect(t, c.status == .REFUSED_CONSERVATION && c.kind == .COMP_ABSTAIN && c.drift == 1 && w.resid == y)
	w.pool.base[S][3] -= 1
	c = compile(w, y)
	for i in 0 ..< N {testing.expect(t, xl.eval_wiring(c.wiring, w.pool.laws[:6], w.pool.bnds[:2], i64(w.xs0[i]), i64(w.xs1[i]), w.ctxs[i]) + i64(w.resid[i]) == i64(y[i]))}
	y[5] = 1 << 20 + 1
	testing.expect_value(t, compile(w, y).status, xl.Status.REFUSED_DRC)
	testing.expect_value(t, xl.compile_from_pool(&w.pool, y[:9], w.a[:], w.b[:], 6, 0, w.resid[:]).status, xl.Status.REFUSED_CONSERVATION)
}

@(test)
pool_refusals :: proc(t: ^testing.T) {
	w := make_world(t, 44)
	defer free(w)
	laws := bank()
	build :: proc(w: ^World, laws: []xl.Law_Atom, dom: xl.Interval_16, n := N) -> bool {
		return xl.build_shared_pool(&w.pool, laws, nil, w.xs0[:n], w.xs1[:], w.ctxs[:], dom, dom)
	}
	testing.expect(t, build(w, laws[:], {-9, 8}))
	testing.expect(t, !build(w, laws[:], {-7, 8}) && !build(w, laws[:], {-8, 7})) // observations outside the stated range
	for axis in 0 ..< 4 { 	// one end of one variable at a time
		d0, d1 := SMALL, SMALL
		if axis == 0 {d0.lo = -7} else if axis == 1 {d0.hi = 7} else if axis == 2 {d1.lo = -7} else {d1.hi = 7}
		testing.expect(t, !xl.build_shared_pool(&w.pool, laws[:], nil, w.xs0[:], w.xs1[:], w.ctxs[:], d0, d1))
	}
	testing.expect(t, w.pool.n == 0) // a refused pool compiles nothing
	testing.expect(t, !build(w, laws[:0], SMALL) && !build(w, laws[:], SMALL, 5) && !build(w, laws[:], {-(1 << 20) - 1, 8}))
	testing.expect(t, !build(w, laws[:], {-8, 1 << 20})) // a law could leave the safe range
}

// Refused chains are never offered, even when they would fit exactly.
@(test)
refused_wirings_are_not_offered :: proc(t: ^testing.T) {
	w := make_world(t, 45)
	defer free(w)
	y := target(w, {.COMP_CHAIN2, F, G, -1})
	w.pool.drc2[F][G].status = .DRC_REFUSED_OVERFLOW
	testing.expect(t, compile(w, y).wiring != {.COMP_CHAIN2, F, G, -1})
	y = target(w, {.COMP_ADD, F, P, -1})
	w.pool.downgrade[F][P] = true
	testing.expect(t, compile(w, y).wiring != {.COMP_ADD, F, P, -1})
}

@(test)
shapes :: proc(t: ^testing.T) {
	w := make_world(t, 46)
	defer free(w)
	see :: proc(w: ^World, e: [N]i32) -> bool {
		es := e
		return xl.residual_has_shape_a004(es[:], w.xs0[:], w.xs1[:], w.ctxs[:])
	}
	testing.expect(t, see(w, target(w, {.COMP_SINGLE, S, -1, -1})))
	testing.expect(t, !see(w, {}))
	four: [N]i32
	for c, i in w.ctxs {if c & 3 == 1 {four[i] = 25}}
	testing.expect(t, !see(w, four)) // four contexts are too few, though a constant takes all of it out
	all: [N]i32
	for c, i in w.ctxs {all[i] = 9 if c & 1 == 0 else -9}
	testing.expect(t, see(w, all))
	along: [N]i32
	for x, i in w.xs1 {along[i] = 7 * x}
	testing.expect(t, see(w, along))
	one: [N]i32
	one[7] = 1000
	testing.expect(t, !see(w, one))
}

@(test)
receipts_and_file :: proc(t: ^testing.T) {
	w := make_world(t, 47)
	defer free(w)
	l := xl.Ledger{root = xl.CHAIN_SEED}
	recs: [3]xl.Xbar_Law_Receipt_64
	recs[0] = xl.composition_receipt(&l, &w.pool, compile(w, target(w, {.COMP_SWITCH, P, S, 1})))
	recs[1] = xl.drc_receipt(&l, xl.drc_check_chain2(w.pool.laws[:6], F, F, SMALL, SMALL), .COMP_CHAIN2)
	recs[2] = xl.pool_receipt(&l, &w.pool, 8)
	testing.expect(t, recs[0].comp_kind_u8 == .COMP_SWITCH && transmute(xl.Sub_Bnd_Atom)recs[0].aux_u64 == w.pool.bnds[1])
	testing.expect(t, recs[1].status == .REFUSED_DRC && recs[1].drc_status_u8 == .DRC_REFUSED_CYCLE)
	file: [cold.HEAD + 3 * cold.RECORD + cold.DIGEST]u8
	size := cold.encode(recs[:], file[:])
	back: [3]xl.Xbar_Law_Receipt_64
	n, fault := cold.decode(file[:size], back[:])
	testing.expect(t, size == len(file) && n == 3 && fault == .NONE && back == recs)
	// Every byte of every record is held by the chain, also when the digest is made again.
	body := size - cold.DIGEST
	for i in 0 ..< body {
		file[i] ~= 0x40
		cold.digest_of(file[:body], file[body:])
		_, fault = cold.decode(file[:], back[:])
		testing.expect(t, fault != .NONE)
		file[i] ~= 0x40
	}
	cold.digest_of(file[:body], file[body:])
	for i in body ..< size { 	// the digest alone is damaged
		file[i] ~= 1
		_, fault = cold.decode(file[:], back[:])
		testing.expect_value(t, fault, cold.Fault.DIGEST)
		file[i] ~= 1
	}
	testing.expect(t, cold.encode(recs[:0], file[:]) == 0 && cold.encode(recs[:], file[:20]) == 0)
}

@(test)
full_size_and_empty :: proc(t: ^testing.T) {
	Big :: struct {
		x0, x1, y, resid: [xl.MAX_N]i32,
		c:                [xl.MAX_N]u8,
		a, b:             [xl.MAX_N / 2]int,
		pool:             xl.Shared_Pool,
	}
	q := new(Big)
	defer free(q)
	r := Rng{51}
	laws: [xl.MAX_LAWS]xl.Law_Atom
	for i in 0 ..< xl.MAX_LAWS {laws[i] = c0(i8(i) - 4, i8(i) + 1, i8(3 * i))}
	for i in 0 ..< xl.MAX_N {q.x0[i], q.x1[i], q.c[i] = i32(between(&r, -8, 8)), i32(between(&r, -8, 8)), u8(below(&r, 16))}
	for i in 0 ..< xl.MAX_N / 2 {q.a[i], q.b[i] = 2 * i, 2 * i + 1}
	testing.expect(t, xl.build_shared_pool(&q.pool, laws[:], nil, q.x0[:], q.x1[:], q.c[:], SMALL, SMALL))
	for i in 0 ..< xl.MAX_N {q.y[i] = i32(xl.eval_chain3(laws[7], laws[2], laws[5], i64(q.x0[i]), i64(q.x1[i]), q.c[i]))}
	c := xl.compile_from_pool(&q.pool, q.y[:], q.a[:], q.b[:], 6, 0, q.resid[:])
	testing.expect(t, c.resid_l1 == 0 && c.kind != .COMP_ABSTAIN)
	testing.expect(t, !xl.build_shared_pool(&q.pool, laws[:], nil, nil, nil, nil, SMALL, SMALL))
	testing.expect(t, !xl.certify_localized_sub_2d(nil, nil, nil, nil, 0).ok)
	testing.expect(t, !xl.residual_has_shape_a004(nil, nil, nil, nil))
	testing.expect_value(t, xl.compile_from_pool(&q.pool, q.y[:], q.a[:], q.b[:], 6, 0, q.resid[:]).status, xl.Status.REFUSED_CONSERVATION)
}

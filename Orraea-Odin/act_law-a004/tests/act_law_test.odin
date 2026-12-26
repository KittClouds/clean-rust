package act_law_test

import al "../src"
import "../cold"
import "core:testing"

brute_l1 :: proc(x, y: []i32, m, b: i32) -> (s: i64) {
	for v, i in x {s += i64(al.abs32(y[i] - m * v - b))}
	return
}

@(test)
median_is_the_upper_middle :: proc(t: ^testing.T) {
	a := [?]i32{5, -3, 9, 1}
	testing.expect_value(t, al.median_int_sorted(a[:]), 5)
	b := [?]i32{2, 8, -1}
	testing.expect_value(t, al.median_int_sorted(b[:]), 2)
}

@(test)
slope_fit_is_the_smallest_l1 :: proc(t: ^testing.T) {
	r := al.Rng{4}
	x, y: [48]i32
	for _ in 0 ..< 200 {
		for i in 0 ..< 48 {x[i], y[i] = al.between(&r, -16, 15), al.between(&r, -300, 300)}
		m := al.fit_l1_slope_zero_div(x[:], y[:])
		for n in i32(-32) ..= 32 {testing.expect(t, al.l1_slope(x[:], y[:], m) <= al.l1_slope(x[:], y[:], n))}
	}
}

// The affine fit is exact over integer slopes in [-32, 32] and integer biases, on noisy lines with outliers.
@(test)
affine_fit_is_the_smallest_l1 :: proc(t: ^testing.T) {
	r := al.Rng{9}
	x, y, xc, rr: [64]i32
	for _ in 0 ..< 600 {
		m, b := al.between(&r, -12, 12), al.between(&r, -30, 30)
		lo := al.between(&r, -16, 0)
		n := int(al.between(&r, 8, 64))
		for i in 0 ..< n {
			x[i] = al.between(&r, lo, lo + 15)
			y[i] = m * x[i] + b + al.between(&r, -6, 6)
			if al.below(&r, 8) == 0 {y[i] += al.between(&r, -60, 60)}
		}
		fm, fb := al.fit_l1_affine_zero_div(x[:n], y[:n], xc[:n], rr[:n])
		got := brute_l1(x[:n], y[:n], fm, fb)
		for cm in i32(-32) ..= 32 {
			for i in 0 ..< n {rr[i] = y[i] - cm * x[i]}
			med := al.median_int_sorted(rr[:n])
			testing.expect(t, got <= brute_l1(x[:n], y[:n], cm, med))
		}
	}
}

@(test)
bilinear_fit_recovers_scale_and_shift :: proc(t: ^testing.T) {
	r := al.Rng{5}
	p, y: [128]i32
	for sh in u32(0) ..< 4 {
		for m in i32(-16) ..= 16 {
			for i in 0 ..< 128 {
				p[i] = al.between(&r, -16, 15) * al.between(&r, -16, 15)
				y[i] = (m * p[i]) >> sh
			}
			fm, fs := al.fit_l1_bilinear_scale_zero_div(p[:], y[:])
			testing.expect_value(t, al.l1_bilinear(p[:], y[:], fm, fs), 0)
		}
	}
}

@(test)
walsh_finds_the_context_mask :: proc(t: ^testing.T) {
	bin: [16]i64
	for c in 0 ..< 16 {bin[c] = 100 if al.popcount4(u8(c) & 11) & 1 == 1 else 3}
	top := al.wht16_int(bin)
	testing.expect_value(t, top[0], 11)
}

@(test)
judge_counts_and_gate_edges :: proc(t: ^testing.T) {
	// 20 observations of one agreeing sign pass; 19 do not by the sign test but 10 exact ones pass as a pure tail.
	testing.expect(t, al.coherence_gate_holdout({delta = 100, g_l1 = 400, n_act = 20, agree = 20}))
	testing.expect(t, !al.coherence_gate_holdout({delta = 100, g_l1 = 400, n_act = 19, agree = 19}))
	testing.expect(t, al.coherence_gate_holdout({delta = 400, g_l1 = 400, n_act = 10, agree = 10}))
	testing.expect(t, !al.coherence_gate_holdout({delta = 399, g_l1 = 400, n_act = 10, agree = 10}))
	testing.expect(t, !al.coherence_gate_holdout({delta = 400, g_l1 = 400, n_act = 9, agree = 9}))
	testing.expect(t, !al.coherence_gate_holdout({delta = 99, g_l1 = 400, n_act = 40, agree = 40}))
	testing.expect(t, !al.coherence_gate_holdout({delta = 400, g_l1 = 400, n_act = 40, agree = 20, disagree = 20}))
}

@(test)
the_gate_never_sees_the_fitting_half_and_the_fit_never_the_held :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	obs: [al.CAP]al.Obs
	w := al.world(0)
	al.fill_world(&w, 1, &obs)
	// Destroy the law on the held-out half only: fitting is unchanged, the gate must refuse.
	for &o, i in obs {
		if al.mix64(u64(i) + 1) & 1 == 1 {o.y = -o.y}
	}
	al.observe(c, obs[:])
	born, _ := al.learn(c)
	for k in 0 ..< c.n_active {testing.expect(t, al.judge(c, c.active[k], true).delta > 0)}
	testing.expect(t, born == 0 || c.active[0] != w.laws[0])
}

@(test)
a_law_and_its_removal_restore_the_residual :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	obs: [al.CAP]al.Obs
	w := al.world(4)
	al.fill_world(&w, 2, &obs)
	al.observe(c, obs[:])
	before := c.e
	for i in 0 ..< al.WORLDS {
		other := al.world(i)
		al.apply_law_transaction(c, other.laws[0], 1)
		al.apply_law_transaction(c, other.laws[0], -1)
		testing.expect(t, c.e == before)
	}
}

@(test)
receipts_chain_every_field :: proc(t: ^testing.T) {
	l := al.Ledger{root = al.CHAIN_SEED}
	a: al.Act_Law_Receipt_64
	al.seal(&l, &a)
	bytes := transmute([64]u8)a
	for i in 0 ..< 64 {
		for bit in 0 ..< 8 {
			other := bytes
			other[i] ~= 1 << u8(bit)
			b := transmute(al.Act_Law_Receipt_64)other
			testing.expect(t, al.chain_root(al.CHAIN_SEED, &b) != b.origin_root)
		}
	}
}

@(test)
snapshot_round_trip_and_refusals :: proc(t: ^testing.T) {
	l := al.Ledger{root = al.CHAIN_SEED}
	recs: [3]al.Act_Law_Receipt_64
	for &r, i in recs {
		r.aux_u64 = u64(i)
		al.seal(&l, &r)
	}
	out: [cold.HEAD + 3 * cold.RECORD + cold.DIGEST]u8
	n := cold.encode(recs[:], out[:])
	testing.expect_value(t, n, len(out))
	back: [3]al.Act_Law_Receipt_64
	count, fault := cold.decode(out[:], back[:])
	testing.expect(t, count == 3 && fault == .NONE)
	// Records swapped, digest recomputed: the chain refuses.
	swapped := out
	copy(swapped[16:80], out[80:144])
	copy(swapped[80:144], out[16:80])
	cold.digest_of(swapped[:n - 32], swapped[n - 32:])
	_, fault = cold.decode(swapped[:], back[:])
	testing.expect_value(t, fault, cold.Fault.CHAIN)
}

// The write filter is exact for the reader whose tau it uses. Applied with the writer's tau before another query
// reads the pool, it can lose that query's keys. Two queries that point opposite ways show it.
@(test)
pruning_with_the_writers_tau_can_lose_a_readers_key :: proc(t: ^testing.T) {
	keys := new([al.KEYS]al.Key)
	defer free(keys)
	for i in 0 ..< al.SEEDS {keys[i][0] = i32(i)}
	keys[100][0] = -50
	writer, reader: al.Heads
	writer.w[0], writer.q[0][0] = 1, 1
	reader.w[0], reader.q[0][0] = 1, -1
	score: [2][al.KEYS]i64
	for i in 0 ..< al.KEYS {
		score[0][i] = al.exact_multihead_gated_score(&writer, keys[i])
		score[1][i] = al.exact_multihead_gated_score(&reader, keys[i])
	}
	pool: al.Set
	al.set_add(&pool, 100)
	cut, _, dropped := al.pruned_pool(&score[0], pool)
	testing.expect_value(t, dropped, 1)
	full, _, _ := al.top_k(&score[1], al.set_or(al.seed_set(), pool), al.TOP)
	part, _, _ := al.top_k(&score[1], al.set_or(al.seed_set(), cut), al.TOP)
	testing.expect(t, al.set_has(full, 100) && !al.set_has(part, 100))
}

// A head counts only where it is on, and a candidate exactly at tau is written.
@(test)
gating_and_the_tau_tie :: proc(t: ^testing.T) {
	h: al.Heads
	h.w[0], h.q[0][0] = 3, 1
	h.w[1], h.q[1][0] = 5, -1
	testing.expect_value(t, al.exact_multihead_gated_score(&h, {0 = 4}), 12)
	testing.expect_value(t, al.exact_multihead_gated_score(&h, {0 = -4}), 20)
	score: [al.KEYS]i64
	for i in 0 ..< al.SEEDS {score[i] = i64(i)}
	score[100] = 16 // the sixteenth best seed scores 16
	pool: al.Set
	al.set_add(&pool, 100)
	kept, written, dropped := al.pruned_pool(&score, pool)
	testing.expect(t, al.set_has(kept, 100) && written == 1 && dropped == 0)
}

// The four grammars against values worked out by hand: the gates build their worlds with the same evaluator.
@(test)
grammar_values_by_hand :: proc(t: ^testing.T) {
	at :: proc(a: al.Law_Atom, x0, x1: i32, ctx: u8) -> i32 {
		g, _ := al.eval_law(a, {x = {x0, x1}, ctx = ctx})
		return g
	}
	testing.expect_value(t, at(al.c0(0, 0, 2, 4, -3), 2, 0, 0), 5)
	testing.expect_value(t, at(al.c0(0, 0, 2, 4, -3), 1, 0, 0), 0)
	testing.expect_value(t, at(al.c0(1, 1, 2, 4, -3), 9, 1, 0), 1)
	testing.expect_value(t, at(al.c0(1, 1, 2, 4, -3), 9, 2, 0), 0)
	testing.expect_value(t, at(al.c1(0, -4, 6, 12), -4, 0, 0), 12)
	testing.expect_value(t, at(al.c1(0, -4, 6, 12), 5, 0, 0), 12)
	testing.expect_value(t, at(al.c1(0, -4, 6, 12), 6, 0, 0), 0)
	testing.expect_value(t, at(al.c2(1, 1, 5, 2, 7), 0, 3, 4), 13)
	testing.expect_value(t, at(al.c2(1, 1, 5, 2, 7), 0, 3, 5), 0)
	testing.expect_value(t, at(al.c3(0, 3, 2), 3, -5, 0), -12) // -45 >> 2 rounds down
	testing.expect_value(t, at(al.c3(0, 3, 2), -1, -5, 0), 0)
}

@(test)
the_longer_law_costs_more :: proc(t: ^testing.T) {
	testing.expect_value(t, al.mdl_of(al.c0(0, 0, 0, 3, 0)), 20)
	testing.expect_value(t, al.mdl_of(al.c0(0, 0, 0, 3, 1)), 32)
	testing.expect_value(t, al.mdl_of(al.c2(0, 0, 1, 3, 1)), 34)
	testing.expect_value(t, al.mdl_of(al.c1(0, 0, 4, 9)), 24)
}

@(test)
fold_counts_the_seeds_a_head_is_on :: proc(t: ^testing.T) {
	h: al.Heads
	h.w[0], h.q[0][0] = 2, 3
	seed := [3]al.Key{{0 = 1}, {0 = 5}, {0 = -4}}
	fold, status := al.fold_query_checked(&h, seed[:])
	testing.expect(t, status == .OK_EXACT && fold[0] == 2 * 2 * 3)
}

// Sixteen heads whose sum would wrap around 64 bits are refused before any arithmetic.
@(test)
fold_refuses_before_it_could_wrap :: proc(t: ^testing.T) {
	h: al.Heads
	for n in 0 ..< al.HEADS {h.w[n], h.q[n][0] = 1 << 20, 1 << 30}
	seed := new([al.KEYS]al.Key)
	defer free(seed)
	for &k in seed {k[0] = 1}
	fold, status := al.fold_query_checked(&h, seed[:])
	testing.expect(t, status == .REFUSED_OVERFLOW && fold[0] == 0)
}

// Refitting lowers the residual where the greedy choice was not the best one.
@(test)
refit_lowers_the_residual :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	obs: [al.CAP]al.Obs
	w := al.world(4)
	al.fill_noisy(&w, 502, &obs)
	al.observe(c, obs[:])
	al.learn(c)
	before := al.resid_l1(c)
	testing.expect(t, al.re_equilibrate_laws(c) > 0)
	testing.expect(t, al.resid_l1(c) < before)
}

// A law the gate would not propose, but which explains much, is not traded for a weaker one that passes.
@(test)
refit_never_raises_the_residual :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	obs: [al.CAP]al.Obs
	r := al.Rng{31}
	narrow := al.c1(0, 15, 16, 3000)
	for &o in obs {
		o = al.random_obs(&r)
		g, _ := al.eval_law(narrow, o)
		h, _ := al.eval_law(al.c1(1, -16, 0, 5), o)
		o.y = g + h
	}
	c.active[0], c.n_active = narrow, 1
	al.observe(c, obs[:])
	before := al.resid_l1(c)
	al.re_equilibrate_laws(c)
	testing.expect(t, al.resid_l1(c) <= before && c.active[0] == narrow)
}

// Each check of the loader on a file that only that check can refuse.
@(test)
every_snapshot_check_has_work_to_do :: proc(t: ^testing.T) {
	N :: cold.HEAD + 2 * cold.RECORD + cold.DIGEST
	l := al.Ledger{root = al.CHAIN_SEED}
	recs: [2]al.Act_Law_Receipt_64
	for &r in recs {al.seal(&l, &r)}
	out: [N]u8
	cold.encode(recs[:], out[:])
	back: [2]al.Act_Law_Receipt_64
	expect :: proc(t: ^testing.T, d: []u8, back: []al.Act_Law_Receipt_64, want: cold.Fault, redigest: bool) {
		if redigest {cold.digest_of(d[:len(d) - cold.DIGEST], d[len(d) - cold.DIGEST:])}
		_, fault := cold.decode(d, back)
		testing.expect_value(t, fault, want)
	}
	a := out
	a[N - 1] ~= 1
	expect(t, a[:], back[:], .DIGEST, false)
	b := out
	b[cold.HEAD + 8] ~= 1 // a field of the first record
	expect(t, b[:], back[:], .CHAIN, true)
	c := out
	c[8] ~= 1 // the head root
	expect(t, c[:], back[:], .CHAIN, true)
	// A chain that is whole but does not start at epoch 1.
	l = {root = al.CHAIN_SEED, epoch = 7}
	for &r in recs {
		r = {}
		al.seal(&l, &r)
	}
	d: [N]u8
	cold.encode(recs[:], d[:])
	expect(t, d[:], back[:], .CHAIN, false)
}

@(test)
each_half_is_judged_on_its_own :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	obs: [al.CAP]al.Obs
	w := al.world(0)
	al.fill_world(&w, 3, &obs)
	al.observe(c, obs[:])
	all, held := i64(0), 0
	for o, i in obs {
		g, _ := al.eval_law(w.laws[0], o)
		all += i64(g != 0)
		held += int(c.hold[i])
	}
	a, b := al.judge(c, w.laws[0], true), al.judge(c, w.laws[0], false)
	testing.expect(t, a.n_act > 0 && b.n_act > 0 && a.n_act + b.n_act == all)
	testing.expect(t, held > al.CAP / 3 && held < 2 * al.CAP / 3)
}

// From a001's failures: the first law comes out as slope -6 because the second acts on the same variable.
bent_pair :: proc() -> al.World {return {laws = {0 = al.c0(1, 0, -5, -5, -1), 1 = al.c2(1, 1, 15, -1, -10)}, n_law = 2}}

@(test)
a_bent_pair_is_separated :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	obs: [al.CAP]al.Obs
	w := bent_pair()
	al.fill_world(&w, 2, &obs)
	al.observe(c, obs[:])
	al.learn(c)
	al.re_equilibrate_laws(c)
	testing.expect(t, al.resid_l1(c) > 0) // one at a time does not get there
	c.shelter[0], c.n_shelter = al.c1(0, 1, 2, 9), 1
	testing.expect(t, al.refit_pairs(c))
	wrong, _ := al.distance(c, &w)
	testing.expect(t, wrong == 0 && al.resid_l1(c) == 0 && al.verify_conservation(c) == 0)
	testing.expect(t, c.n_shelter == 1 && c.shelter[0] == al.c1(0, 1, 2, 9))
	testing.expect(t, !al.refit_pairs(c)) // nothing is left to do
}

// The truth under noise is not traded for a longer set of laws, and a refused search leaves every byte as it was.
@(test)
a_refused_pair_search_changes_nothing :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	obs: [al.CAP]al.Obs
	w := al.world(4)
	al.fill_noisy(&w, 9, &obs)
	c.active[0], c.active[1], c.n_active = w.laws[1], w.laws[0], 2
	al.observe(c, obs[:])
	laws, e := c.active, c.e
	testing.expect(t, !al.refit_pairs(c))
	testing.expect(t, c.active == laws && c.n_active == 2 && c.e == e)
}

// A residual that is already wrong is reported, not quietly recomputed.
@(test)
the_pair_search_does_not_hide_a_wrong_residual :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	l: al.Ledger
	obs: [al.CAP]al.Obs
	w := al.world(4)
	al.fill_noisy(&w, 9, &obs)
	al.observe(c, obs[:])
	c.e[7] += 1
	e := c.e
	testing.expect(t, !al.refit_pairs(c) && c.e == e)
	testing.expect_value(t, al.refine_pairs(c, &l).status, al.Status.REFUSED_CONSERVATION)
}

// Three laws that come apart only with every step of the search. Case 21 is left wrong without the parity scopes, case 57
// without the search for a second law or without the pass that keeps one law and searches the rest again.
@(test)
three_laws_that_need_every_step :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	obs: [al.CAP]al.Obs
	r := al.Rng{178}
	w := al.World{n_law = 3}
	for s in 0 ..= 57 {
		for k in 0 ..< 3 {w.laws[k] = al.drawn_law(&r, al.below(&r, 4))}
		if s != 21 && s != 57 {continue}
		al.fill_world(&w, u64(s), &obs)
		c^ = {}
		al.observe(c, obs[:])
		al.refit_pairs(c)
		wrong, _ := al.distance(c, &w)
		testing.expectf(t, wrong == 0, "case %d", s)
	}
}

// Only a smaller residual at a smaller price replaces the best so far, and only if every law passes the gate.
@(test)
the_best_so_far_is_replaced_only_by_better :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	obs: [al.CAP]al.Obs
	w := al.world(4)
	al.fill_noisy(&w, 9, &obs)
	c.active[0], c.active[1], c.n_active = w.laws[0], w.laws[1], 2
	al.observe(c, obs[:])
	l := al.resid_l1(c)
	same := al.Found{n = 2, l1 = l}
	testing.expect(t, !al.keep_better(c, &same))
	smaller := al.Found{n = 2, l1 = l - 1}
	testing.expect(t, !al.keep_better(c, &smaller) && smaller.l1 == l - 1)
	hardly := al.Found{n = 2, l1 = l + 1} // a gain of 1 is less than one observation's worth
	testing.expect(t, !al.keep_better(c, &hardly) && hardly.l1 == l + 1)
	larger := al.Found{n = 2, l1 = l + (l >> 8)}
	testing.expect(t, al.keep_better(c, &larger) && larger.l1 == l)
	// Six observations explained exactly, everything else silent: worth its price, but at most six are held out, not eight.
	for &o, i in obs {o = {x = {5 if i < 6 else -3, 0}, y = 30 if i < 6 else 0}}
	c.active[0], c.n_active = al.c1(0, 5, 6, 30), 1
	al.observe(c, obs[:])
	testing.expect_value(t, al.resid_l1(c), 0)
	none := al.Found{l1 = 180}
	testing.expect(t, !al.keep_better(c, &none) && none.l1 == 180)
}

// Two laws a step off in opposite directions: each alone is at rest, the two together are not.
@(test)
a_slip_of_two_laws_is_nudged_back :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	obs: [al.CAP]al.Obs
	w := al.World{laws = {0 = al.c0(0, 1, -3, 4, 14), 1 = al.c2(1, 0, 12, 1, -15)}, n_law = 2}
	al.fill_noisy(&w, 39 + 701 * 1_000_003, &obs)
	c.active[0], c.active[1], c.n_active = al.c0(0, 1, -4, 4, 13), al.c2(1, 0, 12, 1, -14), 2
	al.observe(c, obs[:])
	slipped := c.active
	al.settle(c)
	testing.expect(t, c.active == slipped)
	testing.expect(t, al.nudge(c) && al.verify_conservation(c) == 0)
	testing.expect(t, c.active[0] == w.laws[0] && c.active[1] == w.laws[1])
	testing.expect(t, !al.nudge(c))
	// Here the neighbour leaves 1 of 3122 less. That is no reason to move, whichever of the two is the truth.
	w = {laws = {0 = al.c1(1, 1, 8, 10), 1 = al.c0(0, 0, 7, 1, 4)}, n_law = 2}
	al.fill_noisy(&w, 45 + 701 * 1_000_003, &obs)
	c.active[0], c.active[1], c.n_active = al.c1(1, 1, 8, 9), al.c0(0, 0, 7, 1, 5), 2
	al.observe(c, obs[:])
	laws, e := c.active, c.e
	testing.expect(t, al.nudge_two(c, 0, 1) && al.resid_l1(c) == 3121)
	c.active = laws
	al.rebuild(c)
	testing.expect(t, !al.nudge(c) && c.active == laws && c.e == e)
	testing.expect(t, !al.clearly_lower(3121, 3122) && !al.clearly_lower(5110, 5119) && al.clearly_lower(5110, 5120))
	testing.expect(t, al.clearly_lower(0, 1) && al.clearly_lower(3, 4) && !al.clearly_lower(0, 0))
	// A law alone is nudged too.
	one := al.World{laws = {0 = al.c1(0, -4, 6, 12)}, n_law = 1}
	al.fill_noisy(&one, 3, &obs)
	c.active, c.n_active = {}, 1
	c.active[0] = al.c1(0, -3, 5, 11)
	al.observe(c, obs[:])
	testing.expect(t, al.nudge(c) && c.active[0] == one.laws[0])
}

@(test)
neighbours_of_a_law :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	obs: [al.CAP]al.Obs
	w := al.world(4)
	al.fill_world(&w, 3, &obs)
	al.observe(c, obs[:])
	v: [al.MAX_VARIANTS]al.Law_Atom
	testing.expect_value(t, al.variants(c, al.c0(0, 0, 2, 4, -3), &v), 5 * 3 * 3)
	testing.expect_value(t, al.variants(c, al.c1(0, -4, 6, 12), &v), 5 * 5 * 3)
	testing.expect_value(t, al.variants(c, al.c1(0, 1, 2, 12), &v), (25 - 10) * 3) // only those with lo < hi
	testing.expect_value(t, al.variants(c, al.c2(1, 0, 10, -2, 9), &v), 3 * 3)
	testing.expect_value(t, al.variants(c, al.c3(0, 16, 1), &v), 5 * 2) // 17 is out of range
	// A steeper slope keeps the value in the middle: x from 2 to 15, so near 8 or 9.
	n := al.variants(c, al.c0(0, 0, 2, 4, -3), &v)
	turned := 0
	for a in v[:n] {turned += int(a.lo == 2 && a.m == 5 && (a.b == -3 - 8 || a.b == -3 - 9))}
	testing.expect(t, turned >= 1)
}

// One law of slope -12 kept as -11 and -1.
@(test)
a_law_kept_as_two_becomes_one :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	obs: [al.CAP]al.Obs
	w := al.World{laws = {0 = al.c3(8, 1, 2), 1 = al.c3(-6, -12, 2)}, n_law = 2}
	al.fill_noisy(&w, 17 * 104729 + 2 + 701 * 1_000_003, &obs)
	c.active[0], c.active[1], c.active[2], c.n_active = al.c3(-6, -11, 2), al.c3(-6, -1, 2), al.c3(8, 1, 2), 3
	al.observe(c, obs[:])
	testing.expect(t, al.shorten(c) && c.n_active == 2 && al.verify_conservation(c) == 0)
	wrong, _ := al.distance(c, &w)
	testing.expect_value(t, wrong, 0)
	laws := c.active
	testing.expect(t, !al.shorten(c) && c.active == laws && c.n_active == 2)
	// The whole refit does it too, although what is left there already looks like noise.
	c.active[0], c.active[1], c.active[2], c.n_active = al.c3(-6, -11, 2), al.c3(-6, -1, 2), al.c3(8, 1, 2), 3
	al.rebuild(c)
	testing.expect(t, al.looks_settled(c) && al.refit_pairs(c) && c.n_active == 2)
	// And what the search finds is shortened: this case ends with five laws, wrong, if it is not.
	r := al.Rng{713}
	w = {n_law = 3}
	for _ in 0 ..= 9 {
		for k in 0 ..< 3 {w.laws[k] = al.drawn_law(&r, al.below(&r, 4))}
	}
	al.fill_noisy(&w, 9 + 713 * 1_000_003, &obs)
	c^ = {}
	al.observe(c, obs[:])
	al.refit_pairs(c)
	wrong, _ = al.distance(c, &w)
	testing.expect(t, wrong == 0 && c.n_active == 3)
}

// Raising the value from 9 helps the 35 large observations and leaves less, but then too few of the 60 agree for the gate.
@(test)
a_nudge_may_not_lose_the_gate :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	obs: [al.CAP]al.Obs
	for &o, i in obs {
		o = {x = {-3, 0}}
		if i < 60 {o = {x = {4, 0}, y = 100 if i % 12 < 7 else 5}}
	}
	c.active[0], c.n_active = al.c1(0, 4, 5, 9), 1
	al.observe(c, obs[:])
	laws, e := c.active, c.e
	testing.expect(t, al.all_earn(c))
	testing.expect(t, al.nudge_one(c, 0))
	c.active = laws
	al.rebuild(c)
	testing.expect(t, !al.nudge(c) && c.active == laws && c.e == e)
}

// The cleanest start comes first, and each law is listed once.
@(test)
starts_are_in_order :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	obs: [al.CAP]al.Obs
	w := bent_pair()
	al.fill_world(&w, 2, &obs)
	al.observe(c, obs[:])
	s: al.Starts
	al.find_starts(c, &s)
	testing.expect(t, s.n >= 5)
	for k in 1 ..< s.n {
		a, b := s.list[k - 1], s.list[k]
		testing.expect(t, a.left * b.before <= b.left * a.before)
		for j in 0 ..< k {testing.expect(t, s.list[j].atom != b.atom)}
	}
}

@(test)
luck_is_weighed_by_size_and_evenness :: proc(t: ^testing.T) {
	testing.expect(t, al.not_luck(80, 800, 1000)) // eight observations, ten off each
	testing.expect(t, !al.not_luck(79, 800, 1000)) // a little less even
	testing.expect(t, !al.not_luck(80, 800, 10241)) // less than a 128th of everything
	testing.expect(t, al.not_luck(80, 800, 10240))
}

// Leftovers of 9 all along one value are a hidden law; the same with signs that alternate are only noise that is strong there.
@(test)
a_line_hides_a_law_only_if_it_has_a_shape :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	obs: [al.CAP]al.Obs
	place :: proc(o: al.Obs, k: int) -> i32 {return o.x[k] if k < 2 else i32(o.ctx) - 8}
	r := al.Rng{5}
	for &o, i in obs {o = {x = {i32(i & 31) - 16, i32(i >> 5) - 8}, ctx = u8(i * 7 + (i >> 5) * 3) & 15, y = 1 if al.below(&r, 2) == 1 else -1}}
	for k in 0 ..< 3 {
		for shape in 0 ..< 4 {
			al.observe(c, obs[:])
			testing.expect(t, !al.line_hides(c, al.resid_l1(c)))
			on := 0
			for o, i in obs {
				if place(o, k) != -5 {continue}
				switch shape {
				case 0: c.e[i] = 9
				case 1: c.e[i] = 9 if al.below(&r, 2) == 1 else -9
				case 2: c.e[i] = 3 * o.x[0] * o.x[1]
				case 3: c.e[i] = 9 if on < 7 else 0 // seven are too few to tell from luck
				}
				on += 1
			}
			testing.expect(t, on == (16 if k == 0 else 32))
			testing.expectf(t, al.line_hides(c, al.resid_l1(c)) == (shape == 0 || shape == 2), "place %d shape %d", k, shape)
		}
	}
}

@(test)
noise_falls_on_both_sides :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	obs: [al.CAP]al.Obs
	al.observe(c, obs[:])
	testing.expect(t, !al.one_sided(c) && al.looks_settled(c)) // nothing left
	for sign in ([]i32{1, -1}) {
		for i in 0 ..< 20 {c.e[i * 23] = sign}
		testing.expect(t, al.one_sided(c) && !al.looks_settled(c))
	}
	c.e[0] = 1 // the other 19 are -1
	testing.expect(t, !al.one_sided(c))
}

// Whatever the noise, the true laws are recognised as all there is, and one missing law is not taken for noise.
@(test)
every_kind_of_noise_settles :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	obs: [al.CAP]al.Obs
	w := al.world(4)
	for kind in al.Noise {
		al.fill_with(kind, &w, 31, &obs)
		c^ = {}
		c.active[0], c.active[1], c.n_active = w.laws[0], w.laws[1], 2
		al.observe(c, obs[:])
		testing.expectf(t, al.looks_settled(c), "%v: the truth does not settle", kind)
		for k in 0 ..< 2 {
			c.active[0], c.n_active = w.laws[k], 1
			al.rebuild(c)
			testing.expectf(t, !al.looks_settled(c), "%v: settled without law %d", kind, 1 - k)
		}
		c.active, c.n_active = {}, 0
		al.rebuild(c)
		al.learn(c)
		al.refit_pairs(c)
		testing.expectf(t, c.n_active == 2 && al.looks_settled(c), "%v: %d laws", kind, c.n_active)
	}
}

// The quick completion of a first law finds something half good here. If the second search has to beat that, it gives up.
@(test)
a_quick_answer_does_not_shorten_the_search :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	obs: [al.CAP]al.Obs
	r := al.Rng{842}
	w := al.World{n_law = 3}
	for _ in 0 ..= 19 {
		for k in 0 ..< 3 {w.laws[k] = al.drawn_law(&r, al.below(&r, 4))}
	}
	al.fill_with(.BURST, &w, 842 * 1_000_003 + 19 * 104729 + 3, &obs)
	al.observe(c, obs[:])
	al.learn(c)
	al.re_equilibrate_laws(c)
	al.shelter_failed(c)
	al.refit_pairs(c)
	wrong, _ := al.distance(c, &w)
	testing.expect(t, wrong == 0 && c.n_active == 3)
}

// Settled with the truth, not with one law missing; without noise only when nothing is left.
@(test)
settled_means_nothing_is_hidden :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	obs: [al.CAP]al.Obs
	w := al.world(4)
	al.fill_noisy(&w, 9, &obs)
	c.active[0], c.active[1], c.n_active = w.laws[0], w.laws[1], 2
	al.observe(c, obs[:])
	testing.expect(t, al.looks_settled(c) && c.n_ord[0] + c.n_ord[1] == al.CAP)
	c.n_active = 1
	al.rebuild(c)
	testing.expect(t, !al.looks_settled(c) && c.n_ord[0] + c.n_ord[1] == al.CAP)
	al.fill_world(&w, 9, &obs)
	c.n_active = 2
	al.observe(c, obs[:])
	testing.expect(t, al.looks_settled(c))
	c.e[7] += 1 // one leftover where everything else is exact
	testing.expect(t, !al.looks_settled(c))
	// Two bilinear laws taken for one: wrong only at x0 = 5, too few places for a law in any scope.
	w = {laws = {0 = al.c3(5, 12, 3), 1 = al.c3(6, -7, 3)}, n_law = 2}
	al.fill_noisy(&w, 6 + 701 * 1_000_003, &obs)
	c.active, c.n_active = {}, 1
	c.active[0] = al.c3(5, 5, 3)
	al.observe(c, obs[:])
	testing.expect(t, al.line_hides(c, al.resid_l1(c)) && !al.looks_settled(c))
}

@(test)
every_scope_once :: proc(t: ^testing.T) {
	seen: map[u64]bool
	defer delete(seen)
	testing.expect(t, al.scope_at(0).all && al.N_SCOPES == 147)
	half, parity := 0, 0
	for i in 1 ..< al.N_SCOPES {
		s := al.scope_at(i)
		seen[transmute(u64)s.law] = true
		if s.law.grammar == .C2_PARITY {
			parity += int(s.law.mask >= 1 && s.law.mask <= 15 && al.law_var(s.law) == 0)
		} else {
			half += int(s.law.grammar == .C0_HALFSPACE && s.law.lo >= -14 && s.law.lo <= 14)
		}
	}
	testing.expect(t, len(seen) == 146 && half == 116 && parity == 30)
}

// A law that takes a little off the noise does not pay its price.
@(test)
a_law_that_does_not_pay_is_taken_off :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	obs: [al.CAP]al.Obs
	w := al.world(4)
	al.fill_noisy(&w, 9, &obs)
	c.active[0], c.active[1], c.active[2], c.n_active = w.laws[0], al.c1(0, 3, 5, 1), w.laws[1], 3
	al.observe(c, obs[:])
	best := al.Found{n = 0, l1 = max(i64) >> 8}
	testing.expect(t, al.keep_better(c, &best))
	testing.expect(t, best.n == 2 && best.laws[0] == w.laws[0] && best.laws[1] == w.laws[1])
	testing.expect_value(t, al.price(480, 2), i64(480 * 26))
}

// A scope holds exactly the observations where the other law is silent, in the order of each variable.
@(test)
a_scope_is_where_the_partner_is_silent :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	obs: [al.CAP]al.Obs
	w := al.world(4)
	al.fill_world(&w, 3, &obs)
	al.observe(c, obs[:])
	partner := al.c2(0, 1, 6, 0, 0)
	al.set_scope(c, {law = partner})
	silent := 0
	for o in obs {
		_, on := al.eval_law(partner, o)
		silent += int(!on)
	}
	testing.expect(t, silent > 0 && c.n_ord[0] + c.n_ord[1] == silent)
	for v in 0 ..< 2 {
		for h in 0 ..< 2 {
			for i, j in c.ord[v][h][:c.n_ord[h]] {
				_, on := al.eval_law(partner, obs[i])
				testing.expect(t, !on && c.hold[i] == (h == 1))
				testing.expect(t, j == 0 || obs[c.ord[v][h][j - 1]].x[v] <= obs[i].x[v])
			}
		}
	}
}

// The shortcut may only skip candidates that cannot win: with it and with every bound lifted the best is the same.
@(test)
the_shortcut_never_hides_the_winner :: proc(t: ^testing.T) {
	c := new(al.Ecology)
	defer free(c)
	obs: [al.CAP]al.Obs
	r := al.Rng{77}
	for s in 0 ..< 12 {
		w := al.World{n_law = 2}
		for k in 0 ..< 2 {w.laws[k] = al.drawn_law(&r, (s + k) & 3)}
		al.fill_noisy(&w, u64(s), &obs)
		c.n_active = 0
		al.observe(c, obs[:])
		best := al.propose_analytic(c)
		for v in 0 ..< 2 {
			for lo in i32(-16) ..= 15 {
				for hi in lo + 1 ..= 16 {
					atom := al.c1(v, lo, hi, 0)
					n := al.collect(c, atom, false)
					if n < 4 {continue}
					atom.b = i16(al.median_int_sorted(c.sy[:n]))
					if atom.b == 0 {continue}
					one := al.Best{woke = -1}
					al.consider(c, atom, -1, &one)
					testing.expect(t, !one.found || (best.found && best.score >= one.score))
				}
			}
			for dir in 0 ..< 2 {
				for th in i32(-16) ..= 16 {
					one := al.Best{woke = -1}
					al.affine_candidate(c, al.c0(v, dir, th, 0, 0), &one)
					testing.expect(t, !one.found || (best.found && best.score >= one.score))
				}
			}
		}
	}
}

@(test)
ties_go_to_the_lower_index :: proc(t: ^testing.T) {
	score: [al.KEYS]i64
	all := al.set_or(al.seed_set(), al.rest_set())
	best, worst, n := al.top_k(&score, all, 16)
	testing.expect(t, n == 16 && worst == 0 && best[0] == 0xFFFF)
}

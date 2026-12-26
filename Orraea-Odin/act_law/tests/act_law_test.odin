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

@(test)
ties_go_to_the_lower_index :: proc(t: ^testing.T) {
	score: [al.KEYS]i64
	all := al.set_or(al.seed_set(), al.rest_set())
	best, worst, n := al.top_k(&score, all, 16)
	testing.expect(t, n == 16 && worst == 0 && best[0] == 0xFFFF)
}

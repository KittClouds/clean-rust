// The worlds, noise, regimes, tables, boundaries and the screening benchmark the gates are run on.
package act_law

// ---- worlds of known laws ----

World :: struct {
	name:  string,
	laws:  [3]Law_Atom,
	n_law: int,
}

c0 :: proc "contextless" (var, lt: int, th, m, b: i32) -> Law_Atom {return {grammar = .C0_HALFSPACE, code = law_code(var, lt), lo = i8(th), m = i8(m), b = i16(b)}}
c1 :: proc "contextless" (var: int, lo, hi, c: i32) -> Law_Atom {return {grammar = .C1_INTERVAL, code = law_code(var, 0), lo = i8(lo), hi = i8(hi), b = i16(c)}}
c2 :: proc "contextless" (var, par: int, mask: u8, m, b: i32) -> Law_Atom {return {grammar = .C2_PARITY, code = law_code(var, par), mask = mask, m = i8(m), b = i16(b)}}
c3 :: proc "contextless" (th, m: i32, sh: int) -> Law_Atom {return {grammar = .C3_BILINEAR, code = law_code(0, sh), lo = i8(th), m = i8(m)}}

WORLDS :: 9

world :: proc "contextless" (i: int) -> World {
	switch i {
	case 0: return {"W1_ReLU", {0 = c0(0, 0, 0, 3, 0)}, 1}
	case 1: return {"W2_Band", {0 = c1(0, -4, 6, 12)}, 1}
	case 2: return {"W3_Parity", {0 = c2(0, 1, 5, 2, 7)}, 1}
	case 3: return {"W4_SwiGLU", {0 = c3(0, 3, 2)}, 1}
	case 4: return {"W5_Composite", {0 = c0(0, 0, 2, 4, -3), 1 = c2(1, 0, 10, -2, 9)}, 2}
	case 5: return {"P2_halfspace", {0 = c0(0, 0, -3, 7, -11)}, 1}
	case 6: return {"P2_interval", {0 = c1(0, -5, 3, -19)}, 1}
	case 7: return {"P2_parity", {0 = c2(0, 1, 13, -5, 13)}, 1}
	}
	return {"P2_bilinear", {0 = c3(-2, 5, 3)}, 1}
}

truth_of :: proc "contextless" (w: ^World, o: Obs) -> (y: i32) {
	for k in 0 ..< w.n_law {
		g, _ := eval_law(w.laws[k], o)
		y += g
	}
	return
}

random_obs :: proc "contextless" (r: ^Rng) -> Obs {return {x = {between(r, -16, 15), between(r, -16, 15)}, ctx = u8(below(r, 16))}}

fill_world :: proc "contextless" (w: ^World, seed: u64, out: ^[CAP]Obs) {
	r := Rng{seed}
	for &o in out {
		o = random_obs(&r)
		o.y = truth_of(w, o)
	}
}

// A law drawn at random, wide enough to be found alone (a001: 800 of 800).
drawn_law :: proc "contextless" (r: ^Rng, grammar: int) -> Law_Atom {
	nonzero :: proc "contextless" (r: ^Rng, n: i32) -> i32 {
		v := between(r, 1, n)
		return -v if below(r, 2) == 1 else v
	}
	v := below(r, 2)
	switch grammar {
	case 0: return c0(v, below(r, 2), between(r, -8, 8), nonzero(r, 8), between(r, -20, 20))
	case 1:
		lo := between(r, -14, 4)
		return c1(v, lo, lo + between(r, 6, 12), nonzero(r, 30))
	case 2: return c2(v, below(r, 2), u8(between(r, 1, 15)), nonzero(r, 8), between(r, -20, 20))
	}
	return c3(between(r, -8, 8), nonzero(r, 16), below(r, 4))
}

// Inputs of all 16,384 on which the active laws differ from the world, and the sum of the differences.
distance :: proc "contextless" (c: ^Ecology, w: ^World) -> (wrong: int, sum: i64) {
	for x0 in i32(-16) ..= 15 {
		for x1 in i32(-16) ..= 15 {
			for ctx in 0 ..< 16 {
				o := Obs{x = {x0, x1}, ctx = u8(ctx)}
				d := -truth_of(w, o)
				for k in 0 ..< c.n_active {
					g, _ := eval_law(c.active[k], o)
					d += g
				}
				wrong += int(d != 0)
				sum += i64(abs32(d))
			}
		}
	}
	return
}

// Dense noise in [-2, 2] on every observation, and on one in ten another +-50.
fill_noisy :: proc "contextless" (w: ^World, seed: u64, out: ^[CAP]Obs) -> (floor_l1: i64) {
	r := Rng{seed}
	for &o in out {
		o = random_obs(&r)
		noise := between(&r, -2, 2)
		if below(&r, 10) == 0 {noise += 50 if below(&r, 2) == 1 else -50}
		o.y = truth_of(w, o) + noise
		floor_l1 += i64(abs32(noise))
	}
	return
}

// Noise of other shapes than a001's. The law search knows none of them.
Noise :: enum u8 {
	TINY,     // +-1
	WIDE,     // +-8, all alike
	BELL,     // six times +-2 added: standard deviation 3.5
	RARE,     // +-50 on one in ten, the rest exact
	OFTEN,    // +-50 on three in ten, the rest exact
	ONE_SIDE, // +-2, and +50 on two in ten, never -50
	GROWS,    // from 0 in the middle of x0 to +-8 at its ends
	BURST,    // +-1, but +-25 in four of the sixteen contexts
}

fill_with :: proc "contextless" (kind: Noise, w: ^World, seed: u64, out: ^[CAP]Obs) -> (floor_l1: i64) {
	r := Rng{seed}
	for &o in out {
		o = random_obs(&r)
		e := i32(0)
		switch kind {
		case .TINY: e = between(&r, -1, 1)
		case .WIDE: e = between(&r, -8, 8)
		case .BELL: for _ in 0 ..< 6 {e += between(&r, -2, 2)}
		case .RARE: if below(&r, 10) == 0 {e = 50 if below(&r, 2) == 1 else -50}
		case .OFTEN: if below(&r, 10) < 3 {e = 50 if below(&r, 2) == 1 else -50}
		case .ONE_SIDE:
			e = between(&r, -2, 2)
			if below(&r, 10) < 2 {e += 50}
		case .GROWS:
			reach := (abs32(o.x[0]) + 1) >> 1
			e = between(&r, -reach, reach)
		case .BURST:
			e = between(&r, -1, 1)
			if o.ctx & 3 == 1 {e = between(&r, -25, 25)}
		}
		o.y = truth_of(w, o) + e
		floor_l1 += i64(abs32(e))
	}
	return
}

// No law at all: uniform in [-20, 20], or small with one in ten at +-60.
fill_pure_noise :: proc "contextless" (seed: u64, heavy: bool, out: ^[CAP]Obs) {
	r := Rng{seed}
	for &o in out {
		o = random_obs(&r)
		o.y = between(&r, -20, 20)
		if heavy {
			o.y = between(&r, -2, 2)
			if below(&r, 10) == 0 {o.y = 60 if below(&r, 2) == 1 else -60}
		}
	}
}

// ---- boundaries: things the four grammars do not hold ----

// round(16 SiLU(x / 4)) for x = -32 ..= 31, written out so that nothing here computes it.
SILU_Q4 := [TABLE]i32{0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, -1, -1, -1, -1, -1, -2, -2, -2, -3, -3, -3, -4, -4, -4, -4, -4, -4, -3, -2, 0, 2, 5, 8, 12, 16, 20, 24, 28, 33, 37, 41, 46, 50, 54, 59, 63, 67, 71, 75, 79, 84, 88, 92, 96, 100, 104, 108, 112, 116, 120, 124}

Boundary :: enum u8 {SILU, OBLIQUE_RAMP, OBLIQUE_STRIPES, HASH}

fill_boundary :: proc "contextless" (kind: Boundary, seed: u64, out: ^[CAP]Obs) {
	r := Rng{seed}
	for &o, i in out {
		o = random_obs(&r)
		switch kind {
		case .SILU:
			o.x[0] = between(&r, -32, 31)
			o.y = SILU_Q4[o.x[0] + 32]
		case .OBLIQUE_RAMP:
			o.y = max(0, o.x[0] + o.x[1])
		case .OBLIQUE_STRIPES:
			o.y = 12 if ((o.x[0] + o.x[1]) >> 3) & 1 == 1 else -12
		case .HASH:
			o.y = i32(mix64(u64(i) ~ seed) & 63) - 32
		}
	}
}

// ---- tables ----

// Two laws with wide supports: 3x - 5 from x = 4 on, and -19 on [-28, -4).
table_two_laws :: proc "contextless" () -> (t: [TABLE]i16) {
	for &v, i in t {
		x := i - 32
		if x >= 4 {v = i16(3 * x - 5)}
		if x >= -28 && x < -4 {v = -19}
	}
	return
}

// The first law as it is; where the second would be, -19 only on observations the fit sees and drawn values on the held-out ones.
table_trap :: proc "contextless" () -> (t: [TABLE]i16) {
	r := Rng{77}
	t = table_two_laws()
	for i in 4 ..< 28 {
		if mix64(u64(i) + 1) & 1 == 1 {t[i] = i16(between(&r, -40, 40))}
	}
	return
}

// ---- screening benchmark ----

Bench :: struct {
	keys:  [KEYS]Key,
	heads: [QUERIES]Heads,
}

TAIL :: 56 // heavy keys
TAIL_SCALE :: 8

// Keys in [-3, 3], a few of them TAIL_SCALE times longer. Four queries that share nine components in ten.
make_bench :: proc "contextless" (seed: u64, b: ^Bench, tail := TAIL, scale := i32(TAIL_SCALE)) {
	r := Rng{seed}
	for &k in b.keys {
		for &v in k {v = between(&r, -3, 3)}
	}
	// Heavy keys at drawn places, seeds included.
	heavy: Set
	for n := 0; n < tail; {
		i := below(&r, KEYS)
		if set_has(heavy, i) {continue}
		set_add(&heavy, i)
		for &v in b.keys[i] {v *= scale}
		n += 1
	}
	base: Heads
	for h in 0 ..< HEADS {
		base.w[h] = between(&r, 1, 3)
		for &v in base.q[h] {v = between(&r, -3, 3)}
	}
	for &q in b.heads {
		q = base
		for h in 0 ..< HEADS {
			for &v in q.q[h] {
				if below(&r, 10) == 0 {v = between(&r, -3, 3)}
			}
		}
	}
}

// [G,G,G,G], [G,G,L,L], [L,G,L,G], [L,L,L,L]: bit r set when query r runs its own screen.
SCHEDULES := [4]u8{0b0000, 0b1100, 0b0101, 0b1111}

Screen_Result :: struct {
	causal:     [4]int, // hits out of QUERIES * TOP, per schedule
	bidir:      [4]int,
	// The other reading of G: one fold of the queries seen so far instead of the global screen.
	alt_ggll:   int,
	alt_lglg:   int,
	mismatch:   int, // pruned pool gives another top than the full one
	written:    int,
	dropped:    int,
	writer_bad: int, // pruning once with the writer's tau and then sharing: tops that differ
	refused:    int,
}

hits :: proc "contextless" (score: ^[KEYS]i64, pool: Set, truth: Set) -> (n: int) {
	best, _, _ := top_k(score, pool, TOP)
	for i in 0 ..< KEYS {n += int(set_has(best, i) && set_has(truth, i))}
	return
}

run_screen :: proc "contextless" (b: ^Bench) -> (res: Screen_Result) {
	score: [QUERIES][KEYS]i64
	truth, local: [QUERIES]Set
	folds: [QUERIES][DIM]i64
	all := set_or(seed_set(), rest_set())
	for r in 0 ..< QUERIES {
		for i in 0 ..< KEYS {score[r][i] = exact_multihead_gated_score(&b.heads[r], b.keys[i])}
		truth[r], _, _ = top_k(&score[r], all, TOP)
		status: Status
		folds[r], status = fold_query_checked(&b.heads[r], b.keys[:SEEDS])
		if status != .OK_EXACT {res.refused += 1}
		local[r] = screen_local(&folds[r], &b.keys)
	}
	global := screen_global(&b.keys)
	for s, n in SCHEDULES {
		c := pools(&local, global, s, true)
		d := pools(&local, global, s, false)
		for r in 0 ..< QUERIES {
			res.causal[n] += hits(&score[r], c[r], truth[r])
			res.bidir[n] += hits(&score[r], d[r], truth[r])
			for p in ([2]Set{c[r], d[r]}) {
				kept, written, dropped := pruned_pool(&score[r], p)
				full, _, _ := top_k(&score[r], set_or(seed_set(), p), TOP)
				part, _, _ := top_k(&score[r], kept, TOP)
				res.mismatch += int(full != part)
				res.written += written
				res.dropped += dropped
			}
		}
	}
	// The trap: each screen pruned by its writer's tau before anyone else reads it.
	written: [QUERIES]Set
	for r in 0 ..< QUERIES {written[r], _, _ = pruned_pool(&score[r], local[r])}
	for r in 0 ..< QUERIES {
		full, cut := set_or(seed_set(), global), set_or(seed_set(), global)
		for w in 0 ..= r {
			full = set_or(full, local[w])
			cut = set_or(cut, written[w])
		}
		a, _, _ := top_k(&score[r], full, TOP)
		z, _, _ := top_k(&score[r], cut, TOP)
		res.writer_bad += int(a != z)
	}
	// Other reading: G screens with the fold of queries 0 ..= r, L with its own; causal union.
	prefix: [QUERIES]Set
	sum: [DIM]i64
	for r in 0 ..< QUERIES {
		for d in 0 ..< DIM {sum[d] += folds[r][d]}
		prefix[r] = screen_local(&sum, &b.keys)
	}
	for schedule, n in ([2]u8{0b1100, 0b0101}) {
		acc := seed_set()
		total := 0
		for r in 0 ..< QUERIES {
			acc = set_or(acc, local[r] if schedule >> u8(r) & 1 == 1 else prefix[r])
			total += hits(&score[r], acc, truth[r])
		}
		if n == 0 {res.alt_ggll = total} else {res.alt_lglg = total}
	}
	return
}

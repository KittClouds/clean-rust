// The measurements: how much failure a vote survives, and how long a sheaf lives.
package theseus

// How many steps until more than half of some sheet is wrong, or 0 if that did not happen within ticks.
shadow_life :: proc(v: Vote, places, side, uses, ticks: int, p: u32, seed: u64) -> int {
	s := make_shadow(places, side, side, uses, v)
	defer free_shadow(&s)
	r := Rng{seed}
	for t in 1 ..= ticks {
		shadow_step(&s, &r, p)
		if t % 4 == 0 && 2 * shadow_worst(&s) > side * side do return t
	}
	return 0
}

// The largest chance of failure, in steps of 10 of 10,000, at which every seed lives through all the ticks.
shadow_limit :: proc(v: Vote, uses, places, side, ticks, seeds: int) -> int {
	lo, hi := 0, 500 // tens of 10,000
	for hi - lo > 1 {
		mid := (lo + hi) / 2
		lives := true
		for k in 0 ..< seeds do if lives do lives = shadow_life(v, places, side, uses, ticks, per_10000(mid * 10), u64(mid * 1000 + k)) == 0
		if lives do lo = mid; else do hi = mid
	}
	return lo * 10
}

// Strikes a square of hole x hole cells in every sheet at once, while cells go on failing. Two sheaves see the same
// failures, one struck and one not; the hole has healed when they hold the same cells again. Returns that tick, or -1 when
// the struck one dies or is still different after the ticks.
hole_heals :: proc(v: Vote, uses, side, hole, ticks: int, p: u32, seed: u64) -> int {
	PLACES, BEFORE :: 8, 20
	a, b := make_shadow(PLACES, side, side, uses, v), make_shadow(PLACES, side, side, uses, v)
	defer {free_shadow(&a);free_shadow(&b)}
	ra, rb := Rng{seed}, Rng{seed}
	for _ in 0 ..< BEFORE {
		shadow_step(&a, &ra, p)
		shadow_step(&b, &rb, p)
	}
	for x in 0 ..< PLACES do for y in 0 ..< hole do a.wrong[x * side + y] |= (u64(1) << uint(hole)) - 1
	for t in 1 ..= ticks {
		shadow_step(&a, &ra, p)
		shadow_step(&b, &rb, p)
		if 2 * shadow_worst(&a) > side * side do return -1
		same := true
		for w, i in a.wrong do if w != b.wrong[i] {
			same = false
			break
		}
		if same do return t
	}
	return -1
}

// The largest chance of failure, in steps of 5 of 10,000, at which a hole of 24 x 24 in sheets of 64 x 64 heals for every seed.
healing_limit :: proc(v: Vote, uses, ticks, seeds: int) -> int {
	lo, hi := -1, 600 // fives of 10,000; -1: not even without failures
	for hi - lo > 1 {
		mid := (lo + hi) / 2
		heals := true
		for k in 0 ..< seeds do if heals do heals = hole_heals(v, uses, 64, 24, ticks, per_10000(mid * 5), u64(mid * 1000 + k)) > 0
		if heals do lo = mid; else do hi = mid
	}
	return lo * 5 if lo >= 0 else -1
}

per_10000 :: proc(p: int) -> u32 { return u32(p * (1 << CHANCE_BITS) / 10000) }

Run :: struct {
	program:             Program,
	healer:              Healer,
	kind:                Harm,
	places, w, h, ticks: int,
	p:                   int, // of 10,000
	dead:                int, // of 10,000: cells that fail at every tick, always the same ones
	hole:                int, // side of a square struck once, in every sheet at the same spot, at a third of the run
	seed:                u64,
}

Outcome :: struct {
	first_wrong: int, // first tick at which the outside reader got a digit wrong, 0 if never
	ticks:       int, // ticks actually run
	failures:    int, // cells that failed, all ticks together
	most_wrong:  int, // the most wrong cells seen in one sheet when it was read
	right:       bool, // the last reading is right in every place
}

// Runs a machine next to plain values that never fail. Those values only judge the reading and tell the liar what is true;
// the machine never sees them. read_every: how often it is read. last gets the final reading.
run_machine :: proc(c: Run, start: []u8, read_every: int, last: []u8, stop_when_wrong := true) -> (o: Outcome) {
	s := make_sheaf(c.program, c.places, c.w, c.h, healer(c.healer))
	defer free_sheaf(&s)
	truth, other, seen := make([]u8, c.places), make([]u8, c.places), make([]u8, c.places)
	defer {delete(truth);delete(other);delete(seen)}
	failed, dead := make([]u64, c.places * c.h), make([]u64, c.places * c.h)
	defer {delete(failed);delete(dead)}
	copy(truth, start)
	fill(&s, truth)
	r := Rng{c.seed}
	for &d in dead do d = chance(&r, per_10000(c.dead)) & s.mask
	for t in 1 ..= c.ticks {
		tick(&s)
		step_values(c.program, truth, other)
		truth, other = other, truth
		harm(&s, &r, c.kind, per_10000(c.p), truth, failed)
		for f in failed do o.failures += int(popcount(f))
		if c.dead > 0 do for x in 0 ..< c.places do for y in 0 ..< c.h {
			strike(&s, &r, c.kind, x, y, dead[x * c.h + y], truth)
			o.failures += int(popcount(dead[x * c.h + y] &~ failed[x * c.h + y]))
		}
		if c.hole > 0 && t == c.ticks / 3 do for x in 0 ..< c.places do for y in 0 ..< c.hole {
			strike(&s, &r, c.kind, x, y, s.mask if c.hole >= 64 else (u64(1) << uint(c.hole)) - 1, truth)
		}
		o.ticks = t
		if t % read_every != 0 && t != c.ticks do continue
		read_out(&s, seen)
		o.right = true
		for x in 0 ..< c.places {
			if seen[x] != truth[x] do o.right = false
			n := 0
			for y in 0 ..< c.h do n += int(popcount(wrong_row(&s, x, y, truth)))
			o.most_wrong = max(o.most_wrong, n)
		}
		if !o.right && o.first_wrong == 0 {
			o.first_wrong = t
			if stop_when_wrong do break
		}
	}
	copy(last, seen)
	return
}

// The seeds a program starts from: 1 for doubling, a fixed random row for rule 110.
start_values :: proc(p: Program, out: []u8, seed: u64) {
	r := Rng{seed}
	for &v in out do v = 0 if p == .Double else u8(next(&r) & 1)
	if p == .Double do out[0] = 1
}

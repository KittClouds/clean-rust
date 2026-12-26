package symphonia_gates

// Test worlds, controls and reporting. This package is outside the admitted core: it may allocate, divide and
// know the truth. Nothing here is handed to a learner except the observations it is meant to see.

import "core:fmt"
import "core:strings"
import sy "../src"

TUNE_SEED :: u64(1)      // tuning draws from 1..
EVAL_SEED :: u64(10_001) // attempts 1-4 drew from 10001..; the final run passes a block never drawn before

Verdict :: enum { PASS, PARTIAL, FAIL, NOT_EXECUTED }

Gate :: struct {
	id, name: string,
	verdict:  Verdict,
	body:     strings.Builder,
	why:      [dynamic]string,
}

gate_make :: proc(id, name: string) -> ^Gate {
	g := new(Gate)
	g.id, g.name = id, name
	return g
}

num :: proc(g: ^Gate, key: string, v: $T) {
	if strings.builder_len(g.body) > 0 { strings.write_string(&g.body, ",\n   ") }
	when T == string { fmt.sbprintf(&g.body, "%q: %q", key, v) } else { fmt.sbprintf(&g.body, "%q: %v", key, v) }
}

// Integer list as JSON.
row :: proc(g: ^Gate, key: string, v: []int) {
	if strings.builder_len(g.body) > 0 { strings.write_string(&g.body, ",\n   ") }
	fmt.sbprintf(&g.body, "%q: [", key)
	for x, i in v { fmt.sbprintf(&g.body, "%s%d", ", " if i > 0 else "", x) }
	strings.write_string(&g.body, "]")
}

must :: proc(g: ^Gate, ok: bool, what: string) {
	if !ok { g.verdict = .FAIL; append(&g.why, what) }
}

// A claim that is allowed to miss: the gate then reads PARTIAL and says which claim missed.
want :: proc(g: ^Gate, ok: bool, what: string) {
	if !ok { if g.verdict == .PASS { g.verdict = .PARTIAL }; append(&g.why, what) }
}

// --- graphs ---

Net :: struct { g: sy.Graph, edges: []sy.Edge }

net_make :: proc(n: int, edges: []sy.Edge) -> Net {
	m := len(edges)
	x: Net
	x.edges = make([]sy.Edge, m)
	copy(x.edges, edges)
	st := sy.graph_build(&x.g, n, x.edges, make([]u32, n + 1), make([]u16, 2 * m), make([]i16, 2 * m), make([]u32, 2 * m))
	assert(st == .OK)
	return x
}

Shape :: enum { RING, CHAIN, STAR, COMPLETE, SPARSE, DENSE, TWO_PARTS, WEIGHTED, HUBS }

net_shape :: proc(s: Shape, n: int, seed: u64) -> Net {
	r := sy.rng_make(seed * 7919 + u64(s))
	e := make([dynamic]sy.Edge)
	add :: proc(e: ^[dynamic]sy.Edge, u, v: int, w := 1) {
		for x in e { if (int(x.u) == u && int(x.v) == v) || (int(x.u) == v && int(x.v) == u) { return } }
		append(e, sy.Edge{u16(u), u16(v), i16(w)})
	}
	switch s {
	case .RING: for i in 0..<n { add(&e, i, (i + 1) % n) }
	case .CHAIN: for i in 0..<n - 1 { add(&e, i, i + 1) }
	case .STAR: for i in 1..<n { add(&e, 0, i) }
	case .COMPLETE: for i in 0..<n { for j in 0..<i { append(&e, sy.Edge{u16(i), u16(j), 1}) } }
	case .SPARSE, .WEIGHTED:
		// random tree plus n extra edges, so it is connected
		for i in 1..<n { add(&e, i, sy.rng_below(&r, i)) }
		for _ in 0..<n { a := sy.rng_below(&r, n); b := sy.rng_below(&r, n); if a != b { add(&e, a, b) } }
		if s == .WEIGHTED { for &x in e { x.w = i16(1 + sy.rng_below(&r, 8)) } }
	case .DENSE:
		for i in 0..<n { for j in 0..<i { if sy.rng_below(&r, 4) == 0 || j == i - 1 { append(&e, sy.Edge{u16(i), u16(j), 1}) } } }
	case .TWO_PARTS:
		h := n / 2
		for i in 1..<h { add(&e, i, sy.rng_below(&r, i)) }
		for i in h + 1..<n { add(&e, i, h + sy.rng_below(&r, i - h)) }
	case .HUBS:
		for i in 1..<n { add(&e, i, i % 4 if i >= 4 else i - 1) }
		for _ in 0..<n / 4 { a := sy.rng_below(&r, n); b := sy.rng_below(&r, n); if a != b { add(&e, a, b) } }
	}
	return net_make(n, e[:])
}

net_random :: proc(n, num_, den: int, seed: u64, signed := false) -> Net {
	r := sy.rng_make(seed * 104729 + 17)
	e := make([dynamic]sy.Edge)
	for i in 0..<n { for j in 0..<i { if sy.rng_below(&r, den) < num_ { append(&e, sy.Edge{u16(i), u16(j), -1 if signed && sy.rng_below(&r, 2) == 0 else 1}) } } }
	if len(e) == 0 { append(&e, sy.Edge{0, 1, 1}) }
	return net_make(n, e[:])
}

osc_make :: proc($P: typeid, n: int, seed: u64) -> sy.Osc(P) {
	r := sy.rng_make(seed * 31 + 5)
	o := sy.Osc(P){phase = make([]P, n), freq = make([]i32, n), res = make([]i32, n), force = make([]i32, n), shift = make([]u8, n)}
	for &p in o.phase { p = P(sy.rng_u64(&r)) }
	return o
}

// --- pulse worlds ---

Source :: struct { period, phase: int, from, to: int, drift16: int } // drift16: extra sixteenths of a tick per period

World :: struct { src: [3]Source, k: int, miss, spur: int, burst: bool, random_rate: int } // chances out of 256

world_truth :: proc(w: ^World, at: ^[3]int, acc: ^[3]int, t: int) -> bool {
	hit := false
	for s, i in w.src[:w.k] {
		if t == 0 { at[i] = s.phase }
		if t == at[i] {
			at[i] += s.period
			acc[i] += s.drift16
			if acc[i] >= 16 { acc[i] -= 16; at[i] += 1 }
			if acc[i] <= -16 { acc[i] += 16; at[i] -= 1 }
			if t >= s.from && t < s.to { hit = true }
		}
	}
	return hit
}

Tally :: struct { tp, fp, fn, tn: int }

tally :: proc(x: ^Tally, guess, truth: bool) {
	if guess && truth { x.tp += 1 } else if guess { x.fp += 1 } else if truth { x.fn += 1 } else { x.tn += 1 }
}

merge :: proc(a: ^Tally, b: Tally) { a.tp += b.tp; a.fp += b.fp; a.fn += b.fn; a.tn += b.tn }

// F1 in thousandths.
f1 :: proc(x: Tally) -> int { d := 2 * x.tp + x.fp + x.fn; return 2000 * x.tp / d if d > 0 else 1000 }

Ent_Run :: struct { tail: Tally, first: int, work: u64, declined: bool, tail_guesses: int }

// Every pulse is shown only after the forecast for its tick is fixed.
ent_run :: proc(r: sy.Ent_Rule, w0: World, seed: u64, ticks, tail: int) -> (out: Ent_Run) {
	e := new(sy.Entrainment, context.temp_allocator)
	assert(sy.entrain_init(e, r) == .OK)
	w := w0
	rng := sy.rng_make(seed ~ 0xABCD)
	at, acc: [3]int
	out.first = -1
	quiet := 0
	for t in 0..<ticks {
		truth := world_truth(&w, &at, &acc, t)
		x := truth
		if w.burst { if quiet > 0 { quiet -= 1; x = false } else if sy.rng_below(&rng, 256) == 0 { quiet = 60 } }
		if x && sy.rng_below(&rng, 256) < w.miss { x = false }
		if !x && !truth && sy.rng_below(&rng, 256) < w.spur { x = true }
		if w.random_rate > 0 { truth = false; x = sy.rng_below(&rng, 256) < w.random_rate }
		g := sy.entrain_predict(e) != 0
		if g && out.first < 0 { out.first = t }
		if t >= tail { tally(&out.tail, g, truth); if g { out.tail_guesses += 1 } }
		sy.entrain_observe(e, r, x)
	}
	out.work = e.work
	out.declined = sy.entrain_status(e) != .RESOLVED
	return out
}

PRIMES := [8]int{7, 11, 13, 17, 19, 23, 29, 31}

World_Kind :: enum { ONE, TWO_COPRIME, TWO_SHARED, TWO_LOCKED, HARMONIC, NOISY, DRIFT, SHIFTED, SWAP, BURST, RANDOM }

world_make :: proc(k: World_Kind, seed: u64, ticks: int) -> (w: World) {
	r := sy.rng_make(seed * 131 + u64(k))
	i := sy.rng_below(&r, 8)
	j := (i + 1 + sy.rng_below(&r, 7)) % 8
	p, q := PRIMES[i], PRIMES[j]
	a, b := sy.rng_below(&r, p), sy.rng_below(&r, q)
	w.k, w.miss, w.spur = 1, 32, 3
	w.src[0] = {p, a, 0, ticks, 0}
	switch k {
	case .ONE:
	case .TWO_COPRIME: w.k = 2; w.src[1] = {q, b, 0, ticks, 0}
	case .TWO_SHARED:
		pairs := [4][2]int{{12, 18}, {10, 15}, {14, 21}, {20, 30}}
		x := pairs[sy.rng_below(&r, 4)]
		w.k = 2
		w.src[0] = {x[0], sy.rng_below(&r, x[0]), 0, ticks, 0}
		w.src[1] = {x[1], sy.rng_below(&r, x[1]), 0, ticks, 0}
	case .TWO_LOCKED: // periods 2g and 3g (or 3g and 4g) that do meet: the g grid is the tempting wrong answer
		pairs := [6][2]int{{12, 18}, {20, 30}, {30, 45}, {32, 48}, {28, 42}, {30, 40}}
		x := pairs[sy.rng_below(&r, 6)]
		w.k = 2
		c := sy.rng_below(&r, x[0])
		w.src[0] = {x[0], c, 0, ticks, 0}
		w.src[1] = {x[1], (c + x[0] * sy.rng_below(&r, 12)) % x[1], 0, ticks, 0}
	case .HARMONIC: // an even period: half of it is the tempting wrong answer
		w.src[0] = {2 * (5 + sy.rng_below(&r, 12)), 0, 0, ticks, 0}
	case .NOISY: w.miss, w.spur = 64, 6
	case .DRIFT: w.src[0].drift16 = 1 if sy.rng_below(&r, 2) == 0 else -1
	case .SHIFTED: w.k = 2; w.src[0].to = ticks / 2; w.src[1] = {p, (a + p / 2) % p, ticks / 2, ticks, 0}
	case .SWAP: w.k = 2; w.src[0].to = ticks / 2; w.src[1] = {q, b, ticks / 2, ticks, 0}
	case .BURST: w.burst = true
	case .RANDOM: w.random_rate = 8 << uint(sy.rng_below(&r, 4)) // 1/32 .. 1/4
	}
	return w
}

// --- membership worlds ---

Cp_World :: struct { period: [4]u8, off: [4]int, member: [32]u8, noise: int }

cp_world :: proc(seed: u64, periods: [4]u8, noise: int) -> (w: Cp_World) {
	r := sy.rng_make(seed * 977 + 3)
	w.period, w.noise = periods, noise
	for p, i in periods { w.off[i] = sy.rng_below(&r, int(p)) }
	for i in 0..<32 {
		a := sy.rng_below(&r, 4)
		w.member[i] = 1 << uint(a)
		if i % 3 == 0 { w.member[i] |= 1 << uint((a + 1 + sy.rng_below(&r, 3)) % 4) }
	}
	return w
}

cp_truth :: proc(w: ^Cp_World, t: int) -> (m: u32) {
	for i in 0..<32 { for c in 0..<4 { if (w.member[i] >> uint(c)) & 1 != 0 && t % int(w.period[c]) == w.off[c] { m |= 1 << uint(i) } } }
	return m
}

flip_bits :: proc(r: ^sy.Rng, m: u32, noise: int) -> u32 {
	x := m
	for i in 0..<32 { if sy.rng_below(r, 256) < noise { x ~= 1 << uint(i) } }
	return x
}

cp_member_tally :: proc(c: ^sy.Counterpoint, r: sy.Cp_Rule, w: ^Cp_World) -> (x: Tally) {
	for i in 0..<32 { for ch in 0..<4 { tally(&x, sy.cp_member(c, r, i, ch), (w.member[i] >> uint(ch)) & 1 != 0) } }
	return x
}

Cp_Run :: struct { member, event: Tally }

cp_run :: proc(r: sy.Cp_Rule, w0: Cp_World, seed: u64, ticks: int) -> (out: Cp_Run) {
	w := w0
	c := new(sy.Counterpoint, context.temp_allocator)
	for p, ch in w.period { sy.cp_set_channel(c, ch, p, 0) }
	rng := sy.rng_make(seed ~ 0x77)
	for t in 0..<ticks {
		if t == ticks / 2 { for p, i in w.period { w.off[i] = (w.off[i] + 3) % int(p) } }
		if t >= ticks / 4 && t % 32 == 0 { merge(&out.member, cp_member_tally(c, r, &w)) }
		truth := cp_truth(&w, t)
		guess := sy.cp_predict(c, r, 0)
		if t >= ticks / 4 { for i in 0..<32 { tally(&out.event, (guess >> uint(i)) & 1 != 0, (truth >> uint(i)) & 1 != 0) } }
		sy.cp_observe(c, r, flip_bits(&rng, truth, w.noise))
	}
	return out
}

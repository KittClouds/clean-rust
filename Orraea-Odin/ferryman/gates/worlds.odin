package gates

import fm "../src"

Rng :: struct { state: u64 }

next :: proc(r: ^Rng) -> u64 {
	r.state += 0x9E37_79B9_7F4A_7C15
	return fm.mix64(r.state)
}

// 0 to n - 1, from the upper half of a draw.
below :: proc(r: ^Rng, n: int) -> int { return int((next(r) >> 32) * u64(n) >> 32) }

between :: proc(r: ^Rng, low, high: int) -> int { return low + below(r, high - low + 1) }

seed :: proc(parts: ..int) -> Rng {
	h := u64(20261223)
	for p in parts { h = fm.fold64(h, u64(p)) }
	return {h}
}

World :: enum { Random, Grid, Sparse }

Instance :: struct {
	n:         int,
	cost:      [fm.MAX_N * fm.MAX_N]i32,
	forbidden: [fm.MAX_N]u64,
}

costs :: proc(q: ^Instance) -> []i32 { return q.cost[:q.n * q.n] }

// Random: costs from 0 to 999. Grid: walking distance between random cells of a 12 by 12 board, so ties are common.
// Sparse: as Random, but a row may use only about 8 columns, one of which keeps the problem solvable.
instance :: proc(q: ^Instance, world: World, n, number: int) {
	r := seed(1, int(world), n, number)
	q.n = n
	q.forbidden = 0
	switch world {
	case .Random, .Sparse:
		for &c in costs(q) { c = i32(below(&r, 1000)) }
	case .Grid:
		at, to: [fm.MAX_N][2]int
		for i in 0..<n {
			at[i] = {below(&r, 12), below(&r, 12)}
			to[i] = {below(&r, 12), below(&r, 12)}
		}
		walks(q, at[:n], to[:n])
	}
	if world == .Sparse {
		planted: [fm.MAX_N]int
		shuffle(&r, planted[:n])
		for i in 0..<n {
			allowed := fm.bit(planted[i])
			for _ in 0..<7 { allowed |= fm.bit(below(&r, n)) }
			q.forbidden[i] = fm.low_mask(n) &~ allowed
		}
	}
}

shuffle :: proc(r: ^Rng, p: []int) {
	for &x, i in p { x = i }
	for i := len(p) - 1; i > 0; i -= 1 {
		j := below(r, i + 1)
		p[i], p[j] = p[j], p[i]
	}
}

walks :: proc(q: ^Instance, at, to: [][2]int) {
	for a, i in at { for b, j in to { q.cost[i * q.n + j] = i32(abs(a.x - b.x) + abs(a.y - b.y)) } }
}

MOVING_N :: 32
TICKS    :: 64
SHOCK    :: 32

// 32 walkers and 32 goals in a square of 1,000 by 1,000. All of them drift by up to 2 in each direction per tick; at
// tick 32 every walker is put somewhere else.
Moving :: struct {
	r:      Rng,
	tick:   int,
	at, to: [MOVING_N][2]int,
}

moving_begin :: proc(number: int) -> (w: Moving) {
	w.r = seed(2, number)
	for &p in w.at { p = {below(&w.r, 1000), below(&w.r, 1000)} }
	for &p in w.to { p = {below(&w.r, 1000), below(&w.r, 1000)} }
	return w
}

// Writes the costs of this tick, then moves on.
moving_tick :: proc(w: ^Moving, q: ^Instance, drift := 2) {
	if w.tick == SHOCK { for &p in w.at { p = {below(&w.r, 1000), below(&w.r, 1000)} } }
	q.n = MOVING_N
	q.forbidden = 0
	walks(q, w.at[:], w.to[:])
	for group in ([2]^[MOVING_N][2]int{&w.at, &w.to}) {
		for &p in group { for &x in p { x = clamp(x + between(&w.r, -drift, drift), 0, 999) } }
	}
	w.tick += 1
}

// Splits a total into parts at random cuts.
split :: proc(r: ^Rng, total: int, parts: []i64) {
	k := len(parts)
	cuts: [fm.MAX_N + 1]int
	cuts[k] = total
	for i in 1..<k {
		x := below(r, total + 1)
		j := i
		for ; j > 1 && cuts[j - 1] > x; j -= 1 { cuts[j] = cuts[j - 1] }
		cuts[j] = x
	}
	for &p, i in parts { p = i64(cuts[i + 1] - cuts[i]) }
}

package napkin

// What a cell of the sweep is, and the reference of all four games on the processor. The shaders play the same games with the
// same numbers; the results must agree world by world.

Game :: enum u32 {
	WIRING,
	ECHO,
	HEAL,
	LIAR,
}

Cell :: struct {
	game: Game,
	f:    [6]u32, // levels of the factors
}

LEVELS := [Game][6]u32 {
	.WIRING = {3, 3, 2, 2, 4, 3}, // size, wiring, m, function, noise, samples
	.ECHO = {3, 2, 2, 4, 3, 1}, // cycle, unit, time, noise, samples
	.HEAL = {2, 4, 7, 4, 1, 1}, // law, bits, lost, wrong
	.LIAR = {5, 2, 2, 1, 1, 1}, // signs, placed or random, sign unknown or known
}

LANES := [3]u32{7, 8, 13}
SEES := [3]u32{3, 4, 4}
UNITS := [3]u32{7, 14, 13}
SAMPLE_WORDS := [3]u32{1, 4, 8} // of 64
CYCLE := [3]u32{7, 13, 21}
STEPS := [3]u32{3, 4, 5}
RULER := [3][5]u32{{0, 1, 3, 0, 0}, {0, 1, 3, 9, 0}, {0, 1, 4, 14, 16}}
BITS := [4]u32{1, 2, 4, 8}

pack :: proc "contextless" (c: Cell) -> (v: u32) {
	for f, i in c.f { v |= f << uint(4 * i) }
	return
}

cells_of :: proc "contextless" (g: Game) -> (n: int) {
	n = 1
	for l in LEVELS[g] { n *= int(l) }
	return
}

// Cell number `i` of a game, the last factor fastest.
cell_at :: proc "contextless" (g: Game, i: int) -> (c: Cell) {
	c.game = g
	left := i
	for k := 5; k >= 0; k -= 1 { l := int(LEVELS[g][k]); c.f[k] = u32(left % l); left /= l }
	return
}

// Lanes of each unit as bits; zero for a wiring that is drawn anew in every world.
wire :: proc "contextless" (size, wiring: u32) -> (units: [14]u32) {
	if wiring == 2 { return }
	v, k := LANES[size], SEES[size]
	if size == 1 && wiring == 0 { // all fours that add up to nothing: every three lanes in exactly one
		n := 0
		for m in u32(0) ..< 256 {
			sum, many := u32(0), u32(0)
			for l in u32(0) ..< 8 { if m >> l & 1 != 0 { sum ~= l; many += 1 } }
			if many == 4 && sum == 0 { units[n] = m; n += 1 }
		}
		return
	}
	for u in 0 ..< UNITS[size] {
		for s in 0 ..< k {
			step := s if wiring == 1 else RULER[0][s] if size == 0 else RULER[1][s]
			units[u] |= 1 << ((u + step) % v)
		}
	}
	return
}

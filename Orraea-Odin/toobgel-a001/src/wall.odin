// ToobGel. One idea: a tube is a line wound up into a helix, and everything it does is a law that is the same at every dimer. Only the
// kind of number changes: bits for the wall, numbers modulo a prime for the wave, amounts for the goo, waiting times for the scent.
//
// The wall. Thirteen strands with a seam of three rows are one single line: number the dimers so that a step up is +13 and a step to the
// side is +3, modulo 13 * ROWS. The seam is then no special case, because 13 steps to the side are 3 steps up.
package toobgel

import "core:math/bits"

STRANDS :: 13
SEAM :: 3
ROWS :: 315
DIMERS :: STRANDS * ROWS // 4,095 = 2^12 - 1
WORDS :: 64

// A dimer has two halves. That is what makes the tube reversible: the new first half is any sum of first halves plus the old second half,
// the new second half is the old first one. Nothing is lost, whatever the sum is.
Half :: [WORDS]u64
Wall :: struct {a, b: Half}

dimer_at :: proc "contextless" (strand, row: int) -> int { return (strand * SEAM + row * STRANDS) %% DIMERS }
place_of :: proc "contextless" (dimer: int) -> (strand, row: int) { // strand * 3 = dimer modulo 13
	strand = dimer * 9 % STRANDS // 9 * 3 = 27 = 1
	return strand, (dimer - strand * SEAM + DIMERS) / STRANDS % ROWS
}

get :: #force_inline proc "contextless" (h: ^Half, i: int) -> bool { return h[i >> 6] >> uint(i & 63) & 1 != 0 }
flip :: #force_inline proc "contextless" (h: ^Half, i: int) { h[i >> 6] ~= 1 << uint(i & 63) }

// Sum of the four neighbours: up, down, left, right.
@(private)
neighbours :: proc "contextless" (h: ^Half, out: ^Half) {
	e: [WORDS + 2]u64 = --- // the ring laid out flat, with a little of the other end on both sides
	for w, i in h { e[i + 1] = w }
	e[0] = h[62] >> 63 | h[63] << 1
	e[64] = h[63] | h[0] << 63
	e[65] = h[0] >> 1 | h[1] << 63
	for i in 1 ..= WORDS {
		out[i - 1] = (e[i] << 3 | e[i - 1] >> 61) ~ (e[i] >> 3 | e[i + 1] << 61) ~ (e[i] << 13 | e[i - 1] >> 51) ~ (e[i] >> 13 | e[i + 1] << 51)
	}
	out[63] &= 1 << 63 - 1
}
// One tick of life: new = up + down + left + right + what it was one tick ago.
tick :: proc "contextless" (w: ^Wall) {
	n: Half = ---
	neighbours(&w.a, &n)
	for i in 0 ..< WORDS { w.a[i], w.b[i] = n[i] ~ w.b[i], w.a[i] }
}
tick_back :: proc "contextless" (w: ^Wall) {
	n: Half = ---
	neighbours(&w.b, &n)
	for i in 0 ..< WORDS { w.a[i], w.b[i] = w.b[i], n[i] ~ w.a[i] }
}
run :: proc "contextless" (w: ^Wall, ticks: int) {
	for _ in 0 ..< ticks { tick(w) }
	for _ in 0 ..< -ticks { tick_back(w) }
}

// The other law: the first halves all move one row up, the second halves one row down. Two crowds of 4,095 pass through each other.
carry :: proc "contextless" (w: ^Wall, rows: int) {
	turn(&w.a, rows * STRANDS)
	turn(&w.b, -rows * STRANDS)
}
@(private)
turn :: proc "contextless" (h: ^Half, by: int) {
	k := by %% DIMERS
	old := h^
	h^ = {}
	for w, i in old {
		at := (i * 64 + k) % DIMERS
		n := 63 if i == 63 else 64
		first := min(n, DIMERS - at) // bits before the end of the line
		put(h, at, w & low(first))
		if first < n { put(h, 0, w >> uint(first)) }
	}
	put :: proc "contextless" (h: ^Half, at: int, w: u64) {
		h[at >> 6] |= w << uint(at & 63)
		if at & 63 != 0 && at >> 6 < 63 { h[at >> 6 + 1] |= w >> uint(64 - at & 63) }
	}
	low :: proc "contextless" (n: int) -> u64 { return max(u64) if n >= 64 else 1 << uint(n) - 1 }
}

apart :: proc "contextless" (x, y: ^Wall) -> (n: int) {
	for i in 0 ..< WORDS { n += int(bits.count_ones(x.a[i] ~ y.a[i]) + bits.count_ones(x.b[i] ~ y.b[i])) }
	return
}

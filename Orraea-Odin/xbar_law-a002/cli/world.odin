// The observations and laws the gates run on, and the eight kinds of noise of act-law-a004.
package main

import xl "../src"

N :: 128

// The world of the owner's Pass II crucible: Python's random.Random(20261224), 128 draws of x0 in [-8, 8], then of x1,
// then of a context in [0, 16). The checker draws them again.
XS0 := [N]i32{
	-5, 4, 7, 8, 0, -8, 2, 8, -3, -8, -8, -2, -6, -1, 1, 1, 8, -2, -1, -4, 5, 2, -4, -4, 6, 8, -7, -4, 2, -7, -1, -3,
	2, 4, -6, -2, -5, -2, -6, 5, -7, -3, 8, 2, 7, 5, -6, -3, 0, -1, 7, -2, 5, 3, -4, -8, 5, 8, 0, -6, 2, 7, 7, 2,
	2, 0, 0, 2, -4, -8, 1, 8, -6, 3, -2, -2, 1, 2, -5, -6, -3, 7, -8, -2, -6, 7, 0, -6, 4, -4, 3, -7, 0, 7, 3, 8,
	5, 0, 4, 2, 4, -2, -5, 6, 1, 7, 8, 8, 8, 5, 6, 8, 7, 2, -3, -4, -6, 4, -2, 5, -6, -5, 2, -4, -1, 1, 5, -2,
}
XS1 := [N]i32{
	-5, 7, 7, -7, -2, 4, -3, 5, 3, -6, -2, -5, 7, -1, -8, 5, 1, -8, -6, 3, -2, -2, 6, 3, 3, -5, 1, -2, 2, -4, 4, 0,
	-4, 8, 6, 4, 8, -4, 2, -4, 6, -3, 3, 0, -6, 4, -5, -6, 0, 0, -4, -3, -6, 2, -3, 4, 3, 2, -5, 3, 2, -2, 1, -8,
	-5, -5, -4, 7, -3, -4, 3, -5, -4, -2, 0, 1, -4, 7, -4, -6, 8, 2, 1, 7, -7, 8, -6, -3, -3, 6, -2, 8, -8, 1, 7, -7,
	-7, 6, -6, -7, 2, 3, -4, 8, 4, -8, 5, -2, 4, -2, -5, -7, 4, 3, 4, 3, 4, -3, -4, -4, -7, -2, 1, -4, -3, -5, 8, 7,
}
CTXS := [N]u8{
	0, 10, 15, 0, 1, 4, 9, 15, 1, 15, 3, 0, 1, 10, 7, 12, 12, 6, 7, 5, 7, 15, 1, 3, 12, 14, 6, 11, 7, 6, 6, 12,
	8, 13, 3, 10, 14, 10, 6, 15, 4, 3, 9, 7, 12, 13, 1, 14, 11, 9, 10, 5, 12, 12, 5, 11, 7, 7, 12, 7, 14, 2, 3, 0,
	0, 15, 6, 3, 8, 5, 1, 3, 7, 2, 6, 10, 2, 3, 2, 3, 3, 15, 6, 10, 12, 0, 4, 1, 0, 14, 1, 10, 7, 14, 8, 0,
	12, 0, 6, 1, 13, 10, 14, 6, 9, 6, 0, 4, 11, 11, 4, 6, 13, 13, 7, 4, 5, 0, 0, 2, 9, 9, 8, 15, 12, 1, 1, 14,
}

DOM := xl.Interval_16{-8, 8}

c0 :: proc "contextless" (lo, m, b: i8) -> xl.Law_Atom {return {grammar = xl.GRAM_C0_HALFSPACE, lo = lo, m = m, b = b}}
c1 :: proc "contextless" (lo, hi, b: i8) -> xl.Law_Atom {return {grammar = xl.GRAM_C1_INTERVAL, lo = lo, hi = hi, b = b}}
c2 :: proc "contextless" (mask, parity: u8, m, b: i8) -> xl.Law_Atom {return {grammar = xl.GRAM_C2_PARITY, mask = mask, flag = parity, m = m, b = b}}
c3 :: proc "contextless" (lo, m: i8, shift: u8) -> xl.Law_Atom {return {grammar = xl.GRAM_C3_BILINEAR, lo = lo, m = m, flag = shift}}

F3, G3, H3, PAR, BIL, POS, NEG :: 0, 1, 2, 3, 4, 5, 6
BANK := [7]xl.Law_Atom{
	F3  = {grammar = xl.GRAM_C0_HALFSPACE, lo = -2, m = 2, b = 4},
	G3  = {grammar = xl.GRAM_C0_HALFSPACE, lo = 4, m = 2, b = -8},
	H3  = {grammar = xl.GRAM_C1_INTERVAL, lo = 4, hi = 29, b = 17},
	PAR = {grammar = xl.GRAM_C2_PARITY, mask = 0b1101, flag = 1, b = 11},
	BIL = {grammar = xl.GRAM_C3_BILINEAR, lo = -8, m = 1, flag = 1},
	POS = {grammar = xl.GRAM_C0_HALFSPACE, lo = -9, m = 3, b = 2},
	NEG = {grammar = xl.GRAM_C0_HALFSPACE, lo = -9, m = -3, b = -2}, // only in the tug-of-war bank
}

BNDS := [8]xl.Sub_Bnd_Atom{
	{grammar = xl.BND_B0_AXIS, p0 = 0, theta = 0},
	{grammar = xl.BND_B0_AXIS, p0 = 1, theta = 0},
	{grammar = xl.BND_B1_OBLIQUE, p0 = 1, p1 = 1, theta = 0},
	{grammar = xl.BND_B1_OBLIQUE, p0 = 1, p1 = -1, theta = 0},
	{grammar = xl.BND_B0_AXIS, p0 = 0, theta = -4},
	{grammar = xl.BND_B0_AXIS, p0 = 0, theta = 4},
	{grammar = xl.BND_B0_AXIS, p0 = 1, theta = -4},
	{grammar = xl.BND_B0_AXIS, p0 = 1, theta = 4},
}

Halves :: struct {
	a, b: [N / 2]int,
}
halves :: proc "contextless" () -> (h: Halves) {
	for i in 0 ..< N / 2 {h.a[i], h.b[i] = 2 * i, 2 * i + 1}
	return
}

world_pool :: proc "contextless" (p: ^xl.Shared_Pool, laws: []xl.Law_Atom) -> bool {
	return xl.build_shared_pool(p, laws, BNDS[:], XS0[:], XS1[:], CTXS[:], DOM, DOM)
}
values :: proc "contextless" (w: xl.Wiring) -> (y: [N]i32) {
	for i in 0 ..< N {y[i] = i32(xl.eval_wiring(w, BANK[:], BNDS[:], i64(XS0[i]), i64(XS1[i]), CTXS[i]))}
	return
}

// A counter through mix64.
Rng :: struct {
	s: u64,
}
next :: proc "contextless" (r: ^Rng) -> u64 {
	r.s += 0x9e3779b97f4a7c15
	return xl.mix64(r.s)
}
below :: proc "contextless" (r: ^Rng, n: int) -> int {return int((next(r) >> 32) * u64(n) >> 32)}
between :: proc "contextless" (r: ^Rng, lo, hi: i32) -> i32 {return lo + i32(below(r, int(hi - lo) + 1))}

Noise :: enum {
	TINY, // +-1
	RARE, // +-50 on one in ten, the rest exact
	BURST, // +-1, but +-25 in four of the sixteen contexts
	OFTEN, // +-50 on three in ten, the rest exact
	GROWS, // from 0 in the middle of x0 to +-8 at its ends
	BELL, // six times +-2 added: standard deviation 3.5
	WIDE, // +-8, all alike
	ONE_SIDE, // +-2, and +50 on two in ten, never -50
}

noise_of :: proc "contextless" (kind: Noise, seed: u64) -> (out: [N]i32) {
	r := Rng{seed}
	for &e, i in out {
		switch kind {
		case .TINY: e = between(&r, -1, 1)
		case .RARE: if below(&r, 10) == 0 {e = 50 if below(&r, 2) == 1 else -50}
		case .BURST: e = between(&r, -25, 25) if CTXS[i] & 3 == 1 else between(&r, -1, 1)
		case .OFTEN: if below(&r, 10) < 3 {e = 50 if below(&r, 2) == 1 else -50}
		case .GROWS:
			reach := i32(xl.abs64(i64(XS0[i])))
			e = between(&r, -reach, reach)
		case .BELL: for _ in 0 ..< 6 {e += between(&r, -2, 2)}
		case .WIDE: e = between(&r, -8, 8)
		case .ONE_SIDE:
			e = between(&r, -2, 2)
			if below(&r, 10) < 2 {e += 50}
		}
	}
	return
}

// The builder's own attack: every draw has fresh observations, a fresh bank of six random laws and a fresh target.
// The gates have one world and one bank; this asks whether what they show holds elsewhere.
package main

import xl "../src"
import "core:fmt"

N :: 128
Rng :: struct {
	s: u64,
}
next :: proc(r: ^Rng) -> u64 {
	r.s += 0x9e3779b97f4a7c15
	return xl.mix64(r.s)
}
below :: proc(r: ^Rng, n: int) -> int {return int((next(r) >> 32) * u64(n) >> 32)}
between :: proc(r: ^Rng, lo, hi: int) -> int {return lo + below(r, hi - lo + 1)}

any_law :: proc(r: ^Rng) -> (a: xl.Law_Atom) {
	a.grammar, a.var_idx = u8(below(r, 4)), u8(below(r, 2))
	a.lo = i8(between(r, -8, 4))
	a.hi = i8(int(a.lo) + between(r, 4, 20))
	a.m = i8(between(r, 1, 4) * (1 if below(r, 2) == 0 else -1))
	a.b = i8(between(r, 3, 20) * (1 if below(r, 2) == 0 else -1))
	switch a.grammar {
	case xl.GRAM_C0_HALFSPACE: a.flag = u8(below(r, 2))
	case xl.GRAM_C2_PARITY: a.flag, a.mask = u8(below(r, 2)), u8(between(r, 1, 15))
	case xl.GRAM_C3_BILINEAR: a.flag, a.var_idx = u8(below(r, 3)), 0
	}
	return
}

noise :: proc(r: ^Rng, kind: int, x0: i32, ctx: u8) -> i32 {
	switch kind {
	case 0: return i32(between(r, -1, 1))
	case 1: return i32(between(r, 0, 1) * 100 - 50) if below(r, 10) == 0 else 0
	case 2: return i32(between(r, -25, 25)) if ctx & 3 == 1 else i32(between(r, -1, 1))
	case 3: return i32(between(r, 0, 1) * 100 - 50) if below(r, 10) < 3 else 0
	case 4: return i32(between(r, -int(abs(x0)), int(abs(x0))))
	case 5: return i32(between(r, -2, 2) + between(r, -2, 2) + between(r, -2, 2) + between(r, -2, 2) + between(r, -2, 2) + between(r, -2, 2))
	case 6: return i32(between(r, -8, 8))
	}
	return i32(between(r, -2, 2)) + (50 if below(r, 10) < 2 else 0)
}
NAMES := [8]string{"TINY", "RARE", "BURST", "OFTEN", "GROWS", "BELL", "WIDE", "ONE_SIDE"}
KINDS := [6]xl.Comp_Kind{.COMP_SINGLE, .COMP_ADD, .COMP_CHAIN2, .COMP_MODULATE, .COMP_SWITCH, .COMP_CHAIN3}

Draw :: struct {
	pool:     xl.Shared_Pool,
	x0, x1:   [N]i32,
	c:        [N]u8,
	y, e:     [N]i32,
	a, b:     [N / 2]int,
	bnds:     [8]xl.Sub_Bnd_Atom,
}
fresh :: proc(r: ^Rng, d: ^Draw) {
	for {
		laws: [6]xl.Law_Atom
		for &a in laws {a = any_law(r)}
		for i in 0 ..< N {d.x0[i], d.x1[i], d.c[i] = i32(between(r, -8, 8)), i32(between(r, -8, 8)), u8(below(r, 16))}
		if xl.build_shared_pool(&d.pool, laws[:], d.bnds[:], d.x0[:], d.x1[:], d.c[:], {-8, 8}, {-8, 8}) {return}
	}
}

main :: proc() {
	d := new(Draw)
	defer free(d)
	for i in 0 ..< N / 2 {d.a[i], d.b[i] = 2 * i, 2 * i + 1}
	d.bnds = {
		{grammar = xl.BND_B0_AXIS, p0 = 0}, {grammar = xl.BND_B0_AXIS, p0 = 1}, {grammar = xl.BND_B1_OBLIQUE, p0 = 1, p1 = 1}, {grammar = xl.BND_B1_OBLIQUE, p0 = 1, p1 = -1},
		{grammar = xl.BND_B0_AXIS, theta = -4}, {grammar = xl.BND_B0_AXIS, theta = 4}, {grammar = xl.BND_B0_AXIS, p0 = 1, theta = -4}, {grammar = xl.BND_B0_AXIS, p0 = 1, theta = 4},
	}
	drift := 0
	put :: proc(d: ^Draw, budget: u8, drift: ^int) -> xl.Composition {
		c := xl.compile_from_pool(&d.pool, d.y[:], d.a[:], d.b[:], budget, 0, d.e[:])
		for i in 0 ..< N {drift^ += int(xl.eval_wiring(c.wiring, d.pool.laws[:6], d.bnds[:], i64(d.x0[i]), i64(d.x1[i]), d.c[i]) + i64(d.e[i]) != i64(d.y[i]))}
		return c
	}

	DRAWS :: 1500
	r := Rng{9_100_001}
	total := 0
	for name, k in NAMES {
		wrong := 0
		for _ in 0 ..< DRAWS {
			fresh(&r, d)
			for i in 0 ..< N {d.y[i] = noise(&r, k, d.x0[i], d.c[i])}
			wrong += int(put(d, 6, &drift).kind != .COMP_ABSTAIN)
		}
		total += wrong
		fmt.printfln("NOISE_ONLY %-8s false compositions %d of %d", name, wrong, DRAWS)
	}
	fmt.printfln("NOISE_ONLY total %d of %d", total, 8 * DRAWS)

	// Without noise. "exact": nothing left on the observations. "elsewhere": exact there, yet different from the target
	// somewhere on the whole grid of 17 x 17 x 16 inputs. "partly": something cheaper was kept that leaves a residual.
	for kind in KINDS {
		exact, elsewhere, partly, few, abstained, dearer := 0, 0, 0, 0, 0, 0
		for _ in 0 ..< DRAWS {
			w: xl.Wiring
			for {
				fresh(&r, d)
				f, g := below(&r, 6), below(&r, 6)
				if f == g {continue}
				w = {kind, i8(f), i8(g), -1}
				if kind == .COMP_SINGLE {w.g = -1}
				if kind == .COMP_ADD && f > g {w.f, w.g = w.g, w.f}
				if kind == .COMP_SWITCH {w.h = i8(below(&r, 8))}
				if kind == .COMP_CHAIN3 {
					h := below(&r, 6)
					if h == f || h == g {continue}
					w.h = i8(h)
				}
				preds: [xl.MAX_N]i32
				if !xl.pool_preds(&d.pool, w, &preds) {continue}
				copy(d.y[:], preds[:N])
				active := 0
				for i in d.b {active += int(d.y[i] != 0)}
				if active >= 16 {break}
			}
			c := put(d, 6, &drift)
			if c.kind == .COMP_ABSTAIN {
				abstained += 1
			} else if c.resid_l1 != 0 {
				partly += 1
				apart := 0
				for i in d.b {apart += int(d.e[i] != 0)}
				few += int(apart < 6)
			} else {
				exact += 1
				dearer += int(c.cost > xl.COST_OF[kind])
				differs := false
				for x0 in i64(-8) ..= 8 {
					for x1 in i64(-8) ..= 8 {
						for ctx in u8(0) ..< 16 {differs ||= xl.eval_wiring(c.wiring, d.pool.laws[:6], d.bnds[:], x0, x1, ctx) != xl.eval_wiring(w, d.pool.laws[:6], d.bnds[:], x0, x1, ctx)}
					}
				}
				elsewhere += int(differs)
			}
		}
		fmt.printfln("NO_NOISE %-13v exact %4d (elsewhere wrong %3d, dearer than the target %d)  partly %3d (%3d differ at under six of half B)  abstained %3d  of %d", kind, exact, elsewhere, dearer, partly, few, abstained, DRAWS)
	}
	fmt.printfln("DRIFT %d", drift)
}

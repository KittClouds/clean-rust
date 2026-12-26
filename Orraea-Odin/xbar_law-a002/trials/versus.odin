// a001 and this version on the same draws: fresh observations, a fresh bank of six random laws, a fresh target and noise.
// versus SEED DRAWS
// "Right" is equal to the target without its noise on every one of the 17 x 17 x 16 inputs.
// Ends with 1 unless, as fixed before the sealed seeds were drawn: nothing noise-free is spoiled and 99 in 100 are right;
// under every noise at least as many are right as before; at most 1 noisy case in 1,000 is spoiled; and with strangers in
// the target the changed answers are nearer the truth at least three times as often as farther, under every noise.
package main

import xl "../src"
import old "old:src"
import "core:fmt"
import "core:os"
import "core:strconv"

N :: #config(N, 128) // observations; 32, 64 and 256 were tried after the rule was fixed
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
	was:      old.Shared_Pool,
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
		if xl.build_shared_pool(&d.pool, laws[:], d.bnds[:], d.x0[:], d.x1[:], d.c[:], {-8, 8}, {-8, 8}) {
			_ = old.build_shared_pool(&d.was, transmute([]old.Law_Atom)laws[:], transmute([]old.Sub_Bnd_Atom)d.bnds[:], d.x0[:], d.x1[:], d.c[:], {-8, 8}, {-8, 8})
			return
		}
	}
}

// A target of one kind that speaks on at least an eighth as many points of half B as there are observations; its values go to d.y.
target :: proc(r: ^Rng, d: ^Draw, kind: xl.Comp_Kind) -> xl.Wiring {
	for {
		fresh(r, d)
		f, g := below(r, 6), below(r, 6)
		if f == g {continue}
		w := xl.Wiring{kind, i8(f), i8(g), -1}
		if kind == .COMP_SINGLE {w.g = -1}
		if kind == .COMP_ADD && f > g {w.f, w.g = w.g, w.f}
		if kind == .COMP_SWITCH {w.h = i8(below(r, 8))}
		if kind == .COMP_CHAIN3 {
			h := below(r, 6)
			if h == f || h == g {continue}
			w.h = i8(h)
		}
		preds: [xl.MAX_N]i32
		if !xl.pool_preds(&d.pool, w, &preds) {continue}
		copy(d.y[:], preds[:N])
		active := 0
		for i in d.b {active += int(d.y[i] != 0)}
		if active >= N >> 3 {return w}
	}
}

main :: proc() {
	seed, _ := strconv.parse_int(os.args[1])
	draws, _ := strconv.parse_int(os.args[2])
	d := new(Draw)
	defer free(d)
	for i in 0 ..< N / 2 {d.a[i], d.b[i] = 2 * i, 2 * i + 1}
	d.bnds = {
		{grammar = xl.BND_B0_AXIS, p0 = 0}, {grammar = xl.BND_B0_AXIS, p0 = 1}, {grammar = xl.BND_B1_OBLIQUE, p0 = 1, p1 = 1}, {grammar = xl.BND_B1_OBLIQUE, p0 = 1, p1 = -1},
		{grammar = xl.BND_B0_AXIS, theta = -4}, {grammar = xl.BND_B0_AXIS, theta = 4}, {grammar = xl.BND_B0_AXIS, p0 = 1, theta = -4}, {grammar = xl.BND_B0_AXIS, p0 = 1, theta = 4},
	}
	same :: proc(d: ^Draw, u, w: xl.Wiring) -> bool {
		if u == w {return true}
		for x0 in i64(-8) ..= 8 {
			for x1 in i64(-8) ..= 8 {
				for ctx in u8(0) ..< 16 {
					if xl.eval_wiring(u, d.pool.laws[:6], d.bnds[:], x0, x1, ctx) != xl.eval_wiring(w, d.pool.laws[:6], d.bnds[:], x0, x1, ctx) {return false}
				}
			}
		}
		return true
	}
	total: [8]int
	broken := 0
	for k in -1 ..< 8 {
		r := Rng{u64(seed * 1000 + k + 1)}
		sum: [8]int // cases, right before, right now, repaired, spoiled, too dear before, too dear now, unexplained now
		per: [6][2]int
		for kind, kn in KINDS {
			for _ in 0 ..< draws {
				w := target(&r, d, kind)
				if k >= 0 {for i in 0 ..< N {d.y[i] += noise(&r, k, d.x0[i], d.c[i])}}
				c0 := old.compile_from_pool(&d.was, d.y[:], d.a[:], d.b[:], 6, 0, d.e[:])
				w0 := transmute(xl.Wiring)c0.wiring
				c1 := xl.compile_from_pool(&d.pool, d.y[:], d.a[:], d.b[:], 6, 0, d.e[:])
				was, now := same(d, w0, w), same(d, c1.wiring, w)
				per[kn] += {int(was), int(now)}
				sum += {1, int(was), int(now), int(now && !was), int(was && !now), int(!was && c0.cost > xl.COST_OF[kind]), int(!now && c1.cost > xl.COST_OF[kind]), int(c1.kind == .COMP_ABSTAIN)}
			}
		}
		if k < 0 {broken += int(sum[4] > 0 || sum[2] * 100 < sum[0] * 99)} else {total += sum}
		broken += int(sum[2] < sum[1])
		fmt.printfln("%-8s of %d: right %d -> %d, repaired %d, spoiled %d, too dear %d -> %d, abstained %d | by kind %v", "NONE" if k < 0 else NAMES[k], sum[0], sum[1], sum[2], sum[3], sum[4], sum[5], sum[6], sum[7], per)
	}
	fmt.printfln("NOISY of %d: right %d -> %d, repaired %d, spoiled %d, too dear %d -> %d, abstained %d", total[0], total[1], total[2], total[3], total[4], total[5], total[6], total[7])
	broken += int(total[4] * 1000 > total[0])

	// The same with one law of the target swapped for a stranger the bank does not hold, so that nothing offered is right.
	// Judged by the distance from the noise-free target over all 17 x 17 x 16 inputs.
	for k in -1 ..< 8 {
		r := Rng{u64(seed * 1000 + 100 + k + 1)}
		n, changed, nearer, farther := 0, 0, 0, 0
		off_was, off_now := i64(0), i64(0)
		for kind in KINDS {
			for _ in 0 ..< draws {
				w := target(&r, d, kind)
				laws := d.pool.laws
				laws[w.f if w.g < 0 || below(&r, 2) == 0 else w.g] = any_law(&r)
				for i in 0 ..< N {d.y[i] = i32(xl.eval_wiring(w, laws[:6], d.bnds[:], i64(d.x0[i]), i64(d.x1[i]), d.c[i])) + (noise(&r, k, d.x0[i], d.c[i]) if k >= 0 else 0)}
				w0 := transmute(xl.Wiring)old.compile_from_pool(&d.was, d.y[:], d.a[:], d.b[:], 6, 0, d.e[:]).wiring
				w1 := xl.compile_from_pool(&d.pool, d.y[:], d.a[:], d.b[:], 6, 0, d.e[:]).wiring
				n += 1
				if w0 == w1 {continue}
				e0, e1 := i64(0), i64(0)
				for x0 in i64(-8) ..= 8 {
					for x1 in i64(-8) ..= 8 {
						for ctx in u8(0) ..< 16 {
							truth := xl.eval_wiring(w, laws[:6], d.bnds[:], x0, x1, ctx)
							e0 += xl.abs64(truth - xl.eval_wiring(w0, d.pool.laws[:6], d.bnds[:], x0, x1, ctx))
							e1 += xl.abs64(truth - xl.eval_wiring(w1, d.pool.laws[:6], d.bnds[:], x0, x1, ctx))
						}
					}
				}
				changed += 1
				nearer += int(e1 < e0)
				farther += int(e1 > e0)
				off_was += e0
				off_now += e1
			}
		}
		fmt.printfln("STRANGER %-8s of %d: changed %d, nearer the truth %d, farther %d, distance where changed %d -> %d", "NONE" if k < 0 else NAMES[k], n, changed, nearer, farther, off_was, off_now)
		broken += int(nearer < 3 * farther)
	}
	fmt.printfln("VERSUS seed %d bars broken %d", seed, broken)
	if broken != 0 {os.exit(1)}
}

// Attempts to break what the gates report: drawn laws instead of the nine chosen ones, much more noise,
// other oblique ramps, and the two approximate fitters against exhaustive search.
package main

import al "../src"
import "core:fmt"
import "core:os"

E: al.Ecology
obs: [al.CAP]al.Obs

nz :: proc(r: ^al.Rng, n: i32) -> i32 {
	v := al.between(r, 1, n)
	return -v if al.below(r, 2) == 1 else v
}

draw_law :: proc(r: ^al.Rng, g: int) -> al.Law_Atom {
	v := al.below(r, 2)
	switch g {
	case 0: return al.c0(v, al.below(r, 2), al.between(r, -8, 8), nz(r, 8), al.between(r, -20, 20))
	case 1:
		lo := al.between(r, -14, 4)
		return al.c1(v, lo, lo + al.between(r, 6, 12), nz(r, 30))
	case 2: return al.c2(v, al.below(r, 2), u8(al.between(r, 1, 15)), nz(r, 8), al.between(r, -20, 20))
	}
	return al.c3(al.between(r, -8, 8), nz(r, 16), al.below(r, 4))
}

// 1 when laws + residual leave nothing and the laws agree with the world on every input.
solve :: proc(w: ^al.World) -> (exact: bool, left: i64) {
	E = {}
	al.observe(&E, obs[:])
	al.learn(&E)
	al.re_equilibrate_laws(&E)
	al.shelter_failed(&E)
	left = al.resid_l1(&E)
	for x0 in i32(-16) ..= 15 {
		for x1 in i32(-16) ..= 15 {
			for ctx in 0 ..< 16 {
				o := al.Obs{x = {x0, x1}, ctx = u8(ctx)}
				got := i32(0)
				for k in 0 ..< E.n_active {
					v, _ := al.eval_law(E.active[k], o)
					got += v
				}
				if got != al.truth_of(w, o) {return false, left}
			}
		}
	}
	return true, left
}

main :: proc() {
	part := os.args[1] if len(os.args) > 1 else ""
	r := al.Rng{0x5eed}
	switch part {
	case "single":
		for g, name in ([4]string{"C0", "C1", "C2", "C3"}) {
			ok, zero := 0, 0
			for s in 0 ..< 200 {
				w := al.World{laws = {0 = draw_law(&r, name)}, n_law = 1}
				al.fill_world(&w, u64(s) * 7919 + u64(name), &obs)
				exact, left := solve(&w)
				ok += int(exact)
				zero += int(left == 0)
			}
			fmt.printfln("one drawn %s law: exact on all inputs %d/200, residual zero %d/200", g, ok, zero)
		}
	case "pairs", "triples":
		n := 2 if part == "pairs" else 3
		ok, zero, total := 0, 0, 200
		share := i64(0)
		for s in 0 ..< total {
			w := al.World{n_law = n}
			for k in 0 ..< n {w.laws[k] = draw_law(&r, al.below(&r, 4))}
			al.fill_world(&w, u64(s) * 104729 + u64(n), &obs)
			y := i64(0)
			for o in obs {y += i64(al.abs32(o.y))}
			exact, left := solve(&w)
			ok += int(exact)
			zero += int(left == 0)
			share += 1000 * left / max(y, 1)
		}
		fmt.printfln("%d drawn laws added: exact on all inputs %d/%d, residual zero %d/%d, mean share left %d per mille", n, ok, total, zero, total, share / i64(total))
	case "noise":
		births, worlds := 0, 0
		for s in 0 ..< 2000 {
			al.fill_pure_noise(50_000 + u64(s), s & 1 == 1, &obs)
			E = {}
			al.observe(&E, obs[:])
			b, _ := al.learn(&E)
			births += b
			worlds += int(b > 0)
		}
		fmt.printfln("pure noise, 2000 seeds: %d laws born in %d of them", births, worlds)
		// Two values only, and sparse spikes.
		for kind in 0 ..< 2 {
			births = 0
			for s in 0 ..< 500 {
				q := al.Rng{90_000 + u64(s)}
				for &o in obs {
					o = al.random_obs(&q)
					o.y = i32(al.below(&q, 2))
					if kind == 1 {o.y = 40 if al.below(&q, 16) == 0 else 0}
				}
				E = {}
				al.observe(&E, obs[:])
				b, _ := al.learn(&E)
				births += b
			}
			fmt.printfln("%s noise, 500 seeds: %d laws born", "coin" if kind == 0 else "spike", births)
		}
	case "noisy":
		w := al.world(4)
		ok, two, worst := 0, 0, i64(0)
		for s in 0 ..< 500 {
			floor := al.fill_noisy(&w, 70_000 + u64(s), &obs)
			E = {}
			al.observe(&E, obs[:])
			al.learn(&E)
			al.re_equilibrate_laws(&E)
			al.shelter_failed(&E)
			over := al.resid_l1(&E) - floor
			ok += int(over <= 64)
			two += int(E.n_active == 2)
			worst = max(worst, over)
		}
		fmt.printfln("noisy composite, 500 seeds: within floor + 64 in %d, two laws in %d, worst excess %d", ok, two, worst)
	case "oblique":
		for slope in ([]i32{1, 3, 10}) {
			for kind in 0 ..< 3 {
				with := 0
				for s in 0 ..< 200 {
					q := al.Rng{1000 + u64(s)}
					for &o in obs {
						o = al.random_obs(&q)
						switch kind {
						case 0: o.y = slope * max(0, o.x[0] + o.x[1])
						case 1: o.y = slope * (o.x[0] + o.x[1])
						case 2: o.y = slope * max(0, o.x[0] - o.x[1] - 4)
						}
					}
					E = {}
					al.observe(&E, obs[:])
					b, _ := al.learn(&E)
					with += int(b > 0)
					assert(al.verify_conservation(&E) == 0)
				}
				fmt.printfln("oblique kind %d slope %d: a law was kept in %d of 200 seeds", kind, slope, with)
			}
		}
	case "seeds":
		silu, stripes := 0, 0
		for s in 0 ..< 200 {
			for kind in ([2]al.Boundary{.SILU, .OBLIQUE_STRIPES}) {
				al.fill_boundary(kind, 2000 + u64(s), &obs)
				E = {}
				al.observe(&E, obs[:])
				y := al.resid_l1(&E)
				al.learn(&E)
				left := al.resid_l1(&E)
				if kind == .SILU {silu += int(left > 0 && left << 1 < y)} else {stripes += int(E.n_active == 0)}
			}
		}
		fmt.printfln("SiLU more than half explained with a rest: %d/200; stripes left alone: %d/200", silu, stripes)
		tables, total := 0, 200
		l: al.Ledger
		for _ in 0 ..< total {
			// Two drawn laws with supports apart and wide, as a table.
			split := al.between(&r, -6, 6)
			a := al.c0(0, 0, split + 4, nz(&r, 8), al.between(&r, -20, 20))
			b := al.c1(0, -30, split - 2, nz(&r, 30))
			t: [al.TABLE]i16
			for &v, i in t {
				o := al.Obs{x = {i32(i) - 32, 0}}
				ga, _ := al.eval_law(a, o)
				gb, _ := al.eval_law(b, o)
				v = i16(ga + gb)
			}
			E = {}
			_, ok, _ := al.transmute_table(&E, &l, &t)
			tables += int(ok)
		}
		fmt.printfln("drawn two-law tables turned into two laws: %d/%d", tables, total)
		woke := 0
		for s in 0 ..< 200 {
			wa := al.World{laws = {0 = draw_law(&r, al.below(&r, 4))}, n_law = 1}
			wb := al.World{laws = {0 = draw_law(&r, al.below(&r, 4))}, n_law = 1}
			E = {}
			good := true
			for wi, n in ([3]al.World{wa, wb, wa}) {
				w := wi
				al.fill_world(&w, u64(s * 3 + n) + 9000, &obs)
				_, _, born, woken := al.step_regime(&E, &l, obs[:])
				good &= al.resid_l1(&E) == 0 && al.verify_conservation(&E) == 0
				if n == 2 {good &= born == 0 && woken == 1}
			}
			woke += int(good)
		}
		fmt.printfln("drawn regimes A, B, A: exact and woken without a new law %d/200", woke)
	case "fitters":
		x, y, xc, rr: [64]i32
		worse, total := 0, 4000
		gap := i64(0)
		for t in 0 ..< total {
			m, b := al.between(&r, -12, 12), al.between(&r, -30, 30)
			lo := al.between(&r, -16, 0)
			n := int(al.between(&r, 8, 64))
			for i in 0 ..< n {
				x[i] = al.between(&r, lo, lo + 15)
				y[i] = m * x[i] + b + al.between(&r, -6, 6)
				if al.below(&r, 8) == 0 {y[i] += nz(&r, 60)}
			}
			fm, fb := al.fit_l1_affine_zero_div(x[:n], y[:n], xc[:n], rr[:n])
			got, best := i64(0), max(i64)
			for i in 0 ..< n {got += i64(al.abs32(y[i] - fm * x[i] - fb))}
			for cm in i32(-32) ..= 32 {
				for i in 0 ..< n {rr[i] = y[i] - cm * x[i]}
				med := al.median_int_sorted(rr[:n])
				l := i64(0)
				for i in 0 ..< n {l += i64(al.abs32(y[i] - cm * x[i] - med))}
				best = min(best, l)
			}
			worse += int(got > best)
			gap = max(gap, 1000 * (got - best) / max(best, 1))
			_ = t
		}
		fmt.printfln("affine descent against exhaustive search: worse in %d of %d fits, largest excess %d per mille", worse, total, gap)
		worse = 0
		for _ in 0 ..< total {
			m, sh := al.between(&r, -16, 16), u32(al.below(&r, 4))
			n := int(al.between(&r, 8, 64))
			for i in 0 ..< n {
				x[i] = al.between(&r, -16, 15) * al.between(&r, -3, 3)
				y[i] = ((m * x[i]) >> sh) + al.between(&r, -3, 3)
			}
			fm, fs := al.fit_l1_bilinear_scale_zero_div(x[:n], y[:n])
			best := max(i64)
			for s in u32(0) ..< 4 {
				for cm in i32(-16) ..= 16 {best = min(best, al.l1_bilinear(x[:n], y[:n], cm, s))}
			}
			worse += int(al.l1_bilinear(x[:n], y[:n], fm, fs) > best)
		}
		fmt.printfln("bilinear search against exhaustive search: worse in %d of %d fits", worse, total)
	}
}

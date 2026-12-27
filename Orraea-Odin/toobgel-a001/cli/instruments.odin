package main

import tg "../src"
import tb "../../tubulina/src"
import tb2 "../../tubulina-v2/src"
import "core:fmt"
import "core:time"

random_wall :: proc(d: ^Dice) -> (w: tg.Wall) { for i in 0 ..< tg.WORDS { w.a[i], w.b[i] = roll(d), roll(d) }; w.a[63] &= 1 << 63 - 1; w.b[63] &= 1 << 63 - 1; return }

// Every tool on its own, beside the sealed parents where they have the same tool.
instruments :: proc() {
	d := Dice{72000000}
	{ // one flip at every place of the wall, noticed any time later
		good := 0
		for i in 0 ..< 2 * tg.DIMERS {
			w := random_wall(&d)
			s, clean := tg.shadow_of(&w), w
			ago := below(&d, 512) if i % 16 != 0 else below(&d, 4096)
			tg.flip(&w.a if i < tg.DIMERS else &w.b, i % tg.DIMERS)
			tg.run(&w, ago); tg.run(&clean, ago)
			for _ in 0 ..< ago { tg.shadow_tick(&s) }
			good += int(tg.heal(&w, &s).verdict == .ONE && w == clean)
		}
		fmt.printfln("one flip healed %d of %d", good, 2 * tg.DIMERS)
	}
	for n in 2 ..= 5 { for same in ([]bool{true, false}) {
		good, refused, spoiled := 0, 0, 0
		for try in 0 ..< 1000 {
			w := random_wall(&d)
			s, clean := tg.shadow_of(&w), w
			when_: [5]int
			first := below(&d, tg.DIMERS) // some of them a third of the line apart: the hardest
			for &t in when_[:n] { t = 0 if same else below(&d, 60) }
			for t in 0 ..< 60 {
				for x, k in when_[:n] { if x == t { i := (first + k * 1365) % tg.DIMERS if k < 1 + try % 3 && k < 3 else below(&d, tg.DIMERS / 8) * 8 + k; tg.flip(&w.a if below(&d, 2) == 0 else &w.b, i) } }
				tg.tick(&w); tg.tick(&clean); tg.shadow_tick(&s)
			}
			hurt := w
			v := tg.heal(&w, &s).verdict
			if w == clean { good += 1 } else if v == .LOST && w == hurt { refused += 1 } else { spoiled += 1 }
		}
		fmt.printfln("%d flips %s: healed %d refused %d made worse %d of 1000", n, "at one tick" if same else "at any ticks", good, refused, spoiled)
	} }
	for r in 0 ..< 8 {
		w := tg.drop_in(6)
		whole := true
		for _ in 0 ..< 100000 { tg.wave_step(&w, r) }
		whole = tg.wave_size(&w) == 1
		for _ in 0 ..< 100000 { tg.wave_back(&w, r) }
		p, q := tb.ring_even(6), tb.ring_even(6)
		a, b := 0, 0
		for tb.ring13_walk_step_checked(&p, r) == .OK_EXACT { a += 1 }
		for a_step := true; a_step; { a_step = tb2.long_step(&q, r) == .OK_EXACT; b += int(a_step) }
		fmt.printfln("walk seam %d: toobgel 100000 steps whole %v and back %v, a001 %d, v2 %d", r, whole, w == tg.drop_in(6), a, b)
	}
	{
		good := 0
		for n in 0 ..< 2000 {
			keys := tg.wave_keys(n & 7)
			w := tg.drop_in(below(&d, 13))
			for _ in 0 ..< 20 { tg.wave_step(&w, n & 7) }
			s, clean, ago := tg.wave_shadow(&w, &keys), w, below(&d, 60)
			i := below(&d, 13)
			(&w.left[i] if below(&d, 2) == 0 else &w.right[i])^ = {roll(&d) >> 4, roll(&d) >> 4}
			for _ in 0 ..< ago { tg.wave_step(&w, n & 7); tg.wave_step(&clean, n & 7); tg.wave_shadow_step(&s, &keys) }
			_, _, ok := tg.wave_heal(&w, &s, &keys, 60)
			good += int(ok && w == clean)
		}
		fmt.printfln("waves healed %d of 2000", good)
	}
	{
		right, lost := 0, 0
		for r in 0 ..< 8 { right += int(tg.address(r, false) == r & 3); lost += int(tg.address(r, true) == -1) }
		fmt.printfln("addresses right %d of 8, lost phase noticed %d of 8", right, lost)
	}
	for q in ([][2]int{{15, 0}, {15, 1}, {15, 2}, {15, 5}, {5, 15}, {30, 0}, {0, 15}}) {
		fmt.printf("memory loss %d gain %d, wrong bits per million:", q[0], q[1])
		for n in 1 ..= 5 { k := tg.best_need(q[0], q[1], n); x := tg.wrong_bit(q[0], q[1], n, k); all := u128(2); for _ in 0 ..< n { all *= 100 }; fmt.printf(" %d of %d %d", k, n, x * 1000000 / all) }
		fmt.printfln(" | v2 three copies any %d vote %d", tb2.bit_error_3(i64(q[0]), i64(q[1]), true), tb2.bit_error_3(i64(q[0]), i64(q[1]), false))
	}
	for pump in ([]i64{0, 1, 2, 4, 8, 16, 32}) {
		c := tg.choir()
		off := i64(0)
		for _ in 0 ..< 4096 { tg.sing(&c, pump); sum := c.lost - c.pumped; for e in c.e { sum += e }; off += abs(sum) }
		share :: proc(e: [8]i64) -> i64 { sum := i64(0); for x in e { sum += x }; return e[0] * 10000 / sum if sum > 0 else 0 }
		fmt.printfln("choir pump %d: lowest mode %d of 10000, energy missing %d | a001 %d v2 %d", pump, share(c.e), off, share(tb.frohlich_run(pump, 4096)), share(tb2.condensate_fine(pump, 4096)))
	}
	{
		dark, flash := 0, 0
		for a in 0 ..< 16 { x, _ := tg.glow(a, 0); y, _ := tg.glow(a, a); dark += int(x == 0); flash += int(y == 256) }
		fmt.printf("dipoles: patterns that keep their light %d, flash when turned %d of 16, glow with 0 to 16 hit:", dark, flash)
		for h in 0 ..= uint(16) { x, _ := tg.glow(0, 0, u16(1 << h - 1)); fmt.print("", x) }
		fmt.println()
	}
	for n in ([]int{13, 315, 4095}) {
		good, tries := 0, 1000 if n == 13 else 100
		bond, psi, out := make([]u64, n - 1), make([]tg.Number, n), make([]tg.Number, n)
		for _ in 0 ..< tries {
			for &b in bond { b = 1 + roll(&d) >> 4 }
			seam := 1 + roll(&d) >> 4
			tg.seam_state(bond, seam, psi)
			tg.apply_ring(bond, {0, seam}, psi, out)
			ok := psi[0] == tg.ONE
			for x in out { ok &&= x == {} }
			good += int(ok)
		}
		fmt.printfln("seam state on a ring of %d: %d of %d", n, good, tries)
	}
	{
		w, blank: tg.Wall
		tg.flip(&w.a, 2000)
		fmt.print("halves touched by one flip after 0, 1, 2, 4 ... ticks:")
		t := 0
		for next in ([]int{0, 1, 2, 4, 8, 16, 32, 64, 128, 1000}) { tg.run(&w, next - t); t = next; fmt.print("", tg.apart(&w, &blank)) }
		fmt.println(" of 8190")
	}
}

speed :: proc() {
	d := Dice{1}
	w := random_wall(&d)
	s := tg.shadow_of(&w)
	l: tb.Lattice
	for &x in l { x = roll(&d) }
	Timer :: struct {name: string, at: time.Tick, n: int}
	done :: proc(t: Timer) { fmt.printfln("%s: %.1f ns", t.name, f64(time.tick_since(t.at)) / f64(t.n)) }
	for _ in 0 ..< 3 {
		t := Timer{"wall, one tick, 8190 halves", time.tick_now(), 1000000}; for _ in 0 ..< t.n { tg.tick(&w) }; done(t)
		t = {"parent, one tick, 832 dimers", time.tick_now(), 1000000}; tb.ca_run(&l, t.n); done(t)
		t = {"shadow, one tick", time.tick_now(), 1000000}; for _ in 0 ..< t.n { tg.shadow_tick(&s) }; done(t)
		t = {"shadow of the whole wall", time.tick_now(), 20000}; x := u16(0); for i in 0 ..< t.n { w.a[i & 63] ~= 2; x ~= tg.shadow_of(&w)[0][0] }; done(t)
		t = {"who and when", time.tick_now(), 1000000}; sum := int(x); for i in 0 ..< t.n { h := tg.who_and_when({u16(i & 4095), u16(i >> 12 | 1)}); sum += h.dimer }; done(t)
		v := tg.drop_in(6)
		t = {"wave, one step", time.tick_now(), 1000000}; for _ in 0 ..< t.n { tg.wave_step(&v, 1) }; done(t)
		fmt.println("-", (sum + int(v.left[0][0]) + int(l[0]) + int(s[0][0])) & 1)
	}
}

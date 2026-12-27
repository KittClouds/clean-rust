package toobgel_test

import tg "../src"
import tb "../../tubulina/src"
import "core:testing"

next :: proc(s: ^u64) -> u64 { s^ += 0x9E37_79B9_7F4A_7C15; z := s^; z = (z ~ z >> 30) * 0xBF58_476D_1CE4_E5B9; z = (z ~ z >> 27) * 0x94D0_49BB_1331_11EB; return z ~ z >> 31 }
below :: proc(s: ^u64, n: int) -> int { return int(next(s) >> 33) % n }
a_wall :: proc(s: ^u64) -> (w: tg.Wall) { for i in 0 ..< tg.WORDS { w.a[i], w.b[i] = next(s), next(s) }; w.a[63] &= 1 << 63 - 1; w.b[63] &= 1 << 63 - 1; return }

@(test)
one_line_wound_up :: proc(t: ^testing.T) {
	for p in 0 ..< 13 { for z in 0 ..< tg.ROWS {
		i := tg.dimer_at(p, z)
		q, y := tg.place_of(i)
		testing.expect(t, q == p && y == z)
		up := tg.dimer_at(p, (z + 1) % tg.ROWS)
		side := tg.dimer_at(0, (z + tg.SEAM) % tg.ROWS) if p == 12 else tg.dimer_at(p + 1, z)
		testing.expect(t, up == (i + 13) % tg.DIMERS && side == (i + 3) % tg.DIMERS)
	} }
}
@(test)
a_tick_is_the_sum_of_four_and_goes_back :: proc(t: ^testing.T) {
	s := u64(1)
	w := a_wall(&s)
	old := w
	tg.tick(&w)
	for i in 0 ..< tg.DIMERS {
		want := tg.get(&old.b, i)
		for k in ([]int{3, -3, 13, -13}) { want ~= tg.get(&old.a, (i + k) %% tg.DIMERS) }
		testing.expect(t, tg.get(&w.a, i) == want && tg.get(&w.b, i) == tg.get(&old.a, i))
	}
	tg.run(&w, 999)
	testing.expect(t, tg.apart(&w, &old) > 3000)
	tg.run(&w, -1000)
	testing.expect(t, w == old)
}
@(test)
two_crowds_pass_through_each_other :: proc(t: ^testing.T) {
	s := u64(2)
	w := a_wall(&s)
	old, sh := w, tg.shadow_of(&w)
	for _ in 0 ..< 17 { tg.carry(&w, 1); tg.shadow_carry(&sh, 1) }
	for _ in 0 ..< 200 { p, z := below(&s, 13), below(&s, tg.ROWS); testing.expect(t, tg.get(&w.a, tg.dimer_at(p, z + 17)) == tg.get(&old.a, tg.dimer_at(p, z)) && tg.get(&w.b, tg.dimer_at(p, z - 17)) == tg.get(&old.b, tg.dimer_at(p, z))) }
	testing.expect(t, sh == tg.shadow_of(&w))
	tg.carry(&w, tg.ROWS - 17)
	testing.expect(t, w == old)
}
@(test)
the_shadow_walks_along :: proc(t: ^testing.T) {
	s := u64(3)
	w := a_wall(&s)
	sh := tg.shadow_of(&w)
	first := sh
	for _ in 0 ..< tg.LIFE_BACK { tg.tick(&w); tg.shadow_tick(&sh) }
	testing.expect(t, sh == tg.shadow_of(&w) && sh[0] == first[0] && sh[1] == first[1])
	tg.tick_back(&w); tg.shadow_tick_back(&sh)
	testing.expect(t, sh == tg.shadow_of(&w))
	tg.flip(&w.a, 4094); tg.shadow_flip(&sh, 4094); tg.flip(&w.b, 77); tg.shadow_flip(&sh, 77, true)
	testing.expect(t, sh == tg.shadow_of(&w))
}
@(test)
every_difference_names_one_dimer_at_one_moment :: proc(t: ^testing.T) { // all 16,777,215 of them
	seen := new([1 << 18]u64); defer free(seen)
	count := 0
	for p in 0 ..< u32(4096) { for q in 0 ..< u32(4096) {
		if p | q == 0 { continue }
		h := tg.who_and_when({u16(p), u16(q)})
		at := u32(h.ago + 1) * tg.DIMERS + u32(h.dimer)
		if seen[at >> 6] >> (at & 63) & 1 == 0 { count += 1 }
		seen[at >> 6] |= 1 << (at & 63)
	} }
	testing.expect_value(t, count, 1 << 24 - 1)
}
@(test)
flips_are_found_and_undone :: proc(t: ^testing.T) {
	s := u64(4)
	for n in 0 ..< 60 {
		w := a_wall(&s)
		sh := tg.shadow_of(&w)
		ago := below(&s, 4096) if n > 1 else 0
		dimer, second := below(&s, tg.DIMERS), n & 1 == 1
		tg.flip(&w.b if second else &w.a, dimer)
		clean := w
		tg.flip(&clean.b if second else &clean.a, dimer)
		for _ in 0 ..< ago { tg.tick(&w); tg.shadow_tick(&sh) }
		tg.run(&clean, ago)
		f := tg.heal(&w, &sh)
		testing.expectf(t, f.verdict == .ONE && f.hurt[0] == {dimer, ago - int(second)} && w == clean, "%v %d %d %v", f, dimer, ago, second)
	}
	for _ in 0 ..< 12 { // two, at different moments
		w := a_wall(&s)
		clean, sh := w, tg.shadow_of(&w)
		for k in 0 ..< 2 {
			tg.flip(&w.a if below(&s, 2) == 0 else &w.b, below(&s, tg.DIMERS))
			for _ in 0 ..< below(&s, 30) * (1 - k) + k { tg.tick(&w); tg.shadow_tick(&sh); tg.tick(&clean) }
		}
		f := tg.heal(&w, &sh, 32)
		testing.expect(t, f.verdict == .TWO && w == clean)
	}
	for k in 0 ..< 24 { // two at one moment, first halves, second halves or one of each
		w := a_wall(&s)
		clean, sh := w, tg.shadow_of(&w)
		i := below(&s, tg.DIMERS - 1)
		tg.flip(&w.a if k % 3 != 0 else &w.b, i); tg.flip(&w.a if k % 3 == 1 else &w.b, i + 1 + below(&s, tg.DIMERS - 1 - i))
		testing.expect(t, tg.heal(&w, &sh, 1).verdict == .TWO && w == clean)
	}
	for k in 0 ..< 40 { // three a third of the line apart, and two of those with any other
		w := a_wall(&s)
		sh, bad, i := tg.shadow_of(&w), w, below(&s, 1365)
		for x in ([]int{i, i + 1365, i + 2730 if k & 1 == 0 else below(&s, 1365)}) { tg.flip(&bad.a, x) }
		was := bad
		if tg.get(&bad.a, i) != tg.get(&w.a, i) { testing.expect(t, tg.heal(&bad, &sh, 1).verdict == .LOST && bad == was) }
	}
	for k in 0 ..< 20 { // three are refused, and the shadow itself can be hit
		w := a_wall(&s)
		sh := tg.shadow_of(&w)
		good := sh
		for _ in 0 ..< 3 { tg.flip(&w.a, below(&s, tg.DIMERS)) }
		bad := w
		testing.expect(t, tg.heal(&w, &sh, 1).verdict == .LOST && w == bad && sh == good)
		sh = tg.shadow_of(&w)
		good = sh
		sh[k % 4][k & 1] ~= 1 << uint(below(&s, 12))
		testing.expect(t, tg.heal(&w, &sh, 1).verdict == .THE_SHADOW && sh == good && w == bad)
	}
}
@(test)
the_wave_never_ends :: proc(t: ^testing.T) {
	for r in 0 ..< 8 {
		w := tg.drop_in(6)
		first := w
		for _ in 0 ..< 5000 { tg.wave_step(&w, r) }
		testing.expect(t, w != first && tg.wave_size(&w) == 1)
		for _ in 0 ..< 5000 { tg.wave_back(&w, r) }
		testing.expect(t, w == first)
	}
	w := tg.drop_in(4) // between two mirrors nothing gets out
	for _ in 0 ..< 1000 { tg.wave_step(&w, 1, 1 << 2 | 1 << 6) }
	testing.expect(t, tg.wave_size(&w, 0b1111100) == 1 && tg.wave_size(&w, 0x1FFF &~ 0b1111100) == 0)
}
@(test)
the_same_walk_as_the_parent :: proc(t: ^testing.T) { // its big whole numbers, taken modulo the prime, are ours
	for r in 0 ..< 8 {
		w := tg.drop_in(6)
		p := tb.ring_even(6)
		for _ in 0 ..< 50 { tg.wave_step(&w, r); testing.expect(t, tb.ring13_walk_step_checked(&p, r) == .OK_EXACT) }
		for x, i in p.amp {
			n: tg.Number
			for c, k in x { n = tg.plus(n, tg.eighth({u64(c + i64(tg.PRIME)) % tg.PRIME, 0}, k)) }
			for _ in 0 ..< p.sde { n = tg.over_root2(n) }
			testing.expect(t, n == (w.left[i / 2] if i & 1 == 0 else w.right[i / 2]))
		}
	}
}
@(test)
the_wave_heals :: proc(t: ^testing.T) {
	s := u64(5)
	for n in 0 ..< 40 {
		r := n & 7
		keys := tg.wave_keys(r)
		w := tg.drop_in(below(&s, 13))
		sh := tg.wave_shadow(&w, &keys)
		for _ in 0 ..< 100 { tg.wave_step(&w, r); tg.wave_shadow_step(&sh, &keys) }
		testing.expect(t, sh == tg.wave_shadow(&w, &keys))
		clean := w
		at, ago := below(&s, 13), below(&s, 50)
		x := &w.left[at] if n & 8 == 0 else &w.right[at]
		x^ = {next(&s) >> 4, next(&s) >> 4}
		for _ in 0 ..< ago { tg.wave_step(&w, r); tg.wave_step(&clean, r); tg.wave_shadow_step(&sh, &keys) }
		i, a, ok := tg.wave_heal(&w, &sh, &keys, 50)
		testing.expectf(t, ok && w == clean, "%d %d found %d %d %v", at, ago, i, a, ok)
	}
}
@(test)
four_doors_and_a_lost_phase :: proc(t: ^testing.T) { for r in 0 ..< 8 { testing.expect(t, tg.address(r, false) == r & 3 && tg.address(r, true) == -1) } }
@(test)
models :: proc(t: ^testing.T) {
	testing.expect(t, tg.best_need(15, 0, 3) == 1 && tg.best_need(15, 2, 3) == 2 && tg.wrong_bit(15, 0, 3, 1) == 3375 && tg.wrong_bit(15, 0, 3, 2) == 60750)
	testing.expect_value(t, tg.recall({0b1100, 0b1010, 0b1001}, 2), 0b1000)
	for pump in ([]i64{0, 1, 4, 16, 64}) {
		c := tg.choir()
		for _ in 0 ..< 500 { tg.sing(&c, pump); sum := c.lost; for e in c.e { testing.expect(t, e >= 0); sum += e }; testing.expect(t, sum == c.pumped) }
	}
	for a in 0 ..< 16 { for b in 0 ..< 16 { bright, kept := tg.glow(a, b); testing.expect(t, bright == (256 if a == b else 0) && bright + kept == 256) } }
	bright, _ := tg.glow(0, 0, 0b1111)
	testing.expect_value(t, bright, 148)
	s := u64(6)
	for n in ([]int{3, 13, 315}) {
		bond, psi, out := make([]u64, n - 1), make([]tg.Number, n), make([]tg.Number, n)
		defer { delete(bond); delete(psi); delete(out) }
		for &b in bond { b = 1 + next(&s) >> 4 }
		seam := 1 + next(&s) >> 4
		tg.seam_state(bond, seam, psi)
		tg.apply_ring(bond, {0, seam}, psi, out)
		for x in out { testing.expect(t, x == {}) }
		tg.apply_ring(bond, {seam, 0}, psi, out)
		testing.expect(t, out[0] != {} || out[n - 1] != {})
	}
}

Life :: struct {right, wrong: int, off: bool}
a_life :: proc(h: tg.Habits, crumbs: i32, seed: u64, hurt: bool) -> (r: Life) { // eight stations on a ring talk to their neighbours but one
	g := new(tg.Sheet); defer free(g)
	at := [8]u16{100, 110, 140, 260, 380, 440, 350, 220}
	tg.start(g, h, at, crumbs)
	all, s := tg.matter(g), seed
	said: [4096]u16
	for t in 0 ..< 1000 {
		if hurt { tg.flip(&g.wall.a if t & 1 == 0 else &g.wall.b, below(&s, tg.DIMERS)) }
		if t % 8 == 0 && t < 900 { k := t / 8; w := u16(next(&s)); said[k] = w; tg.say(g, k % 8, (k + 2) % 8, w, u16(k)) }
		if t % 50 == 9 { p := below(&s, tg.PLACES); for i in 0 ..< 3 { tg.hit(g, (p + i) % tg.PLACES, i == 1, 14, below(&s, tg.PLACES)) } }
		if t == 500 { tg.hole(g, 300, 2) }
		if t == 700 { tg.close_holes(g) }
		tg.step(g)
		for c in g.arrived[:g.n_arrived] { if said[c.name] == c.word { r.right += 1 } else { r.wrong += 1 } }
		r.off ||= tg.matter(g) != all
		for x in g.goo { r.off ||= x < 0 }
	}
	return
}
@(test)
words_arrive_and_no_crumb_is_lost :: proc(t: ^testing.T) {
	r := a_life(tg.BEST, 6, 1, false)
	testing.expectf(t, r.right >= 110 && r.wrong == 0 && !r.off, "%v", r)
	r = a_life(tg.BEST, 6, 2, true) // a flip at every tick
	testing.expectf(t, r.right >= 110 && r.wrong == 0 && !r.off, "%v", r)
	h := tg.BEST
	h.heals = false
	r = a_life(h, 6, 2, true)
	testing.expectf(t, r.wrong > 0, "%v", r)
}
@(test)
a_hurt_word_is_never_copied :: proc(t: ^testing.T) {
	g := new(tg.Sheet); defer free(g)
	tg.start(g, tg.BEST, {0, 10, 20, 30, 40, 50, 60, 70}, 20)
	tg.say(g, 0, 1, 0xBEEF, 7, true)
	for _ in 0 ..< 60 { tg.step(g) }
	testing.expect(t, tg.card(g, 0) == {0xBEEF, 7, 10, 1, .KEPT, true})
	for b in 0 ..< 44 {
		tg.flip(&g.wall.a, b)
		testing.expect(t, tg.ask(g, 1, 0, 7) && tg.card(g, 1).word == 0xBEEF)
		tg.write(g, 1, {})
	}
	testing.expect(t, !tg.ask(g, 1, 0, 8))
}

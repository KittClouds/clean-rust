package scale_test

import "core:testing"
import sc "../src"

// Free bits by trying every first row of small widths.
@(test)
free_bits_by_trying :: proc(t: ^testing.T) {
	for w in 3 ..= 12 {
		for h in 2 ..= 12 {
			back := 0
			for a in u64(0) ..< u64(1) << uint(w) {
				r := a
				for _ in 0 ..< h { r = sc.step(r, w) }
				if r == a { back += 1 }
			}
			rows: [dynamic]u64
			sc.free_rows(w, h, &rows)
			testing.expectf(t, back == 1 << uint(len(rows)), "%dx%d: %d first rows come back, %d free bits", w, h, back, len(rows))
			delete(rows)
		}
	}
}

// Every sheet that is sown keeps the law, and different values give different sheets.
@(test)
sown_sheets_are_legal :: proc(t: ^testing.T) {
	g := sc.make_grid(16, 8)
	defer sc.free_grid(&g)
	testing.expect(t, g.k == 16)
	seen := make(map[sc.Set]u64)
	defer delete(seen)
	for v in u64(0) ..< 300 {
		s := sc.sow(&g, v * 0x9E37 & 0xFFFF)
		b := sc.broken(&g, &s)
		testing.expect(t, sc.count(&b, g.words) == 0)
		if old, ok := seen[s]; ok { testing.expect(t, old == v * 0x9E37 & 0xFFFF) }
		seen[s] = v * 0x9E37 & 0xFFFF
	}
}

// The two known creatures: the 4-byte one and the 8-byte one.
@(test)
known_distances :: proc(t: ^testing.T) {
	for c in ([2][3]int{{8, 4, 12}, {8, 8, 24}}) {
		g := sc.make_grid(c[0], c[1])
		w: sc.Weights
		sc.weigh_part(&g, 0, u64(1) << uint(g.k), &w)
		d := 0
		for n, i in w { if i > 0 && n > 0 { d = i; break } }
		testing.expectf(t, g.k == 8 && d == c[2] && w[0] == 1, "%dx%d: k %d, distance %d", c[0], c[1], g.k, d)
		sc.free_grid(&g)
	}
}

// A lost T middle comes back with the right value; a loss that is stuck stays.
@(test)
regrowth :: proc(t: ^testing.T) {
	g := sc.make_grid(8, 4)
	defer sc.free_grid(&g)
	L := sc.t_laws(&g)
	defer sc.free_laws(&L)
	p := sc.make_peeler(&L)
	defer sc.free_peeler(&p)
	truth := sc.sow(&g, 0xA5)
	lost: sc.Set
	for c in ([?]i32{0, 9, 18, 27, 4, 13}) { sc.put(&lost, c) }
	s := truth
	for i in 0 ..< g.words { s[i] ~= lost[i] } // rubbish where lost
	left := sc.peel(&p, &g, &s, lost)
	testing.expect(t, sc.count(&left, g.words) == 0 && s == truth)
	stuck := g.basis[0] // the lit cells of a legal sheet never regrow
	s = truth
	left = sc.peel(&p, &g, &s, stuck)
	testing.expect(t, left == stuck)
	testing.expect(t, sc.is_stuck(&L, &stuck))
	testing.expect(t, !sc.recoverable(&g, &stuck))
}

// The search row by row and the search cell by cell agree on small sheets.
@(test)
two_searches_agree :: proc(t: ^testing.T) {
	for c in ([?][3]int{{8, 4, 12}, {10, 3, 14}, {12, 4, 24}, {5, 3, 7}, {8, 6, 24}}) {
		g := sc.make_grid(c[0], c[1])
		L := sc.t_laws(&g)
		size, _, decided, _ := sc.smallest_by_rows(c[0], c[1], c[2] - 1, 50_000_000)
		smallest := c[2]
		lim := c[2] - 1
		for {
			r, _, cells := sc.smallest_stuck(&g, &L, lim, 50_000_000)
			testing.expect(t, r != 2)
			if r != 1 { delete(cells); break }
			smallest = len(cells)
			lim = smallest - 1
			delete(cells)
		}
		testing.expectf(t, decided && min(size, c[2]) == smallest, "%dx%d: rows %d, cells %d", c[0], c[1], size, smallest)
		sc.free_laws(&L)
		sc.free_grid(&g)
	}
}

// Doubt mends any single wrong cell of the 8-byte creature.
@(test)
one_wrong_cell :: proc(t: ^testing.T) {
	g := sc.make_grid(8, 8)
	defer sc.free_grid(&g)
	L := sc.t_laws(&g)
	defer sc.free_laws(&L)
	p := sc.make_peeler(&L)
	defer sc.free_peeler(&p)
	truth := sc.sow(&g, 0x3C)
	for c in 0 ..< i32(g.n) {
		s := truth
		sc.flip(&s, c)
		m, sound := sc.doubt(&p, &g, s)
		testing.expect(t, sound && m == truth)
		v, clear := sc.recognise(&g, &s)
		testing.expect(t, clear && sc.sow(&g, v) == truth)
	}
}

// Laws of four on the 4-byte sheet: the agent of holotsugi-qst counted 280.
@(test)
laws_of_four :: proc(t: ^testing.T) {
	g := sc.make_grid(8, 4)
	defer sc.free_grid(&g)
	s := sc.short_laws(&g, true)
	defer delete(s.list)
	testing.expect(t, s.twins == 0 && s.threes == 0 && s.fours == 280 && len(s.list) == 280)
	for law in s.list {
		x := u64(0)
		for c in law { if c >= 0 { x ~= g.sig[c] } }
		testing.expect(t, x == 0)
	}
}

@(test)
griesmer_bound :: proc(t: ^testing.T) {
	testing.expect(t, sc.griesmer(32, 8) == 14) // 14+7+4+2+1+1+1+1 = 31; 15 would need 33
	testing.expect(t, sc.griesmer(8, 4) == 4)
	testing.expect(t, sc.griesmer(7, 4) == 3) // the Hamming code
}

// holotsugi mends every one or two wrong cells by neighbours alone; the doubt here must too.
@(test)
two_wrong_cells :: proc(t: ^testing.T) {
	g := sc.make_grid(8, 8)
	defer sc.free_grid(&g)
	L := sc.t_laws(&g)
	defer sc.free_laws(&L)
	p := sc.make_peeler(&L)
	defer sc.free_peeler(&p)
	truth := sc.sow(&g, 0x5A)
	for a in 0 ..< i32(g.n) {
		for b in a + 1 ..< i32(g.n) {
			s := truth
			sc.flip(&s, a)
			sc.flip(&s, b)
			m, sound := sc.doubt(&p, &g, s)
			testing.expectf(t, sound && m == truth, "cells %d and %d", a, b)
		}
	}
}

// Halfway between two sheets, reading by resemblance must not call either one clear.
@(test)
a_tie_is_not_clear :: proc(t: ^testing.T) {
	g := sc.make_grid(8, 4)
	defer sc.free_grid(&g)
	lightest: sc.Set
	for v in u64(1) ..< 256 { // a sheet with 12 lit cells, the distance
		s := sc.sow(&g, v)
		if sc.count(&s, g.words) == 12 { lightest = s; break }
	}
	testing.expect(t, sc.count(&lightest, g.words) == 12)
	half: sc.Set
	n := 0
	for c in 0 ..< i32(g.n) {
		if sc.has(&lightest, c) && n < 6 { sc.put(&half, c); n += 1 }
	}
	_, clear := sc.recognise(&g, &half) // 6 from the empty sheet, 6 from the lightest
	testing.expect(t, !clear)
}

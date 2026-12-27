package main

import "core:fmt"
import "core:time"
import g "../src"

Shelf :: struct {b: g.Book, keep: []g.Cell, lost: []u32, w: g.Bench}
shelf :: proc(k: uint, kind: g.Kind, d: ^Dice) -> (s: Shelf) {
	n := g.size_of_sheet(k).n
	s.b = g.book_on(k, kind, make([]g.Cell, g.RUNGS_MAX * n))
	for &c in s.b.cells[:2 * n] { c = roll(d) }
	g.settle(&s.b)
	s.keep, s.lost = make([]g.Cell, s.b.rungs * n), make([]u32, n)
	copy(s.keep, s.b.cells)
	s.w = {make([]u8, s.b.checks * n), make([]g.Cell, s.b.checks * n), make([]i32, s.b.checks * n), make([]g.Cell, s.b.rungs * n), make([]u32, n)}
	return
}
fresh :: proc(s: ^Shelf) { copy(s.b.cells, s.keep); for &l in s.lost { l = 0 } }
same :: proc(s: ^Shelf) -> bool { for c, i in s.keep { if c != s.b.cells[i] { return false } }; return true }
in_hole :: proc(z: g.Size, p, corner, side: int) -> bool { return (p - corner) & (z.side - 1) < side && (p >> z.k - corner >> z.k) & (z.side - 1) < side }
Hurt :: enum {HOLE, CELLS_GONE, CELLS_WRONG, BITS_WRONG, SAME_WRONG, GONE_AND_WRONG}
hurt :: proc(s: ^Shelf, d: ^Dice, how: Hurt, much: int) { // much: side of the hole in 64ths, or cells of a thousand
	z := s.b.size
	corner, all := below(d, z.n), (1 << uint(s.b.rungs)) - 1
	for p in 0 ..< z.n {
		if how == .HOLE { if in_hole(z, p, corner, much * z.side >> 6) { s.lost[p] = u32(all) }; continue }
		for r in 0 ..< s.b.rungs {
			if below(d, 1000) >= much { continue }
			c := &s.b.cells[r * z.n + p]
			#partial switch how {
			case .CELLS_GONE: s.lost[p] |= 1 << uint(r)
			case .CELLS_WRONG: c^ ~= roll(d) | 1
			case .BITS_WRONG: c^ ~= 1 << (roll(d) & 63)
			case .SAME_WRONG: c^ ~= 0xFF
			case .GONE_AND_WRONG: if below(d, 2) == 0 { s.lost[p] |= 1 << uint(r) } else { c^ ~= roll(d) | 1 }
			}
		}
	}
	for l, p in s.lost { for r in 0 ..< s.b.rungs { if l >> uint(r) & 1 != 0 { s.b.cells[r * z.n + p] = 0xDEAD } } } // what a missing cell holds must not matter
}
// The same memory filled with plain copies instead: rungs / 2 copies of the two free rungs, spread as widely as possible. A cell that is not there is known
// to be missing. Among the rest the most frequent cell wins, and on a draw it is counted as half right.
copies :: proc(s: ^Shelf, d: ^Dice, how: Hurt, much: int) -> bool {
	z := s.b.size
	c := s.b.rungs / 2
	corner := below(d, z.n)
	for p in 0 ..< z.n { for _ in 0 ..< 2 {
		right, others: int
		single := [64]int{}
		alike := 0
		for i in 0 ..< c {
			q := g.round(z, p + (i * z.side / c) + ((i * (2 if c & 1 != 0 else 3)) % c * z.side / c) * z.side) if c > 3 else g.round(z, p + (i * z.side / c) * (z.side + 1))
			if how == .HOLE { if !in_hole(z, q, corner, much * z.side >> 6) { right += 1 }; continue }
			if below(d, 1000) >= much { right += 1; continue }
			#partial switch how {
			case .CELLS_GONE:
			case .CELLS_WRONG: others = max(others, 1)
			case .GONE_AND_WRONG: if below(d, 2) == 0 { others = max(others, 1) }
			case .BITS_WRONG: single[below(d, 64)] += 1
			case .SAME_WRONG: alike += 1
			}
		}
		if how == .BITS_WRONG { for x in single { if 2 * x > c || 2 * x == c && below(d, 2) == 0 { return false } }; continue } // bit by bit
		others = max(others, alike)
		if right < others || right == 0 || right == others && below(d, 2) == 0 { return false }
	} }
	return true
}
// How much of each damage, before the book is not whole again?
book :: proc(k: uint, seed: u64, kinds: []g.Kind) {
	tries := 10 if k < 7 else 5 if k < 8 else 3 if k < 9 else 1
	fmt.println("gate,side,kind,rungs,damage,much,whole_and_right,said_whole_but_wrong,copies_right")
	for kind in kinds {
		d := Dice{seed * 1000 + u64(k) * 10 + u64(kind)}
		s := shelf(k, kind, &d)
		for how in Hurt {
			if k > 7 && how > .CELLS_WRONG { break }
			grid: []int
			switch how {
			case .HOLE: grid = {16, 32, 36, 40, 48, 52}
			case .CELLS_GONE: grid = {500, 600, 640, 680, 720}
			case .CELLS_WRONG: grid = {100, 240, 280, 320, 360, 400}
			case .BITS_WRONG: grid = {50, 100, 200, 300}
			case .SAME_WRONG: grid = {5, 10, 20, 40}
			case .GONE_AND_WRONG: grid = {200, 300, 400, 500}
			}
			if k > 7 { switch how { case .HOLE: grid = {32} if kind == .THIN else {32, 48}; case .CELLS_GONE: grid = {600}; case .CELLS_WRONG: grid = {240}; case .BITS_WRONG, .SAME_WRONG, .GONE_AND_WRONG: } }
			for much in grid {
				whole, lied, plain := 0, 0, 0
				for _ in 0 ..< tries {
					fresh(&s)
					hurt(&s, &d, how, much)
					f := g.mend(&s.b, s.lost, &s.w)
					ok := same(&s)
					whole += int(f.whole && ok); lied += int(f.whole && !ok)
				}
				for _ in 0 ..< tries { plain += int(copies(&s, &d, how, much)) }
				fmt.printf("book,%d,%v,%d,%v,%d,%d/%d,%d,%d/%d\n", s.b.size.side, kind, s.b.rungs, how, much, whole, tries, lied, plain, tries)
				if whole == 0 && plain == 0 { break }
			}
		}
	}
}
// Reading cells in a wound that is still open, by asking others.
read :: proc(k: uint, seed: u64) {
	fmt.println("gate,side,kind,hole_side,cells,can_be_told,asked_for,wrong,questions_mean,questions_most,more_than_1024")
	for kind in g.Kind {
		d := Dice{seed * 1000 + u64(k) * 10 + u64(kind)}
		s := shelf(k, kind, &d)
		z := s.b.size
		fare, via := make([]i32, len(s.keep)), make([]i32, len(s.keep))
		ask: [1024]i32
		for much in ([6]int{8, 16, 24, 32, 40, 48}) {
			fresh(&s)
			hurt(&s, &d, .HOLE, much)
			g.fares(&s.b, s.lost, fare, via)
			cells, can, tried, wrong, sum, most, many := 0, 0, 0, 0, 0, 0, 0
			for p in 0 ..< z.n { if s.lost[p] == 0 { continue }; for r in 0 ..< 2 {
				cells += 1
				if fare[r * z.n + p] >= g.NEVER { continue }
				can += 1
				if k > 6 && can & 15 != 1 { continue } // in large sheets a sixteenth of them is really asked
				tried += 1
				m, ok := g.questions(&s.b, fare, via, r, p, ask[:])
				if !ok { many += 1; continue }
				v := g.Cell(0)
				for x in ask[:m] { v ~= s.b.cells[x] }
				wrong += int(v != s.keep[r * z.n + p]); sum += m; most = max(most, m)
			} }
			fmt.printf("read,%d,%v,%d,%d,%d,%d,%d,%.1f,%d,%d\n", z.side, kind, much * z.side >> 6, cells, can, tried, wrong, f64(sum) / f64(max(tried - many, 1)), most, many)
		}
	}
}
// The shadow walks along, somebody is hit, and it tells who, when and by what. Then the hit is taken back.
shadow :: proc(k: uint, seed: u64) {
	d := Dice{seed * 1000 + u64(k)}
	z := g.size_of_sheet(k)
	m: [6][]g.Cell
	for &x in m { x = make([]g.Cell, z.n) }
	for i in 0 ..< z.n { m[0][i], m[1][i] = roll(&d), roll(&d) }
	now, before := m[0], m[1]
	rest := [2][]g.Cell{m[2], m[3]}
	s := g.shadow_of(z, now, before)
	drift := 0
	for _ in 0 ..< 3 { for _ in 0 ..< 40 { g.tick(z, &now, &before); g.shadow_tick(k, &s) }; if g.shadow_of(z, now, before) != s { drift += 1 } }
	tries, named, undone, more, lied := 40 if k < 8 else 6, 0, 0, 0, 0
	for t in 0 ..< tries {
		p, ago, by := below(&d, z.n), below(&d, z.n - 1), roll(&d) | 1
		g.leap(z, &now, &before, -ago, &rest)
		now[p] ~= by
		g.leap(z, &now, &before, ago, &rest)
		seen := g.shadow_of(z, now, before)
		h := g.who_and_when(z, &seen, &s)
		named += int(h == {.ONE, p, ago, by})
		work := [4][]g.Cell{rest[0], rest[1], m[4], m[5]}
		g.undo(z, now, before, h, &work)
		rest, m[4], m[5] = {work[0], work[1]}, work[2], work[3]
		seen = g.shadow_of(z, now, before)
		undone += int(seen == s)
		// two hits at once: it must say MORE. How often is it fooled?
		a, b := below(&d, z.n), below(&d, z.n)
		x, y := roll(&d) | 1, roll(&d) | 1
		if t & 1 != 0 { y = x } // the harder case: both by the same change
		if a == b { b = g.round(z, b + 1) }
		now[a] ~= x; before[b] ~= y
		seen = g.shadow_of(z, now, before)
		h = g.who_and_when(z, &seen, &s)
		more += int(h.verdict == .MORE); lied += int(h.verdict != .MORE)
		now[a] ~= x; before[b] ~= y
	}
	fmt.println("gate,side,hits,named,undone,two_hits_noticed_as_more,two_hits_taken_for_one,drift")
	fmt.printf("shadow,%d,%d,%d,%d,%d,%d,%d\n", z.side, tries, named, undone, more, lied, drift)
}
price :: proc(k: uint) {
	d := Dice{u64(k)}
	fmt.println("gate,side,kind,rungs,megabytes,cells_touched_by_one_change,settle_us,mend_quarter_hole_us")
	for kind in g.Kind {
		s := shelf(k, kind, &d)
		z := s.b.size
		t0 := time.tick_now(); g.settle(&s.b); t1 := time.tick_since(t0)
		fresh(&s); hurt(&s, &d, .HOLE, 32)
		t0 = time.tick_now(); f := g.mend(&s.b, s.lost, &s.w); t2 := time.tick_since(t0)
		assert(f.whole && same(&s))
		s.b.cells[below(&d, z.n)] ~= 1
		g.settle(&s.b)
		touched := 0
		for c, i in s.keep { touched += int(c != s.b.cells[i]) }
		fmt.printf("price,%d,%v,%d,%.1f,%d,%d,%d\n", z.side, kind, s.b.rungs, f64(8 * s.b.rungs * z.n) / 1048576, touched, i64(time.duration_microseconds(t1)), i64(time.duration_microseconds(t2)))
	}
}

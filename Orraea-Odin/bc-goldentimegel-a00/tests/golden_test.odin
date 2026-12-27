package golden_test

import "core:math/bits"
import "core:testing"
import tt "../../twintsugi-beam-a001/src"
import g "../src"

Dice :: struct {s: u64}
roll :: proc(d: ^Dice) -> u64 { d.s += 0x9E37_79B9_7F4A_7C15; z := d.s; z = (z ~ z >> 30) * 0xBF58_476D_1CE4_E5B9; z = (z ~ z >> 27) * 0x94D0_49BB_1331_11EB; return z ~ z >> 31 }
sheet :: proc(k: uint, d: ^Dice, lines: int) -> (z: g.Size, m: [][]g.Cell) {
	z = g.size_of_sheet(k)
	m = make([][]g.Cell, lines)
	for &x, i in m { x = make([]g.Cell, z.n); if i < 2 { for &c in x { c = roll(d) } } }
	return
}
drop :: proc(m: [][]g.Cell) { for x in m { delete(x) }; delete(m) }

@(test)
one_tick_is_the_sum_of_neighbours_and_past :: proc(t: ^testing.T) {
	d := Dice{1}
	for k in uint(5) ..= 7 {
		z, m := sheet(k, &d, 4); defer drop(m)
		testing.expect(t, z.side == 1 << k && z.n == 1 << (2 * k) - 1)
		copy(m[2], m[0]); copy(m[3], m[1])
		now, before := m[0], m[1]
		g.tick(z, &now, &before)
		bad := 0
		for p in 0 ..< z.n { // written the slow way, with a true remainder
			want := m[3][p] ~ m[2][(p + 1) % z.n] ~ m[2][(p + z.n - 1) % z.n] ~ m[2][(p + z.side) % z.n] ~ m[2][(p + z.n - z.side) % z.n]
			bad += int(now[p] != want || before[p] != m[2][p])
		}
		testing.expect_value(t, bad, 0)
		g.tick_back(z, &now, &before)
		for p in 0 ..< z.n { bad += int(now[p] != m[2][p] || before[p] != m[3][p]) }
		testing.expect_value(t, bad, 0)
	}
}
@(test)
a_leap_is_many_ticks :: proc(t: ^testing.T) {
	d := Dice{2}
	z, m := sheet(5, &d, 6); defer drop(m)
	for ticks in ([9]int{0, 1, 2, 3, 77, 500, -1, -64, -333}) {
		copy(m[2], m[0]); copy(m[3], m[1])
		now, before := m[0], m[1]
		rest := [2][]g.Cell{m[4], m[5]}
		g.leap(z, &now, &before, ticks, &rest)
		x, y := m[2], m[3]
		for _ in 0 ..< ticks { g.tick(z, &x, &y) }
		for _ in 0 ..< -ticks { g.tick_back(z, &x, &y) }
		bad := 0
		for p in 0 ..< z.n { bad += int(now[p] != x[p] || before[p] != y[p]) }
		testing.expectf(t, bad == 0, "%d ticks: %d cells differ", ticks, bad)
	}
	// Life comes round
	copy(m[2], m[0]); copy(m[3], m[1])
	now, before, rest := m[0], m[1], [2][]g.Cell{m[4], m[5]}
	g.leap(z, &now, &before, 2 * z.n, &rest)
	bad := 0
	for p in 0 ..< z.n { bad += int(now[p] != m[2][p] || before[p] != m[3][p]) }
	testing.expect_value(t, bad, 0)
}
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
end :: proc(s: ^Shelf) { delete(raw_data(s.b.cells)[:g.RUNGS_MAX * s.b.size.n]); delete(s.keep); delete(s.lost); delete(s.w.missing); delete(s.w.wrong); delete(s.w.queue); delete(s.w.cells); delete(s.w.lost) }
@(test)
the_rungs_are_the_past :: proc(t: ^testing.T) {
	d := Dice{3}
	for kind in g.Kind { for k in uint(5) ..= 6 {
		s := shelf(k, kind, &d); defer end(&s)
		testing.expect_value(t, s.b.rungs, int(k) + 4 if kind == .THIN else 2 * int(k) + 1)
		testing.expect_value(t, g.broken(&s.b), 0)
		n := s.b.size.n
		now, before := make([]g.Cell, n), make([]g.Cell, n); defer { delete(now); delete(before) }
		copy(now, s.b.cells[:n]); copy(before, s.b.cells[n:][:n])
		at, bad := 0, 0
		for r in 0 ..< s.b.rungs { // rungs are not in the order of time
			for at < s.b.time[r] { g.tick_back(s.b.size, &now, &before); at += 1 }
			for at > s.b.time[r] { g.tick(s.b.size, &now, &before); at -= 1 }
			for p in 0 ..< n { bad += int(now[p] != s.b.cells[r * n + p]) }
		}
		testing.expect_value(t, bad, 0)
	} }
}
@(test)
what_is_missing_grows_back_and_nothing_false_is_called_whole :: proc(t: ^testing.T) {
	d := Dice{4}
	for kind in g.Kind {
		s := shelf(5, kind, &d); defer end(&s)
		n, whole, holes := s.b.size.n, [g.Cure]int{}, 0
		for run in 0 ..< 60 {
			copy(s.b.cells, s.keep)
			much := run * 12
			corner := int(roll(&d) % u64(n))
			for p in 0 ..< n {
				s.lost[p] = 0
				if run & 3 == 0 && (p - corner) & 31 < 12 && (p >> 5 - corner >> 5) & 31 < 12 { s.lost[p] = 1 << uint(s.b.rungs) - 1 }
				for r in 0 ..< s.b.rungs {
					if run & 3 == 1 && int(roll(&d) % 1000) < much { s.lost[p] |= 1 << uint(r) }
					if run & 3 == 2 && int(roll(&d) % 1000) < much >> 1 { s.b.cells[r * n + p] ~= roll(&d) | 1 }
					if (run & 3 == 3 || run & 3 == 0) && int(roll(&d) % 1000) < 10 { s.b.cells[r * n + p] ~= 1 << (roll(&d) & 63) }
				}
			}
			for l, q in s.lost { for r in 0 ..< s.b.rungs { if l >> uint(r) & 1 != 0 { s.b.cells[r * n + q] = roll(&d) } } } // what a missing cell holds must not matter
			f := g.mend(&s.b, s.lost, &s.w)
			right := true
			for c, i in s.keep { right &&= c == s.b.cells[i] }
			testing.expect(t, !f.whole || right, "called whole, but it is not what it was")
			testing.expect(t, f.whole == (f.left == 0 && g.broken(&s.b) == 0))
			if f.whole { whole[f.cure] += 1 }
			holes += int(run & 3 == 0 && f.whole)
			if run & 3 != 3 && run & 3 != 0 && much < 240 { testing.expectf(t, f.whole, "run %d is not whole", run) }
		}
		testing.expectf(t, holes >= 12, "%d of 15 holes with single flipped bits round them", holes) // two such bits in one check can hide each other
		testing.expect(t, whole[.DOUBT] > 0 && whole[.STRICT] + whole[.VOTE] + whole[.VOTE_LAST] > 0)
	}
}
@(test)
single_bits_are_healed_by_the_vote :: proc(t: ^testing.T) {
	d := Dice{44}
	s := shelf(5, .THIN, &d); defer end(&s)
	for _ in 0 ..< 8 {
		copy(s.b.cells, s.keep)
		for &l in s.lost { l = 0 }
		for &c in s.b.cells { if roll(&d) % 100 < 8 { c ~= 1 << (roll(&d) & 63) } }
		f := g.mend(&s.b, s.lost, &s.w)
		testing.expect(t, f.whole && f.cure >= .VOTE && f.turned > 0)
		for c, i in s.keep { if c != s.b.cells[i] { testing.fail(t); break } }
	}
}
@(test)
questions_have_the_right_answer :: proc(t: ^testing.T) {
	d := Dice{5}
	s := shelf(5, .FULL, &d); defer end(&s)
	n := s.b.size.n
	fare, via := make([]i32, s.b.rungs * n), make([]i32, s.b.rungs * n); defer { delete(fare); delete(via) }
	for p in 0 ..< n { if p & 31 < 16 && p >> 5 < 16 { s.lost[p] = 1 << uint(s.b.rungs) - 1; for r in 0 ..< s.b.rungs { s.b.cells[r * n + p] = 0xBAD } } }
	g.fares(&s.b, s.lost, fare, via)
	ask: [256]i32
	dear := 0
	for r in 0 ..< 2 { for p in 0 ..< n {
		m, ok := g.questions(&s.b, fare, via, r, p, ask[:])
		if !ok { dear += 1; testing.expect(t, fare[r * n + p] > 256); continue } // the hole is half as wide as the sheet: the innermost cells need thousands
		testing.expectf(t, ok && (m == 1 || s.lost[p] != 0) && m <= int(fare[r * n + p]), "rung %d place %d fare %d m %d", r, p, fare[r * n + p], m)
		v := g.Cell(0)
		for x in ask[:m] { v ~= s.b.cells[x]; testing.expect(t, s.lost[int(x) % n] == 0) }
		testing.expect_value(t, v, s.keep[r * n + p])
	} }
	testing.expectf(t, dear <= 16, "%d of 512 cells are too dear", dear)
	for &l in s.lost { l = 1 << uint(s.b.rungs) - 1 }
	g.fares(&s.b, s.lost, fare, via)
	_, ok := g.questions(&s.b, fare, via, 0, 0, ask[:])
	testing.expect(t, !ok, "everything is lost, nobody can know")
}
@(test)
the_shadow_knows_who_and_when :: proc(t: ^testing.T) {
	d := Dice{6}
	z, m := sheet(5, &d, 6); defer drop(m)
	now, before := m[0], m[1]
	s := g.shadow_of(z, now, before)
	for _ in 0 ..< 50 { g.tick(z, &now, &before); g.shadow_tick(5, &s) }
	testing.expect(t, g.shadow_of(z, now, before) == s)
	h := g.who_and_when(z, &s, &s)
	testing.expect(t, h.verdict == .WELL)
	for q, i in ([6]int{0, 1, 31, 32, 700, z.n - 1}) { // written on purpose
		now[q] ~= u64(i + 5); g.shadow_write(5, &s, q, u64(i + 5))
		before[q] ~= u64(i + 9); g.shadow_write(5, &s, q, u64(i + 9), true)
	}
	testing.expect(t, g.shadow_of(z, now, before) == s)
	for ago, i in ([8]int{0, 1, 30, 31, 32, 33, 1000, z.n - 2}) {
		p, by := (i * 131) % z.n, roll(&d) | 1
		x, y := now, before
		for _ in 0 ..< ago { g.tick_back(z, &x, &y) }
		x[p] ~= by
		for _ in 0 ..< ago { g.tick(z, &x, &y) }
		seen := g.shadow_of(z, x, y)
		h = g.who_and_when(z, &seen, &s)
		testing.expectf(t, h == {.ONE, p, ago, by}, "%v instead of %d %d", h, p, ago)
		work := [4][]g.Cell{m[2], m[3], m[4], m[5]}
		g.undo(z, x, y, h, &work)
		now, before = x, y
		m[2], m[3], m[4], m[5] = work[0], work[1], work[2], work[3]
		testing.expect(t, g.shadow_of(z, now, before) == s)
	}
	before[77] ~= 3
	seen := g.shadow_of(z, now, before)
	h = g.who_and_when(z, &seen, &s)
	testing.expect(t, h == {.ONE, 77, -1, 3})
	now[78] ~= 5
	seen = g.shadow_of(z, now, before)
	testing.expect(t, g.who_and_when(z, &seen, &s).verdict == .MORE)
	now[78] ~= 5
	now[500] ~= 3 // two hits by the same change: all bits tell the same story, and still it is a wrong one
	seen = g.shadow_of(z, now, before)
	testing.expect(t, g.who_and_when(z, &seen, &s).verdict == .MORE)
}
@(test)
armour_is_the_twintsugi_byte :: proc(t: ^testing.T) {
	for v in u8(0) ..< 16 {
		mine := g.armour_byte(v)
		testing.expect_value(t, mine, u8(tt.tta_encode(v)))
		for i in uint(0) ..< 8 {
			one := mine ~ 1 << i
			theirs := tt.TwinTsugi_Array_Cell(one)
			w, _ := tt.tta_heal(&theirs)
			x, s := g.bare(&one)
			testing.expect(t, x == v && w == v && s == .HEALED && one == mine)
			for j in uint(0) ..< i { two := mine ~ 1 << i ~ 1 << j; _, s2 := g.bare(&two); testing.expect(t, s2 == .TORN) }
		}
	}
	d := Dice{7}
	plain := [g.PLAIN]u64{roll(&d), roll(&d), roll(&d), roll(&d)}
	a := g.put_on(plain)
	for i in 0 ..< g.ARMOURED { // one hit in every byte, and one byte of every nine torn
		b := a
		for &x, j in b { x ~= 1 << (roll(&d) & 7); if j % 9 == i % 9 { x = a[j] ~ 0x12 } }
		back, _, ok := g.take_off(&b)
		testing.expect(t, ok && back == plain && b == a)
		b[0], b[1] = a[0] ~ 3, a[1] ~ 3
		_, _, ok = g.take_off(&b)
		testing.expect(t, !ok, "two torn bytes in one row cannot be mended")
	}
	empty: g.Armoured
	nothing, healed, fine := g.take_off(&empty)
	testing.expect(t, fine && healed == 0 && nothing == {}, "an empty slot is a letter of kind NONE")
}
@(test)
a_letter_survives_its_envelope :: proc(t: ^testing.T) {
	d := Dice{8}
	for _ in 0 ..< 5000 {
		r, q := roll(&d), roll(&d)
		l: g.Letter
		l.at, l.to, l.from, l.met, l.post = i32(r & 0xFFFFF), i32(r >> 20 & 0xFFFFF), i32(r >> 40 & 0xFFFFF), i32(q & 0xFFFFF), i32(q >> 20 & 0xFFFFF)
		l.mode, l.kind = g.Mode(r % 3), g.Kind_Of_Letter(q % 3)
		l.head, l.first, l.sector, l.twin, l.rest = u8(r >> 62), u8(q >> 40 & 3), u8(q >> 42 & 3), u8(q >> 44 % 3), u8(q >> 46 & 15)
		l.best, l.turns, l.names, l.weather = i32(q >> 50 & 4095), i8(u8(r >> 3)), u8(r >> 11), u16(r >> 19)
		l.name, l.load, l.steps, l.trail, l.heard = u16(r >> 27), u32(q >> 5), u16(q >> 9), u16(q >> 21), u8(q >> 33)
		testing.expect_value(t, g.unpack(g.pack(&l)), l)
	}
}
@(test)
a_letter_goes_round_or_says_why_not :: proc(t: ^testing.T) {
	z := g.size_of_sheet(5)
	dead := make([]u8, 1024); defer delete(dead)
	run :: proc(z: g.Size, dead: []u8, from, to: int, left: bool) -> (next: g.Next, w: g.Walker, steps: int) {
		w = {at = i32(from), to = i32(to)}
		for { way: int; next, way = g.think(z, dead, &w); if next == .WALL { next, way = g.take_hand(z, dead, &w, left) }; if next != .STEP || steps > 9999 { return }; g.go(z, &w, way); steps += 1 }
	}
	for y in 5 ..< 20 { dead[y * 32 + 15] = 1 } // a wall between
	for left in ([2]bool{false, true}) { next, _, steps := run(z, dead, 10 * 32 + 5, 10 * 32 + 25, left); testing.expect(t, next == .ARRIVED); testing.expect(t, steps >= 32 && steps < 60) }
	for x in 0 ..< 32 { dead[25 * 32 + x] = 1 } // cut through from edge to edge
	next, w, _ := run(z, dead, 30 * 32 + 3, 3, false)
	testing.expect(t, next == .NO_WAY && !g.goal_is_shut_in(&w))
	for &x in dead { x = 0 }
	for y in 8 ..= 14 { for x in 8 ..= 14 { if x == 8 || x == 14 || y == 8 || y == 14 { dead[y * 32 + x] = 1 } } } // a ring
	for left in ([2]bool{false, true}) {
		next, w, _ = run(z, dead, 11 * 32 + 1, 11 * 32 + 11, left)
		testing.expect(t, next == .NO_WAY && g.goal_is_shut_in(&w), "the goal is in the ring")
		next, w, _ = run(z, dead, 11 * 32 + 11, 11 * 32 + 1, left)
		testing.expect(t, next == .NO_WAY && !g.goal_is_shut_in(&w), "the letter is in the ring")
	}
	for &x in dead { x = 1 }
	dead[40], dead[50] = 0, 0
	next, _, _ = run(z, dead, 40, 50, false)
	testing.expect(t, next == .NO_WAY, "walled in on one single place")
}
body :: proc(h: g.Habits, crumbs: i32) -> ^g.Body {
	b := new(g.Body)
	n := 1024
	b.dead, b.goo, b.line, b.post, b.used = make([]u8, n), make([]i32, n), make([]u8, n), make([][2]u8, n), make([][4]u8, n)
	b.tube, b.hunger = {make([]g.Tube, n), make([]g.Tube, n)}, {make([]u8, n), make([]u8, n)}
	for &x in b.scent { x.mark, x.front = make([]g.Mark, n), make([]i32, n) }
	b.letters, b.memory, b.reports = make([]g.Armoured, 200), make([]g.Memory, 65536), make([]g.Report, 600)
	g.wake(b, 5, h, crumbs)
	return b
}
end_body :: proc(b: ^g.Body) {
	delete(b.dead); delete(b.goo); delete(b.line); delete(b.post); delete(b.used); for i in 0 ..< 2 { delete(b.tube[i]); delete(b.hunger[i]) }
	for x in b.scent { delete(x.mark); delete(x.front) }
	delete(b.letters); delete(b.memory); delete(b.reports); free(b)
}
@(test)
no_crumb_and_no_name_is_lost :: proc(t: ^testing.T) {
	d := Dice{9}
	for twins in ([2]bool{false, true}) {
		h := g.GOOD_HABITS
		h.twins, h.posts, h.slip = twins, twins, true
		b := body(h, 5); defer end_body(b)
		all := g.matter(b)
		testing.expect_value(t, all, 5 * 1023)
		Wound :: struct {at, r, till: int, name: u8}
		open: [dynamic]Wound; defer delete(open)
		came: [dynamic]u16; defer delete(came)
		sent := 0
		for tick in 0 ..< 3000 {
			if tick % 50 == 10 && tick < 2000 { w := Wound{int(roll(&d) % 1023), int(roll(&d) % 5), tick + 90, u8(roll(&d)) | 1}; g.tear(b, w.at, w.r, w.name); append(&open, w) }
			for i := len(open) - 1; i >= 0; i -= 1 { w := open[i]; if w.till == tick { g.close(b, w.at, w.r, w.name); unordered_remove(&open, i) } }
			if tick % 5 == 0 && tick < 2000 { if g.send(b, int(roll(&d) % 1023), int(roll(&d) % 1023), u16(tick + 1), u32(tick)) { sent += 1 } }
			g.live(b)
			testing.expect(t, g.matter(b) == all, "a crumb is gone")
			for r in b.reports[:b.n_reports] { testing.expect(t, r.news != .TORN_LETTER && r.news != .FELL_IN); if r.news == .ARRIVED { append(&came, r.letter.name); testing.expect(t, r.letter.load == u32(r.letter.name) - 1 && r.letter.at == r.letter.to) } }
		}
		seen: [4096]bool
		for c in came { testing.expect(t, !seen[c], "arrived twice"); seen[c] = true }
		testing.expectf(t, 10 * len(came) > 8 * sent, "%d of %d", len(came), sent)
		for a in b.dead[:1023] { testing.expect(t, a == 0) }
		for x in b.line { testing.expect(t, x == 0, "a line stays although its wound is closed") }
		if twins { testing.expect(t, b.split > 0 && b.verdicts > 0) }
	}
}
@(test)
who_goes_round_a_wound_takes_its_name :: proc(t: ^testing.T) {
	h := g.GOOD_HABITS
	h.twins, h.posts, h.tubes, h.wade, h.call = true, true, false, 1, 0
	b := body(h, 0); defer end_body(b)
	g.tear(b, 12 * 32 + 14, 4, 40) // two wounds that touch: one wall
	g.tear(b, 18 * 32 + 14, 4, 2)
	g.tear(b, 28 * 32 + 14, 2, 100) // another one that is not in the way
	g.send(b, 15 * 32 + 2, 15 * 32 + 28, 1, 0)
	between, twins := u8(0), 0
	for _ in 0 ..< 200 { g.live(b); for r in b.reports[:b.n_reports] { if r.news == .AGAIN { between = r.between; twins += 1 } } }
	testing.expect_value(t, twins, 1)
	testing.expect(t, between == 42 || between == 256 - 42, "the twins do not agree about what lies between them")
	testing.expect_value(t, b.verdicts, 1)
	testing.expect_value(t, bits.count_ones(b.dead[1023]), 1)

	// A wall across. Whoever goes round its right end crosses the line of a wound that lies aside twice, there and back, and must give the name back
	c := body(h, 0); defer end_body(c)
	for x in 4 ..< 28 { g.tear(c, 16 * 32 + x, 0, 3) }
	g.tear(c, 26 * 32 + 22, 1, 100)
	g.send(c, 20 * 32 + 15, 10 * 32 + 15, 1, 0)
	between, twins = 0, 0
	for _ in 0 ..< 200 { g.live(c); for r in c.reports[:c.n_reports] { if r.news == .AGAIN { between = r.between; twins += 1 } } }
	testing.expect_value(t, twins, 1)
	testing.expect(t, between == 72 || between == 256 - 72, "a name was not given back")
}

package tests

import "core:testing"
import g "../../bc-goldentimegel-a00/src"
import n "../src"

Dice :: struct {s: u64}
roll :: proc(d: ^Dice) -> u64 { d.s += 0x9E37_79B9_7F4A_7C15; z := d.s; z = (z ~ z >> 30) * 0xBF58_476D_1CE4_E5B9; z = (z ~ z >> 27) * 0x94D0_49BB_1331_11EB; return z ~ z >> 31 }
Shelf :: struct {t: n.Nest, e: n.Echo, w: n.Bench, keep: []g.Cell}
shelf :: proc(ks: []uint, seed: u64) -> (s: ^Shelf) {
	context.allocator = context.temp_allocator
	s = new(Shelf)
	total, m := n.places_of(ks), 1 << (2 * ks[0])
	fibres: [n.LAYERS][]g.Cell
	for k, i in ks { fibres[i] = make([]g.Cell, g.RUNGS_MAX << (2 * k)) }
	s.t = n.nest_on(ks, make([]g.Cell, n.rungs_of(ks) * total), make([]u32, total), fibres[:len(ks)])
	for i in 0 ..< len(ks) { for &x in s.e.at[i] { x = make([]i32, len(s.t.book[i].cells)) } }
	n.echoes(&s.t, &s.e)
	s.w = {{make([]u8, g.CHECKS_MAX * m), make([]g.Cell, g.CHECKS_MAX * m), make([]i32, g.CHECKS_MAX * m), make([]g.Cell, g.RUNGS_MAX * m), make([]u32, m)}, make([]u32, m), make([]u8, total), make([]u8, total), make([][n.LAYERS]u64, total)}
	d := Dice{seed}
	for r in 0 ..< 2 { for p in 0 ..< total { if n.exists(&s.t, p) { s.t.cells[r * total + p] = roll(&d) } } }
	n.settle(&s.t)
	s.keep = make([]g.Cell, len(s.t.cells))
	copy(s.keep, s.t.cells)
	return
}
same :: proc(s: ^Shelf) -> bool { for c, i in s.keep { if c != s.t.cells[i] { return false } }; return true }
lose_gel :: proc(s: ^Shelf, gel: int) { m := s.t.book[0].size.n; for p in gel * (m + 1) ..< gel * (m + 1) + m { s.t.lost[p] = 1 << uint(s.t.rungs) - 1; for r in 0 ..< s.t.rungs { s.t.cells[r * s.t.total + p] = 0xBAD } } }

@(test)
all_layers_keep_the_law_and_writing_does_too :: proc(t: ^testing.T) {
	for ks in ([][]uint{{5, 3}, {3, 3, 3}, {4, 3}}) {
		s := shelf(ks, 3)
		testing.expect(t, n.broken(&s.t) == 0)
		d := Dice{8}
		for _ in 0 ..< 40 { p := int(roll(&d) >> 32) & (s.t.total - 1); if n.exists(&s.t, p) { n.write(&s.t, &s.e, p, int(roll(&d) >> 63), roll(&d)) } }
		testing.expect(t, n.broken(&s.t) == 0 && !same(s))
		copy(s.keep, s.t.cells)
		n.settle(&s.t)
		testing.expect(t, same(s))
		s.t.cells[2 * s.t.total + 5] ~= 1
		testing.expect(t, n.broken(&s.t) > 0)
	}
	free_all(context.temp_allocator)
}
@(test)
gels_that_are_gone_come_back :: proc(t: ^testing.T) {
	s := shelf({4, 3}, 4)
	for gel in ([]int{0, 7, 8, 9, 20, 33, 34, 35, 36, 61, 62}) { lose_gel(s, gel) }
	f := n.mend(&s.t, &s.w)
	testing.expect(t, f.whole && same(s) && f.left == 0)
	free_all(context.temp_allocator)
}
@(test)
a_gel_that_talks_nonsense_is_overruled :: proc(t: ^testing.T) {
	s := shelf({5, 3}, 5)
	d := Dice{1}
	for gel in ([]int{3, 40, 41}) { for x in 0 ..< 1023 { for r in 0 ..< s.t.rungs { s.t.cells[r * s.t.total + gel << 10 + x] = roll(&d) } } }
	f := n.mend(&s.t, &s.w)
	testing.expect(t, f.whole && same(s))
	free_all(context.temp_allocator)
}
@(test)
too_much_is_said_to_be_too_much :: proc(t: ^testing.T) {
	s := shelf({3, 3}, 6)
	for gel in 0 ..< 55 { lose_gel(s, gel) }
	f := n.mend(&s.t, &s.w)
	testing.expect(t, !f.whole && f.left > 0)
	for c, i in s.keep { p := i & (s.t.total - 1); r := i >> 12; if s.t.lost[p] >> uint(r) & 1 == 0 { testing.expect(t, c == s.t.cells[i]) } } // what it still has is true
	free_all(context.temp_allocator)
}
@(test)
small_wounds_close_without_the_others :: proc(t: ^testing.T) {
	s := shelf({5, 3}, 7)
	for x in 0 ..< 400 { p := 5 << 10 + x; s.t.lost[p] = 1 << uint(s.t.first[1]) - 1 } // the big memory of these places is still there
	f := n.mend(&s.t, &s.w)
	testing.expect(t, f.whole && same(s) && f.alone == 1 && f.helped == 0)
	free_all(context.temp_allocator)
}
@(test)
neighbours_are_neighbours_on_the_picture :: proc(t: ^testing.T) {
	s := shelf({3, 3, 3}, 8)
	seen := make([]bool, s.t.total); defer delete(seen)
	for p in 0 ..< s.t.total {
		x, y := n.at_(&s.t, p)
		testing.expect(t, !seen[y * 512 + x]); seen[y * 512 + x] = true
		for way, w in ([4][2]int{{1, 0}, {0, 1}, {-1, 0}, {0, -1}}) {
			q := n.beside(&s.t, p, w)
			u, v := x + way.x, y + way.y
			if u < 0 || v < 0 || u > 511 || v > 511 { testing.expect(t, q == -1); continue }
			a, b := n.at_(&s.t, q)
			testing.expect(t, a == u && b == v)
		}
	}
	free_all(context.temp_allocator)
}
@(test)
half_torn_gels_have_two_rooms :: proc(t: ^testing.T) {
	s := shelf({3, 3}, 9)
	m := n.Rooms{&s.t, 64, make([]u8, 4096), make([]i32, 4096), make([]i32, 4096)}
	far, w, path := make([]i32, 4096), n.Small{make([]i32, 64), make([]i32, 64)}, make([]i32, 64)
	defer { delete(m.dead); delete(m.room); delete(m.queue); delete(far); delete(w.from); delete(w.queue); delete(path) }
	for &x, p in m.dead { x = u8(!n.exists(&s.t, p)) }
	for x in 0 ..< 64 { m.dead[(3 << 3 | x >> 3) << 6 | 4 << 3 | x & 7] = 1 } // a wall right across the picture, through the middle of eight gels
	for gel := 0; gel < 4096; gel += 64 { n.look_round(&m, gel) }
	a, b := 3 << 9 | 1 << 3, 3 << 9 | 6 << 3
	testing.expect(t, m.room[a] != m.room[b])
	n.call_out(&m, b, far)
	next, _ := n.plan(&m, far, a, b, &w, path)
	testing.expect(t, next == .NO_WAY)
	hole := (3 << 3 | 7) << 6 | 4 << 3 | 2 // one door, far away
	m.dead[hole] = 0
	n.look_round(&m, hole &~ 63)
	n.call_out(&m, b, far)
	at, steps := a, 0
	for { nx, k := n.plan(&m, far, at, b, &w, path); if nx != .STEP { testing.expect(t, nx == .ARRIVED); break }; steps += k; at = int(path[k - 1]) }
	testing.expect(t, steps == 58 + 5 + 58)
	free_all(context.temp_allocator)
}

package tests

import "core:testing"
import n "../src"

// Spoils the nest in several ways, without telling where, and counts how often it is whole again. Never may it say so when it is not.
hard :: proc(t: ^testing.T, ks: []uint, cells_wrong, gels_wrong, cells_gone, times: int) -> (cured: int) {
	s := shelf(ks, 21)
	for i in 0 ..< times {
		copy(s.t.cells, s.keep)
		for &l in s.t.lost { l = 0 }
		d := Dice{u64(1000 * i + cells_wrong + 7 * gels_wrong)}
		lies: [64]bool
		for &x in lies { x = int(roll(&d) % 1000) < gels_wrong }
		for p in 0 ..< s.t.total { if n.exists(&s.t, p) { for r in 0 ..< s.t.rungs {
			c := &s.t.cells[r * s.t.total + p]
			x := int(roll(&d) % 1000)
			if lies[p >> s.t.shift[1] & 63] || x < cells_wrong { c^ = roll(&d) } else if x < cells_wrong + cells_gone { c^ = 0; s.t.lost[p] |= 1 << uint(r) }
		} } }
		f := n.mend(&s.t, &s.w)
		testing.expect(t, !f.whole || same(s))
		cured += int(f.whole)
	}
	return
}
@(test)
wrong_cells_and_lying_gels :: proc(t: ^testing.T) {
	a := [6]int{hard(t, {3, 3}, 250, 0, 0, 8), hard(t, {3, 3}, 280, 0, 0, 8), hard(t, {4, 3}, 330, 0, 0, 2), hard(t, {3, 3}, 0, 200, 0, 8), hard(t, {3, 3}, 30, 80, 150, 8), hard(t, {4, 3}, 40, 120, 150, 3)}
	testing.expect_value(t, a, [6]int{8, 2, 2, 7, 4, 0})
	free_all(context.temp_allocator)
}
@(test)
far_too_much_is_never_called_whole :: proc(t: ^testing.T) {
	for much in ([]int{380, 450}) { testing.expect(t, hard(t, {3, 3}, much, 0, 0, 4) < 4) }
	hard(t, {3, 3}, 0, 450, 0, 5)
	hard(t, {3, 3}, 200, 300, 200, 5)
	free_all(context.temp_allocator)
}
@(test)
the_price_is_counted :: proc(t: ^testing.T) {
	s := shelf({4, 3}, 22)
	d := Dice{4}
	for i in 0 ..< 20 {
		copy(s.keep, s.t.cells)
		p := i * 700 + 3
		if !n.exists(&s.t, p) { continue }
		touched, differs := n.write(&s.t, &s.e, p, i & 1, roll(&d) | 1), 0
		for c, j in s.keep { differs += int(c != s.t.cells[j]) }
		testing.expect_value(t, touched, differs)
	}
	free_all(context.temp_allocator)
}
@(test)
no_letter_walks_in_circles :: proc(t: ^testing.T) {
	s := shelf({3, 3}, 23)
	m := n.Rooms{&s.t, 64, make([]u8, 4096), make([]i32, 4096), make([]i32, 4096)}
	far, w, path := make([]i32, 4096), n.Small{make([]i32, 64), make([]i32, 64)}, make([]i32, 64)
	defer { delete(m.dead); delete(m.room); delete(m.queue); delete(far); delete(w.from); delete(w.queue); delete(path) }
	d := Dice{6}
	for _ in 0 ..< 12 {
		for &x, p in m.dead { x = u8(!n.exists(&s.t, p) || roll(&d) % 100 < 37) }
		for gel := 0; gel < 4096; gel += 64 { n.look_round(&m, gel) }
		for _ in 0 ..< 6 {
			goal := int(roll(&d) % 4096)
			n.call_out(&m, goal, far)
			for _ in 0 ..< 20 {
				at := int(roll(&d) % 4096)
				if m.dead[at] != 0 { continue }
				doors, gone := 0, false
				for { next, k := n.plan(&m, far, at, goal, &w, path); if next == .NO_WAY { gone = true; break }; if next != .STEP { break }; at = int(path[k - 1]); doors += 1; if doors > 4096 { break } }
				testing.expect(t, doors <= 4096 && (m.dead[goal] == 0 || gone))
			}
		}
	}
	free_all(context.temp_allocator)
}

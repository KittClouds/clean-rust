package tests

import "core:testing"
import g "../../bc-goldentimegel-a00/src"
import n "../../bc-goldentimegel-a01/src"
import tt "../../twintsugi-beam-a001/src"
import m "../src"

Dice :: struct {s: u64}
roll :: proc(d: ^Dice) -> u64 { d.s += 0x9E37_79B9_7F4A_7C15; z := d.s; z = (z ~ z >> 30) * 0xBF58_476D_1CE4_E5B9; z = (z ~ z >> 27) * 0x94D0_49BB_1331_11EB; return z ~ z >> 31 }
Bed :: struct {t: n.Nest, e: n.Echo, w: n.Bench, b: ^g.Body, d: m.Dreamer, keep: []g.Cell, homes: [64]m.Home, who: [64]bool}
bed :: proc(seed: u64) -> (s: ^Bed) {
	context.allocator = context.temp_allocator
	s = new(Bed)
	fibres: [n.LAYERS][]g.Cell; for i in 0 ..< 2 { fibres[i] = make([]g.Cell, g.RUNGS_MAX * 64) }
	s.t = n.nest_on({3, 3}, make([]g.Cell, 12 * 4096), make([]u32, 4096), fibres[:2])
	for i in 0 ..< 2 { for &x in s.e.at[i] { x = make([]i32, len(s.t.book[i].cells)) } }
	n.echoes(&s.t, &s.e)
	s.w = {{make([]u8, g.CHECKS_MAX * 64), make([]g.Cell, g.CHECKS_MAX * 64), make([]i32, g.CHECKS_MAX * 64), make([]g.Cell, g.RUNGS_MAX * 64), make([]u32, 64)}, make([]u32, 64), make([]u8, 4096), make([]u8, 4096), make([][n.LAYERS]u64, 4096)}
	b := new(g.Body); s.b = b
	b.dead, b.goo, b.line, b.post, b.used = make([]u8, 4096), make([]i32, 4096), make([]u8, 4096), make([][2]u8, 4096), make([][4]u8, 4096)
	b.tube = {make([]g.Tube, 4096), make([]g.Tube, 4096)}
	b.hunger = {make([]u8, 4096), make([]u8, 4096)}
	b.letters, b.memory, b.reports = make([]g.Armoured, 256), make([]g.Memory, 65536), make([]g.Report, 768)
	for &x in b.scent { x.mark, x.front = make([]g.Mark, 4096), make([]i32, 4096) }
	g.wake(b, 6, g.GOOD_HABITS, 4)
	s.d = {&s.t, &s.e, &s.w, b, make([]i32, 4096)}
	d := Dice{seed}
	for p in 0 ..< 4096 { x, y := n.at_(&s.t, p); f := y * 64 + x; s.d.flat[p] = i32(f); if !n.exists(&s.t, p) { b.dead[f] = 1; b.goo[f] = 0; continue }; s.t.cells[p], s.t.cells[4096 + p] = roll(&d), roll(&d) }
	n.settle(&s.t)
	for i in 0 ..< 1500 { if i % 6 == 0 { a := []int{5 << 6 | 5, 50 << 6 | 9, 40 << 6 | 52, 11 << 6 | 44}; k := i / 6 % 4; g.send(b, a[k], a[(k + 1) % 4], u16(i + 1), 1) }; g.live(b) }
	m.note(&s.d)
	s.keep = make([]g.Cell, len(s.t.cells)); copy(s.keep, s.t.cells)
	return
}
same :: proc(s: ^Bed) -> bool { for c, i in s.keep { if c != s.t.cells[i] { return false } }; return true }

@(test)
the_byte_is_twintsugis :: proc(t: ^testing.T) {
	for x in 0 ..< 256 {
		c := tt.TwinTsugi_1B(x)
		v, st := tt.tt1_heal(&c)
		mine, sure := m.word(m.Home(x))
		testing.expect(t, sure == (st != .CONTESTED_2BIT) && v == mine)
		for news in 0 ..< 8 {
			a, b := tt.TwinTsugi_1B(x), m.Home(x)
			tt.tt1_observe(&a, u8(news))
			m.tell(&b, u8(news))
			testing.expect(t, u8(a) == u8(b))
		}
	}
}
@(test)
old_words_need_three_hearings :: proc(t: ^testing.T) {
	for old in 0 ..< 8 { for news in 0 ..< 8 {
		h := m.home_of(u8(old), 0)
		m.tell(&h, u8(news)); m.tell(&h, u8(news))
		v, _ := m.word(h); testing.expect(t, int(v) == old)
		m.tell(&h, u8(news)); v, _ = m.word(h); testing.expect(t, int(v) == news)
		for bit in 0 ..< 6 { x, sure := m.word(m.Home(u8(h) ~ 1 << uint(bit))); testing.expect(t, sure && x == v) }
	} }
}
@(test)
who_forgets_is_told_again :: proc(t: ^testing.T) {
	s := bed(3)
	before, roads := g.matter(s.b), m.bound(s.b)
	testing.expect(t, roads > 1000)
	dice := u64(5)
	testing.expect(t, m.fall_asleep(&s.d, s.homes[:], false, 31, &dice, s.who[:]) == 31)
	m.forget(&s.d, s.who[:])
	testing.expect(t, g.matter(s.b) == before && m.bound(s.b) < roads && !same(s))
	for p in 0 ..< 4096 { if s.who[p >> 6] { testing.expect(t, s.t.cells[p] == 0 && m.anatomy(&s.d, p) == 0) } }
	testing.expect(t, m.recall(&s.d) && same(s))
	m.put_back(&s.d)
	for _ in 0 ..< 60 { g.live(s.b) }
	for p in 0 ..< 4096 { if n.exists(&s.t, p) { testing.expect(t, m.anatomy(&s.d, p) == s.keep[p] & 3) } } // the old roads stand again
	testing.expect(t, g.matter(s.b) == before)
	free_all(context.temp_allocator)
}
@(test)
new_roads_are_written_and_nothing_else :: proc(t: ^testing.T) {
	s := bed(4)
	for p in 0 ..< 4096 { s.who[p >> 6] = p >> 6 & 7 == 3 && p >> 9 < 7 }
	m.forget(&s.d, s.who[:])
	testing.expect(t, m.recall(&s.d) && m.note(&s.d) > 0 && m.note(&s.d) == 0 && n.broken(&s.t) == 0)
	for p in 0 ..< 4096 { if n.exists(&s.t, p) { testing.expect(t, s.t.cells[p] &~ 3 == s.keep[p] &~ 3 && s.t.cells[4096 + p] == s.keep[4096 + p] && s.t.cells[p] & 3 == m.anatomy(&s.d, p)) } }
	free_all(context.temp_allocator)
}
@(test)
nobody_sleeps_whom_the_others_cannot_wake :: proc(t: ^testing.T) {
	s := bed(6)
	dice := u64(9)
	most := m.fall_asleep(&s.d, s.homes[:], false, 63, &dice, s.who[:])
	testing.expect(t, most >= 36 && most < 63 && m.can_wake(&s.d, s.who[:]))
	m.forget(&s.d, s.who[:])
	testing.expect(t, m.recall(&s.d) && same(s))
	for x in 0 ..< 63 { if !s.who[x] { s.who[x] = true; testing.expect(t, !m.can_wake(&s.d, s.who[:])); s.who[x] = false } } // one more would be too many, whoever it is
	for &x in s.who[:63] { x = true }
	m.forget(&s.d, s.who[:])
	testing.expect(t, !m.recall(&s.d))
	free_all(context.temp_allocator)
}
@(test)
old_roads_dream_first :: proc(t: ^testing.T) {
	s := bed(7)
	s.homes[20], s.homes[33] = m.home_of(7, 0), m.home_of(5, 2)
	dice := u64(1)
	testing.expect(t, m.fall_asleep(&s.d, s.homes[:], true, 8, &dice, s.who[:]) == 2 && s.who[20] && s.who[33])
	passed: [64]i32
	for &x in passed { x = 1000 }
	road := 0; for r in 0 ..< 64 { for p in r << 6 ..< (r + 1) << 6 { if m.anatomy(&s.d, p) != 0 { road = r } } }
	passed[road] = 0
	for _ in 0 ..< 3 { m.speak(&s.d, passed[:], s.homes[:]); for &x, i in passed { x = 0 if i == road else 100000 } }
	for h, i in s.homes { v, _ := m.word(h); testing.expect(t, v == (7 if i == road else 0)) } // roads that nobody walks, against busy ones and none at all
	free_all(context.temp_allocator)
}
@(test)
only_what_is_better_is_better :: proc(t: ^testing.T) {
	old := m.Cost{1000, 220, 200}
	testing.expect(t, m.better({980, 220, 200}, old) && !m.better({981, 220, 200}, old) && !m.better(old, old))
	testing.expect(t, m.better({1000, 1078, 1000}, old) && !m.better({1000, 1079, 1000}, old)) // compared as a ratio, not as a sum
	testing.expect(t, !m.better({700, 223, 200}, old) && m.better({700, 222, 200}, old) && !m.better({1011, 180, 200}, old) && m.better({1010, 180, 200}, old))
	testing.expect(t, !m.better({1, 1, 0}, old) && !m.better(old, {}))
}

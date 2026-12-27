package tests

import "core:testing"
import g "../../bc-goldentimegel-a00/src"
import h "../../bc-goldentimegel-a03/src"
import r "../src"

@(test)
a_young_head_knows_only_the_last_letters :: proc(t: ^testing.T) {
	c: h.Cell
	for _ in 0 ..< 60 { h.wrote(&c, 3, {}); h.came(&c, 2) }
	for _ in 0 ..< 6 { h.wrote(&c, 5, {}) }
	old := h.rates(&c, {})
	testing.expect(t, h.favourite(&c.slow[0]) == 3 && old[3] > 2 * old[5])
	r.young_head(&c)
	now := h.rates(&c, {})
	testing.expect(t, h.favourite(&c.slow[0]) == 5 && now[5] > 3 * now[3] && now[2] < old[2])
	testing.expect(t, now == h.rates(&c, {quick = true}))
	fast := c.fast; r.young_head(&c); testing.expect(t, c.fast == fast && c.slow == fast)
}
@(test)
young_feet_leave_goo_and_nothing_else :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	N :: 4096
	b := new(g.Body)
	b.dead, b.goo, b.line, b.post, b.used = make([]u8, N), make([]i32, N), make([]u8, N), make([][2]u8, N), make([][4]u8, N)
	b.tube, b.hunger = {make([]g.Tube, N), make([]g.Tube, N)}, {make([]u8, N), make([]u8, N)}
	b.letters, b.memory, b.reports = make([]g.Armoured, 256), make([]g.Memory, 65536), make([]g.Report, 768)
	for &x in b.scent[:8] { x.mark, x.front = make([]g.Mark, N), make([]i32, N) }
	hab := g.GOOD_HABITS; hab.life = 1
	g.wake(b, 6, hab, 4)
	d := h.Ground{b, {make([]u8, N), make([]u8, N)}, make([]i32, N), make([]i32, N)}
	w := h.Web{size = b.size}
	places := [8]i32{520, 550, 1300, 1330, 2100, 2130, 2900, 2930}
	for &a, i in w.at { a = places[i] if i < 8 else -1 }
	for &x, i in w.thread { x.n, x.by[0], x.by[1] = 2, u8(i), u8((i + 3) & 7) }
	for h.turn(&w) {}
	to := h.hands(&w)
	h.lay(&d, &w.at, &to)
	g.send(b, 520, 2930, 1, 1)
	for _ in 0 ..< 40 { g.live(b); h.tend(&d) }
	m := g.matter(b)
	closed := 0; for q in b.tube { for x in q { closed += int(x.thick >= g.CLOSED) } }
	homes := 0; for a in w.at[8:] { homes += int(a >= 0) }
	testing.expect(t, closed > 50 && homes > 0)
	r.young_feet(b, &w, &d)
	testing.expect(t, g.matter(b) == m && h.road_length(&w) == 0)
	for q in b.tube { for x in q { testing.expect(t, x == {}) } }
	for q in d.want { for x in q { testing.expect(t, x == 0) } }
	for a, i in w.at { testing.expect(t, a == (places[i] if i < 8 else -1)) }
	for x in w.thread { testing.expect(t, x.n == 0) }
	came := false // the letter that was under way wades on
	for _ in 0 ..< 400 { g.live(b); h.tend(&d); for x in b.reports[:b.n_reports] { came ||= x.news == .ARRIVED } }
	testing.expect(t, came && g.matter(b) == m)
	left := 0; for q in b.tube { for x in q { left += int(x.thick >= g.CLOSED) } }
	testing.expect(t, left == 0) // nobody holds a hand, nothing is kept
	free_all(context.temp_allocator)
}

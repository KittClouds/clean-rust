package tests

import "core:testing"
import g "../../bc-goldentimegel-a00/src"
import h "../src"

Dice :: struct {s: u64}
roll :: proc(d: ^Dice) -> u64 { d.s += 0x9E37_79B9_7F4A_7C15; z := d.s; z = (z ~ z >> 30) * 0xBF58_476D_1CE4_E5B9; z = (z ~ z >> 27) * 0x94D0_49BB_1331_11EB; return z ~ z >> 31 }
below :: proc(d: ^Dice, x: int) -> int { return int(roll(d) >> 33) % x }
town :: proc(d: ^Dice) -> (w: h.Web) {
	w.size = g.size_of_sheet(6)
	for &a, i in w.at { if i >= h.STATIONS { a = -1; continue }; for { a = i32(below(d, w.size.n)); ok := true; for b in w.at[:i] { ok &&= b != a }; if ok { break } } }
	for &a in w.site { a = i32(below(d, w.size.n)) }
	for &t, i in w.thread { t.n, t.by[0], t.by[1] = 2, u8(i), u8((i + 1 + below(d, 7)) & 7) }
	return
}
xy :: proc(w: ^h.Web, i: int) -> [2]int { return {int(w.at[i]) & 63, int(w.at[i]) >> 6} }
// Everything a web may never be.
sound :: proc(t: ^testing.T, w: ^h.Web) {
	for &th, k in w.thread {
		if th.n == 0 { continue }
		testing.expect(t, th.n >= 2 && th.n <= h.LONG && int(th.by[0]) == k && int(th.by[th.n - 1]) < h.STATIONS)
		for a, i in th.by[:th.n] { testing.expect(t, w.at[a] >= 0 && int(w.at[a]) < w.size.n); for b in th.by[i + 1:th.n] { testing.expect(t, a != b) } }
	}
}
@(test)
no_turn_makes_roads_longer_and_everybody_comes_to_rest :: proc(t: ^testing.T) {
	d := Dice{1}
	for _ in 0 ..< 600 {
		w := town(&d)
		ends: [8]u8; for x, i in w.thread { ends[i] = x.by[1] }
		was, way := h.road_length(&w), 0
		turns := 0
		for h.turn(&w) { now := h.road_length(&w); testing.expect(t, now <= was); was = now; turns += 1; if turns > 400 { break } }
		testing.expect(t, turns <= 400)
		sound(t, &w)
		to := h.hands(&w)
		for x, i in w.thread { testing.expect(t, x.by[x.n - 1] == ends[i]) }
		for i in h.STATIONS ..< h.NODES { // a crossroads in the middle of its hands, on either axis
			if w.at[i] < 0 { testing.expect(t, card(to[i]) == 0); continue }
			testing.expect(t, card(to[i]) >= 3)
			for axis in 0 ..< 2 { more, less := 0, 0; for j in to[i] { a, b := xy(&w, i)[axis], xy(&w, j)[axis]; more += int(b > a); less += int(b < a) }; testing.expect(t, 2 * more <= card(to[i]) && 2 * less <= card(to[i])) }
		}
		_ = way
	}
}
@(test)
two_who_go_the_same_way_share_it :: proc(t: ^testing.T) {
	w := h.Web{size = g.size_of_sheet(6)}
	for &a, i in w.at { a = i32(i << 6 | 60) if i < 8 else -1 }
	w.at[0], w.at[1], w.at[2] = 30 << 6 | 5, 20 << 6 | 40, 40 << 6 | 40
	w.thread[0] = {2, {0 = 0, 1 = 1}}; w.thread[2] = {2, {0 = 2, 1 = 0}}
	for h.turn(&w) {}
	testing.expect(t, h.road_length(&w) == 35 + 20 && w.at[h.NODES - 1] < 0)
	home := -1; for a, i in w.at[8:] { if a >= 0 { home = i + 8 } }
	testing.expect(t, home >= 0 && w.at[home] == 30 << 6 | 40)
	a := town(&Dice{3}); a.alone = true; was := h.road_length(&a); testing.expect(t, !h.turn(&a) && h.road_length(&a) == was)
	used := 0 // homes that cannot walk stay on their sites, are used, and shorten the roads a little
	for k in 0 ..< 20 {
		s := town(&Dice{u64(40 + k)}); s.spread = true; long := h.road_length(&s)
		for _ in 0 ..< 200 { if !h.turn(&s) { break } }
		n := 0; for x, i in s.at[8:] { n += int(x >= 0); testing.expect(t, x < 0 || x == s.site[i + 8]) }
		testing.expect(t, n == 0 || h.road_length(&s) < long); used += n
	}
	testing.expect(t, used >= 20)
}
@(test)
a_web_stays_sound_whatever_is_asked :: proc(t: ^testing.T) {
	d := Dice{5}
	w := town(&d)
	most := 0
	for _ in 0 ..< 6000 {
		i := below(&d, 8)
		rate: [8]int
		for &x, j in rate { if j != i { x = below(&d, 300) if below(&d, 3) == 0 else 0 } }
		if below(&d, 9) == 0 { h.let_go(&w, i) }
		if below(&d, 20) == 0 { h.decide(&w, i, &rate, false) } else { h.decide(&w, i, &rate) }
		for _ in 0 ..< below(&d, 6) { h.turn(&w) }
		if below(&d, 50) == 0 { for { q := i32(below(&d, w.size.n)); ok := true; for a in w.at { ok &&= a != q }; if ok { w.at[i] = q; break } } }
		sound(t, &w)
		n := 0; for a in w.at[8:] { n += int(a >= 0) }; most = max(most, n)
	}
	testing.expect(t, most >= 5)
}
@(test)
why_knows_five_reasons :: proc(t: ^testing.T) {
	w := h.Web{size = g.size_of_sheet(6)}
	for &a, i in w.at { a = i32((i * 7) << 6 | 60) if i < 8 else -1 }
	w.at[0], w.at[1], w.at[2] = 30 << 6 | 5, 30 << 6 | 35, 31 << 6 | 20
	r: h.Reason; c: bool
	r, c = h.decide(&w, 0, &[8]int{1 = 10}); testing.expect(t, r == .NOT_WORTH_IT && !c)
	r, c = h.decide(&w, 0, &[8]int{1 = 10, 2 = 9, 3 = 9, 4 = 9}); testing.expect(t, r == .NO_WORDS && !c)
	r, c = h.decide(&w, 0, &[8]int{1 = 256}); testing.expect(t, r == .SURE && c && h.road_length(&w) == 30)
	r, c = h.decide(&w, 0, &[8]int{1 = 256}); testing.expect(t, r == .SURE && !c)
	r, c = h.decide(&w, 1, &[8]int{0 = 256}); testing.expect(t, r == .NOTHING_LEFT && c && h.road_length(&w) == 30)
	w.thread[0], w.thread[1] = {}, {}
	w.thread[2] = {2, {0 = 2, 1 = 1}} // 2 leads to 1, with a small detour
	r, c = h.decide(&w, 0, &[8]int{1 = 256}); testing.expect(t, r == .NEEDS_A_FRIEND && c && w.thread[0].by[1] == 2)
	r, c = h.decide(&w, 0, &[8]int{1 = 10}); testing.expect(t, r != .SURE && h.road_length(&w) <= 16 + 16)
}
@(test)
a_young_mind_forgets_the_old_friend :: proc(t: ^testing.T) {
	c, old: h.Cell
	for i in 0 ..< 60 { testing.expect(t, h.wrote(&c, 3, h.BORN) == (i == 3)); h.wrote(&old, 3, {}) }
	testing.expect(t, h.favourite(&c.slow[0]) == 3 && h.rates(&c, {})[3] > 200)
	for k in 0 ..< 3 { testing.expect(t, !h.wrote(&c, 1 + k & 1, h.BORN)) } // strays do not count
	h.wrote(&c, 3, h.BORN)
	n := 0
	for !h.wrote(&c, 5, h.BORN) { n += 1; h.wrote(&old, 5, {}); if n > 20 { break } }
	testing.expect(t, n >= 3 && n <= 5 && h.favourite(&c.slow[0]) == 5 && h.favourite(&old.slow[0]) == 3)
	h.came(&c, 2); testing.expect(t, h.rates(&c, {})[2] > 0 && h.rates(&c, {quick = true})[2] > h.rates(&c, {})[2])
	before := h.rates(&c, h.BORN)[5]; for _ in 0 ..< 40 { testing.expect(t, !h.wrote(&c, -1, h.BORN)) }
	testing.expect(t, h.rates(&c, h.BORN)[5] < before >> 1)
}
body :: proc() -> (b: ^g.Body, d: h.Ground) {
	context.allocator = context.temp_allocator
	b = new(g.Body)
	N :: 4096
	b.dead, b.goo, b.line, b.post, b.used = make([]u8, N), make([]i32, N), make([]u8, N), make([][2]u8, N), make([][4]u8, N)
	b.tube = {make([]g.Tube, N), make([]g.Tube, N)}
	b.hunger = {make([]u8, N), make([]u8, N)}
	b.letters, b.memory, b.reports = make([]g.Armoured, 256), make([]g.Memory, 65536), make([]g.Report, 768)
	for &x in b.scent { x.mark, x.front = make([]g.Mark, N), make([]i32, N) }
	hab := g.GOOD_HABITS; hab.life = 1
	g.wake(b, 6, hab, 4)
	return b, {b, {make([]u8, N), make([]u8, N)}, make([]i32, N), make([]i32, N)}
}
closed :: proc(d: ^h.Ground) -> (wanted, there, other: int) {
	for w in 0 ..< 2 { for x, p in d.want[w] { c := d.b.tube[w][p].thick >= g.CLOSED; wanted += int(x > 0); there += int(x > 0 && c); other += int(x == 0 && c) } }
	return
}
@(test)
roads_grow_where_hands_are_held_and_fade_where_not :: proc(t: ^testing.T) {
	b, d := body()
	dice := Dice{9}
	w := town(&dice)
	for h.turn(&w) {}
	m := g.matter(b)
	to := h.hands(&w)
	h.lay(&d, &w.at, &to)
	wanted, _, _ := closed(&d)
	testing.expect(t, wanted == h.road_length(&w))
	for _ in 0 ..< 200 { g.live(b); h.tend(&d) }
	a, there, other := closed(&d)
	testing.expect(t, a == there && other == 0 && g.matter(b) == m)
	// a hole on the road: the new road goes round it
	middle := 30 << 6 | 30
	g.tear(b, middle, 6, 1)
	h.lay(&d, &w.at, &to)
	for x in d.want { for y, p in x { if y == h.ALWAYS { testing.expect(t, b.dead[p] == 0) } } }
	for &x in w.thread { x = {} }
	to = h.hands(&w)
	h.lay(&d, &w.at, &to)
	for _ in 0 ..< 400 { g.live(b); h.tend(&d) }
	a, there, other = closed(&d)
	testing.expect(t, a == 0 && other == 0)
	left := 0; for q in b.tube { for x in q { left += int(x.thick) } }
	testing.expect(t, left < 13 * h.road_length(&w) + 13 * 200 && g.matter(b) == m)
	free_all(context.temp_allocator)
}
@(test)
every_letter_comes_though_all_roads_melt :: proc(t: ^testing.T) {
	b, d := body()
	dice := Dice{12}
	w := town(&dice)
	for h.turn(&w) {}
	to := h.hands(&w)
	h.lay(&d, &w.at, &to)
	m := g.matter(b)
	sent, came := 0, 0
	for tick in 0 ..< 3000 {
		if tick % 400 == 399 { for q in 0 ..< 2 { for &x, p in b.tube[q] { b.goo[p] += i32(x.thick); x = {} } } }
		if tick < 2600 && tick & 7 == 0 { i := tick >> 3 & 7; sent += int(g.send(b, int(w.at[i]), int(w.at[w.thread[i].by[w.thread[i].n - 1]]), u16(tick + 1), 7)) }
		g.live(b); h.tend(&d)
		for x in b.reports[:b.n_reports] { testing.expect(t, x.news == .ARRIVED); came += 1 }
	}
	testing.expect(t, sent == 325 && came == sent && g.matter(b) == m)
	free_all(context.temp_allocator)
}

package sure_test

import hi "../../harmonia-invents-a001/src"
import tr "../../harmonia-trio-a001/src"
import ha "../../harmonia/src"
import pr "../../prismatic/src"
import hs "../src"
import "core:math/bits"
import "core:testing"

// A box with words by lot that falls silent when more than `reach` wires are wrong, plugged in by lot if wanted.
Box :: struct {voice: [128]u64, words, reach: int}
Stage :: struct {
	box:   Box,
	n:     ha.Neighbour,
	z:     tr.Table,
	own:   hi.Bed,
	x:     [2][tr.LISTEN]u64,
	truth: [2][tr.LISTEN]u16,
	shelf: ^hi.Shelf,
	best:  hi.Find,
	album: hi.Album,
	asked: int,
}
set_up :: proc(seed: u32, wires, words, reach: int, lot: bool) -> ^Stage {
	s := new(Stage)
	d := ha.dice_from(seed)
	s.box.words, s.box.reach = words, reach
	for &v in s.box.voice[:words] { v = u64(ha.roll(&d)) & ha.low_wires(wires) }
	s.n = {
		wires = wires, words = words, inside = &s.box,
		wake = proc "contextless" (p: rawptr) {},
		say = proc "contextless" (p: rawptr, w: u16) -> u64 { return (^Box)(p).voice[w] },
		hear = proc "contextless" (p: rawptr, x: u64) -> u16 {
			b := (^Box)(p)
			word, least := ha.NOBODY, b.reach + 1
			for v, i in b.voice[:b.words] { if off := int(bits.count_ones(v ~ x)); off < least { word, least = u16(i), off } }
			return word
		},
	}
	order: [ha.WIRES]u8
	for i in 0 ..< wires { order[i] = u8(i) }
	if lot { for i := wires - 1; i > 0; i -= 1 { j := ha.below(&d, i + 1); order[i], order[j] = order[j], order[i] } }
	sky := ha.sky_start({"", 4, 20, 0, 0, false, 1}, &s.n, seed)
	for part in 0 ..< 2 { for t in 0 ..< tr.LISTEN {
		plain: u64
		plain, s.truth[part][t] = ha.blow(&sky, &s.n)
		for i in 0 ..< wires { s.x[part][t] |= plain >> uint(i) & 1 << order[i] }
	} }
	s.shelf = hi.make_shelf(wires)
	s.own.world = s.x[0]
	s.best = hi.invent(&s.own, s.shelf, &s.album, ha.REST, &s.n)
	tr.meet(&s.z.bed, &s.x[0], &s.n)
	return s
}
take_down :: proc(s: ^Stage) {
	for v in ([]^hi.View{&s.z.blind.view[0], &s.z.blind.view[1], &s.own.view[0], &s.own.view[1]}) { delete(v.row) }
	hi.free_shelf(s.shelf)
	free(s)
}
answer :: proc "contextless" (data: rawptr, at: int) -> u16 { s := (^Stage)(data); s.asked += 1; return s.truth[0][at] }
THREE :: tr.Company{.RECIPES, .FERRYMAN, .PRISMATIC}
live :: proc(s: ^Stage, habit: hs.Habits, allowed := tr.ALLOWED, by_chance := false) -> hs.Result {
	s.asked = 0
	tr.think(&s.z, THREE, &s.own, &s.best, &s.album, s.shelf, &s.n, 5)
	return hs.decide(&s.z, ha.REST, &s.x[1], tr.LISTEN, &s.n, {s, answer, allowed, by_chance}, habit)
}
right_with :: proc(s: ^Stage, f: ^tr.Idea) -> (right: int) {
	x := s.x[1]
	tr.dress(f, x[:], tr.LISTEN, s.n.wires)
	b := ha.body_start()
	for v, t in x { word, _ := ha.together(f.shape, &b, &s.n, v); right += int(word == s.truth[1][t]) }
	return
}

@(test)
without_the_new_habit_she_is_the_old_one :: proc(t: ^testing.T) {
	for seed in u32(1) ..= 4 {
		s := set_up(seed, 20, 32, 2 + int(seed), true)
		defer take_down(s)
		mine := live(s, {})
		tr.think(&s.z, THREE, &s.own, &s.best, &s.album, s.shelf, &s.n, 5)
		old := tr.decide(&s.z, THREE, ha.REST, &s.x[1], tr.LISTEN, &s.n, {s, answer, tr.ALLOWED, false})
		testing.expect(t, mine.idea == old.idea && mine.new == old.new && mine.asked == old.asked && mine.says == old.says && mine.tried == 0)
	}
}

@(test)
beside_a_shy_box_asking_on_wins :: proc(t: ^testing.T) {
	old, sure, silent := 0, 0, 0
	for seed in u32(11) ..= 16 {
		s := set_up(seed, 30, 128, 2, true)
		defer take_down(s)
		a, b := live(s, {}), live(s, hs.UNTIL_SURE)
		silent += int(a.asked < 4 && !a.new)
		if a.new { old += right_with(s, &a.idea) }
		if b.new { sure += right_with(s, &b.idea) }
	}
	testing.expectf(t, silent >= 2, "the old one gave up in %d lives", silent) // else this test shows nothing
	testing.expectf(t, sure >= old + 1000, "old %d, sure %d of 6144", old, sure)
}

@(test)
nothing_ends_the_asking_until_something_sounds_right :: proc(t: ^testing.T) {
	early := 0
	for seed in u32(21) ..= 26 {
		s := set_up(seed, 30, 128, 1 + int(seed & 3), true)
		defer take_down(s)
		r := live(s, hs.UNTIL_SURE)
		testing.expect(t, r.asked == s.asked && r.asked <= tr.ALLOWED)
		if r.asked == tr.ALLOWED { continue }
		early += 1
		f := r.idea
		testing.expect(t, tr.world_says(&s.z.bed, &s.x[0], 0, ha.REST, &f, &s.n) != .NO)
		testing.expect(t, r.tried > 0)
	}
	testing.expect(t, early > 0)
}

@(test)
where_all_is_well_nobody_asks_longer :: proc(t: ^testing.T) {
	for seed in u32(31) ..= 33 {
		s := set_up(seed, 20, 16, 5, false)
		defer take_down(s)
		a, b, all := live(s, {}), live(s, hs.UNTIL_SURE), live(s, {.SPEND, .GO_ON, .DARE})
		testing.expect(t, a.asked == b.asked && b.asked < 8 && !b.new)
		testing.expect_value(t, all.asked, 8)
	}
}

@(test)
every_part_of_the_habit_is_needed :: proc(t: ^testing.T) {
	never: [3]bool = true
	parts := [3]hs.Habits{{.GO_ON, .DARE}, {.TRY_ON, .DARE}, {.TRY_ON, .GO_ON}}
	for seed in u32(41) ..= 52 {
		s := set_up(seed, 30, 128, 1 + int(seed % 3), true)
		defer take_down(s)
		whole := live(s, hs.UNTIL_SURE)
		for p, k in parts { if live(s, p).asked < whole.asked { never[k] = false } }
		if never == false { break }
	}
	testing.expectf(t, never == false, "without this part she asked no less: %v", never)
}

@(test)
the_deciding_ticks_are_not_looked_at_before_the_end :: proc(t: ^testing.T) {
	early := 0 // where she uses all questions anyway, peeking would not show
	for seed in u32(61) ..= 64 {
		s := set_up(seed, 24, 32, 5, true)
		defer take_down(s)
		a := live(s, hs.UNTIL_SURE)
		early += int(a.asked < 8)
		first := s.z.pins
		for &x, i in s.x[1] { x = ~x & ha.low_wires(30) ~ u64(i * 7919) & 0xFFFF } // another fresh world
		b := live(s, hs.UNTIL_SURE)
		testing.expect(t, a.asked == b.asked && a.tried == b.tried && a.idea.order == b.idea.order && a.idea.glasses == b.idea.glasses)
		testing.expect(t, first == s.z.pins)
		testing.expect(t, !b.new) // but in the end it does decide
	}
	testing.expect(t, early >= 2)
}

@(test)
never_twice_about_the_same_moment :: proc(t: ^testing.T) {
	s := set_up(71, 30, 128, 1, true)
	defer take_down(s)
	for by_chance in ([]bool{false, true}) { for allowed in ([]int{0, 3, 16}) {
		r := live(s, hs.UNTIL_SURE, allowed, by_chance)
		testing.expect(t, r.asked == s.asked && r.asked <= allowed)
		for p, i in s.z.pins[:r.asked] {
			testing.expect_value(t, p.word, s.truth[0][p.at])
			for q in s.z.pins[:i] { testing.expect(t, p.at != q.at) }
		}
		testing.expect(t, s.z.n <= pr.WORLDS)
		for &f in s.z.world[1:s.z.n] { testing.expect(t, f.since <= r.asked && (f.sorted || f.since == 0)) }
	} }
}

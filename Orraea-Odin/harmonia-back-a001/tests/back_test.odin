package back_test

import hi "../../harmonia-invents-a001/src"
import tr "../../harmonia-trio-a001/src"
import ha "../../harmonia/src"
import hw "../../harmonia-why-a001/src"
import hb "../src"
import "core:math/bits"
import "core:testing"

// A box with words by lot. It hears the nearest word, up to a quarter of its wires wrong.
Box :: struct {voice: [256]u64, words, reach: int}
Trouble :: enum {NONE, LOT, LOT_CHECKERED, MIRROR, FOREIGN, LOT_ADDS_UP, ODD_FLIP, DEAD}
Stage :: struct {
	box:   Box,
	n:     ha.Neighbour,
	m:     ^hb.Mind,
	x:     [2][tr.LISTEN]u64,
	truth: [2][tr.LISTEN]u16,
	shelf: ^hi.Shelf,
	album: hi.Album,
	calls: int, // questions, counted at the far end
	seen:  [tr.LISTEN]bool,
	twice: bool,
	lies:  bool,
	forgets: bool,
	lie_from, lie_to: int, // questions answered with a word by lot
	asked_at: [hw.MOST]int,
	dice:  ha.Dice,
}
// The trouble of the second stretch may be another one than that of the first.
set_up :: proc(seed: u32, wires, words: int, first, second: Trouble, noise: u32 = 4, stay := 20) -> ^Stage {
	s := new(Stage)
	s.m = new(hb.Mind)
	d := ha.dice_from(seed)
	s.dice = ha.dice_from(~seed)
	s.box.words, s.box.reach = words, wires / 4
	for &v in s.box.voice[:words] { v = (u64(ha.roll(&d)) << 32 | u64(ha.roll(&d))) & ha.low_wires(wires) }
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
	strange: [256]u64
	for i in 0 ..< wires { order[i] = u8(i) }
	for i := wires - 1; i > 0; i -= 1 { j := ha.below(&d, i + 1); order[i], order[j] = order[j], order[i] }
	for &v in strange { v = (u64(ha.roll(&d)) << 32 | u64(ha.roll(&d))) & ha.low_wires(wires) }
	sky := ha.sky_start({"", noise, stay, 0, 0, false, 1}, &s.n, seed)
	sum: u64
	for part in 0 ..< 2 { for t in 0 ..< tr.LISTEN {
		plain: u64
		plain, s.truth[part][t] = ha.blow(&sky, &s.n)
		s.x[part][t] = hurt(plain, first if part == 0 else second, t, wires, &order, strange[s.truth[part][t]] ~ s.box.voice[s.truth[part][t]])
		if (first if part == 0 else second) == .LOT_ADDS_UP { sum ~= s.x[part][t]; s.x[part][t] = sum }
	} }
	s.shelf = hi.make_shelf(wires)
	return s
}
hurt :: proc(plain: u64, what: Trouble, t, wires: int, order: ^[ha.WIRES]u8, strange: u64) -> (x: u64) {
	switch what {
	case .NONE: return plain
	case .FOREIGN: return plain ~ strange
	case .ODD_FLIP: return plain ~ (7 << 5 if t & 1 == 1 else 0) // three wires, every other tick
	case .DEAD: return plain & ~u64(0b1011) // three wires are silent
	case .MIRROR:
		if t & 1 == 0 { return plain }
		for i in 0 ..< wires { x |= plain >> uint(i) & 1 << uint(wires - 1 - i) }
	case .LOT, .LOT_CHECKERED, .LOT_ADDS_UP:
		for i in 0 ..< wires { x |= plain >> uint(i) & 1 << order[i] }
		if what == .LOT_CHECKERED { x = (x ~ (0xAAAA_AAAA_AAAA_AAAA if t & 1 == 0 else 0x5555_5555_5555_5555)) & ha.low_wires(wires) }
	}
	return
}
take_down :: proc(s: ^Stage) {
	hb.forget_all(s.m)
	free(s.m)
	hi.free_shelf(s.shelf)
	free(s)
}
live :: proc(s: ^Stage, friends: hw.Friends, allowed := hw.MOST) -> hb.Result {
	s.calls, s.twice, s.seen = 0, false, {}
	hb.forget_all(s.m)
	s.m.no_way_back = s.forgets
	hb.wake_up(s.m, &s.x[0], s.shelf, &s.album, &s.n, 7)
	return hb.live(s.m, &s.x[1], tr.LISTEN, s.shelf, &s.album, &s.n, 7, {s, proc "contextless" (p: rawptr, at: int) -> u16 {
		s := (^Stage)(p)
		s.asked_at[s.calls] = at
		s.calls += 1
		if s.seen[at] { s.twice = true }
		s.seen[at] = true
		if s.lies || s.calls > s.lie_from && s.calls <= s.lie_to { return u16(ha.below(&s.dice, s.box.words)) }
		return s.truth[0][at]
	}, allowed, false}, friends)
}
right :: proc(s: ^Stage, r: ^hb.Result) -> (n: int) { // of 1,024 fresh words
	x := s.x[1]
	hb.wear(s.m, r, x[:], tr.LISTEN, &s.n)
	for v, t in x { n += int(s.n.hear(&s.box, v) == s.truth[1][t]) }
	return
}
BOTH :: hw.Friends{.BEAT, .PICTURES}

@(test)
clean_wires_stay_clean :: proc(t: ^testing.T) {
	s := set_up(11, 24, 32, .NONE, .NONE); defer take_down(s)
	bare := hb.Result{}
	r := live(s, BOTH)
	testing.expect(t, r.who == .HERSELF && r.called == {})
	testing.expect_value(t, right(s, &r), right(s, &bare))
}
@(test)
enough_evidence :: proc(t: ^testing.T) {
	s := set_up(1, 24, 32, .LOT, .LOT); defer take_down(s)
	r := live(s, BOTH)
	testing.expect(t, r.reason == .SURE && r.who == .OWN && r.called == {} && r.idea.sorted)
	testing.expect(t, right(s, &r) > 950)
	testing.expect(t, r.asked >= 2 && r.asked <= 8 && r.asked == s.calls && !s.twice)
}
@(test)
a_friend_who_helps_may_stay :: proc(t: ^testing.T) {
	for what, k in ([]Trouble{.MIRROR, .LOT_CHECKERED}) {
		s := set_up(u32(20 + k), 24, 32, what, what); defer take_down(s)
		r := live(s, {})
		testing.expect(t, r.needs == {.BEAT} && r.called == {})
		r = live(s, BOTH)
		testing.expectf(t, r.who == .GUEST && .BEAT in r.called, "%v %v %v", what, r.who, r.reason)
		testing.expectf(t, right(s, &r) > 900, "%v right %d", what, right(s, &r))
		testing.expect(t, r.asked == s.calls && !s.twice)
	}
}
@(test)
the_way_back :: proc(t: ^testing.T) { // it goes tick, tock, but it adds up in time, and that is something she can work out herself
	for v in ([][3]int{{24, 32, 308}, {30, 64, 311}}) {
		s := set_up(u32(v[2]), v[0], v[1], .LOT_ADDS_UP, .LOT_ADDS_UP); defer take_down(s)
		r := live(s, BOTH)
		testing.expectf(t, r.called == {.BEAT} && r.who == .OWN && r.reason == .SURE && right(s, &r) > 1000, "%v %v %v", r.called, r.who, r.reason)
		testing.expect(t, s.m.own.foresaw >= s.m.guest.foresaw + 2 && s.m.own.z.asked == r.asked)
		s.forgets = true
		r = live(s, BOTH)
		testing.expect(t, r.who != .OWN && right(s, &r) < 500) // and without it she is lost
	}
}
@(test)
every_answer_is_heard_by_both :: proc(t: ^testing.T) {
	s := set_up(21, 24, 32, .LOT_CHECKERED, .LOT_CHECKERED); defer take_down(s)
	r := live(s, BOTH)
	testing.expect(t, s.m.has_guest && s.m.own.z.asked == r.asked && s.m.guest.z.asked == r.asked)
	for p, i in s.m.own.z.pins[:r.asked] { testing.expect(t, p == s.m.guest.z.pins[i] && p.at == s.asked_at[i]) }
	testing.expect(t, s.m.own.foresaw <= r.asked - s.m.came && s.m.guest.foresaw <= r.asked - s.m.came && s.m.guest.foresaw > s.m.own.foresaw)
	testing.expect(t, raw_data(s.m.own.bed.view[0].row) != raw_data(s.m.guest.bed.view[0].row)) // but the paper is not shared
}
@(test)
pictures_that_come_back :: proc(t: ^testing.T) {
	s := set_up(41, 24, 8, .FOREIGN, .FOREIGN); defer take_down(s)
	r := live(s, {})
	testing.expect(t, r.needs == {.PICTURES} && r.who == .HERSELF)
	r = live(s, BOTH)
	testing.expectf(t, r.who == .NAMES && right(s, &r) > 950 && r.asked == s.calls && !s.twice, "%v %v", r.who, right(s, &r))
}
@(test)
no_words_at_all :: proc(t: ^testing.T) {
	s := set_up(51, 24, 256, .FOREIGN, .FOREIGN); defer take_down(s)
	r := live(s, BOTH)
	testing.expectf(t, r.reason == .NO_WORDS && r.who == .HERSELF && r.asked < hw.MOST, "%v %v %d", r.reason, r.who, r.asked)
}
@(test)
the_purse :: proc(t: ^testing.T) {
	for what in ([]Trouble{.FOREIGN, .LOT_CHECKERED}) {
		s := set_up(61, 24, 16, what, what); defer take_down(s)
		for allowed in ([]int{0, 1, 3}) {
			r := live(s, BOTH, allowed)
			testing.expect(t, r.reason == .NOT_WORTH_IT && r.asked == allowed && s.calls == allowed)
		}
	}
}
@(test)
the_fresh_world_decides :: proc(t: ^testing.T) {
	for pair, k in ([][2]Trouble{{.FOREIGN, .LOT}, {.LOT, .FOREIGN}, {.LOT_CHECKERED, .LOT}}) {
		s := set_up(u32(70 + k), 24, 8, pair[0], pair[1]); defer take_down(s)
		r := live(s, BOTH)
		testing.expectf(t, r.who == .HERSELF, "%v %v", pair, r.who)
	}
}
@(test)
answers_from_a_liar :: proc(t: ^testing.T) {
	for k in 0 ..< 3 {
		s := set_up(u32(80 + k), 24, 32, .LOT, .LOT); defer take_down(s)
		s.lies = true
		r := live(s, BOTH)
		testing.expect(t, r.reason != .SURE)
	}
}
@(test)
two_lies_are_survived :: proc(t: ^testing.T) { // the first two answers are wrong
	for k in 0 ..< 3 {
		s := set_up(u32(110 + k), 24, 32, .LOT_CHECKERED, .LOT_CHECKERED); defer take_down(s)
		s.lie_to = 2
		r := live(s, BOTH)
		testing.expectf(t, right(s, &r) > 900, "%d right after %d", right(s, &r), r.asked)
	}
}
@(test)
nothing_is_left_over_from_an_earlier_life :: proc(t: ^testing.T) {
	s := set_up(21, 24, 32, .LOT_CHECKERED, .LOT_CHECKERED); defer take_down(s)
	a := live(s, BOTH)
	n := right(s, &a)
	_ = live(s, {}, 3)
	b := live(s, BOTH)
	testing.expect(t, a.asked == b.asked && a.who == b.who && n == right(s, &b))
}
@(test)
a_healthy_world_is_not_mended :: proc(t: ^testing.T) { // Tick-Tock mended the first stretch well, but in the fresh one nothing is broken any more
	s := set_up(683, 12, 8, .MIRROR, .NONE, 0); defer take_down(s)
	s.box.reach = 0
	r := live(s, BOTH)
	testing.expectf(t, r.called == {.BEAT} && r.who == .HERSELF && right(s, &r) == tr.LISTEN, "%v %v %d", r.called, r.who, right(s, &r))
}
@(test)
snapshot_must_be_able_to_pay :: proc(t: ^testing.T) { // the pictures come back, but there are too many of them for so few questions
	s := set_up(929, 16, 40, .FOREIGN, .FOREIGN, 0, 7); defer take_down(s)
	r := live(s, BOTH, 6)
	testing.expectf(t, r.called == {} && r.asked == 6, "%v %d", r.called, r.asked)
	r = live(s, BOTH)
	testing.expectf(t, r.called == {.PICTURES}, "%v", r.called)
}
@(test)
names_must_be_worth_more_than_silence :: proc(t: ^testing.T) { // she understands as much without them, so she stays as she is
	s := set_up(1502, 12, 20, .DEAD, .DEAD, 6); defer take_down(s)
	s.box.reach = 1
	r := live(s, BOTH, 9)
	testing.expectf(t, r.called == {.PICTURES} && r.who == .HERSELF, "%v %v", r.called, r.who)
}
@(test)
a_tie_goes_to_her_own_idea :: proc(t: ^testing.T) {
	s := set_up(1721, 20, 40, .ODD_FLIP, .ODD_FLIP, 2); defer take_down(s)
	s.box.reach = 2
	r := live(s, BOTH, 9)
	testing.expectf(t, r.called == {.BEAT} && r.who == .OWN && s.m.own.foresaw == s.m.guest.foresaw, "%v %v %d %d", r.called, r.who, s.m.own.foresaw, s.m.guest.foresaw)
}

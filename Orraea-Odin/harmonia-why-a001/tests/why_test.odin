package why_test

import hi "../../harmonia-invents-a001/src"
import tr "../../harmonia-trio-a001/src"
import ha "../../harmonia/src"
import hw "../src"
import "core:math/bits"
import "core:testing"

// A box with words by lot. It hears the nearest word, up to a quarter of its wires wrong.
Box :: struct {voice: [256]u64, words, reach: int}
Trouble :: enum {NONE, LOT, LOT_CHECKERED, MIRROR, FOREIGN}
Stage :: struct {
	box:   Box,
	n:     ha.Neighbour,
	m:     hw.Mind,
	x:     [2][tr.LISTEN]u64,
	truth: [2][tr.LISTEN]u16,
	shelf: ^hi.Shelf,
	album: hi.Album,
	calls: int, // questions, counted at the far end
	seen:  [tr.LISTEN]bool,
	twice: bool,
	lies:  bool,
	dice:  ha.Dice,
}
// The trouble of the second stretch may be another one than that of the first.
set_up :: proc(seed: u32, wires, words: int, first, second: Trouble, noise: u32 = 4) -> ^Stage {
	s := new(Stage)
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
	sky := ha.sky_start({"", noise, 20, 0, 0, false, 1}, &s.n, seed)
	for part in 0 ..< 2 { for t in 0 ..< tr.LISTEN {
		plain: u64
		plain, s.truth[part][t] = ha.blow(&sky, &s.n)
		s.x[part][t] = hurt(plain, first if part == 0 else second, t, wires, &order, strange[s.truth[part][t]] ~ s.box.voice[s.truth[part][t]])
	} }
	s.shelf = hi.make_shelf(wires)
	return s
}
hurt :: proc(plain: u64, what: Trouble, t, wires: int, order: ^[ha.WIRES]u8, strange: u64) -> (x: u64) {
	switch what {
	case .NONE: return plain
	case .FOREIGN: return plain ~ strange
	case .MIRROR:
		if t & 1 == 0 { return plain }
		for i in 0 ..< wires { x |= plain >> uint(i) & 1 << uint(wires - 1 - i) }
	case .LOT, .LOT_CHECKERED:
		for i in 0 ..< wires { x |= plain >> uint(i) & 1 << order[i] }
		if what == .LOT_CHECKERED { x = (x ~ (0xAAAA_AAAA_AAAA_AAAA if t & 1 == 0 else 0x5555_5555_5555_5555)) & ha.low_wires(wires) }
	}
	return
}
take_down :: proc(s: ^Stage) {
	for v in ([]^hi.View{&s.m.z.blind.view[0], &s.m.z.blind.view[1], &s.m.bed.view[0], &s.m.bed.view[1]}) { delete(v.row) }
	hi.free_shelf(s.shelf)
	free(s)
}
live :: proc(s: ^Stage, friends: hw.Friends, allowed := hw.MOST) -> hw.Result {
	s.calls, s.twice, s.seen = 0, false, {}
	hw.wake_up(&s.m, &s.x[0], s.shelf, &s.album, &s.n, 7)
	return hw.live(&s.m, &s.x[1], tr.LISTEN, s.shelf, &s.album, &s.n, 7, {s, proc "contextless" (p: rawptr, at: int) -> u16 {
		s := (^Stage)(p)
		s.calls += 1
		if s.seen[at] { s.twice = true }
		s.seen[at] = true
		if s.lies { return u16(ha.below(&s.dice, s.box.words)) }
		return s.truth[0][at]
	}, allowed, false}, friends)
}
right :: proc(s: ^Stage, r: ^hw.Result) -> (n: int) { // of 1,024 fresh words
	x := s.x[1]
	if r.new { hw.wear(&s.m, r, x[:], tr.LISTEN, &s.n) }
	for v, t in x { n += int(s.n.hear(&s.box, v) == s.truth[1][t]) }
	return
}
BOTH :: hw.Friends{.BEAT, .PICTURES}

@(test)
enough_evidence :: proc(t: ^testing.T) {
	s := set_up(1, 24, 32, .LOT, .LOT); defer take_down(s)
	r := live(s, BOTH)
	testing.expect(t, r.reason == .SURE && r.new && r.called == {} && r.idea.sorted)
	testing.expect(t, right(s, &r) > 950)
	testing.expect(t, r.asked >= 2 && r.asked <= 8 && r.asked == s.calls && !s.twice)
}
@(test)
a_beat_is_seen_and_the_friend_helps :: proc(t: ^testing.T) {
	for what, k in ([]Trouble{.MIRROR, .LOT_CHECKERED}) {
		s := set_up(u32(20 + k), 24, 32, what, what); defer take_down(s)
		testing.expect(t, hw.has_beat(&s.x[0], 24))
		r := live(s, {})
		testing.expect(t, r.reason == .NEEDS_A_FRIEND && r.needs == {.BEAT} && r.called == {})
		r = live(s, BOTH)
		testing.expect(t, r.reason == .SURE && r.called == {.BEAT} && r.new)
		testing.expect(t, r.asked == s.calls && !s.twice) // no question is free
		testing.expectf(t, right(s, &r) > 900, "%v right %d asked %d mask %x sorted %v glasses %v beat %v", what, right(s, &r), r.asked, s.m.beat.mask, r.idea.sorted, r.idea.glasses.n, s.m.beat)
	}
}
@(test)
the_beat_comes_off_without_any_word :: proc(t: ^testing.T) {
	s := set_up(31, 20, 16, .LOT_CHECKERED, .LOT); defer take_down(s)
	b: hw.Beat
	x := s.x[0]
	hw.find_beat(&b, &s.m.z.desk, &x, 20)
	testing.expect(t, b.on)
	hw.even_out(&b, x[:], 0, 20)
	testing.expect(t, !hw.has_beat(&x, 20))
	testing.expect(t, !hw.has_beat(&s.x[1], 20))
	b.mask = hw.right_way_up(&s.m.z.desk, &x, s.box.voice[:16], 20, {}, 5)
	testing.expect_value(t, b.mask, 0xAAAA_AAAA_AAAA_AAAA & ha.low_wires(20))
	lot := set_up(32, 20, 16, .LOT, .LOT); defer take_down(lot)
	testing.expect_value(t, hw.right_way_up(&s.m.z.desk, &lot.x[0], lot.box.voice[:16], 20, {}, 5), 0)
}
@(test)
no_words_but_pictures_that_come_back :: proc(t: ^testing.T) {
	s := set_up(41, 24, 8, .FOREIGN, .FOREIGN); defer take_down(s)
	r := live(s, {})
	testing.expectf(t, r.reason == .NEEDS_A_FRIEND && r.needs == {.PICTURES} && !r.new, "%v asked %d right %d pins %v", r.reason, r.asked, right(s, &r), s.m.z.pins[:r.asked])
	r = live(s, BOTH)
	testing.expect(t, r.reason == .NOTHING_LEFT && r.by_picture && r.new && s.m.picture.n == 8)
	testing.expect(t, right(s, &r) > 950 && r.asked == s.calls && !s.twice)
}
@(test)
no_words_at_all :: proc(t: ^testing.T) {
	s := set_up(51, 24, 256, .FOREIGN, .FOREIGN); defer take_down(s)
	r := live(s, BOTH)
	testing.expect(t, r.reason == .NO_WORDS && r.needs == {} && !r.new)
	testing.expect(t, r.asked < hw.MOST)
}
@(test)
one_word_held_is_one_piece_of_evidence :: proc(t: ^testing.T) {
	for k in 0 ..< 6 { // a shy box, many words, nothing to be found: no string of answers may look like proof
		s := set_up(u32(90 + k), 30, 128, .FOREIGN, .FOREIGN); defer take_down(s)
		s.box.reach = 2
		r := live(s, BOTH)
		testing.expectf(t, r.reason != .SURE && r.reason != .NOTHING_LEFT, "%v after %d", r.reason, r.asked)
		for p, i in s.m.z.pins[:s.m.z.asked] { for q in s.m.z.pins[:i] { testing.expect(t, abs(p.at - q.at) > 16 || r.by_picture) } }
	}
}
@(test)
the_purse :: proc(t: ^testing.T) {
	s := set_up(61, 24, 16, .FOREIGN, .FOREIGN); defer take_down(s)
	for allowed in ([]int{0, 3, 9}) {
		r := live(s, BOTH, allowed)
		testing.expect(t, r.reason == .NOT_WORTH_IT && r.asked == allowed && s.calls == allowed)
	}
	r := live(s, BOTH, 9) // the biggest pictures first
	for p in s.m.picture.p[:s.m.picture.n] { for q in s.m.picture.p[:s.m.picture.n] { if p.word == ha.NOBODY && q.word != ha.NOBODY && s.m.z.pins[8].word == q.word { testing.expect(t, p.ticks <= q.ticks) } } }
	testing.expectf(t, r.by_picture, "%v %v pins %v self %v", r.reason, r.called, s.m.z.pins[:9], s.m.picture.p[:s.m.picture.n])
}
@(test)
too_little_at_stake :: proc(t: ^testing.T) { // a picture that is hardly ever seen is not worth a question
	g: hw.Pictures
	g.n = 2
	g.p[0] = {x = 1, ticks = 900, word = ha.NOBODY}
	g.p[1] = {x = 6, ticks = 9, word = ha.NOBODY}
	hw.name(&g, 1, 3)
	hw.name(&g, 1, 4)
	testing.expect_value(t, g.p[0].word, 3)
	i, ticks := hw.unnamed(&g)
	testing.expect(t, i == 1 && ticks == 9 && ticks < hw.PRICE)
}
@(test)
the_fresh_world_decides :: proc(t: ^testing.T) {
	for pair, k in ([][2]Trouble{{.FOREIGN, .LOT}, {.LOT, .FOREIGN}, {.LOT_CHECKERED, .LOT}}) {
		s := set_up(u32(70 + k), 24, 8, pair[0], pair[1]); defer take_down(s)
		r := live(s, BOTH)
		testing.expect(t, !r.new)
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
proven_but_it_does_not_sound_right :: proc(t: ^testing.T) { // so much noise that no picture is clear, yet the box hears every word
	s := set_up(100, 64, 32, .NONE, .NONE, 28); defer take_down(s)
	s.box.reach = 32
	r := live(s, BOTH)
	testing.expectf(t, r.reason != .SURE && !r.new && r.called == {}, "%v %d %v", r.reason, r.asked, r.called)
	testing.expect(t, right(s, &r) > 900)
}
@(test)
wires_stay_as_they_are_without_need :: proc(t: ^testing.T) { // with two words nearly every wire can be turned over, and it fits as well
	s := set_up(120, 12, 2, .LOT, .LOT); defer take_down(s)
	testing.expect_value(t, hw.right_way_up(&s.m.z.desk, &s.x[0], s.box.voice[:2], 12, {}, 5), 0)
}
@(test)
sure_only_if_it_sounds_right :: proc(t: ^testing.T) { // the answers prove an idea, but in this noise a box so hard of hearing stays silent
	for k in 0 ..< 2 {
		s := set_up(u32(200 + k), 24, 32, .LOT, .LOT, 14); defer take_down(s)
		s.box.reach = 1 - k
		r := live(s, BOTH)
		testing.expectf(t, r.reason == .NOTHING_LEFT && !r.new, "%v %d", r.reason, r.asked)
	}
}

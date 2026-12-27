package harmonia_test

import bx "../boxes"
import ha "../src"
import "core:testing"

// Every tile of the house understands its own voice after a few ticks, and answers alike after waking up.
@(test)
neighbours_understand_their_own_voice :: proc(t: ^testing.T) {
	h := new(bx.Home)
	defer free(h)
	for kind in bx.House {
		n := bx.move_in(h, kind)
		defer bx.move_out(h)
		for w in 0 ..< n.words {
			word: u16
			for _ in 0 ..< 40 { word = n.hear(n.inside, n.say(n.inside, u16(w))) }
			testing.expectf(t, int(word) == w, "%v said %d and heard %d", kind, w, word)
		}
		first: [64]u16
		for round in 0 ..< 2 {
			n.wake(n.inside)
			d := ha.dice_from(5)
			for &f in first {
				x := (u64(ha.roll(&d)) << 32 | u64(ha.roll(&d))) & ha.low_wires(n.wires)
				word := n.hear(n.inside, x)
				testing.expect(t, round == 0 || f == word)
				testing.expectf(t, word == ha.NOBODY || int(word) < n.words, "%v answers %d", kind, word)
				f = word
			}
		}
	}
}

// Rest changes nothing, whatever the wires say.
@(test)
rest_is_rest :: proc(t: ^testing.T) {
	b := ha.body_start()
	d := ha.dice_from(1)
	for _ in 0 ..< 100 {
		x := u64(ha.roll(&d))
		testing.expect(t, ha.listen(ha.REST, &b, 32, x) == x)
	}
}

// Turned back by as much as the weather turned them, wires are where they were.
@(test)
ears_undo_a_turn :: proc(t: ^testing.T) {
	d := ha.dice_from(2)
	for wires in 2 ..= 64 { for by in 1 ..< wires {
		x := (u64(ha.roll(&d)) << 32 | u64(ha.roll(&d))) & ha.low_wires(wires)
		turned := (x << uint(by) | x >> uint(wires - by)) & ha.low_wires(wires)
		testing.expect(t, ha.turn_back(turned, by, wires) == x)
	} }
}

@(private)
Rooms :: struct {
	h:    ha.Harmonia,
	a, b: bx.Toy,
	r:    ha.Record,
}

// A toy that names the nearest of 256 words by lot, on 40 wires.
@(private)
toy_pair :: proc(q: ^Rooms) -> (n, spare: ha.Neighbour) {
	for seed in u32(0) ..< 5000 {
		d, e := ha.dice_from(seed), ha.dice_from(seed)
		n, spare = bx.toy(&q.a, &d), bx.toy(&q.b, &e)
		if n.words == 256 && n.wires > 36 && q.a.kind == 0 && q.a.voice[1] & 0xFF != 1 && q.a.voice[0] != 0 { return }
	}
	panic("no such toy")
}

@(private)
fill :: proc(r: ^ha.Record, sky: ^ha.Sky, n: ^ha.Neighbour) { for &x, i in r.x { x, r.truth[i] = ha.blow(sky, n) } }

@(test)
she_finds_the_turn :: proc(t: ^testing.T) {
	q := new(Rooms)
	defer free(q)
	n, spare := toy_pair(q)
	for seed in u32(0) ..< 8 {
		sky := ha.sky_start({"", 5, 24, 0, 0, true, 1}, &n, seed)
		fill(&q.r, &sky, &n)
		s, _ := ha.grow(&spare, &q.r)
		testing.expectf(t, int(s.turn) == sky.turn, "turned by %d, found %d", sky.turn, s.turn)
	}
}

@(test)
bandages_find_the_turned_over_wires :: proc(t: ^testing.T) {
	q := new(Rooms)
	defer free(q)
	n, _ := toy_pair(q)
	sky := ha.sky_start({"", 0, 200, 0, 0, false, 1}, &n, 3)
	sky.over = 0b1001_0010
	b := ha.body_start()
	hits := 0
	for i in 0 ..< 400 {
		x, truth := ha.blow(&sky, &n)
		word, gave := ha.together({beat = 1, mend = true}, &b, &n, x)
		hits += int(word == truth)
		if i > 200 && b.said[0] == truth && b.trust[1] < -ha.TRUST_BAR && b.trust[4] < -ha.TRUST_BAR && b.trust[7] < -ha.TRUST_BAR { testing.expect(t, gave == n.say(n.inside, truth)) }
	}
	testing.expect(t, hits == 400 && b.trust[1] < -ha.TRUST_BAR && b.trust[0] > ha.TRUST_BAR)
}

// She is led by the feeling alone: other truths in the record change nothing. And she never asks the neighbour she lives with
// more than once a tick.
@(test)
she_never_reads_the_truth :: proc(t: ^testing.T) {
	q := new(Rooms)
	defer free(q)
	n, spare := toy_pair(q)
	sky := ha.sky_start({"", 25, 24, 0, 4, false, 2}, &n, 9)
	fill(&q.r, &sky, &n)
	one, _ := ha.grow(&spare, &q.r)
	for &v in q.r.truth { v = 5 }
	two, _ := ha.grow(&spare, &q.r)
	testing.expect(t, one == two && one != ha.REST)
	ha.harmonia_start(&q.h)
	n.asked = 0
	for _ in 0 ..< 1600 {
		x, _ := ha.blow(&sky, &n)
		ha.live(&q.h, &n, &spare, x)
	}
	testing.expect(t, n.asked == 1600 && q.h.grown == 3)
}

@(test)
the_flatterer_repeats_you :: proc(t: ^testing.T) {
	q := new(Rooms)
	defer free(q)
	n, spare := toy_pair(q)
	sky := ha.sky_start({"", 34, 24, 0, 0, false, 1}, &n, 4)
	fill(&q.r, &sky, &n)
	s, _ := ha.grow(&spare, &q.r, .PLEASURE)
	testing.expect(t, s.echo == ha.ECHOES)
	s, _ = ha.grow(&spare, &q.r)
	testing.expect(t, s.echo == 0 && s.memory > 0)
}

@(test)
patience_waits :: proc(t: ^testing.T) {
	q := new(Rooms)
	defer free(q)
	n, _ := toy_pair(q)
	b := ha.body_start()
	said: [8]u16
	for word, i in ([8]u16{3, 3, 9, 3, 9, 9, 9, 9}) { said[i], _ = ha.together({beat = 1, patience = 2}, &b, &n, n.say(n.inside, word)) }
	testing.expect_value(t, said, [8]u16{3, 3, 3, 3, 3, 3, 9, 9})
}

package harmonia_mind_test

import bx "../../harmonia/boxes"
import ha "../../harmonia/src"
import mi "../src"
import "core:testing"

HABITS :: mi.Manners{first = 32, pace = 128, ahead = 4, heard = 20, clearly = 24, glance = true, proof = 4, fresh = 128, dreams = 2, court = 12}

Life :: struct {
	h:       mi.Harmonia,
	a, b:    bx.Toy,
	n, spare: ha.Neighbour,
	sky:     ha.Sky,
	words:   [2048]u16,
	hits:    int,
}
begin :: proc(l: ^Life, m: mi.Manners, w: ha.Weather, toy: u32, told := false) {
	d := ha.dice_from(toy)
	e := d
	l.n, l.spare = bx.toy(&l.a, &d), bx.toy(&l.b, &e)
	l.sky = ha.sky_start(w, &l.n, 77 + toy)
	l.hits = 0
	mi.start(&l.h, m, told)
}
go :: proc(l: ^Life, from, to: int, lie := false) {
	for t in from ..< to {
		x, truth := ha.blow(&l.sky, &l.n)
		l.words[t] = mi.live(&l.h, &l.n, &l.spare, x, truth ~ 1 if lie else truth)
		l.hits += int(l.words[t] == truth)
	}
}

@(test)
she_rests_when_nothing_is_wrong :: proc(t: ^testing.T) {
	l := new(Life)
	defer free(l)
	for toy in u32(0) ..< 12 {
		begin(l, HABITS, {"", 0, 20, 0, 0, false, 1}, toy)
		go(l, 0, 2048)
		testing.expect_value(t, l.h.shape, ha.REST)
	}
}

@(test)
the_truth_changes_nothing :: proc(t: ^testing.T) { // unless she is the cheat
	l, k := new(Life), new(Life)
	defer { free(l); free(k) }
	for told in ([]bool{false, true}) {
		differ := 0
		for toy in u32(0) ..< 8 {
			w := ha.Weather{"", 20, 24, 0, 0, true, 1}
			begin(l, HABITS, w, toy, told)
			go(l, 0, 1024)
			begin(k, HABITS, w, toy, told)
			go(k, 0, 1024, true)
			differ += int(l.words != k.words)
		}
		testing.expect(t, (differ > 0) == told)
	}
}

@(test)
she_puts_a_wrong_plug_right_early :: proc(t: ^testing.T) {
	l := new(Life)
	defer free(l)
	right, tried := 0, 0
	for toy in u32(0) ..< 40 {
		begin(l, HABITS, {"", 4, 12, 0, 0, true, 1}, toy)
		if l.n.wires < 24 { continue }
		go(l, 0, 129)
		tried += 1
		right += int(int(l.h.shape.turn) == l.sky.turn)
	}
	testing.expect(t, tried > 10 && right * 2 > tried)
}

@(test)
the_neighbour_is_asked_once_a_tick_and_never_woken :: proc(t: ^testing.T) {
	Watched :: struct {
		inner: ha.Neighbour,
		heard, woken: int,
	}
	l := new(Life)
	defer free(l)
	begin(l, HABITS, {"", 25, 20, 0, 0, false, 2}, 3)
	w := Watched{inner = l.n}
	l.n.inside = &w
	l.n.hear = proc "contextless" (p: rawptr, x: u64) -> u16 { w := (^Watched)(p); w.heard += 1; return w.inner.hear(w.inner.inside, x) }
	l.n.say = proc "contextless" (p: rawptr, v: u16) -> u64 { w := (^Watched)(p); return w.inner.say(w.inner.inside, v) }
	l.n.wake = proc "contextless" (p: rawptr) { (^Watched)(p).woken += 1 }
	go(l, 0, 1024)
	testing.expect_value(t, w.heard, 1024)
	testing.expect_value(t, w.woken, 0)
}

@(test)
the_court_stops_an_imaginary_disease :: proc(t: ^testing.T) {
	l := new(Life)
	defer free(l)
	hits: [3]int
	for toy in u32(0) ..< 16 { for way in 0 ..< 3 { // no dreams, ill dreams, ill dreams with a court
		m := HABITS
		m.ill = true
		if way == 0 { m.dreams = 0 }
		if way == 1 { m.court = 0 }
		begin(l, m, {"", 8, 12, 0, 0, false, 1}, toy)
		go(l, 0, 2048)
		hits[way] += l.hits
	} }
	testing.expect(t, hits[1] * 100 < hits[0] * 98)
	testing.expect(t, hits[2] * 200 > hits[0] * 199)
}

@(test)
a_rival_is_judged_on_later_ticks_only :: proc(t: ^testing.T) {
	l := new(Life)
	defer free(l)
	begin(l, HABITS, {"", 25, 20, 0, 0, false, 2}, 5)
	for at := 0; at < 2048; at += 64 {
		go(l, at, at + 64)
		for &r in l.h.rivals[:l.h.seated] {
			testing.expect(t, r.from <= l.h.last && r.from >= l.h.since)
			if r.from == l.h.last { testing.expect_value(t, r.fresh, [mi.BLOCKS]i64{}) } // nothing heard yet
		}
	}
}

@(test)
she_asks_whether_somebody_speaks :: proc(t: ^testing.T) {
	l := new(Life)
	defer free(l)
	grown, right: [2]int // without the question, with it
	for toy in u32(0) ..< 240 { for asks in 0 ..< 2 {
		m := HABITS
		m.dreams, m.court, m.speech = 0, 0, 24 * asks
		begin(l, m, {"", 10, 1, 0, 0, false, 1}, toy) // every tick another word
		if l.n.words >= 8 { // of two or four words "always another one" is a pattern, and a true one
			go(l, 0, 512)
			grown[asks] += l.h.felt - l.h.rested
		}
		if toy >= 60 { continue }
		begin(l, m, {"", 25, 20, 0, 0, false, 1}, toy) // steady words in the rain
		go(l, 0, 512)
		right[asks] += l.hits
	} }
	testing.expect(t, grown[0] > 0 && grown[1] == 0)
	testing.expect(t, right[1] * 100 >= right[0] * 99)
}

// Says nothing until tick `quiet`, then always a word whose voice is all dark.
Dark :: struct { t, quiet: int }
@(test)
a_dark_voice_has_a_usual_state_too :: proc(t: ^testing.T) {
	d := Dark{quiet = 1}
	n := ha.Neighbour {
		inside = &d, wires = 16, words = 2,
		wake = proc "contextless" (p: rawptr) { (^Dark)(p).t = 0 },
		hear = proc "contextless" (p: rawptr, x: u64) -> u16 { d := (^Dark)(p); d.t += 1; return ha.NOBODY if d.t <= d.quiet else 0 },
		say = proc "contextless" (p: rawptr, v: u16) -> u64 { return 0 if v == 0 else 0xffff },
	}
	r: mi.Record // all wires always dark: a dark voice says no more than usual
	r.n = 64
	for &u in r.usual { u = -64 }
	m: mi.Mood
	_ = mi.rehearse(ha.REST, &n, &r, 4, false, &m)
	testing.expect_value(t, m.sum, 0)
}

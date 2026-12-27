package main

import "core:fmt"
import g "../../bc-goldentimegel-a00/src"
import h "../src"

Dice :: struct {s: u64}
roll :: proc(d: ^Dice) -> u64 { d.s += 0x9E37_79B9_7F4A_7C15; z := d.s; z = (z ~ z >> 30) * 0xBF58_476D_1CE4_E5B9; z = (z ~ z >> 27) * 0x94D0_49BB_1331_11EB; return z ~ z >> 31 }
below :: proc(d: ^Dice, x: int) -> int { return int(roll(d) >> 33) % x }

Who :: enum {LETTERS, GOO, FADE, WEB}
Life :: struct {who: Who, spread, alone, told, no_why: bool, ear: h.Nature} // told: knows how everybody writes. no_why: always holds the hand of whom it writes to most.
World :: struct {stray, stay: int, wounds, moody, rare, melts: bool} // stray letters in 100; a friend stays for so many letters on average, 0: for ever. moody: both change now and then. rare: only one letter in twelve is written. melts: now and then all roads are gone
Seen :: struct {tubes, letters, asked, reached, took, least, lost, under_way, right, news: int, reason: [h.Reason]int, homes, young, off: int}
TICKS :: 12288
WARM :: 3072
TURN :: 8
STEPS :: 4 // a home walks a place in two ticks
live :: proc(l: Life, wd: World, seed: u64) -> (r: Seen) {
	b := new(g.Body)
	N :: 4096
	b.dead, b.goo, b.line, b.post, b.used = make([]u8, N), make([]i32, N), make([]u8, N), make([][2]u8, N), make([][4]u8, N)
	b.tube = {make([]g.Tube, N), make([]g.Tube, N)}
	b.hunger = {make([]u8, N), make([]u8, N)}
	b.letters, b.memory, b.reports = make([]g.Armoured, 256), make([]g.Memory, 65536), make([]g.Report, 768)
	for &x in b.scent[:8] { x.mark, x.front = make([]g.Mark, N), make([]i32, N) }
	hab := g.GOOD_HABITS; hab.slip = true
	if l.who == .GOO || l.who == .WEB { hab.life = 1 }
	g.wake(b, 6, hab, 4)
	for p in 0 ..< N { x, y := p & 63, p >> 6; if x & 7 == 7 && y & 7 == 7 || x > 55 && y > 55 { if b.dead[p] == 0 { b.dead[p] = 1 }; b.goo[p] = 0 } } // the places that a nest of 8 in 8 does not have
	matter := g.matter(b)
	luck, talk, sky := Dice{seed}, Dice{seed + 1}, Dice{seed + 2}
	st: [8]int
	for i := 0; i < 8; { q := below(&luck, N); ok := b.dead[q] == 0; for x in st[:i] { ok &&= g.apart(b.size, x, q) >= 12 }; if ok { st[i] = q; i += 1 } }
	wd := wd
	mood := 1 << 30
	if wd.moody { mood = 0 }
	friend, stay: [8]int
	for &f, i in friend { f = (i + 1 + below(&talk, 7)) & 7; stay[i] = below(&talk, 2 * wd.stay) + 1 if wd.stay > 0 else 1 << 30 }
	web := h.Web{size = b.size, spread = l.spread, alone = l.alone}
	for &a, i in web.at { a = i32(st[i]) if i < 8 else -1 }
	for &a in web.site { for { a = i32(below(&luck, N)); if b.dead[a] == 0 { break } } }
	gd := h.Ground{b, {make([]u8, N), make([]u8, N)}, make([]i32, N), make([]i32, N)}
	cell: [8]h.Cell
	birth := make([]int, 65536)
	name, hole, till, next_hole := 0, -1, 0, WARM + 200
	stale, busy := true, true
	for tick in 0 ..< TICKS {
		if wd.wounds && hole < 0 && tick == next_hole {
			for { c := below(&sky, N - 1); ok := true; for q in st { dx, dy := q & 63 - c & 63, q >> 6 - c >> 6; ok &&= dx * dx + dy * dy > 81 }; if ok { hole = c; break } }
			g.tear(b, hole, 7, 1); till = tick + 300 + below(&sky, 500); stale = true
		}
		if hole >= 0 && tick == till { g.close(b, hole, 7, 1); hole = -1; next_hole = tick + 100 + below(&sky, 500); stale = true }
		if wd.melts && tick == next_hole {
			for w in 0 ..< 2 { for &t, p in b.tube[w] { b.goo[p] += i32(t.thick); t = {} } }
			next_hole = tick + 700 + below(&sky, 1400)
		}
		if mood == tick { // irregular, so that nobody can learn the beat
			wd.stray = below(&sky, 101)
			wd.stay = 2 + below(&sky, 6) * below(&sky, 13)
			for &x in stay { x = min(x, 1 + below(&talk, 2 * wd.stay)) }
			mood = tick + 1000 + below(&sky, 3000)
		}
		if tick & 3 == 0 {
			i := tick >> 2 & 7
			if stay[i] == 0 { f := below(&talk, 6); a := (i + 1 + f) & 7; if a == friend[i] { a = (i + 7) & 7 }; friend[i] = a; stay[i] = 1 + below(&talk, 2 * wd.stay) }
			stay[i] -= 1
			to := friend[i]
			if below(&talk, 100) < wd.stray { to = (i + 1 + below(&talk, 7)) & 7 }
			if wd.rare && below(&talk, 12) != 0 { to = -1 }
			if to >= 0 {
				name = name % 65000 + 1; birth[name] = tick
				g.send(b, st[i], st[to], u16(name), u32(name))
				if tick >= WARM { r.letters += 1 }
			}
			young := h.wrote(&cell[i], to, l.ear)
			rate := h.rates(&cell[i], l.ear)
			if young && l.who == .WEB && l.ear.young >= .BODY { h.let_go(&web, i); busy, stale = true, true }
			if tick >= WARM {
				top := h.favourite(&cell[i].fast[0] if l.ear.quick else &cell[i].slow[0])
				r.asked += 1; r.right += int(top == friend[i]); r.young += int(young)
			}
			if l.told { for &x, j in rate { x = 0; if j != i { x = 2 * h.LETTER * wd.stray / 700; if j == friend[i] { x += h.LETTER * (100 - wd.stray) / 100 }; if friend[j] == i { x += h.LETTER * (100 - wd.stray) / 100 }; if wd.rare { x /= 12 } } } }
			if l.who == .WEB {
				why, changed := h.decide(&web, i, &rate, !l.no_why)
				busy |= changed; stale |= changed
				if tick >= WARM { r.reason[why] += 1; r.news += int(changed) }
			}
		}
		if l.who == .WEB && tick % TURN == TURN - 1 {
			if busy { for _ in 0 ..< STEPS { busy = h.turn(&web); stale |= busy } }
			if stale && !busy { to := h.hands(&web); h.lay(&gd, &web.at, &to); stale = false } // the road follows when everybody has found a place
		}
		g.live(b)
		if l.who == .WEB { h.tend(&gd) }
		if l.who == .FADE { for w in 0 ..< 2 { for &t, p in b.tube[w] { if t.life == 0 && t.thick >= g.CLOSED { t.thick -= 1; b.goo[p] += 1 } } } }
		for x in b.reports[:b.n_reports] { if x.news == .ARRIVED { for q, j in st { if q == int(x.letter.to) { for p, k in st { if p == int(x.letter.from) { h.came(&cell[j], k) } } } } }; if birth[x.letter.name] >= WARM { if x.news == .ARRIVED { r.reached += 1; r.took += b.now - birth[x.letter.name]; r.least += g.apart(b.size, int(x.letter.from), int(x.letter.to)) } else { r.lost += 1 } } }
		if tick >= WARM && tick & 15 == 0 { for w in b.tube { for t in w { r.tubes += int(t.thick) } } }
	}
	for &a in b.letters { if a != {} { plain, _, _ := g.take_off(&a); r.under_way += int(birth[g.unpack(plain).name] >= WARM) } }
	for a in web.at[8:] { r.homes += int(a >= 0) }
	r.off = g.matter(b) - matter
	return
}
WAYS := []struct {name: string, l: Life}{
	{"LETTERS", {who = .LETTERS}}, {"GOO", {who = .GOO}}, {"FADE", {who = .FADE}},
	{"ALONE_TOLD", {who = .WEB, alone = true, told = true}}, {"SPREAD_TOLD", {who = .WEB, spread = true, told = true}}, {"HOMES_TOLD", {who = .WEB, told = true}},
	{"NO_WHY", {who = .WEB, no_why = true}}, {"PATIENT", {who = .WEB}}, {"QUICK", {who = .WEB, ear = {quick = true}}},
	{"BLASTEMA", {who = .WEB, ear = h.BORN}}, {"YOUNG_ALL", {who = .WEB, ear = {young = .ALL, hold = h.BORN.hold, trust = h.BORN.trust}}},
}
WORLDS := []struct {name: string, w: World}{{"QUIET", {}}, {"STRAY", {stray = 30}}, {"RESTLESS", {stray = 10, stay = 30}}, {"CHAOS", {stray = 100}}, {"WOUNDS", {stray = 10, stay = 90, wounds = true}}, {"MELTS", {stray = 10, stay = 90, melts = true}}, {"MOODY", {moody = true}}, {"RARE", {stray = 10, rare = true}}}
one :: proc(world, i: int, name: string, l: Life, seed: u64) {
	r := live(l, WORLDS[world].w, seed * 100000 + u64(i) * 7919)
	free_all(context.allocator)
	e := r.reason
	fmt.printf("%s,%d,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n", WORLDS[world].name, i, name, r.tubes / 576, r.letters, r.asked, r.reached, r.took, r.least, r.lost, r.under_way, r.right, r.news, e[.SURE], e[.NOTHING_LEFT], e[.NOT_WORTH_IT], e[.NO_WORDS], e[.NEEDS_A_FRIEND], r.homes, r.young, r.off)
}
HEAD :: "world,life,way,upkeep,letters,asked,reached,took,least,lost,under_way,right,news,sure,nothing_left,not_worth,no_words,friend,homes,young,off"
lives :: proc(from, n: int, seed: u64) { fmt.println(HEAD); for i in from ..< from + n { for _, w in WORLDS { for y in WAYS { one(w, i, y.name, y.l, seed) } } } }

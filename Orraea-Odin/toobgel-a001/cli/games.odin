package main

import tg "../src"

LIFE :: 2048
World :: enum {CALM, STORM, HOLES, MOVING, HURT_WORDS, FAMINE, RUSH, SILENCE, ALL_AT_ONCE}
Way :: enum {TOOBGEL, OLD_TUBES, NO_SCENT, NO_MELTING, NO_SCARS, NO_SHADOW, NO_SHARING, ONE_LANE, NOT_AHEAD, NO_FEEDING, SCARS_FIRST, NO_PULL, NO_PATIENCE, IDEAL}

habits_of :: proc(way: Way, best := tg.BEST) -> (h: tg.Habits) {
	h = best
	switch way {
	case .TOOBGEL:
	case .OLD_TUBES: h.detours, h.melts, h.pull, h.scar, h.purse = false, false, 0, 0, 10000 // straight tubes that stay, as thick as they have to be, but healed
	case .NO_SCENT: h.detours = false
	case .NO_MELTING: h.melts = false
	case .NO_SCARS: h.scar = 0
	case .NO_SHADOW: h.heals = false
	case .NO_SHARING: h.slower = h.slow // nobody goes out of the way for a tube that is there
	case .ONE_LANE: h.lanes = 1
	case .NOT_AHEAD: h.ahead = false
	case .NO_FEEDING: h.feeds = false
	case .SCARS_FIRST: h.shares = false
	case .NO_PULL: h.pull = 0
	case .NO_PATIENCE: h.purse = 10000
	case .IDEAL: h.slower, h.purse = h.slow, 10000 // and every tube is there all the time, for nothing. Nobody can do that
	}
	return
}
Plan :: struct {
	crumbs, pairs, every, change: int, // change: ticks after which others want to talk, 0 never
	gust, hole, flip_: int, // every so many ticks
	spots: int, // storms strike only this many places again and again, 0: anywhere
	kept: int, // words to be remembered
	silence: bool,
}
plan_of :: proc(w: World) -> (p: Plan) {
	p = {crumbs = 8, pairs = 4, every = 16}
	switch w {
	case .CALM:
	case .STORM: p.gust = 3; p.spots = 3; p.crumbs = 6
	case .HOLES: p.hole = 256
	case .MOVING: p.change = 256; p.crumbs = 2
	case .HURT_WORDS: p.flip_ = 4; p.kept = 24; p.pairs = 2
	case .FAMINE: p.crumbs = 1
	case .RUSH: p.pairs = 14; p.every = 8
	case .SILENCE: p.silence = true; p.crumbs = 2; p.gust = 12
	case .ALL_AT_ONCE: p = {crumbs = 2, pairs = 4, every = 16, change = 512, gust = 6, spots = 3, hole = 512, flip_ = 8, kept = 12}
	}
	return
}
Score :: struct {wanted, right, wrong, steps, least, tubes: int, healed, lost: int, matter_off: bool}
Said :: struct {word: u16, to: i8, open: bool, late: i32, start: i32, far: i32}
Dice :: struct {s: u64}
roll :: proc(d: ^Dice) -> u64 { d.s += 0x9E37_79B9_7F4A_7C15; z := d.s; z = (z ~ z >> 30) * 0xBF58_476D_1CE4_E5B9; z = (z ~ z >> 27) * 0x94D0_49BB_1331_11EB; return z ~ z >> 31 }
below :: proc(d: ^Dice, n: int) -> int { return int(roll(d) >> 33) % n }
far :: proc(a, b: u16) -> int { return abs(int(a) % tg.SIDE - int(b) % tg.SIDE) + abs(int(a) / tg.SIDE - int(b) / tg.SIDE) }

// The dice of the weather and of the talkers never hear what the tubes do, so all ways of living meet the same world.
play :: proc(world: World, h: tg.Habits, seed: u64, ideal := false) -> (r: Score) {
	g := new(tg.Sheet); defer free(g)
	said := make([]Said, 4096); defer delete(said)
	p := plan_of(world)
	d, sky := Dice{seed * 1000 + 7}, Dice{seed * 1000 + 13 + u64(world) * 101}
	station: [tg.STATIONS]u16
	for i := 0; i < tg.STATIONS; {
		station[i] = u16(below(&d, tg.PLACES))
		ok := true
		for q in station[:i] { ok &&= far(q, station[i]) >= 6 }
		if ok { i += 1 }
	}
	tg.start(g, h, station, i32(p.crumbs))
	total := tg.matter(g)
	Pair :: [2]int
	all: [28]Pair
	n := 0
	for a in 0 ..< tg.STATIONS { for b in 0 ..< a { all[n] = {a, b}; n += 1 } }
	for i := 27; i > 0; i -= 1 { j := below(&d, i + 1); all[i], all[j] = all[j], all[i] }
	spot: [4][2]int
	for &q in spot { q = {below(&sky, tg.SIDE - 5), below(&sky, tg.SIDE - 5)} }
	kept: [32]struct {word: u16, at: int, home: int}
	name := 0
	tell :: proc(g: ^tg.Sheet, said: []Said, r: ^Score, name: ^int, from, to: int, word: u16, kept := -1) {
		name^ = name^ % 4000 + 1 // names above 4000 are for words that are kept
		f := far(g.station[from], g.station[to])
		r.wanted += 1
		id := name^
		if kept >= 0 { id = 4001 + kept; if !tg.ask(g, from, to, u16(id)) { return } } else if !tg.say(g, from, to, word, u16(id)) { return }
		said[id] = {word, i8(to), true, g.now + i32(2 * f + 16), g.now, i32(f)}
	}
	for t in 0 ..< LIFE {
		if p.gust > 0 && t % p.gust == 0 { x, y, power, to := below(&sky, tg.SIDE - 5), below(&sky, tg.SIDE - 5), 4 + below(&sky, 13), below(&sky, tg.PLACES); if p.spots > 0 { q := spot[below(&sky, p.spots)]; x, y = q[0], q[1] }; for dy in 0 ..< 6 { for dx in 0 ..< 6 { for down in ([]bool{false, true}) { tg.hit(g, (y + dy) * tg.SIDE + x + dx, down, power, to) } } } }
		if p.hole > 0 && t % p.hole == p.hole / 2 {
			tg.close_holes(g)
			for _ in 0 ..< 50 { m, size := below(&sky, tg.PLACES), 3 + below(&sky, 2); ok := true; for s in station { ok &&= far(s, u16(m)) > size + 1 }; if ok { tg.hole(g, m, size); break } }
		}
		if p.flip_ > 0 && t % p.flip_ == 0 { i := below(&sky, 2 * tg.DIMERS); tg.flip(&g.wall.a if i < tg.DIMERS else &g.wall.b, i % tg.DIMERS) }
		for k in 0 ..< p.kept {
			if t == k * 8 { kept[k] = {u16(roll(&d)), below(&d, tg.STATIONS), 0}; kept[k].home = (kept[k].at + 1 + below(&d, tg.STATIONS - 1)) % tg.STATIONS; tg.say(g, kept[k].home, kept[k].at, kept[k].word, u16(4001 + k), true) }
			if t >= 512 && t < LIFE - 128 && t % 128 == k * 5 { tell(g, said, &r, &name, kept[k].at, kept[k].home, kept[k].word, k) }
		}
		quiet := p.silence && t % 1024 >= 256 || t >= LIFE - 64
		if !quiet {
			turn := t / p.change % 3 if p.change > 0 else 0 // three groups take turns, and the first comes back
			for i in 0 ..< p.pairs { for back in 0 ..< 2 {
				if (t + i * 5 + back * 3) % p.every != 0 { continue }
				q := all[(turn * p.pairs + i) % 28]
				tell(g, said, &r, &name, q[back], q[1 - back], u16(roll(&d)))
			} }
		}
		if ideal { for i in 0 ..< tg.PLACES { if tg.has_tube(i, false) { g.right[i].thick = 26 }; if tg.has_tube(i, true) { g.down[i].thick = 26 } } }
		tg.step(g)
		for c in g.arrived[:g.n_arrived] {
			if c.keep { continue }
			s := &said[c.name]
			if !s.open || int(s.to) != int(c.to) || s.word != c.word { r.wrong += 1; continue }
			s.open = false
			if g.now <= s.late { r.right += 1; r.steps += int(g.now - s.start); r.least += int(s.far) }
		}
		if t % 64 == 0 { r.matter_off ||= !ideal && tg.matter(g) != total; for i in 0 ..< tg.PLACES { r.tubes += int(g.right[i].thick >= tg.CLOSED) + int(g.down[i].thick >= tg.CLOSED) } }
	}
	r.tubes /= LIFE / 64
	r.healed, r.lost = g.healed, g.lost
	return
}

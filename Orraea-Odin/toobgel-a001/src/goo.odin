// The living part: a sheet of goo in which tubes grow where somebody wants to talk, get stronger where they were hurt, and melt when nobody needs
// them. Four things happen everywhere at every tick, all of them between neighbours only:
//   scent   every station calls from time to time. A call runs quickly through tubes and slowly through goo, and every place remembers from
//           where it heard the newest call first. That is the way there. (Waiting times: the smallest sum wins.)
//   words   travel along the scent, one place per tick, on six lanes each way. Where no tube is, a word asks for one.
//   matter  thirteen crumbs close a tube. They come from the goo at its two ends and go back there. No crumb is ever made or lost.
//   shadow  the words themselves are written in the wall of one big tube, and its shadow heals them.
package toobgel

SIDE :: 24
PLACES :: SIDE * SIDE
STATIONS :: 8
CARDS :: 63 // words that can be under way or kept at the same time, 64 dimers for each
LANES :: 6 // six up, six down, and the seam
CLOSED :: STRANDS
FEED :: 3 // so many crumbs can an end pass on in one tick
WISH :: 4 // so long a tube is wished for after a word has asked

Tube :: struct {
	thick: i16, // 13 and more: closed, words can pass
	life:  i16, // ticks since use, counting down. A tube with life has a cap and does not shrink
	scar:  i16, // so much thicker than 13 it wants to be
	wish:  i16,
}
Habits :: struct {
	slow:    int, // ticks a call takes through one place of goo where nobody is hungry. A tube takes one
	slower:  int, // the same where hunger is heard: rather go round by a tube that is there than build a new one
	call:    int, // ticks between two calls of a station
	life:    int, // ticks that a tube keeps its cap after use
	purse:   int, // where hunger is heard, a way that takes longer than this is not begun
	pull:    int, // where hunger is louder on one side, so many quarters of the goo go there. 0: just share alike
	hunger:  int, // so far away an idle tube hears that somebody has not enough goo. Only then does it melt
	scar:    int, // a tube that was hurt wants to be so much thicker
	scar_max: int,
	fade:    int, // ticks after which a scar gets one thinner
	lanes:   int,
	melts, detours, ahead, feeds, shares, heals: bool, // shares: scars wait while somebody is hungry. ahead: a waiting word wishes for the whole way at once. feeds: tubes carry goo too
}
BEST :: Habits{slow = 1, slower = 2, call = 14, life = 18, purse = 40, pull = 4, hunger = 24, scar = 4, scar_max = 25, fade = 96, lanes = LANES, melts = true, detours = true, ahead = true, feeds = true, shares = true, heals = true}

State :: enum u8 {FREE, GOING, KEPT}
Card :: struct {
	word:  u16,
	name:  u16, // 12 bits, given by whoever sends it
	place: u16, // 10 bits
	to:    u8,
	state: State,
	keep:  bool, // stays at its station until it is asked for
}
card_bits :: proc "contextless" (c: Card) -> u64 { return u64(c.word) | u64(c.name & 4095) << 16 | u64(c.place & 1023) << 28 | u64(c.to & 7) << 38 | u64(c.state) << 41 | u64(c.keep) << 43 }
card_from :: proc "contextless" (b: u64) -> Card { return {u16(b), u16(b >> 16 & 4095), u16(b >> 28 & 1023), u8(b >> 38 & 7), State(min(b >> 41 & 3, 2)), b >> 43 & 1 != 0} }

Sheet :: struct {
	habits:  Habits,
	goo:     [PLACES]i32,
	dead:    [PLACES]bool,
	right, down: [PLACES]Tube,
	station: [STATIONS]u16,
	home:    [PLACES]i8, // station here, or -1
	heard:   [STATIONS][PLACES]i32, // number of the newest call
	since:   [STATIONS][PLACES]i32,
	way:     [STATIONS][PLACES]u8, // 0 right, 1 down, 2 left, 3 up, 4 unknown
	wishes:  [PLACES]u8, // for which stations a way is wanted here
	hunger:  [PLACES]u8,
	wall:    Wall,
	shadow:  Shadow,
	now:     i32,
	arrived: [CARDS]Card, // of this tick
	n_arrived: int,
	healed, lost: int,
}

next_to :: #force_inline proc "contextless" (p, way: int) -> int { // -1: the edge
	switch way {
	case 0: return p + 1 if p % SIDE < SIDE - 1 else -1
	case 1: return p + SIDE if p < PLACES - SIDE else -1
	case 2: return p - 1 if p % SIDE > 0 else -1
	case 3: return p - SIDE if p >= SIDE else -1
	}
	return -1
}
tube_at :: #force_inline proc "contextless" (g: ^Sheet, p, way: int) -> ^Tube { // the place on that side must exist
	switch way {
	case 0: return &g.right[p]
	case 1: return &g.down[p]
	case 2: return &g.right[p - 1]
	}
	return &g.down[p - SIDE]
}
ends_of :: #force_inline proc "contextless" (p: int, down: bool) -> (int, int) { return p, p + SIDE if down else p + 1 }
has_tube :: #force_inline proc "contextless" (p: int, down: bool) -> bool { return p < PLACES - SIDE if down else p % SIDE < SIDE - 1 }

start :: proc "contextless" (g: ^Sheet, h: Habits, station: [STATIONS]u16, crumbs: i32) {
	g^ = {habits = h, station = station}
	for &x in g.goo { x = crumbs }
	for &x in g.home { x = -1 }
	for p, s in station { g.home[p] = i8(s) }
	for s in 0 ..< STATIONS { for p in 0 ..< PLACES { g.way[s][p] = 4; g.heard[s][p] = -1 } }
	g.shadow = shadow_of(&g.wall)
}
matter :: proc "contextless" (g: ^Sheet) -> (n: int) { for p in 0 ..< PLACES { n += int(g.goo[p]) + int(g.right[p].thick) + int(g.down[p].thick) }; return }

// ---- Words. Every change on purpose is told to the shadow ----
card :: proc "contextless" (g: ^Sheet, i: int) -> Card { return card_from(g.wall.a[i]) }
write :: proc "contextless" (g: ^Sheet, i: int, c: Card) {
	new := card_bits(c)
	d := g.wall.a[i] ~ new
	for b in 0 ..< 64 { if d >> uint(b) & 1 != 0 { shadow_flip(&g.shadow, i * 64 + b) } }
	g.wall.a[i] = new
}
// First look, then read or write: a word must never be copied while it is hurt.
@(private)
look :: proc "contextless" (g: ^Sheet) {
	if !g.habits.heals { return }
	f := heal(&g.wall, &g.shadow, 1)
	#partial switch f.verdict {
	case .ONE, .TWO, .THE_SHADOW: g.healed += 1
	case .LOST: g.lost += 1; g.shadow = shadow_of(&g.wall) // three at once: go on with what is there
	}
}
say :: proc "contextless" (g: ^Sheet, from, to: int, word, name: u16, keep := false) -> bool {
	look(g)
	for i in 0 ..< CARDS { if g.wall.a[i] >> 41 & 3 == 0 { write(g, i, {word, name, g.station[from], u8(to), .GOING, keep}); return true } }
	return false
}
// The word that station `at` keeps under this name is sent to `to`. It is still kept.
ask :: proc "contextless" (g: ^Sheet, at, to: int, name: u16) -> bool {
	look(g)
	for i in 0 ..< CARDS {
		c := card(g, i)
		if c.state == .KEPT && c.name == name && c.place == g.station[at] { return say(g, at, to, c.word, name) }
	}
	return false
}

// ---- Weather ----
// Knocks crumbs off a tube. The wind drops them somewhere else, or, if that place is a hole, where they were.
hit :: proc "contextless" (g: ^Sheet, p: int, down: bool, power, to: int) {
	if !has_tube(p, down) { return }
	t := &g.down[p] if down else &g.right[p]
	n := min(i16(power), t.thick)
	if n == 0 { return }
	if t.thick >= CLOSED { t.scar = min(t.scar + i16(g.habits.scar), i16(g.habits.scar_max)) }
	t.thick -= n
	if g.dead[to] { drop(g, p, down, n) } else { g.goo[to] += i32(n) }
}
@(private)
drop :: proc "contextless" (g: ^Sheet, p: int, down: bool, n: i16) {
	a, b := ends_of(p, down)
	half := i32(n) >> 1
	if g.dead[a] { g.goo[b] += i32(n) } else if g.dead[b] { g.goo[a] += i32(n) } else { g.goo[a] += i32(n) - half; g.goo[b] += half }
}
// A hole. What was there is pushed to its rim.
hole :: proc "contextless" (g: ^Sheet, middle, radius: int) {
	mx, my := middle % SIDE, middle / SIDE
	pushed := i32(0)
	near :: proc "contextless" (p, mx, my: int) -> int { x, y := p % SIDE - mx, p / SIDE - my; return x * x + y * y }
	for p in 0 ..< PLACES { if near(p, mx, my) <= radius * radius && g.home[p] < 0 { g.dead[p] = true } }
	for p in 0 ..< PLACES {
		if g.dead[p] { pushed += g.goo[p]; g.goo[p] = 0 }
		for down in ([]bool{false, true}) {
			if !has_tube(p, down) { continue }
			a, b := ends_of(p, down)
			if !g.dead[a] && !g.dead[b] { continue }
			t := &g.down[p] if down else &g.right[p]
			if g.dead[a] && g.dead[b] { pushed += i32(t.thick) } else { g.goo[b if g.dead[a] else a] += i32(t.thick) }
			t^ = {}
		}
	}
	for pushed > 0 { for p in 0 ..< PLACES { if pushed > 0 && !g.dead[p] && near(p, mx, my) <= (radius + 2) * (radius + 2) { g.goo[p] += 1; pushed -= 1 } } }
}
close_holes :: proc "contextless" (g: ^Sheet) { g.dead = {} }

// ---- One tick ----
@(private)
scent :: proc "contextless" (g: ^Sheet) {
	for s in 0 ..< STATIONS {
		if g.now % i32(g.habits.call) == i32(s * g.habits.call / STATIONS) { at := g.station[s]; g.heard[s][at], g.since[s][at] = g.now, g.now }
		heard, since, way := &g.heard[s], &g.since[s], &g.way[s]
		for p in 0 ..< PLACES {
			if g.dead[p] || p == int(g.station[s]) { continue }
			best, best_way, through_tube := heard[p], 4, false
			for w in 0 ..< 4 {
				q := next_to(p, w)
				if q < 0 || g.dead[q] || heard[q] < best || heard[q] < 0 || heard[q] == heard[p] { continue }
				closed := tube_at(g, p, w).thick >= CLOSED
				time := 1 if closed else g.habits.slower if g.hunger[p] > 0 else g.habits.slow
				if since[q] + i32(time) > g.now { continue }
				if heard[q] > best || closed && !through_tube { best, best_way, through_tube = heard[q], w, closed }
			}
			if best_way < 4 { heard[p], since[p], way[p] = best, g.now, u8(best_way) }
		}
	}
}
// The way without scent: first sideways, then up or down.
@(private)
straight :: proc "contextless" (p, to: int) -> int {
	x, y := to % SIDE - p % SIDE, to / SIDE - p / SIDE
	if x != 0 { return 0 if x > 0 else 2 }
	return 1 if y > 0 else 3
}
@(private)
words :: proc "contextless" (g: ^Sheet) {
	used: [2][2][PLACES]u8 // down, back, place
	g.n_arrived = 0
	for i in 0 ..< CARDS {
		c := card(g, i)
		if c.state != .GOING || int(c.place) >= PLACES { continue }
		p := int(c.place)
		if p == int(g.station[c.to]) {
			if c.keep { c.state = .KEPT; write(g, i, c) } else { write(g, i, {}) }
			g.arrived[g.n_arrived] = c
			g.n_arrived += 1
			continue
		}
		w := int(g.way[c.to][p]) if g.habits.detours else straight(p, int(g.station[c.to]))
		if w > 3 { continue }
		q := next_to(p, w)
		if q < 0 || g.dead[q] { continue }
		t := tube_at(g, p, w)
		if t.thick < CLOSED { if g.hunger[p] > 0 && int(g.since[c.to][p] - g.heard[c.to][p]) > g.habits.purse { continue }; t.wish = WISH; if g.habits.ahead { g.wishes[p] |= 1 << c.to }; continue }
		lane := &used[w & 1][w >> 1][min(p, q)]
		if int(lane^) >= g.habits.lanes { continue }
		lane^ += 1
		t.life = i16(g.habits.life)
		c.place = u16(q)
		write(g, i, c)
	}
}
// A wish runs ahead along the scent, one place per tick, so that all tubes of a way grow at the same time.
@(private)
run_ahead :: proc "contextless" (g: ^Sheet) {
	old := g.wishes
	g.wishes = {}
	for m, p in old {
		if m == 0 { continue }
		for s in 0 ..< STATIONS {
			if m >> uint(s) & 1 == 0 || p == int(g.station[s]) { continue }
			w := int(g.way[s][p]) if g.habits.detours else straight(p, int(g.station[s]))
			q := next_to(p, w)
			if w > 3 || q < 0 || g.dead[q] || g.dead[p] { continue }
			t := tube_at(g, p, w)
			if t.thick < CLOSED { t.wish = WISH }
			g.wishes[q] |= 1 << uint(s)
		}
	}
}
@(private)
crumbs :: proc "contextless" (g: ^Sheet) {
	ends: [PLACES]u8 // closed tubes at each place
	for p in 0 ..< PLACES { for down in ([]bool{false, true}) {
		if has_tube(p, down) && (g.down[p] if down else g.right[p]).thick >= CLOSED { a, b := ends_of(p, down); ends[a] += 1; ends[b] += 1 }
	} }
	{ // hunger is heard one place further at every tick, and gets weaker
		old := g.hunger
		for p in 0 ..< PLACES { h := u8(1); for w in 0 ..< 4 { q := next_to(p, w); if q >= 0 { h = max(h, old[q]) } }; g.hunger[p] = h - 1 }
	}
	fading := g.now % i32(g.habits.fade) == 0
	for p in 0 ..< PLACES { for down in ([]bool{false, true}) {
		if !has_tube(p, down) { continue }
		t := &g.down[p] if down else &g.right[p]
		a, b := ends_of(p, down)
		if fading && t.scar > 0 { t.scar -= 1 }
		wanted := t.wish > 0 || t.life > 0
		if t.wish > 0 { t.wish -= 1 }
		if t.life > 0 { t.life -= 1 }
		if wanted && !g.dead[a] && !g.dead[b] {
			for e in ([]int{a, b}) {
				scar := 0 if g.habits.shares && g.hunger[e] > 0 else t.scar
				n := min(i32(CLOSED + scar - t.thick), FEED, g.goo[e])
				if n > 0 { g.goo[e] -= n; t.thick += i16(n) }
			}
			if t.thick < CLOSED { for e in ([]int{a, b}) { if g.goo[e] < FEED { g.hunger[e] = u8(g.habits.hunger) } } }
			continue
		}
		if wanted || t.thick == 0 || t.thick >= CLOSED && !g.habits.melts { continue }
		loose := ends[a] == 1 && g.home[a] < 0 || ends[b] == 1 && g.home[b] < 0 // an end that leads nowhere and has no cap
		if t.thick < CLOSED || loose || max(g.hunger[a], g.hunger[b]) > 0 { n := min(t.thick, FEED); t.thick -= n; drop(g, p, down, n) }
	} }
	// Goo evens itself out: at every tick a quarter of all neighbours meet in pairs and share alike. An odd crumb goes to and fro.
	down, second := g.now & 1 == 1, int(g.now >> 1 & 1)
	for p in 0 ..< PLACES {
		if has_tube(p, down) && (p / SIDE if down else p % SIDE) & 1 == second { a, b := ends_of(p, down); share(g, a, b) }
	}
	if g.habits.feeds { for p in 0 ..< PLACES { if g.right[p].thick >= CLOSED { share(g, p, p + 1) }; if g.down[p].thick >= CLOSED { share(g, p, p + SIDE) } } }
}
@(private)
share :: #force_inline proc "contextless" (g: ^Sheet, a, b: int) {
	if g.dead[a] || g.dead[b] { return }
	n := (g.goo[a] - g.goo[b] + i32(a >> 1 + int(g.now >> 2)) & 1) >> 1
	if g.habits.pull > 0 && g.hunger[a] != g.hunger[b] {
		all := g.goo[a] + g.goo[b]
		more := (all * i32(g.habits.pull) + 2) >> 2
		n = more - g.goo[b] if g.hunger[b] > g.hunger[a] else g.goo[a] - more
	}
	g.goo[a] -= n
	g.goo[b] += n
}
step :: proc "contextless" (g: ^Sheet) {
	look(g)
	if g.habits.detours { scent(g) }
	words(g)
	if g.habits.ahead { run_ahead(g) }
	crumbs(g)
	g.now += 1
}

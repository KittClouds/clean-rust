// One life: a childhood, then the same moment lived on in many ways, with the same letters.
package main

import "core:fmt"
import g "../../bc-goldentimegel-a00/src"
import h "../../bc-goldentimegel-a03/src"
import r "../src"

Dice :: struct {s: u64}
roll :: proc(d: ^Dice) -> u64 { d.s += 0x9E37_79B9_7F4A_7C15; z := d.s; z = (z ~ z >> 30) * 0xBF58_476D_1CE4_E5B9; z = (z ~ z >> 27) * 0x94D0_49BB_1331_11EB; return z ~ z >> 31 }
below :: proc(d: ^Dice, x: int) -> int { return int(roll(d) >> 33) % x }

N :: 4096
CHILDHOOD :: 6144 // friends change
EVENING :: 2048 // they stay
FEEL :: 192 // six letters each: after a change, before anybody becomes young. In calm the same time passes without a change
AFTER :: 16384
BIN :: 256
STRAY :: 10 // letters in 100 that go to just anybody
STAY :: 30 // a friend stays for so many letters on average
Law :: enum u8 {HOMES, TRAILS} // camp three: homes and reasons. Camp two: no homes, letters lay the roads and keep them
Sky :: enum u8 {CALM, CHANGE, UPHEAVAL} // nothing happens; all friends change once; they do, and go on changing
Bin :: struct {tubes, late, built: int}
World :: struct {
	b:       g.Body,
	d:       h.Ground,
	web:     h.Web,
	cell:    [8]h.Cell,
	st, friend, stay: [8]int,
	law:     Law,
	restless, stale, busy: bool,
	talk:    Dice,
	name:    int,
	out:     [512]struct {name, birth, least: int}, // letters under way
	n_out:   int,
	thick:   [2][]i16, // of a tick ago
	sent, came, lost, refused, took, least: int,
	now:     Bin,
}
make_world :: proc() -> (w: ^World) {
	w = new(World); b := &w.b
	b.dead, b.goo, b.line, b.post, b.used = make([]u8, N), make([]i32, N), make([]u8, N), make([][2]u8, N), make([][4]u8, N)
	b.tube, b.hunger = {make([]g.Tube, N), make([]g.Tube, N)}, {make([]u8, N), make([]u8, N)}
	b.letters, b.memory, b.reports = make([]g.Armoured, 256), make([]g.Memory, 65536), make([]g.Report, 768)
	for &x in b.scent[:8] { x.mark, x.front = make([]g.Mark, N), make([]i32, N) }
	w.d = {b, {make([]u8, N), make([]u8, N)}, make([]i32, N), make([]i32, N)}
	w.thick = {make([]i16, N), make([]i16, N)}
	return
}
become :: proc(to, from: ^World) { // everything is copied, nothing is shared
	was := to^
	to^ = from^
	b, a, c := &to.b, &was.b, &from.b
	b.dead, b.goo, b.line, b.post, b.used, b.tube, b.hunger, b.letters, b.memory, b.reports = a.dead, a.goo, a.line, a.post, a.used, a.tube, a.hunger, a.letters, a.memory, a.reports
	copy(b.dead, c.dead); copy(b.goo, c.goo); copy(b.line, c.line); copy(b.post, c.post); copy(b.used, c.used); copy(b.letters, c.letters); copy(b.memory, c.memory); copy(b.reports, c.reports)
	for &x, i in b.scent { x.mark, x.front = a.scent[i].mark, a.scent[i].front; copy(x.mark, c.scent[i].mark); copy(x.front, c.scent[i].front) }
	to.d, to.thick = was.d, was.thick
	to.d.b = b
	for q in 0 ..< 2 { copy(b.tube[q], c.tube[q]); copy(b.hunger[q], c.hunger[q]); copy(to.d.want[q], from.d.want[q]); copy(to.thick[q], from.thick[q]) }
}
born :: proc(w: ^World, law: Law, by_lot: bool, seed: u64) {
	b := &w.b
	hab := g.GOOD_HABITS; hab.slip = true
	if law != .TRAILS { hab.life = 1 }
	g.wake(b, 6, hab, 4)
	for p in 0 ..< N { x, y := p & 63, p >> 6; if x & 7 == 7 && y & 7 == 7 || x > 55 && y > 55 { if b.dead[p] == 0 { b.dead[p] = 1 }; b.goo[p] = 0 } } // camp three's sheet
	luck := Dice{seed}
	w.talk, w.law, w.restless, w.stale, w.busy = Dice{seed + 1}, law, true, true, true
	for i := 0; i < 8; { q := below(&luck, N); ok := b.dead[q] == 0; for x in w.st[:i] { ok &&= g.apart(b.size, x, q) >= 12 }; if ok { w.st[i] = q; i += 1 } }
	for &f, i in w.friend { f = (i + 1 + below(&w.talk, 7)) & 7; w.stay[i] = 1 + below(&w.talk, 2 * STAY) }
	w.web.size, w.web.spread = b.size, by_lot
	for &a in w.web.site { for { a = i32(below(&luck, N)); if b.dead[a] == 0 { break } } }
	for &a, i in w.web.at { a = i32(w.st[i]) if i < 8 else -1 }
}
day :: proc(w: ^World) {
	b, tick := &w.b, w.b.now
	if tick & 3 == 0 {
		i := tick >> 2 & 7
		// The dice are thrown in the same way whether friends change or not, so that all lives hear the same talk
		f, long, stray, other := below(&w.talk, 6), 1 + below(&w.talk, 2 * STAY), below(&w.talk, 100), below(&w.talk, 7)
		if w.restless { if w.stay[i] == 0 { new_friend(w, i, f); w.stay[i] = long }; w.stay[i] -= 1 }
		to := w.friend[i] if stray >= STRAY else (i + 1 + other) & 7
		w.name = w.name % 65000 + 1
		w.sent += 1
		if g.send(b, w.st[i], w.st[to], u16(w.name), u32(w.name)) { w.out[w.n_out] = {w.name, tick, g.apart(b.size, w.st[i], w.st[to])}; w.n_out += 1 } else { w.refused += 1 }
		h.wrote(&w.cell[i], to, {})
		if w.law != .TRAILS { rate := h.rates(&w.cell[i], {}); _, changed := h.decide(&w.web, i, &rate); w.busy |= changed; w.stale |= changed }
	}
	if w.law != .TRAILS && tick & 7 == 7 {
		if w.busy { for _ in 0 ..< 4 { w.busy = h.turn(&w.web); w.stale |= w.busy } }
		if w.stale && !w.busy { to := h.hands(&w.web); h.lay(&w.d, &w.web.at, &to); w.stale = false }
	}
	g.live(b)
	if w.law != .TRAILS { h.tend(&w.d) }
	for x in b.reports[:b.n_reports] {
		k := -1; for l, j in w.out[:w.n_out] { if l.name == int(x.letter.name) { k = j; break } }
		if k < 0 { continue }
		if x.news == .ARRIVED { w.came += 1; w.took += b.now - w.out[k].birth; w.least += w.out[k].least; for q, j in w.st { if q == int(x.letter.to) { for p, m in w.st { if p == int(x.letter.from) { h.came(&w.cell[j], m) } } } } } else { w.lost += 1 }
		w.n_out -= 1; w.out[k] = w.out[w.n_out]
	}
	for l in w.out[:w.n_out] { w.now.late += int(b.now - l.birth > l.least) } // one for every tick that a letter is later than it had to be
	for q in 0 ..< 2 { for t, p in b.tube[q] { w.now.tubes += int(t.thick); if t.thick > w.thick[q][p] { w.now.built += int(t.thick - w.thick[q][p]) }; w.thick[q][p] = t.thick } }
}
new_friend :: proc(w: ^World, i, f: int) { a := (i + 1 + f) & 7; if a == w.friend[i] { a = (i + 7) & 7 }; w.friend[i] = a }
closed :: proc(w: ^World) -> (n: int) { for q in w.b.tube { for t in q { n += int(t.thick >= g.CLOSED) } }; return }

HEAD :: "life,body,roads,world,head,feet,tubes_at_start,sent,came,lost,refused,under_way,took,least,off,homes,molts"
// How it goes on from now. molt: is it time to become young on the feet at this tick?
Rhythm :: struct {every: int, once, if_messy, fade: bool}
time_to_molt :: proc(w: ^World, r: Rhythm, tick: int) -> bool {
	if r.once { return tick == 0 }
	if r.every == 0 || tick % r.every != 0 { return false }
	if !r.if_messy { return true }
	n, idle := 0, 0
	for q in w.b.tube { for t in q { if t.thick >= g.CLOSED { n += 1; idle += int(t.life == 0) } } }
	return 4 * idle > n
}
go_on :: proc(w, eve: ^World, life: int, body: Law, roads: string, sky: Sky, head: bool, feet: string, rhythm: Rhythm) {
	become(w, eve)
	start, matter := closed(w), g.matter(&w.b)
	w.sent, w.came, w.lost, w.refused, w.took, w.least = 0, 0, 0, 0, 0, 0
	waiting, molts := w.n_out, 0
	if head { for &c in w.cell { r.young_head(&c) } }
	bins: [AFTER / BIN]Bin
	for tick in 0 ..< AFTER {
		if time_to_molt(w, rhythm, tick) { r.young_feet(&w.b, &w.web, &w.d); w.busy, w.stale = true, true; molts += 1; for q in w.thick { for &x in q { x = 0 } } }
		if tick % BIN == 0 { w.now = {} }
		day(w)
		if rhythm.fade { for &q in w.b.tube { for &t, p in q { if t.life == 0 && t.thick >= g.CLOSED { t.thick -= 1; w.b.goo[p] += 1 } } } }
		if tick % BIN == BIN - 1 { bins[tick / BIN] = w.now }
	}
	homes := 0; for a in w.web.at[8:] { homes += int(a >= 0) }
	fmt.printf("%d,%v,%s,%v,%s,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d", life, body, roads, sky, "young" if head else "old", feet, start, w.sent + waiting, w.came, w.lost, w.refused, w.n_out, w.took, w.least, g.matter(&w.b) - matter, homes, molts)
	for x in bins { fmt.printf(",%d,%d,%d", x.tubes, x.late, x.built) }
	fmt.println()
}
grow_up :: proc(law: Law, by_lot: bool, seed: u64) -> (w: ^World) {
	w = make_world(); born(w, law, by_lot, seed)
	for t in 0 ..< CHILDHOOD + EVENING { if t == CHILDHOOD { w.restless = false }; day(w) }
	return
}
// What happens before anybody becomes young. The same for all who come from the same childhood
evening :: proc(eve, child: ^World, body: Law, tidy: bool, sky: Sky, seed: u64) {
	become(eve, child)
	if sky != .CALM { eve.restless = sky == .UPHEAVAL; for i in 0 ..< 8 { new_friend(eve, i, below(&Dice{seed + 77 + u64(i)}, 6)); eve.stay[i] = 6 + below(&Dice{seed + 177 + u64(i)}, 2 * STAY) } }
	for _ in 0 ..< FEEL { day(eve) }
	if body == .TRAILS && tidy { eve.b.habits.life = g.GOOD_HABITS.life; for q in eve.b.tube { for &t in q { if t.thick >= g.CLOSED { t.life = i16(g.GOOD_HABITS.life) } } } } // the letters take over the roads of the homes
	eve.law, eve.web.spread, eve.busy = body, false, true
}
FEET := [2]struct {name: string, r: Rhythm}{{"old", {}}, {"young", {once = true}}}
one :: proc(life: int, seed: u64) {
	// Three childhoods with the same letters: homes that roll (tidy), homes that stand where chance has put them (messy), no homes, letters lay the roads (messy)
	tidy, by_lot, trodden := grow_up(.HOMES, false, seed), grow_up(.HOMES, true, seed), grow_up(.TRAILS, false, seed)
	eve, w := make_world(), make_world()
	for body in Law { for messy in ([2]bool{true, false}) { for sky in Sky {
		evening(eve, tidy if !messy else trodden if body == .TRAILS else by_lot, body, !messy, sky, seed)
		for head in ([2]bool{false, true}) { if body == .HOMES || !head { for f in FEET { go_on(w, eve, life, body, "messy" if messy else "tidy", sky, head, f.name, f.r) } } } // nobody asks a head where letters lay the roads
	} } }
	free_all(context.allocator)
}
// The second part: becoming young again and again. Each body as its own camp grew it, while friends change without end.
RHYTHMS := [9]struct {name: string, r: Rhythm}{{"never", {}}, {"once", {once = true}}, {"8192", {every = 8192}}, {"4096", {every = 4096}}, {"2048", {every = 2048}}, {"1024", {every = 1024}}, {"512", {every = 512}}, {"if_messy", {every = 1024, if_messy = true}}, {"fade", {fade = true}}}
rhythms :: proc(life: int, seed: u64) {
	tidy, trodden := grow_up(.HOMES, false, seed), grow_up(.TRAILS, false, seed)
	eve, w := make_world(), make_world()
	for body in Law {
		evening(eve, trodden if body == .TRAILS else tidy, body, false, .UPHEAVAL, seed)
		for x in RHYTHMS { if body == .TRAILS || !x.r.fade && !x.r.if_messy { go_on(w, eve, life, body, "own", .UPHEAVAL, false, x.name, x.r) } } // roads of homes fade anyway, and none lies idle
	}
	free_all(context.allocator)
}

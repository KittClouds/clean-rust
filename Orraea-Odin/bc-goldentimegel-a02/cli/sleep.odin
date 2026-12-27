package main

import "core:fmt"
import g "../../bc-goldentimegel-a00/src"
import n "../../bc-goldentimegel-a01/src"
import m "../src"

Dice :: struct {s: u64}
roll :: proc(d: ^Dice) -> u64 { d.s += 0x9E37_79B9_7F4A_7C15; z := d.s; z = (z ~ z >> 30) * 0xBF58_476D_1CE4_E5B9; z = (z ~ z >> 27) * 0x94D0_49BB_1331_11EB; return z ~ z >> 31 }
below :: proc(d: ^Dice, x: int) -> int { return int(roll(d) >> 33) % x }

Night :: enum {NEVER, FEW, HOMES, HALF, HALF_NO_CHOICE, ALL}
Life :: struct {hurt, recall, moved: bool, night: Night}
SETTLE, OPEN, NIGHT, WATCH, NIGHTS, LAST :: 2048, 512, 1024, 384, 8, 1024
Seen :: struct {cost: m.Cost, live, sent, home, dreams, asleep, kept, not_whole, wrong_memory, matter_off: int}
// One life on a sheet of 2^k x 2^k, a nest of 63 small gels. The same world and the same letters for every way of living.
live :: proc(l: Life, seed: u64, crumbs: i32, k: uint) -> (r: Seen) {
	ks := []uint{k - 3, 3}
	side, m0 := 1 << k, 1 << (2 * k - 6)
	total := n.places_of(ks)
	fibres: [n.LAYERS][]g.Cell; for i in 0 ..< 2 { fibres[i] = make([]g.Cell, g.RUNGS_MAX * m0) }
	t := n.nest_on(ks, make([]g.Cell, n.rungs_of(ks) * total), make([]u32, total), fibres[:2])
	e: n.Echo; for i in 0 ..< 2 { for &x in e.at[i] { x = make([]i32, len(t.book[i].cells)) } }
	n.echoes(&t, &e)
	w := n.Bench{{make([]u8, g.CHECKS_MAX * m0), make([]g.Cell, g.CHECKS_MAX * m0), make([]i32, g.CHECKS_MAX * m0), make([]g.Cell, g.RUNGS_MAX * m0), make([]u32, m0)}, make([]u32, m0), make([]u8, total), make([]u8, total), make([][n.LAYERS]u64, total)}
	h := g.GOOD_HABITS; h.slip = true
	b := new(g.Body)
	b.dead, b.goo, b.line, b.post, b.used = make([]u8, total), make([]i32, total), make([]u8, total), make([][2]u8, total), make([][4]u8, total)
	b.tube = {make([]g.Tube, total), make([]g.Tube, total)}
	b.hunger = {make([]u8, total), make([]u8, total)}
	b.letters, b.memory, b.reports = make([]g.Armoured, 256), make([]g.Memory, 65536), make([]g.Report, 768)
	for &x in b.scent { x.mark, x.front = make([]g.Mark, total), make([]i32, total) }
	g.wake(b, k, h, crumbs)
	d := m.Dreamer{&t, &e, &w, b, make([]i32, total)}
	dice := Dice{seed}
	picture := make([]g.Cell, total)
	for p in 0 ..< total {
		x, y := n.at_(&t, p); f := y * side + x; d.flat[p] = i32(f)
		if !n.exists(&t, p) { if b.dead[f] == 0 { b.dead[f] = 1 }; b.goo[f] = 0; continue }
		picture[p] = roll(&dice) &~ m.TUBES
		t.cells[p], t.cells[total + p] = picture[p], roll(&dice)
	}
	n.settle(&t)
	st: [8]int
	for i := 0; i < 8; { q := below(&dice, total); ok := b.dead[q] == 0; for x in st[:i] { ok &&= g.apart(b.size, x, q) >= 12 }; if ok { st[i] = q; i += 1 } }
	pair: [8][2]int; for &p, i in pair { p = {st[i], st[(i + 1 + below(&dice, 7)) % 8]} }
	birth := make([]int, 65536)
	sleep := seed + 9
	matter := g.matter(b)
	name, hole := 0, -1
	R :: 5
	begin := SETTLE + OPEN + 256
	old, now: m.Cost
	who: [64]bool
	homes: [64]m.Home; for &x in homes { x = m.home_of(0, 0) }
	passed: [64]i32
	watch := false
	dreaming := false
	for tick in 0 ..< begin + (NIGHTS + 1) * NIGHT + LAST {
		if tick == SETTLE { m.note(&d) }
		if l.hurt && tick == SETTLE {
			pick := Dice{seed + 77}
			for _ in 0 ..< 5000 {
				c := below(&pick, total - 1); ok, busy := true, false
				for q in st { dx, dy := q & (side - 1) - c & (side - 1), q >> k - c >> k; ok &&= dx * dx + dy * dy > (R + 1) * (R + 1) }
				if !ok { continue }
				for f in 0 ..< total { dx, dy := f & (side - 1) - c & (side - 1), f >> k - c >> k; if dx * dx + dy * dy <= R * R { busy ||= b.tube[0][f].thick >= g.CLOSED && b.tube[0][f].life > 0 || b.tube[1][f].thick >= g.CLOSED && b.tube[1][f].life > 0 } }
				if busy { hole = c; break }
			}
			if hole >= 0 { g.tear(b, hole, R, 1); for p in 0 ..< total { if n.exists(&t, p) && b.dead[d.flat[p]] != 0 { t.lost[p] = 1 << uint(t.rungs) - 1; for q in 0 ..< t.rungs { t.cells[q * total + p] = 0 } } } }
		}
		if hole >= 0 && tick == SETTLE + OPEN { // the skin closes, and the memory of picture and tubes comes back
			g.close(b, hole, R, 1)
			r.not_whole += int(!m.recall(&d))
			if l.recall { m.put_back(&d) } else { m.note(&d) }
		}
		since := tick - begin
		if since >= 0 && since < (NIGHTS + 1) * NIGHT {
			phase, night := since % NIGHT, since / NIGHT
			if phase == 0 && night > 0 && l.night != .NEVER {
				if l.night == .ALL { for &x, i in who { x = i < 63 }; r.asleep += 63 } else { r.asleep += m.fall_asleep(&d, homes[:], l.night == .HOMES, 8 if l.night == .FEW || l.night == .HOMES else 31, &sleep, who[:]) }
				m.forget(&d, who[:]); r.dreams += 1; dreaming = true
			}
			if phase == NIGHT - WATCH { now = {}; watch = true }
			if phase == NIGHT - 1 {
				watch = false
				if !dreaming { old = now } else {
					dreaming = false
					whole := m.recall(&d)
					r.not_whole += int(!whole)
					if l.night == .HALF_NO_CHOICE || !whole || m.better(now, old) {
						if !whole { for &x in t.lost { x = 0 }; for p in 0 ..< total { if n.exists(&t, p) { t.cells[p] = picture[p] | m.anatomy(&d, p) } }; n.settle(&t) } // everything is forgotten. Somebody from outside has to begin a new book
						m.note(&d); old = now; r.kept += 1
					} else { m.put_back(&d) }
					for p in 0 ..< total { if n.exists(&t, p) && t.cells[p] &~ m.TUBES != picture[p] { r.wrong_memory += 1; break } }
				}
			}
		}
		if l.moved && tick == begin { for &q in pair { for { a, c := below(&dice, 8), below(&dice, 8); if a != c { q = {st[a], st[c]}; break } } } } // from now on other people write to each other
		last := tick >= begin + (NIGHTS + 1) * NIGHT
		if tick % 4 == 0 { p := pair[tick / 4 % 8]; name = name % 65000 + 1; birth[name] = tick; ok := g.send(b, p[0], p[1], u16(name), u32(name)); if last { r.sent += int(ok) } }
		g.live(b)
		m.listen(&d, passed[:])
		if tick % m.WINDOW == m.WINDOW - 1 { m.speak(&d, passed[:], homes[:]) }
		for x in b.reports[:b.n_reports] {
			if x.news != .ARRIVED { continue }
			took, least := b.now - birth[x.letter.name], g.apart(b.size, int(x.letter.from), int(x.letter.to))
			if watch { now.ticks += took; now.least += least }
			if last { r.cost.ticks += took; r.cost.least += least; r.home += 1 }
		}
		if tick % 16 == 0 { if watch { now.bound += m.bound(b) }; if last { r.cost.bound += m.bound(b); for q in b.tube { for x in q { r.live += int(x.thick >= g.CLOSED && x.life > 0) } } } }
	}
	r.matter_off = int(g.matter(b) != matter)
	return
}
WAYS := [16]struct {name: string, l: Life}{
	{"NEVER", {}}, {"FEW", {night = .FEW}}, {"HOMES", {night = .HOMES}}, {"HALF", {night = .HALF}}, {"NO_CHOICE", {night = .HALF_NO_CHOICE}}, {"ALL_FORGET", {night = .ALL}},
	{"MOVED_NEVER", {moved = true}}, {"MOVED_FEW", {moved = true, night = .FEW}}, {"MOVED_HOMES", {moved = true, night = .HOMES}}, {"MOVED_HALF", {moved = true, night = .HALF}}, {"MOVED_NO_CHOICE", {moved = true, night = .HALF_NO_CHOICE}},
	{"SCAR", {hurt = true}}, {"RECALL", {hurt = true, recall = true}}, {"SCAR_HOMES", {hurt = true, night = .HOMES}}, {"SCAR_HALF", {hurt = true, night = .HALF}}, {"RECALL_HALF", {hurt = true, recall = true, night = .HALF}},
}
sleep :: proc(from, count: int, seed: u64, k: uint) {
	fmt.println("gate,life,way,upkeep,ticks,least,tubes_in_use,sent,home,dreams,asleep,kept,not_whole,wrong_memory,matter_off")
	for i in from ..< from + count { for w in WAYS {
		if k > 6 && w.name != "NEVER" && w.name != "HOMES" && w.name != "HALF" { continue }
		r := live(w.l, seed * 100000 + u64(i) * 7919, 4, k)
		free_all(context.allocator)
		fmt.printf("%s,%d,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n", "sleep" if k == 6 else "wide", i, w.name, r.cost.bound / 64, r.cost.ticks, r.cost.least, r.live / 64, r.sent, r.home, r.dreams, r.asleep, r.kept, r.not_whole, r.wrong_memory, r.matter_off)
	} }
}
// How many can sleep at the same time, when they lie down one after the other by lot and nobody whom the others could not wake?
beds :: proc(count: int, seed: u64) {
	fibres: [n.LAYERS][]g.Cell; for i in 0 ..< 2 { fibres[i] = make([]g.Cell, g.RUNGS_MAX * 64) }
	t := n.nest_on({3, 3}, make([]g.Cell, 12 * 4096), make([]u32, 4096), fibres[:2])
	w := n.Bench{{make([]u8, g.CHECKS_MAX * 64), make([]g.Cell, g.CHECKS_MAX * 64), make([]i32, g.CHECKS_MAX * 64), make([]g.Cell, g.RUNGS_MAX * 64), make([]u32, 64)}, make([]u32, 64), nil, nil, nil}
	d := m.Dreamer{t = &t, w = &w}
	dice, homes, who := seed, [64]m.Home{}, [64]bool{}
	many: [64]int
	for _ in 0 ..< count { many[m.fall_asleep(&d, homes[:], false, 63, &dice, who[:])] += 1 }
	fmt.println("gate,asleep,nights")
	for x, i in many { if x > 0 { fmt.printf("beds,%d,%d\n", i, x) } }
}

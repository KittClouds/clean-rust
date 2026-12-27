package main

import "core:fmt"
import n "../src"

// N6. Everything at once. Writes go on while wounds are open, wherever there is skin. A letter moves one place in a tick.
Post :: struct {at, to, from: int, path: []i32, i, len: int, weather: int, open: bool}
life :: proc(ks: []uint, seed: u64) {
	d, sky, dirt := Dice{seed * 10 + 1}, Dice{seed * 10 + 2}, Dice{seed * 10 + 3}
	s := shelf(ks, &d)
	t := &s.t
	total, small := t.total, 1 << (2 * ks[0])
	m := n.Rooms{t, small, make([]u8, total), make([]i32, total), make([]i32, total)}
	for &x, p in m.dead { x = u8(!n.exists(t, p)) }
	for gel := 0; gel < total; gel += small { n.look_round(&m, gel) }
	w := n.Small{make([]i32, small), make([]i32, small)}
	truth, queue := make([]i32, total), make([]i32, total)
	station: [10]int; far: [10][]i32
	for i := 0; i < 10; { p := below(&d, total); ok := m.dead[p] == 0; for q in station[:i] { ok &&= n.apart(t, p, q) > s.side / 6 }; if ok { station[i] = p; far[i] = make([]i32, total); n.call_out(&m, p, far[i]); i += 1 } }
	post := make([]Post, 600); for &l in post { l.path = make([]i32, small) }
	Wound :: struct {places: [dynamic]i32, till: int}
	wounds: [dynamic]Wound
	weather, all := 0, u32(1) << uint(t.rungs) - 1
	writes, sent, home, torn, nowhere, wrong, opened, closed, whole, steps, touched := 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	TICKS := 3000 if t.layers == 2 else 900
	for tick := 0; tick < TICKS + 6000; tick += 1 {
		changed := false
		if tick % 150 == 75 && tick < TICKS {
			x: Wound; x.till = tick + 230
			kind := below(&sky, 4)
			if kind == 0 { gel := below(&sky, total / small) * small; for p in gel ..< gel + small { append(&x.places, i32(p)) } } else if kind == 1 { cx, cy := n.at_(t, station[below(&sky, 10)]); for v in cy - 7 ..= cy + 7 { for u in cx - 7 ..= cx + 7 { if u >= 0 && v >= 0 && u < s.side && v < s.side && max(abs(u - cx), abs(v - cy)) == 7 { append(&x.places, i32(spot(t, u, v))) } } } } else {
				cx, cy, r := below(&sky, s.side), below(&sky, s.side), s.side / 20 + below(&sky, s.side / 7)
				for v in max(0, cy - r) ..= min(s.side - 1, cy + r) { for u in max(0, cx - r) ..= min(s.side - 1, cx + r) { if (u - cx) * (u - cx) + (v - cy) * (v - cy) <= r * r { append(&x.places, i32(spot(t, u, v))) } } }
			}
			for i := len(x.places) - 1; i >= 0; i -= 1 { if !n.exists(t, int(x.places[i])) { unordered_remove(&x.places, i) } }
			for i := len(x.places) - 1; i >= 0; i -= 1 { for q in station { if int(x.places[i]) == q { unordered_remove(&x.places, i); break } } }
			for p in x.places { m.dead[p] += 1; t.lost[p] = all; for r in 0 ..< t.rungs { t.cells[r * total + int(p)] = 0xBAD } }
			append(&wounds, x); opened += 1; changed = true
		}
		healed := false
		for i := len(wounds) - 1; i >= 0; i -= 1 { if wounds[i].till == tick { for p in wounds[i].places { m.dead[p] -= 1 }; delete(wounds[i].places); unordered_remove(&wounds, i); healed = true; changed = true; closed += 1 } }
		if healed {
			for _ in 0 ..< t.rungs * total / 100 { p := below(&dirt, total); if n.exists(t, p) { t.cells[below(&dirt, t.rungs) * total + p] ~= roll(&dirt) } }
			f := n.mend(t, &s.w)
			ok := f.whole
			for c, i in s.keep[:2 * total] { if c != t.cells[i] { ok = false; break } } // the free moments with every write. The rest follows from them, and no check is broken
			whole += int(ok)
			for p in 0 ..< total { if m.dead[p] != 0 && n.exists(t, p) { t.lost[p] = all; for r in 0 ..< t.rungs { t.cells[r * total + p] = 0xBAD } } }
		}
		if changed { // only the gels that were touched have to look round again. Here all are asked whether anything is different, to keep it short
			weather += 1
			for gel := 0; gel < total; gel += small { n.look_round(&m, gel) }
			for q, i in station { n.call_out(&m, q, far[i]) }
		}
		if tick < TICKS {
			for _ in 0 ..< 8 { p, r, v := below(&d, total), below(&d, 2), roll(&d); if m.dead[p] == 0 { touched = max(touched, n.write(t, &s.e, p, r, v)); s.keep[r * total + p] ~= v; writes += 1 } }
			if tick % 3 == 0 { a, b := below(&d, 10), below(&d, 10); if a != b { for &l in post { if !l.open { l.at, l.to, l.from, l.i, l.len, l.weather, l.open = station[a], b, station[a], 0, 0, weather, true; sent += 1; break } } } }
		}
		busy := false
		for &l in post {
			if !l.open { continue }
			busy = true
			if m.dead[l.at] != 0 { torn += 1; l.at = l.from; l.i, l.len = 0, 0; continue } // torn with the skin. Whoever sent it sends it again
			if l.i == l.len || l.weather != weather {
				next: n.Next
				next, l.len = n.plan(&m, far[l.to], l.at, station[l.to], &w, l.path)
				l.i, l.weather = 0, weather
				if next == .ARRIVED { home += 1; l.open = false; continue }
				if next == .NO_WAY { nowhere += 1; flood(t, m.dead, station[l.to], truth, queue); wrong += int(truth[l.at] >= 0); l.open = false; continue }
				if l.len == 0 { wrong += 1; l.open = false; continue }
			}
			l.at = int(l.path[l.i]); l.i += 1; steps += 1
		}
		if tick >= TICKS && !busy && len(wounds) == 0 { break }
	}
	fmt.println("gate,nest,side,seed,writes,touched_most,wounds,closings,whole_and_every_write_there,letters,home,torn_and_sent_again,no_way,wrong,steps")
	fmt.printf("life,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n", name(ks), s.side, seed, writes, touched, opened, closed, whole, sent, home, torn, nowhere, wrong, steps)
}

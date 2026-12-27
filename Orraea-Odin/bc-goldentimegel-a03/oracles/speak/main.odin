// Says aloud how eight short lives go. Where the stations are and who writes to whom follows from a formula, so others can do the same and compare.
package main

import "core:fmt"
import g "../../../bc-goldentimegel-a00/src"
import h "../../src"

mix :: proc(a, b, c: int) -> u32 { v := u32(a) * 2654435761 + u32(b) * 40503 + u32(c) * 7919; v ~= v >> 15; v *= 2246822519; v ~= v >> 13; v *= 3266489917; return v ~ v >> 16 }
tell :: proc(w: ^h.Web) { for a, i in w.at { if a >= 0 { fmt.print("", i); fmt.print(":", a, sep = "") } }; for &t in w.thread { fmt.print(" /"); for x in t.by[:t.n] { fmt.print("", x) } } }
// Small towns come to rest, then somebody is asked whose hand it wants. Everything is said that is needed to judge the answer.
cases :: proc() {
	for k in 0 ..< 300 {
		w := h.Web{size = g.size_of_sheet(6)}
		for i, j := 0, 0; i < 8; j += 1 { q := i32(mix(j, k, 21) & 4095); ok := int(q) < w.size.n; for x in w.at[:i] { ok &&= x != q }; if ok { w.at[i] = q; i += 1 } }
		for &a in w.at[8:] { a = -1 }
		for &t, i in w.thread { if mix(i, k, 22) % 5 > 0 { t.n, t.by[0], t.by[1] = 2, u8(i), u8((i + 1 + int(mix(i, k, 23) % 7)) & 7) } }
		fmt.print("town", k); tell(&w); fmt.println()
		turns := 0
		for h.turn(&w) { turns += 1 }
		fmt.print("rest", k, turns); tell(&w); fmt.println()
		i := k & 7
		rate: [8]int
		for &x, j in rate { if j != i { x = int(mix(j, k, 24) % (400 if mix(j, k, 25) % 3 == 0 else 40 if k % 3 > 0 else 6)) } }
		why, changed := h.decide(&w, i, &rate)
		fmt.print("asked", k, i, why, int(changed)); for x in rate { fmt.print("", x) }; tell(&w); fmt.println()
	}
}
main :: proc() {
	cases()
	N :: 4096
	for life in 0 ..< 8 {
		b := new(g.Body)
		b.dead, b.goo, b.line, b.post, b.used = make([]u8, N), make([]i32, N), make([]u8, N), make([][2]u8, N), make([][4]u8, N)
		b.tube = {make([]g.Tube, N), make([]g.Tube, N)}
		b.hunger = {make([]u8, N), make([]u8, N)}
		b.letters, b.memory, b.reports = make([]g.Armoured, 256), make([]g.Memory, 65536), make([]g.Report, 768)
		for &x in b.scent { x.mark, x.front = make([]g.Mark, N), make([]i32, N) }
		hab := g.GOOD_HABITS; hab.life = 1
		g.wake(b, 6, hab, 4)
		st: [8]int
		for i, j := 0, 0; i < 8; j += 1 { q := int(mix(j, life, 3)) & 4095; ok := q < b.size.n; for x in st[:i] { ok &&= g.apart(b.size, x, q) >= 8 }; if ok { st[i] = q; i += 1 } }
		w := h.Web{size = b.size}
		for &a, i in w.at { a = i32(st[i]) if i < 8 else -1 }
		d := h.Ground{b, {make([]u8, N), make([]u8, N)}, make([]i32, N), make([]i32, N)}
		cell: [8]h.Cell
		nature := h.BORN; if life & 3 == 3 { nature.young = .ALL }
		birth: [2000]int
		home, took := 0, 0
		busy, stale := false, false
		for tick in 0 ..< 3000 {
			if tick == 1500 && life & 1 == 1 { for p in 0 ..< N { x, y := p & 63, p >> 6; if p < b.size.n && (x - 32) * (x - 32) + (y - 30) * (y - 30) <= 60 && b.dead[p] == 0 { b.dead[p] = 1 } }; stale = true }
			if tick & 3 == 0 {
				i := tick >> 2 & 7
				turn := tick >> 5
				to := int(mix(i, life, 5 + turn / 25)) % 7; to = (i + 1 + to) & 7
				if mix(turn, i, life) % 100 < u32(life * 14) { to = (i + 1 + int(mix(turn, i, 9)) % 7) & 7 }
				if life == 6 && turn % 9 != i { to = -1 }
				if to >= 0 { name := tick >> 2 + 1; birth[name] = tick; g.send(b, st[i], st[to], u16(name), u32(name)) }
				young := h.wrote(&cell[i], to, nature)
				if young && nature.young == .ALL { h.let_go(&w, i); busy, stale = true, true }
				rate := h.rates(&cell[i], nature)
				why, changed := h.decide(&w, i, &rate)
				busy |= changed; stale |= changed
				if changed || young { fmt.println("mind", life, tick, i, why, int(young), h.road_length(&w)) }
			}
			if tick & 7 == 7 {
				for k := 0; busy && k < 4; k += 1 { busy = h.turn(&w); stale |= busy }
				if stale && !busy { to := h.hands(&w); h.lay(&d, &w.at, &to); stale = false; said := 0; for x in w.at { said = (said * 257 + int(x) + 1) & 0xFFFFFF }; fmt.println("web", life, tick, said, h.road_length(&w)) }
			}
			g.live(b)
			h.tend(&d)
			for x in b.reports[:b.n_reports] { if x.news == .ARRIVED { home += 1; took += b.now - birth[x.letter.name]; a, c := 0, 0; for q, i in st { if q == int(x.letter.to) { a = i }; if q == int(x.letter.from) { c = i } }; h.came(&cell[a], c) } }
		}
		sum := u32(2166136261)
		for p in 0 ..< N { for v in ([3]int{int(b.goo[p]), int(b.tube[0][p].thick), int(b.tube[1][p].thick)}) { sum = (sum ~ u32(v)) * 16777619 } }
		fmt.println("end", life, home, took, sum, g.matter(b))
	}
}

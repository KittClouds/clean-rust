// Says aloud how four short lives with dreams go. Where the stations are, who writes and who is lied to follow from a formula, so others can do the same and compare.
package main

import "core:fmt"
import g "../../../bc-goldentimegel-a00/src"
import n "../../../bc-goldentimegel-a01/src"
import m "../../src"

mix :: proc(a, b, c: int) -> u32 { v := u32(a) * 2654435761 + u32(b) * 40503 + u32(c) * 7919; v ~= v >> 15; v *= 2246822519; v ~= v >> 13; v *= 3266489917; return v ~ v >> 16 }
main :: proc() {
	for x in 0 ..< 256 { h := m.Home(x); v, sure := m.word(h); a, b := h, h; m.tell(&a, 5); m.tell(&b, v); fmt.println("home", x, v, int(sure), u8(a), u8(b)) }
	for life in 0 ..< 4 {
		fibres: [n.LAYERS][]g.Cell; for i in 0 ..< 2 { fibres[i] = make([]g.Cell, g.RUNGS_MAX * 64) }
		t := n.nest_on({3, 3}, make([]g.Cell, 12 * 4096), make([]u32, 4096), fibres[:2])
		e: n.Echo; for i in 0 ..< 2 { for &x in e.at[i] { x = make([]i32, len(t.book[i].cells)) } }
		n.echoes(&t, &e)
		w := n.Bench{{make([]u8, g.CHECKS_MAX * 64), make([]g.Cell, g.CHECKS_MAX * 64), make([]i32, g.CHECKS_MAX * 64), make([]g.Cell, g.RUNGS_MAX * 64), make([]u32, 64)}, make([]u32, 64), make([]u8, 4096), make([]u8, 4096), make([][n.LAYERS]u64, 4096)}
		b := new(g.Body)
		b.dead, b.goo, b.line, b.post, b.used = make([]u8, 4096), make([]i32, 4096), make([]u8, 4096), make([][2]u8, 4096), make([][4]u8, 4096)
		b.tube = {make([]g.Tube, 4096), make([]g.Tube, 4096)}
		b.hunger = {make([]u8, 4096), make([]u8, 4096)}
		b.letters, b.memory, b.reports = make([]g.Armoured, 256), make([]g.Memory, 65536), make([]g.Report, 768)
		for &x in b.scent { x.mark, x.front = make([]g.Mark, 4096), make([]i32, 4096) }
		g.wake(b, 6, g.GOOD_HABITS, 4)
		d := m.Dreamer{&t, &e, &w, b, make([]i32, 4096)}
		for p in 0 ..< 4096 {
			x, y := n.at_(&t, p); f := y * 64 + x; d.flat[p] = i32(f)
			if !n.exists(&t, p) { b.dead[f] = 1; b.goo[f] = 0; continue }
			t.cells[p], t.cells[4096 + p] = g.Cell(mix(p, life, 1) &~ 3), g.Cell(mix(p, life, 2))
		}
		n.settle(&t)
		m.note(&d)
		st: [6]int
		for i, j := 0, 0; i < 6; j += 1 { q := int(mix(j, life, 3)) & 4095; ok := b.dead[q] == 0; for x in st[:i] { ok &&= x != q }; if ok { st[i] = q; i += 1 } }
		homes: [64]m.Home
		for &x in homes { x = m.home_of(0, 0) }
		passed: [64]i32
		who: [64]bool
		dice := u64(life) + 77
		old, now: m.Cost
		home := 0
		birth: [2000]int
		for tick in 0 ..< 3584 {
			night, phase := tick / 512, tick % 512
			if night > 1 && phase == 0 {
				asleep := m.fall_asleep(&d, homes[:], life & 1 == 1, 10 if life < 2 else 28, &dice, who[:])
				marks := u64(0); for x, i in who { marks |= u64(x) << uint(i) }
				said := 0; for x in homes { said = (said * 257 + int(x)) & 0xFFFFFF }
				fmt.println("sleep", life, night, asleep, u32(marks), u32(marks >> 32), said)
				m.forget(&d, who[:])
			}
			if phase == 384 { now = {} }
			if phase == 511 {
				if night > 1 {
					whole := m.recall(&d)
					good := m.better(now, old)
					if good { m.note(&d); old = now } else { m.put_back(&d) }
					fmt.println("wake", life, night, int(whole), int(good), now.bound, now.ticks, now.least, home, m.bound(b), n.broken(&t))
				} else { m.note(&d); old = now }
			}
			if tick % 5 == 0 { i := tick / 5 % 6; k := (i + 1 + (tick / 5 / 6 & 1) * int(night > 3)) % 6; name := tick / 5 + 1; birth[name] = tick; g.send(b, st[i], st[k], u16(name), u32(name)) }
			g.live(b)
			m.listen(&d, passed[:])
			if tick % m.WINDOW == m.WINDOW - 1 { m.speak(&d, passed[:], homes[:]) }
			for x in b.reports[:b.n_reports] { if x.news == .ARRIVED { home += 1; if phase >= 384 { now.ticks += b.now - birth[x.letter.name]; now.least += g.apart(b.size, int(x.letter.from), int(x.letter.to)) } } }
			if tick % 16 == 0 && phase >= 384 { now.bound += m.bound(b) }
		}
		sum := u32(2166136261)
		for p in 0 ..< 4096 { for v in ([4]int{int(b.goo[p]), int(b.tube[0][p].thick), int(b.tube[1][p].thick), int(t.cells[p] & 0xFFFFFFFF)}) { sum = (sum ~ u32(v)) * 16777619 } }
		fmt.println("end", life, sum, g.matter(b))
	}
}

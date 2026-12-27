// Says aloud what the library does with cells, damage and ways that a formula gives, so that others can do the same and compare.
package main

import "core:fmt"
import g "../../../bc-goldentimegel-a00/src"
import n "../../src"

mix :: proc(a, b, c: int) -> u32 { v := u32(a) * 2654435761 + u32(b) * 40503 + u32(c) * 7919; v ~= v >> 15; v *= 2246822519; v ~= v >> 13; v *= 3266489917; return v ~ v >> 16 }
sum :: proc(t: ^n.Nest) -> (h: u32) { h = 2166136261; for c in t.cells { h = (h ~ u32(c)) * 16777619 }; return }
main :: proc() {
	for ks, which in ([][]uint{{3, 3}, {4, 3}, {3, 3, 3}, {5, 3}}) {
		total, m := n.places_of(ks), 1 << (2 * max(ks[0], ks[1]))
		fibres: [n.LAYERS][]g.Cell
		for k, i in ks { fibres[i] = make([]g.Cell, g.RUNGS_MAX << (2 * k)) }
		t := n.nest_on(ks, make([]g.Cell, n.rungs_of(ks) * total), make([]u32, total), fibres[:len(ks)])
		e: n.Echo
		for i in 0 ..< len(ks) { for &x in e.at[i] { x = make([]i32, len(t.book[i].cells)) } }
		n.echoes(&t, &e)
		w := n.Bench{{make([]u8, g.CHECKS_MAX * m), make([]g.Cell, g.CHECKS_MAX * m), make([]i32, g.CHECKS_MAX * m), make([]g.Cell, g.RUNGS_MAX * m), make([]u32, m)}, make([]u32, m), make([]u8, total), make([]u8, total), make([][n.LAYERS]u64, total)}
		for r in 0 ..< 2 { for p in 0 ..< total { if n.exists(&t, p) { t.cells[r * total + p] = g.Cell(mix(p, r, which)) } } }
		n.settle(&t)
		fmt.println("nest", which, ks[0], ks[1], ks[2] if len(ks) > 2 else 0, t.rungs, sum(&t))
		touched := 0
		for i in 0 ..< 60 { p := int(mix(i, 1, 11)) & (total - 1); if n.exists(&t, p) { touched += n.write(&t, &e, p, i & 1, g.Cell(mix(i, 2, 12))) } }
		fmt.println("written", which, touched, sum(&t))
		keep := make([]g.Cell, len(t.cells)); copy(keep, t.cells)
		doses := [4][3]int{{300, 600, 700}, {400, 500, 650}, {100, 200, 280}, {60, 140, 240}}
		for kind in 0 ..< 4 { for much in doses[kind] { // cells gone, whole small gels gone, cells wrong, gels full of nonsense
			if len(ks) == 3 && kind > 1 { continue }
			copy(t.cells, keep); for &l in t.lost { l = 0 }
			for p in 0 ..< total { if n.exists(&t, p) { for r in 0 ..< t.rungs {
				one := int(mix(p, r, 100 + kind * 10)) % 1000 < much
				gel := int(mix(p >> t.shift[1], 77, 100 + kind)) % 1000 < much
				c := &t.cells[r * total + p]
				switch kind { case 0: if one { t.lost[p] |= 1 << uint(r); c^ = 0 }; case 1: if gel { t.lost[p] |= 1 << uint(r); c^ = 0 }; case 2: if one { c^ ~= g.Cell(mix(p, r, 9) | 1) }; case: if gel { c^ = g.Cell(mix(p, r, 10)) } }
			} } }
			f := n.mend(&t, &w)
			right := true; for c, i in keep { right &&= c == t.cells[i] }
			fmt.println("heal", which, kind, much, int(f.whole), int(right), f.left)
		} }
		small := 1 << (2 * ks[0])
		rooms := n.Rooms{&t, small, make([]u8, total), make([]i32, total), make([]i32, total)}
		far, path := make([]i32, total), make([]i32, small)
		ws := n.Small{make([]i32, small), make([]i32, small)}
		for percent in ([]int{10, 33, 40}) {
			for &x, p in rooms.dead { x = u8(!n.exists(&t, p) || int(mix(p, percent, 21)) % 100 < percent) }
			for gel := 0; gel < total; gel += small { n.look_round(&rooms, gel) }
			for i in 0 ..< 12 {
				goal := int(mix(i, percent, 31)) & (total - 1); for rooms.dead[goal] != 0 { goal = (goal + 1) & (total - 1) }
				heard := n.call_out(&rooms, goal, far)
				for j in 0 ..< 6 {
					at := int(mix(i * 6 + j, percent, 41)) & (total - 1); for rooms.dead[at] != 0 { at = (at + 1) & (total - 1) }
					from, steps := at, 0
					next: n.Next; s: int
					for { next, s = n.plan(&rooms, far, at, goal, &ws, path); if next != .STEP { break }; steps += s; at = int(path[s - 1]) }
					fmt.println("way", which, percent, from, goal, int(next == .ARRIVED), steps, heard)
				}
			}
		}
	}
}

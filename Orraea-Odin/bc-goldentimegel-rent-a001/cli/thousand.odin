// The third part: does a memory that neighbours keep wear out when half of them forget again and again? Camp two's nest of 63 small gels.
package main

import "core:fmt"
import g "../../bc-goldentimegel-a00/src"
import n "../../bc-goldentimegel-a01/src"
import m "../../bc-goldentimegel-a02/src"

GENERATIONS :: 1000
// Every day `harm` cells are spoilt by chance, and nobody is told which. At night `asleep` small gels forget everything, and the others tell them how it was.
// Camp two's lot draws only those whom the others can wake. check_up: before they fall asleep, everybody heals.
thousand :: proc(life: int, seed: u64) {
	ks := []uint{3, 3}
	total, m0 := n.places_of(ks), 1 << 6
	fibres: [n.LAYERS][]g.Cell; for i in 0 ..< 2 { fibres[i] = make([]g.Cell, g.RUNGS_MAX * m0) }
	t := n.nest_on(ks, make([]g.Cell, n.rungs_of(ks) * total), make([]u32, total), fibres[:2])
	w := n.Bench{{make([]u8, g.CHECKS_MAX * m0), make([]g.Cell, g.CHECKS_MAX * m0), make([]i32, g.CHECKS_MAX * m0), make([]g.Cell, g.RUNGS_MAX * m0), make([]u32, m0)}, make([]u32, m0), make([]u8, total), make([]u8, total), make([][n.LAYERS]u64, total)}
	d := m.Dreamer{t = &t, w = &w}
	homes: [64]m.Home
	first := make([]g.Cell, len(t.cells))
	for check_up in ([2]bool{false, true}) { for asleep in ([3]int{8, 16, 31}) { for harm in ([4]int{0, 1, 16, 256}) {
		dice := Dice{seed + u64(asleep) * 131 + u64(harm) * 100_003}
		for p in 0 ..< total { for r in 0 ..< t.rungs { t.cells[r * total + p] = 0 }; if n.exists(&t, p) { t.cells[p], t.cells[total + p] = roll(&dice), roll(&dice) } }
		for &x in t.lost { x = 0 }
		n.settle(&t); copy(first, t.cells)
		nights, wrong, lied := 0, 0, 0
		for nights < GENERATIONS {
			nights += 1
			for _ in 0 ..< harm { for { p := below(&dice, total); if n.exists(&t, p) { t.cells[below(&dice, t.rungs) * total + p] = roll(&dice); break } } }
			who: [64]bool
			if check_up { n.mend(&t, &w) }
			m.fall_asleep(&d, homes[:], false, asleep, &dice.s, who[:])
			for p in 0 ..< total { if who[p >> t.shift[1]] && n.exists(&t, p) { t.lost[p] = 1 << uint(t.rungs) - 1; for r in 0 ..< t.rungs { t.cells[r * total + p] = 0 } } }
			whole := n.mend(&t, &w).whole
			wrong = 0; for x, i in t.cells { if n.exists(&t, i & (total - 1)) { wrong += int(x != first[i]) } }
			lied += int(whole && wrong > 0)
			if wrong > 0 || !whole { break }
		}
		fmt.printf("%d,%s,%d,%d,%d,%d,%d\n", life, "yes" if check_up else "no", asleep, harm, nights, wrong, lied)
	} } }
	free_all(context.allocator)
}

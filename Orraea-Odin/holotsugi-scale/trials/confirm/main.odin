// Confirms the two key smallest stuck losses with the search cell by cell, which shares nothing with the search row by row
// except the law. Usage: confirm (runs 8x8 below 24, then 16x8 below 36 and at 36)
package confirm

import "core:fmt"
import "core:time"
import sc "../../src"

main :: proc() {
	for c in ([?][3]int{{8, 8, 23}, {16, 8, 35}, {16, 8, 36}}) {
		t0 := time.now()
		g := sc.make_grid(c[0], c[1])
		L := sc.t_laws(&g)
		r, looked, cells := sc.smallest_stuck(&g, &L, c[2], 1 << 40)
		fmt.printfln("%dx%d up to %d: %s, %d looks, %d cells, %.0f s", c[0], c[1], c[2], r == 0 ? "none" : r == 1 ? "found" : "budget", looked, len(cells), time.duration_seconds(time.since(t0)))
		delete(cells)
		sc.free_laws(&L)
		sc.free_grid(&g)
	}
}

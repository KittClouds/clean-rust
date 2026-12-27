// After the judging: mark J4 failed at side 128. Which of the two free moments is it that cannot be told in the middle of a wound half as wide as the sheet?
package which_moment

import "core:fmt"
import g "../../src"

main :: proc() {
	fmt.println("side,kind,moment,cells,told_by_up_to_1024,more_or_never,wrong,questions_mean,questions_most")
	for kind in g.Kind { for k in uint(5) ..= 8 {
		z := g.size_of_sheet(k)
		b := g.book_on(k, kind, make([]g.Cell, g.RUNGS_MAX * z.n))
		x := u64(k) + 12345
		for &c in b.cells[:2 * z.n] { x ~= x << 13; x ~= x >> 7; x ~= x << 17; c = x }
		g.settle(&b)
		keep := make([]g.Cell, len(b.cells)); copy(keep, b.cells)
		lost, fare, via := make([]u32, z.n), make([]i32, len(keep)), make([]i32, len(keep))
		for p in 0 ..< z.n { if p & (z.side - 1) < z.side / 2 && p >> k < z.side / 2 { lost[p] = 1 << uint(b.rungs) - 1; for r in 0 ..< b.rungs { b.cells[r * z.n + p] = 0xBAD } } }
		g.fares(&b, lost, fare, via)
		ask: [1024]i32
		for r in 0 ..< 2 {
			cells, told, wrong, sum, most := 0, 0, 0, 0, 0
			for p in 0 ..< z.n {
				if lost[p] == 0 || k > 6 && p & 7 != 3 { continue } // an eighth of the large ones
				cells += 1
				m, ok := g.questions(&b, fare, via, r, p, ask[:])
				if !ok { continue }
				told += 1; sum += m; most = max(most, m)
				v := g.Cell(0)
				for y in ask[:m] { v ~= b.cells[y] }
				wrong += int(v != keep[r * z.n + p])
			}
			fmt.printf("%d,%v,%s,%d,%d,%d,%d,%.1f,%d\n", z.side, kind, "now" if r == 0 else "one_tick_ago", cells, told, cells - told, wrong, f64(sum) / f64(max(told, 1)), most)
		}
	} }
}

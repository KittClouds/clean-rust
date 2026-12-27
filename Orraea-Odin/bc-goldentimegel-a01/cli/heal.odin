package main

import "core:fmt"
import "core:time"
import g "../../bc-goldentimegel-a00/src"
import n "../src"

side_of :: proc(ks: []uint) -> int { s := 1; for k in ks { s <<= k }; return s }
name :: proc(ks: []uint) -> string { return "32 in 8" if len(ks) == 2 && ks[1] == 3 else "32 in 16" if len(ks) == 2 && ks[1] == 4 else "32 in 32" if len(ks) == 2 else "8 in 8 in 8" }

// N1 and N2, and the flat gel beside it
price :: proc(ks: []uint, seed: u64) {
	d := Dice{seed}
	s := shelf(ks, &d)
	t := &s.t
	most, sum, m := 0, 0, 0
	a := time.tick_now()
	for m < 200 { p := below(&d, t.total); if !n.exists(t, p) { continue }; m += 1; x := n.write(t, &s.e, p, below(&d, 2), roll(&d) | 1); most = max(most, x); sum += x }
	took := time.tick_since(a)
	now := make([]g.Cell, len(t.cells)); copy(now, t.cells)
	b := n.broken(t)
	a = time.tick_now()
	n.settle(t)
	settled := time.tick_since(a)
	differ := 0
	for c, i in t.cells { differ += int(c != now[i]) }
	k := uint(0); for x in ks { k += x }
	delete(now); delete(s.keep)
	z := g.size_of_sheet(k)
	flat := g.book_on(k, .FULL, make([]g.Cell, g.RUNGS_MAX * z.n))
	echo: [2]int
	for from in 0 ..< 2 { for &c in flat.cells { c = 0 }; flat.cells[from * z.n] = 1; g.settle(&flat); for c in flat.cells { echo[from] += int(c != 0) } }
	fmt.println("gate,nest,side,cells_for_a_place,flat_cells_for_a_place,broken_after_writes,differ_from_settling,touched_most,touched_mean,flat_touched_now,flat_touched_before,microseconds_per_write,settle_ms")
	fmt.printf("price,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%.1f,%.1f\n", name(ks), side_of(ks), t.rungs, flat.rungs, b, differ, most, sum / m, echo[0], echo[1], time.duration_microseconds(took) / f64(m), time.duration_milliseconds(settled))
}
Dose :: struct {how: Hurt, much: int, judged: bool}
heal :: proc(ks: []uint, seed: u64, part: int) {
	doses := []Dose{{.HOLE, 48, true}, {.CELLS_GONE, 600, true}, {.CELLS_WRONG, 240, true}, {.GELS_GONE, 500, true}, {.GEL_BLOCK, 48, true}, {.GELS_LIE, 143, true}, {.COMB, 48, false},
		{.HOLE, 52, false}, {.CELLS_GONE, 640, false}, {.CELLS_GONE, 680, false}, {.CELLS_WRONG, 300, false}, {.CELLS_WRONG, 340, false}, {.BITS_WRONG, 50, false}, {.BITS_WRONG, 100, false}, {.SAME_WRONG, 5, false}, {.SAME_WRONG, 10, false}, {.GONE_AND_WRONG, 300, false}, {.GELS_GONE, 600, false}, {.GELS_LIE, 250, false}, {.COMB, 52, false}}
	side := side_of(ks)
	tries := 5 if side == 256 else 2 if side == 512 else 1
	d := Dice{seed * 1000 + u64(ks[0] * 10 + ks[1])}
	s := shelf(ks, &d)
	fmt.println("gate,nest,side,damage,much,judged,tries,whole_and_right,said_whole_but_wrong,small_gels_that_healed_alone,fibres_helped,rounds,slowest_ms")
	for dose, i in doses {
		if i % 4 != part || side > 256 && !dose.judged { continue }
		d = Dice{seed * 1000 + u64(ks[0] * 10 + ks[1]) + u64(i) * 7001}
		whole, lied, alone, helped, rounds := 0, 0, 0, 0, 0
		slow: time.Duration
		for _ in 0 ..< tries {
			fresh(s)
			hurt(s, &d, dose.how, dose.much)
			a := time.tick_now()
			f := n.mend(&s.t, &s.w)
			slow = max(slow, time.tick_since(a))
			right := same(s)
			whole += int(f.whole && right); lied += int(f.whole && !right)
			alone += f.alone; helped += f.helped; rounds = max(rounds, f.rounds)
		}
		fmt.printf("heal,%s,%d,%v,%d,%v,%d,%d,%d,%d,%d,%d,%.0f\n", name(ks), side, dose.how, dose.much, dose.judged, tries, whole, lied, alone / tries, helped / tries, rounds, time.duration_milliseconds(slow))
	}
}
// The flat gel of side 256 in the same trouble
flat :: proc(seed: u64, part: int) {
	doses := []Dose{{.HOLE, 48, true}, {.HOLE, 52, false}, {.CELLS_GONE, 600, true}, {.CELLS_GONE, 640, false}, {.CELLS_GONE, 680, false}, {.CELLS_WRONG, 240, true}, {.CELLS_WRONG, 300, false}, {.CELLS_WRONG, 340, false}, {.BITS_WRONG, 50, false}, {.BITS_WRONG, 100, false}, {.SAME_WRONG, 5, false}, {.SAME_WRONG, 10, false}, {.GONE_AND_WRONG, 300, false}, {.GELS_GONE, 500, false}, {.GELS_GONE, 600, false}, {.GELS_LIE, 143, false}, {.GELS_LIE, 250, false}, {.COMB, 48, false}, {.COMB, 52, false}}
	fmt.println("gate,side,damage,much,tries,whole_and_right,said_whole_but_wrong,slowest_ms")
	d := Dice{seed}
	k := uint(8)
	z := g.size_of_sheet(k)
	b := g.book_on(k, .FULL, make([]g.Cell, g.RUNGS_MAX * z.n))
	for &c in b.cells[:2 * z.n] { c = roll(&d) }
	g.settle(&b)
	keep, lost := make([]g.Cell, len(b.cells)), make([]u32, z.n)
	copy(keep, b.cells)
	w := g.Bench{make([]u8, b.checks * z.n), make([]g.Cell, b.checks * z.n), make([]i32, b.checks * z.n), make([]g.Cell, b.rungs * z.n), make([]u32, z.n)}
	for dose, i in doses {
		if i % 4 != part { continue }
		d = Dice{seed * 1000 + 777 + u64(i) * 7001}
		whole, lied := 0, 0
		slow: time.Duration
		for _ in 0 ..< 5 {
			copy(b.cells, keep); for &l in lost { l = 0 }
			x0, y0, all, much := below(&d, 256), below(&d, 256), u32(1) << uint(b.rungs) - 1, dose.much
			fate: [64]bool; for &f in fate { f = below(&d, 1000) < much }
			for p in 0 ..< z.n {
				x, y := p & 255, p >> 8
				#partial switch dose.how {
				case .HOLE: if (x - x0) & 255 < much * 4 && (y - y0) & 255 < much * 4 { lost[p] = all }
				case .COMB: if (x - x0) & 31 < much / 2 && (y - y0) & 31 < much / 2 { lost[p] = all }
				case .GELS_GONE: if fate[(y >> 5) * 8 + x >> 5] { lost[p] = all }
				case .GELS_LIE: if fate[(y >> 5) * 8 + x >> 5] { for r in 0 ..< b.rungs { b.cells[r * z.n + p] = roll(&d) } }
				case: for r in 0 ..< b.rungs { if below(&d, 1000) < much { c := &b.cells[r * z.n + p]; #partial switch dose.how { case .CELLS_GONE: lost[p] |= 1 << uint(r); case .CELLS_WRONG: c^ ~= roll(&d) | 1; case .BITS_WRONG: c^ ~= 1 << (roll(&d) & 63); case .SAME_WRONG: c^ ~= 0xFF; case .GONE_AND_WRONG: if below(&d, 2) == 0 { lost[p] |= 1 << uint(r) } else { c^ ~= roll(&d) | 1 } } } }
				}
			}
			a := time.tick_now()
			f := g.mend(&b, lost, &w)
			slow = max(slow, time.tick_since(a))
			right := true; for c, j in keep { if c != b.cells[j] { right = false; break } }
			whole += int(f.whole && right); lied += int(f.whole && !right)
		}
		fmt.printf("flat,256,%v,%d,5,%d,%d,%.0f\n", dose.how, dose.much, whole, lied, time.duration_milliseconds(slow))
	}
}

// Says out loud what the library does, so that others (Python and the page) can compare. Its dice are a plain 32-bit row of numbers.
package speak

import "core:fmt"
import g "../../src"

seed: u32
roll :: proc() -> u32 { seed = seed * 1664525 + 1013904223; return seed }
below :: proc(n: int) -> int { return int(roll() >> 8) % n }
hash :: proc(h: ^u32, v: int) { h^ = (h^ ~ u32(v)) * 16777619 }

main :: proc() {
	// The book: 32-bit cells, a hole or wrong cells
	much := [4]int{0, 15, 1, 40}
	for kind in g.Kind { for k in uint(5) ..= 6 {
		n := g.size_of_sheet(k).n
		b := g.book_on(k, kind, make([]g.Cell, g.RUNGS_MAX * n))
		w := g.Bench{make([]u8, b.checks * n), make([]g.Cell, b.checks * n), make([]i32, b.checks * n), make([]g.Cell, b.rungs * n), make([]u32, n)}
		lost, fare, via := make([]u32, n), make([]i32, b.rungs * n), make([]i32, b.rungs * n)
		seed = u32(k)
		for &c in b.cells[:2 * n] { c = u64(roll()) }
		g.settle(&b)
		keep := make([]g.Cell, b.rungs * n)
		copy(keep, b.cells)
		sum :: proc(cells: []g.Cell) -> u32 { h := u32(1); for c in cells { hash(&h, int(c)) }; return h }
		fmt.printf("settle %d %d %d\n", k, int(kind), sum(b.cells))
		for run in 0 ..< 4 {
			copy(b.cells, keep)
			corner := below(n)
			side := 1 << (k - 1)
			for p in 0 ..< n {
				lost[p] = 0
				if run & 1 == 0 && (p - corner) & (b.size.side - 1) < side && (p >> k - corner >> k) & (b.size.side - 1) < side { lost[p] = 1 << uint(b.rungs) - 1 }
				if run > 0 { for r in 0 ..< b.rungs { if below(100) < much[run] { b.cells[r * n + p] ~= u64(roll()) } } }
			}
			if run == 0 { g.fares(&b, lost, fare, via); ask: [1024]i32; h := u32(1); for p in 0 ..< n { m, ok := g.questions(&b, fare, via, 0, p, ask[:]); hash(&h, m if ok else -1); hash(&h, int(fare[p])) }; fmt.printf("ask %d %d %d\n", k, int(kind), h) }
			f := g.mend(&b, lost, &w)
			if f.cure <= .STRICT { fmt.printf("mend %d %d %d %d %d %d\n", k, int(kind), run, int(f.whole), f.doubted, sum(b.cells)) } else { fmt.printf("mend %d %d %d other\n", k, int(kind), run) }
		}
	} }
	// Ways on sheets with a third of the places lost
	z := g.size_of_sheet(5)
	for run in 0 ..< 300 {
		seed = u32(run)
		dead := make([]u8, z.n + 1)
		for &x in dead { x = u8(below(100) < 25 + run % 14) }
		from, to := below(z.n), below(z.n)
		dead[from], dead[to], dead[z.n] = 0, 0, 1
		for left in 0 ..< 2 {
			w := g.Walker{at = i32(from), to = i32(to)}
			h := u32(1)
			steps := 0
			next: g.Next
			for { way: int; next, way = g.think(z, dead, &w); if next == .WALL { next, way = g.take_hand(z, dead, &w, left == 1) }; if next != .STEP { break }; g.go(z, &w, way); hash(&h, way); steps += 1 }
			fmt.printf("walk %d %d %d %d %d %d\n", run, left, int(next == .ARRIVED), steps, h, int(w.turns) if next == .NO_WAY else 0)
		}
	}
	// The shadow of a sheet
	for k in uint(5) ..= 6 {
		z = g.size_of_sheet(k)
		seed = u32(k)
		now, before := make([]g.Cell, z.n), make([]g.Cell, z.n)
		for &c in now { c = u64(roll()) }
		for &c in before { c = u64(roll()) }
		s := g.shadow_of(z, now, before)
		for tick in 0 ..< 3 {
			fmt.printf("shadow %d %d", k, tick)
			for &e in s { for &x in e { for v in x[:2 * k] { fmt.printf(" %d", v) } } }
			fmt.println()
			g.shadow_tick(k, &s)
		}
	}
	// The living body
	for run in 0 ..< 4 {
		k := uint(5) if run < 3 else 6
		n := 1 << (2 * k)
		b := new(g.Body)
		b.dead, b.goo, b.line, b.post, b.used = make([]u8, n), make([]i32, n), make([]u8, n), make([][2]u8, n), make([][4]u8, n)
		b.tube, b.hunger = {make([]g.Tube, n), make([]g.Tube, n)}, {make([]u8, n), make([]u8, n)}
		for &x in b.scent { x.mark, x.front = make([]g.Mark, n), make([]i32, n) }
		b.letters, b.memory, b.reports = make([]g.Armoured, 200), make([]g.Memory, 65536), make([]g.Report, 600)
		h := g.GOOD_HABITS
		if run == 1 { h.tubes = false }
		g.wake(b, k, h, 2 if run == 2 else 5)
		seed = u32(100 + run)
		goal: [6]int
		for &x in goal { x = below(n - 1) }
		Wound :: struct {at, r, till: int}
		open: [dynamic]Wound
		news := [g.News]int{}
		for t in 0 ..< 2000 {
			if t % 40 == 10 { w := Wound{below(n - 1), below(6), t + 90}; g.tear(b, w.at, w.r, 1); append(&open, w) }
			for len(open) > 0 && open[0].till == t { g.close(b, open[0].at, open[0].r, 1); ordered_remove(&open, 0) }
			if t % 3 == 0 { g.send(b, below(n - 1), goal[below(6)], u16(t + 1), u32(t)) }
			g.live(b)
			for r in b.reports[:b.n_reports] { news[r.news] += 1; news[.AGAIN] += int(r.shut_in) } // twins sleep here, so that counter is free
			if t % 100 != 99 { continue }
			c := u32(1)
			for p in 0 ..< n { hash(&c, int(b.goo[p])); for q in b.tube { hash(&c, int(q[p].thick)); hash(&c, int(q[p].life)) }; hash(&c, int(b.hunger[0][p])) }
			for &a in b.letters { if a == {} { continue }; w, _, _ := g.take_off(&a); l := g.unpack(w); for v in ([13]int{int(l.at), int(l.to), int(l.mode), int(l.head), int(l.best), int(l.met), int(l.first), int(l.name), int(l.rest), int(l.steps), int(l.trail), int(l.heard), int(l.weather)}) { hash(&c, v) } }
			fmt.printf("body %d %d %d %d %d %d %d\n", run, t, c, news[.ARRIVED], news[.NO_WAY], news[.FELL_IN], news[.AGAIN])
		}
	}
}

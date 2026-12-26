package kintsugi_test

import cold "../cold"
import ks "../src"
import "core:testing"

numbered :: proc(w, h: int) -> (p: ks.Picture) {
	p = {w = w, h = h, states = w * h}
	for y in 0 ..< h { for x in 0 ..< w { p.cells[ks.at(x, y)] = u8(y * w + x + 1) } }
	return
}

@(test)
certain_only_when_there_is_one_answer :: proc(t: ^testing.T) {
	a := new(ks.Atlas)
	defer free(a)
	p := ks.Picture{w = 3, h = 1, states = 2} // 1 2 1
	p.cells[ks.at(0, 0)], p.cells[ks.at(1, 0)], p.cells[ks.at(2, 0)] = 1, 2, 1
	ks.map_out(a, &p)
	testing.expect_value(t, ks.certain(a, {6 = 1}, 2), 0) // east of a 1: the 2 or nothing
	testing.expect_value(t, ks.certain(a, {6 = 2}, 2), 1)
	testing.expect_value(t, ks.certain(a, {2 = 1, 6 = 1}, 2), 2)
	testing.expect_value(t, ks.certain(a, {2 = 2, 6 = 2}, 2), 0) // nowhere
	testing.expect_value(t, ks.certain(a, {}, 2), 0)
	testing.expect_value(t, ks.certain(a, {0 = 2}, 2), 0) // only outside
	testing.expect(t, ks.possible(a, 1, {2 = 2}) && !ks.possible(a, 1, {2 = 1}) && ks.possible(a, 2, {}))
}

@(test)
fit_counts_and_breaks_ties :: proc(t: ^testing.T) {
	a := new(ks.Atlas)
	defer free(a)
	p := numbered(3, 3)
	ks.map_out(a, &p)
	truth := [8]u8{2, 3, 6, 9, 8, 7, 4, 1}
	for self in u8(0) ..= 9 { testing.expect_value(t, ks.fit(a, 9, self, truth), 5) }
	for d in 0 ..< 8 { // one liar does not matter
		around := truth
		for lie in u8(1) ..= 9 { around[d] = lie; testing.expect_value(t, ks.fit(a, 9, 1, around), 5) }
	}
	testing.expect_value(t, ks.fit(a, 9, 7, {}), 7) // alone
	testing.expect_value(t, ks.fit(a, 9, 5, {0 = 2, 4 = 2}), 5) // one for 5, one for nothing at all: keeps its own
	testing.expect_value(t, ks.fit(a, 9, 0, {0 = 2, 4 = 9}), 0) // one for 5, one for 6
	testing.expect_value(t, ks.fit(a, 9, 4, {0 = 2, 4 = 9}), 0)
}

@(test)
fit_is_fill_when_cells_are_only_missing :: proc(t: ^testing.T) {
	d := new(ks.Design)
	defer free(d)
	rng := u64(1)
	for f in ks.FOUND {
		ks.load(d, f)
		for _ in 0 ..< 3000 {
			i := int(d.places[ks.rand(&rng, d.count)])
			around: [8]u8
			hidden := ks.rand(&rng, 256)
			for step, dir in ks.AROUND { if hidden >> uint(dir) & 1 == 0 { around[dir] = d.picture.cells[i + step] } }
			self := d.picture.cells[i] if ks.rand(&rng, 2) == 0 else 0
			testing.expect_value(t, ks.next(&d.atlas, d.picture.states, .FIT, self, around), ks.next(&d.atlas, d.picture.states, .FILL, self, around))
			testing.expect_value(t, ks.next(&d.atlas, d.picture.states, .DOUBT, self, around), ks.next(&d.atlas, d.picture.states, .FILL, self, around))
		}
	}
}

@(test)
heal_is_all_cells_at_once :: proc(t: ^testing.T) { // against a plain loop over the whole plane
	d := new(ks.Design)
	defer free(d)
	ks.load(d, ks.FOUND[1])
	rng := u64(2)
	for rule in ks.Rule {
		for _ in 0 ..< 40 {
			w: ks.World
			ks.lay_out(&d.picture, &w)
			for _ in 0 ..< 1 + ks.rand(&rng, 12) { w[ks.spot(ks.rand(&rng, 10) - 1, ks.rand(&rng, 9) - 1)] = u8(ks.rand(&rng, d.picture.states + 1)) }
			slow, fast := w, w
			steps := 1 + ks.rand(&rng, 6)
			for _ in 0 ..< steps {
				was := slow
				for y in 1 ..< ks.SPAN - 1 {
					for x in 1 ..< ks.SPAN - 1 {
						i := y * ks.SPAN + x
						around: [8]u8
						for n, dir in ks.NEAR { around[dir] = was[i + n] }
						slow[i] = ks.next(&d.atlas, d.picture.states, rule, was[i], around)
					}
				}
			}
			end, took := ks.heal(&d.atlas, &d.picture, &fast, rule, steps)
			testing.expect(t, slow == fast && took <= steps)
			whole: ks.World
			ks.lay_out(&d.picture, &whole)
			testing.expect(t, (end == .WHOLE) == (fast == whole && end != .RESTLESS))
		}
	}
}

@(test)
found_designs_show_their_pictures :: proc(t: ^testing.T) {
	d, e := new(ks.Design), new(ks.Design)
	defer { free(d); free(e) }
	shapes := [4][]string{ks.CUP, ks.CUP_FRAMED, ks.CUP_FRAMED, ks.BOWL_FRAMED}
	for f, i in ks.FOUND {
		ks.load(d, f)
		testing.expect(t, ks.draw(e, shapes[i], f.states, 0))
		testing.expect(t, d.kind == e.kind && d.count == e.count && d.places == e.places && d.first == e.first && d.frame == e.frame && d.picture.states == e.picture.states)
		if i < 3 { testing.expect(t, ks.keeps(d, f.hole, f.wrong)) }
	}
	testing.expect(t, !ks.draw(e, ks.CUP, {3, 0, 0}, 0) && !ks.draw(e, {"##", "#"}, {1, 0, 0}, 0) && !ks.draw(e, {".."}, {1, 0, 0}, 0) && !ks.draw(e, {"#"}, {200, 50, 6}, 0))
}

@(test)
debt_is_what_the_cells_leave :: proc(t: ^testing.T) { // the quick look of the hunt against the cells
	d := new(ks.Design)
	defer free(d)
	ks.draw(d, ks.CUP, {2, 2, 0}, 5)
	for _ in 0 ..< 60 {
		for i in d.places[:d.count] { d.picture.cells[i] = u8(d.first[d.kind[i]] + ks.rand(&d.rng, 2)) }
		d.seed = int(d.places[ks.rand(&d.rng, d.count)])
		want := 0
		p := &d.picture
		ks.map_out(&d.atlas, p)
		left :: proc(d: ^ks.Design, w: ^ks.World) -> (n: int) {
			ks.heal(&d.atlas, &d.picture, w, .FILL, 100)
			for y in 0 ..< d.picture.h { for x in 0 ..< d.picture.w { n += int(d.picture.cells[ks.at(x, y)] != w[ks.spot(x, y)]) } }
			return
		}
		w: ks.World
		w[ks.spot(d.seed % ks.WIDE - 1, d.seed / ks.WIDE - 1)] = p.cells[d.seed]
		want += left(d, &w)
		for y in 0 ..= p.h - 2 {
			for x in 0 ..= p.w - 2 {
				ks.lay_out(p, &w)
				ks.smear(&w, x, y, 2, p.states, 0)
				want += left(d, &w)
				w = {}
				if !ks.shown(d, x, y, 2) { continue }
				for yy in y ..< y + 2 { for xx in x ..< x + 2 { w[ks.spot(xx, yy)] = p.cells[ks.at(xx, yy)] } }
				want += left(d, &w)
			}
		}
		testing.expect_value(t, ks.debt(d, {hole = 2, block = 2, seed = true}, max(int)), want)
		if want > 0 { testing.expect(t, ks.debt(d, {hole = 2, block = 2, seed = true}, 0) > 0) }
	}
}

@(test)
hunt_repeats_itself :: proc(t: ^testing.T) {
	d, e := new(ks.Design), new(ks.Design)
	defer { free(d); free(e) }
	for x in ([2]^ks.Design{d, e}) {
		ks.draw(x, ks.CUP_FRAMED, {3, 1, 1}, 1)
		found, used := ks.hunt(x, {hole = 3, seed = true}, 1, 5000)
		testing.expect(t, found && used == 696)
	}
	testing.expect(t, d.picture == e.picture && d.seed == e.seed && ks.keeps(d, 3, 1))
	ks.load(e, ks.FOUND[1])
	testing.expect(t, d.picture == e.picture && d.seed == e.seed)
}

@(test)
arrows_go_round :: proc(t: ^testing.T) {
	p := numbered(3, 3)
	turns: [ks.SIDE * ks.SIDE]u8
	_, square := ks.tour(&p, 2, &turns)
	testing.expect(t, !square) // nine cells of a chess board have no round trip without diagonals
	n, round := ks.tour(&p, 1, &turns)
	testing.expect(t, round && n == 9)
	r: ks.Arrows
	i := ks.at(0, 0)
	seen := 0
	for d in turns[:n] { testing.expect(t, ks.point(&r, &p, i, int(d))); i += ks.AROUND[d]; seen |= 1 << p.cells[i] }
	testing.expect(t, i == ks.at(0, 0) && seen == 0x3FE && r.count == 9)
	r = {}
	testing.expect(t, ks.point(&r, &p, ks.at(0, 0), 2) && ks.point(&r, &p, ks.at(2, 1), 0) && !ks.point(&r, &p, ks.at(0, 0), 0))
	v, clash := ks.follow(&r, {6 = 1})
	testing.expect(t, v == 2 && !clash)
	_, clash = ks.follow(&r, {6 = 1, 4 = 6})
	testing.expect(t, clash)
}

@(test)
only_kept_promises_are_sealed :: proc(t: ^testing.T) {
	d := new(ks.Design)
	defer free(d)
	ks.load(d, ks.FOUND[1])
	good := ks.write_down(d, 3, 1)
	plain := good
	chain := cold.start()
	testing.expect(t, ks.seal(&good, &chain, d) && good.receipt.epoch == 1)
	image := make([]u8, cold.snapshot_bytes(1))
	defer delete(image)
	testing.expect(t, cold.encode(chain, {good}, image))
	back, fault := cold.decode(image, d)
	testing.expect(t, fault == .NONE && back == chain)
	was := chain
	for i in 0 ..< 9 {
		bad := plain
		switch i {
		case 0:
			bad.receipt.hole = 6
		case 1:
			bad.receipt.wrong = 2
		case 2:
			bad.cells[9], bad.cells[11] = bad.cells[11], bad.cells[9]
		case 3:
			bad.unused[15] = 1
		case 4:
			bad.receipt.spare[2] = 1
		case 5:
			bad.receipt.x, bad.receipt.y = 0, 6 // empty there
		case 6:
			bad.cells[56] = 1
		case 7:
			bad.receipt.states[2] = 0
		case 8:
			bad.receipt.wrong = 3
		}
		testing.expect(t, !ks.seal(&bad, &chain, d) && chain == was)
	}
	// A seed that does not grow is refused even if everything else holds.
	ks.load(d, ks.FOUND[1])
	barren := 0
	for q in d.places[:d.count] {
		p := int(q)
		w: ks.World
		w[ks.spot(p % ks.WIDE - 1, p / ks.WIDE - 1)] = d.picture.cells[p]
		end, _ := ks.heal(&d.atlas, &d.picture, &w, .FIT, 200)
		d.seed = p
		testing.expect(t, ks.keeps(d, 3, 1) == (end == .WHOLE))
		barren += int(end != .WHOLE)
	}
	testing.expect(t, barren >= d.count - d.picture.states) // two cells in the same state cannot both be seeds
	// A broken promise under a good chain and a good digest is still noticed.
	bad := plain
	bad.receipt.hole = 6
	forged := ks.add_to(&bad, cold.start())
	bad.receipt.epoch, bad.receipt.root = forged.epoch, forged.root
	testing.expect(t, cold.encode(forged, {bad}, image))
	_, fault = cold.decode(image, d)
	testing.expect_value(t, fault, cold.Fault.PROMISE)
}

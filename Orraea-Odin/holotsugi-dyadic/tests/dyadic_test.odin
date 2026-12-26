package dyadic_test

import "core:testing"
import dy "../src"

// Every basis sheet keeps every doubling law, on the family and off it; a sheet with one cell turned does not.
@(test)
doubling_laws_hold :: proc(t: ^testing.T) {
	for sz in ([][2]int{{8, 4}, {8, 8}, {16, 8}, {32, 16}, {12, 10}, {7, 7}, {20, 12}, {6, 6}}) {
		g := dy.make_grid(sz[0], sz[1])
		defer dy.free_grid(&g)
		sh := dy.doubling_shapes(sz[0], sz[1])
		defer delete(sh)
		L := dy.laws_of(sz[0], sz[1], sh[:])
		defer dy.free_laws(&L)
		for &b in g.basis {
			testing.expectf(t, dy.broken_count(&L, &b) == 0, "%v: a basis sheet breaks a law", sz)
			s := b
			dy.flip(&s, 0)
			testing.expectf(t, dy.broken_count(&L, &s) == L.most, "%v: one turned cell breaks every law it is in", sz)
		}
	}
}

@(test)
strides_of_the_family :: proc(t: ^testing.T) {
	sh := dy.doubling_shapes(16, 8)
	defer delete(sh)
	testing.expect(t, len(sh) == 3 && sh[0] == {1, 1} && sh[1] == {2, 2} && sh[2] == {4, 4})
	big := dy.doubling_shapes(128, 64)
	defer delete(big)
	testing.expect(t, len(big) == 6 && big[5] == {32, 32})
	L := dy.laws_of(128, 64, big[:])
	defer dy.free_laws(&L)
	testing.expect(t, L.most == 24 && len(L.law) == 6 * 128 * 64 && dy.reach(128, 64, L.law) == 64)
}

// The row search and the cell search find the same smallest stuck loss, for both lists of laws.
@(test)
two_searches_agree :: proc(t: ^testing.T) {
	for sz in ([][2]int{{8, 4}, {8, 8}, {7, 7}, {6, 6}, {10, 6}, {5, 6}, {4, 8}}) {
		w, h := sz[0], sz[1]
		for which in 0 ..< 2 {
			sh := dy.t_shape() if which == 0 else dy.doubling_shapes(w, h)
			defer delete(sh)
			L := dy.laws_of(w, h, sh[:])
			defer dy.free_laws(&L)
			rows, _, decided, _ := dy.smallest_by_rows(w, h, sh[:], w * h, 1 << 40)
			cells := w * h + 1
			for {
				r, _, found := dy.smallest_stuck(w * h, &L, cells - 1, 1 << 40)
				if r != 1 { delete(found); break }
				cells = len(found)
				delete(found)
			}
			testing.expectf(t, decided && rows == cells, "%v laws %d: rows %d, cells %d", sz, which, rows, cells)
		}
	}
}

@(test)
known_stuck_sizes :: proc(t: ^testing.T) {
	ts := dy.t_shape()
	defer delete(ts)
	s, _, ok, _ := dy.smallest_by_rows(16, 8, ts[:], 39, 1 << 40)
	testing.expect(t, ok && s == 36) // holotsugi-scale's figure
	sh := dy.doubling_shapes(16, 8)
	defer delete(sh)
	s, _, ok, _ = dy.smallest_by_rows(16, 8, sh[:], 39, 1 << 40)
	testing.expect(t, ok && s == 40) // nothing below the distance
	sh2 := dy.doubling_shapes(16, 16)
	defer delete(sh2)
	s, _, ok, _ = dy.smallest_by_rows(16, 16, sh2[:], 79, 1 << 40)
	testing.expect(t, ok && s == 80)
}

// The T law's stuck loss of 16 x 8 regrows fully under the doubling laws.
@(test)
t_stuck_loss_regrows :: proc(t: ^testing.T) {
	ts := dy.t_shape()
	defer delete(ts)
	_, rows, _, _ := dy.smallest_by_rows(16, 8, ts[:], 39, 1 << 40)
	lost := dy.rows_to_set(16, 8, rows)
	T := dy.laws_of(16, 8, ts[:])
	defer dy.free_laws(&T)
	testing.expect(t, dy.count(&lost, 2) == 36 && dy.is_stuck(&T, &lost))
	sh := dy.doubling_shapes(16, 8)
	defer delete(sh)
	L := dy.laws_of(16, 8, sh[:])
	defer dy.free_laws(&L)
	p := dy.make_peeler(&L)
	defer dy.free_peeler(&p)
	g := dy.make_grid(16, 8)
	defer dy.free_grid(&g)
	truth := dy.sow(&g, 0xBEEF)
	s := truth
	for c in 0 ..< i32(128) { if dy.has(&lost, c) { dy.take(&s, c) } }
	left := dy.peel(&p, &s, lost)
	testing.expect(t, dy.count(&left, 2) == 0 && s == truth)
}

// The vote leaves a legal sheet alone and mends every one and every two wrong cells of 16 x 8.
@(test)
vote_mends_one_and_two :: proc(t: ^testing.T) {
	sh := dy.doubling_shapes(16, 8)
	defer delete(sh)
	L := dy.laws_of(16, 8, sh[:])
	defer dy.free_laws(&L)
	f := dy.make_flipper(&L, 128)
	defer dy.free_flipper(&f)
	r := dy.Rng{7}
	truth, cells: [128]u8
	testing.expect(t, dy.sow_big(&r, 16, 8, truth[:]))
	cells = truth
	sound, rounds := dy.vote(&f, cells[:])
	testing.expect(t, sound && rounds == 0 && cells == truth)
	for a in 0 ..< 128 {
		for b in a ..< 128 {
			cells = truth
			cells[a] ~= 1
			if b != a { cells[b] ~= 1 }
			sound, _ = dy.vote(&f, cells[:])
			testing.expectf(t, sound && cells == truth, "cells %d and %d", a, b)
		}
	}
}

@(test)
seed_sheet_weights :: proc(t: ^testing.T) {
	cells: [128 * 64]u8
	want := [5]int{12, 40, 128, 416, 1344}
	for m in 0 ..< 5 {
		w := 8 << uint(m)
		testing.expect(t, dy.seed_sheet(w, w / 2, cells[:w * w / 2]))
		n := 0
		for v in cells[:w * w / 2] { n += int(v) }
		testing.expectf(t, n == want[m], "%d wide: %d", w, n)
	}
}

@(test)
two_span_distances :: proc(t: ^testing.T) {
	want := [4]int{40, 28, 28, 48}
	for s, i in ([4]int{1, 3, 5, 7}) {
		basis, ok := dy.span_basis(16, 8, s)
		defer delete(basis)
		w: dy.Weights
		dy.weigh_part(basis, 2, 0, 1 << 16, &w)
		testing.expectf(t, ok && w.lightest == want[i], "span %d: %d", s, w.lightest)
	}
}

// Halfway between two sheets, reading by resemblance must not call either one clear.
@(test)
a_tie_is_not_clear :: proc(t: ^testing.T) {
	g := dy.make_grid(8, 4)
	defer dy.free_grid(&g)
	lightest: dy.Set
	for v in u64(1) ..< 256 {
		s := dy.sow(&g, v)
		if dy.count(&s, g.words) == 12 { lightest = s; break }
	}
	half: dy.Set
	n := 0
	for c in 0 ..< i32(g.n) { if dy.has(&lightest, c) && n < 6 { dy.put(&half, c); n += 1 } }
	_, clear := dy.recognise(&g, &half)
	testing.expect(t, !clear)
}

@(test)
griesmer_bound :: proc(t: ^testing.T) {
	testing.expect(t, dy.griesmer(32, 8) == 14 && dy.griesmer(128, 16) == 59 && dy.griesmer(512, 32) == 244)
}

// A floor is a proof: with probes starved of budget it must stay below the true smallest stuck loss (T law on 16 x 8: 36).
@(test)
starved_floor_stays_below :: proc(t: ^testing.T) {
	ts := dy.t_shape()
	defer delete(ts)
	for budget in ([5]int{1, 10, 100, 10_000, 1_000_000}) {
		floor, found, size, _, _ := dy.proved_floor(16, 8, ts[:], 40, budget)
		testing.expectf(t, floor < 36 && (!found || size >= 36), "budget %d: floor %d", budget, floor)
	}
	floor, _, _, _, _ := dy.proved_floor(16, 8, ts[:], 40, 1 << 40)
	testing.expect(t, floor == 35)
}

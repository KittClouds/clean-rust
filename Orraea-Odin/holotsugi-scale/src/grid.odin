// holotsugi-scale: the T law of holotsugi and holotsugi-qst on sheets of every size.
//
// A sheet is w cells wide and h high, closed at all edges. Cell (x, y) is number x + w*y. The law: the four cells of every T,
// (x-1,y) (x,y) (x+1,y) (x,y+1), add up to an even number. So every row is fixed by the row above it, and a sheet is its first
// row, provided that row comes back to itself after h rows. How many first rows do that decides how many bits the sheet holds.
package scale

import "core:math/bits"

MAX_W :: 63
MAX_H :: 64
MAX_WORDS :: 16 // a set of cells: up to 1,024 cells

Set :: [MAX_WORDS]u64

Law :: [4]i32

Grid :: struct {
	w, h, n, k: int,
	words:      int, // u64 words in use
	t:          []Law, // t[r]: the T whose middle is cell r
	first:      []u64, // first row of every basis sheet
	sig:        []u64, // bit j: cell is lit in basis sheet j
	basis:      []Set, // the basis sheets themselves
}

// The row under a row: every cell is the sum of the three above it.
step :: #force_inline proc "contextless" (r: u64, w: int) -> u64 {
	m := u64(1) << uint(w) - 1
	l := (r << 1 | r >> uint(w - 1)) & m
	g := r >> 1 | (r & 1) << uint(w - 1)
	return l ~ r ~ g
}

cell :: #force_inline proc "contextless" (g: ^Grid, x, y: int) -> i32 {
	return i32((x %% g.w) + g.w * (y %% g.h))
}

// First rows that come back after h rows: the null space of (R^h + 1), found by elimination.
free_rows :: proc(w, h: int, out: ^[dynamic]u64) {
	img_of, comb_of: [64]u64
	has: [64]bool
	for i in 0 ..< w {
		r := u64(1) << uint(i)
		for _ in 0 ..< h { r = step(r, w) }
		img, comb := r ~ u64(1) << uint(i), u64(1) << uint(i)
		for b := 63; b >= 0; b -= 1 {
			if has[b] && img >> uint(b) & 1 != 0 { img ~= img_of[b]; comb ~= comb_of[b] }
		}
		if img == 0 {
			append(out, comb)
		} else {
			b := 63 - int(bits.count_leading_zeros(img))
			has[b], img_of[b], comb_of[b] = true, img, comb
		}
	}
}

make_grid :: proc(w, h: int) -> (g: Grid) {
	assert(w >= 3 && w <= MAX_W && h >= 2 && h <= MAX_H && w * h <= 64 * MAX_WORDS)
	g.w, g.h, g.n = w, h, w * h
	g.words = (g.n + 63) / 64
	g.t = make([]Law, g.n)
	for y in 0 ..< h {
		for x in 0 ..< w {
			g.t[x + w * y] = {cell(&g, x - 1, y), cell(&g, x, y), cell(&g, x + 1, y), cell(&g, x, y + 1)}
		}
	}
	rows: [dynamic]u64
	free_rows(w, h, &rows)
	g.k = len(rows)
	g.first = rows[:]
	g.sig = make([]u64, g.n)
	g.basis = make([]Set, g.k)
	for a, j in g.first {
		r := a
		for y in 0 ..< h {
			for x in 0 ..< w {
				if r >> uint(x) & 1 != 0 {
					c := x + w * y
					g.sig[c] |= u64(1) << uint(j)
					g.basis[j][c >> 6] |= u64(1) << uint(c & 63)
				}
			}
			r = step(r, w)
		}
		assert(r == a)
	}
	return
}

free_grid :: proc(g: ^Grid) {
	delete(g.t)
	delete(g.first)
	delete(g.sig)
	delete(g.basis)
}

has :: #force_inline proc "contextless" (s: ^Set, c: i32) -> bool { return s[c >> 6] >> uint(c & 63) & 1 != 0 }
put :: #force_inline proc "contextless" (s: ^Set, c: i32) { s[c >> 6] |= u64(1) << uint(c & 63) }
take :: #force_inline proc "contextless" (s: ^Set, c: i32) { s[c >> 6] &~= u64(1) << uint(c & 63) }
flip :: #force_inline proc "contextless" (s: ^Set, c: i32) { s[c >> 6] ~= u64(1) << uint(c & 63) }

count :: proc "contextless" (s: ^Set, words: int) -> (n: int) {
	for i in 0 ..< words { n += int(bits.count_ones(s[i])) }
	return
}

// The sheet that holds these bits.
sow :: proc "contextless" (g: ^Grid, value: u64) -> (s: Set) {
	for j in 0 ..< g.k {
		if value >> uint(j) & 1 != 0 { for i in 0 ..< g.words { s[i] ~= g.basis[j][i] } }
	}
	return
}

// The middles of the broken Ts.
broken :: proc "contextless" (g: ^Grid, s: ^Set) -> (b: Set) {
	for t, r in g.t {
		v := has(s, t[0]) ~ has(s, t[1]) ~ has(s, t[2]) ~ has(s, t[3])
		if v { put(&b, i32(r)) }
	}
	return
}

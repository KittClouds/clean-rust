// holotsugi-dyadic: the T law of holotsugi at every doubled stride.
//
// A sheet is w cells wide and h high, closed at all edges; cell (x, y) is number x + w*y. Its law: the four cells of every T,
// (x-1,y) (x,y) (x+1,y) (x,y+1), add up to an even number. So each row is the row above it times x^-1 + 1 + x (rule 150).
// Over the numbers 0 and 1, squaring a sum squares each term, so (x^-1 + 1 + x)^(2^j) = x^-s + 1 + x^s with s = 2^j: the
// row s rows down is the sum of the cells s to the left, at, and s to the right. That is the same T, s times as wide and
// s rows tall. Every legal sheet obeys it at every stride s = 1, 2, 4, 8 ...; no cell is added and nothing is stored.
//
// The Grid code is copied from holotsugi-scale (a sealed donor, not imported, so that it stays untouched).
package dyadic

import "core:math/bits"
import "core:slice"

MAX_W :: 63
MAX_H :: 64
MAX_WORDS :: 16 // a set of cells: up to 1,024 cells

Set :: [MAX_WORDS]u64

Law :: [4]i32 // cells, -1 where a law is shorter than four

// One stride of the T: the bar reaches u cells left and right, the stem v rows down (both already taken round the sheet).
Shape :: struct {
	u, v: int,
}

Grid :: struct {
	w, h, n, k: int,
	words:      int, // u64 words in use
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
	delete(g.first)
	delete(g.sig)
	delete(g.basis)
}

// ---- the strides ----

// The T at the strides 1, 2, 4, 8 ... as they land on a w x h sheet. On the sheets of the doubling family (w = 2^m, h = w/2)
// these are the strides 1 to h/2. On other sheets, strides beyond the sheet come round again with other reaches, and are
// laws as well (row y + s is row y + (s mod h) on a legal sheet). A stride that makes the law empty is left out.
doubling_shapes :: proc(w, h: int) -> (list: [dynamic]Shape) {
	s_w, s_h := 1 % w, 1 % h // 2^j mod w and mod h
	for _ in 0 ..< 64 {
		u := min(s_w, w - s_w) // the bar is the same to both sides
		sh := Shape{u, s_h}
		empty := sh.v == 0 && (sh.u == 0 || 2 * sh.u == w)
		if !empty && !slice.contains(list[:], sh) { append(&list, sh) }
		s_w, s_h = 2 * s_w % w, 2 * s_h % h
	}
	return
}

t_shape :: proc() -> (list: [dynamic]Shape) {
	append(&list, Shape{1, 1})
	return
}

// The laws of these shapes at every cell, cells that meet twice taken out (they add up to an even number by themselves),
// sorted and without repeats.
shape_laws :: proc(w, h: int, shapes: []Shape) -> []Law {
	list := make([dynamic]Law)
	for sh in shapes {
		for y in 0 ..< h {
			for x in 0 ..< w {
				four := [4]i32{
					i32((x - sh.u) %% w + w * y), i32(x + w * y), i32((x + sh.u) %% w + w * y), i32(x + w * ((y + sh.v) %% h)),
				}
				law := Law{-1, -1, -1, -1}
				n := 0
				for c, i in four {
					times := 0
					for e in four { if e == c { times += 1 } }
					first := true
					for e in four[:i] { if e == c { first = false } }
					if times % 2 == 1 && first { law[n] = c; n += 1 }
				}
				if n == 0 { continue }
				slice.sort(law[:n])
				append(&list, law)
			}
		}
	}
	slice.sort_by(list[:], proc(a, b: Law) -> bool {
		for i in 0 ..< 4 { if a[i] != b[i] { return a[i] < b[i] } }
		return false
	})
	out := make([dynamic]Law, 0, len(list))
	for law, i in list { if i == 0 || law != list[i - 1] { append(&out, law) } }
	delete(list)
	return out[:]
}

// The farthest any law reaches: the largest distance round the sheet, across or down, between two of its cells.
reach :: proc(w, h: int, laws: []Law) -> (most: int) {
	for law in laws {
		for a in law {
			if a < 0 { continue }
			for b in law {
				if b < 0 { continue }
				dx := abs(int(a) % w - int(b) % w)
				dy := abs(int(a) / w - int(b) / w)
				most = max(most, min(dx, w - dx), min(dy, h - dy))
			}
		}
	}
	return
}

// ---- sets of cells ----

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

// ---- random numbers ----

Rng :: struct {
	state: u64,
}

next :: proc "contextless" (r: ^Rng) -> u64 {
	r.state += 0x9E37_79B9_7F4A_7C15
	z := r.state
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

below :: proc "contextless" (r: ^Rng, n: int) -> int { return int(u128(next(r)) * u128(n) >> 64) }

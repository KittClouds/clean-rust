// A computer with no protected part. Every place of a number is held by a sheet of w x h cells instead of one. At each tick
// every cell asks a few cells of its own sheet, takes the majority, does the same for the sheet of the place it depends on,
// computes, and writes its answer. Then any cell may fail: its answer is replaced, whether it was voting, computing or
// storing. No cell, vote or copy is spared.
package theseus

import "base:intrinsics"

MAX_ASK :: 31
MAX_H :: 64

Ask :: struct {
	dx, dy: int,
}

// A vote: which cells of its sheet a cell asks. The majority of an odd number of them wins.
Vote :: struct {
	n:   int,
	ask: [MAX_ASK]Ask,
}

Healer :: enum {
	Alone, // only itself: no healing
	Cross, // itself and its four neighbours, the fair-looking vote
	Block, // all nine cells of its 3 x 3 window
	Classic, // itself, the cell to its right and the one below: Toom 1980
	Tee, // of all votes in a 3 x 3 window, the one that closes holes under the most failures
	Great, // 31 cells of a 9 x 9 window, found by moving one cell at a time (trials/wide)
}

PATTERNS := [Healer]string {
	.Alone   = "#",
	.Cross   = ".#./###/.#.",
	.Block   = "###/###/###",
	.Classic = "##/#.",
	.Tee     = "###/.#./.#.",
	.Great   = "###.....#/##.....##/###...###/..#######/....#..../...#...../..#.#..../...##..../#.###....",
}

// The cells asked, counted from the middle of the pattern.
vote_from :: proc(pattern: string) -> (v: Vote) {
	side := 0
	for side < len(pattern) && pattern[side] != '/' do side += 1
	x, y := 0, 0
	for c in pattern {
		switch c {
		case '/': x, y = 0, y + 1
		case '#':
			v.ask[v.n] = {x - (side - 1) / 2, y - (side - 1) / 2}
			v.n += 1
			x += 1
		case: x += 1
		}
	}
	return
}

healer :: proc(h: Healer) -> Vote { return vote_from(PATTERNS[h]) }

Program :: enum {
	Double, // decimal digits, 4 bits each; every tick doubles the number: place 0 is the ones
	Rule110, // one bit on a ring; Wolfram's rule 110, which can carry out any computation (Cook 2004)
}

program_bits :: proc(p: Program) -> int { return 4 if p == .Double else 1 }

// cells[(place * bits + bit) * h + row] holds one row of one bit of one sheet, w <= 64 cells to a word.
Sheaf :: struct {
	w, h, places, bits:  int,
	mask:                u64,
	program:             Program,
	vote:                Vote,
	cells, voted, spare: []u64,
}

make_sheaf :: proc(p: Program, places, w, h: int, vote: Vote) -> Sheaf {
	assert(1 <= w && w <= 64 && 1 <= h && h <= MAX_H && places >= 1 && vote.n % 2 == 1)
	b := program_bits(p)
	n := places * b * h
	return Sheaf{w, h, places, b, ~u64(0) if w == 64 else (u64(1) << uint(w)) - 1, p, vote, make([]u64, n), make([]u64, n), make([]u64, n)}
}

free_sheaf :: proc(s: ^Sheaf) {
	delete(s.cells)
	delete(s.voted)
	delete(s.spare)
}

row_of :: #force_inline proc(s: ^Sheaf, place, bit, y: int) -> int { return (place * s.bits + bit) * s.h + y }

// Every cell of a sheet starts with the same value.
fill :: proc(s: ^Sheaf, values: []u8) {
	for v, x in values do for b in 0 ..< s.bits do for y in 0 ..< s.h {
		s.cells[row_of(s, x, b, y)] = s.mask if v >> uint(b) & 1 == 1 else 0
	}
}

// One bit of one sheet: from[0..<h] to into[0..<h]. A counter of five bits per cell starts at 16 - majority, so its top bit
// is set exactly when a majority of the cells asked are lit.
vote_plane :: proc(v: Vote, w: int, mask: u64, from, into: []u64) {
	h := len(from)
	assert(h <= MAX_H)
	start := 16 - uint((v.n + 1) / 2)
	c: [5][MAX_H]u64
	for k in uint(0) ..< 4 do if start >> k & 1 == 1 do for y in 0 ..< h do c[k][y] = ~u64(0)
	ask := v.ask
	#no_bounds_check for a in ask[:v.n] {
		right, down := uint(a.dx %% w), a.dy %% h
		left := uint(w) - right
		// rows 0 ..< h - down read from[down:], the others wrap round to the top
		for part in ([2][3]int{{0, h - down, down}, {h - down, h, down - h}}) {
			y := part[0]
			for ; y + 4 <= part[1]; y += 4 {
				r := intrinsics.unaligned_load((^#simd[4]u64)(&from[y + part[2]]))
				up := (intrinsics.simd_shr(r, (#simd[4]u64)(u64(right))) | intrinsics.simd_shl(r, (#simd[4]u64)(u64(left)))) & (#simd[4]u64)(mask)
				for k in 0 ..< 4 {
					at := (^#simd[4]u64)(&c[k][y])
					old := intrinsics.unaligned_load(at)
					intrinsics.unaligned_store(at, old ~ up)
					up &= old
				}
				at := (^#simd[4]u64)(&c[4][y])
				intrinsics.unaligned_store(at, intrinsics.unaligned_load(at) ~ up)
			}
			for ; y < part[1]; y += 1 {
				r := from[y + part[2]]
				up := (r >> right | r << left) & mask
				for k in 0 ..< 4 do c[k][y], up = c[k][y] ~ up, c[k][y] & up
				c[4][y] ~= up
			}
		}
	}
	for y in 0 ..< h do into[y] = c[4][y] & mask
}

// One tick without failures: vote, then compute from the votes.
tick :: proc(s: ^Sheaf) {
	for p in 0 ..< s.places * s.bits do vote_plane(s.vote, s.w, s.mask, s.cells[p * s.h:][:s.h], s.voted[p * s.h:][:s.h])
	switch s.program {
	case .Double:
		for x in 0 ..< s.places do for y in 0 ..< s.h {
			a := row_of(s, x, 0, y)
			d0, d1, d2, d3 := s.voted[a], s.voted[a + s.h], s.voted[a + 2 * s.h], s.voted[a + 3 * s.h]
			carry := u64(0)
			if x > 0 {
				b := row_of(s, x - 1, 0, y)
				carry = at_least_five(s.voted[b], s.voted[b + s.h], s.voted[b + 2 * s.h], s.voted[b + 3 * s.h])
			}
			// 2d mod 10 for the digits 0 to 9: 0 2 4 6 8 0 2 4 6 8. Its ones bit is 0, so the carry goes there.
			five := at_least_five(d0, d1, d2, d3)
			t0, t1, t2 := d0, d1, d2 // d - 5 when five or more: 5..9 -> 0..4
			b0 := t0 ~ five
			borrow0 := ~t0 & five
			b1 := t1 ~ borrow0
			borrow1 := ~t1 & borrow0
			b2 := t2 ~ five ~ borrow1
			s.spare[a] = carry
			s.spare[a + s.h] = b0
			s.spare[a + 2 * s.h] = b1
			s.spare[a + 3 * s.h] = b2
		}
	case .Rule110:
		for x in 0 ..< s.places do for y in 0 ..< s.h {
			l := s.voted[((x + s.places - 1) % s.places) * s.h + y]
			c := s.voted[x * s.h + y]
			r := s.voted[((x + 1) % s.places) * s.h + y]
			s.spare[x * s.h + y] = (c | r) &~ (l & c & r)
		}
	}
	s.cells, s.spare = s.spare, s.cells
}

at_least_five :: #force_inline proc(d0, d1, d2, d3: u64) -> u64 { return d3 | d2 & (d1 | d0) }

// The same step on plain values: what a computer that never fails would hold. Only the measuring side uses it.
step_values :: proc(p: Program, now, next: []u8) {
	n := len(now)
	for v, x in now {
		switch p {
		case .Double: next[x] = 2 * v % 10 + (1 if x > 0 && now[x - 1] >= 5 else 0)
		case .Rule110: next[x] = u8(110) >> (now[(x + n - 1) % n] << 2 | v << 1 | now[(x + 1) % n]) & 1
		}
	}
}

// What an outside reader sees: for each bit, whether more than half the sheet is lit.
read_out :: proc(s: ^Sheaf, values: []u8) {
	for x in 0 ..< s.places {
		v := u8(0)
		for b in 0 ..< s.bits {
			n := 0
			for y in 0 ..< s.h do n += int(popcount(s.cells[row_of(s, x, b, y)]))
			if 2 * n > s.w * s.h do v |= 1 << uint(b)
		}
		values[x] = v
	}
}

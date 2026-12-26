package scale

import "core:math/bits"

// The smallest stuck loss for the T law, row by row.
//
// Let s_y be the lost cells of row y. The T at (x, y) holds s_y at x-1, x, x+1 and s_(y+1) at x. If none of the three upper
// cells is lost, the lower one must not be; if exactly one is, the lower one must be; if two or three are, it may be either.
// So each row allows a set of next rows, and a stuck loss is a closed walk of h rows. No row of a non-empty stuck loss is empty
// (an empty row forces the next one to be empty). Turned so that its lightest row comes first, every other row is at least as
// heavy, so a loss of at most `limit` cells has a first row of at most limit / h cells.

Row_Search :: struct {
	w, h, limit:    int,
	mask:           u64,
	m:              int, // weight of the first row
	first:          u64,
	looked, budget: int,
	path:           [MAX_H]u64,
	found:          [MAX_H]u64,
	found_size:     int,
}

@(private)
rot :: #force_inline proc "contextless" (r: u64, by: int, w: int, mask: u64) -> u64 {
	n := uint(by %% w)
	if n == 0 { return r }
	return (r << n | r >> (uint(w) - n)) & mask
}

@(private)
mirror :: #force_inline proc "contextless" (r: u64, w: int) -> u64 {
	return bits.reverse_bits(r) >> uint(64 - w)
}

// The first row stands for all its turns and mirror images; only the smallest of them is searched.
@(private)
canonical :: proc "contextless" (r: u64, w: int, mask: u64) -> bool {
	m := mirror(r, w)
	for i in 1 ..< w { if rot(r, i, w, mask) < r { return false } }
	for i in 0 ..< w { if rot(m, i, w, mask) < r { return false } }
	return true
}

// 0: nothing up to the limit, 1: found, 2: out of budget.
@(private)
row_walk :: proc(rs: ^Row_Search, y: int, prev: u64, total: int) -> int {
	rs.looked += 1
	if rs.looked > rs.budget { return 2 }
	a, b, c := rot(prev, 1, rs.w, rs.mask), prev, rot(prev, -1, rs.w, rs.mask)
	one := (a ~ b ~ c) &~ (a & b & c) // exactly one of the three above is lost: must be lost
	free := a & b | b & c | a & c // two or three: either
	if y == rs.h { // closing: the first row must be allowed under the last
		if rs.first &~ (one | free) == 0 && one &~ rs.first == 0 {
			rs.found = rs.path
			rs.found_size = total
			return 1
		}
		return 0
	}
	base := int(bits.count_ones(one))
	room := rs.limit - total - (rs.h - y - 1) * rs.m // most this row may hold
	if max(base, rs.m) > room { return 0 }
	// The free cells to add, by number: every choice of j of them, counted as a look each, so the budget bounds the time.
	spots: [64]u8
	nf := 0
	for x := free; x != 0; x &= x - 1 { spots[nf] = u8(bits.count_trailing_zeros(x)); nf += 1 }
	for j in max(0, rs.m - base) ..= min(nf, room - base) {
		pick := u64(1) << uint(j) - 1 // which of the nf spots, as the lowest j bits to start
		for pick < u64(1) << uint(nf) || j == 0 {
			sub := u64(0)
			for x := pick; x != 0; x &= x - 1 { sub |= u64(1) << spots[bits.count_trailing_zeros(x)] }
			rs.path[y] = one | sub
			if r := row_walk(rs, y + 1, one | sub, total + base + j); r != 0 { return r }
			if j == 0 { break }
			t := pick | (pick - 1)
			pick = (t + 1) | (((~t & -(~t)) - 1) >> (uint(bits.count_trailing_zeros(pick)) + 1))
		}
	}
	return 0
}

// Smallest stuck loss of at most limit cells. result 0: none, 1: found (rows in found), 2: undecided.
row_stuck :: proc(w, h, limit, budget: int) -> (rs: Row_Search, result: int) {
	rs = {w = w, h = h, limit = limit, budget = budget, mask = u64(1) << uint(w) - 1}
	for m := 1; m * h <= limit && m <= w; m += 1 {
		rs.m = m
		// all rows of m cells, in increasing order
		r := u64(1) << uint(m) - 1
		for r <= rs.mask {
			if canonical(r, w, rs.mask) {
				rs.first = r
				rs.path[0] = r
				if got := row_walk(&rs, 1, r, m); got != 0 { return rs, got }
			}
			t := r | (r - 1) // next number with as many ones
			r = (t + 1) | (((~t & -(~t)) - 1) >> (uint(bits.count_trailing_zeros(r)) + 1))
		}
	}
	return rs, 0
}

// Exact smallest stuck loss up to `limit`: lowered until nothing smaller is found.
smallest_by_rows :: proc(w, h, limit, budget: int) -> (size: int, rows: [MAX_H]u64, decided: bool, looked: int) {
	size = limit + 1
	lim := limit
	for lim >= 1 {
		rs, r := row_stuck(w, h, lim, budget)
		looked += rs.looked
		if r == 2 { return size, rows, false, looked }
		if r == 0 { return size, rows, true, looked }
		size, rows = rs.found_size, rs.found
		lim = size - 1
	}
	return size, rows, true, looked
}

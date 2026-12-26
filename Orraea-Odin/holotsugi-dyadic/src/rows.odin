package dyadic

import "core:math/bits"
import "core:sync"
import "core:thread"

// The smallest stuck loss, row by row, for the T at any set of strides.
//
// Let s_y be the lost cells of row y. A law of shape (u, v) holds row y at x-u, x, x+u and row y+v at x. If none of the upper
// cells is lost, the lower one must not be; if exactly one is, it must be; if two or three are, it may be either. (When u is
// 0 or half the width the upper cells meet and only x is left: then the lower cell must equal the upper one. When v is 0 the
// law lies in one row and says the row repeats every 2u cells.) Rows are chosen in order; a law is checked as soon as both of
// its rows are chosen. No row of a non-empty stuck loss is empty (stride 1 forces the row under an empty row to be empty),
// and, turned so that its lightest row comes first, every other row is at least as heavy; the first row stands for all its
// turns and mirror images. Every law here is the same at every cell and mirror-even, so nothing is lost by either.

Row_Search :: struct {
	w, h, limit:    int,
	mask:           u64,
	shapes:         []Shape,
	m:              int, // weight of the first row
	looked, budget: int,
	path:           [MAX_H]u64,
	found:          [MAX_H]u64,
	found_size:     int,
	split:          int, // > 0: stop at this row and keep the way there as a task
	tasks:          ^[dynamic]Task,
	stop:           ^bool, // another worker found one
}

Task :: struct {
	path:        [MAX_H]u64,
	m, total, y: int, // rows below y are chosen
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

@(private)
canonical :: proc "contextless" (r: u64, w: int, mask: u64) -> bool {
	m := mirror(r, w)
	for i in 1 ..< w { if rot(r, i, w, mask) < r { return false } }
	for i in 0 ..< w { if rot(m, i, w, mask) < r { return false } }
	return true
}

// What a row above asks of the row v below it, through one shape: cells that must be lost, cells that may be.
@(private)
asks :: #force_inline proc "contextless" (rs: ^Row_Search, sh: Shape, above: u64) -> (must, may: u64) {
	if sh.u == 0 || 2 * sh.u == rs.w { return above, above }
	a, b, c := rot(above, sh.u, rs.w, rs.mask), above, rot(above, -sh.u, rs.w, rs.mask)
	one := (a ~ b ~ c) &~ (a & b & c)
	two := a & b | b & c | a & c
	return one, one | two
}

// Whether a row keeps the laws that lie within one row.
@(private)
row_ok :: #force_inline proc "contextless" (rs: ^Row_Search, r: u64) -> bool {
	for sh in rs.shapes { if sh.v == 0 && rot(r, 2 * sh.u, rs.w, rs.mask) != r { return false } }
	return true
}

// Whether row y, just chosen, keeps the laws that reach from it round the bottom edge to rows already chosen.
@(private)
wraps_ok :: #force_inline proc "contextless" (rs: ^Row_Search, y: int, r: u64) -> bool {
	for sh in rs.shapes {
		if sh.v == 0 || y + sh.v < rs.h { continue }
		must, may := asks(rs, sh, r)
		below_row := rs.path[y + sh.v - rs.h]
		if below_row &~ may != 0 || must &~ below_row != 0 { return false }
	}
	return true
}

// 0: nothing up to the limit, 1: found, 2: out of budget.
@(private)
row_walk :: proc(rs: ^Row_Search, y: int, total: int) -> int {
	if rs.split > 0 && y == rs.split {
		append(rs.tasks, Task{rs.path, rs.m, total, y})
		return 0
	}
	if rs.stop != nil && sync.atomic_load(rs.stop) { return 2 }
	if y == rs.h {
		rs.found = rs.path
		rs.found_size = total
		return 1
	}
	must, may := u64(0), rs.mask
	for sh in rs.shapes {
		if sh.v == 0 || y - sh.v < 0 { continue }
		m, a := asks(rs, sh, rs.path[y - sh.v])
		must |= m
		may &= a
	}
	if must &~ may != 0 { return 0 }
	free := may &~ must
	base := int(bits.count_ones(must))
	room := rs.limit - total - (rs.h - y - 1) * rs.m // most this row may hold
	if max(base, rs.m) > room { return 0 }
	spots: [64]u8
	nf := 0
	for x := free; x != 0; x &= x - 1 { spots[nf] = u8(bits.count_trailing_zeros(x)); nf += 1 }
	for j in max(0, rs.m - base) ..= min(nf, room - base) {
		pick := u64(1) << uint(j) - 1 // which of the nf spots, as the lowest j bits to start
		for pick < u64(1) << uint(nf) || j == 0 {
			sub := u64(0)
			for x := pick; x != 0; x &= x - 1 { sub |= u64(1) << spots[bits.count_trailing_zeros(x)] }
			r := must | sub
			rs.looked += 1 // every choice tried is a look, kept or not, so the budget bounds the time
			if rs.looked > rs.budget { return 2 }
			if row_ok(rs, r) && wraps_ok(rs, y, r) {
				rs.path[y] = r
				if got := row_walk(rs, y + 1, total + base + j); got != 0 { return got }
			}
			if j == 0 { break }
			t := pick | (pick - 1)
			pick = (t + 1) | (((~t & -(~t)) - 1) >> (uint(bits.count_trailing_zeros(pick)) + 1))
		}
	}
	return 0
}

// Smallest stuck loss of at most limit cells. result 0: none, 1: found (rows in found), 2: undecided.
row_stuck :: proc(w, h: int, shapes: []Shape, limit, budget: int) -> (rs: Row_Search, result: int) {
	rs = {w = w, h = h, shapes = shapes, limit = limit, budget = budget, mask = u64(1) << uint(w) - 1}
	for m := 1; m * h <= limit && m <= w; m += 1 {
		rs.m = m
		r := u64(1) << uint(m) - 1 // all rows of m cells, in increasing order
		for r <= rs.mask {
			rs.looked += 1
			if rs.looked > rs.budget { return rs, 2 }
			if canonical(r, w, rs.mask) && row_ok(&rs, r) && wraps_ok(&rs, 0, r) {
				rs.path[0] = r
				if got := row_walk(&rs, 1, m); got != 0 { return rs, got }
			}
			t := r | (r - 1) // next number with as many ones
			r = (t + 1) | (((~t & -(~t)) - 1) >> (uint(bits.count_trailing_zeros(r)) + 1))
		}
	}
	return rs, 0
}

// Exact smallest stuck loss up to `limit`: lowered until nothing smaller is found.
smallest_by_rows :: proc(w, h: int, shapes: []Shape, limit, budget: int) -> (size: int, rows: [MAX_H]u64, decided: bool, looked: int) {
	size = limit + 1
	lim := limit
	for lim >= 1 {
		rs, r := row_stuck(w, h, shapes, lim, budget)
		looked += rs.looked
		if r == 2 { return size, rows, false, looked }
		if r == 0 { return size, rows, true, looked }
		size, rows = rs.found_size, rs.found
		lim = size - 1
	}
	return size, rows, true, looked
}

// Where the search did not decide: the largest limit, below `below`, up to which it proves there is no stuck loss, each probe
// within the budget. A probe that runs out of budget proves nothing. A probe may find a smaller stuck loss on the way; it is
// returned as well (found is true, size and rows).
proved_floor :: proc(w, h: int, shapes: []Shape, below, budget: int) -> (floor: int, found: bool, size: int, rows: [MAX_H]u64, looked: int) {
	lo, hi := 0, below // none up to lo is proved (trivially for 0); a stuck loss of hi cells exists (below: one is known)
	for lo + 1 < hi {
		mid := (lo + hi) / 2
		rs, r := row_stuck(w, h, shapes, mid, budget)
		looked += rs.looked
		switch r {
		case 0: lo = mid
		case 1: found, size, rows, hi = true, rs.found_size, rs.found, rs.found_size
		case: hi = mid // proves nothing; lo stays
		}
	}
	return lo, found, size, rows, looked
}

rows_to_set :: proc "contextless" (w, h: int, rows: [MAX_H]u64) -> (s: Set) {
	for y in 0 ..< h { for x in 0 ..< w { if rows[y] >> uint(x) & 1 != 0 { put(&s, i32(x + w * y)) } } }
	return
}

// The same search on many threads, without a budget: the ways down to row `split` are collected first, then shared out.
// result 0: none up to the limit, 1: found (in rs.found).
Parallel :: struct {
	base:   Row_Search,
	tasks:  [dynamic]Task,
	next:   int,
	stop:   bool,
	looked: int,
	found:  Row_Search,
	lock:   sync.Mutex,
}

row_stuck_parallel :: proc(w, h: int, shapes: []Shape, limit, threads: int) -> (found: Row_Search, result: int, looked: int, tasks: int) {
	P := new(Parallel)
	defer { delete(P.tasks); free(P) }
	P.base = {w = w, h = h, shapes = shapes, limit = limit, budget = max(int), mask = u64(1) << uint(w) - 1}
	for split := 2; split < h; split += 1 {
		clear(&P.tasks)
		rs := P.base
		rs.split, rs.tasks = split, &P.tasks
		for m := 1; m * h <= limit && m <= w; m += 1 {
			rs.m = m
			r := u64(1) << uint(m) - 1
			for r <= rs.mask {
				if canonical(r, w, rs.mask) && row_ok(&rs, r) && wraps_ok(&rs, 0, r) {
					rs.path[0] = r
					row_walk(&rs, 1, m)
				}
				t := r | (r - 1)
				r = (t + 1) | (((~t & -(~t)) - 1) >> (uint(bits.count_trailing_zeros(r)) + 1))
			}
		}
		if len(P.tasks) >= 200 * threads { break }
	}
	pool := make([]^thread.Thread, threads)
	defer delete(pool)
	for &t in pool {
		t = thread.create_and_start_with_poly_data(P, proc(P: ^Parallel) {
			for {
				i := sync.atomic_add(&P.next, 1)
				if i >= len(P.tasks) || sync.atomic_load(&P.stop) { return }
				task := P.tasks[i]
				rs := P.base
				rs.path, rs.m, rs.stop = task.path, task.m, &P.stop
				got := row_walk(&rs, task.y, task.total)
				sync.atomic_add(&P.looked, rs.looked)
				if got == 1 {
					sync.lock(&P.lock)
					if !P.stop { P.found = rs; sync.atomic_store(&P.stop, true) }
					sync.unlock(&P.lock)
					return
				}
			}
		})
	}
	for t in pool { thread.join(t); thread.destroy(t) }
	if P.stop { return P.found, 1, P.looked, len(P.tasks) }
	return {}, 0, P.looked, len(P.tasks)
}

// Which votes heal: a vote is an eroder when every finite hole of wrong cells closes in the end. Toom's criterion for
// majorities: take the hull of every majority of the cells asked; the vote erodes exactly when these hulls share no point.
package theseus

import "base:intrinsics"

popcount :: #force_inline proc(x: u64) -> u64 { return intrinsics.count_ones(x) }

// Is the point inside the hull of every majority? It is, unless some open half-plane with the point on
// its edge holds a whole majority.
in_every_hull :: proc(v: Vote, at: Ask) -> bool {
	need := (v.n + 1) / 2
	for i in 0 ..< v.n {
		qx, qy := v.ask[i].dx - at.dx, v.ask[i].dy - at.dy
		if qx == 0 && qy == 0 do continue
		left, right, ahead, behind := 0, 0, 0, 0
		for j in 0 ..< v.n {
			px, py := v.ask[j].dx - at.dx, v.ask[j].dy - at.dy
			turn_ := qx * py - qy * px
			switch {
			case turn_ > 0: left += 1
			case turn_ < 0: right += 1
			case px == 0 && py == 0:
			case qx * px + qy * py > 0: ahead += 1
			case: behind += 1
			}
		}
		if max(left, right) + max(ahead, behind) >= need do return false
	}
	return true
}

// Only the cells asked need trying. Take any other point and a line through it that meets no cell asked: the odd number of
// cells asked falls on its two sides, one side holds a majority, and that majority's hull misses the point. So a vote heals
// exactly when none of the cells it asks lies in the middle of the others.
is_eroder :: proc(v: Vote) -> bool {
	for i in 0 ..< v.n do if in_every_hull(v, v.ask[i]) do return false
	return true
}

// Ticks until a square hole of side x side closes, or -1 if it is still open after limit. Votes are monotone (more wrong
// cells never help), so this one run settles every hole that fits inside the square.
hole_closes :: proc(v: Vote, w, h, side, limit: int) -> int {
	s := make_shadow(1, w, h, 1, v)
	defer free_shadow(&s)
	for y in 0 ..< side do s.wrong[y] = (u64(1) << uint(side)) - 1
	for t in 0 ..= limit {
		if shadow_count(&s) == 0 do return t
		shadow_vote(&s)
		s.wrong, s.voted = s.voted, s.wrong
	}
	return -1
}

// Every vote of n cells in a 3 x 3 window, one for each shape: turned, mirrored and shifted copies count once.
window_votes :: proc(n: int, allocator := context.allocator) -> []Vote {
	out := make([dynamic]Vote, allocator)
	seen := make(map[u32]bool)
	defer delete(seen)
	for m in u32(1) ..< 512 {
		if int(intrinsics.count_ones(m)) != n do continue
		c := canonical(m)
		if seen[c] do continue
		seen[c] = true
		append(&out, vote_of(c))
	}
	return out[:]
}

vote_of :: proc(m: u32) -> (v: Vote) {
	for i in 0 ..< 9 do if m >> uint(i) & 1 == 1 {
		v.ask[v.n] = {i % 3, i / 3}
		v.n += 1
	}
	return
}

canonical :: proc(m: u32) -> u32 {
	best := max(u32)
	for g in 0 ..< 8 {
		xs, ys: [9]int
		n, lx, ly := 0, 3, 3
		for i in 0 ..< 9 do if m >> uint(i) & 1 == 1 {
			x, y := i % 3, i / 3
			if g & 1 != 0 do x = 2 - x
			if g & 2 != 0 do y = 2 - y
			if g & 4 != 0 do x, y = y, x
			xs[n], ys[n] = x, y
			lx, ly = min(lx, x), min(ly, y)
			n += 1
		}
		k := u32(0)
		for i in 0 ..< n do k |= 1 << uint(xs[i] - lx + 3 * (ys[i] - ly))
		best = min(best, k)
	}
	return best
}

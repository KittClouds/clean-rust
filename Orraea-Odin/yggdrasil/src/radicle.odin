package yggdrasil

import "core:math/bits"

// RADICLE: addresses are 2-adic integers cut to w bits. Two addresses are as deep as the number of low bits they
// share. A ball is every address with the same k low bits.

depth_bin :: #force_inline proc(a, b: u64, w: int) -> int {
	return min(int(bits.count_trailing_zeros(a ~ b)), w) // trailing zeros of 0 is 64
}

Ball :: struct {
	prefix: u64,
	k:      int,
}

ball_make :: proc(a: u64, k: int) -> Ball { return {a & low_mask(k), k} }

ball_contains :: proc(b: Ball, x: u64) -> bool { return x & low_mask(b.k) == b.prefix }

// The smallest ball that holds both.
ball_join :: proc(a, b: Ball) -> Ball { return ball_make(a.prefix, min(a.k, b.k, depth_bin(a.prefix, b.prefix, 64))) }

// Two balls either nest or are disjoint.
balls_intersect :: proc(a, b: Ball) -> bool {
	k := min(a.k, b.k)
	return depth_bin(a.prefix, b.prefix, 64) >= k
}

// RHIZOME, fixed: digits of 2^log2_b bits, so the radix is 4 for log2_b = 1, 16 for 2, 256 for 3. The digits must
// fill the width exactly; otherwise a difference in the cut-off last digit would read as equality.
depth_radix :: proc(a, b: u64, log2_b, w: int) -> (depth: int, ok: bool) {
	if log2_b < 0 || log2_b > 6 || w < 1 || w > 64 || u64(w) & low_mask(log2_b) != 0 { return 0, false }
	return depth_bin(a, b, w) >> uint(log2_b), true
}

// RHIZOME, variable: each level has its own digit width. `boundary` marks the last bit of every digit.
Branching :: struct {
	boundary:      u64,
	width, levels: int,
}

branching_make :: proc(widths: []int) -> (br: Branching, ok: bool) {
	for n in widths {
		if n < 1 || n > 64 - br.width { return {}, false }
		br.width += n
		br.boundary |= u64(1) << uint(br.width - 1)
	}
	br.levels = len(widths)
	return br, br.levels > 0
}

// Whole digits before the first differing bit.
depth_var :: #force_inline proc(br: Branching, a, b: u64) -> int {
	x := (a ~ b) & low_mask(br.width)
	if x == 0 { return br.levels }
	return int(bits.count_ones(br.boundary & low_mask(int(bits.count_trailing_zeros(x)))))
}

@(private)
in_width :: proc(a: u64, w: int) -> bool { return w >= 1 && w <= 64 && a & ~low_mask(w) == 0 }

op_depth :: proc(c: ^Ygg_Chain, a, b: u64, w: int) -> Ygg_Receipt_64 {
	if !in_width(a | b, w) { return refuse(c, .RADICLE) }
	return exact(c, .RADICLE, u64(depth_bin(a, b, w)))
}

// result is the prefix of the join, aux its depth.
op_join :: proc(c: ^Ygg_Chain, a, b: Ball) -> Ygg_Receipt_64 {
	if a.k < 0 || a.k > 64 || b.k < 0 || b.k > 64 || a != ball_make(a.prefix, a.k) || b != ball_make(b.prefix, b.k) { return refuse(c, .RADICLE) }
	j := ball_join(a, b)
	return exact(c, .RADICLE, j.prefix, u64(j.k))
}

op_depth_radix :: proc(c: ^Ygg_Chain, a, b: u64, log2_b, w: int) -> Ygg_Receipt_64 {
	d, ok := depth_radix(a, b, log2_b, w)
	if !ok || !in_width(a | b, w) { return refuse(c, .RHIZOME) }
	return exact(c, .RHIZOME, u64(d))
}

op_depth_var :: proc(c: ^Ygg_Chain, br: Branching, a, b: u64) -> Ygg_Receipt_64 {
	if br.levels < 1 || !in_width(a | b, br.width) { return refuse(c, .RHIZOME) }
	return exact(c, .RHIZOME, u64(depth_var(br, a, b)))
}

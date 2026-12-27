package palindromia_a002

// Palindromia V2 Module 4: Strictly GF(2)-Linear Bijective Margolus Rule (LIN2X2) + 448 B Evolved BCH Codec!
// Solves V1 Ceiling #1 (402 KiB brute-force codebook & d_min = 82 random-code wall):
//   - LIN2X2 is strictly GF(2)-linear (f(x ^ y) == f(x) ^ f(y)) AND strictly bijective (4 XORs forward, 4 XORs back!).
//   - Because E_T(x) = evolve_lin2x2(x, 0, T) is a linear automorphism of GF(2)^256, it maps any 14-row linear
//     generator matrix (448 B, e.g. pal.LINEAR_ROWS[.EXTENDED_BCH]) to an evolved 14-row basis (448 B — 919x smaller
//     than V1's 402 KiB codebook!) with 16,384 messages (vs V1's 12,870) and Gray-code exact decoding!
//   - Zero-error check still requires ONLY ONE reverse run (O(T)) + GF(2) parity/syndrome check, zero table!
// Zero floats, zero heap, zero division, zero `do`.

import "core:math/bits"
import pal "../../palindromia/src"

// Strictly GF(2)-linear invertible 2x2 Margolus kernel (4 XORs forward, 4 XORs inverse — fastest rule in Palindromia!).
lin2x2_local :: #force_inline proc "contextless" ($INVERSE: bool, a, b, c, d: u64) -> (u64, u64, u64, u64) {
	when INVERSE {
		d1, a1, b1, c1 := a, b, c, d
		d0 := d1 ~ a1
		c0 := c1 ~ d0
		b0 := b1 ~ c0
		a0 := a1 ~ b0
		return a0, b0, c0, d0
	} else {
		a1 := a ~ b
		b1 := b ~ c
		c1 := c ~ d
		d1 := d ~ a1
		return d1, a1, b1, c1
	}
}

@(private)
lin_step_even :: #force_inline proc "contextless" ($INVERSE: bool, p: pal.Planes) -> pal.Planes {
	a, b, c, d := lin2x2_local(INVERSE, p[0], p[1], p[2], p[3])
	return {a, b, c, d}
}

@(private)
lin_step_odd :: #force_inline proc "contextless" ($INVERSE: bool, p: pal.Planes) -> pal.Planes {
	rr :: #force_inline proc "contextless" (x: u64) -> u64 { return ((x & 0xFEFE_FEFE_FEFE_FEFE) >> 1) | ((x & 0x0101_0101_0101_0101) << 7) }
	rl :: #force_inline proc "contextless" (x: u64) -> u64 { return ((x & 0x7F7F_7F7F_7F7F_7F7F) << 1) | ((x & 0x8080_8080_8080_8080) >> 7) }
	cd :: #force_inline proc "contextless" (x: u64) -> u64 { return (x >> 8) | (x << 56) }
	cu :: #force_inline proc "contextless" (x: u64) -> u64 { return (x << 8) | (x >> 56) }
	a, b, c, d := lin2x2_local(INVERSE, p[3], rr(p[2]), cd(p[1]), rr(cd(p[0])))
	return {cu(rl(d)), cu(c), rl(b), a}
}

evolve_lin2x2 :: proc "contextless" (start: pal.Planes, t0: u64, steps: u32) -> pal.Planes {
	p, left := start, steps
	if left > 0 && (t0 & 1) == 1 {
		p = lin_step_odd(false, p)
		left -= 1
	}
	for left >= 2 {
		p = lin_step_odd(false, lin_step_even(false, p))
		left -= 2
	}
	if left == 1 {
		p = lin_step_even(false, p)
	}
	return p
}

reverse_lin2x2 :: proc "contextless" (end: pal.Planes, t_end: u64, steps: u32) -> pal.Planes {
	p, left := end, steps
	if left > 0 && (t_end & 1) == 1 {
		p = lin_step_even(true, p)
		left -= 1
	}
	for left >= 2 {
		p = lin_step_even(true, lin_step_odd(true, p))
		left -= 2
	}
	if left == 1 {
		p = lin_step_odd(true, p)
	}
	return p
}

// 448-byte evolved linear generator basis (919x smaller than V1's 411,840-byte codebook!).
Lin_Basis14 :: struct {
	rows:    [14]pal.Planes, // 448 B exact!
	horizon: u32,
	d_min:   u16,
	radius:  u16,
}

// Build evolved basis E_T(G) from frozen V1's Extended BCH [256, 14] rows and compute exact d_min via Gray code!
lin_basis_build :: proc "contextless" (code: pal.Linear_Code, horizon: u32) -> (b: Lin_Basis14) {
	b.horizon = horizon
	for i in 0 ..< 14 {
		b.rows[i] = evolve_lin2x2(pal.LINEAR_ROWS[code][i], 0, horizon)
	}
	// Exact exhaustive d_min over all 16,383 nonzero codewords (1 XOR per step via Gray code!)
	best := 257
	w: pal.Planes
	for i in u32(1) ..< (u32(1) << 14) {
		r := b.rows[bits.count_trailing_zeros(i)]
		w = {w[0] ~ r[0], w[1] ~ r[1], w[2] ~ r[2], w[3] ~ r[3]}
		wt := pal.popcount(w)
		if wt < best {
			best = wt
		}
	}
	b.d_min = u16(best)
	b.radius = u16((best - 1) / 2) if best > 0 else 0
	return b
}

// Encode 14-bit message (0..16,383) directly via 448 B evolved basis (identical to evolve_lin2x2(linear_codeword(msg)))!
lin_encode14 :: proc "contextless" (b: ^Lin_Basis14, msg: u32) -> (w: pal.Planes) {
	for left := msg & 0x3FFF; left != 0; left &= left - 1 {
		r := b.rows[bits.count_trailing_zeros(left)]
		w = {w[0] ~ r[0], w[1] ~ r[1], w[2] ~ r[2], w[3] ~ r[3]}
	}
	return w
}

Lin_Decode_Result :: struct {
	status:  pal.Palindromia_Status,
	msg:     u32,
	dist:    u16,
	ties:    u32,
	origin:  pal.Planes,
}

// Bounded nearest-codeword decoder using ONLY the 448 B evolved basis (ZERO 402 KiB table!).
lin_decode14_bounded :: proc "contextless" (b: ^Lin_Basis14, y: pal.Planes, radius: u16) -> (res: Lin_Decode_Result) {
	best_d := pal.popcount(y)
	ties := 1
	best_m := u32(0)
	w: pal.Planes
	for i in u32(1) ..< (u32(1) << 14) {
		r := b.rows[bits.count_trailing_zeros(i)]
		w = {w[0] ~ r[0], w[1] ~ r[1], w[2] ~ r[2], w[3] ~ r[3]}
		d := pal.distance(w, y)
		if d < best_d {
			best_d = d
			ties = 1
			best_m = i ~ (i >> 1)
		} else if d == best_d {
			ties += 1
		}
	}
	res.dist = u16(best_d)
	res.ties = u32(ties)
	if ties == 1 && best_d <= int(radius) {
		res.msg = best_m
		res.origin = reverse_lin2x2(lin_encode14(b, best_m), u64(b.horizon), b.horizon)
		res.status = .OK_ORIGIN_VALID if best_d == 0 else .REPAIRED_WITHIN_RADIUS
	} else {
		res.status = .REFUSED_AMBIGUOUS_TIE if ties > 1 else .REFUSED_OUTSIDE_RADIUS
	}
	return res
}

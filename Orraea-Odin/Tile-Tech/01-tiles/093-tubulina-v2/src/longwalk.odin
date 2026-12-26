package tb2

import tb "../../tubulina/src"

// The walk of a001 with twice the range. a001 keeps coefficients small enough for products of squared norms in i128.
// Only comparisons need such products, so here the norm is summed in i128 and comparisons use 256 bits.

LONG_MAX_SDE :: i32(124)
LONG_MAX     :: i64(1) << 60 // 104 squares of this size stay below 2^127

long_in_range :: proc "contextless" (r: ^tb.Ring) -> bool {
	return r.sde >= 0 && r.sde <= LONG_MAX_SDE && tb.ring_max_coeff(r) <= LONG_MAX
}

// Weight on the sites of the mask: (u + v*sqrt(2)) over 2^sde.
long_weight :: proc "contextless" (r: ^tb.Ring, sites: u16) -> (u, v: i128) {
	for p in 0..<tb.N_PROTO {
		if sites >> uint(p) & 1 == 0 { continue }
		for x in r.amp[2 * p:2 * p + 2] {
			a, b, c, d := i128(x[0]), i128(x[1]), i128(x[2]), i128(x[3])
			u += a * a + b * b + c * c + d * d
			v += a * b - a * d + b * c + c * d
		}
	}
	return u, v
}

long_check :: proc "contextless" (r: ^tb.Ring) -> tb.Status {
	if !long_in_range(r) { return .REFUSED_OVERFLOW }
	u, v := long_weight(r, 0x1FFF)
	return .OK_EXACT if u == i128(1) << uint(r.sde) && v == 0 else .REFUSED_NON_UNITARY
}

@(private)
long_settle :: proc "contextless" (r, next: ^tb.Ring) -> tb.Status {
	for next.sde > 0 {
		even := true
		for x in next.amp {
			even &= tb.oct_is_div_sqrt2(x)
		}
		if !even { break }
		for &x in next.amp {
			x = {(x[1] - x[3]) >> 1, (x[0] + x[2]) >> 1, (x[1] + x[3]) >> 1, (x[2] - x[0]) >> 1}
		}
		next.sde -= 1
	}
	if !long_in_range(next) { return .REFUSED_OVERFLOW }
	r^ = next^
	return .OK_EXACT
}

// Same coin and same seam phase as ring13_walk_step_checked, without reflectors. A refused step changes nothing.
long_step :: proc "contextless" (r: ^tb.Ring, seam_r: int) -> tb.Status {
	if !long_in_range(r) { return .REFUSED_OVERFLOW }
	next := tb.Ring{sde = r.sde + 1}
	for p in 0..<tb.N_PROTO {
		a, b := r.amp[2 * p], r.amp[2 * p + 1]
		next.amp[2 * int(tb.PREV_P[p])] = tb.oct_mul_zeta(a + b, -seam_r if p == 0 else 0)
		next.amp[2 * int(tb.NEXT_P[p]) + 1] = tb.oct_mul_zeta(a - b, seam_r if p == tb.N_PROTO - 1 else 0)
	}
	return long_settle(r, &next)
}

long_unstep :: proc "contextless" (r: ^tb.Ring, seam_r: int) -> tb.Status {
	if !long_in_range(r) { return .REFUSED_OVERFLOW }
	next := tb.Ring{sde = r.sde + 1}
	for p in 0..<tb.N_PROTO {
		a := tb.oct_mul_zeta(r.amp[2 * int(tb.PREV_P[p])], seam_r if p == 0 else 0)
		b := tb.oct_mul_zeta(r.amp[2 * int(tb.NEXT_P[p]) + 1], -seam_r if p == tb.N_PROTO - 1 else 0)
		next.amp[2 * p], next.amp[2 * p + 1] = a + b, a - b
	}
	return long_settle(r, &next)
}

// Full product of two u128 as high and low half.
mul_wide :: proc "contextless" (a, b: u128) -> (high, low: u128) {
	LOW :: u128(max(u64))
	al, ah, bl, bh := a & LOW, a >> 64, b & LOW, b >> 64
	ll, lh, hl, hh := al * bl, al * bh, ah * bl, ah * bh
	mid := (ll >> 64) + (lh & LOW) + (hl & LOW)
	return hh + (lh >> 64) + (hl >> 64) + (mid >> 64), (mid << 64) | (ll & LOW)
}

// Sign of u + v*sqrt(2) for any u and v except the most negative i128.
sign_zsqrt2 :: proc "contextless" (u, v: i128) -> int {
	su, sv := int(u > 0) - int(u < 0), int(v > 0) - int(v < 0)
	if su == sv || sv == 0 { return su }
	if su == 0 { return sv }
	uh, ul := mul_wide(u128(abs(u)), u128(abs(u)))
	vh, vl := mul_wide(u128(abs(v)), u128(abs(v)))
	vh, vl = vh << 1 | vl >> 127, vl << 1
	return su if uh > vh || (uh == vh && ul > vl) else sv // never equal: sqrt(2) is irrational
}

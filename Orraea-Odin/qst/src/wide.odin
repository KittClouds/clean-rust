package qst

import "core:math/bits"

// Signed 1024-bit numbers. A pure unitary run multiplies its integers by up to 8 per tick, so the comparators that never
// start afresh need them; the transducer itself does not.
WORDS :: 16
Wide :: [WORDS]u64

wide_add :: proc "contextless" (a, b: Wide) -> (c: Wide) {
	carry := u64(0)
	for i in 0 ..< WORDS { c[i], carry = bits.add_u64(a[i], b[i], carry) }
	return
}

wide_neg :: proc "contextless" (a: Wide) -> (c: Wide) {
	carry := u64(1)
	for i in 0 ..< WORDS { c[i], carry = bits.add_u64(~a[i], 0, carry) }
	return
}

wide_negative :: proc "contextless" (a: Wide) -> bool { return a[WORDS - 1] >> 63 == 1 }

wide_abs :: proc "contextless" (a: Wide) -> Wide { return wide_neg(a) if wide_negative(a) else a }

// Both at least zero.
wide_less :: proc "contextless" (a, b: Wide) -> bool {
	#reverse for x, i in a {
		if x != b[i] { return x < b[i] }
	}
	return false
}

wide_shl :: proc "contextless" (a: Wide, s: uint) -> (c: Wide) { // s in 1 ..= 63
	low := u64(0)
	for x, i in a {
		c[i] = x << s | low
		low = x >> (64 - s)
	}
	return
}

wide_sar :: proc "contextless" (a: Wide, s: uint) -> (c: Wide) { // s in 1 ..= 63
	high := u64(0) - (a[WORDS - 1] >> 63)
	#reverse for x, i in a {
		c[i] = x >> s | high << (64 - s)
		high = x
	}
	return
}

// Low 1024 bits of the product; both at least zero.
wide_mul :: proc "contextless" (a, b: Wide) -> (c: Wide) {
	for x, i in a {
		if x == 0 { continue }
		carry := u64(0)
		for j in 0 ..< WORDS - i {
			t := u128(x) * u128(b[j]) + u128(c[i + j]) + u128(carry)
			c[i + j], carry = u64(t), u64(t >> 64)
		}
	}
	return
}

wide_from :: proc "contextless" (v: u64) -> (c: Wide) {
	c[0] = v
	return
}

// Real lanes under kick (minus one on the masked lanes) and diffusion, without rounding or overflow for 300 ticks.
Unitary :: struct {
	lane: [N]Wide,
}

unitary_start :: proc "contextless" (u: ^Unitary) {
	for &l in u.lane { l = wide_from(1) }
}

// Returns the first lane with the largest magnitude.
unitary_step :: proc "contextless" (u: ^Unitary, mask: u16) -> (best: u8) {
	sum: Wide
	for &l, i in u.lane {
		if mask >> uint(i) & 1 == 1 { l = wide_neg(l) }
		sum = wide_add(sum, l)
	}
	fold := u64(0)
	for &l in u.lane {
		l = wide_add(sum, wide_neg(wide_shl(l, 3)))
		fold |= l[0]
	}
	if fold & 1 == 0 && fold != 0 {
		drop := uint(bits.count_trailing_zeros(fold))
		for &l in u.lane { l = wide_sar(l, drop) }
	}
	top: Wide
	for l, i in u.lane {
		a := wide_abs(l)
		if wide_less(top, a) { top, best = a, u8(i) }
	}
	return
}

// Squared magnitude of one lane and of all.
unitary_weight :: proc "contextless" (u: ^Unitary, lane: u8) -> (one, all: Wide) {
	for l, i in u.lane {
		a := wide_abs(l)
		m := wide_mul(a, a)
		all = wide_add(all, m)
		if i == int(lane) { one = m }
	}
	return
}

// Share of one lane in hundredths of a percent, rounded to nearest.
unitary_share :: proc "contextless" (u: ^Unitary, lane: u8) -> (share: u64) {
	one, all := unitary_weight(u, lane)
	goal := wide_add(wide_mul(one, wide_from(20000)), all)
	step := wide_shl(all, 1)
	at: Wide
	for share <= 10000 {
		at = wide_add(at, step)
		if wide_less(goal, at) { return }
		share += 1
	}
	return
}

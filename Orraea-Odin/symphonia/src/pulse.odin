package symphonia

import "core:simd"

// S01 PULSE: a phase is a wrapping u8 or u16. The coupling wave is the triangle with period 2^bits and peak
// 2^(bits-2): it rises through 0, falls through half a turn, and is odd.

tri8_branch :: #force_inline proc "contextless" (d: u8) -> i32 {
	x := i32(d)
	if x < 64 { return x }
	if x < 192 { return 128 - x }
	return x - 256
}

// Branch-free: when bits 7 and 6 differ the wave is on its falling side, 128 - d == (d ~ 0x7F) + 1 mod 256.
tri8 :: #force_inline proc "contextless" (d: u8) -> i32 {
	m := (d ~ (d << 1)) >> 7
	return i32(i8((d ~ ((m << 7) - m)) + m))
}

tri16 :: #force_inline proc "contextless" (d: u16) -> i32 {
	m := (d ~ (d << 1)) >> 15
	return i32(i16((d ~ ((m << 15) - m)) + m))
}

tri :: proc {tri8, tri16}

TRI8_LUT := tri8_make_lut()

tri8_make_lut :: proc "contextless" () -> (t: [256]i8) {
	for i in 0..<256 { t[i] = i8(tri8_branch(u8(i))) }
	return t
}

tri8_lut :: #force_inline proc "contextless" (d: u8) -> i32 { return i32(TRI8_LUT[d]) }

// Eight u8 lanes in one word; each output byte is the i8 wave value.
tri8_swar :: #force_inline proc "contextless" (d: u64) -> u64 {
	ONE :: u64(0x0101_0101_0101_0101)
	LOW :: u64(0x7F7F_7F7F_7F7F_7F7F)
	m := ((d ~ ((d & LOW) << 1)) >> 7) & ONE
	x := d ~ ((m << 7) - m)
	return ((x & LOW) + m) ~ (x & ~LOW)
}

// phases[i] += step, eight lanes at once, no carry between lanes.
add8_swar :: #force_inline proc "contextless" (a, b: u64) -> u64 {
	LOW :: u64(0x7F7F_7F7F_7F7F_7F7F)
	return ((a & LOW) + (b & LOW)) ~ ((a ~ b) & ~LOW)
}

// Thirty-two lanes: out[i] = wave(d[i]).
tri8_simd :: #force_inline proc "contextless" (d: #simd[32]u8) -> #simd[32]u8 {
	one := simd.u8x32(1)
	x := simd.bit_xor(d, simd.shl(d, one))
	m := simd.shr(x, simd.u8x32(7))
	k := simd.sub(simd.shl(m, simd.u8x32(7)), m)
	return simd.add(simd.bit_xor(d, k), m)
}

// Number of ticks for a phase to return to its start under a constant frequency: 2^bits / gcd(f, 2^bits).
pulse_period8 :: proc "contextless" (freq: i32) -> int {
	f, n := u8(freq), 256
	if f == 0 { return 1 }
	for f & 1 == 0 { f >>= 1; n >>= 1 }
	return n
}

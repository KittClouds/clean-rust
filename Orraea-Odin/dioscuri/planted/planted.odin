// Well-known functions written in an unusual way, some with their arguments in another order. The hunt must find their twins in the house.
// The decoys at the end agree almost always; they must not be taken for twins.
package planted

import "core:math/bits"

known_popcount :: proc "contextless" (x: u64) -> (n: int) {
	for i in 0 ..< 64 {n += int(x >> uint(i) & 1)}
	return
}
known_splitmix_finish :: proc "contextless" (x: u64) -> u64 { // the last three steps, without the constant added first
	a := x ~ x >> 30
	b := a * 0x1CE4_E5B9 + (a * 0xBF58_476D) << 32
	c := b ~ b >> 27
	d := c * 0x1331_11EB + (c * 0x94D0_49BB) << 32
	return d ~ d >> 31
}
known_splitmix_mix :: proc "contextless" (x: u64) -> u64 {return known_splitmix_finish(x - 0x61C8_8646_80B5_83EB)}
known_splitmix_state :: proc "contextless" (state: ^u64) -> u64 {
	before := state^
	state^ = before - 0x61C8_8646_80B5_83EB
	return known_splitmix_mix(before)
}
known_abs64 :: proc "contextless" (x: i64) -> i64 {
	s := x >> 63
	return (x ~ s) - s
}
known_abs32 :: proc "contextless" (x: i32) -> i32 {
	s := x >> 31
	return (x ~ s) - s
}
known_rotl64 :: proc "contextless" (by: uint, x: u64) -> u64 { // the number of steps first
	y := x
	for _ in 0 ..< by & 63 {y = y << 1 | y >> 63}
	return y
}
known_rotr32 :: proc "contextless" (x: u32, by: u32) -> u32 {
	if by > 32 {return 0} // what the house's x >> by | x << (32 - by) gives there
	y := x
	for _ in 0 ..< by {y = y >> 1 | y << 31}
	return y
}
known_fnv_step :: proc "contextless" (v: u64, h: u64) -> u64 {
	z := h ~ v
	return z << 40 + z * 0x1B3
}
known_clamp32 :: proc "contextless" (hi, lo, x: i32) -> i32 {
	if x < lo {return lo}
	return hi if x > hi else x
}
known_trailing :: proc "contextless" (x: u64) -> int {
	if x == 0 {return 64}
	return 63 - int(bits.count_leading_zeros(x & (0 - x)))
}
known_xorshift :: proc "contextless" (state: ^u64) -> u64 {
	x := state^
	for step in ([3]int{13, -7, 17}) {x ~= x << uint(step) if step > 0 else x >> uint(-step)}
	state^ = x
	return x
}
known_gcd :: proc "contextless" (a, b: u64) -> u64 {
	x, y := a, b
	if x == 0 || y == 0 {return x | y}
	twos := uint(bits.count_trailing_zeros(x | y))
	x >>= uint(bits.count_trailing_zeros(x))
	for y != 0 {
		y >>= uint(bits.count_trailing_zeros(y))
		if x > y {x, y = y, x}
		y -= x
	}
	return x << twos
}
known_address :: proc "contextless" (low, high: u32) -> u32 {return (high & 511) * 1024 | low & 1023} // the two parts in the other order
known_touched :: proc "contextless" (lines: u8) -> (all: u8) { // Kintsugi's seven lines: each broken one reaches the next and the one three further on
	all = lines
	for b in 0 ..< 8 {
		if lines >> uint(b) & 1 == 1 {all |= 1 << uint((b + 1) % 7) | 1 << uint((b + 3) % 7)}
	}
	return
}

decoy_popcount :: proc "contextless" (x: u64) -> int {return known_popcount(x) + int(x & 0xFFF == 0xABC)}
decoy_mix :: proc "contextless" (x: u64) -> u64 {return known_splitmix_mix(x) ~ u64(x >> 54 == 0x155)}
decoy_abs32 :: proc "contextless" (x: i32) -> i32 {return x if x == min(i32) + 1 else known_abs32(x)}
decoy_never :: proc "contextless" (x: u64) -> int {return known_popcount(x) + int(x == 0x0123_4567_89AB_CDEF)} // one input of 2^64: it will be taken for a twin

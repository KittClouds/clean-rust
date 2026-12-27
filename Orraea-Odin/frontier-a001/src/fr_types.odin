package frontier_a001

// ============================================================================
// FRONTIER-A001 · Shared Types & Strictly Division-Free Integer Math
//   Standalone under Orraea-Odin/frontier-a001/ (all frozen donors untouched).
//   Zero floats, zero `do`, zero `/` or `%` inside src/*.odin, zero warm alloc.
// ============================================================================

FR_MAGIC :: u32(0x4652_0001) // "FR" v1

Fr_Receipt_64 :: struct #align(64) {
	metric_a:    u64,
	metric_b:    u64,
	metric_c:    u64,
	metric_d:    u64,
	state_epoch: u64,
	origin_root: u64,
	ops_u32:     u32,
	crucible_id: u32,
	status:      u32,
	magic:       u32,
}
#assert(size_of(Fr_Receipt_64) == 64 && align_of(Fr_Receipt_64) == 64)

fr_splitmix64 :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9e37_79b9_7f4a_7c15
	z := state^
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

fr_fnv_mix :: #force_inline proc "contextless" (h: u64, v: u64) -> u64 {
	return (h ~ v) * 0x0000_0100_0000_01b3
}

fr_abs_i32 :: #force_inline proc "contextless" (x: i32) -> u32 {
	return u32(-x) if x < 0 else u32(x)
}

fr_abs_i64 :: #force_inline proc "contextless" (x: i64) -> u64 {
	return u64(-x) if x < 0 else u64(x)
}

// Exact bit-by-bit unsigned 64-bit floor division (zero `/` token).
fr_div_u64 :: proc "contextless" (num, den: u64) -> u64 {
	if den == 0 || num < den { return 0 }
	q: u64 = 0
	r: u64 = 0
	for shift := uint(63); ; shift -= 1 {
		r = (r << 1) | ((num >> shift) & 1)
		if r >= den {
			r -= den
			q |= (u64(1) << shift)
		}
		if shift == 0 { break }
	}
	return q
}

// Exact bit-by-bit unsigned 128-bit floor division (zero `/` token).
fr_div_u128 :: proc "contextless" (num, den: u128) -> u128 {
	if den == 0 || num < den { return 0 }
	q: u128 = 0
	r: u128 = 0
	for shift := uint(127); ; shift -= 1 {
		r = (r << 1) | ((num >> shift) & 1)
		if r >= den {
			r -= den
			q |= (u128(1) << shift)
		}
		if shift == 0 { break }
	}
	return q
}

// Exact signed i128 round-to-nearest division by positive den (zero `/` token).
fr_round_div_i128 :: proc "contextless" (num, den: i128) -> i64 {
	if den <= 1 { return i64(num) }
	half := u128(den) >> 1
	uden := u128(den)
	if num >= 0 {
		return i64(fr_div_u128(u128(num) + half, uden))
	}
	return -i64(fr_div_u128(u128(-num) + half, uden))
}

// Exact integer square root of u128 using bit-by-bit restoring algorithm (zero `/`).
fr_isqrt_u128 :: proc "contextless" (n: u128) -> u128 {
	if n == 0 { return 0 }
	res: u128 = 0
	bit: u128 = u128(1) << 126
	for bit > n {
		bit >>= 2
	}
	rem := n
	for bit != 0 {
		if rem >= res + bit {
			rem -= res + bit
			res = (res >> 1) + bit
		} else {
			res >>= 1
		}
		bit >>= 2
	}
	return res
}

fr_permille :: #force_inline proc "contextless" (num, den: u64) -> u32 {
	if den == 0 { return 0 }
	return u32(fr_div_u64(num * 1000, den))
}

fr_ppm :: #force_inline proc "contextless" (num, den: u64) -> u32 {
	if den == 0 { return 0 }
	return u32(fr_div_u64(num * 1_000_000, den))
}

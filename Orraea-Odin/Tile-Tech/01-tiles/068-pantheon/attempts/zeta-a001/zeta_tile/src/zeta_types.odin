package zeta_tile

import "base:intrinsics"

ODD_PRIMES_64 :: [64]u64{
	3, 5, 7, 11, 13, 17, 19, 23,
	29, 31, 37, 41, 43, 47, 53, 59,
	61, 67, 71, 73, 79, 83, 89, 97,
	101, 103, 107, 109, 113, 127, 131, 137,
	139, 149, 151, 157, 163, 167, 173, 179,
	181, 191, 193, 197, 199, 211, 223, 227,
	229, 233, 239, 241, 251, 257, 263, 269,
	271, 277, 281, 283, 293, 307, 311, 313,
}

VAL_PRIMES_16 :: [16]u64{
	2, 3, 5, 7, 11, 13, 17, 19,
	23, 29, 31, 37, 41, 43, 47, 53,
}

// 16 B bit-sliced quadratic character fingerprint over ODD_PRIMES_64:
// bit i == 1 in zero_mask  => chi_{p_i}(n) == 0
// bit i == 1 in neg_mask   => chi_{p_i}(n) == -1 (always disjoint from zero_mask)
// both bits 0              => chi_{p_i}(n) == +1
Char_FP_16 :: struct {
	neg_mask:  u64,
	zero_mask: u64,
}

// 32 B bounded valuation vector over VAL_PRIMES_16 with explicit cofactor & saturation mask.
Val_Vec_32 :: struct {
	exps:     [16]u8,
	cofactor: u64,
	sat_mask: u16,
	_pad:     [6]u8,
}

// 64 B aligned summary receipt for PANTHEON / Ocelli handoff (proposed / HOLD).
Zeta_Receipt_64 :: struct #align(64) {
	chi:          Char_FP_16,
	cofactor:     u64,
	sat_mask:     u16,
	chi_complete: u8,
	val_complete: u8,
	gf2_rank:     u8,
	status_flags: u8, // bit0: bareiss_ok, bit1: bareiss_overflow, bit2: wedge2_nonzero, bit3: cofactor_overflow
	vp_max_minor: i16,
	det_lo:       i64,
	max_minor_lo: u64,
	reserved:     u64,
}

#assert(size_of(Char_FP_16) == 16)
#assert(size_of(Val_Vec_32) == 32)
#assert(size_of(Zeta_Receipt_64) == 64)
#assert(align_of(Zeta_Receipt_64) == 64)

// Exact binary restoring unsigned 128-bit division/modulo (zero hardware div/rem instructions).
// Safe for all 0 < d <= max(u128). Returns (0, 0) if d == 0.
divmod_u128 :: proc "contextless" (n, d: u128) -> (q, r: u128) {
	if d == 0 {
		return 0, 0
	}
	if n < d {
		return 0, n
	}
	top := 127 - int(intrinsics.count_leading_zeros(n))
	rem: u128 = 0
	quo: u128 = 0
	for i := top; i >= 0; i -= 1 {
		carry := (rem >> 127) != 0
		bit := (n >> uint(i)) & 1
		rem = (rem << 1) | bit
		if carry || rem >= d {
			rem -= d
			quo |= (u128(1) << uint(i))
		}
	}
	return quo, rem
}

divmod_u64 :: proc "contextless" (n, d: u64) -> (q, r: u64) {
	if d == 0 {
		return 0, 0
	}
	if n < d {
		return 0, n
	}
	top := 63 - int(intrinsics.count_leading_zeros(n))
	rem: u64 = 0
	quo: u64 = 0
	for i := top; i >= 0; i -= 1 {
		carry := (rem >> 63) != 0
		bit := (n >> uint(i)) & 1
		rem = (rem << 1) | bit
		if carry || rem >= d {
			rem -= d
			quo |= (u64(1) << uint(i))
		}
	}
	return quo, rem
}

abs_i128 :: proc "contextless" (x: i128) -> u128 {
	if x < 0 {
		return u128(-(x + 1)) + 1
	}
	return u128(x)
}

neg_u128_to_i128 :: proc "contextless" (mag: u128, negative: bool) -> (res: i128, ok: bool) {
	sign_bit: u128 = u128(1) << 127
	if negative {
		if mag > sign_bit {
			return 0, false
		}
		if mag == sign_bit {
			return min(i128), true
		}
		return -i128(mag), true
	}
	if mag >= sign_bit {
		return 0, false
	}
	return i128(mag), true
}

mul_checked_u64 :: proc "contextless" (a, b: u64) -> (res: u64, ok: bool) {
	if a == 0 || b == 0 {
		return 0, true
	}
	p := u128(a) * u128(b)
	if p > u128(max(u64)) {
		return 0, false
	}
	return u64(p), true
}

mul_checked_i128 :: proc "contextless" (a, b: i128) -> (res: i128, ok: bool) {
	if a == 0 || b == 0 {
		return 0, true
	}
	negative := (a < 0) != (b < 0)
	ua := abs_i128(a)
	ub := abs_i128(b)
	limit: u128 = (u128(1) << 127) if negative else ((u128(1) << 127) - 1)
	max_b, _ := divmod_u128(limit, ua)
	if ub > max_b {
		return 0, false
	}
	return neg_u128_to_i128(ua * ub, negative)
}

sub_checked_i128 :: proc "contextless" (a, b: i128) -> (res: i128, ok: bool) {
	if b > 0 && a < min(i128) + b {
		return 0, false
	}
	if b < 0 && a > max(i128) + b {
		return 0, false
	}
	return a - b, true
}

div_exact_i128 :: proc "contextless" (num, den: i128) -> (res: i128, ok: bool, zero_den: bool) {
	if den == 0 {
		return 0, false, true
	}
	if num == min(i128) && den == -1 {
		return 0, false, false
	}
	if num == 0 {
		return 0, true, false
	}
	negative := (num < 0) != (den < 0)
	q, r := divmod_u128(abs_i128(num), abs_i128(den))
	if r != 0 {
		return 0, false, false
	}
	val, vok := neg_u128_to_i128(q, negative)
	return val, vok, false
}

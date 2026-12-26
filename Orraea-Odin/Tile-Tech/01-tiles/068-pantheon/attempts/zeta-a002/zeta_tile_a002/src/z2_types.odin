package zeta_tile_a002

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

// 16 B bit-sliced quadratic character fingerprint over ODD_PRIMES_64.
Char_FP_16 :: struct {
	neg_mask:  u64,
	zero_mask: u64,
}

// 32 B bounded valuation vector over VAL_PRIMES_16 with exact residual cofactor.
Val_Vec_32 :: struct {
	exps:     [16]u8,
	cofactor: u64,
	sat_mask: u16,
	_pad:     [6]u8,
}

// 64 B aligned summary receipt for PANTHEON handoff (proposed / HOLD).
Zeta_Receipt_64 :: struct #align(64) {
	chi:          Char_FP_16,
	cofactor:     u64,
	sat_mask:     u16,
	chi_complete: u8,
	val_complete: u8,
	gf2_rank:     u8,
	status_flags: u8, // bit0: bareiss_ok, bit1: bareiss_ov, bit2: wedge2_nonzero, bit3: cof_ov, bit4: crt_nonzero
	vp_max_minor: i16,
	det_lo:       i64,
	max_minor_lo: u64,
	reserved:     u64,
}

#assert(size_of(Char_FP_16) == 16)
#assert(size_of(Val_Vec_32) == 32)
#assert(size_of(Zeta_Receipt_64) == 64)
#assert(align_of(Zeta_Receipt_64) == 64)

// Exact Barrett reciprocal parameters for fixed divisor p >= 3.
// magic = floor(2^(64 + shift) / p) where 2^shift < p <= 2^(shift + 1).
Barrett_Param :: struct {
	p:     u64,
	magic: u64,
	shift: u8,
}

// Exact Granlund-Montgomery multiplicative inverse for odd p >= 3.
// p | n  iff  (n * inv) <= max_q  (wrapping u64 multiply).
Exact_Div_Param :: struct {
	p:     u64,
	inv:   u64,
	max_q: u64,
}

// Montgomery REDC parameters with radix R = 2^32 for odd p in [3..2^31-1].
Mont_Param :: struct {
	p:         u32,
	p_inv_neg: u32,
	r_mod_p:   u32,
	r2_mod_p:  u32,
}

// Exact binary restoring unsigned 128-bit divmod (zero hardware div or rem).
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

barrett_make :: proc "contextless" (p: u64) -> Barrett_Param {
	// Valid for 3 <= p <= (1 << 32)
	l := 63 - int(intrinsics.count_leading_zeros(p - 1))
	num := u128(1) << uint(64 + l)
	qm, _ := divmod_u128(num, u128(p))
	return Barrett_Param{
		p     = p,
		magic = u64(qm),
		shift = u8(l),
	}
}

barrett_divmod_u64 :: #force_inline proc "contextless" (n: u64, bp: Barrett_Param) -> (q, r: u64) {
	hi := u64((u128(n) * u128(bp.magic)) >> 64)
	q = hi >> uint(bp.shift)
	r = n - q * bp.p
	if r >= bp.p {
		q += 1
		r -= bp.p
	}
	return q, r
}

barrett_mod_u64 :: #force_inline proc "contextless" (n: u64, bp: Barrett_Param) -> u64 {
	_, r := barrett_divmod_u64(n, bp)
	return r
}

// Compute odd prime multiplicative inverse modulo 2^64 via 6 Newton-Raphson steps (zero div).
exact_div_make :: proc "contextless" (p: u64) -> Exact_Div_Param {
	inv: u64 = 1
	for i := 0; i < 6; i += 1 {
		inv = inv * (2 - p * inv)
	}
	mq, _ := divmod_u64(max(u64), p)
	return Exact_Div_Param{p = p, inv = inv, max_q = mq}
}

exact_div_u64 :: #force_inline proc "contextless" (n: u64, ep: Exact_Div_Param) -> (q: u64, divisible: bool) {
	q = n * ep.inv
	return q, q <= ep.max_q
}

mont_make :: proc "contextless" (p: u32) -> Mont_Param {
	inv: u32 = 1
	for i := 0; i < 5; i += 1 {
		inv = inv * (2 - p * inv)
	}
	_, rm := divmod_u64(u64(1) << 32, u64(p))
	_, r2 := divmod_u64(rm * rm, u64(p))
	return Mont_Param{
		p         = p,
		p_inv_neg = 0 - inv,
		r_mod_p   = u32(rm),
		r2_mod_p  = u32(r2),
	}
}

mont_redc :: #force_inline proc "contextless" (t: u64, mp: Mont_Param) -> u32 {
	m := u32(t) * mp.p_inv_neg
	u := u32((t + u64(m) * u64(mp.p)) >> 32)
	if u >= mp.p {
		u -= mp.p
	}
	return u
}

mont_mul :: #force_inline proc "contextless" (a, b: u32, mp: Mont_Param) -> u32 {
	return mont_redc(u64(a) * u64(b), mp)
}

abs_i128 :: #force_inline proc "contextless" (x: i128) -> u128 {
	if x < 0 {
		return u128(-(x + 1)) + 1
	}
	return u128(x)
}

neg_u128_to_i128 :: #force_inline proc "contextless" (mag: u128, negative: bool) -> (res: i128, ok: bool) {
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

mul_checked_u64 :: #force_inline proc "contextless" (a, b: u64) -> (res: u64, ok: bool) {
	if a == 0 || b == 0 {
		return 0, true
	}
	p := u128(a) * u128(b)
	if p > u128(max(u64)) {
		return 0, false
	}
	return u64(p), true
}

// Fast-path checked i128 multiply: any two i64 operands satisfy |a*b| <= 2^126 < 2^127-1,
// avoiding divmod_u128 completely on the common path!
mul_checked_i128 :: #force_inline proc "contextless" (a, b: i128) -> (res: i128, ok: bool) {
	lo := i128(min(i64))
	hi := i128(max(i64))
	if a >= lo && a <= hi && b >= lo && b <= hi {
		return a * b, true
	}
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

// Reference slow checked i128 multiply (a001 style) retained for Z07/Z10 comparison.
mul_checked_i128_a001 :: proc "contextless" (a, b: i128) -> (res: i128, ok: bool) {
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

sub_checked_i128 :: #force_inline proc "contextless" (a, b: i128) -> (res: i128, ok: bool) {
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
	if den == 1 {
		return num, true, false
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

// Conventional non-homomorphic SplitMix64 reference.
splitmix64 :: #force_inline proc "contextless" (x: u64) -> u64 {
	z := x + 0x9E3779B97F4A7C15
	z = (z ~ (z >> 30)) * 0xBF58476D1CE4E5B9
	z = (z ~ (z >> 27)) * 0x94D049BB133111EB
	return z ~ (z >> 31)
}

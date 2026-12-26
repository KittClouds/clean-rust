package ntt

import "base:intrinsics"
import "core:simd"

// ---- P1 = 2^64 - 2^32 + 1, generator 7 ----
P1 :: u64(0xFFFF_FFFF_0000_0001)
HALF_P1 :: u64(0x7FFF_FFFF_8000_0000)
OMEGA1_32 :: u64(0x1856_29DC_DA58_878C) // order 2^32

// Conditional corrections below are written without branches: on random data a branch here is a coin toss,
// and mispredicting it costs more than the whole multiplication.

// Any 128-bit value to [0, P1), from 2^64 = 2^32 - 1 and 2^96 = -1.
// The low word needs no reduction of its own. The first term is any 64-bit value, the second is at most
// (2^32 - 1)^2 = 2^64 - 2^33 + 1, so their sum less P1 is at most P1 - 2 and one correction is always enough.
p1_reduce :: #force_inline proc "contextless" (x: u128) -> u64 {
	lo, hi := u64(x), u64(x >> 64)
	mid, top := hi & 0xFFFF_FFFF, hi >> 32
	return p1_add(p1_sub(lo, top), (mid << 32) - mid)
}

p1_mul :: #force_inline proc "contextless" (a, b: u64) -> u64 { return p1_reduce(u128(a) * u128(b)) }

// a and b in [0, P1). Going below zero means adding P1, which is the same as taking away 2^64 - P1 = 2^32 - 1.
p1_add :: #force_inline proc "contextless" (a, b: u64) -> u64 {
	short := P1 - b
	return a - short - ((0 - u64(a < short)) >> 32)
}

p1_sub :: #force_inline proc "contextless" (a, b: u64) -> u64 { return a - b - ((0 - u64(a < b)) >> 32) }

p1_canon :: #force_inline proc "contextless" (x: u64) -> u64 { return x - P1 if x >= P1 else x }

p1_pow :: proc "contextless" (base, exponent: u64) -> u64 {
	r, b := u64(1), p1_canon(base)
	for e := exponent; e != 0; e >>= 1 {
		if e & 1 == 1 { r = p1_mul(r, b) }
		b = p1_mul(b, b)
	}
	return r
}

p1_inv :: proc "contextless" (x: u64) -> u64 { return p1_pow(x, P1 - 2) } // 0 for 0

// 1/2^logn, for logn up to 32
p1_inv_n :: proc "contextless" (logn: uint) -> u64 { return P1 - ((P1 - 1) >> logn) }

p1_to_signed :: #force_inline proc "contextless" (r: u64) -> i64 { return i64(r - P1) if r > HALF_P1 else i64(r) }

// ---- P2 = 2^64 - 2^34 + 1, generator 10, Montgomery with R = 2^64 ----
P2 :: u64(0xFFFF_FFFC_0000_0001)
OMEGA2_32 :: u64(0x805F_F231_93E9_A2A6) // order 2^32
P2_NINV64 :: u64(0xFFFF_FFFB_FFFF_FFFF) // -1/P2 mod 2^64
R_MOD_P2 :: u64(0x0000_0003_FFFF_FFFF)
R2_MOD_P2 :: u64(0x0000_0037_FFFF_FFF1)
INV_P1_MOD_P2 :: u64(0xFFFF_FFFB_AAAA_AAAD)
INV_P1_MOD_P2_MONT :: u64(0xAAAA_AAA8_5555_5556)

// x/2^64 mod P2 for x < P2 * 2^64. Subtracts the multiple of P2 that shares x's low word, so no carry can be lost.
p2_mont_red :: #force_inline proc "contextless" (x: u128) -> u64 {
	m := 0 - u64(x) * P2_NINV64
	return p2_sub(u64(x >> 64), u64((u128(m) * u128(P2)) >> 64))
}

p2_mont_mul :: #force_inline proc "contextless" (a, b: u64) -> u64 { return p2_mont_red(u128(a) * u128(b)) }
p2_to_mont :: proc "contextless" (a: u64) -> u64 { return p2_mont_mul(a, R2_MOD_P2) }

p2_add :: #force_inline proc "contextless" (a, b: u64) -> u64 {
	short := P2 - b
	return a - short - ((0 - u64(a < short)) >> 30)
}

p2_sub :: #force_inline proc "contextless" (a, b: u64) -> u64 { return a - b - ((0 - u64(a < b)) >> 30) }

p2_inv_n :: proc "contextless" (logn: uint) -> u64 { return P2 - ((P2 - 1) >> logn) }

// ---- both primes ----
P1P2 :: u128(P1) * u128(P2)
HALF_P1P2 :: P1P2 >> 1

// The one integer in [-HALF_P1P2, HALF_P1P2] with these residues.
garner_signed :: #force_inline proc "contextless" (r1, r2: u64) -> i128 {
	r1_mod_p2 := r1 - P2 if r1 >= P2 else r1
	t := p2_mont_mul(p2_sub(r2, r1_mod_p2), INV_P1_MOD_P2_MONT)
	v := u128(r1) + u128(P1) * u128(t)
	return i128(v - P1P2) if v > HALF_P1P2 else i128(v)
}

// Fails closed when |v| >= p instead of wrapping.
admit_signed :: proc "contextless" (v: i128, p: u64) -> (residue: u64, ok: bool) {
	if v >= i128(p) || v <= -i128(p) { return 0, false }
	return u64(v + i128(p)) if v < 0 else u64(v), true
}

// Every i64 is in range for both primes.
@(private)
from_i64 :: #force_inline proc "contextless" (v: i64, p: u64) -> u64 { return u64(v) + p if v < 0 else u64(v) }

// ---- Q = 12289 = 3 * 2^12 + 1, 16-bit words ----
Q :: u32(12289)
Q_NINV16 :: u32(12287) // -1/Q mod 2^16
R2_Q16 :: u32(10952) // 2^32 mod Q
PSI128_Q :: u32(12149) // order 128
PSI128_Q_INV :: u32(790)
INV64_Q :: u16(12097)
INV64_Q_HP :: u16(64512)

// x/2^16 mod Q in [0, Q), for x < Q * 2^16
q_mont_red :: #force_inline proc "contextless" (x: u32) -> u32 {
	r := (x + ((x * Q_NINV16) & 0xFFFF) * Q) >> 16
	return r - Q if r >= Q else r
}

q_mul :: proc "contextless" (a, b: u32) -> u32 { return q_mont_red(q_mont_red(a * b) * R2_Q16) }

// floor(w * 2^16 / Q), found from the remainder: w*2^16 - r is an exact multiple of Q.
q_harvey_scale :: proc "contextless" (w: u32) -> u16 { return u16(q_mont_red(w * R2_Q16) * Q_NINV16) }

// x*w mod Q in [0, 2Q), for any 16-bit x and w < Q
q_harvey_mul :: #force_inline proc "contextless" (x, w, w_scaled: u16) -> u16 {
	est := u16((u32(x) * u32(w_scaled)) >> 16)
	return x * w - est * u16(Q)
}

// ---- four values at a time; P is P1, or P2 with b in Montgomery form ----

Lanes :: #simd[4]u64

@(private)
lanes_load :: #force_inline proc "contextless" (s: []u64) -> Lanes { return intrinsics.unaligned_load((^Lanes)(raw_data(s[:4]))) }
@(private)
lanes_store :: #force_inline proc "contextless" (s: []u64, v: Lanes) { intrinsics.unaligned_store((^Lanes)(raw_data(s[:4])), v) }

// Entry i of vector k becomes entry k of vector i. Its own inverse.
@(private)
lanes_transpose :: #force_inline proc "contextless" (a, b, c, d: Lanes) -> (Lanes, Lanes, Lanes, Lanes) {
	s, t := simd.shuffle(a, b, 0, 4, 2, 6), simd.shuffle(a, b, 1, 5, 3, 7)
	u, v := simd.shuffle(c, d, 0, 4, 2, 6), simd.shuffle(c, d, 1, 5, 3, 7)
	return simd.shuffle(s, u, 0, 1, 4, 5), simd.shuffle(t, v, 0, 1, 4, 5), simd.shuffle(s, u, 2, 3, 6, 7), simd.shuffle(t, v, 2, 3, 6, 7)
}

// Four blocks of four, seen as one vector per position in the block.
@(private)
lanes_load_blocks :: #force_inline proc "contextless" (s: []u64) -> (Lanes, Lanes, Lanes, Lanes) {
	x := s[:16]
	return lanes_transpose(lanes_load(x), lanes_load(x[4:]), lanes_load(x[8:]), lanes_load(x[12:]))
}
@(private)
lanes_store_blocks :: #force_inline proc "contextless" (s: []u64, a, b, c, d: Lanes) {
	x := s[:16]
	p, q, r, t := lanes_transpose(a, b, c, d)
	lanes_store(x, p)
	lanes_store(x[4:], q)
	lanes_store(x[8:], r)
	lanes_store(x[12:], t)
}

// 2^64 - P where a < b, else 0
@(private)
lanes_borrow :: #force_inline proc "contextless" (a, b: Lanes, $P: u64) -> Lanes {
	return simd.shr(transmute(Lanes)simd.lanes_lt(a, b), Lanes(32 when P == P1 else 30))
}
lanes_add :: #force_inline proc "contextless" (a, b: Lanes, $P: u64) -> Lanes {
	short := Lanes(P) - b
	return a - short - lanes_borrow(a, short, P)
}
lanes_sub :: #force_inline proc "contextless" (a, b: Lanes, $P: u64) -> Lanes { return a - b - lanes_borrow(a, b, P) }

lanes_mul :: #force_inline proc "contextless" (a, b: Lanes, $P: u64) -> Lanes {
	LOW :: Lanes(0xFFFF_FFFF)
	HALF :: Lanes(32)
	a0, a1, b0, b1 := a & LOW, simd.shr(a, HALF), b & LOW, simd.shr(b, HALF)
	low := a0 * b0
	t := a1 * b0 + simd.shr(low, HALF)
	u := a0 * b1 + (t & LOW)
	hi := a1 * b1 + simd.shr(t, HALF) + simd.shr(u, HALF)
	lo := simd.shl(u, HALF) | (low & LOW)
	when P == P1 {
		mid := hi & LOW
		return lanes_add(lanes_sub(lo, simd.shr(hi, HALF), P1), simd.shl(mid, HALF) - mid, P1)
	} else {
		// m = lo / P2 modulo 2^64, then the high word of m * P2 = m * 2^64 - m * 2^34 + m. A mask is -1.
		m := lo + simd.shl(lo, Lanes(34))
		top := simd.shr(m, Lanes(30)) + transmute(Lanes)simd.lanes_lt(simd.shl(m, Lanes(34)), m)
		return lanes_sub(hi, m - top + transmute(Lanes)simd.lanes_ne(lo, Lanes(0)), P2)
	}
}

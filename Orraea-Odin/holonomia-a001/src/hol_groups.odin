package holonomia_a001

// HOLONOMIA-A001 Module 1: Exact Finite Gauge Groups (Abelian Z_256 and Non-Abelian Quaternion Q_8).
//   - Z_256: exact byte group (u8 addition mod 256, inverse = -x mod 256).
//   - Q_8  = { +1, -1, +i, -i, +j, -j, +k, -k } encoded as u8 in 0..7:
//       0:+1, 1:-1, 2:+i, 3:-i, 4:+j, 5:-j, 6:+k, 7:-k
//     Exact 8x8 Cayley multiplication table, exact inverses, and 5 exact conjugacy classes:
//       0:{+1}, 1:{-1}, 2:{+i,-i}, 3:{+j,-j}, 4:{+k,-k}.
// Zero floats, zero heap allocations, zero `do` statements.

HOLO_N    :: 32
HOLO_MASK :: 31

// ---- Abelian Z_256 Operations ----

z256_mul :: #force_inline proc "contextless" (a, b: u8) -> u8 {
	return a + b // wrapping u8 addition mod 256
}

z256_inv :: #force_inline proc "contextless" (a: u8) -> u8 {
	return 0 - a // wrapping u8 negation mod 256
}

z256_div :: #force_inline proc "contextless" (a, b: u8) -> u8 {
	return a - b
}

// ---- Non-Abelian Quaternion Group Q_8 ----

Q8_P1 :: u8(0) // +1
Q8_M1 :: u8(1) // -1
Q8_PI :: u8(2) // +i
Q8_MI :: u8(3) // -i
Q8_PJ :: u8(4) // +j
Q8_MJ :: u8(5) // -j
Q8_PK :: u8(6) // +k
Q8_MK :: u8(7) // -k

// Exact Q_8 Cayley table: Q8_MUL_TABLE[a][b] = a * b
// Basis rules: i^2 = j^2 = k^2 = -1; i*j = +k, j*i = -k; j*k = +i, k*j = -i; k*i = +j, i*k = -j.
@(rodata)
Q8_MUL_TABLE := [8][8]u8{
	// +1     -1     +i     -i     +j     -j     +k     -k
	{Q8_P1, Q8_M1, Q8_PI, Q8_MI, Q8_PJ, Q8_MJ, Q8_PK, Q8_MK}, // +1
	{Q8_M1, Q8_P1, Q8_MI, Q8_PI, Q8_MJ, Q8_PJ, Q8_MK, Q8_PK}, // -1
	{Q8_PI, Q8_MI, Q8_M1, Q8_P1, Q8_PK, Q8_MK, Q8_MJ, Q8_PJ}, // +i
	{Q8_MI, Q8_PI, Q8_P1, Q8_M1, Q8_MK, Q8_PK, Q8_PJ, Q8_MJ}, // -i
	{Q8_PJ, Q8_MJ, Q8_MK, Q8_PK, Q8_M1, Q8_P1, Q8_PI, Q8_MI}, // +j
	{Q8_MJ, Q8_PJ, Q8_PK, Q8_MK, Q8_P1, Q8_M1, Q8_MI, Q8_PI}, // -j
	{Q8_PK, Q8_MK, Q8_PJ, Q8_MJ, Q8_MI, Q8_PI, Q8_M1, Q8_P1}, // +k
	{Q8_MK, Q8_PK, Q8_MJ, Q8_PJ, Q8_PI, Q8_MI, Q8_P1, Q8_M1}, // -k
}

@(rodata)
Q8_INV_TABLE := [8]u8{Q8_P1, Q8_M1, Q8_MI, Q8_PI, Q8_MJ, Q8_PJ, Q8_MK, Q8_PK}

@(rodata)
Q8_CONJ_CLASS_TABLE := [8]u8{0, 1, 2, 2, 3, 3, 4, 4}

q8_mul :: #force_inline proc "contextless" (a, b: u8) -> u8 {
	return Q8_MUL_TABLE[a & 7][b & 7]
}

q8_inv :: #force_inline proc "contextless" (a: u8) -> u8 {
	return Q8_INV_TABLE[a & 7]
}

q8_conj_class :: #force_inline proc "contextless" (a: u8) -> u8 {
	return Q8_CONJ_CLASS_TABLE[a & 7]
}

holo_rng_next :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x ~= x >> 12
	x ~= x << 25
	x ~= x >> 27
	s^ = x
	return x * 2685821657736338717
}

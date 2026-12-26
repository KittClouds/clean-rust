package yggdrasil

// MORPH: maps that keep every depth.

// Bit i of the result depends only on bits 0..i of x, with bit i itself always kept: a bijection and an isometry.
tri_forward :: #force_inline proc(x: u64, w: int) -> u64 { return (x ~ (x << 1) ~ (x << 3)) & low_mask(w) }

// Lowest bit first: by the time bit i is needed, every bit it was mixed with is known.
tri_inverse :: proc(y: u64, w: int) -> (x: u64) {
	for i in 0..<uint(w) { x |= (y ~ (x << 1) ~ (x << 3)) & (u64(1) << i) }
	return x
}

// The same inverse in 6 steps. As a polynomial in the shift s, the map is f = 1 + s + s^3 over GF(2), where squaring
// only doubles exponents: f^2 = 1 + s^2 + s^6, and so on. f^64 = 1 + s^64 + s^192 leaves 64 bits alone, so
// the inverse is f^63 = f * f^2 * f^4 * f^8 * f^16 * f^32.
tri_inverse_fast :: #force_inline proc(y: u64, w: int) -> (x: u64) {
	x = y
	for i in uint(0)..<6 { x ~= x << (1 << i) ~ x << (3 << i) }
	return x & low_mask(w)
}

// Exchanges the depth-k balls p and q and leaves everything else alone. This keeps all depths only when the two
// are siblings, that is, when they differ in their last bit alone.
ball_swap :: proc(x: u64, k: int, p, q: u64) -> u64 {
	at := x & low_mask(k)
	return x ~ (p ~ q) if at == p || at == q else x
}

are_siblings :: proc(k: int, p, q: u64) -> bool { return k >= 1 && k <= 64 && p ~ q == u64(1) << uint(k - 1) }

op_tri :: proc(c: ^Ygg_Chain, x: u64, w: int, inverse := false) -> Ygg_Receipt_64 {
	if !in_width(x, w) { return refuse(c, .MORPH) }
	return exact(c, .MORPH, tri_inverse_fast(x, w) if inverse else tri_forward(x, w))
}

op_sibling_swap :: proc(c: ^Ygg_Chain, x: u64, k: int, p, q: u64) -> Ygg_Receipt_64 {
	if !are_siblings(k, p, q) || (p | q) & ~low_mask(k) != 0 { return refuse(c, .MORPH) }
	return exact(c, .MORPH, ball_swap(x, k, p, q))
}

// ERGOD: the Klimov-Shamir map. For every k it walks through all 2^k residues once before it repeats, so it visits
// every ball equally often. It is a clock for even coverage. It is predictable and must never serve as a random
// generator or for keys.
ergod_step :: #force_inline proc(x: u64, k: int) -> u64 { return (x + ((x * x) | 5)) & low_mask(k) }

op_ergod :: proc(c: ^Ygg_Chain, x: u64, k: int) -> Ygg_Receipt_64 {
	if !in_width(x, k) { return refuse(c, .ERGOD) }
	return exact(c, .ERGOD, ergod_step(x, k), 0, 0, FLAG_NON_CRYPTO)
}

// HENSEL: Newton steps modulo 2^64. Each step doubles the number of correct low bits: 1, 2, 4, 8, 16, 32, 64.
inv64 :: proc(m: u64) -> (x: u64, ok: bool) {
	if m & 1 == 0 { return 0, false }
	x = 1
	for _ in 0..<6 { x *= 2 - m * x }
	return x, true
}

// Finds y with a*y*y = 1 and returns a*y. The error is even, so halving it is a shift and no inverse is needed.
// Correct low bits of a*y*y: 3, 4, 6, 10, 18, 34, 66. Of the four square roots, exactly one is 1 modulo 4
// and below 2^63; that one is returned. The error is always a multiple of 8, so y changes by multiples of 4 and stays
// 1 modulo 4, and so does a*y: only the top bit is left to clear.
sqrt64 :: proc(a: u64) -> (x: u64, ok: bool) {
	if a & 7 != 1 { return 0, false }
	y := u64(1)
	for _ in 0..<6 { y -= y * ((a * y * y - 1) >> 1) }
	return (a * y) & low_mask(63), true
}

op_inv64 :: proc(c: ^Ygg_Chain, m: u64) -> Ygg_Receipt_64 {
	x, ok := inv64(m)
	return exact(c, .HENSEL, x, 0, 6) if ok else refuse(c, .HENSEL)
}

op_sqrt64 :: proc(c: ^Ygg_Chain, a: u64) -> Ygg_Receipt_64 {
	x, ok := sqrt64(a)
	return exact(c, .HENSEL, x, 0, 6) if ok else refuse(c, .HENSEL)
}

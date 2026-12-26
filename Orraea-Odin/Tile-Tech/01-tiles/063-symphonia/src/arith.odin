package symphonia

// Fixed-width integer helpers. No floats, no '/' or '%' anywhere in this package; the build also scans the
// compiled code for divide instructions.

Status :: enum u8 {
	OK = 0,
	REFUSED_CAPACITY,     // a fixed table or width would be exceeded
	REFUSED_OVERFLOW,     // arithmetic would leave the checked range
	REFUSED_INPUT,        // malformed or out-of-contract input
	REFUSED_UNSAFE,       // the operation would void a safety contract
	REFUSED_BUDGET,       // the work budget ran out before a decision
	REFUSED_INCOMPATIBLE, // no time satisfies the request
	UNRESOLVED,           // not enough evidence, or evidence that cannot separate the candidates
}

Rng :: struct { s: u64 }

rng_make :: proc "contextless" (seed: u64) -> Rng { return Rng{seed * 0x9E37_79B9_7F4A_7C15 + 0xBF58_476D_1CE4_E5B9} }

rng_u64 :: #force_inline proc "contextless" (r: ^Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

// Uniform-enough value in [0, n) by multiply-high; n = 0 gives 0.
rng_below :: #force_inline proc "contextless" (r: ^Rng, n: int) -> int {
	return int(((rng_u64(r) >> 32) * u64(n)) >> 32)
}

// Rounds to nearest, ties away from zero, so round_shift(-z) == -round_shift(z).
round_shift :: #force_inline proc "contextless" (z: i32, s: u32) -> i32 {
	half := (i32(1) << s) >> 1
	m := z >> 31
	return ((((z ~ m) - m) + half) >> s ~ m) - m
}

bit_len :: #force_inline proc "contextless" (v: u32) -> u32 {
	n, x := u32(0), v
	if x >= 1 << 16 { n += 16; x >>= 16 }
	if x >= 1 << 8 { n += 8; x >>= 8 }
	if x >= 1 << 4 { n += 4; x >>= 4 }
	if x >= 1 << 2 { n += 2; x >>= 2 }
	if x >= 2 { n += 1; x >>= 1 }
	return n + x
}

bit_len64 :: #force_inline proc "contextless" (v: u64) -> u32 { return 32 + bit_len(u32(v >> 32)) if v >> 32 != 0 else bit_len(u32(v)) }

pop64 :: #force_inline proc "contextless" (v: u64) -> int {
	x := v - ((v >> 1) & 0x5555_5555_5555_5555)
	x = (x & 0x3333_3333_3333_3333) + ((x >> 2) & 0x3333_3333_3333_3333)
	x = (x + (x >> 4)) & 0x0F0F_0F0F_0F0F_0F0F
	return int((x * 0x0101_0101_0101_0101) >> 56)
}

// Restoring shift-subtract division: 64 fixed rounds. Compile-time paths only, never per tick.
soft_divmod :: proc "contextless" (a, b: u64) -> (q, r: u64) {
	if b == 0 { return 0, a }
	for i := 63; i >= 0; i -= 1 {
		carry := r >> 63
		r = (r << 1) | ((a >> uint(i)) & 1)
		if carry != 0 || r >= b { r -= b; q |= u64(1) << uint(i) }
	}
	return q, r
}

gcd :: proc "contextless" (x, y: u64) -> u64 {
	a, b := x, y
	if a == 0 { return b }
	if b == 0 { return a }
	k: uint = 0
	for (a | b) & 1 == 0 { a >>= 1; b >>= 1; k += 1 }
	for a & 1 == 0 { a >>= 1 }
	for b != 0 {
		for b & 1 == 0 { b >>= 1 }
		if a > b { a, b = b, a }
		b -= a
	}
	return a << k
}

mul_checked :: proc "contextless" (a, b, cap: u64) -> (v: u64, ok: bool) {
	p := u128(a) * u128(b)
	if p > u128(cap) { return 0, false }
	return u64(p), true
}

// (a*b) mod m by doubling; needs m < 2^63.
mul_mod :: proc "contextless" (x, y, m: u64) -> (r: u64) {
	_, a := soft_divmod(x, m)
	b := y
	for b != 0 {
		if b & 1 != 0 { r += a; if r >= m { r -= m } }
		a += a
		if a >= m { a -= m }
		b >>= 1
	}
	return r
}

crc8 :: proc "contextless" (data: []u8) -> (c: u8) {
	c = 0x5A
	for b in data {
		c ~= b
		for _ in 0..<8 { c = (c << 1) ~ (0x2F if c & 0x80 != 0 else 0) }
	}
	return c
}

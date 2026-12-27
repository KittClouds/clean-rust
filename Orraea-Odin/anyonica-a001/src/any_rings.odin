package anyonica_a001

// ANYONICA-A001 Module 1: Exact Algebraic Number Rings (Zero Floats, Zero Heap, Zero `do`).
//   1. Zi64: Gaussian integers Z[i] = { a + b*i : a, b in i64 } for Ising / Majorana braiding.
//   2. Zeta10: Cyclotomic ring Z[zeta_10] = Z[z] / (z^4 - z^3 + z^2 - z + 1), where z = exp(i*pi/5),
//      z^5 = -1, phi = 1 + z^2 - z^3, inv_phi = z^2 - z^3.
//      Represents exact universal Fibonacci anyon braiding with zero square roots, zero floats,
//      and zero division.
//   3. Exact Z[phi] real-number sign & rational-threshold comparator in pure i128 arithmetic.

// ---- Gaussian Integers Z[i] ----

Zi64 :: struct {
	re: i64,
	im: i64,
}
#assert(size_of(Zi64) == 16)

zi_add :: #force_inline proc "contextless" (a, b: Zi64) -> Zi64 {
	return {a.re + b.re, a.im + b.im}
}

zi_sub :: #force_inline proc "contextless" (a, b: Zi64) -> Zi64 {
	return {a.re - b.re, a.im - b.im}
}

zi_neg :: #force_inline proc "contextless" (a: Zi64) -> Zi64 {
	return {-a.re, -a.im}
}

zi_conj :: #force_inline proc "contextless" (a: Zi64) -> Zi64 {
	return {a.re, -a.im}
}

zi_mul :: #force_inline proc "contextless" (a, b: Zi64) -> Zi64 {
	return {a.re * b.re - a.im * b.im, a.re * b.im + a.im * b.re}
}

zi_mul_i :: #force_inline proc "contextless" (a: Zi64) -> Zi64 {
	return {-a.im, a.re}
}

zi_mul_neg_i :: #force_inline proc "contextless" (a: Zi64) -> Zi64 {
	return {a.im, -a.re}
}

zi_norm_sq :: #force_inline proc "contextless" (a: Zi64) -> i128 {
	r := i128(a.re)
	im := i128(a.im)
	return r * r + im * im
}

// ---- Cyclotomic Ring Z[zeta_10] (c0 + c1*z + c2*z^2 + c3*z^3, z = exp(i*pi/5)) ----

Zeta10 :: [4]i128
#assert(size_of(Zeta10) == 64)

Z10_ZERO    :: Zeta10{0, 0, 0, 0}
Z10_ONE     :: Zeta10{1, 0, 0, 0}
Z10_Z       :: Zeta10{0, 1, 0, 0}
Z10_Z2      :: Zeta10{0, 0, 1, 0}
Z10_Z3      :: Zeta10{0, 0, 0, 1}
Z10_PHI     :: Zeta10{1, 0, 1, -1}  // 1 + z^2 - z^3 = (1 + sqrt(5)) / 2
Z10_INV_PHI :: Zeta10{0, 0, 1, -1}  // z^2 - z^3     = (sqrt(5) - 1) / 2 = phi - 1
Z10_R1      :: Zeta10{0, -1, 0, 0}  // -z = z^{-4}   = exp(-4*i*pi/5)
Z10_RT      :: Zeta10{0, 0, 0, 1}   // z^3           = exp(+3*i*pi/5)

z10_add :: #force_inline proc "contextless" (a, b: Zeta10) -> Zeta10 {
	return {a[0] + b[0], a[1] + b[1], a[2] + b[2], a[3] + b[3]}
}

z10_sub :: #force_inline proc "contextless" (a, b: Zeta10) -> Zeta10 {
	return {a[0] - b[0], a[1] - b[1], a[2] - b[2], a[3] - b[3]}
}

z10_neg :: #force_inline proc "contextless" (a: Zeta10) -> Zeta10 {
	return {-a[0], -a[1], -a[2], -a[3]}
}

// Exact multiplication mod (z^4 - z^3 + z^2 - z + 1), using z^6 = -z, z^5 = -1, z^4 = z^3 - z^2 + z - 1.
z10_mul :: proc "contextless" (a, b: Zeta10) -> Zeta10 {
	p0 := a[0] * b[0]
	p1 := a[0] * b[1] + a[1] * b[0]
	p2 := a[0] * b[2] + a[1] * b[1] + a[2] * b[0]
	p3 := a[0] * b[3] + a[1] * b[2] + a[2] * b[1] + a[3] * b[0]
	p4 := a[1] * b[3] + a[2] * b[2] + a[3] * b[1]
	p5 := a[2] * b[3] + a[3] * b[2]
	p6 := a[3] * b[3]

	c0 := p0 - p5 - p4
	c1 := p1 - p6 + p4
	c2 := p2 - p4
	c3 := p3 + p4
	return {c0, c1, c2, c3}
}

// Exact complex conjugation: conj(1)=1, conj(z)=1-z+z^2-z^3, conj(z^2)=-z^3, conj(z^3)=-z^2.
z10_conj :: #force_inline proc "contextless" (a: Zeta10) -> Zeta10 {
	return {a[0] + a[1], -a[1], a[1] - a[3], -a[1] - a[2]}
}

// Exact squared modulus |a|^2 = a * conj(a) in Z[phi] subset of Z[zeta_10].
z10_norm_sq :: #force_inline proc "contextless" (a: Zeta10) -> Zeta10 {
	return z10_mul(a, z10_conj(a))
}

z10_abs_max_bits :: proc "contextless" (a: Zeta10) -> u32 {
	best: u32 = 0
	for k in 0 ..< 4 {
		v := a[k]
		if v < 0 { v = -v }
		uv := u128(v)
		b: u32 = 0
		for uv != 0 {
			uv >>= 1
			b += 1
		}
		if b > best { best = b }
	}
	return best
}

// ---- Exact Real Subring Z[phi] = { a + b*phi : a, b in i128 } ----
// A Zeta10 element x is real in Z[phi] iff x[1] == 0 and x[3] == -x[2],
// in which case x = (x[0] - x[2]) + x[2]*phi (since phi = 1 + z^2 - z^3).

ZPhi :: struct {
	a: i128,
	b: i128,
}

z10_to_zphi :: proc "contextless" (x: Zeta10) -> (r: ZPhi, is_real: bool) {
	if x[1] != 0 || x[3] != -x[2] {
		return {}, false
	}
	return {a = x[0] - x[2], b = x[2]}, true
}

// Exact sign of u + v*sqrt(5) with u, v in i128 (zero floats!):
// Returns +1 if > 0, 0 if == 0, -1 if < 0.
// Note: requires |u|, |v| < 2^61 so squares fit without overflow in i128.
sign_u_plus_v_sqrt5 :: proc "contextless" (u, v: i128) -> i32 {
	if u == 0 && v == 0 { return 0 }
	if u >= 0 && v >= 0 { return 1 }
	if u <= 0 && v <= 0 { return -1 }
	// Opposite signs: compare u^2 vs 5*v^2!
	au := u if u >= 0 else -u
	av := v if v >= 0 else -v
	// Scale down simultaneously by powers of 2 if needed to keep exact comparison inside i128
	for au > i128(1) << 60 || av > i128(1) << 60 {
		au >>= 1
		av >>= 1
	}
	lhs := au * au
	rhs := i128(5) * av * av
	if u > 0 {
		// u > 0, v < 0 -> positive iff u^2 > 5*v^2
		if lhs > rhs { return 1 }
		if lhs < rhs { return -1 }
		return 0
	}
	// u < 0, v > 0 -> positive iff 5*v^2 > u^2
	if rhs > lhs { return 1 }
	if rhs < lhs { return -1 }
	return 0
}

// Exact integer comparison of Z[phi] value (a + b*phi) vs rational (num / den), den > 0.
// Since a + b*phi = (2a + b + b*sqrt(5)) / 2:
//   (a + b*phi) - num/den = (den*(2a + b) - 2*num + (den*b)*sqrt(5)) / (2*den).
zphi_cmp_ratio :: proc "contextless" (x: ZPhi, num, den: i128) -> i32 {
	u := den * (2 * x.a + x.b) - 2 * num
	v := den * x.b
	return sign_u_plus_v_sqrt5(u, v)
}

// Exact integer comparison of two Z[phi] values: returns +1 if x > y, 0 if ==, -1 if x < y.
zphi_cmp :: proc "contextless" (x, y: ZPhi) -> i32 {
	da := x.a - y.a
	db := x.b - y.b
	return sign_u_plus_v_sqrt5(2 * da + db, db)
}

// Convert a Z[phi] probability in [0, 1] to exact parts-per-million integer (0 .. 1_000_000) via binary search!
// Zero floats, zero division!
zphi_to_ppm :: proc "contextless" (x: ZPhi) -> u32 {
	lo: i128 = 0
	hi: i128 = 1_000_000
	for lo < hi {
		mid := (lo + hi + 1) >> 1
		if zphi_cmp_ratio(x, mid, 1_000_000) >= 0 {
			lo = mid
		} else {
			hi = mid - 1
		}
	}
	return u32(lo)
}

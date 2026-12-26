package physis

// ============================================================================
// PHYSIS a001 · Exact Cyclotomic Phase Arithmetic over Z[zeta_8, 1/sqrt(2)]
// Zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// ============================================================================

Octava :: [4]i64

OCT_ZERO :: Octava{0, 0, 0, 0}
OCT_ONE  :: Octava{1, 0, 0, 0}
OCT_NEG  :: Octava{-1, 0, 0, 0}
OCT_I    :: Octava{0, 0, 1, 0}
OCT_NEGI :: Octava{0, 0, -1, 0}

SAFE_M_I128  :: i64(1_276_901_416)
SAFE_MAX_SDE :: i32(61)

// Ring primitives
oct_add :: #force_inline proc "contextless" (x, y: Octava) -> Octava {
	return Octava{x[0] + y[0], x[1] + y[1], x[2] + y[2], x[3] + y[3]}
}

oct_sub :: #force_inline proc "contextless" (x, y: Octava) -> Octava {
	return Octava{x[0] - y[0], x[1] - y[1], x[2] - y[2], x[3] - y[3]}
}

oct_neg :: #force_inline proc "contextless" (x: Octava) -> Octava {
	return Octava{-x[0], -x[1], -x[2], -x[3]}
}

oct_eq :: #force_inline proc "contextless" (x, y: Octava) -> bool {
	return x[0] == y[0] && x[1] == y[1] && x[2] == y[2] && x[3] == y[3]
}

// Zero-multiplication +45 deg rotation: x * zeta_8 = (-d, a, b, c)
oct_mul_z :: #force_inline proc "contextless" (x: Octava) -> Octava {
	return Octava{-x[3], x[0], x[1], x[2]}
}

oct_mul_z_pow :: proc "contextless" (x: Octava, r: int) -> Octava {
	cur := x
	steps := r & 7
	for _ in 0..<steps {
		cur = oct_mul_z(cur)
	}
	return cur
}

// Multiplication by i = zeta_8^2 = (-c, -d, a, b)
oct_mul_i :: #force_inline proc "contextless" (x: Octava) -> Octava {
	return Octava{-x[2], -x[3], x[0], x[1]}
}

// Multiplication by -i = (c, d, -a, -b)
oct_mul_negi :: #force_inline proc "contextless" (x: Octava) -> Octava {
	return Octava{x[2], x[3], -x[0], -x[1]}
}

// Complex conjugation: conj(x) = (a, -d, -c, -b)
oct_conj :: #force_inline proc "contextless" (x: Octava) -> Octava {
	return Octava{x[0], -x[3], -x[2], -x[1]}
}

// Zero-multiplication sqrt(2) product: (b - d, a + c, b + d, c - a)
oct_mul_sqrt2 :: #force_inline proc "contextless" (x: Octava) -> Octava {
	return Octava{x[1] - x[3], x[0] + x[2], x[1] + x[3], x[2] - x[0]}
}

// Full ring multiplication in Z[zeta_8]
oct_mul :: proc "contextless" (x, y: Octava) -> Octava {
	a0, a1, a2, a3 := x[0], x[1], x[2], x[3]
	b0, b1, b2, b3 := y[0], y[1], y[2], y[3]
	return Octava{
		a0 * b0 - a1 * b3 - a2 * b2 - a3 * b1,
		a0 * b1 + a1 * b0 - a2 * b3 - a3 * b2,
		a0 * b2 + a1 * b1 + a2 * b0 - a3 * b3,
		a0 * b3 + a1 * b2 + a2 * b1 + a3 * b0,
	}
}

// Exact Giles-Selinger sqrt(2)-divisibility predicate
oct_is_div_sqrt2 :: #force_inline proc "contextless" (x: Octava) -> bool {
	return (((x[0] ~ x[2]) | (x[1] ~ x[3])) & 1) == 0
}

// Exact division by sqrt(2) (requires oct_is_div_sqrt2(x) == true)
oct_div_sqrt2 :: #force_inline proc "contextless" (x: Octava) -> Octava {
	return Octava{
		(x[1] - x[3]) >> 1,
		(x[0] + x[2]) >> 1,
		(x[1] + x[3]) >> 1,
		(x[2] - x[0]) >> 1,
	}
}

// Canonical sde reduction across any slice of Octava ports.
sde_reduce :: proc "contextless" (vec: []Octava, sde_in: i32) -> i32 {
	sde := sde_in
	for sde > 0 {
		ok := true
		for p in vec {
			if !oct_is_div_sqrt2(p) {
				ok = false
				break
			}
		}
		if !ok { break }
		for i in 0..<len(vec) {
			vec[i] = oct_div_sqrt2(vec[i])
		}
		sde -= 1
	}
	return sde
}

// Exact squared norm in Z[sqrt(2)]: (u, v) = (a^2+b^2+c^2+d^2, ab - ad + bc + cd).
oct_norm_sq :: #force_inline proc "contextless" (x: Octava) -> (u: i64, v: i64) {
	a, b, c, d := x[0], x[1], x[2], x[3]
	u = a * a + b * b + c * c + d * d
	v = a * b - a * d + b * c + c * d
	return u, v
}

// Wide i128 squared norm (overflow-safe up to SAFE_M_I128).
oct_norm_sq_i128 :: #force_inline proc "contextless" (x: Octava) -> (u: i128, v: i128) {
	a, b, c, d := i128(x[0]), i128(x[1]), i128(x[2]), i128(x[3])
	u = a * a + b * b + c * c + d * d
	v = a * b - a * d + b * c + c * d
	return u, v
}

// Mandatory exact i128 comparator for Z[sqrt(2)]: returns -1, 0, +1.
// Signed i64 overflows at M = 19,484; i128 is exact up to SAFE_M_I128 = 1,276,901,416.
cmp_zsqrt2 :: proc "contextless" (u1, v1, u2, v2: i64) -> int {
	du := i128(u1) - i128(u2)
	dv := i128(v1) - i128(v2)
	if du == 0 && dv == 0 { return 0 }
	if du >= 0 && dv >= 0 { return 1 }
	if du <= 0 && dv <= 0 { return -1 }
	lhs := du * du
	rhs := (dv * dv) << 1
	if du > 0 {
		return 1 if lhs > rhs else -1
	}
	return 1 if rhs > lhs else -1
}

// Exact unsigned 128 x 128 -> 256-bit product (zero division, zero float).
@(private)
U256 :: struct {
	hi: u128,
	lo: u128,
}

@(private)
mul_u128_wide :: proc "contextless" (a, b: u128) -> U256 {
	mask64 :: u128(0xFFFF_FFFF_FFFF_FFFF)
	a0 := a & mask64
	a1 := a >> 64
	b0 := b & mask64
	b1 := b >> 64

	p0 := a0 * b0
	p1 := a0 * b1
	p2 := a1 * b0
	p3 := a1 * b1

	mid := (p0 >> 64) + (p1 & mask64) + (p2 & mask64)
	lo := (p0 & mask64) | (mid << 64)
	hi := p3 + (p1 >> 64) + (p2 >> 64) + (mid >> 64)
	return U256{hi = hi, lo = lo}
}

@(private)
cmp_u256 :: #force_inline proc "contextless" (a, b: U256) -> int {
	if a.hi != b.hi { return 1 if a.hi > b.hi else -1 }
	if a.lo != b.lo { return 1 if a.lo > b.lo else -1 }
	return 0
}

// Exact u256-backed comparator for arbitrary i128 Z[sqrt(2)] pairs (never overflows even at sde=61 << 64!).
cmp_zsqrt2_wide :: proc "contextless" (du, dv: i128) -> int {
	if du == 0 && dv == 0 { return 0 }
	if du >= 0 && dv >= 0 { return 1 }
	if du <= 0 && dv <= 0 { return -1 }
	au := u128(ph_iabs128(du))
	av := u128(ph_iabs128(dv))
	lhs := mul_u128_wide(au, au)
	r0 := mul_u128_wide(av, av)
	rhs := U256{hi = (r0.hi << 1) | (r0.lo >> 127), lo = r0.lo << 1}
	c := cmp_u256(lhs, rhs)
	if du > 0 { return c if c != 0 else -1 }
	return -c if c != 0 else 1
}

// Checked admission: refuses overflow (sde < 0 || sde > 61 || |coeff| > SAFE_M_I128)
// and non-unitarity (sum(u) != (1 << sde) || sum(v) != 0).
check_state_admissible :: proc "contextless" (vec: []Octava, sde: i32) -> (status: Physis_Status, sum_u: i128, sum_v: i128) {
	if sde < 0 || sde > SAFE_MAX_SDE {
		return .REFUSED_OVERFLOW, 0, 0
	}
	for p in vec {
		for k in 0..<4 {
			if ph_iabs64(p[k]) > SAFE_M_I128 {
				return .REFUSED_OVERFLOW, 0, 0
			}
		}
		u, v := oct_norm_sq_i128(p)
		sum_u += u
		sum_v += v
	}
	target := i128(1) << uint(sde)
	if sum_u != target || sum_v != 0 {
		return .REFUSED_NON_UNITARY, sum_u, sum_v
	}
	return .OK_REVERSIBLE, sum_u, sum_v
}

// Exact zero-float 64-bit Born sampler across arbitrary port counts.
// Compares (rand_u64 << sde, 0) against (cum_u << 64, cum_v << 64) using exact wide Z[sqrt(2)] compare.
born_sample_exact :: proc "contextless" (vec: []Octava, sde: i32, rand_u64: u64) -> int {
	if len(vec) == 0 { return 0 }
	thresh_u := i128(rand_u64) << uint(sde)
	cu: i128 = 0
	cv: i128 = 0
	for i in 0..<len(vec) {
		u, v := oct_norm_sq_i128(vec[i])
		cu += u
		cv += v
		du := thresh_u - (cu << 64)
		dv := -(cv << 64)
		if cmp_zsqrt2_wide(du, dv) < 0 {
			return i
		}
	}
	return len(vec) - 1
}

// Helper: check exact max |coeff| across a state vector.
oct_max_abs_coeff :: proc "contextless" (vec: []Octava) -> i64 {
	mx: i64 = 0
	for p in vec {
		for k in 0..<4 {
			av := ph_iabs64(p[k])
			if av > mx { mx = av }
		}
	}
	return mx
}

// Verify exact Z[sqrt(2)] sum norm equals 1 (unitarity check returning i64 pair).
oct_state_total_norm :: proc "contextless" (vec: []Octava) -> (u: i64, v: i64) {
	for p in vec {
		pu, pv := oct_norm_sq(p)
		u += pu
		v += pv
	}
	return u, v
}

package thist_space

// Organ 0 - BCI-00 exact stored-bit binary32 arithmetic.
//
// Every finite binary32 value is v = n * 2^-149 with an integer n:
//   subnormal (exp = 0):  n = sign * fraction
//   normal (1..254):      n = sign * (2^23 + fraction) * 2^(exp - 1)
// so |n| < 2^277, a product of two such integers is below 2^554 and a dot product is
// exact in units of 2^-298. Big_Int_640 is a fixed stack integer (10 x u64 limbs plus a
// sign); nothing here touches the heap. NaN and +-Inf fail closed. +0 and -0 are both
// numerically zero, while the custody helpers keep the raw hex (0x00000000 vs 0x80000000).

BIG_LIMBS :: 10

Big_Int_640 :: struct {
	mag: [BIG_LIMBS]u64, // little-endian magnitude
	neg: bool, // never true when the magnitude is zero
}

Dyadic_Error :: enum u8 {
	None,
	Non_Finite_Input,
	Overflow,
	Length_Mismatch,
	Bad_Hex,
	Inexact,
	Negative_Bound,
}

DYADIC_UNIT_EXP :: -149 // n units
DYADIC_PROD_EXP :: -298 // n * n units

F32_Dyadic :: struct {
	raw:   u32,
	neg:   bool,
	mant:  u32, // |n| = mant << shift
	shift: u32,
}

dyadic_decode_f32 :: proc "contextless" (bits: u32) -> (d: F32_Dyadic, err: Dyadic_Error) {
	e := (bits >> 23) & 0xff
	frac := bits & 0x7fffff
	if e == 0xff {
		return {}, .Non_Finite_Input
	}
	d.raw = bits
	d.neg = (bits >> 31) != 0
	if e == 0 {
		d.mant = frac
		d.shift = 0
	} else {
		d.mant = frac | 0x800000
		d.shift = e - 1
	}
	return d, .None
}

dyadic_store_f32 :: #force_inline proc "contextless" (v: f64) -> u32 {
	return transmute(u32)f32(v)
}

// ---------------------------------------------------------------- magnitude helpers

@(private)
mag_is_zero :: #force_inline proc "contextless" (a: ^[BIG_LIMBS]u64) -> bool {
	for i in 0 ..< BIG_LIMBS {
		if a[i] != 0 do return false
	}
	return true
}

@(private)
mag_cmp :: proc "contextless" (a, b: ^[BIG_LIMBS]u64) -> int {
	for i := BIG_LIMBS - 1; i >= 0; i -= 1 {
		if a[i] != b[i] {
			return a[i] < b[i] ? -1 : 1
		}
	}
	return 0
}

@(private)
mag_add :: proc "contextless" (a, b: ^[BIG_LIMBS]u64) -> (r: [BIG_LIMBS]u64, overflow: bool) {
	carry: u64
	for i in 0 ..< BIG_LIMBS {
		s := a[i] + b[i]
		c1 := u64(s < a[i])
		s2 := s + carry
		c2 := u64(s2 < s)
		r[i] = s2
		carry = c1 + c2
	}
	return r, carry != 0
}

// a - b with a >= b.
@(private)
mag_sub :: proc "contextless" (a, b: ^[BIG_LIMBS]u64) -> (r: [BIG_LIMBS]u64) {
	borrow: u64
	for i in 0 ..< BIG_LIMBS {
		d := a[i] - b[i]
		b1 := u64(a[i] < b[i])
		d2 := d - borrow
		b2 := u64(d < borrow)
		r[i] = d2
		borrow = b1 + b2
	}
	return r
}

// ---------------------------------------------------------------- signed big integer

big_is_zero :: #force_inline proc "contextless" (a: Big_Int_640) -> bool {
	x := a
	return mag_is_zero(&x.mag)
}

big_from_u64_shifted :: proc "contextless" (m: u64, shift: u32, neg: bool) -> (r: Big_Int_640, err: Dyadic_Error) {
	if m == 0 {
		return {}, .None
	}
	limb := int(shift / 64)
	off := shift % 64
	if limb >= BIG_LIMBS {
		return {}, .Overflow
	}
	r.mag[limb] = m << off
	if off != 0 {
		hi := m >> (64 - off)
		if hi != 0 {
			if limb + 1 >= BIG_LIMBS do return {}, .Overflow
			r.mag[limb + 1] = hi
		}
	}
	r.neg = neg
	return r, .None
}

big_neg :: proc "contextless" (a: Big_Int_640) -> Big_Int_640 {
	r := a
	if !mag_is_zero(&r.mag) {
		r.neg = !r.neg
	}
	return r
}

big_abs :: proc "contextless" (a: Big_Int_640) -> Big_Int_640 {
	r := a
	r.neg = false
	return r
}

big_add :: proc "contextless" (a, b: Big_Int_640) -> (r: Big_Int_640, err: Dyadic_Error) {
	x, y := a, b
	if x.neg == y.neg {
		m, ov := mag_add(&x.mag, &y.mag)
		if ov do return {}, .Overflow
		r.mag = m
		r.neg = x.neg
	} else {
		c := mag_cmp(&x.mag, &y.mag)
		switch {
		case c == 0:
			return {}, .None
		case c > 0:
			r.mag = mag_sub(&x.mag, &y.mag)
			r.neg = x.neg
		case:
			r.mag = mag_sub(&y.mag, &x.mag)
			r.neg = y.neg
		}
	}
	if mag_is_zero(&r.mag) do r.neg = false
	return r, .None
}

big_sub :: proc "contextless" (a, b: Big_Int_640) -> (Big_Int_640, Dyadic_Error) {
	return big_add(a, big_neg(b))
}

big_cmp :: proc "contextless" (a, b: Big_Int_640) -> int {
	x, y := a, b
	if x.neg != y.neg {
		return x.neg ? -1 : 1
	}
	c := mag_cmp(&x.mag, &y.mag)
	return x.neg ? -c : c
}

big_mul :: proc "contextless" (a, b: Big_Int_640) -> (r: Big_Int_640, err: Dyadic_Error) {
	acc: [2 * BIG_LIMBS]u64
	for i in 0 ..< BIG_LIMBS {
		if a.mag[i] == 0 do continue
		carry: u128
		for j in 0 ..< BIG_LIMBS {
			t := u128(acc[i + j]) + u128(a.mag[i]) * u128(b.mag[j]) + carry
			acc[i + j] = u64(t)
			carry = t >> 64
		}
		acc[i + BIG_LIMBS] = u64(carry)
	}
	for i in BIG_LIMBS ..< 2 * BIG_LIMBS {
		if acc[i] != 0 do return {}, .Overflow
	}
	for i in 0 ..< BIG_LIMBS {
		r.mag[i] = acc[i]
	}
	r.neg = a.neg != b.neg
	if mag_is_zero(&r.mag) do r.neg = false
	return r, .None
}

big_bit_length :: proc "contextless" (a: Big_Int_640) -> int {
	for i := BIG_LIMBS - 1; i >= 0; i -= 1 {
		if a.mag[i] != 0 {
			v := a.mag[i]
			n := 0
			for v != 0 {
				v >>= 1
				n += 1
			}
			return i * 64 + n
		}
	}
	return 0
}

@(private)
big_bit :: #force_inline proc "contextless" (a: ^Big_Int_640, pos: int) -> u64 {
	return (a.mag[pos / 64] >> uint(pos % 64)) & 1
}

// Fixed-width custody text: sign character then 160 lower-case hex digits, most significant first.
BIG_HEX_LEN :: 1 + BIG_LIMBS * 16

big_to_hex :: proc "contextless" (a: Big_Int_640) -> (out: [BIG_HEX_LEN]u8) {
	DIGITS := "0123456789abcdef"
	out[0] = a.neg ? '-' : '+'
	p := 1
	for i := BIG_LIMBS - 1; i >= 0; i -= 1 {
		for s := 60; s >= 0; s -= 4 {
			out[p] = DIGITS[(a.mag[i] >> uint(s)) & 0xf]
			p += 1
		}
	}
	return out
}

@(private)
hex_val :: #force_inline proc "contextless" (c: u8) -> (u64, bool) {
	switch c {
	case '0' ..= '9':
		return u64(c - '0'), true
	case 'a' ..= 'f':
		return u64(c - 'a' + 10), true
	}
	return 0, false
}

big_from_hex :: proc "contextless" (s: []u8) -> (r: Big_Int_640, err: Dyadic_Error) {
	if len(s) != BIG_HEX_LEN do return {}, .Bad_Hex
	switch s[0] {
	case '+':
		r.neg = false
	case '-':
		r.neg = true
	case:
		return {}, .Bad_Hex
	}
	p := 1
	for i := BIG_LIMBS - 1; i >= 0; i -= 1 {
		v: u64
		for _ in 0 ..< 16 {
			d, ok := hex_val(s[p])
			if !ok do return {}, .Bad_Hex
			v = (v << 4) | d
			p += 1
		}
		r.mag[i] = v
	}
	if mag_is_zero(&r.mag) {
		if r.neg do return {}, .Bad_Hex // "-0" is not canonical
	}
	return r, .None
}

@(private)
pow2_f64 :: proc "contextless" (e: int) -> f64 {
	// exact for -1022 <= e <= 1023
	return transmute(f64)(u64(e + 1023) << 52)
}

@(private)
scale_pow2 :: proc "contextless" (v: f64, e: int) -> f64 {
	x := v
	n := e
	for n > 1000 {
		x *= pow2_f64(1000)
		n -= 1000
	}
	for n < -1000 {
		x *= pow2_f64(-1000)
		n += 1000
	}
	return x * pow2_f64(n)
}

// Smallest-or-equal binary64 upper enclosure of a * 2^exp2 (a >= 0), rounded toward +inf.
big_to_f64_up :: proc "contextless" (a: Big_Int_640, exp2: int) -> (f64, Dyadic_Error) {
	if a.neg do return 0, .Negative_Bound
	x := a
	L := big_bit_length(x)
	if L == 0 do return 0, .None
	mant: u64
	shift := 0
	if L <= 53 {
		mant = x.mag[0]
	} else {
		shift = L - 53
		for i in 0 ..< 53 {
			mant |= big_bit(&x, shift + i) << uint(i)
		}
		sticky := false
		for i in 0 ..< shift {
			if big_bit(&x, i) != 0 {
				sticky = true
				break
			}
		}
		if sticky {
			mant += 1
			if mant == (u64(1) << 53) {
				mant >>= 1
				shift += 1
			}
		}
	}
	return scale_pow2(f64(mant), shift + exp2), .None
}

// Exact conversion of a finite non-negative binary64 into units of 2^exp2.
big_from_f64_units :: proc "contextless" (f: f64, exp2: int) -> (Big_Int_640, Dyadic_Error) {
	if !is_finite_f64(f) do return {}, .Non_Finite_Input
	if f < 0 do return {}, .Negative_Bound
	b := transmute(u64)f
	er := int((b >> 52) & 0x7ff)
	frac := b & ((u64(1) << 52) - 1)
	M: u64
	E: int
	if er == 0 {
		M = frac
		E = -1074
	} else {
		M = frac | (u64(1) << 52)
		E = er - 1075
	}
	if M == 0 do return {}, .None
	sh := E - exp2
	if sh >= 0 {
		return big_from_u64_shifted(M, u32(sh), false)
	}
	rs := -sh
	if rs >= 64 do return {}, .Inexact
	if M & ((u64(1) << uint(rs)) - 1) != 0 do return {}, .Inexact
	return big_from_u64_shifted(M >> uint(rs), 0, false)
}

// ---------------------------------------------------------------- dyadic operations

dyadic_n :: #force_inline proc "contextless" (d: F32_Dyadic) -> (Big_Int_640, Dyadic_Error) {
	return big_from_u64_shifted(u64(d.mant), d.shift, d.neg && d.mant != 0)
}

dyadic_cmp :: proc "contextless" (a, b: Big_Int_640) -> int {
	return big_cmp(a, b)
}

// Exact dot product in units of 2^-298.
dyadic_dot_f32 :: proc "contextless" (q, x: []u32) -> (acc: Big_Int_640, err: Dyadic_Error) {
	if len(q) != len(x) do return {}, .Length_Mismatch
	for i in 0 ..< len(q) {
		a := dyadic_decode_f32(q[i]) or_return
		b := dyadic_decode_f32(x[i]) or_return
		if a.mant == 0 || b.mant == 0 do continue
		term := big_from_u64_shifted(u64(a.mant) * u64(b.mant), a.shift + b.shift, a.neg != b.neg) or_return
		acc = big_add(acc, term) or_return
	}
	return acc, .None
}

// Exact L1 distance of committed stored bits, in units of 2^-149.
dyadic_l1_delta_f32 :: proc "contextless" (old_bits, new_bits: []u32) -> (acc: Big_Int_640, err: Dyadic_Error) {
	if len(old_bits) != len(new_bits) do return {}, .Length_Mismatch
	for i in 0 ..< len(old_bits) {
		a := dyadic_decode_f32(old_bits[i]) or_return
		b := dyadic_decode_f32(new_bits[i]) or_return
		na := dyadic_n(a) or_return
		nb := dyadic_n(b) or_return
		d := big_sub(nb, na) or_return
		acc = big_add(acc, big_abs(d)) or_return
	}
	return acc, .None
}

// Exact max |n|, in units of 2^-149.
dyadic_linf_f32 :: proc "contextless" (x: []u32) -> (best: Big_Int_640, err: Dyadic_Error) {
	for i in 0 ..< len(x) {
		a := dyadic_decode_f32(x[i]) or_return
		na := big_abs(dyadic_n(a) or_return)
		if big_cmp(na, best) > 0 do best = na
	}
	return best, .None
}

// Exact transport bound on |q'.x' - q.x| in units of 2^-298:
//   min( ||q'-q||_1 ||x||_inf + ||q'||_inf ||x'-x||_1 ,
//        ||q'-q||_1 ||x'||_inf + ||q||_inf  ||x'-x||_1 ).
dyadic_transport_bound :: proc "contextless" (q_old, q_new, x_old, x_new: []u32) -> (bound: Big_Int_640, err: Dyadic_Error) {
	if len(q_old) != len(q_new) || len(x_old) != len(x_new) || len(q_old) != len(x_old) {
		return {}, .Length_Mismatch
	}
	dq := dyadic_l1_delta_f32(q_old, q_new) or_return
	dx := dyadic_l1_delta_f32(x_old, x_new) or_return
	x0 := dyadic_linf_f32(x_old) or_return
	x1 := dyadic_linf_f32(x_new) or_return
	q0 := dyadic_linf_f32(q_old) or_return
	q1 := dyadic_linf_f32(q_new) or_return
	a1 := big_mul(dq, x0) or_return
	a2 := big_mul(q1, dx) or_return
	b1 := big_mul(dq, x1) or_return
	b2 := big_mul(q0, dx) or_return
	s1 := big_add(a1, a2) or_return
	s2 := big_add(b1, b2) or_return
	return big_cmp(s1, s2) <= 0 ? s1 : s2, .None
}

// Does the exact realized change |q'.x' - q.x| sit inside the bound?
dyadic_transport_holds :: proc "contextless" (bound: Big_Int_640, q_old, q_new, x_old, x_new: []u32) -> (ok: bool, err: Dyadic_Error) {
	d0 := dyadic_dot_f32(q_old, x_old) or_return
	d1 := dyadic_dot_f32(q_new, x_new) or_return
	diff := big_sub(d1, d0) or_return
	return big_cmp(big_abs(diff), bound) <= 0, .None
}

// ---------------------------------------------------------------- custody hex for raw bits

dyadic_custody_hex :: proc "contextless" (bits: u32) -> (out: [10]u8) {
	DIGITS := "0123456789abcdef"
	out[0] = '0'
	out[1] = 'x'
	for i in 0 ..< 8 {
		out[2 + i] = DIGITS[(bits >> uint(28 - 4 * i)) & 0xf]
	}
	return out
}

dyadic_custody_parse :: proc "contextless" (s: []u8) -> (bits: u32, err: Dyadic_Error) {
	if len(s) != 10 || s[0] != '0' || s[1] != 'x' do return 0, .Bad_Hex
	for i in 0 ..< 8 {
		d, ok := hex_val(s[2 + i])
		if !ok do return 0, .Bad_Hex
		bits = (bits << 4) | u32(d)
	}
	return bits, .None
}

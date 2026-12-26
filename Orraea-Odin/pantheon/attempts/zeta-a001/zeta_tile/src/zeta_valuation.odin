package zeta_tile

// Extract bounded prime valuation vector over VAL_PRIMES_16 (2..53) with exact residual cofactor.
// Zero hardware div or rem instructions; zero silent truncation.
val_vec_extract :: proc "contextless" (n: u64) -> Val_Vec_32 {
	out: Val_Vec_32
	if n == 0 {
		out.cofactor = 0
		return out
	}
	primes := VAL_PRIMES_16
	rem := n
	sat: u16 = 0
	for i := 0; i < 16; i += 1 {
		p := primes[i]
		e: u16 = 0
		for {
			q, r := divmod_u64(rem, p)
			if r != 0 {
				break
			}
			rem = q
			e += 1
		}
		if e > 255 {
			out.exps[i] = 255
			sat |= (u16(1) << uint(i))
		} else {
			out.exps[i] = u8(e)
		}
	}
	out.cofactor = rem
	out.sat_mask = sat
	return out
}

// Extract valuation vector for arbitrary u128 (used to verify u8 exponent saturation beyond 2^64).
val_vec_extract_u128_check :: proc "contextless" (n: u128) -> (exps: [16]u8, sat_mask: u16, cof_fits_u64: bool, cof_lo: u64) {
	if n == 0 {
		return exps, 0, true, 0
	}
	primes := VAL_PRIMES_16
	rem := n
	sat: u16 = 0
	for i := 0; i < 16; i += 1 {
		p := u128(primes[i])
		e: u32 = 0
		for {
			q, r := divmod_u128(rem, p)
			if r != 0 {
				break
			}
			rem = q
			e += 1
		}
		if e > 255 {
			exps[i] = 255
			sat |= (u16(1) << uint(i))
		} else {
			exps[i] = u8(e)
		}
	}
	fits := rem <= u128(max(u64))
	return exps, sat, fits, u64(rem)
}

// Multiplicative composition via saturating bytewise addition + checked u64 cofactor multiply.
val_vec_mul :: proc "contextless" (a, b: Val_Vec_32) -> (out: Val_Vec_32, cof_ok: bool) {
	sat := a.sat_mask | b.sat_mask
	for i := 0; i < 16; i += 1 {
		sm := u16(a.exps[i]) + u16(b.exps[i])
		if sm > 255 {
			out.exps[i] = 255
			sat |= (u16(1) << uint(i))
		} else {
			out.exps[i] = u8(sm)
		}
	}
	c, ok := mul_checked_u64(a.cofactor, b.cofactor)
	out.cofactor = c
	out.sat_mask = sat
	return out, ok
}

val_vec_is_complete :: proc "contextless" (v: Val_Vec_32) -> bool {
	return v.cofactor == 1 && v.sat_mask == 0
}

val_vec_equal :: proc "contextless" (a, b: Val_Vec_32) -> bool {
	if a.cofactor != b.cofactor || a.sat_mask != b.sat_mask {
		return false
	}
	for i := 0; i < 16; i += 1 {
		if a.exps[i] != b.exps[i] {
			return false
		}
	}
	return true
}

// Exact p-adic valuation v_p(x) for signed i128. Returns -1 as infinity sentinel when x == 0.
p_adic_val_i128 :: proc "contextless" (x: i128, p: u64) -> i16 {
	if x == 0 {
		return -1
	}
	if p < 2 {
		return 0
	}
	u := abs_i128(x)
	pd := u128(p)
	v: i16 = 0
	for {
		q, r := divmod_u128(u, pd)
		if r != 0 {
			break
		}
		u = q
		v += 1
	}
	return v
}

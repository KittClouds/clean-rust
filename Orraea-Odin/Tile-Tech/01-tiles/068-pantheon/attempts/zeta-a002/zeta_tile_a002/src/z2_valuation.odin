package zeta_tile_a002

import "base:intrinsics"

// Z07: Valuation acquisition variants (all zero-float, zero-div, exact parity):
//   v0: a001 baseline (restoring divmod)
//   v1: ctz for p=2 + Barrett reciprocal divmod for odd primes 3..53
//   v2: ctz for p=2 + Granlund-Montgomery exact inverse (1 u64 mul + 1 cmp!) for 3..53

Val_Tables :: struct {
	barrett_odd: [15]Barrett_Param,
	exact_odd:   [15]Exact_Div_Param,
}

val_tables_init :: proc "contextless" (vt: ^Val_Tables) {
	primes := VAL_PRIMES_16
	for i := 1; i < 16; i += 1 {
		vt.barrett_odd[i - 1] = barrett_make(primes[i])
		vt.exact_odd[i - 1] = exact_div_make(primes[i])
	}
}

// v0: Exact ZETA-a001 baseline.
val_vec_v0_a001 :: proc "contextless" (n: u64) -> Val_Vec_32 {
	out: Val_Vec_32
	if n == 0 {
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

// v1: ctz fast path for p=2 + Barrett divmod for odd primes 3..53.
val_vec_v1_barrett :: proc "contextless" (n: u64, vt: ^Val_Tables) -> Val_Vec_32 {
	out: Val_Vec_32
	if n == 0 {
		return out
	}
	tz := intrinsics.count_trailing_zeros(n)
	out.exps[0] = u8(tz)
	rem := n >> uint(tz)
	for i := 0; i < 15; i += 1 {
		if rem == 1 {
			break
		}
		bp := vt.barrett_odd[i]
		e: u8 = 0
		for {
			q, r := barrett_divmod_u64(rem, bp)
			if r != 0 {
				break
			}
			rem = q
			e += 1
		}
		out.exps[i + 1] = e
	}
	out.cofactor = rem
	out.sat_mask = 0
	return out
}

// v2: ctz fast path for p=2 + Granlund-Montgomery exact inverse (q = n*inv, divisible iff q <= max_q).
// Zero u128, zero conditional subtract, zero div/rem!
val_vec_v2_exact_inv :: proc "contextless" (n: u64, vt: ^Val_Tables) -> Val_Vec_32 {
	out: Val_Vec_32
	if n == 0 {
		return out
	}
	tz := intrinsics.count_trailing_zeros(n)
	out.exps[0] = u8(tz)
	rem := n >> uint(tz)
	for i := 0; i < 15; i += 1 {
		if rem == 1 {
			break
		}
		ep := vt.exact_odd[i]
		e: u8 = 0
		for {
			q, div_ok := exact_div_u64(rem, ep)
			if !div_ok {
				break
			}
			rem = q
			e += 1
		}
		out.exps[i + 1] = e
	}
	out.cofactor = rem
	out.sat_mask = 0
	return out
}

// Fast single-prime valuation v_p(n) for idx in [0..15] using ctz / exact inverse.
val_at_fast :: #force_inline proc "contextless" (n: u64, idx: int, vt: ^Val_Tables) -> u8 {
	if n == 0 {
		return 0
	}
	if idx == 0 {
		return u8(intrinsics.count_trailing_zeros(n))
	}
	ep := vt.exact_odd[idx - 1]
	rem := n
	e: u8 = 0
	for {
		q, ok := exact_div_u64(rem, ep)
		if !ok {
			break
		}
		rem = q
		e += 1
	}
	return e
}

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

val_vec_is_complete :: #force_inline proc "contextless" (v: Val_Vec_32) -> bool {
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

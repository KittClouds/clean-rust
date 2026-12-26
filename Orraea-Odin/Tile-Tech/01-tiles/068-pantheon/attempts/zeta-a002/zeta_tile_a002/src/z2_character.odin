package zeta_tile_a002

// Z07: Character fingerprint acquisition variants (all zero-float, zero-div, exact parity):
//   v0: a001 baseline (restoring divmod + Euler pow_mod)
//   v1: Barrett reciprocal + Euler pow_mod
//   v2: Barrett input reduce + Montgomery REDC Euler pow_mod
//   v3: Barrett reciprocal + 2.5 KiB L1D Legendre residue bitset LUT
//   v4: 4-lane unrolled v3 for ILP across independent primes
//   v5: Cached small-integer LUT [0..4095] + 3-op SWAR composition for products a * b

CHAR_CACHE_LEN :: 4096

// Total static footprint of Char_Tables: 64*24 + 64*16 + 64*40 = 5,120 B (fits inside L1D).
Char_Tables :: struct {
	barrett: [64]Barrett_Param,
	mont:    [64]Mont_Param,
	neg_lut: [64][5]u64, // bit r == 1 iff legendre(r, ODD_PRIMES_64[i]) == -1 (max p = 313 < 320)
}

pow_mod_divmod :: proc "contextless" (base, exp, mod_p: u64) -> u64 {
	_, b := divmod_u64(base, mod_p)
	res: u64 = 1
	e := exp
	for e > 0 {
		if (e & 1) != 0 {
			_, r128 := divmod_u128(u128(res) * u128(b), u128(mod_p))
			res = u64(r128)
		}
		e >>= 1
		if e > 0 {
			_, b128 := divmod_u128(u128(b) * u128(b), u128(mod_p))
			b = u64(b128)
		}
	}
	return res
}

pow_mod_barrett :: proc "contextless" (base, exp: u64, bp: Barrett_Param) -> u64 {
	b := barrett_mod_u64(base, bp)
	res: u64 = 1
	e := exp
	for e > 0 {
		if (e & 1) != 0 {
			res = barrett_mod_u64(res * b, bp)
		}
		e >>= 1
		if e > 0 {
			b = barrett_mod_u64(b * b, bp)
		}
	}
	return res
}

pow_mod_mont :: proc "contextless" (rem: u64, exp: u64, mp: Mont_Param) -> u32 {
	b := mont_mul(u32(rem), mp.r2_mod_p, mp)
	res := mp.r_mod_p
	e := exp
	for e > 0 {
		if (e & 1) != 0 {
			res = mont_mul(res, b, mp)
		}
		e >>= 1
		if e > 0 {
			b = mont_mul(b, b, mp)
		}
	}
	return mont_redc(u64(res), mp)
}

char_tables_init :: proc "contextless" (tbl: ^Char_Tables) {
	primes := ODD_PRIMES_64
	for i := 0; i < 64; i += 1 {
		p := primes[i]
		bp := barrett_make(p)
		mp := mont_make(u32(p))
		tbl.barrett[i] = bp
		tbl.mont[i] = mp
		for w := 0; w < 5; w += 1 {
			tbl.neg_lut[i][w] = 0
		}
		for r: u64 = 1; r < p; r += 1 {
			lv := pow_mod_barrett(r, (p - 1) >> 1, bp)
			if lv == p - 1 {
				tbl.neg_lut[i][r >> 6] |= (u64(1) << uint(r & 63))
			}
		}
	}
}

char_cache_init :: proc "contextless" (tbl: ^Char_Tables, cache: ^[CHAR_CACHE_LEN]Char_FP_16) {
	for n: u64 = 0; n < CHAR_CACHE_LEN; n += 1 {
		cache[n] = char_fp_v3_barrett_lut(n, tbl)
	}
}

// v0: Exact ZETA-a001 baseline (restoring divmod + Euler).
char_fp_v0_a001 :: proc "contextless" (n: u64) -> Char_FP_16 {
	primes := ODD_PRIMES_64
	neg: u64 = 0
	zero: u64 = 0
	for i := 0; i < 64; i += 1 {
		p := primes[i]
		_, rem := divmod_u64(n, p)
		bit := u64(1) << uint(i)
		if rem == 0 {
			zero |= bit
		} else {
			r := pow_mod_divmod(rem, (p - 1) >> 1, p)
			if r != 1 {
				neg |= bit
			}
		}
	}
	return Char_FP_16{neg_mask = neg, zero_mask = zero}
}

// v1: Barrett reciprocal + Euler pow_mod.
char_fp_v1_barrett_euler :: proc "contextless" (n: u64, tbl: ^Char_Tables) -> Char_FP_16 {
	neg: u64 = 0
	zero: u64 = 0
	for i := 0; i < 64; i += 1 {
		bp := tbl.barrett[i]
		rem := barrett_mod_u64(n, bp)
		bit := u64(1) << uint(i)
		if rem == 0 {
			zero |= bit
		} else {
			r := pow_mod_barrett(rem, (bp.p - 1) >> 1, bp)
			if r != 1 {
				neg |= bit
			}
		}
	}
	return Char_FP_16{neg_mask = neg, zero_mask = zero}
}

// v2: Barrett input reduce + Montgomery REDC Euler pow_mod.
char_fp_v2_mont_euler :: proc "contextless" (n: u64, tbl: ^Char_Tables) -> Char_FP_16 {
	neg: u64 = 0
	zero: u64 = 0
	for i := 0; i < 64; i += 1 {
		bp := tbl.barrett[i]
		rem := barrett_mod_u64(n, bp)
		bit := u64(1) << uint(i)
		if rem == 0 {
			zero |= bit
		} else {
			r := pow_mod_mont(rem, (bp.p - 1) >> 1, tbl.mont[i])
			if r != 1 {
				neg |= bit
			}
		}
	}
	return Char_FP_16{neg_mask = neg, zero_mask = zero}
}

// v3: Barrett reciprocal + L1D Legendre residue bitset LUT (zero pow_mod loop).
char_fp_v3_barrett_lut :: proc "contextless" (n: u64, tbl: ^Char_Tables) -> Char_FP_16 {
	neg: u64 = 0
	zero: u64 = 0
	for i := 0; i < 64; i += 1 {
		rem := barrett_mod_u64(n, tbl.barrett[i])
		bit := u64(1) << uint(i)
		is_zero := u64(1) if rem == 0 else u64(0)
		is_neg := (tbl.neg_lut[i][rem >> 6] >> uint(rem & 63)) & 1
		zero |= is_zero << uint(i)
		neg |= (is_neg & (1 - is_zero)) << uint(i)
		_ = bit
	}
	return Char_FP_16{neg_mask = neg, zero_mask = zero}
}

// v4: 4-lane unrolled Barrett + LUT for instruction-level parallelism.
char_fp_v4_batch4_lut :: proc "contextless" (n: u64, tbl: ^Char_Tables) -> Char_FP_16 {
	n0: u64 = 0; n1: u64 = 0; n2: u64 = 0; n3: u64 = 0
	z0: u64 = 0; z1: u64 = 0; z2: u64 = 0; z3: u64 = 0
	for i := 0; i < 64; i += 4 {
		r0 := barrett_mod_u64(n, tbl.barrett[i + 0])
		r1 := barrett_mod_u64(n, tbl.barrett[i + 1])
		r2 := barrett_mod_u64(n, tbl.barrett[i + 2])
		r3 := barrett_mod_u64(n, tbl.barrett[i + 3])

		iz0 := u64(1) if r0 == 0 else u64(0)
		iz1 := u64(1) if r1 == 0 else u64(0)
		iz2 := u64(1) if r2 == 0 else u64(0)
		iz3 := u64(1) if r3 == 0 else u64(0)

		in0 := (tbl.neg_lut[i + 0][r0 >> 6] >> uint(r0 & 63)) & 1
		in1 := (tbl.neg_lut[i + 1][r1 >> 6] >> uint(r1 & 63)) & 1
		in2 := (tbl.neg_lut[i + 2][r2 >> 6] >> uint(r2 & 63)) & 1
		in3 := (tbl.neg_lut[i + 3][r3 >> 6] >> uint(r3 & 63)) & 1

		s0 := uint(i + 0); s1 := uint(i + 1); s2 := uint(i + 2); s3 := uint(i + 3)
		z0 |= iz0 << s0; z1 |= iz1 << s1; z2 |= iz2 << s2; z3 |= iz3 << s3
		n0 |= (in0 & (1 - iz0)) << s0
		n1 |= (in1 & (1 - iz1)) << s1
		n2 |= (in2 & (1 - iz2)) << s2
		n3 |= (in3 & (1 - iz3)) << s3
	}
	return Char_FP_16{
		neg_mask  = (n0 | n1) | (n2 | n3),
		zero_mask = (z0 | z1) | (z2 | z3),
	}
}

// Single-prime fast Legendre using LUT (used by Z09 on-the-fly observer).
legendre_lut_idx :: #force_inline proc "contextless" (n: u64, idx: int, tbl: ^Char_Tables) -> i8 {
	rem := barrett_mod_u64(n, tbl.barrett[idx])
	if rem == 0 {
		return 0
	}
	if ((tbl.neg_lut[idx][rem >> 6] >> uint(rem & 63)) & 1) != 0 {
		return -1
	}
	return 1
}

// Exact 3-op SWAR multiplicative homomorphism over {-1, 0, +1}^64.
char_fp_mul :: #force_inline proc "contextless" (a, b: Char_FP_16) -> Char_FP_16 {
	z := a.zero_mask | b.zero_mask
	ng := (a.neg_mask ~ b.neg_mask) & (~z)
	return Char_FP_16{neg_mask = ng, zero_mask = z}
}

// v5: Cached small-factor composition via 3-op SWAR; falls back cleanly to v4 if out of range.
char_fp_v5_cached_mul :: #force_inline proc "contextless" (a, b: u64, tbl: ^Char_Tables, cache: ^[CHAR_CACHE_LEN]Char_FP_16) -> Char_FP_16 {
	fa := cache[a] if a < CHAR_CACHE_LEN else char_fp_v4_batch4_lut(a, tbl)
	fb := cache[b] if b < CHAR_CACHE_LEN else char_fp_v4_batch4_lut(b, tbl)
	return char_fp_mul(fa, fb)
}

char_fp_at :: #force_inline proc "contextless" (fp: Char_FP_16, idx: int) -> i8 {
	bit := u64(1) << uint(idx)
	if (fp.zero_mask & bit) != 0 {
		return 0
	}
	if (fp.neg_mask & bit) != 0 {
		return -1
	}
	return 1
}

package zeta_tile

// Exact modular exponentiation modulo odd prime p (zero hardware div or rem).
pow_mod_u64 :: proc "contextless" (base, exp, mod_p: u64) -> u64 {
	if mod_p <= 1 {
		return 0
	}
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

// Legendre symbol (a | p) for odd prime p via exact Euler criterion.
// Returns -1, 0, or +1.
legendre_u64 :: proc "contextless" (a, p: u64) -> i8 {
	_, rem := divmod_u64(a, p)
	if rem == 0 {
		return 0
	}
	r := pow_mod_u64(rem, (p - 1) >> 1, p)
	if r == 0 {
		return 0
	}
	if r == 1 {
		return 1
	}
	return -1
}

// Compute 16 B bit-sliced quadratic character fingerprint over ODD_PRIMES_64 (3..313).
char_fp_compute :: proc "contextless" (n: u64) -> Char_FP_16 {
	primes := ODD_PRIMES_64
	neg: u64 = 0
	zero: u64 = 0
	for i := 0; i < 64; i += 1 {
		c := legendre_u64(n, primes[i])
		bit := u64(1) << uint(i)
		if c == 0 {
			zero |= bit
		} else if c < 0 {
			neg |= bit
		}
	}
	return Char_FP_16{neg_mask = neg, zero_mask = zero}
}

// Exact 3-op SWAR multiplicative homomorphism over {-1, 0, +1}^64.
// Satisfies char_fp_mul(char_fp_compute(a), char_fp_compute(b)) == char_fp_compute(a * b).
char_fp_mul :: proc "contextless" (a, b: Char_FP_16) -> Char_FP_16 {
	z := a.zero_mask | b.zero_mask
	ng := (a.neg_mask ~ b.neg_mask) & (~z)
	return Char_FP_16{neg_mask = ng, zero_mask = z}
}

// True if observed bits (under mask) of candidate match target exactly.
char_fp_compatible :: proc "contextless" (cand, target: Char_FP_16, mask: u64) -> bool {
	if ((cand.zero_mask ~ target.zero_mask) & mask) != 0 {
		return false
	}
	if ((cand.neg_mask ~ target.neg_mask) & mask) != 0 {
		return false
	}
	return true
}

// Count differing prime positions between two fingerprints.
char_fp_diff_count :: proc "contextless" (a, b: Char_FP_16) -> int {
	diff := (a.zero_mask ~ b.zero_mask) | (a.neg_mask ~ b.neg_mask)
	cnt := 0
	for diff != 0 {
		diff &= diff - 1
		cnt += 1
	}
	return cnt
}

// Extract single prime symbol (-1, 0, +1) at index i in [0..63].
char_fp_at :: proc "contextless" (fp: Char_FP_16, idx: int) -> i8 {
	bit := u64(1) << uint(idx)
	if (fp.zero_mask & bit) != 0 {
		return 0
	}
	if (fp.neg_mask & bit) != 0 {
		return -1
	}
	return 1
}

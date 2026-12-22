package fiber_ocellus

import ar "../../eye_arith"

// ============================================================================
// Blade 5 · [Bifurcation Precognition & Q40 Shield]
// 1. Zero-libm directed 2x2 nonnegative affine matrix doubling for
//    e_{k+1} = L * e_k + d_drift -> certified [H_safe_lo, H_break_hi].
//    Works uniformly across L < 1, L == 1, L == 1 + 1e-12, and L > 1!
// 2. Overflow-free i128 -> Q40 outward interval conversion for ANY
//    0 < den <= 2^126 (Euclidean split + 40-step u128 long division),
//    plus Hillclimb Rung H5b single-div fast path for den <= 2^87.
// ============================================================================

affine_step_hi :: proc "contextless" (e0_hi, l_hi, d_hi: f64, k: u64) -> f64 {
	if k == 0 {
		return e0_hi
	}
	if e0_hi == 0.0 && d_hi == 0.0 {
		return 0.0
	}
	a := 1.0
	b := 0.0
	ba := l_hi
	bb := d_hi
	n := k
	for n > 0 {
		if (n & 1) != 0 {
			if !ar.f64_is_finite_bits(ba) || !ar.f64_is_finite_bits(bb) {
				return f64_pos_inf()
			}
			na := 0.0 if (ba == 0.0 || a == 0.0) else ar.f64_next_up(ba * a)
			tab := 0.0 if (ba == 0.0 || b == 0.0) else ar.f64_next_up(ba * b)
			nb := ar.f64_next_up(tab + bb)
			if !ar.f64_is_finite_bits(na) || !ar.f64_is_finite_bits(nb) {
				return f64_pos_inf()
			}
			a = na
			b = nb
		}
		n >>= 1
		if n > 0 {
			if !ar.f64_is_finite_bits(ba) || !ar.f64_is_finite_bits(bb) {
				ba = f64_pos_inf()
				bb = f64_pos_inf()
			} else {
				tbb := 0.0 if (ba == 0.0 || bb == 0.0) else ar.f64_next_up(ba * bb)
				nbb := ar.f64_next_up(tbb + bb)
				nba := 0.0 if ba == 0.0 else ar.f64_next_up(ba * ba)
				if !ar.f64_is_finite_bits(nba) || !ar.f64_is_finite_bits(nbb) {
					ba = f64_pos_inf()
					bb = f64_pos_inf()
				} else {
					ba = nba
					bb = nbb
				}
			}
		}
	}
	if !ar.f64_is_finite_bits(a) || !ar.f64_is_finite_bits(b) {
		return f64_pos_inf()
	}
	tae := 0.0 if (a == 0.0 || e0_hi == 0.0) else ar.f64_next_up(a * e0_hi)
	out := ar.f64_next_up(tae + b)
	if !ar.f64_is_finite_bits(out) {
		return f64_pos_inf()
	}
	return out
}

affine_step_lo :: proc "contextless" (e0_lo, l_lo, d_lo: f64, k: u64) -> f64 {
	if k == 0 {
		return e0_lo
	}
	if e0_lo == 0.0 && d_lo == 0.0 {
		return 0.0
	}
	a := 1.0
	b := 0.0
	ba := l_lo
	bb := d_lo
	n := k
	for n > 0 {
		if (n & 1) != 0 {
			if !ar.f64_is_finite_bits(ba) || !ar.f64_is_finite_bits(bb) {
				// Positive overflow when (e0_lo > 0 || d_lo > 0) means trajectory exceeds every finite gamma.
				return f64_pos_inf()
			}
			na := 0.0 if (ba == 0.0 || a == 0.0) else max(0.0, ar.f64_next_down(ba * a))
			tab := 0.0 if (ba == 0.0 || b == 0.0) else max(0.0, ar.f64_next_down(ba * b))
			nb := max(0.0, ar.f64_next_down(tab + bb))
			if !ar.f64_is_finite_bits(na) || !ar.f64_is_finite_bits(nb) {
				return f64_pos_inf()
			}
			a = na
			b = nb
		}
		n >>= 1
		if n > 0 {
			if !ar.f64_is_finite_bits(ba) || !ar.f64_is_finite_bits(bb) {
				ba = f64_pos_inf()
				bb = f64_pos_inf()
			} else {
				tbb := 0.0 if (ba == 0.0 || bb == 0.0) else max(0.0, ar.f64_next_down(ba * bb))
				nbb := max(0.0, ar.f64_next_down(tbb + bb))
				nba := 0.0 if ba == 0.0 else max(0.0, ar.f64_next_down(ba * ba))
				if !ar.f64_is_finite_bits(nba) || !ar.f64_is_finite_bits(nbb) {
					ba = f64_pos_inf()
					bb = f64_pos_inf()
				} else {
					ba = nba
					bb = nbb
				}
			}
		}
	}
	if !ar.f64_is_finite_bits(a) || !ar.f64_is_finite_bits(b) {
		return f64_pos_inf()
	}
	tae := 0.0 if (a == 0.0 || e0_lo == 0.0) else max(0.0, ar.f64_next_down(a * e0_lo))
	out := max(0.0, ar.f64_next_down(tae + b))
	if !ar.f64_is_finite_bits(out) {
		return f64_pos_inf()
	}
	return out
}

// Certified Lyapunov horizon [h_safe_lo, h_break_hi] with ZERO libm log() calls.
lyapunov_horizon_certified :: proc "contextless" (e0, gamma, l_lip, d_drift: f64, k_cap: u64 = 1_000_000) -> Lyapunov_Result {
	if !ar.f64_is_finite_bits(e0) || !ar.f64_is_finite_bits(gamma) ||
	   !ar.f64_is_finite_bits(l_lip) || !ar.f64_is_finite_bits(d_drift) ||
	   e0 < 0.0 || gamma <= 0.0 || l_lip < 0.0 || d_drift < 0.0 {
		return Lyapunov_Result{status = .Refused_Invalid_Input}
	}
	if e0 > gamma {
		return Lyapunov_Result{status = .Broken_Now, h_safe_lo = 0, h_break_hi = 0}
	}
	if e0 == 0.0 && d_drift == 0.0 {
		return Lyapunov_Result{status = .Infinite_Attractor_Horizon, h_safe_lo = k_cap, h_break_hi = k_cap}
	}
	if l_lip == 1.0 && d_drift == 0.0 {
		return Lyapunov_Result{status = .Infinite_Attractor_Horizon, h_safe_lo = k_cap, h_break_hi = k_cap}
	}
	if l_lip < 1.0 {
		one_minus_lo := ar.f64_next_down(1.0 - l_lip)
		if one_minus_lo > 0.0 {
			e_inf_hi := 0.0 if d_drift == 0.0 else ar.f64_next_up(d_drift / one_minus_lo)
			if ar.f64_is_finite_bits(e_inf_hi) && e_inf_hi < gamma {
				return Lyapunov_Result{status = .Infinite_Attractor_Horizon, h_safe_lo = k_cap, h_break_hi = k_cap}
			}
		}
	}

	// Binary search largest k <= k_cap with affine_step_hi <= gamma (NEVER overestimates).
	h_safe := u64(0)
	if affine_step_hi(e0, l_lip, d_drift, k_cap) <= gamma {
		h_safe = k_cap
	} else {
		lo := u64(0)
		hi := k_cap
		for lo + 1 < hi {
			mid := lo + ((hi - lo) >> 1)
			if affine_step_hi(e0, l_lip, d_drift, mid) <= gamma {
				lo = mid
			} else {
				hi = mid
			}
		}
		h_safe = lo
	}

	// Binary search smallest k <= k_cap with affine_step_lo > gamma (NEVER underestimates break).
	h_break := k_cap + 1
	if affine_step_lo(e0, l_lip, d_drift, k_cap) > gamma {
		lo2 := u64(0)
		hi2 := k_cap
		for lo2 + 1 < hi2 {
			mid := lo2 + ((hi2 - lo2) >> 1)
			if affine_step_lo(e0, l_lip, d_drift, mid) > gamma {
				hi2 = mid
			} else {
				lo2 = mid
			}
		}
		h_break = hi2
	}

	return Lyapunov_Result{
		status     = .Finite_Horizon,
		h_safe_lo  = h_safe,
		h_break_hi = h_break,
	}
}

// ============================================================================
// Overflow-Free i128 -> Outward Q40 Shield (max width <= 1 ULP_Q40 = 2^-40)
// ============================================================================

Q40_SHIFT       :: u64(40)
Q40_INT_LIMIT   :: i128(1) << 86
RAT_EXACT_LIMIT :: (i128(1) << 62) - 1
FAST_DEN_LIMIT  :: i128(1) << 87

rat_to_q40_loop :: proc "contextless" (num, den: i128) -> (Q40_Interval, Q40_Status) {
	if den <= 0 {
		return {}, .Refused_Zero_Or_Neg_Den
	}
	// Exact Euclidean split toward -infinity: num = q * den + r, 0 <= r < den.
	q := num / den
	r := num - q * den
	if r < 0 {
		q -= 1
		r += den
	}
	if q >= Q40_INT_LIMIT || q <= -Q40_INT_LIMIT {
		return {}, .Q40_Range_Overflow
	}
	// 40-step u128 long division: 2*r < 2*den <= 2*(2^127 - 1) -> zero intermediate overflow!
	ru := u128(r)
	du := u128(den)
	frac := u128(0)
	for i := 0; i < 40; i += 1 {
		ru <<= 1
		frac <<= 1
		if ru >= du {
			ru -= du
			frac |= 1
		}
	}
	lo := (q << Q40_SHIFT) + i128(frac)
	hi := lo if ru == 0 else lo + 1
	status := Q40_Status.Exact_Rational
	if num > RAT_EXACT_LIMIT || num < -RAT_EXACT_LIMIT || den > RAT_EXACT_LIMIT {
		status = .Outward_Q40
	}
	return Q40_Interval{lo_q40 = lo, hi_q40 = hi}, status
}

// Hillclimb Rung H5b: single u128 divide fast path when den <= 2^87, falling back to 40-step loop.
rat_to_q40 :: proc "contextless" (num, den: i128) -> (Q40_Interval, Q40_Status) {
	if den <= 0 {
		return {}, .Refused_Zero_Or_Neg_Den
	}
	if den > FAST_DEN_LIMIT {
		return rat_to_q40_loop(num, den)
	}
	q := num / den
	r := num - q * den
	if r < 0 {
		q -= 1
		r += den
	}
	if q >= Q40_INT_LIMIT || q <= -Q40_INT_LIMIT {
		return {}, .Q40_Range_Overflow
	}
	// Since r < den <= 2^87, r << 40 < 2^127 -> fits strictly in u128 with zero overflow!
	scaled_r := u128(r) << Q40_SHIFT
	du := u128(den)
	frac := scaled_r / du
	rem := scaled_r - frac * du
	lo := (q << Q40_SHIFT) + i128(frac)
	hi := lo if rem == 0 else lo + 1
	status := Q40_Status.Exact_Rational
	if num > RAT_EXACT_LIMIT || num < -RAT_EXACT_LIMIT || den > RAT_EXACT_LIMIT {
		status = .Outward_Q40
	}
	return Q40_Interval{lo_q40 = lo, hi_q40 = hi}, status
}

package horizon_ocellus

import ar "../../eye_arith"
import abi "../../ocellus_abi"

// ============================================================================
// Saturation Ceiling, Shell-Lapse, and Two-Radius Drift Enclosures
// All bounds use outward-rounded interval arithmetic with zero libm trust
// and fail-closed refusal on invalid domains, NaN/Inf, or straddling walls.
// ============================================================================

@(private="file")
refuse_sat :: proc "contextless" (mode: u8, err: Horizon_Error, cost: u32) -> Saturation_Ceiling {
	return Saturation_Ceiling{
		mode       = mode,
		verdict    = .Refused,
		err        = err,
		belnap     = .Neither,
		flags      = abi.OCELLUS_FLAG_SLIP_QUARANTINED,
		probe_cost = cost,
	}
}

// Scale-doubling (T, 2T) ceiling around:
//   A_2 * (1 + A_1/H)^2 = 4 * A_1
//   H = A_1 / (2*sqrt(A_1/A_2) - 1)
// Rationalized (cancellation-free near A_2 = 4*A_1):
//   H = A_1 * A_2 * (2*sqrt(A_1/A_2) + 1) / (4*A_1 - A_2)
// Exact verified monotonicity on 0 < A_1 < A_2 < 4*A_1:
//   dH/dA_1 < 0, dH/dA_2 > 0
//   => H_lo from (a1.hi, a2.lo), H_hi from (a1.lo, a2.hi).
// Deficit bound: r = A_2 / (4*A_1), f = A_1 / H => 0 <= 1 - r <= 2*f.
saturation_doubling_ceiling :: proc "contextless" (a1, a2: Interval_F64) -> Saturation_Ceiling {
	if !ar.f64_is_finite_bits(a1.lo) || !ar.f64_is_finite_bits(a1.hi) ||
	   !ar.f64_is_finite_bits(a2.lo) || !ar.f64_is_finite_bits(a2.hi) {
		return refuse_sat(SAT_MODE_SCALE_DOUBLING, .Non_Finite_Input, COST_SATURATION_CEIL)
	}
	if a1.lo > a1.hi || a2.lo > a2.hi {
		return refuse_sat(SAT_MODE_SCALE_DOUBLING, .Inverted_Interval, COST_SATURATION_CEIL)
	}
	if a1.lo <= 0.0 {
		return refuse_sat(SAT_MODE_SCALE_DOUBLING, .Invalid_A1, COST_SATURATION_CEIL)
	}
	// Hard refusal if any point in a1 x a2 has A_2 <= A_1.
	if a2.lo <= a1.hi {
		return refuse_sat(SAT_MODE_SCALE_DOUBLING, .Invalid_A2_Low, COST_SATURATION_CEIL)
	}
	// Hard refusal if any point in a1 x a2 reaches or straddles A_2 = 4 * A_1.
	four_a1_lo := iv_mul_nonneg(interval_point(4.0), interval_point(a1.lo))
	if !ar.interval_valid(four_a1_lo) {
		return refuse_sat(SAT_MODE_SCALE_DOUBLING, .Overflow_Bound, COST_SATURATION_CEIL)
	}
	if a2.hi >= four_a1_lo.lo {
		return refuse_sat(SAT_MODE_SCALE_DOUBLING, .Invalid_A2_Horizon, COST_SATURATION_CEIL)
	}

	// Lower bound H_lo at (a1.hi, a2.lo)
	h_lo_iv := eval_h_rationalized(a1.hi, a2.lo)
	// Upper bound H_hi at (a1.lo, a2.hi)
	h_hi_iv := eval_h_rationalized(a1.lo, a2.hi)
	if !ar.interval_valid(h_lo_iv) || !ar.interval_valid(h_hi_iv) {
		return refuse_sat(SAT_MODE_SCALE_DOUBLING, .Overflow_Bound, COST_SATURATION_CEIL)
	}
	if h_lo_iv.lo <= 0.0 || h_hi_iv.hi < h_lo_iv.lo {
		return refuse_sat(SAT_MODE_SCALE_DOUBLING, .Overflow_Bound, COST_SATURATION_CEIL)
	}

	// Enclosure of r = A_2 / (4 * A_1): min at (a1.hi, a2.lo), max at (a1.lo, a2.hi)
	four_a1_hi := iv_mul_nonneg(interval_point(4.0), interval_point(a1.hi))
	if !ar.interval_valid(four_a1_hi) {
		return refuse_sat(SAT_MODE_SCALE_DOUBLING, .Overflow_Bound, COST_SATURATION_CEIL)
	}
	r_lo_iv := iv_div_nonneg_pos(interval_point(a2.lo), four_a1_hi)
	r_hi_iv := iv_div_nonneg_pos(interval_point(a2.hi), four_a1_lo)
	if !ar.interval_valid(r_lo_iv) || !ar.interval_valid(r_hi_iv) {
		return refuse_sat(SAT_MODE_SCALE_DOUBLING, .Overflow_Bound, COST_SATURATION_CEIL)
	}

	// Cancellation-free upper bound on 1 - r = (4*A_1 - A_2) / (4*A_1), maximized at (a1.hi, a2.lo).
	gap_max := iv_sub(four_a1_hi, interval_point(a2.lo))
	deficit_iv := iv_div_nonneg_pos(gap_max, four_a1_hi)
	// f = A_1 / H = (4*A_1 - A_2) / (A_2 + 2*sqrt(A_1*A_2)), maximized at (a1.hi, a2.lo).
	sqrt_prod := iv_sqrt(iv_mul_nonneg(interval_point(a1.hi), interval_point(a2.lo)))
	f_den := iv_add(interval_point(a2.lo), iv_mul_nonneg(interval_point(2.0), sqrt_prod))
	f_max_iv := iv_div_nonneg_pos(gap_max, f_den)
	if !ar.interval_valid(deficit_iv) || !ar.interval_valid(f_max_iv) {
		// Fallback for huge A_1*A_2 overflow: use a1.hi / h_lo_iv.lo
		f_max_iv = iv_div_nonneg_pos(interval_point(a1.hi), interval_point(h_lo_iv.lo))
		if !ar.interval_valid(deficit_iv) || !ar.interval_valid(f_max_iv) {
			return refuse_sat(SAT_MODE_SCALE_DOUBLING, .Overflow_Bound, COST_SATURATION_CEIL)
		}
	}

	return Saturation_Ceiling{
		h_lo       = h_lo_iv.lo,
		h_hi       = h_hi_iv.hi,
		r_lo       = r_lo_iv.lo,
		r_hi       = min(r_hi_iv.hi, 1.0),
		deficit_hi = deficit_iv.hi,
		f_hi       = f_max_iv.hi,
		mode       = SAT_MODE_SCALE_DOUBLING,
		verdict    = .Certified,
		err        = .None,
		belnap     = .True,
		flags      = abi.OCELLUS_FLAG_IS_DERIVED,
		probe_cost = COST_SATURATION_CEIL,
	}
}

@(private="file")
eval_h_rationalized :: proc "contextless" (a1, a2: f64) -> Interval_F64 {
	// Primary cancellation-free form: H = A_1 * (2*sqrt(A_1/A_2) + 1) / (4*(A_1/A_2) - 1)
	// Scaled by A_2 to use Sterbenz-exact (4*A_1 - A_2):
	//   ratio = A_1 / A_2
	//   num   = A_1 * (2*sqrt(ratio) + 1)
	//   den   = (4*A_1 - A_2) / A_2
	// Wait: dividing num by den directly avoids A_1*A_2 overflow when A_1, A_2 > 1e155!
	p_a1 := interval_point(a1)
	p_a2 := interval_point(a2)
	ratio := iv_div_nonneg_pos(p_a1, p_a2)
	if !ar.interval_valid(ratio) {
		return interval_nan()
	}
	s := iv_sqrt(ratio)
	two_s_p1 := iv_add(iv_mul_nonneg(interval_point(2.0), s), interval_point(1.0))
	num := iv_mul_nonneg(p_a1, two_s_p1)
	four_a1 := iv_mul_nonneg(interval_point(4.0), p_a1)
	gap := iv_sub(four_a1, p_a2)
	if !ar.interval_valid(gap) || gap.lo <= 0.0 {
		return interval_nan()
	}
	den := iv_div_nonneg_pos(gap, p_a2)
	if !ar.interval_valid(den) || den.lo <= 0.0 {
		return interval_nan()
	}
	return iv_div_nonneg_pos(num, den)
}

// Shell-lapse enclosure:
//   a_lo / (1 - z_lo^2) <= H <= a_hi / (1 - z_hi^2)
// Uses (1 - z)*(1 + z) factorization (Sterbenz-exact for z in [0.5, 1)).
// Strictly refuses z_hi >= 1.0, z_lo < 0.0, a_lo <= 0.0, or non-finite/inverted intervals.
saturation_shell_lapse :: proc "contextless" (a, z: Interval_F64) -> Saturation_Ceiling {
	if !ar.f64_is_finite_bits(a.lo) || !ar.f64_is_finite_bits(a.hi) ||
	   !ar.f64_is_finite_bits(z.lo) || !ar.f64_is_finite_bits(z.hi) {
		return refuse_sat(SAT_MODE_SHELL_LAPSE, .Non_Finite_Input, COST_SHELL_LAPSE)
	}
	if a.lo > a.hi || z.lo > z.hi {
		return refuse_sat(SAT_MODE_SHELL_LAPSE, .Inverted_Interval, COST_SHELL_LAPSE)
	}
	if a.lo <= 0.0 {
		return refuse_sat(SAT_MODE_SHELL_LAPSE, .Invalid_Lapse_A, COST_SHELL_LAPSE)
	}
	if z.lo < 0.0 || z.hi >= 1.0 {
		return refuse_sat(SAT_MODE_SHELL_LAPSE, .Invalid_Lapse_Z, COST_SHELL_LAPSE)
	}

	one := interval_point(1.0)
	d_lo_iv := iv_mul_nonneg(iv_sub(one, interval_point(z.lo)), iv_add(one, interval_point(z.lo)))
	d_hi_iv := iv_mul_nonneg(iv_sub(one, interval_point(z.hi)), iv_add(one, interval_point(z.hi)))
	if !ar.interval_valid(d_lo_iv) || !ar.interval_valid(d_hi_iv) || d_lo_iv.lo <= 0.0 || d_hi_iv.lo <= 0.0 {
		return refuse_sat(SAT_MODE_SHELL_LAPSE, .Invalid_Lapse_Z, COST_SHELL_LAPSE)
	}
	h_lo_iv := iv_div_nonneg_pos(interval_point(a.lo), interval_point(d_lo_iv.hi))
	h_hi_iv := iv_div_nonneg_pos(interval_point(a.hi), interval_point(d_hi_iv.lo))
	if !ar.interval_valid(h_lo_iv) || !ar.interval_valid(h_hi_iv) || h_hi_iv.hi < h_lo_iv.lo {
		return refuse_sat(SAT_MODE_SHELL_LAPSE, .Overflow_Bound, COST_SHELL_LAPSE)
	}

	return Saturation_Ceiling{
		h_lo       = h_lo_iv.lo,
		h_hi       = h_hi_iv.hi,
		mode       = SAT_MODE_SHELL_LAPSE,
		verdict    = .Certified,
		err        = .None,
		belnap     = .True,
		flags      = abi.OCELLUS_FLAG_IS_DERIVED,
		probe_cost = COST_SHELL_LAPSE,
	}
}

// Two-radius drift enclosure:
//   |H_rate - c / r_0| <= eps / (r_0 * t_lo)
// Strictly refuses r_0 <= 0, t_lo <= 0, eps < 0, or non-finite inputs.
saturation_two_radius_drift :: proc "contextless" (c, r_0, eps, t_lo: f64) -> Saturation_Ceiling {
	if !ar.f64_is_finite_bits(c) || !ar.f64_is_finite_bits(r_0) ||
	   !ar.f64_is_finite_bits(eps) || !ar.f64_is_finite_bits(t_lo) {
		return refuse_sat(SAT_MODE_TWO_RADIUS_DRIFT, .Non_Finite_Input, COST_TWO_RADIUS_DRIFT)
	}
	if r_0 <= 0.0 || t_lo <= 0.0 || eps < 0.0 {
		return refuse_sat(SAT_MODE_TWO_RADIUS_DRIFT, .Invalid_Drift_Param, COST_TWO_RADIUS_DRIFT)
	}

	center := iv_div_signed_pos(interval_point(c), interval_point(r_0))
	denom := iv_mul_nonneg(interval_point(r_0), interval_point(t_lo))
	if !ar.interval_valid(center) || !ar.interval_valid(denom) || denom.lo <= 0.0 {
		return refuse_sat(SAT_MODE_TWO_RADIUS_DRIFT, .Overflow_Bound, COST_TWO_RADIUS_DRIFT)
	}
	rad := iv_div_nonneg_pos(interval_point(eps), denom)
	if !ar.interval_valid(rad) {
		return refuse_sat(SAT_MODE_TWO_RADIUS_DRIFT, .Overflow_Bound, COST_TWO_RADIUS_DRIFT)
	}
	h_lo_iv := iv_sub(center, interval_point(rad.hi))
	h_hi_iv := iv_add(center, interval_point(rad.hi))
	if !ar.interval_valid(h_lo_iv) || !ar.interval_valid(h_hi_iv) {
		return refuse_sat(SAT_MODE_TWO_RADIUS_DRIFT, .Overflow_Bound, COST_TWO_RADIUS_DRIFT)
	}

	return Saturation_Ceiling{
		h_lo       = h_lo_iv.lo,
		h_hi       = h_hi_iv.hi,
		mode       = SAT_MODE_TWO_RADIUS_DRIFT,
		verdict    = .Certified,
		err        = .None,
		belnap     = .True,
		flags      = abi.OCELLUS_FLAG_IS_DERIVED,
		probe_cost = COST_TWO_RADIUS_DRIFT,
	}
}

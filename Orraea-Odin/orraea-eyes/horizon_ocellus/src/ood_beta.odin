package horizon_ocellus

import "core:simd"
import ar "../../eye_arith"

// ============================================================================
// Beta(m/2, (d-m)/2) Random-Subspace Null Calibration + Joint Participation /
// Score-Margin OOD Gate + Vectorized #simd[4]f64 Norm/Participation Kernel.
//
// Mathematical highlights:
// - For u ~ Uniform(S^{d-1}) and fixed m-dim subspace W:
//     X = ||P_W u||_2^2 ~ Beta(m/2, (d-m)/2)
//     mu  = m / d
//     var = 2*m*(d - m) / (d^2 * (d + 2))
// - Exact finite-sum reduction for even m (a = m/2 integer):
//     P(X >= x) = (1 - x)^b * sum_{j=0}^{a-1} [prod_{i=0}^{j-1}(b+i)/(i+1)] x^j
//   Zero lgamma, zero truncation error, pure directed interval arithmetic.
//   (Only 8 iterations for m=16, d=768!)
// - Exact Euler positive series with rigorous geometric remainder bound for odd m
//   (all terms positive; ratio strictly < 1 on 100% of (0,1); no lgamma needed!).
// ============================================================================

beta_moments_interval :: proc "contextless" (m, d: u32) -> (mu, variance: Interval_F64, err: Horizon_Error) {
	if m == 0 || d < 2 || m >= d {
		return interval_nan(), interval_nan(), .Invalid_OOD_Dim
	}
	mf := iv_from_u64(u64(m))
	df := iv_from_u64(u64(d))
	dmf := iv_from_u64(u64(d - m))
	dp2 := iv_from_u64(u64(d) + 2)
	mu = iv_div_nonneg_pos(mf, df)
	num := iv_mul_nonneg(interval_point(2.0), iv_mul_nonneg(mf, dmf))
	den := iv_mul_nonneg(iv_mul_nonneg(df, df), dp2)
	variance = iv_div_nonneg_pos(num, den)
	if !ar.interval_valid(mu) || !ar.interval_valid(variance) {
		return interval_nan(), interval_nan(), .Overflow_Bound
	}
	return mu, variance, .None
}

// Certified Cantelli one-sided upper tail quantile bound:
//   mu + sqrt(var * (1 - alpha) / alpha), clamped to 1.0.
beta_cantelli_upper_hi :: proc "contextless" (mu, variance: Interval_F64, alpha: f64) -> (f64, Horizon_Error) {
	if !ar.f64_is_finite_bits(alpha) || alpha <= 0.0 || alpha >= 1.0 {
		return 0.0, .Invalid_OOD_Alpha
	}
	one_m_a := iv_sub(interval_point(1.0), interval_point(alpha))
	ratio := iv_div_nonneg_pos(one_m_a, interval_point(alpha))
	spread := iv_sqrt(iv_mul_nonneg(variance, ratio))
	q := iv_add(mu, spread)
	if !ar.interval_valid(q) {
		return 1.0, .None
	}
	return min(q.hi, 1.0), .None
}

@(private="file")
clamp_prob_iv :: #force_inline proc "contextless" (x: Interval_F64) -> Interval_F64 {
	lo := max(0.0, min(1.0, x.lo))
	hi := max(lo, min(1.0, x.hi))
	return Interval_F64{lo = lo, hi = hi}
}

// Exact log(B(a, b)) for a = k + 0.5 (k >= 0), b = (d-m)/2 without lgamma.
@(private="file")
ln_beta_odd_m :: proc "contextless" (m, d: u32) -> Interval_F64 {
	k := int((m - 1) / 2)
	a := f64(k) + 0.5
	if (d & 1) == 0 {
		// d even -> b = l + 0.5, B(1/2, 1/2) = pi
		l := int((d - m - 1) / 2)
		acc := iv_ln(Interval_F64{lo = pi_lo(), hi = pi_hi()})
		for i := 0; i < k; i += 1 {
			t := iv_div_nonneg_pos(interval_point(f64(i) + 0.5), interval_point(f64(i + 1)))
			acc = iv_add(acc, iv_ln(t))
		}
		for j := 0; j < l; j += 1 {
			t := iv_div_nonneg_pos(interval_point(f64(j) + 0.5), interval_point(f64(k + j + 1)))
			acc = iv_add(acc, iv_ln(t))
		}
		return acc
	}
	// d odd -> b = l (integer >= 1), B(1/2, 1) = 2
	l := int((d - m) / 2)
	acc := Interval_F64{lo = ln2_lo(), hi = ln2_hi()}
	for i := 0; i < k; i += 1 {
		t := iv_div_nonneg_pos(interval_point(f64(i) + 0.5), interval_point(f64(i) + 1.5))
		acc = iv_add(acc, iv_ln(t))
	}
	for j := 1; j < l; j += 1 {
		t := iv_div_nonneg_pos(interval_point(f64(j)), interval_point(a + f64(j)))
		acc = iv_add(acc, iv_ln(t))
	}
	return acc
}

// Certified outward enclosure of P(Beta(m/2, (d-m)/2) >= x) = 1 - I_x(a, b).
beta_upper_tail_interval :: proc "contextless" (m, d: u32, x: f64) -> (Interval_F64, Horizon_Error) {
	if m == 0 || d < 2 || m >= d {
		return interval_nan(), .Invalid_OOD_Dim
	}
	if !ar.f64_is_finite_bits(x) || x < 0.0 || x > 1.0 {
		return interval_nan(), .Invalid_OOD_Score
	}
	if x == 0.0 {
		return Interval_F64{lo = 1.0, hi = 1.0}, .None
	}
	if x == 1.0 {
		return Interval_F64{lo = 0.0, hi = 0.0}, .None
	}

	px := interval_point(x)
	py := iv_sub(interval_point(1.0), px)
	if !ar.interval_valid(py) || py.lo < 0.0 {
		py.lo = max(0.0, py.lo)
	}
	if py.hi == 0.0 {
		return Interval_F64{lo = 0.0, hi = 0.0}, .None
	}

	// Fast exact finite-sum reduction for even m (a = m/2 integer >= 1).
	if (m & 1) == 0 {
		a_int := int(m / 2)
		b_int := u32((d - m) / 2)
		b_half := ((d - m) & 1) == 1
		b_iv := iv_from_u64(u64(d - m))
		b_iv = iv_div_nonneg_pos(b_iv, interval_point(2.0))

		// Attempt direct non-log path first (ultra-fast, 8 iterations for m=16).
		base := iv_pow_u32(py, b_int)
		if b_half && ar.interval_valid(base) {
			base = iv_mul_nonneg(base, iv_sqrt(py))
		}
		if ar.interval_valid(base) && base.lo > pow2_f64(-850) {
			sum := interval_point(1.0)
			term := interval_point(1.0)
			direct_ok := true
			for j := 1; j < a_int; j += 1 {
				num_f := iv_add(b_iv, interval_point(f64(j - 1)))
				step := iv_div_nonneg_pos(iv_mul_nonneg(num_f, px), interval_point(f64(j)))
				term = iv_mul_nonneg(term, step)
				sum = iv_add(sum, term)
				if !ar.interval_valid(term) || !ar.interval_valid(sum) || sum.hi > pow2_f64(900) {
					direct_ok = false
					break
				}
			}
			if direct_ok {
				out := iv_mul_nonneg(base, sum)
				if ar.interval_valid(out) {
					return clamp_prob_iv(out), .None
				}
			}
		}

		// Log-space exact finite-sum fallback (immune to underflow/overflow for huge d or m).
		if py.lo <= 0.0 {
			return Interval_F64{lo = 0.0, hi = min_subnormal_f64()}, .None
		}
		ln_base := ar.interval_mul(b_iv, iv_ln(py))
		ln_x := iv_ln(px)
		if !ar.interval_valid(ln_base) || !ar.interval_valid(ln_x) {
			return Interval_F64{lo = 0.0, hi = 1.0}, .None
		}
		ln_coeff := interval_point(0.0)
		total := iv_exp(ln_base)
		if !ar.interval_valid(total) {
			total = Interval_F64{lo = 0.0, hi = 1.0}
		}
		for j := 1; j < a_int; j += 1 {
			ln_step := iv_sub(iv_ln(iv_add(b_iv, interval_point(f64(j - 1)))), iv_ln(interval_point(f64(j))))
			ln_coeff = iv_add(ln_coeff, iv_add(ln_step, ln_x))
			t := iv_exp(iv_add(ln_base, ln_coeff))
			if !ar.interval_valid(t) {
				return Interval_F64{lo = 0.0, hi = 1.0}, .None
			}
			total = iv_add(total, t)
			if !ar.interval_valid(total) {
				return Interval_F64{lo = 0.0, hi = 1.0}, .None
			}
		}
		return clamp_prob_iv(total), .None
	}

	// Odd m path: Euler positive series with exact geometric remainder bound.
	a := iv_div_nonneg_pos(iv_from_u64(u64(m)), interval_point(2.0))
	b := iv_div_nonneg_pos(iv_from_u64(u64(d - m)), interval_point(2.0))
	ab := iv_add(a, b)
	ln_b_fn := ln_beta_odd_m(m, d)
	if !ar.interval_valid(ln_b_fn) || py.lo <= 0.0 {
		return Interval_F64{lo = 0.0, hi = 1.0}, .None
	}
	mu := f64(m) / f64(d)
	ln_x := iv_ln(px)
	ln_y := iv_ln(py)
	if !ar.interval_valid(ln_x) || !ar.interval_valid(ln_y) {
		return Interval_F64{lo = 0.0, hi = 1.0}, .None
	}

	if x >= mu {
		// Upper-tail series: P(X >= x) = I_y(b, a) = lead * sum_{n>=0} [(a+b)_n / (b+1)_n] y^n
		ln_lead := iv_sub(iv_add(ar.interval_mul(b, ln_y), ar.interval_mul(a, ln_x)), iv_add(iv_ln(b), ln_b_fn))
		lead := iv_exp(ln_lead)
		if !ar.interval_valid(lead) {
			return Interval_F64{lo = 0.0, hi = 1.0}, .None
		}
		sum := interval_point(1.0)
		term := interval_point(1.0)
		max_iter :: 4096
		tail_lo := 0.0
		tail_hi := 1.0
		bounded := false
		for n := 0; n < max_iter; n += 1 {
			nf := interval_point(f64(n))
			ratio := iv_mul_nonneg(iv_div_nonneg_pos(iv_add(ab, nf), iv_add(iv_add(b, interval_point(1.0)), nf)), py)
			if !ar.interval_valid(ratio) {
				break
			}
			term = iv_mul_nonneg(term, ratio)
			sum = iv_add(sum, term)
			if !ar.interval_valid(term) || !ar.interval_valid(sum) {
				break
			}
			// Future ratios lie in [0, max(ratio.hi, py.hi)] (handles both a > 1 and a = 0.5!).
			r_sup := max(ratio.hi, py.hi)
			if r_sup < 1.0 {
				one_m_r := iv_sub(interval_point(1.0), interval_point(r_sup))
				if ar.interval_valid(one_m_r) && one_m_r.lo > 0.0 {
					rem := iv_div_nonneg_pos(iv_mul_nonneg(term, interval_point(r_sup)), interval_point(one_m_r.lo))
					if ar.interval_valid(rem) {
						tail_lo = 0.0
						tail_hi = rem.hi
						bounded = true
						if rem.hi <= sum.lo * pow2_f64(-48) {
							break
						}
					}
				}
			}
		}
		if !bounded {
			return Interval_F64{lo = 0.0, hi = 1.0}, .None
		}
		full_sum := Interval_F64{lo = sum.lo + tail_lo, hi = ar.f64_next_up(sum.hi + tail_hi)}
		if !ar.interval_valid(full_sum) {
			return Interval_F64{lo = 0.0, hi = 1.0}, .None
		}
		return clamp_prob_iv(iv_mul_nonneg(lead, full_sum)), .None
	}

	// Lower-tail series: I_x(a, b) = lead * sum_{n>=0} [(a+b)_n / (a+1)_n] x^n, then P = 1 - I_x.
	ln_lead := iv_sub(iv_add(ar.interval_mul(a, ln_x), ar.interval_mul(b, ln_y)), iv_add(iv_ln(a), ln_b_fn))
	lead := iv_exp(ln_lead)
	if !ar.interval_valid(lead) {
		return Interval_F64{lo = 0.0, hi = 1.0}, .None
	}
	sum := interval_point(1.0)
	term := interval_point(1.0)
	max_iter :: 4096
	tail_hi := 1.0
	bounded := false
	for n := 0; n < max_iter; n += 1 {
		nf := interval_point(f64(n))
		ratio := iv_mul_nonneg(iv_div_nonneg_pos(iv_add(ab, nf), iv_add(iv_add(a, interval_point(1.0)), nf)), px)
		if !ar.interval_valid(ratio) {
			break
		}
		term = iv_mul_nonneg(term, ratio)
		sum = iv_add(sum, term)
		if !ar.interval_valid(term) || !ar.interval_valid(sum) {
			break
		}
		r_sup := max(ratio.hi, px.hi)
		if r_sup < 1.0 {
			one_m_r := iv_sub(interval_point(1.0), interval_point(r_sup))
			if ar.interval_valid(one_m_r) && one_m_r.lo > 0.0 {
				rem := iv_div_nonneg_pos(iv_mul_nonneg(term, interval_point(r_sup)), interval_point(one_m_r.lo))
				if ar.interval_valid(rem) {
					tail_hi = rem.hi
					bounded = true
					if rem.hi <= sum.lo * pow2_f64(-48) {
						break
					}
				}
			}
		}
	}
	if !bounded {
		return Interval_F64{lo = 0.0, hi = 1.0}, .None
	}
	full_sum := Interval_F64{lo = sum.lo, hi = ar.f64_next_up(sum.hi + tail_hi)}
	cdf := clamp_prob_iv(iv_mul_nonneg(lead, full_sum))
	return clamp_prob_iv(iv_sub(interval_point(1.0), cdf)), .None
}

// Certified outward-safe upper tail quantile [q_lo, q_hi] such that:
//   P(X >= q_lo) >= alpha >= P(X >= q_hi).
beta_upper_quantile_interval :: proc "contextless" (m, d: u32, alpha: f64) -> (Interval_F64, Horizon_Error) {
	if m == 0 || d < 2 || m >= d {
		return interval_nan(), .Invalid_OOD_Dim
	}
	if !ar.f64_is_finite_bits(alpha) || alpha <= 0.0 || alpha >= 1.0 {
		return interval_nan(), .Invalid_OOD_Alpha
	}
	lo := 0.0
	hi := 1.0
	for _ in 0 ..< 64 {
		mid := lo + 0.5 * (hi - lo)
		if mid <= lo || mid >= hi {
			break
		}
		p_iv, err := beta_upper_tail_interval(m, d, mid)
		if err != .None {
			return interval_nan(), err
		}
		if p_iv.hi <= alpha {
			hi = mid
		} else if p_iv.lo >= alpha {
			lo = mid
		} else {
			// Interval p_iv straddles alpha; stop with certified enclosing bracket [lo, hi].
			break
		}
	}
	return Interval_F64{lo = lo, hi = hi}, .None
}

// Vectorized #simd[4]f64 norm, subspace projection ratio, and participation ratio kernel.
// Computes:
//   proj_ratio    = sum_{i=0..m-1} v[i]^2 / sum_{i=0..d-1} v[i]^2
//   participation = (sum v[i]^2)^2 / sum v[i]^4   (effective dimension in [1, d])
ood_vector_stats_simd :: proc "contextless" (v: []f64, m: u32) -> (proj_ratio, participation: f64, err: Horizon_Error) {
	d := len(v)
	if m == 0 || d < 2 || int(m) >= d {
		return 0.0, 0.0, .Invalid_OOD_Dim
	}
	mi := int(m)

	// Pass 1: 4-wide SIMD over subspace [0, m)
	acc_sub := simd.f64x4(0.0)
	acc_q4_sub := simd.f64x4(0.0)
	i := 0
	for ; i + 4 <= mi; i += 4 {
		x := simd.f64x4{v[i], v[i + 1], v[i + 2], v[i + 3]}
		x2 := simd.fused_mul_add(x, x, simd.f64x4(0.0))
		acc_sub = acc_sub + x2
		acc_q4_sub = simd.fused_mul_add(x2, x2, acc_q4_sub)
	}
	sub_sq := (simd.extract(acc_sub, 0) + simd.extract(acc_sub, 1)) +
	          (simd.extract(acc_sub, 2) + simd.extract(acc_sub, 3))
	q4_sum := (simd.extract(acc_q4_sub, 0) + simd.extract(acc_q4_sub, 1)) +
	          (simd.extract(acc_q4_sub, 2) + simd.extract(acc_q4_sub, 3))
	for ; i < mi; i += 1 {
		xi := v[i]
		if !ar.f64_is_finite_bits(xi) {
			return 0.0, 0.0, .Non_Finite_Input
		}
		x2 := xi * xi
		sub_sq += x2
		q4_sum += x2 * x2
	}

	// Pass 2: 4-wide SIMD over complement [m, d)
	acc_rem := simd.f64x4(0.0)
	acc_q4_rem := simd.f64x4(0.0)
	j := mi
	for ; j + 4 <= d; j += 4 {
		x := simd.f64x4{v[j], v[j + 1], v[j + 2], v[j + 3]}
		x2 := simd.fused_mul_add(x, x, simd.f64x4(0.0))
		acc_rem = acc_rem + x2
		acc_q4_rem = simd.fused_mul_add(x2, x2, acc_q4_rem)
	}
	rem_sq := (simd.extract(acc_rem, 0) + simd.extract(acc_rem, 1)) +
	          (simd.extract(acc_rem, 2) + simd.extract(acc_rem, 3))
	q4_rem := (simd.extract(acc_q4_rem, 0) + simd.extract(acc_q4_rem, 1)) +
	          (simd.extract(acc_q4_rem, 2) + simd.extract(acc_q4_rem, 3))
	for ; j < d; j += 1 {
		xj := v[j]
		if !ar.f64_is_finite_bits(xj) {
			return 0.0, 0.0, .Non_Finite_Input
		}
		x2 := xj * xj
		rem_sq += x2
		q4_rem += x2 * x2
	}

	// Explicit finiteness check (guards NaN/Inf anywhere in vector via IEEE propagation)
	total_sq := sub_sq + rem_sq
	total_q4 := q4_sum + q4_rem
	if !ar.f64_is_finite_bits(sub_sq) || !ar.f64_is_finite_bits(total_sq) || !ar.f64_is_finite_bits(total_q4) {
		return 0.0, 0.0, .Non_Finite_Input
	}
	if total_sq <= 0.0 || total_q4 <= 0.0 {
		return 0.0, 0.0, .Invalid_OOD_Vector
	}
	proj_ratio = sub_sq / total_sq
	participation = (total_sq * total_sq) / total_q4
	if !ar.f64_is_finite_bits(proj_ratio) || !ar.f64_is_finite_bits(participation) {
		return 0.0, 0.0, .Overflow_Bound
	}
	return proj_ratio, participation, .None
}

// Joint participation AND score-margin calibrated OOD gate.
// Strictly refuses raw-threshold-only OOD acceptance whenever raw_threshold <= beta_q_hi
// (i.e. falls inside the random-vector Beta(m/2, (d-m)/2) bulk at level alpha).
ood_evaluate_joint_gate :: proc "contextless" (
	m, d:              u32,
	alpha:             f64,
	obs_score:         f64,
	raw_threshold:     f64,
	score_margin:      f64,
	min_margin:        f64,
	participation:     f64,
	min_participation: f64,
	extra_cost:        u32 = 0,
) -> OOD_Calib {
	cost := COST_OOD_CALIB + extra_cost
	refuse :: proc "contextless" (m, d: u32, err: Horizon_Error, cost: u32) -> OOD_Calib {
		return OOD_Calib{
			m          = m,
			d          = d,
			probe_cost = cost,
			verdict    = .Refused,
			err        = err,
			belnap     = .Neither,
			identity   = .Refused_Fail_Closed,
		}
	}
	if !ar.f64_is_finite_bits(alpha) || !ar.f64_is_finite_bits(obs_score) ||
	   !ar.f64_is_finite_bits(raw_threshold) || !ar.f64_is_finite_bits(score_margin) ||
	   !ar.f64_is_finite_bits(min_margin) || !ar.f64_is_finite_bits(participation) ||
	   !ar.f64_is_finite_bits(min_participation) {
		return refuse(m, d, .Non_Finite_Input, cost)
	}
	if obs_score < 0.0 || obs_score > 1.0 || raw_threshold < 0.0 || raw_threshold > 1.0 {
		return refuse(m, d, .Invalid_OOD_Score, cost)
	}
	if min_margin < 0.0 || min_participation < 1.0 || participation < 0.0 {
		return refuse(m, d, .Invalid_OOD_Vector, cost)
	}
	mu_iv, var_iv, m_err := beta_moments_interval(m, d)
	if m_err != .None {
		return refuse(m, d, m_err, cost)
	}
	cant_hi, c_err := beta_cantelli_upper_hi(mu_iv, var_iv, alpha)
	if c_err != .None {
		return refuse(m, d, c_err, cost)
	}
	q_iv, q_err := beta_upper_quantile_interval(m, d, alpha)
	if q_err != .None {
		return refuse(m, d, q_err, cost)
	}
	p_iv, p_err := beta_upper_tail_interval(m, d, obs_score)
	if p_err != .None {
		return refuse(m, d, p_err, cost)
	}

	bulk_hit := raw_threshold <= q_iv.hi
	out := OOD_Calib{
		mu                = 0.5 * (mu_iv.lo + mu_iv.hi),
		variance          = 0.5 * (var_iv.lo + var_iv.hi),
		cantelli_q_hi     = cant_hi,
		beta_q_lo         = q_iv.lo,
		beta_q_hi         = q_iv.hi,
		p_upper_hi        = p_iv.hi,
		obs_score         = obs_score,
		m                 = m,
		d                 = d,
		alpha             = alpha,
		raw_threshold     = raw_threshold,
		score_margin      = score_margin,
		min_margin        = min_margin,
		participation     = participation,
		min_participation = min_participation,
		probe_cost        = cost,
		bulk_collision    = bulk_hit,
	}

	// Refuse raw-threshold-only acceptance whenever threshold collides with Beta bulk.
	if bulk_hit {
		out.accepted_ood = false
		out.verdict = .Refused
		out.err = .None
		out.belnap = .Neither
		out.identity = .Refused_Fail_Closed
		return out
	}

	// Joint gate: calibrated Beta tail + score margin + effective participation.
	if obs_score > q_iv.hi && p_iv.hi <= alpha && score_margin >= min_margin && participation >= min_participation {
		out.accepted_ood = true
		out.verdict = .Certified
		out.err = .None
		out.belnap = .True
		out.identity = .Unresolved_Identity
		return out
	}

	out.accepted_ood = false
	out.verdict = .Certified
	out.err = .None
	out.belnap = .False
	out.identity = .Unresolved_Identity
	return out
}

// Convenience wrapper taking a raw vector v (bills COST_OOD_VEC_SCAN in addition to COST_OOD_CALIB).
ood_evaluate_vector_gate :: proc "contextless" (
	v:                 []f64,
	m:                 u32,
	alpha:             f64,
	raw_threshold:     f64,
	score_margin:      f64,
	min_margin:        f64,
	min_participation: f64,
) -> OOD_Calib {
	proj, part, err := ood_vector_stats_simd(v, m)
	if err != .None {
		return OOD_Calib{
			m          = m,
			d          = u32(len(v)),
			probe_cost = COST_OOD_VEC_SCAN,
			verdict    = .Refused,
			err        = err,
			belnap     = .Neither,
			identity   = .Refused_Fail_Closed,
		}
	}
	return ood_evaluate_joint_gate(
		m, u32(len(v)), alpha, proj, raw_threshold,
		score_margin, min_margin, part, min_participation,
		COST_OOD_VEC_SCAN,
	)
}

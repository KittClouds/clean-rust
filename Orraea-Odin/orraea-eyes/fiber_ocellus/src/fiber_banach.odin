package fiber_ocellus

import ar "../../eye_arith"

// ============================================================================
// Blade 1 · [Threads of Fate] — Curved Continuation Fibers
// 1. Discrete Inertia Chart (p0, p1, p0') breaking Cave-of-Twins collisions.
// 2. Chained Sherman-Morrison + Zero-Magic-Constant Rump/Banach Nonlinear Shield
//    for F(x) = M_true x + phi(x) = b with phi(x)_i = alpha * x_i^2 / (1 + x_i^2),
//    exact Lipschitz L_phi <= 0.65 * |alpha| (zero libm sin/exp, zero ad-hoc slack).
// 3. Hillclimb Rung H2: optional iterative-refinement polish step before directed
//    residual enclosure (still zero trust in B; zero magic constants).
// ============================================================================

f64_nan :: proc "contextless" () -> f64 {
	return transmute(f64)u64(0x7ff8_0000_0000_0000)
}

f64_pos_inf :: proc "contextless" () -> f64 {
	return transmute(f64)u64(0x7ff0_0000_0000_0000)
}

iv_point :: proc "contextless" (x: f64) -> ar.Interval_F64 {
	if !ar.f64_is_finite_bits(x) {
		return ar.Interval_F64{lo = f64_nan(), hi = f64_nan()}
	}
	return ar.Interval_F64{lo = x, hi = x}
}

iv_abs_hi :: proc "contextless" (x: ar.Interval_F64) -> f64 {
	if !ar.interval_valid(x) {
		return f64_nan()
	}
	return max(abs(x.lo), abs(x.hi))
}

// Directed outward division for strictly positive denominator b.lo > 0.
iv_div_pos :: proc "contextless" (a, b: ar.Interval_F64) -> (ar.Interval_F64, bool) {
	if !ar.interval_valid(a) || !ar.interval_valid(b) || b.lo <= 0.0 {
		return ar.Interval_F64{lo = f64_nan(), hi = f64_nan()}, false
	}
	p0 := a.lo / b.lo
	p1 := a.lo / b.hi
	p2 := a.hi / b.lo
	p3 := a.hi / b.hi
	if !ar.f64_is_finite_bits(p0) || !ar.f64_is_finite_bits(p1) ||
	   !ar.f64_is_finite_bits(p2) || !ar.f64_is_finite_bits(p3) {
		return ar.Interval_F64{lo = f64_nan(), hi = f64_nan()}, false
	}
	lo := ar.f64_next_down(min(p0, p1, p2, p3))
	hi := ar.f64_next_up(max(p0, p1, p2, p3))
	if !ar.f64_is_finite_bits(lo) || !ar.f64_is_finite_bits(hi) {
		return ar.Interval_F64{lo = f64_nan(), hi = f64_nan()}, false
	}
	return ar.Interval_F64{lo = lo, hi = hi}, true
}

// Outward-rounded rational product for simple interval mul (safe against overflow).
iv_mul_dir :: proc "contextless" (a, b: ar.Interval_F64) -> (ar.Interval_F64, bool) {
	res := ar.interval_mul(a, b)
	if !ar.interval_valid(res) {
		return res, false
	}
	return res, true
}

// Exact predictive inertia triplet (p0, p1, p0'): p1 - p0' = 1 / (alpha + beta + 1).
inertia_from_counts :: proc "contextless" (alpha, beta: u64) -> (Inertia_Triplet, bool) {
	// Guard u64 overflow in alpha + beta + 1.
	if alpha == max(u64) || beta > max(u64) - alpha - 1 {
		return {}, false
	}
	mass := alpha + beta
	if mass == 0 {
		return {}, false
	}
	mass1 := f64(mass + 1)
	return Inertia_Triplet{
		p0       = f64(alpha) / f64(mass),
		p1       = f64(alpha + 1) / mass1,
		p0_prime = f64(alpha) / mass1,
		alpha    = alpha,
		beta     = beta,
	}, true
}

// Exact integer Cave-of-Twins check: returns true iff two triplets have identical
// present base mean p0 = a1/(a1+b1) == a2/(a2+b2) YET distinct continuation inertia!
inertia_split_twins :: proc "contextless" (a, b: Inertia_Triplet) -> (same_base: bool, split_on_fiber: bool, ok: bool) {
	if a.alpha == max(u64) || a.beta > max(u64) - a.alpha || a.alpha + a.beta == 0 {
		return false, false, false
	}
	if b.alpha == max(u64) || b.beta > max(u64) - b.alpha || b.alpha + b.beta == 0 {
		return false, false, false
	}
	ma := u128(a.alpha) + u128(a.beta)
	mb := u128(b.alpha) + u128(b.beta)
	// Exact cross-multiplication: a.alpha / ma == b.alpha / mb
	same_base = (u128(a.alpha) * mb) == (u128(b.alpha) * ma)
	// Exact gap p1 - p0' = 1 / (mass + 1) distinguishes iff masses differ or alphas differ.
	split_on_fiber = (ma != mb) || (a.alpha != b.alpha)
	return same_base, split_on_fiber, true
}

// Algebraic saturation nonlinearity: phi(x) = alpha * x^2 / (1 + x^2).
// |phi'(x)| = |alpha * 2x / (1+x^2)^2| <= alpha * 3*sqrt(3)/8 < 0.65 * |alpha|.
phi_eval_f64 :: proc "contextless" (x, alpha: f64) -> f64 {
	x2 := x * x
	return alpha * (x2 / (1.0 + x2))
}

phi_eval_iv :: proc "contextless" (x_val, alpha: f64) -> (ar.Interval_F64, bool) {
	if !ar.f64_is_finite_bits(x_val) || !ar.f64_is_finite_bits(alpha) {
		return {}, false
	}
	xv := iv_point(x_val)
	x2, ok1 := iv_mul_dir(xv, xv)
	if !ok1 {
		return {}, false
	}
	// Guarantee x2.lo >= 0 since square of any real is nonnegative.
	if x2.lo < 0.0 {
		x2.lo = 0.0
	}
	den := ar.interval_add(iv_point(1.0), x2)
	if !ar.interval_valid(den) || den.lo < 1.0 {
		return {}, false
	}
	frac, ok2 := iv_div_pos(x2, den)
	if !ok2 {
		return {}, false
	}
	res, ok3 := iv_mul_dir(iv_point(alpha), frac)
	if !ok3 {
		return {}, false
	}
	return res, true
}

mat4_vec4_f64 :: proc "contextless" (M: [FIBER_DIM][FIBER_DIM]f64, v: [FIBER_DIM]f64) -> [FIBER_DIM]f64 {
	out: [FIBER_DIM]f64
	for i := 0; i < FIBER_DIM; i += 1 {
		s := 0.0
		for j := 0; j < FIBER_DIM; j += 1 {
			s += M[i][j] * v[j]
		}
		out[i] = s
	}
	return out
}

// Chained rank-1 Sherman-Morrison update: B <- B - (B u)(v^T B) / (1 + v^T B u).
// Refuses near-singular denominators fail-closed.
sm_rank1_update :: proc "contextless" (
	B:         [FIBER_DIM][FIBER_DIM]f64,
	u, v:      [FIBER_DIM]f64,
	min_denom: f64 = 0.05,
) -> (out: [FIBER_DIM][FIBER_DIM]f64, ok: bool) {
	Bu := mat4_vec4_f64(B, u)
	vB: [FIBER_DIM]f64
	for j := 0; j < FIBER_DIM; j += 1 {
		s := 0.0
		for i := 0; i < FIBER_DIM; i += 1 {
			s += v[i] * B[i][j]
		}
		vB[j] = s
	}
	den := 1.0
	for i := 0; i < FIBER_DIM; i += 1 {
		den += v[i] * Bu[i]
	}
	if !ar.f64_is_finite_bits(den) || abs(den) < min_denom {
		return {}, false
	}
	for i := 0; i < FIBER_DIM; i += 1 {
		for j := 0; j < FIBER_DIM; j += 1 {
			val := B[i][j] - (Bu[i] * vB[j]) / den
			if !ar.f64_is_finite_bits(val) {
				return {}, false
			}
			out[i][j] = val
		}
	}
	return out, true
}

// Exact outward-rounded ||B||_inf (max row L1 sum).
mat4_inf_norm_hi :: proc "contextless" (B: [FIBER_DIM][FIBER_DIM]f64) -> (f64, bool) {
	best := 0.0
	for i := 0; i < FIBER_DIM; i += 1 {
		row_s := 0.0
		for j := 0; j < FIBER_DIM; j += 1 {
			v := B[i][j]
			if !ar.f64_is_finite_bits(v) {
				return f64_nan(), false
			}
			row_s = ar.f64_next_up(row_s + abs(v))
			if !ar.f64_is_finite_bits(row_s) {
				return f64_nan(), false
			}
		}
		if row_s > best {
			best = row_s
		}
	}
	return best, true
}

// Zero-magic-constant Rump/Banach Nonlinear Contraction Enclosure.
// Guarantees unique x* satisfying M_true x* + phi(x*) = b with ||x* - x_hat||_inf <= rho_hi.
// polish_steps == 0: baseline (uses x_tilde directly).
// polish_steps == 1: Hillclimb Rung H2 iterative-refinement center polish (zero trust in B!).
banach_certify_nonlinear :: proc "contextless" (
	M_true:       [FIBER_DIM][FIBER_DIM]f64,
	B:            [FIBER_DIM][FIBER_DIM]f64,
	b:            [FIBER_DIM]f64,
	x_tilde:      [FIBER_DIM]f64,
	alpha:        f64,
	polish_steps: int = 0,
) -> Banach_Cert {
	if !ar.f64_is_finite_bits(alpha) {
		return Banach_Cert{status = .Refused_Non_Finite}
	}
	for i := 0; i < FIBER_DIM; i += 1 {
		if !ar.f64_is_finite_bits(b[i]) || !ar.f64_is_finite_bits(x_tilde[i]) {
			return Banach_Cert{status = .Refused_Non_Finite}
		}
		for j := 0; j < FIBER_DIM; j += 1 {
			if !ar.f64_is_finite_bits(M_true[i][j]) || !ar.f64_is_finite_bits(B[i][j]) {
				return Banach_Cert{status = .Refused_Non_Finite}
			}
		}
	}

	// 1. Outward-rounded eta_lin = ||I - B * M_true||_inf.
	eta_lin := 0.0
	for i := 0; i < FIBER_DIM; i += 1 {
		row_s := 0.0
		for j := 0; j < FIBER_DIM; j += 1 {
			acc := ar.Interval_F64{}
			for k := 0; k < FIBER_DIM; k += 1 {
				prod, ok_p := iv_mul_dir(iv_point(B[i][k]), iv_point(M_true[k][j]))
				if !ok_p {
					return Banach_Cert{status = .Reconstitute_From_H}
				}
				acc = ar.interval_add(acc, prod)
				if !ar.interval_valid(acc) {
					return Banach_Cert{status = .Reconstitute_From_H}
				}
			}
			tgt := iv_point(1.0 if i == j else 0.0)
			diff := ar.interval_sub(tgt, acc)
			if !ar.interval_valid(diff) {
				return Banach_Cert{status = .Reconstitute_From_H}
			}
			row_s = ar.f64_next_up(row_s + iv_abs_hi(diff))
			if !ar.f64_is_finite_bits(row_s) {
				return Banach_Cert{status = .Reconstitute_From_H}
			}
		}
		if row_s > eta_lin {
			eta_lin = row_s
		}
	}

	// 2. Outward-rounded ||B||_inf and Lipschitz bound L_phi_hi = next_up(0.65 * |alpha|).
	b_inf, ok_b := mat4_inf_norm_hi(B)
	if !ok_b {
		return Banach_Cert{status = .Reconstitute_From_H}
	}
	l_phi_hi := ar.f64_next_up(0.65 * abs(alpha))
	if alpha == 0.0 {
		l_phi_hi = 0.0
	}
	bl_hi := ar.f64_next_up(b_inf * l_phi_hi)
	if b_inf == 0.0 || l_phi_hi == 0.0 {
		bl_hi = 0.0
	}
	q_hi := ar.f64_next_up(eta_lin + bl_hi)
	if !ar.f64_is_finite_bits(q_hi) || q_hi >= 1.0 {
		return Banach_Cert{
			status  = .Reconstitute_From_H,
			q_hi    = q_hi,
			eta_lin = eta_lin,
			b_inf   = b_inf,
		}
	}

	// Optional Hillclimb Rung H2: iterative-refinement center polish (never trusted; re-enclosed below).
	x_cur := x_tilde
	used := u8(0)
	for step := 0; step < polish_steps; step += 1 {
		mx := mat4_vec4_f64(M_true, x_cur)
		r_pt: [FIBER_DIM]f64
		all_fin := true
		for i := 0; i < FIBER_DIM; i += 1 {
			r_pt[i] = b[i] - (mx[i] + phi_eval_f64(x_cur[i], alpha))
			if !ar.f64_is_finite_bits(r_pt[i]) {
				all_fin = false
				break
			}
		}
		if !all_fin {
			break
		}
		corr := mat4_vec4_f64(B, r_pt)
		x_next: [FIBER_DIM]f64
		for i := 0; i < FIBER_DIM; i += 1 {
			x_next[i] = x_cur[i] + corr[i]
			if !ar.f64_is_finite_bits(x_next[i]) {
				all_fin = false
				break
			}
		}
		if !all_fin {
			break
		}
		x_cur = x_next
		used += 1
	}

	// 3. Exact directed residual [r0_lo, r0_hi] = b - M_true * x_cur - phi_iv(x_cur).
	r0_iv: [FIBER_DIM]ar.Interval_F64
	for i := 0; i < FIBER_DIM; i += 1 {
		mx := ar.Interval_F64{}
		for j := 0; j < FIBER_DIM; j += 1 {
			prod, ok_p := iv_mul_dir(iv_point(M_true[i][j]), iv_point(x_cur[j]))
			if !ok_p {
				return Banach_Cert{status = .Reconstitute_From_H, q_hi = q_hi, eta_lin = eta_lin, b_inf = b_inf}
			}
			mx = ar.interval_add(mx, prod)
			if !ar.interval_valid(mx) {
				return Banach_Cert{status = .Reconstitute_From_H, q_hi = q_hi, eta_lin = eta_lin, b_inf = b_inf}
			}
		}
		ph, ok_ph := phi_eval_iv(x_cur[i], alpha)
		if !ok_ph {
			return Banach_Cert{status = .Reconstitute_From_H, q_hi = q_hi, eta_lin = eta_lin, b_inf = b_inf}
		}
		sum_mp := ar.interval_add(mx, ph)
		if !ar.interval_valid(sum_mp) {
			return Banach_Cert{status = .Reconstitute_From_H, q_hi = q_hi, eta_lin = eta_lin, b_inf = b_inf}
		}
		r0_iv[i] = ar.interval_sub(iv_point(b[i]), sum_mp)
		if !ar.interval_valid(r0_iv[i]) {
			return Banach_Cert{status = .Reconstitute_From_H, q_hi = q_hi, eta_lin = eta_lin, b_inf = b_inf}
		}
	}

	// 4. Exact directed ||B * r0_iv||_inf / next_down(1 - q_hi).
	br0_hi := 0.0
	for i := 0; i < FIBER_DIM; i += 1 {
		acc := ar.Interval_F64{}
		for j := 0; j < FIBER_DIM; j += 1 {
			prod, ok_p := iv_mul_dir(iv_point(B[i][j]), r0_iv[j])
			if !ok_p {
				return Banach_Cert{status = .Reconstitute_From_H, q_hi = q_hi, eta_lin = eta_lin, b_inf = b_inf}
			}
			acc = ar.interval_add(acc, prod)
			if !ar.interval_valid(acc) {
				return Banach_Cert{status = .Reconstitute_From_H, q_hi = q_hi, eta_lin = eta_lin, b_inf = b_inf}
			}
		}
		row_abs := iv_abs_hi(acc)
		if row_abs > br0_hi {
			br0_hi = row_abs
		}
	}

	denom_lo := ar.f64_next_down(1.0 - q_hi)
	if !ar.f64_is_finite_bits(denom_lo) || denom_lo <= 0.0 {
		return Banach_Cert{status = .Reconstitute_From_H, q_hi = q_hi, eta_lin = eta_lin, b_inf = b_inf, br0_hi = br0_hi}
	}
	rho_hi := ar.f64_next_up(br0_hi / denom_lo)
	if br0_hi == 0.0 {
		rho_hi = 0.0
	}
	if !ar.f64_is_finite_bits(rho_hi) {
		return Banach_Cert{status = .Reconstitute_From_H, q_hi = q_hi, eta_lin = eta_lin, b_inf = b_inf, br0_hi = br0_hi}
	}

	return Banach_Cert{
		status      = .Certified,
		polish_used = used,
		x_hat       = x_cur,
		rho_hi      = rho_hi,
		q_hi        = q_hi,
		eta_lin     = eta_lin,
		b_inf       = b_inf,
		br0_hi      = br0_hi,
	}
}

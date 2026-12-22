package bionic_metasurface_ocellus

import "core:math"

// ============================================================================
// Blades 3 & 5: Fellgett S-Matrix vs Pinhole Shot-Noise Crossover Firewall,
// 1-Hop Crosstalk Halo Dilation (+ Bounded-Saturation Slack Mode), and
// Zero-Magic-Constant Rump/Neumann Deconvolution.
// ============================================================================

// Exact IEEE-754 nextafter (zero libm calls).
next_up_f64 :: proc "contextless" (x: f64) -> f64 {
	if math.is_nan(x) || math.is_inf(x, 1) {
		return x
	}
	if x == 0.0 {
		return transmute(f64)u64(1)
	}
	u := transmute(u64)x
	if x > 0.0 {
		u += 1
	} else {
		u -= 1
	}
	return transmute(f64)u
}

next_down_f64 :: proc "contextless" (x: f64) -> f64 {
	if math.is_nan(x) || math.is_inf(x, -1) {
		return x
	}
	if x == 0.0 {
		return transmute(f64)(u64(1) | (u64(1) << 63))
	}
	u := transmute(u64)x
	if x > 0.0 {
		u -= 1
	} else {
		u += 1
	}
	return transmute(f64)u
}

Interval_F64 :: struct {
	lo: f64,
	hi: f64,
}

@(private)
iv_add :: #force_inline proc "contextless" (a, b: Interval_F64) -> Interval_F64 {
	lo := a.lo if (b.lo == 0.0) else (b.lo if (a.lo == 0.0) else next_down_f64(a.lo + b.lo))
	hi := a.hi if (b.hi == 0.0) else (b.hi if (a.hi == 0.0) else next_up_f64(a.hi + b.hi))
	return Interval_F64{lo = lo, hi = hi}
}

@(private)
iv_sub :: #force_inline proc "contextless" (a, b: Interval_F64) -> Interval_F64 {
	lo := a.lo if (b.hi == 0.0) else next_down_f64(a.lo - b.hi)
	hi := a.hi if (b.lo == 0.0) else next_up_f64(a.hi - b.lo)
	return Interval_F64{lo = lo, hi = hi}
}

@(private)
iv_mul :: #force_inline proc "contextless" (a, b: Interval_F64) -> Interval_F64 {
	p0 := a.lo * b.lo
	p1 := a.lo * b.hi
	p2 := a.hi * b.lo
	p3 := a.hi * b.hi
	mn := min(min(p0, p1), min(p2, p3))
	mx := max(max(p0, p1), max(p2, p3))
	return Interval_F64{
		lo = mn if (mn == 0.0) else next_down_f64(mn),
		hi = mx if (mx == 0.0) else next_up_f64(mx),
	}
}

@(private)
iv_abs_hi :: #force_inline proc "contextless" (a: Interval_F64) -> f64 {
	al := -a.lo if (a.lo < 0.0) else a.lo
	ah := -a.hi if (a.hi < 0.0) else a.hi
	return max(al, ah)
}

// Sylvester Hadamard entry H[r, c] in {-1, +1} in O(1) via popcnt(r & c) parity!
sylvester_hadamard_entry :: #force_inline proc "contextless" (r, c: int) -> i8 {
	x := u64(r & c)
	// Parity of x
	x = x ~ (x >> 32)
	x = x ~ (x >> 16)
	x = x ~ (x >> 8)
	x = x ~ (x >> 4)
	x = x ~ (x >> 2)
	x = x ~ (x >> 1)
	return i8(-1) if (x & 1) != 0 else i8(1)
}

// Exact binary S-matrix entry for order N = 2^m - 1 (N in {3, 7, 15, 31, 63}):
// S[i, j] = (1 - H_{N+1}[i+1, j+1]) / 2 in {0, 1}.
s_matrix_entry :: #force_inline proc "contextless" (i, j: int) -> i8 {
	return (1 - sylvester_hadamard_entry(i + 1, j + 1)) / 2
}

// Exact closed-form inverse entry S^{-1}[i, j] = (2 / (N+1)) * (2*S^T[i,j] - 1).
s_matrix_inv_entry :: #force_inline proc "contextless" (n_order, i, j: int) -> f64 {
	st := f64(s_matrix_entry(j, i))
	return (2.0 / f64(n_order + 1)) * (2.0 * st - 1.0)
}

// Evaluates exact outward-rounded per-pixel variance for S-Matrix vs Sparse Foveal Pinhole
// on target pixel 0 (x[0]) amidst background x[1..N-1], under Var(y_i) = sigma_r2 + alpha_s * sum_j |A_ij| x_j.
decide_shot_noise_crossover :: proc "contextless" (
	n_order:  int,
	sigma_r2: f64,
	alpha_s:  f64,
	x_vec:    []f64,
	target:   int = 0,
) -> Shot_Decision {
	out := Shot_Decision{mode = .Mode_Invalid}
	if (n_order != 15 && n_order != 63 && n_order != 7 && n_order != 31) ||
		len(x_vec) < n_order || target < 0 || target >= n_order ||
		math.is_nan(sigma_r2) || math.is_inf(sigma_r2, 0) || sigma_r2 < 0.0 ||
		math.is_nan(alpha_s) || math.is_inf(alpha_s, 0) || alpha_s < 0.0 {
		return out
	}
	for j in 0 ..< n_order {
		if math.is_nan(x_vec[j]) || math.is_inf(x_vec[j], 0) || x_vec[j] < 0.0 {
			return out
		}
	}

	// Pinhole variance on target pixel: sigma_r2 + alpha_s * x[target]
	v_pin := iv_add(Interval_F64{sigma_r2, sigma_r2}, iv_mul(Interval_F64{alpha_s, alpha_s}, Interval_F64{x_vec[target], x_vec[target]}))

	// Exact S-matrix variance on target pixel: sum_i (S^{-1}[target, i])^2 * Var(y_i)
	inv_scale_iv := Interval_F64{
		lo = next_down_f64(2.0 / f64(n_order + 1)),
		hi = next_up_f64(2.0 / f64(n_order + 1)),
	}
	inv_sq_iv := iv_mul(inv_scale_iv, inv_scale_iv) // Every |2*S^T - J| == 1!
	v_s := Interval_F64{0.0, 0.0}
	for i in 0 ..< n_order {
		row_sum := Interval_F64{0.0, 0.0}
		for j in 0 ..< n_order {
			if s_matrix_entry(i, j) != 0 {
				row_sum = iv_add(row_sum, Interval_F64{x_vec[j], x_vec[j]})
			}
		}
		var_yi := iv_add(Interval_F64{sigma_r2, sigma_r2}, iv_mul(Interval_F64{alpha_s, alpha_s}, row_sum))
		v_s = iv_add(v_s, iv_mul(inv_sq_iv, var_yi))
	}

	out.var_pin_lo = v_pin.lo
	out.var_pin_hi = v_pin.hi
	out.var_s_lo = v_s.lo
	out.var_s_hi = v_s.hi
	if v_s.hi < v_pin.lo {
		out.mode = .Mode_Multiplex_S_Matrix
	} else if v_pin.hi <= v_s.lo {
		out.mode = .Mode_Sparse_Foveal_Pinhole
	} else {
		out.mode = .Mode_Tie_Conservative_Pinhole
	}
	return out
}

// 1-Hop Crosstalk Halo Dilation around unbounded dead/stuck pixels.
// Given n x n crosstalk matrix C (row-major in slice `c_mat`), dilates dead_raw
// to include every channel j with |C[j, r]| != 0 for any r in dead_raw.
dilate_crosstalk_halo :: proc "contextless" (n: int, c_mat: [][MAX_BM_XT_DIM]f64, dead_raw: u64) -> u64 {
	halo := dead_raw
	limit := min(n, min(len(c_mat), MAX_BM_XT_DIM))
	for r in 0 ..< limit {
		if ((dead_raw >> u64(r)) & 1) == 0 {
			continue
		}
		for j in 0 ..< limit {
			if c_mat[j][r] != 0.0 {
				halo |= u64(1) << u64(j)
			}
		}
	}
	return halo
}

// Expansion #4: Bounded-Saturation Partial Halo Mode.
// When dead/saturated pixels are physically CLAMPED to |x_r| <= m_clamp, the stuck
// pixels themselves remain excluded (dead_raw), while live neighbors stay usable
// provided an exact outward-rounded bleed slack sum_{r in dead_raw} |C[j, r]| * m_clamp
// is added to delta_req for any row touching neighbor j!
bounded_saturation_bleed_slack :: proc "contextless" (
	n:        int,
	c_mat:    [][MAX_BM_XT_DIM]f64,
	dead_raw: u64,
	row:      Ternary_Row,
	m_clamp:  f64,
) -> (slack_hi: f64, ok: bool) {
	if math.is_nan(m_clamp) || math.is_inf(m_clamp, 0) || m_clamp < 0.0 {
		return math.inf_f64(1), false
	}
	if ((row.pos_mask | row.neg_mask) & dead_raw) != 0 {
		return math.inf_f64(1), false
	}
	limit := min(n, min(len(c_mat), MAX_BM_XT_DIM))
	acc_hi: f64 = 0.0
	for j in 0 ..< limit {
		if (((row.pos_mask | row.neg_mask) >> u64(j)) & 1) == 0 {
			continue
		}
		for r in 0 ..< limit {
			if ((dead_raw >> u64(r)) & 1) == 0 {
				continue
			}
			cij := c_mat[j][r]
			if cij != 0.0 {
				mag := -cij if (cij < 0.0) else cij
				// Worst-case differential bleed across a single live neighbor weight |a_j| = 1 is 2*|C[j,r]|*m_clamp
				// when comparing two hypotheses x_1, x_2 that can each sit at +/- m_clamp.
				term := next_up_f64(next_up_f64(2.0 * mag) * m_clamp)
				acc_hi = next_up_f64(acc_hi + term)
			}
		}
	}
	return acc_hi, true
}

// Zero-Magic-Constant Rump/Neumann Deconvolution using cheap 2-term Neumann approx
// B_approx = I - E + E^2 (where E = C - I). Certifies ||x_true - x_tilde||_inf <= rho_hi
// with strict directed rounding, or refuses Crosstalk_Singular_Refused if eta_xt >= 1.0.
rump_crosstalk_deconvolve :: proc "contextless" (
	n:     int,
	c_mat: [][MAX_BM_XT_DIM]f64,
	y_obs: []f64,
) -> Rump_Deconv_Result {
	out := Rump_Deconv_Result{status = .Invalid_Input, eta_xt = math.inf_f64(1), rho_hi = math.inf_f64(1)}
	if n <= 0 || n > MAX_BM_XT_DIM || len(c_mat) < n || len(y_obs) < n {
		return out
	}
	for i in 0 ..< n {
		if math.is_nan(y_obs[i]) || math.is_inf(y_obs[i], 0) {
			return out
		}
		for j in 0 ..< n {
			if math.is_nan(c_mat[i][j]) || math.is_inf(c_mat[i][j], 0) {
				return out
			}
		}
	}

	// Build E = C - I and B_approx = I - E + E^2
	e_mat: [MAX_BM_XT_DIM][MAX_BM_XT_DIM]f64
	b_app: [MAX_BM_XT_DIM][MAX_BM_XT_DIM]f64
	for i in 0 ..< n {
		for j in 0 ..< n {
			e_mat[i][j] = c_mat[i][j] - (1.0 if i == j else 0.0)
		}
	}
	for i in 0 ..< n {
		for j in 0 ..< n {
			e2: f64 = 0.0
			for k in 0 ..< n {
				e2 += e_mat[i][k] * e_mat[k][j]
			}
			b_app[i][j] = (1.0 if i == j else 0.0) - e_mat[i][j] + e2
		}
	}

	// 1. Directed eta_xt = ||I - B_approx * C||_inf
	eta_xt: f64 = 0.0
	for i in 0 ..< n {
		rs: f64 = 0.0
		for j in 0 ..< n {
			acc := Interval_F64{0.0, 0.0}
			for k in 0 ..< n {
				acc = iv_add(acc, iv_mul(Interval_F64{b_app[i][k], b_app[i][k]}, Interval_F64{c_mat[k][j], c_mat[k][j]}))
			}
			tgt := Interval_F64{1.0, 1.0} if (i == j) else Interval_F64{0.0, 0.0}
			rs = next_up_f64(rs + iv_abs_hi(iv_sub(tgt, acc)))
		}
		if rs > eta_xt {
			eta_xt = rs
		}
	}
	out.eta_xt = eta_xt
	if math.is_nan(eta_xt) || eta_xt >= 1.0 {
		out.status = .Crosstalk_Singular_Refused
		return out
	}

	// 2. x_tilde = B_approx * y_obs
	for i in 0 ..< n {
		s: f64 = 0.0
		for j in 0 ..< n {
			s += b_app[i][j] * y_obs[j]
		}
		out.x_tilde[i] = s
	}

	// 3. Directed residual r_iv = y_obs - C * x_tilde
	r_iv: [MAX_BM_XT_DIM]Interval_F64
	for i in 0 ..< n {
		cx := Interval_F64{0.0, 0.0}
		for j in 0 ..< n {
			cx = iv_add(cx, iv_mul(Interval_F64{c_mat[i][j], c_mat[i][j]}, Interval_F64{out.x_tilde[j], out.x_tilde[j]}))
		}
		r_iv[i] = iv_sub(Interval_F64{y_obs[i], y_obs[i]}, cx)
	}

	// 4. Directed ||B_approx * r_iv||_inf / next_down(1 - eta_xt)
	br_hi: f64 = 0.0
	for i in 0 ..< n {
		acc := Interval_F64{0.0, 0.0}
		for j in 0 ..< n {
			acc = iv_add(acc, iv_mul(Interval_F64{b_app[i][j], b_app[i][j]}, r_iv[j]))
		}
		h := iv_abs_hi(acc)
		if h > br_hi {
			br_hi = h
		}
	}
	denom_lo := next_down_f64(1.0 - eta_xt)
	if denom_lo <= 0.0 {
		out.status = .Crosstalk_Singular_Refused
		return out
	}
	out.rho_hi = next_up_f64(br_hi / denom_lo)
	out.status = .Certified
	return out
}

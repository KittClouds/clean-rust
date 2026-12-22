package copy_wheel_ocellus

import "core:math"

// ============================================================================
// Blade 5: Bounded-Noise Prony-TLS Order-2 Spectral Theft via Pure-Odin
// Stack 3x3 Symmetric Jacobi Eigensolver on Normal Matrix G = H^T H.
// Enforces BOTH spectral gap (snr >= snr_min) AND held-out tail relative error.
// Zero heap allocations, zero external linear algebra libraries.
// ============================================================================

// Pure-Odin stack symmetric Jacobi eigensolver for arbitrary small N x N (N <= 8).
// Returns ascending-order? Wait: unsorted eigenvalues `evals[k]` and column eigenvectors `evecs[row][k]`.
// Caller picks argmin(evals) cleanly (reused by copy_wheel_v2's 5x5 Order-4 Prony!).
jacobi_sym_eigen :: proc "contextless" (
	n:     int,
	mat:   [8][8]f64,
	evals: ^[8]f64,
	evecs: ^[8][8]f64,
) {
	a := mat
	evecs^ = {}
	for i in 0 ..< n {
		evecs[i][i] = 1.0
	}
	for _ in 0 ..< 64 {
		// Find largest off-diagonal |a[p][q]|
		p := 0
		q := 1
		max_off: f64 = 0.0
		for i in 0 ..< n {
			for j := i + 1; j < n; j += 1 {
				v := math.abs(a[i][j])
				if v > max_off {
					max_off = v
					p = i
					q = j
				}
			}
		}
		if max_off < 1e-15 {
			break
		}
		app := a[p][p]
		aqq := a[q][q]
		apq := a[p][q]
		tau := (aqq - app) / (2.0 * apq)
		t: f64 = 0.0
		if tau >= 0.0 {
			t = 1.0 / (tau + math.sqrt(1.0 + tau * tau))
		} else {
			t = -1.0 / (-tau + math.sqrt(1.0 + tau * tau))
		}
		c := 1.0 / math.sqrt(1.0 + t * t)
		s := t * c
		a[p][p] = app - t * apq
		a[q][q] = aqq + t * apq
		a[p][q] = 0.0
		a[q][p] = 0.0
		for k in 0 ..< n {
			if k == p || k == q {
				continue
			}
			akp := a[k][p]
			akq := a[k][q]
			a[k][p] = c * akp - s * akq
			a[p][k] = a[k][p]
			a[k][q] = s * akp + c * akq
			a[q][k] = a[k][q]
		}
		for k in 0 ..< n {
			ekp := evecs[k][p]
			ekq := evecs[k][q]
			evecs[k][p] = c * ekp - s * ekq
			evecs[k][q] = s * ekp + c * ekq
		}
	}
	for i in 0 ..< n {
		evals[i] = max(0.0, a[i][i])
	}
}

prony_real_order2_theft :: proc "contextless" (
	y:         []f64,
	k_confirm: int = 6,
	snr_min:   f64 = 8.0,
	rel_max:   f64 = 0.15,
) -> Spectral_Law {
	out := Spectral_Law{verdict = .Stochastic_Or_High_Rank}
	T := len(y)
	t_tr := T - k_confirm
	if t_tr < 6 || k_confirm < 2 || T > MAX_CW_LEN {
		return out
	}
	for v in y {
		if math.is_nan(v) || math.is_inf(v, 0) {
			return out
		}
	}

	// Build 3x3 symmetric normal matrix G = H^T H over training prefix y[:t_tr].
	g: [8][8]f64
	for t := 2; t < t_tr; t += 1 {
		row := [3]f64{y[t], y[t - 1], y[t - 2]}
		for i in 0 ..< 3 {
			for j in 0 ..< 3 {
				g[i][j] += row[i] * row[j]
			}
		}
	}
	evals: [8]f64
	evecs: [8][8]f64
	jacobi_sym_eigen(3, g, &evals, &evecs)

	// Sort 3 eigenvalues descending -> singular values sigma_i = sqrt(lambda_i).
	ord := [3]int{0, 1, 2}
	for i in 0 ..< 3 {
		for j := i + 1; j < 3; j += 1 {
			if evals[ord[j]] > evals[ord[i]] {
				ord[i], ord[j] = ord[j], ord[i]
			}
		}
	}
	s2 := math.sqrt(evals[ord[1]])
	s3 := math.sqrt(evals[ord[2]])
	snr := s2 / max(s3, 1e-15)
	out.snr = snr

	i_min := ord[2]
	v0 := evecs[0][i_min]
	v1 := evecs[1][i_min]
	v2 := evecs[2][i_min]
	if math.abs(v0) < 1e-9 {
		return out
	}
	a1 := -v1 / v0
	a2 := -v2 / v0
	out.a1 = a1
	out.a2 = a2

	// Predict held-out tail recursively (zero peeking).
	buf: [MAX_CW_LEN]f64
	for i in 0 ..< t_tr {
		buf[i] = y[i]
	}
	for t := t_tr; t < T; t += 1 {
		buf[t] = a1 * buf[t - 1] + a2 * buf[t - 2]
	}
	max_err: f64 = 0.0
	max_mag: f64 = 0.0
	for t := t_tr; t < T; t += 1 {
		e := math.abs(y[t] - buf[t])
		m := math.abs(y[t])
		if e > max_err {
			max_err = e
		}
		if m > max_mag {
			max_mag = m
		}
	}
	rel_err := max_err / max(max_mag, 1e-12)
	out.rel_err = rel_err
	if snr < snr_min || rel_err > rel_max {
		return out
	}
	r_est := math.sqrt(max(0.0, -a2))
	cos_arg := a1 / (2.0 * max(r_est, 1e-12))
	cos_arg = max(-1.0, min(1.0, cos_arg))
	out.r_est = r_est
	out.omega_est = math.acos(cos_arg)
	out.verdict = .Playbook_Locked_Spectral
	return out
}

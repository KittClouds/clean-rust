package orbital_space

import "core:math"

attractor_step :: proc "contextless" (z: Quat, evidence: []Evidence_Direction, cfg: Attractor_Config, stage: Quat) -> Attractor_Result {
	if !quat_valid_ball(z) || len(evidence) == 0 || !is_finite_f64(cfg.evidence_mass) || !is_finite_f64(cfg.s0) ||
		!is_finite_f64(cfg.eta) || !is_finite_f64(cfg.kappa) || cfg.evidence_mass < 0 || cfg.s0 <= 0 ||
		cfg.eta <= 0 || cfg.eta >= 1 || cfg.kappa <= 0 {
		return Attractor_Result{quat_zero, .Invalid_State}
	}
	rotor, rst := checked_unit_rotor(stage)
	if rst != .Present do return Attractor_Result{quat_zero, rst}
	weight_sum := 0.0
	max_logit := -1.0e300
	// First pass validates and finds the shift; later passes recompute logits rather than
	// storing a per-evidence temporary array or imposing a corpus-sized artificial cap.
	for i in 0 ..< len(evidence) {
		item := evidence[i]
		if !is_finite_f64(item.weight) || item.weight <= 0 || !quat_is_finite(item.direction) do return Attractor_Result{quat_zero, .Invalid_State}
		n2 := quat_norm_sq(item.direction)
		if math.abs(n2-1) > 1.0e-10 do return Attractor_Result{quat_zero, .Invalid_State}
		weight_sum += item.weight
		logit := cfg.kappa * quat_dot(z, item.direction)
		if logit > max_logit do max_logit = logit
	}
	if math.abs(weight_sum-1) > 1.0e-12 do return Attractor_Result{quat_zero, .Invalid_State}
	denom := 0.0
	for i in 0 ..< len(evidence) {
		logit := cfg.kappa * quat_dot(z, evidence[i].direction)
		denom += evidence[i].weight * math.exp(logit-max_logit)
	}
	if !is_finite_f64(denom) || denom <= 0 do return Attractor_Result{quat_zero, .Invalid_State}
	mu := quat_zero
	for i in 0 ..< len(evidence) {
		logit := cfg.kappa * quat_dot(z, evidence[i].direction)
		alpha := evidence[i].weight * math.exp(logit-max_logit) / denom
		mu = quat_add(mu, quat_scale(evidence[i].direction, alpha))
	}
	gamma := cfg.evidence_mass/(cfg.evidence_mass+cfg.s0)
	if !is_finite_f64(gamma) || gamma < 0 || gamma >= 1 do return Attractor_Result{quat_zero, .Invalid_State}
	next := quat_mul(rotor, quat_add(quat_scale(z, 1-cfg.eta), quat_scale(mu, cfg.eta*gamma)))
	if !quat_valid_ball(next) || quat_norm_sq(next) >= 1 do return Attractor_Result{quat_zero, .Invalid_State}
	return Attractor_Result{next, .Present}
}

evidence_covariance :: proc "contextless" (evidence: []Evidence_Direction) -> (sigma: [4][4]f64, status: Lookup_Status) {
	if len(evidence) == 0 do return sigma, .Invalid_State
	weight_sum := 0.0
	for item in evidence {
		if !is_finite_f64(item.weight) || item.weight <= 0 || math.abs(quat_norm_sq(item.direction)-1) > 1.0e-10 do return sigma, .Invalid_State
		weight_sum += item.weight
		v := [4]f64{item.direction.w, item.direction.x, item.direction.y, item.direction.u}
		for i in 0 ..< 4 { for j in 0 ..< 4 do sigma[i][j] += item.weight*v[i]*v[j] }
	}
	if math.abs(weight_sum-1) > 1.0e-12 do return [4][4]f64{}, .Invalid_State
	return sigma, .Present
}

origin_spectral_threshold :: proc "contextless" (gamma, kappa: f64, evidence: []Evidence_Direction) -> (threshold: f64, lambda_max: f64, status: Lookup_Status) {
	if !is_finite_f64(gamma) || !is_finite_f64(kappa) || gamma < 0 || gamma >= 1 || kappa <= 0 do return 0, 0, .Invalid_State
	sigma, st := evidence_covariance(evidence)
	if st != .Present do return 0, 0, st
	lambda_max = symmetric_largest_eigenvalue(sigma)
	return gamma*kappa*lambda_max, lambda_max, .Present
}

symmetric_largest_eigenvalue :: proc "contextless" (a: [4][4]f64) -> f64 {
	m := a
	// Fixed-order Jacobi sweeps; stack-only and deterministic for this 4x4 diagnostic.
	for _ in 0 ..< 32 {
		p, q, largest := 0, 1, math.abs(m[0][1])
		for i in 0 ..< 4 { for j in i+1 ..< 4 {
			if math.abs(m[i][j]) > largest { p, q, largest = i, j, math.abs(m[i][j]) }
		} }
		if largest < 1.0e-16 do break
		tau := (m[q][q]-m[p][p])/(2*m[p][q])
		t := (tau >= 0 ? 1.0 : -1.0)/(math.abs(tau)+math.sqrt(1+tau*tau))
		c, s := 1/math.sqrt(1+t*t), t/math.sqrt(1+t*t)
		app, aqq, apq := m[p][p], m[q][q], m[p][q]
		m[p][p], m[q][q] = app-t*apq, aqq+t*apq
		m[p][q], m[q][p] = 0, 0
		for k in 0 ..< 4 {
			if k == p || k == q do continue
			akp, akq := m[k][p], m[k][q]
			m[k][p], m[p][k] = c*akp-s*akq, c*akp-s*akq
			m[k][q], m[q][k] = s*akp+c*akq, s*akp+c*akq
		}
	}
	return max(max(m[0][0], m[1][1]), max(m[2][2], m[3][3]))
}


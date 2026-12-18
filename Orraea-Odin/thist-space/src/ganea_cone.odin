package thist_space

import "core:math"

// Organ 3 - true Lorentz local-tangent entailment cones (Ganea et al. 2018 in the hyperboloid).
//
// For X = (cosh h, sinh h u) the outward radial unit tangent is A_X = (sinh h, cosh h u):
// <X,A>_L = 0 and <A,A>_L = 1. The half-aperture is sin psi = 2K / sinh h_X, which requires
// sinh h_X >= 2K (inside the exclusion ball the query fails closed). For a point Y,
//   d = acosh(-<X,Y>_L),  cos Xi = <A_X, Y>_L / sinh d,
// and X entails Y (X <_K Y) iff d > 0 and cos Xi >= cos psi (policy below). Every query is
// tagged with its relation and its own K. There is no transitivity across relations, direct
// child edges stay in the hierarchy map, and ancestor / descendant queries are not symmetric.

Relation_Kind :: enum u8 {
	Is_A,
	Part_Of,
	Located_In,
	Derived_From,
}

Boundary_Policy :: enum u8 {
	Strict, // cos Xi >  cos psi + eps
	Inclusive, // cos Xi >= cos psi - eps
}

Cone_Query :: struct {
	relation: Relation_Kind,
	K:        f64,
	policy:   Boundary_Policy,
	eps:      f64,
}

Cone_Status :: enum u8 {
	Ok,
	Inside_Exclusion_Ball,
	Coincident,
	Invalid_Input,
}

cone_point :: proc "contextless" (h: f64, u: Dir, m: int) -> (X: Vec) {
	X[0] = math.cosh(h)
	s := math.sinh(h)
	for i in 0 ..< m do X[1 + i] = s * u[i]
	return X
}

cone_query_valid :: proc "contextless" (q: Cone_Query) -> bool {
	return q.K > 0 && is_finite_f64(q.K) && q.eps >= 0 && is_finite_f64(q.eps)
}

// Two cone verdicts may be chained only under the same relation, K and boundary policy.
cone_chain_allowed :: proc "contextless" (a, b: Cone_Query) -> bool {
	return a.relation == b.relation && transmute(u64)a.K == transmute(u64)b.K && a.policy == b.policy && transmute(u64)a.eps == transmute(u64)b.eps
}

// Half-aperture cosine of the cone at X, or Inside_Exclusion_Ball.
cone_aperture_cos :: proc "contextless" (q: Cone_Query, X: ^Vec, m: int) -> (f64, Cone_Status) {
	r := 0.0
	for i in 1 ..< m + 1 do r = math.hypot(r, X[i])
	if !(r >= 2 * q.K) do return 0, .Inside_Exclusion_Ball
	sp := 2 * q.K / r
	return math.sqrt(max(0.0, 1 - sp * sp)), .Ok
}

// X <_K Y under q: does the cone at X contain Y?
ganea_contains :: proc "contextless" (q: Cone_Query, X, Y: ^Vec, m: int) -> (bool, Cone_Status) {
	if !cone_query_valid(q) do return false, .Invalid_Input
	n := m + 1
	for i in 0 ..< n {
		if !is_finite_f64(X[i]) || !is_finite_f64(Y[i]) do return false, .Invalid_Input
	}
	r := 0.0
	for i in 1 ..< n do r = math.hypot(r, X[i])
	if !(r >= 2 * q.K) do return false, .Inside_Exclusion_Ball
	sp := 2 * q.K / r
	cpsi := math.sqrt(max(0.0, 1 - sp * sp))
	// Q - 1 = -<X,Y>_L - 1 = <X-Y, X-Y>_L / 2 on the hyperboloid: exact zero for identical
	// points and free of the cancellation in X0 Y0 - sum Xi Yi (dev run 1 finding).
	dotsp := 0.0
	dd0 := X[0] - Y[0]
	qm1 := -dd0 * dd0
	for i in 1 ..< n {
		dotsp += X[i] * Y[i]
		di := X[i] - Y[i]
		qm1 += di * di
	}
	qm1 *= 0.5
	if !(qm1 > 0) do return false, .Coincident
	sinhd := math.sqrt(qm1 * (qm1 + 2))
	// <A_X, Y>_L with A_X = (r, X0 * X_sp / r)
	ay := -r * Y[0] + (X[0] / r) * dotsp
	cxi := ay / sinhd
	switch q.policy {
	case .Strict:
		return cxi > cpsi + q.eps, .Ok
	case .Inclusive:
		return cxi >= cpsi - q.eps, .Ok
	}
	return false, .Invalid_Input
}

// a is a cone ancestor of b: b lies in the cone at a.
is_ancestor_cone :: proc "contextless" (q: Cone_Query, a, b: ^Vec, m: int) -> (bool, Cone_Status) {
	return ganea_contains(q, a, b, m)
}

// a is a cone descendant of b: a lies in the cone at b. Never the same call as the ancestor test.
is_descendant_cone :: proc "contextless" (q: Cone_Query, a, b: ^Vec, m: int) -> (bool, Cone_Status) {
	return ganea_contains(q, b, a, m)
}

// Legacy negative control: origin-angle cone (angle measured at the origin, radius ordering).
legacy_origin_angle_contains :: proc "contextless" (K: f64, X, Y: ^Vec, m: int) -> bool {
	n := m + 1
	rx, ry, dp := 0.0, 0.0, 0.0
	for i in 1 ..< n {
		rx = math.hypot(rx, X[i])
		ry = math.hypot(ry, Y[i])
		dp += X[i] * Y[i]
	}
	if !(ry > rx) || rx < 2 * K do return false
	psi := math.asin(min(1.0, 2 * K / rx))
	c := dp / (rx * ry)
	ang := math.acos(clamp(c, -1, 1))
	return ang <= psi
}

package orbital_space

import "core:math"

quat_zero :: Quat{0, 0, 0, 0}
quat_one  :: Quat{1, 0, 0, 0}

quat_add :: #force_inline proc "contextless" (a, b: Quat) -> Quat {
	return Quat{a.w+b.w, a.x+b.x, a.y+b.y, a.u+b.u}
}
quat_sub :: #force_inline proc "contextless" (a, b: Quat) -> Quat {
	return Quat{a.w-b.w, a.x-b.x, a.y-b.y, a.u-b.u}
}
quat_scale :: #force_inline proc "contextless" (a: Quat, s: f64) -> Quat {
	return Quat{a.w*s, a.x*s, a.y*s, a.u*s}
}
quat_dot :: #force_inline proc "contextless" (a, b: Quat) -> f64 {
	return a.w*b.w + a.x*b.x + a.y*b.y + a.u*b.u
}
quat_norm_sq :: #force_inline proc "contextless" (a: Quat) -> f64 { return quat_dot(a, a) }
quat_norm :: #force_inline proc "contextless" (a: Quat) -> f64 { return math.sqrt(quat_norm_sq(a)) }
quat_conj :: #force_inline proc "contextless" (a: Quat) -> Quat { return Quat{a.w, -a.x, -a.y, -a.u} }

quat_mul :: #force_inline proc "contextless" (a, b: Quat) -> Quat {
	return Quat{
		a.w*b.w - a.x*b.x - a.y*b.y - a.u*b.u,
		a.w*b.x + a.x*b.w + a.y*b.u - a.u*b.y,
		a.w*b.y - a.x*b.u + a.y*b.w + a.u*b.x,
		a.w*b.u + a.x*b.y - a.y*b.x + a.u*b.w,
	}
}

quat_is_finite :: proc "contextless" (q: Quat) -> bool {
	return is_finite_f64(q.w) && is_finite_f64(q.x) && is_finite_f64(q.y) && is_finite_f64(q.u)
}

quat_valid_ball :: proc "contextless" (q: Quat) -> bool {
	if !quat_is_finite(q) do return false
	n2 := quat_norm_sq(q)
	return is_finite_f64(n2) && n2 <= 1.0 + 1.0e-12
}

quat_unit :: proc "contextless" (q: Quat) -> (unit: Quat, status: Lookup_Status) {
	if !quat_is_finite(q) do return quat_zero, .Invalid_State
	n := quat_norm(q)
	if !is_finite_f64(n) || n <= 1.0e-300 do return quat_zero, .Invalid_State
	return quat_scale(q, 1.0/n), .Present
}

rotor_from_axis_angle :: proc "contextless" (axis: [3]f64, angle: f64) -> (rotor: Quat, status: Lookup_Status) {
	if !is_finite_f64(angle) do return quat_zero, .Invalid_State
	sq := axis[0]*axis[0] + axis[1]*axis[1] + axis[2]*axis[2]
	if !is_finite_f64(sq) || sq <= 1.0e-300 do return quat_zero, .Invalid_State
	inv := 1.0/math.sqrt(sq)
	h := angle*0.5
	s := math.sin(h)*inv
	return Quat{math.cos(h), axis[0]*s, axis[1]*s, axis[2]*s}, .Present
}

quat_from_u1 :: proc "contextless" (radius, phase: f64) -> (z: Quat, status: Lookup_Status) {
	if !is_finite_f64(radius) || !is_finite_f64(phase) || radius < 0 || radius > 1 do return quat_zero, .Invalid_State
	return Quat{radius*math.cos(phase), radius*math.sin(phase), 0, 0}, .Present
}

quat_is_u1 :: proc "contextless" (z: Quat) -> bool {
	return quat_valid_ball(z) && z.y == 0 && z.u == 0
}

// Exact real quaternion inner product. The origin is an ordinary present state and scores 0.
fiber_score :: proc "contextless" (query, candidate: Quat) -> Fiber_Score_Result {
	if !quat_valid_ball(query) || !quat_valid_ball(candidate) do return Fiber_Score_Result{0, .Invalid_State}
	return Fiber_Score_Result{quat_dot(query, candidate), .Present}
}

fiber_score_lookup :: proc "contextless" (query: Hopf_Fiber, candidate: Hopf_Fiber) -> Fiber_Score_Result {
	if query.entity == 0 || candidate.entity == 0 do return Fiber_Score_Result{0, .Absent}
	if query.bundle != candidate.bundle do return Fiber_Score_Result{0, .Incompatible_Bundle}
	return fiber_score(query.z, candidate.z)
}

hopf_fibration_s3_to_s2 :: proc "contextless" (q: Quat) -> (point: [3]f64, status: Lookup_Status) {
	if !quat_valid_ball(q) do return [3]f64{}, .Invalid_State
	// Coordinates are z1=w+xi, z2=y+ui. This display map is never used by scoring.
	point[0] = 2*(q.w*q.y + q.x*q.u)
	point[1] = 2*(q.x*q.y - q.w*q.u)
	point[2] = q.w*q.w + q.x*q.x - q.y*q.y - q.u*q.u
	return point, .Present
}

stereographic_s3_to_r3 :: proc "contextless" (q: Quat) -> (point: [3]f64, status: Lookup_Status) {
	if !quat_valid_ball(q) do return [3]f64{}, .Invalid_State
	d := 1.0 - q.u
	if d <= 1.0e-12 do return [3]f64{}, .Invalid_State
	return [3]f64{q.w/d, q.x/d, q.y/d}, .Present
}


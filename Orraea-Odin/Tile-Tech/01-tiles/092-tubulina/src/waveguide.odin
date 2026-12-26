package tb

// A quantum walk on a ring of 13 sites, simulated exactly. Amplitudes are numbers in Z[zeta, 1 over sqrt(2)] with
// zeta = e^(i pi over 4), so zeta^4 = -1. An Octava (a, b, c, d) is a + b*zeta + c*zeta^2 + d*zeta^3, and all 26
// amplitudes share the denominator sqrt(2)^sde.

Octava :: [4]i64

SAFE_M_I128  :: i64(1_276_901_416) // largest M with 64 * M^4 < 2^127
SAFE_MAX_SDE :: i32(61)            // a state must stay below this

Ring :: struct #align(64) {
	amp: [2 * N_PROTO]Octava, // 2p: moving left on site p, 2p + 1: moving right
	sde: i32,
}

oct_mul_zeta :: proc "contextless" (x: Octava, power: int) -> Octava {
	y := x
	for _ in 0..<power & 7 {
		y = {-y[3], y[0], y[1], y[2]}
	}
	return y
}

oct_mul_sqrt2 :: #force_inline proc "contextless" (x: Octava) -> Octava {
	return {x[1] - x[3], x[0] + x[2], x[1] + x[3], x[2] - x[0]}
}

oct_is_div_sqrt2 :: #force_inline proc "contextless" (x: Octava) -> bool {
	return ((x[0] ~ x[2]) | (x[1] ~ x[3])) & 1 == 0
}

// |x|^2 = u + v*sqrt(2). Fits when all coefficients are within SAFE_M_I128.
oct_norm_sq :: #force_inline proc "contextless" (x: Octava) -> (u, v: i64) {
	a, b, c, d := x[0], x[1], x[2], x[3]
	return a * a + b * b + c * c + d * d, a * b - a * d + b * c + c * d
}

// Sign of (u1 + v1*sqrt(2)) - (u2 + v2*sqrt(2)). ok is false when a square would not fit in i128.
cmp_zsqrt2 :: proc "contextless" (u1, v1, u2, v2: i64) -> (sign: int, ok: bool) {
	MAX_DU :: i128(13_043_817_825_332_782_212) // du^2 < 2^127
	MAX_DV :: i128(9_223_372_036_854_775_807)  // 2*dv^2 < 2^127
	du := i128(u1) - i128(u2)
	dv := i128(v1) - i128(v2)
	if du == 0 && dv == 0 { return 0, true }
	if du >= 0 && dv >= 0 { return 1, true }
	if du <= 0 && dv <= 0 { return -1, true }
	if du > MAX_DU || du < -MAX_DU || dv > MAX_DV || dv < -MAX_DV { return 0, false }
	bigger_u := du * du > (dv * dv) << 1 // never equal: sqrt(2) is irrational
	return 1 if bigger_u == (du > 0) else -1, true
}

ring_max_coeff :: proc "contextless" (r: ^Ring) -> i64 {
	m := i64(0)
	for x in r.amp {
		for c in x {
			m = max(m, abs(c))
		}
	}
	return m
}

// Takes out shared factors of sqrt(2), so equal states have equal bytes.
@(private)
ring_reduce :: proc "contextless" (r: ^Ring) {
	for r.sde > 0 {
		for x in r.amp {
			if !oct_is_div_sqrt2(x) { return }
		}
		for &x in r.amp {
			x = {(x[1] - x[3]) >> 1, (x[0] + x[2]) >> 1, (x[1] + x[3]) >> 1, (x[2] - x[0]) >> 1}
		}
		r.sde -= 1
	}
}

ring_in_range :: proc "contextless" (r: ^Ring) -> bool {
	return r.sde >= 0 && r.sde < SAFE_MAX_SDE && ring_max_coeff(r) <= SAFE_M_I128
}

// Range first, then the squared norm, which must be exactly 1.
ring_check :: proc "contextless" (r: ^Ring) -> Status {
	if !ring_in_range(r) { return .REFUSED_OVERFLOW }
	sum_u, sum_v: i128
	for x in r.amp {
		u, v := oct_norm_sq(x)
		sum_u += i128(u)
		sum_v += i128(v)
	}
	return .OK_EXACT if sum_u == i128(1) << uint(r.sde) && sum_v == 0 else .REFUSED_NON_UNITARY
}

// Starts on site p with equal amplitudes to the left and to the right. p must be below 13.
ring_even :: proc "contextless" (p: int) -> (r: Ring) {
	r.amp[2 * p], r.amp[2 * p + 1] = {1, 0, 0, 0}, {1, 0, 0, 0}
	r.sde = 1
	return r
}

// The coin of every site: (left, right) becomes (left + right, left - right) over sqrt(2). A site with a Tau reflector
// swaps the two directions instead, so nothing passes it. Both are their own inverse.
@(private)
ring_coin :: proc "contextless" (r: ^Ring, reflectors: u16) {
	for p in 0..<N_PROTO {
		a, b := r.amp[2 * p], r.amp[2 * p + 1]
		if reflectors >> uint(p) & 1 != 0 {
			r.amp[2 * p], r.amp[2 * p + 1] = oct_mul_sqrt2(b), oct_mul_sqrt2(a)
		} else {
			r.amp[2 * p], r.amp[2 * p + 1] = a + b, a - b
		}
	}
	r.sde += 1
}

// Everybody moves one site. Crossing the seam to the right multiplies by zeta^seam_r, to the left by zeta^-seam_r.
@(private)
ring_shift :: proc "contextless" (r: ^Ring, seam_r: int) {
	old := r.amp
	for p in 0..<N_PROTO {
		r.amp[2 * int(NEXT_P[p]) + 1] = oct_mul_zeta(old[2 * p + 1], seam_r if p == N_PROTO - 1 else 0)
		r.amp[2 * int(PREV_P[p])] = oct_mul_zeta(old[2 * p], -seam_r if p == 0 else 0)
	}
}

@(private)
ring_unshift :: proc "contextless" (r: ^Ring, seam_r: int) {
	old := r.amp
	for p in 0..<N_PROTO {
		r.amp[2 * p + 1] = oct_mul_zeta(old[2 * int(NEXT_P[p]) + 1], -seam_r if p == N_PROTO - 1 else 0)
		r.amp[2 * p] = oct_mul_zeta(old[2 * int(PREV_P[p])], seam_r if p == 0 else 0)
	}
}

// A refused step leaves the state as it was.
ring13_walk_step_checked :: proc "contextless" (r: ^Ring, seam_r: int, reflectors: u16 = 0) -> Status {
	if !ring_in_range(r) { return .REFUSED_OVERFLOW }
	next := r^
	ring_coin(&next, reflectors)
	ring_shift(&next, seam_r)
	ring_reduce(&next)
	if !ring_in_range(&next) { return .REFUSED_OVERFLOW }
	r^ = next
	return .OK_EXACT
}

ring13_walk_unstep :: proc "contextless" (r: ^Ring, seam_r: int, reflectors: u16 = 0) -> Status {
	if !ring_in_range(r) { return .REFUSED_OVERFLOW }
	next := r^
	ring_unshift(&next, seam_r)
	ring_coin(&next, reflectors)
	ring_reduce(&next)
	if !ring_in_range(&next) { return .REFUSED_OVERFLOW }
	r^ = next
	return .OK_EXACT
}

// Chance to be on one of the sites of the mask: (u + v*sqrt(2)) over 2^sde.
ring_weight :: proc "contextless" (r: ^Ring, sites: u16) -> (u, v: i64) {
	for p in 0..<N_PROTO {
		if sites >> uint(p) & 1 == 0 { continue }
		for x in r.amp[2 * p:2 * p + 2] {
			du, dv := oct_norm_sq(x)
			u += du
			v += dv
		}
	}
	return u, v
}

// Splits a walker on site 0, sends the halves once around the ring in opposite directions without any coin, and joins
// them again. The seam gives the halves a relative phase of zeta^(2 * seam_r). Chances of the two ports, in quarters.
seam_switch :: proc "contextless" (seam_r: int) -> [2]i64 {
	r: Ring
	r.amp[0] = {1, 0, 0, 0}
	ring_coin(&r, 0)
	return switch_ports(&r, seam_r)
}

// The same when something has recorded which way each half went: the chances of the halves add, not their amplitudes.
seam_switch_decohered :: proc "contextless" (seam_r: int) -> (ports: [2]i64) {
	for side in 0..<2 {
		half: Ring
		half.amp[side] = {1, 0, 0, 0}
		half.sde = 1
		ports += switch_ports(&half, seam_r)
	}
	return ports
}

@(private)
switch_ports :: proc "contextless" (r: ^Ring, seam_r: int) -> (ports: [2]i64) {
	for _ in 0..<N_PROTO {
		ring_shift(r, seam_r)
	}
	ring_coin(r, 0) // sde is 2 now, so squared norms count quarters
	for side in 0..<2 {
		ports[side], _ = oct_norm_sq(r.amp[side]) // the sqrt(2) part is zero for these states
	}
	return ports
}

Route :: enum u8 {
	NONE_DECOHERED,
	SYNAPSE_A_Z16,
	SYNAPSE_B_Z32,
}

// Only an all-or-nothing answer picks a synapse. Two equal ports can mean a lost phase or a phase of a quarter turn;
// this readout cannot tell them apart.
route_from_ports :: proc "contextless" (ports: [2]i64) -> Route {
	switch ports {
	case {4, 0}: return .SYNAPSE_A_Z16
	case {0, 4}: return .SYNAPSE_B_Z32
	}
	return .NONE_DECOHERED
}

ROUTE_TIP :: 49

// Puts a Tau barricade under the chosen synapse and sends one Kinesin up protofilament 6. Returns where it unloads.
route_deliver :: proc "contextless" (route: Route) -> (z: int, ok: bool) {
	t := track_init(ROUTE_TIP) or_return
	wall := uint(route) << 4
	if route != .NONE_DECOHERED {
		for p in 5..=7 {
			t.tau[p] |= 1 << wall
		}
	}
	motor_add(&t, .KINESIN, 6, 0) or_return
	track_run(&t, ROUTE_TIP + 1)
	return int(t.motor[0].z), t.motor[0].state == .CARGO_DELIVERED
}

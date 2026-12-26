package tb2

import tb "../../tubulina/src"

// Reads the seam phase in two ways instead of one: once as in a001, once with a quarter turn before the ports are joined.
// Together the two answers tell all four phases apart, and a lost phase from each of them.

Route :: enum u8 {
	NONE_DECOHERED = 0,
	SYNAPSE_R0_Z16 = 1,
	SYNAPSE_R1_Z24 = 2,
	SYNAPSE_R2_Z32 = 3,
	SYNAPSE_R3_Z40 = 4,
}

@(rodata)
WALL_OF := [Route]u8{.NONE_DECOHERED = 0, .SYNAPSE_R0_Z16 = 16, .SYNAPSE_R1_Z24 = 24, .SYNAPSE_R2_Z32 = 32, .SYNAPSE_R3_Z40 = 40}

// Chances of the two ports in quarters. After one lap the halves carry zeta^-seam_r and zeta^seam_r; `turn` more eighths
// go to the second half. recorded: something knows which way each half went, so chances add instead of amplitudes.
ports_after_lap :: proc "contextless" (seam_r, turn: int, recorded := false) -> (ports: [2]i64) {
	ONE :: tb.Octava{1, 0, 0, 0}
	a, b := tb.oct_mul_zeta(ONE, -seam_r), tb.oct_mul_zeta(ONE, seam_r + turn)
	if recorded {
		for x in ([2]tb.Octava{a, b}) {
			u, _ := tb.oct_norm_sq(x)
			ports += u
		}
		return ports
	}
	ports[0], _ = tb.oct_norm_sq(a + b)
	ports[1], _ = tb.oct_norm_sq(a - b)
	return ports
}

// Plain ports first, then those after a quarter turn. A pair that fits no phase counts as lost.
route_from_two :: proc "contextless" (plain, turned: [2]i64) -> Route {
	EVEN :: [2]i64{2, 2}
	switch {
	case plain == {4, 0} && turned == EVEN: return .SYNAPSE_R0_Z16
	case plain == {0, 4} && turned == EVEN: return .SYNAPSE_R2_Z32
	case plain == EVEN && turned == {0, 4}: return .SYNAPSE_R1_Z24
	case plain == EVEN && turned == {4, 0}: return .SYNAPSE_R3_Z40
	}
	return .NONE_DECOHERED
}

// Where a Kinesin unloads when the route decides which barricade stands.
deliver :: proc "contextless" (route: Route) -> (z: int, ok: bool) {
	t := tb.track_init(tb.ROUTE_TIP) or_return
	if route != .NONE_DECOHERED {
		for p in 5..=7 {
			t.tau[p] |= 1 << WALL_OF[route]
		}
	}
	tb.motor_add(&t, .KINESIN, 6, 0) or_return
	_, stuck := traffic_run(&t, POLICY_BEST, 100)
	return int(t.motor[0].z), stuck == 0
}

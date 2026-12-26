package tb2_tests

import "core:testing"
import tb "../../tubulina/src"
import tb2 "../src"

next :: proc(s: ^u64) -> u64 {
	s^ += 0x9e37_79b9_7f4a_7c15
	return tb.mix(s^, 0)
}

@(test)
every_rule_runs_back :: proc(t: ^testing.T) {
	s := u64(1)
	for table := 0; table < 65536; table += 97 {
		l: tb.Lattice
		for &w in l { w = next(&s) }
		x := l
		tb2.rule_run(&x, u16(table), 3)
		tb2.rule_run(&x, u16(table), -3)
		testing.expect(t, x == l)
	}
}

@(test)
notes_name_the_place :: proc(t: ^testing.T) {
	l: tb.Lattice
	testing.expect(t, tb2.note_of(&l) == 1 << 11)
	s := u64(2)
	for &w in l { w = next(&s) }
	for place in 0..<832 {
		x := l
		x[place >> 6] ~= 1 << uint(place & 63)
		testing.expect(t, tb2.note_of(&x) ~ tb2.note_of(&l) == u16(place | 1 << 10))
	}
}

@(test)
an_undamaged_run_needs_no_repair :: proc(t: ^testing.T) {
	l: tb.Lattice = 77
	g := tb2.log_init(&l)
	for _ in 0..<10 { testing.expect(t, tb2.log_step(&g, &l)) }
	was := l
	r := tb2.log_repair(&g, &l)
	testing.expect(t, r.ok && r.count == 0 && l == was)
}

@(test)
wide_products :: proc(t: ^testing.T) {
	h, l := tb2.mul_wide(max(u128), max(u128))
	testing.expect(t, h == max(u128) - 1 && l == 1)
	h, l = tb2.mul_wide(1 << 127, 6)
	testing.expect(t, h == 3 && l == 0)
	testing.expect(t, tb2.sign_zsqrt2(0, 0) == 0 && tb2.sign_zsqrt2(3, -2) == 1 && tb2.sign_zsqrt2(7, -5) == -1)
	testing.expect(t, tb2.sign_zsqrt2(max(i128), -max(i128)) == -1 && tb2.sign_zsqrt2(0, 5) == 1 && tb2.sign_zsqrt2(-5, 0) == -1)
}

@(test)
seam_moves_motors_along_the_helix :: proc(t: ^testing.T) {
	x, _ := tb.track_init(20)
	x.tau[12] |= 1 << 6
	testing.expect(t, tb.motor_add(&x, .KINESIN, 12, 5))
	tb2.traffic_step(&x, tb2.POLICY_BEST)
	testing.expect(t, x.motor[0].p == 0 && x.motor[0].z == 9)
	// Tau ahead and on the right, no dimer on the left: nowhere to go, so unload
	y, _ := tb.track_init(20)
	y.tau[0] |= 1 << 2
	y.tau[1] |= 1 << 2
	testing.expect(t, tb.motor_add(&y, .KINESIN, 0, 1))
	tb2.traffic_step(&y, tb2.POLICY_BEST)
	testing.expect(t, y.motor[0].state == .CARGO_DELIVERED && y.motor[0].z == 1)
}

@(test)
one_readout_is_not_enough :: proc(t: ^testing.T) {
	EVEN :: [2]i64{2, 2}
	testing.expect(t, tb2.ports_after_lap(1, 0) == EVEN && tb2.ports_after_lap(3, 0) == EVEN && tb2.ports_after_lap(1, 0, true) == EVEN)
	testing.expect(t, tb2.ports_after_lap(1, 2) != tb2.ports_after_lap(3, 2))
	testing.expect(t, tb2.route_from_two({4, 0}, {4, 0}) == .NONE_DECOHERED)
}

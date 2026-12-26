package arithmetica_a003

import "core:testing"

@(test)
test_a3_mother_and_sizes :: proc(t: ^testing.T) {
	m := a3_make_mother()
	hx := a3_hex32(a3_sha256_bytes(([^]u8)(&m)[:64]))
	testing.expect(t, string(hx[:]) == A3_MOTHER_HEX, "mother sha256 mismatch")
	testing.expect(t, size_of(A3_Episode_Rec_64) == 64, "rec size != 64")
	testing.expect(t, size_of(A3_Witness) == 56, "witness size != 56")
	testing.expect(t, size_of(P_InstRec) == 272, "inst size != 272")
}

@(test)
test_lcm_reference_independent :: proc(t: ^testing.T) {
	// gcd-based lcm versus prime-power reference (the reference once counted composites: regression)
	for a in u32(1) ..= 60 {
		for b in u32(1) ..= 60 {
			testing.expect(t, a3_lcm_u32(a, b) == s_ref_lcm({a, b}), "lcm mismatch")
		}
	}
}

@(test)
test_division_free_helpers :: proc(t: ^testing.T) {
	for n in i128(0) ..< 300 {
		for d in i128(1) ..< 40 {
			q := a3_div_i128_pos(n, d)
			testing.expect(t, q * d <= n && n < (q + 1) * d, "div wrong")
		}
	}
}

@(test)
test_gate_trap_fixtures_are_unit_tests_only :: proc(t: ^testing.T) {
	// hard-coded trap coefficients exercise the gate; the campaign gates fitted coefficients instead
	one: i64 = 1 << 24
	_, ok_bad := l_gate(8 * one, 8 * one)
	testing.expect(t, !ok_bad, "gross off-circle coefficients must be refused")
	_, ok_zero := l_gate(0, 0)
	testing.expect(t, ok_zero, "c1=c2=0 (y_n=-y_{n-4}) is on the circle")
}

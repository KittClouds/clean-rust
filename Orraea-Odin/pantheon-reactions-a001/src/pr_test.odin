package pantheon_reactions_a001

import "core:testing"

@(test)
test_division_free_primitives :: proc(t: ^testing.T) {
	// Verify exact pr_div_u64 and pr_round_div5_i64 across wide positive & negative range
	for x := i64(-100_000); x <= 100_000; x += 37 {
		q := pr_round_div5_i64(x)
		rem := x - 5 * q
		if rem < 0 { rem = -rem }
		testing.expect(t, rem <= 2, "pr_round_div5_i64 must satisfy |x - 5*q| <= 2")
	}
	// Exact check near 2^28 scale (Q20 wave amplitudes)
	for x := i64(-50_000_000); x <= 50_000_000; x += 999_983 {
		q := pr_round_div5_i64(x)
		rem := x - 5 * q
		if rem < 0 { rem = -rem }
		testing.expect(t, rem <= 2, "pr_round_div5_i64 large-scale exactness")
	}
	testing.expect_value(t, pr_div_u64(1000, 3), u64(333))
	testing.expect_value(t, pr_div_u64(0, 7), u64(0))
	testing.expect_value(t, pr_permille(3, 4), u32(750))
}

@(test)
test_r1_cfl_and_symmetry :: proc(t: ^testing.T) {
	r1 := run_r1_physis_fano()
	testing.expect(t, r1.cfl_ok, "R1 must have zero negative clamps")
	testing.expect(t, r1.silent_rest_ok, "R1 must achieve exact wave_sum == 0 after rest")
	testing.expect(t, r1.sym_control_flat, "R1 symmetric point control must stay isotropic")
}

@(test)
test_r3_intrinsic_invariant_and_mimic :: proc(t: ^testing.T) {
	r3 := run_r3_tubul_theseus()
	testing.expect(t, r3.b4_beats_all, "R3 B4 must heal rules and preserve G while clearing D")
	testing.expect(t, r3.b1_wipes_good, "R3 B1 factory reset must erase G")
	testing.expect(t, r3.b5_mimic_escapes, "R3 B5 mimic trap must escape intrinsic invariant honestly")
}

@(test)
test_r4_unitarity_and_nullspace :: proc(t: ^testing.T) {
	r4 := run_r4_pw_chiralia()
	testing.expect(t, r4.unitarity_ok, "R4 Q20 Pythagorean (3,4,5) Floquet unitarity must hold within 50 ppm")
	testing.expect(t, r4.nullspace_exact_0, "R4 disconnected cavity twins T8 & T9 must have bit-identical boundary traces")
}

@(test)
test_dual_run_determinism :: proc(t: ^testing.T) {
	a := run_pantheon_reactions_a001()
	b := run_pantheon_reactions_a001()
	testing.expect_value(t, a.origin_root, b.origin_root)
	testing.expect_value(t, a.total_ops, b.total_ops)
}

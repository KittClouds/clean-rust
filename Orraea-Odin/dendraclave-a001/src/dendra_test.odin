package dendraclave

import "core:testing"

@(test)
test_dendra_crucibles_and_budget :: proc(t: ^testing.T) {
	core := new(Dendraclave_Core)
	defer free(core)

	testing.expect(t, size_of(Dendraclave_Core) <= 65536, "Dendraclave_Core exceeds 65536 B charged budget")

	rep := run_all_crucibles(core)
	testing.expect(t, rep.d01.ok, "D01 minimum witness and left-kernel trap failed")
	testing.expect(t, rep.d02.ok, "D02 switched-twins and stationary fail-closed failed")
	testing.expect(t, rep.d03.ok, "D03 generative temporal transfer failed")
	testing.expect(t, rep.d04.ok, "D04 exact rewind, fibers, and Chronicle kernel bits failed")
	testing.expect(t, rep.d05.ok, "D05 certified online epoch forking failed")
	testing.expect(t, rep.d06.ok, "D06 incompressible negative boundary failed")
	testing.expect_value(t, rep.passed_cnt, u32(6))
	testing.expect(t, rep.all_ok, "Master all_ok failed")
}

@(test)
test_dendra_determinism_and_gf2_invariants :: proc(t: ^testing.T) {
	c1 := new(Dendraclave_Core)
	defer free(c1)
	c2 := new(Dendraclave_Core)
	defer free(c2)

	r1 := run_all_crucibles(c1)
	r2 := run_all_crucibles(c2)

	testing.expect_value(t, r1.origin_root, r2.origin_root)
	testing.expect_value(t, r1.d03.dendra_total_ops, r2.d03.dendra_total_ops)
	testing.expect_value(t, r1.d03.baseline_total_ops, r2.d03.baseline_total_ops)
	testing.expect_value(t, r1.d05.epoch_a_learn_ops, r2.d05.epoch_a_learn_ops)
	testing.expect_value(t, r1.d05.epoch_b_learn_ops, r2.d05.epoch_b_learn_ops)

	// Verify exact M * M^{-1} == I and R^{-1}(R(x)) == x on all 24 AGL(2,2) maps
	core_init(c1, 2, true)
	court_init_agl2(c1)
	for m: u8 = 0; m < AGL2_COUNT; m += 1 {
		g := &c1.court.all_agl2[m]
		testing.expect_value(t, g.invertible, u8(1))
		for x: u8 = 0; x < 4; x += 1 {
			y := affine_apply(g, x, nil)
			xr := affine_apply_inv(g, y, nil)
			testing.expect_value(t, xr, x)
		}
	}
}

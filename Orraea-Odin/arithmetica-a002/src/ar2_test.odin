package arithmetica_a002

import "core:testing"

@(test)
test_ar2_mother_and_sizes :: proc(t: ^testing.T) {
	m := ar2_make_mother()
	hx := ar2_hex32(ar2_sha256_bytes(([^]u8)(&m)[:64]))
	testing.expect(t, string(hx[:]) == AR2_MOTHER_HEX, "mother sha256 mismatch")
	testing.expect(t, size_of(AR2_Episode_Rec_64) == 64, "rec size != 64")
	testing.expect(t, size_of(AR2_Capsule_64) == 64, "cap size != 64")
	testing.expect(t, size_of(AR2_Question_Seed_16) == 16, "qs size != 16")
	testing.expect(t, AR2_TOTAL == 115712, "total != 115712")
}

@(test)
test_ar2_poly_lcm_and_isqrt :: proc(t: ^testing.T) {
	lut: [257]u16
	ar2_gf257_init_lut(&lut)
	r1 := [2]u16{43, 80}
	r2 := [2]u16{80, 135}
	p1 := ar2_poly_from_roots(r1[:])
	p2 := ar2_poly_from_roots(r2[:])
	pl := ar2_poly_lcm(p1, p2, &lut)
	testing.expect(t, pl.deg == 3, "trib lcm deg != 3")
	testing.expect(t, ar2_poly_divides(p1, pl, &lut) && ar2_poly_divides(p2, pl, &lut), "divisibility failed")

	for c in u64(1) ..= 3 {
		for n in u64(1) ..= 64 {
			_, ok := ar2_metallic_floor(n, c)
			testing.expect(t, ok, "metallic isqrt bracket failed")
		}
	}
	for n in u64(1) ..= 64 {
		_, ok := ar2_nonquad_floor(n)
		testing.expect(t, ok, "nonquad convergent bracket failed")
	}
}

@(test)
test_ar2_diophantia_and_gemini :: proc(t: ^testing.T) {
	testing.expect(t, ar2_lcm_u32(6, 4) == 12, "lcm failed")
	testing.expect(t, ar2_gcd_bin(51, 85) == 17, "gcd failed")

	t_ok  := ar2_gemini_unit_circle_cert("on", 0, 1)
	t_hyp := ar2_gemini_unit_circle_cert("hyp", -6, 11)
	t_cpx := ar2_gemini_unit_circle_cert("cpx", 0, 3)
	testing.expect(t, t_ok.authorized, "on-circle (0,1) rejected")
	testing.expect(t, !t_hyp.authorized && !t_hyp.ineq_bound, "hyperbolic (-6,11) not refused")
	testing.expect(t, !t_cpx.authorized && !t_cpx.ineq_disc, "complex-u (0,3) not refused")
}

package cw_tests

import "core:testing"
import cw "../src"

@(test)
test_fp_bm_and_cz_split :: proc(t: ^testing.T) {
	ops: u64 = 0
	split_ops: u64 = 0
	rng := cw.cw_rng_init(42)

	seq: [6]u64
	for i in 0 ..< 6 {
		seq[i] = cw.fp_add(
			cw.fp_mul(2, cw.fp_pow(3, u64(i), cw.P_65537), cw.P_65537),
			cw.fp_mul(5, cw.fp_pow(7, u64(i), cw.P_65537), cw.P_65537),
			cw.P_65537,
		)
	}
	c_poly: [cw.MAX_POLY_DEG + 1]u64
	L := cw.cw_bm_fp(seq[:], cw.P_65537, c_poly[:], &ops)
	testing.expect_value(t, L, 2)

	char_poly: cw.Cw_Poly
	char_poly.len = L + 1
	for i in 0 ..= L {
		char_poly.c[i] = c_poly[L - i]
	}
	cw.poly_trim(&char_poly)
	roots: [cw.MAX_TERMS]u64
	cnt, ok := cw.cz_split_roots(char_poly, cw.P_65537, &rng, roots[:], &ops, &split_ops)
	testing.expect(t, ok, "CZ split should succeed")
	testing.expect_value(t, cnt, 2)

	has3 := (roots[0] == 3 || roots[1] == 3)
	has7 := (roots[0] == 7 || roots[1] == 7)
	testing.expect(t, has3 && has7, "CZ roots must be {3, 7}")
}

@(test)
test_sidon_s1_deterministic :: proc(t: ^testing.T) {
	r1, r2: [7]cw.Sidon_Row
	_ = cw.cw_run_s1_sidon(&r1)
	_ = cw.cw_run_s1_sidon(&r2)
	for i in 0 ..< 7 {
		testing.expect_value(t, r1[i].exact16, r2[i].exact16)
		testing.expect_value(t, r1[i].false_accept16, 0)
		testing.expect_value(t, r1[i].adaptive_exact, 128)
	}
	for i in 0 ..< 5 {
		testing.expect_value(t, r1[i].exact16, 128)
	}
}

@(test)
test_coldh_tamper_and_chain :: proc(t: ^testing.T) {
	res := cw.cw_run_coldh_check(0xC091_0001)
	testing.expect(t, res.verified, "Cold-H seal/ok/tamper/broken_chain must all pass")
}

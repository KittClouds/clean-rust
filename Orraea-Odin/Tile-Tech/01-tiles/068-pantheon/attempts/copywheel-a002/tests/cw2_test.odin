package cw2_tests

import "core:testing"
import cw "../src"

@(test)
test_cw11_cw12_conservation_and_fewer_queries :: proc(t: ^testing.T) {
	tm := [3]cw.Cw2_Term{
		{vars = {0 = 2, 1 = 5}, deg = 2, coeff = 17},
		{vars = {0 = 11, 1 = 11, 2 = 19}, deg = 3, coeff = 23},
		{vars = {0 = 41}, deg = 1, coeff = cw.fp_sub(0, 17, cw.P_65537)},
	}
	t11 := cw.cw2_teacher_init(cw.P_65537, 64, tm[:])
	t12 := cw.cw2_teacher_init(cw.P_65537, 64, tm[:])
	b11, b12: cw.Cw2_Bill
	m11 := cw.cw2_acquire_spectral(&t11, 64, cw.P_65537, cw.G_65537, 4, 10, 4096, 4, 1, 0x1234, &b11)
	m12 := cw.cw2_acquire_spectral(&t12, 64, cw.P_65537, cw.G_65537, 4, 10, 4096, 4, 2, 0x1234, &b12)
	testing.expect_value(t, m11.verdict, cw.Cw2_Verdict.Exact_Recovered)
	testing.expect_value(t, m12.verdict, cw.Cw2_Verdict.Exact_Recovered)
	testing.expect(t, cw.cw2_terms_equal(m11.terms[:m11.len], m12.terms[:m12.len]), "CW-11 and CW-12 must recover identical polynomials")
	testing.expect(t, b12.teacher_calls < b11.teacher_calls, "CW-12 complementary conservation must use strictly fewer teacher calls than CW-11")
}

@(test)
test_cw12_n1024_end_to_end :: proc(t: ^testing.T) {
	tm := [2]cw.Cw2_Term{
		{vars = {0 = 888}, deg = 1, coeff = 1234},
		{vars = {0 = 17, 1 = 503}, deg = 2, coeff = 99},
	}
	tch := cw.cw2_teacher_init(cw.P_65537, 1024, tm[:])
	b: cw.Cw2_Bill
	m := cw.cw2_acquire_cw13(&tch, 1024, cw.P_65537, cw.G_65537, 3, 10, 4096, 4, 3, 0x5678, &b)
	testing.expect_value(t, m.verdict, cw.Cw2_Verdict.Exact_Recovered)
	testing.expect(t, cw.cw2_terms_equal(m.terms[:m.len], tm[:]), "Exact recovery at n=1024")
}

@(test)
test_coldh_acquired_model_roundtrip :: proc(t: ^testing.T) {
	tm := [2]cw.Cw2_Term{
		{vars = {0 = 0, 1 = 3}, deg = 2, coeff = 42},
		{vars = {0 = 5}, deg = 1, coeff = 19},
	}
	tch := cw.cw2_teacher_init(cw.P_65537, 16, tm[:])
	b: cw.Cw2_Bill
	m := cw.cw2_acquire_cw13(&tch, 16, cw.P_65537, cw.G_65537, 3, 10, 512, 4, 2, 0xABCD, &b)
	testing.expect_value(t, m.verdict, cw.Cw2_Verdict.Exact_Recovered)
	test_x := [16]u64{3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37, 41, 43, 47, 53, 59}
	ch := cw.cw2_run_coldh_model_roundtrip(&m, test_x[:])
	testing.expect(t, ch.verified, "Cold-H model seal/restore/tamper/broken_chain/exec must all pass")
}

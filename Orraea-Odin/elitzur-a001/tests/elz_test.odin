package elitzur_a001_tests

import "core:testing"
import elz "../src"

@(test)
test_classic_ev1993_exact_quarters :: proc(t: ^testing.T) {
	emp := elz.elz_classic_ev1993(false)
	bmb := elz.elz_classic_ev1993(true)
	testing.expect(t, emp.p_port_b_ppm >= 999_999 && emp.p_port_a_ppm <= 1 && emp.p_boom_ppm == 0)
	testing.expect(t, bmb.p_boom_ppm >= 499_999 && bmb.p_boom_ppm <= 500_001)
	testing.expect(t, bmb.p_port_a_ppm >= 249_999 && bmb.p_port_a_ppm <= 250_001)
	testing.expect(t, bmb.p_port_b_ppm >= 249_999 && bmb.p_port_b_ppm <= 250_001)
	testing.expect_value(t, emp.total_ppm, u32(1_000_000))
	testing.expect_value(t, bmb.total_ppm, u32(1_000_000))
}

@(test)
test_kwiat_zeno_ladder_monotonic_suppression :: proc(t: ^testing.T) {
	ladder := [7]elz.Pythag_Splitter{elz.SP_N4, elz.SP_N8, elz.SP_N16, elz.SP_N32, elz.SP_N64, elz.SP_N128, elz.SP_N256}
	prev_boom: u32 = 1_000_000
	for sp in ladder {
		emp := elz.elz_zeno_eval(sp, 0)
		bmb := elz.elz_zeno_eval(sp, 1_000_000)
		testing.expect(t, emp.p_port_b_ppm >= 999_998)
		testing.expect(t, bmb.p_boom_ppm < prev_boom)
		testing.expect(t, bmb.total_ppm >= 999_998 && bmb.total_ppm <= 1_000_002)
		prev_boom = bmb.p_boom_ppm
	}
	// At N=256, detonation probability drops below 1.0% (< 10,000 ppm) and IFM exceeds 99.0%!
	b256 := elz.elz_zeno_eval(elz.SP_N256, 1_000_000)
	testing.expect(t, b256.p_port_a_ppm > 990_000 && b256.p_boom_ppm < 10_000)
}

@(test)
test_slaz_counterfactual_chained_zeno :: proc(t: ^testing.T) {
	o0 := elz.elz_slaz_eval(elz.SP_N16, elz.SP_N256, 0)
	o1 := elz.elz_slaz_eval(elz.SP_N16, elz.SP_N256, 1)
	testing.expect(t, o0.total_ppm >= 999_998 && o0.total_ppm <= 1_000_002)
	testing.expect(t, o1.total_ppm >= 999_998 && o1.total_ppm <= 1_000_002)
	// Bob=0 (OPEN) -> high Port A, ~0 Port B; Bob=1 (BLOCK) -> high Port B, ~0 Port A!
	testing.expect(t, o0.p_port_a_ppm > 850_000 && o0.p_port_b_ppm < 10)
	testing.expect(t, o1.p_port_b_ppm > 900_000 && o1.p_port_a_ppm < 5_000)
}

@(test)
test_counterfactual_64bit_message_transfer :: proc(t: ^testing.T) {
	msg := u64(0xDEAD_BEEF_CAFE_BABE)
	tx := elz.elz_counterfactual_tx64(elz.SP_N16, elz.SP_N256, msg, 1234567)
	testing.expect_value(t, tx.accepted_zero_particle, 64)
	testing.expect(t, tx.bits_correct >= 63)
}

@(test)
test_minefield_zeno_beats_classical_detonation :: proc(t: ^testing.T) {
	cl := elz.elz_sweep_minefield(0, elz.SP_N128, 64, 64, 777)
	zn := elz.elz_sweep_minefield(2, elz.SP_N128, 64, 64, 777)
	testing.expect_value(t, cl.bombs_detonated, 64)
	testing.expect_value(t, cl.bombs_ifm, 0)
	testing.expect(t, zn.bombs_detonated <= 5 && zn.bombs_ifm >= 59 && zn.empty_correct == 64)
}

@(test)
test_physis_living_gel_low_scar_sensing :: proc(t: ^testing.T) {
	cl := elz.elz_probe_living_gel(0, elz.SP_N128, 128, 128, 909)
	zn := elz.elz_probe_living_gel(2, elz.SP_N128, 128, 128, 909)
	testing.expect_value(t, cl.hot_scarred, 128)
	testing.expect_value(t, cl.mean_scar_dk_x100, u32(2000))
	testing.expect(t, zn.classified_ok == 256 && zn.hot_scarred <= 8 && zn.mean_scar_dk_x100 < 150)
}

@(test)
test_semitransparent_bomb_degrades_zeno :: proc(t: ^testing.T) {
	opaque := elz.elz_zeno_eval(elz.SP_N64, 1_000_000)
	weak   := elz.elz_zeno_eval(elz.SP_N64, 250_000)
	testing.expect(t, opaque.p_port_a_ppm > 960_000)
	// Weakly-absorbing bomb (25% opacity) lets coherent amplitude leak, sharply degrading IFM!
	testing.expect(t, weak.p_port_a_ppm < opaque.p_port_a_ppm - 100_000)
	testing.expect(t, weak.total_ppm >= 999_995 && weak.total_ppm <= 1_000_005)
}

@(test)
test_phase_jitter_destroys_high_n_empty_coherence :: proc(t: ^testing.T) {
	clean := elz.elz_zeno_under_phase_jitter(elz.SP_N256, false, elz.PHASE_NONE, 42)
	testing.expect(t, clean.p_port_b_ppm >= 999_998)
	sum_b: u64 = 0
	for s in 0 ..< 16 {
		noisy := elz.elz_zeno_under_phase_jitter(elz.SP_N256, false, elz.PHASE_11DEG, u64(42 + s))
		testing.expect(t, noisy.total_ppm >= 999_998 && noisy.total_ppm <= 1_000_002)
		sum_b += u64(noisy.p_port_b_ppm)
	}
	mean_b := sum_b / 16
	testing.expect(t, mean_b < 700_000)
}

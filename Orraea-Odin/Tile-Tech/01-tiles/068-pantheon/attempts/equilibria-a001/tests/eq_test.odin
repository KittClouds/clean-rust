package eq_tests

import "core:testing"
import eq "../src"

@(test)
test_coexistence_reversible_restoration :: proc(t: ^testing.T) {
	st := eq.Eq_Coex_State{k_lut = 0xAAAA_AAAA_AAAA_AAAA, h_lut = 0}
	// Contradict address 0 repeatedly -> expresses H_t=1 without overwriting K_t=0!
	for _ in 0 ..< 4 {
		_ = eq.eq_coex_update(&st, 0, 1, 2, 1, 6, 4)
	}
	testing.expect_value(t, eq.eq_coex_predict(&st, 0), u8(1))
	testing.expect_value(t, u8(st.k_lut & 1), u8(0)) // K_t preserved!
	// Now original law returns (0) -> restores K_t!
	for _ in 0 ..< 4 {
		_ = eq.eq_coex_update(&st, 0, 0, 2, 1, 6, 4)
	}
	testing.expect_value(t, eq.eq_coex_predict(&st, 0), u8(0))
}

@(test)
test_axon_dendrite_fencing_and_lesion :: proc(t: ^testing.T) {
	rep, _ := eq.eq_run_axon_dendrite_test()
	testing.expect_value(t, rep.stale_rej_pct, 100)
	testing.expect(t, rep.adaptive_lesion_acc_pct > rep.fixed_lesion_acc_pct, "Adaptive dendrite must beat fixed under lesion")
}

@(test)
test_coldh_coex_roundtrip :: proc(t: ^testing.T) {
	st := eq.Eq_Coex_State{
		k_lut = 0x0123_4567_89AB_CDEF,
		h_lut = 0xFEDC_BA98_7654_3210,
		h_active = 0x00FF,
		axon_gen = 42,
		dendrite_mask = 0x0B,
	}
	ch := eq.eq_run_coldh_roundtrip(&st)
	testing.expect(t, ch.verified, "Cold-H coexistence roundtrip must verify")
}

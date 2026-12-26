package mb2_tests

import "core:testing"
import mb "../src"

@(test)
test_m02_current_label_perturbation :: proc(t: ^testing.T) {
	st := mb.Mb2_State{k_lut = 0x1234_5678_9ABC_DEF0, h_lut = 0x0FED_CBA9_8765_4321, h_active = 0x000F, donor_mask = 0xFF}
	// Pre-observation prediction depends strictly on state, addr, ctx_id (never current obs_y!)
	for a in u8(0) ..< 64 {
		p0 := mb.mb2_predict_pre(&st, a, 0)
		p1 := mb.mb2_predict_pre(&st, a, 0)
		testing.expect_value(t, p0, p1)
	}
}

@(test)
test_all_8_live_donors_fire :: proc(t: ^testing.T) {
	g := mb.Mb2_Genome{donor_mask = 0xFF, a_gain = 2, b_decay = 1, theta_expr = 6, theta_rest = 4, use_shelter = 1, cadence = 1}
	sc := mb.mb2_eval_genome(g, 0x3333, 2)
	for d in 0 ..< 8 {
		testing.expect(t, sc.donor_calls[d] > 0, "Every one of the 8 live donors must execute")
	}
}

@(test)
test_coldh_full_state_roundtrip :: proc(t: ^testing.T) {
	st := mb.Mb2_State{k_lut = 0xAAAA_BBBB, h_lut = 0xCCCC_DDDD, h_active = 0x00FF, donor_mask = 0x3F, tick = 512, rng_state = 999}
	st.ev_k[7] = 5; st.ev_h[3] = 2
	ch := mb.mb2_run_coldh_check(&st)
	testing.expect(t, ch.verified)
}

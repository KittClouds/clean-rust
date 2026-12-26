package synaptogenesis_next_test

import "core:testing"
import sgn "../src"

@(test)
test_cryostasis_invariance_and_prequential_read :: proc(t: ^testing.T) {
	decay, pinned := sgn.sgn_verify_per_component_cryostasis()
	testing.expect(t, decay > 0, "alpha < 1 must drift even with b=w=0")
	testing.expect_value(t, pinned, u64(0))

	g := sgn.Sgn_Genome{arm = .VERNALIS_TRI, switch_margin = 2, act_miss_trig = 4, cooldown_ticks = 3, cryo_lock_hits = 3, step_gain = 1, cyto_budget = 256}
	st: sgn.Sgn_State
	sgn.sgn_init_state(&st, g)
	met: sgn.Sgn_Metrics
	for k in 0 ..< 16 {
		p := sgn.sgn_predict_pre(&st, g, k)
		sgn.sgn_update(&st, g, k, p, k & 7, &met)
	}
	// Pure read-only predict must NOT mutate state digest!
	d0 := sgn.sgn_state_digest(&st)
	_ = sgn.sgn_predict_pre(&st, g, 3)
	_ = sgn.sgn_predict_pre(&st, g, 7)
	d1 := sgn.sgn_state_digest(&st)
	testing.expect_value(t, d1, d0)
}

@(test)
test_cytoplasma_ledger_and_conservation :: proc(t: ^testing.T) {
	g := sgn.Sgn_Genome{arm = .CYTOPLASMA, switch_margin = 2, act_miss_trig = 4, cooldown_ticks = 3, cryo_lock_hits = 3, step_gain = 1, cyto_budget = 64, cyto_reclaim = 1}
	m := sgn.sgn_eval_genome(g, 0x1111, 2)
	testing.expect(t, m.cyto_ledger_balanced, "CYTOPLASMA token ledger must remain strictly balanced")

	g_cap := sgn.Sgn_Genome{arm = .PALINGENESIS_CAP, switch_margin = 2, act_miss_trig = 4, cooldown_ticks = 3, cryo_lock_hits = 3, step_gain = 1, cyto_budget = 256, cap_interval = 32}
	mc := sgn.sgn_eval_genome(g_cap, 0x2222, 2)
	testing.expect_value(t, mc.cap_drifts, u64(0))
}

@(test)
test_coldh_full_validation_and_resume :: proc(t: ^testing.T) {
	g := sgn.Sgn_Genome{arm = .PALINGENESIS_CAP, switch_margin = 2, act_miss_trig = 4, cooldown_ticks = 3, cryo_lock_hits = 3, step_gain = 1, cyto_budget = 256, cap_interval = 16}
	st: sgn.Sgn_State
	sgn.sgn_init_state(&st, g)
	met: sgn.Sgn_Metrics
	for k in 0 ..< 48 {
		p := sgn.sgn_predict_pre(&st, g, k & 15)
		sgn.sgn_update(&st, g, k & 15, p, (k * 3) & 7, &met)
	}
	res := sgn.sgn_run_coldh_check(&st, g)
	testing.expect(t, res.reject_malformed, "must reject bad magic")
	testing.expect(t, res.reject_bad_idx, "must reject invalid active_c")
	testing.expect(t, res.reject_bad_cyto, "must reject corrupted CYTOPLASMA ledger")
	testing.expect(t, res.restore_exact, "must restore byte-exact state")
	testing.expect(t, res.resume_parity, "must match 128-tick resumed execution")
	testing.expect(t, res.verified, "Cold-H full verification must pass")
}

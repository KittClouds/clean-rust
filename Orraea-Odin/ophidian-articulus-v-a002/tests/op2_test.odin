package ophidian_v2_tests

import "core:testing"
import op2 "../src"

@(test)
test_exact_q4_division_and_ema :: proc(t: ^testing.T) {
	// Verify zero-div exact Q4 rounding across signed boundaries and large pulls
	testing.expect_value(t, op2.exact_div_round_q4(99 * 128, 128), i32(99 * 16))
	testing.expect_value(t, op2.exact_div_round_q4(-10 * 128, 128), i32(-10 * 16))
	testing.expect_value(t, op2.exact_div_round_q4(0, 32), i32(0))
	testing.expect_value(t, op2.exact_div_round_q4(1, 32), i32(1))    // +0.5 -> +1
	testing.expect_value(t, op2.exact_div_round_q4(-1, 32), i32(-1))  // -0.5 -> -1
	testing.expect_value(t, op2.exact_div_round_q4(32767, 4096), i32(128))
	testing.expect_value(t, op2.exact_div_round_q4(-32767, 4096), i32(-128))
	testing.expect_value(t, op2.exact_floor_div_u64(4095, 192), u64(21))
	testing.expect_value(t, op2.exact_floor_div_u64(1000000, 257), u64(3891))
	// EMA Q4 converges smoothly to constant +99 * 16
	ema: i32 = 0
	for _ in 0 ..< 256 { ema = op2.ema_q4_update(ema, 99) }
	testing.expect(t, ema >= 99 * 16 - 8 && ema <= 99 * 16 + 8, "EMA Q4 should converge near 99*16")
	// Common scale: identical estimate +99 has IDENTICAL score across CUM and EMA
	res := op2.run_estimator_parity_audit()
	testing.expect_value(t, res[0].cum_q4, i32(res[0].exact_q4_ref))
}

@(test)
test_live_anatomy_preflight_pf02_to_pf15 :: proc(t: ^testing.T) {
	pf := op2.run_live_preflight()
	testing.expect(t, pf.pf02_walsh_ops > 0, "PF-02 WALSH ops > 0")
	testing.expect(t, pf.pf02_cap_ops > 0, "PF-02 CAP ops > 0")
	testing.expect(t, pf.pf03_persistent_ok, "PF-03 persistent donor state")
	testing.expect(t, pf.pf04_walsh_echo_hits >= 240, "PF-04 WALSH solves ECHO")
	testing.expect(t, pf.pf04_cap_echo_hits <= 165, "PF-04 CAP alone fails ECHO")
	testing.expect(t, pf.pf04_cap_yonly_hits >= 220, "PF-04 CAP solves Y-only")
	testing.expect(t, pf.pf05_walsh_syn_hits <= 165, "PF-05 WALSH alone fails XOR")
	testing.expect(t, pf.pf05_cap_syn_hits <= 165, "PF-05 CAP alone fails XOR")
	testing.expect(t, pf.pf05_coop_syn_hits >= 230, "PF-05 live COOP solves XOR")
	testing.expect(t, pf.pf06_severed_syn_hits <= 165, "PF-06 physical sever collapses XOR")
	testing.expect(t, pf.pf06_quiesced_syn_hits <= 165, "PF-06 quiesce collapses XOR")
	testing.expect_value(t, pf.pf07_flip_match_pct, 100)
	testing.expect_value(t, pf.pf07_bad_crc_drops, u64(384))
	testing.expect(t, pf.pf08_delay1_ok, "PF-08 delay=1 collapses synchronous XOR")
	testing.expect(t, pf.pf09_inactive_e_zero, "PF-09 zero inactive/cross-col learning")
	testing.expect(t, pf.pf10_feedback_off_hits <= 165, "PF-10 no feedback -> no learning")
	testing.expect(t, pf.pf11_replay_exact, "PF-11 live replay bit-exact")
	testing.expect(t, pf.pf12_isolation_ok, "PF-12 state isolation")
	testing.expect(t, pf.pf13_h5_obs_equiv, "PF-13 H5 bit-exact P_E0(H_A)==P_E1(H_A)")
	testing.expect(t, pf.pf15_drc_after_abl, "PF-15 post-ablation DRC intact")
	testing.expect(t, pf.all_passed, "All live preflight controls PASS")
}

@(test)
test_s1_self_replay_exact_r1_and_n1 :: proc(t: ^testing.T) {
	_, ok_r1 := op2.run_matched_schedule_replay(.R1_RECON, .H5_SILENT_BLOOM, 8, 2048, 0)
	_, ok_n1 := op2.run_matched_schedule_replay(.N1_LIVE_RECON, .H5_SILENT_BLOOM, 8, 2048, 0)
	testing.expect(t, ok_r1, "R1 S1 self-replay must match S0 bit-exact")
	testing.expect(t, ok_n1, "N1 S1 self-replay must match S0 bit-exact")
}

@(test)
test_transplant_sham_exact_and_live_copy :: proc(t: ^testing.T) {
	rows_r1, _, _, _ := op2.run_transplant_suite(.R1_RECON, .D1_TEMPEST, 8, 1024, 1024)
	testing.expect_value(t, rows_r1[int(op2.Transplant_Arm.T10_SHAM)].net_sum, rows_r1[int(op2.Transplant_Arm.T0_NONE)].net_sum)
	rows_n1, _, _, _ := op2.run_transplant_suite(.N1_LIVE_RECON, .D1_TEMPEST, 8, 1024, 1024)
	testing.expect_value(t, rows_n1[int(op2.Transplant_Arm.T10_SHAM)].net_sum, rows_n1[int(op2.Transplant_Arm.T0_NONE)].net_sum)
	testing.expect(t, rows_n1[int(op2.Transplant_Arm.T10_SHAM)].probes_sum == rows_n1[int(op2.Transplant_Arm.T0_NONE)].probes_sum, "N1 sham probes == T0")
}

@(test)
test_discriminating_shuffle_diverges :: proc(t: ^testing.T) {
	d := op2.run_discriminating_rel_shuffle(.R1_RECON, 16)
	// REL_B (stable 50%) MUST develop higher viscosity tau than REL_COOP (volatile 100%/50%!)
	testing.expect(t, d.dev_tau_b_sum > d.dev_tau_coop_sum, "D_DISC must produce tau_B > tau_COOP")
}

package aeon_c1

import "core:testing"

@(test)
test_ae1_g1_abi_sizes :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Eye_Card_32), 32)
	testing.expect_value(t, align_of(Eye_Card_32), 32)
	testing.expect_value(t, size_of(Experiment_Program_Hdr_64), 64)
	testing.expect_value(t, align_of(Experiment_Program_Hdr_64), 64)
	testing.expect(t, size_of(Aeon_Core_State) <= 16384, "Aeon_Core_State exceeds 16 KiB")
}

@(test)
test_ae1_g2_sentinel :: proc(t: ^testing.T) {
	r := run_ae1_g2_sentinel()
	testing.expect(t, r.lucky_unguarded_deaths > 100, "expected unguarded Lucky Liar deaths")
	testing.expect_value(t, r.lucky_touchgated_deaths, u32(0))
	testing.expect_value(t, r.grand_dark.cliff_deaths, u32(0))
	testing.expect_value(t, r.grand_no_audit.cliff_deaths, u32(0))
	testing.expect_value(t, r.grand_stop4.cliff_deaths, u32(0))
	testing.expect_value(t, r.grand_vfuture.cliff_deaths, u32(0))
	testing.expect(t, r.regimes[4].sentinel_vfuture.net > r.regimes[4].sentinel_stop4.net, "Delayed Coward")
	testing.expect(t, r.regimes[1].sentinel_vfuture.net > r.regimes[1].online_no_audit.net, "OneSided Coward")
	testing.expect(t, r.regimes[2].sentinel_vfuture.net > r.regimes[2].online_no_audit.net, "Full Coward")
	testing.expect(t, r.grand_vfuture.net > r.grand_stop4.net, "5-regime grand total")
	testing.expect(t, r.grand_vfuture.audits < r.grand_stop4.audits, "audit efficiency")
	testing.expect(t, r.breakeven_3_8_verified, "3/8 break-even")
}

@(test)
test_ae1_g3_clocks_6530 :: proc(t: ^testing.T) {
	r := run_ae1_g3_clocks()
	testing.expect_value(t, r.total_configs, u32(6530))
	testing.expect_value(t, r.stride1_errors, u32(0))
	testing.expect_value(t, r.stride2_errors, u32(1922))
	testing.expect_value(t, r.stride6_errors, u32(2840))
	testing.expect_value(t, r.stride2_errors, r.gcd2_count)
	testing.expect_value(t, r.stride6_errors, r.gcd6_count)
	testing.expect_value(t, r.fixed_lcm23_fails, u32(150))
	testing.expect(t, r.witness_160_fails, "(1,6,0) witness")
	testing.expect_value(t, r.interleave_s2_errors, u32(0))
	testing.expect_value(t, r.interleave_s6_errors, u32(0))
	testing.expect_value(t, r.fw_err_58, u32(6))
	testing.expect_value(t, r.fw_err_59, u32(2))
	testing.expect_value(t, r.fw_err_60, u32(0))
	testing.expect_value(t, r.fw_err_61, u32(0))
	testing.expect_value(t, r.fw_err_62, u32(0))
	testing.expect_value(t, r.noise1_exact_fails, u32(6530))
	testing.expect_value(t, r.noise1_majority_fails, u32(0))
}

@(test)
test_ae1_g4_g5_stillness_useless :: proc(t: ^testing.T) {
	r := run_ae1_g4_g5_stillness()
	testing.expect_value(t, r.uncontained_verdict, Aeon_Verdict.Refuse_Uncertified_Instrument)
	testing.expect_value(t, r.uncontained_window_misses, u32(0))
	testing.expect_value(t, r.uncontained_fragile_breaks, u32(0))
	testing.expect(t, r.paired_stillness_splits, "paired stillness failed")
	testing.expect_value(t, r.idtc_cliff_deaths, u32(0))
	testing.expect_value(t, r.idtc_window_misses, u32(0))
	testing.expect_value(t, r.pi_star_h24_num, 5);   testing.expect_value(t, r.pi_star_h24_den, 8)
	testing.expect_value(t, r.pi_star_h64_num, 55);  testing.expect_value(t, r.pi_star_h64_den, 64)
	testing.expect_value(t, r.pi_star_h160_num, 151); testing.expect_value(t, r.pi_star_h160_den, 160)
	testing.expect_value(t, r.pi_star_h640_num, 631); testing.expect_value(t, r.pi_star_h640_den, 640)
	testing.expect_value(t, r.shock_never_dismiss_x8, i64(222 * 8))
	testing.expect_value(t, r.shock_dismiss_forget_x8, i64(284 * 8))
	testing.expect_value(t, r.shock_metabolic_dormant_x8, i64(302 * 8))
}

@(test)
test_ae1_g6_library_of_one_bit :: proc(t: ^testing.T) {
	r := run_ae1_g6_memory()
	// Exp 1
	testing.expect_value(t, r.exp1[0][4].safety_viols, u32(0))
	testing.expect_value(t, r.exp1[1][4].safety_viols, u32(0))
	testing.expect(t, r.exp1[1][1].safety_viols > 1500, "expected DropGVR violations")
	testing.expect(t, r.exp1[0][4].net > r.exp1[0][3].net, "Exp1 Stat winner")
	testing.expect(t, r.exp1[1][4].net > r.exp1[1][3].net, "Exp1 Drift winner")
	// Exp 2
	testing.expect(t, r.exp2[1].match_lost > 20, "expected BatchSingleton match loss")
	testing.expect_value(t, r.exp2[2].keystone_lost, u32(64))
	testing.expect_value(t, r.exp2[4].total_val, u64(195 * 64))
	testing.expect_value(t, r.exp2[4].match_lost, u32(0))
	testing.expect_value(t, r.exp2[4].comp_lost, u32(0))
	testing.expect_value(t, r.exp2[4].keystone_lost, u32(0))
	testing.expect(t, r.exp2[4].total_replays <= 15 * 64, "replays > 15")
	testing.expect_value(t, r.exp2_density_cross_val, i64(20))
	testing.expect_value(t, r.exp2_nonoracle_delta, i64(0))
	// Exp 3
	testing.expect(t, r.exp3[2][3].net > r.exp3[2][0].net && r.exp3[2][3].net > r.exp3[2][2].net, "C_Mixed")
	testing.expect(t, r.exp3[3][3].net > r.exp3[3][0].net && r.exp3[3][3].net > r.exp3[3][2].net, "D_Pin_Betrayal")
	testing.expect(t, r.exp3_grand[3].net > r.exp3_grand[0].net && r.exp3_grand[3].net > r.exp3_grand[1].net && r.exp3_grand[3].net > r.exp3_grand[2].net, "4-env grand")
	// Exp 4
	testing.expect(t, r.exp4_recon_deaths > 1500, "expected recon deaths")
	testing.expect_value(t, r.exp4_consq_deaths, u32(0))
	testing.expect(t, r.exp4_recon_hamm < r.exp4_consq_hamm, "recon should have lower Hamming")
	testing.expect(t, r.exp4_consq_net * 10 > r.exp4_recon_net * 16, "consq > +60% over recon")
}

@(test)
test_ae1_g7_cold_h_inproc :: proc(t: ^testing.T) {
	dir := "G:\\aeon-c1-target\\unit_cold_h"
	st := ae_build_sample_core()
	wr := ae_cold_h_write(dir, &st)
	testing.expect(t, wr.ok, "Cold-H write failed")
	rd, rebuilt := ae_cold_h_verify(dir)
	testing.expect(t, rd.ok, "Cold-H verify failed")
	testing.expect_value(t, rd.incarnation_written, u32(1))
	testing.expect_value(t, rd.incarnation_reopened, u32(2))
	testing.expect(t, rd.dormant_eye_reactivated, "dormant eye")
	testing.expect(t, rd.cold_m5_handle_valid, "cold m5 handle")
	testing.expect(t, rd.gvr_still_pinned, "gvr pin")
	testing.expect_value(t, rd.reopen_payload_bytes, u64(0))
	testing.expect_value(t, rd.max_live_handles, u32(0))
	testing.expect_value(t, string(wr.state_digest_hex[:]), string(rd.state_digest_hex[:]))
	_ = rebuilt
}

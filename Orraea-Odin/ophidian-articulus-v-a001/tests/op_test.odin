package ophidian_test

import "core:testing"
import op "../src"

@(test)
test_zero_div_and_abi :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(op.Ophidian_Receipt_64), 64)
	testing.expect_value(t, align_of(op.Ophidian_Receipt_64), 64)
	q := op.zero_div_i64_u32(1000, 10)
	testing.expect(t, q >= 98 && q <= 101)
	qn := op.zero_div_i64_u32(-1000, 4)
	testing.expect(t, qn <= -248 && qn >= -252)
}

@(test)
test_stage_a_live_tilewires_anatomy :: proc(t: ^testing.T) {
	sa := op.run_stage_a_anatomy()
	testing.expect(t, sa.drc_ok)
	testing.expect(t, sa.walsh_only_echo_hits >= 240)
	testing.expect(t, sa.cap_only_echo_hits <= 160)
	testing.expect(t, sa.walsh_only_syn_hits <= 160)
	testing.expect(t, sa.cap_only_syn_hits <= 160)
	testing.expect(t, sa.coop_syn_hits >= 240)
	testing.expect(t, sa.severed_syn_hits <= 160)
	testing.expect(t, sa.h5_obs_equiv_exact)
	testing.expect(t, sa.packets_bad_crc == 0)
	testing.expect(t, sa.passed)
}

@(test)
test_silent_bloom_v2_blind_vs_v6_discovers :: proc(t: ^testing.T) {
	cfg_v2 := op.default_cfg(.V2_COMPETENCE, .EMA_Q12)
	cfg_v6 := op.default_cfg(.V6_ACQ_VISC, .EMA_Q12, .V_ASYM)
	c2 := op.run_cell(&cfg_v2, .H5_SILENT_BLOOM, .CLEAN, 32, 4096, 0x1234)
	c6 := op.run_cell(&cfg_v6, .H5_SILENT_BLOOM, .CLEAN, 32, 4096, 0x1234)
	// V2 is reactive-only -> must discover far fewer blooms than V6 (which discovers silently!)
	testing.expect(t, c6.bloom_disc_sum > c2.bloom_disc_sum)
	testing.expect(t, c6.net_util_sum > c2.net_util_sum)
}

@(test)
test_twin_divergence_and_cbwa_seal :: proc(t: ^testing.T) {
	tw := op.run_twin_experiment(.V_ASYM, 16)
	testing.expect(t, tw.stat_dev_tau_b_avg != tw.fast_dev_tau_b_avg)
	cfg := op.default_cfg(.V6_ACQ_VISC, .EMA_Q12, .V_ASYM)
	raw := transmute([size_of(op.Org_Config)]u8)cfg
	rec := op.Ophidian_Receipt_64{magic = op.OP_MAGIC, state_epoch = 1}
	ok, bytes, _ := op.op_cbwa_seal(raw[:], {rec})
	testing.expect(t, ok && bytes > 64)
}

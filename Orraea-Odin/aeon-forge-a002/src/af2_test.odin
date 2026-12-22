package aeon_forge_a002

import "core:testing"

@(test)
test_af2_g1_abi_sizes :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Expr_Node_16), 16)
	testing.expect_value(t, align_of(Expr_Node_16), 16)
	testing.expect_value(t, size_of(Macro_Template_64), 64)
	testing.expect_value(t, align_of(Macro_Template_64), 64)
	testing.expect_value(t, size_of(Plastic_Edge_32), 32)
	testing.expect_value(t, size_of(Search_Gauge_16), 16)
	testing.expect(t, size_of(AF2_Core_State) <= 32768, "AF2_Core_State exceeds 32 KiB")
}

@(test)
test_af2_g3_oracle :: proc(t: ^testing.T) {
	r := run_af2_g3_oracle()
	testing.expect(t, r.tt_theorem_exact, "16 truth tables theorem")
	testing.expect_value(t, r.tt_passed_count, 8)
	testing.expect_value(t, r.tt_failed_count, 8)
	testing.expect(t, r.xor_and_or_pass && r.eq_nand_nor_fail, "XOR/AND/OR pass, EQ/NAND/NOR fail")
	testing.expect_value(t, r.tariff_orig_cost, 8)
	testing.expect_value(t, r.tariff_pull_cost, 9)
	testing.expect_value(t, r.parent_orig_cost, 15)
	testing.expect_value(t, r.parent_pull_cost, 12)
	testing.expect_value(t, r.dag_orig_cost, 4)
	testing.expect_value(t, r.dag_pull_cost, 8)
	testing.expect_value(t, r.val_only_key_cost, 9)
	testing.expect_value(t, r.root_op_key_cost, 6)
	testing.expect(t, r.scaling_parity_ok, "scaling parity")
	testing.expect_value(t, r.small_oracle_miss, 0)
}

@(test)
test_af2_g2_forensic_720_exact :: proc(t: ^testing.T) {
	fa: Forensic_Arena
	forensic_arena_init(&fa)
	defer forensic_arena_destroy(&fa)

	r := run_af2_g2_forensic(&fa)
	testing.expect_value(t, r.r1_unp_masked, 466)
	testing.expect_value(t, r.r2_unp_masked, 68899)
	testing.expect_value(t, r.r3_unp_masked, 4448)
	testing.expect_value(t, r.r2_cf_dd_zskip, 10765)
	testing.expect_value(t, r.r3_cf_dd_zskip, 41083)
	testing.expect_value(t, r.perm_total, 720)
	testing.expect_value(t, r.mono_violations, 0)
}

@(test)
test_af2_g4_g7_tournament_sound :: proc(t: ^testing.T) {
	sa: Search_Arena
	search_arena_init(&sa)
	defer search_arena_destroy(&sa)

	r := run_af2_tournament(&sa)
	testing.expect(t, r.unit1_zw_pass, "unit-1 zombie wall vs quarter-step")
	// ZERO verify fails allowed across ALL 16 acceptance arms!
	for ai in 0..<16 {
		testing.expect_value(t, r.arms[ai].verify_fails, 0)
	}
	// Diagnostic defective lane expected to exhibit unsoundness!
	testing.expect(t, r.arms[17].verify_fails > 0, "expected DIAG_defective_masked_shift verify_fails > 0")
	// Hillclimb lane must also be 100% sound!
	for hi in 0..<3 {
		testing.expect_value(t, r.hillclimb[hi].vf, 0)
	}
}

@(test)
test_af2_g8_cold_h_inproc :: proc(t: ^testing.T) {
	sa: Search_Arena
	search_arena_init(&sa)
	defer search_arena_destroy(&sa)

	st := af2_build_export_state()
	dir := "G:\\aeon-forge-a002-target\\unit_cold_h"
	wr := af2_cold_write(dir, &st)
	testing.expect(t, wr.ok, "write ok")
	rd, _ := af2_cold_verify(&sa, dir)
	testing.expect(t, rd.ok, "verify ok")
	testing.expect_value(t, rd.incarnation_written, u32(1))
	testing.expect_value(t, rd.incarnation_reopened, u32(2))
	testing.expect_value(t, rd.reopen_payload_bytes, u64(0))
	testing.expect_value(t, rd.max_live_handles, u32(0))
	testing.expect_value(t, rd.reloaded_val_errors, 0)
	testing.expect(t, rd.unseen_family_solved && rd.unseen_family_errs == 0, "unseen family")
	// Reject stale policy!
	bad_stale, _ := af2_cold_verify(&sa, dir, 0xDEAD_BEEF)
	testing.expect(t, !bad_stale.ok, "stale policy rejected")
}

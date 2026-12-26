package sk_aeon_forge

import "core:testing"

@(test)
test_saf_abi_and_live_run :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Saf_Mother_64), 64)
	testing.expect_value(t, size_of(Saf_Receipt_64), 64)
	testing.expect_value(t, size_of(Saf_State_64), 64)
	out := saf_run_tile()
	testing.expect(t, out.checks_ok, "saf checks_ok must be true")
	testing.expect_value(t, out.mother.ocellus_slots_added, u32(0))
	testing.expect_value(t, out.mother.donor_count, u8(3))
	testing.expect_value(t, out.receipt.af1_perm_total, u32(720))
	testing.expect_value(t, out.receipt.af1_val_errors, u32(0))
	testing.expect_value(t, out.receipt.af2_tt_passed, u32(8))
	testing.expect_value(t, out.receipt.af2_tt_failed, u32(8))
	testing.expect_value(t, out.receipt.af3_win_cost, u32(6))
}

@(test)
test_saf_refusal_and_determinism :: proc(t: ^testing.T) {
	a := saf_run_tile()
	b := saf_run_tile()
	testing.expect(t, a.refusal_probe_ok, "af3 counterexample refusal probe failed")
	testing.expect_value(t, a.receipt.af3_ce_refused, u32(2))
	testing.expect_value(t, a.receipt.checksum_crc32, b.receipt.checksum_crc32)
	testing.expect_value(t, a.snap, b.snap)
}

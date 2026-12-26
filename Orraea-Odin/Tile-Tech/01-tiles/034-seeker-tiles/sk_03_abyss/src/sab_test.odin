package sk_abyss

import "core:testing"

@(test)
test_sab_abi_and_dual_donors :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Sab_Mother_64), 64)
	testing.expect_value(t, align_of(Sab_Mother_64), 64)
	testing.expect_value(t, size_of(Sab_Receipt_64), 64)
	testing.expect_value(t, align_of(Sab_Receipt_64), 64)
	testing.expect_value(t, size_of(Sab_State_64), 64)
	testing.expect_value(t, align_of(Sab_State_64), 64)

	out := sab_run_tile()
	testing.expect(t, out.all_ok, "sk_03_abyss tile failed")
	testing.expect_value(t, out.mother.ocellus_slots_added, u32(0))
	testing.expect_value(t, out.receipt.ab1_holdout_exact, u32(36))
	testing.expect_value(t, out.receipt.ab4_paired_ok_cnt, u32(16))
	testing.expect_value(t, out.receipt.ab2_paley5_hollow, u32(177))
	testing.expect_value(t, out.receipt.ab2_lin6_hollow, u32(612))
	testing.expect_value(t, out.receipt.ab2_interr_rounds, u32(5))
	testing.expect_value(t, out.receipt.ab2_interr_wtouch, u32(12))
	testing.expect_value(t, out.receipt.ab2_sleep_cert_dead, u16(3))
}

@(test)
test_sab_refusals_and_determinism :: proc(t: ^testing.T) {
	o1 := sab_run_tile()
	o2 := sab_run_tile()
	testing.expect(t, o1.refusal_probe_ok, "refusal probe failed")
	testing.expect_value(t, o1.receipt.refusals_verified, u8(6))
	testing.expect(t, o1.ab2_b1_blind_old && o1.ab2_b1_caught_i4, "I4 must catch b1 scramble")
	testing.expect_value(t, o1.receipt.checksum_crc32, o2.receipt.checksum_crc32)
	testing.expect_value(t, o1.snap, o2.snap)
}

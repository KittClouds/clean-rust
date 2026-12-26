package sk_exuvia

import "core:testing"

@(test)
test_sex_abi_and_live_run :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Sex_Mother_64), 64)
	testing.expect_value(t, size_of(Sex_Receipt_64), 64)
	testing.expect_value(t, size_of(Sex_State_64), 64)
	out := sex_run_tile()
	testing.expect(t, out.checks_ok, "sex checks_ok must be true")
	testing.expect_value(t, out.mother.ocellus_slots_added, u32(0))
	testing.expect_value(t, out.receipt.chorus_contam, u32(0))
	testing.expect_value(t, out.receipt.dark_abi_secret_div, u32(0))
	testing.expect_value(t, out.receipt.ebch_rom_bytes, u32(104))
	testing.expect_value(t, out.receipt.ebch_k1_5_cancel, u32(0))
	testing.expect_value(t, out.receipt.ebch_k_le_2_ok, u32(2081))
	testing.expect_value(t, out.receipt.ebch_latches_ok, u32(2016))
	testing.expect_value(t, out.receipt.aporia_ec2_qb_gain, u32(2500))
	testing.expect_value(t, out.receipt.devour_stale_commits, u32(0))
	testing.expect_value(t, out.receipt.pluck_foil_trips, u32(0))
}

@(test)
test_sex_refusal_and_determinism :: proc(t: ^testing.T) {
	a := sex_run_tile()
	b := sex_run_tile()
	testing.expect(t, a.refusal_probe_ok, "exuvia refusal probes failed")
	testing.expect_value(t, a.receipt.refusals_verified, u8(4))
	testing.expect_value(t, a.receipt.checksum_crc32, b.receipt.checksum_crc32)
	testing.expect_value(t, a.snap, b.snap)
}

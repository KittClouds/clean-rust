package eye_folded_motion

import "core:testing"
import abi "../../../orraea-eyes/ocellus_abi"

@(test)
test_efm_layout_and_donor_execution :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Efm_Mother_64), 64)
	testing.expect_value(t, align_of(Efm_Mother_64), 64)
	testing.expect_value(t, size_of(Efm_Receipt_64), 64)
	testing.expect_value(t, align_of(Efm_Receipt_64), 64)
	testing.expect_value(t, size_of(Efm_State_64), 64)
	testing.expect_value(t, align_of(Efm_State_64), 64)
	testing.expect_value(t, size_of(abi.Ocellus_Receipt), 64)

	out := efm_run_tile()
	testing.expect(t, out.all_ok)
	testing.expect_value(t, out.mother.abi_version, EFM_ABI_VERSION)
	testing.expect_value(t, out.mother.ocellus_slots_added, u32(0))
	testing.expect_value(t, out.mother.ocellus_kind, u8(0))
	testing.expect_value(t, out.receipt.ocellus_slots_added, u8(0))
	testing.expect_value(t, out.receipt.normal_rn32_bits, u32(0x40A0_0000))
	testing.expect_value(t, out.receipt.spike_rn32_bits, u32(0x3F80_0000))
	testing.expect_value(t, out.receipt.subnormal_rn32_bits, u32(0x0000_0002))
	testing.expect_value(t, out.receipt.escalated_count, u32(2))
	raw := ([^]u8)(&out.receipt)[:64]
	testing.expect_value(t, efm_crc32_bytes(raw[:60]), out.receipt.checksum_crc32)
}

@(test)
test_efm_fail_closed_refusals_and_determinism :: proc(t: ^testing.T) {
	a := efm_run_tile()
	b := efm_run_tile()
	testing.expect(t, a.affine_drift_refused)
	testing.expect(t, a.gauss_drift_refused)
	testing.expect(t, a.conflict_contested)
	testing.expect_value(t, a.receipt.conflict_belnap, u8(abi.Belnap_Val.Contested))
	testing.expect_value(t, a.receipt.conflict_identity, u8(abi.Identity_Status.Refused_Fail_Closed))
	testing.expect_value(t, a.receipt.refusals_verified, u32(3))
	testing.expect_value(t, a.snap, b.snap)
	testing.expect_value(t, a.receipt.checksum_crc32, b.receipt.checksum_crc32)
}

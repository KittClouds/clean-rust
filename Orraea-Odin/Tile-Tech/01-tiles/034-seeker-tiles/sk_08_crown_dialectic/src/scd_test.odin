package sk_crown_dialectic

import "core:testing"
import cd "../../../crown-dialectic/src"

@(test)
test_scd_layout_and_donor_execution :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Scd_Mother_64), 64)
	testing.expect_value(t, align_of(Scd_Mother_64), 64)
	testing.expect_value(t, size_of(Scd_Receipt_64), 64)
	testing.expect_value(t, align_of(Scd_Receipt_64), 64)
	testing.expect_value(t, size_of(Scd_State_64), 64)
	testing.expect_value(t, align_of(Scd_State_64), 64)
	testing.expect_value(t, size_of(cd.Echo_Manifest_64), 64)

	out := scd_run_tile()
	testing.expect(t, out.all_ok)
	testing.expect_value(t, out.mother.abi_version, SCD_ABI_VERSION)
	testing.expect_value(t, out.mother.ocellus_slots_added, u32(0))
	testing.expect_value(t, out.receipt.ocellus_slots_added, u8(0))
	testing.expect_value(t, out.receipt.oracle_mismatches, u32(0))
	testing.expect_value(t, out.receipt.adv_mismatches, u32(0))
	testing.expect_value(t, out.receipt.narcissus_flips, u32(0))
	testing.expect_value(t, out.receipt.fiber_invariant_01, u32(25740))
	testing.expect_value(t, out.receipt.refined_cost, i32(28887))
	testing.expect_value(t, out.receipt.blind_sc_cost, i32(31477))
	raw := ([^]u8)(&out.receipt)[:64]
	testing.expect_value(t, scd_crc32_bytes(raw[:56]), out.receipt.checksum_crc32)
}

@(test)
test_scd_refusals_and_determinism :: proc(t: ^testing.T) {
	a := scd_run_tile()
	b := scd_run_tile()
	testing.expect(t, a.refusal_probe_ok)
	testing.expect_value(t, a.refusals_verified, u32(5))
	testing.expect_value(t, a.receipt.vconst_blocked, a.court.vconst_injected)
	testing.expect(t, a.court.axis_spoof_blocked)
	testing.expect(t, a.ariadne.overflow_rejected)
	testing.expect_value(t, a.snap, b.snap)
	testing.expect_value(t, a.receipt.checksum_crc32, b.receipt.checksum_crc32)
}

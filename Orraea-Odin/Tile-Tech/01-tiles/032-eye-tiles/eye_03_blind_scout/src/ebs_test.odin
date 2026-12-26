package eye_blind_scout

import "core:testing"
import dk "../../../orraea-eyes/dark_ocellus"
import abi "../../../orraea-eyes/ocellus_abi"

@(test)
test_ebs_layout_and_donor_execution :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Ebs_Mother_64), 64)
	testing.expect_value(t, align_of(Ebs_Mother_64), 64)
	testing.expect_value(t, size_of(Ebs_Receipt_64), 64)
	testing.expect_value(t, align_of(Ebs_Receipt_64), 64)
	testing.expect_value(t, size_of(Ebs_State_64), 64)
	testing.expect_value(t, align_of(Ebs_State_64), 64)
	testing.expect_value(t, size_of(dk.Dark_Evidence_64), 64)
	testing.expect_value(t, size_of(abi.Ocellus_Receipt), 64)

	out := ebs_run_tile()
	testing.expect(t, out.all_ok)
	testing.expect_value(t, out.mother.abi_version, EBS_ABI_VERSION)
	testing.expect_value(t, out.mother.ocellus_slots_added, u32(0))
	testing.expect_value(t, out.mother.ocellus_kind, u8(3))
	testing.expect_value(t, out.receipt.pos_lo_i64, i64(3))
	testing.expect_value(t, out.receipt.pos_hi_i64, i64(4))
	testing.expect_value(t, out.receipt.neg_lo_i64, i64(-4))
	testing.expect_value(t, out.receipt.neg_hi_i64, i64(-3))
	raw := ([^]u8)(&out.receipt)[:64]
	testing.expect_value(t, ebs_crc32_bytes(raw[:60]), out.receipt.checksum_crc32)
}

@(test)
test_ebs_refusals_and_determinism :: proc(t: ^testing.T) {
	a := ebs_run_tile()
	b := ebs_run_tile()
	testing.expect(t, a.refused_kind_ok)
	testing.expect(t, a.bad_den_refused)
	testing.expect(t, a.bad_mag_refused)
	testing.expect(t, a.bad_causal_refused)
	testing.expect_value(t, a.receipt.refusals_verified, u32(4))
	testing.expect_value(t, a.snap, b.snap)
	testing.expect_value(t, a.receipt.checksum_crc32, b.receipt.checksum_crc32)
}

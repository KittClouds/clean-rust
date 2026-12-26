package st_dragonfly_spanner

import "core:testing"

@(test)
test_sds_abi_and_crc :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Sds_Mother_64), 64)
	testing.expect_value(t, align_of(Sds_Mother_64), 64)
	testing.expect_value(t, size_of(Sds_Receipt_64), 64)
	testing.expect_value(t, align_of(Sds_Receipt_64), 64)
	testing.expect_value(t, size_of(Sds_State_64), 64)
	testing.expect_value(t, align_of(Sds_State_64), 64)
	digits := "123456789"
	testing.expect_value(t, sds_crc32_bytes(transmute([]u8)digits), u32(0xCBF4_3926))
}

@(test)
test_sds_oracles_and_known_defects :: proc(t: ^testing.T) {
	out := sds_run_tile()
	testing.expect(t, out.checks_ok, "oracle mismatch, missing refusal or failed control")
	testing.expect_value(t, out.receipt.mismatches, u32(0))
	testing.expect_value(t, out.refusals, SDS_REFUSALS_EXPECTED)
	testing.expect(t, out.receipt.simple_cases >= SDS_CASE_TARGET, "simple below case target")
	testing.expect(t, out.receipt.layer2_cases >= SDS_CASE_TARGET, "layer2 below case target")
	testing.expect(t, out.receipt.wide_cases >= SDS_CASE_TARGET, "wide below case target")
	testing.expect(t, out.receipt.limit_cases >= SDS_CASE_TARGET, "limits below case target")

	// a002 wraps the fixed donor: every defect found by a001 must stay fixed.
	testing.expect_value(t, out.defects.count, u8(0))
	testing.expect(t, out.all_ok, "all_ok must be true on the fixed donor")
	testing.expect_value(t, out.receipt.belnap, SDS_BELNAP_TRUE)
	testing.expect_value(t, out.defects.paths_returned, u32(2024))

	raw := ([^]u8)(&out.receipt)[:64]
	testing.expect_value(t, sds_crc32_bytes(raw[:60]), out.receipt.checksum_crc32)
}

@(test)
test_sds_determinism :: proc(t: ^testing.T) {
	o1 := sds_run_tile()
	o2 := sds_run_tile()
	testing.expect_value(t, o1.receipt.checksum_crc32, o2.receipt.checksum_crc32)
	testing.expect_value(t, o1.receipt.output_digest, o2.receipt.output_digest)
	testing.expect_value(t, o1.snap, o2.snap)
}

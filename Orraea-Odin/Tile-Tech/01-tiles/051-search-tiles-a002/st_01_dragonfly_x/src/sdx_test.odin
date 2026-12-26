package st_dragonfly_x

import "core:testing"

@(test)
test_sdx_abi_and_crc :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Sdx_Mother_64), 64)
	testing.expect_value(t, align_of(Sdx_Mother_64), 64)
	testing.expect_value(t, size_of(Sdx_Receipt_64), 64)
	testing.expect_value(t, align_of(Sdx_Receipt_64), 64)
	testing.expect_value(t, size_of(Sdx_State_64), 64)
	testing.expect_value(t, align_of(Sdx_State_64), 64)
	digits := "123456789"
	testing.expect_value(t, sdx_crc32_bytes(transmute([]u8)digits), u32(0xCBF4_3926))
}

@(test)
test_sdx_oracles_and_known_defects :: proc(t: ^testing.T) {
	out := sdx_run_tile()
	testing.expect(t, out.checks_ok, "oracle mismatch or missing refusal")
	testing.expect_value(t, out.receipt.mismatches, u32(0))
	testing.expect_value(t, out.refusals, SDX_REFUSALS_EXPECTED)
	testing.expect(t, out.receipt.overlap_cases >= SDX_CASE_TARGET, "overlap below case target")
	testing.expect(t, out.receipt.leftmost_cases >= SDX_CASE_TARGET, "leftmost below case target")
	testing.expect(t, out.receipt.mlp_cases >= SDX_CASE_TARGET, "mlp below case target")
	testing.expect(t, out.receipt.dynamic_cases >= SDX_CASE_TARGET, "dynamic below case target")
	testing.expect(t, out.receipt.slp_cases >= SDX_CASE_TARGET, "slp below case target")

	// a002 wraps the fixed donor: every defect found by a001 must stay fixed.
	testing.expect_value(t, out.defects.count, u8(0))
	testing.expect(t, out.all_ok, "all_ok must be true on the fixed donor")
	testing.expect_value(t, out.receipt.belnap, SDX_BELNAP_TRUE)
	testing.expect(t, out.reused_ids > 1000, "too few reused ids")
	testing.expect(t, out.slp_ruled > 100, "too few compressed cases with boundary rules")

	raw := ([^]u8)(&out.receipt)[:64]
	testing.expect_value(t, sdx_crc32_bytes(raw[:60]), out.receipt.checksum_crc32)
}

@(test)
test_sdx_determinism :: proc(t: ^testing.T) {
	o1 := sdx_run_tile()
	o2 := sdx_run_tile()
	testing.expect_value(t, o1.receipt.checksum_crc32, o2.receipt.checksum_crc32)
	testing.expect_value(t, o1.receipt.output_digest, o2.receipt.output_digest)
	testing.expect_value(t, o1.snap, o2.snap)
}

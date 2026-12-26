package st_syve

import "core:testing"

@(test)
test_ssv_abi_and_crc :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Ssv_Mother_64), 64)
	testing.expect_value(t, align_of(Ssv_Mother_64), 64)
	testing.expect_value(t, size_of(Ssv_Receipt_64), 64)
	testing.expect_value(t, align_of(Ssv_Receipt_64), 64)
	testing.expect_value(t, size_of(Ssv_State_64), 64)
	testing.expect_value(t, align_of(Ssv_State_64), 64)
	digits := "123456789"
	testing.expect_value(t, ssv_crc32_bytes(transmute([]u8)digits), u32(0xCBF4_3926))
}

@(test)
test_ssv_oracle_parity_and_codec :: proc(t: ^testing.T) {
	out := ssv_run_tile()
	testing.expect(t, out.all_ok, "oracle mismatch or missing refusal")
	testing.expect_value(t, out.receipt.mismatches, u32(0))
	testing.expect_value(t, out.refusals, SSV_REFUSALS_EXPECTED)
	testing.expect(t, out.receipt.search_cases >= SSV_CASE_TARGET, "search below case target")
	testing.expect(t, out.receipt.codec_cases >= SSV_CASE_TARGET, "codec below case target")
	testing.expect_value(t, out.receipt.scorers_covered, u32(SSV_SCORERS))

	// Coverage: parity means little unless pruning, ties and the router really ran.
	testing.expect(t, out.pruned_runs > 0, "no pruned or windowed traversal ran")
	testing.expect(t, out.bound_skips > 0, "no block or window was ever skipped on a bound")
	testing.expect(t, out.tie_queries > 0, "no tied scores were ranked")
	testing.expect(t, out.router_modes & ~u32(1) != 0, "adaptive router never left exhaustive TAAT")

	raw := ([^]u8)(&out.receipt)[:64]
	testing.expect_value(t, ssv_crc32_bytes(raw[:60]), out.receipt.checksum_crc32)
}

@(test)
test_ssv_determinism :: proc(t: ^testing.T) {
	o1 := ssv_run_tile()
	o2 := ssv_run_tile()
	testing.expect_value(t, o1.receipt.checksum_crc32, o2.receipt.checksum_crc32)
	testing.expect_value(t, o1.receipt.output_digest, o2.receipt.output_digest)
	testing.expect_value(t, o1.snap, o2.snap)
}

package st_kitsune_fst

import "core:testing"

@(test)
test_skf_abi_and_crc :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Skf_Mother_64), 64)
	testing.expect_value(t, align_of(Skf_Mother_64), 64)
	testing.expect_value(t, size_of(Skf_Receipt_64), 64)
	testing.expect_value(t, align_of(Skf_Receipt_64), 64)
	testing.expect_value(t, size_of(Skf_State_64), 64)
	testing.expect_value(t, align_of(Skf_State_64), 64)
	digits := "123456789"
	testing.expect_value(t, skf_crc32_bytes(transmute([]u8)digits), u32(0xCBF4_3926))
}

@(test)
test_skf_oracles_and_known_defects :: proc(t: ^testing.T) {
	out := skf_run_tile()
	testing.expect(t, out.checks_ok, "mismatch or missing refusal")
	testing.expect_value(t, out.receipt.mismatches, u32(0))
	testing.expect_value(t, out.refusals, SKF_REFUSALS_EXPECTED)
	for sec in Skf_Section {
		if sec != .Refusal {
			testing.expect(t, out.tally[sec].cases >= SKF_CASE_TARGET, "section below case target")
		}
	}

	// a002 wraps the fixed donor: every defect found by a001 must stay fixed.
	testing.expect_value(t, out.defects.count, u8(0))
	testing.expect(t, out.all_ok, "all_ok must be true on the fixed donor")
	testing.expect_value(t, out.receipt.belnap, SKF_BELNAP_TRUE)

	// receipt seal
	raw := ([^]u8)(&out.receipt)[:64]
	testing.expect_value(t, skf_crc32_bytes(raw[:60]), out.receipt.checksum_crc32)
}

@(test)
test_skf_determinism_and_atom_limit_control :: proc(t: ^testing.T) {
	o1 := skf_run_tile()
	o2 := skf_run_tile()
	testing.expect_value(t, o1.receipt.checksum_crc32, o2.receipt.checksum_crc32)
	testing.expect_value(t, o1.receipt.output_digest, o2.receipt.output_digest)
	testing.expect_value(t, o1.snap, o2.snap)
	for n in ([]int{1, 64, 65, 300}) { testing.expect(t, skf_atom_limit_probe(n), "a literal of any length must transduce") }
}

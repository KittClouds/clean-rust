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
	// checks_ok: every mismatch is an attributed SKF-D2 one, and all refusals were seen
	testing.expect(t, out.checks_ok, "unexplained mismatch or missing refusal")
	testing.expect_value(t, out.receipt.mismatches, out.receipt.known_defect_mismatches)
	testing.expect(t, out.tally[.Regex].known_defect > 0, "SKF-D2 no longer shows in the regex section")
	testing.expect_value(t, out.receipt.known_defect_mismatches, out.tally[.Regex].known_defect)
	testing.expect_value(t, out.refusals, SKF_REFUSALS_EXPECTED)
	for sec in Skf_Section {
		if sec != .Refusal {
			testing.expect(t, out.tally[sec].cases >= SKF_CASE_TARGET, "section below case target")
		}
	}

	// The donor defects must keep reproducing; if the donor is fixed this test says so.
	testing.expect_value(t, out.defects.count, u8(4))
	testing.expect_value(t, out.defects.atom_preds, u32(65))
	testing.expect_value(t, out.defects.atom_distinct, u32(1))
	testing.expect(t, !out.all_ok, "all_ok must stay false while donor defects reproduce")
	testing.expect_value(t, out.receipt.belnap, SKF_BELNAP_CONTESTED)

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
	testing.expect(t, skf_atom_limit_probe(64), "64-atom literal must still compile and transduce")
}

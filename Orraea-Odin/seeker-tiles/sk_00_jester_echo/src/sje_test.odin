package sk_jester_echo

import "core:testing"

@(test)
test_sje_abi_and_donor_execution :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Sje_Mother_64), 64)
	testing.expect_value(t, align_of(Sje_Mother_64), 64)
	testing.expect_value(t, size_of(Sje_Receipt_64), 64)
	testing.expect_value(t, align_of(Sje_Receipt_64), 64)
	testing.expect_value(t, size_of(Sje_State_64), 64)
	testing.expect_value(t, align_of(Sje_State_64), 64)

	out := sje_run_tile()
	testing.expect(t, out.all_ok, "sk_00_jester_echo tile failed")
	testing.expect_value(t, out.mother.ocellus_slots_added, u32(0))
	testing.expect_value(t, out.receipt.perms_checked, u32(5040))
	testing.expect_value(t, out.receipt.slot6_survived, u32(5040))
	testing.expect_value(t, out.receipt.c4_baseline_checked, u32(35960))
	testing.expect_value(t, out.receipt.block4_intra_checked, u32(280))
	testing.expect_value(t, out.receipt.fiber_pairs_total, u32(65536))
	testing.expect_value(t, out.receipt.fiber_invariant_01, u32(25740))
}

@(test)
test_sje_refusals_and_determinism :: proc(t: ^testing.T) {
	o1 := sje_run_tile()
	o2 := sje_run_tile()
	testing.expect(t, o1.refusal_probe_ok, "refusal probes failed")
	testing.expect_value(t, o1.receipt.refusals_verified, u8(7))
	testing.expect_value(t, o1.receipt.checksum_crc32, o2.receipt.checksum_crc32)
	testing.expect_value(t, o1.snap, o2.snap)
}

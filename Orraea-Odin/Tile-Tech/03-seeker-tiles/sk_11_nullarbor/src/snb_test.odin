package sk_nullarbor

import "core:testing"

@(test)
test_snb_layout_and_donor_execution :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Snb_Mother_64), 64)
	testing.expect_value(t, align_of(Snb_Mother_64), 64)
	testing.expect_value(t, size_of(Snb_Receipt_64), 64)
	testing.expect_value(t, align_of(Snb_Receipt_64), 64)
	testing.expect_value(t, size_of(Snb_State_64), 64)
	testing.expect_value(t, align_of(Snb_State_64), 64)

	out := snb_run_tile()
	testing.expect(t, out.all_ok)
	testing.expect_value(t, out.mother.abi_version, SNB_ABI_VERSION)
	testing.expect_value(t, out.mother.ocellus_slots_added, u32(0))
	testing.expect_value(t, out.receipt.ocellus_slots_added, u8(0))
	testing.expect_value(t, out.receipt.c2_splits, u32(1))
	testing.expect_value(t, out.receipt.c2_trips, u32(0))
	testing.expect_value(t, out.receipt.ac_volterra_d_act, u32(3))
	testing.expect_value(t, out.receipt.ac_touch_splits, u32(4))
	testing.expect_value(t, out.receipt.cane_perm_mism, u32(0))
	testing.expect_value(t, out.receipt.ocelli_valid, u32(7))
	testing.expect_value(t, out.receipt.ocelli_mirage, u32(7))
	raw := ([^]u8)(&out.receipt)[:64]
	testing.expect_value(t, snb_crc32_bytes(raw[:60]), out.receipt.checksum_crc32)
}

@(test)
test_snb_refusals_and_determinism :: proc(t: ^testing.T) {
	a := snb_run_tile()
	b := snb_run_tile()
	testing.expect(t, a.refusal_probe_ok)
	testing.expect_value(t, a.refusals_verified, u32(6))
	testing.expect(t, a.perm_invariance)
	testing.expect(t, a.molting_ok)
	testing.expect_value(t, a.oc.mirage_refused_count, u32(7))
	testing.expect_value(t, a.oc.baffle_dropped_count, u32(1))
	testing.expect_value(t, a.snap, b.snap)
	testing.expect_value(t, a.receipt.checksum_crc32, b.receipt.checksum_crc32)
}

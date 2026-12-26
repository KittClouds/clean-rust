package eye_fiber_time

import "core:testing"
import abi "../../../orraea-eyes/ocellus_abi"

@(test)
test_eft_layout_and_donor_execution :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Eft_Mother_64), 64)
	testing.expect_value(t, align_of(Eft_Mother_64), 64)
	testing.expect_value(t, size_of(Eft_Receipt_64), 64)
	testing.expect_value(t, align_of(Eft_Receipt_64), 64)
	testing.expect_value(t, size_of(Eft_State_64), 64)
	testing.expect_value(t, align_of(Eft_State_64), 64)
	testing.expect_value(t, size_of(abi.Ocellus_Receipt), 64)

	out := eft_run_tile()
	testing.expect(t, out.all_ok)
	testing.expect_value(t, out.mother.abi_version, EFT_ABI_VERSION)
	testing.expect_value(t, out.mother.ocellus_slots_added, u32(0))
	testing.expect_value(t, out.mother.ocellus_kind, u8(5))
	testing.expect(t, out.r_rest_lo >= 3.0 * out.r_classic_lo)
	testing.expect_value(t, out.receipt.cow_nodes_after_1, u32(520))
	testing.expect_value(t, out.receipt.fate_break_tick, u32(8))
	testing.expect_value(t, out.receipt.q40_fast_mm, u32(0))
	raw := ([^]u8)(&out.receipt)[:64]
	testing.expect_value(t, eft_crc32_bytes(raw[:60]), out.receipt.checksum_crc32)
}

@(test)
test_eft_refusals_and_determinism :: proc(t: ^testing.T) {
	a := eft_run_tile()
	b := eft_run_tile()
	testing.expect_value(t, a.receipt.aegis_razor_ref, u8(1))
	testing.expect(t, a.inf_refused)
	testing.expect(t, a.nan_refused)
	testing.expect(t, a.causal_refused)
	testing.expect_value(t, a.snap, b.snap)
	testing.expect_value(t, a.receipt.checksum_crc32, b.receipt.checksum_crc32)
}

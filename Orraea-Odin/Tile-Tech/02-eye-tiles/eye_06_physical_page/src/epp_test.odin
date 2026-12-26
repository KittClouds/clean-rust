package eye_physical_page

import "core:testing"
import abi "../../../orraea-eyes/ocellus_abi"

@(test)
test_epp_layout_and_donor_execution :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Epp_Mother_64), 64)
	testing.expect_value(t, align_of(Epp_Mother_64), 64)
	testing.expect_value(t, size_of(Epp_Receipt_64), 64)
	testing.expect_value(t, align_of(Epp_Receipt_64), 64)
	testing.expect_value(t, size_of(Epp_State_64), 64)
	testing.expect_value(t, align_of(Epp_State_64), 64)
	testing.expect_value(t, size_of(abi.Ocellus_Receipt), 64)

	out := epp_run_tile()
	testing.expect(t, out.all_ok)
	testing.expect_value(t, out.mother.abi_version, EPP_ABI_VERSION)
	testing.expect_value(t, out.mother.ocellus_slots_added, u32(0))
	testing.expect_value(t, out.mother.ocellus_kind, u8(6))
	testing.expect_value(t, out.receipt.blake3_ok, u8(1))
	testing.expect_value(t, out.receipt.galois_mismatches, u32(0))
	testing.expect_value(t, out.receipt.tile_sum_4x4, u32(8))
	testing.expect_value(t, out.receipt.parity_opt_even, u32(14))
	testing.expect_value(t, out.receipt.probe_cost_billed, u32(4104))
	raw := ([^]u8)(&out.receipt)[:64]
	testing.expect_value(t, epp_crc32_bytes(raw[:60]), out.receipt.checksum_crc32)
}

@(test)
test_epp_refusals_and_determinism :: proc(t: ^testing.T) {
	a := epp_run_tile()
	b := epp_run_tile()
	testing.expect(t, a.merkle_ok)
	testing.expect(t, a.coalesce_ok)
	testing.expect(t, a.inf_refused)
	testing.expect(t, a.causal_refused)
	testing.expect_value(t, a.receipt.ewma_flicker_sw, u32(0))
	testing.expect_value(t, a.receipt.aba_reactivated, u8(1))
	testing.expect_value(t, a.snap, b.snap)
	testing.expect_value(t, a.receipt.checksum_crc32, b.receipt.checksum_crc32)
}

package sk_warper_lab

import "core:testing"
import wl "../../../warper-lab/src"

@(test)
test_swl_layout_and_donor_execution :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Swl_Mother_64), 64)
	testing.expect_value(t, align_of(Swl_Mother_64), 64)
	testing.expect_value(t, size_of(Swl_Receipt_64), 64)
	testing.expect_value(t, align_of(Swl_Receipt_64), 64)
	testing.expect_value(t, size_of(Swl_State_64), 64)
	testing.expect_value(t, align_of(Swl_State_64), 64)
	testing.expect_value(t, size_of(wl.Transport_Table_64), 64)
	testing.expect_value(t, size_of(wl.Warper_Capsule_128), 128)

	out := swl_run_tile()
	testing.expect(t, out.all_ok)
	testing.expect_value(t, out.mother.abi_version, SWL_ABI_VERSION)
	testing.expect_value(t, out.mother.ocellus_slots_added, u32(0))
	testing.expect_value(t, out.receipt.ocellus_slots_added, u8(0))
	testing.expect_value(t, out.guard_cnt, u32(275))
	testing.expect_value(t, out.r2_cnt, u32(41))
	testing.expect_value(t, out.receipt.tv32k_errs, u32(0))
	testing.expect_value(t, out.receipt.deep_and_solved, u32(120))
	testing.expect_value(t, out.receipt.deep_xnor_solved, u32(120))
	testing.expect_value(t, out.receipt.deep_or_dual_solved, u32(120))
	testing.expect_value(t, out.receipt.deep_comp_solved, u32(120))
	testing.expect_value(t, out.receipt.deep_lit_solved, u32(0))
	raw := ([^]u8)(&out.receipt)[:64]
	testing.expect_value(t, swl_crc32_bytes(raw[:56]), out.receipt.checksum_crc32)
}

@(test)
test_swl_refusals_and_determinism :: proc(t: ^testing.T) {
	a := swl_run_tile()
	b := swl_run_tile()
	testing.expect(t, a.refusal_probe_ok)
	testing.expect_value(t, a.refusals_verified, u32(4))
	testing.expect_value(t, a.receipt.pi_and_fail_cnt, u32(120))
	testing.expect_value(t, a.receipt.raw_xor_fail_cnt, u32(120))
	testing.expect_value(t, a.receipt.not_pi_and_comb, u32(wl.Comb_ID.G_Xor_U))
	testing.expect_value(t, a.receipt.xor_pi_or_comb, u32(wl.Comb_ID.Xor_Join_G))
	testing.expect_value(t, a.snap, b.snap)
	testing.expect_value(t, a.receipt.checksum_crc32, b.receipt.checksum_crc32)
}

package sk_broodmother

import "core:testing"

@(test)
test_sbm_abi_and_donor_execution :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Sbm_Mother_64), 64)
	testing.expect_value(t, align_of(Sbm_Mother_64), 64)
	testing.expect_value(t, size_of(Sbm_Receipt_64), 64)
	testing.expect_value(t, align_of(Sbm_Receipt_64), 64)
	testing.expect_value(t, size_of(Sbm_State_64), 64)
	testing.expect_value(t, align_of(Sbm_State_64), 64)

	out := sbm_run_tile()
	testing.expect(t, out.all_ok, "sk_02_broodmother tile failed")
	testing.expect_value(t, out.mother.ocellus_slots_added, u32(0))
	testing.expect_value(t, out.receipt.bm1_safety_viols, u32(0))
	testing.expect_value(t, out.receipt.bm2_loom_calls, u32(223))
	testing.expect_value(t, out.receipt.bm2_robust_cap8, i32(1828))
	testing.expect_value(t, out.receipt.bm3_world_a_opt, i32(1795))
	testing.expect_value(t, out.receipt.bm3_world_b_opt, i32(1995))
	testing.expect_value(t, out.receipt.bm3_world_c_opt, i32(1905))
	testing.expect_value(t, out.receipt.bm4_caught_partner, u32(7))
}

@(test)
test_sbm_refusals_and_determinism :: proc(t: ^testing.T) {
	o1 := sbm_run_tile()
	o2 := sbm_run_tile()
	testing.expect(t, o1.mother_immutable_ok, "mother hash changed")
	testing.expect(t, o1.refusal_probe_ok, "refusal probe failed")
	testing.expect_value(t, o1.receipt.refusals_verified, u8(4))
	testing.expect_value(t, o1.receipt.checksum_crc32, o2.receipt.checksum_crc32)
	testing.expect_value(t, o1.snap, o2.snap)
}

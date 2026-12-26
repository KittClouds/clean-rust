package eye_horizon_scale

import "core:testing"
import abi "../../../orraea-eyes/ocellus_abi"

@(test)
test_ehs_layout_and_donor_execution :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Ehs_Mother_64), 64)
	testing.expect_value(t, align_of(Ehs_Mother_64), 64)
	testing.expect_value(t, size_of(Ehs_Receipt_64), 64)
	testing.expect_value(t, align_of(Ehs_Receipt_64), 64)
	testing.expect_value(t, size_of(Ehs_State_64), 64)
	testing.expect_value(t, align_of(Ehs_State_64), 64)
	testing.expect_value(t, size_of(abi.Ocellus_Receipt), 64)

	out := ehs_run_tile()
	testing.expect(t, out.all_ok)
	testing.expect_value(t, out.mother.abi_version, EHS_ABI_VERSION)
	testing.expect_value(t, out.mother.ocellus_slots_added, u32(0))
	testing.expect_value(t, out.mother.ocellus_kind, u8(1))
	testing.expect_value(t, out.receipt.pow2_exact_pass, u32(63))
	testing.expect_value(t, out.receipt.pow2_plus1_starved, u32(63))
	testing.expect(t, out.beta_q01_hi < out.cantelli_q01_hi)
	testing.expect(t, out.beta_q01_lo > 0.041 && out.beta_q01_hi < 0.042)
	raw := ([^]u8)(&out.receipt)[:64]
	testing.expect_value(t, ehs_crc32_bytes(raw[:60]), out.receipt.checksum_crc32)
}

@(test)
test_ehs_refusals_and_determinism :: proc(t: ^testing.T) {
	a := ehs_run_tile()
	b := ehs_run_tile()
	testing.expect(t, a.contradiction_ok)
	testing.expect_value(t, a.receipt.contradiction_belnap, u8(abi.Belnap_Val.Contested))
	testing.expect(t, a.inf_refused)
	testing.expect(t, a.future_causal_refused)
	testing.expect_value(t, a.receipt.ood_collision_ref, u8(1))
	testing.expect_value(t, a.receipt.ood_calib_accepted, u8(1))
	testing.expect_value(t, a.snap, b.snap)
	testing.expect_value(t, a.receipt.checksum_crc32, b.receipt.checksum_crc32)
}

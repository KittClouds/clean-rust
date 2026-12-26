package eye_dialectic

import "core:testing"
import abi "../../../orraea-eyes/ocellus_abi"

@(test)
test_edl_layout_and_donor_execution :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Edl_Mother_64), 64)
	testing.expect_value(t, align_of(Edl_Mother_64), 64)
	testing.expect_value(t, size_of(Edl_Receipt_64), 64)
	testing.expect_value(t, align_of(Edl_Receipt_64), 64)
	testing.expect_value(t, size_of(Edl_State_64), 64)
	testing.expect_value(t, align_of(Edl_State_64), 64)
	testing.expect_value(t, size_of(abi.Ocellus_Receipt), 64)

	out := edl_run_tile()
	testing.expect(t, out.all_ok)
	testing.expect_value(t, out.mother.abi_version, EDL_ABI_VERSION)
	testing.expect_value(t, out.mother.ocellus_slots_added, u32(0))
	testing.expect_value(t, out.mother.ocellus_kind, u8(4))
	testing.expect_value(t, out.receipt.echo_verdict, u8(abi.Belnap_Val.Contested))
	testing.expect_value(t, out.receipt.ariadne_xor_d2_net, i64(2400))
	testing.expect_value(t, out.receipt.dcond_caught_4lit, u32(16))
	testing.expect_value(t, out.receipt.clone_dropped, u8(1))
	raw := ([^]u8)(&out.receipt)[:64]
	testing.expect_value(t, edl_crc32_bytes(raw[:60]), out.receipt.checksum_crc32)
}

@(test)
test_edl_refusals_and_determinism :: proc(t: ^testing.T) {
	a := edl_run_tile()
	b := edl_run_tile()
	testing.expect(t, a.holonomy_5_ok)
	testing.expect_value(t, a.receipt.restrictor_vetoes, u32(7))
	testing.expect(t, a.mandatory_vetoed)
	testing.expect(t, a.inf_refused)
	testing.expect(t, a.causal_refused)
	testing.expect_value(t, a.snap, b.snap)
	testing.expect_value(t, a.receipt.checksum_crc32, b.receipt.checksum_crc32)
}

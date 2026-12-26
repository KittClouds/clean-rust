package eye_wavefront_art

import "core:testing"
import abi "../../../orraea-eyes/ocellus_abi"

@(test)
test_ewa_layout_and_donor_execution :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Ewa_Mother_64), 64)
	testing.expect_value(t, align_of(Ewa_Mother_64), 64)
	testing.expect_value(t, size_of(Ewa_Receipt_64), 64)
	testing.expect_value(t, align_of(Ewa_Receipt_64), 64)
	testing.expect_value(t, size_of(Ewa_State_64), 64)
	testing.expect_value(t, align_of(Ewa_State_64), 64)
	testing.expect_value(t, size_of(abi.Ocellus_Receipt), 64)

	out := ewa_run_tile()
	testing.expect(t, out.donor_abi_ok, "donor_abi_ok")
	testing.expect(t, out.osa_ok, "osa_ok")
	testing.expect(t, out.art_query_ok, "art_query_ok")
	testing.expect(t, out.diff_skipped_ok, "diff_skipped_ok")
	testing.expect(t, out.twocell_ok, "twocell_ok")
	testing.expect(t, out.contested_ok, "contested_ok")
	testing.expect(t, out.refused_ok, "refused_ok")
	testing.expect(t, out.inf_refused, "inf_refused")
	testing.expect(t, out.nb2_perm_ok, "nb2_perm_ok")
	testing.expect(t, out.all_ok)
	testing.expect_value(t, out.mother.abi_version, EWA_ABI_VERSION)
	testing.expect_value(t, out.mother.ocellus_slots_added, u32(0))
	testing.expect_value(t, out.mother.ocellus_kind, u8(2))
	testing.expect_value(t, out.receipt.osa_ca_abc, u32(3))
	testing.expect_value(t, out.receipt.osa_ca_ac, u32(1))
	testing.expect(t, out.receipt.matches_emitted >= 3)
	raw := ([^]u8)(&out.receipt)[:64]
	testing.expect_value(t, ewa_crc32_bytes(raw[:60]), out.receipt.checksum_crc32)
}

@(test)
test_ewa_acl_refusals_and_determinism :: proc(t: ^testing.T) {
	a := ewa_run_tile()
	b := ewa_run_tile()
	testing.expect(t, a.twocell_ok)
	testing.expect_value(t, a.receipt.acl_blocked_nodes, u32(1))
	testing.expect_value(t, a.receipt.contested_belnap, u8(abi.Belnap_Val.Contested))
	testing.expect_value(t, a.receipt.refused_identity, u8(abi.Identity_Status.Refused_Fail_Closed))
	testing.expect(t, a.inf_refused)
	testing.expect_value(t, a.snap, b.snap)
	testing.expect_value(t, a.receipt.checksum_crc32, b.receipt.checksum_crc32)
}

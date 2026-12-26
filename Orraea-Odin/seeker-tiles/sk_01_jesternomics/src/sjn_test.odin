package sk_jesternomics

import "core:testing"

@(test)
test_sjn_abi_and_dual_donors :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Sjn_Mother_64), 64)
	testing.expect_value(t, align_of(Sjn_Mother_64), 64)
	testing.expect_value(t, size_of(Sjn_Receipt_64), 64)
	testing.expect_value(t, align_of(Sjn_Receipt_64), 64)
	testing.expect_value(t, size_of(Sjn_State_64), 64)
	testing.expect_value(t, align_of(Sjn_State_64), 64)

	out := sjn_run_tile()
	testing.expect(t, out.all_ok, "sk_01_jesternomics tile failed")
	testing.expect_value(t, out.mother.ocellus_slots_added, u32(0))
	testing.expect_value(t, out.receipt.j02b_unified_tot, u32(150))
	testing.expect_value(t, out.receipt.j03_perm_mismatch, u32(0))
	testing.expect_value(t, out.receipt.j03_recon_err, u32(0))
	testing.expect_value(t, out.receipt.jn2_deep_solved, u32(120))
	testing.expect_value(t, out.receipt.jn2_combined_270, u32(270))
	testing.expect_value(t, out.receipt.jn2_j06_errors, u32(0))
}

@(test)
test_sjn_refusals_and_determinism :: proc(t: ^testing.T) {
	o1 := sjn_run_tile()
	o2 := sjn_run_tile()
	testing.expect(t, o1.jn2_hom_and_admitted, "HOM-AND must be admitted")
	testing.expect(t, o1.jn2_hom_or_refused, "HOM-OR must be refused")
	testing.expect(t, o1.refusal_probe_ok, "refusal probe failed")
	testing.expect_value(t, o1.receipt.checksum_crc32, o2.receipt.checksum_crc32)
	testing.expect_value(t, o1.snap, o2.snap)
}

package sk_arachne

import "core:testing"

@(test)
test_sar_abi_and_live_run :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Sar_Mother_64), 64)
	testing.expect_value(t, size_of(Sar_Receipt_64), 64)
	testing.expect_value(t, size_of(Sar_State_64), 64)
	out := sar_run_tile()
	testing.expect(t, out.checks_ok, "sar checks_ok must be true")
	testing.expect_value(t, out.mother.ocellus_slots_added, u32(0))
	testing.expect_value(t, out.receipt.wf_kind_violations, u32(0))
	testing.expect_value(t, out.receipt.wf_c_phys_mutations, u32(0))
	testing.expect_value(t, out.receipt.wf_p4_false_excl, u32(0))
	testing.expect_value(t, out.receipt.mv_grid128_mm, u32(0))
	testing.expect_value(t, out.receipt.sr_obligation_pins, u32(2))
}

@(test)
test_sar_refusal_and_determinism :: proc(t: ^testing.T) {
	a := sar_run_tile()
	b := sar_run_tile()
	testing.expect(t, a.refusal_probe_ok, "phys_silk/pin refusal probes failed")
	testing.expect_value(t, a.receipt.sr_refusals_ok, u32(4))
	testing.expect_value(t, a.receipt.checksum_crc32, b.receipt.checksum_crc32)
	testing.expect_value(t, a.snap, b.snap)
}

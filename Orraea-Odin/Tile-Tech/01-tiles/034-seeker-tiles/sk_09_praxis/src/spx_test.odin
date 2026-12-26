package sk_praxis

import "core:testing"
import px "../../../praxis/src"

@(test)
test_spx_layout_and_donor_execution :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Spx_Mother_64), 64)
	testing.expect_value(t, align_of(Spx_Mother_64), 64)
	testing.expect_value(t, size_of(Spx_Receipt_64), 64)
	testing.expect_value(t, align_of(Spx_Receipt_64), 64)
	testing.expect_value(t, size_of(Spx_State_64), 64)
	testing.expect_value(t, align_of(Spx_State_64), 64)
	testing.expect_value(t, size_of(px.Belnap_Guard_256), 64)
	testing.expect_value(t, size_of(px.S15_Playbook_128), 128)

	out := spx_run_tile()
	testing.expect(t, out.all_ok)
	testing.expect_value(t, out.mother.abi_version, SPX_ABI_VERSION)
	testing.expect_value(t, out.mother.ocellus_slots_added, u32(0))
	testing.expect_value(t, out.receipt.ocellus_slots_added, u8(0))
	testing.expect_value(t, out.receipt.canon_mismatches, u32(0))
	testing.expect_value(t, out.receipt.parity_errors, u32(0))
	testing.expect_value(t, out.receipt.fuzz_violations, u32(0))
	testing.expect_value(t, out.receipt.dual_survivor_credit, i32(90))
	testing.expect_value(t, out.receipt.tombstone_cd1, u32(26))
	testing.expect_value(t, out.receipt.tombstone_cd2, u32(58))
	raw := ([^]u8)(&out.receipt)[:64]
	testing.expect_value(t, spx_crc32_bytes(raw[:60]), out.receipt.checksum_crc32)
}

@(test)
test_spx_refusals_and_determinism :: proc(t: ^testing.T) {
	a := spx_run_tile()
	b := spx_run_tile()
	testing.expect(t, a.refusal_probe_ok)
	testing.expect_value(t, a.refusals_verified, u32(6))
	testing.expect_value(t, a.receipt.constitutional_blocks, u32(4))
	testing.expect_value(t, a.receipt.stale_resurrections, u32(0))
	testing.expect(t, a.decide.d0_skew_cliff_blocked)
	testing.expect(t, a.decide.df01_final_match_trace_diff)
	testing.expect_value(t, a.snap, b.snap)
	testing.expect_value(t, a.receipt.checksum_crc32, b.receipt.checksum_crc32)
}

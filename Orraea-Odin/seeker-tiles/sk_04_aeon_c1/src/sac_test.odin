package sk_aeon_c1

import "core:testing"

@(test)
test_sac_abi_and_live_run :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Sac_Mother_64), 64)
	testing.expect_value(t, size_of(Sac_Receipt_64), 64)
	testing.expect_value(t, size_of(Sac_State_64), 64)
	out := sac_run_tile()
	testing.expect(t, out.checks_ok, "sac checks_ok must be true")
	testing.expect_value(t, out.mother.ocellus_slots_added, u32(0))
	testing.expect_value(t, out.mother.abi_version, SAC_ABI_VERSION)
	testing.expect_value(t, out.receipt.clocks_total_configs, u32(6530))
	testing.expect_value(t, out.receipt.clocks_ilv_errors, u32(0))
	testing.expect_value(t, out.receipt.sentinel_tg_deaths, u32(0))
	testing.expect_value(t, out.receipt.stillness_idtc_deaths, u32(0))
	testing.expect_value(t, out.receipt.mem_exp4_consq_deaths, u32(0))
	testing.expect(t, out.receipt.mem_exp4_recon_deaths > 1500, "expected recon deaths")
}

@(test)
test_sac_refusal_and_determinism :: proc(t: ^testing.T) {
	a := sac_run_tile()
	b := sac_run_tile()
	testing.expect(t, a.refusal_probe_ok, "Law II uncontained refusal probe failed")
	testing.expect_value(t, a.receipt.checksum_crc32, b.receipt.checksum_crc32)
	testing.expect_value(t, a.snap, b.snap)
	testing.expect_value(t, a.state.last_digest_lo, b.state.last_digest_lo)
	testing.expect_value(t, a.state.last_digest_hi, b.state.last_digest_hi)
}

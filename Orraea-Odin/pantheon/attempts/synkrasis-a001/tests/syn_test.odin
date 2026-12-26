package syn_tests

import "core:testing"
import syn "../src"

@(test)
test_live_walshveil_cancel_and_involution :: proc(t: ^testing.T) {
	p0, p1, px, x4, ok := syn.syn_verify_live_walshveil_cancel(7)
	testing.expect(t, ok, "Live walshveil FWHT involution must hold")
	testing.expect_value(t, p0, i64(0))
	testing.expect_value(t, p1, i64(0))
	testing.expect_value(t, px, i64(7))
	testing.expect_value(t, x4, i64(0))
}

@(test)
test_species_d_dominates_full5_cost :: proc(t: ^testing.T) {
	rows: [5]syn.Syn_Bench_Row
	_, _ = syn.syn_run_native_bench(&rows)
	testing.expect_value(t, rows[3].valid_pct, 100) // Species D
	testing.expect_value(t, rows[3].false_cert, 0)
	testing.expect(t, rows[3].op_calls < rows[4].op_calls, "Species D conditional dispatch must beat Always-On Full-5")
}

@(test)
test_coldh_cert_epoch_fence :: proc(t: ^testing.T) {
	c := syn.Syn_Cert{graph_hash = 0x1111, color_hash = 0x2222, basis_mask = 0xF, epoch = 9, witness_hash = 0xABCD}
	ch := syn.syn_run_coldh_roundtrip(&c)
	testing.expect(t, ch.verified, "Cold-H cert seal/restore/epoch fence must pass")
}

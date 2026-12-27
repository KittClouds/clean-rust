package gmn_aerosmith_a001

import "core:testing"

@(test)
test_gmn_aerosmith_full_suite :: proc(t: ^testing.T) {
	rep := run_gmn_aerosmith_a001()
	testing.expect(t, rep.arena1.ok, "Arena 1 GMN signaling & scaling comparison must pass")
	testing.expect(t, rep.arena2.ok, "Arena 2 structural placement matrix must pass")
	testing.expect(t, rep.arena3.ok, "Arena 3 64-config wild Aerosmith sweep must pass")
	testing.expect(t, rep.all_ok, "All 3 GMN-AEROSMITH arenas must pass")
	testing.expect_value(t, rep.arena1.max_ledger_err, i64(0))
	testing.expect_value(t, rep.arena3.max_ledger_err, i64(0))
}

@(test)
test_gmn_aerosmith_determinism_and_physics :: proc(t: ^testing.T) {
	r1 := run_gmn_aerosmith_a001()
	r2 := run_gmn_aerosmith_a001()
	testing.expect_value(t, r1.origin_root, r2.origin_root)
	testing.expect_value(t, r1.total_ops, r2.total_ops)
	// Verify real Tubulina RULE_BEST bit-flip repair and Holonomia Q_8 order preservation
	ops: u64 = 0
	testing.expect(t, ga_tb_rule_best_repair_check(0x1234_5678_9ABC_DEF0, &ops), "Tubulina RULE_BEST rewind repair must succeed")
	testing.expect(t, ga_holonomia_q8_order_ok(0xDEAD_BEEF_CAFE_BABE, &ops), "Holonomia Q_8 must distinguish AB vs BA under scramble")
}

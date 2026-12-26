package pantheon_morphogeometria_a003_test

import "core:testing"
import mg3 "../src"

@(test)
test_a003_all_repairs_preflight :: proc(t: ^testing.T) {
	// 1. PW exact err-vs-TT audit + recursive feature reuse!
	r1 := mg3.mg3_run_r01_pw_reuse({0, 9, 17, 25}, 0x3001, 16)
	testing.expect(t, r1.err_matches_tt, "PW reported err MUST equal exact truth-table mismatch")
	testing.expect(t, r1.compile_exact && r1.compiled_acc_pm == 1000 && r1.reuse_acc_pm == 1000, "PW exact + recursive stage-2 reuse must hit 100%")

	// 2. CS direct lag-search control + changing delay (3 -> 6)!
	r2 := mg3.mg3_run_r02_cs_changing_lag(3, 6, 0x3002, 0)
	testing.expect(t, r2.changed_lag_ok && r2.direct_lag1 == 3, "CS must match direct lag control and adapt from lag 3 -> 6")

	// 3. JESTER 7-query parity control + blind 4-XOR + mixed nonlinear!
	r3 := mg3.mg3_run_r03_jester_suite(0x2B, 0x1D)
	testing.expect(t, r3.parity7_exact && r3.parity7_queries == 7, "7-query parity recovery must be exact")
	testing.expect(t, r3.blind4_exact, "blind 4-XOR must recover exact support")
	testing.expect(t, r3.mixed_detected, "mixed-degree nonlinear derivative must detect")

	// 4. All 3 real CAP branches on actual GW C2 slice!
	fano := mg3.MG3_FANO_7
	lat, _, _, c2 := mg3.mg3_train_lattice(fano[:], 2, 1, {0, 9, 17, 25}, 0x3004)
	r4 := mg3.mg3_run_r04_all_three_caps(&c2)
	testing.expect(t, r4.cap2_ok && r4.poly_ok && r4.exn_ok, "all 3 CAP branches must maintain 0 conservation drift")

	// 5. HOLO BOTH restored wires + matched exact archive control!
	r5 := mg3.mg3_run_r05_holo_both_wires({0, 9, 17, 25}, 0x3005, 0)
	testing.expect(t, r5.both_wires_exact && !r5.exact_state_restore, "HOLO must restore both wires & mark exact_state_restore=false")
	testing.expect_value(t, r5.holo_regen_pm, r5.exact_archive_pm)

	// 6. Real AXON payload queue, DENDRITE pruning, TUBULINA REAL motor arrival!
	a_ok  := mg3.mg3_run_infra_real(true, false, false, {0, 9, 17, 25}, 0x3006, false, false)
	a_blk := mg3.mg3_run_infra_real(true, false, false, {0, 9, 17, 25}, 0x3006, true,  false)
	testing.expect_value(t, a_ok.payloads_recv, u64(1024))
	testing.expect_value(t, a_blk.payloads_dropped, u64(1024))
	testing.expect(t, a_ok.real_acc_pm > a_blk.real_acc_pm, "AXON CRC drop MUST kill receiver accuracy")

	t_ok  := mg3.mg3_run_infra_real(false, false, true, {0, 9, 17, 25}, 0x3007, false, false)
	t_blk := mg3.mg3_run_infra_real(false, false, true, {0, 9, 17, 25}, 0x3007, false, true)
	testing.expect(t, t_ok.motors_delivered > 0 && t_ok.ledger_balanced, "TUBULINA motors must actually deliver cargo")
	testing.expect_value(t, t_blk.motors_delivered, u64(0))
	testing.expect(t, t_blk.updates_blocked == 1024 && t_blk.ledger_balanced, "tau blockage MUST halt motor arrival & block updates")

	// 7. Cold-H full mutable-state continuation
	snap := mg3.Mg3_Snapshot{
		tick = 8192, lat = lat, bits_t = {0, 9, 17, 25}, seed = 0x3004,
		ledger = mg3.Mg3_Ledger{initial = 100, available = 60, consumed = 40},
	}
	ch := mg3.mg3_run_coldh_check(&snap)
	testing.expect(t, ch.verified, "Cold-H full mutable-state check must pass")
}

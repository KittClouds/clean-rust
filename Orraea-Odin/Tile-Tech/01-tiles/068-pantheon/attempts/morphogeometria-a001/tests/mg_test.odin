package pantheon_morphogeometria_a001_test

import "core:testing"
import mg "../src"

@(test)
test_geometries_and_10_symmetry_classes :: proc(t: ^testing.T) {
	fano := mg.MG_FANO_7
	fc, ft, _, _, _ := mg.mg_count_pair_coverage(7, fano[:])
	testing.expect_value(t, fc, u32(1540))
	testing.expect_value(t, ft, u32(1540))

	st11 := mg.MG_STEINER_11
	sc, st, _, _, _ := mg.mg_count_pair_coverage(8, st11[:])
	testing.expect_value(t, sc, u32(2016))
	testing.expect_value(t, st, u32(2016))

	p3, l3, ppl3, c3, t3, ok3 := mg.mg_verify_pg23()
	testing.expect(t, ok3, "PG(2,3) incidence must be exact")
	testing.expect_value(t, p3, 13); testing.expect_value(t, l3, 13)
	testing.expect_value(t, ppl3, 4); testing.expect_value(t, c3, 78); testing.expect_value(t, t3, 78)

	p4, l4, ppl4, c4, t4, ok4 := mg.mg_verify_pg24()
	testing.expect(t, ok4, "PG(2,4) incidence must be exact")
	testing.expect_value(t, p4, 21); testing.expect_value(t, l4, 21)
	testing.expect_value(t, ppl4, 5); testing.expect_value(t, c4, 210); testing.expect_value(t, t4, 210)

	cls, n_cls, tot, autos := mg.mg_fano_10_classes()
	testing.expect_value(t, n_cls, 10)
	testing.expect_value(t, tot, 128)
	testing.expect_value(t, autos, 168)
	testing.expect_value(t, cls[3].orbit_size, 7)  // collinear 3
	testing.expect_value(t, cls[4].orbit_size, 28) // noncollinear 3
}

@(test)
test_baseline_and_r01_to_r05 :: proc(t: ^testing.T) {
	fano := mg.MG_FANO_7
	b := mg.mg_run_gw_lattice56(fano[:], 2, 1, {0, 9, 17, 25}, 0x101)
	testing.expect(t, b.exact, "FANO_7 2-wire must reproduce 100% on deg-4 AND-of-XORs")

	r1 := mg.mg_run_r01_gw_pw({0, 9, 17, 25}, 0x102)
	testing.expect(t, r1.pw_calls > 0 && r1.gw_acc_pm == 1000, "R01 GW->PW must execute live")

	r2 := mg.mg_run_r02_gw_cs(5, 0x103)
	testing.expect(t, r2.lag_exact, "R02 Chronospindle must recover exact unknown lag 5")

	r3 := mg.mg_run_r03_gw_jester(0x104)
	testing.expect(t, r3.jester_detected && r3.queries_billed == 16, "R03 JESTER must detect 4-XOR with exactly 16 billed queries")

	r4 := mg.mg_run_r04_gw_cap()
	testing.expect_value(t, r4.total_drifts, u32(0))
	testing.expect(t, r4.reversals_ok && r4.wakes_ok, "R04 CAP must conserve & reverse cleanly")

	r5 := mg.mg_run_r05_gw_holo(0x105)
	testing.expect(t, r5.destroyed_leaf_hit, "R05 HOLO must reconstruct destroyed leaf 3")
}

@(test)
test_8way_infra_and_coldh :: proc(t: ^testing.T) {
	rows, _, _, _ := mg.mg_run_8way_factorial(0x2026)
	for r in rows {
		testing.expect(t, r.ledger_balanced, "every infra factorial arm must conserve resource ledger")
	}
	snap := mg.Mg_Snapshot{
		tick = 128, fano_ok = 1, r01_exact = 1, r02_lag = 5, r03_det = 1, r04_drifts = 0, r05_corr = 400,
		ledger = mg.Mg_Resource_Ledger{initial = 1000, injected = 200, available = 700, consumed = 400, retired = 100},
		seed = 0x9999,
	}
	ch := mg.mg_run_coldh_check(&snap)
	testing.expect(t, ch.verified, "Cold-H must verify seal, tamper, chain, restore, and negative rejections")
}

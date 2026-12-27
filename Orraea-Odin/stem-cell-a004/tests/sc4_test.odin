package stem_cell_a004_tests

import "core:testing"
import sc4 "../src"

@(test)
test_sc4_full_suite_and_hygiene :: proc(t: ^testing.T) {
	rep := new(sc4.Sc4_Report); defer free(rep)
	p1 := new(sc4.Pool4); defer free(p1)
	p2 := new(sc4.Pool4); defer free(p2)

	sc4.run_stem_cell_a004_suite(rep, p1, p2)

	// G0 & strict physics/hygiene invariants
	testing.expect(t, rep.max_lerr == 0, "exact cloned-GMN flux conservation violated")
	testing.expect(t, rep.total_neg_clamps == 0, "negative node potential clamp detected")
	testing.expect(t, rep.total_stress_ovf == 0, "4-bit stress counter overflowed 15")
	testing.expect(t, rep.total_eval_scars == 0, "evaluation phase left persistent substrate scars")
	testing.expect(t, rep.total_wave_leaks == 0, "transient wave buffer leaked across samples")
	testing.expect(t, rep.g0_all_clean, "G0 A003 baseline / hygiene check failed")
	testing.expect(t, rep.g0_a003_n4_open < 4, "A003 N=4 open baseline should exhibit interference")
	testing.expect(t, rep.g0_a003_n4_sel == 4, "A003 N=4 selective baseline should reach 4/4")
	testing.expect(t, rep.g0_a003_n8_sel == 8, "A003 N=8 selective baseline should reach 8/8")
	testing.expect(t, rep.g0_a003_coop_sel == 4, "A003 coop XOR baseline should reach 4/4")

	// G1: M3 irreversible stays 0 diss; M6 reversible completes 0->formed->dissolved->reformed cycle
	testing.expect(t, !rep.g1_rev[0].verified_cycle && rep.g1_rev[0].dissolutions == 0, "M3 irreversible must not dissolve")
	testing.expect(t, rep.g1_rev[3].verified_cycle && rep.g1_rev[3].dissolutions > 0 && rep.g1_rev[3].phase_c_mem > rep.g1_rev[3].phase_b_mem, "M6 must complete full reversible cycle")

	// G2: N=4, N=8, N=16 continuous pool scaling
	testing.expect(t, rep.g2_n4[6].exact == 4, "M6 N=4 stationary should reach 4/4")
	testing.expect(t, rep.g2_n8_m0_m3_m6[2].exact == 8, "M6 N=8 stationary should reach 8/8")
	testing.expect(t, rep.g2_n16_m0_m6[1].exact == 16 && rep.g2_n16_m0_m6[0].exact < 16, "M6 N=16 must reach 16/16 while M0 fails")

	// G3: Compete <-> Graded Coop (M1/M2/M3 fail <4; M6 dissolves seam completely; M7 bounded relaxation reaches 4/4)
	testing.expect(t, rep.g3_cc[1].h2_after < 4 && rep.g3_cc[2].h2_after < 4 && rep.g3_cc[3].h2_after < 4, "Irreversible arms must fail H2 graded coop")
	testing.expect(t, rep.g3_cc[6].h2_seam_mem == 0 && rep.g3_cc[6].dissolutions > 0, "M6 must dissolve seam under graded coop conflict")
	testing.expect(t, rep.g3_cc[7].h2_after == 4 && rep.g3_cc[6].h3_ret_comp == 3, "M7 reaches 4/4 H2 coop and M6 returns 3/3 on H3")

	// G5, G7, G9 invariants
	testing.expect(t, rep.g5_crucible[1].mean_samples < rep.g5_crucible[0].mean_samples, "C1 retained M6 must reacquire faster than C0 virgin")
	testing.expect(t, rep.g5_crucible[3].savings_d_x1000 < rep.g5_crucible[1].savings_d_x1000, "C3 K-ablation must degrade developmental savings")
	testing.expect(t, rep.g5_crucible[8].n_censored == 256 && rep.g5_crucible[9].n_censored == 256, "Destructive M4/M5 must censor on Crucible")
	testing.expect(t, rep.g7_stress_4096_20.n_seeds == 4096 && rep.g7_stress_4096_30.n_seeds == 4096, "G7 stress must run 4096 seeds")
	testing.expect(t, rep.g7_stress_4096_30.asym_false_x10 < rep.g7_stress_4096_30.sym_false_x10, "Asymmetric hysteresis must reduce false flips at 30% noise")
	testing.expect(t, rep.g9_rotated_n2_m6 == 2 && rep.g9_held_cycle_m6 > rep.g9_held_cycle_m2, "G9 rotated anatomy & held-out cycle check")
}

@(test)
test_sc4_determinism_fast :: proc(t: ^testing.T) {
	rep1 := new(sc4.Sc4_Report); defer free(rep1)
	rep2 := new(sc4.Sc4_Report); defer free(rep2)
	p1 := new(sc4.Pool4); defer free(p1)

	sc4.run_g6_three_clocks(rep1, p1)
	sc4.run_g6_three_clocks(rep2, p1)
	testing.expect(t, rep1.g6_three_clock_ratio_fast_wins == rep2.g6_three_clock_ratio_fast_wins, "G6 must be deterministic")
	for ti in 0 ..< 9 {
		testing.expect(t, rep1.g6_clocks[ti].mean_acc_fast == rep2.g6_clocks[ti].mean_acc_fast, "G6 surface must be bit-identical")
	}
}

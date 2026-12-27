package frontier_a001

import "core:testing"

@(test)
test_division_free_primitives :: proc(t: ^testing.T) {
	testing.expect_value(t, fr_div_u64(1_000_000, 7), u64(142857))
	testing.expect_value(t, fr_div_u128(u128(1) << 64, u128(641225)), u128(28767973915099))
	testing.expect_value(t, fr_round_div_i128(15, 4), i64(4))
	testing.expect_value(t, fr_round_div_i128(-15, 4), i64(-4))
	testing.expect_value(t, fr_isqrt_u128(u128(1000000) * u128(1000000)), u128(1000000))
}

@(test)
test_f1_autonomous_cycle_invention :: proc(t: ^testing.T) {
	rep := run_f1_cycle_invention()
	testing.expect(t, rep.cfl_ok, "F1 violated CFL monotonicity")
	testing.expect(t, rep.silent_rest_ok, "F1 post-rest wave sum must be 0")
	testing.expect(t, rep.sym_locked_flat, "F1 symmetric control must stay strictly isotropic")
	testing.expect(t, rep.arms[2].cycle_closed, "F1 A2 must autonomously close a directed cycle")
	testing.expect(t, rep.arms[2].recall_gap12_pm >= 950, "F1 A2 recall at gap=12 too low")
	testing.expect(t, rep.arms[2].recall_gap24_pm >= 950, "F1 A2 out-of-horizon recall at gap=24 too low")
	testing.expect(t, rep.beats_all_controls, "F1 A2 must beat all controls at gap=24")
}

@(test)
test_f2_opzo_granularia_and_mux :: proc(t: ^testing.T) {
	rep := run_f2_opzo_granularia()
	testing.expect_value(t, rep.neg_clamps, u32(0))
	testing.expect(t, rep.opzo_bench.learned_2in > rep.rand_bench.learned_2in, "F2 OPZO must beat matched random on 2-in vocab")
	testing.expect(t, rep.opzo_bench.xor_nat_ok, "F2 OPZO must learn XOR at natural tau=7 (A=32)")
	testing.expect(t, rep.mux[0].solved, "F2 MUX0 (XOR@32 & AND@128 proportional) must be solved")
	testing.expect(t, rep.mux[0].rank_inverted, "F2 MUX0 must exhibit strict rank inversion")
}

@(test)
test_f3_elitzur_living_physis :: proc(t: ^testing.T) {
	rep := run_f3_elitzur_physis()
	testing.expect(t, rep.cfl_ok, "F3 violated CFL monotonicity")
	testing.expect(t, rep.prob_cons_ok, "F3 violated Zeno probability conservation")
	testing.expect(t, rep.zeno_beats_classic, "F3 Zeno N=64 must beat classical high probe by >10x scar")
	testing.expect(t, rep.stealth_noisy_fails, "F3 noisy classical stealth must degrade below Zeno N=64")
	testing.expect(t, rep.semitrans_surge_ok, "F3 continuous semi-transparent regime must show absorption surge")
	testing.expect(t, rep.jitter_degrades_ok, "F3 phase jitter must degrade Zeno N=64")
}

package nullarbor

import "core:mem"
import "core:os"
import "core:testing"

@(test)
test_nb3_g1_carryover_stress :: proc(t: ^testing.T) {
	cdir := "G:/nullarbor-target/nb3-g1-cold-test"
	defer if os.exists(cdir) do _ = os.remove_all(cdir)
	r := run_nb3_g1_carryover(cdir)
	testing.expect_value(t, r.twins_depths_1_4_split, u32(4))
	testing.expect_value(t, r.o_raw_inseparable_twins, u32(2))
	testing.expect_value(t, r.o_veto_restraint_witness, u32(2))
	testing.expect_value(t, r.immediate_plastic_scars, u32(1))
	testing.expect_value(t, r.cumulative_invis_scars, u32(1))
	testing.expect_value(t, r.oneshot_invis_scars, u32(1))
	testing.expect_value(t, r.near_fusion_aborts, u32(4))
	testing.expect_value(t, r.fused_pitons, u32(0))
	for pt in r.whisper_curve {
		testing.expect_value(t, pt.false_merges, u32(0))
	}
	testing.expect_value(t, r.unseen_caves_count, u32(8))
	testing.expect(t, r.unseen_min_coverage_pct >= 85, "unseen procedural cave coverage >= 85%")
	testing.expect_value(t, r.unseen_perm_mismatches, u32(0))
	testing.expect_value(t, r.unseen_physical_trips, u32(0))
	testing.expect_value(t, r.cold_h_reopen_payload, u64(0))
	testing.expect(t, r.cold_h_replay_exact, "Cold-H H1 replay exact")
}

@(test)
test_nb3_g2_living_cave :: proc(t: ^testing.T) {
	lc := run_nb3_01_living_cave()
	testing.expect_value(t, lc.soundness_stale_commits, u32(0))
	testing.expect_value(t, lc.soundness_false_survivals, u32(0))
	testing.expect_value(t, lc.soundness_oracle_mismatches, u32(0))
	testing.expect(t, lc.blocker_truncation_latched, "CAP_LOSS_BLOCKER_TRUNCATED latch")
	testing.expect(t, lc.correlated_ab_collapsed, "correlated A+B collapse together on Wall 3")
	testing.expect(t, lc.tactile_c_survived, "independent Tactile C survives")
	testing.expect(t, lc.baffle_dropped_acoustic_a, "empty-cell baffle drops Acoustic A")
	testing.expect(t, lc.baffle_preserved_walls_1_3, "walls 1-3 fixed")
	testing.expect(t, lc.silent_mutation_localized, "NB3-01b silent mutation localized")
	testing.expect(t, lc.c_exp_elastic < lc.c_exp_cold, "cyclic hysteresis C_exp_elastic < C_exp_cold")
	testing.expect(t, lc.deceptive_g2p_caught, "deceptive G2' caught")
	testing.expect(t, lc.gen_fence_rejected_stale, "gen-fenced stale token rejected")
}

@(test)
test_nb3_g3_g4_acoustics_and_volterra :: proc(t: ^testing.T) {
	ac := run_nb3_02_acoustics()
	testing.expect(t, ac.overflow_refused, "B + eps > 2^29 must refuse")
	testing.expect(t, ac.rank_exact_r3, "exact Rank-3 linear Hankel")
	testing.expect(t, ac.rank_lower_bound_encl && ac.laplace_remainder_ok, "Laplace remainder valid")
	testing.expect(t, ac.sensor_drift_attributed, "sensor drift isolated via pulse-lag anchor")
	testing.expect(t, ac.wall_motion_attributed, "wall motion attributed orthogonally to H_M")
	testing.expect(t, ac.confounded_unresolved, "confounded gauge -> Unresolved_Attribution")
	testing.expect(t, ac.delayed_clipping_caught && ac.delayed_clipping_t == 4, "full-horizon homogeneity catches t=4 clip")
	testing.expect(t, ac.abba_relax_floor_ticks == 11 && ac.abba_drift_rejected, "post-Click-2 ABBA sandwich")
	testing.expect_value(t, ac.linear_foil_false_trig, u32(0))
	testing.expect_value(t, ac.volterra_d_act_found, u32(3))
	testing.expect_value(t, ac.fixed_d1_missed_fuses, u32(3))
	testing.expect_value(t, ac.cross_modal_acoust_splits, u32(0))
	testing.expect_value(t, ac.cross_modal_touch_splits, u32(4))
}

@(test)
test_nb3_g5_g6_g7_molting_inheritance_and_zero_alloc :: proc(t: ^testing.T) {
	mdir := "G:/nullarbor-target/nb3-g6-cold-test"
	defer if os.exists(mdir) do _ = os.remove_all(mdir)
	ml := run_nb3_03_molting(mdir)
	testing.expect(t, ml.refinement_accepted && ml.refinement_refused_drift, "refinement gate")
	testing.expect(t, ml.consolidation_accepted && ml.false_collapse_refused && ml.cone_violation_refused, "consolidation anti-collapse gate")
	testing.expect_value(t, ml.reorg_false_merges, u32(0))
	testing.expect(t, ml.gen_h0_ok && ml.gen_h1_ok && ml.gen_h32_plasticity_ok, "H0/H1/H32 32-gen plasticity")
	testing.expect_value(t, ml.resurrected_stale_handles, u32(0))
	testing.expect_value(t, ml.cold_h_reopen_payload_bytes, u64(0))
	testing.expect(t, ml.cold_h_replay_exact && ml.mid_molt_crash_recovered, "Cold-H & mid-molt crash recovery")
	testing.expect_value(t, ml.mid_molt_corrupted_bytes, u32(0))

	lc := run_nb3_01_living_cave()
	ac := run_nb3_02_acoustics()
	inh := run_nb3_04_inheritance(lc, ac, ml)
	testing.expect(t, inh.related_shift.g_exp_net > 0 && inh.related_shift.g_cpu_net > 0, "positive related-shift inheritance")
	testing.expect(t, inh.orthogonal_shift.stale_commits == 0, "0 stale commits on orthogonal shift")
	testing.expect_value(t, inh.bets[7].verdict, Bet_Verdict.BOUNDED_MIXED)

	// NB3-G8: Zero warm allocations on core Camp 3 hot paths
	ta: mem.Tracking_Allocator
	mem.tracking_allocator_init(&ta, context.allocator)
	defer mem.tracking_allocator_destroy(&ta)
	old_alloc := context.allocator
	context.allocator = mem.tracking_allocator(&ta)
	defer context.allocator = old_alloc

	h_r3 := [ACOUSTIC_HORIZON_L]i128{3, 6, 14, 36, 98, 276, 794, 2316}
	y1 := [ACOUSTIC_HORIZON_L]i128{2, 0, 0, 0, 7, 0, 0, 0}
	y2 := [ACOUSTIC_HORIZON_L]i128{4, 0, 0, 0, 8, 0, 0, 0}
	before := ta.total_allocation_count
	for _ in 0..<256 {
		_ = run_nb3_01_living_cave()
		_ = hankel_rank_enclose(h_r3, 1)
		_, _ = check_full_horizon_homogeneity(y1, y2, 0)
		_ = molt_evaluate_candidate(Molt_Candidate{class = .Consolidation, cell_a_safe = true, cell_b_safe = false})
	}
	testing.expect_value(t, ta.total_allocation_count - before, i64(0))
}

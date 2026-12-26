package dmo_tests

import "core:testing"
import dmo "../src"

@(test)
test_m0_negative_control_unreachable :: proc(t: ^testing.T) {
	f := dmo.build_countdown_with_unreachable(8); defer dmo.fsm_destroy(&f)
	sr := dmo.compute_dev_spectrum(&f, 12, true); defer dmo.spectrum_destroy(&sr)
	testing.expect_value(t, sr.n_physical, 11)
	testing.expect_value(t, sr.n_reachable, 9)
	testing.expect_value(t, sr.n_obs_k0, 2)
	testing.expect_value(t, sr.n_dyn, 9)
}

@(test)
test_m1_and_m2_exact_controls :: proc(t: ^testing.T) {
	m1 := dmo.run_m1_quotients()
	testing.expect_value(t, m1.q_agg_popcount_cls, u32(17))
	testing.expect_value(t, m1.q_coord_nibble_cls, u32(16))
	testing.expect_value(t, m1.q_rel_xor_end_cls, u32(2))
	testing.expect_value(t, m1.q_agg_plus_coord_cls, u32(208))
	testing.expect_value(t, m1.q_full_cls, u32(65536))
	testing.expect(t, m1.refine_mono_ok, "Q_agg+Q_coord must refine both")

	// Shift register 8: |M/~_k| = 2^(min(k+1, 8))
	fs := dmo.build_shift_reg(8); defer dmo.fsm_destroy(&fs)
	srs := dmo.compute_dev_spectrum(&fs, 10, true); defer dmo.spectrum_destroy(&srs)
	testing.expect_value(t, srs.n_obs_k0, 2)
	testing.expect_value(t, srs.n_dyn, 256)
	testing.expect_value(t, srs.counts_k[3], 16)

	// 128 equal-prediction learners: 128 pre-states share k=0 output 0 (1 class) + 128 distinct post-states => 129 at k=0, 256 at k=1!
	fl := dmo.build_eq_pred_learners(128); defer dmo.fsm_destroy(&fl)
	srl := dmo.compute_dev_spectrum(&fl, 4, true); defer dmo.spectrum_destroy(&srl)
	testing.expect_value(t, srl.n_obs_k0, 129)
	testing.expect_value(t, srl.counts_k[1], 256)
	testing.expect(t, srl.has_witness && srl.wit_s1 < 128 && srl.wit_s2 < 128 && srl.wit_k == 1, "Must emit k=1 witness between two equal-prediction pre-states")

	// Reset-to-constant: 1 class forever
	fr := dmo.build_reset_constant(); defer dmo.fsm_destroy(&fr)
	srr := dmo.compute_dev_spectrum(&fr, 4, true); defer dmo.spectrum_destroy(&srr)
	testing.expect_value(t, srr.n_dyn, 1)

	// Delayed transducer: 0 and 1 split at k=3!
	fd := dmo.build_delayed_transducer(); defer dmo.fsm_destroy(&fd)
	srd := dmo.compute_dev_spectrum(&fd, 6, true); defer dmo.spectrum_destroy(&srd)
	testing.expect_value(t, srd.n_obs_k0, 2)
	testing.expect_value(t, srd.n_dyn, 5)
	testing.expect_value(t, srd.wit_k, 1)
}

@(test)
test_m4_topology_and_m6_gl_counts :: proc(t: ^testing.T) {
	m4 := dmo.run_m4_topology()
	testing.expect_value(t, m4[0].max_classes_single, 4) // Independent
	testing.expect_value(t, m4[1].max_classes_single, 2) // Destructive
	testing.expect(t, m4[2].ab_ok && !m4[2].ba_ok, "Ordered: AB succeeds, BA fails")
	testing.expect(t, m4[3].pair_all_ok && !m4[3].triple_ok, "Hollow tri: all pairs ok, triple fails")

	m6 := dmo.run_m6_alignment()
	testing.expect_value(t, m6.gl3_count, 168)
	testing.expect_value(t, m6.gl4_count, 20160)
	testing.expect_value(t, m6.known_align_acc, 8)
	testing.expect_value(t, m6.blind_align_acc, 8)
	testing.expect(t, m6.align_equiv_class_sz > 1, "Centralizer size > 1 proves non-uniqueness")
}

@(test)
test_m7_subset_and_m8_recovery :: proc(t: ^testing.T) {
	sub := dmo.run_m7_redundant_subset()
	testing.expect_value(t, sub.v_del_r1_0, i64(0))
	testing.expect_value(t, sub.v_del_r1_u, i64(0))
	testing.expect_value(t, sub.v_del_r2_u, i64(0))
	testing.expect_value(t, sub.v_del_both_0, i64(0))
	testing.expect(t, sub.v_del_both_u > 0, "Dual deletion must harm future learning")

	m8 := dmo.run_m8_recovery()
	testing.expect(t, m8[0].reach_dev && m8[0].ord_only_dev, "Self-healing via ordinary input")
	testing.expect(t, m8[1].reach_dev && !m8[1].ord_only_dev, "Shock-unlock needs targeted input")
	testing.expect(t, !m8[2].reach_state && m8[2].reach_dev, "Alt-compensated: no orig state, yes dev")
	testing.expect(t, !m8[3].reach_state && !m8[3].reach_dev, "Absorbing loss: unreachable")
}

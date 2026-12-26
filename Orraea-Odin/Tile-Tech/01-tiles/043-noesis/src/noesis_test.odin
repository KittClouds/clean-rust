package noesis

import "core:testing"

@(test)
test_noesis_m_factor_of_2_and_mitosis :: proc(t: ^testing.T) {
	// Factor-of-2 negative witness: w=1, W-Wc=10
	testing.expect(t, noe_pred_raw_within_coset(1, 11, 1), "raw dot must pass 16*1>10")
	testing.expect(t, !noe_pred_cert_within_coset(1, 11, 1), "cert interval must fail 8*1>10")
	// Regression fixture (40, 31, 29, 29, 22, 20, 19, 6, 5) -> OPT=2
	ce := [9]i64{40, 31, 29, 29, 22, 20, 19, 6, 5}
	rp: Noe_Bins
	noe_mitosis_repair(ce[:], &rp)
	testing.expect_value(t, rp.n_bins, 2)
	for bi in 0 ..< rp.n_bins {
		testing.expect(t, noe_bin_valid(&rp, bi), "repaired bin must satisfy 17*min > 2*sum")
	}
}

@(test)
test_noesis_c_ced_all_algebras :: proc(t: ^testing.T) {
	rep := noe_run_n03_ced()
	testing.expect_value(t, rep.viol_bool, u32(0))
	testing.expect_value(t, rep.viol_count_vec, u32(0))
	testing.expect_value(t, rep.viol_count_scalar, u32(0))
	testing.expect_value(t, rep.viol_gf2, u32(0))
	testing.expect_value(t, rep.viol_min_plus, u32(0))
	testing.expect_value(t, rep.viol_max_plus, u32(0))
	testing.expect_value(t, rep.viol_sat_int, u32(0))
	testing.expect_value(t, rep.diamond_d16, i64(65536))
	testing.expect(t, rep.naive_flat_viols > 0, "naive flat control must be unsound")
	testing.expect_value(t, rep.cyclic_viols, u32(0))
	testing.expect_value(t, rep.sat_boundary_viols, u32(0))
	testing.expect_value(t, rep.neg_edge_minplus_viols, u32(0))
}

@(test)
test_noesis_q_d_and_omega_migration :: proc(t: ^testing.T) {
	q := noe_run_n04_n06()
	testing.expect_value(t, q.lin_quot_dim, u32(5))
	testing.expect_value(t, q.lin_exh_mismatches, u32(0))
	testing.expect_value(t, q.lin_unseen_8step_mm, u32(0))
	testing.expect_value(t, q.nl_worklist_states, u32(4))
	testing.expect_value(t, q.nl_unseen_6step_mm, u32(0))
	testing.expect_value(t, q.dev_expansions, u32(4))
	testing.expect(t, q.dev_final_closed && q.sham_still_obstr, "NOESIS-D must close, Sham must stay obstructed")

	om := noe_run_omega_v2()
	testing.expect(t, om.om02_recov_exact_ok, "recoverable coord must migrate exactly")
	testing.expect(t, om.om02_neg_erased_unres, "erased distinction MUST stay unresolved")
	testing.expect(t, om.om02_collapses_after, "discriminating obs must collapse fiber")
	testing.expect_value(t, om.om04_sound_viols, u32(0))
	testing.expect_value(t, om.om07_levels_ok, u32(6))
}

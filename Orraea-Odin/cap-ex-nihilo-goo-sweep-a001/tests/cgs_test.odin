package cgs_tests

import "core:testing"
import cgs "../src"
import ex  "../../cap-hildi-ex-nihilo-a001/src"

@(test)
test_dual_conservation_and_noise_immunity :: proc(t: ^testing.T) {
	rep := new(cgs.Cgs_Report); defer free(rep)
	st  := new(ex.Ex_Canonical_State); defer free(st)
	ws  := new(ex.Ex_Workspace); defer free(ws)
	cgs.run_cap_goo_sweep(rep, st, ws)

	testing.expect_value(t, rep.max_lerr, i64(0))
	testing.expect_value(t, rep.neg_clamps, u32(0))

	// Zero conservation drift in CAP across ALL I1, I2, I3, I4, I6, I7!
	for r in rep.i1 { testing.expect_value(t, r.ex_fit.conserve_drift, u64(0)) }
	for r in rep.i2 { testing.expect_value(t, r.ex_fit.conserve_drift, u64(0)) }
	for r in rep.i3 { testing.expect_value(t, r.ex_fit.conserve_drift, u64(0)) }
	for r in rep.i4 { testing.expect_value(t, r.cap_drifts, u64(0)) }
	for r in rep.i6 { testing.expect_value(t, r.cap_drifts, u64(0)) }
	for r in rep.i7 { testing.expect_value(t, r.drifts, u64(0)) }

	// Zero false births on BOTH noise controls (I1 F5_NOISE_CTRL & I3 W3_WHITE_NOISE_CTRL)!
	testing.expect_value(t, rep.i1[5].ex_fit.births, u64(0))
	testing.expect_value(t, rep.i3[3].ex_fit.births, u64(0))

	// Sleep/Wake Rehydration proof: post-sleep without CAP must drop to K=2 & rx=0, with CAP must restore rx > 0!
	testing.expect_value(t, rep.i6[1].k_mean_end, u32(2))
	testing.expect_value(t, rep.i6[1].e_rx, u64(0))
	testing.expect(t, rep.i6[2].e_rx > 0, "2D CAP rehydration must restore wave propagation after sleep amnesia")
	testing.expect_value(t, rep.i6[4].k_mean_end, u32(2))
	testing.expect_value(t, rep.i6[4].e_rx, u64(0))
	testing.expect(t, rep.i6[5].e_rx > 0, "3D CAP rehydration must restore 3D staircase after sleep amnesia")
}

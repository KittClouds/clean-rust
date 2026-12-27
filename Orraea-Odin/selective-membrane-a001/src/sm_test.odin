package selective_membrane_a001

import "core:testing"

@(test)
test_arena1_decoy_and_gel_conservation :: proc(t: ^testing.T) {
	ops: u64 = 0
	a1 := run_arena1_foundation(&ops)

	// Luz Section II exact math: P(D_{t+2} == D_t) ~ 1/3 (333 pm) vs uniform ~ 1/4 (250 pm)
	testing.expect(t, a1.decoy_lag2_match_pm >= 310 && a1.decoy_lag2_match_pm <= 360, "Luz decoy lag-2 match must hover near 333 pm")
	testing.expect(t, a1.signal_lag2_match_pm >= 225 && a1.signal_lag2_match_pm <= 275, "Uniform signal lag-2 match must hover near 250 pm")
	testing.expect(t, a1.decoy_y_acc_pm <= 285, "Luz decoy must have 0 task relevance (~250 pm)")
	testing.expect(t, a1.solo_xl_y_acc_pm <= 285 && a1.solo_xr_y_acc_pm <= 285, "Solo islands must cap at ~250 pm")
	testing.expect(t, a1.joint_y_acc_pm == 1000, "Joint symbiosis (~_A cap ~_B) must hit 1000 pm")

	// Conserved 16x16 PHYSIS gel transport bridge
	testing.expect(t, a1.gel_max_ledger_err == 0, "PHYSIS gel bridge ledger error must be 0")
	testing.expect(t, a1.gel_4ch_energy == a1.gel_1ch_energy * 4, "4-channel flooding must burn exact 4x energy")
	testing.expect(t, a1.ok, "Arena 1 foundation gate failed")
}

@(test)
test_selective_membrane_determinism_and_gates :: proc(t: ^testing.T) {
	r1 := run_selective_membrane_a001()
	r2 := run_selective_membrane_a001()

	testing.expect(t, r1.origin_root == r2.origin_root, "Dual-run origin_root must be bit-identical")
	testing.expect(t, r1.total_ops == r2.total_ops, "Dual-run total_ops must be bit-identical")
	testing.expect(t, r1.solo_capped_ok, "Solo island must cap near 250 pm")
	testing.expect(t, r1.struct_trapped, "Structure-only arm must chase Luz decoy and fail")
	testing.expect(t, r1.plastic_beats_all, "Plastic membrane must beat all 5 other arms and rewire on R3/R4")
	testing.expect(t, r1.b02_wall_holds, "B02 shared-blind-spot wall must hold across all 6 arms")
	testing.expect(t, r1.null_all_ok, "R6_NULL anti-cheat must hold across all 6 arms")
	// Verify economy effect: tx_cost=0 keeps more open channels than tx_cost=8!
	testing.expect(t, r1.econ_sweep[0].r0_open_ch_x100 > r1.econ_sweep[3].r0_open_ch_x100, "Zero tx cost should reduce redundancy pruning")
	testing.expect(t, r1.all_ok, "Full Selective Membrane report must pass all gates")
}

package council_test

import bl "../../blastema-a002/src"
import cb "../../cbwa-v2/src"
import hc "../src"
import hf "../../harmonia-friends-a001/src"
import m2 "../../morphogenesis-relevance-a002/src"
import pwt "../../phase-warper-tile/src"
import "core:testing"

STEM_GENOME :: #load("../../blastema-a002/genomes/stem.txt", string)

@(test)
test_blastema_stem_loads_and_steps :: proc(t: ^testing.T) {
	cs := new(hc.Council_State); defer free(cs)
	hc.council_init(cs, STEM_GENOME)
	defer hc.council_destroy(cs)
	testing.expect(t, cs.genome_ok, "blastema-a002 stem.txt must pass genome_valid")
	testing.expect(t, bl.genome_valid(&cs.genome), "genome_valid double check")
	// Feed clean match then sudden drop
	for _ in 0 ..< 16 { _ = hc.bl_feed_window(cs, 8, {0, 0, 0, 0, 8}) }
	saw_shift := false
	for _ in 0 ..< 16 {
		if hc.bl_feed_window(cs, 0, {8, 8, 8, 8, 0}) { saw_shift = true }
	}
	_ = saw_shift
	testing.expect(t, cs.tissue.job < bl.MAX_JOBS, "tissue must select valid job")
}

@(test)
test_spectre_exact_dyadic_norm_conservation :: proc(t: ^testing.T) {
	scores_r := [8]int{0, 1, 1, 3, 2, 0, 1, 0}
	scores_w := [8]int{2, 1, 1, 0, 0, 3, 1, 2}
	feels    := [8]i64{10, 20, 30, 100, 50, 5, 12, 1}
	b := hc.sp_weigh_candidates(scores_r[:], scores_w[:], feels[:])
	testing.expect(t, b.active, "spectre belief must be active")
	testing.expect_value(t, b.norm_viols, u32(0))
	testing.expect_value(t, b.winner_idx, 3)
	testing.expect(t, b.prob_num * 8 > b.prob_den, "Grover step must amplify marked winner above uniform 1/8")
}

@(test)
test_quantum_mind_obstruction_flag :: proc(t: ^testing.T) {
	ideas: [3]hf.Idea
	ideas[0] = {sorted = false}
	ideas[1] = {sorted = true, order = {0 = 1, 1 = 0, 2 = 2, 3 = 3}}
	ideas[2] = {sorted = true, order = {0 = 1, 1 = 0, 2 = 2, 3 = 3}} // aliased X support
	g_obs := hc.qm_audit_candidates(ideas[:], 4, 256)
	testing.expect(t, g_obs.obstructed, "aliased candidates with 256 still words must flag obstructed")
	testing.expect(t, g_obs.extra_ahead >= 1, "obstructed verdict must raise extra_ahead")
	g_clear := hc.qm_audit_candidates(ideas[:], 4, 0)
	testing.expect(t, !g_clear.obstructed, "0 still words must not falsely flag obstructed")
}

@(test)
test_phase_warper_sturmian_and_period2 :: proc(t: ^testing.T) {
	models := pwt.pwt_build_sturmian_models()
	// Construct alternating period-2 mirrored stream
	w: [hc.LISTEN]u64
	for i in 0 ..< hc.LISTEN {
		base := u64(0b001101)
		rev  := u64(0b101100)
		w[i] = base if (i & 1) == 0 else rev
	}
	voices := [2]u64{0b001101, 0b101100}
	mode, ofa, p2 := hc.pwt_analyze_cadence(&models, &w, voices[:], 6)
	_ = mode
	testing.expect(t, ofa >= 2, "OFA must detect at least 2 distinct canonical symbols")
	testing.expect(t, p2 > 20, "alternating mirrored stream must produce high period-2 score")
}

@(test)
test_cbwa_guard_and_rent_eviction :: proc(t: ^testing.T) {
	cs := new(hc.Council_State); defer free(cs)
	hc.council_init(cs, STEM_GENOME)
	defer hc.council_destroy(cs)
	rep := hc.CB_Report{}
	id, ok := hc.cb_admit_and_check(cs, 0x0F, 0, 0x03, -5, 1, &rep)
	testing.expect(t, ok, "law must be admitted")
	testing.expect(t, rep.guard_conflicts == 1, "overlapping guard masks must report conflict")
	// CBWA requires 2 consecutive negative rent windows before evicting (hysteresis)
	testing.expect_value(t, cs.cb_reg.laws[id].status, cb.Law_Status.Empirical)
	rr := cb.router_update_rent(&cs.cb_reg.laws[id], -5, 1, 1, -1)
	testing.expect_value(t, rr.action, cb.Rent_Action.Evicted)
	cb.law_refute(&cs.cb_reg, &cs.cb_cs, id)
	testing.expect_value(t, cs.cb_reg.laws[id].status, cb.Law_Status.Refuted)
}

@(test)
test_perfect_cell_gel_layouts_conserved :: proc(t: ^testing.T) {
	gel: m2.M2_Gel
	tx := [hc.COUNCIL_LANES]u8{3, 2, 1, 3, 0}
	rel := [hc.COUNCIL_LANES]bool{true, true, false, true, false}

	// FLAT_CLAD: zero lanes valid, 0 drift
	r_clad: hc.Cell_Bus_Report
	hc.cell_bus_init(&gel, .FLAT_CLAD)
	_, vc := hc.cell_bus_step(&gel, .FLAT_CLAD, tx, rel, &r_clad)
	testing.expect_value(t, r_clad.max_ledger_err, i64(0))
	for v in vc { testing.expect(t, !v, "FLAT_CLAD must block all lanes") }

	// SOFT_BUS: all lanes open, 0 drift
	r_soft: hc.Cell_Bus_Report
	hc.cell_bus_init(&gel, .SOFT_BUS)
	_, vs := hc.cell_bus_step(&gel, .SOFT_BUS, tx, rel, &r_soft)
	testing.expect_value(t, r_soft.max_ledger_err, i64(0))
	for v in vs { testing.expect(t, v, "SOFT_BUS must open all lanes") }

	// VEIN_AUTO: differentiates exact 3 relevant lanes to K_VEIN and closes 2 irrelevant to K_CLAD!
	r_vein: hc.Cell_Bus_Report
	hc.cell_bus_init(&gel, .VEIN_AUTO)
	rxv, vv := hc.cell_bus_step(&gel, .VEIN_AUTO, tx, rel, &r_vein)
	testing.expect_value(t, r_vein.max_ledger_err, i64(0))
	testing.expect_value(t, r_vein.lanes_vein, u8(3))
	testing.expect_value(t, r_vein.lanes_clad, u8(2))
	for s in 0 ..< hc.COUNCIL_LANES {
		testing.expect_value(t, vv[s], rel[s])
		if rel[s] { testing.expect_value(t, rxv[s], tx[s]) }
	}
	// VEIN_AUTO must inject strictly less energy than SOFT_BUS (because 2 dormant lanes are clad!)
	testing.expect(t, r_vein.e_injected < r_soft.e_injected, "VEIN_AUTO should inject less energy than always-open SOFT_BUS")
}

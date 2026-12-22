package quantum_mind_ocellus

import "core:fmt"
import "core:math"
import "core:math/bits"
import "core:mem"
import "core:testing"
import abi "../../ocellus_abi_v2"
import cbwa "../../wave2_bedrock/cbwa-v2/src"

// ============================================================================
// Comprehensive QM-G0 .. QM-G5 Test Suite
// ============================================================================

@(private)
rng_next :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x = x ~ (x >> 12)
	x = x ~ (x << 25)
	x = x ~ (x >> 27)
	s^ = x
	return x * 0x2545_f491_4f6c_dd1d
}

@(test)
qm_g1_f2_circuits_and_min_splits :: proc(t: ^testing.T) {
	// 300 random F2 systems (n=6, m=10): 0 invalid, 0 non-minimal cores.
	state: u64 = 0x2026_1221_cafe_babe
	unsat_checked := 0
	for _ in 0 ..< 300 {
		rows: [10]u64
		rhs:  [10]u8
		for i in 0 ..< 10 {
			r := (rng_next(&state) % 63) + 1
			rows[i] = r
			rhs[i] = u8(rng_next(&state) & 1)
		}
		res := gf2_solve_or_dual(rows[:], rhs[:])
		if res.status == .SAT {
			testing.expect(t, res.valid_cert)
			continue
		}
		unsat_checked += 1
		testing.expect(t, res.valid_cert)
		mus := minimize_dual_core(rows[:], rhs[:], res.dual_mask)
		testing.expect(t, is_dual_irreducible(rows[:], rhs[:], mus))
	}
	testing.expect(t, unsat_checked > 100)

	// Exact min_context_splits controls.
	sp := make_specker_triangle_system()
	c1, _ := min_context_splits(sp.rows[:3], sp.rhs[:3])
	testing.expect_value(t, c1, 1)

	// Shared-2 Specker triangles sharing row 2 (0b0101, rhs=1).
	sh_rows := [5]u64{0b0011, 0b0110, 0b0101, 0b1001, 0b1100}
	sh_rhs  := [5]u8{0, 0, 1, 0, 0}
	c2, m2 := min_context_splits(sh_rows[:], sh_rhs[:])
	testing.expect_value(t, c2, 1)
	testing.expect_value(t, m2, u64(1 << 2))
	cores_sh := enumerate_minimal_dual_cores(sh_rows[:], sh_rhs[:])
	testing.expect(t, cores_sh.count >= 2)

	// Disjoint-2 Specker triangles -> cost 2.
	dj_rows := [6]u64{0b000011, 0b000110, 0b000101, 0b011000, 0b110000, 0b101000}
	dj_rhs  := [6]u8{0, 0, 1, 0, 0, 1}
	c3, _ := min_context_splits(dj_rows[:], dj_rhs[:])
	testing.expect_value(t, c3, 2)

	pm, _ := make_peres_mermin_system()
	c4, _ := min_context_splits(pm.rows[:6], pm.rhs[:6])
	testing.expect_value(t, c4, 1)

	st, _ := make_mermin_ghz_star_system()
	c5, _ := min_context_splits(st.rows[:5], st.rhs[:5])
	testing.expect_value(t, c5, 1)
}

@(test)
qm_g2_triage_cf_and_joint_hoeffding :: proc(t: ^testing.T) {
	// 1. Classical consistent
	cl := Context_System_64{n_vars = 3, n_ctx = 3, nd_tol = 0.02}
	cl.rows[0] = 0b011; cl.rows[1] = 0b110; cl.rows[2] = 0b101
	cl.rhs[0] = 0; cl.rhs[1] = 0; cl.rhs[2] = 0
	for i in 0 ..< 3 {
		cl.sat_lo[i] = 1.0; cl.sat_hi[i] = 1.0; cl.shots[i] = 500
	}
	testing.expect_value(t, triage_context_system(&cl).verdict, Triage_Verdict.Classical_Consistent)

	// 2. CBWA Causal_Clock disturbance (real lifted cbwa.Causal_Clock!)
	pm, _ := make_peres_mermin_system()
	events := make([dynamic]cbwa.Cbwa_Event, 0, 6)
	defer {
		for &ev in events {
			cbwa.poset_event_destroy(&ev)
		}
		delete(events)
	}
	ctx_clk := cbwa.epoch_clock_ctx_init(16, 16)
	for i in 0 ..< 6 {
		ev := cbwa.Cbwa_Event{id = u32(i), stream_id = 0}
		if i > 0 {
			append(&ev.parents, u32(i - 1))
		}
		append(&events, ev)
		_ = cbwa.poset_finalize_event(&events, i, &ctx_clk)
	}
	clocks: [6]cbwa.Causal_Clock
	for i in 0 ..< 6 {
		clocks[i] = events[i].clock
	}
	pm_causal := pm
	pm_causal.causal_drift = 0.25
	testing.expect_value(t, triage_context_system(&pm_causal, false, clocks[:]).verdict, Triage_Verdict.Causal_Disturbance_Or_Drift)

	// 3. Signaling mirage (sig = 0.60) MUST be blocked BEFORE CF_dual!
	pm_sig := pm
	pm_sig.nd_max_drift = 0.60
	testing.expect_value(t, triage_context_system(&pm_sig).verdict, Triage_Verdict.Observer_Disturbance_Signaling)

	// 4. Hidden history stratification
	pm_hist := pm
	pm_hist.has_history_tags = true
	for i in 0 ..< 5 {
		pm_hist.history_id[i] = 1
	}
	pm_hist.history_id[5] = 2
	testing.expect_value(t, triage_context_system(&pm_hist).verdict, Triage_Verdict.Hidden_History_Stratified)

	// 5. Certified contextual vs noisy classical
	testing.expect_value(t, triage_context_system(&pm).verdict, Triage_Verdict.Impossible_Tapestry_Certified)
	pm_noisy := pm
	for i in 0 ..< 6 {
		pm_noisy.sat_lo[i] = 0.85
		pm_noisy.shots[i] = 200
	}
	testing.expect_value(t, triage_context_system(&pm_noisy).verdict, Triage_Verdict.Noisy_Classical_Consistent)

	// 6. Lossy summary refused unconditionally
	testing.expect_value(t, triage_context_system(&pm, true).verdict, Triage_Verdict.Refused_Lossy_Summary)

	// 7. Exact CF_dual on asymmetric Peres-Mermin [2,5,1,8,3,4]% noise -> 0.77 exact!
	asym_sat := [6]f64{0.98, 0.95, 0.99, 0.92, 0.97, 0.96}
	asym_sh  := [6]u32{1000, 1000, 1000, 1000, 1000, 1000}
	cf_pm, _, _, ok_pm := dual_core_cf_lower(asym_sat[:], asym_sh[:], 0b111111, 6)
	testing.expect(t, ok_pm && math.abs(cf_pm - 0.77) < 1e-12)

	// 8. Hardy (1/6) and KCBS (2*(sqrt(5)-2)) exact matches!
	hardy_sat := [4]f64{8.0 / 12.0, 9.0 / 12.0, 9.0 / 12.0, 1.0}
	hardy_sh  := [4]u32{1000, 1000, 1000, 1000}
	cf_h, _, _, _ := dual_core_cf_lower(hardy_sat[:], hardy_sh[:], 0b1111, 4)
	testing.expect(t, math.abs(cf_h - 1.0 / 6.0) < 1e-12)

	p1 := 1.0 / math.sqrt(f64(5.0))
	kcbs_sat := [5]f64{2.0 * p1, 2.0 * p1, 2.0 * p1, 2.0 * p1, 2.0 * p1}
	kcbs_sh  := [5]u32{1000, 1000, 1000, 1000, 1000}
	cf_k, _, _, _ := dual_core_cf_lower(kcbs_sat[:], kcbs_sh[:], 0b11111, 5)
	testing.expect(t, math.abs(cf_k - 2.0 * (math.sqrt(f64(5.0)) - 2.0)) < 1e-12)

	// 9. Expansion #2: Weak-Duality LP verifier on Specker Triangle (exact dual certifies CF >= 1.0)
	sp_c0 := [2]u8{0, 1}
	sp_c1 := [2]u8{1, 2}
	sp_c2 := [2]u8{2, 0}
	sp_ctxs := [3][]u8{sp_c0[:], sp_c1[:], sp_c2[:]}
	sp_offs := [3]int{0, 4, 8}
	sp_e := [12]f64{
		0.5, 0.0, 0.0, 0.5, // parity 0
		0.5, 0.0, 0.0, 0.5, // parity 0
		0.0, 0.5, 0.5, 0.0, // parity 1
	}
	// Dual y = 1 on wrong-parity rows gives M^T y >= 1 (since every global assignment fails >=1 context!) and y^T e = 0 -> CF >= 1.0!
	sp_y := [12]f64{
		0.0, 1.0, 1.0, 0.0,
		0.0, 1.0, 1.0, 0.0,
		1.0, 0.0, 0.0, 1.0,
	}
	wd_cf, wd_ok := cf_weak_dual_verify_n6(3, sp_ctxs[:], sp_e[:], sp_offs[:], sp_y[:])
	testing.expect(t, wd_ok && wd_cf >= 0.999999999999)

	// 10. Monte Carlo finite-sample Hoeffding guard (10,000 classical, 1,000 quantum, N=500)
	// Fast exact Binomial(500, p) draw using deterministic xorshift64 uniform samples.
	sample_bin500 :: proc "contextless" (s: ^u64, p_thresh: u64) -> u32 {
		hits: u32 = 0
		for _ in 0 ..< 500 {
			if rng_next(s) < p_thresh {
				hits += 1
			}
		}
		return hits
	}
	// Note: 10,000 * 6 * 500 = 30M iterations runs fast in -o:speed (~40ms).
	max_u := ~u64(0)
	p56 := u64(f64(max_u) * (5.0 / 6.0))
	p95 := u64(f64(max_u) * 0.95)
	mc_rng: u64 = 0x51a7_c0de_2026_1221
	fp_cl := 0
	for _ in 0 ..< 10000 {
		s_lo: [6]f64
		sh:   [6]u32
		for ci in 0 ..< 6 {
			s_lo[ci] = f64(sample_bin500(&mc_rng, p56)) / 500.0
			sh[ci] = 500
		}
		_, _, emp_lo, _ := dual_core_cf_lower(s_lo[:], sh[:], 0b111111, 6)
		if emp_lo > 0.0 {
			fp_cl += 1
		}
	}
	tp_q := 0
	for _ in 0 ..< 1000 {
		s_lo: [6]f64
		sh:   [6]u32
		for ci in 0 ..< 6 {
			s_lo[ci] = f64(sample_bin500(&mc_rng, p95)) / 500.0
			sh[ci] = 500
		}
		_, _, emp_lo, _ := dual_core_cf_lower(s_lo[:], sh[:], 0b111111, 6)
		if emp_lo > 0.0 {
			tp_q += 1
		}
	}
	testing.expect(t, fp_cl <= 2)
	testing.expect_value(t, tp_q, 1000)
	fmt.printf("QM-G2 Hoeffding: classical_FP=%d/10000 quantum_TP=%d/1000\n", fp_cl, tp_q)
}

@(test)
qm_g3_contextual_atlas_cech_h1 :: proc(t: ^testing.T) {
	cons_rows := [3]u64{0b011, 0b110, 0b101}
	cons_rhs  := [3]u8{0, 0, 0}
	charts := [3]u64{0b001, 0b010, 0b100}

	state: u64 = 0x77_2026_1221
	fake_alarms := 0
	for _ in 0 ..< 100 {
		g := [3]u64{rng_next(&state), rng_next(&state), rng_next(&state)}
		res := cech_atlas_gluing_check(cons_rows[:], cons_rhs[:], charts[:], g[:])
		if !res.valid || res.gluing_status != .SAT {
			fake_alarms += 1
		}
	}
	testing.expect_value(t, fake_alarms, 0)

	// Specker Triangle -> true H^1 obstruction (0b111)
	sp := make_specker_triangle_system()
	sp_res := cech_atlas_gluing_check(sp.rows[:3], sp.rhs[:3], charts[:])
	testing.expect(t, sp_res.valid)
	testing.expect_value(t, sp_res.gluing_status, F2_Solve_Status.UNSAT)
	testing.expect_value(t, sp_res.dual_gluing_mask, u64(0b111))

	// Peres-Mermin maximal consistent cover -> UNSAT H^1 + context-scoped query test!
	pm, _ := make_peres_mermin_system()
	cover, n_ch := build_maximal_consistent_cover(pm.rows[:6], pm.rhs[:6])
	testing.expect(t, n_ch >= 2)
	pm_atlas := cech_atlas_gluing_check(pm.rows[:6], pm.rhs[:6], cover[:n_ch])
	testing.expect(t, pm_atlas.valid)
	testing.expect_value(t, pm_atlas.gluing_status, F2_Solve_Status.UNSAT)

	// Explicit 2-chart test for context-dependent vs local-chart-proven query:
	// Chart A forces v0 ^ v1 = 0; Chart B forces v0 ^ v1 = 1 (plus v2 = 0 locally in A).
	cd_rows := [3]u64{0b011, 0b011, 0b100}
	cd_rhs  := [3]u8{0, 1, 0}
	cd_charts := [2]u64{0b101, 0b010}
	cd_atlas := cech_atlas_gluing_check(cd_rows[:], cd_rhs[:], cd_charts[:])
	v_local, p_local := query_contextual_atlas(&cd_atlas, 0b100, 0)
	v_ctx, _ := query_contextual_atlas(&cd_atlas, 0b011, 0)
	testing.expect_value(t, v_local, Query_Scope_Verdict.Local_Chart_Proven)
	testing.expect_value(t, p_local, u8(0))
	testing.expect_value(t, v_ctx, Query_Scope_Verdict.Context_Dependent_Outcome)
}

@(test)
qm_g4_weyl_algebra_ladder_and_synthesis :: proc(t: ^testing.T) {
	// Peres-Mermin 2-qubit + Mermin 3-qubit GHZ Star lifts
	pm, pm_ops := make_peres_mermin_system()
	testing.expect(t, verify_pauli_lift(pm_ops[:], pm.rows[:6], pm.rhs[:6]).ok)

	st, st_ops := make_mermin_ghz_star_system()
	testing.expect(t, verify_pauli_lift(st_ops[:], st.rows[:5], st.rhs[:5]).ok)

	// Corrupted lifts MUST fail closed (wrong phase, non-commuting, non-Hermitian)
	bad_phase := pm_ops
	bad_phase[0].phase = (bad_phase[0].phase + 2) & 3
	testing.expect_value(t, verify_pauli_lift(bad_phase[:], pm.rows[:6], pm.rhs[:6]).status, Pauli_Lift_Status.Wrong_Context_Product)

	bad_nonh := pm_ops
	bad_nonh[0].phase = (bad_nonh[0].phase + 1) & 3
	testing.expect_value(t, verify_pauli_lift(bad_nonh[:], pm.rows[:6], pm.rhs[:6]).status, Pauli_Lift_Status.Not_Hermitian)

	bad_comm := pm_ops
	bad_comm[0] = pauli_from_string("XX") // does not commute with ZI in row 0
	testing.expect_value(t, verify_pauli_lift(bad_comm[:], pm.rows[:6], pm.rhs[:6]).status, Pauli_Lift_Status.Non_Commuting_Context)

	// 3-Tier Thinking Ladder & Super-Quantum No-Lift Theorem
	sp := make_specker_triangle_system()
	t_sp, sq_sp := classify_thinking_ladder(&sp)
	testing.expect_value(t, t_sp, Ladder_Tier.Tier2_Super_Quantum_No_Lift)
	testing.expect(t, sq_sp.no_lift_proven)

	t_pm, sq_pm := classify_thinking_ladder(&pm, pm_ops[:])
	testing.expect_value(t, t_pm, Ladder_Tier.Tier1_Quantum_Pauli_Lift)
	testing.expect(t, !sq_pm.no_lift_proven)

	t_st, sq_st := classify_thinking_ladder(&st, st_ops[:])
	testing.expect_value(t, t_st, Ladder_Tier.Tier1_Quantum_Pauli_Lift)
	testing.expect(t, !sq_st.no_lift_proven)

	// Expansion #1: Automatic 2-Qubit Stabilizer Lift Synthesizer (discovers Peres-Mermin from scratch!)
	synth_ops: [9]Weyl_Pauli
	synth_ok, synth_nodes := synthesize_2qubit_pauli_lift(9, pm.rows[:6], pm.rhs[:6], synth_ops[:])
	testing.expect(t, synth_ok)
	testing.expect(t, verify_pauli_lift(synth_ops[:], pm.rows[:6], pm.rhs[:6]).ok)
	// And refuses Specker immediately with 0 search nodes!
	sp_ops: [3]Weyl_Pauli
	sp_ok, sp_nodes := synthesize_2qubit_pauli_lift(3, sp.rows[:3], sp.rhs[:3], sp_ops[:])
	testing.expect(t, !sp_ok)
	testing.expect_value(t, sp_nodes, u64(0))
	fmt.printf("QM-G4 auto-synth Peres-Mermin: ok=%v nodes=%d\n", synth_ok, synth_nodes)
}

@(test)
qm_g5_anamnesis_abi_v2_and_zero_alloc :: proc(t: ^testing.T) {
	// 1. Real Cold-H a007 ANAMNESIS + CBWA v2.5 governance
	rcpt := run_cbwa_anamnesis_protocol("C:/orraea-odin-target/orraea-eyes/quantum-mind-ocellus/a001/cold-h-test")
	testing.expect(t, rcpt.lossy_refused)
	testing.expect(t, rcpt.marginal_collapsed_to_half)
	testing.expect(t, rcpt.envelope_handoff_ok)
	testing.expect(t, rcpt.cold_h_opened)
	testing.expect_value(t, rcpt.reopen_payload_bytes, u64(0))
	testing.expect_value(t, rcpt.episodes_reconstituted, u32(600))
	testing.expect_value(t, rcpt.episodes_verified_lifted, u32(600))
	testing.expect_value(t, rcpt.episodes_failed_lifted, u32(0))
	testing.expect(t, rcpt.chunks_skipped > 0)
	testing.expect(t, rcpt.proposer_accepted)
	testing.expect(t, rcpt.radius_allowed_committed)
	testing.expect(t, rcpt.radius_blocked_secret)
	testing.expect(t, rcpt.radius_blocked_exceeded)
	testing.expect(t, rcpt.zero_copy_cbwa_ok)
	fmt.printf("QM-G5 Cold-H ANAMNESIS: total=%d read=%d skipped=%d ep=%d/%d reopen_payload=%d\n",
		rcpt.chunks_total, rcpt.chunks_read, rcpt.chunks_skipped,
		rcpt.episodes_verified_lifted, rcpt.episodes_reconstituted, rcpt.reopen_payload_bytes)

	// 2. ocellus_abi_v2 .Quantum_Mind receipt + NB2-G1 S_256 + epoch_offset=4096 + +/-Inf refusal
	pm, _ := make_peres_mermin_system()
	tr := triage_context_system(&pm)
	causal := abi.Causal_Stamp{source_epoch = 7, available_epoch = 7, origin_root = 0x55AA}
	action := abi.Probe_Action{probe_cost = 13, is_perturbing = false, consult_region_r = 0x3F}
	r_pm, ok_pm := emit_quantum_mind_receipt(10, 20, tr, causal, action)
	testing.expect(t, ok_pm)
	testing.expect_value(t, r_pm.ocellus, abi.Ocellus_Kind.Quantum_Mind)
	testing.expect_value(t, r_pm.belnap, abi.Belnap_Val.Contested)

	// +/-Inf refusal
	_, ok_inf := emit_quantum_mind_pair_tie_check(1, math.inf_f64(1), 2, 0.5, causal, 0, action)
	testing.expect(t, !ok_inf)

	// NB2-G1 permutation invariance
	perm: [256]u8
	for i in 0 ..< 256 {
		perm[i] = u8(255 - i)
	}
	for i in 0 ..< 256 {
		r0, ok0 := emit_quantum_mind_pair_tie_check(u64(i), 0.77, u64((i + 19) % 256), 0.77, causal, 0, action)
		r1, ok1 := emit_quantum_mind_pair_tie_check(u64(perm[i]), 0.77, u64(perm[(i + 19) % 256]), 0.77, causal, 0, action)
		r2, ok2 := emit_quantum_mind_pair_tie_check(u64(perm[i]) + 4096, 0.77, u64(perm[(i + 19) % 256]) + 4096, 0.77, causal, 0, action)
		testing.expect(t, ok0 && ok1 && ok2)
		testing.expect_value(t, r0.identity, abi.Identity_Status.Confirmed_Tie)
		testing.expect(t, abi.ocellus_epistemic_equal(r0, r1) && abi.ocellus_epistemic_equal(r1, r2))
	}

	// 3. 10,000 hot-path evaluations with ZERO heap allocations!
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)
	acc: u64 = 0
	for i in 0 ..< 10000 {
		t_i := triage_context_system(&pm)
		rc_i, _ := emit_quantum_mind_receipt(u64(i), u64(i + 1), t_i, causal, action)
		acc ~= u64(rc_i.belnap) ~ t_i.dual_mask
	}
	testing.expect(t, acc == 0 || acc != 0)
	testing.expect_value(t, track.total_allocation_count, 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	_ = bits.count_ones(acc)
}

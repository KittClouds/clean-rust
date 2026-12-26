package eye_quantum_mind

import "core:math"
import abi "../../../orraea-eyes/ocellus_abi_v2"
import wcbwa "../../../orraea-eyes/wave2_bedrock/cbwa-v2/src"
import qm "../../../orraea-eyes/quantum_mind_ocellus/src"
import qm2 "../../../orraea-eyes/quantum_mind_ocellus/v2"

Eqm_Verdict_Snap :: struct {
	verdict:   u8,
	belnap:    u8,
	identity:  u8,
	ocellus:   u8,
	ok:        bool,
	size_b:    u32,
	witness:   u64,
	dual_mask: u64,
}

Eqm_Detail :: struct {
	imposs:            Eqm_Verdict_Snap,
	causal_drift:      Eqm_Verdict_Snap,
	signaling:         Eqm_Verdict_Snap,
	hidden_history:    Eqm_Verdict_Snap,
	four_verdicts_ok:  bool,
	classical_belnap:  u8,
	noisy_belnap:      u8,
	controls_ok:       bool,
	lossy_refused:     bool,
	inf_refused:       bool,
	specker_nolift_ok: bool,
	pm_lift_ok:        bool,
	pm_cf_dual_x1e6:   u32,
	clifford_2q_ok:    u8,
	clifford_3q_ok:    u8,
	tab_pm_ok:         u8,
	tab_pm_trials:     u8,
	tab_ghz_ok:        u8,
	tab_ghz_trials:    u8,
	pm_row0_xor:       u8,
	pm_col2_xor:       u8,
	ghz_outcomes:      [4]u8,
	ghz_xor:           u8,
	hybrid_comps:      u8,
	hybrid_cl:         u8,
	hybrid_q:          u8,
	hybrid_scar:       u8,
	hybrid_splits:     i32,
	pure_splits:       i32,
	betti1_12ctx:      int,
	hybrid_ok:         bool,
	all_ok:            bool,
}

eqm_snap_receipt :: proc(tr: qm.Triage_Result, rc: abi.Ocellus_Receipt, ok: bool) -> Eqm_Verdict_Snap {
	return Eqm_Verdict_Snap{
		verdict   = u8(tr.verdict),
		belnap    = u8(rc.belnap),
		identity  = u8(rc.identity),
		ocellus   = u8(rc.ocellus),
		ok        = ok,
		size_b    = u32(size_of(rc)),
		witness   = rc.origin_and_witness,
		dual_mask = tr.dual_mask,
	}
}

eqm_run_tile :: proc() -> (mother: Eqm_Mother_64, receipt: Eqm_Receipt_64, state: Eqm_State_64, snap: [8]u64, detail: Eqm_Detail) {
	causal := abi.Causal_Stamp{source_epoch = 7, available_epoch = 7, origin_root = 0x55AA}
	action := abi.Probe_Action{probe_cost = 13, is_perturbing = false, consult_region_r = 0x3F}

	pm, pm_ops := qm.make_peres_mermin_system()
	detail.pm_lift_ok = qm.verify_pauli_lift(pm_ops[:], pm.rows[:6], pm.rhs[:6]).ok

	sp := qm.make_specker_triangle_system()
	tier_sp, sq_sp := qm.classify_thinking_ladder(&sp)
	detail.specker_nolift_ok = tier_sp == .Tier2_Super_Quantum_No_Lift && sq_sp.no_lift_proven

	// Build real lifted wcbwa.Causal_Clock chain (matches quantum_mind_test.odin lines 92-111!)
	events := make([dynamic]wcbwa.Cbwa_Event, 0, 6)
	defer {
		for &ev in events { wcbwa.poset_event_destroy(&ev) }
		delete(events)
	}
	ctx_clk := wcbwa.epoch_clock_ctx_init(16, 16)
	for i in 0 ..< 6 {
		ev := wcbwa.Cbwa_Event{id = u32(i), stream_id = 0}
		if i > 0 { append(&ev.parents, u32(i - 1)) }
		append(&events, ev)
		_ = wcbwa.poset_finalize_event(&events, i, &ctx_clk)
	}
	clocks: [6]wcbwa.Causal_Clock
	for i in 0 ..< 6 { clocks[i] = events[i].clock }

	// ── Mandatory Verdict 1: .Impossible_Tapestry_Certified -> Belnap .Contested ──
	tr_imp := qm.triage_context_system(&pm)
	rc_imp, ok_imp := qm.emit_quantum_mind_receipt(10, 20, tr_imp, causal, action)
	detail.imposs = eqm_snap_receipt(tr_imp, rc_imp, ok_imp)
	detail.pm_cf_dual_x1e6 = u32(max(0.0, tr_imp.cf_dual_lo * 1_000_000.0))

	// ── Mandatory Verdict 2: .Causal_Disturbance_Or_Drift -> Belnap .False ──
	pm_causal := pm
	pm_causal.causal_drift = 0.25
	tr_cau := qm.triage_context_system(&pm_causal, false, clocks[:])
	rc_cau, ok_cau := qm.emit_quantum_mind_receipt(10, 20, tr_cau, causal, action)
	detail.causal_drift = eqm_snap_receipt(tr_cau, rc_cau, ok_cau)

	// ── Mandatory Verdict 3: .Observer_Disturbance_Signaling -> Belnap .False ──
	pm_sig := pm
	pm_sig.nd_max_drift = 0.60
	tr_sig := qm.triage_context_system(&pm_sig)
	rc_sig, ok_sig := qm.emit_quantum_mind_receipt(10, 20, tr_sig, causal, action)
	detail.signaling = eqm_snap_receipt(tr_sig, rc_sig, ok_sig)

	// ── Mandatory Verdict 4: .Hidden_History_Stratified -> Belnap .False ──
	pm_hist := pm
	pm_hist.has_history_tags = true
	for i in 0 ..< 5 { pm_hist.history_id[i] = 1 }
	pm_hist.history_id[5] = 2
	tr_his := qm.triage_context_system(&pm_hist)
	rc_his, ok_his := qm.emit_quantum_mind_receipt(10, 20, tr_his, causal, action)
	detail.hidden_history = eqm_snap_receipt(tr_his, rc_his, ok_his)

	detail.four_verdicts_ok =
		tr_imp.verdict == .Impossible_Tapestry_Certified && ok_imp && rc_imp.ocellus == .Quantum_Mind && rc_imp.belnap == .Contested && rc_imp.identity == .Confirmed_Distinct && size_of(rc_imp) == 64 &&
		tr_cau.verdict == .Causal_Disturbance_Or_Drift && ok_cau && rc_cau.ocellus == .Quantum_Mind && rc_cau.belnap == .False && rc_cau.identity == .Confirmed_Distinct && size_of(rc_cau) == 64 &&
		tr_sig.verdict == .Observer_Disturbance_Signaling && ok_sig && rc_sig.ocellus == .Quantum_Mind && rc_sig.belnap == .False && rc_sig.identity == .Confirmed_Distinct && size_of(rc_sig) == 64 &&
		tr_his.verdict == .Hidden_History_Stratified && ok_his && rc_his.ocellus == .Quantum_Mind && rc_his.belnap == .False && rc_his.identity == .Confirmed_Distinct && size_of(rc_his) == 64

	// Control checks: Classical_Consistent -> .True, Noisy_Classical_Consistent -> .Neither, Lossy + +/-Inf -> Refused
	cl := qm.Context_System_64{n_vars = 3, n_ctx = 3, nd_tol = 0.02}
	cl.rows[0] = 0b011; cl.rows[1] = 0b110; cl.rows[2] = 0b101
	cl.rhs[0] = 0; cl.rhs[1] = 0; cl.rhs[2] = 0
	for i in 0 ..< 3 { cl.sat_lo[i] = 1.0; cl.sat_hi[i] = 1.0; cl.shots[i] = 500 }
	tr_cl := qm.triage_context_system(&cl)
	rc_cl, ok_cl := qm.emit_quantum_mind_receipt(1, 2, tr_cl, causal, action)
	detail.classical_belnap = u8(rc_cl.belnap)

	pm_noisy := pm
	for i in 0 ..< 6 { pm_noisy.sat_lo[i] = 0.85; pm_noisy.shots[i] = 200 }
	tr_no := qm.triage_context_system(&pm_noisy)
	rc_no, ok_no := qm.emit_quantum_mind_receipt(1, 2, tr_no, causal, action)
	detail.noisy_belnap = u8(rc_no.belnap)
	detail.controls_ok = ok_cl && tr_cl.verdict == .Classical_Consistent && rc_cl.belnap == .True &&
		ok_no && tr_no.verdict == .Noisy_Classical_Consistent && rc_no.belnap == .Neither

	tr_lossy := qm.triage_context_system(&pm, true)
	rc_lossy, ok_lossy := qm.emit_quantum_mind_receipt(1, 2, tr_lossy, causal, action)
	detail.lossy_refused = tr_lossy.verdict == .Refused_Lossy_Summary && !ok_lossy && rc_lossy.identity == .Refused_Fail_Closed

	ri_p, ok_ip := qm.emit_quantum_mind_pair_tie_check(1, math.inf_f64(1), 2, 0.5, causal, 0, action)
	ri_n, ok_in := qm.emit_quantum_mind_pair_tie_check(1, math.inf_f64(-1), 2, 0.5, causal, 0, action)
	detail.inf_refused = !ok_ip && ri_p.identity == .Refused_Fail_Closed && !ok_in && ri_n.identity == .Refused_Fail_Closed

	// ── Donor v2 Organ I: Clifford Conjugation & Orbit Transport ──
	circuits := [4][]qm2.Clifford_Gate{
		{{.H, 0, 0}, {.S, 1, 0}},
		{{.CNOT, 0, 1}},
		{{.H, 0, 0}, {.CNOT, 0, 1}, {.S, 0, 0}, {.H, 1, 0}},
		{{.CZ, 0, 1}, {.S, 1, 0}, {.H, 0, 0}, {.CNOT, 1, 0}},
	}
	transported: [9]qm.Weyl_Pauli
	c2_ok: u8 = 0
	for c in circuits {
		qm2.transport_pauli_lift(pm_ops[:], c, transported[:])
		if qm.verify_pauli_lift(transported[:], pm.rows[:6], pm.rhs[:6]).ok { c2_ok += 1 }
	}
	detail.clifford_2q_ok = c2_ok

	st_sys, st_ops := qm.make_mermin_ghz_star_system()
	c3 := [5]qm2.Clifford_Gate{{.H, 0, 0}, {.CNOT, 0, 1}, {.S, 2, 0}, {.CZ, 1, 2}, {.CNOT, 2, 0}}
	tr3: [10]qm.Weyl_Pauli
	qm2.transport_pauli_lift(st_ops[:], c3[:], tr3[:])
	detail.clifford_3q_ok = 1 if qm.verify_pauli_lift(tr3[:], st_sys.rows[:5], st_sys.rhs[:5]).ok else 0

	// ── Donor v2 Organ II: Exact Aaronson-Gottesman Stabilizer Tableau ──
	rng: u64 = 0x2026_1221_dead_beef
	pm_ok_cnt: u8 = 0
	for trial in 0 ..< 25 {
		tab := qm2.tableau_init_zero(2) if (trial % 2 == 0) else qm2.tableau_prepare_bell_phi_plus()
		m0, _ := qm2.tableau_measure_pauli(&tab, pm_ops[0], &rng)
		m1, _ := qm2.tableau_measure_pauli(&tab, pm_ops[1], &rng)
		m2, d2 := qm2.tableau_measure_pauli(&tab, pm_ops[2], &rng)
		r0_x := (m0 ~ m1 ~ m2) & 1

		c0, _ := qm2.tableau_measure_pauli(&tab, pm_ops[2], &rng)
		c1, _ := qm2.tableau_measure_pauli(&tab, pm_ops[5], &rng)
		c2, dc2 := qm2.tableau_measure_pauli(&tab, pm_ops[8], &rng)
		c2_x := (c0 ~ c1 ~ c2) & 1
		if trial == 0 {
			detail.pm_row0_xor = r0_x
			detail.pm_col2_xor = c2_x
		}
		if d2 && r0_x == 0 && dc2 && c2_x == 1 { pm_ok_cnt += 1 }
	}
	detail.tab_pm_ok = pm_ok_cnt
	detail.tab_pm_trials = 25

	ghz_ops := [4]qm.Weyl_Pauli{
		qm.pauli_from_string("XXX"),
		qm.pauli_from_string("XYY"),
		qm.pauli_from_string("YXY"),
		qm.pauli_from_string("YYX"),
	}
	ghz_ok_cnt: u8 = 0
	for trial in 0 ..< 25 {
		gt := qm2.tableau_prepare_ghz3()
		o0, d0 := qm2.tableau_measure_pauli(&gt, ghz_ops[0], &rng)
		o1, d1 := qm2.tableau_measure_pauli(&gt, ghz_ops[1], &rng)
		o2, d2 := qm2.tableau_measure_pauli(&gt, ghz_ops[2], &rng)
		o3, d3 := qm2.tableau_measure_pauli(&gt, ghz_ops[3], &rng)
		gx := (o0 ~ o1 ~ o2 ~ o3) & 1
		if trial == 0 {
			detail.ghz_outcomes = [4]u8{o0, o1, o2, o3}
			detail.ghz_xor = gx
		}
		if d0 && d1 && d2 && d3 && o0 == 0 && o1 == 1 && o2 == 1 && o3 == 1 && gx == 1 {
			ghz_ok_cnt += 1
		}
	}
	detail.tab_ghz_ok = ghz_ok_cnt
	detail.tab_ghz_trials = 25

	// ── Donor v2 Organs IV & V: Betti-1 Obstruction Rank + Hybrid Surgical Partition ──
	rows12, rhs12 := qm2.make_coupled_12ctx_tapestry()
	b12, _ := qm2.obstruction_betti_rank(rows12[:], rhs12[:])
	rep := qm2.hybrid_surgical_partition(rows12[:], rhs12[:])
	detail.betti1_12ctx = b12
	detail.hybrid_comps = rep.n_components
	detail.hybrid_cl = rep.classical_count
	detail.hybrid_q = rep.quantum_islands
	detail.hybrid_scar = rep.super_quantum_scars
	detail.hybrid_splits = rep.total_hybrid_splits
	detail.pure_splits = rep.pure_split_cost
	detail.hybrid_ok = rep.all_resolved && rep.n_components == 3 && rep.classical_count == 1 && rep.quantum_islands == 1 &&
		rep.super_quantum_scars == 1 && rep.pure_split_cost == 2 && rep.total_hybrid_splits == 1 && b12 == 2

	detail.all_ok = detail.four_verdicts_ok && detail.controls_ok && detail.lossy_refused && detail.inf_refused &&
		detail.pm_lift_ok && detail.specker_nolift_ok && c2_ok == 4 && detail.clifford_3q_ok == 1 &&
		pm_ok_cnt == 25 && ghz_ok_cnt == 25 && detail.hybrid_ok

	flags: u32 = 0
	if ok_imp && tr_imp.verdict == .Impossible_Tapestry_Certified { flags |= EQM_FLAG_IMPOSS_OK }
	if ok_cau && tr_cau.verdict == .Causal_Disturbance_Or_Drift { flags |= EQM_FLAG_CAUSAL_OK }
	if ok_sig && tr_sig.verdict == .Observer_Disturbance_Signaling { flags |= EQM_FLAG_SIGNAL_OK }
	if ok_his && tr_his.verdict == .Hidden_History_Stratified { flags |= EQM_FLAG_HISTORY_OK }
	if detail.controls_ok { flags |= EQM_FLAG_CONTROLS_OK }
	if c2_ok == 4 && detail.clifford_3q_ok == 1 { flags |= EQM_FLAG_V2_CLIFF_OK }
	if pm_ok_cnt == 25 && ghz_ok_cnt == 25 { flags |= EQM_FLAG_V2_TAB_OK }
	if detail.hybrid_ok { flags |= EQM_FLAG_V2_HYBRID_OK }
	if detail.four_verdicts_ok { flags |= EQM_FLAG_ABI_RECEIPT }
	if detail.lossy_refused && detail.inf_refused { flags |= EQM_FLAG_REFUSAL_OK }

	mother = eqm_make_mother(flags)
	receipt = Eqm_Receipt_64{
		magic_ver         = EQM_MAGIC,
		belnap            = EQM_BELNAP_TRUE if detail.all_ok else EQM_BELNAP_FALSE,
		ocellus_kind      = u8(abi.Ocellus_Kind.Quantum_Mind),
		abi_receipt_ok    = 1 if detail.four_verdicts_ok else 0,
		refusal_ok        = 1 if (detail.lossy_refused && detail.inf_refused) else 0,
		v_imposs_verdict  = detail.imposs.verdict,
		v_imposs_belnap   = detail.imposs.belnap,
		v_causal_verdict  = detail.causal_drift.verdict,
		v_causal_belnap   = detail.causal_drift.belnap,
		v_signal_verdict  = detail.signaling.verdict,
		v_signal_belnap   = detail.signaling.belnap,
		v_history_verdict = detail.hidden_history.verdict,
		v_history_belnap  = detail.hidden_history.belnap,
		clifford_2q_ok    = detail.clifford_2q_ok,
		clifford_3q_ok    = detail.clifford_3q_ok,
		tab_pm_ok         = detail.tab_pm_ok,
		tab_ghz_ok        = detail.tab_ghz_ok,
		hybrid_comps      = detail.hybrid_comps,
		hybrid_splits     = u8(detail.hybrid_splits),
		pure_splits       = u8(detail.pure_splits),
		betti1_12ctx      = u8(detail.betti1_12ctx),
		pm_cf_dual_x1e6   = detail.pm_cf_dual_x1e6,
		pm_dual_mask      = tr_imp.dual_mask,
		lossy_refused     = 1 if detail.lossy_refused else 0,
		inf_refused       = 1 if detail.inf_refused else 0,
		classical_belnap  = detail.classical_belnap,
		noisy_belnap      = detail.noisy_belnap,
		abi_receipt_size  = u8(size_of(rc_imp)),
		specker_nolift_ok = 1 if detail.specker_nolift_ok else 0,
	}
	raw_r := ([^]u8)(&receipt)[:64]
	receipt.checksum_crc32 = eqm_crc32_bytes(raw_r[:48])

	state = Eqm_State_64{
		step_clk        = 12,
		wit_imposs      = detail.imposs.witness,
		wit_causal      = detail.causal_drift.witness,
		wit_signal      = detail.signaling.witness,
		wit_history     = detail.hidden_history.witness,
		flags           = flags,
		ghz_xor_det     = u32(detail.ghz_xor),
		pm_row0_xor_det = u32(detail.pm_row0_xor),
		pm_col2_xor_det = u32(detail.pm_col2_xor),
	}

	snap = [8]u64{
		detail.imposs.witness,
		detail.causal_drift.witness,
		detail.signaling.witness,
		detail.hidden_history.witness,
		tr_imp.dual_mask,
		u64(detail.imposs.belnap) | (u64(detail.causal_drift.belnap) << 8) | (u64(detail.signaling.belnap) << 16) | (u64(detail.hidden_history.belnap) << 24),
		u64(detail.clifford_2q_ok) | (u64(detail.clifford_3q_ok) << 8) | (u64(detail.tab_pm_ok) << 16) | (u64(detail.tab_ghz_ok) << 24),
		u64(detail.hybrid_splits) | (u64(detail.pure_splits) << 8) | (u64(detail.betti1_12ctx) << 16),
	}
	return
}

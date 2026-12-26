package eye_quantum_mind

import "core:math"
import "core:testing"
import abi "../../../orraea-eyes/ocellus_abi_v2"
import qm "../../../orraea-eyes/quantum_mind_ocellus/src"

@(test)
eqm_test_all_4_belnap_verdicts_and_v2 :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Eqm_Mother_64), 64)
	testing.expect_value(t, size_of(Eqm_Receipt_64), 64)
	testing.expect_value(t, size_of(Eqm_State_64), 64)
	testing.expect_value(t, size_of(abi.Ocellus_Receipt), 64)

	m, r, st, snap, d := eqm_run_tile()
	testing.expect(t, d.all_ok)
	testing.expect_value(t, m.ocellus_slots_added, u32(0))
	testing.expect_value(t, m.ocellus_kind, u8(10))
	testing.expect_value(t, m.abi_version, u32(0x0002_0500))
	testing.expect_value(t, r.belnap, EQM_BELNAP_TRUE)
	testing.expect_value(t, r.ocellus_kind, u8(abi.Ocellus_Kind.Quantum_Mind))

	// All 4 mandatory 64 B Belnap triage verdicts!
	testing.expect_value(t, d.imposs.verdict, u8(qm.Triage_Verdict.Impossible_Tapestry_Certified))
	testing.expect_value(t, d.imposs.belnap, u8(abi.Belnap_Val.Contested))
	testing.expect_value(t, d.causal_drift.verdict, u8(qm.Triage_Verdict.Causal_Disturbance_Or_Drift))
	testing.expect_value(t, d.causal_drift.belnap, u8(abi.Belnap_Val.False))
	testing.expect_value(t, d.signaling.verdict, u8(qm.Triage_Verdict.Observer_Disturbance_Signaling))
	testing.expect_value(t, d.signaling.belnap, u8(abi.Belnap_Val.False))
	testing.expect_value(t, d.hidden_history.verdict, u8(qm.Triage_Verdict.Hidden_History_Stratified))
	testing.expect_value(t, d.hidden_history.belnap, u8(abi.Belnap_Val.False))
	testing.expect(t, d.imposs.size_b == 64 && d.causal_drift.size_b == 64 && d.signaling.size_b == 64 && d.hidden_history.size_b == 64)

	// v2 Clifford + Stabilizer Tableau + Hybrid Partition
	testing.expect_value(t, d.clifford_2q_ok, u8(4))
	testing.expect_value(t, d.clifford_3q_ok, u8(1))
	testing.expect_value(t, d.tab_pm_ok, u8(25))
	testing.expect_value(t, d.tab_ghz_ok, u8(25))
	testing.expect(t, d.hybrid_ok)
	testing.expect_value(t, st.step_clk, u64(12))
	testing.expect(t, snap[0] != 0)
}

@(test)
eqm_test_refusals_and_controls :: proc(t: ^testing.T) {
	pm, _ := qm.make_peres_mermin_system()
	causal := abi.Causal_Stamp{source_epoch = 7, available_epoch = 7, origin_root = 0x55AA}
	action := abi.Probe_Action{probe_cost = 13, is_perturbing = false, consult_region_r = 0x3F}

	tr_lossy := qm.triage_context_system(&pm, true)
	testing.expect_value(t, tr_lossy.verdict, qm.Triage_Verdict.Refused_Lossy_Summary)
	r_lossy, ok_l := qm.emit_quantum_mind_receipt(1, 2, tr_lossy, causal, action)
	testing.expect(t, !ok_l && r_lossy.identity == .Refused_Fail_Closed)

	r_ip, ok_ip := qm.emit_quantum_mind_pair_tie_check(1, math.inf_f64(1), 2, 0.5, causal, 0, action)
	r_in, ok_in := qm.emit_quantum_mind_pair_tie_check(1, math.inf_f64(-1), 2, 0.5, causal, 0, action)
	testing.expect(t, !ok_ip && r_ip.identity == .Refused_Fail_Closed)
	testing.expect(t, !ok_in && r_in.identity == .Refused_Fail_Closed)

	stale := abi.Causal_Stamp{source_epoch = 99, available_epoch = 7, origin_root = 0x55AA}
	tr_imp := qm.triage_context_system(&pm)
	r_st, ok_s := qm.emit_quantum_mind_receipt(1, 2, tr_imp, stale, action)
	testing.expect(t, !ok_s && r_st.identity == .Refused_Fail_Closed)
}

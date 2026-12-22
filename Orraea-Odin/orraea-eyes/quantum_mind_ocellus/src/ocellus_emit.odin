package quantum_mind_ocellus

import abi "../../ocellus_abi_v2"

// ============================================================================
// Blade 6: ocellus_abi_v2 Dialect Emitter (.Quantum_Mind = 10).
// Emits 64-byte #align(64) Ocellus_Receipt with native +/-Inf/NaN guard,
// Belnap 4-valued verdicts, zero raw-handle tie-breaking (NB2-G1),
// and explicit Probe_Action / Causal_Stamp billing.
// ============================================================================

split_witness_hash_dual :: #force_inline proc "contextless" (dual_mask: u64, core_size: u8, verdict: Triage_Verdict) -> u64 {
	h := dual_mask ~ (u64(core_size) * 0x9e37_79b9_7f4a_7c15) ~ (u64(verdict) * 0xbf58_476d_1ce4_e5b9)
	h = (h ~ (h >> 30)) * 0xbf58_476d_1ce4_e5b9
	h = (h ~ (h >> 27)) * 0x94d0_49bb_1331_11eb
	h = h ~ (h >> 31)
	if h == 0 {
		h = 1
	}
	return h
}

emit_quantum_mind_receipt :: proc "contextless" (
	subject_a: u64,
	subject_b: u64,
	triage:    Triage_Result,
	causal:    abi.Causal_Stamp,
	action:    abi.Probe_Action,
) -> (abi.Ocellus_Receipt, bool) {
	switch triage.verdict {
	case .Impossible_Tapestry_Certified:
		wit := split_witness_hash_dual(triage.dual_mask, triage.core_size, triage.verdict)
		return abi.ocellus_make_receipt(
			.Quantum_Mind, subject_a, subject_b,
			triage.cf_emp_lo, 1.0, causal, wit,
			.Contested, .Confirmed_Distinct, .Iron_Exact, action,
			abi.OCELLUS_FLAG_IS_DERIVED,
		)
	case .Classical_Consistent:
		return abi.ocellus_make_receipt(
			.Quantum_Mind, subject_a, subject_b,
			0.0, 0.0, causal, 0,
			.True, .Confirmed_Tie, .Iron_Exact, action,
			abi.OCELLUS_FLAG_EXACT_ZERO,
		)
	case .Noisy_Classical_Consistent:
		return abi.ocellus_make_receipt(
			.Quantum_Mind, subject_a, subject_b,
			0.0, max(0.0, triage.cf_dual_lo), causal, 0,
			.Neither, .Unresolved_Identity, .Iron_Exact, action,
			abi.OCELLUS_FLAG_IS_PROVISIONAL,
		)
	case .Causal_Disturbance_Or_Drift, .Observer_Disturbance_Signaling, .Hidden_History_Stratified:
		wit := split_witness_hash_dual(triage.dual_mask, triage.core_size, triage.verdict)
		return abi.ocellus_make_receipt(
			.Quantum_Mind, subject_a, subject_b,
			0.0, 0.0, causal, wit,
			.False, .Confirmed_Distinct, .Iron_Exact, action,
			abi.OCELLUS_FLAG_IS_DERIVED,
		)
	case .Refused_Lossy_Summary, .Invalid_Input:
		return abi.ocellus_refused(.Quantum_Mind, subject_a, subject_b, causal.available_epoch, action), false
	}
	return abi.ocellus_refused(.Quantum_Mind, subject_a, subject_b, causal.available_epoch, action), false
}

emit_quantum_mind_pair_tie_check :: proc "contextless" (
	subject_a: u64,
	cf_a:      f64,
	subject_b: u64,
	cf_b:      f64,
	causal:    abi.Causal_Stamp,
	witness:   u64,
	action:    abi.Probe_Action,
) -> (abi.Ocellus_Receipt, bool) {
	return abi.ocellus_compare_pair_epistemic(
		.Quantum_Mind, subject_a, cf_a, cf_a, subject_b, cf_b, cf_b, causal, witness, action,
	)
}

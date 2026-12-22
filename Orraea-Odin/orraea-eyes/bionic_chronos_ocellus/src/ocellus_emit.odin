package bionic_chronos_ocellus

import abi "../../ocellus_abi_v2"
import cbwa "../../wave2_bedrock/cbwa-v2/src"

// ============================================================================
// Frozen ocellus_abi_v2 (.Bionic_Chronos = 7) 64-byte Receipt Emitter +
// cbwa-v2.5 Governance Gate + NB2-G1 S_256 Permutation Invariance.
// Lossless i64 -> f64 conversion lives STRICTLY here at the emit boundary!
// ============================================================================

Chronos_Gate_Summary :: struct {
	contingent_sandbox_allowed: bool,
	contingent_commit_blocked:  bool,
	proven_commit_allowed:      bool,
	secret_blocked:             bool,
	exceeded_blocked:           bool,
}

evaluate_cbwa_chronos_gate :: proc() -> Chronos_Gate_Summary {
	mission_cap := cbwa.Irreversibility_Radius{undo_cost = 100, undo_window_ticks = 100}
	sandbox_cap := cbwa.Irreversibility_Radius{undo_cost = 5, undo_window_ticks = 50}
	big_r       := cbwa.Irreversibility_Radius{undo_cost = 500, undo_window_ticks = 100}
	empty_probe := cbwa.Probe_Plan{}
	epi := cbwa.RADIUS_EPISTEMIC
	return Chronos_Gate_Summary{
		contingent_sandbox_allowed = cbwa.authorize_with_radius(.Auth_Contingent, epi, mission_cap, sandbox_cap, empty_probe, false).decision == .Allow_Sandbox_Probe,
		contingent_commit_blocked  = cbwa.authorize_with_radius(.Auth_Contingent, big_r, mission_cap, sandbox_cap, empty_probe, false).decision == .Hold_Require_Probe_Or_Escrow,
		proven_commit_allowed      = cbwa.authorize_with_radius(.Auth_Proven, epi, mission_cap, sandbox_cap, empty_probe, false).decision == .Allow_Committed,
		secret_blocked             = cbwa.authorize_with_radius(.Auth_Proven, epi, mission_cap, sandbox_cap, empty_probe, true).decision == .Refuse_Secret_Disclosure,
		exceeded_blocked           = cbwa.authorize_with_radius(.Auth_Proven, big_r, mission_cap, sandbox_cap, empty_probe, false).decision == .Refuse_Irreversibility_Exceeded,
	}
}

// Convert Chronos_Motion_32 to frozen 64 B #align(64) Ocellus_Receipt (.Bionic_Chronos = 7).
// Enforces bound_lo <= bound_hi (point interval on tau_q8 or ttc_ticks).
emit_chronos_receipt :: proc "contextless" (
	subject_a: u64,
	subject_b: u64,
	motion:    ^Chronos_Motion_32,
	causal:    abi.Causal_Stamp,
	action:    abi.Probe_Action,
) -> (abi.Ocellus_Receipt, bool) {
	val_i := i64(motion.ttc_ticks) if motion.motion_kind == MOTION_LOOMING else i64(motion.tau_q8)
	val_f := f64(val_i)
	wit := motion.epoch_digest if motion.epoch_digest != 0 else u64(1)

	switch motion.belnap {
	case BELNAP_TRUE:
		return abi.ocellus_make_receipt(
			.Bionic_Chronos, subject_a, subject_b,
			val_f, val_f,
			causal, wit, .True, .Confirmed_Distinct, .Iron_Exact, action,
			abi.OCELLUS_FLAG_IS_DERIVED,
		)
	case BELNAP_FALSE:
		return abi.ocellus_make_receipt(
			.Bionic_Chronos, subject_a, subject_b,
			val_f, val_f,
			causal, wit, .False, .Confirmed_Distinct, .Iron_Exact, action,
			abi.OCELLUS_FLAG_SLIP_QUARANTINED,
		)
	case BELNAP_CONTESTED:
		return abi.ocellus_make_receipt(
			.Bionic_Chronos, subject_a, subject_b,
			val_f, val_f,
			causal, wit, .Contested, .Confirmed_Distinct, .Iron_Exact, action,
			abi.OCELLUS_FLAG_SLIP_QUARANTINED,
		)
	case:
		return abi.ocellus_make_receipt(
			.Bionic_Chronos, subject_a, subject_b,
			0.0, 0.0,
			causal, 0, .Neither, .Unresolved_Identity, .Iron_Exact, action,
			abi.OCELLUS_FLAG_IS_PROVISIONAL | abi.OCELLUS_FLAG_EXACT_ZERO,
		)
	}
}

emit_chronos_pair_tie_check :: proc "contextless" (
	subject_a: u64,
	val_a:     f64,
	subject_b: u64,
	val_b:     f64,
	causal:    abi.Causal_Stamp,
	witness:   u64,
	action:    abi.Probe_Action,
) -> (abi.Ocellus_Receipt, bool) {
	return abi.ocellus_compare_pair_epistemic(
		.Bionic_Chronos, subject_a, val_a, val_a, subject_b, val_b, val_b, causal, witness, action,
	)
}

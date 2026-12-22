package copy_wheel_ocellus

import abi "../../ocellus_abi_v2"
import cbwa "../../wave2_bedrock/cbwa-v2/src"

// ============================================================================
// Blade 6: cbwa-v2.5 Counter-Policy Gating & ocellus_abi_v2 Dialect Emitter
// (.Bionic_Penumbra = 8, built-in +/-Inf guard, NB2-G1 S_256 invariance).
// ============================================================================

cw_witness_hash :: #force_inline proc "contextless" (a, b, c: u64) -> u64 {
	h := a ~ (b * 0x9e37_79b9_7f4a_7c15) ~ (c * 0xbf58_476d_1ce4_e5b9)
	h = (h ~ (h >> 30)) * 0xbf58_476d_1ce4_e5b9
	h = (h ~ (h >> 27)) * 0x94d0_49bb_1331_11eb
	h = h ~ (h >> 31)
	if h == 0 {
		h = 1
	}
	return h
}

Counter_Gate_Summary :: struct {
	acquiring_sandbox_allowed:  bool,
	acquiring_commit_blocked:   bool,
	locked_commit_allowed:      bool,
	locked_secret_blocked:      bool,
	locked_exceeded_blocked:    bool,
}

// Gates counter-policy execution strictly through lifted cbwa-v2.5 Irreversibility_Radius:
//   - Acquiring / feint-shaken states stay Auth_Contingent (reversible RADIUS_EPISTEMIC probes only).
//   - Locked confirmed states request mission radius, still blocked by secret_blocked or exceeded cap.
evaluate_cbwa_counter_gate :: proc () -> Counter_Gate_Summary {
	mission_cap := cbwa.Irreversibility_Radius{undo_cost = 100, undo_window_ticks = 100, escaped_microbits_lower = 0, escaped_microbits_upper = 0}
	sandbox_cap := cbwa.Irreversibility_Radius{undo_cost = 5, undo_window_ticks = 50, escaped_microbits_lower = 0, escaped_microbits_upper = 0}
	big_r       := cbwa.Irreversibility_Radius{undo_cost = 500, undo_window_ticks = 100, escaped_microbits_lower = 0, escaped_microbits_upper = 0}
	empty_probe := cbwa.Probe_Plan{}

	epi := cbwa.RADIUS_EPISTEMIC
	return Counter_Gate_Summary{
		acquiring_sandbox_allowed = cbwa.authorize_with_radius(.Auth_Contingent, epi, mission_cap, sandbox_cap, empty_probe, false).decision == .Allow_Sandbox_Probe,
		acquiring_commit_blocked  = cbwa.authorize_with_radius(.Auth_Contingent, big_r, mission_cap, sandbox_cap, empty_probe, false).decision == .Hold_Require_Probe_Or_Escrow,
		locked_commit_allowed     = cbwa.authorize_with_radius(.Auth_Proven, epi, mission_cap, sandbox_cap, empty_probe, false).decision == .Allow_Committed,
		locked_secret_blocked     = cbwa.authorize_with_radius(.Auth_Proven, epi, mission_cap, sandbox_cap, empty_probe, true).decision == .Refuse_Secret_Disclosure,
		locked_exceeded_blocked   = cbwa.authorize_with_radius(.Auth_Proven, big_r, mission_cap, sandbox_cap, empty_probe, false).decision == .Refuse_Irreversibility_Exceeded,
	}
}

emit_copy_wheel_receipt :: proc "contextless" (
	subject_a: u64,
	subject_b: u64,
	verdict:   Copy_Wheel_Verdict,
	degree:    u8,
	k_confirm: u8,
	causal:    abi.Causal_Stamp,
	action:    abi.Probe_Action,
) -> (abi.Ocellus_Receipt, bool) {
	switch verdict {
	case .Playbook_Locked_Fp, .Playbook_Locked_Rational, .Playbook_Locked_Mealy, .Playbook_Locked_Spectral, .Playbook_Recalled_Grimoire:
		wit := cw_witness_hash(u64(verdict), u64(degree), u64(k_confirm) | (subject_a & 0))
		return abi.ocellus_make_receipt(
			.Bionic_Penumbra, subject_a, subject_b,
			f64(degree), f64(degree),
			causal, wit, .True, .Confirmed_Distinct, .Iron_Exact, action,
			abi.OCELLUS_FLAG_IS_DERIVED,
		)
	case .Playbook_Feint_Detected:
		wit := cw_witness_hash(u64(verdict), u64(degree) + 1, u64(k_confirm) + 7)
		return abi.ocellus_make_receipt(
			.Bionic_Penumbra, subject_a, subject_b,
			f64(degree), f64(degree),
			causal, wit, .Contested, .Confirmed_Distinct, .Iron_Exact, action,
			abi.OCELLUS_FLAG_SLIP_QUARANTINED,
		)
	case .Playbook_Acquiring, .Unresolved_Suffix_Separated:
		return abi.ocellus_make_receipt(
			.Bionic_Penumbra, subject_a, subject_b,
			0.0, f64(degree),
			causal, 0, .Neither, .Unresolved_Identity, .Iron_Exact, action,
			abi.OCELLUS_FLAG_IS_PROVISIONAL,
		)
	case .Stochastic_Or_High_Rank:
		return abi.ocellus_refused(.Bionic_Penumbra, subject_a, subject_b, causal.available_epoch, action), false
	}
	return abi.ocellus_refused(.Bionic_Penumbra, subject_a, subject_b, causal.available_epoch, action), false
}

emit_copy_wheel_pair_tie_check :: proc "contextless" (
	subject_a: u64,
	val_a:     f64,
	subject_b: u64,
	val_b:     f64,
	causal:    abi.Causal_Stamp,
	witness:   u64,
	action:    abi.Probe_Action,
) -> (abi.Ocellus_Receipt, bool) {
	return abi.ocellus_compare_pair_epistemic(
		.Bionic_Penumbra, subject_a, val_a, val_a, subject_b, val_b, val_b, causal, witness, action,
	)
}

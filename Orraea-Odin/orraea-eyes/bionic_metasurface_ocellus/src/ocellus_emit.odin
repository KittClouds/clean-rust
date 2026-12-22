package bionic_metasurface_ocellus

import abi "../../ocellus_abi_v2"

// ============================================================================
// Blade 6 (Part B): ocellus_abi_v2 Dialect Emitter (.Bionic_Metasurface = 9).
// Emits 64-byte #align(64) Ocellus_Receipt with native +/-Inf/NaN guard,
// Belnap 4-valued verdicts, zero raw-handle tie-breaking (NB2-G1),
// and explicit Probe_Action / Causal_Stamp billing.
// ============================================================================

bm_witness_hash :: #force_inline proc "contextless" (a, b: u64, tag: u64) -> u64 {
	h := a ~ (b * 0x9e37_79b9_7f4a_7c15) ~ (tag * 0xbf58_476d_1ce4_e5b9)
	h = (h ~ (h >> 30)) * 0xbf58_476d_1ce4_e5b9
	h = (h ~ (h >> 27)) * 0x94d0_49bb_1331_11eb
	h = h ~ (h >> 31)
	if h == 0 {
		h = 1
	}
	return h
}

emit_metasurface_receipt :: proc "contextless" (
	subject_a: u64,
	subject_b: u64,
	ap:        ^Compiled_Aperture,
	baptism:   Baptism_State,
	causal:    abi.Causal_Stamp,
	action:    abi.Probe_Action,
) -> (abi.Ocellus_Receipt, bool) {
	if ap == nil || ap.status == .Invalid_Input {
		return abi.ocellus_refused(.Bionic_Metasurface, subject_a, subject_b, causal.available_epoch, action), false
	}
	if ap.status == .Aperture_Infeasible_Dead_Blindspot || ap.status == .Capacity_Exceeded {
		return abi.ocellus_refused(.Bionic_Metasurface, subject_a, subject_b, causal.available_epoch, action), false
	}
	// Map baptism state honestly to Belnap 4-valued lattice (Auth_Contingent stays provisional).
	belnap := abi.Belnap_Val.Neither
	flags := abi.OCELLUS_FLAG_IS_DERIVED
	switch baptism {
	case .Unbaptized_Contingent:
		belnap = .Neither
		flags |= abi.OCELLUS_FLAG_IS_PROVISIONAL
	case .Chirality_Locked:
		belnap = .True
	case .Quarantined_Mirage:
		belnap = .Contested
		flags |= abi.OCELLUS_FLAG_SLIP_QUARANTINED
	}
	wit := bm_witness_hash(ap.rows[0].pos_mask, ap.rows[0].neg_mask, u64(ap.n_rows) | (ap.dead_halo << 8))
	return abi.ocellus_make_receipt(
		.Bionic_Metasurface, subject_a, subject_b,
		f64(ap.n_rows), f64(ap.n_channels),
		causal, wit, belnap, .Confirmed_Distinct, .Iron_Exact, action, flags,
	)
}

emit_metasurface_pair_tie_check :: proc "contextless" (
	subject_a: u64,
	val_a:     f64,
	subject_b: u64,
	val_b:     f64,
	causal:    abi.Causal_Stamp,
	witness:   u64,
	action:    abi.Probe_Action,
) -> (abi.Ocellus_Receipt, bool) {
	return abi.ocellus_compare_pair_epistemic(
		.Bionic_Metasurface, subject_a, val_a, val_a, subject_b, val_b, val_b, causal, witness, action,
	)
}

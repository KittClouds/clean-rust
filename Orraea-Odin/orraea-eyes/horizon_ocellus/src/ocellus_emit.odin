package horizon_ocellus

import ar "../../eye_arith"
import abi "../../ocellus_abi"

// ============================================================================
// Spider-Eye Boundary Emitter for Eye II (.Horizon_Scale)
// Enforces:
// - Strict Camp 5 First Light intake: rejects NaN, +/-Inf, inverted intervals.
//   (Note: ocellus_abi.ocellus_make_receipt rejects NaN/inverted only, NOT Inf,
//    so horizon_ocellus explicitly checks ar.f64_is_finite_bits first!)
// - Causal_Stamp firewall (source_epoch <= available_epoch).
// - Explicit physical probe_cost billing (Law 3).
// - Belnap 4-valued contradiction join (contradictory scale readings -> .Contested).
// - NB2-G1 handle permutation & epoch reuse invariance (no raw-handle tie-breaking).
// ============================================================================

@(private="file")
emit_checked :: proc "contextless" (
	subject_a:          u64,
	subject_b:          u64,
	lo, hi:             f64,
	causal:             abi.Causal_Stamp,
	split_witness_hash: u64,
	belnap:             abi.Belnap_Val,
	identity:           abi.Identity_Status,
	gear:               abi.Ocellus_Gear,
	action:             abi.Probe_Action,
	extra_flags:        u32,
) -> (abi.Ocellus_Receipt, bool) {
	// Strict finite-bound intake (rejects NaN AND +/-Inf AND inverted intervals).
	if !ar.f64_is_finite_bits(lo) || !ar.f64_is_finite_bits(hi) || lo > hi {
		return abi.ocellus_refused(.Horizon_Scale, subject_a, subject_b, causal.available_epoch, action, extra_flags), false
	}
	if causal.source_epoch > causal.available_epoch {
		return abi.ocellus_refused(.Horizon_Scale, subject_a, subject_b, causal.available_epoch, action, extra_flags), false
	}
	return abi.ocellus_make_receipt(
		.Horizon_Scale,
		subject_a,
		subject_b,
		lo,
		hi,
		causal,
		split_witness_hash,
		belnap,
		identity,
		gear,
		action,
		extra_flags,
	)
}

emit_saturation_receipt :: proc "contextless" (
	subject_a:      u64,
	sat:            Saturation_Ceiling,
	causal:         abi.Causal_Stamp,
	consult_region: u32,
) -> (abi.Ocellus_Receipt, bool) {
	action := abi.Probe_Action{
		probe_cost       = sat.probe_cost,
		is_perturbing    = false,
		consult_region_r = consult_region,
	}
	if sat.verdict != .Certified || sat.err != .None {
		return abi.ocellus_refused(.Horizon_Scale, subject_a, 0, causal.available_epoch, action, sat.flags), false
	}
	return emit_checked(
		subject_a, 0,
		sat.h_lo, sat.h_hi,
		causal, 0,
		sat.belnap, .Unresolved_Identity, .Iron_Exact,
		action, sat.flags | abi.OCELLUS_FLAG_IS_DERIVED,
	)
}

emit_ladder_pin_receipt :: proc "contextless" (
	subject_a:      u64,
	pin:            Ladder_Pin,
	causal:         abi.Causal_Stamp,
	consult_region: u32,
) -> (abi.Ocellus_Receipt, bool) {
	action := abi.Probe_Action{
		probe_cost       = pin.probe_cost,
		is_perturbing    = false,
		consult_region_r = consult_region,
	}
	if pin.verdict == .Refused || pin.err != .None {
		return abi.ocellus_refused(.Horizon_Scale, subject_a, 0, causal.available_epoch, action, pin.flags), false
	}
	lo := pin.rate_k if pin.verdict == .Certified else pin.query_lo
	hi := pin.rate_k if pin.verdict == .Certified else pin.query_hi
	// Certified pin records exact rung value k*; unresolved straddle records [query_lo, query_hi].
	return emit_checked(
		subject_a, 0,
		lo, hi,
		causal, 0,
		pin.belnap, pin.identity, .Iron_Exact,
		action, pin.flags | abi.OCELLUS_FLAG_IS_DERIVED,
	)
}

emit_bit_audit_receipt :: proc "contextless" (
	subject_a:      u64,
	audit:          Bit_Audit,
	causal:         abi.Causal_Stamp,
	consult_region: u32,
) -> (abi.Ocellus_Receipt, bool) {
	action := abi.Probe_Action{
		probe_cost       = audit.probe_cost,
		is_perturbing    = false,
		consult_region_r = consult_region,
	}
	if audit.verdict == .Refused || audit.err != .None {
		return abi.ocellus_refused(.Horizon_Scale, subject_a, 0, causal.available_epoch, action), false
	}
	// Certified admissible -> True; bit-starved -> False with exact deficit encoded in [deficit, deficit];
	// boundary-overlapping entropy audit -> Neither / Unresolved_Identity.
	if audit.verdict == .Bit_Starved {
		d_iv := iv_from_u64(audit.bit_deficit)
		return emit_checked(
			subject_a, 0,
			d_iv.lo, d_iv.hi,
			causal, 0,
			.False, .Unresolved_Identity, .Iron_Exact,
			action, abi.OCELLUS_FLAG_IS_DERIVED,
		)
	}
	if audit.verdict == .Unresolved {
		return emit_checked(
			subject_a, 0,
			audit.log_m_lo, audit.log_m_hi,
			causal, 0,
			.Neither, .Unresolved_Identity, .Iron_Exact,
			action, abi.OCELLUS_FLAG_IS_DERIVED,
		)
	}
	return emit_checked(
		subject_a, 0,
		0.0, 0.0,
		causal, 0,
		.True, .Unresolved_Identity, .Iron_Exact,
		action, abi.OCELLUS_FLAG_IS_DERIVED | abi.OCELLUS_FLAG_EXACT_ZERO,
	)
}

emit_ood_receipt :: proc "contextless" (
	subject_a:      u64,
	calib:          OOD_Calib,
	causal:         abi.Causal_Stamp,
	consult_region: u32,
) -> (abi.Ocellus_Receipt, bool) {
	action := abi.Probe_Action{
		probe_cost       = calib.probe_cost,
		is_perturbing    = false,
		consult_region_r = consult_region,
	}
	if calib.verdict == .Refused || calib.err != .None {
		return abi.ocellus_refused(.Horizon_Scale, subject_a, 0, causal.available_epoch, action), false
	}
	return emit_checked(
		subject_a, 0,
		calib.beta_q_lo, calib.beta_q_hi,
		causal, 0,
		calib.belnap, calib.identity, .Razor_Conformal,
		action, abi.OCELLUS_FLAG_IS_DERIVED,
	)
}

// NB2-G1 permutation-invariant pair comparison over two Horizon scale intervals.
emit_pair_scale_receipt :: proc "contextless" (
	subject_a:          u64,
	a:                  Interval_F64,
	subject_b:          u64,
	b:                  Interval_F64,
	causal:             abi.Causal_Stamp,
	split_witness_hash: u64,
	probe_cost:         u32,
	consult_region:     u32,
) -> (abi.Ocellus_Receipt, bool) {
	action := abi.Probe_Action{
		probe_cost       = probe_cost,
		is_perturbing    = false,
		consult_region_r = consult_region,
	}
	if !ar.f64_is_finite_bits(a.lo) || !ar.f64_is_finite_bits(a.hi) ||
	   !ar.f64_is_finite_bits(b.lo) || !ar.f64_is_finite_bits(b.hi) ||
	   a.lo > a.hi || b.lo > b.hi {
		return abi.ocellus_refused(.Horizon_Scale, subject_a, subject_b, causal.available_epoch, action), false
	}
	return abi.ocellus_compare_pair_epistemic(
		.Horizon_Scale,
		subject_a, a.lo, a.hi,
		subject_b, b.lo, b.hi,
		causal,
		split_witness_hash,
		action,
	)
}

// Belnap 4-valued join for two Horizon receipts (True ⊔ False = Contested).
join_horizon_verdicts :: proc "contextless" (r1, r2: abi.Ocellus_Receipt) -> abi.Belnap_Val {
	return abi.belnap_join(r1.belnap, r2.belnap)
}

// Contradictory scale-ladder join: two certified pins claiming different rungs -> .Contested!
emit_ladder_contradiction_join :: proc "contextless" (
	subject_a:      u64,
	p1, p2:         Ladder_Pin,
	causal:         abi.Causal_Stamp,
	consult_region: u32,
) -> (abi.Ocellus_Receipt, bool) {
	cost := p1.probe_cost + p2.probe_cost + COST_JOIN_CHECK
	action := abi.Probe_Action{
		probe_cost       = cost,
		is_perturbing    = false,
		consult_region_r = consult_region,
	}
	if p1.verdict == .Refused || p2.verdict == .Refused || p1.err != .None || p2.err != .None {
		return abi.ocellus_refused(.Horizon_Scale, subject_a, 0, causal.available_epoch, action), false
	}
	joined := abi.belnap_join(p1.belnap, p2.belnap)
	if p1.verdict == .Certified && p2.verdict == .Certified && p1.level_k != p2.level_k {
		// Direct contradiction between two certified scale pins -> absorbing .Contested!
		lo := min(p1.rate_k, p2.rate_k)
		hi := max(p1.rate_k, p2.rate_k)
		return emit_checked(
			subject_a, 0,
			lo, hi,
			causal, 0,
			.Contested, .Refused_Fail_Closed, .Iron_Exact,
			action, abi.OCELLUS_FLAG_SLIP_QUARANTINED | abi.OCELLUS_FLAG_IS_DERIVED,
		)
	}
	lo := min(p1.query_lo, p2.query_lo)
	hi := max(p1.query_hi, p2.query_hi)
	if p1.verdict == .Certified && p2.verdict == .Certified {
		lo = p1.rate_k
		hi = p1.rate_k
	}
	return emit_checked(
		subject_a, 0,
		lo, hi,
		causal, 0,
		joined, .Unresolved_Identity, .Iron_Exact,
		action, abi.OCELLUS_FLAG_IS_DERIVED,
	)
}

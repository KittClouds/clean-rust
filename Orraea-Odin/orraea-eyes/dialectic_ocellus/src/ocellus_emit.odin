package dialectic_ocellus

import ar "../../eye_arith"
import abi "../../ocellus_abi"

// ============================================================================
// Blade 6b · Native Spider Dialect Emitter (.Dialectic = 4)
// Layered strict +-Inf + NaN + inverted-interval guard (since ocellus_abi stays frozen).
// Emits 64 B Ocellus_Receipt with billed probe_cost, Causal_Stamp firewall,
// Belnap 4-valued join, Confirmed_Tie (zero raw-handle tie-breaking), and NB2-G1.
// ============================================================================

emit_dialectic_receipt :: proc "contextless" (
	subject_a:          u64,
	subject_b:          u64,
	bound_lo:           f64,
	bound_hi:           f64,
	causal:             abi.Causal_Stamp,
	split_witness_hash: u64,
	belnap:             abi.Belnap_Val,
	identity:           abi.Identity_Status,
	probe_cost:         u32,
	consult_region:     u32,
	extra_flags:        u32 = abi.OCELLUS_FLAG_NONE,
) -> (abi.Ocellus_Receipt, bool) {
	action := abi.Probe_Action{
		probe_cost       = probe_cost,
		is_perturbing    = false,
		consult_region_r = consult_region,
	}
	// Layered Camp 5 First Light strict finite-bound guard (+-Inf rejected, not just NaN!).
	if !ar.f64_is_finite_bits(bound_lo) || !ar.f64_is_finite_bits(bound_hi) || bound_lo > bound_hi {
		return abi.ocellus_refused(.Dialectic, subject_a, subject_b, causal.available_epoch, action, extra_flags), false
	}
	return abi.ocellus_make_receipt(
		.Dialectic,
		subject_a,
		subject_b,
		bound_lo,
		bound_hi,
		causal,
		split_witness_hash,
		belnap,
		identity,
		.Iron_Exact,
		action,
		extra_flags | abi.OCELLUS_FLAG_IS_DERIVED,
	)
}

emit_dialectic_pair_receipt :: proc "contextless" (
	subject_a:          u64,
	lo_a, hi_a:         f64,
	subject_b:          u64,
	lo_b, hi_b:         f64,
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
	if !ar.f64_is_finite_bits(lo_a) || !ar.f64_is_finite_bits(hi_a) ||
	   !ar.f64_is_finite_bits(lo_b) || !ar.f64_is_finite_bits(hi_b) ||
	   lo_a > hi_a || lo_b > hi_b {
		return abi.ocellus_refused(.Dialectic, subject_a, subject_b, causal.available_epoch, action), false
	}
	return abi.ocellus_compare_pair_epistemic(
		.Dialectic,
		subject_a, lo_a, hi_a,
		subject_b, lo_b, hi_b,
		causal,
		split_witness_hash,
		action,
	)
}

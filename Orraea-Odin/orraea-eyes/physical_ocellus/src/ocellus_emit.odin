package physical_ocellus

import ar "../../eye_arith"
import abi "../../ocellus_abi"

// ============================================================================
// Blade 6b · Native Spider Dialect Emitter (.Physical_Page = 6)
// Layered strict +-Inf + NaN + inverted-interval guard (ocellus_abi stays frozen).
// Bills physical probe_cost (bytes_read + hash_ops) honestly.
// ============================================================================

emit_physical_receipt :: proc "contextless" (
	subject_a:          u64,
	subject_b:          u64,
	bound_lo:           f64,
	bound_hi:           f64,
	causal:             abi.Causal_Stamp,
	split_witness_hash: u64,
	belnap:             abi.Belnap_Val,
	identity:           abi.Identity_Status,
	bytes_read:         u32,
	hash_ops:           u32,
	consult_region:     u32,
	extra_flags:        u32 = abi.OCELLUS_FLAG_NONE,
) -> (abi.Ocellus_Receipt, bool) {
	action := abi.Probe_Action{
		probe_cost       = bytes_read + hash_ops,
		is_perturbing    = false,
		consult_region_r = consult_region,
	}
	if !ar.f64_is_finite_bits(bound_lo) || !ar.f64_is_finite_bits(bound_hi) || bound_lo > bound_hi {
		return abi.ocellus_refused(.Physical_Page, subject_a, subject_b, causal.available_epoch, action, extra_flags), false
	}
	return abi.ocellus_make_receipt(
		.Physical_Page,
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

emit_physical_pair_receipt :: proc "contextless" (
	subject_a:          u64,
	lo_a, hi_a:         f64,
	subject_b:          u64,
	lo_b, hi_b:         f64,
	causal:             abi.Causal_Stamp,
	split_witness_hash: u64,
	bytes_read:         u32,
	hash_ops:           u32,
	consult_region:     u32,
) -> (abi.Ocellus_Receipt, bool) {
	action := abi.Probe_Action{
		probe_cost       = bytes_read + hash_ops,
		is_perturbing    = false,
		consult_region_r = consult_region,
	}
	if !ar.f64_is_finite_bits(lo_a) || !ar.f64_is_finite_bits(hi_a) ||
	   !ar.f64_is_finite_bits(lo_b) || !ar.f64_is_finite_bits(hi_b) ||
	   lo_a > hi_a || lo_b > hi_b {
		return abi.ocellus_refused(.Physical_Page, subject_a, subject_b, causal.available_epoch, action), false
	}
	return abi.ocellus_compare_pair_epistemic(
		.Physical_Page,
		subject_a, lo_a, hi_a,
		subject_b, lo_b, hi_b,
		causal,
		split_witness_hash,
		action,
	)
}

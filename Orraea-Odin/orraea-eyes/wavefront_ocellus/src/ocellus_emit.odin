package wavefront_ocellus

import "core:math"
import abi "../../ocellus_abi"

// Strict Camp 5 First Light finite-bound intake check (rejects NaN, +/-Inf, and inverted bounds).
is_valid_finite_interval :: #force_inline proc "contextless" (lo, hi: f64) -> bool {
	if math.is_nan(lo) || math.is_nan(hi) { return false }
	if math.is_inf(lo, 0) || math.is_inf(hi, 0) { return false }
	return lo <= hi
}

// Emits a 64-byte Ocellus_Receipt (.Wavefront_Art) for a single OSA match reading.
wavefront_emit_match_receipt :: proc "contextless" (
	subject_a:          u64,
	bound_lo:           f64,
	bound_hi:           f64,
	causal:             abi.Causal_Stamp,
	it:                 ^Wavefront_Iter,
	extra_flags:        u32 = abi.OCELLUS_FLAG_NONE,
) -> (abi.Ocellus_Receipt, bool) {
	cost := wavefront_probe_cost(it)
	action := abi.Probe_Action{
		probe_cost       = cost,
		is_perturbing    = false,
		consult_region_r = it.consult_mask,
	}
	if it.status == .Refused_Acl {
		return abi.ocellus_refused(.Wavefront_Art, subject_a, 0, causal.available_epoch, action, extra_flags), false
	}
	if !is_valid_finite_interval(bound_lo, bound_hi) {
		return abi.ocellus_refused(.Wavefront_Art, subject_a, 0, causal.available_epoch, action, extra_flags), false
	}
	flags := extra_flags | abi.OCELLUS_FLAG_IS_DERIVED
	if it.status != .Complete {
		flags |= abi.OCELLUS_FLAG_IS_PROVISIONAL
	}
	return abi.ocellus_make_receipt(
		.Wavefront_Art,
		subject_a,
		0,
		bound_lo,
		bound_hi,
		causal,
		0,
		.True,
		.Unresolved_Identity,
		.Iron_Exact,
		action,
		flags,
	)
}

// Epistemic pairwise comparison of two OSA match distances WITHOUT raw-handle tie-breaking.
// Equal OSA distances yield .Confirmed_Tie (.True, exact zero). Distinct distances require an
// explicit non-zero Split_Witness digest to become .Confirmed_Distinct.
wavefront_compare_matches_epistemic :: proc "contextless" (
	subject_a:          u64,
	dist_lo_a, dist_hi_a: f64,
	subject_b:          u64,
	dist_lo_b, dist_hi_b: f64,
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
	if !is_valid_finite_interval(dist_lo_a, dist_hi_a) || !is_valid_finite_interval(dist_lo_b, dist_hi_b) {
		return abi.ocellus_refused(.Wavefront_Art, subject_a, subject_b, causal.available_epoch, action), false
	}
	return abi.ocellus_compare_pair_epistemic(
		.Wavefront_Art,
		subject_a, dist_lo_a, dist_hi_a,
		subject_b, dist_lo_b, dist_hi_b,
		causal,
		split_witness_hash,
		action,
	)
}

// Belnap 4-valued knowledge join (True ⊔ False = Contested, absorbing).
wavefront_join_belnap :: #force_inline proc "contextless" (r1, r2: abi.Ocellus_Receipt) -> abi.Belnap_Val {
	return abi.belnap_join(r1.belnap, r2.belnap)
}

wavefront_emit_contested_receipt :: proc "contextless" (
	subject_a:       u64,
	available_epoch: u64,
	probe_cost:      u32,
	consult_region:  u32,
) -> abi.Ocellus_Receipt {
	action := abi.Probe_Action{
		probe_cost       = probe_cost,
		is_perturbing    = false,
		consult_region_r = consult_region,
	}
	r := abi.ocellus_refused(.Wavefront_Art, subject_a, 0, available_epoch, action)
	r.belnap = .Contested
	return r
}

wavefront_emit_refused_receipt :: proc "contextless" (
	subject_a:       u64,
	available_epoch: u64,
	probe_cost:      u32,
	consult_region:  u32,
) -> abi.Ocellus_Receipt {
	action := abi.Probe_Action{
		probe_cost       = probe_cost,
		is_perturbing    = false,
		consult_region_r = consult_region,
	}
	return abi.ocellus_refused(.Wavefront_Art, subject_a, 0, available_epoch, action)
}

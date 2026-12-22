package folded_ocellus_v2

import ar "../../eye_arith"
import abi "../../ocellus_abi"

// Blade 4 · Native Spider Dialect Emitter (uses compact 64 B Two_Speed_Score helpers).

score_enclosure_f64 :: proc "contextless" (s: Two_Speed_Score) -> (lo, hi: f64) {
	if score_is_escalated(s) && score_exact_bits_ok(s) {
		f := transmute(f32)s.delivered_f32
		return f64(f), f64(f)
	}
	if score_exact_bits_ok(s) && s.dd_lo == 0.0 {
		return s.dd_hi, s.dd_hi
	}
	err_eft := ar.f64_next_up(f64(max(int(s.dim), 1)) * DD_ERR_FACTOR * s.abs_sum)
	pad := ar.f64_next_up(err_eft + abs(s.dd_lo)*POW2_NEG_52)
	lo = ar.f64_next_down(s.dd_hi + ar.f64_next_down(s.dd_lo - pad))
	hi = ar.f64_next_up(s.dd_hi + ar.f64_next_up(s.dd_lo + pad))
	return lo, hi
}

emit_unary_receipt :: proc "contextless" (
	subject_a:      u64,
	score:          Two_Speed_Score,
	causal:         abi.Causal_Stamp,
	consult_region: u32,
	q_check:        []u32 = nil,
	x_check:        []u32 = nil,
	extra_flags:    u32 = abi.OCELLUS_FLAG_NONE,
) -> (abi.Ocellus_Receipt, bool) {
	cost := COST_FAST_EFT
	if score_is_escalated(score) {
		cost = COST_ESCALATED_640
	}
	if len(q_check) > 0 {
		cost += COST_CANARY_AUDIT
	}
	action := abi.Probe_Action{
		probe_cost       = cost,
		is_perturbing    = false,
		consult_region_r = consult_region,
	}
	if affine_probe_verify(score) != .None {
		return abi.ocellus_refused(.Folded_Motion, subject_a, 0, causal.available_epoch, action, extra_flags), false
	}
	if len(q_check) > 0 {
		if len(x_check) != len(q_check) || gauss_continuity_verify(score.flux_checksum, q_check, x_check) != .None {
			return abi.ocellus_refused(.Folded_Motion, subject_a, 0, causal.available_epoch, action, extra_flags), false
		}
	}
	lo, hi := score_enclosure_f64(score)
	return abi.ocellus_make_receipt(
		.Folded_Motion,
		subject_a,
		0,
		lo,
		hi,
		causal,
		0,
		.True,
		.Unresolved_Identity,
		.Iron_Exact,
		action,
		extra_flags | abi.OCELLUS_FLAG_IS_DERIVED,
	)
}

emit_pair_receipt :: proc "contextless" (
	subject_a:          u64,
	score_a:            Two_Speed_Score,
	subject_b:          u64,
	score_b:            Two_Speed_Score,
	causal:             abi.Causal_Stamp,
	split_witness_hash: u64,
	consult_region:     u32,
	is_full_rebase:     bool = false,
) -> (abi.Ocellus_Receipt, bool) {
	cost := COST_FULL_REBASE if is_full_rebase else (
		(COST_ESCALATED_640 if score_is_escalated(score_a) else COST_FAST_EFT) +
		(COST_ESCALATED_640 if score_is_escalated(score_b) else COST_FAST_EFT)
	)
	action := abi.Probe_Action{
		probe_cost       = cost,
		is_perturbing    = false,
		consult_region_r = consult_region,
	}
	if affine_probe_verify(score_a) != .None || affine_probe_verify(score_b) != .None {
		return abi.ocellus_refused(.Folded_Motion, subject_a, subject_b, causal.available_epoch, action), false
	}
	lo_a, hi_a := score_enclosure_f64(score_a)
	lo_b, hi_b := score_enclosure_f64(score_b)
	return abi.ocellus_compare_pair_epistemic(
		.Folded_Motion,
		subject_a, lo_a, hi_a,
		subject_b, lo_b, hi_b,
		causal,
		split_witness_hash,
		action,
	)
}

join_anchor_verdicts :: proc "contextless" (r1, r2: abi.Ocellus_Receipt) -> abi.Belnap_Val {
	return abi.belnap_join(r1.belnap, r2.belnap)
}

emit_gauss_conflict_receipt :: proc "contextless" (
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
	r := abi.ocellus_refused(.Folded_Motion, subject_a, 0, available_epoch, action)
	r.belnap = .Contested
	return r
}

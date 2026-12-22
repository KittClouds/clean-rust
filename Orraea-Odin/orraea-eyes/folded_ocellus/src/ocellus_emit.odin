package folded_ocellus

import ar "../../eye_arith"
import abi "../../ocellus_abi"

// ============================================================================
// Blade 4 · Native Spider Dialect Emitter
// Emits 64-byte cache-line-aligned ocellus_abi.Ocellus_Receipt (.Folded_Motion)
// with Belnap 4-valued verdicts, Causal_Stamp firewall, explicit physical
// probe_cost billing, and strict NB2-G1 handle-permutation invariance.
// Never performs raw-handle tie-breaking inside folded_ocellus.
// ============================================================================

// Returns certified f64 enclosure for a Two_Speed_Score (outward-rounded).
// When the score is proven exact in a single f64 (exact_bits_ok && !escalated && dd_lo == 0.0),
// returns the degenerate exact point interval [dd_hi, dd_hi] so exact ties emit Confirmed_Tie.
score_enclosure_f64 :: proc "contextless" (s: Two_Speed_Score) -> (lo, hi: f64) {
	if s.escalated && s.exact_bits_ok {
		f := transmute(f32)s.delivered_f32
		return f64(f), f64(f)
	}
	if s.exact_bits_ok && s.dd_lo == 0.0 {
		return s.dd_hi, s.dd_hi
	}
	err_eft := ar.f64_next_up(f64(max(int(s.dim), 1)) * DD_ERR_FACTOR * s.abs_sum)
	pad := ar.f64_next_up(err_eft + abs(s.dd_lo)*POW2_NEG_52)
	lo = ar.f64_next_down(s.dd_hi + ar.f64_next_down(s.dd_lo - pad))
	hi = ar.f64_next_up(s.dd_hi + ar.f64_next_up(s.dd_lo + pad))
	return lo, hi
}

// Emits a unary Ocellus_Receipt for a single Folded Eye reading after verifying
// affine_probe (and optionally gauss_continuity when live raw vectors are supplied).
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
	if score.escalated {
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

	// Verify Blade 2 split integrity canaries before emitting any epistemic support.
	if affine_probe_verify(score) != .None {
		return abi.ocellus_refused(.Folded_Motion, subject_a, 0, causal.available_epoch, action, extra_flags), false
	}
	if len(q_check) > 0 {
		if len(x_check) != len(q_check) || gauss_continuity_verify(score.flux_checksum, q_check, x_check) != .None {
			return abi.ocellus_refused(.Folded_Motion, subject_a, 0, causal.available_epoch, action, extra_flags), false
		}
	}

	lo, hi := score_enclosure_f64(score)
	gear := abi.Ocellus_Gear.Iron_Exact
	flags := extra_flags | abi.OCELLUS_FLAG_IS_DERIVED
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
		gear,
		action,
		flags,
	)
}

// Emits a pairwise NB2-G1 permutation-invariant Ocellus_Receipt comparing two
// Folded Eye readings WITHOUT raw-handle tie-breaking.
// If either canary fails, refuses fail-closed (.Refused_Fail_Closed + SLIP_QUARANTINED).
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
		(COST_ESCALATED_640 if score_a.escalated else COST_FAST_EFT) +
		(COST_ESCALATED_640 if score_b.escalated else COST_FAST_EFT)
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

// Joins two receipts observing the same anchor/pair under Belnap 4-valued logic.
// Contradiction (True ⊔ False = Contested) is preserved and NEVER averaged.
join_anchor_verdicts :: proc "contextless" (r1, r2: abi.Ocellus_Receipt) -> abi.Belnap_Val {
	return abi.belnap_join(r1.belnap, r2.belnap)
}

// Wraps a gauss_continuity mismatch (Blowup #1) as a Contested fail-closed refusal receipt.
emit_gauss_conflict_receipt :: proc "contextless" (
	subject_a:      u64,
	available_epoch: u64,
	probe_cost:     u32,
	consult_region: u32,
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

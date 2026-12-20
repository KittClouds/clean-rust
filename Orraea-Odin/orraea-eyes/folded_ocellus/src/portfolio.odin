package folded_ocellus

import "core:math/bits"
import ar "../../eye_arith"
import ch "../../chiasma_core"

// ============================================================================
// Blade 3 · Hybrid F02 Motion Portfolio & TrailAperture
// - Live-endpoint asynchronous bilinear fold: W_i^(b) + a_t^T M_i
// - On-demand sparse residual evaluation: O(p|E_x| + r|E_q|), zero 768D mat
// - Live ||q(t)||_inf * rho_i + Girard condensation slack
// - TrailAperture 1-register nonnegative bank cap (subset-sum safe, O(1) quiet)
// - O(1) RN32 ULP binade guard + Two-Sided 64-bit Lens_Fence
// ============================================================================

// Evaluates the live-endpoint factorized bilinear interval across 0..mode_count-1.
// Refuses fail-closed when !p.has_latent_b (score-only anchor; Blowup defense).
// When a_t returns 0 -> +1 -> 0 with a_anchor == 0 and delta_b == 0, collapses to exact [0, 0].
portfolio_bilinear_interval :: proc "contextless" (p: Motion_Portfolio) -> (ar.Interval_F64, Folded_Error) {
	if !p.has_latent_b {
		return {}, .Missing_Latent_Anchor
	}
	if p.mode_count < 0 || p.mode_count > MAX_MODES {
		return {}, .Dimension_Too_Large
	}
	total := ar.Interval_F64{lo = 0.0, hi = 0.0}
	for k := 0; k < p.mode_count; k += 1 {
		r, err := ch.endpoint_factorized_interval(
			p.a_now[k],
			p.a_anchor[k],
			p.b_anchor[k],
			true,
			p.delta_b_lo[k],
			p.delta_b_hi[k],
			p.bilinear_m[k],
		)
		if err != .None {
			if err == .Invalid_Budget_Order {
				return {}, .Invalid_Budget_Order
			}
			return {}, .Non_Finite_Input
		}
		total = ar.interval_add(total, ar.Interval_F64{lo = r.lo, hi = r.hi})
		if !ar.interval_valid(total) {
			return {}, .Non_Finite_Input
		}
	}
	return total, .None
}

// Evaluates exact private/unobserved residual bound using LIVE ||q(t)||_inf (never stale q_0).
portfolio_private_residual :: proc "contextless" (p: Motion_Portfolio) -> (f64, Folded_Error) {
	r, err := ch.condense_private_residual(p.q_norm_hi, p.unobs_rho, p.condensation_radius)
	if err != .None {
		return 0, .Non_Finite_Input
	}
	return r, .None
}

// Evaluates the exact dot-product delta caused ONLY by sparse edit lists E_q and E_x
// in O(|E_q| + |E_x|) time without materializing the full 768D vectors!
// Precondition: q_edits and x_edits are strictly sorted by idx.
// Note: when both q and x change at the same idx, the cross-term (q1*x1 - q0*x0) is
// applied ONCE (never double-counted).
eval_sparse_delta_exact_640 :: proc "contextless" (
	q0_bits, x0_bits: []u32,
	q_edits, x_edits: []Sparse_Edit,
) -> (ar.Fixed_640, Folded_Error) {
	n := len(q0_bits)
	if n != len(x0_bits) {
		return {}, .Length_Mismatch
	}
	acc: ar.Carry_Save_640
	qi, xi := 0, 0
	prev_q := i64(-1)
	prev_x := i64(-1)

	for qi < len(q_edits) || xi < len(x_edits) {
		take_q := false
		take_x := false
		idx := u32(0)

		if qi < len(q_edits) && xi < len(x_edits) {
			if q_edits[qi].idx < x_edits[xi].idx {
				take_q = true
				idx = q_edits[qi].idx
			} else if x_edits[xi].idx < q_edits[qi].idx {
				take_x = true
				idx = x_edits[xi].idx
			} else {
				take_q = true
				take_x = true
				idx = q_edits[qi].idx
			}
		} else if qi < len(q_edits) {
			take_q = true
			idx = q_edits[qi].idx
		} else {
			take_x = true
			idx = x_edits[xi].idx
		}

		if int(idx) >= n {
			return {}, .Length_Mismatch
		}
		if take_q {
			if i64(idx) <= prev_q {
				return {}, .Invalid_Budget_Order
			}
			prev_q = i64(idx)
		}
		if take_x {
			if i64(idx) <= prev_x {
				return {}, .Invalid_Budget_Order
			}
			prev_x = i64(idx)
		}

		old_q := q0_bits[idx]
		old_x := x0_bits[idx]
		new_q := q_edits[qi].val_bits if take_q else old_q
		new_x := x_edits[xi].val_bits if take_x else old_x
		if take_q { qi += 1 }
		if take_x { xi += 1 }

		// Skip raw-bit-identical edits safely (preserve signed-zero check upstream).
		if new_q == old_q && new_x == old_x {
			continue
		}
		// Compute (new_q * new_x) - (old_q * old_x) in Carry_Save_640.
		if err := ar.accumulate_f32_product(&acc, new_q, new_x); err != .None {
			return {}, .Width_Overflow if err == .Width_Overflow else .Non_Finite_Input
		}
		// Flip sign bit of old_x to subtract old_q * old_x cleanly.
		neg_old_x := old_x ~ 0x8000_0000
		if err := ar.accumulate_f32_product(&acc, old_q, neg_old_x); err != .None {
			return {}, .Width_Overflow if err == .Width_Overflow else .Non_Finite_Input
		}
	}

	res, err := ar.finalize(acc)
	if err != .None {
		return {}, .Width_Overflow
	}
	return res, .None
}

// Builds a certified TrailAperture 1-register bank cap over up to BANK_CAP = 64 nonnegative items.
// Each item's upper contribution is ||q(t)||_inf * rho_i (rounded strictly upward).
trail_aperture_build_bank :: proc "contextless" (
	q_norm_hi: f64,
	item_rhos: []f64,
	live_mask: u64,
	quiet_margin: f64,
) -> (Residual_Bank_64, Folded_Error) {
	if len(item_rhos) > BANK_CAP || !ar.f64_is_finite_bits(q_norm_hi) || q_norm_hi < 0.0 ||
	   !ar.f64_is_finite_bits(quiet_margin) || quiet_margin < 0.0 {
		return {}, .Invalid_Budget_Order
	}
	sum_cap := 0.0
	max_item := 0.0
	for i := 0; i < len(item_rhos); i += 1 {
		if (live_mask & (u64(1) << u64(i))) == 0 {
			continue
		}
		rho := item_rhos[i]
		if !ar.f64_is_finite_bits(rho) || rho < 0.0 {
			return {}, .Non_Finite_Input
		}
		contrib := ar.product_interval(q_norm_hi, rho).hi
		if !ar.f64_is_finite_bits(contrib) {
			return {}, .Non_Finite_Input
		}
		if contrib > max_item {
			max_item = contrib
		}
		if contrib > 0.0 || sum_cap > 0.0 {
			sum_cap = ar.f64_next_up(sum_cap + contrib)
		}
		if !ar.f64_is_finite_bits(sum_cap) {
			return {}, .Non_Finite_Input
		}
	}
	return Residual_Bank_64{
		bank_cap        = sum_cap,
		max_item_rho    = max_item,
		live_mask       = live_mask,
		quiet_certified = sum_cap < quiet_margin,
	}, .None
}

// Certified O(1) TrailAperture upper bound for ANY subset s of bank.
// - Empty subset -> exact 0.0
// - Singleton |s| == 1 -> min(max_item_rho, bank_cap) (never charges full bank_cap to 1 item!)
// - Multi-item |s| >= 2 -> bank_cap
trail_aperture_subset_bound :: proc "contextless" (bank: Residual_Bank_64, subset_mask: u64) -> f64 {
	active := subset_mask & bank.live_mask
	if active == 0 {
		return 0.0
	}
	if bits.count_ones(active) == 1 {
		return min(bank.max_item_rho, bank.bank_cap)
	}
	return bank.bank_cap
}

// O(1) RN32 ULP binade-crossing guard: detects when a common translation `delta_phi`
// in ker(LW) shifts scores (s_a, s_b) across a binary32 power-of-2 binade boundary
// such that their RN32 ordering/separation could collapse or invert.
rn32_binade_guard_ok :: proc "contextless" (s_a, s_b, delta_phi: f64) -> (bool, Folded_Error) {
	if !ar.f64_is_finite_bits(s_a) || !ar.f64_is_finite_bits(s_b) || !ar.f64_is_finite_bits(delta_phi) {
		return false, .Non_Finite_Input
	}
	ta_lo := ar.f64_next_down(s_a + delta_phi)
	ta_hi := ar.f64_next_up(s_a + delta_phi)
	tb_lo := ar.f64_next_down(s_b + delta_phi)
	tb_hi := ar.f64_next_up(s_b + delta_phi)
	if !ar.f64_is_finite_bits(ta_lo) || !ar.f64_is_finite_bits(ta_hi) ||
	   !ar.f64_is_finite_bits(tb_lo) || !ar.f64_is_finite_bits(tb_hi) {
		return false, .Binade_Crossing_Hazard
	}
	// Check exact RN32 binade of before vs after, and ensure separation does not collapse.
	f_a0 := transmute(u32)f32(s_a)
	f_b0 := transmute(u32)f32(s_b)
	f_a1 := transmute(u32)f32(s_a + delta_phi)
	f_b1 := transmute(u32)f32(s_b + delta_phi)
	exp_a0 := (f_a0 >> 23) & 0xFF
	exp_a1 := (f_a1 >> 23) & 0xFF
	exp_b0 := (f_b0 >> 23) & 0xFF
	exp_b1 := (f_b1 >> 23) & 0xFF

	// If strict ordering before collapses to a tie or flips after translation, OR
	// a binade jump expands ULP past the exact gap |s_a - s_b|, flag the hazard.
	if f_a0 != f_b0 && (f_a1 == f_b1 || (s_a < s_b && f32(s_a + delta_phi) >= f32(s_b + delta_phi)) ||
	   (s_a > s_b && f32(s_a + delta_phi) <= f32(s_b + delta_phi))) {
		return false, .Binade_Crossing_Hazard
	}
	if exp_a0 != exp_a1 || exp_b0 != exp_b1 {
		ulp_a := pow2_f64(int(exp_a1) - 127 - 23) if exp_a1 > 0 else POW2_NEG_149
		ulp_b := pow2_f64(int(exp_b1) - 127 - 23) if exp_b1 > 0 else POW2_NEG_149
		worst_ulp := ar.f64_next_up(max(ulp_a, ulp_b))
		gap := abs(s_a - s_b)
		if gap <= worst_ulp {
			return false, .Binade_Crossing_Hazard
		}
	}
	return true, .None
}

// Two-Sided 64-bit Lens Fence wrappers (delegates to chiasma_core.Lens_Fence).
fence_check_upstream_write :: proc "contextless" (fence: Lens_Fence, changed_mask, authority_mark: u64) -> Folded_Error {
	if !ch.lens_upstream_write_allowed(fence, changed_mask, authority_mark) {
		return .Lens_Fence_Blocked
	}
	return .None
}

fence_check_downstream_query :: proc "contextless" (fence: Lens_Fence, requested_mask, authority_mark: u64) -> Folded_Error {
	if !ch.lens_downstream_query_allowed(fence, requested_mask, authority_mark) {
		return .Lens_Fence_Blocked
	}
	return .None
}

package physical_ocellus

import "core:math"
import ar "../../eye_arith"

// ============================================================================
// Blade 2 · [Fault-Line Cleaver]
// 1. Parameter-free shared_area_error_floor:
//      floor(s0, s1) = next_down(|s1 - s0| / 2) <= max(|s0 + eta*a|, |s1 + eta*a|)
//    for ALL real eta, a, attained with equality at eta*a = -(s0 + s1) / 2.
// 2. directSumEntropy_eq_bulk_add_edge:
//      H_total = H_edge(p) + sum_c p_c * H_bulk(q_c)
// ============================================================================

// Unconditionally sound lower bound accounting for s1 - s0 rounding!
shared_area_error_floor :: proc "contextless" (s0, s1: f64) -> (floor_lo: f64, midpoint_opt: f64, ok: bool) {
	if !ar.f64_is_finite_bits(s0) || !ar.f64_is_finite_bits(s1) {
		return 0.0, 0.0, false
	}
	if s0 == s1 {
		return 0.0, -s0, true
	}
	diff_pt := s1 - s0
	if !ar.f64_is_finite_bits(diff_pt) {
		return 0.0, 0.0, false
	}
	d_lo := ar.f64_next_down(diff_pt)
	d_hi := ar.f64_next_up(diff_pt)
	// Conservative lower bound on |s1 - s0| (0 if interval crosses zero).
	abs_diff_lo := 0.0
	if d_lo > 0.0 {
		abs_diff_lo = d_lo
	} else if d_hi < 0.0 {
		abs_diff_lo = -d_hi
	}
	fl := max(0.0, ar.f64_next_down(0.5 * abs_diff_lo))
	mid := -0.5 * (s0 + s1)
	if !ar.f64_is_finite_bits(fl) || !ar.f64_is_finite_bits(mid) {
		return 0.0, 0.0, false
	}
	return fl, mid, true
}

fault_line_should_split :: proc "contextless" (s0, s1, tau_page: f64) -> (should_split: bool, floor_lo: f64, ok: bool) {
	if !ar.f64_is_finite_bits(tau_page) || tau_page < 0.0 {
		return false, 0.0, false
	}
	fl, _, ok_f := shared_area_error_floor(s0, s1)
	if !ok_f {
		return false, 0.0, false
	}
	return fl > tau_page, fl, true
}

entropy_nats :: proc "contextless" (probs: []f64) -> (f64, bool) {
	h := 0.0
	s := 0.0
	for p in probs {
		if !ar.f64_is_finite_bits(p) || p < 0.0 {
			return 0.0, false
		}
		s += p
		if p > 0.0 {
			h -= p * math.ln(p)
		}
	}
	if abs(s - 1.0) > 1e-9 {
		return 0.0, false
	}
	return max(0.0, h), true
}

// Verifies H_total = H_edge(p) + sum_c p_c * H_bulk(q_c) across up to 4 blocks x 4 symbols.
direct_sum_entropy_decomp :: proc "contextless" (
	p_blocks: []f64,
	q_cond:   [][4]f64,
) -> (h_total, h_edge, h_bulk_weighted, gap: f64, ok: bool) {
	nc := len(p_blocks)
	if nc == 0 || nc > 4 || len(q_cond) != nc {
		return 0, 0, 0, 0, false
	}
	he, ok_e := entropy_nats(p_blocks)
	if !ok_e {
		return 0, 0, 0, 0, false
	}
	joint: [16]f64
	hb_w := 0.0
	for c := 0; c < nc; c += 1 {
		row := q_cond[c]
		hc, ok_c := entropy_nats(row[:])
		if !ok_c {
			return 0, 0, 0, 0, false
		}
		hb_w += p_blocks[c] * hc
		for j := 0; j < 4; j += 1 {
			joint[c * 4 + j] = p_blocks[c] * row[j]
		}
	}
	ht, ok_t := entropy_nats(joint[:nc * 4])
	if !ok_t {
		return 0, 0, 0, 0, false
	}
	return ht, he, hb_w, abs(ht - (he + hb_w)), true
}

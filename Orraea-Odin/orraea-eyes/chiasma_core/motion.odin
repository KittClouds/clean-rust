package chiasma_core

import ar "../eye_arith"

MAX_GENERATORS :: 32
MAX_OBSERVATIONS :: 32

Motion_Error :: enum u8 {
	None,
	Missing_Latent_Anchor,
	Invalid_Budget_Order,
	Non_Finite,
	Dimension_Mismatch,
}

Motion_Stream :: struct {
	epoch:        u64,
	anchor_epoch: u64,
	budget:       [16]f64,
	used:         u8,
}

Gap_Verdict :: enum u8 {
	Certified,
	Refused,
	Unresolved,
}

Motion_Body :: struct {
	stream: Motion_Stream,
}

motion_stream_set_budget :: proc "contextless" (stream: ^Motion_Stream, slot: int, value: f64) -> Motion_Error {
	if slot < 0 || slot >= len(stream.budget) || !ar.f64_is_finite_bits(value) || value < 0 {
		return .Invalid_Budget_Order
	}
	if slot > int(stream.used) {
		return .Invalid_Budget_Order
	}
	if slot > 0 && value < stream.budget[slot - 1] {
		return .Invalid_Budget_Order
	}
	stream.budget[slot] = value
	if slot == int(stream.used) {
		stream.used += 1
	}
	return .None
}

motion_stream_is_current :: proc "contextless" (stream: Motion_Stream) -> bool {
	return stream.epoch == stream.anchor_epoch
}

// Shared asynchronous uncertainty is bounded from both live endpoint and older-anchor terms.
asynchronous_shared_radius :: proc "contextless" (
	w_old, w_i, w_j: f64,
	c_min, c_max, c_now: f64,
	private_i, private_j: f64,
) -> (radius: f64, err: Motion_Error) {
	if !ar.f64_is_finite_bits(w_old) || !ar.f64_is_finite_bits(w_i) || !ar.f64_is_finite_bits(w_j) ||
	   !ar.f64_is_finite_bits(c_min) || !ar.f64_is_finite_bits(c_max) || !ar.f64_is_finite_bits(c_now) ||
	   !ar.f64_is_finite_bits(private_i) || !ar.f64_is_finite_bits(private_j) {
		return 0, .Non_Finite
	}
	if c_min < 0 || c_min > c_max || c_max > c_now || private_i < 0 || private_j < 0 {
		return 0, .Invalid_Budget_Order
	}
	if c_min == c_max && c_max == c_now && private_i == 0 && private_j == 0 {
		return 0, .None
	}
	range_old := 0.0
	if c_max != c_min {
		range_old = ar.f64_next_up(c_max - c_min)
	}
	range_live := 0.0
	if c_now != c_max {
		range_live = ar.f64_next_up(c_now - c_max)
	}
	weight_delta := 0.0
	if w_i != w_j {
		weight_delta = ar.f64_next_up(abs(w_i - w_j))
	}
	first_i := ar.product_interval(abs(w_old), range_old)
	second_i := ar.product_interval(weight_delta, range_live)
	if !ar.interval_valid(first_i) || !ar.interval_valid(second_i) {
		return 0, .Non_Finite
	}
	r := ar.f64_next_up(first_i.hi + second_i.hi)
	r = ar.f64_next_up(r + private_i)
	r = ar.f64_next_up(r + private_j)
	if !ar.f64_is_finite_bits(r) {
		return 0, .Non_Finite
	}
	return r, .None
}

Endpoint_Result :: struct {
	lo: f64,
	hi: f64,
}

endpoint_factorized_interval :: proc "contextless" (
	a_now, a_anchor: f64,
	b_anchor: f64,
	has_b_anchor: bool,
	delta_b_lo, delta_b_hi: f64,
	m: f64,
) -> (Endpoint_Result, Motion_Error) {
	if !has_b_anchor {
		return {}, .Missing_Latent_Anchor
	}
	if !ar.f64_is_finite_bits(a_now) || !ar.f64_is_finite_bits(a_anchor) || !ar.f64_is_finite_bits(b_anchor) ||
	   !ar.f64_is_finite_bits(delta_b_lo) || !ar.f64_is_finite_bits(delta_b_hi) || !ar.f64_is_finite_bits(m) {
		return {}, .Non_Finite
	}
	if delta_b_lo > delta_b_hi {
		return {}, .Invalid_Budget_Order
	}
	if m == 0 || (a_now == 0 && (a_anchor == 0 || b_anchor == 0)) {
		return Endpoint_Result{lo = 0, hi = 0}, .None
	}
	a_now_i := ar.Interval_F64{lo = a_now, hi = a_now}
	a_anchor_i := ar.Interval_F64{lo = a_anchor, hi = a_anchor}
	m_i := ar.Interval_F64{lo = m, hi = m}
	b_i := ar.Interval_F64{lo = b_anchor, hi = b_anchor}
	correction := ar.interval_mul(ar.interval_mul(ar.interval_sub(a_now_i, a_anchor_i), m_i), b_i)
	coefficient := ar.interval_mul(a_now_i, m_i)
	delta_lo_i := ar.Interval_F64{lo = delta_b_lo, hi = delta_b_lo}
	delta_hi_i := ar.Interval_F64{lo = delta_b_hi, hi = delta_b_hi}
	s0 := ar.interval_mul(coefficient, delta_lo_i)
	s1 := ar.interval_mul(coefficient, delta_hi_i)
	span := ar.Interval_F64{lo = min(s0.lo, s1.lo), hi = max(s0.hi, s1.hi)}
	result := ar.interval_add(correction, span)
	if !ar.interval_valid(result) {
		return {}, .Non_Finite
	}
	return Endpoint_Result{lo = result.lo, hi = result.hi}, .None
}

condense_private_residual :: proc "contextless" (query_norm_hi, private_radius, condensation_radius: f64) -> (f64, Motion_Error) {
	if !ar.f64_is_finite_bits(query_norm_hi) || !ar.f64_is_finite_bits(private_radius) || !ar.f64_is_finite_bits(condensation_radius) ||
	   query_norm_hi < 0 || private_radius < 0 || condensation_radius < 0 {
		return 0, .Non_Finite
	}
	if query_norm_hi == 0 || private_radius == 0 {
		if condensation_radius == 0 {
			return 0, .None
		}
		return ar.f64_next_up(condensation_radius), .None
	}
	r := ar.f64_next_up(query_norm_hi*private_radius)
	r = ar.f64_next_up(r + condensation_radius)
	if !ar.f64_is_finite_bits(r) {
		return 0, .Non_Finite
	}
	return r, .None
}

Micro_Zonotope :: struct {
	center:     f64,
	generators: [MAX_GENERATORS]f64,
	count:      u8,
}

micro_zonotope_valid :: proc "contextless" (z: Micro_Zonotope) -> bool {
	if int(z.count) > MAX_GENERATORS || !ar.f64_is_finite_bits(z.center) {
		return false
	}
	for i := 0; i < int(z.count); i += 1 {
		if !ar.f64_is_finite_bits(z.generators[i]) {
			return false
		}
	}
	return true
}

// The batch4 form has a fixed four-lane reduction shape and no scratch allocation.
zonotope_gap_lower_batch4 :: proc "contextless" (z: Micro_Zonotope) -> (f64, Motion_Error) {
	if !micro_zonotope_valid(z) {
		return 0, .Dimension_Mismatch
	}
	radius := 0.0
	i := 0
	for i + 4 <= int(z.count) {
		for lane in 0 ..< 4 {
			radius = ar.f64_next_up(radius + abs(z.generators[i + lane]))
			if !ar.f64_is_finite_bits(radius) {
				return 0, .Non_Finite
			}
		}
		i += 4
	}
	for i < int(z.count) {
		radius = ar.f64_next_up(radius + abs(z.generators[i]))
		if !ar.f64_is_finite_bits(radius) {
			return 0, .Non_Finite
		}
		i += 1
	}
	lower := ar.f64_next_down(z.center - radius)
	if !ar.f64_is_finite_bits(lower) {
		return 0, .Non_Finite
	}
	return lower, .None
}

// Exact support of a rectangular generator set. Each independent sign is selected analytically,
// which evaluates the extremal corner of all 2^m vertices without enumerating them.
rectangular_support_radius :: proc "contextless" (coefficients: []f64, radii: []f64) -> (f64, Motion_Error) {
	if len(coefficients) != len(radii) || len(coefficients) > MAX_OBSERVATIONS {
		return 0, .Dimension_Mismatch
	}
	out := 0.0
	for i := 0; i < len(coefficients); i += 1 {
		if !ar.f64_is_finite_bits(coefficients[i]) || !ar.f64_is_finite_bits(radii[i]) || radii[i] < 0 {
			return 0, .Non_Finite
		}
		term := ar.product_interval(abs(coefficients[i]), radii[i])
		if !ar.interval_valid(term) {
			return 0, .Non_Finite
		}
		if term.hi != 0 || out != 0 {
			out = ar.f64_next_up(out + term.hi)
		}
		if !ar.f64_is_finite_bits(out) {
			return 0, .Non_Finite
		}
	}
	return out, .None
}

gap_certify :: proc "contextless" (body: ^Motion_Body, z: Micro_Zonotope, required_gap: f64) -> Gap_Verdict {
	if body.stream.epoch != body.stream.anchor_epoch || !micro_zonotope_valid(z) {
		return .Refused
	}
	lower, err := zonotope_gap_lower_batch4(z)
	if err != .None || !ar.f64_is_finite_bits(required_gap) {
		return .Unresolved
	}
	if lower > required_gap {
		return .Certified
	}
	return .Unresolved
}


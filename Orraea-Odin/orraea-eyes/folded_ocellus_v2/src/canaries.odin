package folded_ocellus_v2

import ar "../../eye_arith"

// Blade 2 · Split Integrity Canaries (unchanged math; 11-bit exact power-of-2 bias exp encoding).

@(private="file")
splitmix64 :: proc "contextless" (x: u64) -> u64 {
	z := x + 0x9E37_79B9_7F4A_7C15
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

coord_flux_token :: proc "contextless" (idx: u32, q_bits, x_bits: u32) -> u64 {
	packed := (u64(q_bits) << 32) | u64(x_bits)
	return splitmix64(packed ~ (u64(idx) * 0xD6E8_FEB8_6659_FD93))
}

gauss_continuity_checksum :: proc "contextless" (q_bits, x_bits: []u32) -> u64 {
	sum := u64(0)
	for i := 0; i < len(q_bits); i += 1 {
		sum += coord_flux_token(u32(i), q_bits[i], x_bits[i])
	}
	return sum
}

gauss_continuity_update :: proc "contextless" (
	old_checksum: u64,
	idx:          u32,
	old_q, old_x: u32,
	new_q, new_x: u32,
) -> u64 {
	return old_checksum - coord_flux_token(idx, old_q, old_x) + coord_flux_token(idx, new_q, new_x)
}

gauss_continuity_verify :: proc "contextless" (expected_flux: u64, q_bits, x_bits: []u32) -> Folded_Error {
	if expected_flux != gauss_continuity_checksum(q_bits, x_bits) {
		return .Canary_Gauss_Flux_Mismatch
	}
	return .None
}

// Returns exact IEEE-754 biased exponent (1..2046) of a power-of-2 offset `b` scaled to `abs_sum`.
// Biased exponent 1023 represents exact bias 1.0.
affine_probe_bias_exp_for :: proc "contextless" (abs_sum: f64) -> u16 {
	if !ar.f64_is_finite_bits(abs_sum) || abs_sum == 0.0 {
		return 1023 // 2^0 = 1.0
	}
	bits := transmute(u64)abs_sum
	exp := int((bits >> 52) & 0x7FF)
	if exp == 0 || exp >= 1900 {
		return 1023
	}
	return u16(exp)
}

affine_probe_verify :: proc "contextless" (s: Two_Speed_Score) -> Folded_Error {
	bias := score_canary_bias(s)
	d_hi, d_lo := two_sum_scalar(s.canary_hi, -s.dd_hi)
	t_hi, t_lo := two_sum_scalar(s.canary_lo, -s.dd_lo)
	r_hi, r_lo := two_sum_scalar(d_hi, t_hi)
	r_lo += d_lo + t_lo
	diff_hi, _ := two_sum_scalar(r_hi, r_lo)

	scale := max(abs(s.abs_sum), abs(bias))
	if scale == 0.0 {
		scale = 1.0
	}
	tol := ar.f64_next_up(scale * POW2_NEG_96)
	if !ar.f64_is_finite_bits(diff_hi) || !ar.f64_is_finite_bits(bias) {
		return .Canary_Affine_Drift
	}
	if abs(diff_hi - bias) > tol {
		return .Canary_Affine_Drift
	}
	return .None
}

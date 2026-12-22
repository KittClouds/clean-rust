package folded_ocellus

import ar "../../eye_arith"

// ============================================================================
// Blade 2 · Split Integrity Canaries
// - affine_probe: O(1) differential canary tracking (z + b) - z == b to catch
//   accumulator/operator rounding or scaling drift.
// - gauss_continuity: non-canceling modular coordinate-flux checksum over raw
//   f32 bit fingerprints (index, q_bits, x_bits) to catch omitted dirty
//   coordinates in J(n) that affine_probe alone cannot see.
// ============================================================================

@(private="file")
splitmix64 :: proc "contextless" (x: u64) -> u64 {
	z := x + 0x9E37_79B9_7F4A_7C15
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

// Per-coordinate non-canceling fingerprint (preserves +0.0 vs -0.0 raw bit identity!).
coord_flux_token :: proc "contextless" (idx: u32, q_bits, x_bits: u32) -> u64 {
	packed := (u64(q_bits) << 32) | u64(x_bits)
	return splitmix64(packed ~ (u64(idx) * 0xD6E8_FEB8_6659_FD93))
}

// Computes exact modular sum flux checksum over all coordinates 0..len(q)-1.
gauss_continuity_checksum :: proc "contextless" (q_bits, x_bits: []u32) -> u64 {
	sum := u64(0)
	for i := 0; i < len(q_bits); i += 1 {
		sum += coord_flux_token(u32(i), q_bits[i], x_bits[i])
	}
	return sum
}

// Incremental O(1) flux update when coordinate `idx` changes from old -> new raw bits.
gauss_continuity_update :: proc "contextless" (
	old_checksum: u64,
	idx:          u32,
	old_q, old_x: u32,
	new_q, new_x: u32,
) -> u64 {
	return old_checksum - coord_flux_token(idx, old_q, old_x) + coord_flux_token(idx, new_q, new_x)
}

// Verifies that the tracked coordinate flux checksum matches the live raw coordinate vectors.
gauss_continuity_verify :: proc "contextless" (expected_flux: u64, q_bits, x_bits: []u32) -> Folded_Error {
	if expected_flux != gauss_continuity_checksum(q_bits, x_bits) {
		return .Canary_Gauss_Flux_Mismatch
	}
	return .None
}

// Selects an exact power-of-2 dyadic offset `b` scaled safely to the active binade of `abs_sum`
// so `z + b` stays well within Double-Double precision when possible.
affine_probe_bias_for :: proc "contextless" (abs_sum: f64) -> f64 {
	if !ar.f64_is_finite_bits(abs_sum) || abs_sum == 0.0 {
		return 1.0
	}
	bits := transmute(u64)abs_sum
	exp := int((bits >> 52) & 0x7FF)
	if exp == 0 || exp >= 1900 {
		return 1.0
	}
	// Exact power of 2 at the same binade as abs_sum (sign bit 0, mantissa 0).
	return transmute(f64)(u64(exp) << 52)
}

// Checks the affine_probe invariant: (canary_hi, canary_lo) - (dd_hi, dd_lo) == canary_bias
// within strict Double-Double tolerance (catches O(1) EFT scaling/operator drift).
affine_probe_verify :: proc "contextless" (s: Two_Speed_Score) -> Folded_Error {
	// If the row escalated to exact [10]u64, verify canary against the DD representation only if
	// canary wasn't poisoned; we ALWAYS check the DD canary invariant directly on fast & escalated lanes.
	d_hi, d_lo := two_sum_scalar(s.canary_hi, -s.dd_hi)
	t_hi, t_lo := two_sum_scalar(s.canary_lo, -s.dd_lo)
	r_hi, r_lo := two_sum_scalar(d_hi, t_hi)
	r_lo += d_lo + t_lo
	diff_hi, _ := two_sum_scalar(r_hi, r_lo)

	// Relative tolerance scaled to the active DD magnitude + bias.
	scale := max(abs(s.abs_sum), abs(s.canary_bias))
	if scale == 0.0 {
		scale = 1.0
	}
	tol := ar.f64_next_up(scale * POW2_NEG_96)
	if !ar.f64_is_finite_bits(diff_hi) || !ar.f64_is_finite_bits(s.canary_bias) {
		return .Canary_Affine_Drift
	}
	if abs(diff_hi - s.canary_bias) > tol {
		return .Canary_Affine_Drift
	}
	return .None
}

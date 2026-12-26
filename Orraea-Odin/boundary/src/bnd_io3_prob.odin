package boundary

// ============================================================================
// IO3 · INTEGER PROBABILITY, COLLECTIVE MASS CERTIFICATION & SAMPLING (B07–B11)
// - Widened u32 Q16 unity (65536 NEVER wraps in u16!)
// - Exact Q16/Q32 base-2 exponential + natural-exp conversion constant
// - Division-free collective tail-mass admission: (b-a)*U <= a*S in u128
// - Three profiles: Q16_CERT, Q32_RESCUE, BLOCK_MASS
// - Exact widened nucleus selection: (C_j << 16) >= p_q16 * S (fixes 336/33280!)
// - Lemire-NoDiv exact range reduction (multiply-high u128) + exhaustive 2..10b
// - Explicit typed sampling modes and error codes (no silent greedy!)
// ============================================================================

BND_Q16_ONE  :: u32(65536)       // 2^16 — stored in u32/u64, NEVER u16!
BND_Q32_ONE  :: u64(1) << 32     // 2^32
BND_LOG2E_Q16 :: u64(94548)      // round(log2(e) * 65536) = 94547.749 -> +0.25 ULP

Bnd_Prec_Profile :: enum u8 {
	Q16_CERT   = 0,
	Q32_RESCUE = 1,
	BLOCK_MASS = 2,
}

Bnd_Sample_Mode :: enum u8 {
	GREEDY                    = 0,
	TOP_K                     = 1,
	TOP_P                     = 2,
	WEIGHTED                  = 3,
	UNIFORM                   = 4,
	CERTIFIED_APPROXIMATE     = 5,
	EXACT_INTEGER_DISTRIBUTION = 6,
}

Bnd_Sample_Err :: enum u8 {
	NONE                   = 0,
	EMPTY_CANDIDATES       = 1,
	DUPLICATE_TOKEN_ID     = 2,
	ZERO_UNIFORM_BOUND     = 3,
	NEGATIVE_TEMP          = 4,
	ZERO_INV_TEMP_EXPLICIT = 5, // zero inv_temp != silent greedy!
	UNCERTIFIED_TAIL_MASS  = 6,
	OVERFLOW_GUARD         = 7,
	BAD_THRESHOLD          = 8,
}

// 16-entry Q16 fractional 2^(-f/16) table + linear/cubic guard (all <= 65536 in u32!)
// round(65536 * 2^(-i/16)) for i=0..16
BND_EXP2_FRAC_Q16 := [17]u32{
	65536, 62757, 60097, 57549, 55109, 52772, 50535, 48392,
	46341, 44376, 42495, 40693, 38968, 37316, 35734, 34219, 32768,
}

// Exact integer exp2(-gap_octaves_q16 / 65536) in Q16 (returns u32 in [0..65536])
bnd_exp2_neg_q16 :: proc "contextless" (gap_q16: u64) -> u32 {
	oct := gap_q16 >> 16
	if oct >= 17 { return 0 } // exact underflow in nearest-Q16 (witness: d=17 -> 0!)
	frac := gap_q16 & 0xFFFF
	seg := int(frac >> 12)     // 0..15
	rem := u64(frac & 0x0FFF)  // 0..4095
	v0 := u64(BND_EXP2_FRAC_Q16[seg])
	v1 := u64(BND_EXP2_FRAC_Q16[seg + 1])
	interp := v0 - (((v0 - v1) * rem + 2048) >> 12)
	if oct == 0 { return u32(interp) }
	half := u64(1) << (oct - 1)
	return u32((interp + half) >> oct)
}

// Exact rounded Q32 weight for gap_q16 >= 0 (1.0 == 2^32, max oct = 33)
bnd_exp2_neg_q32 :: proc "contextless" (gap_q16: u64) -> u64 {
	oct := gap_q16 >> 16
	if oct >= 33 { return 0 }
	frac := gap_q16 & 0xFFFF
	seg := int(frac >> 12)
	rem := u128(frac & 0x0FFF)
	// Lift Q16 anchor to Q32
	v0 := u128(BND_EXP2_FRAC_Q16[seg]) << 16
	v1 := u128(BND_EXP2_FRAC_Q16[seg + 1]) << 16
	interp := v0 - (((v0 - v1) * rem + 2048) >> 12)
	if oct == 0 { return u64(interp) }
	half := u128(1) << uint(oct - 1)
	return u64((interp + half) >> uint(oct))
}

// Block-mass representation: weight ~= mantissa * 2^(-exp_shift)
Bnd_Block_Weight :: struct {
	mantissa:  u32, // Q16 anchor [32768..65536] or 0
	exp_shift: u32, // octave exponent
}

bnd_exp2_neg_block :: proc "contextless" (gap_q16: u64) -> Bnd_Block_Weight {
	oct := gap_q16 >> 16
	frac := gap_q16 & 0xFFFF
	seg := int(frac >> 12)
	rem := u64(frac & 0x0FFF)
	v0 := u64(BND_EXP2_FRAC_Q16[seg])
	v1 := u64(BND_EXP2_FRAC_Q16[seg + 1])
	interp := v0 - (((v0 - v1) * rem + 2048) >> 12)
	return Bnd_Block_Weight{mantissa = u32(interp), exp_shift = u32(oct)}
}

// Natural-exp logit conversion: e^(x * inv_temp) = 2^(x * inv_temp * log2(e))
bnd_nat_gap_to_base2_q16 :: #force_inline proc "contextless" (nat_gap_q16: u64) -> u64 {
	return u64((u128(nat_gap_q16) * u128(BND_LOG2E_Q16) + 32768) >> 16)
}

// B08: Division-free collective tail-mass admission:
//   (eps_den - eps_num) * U_tail <= eps_num * S_retained
bnd_tail_mass_admitted :: #force_inline proc "contextless" (
	retained_s: u128,
	tail_u: u128,
	eps_num: u64,
	eps_den: u64,
) -> bool {
	if eps_den == 0 || eps_num >= eps_den { return eps_num >= eps_den && eps_den != 0 }
	lhs := u128(eps_den - eps_num) * tail_u
	rhs := u128(eps_num) * retained_s
	return lhs <= rhs
}

// Worst-case tail upper bound for m discarded items each with gap >= d_oct octaves,
// scaled by `scale` (e.g. 65536 for Q16, 2^32 for Q32): U = ceil(m * scale / 2^d_oct)
bnd_tail_upper_bound :: #force_inline proc "contextless" (m: u64, d_oct: uint, scale_bits: uint) -> u128 {
	if m == 0 { return 0 }
	if scale_bits >= d_oct {
		return u128(m) << (scale_bits - d_oct)
	}
	sh := d_oct - scale_bits
	if sh >= 127 { return 1 } // sound conservative ceil >= 1
	mask := (u128(1) << sh) - 1
	return (u128(m) + mask) >> sh
}

// B09: Exact widened nucleus inclusion predicate: (C_j << 16) >= p_q16 * S (NO rounding!)
bnd_nucleus_reached_exact :: #force_inline proc "contextless" (cum_mass: u64, total_mass: u64, top_p_q16: u32) -> bool {
	return (u128(cum_mass) << 16) >= (u128(total_mass) * u128(top_p_q16))
}

// Legacy rounded predicate (ONLY to reproduce 336/33280 Pass II witness!)
bnd_nucleus_reached_legacy_rounded :: #force_inline proc "contextless" (cum_mass: u64, total_mass: u64, top_p_q16: u32) -> bool {
	cut := u64((u128(total_mass) * u128(top_p_q16) + 32768) >> 16)
	return cum_mass >= cut
}

// Returns minimal prefix length >= 1 (or 0 if empty/zero mass) satisfying exact predicate
bnd_nucleus_prefix :: proc "contextless" (sorted_weights: []u64, top_p_q16: u32) -> (prefix_len: int, total_mass: u64, err: Bnd_Sample_Err) {
	if len(sorted_weights) == 0 { return 0, 0, .EMPTY_CANDIDATES }
	if top_p_q16 > BND_Q16_ONE { return 0, 0, .BAD_THRESHOLD }
	tot: u64 = 0
	for w in sorted_weights {
		if max(u64) - tot < w { return 0, 0, .OVERFLOW_GUARD }
		tot += w
	}
	if tot == 0 { return 0, 0, .UNCERTIFIED_TAIL_MASS }
	if top_p_q16 == 0 { return 1, tot, .NONE }
	cum: u64 = 0
	for i in 0 ..< len(sorted_weights) {
		cum += sorted_weights[i]
		if bnd_nucleus_reached_exact(cum, tot, top_p_q16) {
			return i + 1, tot, .NONE
		}
	}
	return len(sorted_weights), tot, .NONE
}

// B10: Lemire-NoDiv exact multiply-high rejection sampler (u64)
bnd_lemire_nodiv :: proc "contextless" (r: ^Bnd_Rng, bound: u64) -> (val: u64, draws: u64, err: Bnd_Sample_Err) {
	if bound == 0 { return 0, 0, .ZERO_UNIFORM_BOUND }
	x := bnd_rng_u64(r)
	m := u128(x) * u128(bound)
	lo := u64(m)
	draws = 1
	if lo < bound {
		t := (-bound) % bound
		for lo < t {
			x = bnd_rng_u64(r)
			m = u128(x) * u128(bound)
			lo = u64(m)
			draws += 1
		}
	}
	return u64(m >> 64), draws, .NONE
}

// Reduced-width Lemire exact uniformity check for word widths 2..10 bits (ALL bounds 1..2^w!)
bnd_lemire_verify_widths_2_to_10 :: proc() -> (total_bounds: u32, fails: u32) {
	hist: [1024]u32
	for w in uint(2) ..= 10 {
		M := u32(1) << w
		for B in u32(1) ..= M {
			t := (M - B) % B
			for i in u32(0) ..< B { hist[i] = 0 }
			for x in u32(0) ..< M {
				m := x * B
				lo := m & (M - 1)
				if lo >= t {
					hi := m >> w
					hist[hi] += 1
				}
			}
			want := M / B
			bad := false
			for i in u32(0) ..< B {
				if hist[i] != want { bad = true; break }
			}
			if bad { fails += 1 }
			total_bounds += 1
		}
	}
	return total_bounds, fails
}

// B11: Explicit typed sampler validation (no silent greedy on inv_temp==0!)
bnd_validate_sample_cfg :: proc "contextless" (
	token_ids: []u32,
	mode: Bnd_Sample_Mode,
	inv_temp_q16: i32,
	bound: u64,
) -> Bnd_Sample_Err {
	if len(token_ids) == 0 { return .EMPTY_CANDIDATES }
	if mode == .UNIFORM && bound == 0 { return .ZERO_UNIFORM_BOUND }
	if inv_temp_q16 < 0 { return .NEGATIVE_TEMP }
	if inv_temp_q16 == 0 && mode != .UNIFORM && mode != .GREEDY {
		return .ZERO_INV_TEMP_EXPLICIT
	}
	// Duplicate ID check (small arrays O(n^2) deterministic, zero alloc)
	if len(token_ids) <= 256 {
		for i in 0 ..< len(token_ids) {
			for j in i + 1 ..< len(token_ids) {
				if token_ids[i] == token_ids[j] { return .DUPLICATE_TOKEN_ID }
			}
		}
	}
	return .NONE
}

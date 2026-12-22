package folded_ocellus_v2

import ar "../../eye_arith"
import ch "../../chiasma_core"

MAX_MODES        :: 16 // Shared continuous motion channels (4 x #simd[4]f64)
MAX_SPARSE_EDITS :: 64
BANK_CAP         :: 64 // 1 TrailAperture quiet-bank block = 64 items
NO_EXACT_SLOT    :: u32(0xFFFF_FFFF)

// Compact bit flags stored in Two_Speed_Score.state_bits
SCORE_BIT_ESCALATED     :: u8(1 << 0)
SCORE_BIT_HAS_LATENT_B  :: u8(1 << 1)
SCORE_BIT_EXACT_BITS_OK :: u8(1 << 2)

// Probe cost schedule (Law 3: explicit physical billing, never free).
COST_FAST_EFT      :: u32(1)
COST_ESCALATED_640 :: u32(8)
COST_FULL_REBASE   :: u32(64)
COST_CANARY_AUDIT  :: u32(1)

Folded_Error :: enum u8 {
	None,
	Non_Finite_Input,
	Length_Mismatch,
	Dimension_Too_Large,
	Width_Overflow,
	Missing_Latent_Anchor,
	Invalid_Budget_Order,
	Lens_Fence_Blocked,
	Canary_Affine_Drift,
	Canary_Gauss_Flux_Mismatch,
	Binade_Crossing_Hazard,
	Side_Pool_Full,
}

// Lazy caller-owned fixed-capacity side-array for [10]u64 Carry-Save exact scores.
// Zero heap allocations in the hot path; untouched on the 99.31% RN32 EFT fast lane.
Exact_Side_Pool :: struct {
	limbs: [][ar.BIG_LIMBS]u64,
	used:  u32,
}

side_pool_reset :: proc "contextless" (pool: ^Exact_Side_Pool) {
	if pool != nil {
		pool.used = 0
	}
}

side_pool_push :: proc "contextless" (pool: ^Exact_Side_Pool, val: [ar.BIG_LIMBS]u64) -> (slot: u32, ok: bool) {
	if pool == nil || int(pool.used) >= len(pool.limbs) {
		return NO_EXACT_SLOT, false
	}
	slot = pool.used
	pool.limbs[slot] = val
	pool.used += 1
	return slot, true
}

side_pool_get :: proc "contextless" (pool: ^Exact_Side_Pool, slot: u32) -> (val: [ar.BIG_LIMBS]u64, ok: bool) {
	if pool == nil || slot == NO_EXACT_SLOT || slot >= pool.used {
		return {}, false
	}
	return pool.limbs[slot], true
}

// Two-speed per-item exact score state: EXACTLY 64 BYTES (1 cache line, 3x smaller than a001's 192 B!).
// Zero heap pointers. [10]u64 (80 B) lives lazily in Exact_Side_Pool indexed by exact_slot.
Two_Speed_Score :: struct #align(64) {
	// 0..23 (24 B): Fast lane Ogita-Rump-Oishi Double-Double EFT + rigorous error budget
	dd_hi:           f64,    // 8 B (offset 0)
	dd_lo:           f64,    // 8 B (offset 8)
	abs_sum:         f64,    // 8 B (offset 16)
	// 24..47 (24 B): Split Integrity Canaries
	canary_hi:       f64,    // 8 B (offset 24)
	canary_lo:       f64,    // 8 B (offset 32)
	flux_checksum:   u64,    // 8 B (offset 40)
	// 48..63 (16 B): Lazy exact slot, delivered RN32, dim, exact power-of-2 bias exponent, state bits
	exact_slot:      u32,    // 4 B (offset 48) — NO_EXACT_SLOT when unmaterialized
	delivered_f32:   u32,    // 4 B (offset 52)
	dim:             u16,    // 2 B (offset 56)
	canary_bias_exp: u16,    // 2 B (offset 58) — exact IEEE-754 biased exponent (11-bit) of power-of-2 bias
	state_bits:      u8,     // 1 B (offset 60) — SCORE_BIT_*
	_pad:            [3]u8,  // 3 B (offset 61..63)
}

#assert(size_of(Two_Speed_Score) == 64)
#assert(align_of(Two_Speed_Score) == 64)
#assert(offset_of(Two_Speed_Score, dd_hi) == 0)
#assert(offset_of(Two_Speed_Score, dd_lo) == 8)
#assert(offset_of(Two_Speed_Score, abs_sum) == 16)
#assert(offset_of(Two_Speed_Score, canary_hi) == 24)
#assert(offset_of(Two_Speed_Score, canary_lo) == 32)
#assert(offset_of(Two_Speed_Score, flux_checksum) == 40)
#assert(offset_of(Two_Speed_Score, exact_slot) == 48)
#assert(offset_of(Two_Speed_Score, delivered_f32) == 52)
#assert(offset_of(Two_Speed_Score, dim) == 56)
#assert(offset_of(Two_Speed_Score, canary_bias_exp) == 58)
#assert(offset_of(Two_Speed_Score, state_bits) == 60)

score_is_escalated :: #force_inline proc "contextless" (s: Two_Speed_Score) -> bool {
	return (s.state_bits & SCORE_BIT_ESCALATED) != 0
}

score_has_latent_b :: #force_inline proc "contextless" (s: Two_Speed_Score) -> bool {
	return (s.state_bits & SCORE_BIT_HAS_LATENT_B) != 0
}

score_exact_bits_ok :: #force_inline proc "contextless" (s: Two_Speed_Score) -> bool {
	return (s.state_bits & SCORE_BIT_EXACT_BITS_OK) != 0
}

score_canary_bias :: #force_inline proc "contextless" (s: Two_Speed_Score) -> f64 {
	return transmute(f64)(u64(s.canary_bias_exp) << 52)
}

// 1-register TrailAperture bank cap for nonnegative residual magnitudes (Blowup #4 safe).
// Applies strictly to subset sums (|s| >= 1) and quiet-bank certification (cap < margin).
Residual_Bank_64 :: struct #align(64) {
	bank_cap:        f64, // Certified upper bound on sum_{i in bank} ||q(t)||_inf * rho_i
	max_item_rho:    f64, // Tightest single-item fallback (never charge whole bank_cap to 1 noisy item)
	live_mask:       u64,
	quiet_certified: bool,
}

#assert(size_of(Residual_Bank_64) == 64)
#assert(align_of(Residual_Bank_64) == 64)

// Two-Sided 64-bit Lens Fence (reuses chiasma_core.Lens_Fence directly).
Lens_Fence :: ch.Lens_Fence

Sparse_Edit :: struct {
	idx:      u32,
	val_bits: u32,
}

// Partly structured F02 motion portfolio (fixed-capacity, zero heap pointers).
Motion_Portfolio :: struct {
	mode_count:          int,
	a_now:               [MAX_MODES]f64,
	a_anchor:            [MAX_MODES]f64,
	b_anchor:            [MAX_MODES]f64,
	delta_b_lo:          [MAX_MODES]f64,
	delta_b_hi:          [MAX_MODES]f64,
	bilinear_m:          [MAX_MODES]f64,
	has_latent_b:        bool,
	q_norm_hi:           f64,
	q0_norm_hi:          f64,
	unobs_rho:           f64,
	condensation_radius: f64,
	lens_fence:          Lens_Fence,
}

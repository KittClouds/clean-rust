package folded_ocellus

import ar "../../eye_arith"
import ch "../../chiasma_core"

MAX_MODES        :: 16 // Shared continuous motion channels (4 x #simd[4]f64)
MAX_SPARSE_EDITS :: 64
BANK_CAP         :: 64 // 1 TrailAperture quiet-bank block = 64 items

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
}

// Two-speed per-item exact score state (cache-aligned, zero heap pointers).
Two_Speed_Score :: struct #align(64) {
	// Fast lane: Ogita-Rump-Oishi Double-Double EFT + rigorous error budget
	dd_hi:         f64,
	dd_lo:         f64,
	abs_sum:       f64,     // Running sum of |term| for exact EFT error bound
	// affine_probe differential canary: tracks (z + b) - z == b (catches EFT/operator drift)
	canary_hi:     f64,
	canary_lo:     f64,
	canary_bias:   f64,     // Fixed dyadic offset b scaled to active binade
	// Non-canceling gauss_continuity coordinate-flux checksum (catches omitted edits in J(n))
	flux_checksum: u64,     // Exact modular sum over raw f32 coordinate bit-fingerprints
	// Exact fallback lane (populated lazily on escalation; zero cost while in fast lane)
	exact_640:     [ar.BIG_LIMBS]u64,
	escalated:     bool,
	has_latent_b:  bool,    // False -> score-only anchor; endpoint factorization MUST refuse
	_pad:          [6]u8,
	// Provenance / audit diagnostics (kept compact, zero heap pointers)
	dim:           u16,
	_pad2:         [2]u8,
	delivered_f32: u32,
	exact_bits_ok: bool,
	_pad3:         [7]u8,
}

#assert(align_of(Two_Speed_Score) == 64)

// 1-register TrailAperture bank cap for nonnegative residual magnitudes (Blowup #4 safe).
// Applies strictly to subset sums (|s| >= 1) and quiet-bank certification (cap < margin).
Residual_Bank_64 :: struct #align(64) {
	bank_cap:        f64, // Certified upper bound on sum_{i in bank} ||q(t)||_inf * rho_i
	max_item_rho:    f64, // Tightest single-item fallback (never charge whole bank_cap to 1 noisy item)
	live_mask:       u64,
	quiet_certified: bool,
}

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
	q_norm_hi:           f64, // Live ||q(t)||_inf
	q0_norm_hi:          f64, // Static anchor ||q_0||_inf (used for contrast control)
	unobs_rho:           f64, // Private/unobserved residual radius rho_i
	condensation_radius: f64, // Girard condensation slack
	lens_fence:          Lens_Fence,
}

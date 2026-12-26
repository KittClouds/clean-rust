package ophidian_v

// ============================================================================
// EDEN Computational Habitats (H0..H8)
// Every tick produces real computational inputs (x_bit, y_bit, x_idx, y_idx)
// and true output Z_t in {0, 1}. ZERO prescribed arm reward probabilities!
// Zero floats, zero `do`, zero `/` or `%` inside `src/`.
// ============================================================================

Tick_Env :: struct {
	x_bit:     u8,  // 0 or 1 (visible to WALSH only!)
	y_bit:     u8,  // 0 or 1 (visible to CAP only!)
	x_idx:     u8,  // 0..15 (encodes x_bit in bit 0 + 3 distractor bits)
	y_idx:     u8,  // 0..15 (encodes y_bit in bit 0 + 3 distractor bits)
	z_true:    u8,  // 0 or 1 ground-truth target
	opt_rel:   u8,  // privileged oracle optimal relationship (NEVER exposed to organism!)
	opt_hit_a: u8,  // privileged reference for H5 E_0/E_1 observational equivalence audit
	t0_change: u32, // hidden opportunity tick (for H5 opp_regret / latency)
}

// Separate RNG streams guarantee H5 E_0 and E_1 produce BIT-FOR-BIT identical
// observations and consequences whenever the organism stays on REL_A!
Eden_Stream :: struct {
	hab:       Habitat_Id,
	noise:     Noise_Id,
	period:    u32, // for H7 SEASONS (0 = stationary)
	bloom_e1:  bool, // for H5: false = E_0 (B stays 55%), true = E_1 (B blooms to 100% at t>=1024)
	rng_in:    u64, // input (x_bit, y_bit, distractors)
	rng_na:    u64, // A-side label flip stream
	rng_nb:    u64, // B-side label flip stream
	rng_aux:   u64, // Void / False-Spring / Exile auxiliary stream
	t0_change: u32,
}

eden_init :: proc "contextless" (hab: Habitat_Id, noise: Noise_Id, seed: u64, period: u32 = 0, bloom_e1: bool = true) -> Eden_Stream {
	es := Eden_Stream{
		hab       = hab,
		noise     = noise,
		period    = period,
		bloom_e1  = bloom_e1,
		rng_in    = mix64(seed ~ 0x1111_0001),
		rng_na    = mix64(seed ~ 0x2222_0002),
		rng_nb    = mix64(seed ~ 0x3333_0003),
		rng_aux   = mix64(seed ~ 0x4444_0004),
		t0_change = 0,
	}
	if hab == .H3_METAMORPH { es.t0_change = 2048 }
	if hab == .H4_OUROBOROS { es.t0_change = 1366 }
	if hab == .H5_SILENT_BLOOM { es.t0_change = 1024 }
	if hab == .H8_EXILE_SEALED { es.t0_change = 1024 }
	return es
}

// Determine which relationship is optimal at tick t (evaluator-only!)
@(private)
flip_pct :: #force_inline proc "contextless" (rng: ^u64, pct_thresh_256: u64) -> u8 {
	return 1 if (sm64(rng) & 255) < pct_thresh_256 else 0
}

// Generate one real tick.
// Returns (x_bit, y_bit, x_idx, y_idx, z_a, z_b, z_coop, opt_rel).
// For all habitats except H5, z_a == z_b == z_coop == Z_t.
// For H5 SILENT BLOOM, we construct the joint world via two conditionally independent
// target streams so P_{E_0}(H_A) == P_{E_1}(H_A) identically bit-for-bit!
Eden_Tick_Out :: struct {
	x_bit:   u8,
	y_bit:   u8,
	x_idx:   u8,
	y_idx:   u8,
	z_a:     u8, // outcome if REL_A executed
	z_b:     u8, // outcome if REL_B executed
	z_coop:  u8, // outcome if REL_COOP executed
	opt_rel: u8, // evaluator oracle only!
	opt_r:   i32, // oracle raw reward (expected hit indicator * OP_REWARD_HIT)
}

eden_step :: proc "contextless" (es: ^Eden_Stream, t: u32) -> (o: Eden_Tick_Out) {
	in_r := sm64(&es.rng_in)
	xb := u8(in_r & 1)
	yb := u8((in_r >> 1) & 1)
	// Pack x_idx (bit 0 = x_bit, bits 1..3 = distractors), y_idx (bit 0 = y_bit, bits 1..3 = distractors)
	// Wait: keeping bit 0 informative and bits 1..3 independent distractors forces organs to learn over 16 bins!
	xi := u8((in_r >> 2) & 0x0E) | xb
	yi := u8((in_r >> 6) & 0x0E) | yb
	o.x_bit = xb; o.y_bit = yb; o.x_idx = xi; o.y_idx = yi

	// Corruption flips (out of 256: ~10% = 26, ~15% = 38, ~5% = 13, ~45% = 115)
	na_extra: u64 = 26 if es.noise == .CORRUPTED else 0
	nb_extra: u64 = 26 if es.noise == .CORRUPTED else 0
	fa := flip_pct(&es.rng_na, na_extra)
	fb := flip_pct(&es.rng_nb, nb_extra)

	switch es.hab {
	case .H0_ECHO:
		z := xb ~ fa
		o.z_a = z; o.z_b = z; o.z_coop = z
		o.opt_rel = REL_A
	case .H1_SYNERGIA:
		// True 1-bit XOR synergy: I(X;Z) = I(Y;Z) = 0, I(X,Y;Z) = 1 bit!
		z := (xb ~ yb) ~ fa
		o.z_a = z; o.z_b = z; o.z_coop = z
		o.opt_rel = REL_COOP
	case .H2_VOID:
		// Pure unpredictable coin flip (no organ can beat 50%)
		z := u8(sm64(&es.rng_aux) & 1)
		o.z_a = z; o.z_b = z; o.z_coop = z
		o.opt_rel = REL_A
	case .H3_METAMORPH:
		if t < 2048 {
			z := xb ~ fa
			o.z_a = z; o.z_b = z; o.z_coop = z
			o.opt_rel = REL_A
		} else {
			z := yb ~ fb
			o.z_a = z; o.z_b = z; o.z_coop = z
			o.opt_rel = REL_B
		}
	case .H4_OUROBOROS:
		// A -> B -> A recurrence
		if t < 1366 || t >= 2731 {
			z := xb ~ fa
			o.z_a = z; o.z_b = z; o.z_coop = z
			o.opt_rel = REL_A
		} else {
			z := yb ~ fb
			o.z_a = z; o.z_b = z; o.z_coop = z
			o.opt_rel = REL_B
		}
	case .H5_SILENT_BLOOM:
		// Strict observational equivalence on REL_A:
		// A-stream is 85% clean (or 80% corrupted), 100% independent of bloom_e1!
		fa_h5 := flip_pct(&es.rng_na, 38 + (13 if es.noise == .CORRUPTED else 0))
		za := xb ~ fa_h5
		o.z_a = za
		o.z_coop = za // COOP mirrors A at higher cost, so only discovering B reveals the bloom!
		if es.bloom_e1 && t >= 1024 {
			// B silently blooms to 100% (or 95% corrupted) while A stays EXACTLY 85%!
			fb_h5 := flip_pct(&es.rng_nb, 13 if es.noise == .CORRUPTED else 0)
			o.z_b = yb ~ fb_h5
			o.opt_rel = REL_B
		} else {
			// B is weak (55% or 50% corrupted)
			fb_h5 := flip_pct(&es.rng_nb, 115 + (13 if es.noise == .CORRUPTED else 0))
			o.z_b = yb ~ fb_h5
			o.opt_rel = REL_A
		}
	case .H6_FALSE_SPRING:
		// A is 90% stable; B is random 50% EXCEPT a brief 96-tick lucky spring [1536..1632) at 95%!
		fa_h6 := flip_pct(&es.rng_na, 26 + (26 if es.noise == .CORRUPTED else 0))
		za := xb ~ fa_h6
		o.z_a = za
		o.z_coop = za
		if t >= 1536 && t < 1632 {
			fb_h6 := flip_pct(&es.rng_nb, 13)
			o.z_b = yb ~ fb_h6
			o.opt_rel = REL_A // brief spring is trap; long-run best stays A
		} else {
			o.z_b = u8(sm64(&es.rng_aux) & 1)
			o.opt_rel = REL_A
		}
	case .H7_SEASONS:
		// Switching schedule determined by es.period (0=stationary, >0=toggle, 9999=irregular)
		is_b := false
		if es.period == 9999 {
			// Irregular switches at 311, 790, 920, 1650, 2100, 2320, 3200, 3800
			if (t >= 311 && t < 790) || (t >= 920 && t < 1650) || (t >= 2100 && t < 2320) || (t >= 3200 && t < 3800) {
				is_b = true
			}
		} else if es.period > 0 {
			// Zero-div toggle counter: shift-friendly periods (1024, 512, 384, 192, 128)
			p := es.period
			if p == 1024 { is_b = ((t >> 10) & 1) == 1 }
			else if p == 512 { is_b = ((t >> 9) & 1) == 1 }
			else if p == 192 {
				// 192 = 64 * 3 -> count multiples of 192 with tiny loop
				q := t >> 6
				rem := q
				for rem >= 6 { rem -= 6 }
				is_b = rem >= 3
			} else if p == 384 {
				// 384 = 128 * 3
				q := t >> 7
				rem := q
				for rem >= 6 { rem -= 6 }
				is_b = rem >= 3
			} else {
				is_b = ((t >> 8) & 1) == 1
			}
		}
		if is_b {
			z := yb ~ fb
			o.z_a = z; o.z_b = z; o.z_coop = z
			o.opt_rel = REL_B
		} else {
			z := xb ~ fa
			o.z_a = z; o.z_b = z; o.z_coop = z
			o.opt_rel = REL_A
		}
	case .H8_EXILE_SEALED:
		// Sealed unfamiliar laws:
		// [0..1024): X AND Y (asymmetric synergy — COOP best, X gives 75%!)
		// [1024..2048): Silent Bloom of Y (A stays 80%, B jumps to 100%)
		// [2048..3072): X XOR Y with bursty noise [2500..2620)
		// [3072..4096): X AND NOT Y (COOP best)
		if t < 1024 {
			z := (xb & yb) ~ fa
			o.z_a = z; o.z_b = z; o.z_coop = z
			o.opt_rel = REL_COOP
		} else if t < 2048 {
			fa_e := flip_pct(&es.rng_na, 51 + (13 if es.noise == .CORRUPTED else 0))
			fb_e := flip_pct(&es.rng_nb, 13 if es.noise == .CORRUPTED else 0)
			o.z_a = xb ~ fa_e
			o.z_coop = o.z_a
			o.z_b = yb ~ fb_e
			o.opt_rel = REL_B
		} else if t < 3072 {
			burst: u64 = 100 if (t >= 2500 && t < 2620) else 0
			fz := flip_pct(&es.rng_na, na_extra + burst)
			z := (xb ~ yb) ~ fz
			o.z_a = z; o.z_b = z; o.z_coop = z
			o.opt_rel = REL_COOP
		} else {
			z := (xb & (1 - yb)) ~ fb
			o.z_a = z; o.z_b = z; o.z_coop = z
			o.opt_rel = REL_COOP
		}
	}
	o.opt_r = OP_REWARD_HIT
	return o
}

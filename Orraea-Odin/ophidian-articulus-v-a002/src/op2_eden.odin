package ophidian_v2

// ============================================================================
// EDEN2 Computational Habitats & Randomized Transition Generators (REC-10, REC-12)
// - Preserves exact H0..H8 historical correspondence fixtures.
// - Adds E0..E7 integer-native transition generators (incl. non-power-of-two
//   and nonharmonic periods) with strictly separated exogenous RNG streams!
// - Adds D0..D3 twin developmental habitats & D_DISC_REL_SHUFFLE (REL_B stable,
//   REL_COOP volatile!).
// - Adds fresh sealed holdout family H8R_EXILE_RECON (distinct from H8!).
// Zero floats, zero `do`, zero `/` or `%` inside `src/*.odin`.
// ============================================================================

Eden2_Stream :: struct {
	hab:          Habitat_Id,
	tgen:         Trans_Gen,
	noise:        Noise_Id,
	period:       u32,  // period for E0/E1/H7 (supports arbitrary non-power-of-two!)
	phase_off:    u32,  // randomized initial phase for E1
	dwell_rem:    u32,  // remaining dwell for E2/E4/E5/E6
	cur_is_b:     bool, // current latent regime for randomized generators
	bloom_e1:     bool, // for H5: false=E0, true=E1
	// Strictly separated exogenous RNG streams (policy NEVER mutates these!)
	rng_in:       u64,
	rng_trans:    u64,
	rng_na:       u64,
	rng_nb:       u64,
	rng_aux:      u64,
	t0_change:    u32,
	// Opportunity metadata (evaluator-only, NEVER exposed to organism!)
	opp_active_b: bool,
}

Eden2_Tick_Out :: struct {
	x_bit:   u8,
	y_bit:   u8,
	x_idx:   u8,
	y_idx:   u8,
	z_a:     u8,
	z_b:     u8,
	z_coop:  u8,
	opt_rel: u8, // evaluator oracle only!
	opt_r:   i32,
	// Exact expected hit probability in Q8 (0..256) per rel for FALSE_RECOGNITION/ADOPTION audits
	exp_hit_q8: [OP2_NUM_RELS]u16,
}

@(private)
flip_pct2 :: #force_inline proc "contextless" (rng: ^u64, pct_thresh_256: u64) -> u8 {
	return 1 if (sm64(rng) & 255) < pct_thresh_256 else 0
}

eden2_init :: proc "contextless" (
	hab: Habitat_Id,
	noise: Noise_Id,
	seed: u64,
	period: u32 = 0,
	bloom_e1: bool = true,
	tgen: Trans_Gen = .HIST_FIXED,
) -> Eden2_Stream {
	es := Eden2_Stream{
		hab       = hab,
		tgen      = tgen,
		noise     = noise,
		period    = period,
		bloom_e1  = bloom_e1,
		rng_in    = mix64(seed ~ 0x1111_0001),
		rng_trans = mix64(seed ~ 0x5555_0005),
		rng_na    = mix64(seed ~ 0x2222_0002),
		rng_nb    = mix64(seed ~ 0x3333_0003),
		rng_aux   = mix64(seed ~ 0x4444_0004),
		t0_change = 0,
	}
	if hab == .H3_METAMORPH { es.t0_change = 2048 }
	if hab == .H4_OUROBOROS { es.t0_change = 1366 }
	if hab == .H5_SILENT_BLOOM { es.t0_change = 1024 }
	if hab == .H8_EXILE_HIST { es.t0_change = 1024 }
	if hab == .H8R_EXILE_RECON { es.t0_change = 768 }

	// Initialize exogenous transition state for E0..E7
	p := period if period > 0 else 257 // non-power-of-two default!
	#partial switch tgen {
	case .E1_RAND_PHASE:
		es.phase_off = small_rem_u32(u32(sm64(&es.rng_trans)), p << 1)
	case .E2_RAND_DWELL:
		es.dwell_rem = 128 + (u32(sm64(&es.rng_trans)) & 255) + (u32(sm64(&es.rng_trans)) & 127)
	case .E4_CLUSTERED:
		es.dwell_rem = 512 + (u32(sm64(&es.rng_trans)) & 255) // start with quiet interval
	case .E5_SLOW_DRIFT:
		es.dwell_rem = 512
	case .E6_ABRUPT:
		es.dwell_rem = 512
	}
	return es
}

// Compute latent regime toggle for E0..E7 transition generators (pure integer!)
@(private)
eden2_next_regime_b :: proc "contextless" (es: ^Eden2_Stream, t: u32) -> bool {
	p := es.period if es.period > 0 else 257
	switch es.tgen {
	case .HIST_FIXED:
		if es.period == 9999 {
			return (t >= 311 && t < 790) || (t >= 920 && t < 1650) || (t >= 2100 && t < 2320) || (t >= 3200 && t < 3800)
		}
		if es.period == 0 { return false }
		if es.period == 1024 { return ((t >> 10) & 1) == 1 }
		if es.period == 512 { return ((t >> 9) & 1) == 1 }
		if es.period == 192 {
			q := t >> 6
			rem := q
			for rem >= 6 { rem -= 6 }
			return rem >= 3
		}
		if es.period == 384 {
			q := t >> 7
			rem := q
			for rem >= 6 { rem -= 6 }
			return rem >= 3
		}
		return small_rem_u32(t, es.period << 1) >= es.period
	case .E0_FIXED_PER:
		return small_rem_u32(t, p << 1) >= p
	case .E1_RAND_PHASE:
		return small_rem_u32(t + es.phase_off, p << 1) >= p
	case .E2_RAND_DWELL:
		if es.dwell_rem == 0 {
			es.cur_is_b = !es.cur_is_b
			es.dwell_rem = 128 + (u32(sm64(&es.rng_trans)) & 255) + (u32(sm64(&es.rng_trans)) & 127)
		} else {
			es.dwell_rem -= 1
		}
		return es.cur_is_b
	case .E3_GEOMETRIC:
		// Memoryless hazard: flip with probability 1/256 per tick (mean dwell = 256!)
		if (sm64(&es.rng_trans) & 255) == 0 {
			es.cur_is_b = !es.cur_is_b
		}
		return es.cur_is_b
	case .E4_CLUSTERED:
		// Quiet spell (~512..767) followed by burst of short 64-tick switches!
		if es.dwell_rem == 0 {
			es.cur_is_b = !es.cur_is_b
			in_cluster := ((t >> 10) & 1) == 1
			if in_cluster {
				es.dwell_rem = 48 + (u32(sm64(&es.rng_trans)) & 63)
			} else {
				es.dwell_rem = 448 + (u32(sm64(&es.rng_trans)) & 255)
			}
		} else {
			es.dwell_rem -= 1
		}
		return es.cur_is_b
	case .E5_SLOW_DRIFT:
		// Period drifts slowly from 512 down toward 128 over 4096 ticks!
		if es.dwell_rem == 0 {
			es.cur_is_b = !es.cur_is_b
			d := i32(512) - i32(min(t, 4096) >> 3)
			if d < 128 { d = 128 }
			es.dwell_rem = u32(d)
		} else {
			es.dwell_rem -= 1
		}
		return es.cur_is_b
	case .E6_ABRUPT:
		// Slow (512) for first half, abruptly fast (96) for second half!
		if es.dwell_rem == 0 {
			es.cur_is_b = !es.cur_is_b
			es.dwell_rem = 512 if t < 2048 else 96
		} else {
			es.dwell_rem -= 1
		}
		return es.cur_is_b
	case .E7_STATIONARY:
		return false
	}
	return false
}

eden2_step :: proc "contextless" (es: ^Eden2_Stream, t: u32) -> (o: Eden2_Tick_Out) {
	in_r := sm64(&es.rng_in)
	xb := u8(in_r & 1)
	yb := u8((in_r >> 1) & 1)
	xi := u8((in_r >> 2) & 0x0E) | xb
	yi := u8((in_r >> 6) & 0x0E) | yb
	o.x_bit = xb; o.y_bit = yb; o.x_idx = xi; o.y_idx = yi

	na_extra: u64 = 26 if es.noise == .CORRUPTED else 0
	nb_extra: u64 = 26 if es.noise == .CORRUPTED else 0
	fa := flip_pct2(&es.rng_na, na_extra)
	fb := flip_pct2(&es.rng_nb, nb_extra)
	base_hi := u16(256 - na_extra)
	base_lo := u16(128)

	switch es.hab {
	case .H0_ECHO, .D0_STILLWATER:
		z := xb ~ fa
		o.z_a = z; o.z_b = z; o.z_coop = z
		o.opt_rel = REL_A
		o.exp_hit_q8 = {base_hi, base_lo, base_hi}
	case .H1_SYNERGIA:
		z := (xb ~ yb) ~ fa
		o.z_a = z; o.z_b = z; o.z_coop = z
		o.opt_rel = REL_COOP
		o.exp_hit_q8 = {base_lo, base_lo, base_hi}
	case .H2_VOID, .D2_DESERT:
		z := u8(sm64(&es.rng_aux) & 1)
		o.z_a = z; o.z_b = z; o.z_coop = z
		o.opt_rel = REL_A
		o.exp_hit_q8 = {base_lo, base_lo, base_lo}
	case .H3_METAMORPH:
		if t < 2048 {
			z := xb ~ fa
			o.z_a = z; o.z_b = z; o.z_coop = z
			o.opt_rel = REL_A
			o.exp_hit_q8 = {base_hi, base_lo, base_hi}
		} else {
			z := yb ~ fb
			o.z_a = z; o.z_b = z; o.z_coop = z
			o.opt_rel = REL_B
			o.exp_hit_q8 = {base_lo, base_hi, base_hi}
		}
	case .H4_OUROBOROS:
		if t < 1366 || t >= 2731 {
			z := xb ~ fa
			o.z_a = z; o.z_b = z; o.z_coop = z
			o.opt_rel = REL_A
			o.exp_hit_q8 = {base_hi, base_lo, base_hi}
		} else {
			z := yb ~ fb
			o.z_a = z; o.z_b = z; o.z_coop = z
			o.opt_rel = REL_B
			o.exp_hit_q8 = {base_lo, base_hi, base_hi}
		}
	case .H5_SILENT_BLOOM:
		// Strict observational equivalence on REL_A: P_{E_0}(H_A) == P_{E_1}(H_A)!
		fa_h5 := flip_pct2(&es.rng_na, 38 + (13 if es.noise == .CORRUPTED else 0))
		za := xb ~ fa_h5
		o.z_a = za
		o.z_coop = za
		ha := u16(256 - (38 + (13 if es.noise == .CORRUPTED else 0)))
		if es.bloom_e1 && t >= 1024 {
			fb_h5 := flip_pct2(&es.rng_nb, 13 if es.noise == .CORRUPTED else 0)
			o.z_b = yb ~ fb_h5
			o.opt_rel = REL_B
			o.exp_hit_q8 = {ha, u16(256 - (13 if es.noise == .CORRUPTED else 0)), ha}
		} else {
			fb_h5 := flip_pct2(&es.rng_nb, 115 + (13 if es.noise == .CORRUPTED else 0))
			o.z_b = yb ~ fb_h5
			o.opt_rel = REL_A
			o.exp_hit_q8 = {ha, u16(256 - (115 + (13 if es.noise == .CORRUPTED else 0))), ha}
		}
	case .H6_FALSE_SPRING:
		fa_h6 := flip_pct2(&es.rng_na, 26 + (26 if es.noise == .CORRUPTED else 0))
		za := xb ~ fa_h6
		o.z_a = za; o.z_coop = za
		ha := u16(256 - (26 + (26 if es.noise == .CORRUPTED else 0)))
		if t >= 1536 && t < 1632 {
			fb_h6 := flip_pct2(&es.rng_nb, 13)
			o.z_b = yb ~ fb_h6
			o.opt_rel = REL_A
			o.exp_hit_q8 = {ha, 243, ha}
		} else {
			o.z_b = u8(sm64(&es.rng_aux) & 1)
			o.opt_rel = REL_A
			o.exp_hit_q8 = {ha, base_lo, ha}
		}
	case .H7_SEASONS, .D1_TEMPEST:
		is_b := eden2_next_regime_b(es, t)
		if is_b {
			z := yb ~ fb
			o.z_a = z; o.z_b = z; o.z_coop = z
			o.opt_rel = REL_B
			o.exp_hit_q8 = {base_lo, base_hi, base_hi}
		} else {
			z := xb ~ fa
			o.z_a = z; o.z_b = z; o.z_coop = z
			o.opt_rel = REL_A
			o.exp_hit_q8 = {base_hi, base_lo, base_hi}
		}
	case .D3_DECEIVER:
		// A is 85% stable; B produces frequent short 32-tick misleading bursts every 256 ticks!
		fa_d3 := flip_pct2(&es.rng_na, 38)
		o.z_a = xb ~ fa_d3
		o.z_coop = o.z_a
		if (t & 255) >= 192 && (t & 255) < 224 {
			o.z_b = yb
			o.exp_hit_q8 = {218, 256, 218}
		} else {
			o.z_b = u8(sm64(&es.rng_aux) & 1)
			o.exp_hit_q8 = {218, 128, 218}
		}
		o.opt_rel = REL_A
	case .D_DISC_REL_SHUFFLE:
		// DISCRIMINATING relationship-specific environment (REC-09 13.7):
		// - REL_A stays ~82% baseline
		// - REL_B stays strictly STABLE 50% (consistently useless -> HIGH viscosity nu_B!)
		// - REL_COOP oscillates between 100% XOR and 50% every 128 ticks (repeatedly productive -> LOW viscosity nu_COOP!)
		fa_dd := flip_pct2(&es.rng_na, 46)
		o.z_a = xb ~ fa_dd
		o.z_b = u8(sm64(&es.rng_aux) & 1)
		coop_on := ((t >> 7) & 1) == 1
		if coop_on {
			o.z_coop = (xb ~ yb) ~ fa
			o.opt_rel = REL_COOP
			o.exp_hit_q8 = {210, 128, base_hi}
		} else {
			o.z_coop = u8(sm64(&es.rng_aux) & 1)
			o.opt_rel = REL_A
			o.exp_hit_q8 = {210, 128, 128}
		}
	case .H8_EXILE_HIST:
		// Historical revealed A001 H8 (correspondence only!)
		if t < 1024 {
			z := (xb & yb) ~ fa
			o.z_a = z; o.z_b = z; o.z_coop = z
			o.opt_rel = REL_COOP
			o.exp_hit_q8 = {192, 192, base_hi}
		} else if t < 2048 {
			fa_e := flip_pct2(&es.rng_na, 51 + (13 if es.noise == .CORRUPTED else 0))
			fb_e := flip_pct2(&es.rng_nb, 13 if es.noise == .CORRUPTED else 0)
			o.z_a = xb ~ fa_e; o.z_coop = o.z_a; o.z_b = yb ~ fb_e
			o.opt_rel = REL_B
			o.exp_hit_q8 = {192, 243, 192}
		} else if t < 3072 {
			burst: u64 = 100 if (t >= 2500 && t < 2620) else 0
			fz := flip_pct2(&es.rng_na, na_extra + burst)
			z := (xb ~ yb) ~ fz
			o.z_a = z; o.z_b = z; o.z_coop = z
			o.opt_rel = REL_COOP
			o.exp_hit_q8 = {128, 128, base_hi}
		} else {
			z := (xb & (1 - yb)) ~ fb
			o.z_a = z; o.z_b = z; o.z_coop = z
			o.opt_rel = REL_COOP
			o.exp_hit_q8 = {192, 192, base_hi}
		}
	case .H8R_EXILE_RECON:
		// FRESH SEALED A002 transfer holdout (DISTINCT laws, non-power-of-two switches,
		// asymmetric burst noise, inverted silent bloom, & mixed synergy!):
		//   [0..768):    X OR Y (COOP best, A/B 75%)
		//   [768..1433): Silent Bloom of COOP (XOR! A stays 82%, B stays 55%, COOP jumps to 98%!)
		//   [1433..2191): Y ONLY with non-stationary noise bursts [1700..1810) (B best!)
		//   [2191..2999): XNOR(X, Y) (COOP best!)
		//   [2999..4096): Alternating nonharmonic X / Y switches (periods 223 / 307!)
		if t < 768 {
			z := (xb | yb) ~ fa
			o.z_a = z; o.z_b = z; o.z_coop = z
			o.opt_rel = REL_COOP
			o.exp_hit_q8 = {192, 192, base_hi}
		} else if t < 1433 {
			fa_r := flip_pct2(&es.rng_na, 46 + (13 if es.noise == .CORRUPTED else 0))
			fb_r := flip_pct2(&es.rng_nb, 115 + (13 if es.noise == .CORRUPTED else 0))
			fc_r := flip_pct2(&es.rng_aux, 6 + (13 if es.noise == .CORRUPTED else 0))
			o.z_a = xb ~ fa_r
			o.z_b = yb ~ fb_r
			o.z_coop = (xb ~ yb) ~ fc_r
			o.opt_rel = REL_COOP
			ha := u16(256 - (46 + (13 if es.noise == .CORRUPTED else 0)))
			hc := u16(256 - (6 + (13 if es.noise == .CORRUPTED else 0)))
			o.exp_hit_q8 = {ha, 128, hc}
		} else if t < 2191 {
			burst: u64 = 90 if (t >= 1700 && t < 1810) else 0
			fz := flip_pct2(&es.rng_nb, nb_extra + burst)
			z := yb ~ fz
			o.z_a = z; o.z_b = z; o.z_coop = z
			o.opt_rel = REL_B
			hb := u16(256 - min(nb_extra + burst, 128))
			o.exp_hit_q8 = {128, hb, hb}
		} else if t < 2999 {
			z := (1 - (xb ~ yb)) ~ fa
			o.z_a = z; o.z_b = z; o.z_coop = z
			o.opt_rel = REL_COOP
			o.exp_hit_q8 = {128, 128, base_hi}
		} else {
			dt := t - 2999
			// Nonharmonic toggle: A for 223 ticks, B for 307 ticks (sum = 530)
			r530 := small_rem_u32(dt, 530)
			if r530 < 223 {
				z := xb ~ fa
				o.z_a = z; o.z_b = z; o.z_coop = z
				o.opt_rel = REL_A
				o.exp_hit_q8 = {base_hi, 128, base_hi}
			} else {
				z := yb ~ fb
				o.z_a = z; o.z_b = z; o.z_coop = z
				o.opt_rel = REL_B
				o.exp_hit_q8 = {128, base_hi, base_hi}
			}
		}
	}
	o.opt_r = OP2_REWARD_HIT
	return o
}

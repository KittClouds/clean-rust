package lacey_a008

// ============================================================================
// REALITY Σ · PANTHEON-LACEY-a008 · CRYODYNAMICA Multi-Factor Stream Envs
// Zero floats, zero do, zero `/` `%`.
// Supports stationary, periodic, adversarial, mixed, and unseen holdout families.
// ============================================================================

Env_Stream_C8 :: struct {
	cfg:        Env_Cfg_C8,
	base_tbl:   u64,
	alt_tbl:    u64,
	cur_tbl:    u64,
	true_mask:  u64,
	rng:        Rng,
	next_shift: i64,
	shift_idx:  i64,
	shifts_cnt: i64,
	d_addr:     [32]u8,
	d_bit:      [32]u8,
	d_fb_bit:   [32]u8,
	d_fb_addr:  [32]u8,
}

make_delta_mask :: proc "contextless" (r: ^Rng, loc_k: u8, s_idx: i64) -> u64 {
	switch loc_k {
	case 0: // single bit
		return u64(1) << (rng_bound(r, 64))
	case 1: // 1 row (8 bits contiguous)
		return row_mask_of(int(s_idx & 7))
	case 2: // noncontiguous 8 bits across all 8 rows
		m: u64 = 0
		for row in 0 ..< 8 { m |= u64(1) << uint(row * 8 + int((int(s_idx) + row * 3) & 7)) }
		return m
	case 3: // distributed 16-bit checkerboard-like mask
		return 0x050A_050A_50A0_50A0 if ((s_idx & 1) == 0) else 0xA050_A050_0A05_0A05
	case 4: // simultaneous 2 independent rows
		r0 := int(s_idx & 7)
		return row_mask_of(r0) | row_mask_of((r0 + 3) & 7)
	}
	return u64(1) << rng_bound(r, 64)
}

env_c8_init :: proc "contextless" (es: ^Env_Stream_C8, cfg: Env_Cfg_C8, seed: u64) {
	es^ = {}
	es.cfg = cfg
	es.rng = rng_seed(seed ~ (u64(cfg.id) * 0x517C_C1B7_2722_0A95) ~ 0xC8C8_0008)
	es.base_tbl = 0x5A3C_96F0_A5C3_690F ~ (rng_u64(&es.rng) & 0x0F0F_0F0F_0F0F_0F0F)
	es.cur_tbl = es.base_tbl
	es.alt_tbl = es.base_tbl ~ make_delta_mask(&es.rng, cfg.locality_k, 1)
	es.true_mask = es.base_tbl ~ es.alt_tbl
	es.next_shift = cfg.dwell if cfg.dwell > 0 else cfg.n_ticks + 10
}

env_c8_tick :: #force_inline proc "contextless" (es: ^Env_Stream_C8, t: i64) -> (truth: u64, raw_addr: u8, obs_bit: u8, true_bit: u8, is_corrupt: bool, is_contra: bool) {
	cfg := &es.cfg
	if cfg.family != .Stationary && cfg.dwell > 0 && t >= es.next_shift {
		es.shift_idx += 1
		es.shifts_cnt += 1
		if cfg.family == .Adversarial {
			// Shorter alternating bursts!
			es.next_shift = t + (cfg.dwell >> 1 if (es.shift_idx & 1) == 0 else cfg.dwell)
		} else {
			es.next_shift = t + cfg.dwell
		}
		if cfg.family == .Periodic && (es.shift_idx & 1) == 0 {
			es.cur_tbl = es.base_tbl
		} else if cfg.gradual {
			// Flip a subset of the locality mask gradually over shifts
			m := make_delta_mask(&es.rng, 0, es.shift_idx) | make_delta_mask(&es.rng, 0, es.shift_idx + 1)
			es.cur_tbl ~= m
		} else {
			m := make_delta_mask(&es.rng, cfg.locality_k, es.shift_idx)
			if cfg.family == .Unseen_Holdout {
				m ~= (u64(1) << uint((es.shift_idx * 17) & 63))
			}
			es.cur_tbl ~= m
		}
		es.true_mask = es.base_tbl ~ es.cur_tbl
	}
	truth = es.cur_tbl
	// Interference biases address locality toward colliding pairs when interf_str > 0
	if cfg.interf_str > 0 && rng_bound(&es.rng, 100) < u32(cfg.interf_str * 15) {
		raw_addr = u8(rng_bound(&es.rng, 8))
	} else {
		raw_addr = u8(rng_bound(&es.rng, 64))
	}
	true_bit = u8((truth >> uint(raw_addr)) & 1)
	obs_bit = true_bit
	if cfg.fb_rel_pct < 100 && rng_bound(&es.rng, 100) >= u32(cfg.fb_rel_pct) {
		obs_bit ~= 1
		is_corrupt = true
	} else if cfg.corrupt_p > 0 && rng_bound(&es.rng, 100) < u32(cfg.corrupt_p) {
		obs_bit ~= 1
		is_corrupt = true
	} else if cfg.contradict_p > 0 && rng_bound(&es.rng, 100) < u32(cfg.contradict_p) {
		obs_bit ~= 1
		is_contra = true
	}
	return
}

package forage

// Zero-float, zero-div, zero-mod hot kernels for Tile 10 FORAGE.
// All arithmetic uses shifts, adds, subtracts, multiplies, and 16-entry Q16 POW2 LUT.

POW2_BASE_Q16 := [16]u32{
	65536, 62757, 60097, 57549, 55109, 52773, 50535, 48393,
	46341, 44376, 42495, 40693, 38968, 37316, 35734, 34219,
}
POW2_NSLOPE_Q16 := [16]u32{
	2779, 2660, 2548, 2440, 2336, 2238, 2142, 2052,
	1965, 1881, 1802, 1725, 1652, 1582, 1515, 1451,
}

frg_pow2_neg_q16 :: proc "contextless" (delta_q12: i64) -> u32 {
	if delta_q12 <= 0 { return 65536 }
	q := u64(delta_q12 >> 12)
	if q >= 17 { return 0 }
	f := u64(delta_q12 & 4095)
	idx := f >> 8
	rem := f & 255
	mant := u64(POW2_BASE_Q16[idx]) - ((u64(POW2_NSLOPE_Q16[idx]) * rem + 128) >> 8)
	if q == 0 { return u32(mant) }
	return u32((mant + (u64(1) << (q - 1))) >> q)
}

frg_pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	c := 0
	v := x
	for v != 0 {
		v &= v - 1
		c += 1
	}
	return c
}

frg_pen_q12_from_mu :: #force_inline proc "contextless" (mu_q8: i32) -> i64 {
	if mu_q8 <= 1024 { return FRG_PEN_LOW_Q12 }
	if mu_q8 <= 2048 { return FRG_PEN_MID_Q12 }
	return FRG_PEN_HIGH_Q12
}

frg_cusum_init :: proc "contextless" (c: ^Frg_Cusum_64, init_mu_q8: i32, settle_dwell: u8, relock_mode: u8) {
	c^ = Frg_Cusum_64{
		mu_q8 = init_mu_q8,
		settle_dwell = settle_dwell,
		relock_mode = relock_mode,
	}
}

// Bug 5 repro: fixed-k CUSUM without baseline adaptation or Huber clipping.
frg_cusum_step_fixed :: proc "contextless" (s_q8: ^i32, err_bits: int, k_q8, h_q8: i32) -> bool {
	s := s_q8^ + (i32(err_bits) << 8) - k_q8
	if s < 0 { s = 0 }
	if s >= h_q8 {
		s_q8^ = 0
		return true
	}
	s_q8^ = s
	return false
}

// Dual-Huber Frozen-Baseline Adaptive Dual-Channel CUSUM (fixes Bug 5 + Bug 6 + HC1 settle dwell).
// Returns: 0 = calm, 2 = slow drift alarm, 3 = fast CONTESTED alarm (check excursion mirror).
frg_cusum_step_dual :: proc "contextless" (c: ^Frg_Cusum_64, err_bits: int) -> u8 {
	e_q8 := i32(err_bits) << 8
	c.last_err_q8 = e_q8

	if c.dwell_left > 0 {
		c.calm_sum_q8 += e_q8
		c.calm_cnt += 1
		c.dwell_left -= 1
		if c.dwell_left == 0 {
			switch c.calm_cnt {
			case 4:  c.mu_q8 = c.calm_sum_q8 >> 2
			case 8:  c.mu_q8 = c.calm_sum_q8 >> 3
			case 16: c.mu_q8 = c.calm_sum_q8 >> 4
			case:    c.mu_q8 = c.calm_sum_q8 >> 5
			}
			c.calm_sum_q8 = 0
			c.calm_cnt = 0
		}
		c.sf_q8 = 0
		c.ss_q8 = 0
		c.exc_sum_q8 = 0
		c.exc_cnt = 0
		c.last_alarm = 0
		return 0
	}

	diff := e_q8 - c.mu_q8
	df := diff
	if df > FRG_HUBER_F_Q8 { df = FRG_HUBER_F_Q8 } else if df < -FRG_HUBER_F_Q8 { df = -FRG_HUBER_F_Q8 }
	ds := diff
	if ds > FRG_HUBER_S_Q8 { ds = FRG_HUBER_S_Q8 } else if ds < -FRG_HUBER_S_Q8 { ds = -FRG_HUBER_S_Q8 }

	nsf := c.sf_q8 + df - FRG_SLACK_F_Q8
	if nsf < 0 { nsf = 0 }
	nss := c.ss_q8 + ds - FRG_SLACK_S_Q8
	if nss < 0 { nss = 0 }

	// Excursion-scoped mirror accumulator: ONLY while nsf > 0 (fixes Bug 6)
	if nsf > 0 {
		c.exc_sum_q8 += e_q8
		c.exc_cnt += 1
	} else {
		c.exc_sum_q8 = 0
		c.exc_cnt = 0
	}

	// Frozen baseline: adapt mu_q8 ONLY when both channels are calm (0)
	if nsf == 0 && nss == 0 {
		c.mu_q8 = c.mu_q8 + ((e_q8 - c.mu_q8) >> 5)
		c.calm_ticks += 1
	} else {
		c.frozen_ticks += 1
	}

	al: u8 = 0
	if nsf >= FRG_H_FAST_Q8 {
		al = FRG_BELNAP_CONTESTED
		c.fast_alarms += 1
		nsf = 0
		nss = 0
		if c.relock_mode != 0 { c.mu_q8 = e_q8 }
	} else if nss >= FRG_H_SLOW_Q8 {
		al = 2
		c.slow_alarms += 1
		nsf = 0
		nss = 0
		c.exc_sum_q8 = 0
		c.exc_cnt = 0
		if c.settle_dwell > 0 {
			c.dwell_left = u32(c.settle_dwell)
			c.calm_sum_q8 = 0
			c.calm_cnt = 0
		} else if c.relock_mode != 0 {
			c.mu_q8 = e_q8
		}
	}

	c.sf_q8 = nsf
	c.ss_q8 = nss
	c.last_alarm = al
	return al
}

// Excursion-scoped mirror check (zero div: sum > cnt * thresh)
frg_check_mirror_excursion :: #force_inline proc "contextless" (exc_sum_q8: i32, exc_cnt: u32, thresh_q8: i32) -> bool {
	if exc_cnt == 0 { return false }
	return i64(exc_sum_q8) > i64(exc_cnt) * i64(thresh_q8)
}

// Split-sample disjoint 64-bit word verification (AF3 fix)
frg_split_sample_escalate :: #force_inline proc "contextless" (err_bits: int, mu_q8: i32) -> bool {
	return (i32(err_bits) << 8) > (mu_q8 + FRG_SPLIT_MARGIN_Q8)
}

// Soft-Minimax V2 active query selection with visit-diversity tie-break and pin quarantine.
// Supports n_hyp <= 64 and n_addr <= 64 with zero heap allocation and zero div or mod.
frg_soft_minimax_pick :: proc "contextless" (
	sigs:      []u64,
	miss:      []i32,
	visits:    []i32,
	quar:      []u8,
	n_hyp:     int,
	n_addr:    int,
	pen_q12:   i64,
	div_shift: uint,
	hard_mode: bool,
	use_div:   bool,
	use_quar:  bool,
) -> int {
	min_m := miss[0]
	for h in 1 ..< n_hyp {
		if miss[h] < min_m { min_m = miss[h] }
	}
	ws: [64]i64
	w_tot: i64 = 0
	for h in 0 ..< n_hyp {
		d := i64(miss[h] - min_m)
		w: i64
		if hard_mode {
			w = 65536 if d == 0 else 0
		} else {
			w = i64(frg_pow2_neg_q16(d * pen_q12))
		}
		ws[h] = w
		w_tot += w
	}
	best_a := -1
	best_cost := i64(1) << 60
	best_vis := i32(1) << 30
	for a in 0 ..< n_addr {
		if use_quar && quar[a] != 0 { continue }
		w1: i64 = 0
		bit := u64(1) << uint(a)
		for h in 0 ..< n_hyp {
			if (sigs[h] & bit) != 0 { w1 += ws[h] }
		}
		w0 := w_tot - w1
		mx := w1 if w1 >= w0 else w0
		cost := ((mx << 4) + (i64(visits[a]) << div_shift)) if use_div else mx
		if cost < best_cost || (cost == best_cost && use_div && visits[a] < best_vis) {
			best_cost = cost
			best_a = a
			best_vis = visits[a]
		}
	}
	if best_a < 0 {
		best_a = 0
		best_vis = visits[0]
		for a in 1 ..< n_addr {
			if visits[a] < best_vis {
				best_vis = visits[a]
				best_a = a
			}
		}
	}
	return best_a
}

// Repeat-contradiction pin quarantine update (Bug 8 + v2 multi-pin jamming defense)
frg_quarantine_update :: proc "contextless" (
	sigs:        []u64,
	miss:        []i32,
	visits:      []i32,
	obs_sum:     []i32,
	quar:        []u8,
	n_hyp:       int,
	addr:        int,
	quar_thresh: i32,
) {
	if visits[addr] < quar_thresh { return }
	best_h := 0
	for h in 1 ..< n_hyp {
		if miss[h] < miss[best_h] { best_h = h }
	}
	pred := i32((sigs[best_h] >> uint(addr)) & 1)
	contra := (visits[addr] - obs_sum[addr]) if pred == 1 else obs_sum[addr]
	if contra >= quar_thresh {
		quar[addr] = 1
	}
}

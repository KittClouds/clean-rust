package qst

// The unsigned comparator: a fading pool per lane that adds up what it sees and has no signs.
Lst_State :: struct {
	pool:         Lanes,
	frozen:       bool,
	crystal_sym:  u8,
	suspicion_u4: u8,
	win_streak:   u8,
	prev_best:    i8,
}

LST_DEFAULT :: Cryo_Config{freeze_streak = 2, thaw_suspicion = 3}

lst_start :: proc "contextless" () -> Lst_State { return {pool = 4, prev_best = -1} }

lst_cryo_step :: proc "contextless" (s: ^Lst_State, chain: ^Qst_Chain, cfg: Cryo_Config, observed: u8) -> (r: Qst_Receipt_64) {
	r.mode = .LST_BASELINE
	r.aux_u64 = u64(observed)
	if s.frozen {
		r.result_u64, r.emitted_sym_u8, r.status = u64(s.crystal_sym), s.crystal_sym, .FROZEN_CRYSTAL
		if observed == s.crystal_sym {
			r.flags_u16 += {.MATCHED}
			if s.suspicion_u4 > 0 { s.suspicion_u4 -= 1 }
		} else if s.suspicion_u4 < 15 {
			s.suspicion_u4 += 1
		}
		r.suspicion_u4_u8 = s.suspicion_u4
		if s.suspicion_u4 >= cfg.thaw_suspicion {
			s^ = lst_start()
			r.status = .THAWED_SHIFT
		}
		seal(&r, chain)
		return
	}
	total, best := i64(0), u8(0)
	for &p in s.pool { p -= p >> 2 }
	s.pool[observed & (N - 1)] += 32
	for p, i in s.pool {
		total += p
		if p > s.pool[best & (N - 1)] { best = u8(i) }
	}
	peak := s.pool[best & (N - 1)]
	r.result_u64, r.emitted_sym_u8, r.peak_mag_u64, r.norm_sq_u64 = u64(best), best, u64(peak), u64(total)
	if peak << 2 >= total * 3 && (s.win_streak == 0 || i8(best) == s.prev_best) {
		s.win_streak += 1
		s.prev_best = i8(best)
		if s.win_streak >= cfg.freeze_streak {
			s.frozen, s.crystal_sym, s.suspicion_u4, s.win_streak = true, best, 0, 0
			r.status = .FROZEN_CRYSTAL
			r.flags_u16 += {.FROZE_NOW}
		}
	} else {
		s.win_streak, s.prev_best = 0, -1
	}
	seal(&r, chain)
	return
}

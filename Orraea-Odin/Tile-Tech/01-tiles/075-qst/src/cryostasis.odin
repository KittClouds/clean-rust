package qst

import "core:math/bits"

Cryo_Config :: struct {
	freeze_streak:   u8, // dominant ticks in a row with the same winner before freezing
	thaw_suspicion:  u8,
	max_epoch_ticks: u8, // coherent ticks before a fresh start; 0 = never. Grover steps only.
	mean_diffusion:  bool, // the transform-free form of the same diffusion. Grover steps only.
}

GROVER_DEFAULT :: Cryo_Config{freeze_streak = 2, thaw_suspicion = 3, max_epoch_ticks = 4}
PARITY_DEFAULT :: Cryo_Config{freeze_streak = 2, thaw_suspicion = 3}

// Largest amplitude a Grover step accepts: the shrunk result is at most 24 times as large.
GROVER_AMP_CEIL :: SAFE_AMP_CEIL >> 5

// One tick of the single-target search; oracle_mask names the lanes the observation supports.
// The tick that thaws still emits the old answer.
qst_grover_cryo_step :: proc "contextless" (s: ^Qst_State, chain: ^Qst_Chain, cfg: Cryo_Config, oracle_mask: u16) -> (r: Qst_Receipt_64) {
	r.mode = .GROVER_CRYO
	r.aux_u64 = u64(oracle_mask)
	if s.frozen {
		r.peak_mag_u64, r.norm_sq_u64 = 1, 1
		frozen_tick(s, &r, cfg, oracle_mask >> s.crystal_sym & 1 == 1)
		seal(&r, chain)
		return
	}
	top := max_abs_amp_zi(&s.re, &s.im)
	if top == 0 || top > GROVER_AMP_CEIL {
		r.status = .REFUSED_ZERO_NORM if top == 0 else .REFUSED_OVERFLOW
		seal(&r, chain)
		return
	}
	phase_kick_zi(&s.re, &s.im, oracle_mask, 2)
	if cfg.mean_diffusion {
		grover_diffuse_mean_zi(&s.re, &s.im)
	} else {
		grover_diffuse_zi(&s.re, &s.im)
		r.wht_ops_u32 = 2
	}
	s.epoch_ticks += 1
	total, peak, best := norm_and_peak_zi(&s.re, &s.im)
	coherent_tick(s, &r, cfg, total, peak, best, peak << 2 >= total * 3)
	if r.status == .COHERENT_ACTIVE && s.win_streak == 0 && cfg.max_epoch_ticks > 0 && s.epoch_ticks >= cfg.max_epoch_ticks {
		prepare_uniform(s)
		s.epoch_ticks = 0
		r.status = .AMBIGUOUS_COHERENT
		r.flags_u16 += {.EPOCH_RESET}
	}
	seal(&r, chain)
	return
}

// Sixteen signs of the parity x -> popcount(x & key), as a mask of the odd ones.
parity_code :: proc "contextless" (key: u8) -> (code: u16) {
	BASIS := [4]u16{0xAAAA, 0xCCCC, 0xF0F0, 0xFF00}
	for b, i in BASIS { code ~= b & -u16(key >> uint(i) & 1) }
	return
}

// Signed inner product of the observed signs with one Walsh row.
parity_dot :: #force_inline proc "contextless" (mask: u16, key: u8) -> i64 {
	return N - 2 * i64(bits.count_ones(mask ~ parity_code(key)))
}

// One tick of the hidden-parity search; bit x of parity_mask is the observed parity of x with the key.
qst_parity_cryo_step :: proc "contextless" (s: ^Qst_State, chain: ^Qst_Chain, cfg: Cryo_Config, parity_mask: u16) -> (r: Qst_Receipt_64) {
	r.mode = .PARITY_CRYO
	r.aux_u64 = u64(parity_mask)
	if s.frozen {
		dot := parity_dot(parity_mask, s.crystal_sym)
		r.peak_mag_u64, r.norm_sq_u64 = u64(dot * dot), N * N
		frozen_tick(s, &r, cfg, abs(dot) >= 10) // up to 3 of 16 signs may be wrong
	} else {
		prepare_uniform(s)
		phase_kick_zi(&s.re, &s.im, parity_mask, 2)
		wht_inplace_zi(&s.re, &s.im)
		r.wht_ops_u32 = 1
		total, peak, best := norm_and_peak_zi(&s.re, &s.im)
		coherent_tick(s, &r, cfg, total, peak, best, peak << 2 >= total)
	}
	seal(&r, chain)
	return
}

@(private)
frozen_tick :: proc "contextless" (s: ^Qst_State, r: ^Qst_Receipt_64, cfg: Cryo_Config, matched: bool) {
	r.result_u64, r.emitted_sym_u8 = u64(s.crystal_sym), s.crystal_sym
	r.status = .FROZEN_CRYSTAL
	if matched {
		r.flags_u16 += {.MATCHED}
		if s.suspicion_u4 > 0 { s.suspicion_u4 -= 1 }
	} else if s.suspicion_u4 < 15 {
		s.suspicion_u4 += 1
	}
	r.suspicion_u4_u8 = s.suspicion_u4
	if s.suspicion_u4 >= cfg.thaw_suspicion {
		s^ = state_uniform()
		r.status = .THAWED_SHIFT
	}
}

@(private)
coherent_tick :: proc "contextless" (s: ^Qst_State, r: ^Qst_Receipt_64, cfg: Cryo_Config, total, peak: i64, best: u8, dominant: bool) {
	r.result_u64, r.emitted_sym_u8 = u64(best), best
	r.norm_sq_u64, r.peak_mag_u64 = u64(total), u64(peak)
	r.epoch_ticks_u8 = s.epoch_ticks
	if !dominant || (s.win_streak != 0 && i8(best) != s.prev_best) {
		s.win_streak, s.prev_best = 0, -1
		return
	}
	s.win_streak += 1
	s.prev_best = i8(best)
	if s.win_streak < cfg.freeze_streak { return }
	s.frozen, s.crystal_sym = true, best
	s.suspicion_u4, s.win_streak, s.epoch_ticks = 0, 0, 0
	prepare_eigenstate(s, best)
	r.status = .FROZEN_CRYSTAL
	r.flags_u16 += {.FROZE_NOW}
}

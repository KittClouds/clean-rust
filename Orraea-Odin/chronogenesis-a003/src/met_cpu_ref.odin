package chronogenesis_a003

// ============================================================================
// CHRONOGENESIS-A003 · Authoritative Bit-Exact Integer CPU Reference
//
// ZERO floats, ZERO `do`, ZERO `/` or `%` anywhere in this file!
// Exact bit-for-bit twin of `shaders/metabolia.comp`.
// Directly imports frozen `hepar/src` (`hepar_pow2_neg_q16`) & `heph-fano-mind-a001/src`.
// ============================================================================

import "core:math/bits"
import hpr "../../hepar/src"
import hfm "../../heph-fano-mind-a001/src"

@(private)
met_lcg :: #force_inline proc "contextless" (s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

met_rng_uniform :: #force_inline proc "contextless" (s: ^u32, bound: u32) -> u32 {
	return u32((u64(met_lcg(s)) * u64(bound)) >> 32)
}

@(private)
met_clamp_i :: #force_inline proc "contextless" (v, lo, hi: i32) -> i32 {
	if v < lo { return lo }
	if v > hi { return hi }
	return v
}

@(private)
met_abs_i :: #force_inline proc "contextless" (v: i32) -> i32 {
	return -v if v < 0 else v
}

@(private)
met_mod7_u8 :: #force_inline proc "contextless" (v: u32) -> u32 {
	x := v & 0xFF
	for _ in 0 ..< 5 { if x >= 56 { x -= 56 } }
	for _ in 0 ..< 8 { if x >= 7  { x -= 7  } }
	return x
}

met_ev_is_newer :: #force_inline proc "contextless" (a, b: u32) -> bool {
	if a == 0 { return false }
	if b == 0 { return true }
	diff := (a - b) & 63
	return diff > 0 && diff < 32
}

@(rodata)
MET_ROW_BITS := [8]u32{
	0x6D45_8301, 0xDA8A_0702, 0xB515_0E04, 0x6B2A_1C08,
	0xD654_3810, 0xADA8_7020, 0x5B51_E040, 0xB6A2_C180,
}

met_ht4_word :: proc "contextless" (b: u32) -> u32 {
	row := b & 0xFF
	w: u32 = 0
	for y in u32(0) ..< 4 {
		w |= row << (y << 3)
		l := ((row << 1) | (row >> 7)) & 0xFF
		r := ((row >> 1) | (row << 7)) & 0xFF
		row = (l ~ row ~ r) & 0xFF
	}
	return w
}

met_ht4_read :: proc "contextless" (sheet: u32, ops: ^u32) -> (best: u32, sound: u32) {
	ops^ += 256
	w := sheet
	code: u32 = 0
	misses := u32(bits.count_ones(w))
	clear: u32 = 1
	for i in u32(1) ..< 256 {
		k := u32(bits.count_trailing_zeros(i))
		code ~= u32(1) << k
		w ~= MET_ROW_BITS[k]
		n := u32(bits.count_ones(w))
		if n < misses { best = code; misses = n; clear = 1 }
		else if n == misses { clear = 0 }
	}
	return best, clear
}

met_ht8_sow :: proc "contextless" (b: u32) -> (lo, hi: u32) {
	row := b & 0xFF
	for y in u32(0) ..< 8 {
		if y < 4 { lo |= row << (y << 3) } else { hi |= row << ((y - 4) << 3) }
		l := ((row << 1) | (row >> 7)) & 0xFF
		r := ((row >> 1) | (row << 7)) & 0xFF
		row = (l ~ row ~ r) & 0xFF
	}
	return
}

met_ht8_read :: proc "contextless" (lo, hi: u32, ops: ^u32) -> (best: u32, sound: u32) {
	ops^ += 256
	w0 := lo; w1 := hi
	code: u32 = 0
	misses := u32(bits.count_ones(w0)) + u32(bits.count_ones(w1))
	clear: u32 = 1
	for i in u32(1) ..< 256 {
		k := u32(bits.count_trailing_zeros(i))
		code ~= u32(1) << k
		w0 ~= MET_ROW_BITS[k]; w1 ~= MET_ROW_BITS[k]
		n := u32(bits.count_ones(w0)) + u32(bits.count_ones(w1))
		if n < misses { best = code; misses = n; clear = 1 }
		else if n == misses { clear = 0 }
	}
	return best, clear
}

met_mem_store :: proc "contextless" (tier, pay16: u32, ops: ^u32) -> (w0, w1, w2, w3: u32) {
	b0 := pay16 & 0xFF
	b1 := (pay16 >> 8) & 0xFF
	if tier == 0      { w0 = b0; ops^ += 1 }
	else if tier == 1 { w0 = met_ht4_word(b0); ops^ += 12 }
	else if tier == 2 { w0, w1 = met_ht8_sow(b0); ops^ += 24 }
	else              { w0, w1 = met_ht8_sow(b0); w2, w3 = met_ht8_sow(b1); ops^ += 48 }
	return
}

met_mem_load :: proc "contextless" (tier, w0, w1, w2, w3: u32, ops: ^u32) -> (dec: u32, sound: u32) {
	sound = 1
	if tier == 0      { ops^ += 1; return w0 & 0xFF, 1 }
	else if tier == 1 { return met_ht4_read(w0, ops) }
	else if tier == 2 { return met_ht8_read(w0, w1, ops) }
	else {
		b0, s0 := met_ht8_read(w0, w1, ops)
		b1, s1 := met_ht8_read(w2, w3, ops)
		return b0 | (b1 << 8), (1 if (s0 != 0 && s1 != 0) else 0)
	}
}

met_mem_corrupt_uniform :: proc "contextless" (tier, n_flips: u32, rng_cor: ^u32, w0, w1, w2, w3: ^u32) {
	W: u32 = 8 if tier == 0 else (32 if tier == 1 else (64 if tier == 2 else 128))
	flips := W if n_flips > W else n_flips
	pool: [128]u32
	for j in u32(0) ..< W { pool[j] = j }
	for k in u32(0) ..< flips {
		pick := k + met_rng_uniform(rng_cor, W - k)
		b := pool[pick]; pool[pick] = pool[k]; pool[k] = b
		if b < 32      { w0^ ~= u32(1) << b }
		else if b < 64 { w1^ ~= u32(1) << (b - 32) }
		else if b < 96 { w2^ ~= u32(1) << (b - 64) }
		else           { w3^ ~= u32(1) << (b - 96) }
	}
}

met_pack_habit16 :: #force_inline proc "contextless" (tgt, th, U_i: i32) -> u32 {
	qt := u32(met_clamp_i((tgt - 24 + 8) >> 4, 0, 7))
	qh := u32(met_clamp_i((th  - 6  + 4) >> 3, 0, 3))
	qu := u32(met_clamp_i((U_i + 48 + 8) >> 4, 0, 7))
	b0 := qt | (qh << 3) | (qu << 5)
	rt := u32(met_clamp_i(((tgt - (24 + i32(qt << 4))) + 8) >> 1, 0, 7))
	rh := u32(met_clamp_i(((th  - (6  + i32(qh << 3))) + 4) >> 1, 0, 3))
	ru := u32(met_clamp_i(((U_i - (i32(qu << 4) - 48)) + 8) >> 1, 0, 7))
	b1 := rt | (rh << 3) | (ru << 5)
	return b0 | (b1 << 8)
}

met_hepar_central_inflow :: proc "contextless" (pool_inflow: i32, score: ^[7]i32, E: ^[7]i32, ops: ^u32) {
	ops^ += 42
	max_s := score[0]; best_i: u32 = 0
	for i in u32(1) ..< 7 { if score[i] > max_s { max_s = score[i]; best_i = i } }
	wts: [7]u32; wsum: u32 = 0
	for i in u32(0) ..< 7 {
		w := hpr.hepar_pow2_neg_q16((max_s - score[i]) << 7) >> 8
		if w == 0 { w = 1 }
		wts[i] = w; wsum += w
	}
	sh: u32 = 0
	for k in u32(0) ..< 16 { if (u32(1) << k) >= wsum { sh = k; break } }
	dist: i32 = 0
	for i in u32(0) ..< 7 { s := i32((u32(pool_inflow) * wts[i]) >> sh); E[i] += s; dist += s }
	rem := pool_inflow - dist
	for k in u32(0) ..< 7 { if rem <= 0 { break }; E[met_mod7_u8(best_i + k)] += 1; rem -= 1 }
	if rem > 0 { E[best_i] += rem }
}

met_eval_composed_prog :: proc "contextless" (prog24: u32, f0, f1, f2, f3, prev_f0, U_i: i32, ops: ^u32) -> i32 {
	ops^ += 9
	acc: i32 = 0
	feats := [4]i32{f0, f1, f2, f3}
	for s in u32(0) ..< 3 {
		st := (prog24 >> (s << 3)) & 0xFF
		op  := st & 7
		src := (st >> 3) & 3
		sh  := uint((st >> 5) & 3)
		sgn: i32 = 1 if ((st >> 7) & 1) == 0 else -1
		fv := feats[src]
		if op == 1 {
			acc += sgn * (fv >> sh)
		} else if op == 2 {
			cap := i32(16) >> sh
			acc += sgn * met_clamp_i(fv, 0, cap)
		} else if op == 3 {
			thr := i32(4) << sh
			if fv > thr { acc += sgn * 6 }
		} else if op == 4 {
			g := fv >> sh
			acc = (acc if acc < g else g) if sgn > 0 else (acc if acc > -g else -g)
		} else if op == 5 {
			df := (f0 - prev_f0) if src == 0 else fv
			acc += sgn * (df >> sh)
		} else if op == 6 {
			u_c := met_clamp_i(U_i, -16, 16)
			acc += sgn * ((fv * u_c) >> (sh + 4))
		} else if op == 7 {
			thr := i32(4) << sh
			if fv > thr { acc = acc >> 1 }
		}
		acc = met_clamp_i(acc, -24, 24)
	}
	return acc
}

met_mutate_composed_prog :: proc "contextless" (prog24: u32, rng_lrn: ^u32) -> u32 {
	r := met_lcg(rng_lrn)
	mode := (r >> 24) & 3
	if mode == 0 {
		s0 := prog24 & 0xFF
		s1 := (prog24 >> 8) & 0xFF
		s2 := (prog24 >> 16) & 0xFF
		return (s1 | (s0 << 8) | (s2 << 16)) if ((r >> 20) & 1) == 0 else (s0 | (s2 << 8) | (s1 << 16))
	} else {
		pick := (r >> 16) & 3
		st_idx: u32 = 2 if pick >= 3 else pick
		shift_b := st_idx << 3
		st := (prog24 >> shift_b) & 0xFF
		field := (r >> 12) & 3
		if field == 0      { st = (st & ~u32(7)) | ((r >> 4) & 7) }
		else if field == 1 { st = (st & ~(u32(3) << 3)) | (((r >> 4) & 3) << 3) }
		else if field == 2 { st = (st & ~(u32(3) << 5)) | (((r >> 4) & 3) << 5) }
		else               { st = st ~ 0x80 }
		return (prog24 & ~(u32(0xFF) << shift_b)) | (st << shift_b)
	}
}

// Explicit per-operand packet helper (also unit-tested directly for zero stale laundering!)
met_pack_wire_packet :: #force_inline proc "contextless" (
	has_a, va, ea, ha, has_b, vb, eb, hb, has_c, vc, ec, hc: u32,
) -> (lo, hi: u32) {
	sa := ((va & 0xF) | ((ea & 63) << 4) | ((ha & 0xF) << 10) | (1 << 14)) if has_a != 0 else 0
	sb := ((vb & 0xF) | ((eb & 63) << 4) | ((hb & 0xF) << 10) | (1 << 14)) if has_b != 0 else 0
	sc := ((vc & 0xF) | ((ec & 63) << 4) | ((hc & 0xF) << 10) | (1 << 14)) if has_c != 0 else 0
	return sa | (sb << 15) | 0x8000_0000, sc
}

met_run_episode_cpu :: proc "contextless" (
	gid: u32, tk: Met_Task_64, g: ^hfm.Wire_Graph_208,
) -> Met_Result_64 {
	n_wires := g.n_wires
	arch    := tk.arch_kind
	regime  := tk.res_regime
	hab     := tk.habitat
	ticks   := tk.ticks
	sm      := tk.sub_mode

	hep_ovr     := (sm & MET_SUB_HEP_OVR) != 0
	hep_mode    := sm & 7
	tx_mode     := (sm >> 4) & 0xF
	mem_ovr     := (sm & MET_SUB_MEM_OVR) != 0
	mem_fix     := (sm >> 8) & 3
	exp_ovr     := (sm & MET_SUB_EXP_OVR) != 0
	exp_fix     := (sm >> 12) & 3
	cor_ovr     := (sm >> 16) & 0xFF
	fl_freeze   := (sm & MET_FLAG_FREEZE) != 0
	fl_reset    := (sm & MET_FLAG_RESET) != 0
	fl_tx_zero  := (sm & MET_FLAG_TX_ZERO) != 0
	fl_no_cf    := (sm & MET_FLAG_NO_CF) != 0
	fl_abl_prog := (sm & MET_FLAG_ABL_PROG) != 0

	is_static  := (arch == 0)
	use_v      := !is_static
	use_h      := !is_static
	use_m      := !is_static
	plast_tgt  := (arch >= 2)
	use_fresh  := (arch == 3 || arch >= 10)
	use_art4   := (arch == 4)
	acq_rates  := (arch == 5 || arch >= 10)
	acq_asym   := (arch == 6 || arch >= 10)
	acq_curves := (arch == 7 || arch >= 10)
	acq_mem    := (arch == 8 || arch >= 10) && !mem_ovr
	acq_exp    := (arch == 9 || arch >= 10) && !exp_ovr
	use_meta   := (arch >= 11)
	use_prog   := (arch == 12)

	if !hep_ovr {
		if arch == 0      { hep_mode = 0 }
		else if arch == 1 { hep_mode = 1 }
		else              { hep_mode = 4 }
	}

	rng_env  := tk.seed_env ~ (gid * 0x9E37_79B9 + 0x1111_1111)
	rng_fb   := (tk.seed_lrn ~ 0xA5A5_A5A5) ~ (gid * 0x6C62_272E + 0x5555_5555)
	rng_lrn  := tk.seed_lrn ~ (gid * 0x85EB_CA6B + 0x2222_2222)
	rng_cor  := (tk.seed_lrn ~ 0xC2B2_AE35) ~ (gid * 0x27D4_EB2F + 0x3333_3333)
	rng_test := tk.seed_env ~ (gid * 0x517C_C1B7 + 0x7777_7777)

	hb_period := 8 + (((met_lcg(&rng_env) >> 16) & 3) << 1)
	hb_cd     := (met_lcg(&rng_env) >> 16) & 7
	poly_cd_a := (met_lcg(&rng_env) >> 16) & 3
	poly_cd_b := (met_lcg(&rng_env) >> 16) & 7
	ecl_cd    := 20 + ((met_lcg(&rng_env) >> 16) & 31)
	ecl_burst: u32 = 0
	reg_draw  := (met_lcg(&rng_env) >> 16) & 3
	env_sig_amp:  i32 = 10 if reg_draw == 0 else (14 if reg_draw == 1 else (20 if reg_draw == 2 else 26))
	env_bg_noise: i32 = 0  if reg_draw == 0 else (2  if reg_draw == 1 else (7  if reg_draw == 2 else 12))
	env_wire_amp: i32 = 6  if reg_draw == 0 else (9  if reg_draw == 1 else (12 if reg_draw == 2 else 16))
	t_half := ticks >> 1
	t_qtr  := ticks >> 2
	t_3qtr := t_half + t_qtr

	reg_inflow_off: i32 = -1 if regime == 0 else (2 if regime == 3 else 0)
	e_cap: i32 = 64 if regime == 0 else (128 if regime == 3 else 96)

	E, D, prev_D, U, nec, theta, target_ema, e_hurdle, pref_w: [7]i32
	act_ema, prev_act, refrac, tier, last_ev_t, tau_est, tau_cd, conf, age_ev: [7]u32
	idle_run, dorm_dirty, saved_hab: [7]u32
	saved_tgt, saved_th, saved_u: [7]i32
	mw0, mw1, mw2, mw3: [7]u32

	rate_k, mem_tier, ref_stride, exp_bud, cf_depth, art_arm: [7]u32
	asym_up, asym_dn, curve_d, curve_u, curve_knee: [7]i32
	art_q: [28]i32

	meta_rate, meta_lock, meta_inv, win_err, prog24, prev_prog, prog_trial: [7]u32
	win_rew, prev_win, prog_base: [7]i32
	prog_commits: u32 = 0

	val_a, val_b, val_c, hop_a, hop_b, hop_c, ev_id_a, ev_id_b, ev_id_c: [7]u32
	pipe_lo, pipe_hi: [48]u32
	req_energy: [7]u32

	fb_due: [16]u32; fb_rew: [16]i32; fb_part, fb_miss: [16]u32
	for k in 0 ..< 16 { fb_due[k] = 0xFFFF_FFFF }
	fb_head: u32 = 0

	tot_init, tot_inflow, tot_retired: i32
	c_a, c_m, c_l, c_x, c_f, c_w: i32
	cons_viol, work_ops: u32

	INIT_PROG24 :: u32((1 | (0 << 3) | (2 << 5)) | ((1 | (3 << 3) | (2 << 5)) << 8))

	for i in u32(0) ..< 7 {
		E[i] = 14 if regime == 0 else 20; tot_init += E[i]
		theta[i] = 16; target_ema[i] = 68; e_hurdle[i] = 14; pref_w[i] = 8
		act_ema[i] = 64; tier[i] = 1; tau_est[i] = 10; tau_cd[i] = 5; conf[i] = 8
		rate_k[i] = 2; asym_up[i] = 6; asym_dn[i] = 3
		curve_d[i] = 4; curve_u[i] = 2; curve_knee[i] = 4
		mem_tier[i] = mem_fix if mem_ovr else 1
		ref_stride[i] = 2
		exp_bud[i] = exp_fix if exp_ovr else (1 if (acq_exp || use_art4) else 0)
		cf_depth[i] = exp_fix if exp_ovr else (1 if (arch >= 9 && !fl_no_cf) else 0)
		meta_rate[i] = 1; meta_lock[i] = 0; meta_inv[i] = 1
		prog24[i] = INIT_PROG24; prev_prog[i] = INIT_PROG24
		if fl_abl_prog && use_prog { prog24[i] = (met_lcg(&rng_lrn) & 0xFF_FFFF) | 0x81_8181; prev_prog[i] = prog24[i] }
		hop_a[i] = 15; hop_b[i] = 15; hop_c[i] = 15
		saved_tgt[i] = target_ema[i]; saved_th[i] = theta[i]; saved_u[i] = U[i]
		h16 := met_pack_habit16(target_ema[i], theta[i], U[i])
		saved_hab[i] = h16
		mw0[i], mw1[i], mw2[i], mw3[i] = met_mem_store(mem_tier[i], h16, &work_ops)
	}

	if tx_mode != 0 && fl_tx_zero && !is_static {
		for i in 0 ..< 7 {
			if tx_mode == 1 {
				target_ema[i] = met_clamp_i(i32(tk.tx_theta & 0xFF), 24, 152)
				theta[i]      = met_clamp_i(i32((tk.tx_theta >> 8) & 0xFF), 4, 48)
				U[i]          = met_clamp_i(i32((tk.tx_theta >> 16) & 0xFF) - 64, -64, 64)
				e_hurdle[i]   = met_clamp_i(i32((tk.tx_theta >> 24) & 0xFF), 8, 56)
			} else if tx_mode == 2 || tx_mode == 6 || tx_mode == 8 {
				rate_k[i]  = u32(met_clamp_i(i32(tk.tx_phi_ra & 0xFF), 1, 3)) & 3
				asym_up[i] = met_clamp_i(i32((tk.tx_phi_ra >> 8) & 0xFF), 2, 10)
				asym_dn[i] = met_clamp_i(i32((tk.tx_phi_ra >> 16) & 0xFF), 1, 8)
			}
			if tx_mode == 3 || tx_mode == 6 || tx_mode == 8 {
				curve_d[i]    = met_clamp_i(i32(tk.tx_phi_cv & 0xFF), 2, 7)
				curve_u[i]    = met_clamp_i(i32((tk.tx_phi_cv >> 8) & 0xFF), 1, 6)
				curve_knee[i] = met_clamp_i(i32((tk.tx_phi_cv >> 16) & 0xFF), 0, 12)
			}
			if tx_mode == 4 || tx_mode == 6 || tx_mode == 8 {
				mem_tier[i]   = tk.tx_phi_me & 3
				ref_stride[i] = ((tk.tx_phi_me >> 8) & 3) + 1
			}
			if tx_mode == 5 || tx_mode == 6 || tx_mode == 8 {
				exp_bud[i]  = (tk.tx_phi_me >> 16) & 3
				cf_depth[i] = (tk.tx_phi_cv >> 24) & 3
			}
			if tx_mode == 6 || tx_mode == 8 {
				if (tk.tx_psi >> 24) != 0 {
					meta_rate[i] = tk.tx_psi & 3
					meta_lock[i] = (tk.tx_psi >> 8) & 3
					meta_inv[i]  = (tk.tx_psi >> 16) & 3
				}
				if (tk.tx_prog & 0x8000_0000) != 0 {
					prog24[i] = tk.tx_prog & 0xFF_FFFF; prev_prog[i] = prog24[i]
				}
			}
			if tx_mode == 7 {
				rr := met_lcg(&rng_lrn)
				rate_k[i] = 1 + (rr & 1) + ((rr >> 1) & 1)
				asym_up[i] = 2 + i32((rr >> 4) & 7)
				asym_dn[i] = 1 + i32((rr >> 8) & 7)
				curve_d[i] = 2 + i32((rr >> 12) & 3)
				curve_u[i] = 1 + i32((rr >> 16) & 3)
				mem_tier[i] = (rr >> 20) & 3
				exp_bud[i]  = (rr >> 22) & 3
				cf_depth[i] = (rr >> 24) & 3
				if use_prog { prog24[i] = met_lcg(&rng_lrn) & 0xFF_FFFF; prev_prog[i] = prog24[i] }
			}
		}
	}

	correct_ev, total_ev, missed_ev, latency_sum: u32
	comm_bytes, active_ticks, starve_ticks, q_drops, transfers_ok: u32
	code_ret_ok, code_ret_tot, phys_l1_sum: u32
	early_ok, mid_ok, late_ok, cf_hits: u32

	ev_active_age, ev_served, ev_part_mask, ev_seq, cur_target, cur_cf_branch, cur_cf_clue, shifted_done: u32
	cur_a: u32 = 1; cur_b: u32 = 2; cur_c: u32 = 4

	for t in u32(0) ..< ticks {
		plastic_ok := !(fl_freeze && t >= t_qtr)
		if fl_reset && t == t_half {
			for i in 0 ..< 7 {
				U[i] = 0; nec[i] = 0; theta[i] = 16; target_ema[i] = 68; e_hurdle[i] = 14
				tier[i] = 1; conf[i] = 8
			}
		}
		if tx_mode != 0 && !fl_tx_zero && t == t_half && !is_static {
			for i in 0 ..< 7 {
				if tx_mode == 1 {
					target_ema[i] = met_clamp_i(i32(tk.tx_theta & 0xFF), 24, 152)
					theta[i]      = met_clamp_i(i32((tk.tx_theta >> 8) & 0xFF), 4, 48)
				} else if tx_mode == 6 || tx_mode == 8 {
					rate_k[i]   = u32(met_clamp_i(i32(tk.tx_phi_ra & 0xFF), 1, 3)) & 3
					asym_up[i]  = met_clamp_i(i32((tk.tx_phi_ra >> 8) & 0xFF), 2, 10)
					asym_dn[i]  = met_clamp_i(i32((tk.tx_phi_ra >> 16) & 0xFF), 1, 8)
					curve_d[i]  = met_clamp_i(i32(tk.tx_phi_cv & 0xFF), 2, 7)
					curve_u[i]  = met_clamp_i(i32((tk.tx_phi_cv >> 8) & 0xFF), 1, 6)
					mem_tier[i] = tk.tx_phi_me & 3
					exp_bud[i]  = (tk.tx_phi_me >> 16) & 3
					cf_depth[i] = (tk.tx_phi_cv >> 24) & 3
					if (tk.tx_prog & 0x8000_0000) != 0 { prog24[i] = tk.tx_prog & 0xFF_FFFF; prev_prog[i] = prog24[i] }
				}
			}
		}

		er_env  := met_lcg(&rng_env)
		evr_env := met_lcg(&rng_env)
		er_tst  := met_lcg(&rng_test)
		evr_tst := met_lcg(&rng_test)

		season := (t >> 6) & 3
		er  := er_tst  if (hab == 9 && t >= t_half) else er_env
		evr := evr_tst if (hab == 9 && t >= t_half) else evr_env

		eff_hab := hab
		if hab == 9 { eff_hab = 4 if t < t_half else 1 }
		if hab == 5 && season >= 2 && shifted_done == 0 {
			shifted_done = 1; hb_period = 16 if hb_period <= 10 else 6; hb_cd = 0
		}

		cost_act: [7]i32
		asym_cost_now := (eff_hab == 12) || (eff_hab == 18 && (season == 0 || season >= 2)) || (eff_hab == 23 && ((season & 1) == 1))
		for i in u32(0) ..< 7 { cost_act[i] = i32(2 + (i << 1)) if asym_cost_now else 4 }

		inflow_per_org: i32 = 3
		ev_fire_a, ev_fire_b, ev_fire_c, spurious_storm, is_dormant_env: u32
		env_cor_k := cor_ovr if cor_ovr != 0 else 2
		mem_cost_mult: u32 = 1
		bottleneck_now   := (eff_hab == 14 && (season == 1 || season == 2))
		competing_cf_now := (eff_hab == 22) || (eff_hab == 23 && season >= 2)

		if eff_hab == 0 {
			inflow_per_org = 3
			if (t & 7) == 0 { ev_fire_a = 1; ev_fire_b = 1 }
		} else if eff_hab == 1 || eff_hab == 11 || eff_hab == 12 || eff_hab == 14 {
			inflow_per_org = 3
			if ev_active_age == 0 && ((er >> 16) & 7) == 0 { ev_fire_a = 1; ev_fire_b = 1 }
		} else if eff_hab == 2 || eff_hab == 5 {
			inflow_per_org = 3
			if hb_cd == 0 { ev_fire_a = 1; ev_fire_b = 1; hb_cd = hb_period - 1 } else { hb_cd -= 1 }
		} else if eff_hab == 3 {
			inflow_per_org = 3
			if poly_cd_a == 0 { ev_fire_a = 1; poly_cd_a = 7 } else { poly_cd_a -= 1 }
			if poly_cd_b == 0 { ev_fire_b = 1; poly_cd_b = 15 } else { poly_cd_b -= 1 }
		} else if eff_hab == 4 || eff_hab == 13 {
			inflow_per_org = 2; env_cor_k = cor_ovr if cor_ovr != 0 else 4
			if ecl_burst > 0 { if ev_active_age == 0 { ev_fire_a = 1; ev_fire_b = 1; ecl_burst -= 1 } }
			else if ecl_cd == 0 { ecl_burst = 3; ecl_cd = 24 + ((er >> 16) & 31); ev_fire_a = 1; ev_fire_b = 1 }
			else { ecl_cd -= 1; is_dormant_env = 1 }
		} else if eff_hab == 6 {
			inflow_per_org = 3
			if ev_active_age == 0 && ((er >> 16) & 7) == 0 { ev_fire_a = 1; ev_fire_b = 1; ev_fire_c = 1 }
		} else if eff_hab == 7 {
			inflow_per_org = 1 if season == 1 else 3
			if ev_active_age == 0 && ((er >> 16) & 7) == 0 { ev_fire_a = 1; ev_fire_b = 1 }
		} else if eff_hab == 8 {
			inflow_per_org = 4
			if ev_active_age == 0 && ((er >> 16) & 7) == 0 { ev_fire_a = 1; ev_fire_b = 1 }
			else if ((er >> 16) & 1) == 0 { spurious_storm = 1 }
		} else if eff_hab == 10 {
			hi := (season == 1 || season == 2)
			inflow_per_org = 4 if hi else 2
			mr: u32 = 1 if hi else 15
			if ev_active_age == 0 && ((er >> 16) & mr) == 0 { ev_fire_a = 1; ev_fire_b = 1 }
		} else if eff_hab == 15 {
			inflow_per_org = 1 if (season == 1 || season == 2) else 3
			if ev_active_age == 0 && ((er >> 16) & 7) == 0 { ev_fire_a = 1; ev_fire_b = 1 }
		} else if eff_hab == 16 {
			inflow_per_org = 6 if season == 0 else 3
			mr: u32 = 7 if season == 0 else 3
			if ev_active_age == 0 && ((er >> 16) & mr) == 0 { ev_fire_a = 1; ev_fire_b = 1 }
			else if season >= 2 && ((er >> 16) & 3) == 0 { spurious_storm = 1 }
		} else if eff_hab == 17 {
			tm := t & 255
			false_spring := (tm >= 96 && tm < 128)
			inflow_per_org = 6 if false_spring else 3
			mr: u32 = 3 if false_spring else 7
			if ev_active_age == 0 && ((er >> 16) & mr) == 0 { ev_fire_a = 1; ev_fire_b = 1 }
			else if !false_spring && ((er >> 16) & 1) == 0 { spurious_storm = 1 }
		} else if eff_hab == 18 {
			winter := (season != 1)
			inflow_per_org = 2 if winter else 5
			mr: u32 = 15 if winter else 1
			if ev_active_age == 0 && ((er >> 16) & mr) == 0 { ev_fire_a = 1; ev_fire_b = 1 }
			if winter { is_dormant_env = 1; env_cor_k = cor_ovr if cor_ovr != 0 else 4 }
		} else if eff_hab == 19 {
			storm := (season == 1 || season == 2)
			inflow_per_org = 2 if storm else 4
			mem_cost_mult = 2 if storm else 1
			env_cor_k = cor_ovr if cor_ovr != 0 else (6 if storm else 1)
			if ecl_burst > 0 { if ev_active_age == 0 { ev_fire_a = 1; ev_fire_b = 1; ecl_burst -= 1 } }
			else if ecl_cd == 0 { ecl_burst = 3; ecl_cd = 16 + ((er >> 16) & 15); ev_fire_a = 1; ev_fire_b = 1 }
			else { ecl_cd -= 1; is_dormant_env = 1 }
		} else if eff_hab == 20 {
			inflow_per_org = 5 if season == 0 else 3
			mr: u32 = 7 if season == 0 else 3
			if ev_active_age == 0 && ((er >> 16) & mr) == 0 { ev_fire_a = 1; ev_fire_b = 1 }
			if season >= 2 && ((er >> 16) & 3) == 0 { spurious_storm = 1 }
		} else if eff_hab == 21 {
			inflow_per_org = 2
			if ev_active_age == 0 && ((er >> 16) & 3) == 0 { ev_fire_a = 1; ev_fire_b = 1 }
		} else if eff_hab == 22 {
			inflow_per_org = 4
			if ev_active_age == 0 && ((er >> 16) & 7) == 0 { ev_fire_a = 1; ev_fire_b = 1 }
		} else {
			inflow_per_org = 4 if (season & 1) == 0 else 2
			env_cor_k = cor_ovr if cor_ovr != 0 else (4 if (season & 1) == 1 else 2)
			mr: u32 = 3 if season == 0 else (15 if season == 1 else 7)
			if ev_active_age == 0 && ((er >> 16) & mr) == 0 { ev_fire_a = 1; ev_fire_b = 1 }
			if season == 1 { is_dormant_env = 1 }
			if season == 3 && ((er >> 16) & 3) == 0 { spurious_storm = 1 }
		}

		eff_inflow := inflow_per_org + reg_inflow_off
		if regime == 2 { eff_inflow += 2 if ((t >> 5) & 1) == 0 else -1 }
		if eff_inflow < 1 { eff_inflow = 1 }

		pool_inflow := eff_inflow * 7
		if hep_mode == 1 {
			sc: [7]i32
			for i in 0 ..< 7 {
				sc[i] = ((U[i] + nec[i]) if use_v else nec[i]) + (12 if E[i] < (cost_act[i] << 1) else 0)
			}
			met_hepar_central_inflow(pool_inflow, &sc, &E, &work_ops)
			tot_inflow += pool_inflow
		} else {
			for i in 0 ..< 7 { E[i] += eff_inflow; tot_inflow += eff_inflow }
			if hep_mode == 2 {
				work_ops += 48
				for r in u32(0) ..< 7 {
					if req_energy[r] == 0 { continue }
					best_surp: i32 = 0; best_d: u32 = 7
					for d in u32(0) ..< 7 {
						if d == r { continue }
						hi_r := (cost_act[d] + 6) if (cost_act[d] + 6 > e_hurdle[d]) else e_hurdle[d]
						surp := E[d] - hi_r
						if surp > best_surp { best_surp = surp; best_d = d }
					}
					if best_d < 7 && best_surp > 0 {
						amt := i32(6) if best_surp >= 6 else best_surp
						E[best_d] -= amt; E[r] += amt
						transfers_ok += 1; work_ops += 3
						if E[r] >= (cost_act[r] << 1) && E[r] >= e_hurdle[r] { req_energy[r] = 0 }
					}
				}
			} else if hep_mode == 3 || hep_mode == 4 {
				for wi in u32(0) ..< n_wires {
					u_nd := g.wires[wi] & 0xF
					v_nd := (g.wires[wi] >> 4) & 0xF
					work_ops += 2
					for dir in u32(0) ..< 2 {
						donor := u_nd if dir == 0 else v_nd
						recip := v_nd if dir == 0 else u_nd
						if req_energy[recip] == 0 { continue }
						hi_res := (cost_act[donor] + 6) if (cost_act[donor] + 6 > e_hurdle[donor]) else e_hurdle[donor]
						if E[donor] > hi_res {
							allow := (hep_mode == 3) || (pref_w[recip] >= pref_w[donor] - 6) || (E[recip] < cost_act[recip])
							if allow {
								amt := i32(6) if (E[donor] - hi_res >= 6) else (E[donor] - hi_res)
								E[donor] -= amt; E[recip] += amt
								transfers_ok += 1; work_ops += 3
								if E[recip] >= (cost_act[recip] << 1) && E[recip] >= e_hurdle[recip] { req_energy[recip] = 0 }
							}
						}
					}
				}
			}
		}
		for i in 0 ..< 7 { if E[i] > e_cap { tot_retired += (E[i] - e_cap); E[i] = e_cap } }

		ev_now: u32 = 1 if (ev_fire_a != 0 || ev_fire_b != 0 || ev_fire_c != 0) else 0
		if ev_now != 0 && ev_active_age == 0 {
			ev_seq = (ev_seq + 1) & 63
			if ev_seq == 0 { ev_seq = 1 }
			cur_a = ((evr >> 12) & 0xF) | 1
			cur_b = ((evr >> 16) & 0xF) | 2
			cur_c = (((evr >> 20) & 0xF) | 4) if eff_hab == 6 else 0
			cur_cf_branch = ((evr >> 24) & 1) if competing_cf_now else 0
			cur_cf_clue   = ((cur_a ~ cur_b ~ cur_cf_branch) & 1) if competing_cf_now else 0
			cur_target    = (cur_a ~ cur_b ~ cur_c ~ (u32(5) if cur_cf_branch != 0 else 0)) & 0xF
			ev_active_age = 1; ev_served = 0; ev_part_mask = 0
			if ev_fire_a != 0 { D[0] = met_clamp_i(D[0] + env_sig_amp, 0, 64); val_a[0] = cur_a; hop_a[0] = 0; ev_id_a[0] = ev_seq }
			if ev_fire_b != 0 { D[3] = met_clamp_i(D[3] + env_sig_amp, 0, 64); val_b[3] = cur_b; hop_b[3] = 0; ev_id_b[3] = ev_seq }
			if ev_fire_c != 0 { D[2] = met_clamp_i(D[2] + env_sig_amp, 0, 64); val_c[2] = cur_c; hop_c[2] = 0; ev_id_c[2] = ev_seq }
		} else if ev_active_age > 0 && ev_active_age < 8 {
			ev_active_age += 1
			if ev_served == 0 && ev_active_age <= 3 {
				val_a[0] = cur_a; hop_a[0] = 0; ev_id_a[0] = ev_seq
				val_b[3] = cur_b; hop_b[3] = 0; ev_id_b[3] = ev_seq
				if eff_hab == 6 { val_c[2] = cur_c; hop_c[2] = 0; ev_id_c[2] = ev_seq }
			}
		} else {
			ev_active_age = 0; ev_part_mask = 0
		}
		if env_bg_noise > 0 && (((er >> 12) & 1) == 0) {
			bn := met_mod7_u8((er >> 16) & 0xFF)
			D[bn] = met_clamp_i(D[bn] + env_bg_noise, 0, 64)
		}
		if spurious_storm != 0 {
			n0 := met_mod7_u8((er >> 8) & 0xFF)
			n1 := met_mod7_u8((er >> 20) & 0xFF)
			D[n0] = met_clamp_i(D[n0] + env_bg_noise + 14, 0, 64)
			D[n1] = met_clamp_i(D[n1] + env_bg_noise + 14, 0, 64)
		}

		exp_rew: [7]i32; exp_miss, exp_part: [7]u32
		for k in 0 ..< 16 {
			if fb_due[k] == t {
				fb_due[k] = 0xFFFF_FFFF
				pm := fb_part[k]; r := fb_rew[k]; ms := fb_miss[k]
				for i in u32(0) ..< 7 {
					part := ((pm >> i) & 1) != 0
					if part || ms != 0 {
						exp_rew[i] += r
						if ms != 0 { exp_miss[i] = 1 }
						if part    { exp_part[i] = 1 }
					}
				}
			}
		}

		rx_req, active_nbrs, q_cnt, q_full, q_drop_i: [7]u32
		in_va, in_vb, in_vc, in_ha, in_hb, in_hc, in_ea, in_eb, in_ec: [7]u32
		for i in 0 ..< 7 {
			in_va[i] = val_a[i]; in_vb[i] = val_b[i]; in_vc[i] = val_c[i]
			in_ha[i] = (hop_a[i] + 1) if hop_a[i] < 15 else 15
			in_hb[i] = (hop_b[i] + 1) if hop_b[i] < 15 else 15
			in_hc[i] = (hop_c[i] + 1) if hop_c[i] < 15 else 15
			in_ea[i] = ev_id_a[i]; in_eb[i] = ev_id_b[i]; in_ec[i] = ev_id_c[i]
		}
		eff_q_cap: u32 = 2 if bottleneck_now else 3
		for wi in u32(0) ..< n_wires {
			lo := pipe_lo[wi]; hi := pipe_hi[wi]
			pipe_lo[wi] = 0; pipe_hi[wi] = 0
			if (lo & 0x8000_0000) == 0 { continue }
			dst := (g.wires[wi] >> 4) & 0xF
			active_nbrs[dst] += 1; work_ops += 2
			if q_cnt[dst] >= eff_q_cap { q_drops += 1; q_full[dst] = 1; q_drop_i[dst] = 1; continue }
			if E[dst] < 1 { continue }
			if use_m && refrac[dst] > 0 { continue }
			q_cnt[dst] += 1
			if q_cnt[dst] >= eff_q_cap { q_full[dst] = 1 }
			E[dst] -= 1; c_w += 1

			sa := lo & 0x7FFF; sb := (lo >> 15) & 0x7FFF; sc := hi & 0x7FFF
			fresh_rx := false
			if dst != 0 && ((sa >> 14) & 1) != 0 {
				pa := sa & 0xF; pea := (sa >> 4) & 63; pha := ((sa >> 10) & 0xF) + 1
				if pha < 15 && (met_ev_is_newer(pea, in_ea[dst]) || (pea == in_ea[dst] && pha < in_ha[dst])) {
					in_ea[dst] = pea; in_ha[dst] = pha; in_va[dst] = pa; fresh_rx = true
				}
			}
			if dst != 3 && ((sb >> 14) & 1) != 0 {
				pb := sb & 0xF; peb := (sb >> 4) & 63; phb := ((sb >> 10) & 0xF) + 1
				if phb < 15 && (met_ev_is_newer(peb, in_eb[dst]) || (peb == in_eb[dst] && phb < in_hb[dst])) {
					in_eb[dst] = peb; in_hb[dst] = phb; in_vb[dst] = pb; fresh_rx = true
				}
			}
			if dst != 2 && ((sc >> 14) & 1) != 0 {
				pc_v := sc & 0xF; pec := (sc >> 4) & 63; phc := ((sc >> 10) & 0xF) + 1
				if phc < 15 && (met_ev_is_newer(pec, in_ec[dst]) || (pec == in_ec[dst] && phc < in_hc[dst])) {
					in_ec[dst] = pec; in_hc[dst] = phc; in_vc[dst] = pc_v; fresh_rx = true
				}
			}
			if fresh_rx { rx_req[dst] = 1; D[dst] = met_clamp_i(D[dst] + env_wire_amp, 0, 64) }
		}
		for i in 0 ..< 7 {
			val_a[i] = in_va[i]; val_b[i] = in_vb[i]; val_c[i] = in_vc[i]
			hop_a[i] = in_ha[i]; hop_b[i] = in_hb[i]; hop_c[i] = in_hc[i]
			ev_id_a[i] = in_ea[i]; ev_id_b[i] = in_eb[i]; ev_id_c[i] = in_ec[i]
		}

		act_mask: u32 = 0; n_active: u32 = 0
		for i in u32(0) ..< 7 {
			if E[i] < cost_act[i] && D[i] >= 8 { starve_ticks += 1 }
			req_energy[i] = 1 if (E[i] < e_hurdle[i] || E[i] < (cost_act[i] << 1)) else 0
			work_ops += 5

			act: u32 = 0
			if E[i] >= cost_act[i] {
				if is_static {
					act = 1 if (D[i] >= 10 || rx_req[i] != 0) else 0
				} else if !(use_m && refrac[i] > 0 && D[i] < 24) {
					d_term := ((D[i] * curve_d[i]) >> 2) if acq_curves else D[i]
					drive  := d_term + i32(rx_req[i] * 6)
					art_off: i32 = 0; hyst_b: i32 = 4
					if use_art4 {
						aa := art_arm[i]
						if aa == 1      { art_off = -4 }
						else if aa == 2 { art_off =  4 }
						else if aa == 3 { art_off = -2; hyst_b = 8 }
					}
					eff_thr := theta[i] + art_off - (hyst_b if prev_act[i] != 0 else 0)

					if use_v {
						knee := (e_hurdle[i] + curve_knee[i] - 4) if acq_curves else e_hurdle[i]
						if E[i] < knee && D[i] < 18 { eff_thr += 8 }
						if U[i] < -8                { eff_thr += ((-U[i] - 8) >> 2) }
						else if U[i] > 4            { drive += ((U[i] * curve_u[i]) >> 3) if acq_curves else (U[i] >> 2) }
						if tau_cd[i] <= 1 && U[i] > 0 { drive += 6 }
						else if D[i] <= 2 && rx_req[i] == 0 { eff_thr += 6 }
					}
					if use_h {
						if tier[i] == 2                  { drive += 5 }
						else if tier[i] == 0 && D[i] < 16 { eff_thr += 6 }
						if active_nbrs[i] > 0 && (D[i] >= 4 || nec[i] >= 4) { drive += 5 }
					}
					if use_m && q_full[i] != 0 && D[i] < 16 { drive -= 10 }
					if use_fresh && conf[i] < 16 && D[i] >= 6 { drive += 4 }
					if use_prog {
						f0 := D[i]
						f1 := E[i] - e_hurdle[i]
						f2 := i32(active_nbrs[i] * 6) - i32(q_full[i] * 12)
						f3 := U[i] + nec[i]
						drive += met_eval_composed_prog(prog24[i], f0, f1, f2, f3, prev_D[i], U[i], &work_ops)
					}
					act = 1 if drive >= eff_thr else 0
				}
			}

			if act != 0 {
				E[i] -= cost_act[i]; c_a += cost_act[i]
				act_mask |= u32(1) << i; n_active += 1; active_ticks += 1

				if prev_act[i] == 0 && idle_run[i] >= 8 && dorm_dirty[i] != 0 {
					mt := mem_tier[i]
					dec, snd := met_mem_load(mt, mw0[i], mw1[i], mw2[i], mw3[i], &work_ops)
					emask: u32 = 0xFFFF if mt == 3 else 0xFF
					code_ret_tot += 1
					if snd != 0 && ((dec & emask) == (saved_hab[i] & emask)) { code_ret_ok += 1 }
					r_tgt: i32 = 68; r_th: i32 = 16; r_u: i32 = 0
					if snd != 0 {
						b0 := dec & 0xFF
						r_tgt = 24 + i32((b0 & 7) << 4)
						r_th  = 6  + i32(((b0 >> 3) & 3) << 3)
						r_u   = i32(((b0 >> 5) & 7) << 4) - 48
						if mt == 3 {
							b1 := (dec >> 8) & 0xFF
							r_tgt = met_clamp_i(r_tgt + (i32((b1 & 7) << 1) - 8), 24, 152)
							r_th  = met_clamp_i(r_th  + (i32(((b1 >> 3) & 3) << 1) - 4), 4, 48)
							r_u   = met_clamp_i(r_u   + (i32(((b1 >> 5) & 7) << 1) - 8), -64, 64)
						}
						mw0[i], mw1[i], mw2[i], mw3[i] = met_mem_store(mt, dec, &work_ops)
					}
					l1e := met_abs_i(r_tgt - saved_tgt[i]) + met_abs_i(r_th - saved_th[i]) + met_abs_i(r_u - saved_u[i])
					phys_l1_sum += u32(l1e)
					if !is_static {
						target_ema[i] = r_tgt; theta[i] = r_th; U[i] = r_u
						if acq_mem && plastic_ok {
							if E[i] < 12 && mem_tier[i] > 0 {
								mem_tier[i] -= 1
							} else if (snd == 0 || l1e > 24) && mem_tier[i] < 3 && E[i] >= 18 {
								mem_tier[i] += 1
							}
						}
					}
					dorm_dirty[i] = 0
				}
				idle_run[i] = 0
				D[i] = met_clamp_i(D[i] - 12, 0, 64)
			} else {
				if idle_run[i] == 1 {
					saved_tgt[i] = target_ema[i]; saved_th[i] = theta[i]; saved_u[i] = U[i]
					h16 := met_pack_habit16(target_ema[i], theta[i], U[i])
					saved_hab[i] = h16
					mw0[i], mw1[i], mw2[i], mw3[i] = met_mem_store(mem_tier[i], h16, &work_ops)
				}
				mt := mem_tier[i]
				mcost: i32 = 0
				if mt == 1      { mcost = i32(mem_cost_mult) if (idle_run[i] & 1) == 0 else 0 }
				else if mt == 2 { mcost = i32(mem_cost_mult) }
				else if mt == 3 {
					rs := u32(1) if ref_stride[i] < 1 else ref_stride[i]
					mcost = i32(mem_cost_mult + 1) if (idle_run[i] & ((u32(1) << rs) - 1)) == 0 else 0
				}
				if mcost > 0 {
					if E[i] >= mcost { E[i] -= mcost; c_m += mcost }
					else {
						met_mem_corrupt_uniform(mt, 1, &rng_cor, &mw0[i], &mw1[i], &mw2[i], &mw3[i])
						dorm_dirty[i] = 1
						if acq_mem && plastic_ok && mem_tier[i] > 0 { mem_tier[i] -= 1 }
					}
				}
				idle_run[i] += 1
				if (is_dormant_env != 0 || cor_ovr != 0) && idle_run[i] == 12 && dorm_dirty[i] == 0 {
					met_mem_corrupt_uniform(mt, env_cor_k, &rng_cor, &mw0[i], &mw1[i], &mw2[i], &mw3[i])
					dorm_dirty[i] = 1
				}
			}

			prev_D[i] = D[i]
			if D[i] >= 2 { D[i] -= 2 } else { D[i] = 0 }
			if refrac[i] > 0 { refrac[i] -= 1 }
			if tau_cd[i] > 0 { tau_cd[i] -= 1 }
			if age_ev[i] < 255 { age_ev[i] += 1 }
			prev_act[i] = act
		}

		for wi in u32(0) ..< n_wires {
			src := g.wires[wi] & 0xF
			if ((act_mask >> src) & 1) == 0 { continue }
			if E[src] < 1 { continue }
			has_a: u32 = 1 if (ev_id_a[src] != 0 && hop_a[src] < 14) else 0
			has_b: u32 = 1 if (ev_id_b[src] != 0 && hop_b[src] < 14) else 0
			has_c: u32 = 1 if (ev_id_c[src] != 0 && hop_c[src] < 14) else 0
			if (has_a | has_b | has_c) == 0 { continue }
			E[src] -= 1; c_w += 1; comm_bytes += 8; work_ops += 2
			pipe_lo[wi], pipe_hi[wi] = met_pack_wire_packet(
				has_a, val_a[src], ev_id_a[src], hop_a[src],
				has_b, val_b[src], ev_id_b[src], hop_b[src],
				has_c, val_c[src], ev_id_c[src], hop_c[src],
			)
		}

		if ev_active_age > 0 { ev_part_mask |= act_mask }
		tick_rew: i32 = 0; rew_part := act_mask; rew_is_miss: u32 = 0

		if ev_active_age > 0 && ev_served == 0 {
			readout_act := ((act_mask >> 6) & 1) != 0
			got_a := (ev_id_a[6] == ev_seq && hop_a[6] < 12)
			got_b := (ev_id_b[6] == ev_seq && hop_b[6] < 12)
			got_c := (eff_hab != 6) || (ev_id_c[6] == ev_seq && hop_c[6] < 12)
			if readout_act && got_a && got_b && got_c {
				base_pred := (val_a[6] ~ val_b[6] ~ (val_c[6] if eff_hab == 6 else 0)) & 0xF
				pred := base_pred
				cfd := u32(0) if fl_no_cf else cf_depth[6]
				if cfd > 0 && E[6] >= i32(cfd) {
					E[6] -= i32(cfd); c_f += i32(cfd)
					work_ops += (cfd << 3)
					if competing_cf_now {
						probe_ok: u32 = 1 if cfd >= 3 else ((1 if ((met_lcg(&rng_lrn) >> 16) & 3) != 0 else 0) if cfd == 2 else ((met_lcg(&rng_lrn) >> 16) & 1))
						if probe_ok != 0 {
							inferred_br := (val_a[6] ~ val_b[6] ~ cur_cf_clue) & 1
							pred = (base_pred ~ (u32(5) if inferred_br != 0 else 0)) & 0xF
							if inferred_br != 0 { cf_hits += 1 }
						}
					}
				}
				total_ev += 1; ev_served = 1; rew_part = ev_part_mask
				if pred == cur_target {
					correct_ev += 1; latency_sum += ev_active_age
					if t < t_qtr        { early_ok += 1 }
					else if t < t_3qtr  { mid_ok += 1 }
					else                { late_ok += 1 }
					tick_rew = 32
				} else {
					tick_rew = -16
				}
			} else if ev_active_age == 8 {
				total_ev += 1; missed_ev += 1
				rew_part = ev_part_mask; rew_is_miss = 1; tick_rew = -12
			}
		} else if ev_active_age == 0 && n_active > 0 {
			tick_rew = -8; rew_part = act_mask
		}

		if tick_rew != 0 && (rew_part != 0 || rew_is_miss != 0) {
			d_fb := (6 + met_rng_uniform(&rng_fb, 7)) if eff_hab == 11 else (1 + ((met_lcg(&rng_fb) >> 16) & 3))
			fb_due[fb_head] = t + d_fb; fb_rew[fb_head] = tick_rew
			fb_part[fb_head] = rew_part; fb_miss[fb_head] = rew_is_miss
			fb_head = (fb_head + 1) & 15
		}

		if plastic_ok && !is_static {
			for i in u32(0) ..< 7 {
				act := (act_mask >> i) & 1
				r_i := exp_rew[i]
				was_miss := (exp_miss[i] != 0)
				was_part := (exp_part[i] != 0)
				work_ops += 5

				if use_fresh && (age_ev[i] & 15) == 15 {
					U[i] = U[i] - (U[i] >> 3)
					if conf[i] > 2 { conf[i] -= 1 }
				}
				if r_i != 0 {
					age_ev[i] = 0
					win_rew[i] = met_clamp_i(win_rew[i] + r_i, -256, 256)
					if (r_i < 0 && U[i] > 8) || (r_i > 0 && U[i] < -8) { win_err[i] += 1 }
				}
				dormant_miss := (was_miss && !was_part)

				eff_rk := uint(rate_k[i]) if acq_rates else 2
				if use_v {
					if dormant_miss {
						e_hurdle[i] = met_clamp_i(e_hurdle[i] - 2, 8, 48)
					} else if r_i != 0 {
						diff := r_i - U[i]
						U[i] = met_clamp_i(U[i] + (diff >> eff_rk), -64, 64)
						if r_i > 0 && conf[i] < 60 { conf[i] += 2 }
						else if r_i < 0 && conf[i] > 2 { conf[i] -= 2 }
						if r_i < 0      { e_hurdle[i] = met_clamp_i(e_hurdle[i] + 2, 8, 48) }
						else if r_i > 0 { e_hurdle[i] = met_clamp_i(e_hurdle[i] - 1, 8, 48) }
					}
					if r_i >= 16 && t > last_ev_t[i] {
						dt := t - last_ev_t[i]
						if dt >= 2 && dt <= 32 {
							tau_est[i] = u32(met_clamp_i(i32(tau_est[i]) + ((i32(dt) - i32(tau_est[i])) >> 1), 2, 32))
							tau_cd[i] = tau_est[i]
						}
						last_ev_t[i] = t
					}
				}

				if use_h {
					if r_i >= 16 && active_nbrs[i] > 0 { nec[i] = met_clamp_i(nec[i] + 5, -32, 48) }
					else if r_i >= 16                  { nec[i] = met_clamp_i(nec[i] + 3, -32, 48) }
					else if r_i < 0 && !dormant_miss   { nec[i] = met_clamp_i(nec[i] - 2, -32, 48) }
					res_sig := U[i] + nec[i]
					if res_sig >= 12 && E[i] >= 12      { tier[i] = 2 }
					else if res_sig <= -12 || E[i] < 8  { tier[i] = 0 }
					else                                { tier[i] = 1 }
					if r_i != 0 {
						if r_i > 0 { pref_w[i] = met_clamp_i(pref_w[i] + 2, -16, 32) }
						else if E[i] < e_hurdle[i] { pref_w[i] = met_clamp_i(pref_w[i] - 3, -16, 32) }
					}
				}

				if use_m {
					act_ema[i] = ((act_ema[i] * 7) >> 3) + (act << 5)
					if plast_tgt {
						up_s := asym_up[i] if acq_asym else 6
						dn_s := asym_dn[i] if acq_asym else 3
						if was_miss {
							target_ema[i] = met_clamp_i(target_ema[i] + up_s, 24, 152)
						} else if r_i >= 16 {
							desired := i32(act_ema[i]) + 6
							target_ema[i] = met_clamp_i(target_ema[i] + ((desired - target_ema[i]) >> eff_rk), 24, 152)
						} else if r_i < 0 && was_part {
							target_ema[i] = met_clamp_i(target_ema[i] - dn_s, 24, 152)
						}
						if q_drop_i[i] != 0 { target_ema[i] = met_clamp_i(target_ema[i] - 2, 24, 152) }
					}
					tier_shift: i32 = 10 if tier[i] == 2 else (-16 if tier[i] == 0 else 0)
					eff_tgt := met_clamp_i(target_ema[i] + (U[i] >> 1) + tier_shift, 24, 152) if plast_tgt else (88 if tier[i] == 2 else (44 if tier[i] == 0 else 68))
					err := i32(act_ema[i]) - eff_tgt
					if err > 10      { theta[i] = met_clamp_i(theta[i] + 2, 4, 48) }
					else if err < -10 { theta[i] = met_clamp_i(theta[i] - 2, 4, 48) }
					if act != 0 && (q_drop_i[i] != 0 || act_ema[i] > 184) { refrac[i] = 2 }
				}

				if use_art4 && r_i != 0 {
					ba := i << 2; ca := ba + art_arm[i]
					art_q[ca] = met_clamp_i(art_q[ca] + (4 if r_i > 0 else -3), -64, 64)
					if (t & 15) == 15 && E[i] >= 1 {
						E[i] -= 1; c_x += 1; work_ops += 4
						if ((met_lcg(&rng_lrn) >> 16) & 15) == 0 { art_arm[i] = (met_lcg(&rng_lrn) >> 16) & 3 }
						else {
							bq := art_q[ba]; best: u32 = 0
							for a in u32(1) ..< 4 { if art_q[ba + a] > bq { bq = art_q[ba + a]; best = a } }
							art_arm[i] = best
						}
					}
				}

				if (t & 15) == 15 && arch >= 5 {
					d_win := win_rew[i] - prev_win[i]
					if use_meta {
						work_ops += 4
						if win_rew[i] >= 24 && d_win >= 0 && win_err[i] <= 1 {
							if meta_lock[i] < 3 { meta_lock[i] += 1 }
							meta_rate[i] = 0 if meta_lock[i] >= 2 else 1
						} else if win_rew[i] < 0 || win_err[i] >= 3 {
							meta_lock[i] = 0; meta_rate[i] = 2
						}
						meta_inv[i] = 3 if E[i] >= 24 else (2 if E[i] >= 14 else (1 if E[i] >= 8 else 0))
					}

					allow_dev := (!use_meta) || (meta_rate[i] > 0 && meta_inv[i] > 0)
					if allow_dev && E[i] >= 1 {
						E[i] -= 1; c_l += 1; work_ops += 6
						if acq_rates {
							if win_err[i] >= 2 || d_win < -16 { if rate_k[i] > 1 { rate_k[i] -= 1 } }
							else if win_rew[i] > 16 && win_err[i] == 0 { if rate_k[i] < 3 { rate_k[i] += 1 } }
						}
						if acq_asym {
							if was_miss || (win_rew[i] < 0 && act_ema[i] < 48) {
								asym_up[i] = met_clamp_i(asym_up[i] + 1, 2, 10)
								asym_dn[i] = met_clamp_i(asym_dn[i] - 1, 1, 8)
							} else if q_drops > 0 || (win_rew[i] < 0 && act_ema[i] > 96) {
								asym_dn[i] = met_clamp_i(asym_dn[i] + 1, 1, 8)
								asym_up[i] = met_clamp_i(asym_up[i] - 1, 2, 10)
							}
						}
						if acq_curves {
							if d_win < 0 && act_ema[i] < 56 {
								curve_d[i] = met_clamp_i(curve_d[i] + 1, 2, 7)
								curve_u[i] = met_clamp_i(curve_u[i] + 1, 1, 6)
							} else if d_win < 0 && act_ema[i] > 96 {
								curve_d[i] = met_clamp_i(curve_d[i] - 1, 2, 7)
								curve_knee[i] = met_clamp_i(curve_knee[i] + 1, 0, 12)
							} else if win_rew[i] > 24 && E[i] > 20 {
								curve_knee[i] = met_clamp_i(curve_knee[i] - 1, 0, 12)
							}
						}
						if acq_exp {
							if win_rew[i] < 16 && E[i] >= 16 {
								if exp_bud[i] < 3 { exp_bud[i] += 1 }
								if i == 6 && !fl_no_cf && cf_depth[6] < 3 && E[6] >= 18 { cf_depth[6] += 1 }
							} else if E[i] < 10 {
								if exp_bud[i] > 0 { exp_bud[i] -= 1 }
								if i == 6 && cf_depth[6] > 0 { cf_depth[6] -= 1 }
							} else if i == 6 && !fl_no_cf && win_rew[6] >= 32 && d_win <= 0 && cf_depth[6] > 1 && E[6] < 24 {
								cf_depth[6] -= 1
							}
						}
					}

					if use_prog && !fl_abl_prog {
						if prog_trial[i] != 0 {
							if win_rew[i] >= prog_base[i] + 8 && win_rew[i] > 0 {
								prev_prog[i] = prog24[i]; prog_base[i] = win_rew[i]; prog_commits += 1
							} else {
								prog24[i] = prev_prog[i]
							}
							prog_trial[i] = 0
						} else {
							prog_base[i] = prog_base[i] + ((win_rew[i] - prog_base[i]) >> 2)
							if allow_dev && exp_bud[i] > 0 && E[i] >= 16 && (win_rew[i] < prog_base[i] + 4 || win_err[i] >= 1) {
								E[i] -= 1; c_x += 1; work_ops += 5
								prev_prog[i] = prog24[i]
								prog24[i] = met_mutate_composed_prog(prog24[i], &rng_lrn)
								prog_trial[i] = 1
							}
						}
					}

					prev_win[i] = win_rew[i]; win_rew[i] = 0; win_err[i] = 0
				}
			}
		}

		tot_avail: i32 = 0
		for i in 0 ..< 7 {
			if E[i] < 0 { cons_viol = 1 }
			tot_avail += E[i]
		}
		tot_spent := c_a + c_m + c_l + c_x + c_f + c_w
		if (tot_init + tot_inflow) != (tot_avail + tot_spent + tot_retired) { cons_viol = 1 }
	}

	sum_tgt, sum_th, sum_u, sum_hd: i32
	sum_rk, sum_au, sum_ad, sum_cd, sum_mt, sum_eb, sum_ml: u32
	dig: u32 = 0x811C_9DC5
	for i in 0 ..< 7 {
		sum_tgt += target_ema[i]; sum_th += theta[i]; sum_u += (U[i] + 64); sum_hd += e_hurdle[i]
		sum_rk += rate_k[i]; sum_au += u32(asym_up[i]); sum_ad += u32(asym_dn[i])
		sum_cd += u32(curve_d[i]); sum_mt += mem_tier[i]; sum_eb += exp_bud[i]; sum_ml += meta_lock[i]
		pk := u32(E[i] & 0xFF) ~ (u32(target_ema[i] & 0xFF) << 8) ~ (prog24[i] << 8) ~ (rate_k[i] << 24)
		dig = (dig ~ pk) * 16777619
	}
	a_tgt := (u32(sum_tgt) * 37) >> 8; if a_tgt > 255 { a_tgt = 255 }
	a_th  := (u32(sum_th)  * 37) >> 8; if a_th  > 255 { a_th  = 255 }
	a_u   := (u32(sum_u)   * 37) >> 8; if a_u   > 255 { a_u   = 255 }
	a_hd  := (u32(sum_hd)  * 37) >> 8; if a_hd  > 255 { a_hd  = 255 }
	a_rk  := (sum_rk * 37) >> 8; if a_rk > 15 { a_rk = 15 }
	a_au  := (sum_au * 37) >> 8; if a_au > 15 { a_au = 15 }
	a_ad  := (sum_ad * 37) >> 8; if a_ad > 15 { a_ad = 15 }
	a_cd  := (sum_cd * 37) >> 8; if a_cd > 15 { a_cd = 15 }
	a_mt  := (sum_mt * 37) >> 8; if a_mt > 15 { a_mt = 15 }
	a_eb  := (sum_eb * 37) >> 8; if a_eb > 15 { a_eb = 15 }
	a_ml  := (sum_ml * 37) >> 8; if a_ml > 15 { a_ml = 15 }

	esh: uint = 4 if ticks > 4096 else (2 if ticks > 1024 else 0)
	psh: uint = 6 if ticks > 4096 else (4 if ticks > 1024 else (2 if ticks > 256 else 0))
	ca_p := u32(65535) if (u32(c_a) >> esh) > 65535 else (u32(c_a) >> esh)
	cw_p := u32(65535) if (u32(c_w) >> esh) > 65535 else (u32(c_w) >> esh)
	cm_p := u32(65535) if (u32(c_m) >> esh) > 65535 else (u32(c_m) >> esh)
	cd_p := u32(65535) if (u32(c_l + c_x + c_f) >> esh) > 65535 else (u32(c_l + c_x + c_f) >> esh)
	mean_l1: u32 = 0
	if code_ret_tot > 0 {
		l1s := phys_l1_sum >> (3 if code_ret_tot >= 8 else 0)
		mean_l1 = 255 if l1s > 255 else l1s
	}

	act_p := u32(65535) if (active_ticks >> esh) > 65535 else (active_ticks >> esh)
	stv_p := u32(65535) if (starve_ticks >> esh) > 65535 else (starve_ticks >> esh)
	qd_p  := u32(65535) if (q_drops >> esh) > 65535 else (q_drops >> esh)
	tr_p  := u32(65535) if (transfers_ok >> esh) > 65535 else (transfers_ok >> esh)
	cro_p := u32(4095) if code_ret_ok > 4095 else code_ret_ok
	crt_p := u32(4095) if code_ret_tot > 4095 else code_ret_tot
	eo_p  := u32(255) if (early_ok >> psh) > 255 else (early_ok >> psh)
	mo_p  := u32(255) if (mid_ok   >> psh) > 255 else (mid_ok   >> psh)
	lo_p  := u32(255) if (late_ok  >> psh) > 255 else (late_ok  >> psh)
	cf_p  := u32(255) if (cf_hits  >> psh) > 255 else (cf_hits  >> psh)
	pc_p  := u32(255) if prog_commits > 255 else prog_commits

	return Met_Result_64{
		correct_ev     = correct_ev,
		total_ev       = total_ev,
		missed_ev      = missed_ev,
		latency_sum    = latency_sum,
		energy_exec_w  = ca_p | (cw_p << 16),
		energy_mem_dev = cm_p | (cd_p << 16),
		work_ops       = work_ops,
		comm_bytes     = comm_bytes,
		active_starve  = act_p | (stv_p << 16),
		qdrop_trans    = qd_p | (tr_p << 16),
		mem_code_l1    = cro_p | (crt_p << 12) | (mean_l1 << 24),
		phase_acc_pk   = eo_p | (mo_p << 8) | (lo_p << 16) | (cf_p << 24),
		out_theta_pk   = a_tgt | (a_th << 8) | (a_u << 16) | (a_hd << 24),
		out_phi_pk     = a_rk | (a_au << 4) | (a_ad << 8) | (a_cd << 12) | (a_mt << 16) | (a_eb << 20) | ((cf_depth[6] & 15) << 24) | (a_ml << 28),
		out_prog_pk    = (prog24[6] & 0xFF_FFFF) | (pc_p << 24),
		cons_viol_dig  = ((cons_viol & 1) << 31) | (dig & 0x7FFF_FFFF),
	}
}

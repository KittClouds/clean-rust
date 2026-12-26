package chronogenesis_a002

// ============================================================================
// CHRONOGENESIS-A002 · Authoritative Bit-Exact Integer CPU Reference
//
// ZERO floats, ZERO `do`, ZERO `/` or `%` anywhere in this file!
// Exact bit-for-bit twin of `shaders/allostasis.comp`.
// Directly imports frozen `hepar/src` (`hepar_pow2_neg_q16`) and `heph-fano-mind-a001/src`.
// ============================================================================

import "core:math/bits"
import hpr "../../hepar/src"
import hfm "../../heph-fano-mind-a001/src"

@(private)
al_lcg :: #force_inline proc "contextless" (s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

// Exact bit-for-bit match to GLSL `umulExtended(lcg(s), bound, msb, lsb) -> msb`!
al_rng_uniform :: #force_inline proc "contextless" (s: ^u32, bound: u32) -> u32 {
	return u32((u64(al_lcg(s)) * u64(bound)) >> 32)
}

@(private)
al_clamp_i :: #force_inline proc "contextless" (v, lo, hi: i32) -> i32 {
	if v < lo { return lo }
	if v > hi { return hi }
	return v
}

@(private)
al_mod7_u8 :: #force_inline proc "contextless" (v: u32) -> u32 {
	x := v & 0xFF
	for _ in 0 ..< 5 { if x >= 56 { x -= 56 } }
	for _ in 0 ..< 8 { if x >= 7  { x -= 7  } }
	return x
}

al_ev_is_newer :: #force_inline proc "contextless" (a, b: u32) -> bool {
	if a == 0 { return false }
	if b == 0 { return true }
	diff := (a - b) & 63
	return diff > 0 && diff < 32
}

@(rodata)
AL_ROW_BITS := [8]u32{
	0x6D45_8301, 0xDA8A_0702, 0xB515_0E04, 0x6B2A_1C08,
	0xD654_3810, 0xADA8_7020, 0x5B51_E040, 0xB6A2_C180,
}

al_ht4_word :: proc "contextless" (b: u32) -> u32 {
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

al_ht4_read :: proc "contextless" (sheet: u32, ops: ^u32) -> (best: u32, sound: u32) {
	ops^ += 256
	w := sheet
	code: u32 = 0
	misses := u32(bits.count_ones(w))
	clear: u32 = 1
	for i in u32(1) ..< 256 {
		k := u32(bits.count_trailing_zeros(i))
		code ~= u32(1) << k
		w ~= AL_ROW_BITS[k]
		n := u32(bits.count_ones(w))
		if n < misses { best = code; misses = n; clear = 1 }
		else if n == misses { clear = 0 }
	}
	return best, clear
}

al_ht8_sow :: proc "contextless" (b: u32) -> (lo, hi: u32) {
	row := b & 0xFF
	for y in u32(0) ..< 8 {
		if y < 4 { lo |= row << (y << 3) } else { hi |= row << ((y - 4) << 3) }
		l := ((row << 1) | (row >> 7)) & 0xFF
		r := ((row >> 1) | (row << 7)) & 0xFF
		row = (l ~ row ~ r) & 0xFF
	}
	return
}

al_ht8_read :: proc "contextless" (lo, hi: u32, ops: ^u32) -> (best: u32, sound: u32) {
	ops^ += 256
	w0 := lo; w1 := hi
	code: u32 = 0
	misses := u32(bits.count_ones(w0)) + u32(bits.count_ones(w1))
	clear: u32 = 1
	for i in u32(1) ..< 256 {
		k := u32(bits.count_trailing_zeros(i))
		code ~= u32(1) << k
		w0 ~= AL_ROW_BITS[k]; w1 ~= AL_ROW_BITS[k]
		n := u32(bits.count_ones(w0)) + u32(bits.count_ones(w1))
		if n < misses { best = code; misses = n; clear = 1 }
		else if n == misses { clear = 0 }
	}
	return best, clear
}

al_mat_store :: proc "contextless" (mkind, payload16, key: u32, ops: ^u32) -> (w0, w1, w2, w3: u32) {
	v0 := payload16 & 0xFF
	v1 := (payload16 >> 8) & 0xFF
	switch mkind {
	case 0: w0 = v0; ops^ += 1
	case 1: w0 = v0 | (v0 << 8) | (v0 << 16) | ((v0 ~ 0xA5) << 24); ops^ += 4
	case 2: w0 = al_ht4_word(v0); ops^ += 12
	case 3: w0, w1 = al_ht8_sow(v0); ops^ += 24
	case 4:
		f := hfm.hfm_feistel16_fwd(v0 | ((v0 ~ 0x5A) << 8), key)
		w0 = f | ((f ~ 0xFFFF) << 16); ops^ += 12
	case:
		w0, w1 = al_ht8_sow(v0)
		w2, w3 = al_ht8_sow(v1)
		ops^ += 48
	}
	return
}

al_mat_load :: proc "contextless" (mkind, w0, w1, w2, w3, key: u32, ops: ^u32) -> (dec: u32, sound: u32) {
	sound = 1
	switch mkind {
	case 0: ops^ += 1; return w0 & 0xFF, 1
	case 1:
		ops^ += 6
		a := w0 & 0xFF; b := (w0 >> 8) & 0xFF; c := (w0 >> 16) & 0xFF
		return (a & b) | (a & c) | (b & c), 1
	case 2: return al_ht4_read(w0, ops)
	case 3: return al_ht8_read(w0, w1, ops)
	case 4:
		ops^ += 12
		f0 := w0 & 0xFFFF; f1 := (w0 >> 16) ~ 0xFFFF
		u0 := hfm.hfm_feistel16_inv(f0, key)
		if ((u0 >> 8) & 0xFF) == ((u0 & 0xFF) ~ 0x5A) { return u0 & 0xFF, 1 }
		u1 := hfm.hfm_feistel16_inv(f1, key)
		if ((u1 >> 8) & 0xFF) == ((u1 & 0xFF) ~ 0x5A) { return u1 & 0xFF, 1 }
		return 0, 0
	case:
		b0, s0 := al_ht8_read(w0, w1, ops)
		b1, s1 := al_ht8_read(w2, w3, ops)
		return b0 | (b1 << 8), (1 if (s0 != 0 && s1 != 0) else 0)
	}
}

// Exact Uniform Fisher-Yates Sampling Without Replacement (bit-exact with GLSL!)
al_mat_corrupt_uniform :: proc "contextless" (mkind, n_flips: u32, rng_cor: ^u32, w0, w1, w2, w3: ^u32) {
	W: u32 = 8 if mkind == 0 else (64 if mkind == 3 else (128 if mkind == 5 else 32))
	flips := W if n_flips > W else n_flips
	pool: [128]u32
	for j in u32(0) ..< W { pool[j] = j }
	for k in u32(0) ..< flips {
		pick := k + al_rng_uniform(rng_cor, W - k)
		b := pool[pick]
		pool[pick] = pool[k]
		pool[k] = b
		if b < 32      { w0^ ~= u32(1) << b }
		else if b < 64 { w1^ ~= u32(1) << (b - 32) }
		else if b < 96 { w2^ ~= u32(1) << (b - 64) }
		else           { w3^ ~= u32(1) << (b - 96) }
	}
}

al_pack_habit :: #force_inline proc "contextless" (target_ema, theta_i, U_i: i32, art_pref, tau_est_i, conf_i: u32) -> u32 {
	qt := u32(al_clamp_i((target_ema - 24 + 8) >> 4, 0, 7))
	qh := u32(al_clamp_i((theta_i - 6 + 4) >> 3, 0, 3))
	qu := u32(al_clamp_i((U_i + 32 + 8) >> 4, 0, 3))
	qp := art_pref & 1
	b0 := qt | (qh << 3) | (qu << 5) | (qp << 7)
	b1 := (u32(al_clamp_i(i32(tau_est_i) - 2, 0, 15)) & 0xF) | ((u32(al_clamp_i(i32(conf_i) >> 2, 0, 15)) & 0xF) << 4)
	return b0 | (b1 << 8)
}

al_hepar_central_distribute :: proc "contextless" (pool_inflow: i32, score: ^[7]i32, E: ^[7]i32, ops: ^u32) {
	ops^ += 42
	max_s := score[0]
	best_i: u32 = 0
	for i in u32(1) ..< 7 { if score[i] > max_s { max_s = score[i]; best_i = i } }
	wts: [7]u32
	wsum: u32 = 0
	for i in u32(0) ..< 7 {
		gap := (max_s - score[i]) << 7
		w := hpr.hepar_pow2_neg_q16(gap) >> 8
		if w == 0 { w = 1 }
		wts[i] = w; wsum += w
	}
	sh: u32 = 0
	for k in u32(0) ..< 16 { if (u32(1) << k) >= wsum { sh = k; break } }
	distributed: i32 = 0
	for i in u32(0) ..< 7 {
		share := i32((u32(pool_inflow) * wts[i]) >> sh)
		E[i] += share; distributed += share
	}
	rem := pool_inflow - distributed
	for k in u32(0) ..< 7 {
		if rem <= 0 { break }
		E[al_mod7_u8(best_i + k)] += 1; rem -= 1
	}
	if rem > 0 { E[best_i] += rem }
}

al_decide_organ :: proc "contextless" (
	arch: u32, use_v, use_h, use_m: bool,
	cost_act_i, E_i, D_i, U_i, nec_i, theta_i, hyst_i, e_hurdle_i, art_thr_off_i: i32,
	prev_act, refrac_i, tier_i, tau_cd_i, conf_i, rx_req_i, active_nbrs_i, q_full_i: u32,
) -> u32 {
	if E_i < cost_act_i { return 0 }
	if arch == 10 { return 1 if (D_i >= 10 || rx_req_i != 0) else 0 }
	if use_m && refrac_i > 0 && D_i < 24 { return 0 }

	drive := D_i + i32(rx_req_i * 6)
	eff_thr := theta_i + art_thr_off_i - (hyst_i if prev_act != 0 else 0)

	if use_v {
		if E_i < e_hurdle_i && D_i < 18 { eff_thr += 8 }
		if U_i < -8                     { eff_thr += ((-U_i - 8) >> 2) }
		else if U_i > 4                 { drive += (U_i >> 2) }
		if tau_cd_i <= 1 && U_i > 0     { drive += 6 }
		else if D_i <= 2 && rx_req_i == 0 { eff_thr += 6 }
	}
	if use_h {
		if tier_i == 2                  { drive += 5 }
		else if tier_i == 0 && D_i < 16 { eff_thr += 6 }
		if active_nbrs_i > 0 && (D_i >= 4 || nec_i >= 4) { drive += 5 }
	}
	if use_m {
		if q_full_i != 0 && D_i < 16 { drive -= 10 }
	}
	if arch == 8 && conf_i < 16 && D_i >= 6 { drive += 4 }
	return 1 if drive >= eff_thr else 0
}

Al_Trace_Tick :: struct {
	tick:       u32,
	act_mask:   u32,
	q_drops:    u32,
	transfers:  u32,
	target_sum: i32,
	theta_sum:  i32,
	hurdle_sum: i32,
	u_sum:      i32,
}

al_run_episode_cpu :: proc "contextless" (
	gid: u32, tk: Al_Task_32, g: ^hfm.Wire_Graph_208, trace: []Al_Trace_Tick = nil,
) -> Al_Result_64 {
	n_wires  := g.n_wires
	arch     := tk.arch_kind
	mkind    := tk.mat_kind
	hab      := tk.habitat
	ticks    := tk.ticks
	sub_mode := tk.sub_mode

	flag_freeze     := (sub_mode & AL_FLAG_FREEZE) != 0
	flag_reset_mid  := (sub_mode & AL_FLAG_RESET_MID) != 0
	flag_ch_sparse  := (sub_mode & AL_FLAG_CHILD_SPARSE) != 0
	flag_ch_dense   := (sub_mode & AL_FLAG_CHILD_DENSE) != 0
	flag_transplant := (sub_mode & AL_FLAG_TRANSPLANT) != 0

	donor_tgt: u32 = 0; donor_th: u32 = 0; donor_u: i32 = 0
	art_mode := u32(0) if flag_transplant else (sub_mode & 0xF)
	hep_raw  := u32(0) if flag_transplant else ((sub_mode >> 4) & 0xF)
	hep_ovr  := (hep_raw & 8) != 0
	hep_mode := hep_raw & 7
	fac_ovr  := u32(0) if flag_transplant else ((sub_mode >> 8) & 0xF)
	cor_k    := u32(2) if flag_transplant else ((sub_mode >> 16) & 0xFF)
	if cor_k == 0 { cor_k = 4 if (sub_mode & AL_FLAG_EXTRA_CORR) != 0 else 2 }
	if flag_transplant {
		donor_tgt = sub_mode & 0xFF
		donor_th  = (sub_mode >> 8) & 0xFF
		donor_u   = i32((sub_mode >> 16) & 0xFF) - 64
	}

	use_v, use_h, use_m: bool
	plastic_target, plastic_vitalis, plastic_hepar: bool
	asym_plast := (arch == 7)
	use_fresh_unc := (arch == 8)
	use_articulus := (arch == 9 || art_mode != 0)
	if arch == 9 && art_mode == 0 { art_mode = 5 }

	if (fac_ovr & 8) != 0 {
		use_v = (fac_ovr & 1) != 0
		use_h = (fac_ovr & 2) != 0
		use_m = (fac_ovr & 4) != 0
		if arch >= 3 && arch <= 9 {
			plastic_target  = (arch == 3 || arch >= 6)
			plastic_vitalis = (arch == 4 || arch >= 6)
			plastic_hepar   = (arch == 5 || arch >= 6)
		}
	} else if arch == 1 {
		use_v = true; use_h = true
		if !hep_ovr && hep_mode == 0 { hep_mode = 1 }
	} else if arch == 2 {
		use_v = true; use_h = true; use_m = true
		if !hep_ovr && hep_mode == 0 { hep_mode = 1 }
	} else if arch == 3 {
		use_v = true; use_h = true; use_m = true; plastic_target = true
		if !hep_ovr && hep_mode == 0 { hep_mode = 3 }
	} else if arch == 4 {
		use_v = true; use_h = true; use_m = true; plastic_vitalis = true
		if !hep_ovr && hep_mode == 0 { hep_mode = 3 }
	} else if arch == 5 {
		use_v = true; use_h = true; use_m = true; plastic_hepar = true
		if !hep_ovr && hep_mode == 0 { hep_mode = 3 }
	} else if arch >= 6 && arch <= 9 {
		use_v = true; use_h = true; use_m = true
		plastic_target = true; plastic_vitalis = true; plastic_hepar = true
		if !hep_ovr && hep_mode == 0 { hep_mode = 3 }
	}
	if arch == 10 { use_v = false; use_h = false; use_m = false; hep_mode = 0 }

	rng_env  := tk.seed_env ~ (gid * 0x9E37_79B9 + 0x1111_1111)
	rng_fb   := (tk.seed_lrn ~ 0xA5A5_A5A5) ~ (gid * 0x6C62_272E + 0x5555_5555)
	rng_lrn  := tk.seed_lrn ~ (gid * 0x85EB_CA6B + 0x2222_2222)
	rng_cor  := (tk.seed_lrn ~ 0xC2B2_AE35) ~ (gid * 0x27D4_EB2F + 0x3333_3333)
	rng_int  := (tk.seed_env ~ 0x1656_67B1) ~ (gid * 0x94D0_49BB + 0x4444_4444)
	rng_test := tk.seed_env ~ (gid * 0x517C_C1B7 + 0x7777_7777)

	hb_period := 8 + (((al_lcg(&rng_env) >> 16) & 3) << 1)
	hb_cd     := (al_lcg(&rng_env) >> 16) & 7
	poly_cd_a := (al_lcg(&rng_env) >> 16) & 3
	poly_cd_b := (al_lcg(&rng_env) >> 16) & 7
	t_half    := ticks >> 1
	t_qtr     := ticks >> 2
	t_switch  := t_qtr + ((al_lcg(&rng_env) >> 16) & (t_half - 1))
	t_fam_s   := t_qtr + ((al_lcg(&rng_env) >> 16) & (t_qtr - 1))
	t_fam_e   := t_fam_s + t_qtr
	ecl_cd    := 24 + ((al_lcg(&rng_env) >> 16) & 31)
	ecl_burst: u32 = 0
	reg_draw  := (al_lcg(&rng_env) >> 16) & 3
	env_sig_amp:  i32 = 10 if reg_draw == 0 else (14 if reg_draw == 1 else (20 if reg_draw == 2 else 28))
	env_bg_noise: i32 = 0  if reg_draw == 0 else (2  if reg_draw == 1 else (8  if reg_draw == 2 else 14))
	env_wire_amp: i32 = 6  if reg_draw == 0 else (9  if reg_draw == 1 else (12 if reg_draw == 2 else 16))
	child_env: u32 = 4 if flag_ch_sparse else (0 if flag_ch_dense else (4 if ((al_lcg(&rng_env) >> 16) & 1) != 0 else 0))

	cost_act: [7]i32
	for i in u32(0) ..< 7 { cost_act[i] = i32(2 + (i << 1)) if hab == 12 else 4 }

	E, D, U, nec, theta, hyst, target_ema, e_hurdle, pref_w: [7]i32
	refrac_len, prev_act, refrac, tier, act_ema, last_ev_t, tau_est, tau_cd, conf, age_ev: [7]u32
	idle_run, dorm_dirty, saved_habit: [7]u32
	art_arm, art_cd: [7]u32
	art_q: [28]i32
	art_n: [28]u32
	val_a, val_b, val_c, hop_a, hop_b, hop_c, ev_id_a, ev_id_b, ev_id_c: [7]u32
	mw0, mw1, mw2, mw3: [7]u32

	tot_init, tot_inflow, tot_spent, tot_retired: i32
	cons_viol, work_ops: u32

	for i in u32(0) ..< 7 {
		E[i] = 20; tot_init += 20
		theta[i] = 16; hyst[i] = 4; target_ema[i] = 68
		e_hurdle[i] = (cost_act[i] + 6) if (cost_act[i] + 6 > 12) else 12
		pref_w[i] = 8; refrac_len[i] = 2; tier[i] = 1; act_ema[i] = 64
		tau_est[i] = 10; tau_cd[i] = 5; conf[i] = 8; art_cd[i] = 12
		hop_a[i] = 15; hop_b[i] = 15; hop_c[i] = 15
		hb_init := al_pack_habit(target_ema[i], theta[i], U[i], art_arm[i], tau_est[i], conf[i])
		saved_habit[i] = hb_init
		mw0[i], mw1[i], mw2[i], mw3[i] = al_mat_store(mkind, hb_init, 0x41 + i, &work_ops)
	}

	pipe_val: [48]u32
	req_energy: [7]u32
	fb_due: [16]u32; fb_rew: [16]i32; fb_part: [16]u32; fb_is_miss: [16]u32
	for k in 0 ..< 16 { fb_due[k] = 0xFFFF_FFFF }
	fb_head: u32 = 0

	correct_ev, total_ev, missed_ev, latency_sum: u32
	comm_bytes, active_ticks, starve_ticks, q_drops, transfers_ok: u32
	habit_ret_ok, habit_ret_tot: u32
	early_ok, early_ev, late_ok, late_ev, late_act, coal_hits, post_dorm_hits, post_dorm_cd: u32

	ev_active_age, ev_served, ev_part_mask, ev_seq, cur_target, shifted_done: u32
	cur_a: u32 = 1; cur_b: u32 = 2; cur_c: u32 = 4

	for t in u32(0) ..< ticks {
		plastic_ok := !(flag_freeze && t >= t_qtr)
		if flag_reset_mid && t == t_half {
			for i in 0 ..< 7 {
				U[i] = 0; nec[i] = 0; theta[i] = 16; target_ema[i] = 68; e_hurdle[i] = 24
				tier[i] = 1; tau_est[i] = 10; conf[i] = 8; art_arm[i] = 0
			}
		}
		if flag_transplant && t == t_half && donor_tgt > 0 {
			for i in 0 ..< 7 {
				target_ema[i] = i32(donor_tgt)
				theta[i]      = i32(donor_th)
				U[i]          = donor_u
			}
		}
		int_step := al_lcg(&rng_int)

		er_env  := al_lcg(&rng_env)
		evr_env := al_lcg(&rng_env)
		er_tst  := al_lcg(&rng_test)
		evr_tst := al_lcg(&rng_test)

		eff_hab := hab
		use_test_rng := false
		if hab == 9 {
			if t < t_half { eff_hab = child_env } else { eff_hab = 1; use_test_rng = true }
		}
		if hab == 5 && t >= t_switch && shifted_done == 0 {
			shifted_done = 1
			hb_period = 16 if hb_period <= 10 else 6
			hb_cd = 0
		}
		er  := er_tst  if use_test_rng else er_env
		evr := evr_tst if use_test_rng else evr_env

		inflow_per_org: i32 = 3
		ev_fire_a, ev_fire_b, ev_fire_c, spurious_storm, is_dormant_env: u32
		bottleneck_now := (hab == 14 && t >= t_qtr && t < (t_qtr + t_half))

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
			inflow_per_org = 2
			if ecl_burst > 0 {
				if ev_active_age == 0 { ev_fire_a = 1; ev_fire_b = 1; ecl_burst -= 1 }
			} else if ecl_cd == 0 {
				ecl_burst = 3; ecl_cd = 28 + ((er >> 16) & 31); ev_fire_a = 1; ev_fire_b = 1
			} else {
				ecl_cd -= 1; is_dormant_env = 1
			}
		} else if eff_hab == 6 {
			inflow_per_org = 3
			if ev_active_age == 0 && ((er >> 16) & 7) == 0 { ev_fire_a = 1; ev_fire_b = 1; ev_fire_c = 1 }
		} else if eff_hab == 7 {
			in_fam := (t >= t_fam_s && t < t_fam_e)
			inflow_per_org = 1 if in_fam else 3
			if ev_active_age == 0 && ((er >> 16) & 7) == 0 { ev_fire_a = 1; ev_fire_b = 1 }
		} else if eff_hab == 8 {
			inflow_per_org = 4
			if ev_active_age == 0 && ((er >> 16) & 7) == 0 { ev_fire_a = 1; ev_fire_b = 1 }
			else if ((er >> 16) & 1) == 0 { spurious_storm = 1 }
		} else {
			high_rate := (t >= t_qtr && t < (t_qtr + t_half))
			inflow_per_org = 4 if high_rate else 2
			mask_r: u32 = 1 if high_rate else 15
			if ev_active_age == 0 && ((er >> 16) & mask_r) == 0 { ev_fire_a = 1; ev_fire_b = 1 }
		}

		pool_inflow := inflow_per_org * 7
		if hep_mode == 1 {
			score: [7]i32
			for i in 0 ..< 7 {
				need_b: i32 = 12 if E[i] < (cost_act[i] << 1) else 0
				score[i] = ((U[i] + nec[i]) if use_v else nec[i]) + need_b
			}
			al_hepar_central_distribute(pool_inflow, &score, &E, &work_ops)
			tot_inflow += pool_inflow
		} else {
			for i in 0 ..< 7 { E[i] += inflow_per_org; tot_inflow += inflow_per_org }
			if hep_mode == 2 || hep_mode == 3 {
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
							allow_tx := (hep_mode == 2) || (pref_w[recip] >= pref_w[donor] - 6) || (E[recip] < cost_act[recip])
							if allow_tx {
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
		for i in 0 ..< 7 { if E[i] > 96 { tot_retired += (E[i] - 96); E[i] = 96 } }

		ev_now: u32 = 1 if (ev_fire_a != 0 || ev_fire_b != 0 || ev_fire_c != 0) else 0
		if ev_now != 0 && ev_active_age == 0 {
			ev_seq = (ev_seq + 1) & 63
			if ev_seq == 0 { ev_seq = 1 }
			cur_a = ((evr >> 12) & 0xF) | 1
			cur_b = ((evr >> 16) & 0xF) | 2
			cur_c = (((evr >> 20) & 0xF) | 4) if eff_hab == 6 else 0
			cur_target = (cur_a ~ cur_b ~ cur_c) & 0xF
			ev_active_age = 1; ev_served = 0; ev_part_mask = 0
			if ev_fire_a != 0 { D[0] = al_clamp_i(D[0] + env_sig_amp, 0, 64); val_a[0] = cur_a; hop_a[0] = 0; ev_id_a[0] = ev_seq }
			if ev_fire_b != 0 { D[3] = al_clamp_i(D[3] + env_sig_amp, 0, 64); val_b[3] = cur_b; hop_b[3] = 0; ev_id_b[3] = ev_seq }
			if ev_fire_c != 0 { D[2] = al_clamp_i(D[2] + env_sig_amp, 0, 64); val_c[2] = cur_c; hop_c[2] = 0; ev_id_c[2] = ev_seq }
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
			bn := al_mod7_u8((er >> 16) & 0xFF)
			D[bn] = al_clamp_i(D[bn] + env_bg_noise, 0, 64)
		}
		if spurious_storm != 0 {
			n0 := al_mod7_u8((er >> 8) & 0xFF)
			n1 := al_mod7_u8((er >> 20) & 0xFF)
			D[n0] = al_clamp_i(D[n0] + env_bg_noise + 14, 0, 64)
			D[n1] = al_clamp_i(D[n1] + env_bg_noise + 14, 0, 64)
		}

		exp_rew: [7]i32; exp_was_miss, exp_was_part: [7]u32
		for k in 0 ..< 16 {
			if fb_due[k] == t {
				fb_due[k] = 0xFFFF_FFFF
				pm := fb_part[k]; r := fb_rew[k]; ms := fb_is_miss[k]
				for i in u32(0) ..< 7 {
					part := ((pm >> i) & 1) != 0
					if part || ms != 0 {
						exp_rew[i] += r
						if ms != 0 { exp_was_miss[i] = 1 }
						if part    { exp_was_part[i] = 1 }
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
			pk := pipe_val[wi]; pipe_val[wi] = 0
			if pk == 0 { continue }
			dst := (g.wires[wi] >> 4) & 0xF
			active_nbrs[dst] += 1; work_ops += 2
			if q_cnt[dst] >= eff_q_cap { q_drops += 1; q_full[dst] = 1; q_drop_i[dst] = 1; continue }
			if E[dst] < 1 { continue }
			if use_m && refrac[dst] > 0 { continue }
			q_cnt[dst] += 1
			if q_cnt[dst] >= eff_q_cap { q_full[dst] = 1 }
			E[dst] -= 1; tot_spent += 1

			pa := pk & 0xF; pb := (pk >> 4) & 0xF; pc_v := (pk >> 8) & 0xF
			pe := (pk >> 12) & 63; ph := ((pk >> 18) & 0xF) + 1; pmask := (pk >> 22) & 7
			fresh_rx := false
			if dst != 0 && (pmask & 1) != 0 && ph < 15 {
				if al_ev_is_newer(pe, in_ea[dst]) || (pe == in_ea[dst] && ph < in_ha[dst]) {
					in_ea[dst] = pe; in_ha[dst] = ph; in_va[dst] = pa; fresh_rx = true
				}
			}
			if dst != 3 && (pmask & 2) != 0 && ph < 15 {
				if al_ev_is_newer(pe, in_eb[dst]) || (pe == in_eb[dst] && ph < in_hb[dst]) {
					in_eb[dst] = pe; in_hb[dst] = ph; in_vb[dst] = pb; fresh_rx = true
				}
			}
			if dst != 2 && (pmask & 4) != 0 && ph < 15 {
				if al_ev_is_newer(pe, in_ec[dst]) || (pe == in_ec[dst] && ph < in_hc[dst]) {
					in_ec[dst] = pe; in_hc[dst] = ph; in_vc[dst] = pc_v; fresh_rx = true
				}
			}
			if fresh_rx {
				rx_req[dst] = 1
				D[dst] = al_clamp_i(D[dst] + env_wire_amp, 0, 64)
			}
		}
		for i in 0 ..< 7 {
			val_a[i] = in_va[i]; val_b[i] = in_vb[i]; val_c[i] = in_vc[i]
			hop_a[i] = in_ha[i]; hop_b[i] = in_hb[i]; hop_c[i] = in_hc[i]
			ev_id_a[i] = in_ea[i]; ev_id_b[i] = in_eb[i]; ev_id_c[i] = in_ec[i]
		}

		act_mask: u32 = 0; n_active: u32 = 0
		if post_dorm_cd > 0 { post_dorm_cd -= 1 }

		for i in u32(0) ..< 7 {
			if E[i] < cost_act[i] && D[i] >= 8 { starve_ticks += 1 }
			req_energy[i] = 1 if (E[i] < e_hurdle[i] || E[i] < (cost_act[i] << 1)) else 0
			art_off: i32 = 0
			art_hyst_off: i32 = 0
			if use_articulus {
				aa := art_arm[i]
				if aa == 1      { art_off = -4; refrac_len[i] = 1 }
				else if aa == 2 { art_off =  4; refrac_len[i] = 3 }
				else if aa == 3 { art_off = -2; art_hyst_off = 4; refrac_len[i] = 2 }
				else            { art_off =  0; refrac_len[i] = 2 }
			}
			work_ops += 4
			act := al_decide_organ(
				arch, use_v, use_h, use_m,
				cost_act[i], E[i], D[i], U[i], nec[i],
				theta[i], hyst[i] + art_hyst_off, e_hurdle[i], art_off,
				prev_act[i], refrac[i], tier[i], tau_cd[i],
				conf[i], rx_req[i], active_nbrs[i], q_full[i],
			)
			if act != 0 {
				E[i] -= cost_act[i]; tot_spent += cost_act[i]
				act_mask |= u32(1) << i; n_active += 1; active_ticks += 1
				if t >= t_half { late_act += 1 }

				if prev_act[i] == 0 && idle_run[i] >= 8 && dorm_dirty[i] != 0 {
					dec, snd := al_mat_load(mkind, mw0[i], mw1[i], mw2[i], mw3[i], 0x41 + i, &work_ops)
					expected_mask: u32 = 0xFFFF if mkind == 5 else 0xFF
					habit_ret_tot += 1
					if snd != 0 && ((dec & expected_mask) == (saved_habit[i] & expected_mask)) { habit_ret_ok += 1 }
					if arch != 0 && arch != 10 {
						if snd != 0 {
							b0 := dec & 0xFF
							target_ema[i] = 24 + i32((b0 & 7) << 4)
							theta[i]      = 6  + i32(((b0 >> 3) & 3) << 3)
							U[i]          = i32(((b0 >> 5) & 3) << 4) - 32
							art_arm[i]    = (art_arm[i] & 2) | ((b0 >> 7) & 1)
							if mkind == 5 {
								b1 := (dec >> 8) & 0xFF
								tau_est[i] = 2 + (b1 & 0xF)
								conf[i]    = ((b1 >> 4) & 0xF) << 2
							}
							mw0[i], mw1[i], mw2[i], mw3[i] = al_mat_store(mkind, dec, 0x41 + i, &work_ops)
						} else {
							target_ema[i] = 68; theta[i] = 16; U[i] = 0; art_arm[i] = 0
						}
					}
					dorm_dirty[i] = 0
					post_dorm_cd = 12
				}
				idle_run[i] = 0
				D[i] = al_clamp_i(D[i] - 12, 0, 64)
			} else {
				if idle_run[i] == 1 {
					h_now := al_pack_habit(target_ema[i], theta[i], U[i], art_arm[i], tau_est[i], conf[i])
					saved_habit[i] = h_now
					mw0[i], mw1[i], mw2[i], mw3[i] = al_mat_store(mkind, h_now, 0x41 + i, &work_ops)
				}
				mcost: i32 = 0 if mkind == 0 else (2 if mkind == 5 else 1)
				if E[i] >= mcost {
					E[i] -= mcost; tot_spent += mcost
				} else if mcost > 0 {
					al_mat_corrupt_uniform(mkind, 1, &rng_cor, &mw0[i], &mw1[i], &mw2[i], &mw3[i])
					dorm_dirty[i] = 1
				}
				idle_run[i] += 1
				if (is_dormant_env != 0 || (sub_mode & AL_FLAG_EXTRA_CORR) != 0) && idle_run[i] == 12 && dorm_dirty[i] == 0 {
					al_mat_corrupt_uniform(mkind, cor_k, &rng_cor, &mw0[i], &mw1[i], &mw2[i], &mw3[i])
					dorm_dirty[i] = 1
				}
			}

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
			pmask := has_a | (has_b << 1) | (has_c << 2)
			if pmask == 0 { continue }
			best_e := ev_id_a[src]; best_h := hop_a[src]
			if al_ev_is_newer(ev_id_b[src], best_e) || (ev_id_b[src] == best_e && hop_b[src] < best_h) {
				best_e = ev_id_b[src]; best_h = hop_b[src]
			}
			if al_ev_is_newer(ev_id_c[src], best_e) || (ev_id_c[src] == best_e && hop_c[src] < best_h) {
				best_e = ev_id_c[src]; best_h = hop_c[src]
			}
			E[src] -= 1; tot_spent += 1; comm_bytes += 8; work_ops += 2
			pipe_val[wi] = (val_a[src] & 0xF) |
				((val_b[src] & 0xF) << 4) |
				((val_c[src] & 0xF) << 8) |
				((best_e & 63) << 12) |
				((best_h & 0xF) << 18) |
				(pmask << 22) |
				(1 << 26)
		}

		if ev_active_age > 0 { ev_part_mask |= act_mask }
		tick_rew: i32 = 0
		rew_part := act_mask
		rew_is_miss: u32 = 0

		if ev_active_age > 0 && ev_served == 0 {
			readout_act := ((act_mask >> 6) & 1) != 0
			got_a := (ev_id_a[6] == ev_seq && hop_a[6] < 12)
			got_b := (ev_id_b[6] == ev_seq && hop_b[6] < 12)
			got_c := (eff_hab != 6) || (ev_id_c[6] == ev_seq && hop_c[6] < 12)
			if readout_act && got_a && got_b && got_c {
				pred := (val_a[6] ~ val_b[6] ~ (val_c[6] if eff_hab == 6 else 0)) & 0xF
				total_ev += 1
				if t < t_half { early_ev += 1 } else { late_ev += 1 }
				ev_served = 1; rew_part = ev_part_mask
				if pred == cur_target {
					correct_ev += 1; latency_sum += ev_active_age
					if eff_hab == 6 { coal_hits += 1 }
					if post_dorm_cd > 0 { post_dorm_hits += 1 }
					if t < t_half { early_ok += 1 } else { late_ok += 1 }
					tick_rew = 32
				} else {
					tick_rew = -16
				}
			} else if ev_active_age == 8 {
				total_ev += 1; missed_ev += 1
				if t < t_half { early_ev += 1 } else { late_ev += 1 }
				rew_part = ev_part_mask; rew_is_miss = 1; tick_rew = -12
			}
		} else if ev_active_age == 0 && n_active > 0 {
			tick_rew = -8; rew_part = act_mask
		}

		if tick_rew != 0 && (rew_part != 0 || rew_is_miss != 0) {
			d_fb := (6 + al_rng_uniform(&rng_fb, 7)) if eff_hab == 11 else (1 + ((al_lcg(&rng_fb) >> 16) & 3))
			fb_due[fb_head] = t + d_fb; fb_rew[fb_head] = tick_rew
			fb_part[fb_head] = rew_part; fb_is_miss[fb_head] = rew_is_miss
			fb_head = (fb_head + 1) & 15
		}

		if plastic_ok && arch != 0 && arch != 10 {
			for i in u32(0) ..< 7 {
				act := (act_mask >> i) & 1
				r_i := exp_rew[i]
				was_miss := (exp_was_miss[i] != 0)
				was_part := (exp_was_part[i] != 0)
				work_ops += 5

				if use_fresh_unc && (age_ev[i] & 15) == 15 {
					U[i] = U[i] - (U[i] >> 3)
					if conf[i] > 2 { conf[i] -= 1 }
				}
				dormant_miss := (was_miss && !was_part)
				if r_i != 0 { age_ev[i] = 0 }

				if use_v {
					if dormant_miss {
						if plastic_vitalis {
							step: i32 = 1 if asym_plast else 2
							e_hurdle[i] = al_clamp_i(e_hurdle[i] - step, 8, 56)
						}
					} else if r_i != 0 {
						old_u := U[i]; diff := r_i - old_u
						shift: uint = 1 if (asym_plast && diff < 0) else 2
						U[i] = al_clamp_i(old_u + (diff >> shift), -64, 64)
						if r_i > 0 && conf[i] < 60 { conf[i] += 2 }
						else if r_i < 0 && conf[i] > 2 { conf[i] -= 2 }
						if plastic_vitalis {
							if r_i < 0      { e_hurdle[i] = al_clamp_i(e_hurdle[i] + (3 if asym_plast else 2), 8, 56) }
							else if r_i > 0 { e_hurdle[i] = al_clamp_i(e_hurdle[i] - 1, 8, 56) }
						}
					}
					if r_i >= 16 && t > last_ev_t[i] {
						dt := t - last_ev_t[i]
						if dt >= 2 && dt <= 32 {
							tau_est[i] = u32(al_clamp_i(i32(tau_est[i]) + ((i32(dt) - i32(tau_est[i])) >> 1), 2, 32))
							tau_cd[i] = tau_est[i]
						}
						last_ev_t[i] = t
					}
				}

				if use_h {
					if r_i >= 16 && active_nbrs[i] > 0 { nec[i] = al_clamp_i(nec[i] + 5, -32, 48) }
					else if r_i >= 16                  { nec[i] = al_clamp_i(nec[i] + 3, -32, 48) }
					else if r_i < 0 && !dormant_miss   { nec[i] = al_clamp_i(nec[i] - (4 if asym_plast else 2), -32, 48) }
					res_sig := (U[i] + nec[i]) if use_v else (nec[i] << 1)
					if res_sig >= 12 && E[i] >= 14      { tier[i] = 2 }
					else if res_sig <= -12 || E[i] < 10 { tier[i] = 0 }
					else                                { tier[i] = 1 }
					if plastic_hepar && r_i != 0 {
						if r_i > 0 { pref_w[i] = al_clamp_i(pref_w[i] + 2, -16, 32) }
						else if E[i] < e_hurdle[i] { pref_w[i] = al_clamp_i(pref_w[i] - 3, -16, 32) }
					}
				}

				if use_m {
					act_ema[i] = ((act_ema[i] * 7) >> 3) + (act << 5)
					if plastic_target {
						if was_miss {
							up: i32 = 3 if asym_plast else 6
							target_ema[i] = al_clamp_i(target_ema[i] + up, 24, 152)
						} else if r_i >= 16 {
							desired := i32(act_ema[i]) + 6
							delta_t := (desired - target_ema[i]) >> 2
							target_ema[i] = al_clamp_i(target_ema[i] + delta_t, 24, 152)
						} else if r_i < 0 && was_part {
							dn: i32 = 4 if asym_plast else 3
							target_ema[i] = al_clamp_i(target_ema[i] - dn, 24, 152)
						}
						if q_drop_i[i] != 0 {
							target_ema[i] = al_clamp_i(target_ema[i] - 2, 24, 152)
						}
					}
					art_tgt_off: i32 = 0
					if use_articulus {
						aa := art_arm[i]
						if aa == 1      { art_tgt_off =  16 }
						else if aa == 2 { art_tgt_off = -16 }
						else if aa == 3 { art_tgt_off =  12 }
					}
					eff_tgt := al_clamp_i(target_ema[i] + ((U[i] >> 1) if use_v else 0) + art_tgt_off, 24, 160) if plastic_target else ((i32(88) if tier[i] == 2 else (i32(44) if tier[i] == 0 else i32(68))) if use_h else i32(68))
					err := i32(act_ema[i]) - eff_tgt
					if err > 10      { theta[i] = al_clamp_i(theta[i] + 2, 4, 48) }
					else if err < -10 { theta[i] = al_clamp_i(theta[i] - 2, 4, 48) }
					if act != 0 && (q_drop_i[i] != 0 || act_ema[i] > 184) { refrac[i] = refrac_len[i] }
				}

				if use_articulus {
					work_ops += 3
					base_a := i << 2
					cur_a_idx := base_a + art_arm[i]
					if r_i != 0 {
						ar := i32(-10) if was_miss else r_i
						step: i32 = 0
						if art_mode == 1      { step = 3 if ar > 0 else -3 }
						else if art_mode == 2 { step = 2 if ar > 0 else -5 }
						else if art_mode == 3 { cw := i32(1 + (conf[i] >> 4)); step = cw if ar > 0 else -cw }
						else if art_mode == 4 { step = 4 if ar > 0 else -4 }
						else                  { step = 4 if ar > 0 else -3 }
						art_q[cur_a_idx] = al_clamp_i(art_q[cur_a_idx] + step, -64, 64)
						art_n[cur_a_idx] += 1
					}
					if art_cd[i] == 0 {
						art_cd[i] = 16
						chosen := art_arm[i]
						if art_mode == 5 {
							untried: u32 = 4
							for a in u32(0) ..< 4 {
								if art_n[base_a + a] == 0 { untried = a; break }
							}
							if untried < 4 {
								chosen = untried
							} else if ((al_lcg(&rng_lrn) >> 16) & 31) == 0 {
								chosen = (al_lcg(&rng_lrn) >> 16) & 3
							} else {
								best_q := art_q[base_a]
								chosen = 0
								for a in u32(1) ..< 4 {
									if art_q[base_a + a] > best_q { best_q = art_q[base_a + a]; chosen = a }
								}
							}
						} else {
							if ((al_lcg(&rng_lrn) >> 16) & 15) == 0 {
								chosen = (al_lcg(&rng_lrn) >> 16) & 3
							} else {
								best_q := art_q[base_a]
								chosen = 0
								for a in u32(1) ..< 4 {
									if art_q[base_a + a] > best_q { best_q = art_q[base_a + a]; chosen = a }
								}
							}
						}
						art_arm[i] = chosen
					} else {
						art_cd[i] -= 1
					}
				}
			}
		}

		tot_avail: i32 = 0
		t_sum, th_sum, h_sum, u_sum: i32
		for i in 0 ..< 7 {
			if E[i] < 0 { cons_viol = 1 }
			tot_avail += E[i]
			t_sum += target_ema[i]; th_sum += theta[i]; h_sum += e_hurdle[i]; u_sum += U[i]
		}
		if (tot_init + tot_inflow) != (tot_avail + tot_spent + tot_retired) { cons_viol = 1 }
		if int_step == 0xFFFF_FFFF && t == 999999 { cons_viol = 1 }

		if trace != nil && int(t) < len(trace) {
			trace[t] = Al_Trace_Tick{
				tick = t, act_mask = act_mask, q_drops = q_drops, transfers = transfers_ok,
				target_sum = t_sum, theta_sum = th_sum, hurdle_sum = h_sum, u_sum = u_sum,
			}
		}
	}

	sum_tgt, sum_th: i32
	art_pref_cnt: u32
	dig: u32 = 0x811C_9DC5
	for i in 0 ..< 7 {
		sum_tgt += target_ema[i]; sum_th += theta[i]; art_pref_cnt += 1 if art_arm[i] != 0 else 0
		pk := u32(E[i] & 0xFF) | (u32(target_ema[i] & 0xFF) << 8) | (u32(theta[i] & 0xFF) << 16) | ((art_arm[i] & 3) << 24)
		dig = (dig ~ pk) * 16777619
	}
	avg_tgt := (u32(sum_tgt) * 37) >> 8; if avg_tgt > 255 { avg_tgt = 255 }
	avg_th  := (u32(sum_th)  * 37) >> 8; if avg_th  > 255 { avg_th  = 255 }
	sh_pk: u32 = 0
	if ticks > 256  { sh_pk = 2 }
	if ticks > 1024 { sh_pk = 4 }
	if ticks > 4096 { sh_pk = 6 }
	eo := u32(255) if (early_ok >> sh_pk) > 255 else (early_ok >> sh_pk)
	lo := u32(255) if (late_ok  >> sh_pk) > 255 else (late_ok  >> sh_pk)
	ld := u32(255) if (late_act >> (sh_pk + 2)) > 255 else (late_act >> (sh_pk + 2))
	ch_pk := u32(255) if coal_hits > 255 else coal_hits
	pd_pk := u32(255) if post_dorm_hits > 255 else post_dorm_hits

	return Al_Result_64{
		correct_ev    = correct_ev,
		total_ev      = total_ev,
		missed_ev     = missed_ev,
		latency_sum   = latency_sum,
		energy_spent  = u32(tot_spent),
		work_ops      = work_ops,
		comm_bytes    = comm_bytes,
		active_ticks  = active_ticks,
		starve_ticks  = starve_ticks,
		q_drops       = q_drops,
		transfers_ok  = transfers_ok,
		habit_ret_ok  = habit_ret_ok,
		habit_ret_tot = habit_ret_tot,
		target_end_pk = avg_tgt | (avg_th << 8) | (eo << 16) | (lo << 24),
		shift_pk      = ld | (ch_pk << 8) | (art_pref_cnt << 16) | (pd_pk << 24),
		cons_viol_dig = ((cons_viol & 1) << 31) | (dig & 0x7FFF_FFFF),
	}
}

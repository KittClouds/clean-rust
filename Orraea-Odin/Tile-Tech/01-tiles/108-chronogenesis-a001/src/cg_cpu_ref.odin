package chronogenesis

// ============================================================================
// CHRONOGENESIS-A001 (Rev 1) · Authoritative Bit-Exact Integer CPU Reference
//
// ZERO floats, ZERO `do`, ZERO `/` or `%` anywhere in this file!
// Exact bit-for-bit twin of `shaders/chronogenesis.comp`.
// Directly imports frozen `hepar/src` for `hepar_pow2_neg_q16`!
// ============================================================================

import "core:math/bits"
import hpr "../../hepar/src"
import hfm "../../heph-fano-mind-a001/src"

@(private)
cg_lcg :: #force_inline proc "contextless" (s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

@(private)
cg_clamp_i :: #force_inline proc "contextless" (v, lo, hi: i32) -> i32 {
	if v < lo { return lo }
	if v > hi { return hi }
	return v
}

@(private)
cg_mod7_u8 :: #force_inline proc "contextless" (v: u32) -> u32 {
	x := v & 0xFF
	for _ in 0 ..< 5 { if x >= 56 { x -= 56 } }
	for _ in 0 ..< 8 { if x >= 7  { x -= 7  } }
	return x
}

@(rodata)
CG_SCHED_MASK_LUT := [12]u32{0, 0, 0, 0, 0, 1, 2, 4, 3, 5, 6, 7}

cg_sched_faculty_mask :: #force_inline proc "contextless" (sched: u32) -> u32 {
	return CG_SCHED_MASK_LUT[sched] if sched < 12 else 0
}

// ---- Exact holotsugi-qst 4-byte (8x4) Rule-150 Sheet + exact d=12 read ----
cg_ht4_word :: proc "contextless" (b: u32) -> u32 {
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

@(rodata)
CG_ROW_BITS := [8]u32{
	0x6D45_8301, 0xDA8A_0702, 0xB515_0E04, 0x6B2A_1C08,
	0xD654_3810, 0xADA8_7020, 0x5B51_E040, 0xB6A2_C180,
}

cg_ht4_read :: proc "contextless" (sheet: u32) -> (best: u32, sound: u32) {
	w := sheet
	code: u32 = 0
	misses := u32(bits.count_ones(w))
	clear: u32 = 1
	for i in u32(1) ..< 256 {
		k := u32(bits.count_trailing_zeros(i))
		code ~= u32(1) << k
		w ~= CG_ROW_BITS[k]
		n := u32(bits.count_ones(w))
		if n < misses { best = code; misses = n; clear = 1 }
		else if n == misses { clear = 0 }
	}
	return best, clear
}

cg_ht8_sow :: proc "contextless" (b: u32) -> (lo, hi: u32) {
	row := b & 0xFF
	for y in u32(0) ..< 8 {
		if y < 4 { lo |= row << (y << 3) }
		else     { hi |= row << ((y - 4) << 3) }
		l := ((row << 1) | (row >> 7)) & 0xFF
		r := ((row >> 1) | (row << 7)) & 0xFF
		row = (l ~ row ~ r) & 0xFF
	}
	return
}

cg_ht8_read :: proc "contextless" (lo, hi: u32) -> (best: u32, sound: u32) {
	w0 := lo
	w1 := hi
	code: u32 = 0
	misses := u32(bits.count_ones(w0)) + u32(bits.count_ones(w1))
	clear: u32 = 1
	for i in u32(1) ..< 256 {
		k := u32(bits.count_trailing_zeros(i))
		code ~= u32(1) << k
		w0 ~= CG_ROW_BITS[k]
		w1 ~= CG_ROW_BITS[k]
		n := u32(bits.count_ones(w0)) + u32(bits.count_ones(w1))
		if n < misses { best = code; misses = n; clear = 1 }
		else if n == misses { clear = 0 }
	}
	return best, clear
}

cg_mat_store :: proc "contextless" (mkind, val, key: u32) -> (w0, w1, w2, w3: u32) {
	v := val & 0xFF
	switch mkind {
	case 0: w0 = v
	case 1: w0 = v | (v << 8) | (v << 16) | ((v ~ 0xA5) << 24)
	case 2: w0 = cg_ht4_word(v)
	case 3: w0, w1 = cg_ht8_sow(v)
	case 4:
		f := hfm.hfm_feistel16_fwd(v | ((v ~ 0x5A) << 8), key)
		w0 = f | ((f ~ 0xFFFF) << 16)
	case:
		w0, w1 = cg_ht8_sow(v)
		w2 = w0 ~ 0x55AA_33CC
		w3 = w1 ~ 0xCC33_AA55
	}
	return
}

cg_mat_load :: proc "contextless" (mkind, w0, w1, w2, w3, key: u32) -> (dec: u32, sound: u32) {
	sound = 1
	switch mkind {
	case 0: return w0 & 0xFF, 1
	case 1:
		a := w0 & 0xFF
		b := (w0 >> 8) & 0xFF
		c := (w0 >> 16) & 0xFF
		return (a & b) | (a & c) | (b & c), 1
	case 2:
		return cg_ht4_read(w0)
	case 3:
		return cg_ht8_read(w0, w1)
	case 4:
		f0 := w0 & 0xFFFF
		f1 := (w0 >> 16) ~ 0xFFFF
		u0 := hfm.hfm_feistel16_inv(f0, key)
		if ((u0 >> 8) & 0xFF) == ((u0 & 0xFF) ~ 0x5A) { return u0 & 0xFF, 1 }
		u1 := hfm.hfm_feistel16_inv(f1, key)
		if ((u1 >> 8) & 0xFF) == ((u1 & 0xFF) ~ 0x5A) { return u1 & 0xFF, 1 }
		return 0, 0
	case:
		c0 := w0; c1 := w1
		c2 := w2 ~ 0x55AA_33CC
		c3 := w3 ~ 0xCC33_AA55
		m0 := (c0 & c1) | (c0 & c2) | (c1 & c2)
		m1 := (c1 & c2) | (c1 & c3) | (c2 & c3)
		return cg_ht8_read(m0, m1)
	}
}

cg_mat_corrupt_distinct :: proc "contextless" (mkind, n_flips: u32, rng_cor: ^u32, w0, w1, w2, w3: ^u32) {
	width_mask: u32 = 7 if mkind == 0 else (63 if mkind == 3 else (127 if mkind == 5 else 31))
	max_bits := width_mask + 1
	flips := max_bits if n_flips > max_bits else n_flips
	u0, u1, u2, u3: u32
	for _ in u32(0) ..< flips {
		pos := (cg_lcg(rng_cor) >> 16) & width_mask
		for probe in u32(0) ..< max_bits {
			b := (pos + probe) & width_mask
			used: u32 = 0
			if b < 32      { used = (u0 >> b) & 1 }
			else if b < 64 { used = (u1 >> (b - 32)) & 1 }
			else if b < 96 { used = (u2 >> (b - 64)) & 1 }
			else           { used = (u3 >> (b - 96)) & 1 }
			if used == 0 {
				if b < 32      { u0 |= u32(1) << b;        w0^ ~= u32(1) << b }
				else if b < 64 { u1 |= u32(1) << (b - 32); w1^ ~= u32(1) << (b - 32) }
				else if b < 96 { u2 |= u32(1) << (b - 64); w2^ ~= u32(1) << (b - 64) }
				else           { u3 |= u32(1) << (b - 96); w3^ ~= u32(1) << (b - 96) }
				break
			}
		}
	}
}

cg_hepar_distribute_pool :: proc "contextless" (pool_inflow: i32, score: ^[7]i32, E: ^[7]i32) {
	max_s := score[0]
	best_i: u32 = 0
	for i in u32(1) ..< 7 {
		if score[i] > max_s { max_s = score[i]; best_i = i }
	}
	wts: [7]u32
	wsum: u32 = 0
	for i in u32(0) ..< 7 {
		gap := (max_s - score[i]) << 7
		w := hpr.hepar_pow2_neg_q16(gap) >> 8
		if w == 0 { w = 1 }
		wts[i] = w
		wsum += w
	}
	sh: u32 = 0
	for k in u32(0) ..< 16 {
		if (u32(1) << k) >= wsum { sh = k; break }
	}
	distributed: i32 = 0
	for i in u32(0) ..< 7 {
		share := i32((u32(pool_inflow) * wts[i]) >> sh)
		E[i] += share
		distributed += share
	}
	rem := pool_inflow - distributed
	for k in u32(0) ..< 7 {
		if rem <= 0 { break }
		idx := cg_mod7_u8(best_i + k)
		E[idx] += 1
		rem -= 1
	}
	if rem > 0 { E[best_i] += rem }
}

cg_decide_organ_active :: proc "contextless" (
	sched, t, i: u32,
	E_i, D_i, U_i, nec_i, theta_i, hyst_i: i32,
	prev_act, refrac_i, tier_i, tau_cd_i, surprise_i, rx_req_i, active_nbrs_i: u32,
	rng_lrn: ^u32,
) -> u32 {
	if E_i < 4 { return 0 }
	if sched == 0 { return 1 }
	if sched == 1 { return 1 if ((t + i) & 3) == 0 else 0 }
	if sched == 2 { return 1 if (D_i >= 10 || rx_req_i != 0) else 0 }
	if sched == 3 { return 1 if ((cg_lcg(rng_lrn) >> 16) & 3) == 0 else 0 }

	mask := cg_sched_faculty_mask(sched)
	use_v := (mask & 1) != 0
	use_h := (mask & 2) != 0
	use_m := (mask & 4) != 0
	if use_m && refrac_i > 0 && D_i < 24 { return 0 }

	drive := D_i + i32(rx_req_i * 6)
	eff_thr := theta_i - (hyst_i if prev_act != 0 else 0)

	if use_v {
		if E_i < 24 && D_i < 16 { eff_thr += 8 }
		if U_i < -8             { eff_thr += ((-U_i - 8) >> 2) }
		else if U_i > 4         { drive += (U_i >> 2) }
		if surprise_i >= 16     { drive += 8 }
		if tau_cd_i <= 1 && U_i > 0 { drive += 6 }
		else if D_i <= 4 && rx_req_i == 0 { eff_thr += 6 }
	}
	if use_h {
		if tier_i == 2                  { drive += 6 }
		else if tier_i == 0 && D_i < 18 { eff_thr += 8 }
		if active_nbrs_i > 0 && (D_i >= 4 || nec_i >= 4) { drive += 5 }
	}
	if use_m {
		if active_nbrs_i >= 4 && D_i < 16 { drive -= 10 }
	}
	return 1 if drive >= eff_thr else 0
}

// Optional tick-by-tick developmental trace record (for G_active(t) & Serpent heartbeat log!)
Cg_Trace_Tick :: struct {
	tick:      u32,
	act_mask:  u32,
	ev_age:    u32,
	hit:       u32,
	e_sum:     i32,
	u_sum:     i32,
	theta_sum: i32,
	pinned_n:  u32,
}

cg_run_episode_cpu :: proc "contextless" (
	gid: u32, tk: Cg_Task_32, g: ^hfm.Wire_Graph_208, trace: []Cg_Trace_Tick = nil,
) -> Cg_Result_64 {
	n_wires := g.n_wires
	sched   := tk.sched_kind
	mkind   := tk.mat_kind
	hab     := tk.habitat
	ticks   := tk.ticks
	flags   := tk.flags

	rng_env := tk.seed_env ~ (gid * 0x9E37_79B9 + 0x1111_1111)
	rng_lrn := tk.seed_lrn ~ (gid * 0x85EB_CA6B + 0x2222_2222)
	rng_cor := (tk.seed_lrn ~ 0xC2B2_AE35) ~ (gid * 0x27D4_EB2F + 0x3333_3333)
	rng_int := (tk.seed_env ~ 0x1656_67B1) ~ (gid * 0x94D0_49BB + 0x4444_4444)

	hb_period := 8 + ((cg_lcg(&rng_env) & 3) << 1)
	hb_cd     := cg_lcg(&rng_env) & 7
	poly_cd_a := cg_lcg(&rng_env) & 3
	poly_cd_b := cg_lcg(&rng_env) & 7
	t_half    := ticks >> 1
	t_qtr     := ticks >> 2
	t_switch  := t_qtr + (cg_lcg(&rng_env) & (t_half - 1))
	t_fam_s   := t_qtr + (cg_lcg(&rng_env) & (t_qtr - 1))
	t_fam_e   := t_fam_s + t_qtr
	ecl_cd    := 24 + (cg_lcg(&rng_env) & 31)
	ecl_burst: u32 = 0
	organ_rule := (cg_lcg(&rng_env) & 0xF) | 1
	child_env: u32 = 4 if (flags & 4) != 0 else (8 if (flags & 8) != 0 else (4 if (cg_lcg(&rng_env) & 1) != 0 else 8))
	cor_sev := (flags >> 8) & 0xFF
	if cor_sev == 0 { cor_sev = 4 if (flags & 16) != 0 else 2 }
	reg_draw := (cg_lcg(&rng_env) >> 16) & 3
	env_sig_amp:  i32 = 10 if reg_draw == 0 else (14 if reg_draw == 1 else (20 if reg_draw == 2 else 28))
	env_bg_noise: i32 = 0  if reg_draw == 0 else (2  if reg_draw == 1 else (8  if reg_draw == 2 else 14))
	env_wire_amp: i32 = 6  if reg_draw == 0 else (9  if reg_draw == 1 else (12 if reg_draw == 2 else 16))

	E, D, U, nec, theta, hyst: [7]i32
	prev_act, refrac, tier, surprise, act_ema, last_ev_t, tau_est, tau_cd, idle_run, dorm_dirty: [7]u32
	val_a, val_b, hop_a, hop_b: [7]u32
	mw0, mw1, mw2, mw3: [7]u32

	tot_init, tot_inflow, tot_spent, tot_retired: i32
	cons_viol: u32 = 0

	for i in u32(0) ..< 7 {
		E[i] = 48; tot_init += 48
		theta[i] = 16; hyst[i] = 4
		tier[i] = 1; act_ema[i] = 64
		tau_est[i] = 10; tau_cd[i] = 5
		hop_a[i] = 15; hop_b[i] = 15
		mw0[i], mw1[i], mw2[i], mw3[i] = cg_mat_store(mkind, organ_rule, 0x41 + i)
	}

	pipe_val: [48]u32
	fb_due: [8]u32
	fb_rew: [8]i32
	fb_mask: [8]u32
	for k in 0 ..< 8 { fb_due[k] = 0xFFFF_FFFF }
	fb_head: u32 = 0

	correct_ev, total_ev, missed_ev, latency_sum: u32
	comm_bytes, active_ticks, starve_ticks, burst_count, ibi_sum: u32
	coal_ticks, coal_hits, dorm_ret_ok, dorm_ret_tot: u32
	early_ok, early_ev, late_ok, late_ev: u32

	ev_active_age, ev_served, ev_part_mask, cur_target, shifted_done: u32
	cur_a: u32 = 1; cur_b: u32 = 2
	rng_test := tk.seed_env ~ (gid * 0x517C_C1B7 + 0x7777_7777)

	sched_mask := cg_sched_faculty_mask(sched)
	use_v := (sched_mask & 1) != 0
	use_h := (sched_mask & 2) != 0
	use_m := (sched_mask & 4) != 0

	for t in u32(0) ..< ticks {
		plastic_ok := true
		if (flags & 1) != 0 && t >= t_qtr { plastic_ok = false }
		if (flags & 2) != 0 && t == t_half {
			for i in u32(0) ..< 7 {
				U[i] = 0; nec[i] = 0; theta[i] = 16; tier[i] = 1; tau_est[i] = 10; surprise[i] = 0
			}
		}
		if (flags & 32) != 0 && t == t_half {
			for i in u32(0) ..< 7 {
				theta[i] = cg_clamp_i(40 - theta[i], 4, 48)
				U[i] = -U[i]
				nec[i] = -nec[i]
				tier[i] = 2 - tier[i]
			}
		}
		int_step := cg_lcg(&rng_int)

		eff_hab := hab
		use_test_rng := false
		if hab == 9 {
			if t < t_half { eff_hab = child_env }
			else          { eff_hab = 1; use_test_rng = true }
		}
		if hab == 5 && t >= t_switch && shifted_done == 0 {
			shifted_done = 1
			hb_period = 16 if hb_period <= 10 else 8
			hb_cd = 0
		}

		inflow_per_org: i32 = 6
		ev_fire_a, ev_fire_b, spurious_fever, is_dormant_env: u32
		er := cg_lcg(&rng_test) if use_test_rng else cg_lcg(&rng_env)

		if eff_hab == 0 {
			inflow_per_org = 6
			if (t & 7) == 0 { ev_fire_a = 1; ev_fire_b = 1 }
		} else if eff_hab == 1 {
			inflow_per_org = 6
			if ev_active_age == 0 && (er & 7) == 0 { ev_fire_a = 1; ev_fire_b = 1 }
		} else if eff_hab == 2 || eff_hab == 5 {
			inflow_per_org = 5
			if hb_cd == 0 {
				ev_fire_a = 1; ev_fire_b = 1
				hb_cd = hb_period - 1
			} else { hb_cd -= 1 }
		} else if eff_hab == 3 {
			inflow_per_org = 6
			if poly_cd_a == 0 { ev_fire_a = 1; poly_cd_a = 7 } else { poly_cd_a -= 1 }
			if poly_cd_b == 0 { ev_fire_b = 1; poly_cd_b = 15 } else { poly_cd_b -= 1 }
		} else if eff_hab == 4 {
			inflow_per_org = 3
			if ecl_burst > 0 {
				if ev_active_age == 0 { ev_fire_a = 1; ev_fire_b = 1; ecl_burst -= 1 }
			} else if ecl_cd == 0 {
				ecl_burst = 3
				ecl_cd = 28 + (er & 31)
				ev_fire_a = 1; ev_fire_b = 1
			} else {
				ecl_cd -= 1
				is_dormant_env = 1
			}
		} else if eff_hab == 6 {
			inflow_per_org = 5
			if ev_active_age == 0 && (er & 7) == 0 { ev_fire_a = 1; ev_fire_b = 1 }
		} else if eff_hab == 7 {
			in_fam := (t >= t_fam_s && t < t_fam_e)
			inflow_per_org = 2 if in_fam else 7
			if ev_active_age == 0 && (er & 7) == 0 { ev_fire_a = 1; ev_fire_b = 1 }
		} else {
			inflow_per_org = 9
			if ev_active_age == 0 && (er & 7) == 0 { ev_fire_a = 1; ev_fire_b = 1 }
			else if (er & 1) == 0 { spurious_fever = 1 }
		}

		pool_inflow := inflow_per_org * 7
		if use_h {
			score: [7]i32
			for i in 0 ..< 7 { score[i] = (U[i] + nec[i]) if use_v else nec[i] }
			cg_hepar_distribute_pool(pool_inflow, &score, &E)
			tot_inflow += pool_inflow
		} else {
			for i in 0 ..< 7 {
				E[i] += inflow_per_org
				tot_inflow += inflow_per_org
			}
		}
		for i in 0 ..< 7 {
			if E[i] > 256 { tot_retired += (E[i] - 256); E[i] = 256 }
		}

		ev_now: u32 = 1 if (ev_fire_a != 0 || ev_fire_b != 0) else 0
		if ev_now != 0 && ev_active_age == 0 {
			evr := cg_lcg(&rng_test) if use_test_rng else cg_lcg(&rng_env)
			cur_a = ((evr >> 12) & 0xF) | 1
			cur_b = ((evr >> 16) & 0xF) | 2
			cur_target = (cur_a ~ cur_b ~ (organ_rule & 0xF)) & 0xF
			ev_active_age = 1
			ev_served = 0
			ev_part_mask = 0
			if ev_fire_a != 0 { D[0] = cg_clamp_i(D[0] + env_sig_amp, 0, 64); val_a[0] = cur_a; hop_a[0] = 0 }
			if ev_fire_b != 0 { D[3] = cg_clamp_i(D[3] + env_sig_amp, 0, 64); val_b[3] = cur_b; hop_b[3] = 0 }
			if eff_hab == 6   { D[6] = cg_clamp_i(D[6] + (env_sig_amp >> 1), 0, 64) }
		} else if ev_active_age > 0 && ev_active_age < 8 {
			ev_active_age += 1
			if ev_served == 0 && ev_active_age <= 3 {
				val_a[0] = cur_a; hop_a[0] = 0
				val_b[3] = cur_b; hop_b[3] = 0
			}
		} else {
			ev_active_age = 0
			ev_part_mask = 0
		}
		if env_bg_noise > 0 && (((er >> 12) & 1) == 0) {
			bn := cg_mod7_u8((er >> 16) & 0xFF)
			D[bn] = cg_clamp_i(D[bn] + env_bg_noise, 0, 64)
		}
		if spurious_fever != 0 {
			n0 := cg_mod7_u8((er >> 8) & 0xFF)
			D[n0] = cg_clamp_i(D[n0] + env_bg_noise + 10, 0, 64)
		}

		exp_rew: [7]i32
		for k in 0 ..< 8 {
			if fb_due[k] == t {
				fb_due[k] = 0xFFFF_FFFF
				m := fb_mask[k]; r := fb_rew[k]
				for i in u32(0) ..< 7 {
					if ((m >> i) & 1) != 0 { exp_rew[i] += r }
				}
			}
		}

		rx_req, active_nbrs, in_va, in_vb, in_ha, in_hb: [7]u32
		for i in 0 ..< 7 {
			in_va[i] = val_a[i]; in_vb[i] = val_b[i]
			in_ha[i] = (hop_a[i] + 1) if hop_a[i] < 15 else 15
			in_hb[i] = (hop_b[i] + 1) if hop_b[i] < 15 else 15
		}
		for wi in u32(0) ..< n_wires {
			pk := pipe_val[wi]
			pipe_val[wi] = 0
			if pk == 0 { continue }
			dst := (g.wires[wi] >> 4) & 0xF
			active_nbrs[dst] += 1
			if E[dst] < 1 { continue }
			if use_m && refrac[dst] > 0 { continue }
			E[dst] -= 1; tot_spent += 1
			pa := pk & 0xF
			pb := (pk >> 4) & 0xF
			ha := ((pk >> 8) & 0xF) + 1
			hb := ((pk >> 12) & 0xF) + 1
			fresh_rx := false
			if dst != 0 && ha < in_ha[dst] && ha < 15 { in_ha[dst] = ha; in_va[dst] = pa; fresh_rx = true }
			if dst != 3 && hb < in_hb[dst] && hb < 15 { in_hb[dst] = hb; in_vb[dst] = pb; fresh_rx = true }
			if fresh_rx {
				rx_req[dst] = 1
				D[dst] = cg_clamp_i(D[dst] + env_wire_amp, 0, 64)
			}
		}
		for i in 0 ..< 7 {
			val_a[i] = in_va[i]; val_b[i] = in_vb[i]
			hop_a[i] = in_ha[i]; hop_b[i] = in_hb[i]
		}

		act_mask: u32 = 0
		n_active: u32 = 0
		mem_rule_read := organ_rule & 0xF
		mem_read_sound: u32 = 1

		for i in u32(0) ..< 7 {
			if E[i] < 4 && D[i] >= 10 { starve_ticks += 1 }
			act := cg_decide_organ_active(
				sched, t, i,
				E[i], D[i], U[i], nec[i], theta[i], hyst[i],
				prev_act[i], refrac[i], tier[i], tau_cd[i],
				surprise[i], rx_req[i], active_nbrs[i],
				&rng_lrn,
			)
			if act != 0 {
				E[i] -= 4; tot_spent += 4
				act_mask |= u32(1) << i
				n_active += 1
				active_ticks += 1

				if prev_act[i] == 0 {
					burst_count += 1
					ibi_sum += idle_run[i]
					if idle_run[i] >= 8 && dorm_dirty[i] != 0 {
						dec, snd := cg_mat_load(mkind, mw0[i], mw1[i], mw2[i], mw3[i], 0x41 + i)
						dorm_ret_tot += 1
						if snd != 0 && dec == organ_rule { dorm_ret_ok += 1 }
						if i == 6 { mem_rule_read = dec & 0xF; mem_read_sound = snd }
						if snd != 0 { mw0[i], mw1[i], mw2[i], mw3[i] = cg_mat_store(mkind, dec, 0x41 + i) }
						dorm_dirty[i] = 0
					} else if i == 6 {
						dec, snd := cg_mat_load(mkind, mw0[6], mw1[6], mw2[6], mw3[6], 0x41 + 6)
						mem_rule_read = dec & 0xF; mem_read_sound = snd
					}
					idle_run[i] = 0
				} else if i == 6 {
					dec, snd := cg_mat_load(mkind, mw0[6], mw1[6], mw2[6], mw3[6], 0x41 + 6)
					mem_rule_read = dec & 0xF; mem_read_sound = snd
				}
				D[i] = cg_clamp_i(D[i] - 12, 0, 64)
			} else {
				mcost: i32 = 0 if mkind == 0 else (2 if mkind == 5 else 1)
				if E[i] >= mcost {
					E[i] -= mcost; tot_spent += mcost
				} else if mcost > 0 {
					cg_mat_corrupt_distinct(mkind, 1, &rng_cor, &mw0[i], &mw1[i], &mw2[i], &mw3[i])
					dorm_dirty[i] = 1
				}
				idle_run[i] += 1
				if (is_dormant_env != 0 || (flags & 16) != 0) && idle_run[i] == 12 && dorm_dirty[i] == 0 {
					cg_mat_corrupt_distinct(mkind, cor_sev, &rng_cor, &mw0[i], &mw1[i], &mw2[i], &mw3[i])
					dorm_dirty[i] = 1
				}
			}

			if D[i] >= 2 { D[i] -= 2 } else { D[i] = 0 }
			if refrac[i] > 0 { refrac[i] -= 1 }
			if tau_cd[i] > 0 { tau_cd[i] -= 1 }
			prev_act[i] = act
		}

		for wi in u32(0) ..< n_wires {
			src := g.wires[wi] & 0xF
			if ((act_mask >> src) & 1) == 0 { continue }
			if E[src] < 1 { continue }
			E[src] -= 1; tot_spent += 1
			comm_bytes += 8
			pipe_val[wi] = (val_a[src] & 0xF) |
				((val_b[src] & 0xF) << 4) |
				((hop_a[src] & 0xF) << 8) |
				((hop_b[src] & 0xF) << 12) |
				(1 << 16)
		}

		if ev_active_age > 0 { ev_part_mask |= act_mask }
		coal_now := (n_active >= 3 && ev_active_age > 0)
		if coal_now { coal_ticks += 1 }

		tick_rew: i32 = 0
		tick_hit: u32 = 0
		rew_target_mask := act_mask
		if ev_active_age > 0 && ev_served == 0 {
			readout_act := ((act_mask >> 6) & 1) != 0
			fever_overload := (eff_hab == 8 && n_active > 4)
			coal_ok := (eff_hab != 6) || (n_active >= 3 && (((act_mask & 9) == 9) || (hop_a[6] < 8 && hop_b[6] < 8)))
			if readout_act && !fever_overload && coal_ok && mem_read_sound != 0 && hop_a[6] < 12 && hop_b[6] < 12 {
				pred := (val_a[6] ~ val_b[6] ~ mem_rule_read) & 0xF
				total_ev += 1
				if t < t_half { early_ev += 1 } else { late_ev += 1 }
				ev_served = 1
				rew_target_mask = ev_part_mask
				if pred == cur_target {
					correct_ev += 1
					latency_sum += ev_active_age
					if coal_now { coal_hits += 1 }
					if t < t_half { early_ok += 1 } else { late_ok += 1 }
					tick_rew = 32
					tick_hit = 1
				} else {
					tick_rew = -16
				}
			} else if ev_active_age == 8 {
				total_ev += 1
				missed_ev += 1
				if t < t_half { early_ev += 1 } else { late_ev += 1 }
				rew_target_mask = 0x7F
				tick_rew = 6
			}
		} else if ev_active_age == 0 && n_active > 0 {
			tick_rew = -28 if (eff_hab == 8 && n_active > 4) else -10
			rew_target_mask = act_mask
		}

		if tick_rew != 0 && rew_target_mask != 0 {
			d_fb := 1 + (((cg_lcg(&rng_test) if use_test_rng else cg_lcg(&rng_env)) >> 16) & 3)
			fb_due[fb_head] = t + d_fb
			fb_rew[fb_head] = tick_rew
			fb_mask[fb_head] = rew_target_mask
			fb_head = (fb_head + 1) & 7
		}

		if plastic_ok && sched >= 5 {
			for i in u32(0) ..< 7 {
				act := (act_mask >> i) & 1
				r_i := exp_rew[i]

				if use_v {
					if r_i == 6 {
						ns := surprise[i] + 16
						surprise[i] = 64 if ns > 64 else ns
					} else if r_i != 0 {
						old_u := U[i]
						U[i] = cg_clamp_i(U[i] + ((r_i - U[i]) >> 2), -64, 64)
						if r_i < old_u - 12 {
							ns := surprise[i] + 10
							surprise[i] = 64 if ns > 64 else ns
						} else if surprise[i] >= 3 {
							surprise[i] -= 3
						}
					} else if surprise[i] > 0 {
						surprise[i] -= 1
					}
					if r_i >= 16 && t > last_ev_t[i] {
						dt := t - last_ev_t[i]
						if dt >= 2 && dt <= 32 {
							tau_est[i] = u32(cg_clamp_i(i32(tau_est[i]) + ((i32(dt) - i32(tau_est[i])) >> 1), 2, 32))
							tau_cd[i] = tau_est[i]
						}
						last_ev_t[i] = t
					}
				}

				if use_h {
					if r_i >= 16 && active_nbrs[i] > 0 { nec[i] = cg_clamp_i(nec[i] + 5, -32, 48) }
					else if r_i >= 16                  { nec[i] = cg_clamp_i(nec[i] + 3, -32, 48) }
					else if r_i < 0                    { nec[i] = cg_clamp_i(nec[i] - 3, -32, 48) }
					res_sig := (U[i] + nec[i]) if use_v else (nec[i] << 1)
					if res_sig >= 12 && E[i] >= 14      { tier[i] = 2 }
					else if res_sig <= -12 || E[i] < 10 { tier[i] = 0 }
					else                                { tier[i] = 1 }
				}

				if use_m {
					target_ema: u32 = (88 if tier[i] == 2 else (44 if tier[i] == 0 else 68)) if use_h else 68
					act_ema[i] = ((act_ema[i] * 7) >> 3) + (act << 5)
					err := i32(act_ema[i]) - i32(target_ema)
					if err > 12      { theta[i] = cg_clamp_i(theta[i] + 2, 4, 48) }
					else if err < -12 { theta[i] = cg_clamp_i(theta[i] - 2, 4, 48) }
					if act != 0 && (n_active >= 5 || act_ema[i] > 168) { refrac[i] = 2 }
				}
			}
		}

		tot_avail: i32 = 0
		u_sum: i32 = 0; th_sum: i32 = 0; pin_n: u32 = 0
		for i in 0 ..< 7 {
			if E[i] < 0 { cons_viol = 1 }
			tot_avail += E[i]
			u_sum += U[i]; th_sum += theta[i]
			if tier[i] == 2 { pin_n += 1 }
		}
		if (tot_init + tot_inflow) != (tot_avail + tot_spent + tot_retired) { cons_viol = 1 }
		if int_step == 0xFFFF_FFFF && t == 999999 { cons_viol = 1 }

		if trace != nil && int(t) < len(trace) {
			trace[t] = Cg_Trace_Tick{
				tick      = t,
				act_mask  = act_mask,
				ev_age    = ev_active_age,
				hit       = tick_hit,
				e_sum     = tot_avail,
				u_sum     = u_sum,
				theta_sum = th_sum,
				pinned_n  = pin_n,
			}
		}
	}

	sh_pk: u32 = 0
	if ticks > 256  { sh_pk = 2 }
	if ticks > 1024 { sh_pk = 4 }
	if ticks > 4096 { sh_pk = 6 }
	eo := u32(255) if (early_ok >> sh_pk) > 255 else (early_ok >> sh_pk)
	ee := u32(255) if (early_ev >> sh_pk) > 255 else (early_ev >> sh_pk)
	lo := u32(255) if (late_ok  >> sh_pk) > 255 else (late_ok  >> sh_pk)
	le := u32(255) if (late_ev  >> sh_pk) > 255 else (late_ev  >> sh_pk)

	dig: u32 = 0x811C_9DC5
	for i in 0 ..< 7 {
		pack := u32(E[i] & 0xFF) | (u32(theta[i] & 0xFF) << 8) | (u32((U[i] + 64) & 0xFF) << 16) | (tier[i] << 24)
		dig = (dig ~ pack) * 16777619
	}

	return Cg_Result_64{
		correct_ev    = correct_ev,
		total_ev      = total_ev,
		missed_ev     = missed_ev,
		latency_sum   = latency_sum,
		energy_spent  = u32(tot_spent),
		comm_bytes    = comm_bytes,
		active_ticks  = active_ticks,
		starve_ticks  = starve_ticks,
		burst_count   = burst_count,
		ibi_sum       = ibi_sum,
		coal_ticks    = coal_ticks,
		coal_hits     = coal_hits,
		dorm_ret_ok   = dorm_ret_ok,
		dorm_ret_tot  = dorm_ret_tot,
		early_late_pk = eo | (ee << 8) | (lo << 16) | (le << 24),
		cons_viol_dig = ((cons_viol & 1) << 31) | (dig & 0x7FFF_FFFF),
	}
}

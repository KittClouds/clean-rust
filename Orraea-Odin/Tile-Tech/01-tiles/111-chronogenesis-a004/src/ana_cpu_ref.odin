package chronogenesis_a004

// ============================================================================
// CHRONOGENESIS-A004 · Authoritative Bit-Exact Integer CPU Reference Twin
//
// ZERO floats, ZERO `do`, ZERO `/` or `%` anywhere in this file!
// Exact bit-for-bit twin of `shaders/anamorphosis.comp`.
// ============================================================================

import hfm "../../heph-fano-mind-a001/src"

@(private)
ana_lcg :: #force_inline proc "contextless" (s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

@(private)
ana_clamp_i :: #force_inline proc "contextless" (v, lo, hi: i32) -> i32 {
	if v < lo { return lo }
	if v > hi { return hi }
	return v
}

ana_pct_exact :: proc "contextless" (num, den: u32) -> u32 {
	if den == 0 { return 0 }
	n := num * 100
	q: u32 = 0
	r: u32 = 0
	for b := 23; b >= 0; b -= 1 {
		r = (r << 1) | ((n >> uint(b)) & 1)
		if r >= den { r -= den; q |= (u32(1) << uint(b)) }
	}
	return 100 if q > 100 else q
}

@(private)
ana_act_cs :: #force_inline proc "contextless" (a: u32, rent_m: i32) -> i32 {
	if a == 0 { return 0 }
	if a == 1 || a == 2 { return rent_m }
	return rent_m << 1
}

@(private)
ana_act_cr :: #force_inline proc "contextless" (a: u32) -> i32 {
	return 1 if (a == 2 || a == 3) else 0
}

@(private)
ana_act_cv :: #force_inline proc "contextless" (a: u32) -> i32 {
	return 0 if a == 0 else (2 if a == 4 else 1)
}

ana_eval_mem_prog :: proc "contextless" (prog24: u32, f0, f1, f2, f3: i32, ops: ^u32) -> i32 {
	ops^ += 9
	acc: i32 = 0
	fs := [4]i32{f0, f1, f2, f3}
	for s in u32(0) ..< 3 {
		st  := (prog24 >> (s << 3)) & 0xFF
		op  := st & 7
		src := (st >> 3) & 3
		sh  := uint((st >> 5) & 3)
		sgn: i32 = 1 if ((st >> 7) & 1) == 0 else -1
		fv := fs[src]
		if op == 1      { acc += sgn * (fv >> sh) }
		else if op == 2 { cap := i32(16) >> sh; acc += sgn * ana_clamp_i(fv, -cap, cap) }
		else if op == 3 { thr := i32(4) << sh; if fv > thr { acc += sgn * 8 } }
		else if op == 4 { g := fv >> sh; acc = (acc if acc < g else g) if sgn > 0 else (acc if acc > -g else -g) }
		else if op == 5 { if fv < 0 { acc += sgn * ((-fv) >> sh) } }
		else if op == 6 { acc += sgn * ((fv * ana_clamp_i(f0, -8, 8)) >> (sh + 3)) }
		else if op == 7 { if fv > (i32(4) << sh) { acc = acc >> 1 } }
		acc = ana_clamp_i(acc, -32, 32)
	}
	return acc
}

ana_mutate_mem_prog :: proc "contextless" (prog24: u32, rng: ^u32) -> u32 {
	r := ana_lcg(rng)
	if ((r >> 24) & 3) == 0 {
		s0 := prog24 & 0xFF; s1 := (prog24 >> 8) & 0xFF; s2 := (prog24 >> 16) & 0xFF
		return (s1 | (s0 << 8) | (s2 << 16)) if ((r >> 20) & 1) == 0 else (s0 | (s2 << 8) | (s1 << 16))
	}
	pick := (r >> 16) & 3
	st_i: u32 = 2 if pick >= 3 else pick
	shb := st_i << 3
	st := (prog24 >> shb) & 0xFF
	fld := (r >> 12) & 3
	if fld == 0      { st = (st & ~u32(7)) | ((r >> 4) & 7) }
	else if fld == 1 { st = (st & ~(u32(3) << 3)) | (((r >> 4) & 3) << 3) }
	else if fld == 2 { st = (st & ~(u32(3) << 5)) | (((r >> 4) & 3) << 5) }
	else             { st = st ~ 0x80 }
	return (prog24 & ~(u32(0xFF) << shb)) | (st << shb)
}

ana_run_episode_cpu :: proc "contextless" (gid: u32, tk: Ana_Task_64, g: ^hfm.Wire_Graph_208) -> Ana_Result_64 {
	arch   := tk.arch_kind
	regime := tk.res_regime
	hab    := tk.habitat
	ticks  := tk.ticks
	sm     := tk.sub_mode

	tx_mode      := sm & 0xF
	fl_fix_exp   := (sm & ANA_FLAG_FIX_EXP) != 0
	fl_frz_prog  := (sm & ANA_FLAG_FROZEN_PRG) != 0
	fl_frz_pi    := (sm & ANA_FLAG_FREEZE_PI) != 0
	fix_exp_rate := (sm >> 8) & 0xF

	comm_cost_unit: i32 = 0 if g.n_wires <= 8 else (1 if g.n_wires <= 18 else 2)

	rng_env := tk.seed_env ~ (gid * 0x9E37_79B9 + 0x1111_1111)
	rng_lrn := tk.seed_lrn ~ (gid * 0x85EB_CA6B + 0x2222_2222)

	is_fixed  := arch <= 4
	is_rand   := arch == 5
	is_met_m8 := arch == 6
	acq_qval  := arch >= 7 && arch <= 14
	acq_recon := arch >= 8 && arch <= 14
	acq_ctx   := arch >= 9 && arch <= 14
	acq_exp   := arch >= 10 && arch <= 14 && !fl_fix_exp
	joint_dev := arch >= 11 && arch <= 14
	use_meta  := arch >= 12 && arch <= 14
	use_prog  := arch == 13
	use_curio := arch == 14
	is_oracle := arch == 15

	e_inflow_base: i32 = 2 if regime == 0 else (8 if regime == 3 else 3)
	e_cap: i32         = 28 if regime == 0 else (96 if regime == 3 else 44)
	E: i32             = 14 if regime == 0 else (40 if regime == 3 else 20)
	tot_init := E
	tot_inflow, tot_retired: i32
	c_s, c_r, c_v, c_h, c_q, c_a, c_x, c_w: i32
	cons_viol, work_ops: u32

	obj_true, obj_stored, obj_present, obj_bank_a, obj_bank_b: [4]u32
	obj_cur_act, obj_prev_act, obj_dorm_cnt, obj_seen, obj_change_cnt: [4]u32
	obj_pres_acc: [4]i32

	Q_obj: [20]i32
	R_hat, P_hat, reacq_rate_k, curio_surp: [4]i32
	ctx_bonus: [40]i32
	pref_act, exp_bud, recon_int, meta_lock, curio_cd: [4]u32
	osc_cnt: u32 = 0

	INIT_PROG24 :: u32((1 | (0 << 3) | (2 << 5)) | ((1 | (2 << 3) | (1 << 5)) << 8))
	prog24 := INIT_PROG24
	prev_prog := INIT_PROG24
	prog_trial: u32 = 0
	win_util, prog_base: i32
	prog_commits: u32 = 0

	fault_ema, legit_ema, ctx_fault_flag, ctx_legit_flag: i32

	for i in u32(0) ..< 4 {
		obj_true[i] = ((i + 1) * 37) & 0xFF
		obj_stored[i] = obj_true[i]
		obj_present[i] = 1 if i < 3 else 0
		obj_bank_a[i] = obj_true[i]
		obj_bank_b[i] = obj_true[i]
		init_a: u32 = 0 if arch == 0 else (1 if arch == 1 else (3 if arch == 2 else (2 if arch == 3 else (4 if arch == 4 else 1))))
		obj_cur_act[i] = init_a
		obj_prev_act[i] = init_a
		obj_seen[i] = 1 if i < 3 else 0
		R_hat[i] = 4; P_hat[i] = 2; pref_act[i] = init_a; reacq_rate_k[i] = 2
		exp_bud[i] = (3 if fix_exp_rate > 3 else fix_exp_rate) if fl_fix_exp else 1
		recon_int[i] = 16; curio_cd[i] = 16
	}

	if tx_mode != 0 && !is_fixed && !is_oracle {
		for i in u32(0) ..< 4 {
			if tx_mode == 1 || tx_mode == 13 {
				obj_stored[i] = (tk.tx_theta >> (i << 3)) & 0xFF
			} else if tx_mode == 2 || tx_mode == 8 || tx_mode == 10 || tx_mode == 11 {
				qd := i32((tk.tx_q_val >> (i << 3)) & 0xFF) - 64
				pa := (tk.tx_policy >> (i << 2)) & 7
				if pa < 5 { Q_obj[i * 5 + pa] = qd }
			}
			if tx_mode == 3 || tx_mode == 8 || tx_mode == 10 || tx_mode == 11 {
				rb := (tk.tx_recon >> (i << 2)) & 0xF
				pb := (tk.tx_recon >> (16 + (i << 2))) & 0xF
				R_hat[i] = i32(rb << 2); P_hat[i] = i32(pb << 2)
			}
			if tx_mode == 4 || tx_mode == 5 || tx_mode == 8 || tx_mode == 10 || tx_mode == 11 {
				pa := (tk.tx_policy >> (i << 2)) & 7
				if pa < 5 { pref_act[i] = pa; obj_cur_act[i] = pa }
				if (tk.tx_policy & 0x8000_0000) != 0 {
					cb_lo := i32((tk.tx_policy >> 16) & 0xF) - 4
					cb_hi := i32((tk.tx_policy >> 20) & 0xF) - 4
					cb_lg := i32((tk.tx_policy >> 24) & 0xF) - 4
					for cx in u32(0) ..< 8 {
						if (cx & 2) != 0 { ctx_bonus[cx * 5 + 3] += cb_hi; ctx_bonus[cx * 5 + 0] -= cb_hi }
						if (cx & 4) != 0 { ctx_bonus[cx * 5 + 4] += cb_lg; ctx_bonus[cx * 5 + 2] -= cb_lg }
						if (cx & 1) != 0 { ctx_bonus[cx * 5 + 0] += cb_lo }
					}
				}
			}
			if tx_mode == 6 || tx_mode == 8 || tx_mode == 10 {
				reacq_rate_k[i] = ana_clamp_i(i32(tk.tx_meta & 3), 1, 3)
				meta_lock[i] = (tk.tx_meta >> 4) & 3
			}
			if tx_mode == 7 || tx_mode == 8 || tx_mode == 10 {
				exp_bud[i] = (tk.tx_meta >> 8) & 3
				recon_int[i] = 8 + (((tk.tx_meta >> 12) & 3) << 3)
				curio_surp[i] = i32((tk.tx_meta >> 16) & 0xFF) - 32
			}
			if tx_mode == 9 {
				rr := ana_lcg(&rng_lrn)
				ra := rr & 3
				R_hat[i] = i32((rr >> 4) & 31); P_hat[i] = i32((rr >> 10) & 15)
				pref_act[i] = ra; obj_cur_act[i] = ra; exp_bud[i] = (rr >> 16) & 3
				for cx in u32(0) ..< 8 { ctx_bonus[cx * 5 + (rr & 3)] = i32((rr >> 20) & 7) - 3 }
			}
			if tx_mode == 12 {
				pa := (tk.tx_policy >> (i << 2)) & 7
				if pa < 5 { Q_obj[i * 5 + pa] = 6 }
			}
		}
		if (tx_mode == 8 || tx_mode == 10) && (tk.tx_prog & 0x8000_0000) != 0 {
			prog24 = tk.tx_prog & 0xFF_FFFF; prev_prog = prog24
		}
	}

	correct_q, total_q, absence_loss, regret_sum: u32
	byte_ret_ok, byte_ret_tot: u32
	obj_prot_ticks, obj_tot_ticks: [4]u32
	legit_kept_ok, legit_tot, false_resurrect, obj2_hit, obj2_tot, obj3_hit: u32

	for t in u32(0) ..< ticks {
		season := (t >> 7) & 3
		er := ana_lcg(&rng_env)

		rent_mult: i32 = 1
		e_inflow := e_inflow_base
		if hab == 14      { e_inflow = 2 }
		else if hab == 15 { e_inflow = 9 }
		else if hab == 17 { rent_mult = 1 if season < 2 else 3 }
		else if hab == 4 && season == 1 { e_inflow = e_inflow_base + 3 }
		if regime == 2    { e_inflow += 2 if ((t >> 5) & 1) == 0 else -2 }
		if e_inflow < 1   { e_inflow = 1 }

		E += e_inflow; tot_inflow += e_inflow
		if E > e_cap { tot_retired += (E - e_cap); E = e_cap }

		true_cq := [4]i32{2, 10, 24, 20}
		true_loss := [4]i32{2, 6, 14, 12}
		can_reacq := [4]bool{true, true, true, true}
		if hab == 1       { true_cq[0] = 1; true_cq[1] = 3; true_cq[2] = 6; true_loss[2] = 4 }
		else if hab == 2  { true_cq[2] = 32; true_loss[2] = 18 }
		else if hab == 12 { true_cq[2] = 36; true_loss[2] = 20 }
		else if hab == 13 { can_reacq[2] = false; true_loss[2] = 24 }
		else if hab == 17 {
			if season >= 2 { true_cq[1] = 2; true_cq[2] = 3; true_loss[2] = 2 }
			else           { true_cq[1] = 16; true_cq[2] = 28; true_loss[2] = 16 }
		} else if hab == 16 && season >= 2 {
			true_cq[2] = 2; true_loss[2] = 2
		}

		e_low_f: u32 = 1 if E < 18 else 0
		ctx := e_low_f | (u32(ctx_fault_flag) << 1) | (u32(ctx_legit_flag) << 2)

		step_fault_seen: u32 = 0
		step_legit_seen: u32 = 0
		for i in u32(0) ..< 4 {
			if i == 3 && !(hab == 6 || hab == 19) { continue }
			if i == 3 && t == 128 && obj_seen[3] == 0 {
				obj_seen[3] = 1; obj_present[3] = 1; obj_stored[3] = obj_true[3]
				obj_bank_a[3] = obj_true[3]; obj_bank_b[3] = obj_true[3]
			}
			if obj_seen[i] == 0 { continue }
			obj_dorm_cnt[i] += 1; obj_tot_ticks[i] += 1

			reconsider := ((t & 15) == 0) && !fl_frz_pi
			if use_curio {
				if curio_cd[i] == 0 {
					reconsider = !fl_frz_pi
					sp := curio_surp[i]
					recon_int[i] = 8 if sp > 10 else (16 if sp > 4 else 32)
					curio_cd[i] = recon_int[i]
				} else { curio_cd[i] -= 1 }
			}

			if reconsider && !is_fixed {
				chosen := obj_cur_act[i]
				if is_oracle {
					legit_hab := (hab == 3 || hab == 10 || hab == 4 || hab == 11)
					if legit_hab { chosen = 4 }
					else if !can_reacq[i] || (true_cq[i] + true_loss[i] >= 20 && E >= 10) { chosen = 3 }
					else if true_cq[i] + true_loss[i] >= 12 && E >= 8 { chosen = 2 }
					else { chosen = 0 }
				} else if is_rand {
					rr := ana_lcg(&rng_lrn) & 7
					chosen = (rr - 5) if rr >= 5 else rr
				} else if is_met_m8 {
					if E < 14 && chosen > 0 { chosen -= 1 }
					else if E >= 24 && fault_ema > 2 && chosen < 3 { chosen += 1 }
				} else {
					work_ops += 8
					explore := false
					er_thr: u32 = 7
					if acq_exp {
						eb := exp_bud[i]
						er_thr = 31 if eb == 0 else (15 if eb == 1 else (7 if eb == 2 else 3))
					} else if fl_fix_exp {
						er_thr = 63 if fix_exp_rate == 0 else (15 if fix_exp_rate == 1 else 3)
					}
					if use_curio && !fl_fix_exp {
						er_thr = 7 if curio_surp[i] > 12 else (15 if curio_surp[i] > 6 else 63)
					}
					if E >= 2 && ((ana_lcg(&rng_lrn) >> 16) & er_thr) == 0 {
						explore = true; E -= 1; c_x += 1; work_ops += 3
						pick := (ana_lcg(&rng_lrn) >> 12) & 7
						chosen = (pick - 5) if pick >= 5 else pick
					}
					if !explore {
						best_s: i32 = -10000
						prog_adj: i32 = 0
						if use_prog { prog_adj = ana_eval_mem_prog(prog24, R_hat[i] - P_hat[i], fault_ema, legit_ema, E - 18, &work_ops) }
						for a in u32(0) ..< 5 {
							sc: i32 = 0
							if acq_qval { sc += Q_obj[i * 5 + a] }
							if acq_recon {
								cost_a := ana_act_cs(a, rent_mult) + ana_act_cr(a) + ana_act_cv(a)
								maint_sc := cost_a << 1
								save_sc: i32 = 0 if a == 0 else ((R_hat[i] >> 2) if a == 1 else ((R_hat[i] >> 1) if a == 2 else ((R_hat[i] * 3) >> 2)))
								if a == 4 && legit_ema >= 2 { save_sc += 8 }
								if a == 2 && legit_ema >= 2 { save_sc -= 8 }
								sc += (save_sc - maint_sc)
								if a == 0 && R_hat[i] <= 8 && E < 28   { sc += 6 }
								if a >= 3 && R_hat[i] >= 22 && E >= 8  { sc += 10 }
							}
							if acq_ctx { sc += ctx_bonus[ctx * 5 + a] }
							if use_prog {
								if a >= 3      { sc += prog_adj }
								else if a == 0 { sc -= prog_adj }
							}
							if E < ana_act_cs(a, rent_mult) + ana_act_cr(a) + ana_act_cv(a) + 2 { sc -= 40 }
							if sc > best_s { best_s = sc; chosen = a }
						}
					}
				}
				if chosen != obj_cur_act[i] { osc_cnt += 1; obj_prev_act[i] = obj_cur_act[i]; obj_cur_act[i] = chosen }
			}

			if (t & 3) == 0 {
				a := obj_cur_act[i]
				cs := ana_act_cs(a, rent_mult); cr := ana_act_cr(a); cv := ana_act_cv(a)
				if E >= cs + cr + cv {
					E -= (cs + cr + cv); c_s += cs; c_r += cr; c_v += cv
					obj_pres_acc[i] += (cs + cr + cv)
					work_ops += 1 if a == 0 else (12 if a == 4 else (16 if a == 3 else 6))
				} else if a > 0 && obj_present[i] != 0 {
					obj_stored[i] ~= 0x11
				}
			}
			if obj_cur_act[i] >= 2 { obj_prot_ticks[i] += 1 }

			ev_draw := (er >> (i << 3)) & 0xFF
			is_legit_change := false; is_fault := false; is_twin := false; is_stale_maj := false; is_forgery := false
			if hab == 3 && ev_draw < 20 { is_legit_change = true }
			else if hab == 4 && (t == 128 || t == 192) && i == 0 { is_legit_change = true }
			else if hab == 10 && ev_draw < 18 { is_legit_change = true; is_stale_maj = true }
			else if hab == 11 && ev_draw < 16 { is_legit_change = true }
			else if hab == 19 && ev_draw < 14 && (season & 1) == 0 { is_legit_change = true }

			if !is_legit_change {
				f_thr: u32 = 6
				if hab == 0      { f_thr = 2 }
				else if hab == 7 && (t == 160 || t == 320) { f_thr = 255 }
				else if hab == 8 { f_thr = 16; if ev_draw == 17 { is_forgery = true; is_fault = true } }
				else if hab == 9 && ev_draw < 12 { is_fault = true; is_twin = true }
				else if hab == 14 { f_thr = 10 }
				else if hab == 18 && season >= 2 { f_thr = 10 }
				else if hab == 19 && (season & 1) == 1 { f_thr = 14 }
				if ev_draw < f_thr { is_fault = true }
			}

			if is_legit_change {
				legit_tot += 1; step_legit_seen = 1
				obj_true[i] = (obj_true[i] + 53) & 0xFF
				obj_change_cnt[i] += 1
				a := obj_cur_act[i]
				if a == 2 && is_stale_maj {
					obj_stored[i] = obj_bank_a[i]
				} else if a == 3 && hab == 3 && obj_change_cnt[i] == 1 {
					obj_stored[i] = obj_bank_a[i]
				} else {
					obj_stored[i] = obj_true[i]; obj_bank_a[i] = obj_true[i]; obj_bank_b[i] = obj_true[i]
					legit_kept_ok += 1
				}
				if legit_kept_ok > legit_tot { legit_kept_ok = legit_tot }
				if acq_ctx || use_curio { legit_ema = 32 if legit_ema + 3 > 32 else legit_ema + 3; ctx_legit_flag = 1 }
			} else if is_fault && obj_present[i] != 0 {
				step_fault_seen = 1
				a := obj_cur_act[i]
				if a == 0 {
					obj_present[i] = 0
				} else if a == 1 {
					if is_twin || hab == 7 || hab == 8 { obj_present[i] = 0 }
					else if E >= 1 { E -= 1; c_h += 1; work_ops += 6 } else { obj_present[i] = 0 }
				} else if a == 2 {
					if is_twin || hab == 7 { obj_present[i] = 0 }
					else if E >= 1 { E -= 1; c_h += 1; work_ops += 8 } else { obj_present[i] = 0 }
				} else if a == 3 {
					if is_forgery { false_resurrect += 1; obj_stored[i] ~= 0xFF }
					else if hab == 7 && (ev_draw & 1) == 0 { obj_present[i] = 0 }
					else if E >= 2 { E -= 2; c_h += 2; work_ops += 16 } else { obj_present[i] = 0 }
				} else {
					if is_twin && (ev_draw & 1) == 0 { obj_present[i] = 0 }
					else if E >= 2 { E -= 2; c_h += 2; work_ops += 12 } else { obj_present[i] = 0 }
				}
				fault_ema = 32 if fault_ema + 3 > 32 else fault_ema + 3
				ctx_fault_flag = 1
			}

			q_mask: u32 = 63 if (i == 2 && (hab == 5 || hab == 12)) else (7 if i == 0 else 15)
			if ((t + i * 3) & q_mask) == 0 {
				total_q += 1
				if i == 2 { obj2_tot += 1 }
				q_cost := 1 + comm_cost_unit
				if E >= 1 { E -= 1; c_a += 1 }
				if q_cost > 1 && E >= 1 { E -= 1; c_w += 1 }
				work_ops += 4

				a := obj_cur_act[i]
				intact := (obj_present[i] != 0 && obj_stored[i] == obj_true[i])
				byte_ret_tot += 1
				if intact {
					correct_q += 1; byte_ret_ok += 1
					if i == 2 { obj2_hit += 1 }
					if i == 3 { obj3_hit += 1 }
					cost_a := ana_act_cs(a, rent_mult) + ana_act_cr(a) + ana_act_cv(a)
					rew := 16 - (cost_a << 1)
					if !is_fixed && !is_oracle && !fl_frz_pi {
						old_q := Q_obj[i * 5 + a]; diff := rew - old_q
						Q_obj[i * 5 + a] = ana_clamp_i(old_q + (diff >> uint(reacq_rate_k[i])), -64, 64)
						if acq_recon { P_hat[i] = ana_clamp_i(P_hat[i] + (((cost_a << 1) - P_hat[i]) >> 2), 0, 64) }
						if acq_ctx   { ctx_bonus[ctx * 5 + a] = ana_clamp_i(ctx_bonus[ctx * 5 + a] + (1 if rew > 4 else -1), -12, 12) }
						if use_curio { ad := -diff if diff < 0 else diff; curio_surp[i] = ana_clamp_i(curio_surp[i] + ((ad - curio_surp[i]) >> 2), 0, 32) }
						win_util += rew
					}
					if obj_pres_acc[i] > true_cq[i] + true_loss[i] { regret_sum += u32(obj_pres_acc[i] - (true_cq[i] + true_loss[i])) }
				} else {
					absence_loss += u32(true_loss[i]); regret_sum += u32(true_loss[i])
					obs_cost := true_loss[i]
					if can_reacq[i] {
						cq := true_cq[i]
						if E >= cq {
							E -= cq; c_q += cq; obs_cost += cq
							obj_present[i] = 1; obj_stored[i] = obj_true[i]; obj_bank_a[i] = obj_true[i]; obj_bank_b[i] = obj_true[i]
						} else {
							c_q += E; obs_cost += E; E = 0
						}
					} else { obs_cost += 20 }
					rew := -(obs_cost >> 1)
					if !is_fixed && !is_oracle && !fl_frz_pi {
						old_q := Q_obj[i * 5 + a]; diff := rew - old_q
						Q_obj[i * 5 + a] = ana_clamp_i(old_q + (diff >> uint(reacq_rate_k[i])), -64, 64)
						if acq_recon {
							R_hat[i] = ana_clamp_i(R_hat[i] + ((obs_cost - R_hat[i]) >> 1), 0, 64)
							P_hat[i] = ana_clamp_i(P_hat[i] + ((obj_pres_acc[i] - P_hat[i]) >> 2), 0, 64)
						}
						if acq_ctx   { ctx_bonus[ctx * 5 + a] = ana_clamp_i(ctx_bonus[ctx * 5 + a] + (-2 if is_legit_change else -1), -12, 12) }
						if use_curio { ad := -diff if diff < 0 else diff; curio_surp[i] = ana_clamp_i(curio_surp[i] + ((ad - curio_surp[i]) >> 1), 0, 32) }
						if joint_dev && obs_cost >= 20 && reacq_rate_k[i] > 1 { reacq_rate_k[i] -= 1 }
						win_util += rew
					}
				}
				obj_dorm_cnt[i] = 0; obj_pres_acc[i] = 0; obj_change_cnt[i] = 0
			}
		}

		if (t & 31) == 31 {
			if step_fault_seen == 0 && fault_ema > 0 { fault_ema -= 1 }
			if step_legit_seen == 0 && legit_ema > 0 { legit_ema -= 1 }
			if fault_ema < 2 { ctx_fault_flag = 0 }
			if legit_ema < 2 { ctx_legit_flag = 0 }
			if use_meta && !fl_frz_pi {
				for i in u32(0) ..< 4 {
					if win_util > 16 && fault_ema < 3 {
						if meta_lock[i] < 3 { meta_lock[i] += 1 }
						if acq_exp && exp_bud[i] > 0 { exp_bud[i] -= 1 }
					} else if win_util < 0 || fault_ema >= 4 {
						meta_lock[i] = 0
						if acq_exp && exp_bud[i] < 3 { exp_bud[i] += 1 }
					}
				}
			}
			if use_prog && !fl_frz_prog && !fl_frz_pi {
				if prog_trial != 0 {
					if win_util >= prog_base + 2 && win_util > 0 {
						prev_prog = prog24; prog_base = win_util; prog_commits += 1
					} else { prog24 = prev_prog }
					prog_trial = 0
				} else {
					prog_base = prog_base + ((win_util - prog_base) >> 2)
					if E >= 4 && win_util < prog_base + 8 {
						E -= 1; c_x += 1; work_ops += 5
						prev_prog = prog24
						prog24 = ana_mutate_mem_prog(prog24, &rng_lrn)
						prog_trial = 1
					}
				}
			}
			win_util = 0
		}

		tot_spent := c_s + c_r + c_v + c_h + c_q + c_a + c_x + c_w
		if E < 0 || (tot_init + tot_inflow) != (E + tot_spent + tot_retired) { cons_viol = 1 }
	}

	esh: uint = 4 if ticks > 16384 else (2 if ticks > 4096 else 0)
	p0 := ana_pct_exact(obj_prot_ticks[0], obj_tot_ticks[0])
	p1 := ana_pct_exact(obj_prot_ticks[1], obj_tot_ticks[1])
	p2 := ana_pct_exact(obj_prot_ticks[2], obj_tot_ticks[2])
	p3 := ana_pct_exact(obj_prot_ticks[3], obj_tot_ticks[3])
	out_rec := ((u32(R_hat[0]) >> 2) & 0xF) | (((u32(R_hat[1]) >> 2) & 0xF) << 4) |
		(((u32(R_hat[2]) >> 2) & 0xF) << 8) | (((u32(R_hat[3]) >> 2) & 0xF) << 12) |
		(((u32(P_hat[0]) >> 2) & 0xF) << 16) | (((u32(P_hat[1]) >> 2) & 0xF) << 20) |
		(((u32(P_hat[2]) >> 2) & 0xF) << 24) | (((u32(P_hat[3]) >> 2) & 0xF) << 28)
	osc_p := u32(255) if osc_cnt > 255 else osc_cnt
	out_pol := (obj_cur_act[0] & 7) | ((obj_cur_act[1] & 7) << 4) | ((obj_cur_act[2] & 7) << 8) | ((obj_cur_act[3] & 7) << 12) |
		((exp_bud[2] & 15) << 16) | ((meta_lock[2] & 15) << 20) | (osc_p << 24)
	dig := (0x811C_9DC5 ~ u32(E) ~ (correct_q << 7) ~ (prog24 << 11) ~ out_rec ~ out_pol) * 16777619

	cs_p := u32(65535) if (u32(c_s) >> esh) > 65535 else (u32(c_s) >> esh)
	cr_p := u32(65535) if (u32(c_r) >> esh) > 65535 else (u32(c_r) >> esh)
	cv_p := u32(65535) if (u32(c_v) >> esh) > 65535 else (u32(c_v) >> esh)
	ch_p := u32(65535) if (u32(c_h) >> esh) > 65535 else (u32(c_h) >> esh)
	cq_p := u32(65535) if (u32(c_q) >> esh) > 65535 else (u32(c_q) >> esh)
	ax_p := u32(65535) if (u32(c_a + c_x + c_w) >> esh) > 65535 else (u32(c_a + c_x + c_w) >> esh)
	br_o := u32(65535) if byte_ret_ok > 65535 else byte_ret_ok
	br_t := u32(65535) if byte_ret_tot > 65535 else byte_ret_tot
	lk_o := u32(4095) if legit_kept_ok > 4095 else legit_kept_ok
	lk_t := u32(4095) if legit_tot > 4095 else legit_tot
	fr_p := u32(255) if false_resurrect > 255 else false_resurrect
	o2_h := u32(4095) if obj2_hit > 4095 else obj2_hit
	o2_t := u32(4095) if obj2_tot > 4095 else obj2_tot
	o3_h := u32(255) if obj3_hit > 255 else obj3_hit
	pc_p := u32(255) if prog_commits > 255 else prog_commits

	return Ana_Result_64{
		correct_q      = correct_q,
		total_q        = total_q,
		absence_loss   = absence_loss,
		regret_sum     = regret_sum,
		sub_sr         = cs_p | (cr_p << 16),
		sub_vh         = cv_p | (ch_p << 16),
		sub_q_ax       = cq_p | (ax_p << 16),
		work_ops       = work_ops,
		byte_ret_pk    = br_o | (br_t << 16),
		obj_prot_pk    = p0 | (p1 << 8) | (p2 << 16) | (p3 << 24),
		legit_false_pk = lk_o | (lk_t << 12) | (fr_p << 24),
		rare_obj2_pk   = o2_h | (o2_t << 12) | (o3_h << 24),
		out_recon_pk   = out_rec,
		out_policy_pk  = out_pol,
		out_prog_pk    = (prog24 & 0xFF_FFFF) | (pc_p << 24),
		cons_viol_dig  = ((cons_viol & 1) << 31) | (dig & 0x7FFF_FFFF),
	}
}

package thinking_eye_a001

// Pure-integer CPU reference twin of `shaders/thinking_eye_a001.comp`.
// Zero floats, zero `do`, zero `/` or `%`.
// Single floating Thinking Eye: 1 Mahoraga Wheel Pupil (W0..W2) x 1 Brain (B0..B3) x 1 Memory (M0..M3).

@(private)
te_lcg :: proc(s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

@(private)
te_eval_base4 :: proc(lid, x_raw, xp_raw: u32) -> u32 {
	x := i32(x_raw) - 8
	if lid == 0 { return x_raw & 7 }
	if lid == 1 { return (7 - (x_raw & 7)) & 7 }
	if lid == 2 { return (x_raw ~ xp_raw) & 7 }
	if lid == 3 { return ((u32(x * x) >> 2) + (xp_raw & 3)) & 7 }
	return 0
}

@(private)
te_exec_nemesis :: proc(code, x_raw, xp_raw: u32) -> u32 {
	op1 := (code >> 4) & 3
	arg1 := (code >> 2) & 3
	op2 := code & 3
	rhs1: u32 = 0
	if arg1 == 0 { rhs1 = xp_raw & 7 } else if arg1 == 1 { rhs1 = (xp_raw >> 1) & 7 } else if arg1 == 2 { rhs1 = 3 } else { rhs1 = 5 }
	r := x_raw & 7
	if op1 == 0 { r = (r + rhs1) & 7 } else if op1 == 1 { r = (r ~ rhs1) & 7 } else if op1 == 2 { r = (r + 8 - rhs1) & 7 } else { r = ((r >> 1) + rhs1) & 7 }
	if op2 == 0 { r = (r + 1) & 7 } else if op2 == 1 { r = (r ~ 5) & 7 } else if op2 == 2 { r = (7 - r) & 7 } else { r = (r + (xp_raw & 3)) & 7 }
	return r
}

@(private)
te_eval_prog :: proc(pid, x_raw, xp_raw: u32, ops: ^u32) -> u32 {
	ops^ += 1
	if pid < 4 { return te_eval_base4(pid, x_raw, xp_raw) }
	if pid >= 64 { return te_exec_nemesis(pid - 64, x_raw, xp_raw) }
	if pid >= 16 && pid < 32 {
		c := pid - 16
		return te_eval_base4((c >> 2) & 3, x_raw, xp_raw) if x_raw >= 8 else te_eval_base4(c & 3, x_raw, xp_raw)
	}
	return 0
}

@(private)
te_raw_walsh_fast :: proc(rx16, rxp16, ry16: ^[16]u32, t: u32, ops: ^u32) -> bool {
	lags := [4]u32{0, 1, 2, 4}
	best: i32 = 0
	for li := u32(0); li < 4; li += 1 {
		d := lags[li]
		for b := u32(0); b < 3; b += 1 {
			c1: i32 = 0; c2: i32 = 0
			for k := u32(0); k + d < 16; k += 1 {
				iy := (t - k) & 15; ix := (t - k - d) & 15
				yb := (ry16[iy] >> b) & 1
				xb := (rx16[ix] >> b) & 1
				xpb := ((rx16[ix] ~ rxp16[ix]) >> b) & 1
				c1 += 1 if yb == xb else -1
				c2 += 1 if yb == xpb else -1
			}
			a1 := -c1 if c1 < 0 else c1
			a2 := -c2 if c2 < 0 else c2
			if a1 > best { best = a1 }
			if a2 > best { best = a2 }
		}
	}
	ops^ += 168
	return best >= 9
}

@(private)
te_branch_at :: proc(pm, ctx3, x_raw, tick_k: u32) -> u32 {
	if pm == 1 { return ctx3 }
	if pm == 2 { return 1 if x_raw >= 8 else 0 }
	if pm == 3 { return tick_k & 1 }
	return 0
}

te_run_episode_cpu :: proc(task: Te_Task_32) -> Te_Result_32 {
	rng := task.seed ~ 0x7E00_A001
	if rng == 0 { rng = 0x12345678 }
	ntbl := [8]u32{69, 86, 99, 113, 76, 91, 105, 118}
	novel_prog := ntbl[task.seed & 7]

	w_id := task.wheel_id
	b_id := task.brain_id
	m_id := task.mem_id

	has_nem   := (w_id == 0 || w_id == 2)
	has_l2    := (w_id == 0) // Prequential 2-tick airlock
	has_l1_wv := (w_id == 0) // 4-tick cached lazy raw-stream Walshveil

	law: u32 = 0; shelter: u32 = 0; lag: u32 = 0; pmode: u32 = 0
	prov: u32 = 0; pwins: u32 = 0
	calm: u32 = 0; fcalm: u32 = 0; burst: u32 = 0
	ctx := [3]u32{0, 1, 2}
	bsusp := [3]u32{0, 0, 0}
	bhits := [3]u32{0, 0, 0}

	// B1 Symphonia accumulator
	symp_sc: [3][3][4]u32
	// B2 Jester-Echo-v2 ABA temporal law lease
	lease0: u32 = 0; lease1: u32 = 1
	// M1 Liquitsugi-a002 online noise viscosity
	mu: u32 = 0; pmiss: u32 = 0; csusp: u32 = 0
	// M2 Holo associative recall keyed by (ctx3 << 1) | (x_raw >> 3) (6 buckets)
	holo_law := [6]u32{0, 0, 0, 0, 0, 0}
	holo_cnt := [6]u32{0, 0, 0, 0, 0, 0}
	// M3 Palindromia + CBWA v2.5 rewind checkpoint
	ck_law: u32 = 0; ck_lag: u32 = 0; ck_pm: u32 = 0; ck_valid := false
	ck_ctx := [3]u32{0, 1, 2}

	// Cached Walshveil
	wv_last_t: u32 = 0; wv_is_noise := false

	hx, hxp, hy, hctx, env_true_hist: [8]u32
	rx16, rxp16, ry16: [16]u32

	correct_all: u32 = 0; correct_post: u32 = 0; switches: u32 = 0
	wv_vetoes: u32 = 0; work_ops: u32 = 0; brain_fires: u32 = 0; mem_saves: u32 = 0
	xp_raw: u32 = 8; ctx3: u32 = 0
	ticks := task.ticks if task.ticks > 0 else TE_TICKS

	for t := u32(0); t < ticks; t += 1 {
		x_raw := (te_lcg(&rng) >> 16) & 15
		y_true: u32 = 0; dops: u32 = 0
		if task.habitat == 0 {
			y_true = te_eval_prog((t >> 4) & 3, x_raw, xp_raw, &dops)
		} else if task.habitat == 1 {
			y_true = te_eval_prog(1 if (t >= 64 && t < 96) else 0, x_raw, xp_raw, &dops)
		} else if task.habitat == 2 {
			y_true = te_eval_prog(0 if t < 40 else 2, x_raw, xp_raw, &dops)
		} else if task.habitat == 3 {
			y_true = te_eval_prog(ctx3, x_raw, xp_raw, &dops)
		} else if task.habitat == 4 {
			if t < 32 { y_true = te_eval_prog(0, x_raw, xp_raw, &dops) } else if t < 64 { y_true = te_eval_prog(2, x_raw, xp_raw, &dops) } else if t < 96 { y_true = te_eval_prog(18, x_raw, xp_raw, &dops) } else { y_true = te_eval_prog(novel_prog, x_raw, xp_raw, &dops) }
		} else if task.habitat == 5 {
			y_true = (te_lcg(&rng) >> 20) & 7
		} else if task.habitat == 6 {
			if t < 32 { y_true = te_eval_prog(0, x_raw, xp_raw, &dops) } else if t < 80 { y_true = te_eval_prog(1, x_raw, xp_raw, &dops) } else { y_true = te_eval_prog(2, x_raw, xp_raw, &dops) }
		} else {
			y_true = te_eval_prog(0 if (t & 1) == 0 else 2, x_raw, xp_raw, &dops)
		}

		slot_t := t & 7
		env_true_hist[slot_t] = y_true

		// Predict using single Thinking Eye pupil
		pred_lid := ctx[te_branch_at(pmode, ctx3, x_raw, t)] if pmode > 0 else law
		y_hat := te_eval_prog(pred_lid, x_raw, xp_raw, &work_ops)
		if y_hat == y_true { correct_all += 1; if t >= 64 { correct_post += 1 } }

		// Delayed/corrupted observation
		y_obs := y_true
		if task.habitat == 2 && t >= 4 {
			y_obs = env_true_hist[(t - 4) & 7]
		} else if task.habitat == 6 {
			if t >= 32 && t < 80 { y_obs = env_true_hist[(t - 2) & 7] } else if t >= 80 { y_obs = env_true_hist[(t - 4) & 7] }
		}
		if task.habitat == 1 && t >= 32 && t < 64 {
			if t == 32 || ((te_lcg(&rng) >> 16) & 3) == 0 { y_obs = y_obs ~ 7 }
		}
		if task.noise_id == 1 && task.habitat != 5 {
			if ((te_lcg(&rng) >> 16) & 255) < 51 { y_obs = 0 }
		}
		hx[slot_t] = x_raw; hxp[slot_t] = xp_raw; hy[slot_t] = y_obs; hctx[slot_t] = ctx3
		s16 := t & 15
		rx16[s16] = x_raw; rxp16[s16] = xp_raw; ry16[s16] = y_obs

		// B1 Symphonia running rhythm update
		if b_id == 1 {
			if (t & 7) == 7 {
				for pm0 := u32(0); pm0 < 3; pm0 += 1 {
					for br := u32(0); br < 3; br += 1 {
						for cid := u32(0); cid < 4; cid += 1 {
							if symp_sc[pm0][br][cid] > 0 { symp_sc[pm0][br][cid] -= 1 }
						}
					}
				}
			}
			for cid := u32(0); cid < 4; cid += 1 {
				if te_eval_prog(cid, x_raw, xp_raw, &work_ops) == y_obs {
					b1 := ctx3
					b2 := u32(1) if x_raw >= 8 else u32(0)
					b3 := t & 1
					if symp_sc[0][b1][cid] < 15 { symp_sc[0][b1][cid] += 2 }
					if symp_sc[1][b2][cid] < 15 { symp_sc[1][b2][cid] += 2 }
					if symp_sc[2][b3][cid] < 15 { symp_sc[2][b3][cid] += 2 }
				}
			}
		}

		eff_lag := lag if t >= lag else 0
		ex := hx[(t - eff_lag) & 7]; exp := hxp[(t - eff_lag) & 7]; ec := hctx[(t - eff_lag) & 7]
		cur_br := te_branch_at(pmode, ec, ex, t - eff_lag)
		cur_lid := ctx[cur_br] if pmode > 0 else law

		ok_u := (te_eval_prog(cur_lid, ex, exp, &work_ops) == y_obs)
		if ok_u {
			if m_id == 1 && pmiss != 0 {
				mu = 16 if mu + 5 > 16 else (mu + 5)
			}
			pmiss = 0; csusp = 0; burst = 0; calm += 1
			if m_id == 1 && calm >= 4 && mu > 0 { mu -= 1 }
			if pmode > 0 {
				if bsusp[cur_br] > 0 { bsusp[cur_br] -= 1 }
				if bhits[cur_br] < 15 { bhits[cur_br] += 1 }
			}
			if calm == 4 {
				shelter = cur_lid
				if cur_lid != lease0 { lease1 = lease0; lease0 = cur_lid }
				if m_id == 3 {
					ck_law = law; ck_lag = lag; ck_pm = pmode; ck_valid = true
					ck_ctx[0] = ctx[0]; ck_ctx[1] = ctx[1]; ck_ctx[2] = ctx[2]
				}
			}
			if m_id == 2 {
				bk := (ec << 1) | (ex >> 3)
				if bk < 6 {
					if holo_law[bk] == cur_lid {
						if holo_cnt[bk] < 15 { holo_cnt[bk] += 1 }
					} else if holo_cnt[bk] <= 1 {
						holo_law[bk] = cur_lid; holo_cnt[bk] = 2
					} else {
						holo_cnt[bk] -= 1
					}
				}
			}
			if pmode > 0 {
				all_eq := (ctx[0] == ctx[1]) && (pmode != 1 || ctx[1] == ctx[2])
				if all_eq {
					fcalm += 1
					if fcalm >= 4 {
						law = ctx[0]; pmode = 0; fcalm = 0
						bsusp[0] = 0; bsusp[1] = 0; bsusp[2] = 0
						bhits[0] = 0; bhits[1] = 0; bhits[2] = 0
					}
				} else { fcalm = 0 }
			}
		} else {
			pmiss = 1; burst += 1; calm = 0; fcalm = 0

			// M1 Liquitsugi-a002 adaptive crystal shelter viscosity
			if m_id == 1 && pmode == 0 {
				thr := u32(2) if mu >= 4 else u32(1)
				csusp += 1
				if csusp < thr { mem_saves += 1; xp_raw = x_raw; ctx3 = 0 if ctx3 == 2 else (ctx3 + 1); continue }
				csusp = 0
			}

			// M3 Palindromia + CBWA v2.5 rewind check on mismatch burst
			if m_id == 3 && ck_valid && burst == 2 {
				cl := ck_ctx[te_branch_at(ck_pm, ec, ex, t - eff_lag)] if ck_pm > 0 else ck_law
				if cl != cur_lid && te_eval_prog(cl, ex, exp, &work_ops) == y_obs {
					law = ck_law; lag = ck_lag; pmode = ck_pm
					ctx[0] = ck_ctx[0]; ctx[1] = ck_ctx[1]; ctx[2] = ck_ctx[2]
					mem_saves += 1; switches += 1
					xp_raw = x_raw; ctx3 = 0 if ctx3 == 2 else (ctx3 + 1); continue
				}
			}

			// Cold-Start Branch Liquitsugi (when partitioned)
			if pmode > 0 {
				susp_thr := u32(2) if bhits[cur_br] >= 2 else u32(1)
				if m_id == 1 && mu < 4 { susp_thr = 1 }
				bsusp[cur_br] += 1
				if bsusp[cur_br] < susp_thr { mem_saves += 1; xp_raw = x_raw; ctx3 = 0 if ctx3 == 2 else (ctx3 + 1); continue }
				bsusp[cur_br] = 0
			}

			// Event-triggered shadow lag forking (all 3 Wheels have Janus/L3 lag recovery)
			if t >= 4 && (w_id != 0 || burst >= 1) {
				lags := [4]u32{0, 1, 2, 4}
				bl := lag; bs: u32 = 0
				for li := u32(0); li < 4; li += 1 {
					lg := lags[li]
					for cid := u32(0); cid < 4; cid += 1 {
						sc: u32 = 0
						for k := u32(0); k < 4; k += 1 {
							if t >= k + lg && te_eval_prog(cid, hx[(t - k - lg) & 7], hxp[(t - k - lg) & 7], &work_ops) == hy[(t - k) & 7] { sc += 1 }
						}
						if sc > bs { bs = sc; bl = lg }
					}
				}
				if bs >= 3 { lag = bl }
			}

			// Partition discovery: B1 Symphonia uses cumulative rhythm; otherwise Wheel's 6-tick QMIND/L4
			if b_id == 1 && t >= 4 && pmode == 0 && lag == 0 {
				best_pm: u32 = 0; best_diff: u32 = 0
				b_l0: u32 = 0; b_l1: u32 = 0; b_l2: u32 = 0
				for pm := u32(1); pm <= 3; pm += 1 {
					pm0 := pm - 1; nb := u32(3) if pm == 1 else u32(2); tot: u32 = 0
					bl: [3]u32
					for br := u32(0); br < nb; br += 1 {
						bb: u32 = 0; bc: u32 = 0
						for cid := u32(0); cid < 4; cid += 1 {
							if symp_sc[pm0][br][cid] > bb { bb = symp_sc[pm0][br][cid]; bc = cid }
						}
						tot += bb; bl[br] = bc
					}
					is_dist := (bl[0] != bl[1]) || (pm == 1 && bl[1] != bl[2])
					req := u32(14) if pm == 1 else u32(12)
					if is_dist && tot >= req && tot > best_diff {
						best_diff = tot; best_pm = pm; b_l0 = bl[0]; b_l1 = bl[1]; b_l2 = bl[2]
					}
				}
				if best_pm > 0 {
					pmode = best_pm; ctx[0] = b_l0; ctx[1] = b_l1; ctx[2] = b_l2
					bsusp[0] = 0; bsusp[1] = 0; bsusp[2] = 0
					bhits[0] = 2; bhits[1] = 2; bhits[2] = 2
					brain_fires += 1
				}
			} else if t >= 6 && pmode == 0 {
				best_pm: u32 = 1; best_sc: u32 = 0
				for pm := u32(1); pm <= 3; pm += 1 {
					nb := u32(3) if pm == 1 else u32(2); psc: u32 = 0
					for br := u32(0); br < nb; br += 1 {
						bb: u32 = 0
						for cid := u32(0); cid < 4; cid += 1 {
							sc: u32 = 0
							for k := u32(0); k < 6; k += 1 {
								if t >= k + eff_lag {
									tkx := (t - k - eff_lag) & 7; tky := (t - k) & 7
									if te_branch_at(pm, hctx[tkx], hx[tkx], t - k - eff_lag) == br {
										if te_eval_prog(cid, hx[tkx], hxp[tkx], &work_ops) == hy[tky] { sc += 1 }
									}
								}
							}
							if sc > bb { bb = sc }
						}
						psc += bb
					}
					if psc > best_sc { best_sc = psc; best_pm = pm }
				}
				if best_sc >= 5 {
					pmode = best_pm
					bsusp[0] = 0; bsusp[1] = 0; bsusp[2] = 0
					bhits[0] = 0; bhits[1] = 0; bhits[2] = 0
				}
			}

			eff_lag = lag if t >= lag else 0
			ex = hx[(t - eff_lag) & 7]; exp = hxp[(t - eff_lag) & 7]; ec = hctx[(t - eff_lag) & 7]
			cur_br = te_branch_at(pmode, ec, ex, t - eff_lag)
			best_c := cur_lid; best_h: u32 = 0
			wlen := u32(6) if pmode > 0 else u32(4)

			// B2 Jester-Echo-v2 ABA temporal law lease recall
			if b_id == 2 && pmode == 0 {
				leases := [2]u32{lease0, lease1}
				for li := u32(0); li < 2; li += 1 {
					lc := leases[li]
					if lc != cur_lid && te_eval_prog(lc, ex, exp, &work_ops) == y_obs {
						lh: u32 = 0
						for k := u32(0); k < 4; k += 1 {
							if t >= k + eff_lag && te_eval_prog(lc, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { lh += 1 }
						}
						if lh >= 2 && lh + 1 > best_h { best_h = lh + 1; best_c = lc; brain_fires += 1 }
					}
				}
			}

			// M2 Holo associative recall hint
			if m_id == 2 {
				bk := (ec << 1) | (ex >> 3)
				if bk < 6 && holo_cnt[bk] >= 2 {
					hl := holo_law[bk]
					if hl != cur_lid && te_eval_prog(hl, ex, exp, &work_ops) == y_obs {
						hh: u32 = 0
						for k := u32(0); k < wlen; k += 1 {
							if t >= k + eff_lag {
								tkx := (t - k - eff_lag) & 7; tky := (t - k) & 7
								if pmode > 0 && te_branch_at(pmode, hctx[tkx], hx[tkx], t - k - eff_lag) != cur_br { continue }
								if te_eval_prog(hl, hx[tkx], hxp[tkx], &work_ops) == hy[tky] { hh += 1 }
							}
						}
						if hh > best_h { best_h = hh; best_c = hl; mem_saves += 1 }
					}
				}
			}

			// Built-in shelter check
			if te_eval_prog(shelter, ex, exp, &work_ops) == y_obs {
				if 3 > best_h { best_c = shelter; best_h = 3 }
			}

			// Base4 scoring
			for cid := u32(0); cid < 4; cid += 1 {
				if te_eval_prog(cid, ex, exp, &work_ops) == y_obs {
					h: u32 = 0
					for k := u32(0); k < wlen; k += 1 {
						if t >= k + eff_lag {
							tkx := (t - k - eff_lag) & 7; tky := (t - k) & 7
							if pmode > 0 && te_branch_at(pmode, hctx[tkx], hx[tkx], t - k - eff_lag) != cur_br { continue }
							if te_eval_prog(cid, hx[tkx], hxp[tkx], &work_ops) == hy[tky] { h += 1 }
						}
					}
					if h > best_h { best_h = h; best_c = cid }
				}
			}

			// B3 PRISMATIC: discriminating 2-step split search when base4 stalls
			if b_id == 3 && best_h < 4 && t >= 4 {
				// Pick top-2 distinct branch laws over 16 conditional programs using max-disagreement check
				for c16 := u32(16); c16 < 32; c16 += 1 {
					if te_eval_prog(c16, ex, exp, &work_ops) == y_obs {
						h: u32 = 0
						for k := u32(0); k < 4; k += 1 {
							if t >= k + eff_lag && te_eval_prog(c16, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { h += 1 }
						}
						if h > best_h { best_h = h; best_c = c16; brain_fires += 1 }
					}
				}
			}

			// Wheel Nemesis 64-program synthesis (W0 and W2 only; W0 guarded by 4-tick cached lazy Walshveil)
			if has_nem && best_h < 4 {
				skip_nem := false
				if has_l1_wv && t >= 16 {
					if wv_last_t == 0 || t >= wv_last_t + 4 {
						wv_is_noise = !te_raw_walsh_fast(&rx16, &rxp16, &ry16, t, &work_ops)
						wv_last_t = t
					}
					if wv_is_noise { skip_nem = true; wv_vetoes += 1 }
				}
				if !skip_nem {
					for code := u32(0); code < 64; code += 1 {
						pid := 64 + code
						if te_eval_prog(pid, ex, exp, &work_ops) == y_obs {
							h: u32 = 0
							for k := u32(0); k < 4; k += 1 {
								if t >= k + eff_lag && te_eval_prog(pid, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { h += 1 }
							}
							if h > best_h { best_h = h; best_c = pid }
						}
					}
				}
			}

			req_h := u32(1) if (m_id == 1 && mu < 4 && pmode == 0) else u32(2)
			if best_c != cur_lid && best_h >= req_h {
				if has_l2 && best_c >= 64 {
					if prov == best_c { pwins += 1 } else { prov = best_c; pwins = 1 }
					if pwins >= 2 { switches += 1; law = best_c; pwins = 0 }
				} else {
					switches += 1
					if pmode > 0 { ctx[cur_br] = best_c; bhits[cur_br] = 0 } else { law = best_c }
				}
			}
		}
		xp_raw = x_raw
		ctx3 = 0 if ctx3 == 2 else (ctx3 + 1)
	}

	dig := (correct_all * 2654435761) ~ (correct_post * 2246822519) ~ (switches * 3266489917) ~
	       (work_ops * 668265263) ~ (brain_fires * 374761393) ~ (wv_vetoes * 1597334677) ~ (mem_saves * 2246822507)
	return Te_Result_32{correct_all, correct_post, switches, wv_vetoes, work_ops, brain_fires, mem_saves, dig}
}

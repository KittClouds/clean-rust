package physis_a002

// ============================================================================
// CRUCIBLE 2 · TRUTH-BLIND PHYSIS GEL UNDERNEATH PROTEUS-A002 (CPU Twin)
//   "The gel knows neither truth nor error."
//   The gel receives ONLY unsigned internal slab activity (pred_i != prev_pred_i
//   and pairwise slab disagreement pred_i != pred_j) — ZERO y_true, ZERO y_obs,
//   ZERO ok_i, ZERO shunger!
//   The gel's local permeability K[i] sets seam.transmission for docking & morphing.
//   Arms 0..7 test:
//     0: C0_A2_BRK0_BASE        (CHAMP_A2_BRK0 baseline, WALSHVEIL on, no gel)
//     1: C1_A2_NO_WALSH         (CHAMP_A2_BRK0, WALSHVEIL off, no gel)
//     2: C2_GEL_THIN_ONLY       (Shear-thinning channel gel ONLY, WALSHVEIL off)
//     3: C3_GEL_OOBLECK_ONLY    (Shear-thinning + Oobleck shear-thickening gel ONLY, WALSHVEIL off)
//     4: C4_GEL_THIN_PLUS_WV    (Shear-thinning gel + WALSHVEIL)
//     5: C5_GEL_OOBLECK_PLUS_WV (Oobleck gel + WALSHVEIL)
//     6: C6_B4_FULL_BASE        (CHAMP_B4_FULL BRK2 baseline, WALSHVEIL on, no gel)
//     7: C7_B4_OOBLECK_PLUS_WV  (CHAMP_B4_FULL BRK2 + Oobleck gel + WALSHVEIL)
//   Pure integer, zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

@(private)
ph2_lcg :: proc(s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

@(private)
ph2_pop8 :: #force_inline proc(x: u32) -> u32 {
	v := x & 0xFF
	v -= (v >> 1) & 0x55
	v = (v & 0x33) + ((v >> 2) & 0x33)
	return (v + (v >> 4)) & 0x0F
}

@(private)
ph2_eval_base4 :: proc(lid, x_raw, xp_raw: u32) -> u32 {
	x := i32(x_raw) - 8
	if lid == 0 { return x_raw & 7 }
	if lid == 1 { return (7 - (x_raw & 7)) & 7 }
	if lid == 2 { return (x_raw ~ xp_raw) & 7 }
	if lid == 3 { return ((u32(x * x) >> 2) + (xp_raw & 3)) & 7 }
	return 0
}

@(private)
ph2_exec_nemesis :: proc(code, x_raw, xp_raw: u32) -> u32 {
	op1 := (code >> 4) & 3; arg1 := (code >> 2) & 3; op2 := code & 3
	rhs1: u32 = 0
	if arg1 == 0 { rhs1 = xp_raw & 7 } else if arg1 == 1 { rhs1 = (xp_raw >> 1) & 7 } else if arg1 == 2 { rhs1 = 3 } else { rhs1 = 5 }
	r := x_raw & 7
	if op1 == 0 { r = (r + rhs1) & 7 } else if op1 == 1 { r = (r ~ rhs1) & 7 } else if op1 == 2 { r = (r + 8 - rhs1) & 7 } else { r = ((r >> 1) + rhs1) & 7 }
	if op2 == 0 { r = (r + 1) & 7 } else if op2 == 1 { r = (r ~ 5) & 7 } else if op2 == 2 { r = (7 - r) & 7 } else { r = (r + (xp_raw & 3)) & 7 }
	return r
}

@(private)
ph2_warper_dock_legal :: proc(a, b, p_a, o_b, m_a: u32) -> bool {
	if a == b { return false }
	if p_a == 3 && o_b == 1 && m_a == 0 { return false }
	return true
}

@(private)
ph2_fano_neighbor :: #force_inline proc(a, b: u32) -> bool {
	d := (b + 8 - a) & 7
	return d == 1 || d == 2 || d == 4
}

@(private)
ph2_eval_slab :: proc(o, p, m, x_raw, xp_raw, partner_v, carry: u32, ops: ^u32) -> u32 {
	ops^ += 1
	a := x_raw & 7
	b := xp_raw & 7
	if p == 1 { b = (xp_raw >> 1) & 7 }
	else if p == 2 { b = partner_v & 7 }
	else if p == 3 { b = (x_raw ~ xp_raw) & 7 }
	else if p == 4 { b = 3 }
	else if p == 5 { b = 5 }

	r: u32 = 0
	if o == 0 { r = (a + b) & 7 }
	else if o == 1 { r = (a ~ b) & 7 }
	else if o == 2 { r = (a + 8 - b) & 7 }
	else if o == 3 { r = ((a >> 1) + b) & 7 }
	else if o == 4 { xs := i32(x_raw) - 8; r = ((u32(xs * xs) >> 2) + (b & 3)) & 7 }
	else if o == 5 { r = (7 - a) & 7 }
	else if o == 6 { r = (a + b + (carry & 1)) & 7 }
	else { if p == 1 { r = 3 } else if p == 3 { r = 5 } else { r = a } }

	if m == 1 { r = (r + 1) & 7 }
	else if m == 2 { r = (r ~ 5) & 7 }
	else if m == 3 { r = (7 - r) & 7 }
	else if m == 4 { r = (r + (xp_raw & 3)) & 7 }
	else if m == 5 { r = (r ~ 3) & 7 }
	return r
}

@(private)
ph2_lag_val :: #force_inline proc(ri: u32) -> u32 {
	if ri == 1 { return 2 }
	if ri == 2 { return 4 }
	return 0
}

@(private)
ph2_raw_walsh_peak :: proc(rx16, rxp16, ry16: ^[16]u32, t: u32, ops: ^u32) -> i32 {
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
				ops^ += 2
			}
			a1 := -c1 if c1 < 0 else c1; a2 := -c2 if c2 < 0 else c2
			if a1 > best { best = a1 }
			if a2 > best { best = a2 }
		}
	}
	return best
}

@(private)
ph2_soft_q_wt :: #force_inline proc(sev: i32) -> u32 {
	if sev <= 0 { return 0 }
	u := u32(sev)
	return ((u * u) >> 2) + 1
}

ph2_run_episode_cpu :: proc(task: Ph2_Task_32) -> Ph2_Result_32 {
	rng := task.seed ~ 0x9E37_79B9
	if rng == 0 { rng = 0x1234_5678 }
	arm := task.arm_id

	// Arm decoding:
	//   use_brk2:    arms 6, 7 (CHAMP_B4_FULL, STAR) vs arms 0..5 (CHAMP_A2_BRK0, FANO21)
	//   use_walsh:   arms 0, 4, 5, 6, 7
	//   gel_mode:    0=off (0,1,6), 1=thin (2,4), 2=oobleck (3,5,7)
	use_brk2  := (arm == 6 || arm == 7)
	use_walsh := (arm == 0 || arm == 4 || arm == 5 || arm == 6 || arm == 7)
	gel_mode: u32 = 0
	if arm == 2 || arm == 4 { gel_mode = 1 } else if arm == 3 || arm == 5 || arm == 7 { gel_mode = 2 }

	env_law0 := (ph2_lcg(&rng) >> 16) & 3
	env_law1 := (env_law0 + 1 + ((ph2_lcg(&rng) >> 16) & 1)) & 3
	env_law2 := (env_law1 + 1) & 3
	ood_code := (ph2_lcg(&rng) >> 16) & 63
	ctx_laws := [3]u32{env_law0, env_law1, env_law2}
	par_l0 := env_law0; par_l1 := env_law1

	hx, hxp, hy, hctx, env_true_hist: [16]u32
	rx16, rxp16, ry16: [16]u32

	so, sr, sp, sm, sc, su: [8]u32
	sev: [8]i32
	shunger, scarr, scsusp, sprev_out: [8]u32
	sair_act, sair_o, sair_r, sair_p, sair_m, sair_u, sair_age, sair_hits, sair_lhits: [8]u32
	sctx_o, sctx_m, sctx_p: [8][3]u32
	shist_out: [8][16]u32

	// TRUTH-BLIND PHYSIS GEL STATE (8 tissue nodes, 8 local seam permeabilities K[0..7])
	//   Knows NEITHER truth NOR error: driven strictly by unsigned internal slab
	//   activity (pairwise prediction disagreement + output toggles)!
	gel_u: [8]u32
	gel_k: [8]u32
	for i := u32(0); i < 8; i += 1 {
		so[i] = i & 7; sr[i] = 0; sp[i] = 0; sm[i] = 0; sc[i] = (i + 7) & 7
		su[i] = 0 if i < 4 else 1 // ASYM14 twin split
		sev[i] = 4
		shunger[i] = 0; scarr[i] = 0; scsusp[i] = 0; sprev_out[i] = 0
		sair_act[i] = 0; sair_o[i] = 0; sair_r[i] = 0; sair_p[i] = 0; sair_m[i] = 0; sair_u[i] = 0
		sair_age[i] = 0; sair_hits[i] = 0; sair_lhits[i] = 0
		for br := u32(0); br < 3; br += 1 { sctx_o[i][br] = so[i]; sctx_m[i][br] = 0; sctx_p[i][br] = 0 }
		for k := u32(0); k < 16; k += 1 { shist_out[i][k] = 0 }
		gel_u[i] = 0
		gel_k[i] = 24 // Starts stiff (below open threshold 40) so gel must be carved by repeated disturbances!
	}

	wv_signal := true
	wv_ticks_left: u32 = 0
	correct_all: u32 = 0; correct_post: u32 = 0
	gel_blocks: u32 = 0; docks_made: u32 = 0; morphs_made: u32 = 0; work_ops: u32 = 0
	perm_sum_acc: u32 = 0
	xp_raw: u32 = 0
	ep3_64: u32 = 0

	for t := u32(0); t < task.ticks; t += 1 {
		if t > 0 && (t & 63) == 0 {
			ep3_64 += 1; if ep3_64 == 3 { ep3_64 = 0 }
		}
		phase := t & 127
		epoch := t >> 7

		x_raw := (ph2_lcg(&rng) >> 16) & 15
		ctx3 := (ph2_lcg(&rng) >> 16) & 3
		if ctx3 == 3 { ctx3 = t & 1 }

		y_true: u32 = 0
		if task.habitat == 0 {
			y_true = ph2_eval_base4(env_law0 if t < 48 else env_law1, x_raw, xp_raw) if epoch == 0 else ph2_eval_base4(ctx_laws[ep3_64], x_raw, xp_raw)
		} else if task.habitat == 1 {
			y_true = ph2_eval_base4(env_law0 if (phase < 48 || phase >= 88) else env_law1, x_raw, xp_raw)
		} else if task.habitat == 2 {
			if epoch == 0 { y_true = ph2_eval_base4(env_law0 if t < 48 else env_law1, x_raw, xp_raw) }
			else { y_true = ph2_eval_base4(env_law0 if phase < 64 else env_law1, x_raw, xp_raw) }
		} else if task.habitat == 3 {
			cidx := ctx3
			if t >= 512 { cidx += 1; if cidx == 3 { cidx = 0 } }
			y_true = ph2_eval_base4(ctx_laws[cidx], x_raw, xp_raw)
		} else if task.habitat == 4 {
			if epoch == 0 { y_true = ph2_eval_base4(env_law0, x_raw, xp_raw) if t < 48 else ph2_exec_nemesis(ood_code, x_raw, xp_raw) }
			else { y_true = ph2_exec_nemesis((ood_code + epoch * 13) & 63, x_raw, xp_raw) }
		} else if task.habitat == 5 {
			y_true = (ph2_lcg(&rng) >> 16) & 7
		} else if task.habitat == 6 {
			y_true = ph2_eval_base4(env_law0 if phase < 56 else env_law1, x_raw, xp_raw)
		} else {
			sw := (t & 1) ~ ((t >> 9) & 1)
			y_true = ph2_eval_base4(par_l0 if sw == 0 else par_l1, x_raw, xp_raw)
		}

		slot_t := t & 15
		env_true_hist[slot_t] = y_true

		// 1. Live forward pass of all 8 slabs
		cur_out: [8]u32
		for i := u32(0); i < 8; i += 1 {
			oi := so[i]; pi := sp[i]; mi := sm[i]
			if su[i] == 2 { oi = sctx_o[i][ctx3]; pi = sctx_p[i][ctx3]; mi = sctx_m[i][ctx3] }
			else if su[i] == 3 { br := t & 1; oi = sctx_o[i][br]; pi = sctx_p[i][br]; mi = sctx_m[i][br] }
			cur_out[i] = ph2_eval_slab(oi, pi, mi, x_raw, xp_raw, sprev_out[sc[i]], scarr[i], &work_ops)
		}

		star_leader: u32 = 0
		if use_brk2 {
			best_ev := sev[0]
			for i := u32(1); i < 8; i += 1 { if sev[i] > best_ev { best_ev = sev[i]; star_leader = i } }
			work_ops += 8
		}

		votes: [8]u32
		live_pred: [8]u32
		for i := u32(0); i < 8; i += 1 {
			oi := so[i]; pi := sp[i]; mi := sm[i]
			if su[i] == 2 { oi = sctx_o[i][ctx3]; pi = sctx_p[i][ctx3]; mi = sctx_m[i][ctx3] }
			else if su[i] == 3 { br := t & 1; oi = sctx_o[i][br]; pi = sctx_p[i][br]; mi = sctx_m[i][br] }
			pred := cur_out[i]
			if pi == 2 { pred = ph2_eval_slab(oi, pi, mi, x_raw, xp_raw, cur_out[sc[i]], scarr[i], &work_ops) }
			live_pred[i] = pred
			shist_out[i][slot_t] = pred
			w := ph2_soft_q_wt(sev[i])
			if use_brk2 && i == star_leader && sev[i] >= 12 { w += w }
			votes[pred] += w
		}

		y_pred: u32 = 0; best_v: u32 = 0
		for v := u32(0); v < 8; v += 1 { if votes[v] > best_v { best_v = votes[v]; y_pred = v } }
		if y_pred == y_true {
			correct_all += 1
			if t >= 48 { correct_post += 1 }
		}

		// ====================================================================
		// TRUTH-BLIND PHYSIS GEL STEP (BEFORE y_obs IS EVEN REVEALED!)
		//   The gel sees ONLY unsigned internal tissue tension:
		//     - local disagreement with ring neighbor (live_pred[i] != live_pred[(i+1)&7])
		//     - local output toggle (live_pred[i] != sprev_out[i])
		//   ZERO y_true. ZERO y_obs. ZERO error bits.
		// ====================================================================
		if gel_mode > 0 {
			bulk_tension: u32 = 0
			for i := u32(0); i < 8; i += 1 {
				nb := (i + 1) & 7
				dist: u32 = 0
				if live_pred[i] != live_pred[nb] { dist += 24; bulk_tension += 1 }
				if live_pred[i] != sprev_out[i]  { dist += 8 }
				gel_u[i] += dist
				if gel_u[i] > 256 { gel_u[i] = 256 }
			}
			// Propagate along ring seams weighted by local permeability gel_k[i]
			du: [8]i32
			for i := u32(0); i < 8; i += 1 {
				nb := (i + 1) & 7
				diff := i32(gel_u[i]) - i32(gel_u[nb])
				ad := u32(-diff if diff < 0 else diff)
				fm := (gel_k[i] * ad) >> 8
				if diff > 0 { du[i] -= i32(fm); du[nb] += i32(fm) } else { du[i] += i32(fm); du[nb] -= i32(fm) }
				ke := gel_k[i]
				// Oobleck bulk shear-thickening: when ALL 8 seams violently disagree at once (bulk_tension >= 7),
				// viscosity spikes and hardens the gel against incoherent global agitation!
				if gel_mode == 2 && bulk_tension >= 7 {
					ke = ke - 6 if ke > 22 else 16
				} else if gel_u[i] >= 24 {
					// Shear-thinning channel carving (CFL-safe cap 112: 2*112/256 < 1.0!)
					ke += 8
					if ke > 112 { ke = 112 }
				} else if ke > 16 {
					rx := (ke - 16) >> 4
					if rx == 0 { rx = 1 }
					ke = ke - rx if ke > 16 + rx else 16
				}
				gel_k[i] = ke
				work_ops += 4
			}
			ksum: u32 = 0
			for i := u32(0); i < 8; i += 1 {
				v := i32(gel_u[i]) + du[i]; if v < 0 { v = 0 }
				uv := u32(v); dm := uv >> 2; if dm == 0 && uv > 0 { dm = 1 }
				gel_u[i] = uv - dm if uv > dm else 0
				ksum += gel_k[i]
			}
			perm_sum_acc += (ksum >> 3)
		} else {
			perm_sum_acc += 112 // No gel = fully open transmission (matched CFL scale)
		}

		for i := u32(0); i < 8; i += 1 { sprev_out[i] = live_pred[i] }

		// 2. Observed feedback
		y_obs := y_true
		if task.habitat == 2 && t >= 4 {
			y_obs = env_true_hist[(t - 4) & 15]
		} else if task.habitat == 6 {
			if phase >= 32 && phase < 80 && t >= 2 { y_obs = env_true_hist[(t - 2) & 15] }
			else if phase >= 80 && t >= 4 { y_obs = env_true_hist[(t - 4) & 15] }
		}
		if task.habitat == 1 && phase >= 32 && phase < 64 {
			if phase == 32 || ((ph2_lcg(&rng) >> 16) & 3) == 0 { y_obs = y_obs ~ 7 }
		}
		if task.noise_id == 1 && task.habitat != 5 {
			if ((ph2_lcg(&rng) >> 16) & 255) < 51 { y_obs = 0 }
		}

		hx[slot_t] = x_raw; hxp[slot_t] = xp_raw; hy[slot_t] = y_obs; hctx[slot_t] = ctx3
		rx16[slot_t] = x_raw; rxp16[slot_t] = xp_raw; ry16[slot_t] = y_obs

		if use_walsh && t >= 15 {
			if wv_ticks_left == 0 {
				wv_signal = ph2_raw_walsh_peak(&rx16, &rxp16, &ry16, t, &work_ops) >= 9
				wv_ticks_left = 3
			} else { wv_ticks_left -= 1 }
		}

		// 3. Per-slab honest scoring, AIR1 airlock, & Gel-transmission-gated reorganization
		for i := u32(0); i < 8; i += 1 {
			lag := ph2_lag_val(sr[i])
			eff_lag := lag if t >= lag else 0
			eval_slot := (t - eff_lag) & 15
			ex := hx[eval_slot]; exp := hxp[eval_slot]; ec := hctx[eval_slot]
			oi := so[i]; pi := sp[i]; mi := sm[i]
			if su[i] == 2 { oi = sctx_o[i][ec]; pi = sctx_p[i][ec]; mi = sctx_m[i][ec] }
			else if su[i] == 3 { br := (t - eff_lag) & 1; oi = sctx_o[i][br]; pi = sctx_p[i][br]; mi = sctx_m[i][br] }
			pv := shist_out[sc[i]][eval_slot]
			got := ph2_eval_slab(oi, pi, mi, ex, exp, pv, scarr[i], &work_ops)
			ok_i := (got == y_obs)

			// AIR1 1-tick out-of-sample airlock
			if sair_act[i] == 1 {
				alag := ph2_lag_val(sair_r[i])
				ael := alag if t >= alag else 0
				aes := (t - ael) & 15
				agot := ph2_eval_slab(sair_o[i], sair_p[i], sair_m[i], hx[aes], hxp[aes], shist_out[sc[i]][aes], scarr[i], &work_ops)
				if agot == y_obs { sair_hits[i] += 1 }
				if ok_i { sair_lhits[i] += 1 }
				sair_age[i] += 1
				if sair_age[i] >= 1 {
					if sair_hits[i] >= 1 || sair_hits[i] > sair_lhits[i] {
						so[i] = sair_o[i]; sr[i] = sair_r[i]; sp[i] = sair_p[i]; sm[i] = sair_m[i]; su[i] = sair_u[i]
						if sair_hits[i] >= 1 { sev[i] = 10 } // PRI_BO
						morphs_made += 1
					}
					sair_act[i] = 0
				}
			}

			shunger[i] = ((shunger[i] << 1) | (u32(0) if ok_i else u32(1))) & 0xFF

			// SOFT_Q evidence update (never gated!)
			if ok_i {
				scarr[i] = (scarr[i] + 1) & 1
				if scsusp[i] > 0 { scsusp[i] -= 1 }
				sev[i] += 3; if sev[i] > 24 { sev[i] = 24 }
				continue
			}

			sev[i] -= 3; if sev[i] < -8 { sev[i] = -8 }

			// ASYM14 twin viscosity (molten 0..3: 1 miss; crystal 4..7: bm >= 4)
			if i >= 4 {
				scsusp[i] += 1
				if scsusp[i] < 4 { continue }
				scsusp[i] = 0
			}

			// Optional WALSHVEIL gate
			if use_walsh && !wv_signal && t >= 16 { continue }

			// TRUTH-BLIND PHYSIS GEL SEAM TRANSMISSION GATE!
			//   seam.transmission = gel.local_permeability(seam)
			//   If local gel permeability < 40, the tissue is too stiff to transmit morph/dock!
			if gel_mode > 0 && gel_k[i] < 40 {
				gel_blocks += 1
				continue
			}

			// D_DUAL differentiation-first commuting docking (FANO21 for BRK0, STAR for BRK2)
			if t >= 12 {
				hung_cnt := ph2_pop8(shunger[i])
				if hung_cnt >= 3 {
					best_b := i; best_delta: u32 = 0
					for b := u32(0); b < 8; b += 1 {
						if b == i { continue }
						if !use_brk2 && !ph2_fano_neighbor(i, b) { continue }
						if sev[b] < 6 { continue }
						delta := ph2_pop8(shunger[i] & (~shunger[b]))
						if delta > best_delta && ph2_warper_dock_legal(i, b, sp[i], so[b], sm[i]) {
							best_delta = delta; best_b = b
						}
					}
					if use_brk2 && best_b == i && star_leader != i && sev[star_leader] >= 8 {
						best_b = star_leader; best_delta = 2
					}
					if best_b != i && best_delta >= 2 {
						inc_d: u32 = 0; dock_d: u32 = 0; relay_d: u32 = 0
						dl_b := ph2_lag_val(sr[best_b])
						for k := u32(0); k < 4; k += 1 {
							if t >= k + eff_lag {
								es := (t - k - eff_lag) & 15
								if ph2_eval_slab(so[i], sp[i], sm[i], hx[es], hxp[es], shist_out[sc[i]][es], scarr[i], &work_ops) == hy[(t - k) & 15] { inc_d += 1 }
							}
							if t >= k + dl_b {
								esb := (t - k - dl_b) & 15
								if ph2_eval_slab(so[i], 2, sm[i], hx[esb], hxp[esb], shist_out[best_b][esb], scarr[i], &work_ops) == hy[(t - k) & 15] { dock_d += 1 }
								if ph2_eval_slab(so[best_b], sp[best_b], sm[best_b], hx[esb], hxp[esb], shist_out[sc[best_b]][esb], scarr[i], &work_ops) == hy[(t - k) & 15] { relay_d += 1 }
							}
						}
						if dock_d > inc_d && dock_d >= 3 {
							sc[i] = best_b; sr[i] = sr[best_b]; sp[i] = 2; docks_made += 1; continue
						} else if relay_d > inc_d && relay_d >= 3 {
							sc[i] = best_b; sr[i] = sr[best_b]; so[i] = so[best_b]; sp[i] = sp[best_b]; sm[i] = sm[best_b]; docks_made += 1; continue
						}
					}
				}
			}

			// 4-tick Echo Arena (EW4, SC_SYM all 8 slabs symmetric)
			if t < 4 { continue }
			inc_sc: u32 = 0
			for k := u32(0); k < 4; k += 1 {
				if t < k + eff_lag { break }
				es := (t - k - eff_lag) & 15
				if ph2_eval_slab(so[i], sp[i], sm[i], hx[es], hxp[es], shist_out[sc[i]][es], scarr[i], &work_ops) == hy[(t - k) & 15] { inc_sc += 1 }
			}

			best_sc := inc_sc
			bo := so[i]; br_lag := sr[i]; bp := sp[i]; bm := sm[i]; bu := su[i]
			for tri := u32(0); tri < 24; tri += 1 {
				co := (tri + i) & 7; cr := tri >> 3
				cp := u32(2) if (tri & 1) == 1 else u32(0)
				dl := ph2_lag_val(cr)
				if t + 1 < dl + 4 { continue }
				sc4: u32 = 0
				for k := u32(0); k < 4; k += 1 {
					es := (t - k - dl) & 15
					if ph2_eval_slab(co, cp, 0, hx[es], hxp[es], shist_out[sc[i]][es], scarr[i], &work_ops) == hy[(t - k) & 15] { sc4 += 1 }
				}
				if sc4 > best_sc { best_sc = sc4; bo = co; br_lag = cr; bp = cp; bm = 0; bu = su[i] & 1; if best_sc == 4 { break } }
			}

			if best_sc < 4 && t >= 7 {
				pm_try := u32(2) if (i & 1) == 0 else u32(3)
				nb_b := u32(3) if pm_try == 2 else u32(2)
				tot_c: u32 = 0
				to_arr := [3]u32{0, 0, 0}; cand_o := [4]u32{7, 5, 1, 4}
				for b_idx := u32(0); b_idx < nb_b; b_idx += 1 {
					b_best: u32 = 0; b_o: u32 = 0
					for ci := u32(0); ci < 4; ci += 1 {
						co := cand_o[ci]; sc_b: u32 = 0
						for k := u32(0); k < 8; k += 1 {
							tk := t - k
							bk := hctx[tk & 15] if pm_try == 2 else (tk & 1)
							if bk == b_idx && ph2_eval_slab(co, 0, 0, hx[tk & 15], hxp[tk & 15], 0, 0, &work_ops) == hy[tk & 15] { sc_b += 1 }
						}
						if sc_b > b_best { b_best = sc_b; b_o = co }
					}
					tot_c += b_best; to_arr[b_idx] = b_o
				}
				diff_br := (to_arr[0] != to_arr[1]) || (pm_try == 2 && to_arr[1] != to_arr[2])
				if diff_br && tot_c >= 6 {
					su[i] = pm_try; sctx_o[i] = to_arr; sctx_p[i] = {0, 0, 0}; sctx_m[i] = {0, 0, 0}; sr[i] = 0
					if tot_c >= 7 { sev[i] = 10 }
					morphs_made += 1
					continue
				}
			}

			if best_sc < 3 {
				max_p := u32(6) if use_brk2 else u32(4)
				max_m := u32(6) if use_brk2 else u32(4)
				for o1 := u32(0); o1 < 4; o1 += 1 {
					for p1 := u32(0); p1 < max_p; p1 += 1 {
						for m1 := u32(0); m1 < max_m; m1 += 1 {
							if p1 == 2 && !ph2_warper_dock_legal(i, sc[i], p1, so[sc[i]], m1) { continue }
							sc4: u32 = 0
							for k := u32(0); k < 4; k += 1 {
								if t < k + eff_lag { break }
								es := (t - k - eff_lag) & 15
								if ph2_eval_slab(o1, p1, m1, hx[es], hxp[es], shist_out[sc[i]][es], scarr[i], &work_ops) == hy[(t - k) & 15] { sc4 += 1 }
							}
							if sc4 > best_sc { best_sc = sc4; bo = o1; br_lag = sr[i]; bp = p1; bm = m1; bu = 0; if best_sc == 4 { break } }
						}
						if best_sc == 4 { break }
					}
					if best_sc == 4 { break }
				}
			}

			if best_sc > inc_sc && best_sc >= 3 {
				if bp == 2 && !ph2_warper_dock_legal(i, sc[i], bp, so[sc[i]], bm) { bp = 0 }
				if best_sc < 4 {
					sair_act[i] = 1; sair_o[i] = bo; sair_r[i] = br_lag; sair_p[i] = bp; sair_m[i] = bm; sair_u[i] = bu
					sair_age[i] = 0; sair_hits[i] = 0; sair_lhits[i] = 0
				} else {
					so[i] = bo; sr[i] = br_lag; sp[i] = bp; sm[i] = bm; su[i] = bu
					sev[i] = 10
					morphs_made += 1
				}
			}
		}
		xp_raw = x_raw
	}

	dig: u32 = 0x811C_9DC5
	for i := u32(0); i < 8; i += 1 {
		dig = (dig ~ (so[i] | (sr[i] << 4) | (sp[i] << 8) | (sm[i] << 12) | (gel_k[i] << 16))) * 0x0100_0193
	}
	dig = (dig ~ (correct_all | (gel_blocks << 16))) * 0x0100_0193
	sh_t := u32(7) if task.ticks == 128 else u32(10)
	return Ph2_Result_32{
		correct_all  = correct_all,
		correct_post = correct_post,
		gel_blocks   = gel_blocks,
		docks_made   = docks_made,
		morphs_made  = morphs_made,
		mean_perm_q8 = perm_sum_acc >> sh_t,
		work_ops     = work_ops,
		state_digest = dig,
	}
}

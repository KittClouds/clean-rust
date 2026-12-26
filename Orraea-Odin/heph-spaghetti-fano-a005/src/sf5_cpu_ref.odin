package heph_spaghetti_fano_a005

// Pure-integer CPU reference twin of `shaders/spaghetti_fano_a005.comp`.
// Zero floats, zero `do`, zero `/` or `%`.

@(private)
sf5_lcg :: proc(s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

// Roles:
// 1=GW, 2=CS, 3=PW, 4=SP, 5=PR, 6=WV, 7=PAL, 8=GW_FAST, 9=GW_CRYS, 10=SYMP
sf5_role :: proc(rid, u: u32) -> u32 {
	if rid == 0 { r := [7]u32{6, 1, 2, 4, 7, 3, 5}; return r[u] }       // R0_A004_CHAMP
	if rid == 1 { r := [7]u32{6, 8, 9, 2, 4, 7, 3}; return r[u] }       // R1_DUAL_GW_TWIN
	if rid == 2 { r := [7]u32{6, 9, 2, 10, 7, 3, 8}; return r[u] }      // R2_SYMP_SWAP
	if rid == 3 { r := [7]u32{6, 9, 2, 10, 4, 7, 10}; return r[u] }     // R3_DOUBLE_SYMP
	if rid == 4 { r := [7]u32{6, 8, 9, 9, 2, 10, 7}; return r[u] }      // R4_TRIPLE_GW_FURN
	r := [7]u32{6, 9, 2, 10, 7, 7, 8}                                   // R5_DUAL_PAL_SYNTH
	return r[u]
}

sf5_is_mem :: proc(role: u32) -> bool { return role == 1 || role == 8 || role == 9 }
sf5_is_ctx :: proc(role: u32) -> bool { return role == 4 || role == 10 }

// Semantic G1_OUROBOROS_Y wiring: supports multi-instance organs cleanly!
sf5_in_mask :: proc(rid, u: u32) -> u32 {
	role := sf5_role(rid, u)
	pred := u32(6) if u == 0 else (u - 1)
	m := u32(1) << pred
	if u == 2 { m |= u32(1) | (u32(1) << 1) } // Twin-head fan-out into slot 2
	for s := u32(0); s < 7; s += 1 {
		sr := sf5_role(rid, s)
		if role == 7 && (sr == 2 || sr == 6) { m |= u32(1) << s }          // CS->PAL, WV->PAL
		if role == 2 && sr == 7 { m |= u32(1) << s }                        // PAL->CS
		if sf5_is_mem(role) && sf5_is_ctx(sr) { m |= u32(1) << s }          // CTX->MEM
		if sf5_is_ctx(role) && sf5_is_mem(sr) { m |= u32(1) << s }          // MEM->CTX
	}
	m &= ~(u32(1) << u)
	return m
}

@(private)
sf5_eval_base4 :: proc(lid, x_raw, xp_raw: u32) -> u32 {
	x := i32(x_raw) - 8
	if lid == 0 { return x_raw & 7 }
	if lid == 1 { return (7 - (x_raw & 7)) & 7 }
	if lid == 2 { return (x_raw ~ xp_raw) & 7 }
	if lid == 3 { return ((u32(x * x) >> 2) + (xp_raw & 3)) & 7 }
	return 0
}

@(private)
sf5_exec_nemesis :: proc(code, x_raw, xp_raw: u32) -> u32 {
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
sf5_eval_prog :: proc(pid, x_raw, xp_raw: u32, ops: ^u32) -> u32 {
	ops^ += 1
	if pid < 4 { return sf5_eval_base4(pid, x_raw, xp_raw) }
	if pid >= 64 { return sf5_exec_nemesis(pid - 64, x_raw, xp_raw) }
	if pid >= 16 && pid < 32 {
		c := pid - 16
		return sf5_eval_base4((c >> 2) & 3, x_raw, xp_raw) if x_raw >= 8 else sf5_eval_base4(c & 3, x_raw, xp_raw)
	}
	return 0
}

// Cheap O(16) 3-bit raw-stream Walsh correlation (only 168 ops, called lazily!)
@(private)
sf5_raw_walsh_fast :: proc(rx16, rxp16, ry16: ^[16]u32, t: u32, ops: ^u32) -> bool {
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
sf5_branch_at :: proc(pm, ctx3, x_raw, tick_k: u32) -> u32 {
	if pm == 1 { return ctx3 }
	if pm == 2 { return 1 if x_raw >= 8 else 0 }
	if pm == 3 { return tick_k & 1 }
	return 0
}

sf5_run_episode_cpu :: proc(task: Sf5_Task_32) -> Sf5_Result_32 {
	rng := task.seed ~ 0x5FA55005
	if rng == 0 { rng = 0x12345678 }
	ntbl := [8]u32{69, 86, 99, 113, 76, 91, 105, 118}
	novel_prog := ntbl[task.seed & 7]

	use_therm := (task.stack_id & 1) != 0  // S1 or S3: nested Liquitsugi-a002 mu_q16 thermostat
	use_echo  := (task.stack_id & 2) != 0  // S2 or S3: stacked Jester-Echo ABA lease + Symphonia accumulator
	use_lazy_wv := (task.stack_id == 3)    // S3 only: lazy O(16) raw Walshveil veto on PAL

	n_law     := [7]u32{0, 1, 2, 3, 0, 1, 2}
	n_shelter := [7]u32{0, 1, 2, 3, 0, 1, 2}
	n_lease0  := [7]u32{0, 1, 2, 3, 0, 1, 2}
	n_lease1  := [7]u32{1, 2, 3, 0, 1, 2, 3}
	n_wt      := [7]u32{4, 4, 4, 4, 4, 4, 4}
	n_lag     := [7]u32{0, 0, 0, 0, 0, 0, 0}
	n_prov    := [7]u32{0, 0, 0, 0, 0, 0, 0}
	n_pwins   := [7]u32{0, 0, 0, 0, 0, 0, 0}
	n_pmode   := [7]u32{0, 0, 0, 0, 0, 0, 0}
	n_calm    := [7]u32{0, 0, 0, 0, 0, 0, 0}
	n_fcalm   := [7]u32{0, 0, 0, 0, 0, 0, 0}
	n_mu      := [7]u32{0, 0, 0, 0, 0, 0, 0} // Liquitsugi-a002 online noise viscosity 0..16
	n_pmiss   := [7]u32{0, 0, 0, 0, 0, 0, 0} // previous tick miss flag (for isolated glitch detection)
	n_csusp   := [7]u32{0, 0, 0, 0, 0, 0, 0} // crystal suspicion counter for GW_CRYS / noisy regime
	n_ctx:   [7][3]u32
	n_bsusp: [7][3]u32
	n_bhits: [7][3]u32
	for u := u32(0); u < 7; u += 1 {
		n_ctx[u][0] = u & 3
		n_ctx[u][1] = (u + 1) & 3
		n_ctx[u][2] = (u + 2) & 3
	}

	// Cumulative Symphonia rhythm evidence (shared per-organ for SYMP/SP when stacked)
	// symp_hit[pm][br][cid]: running score 0..15 for pm in {1..3}, br in {0..2}, cid in {0..3}
	symp_sc: [3][3][4]u32

	hx, hxp, hy, hctx, env_true_hist: [8]u32
	rx16, rxp16, ry16: [16]u32

	correct_all: u32 = 0; correct_post: u32 = 0; switches: u32 = 0
	wv_vetoes: u32 = 0; work_ops: u32 = 0; msg_hops: u32 = 0; lease_hits: u32 = 0
	xp_raw: u32 = 8; ctx3: u32 = 0
	ticks := task.ticks if task.ticks > 0 else SF5_TICKS

	for t := u32(0); t < ticks; t += 1 {
		x_raw := (sf5_lcg(&rng) >> 16) & 15
		y_true: u32 = 0; dops: u32 = 0
		if task.habitat == 0 {
			y_true = sf5_eval_prog((t >> 4) & 3, x_raw, xp_raw, &dops)
		} else if task.habitat == 1 {
			y_true = sf5_eval_prog(1 if (t >= 64 && t < 96) else 0, x_raw, xp_raw, &dops)
		} else if task.habitat == 2 {
			y_true = sf5_eval_prog(0 if t < 40 else 2, x_raw, xp_raw, &dops)
		} else if task.habitat == 3 {
			y_true = sf5_eval_prog(ctx3, x_raw, xp_raw, &dops)
		} else if task.habitat == 4 {
			if t < 32 { y_true = sf5_eval_prog(0, x_raw, xp_raw, &dops) } else if t < 64 { y_true = sf5_eval_prog(2, x_raw, xp_raw, &dops) } else if t < 96 { y_true = sf5_eval_prog(18, x_raw, xp_raw, &dops) } else { y_true = sf5_eval_prog(novel_prog, x_raw, xp_raw, &dops) }
		} else if task.habitat == 5 {
			y_true = (sf5_lcg(&rng) >> 20) & 7
		} else if task.habitat == 6 {
			if t < 32 { y_true = sf5_eval_prog(0, x_raw, xp_raw, &dops) } else if t < 80 { y_true = sf5_eval_prog(1, x_raw, xp_raw, &dops) } else { y_true = sf5_eval_prog(2, x_raw, xp_raw, &dops) }
		} else {
			y_true = sf5_eval_prog(0 if (t & 1) == 0 else 2, x_raw, xp_raw, &dops)
		}

		slot_t := t & 7
		env_true_hist[slot_t] = y_true

		n_pred: [7]u32
		votes:  [8]u32
		for u := u32(0); u < 7; u += 1 {
			lid := n_law[u]; pm := n_pmode[u]
			if pm > 0 { lid = n_ctx[u][sf5_branch_at(pm, ctx3, x_raw, t)] }
			n_pred[u] = sf5_eval_prog(lid, x_raw, xp_raw, &work_ops)
		}
		for u := u32(0); u < 7; u += 1 {
			p := n_pred[u]; w := n_wt[u]
			if sf5_role(task.roster_id, u) == 5 {
				inm := sf5_in_mask(task.roster_id, u); ag: u32 = 0
				for v := u32(0); v < 7; v += 1 {
					if ((inm >> v) & 1) != 0 && n_pred[v] == p { ag += 1 }
				}
				w += ag << 1
			}
			votes[p] += w
		}
		y_hat: u32 = 0; best_v: u32 = 0
		for sym := u32(0); sym < 8; sym += 1 {
			if votes[sym] > best_v { best_v = votes[sym]; y_hat = sym }
		}
		if y_hat == y_true { correct_all += 1; if t >= 64 { correct_post += 1 } }

		y_obs := y_true
		if task.habitat == 2 && t >= 4 {
			y_obs = env_true_hist[(t - 4) & 7]
		} else if task.habitat == 6 {
			if t >= 32 && t < 80 { y_obs = env_true_hist[(t - 2) & 7] } else if t >= 80 { y_obs = env_true_hist[(t - 4) & 7] }
		}
		if task.habitat == 1 && t >= 32 && t < 64 {
			if t == 32 || ((sf5_lcg(&rng) >> 16) & 3) == 0 { y_obs = y_obs ~ 7 }
		}
		if task.noise_id == 1 && task.habitat != 5 {
			if ((sf5_lcg(&rng) >> 16) & 255) < 51 { y_obs = 0 }
		}
		hx[slot_t] = x_raw; hxp[slot_t] = xp_raw; hy[slot_t] = y_obs; hctx[slot_t] = ctx3
		s16 := t & 15
		rx16[s16] = x_raw; rxp16[s16] = xp_raw; ry16[s16] = y_obs

		// Update Symphonia cumulative rhythm evidence (lag-0 stream, 12 ops/tick)
		if use_echo || task.roster_id >= 2 {
			// Gentle decay every 8 ticks so old regimes don't stick forever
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
				if sf5_eval_prog(cid, x_raw, xp_raw, &work_ops) == y_obs {
					b1 := ctx3
					b2 := u32(1) if x_raw >= 8 else u32(0)
					b3 := t & 1
					if symp_sc[0][b1][cid] < 15 { symp_sc[0][b1][cid] += 2 }
					if symp_sc[1][b2][cid] < 15 { symp_sc[1][b2][cid] += 2 }
					if symp_sc[2][b3][cid] < 15 { symp_sc[2][b3][cid] += 2 }
				}
			}
		}

		// Per-tick lazy Walshveil cache (computed at most ONCE per tick only if PAL needs it!)
		wv_checked := false
		wv_is_noise := false

		for u := u32(0); u < 7; u += 1 {
			role := sf5_role(task.roster_id, u)
			inm := sf5_in_mask(task.roster_id, u)

			best_nb_w: u32 = 0; nb_law := n_law[u]; nb_lag := n_lag[u]; nb_pm := n_pmode[u]
			nb_has := false; nb_u := u
			for v := u32(0); v < 7; v += 1 {
				if ((inm >> v) & 1) != 0 {
					msg_hops += 1
					if n_wt[v] > best_nb_w {
						best_nb_w = n_wt[v]; nb_law = n_law[v]; nb_lag = n_lag[v]; nb_pm = n_pmode[v]; nb_u = v; nb_has = true
					}
				}
			}

			eff_lag := n_lag[u] if t >= n_lag[u] else 0
			ex := hx[(t - eff_lag) & 7]; exp := hxp[(t - eff_lag) & 7]; ec := hctx[(t - eff_lag) & 7]
			cur_br := sf5_branch_at(n_pmode[u], ec, ex, t - eff_lag)
			cur_lid := n_ctx[u][cur_br] if n_pmode[u] > 0 else n_law[u]

			ok_u := (sf5_eval_prog(cur_lid, ex, exp, &work_ops) == y_obs)
			if ok_u {
				// Isolated 1-tick self-healing glitch -> Liquitsugi-a002 viscosity climbs!
				if use_therm && n_pmiss[u] != 0 {
					n_mu[u] = 16 if n_mu[u] + 5 > 16 else (n_mu[u] + 5)
				}
				n_pmiss[u] = 0
				n_csusp[u] = 0
				if n_wt[u] < 15 { n_wt[u] += 2 }
				n_calm[u] += 1
				if use_therm && n_calm[u] >= 4 && n_mu[u] > 0 { n_mu[u] -= 1 }
				if n_pmode[u] > 0 {
					if n_bsusp[u][cur_br] > 0 { n_bsusp[u][cur_br] -= 1 }
					if n_bhits[u][cur_br] < 15 { n_bhits[u][cur_br] += 1 }
				}
				if n_calm[u] == 4 {
					n_shelter[u] = cur_lid
					if cur_lid != n_lease0[u] {
						n_lease1[u] = n_lease0[u]
						n_lease0[u] = cur_lid
					}
				}
				if n_pmode[u] > 0 {
					all_eq := (n_ctx[u][0] == n_ctx[u][1]) && (n_pmode[u] != 1 || n_ctx[u][1] == n_ctx[u][2])
					if all_eq {
						n_fcalm[u] += 1
						if n_fcalm[u] >= 4 {
							n_law[u] = n_ctx[u][0]; n_pmode[u] = 0; n_fcalm[u] = 0
							n_bsusp[u][0] = 0; n_bsusp[u][1] = 0; n_bsusp[u][2] = 0
							n_bhits[u][0] = 0; n_bhits[u][1] = 0; n_bhits[u][2] = 0
						}
					} else { n_fcalm[u] = 0 }
				}
			} else {
				n_pmiss[u] = 1
				// Crystal anchor (GW_CRYS) keeps a floor weight of 3 during ambushes
				min_w := u32(3) if (role == 9 && n_shelter[u] == cur_lid) else u32(1)
				if n_wt[u] > min_w { n_wt[u] -= 1 }
				n_calm[u] = 0; n_fcalm[u] = 0

				if nb_has && best_nb_w > n_wt[u] + 1 {
					n_lag[u] = nb_lag
					if nb_pm > 0 && n_pmode[u] == 0 {
						n_pmode[u] = nb_pm
						n_ctx[u][0] = n_ctx[nb_u][0]; n_ctx[u][1] = n_ctx[nb_u][1]; n_ctx[u][2] = n_ctx[nb_u][2]
						n_bsusp[u][0] = 0; n_bsusp[u][1] = 0; n_bsusp[u][2] = 0
						n_bhits[u][0] = 0; n_bhits[u][1] = 0; n_bhits[u][2] = 0
					}
				}

				// Crystal viscosity on non-partitioned GW_CRYS (holds through H1_PER 25% ambush!)
				if role == 9 && n_pmode[u] == 0 {
					n_csusp[u] += 1
					if n_csusp[u] < 2 { continue }
					n_csusp[u] = 0
				}

				// Cold-Start Branch Liquitsugi (with optional mu_q16 thermostat modulation)
				if n_pmode[u] > 0 {
					susp_thr := u32(2) if n_bhits[u][cur_br] >= 2 else u32(1)
					if use_therm && n_mu[u] < 4 { susp_thr = 1 }
					n_bsusp[u][cur_br] += 1
					if n_bsusp[u][cur_br] < susp_thr { continue }
					n_bsusp[u][cur_br] = 0
				}

				if role == 2 && t >= 4 {
					lags := [4]u32{0, 1, 2, 4}
					bl := n_lag[u]; bs: u32 = 0
					for li := u32(0); li < 4; li += 1 {
						lg := lags[li]
						for cid := u32(0); cid < 4; cid += 1 {
							sc: u32 = 0
							for k := u32(0); k < 4; k += 1 {
								if t >= k + lg && sf5_eval_prog(cid, hx[(t - k - lg) & 7], hxp[(t - k - lg) & 7], &work_ops) == hy[(t - k) & 7] { sc += 1 }
							}
							if sc > bs { bs = sc; bl = lg }
						}
					}
					if bs >= 3 { n_lag[u] = bl }
				}

				// Context / Rhythm Partition Discovery: SYMP (role==10) or stacked SP (role==4 && use_echo)
				if (role == 10 || (role == 4 && use_echo)) && t >= 4 && n_pmode[u] == 0 && n_lag[u] == 0 {
					// Fast cumulative Symphonia rhythm lock!
					best_pm: u32 = 0; best_diff: u32 = 0
					b_l0: u32 = 0; b_l1: u32 = 0; b_l2: u32 = 0
					for pm := u32(1); pm <= 3; pm += 1 {
						pm0 := pm - 1
						nb := u32(3) if pm == 1 else u32(2)
						tot: u32 = 0
						bl: [3]u32
						for br := u32(0); br < nb; br += 1 {
							bb: u32 = 0; bc: u32 = 0
							for cid := u32(0); cid < 4; cid += 1 {
								if symp_sc[pm0][br][cid] > bb { bb = symp_sc[pm0][br][cid]; bc = cid }
							}
							tot += bb; bl[br] = bc
						}
						// Require distinct laws across branches & strong cumulative evidence
						is_dist := (bl[0] != bl[1]) || (pm == 1 && bl[1] != bl[2])
						req := u32(14) if pm == 1 else u32(12)
						if is_dist && tot >= req && tot > best_diff {
							best_diff = tot; best_pm = pm
							b_l0 = bl[0]; b_l1 = bl[1]; b_l2 = bl[2]
						}
					}
					if best_pm > 0 {
						n_pmode[u] = best_pm
						n_ctx[u][0] = b_l0; n_ctx[u][1] = b_l1; n_ctx[u][2] = b_l2
						n_bsusp[u][0] = 0; n_bsusp[u][1] = 0; n_bsusp[u][2] = 0
						n_bhits[u][0] = 2; n_bhits[u][1] = 2; n_bhits[u][2] = 2
					}
				} else if role == 4 && t >= 6 && n_pmode[u] == 0 {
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
										if sf5_branch_at(pm, hctx[tkx], hx[tkx], t - k - eff_lag) == br {
											if sf5_eval_prog(cid, hx[tkx], hxp[tkx], &work_ops) == hy[tky] { sc += 1 }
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
						n_pmode[u] = best_pm
						n_bsusp[u][0] = 0; n_bsusp[u][1] = 0; n_bsusp[u][2] = 0
						n_bhits[u][0] = 0; n_bhits[u][1] = 0; n_bhits[u][2] = 0
					}
				}

				eff_lag = n_lag[u] if t >= n_lag[u] else 0
				ex = hx[(t - eff_lag) & 7]; exp = hxp[(t - eff_lag) & 7]; ec = hctx[(t - eff_lag) & 7]
				cur_br = sf5_branch_at(n_pmode[u], ec, ex, t - eff_lag)
				best_c := cur_lid; best_h: u32 = 0
				wlen := u32(6) if n_pmode[u] > 0 else u32(4)

				// Stacked Jester-Echo-v2 ABA Temporal Law Lease instant recall!
				if use_echo && n_pmode[u] == 0 {
					leases := [2]u32{n_lease0[u], n_lease1[u]}
					for li := u32(0); li < 2; li += 1 {
						lc := leases[li]
						if lc != cur_lid && sf5_eval_prog(lc, ex, exp, &work_ops) == y_obs {
							lh: u32 = 0
							for k := u32(0); k < 4; k += 1 {
								if t >= k + eff_lag && sf5_eval_prog(lc, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { lh += 1 }
							}
							if lh >= 2 && lh + 1 > best_h { best_h = lh + 1; best_c = lc; lease_hits += 1 }
						}
					}
				}

				if nb_has && sf5_eval_prog(nb_law, ex, exp, &work_ops) == y_obs {
					nh: u32 = 0
					for k := u32(0); k < wlen; k += 1 {
						if t >= k + eff_lag {
							tkx := (t - k - eff_lag) & 7; tky := (t - k) & 7
							if n_pmode[u] > 0 && sf5_branch_at(n_pmode[u], hctx[tkx], hx[tkx], t - k - eff_lag) != cur_br { continue }
							if sf5_eval_prog(nb_law, hx[tkx], hxp[tkx], &work_ops) == hy[tky] { nh += 1 }
						}
					}
					if nh > best_h { best_c = nb_law; best_h = nh }
				}
				if sf5_is_mem(role) && sf5_eval_prog(n_shelter[u], ex, exp, &work_ops) == y_obs {
					if 3 > best_h { best_c = n_shelter[u]; best_h = 3 }
				}
				for cid := u32(0); cid < 4; cid += 1 {
					if sf5_eval_prog(cid, ex, exp, &work_ops) == y_obs {
						h: u32 = 0
						for k := u32(0); k < wlen; k += 1 {
							if t >= k + eff_lag {
								tkx := (t - k - eff_lag) & 7; tky := (t - k) & 7
								if n_pmode[u] > 0 && sf5_branch_at(n_pmode[u], hctx[tkx], hx[tkx], t - k - eff_lag) != cur_br { continue }
								if sf5_eval_prog(cid, hx[tkx], hxp[tkx], &work_ops) == hy[tky] { h += 1 }
							}
						}
						if h > best_h { best_h = h; best_c = cid }
					}
				}

				if role == 3 && best_h < 4 {
					for c16 := u32(16); c16 < 32; c16 += 1 {
						if sf5_eval_prog(c16, ex, exp, &work_ops) == y_obs {
							h: u32 = 0
							for k := u32(0); k < 4; k += 1 {
								if t >= k + eff_lag && sf5_eval_prog(c16, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { h += 1 }
							}
							if h > best_h { best_h = h; best_c = c16 }
						}
					}
				}
				if role == 7 && best_h < 4 {
					skip_pal := false
					if use_lazy_wv && t >= 16 {
						if !wv_checked {
							wv_is_noise = !sf5_raw_walsh_fast(&rx16, &rxp16, &ry16, t, &work_ops)
							wv_checked = true
						}
						if wv_is_noise { skip_pal = true; wv_vetoes += 1 }
					}
					if !skip_pal {
						for code := u32(0); code < 64; code += 1 {
							pid := 64 + code
							if sf5_eval_prog(pid, ex, exp, &work_ops) == y_obs {
								h: u32 = 0
								for k := u32(0); k < 4; k += 1 {
									if t >= k + eff_lag && sf5_eval_prog(pid, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { h += 1 }
								}
								if h > best_h { best_h = h; best_c = pid }
							}
						}
					}
				}

				// Online Liquitsugi-a002 Thermostat + GW_FAST single-tick switching when clean!
				req_h := u32(2)
				if role == 8 { req_h = 1 } else if use_therm && n_mu[u] < 4 && n_pmode[u] == 0 { req_h = 1 }

				if best_c != cur_lid && best_h >= req_h {
					if role == 7 {
						// In R5_DUAL_PAL_SYNTH, slot 4 is fast PAL (1-tick), slot 5 is airlocked PAL (2-tick)
						p_req := u32(1) if (task.roster_id == 5 && u == 4) else u32(2)
						if n_prov[u] == best_c { n_pwins[u] += 1 } else { n_prov[u] = best_c; n_pwins[u] = 1 }
						if n_pwins[u] >= p_req { switches += 1; n_law[u] = best_c; n_pwins[u] = 0 }
					} else {
						switches += 1
						if n_pmode[u] > 0 {
							n_ctx[u][cur_br] = best_c
							n_bhits[u][cur_br] = 0
						} else {
							n_law[u] = best_c
						}
					}
				}
			}
		}
		xp_raw = x_raw
		ctx3 = 0 if ctx3 == 2 else (ctx3 + 1)
	}

	dig := (correct_all * 2654435761) ~ (correct_post * 2246822519) ~ (switches * 3266489917) ~
	       (work_ops * 668265263) ~ (msg_hops * 374761393) ~ (wv_vetoes * 1597334677) ~ (lease_hits * 2246822507)
	return Sf5_Result_32{correct_all, correct_post, switches, wv_vetoes, work_ops, msg_hops, lease_hits, dig}
}

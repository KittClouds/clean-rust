package heph_spaghetti_fano_a003

// ============================================================================
// HEPH-SPAGHETTI-FANO-A003 · Authoritative Pure-Integer CPU Reference
// Bit-exact twin of `shaders/spaghetti_fano_a003.comp`.
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

@(private)
sf3_lcg :: #force_inline proc "contextless" (s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

// Roles:
//   1: GW  (Glasswing Memory / Shelter Crystal)
//   2: CS  (Chronospindle Variable Lag {0,1,2,4})
//   3: PW  (Phantomwing GATE_SGN Hybrids)
//   4: SP  (Spectre Parity/Context Obstruction Splitter)
//   5: PR  (Prismatic Arbiter)
//   6: WV  (Walshveil 16-pt FWHT Spectral Gate)
//   7: PAL (Palindromia+CBWA Nemesis64 Synthesizer + 2-Win Airlock)
sf3_role :: #force_inline proc "contextless" (order_id: u32, u: u32) -> u32 {
	tbl := [6][7]u32{
		{1, 2, 3, 4, 5, 6, 7}, // O0_RAW_A001        : [GW, CS, PW, SP, PR, WV, PAL]
		{7, 2, 4, 3, 1, 5, 6}, // O1_PAL_HEAD        : [PAL, CS, SP, PW, GW, PR, WV]
		{6, 2, 4, 3, 7, 5, 1}, // O2_WV_HEAD_MEM_TAIL: [WV, CS, SP, PW, PAL, PR, GW]
		{1, 5, 7, 3, 4, 2, 6}, // O3_MEM_HEAD_WV_TAIL: [GW, PR, PAL, PW, SP, CS, WV] (exact reverse!)
		{2, 6, 4, 7, 3, 1, 5}, // O4_LAG_FIRST_SNAKE : [CS, WV, SP, PAL, PW, GW, PR]
		{6, 2, 7, 4, 3, 1, 5}, // O5_TWIN_CHORD_OPT  : [WV, CS, PAL, SP, PW, GW, PR]
	}
	return tbl[order_id][u]
}

// Incoming 7-bit neighbor mask:
//   G0_DUAL_CHORDAL_RING: 7-node ring + chords 0->3, 1->4, 2->5, 6->2 + bridge 1->6 (12 wires)
//   G1_FEEDBACK_CHAIN   : directional snake 0->1->2->3->4->5->6 + return 6->0 + shortcut 0->3 (8 wires)
sf3_in_mask :: #force_inline proc "contextless" (geom_id: u32, u: u32) -> u32 {
	if geom_id == 0 {
		prev := u32(6) if u == 0 else (u - 1)
		m := u32(1) << prev
		if u == 3 { m |= (u32(1) << 0) }
		if u == 4 { m |= (u32(1) << 1) }
		if u == 5 { m |= (u32(1) << 2) }
		if u == 2 { m |= (u32(1) << 6) }
		if u == 6 { m |= (u32(1) << 1) }
		return m
	}
	if u == 0 { return u32(1) << 6 }
	if u == 3 { return (u32(1) << 2) | (u32(1) << 0) }
	return u32(1) << (u - 1)
}

@(private)
sf3_eval_base4 :: #force_inline proc "contextless" (lid: u32, x_raw: u32, xp_raw: u32) -> u32 {
	x := i32(x_raw) - 8
	switch lid {
	case 0: return x_raw & 7
	case 1: return (7 - (x_raw & 7)) & 7
	case 2: return (x_raw ~ xp_raw) & 7
	case 3: return ((u32(x * x) >> 2) + (xp_raw & 3)) & 7
	}
	return 0
}

@(private)
sf3_exec_nemesis :: #force_inline proc "contextless" (code: u32, x_raw: u32, xp_raw: u32) -> u32 {
	op1 := (code >> 4) & 3; arg1 := (code >> 2) & 3; op2 := code & 3
	rhs1 := u32(0)
	switch arg1 {
	case 0: rhs1 = xp_raw & 7
	case 1: rhs1 = (xp_raw >> 1) & 7
	case 2: rhs1 = 3
	case 3: rhs1 = 5
	}
	r := x_raw & 7
	switch op1 {
	case 0: r = (r + rhs1) & 7
	case 1: r = (r ~ rhs1) & 7
	case 2: r = (r + 8 - rhs1) & 7
	case 3: r = ((r >> 1) + rhs1) & 7
	}
	switch op2 {
	case 0: r = (r + 1) & 7
	case 1: r = (r ~ 5) & 7
	case 2: r = (7 - r) & 7
	case 3: r = (r + (xp_raw & 3)) & 7
	}
	return r
}

@(private)
sf3_eval_prog :: #force_inline proc "contextless" (pid: u32, x_raw: u32, xp_raw: u32, ops: ^u32) -> u32 {
	ops^ += 1
	if pid < 4 { return sf3_eval_base4(pid, x_raw, xp_raw) }
	if pid >= 64 { return sf3_exec_nemesis(pid - 64, x_raw, xp_raw) }
	if pid >= 16 && pid < 32 {
		c := pid - 16
		return sf3_eval_base4((c >> 2) & 3, x_raw, xp_raw) if x_raw >= 8 else sf3_eval_base4(c & 3, x_raw, xp_raw)
	}
	return 0
}

// 16-pt integer Walshveil FWHT (64 butterfly ops, 100% billed)
@(private)
sf3_walsh_structured :: proc "contextless" (err_bits: u32, ops: ^u32) -> bool {
	w: [16]i32
	for i := u32(0); i < 16; i += 1 { w[i] = 1 if ((err_bits >> i) & 1) != 0 else -1 }
	for stage := u32(0); stage < 4; stage += 1 {
		step := u32(1) << stage
		stride := step << 1
		for base := u32(0); base < 16; base += stride {
			for j := u32(0); j < step; j += 1 {
				a := w[base + j]; b := w[base + j + step]
				w[base + j] = a + b; w[base + j + step] = a - b
			}
		}
	}
	ops^ += 64
	max_ac := i32(0)
	for k := u32(1); k < 16; k += 1 {
		v := w[k]; if v < 0 { v = -v }
		if v > max_ac { max_ac = v }
	}
	return (max_ac >= 8) || (w[0] >= 8)
}

@(private)
sf3_branch_at :: #force_inline proc "contextless" (pm: u32, ctx3: u32, x_raw: u32, tick_k: u32) -> u32 {
	if pm == 1 { return ctx3 }
	if pm == 2 { return 1 if x_raw >= 8 else 0 }
	if pm == 3 { return tick_k & 1 }
	return 0
}

sf3_run_episode_cpu :: proc "contextless" (task: Sf3_Task_32) -> Sf3_Result_32 {
	rng := task.seed ~ 0x5FA3_3003
	if rng == 0 { rng = 0x1234_5678 }
	ntbl := [8]u32{69, 86, 99, 113, 76, 91, 105, 118}
	novel_prog := ntbl[task.seed & 7]

	use_branch_liq := (task.fix_id & 1) != 0 // Fix A: per-branch Liquitsugi susp>=2 + branch-filtered scoring
	use_wv_bcast   := (task.fix_id & 2) != 0 // Fix B+C: downstream Walshveil FWHT veto + proposal-verified adoption

	n_law:     [7]u32 = {0, 1, 2, 3, 0, 1, 2}
	n_shelter: [7]u32 = {0, 1, 2, 3, 0, 1, 2}
	n_wt:      [7]u32 = {4, 4, 4, 4, 4, 4, 4}
	n_lag:     [7]u32 = {0, 0, 0, 0, 0, 0, 0}
	n_prov:    [7]u32 = {0, 0, 0, 0, 0, 0, 0}
	n_pwins:   [7]u32 = {0, 0, 0, 0, 0, 0, 0}
	n_pmode:   [7]u32 = {0, 0, 0, 0, 0, 0, 0}
	n_calm:    [7]u32 = {0, 0, 0, 0, 0, 0, 0}
	n_fcalm:   [7]u32 = {0, 0, 0, 0, 0, 0, 0}
	n_veto:    [7]u32 = {0, 0, 0, 0, 0, 0, 0} // 1 = Walshveil noise veto active on this node!
	n_err16:   [7]u32 = {0, 0, 0, 0, 0, 0, 0}
	n_burst:   [7]u32 = {0, 0, 0, 0, 0, 0, 0}
	n_ctx:     [7][3]u32
	n_bsusp:   [7][3]u32 // per-branch Liquitsugi suspicion counter!
	for u := 0; u < 7; u += 1 {
		n_ctx[u] = {u32(u & 3), u32((u + 1) & 3), u32((u + 2) & 3)}
	}

	hx:  [8]u32; hxp: [8]u32; hy: [8]u32; hctx: [8]u32
	env_true_hist: [8]u32

	correct_all := u32(0); correct_post := u32(0); switches := u32(0)
	wv_vetoes := u32(0); work_ops := u32(0); msg_hops := u32(0); branch_saves := u32(0)

	xp_raw := u32(8); ctx3 := u32(0)
	ticks := task.ticks if task.ticks > 0 else SF3_TICKS

	for t := u32(0); t < ticks; t += 1 {
		x_raw := (sf3_lcg(&rng) >> 16) & 15

		y_true := u32(0); dops := u32(0)
		switch task.habitat {
		case 0: y_true = sf3_eval_prog((t >> 4) & 3, x_raw, xp_raw, &dops)
		case 1: y_true = sf3_eval_prog(1 if (t >= 64 && t < 96) else 0, x_raw, xp_raw, &dops)
		case 2: y_true = sf3_eval_prog(0 if t < 40 else 2, x_raw, xp_raw, &dops)
		case 3: y_true = sf3_eval_prog(ctx3, x_raw, xp_raw, &dops)
		case 4:
			if t < 32 { y_true = sf3_eval_prog(0, x_raw, xp_raw, &dops) }
			else if t < 64 { y_true = sf3_eval_prog(2, x_raw, xp_raw, &dops) }
			else if t < 96 { y_true = sf3_eval_prog(18, x_raw, xp_raw, &dops) }
			else { y_true = sf3_eval_prog(novel_prog, x_raw, xp_raw, &dops) }
		case 5: y_true = (sf3_lcg(&rng) >> 20) & 7
		case 6:
			if t < 32 { y_true = sf3_eval_prog(0, x_raw, xp_raw, &dops) }
			else if t < 80 { y_true = sf3_eval_prog(1, x_raw, xp_raw, &dops) }
			else { y_true = sf3_eval_prog(2, x_raw, xp_raw, &dops) }
		case 7: y_true = sf3_eval_prog(0 if (t & 1) == 0 else 2, x_raw, xp_raw, &dops)
		}

		slot_t := t & 7
		env_true_hist[slot_t] = y_true

		// --- 2. Two-Pass Clean Weighted Quorum Prediction ---
		n_pred: [7]u32; votes: [8]u32
		for u := u32(0); u < 7; u += 1 {
			lid := n_law[u]
			pm := n_pmode[u]
			if pm > 0 { lid = n_ctx[u][sf3_branch_at(pm, ctx3, x_raw, t)] }
			n_pred[u] = sf3_eval_prog(lid, x_raw, xp_raw, &work_ops)
		}
		for u := u32(0); u < 7; u += 1 {
			p := n_pred[u]; w := n_wt[u]
			if sf3_role(task.order_id, u) == 5 {
				inm := sf3_in_mask(task.geom_id, u)
				ag := u32(0)
				for v := u32(0); v < 7; v += 1 {
					if ((inm >> v) & 1) != 0 && n_pred[v] == p { ag += 1 }
				}
				w += ag << 1
			}
			votes[p] += w
		}
		y_hat := u32(0); best_v := u32(0)
		for sym := u32(0); sym < 8; sym += 1 {
			if votes[sym] > best_v { best_v = votes[sym]; y_hat = sym }
		}
		if y_hat == y_true {
			correct_all += 1
			if t >= 64 { correct_post += 1 }
		}

		// --- 3. Observable Feedback (ZERO shock bit!) ---
		y_obs := y_true
		if task.habitat == 2 && t >= 4 { y_obs = env_true_hist[(t - 4) & 7] }
		else if task.habitat == 6 {
			if t >= 32 && t < 80 { y_obs = env_true_hist[(t - 2) & 7] }
			else if t >= 80 { y_obs = env_true_hist[(t - 4) & 7] }
		}
		if task.habitat == 1 && t >= 32 && t < 64 {
			if t == 32 || ((sf3_lcg(&rng) >> 16) & 3) == 0 { y_obs = y_obs ~ 7 }
		}
		if task.noise_id == 1 && task.habitat != 5 {
			if ((sf3_lcg(&rng) >> 16) & 255) < 51 { y_obs = 0 }
		}
		hx[slot_t] = x_raw; hxp[slot_t] = xp_raw; hy[slot_t] = y_obs; hctx[slot_t] = ctx3

		// --- 4. GAUSS-SEIDEL SNAKE EXECUTION (Head 0 -> Spine -> Tail 6!) ---
		// Upstream neighbors (v < u) deliver FRESH same-tick state; feedback (v > u) carries 1-tick recurrent state!
		for u := u32(0); u < 7; u += 1 {
			role := sf3_role(task.order_id, u)
			inm := sf3_in_mask(task.geom_id, u)

			// Gather incoming snake messages (fresh from upstream v < u, 1-tick from feedback v > u)
			best_nb_w := u32(0); nb_law := n_law[u]; nb_lag := n_lag[u]; nb_pm := n_pmode[u]
			nb_has := false; nb_u := u
			in_veto := u32(0)
			for v := u32(0); v < 7; v += 1 {
				if ((inm >> v) & 1) != 0 {
					msg_hops += 1
					if n_veto[v] != 0 { in_veto = 1 }
					if n_wt[v] > best_nb_w {
						best_nb_w = n_wt[v]; nb_law = n_law[v]; nb_lag = n_lag[v]; nb_pm = n_pmode[v]; nb_u = v; nb_has = true
					}
				}
			}
			// Propagate Walshveil noise veto downstream along the snake (Fix B)!
			if use_wv_bcast && role != 6 {
				n_veto[u] = in_veto
			}

			eff_lag := n_lag[u] if t >= n_lag[u] else u32(0)
			ex := hx[(t - eff_lag) & 7]; exp := hxp[(t - eff_lag) & 7]
			ec := hctx[(t - eff_lag) & 7]
			cur_br := sf3_branch_at(n_pmode[u], ec, ex, t - eff_lag)
			cur_lid := n_ctx[u][cur_br] if n_pmode[u] > 0 else n_law[u]

			ok_u := sf3_eval_prog(cur_lid, ex, exp, &work_ops) == y_obs
			n_err16[u] = ((n_err16[u] << 1) | u32(0 if ok_u else 1)) & 0xFFFF

			// Role 6 (Walshveil Spectral Gate): runs lazy 16-pt FWHT on burst == 3 (Fix B) and sets n_veto[u]!
			if role == 6 {
				if ok_u {
					n_burst[u] = 0
					n_veto[u] = 0
				} else {
					n_burst[u] += 1
					if use_wv_bcast && t >= 15 && n_burst[u] == 3 {
						n_veto[u] = 0 if sf3_walsh_structured(n_err16[u], &work_ops) else 1
					}
				}
			}

			if ok_u {
				if n_wt[u] < 15 { n_wt[u] += 2 }
				n_calm[u] += 1
				if n_pmode[u] > 0 && n_bsusp[u][cur_br] > 0 { n_bsusp[u][cur_br] -= 1 }
				if n_calm[u] == 4 { n_shelter[u] = cur_lid }
				// Reversible partition fusion
				if n_pmode[u] > 0 {
					all_eq := (n_ctx[u][0] == n_ctx[u][1]) && (n_pmode[u] != 1 || n_ctx[u][1] == n_ctx[u][2])
					if all_eq {
						n_fcalm[u] += 1
						if n_fcalm[u] >= 4 {
							n_law[u] = n_ctx[u][0]; n_pmode[u] = 0; n_fcalm[u] = 0
							n_bsusp[u] = {0, 0, 0}
						}
					} else { n_fcalm[u] = 0 }
				}
			} else {
				if n_wt[u] > 1 { n_wt[u] -= 1 }
				n_calm[u] = 0; n_fcalm[u] = 0

				// Fix C: Proposal-verified lag/partition adoption (never blocked by stale sender weight!)
				if nb_has {
					if use_wv_bcast {
						// Adopt neighbor lag if it actually explains y_obs better than current lag!
						if nb_lag != n_lag[u] && t >= nb_lag {
							if sf3_eval_prog(nb_law, hx[(t - nb_lag) & 7], hxp[(t - nb_lag) & 7], &work_ops) == y_obs {
								n_lag[u] = nb_lag
							}
						}
						if nb_pm > 0 && n_pmode[u] == 0 {
							n_pmode[u] = nb_pm
							n_ctx[u] = n_ctx[nb_u]
							n_bsusp[u] = {0, 0, 0}
						}
					} else if best_nb_w > n_wt[u] + 1 {
						n_lag[u] = nb_lag
						if nb_pm > 0 && n_pmode[u] == 0 {
							n_pmode[u] = nb_pm
							n_ctx[u] = n_ctx[nb_u]
						}
					}
				}

				// Fix A: Per-branch Liquitsugi suspicion guard (1 glitch cannot melt a crystallized branch!)
				if use_branch_liq && n_pmode[u] > 0 {
					n_bsusp[u][cur_br] += 1
					if n_bsusp[u][cur_br] < 2 {
						branch_saves += 1
						continue
					}
					n_bsusp[u][cur_br] = 0
				}

				// Role 2 (Chronospindle): variable lag {0,1,2,4} (gated by Walshveil veto if Fix B!)
				if role == 2 && t >= 4 && (!use_wv_bcast || n_veto[u] == 0) {
					lags := [4]u32{0, 1, 2, 4}
					bl := n_lag[u]; bs := u32(0)
					for lg in lags {
						for cid := u32(0); cid < 4; cid += 1 {
							sc := u32(0)
							for k := u32(0); k < 4; k += 1 {
								if t >= k + lg {
									if sf3_eval_prog(cid, hx[(t - k - lg) & 7], hxp[(t - k - lg) & 7], &work_ops) == hy[(t - k) & 7] { sc += 1 }
								}
							}
							if sc > bs { bs = sc; bl = lg }
						}
					}
					if bs >= 3 { n_lag[u] = bl }
				}

				// Role 4 (Spectre): phase/parity obstruction splitter across {ctx3, x>=8, t&1}
				if role == 4 && t >= 6 && n_pmode[u] == 0 && (!use_wv_bcast || n_veto[u] == 0) {
					best_pm := u32(1); best_sc := u32(0)
					for pm := u32(1); pm <= 3; pm += 1 {
						nb := u32(3) if pm == 1 else u32(2)
						psc := u32(0)
						for br := u32(0); br < nb; br += 1 {
							bb := u32(0)
							for cid := u32(0); cid < 4; cid += 1 {
								sc := u32(0)
								for k := u32(0); k < 6; k += 1 {
									if t >= k + eff_lag {
										tkx := (t - k - eff_lag) & 7; tky := (t - k) & 7
										if sf3_branch_at(pm, hctx[tkx], hx[tkx], t - k - eff_lag) == br {
											if sf3_eval_prog(cid, hx[tkx], hxp[tkx], &work_ops) == hy[tky] { sc += 1 }
										}
									}
								}
								if sc > bb { bb = sc }
							}
							psc += bb
						}
						if psc > best_sc { best_sc = psc; best_pm = pm }
					}
					if best_sc >= 5 { n_pmode[u] = best_pm; n_bsusp[u] = {0, 0, 0} }
				}

				// Candidate scoring (with Fix A: branch-filtered window when n_pmode[u] > 0!)
				eff_lag = n_lag[u] if t >= n_lag[u] else u32(0)
				ex = hx[(t - eff_lag) & 7]; exp = hxp[(t - eff_lag) & 7]; ec = hctx[(t - eff_lag) & 7]
				cur_br = sf3_branch_at(n_pmode[u], ec, ex, t - eff_lag)
				best_c := cur_lid; best_h := u32(0)

				// Helper window depth: 6 ticks when branch-filtering, 4 ticks otherwise
				wlen := u32(6) if (use_branch_liq && n_pmode[u] > 0) else u32(4)

				if nb_has && sf3_eval_prog(nb_law, ex, exp, &work_ops) == y_obs {
					nh := u32(0)
					for k := u32(0); k < wlen; k += 1 {
						if t >= k + eff_lag {
							tkx := (t - k - eff_lag) & 7; tky := (t - k) & 7
							if use_branch_liq && n_pmode[u] > 0 && sf3_branch_at(n_pmode[u], hctx[tkx], hx[tkx], t - k - eff_lag) != cur_br { continue }
							if sf3_eval_prog(nb_law, hx[tkx], hxp[tkx], &work_ops) == hy[tky] { nh += 1 }
						}
					}
					best_c = nb_law; best_h = nh
				}
				if role == 1 && sf3_eval_prog(n_shelter[u], ex, exp, &work_ops) == y_obs {
					if 3 > best_h { best_c = n_shelter[u]; best_h = 3 }
				}
				for cid := u32(0); cid < 4; cid += 1 {
					if sf3_eval_prog(cid, ex, exp, &work_ops) == y_obs {
						h := u32(0)
						for k := u32(0); k < wlen; k += 1 {
							if t >= k + eff_lag {
								tkx := (t - k - eff_lag) & 7; tky := (t - k) & 7
								if use_branch_liq && n_pmode[u] > 0 && sf3_branch_at(n_pmode[u], hctx[tkx], hx[tkx], t - k - eff_lag) != cur_br { continue }
								if sf3_eval_prog(cid, hx[tkx], hxp[tkx], &work_ops) == hy[tky] { h += 1 }
							}
						}
						if h > best_h { best_h = h; best_c = cid }
					}
				}

				// Slow-lane synthesis (Phantomwing & Palindromia) GATED BY WALSHVEIL VETO (Fix B)!
				if use_wv_bcast && n_veto[u] != 0 {
					wv_vetoes += 1
				} else {
					if role == 3 && best_h < 4 {
						for c16 := u32(16); c16 < 32; c16 += 1 {
							if sf3_eval_prog(c16, ex, exp, &work_ops) == y_obs {
								h := u32(0)
								for k := u32(0); k < 4; k += 1 {
									if t >= k + eff_lag && sf3_eval_prog(c16, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { h += 1 }
								}
								if h > best_h { best_h = h; best_c = c16 }
							}
						}
					}
					if role == 7 && best_h < 4 {
						for code := u32(0); code < 64; code += 1 {
							pid := 64 + code
							if sf3_eval_prog(pid, ex, exp, &work_ops) == y_obs {
								h := u32(0)
								for k := u32(0); k < 4; k += 1 {
									if t >= k + eff_lag && sf3_eval_prog(pid, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { h += 1 }
								}
								if h > best_h { best_h = h; best_c = pid }
							}
						}
					}
				}

				min_h := u32(2)
				if best_c != cur_lid && best_h >= min_h {
					if role == 7 {
						if n_prov[u] == best_c { n_pwins[u] += 1 } else { n_prov[u] = best_c; n_pwins[u] = 1 }
						if n_pwins[u] >= 2 { switches += 1; n_law[u] = best_c; n_pwins[u] = 0 }
					} else {
						switches += 1
						if n_pmode[u] > 0 { n_ctx[u][cur_br] = best_c } else { n_law[u] = best_c }
					}
				}
			}
		}

		xp_raw = x_raw
		ctx3 = 0 if ctx3 == 2 else ctx3 + 1
	}

	dig := (correct_all * 2654435761) ~ (correct_post * 2246822519) ~ (switches * 3266489917) ~
		(work_ops * 668265263) ~ (msg_hops * 374761393) ~ (wv_vetoes * 1597334677) ~ (branch_saves * 2246822507)

	return Sf3_Result_32{correct_all, correct_post, switches, wv_vetoes, work_ops, msg_hops, branch_saves, dig}
}

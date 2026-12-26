package heph_mahoraga_a003

// ============================================================================
// HEPH-MAHORAGA-A003 · Authoritative Pure-Integer CPU Reference
// Bit-exact twin of `shaders/mahoraga_a003.comp`.
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

@(private)
mh3_lcg :: #force_inline proc "contextless" (s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

@(private)
mh3_novel_target_code :: #force_inline proc "contextless" (idx: u32) -> u32 {
	switch idx & 7 {
	case 0: return 69
	case 1: return 86
	case 2: return 99
	case 3: return 113
	case 4: return 76
	case 5: return 91
	case 6: return 105
	case 7: return 118
	}
	return 69
}

@(private)
mh3_eval_base4 :: #force_inline proc "contextless" (lid: u32, x_raw: u32, xp_raw: u32) -> u32 {
	x := i32(x_raw) - 8
	switch lid {
	case 0: return x_raw & 7
	case 1: return (7 - (x_raw & 7)) & 7
	case 2: return (x_raw ~ xp_raw) & 7
	case 3:
		sq := u32(x * x)
		return ((sq >> 2) + (xp_raw & 3)) & 7
	}
	return 0
}

@(private)
mh3_exec_nemesis :: #force_inline proc "contextless" (code: u32, x_raw: u32, xp_raw: u32) -> u32 {
	op1  := (code >> 4) & 3
	arg1 := (code >> 2) & 3
	op2  := code & 3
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

mh3_eval_raw :: #force_inline proc "contextless" (pid: u32, x_raw: u32, xp_raw: u32) -> u32 {
	if pid < 4 { return mh3_eval_base4(pid, x_raw, xp_raw) }
	if pid >= 64 { return mh3_exec_nemesis(pid - 64, x_raw, xp_raw) }
	if pid >= 16 && pid < 32 {
		c := pid - 16
		p1 := (c >> 2) & 3
		p2 := c & 3
		return mh3_eval_base4(p1, x_raw, xp_raw) if x_raw >= 8 else mh3_eval_base4(p2, x_raw, xp_raw)
	}
	return 0
}

mh3_eval :: #force_inline proc "contextless" (pid: u32, x_raw: u32, xp_raw: u32, work_ops: ^u32) -> u32 {
	work_ops^ += 1
	return mh3_eval_raw(pid, x_raw, xp_raw)
}

@(private)
mh3_score_win :: proc "contextless" (
	pid: u32, lag: u32,
	hx: ^[8]u32, hxp: ^[8]u32, hy: ^[8]u32,
	t: u32, work_ops: ^u32,
) -> u32 {
	hits := u32(0)
	for k := u32(0); k < 4; k += 1 {
		if t >= k + lag {
			if mh3_eval(pid, hx[(t - k - lag) & 7], hxp[(t - k - lag) & 7], work_ops) == hy[(t - k) & 7] {
				hits += 1
			}
		}
	}
	return hits
}

@(private)
mh3_walsh_structured :: proc "contextless" (err_bits: u32, work_ops: ^u32) -> bool {
	w: [16]i32
	for i := u32(0); i < 16; i += 1 {
		w[i] = 1 if ((err_bits >> i) & 1) != 0 else -1
	}
	for stage := u32(0); stage < 4; stage += 1 {
		step := u32(1) << stage
		stride := step << 1
		for base := u32(0); base < 16; base += stride {
			for j := u32(0); j < step; j += 1 {
				a := w[base + j]
				b := w[base + j + step]
				w[base + j] = a + b
				w[base + j + step] = a - b
			}
		}
	}
	work_ops^ += 64
	max_ac := i32(0)
	for k := u32(1); k < 16; k += 1 {
		v := w[k]
		if v < 0 { v = -v }
		if v > max_ac { max_ac = v }
	}
	return (max_ac >= 8) || (w[0] >= 8)
}

@(private)
mh3_part_idx :: #force_inline proc "contextless" (part_mode: u32, ctx3: u32, x_raw: u32, t: u32) -> u32 {
	switch part_mode {
	case 0: return ctx3               // P0: external ctx3 in {0,1,2}
	case 1: return 1 if x_raw >= 8 else 0 // P1: input sign x >= 8 in {0,1}
	case 2: return t & 1              // P2: hidden parity t & 1 in {0,1}
	}
	return ctx3
}

@(private)
mh3_bank_add :: #force_inline proc "contextless" (bank: ^[4]u32, blen: ^u32, law: u32) {
	for i := u32(0); i < blen^; i += 1 {
		if bank[i] == law { return }
	}
	if blen^ < 4 {
		bank[blen^] = law
		blen^ += 1
	} else {
		bank[0] = bank[1]; bank[1] = bank[2]; bank[2] = bank[3]; bank[3] = law
	}
}

mh3_run_episode_cpu :: proc "contextless" (task: Mh3_Task_32) -> Mh3_Result_32 {
	rng := task.seed ~ 0xA5A5_3003
	if rng == 0 { rng = 0x1234_5678 }
	novel_prog := mh3_novel_target_code(task.seed)

	use_l1 := (task.law_mask & 1) != 0 // Two-Speed Lazy Walshveil
	use_l2 := (task.law_mask & 2) != 0 // Prequential Proposer Airlock
	use_l3 := (task.law_mask & 4) != 0 // Event-Triggered Variable-Lag Shadow Forking
	use_l4 := (task.law_mask & 8) != 0 // Obstruction-Driven Quotient Refinement
	use_nem := task.core_id == 1

	active_law := u32(0)
	// Quotient / contextual branches (up to 3 branches for P0: ctx3, or 2 branches for P1/P2)
	part_mode := u32(0)
	ctx_law: [3]u32 = {0, 0, 0}
	ctx_err: [3]u32 = {0, 0, 0}
	part_err_p1: [2]u32 = {0, 0}
	part_err_p2: [2]u32 = {0, 0}
	split_active := false
	agree_calm := u32(0)

	// Sheltered bank (up to 4 laws)
	bank: [4]u32 = {0, 0, 0, 0}
	blen := u32(1)

	// 8-tick observable history ring
	hx:  [8]u32
	hxp: [8]u32
	hy:  [8]u32

	// Temporal lag state
	active_lag := u32(0)
	lag0_hits := u32(0)
	lag4_hits := u32(0)

	// L1 / Shield state
	calm_streak := u32(0)
	err_burst := u32(0)
	pending_err := u32(0)
	lease_law := u32(0)
	lease_active := false
	mu_q8 := u32(12)
	visc_streak := u32(0)
	err_bits_16 := u32(0)
	walsh_struct := true

	// L2 Prequential Proposer Airlock (1-slot provisional shadow register!)
	prov_active := false
	prov_law := u32(0)
	prov_wins := u32(0)
	prov_losses := u32(0)

	// Telemetry
	correct_all := u32(0)
	correct_post := u32(0)
	switches := u32(0)
	airlock_rejects := u32(0)
	work_ops := u32(0)
	ctx_splits := u32(0)
	ctx_fusions := u32(0)
	fork_events := u32(0)

	// Environment hidden state
	xp_raw := u32(8)
	ctx3 := u32(0)
	env_true_hist: [8]u32

	ticks := task.ticks
	if ticks == 0 { ticks = MH3_TICKS }

	for t := u32(0); t < ticks; t += 1 {
		x_raw := (mh3_lcg(&rng) >> 16) & 15

		// --- 1. Hidden Environment ---
		y_true := u32(0)
		switch task.habitat {
		case 0: // H0_FAST_SWITCH_SEQ
			y_true = mh3_eval_raw((t >> 4) & 3, x_raw, xp_raw)
		case 1: // H1_AMBUSH_STORM
			y_true = mh3_eval_raw(1 if (t >= 64 && t < 96) else 0, x_raw, xp_raw)
		case 2: // H2_COUNTERFACTUAL_RETRO (lag=4)
			y_true = mh3_eval_raw(0 if t < 40 else 2, x_raw, xp_raw)
		case 3: // H3_CONTEXTUAL_PARADOX (ctx3)
			y_true = mh3_eval_raw(ctx3, x_raw, xp_raw)
		case 4: // H4_COMPOUND_ESCALATION (0 -> 2 -> GATE_SGN(0,2) -> held-out novel_prog)
			if t < 32 { y_true = mh3_eval_raw(0, x_raw, xp_raw) }
			else if t < 64 { y_true = mh3_eval_raw(2, x_raw, xp_raw) }
			else if t < 96 { y_true = mh3_eval_raw(18, x_raw, xp_raw) }
			else { y_true = mh3_eval_raw(novel_prog, x_raw, xp_raw) }
		case 5: // H5_PURE_NOISE_TRAP
			y_true = (mh3_lcg(&rng) >> 20) & 7
		case 6: // H6_VARIABLE_LAG_SHIFT: 0..31 LAW_0 lag=0, 32..79 LAW_1 lag=2, 80..127 LAW_2 lag=4!
			if t < 32 { y_true = mh3_eval_raw(0, x_raw, xp_raw) }
			else if t < 80 { y_true = mh3_eval_raw(1, x_raw, xp_raw) }
			else { y_true = mh3_eval_raw(2, x_raw, xp_raw) }
		case 7: // H7_HIDDEN_PARITY_SPLIT: even ticks -> LAW_0, odd ticks -> LAW_2 (hidden t&1 quotient!)
			y_true = mh3_eval_raw(0 if (t & 1) == 0 else 2, x_raw, xp_raw)
		}

		slot_t := t & 7
		env_true_hist[slot_t] = y_true

		// --- 2. Prediction ---
		pidx := mh3_part_idx(part_mode, ctx3, x_raw, t)
		pred_law := ctx_law[pidx] if split_active else active_law
		y_hat := mh3_eval(pred_law, x_raw, xp_raw, &work_ops)
		if y_hat == y_true {
			correct_all += 1
			if t >= 64 { correct_post += 1 }
		}

		// --- 3. Observable Feedback (ZERO shock bit!) ---
		y_obs := y_true
		if task.habitat == 2 && t >= 4 {
			y_obs = env_true_hist[(t - 4) & 7]
		} else if task.habitat == 6 {
			if t >= 32 && t < 80 {
				y_obs = env_true_hist[(t - 2) & 7]
			} else if t >= 80 {
				y_obs = env_true_hist[(t - 4) & 7]
			}
		}
		if task.habitat == 1 && t >= 32 && t < 64 {
			if t == 32 || ((mh3_lcg(&rng) >> 16) & 3) == 0 {
				y_obs = y_obs ~ 7
			}
		}
		if task.noise_id == 1 && task.habitat != 5 {
			if ((mh3_lcg(&rng) >> 16) & 255) < 51 {
				y_obs = 0
			}
		}

		hx[slot_t] = x_raw
		hxp[slot_t] = xp_raw
		hy[slot_t] = y_obs

		// --- 4. Law 3: Temporal Alignment (Binary {0,4} vs Event-Triggered Shadow Forking {0,1,2,4}) ---
		if !use_l3 {
			if t >= 4 {
				p0 := mh3_eval(pred_law, x_raw, xp_raw, &work_ops)
				p4 := mh3_eval(pred_law, hx[(t - 4) & 7], hxp[(t - 4) & 7], &work_ops)
				if p0 == y_obs { lag0_hits += 1 }
				if p4 == y_obs { lag4_hits += 1 }
				if lag4_hits > lag0_hits + 1 { active_lag = 4 }
				else if lag0_hits > lag4_hits + 1 { active_lag = 0 }
			}
		} else {
			// L3: Stay single-timeline during calm; fork 4 shadow lags {0,1,2,4} on mismatch burst!
			if err_burst >= 2 && t >= 4 {
				fork_events += 1
				lags := [4]u32{0, 1, 2, 4}
				best_l := active_lag
				best_s := u32(0)
				for li := u32(0); li < 4; li += 1 {
					lg := lags[li]
					// Check best score among Base4 laws at this shadow lag!
					for cid := u32(0); cid < 4; cid += 1 {
						sc := mh3_score_win(cid, lg, &hx, &hxp, &hy, t, &work_ops)
						if sc > best_s {
							best_s = sc
							best_l = lg
						}
					}
				}
				if best_s >= 3 {
					active_lag = best_l
				}
			}
		}

		eff_lag := active_lag if t >= active_lag else u32(0)
		ex := hx[(t - eff_lag) & 7]
		exp := hxp[(t - eff_lag) & 7]
		obs_match := mh3_eval(pred_law, ex, exp, &work_ops) == y_obs
		err_bits_16 = ((err_bits_16 << 1) | u32(0 if obs_match else 1)) & 0xFFFF

		// --- 4b. Law 2: Prequential Proposer Airlock out-of-sample evaluation ---
		if use_l2 && prov_active {
			prov_ok := mh3_eval(prov_law, ex, exp, &work_ops) == y_obs
			if prov_ok && !obs_match {
				prov_wins += 1
				if prov_wins >= 2 {
					// Earned promotion!
					switches += 1
					if split_active { ctx_law[pidx] = prov_law } else { active_law = prov_law }
					mh3_bank_add(&bank, &blen, prov_law)
					prov_active = false
					prov_wins = 0; prov_losses = 0
					obs_match = true
					err_burst = 0
				}
			} else if !prov_ok {
				prov_losses += 1
				if prov_losses >= 2 {
					prov_active = false
					prov_wins = 0; prov_losses = 0
					airlock_rejects += 1
				}
			}
		}

		// --- 5. Law 1 (Two-Speed Lazy Walshveil vs Naive Serial C4) + Law 4 (Quotient Refinement) ---
		allow_fast := !obs_match
		allow_slow := !obs_match

		if obs_match {
			calm_streak += 1
			err_burst = 0
			if pending_err > 0 { pending_err -= 1 }
			if visc_streak > 0 { visc_streak -= 1 }
			if mu_q8 > 12 { mu_q8 -= 1 }
			if calm_streak == 4 { mh3_bank_add(&bank, &blen, pred_law) }

			// Reversible fusion when all active quotient branches agree for 4 calm ticks!
			if split_active {
				all_eq := (ctx_law[0] == ctx_law[1]) && (part_mode != 0 || ctx_law[1] == ctx_law[2])
				if all_eq {
					agree_calm += 1
					if agree_calm >= 4 {
						split_active = false
						active_law = ctx_law[0]
						ctx_err = {0, 0, 0}
						part_err_p1 = {0, 0}
						part_err_p2 = {0, 0}
						agree_calm = 0
						ctx_fusions += 1
					}
				} else {
					agree_calm = 0
				}
			}
		} else {
			err_burst += 1
			if mu_q8 < 240 { mu_q8 += 4 }
			agree_calm = 0

			if !use_l1 {
				// Naive Serial C4 (a002 control): every-4-tick FWHT + serial Jester -> Viscosity choke
				if t >= 15 && (t & 3) == 3 {
					walsh_struct = mh3_walsh_structured(err_bits_16, &work_ops)
				}
				work_ops += 2
				if calm_streak >= 4 && pending_err == 0 {
					pending_err = 1
					allow_fast = false; allow_slow = false
				} else {
					pending_err = 0
					if calm_streak >= 4 { lease_law = pred_law; lease_active = true }
				}
				if allow_fast {
					visc_streak += 1
					mb := u32(1)
					if mu_q8 > 96 { mb = 4 } else if mu_q8 > 56 { mb = 3 } else if mu_q8 > 28 { mb = 2 }
					if visc_streak < mb { allow_fast = false; allow_slow = false } else { visc_streak = 0 }
				}
				if !walsh_struct { allow_slow = false }
			} else {
				// LAW 1: TWO-SPEED LAZY WALSHVEIL!
				// Fast lane: ONLY 1-tick blind echo when breaking a calm crystal (zero viscosity choke!)
				work_ops += 1
				if calm_streak >= 4 && pending_err == 0 {
					pending_err = 1
					allow_fast = false
					allow_slow = false
				} else {
					pending_err = 0
					if calm_streak >= 4 { lease_law = pred_law; lease_active = true }
				}
				// Slow lane (synthesis): Lazy Walshveil FWHT ONLY on mismatch burst >= 3 + viscosity gate!
				if allow_slow {
					if err_burst < 3 {
						allow_slow = false
					} else {
						if t >= 15 && err_burst == 3 {
							walsh_struct = mh3_walsh_structured(err_bits_16, &work_ops)
						}
						if !walsh_struct { allow_slow = false }
					}
				}
			}

			// Law 4: Obstruction-Driven Quotient Refinement vs Fixed ctx3 Split
			work_ops += 2
			if ctx_err[ctx3] < 7 { ctx_err[ctx3] += 1 }
			p1b := u32(1 if x_raw >= 8 else 0)
			p2b := t & 1
			if part_err_p1[p1b] < 7 { part_err_p1[p1b] += 1 }
			if part_err_p2[p2b] < 7 { part_err_p2[p2b] += 1 }

			if !split_active {
				bad0 := u32(1 if ctx_err[0] >= 2 else 0) + u32(1 if ctx_err[1] >= 2 else 0) + u32(1 if ctx_err[2] >= 2 else 0)
				if !use_l4 {
					if bad0 >= 2 {
						split_active = true
						part_mode = 0
						ctx_law = {active_law, active_law, active_law}
						ctx_splits += 1
						allow_fast = true
					}
				} else {
					bad1 := u32(1 if part_err_p1[0] >= 2 else 0) + u32(1 if part_err_p1[1] >= 2 else 0)
					bad2 := u32(1 if part_err_p2[0] >= 2 else 0) + u32(1 if part_err_p2[1] >= 2 else 0)
					if bad0 >= 2 || bad1 >= 2 || bad2 >= 2 {
						// Score which partition (P0: ctx3, P1: x>=8, P2: t&1) yields best branch consistency over last 6 ticks!
						best_pm := u32(0)
						best_sc := u32(0)
						for pm := u32(0); pm < 3; pm += 1 {
							n_br := u32(3) if pm == 0 else u32(2)
							pm_sc := u32(0)
							for br := u32(0); br < n_br; br += 1 {
								br_best := u32(0)
								for cid := u32(0); cid < 4; cid += 1 {
									sc := u32(0)
									for k := u32(0); k < 6; k += 1 {
										if t >= k + eff_lag {
											tk_y := (t - k) & 7
											tk_x := (t - k - eff_lag) & 7
											c_k := (ctx3 + 3 - (k & 3)) // approximate mod-3 via exact table below
											_ = c_k
											// Exact ctx3 at t-k:
											rem_k := k
											if rem_k >= 3 { rem_k -= 3 }
											ck := ctx3 + 3 - rem_k
											if ck >= 3 { ck -= 3 }
											if mh3_part_idx(pm, ck, hx[tk_x], t - k) == br {
												if mh3_eval(cid, hx[tk_x], hxp[tk_x], &work_ops) == hy[tk_y] {
													sc += 1
												}
											}
										}
									}
									if sc > br_best { br_best = sc }
								}
								pm_sc += br_best
							}
							if pm_sc > best_sc {
								best_sc = pm_sc
								best_pm = pm
							}
						}
						if best_sc >= 5 {
							split_active = true
							part_mode = best_pm
							ctx_law = {active_law, active_law, active_law}
							ctx_splits += 1
							allow_fast = true
							pidx = mh3_part_idx(part_mode, ctx3, x_raw, t)
						}
					}
				}
			}
			calm_streak = 0
		}

		// --- 6. Fast Lane (Recall/Base) + Slow Lane (Morphogen/Nemesis64 + Airlock) ---
		if allow_fast {
			found := false
			best_law := pred_law
			best_hits := u32(0)
			from_synth := false

			if lease_active && mh3_eval(lease_law, ex, exp, &work_ops) == y_obs {
				best_law = lease_law
				best_hits = mh3_score_win(lease_law, eff_lag, &hx, &hxp, &hy, t, &work_ops)
				found = true
			}
			if !found {
				for bi := u32(0); bi < blen; bi += 1 {
					cand := bank[bi]
					if mh3_eval(cand, ex, exp, &work_ops) == y_obs {
						h := mh3_score_win(cand, eff_lag, &hx, &hxp, &hy, t, &work_ops)
						if h > best_hits { best_hits = h; best_law = cand; found = true }
					}
				}
			}
			if !found || best_hits < 3 {
				for cid := u32(0); cid < 4; cid += 1 {
					if mh3_eval(cid, ex, exp, &work_ops) == y_obs {
						h := mh3_score_win(cid, eff_lag, &hx, &hxp, &hy, t, &work_ops)
						if h > best_hits { best_hits = h; best_law = cid; found = true }
					}
				}
			}

			// Slow lane: Morphogen crossover + 64-program 2-step Nemesis Bytecode Synthesizer!
			if allow_slow && best_hits < 4 {
				if blen >= 2 {
					for i := u32(0); i < blen; i += 1 {
						p1 := bank[i]; if p1 >= 4 { continue }
						for j := u32(0); j < blen; j += 1 {
							if i == j { continue }
							p2 := bank[j]; if p2 >= 4 { continue }
							cid := 16 + (p1 << 2) + p2
							if mh3_eval(cid, ex, exp, &work_ops) == y_obs {
								h := mh3_score_win(cid, eff_lag, &hx, &hxp, &hy, t, &work_ops)
								if h > best_hits { best_hits = h; best_law = cid; found = true; from_synth = true }
							}
						}
					}
				}
				if use_nem && best_hits < 4 {
					for code := u32(0); code < 64; code += 1 {
						pid := 64 + code
						if mh3_eval(pid, ex, exp, &work_ops) == y_obs {
							h := mh3_score_win(pid, eff_lag, &hx, &hxp, &hy, t, &work_ops)
							if h > best_hits { best_hits = h; best_law = pid; found = true; from_synth = true }
						}
					}
				}
			}

			if found && best_law != pred_law {
				if use_l2 && from_synth {
					// LAW 2: Stage synthesized law in Provisional Airlock instead of direct commit!
					prov_active = true
					prov_law = best_law
					prov_wins = 0
					prov_losses = 0
				} else {
					switches += 1
					if split_active { ctx_law[pidx] = best_law } else { active_law = best_law }
				}
			}
		}

		xp_raw = x_raw
		ctx3 = 0 if ctx3 == 2 else ctx3 + 1
	}

	dig := (correct_all * 2654435761) ~ (correct_post * 2246822519) ~ (switches * 3266489917) ~
		(work_ops * 668265263) ~ (active_law * 374761393) ~ (active_lag * 1597334677) ~
		(part_mode << 28) ~ (airlock_rejects * 2246822507) ~ (fork_events * 374761393)

	return Mh3_Result_32{
		correct_all     = correct_all,
		correct_post    = correct_post,
		switches        = switches,
		airlock_rejects = airlock_rejects,
		work_ops        = work_ops,
		splits_fusions  = (ctx_splits & 0xFFFF) | ((ctx_fusions & 0xFFFF) << 16),
		fork_events     = fork_events,
		state_digest    = dig,
	}
}

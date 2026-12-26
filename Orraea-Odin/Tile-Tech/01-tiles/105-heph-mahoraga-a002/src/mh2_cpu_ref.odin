package heph_mahoraga_a002

// ============================================================================
// HEPH-MAHORAGA-A002 · Authoritative Pure-Integer CPU Reference
// Bit-exact twin of `shaders/mahoraga_a002.comp`.
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

@(private)
mh2_lcg :: #force_inline proc "contextless" (s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

// 8 held-out 2-step Nemesis bytecode programs (drawn per-episode in H4 t>=96;
// NONE of them are in Copywheel base dictionary 0..3!).
// Packed 6-bit bytecode: (op1 << 4) | (arg1 << 2) | op2
@(private)
mh2_novel_target_code :: #force_inline proc "contextless" (idx: u32) -> u32 {
	switch idx & 7 {
	case 0: return 64 + 5  // op1=ADD, arg1=xp>>1, op2=XOR5
	case 1: return 64 + 22 // op1=XOR, arg1=xp>>1, op2=7-r
	case 2: return 64 + 35 // op1=SUB, arg1=xp&7,  op2=+(xp&3)
	case 3: return 64 + 49 // op1=SAR1+ADD, arg1=xp&7, op2=XOR5
	case 4: return 64 + 12 // op1=ADD, arg1=5,     op2=+1
	case 5: return 64 + 27 // op1=XOR, arg1=3,     op2=+(xp&3)
	case 6: return 64 + 41 // op1=SUB, arg1=3,     op2=XOR5
	case 7: return 64 + 54 // op1=SAR1+ADD, arg1=xp>>1, op2=7-r
	}
	return 64 + 5
}

// Pure base Copywheel dictionary (ONLY 0..3!)
@(private)
mh2_eval_base4 :: #force_inline proc "contextless" (lid: u32, x_raw: u32, xp_raw: u32) -> u32 {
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

// Genuine 2-step integer register-machine bytecode interpreter (code in 0..63)
@(private)
mh2_exec_nemesis_bytecode :: #force_inline proc "contextless" (code: u32, x_raw: u32, xp_raw: u32) -> u32 {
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

// Complete billed program evaluator (Repair #6: EVERY learner call bills work_ops += 1!).
// Program ID encoding:
//   0..3   : Copywheel Base4 dictionary
//   16..31 : Morphogen 2-parent GATE_SGN(p1, p2) = 16 + (p1<<2) + p2
//   64..127: Synthesized 2-step Nemesis bytecode = 64 + code
mh2_eval_prog_raw :: #force_inline proc "contextless" (pid: u32, x_raw: u32, xp_raw: u32) -> u32 {
	if pid < 4 {
		return mh2_eval_base4(pid, x_raw, xp_raw)
	}
	if pid >= 64 {
		return mh2_exec_nemesis_bytecode(pid - 64, x_raw, xp_raw)
	}
	if pid >= 16 && pid < 32 {
		code := pid - 16
		p1 := (code >> 2) & 3
		p2 := code & 3
		if x_raw >= 8 {
			return mh2_eval_base4(p1, x_raw, xp_raw)
		}
		return mh2_eval_base4(p2, x_raw, xp_raw)
	}
	return 0
}

mh2_eval_prog :: #force_inline proc "contextless" (pid: u32, x_raw: u32, xp_raw: u32, work_ops: ^u32) -> u32 {
	work_ops^ += 1
	return mh2_eval_prog_raw(pid, x_raw, xp_raw)
}

// Shared aligned 4-tick historical window scorer (Repairs #3 & #6):
// ALWAYS applies `lag` (0 or 4) consistently and bills EVERY single evaluation to work_ops!
@(private)
mh2_score_window :: proc "contextless" (
	pid: u32,
	lag: u32,
	hist_x: ^[8]u32,
	hist_xp: ^[8]u32,
	hist_y: ^[8]u32,
	t: u32,
	work_ops: ^u32,
) -> u32 {
	hits := u32(0)
	for k := u32(0); k < 4; k += 1 {
		if t >= k + lag {
			tk_y := (t - k) & 7
			tk_x := (t - k - lag) & 7
			if mh2_eval_prog(pid, hist_x[tk_x], hist_xp[tk_x], work_ops) == hist_y[tk_y] {
				hits += 1
			}
		}
	}
	return hits
}

// Exact 16-pt integer Walshveil FWHT on 16-bit mismatch ring `err_bits` (bipolar +1/-1).
// Bills all 64 integer butterfly ops explicitly to work_ops!
// Returns true iff the mismatch stream shows structured spectral energy (NOT flat i.i.d. noise).
@(private)
mh2_walshveil_is_structured :: proc "contextless" (err_bits: u32, work_ops: ^u32) -> bool {
	w: [16]i32
	for i := u32(0); i < 16; i += 1 {
		w[i] = 1 if ((err_bits >> i) & 1) != 0 else -1
	}
	// 4-stage in-place integer FWHT (64 butterfly ops)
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
	// Sharp non-DC peak (>=8) OR sustained regime shift (DC w[0] >= 8, i.e., >=12/16 mismatches)
	return (max_ac >= 8) || (w[0] >= 8)
}

@(private)
mh2_bank_add :: #force_inline proc "contextless" (bank: ^[4]u32, blen: ^u32, law: u32) {
	for i := u32(0); i < blen^; i += 1 {
		if bank[i] == law { return }
	}
	if blen^ < 4 {
		bank[blen^] = law
		blen^ += 1
	} else {
		bank[0] = bank[1]
		bank[1] = bank[2]
		bank[2] = bank[3]
		bank[3] = law
	}
}

mh2_run_episode_cpu :: proc "contextless" (task: Mh2_Task_32) -> Mh2_Result_32 {
	rng := task.seed ~ 0xA5A5_2002
	if rng == 0 { rng = 0x1234_5678 }
	novel_prog := mh2_novel_target_code(task.seed)

	// Learner state (ZERO oracle/environment leakage!)
	active_law := u32(0)
	ctx_law: [3]u32 = {0, 0, 0}
	ctx_err: [3]u32 = {0, 0, 0}
	ctx_split_active := false
	ctx_agree_calm := u32(0)

	bank: [4]u32 = {0, 0, 0, 0}
	blen := u32(1)

	hist_x:  [8]u32
	hist_xp: [8]u32
	hist_y:  [8]u32

	// Temporal alignment state (B1_JANUS / B2_SPLICE)
	lag_mode := u32(0) // 0 or 4
	lag0_hits := u32(0)
	lag4_hits := u32(0)

	// Repair #5: B3_MT4X independent (law, lag, score) timelines!
	tl_law:   [4]u32 = {0, 1, 0, 2}
	tl_lag:   [4]u32 = {0, 0, 4, 4}
	tl_score: [4]u32 = {4, 2, 4, 2}

	// Shield & Walshveil state
	calm_streak := u32(0)
	pending_err := u32(0)
	lease_law := u32(0)
	lease_active := false
	mu_q8 := u32(12)
	visc_streak := u32(0)
	err_bits_16 := u32(0)
	walsh_struct := true

	// Telemetry
	correct_all := u32(0)
	correct_post := u32(0)
	switches := u32(0)
	ambush_survived := u32(0)
	work_ops := u32(0)
	ctx_splits := u32(0)
	ctx_fusions := u32(0)
	synth_hits := u32(0)

	// Hidden environment state
	xp_raw := u32(8)
	ctx3 := u32(0)
	env_true_hist: [8]u32

	ticks := task.ticks
	if ticks == 0 { ticks = MH2_TICKS }

	use_ctx := (task.c_shield == 3 || task.c_shield == 4)
	use_jester := (task.c_shield == 1 || task.c_shield == 4)
	use_visc := (task.c_shield == 2 || task.c_shield == 4)
	use_walsh := (task.c_shield == 4)

	for t := u32(0); t < ticks; t += 1 {
		x_raw := (mh2_lcg(&rng) >> 16) & 15

		// --- 1. Environment computes true target y_true (hidden from learner) ---
		y_true := u32(0)
		switch task.habitat {
		case 0: // H0_FAST_SWITCH_SEQ
			y_true = mh2_eval_prog_raw((t >> 4) & 3, x_raw, xp_raw)
		case 1: // H1_AMBUSH_STORM
			y_true = mh2_eval_prog_raw(1 if (t >= 64 && t < 96) else 0, x_raw, xp_raw)
		case 2: // H2_COUNTERFACTUAL_RETRO
			y_true = mh2_eval_prog_raw(0 if t < 40 else 2, x_raw, xp_raw)
		case 3: // H3_CONTEXTUAL_PARADOX
			y_true = mh2_eval_prog_raw(ctx3, x_raw, xp_raw)
		case 4: // H4_COMPOUND_ESCALATION (0..31 LAW_0, 32..63 LAW_2, 64..95 GATE_SGN(0,2)=18, 96..127 held-out novel_prog!)
			if t < 32 {
				y_true = mh2_eval_prog_raw(0, x_raw, xp_raw)
			} else if t < 64 {
				y_true = mh2_eval_prog_raw(2, x_raw, xp_raw)
			} else if t < 96 {
				y_true = mh2_eval_prog_raw(18, x_raw, xp_raw)
			} else {
				y_true = mh2_eval_prog_raw(novel_prog, x_raw, xp_raw)
			}
		case 5: // H5_PURE_NOISE_TRAP
			y_true = (mh2_lcg(&rng) >> 20) & 7
		}

		slot_t := t & 7
		env_true_hist[slot_t] = y_true

		// --- 2. Learner emits prediction BEFORE seeing y_obs ---
		pred_law := active_law
		best_tl := u32(0)
		if use_ctx && ctx_split_active {
			pred_law = ctx_law[ctx3]
		} else if task.b_temp == 3 {
			for k := u32(1); k < 4; k += 1 {
				if tl_score[k] > tl_score[best_tl] {
					best_tl = k
				}
			}
			pred_law = tl_law[best_tl]
		}
		y_hat := mh2_eval_prog(pred_law, x_raw, xp_raw, &work_ops)

		if y_hat == y_true {
			correct_all += 1
			if t >= 64 { correct_post += 1 }
		}

		// --- 3. Environment delivers observable y_obs (Repair #1: ZERO shock bit passed to learner!) ---
		y_obs := y_true
		is_ambush_tick := false
		if task.habitat == 2 && t >= 4 {
			y_obs = env_true_hist[(t - 4) & 7]
		}
		if task.habitat == 1 && t >= 32 && t < 64 {
			if t == 32 || ((mh2_lcg(&rng) >> 16) & 3) == 0 {
				y_obs = y_obs ~ 7
				is_ambush_tick = true
			}
		}
		if task.e_noise == 1 && task.habitat != 5 {
			if ((mh2_lcg(&rng) >> 16) & 255) < 51 {
				y_obs = 0
			}
		}

		hist_x[slot_t] = x_raw
		hist_xp[slot_t] = xp_raw
		hist_y[slot_t] = y_obs

		// --- 4. Temporal / Counterfactual Alignment (Factor B) ---
		if task.b_temp == 1 && t >= 4 {
			p0 := mh2_eval_prog(pred_law, x_raw, xp_raw, &work_ops)
			p4 := mh2_eval_prog(pred_law, hist_x[(t - 4) & 7], hist_xp[(t - 4) & 7], &work_ops)
			if p0 == y_obs { lag0_hits += 1 }
			if p4 == y_obs { lag4_hits += 1 }
			if lag4_hits > lag0_hits + 1 {
				lag_mode = 4
			} else if lag0_hits > lag4_hits + 1 {
				lag_mode = 0
			}
		} else if task.b_temp == 2 && t >= 4 {
			m0 := mh2_score_window(pred_law, 0, &hist_x, &hist_xp, &hist_y, t, &work_ops)
			m4 := mh2_score_window(pred_law, 4, &hist_x, &hist_xp, &hist_y, t, &work_ops)
			if m4 > m0 {
				lag_mode = 4
			} else if m0 > m4 {
				lag_mode = 0
			}
		}

		// Repair #5: B3_MT4X updates each timeline strictly on its OWN lag!
		if task.b_temp == 3 {
			for k := u32(0); k < 4; k += 1 {
				klag := tl_lag[k]
				if t >= klag {
					tk := (t - klag) & 7
					if mh2_eval_prog(tl_law[k], hist_x[tk], hist_xp[tk], &work_ops) == y_obs {
						if tl_score[k] < 31 { tl_score[k] += 2 }
					} else {
						if tl_score[k] > 0 { tl_score[k] -= 1 }
					}
				}
			}
		}

		active_lag := u32(0)
		if (task.b_temp == 1 || task.b_temp == 2) && t >= 4 {
			active_lag = lag_mode
		} else if task.b_temp == 3 {
			// Use winning timeline's lag (if t >= lag)
			if t >= tl_lag[best_tl] {
				active_lag = tl_lag[best_tl]
			}
		}
		eval_x := hist_x[(t - active_lag) & 7]
		eval_xp := hist_xp[(t - active_lag) & 7]

		obs_match := mh2_eval_prog(pred_law, eval_x, eval_xp, &work_ops) == y_obs
		err_bits_16 = ((err_bits_16 << 1) | u32(0 if obs_match else 1)) & 0xFFFF

		// Periodic 16-pt Walshveil FWHT spectral check (every 4 ticks once window filled)
		if use_walsh && t >= 15 && (t & 3) == 3 {
			walsh_struct = mh2_walshveil_is_structured(err_bits_16, &work_ops)
		}

		// --- 5. Shield & Reversible Contextual Split/Fuse (Factor C) ---
		allow_adapt := !obs_match
		if obs_match {
			calm_streak += 1
			if pending_err > 0 { pending_err -= 1 }
			if visc_streak > 0 { visc_streak -= 1 }
			if mu_q8 > 12 { mu_q8 -= 1 }
			if calm_streak == 4 && (task.d_mem >= 1 || task.a_core == 1 || task.a_core == 3) {
				mh2_bank_add(&bank, &blen, pred_law)
			}
			// Repair #4: Reversible fusion when all 3 contexts agree for 4 calm ticks!
			if use_ctx && ctx_split_active {
				if ctx_law[0] == ctx_law[1] && ctx_law[1] == ctx_law[2] {
					ctx_agree_calm += 1
					if ctx_agree_calm >= 4 {
						ctx_split_active = false
						active_law = ctx_law[0]
						ctx_err = {0, 0, 0}
						ctx_agree_calm = 0
						ctx_fusions += 1
					}
				} else {
					ctx_agree_calm = 0
				}
			}
		} else {
			if mu_q8 < 240 { mu_q8 += 4 }
			ctx_agree_calm = 0

			// Repair #1: Blind Jester Echo V2 (NO shock bit! Pure calm-streak echo guard!)
			if use_jester {
				work_ops += 1
				if calm_streak >= 4 && pending_err == 0 {
					pending_err = 1
					allow_adapt = false
				} else {
					pending_err = 0
					if calm_streak >= 4 {
						lease_law = pred_law
						lease_active = true
					}
				}
			}

			// Liquitsugi Viscosity (C2 standalone or stacked inside C4)
			if use_visc && allow_adapt {
				work_ops += 1
				visc_streak += 1
				melt_bar := u32(1)
				if mu_q8 > 96 {
					melt_bar = 4
				} else if mu_q8 > 56 {
					melt_bar = 3
				} else if mu_q8 > 28 {
					melt_bar = 2
				}
				if visc_streak < melt_bar {
					allow_adapt = false
				} else {
					visc_streak = 0
				}
			}

			// Repair #4: Earned Quantum Mind split (>=2 persistent mismatches in >=2 contexts)
			if use_ctx {
				work_ops += 2
				if ctx_err[ctx3] < 7 { ctx_err[ctx3] += 1 }
				bad_ctxs := u32(0)
				if ctx_err[0] >= 2 { bad_ctxs += 1 }
				if ctx_err[1] >= 2 { bad_ctxs += 1 }
				if ctx_err[2] >= 2 { bad_ctxs += 1 }
				if !ctx_split_active && bad_ctxs >= 2 {
					ctx_split_active = true
					ctx_law[0] = active_law
					ctx_law[1] = active_law
					ctx_law[2] = active_law
					ctx_splits += 1
					allow_adapt = true // allow immediate contextual specialization on split
				}
			}
			calm_streak = 0
		}

		// Post-hoc telemetry only (never read by learner!)
		if is_ambush_tick && !allow_adapt && pred_law == 0 {
			ambush_survived += 1
		}

		// --- 6. Core Acquisition & Genuine Program Synthesis (Factors A + D) ---
		if allow_adapt {
			found := false
			best_law := pred_law
			best_hits := u32(0)

			// Fast-path 0: C1/C4 Temporal Law Lease recall
			if use_jester && lease_active && mh2_eval_prog(lease_law, eval_x, eval_xp, &work_ops) == y_obs {
				best_law = lease_law
				best_hits = mh2_score_window(lease_law, active_lag, &hist_x, &hist_xp, &hist_y, t, &work_ops)
				found = true
			}

			// Fast-path 1: Sheltered bank wake (Repair #3: strictly aligned!)
			if !found && (task.d_mem >= 1 || task.a_core == 1 || task.a_core == 3) {
				for bi := u32(0); bi < blen; bi += 1 {
					cand := bank[bi]
					if mh2_eval_prog(cand, eval_x, eval_xp, &work_ops) == y_obs {
						h := mh2_score_window(cand, active_lag, &hist_x, &hist_xp, &hist_y, t, &work_ops)
						if h > best_hits {
							best_hits = h
							best_law = cand
							found = true
						}
					}
				}
			}

			// Path 2: Base Copywheel dictionary (ONLY 0..3!)
			if !found || best_hits < 3 {
				for cid := u32(0); cid < 4; cid += 1 {
					if mh2_eval_prog(cid, eval_x, eval_xp, &work_ops) == y_obs {
						h := mh2_score_window(cid, active_lag, &hist_x, &hist_xp, &hist_y, t, &work_ops)
						if h > best_hits {
							best_hits = h
							best_law = cid
							found = true
						}
					}
				}
			}

			// Path 3: D2_MORPHOGEN_CROSS 2-parent GATE_SGN(bank[i], bank[j]) (Repair #3: strictly aligned!)
			if task.d_mem == 2 && blen >= 2 && best_hits < 4 && (!use_walsh || walsh_struct) {
				cross_won := false
				for i := u32(0); i < blen; i += 1 {
					p1 := bank[i]
					if p1 >= 4 { continue }
					for j := u32(0); j < blen; j += 1 {
						if i == j { continue }
						p2 := bank[j]
						if p2 >= 4 { continue }
						cid := 16 + (p1 << 2) + p2
						if mh2_eval_prog(cid, eval_x, eval_xp, &work_ops) == y_obs {
							h := mh2_score_window(cid, active_lag, &hist_x, &hist_xp, &hist_y, t, &work_ops)
							if h > best_hits {
								best_hits = h
								best_law = cid
								found = true
								cross_won = true
							}
						}
					}
				}
				if cross_won { synth_hits += 1 }
			}

			// Path 4: Repair #2 — Genuine 64-program 2-step Nemesis Bytecode Synthesizer!
			// Gated by Walshveil spectral structure when C4 is active!
			if (task.a_core == 2 || task.a_core == 3) && (best_hits < 4 || task.a_core == 2) && (!use_walsh || walsh_struct) {
				nem_won := false
				for code := u32(0); code < 64; code += 1 {
					pid := 64 + code
					if mh2_eval_prog(pid, eval_x, eval_xp, &work_ops) == y_obs {
						h := mh2_score_window(pid, active_lag, &hist_x, &hist_xp, &hist_y, t, &work_ops)
						if h > best_hits {
							best_hits = h
							best_law = pid
							found = true
							nem_won = true
						}
					}
				}
				if nem_won { synth_hits += 1 }
			}

			// Commit adapted law if changed
			if found && best_law != pred_law {
				switches += 1
				if use_ctx && ctx_split_active {
					ctx_law[ctx3] = best_law
				} else {
					active_law = best_law
				}
				if task.b_temp == 3 {
					// Inject into weakest timeline matching active_lag!
					worst := u32(0) if active_lag == 0 else u32(2)
					if tl_score[worst + 1] < tl_score[worst] {
						worst += 1
					}
					tl_law[worst] = best_law
					tl_score[worst] = 6
				}
			}
		}

		xp_raw = x_raw
		ctx3 = 0 if ctx3 == 2 else ctx3 + 1
	}

	dig := (correct_all * 2654435761) ~ (correct_post * 2246822519) ~ (switches * 3266489917) ~
		(work_ops * 668265263) ~ (active_law * 374761393) ~ (blen * 1597334677) ~
		(ctx_law[0] << 8) ~ (ctx_law[1] << 16) ~ (ctx_law[2] << 24) ~ (ctx_fusions * 2246822507)

	return Mh2_Result_32{
		correct_all     = correct_all,
		correct_post    = correct_post,
		switches        = switches,
		ambush_survived = ambush_survived,
		work_ops        = work_ops,
		splits_fusions  = (ctx_splits & 0xFFFF) | ((ctx_fusions & 0xFFFF) << 16),
		synth_hits      = synth_hits,
		state_digest    = dig,
	}
}

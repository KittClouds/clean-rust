package heph_mahoraga

// ============================================================================
// HEPH-MAHORAGA-A001 · Authoritative Pure-Integer CPU Reference
//
// Bit-exact twin of `shaders/mahoraga_factorial.comp`.
// Zero floats, zero `do`, zero `/` or `%`.
// Zero oracle leakage: the learner observes ONLY (x_t, x_prev, ctx3, y_obs, shock).
// ============================================================================

@(private)
mh_lcg :: #force_inline proc "contextless" (s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

// Evaluates candidate law id `lid` in 0..27 on inputs (x_raw, xp_raw) in 0..15.
//   0..3  : Copywheel Base Dictionary (LAW_0..LAW_3)
//   4     : LAW_4 (Out-of-family Nemesis nonlinear law)
//   5..15 : 11 Nemesis neighbor/distractor integer programs
//   16..27: Morphogen 2-parent GATE_SGN(p1, p2) hybrids encoded as 16 + (p1 << 2) | p2
//           (for base laws p1, p2 in 0..3; e.g. 16 + (0<<2) + 2 = 18 is GATE_SGN(LAW_0, LAW_2)!)
mh_eval_base_law :: #force_inline proc "contextless" (lid: u32, x_raw: u32, xp_raw: u32) -> u32 {
	x := i32(x_raw) - 8
	xp := i32(xp_raw) - 8
	switch lid {
	case 0: // LAW_0: Linear +1
		return x_raw & 7
	case 1: // LAW_1: Affine Inverted
		return (7 - (x_raw & 7)) & 7
	case 2: // LAW_2: XOR-Parity / Walsh
		return (x_raw ~ xp_raw) & 7
	case 3: // LAW_3: Quadratic / Nonlinear
		sq := u32(x * x)
		return ((sq >> 2) + (xp_raw & 3)) & 7
	case 4: // LAW_4: Out-of-family Nemesis fading/shifted XOR law
		v := u32((x + (xp >> 1) + 12) & 7)
		return (v ~ 5) & 7
	case 5:
		return ((x_raw + xp_raw) ~ 3) & 7
	case 6:
		return ((x_raw ~ 6) + (xp_raw & 3)) & 7
	case 7:
		return (u32(x * x) ~ xp_raw) & 7
	case 8:
		return ((x_raw >> 1) + (xp_raw >> 1) + 1) & 7
	case 9:
		return ((x_raw + 3) ~ (xp_raw >> 1)) & 7
	case 10:
		return (7 - ((x_raw ~ xp_raw) & 7)) & 7
	case 11:
		return ((x_raw & 3) + ((xp_raw & 3) << 1)) & 7
	case 12:
		return ((x_raw + xp_raw + 5) & 7)
	case 13:
		return (((x_raw << 1) ~ xp_raw) + 1) & 7
	case 14:
		return ((x_raw ~ (xp_raw >> 1)) + 2) & 7
	case 15:
		return (u32((x - xp) + 16) & 7)
	}
	return 0
}

mh_eval_law :: #force_inline proc "contextless" (lid: u32, x_raw: u32, xp_raw: u32) -> u32 {
	if lid < 16 {
		return mh_eval_base_law(lid, x_raw, xp_raw)
	}
	// Morphogen GATE_SGN(p1, p2): if x >= 0 (x_raw >= 8) use p1 else p2
	code := lid - 16
	p1 := (code >> 2) & 3
	p2 := code & 3
	if x_raw >= 8 {
		return mh_eval_base_law(p1, x_raw, xp_raw)
	}
	return mh_eval_base_law(p2, x_raw, xp_raw)
}

@(private)
mh_bank_contains :: #force_inline proc "contextless" (bank: ^[4]u32, blen: u32, law: u32) -> bool {
	for i := u32(0); i < blen; i += 1 {
		if bank[i] == law {
			return true
		}
	}
	return false
}

@(private)
mh_bank_add :: #force_inline proc "contextless" (bank: ^[4]u32, blen: ^u32, law: u32) {
	if mh_bank_contains(bank, blen^, law) {
		return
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

// Authoritative single-episode Mahoraga execution (bit-exact twin of GLSL shader).
mh_run_episode_cpu :: proc "contextless" (task: Mh_Task_32) -> Mh_Result_32 {
	rng := task.seed ~ 0xA5A5_1337
	if rng == 0 {
		rng = 0x1234_5678
	}

	// Learner state (strictly zero habitat/oracle knowledge!)
	active_law := u32(0)
	ctx_law: [3]u32 = {0, 0, 0}
	ctx_err_mask := u32(0)
	ctx_split_active := false

	// Sheltered bank (up to 4 laws)
	bank: [4]u32 = {0, 0, 0, 0}
	blen := u32(1)

	// 8-tick ring buffer for JANUS rewind / Chrono-Splice / delayed feedback alignment
	hist_x:  [8]u32
	hist_xp: [8]u32
	hist_y:  [8]u32

	// Temporal alignment state (lag_mode: 0 = direct, 1 = lag-4 counterfactual splice)
	lag_mode := u32(0)
	lag0_hits := u32(0)
	lag4_hits := u32(0)

	// B3 Multi-Timeline 4x parallel hypotheses & running scores
	tl_law:   [4]u32 = {0, 1, 2, 3}
	tl_score: [4]u32 = {4, 2, 2, 2}

	// C1 Jester Echo V2 & C2 Liquitsugi Viscosity state
	calm_streak := u32(0)
	pending_err := u32(0)
	lease_law := u32(0)
	lease_active := false
	mu_q8 := u32(12)
	visc_streak := u32(0)

	// Metrics
	correct_all := u32(0)
	correct_post := u32(0)
	switches := u32(0)
	ambush_survived := u32(0)
	work_ops := u32(0)
	ctx_splits := u32(0)
	cross_hits := u32(0)

	// Environment stream generators (never read by learner directly!)
	xp_raw := u32(8)
	ctx3 := u32(0)
	env_true_hist: [8]u32
	env_x_hist: [8]u32
	env_xp_hist: [8]u32

	ticks := task.ticks
	if ticks == 0 {
		ticks = MH_TICKS
	}

	for t := u32(0); t < ticks; t += 1 {
		x_raw := (mh_lcg(&rng) >> 16) & 15

		// --- 1. Environment computes true target y_true (hidden from learner) ---
		y_true := u32(0)
		shock := u32(0)
		switch task.habitat {
		case 0: // H0_FAST_SWITCH_SEQ: flips every 16 ticks across LAW 0,1,2,3,0,1,2,3
			law_id := (t >> 4) & 3
			y_true = mh_eval_law(law_id, x_raw, xp_raw)
		case 1: // H1_AMBUSH_STORM: 0..31 LAW_0, 32..63 LAW_0+ambush, 64..95 LAW_1, 96..127 LAW_0
			if t >= 64 && t < 96 {
				y_true = mh_eval_law(1, x_raw, xp_raw)
			} else {
				y_true = mh_eval_law(0, x_raw, xp_raw)
			}
		case 2: // H2_COUNTERFACTUAL_RETRO: 0..39 LAW_0, 40..127 LAW_2 (feedback delayed by 4 ticks!)
			law_id := u32(0) if t < 40 else u32(2)
			y_true = mh_eval_law(law_id, x_raw, xp_raw)
		case 3: // H3_CONTEXTUAL_PARADOX: ctx3=0->LAW_0, ctx3=1->LAW_1, ctx3=2->LAW_2
			y_true = mh_eval_law(ctx3, x_raw, xp_raw)
		case 4: // H4_COMPOUND_ESCALATION: 0..31 LAW_0, 32..63 LAW_2, 64..95 GATE_SGN(0,2)=18, 96..127 LAW_4
			if t < 32 {
				y_true = mh_eval_law(0, x_raw, xp_raw)
			} else if t < 64 {
				y_true = mh_eval_law(2, x_raw, xp_raw)
			} else if t < 96 {
				y_true = mh_eval_law(18, x_raw, xp_raw) // GATE_SGN(LAW_0, LAW_2)
			} else {
				y_true = mh_eval_law(4, x_raw, xp_raw) // Out-of-family Nemesis law
			}
		case 5: // H5_PURE_NOISE_TRAP: pure uniform random
			y_true = (mh_lcg(&rng) >> 20) & 7
		}

		slot_t := t & 7
		env_true_hist[slot_t] = y_true
		env_x_hist[slot_t] = x_raw
		env_xp_hist[slot_t] = xp_raw

		// --- 2. Learner emits prediction y_hat BEFORE seeing y_obs ---
		pred_law := active_law
		if task.c_shield == 3 && ctx_split_active {
			pred_law = ctx_law[ctx3]
		} else if task.b_temp == 3 {
			// B3_MULTI_TIMELINE_4X: pick highest-scoring timeline
			best_tl := u32(0)
			for k := u32(1); k < 4; k += 1 {
				if tl_score[k] > tl_score[best_tl] {
					best_tl = k
				}
			}
			pred_law = tl_law[best_tl]
		}
		y_hat := mh_eval_law(pred_law, x_raw, xp_raw)
		work_ops += 1

		if y_hat == y_true {
			correct_all += 1
			if t >= 64 {
				correct_post += 1
			}
		}

		// --- 3. Environment delivers observable feedback y_obs (may be delayed/ambushed/noisy) ---
		y_obs := y_true
		if task.habitat == 2 && t >= 4 {
			// Delayed feedback: observer sees y_true from t-4!
			y_obs = env_true_hist[(t - 4) & 7]
		}
		if task.habitat == 1 && t >= 32 && t < 64 {
			// Ambush storm: guaranteed hit on t==32, then 25% wrong-sign shock
			if t == 32 || ((mh_lcg(&rng) >> 16) & 3) == 0 {
				y_obs = y_obs ~ 7
				shock = 1
			}
		}
		if task.e_noise == 1 && task.habitat != 5 {
			// E1_NOISY_20PCT: 51/256 (~19.9%) stuck-zero flicker
			if ((mh_lcg(&rng) >> 16) & 255) < 51 {
				y_obs = 0
			}
		}

		// Record learner's own observable history ring
		hist_x[slot_t] = x_raw
		hist_xp[slot_t] = xp_raw
		hist_y[slot_t] = y_obs

		// --- 4. Temporal / Counterfactual Alignment (Factor B) ---
		eval_x := x_raw
		eval_xp := xp_raw
		if task.b_temp == 1 && t >= 4 {
			// B1_JANUS_REWIND_MITM: check if rewound (t-4) explains y_obs better than lag=0
			work_ops += 2
			p0 := mh_eval_law(pred_law, x_raw, xp_raw)
			p4 := mh_eval_law(pred_law, hist_x[(t - 4) & 7], hist_xp[(t - 4) & 7])
			if p0 == y_obs { lag0_hits += 1 }
			if p4 == y_obs { lag4_hits += 1 }
			if lag4_hits > lag0_hits + 1 {
				lag_mode = 1
			} else if lag0_hits > lag4_hits + 1 {
				lag_mode = 0
			}
		} else if task.b_temp == 2 && t >= 4 {
			// B2_CHRONO_SPLICE: associative 4-tick window monoid compare
			work_ops += 4
			m0 := u32(0)
			m4 := u32(0)
			for k := u32(0); k < 4; k += 1 {
				tk := (t - k) & 7
				if mh_eval_law(pred_law, hist_x[tk], hist_xp[tk]) == hist_y[tk] {
					m0 += 1
				}
				if t >= k + 4 {
					tk4 := (t - k - 4) & 7
					if mh_eval_law(pred_law, hist_x[tk4], hist_xp[tk4]) == hist_y[tk] {
						m4 += 1
					}
				}
			}
			if m4 > m0 {
				lag_mode = 1
			} else if m0 > m4 {
				lag_mode = 0
			}
		}
		if (task.b_temp == 1 || task.b_temp == 2) && lag_mode == 1 && t >= 4 {
			eval_x = hist_x[(t - 4) & 7]
			eval_xp = hist_xp[(t - 4) & 7]
		}

		// Update B3_MULTI_TIMELINE_4X scores in parallel
		if task.b_temp == 3 {
			work_ops += 8
			for k := u32(0); k < 4; k += 1 {
				hit_now := mh_eval_law(tl_law[k], x_raw, xp_raw) == y_obs
				hit_lag := (t >= 4) && (mh_eval_law(tl_law[k], hist_x[(t - 4) & 7], hist_xp[(t - 4) & 7]) == y_obs)
				if hit_now || hit_lag {
					if tl_score[k] < 31 { tl_score[k] += 2 }
				} else {
					if tl_score[k] > 0 { tl_score[k] -= 1 }
				}
			}
		}

		// Check whether prediction matched aligned observation
		obs_match := mh_eval_law(pred_law, eval_x, eval_xp) == y_obs

		// --- 5. Shield & Contextual Split Evaluation (Factor C) ---
		allow_adapt := !obs_match
		if obs_match {
			calm_streak += 1
			if pending_err > 0 { pending_err -= 1 }
			if visc_streak > 0 { visc_streak -= 1 }
			if mu_q8 > 12 { mu_q8 -= 1 }
			// If stable for 4 ticks, shelter current law in bank (if D1/D2 or A1/A3)
			if calm_streak == 4 && (task.d_mem >= 1 || task.a_core == 1 || task.a_core == 3) {
				mh_bank_add(&bank, &blen, pred_law)
			}
		} else {
			if mu_q8 < 240 { mu_q8 += 4 }

			if task.c_shield == 1 {
				// C1_JESTER_ECHO_V2: Sleeping-Faculty ambush guard + Temporal Law Lease
				work_ops += 2
				if shock == 1 {
					// First-tick / storm shock caught -> refuse overwrite!
					allow_adapt = false
					ambush_survived += 1
				} else if calm_streak >= 4 && pending_err == 0 {
					// 1-tick echo confirmation before breaking a calm crystal
					pending_err = 1
					allow_adapt = false
				} else {
					pending_err = 0
					if calm_streak >= 4 {
						lease_law = pred_law
						lease_active = true
					}
				}
			} else if task.c_shield == 2 {
				// C2_LIQUITSUGI_VISC: Non-broad viscosity melt_bar (1 -> 2 -> 3 -> 4)
				work_ops += 2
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
					if shock == 1 { ambush_survived += 1 }
				} else {
					visc_streak = 0
				}
			} else if task.c_shield == 3 {
				// C3_QUANTUM_MIND_CTX: Contextual F_2 obstruction detector (beta_1_obs)
				work_ops += 3
				ctx_err_mask |= (u32(1) << ctx3)
				// Count distinct failing contexts; if >= 2 contexts contradict global law, split!
				pop_ctx := (ctx_err_mask & 1) + ((ctx_err_mask >> 1) & 1) + ((ctx_err_mask >> 2) & 1)
				if !ctx_split_active && pop_ctx >= 2 {
					ctx_split_active = true
					ctx_law[0] = active_law
					ctx_law[1] = active_law
					ctx_law[2] = active_law
					ctx_splits += 1
				}
			}
			calm_streak = 0
		}

		// --- 6. Core Acquisition / Adaptation Turn of the Wheel (Factors A + D) ---
		if allow_adapt {
			found := false
			best_law := pred_law

			// Fast-path 0: C1 Temporal Law Lease recall on ABA return
			if task.c_shield == 1 && lease_active && mh_eval_law(lease_law, eval_x, eval_xp) == y_obs {
				best_law = lease_law
				found = true
				work_ops += 1
			}

			// Fast-path 1: Sheltered bank wake (A1, A3, or D1/D2)
			if !found && (task.d_mem >= 1 || task.a_core == 1 || task.a_core == 3) {
				for bi := u32(0); bi < blen; bi += 1 {
					work_ops += 1
					cand := bank[bi]
					if mh_eval_law(cand, eval_x, eval_xp) == y_obs {
						// Verify against 1 previous aligned tick if available (prevents single-tick noise fluke)
						ok_prev := true
						if t >= 1 && task.c_shield != 3 {
							px := hist_x[(t - 1) & 7]
							pxp := hist_xp[(t - 1) & 7]
							py := hist_y[(t - 1) & 7]
							if lag_mode == 1 && t >= 5 {
								px = hist_x[(t - 5) & 7]
								pxp = hist_xp[(t - 5) & 7]
							}
							if mh_eval_law(cand, px, pxp) != py {
								ok_prev = false
							}
						}
						if ok_prev {
							best_law = cand
							found = true
							break
						}
					}
				}
			}

			// Path 2: Base Copywheel dictionary search (0..3) scored over recent 4-tick window
			best_hits := u32(0)
			if found {
				for k := u32(0); k < 4; k += 1 {
					if t >= k {
						tk := (t - k) & 7
						ex := hist_x[tk]
						exp := hist_xp[tk]
						if lag_mode == 1 && t >= k + 4 {
							ex = hist_x[(t - k - 4) & 7]
							exp = hist_xp[(t - k - 4) & 7]
						}
						if mh_eval_law(best_law, ex, exp) == hist_y[tk] {
							best_hits += 1
						}
					}
				}
			}
			if !found {
				for cid := u32(0); cid < 4; cid += 1 {
					work_ops += 1
					if mh_eval_law(cid, eval_x, eval_xp) == y_obs {
						hits := u32(1)
						for k := u32(1); k < 4; k += 1 {
							if t >= k {
								tk := (t - k) & 7
								ex := hist_x[tk]
								exp := hist_xp[tk]
								if lag_mode == 1 && t >= k + 4 {
									ex = hist_x[(t - k - 4) & 7]
									exp = hist_xp[(t - k - 4) & 7]
								}
								if mh_eval_law(cid, ex, exp) == hist_y[tk] {
									hits += 1
								}
							}
						}
						if hits > best_hits {
							best_hits = hits
							best_law = cid
							found = true
						}
					}
				}
			}

			// Path 3: D2_MORPHOGEN_CROSS 2-parent GATE_SGN(bank[i], bank[j]) crossover!
			// Triggers whenever single-law match is imperfect over the 4-tick window (best_hits < 4).
			if task.d_mem == 2 && blen >= 2 && best_hits < 4 {
				cross_won := false
				for i := u32(0); i < blen; i += 1 {
					p1 := bank[i]
					if p1 >= 4 { continue }
					for j := u32(0); j < blen; j += 1 {
						if i == j { continue }
						p2 := bank[j]
						if p2 >= 4 { continue }
						work_ops += 1
						cid := 16 + (p1 << 2) + p2
						if mh_eval_law(cid, eval_x, eval_xp) == y_obs {
							hits := u32(1)
							for k := u32(1); k < 4; k += 1 {
								if t >= k {
									tk := (t - k) & 7
									if mh_eval_law(cid, hist_x[tk], hist_xp[tk]) == hist_y[tk] {
										hits += 1
									}
								}
							}
							if hits > best_hits {
								best_hits = hits
								best_law = cid
								found = true
								cross_won = true
							}
						}
					}
				}
				if cross_won {
					cross_hits += 1
				}
			}

			// Path 4: Nemesis counter-law synthesis (4..15) for A2_NEMESIS_WHEEL & A3_CW_PLUS_NEMESIS!
			if (best_hits < 4 || task.a_core == 2) && (task.a_core == 2 || task.a_core == 3) {
				nem_won := false
				for nid := u32(4); nid < 16; nid += 1 {
					work_ops += 1
					if mh_eval_law(nid, eval_x, eval_xp) == y_obs {
						hits := u32(1)
						for k := u32(1); k < 4; k += 1 {
							if t >= k {
								tk := (t - k) & 7
								if mh_eval_law(nid, hist_x[tk], hist_xp[tk]) == hist_y[tk] {
									hits += 1
								}
							}
						}
						if hits > best_hits {
							best_hits = hits
							best_law = nid
							found = true
							nem_won = true
						}
					}
				}
				if nem_won {
					cross_hits += 1
				}
			}

			// Commit adapted law if changed
			if found && best_law != pred_law {
				switches += 1
				if task.c_shield == 3 && ctx_split_active {
					ctx_law[ctx3] = best_law
				} else {
					active_law = best_law
				}
				if task.b_temp == 3 {
					// Inject adapted law into weakest timeline slot
					worst := u32(0)
					for k := u32(1); k < 4; k += 1 {
						if tl_score[k] < tl_score[worst] {
							worst = k
						}
					}
					tl_law[worst] = best_law
					tl_score[worst] = 6
					ctx_splits += 1
				}
			}
		}

		// Advance environment counters
		xp_raw = x_raw
		ctx3 = 0 if ctx3 == 2 else ctx3 + 1
	}

	// Deterministic 32-bit state digest for exact GPU<->CPU verification
	dig := (correct_all * 2654435761) ~ (correct_post * 2246822519) ~ (switches * 3266489917) ~
		(work_ops * 668265263) ~ (active_law * 374761393) ~ (blen * 1597334677) ~
		(ctx_law[0] << 8) ~ (ctx_law[1] << 16) ~ (ctx_law[2] << 24)

	return Mh_Result_32{
		correct_all     = correct_all,
		correct_post    = correct_post,
		switches        = switches,
		ambush_survived = ambush_survived,
		work_ops        = work_ops,
		ctx_splits      = ctx_splits,
		cross_hits      = cross_hits,
		state_digest    = dig,
	}
}

package proteus_a001

// ============================================================================
// CRUCIBLE 1 · 8-SLAB MORPHOGENIC ECHO ARENA (CPU Reference Twin of Vulkan Shader)
//   ZERO pre-named organs. ZERO pre-wired Ouroboros/Fano templates.
//   Every slab i in 0..7 has the exact same developmental genome:
//     gamma_i = (o_i, r_i, p_i, m_i, c_i, u_i)
//       o_i (0..7): elementary integer brick (ADD, XOR, SUB, AVG, SQR, COMP, CARRY_CHIMERA, PARITY_MUX)
//       r_i (0..2): lag tap {0, 2, 4}
//       p_i (0..3): input projection {raw_x, raw_xp, x^xp, ctx_branch}
//       m_i (0..3): post-combinator {id, +1, ^5, 7-r}
//       c_i (0..7): docked partner slab (whose output feeds operand b!)
//       u_i (0..1): plasticity/shelter knob (0=molten, 1=crystal_susp2)
//   Pure integer, zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

@(private)
pr_lcg :: proc(s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

@(private)
pr_pop8 :: #force_inline proc(x: u32) -> u32 {
	v := x & 0xFF
	v -= (v >> 1) & 0x55
	v = (v & 0x33) + ((v >> 2) & 0x33)
	return (v + (v >> 4)) & 0x0F
}

@(private)
pr_eval_base4 :: proc(lid, x_raw, xp_raw: u32) -> u32 {
	x := i32(x_raw) - 8
	if lid == 0 { return x_raw & 7 }
	if lid == 1 { return (7 - (x_raw & 7)) & 7 }
	if lid == 2 { return (x_raw ~ xp_raw) & 7 }
	if lid == 3 { return ((u32(x * x) >> 2) + (xp_raw & 3)) & 7 }
	return 0
}

@(private)
pr_exec_nemesis :: proc(code, x_raw, xp_raw: u32) -> u32 {
	op1 := (code >> 4) & 3; arg1 := (code >> 2) & 3; op2 := code & 3
	rhs1: u32 = 0
	if arg1 == 0 { rhs1 = xp_raw & 7 } else if arg1 == 1 { rhs1 = (xp_raw >> 1) & 7 } else if arg1 == 2 { rhs1 = 3 } else { rhs1 = 5 }
	r := x_raw & 7
	if op1 == 0 { r = (r + rhs1) & 7 } else if op1 == 1 { r = (r ~ rhs1) & 7 } else if op1 == 2 { r = (r + 8 - rhs1) & 7 } else { r = ((r >> 1) + rhs1) & 7 }
	if op2 == 0 { r = (r + 1) & 7 } else if op2 == 1 { r = (r ~ 5) & 7 } else if op2 == 2 { r = (7 - r) & 7 } else { r = (r + (xp_raw & 3)) & 7 }
	return r
}

// Warper-Lab Algebraic Commuting Seam Check (from warper-lab/src/wl_transport.odin!):
//   Proj 0=raw_x, 1=raw_xp, 2=x^xp (Pi_Xor/And-like linear), 3=ctx_or_gate (Pi_Or-like nonlinear!)
//   Nonlinear Pi_Or projection (p_a == 3) does NOT commute with raw XOR (o_b == 1) unless post-mod transforms it!
//   Also rejects degenerate self-docking (a == b).
@(private)
pr_warper_dock_legal :: proc(a, b, p_a, o_b, m_a: u32) -> bool {
	if a == b { return false }
	if p_a == 3 && o_b == 1 && m_a == 0 { return false } // Pi_Or x raw XOR seam violation!
	return true
}

// Evaluate ONE unmarked blank slab's elementary integer genome (o, p, m) on (x_raw, xp_raw, partner_val, carry_bit)
@(private)
pr_eval_slab :: proc(o, p, m, x_raw, xp_raw, partner_v, carry: u32, ops: ^u32) -> u32 {
	ops^ += 1
	a := x_raw & 7
	b := xp_raw & 7
	if p == 1 { b = (xp_raw >> 1) & 7 } else if p == 2 { b = partner_v & 7 } else if p == 3 { b = (x_raw ~ xp_raw) & 7 }

	r: u32 = 0
	if o == 0 {
		r = (a + b) & 7
	} else if o == 1 {
		r = (a ~ b) & 7
	} else if o == 2 {
		r = (a + 8 - b) & 7
	} else if o == 3 {
		r = ((a >> 1) + b) & 7
	} else if o == 4 {
		xs := i32(x_raw) - 8
		r = ((u32(xs * xs) >> 2) + (b & 3)) & 7
	} else if o == 5 {
		r = (7 - a) & 7
	} else if o == 6 {
		// Stateful phase-carry chimera (halfway between Reality Sigma & Chronospindle!)
		r = (a + b + (carry & 1)) & 7
	} else {
		// Identity / constant-bias elementary brick (can feed docked partner slabs via p==2!)
		if p == 1 { r = 3 } else if p == 3 { r = 5 } else { r = a }
	}

	if m == 1 { r = (r + 1) & 7 } else if m == 2 { r = (r ~ 5) & 7 } else if m == 3 { r = (7 - r) & 7 }
	return r
}

@(private)
pr_lag_val :: #force_inline proc(ri: u32) -> u32 {
	if ri == 1 { return 2 }
	if ri == 2 { return 4 }
	return 0
}

@(private)
pr_raw_walsh_fast :: proc(rx16, rxp16, ry16: ^[16]u32, t: u32, ops: ^u32) -> bool {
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
	return best >= 9
}

pr_run_episode_cpu :: proc(task: Pr_Task_32) -> Pr_Result_32 {
	rng := task.seed ~ 0x9E37_79B9
	if rng == 0 { rng = 0x1234_5678 }
	aid := task.arena_id

	env_law0 := (pr_lcg(&rng) >> 16) & 3
	env_law1 := (env_law0 + 1 + ((pr_lcg(&rng) >> 16) & 1)) & 3
	env_law2 := (env_law1 + 1) & 3
	ood_code := (pr_lcg(&rng) >> 16) & 63
	ctx_laws := [3]u32{env_law0, env_law1, env_law2}
	par_l0 := env_law0; par_l1 := env_law1

	hx, hxp, hy, hctx, env_true_hist: [8]u32
	rx16, rxp16, ry16: [16]u32

	// 8 UNMARKED BLANK STEM-CELL SLABS — identical developmental genome structure!
	// Initialized cleanly with diverse elementary Lego bricks (NO named organs, NO preset Ouroboros!)
	so, sr, sp, sm, sc, su: [8]u32
	swt, shunger, scarr, scsusp, scalm: [8]u32
	sprev_out: [8]u32
	// Contextual branch LUT for slabs that morph into branchers (u_i == 2)
	sctx_o: [8][3]u32
	sctx_m: [8][3]u32
	sctx_p: [8][3]u32
	shist_out: [8][8]u32

	for i := u32(0); i < 8; i += 1 {
		so[i] = i & 7           // elementary bricks 0..7
		sr[i] = 0               // all start at lag=0
		sp[i] = 0               // all start at raw projection
		sm[i] = 0               // all start at identity post-mod
		sc[i] = (i + 7) & 7     // simple neutral initial ring neighbor
		su[i] = i & 1           // half molten, half crystal_susp2
		swt[i] = 4
		shunger[i] = 0
		scarr[i] = 0
		scsusp[i] = 0
		scalm[i] = 0
		sprev_out[i] = 0
		for br := u32(0); br < 3; br += 1 { sctx_o[i][br] = so[i]; sctx_m[i][br] = 0; sctx_p[i][br] = 0 }
		for k := u32(0); k < 8; k += 1 { shist_out[i][k] = 0 }
	}

	wv_signal := true
	wv_ticks_left: u32 = 0
	correct_all: u32 = 0; correct_post: u32 = 0
	echo_frozen: u32 = 0; docks_made: u32 = 0; docks_vetoed: u32 = 0; morphs_made: u32 = 0; work_ops: u32 = 0
	xp_raw: u32 = 0

	for t := u32(0); t < task.ticks; t += 1 {
		x_raw := (pr_lcg(&rng) >> 16) & 15
		ctx3 := (pr_lcg(&rng) >> 16) & 3
		if ctx3 == 3 { ctx3 = t & 1 }

		y_true: u32 = 0
		if task.habitat == 0 { y_true = pr_eval_base4(env_law0 if t < 48 else env_law1, x_raw, xp_raw) }
		else if task.habitat == 1 { y_true = pr_eval_base4(env_law0 if (t < 48 || t >= 88) else env_law1, x_raw, xp_raw) }
		else if task.habitat == 2 { y_true = pr_eval_base4(env_law0 if t < 48 else env_law1, x_raw, xp_raw) }
		else if task.habitat == 3 { y_true = pr_eval_base4(ctx_laws[ctx3], x_raw, xp_raw) }
		else if task.habitat == 4 { y_true = pr_eval_base4(env_law0, x_raw, xp_raw) if t < 48 else pr_exec_nemesis(ood_code, x_raw, xp_raw) }
		else if task.habitat == 5 { y_true = (pr_lcg(&rng) >> 16) & 7 }
		else if task.habitat == 6 { y_true = pr_eval_base4(env_law0 if t < 56 else env_law1, x_raw, xp_raw) }
		else { y_true = pr_eval_base4(par_l0 if (t & 1) == 0 else par_l1, x_raw, xp_raw) }

		slot_t := t & 7
		env_true_hist[slot_t] = y_true

		// 1. Live forward pass of all 8 blank slabs (two-pass so docked partners c_i feed into downstream slabs!)
		cur_out: [8]u32
		for i := u32(0); i < 8; i += 1 {
			oi := so[i]; pi := sp[i]; mi := sm[i]
			if su[i] == 2 {
				br := ctx3
				oi = sctx_o[i][br]; pi = sctx_p[i][br]; mi = sctx_m[i][br]
			} else if su[i] == 3 {
				br := t & 1
				oi = sctx_o[i][br]; pi = sctx_p[i][br]; mi = sctx_m[i][br]
			}
			pv := sprev_out[sc[i]]
			cur_out[i] = pr_eval_slab(oi, pi, mi, x_raw, xp_raw, pv, scarr[i], &work_ops)
		}
		// Second micro-pass for docked cascades (p == 2 consumes live docked partner cur_out[sc[i]]!)
		votes: [8]u32
		for i := u32(0); i < 8; i += 1 {
			oi := so[i]; pi := sp[i]; mi := sm[i]
			if su[i] == 2 {
				br := ctx3; oi = sctx_o[i][br]; pi = sctx_p[i][br]; mi = sctx_m[i][br]
			} else if su[i] == 3 {
				br := t & 1; oi = sctx_o[i][br]; pi = sctx_p[i][br]; mi = sctx_m[i][br]
			}
			pred := cur_out[i]
			if pi == 2 {
				pred = pr_eval_slab(oi, pi, mi, x_raw, xp_raw, cur_out[sc[i]], scarr[i], &work_ops)
			}
			shist_out[i][slot_t] = pred
			sprev_out[i] = pred
			w := u32(4) if aid == 0 else swt[i]
			votes[pred] += w
		}

		y_pred: u32 = 0; best_v: u32 = 0
		for v := u32(0); v < 8; v += 1 { if votes[v] > best_v { best_v = votes[v]; y_pred = v } }
		if y_pred == y_true {
			correct_all += 1
			if t >= 48 { correct_post += 1 }
		}

		// 2. Observed feedback
		y_obs := y_true
		if task.habitat == 2 && t >= 4 { y_obs = env_true_hist[(t - 4) & 7] }
		else if task.habitat == 6 {
			if t >= 32 && t < 80 { y_obs = env_true_hist[(t - 2) & 7] } else if t >= 80 { y_obs = env_true_hist[(t - 4) & 7] }
		}
		if task.habitat == 1 && t >= 32 && t < 64 {
			if t == 32 || ((pr_lcg(&rng) >> 16) & 3) == 0 { y_obs = y_obs ~ 7 }
		}
		if task.noise_id == 1 && task.habitat != 5 {
			if ((pr_lcg(&rng) >> 16) & 255) < 51 { y_obs = 0 }
		}
		hx[slot_t] = x_raw; hxp[slot_t] = xp_raw; hy[slot_t] = y_obs; hctx[slot_t] = ctx3
		s16 := t & 15
		rx16[s16] = x_raw; rxp16[s16] = xp_raw; ry16[s16] = y_obs

		// Mother's physics: Walshveil entropy quiescence gate (stops Echo Arena thrashing on H5 white noise!)
		if t >= 15 {
			if wv_ticks_left == 0 {
				wv_signal = pr_raw_walsh_fast(&rx16, &rxp16, &ry16, t, &work_ops)
				wv_ticks_left = 3
			} else { wv_ticks_left -= 1 }
		}

		// 3. Per-slab honest scoring, hunger update & developmental reorganization!
		for i := u32(0); i < 8; i += 1 {
			lag := pr_lag_val(sr[i])
			eff_lag := lag if t >= lag else 0
			eval_slot := (t - eff_lag) & 7
			ex := hx[eval_slot]; exp := hxp[eval_slot]; ec := hctx[eval_slot]
			oi := so[i]; pi := sp[i]; mi := sm[i]
			if su[i] == 2 {
				oi = sctx_o[i][ec]; pi = sctx_p[i][ec]; mi = sctx_m[i][ec]
			} else if su[i] == 3 {
				br := (t - eff_lag) & 1; oi = sctx_o[i][br]; pi = sctx_p[i][br]; mi = sctx_m[i][br]
			}
			pv := shist_out[sc[i]][eval_slot]
			got := pr_eval_slab(oi, pi, mi, ex, exp, pv, scarr[i], &work_ops)
			ok_i := (got == y_obs)
			shunger[i] = ((shunger[i] << 1) | (u32(0) if ok_i else u32(1))) & 0xFF
			if ok_i {
				scarr[i] = (scarr[i] + 1) & 1
				scsusp[i] = 0
				scalm[i] += 1
				if aid >= 1 && swt[i] < 16 { swt[i] += 2 }
				continue
			}

			// Slab missed!
			scalm[i] = 0
			if aid >= 1 && swt[i] > 1 { swt[i] -= 1 }
			if aid <= 1 { continue } // A0_STATIC & A1_ADAPTIVE cannot dock or morph!

			// Crystal suspicion gate (u_i == 1 waits 2 consecutive misses before morphing/docking)
			if su[i] == 1 {
				scsusp[i] += 1
				if scsusp[i] < 2 { continue }
				scsusp[i] = 0
			}
			if !wv_signal && t >= 16 { continue } // Quiescence under H5 white noise!

			// A2_RELATIONAL & A4_FULL_DEV: Shadow-Verified Edge-Affinity Docking!
			//   APORIA Delta(B|A) + warper-lab commuting check PROPOSES partner `best_b`,
			//   then MEMBRANA Echo Arena verifies on the 4-tick history BEFORE committing the dock!
			if (aid == 2 || aid == 4) && t >= 4 {
				hung_cnt := pr_pop8(shunger[i])
				if hung_cnt >= 3 {
					best_b := i; best_delta: u32 = 0
					for b := u32(0); b < 8; b += 1 {
						if b == i { continue }
						delta := pr_pop8(shunger[i] & (~shunger[b]))
						if delta > best_delta {
							if pr_warper_dock_legal(i, b, sp[i], so[b], sm[i]) {
								best_delta = delta; best_b = b
							} else {
								docks_vetoed += 1
							}
						}
					}
					if best_b != i && best_delta >= 2 {
						// Shadow-score incumbent vs docked partner (with partner's lag!)
						inc_d: u32 = 0; dock_d: u32 = 0; mirror_d: u32 = 0
						dl_b := pr_lag_val(sr[best_b])
						for k := u32(0); k < 4; k += 1 {
							if t >= k + eff_lag {
								es := (t - k - eff_lag) & 7
								if pr_eval_slab(so[i], sp[i], sm[i], hx[es], hxp[es], shist_out[sc[i]][es], scarr[i], &work_ops) == hy[(t - k) & 7] { inc_d += 1 }
							}
							if t >= k + dl_b {
								esb := (t - k - dl_b) & 7
								if pr_eval_slab(so[i], 2, sm[i], hx[esb], hxp[esb], shist_out[best_b][esb], scarr[i], &work_ops) == hy[(t - k) & 7] { dock_d += 1 }
								if shist_out[best_b][esb] == hy[(t - k) & 7] { mirror_d += 1 }
							}
						}
						if dock_d > inc_d && dock_d >= 3 {
							sc[i] = best_b; sr[i] = sr[best_b]; sp[i] = 2
							docks_made += 1; echo_frozen += 1
							continue
						} else if aid == 2 && mirror_d > inc_d && mirror_d >= 3 {
							// Relational relay dock: adopt partner's verified lag & couple directly!
							sc[i] = best_b; sr[i] = sr[best_b]
							docks_made += 1
						}
					}
				}
			}

			if aid == 2 { continue } // A2_RELATIONAL cannot morph internal bricks!

			// A5_RANDOM_DEV_CONTROL: Blind random genome mutation (matched frequency, NO shadow scoring!)
			if aid == 5 {
				so[i] = (pr_lcg(&rng) >> 16) & 7
				sr[i] = (pr_lcg(&rng) >> 16) & 3; if sr[i] == 3 { sr[i] = 0 }
				sp[i] = (pr_lcg(&rng) >> 16) & 3
				sm[i] = (pr_lcg(&rng) >> 16) & 3
				sc[i] = (pr_lcg(&rng) >> 16) & 7
				morphs_made += 1
				continue
			}

			// A3_MORPHOGENIC & A4_FULL_DEV: Disposable L2 Echo Arena!
			if t < 4 { continue }
			inc_sc: u32 = 0
			for k := u32(0); k < 4; k += 1 {
				if t < k + eff_lag { break }
				es := (t - k - eff_lag) & 7
				if pr_eval_slab(so[i], sp[i], sm[i], hx[es], hxp[es], shist_out[sc[i]][es], scarr[i], &work_ops) == hy[(t - k) & 7] {
					inc_sc += 1
				}
			}

			best_sc := inc_sc
			bo := so[i]; br_lag := sr[i]; bp := sp[i]; bm := sm[i]; bu := su[i]
			// Echo Arena Pass 1: Elementary bricks x lag taps {0, 2, 4} x projections (ALL slabs can acquire lag!)
			for tri := u32(0); tri < 24; tri += 1 {
				co := (tri + i) & 7
				cr := (tri >> 3) // 0, 1, 2 -> lag 0, 2, 4!
				cp := u32(0)
				if aid == 4 && (tri & 1) == 1 { cp = 2 } // A4 also explores docked partner cascades!
				cm := u32(0)
				dl := pr_lag_val(cr)
				if t < dl + 3 { continue }
				sc4: u32 = 0
				for k := u32(0); k < 4; k += 1 {
					es := (t - k - dl) & 7
					if pr_eval_slab(co, cp, cm, hx[es], hxp[es], shist_out[sc[i]][es], scarr[i], &work_ops) == hy[(t - k) & 7] {
						sc4 += 1
					}
				}
				if sc4 > best_sc {
					best_sc = sc4; bo = co; br_lag = cr; bp = cp; bm = cm; bu = su[i] & 1
					if best_sc == 4 { break }
				}
			}

			// Echo Arena Pass 2 (A4_FULL_DEV & A3_MORPHOGENIC): Contextual / Parity Morphing (u=2 ctx3, u=3 t&1)
			// Only if flat bricks couldn't explain all 4 ticks (best_sc < 4) and t >= 7!
			if best_sc < 4 && t >= 7 && (i == 2 || i == 3 || i == 6 || i == 7) {
				pm_try := u32(2) if (i & 1) == 0 else u32(3)
				nb_b := u32(3) if pm_try == 2 else u32(2)
				tot_c: u32 = 0
				to_arr := [3]u32{0, 0, 0}; tp_arr := [3]u32{0, 0, 0}; tm_arr := [3]u32{0, 0, 0}
				for b_idx := u32(0); b_idx < nb_b; b_idx += 1 {
					b_best: u32 = 0; b_o: u32 = 0; b_p: u32 = 0; b_m: u32 = 0
					// Test the 4 core elementary Lego bricks {id(7), comp(5), xor(1), sqr(4)} per branch
					cand_o := [4]u32{7, 5, 1, 4}
					for ci := u32(0); ci < 4; ci += 1 {
						co := cand_o[ci]
						cp := u32(0)
						if co == 1 { cp = 0 } // a ^ b where b = xp_raw & 7
						sc_b: u32 = 0
						for k := u32(0); k < 8; k += 1 {
							tk := t - k
							bk := hctx[tk & 7] if pm_try == 2 else (tk & 1)
							if bk == b_idx {
								if pr_eval_slab(co, cp, 0, hx[tk & 7], hxp[tk & 7], 0, 0, &work_ops) == hy[tk & 7] { sc_b += 1 }
							}
						}
						if sc_b > b_best { b_best = sc_b; b_o = co; b_p = cp; b_m = 0 }
					}
					tot_c += b_best; to_arr[b_idx] = b_o; tp_arr[b_idx] = b_p; tm_arr[b_idx] = b_m
				}
				diff_br := (to_arr[0] != to_arr[1]) || (pm_try == 2 && to_arr[1] != to_arr[2])
				if diff_br && tot_c >= 6 {
					su[i] = pm_try
					sctx_o[i] = to_arr; sctx_p[i] = tp_arr; sctx_m[i] = tm_arr
					sr[i] = 0
					echo_frozen += 1; morphs_made += 1
					continue
				}
			}

			// Echo Arena Pass 3 (A4_FULL_DEV only): Exhaustive 2-Stage Docked Compound Search!
			// Evaluates ACTUAL live pr_eval_slab with docked partner output shist_out[sc[i]][es] (100% shadow==live parity!)
			if aid == 4 && best_sc < 3 && (i == 4 || i == 5) {
				for o1 := u32(0); o1 < 4; o1 += 1 {
					for p1 := u32(0); p1 < 4; p1 += 1 {
						for m1 := u32(0); m1 < 4; m1 += 1 {
							if p1 == 2 && !pr_warper_dock_legal(i, sc[i], p1, so[sc[i]], m1) { continue }
							sc4: u32 = 0
							for k := u32(0); k < 4; k += 1 {
								es := (t - k - eff_lag) & 7
								if pr_eval_slab(o1, p1, m1, hx[es], hxp[es], shist_out[sc[i]][es], scarr[i], &work_ops) == hy[(t - k) & 7] {
									sc4 += 1
								}
							}
							if sc4 > best_sc {
								best_sc = sc4; bo = o1; br_lag = sr[i]; bp = p1; bm = m1; bu = 0
								if best_sc == 4 { break }
							}
						}
						if best_sc == 4 { break }
					}
					if best_sc == 4 { break }
				}
			}

			// Freeze winning Echo Arena blueprint into live slab ONLY if strictly better than incumbent!
			if best_sc > inc_sc && best_sc >= 3 {
				so[i] = bo; sr[i] = br_lag; sp[i] = bp; sm[i] = bm; su[i] = bu
				if aid == 4 && bp == 2 && !pr_warper_dock_legal(i, sc[i], bp, so[sc[i]], bm) {
					docks_vetoed += 1
					sp[i] = 0
				}
				echo_frozen += 1
				morphs_made += 1
			}
		}
		xp_raw = x_raw
	}

	dig: u32 = 0x811C_9DC5
	for i := u32(0); i < 8; i += 1 {
		dig = (dig ~ (so[i] | (sr[i] << 4) | (sp[i] << 8) | (sm[i] << 12) | (sc[i] << 16) | (su[i] << 20))) * 0x0100_0193
	}
	dig = (dig ~ (correct_all | (echo_frozen << 16))) * 0x0100_0193
	return Pr_Result_32{
		correct_all  = correct_all,
		correct_post = correct_post,
		echo_frozen  = echo_frozen,
		docks_made   = docks_made,
		docks_vetoed = docks_vetoed,
		morphs_made  = morphs_made,
		work_ops     = work_ops,
		state_digest = dig,
	}
}

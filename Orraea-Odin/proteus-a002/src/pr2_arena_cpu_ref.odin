package proteus_a002

// ============================================================================
// PROTEUS-A002 · Law-Guided Spaghetti Crucible (CPU Reference Twin of Vulkan)
//   Exact integer implementation of all 10 developmental/architectural genes:
//     - Topology (FLAT8, STAR, OUROBOROS_Y, MITOSIS STAR->Y, FANO_CYCLIC_21)
//     - Adjudication Court (Unsigned Linear, QST-V3 Signed, Soft-Court Quad/Asym)
//     - Out-of-Sample Airlock (0, 1, 2 tick L2 airlock)
//     - Viscosity / Hysteresis (Susp2, Boyer-Moore, Adaptive mu, Asym Twin 1/4)
//     - Spectral Quiescence (A001 t16/9, Early8/9, Two-Speed Lazy 10, Strict 11)
//     - Relational Docking (Off, A001 4t, Diff-First 6t, Dual-Verify Commute)
//     - Evidence Prior (Neutral 4, Frugal 2, Confident Boost 10)
//     - Elementary Bricks (BRK0 exact A001, BRK1 +post, BRK2 +post+const)
//     - Echo Window (4t, 6t, Adaptive 4/8t)
//     - Slab Scope (A001 slots, 100% Symmetric, Twin Complement)
//   Pure integer, zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

@(private)
pr2_lcg :: proc(s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

@(private)
pr2_pop8 :: #force_inline proc(x: u32) -> u32 {
	v := x & 0xFF
	v -= (v >> 1) & 0x55
	v = (v & 0x33) + ((v >> 2) & 0x33)
	return (v + (v >> 4)) & 0x0F
}

@(private)
pr2_eval_base4 :: proc(lid, x_raw, xp_raw: u32) -> u32 {
	x := i32(x_raw) - 8
	if lid == 0 { return x_raw & 7 }
	if lid == 1 { return (7 - (x_raw & 7)) & 7 }
	if lid == 2 { return (x_raw ~ xp_raw) & 7 }
	if lid == 3 { return ((u32(x * x) >> 2) + (xp_raw & 3)) & 7 }
	return 0
}

@(private)
pr2_exec_nemesis :: proc(code, x_raw, xp_raw: u32) -> u32 {
	op1 := (code >> 4) & 3; arg1 := (code >> 2) & 3; op2 := code & 3
	rhs1: u32 = 0
	if arg1 == 0 { rhs1 = xp_raw & 7 } else if arg1 == 1 { rhs1 = (xp_raw >> 1) & 7 } else if arg1 == 2 { rhs1 = 3 } else { rhs1 = 5 }
	r := x_raw & 7
	if op1 == 0 { r = (r + rhs1) & 7 } else if op1 == 1 { r = (r ~ rhs1) & 7 } else if op1 == 2 { r = (r + 8 - rhs1) & 7 } else { r = ((r >> 1) + rhs1) & 7 }
	if op2 == 0 { r = (r + 1) & 7 } else if op2 == 1 { r = (r ~ 5) & 7 } else if op2 == 2 { r = (7 - r) & 7 } else { r = (r + (xp_raw & 3)) & 7 }
	return r
}

@(private)
pr2_warper_dock_legal :: proc(a, b, p_a, o_b, m_a: u32) -> bool {
	if a == b { return false }
	if p_a == 3 && o_b == 1 && m_a == 0 { return false }
	return true
}

@(private)
pr2_fano_neighbor :: #force_inline proc(a, b: u32) -> bool {
	d := (b + 8 - a) & 7
	return d == 1 || d == 2 || d == 4
}

@(private)
pr2_eval_slab :: proc(o, p, m, x_raw, xp_raw, partner_v, carry: u32, ops: ^u32) -> u32 {
	ops^ += 1
	a := x_raw & 7
	b := xp_raw & 7
	if p == 1 { b = (xp_raw >> 1) & 7 }
	else if p == 2 { b = partner_v & 7 }
	else if p == 3 { b = (x_raw ~ xp_raw) & 7 }
	else if p == 4 { b = 3 }
	else if p == 5 { b = 5 }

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
		r = (a + b + (carry & 1)) & 7
	} else {
		if p == 1 { r = 3 } else if p == 3 { r = 5 } else { r = a }
	}

	if m == 1 { r = (r + 1) & 7 }
	else if m == 2 { r = (r ~ 5) & 7 }
	else if m == 3 { r = (7 - r) & 7 }
	else if m == 4 { r = (r + (xp_raw & 3)) & 7 }
	else if m == 5 { r = (r ~ 3) & 7 }
	return r
}

@(private)
pr2_lag_val :: #force_inline proc(ri: u32) -> u32 {
	if ri == 1 { return 2 }
	if ri == 2 { return 4 }
	return 0
}

@(private)
pr2_raw_walsh_peak :: proc(rx16, rxp16, ry16: ^[16]u32, t, win_len: u32, ops: ^u32) -> i32 {
	lags := [4]u32{0, 1, 2, 4}
	best: i32 = 0
	for li := u32(0); li < 4; li += 1 {
		d := lags[li]
		if d >= win_len { continue }
		for b := u32(0); b < 3; b += 1 {
			c1: i32 = 0; c2: i32 = 0
			for k := u32(0); k + d < win_len; k += 1 {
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
pr2_slab_vote_wt :: #force_inline proc(court: u32, sev: i32) -> u32 {
	if court == 0 {
		return u32(sev) if sev > 1 else 1
	}
	if sev <= 0 { return 0 }
	u := u32(sev)
	if court == 1 { return u }
	return ((u * u) >> 2) + 1
}

pr2_run_episode_cpu :: proc(task: Pr2_Task_32) -> Pr2_Result_32 {
	rng := task.seed ~ 0x9E37_79B9
	if rng == 0 { rng = 0x1234_5678 }
	mode := task.mode_flags
	g := pr2_unpack_genome(task.genome_bits)
	if mode == PR2_MODE_A001_A4 {
		g = Pr2_Genome{topo = 0, court = 0, airlock = 0, hyst = 0, walsh = 0, dock = 1, prior = 0, brick = 0, echo_win = 0, scope = 0}
	}

	env_law0 := (pr2_lcg(&rng) >> 16) & 3
	env_law1 := (env_law0 + 1 + ((pr2_lcg(&rng) >> 16) & 1)) & 3
	env_law2 := (env_law1 + 1) & 3
	ood_code := (pr2_lcg(&rng) >> 16) & 63
	ctx_laws := [3]u32{env_law0, env_law1, env_law2}
	par_l0 := env_law0; par_l1 := env_law1

	hx, hxp, hy, hctx, env_true_hist: [16]u32
	rx16, rxp16, ry16: [16]u32

	so, sr, sp, sm, sc, su: [8]u32
	sev: [8]i32
	shunger, scarr, scsusp, scalm, sprev_out: [8]u32
	// Out-of-sample L2 airlock registers per slab (Conjecture #3!)
	sair_act, sair_o, sair_r, sair_p, sair_m, sair_u, sair_age, sair_hits, sair_lhits: [8]u32
	sctx_o, sctx_m, sctx_p: [8][3]u32
	shist_out: [8][16]u32

	for i := u32(0); i < 8; i += 1 {
		so[i] = i & 7
		sr[i] = 0
		sp[i] = 0
		sm[i] = 0
		sc[i] = (i + 7) & 7
		if g.topo == 2 || g.topo == 3 || g.hyst == 3 || g.scope == 2 {
			// Clean Twin A (0..3 molten) vs Twin B (4..7 crystal) split
			su[i] = 0 if i < 4 else 1
		} else {
			su[i] = i & 1
		}
		sev[i] = 4
		shunger[i] = 0; scarr[i] = 0; scsusp[i] = 0; scalm[i] = 0; sprev_out[i] = 0
		sair_act[i] = 0; sair_o[i] = 0; sair_r[i] = 0; sair_p[i] = 0; sair_m[i] = 0; sair_u[i] = 0
		sair_age[i] = 0; sair_hits[i] = 0; sair_lhits[i] = 0
		for br := u32(0); br < 3; br += 1 { sctx_o[i][br] = so[i]; sctx_m[i][br] = 0; sctx_p[i][br] = 0 }
		for k := u32(0); k < 16; k += 1 { shist_out[i][k] = 0 }
	}

	wv_signal := true
	wv_peak: i32 = 16
	wv_ticks_left: u32 = 0
	wv_confirm: u32 = 1
	mitosis_done := false
	org_hit_mask: u32 = 0
	correct_all: u32 = 0; correct_post: u32 = 0
	echo_frozen: u32 = 0; docks_made: u32 = 0; docks_vetoed: u32 = 0; morphs_made: u32 = 0; work_ops: u32 = 0
	xp_raw: u32 = 0

	// Long-horizon epoch counters (no `/` or `%`!)
	ep3_64: u32 = 0

	for t := u32(0); t < task.ticks; t += 1 {
		if t > 0 && (t & 63) == 0 {
			ep3_64 += 1
			if ep3_64 == 3 { ep3_64 = 0 }
		}
		phase := t & 127
		epoch := t >> 7

		x_raw := (pr2_lcg(&rng) >> 16) & 15
		ctx3 := (pr2_lcg(&rng) >> 16) & 3
		if ctx3 == 3 { ctx3 = t & 1 }

		y_true: u32 = 0
		if task.habitat == 0 {
			if epoch == 0 {
				y_true = pr2_eval_base4(env_law0 if t < 48 else env_law1, x_raw, xp_raw)
			} else {
				y_true = pr2_eval_base4(ctx_laws[ep3_64], x_raw, xp_raw)
			}
		} else if task.habitat == 1 {
			y_true = pr2_eval_base4(env_law0 if (phase < 48 || phase >= 88) else env_law1, x_raw, xp_raw)
		} else if task.habitat == 2 {
			if epoch == 0 {
				y_true = pr2_eval_base4(env_law0 if t < 48 else env_law1, x_raw, xp_raw)
			} else {
				y_true = pr2_eval_base4(env_law0 if phase < 64 else env_law1, x_raw, xp_raw)
			}
		} else if task.habitat == 3 {
			cidx := ctx3
			if t >= 512 {
				cidx += 1
				if cidx == 3 { cidx = 0 }
			}
			y_true = pr2_eval_base4(ctx_laws[cidx], x_raw, xp_raw)
		} else if task.habitat == 4 {
			if epoch == 0 {
				y_true = pr2_eval_base4(env_law0, x_raw, xp_raw) if t < 48 else pr2_exec_nemesis(ood_code, x_raw, xp_raw)
			} else {
				oc := (ood_code + epoch * 13) & 63
				y_true = pr2_exec_nemesis(oc, x_raw, xp_raw)
			}
		} else if task.habitat == 5 {
			y_true = (pr2_lcg(&rng) >> 16) & 7
		} else if task.habitat == 6 {
			y_true = pr2_eval_base4(env_law0 if phase < 56 else env_law1, x_raw, xp_raw)
		} else {
			sw := (t & 1) ~ ((t >> 9) & 1)
			y_true = pr2_eval_base4(par_l0 if sw == 0 else par_l1, x_raw, xp_raw)
		}

		slot_t := t & 15
		env_true_hist[slot_t] = y_true

		// 1. Live forward pass of all 8 blank slabs
		cur_out: [8]u32
		for i := u32(0); i < 8; i += 1 {
			oi := so[i]; pi := sp[i]; mi := sm[i]
			if su[i] == 2 {
				oi = sctx_o[i][ctx3]; pi = sctx_p[i][ctx3]; mi = sctx_m[i][ctx3]
			} else if su[i] == 3 {
				br := t & 1; oi = sctx_o[i][br]; pi = sctx_p[i][br]; mi = sctx_m[i][br]
			}
			cur_out[i] = pr2_eval_slab(oi, pi, mi, x_raw, xp_raw, sprev_out[sc[i]], scarr[i], &work_ops)
		}

		// Determine active topology (handling Conjecture #1 Mitosis STAR -> OUROBOROS_Y!)
		eff_topo := g.topo
		if g.topo == 3 {
			eff_topo = 2 if mitosis_done else 1
		}

		// Find Star Hub leader if STAR mode active
		star_leader: u32 = 0
		if eff_topo == 1 {
			best_ev := sev[0]
			for i := u32(1); i < 8; i += 1 {
				if sev[i] > best_ev { best_ev = sev[i]; star_leader = i }
			}
			work_ops += 8
		}

		votes, votes_a, votes_b: [8]u32
		for i := u32(0); i < 8; i += 1 {
			oi := so[i]; pi := sp[i]; mi := sm[i]
			if su[i] == 2 {
				oi = sctx_o[i][ctx3]; pi = sctx_p[i][ctx3]; mi = sctx_m[i][ctx3]
			} else if su[i] == 3 {
				br := t & 1; oi = sctx_o[i][br]; pi = sctx_p[i][br]; mi = sctx_m[i][br]
			}
			pred := cur_out[i]
			if pi == 2 {
				pred = pr2_eval_slab(oi, pi, mi, x_raw, xp_raw, cur_out[sc[i]], scarr[i], &work_ops)
			}
			shist_out[i][slot_t] = pred
			sprev_out[i] = pred

			w := pr2_slab_vote_wt(g.court, sev[i])
			if eff_topo == 1 && i == star_leader && sev[i] >= 12 {
				w += w // Star Hub boost when confident!
			}
			votes[pred] += w
			if i < 4 { votes_a[pred] += w } else { votes_b[pred] += w }
		}

		y_pred: u32 = 0
		if eff_topo == 2 {
			// OUROBOROS_Y Independent Twin Voting (Law 2)!
			ya: u32 = 0; ba: u32 = 0; yb: u32 = 0; bb: u32 = 0
			for v := u32(0); v < 8; v += 1 {
				if votes_a[v] > ba { ba = votes_a[v]; ya = v }
				if votes_b[v] > bb { bb = votes_b[v]; yb = v }
			}
			work_ops += 8
			if ya == yb {
				y_pred = ya
			} else if bb > ba {
				y_pred = yb
			} else if ba > bb {
				y_pred = ya
			} else {
				best_v: u32 = 0
				for v := u32(0); v < 8; v += 1 { if votes[v] > best_v { best_v = votes[v]; y_pred = v } }
			}
		} else {
			best_v: u32 = 0
			for v := u32(0); v < 8; v += 1 { if votes[v] > best_v { best_v = votes[v]; y_pred = v } }
		}

		if y_pred == y_true {
			correct_all += 1
			if t >= 48 { correct_post += 1 }
		}

		// 2. Observed feedback (exact proteus-a001 for t < 128; periodic for T = 1024)
		y_obs := y_true
		if task.habitat == 2 && t >= 4 {
			y_obs = env_true_hist[(t - 4) & 15]
		} else if task.habitat == 6 {
			if phase >= 32 && phase < 80 && t >= 2 {
				y_obs = env_true_hist[(t - 2) & 15]
			} else if phase >= 80 && t >= 4 {
				y_obs = env_true_hist[(t - 4) & 15]
			}
		}
		if task.habitat == 1 && phase >= 32 && phase < 64 {
			if phase == 32 || ((pr2_lcg(&rng) >> 16) & 3) == 0 { y_obs = y_obs ~ 7 }
		}
		if task.noise_id == 1 && task.habitat != 5 {
			if ((pr2_lcg(&rng) >> 16) & 255) < 51 { y_obs = 0 }
		}

		hx[slot_t] = x_raw; hxp[slot_t] = xp_raw; hy[slot_t] = y_obs; hctx[slot_t] = ctx3
		rx16[slot_t] = x_raw; rxp16[slot_t] = xp_raw; ry16[slot_t] = y_obs

		// Rolling observable organism hit mask (against y_obs ONLY — zero ground truth!)
		org_ok := u32(1) if y_pred == y_obs else u32(0)
		org_hit_mask = ((org_hit_mask << 1) | org_ok) & 0xFF
		org_hits := pr2_pop8(org_hit_mask)
		org_errs := 8 - org_hits
		if g.topo == 3 && !mitosis_done && t >= 12 && org_hits >= 6 {
			mitosis_done = true
		}

		// Spectral quiescence gate (Law 6)
		if g.walsh == 0 {
			if t >= 15 {
				if wv_ticks_left == 0 {
					wv_peak = pr2_raw_walsh_peak(&rx16, &rxp16, &ry16, t, 16, &work_ops)
					wv_signal = wv_peak >= 9
					wv_ticks_left = 3
				} else { wv_ticks_left -= 1 }
			}
		} else {
			if t >= 7 && t < 15 {
				if wv_ticks_left == 0 {
					wv_peak = pr2_raw_walsh_peak(&rx16, &rxp16, &ry16, t, 8, &work_ops)
					th8: i32 = 5 if g.walsh == 1 else 6
					wv_signal = wv_peak >= th8
					wv_ticks_left = 3
				} else { wv_ticks_left -= 1 }
			} else if t >= 15 {
				if wv_ticks_left == 0 {
					wv_peak = pr2_raw_walsh_peak(&rx16, &rxp16, &ry16, t, 16, &work_ops)
					th16: i32 = 9 if g.walsh == 1 else (10 if g.walsh == 2 else 11)
					pass_now := wv_peak >= th16
					if g.walsh == 3 {
						if pass_now {
							if wv_confirm < 2 { wv_confirm += 1 }
						} else {
							wv_confirm = 0
						}
						wv_signal = wv_confirm >= 2
					} else {
						wv_signal = pass_now
					}
					wv_ticks_left = 3
				} else { wv_ticks_left -= 1 }
			} else if t < 7 && g.walsh == 3 {
				wv_signal = false // Strict early warmup dormancy on t < 7
			}
		}

		// 3. Per-slab honest scoring, Airlock verification, & developmental reorganization
		for i := u32(0); i < 8; i += 1 {
			lag := pr2_lag_val(sr[i])
			eff_lag := lag if t >= lag else 0
			eval_slot := (t - eff_lag) & 15
			ex := hx[eval_slot]; exp := hxp[eval_slot]; ec := hctx[eval_slot]
			oi := so[i]; pi := sp[i]; mi := sm[i]
			if su[i] == 2 {
				oi = sctx_o[i][ec]; pi = sctx_p[i][ec]; mi = sctx_m[i][ec]
			} else if su[i] == 3 {
				br := (t - eff_lag) & 1; oi = sctx_o[i][br]; pi = sctx_p[i][br]; mi = sctx_m[i][br]
			}
			pv := shist_out[sc[i]][eval_slot]
			got := pr2_eval_slab(oi, pi, mi, ex, exp, pv, scarr[i], &work_ops)
			ok_i := (got == y_obs)

			// Conjecture #3: Out-of-sample L2 Airlock verification BEFORE live commit!
			if g.airlock > 0 && sair_act[i] == 1 {
				alag := pr2_lag_val(sair_r[i])
				ael := alag if t >= alag else 0
				aes := (t - ael) & 15
				agot := pr2_eval_slab(sair_o[i], sair_p[i], sair_m[i], hx[aes], hxp[aes], shist_out[sc[i]][aes], scarr[i], &work_ops)
				if agot == y_obs { sair_hits[i] += 1 }
				if ok_i { sair_lhits[i] += 1 }
				sair_age[i] += 1
				req_age := u32(1) if g.airlock == 1 else u32(2)
				if sair_age[i] >= req_age {
					promote := (sair_hits[i] >= req_age) || (sair_hits[i] > sair_lhits[i])
					if promote {
						so[i] = sair_o[i]; sr[i] = sair_r[i]; sp[i] = sair_p[i]; sm[i] = sair_m[i]; su[i] = sair_u[i]
						if g.prior == 1 { sev[i] = 2 } else if g.prior == 2 && sair_hits[i] >= req_age { sev[i] = 10 }
						echo_frozen += 1; morphs_made += 1
					}
					sair_act[i] = 0
				}
			}

			shunger[i] = ((shunger[i] << 1) | (u32(0) if ok_i else u32(1))) & 0xFF

			// Evidence update (Law 8 & Conjecture #8) — NEVER gated by Walshveil (Law 6 two-speed!)
			if ok_i {
				scarr[i] = (scarr[i] + 1) & 1
				if g.hyst == 0 {
					scsusp[i] = 0
				} else {
					if scsusp[i] > 0 { scsusp[i] -= 1 } // Boyer-Moore decrement!
				}
				scalm[i] += 1
				if g.court == 0 {
					if sev[i] < 16 { sev[i] += 2 }
				} else if g.court == 1 || g.court == 2 {
					sev[i] += 3; if sev[i] > 24 { sev[i] = 24 }
				} else {
					sev[i] += 4; if sev[i] > 32 { sev[i] = 32 }
				}
				continue
			}

			// Slab missed!
			scalm[i] = 0
			if g.court == 0 {
				if sev[i] > 1 { sev[i] -= 1 }
			} else if g.court == 1 {
				sev[i] -= 2; if sev[i] < -8 { sev[i] = -8 }
			} else if g.court == 2 {
				sev[i] -= 3; if sev[i] < -8 { sev[i] = -8 }
			} else {
				sev[i] -= 3; if sev[i] < -12 { sev[i] = -12 }
			}

			if mode == PR2_MODE_A1 { continue }

			// Hysteresis / Crystal Shelter viscosity gate (Conjecture #3)
			need_susp: u32 = 1
			if g.hyst == 0 {
				need_susp = 2 if su[i] == 1 else 1
			} else if g.hyst == 1 {
				need_susp = 3 if su[i] == 1 else 1
			} else if g.hyst == 2 {
				if su[i] == 1 {
					need_susp = 1 if org_errs >= 5 else (4 if org_errs <= 2 else 2)
				}
			} else {
				need_susp = 4 if i >= 4 else 1
			}
			if need_susp > 1 {
				scsusp[i] += 1
				if scsusp[i] < need_susp { continue }
				scsusp[i] = 0
			}

			// Quiescence gate under white noise (H5)
			if g.walsh == 0 {
				if !wv_signal && t >= 16 { continue }
			} else {
				if !wv_signal && t >= 7 { continue }
				if g.walsh == 3 && t < 7 { continue }
			}

			// A5_RANDOM rival
			if mode == PR2_MODE_A5 {
				so[i] = (pr2_lcg(&rng) >> 16) & 7
				sr[i] = (pr2_lcg(&rng) >> 16) & 3; if sr[i] == 3 { sr[i] = 0 }
				sp[i] = (pr2_lcg(&rng) >> 16) & 3
				sm[i] = (pr2_lcg(&rng) >> 16) & 3
				sc[i] = (pr2_lcg(&rng) >> 16) & 7
				morphs_made += 1
				continue
			}

			// Shadow-Verified Edge-Affinity Docking!
			if g.dock > 0 && t >= 4 {
				min_dock_t := u32(12) if (g.dock == 2 || g.dock == 3) else u32(4)
				hung_cnt := pr2_pop8(shunger[i])
				if t >= min_dock_t && hung_cnt >= 3 {
					best_b := i; best_delta: u32 = 0
					for b := u32(0); b < 8; b += 1 {
						if b == i { continue }
						if eff_topo == 4 && !pr2_fano_neighbor(i, b) { continue }
						if (g.dock == 2 || g.dock == 3) && sev[b] < 6 { continue }
						delta := pr2_pop8(shunger[i] & (~shunger[b]))
						if delta > best_delta {
							if pr2_warper_dock_legal(i, b, sp[i], so[b], sm[i]) {
								best_delta = delta; best_b = b
							} else {
								docks_vetoed += 1
							}
						}
					}
					// In STAR mode, also consider hub leader's lag if starving
					if eff_topo == 1 && best_b == i && star_leader != i && sev[star_leader] >= 8 {
						best_b = star_leader; best_delta = 2
					}
					if best_b != i && best_delta >= 2 {
						dwin := u32(6) if g.dock == 2 else u32(4)
						dreq := u32(4) if g.dock == 2 else u32(3)
						inc_d: u32 = 0; dock_d: u32 = 0; relay_d: u32 = 0
						dl_b := pr2_lag_val(sr[best_b])
						for k := u32(0); k < dwin; k += 1 {
							if t >= k + eff_lag {
								es := (t - k - eff_lag) & 15
								if pr2_eval_slab(so[i], sp[i], sm[i], hx[es], hxp[es], shist_out[sc[i]][es], scarr[i], &work_ops) == hy[(t - k) & 15] { inc_d += 1 }
							}
							if t >= k + dl_b {
								esb := (t - k - dl_b) & 15
								if pr2_eval_slab(so[i], 2, sm[i], hx[esb], hxp[esb], shist_out[best_b][esb], scarr[i], &work_ops) == hy[(t - k) & 15] { dock_d += 1 }
								if g.dock == 3 && pr2_eval_slab(so[best_b], sp[best_b], sm[best_b], hx[esb], hxp[esb], shist_out[sc[best_b]][esb], scarr[i], &work_ops) == hy[(t - k) & 15] { relay_d += 1 }
							}
						}
						if dock_d > inc_d && dock_d >= dreq {
							sc[i] = best_b; sr[i] = sr[best_b]; sp[i] = 2
							if g.prior == 1 { sev[i] = 2 }
							docks_made += 1; echo_frozen += 1
							continue
						} else if g.dock == 3 && relay_d > inc_d && relay_d >= dreq {
							// Verified lag/faculty relay from high-competence partner
							sc[i] = best_b; sr[i] = sr[best_b]; so[i] = so[best_b]; sp[i] = sp[best_b]; sm[i] = sm[best_b]
							if g.prior == 1 { sev[i] = 2 }
							docks_made += 1; echo_frozen += 1
							continue
						}
					}
				}
			}

			// Disposable L2 Echo Arena!
			ewin: u32 = 4
			ereq: u32 = 3
			if g.echo_win == 1 { ewin = 6; ereq = 4 }
			else if g.echo_win == 2 {
				if wv_peak >= 13 { ewin = 4; ereq = 3 } else { ewin = 8; ereq = 6 }
			}
			if t < ewin { continue }

			inc_sc: u32 = 0
			for k := u32(0); k < ewin; k += 1 {
				if t < k + eff_lag { break }
				es := (t - k - eff_lag) & 15
				if pr2_eval_slab(so[i], sp[i], sm[i], hx[es], hxp[es], shist_out[sc[i]][es], scarr[i], &work_ops) == hy[(t - k) & 15] {
					inc_sc += 1
				}
			}

			best_sc := inc_sc
			bo := so[i]; br_lag := sr[i]; bp := sp[i]; bm := sm[i]; bu := su[i]
			// Pass 1: Elementary bricks x lag taps {0, 2, 4} x docked cascade
			for tri := u32(0); tri < 24; tri += 1 {
				co := (tri + i) & 7
				cr := tri >> 3
				cp := u32(2) if (g.dock > 0 && (tri & 1) == 1) else u32(0)
				dl := pr2_lag_val(cr)
				if t + 1 < dl + ewin { continue }
				sc_w: u32 = 0
				for k := u32(0); k < ewin; k += 1 {
					es := (t - k - dl) & 15
					if pr2_eval_slab(co, cp, 0, hx[es], hxp[es], shist_out[sc[i]][es], scarr[i], &work_ops) == hy[(t - k) & 15] {
						sc_w += 1
					}
				}
				if sc_w > best_sc {
					best_sc = sc_w; bo = co; br_lag = cr; bp = cp; bm = 0; bu = su[i] & 1
					if best_sc == ewin { break }
				}
			}

			// Pass 2: Contextual / Parity Morphing (u=2 ctx3, u=3 t&1)
			allow_p2 := false
			if g.scope == 0 { allow_p2 = (i == 2 || i == 3 || i == 6 || i == 7) }
			else if g.scope == 1 { allow_p2 = true }
			else { allow_p2 = (i >= 4) }

			if best_sc < ewin && t >= 7 && allow_p2 {
				pm_try := u32(2) if (i & 1) == 0 else u32(3)
				nb_b := u32(3) if pm_try == 2 else u32(2)
				tot_c: u32 = 0
				to_arr := [3]u32{0, 0, 0}; tp_arr := [3]u32{0, 0, 0}; tm_arr := [3]u32{0, 0, 0}
				cand_o := [4]u32{7, 5, 1, 4}
				for b_idx := u32(0); b_idx < nb_b; b_idx += 1 {
					b_best: u32 = 0; b_o: u32 = 0
					for ci := u32(0); ci < 4; ci += 1 {
						co := cand_o[ci]
						sc_b: u32 = 0
						for k := u32(0); k < 8; k += 1 {
							tk := t - k
							bk := hctx[tk & 15] if pm_try == 2 else (tk & 1)
							if bk == b_idx {
								if pr2_eval_slab(co, 0, 0, hx[tk & 15], hxp[tk & 15], 0, 0, &work_ops) == hy[tk & 15] { sc_b += 1 }
							}
						}
						if sc_b > b_best { b_best = sc_b; b_o = co }
					}
					tot_c += b_best; to_arr[b_idx] = b_o
				}
				diff_br := (to_arr[0] != to_arr[1]) || (pm_try == 2 && to_arr[1] != to_arr[2])
				if diff_br && tot_c >= 6 {
					su[i] = pm_try
					sctx_o[i] = to_arr; sctx_p[i] = tp_arr; sctx_m[i] = tm_arr
					sr[i] = 0
					if g.prior == 1 { sev[i] = 2 } else if g.prior == 2 && tot_c >= 7 { sev[i] = 10 }
					echo_frozen += 1; morphs_made += 1
					continue
				}
			}

			// Pass 3: Exhaustive 2-Stage Compound Search (strictly respects brick_mode!)
			allow_p3 := false
			if g.scope == 0 { allow_p3 = (i == 4 || i == 5) }
			else if g.scope == 1 { allow_p3 = true }
			else { allow_p3 = (i < 4) }

			if g.dock > 0 && best_sc < ereq && allow_p3 {
				max_p := u32(6) if g.brick == 2 else u32(4)
				max_m := u32(6) if g.brick >= 1 else u32(4)
				for o1 := u32(0); o1 < 4; o1 += 1 {
					for p1 := u32(0); p1 < max_p; p1 += 1 {
						for m1 := u32(0); m1 < max_m; m1 += 1 {
							if p1 == 2 && !pr2_warper_dock_legal(i, sc[i], p1, so[sc[i]], m1) { continue }
							sc_w: u32 = 0
							for k := u32(0); k < ewin; k += 1 {
								if t < k + eff_lag { break }
								es := (t - k - eff_lag) & 15
								if pr2_eval_slab(o1, p1, m1, hx[es], hxp[es], shist_out[sc[i]][es], scarr[i], &work_ops) == hy[(t - k) & 15] {
									sc_w += 1
								}
							}
							if sc_w > best_sc {
								best_sc = sc_w; bo = o1; br_lag = sr[i]; bp = p1; bm = m1
								bu = (su[i] & 1) if g.scope == 2 else 0
								if best_sc == ewin { break }
							}
						}
						if best_sc == ewin { break }
					}
					if best_sc == ewin { break }
				}
			}

			// Commit or Stage into Out-of-Sample Airlock!
			if best_sc > inc_sc && best_sc >= ereq {
				if g.dock > 0 && bp == 2 && !pr2_warper_dock_legal(i, sc[i], bp, so[sc[i]], bm) {
					docks_vetoed += 1
					bp = 0
				}
				if g.airlock > 0 && best_sc < ewin {
					// Stage non-unanimous Echo candidate into out-of-sample airlock (Conjecture #3)!
					sair_act[i] = 1; sair_o[i] = bo; sair_r[i] = br_lag; sair_p[i] = bp; sair_m[i] = bm; sair_u[i] = bu
					sair_age[i] = 0; sair_hits[i] = 0; sair_lhits[i] = 0
				} else {
					so[i] = bo; sr[i] = br_lag; sp[i] = bp; sm[i] = bm; su[i] = bu
					if g.prior == 1 { sev[i] = 2 } else if g.prior == 2 && best_sc == ewin { sev[i] = 10 }
					echo_frozen += 1
					morphs_made += 1
				}
			}
		}
		xp_raw = x_raw
	}

	dig: u32 = 0x811C_9DC5
	for i := u32(0); i < 8; i += 1 {
		dig = (dig ~ (so[i] | (sr[i] << 4) | (sp[i] << 8) | (sm[i] << 12) | (sc[i] << 16) | (su[i] << 20))) * 0x0100_0193
	}
	dig = (dig ~ (correct_all | (echo_frozen << 16))) * 0x0100_0193
	return Pr2_Result_32{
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

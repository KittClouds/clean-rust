package tsugi_gauntlet_a001

// Pure-integer CPU reference twin of `shaders/tsugi_gauntlet_a001.comp`.
// Zero floats, zero `do`, zero `/` or `%`.
// Compares frozen a002 Storm/Crystal Serpents vs LIQUITSUGI-A003 upgrades,
// LK3-on-Echo vs Echo-on-LK3 swaps, Tubulina-only vs Axon-only vs Swapped vs
// Perpendicular (Tubulina-Ring _|_ Axon-Spokes) transport, and Binocular Eye A003!

@(private)
tg_lcg :: proc(s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

@(private)
tg_pop32 :: proc(x: u32) -> u32 {
	v := x
	v -= (v >> 1) & 0x5555_5555
	v = (v & 0x3333_3333) + ((v >> 2) & 0x3333_3333)
	v = (v + (v >> 4)) & 0x0F0F_0F0F
	return (v * 0x0101_0101) >> 24
}

// Roles: 2=CS, 3=PW, 4=SP, 6=WV, 7=PAL, 8=GW_FAST, 9=GW_CRYS, 10=SYMP
// K0, K2: Storm Serpent roster {6, 8, 9, 2, 4, 7, 3}
// K1, K3..K10: Crystal Serpent roster {6, 9, 2, 10, 7, 3, 8}
// K11: Lean 4-organ Perpendicular Binocular Eye {6(WV), 8(MOLTEN), 9(CRYSTAL), 10(SYMP)} + 3 dormant
@(private)
tg_role :: proc(cid, u: u32) -> u32 {
	if cid == 0 || cid == 2 {
		r := [7]u32{6, 8, 9, 2, 4, 7, 3}
		return r[u]
	}
	if cid == 11 {
		r := [7]u32{6, 8, 9, 10, 2, 7, 0} // 6 active binocular eye organs (no PW; 4-eye core + CS + PAL)
		return r[u]
	}
	r := [7]u32{6, 9, 2, 10, 7, 3, 8}
	return r[u]
}

@(private)
tg_is_mem :: proc(role: u32) -> bool { return role == 8 || role == 9 }
@(private)
tg_is_ctx :: proc(role: u32) -> bool { return role == 4 || role == 10 }

// Transport Wiring Masks:
//   - Standard Ouroboros Y (K0..K5, K8, K9): Ring (Tubulina) + Semantic Chords (Axon)
//   - K6_TUBULINA_ONLY_RING: ONLY sequential helical ring (pred + seam-skip-3), ZERO Axon chords!
//   - K7_AXON_ONLY_CHORDS: ONLY event-driven semantic chords (CS<->PAL, MEM<->CTX, WV->PAL), ZERO ring!
//   - K10_PERP_TUB_X_AXON: Tubulina carries law votes on ring; Axon carries orthogonal lag/partition metadata on chords!
//   - K11_PERP_BINOCULAR_EYE_A003: Orthogonal 6-organ Binocular Iris (WV -> {Molten ⟂ Crystal}, SYMP <-> Twins, CS <-> PAL)
@(private)
tg_in_mask :: proc(cid, u: u32) -> (ring_mask: u32, chord_mask: u32) {
	role := tg_role(cid, u)
	if role == 0 { return 0, 0 }
	pred := u32(6) if u == 0 else (u - 1)
	if cid == 11 {
		// Binocular Iris: WV(0)->Molten(1),Crystal(2); SYMP(3)<->Twins(1,2); CS(4)<->PAL(5); Twins<->CS/PAL
		if u == 1 || u == 2 { chord_mask = (u32(1) << 0) | (u32(1) << 3) | (u32(1) << 4) | (u32(1) << 5) }
		if u == 3 { chord_mask = (u32(1) << 1) | (u32(1) << 2) }
		if u == 4 { chord_mask = (u32(1) << 0) | (u32(1) << 5) }
		if u == 5 { chord_mask = (u32(1) << 0) | (u32(1) << 4) }
		ring_mask = 0
		return
	}

	// Ring (Tubulina helical protofilament track)
	if cid != 7 {
		ring_mask = u32(1) << pred
		if cid == 6 {
			// Tubulina-only adds helical seam-shift-3 shortcut (no semantic chords)
			seam := (u + 4) if u < 3 else (u - 3)
			ring_mask |= u32(1) << seam
		} else if u == 2 {
			ring_mask |= u32(1) | (u32(1) << 1)
		}
	}

	// Semantic Chords (Axon event-driven spike bus)
	if cid != 6 {
		for s := u32(0); s < 7; s += 1 {
			sr := tg_role(cid, s)
			if role == 7 && (sr == 2 || sr == 6) { chord_mask |= u32(1) << s }
			if role == 2 && sr == 7 { chord_mask |= u32(1) << s }
			if tg_is_mem(role) && tg_is_ctx(sr) { chord_mask |= u32(1) << s }
			if tg_is_ctx(role) && tg_is_mem(sr) { chord_mask |= u32(1) << s }
		}
	}
	ring_mask &= ~(u32(1) << u)
	chord_mask &= ~(u32(1) << u)
	return
}

@(private)
tg_eval_base4 :: proc(lid, x_raw, xp_raw: u32) -> u32 {
	x := i32(x_raw) - 8
	if lid == 0 { return x_raw & 7 }
	if lid == 1 { return (7 - (x_raw & 7)) & 7 }
	if lid == 2 { return (x_raw ~ xp_raw) & 7 }
	if lid == 3 { return ((u32(x * x) >> 2) + (xp_raw & 3)) & 7 }
	return 0
}

@(private)
tg_exec_nemesis :: proc(code, x_raw, xp_raw: u32) -> u32 {
	op1 := (code >> 4) & 3; arg1 := (code >> 2) & 3; op2 := code & 3
	rhs1: u32 = 0
	if arg1 == 0 { rhs1 = xp_raw & 7 } else if arg1 == 1 { rhs1 = (xp_raw >> 1) & 7 } else if arg1 == 2 { rhs1 = 3 } else { rhs1 = 5 }
	r := x_raw & 7
	if op1 == 0 { r = (r + rhs1) & 7 } else if op1 == 1 { r = (r ~ rhs1) & 7 } else if op1 == 2 { r = (r + 8 - rhs1) & 7 } else { r = ((r >> 1) + rhs1) & 7 }
	if op2 == 0 { r = (r + 1) & 7 } else if op2 == 1 { r = (r ~ 5) & 7 } else if op2 == 2 { r = (7 - r) & 7 } else { r = (r + (xp_raw & 3)) & 7 }
	return r
}

@(private)
tg_eval_prog :: proc(pid, x_raw, xp_raw: u32, ops: ^u32) -> u32 {
	ops^ += 1
	if pid < 4 { return tg_eval_base4(pid, x_raw, xp_raw) }
	if pid >= 64 { return tg_exec_nemesis(pid - 64, x_raw, xp_raw) }
	if pid >= 16 && pid < 32 {
		c := pid - 16
		return tg_eval_base4((c >> 2) & 3, x_raw, xp_raw) if x_raw >= 8 else tg_eval_base4(c & 3, x_raw, xp_raw)
	}
	return 0
}

@(private)
tg_raw_walsh_fast :: proc(rx16, rxp16, ry16: ^[16]u32, t: u32, ops: ^u32) -> bool {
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
			a1 := -c1 if c1 < 0 else c1
			a2 := -c2 if c2 < 0 else c2
			if a1 > best { best = a1 }
			if a2 > best { best = a2 }
		}
	}
	return best >= 9
}

@(private)
tg_branch_at :: proc(pm, c3, xr, tk: u32) -> u32 {
	if pm == 1 { return c3 }
	if pm == 2 { return 1 if xr >= 8 else 0 }
	if pm == 3 { return tk & 1 }
	return 0
}

tg_run_episode_cpu :: proc(task: Tg_Task_32) -> Tg_Result_32 {
	rng := task.seed ~ 0x9E37_79B9
	if rng == 0 { rng = 0x1234_5678 }
	cid := task.cfg_id

	// Feature flags per config:
	use_a003_lk  := (cid >= 2)                       // LIQUITSUGI-A003: errors_win + exact crystal reset + Boyer-Moore branch hysteresis!
	use_therm    := (cid == 1 || cid >= 2)            // adaptive mu thermostat
	use_echo     := (cid == 0 || cid == 2 || cid == 4 || cid == 5 || cid == 10 || cid == 11)
	echo_on_top  := (cid == 5)                        // K05: Echo lease fires BEFORE LK3 suspicion; K04: LK3 suspicion gates BEFORE Echo!
	tub_on_axon  := (cid == 8)                        // K08: Tubulina motor-gates Axon chords (chords fire only when motor_ready == 1)
	axon_on_tub  := (cid == 9)                        // K09: Axon fires immediately; Tubulina ring follows
	perp_tx      := (cid == 10)                       // K10: Perpendicular transport (Tubulina carries law votes on ring; Axon carries lag/partition on chords!)

	env_law0 := (tg_lcg(&rng) >> 16) & 3
	env_law1 := (env_law0 + 1 + ((tg_lcg(&rng) >> 16) & 1)) & 3
	env_law2 := (env_law1 + 1) & 3
	ood_code := (tg_lcg(&rng) >> 16) & 63
	ctx_laws := [3]u32{env_law0, env_law1, env_law2}
	par_l0 := env_law0; par_l1 := env_law1

	hx, hxp, hy, hctx, env_true_hist: [8]u32
	rx16, rxp16, ry16: [16]u32
	symp_sc: [3][3][4]u32

	n_law, n_lag, n_wt, n_calm, n_shelter, n_pmode, n_fcalm: [7]u32
	n_csusp, n_mu, n_pmiss, n_lease0, n_lease1, n_errwin, n_cand_law, n_motor: [7]u32
	n_ctx, n_bsusp, n_bhits: [7][3]u32

	for u := u32(0); u < 7; u += 1 {
		r := tg_role(cid, u)
		n_wt[u] = 4 if (r == 8 || r == 9) else (0 if r == 0 else 2)
		n_shelter[u] = 99; n_lease0[u] = 99; n_lease1[u] = 99; n_cand_law[u] = 99
		n_motor[u] = 1
	}

	wv_signal := true
	wv_ticks_left: u32 = 0
	correct_all: u32 = 0; correct_post: u32 = 0
	switches: u32 = 0; wv_vetoes: u32 = 0; work_ops: u32 = 0; msg_hops: u32 = 0; perp_syncs: u32 = 0
	xp_raw: u32 = 0

	for t := u32(0); t < task.ticks; t += 1 {
		x_raw := (tg_lcg(&rng) >> 16) & 15
		ctx3 := (tg_lcg(&rng) >> 16) & 3
		if ctx3 == 3 { ctx3 = t & 1 }

		y_true: u32 = 0
		if task.habitat == 0 {
			lid := env_law0 if t < 48 else env_law1
			y_true = tg_eval_base4(lid, x_raw, xp_raw)
		} else if task.habitat == 1 {
			lid := env_law0 if (t < 48 || t >= 88) else env_law1
			y_true = tg_eval_base4(lid, x_raw, xp_raw)
		} else if task.habitat == 2 {
			lid := env_law0 if t < 48 else env_law1
			y_true = tg_eval_base4(lid, x_raw, xp_raw)
		} else if task.habitat == 3 {
			y_true = tg_eval_base4(ctx_laws[ctx3], x_raw, xp_raw)
		} else if task.habitat == 4 {
			if t < 48 { y_true = tg_eval_base4(env_law0, x_raw, xp_raw) } else { y_true = tg_exec_nemesis(ood_code, x_raw, xp_raw) }
		} else if task.habitat == 5 {
			y_true = (tg_lcg(&rng) >> 16) & 7
		} else if task.habitat == 6 {
			lid := env_law0 if t < 56 else env_law1
			y_true = tg_eval_base4(lid, x_raw, xp_raw)
		} else {
			y_true = tg_eval_base4(par_l0 if (t & 1) == 0 else par_l1, x_raw, xp_raw)
		}
		slot_t := t & 7
		env_true_hist[slot_t] = y_true

		// Prediction vote
		votes: [8]u32
		for u := u32(0); u < 7; u += 1 {
			role := tg_role(cid, u)
			if role == 0 { continue }
			br := tg_branch_at(n_pmode[u], ctx3, x_raw, t)
			lid := n_ctx[u][br] if n_pmode[u] > 0 else n_law[u]
			p := tg_eval_prog(lid, x_raw, xp_raw, &work_ops)
			w := n_wt[u]
			if role == 9 { w += 4 } else if role == 8 { w += 2 }
			votes[p] += w
		}
		y_pred: u32 = 0; best_v: u32 = 0
		for v := u32(0); v < 8; v += 1 { if votes[v] > best_v { best_v = votes[v]; y_pred = v } }
		if y_pred == y_true {
			correct_all += 1
			if t >= 48 { correct_post += 1 }
		}

		// Observed feedback
		y_obs := y_true
		if task.habitat == 2 && t >= 4 {
			y_obs = env_true_hist[(t - 4) & 7]
		} else if task.habitat == 6 {
			if t >= 32 && t < 80 { y_obs = env_true_hist[(t - 2) & 7] } else if t >= 80 { y_obs = env_true_hist[(t - 4) & 7] }
		}
		if task.habitat == 1 && t >= 32 && t < 64 {
			if t == 32 || ((tg_lcg(&rng) >> 16) & 3) == 0 { y_obs = y_obs ~ 7 }
		}
		if task.noise_id == 1 && task.habitat != 5 {
			if ((tg_lcg(&rng) >> 16) & 255) < 51 { y_obs = 0 }
		}
		hx[slot_t] = x_raw; hxp[slot_t] = xp_raw; hy[slot_t] = y_obs; hctx[slot_t] = ctx3
		s16 := t & 15
		rx16[s16] = x_raw; rxp16[s16] = xp_raw; ry16[s16] = y_obs

		// Symphonia cumulative rhythm evidence
		if (t & 7) == 7 {
			for pm0 := u32(0); pm0 < 3; pm0 += 1 {
				for br := u32(0); br < 3; br += 1 {
					for lc := u32(0); lc < 4; lc += 1 {
						if symp_sc[pm0][br][lc] > 0 { symp_sc[pm0][br][lc] -= 1 }
					}
				}
			}
		}
		for lc := u32(0); lc < 4; lc += 1 {
			if tg_eval_prog(lc, x_raw, xp_raw, &work_ops) == y_obs {
				b1 := ctx3; b2 := u32(1) if x_raw >= 8 else u32(0); b3 := t & 1
				if symp_sc[0][b1][lc] < 15 { symp_sc[0][b1][lc] += 2 }
				if symp_sc[1][b2][lc] < 15 { symp_sc[1][b2][lc] += 2 }
				if symp_sc[2][b3][lc] < 15 { symp_sc[2][b3][lc] += 2 }
			}
		}

		for u := u32(0); u < 7; u += 1 {
			role := tg_role(cid, u)
			if role == 0 { continue }
			rmask, cmask := tg_in_mask(cid, u)

			// Tubulina-on-Axon (K08): motor must deliver cargo (every 2 ticks) before Axon chords fire!
			if tub_on_axon {
				n_motor[u] ~= 1
				if n_motor[u] == 0 { cmask = 0 }
			}
			inm := rmask | cmask

			best_nb_w: u32 = 0; nb_lag := n_lag[u]; nb_pm := n_pmode[u]
			nb_has := false; nb_u := u
			best_ax_w: u32 = 0; ax_lag := n_lag[u]; ax_pm := n_pmode[u]; ax_u := u; ax_has := false

			for v := u32(0); v < 7; v += 1 {
				if ((inm >> v) & 1) != 0 {
					msg_hops += 1
					if perp_tx {
						// K10 Perpendicular: Ring (Tubulina) carries law weight/state; Chords (Axon) carry orthogonal lag/partition!
						if ((rmask >> v) & 1) != 0 && n_wt[v] > best_nb_w {
							best_nb_w = n_wt[v]; nb_lag = n_lag[v]; nb_pm = n_pmode[v]; nb_u = v; nb_has = true
						}
						if ((cmask >> v) & 1) != 0 && n_wt[v] > best_ax_w {
							best_ax_w = n_wt[v]; ax_lag = n_lag[v]; ax_pm = n_pmode[v]; ax_u = v; ax_has = true
						}
					} else {
						if n_wt[v] > best_nb_w {
							best_nb_w = n_wt[v]; nb_lag = n_lag[v]; nb_pm = n_pmode[v]; nb_u = v; nb_has = true
						}
					}
				}
			}

			// K10 Perpendicular orthogonal metadata sync: Axon chords push lag & partition without overwriting twin's independent law!
			if perp_tx && ax_has {
				if (role == 7 || role == 8 || role == 9) && ax_lag != n_lag[u] && best_ax_w >= n_wt[u] {
					n_lag[u] = ax_lag; perp_syncs += 1
				}
				if tg_is_mem(role) && n_pmode[u] == 0 && ax_pm > 0 {
					n_pmode[u] = ax_pm
					n_ctx[u][0] = n_ctx[ax_u][0]; n_ctx[u][1] = n_ctx[ax_u][1]; n_ctx[u][2] = n_ctx[ax_u][2]
					n_bsusp[u][0] = 0; n_bsusp[u][1] = 0; n_bsusp[u][2] = 0
					n_bhits[u][0] = 2; n_bhits[u][1] = 2; n_bhits[u][2] = 2
					perp_syncs += 1
				}
			}
			// K09 Axon-on-Tubulina: Axon immediate lag push before local tick
			if axon_on_tub && nb_has && best_nb_w >= n_wt[u] && ((cmask >> nb_u) & 1) != 0 {
				if n_lag[u] != nb_lag { n_lag[u] = nb_lag; perp_syncs += 1 }
			}

			eff_lag := n_lag[u] if t >= n_lag[u] else 0
			ex := hx[(t - eff_lag) & 7]; exp := hxp[(t - eff_lag) & 7]; ec := hctx[(t - eff_lag) & 7]
			cur_br := tg_branch_at(n_pmode[u], ec, ex, t - eff_lag)
			cur_lid := n_ctx[u][cur_br] if n_pmode[u] > 0 else n_law[u]

			ok_u := (tg_eval_prog(cur_lid, ex, exp, &work_ops) == y_obs)
			// Instantaneous 32-tick errors_win tracker for LIQUITSUGI-A003!
			n_errwin[u] = (n_errwin[u] << 1) | (u32(0) if ok_u else u32(1))

			if ok_u {
				if use_therm && n_pmiss[u] != 0 {
					n_mu[u] = 16 if n_mu[u] + 5 > 16 else (n_mu[u] + 5)
				}
				n_pmiss[u] = 0; n_csusp[u] = 0
				if n_wt[u] < 15 { n_wt[u] += 2 }
				n_calm[u] += 1
				if use_therm && n_calm[u] >= 4 && n_mu[u] > 0 { n_mu[u] -= 1 }
				if n_pmode[u] > 0 {
					// LIQUITSUGI-A003 exact crystal-confirmation reset vs a002 -1 decay
					if use_a003_lk {
						n_bsusp[u][cur_br] = 0
					} else if n_bsusp[u][cur_br] > 0 {
						n_bsusp[u][cur_br] -= 1
					}
					if n_bhits[u][cur_br] < 15 { n_bhits[u][cur_br] += 1 }
				}
				if n_calm[u] == 4 {
					n_shelter[u] = cur_lid
					if cur_lid != n_lease0[u] { n_lease1[u] = n_lease0[u]; n_lease0[u] = cur_lid }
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

				// K05 Swap B (Echo-on-LK3): check ABA lease IMMEDIATELY before LK3 suspicion gate!
				if echo_on_top && use_echo && n_pmode[u] == 0 && t >= 1 + eff_lag {
					lx := hx[(t - 1 - eff_lag) & 7]; lxp := hxp[(t - 1 - eff_lag) & 7]; ly := hy[(t - 1) & 7]
					if n_lease1[u] < 99 && n_lease1[u] != cur_lid &&
					   tg_eval_prog(n_lease1[u], ex, exp, &work_ops) == y_obs &&
					   tg_eval_prog(n_lease1[u], lx, lxp, &work_ops) == ly {
						tmp := n_lease0[u]; n_lease0[u] = n_lease1[u]; n_lease1[u] = tmp
						n_law[u] = n_lease0[u]; n_csusp[u] = 0; switches += 1
						continue
					}
				}

				// LIQUITSUGI-A003 instantaneous 32-tick noise estimate
				win_err := tg_pop32(n_errwin[u]) if (use_a003_lk && t >= 16) else u32(0)

				// Crystal twin suspicion gate (with A003 adaptive bar: 2 clean / 3 under heavy errors_win!)
				if role == 9 && n_pmode[u] == 0 {
					cbar := u32(3) if (use_a003_lk && win_err >= 8 && n_mu[u] >= 6) else u32(2)
					n_csusp[u] += 1
					if n_csusp[u] < cbar { continue }
					n_csusp[u] = 0
				}

				// Branch suspicion gate (with A003 instantaneous errors_win + mu thermostat!)
				if n_pmode[u] > 0 {
					susp_thr := u32(2) if n_bhits[u][cur_br] >= 2 else u32(1)
					if use_a003_lk {
						if win_err >= 9 && n_bhits[u][cur_br] >= 3 { susp_thr = 3 } else if n_mu[u] < 4 && win_err <= 4 { susp_thr = 1 }
					} else if use_therm && n_mu[u] < 4 {
						susp_thr = 1
					}
					n_bsusp[u][cur_br] += 1
					if n_bsusp[u][cur_br] < susp_thr { continue }
					n_bsusp[u][cur_br] = 0
				}

				// Walshveil noise-wall gate
				if role == 6 {
					if t >= 15 {
						if wv_ticks_left == 0 {
							wv_signal = tg_raw_walsh_fast(&rx16, &rxp16, &ry16, t, &work_ops)
							wv_ticks_left = 3
						} else { wv_ticks_left -= 1 }
					}
					if !wv_signal { wv_vetoes += 1; continue }
				} else if !wv_signal && t >= 16 {
					wv_vetoes += 1; continue
				}

				// K00/K02/K04/K10/K11: ABA Jester Echo lease check (after LK3 gate!)
				if !echo_on_top && use_echo && n_pmode[u] == 0 && t >= 1 + eff_lag {
					lx := hx[(t - 1 - eff_lag) & 7]; lxp := hxp[(t - 1 - eff_lag) & 7]; ly := hy[(t - 1) & 7]
					if n_lease1[u] < 99 && n_lease1[u] != cur_lid &&
					   tg_eval_prog(n_lease1[u], ex, exp, &work_ops) == y_obs &&
					   tg_eval_prog(n_lease1[u], lx, lxp, &work_ops) == ly {
						tmp := n_lease0[u]; n_lease0[u] = n_lease1[u]; n_lease1[u] = tmp
						n_law[u] = n_lease0[u]; switches += 1
						continue
					}
				}

				if role == 2 {
					lags := [3]u32{0, 2, 4}
					bl := n_lag[u]; bs: u32 = 0; blaw := n_law[u]
					for li := u32(0); li < 3; li += 1 {
						d := lags[li]
						if t < d + 3 { continue }
						for c := u32(0); c < 4; c += 1 {
							sc: u32 = 0
							for k := u32(0); k < 4; k += 1 {
								if tg_eval_prog(c, hx[(t - k - d) & 7], hxp[(t - k - d) & 7], &work_ops) == hy[(t - k) & 7] { sc += 1 }
							}
							if sc > bs { bs = sc; bl = d; blaw = c }
						}
					}
					if bs >= 3 { n_lag[u] = bl; n_law[u] = blaw; n_pmode[u] = 0; switches += 1 }
					continue
				}

				if role == 10 {
					best_pm: u32 = 0; best_s: u32 = 0; bls := [3]u32{0, 0, 0}
					for pm := u32(1); pm <= 3; pm += 1 {
						nb_b := u32(3) if pm == 1 else u32(2)
						ts: u32 = 0; tls := [3]u32{0, 0, 0}
						for br := u32(0); br < nb_b; br += 1 {
							bc: u32 = 0; bsc: u32 = 0
							for lc := u32(0); lc < 4; lc += 1 {
								if symp_sc[pm - 1][br][lc] > bsc { bsc = symp_sc[pm - 1][br][lc]; bc = lc }
							}
							ts += bsc; tls[br] = bc
						}
						if pm == 1 && tls[0] == tls[1] && tls[1] == tls[2] { continue }
						if pm > 1 && tls[0] == tls[1] { continue }
						if ts > best_s { best_s = ts; best_pm = pm; bls = tls }
					}
					if best_s >= 14 {
						n_pmode[u] = best_pm; n_ctx[u] = bls
						n_bsusp[u] = {}; n_bhits[u] = {2, 2, 2}; switches += 1
						continue
					}
				}

				if role == 4 && t >= 7 {
					best_pm: u32 = 0; best_s: u32 = 0; bls := [3]u32{0, 0, 0}
					for pm := u32(1); pm <= 3; pm += 1 {
						nb_b := u32(3) if pm == 1 else u32(2)
						ts: u32 = 0; tls := [3]u32{0, 0, 0}
						for br := u32(0); br < nb_b; br += 1 {
							bc: u32 = 0; bsc: u32 = 0
							for lc := u32(0); lc < 4; lc += 1 {
								sc: u32 = 0
								for k := u32(0); k < 8; k += 1 {
									tk := t - k
									if tg_branch_at(pm, hctx[tk & 7], hx[tk & 7], tk) == br {
										if tg_eval_prog(lc, hx[tk & 7], hxp[tk & 7], &work_ops) == hy[tk & 7] { sc += 1 }
									}
								}
								if sc > bsc { bsc = sc; bc = lc }
							}
							ts += bsc; tls[br] = bc
						}
						if pm == 1 && tls[0] == tls[1] && tls[1] == tls[2] { continue }
						if pm > 1 && tls[0] == tls[1] { continue }
						if ts > best_s { best_s = ts; best_pm = pm; bls = tls }
					}
					if best_s >= 6 {
						n_pmode[u] = best_pm; n_ctx[u] = bls
						n_bsusp[u] = {}; n_bhits[u] = {2, 2, 2}; switches += 1
						continue
					}
				}

				// Fast base-4 search
				best_c: u32 = cur_lid; best_sc: u32 = 0; second_sc: u32 = 0
				for lc := u32(0); lc < 4; lc += 1 {
					sc: u32 = 0
					for k := u32(0); k < 4; k += 1 {
						if t < k + eff_lag { break }
						if tg_eval_prog(lc, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { sc += 1 }
					}
					if sc > best_sc { second_sc = best_sc; best_sc = sc; best_c = lc } else if sc > second_sc { second_sc = sc }
				}

				if best_sc >= 3 && (best_sc > second_sc || best_sc == 4) {
					if n_pmode[u] > 0 { n_ctx[u][cur_br] = best_c; n_bhits[u][cur_br] = 1 } else { n_law[u] = best_c }
					switches += 1; continue
				}

				if role == 7 && t >= 4 {
					nb: u32 = 0; nsc: u32 = 0
					for code := u32(0); code < 64; code += 1 {
						sc: u32 = 0
						for k := u32(0); k < 4; k += 1 {
							if tg_eval_prog(64 + code, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { sc += 1 }
						}
						if sc > nsc { nsc = sc; nb = 64 + code }
						if nsc == 4 { break }
					}
					if nsc >= 3 { n_law[u] = nb; n_pmode[u] = 0; switches += 1; continue }
				}

				if role == 3 && t >= 4 {
					pb: u32 = 0; psc: u32 = 0
					for pc := u32(0); pc < 16; pc += 1 {
						sc: u32 = 0
						for k := u32(0); k < 4; k += 1 {
							if tg_eval_prog(16 + pc, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { sc += 1 }
						}
						if sc > psc { psc = sc; pb = 16 + pc }
					}
					if psc >= 3 { n_law[u] = pb; n_pmode[u] = 0; switches += 1; continue }
				}

				if best_sc >= 2 {
					if n_pmode[u] > 0 { n_ctx[u][cur_br] = best_c; n_bhits[u][cur_br] = 1 } else { n_law[u] = best_c }
					switches += 1
				}
			}
		}
		xp_raw = x_raw
	}

	dig: u32 = 0x811C_9DC5
	for u := u32(0); u < 7; u += 1 {
		dig = (dig ~ (n_law[u] | (n_lag[u] << 8) | (n_pmode[u] << 12) | (n_mu[u] << 16))) * 0x0100_0193
	}
	dig = (dig ~ (correct_all | (switches << 16))) * 0x0100_0193
	return Tg_Result_32{
		correct_all  = correct_all,
		correct_post = correct_post,
		switches     = switches,
		wv_vetoes    = wv_vetoes,
		work_ops     = work_ops,
		msg_hops     = msg_hops,
		perp_syncs   = perp_syncs,
		state_digest = dig,
	}
}

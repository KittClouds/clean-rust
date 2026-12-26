package orthogonia_a001

// Pure-integer CPU reference twin of `shaders/orthogonia_a001.comp`.
// Zero floats, zero `do`, zero `/` or `%`.
// Strictly degree-matched (1,792 hops for T0/T1/T2/T6; 1,920 hops for T3/T4/T5/T7!)
// to isolate transport geometry & payload orthogonality from raw edge count!

@(private)
o3_lcg :: proc(s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

@(private)
o3_pop32 :: proc(x: u32) -> u32 {
	v := x
	v -= (v >> 1) & 0x5555_5555
	v = (v & 0x3333_3333) + ((v >> 2) & 0x3333_3333)
	v = (v + (v >> 4)) & 0x0F0F_0F0F
	return (v * 0x0101_0101) >> 24
}

// Roles: 2=CS, 3=PW, 6=WV, 7=PAL, 8=GW_FAST, 9=GW_CRYS, 10=SYMP
@(private)
o3_role :: proc(cid, u: u32) -> u32 {
	if cid == 6 {
		// T6: Lean 6-organ Binocular Eye (WV, Molten, Crystal, SYMP, CS, PAL) — 14 directed edges = 1,792 hops!
		r := [7]u32{6, 8, 9, 10, 2, 7, 0}
		return r[u]
	}
	r := [7]u32{6, 9, 2, 10, 7, 3, 8} // Crystal Serpent A003 roster
	return r[u]
}

@(private)
o3_is_mem :: proc(role: u32) -> bool { return role == 8 || role == 9 }
@(private)
o3_is_ctx :: proc(role: u32) -> bool { return role == 10 }

// Strictly Matched-Hop Topology Masks:
//   1,792-hop group (14 directed edges/tick x 128 ticks = 1,792 hops EXACTLY):
//     T0_RING_ONLY_1792:          each of 7 nodes has 2-in (pred + seam-3) = 14 edges!
//     T1_CHORD_DEG_MATCHED_1792:  ZERO ring pred edges! Pure semantic/cross chords padded to EXACTLY 2-in/node = 14 edges!
//     T2_RANDOM_DEG_MATCHED_1792: Fixed deterministic 2-regular irregular non-ring graph (2-in/node) = 14 edges!
//     T6_PERP_BINOCULAR_K10XK11:  6-organ Binocular Iris with 14 directed edges (ring=6 + perp chords=8) = 1,792 hops!
//   1,920-hop group (15 directed edges/tick x 128 ticks = 1,920 hops EXACTLY):
//     T3_MERGED_OUROBOROS_1920, T4_PERP_TUB_X_AXON_1920, T5_SWAPPED_AXON_X_TUB_1920, T7_SELF_ROTATING_1920
//     ALL FOUR use the EXACT SAME 15-edge Ouroboros Y graph (ring=8 edges, chords=7 edges -> 15 edges = 1,920 hops)!
@(private)
o3_in_mask :: proc(cid, u: u32) -> (ring_mask: u32, chord_mask: u32) {
	role := o3_role(cid, u)
	if role == 0 { return 0, 0 }
	pred := u32(6) if u == 0 else (u - 1)

	if cid == 0 {
		// T0_RING_ONLY_1792: pred + seam-3 (2-in/node = 14 edges)
		seam := (u + 4) if u < 3 else (u - 3)
		ring_mask = (u32(1) << pred) | (u32(1) << seam)
		return
	}
	if cid == 1 {
		// T1_CHORD_DEG_MATCHED_1792: ZERO ring edges (no pred!), EXACTLY 2-in per node = 14 edges!
		// Uses all semantic chords + antipodal non-ring chords (u+2, u+4 mod 7 — never u-1!)
		tbl := [7]u32{
			(u32(1) << 2) | (u32(1) << 4), // 0(WV)  <- CS(2), PAL(4)
			(u32(1) << 3) | (u32(1) << 5), // 1(CRYS)<- SYMP(3), PW(5)
			(u32(1) << 4) | (u32(1) << 6), // 2(CS)  <- PAL(4), FAST(6)
			(u32(1) << 1) | (u32(1) << 6), // 3(SYMP)<- CRYS(1), FAST(6)
			(u32(1) << 0) | (u32(1) << 2), // 4(PAL) <- WV(0), CS(2)
			(u32(1) << 1) | (u32(1) << 3), // 5(PW)  <- CRYS(1), SYMP(3)
			(u32(1) << 3) | (u32(1) << 1), // 6(FAST)<- SYMP(3), CRYS(1)
		}
		chord_mask = tbl[u]
		return
	}
	if cid == 2 {
		// T2_RANDOM_DEG_MATCHED_1792: Fixed pseudorandom 2-in graph (no ring cycle, 14 edges!)
		tbl := [7]u32{
			(u32(1) << 3) | (u32(1) << 5),
			(u32(1) << 4) | (u32(1) << 6),
			(u32(1) << 0) | (u32(1) << 5),
			(u32(1) << 2) | (u32(1) << 6),
			(u32(1) << 1) | (u32(1) << 3),
			(u32(1) << 0) | (u32(1) << 4),
			(u32(1) << 1) | (u32(1) << 2),
		}
		chord_mask = tbl[u]
		return
	}
	if cid == 6 {
		// T6_PERP_BINOCULAR_K10XK11_1792: 6 active nodes (0..5):
		//   Ring (Tubulina law backbone, 6 edges): 0->1->2->3->4->5->0
		//   Orthogonal Chords (Axon metadata, 8 edges): {1,2}<->3 (SYMP), {1,2}<-4(CS), 4<->5(PAL), 5<-0(WV) -> total 14 edges = 1,792 hops!
		p6 := u32(5) if u == 0 else (u - 1)
		ring_mask = u32(1) << p6
		ctbl := [6]u32{
			0,                                           // 0(WV): 0 chords (1 in)
			(u32(1) << 3) | (u32(1) << 4),               // 1(MOLTEN): SYMP(3), CS(4) (3 in)
			(u32(1) << 3) | (u32(1) << 4),               // 2(CRYS):   SYMP(3), CS(4) (3 in)
			(u32(1) << 1),                               // 3(SYMP):   MOLTEN(1) (2 in; gets CRYS(2) via ring!)
			(u32(1) << 5),                               // 4(CS):     PAL(5) (2 in)
			(u32(1) << 0) | (u32(1) << 4),               // 5(PAL):    WV(0), CS(4) (3 in) -- Wait: 5 gets 4 via ring! Use 0 and 1!
		}
		if u == 5 {
			chord_mask = (u32(1) << 0) | (u32(1) << 1)
		} else {
			chord_mask = ctbl[u]
		}
		// Total unique directed edges across u=0..5:
		// u=0: {5} (1)
		// u=1: {0, 3, 4} (3)
		// u=2: {1, 3, 4} (3)
		// u=3: {2, 1} (2)
		// u=4: {3, 5} (2)
		// u=5: {4, 0, 1} (3) -> 1+3+3+2+2+3 = 14 edges = 1,792 hops EXACTLY!
		chord_mask &= ~ring_mask
		return
	}

	// T3, T4, T5, T7: IDENTICAL 15-edge Ouroboros Y (1,920 hops EXACTLY!)
	ring_mask = u32(1) << pred
	if u == 2 { ring_mask |= u32(1) | (u32(1) << 1) }
	for s := u32(0); s < 7; s += 1 {
		sr := o3_role(cid, s)
		if role == 7 && (sr == 2 || sr == 6) { chord_mask |= u32(1) << s }
		if role == 2 && sr == 7 { chord_mask |= u32(1) << s }
		if o3_is_mem(role) && o3_is_ctx(sr) { chord_mask |= u32(1) << s }
		if o3_is_ctx(role) && o3_is_mem(sr) { chord_mask |= u32(1) << s }
	}
	ring_mask &= ~(u32(1) << u)
	chord_mask &= ~(u32(1) << u)
	// Ensure ring and chord masks stay disjoint for clean orthogonal accounting
	chord_mask &= ~ring_mask
	return
}

@(private)
o3_eval_base4 :: proc(lid, x_raw, xp_raw: u32) -> u32 {
	x := i32(x_raw) - 8
	if lid == 0 { return x_raw & 7 }
	if lid == 1 { return (7 - (x_raw & 7)) & 7 }
	if lid == 2 { return (x_raw ~ xp_raw) & 7 }
	if lid == 3 { return ((u32(x * x) >> 2) + (xp_raw & 3)) & 7 }
	return 0
}

@(private)
o3_exec_nemesis :: proc(code, x_raw, xp_raw: u32) -> u32 {
	op1 := (code >> 4) & 3; arg1 := (code >> 2) & 3; op2 := code & 3
	rhs1: u32 = 0
	if arg1 == 0 { rhs1 = xp_raw & 7 } else if arg1 == 1 { rhs1 = (xp_raw >> 1) & 7 } else if arg1 == 2 { rhs1 = 3 } else { rhs1 = 5 }
	r := x_raw & 7
	if op1 == 0 { r = (r + rhs1) & 7 } else if op1 == 1 { r = (r ~ rhs1) & 7 } else if op1 == 2 { r = (r + 8 - rhs1) & 7 } else { r = ((r >> 1) + rhs1) & 7 }
	if op2 == 0 { r = (r + 1) & 7 } else if op2 == 1 { r = (r ~ 5) & 7 } else if op2 == 2 { r = (7 - r) & 7 } else { r = (r + (xp_raw & 3)) & 7 }
	return r
}

@(private)
o3_eval_prog :: proc(pid, x_raw, xp_raw: u32, ops: ^u32) -> u32 {
	ops^ += 1
	if pid < 4 { return o3_eval_base4(pid, x_raw, xp_raw) }
	if pid >= 64 { return o3_exec_nemesis(pid - 64, x_raw, xp_raw) }
	if pid >= 16 && pid < 32 {
		c := pid - 16
		return o3_eval_base4((c >> 2) & 3, x_raw, xp_raw) if x_raw >= 8 else o3_eval_base4(c & 3, x_raw, xp_raw)
	}
	return 0
}

@(private)
o3_raw_walsh_fast :: proc(rx16, rxp16, ry16: ^[16]u32, t: u32, ops: ^u32) -> bool {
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
o3_branch_at :: proc(pm, c3, xr, tk: u32) -> u32 {
	if pm == 1 { return c3 }
	if pm == 2 { return 1 if xr >= 8 else 0 }
	if pm == 3 { return tk & 1 }
	return 0
}

o3_run_episode_cpu :: proc(task: O3_Task_32) -> O3_Result_32 {
	rng := task.seed ~ 0x9E37_79B9
	if rng == 0 { rng = 0x1234_5678 }
	cid := task.cfg_id

	// Orientation mode (for T7_SELF_ROTATING_OPHIDIAN, dynamically rotated from live stall telemetry!):
	//   0 = MERGED (mixed law+meta)
	//   1 = PERP_TUB_LAW_X_AXON_META (Ring=law, Chords=lag/partition)
	//   2 = SWAPPED_AXON_LAW_X_TUB_META (Chords=law, Ring=lag/partition)
	orient: u32 = 0
	if cid == 4 || cid == 6 { orient = 1 } else if cid == 5 { orient = 2 } else if cid == 7 { orient = 2 } // T7 starts in suboptimal Swapped orientation to prove autonomous discovery!

	env_law0 := (o3_lcg(&rng) >> 16) & 3
	env_law1 := (env_law0 + 1 + ((o3_lcg(&rng) >> 16) & 1)) & 3
	env_law2 := (env_law1 + 1) & 3
	ood_code := (o3_lcg(&rng) >> 16) & 63
	ctx_laws := [3]u32{env_law0, env_law1, env_law2}
	par_l0 := env_law0; par_l1 := env_law1

	hx, hxp, hy, hctx, env_true_hist: [8]u32
	rx16, rxp16, ry16: [16]u32
	symp_sc: [3][3][4]u32

	n_law, n_lag, n_wt, n_calm, n_shelter, n_pmode, n_fcalm: [7]u32
	n_csusp, n_mu, n_pmiss, n_lease0, n_lease1, n_errwin: [7]u32
	n_ctx, n_bsusp, n_bhits: [7][3]u32

	for u := u32(0); u < 7; u += 1 {
		r := o3_role(cid, u)
		n_wt[u] = 4 if (r == 8 || r == 9) else (0 if r == 0 else 2)
		n_shelter[u] = 99; n_lease0[u] = 99; n_lease1[u] = 99
	}

	wv_signal := true
	wv_ticks_left: u32 = 0
	global_errwin: u32 = 0
	rot_cooldown: u32 = 0
	correct_all: u32 = 0; correct_post: u32 = 0
	switches: u32 = 0; rotations: u32 = 0; work_ops: u32 = 0; msg_hops: u32 = 0; perp_syncs: u32 = 0
	xp_raw: u32 = 0

	for t := u32(0); t < task.ticks; t += 1 {
		x_raw := (o3_lcg(&rng) >> 16) & 15
		ctx3 := (o3_lcg(&rng) >> 16) & 3
		if ctx3 == 3 { ctx3 = t & 1 }

		y_true: u32 = 0
		if task.habitat == 0 {
			lid := env_law0 if t < 48 else env_law1
			y_true = o3_eval_base4(lid, x_raw, xp_raw)
		} else if task.habitat == 1 {
			lid := env_law0 if (t < 48 || t >= 88) else env_law1
			y_true = o3_eval_base4(lid, x_raw, xp_raw)
		} else if task.habitat == 2 {
			lid := env_law0 if t < 48 else env_law1
			y_true = o3_eval_base4(lid, x_raw, xp_raw)
		} else if task.habitat == 3 {
			y_true = o3_eval_base4(ctx_laws[ctx3], x_raw, xp_raw)
		} else if task.habitat == 4 {
			if t < 48 { y_true = o3_eval_base4(env_law0, x_raw, xp_raw) } else { y_true = o3_exec_nemesis(ood_code, x_raw, xp_raw) }
		} else if task.habitat == 5 {
			y_true = (o3_lcg(&rng) >> 16) & 7
		} else if task.habitat == 6 {
			lid := env_law0 if t < 56 else env_law1
			y_true = o3_eval_base4(lid, x_raw, xp_raw)
		} else {
			y_true = o3_eval_base4(par_l0 if (t & 1) == 0 else par_l1, x_raw, xp_raw)
		}
		slot_t := t & 7
		env_true_hist[slot_t] = y_true

		votes: [8]u32
		for u := u32(0); u < 7; u += 1 {
			role := o3_role(cid, u)
			if role == 0 { continue }
			br := o3_branch_at(n_pmode[u], ctx3, x_raw, t)
			lid := n_ctx[u][br] if n_pmode[u] > 0 else n_law[u]
			p := o3_eval_prog(lid, x_raw, xp_raw, &work_ops)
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

		y_obs := y_true
		if task.habitat == 2 && t >= 4 {
			y_obs = env_true_hist[(t - 4) & 7]
		} else if task.habitat == 6 {
			if t >= 32 && t < 80 { y_obs = env_true_hist[(t - 2) & 7] } else if t >= 80 { y_obs = env_true_hist[(t - 4) & 7] }
		}
		if task.habitat == 1 && t >= 32 && t < 64 {
			if t == 32 || ((o3_lcg(&rng) >> 16) & 3) == 0 { y_obs = y_obs ~ 7 }
		}
		if task.noise_id == 1 && task.habitat != 5 {
			if ((o3_lcg(&rng) >> 16) & 255) < 51 { y_obs = 0 }
		}
		hx[slot_t] = x_raw; hxp[slot_t] = xp_raw; hy[slot_t] = y_obs; hctx[slot_t] = ctx3
		s16 := t & 15
		rx16[s16] = x_raw; rxp16[s16] = xp_raw; ry16[s16] = y_obs

		// Branch O4-B: Self-Rotating OPHIDIAN Metacuriosity (ZERO habitat oracle! Uses ONLY observed prediction mismatch!)
		obs_miss := u32(0) if (y_pred == y_obs) else u32(1)
		global_errwin = (global_errwin << 1) | obs_miss
		if cid == 7 {
			if rot_cooldown > 0 { rot_cooldown -= 1 }
			if t >= 12 && rot_cooldown == 0 && wv_signal {
				// Recent 8-tick miss burden >= 4 -> current transport orientation is stalled -> rotate to Perpendicular (1)!
				recent_err := o3_pop32(global_errwin & 0xFF)
				if recent_err >= 4 && orient != 1 {
					orient = 1
					rotations += 1
					rot_cooldown = 16
				} else if recent_err >= 6 && orient == 1 {
					// Persistent obstruction even in Perp-1 -> probe Merged (0) briefly
					orient = 0
					rotations += 1
					rot_cooldown = 16
				}
			}
		}

		// Symphonia rhythm evidence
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
			if o3_eval_prog(lc, x_raw, xp_raw, &work_ops) == y_obs {
				b1 := ctx3; b2 := u32(1) if x_raw >= 8 else u32(0); b3 := t & 1
				if symp_sc[0][b1][lc] < 15 { symp_sc[0][b1][lc] += 2 }
				if symp_sc[1][b2][lc] < 15 { symp_sc[1][b2][lc] += 2 }
				if symp_sc[2][b3][lc] < 15 { symp_sc[2][b3][lc] += 2 }
			}
		}

		for u := u32(0); u < 7; u += 1 {
			role := o3_role(cid, u)
			if role == 0 { continue }
			rmask, cmask := o3_in_mask(cid, u)
			inm := rmask | cmask

			law_mask := inm
			meta_mask := u32(0)
			if orient == 1 {
				// PERP: Ring carries law weight/state; Chords carry orthogonal lag & partition metadata!
				law_mask = rmask
				meta_mask = cmask
			} else if orient == 2 {
				// SWAPPED PERP: Chords carry law weight/state; Ring carries orthogonal lag & partition metadata!
				law_mask = cmask
				meta_mask = rmask
			}

			best_nb_w: u32 = 0; nb_lag := n_lag[u]; nb_pm := n_pmode[u]; nb_u := u; nb_has := false
			best_mt_w: u32 = 0; mt_lag := n_lag[u]; mt_pm := n_pmode[u]; mt_u := u; mt_has := false

			for v := u32(0); v < 7; v += 1 {
				if ((inm >> v) & 1) != 0 {
					msg_hops += 1
					if ((law_mask >> v) & 1) != 0 && n_wt[v] > best_nb_w {
						best_nb_w = n_wt[v]; nb_lag = n_lag[v]; nb_pm = n_pmode[v]; nb_u = v; nb_has = true
					}
					if ((meta_mask >> v) & 1) != 0 && n_wt[v] > best_mt_w {
						best_mt_w = n_wt[v]; mt_lag = n_lag[v]; mt_pm = n_pmode[v]; mt_u = v; mt_has = true
					}
				}
			}

			// Perpendicular metadata axis sync (lag + partition ONLY — never overwrites twin's independent law!)
			if orient > 0 && mt_has {
				if (role == 7 || role == 8 || role == 9) && mt_lag != n_lag[u] && best_mt_w >= n_wt[u] {
					n_lag[u] = mt_lag; perp_syncs += 1
				}
				if o3_is_mem(role) && n_pmode[u] == 0 && mt_pm > 0 {
					n_pmode[u] = mt_pm
					n_ctx[u][0] = n_ctx[mt_u][0]; n_ctx[u][1] = n_ctx[mt_u][1]; n_ctx[u][2] = n_ctx[mt_u][2]
					n_bsusp[u] = {}; n_bhits[u] = {2, 2, 2}
					perp_syncs += 1
				}
			}

			eff_lag := n_lag[u] if t >= n_lag[u] else 0
			ex := hx[(t - eff_lag) & 7]; exp := hxp[(t - eff_lag) & 7]; ec := hctx[(t - eff_lag) & 7]
			cur_br := o3_branch_at(n_pmode[u], ec, ex, t - eff_lag)
			cur_lid := n_ctx[u][cur_br] if n_pmode[u] > 0 else n_law[u]

			ok_u := (o3_eval_prog(cur_lid, ex, exp, &work_ops) == y_obs)
			n_errwin[u] = (n_errwin[u] << 1) | (u32(0) if ok_u else u32(1))

			if ok_u {
				if n_pmiss[u] != 0 { n_mu[u] = 16 if n_mu[u] + 5 > 16 else (n_mu[u] + 5) }
				n_pmiss[u] = 0; n_csusp[u] = 0
				if n_wt[u] < 15 { n_wt[u] += 2 }
				n_calm[u] += 1
				if n_calm[u] >= 4 && n_mu[u] > 0 { n_mu[u] -= 1 }
				if n_pmode[u] > 0 {
					n_bsusp[u][cur_br] = 0 // LIQUITSUGI-A003 exact crystal reset!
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
							n_bsusp[u] = {}; n_bhits[u] = {}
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
						n_bsusp[u] = {}; n_bhits[u] = {}
					}
				}

				// Instant Echo ABA lease check above suspicion
				if n_pmode[u] == 0 && t >= 1 + eff_lag {
					lx := hx[(t - 1 - eff_lag) & 7]; lxp := hxp[(t - 1 - eff_lag) & 7]; ly := hy[(t - 1) & 7]
					if n_lease1[u] < 99 && n_lease1[u] != cur_lid &&
					   o3_eval_prog(n_lease1[u], ex, exp, &work_ops) == y_obs &&
					   o3_eval_prog(n_lease1[u], lx, lxp, &work_ops) == ly {
						tmp := n_lease0[u]; n_lease0[u] = n_lease1[u]; n_lease1[u] = tmp
						n_law[u] = n_lease0[u]; n_csusp[u] = 0; switches += 1
						continue
					}
				}

				win_err := o3_pop32(n_errwin[u]) if t >= 16 else u32(0)
				if role == 9 && n_pmode[u] == 0 {
					cbar := u32(3) if (win_err >= 8 && n_mu[u] >= 6) else u32(2)
					n_csusp[u] += 1
					if n_csusp[u] < cbar { continue }
					n_csusp[u] = 0
				}
				if n_pmode[u] > 0 {
					susp_thr := u32(2) if n_bhits[u][cur_br] >= 2 else u32(1)
					if win_err >= 9 && n_bhits[u][cur_br] >= 3 { susp_thr = 3 } else if n_mu[u] < 4 && win_err <= 4 { susp_thr = 1 }
					n_bsusp[u][cur_br] += 1
					if n_bsusp[u][cur_br] < susp_thr { continue }
					n_bsusp[u][cur_br] = 0
				}

				if role == 6 {
					if t >= 15 {
						if wv_ticks_left == 0 {
							wv_signal = o3_raw_walsh_fast(&rx16, &rxp16, &ry16, t, &work_ops)
							wv_ticks_left = 3
						} else { wv_ticks_left -= 1 }
					}
					if !wv_signal { continue }
				} else if !wv_signal && t >= 16 {
					continue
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
								if o3_eval_prog(c, hx[(t - k - d) & 7], hxp[(t - k - d) & 7], &work_ops) == hy[(t - k) & 7] { sc += 1 }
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

				best_c: u32 = cur_lid; best_sc: u32 = 0; second_sc: u32 = 0
				for lc := u32(0); lc < 4; lc += 1 {
					sc: u32 = 0
					for k := u32(0); k < 4; k += 1 {
						if t < k + eff_lag { break }
						if o3_eval_prog(lc, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { sc += 1 }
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
							if o3_eval_prog(64 + code, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { sc += 1 }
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
							if o3_eval_prog(16 + pc, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { sc += 1 }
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
	dig = (dig ~ (correct_all | (switches << 16) | (rotations << 24))) * 0x0100_0193
	return O3_Result_32{
		correct_all  = correct_all,
		correct_post = correct_post,
		switches     = switches,
		rotations    = rotations,
		work_ops     = work_ops,
		msg_hops     = msg_hops,
		perp_syncs   = perp_syncs,
		state_digest = dig,
	}
}

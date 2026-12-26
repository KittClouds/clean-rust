package heph_spaghetti_fano_a002

// ============================================================================
// HEPH-SPAGHETTI-FANO-A002 · Authoritative Pure-Integer CPU Reference
// Bit-exact twin of `shaders/spaghetti_fano_a002.comp`.
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

@(private)
sf2_lcg :: #force_inline proc "contextless" (s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

// Incoming 7-bit neighbor mask for Seed (0..5) x wire_patched (false=raw, true=patched)
sf2_in_mask :: #force_inline proc "contextless" (seed_geom: u32, patched: bool, u: u32) -> u32 {
	if !patched {
		switch seed_geom {
		case 0: // STAR
			return 0x7E if u == 0 else 0x01
		case 1: // RING
			prev := u32(6) if u == 0 else (u - 1)
			return u32(1) << prev
		case 2: // FANO_BI28
			m := [7]u32{0x5A, 0x35, 0x6A, 0x55, 0x2B, 0x56, 0x2D}
			return m[u]
		case 3: // SERPENT
			m := [7]u32{0x60, 0x41, 0x03, 0x06, 0x0C, 0x18, 0x30}
			return m[u]
		case 4: // CHAIN
			return 0 if u == 0 else (u32(1) << (u - 1))
		case 5: // BUS_K7
			return 0x7F ~ (u32(1) << u)
		}
	} else {
		switch seed_geom {
		case 0: // STAR -> WHEEL W_7 (add 6-node rim ring 1->2->3->4->5->6->1 around spokes!)
			if u == 0 { return 0x7E }
			prev_rim := u32(6) if u == 1 else (u - 1)
			return u32(1) | (u32(1) << prev_rim)
		case 1: // RING -> CHORDAL RING (+3 express chords linking 0, 1, 2, 6 across diameter!)
			prev := u32(6) if u == 0 else (u - 1)
			base := u32(1) << prev
			// Add chords: 0->3, 1->4, 2->5, 6->2 (diameter 6 -> 2!)
			if u == 3 { base |= (u32(1) << 0) }
			if u == 4 { base |= (u32(1) << 1) }
			if u == 5 { base |= (u32(1) << 2) }
			if u == 2 { base |= (u32(1) << 6) }
			return base
		case 2: // FANO_BI28 -> FANO + HUB-0 BROADCAST COVER (node 0 reaches all 6 nodes, closing the 4 non-incident lines!)
			m := [7]u32{0x7E, 0x35, 0x6B, 0x55, 0x2B, 0x57, 0x2D}
			return m[u]
		case 3: // SERPENT -> CLOSED CHRONO-SERPENT (add feedback from 0 & 1 into tail 4,5,6!)
			m := [7]u32{0x66, 0x45, 0x03, 0x07, 0x0D, 0x1B, 0x33}
			return m[u]
		case 4: // CHAIN -> FEEDBACK CHAIN (add return edge 6->0 + mid-shortcut 0->3!)
			if u == 0 { return u32(1) << 6 }
			if u == 3 { return (u32(1) << 2) | (u32(1) << 0) }
			return u32(1) << (u - 1)
		case 5: // BUS_K7 -> SPARSE-PRUNED TRUST BUS (every node sees top 4 hubs {0,1,2,3} + ring prev -> 35% fewer hops!)
			prev := u32(6) if u == 0 else (u - 1)
			return (0x0F | (u32(1) << prev)) & ~(u32(1) << u)
		}
	}
	return 0
}

// Organ role assignment:
//   raw (!permute): {1:Glasswing, 2:Chronospindle, 3:Phantomwing, 4:Spectre, 5:Prismatic, 6:NTT, 7:Palindromia+CBWA}
//   permuted      : {7:Palindromia+CBWA @ hub/head 0!, 2:Chronospindle @ 1, 4:Spectre @ 2, 3:Phantomwing @ 3, 1:Glasswing @ 4, 5:Prismatic @ 5, 6:NTT @ 6}
@(private)
sf2_node_role :: #force_inline proc "contextless" (permute: bool, u: u32) -> u32 {
	if !permute {
		r := [7]u32{1, 2, 3, 4, 5, 6, 7}
		return r[u]
	}
	r := [7]u32{7, 2, 4, 3, 1, 5, 6}
	return r[u]
}

@(private)
sf2_eval_base4 :: #force_inline proc "contextless" (lid: u32, x_raw: u32, xp_raw: u32) -> u32 {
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
sf2_exec_nemesis :: #force_inline proc "contextless" (code: u32, x_raw: u32, xp_raw: u32) -> u32 {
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
sf2_eval_prog :: #force_inline proc "contextless" (pid: u32, x_raw: u32, xp_raw: u32, ops: ^u32) -> u32 {
	ops^ += 1
	if pid < 4 { return sf2_eval_base4(pid, x_raw, xp_raw) }
	if pid >= 64 { return sf2_exec_nemesis(pid - 64, x_raw, xp_raw) }
	if pid >= 16 && pid < 32 {
		c := pid - 16
		return sf2_eval_base4((c >> 2) & 3, x_raw, xp_raw) if x_raw >= 8 else sf2_eval_base4(c & 3, x_raw, xp_raw)
	}
	return 0
}

sf2_run_episode_cpu :: proc "contextless" (task: Sf2_Task_32) -> Sf2_Result_32 {
	rng := task.seed ~ 0x5FA2_2002
	if rng == 0 { rng = 0x1234_5678 }
	ntbl := [8]u32{69, 86, 99, 113, 76, 91, 105, 118}
	novel_prog := ntbl[task.seed & 7]

	wire_patch := (task.reinf_id & 1) != 0
	smart_org  := (task.reinf_id & 2) != 0

	n_law:     [7]u32 = {0, 1, 2, 3, 0, 1, 2}
	n_shelter: [7]u32 = {0, 1, 2, 3, 0, 1, 2}
	n_wt:      [7]u32 = {4, 4, 4, 4, 4, 4, 4}
	n_lag:     [7]u32 = {0, 0, 0, 0, 0, 0, 0}
	n_prov:    [7]u32 = {0, 0, 0, 0, 0, 0, 0}
	n_pwins:   [7]u32 = {0, 0, 0, 0, 0, 0, 0}
	n_pmode:   [7]u32 = {0, 0, 0, 0, 0, 0, 0}
	n_calm:    [7]u32 = {0, 0, 0, 0, 0, 0, 0}
	n_fcalm:   [7]u32 = {0, 0, 0, 0, 0, 0, 0}
	n_ctx:     [7][3]u32
	for u := 0; u < 7; u += 1 {
		n_ctx[u] = {u32(u & 3), u32((u + 1) & 3), u32((u + 2) & 3)}
	}

	hx:  [8]u32
	hxp: [8]u32
	hy:  [8]u32
	env_true_hist: [8]u32

	correct_all := u32(0); correct_post := u32(0); switches := u32(0)
	fusions := u32(0); work_ops := u32(0); msg_hops := u32(0); trust_blocks := u32(0)

	xp_raw := u32(8); ctx3 := u32(0)
	ticks := task.ticks if task.ticks > 0 else SF2_TICKS
	fano_lines := [7][3]u32{{0,1,3},{1,2,4},{2,3,5},{3,4,6},{4,5,0},{5,6,1},{6,0,2}}

	for t := u32(0); t < ticks; t += 1 {
		x_raw := (sf2_lcg(&rng) >> 16) & 15

		y_true := u32(0); dops := u32(0)
		switch task.habitat {
		case 0: y_true = sf2_eval_prog((t >> 4) & 3, x_raw, xp_raw, &dops)
		case 1: y_true = sf2_eval_prog(1 if (t >= 64 && t < 96) else 0, x_raw, xp_raw, &dops)
		case 2: y_true = sf2_eval_prog(0 if t < 40 else 2, x_raw, xp_raw, &dops)
		case 3: y_true = sf2_eval_prog(ctx3, x_raw, xp_raw, &dops)
		case 4:
			if t < 32 { y_true = sf2_eval_prog(0, x_raw, xp_raw, &dops) }
			else if t < 64 { y_true = sf2_eval_prog(2, x_raw, xp_raw, &dops) }
			else if t < 96 { y_true = sf2_eval_prog(18, x_raw, xp_raw, &dops) }
			else { y_true = sf2_eval_prog(novel_prog, x_raw, xp_raw, &dops) }
		case 5: y_true = (sf2_lcg(&rng) >> 20) & 7
		case 6:
			if t < 32 { y_true = sf2_eval_prog(0, x_raw, xp_raw, &dops) }
			else if t < 80 { y_true = sf2_eval_prog(1, x_raw, xp_raw, &dops) }
			else { y_true = sf2_eval_prog(2, x_raw, xp_raw, &dops) }
		case 7: y_true = sf2_eval_prog(0 if (t & 1) == 0 else 2, x_raw, xp_raw, &dops)
		}

		slot_t := t & 7
		env_true_hist[slot_t] = y_true

		// --- 2. Two-Pass Clean Prediction & Weighted Quorum Vote ---
		n_pred: [7]u32
		votes: [8]u32
		for u := u32(0); u < 7; u += 1 {
			lid := n_law[u]
			pm := n_pmode[u]
			if pm == 1 { lid = n_ctx[u][ctx3] }
			else if pm == 2 { lid = n_ctx[u][1 if x_raw >= 8 else 0] }
			else if pm == 3 { lid = n_ctx[u][t & 1] }
			n_pred[u] = sf2_eval_prog(lid, x_raw, xp_raw, &work_ops)
		}
		for u := u32(0); u < 7; u += 1 {
			p := n_pred[u]
			w := n_wt[u]
			if sf2_node_role(smart_org, u) == 5 {
				inm := sf2_in_mask(task.seed_geom, wire_patch, u)
				ag := u32(0)
				for v := u32(0); v < 7; v += 1 {
					if ((inm >> v) & 1) != 0 && n_pred[v] == p { ag += 1 }
				}
				w += ag << 1
			}
			votes[p] += w
		}
		if task.seed_geom == 2 {
			for li := 0; li < 7; li += 1 {
				a := fano_lines[li][0]; b := fano_lines[li][1]; c := fano_lines[li][2]
				if n_pred[a] == n_pred[b] && n_pred[b] == n_pred[c] {
					votes[n_pred[a]] += (n_wt[a] + n_wt[b] + n_wt[c]) >> 1
				}
			}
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
			if t == 32 || ((sf2_lcg(&rng) >> 16) & 3) == 0 { y_obs = y_obs ~ 7 }
		}
		if task.noise_id == 1 && task.habitat != 5 {
			if ((sf2_lcg(&rng) >> 16) & 255) < 51 { y_obs = 0 }
		}

		hx[slot_t] = x_raw; hxp[slot_t] = xp_raw; hy[slot_t] = y_obs

		// --- 4. Geometry Message Passing & Reinforced Local Adaptation ---
		prev_law := n_law; prev_lag := n_lag; prev_wt := n_wt; prev_pm := n_pmode; prev_ctx := n_ctx

		for u := u32(0); u < 7; u += 1 {
			role := sf2_node_role(smart_org, u)
			inm := sf2_in_mask(task.seed_geom, wire_patch, u)

			best_nb_w := u32(0); nb_law := prev_law[u]; nb_lag := prev_lag[u]; nb_pm := prev_pm[u]
			nb_has := false; nb_u := u
			for v := u32(0); v < 7; v += 1 {
				if ((inm >> v) & 1) != 0 {
					msg_hops += 1
					if prev_wt[v] > best_nb_w {
						best_nb_w = prev_wt[v]; nb_law = prev_law[v]; nb_lag = prev_lag[v]; nb_pm = prev_pm[v]; nb_u = v; nb_has = true
					}
				}
			}

			eff_lag := n_lag[u] if t >= n_lag[u] else u32(0)
			ex := hx[(t - eff_lag) & 7]; exp := hxp[(t - eff_lag) & 7]
			cur_lid := n_law[u]
			if n_pmode[u] == 1 { cur_lid = n_ctx[u][ctx3] }
			else if n_pmode[u] == 2 { cur_lid = n_ctx[u][1 if ex >= 8 else 0] }
			else if n_pmode[u] == 3 { cur_lid = n_ctx[u][(t - eff_lag) & 1] }

			ok_u := sf2_eval_prog(cur_lid, ex, exp, &work_ops) == y_obs
			if ok_u {
				if n_wt[u] < 15 { n_wt[u] += 2 }
				n_calm[u] += 1
				if n_calm[u] == 4 { n_shelter[u] = cur_lid }
				// R2/R3: Reversible partition fusion when branches reconverge for 4 calm ticks!
				if smart_org && n_pmode[u] > 0 {
					all_eq := (n_ctx[u][0] == n_ctx[u][1]) && (n_pmode[u] != 1 || n_ctx[u][1] == n_ctx[u][2])
					if all_eq {
						n_fcalm[u] += 1
						if n_fcalm[u] >= 4 {
							n_law[u] = n_ctx[u][0]
							n_pmode[u] = 0
							n_fcalm[u] = 0
							fusions += 1
						}
					} else { n_fcalm[u] = 0 }
				}
			} else {
				if n_wt[u] > 1 { n_wt[u] -= 1 }
				n_calm[u] = 0; n_fcalm[u] = 0

				// Trust-gated neighbor adoption (R2/R3 requires best_nb_w >= 7 to stop noisy flooding!)
				trust_ok := !smart_org || (best_nb_w >= 7)
				if nb_has && best_nb_w > n_wt[u] + 1 {
					if trust_ok {
						n_lag[u] = nb_lag
						if nb_pm > 0 && n_pmode[u] == 0 {
							n_pmode[u] = nb_pm
							n_ctx[u] = prev_ctx[nb_u]
						}
					} else {
						trust_blocks += 1
					}
				}

				if role == 2 && t >= 4 {
					lags := [4]u32{0, 1, 2, 4}
					bl := n_lag[u]; bs := u32(0)
					for lg in lags {
						for cid := u32(0); cid < 4; cid += 1 {
							sc := u32(0)
							for k := u32(0); k < 4; k += 1 {
								if t >= k + lg {
									if sf2_eval_prog(cid, hx[(t - k - lg) & 7], hxp[(t - k - lg) & 7], &work_ops) == hy[(t - k) & 7] { sc += 1 }
								}
							}
							if sc > bs { bs = sc; bl = lg }
						}
					}
					if bs >= 3 { n_lag[u] = bl }
				}

				if role == 4 && t >= 6 && n_pmode[u] == 0 {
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
										rk := k; if rk >= 3 { rk -= 3 }
										ck := ctx3 + 3 - rk; if ck >= 3 { ck -= 3 }
										bval := ck
										if pm == 2 { bval = 1 if hx[tkx] >= 8 else 0 }
										else if pm == 3 { bval = (t - k) & 1 }
										if bval == br && sf2_eval_prog(cid, hx[tkx], hxp[tkx], &work_ops) == hy[tky] { sc += 1 }
									}
								}
								if sc > bb { bb = sc }
							}
							psc += bb
						}
						if psc > best_sc { best_sc = psc; best_pm = pm }
					}
					if best_sc >= 5 { n_pmode[u] = best_pm }
				}

				skip_noise := false
				if role == 6 && t >= 4 {
					wsum := u32(0)
					for k := u32(0); k < 4; k += 1 { wsum += (hy[(t - k) & 7] ~ hy[(t - k - 1) & 7]) }
					work_ops += 4
					if wsum > 16 { skip_noise = true }
				}

				if !skip_noise {
					eff_lag = n_lag[u] if t >= n_lag[u] else u32(0)
					ex = hx[(t - eff_lag) & 7]; exp = hxp[(t - eff_lag) & 7]
					best_c := cur_lid; best_h := u32(0)

					// Score neighbor law over 4-tick window too (so synthesized Palindromia laws propagate with full credit!)
					if nb_has && trust_ok && sf2_eval_prog(nb_law, ex, exp, &work_ops) == y_obs {
						nh := u32(0)
						for k := u32(0); k < 4; k += 1 {
							if t >= k + eff_lag {
								if sf2_eval_prog(nb_law, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { nh += 1 }
							}
						}
						best_c = nb_law; best_h = nh if smart_org else u32(2)
					}
					if role == 1 && sf2_eval_prog(n_shelter[u], ex, exp, &work_ops) == y_obs {
						if 3 > best_h { best_c = n_shelter[u]; best_h = 3 }
					}
					for cid := u32(0); cid < 4; cid += 1 {
						if sf2_eval_prog(cid, ex, exp, &work_ops) == y_obs {
							h := u32(0)
							for k := u32(0); k < 4; k += 1 {
								if t >= k + eff_lag {
									if sf2_eval_prog(cid, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { h += 1 }
								}
							}
							if h > best_h { best_h = h; best_c = cid }
						}
					}
					if role == 3 && best_h < 4 {
						for c16 := u32(16); c16 < 32; c16 += 1 {
							if sf2_eval_prog(c16, ex, exp, &work_ops) == y_obs {
								h := u32(0)
								for k := u32(0); k < 4; k += 1 {
									if t >= k + eff_lag {
										if sf2_eval_prog(c16, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { h += 1 }
									}
								}
								if h > best_h { best_h = h; best_c = c16 }
							}
						}
					}
					if role == 7 && best_h < 4 {
						for code := u32(0); code < 64; code += 1 {
							pid := 64 + code
							if sf2_eval_prog(pid, ex, exp, &work_ops) == y_obs {
								h := u32(0)
								for k := u32(0); k < 4; k += 1 {
									if t >= k + eff_lag {
										if sf2_eval_prog(pid, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { h += 1 }
									}
								}
								if h > best_h { best_h = h; best_c = pid }
							}
						}
					}

					if best_c != cur_lid && best_h >= 2 {
						if role == 7 {
							if n_prov[u] == best_c { n_pwins[u] += 1 }
							else { n_prov[u] = best_c; n_pwins[u] = 1 }
							if n_pwins[u] >= 2 { switches += 1; n_law[u] = best_c; n_pwins[u] = 0 }
						} else {
							switches += 1
							if n_pmode[u] == 1 { n_ctx[u][ctx3] = best_c }
							else if n_pmode[u] == 2 { n_ctx[u][1 if ex >= 8 else 0] = best_c }
							else if n_pmode[u] == 3 { n_ctx[u][(t - eff_lag) & 1] = best_c }
							else { n_law[u] = best_c }
						}
					}
				}
			}
		}

		xp_raw = x_raw
		ctx3 = 0 if ctx3 == 2 else ctx3 + 1
	}

	dig := (correct_all * 2654435761) ~ (correct_post * 2246822519) ~ (switches * 3266489917) ~
		(work_ops * 668265263) ~ (msg_hops * 374761393) ~ (fusions * 1597334677) ~ (trust_blocks * 2246822507)

	return Sf2_Result_32{correct_all, correct_post, switches, fusions, work_ops, msg_hops, trust_blocks, dig}
}

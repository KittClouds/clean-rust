package heph_spaghetti_fano

// ============================================================================
// HEPH-SPAGHETTI-FANO-A001 · Authoritative Pure-Integer CPU Reference
// Bit-exact twin of `shaders/spaghetti_fano.comp`.
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

@(private)
sf_lcg :: #force_inline proc "contextless" (s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

// 7-bit incoming neighbor bitmask for node `u` in geometry `geom_id` (0..7)
sf_in_mask :: #force_inline proc "contextless" (geom_id: u32, u: u32) -> u32 {
	switch geom_id {
	case 0: // G0_CHAIN_7: 0->1->2->3->4->5->6 (node 0 has no predecessor)
		return 0 if u == 0 else (u32(1) << (u - 1))
	case 1: // G1_RING_7: cyclic 0->1->2->3->4->5->6->0
		prev := u32(6) if u == 0 else (u - 1)
		return u32(1) << prev
	case 2: // G2_STAR_HUB: hub 0 <-> spokes 1..6
		return 0x7E if u == 0 else 0x01
	case 3: // G3_FANO_PG22_CYCLIC: each node u receives from (u+1)%7, (u+3)%7 (unique projective lines!)
		m := [7]u32{0x0A, 0x14, 0x28, 0x50, 0x21, 0x42, 0x05}
		return m[u]
	case 4: // G4_FANO_BIDIR_28: symmetric Fano PG(2,2) (each node sees 4 incidence partners, deg=4!)
		m := [7]u32{0x5A, 0x35, 0x6A, 0x55, 0x2B, 0x56, 0x2D}
		return m[u]
	case 5: // G5_FANO_SPARSE_PRUNED: 10-edge minimal projective backbone
		m := [7]u32{0x08, 0x01, 0x03, 0x06, 0x08, 0x14, 0x21}
		return m[u]
	case 6: // G6_SERPENT_7: braided skip-1 + skip-2 serpent
		m := [7]u32{0x60, 0x41, 0x03, 0x06, 0x0C, 0x18, 0x30}
		return m[u]
	case 7: // G7_BUS_K7: complete graph K_7 (all 6 other nodes)
		return 0x7F ~ (u32(1) << u)
	}
	return 0
}

// Same 8 habitats H0..H7 as heph-mahoraga-a003 (apples-to-apples!)
@(private)
sf_eval_base4 :: #force_inline proc "contextless" (lid: u32, x_raw: u32, xp_raw: u32) -> u32 {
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
sf_exec_nemesis :: #force_inline proc "contextless" (code: u32, x_raw: u32, xp_raw: u32) -> u32 {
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
sf_eval_prog :: #force_inline proc "contextless" (pid: u32, x_raw: u32, xp_raw: u32, ops: ^u32) -> u32 {
	ops^ += 1
	if pid < 4 { return sf_eval_base4(pid, x_raw, xp_raw) }
	if pid >= 64 { return sf_exec_nemesis(pid - 64, x_raw, xp_raw) }
	if pid >= 16 && pid < 32 {
		c := pid - 16
		return sf_eval_base4((c >> 2) & 3, x_raw, xp_raw) if x_raw >= 8 else sf_eval_base4(c & 3, x_raw, xp_raw)
	}
	return 0
}

@(private)
sf_novel_code :: #force_inline proc "contextless" (s: u32) -> u32 {
	tbl := [8]u32{69, 86, 99, 113, 76, 91, 105, 118}
	return tbl[s & 7]
}

// Role assignment for node `u` in pack `pack_id`:
//   0: SYMBIO_LUT (fast local candidate matcher)
//   1: GLASSWING (CUSUM shelter crystal, remembers last stable law)
//   2: CHRONOSPINDLE (variable lag detector {0,1,2,4})
//   3: PHANTOMWING (compiled piecewise GATE_SGN(p1,p2) circuit)
//   4: SPECTRE (parity/context phase splitter {ctx3, x>=8, t&1})
//   5: PRISMATIC (disagreement arbiter / unanimous vote booster)
//   6: NTT_SPECTRAL (mod-257 / Walsh noise filter)
//   7: PALINDROMIA_CBWA (reversible rewind + 2-win proposer airlock)
@(private)
sf_node_role :: #force_inline proc "contextless" (pack_id: u32, u: u32) -> u32 {
	switch pack_id {
	case 0: return 0 // P0_SYMBIO_HOMOG
	case 1: return 1 if (u & 1) == 0 else 2 // P1_GLASSWING_CHRONOSPINDLE
	case 2: return 3 if (u & 1) == 0 else 4 // P2_PHANTOM_SPECTRE
	case 3: return 5 if (u & 1) == 0 else 6 // P3_PRISMATIC_NTT
	case 4: return 7 // P4_PALINDROMIA_CBWA
	case 5: // P5_FULL_PANTHEON_SOUP: 7 distinct Pantheon organs on the 7 nodes!
		roles := [7]u32{1, 2, 3, 4, 5, 6, 7}
		return roles[u]
	}
	return 0
}

sf_run_episode_cpu :: proc "contextless" (task: Sf_Task_32) -> Sf_Result_32 {
	rng := task.seed ~ 0x5FA0_1080
	if rng == 0 { rng = 0x1234_5678 }
	novel_prog := sf_novel_code(task.seed)

	// 7-node distributed state (every node has its own law, trust weight, shelter, lag, and contextual sub-law!)
	n_law:     [7]u32 = {0, 1, 2, 3, 0, 1, 2}
	n_shelter: [7]u32 = {0, 1, 2, 3, 0, 1, 2}
	n_wt:      [7]u32 = {4, 4, 4, 4, 4, 4, 4} // 4-bit Symbiogenesis trust [0..15]
	n_lag:     [7]u32 = {0, 0, 0, 0, 0, 0, 0}
	n_prov:    [7]u32 = {0, 0, 0, 0, 0, 0, 0}
	n_pwins:   [7]u32 = {0, 0, 0, 0, 0, 0, 0}
	n_ctx:     [7][3]u32 // per-node contextual/parity law table
	n_pmode:   [7]u32    // 0=global, 1=ctx3, 2=x>=8, 3=t&1
	n_calm:    [7]u32

	for u := 0; u < 7; u += 1 {
		n_ctx[u] = {u32(u & 3), u32((u + 1) & 3), u32((u + 2) & 3)}
	}

	hx:  [8]u32
	hxp: [8]u32
	hy:  [8]u32
	env_true_hist: [8]u32

	correct_all := u32(0)
	correct_post := u32(0)
	switches := u32(0)
	quorum_wins := u32(0)
	work_ops := u32(0)
	msg_hops := u32(0)
	fano_agrees := u32(0)

	xp_raw := u32(8)
	ctx3 := u32(0)
	ticks := task.ticks
	if ticks == 0 { ticks = SF_TICKS }

	// Fano PG(2,2) 7 projective lines for M1 quorum check
	fano_lines := [7][3]u32{{0,1,3},{1,2,4},{2,3,5},{3,4,6},{4,5,0},{5,6,1},{6,0,2}}

	for t := u32(0); t < ticks; t += 1 {
		x_raw := (sf_lcg(&rng) >> 16) & 15

		// --- 1. Hidden Environment (exact same H0..H7 as heph-mahoraga-a003!) ---
		y_true := u32(0)
		dummy_ops := u32(0)
		switch task.habitat {
		case 0: y_true = sf_eval_prog((t >> 4) & 3, x_raw, xp_raw, &dummy_ops)
		case 1: y_true = sf_eval_prog(1 if (t >= 64 && t < 96) else 0, x_raw, xp_raw, &dummy_ops)
		case 2: y_true = sf_eval_prog(0 if t < 40 else 2, x_raw, xp_raw, &dummy_ops)
		case 3: y_true = sf_eval_prog(ctx3, x_raw, xp_raw, &dummy_ops)
		case 4:
			if t < 32 { y_true = sf_eval_prog(0, x_raw, xp_raw, &dummy_ops) }
			else if t < 64 { y_true = sf_eval_prog(2, x_raw, xp_raw, &dummy_ops) }
			else if t < 96 { y_true = sf_eval_prog(18, x_raw, xp_raw, &dummy_ops) }
			else { y_true = sf_eval_prog(novel_prog, x_raw, xp_raw, &dummy_ops) }
		case 5: y_true = (sf_lcg(&rng) >> 20) & 7
		case 6:
			if t < 32 { y_true = sf_eval_prog(0, x_raw, xp_raw, &dummy_ops) }
			else if t < 80 { y_true = sf_eval_prog(1, x_raw, xp_raw, &dummy_ops) }
			else { y_true = sf_eval_prog(2, x_raw, xp_raw, &dummy_ops) }
		case 7: y_true = sf_eval_prog(0 if (t & 1) == 0 else 2, x_raw, xp_raw, &dummy_ops)
		}

		slot_t := t & 7
		env_true_hist[slot_t] = y_true

		// --- 2. All 7 Nodes Emit Local Predictions & Vote via Geometry ---
		n_pred: [7]u32
		votes: [8]u32
		for u := u32(0); u < 7; u += 1 {
			lid := n_law[u]
			pm := n_pmode[u]
			if pm == 1 { lid = n_ctx[u][ctx3] }
			else if pm == 2 { lid = n_ctx[u][1 if x_raw >= 8 else 0] }
			else if pm == 3 { lid = n_ctx[u][t & 1] }
			n_pred[u] = sf_eval_prog(lid, x_raw, xp_raw, &work_ops)
		}
		for u := u32(0); u < 7; u += 1 {
			p := n_pred[u]
			w := u32(1)
			if task.route_id == 1 {
				w = n_wt[u]
				if sf_node_role(task.pack_id, u) == 5 {
					inm := sf_in_mask(task.geom_id, u)
					ag := u32(0)
					for v := u32(0); v < 7; v += 1 {
						if ((inm >> v) & 1) != 0 && n_pred[v] == p { ag += 1 }
					}
					w += ag << 1
				}
			}
			votes[p] += w
		}

		// Projective Fano-line quorum bonus when M1 is active on Fano geometries (G3/G4/G5)
		if task.route_id == 1 && (task.geom_id == 3 || task.geom_id == 4 || task.geom_id == 5) {
			for li := 0; li < 7; li += 1 {
				a := fano_lines[li][0]; b := fano_lines[li][1]; c := fano_lines[li][2]
				if n_pred[a] == n_pred[b] && n_pred[b] == n_pred[c] {
					votes[n_pred[a]] += (n_wt[a] + n_wt[b] + n_wt[c]) >> 1
					fano_agrees += 1
				}
			}
		}

		y_hat := u32(0)
		if task.route_id == 0 && task.geom_id == 0 {
			// Serial chain M0 reads out terminal node 6
			y_hat = n_pred[6]
		} else {
			best_v := u32(0)
			for sym := u32(0); sym < 8; sym += 1 {
				if votes[sym] > best_v { best_v = votes[sym]; y_hat = sym }
			}
			if best_v >= 16 { quorum_wins += 1 }
		}

		if y_hat == y_true {
			correct_all += 1
			if t >= 64 { correct_post += 1 }
		}

		// --- 3. Observable Feedback (ZERO shock bit!) ---
		y_obs := y_true
		if task.habitat == 2 && t >= 4 {
			y_obs = env_true_hist[(t - 4) & 7]
		} else if task.habitat == 6 {
			if t >= 32 && t < 80 { y_obs = env_true_hist[(t - 2) & 7] }
			else if t >= 80 { y_obs = env_true_hist[(t - 4) & 7] }
		}
		if task.habitat == 1 && t >= 32 && t < 64 {
			if t == 32 || ((sf_lcg(&rng) >> 16) & 3) == 0 { y_obs = y_obs ~ 7 }
		}
		if task.noise_id == 1 && task.habitat != 5 {
			if ((sf_lcg(&rng) >> 16) & 255) < 51 { y_obs = 0 }
		}

		hx[slot_t] = x_raw
		hxp[slot_t] = xp_raw
		hy[slot_t] = y_obs

		// --- 4. Geometry-Mediated Message Passing & Per-Organ Local Adaptation ---
		// Snapshot current laws/lags so message passing respects exact directed edges!
		prev_law := n_law
		prev_lag := n_lag
		prev_wt  := n_wt
		prev_pm  := n_pmode
		prev_ctx := n_ctx

		for u := u32(0); u < 7; u += 1 {
			role := sf_node_role(task.pack_id, u)
			inm := sf_in_mask(task.geom_id, u)

			// Receive best incoming neighbor's (law, lag, pmode) over geometry wires!
			best_nb_w := u32(0)
			nb_law := prev_law[u]
			nb_lag := prev_lag[u]
			nb_pm  := prev_pm[u]
			nb_has := false
			nb_u   := u
			for v := u32(0); v < 7; v += 1 {
				if ((inm >> v) & 1) != 0 {
					msg_hops += 1
					if prev_wt[v] > best_nb_w {
						best_nb_w = prev_wt[v]
						nb_law = prev_law[v]
						nb_lag = prev_lag[v]
						nb_pm  = prev_pm[v]
						nb_u   = v
						nb_has = true
					}
				}
			}

			// Role 2 (Chronospindle): probe variable lags {0,1,2,4} on mismatch!
			eff_lag := n_lag[u] if t >= n_lag[u] else u32(0)
			ex := hx[(t - eff_lag) & 7]
			exp := hxp[(t - eff_lag) & 7]
			cur_lid := n_law[u]
			if n_pmode[u] == 1 { cur_lid = n_ctx[u][ctx3] }
			else if n_pmode[u] == 2 { cur_lid = n_ctx[u][1 if ex >= 8 else 0] }
			else if n_pmode[u] == 3 { cur_lid = n_ctx[u][(t - eff_lag) & 1] }

			ok_u := sf_eval_prog(cur_lid, ex, exp, &work_ops) == y_obs
			if ok_u {
				if n_wt[u] < 15 { n_wt[u] += 2 }
				n_calm[u] += 1
				if n_calm[u] == 4 { n_shelter[u] = cur_lid }
			} else {
				if n_wt[u] > 1 { n_wt[u] -= 1 }
				n_calm[u] = 0

				// First: inherit lag/partition from stronger incoming geometric neighbor!
				if nb_has && best_nb_w > n_wt[u] + 1 {
					n_lag[u] = nb_lag
					if nb_pm > 0 && n_pmode[u] == 0 {
						n_pmode[u] = nb_pm
						n_ctx[u] = prev_ctx[nb_u]
					}
				}

				// Role-specific Pantheon faculty!
				if role == 2 && t >= 4 {
					// Chronospindle: scan variable lags {0,1,2,4}
					lags := [4]u32{0, 1, 2, 4}
					bl := n_lag[u]; bs := u32(0)
					for lg in lags {
						for cid := u32(0); cid < 4; cid += 1 {
							sc := u32(0)
							for k := u32(0); k < 4; k += 1 {
								if t >= k + lg {
									if sf_eval_prog(cid, hx[(t - k - lg) & 7], hxp[(t - k - lg) & 7], &work_ops) == hy[(t - k) & 7] { sc += 1 }
								}
							}
							if sc > bs { bs = sc; bl = lg }
						}
					}
					if bs >= 3 { n_lag[u] = bl }
				}

				if role == 4 && t >= 6 && n_pmode[u] == 0 {
					// Spectre: phase/parity obstruction splitter across {ctx3, x>=8, t&1}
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
										if bval == br && sf_eval_prog(cid, hx[tkx], hxp[tkx], &work_ops) == hy[tky] { sc += 1 }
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

				// Role 6 (NTT Spectral Noise Filter): skip switching if last 4 ticks look chaotic
				skip_noise := false
				if role == 6 && t >= 4 {
					// Simple mod-257 / difference-energy smoothness check
					wsum := u32(0)
					for k := u32(0); k < 4; k += 1 {
						wsum += (hy[(t - k) & 7] ~ hy[(t - k - 1) & 7])
					}
					work_ops += 4
					if wsum > 16 { skip_noise = true }
				}

				if !skip_noise {
					// Candidate search: Base4 + (Role 3 Phantomwing: GATE_SGN hybrids) + (Role 7 Palindromia+CBWA: Nemesis64 + Airlock!)
					eff_lag = n_lag[u] if t >= n_lag[u] else u32(0)
					ex = hx[(t - eff_lag) & 7]; exp = hxp[(t - eff_lag) & 7]
					best_c := cur_lid; best_h := u32(0)

					// Neighbor adoption + Shelter wake (Role 1 Glasswing)
					if nb_has && sf_eval_prog(nb_law, ex, exp, &work_ops) == y_obs {
						best_c = nb_law; best_h = 2
					}
					if role == 1 && sf_eval_prog(n_shelter[u], ex, exp, &work_ops) == y_obs {
						best_c = n_shelter[u]; best_h = 3
					}
					for cid := u32(0); cid < 4; cid += 1 {
						if sf_eval_prog(cid, ex, exp, &work_ops) == y_obs {
							h := u32(0)
							for k := u32(0); k < 4; k += 1 {
								if t >= k + eff_lag {
									if sf_eval_prog(cid, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { h += 1 }
								}
							}
							if h > best_h { best_h = h; best_c = cid }
						}
					}
					if role == 3 && best_h < 4 {
						// Phantomwing GATE_SGN(0..3, 0..3)
						for c16 := u32(16); c16 < 32; c16 += 1 {
							if sf_eval_prog(c16, ex, exp, &work_ops) == y_obs {
								h := u32(0)
								for k := u32(0); k < 4; k += 1 {
									if t >= k + eff_lag {
										if sf_eval_prog(c16, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { h += 1 }
									}
								}
								if h > best_h { best_h = h; best_c = c16 }
							}
						}
					}
					if role == 7 && best_h < 4 {
						// Palindromia+CBWA: Nemesis64 synthesis + 2-win airlock!
						for code := u32(0); code < 64; code += 1 {
							pid := 64 + code
							if sf_eval_prog(pid, ex, exp, &work_ops) == y_obs {
								h := u32(0)
								for k := u32(0); k < 4; k += 1 {
									if t >= k + eff_lag {
										if sf_eval_prog(pid, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { h += 1 }
									}
								}
								if h > best_h { best_h = h; best_c = pid }
							}
						}
					}

					if best_c != cur_lid && best_h >= 2 {
						if role == 7 {
							if n_prov[u] == best_c {
								n_pwins[u] += 1
							} else {
								n_prov[u] = best_c; n_pwins[u] = 1
							}
							if n_pwins[u] >= 2 {
								switches += 1
								n_law[u] = best_c; n_pwins[u] = 0
							}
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
		(work_ops * 668265263) ~ (msg_hops * 374761393) ~ (fano_agrees * 1597334677) ~ (quorum_wins * 2246822507)

	return Sf_Result_32{
		correct_all  = correct_all,
		correct_post = correct_post,
		switches     = switches,
		quorum_wins  = quorum_wins,
		work_ops     = work_ops,
		msg_hops     = msg_hops,
		fano_agrees  = fano_agrees,
		state_digest = dig,
	}
}

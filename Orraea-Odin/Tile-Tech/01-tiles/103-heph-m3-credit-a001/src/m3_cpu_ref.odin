package heph_m3_credit

// ============================================================================
// HEPH-M3-CREDIT-A001 · Authoritative Bit-Exact Integer CPU Reference
// Zero floats, zero `do`, zero `/` or `%`. Exact twin of `m3_credit_factorial.comp`.
// ============================================================================

import hfm "../../heph-fano-mind-a001/src"

@(private)
m3_lcg :: #force_inline proc "contextless" (s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

@(private)
m3_clamp_u4 :: #force_inline proc "contextless" (v: i32) -> u32 {
	if v < 0 { return 0 }
	if v > 15 { return 15 }
	return u32(v)
}

m3_run_episode_cpu :: proc "contextless" (tid: u32, tk: M3_Task_32, g: ^hfm.Wire_Graph_208) -> M3_Result_32 {
	n_wires := g.n_wires
	lmode   := tk.latent_kind
	ckind   := tk.credit_kind
	hab     := tk.habitat
	rng     := tk.seed ~ (tid * 0x9E37_79B9 + 0x51ED_270B)
	ticks   := tk.ticks
	wk_flag := tk.conn_flags & 0xFF

	val_a, val_b, hop_a, hop_b, anc_a, anc_b: [7]u32
	shadow, holo_g: [7]u32
	g_wt, g_ctx_a, g_ctx_b, elig1, ef, em, es, pert_pot, coop_ab, solo_a, solo_b, last_anc, last_act, phase_q: [7]u32
	epi_mode: u32 = 0

	for i in u32(0) ..< 7 {
		hop_a[i] = 15
		hop_b[i] = 15
		shadow[i] = hfm.hfm_feistel16_fwd(4, 0x33 + i)
		holo_g[i] = hfm.hfm_ht32_sow(4)
		g_wt[i] = 4
		g_ctx_a[i] = 4
		g_ctx_b[i] = 4
		pert_pot[i] = 4
		last_anc[i] = u32(1) << i
	}

	pipe_sig: [48 * 4]u32
	pipe_anc: [48 * 4]u32
	fb_a, fb_b, fb_t, fb_v: [8]u32

	correct_all, eval_all, correct_post, eval_post, msgs_sent, cred_ops: u32
	sum_ga_reg_a, cnt_reg_a, sum_ga_reg_b, cnt_reg_b, sum_ga_ret_a, cnt_ret_a, coop_hits: u32
	d_fb: u32 = 4 if hab == 1 else 0

	cur_win: u32 = 999
	true_a: u32 = 0
	true_b: u32 = 0
	for t in u32(0) ..< ticks {
		win := t >> 4
		if win != cur_win {
			cur_win = win
			true_a = ((m3_lcg(&rng) >> 12) + win * 5 + 1) & 0xF
			true_b = ((m3_lcg(&rng) >> 16) ~ (win * 7 + 3)) & 0xF
			if true_a == 0 { true_a = 5 }
			if true_b == 0 { true_b = 11 }
			if true_a == true_b { true_b ~= 0x5 }
		}
		obs_a := true_a
		obs_b := true_b
		if hab == 4 && (m3_lcg(&rng) & 7) == 0 { obs_a ~= u32(1) << (m3_lcg(&rng) & 3) }
		if hab == 4 && (m3_lcg(&rng) & 7) == 0 { obs_b ~= u32(1) << (m3_lcg(&rng) & 3) }

		regime: u32 = 0
		if hab == 3 && t >= 48 && t < 96 { regime = 1 }
		target: u32 = 0
		if hab == 3 {
			target = true_a if regime == 0 else true_b
		} else {
			target = (true_a ~ true_b) & 0xF
		}

		if hab == 4 && (t == 40 || t == 80) {
			for i in u32(0) ..< 7 {
				if lmode == 3 {
					flip := u32(1) << ((t + i) & 15)
					holo_g[i] = hfm.hfm_ht32_mend(holo_g[i] ~ flip)
					g_wt[i] = holo_g[i] & 0xF
				} else if lmode == 1 {
					g_wt[i] = hfm.hfm_feistel16_inv(shadow[i], 0x33 + i) & 0xF
				} else {
					g_wt[i] = (g_wt[i] ~ 0xF) & 0xF
				}
			}
		}

		val_a[0] = obs_a; hop_a[0] = 0; anc_a[0] = 1
		val_b[3] = obs_b; hop_b[3] = 0; anc_b[3] = u32(1) << 3
		phase_q[0] = true_a & 7
		phase_q[3] = true_b & 7

		fslot := t & 7
		fb_a[fslot] = true_a
		fb_b[fslot] = true_b
		fb_t[fslot] = target
		fb_v[fslot] = 1

		send_slot := (t + 1) & 3
		for wi in u32(0) ..< n_wires {
			w := g.wires[wi]
			src := w & 0xF
			g_src := g_wt[src]
			p_ok: u32 = 1 if (wk_flag == 4 || lmode != 4) else 0
			p_sig: u32 = 1 if (p_ok != 0 && g_src >= 4) else 0
			s_pack := (val_a[src] & 0xF) |
				((val_b[src] & 0xF) << 4) |
				((hop_a[src] & 0xF) << 8) |
				((hop_b[src] & 0xF) << 12) |
				((p_sig & 1) << 16) |
				((g_src & 0xF) << 20)
			a_pack := ((anc_a[src] & 0x7F) | (u32(1) << src)) |
				(((anc_b[src] & 0x7F) | (u32(1) << src)) << 8)
			idx := (wi << 2) + send_slot
			if p_sig != 0 {
				pipe_sig[idx] = s_pack
				pipe_anc[idx] = a_pack
				msgs_sent += 1
			} else {
				pipe_sig[idx] = 0
				pipe_anc[idx] = 0
			}
		}

		recv_slot := t & 3
		best_ha, best_va, best_aa, best_hb, best_vb, best_ab: [7]u32
		for i in u32(0) ..< 7 {
			age: u32 = 12 if (t & 15) == 0 else 0
			best_ha[i] = 15 if hop_a[i] + age > 15 else hop_a[i] + age
			best_va[i] = val_a[i]; best_aa[i] = anc_a[i]
			best_hb[i] = 15 if hop_b[i] + age > 15 else hop_b[i] + age
			best_vb[i] = val_b[i]; best_ab[i] = anc_b[i]
		}
		for wi in u32(0) ..< n_wires {
			w := g.wires[wi]
			dst := (w >> 4) & 0xF
			idx := (wi << 2) + recv_slot
			s_pack := pipe_sig[idx]
			if s_pack == 0 { continue }
			a_pack := pipe_anc[idx]
			ra := s_pack & 0xF
			rb := (s_pack >> 4) & 0xF
			ha := ((s_pack >> 8) & 0xF) + 1
			hb := ((s_pack >> 12) & 0xF) + 1
			aa := a_pack & 0x7F
			ab := (a_pack >> 8) & 0x7F
			if dst != 0 && ha <= best_ha[dst] && ha < 15 {
				best_ha[dst] = ha
				best_va[dst] = ra
				best_aa[dst] = (best_aa[dst] | aa | (u32(1) << dst)) & 0x7F
			}
			if dst != 3 && hb <= best_hb[dst] && hb < 15 {
				best_hb[dst] = hb
				best_vb[dst] = rb
				best_ab[dst] = (best_ab[dst] | ab | (u32(1) << dst)) & 0x7F
			}
		}
		for i in u32(0) ..< 7 {
			val_a[i] = best_va[i]; hop_a[i] = best_ha[i]; anc_a[i] = best_aa[i]
			val_b[i] = best_vb[i]; hop_b[i] = best_hb[i]; anc_b[i] = best_ab[i]
			last_anc[i] = (anc_a[i] | anc_b[i] | (u32(1) << i)) & 0x7F
			active: u32 = 1 if (hop_a[i] < 15 || hop_b[i] < 15) else 0
			last_act[i] = (val_a[i] ~ val_b[i]) & 0xF

			elig1[i] = ((elig1[i] * 3) >> 2) + (active << 2)
			if elig1[i] > 15 { elig1[i] = 15 }
			ef[i] = (ef[i] >> 1) + (active << 3)
			if ef[i] > 15 { ef[i] = 15 }
			em[i] = ((em[i] * 3) >> 2) + (active << 2)
			if em[i] > 15 { em[i] = 15 }
			es[i] = ((es[i] * 7) >> 3) + (active << 1)
			if es[i] > 15 { es[i] = 15 }
		}

		has_a: u32 = 1 if (hop_a[6] < 15 && g_wt[0] >= 4) else 0
		has_b: u32 = 1 if (hop_b[6] < 15 && g_wt[3] >= 4) else 0
		pred: u32 = 0
		if hab == 3 {
			if has_a != 0 && has_b != 0 {
				pred = val_a[6] if g_wt[0] >= g_wt[3] else val_b[6]
			} else if has_a != 0 {
				pred = val_a[6]
			} else if has_b != 0 {
				pred = val_b[6]
			}
		} else {
			if has_a != 0 && has_b != 0 {
				pred = (val_a[6] ~ val_b[6]) & 0xF
			} else if has_a != 0 {
				pred = val_a[6]
			} else if has_b != 0 {
				pred = val_b[6]
			}
		}
		if hab == 4 && lmode == 4 && wk_flag != 4 {
			pred = 0x10
		}

		ok: u32 = 1 if pred == target else 0
		if t >= 16 {
			eval_all += 1
			correct_all += ok
			in_post := false
			if hab <= 2 && t >= 64 { in_post = true }
			if hab == 3 && t >= 96 { in_post = true }
			if hab == 4 && ((t >= 42 && t < 64) || t >= 82) { in_post = true }
			if in_post {
				eval_post += 1
				correct_post += ok
			}
		}

		if t >= 32 && t < 48 {
			sum_ga_reg_a += g_wt[0]; cnt_reg_a += 1
		} else if t >= 80 && t < 96 {
			sum_ga_reg_b += g_wt[0]; cnt_reg_b += 1
		} else if t >= 112 {
			sum_ga_ret_a += g_wt[0]; cnt_ret_a += 1
		}

		if t >= d_fb {
			rf := (t - d_fb) & 7
			if fb_v[rf] != 0 {
				fta := fb_a[rf]; ftb := fb_b[rf]; ftt := fb_t[rf]
				hit_a: u32 = 1 if fta == ftt else 0
				hit_b: u32 = 1 if ftb == ftt else 0
				hit_ab: u32 = 1 if (fta ~ ftb) == ftt else 0
				win_mask := last_anc[6]

				for i in u32(0) ..< 7 {
					delta: i32 = 0
					on_anc := (win_mask >> i) & 1

					if ckind == 0 {
						if hab == 3 {
							if i == 0 { delta = 2 if hit_a != 0 else -2 }
							else if i == 3 { delta = 2 if hit_b != 0 else -2 }
						} else {
							if (i == 0 || i == 3 || i == 6) && ok != 0 { delta = 1 }
							if i == 0 && has_a == 0 { delta = 1 }
							if i == 3 && has_b == 0 { delta = 1 }
						}
						cred_ops += 1
					} else if ckind == 1 {
						delta = 1 if ok != 0 else -1
						cred_ops += 1
					} else if ckind == 2 {
						if elig1[i] >= 6 {
							delta = 1 if ok != 0 else -1
							if hab == 3 {
								if i == 0 { delta = 2 if hit_a != 0 else -1 }
								if i == 3 { delta = 2 if hit_b != 0 else -1 }
							}
						}
						cred_ops += 1
					} else if ckind == 3 {
						if on_anc != 0 {
							if hab == 3 {
								if i == 0 { delta = 2 if hit_a != 0 else -2 }
								else if i == 3 { delta = 2 if hit_b != 0 else -2 }
								else { delta = 1 if ok != 0 else 0 }
							} else {
								if ok != 0 { delta = 2 }
								else if d_fb == 0 { delta = -1 }
								else { delta = 1 }
							}
						}
						cred_ops += 1
					} else if ckind == 4 {
						tr := em[i] if d_fb >= 4 else ef[i]
						if tr >= 4 && (on_anc != 0 || es[i] >= 8) {
							if hab == 3 {
								if i == 0 { delta = 2 if hit_a != 0 else -2 }
								else if i == 3 { delta = 2 if hit_b != 0 else -2 }
								else { delta = 1 if ok != 0 else 0 }
							} else {
								delta = 2 if ok != 0 else 0
							}
						}
						cred_ops += 1
					} else if ckind == 5 {
						probe_gain: i32 = 2 if lmode == 1 else 1
						local_hit: u32 = ok
						if i == 0 { local_hit = hit_a }
						else if i == 3 { local_hit = hit_b }
						if local_hit != 0 {
							pert_pot[i] = m3_clamp_u4(i32(pert_pot[i]) + probe_gain)
							delta = 2
						} else if hab == 3 && (i == 0 || i == 3) {
							pert_pot[i] = m3_clamp_u4(i32(pert_pot[i]) - 1)
							delta = -2
						} else if pert_pot[i] >= 6 && ok != 0 {
							delta = 1
						}
						cred_ops += 1 if lmode == 1 else 2
					} else if ckind == 6 {
						if hit_a != 0 { solo_a[i] = m3_clamp_u4(i32(solo_a[i]) + 1) }
						if hit_b != 0 { solo_b[i] = m3_clamp_u4(i32(solo_b[i]) + 1) }
						if hit_ab != 0 && hit_a == 0 && hit_b == 0 && on_anc != 0 {
							coop_ab[i] = m3_clamp_u4(i32(coop_ab[i]) + 2)
							delta = 2
							if i == 0 || i == 3 { coop_hits += 1 }
						} else if hab == 3 {
							if i == 0 { delta = 2 if hit_a != 0 else -2 }
							else if i == 3 { delta = 2 if hit_b != 0 else -2 }
						} else if coop_ab[i] >= 4 && on_anc != 0 {
							delta = 1
						}
						cred_ops += 2
					} else {
						tr := em[i] if d_fb >= 4 else ef[i]
						if on_anc != 0 && tr >= 4 {
							if hab == 3 {
								if i == 0 { delta = 3 if hit_a != 0 else -3 }
								else if i == 3 { delta = 3 if hit_b != 0 else -3 }
								else { delta = 1 if ok != 0 else 0 }
							} else if hit_ab != 0 && hit_a == 0 && hit_b == 0 {
								coop_ab[i] = m3_clamp_u4(i32(coop_ab[i]) + 2)
								pert_pot[i] = m3_clamp_u4(i32(pert_pot[i]) + 1)
								delta = 3
								if i == 0 || i == 3 { coop_hits += 1 }
							} else if ok != 0 {
								delta = 2
							}
						}
						cred_ops += 2
					}

					if lmode == 2 && hab == 3 {
						if ok == 0 && i == 0 && (t == 48 || t == 96) { epi_mode ~= 1 }
						if epi_mode == 0 {
							g_ctx_a[i] = m3_clamp_u4(i32(g_ctx_a[i]) + delta)
							g_wt[i] = g_ctx_a[i]
						} else {
							g_ctx_b[i] = m3_clamp_u4(i32(g_ctx_b[i]) + delta)
							g_wt[i] = g_ctx_b[i]
						}
					} else {
						g_wt[i] = m3_clamp_u4(i32(g_wt[i]) + delta)
					}

					if lmode == 1 { shadow[i] = hfm.hfm_feistel16_fwd(g_wt[i], 0x33 + i) }
					if lmode == 3 { holo_g[i] = hfm.hfm_ht32_sow(g_wt[i]) }
				}
			}
		}
	}

	// cnt_reg_a == 16, cnt_reg_b == 16, cnt_ret_a == 16 (exact >> 4, zero div!)
	ra := (sum_ga_reg_a >> 4) if cnt_reg_a == 16 else 0
	rb := (sum_ga_reg_b >> 4) if cnt_reg_b == 16 else 0
	rc := (sum_ga_ret_a >> 4) if cnt_ret_a == 16 else 0
	cs := u32(255) if coop_hits > 255 else coop_hits

	dig: u32 = 0x811C_9DC5
	for i in u32(0) ..< 7 {
		dig = (dig ~ (g_wt[i] | (pert_pot[i] << 8) | (coop_ab[i] << 16) | (last_anc[i] << 24))) * 16777619
	}

	return M3_Result_32{
		correct_all   = correct_all,
		eval_all      = eval_all,
		correct_post  = correct_post,
		eval_post     = eval_post,
		resp_a_b_pack = (ra & 0xFF) | ((rb & 0xFF) << 8) | ((rc & 0xFF) << 16) | ((cs & 0xFF) << 24),
		msgs_sent     = msgs_sent,
		cred_ops      = cred_ops,
		state_digest  = dig,
	}
}

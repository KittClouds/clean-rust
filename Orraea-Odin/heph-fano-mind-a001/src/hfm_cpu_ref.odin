package heph_fano_mind

// ============================================================================
// HEPH-FANO-MIND-A001 · Authoritative Bit-Exact Integer CPU Reference
// Zero floats, zero `do`, zero `/` or `%`. Matches `fano_mind_factorial.comp`.
// ============================================================================

@(private)
hfm_lcg :: #force_inline proc "contextless" (s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

@(private)
hfm_pop4 :: #force_inline proc "contextless" (x: u32) -> u32 {
	return (x & 1) + ((x >> 1) & 1) + ((x >> 2) & 1) + ((x >> 3) & 1)
}

@(private)
hfm_mod7_u8 :: #force_inline proc "contextless" (v: u32) -> u32 {
	x := v & 0xFF
	for x >= 56 { x -= 56 }
	for x >= 7  { x -= 7 }
	return x
}

hfm_ht32_sow :: proc "contextless" (b: u32) -> u32 {
	row := b & 0xFF
	sh: u32 = 0
	for y in u32(0) ..< 4 {
		sh |= row << (y << 3)
		l := ((row << 1) & 0xFE) | ((row >> 7) & 1)
		r := ((row >> 1) & 0x7F) | ((row & 1) << 7)
		row = (row ~ l ~ r) & 0xFF
	}
	return sh
}

hfm_ht32_broken :: #force_inline proc "contextless" (w: u32) -> u32 {
	l := ((w << 1) & 0xFEFE_FEFE) | ((w >> 7) & 0x0101_0101)
	r := ((w >> 1) & 0x7F7F_7F7F) | ((w << 7) & 0x8080_8080)
	dn := (w >> 8) | (w << 24)
	return w ~ l ~ r ~ dn
}

hfm_ht32_mend :: proc "contextless" (w_in: u32) -> u32 {
	w := w_in
	for _ in 0 ..< 3 {
		br := hfm_ht32_broken(w)
		if br == 0 { break }
		br_l := ((br << 1) & 0xFEFE_FEFE) | ((br >> 7) & 0x0101_0101)
		br_r := ((br >> 1) & 0x7F7F_7F7F) | ((br << 7) & 0x8080_8080)
		br_u := (br << 8) | (br >> 24)
		maj3 := (br & br_l & br_r) | (br & br_l & br_u) | (br & br_r & br_u) | (br_l & br_r & br_u)
		if maj3 == 0 { break }
		w ~= maj3
	}
	return w
}

@(private)
hfm_qst_bit_integrate :: proc "contextless" (conf_pack: ^u32, obs4, allow_learn: u32) -> u32 {
	out4: u32 = 0
	for b in u32(0) ..< 4 {
		sh := b << 2
		c := (conf_pack^ >> sh) & 15
		if allow_learn != 0 {
			if ((obs4 >> b) & 1) != 0 {
				if c < 15 { c += 2 }
				if c > 15 { c = 15 }
			} else {
				c = (c - 2) if c >= 2 else 0
			}
			conf_pack^ = (conf_pack^ & ~(u32(15) << sh)) | (c << sh)
		}
		if c >= 8 { out4 |= u32(1) << b }
	}
	return out4
}

hfm_feistel16_fwd :: #force_inline proc "contextless" (x, key: u32) -> u32 {
	lo := x & 0xFF
	hi := (x >> 8) & 0xFF
	f1 := ((lo * 5 + key + 17) ~ (lo >> 3)) & 0xFF
	nlo := hi ~ f1
	f2 := ((nlo * 7 + (key >> 2) + 31) ~ (nlo >> 2)) & 0xFF
	nhi := lo ~ f2
	return (nhi << 8) | nlo
}

hfm_feistel16_inv :: #force_inline proc "contextless" (y, key: u32) -> u32 {
	nlo := y & 0xFF
	nhi := (y >> 8) & 0xFF
	f2 := ((nlo * 7 + (key >> 2) + 31) ~ (nlo >> 2)) & 0xFF
	lo := nhi ~ f2
	f1 := ((lo * 5 + key + 17) ~ (lo >> 3)) & 0xFF
	hi := nlo ~ f1
	return (hi << 8) | lo
}

hfm_octant_measure :: #force_inline proc "contextless" (dr: u32) -> u32 {
	r := dr & 7
	if r == 0 || r == 1 || r == 7 { return 2 }
	if r == 3 || r == 4 || r == 5 { return 0 }
	return 1
}

hfm_run_episode_cpu :: proc "contextless" (tid: u32, tk: Task_Spec_32, g: ^Wire_Graph_208) -> Cell_Result_32 {
	n_wires := g.n_wires
	lmode := tk.latent_kind
	hab := tk.habitat
	rng := tk.seed ~ (tid * 0x9E37_79B9 + 0x51ED_270B)
	ticks := tk.ticks
	ablate_flags := (tk.conn_flags >> 24) & 0xFF
	allow_learn: u32 = 1 if (ablate_flags & 1) == 0 else 0

	vis_a, vis_b, know, law_est, phase, hop_a, hop_b: [7]u32
	shadow, mask_g, holo_sh, qst_conf, q_phase: [7]u32
	qst_law_stk: u32 = 0
	for i in u32(0) ..< 7 {
		hop_a[i] = 0 if i == 0 else 7
		hop_b[i] = 0 if i == 3 else 7
		shadow[i] = hfm_feistel16_fwd(0, i + 1)
		holo_sh[i] = hfm_ht32_sow(0)
		qst_conf[i] = 0x8888_8888
		q_phase[i] = 8 if i == 0 else 0
	}

	pipe: [384]u32
	cur_a, cur_b, cur_world: u32
	correct_all, eval_all, correct_ret, eval_ret: u32
	msgs_sent, crc_or_rep, abstains: u32

	for t in u32(0) ..< ticks {
		if (t & 15) == 0 {
			rv := hfm_lcg(&rng)
			cur_a = (rv >> 16) & 15
			cur_b = (rv >> 20) & 15
			cur_world = (rv >> 24) & 1
		}

		regime: u32 = 1 if (hab == 2 && t >= 48 && t < 96) else 0
		target: u32 = 0
		if hab == 2 {
			target = ((cur_a ~ cur_b ~ 5) & 15) if regime == 0 else ((cur_a + cur_b + 3) & 15)
		} else if hab == 5 {
			target = ((cur_a ~ cur_b) ~ (u32(15) if cur_world != 0 else u32(0))) & 15
		} else {
			target = ((cur_a ~ cur_b) + hfm_pop4(cur_a & cur_b)) & 15
		}

		obs_a, obs_b := cur_a, cur_b
		mask_a, mask_b: u32 = 0, 0
		if hab == 1 {
			for bit in u32(0) ..< 4 {
				if ((hfm_lcg(&rng) >> 24) & 3) == 0 { obs_a ~= u32(1) << bit }
				if ((hfm_lcg(&rng) >> 24) & 3) == 0 { obs_b ~= u32(1) << bit }
			}
		} else if hab == 3 {
			if (t & 15) >= 8  { mask_a = 1 }
			if (t & 15) >= 10 { mask_b = 1 }
		}

		in_ph_a: u32 = 4 if (hab == 5 && cur_world != 0) else 0
		send_clear_a, send_clear_b: u32 = 0, 0

		if mask_a == 0 {
			if lmode == 3 {
				lo_c := qst_conf[0] & 0xFFFF
				vis_a[0] = hfm_qst_bit_integrate(&lo_c, obs_a, allow_learn)
				qst_conf[0] = (qst_conf[0] & 0xFFFF_0000) | lo_c
				holo_sh[0] = hfm_ht32_sow((vis_b[0] << 4) | vis_a[0])
			} else {
				vis_a[0] = obs_a
			}
			know[0] |= 1
			if lmode == 2 { mask_g[0] = (mask_g[0] & ~u32(15)) | vis_a[0] }
			if lmode == 4 { q_phase[0] = 8 | (in_ph_a & 7) }
			if lmode == 1 { shadow[0] = hfm_feistel16_fwd(vis_a[0] | (vis_b[0] << 4), 1) }
		} else {
			if lmode == 2 {
				vis_a[0] = mask_g[0] & 15
				know[0] |= 1
			} else if lmode == 1 {
				vis_a[0] = hfm_feistel16_inv(shadow[0], 1) & 15
				know[0] |= 1
			} else {
				know[0] &= ~u32(1)
				send_clear_a = 1
			}
		}

		if mask_b == 0 {
			if lmode == 3 {
				hi_c := (qst_conf[3] >> 16) & 0xFFFF
				vis_b[3] = hfm_qst_bit_integrate(&hi_c, obs_b, allow_learn)
				qst_conf[3] = (qst_conf[3] & 0x0000_FFFF) | (hi_c << 16)
				holo_sh[3] = hfm_ht32_sow((vis_b[3] << 4) | vis_a[3])
			} else {
				vis_b[3] = obs_b
			}
			know[3] |= 2
			if lmode == 2 { mask_g[3] = (mask_g[3] & ~u32(0xF0)) | (vis_b[3] << 4) }
			if lmode == 1 { shadow[3] = hfm_feistel16_fwd(vis_a[3] | (vis_b[3] << 4), 4) }
		} else {
			if lmode == 2 {
				vis_b[3] = (mask_g[3] >> 4) & 15
				know[3] |= 2
			} else if lmode == 1 {
				vis_b[3] = (hfm_feistel16_inv(shadow[3], 4) >> 4) & 15
				know[3] |= 2
			} else {
				know[3] &= ~u32(2)
				send_clear_b = 1
			}
		}

		if hab == 4 && ((t >= 40 && t <= 42) || (t >= 88 && t <= 90) || (t >= 104 && t <= 106)) {
			for s in u32(0) ..< 3 {
				idx := u32(6) if s == 0 else hfm_mod7_u8(hfm_lcg(&rng) >> 24)
				flip_bits := u32(1) << ((hfm_lcg(&rng) >> 24) & 3)
				vis_a[idx] ~= flip_bits
				vis_b[idx] ~= ((flip_bits << 1) & 15)
				holo_sh[idx] ~= (u32(1) << ((hfm_lcg(&rng) >> 24) & 31))
			}
		}

		if (ablate_flags & 2) == 0 {
			if lmode == 1 {
				for i in u32(0) ..< 7 {
					if know[i] != 0 {
						dec := hfm_feistel16_inv(shadow[i], i + 1)
						sa := dec & 15; sb := (dec >> 4) & 15
						if sa != vis_a[i] || sb != vis_b[i] {
							vis_a[i] = sa; vis_b[i] = sb
							crc_or_rep += 1
						}
					}
				}
			} else if lmode == 3 {
				for i in u32(0) ..< 7 {
					if hfm_ht32_broken(holo_sh[i]) != 0 {
						healed := hfm_ht32_mend(holo_sh[i])
						if hfm_ht32_broken(healed) == 0 {
							holo_sh[i] = healed
							vis_a[i] = healed & 15
							vis_b[i] = (healed >> 4) & 15
							crc_or_rep += 1
						}
					}
				}
			}
		}

		next_a_sum, next_b_sum, next_a_cnt, next_b_cnt: [7]u32
		best_ha, best_hb, clear_a_in, clear_b_in: [7]u32
		next_ph_x, next_ph_y, next_ph_cnt: [7]u32
		for i in 0 ..< 7 {
			best_ha[i] = 7; best_hb[i] = 7
			next_ph_x[i] = 128; next_ph_y[i] = 128
		}

		for wi in u32(0) ..< n_wires {
			wp := g.wires[wi]
			src := wp & 15
			dst := (wp >> 4) & 15
			wkind := (wp >> 8) & 15
			width := (wp >> 12) & 15
			delay := (wp >> 16) & 15
			if delay == 0 { delay = 1 }
			if delay > 7 { delay = 7 }

			in_slot  := (wi << 3) + ((t + delay) & 7)
			out_slot := (wi << 3) + (t & 7)

			clrA: u32 = send_clear_a if src == 0 else (1 if ((know[src] & 1) == 0 && hab == 3 && (t & 15) >= 8) else 0)
			clrB: u32 = send_clear_b if src == 3 else (1 if ((know[src] & 2) == 0 && hab == 3 && (t & 15) >= 10) else 0)

			if know[src] != 0 || clrA != 0 || clrB != 0 {
				ha_out: u32 = (hop_a[src] + 1) if hop_a[src] < 6 else 7
				hb_out: u32 = (hop_b[src] + 1) if hop_b[src] < 6 else 7
				pkt := u32(1) | ((know[src] & 3) << 1) | (clrA << 3) | (vis_a[src] << 4) | (vis_b[src] << 8) |
					((ha_out & 7) << 12) | ((q_phase[src] & 7) << 15) | ((hb_out & 7) << 18) |
					(((q_phase[src] >> 3) & 1) << 21) | (clrB << 22)
				msgs_sent += width

				err_bits: u32 = 0
				if hab == 1 {
					if ((hfm_lcg(&rng) >> 24) & 7) == 0 { err_bits += 1 }
					if width >= 2 {
						if ((hfm_lcg(&rng) >> 24) & 7) != 0 { err_bits = 0 }
					}
					if ((hfm_lcg(&rng) >> 24) & 31) == 0 { err_bits = 2 }
				}
				if err_bits > 0 {
					if wkind == 1 {
						pkt = 0; crc_or_rep += 1
					} else if wkind == 4 {
						if err_bits == 1 && (ablate_flags & 2) == 0 { crc_or_rep += 1 }
						else { pkt = 0; abstains += 1 }
					} else if wkind == 3 {
						if ((hfm_lcg(&rng) >> 24) & 3) != 0 { pkt = 0; crc_or_rep += 1 }
						else { pkt ~= u32(1) << (4 + ((hfm_lcg(&rng) >> 24) & 7)) }
					} else {
						pkt ~= u32(1) << (4 + ((hfm_lcg(&rng) >> 24) & 7))
					}
				}
				if lmode == 4 && wkind != 4 {
					pkt &= ~(u32(1) << 21)
				}
				pipe[in_slot] = pkt
			} else {
				pipe[in_slot] = 0
			}

			rp := pipe[out_slot]
			if (rp & 1) != 0 {
				rhasA := (rp >> 1) & 1
				rhasB := (rp >> 2) & 1
				rclrA := (rp >> 3) & 1
				ra    := (rp >> 4) & 15
				rb    := (rp >> 8) & 15
				rha   := (rp >> 12) & 7
				rph   := (rp >> 15) & 7
				rhb   := (rp >> 18) & 7
				rcoh  := (rp >> 21) & 1
				rclrB := (rp >> 22) & 1

				if rclrA != 0 && rha <= best_ha[dst] { clear_a_in[dst] = 1 }
				if rclrB != 0 && rhb <= best_hb[dst] { clear_b_in[dst] = 1 }

				wt: u32 = 2 if (wkind == 2 || width >= 2) else 1
				if rhasA != 0 && rha <= best_ha[dst] {
					if rha < best_ha[dst] {
						best_ha[dst] = rha
						next_a_sum[dst] = 0; next_a_cnt[dst] = 0
						next_ph_x[dst] = 128; next_ph_y[dst] = 128; next_ph_cnt[dst] = 0
					}
					for b in u32(0) ..< 4 {
						if ((ra >> b) & 1) != 0 { next_a_sum[dst] += wt << (b << 3) }
					}
					next_a_cnt[dst] += wt
					if lmode == 4 && rcoh != 0 {
						dx: u32 = 4 if rph == 0 else (3 if (rph == 1 || rph == 7) else (2 if (rph == 2 || rph == 6) else (1 if (rph == 3 || rph == 5) else 0)))
						dy: u32 = 4 if rph == 2 else (3 if (rph == 1 || rph == 3) else (2 if (rph == 0 || rph == 4) else (1 if (rph == 5 || rph == 7) else 0)))
						next_ph_x[dst] = next_ph_x[dst] + dx - 2
						next_ph_y[dst] = next_ph_y[dst] + dy - 2
						next_ph_cnt[dst] += 1
					}
				}
				if rhasB != 0 && rhb <= best_hb[dst] {
					if rhb < best_hb[dst] {
						best_hb[dst] = rhb
						next_b_sum[dst] = 0; next_b_cnt[dst] = 0
					}
					for b in u32(0) ..< 4 {
						if ((rb >> b) & 1) != 0 { next_b_sum[dst] += wt << (b << 3) }
					}
					next_b_cnt[dst] += wt
				}
			}
		}

		for i in u32(0) ..< 7 {
			if i != 0 {
				if next_a_cnt[i] > 0 {
					hop_a[i] = best_ha[i]
					ma: u32 = 0; thr := next_a_cnt[i]
					for b in u32(0) ..< 4 {
						ones := (next_a_sum[i] >> (b << 3)) & 0xFF
						if (ones << 1) > thr { ma |= u32(1) << b }
						else if (ones << 1) == thr { ma |= vis_a[i] & (u32(1) << b) }
					}
					vis_a[i] = ma
					know[i] |= 1
					if lmode == 2 { mask_g[i] = (mask_g[i] & ~u32(15)) | vis_a[i] }
					if lmode == 4 {
						if next_ph_cnt[i] == 0 { q_phase[i] = 0 }
						else if next_ph_x[i] > 128 { q_phase[i] = 8 }
						else if next_ph_x[i] < 128 { q_phase[i] = 12 }
						else { q_phase[i] = 10 }
					}
				} else if clear_a_in[i] != 0 {
					if lmode == 2 { vis_a[i] = mask_g[i] & 15; know[i] |= 1 }
					else if lmode == 1 { vis_a[i] = hfm_feistel16_inv(shadow[i], i + 1) & 15; know[i] |= 1 }
					else { know[i] &= ~u32(1) }
				}
			}
			if i != 3 {
				if next_b_cnt[i] > 0 {
					hop_b[i] = best_hb[i]
					mb: u32 = 0; thr := next_b_cnt[i]
					for b in u32(0) ..< 4 {
						ones := (next_b_sum[i] >> (b << 3)) & 0xFF
						if (ones << 1) > thr { mb |= u32(1) << b }
						else if (ones << 1) == thr { mb |= vis_b[i] & (u32(1) << b) }
					}
					vis_b[i] = mb
					know[i] |= 2
					if lmode == 2 { mask_g[i] = (mask_g[i] & ~u32(0xF0)) | (vis_b[i] << 4) }
				} else if clear_b_in[i] != 0 {
					if lmode == 2 { vis_b[i] = (mask_g[i] >> 4) & 15; know[i] |= 2 }
					else if lmode == 1 { vis_b[i] = (hfm_feistel16_inv(shadow[i], i + 1) >> 4) & 15; know[i] |= 2 }
					else { know[i] &= ~u32(2) }
				}
			}
			if lmode == 1 && know[i] != 0 {
				shadow[i] = hfm_feistel16_fwd(vis_a[i] | (vis_b[i] << 4), i + 1)
			} else if lmode == 3 && know[i] != 0 {
				holo_sh[i] = hfm_ht32_sow((vis_b[i] << 4) | vis_a[i])
			}
		}

		pred: u32 = 0; did_abstain: u32 = 0
		if (know[6] & 3) != 3 {
			did_abstain = 1; abstains += 1
		} else {
			pa, pb := vis_a[6], vis_b[6]
			if hab == 2 {
				active_law := ((mask_g[6] >> 8) & 1) if lmode == 2 else law_est[6]
				pred = ((pa ~ pb ~ 5) & 15) if active_law == 0 else ((pa + pb + 3) & 15)
			} else if hab == 5 {
				if lmode == 4 {
					if ((q_phase[6] >> 3) & 1) == 0 {
						did_abstain = 1; abstains += 1
					} else {
						meas := hfm_octant_measure(q_phase[6] & 7)
						if meas == 1 { did_abstain = 1; abstains += 1 }
						else { pred = ((pa ~ pb) ~ (u32(15) if meas == 0 else u32(0))) & 15 }
					}
				} else {
					pred = (pa ~ pb) & 15
				}
			} else {
				pred = ((pa ~ pb) + hfm_pop4(pa & pb)) & 15
			}
		}

		if t >= 16 {
			eval_all += 1
			ok: u32 = 1 if (did_abstain == 0 && pred == target) else 0
			correct_all += ok
			in_win: u32 = 0
			if hab == 2 && t >= 96 && t < 112 { in_win = 1 }
			else if hab == 3 && (mask_a != 0 || mask_b != 0) { in_win = 1 }
			else if hab == 4 && ((t >= 40 && t <= 45) || (t >= 88 && t <= 93) || (t >= 104 && t <= 109)) { in_win = 1 }
			else if hab == 5 && cur_world == 1 { in_win = 1 }
			else if (hab == 0 || hab == 1) && t >= 64 { in_win = 1 }
			if in_win != 0 { eval_ret += 1; correct_ret += ok }
		}

		if hab == 2 && allow_learn != 0 && (know[6] & 3) == 3 {
			p0 := (vis_a[6] ~ vis_b[6] ~ 5) & 15
			p1 := (vis_a[6] + vis_b[6] + 3) & 15
			if lmode == 2 {
				ag := (mask_g[6] >> 8) & 1
				cur_p := p0 if ag == 0 else p1
				alt_p := p1 if ag == 0 else p0
				if cur_p != target && alt_p == target { mask_g[6] ~= u32(1) << 8 }
			} else if lmode == 3 {
				cur_p := p0 if law_est[6] == 0 else p1
				if cur_p != target {
					qst_law_stk += 1
					if qst_law_stk >= 4 { law_est[6] ~= 1; qst_law_stk = 0 }
				} else { qst_law_stk = 0 }
			} else {
				cur_p := p0 if law_est[6] == 0 else p1
				stk := (phase[6] >> 4) & 15
				if cur_p != target {
					stk += 1
					if stk >= 3 { law_est[6] ~= 1; stk = 0 }
				} else { stk = 0 }
				phase[6] = (phase[6] & 15) | ((stk & 15) << 4)
			}
		}
	}

	dig: u32 = 0x811C_9DC5
	for i in 0 ..< 7 {
		dig = (dig ~ (vis_a[i] | (vis_b[i] << 4) | (know[i] << 8) | (q_phase[i] << 12))) * 1677_7619
	}
	dig = (dig ~ correct_all ~ (correct_ret << 16)) * 1677_7619
	return Cell_Result_32{correct_all, eval_all, correct_ret, eval_ret, msgs_sent, crc_or_rep, abstains, dig}
}

hfm_run_batch_cpu :: proc "contextless" (tasks: []Task_Spec_32, graphs: []Wire_Graph_208, out: []Cell_Result_32) {
	for i in 0 ..< len(tasks) {
		out[i] = hfm_run_episode_cpu(u32(i), tasks[i], &graphs[tasks[i].graph_idx])
	}
}

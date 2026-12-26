package cytocap_a001

// ============================================================================
// CYTOCAP-A001 · Developmental Computational Tissue: A_t = (P_t, K_t, C_t, W_t)
//   Tests:
//     M0: 15-wire OUROBOROS_Y baseline
//     M1: 1-wire + living 7x7 PHYSIS mycelium (no CAP)
//     M2: Static pre-assigned ON_TOP 2-CAP (with 100% HONEST total-comm billing!)
//     M3: Pylara's Hybrid (Weight-gated Dorsal + Evidence-gated Perpendicular CAP)
//     M4: Green One's Adaptive C_t (1 CAP starting with BLANK constituency)
//     M5: Luz's Competing CAPs (2 symmetric blank CAPs competing for tissue!)
//     M6: Luz's Mitosis CAP (starts as 1 CAP, autonomously DIVIDES on conflict!)
//   Plus:
//     T_THESEUS: Mid-episode destructive replacement of 3/7 organs (t=64) to test
//                whether collective competence survives in (K_t, C_t)!
//   HONEST COMMUNICATION ACCOUNTING:
//     Every single explicit wire read, mycelium delivery, CAP member read, and
//     CAP member write is billed in `total_comm_ops` (zero unbilled shortcuts!).
//   Standalone under Orraea-Odin/cytocap-a001/.
//   Zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// ============================================================================

CYTO_TICKS :: u32(128)
CYTO_SEEDS :: u32(128) // 128 seeds * 16 hab/noise * 7 arms = 14,336 episodes (+ Theseus sweep)

Arm_Stats :: struct {
	arm_id:          u32,
	clean7_hits:     u64,
	noisy7_hits:     u64,
	h5_clean_hits:   u64,
	hab_clean_hits:  [8]u64,
	hab_noisy_hits:  [8]u64,
	// Honest total communication accounting (zero unbilled shortcuts!)
	wire_reads_sum:  u64,
	myc_deliv_sum:   u64,
	cap_comm_sum:    u64, // exact CAP reads + CAP writes!
	total_comm_sum:  u64, // wire_reads + myc_deliv + cap_comm
	// Developmental tissue metrics (C_t)
	mitosis_sum:     u64, // autonomous CAP divisions
	comm_div_sum:    u64, // |membership(CAP0) XOR membership(CAP1)| at ep end (0..7)
	active_mem_sum:  u64, // mean active CAP members per tick
	// Theseus mid-episode organ-replacement survival (post-wipe t=64..127 on Clean-7)
	theseus_post_hits: u64,
	theseus_post_den:  u64,
	episodes:        u64,
}

Cyto_Full_Report :: struct {
	arms:        [7]Arm_Stats,
	neg_clamps:  u32,
	origin_root: u64,
}

@(private)
lcg :: #force_inline proc "contextless" (s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

@(private)
iabs32 :: #force_inline proc "contextless" (x: i32) -> u32 {
	return u32(-x if x < 0 else x)
}

@(private)
sf_role :: #force_inline proc "contextless" (u: u32) -> u32 {
	r := [7]u32{6, 9, 2, 10, 7, 3, 8}
	return r[u]
}

@(private)
is_mem :: #force_inline proc "contextless" (role: u32) -> bool { return role == 8 || role == 9 }
@(private)
is_ctx :: #force_inline proc "contextless" (role: u32) -> bool { return role == 4 || role == 10 }

@(private)
ouroboros_in_mask :: proc "contextless" (u: u32) -> u32 {
	role := sf_role(u)
	pred := u32(6) if u == 0 else (u - 1)
	m := u32(1) << pred
	if u == 2 { m |= u32(1) | (u32(1) << 1) }
	for s := u32(0); s < 7; s += 1 {
		sr := sf_role(s)
		if role == 7 && (sr == 2 || sr == 6) { m |= u32(1) << s }
		if role == 2 && sr == 7 { m |= u32(1) << s }
		if is_mem(role) && is_ctx(sr) { m |= u32(1) << s }
		if is_ctx(role) && is_mem(sr) { m |= u32(1) << s }
	}
	m &= ~(u32(1) << u)
	return m
}

@(private)
eval_base4 :: #force_inline proc "contextless" (lid, x_raw, xp_raw: u32) -> u32 {
	x := i32(x_raw) - 8
	if lid == 0 { return x_raw & 7 }
	if lid == 1 { return (7 - (x_raw & 7)) & 7 }
	if lid == 2 { return (x_raw ~ xp_raw) & 7 }
	if lid == 3 { return ((u32(x * x) >> 2) + (xp_raw & 3)) & 7 }
	return 0
}

@(private)
exec_nemesis :: #force_inline proc "contextless" (code, x_raw, xp_raw: u32) -> u32 {
	op1 := (code >> 4) & 3; arg1 := (code >> 2) & 3; op2 := code & 3
	rhs1: u32 = 0
	if arg1 == 0 { rhs1 = xp_raw & 7 } else if arg1 == 1 { rhs1 = (xp_raw >> 1) & 7 } else if arg1 == 2 { rhs1 = 3 } else { rhs1 = 5 }
	r := x_raw & 7
	if op1 == 0 { r = (r + rhs1) & 7 } else if op1 == 1 { r = (r ~ rhs1) & 7 } else if op1 == 2 { r = (r + 8 - rhs1) & 7 } else { r = ((r >> 1) + rhs1) & 7 }
	if op2 == 0 { r = (r + 1) & 7 } else if op2 == 1 { r = (r ~ 5) & 7 } else if op2 == 2 { r = (7 - r) & 7 } else { r = (r + (xp_raw & 3)) & 7 }
	return r
}

@(private)
eval_prog :: #force_inline proc "contextless" (pid, x_raw, xp_raw: u32) -> u32 {
	if pid < 4 { return eval_base4(pid, x_raw, xp_raw) }
	if pid >= 64 { return exec_nemesis(pid - 64, x_raw, xp_raw) }
	if pid >= 16 && pid < 32 {
		c := pid - 16
		return eval_base4((c >> 2) & 3, x_raw, xp_raw) if x_raw >= 8 else eval_base4(c & 3, x_raw, xp_raw)
	}
	return 0
}

@(private)
branch_at :: #force_inline proc "contextless" (pm, ctx3, x_raw, tick_k: u32) -> u32 {
	if pm == 1 { return ctx3 }
	if pm == 2 { return 1 if x_raw >= 8 else 0 }
	if pm == 3 { return tick_k & 1 }
	return 0
}

@(rodata)
ISLAND_CELLS := [7]u32{0, 3, 6, 42, 44, 46, 48}

Cap_Unit :: struct {
	law:      u32,
	lag:      u32,
	pmode:    u32,
	ctx:      [3]u32,
	conf:     u32,
	active:   bool,
	// Adaptive constituency membership affinity C_t[c][u] in [0..15] (active member iff >= 6!)
	mem:      [7]u32,
	conflict: u32, // accumulated internal conflict counter (drives mitosis in M6!)
}

@(private)
step_mycelium_7x7 :: proc "contextless" (
	gu: ^[49]u32,
	gtag: ^[49]u8,
	gkh: ^[42]u32,
	gkv: ^[42]u32,
	t: u32,
	neg_clamps: ^u32,
) {
	du: [49]i32
	best_in: [49]u32
	new_tag := gtag^
	for r := 0; r < 7; r += 1 {
		row := r * 7; hrow := r * 6
		for c := 0; c < 6; c += 1 {
			i0 := row + c; i1 := i0 + 1; idx := hrow + c
			diff := i32(gu[i0]) - i32(gu[i1]); ad := iabs32(diff); ke := gkh[idx]
			fm := (ke * ad) >> 9
			if diff > 0 {
				du[i0] -= i32(fm); du[i1] += i32(fm)
				if fm > best_in[i1] && gtag[i0] < 7 { best_in[i1] = fm; new_tag[i1] = gtag[i0] }
			} else if diff < 0 {
				du[i0] += i32(fm); du[i1] -= i32(fm)
				if fm > best_in[i0] && gtag[i1] < 7 { best_in[i0] = fm; new_tag[i0] = gtag[i1] }
			}
			if ad >= 16 { ke += 8; if ke > 112 { ke = 112 } } else if (t & 7) == 0 && ke > 4 {
				rx := (ke - 4) >> 6; if rx == 0 { rx = 1 }
				ke = ke - rx if ke > 4 + rx else 4
			}
			gkh[idx] = ke
		}
	}
	for r := 0; r < 6; r += 1 {
		row := r * 7
		for c := 0; c < 7; c += 1 {
			i0 := row + c; i1 := i0 + 7; idx := row + c
			diff := i32(gu[i0]) - i32(gu[i1]); ad := iabs32(diff); ke := gkv[idx]
			fm := (ke * ad) >> 9
			if diff > 0 {
				du[i0] -= i32(fm); du[i1] += i32(fm)
				if fm > best_in[i1] && gtag[i0] < 7 { best_in[i1] = fm; new_tag[i1] = gtag[i0] }
			} else if diff < 0 {
				du[i0] += i32(fm); du[i1] -= i32(fm)
				if fm > best_in[i0] && gtag[i1] < 7 { best_in[i0] = fm; new_tag[i0] = gtag[i1] }
			}
			if ad >= 16 { ke += 8; if ke > 112 { ke = 112 } } else if (t & 7) == 0 && ke > 4 {
				rx := (ke - 4) >> 6; if rx == 0 { rx = 1 }
				ke = ke - rx if ke > 4 + rx else 4
			}
			gkv[idx] = ke
		}
	}
	for i := 0; i < 49; i += 1 {
		v := i32(gu[i]) + du[i]
		if v < 0 { neg_clamps^ += 1; v = 0 }
		uv := u32(v); dm := uv >> 5; if dm == 0 && uv > 0 { dm = 1 }
		gu[i] = uv - dm if uv > dm else 0
		if gu[i] == 0 { gtag[i] = 7 } else { gtag[i] = new_tag[i] }
	}
}

@(private)
run_one_episode :: proc "contextless" (
	arm_id, habitat, noise_id, seed: u32,
	theseus_wipe: bool,
	neg_clamps: ^u32,
) -> (correct_all, post_hits, wire_reads, myc_deliv, cap_comm, mitosis_cnt, comm_div, active_mem_tot: u32) {
	rng := seed ~ 0x5FA66006
	if rng == 0 { rng = 0x12345678 }
	ntbl := [8]u32{69, 86, 99, 113, 76, 91, 105, 118}
	novel_prog := ntbl[seed & 7]

	use_gel := (arm_id != 0)
	in_masks: [7]u32
	if arm_id == 0 {
		for u := u32(0); u < 7; u += 1 { in_masks[u] = ouroboros_in_mask(u) }
	} else {
		// Strictly 1 sparse wire: SYMP(3) -> CRYS(1)
		in_masks[1] |= u32(1) << 3
	}

	gu: [49]u32; gtag: [49]u8; gkh: [42]u32; gkv: [42]u32
	for i := 0; i < 49; i += 1 { gtag[i] = 7 }
	for e := 0; e < 42; e += 1 { gkh[e] = 4; gkv[e] = 4 }

	// Initialize CAPs with NO hardcoded constituency for M4, M5, M6!
	caps: [2]Cap_Unit
	n_caps: u32 = 0
	if arm_id == 2 || arm_id == 3 {
		n_caps = 2
		for u := 0; u < 7; u += 1 { caps[0].mem[u] = 10; caps[1].mem[u] = 10 }
	} else if arm_id == 4 {
		n_caps = 1
		// Blank neutral membership (6 = barely active so it can recruit or expel purely from experience!)
		for u := 0; u < 7; u += 1 { caps[0].mem[u] = 6 }
	} else if arm_id == 5 {
		n_caps = 2
		// 2 symmetric blank CAPs competing from identical starting affinity (seeded with distinct initial law guesses 0 vs 2)
		caps[0].law = 0; caps[1].law = 2
		for u := 0; u < 7; u += 1 { caps[0].mem[u] = 6; caps[1].mem[u] = 6 }
	} else if arm_id == 6 {
		n_caps = 1 // Starts as 1 CAP! Will autonomously DIVIDE into 2 on internal tissue conflict!
		for u := 0; u < 7; u += 1 { caps[0].mem[u] = 6 }
	}

	n_law     := [7]u32{0, 1, 2, 3, 0, 1, 2}
	n_shelter := [7]u32{0, 1, 2, 3, 0, 1, 2}
	n_wt      := [7]u32{4, 4, 4, 4, 4, 4, 4}
	n_lag     := [7]u32{0, 0, 0, 0, 0, 0, 0}
	n_prov    := [7]u32{0, 0, 0, 0, 0, 0, 0}
	n_pwins   := [7]u32{0, 0, 0, 0, 0, 0, 0}
	n_pmode   := [7]u32{0, 0, 0, 0, 0, 0, 0}
	n_calm    := [7]u32{0, 0, 0, 0, 0, 0, 0}
	n_fcalm   := [7]u32{0, 0, 0, 0, 0, 0, 0}
	n_mu      := [7]u32{0, 0, 0, 0, 0, 0, 0}
	n_pmiss   := [7]u32{0, 0, 0, 0, 0, 0, 0}
	n_csusp   := [7]u32{0, 0, 0, 0, 0, 0, 0}
	n_ctx:   [7][3]u32
	n_bsusp: [7][3]u32
	n_bhits: [7][3]u32
	for u := u32(0); u < 7; u += 1 {
		n_ctx[u][0] = u & 3; n_ctx[u][1] = (u + 1) & 3; n_ctx[u][2] = (u + 2) & 3
	}

	symp_sc: [3][3][4]u32
	hx, hxp, hy, hctx, env_true_hist: [8]u32
	xp_raw: u32 = 8; ctx3: u32 = 0

	for t := u32(0); t < CYTO_TICKS; t += 1 {
		// THESEUS REPLACEMENT TEST: at t=64, destructively wipe 3/7 organs (slots 1, 4, 6 = CRYS, PAL, FAST)
		// to virgin cold state while preserving acquired (K_t, C_t)!
		if theseus_wipe && t == 64 {
			wiped := [3]u32{1, 4, 6}
			for wi := 0; wi < 3; wi += 1 {
				u := wiped[wi]
				n_law[u] = u & 3; n_shelter[u] = u & 3; n_wt[u] = 4; n_lag[u] = 0
				n_pmode[u] = 0; n_calm[u] = 0; n_fcalm[u] = 0; n_mu[u] = 0
				n_pmiss[u] = 0; n_csusp[u] = 0; n_prov[u] = 0; n_pwins[u] = 0
				n_ctx[u][0] = 0; n_ctx[u][1] = 1; n_ctx[u][2] = 2
			}
		}

		x_raw := (lcg(&rng) >> 16) & 15
		y_true: u32 = 0
		if habitat == 0 {
			y_true = eval_prog((t >> 4) & 3, x_raw, xp_raw)
		} else if habitat == 1 {
			y_true = eval_prog(1 if (t >= 64 && t < 96) else 0, x_raw, xp_raw)
		} else if habitat == 2 {
			y_true = eval_prog(0 if t < 40 else 2, x_raw, xp_raw)
		} else if habitat == 3 {
			y_true = eval_prog(ctx3, x_raw, xp_raw)
		} else if habitat == 4 {
			if t < 32 { y_true = eval_prog(0, x_raw, xp_raw) } else if t < 64 { y_true = eval_prog(2, x_raw, xp_raw) } else if t < 96 { y_true = eval_prog(18, x_raw, xp_raw) } else { y_true = eval_prog(novel_prog, x_raw, xp_raw) }
		} else if habitat == 5 {
			y_true = (lcg(&rng) >> 20) & 7
		} else if habitat == 6 {
			if t < 32 { y_true = eval_prog(0, x_raw, xp_raw) } else if t < 80 { y_true = eval_prog(1, x_raw, xp_raw) } else { y_true = eval_prog(2, x_raw, xp_raw) }
		} else {
			y_true = eval_prog(0 if (t & 1) == 0 else 2, x_raw, xp_raw)
		}

		slot_t := t & 7
		env_true_hist[slot_t] = y_true

		// PREDICTION PHASE
		votes: [8]u32
		for u := u32(0); u < 7; u += 1 {
			lid := n_law[u]; pm := n_pmode[u]
			if pm > 0 { lid = n_ctx[u][branch_at(pm, ctx3, x_raw, t)] }
			votes[eval_prog(lid, x_raw, xp_raw)] += n_wt[u]
		}
		for c := u32(0); c < n_caps; c += 1 {
			if caps[c].active && caps[c].conf >= 4 {
				clid := caps[c].law
				if caps[c].pmode > 0 { clid = caps[c].ctx[branch_at(caps[c].pmode, ctx3, x_raw, t)] }
				votes[eval_prog(clid, x_raw, xp_raw)] += caps[c].conf
			}
		}
		y_hat: u32 = 0; best_v: u32 = 0
		for sym := u32(0); sym < 8; sym += 1 {
			if votes[sym] > best_v { best_v = votes[sym]; y_hat = sym }
		}
		if y_hat == y_true {
			correct_all += 1
			if t >= 64 { post_hits += 1 }
		}

		// OBSERVATION REVEAL
		y_obs := y_true
		if habitat == 2 && t >= 4 {
			y_obs = env_true_hist[(t - 4) & 7]
		} else if habitat == 6 {
			if t >= 32 && t < 80 { y_obs = env_true_hist[(t - 2) & 7] } else if t >= 80 { y_obs = env_true_hist[(t - 4) & 7] }
		}
		if habitat == 1 && t >= 32 && t < 64 {
			if t == 32 || ((lcg(&rng) >> 16) & 3) == 0 { y_obs = y_obs ~ 7 }
		}
		if noise_id == 1 && habitat != 5 {
			if ((lcg(&rng) >> 16) & 255) < 51 { y_obs = 0 }
		}
		hx[slot_t] = x_raw; hxp[slot_t] = xp_raw; hy[slot_t] = y_obs; hctx[slot_t] = ctx3

		// Symphonia rhythm evidence
		if (t & 7) == 7 {
			for pm0 := u32(0); pm0 < 3; pm0 += 1 {
				for br := u32(0); br < 3; br += 1 {
					for c4 := u32(0); c4 < 4; c4 += 1 {
						if symp_sc[pm0][br][c4] > 0 { symp_sc[pm0][br][c4] -= 1 }
					}
				}
			}
		}
		for c4 := u32(0); c4 < 4; c4 += 1 {
			if eval_prog(c4, x_raw, xp_raw) == y_obs {
				b1 := ctx3; b2 := u32(1) if x_raw >= 8 else u32(0); b3 := t & 1
				if symp_sc[0][b1][c4] < 15 { symp_sc[0][b1][c4] += 2 }
				if symp_sc[1][b2][c4] < 15 { symp_sc[1][b2][c4] += 2 }
				if symp_sc[2][b3][c4] < 15 { symp_sc[2][b3][c4] += 2 }
			}
		}

		// LIVING 7x7 PHYSIS MYCELIUM SURROUND
		if use_gel {
			for v := u32(0); v < 7; v += 1 {
				if n_wt[v] >= 6 {
					cell := ISLAND_CELLS[v]
					gu[cell] += 96
					gtag[cell] = u8(v)
				}
			}
			step_mycelium_7x7(&gu, &gtag, &gkh, &gkv, t * 2, neg_clamps)
			step_mycelium_7x7(&gu, &gtag, &gkh, &gkv, t * 2 + 1, neg_clamps)
		}

		// =====================================================================
		// CAP UPDATE & DEVELOPMENTAL MEMBERSHIP C_t (100% HONEST COMM BILLING!)
		// =====================================================================
		if arm_id == 2 {
			// M2_FIXED_ON_TOP_2CAP: Static pre-assigned dorsal 2-CAP — BILL EVERY READ!
			for c := u32(0); c < 2; c += 1 {
				best_u: u32 = 0; best_w: u32 = 0
				for u := u32(0); u < 7; u += 1 {
					if c == 1 && !(sf_role(u) == 2 || sf_role(u) == 10 || sf_role(u) == 7) { continue }
					cap_comm += 1 // HONESTLY BILLED READ!
					if n_wt[u] > best_w { best_w = n_wt[u]; best_u = u }
				}
				if best_w >= 6 {
					caps[c].law = n_law[best_u]; caps[c].lag = n_lag[best_u]
					caps[c].pmode = n_pmode[best_u]; caps[c].ctx = n_ctx[best_u]
					caps[c].conf = best_w; caps[c].active = true
				}
				active_mem_tot += 7 if c == 0 else 3
			}
		} else if arm_id == 3 {
			// M3_PYLARA_HYBRID: Weight-gated Dorsal CAP 0 + Evidence-gated Perpendicular Lag CAP 1!
			// CAP 0 reads all 7 (billed!)
			best_u: u32 = 0; best_w: u32 = 0
			for u := u32(0); u < 7; u += 1 {
				cap_comm += 1
				if n_wt[u] > best_w { best_w = n_wt[u]; best_u = u }
			}
			if best_w >= 6 {
				caps[0].law = n_law[best_u]; caps[0].lag = n_lag[best_u]
				caps[0].pmode = n_pmode[best_u]; caps[0].ctx = n_ctx[best_u]
				caps[0].conf = best_w; caps[0].active = true
			}
			// CAP 1: Evidence-gated Perpendicular Lag CAP! Reads ONLY CS (slot 2 = 1 billed read!)
			// Only activates when CS has calm >= 2 AND weight >= 8 (eliminates noisy-lag broadcast!)
			cap_comm += 1
			if n_calm[2] >= 2 && n_wt[2] >= 8 {
				caps[1].lag = n_lag[2]; caps[1].law = n_law[2]
				caps[1].conf = n_wt[2]; caps[1].active = true
			} else {
				caps[1].active = false
			}
			active_mem_tot += 8
		} else if arm_id >= 4 {
			// M4 (Adaptive 1-CAP), M5 (Competing 2-CAP), M6 (Mitosis 1->2 CAP):
			// ZERO hardcoded role assignments! Only current members (mem[u] >= 6) are read (HONESTLY BILLED!).
			for c := u32(0); c < n_caps; c += 1 {
				best_u: u32 = 7; best_w: u32 = 0
				m_cnt: u32 = 0
				for u := u32(0); u < 7; u += 1 {
					if caps[c].mem[u] >= 6 {
						cap_comm += 1 // HONESTLY BILLED MEMBER READ!
						m_cnt += 1
						if n_wt[u] > best_w { best_w = n_wt[u]; best_u = u }
					}
				}
				active_mem_tot += m_cnt
				if best_u < 7 && best_w >= 6 {
					// Check for internal conflict before updating CAP 0 in M6 (Mitosis!)
					if arm_id == 6 && n_caps == 1 && caps[0].active {
						// Does another active member have a high-confidence DIFFERENT lag or pmode?
						clash_u: u32 = 7
						for u := u32(0); u < 7; u += 1 {
							if caps[0].mem[u] >= 6 && n_wt[u] >= 6 &&
							   (n_lag[u] != caps[0].lag || n_pmode[u] != caps[0].pmode) {
								clash_u = u; break
							}
						}
						if clash_u < 7 {
							caps[0].conflict += 1
							if caps[0].conflict >= 3 {
								// AUTONOMOUS CAP MITOSIS! Divide CAP 0 into CAP 0 + CAP 1!
								n_caps = 2
								mitosis_cnt += 1
								caps[1].law = n_law[clash_u]; caps[1].lag = n_lag[clash_u]
								caps[1].pmode = n_pmode[clash_u]; caps[1].ctx = n_ctx[clash_u]
								caps[1].conf = n_wt[clash_u]; caps[1].active = true
								// Partition constituency along the conflict seam!
								for u := u32(0); u < 7; u += 1 {
									if n_lag[u] == n_lag[clash_u] && n_pmode[u] == n_pmode[clash_u] {
										caps[1].mem[u] = 10
										if caps[0].mem[u] >= 4 { caps[0].mem[u] -= 4 }
									} else {
										caps[1].mem[u] = 4
									}
								}
								caps[0].conflict = 0
							}
						} else if caps[0].conflict > 0 {
							caps[0].conflict -= 1
						}
					}
					caps[c].law = n_law[best_u]; caps[c].lag = n_lag[best_u]
					caps[c].pmode = n_pmode[best_u]; caps[c].ctx = n_ctx[best_u]
					caps[c].conf = best_w; caps[c].active = true
				} else if caps[c].conf > 0 {
					caps[c].conf -= 1
				}
			}
		}

		// =====================================================================
		// ORGAN UPDATE PHASE (Sparse Wire + Living Mycelium + Member CAP Write)
		// =====================================================================
		for u := u32(0); u < 7; u += 1 {
			role := sf_role(u)
			inm := in_masks[u]

			best_nb_w: u32 = 0; nb_law := n_law[u]; nb_lag := n_lag[u]; nb_pm := n_pmode[u]
			nb_has := false; nb_u := u; nb_from_cap := false; nb_cap_id: u32 = 0

			// 1. Direct wire(s) — HONESTLY BILLED!
			for v := u32(0); v < 7; v += 1 {
				if ((inm >> v) & 1) != 0 {
					wire_reads += 1
					if n_wt[v] > best_nb_w {
						best_nb_w = n_wt[v]; nb_law = n_law[v]; nb_lag = n_lag[v]; nb_pm = n_pmode[v]; nb_u = v; nb_has = true
					}
				}
			}
			// 2. Living mycelium delivery — HONESTLY BILLED!
			if use_gel {
				ucell := ISLAND_CELLS[u]
				src := u32(gtag[ucell])
				if gu[ucell] >= 2 && src < 7 && src != u {
					myc_deliv += 1
					if n_wt[src] > best_nb_w {
						best_nb_w = n_wt[src]; nb_law = n_law[src]
						if arm_id != 3 { nb_lag = n_lag[src] } // Pylara Hybrid isolates lag to CAP 1!
						nb_pm = n_pmode[src]; nb_u = src; nb_has = true
					}
				}
			}
			// 3. CAP -> Member Organ write — HONESTLY BILLED!
			if arm_id == 2 {
				for c := u32(0); c < 2; c += 1 {
					if caps[c].active {
						cap_comm += 1 // HONESTLY BILLED WRITE!
						if caps[c].conf > best_nb_w {
							best_nb_w = caps[c].conf; nb_law = caps[c].law; nb_lag = caps[c].lag
							nb_pm = caps[c].pmode; nb_has = true; nb_from_cap = true; nb_cap_id = c
						}
					}
				}
			} else if arm_id == 3 {
				// Pylara Hybrid: Weight-gated Dorsal CAP 0 + Evidence-gated Perpendicular Lag CAP 1!
				if caps[0].active {
					cap_comm += 1
					if caps[0].conf > best_nb_w {
						best_nb_w = caps[0].conf; nb_law = caps[0].law
						nb_pm = caps[0].pmode; nb_has = true; nb_from_cap = true; nb_cap_id = 0
					}
				}
				if caps[1].active {
					cap_comm += 1
					if caps[1].conf > n_wt[u] { n_lag[u] = caps[1].lag } // Evidence-AND-weight-gated lag!
				}
			} else if arm_id >= 4 {
				// Adaptive C_t: ONLY active members (mem[u] >= 6) receive CAP writes (HONESTLY BILLED!).
				// Non-members occasionally sample a CAP (every 8 ticks, billed!) so expelled tiles can re-join!
				for c := u32(0); c < n_caps; c += 1 {
					is_member := caps[c].mem[u] >= 6
					probe_join := (!is_member) && ((t & 7) == (u & 7))
					if caps[c].active && (is_member || probe_join) {
						cap_comm += 1 // HONESTLY BILLED!
						// Evaluate whether CAP c's abstraction actually HELPS tile u on current y_obs!
						clg := caps[c].lag if t >= caps[c].lag else 0
						cx := hx[(t - clg) & 7]; cxp := hxp[(t - clg) & 7]; cc := hctx[(t - clg) & 7]
						clid := caps[c].ctx[branch_at(caps[c].pmode, cc, cx, t - clg)] if caps[c].pmode > 0 else caps[c].law
						cap_helps := (eval_prog(clid, cx, cxp) == y_obs)
						if cap_helps {
							if caps[c].mem[u] < 15 { caps[c].mem[u] += 2 }
							// Competing CAPs (M5/M6): winning CAP suppresses rival CAP's affinity on tile u!
							if n_caps == 2 {
								other := 1 - c
								if caps[other].mem[u] > 0 { caps[other].mem[u] -= 1 }
							}
						} else if caps[c].mem[u] > 0 {
							caps[c].mem[u] -= 1
						}
						if is_member && caps[c].conf > best_nb_w {
							best_nb_w = caps[c].conf; nb_law = caps[c].law; nb_lag = caps[c].lag
							nb_pm = caps[c].pmode; nb_has = true; nb_from_cap = true; nb_cap_id = c
						}
					}
				}
			}

			eff_lag := n_lag[u] if t >= n_lag[u] else 0
			ex := hx[(t - eff_lag) & 7]; exp := hxp[(t - eff_lag) & 7]; ec := hctx[(t - eff_lag) & 7]
			cur_br := branch_at(n_pmode[u], ec, ex, t - eff_lag)
			cur_lid := n_ctx[u][cur_br] if n_pmode[u] > 0 else n_law[u]

			ok_u := (eval_prog(cur_lid, ex, exp) == y_obs)
			if ok_u {
				if n_pmiss[u] != 0 { n_mu[u] = 16 if n_mu[u] + 5 > 16 else (n_mu[u] + 5) }
				n_pmiss[u] = 0; n_csusp[u] = 0
				if n_wt[u] < 15 { n_wt[u] += 2 }
				n_calm[u] += 1
				if n_calm[u] >= 4 && n_mu[u] > 0 { n_mu[u] -= 1 }
				if n_pmode[u] > 0 {
					if n_bsusp[u][cur_br] > 0 { n_bsusp[u][cur_br] -= 1 }
					if n_bhits[u][cur_br] < 15 { n_bhits[u][cur_br] += 1 }
				}
				if n_calm[u] == 4 { n_shelter[u] = cur_lid }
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
					if arm_id != 3 { n_lag[u] = nb_lag }
					if nb_pm > 0 && n_pmode[u] == 0 {
						n_pmode[u] = nb_pm
						if nb_from_cap { n_ctx[u] = caps[nb_cap_id].ctx } else { n_ctx[u] = n_ctx[nb_u] }
						n_bsusp[u][0] = 0; n_bsusp[u][1] = 0; n_bsusp[u][2] = 0
						n_bhits[u][0] = 0; n_bhits[u][1] = 0; n_bhits[u][2] = 0
					}
				}

				if role == 9 && n_pmode[u] == 0 {
					n_csusp[u] += 1
					if n_csusp[u] < 2 { continue }
					n_csusp[u] = 0
				}
				if n_pmode[u] > 0 {
					susp_thr := u32(2) if n_bhits[u][cur_br] >= 2 else u32(1)
					if n_mu[u] < 4 { susp_thr = 1 }
					n_bsusp[u][cur_br] += 1
					if n_bsusp[u][cur_br] < susp_thr { continue }
					n_bsusp[u][cur_br] = 0
				}

				if role == 2 && t >= 4 {
					lags := [4]u32{0, 1, 2, 4}
					bl := n_lag[u]; bs: u32 = 0
					for li := u32(0); li < 4; li += 1 {
						lg := lags[li]
						for c4 := u32(0); c4 < 4; c4 += 1 {
							sc: u32 = 0
							for k := u32(0); k < 4; k += 1 {
								if t >= k + lg && eval_prog(c4, hx[(t - k - lg) & 7], hxp[(t - k - lg) & 7]) == hy[(t - k) & 7] { sc += 1 }
							}
							if sc > bs { bs = sc; bl = lg }
						}
					}
					if bs >= 3 { n_lag[u] = bl }
				}

				if role == 10 && t >= 4 && n_pmode[u] == 0 && n_lag[u] == 0 {
					best_pm: u32 = 0; best_diff: u32 = 0
					b_l0: u32 = 0; b_l1: u32 = 0; b_l2: u32 = 0
					for pm := u32(1); pm <= 3; pm += 1 {
						pm0 := pm - 1; nb := u32(3) if pm == 1 else u32(2)
						tot: u32 = 0; bl: [3]u32
						for br := u32(0); br < nb; br += 1 {
							bb: u32 = 0; bc: u32 = 0
							for c4 := u32(0); c4 < 4; c4 += 1 {
								if symp_sc[pm0][br][c4] > bb { bb = symp_sc[pm0][br][c4]; bc = c4 }
							}
							tot += bb; bl[br] = bc
						}
						is_dist := (bl[0] != bl[1]) || (pm == 1 && bl[1] != bl[2])
						req := u32(14) if pm == 1 else u32(12)
						if is_dist && tot >= req && tot > best_diff {
							best_diff = tot; best_pm = pm; b_l0 = bl[0]; b_l1 = bl[1]; b_l2 = bl[2]
						}
					}
					if best_pm > 0 {
						n_pmode[u] = best_pm
						n_ctx[u][0] = b_l0; n_ctx[u][1] = b_l1; n_ctx[u][2] = b_l2
						n_bsusp[u][0] = 0; n_bsusp[u][1] = 0; n_bsusp[u][2] = 0
						n_bhits[u][0] = 2; n_bhits[u][1] = 2; n_bhits[u][2] = 2
					}
				}

				eff_lag = n_lag[u] if t >= n_lag[u] else 0
				ex = hx[(t - eff_lag) & 7]; exp = hxp[(t - eff_lag) & 7]; ec = hctx[(t - eff_lag) & 7]
				cur_br = branch_at(n_pmode[u], ec, ex, t - eff_lag)
				best_c := cur_lid; best_h: u32 = 0
				wlen := u32(6) if n_pmode[u] > 0 else u32(4)

				if nb_has && eval_prog(nb_law, ex, exp) == y_obs {
					nh: u32 = 0
					for k := u32(0); k < wlen; k += 1 {
						if t >= k + eff_lag {
							tkx := (t - k - eff_lag) & 7; tky := (t - k) & 7
							if n_pmode[u] > 0 && branch_at(n_pmode[u], hctx[tkx], hx[tkx], t - k - eff_lag) != cur_br { continue }
							if eval_prog(nb_law, hx[tkx], hxp[tkx]) == hy[tky] { nh += 1 }
						}
					}
					if nh > best_h { best_c = nb_law; best_h = nh }
				}
				if is_mem(role) && eval_prog(n_shelter[u], ex, exp) == y_obs {
					if 3 > best_h { best_c = n_shelter[u]; best_h = 3 }
				}
				for c4 := u32(0); c4 < 4; c4 += 1 {
					if eval_prog(c4, ex, exp) == y_obs {
						h: u32 = 0
						for k := u32(0); k < wlen; k += 1 {
							if t >= k + eff_lag {
								tkx := (t - k - eff_lag) & 7; tky := (t - k) & 7
								if n_pmode[u] > 0 && branch_at(n_pmode[u], hctx[tkx], hx[tkx], t - k - eff_lag) != cur_br { continue }
								if eval_prog(c4, hx[tkx], hxp[tkx]) == hy[tky] { h += 1 }
							}
						}
						if h > best_h { best_h = h; best_c = c4 }
					}
				}
				if role == 3 && best_h < 4 {
					for c16 := u32(16); c16 < 32; c16 += 1 {
						if eval_prog(c16, ex, exp) == y_obs {
							h: u32 = 0
							for k := u32(0); k < 4; k += 1 {
								if t >= k + eff_lag && eval_prog(c16, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7]) == hy[(t - k) & 7] { h += 1 }
							}
							if h > best_h { best_h = h; best_c = c16 }
						}
					}
				}
				if role == 7 && best_h < 4 {
					for code := u32(0); code < 64; code += 1 {
						pid := 64 + code
						if eval_prog(pid, ex, exp) == y_obs {
							h: u32 = 0
							for k := u32(0); k < 4; k += 1 {
								if t >= k + eff_lag && eval_prog(pid, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7]) == hy[(t - k) & 7] { h += 1 }
							}
							if h > best_h { best_h = h; best_c = pid }
						}
					}
				}

				req_h := u32(2)
				if role == 8 { req_h = 1 } else if n_mu[u] < 4 && n_pmode[u] == 0 { req_h = 1 }
				if best_c != cur_lid && best_h >= req_h {
					if role == 7 {
						if n_prov[u] == best_c { n_pwins[u] += 1 } else { n_prov[u] = best_c; n_pwins[u] = 1 }
						if n_pwins[u] >= 2 { n_law[u] = best_c; n_pwins[u] = 0 }
					} else {
						if n_pmode[u] > 0 { n_ctx[u][cur_br] = best_c; n_bhits[u][cur_br] = 0 } else { n_law[u] = best_c }
					}
				}
			}
		}
		xp_raw = x_raw
		ctx3 = 0 if ctx3 == 2 else (ctx3 + 1)
	}

	// Measure final constituency divergence between CAP 0 and CAP 1 (0..7 organs separated!)
	if n_caps == 2 {
		for u := 0; u < 7; u += 1 {
			m0 := caps[0].mem[u] >= 6
			m1 := caps[1].mem[u] >= 6
			if m0 != m1 { comm_div += 1 }
		}
	}
	return correct_all, post_hits, wire_reads, myc_deliv, cap_comm, mitosis_cnt, comm_div, active_mem_tot
}

run_cytocap_a001 :: proc "contextless" () -> (rep: Cyto_Full_Report) {
	h: u64 = 0xcbf29ce484222325
	for aid := u32(0); aid < 7; aid += 1 {
		st := &rep.arms[aid]
		st.arm_id = aid
		for hab := u32(0); hab < 8; hab += 1 {
			for nid := u32(0); nid < 2; nid += 1 {
				for s := u32(0); s < CYTO_SEEDS; s += 1 {
					seed := (hab << 12) | (nid << 10) | (s + 1)
					c, _, wr, md, cc, mit, cd, am := run_one_episode(aid, hab, nid, seed, false, &rep.neg_clamps)
					st.wire_reads_sum += u64(wr)
					st.myc_deliv_sum  += u64(md)
					st.cap_comm_sum   += u64(cc)
					st.total_comm_sum += u64(wr + md + cc)
					st.mitosis_sum    += u64(mit)
					st.comm_div_sum   += u64(cd)
					st.active_mem_sum += u64(am)
					st.episodes       += 1
					if nid == 0 {
						st.hab_clean_hits[hab] += u64(c)
						if hab == 5 { st.h5_clean_hits += u64(c) } else { st.clean7_hits += u64(c) }
					} else {
						st.hab_noisy_hits[hab] += u64(c)
						if hab != 5 { st.noisy7_hits += u64(c) }
					}
					// Theseus mid-episode 3/7 organ-replacement survival test on Clean-7!
					if nid == 0 && hab != 5 {
						_, ph, _, _, _, _, _, _ := run_one_episode(aid, hab, 0, seed, true, &rep.neg_clamps)
						st.theseus_post_hits += u64(ph)
						st.theseus_post_den  += 64
					}
				}
			}
		}
		h ~= st.clean7_hits ~ (st.noisy7_hits << 1) ~ st.total_comm_sum ~ st.mitosis_sum
		h *= 0x100000001b3
	}
	rep.origin_root = h
	return rep
}

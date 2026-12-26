package mycelium_ncap_symbio_a001

// ============================================================================
// MYCELIUM-NCAP-SYMBIO-A001
//   18-Config Structural Sweep of:
//     - Living 7x7 PHYSIS Mycelium surround (green tendrils, non-touching organs)
//     - N-CAP counts (0, 1, 2, 3, and 7 nested micro-CAPs)
//     - 5 Structural Placements: HUB_CENTER (diagram), IN_FRONT, ON_TOP,
//       NESTED_IN_TILES, and PERPENDICULAR (orthogonal lag/context axis!)
//     - Sparse direct wires (1-2 wires vs 15-wire OUROBOROS_Y control)
//     - SYMBIOGENESIS cellular endosymbiosis fusion (OFF vs ON)
//   Standalone under Orraea-Odin/mycelium-ncap-symbio-a001/.
//   Zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// ============================================================================

MNS_TICKS :: u32(128)
MNS_SEEDS :: u32(128) // 128 seeds * 16 hab/noise * 18 configs = 36,864 episodes (4.72M ticks/pass)

Cap_Placement :: enum u8 {
	NONE          = 0,
	HUB_CENTER    = 1, // Diagram motif: mycelium tendrils converge to N central CAP hub(s) -> sparse wire out
	IN_FRONT      = 2, // Upstream: CAP sits in front of tiles, abstracting raw stream into mycelium
	ON_TOP        = 3, // Dorsal: CAP sits on top of tiles, factoring conserved consensus + residual
	NESTED_TILES  = 4, // Intra-organ: micro-CAP F+E nested inside each tile
	PERPENDICULAR = 5, // Orthogonal: CAP factors (lag x context-phase) perpendicular to spatial mycelium!
}

Mns_Cfg :: struct {
	id:         u32,
	n_cap:      u32,
	placement:  Cap_Placement,
	n_wires:    u32, // 1, 2, or 15 (control)
	symbio:     bool,
	use_gel:    bool,
}

@(rodata)
MNS_CONFIGS := [18]Mns_Cfg{
	{0,  0, .NONE,          15, false, false}, // C00_CTRL_OUROBOROS_15W
	{1,  0, .NONE,           1, false, true},  // C01_CTRL_MYC_ONLY_1W
	{2,  1, .HUB_CENTER,     1, false, true},  // C02_HUB_1CAP_1W (Exact diagram!)
	{3,  2, .HUB_CENTER,     1, false, true},  // C03_HUB_2CAP_1W
	{4,  3, .HUB_CENTER,     1, false, true},  // C04_HUB_3CAP_1W
	{5,  1, .HUB_CENTER,     2, false, true},  // C05_HUB_1CAP_2W
	{6,  1, .IN_FRONT,       1, false, true},  // C06_IN_FRONT_1CAP_1W
	{7,  2, .IN_FRONT,       1, false, true},  // C07_IN_FRONT_2CAP_1W
	{8,  1, .ON_TOP,         1, false, true},  // C08_ON_TOP_1CAP_1W
	{9,  2, .ON_TOP,         1, false, true},  // C09_ON_TOP_2CAP_1W
	{10, 7, .NESTED_TILES,   1, false, true},  // C10_NESTED_IN_TILES_1W
	{11, 1, .PERPENDICULAR,  1, false, true},  // C11_PERP_1CAP_1W
	{12, 2, .PERPENDICULAR,  1, false, true},  // C12_PERP_2CAP_1W
	{13, 3, .PERPENDICULAR,  2, false, true},  // C13_PERP_3CAP_2W
	{14, 1, .HUB_CENTER,     1, true,  true},  // C14_HUB_1CAP_1W_SYMBIO
	{15, 2, .ON_TOP,         1, true,  true},  // C15_ON_TOP_2CAP_1W_SYMBIO
	{16, 7, .NESTED_TILES,   1, true,  true},  // C16_NESTED_1W_SYMBIO
	{17, 2, .PERPENDICULAR,  2, true,  true},  // C17_PERP_2CAP_2W_SYMBIO
}

Cfg_Stats :: struct {
	cfg_id:         u32,
	clean7_hits:    u64,
	noisy7_hits:    u64,
	h5_clean_hits:  u64,
	hab_clean_hits: [8]u64,
	hab_noisy_hits: [8]u64,
	wire_hops_sum:  u64,
	myc_deliv_sum:  u64,
	cap_absorbs:    u64,
	symbio_fusions: u64,
	episodes:       u64,
}

Mns_Full_Report :: struct {
	stats:       [18]Cfg_Stats,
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

// Crystal Serpent (C0) 7-organ roster: 6=WV, 9=GW_CRYS, 2=CS, 10=SYMP, 7=PAL, 3=PW, 8=GW_FAST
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
	op1 := (code >> 4) & 3
	arg1 := (code >> 2) & 3
	op2 := code & 3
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

// 7 non-touching perimeter/outer islands inside 7x7 gel (leaving center row 3 free for 1-3 CAP hubs!)
// Islands: (0,0)=0, (0,3)=3, (0,6)=6, (6,0)=42, (6,2)=44, (6,4)=46, (6,6)=48
@(rodata)
ISLAND_CELLS := [7]u32{0, 3, 6, 42, 44, 46, 48}
// Up to 3 central CAP hub cells: (3,3)=24, (3,1)=22, (3,5)=26
@(rodata)
CAP_HUB_CELLS := [3]u32{24, 22, 26}

// Conservative CAP Factor (exact integer abstraction: conserved factor F + evidence count + reversal guard)
Cap_Hub :: struct {
	factor_law:   u32,
	factor_lag:   u32,
	factor_pmode: u32,
	factor_ctx:   [3]u32,
	conf:         u32, // 0..15 conservative confidence
	active:       bool,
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
			if ad >= 16 {
				ke += 8; if ke > 112 { ke = 112 }
			} else if (t & 7) == 0 && ke > 4 {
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
			if ad >= 16 {
				ke += 8; if ke > 112 { ke = 112 }
			} else if (t & 7) == 0 && ke > 4 {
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
	cfg: Mns_Cfg,
	habitat, noise_id, seed: u32,
	neg_clamps: ^u32,
) -> (correct_all, wire_hops, myc_deliv, cap_abs, sym_fus: u32) {
	rng := seed ~ 0x5FA66006
	if rng == 0 { rng = 0x12345678 }
	ntbl := [8]u32{69, 86, 99, 113, 76, 91, 105, 118}
	novel_prog := ntbl[seed & 7]

	// Build sparse wire mask: 15 (Ouroboros), 1 (SYMP->CRYS), or 2 (SYMP->CRYS + CS->PAL)
	in_masks: [7]u32
	if cfg.n_wires == 15 {
		for u := u32(0); u < 7; u += 1 { in_masks[u] = ouroboros_in_mask(u) }
	} else {
		// Slots in C0_CRYSTAL: 0=WV, 1=CRYS, 2=CS, 3=SYMP, 4=PAL, 5=PW, 6=FAST
		if cfg.n_wires >= 1 { in_masks[1] |= u32(1) << 3 } // SYMP -> CRYS
		if cfg.n_wires >= 2 { in_masks[4] |= u32(1) << 2 } // CS -> PAL
	}

	gu: [49]u32; gtag: [49]u8; gkh: [42]u32; gkv: [42]u32
	for i := 0; i < 49; i += 1 { gtag[i] = 7 }
	for e := 0; e < 42; e += 1 { gkh[e] = 4; gkv[e] = 4 }

	caps: [3]Cap_Hub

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
	// Nested micro-CAP conservative factor F inside each tile (for NESTED_TILES)
	n_cap_f   := [7]u32{0, 1, 2, 3, 0, 1, 2}
	n_cap_ok  := [7]u32{0, 0, 0, 0, 0, 0, 0}

	n_ctx:   [7][3]u32
	n_bsusp: [7][3]u32
	n_bhits: [7][3]u32
	for u := u32(0); u < 7; u += 1 {
		n_ctx[u][0] = u & 3; n_ctx[u][1] = (u + 1) & 3; n_ctx[u][2] = (u + 2) & 3
	}

	symp_sc: [3][3][4]u32
	hx, hxp, hy, hctx, env_true_hist: [8]u32
	xp_raw: u32 = 8; ctx3: u32 = 0

	for t := u32(0); t < MNS_TICKS; t += 1 {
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

		// ---------------------------------------------------------------------
		// PREDICTION PHASE (Organs + N-CAP Hubs + Optional SYMBIOGENESIS fusion)
		// ---------------------------------------------------------------------
		votes: [8]u32
		organ_preds: [7]u32
		for u := u32(0); u < 7; u += 1 {
			lid := n_law[u]; pm := n_pmode[u]
			if pm > 0 { lid = n_ctx[u][branch_at(pm, ctx3, x_raw, t)] }
			pr := eval_prog(lid, x_raw, xp_raw)
			organ_preds[u] = pr
			votes[pr] += n_wt[u]
		}
		// Active CAP hubs contribute their conserved factor vote (weighted by CAP confidence!)
		if cfg.placement != .NONE && cfg.placement != .NESTED_TILES {
			nc := cfg.n_cap if cfg.n_cap <= 3 else 3
			for c := u32(0); c < nc; c += 1 {
				if caps[c].active && caps[c].conf >= 4 {
					clid := caps[c].factor_law
					if caps[c].factor_pmode > 0 {
						clid = caps[c].factor_ctx[branch_at(caps[c].factor_pmode, ctx3, x_raw, t)]
					}
					cpr := eval_prog(clid, x_raw, xp_raw)
					// Symbiogenesis amplifies host-symbiont agreement via cellular quorum!
					bonus := caps[c].conf
					if cfg.symbio {
						agree: u32 = 0
						for u := u32(0); u < 7; u += 1 { if organ_preds[u] == cpr { agree += 1 } }
						if agree >= 3 { bonus += agree * 3; sym_fus += 1 }
					}
					votes[cpr] += bonus
				}
			}
		} else if cfg.placement == .NESTED_TILES && cfg.symbio {
			// Endosymbiotic nested micro-CAP cellular majority fusion!
			for u := u32(0); u < 7; u += 1 {
				if n_cap_ok[u] >= 3 {
					fpr := eval_prog(n_cap_f[u], x_raw, xp_raw)
					votes[fpr] += 4
					sym_fus += 1
				}
			}
		}

		y_hat: u32 = 0; best_v: u32 = 0
		for sym := u32(0); sym < 8; sym += 1 {
			if votes[sym] > best_v { best_v = votes[sym]; y_hat = sym }
		}
		if y_hat == y_true { correct_all += 1 }

		// ---------------------------------------------------------------------
		// OBSERVATION REVEAL (strictly post-prediction!)
		// ---------------------------------------------------------------------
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

		// ---------------------------------------------------------------------
		// LIVING 7x7 PHYSIS MYCELIUM SURROUND
		// ---------------------------------------------------------------------
		if cfg.use_gel {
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

		// ---------------------------------------------------------------------
		// N-CAP STRUCTURAL PLACEMENTS (5 genuinely distinct mathematical wiring modes!)
		// ---------------------------------------------------------------------
		if cfg.placement == .HUB_CENTER {
			// Diagram motif: ONLY waves that physically reach central CAP hub cells get absorbed!
			nc := cfg.n_cap if cfg.n_cap <= 3 else 3
			for c := u32(0); c < nc; c += 1 {
				hcell := CAP_HUB_CELLS[c]
				src := u32(gtag[hcell])
				if gu[hcell] >= 2 && src < 7 {
					// Conservative absorption: adopt arriving island's law/ctx/lag if it beats hub confidence
					if n_wt[src] >= caps[c].conf || !caps[c].active {
						caps[c].factor_law   = n_law[src]
						caps[c].factor_lag   = n_lag[src]
						caps[c].factor_pmode = n_pmode[src]
						caps[c].factor_ctx   = n_ctx[src]
						caps[c].conf         = n_wt[src]
						caps[c].active       = true
						cap_abs += 1
					}
				} else if caps[c].conf > 0 {
					caps[c].conf -= 1
				}
			}
		} else if cfg.placement == .IN_FRONT {
			// Upstream CAP: abstracts raw (hx, hxp, hy) 4-tick window BEFORE organs update!
			nc := cfg.n_cap if cfg.n_cap <= 3 else 3
			if t >= 4 {
				for c := u32(0); c < nc; c += 1 {
					lg := u32(0) if c == 0 else n_lag[2] // CAP 0 = lag 0, CAP 1 = CS lag
					best_l: u32 = 0; best_h: u32 = 0
					for cid := u32(0); cid < 4; cid += 1 {
						h: u32 = 0
						for k := u32(0); k < 4; k += 1 {
							if t >= k + lg && eval_prog(cid, hx[(t - k - lg) & 7], hxp[(t - k - lg) & 7]) == hy[(t - k) & 7] { h += 1 }
						}
						if h > best_h { best_h = h; best_l = cid }
					}
					if best_h >= 3 {
						caps[c].factor_law = best_l; caps[c].factor_lag = lg; caps[c].factor_pmode = 0
						caps[c].conf = best_h * 3; caps[c].active = true; cap_abs += 1
					} else if caps[c].conf > 0 {
						caps[c].conf -= 1
					}
				}
			}
		} else if cfg.placement == .ON_TOP {
			// Dorsal CAP: reads all 7 organs vertically, extracts highest-weight conserved factor(s)!
			nc := cfg.n_cap if cfg.n_cap <= 3 else 3
			for c := u32(0); c < nc; c += 1 {
				best_u: u32 = 0; best_w: u32 = 0
				for u := u32(0); u < 7; u += 1 {
					// CAP 0 tracks overall best organ; CAP 1 tracks best context/lag specialist!
					if c == 1 && !(sf_role(u) == 2 || sf_role(u) == 10 || sf_role(u) == 7) { continue }
					if n_wt[u] > best_w { best_w = n_wt[u]; best_u = u }
				}
				if best_w >= 6 {
					caps[c].factor_law   = n_law[best_u]
					caps[c].factor_lag   = n_lag[best_u]
					caps[c].factor_pmode = n_pmode[best_u]
					caps[c].factor_ctx   = n_ctx[best_u]
					caps[c].conf         = best_w
					caps[c].active       = true
					cap_abs += 1
				}
			}
		} else if cfg.placement == .PERPENDICULAR {
			// ORTHOGONAL AXIS CAP:
			//   Instead of competing with spatial mycelium on raw law broadcast,
			//   CAP 0 factors the ORTHOGONAL TEMPORAL LAG invariant from CS (never overwritten by lag=0 organs!),
			//   CAP 1 factors the ORTHOGONAL CONTEXT-PHASE invariant from SYMP,
			//   CAP 2 factors the ORTHOGONAL NOVELTY/RESIDUAL invariant from PAL/PW!
			nc := cfg.n_cap if cfg.n_cap <= 3 else 3
			// CAP 0: Orthogonal Lag Axis (reads CS slot 2 exclusively!)
			if nc >= 1 && n_wt[2] >= 4 {
				caps[0].factor_lag = n_lag[2]; caps[0].factor_law = n_law[2]
				caps[0].conf = n_wt[2]; caps[0].active = true; cap_abs += 1
			}
			// CAP 1: Orthogonal Context-Phase Axis (reads SYMP slot 3 exclusively!)
			if nc >= 2 && n_pmode[3] > 0 && n_wt[3] >= 4 {
				caps[1].factor_pmode = n_pmode[3]; caps[1].factor_ctx = n_ctx[3]
				caps[1].factor_law = n_law[3]; caps[1].conf = n_wt[3]; caps[1].active = true; cap_abs += 1
			} else if nc >= 2 {
				caps[1].active = false
			}
			// CAP 2: Orthogonal Novelty/Residual Axis (reads PAL slot 4 + PW slot 5!)
			if nc >= 3 {
				src_n := u32(4) if n_wt[4] >= n_wt[5] else u32(5)
				if n_wt[src_n] >= 6 {
					caps[2].factor_law = n_law[src_n]; caps[2].factor_lag = n_lag[2]
					caps[2].conf = n_wt[src_n]; caps[2].active = true; cap_abs += 1
				}
			}
		}

		// ---------------------------------------------------------------------
		// ORGAN UPDATE PHASE (Sparse Wires + Living Mycelium + CAP Feed + Symbio)
		// ---------------------------------------------------------------------
		for u := u32(0); u < 7; u += 1 {
			role := sf_role(u)
			inm := in_masks[u]

			best_nb_w: u32 = 0; nb_law := n_law[u]; nb_lag := n_lag[u]; nb_pm := n_pmode[u]
			nb_has := false; nb_u := u

			// 1. Direct sparse wires
			for v := u32(0); v < 7; v += 1 {
				if ((inm >> v) & 1) != 0 {
					wire_hops += 1
					if n_wt[v] > best_nb_w {
						best_nb_w = n_wt[v]; nb_law = n_law[v]; nb_lag = n_lag[v]; nb_pm = n_pmode[v]; nb_u = v; nb_has = true
					}
				}
			}
			// 2. Wireless living mycelium delivery
			if cfg.use_gel {
				ucell := ISLAND_CELLS[u]
				src := u32(gtag[ucell])
				if gu[ucell] >= 2 && src < 7 && src != u {
					myc_deliv += 1
					if n_wt[src] > best_nb_w {
						best_nb_w = n_wt[src]; nb_law = n_law[src]
						// Under PERPENDICULAR CAP, spatial mycelium carries LAW only — NEVER overwrites orthogonal lag!
						if cfg.placement != .PERPENDICULAR { nb_lag = n_lag[src] }
						nb_pm = n_pmode[src]; nb_u = src; nb_has = true
					}
				}
			}
			// 3. CAP hub -> organ readout (placement-specific!)
			if cfg.placement == .HUB_CENTER || cfg.placement == .IN_FRONT || cfg.placement == .ON_TOP {
				nc := cfg.n_cap if cfg.n_cap <= 3 else 3
				for c := u32(0); c < nc; c += 1 {
					if caps[c].active && caps[c].conf > best_nb_w {
						best_nb_w = caps[c].conf; nb_law = caps[c].factor_law
						nb_lag = caps[c].factor_lag; nb_pm = caps[c].factor_pmode; nb_has = true
					}
				}
			} else if cfg.placement == .PERPENDICULAR {
				// Orthogonal axes inject cleanly WITHOUT clobbering each other!
				if caps[0].active { n_lag[u] = caps[0].factor_lag }
				if cfg.n_cap >= 2 && caps[1].active && n_pmode[u] == 0 && n_lag[u] == 0 {
					n_pmode[u] = caps[1].factor_pmode
					n_ctx[u] = caps[1].factor_ctx
					n_bsusp[u][0] = 0; n_bsusp[u][1] = 0; n_bsusp[u][2] = 0
					n_bhits[u][0] = 1; n_bhits[u][1] = 1; n_bhits[u][2] = 1
				}
				if cfg.n_cap >= 3 && caps[2].active && caps[2].conf > best_nb_w {
					best_nb_w = caps[2].conf; nb_law = caps[2].factor_law; nb_has = true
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
				if n_calm[u] == 4 {
					n_shelter[u] = cur_lid
					if cfg.placement == .NESTED_TILES {
						n_cap_f[u] = cur_lid; n_cap_ok[u] = 4; cap_abs += 1
					}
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
					if cfg.placement != .PERPENDICULAR { n_lag[u] = nb_lag }
					if nb_pm > 0 && n_pmode[u] == 0 {
						n_pmode[u] = nb_pm
						if cfg.placement == .HUB_CENTER || cfg.placement == .ON_TOP {
							// Pull ctx from best active CAP if available, else neighbor
							if caps[0].active && caps[0].factor_pmode == nb_pm { n_ctx[u] = caps[0].factor_ctx } else { n_ctx[u] = n_ctx[nb_u] }
						} else {
							n_ctx[u] = n_ctx[nb_u]
						}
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

				// Nested micro-CAP conservative rollback candidate
				if cfg.placement == .NESTED_TILES && n_cap_ok[u] >= 2 && eval_prog(n_cap_f[u], ex, exp) == y_obs {
					best_c = n_cap_f[u]; best_h = 3
				}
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
	return correct_all, wire_hops, myc_deliv, cap_abs, sym_fus
}

run_mycelium_ncap_symbio_a001 :: proc "contextless" () -> (rep: Mns_Full_Report) {
	h: u64 = 0xcbf29ce484222325
	for ci := u32(0); ci < 18; ci += 1 {
		cfg := MNS_CONFIGS[ci]
		st := &rep.stats[ci]
		st.cfg_id = ci
		for hab := u32(0); hab < 8; hab += 1 {
			for nid := u32(0); nid < 2; nid += 1 {
				for s := u32(0); s < MNS_SEEDS; s += 1 {
					seed := (hab << 12) | (nid << 10) | (s + 1)
					c, wh, md, ca, sf := run_one_episode(cfg, hab, nid, seed, &rep.neg_clamps)
					st.wire_hops_sum  += u64(wh)
					st.myc_deliv_sum  += u64(md)
					st.cap_absorbs    += u64(ca)
					st.symbio_fusions += u64(sf)
					st.episodes       += 1
					if nid == 0 {
						st.hab_clean_hits[hab] += u64(c)
						if hab == 5 { st.h5_clean_hits += u64(c) } else { st.clean7_hits += u64(c) }
					} else {
						st.hab_noisy_hits[hab] += u64(c)
						if hab != 5 { st.noisy7_hits += u64(c) }
					}
				}
			}
		}
		h ~= st.clean7_hits ~ (st.noisy7_hits << 1) ~ st.cap_absorbs
		h *= 0x100000001b3
	}
	rep.origin_root = h
	return rep
}

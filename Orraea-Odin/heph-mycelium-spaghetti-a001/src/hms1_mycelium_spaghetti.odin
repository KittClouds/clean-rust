package heph_mycelium_spaghetti_a001

// ============================================================================
// HEPH-MYCELIUM-SPAGHETTI-A001
//   Reruns the HEPH-SPAGHETTI-FANO-A006 Mahoraga Champions (C0 Crystal Serpent,
//   C1 Storm Serpent) across all 8 habitats x 2 noise regimes with:
//     - Only 0, 1, or 2 direct tile-wire connections (vs 15-wire OUROBOROS_Y),
//     - The 7 organs nested as NON-TOUCHING islands inside a 7x7 CFL-safe
//       integer PHYSIS mycelium gel (49 nodes, 84 edges, s_K=9, 4*112/512=0.875),
//     - Plus random 1-wire & 2-wire spaghetti + random island placement controls!
//   Standalone under Orraea-Odin/heph-mycelium-spaghetti-a001/.
//   Zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// ============================================================================

HMS1_TICKS :: u32(128)
HMS1_SEEDS :: u32(256) // 256 seeds * 16 hab/noise * 2 cfgs * 10 archs = 81,920 episodes (10.48M ticks)

Arch_Stats :: struct {
	arch_id:        u32,
	cfg_id:         u32,
	clean7_hits:    u64, // out of 7 * 256 * 128 = 229,376
	noisy7_hits:    u64, // out of 7 * 256 * 128 = 229,376
	h5_clean_hits:  u64, // out of 256 * 128 = 32,768 (must stay ~12.5%!)
	hab_clean_hits: [8]u64,
	hab_noisy_hits: [8]u64,
	wire_hops_sum:  u64,
	myc_deliv_sum:  u64,
	myc_carve_sum:  u64, // sum of (K_e - 4) at episode end across all 84 edges
	work_ops_sum:   u64,
	episodes:       u64,
}

Hms1_Full_Report :: struct {
	stats:      [20]Arch_Stats, // 2 cfgs (C0=0..9, C1=10..19) x 10 archs
	neg_clamps: u32,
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

// Roles identical to heph-spaghetti-fano-a006:
//   2=CS, 3=PW, 4=SP, 6=WV, 7=PAL, 8=GW_FAST, 9=GW_CRYS, 10=SYMP
@(private)
sf_role :: #force_inline proc "contextless" (cid, u: u32) -> u32 {
	if cid == 0 { r := [7]u32{6, 9, 2, 10, 7, 3, 8}; return r[u] } // C0_CRYSTAL (R2_S1)
	r := [7]u32{6, 8, 9, 2, 4, 7, 3}; return r[u]                  // C1_STORM   (R1_S2)
}

@(private)
is_mem :: #force_inline proc "contextless" (role: u32) -> bool { return role == 8 || role == 9 }
@(private)
is_ctx :: #force_inline proc "contextless" (role: u32) -> bool { return role == 4 || role == 10 }

// Exact G0_OUROBOROS_Y from heph-spaghetti-fano-a006 (15 directed wires)
@(private)
ouroboros_in_mask :: proc "contextless" (cid, u: u32) -> u32 {
	role := sf_role(cid, u)
	pred := u32(6) if u == 0 else (u - 1)
	m := u32(1) << pred
	if u == 2 { m |= u32(1) | (u32(1) << 1) }
	for s := u32(0); s < 7; s += 1 {
		sr := sf_role(cid, s)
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
eval_prog :: #force_inline proc "contextless" (pid, x_raw, xp_raw: u32, ops: ^u32) -> u32 {
	ops^ += 1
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

// ============================================================================
// 7x7 CFL-Safe Integer PHYSIS Mycelium Gel (49 nodes, 84 edges: 42 H + 42 V)
//   Non-touching island coordinates (minimum Manhattan separation = 3 hops!):
//     (0,0)=0, (0,3)=3, (0,6)=6, (3,3)=24, (6,0)=42, (6,3)=45, (6,6)=48
//   Wave-carried provenance `src_tag[cell]` propagates ONLY when actual integer
//   flux `fm > 0` crosses an edge (zero teleportation, zero oracle access!).
// ============================================================================

@(rodata)
ISLAND_CELLS := [7]u32{0, 3, 6, 24, 42, 45, 48}

@(private)
step_mycelium_7x7 :: proc "contextless" (
	gu: ^[49]u32,
	gtag: ^[49]u8,
	gkh: ^[42]u32,
	gkv: ^[42]u32,
	living: bool,
	t: u32,
	neg_clamps: ^u32,
	ops: ^u32,
) {
	du: [49]i32
	best_in: [49]u32
	new_tag := gtag^

	// 42 Horizontal edges (r in 0..6, c in 0..5)
	for r := 0; r < 7; r += 1 {
		row := r * 7; hrow := r * 6
		for c := 0; c < 6; c += 1 {
			i0 := row + c; i1 := i0 + 1; idx := hrow + c
			diff := i32(gu[i0]) - i32(gu[i1])
			ad := iabs32(diff)
			ke := gkh[idx]
			fm := (ke * ad) >> 9
			if diff > 0 {
				du[i0] -= i32(fm); du[i1] += i32(fm)
				if fm > best_in[i1] && gtag[i0] < 7 { best_in[i1] = fm; new_tag[i1] = gtag[i0] }
			} else if diff < 0 {
				du[i0] += i32(fm); du[i1] -= i32(fm)
				if fm > best_in[i0] && gtag[i1] < 7 { best_in[i0] = fm; new_tag[i0] = gtag[i1] }
			}
			if living {
				if ad >= 16 {
					ke += 8; if ke > 112 { ke = 112 }
				} else if (t & 7) == 0 && ke > 4 {
					rx := (ke - 4) >> 6; if rx == 0 { rx = 1 }
					ke = ke - rx if ke > 4 + rx else 4
				}
				gkh[idx] = ke
			}
		}
	}
	// 42 Vertical edges (r in 0..5, c in 0..6)
	for r := 0; r < 6; r += 1 {
		row := r * 7
		for c := 0; c < 7; c += 1 {
			i0 := row + c; i1 := i0 + 7; idx := row + c
			diff := i32(gu[i0]) - i32(gu[i1])
			ad := iabs32(diff)
			ke := gkv[idx]
			fm := (ke * ad) >> 9
			if diff > 0 {
				du[i0] -= i32(fm); du[i1] += i32(fm)
				if fm > best_in[i1] && gtag[i0] < 7 { best_in[i1] = fm; new_tag[i1] = gtag[i0] }
			} else if diff < 0 {
				du[i0] += i32(fm); du[i1] -= i32(fm)
				if fm > best_in[i0] && gtag[i1] < 7 { best_in[i0] = fm; new_tag[i0] = gtag[i1] }
			}
			if living {
				if ad >= 16 {
					ke += 8; if ke > 112 { ke = 112 }
				} else if (t & 7) == 0 && ke > 4 {
					rx := (ke - 4) >> 6; if rx == 0 { rx = 1 }
					ke = ke - rx if ke > 4 + rx else 4
				}
				gkv[idx] = ke
			}
		}
	}
	for i := 0; i < 49; i += 1 {
		v := i32(gu[i]) + du[i]
		if v < 0 { neg_clamps^ += 1; v = 0 }
		uv := u32(v)
		dm := uv >> 5
		if dm == 0 && uv > 0 { dm = 1 }
		gu[i] = uv - dm if uv > dm else 0
		if gu[i] == 0 {
			gtag[i] = 7 // silent cell has no active wave provenance
		} else {
			gtag[i] = new_tag[i]
		}
	}
	ops^ += 84 + 49
}

// Build sparse direct wire incoming masks (0, 1, or 2 wires total across the 7 organs!)
@(private)
build_arch_wiring :: proc "contextless" (
	arch_id, cid, seed: u32,
) -> (in_masks: [7]u32, island_pos: [7]u32, use_gel: bool, gel_living: bool) {
	island_pos = ISLAND_CELLS
	if arch_id == 0 {
		for u := u32(0); u < 7; u += 1 { in_masks[u] = ouroboros_in_mask(cid, u) }
		return in_masks, island_pos, false, false
	}
	if arch_id == 1 { return in_masks, island_pos, false, false } // A1_ISOLATED_0W

	// Locate key roles for curated 1-wire / 2-wire anchors: CS(2), CTX(4/10), PAL(7), CRYS(9)
	s_cs, s_ctx, s_pal, s_crys: u32
	for u := u32(0); u < 7; u += 1 {
		r := sf_role(cid, u)
		if r == 2 { s_cs = u }
		if r == 4 || r == 10 { s_ctx = u }
		if r == 7 { s_pal = u }
		if r == 9 { s_crys = u }
	}

	if arch_id == 2 || arch_id == 6 {
		// 1 curated wire: CTX -> CRYS (feeds context partition into Crystal memory)
		in_masks[s_crys] |= u32(1) << s_ctx
		return in_masks, island_pos, (arch_id == 6), (arch_id == 6)
	}
	if arch_id == 3 || arch_id == 7 {
		// 2 curated wires: CTX -> CRYS + CS -> PAL
		in_masks[s_crys] |= u32(1) << s_ctx
		in_masks[s_pal] |= u32(1) << s_cs
		return in_masks, island_pos, (arch_id == 7), (arch_id == 7)
	}
	if arch_id == 4 { return in_masks, island_pos, true, false } // A4_0W_FROZEN_GEL
	if arch_id == 5 { return in_masks, island_pos, true, true }  // A5_0W_PURE_MYCELIUM

	// A8 (1 random wire) & A9 (2 random wires) + random permutation of the 7 non-touching island positions!
	prng := (seed * 2654435761) ~ (arch_id * 2246822519) ~ 0x9E3779B9
	// Fisher-Yates shuffle of island_pos using power-of-two rejection (zero `%`!)
	for i := u32(6); i > 0; i -= 1 {
		j := u32(7)
		for j > i { j = (lcg(&prng) >> 16) & 7 }
		tmp := island_pos[i]; island_pos[i] = island_pos[j]; island_pos[j] = tmp
	}
	n_wires := u32(1) if arch_id == 8 else u32(2)
	added: u32 = 0
	for added < n_wires {
		src := u32(7); dst := u32(7)
		for src >= 7 { src = (lcg(&prng) >> 16) & 7 }
		for dst >= 7 || dst == src { dst = (lcg(&prng) >> 16) & 7 }
		if ((in_masks[dst] >> src) & 1) == 0 {
			in_masks[dst] |= u32(1) << src
			added += 1
		}
	}
	return in_masks, island_pos, true, true
}

@(private)
run_one_episode :: proc "contextless" (
	arch_id, cid, habitat, noise_id, seed: u32,
	neg_clamps: ^u32,
) -> (correct_all: u32, wire_hops: u32, myc_deliv: u32, myc_carve: u32, work_ops: u32) {
	rng := seed ~ 0x5FA66006
	if rng == 0 { rng = 0x12345678 }
	ntbl := [8]u32{69, 86, 99, 113, 76, 91, 105, 118}
	novel_prog := ntbl[seed & 7]

	use_therm := (cid == 0)
	use_echo  := (cid == 1)

	in_masks, island_pos, use_gel, gel_living := build_arch_wiring(arch_id, cid, seed)

	// Mycelium gel state (cold K=4 everywhere initially!)
	gu:   [49]u32
	gtag: [49]u8
	gkh:  [42]u32
	gkv:  [42]u32
	for i := 0; i < 49; i += 1 { gtag[i] = 7 }
	for e := 0; e < 42; e += 1 { gkh[e] = 4; gkv[e] = 4 }

	n_law     := [7]u32{0, 1, 2, 3, 0, 1, 2}
	n_shelter := [7]u32{0, 1, 2, 3, 0, 1, 2}
	n_lease0  := [7]u32{0, 1, 2, 3, 0, 1, 2}
	n_lease1  := [7]u32{1, 2, 3, 0, 1, 2, 3}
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
		n_ctx[u][0] = u & 3
		n_ctx[u][1] = (u + 1) & 3
		n_ctx[u][2] = (u + 2) & 3
	}

	symp_sc: [3][3][4]u32
	hx, hxp, hy, hctx, env_true_hist: [8]u32
	xp_raw: u32 = 8; ctx3: u32 = 0

	for t := u32(0); t < HMS1_TICKS; t += 1 {
		x_raw := (lcg(&rng) >> 16) & 15
		y_true: u32 = 0; dops: u32 = 0
		if habitat == 0 {
			y_true = eval_prog((t >> 4) & 3, x_raw, xp_raw, &dops)
		} else if habitat == 1 {
			y_true = eval_prog(1 if (t >= 64 && t < 96) else 0, x_raw, xp_raw, &dops)
		} else if habitat == 2 {
			y_true = eval_prog(0 if t < 40 else 2, x_raw, xp_raw, &dops)
		} else if habitat == 3 {
			y_true = eval_prog(ctx3, x_raw, xp_raw, &dops)
		} else if habitat == 4 {
			if t < 32 { y_true = eval_prog(0, x_raw, xp_raw, &dops) } else if t < 64 { y_true = eval_prog(2, x_raw, xp_raw, &dops) } else if t < 96 { y_true = eval_prog(18, x_raw, xp_raw, &dops) } else { y_true = eval_prog(novel_prog, x_raw, xp_raw, &dops) }
		} else if habitat == 5 {
			y_true = (lcg(&rng) >> 20) & 7
		} else if habitat == 6 {
			if t < 32 { y_true = eval_prog(0, x_raw, xp_raw, &dops) } else if t < 80 { y_true = eval_prog(1, x_raw, xp_raw, &dops) } else { y_true = eval_prog(2, x_raw, xp_raw, &dops) }
		} else {
			y_true = eval_prog(0 if (t & 1) == 0 else 2, x_raw, xp_raw, &dops)
		}

		slot_t := t & 7
		env_true_hist[slot_t] = y_true

		// Organ predictions & weighted vote
		n_pred: [7]u32
		votes:  [8]u32
		for u := u32(0); u < 7; u += 1 {
			lid := n_law[u]; pm := n_pmode[u]
			if pm > 0 { lid = n_ctx[u][branch_at(pm, ctx3, x_raw, t)] }
			n_pred[u] = eval_prog(lid, x_raw, xp_raw, &work_ops)
			votes[n_pred[u]] += n_wt[u]
		}
		y_hat: u32 = 0; best_v: u32 = 0
		for sym := u32(0); sym < 8; sym += 1 {
			if votes[sym] > best_v { best_v = votes[sym]; y_hat = sym }
		}
		if y_hat == y_true { correct_all += 1 }

		// Observation with lag / ambush / 20% erasure noise (exact sf6 contract)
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
			if eval_prog(c4, x_raw, xp_raw, &work_ops) == y_obs {
				b1 := ctx3
				b2 := u32(1) if x_raw >= 8 else u32(0)
				b3 := t & 1
				if symp_sc[0][b1][c4] < 15 { symp_sc[0][b1][c4] += 2 }
				if symp_sc[1][b2][c4] < 15 { symp_sc[1][b2][c4] += 2 }
				if symp_sc[2][b3][c4] < 15 { symp_sc[2][b3][c4] += 2 }
			}
		}

		// Step surrounding 7x7 PHYSIS mycelium gel (before organ updates!)
		// Confident organs (n_wt >= 6) pulse their island cell; waves diffuse & carve conduits!
		if use_gel {
			for v := u32(0); v < 7; v += 1 {
				if n_wt[v] >= 6 {
					cell := island_pos[v]
					gu[cell] += 96
					gtag[cell] = u8(v)
				}
			}
			step_mycelium_7x7(&gu, &gtag, &gkh, &gkv, gel_living, t * 2, neg_clamps, &work_ops)
			step_mycelium_7x7(&gu, &gtag, &gkh, &gkv, gel_living, t * 2 + 1, neg_clamps, &work_ops)
		}

		for u := u32(0); u < 7; u += 1 {
			role := sf_role(cid, u)
			inm := in_masks[u]

			best_nb_w: u32 = 0; nb_law := n_law[u]; nb_lag := n_lag[u]; nb_pm := n_pmode[u]
			nb_has := false; nb_u := u

			// 1. Direct tile-wire neighbors (0, 1, 2, or 15 wires)
			for v := u32(0); v < 7; v += 1 {
				if ((inm >> v) & 1) != 0 {
					wire_hops += 1
					if n_wt[v] > best_nb_w {
						best_nb_w = n_wt[v]; nb_law = n_law[v]; nb_lag = n_lag[v]; nb_pm = n_pmode[v]; nb_u = v; nb_has = true
					}
				}
			}

			// 2. Wireless Mycelium delivery! Only if a real integer gel wave from another island
			//    physically reached island_pos[u] (gu >= 2 && gtag != u && gtag < 7)!
			if use_gel {
				ucell := island_pos[u]
				src := u32(gtag[ucell])
				if gu[ucell] >= 2 && src < 7 && src != u {
					myc_deliv += 1
					if n_wt[src] > best_nb_w {
						best_nb_w = n_wt[src]; nb_law = n_law[src]; nb_lag = n_lag[src]; nb_pm = n_pmode[src]; nb_u = src; nb_has = true
					}
				}
			}

			eff_lag := n_lag[u] if t >= n_lag[u] else 0
			ex := hx[(t - eff_lag) & 7]; exp := hxp[(t - eff_lag) & 7]; ec := hctx[(t - eff_lag) & 7]
			cur_br := branch_at(n_pmode[u], ec, ex, t - eff_lag)
			cur_lid := n_ctx[u][cur_br] if n_pmode[u] > 0 else n_law[u]

			ok_u := (eval_prog(cur_lid, ex, exp, &work_ops) == y_obs)
			if ok_u {
				if use_therm && n_pmiss[u] != 0 {
					n_mu[u] = 16 if n_mu[u] + 5 > 16 else (n_mu[u] + 5)
				}
				n_pmiss[u] = 0; n_csusp[u] = 0
				if n_wt[u] < 15 { n_wt[u] += 2 }
				n_calm[u] += 1
				if use_therm && n_calm[u] >= 4 && n_mu[u] > 0 { n_mu[u] -= 1 }
				if n_pmode[u] > 0 {
					if n_bsusp[u][cur_br] > 0 { n_bsusp[u][cur_br] -= 1 }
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

				if role == 9 && n_pmode[u] == 0 {
					n_csusp[u] += 1
					if n_csusp[u] < 2 { continue }
					n_csusp[u] = 0
				}
				if n_pmode[u] > 0 {
					susp_thr := u32(2) if n_bhits[u][cur_br] >= 2 else u32(1)
					if use_therm && n_mu[u] < 4 { susp_thr = 1 }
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
								if t >= k + lg && eval_prog(c4, hx[(t - k - lg) & 7], hxp[(t - k - lg) & 7], &work_ops) == hy[(t - k) & 7] { sc += 1 }
							}
							if sc > bs { bs = sc; bl = lg }
						}
					}
					if bs >= 3 { n_lag[u] = bl }
				}

				if (role == 10 || (role == 4 && use_echo)) && t >= 4 && n_pmode[u] == 0 && n_lag[u] == 0 {
					best_pm: u32 = 0; best_diff: u32 = 0
					b_l0: u32 = 0; b_l1: u32 = 0; b_l2: u32 = 0
					for pm := u32(1); pm <= 3; pm += 1 {
						pm0 := pm - 1
						nb := u32(3) if pm == 1 else u32(2)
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

				if use_echo && n_pmode[u] == 0 {
					leases := [2]u32{n_lease0[u], n_lease1[u]}
					for li := u32(0); li < 2; li += 1 {
						lc := leases[li]
						if lc != cur_lid && eval_prog(lc, ex, exp, &work_ops) == y_obs {
							lh: u32 = 0
							for k := u32(0); k < 4; k += 1 {
								if t >= k + eff_lag && eval_prog(lc, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { lh += 1 }
							}
							if lh >= 2 && lh + 1 > best_h { best_h = lh + 1; best_c = lc }
						}
					}
				}
				if nb_has && eval_prog(nb_law, ex, exp, &work_ops) == y_obs {
					nh: u32 = 0
					for k := u32(0); k < wlen; k += 1 {
						if t >= k + eff_lag {
							tkx := (t - k - eff_lag) & 7; tky := (t - k) & 7
							if n_pmode[u] > 0 && branch_at(n_pmode[u], hctx[tkx], hx[tkx], t - k - eff_lag) != cur_br { continue }
							if eval_prog(nb_law, hx[tkx], hxp[tkx], &work_ops) == hy[tky] { nh += 1 }
						}
					}
					if nh > best_h { best_c = nb_law; best_h = nh }
				}
				if is_mem(role) && eval_prog(n_shelter[u], ex, exp, &work_ops) == y_obs {
					if 3 > best_h { best_c = n_shelter[u]; best_h = 3 }
				}
				for c4 := u32(0); c4 < 4; c4 += 1 {
					if eval_prog(c4, ex, exp, &work_ops) == y_obs {
						h: u32 = 0
						for k := u32(0); k < wlen; k += 1 {
							if t >= k + eff_lag {
								tkx := (t - k - eff_lag) & 7; tky := (t - k) & 7
								if n_pmode[u] > 0 && branch_at(n_pmode[u], hctx[tkx], hx[tkx], t - k - eff_lag) != cur_br { continue }
								if eval_prog(c4, hx[tkx], hxp[tkx], &work_ops) == hy[tky] { h += 1 }
							}
						}
						if h > best_h { best_h = h; best_c = c4 }
					}
				}
				if role == 3 && best_h < 4 {
					for c16 := u32(16); c16 < 32; c16 += 1 {
						if eval_prog(c16, ex, exp, &work_ops) == y_obs {
							h: u32 = 0
							for k := u32(0); k < 4; k += 1 {
								if t >= k + eff_lag && eval_prog(c16, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { h += 1 }
							}
							if h > best_h { best_h = h; best_c = c16 }
						}
					}
				}
				if role == 7 && best_h < 4 {
					for code := u32(0); code < 64; code += 1 {
						pid := 64 + code
						if eval_prog(pid, ex, exp, &work_ops) == y_obs {
							h: u32 = 0
							for k := u32(0); k < 4; k += 1 {
								if t >= k + eff_lag && eval_prog(pid, hx[(t - k - eff_lag) & 7], hxp[(t - k - eff_lag) & 7], &work_ops) == hy[(t - k) & 7] { h += 1 }
							}
							if h > best_h { best_h = h; best_c = pid }
						}
					}
				}

				req_h := u32(2)
				if role == 8 { req_h = 1 } else if use_therm && n_mu[u] < 4 && n_pmode[u] == 0 { req_h = 1 }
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

	if use_gel {
		for e := 0; e < 42; e += 1 {
			myc_carve += (gkh[e] - 4) + (gkv[e] - 4)
		}
	}
	return correct_all, wire_hops, myc_deliv, myc_carve, work_ops
}

run_heph_mycelium_spaghetti_a001 :: proc "contextless" () -> (rep: Hms1_Full_Report) {
	h: u64 = 0xcbf29ce484222325
	for cid := u32(0); cid < 2; cid += 1 {
		for aid := u32(0); aid < 10; aid += 1 {
			idx := cid * 10 + aid
			st := &rep.stats[idx]
			st.arch_id = aid
			st.cfg_id = cid
			for hab := u32(0); hab < 8; hab += 1 {
				for nid := u32(0); nid < 2; nid += 1 {
					for s := u32(0); s < HMS1_SEEDS; s += 1 {
						seed := (hab << 12) | (nid << 10) | (s + 1)
						c, wh, md, mc, wo := run_one_episode(aid, cid, hab, nid, seed, &rep.neg_clamps)
						st.wire_hops_sum += u64(wh)
						st.myc_deliv_sum += u64(md)
						st.myc_carve_sum += u64(mc)
						st.work_ops_sum  += u64(wo)
						st.episodes      += 1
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
			h ~= st.clean7_hits ~ (st.noisy7_hits << 1) ~ st.myc_deliv_sum
			h *= 0x100000001b3
		}
	}
	rep.origin_root = h
	return rep
}

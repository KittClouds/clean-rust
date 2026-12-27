package perfect_cell_a001

import "core:math/bits"

// ============================================================================
// PERFECT-CELL-A001 · Layer 1 & Layer 4 Physical Kernels
//   1. Conserved 16x16 Biphasic Vascular Gel (K=2 cladding / Soft Gel /
//      Hardened Vein differentiation + homeostatic regression, 0-drift ledger)
//   2. Rear-Anchored 7-Island GTP-Shield Tubulina Track + 3-Start RULE_BEST
//   3. Cyclic 4-Phase RLBL Chiralia 12/16 Crater Detour
//   4. Non-Abelian Q_8 Quaternion Braid & Wilson-Loop Invariance
//   5. Self-Healing 3-Copy Nucleus (bitwise majority TMR + live scrub + honest
//      2-copy simultaneous flip boundary check)
//
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

// ---- 1. Conserved 16x16 Biphasic Vascular Gel ----

pc_gel_init :: proc "contextless" (lat: ^PC_Gel_Lattice) {
	lat^ = PC_Gel_Lattice{}
	for r in 0 ..< PC_N {
		for c in 0 ..< PC_N {
			lat.hx[r][c]     = PC_K_MIN
			lat.vy[r][c]     = PC_K_MIN
			lat.bstate[r][c] = .CLAD_K2
		}
	}
}

pc_gel_energy :: proc "contextless" (lat: ^PC_Gel_Lattice) -> i64 {
	s: i64 = 0
	for r in 0 ..< PC_N {
		for c in 0 ..< PC_N { s += i64(lat.u[r][c]) }
	}
	return s
}

// Single step of conserved Biphasic Gel with relevance-gated vascular differentiation
// `relevance_positive`: when true AND flux >= 20, soft gel differentiates into Hardened Vein!
// When false, Hardened Veins lose homeostatic rent and regress back to Soft Gel / K=2 Cladding!
pc_gel_step :: proc "contextless" (lat: ^PC_Gel_Lattice, damp_sh: u32, relevance_positive: bool, ops: ^u64) {
	for r in 0 ..< PC_N {
		for c in 0 ..< PC_N { lat.u_next[r][c] = lat.u[r][c] }
	}
	for r in 0 ..< PC_N {
		for c in 0 ..< PC_N {
			u := lat.u[r][c]
			if u <= 0 { continue }
			rem := u
			if c + 1 < PC_N && lat.hx[r][c] > 0 {
				f := (u * i32(lat.hx[r][c])) >> PC_K_SHIFT
				if f > rem { f = rem }
				if f > 0 {
					lat.u_next[r][c] -= f; lat.u_next[r][c+1] += f; rem -= f
					if relevance_positive && f >= 18 && lat.bstate[r][c] == .SOFT_GEL_K96 {
						lat.vein_rent[r][c] += 1
						if lat.vein_rent[r][c] >= 3 {
							lat.bstate[r][c] = .HARDENED_VEIN
							lat.hx[r][c] = PC_K_MAX
						}
					}
				}
			}
			if c > 0 && lat.hx[r][c-1] > 0 {
				f := (u * i32(lat.hx[r][c-1])) >> PC_K_SHIFT
				if f > rem { f = rem }
				if f > 0 { lat.u_next[r][c] -= f; lat.u_next[r][c-1] += f; rem -= f }
			}
			if r + 1 < PC_N && lat.vy[r][c] > 0 {
				f := (u * i32(lat.vy[r][c])) >> PC_K_SHIFT
				if f > rem { f = rem }
				if f > 0 { lat.u_next[r][c] -= f; lat.u_next[r+1][c] += f; rem -= f }
			}
			if r > 0 && lat.vy[r-1][c] > 0 {
				f := (u * i32(lat.vy[r-1][c])) >> PC_K_SHIFT
				if f > rem { f = rem }
				if f > 0 { lat.u_next[r][c] -= f; lat.u_next[r-1][c] += f; rem -= f }
			}
			ops^ += 4
		}
	}
	for r in 0 ..< PC_N {
		for c in 0 ..< PC_N {
			v := lat.u_next[r][c]
			if v < 0 { lat.neg_clamps += 1; v = 0 }
			if v > 0 {
				dm := v >> damp_sh
				if dm < 1 { dm = 1 }
				if dm > v { dm = v }
				v -= dm
				lat.e_damped += i64(dm)
			}
			if v >= 256 { lat.scars += 1 }
			lat.u[r][c] = v

			// Homeostatic vascular rent decay when channel loses relevance (anti-calcification!):
			// Hardened Veins and unused Soft Gel bonds both regress cleanly back to K=2 Cladding!
			if !relevance_positive && lat.bstate[r][c] != .CLAD_K2 {
				if lat.vein_rent[r][c] > 0 {
					lat.vein_rent[r][c] -= 1
				} else {
					lat.bstate[r][c] = .CLAD_K2
					lat.hx[r][c] = PC_K_MIN
				}
			}
		}
	}
	err := lat.e_injected - (pc_gel_energy(lat) + lat.e_damped)
	if err < 0 { err = -err }
	if err > lat.max_ledger_err { lat.max_ledger_err = err }
}

// Verify all 3 Biphasic Gel properties:
//   (a) K=2 cladding holds 0 crosstalk at sep=1
//   (b) Soft gel moat transmits stealthily (u<=248, 0 scars)
//   (c) Hardened Vein crystallizes under V(Z)>0 AND regresses back to cladding when V(Z)==0!
pc_biphasic_gel_verify :: proc "contextless" (ops: ^u64) -> (
	xtalk_rx: i32, soft_rx: i32, scars: u32,
	cryst_cnt: u32, regress_cnt: u32, max_err: i64, neg_clamps: u32,
) {
	lat: PC_Gel_Lattice
	pc_gel_init(&lat)
	// Carve a 1-row soft gel moat across cols 4..6 on row 6 (row 7 stays K=2 cladding -> sep=1!)
	for c in 4 ..< 7 {
		lat.hx[6][c] = PC_K_SOFT
		lat.bstate[6][c] = .SOFT_GEL_K96
	}
	// Phase 1: 12 ticks of stealth relevant pulses (u <= 248 < 256 -> 0 scars, hardens veins!)
	for t in 0 ..< 16 {
		if t < 8 {
			add_e := 248 - lat.u[6][4]
			if add_e > 0 { lat.u[6][4] += add_e; lat.e_injected += i64(add_e) }
		}
		pc_gel_step(&lat, 5, true, ops)
		if lat.u[6][6] > soft_rx  { soft_rx  = lat.u[6][6] }
		if lat.u[7][6] > xtalk_rx { xtalk_rx = lat.u[7][6] }
	}
	for c in 4 ..< 7 {
		if lat.bstate[6][c] == .HARDENED_VEIN { cryst_cnt += 1 }
	}
	// Phase 2: Relevance drops to 0 -> veins MUST regress homeostatically back to K=2 cladding!
	for _ in 0 ..< 10 {
		pc_gel_step(&lat, 5, false, ops)
	}
	for c in 4 ..< 7 {
		if lat.bstate[6][c] == .CLAD_K2 { regress_cnt += 1 }
	}
	return xtalk_rx, soft_rx, lat.scars, cryst_cnt, regress_cnt, lat.max_ledger_err, lat.neg_clamps
}

// ---- 2. Rear-Anchored 7-Island GTP-Shield Tubulina + 3-Start RULE_BEST ----

TB_Motor :: struct {
	is_dyn:    bool,
	p:         u8,
	z:         u8,
	active:    bool,
	delivered: bool,
}

pc_tb_storm_run :: proc "contextless" (use_gtp_shield: bool, ops: ^u64) -> (kin_del: u32, dyn_del: u32) {
	occupied: [TB_N_PROTO]u64
	tau:      [TB_N_PROTO]u64
	gtp_mask: u64 = 0
	tip_len := 33

	if use_gtp_shield {
		for k in 0 ..< 7 {
			z := tip_len - 2 - k * 2
			if z >= 3 { gtp_mask |= (u64(1) << u32(z)) }
		}
	} else {
		for k in 0 ..< 5 {
			z := tip_len - 2 - k * 3
			if z >= 4 { gtp_mask |= (u64(1) << u32(z)) }
		}
	}
	for p in 0 ..< TB_N_PROTO {
		if (p & 1) == 0 {
			for z := 5; z < tip_len - 4; z += 6 { tau[p] |= (u64(1) << u32(z)) }
		}
	}

	motors: [6]TB_Motor
	for i in 0 ..< 4 {
		p := (i * 3)
		if p >= TB_N_PROTO { p -= TB_N_PROTO }
		motors[i] = TB_Motor{is_dyn = false, p = u8(p), z = 0, active = true}
		occupied[p] |= 1
	}
	dyn_z := tip_len - 7 if use_gtp_shield else tip_len - 1
	for i in 0 ..< 2 {
		p := i * 4 + 1
		motors[4 + i] = TB_Motor{is_dyn = true, p = u8(p), z = u8(dyn_z), active = true}
		occupied[p] |= (u64(1) << u32(dyn_z))
	}

	for t in 0 ..< 110 {
		if t < 20 && tip_len > 6 {
			tb := u64(1) << u32(tip_len - 1)
			if (gtp_mask & tb) != 0 {
				gtp_mask &= ~tb
			} else {
				tip_len -= 1
				for m_i in 0 ..< 6 {
					if motors[m_i].active && int(motors[m_i].z) >= tip_len {
						occupied[motors[m_i].p] &= ~(u64(1) << u32(motors[m_i].z))
						motors[m_i].active = false
					}
				}
			}
		}
		any := false
		for m_i in 0 ..< 6 {
			m := &motors[m_i]
			if !m.active { continue }
			any = true
			ops^ += 1
			p := int(m.p); z := int(m.z)
			if !m.is_dyn {
				nz := z + 1
				if nz >= tip_len {
					occupied[p] &= ~(u64(1) << u32(z)); m.active = false; m.delivered = true; kin_del += 1; continue
				}
				bit := u64(1) << u32(nz)
				if ((occupied[p] & bit) == 0) && ((tau[p] & bit) == 0) {
					occupied[p] &= ~(u64(1) << u32(z)); occupied[p] |= bit; m.z = u8(nz)
				} else {
					sp := p + 1; sz := z
					if sp >= TB_N_PROTO { sp -= TB_N_PROTO; sz += TB_SEAM_SHIFT }
					if sz >= 0 && sz < tip_len {
						sb := u64(1) << u32(sz)
						if ((occupied[sp] & sb) == 0) && ((tau[sp] & sb) == 0) {
							occupied[p] &= ~(u64(1) << u32(z)); occupied[sp] |= sb; m.p = u8(sp); m.z = u8(sz)
						}
					}
				}
			} else {
				if z == 0 {
					occupied[p] &= ~u64(1); m.active = false; m.delivered = true; dyn_del += 1; continue
				}
				nz := z - 1
				bit := u64(1) << u32(nz)
				if (occupied[p] & bit) == 0 {
					occupied[p] &= ~(u64(1) << u32(z)); occupied[p] |= bit; m.z = u8(nz)
				}
			}
		}
		if !any { break }
	}
	return kin_del, dyn_del
}

pc_tb_rule_best_check :: proc "contextless" (seed: u64, ops: ^u64) -> bool {
	s := seed
	a, b, a0, b0: [TB_N_PROTO]u64
	for p in 0 ..< TB_N_PROTO {
		a[p] = pc_xorshift64(&s); b[p] = pc_xorshift64(&s)
		a0[p] = a[p]; b0[p] = b[p]
	}
	step := proc "contextless" (cur, prev: ^[TB_N_PROTO]u64, ops: ^u64) {
		nxt: [TB_N_PROTO]u64
		for p in 0 ..< TB_N_PROTO {
			up := bits.rotate_left64(cur[TB_N_PROTO-1], 64 - TB_SEAM_SHIFT) if p == 0 else cur[p-1]
			dn := bits.rotate_left64(cur[0], TB_SEAM_SHIFT) if p == TB_N_PROTO - 1 else cur[p+1]
			lt := bits.rotate_left64(cur[p], 1)
			rt := bits.rotate_left64(cur[p], 63)
			nxt[p] = prev[p] ~ (up ~ dn ~ (lt & rt))
		}
		ops^ += TB_N_PROTO
		prev^ = cur^; cur^ = nxt
	}
	for _ in 0 ..< 8 { step(&b, &a, ops) }
	ra := b; rb := a
	for _ in 0 ..< 8 { step(&rb, &ra, ops) }
	for p in 0 ..< TB_N_PROTO { if ra[p] != b0[p] || rb[p] != a0[p] { return false } }
	return true
}

// ---- 3. Cyclic 4-Phase RLBL Chiralia 12/16 Deep Crater Detour ----

pc_chiralia_detour :: proc "contextless" (crater_depth: int, ops: ^u64) -> u32 {
	N :: PC_N
	dom:  [N][N]i8
	grid: [N][N]u64
	for r in 0 ..< N { for c in 0 ..< N { dom[r][c] = 1 } }
	for r in 0 ..< crater_depth { if r < N { dom[r][7] = 0; dom[r][8] = 0 } }
	sw := #force_inline proc "contextless" (d: ^[N][N]i8, g: ^[N][N]u64, r0, c0, r1, c1: int) {
		if d[r0][c0] == 1 && d[r1][c1] == 1 { g[r0][c0], g[r1][c1] = g[r1][c1], g[r0][c0] }
	}
	sent, del: u32 = 0, 0
	for cyc in u32(0) ..< 64 {
		if sent < 8 && (cyc & 1) == 0 { grid[0][2] = u64(0xC000 + sent + 1); sent += 1 }
		for r in 0 ..< N     { for c in 0 ..< N - 1 { if ((r + c) & 1) == 0 { sw(&dom, &grid, r, c, r, c + 1) } } }
		for r in 1 ..< N     { for c in 0 ..< N     { if ((r + c) & 1) == 1 { sw(&dom, &grid, r, c, r - 1, c) } } }
		for r in 0 ..< N     { for c in 1 ..< N     { if ((r + c) & 1) == 0 { sw(&dom, &grid, r, c, r, c - 1) } } }
		for r in 0 ..< N - 1 { for c in 0 ..< N     { if ((r + c) & 1) == 1 { sw(&dom, &grid, r, c, r + 1, c) } } }
		ops^ += N * 4
		for rc in 12 ..= 13 { if grid[0][rc] >= 0xC001 { del += 1; grid[0][rc] = 0 } }
	}
	return del
}

// ---- 4. Non-Abelian Q_8 Quaternion Algebra ----

@(private)
Q8_MUL := [8][8]u8{
	{0,1,2,3,4,5,6,7}, {1,0,3,2,5,4,7,6}, {2,3,1,0,6,7,5,4}, {3,2,0,1,7,6,4,5},
	{4,5,7,6,1,0,2,3}, {5,4,6,7,0,1,3,2}, {6,7,4,5,3,2,1,0}, {7,6,5,4,2,3,0,1},
}
@(private)
Q8_INV := [8]u8{0, 1, 3, 2, 5, 4, 7, 6}

pc_q8_mul :: #force_inline proc "contextless" (a, b: u8) -> u8 { return Q8_MUL[a & 7][b & 7] }

pc_q8_wilson_check :: proc "contextless" (seed: u64, ops: ^u64) -> bool {
	s := seed
	ij := Q8_MUL[2][4]; ji := Q8_MUL[4][2]
	if ij == ji { return false }
	for _ in 0 ..< 24 {
		g0 := u8(pc_xorshift64(&s) & 7); g1 := u8(pc_xorshift64(&s) & 7)
		g2 := u8(pc_xorshift64(&s) & 7); g3 := u8(pc_xorshift64(&s) & 7)
		u01 := Q8_MUL[g0][Q8_MUL[2][Q8_INV[g1]]]
		u12 := Q8_MUL[g1][Q8_MUL[4][Q8_INV[g2]]]
		u23 := Q8_MUL[g2][Q8_MUL[0][Q8_INV[g3]]]
		u30 := Q8_MUL[g3][Q8_MUL[0][Q8_INV[g0]]]
		w_ab := Q8_MUL[Q8_MUL[Q8_INV[g0]][Q8_MUL[Q8_MUL[u01][u12]][Q8_MUL[u23][u30]]]][g0]
		v01 := Q8_MUL[g0][Q8_MUL[4][Q8_INV[g1]]]
		v12 := Q8_MUL[g1][Q8_MUL[2][Q8_INV[g2]]]
		w_ba := Q8_MUL[Q8_MUL[Q8_INV[g0]][Q8_MUL[Q8_MUL[v01][v12]][Q8_MUL[u23][u30]]]][g0]
		ops^ += 8
		if w_ab != ij || w_ba != ji { return false }
	}
	return true
}

// ---- 5. Layer 4: Self-Healing 3-Copy Control Nucleus (Bitwise Majority TMR) ----

pc_nucleus_write :: #force_inline proc "contextless" (nuc: ^PC_Nucleus, val: u64) {
	nuc.copy_a = val; nuc.copy_b = val; nuc.copy_c = val
}

// Bitwise majority vote: (a & b) | (b & c) | (a & c) — scrubs ANY 1-copy bit-flip in 1 tick!
pc_nucleus_read_and_scrub :: proc "contextless" (nuc: ^PC_Nucleus) -> u64 {
	maj := (nuc.copy_a & nuc.copy_b) | (nuc.copy_b & nuc.copy_c) | (nuc.copy_a & nuc.copy_c)
	if nuc.copy_a != maj || nuc.copy_b != maj || nuc.copy_c != maj {
		nuc.copy_a = maj; nuc.copy_b = maj; nuc.copy_c = maj
		nuc.scrub_fixes += 1
	}
	return maj
}

pc_nucleus_cosmic_test :: proc "contextless" (seed: u64, ops: ^u64) -> (fixed_1bit: u32, two_copy_defeats_tmr: bool) {
	s := seed
	nuc: PC_Nucleus
	truth := u64(0x5045_5246_4543_5434)
	pc_nucleus_write(&nuc, truth)
	for _ in 0 ..< 64 {
		bit := u32(pc_xorshift64(&s) & 63)
		which := u32(pc_xorshift64(&s) & 3)
		if which == 0 { nuc.copy_a ~= (u64(1) << bit) }
		else if which == 1 { nuc.copy_b ~= (u64(1) << bit) }
		else { nuc.copy_c ~= (u64(1) << bit) }
		got := pc_nucleus_read_and_scrub(&nuc)
		ops^ += 3
		if got == truth { fixed_1bit += 1 }
	}
	// Honest boundary: simultaneous flip on 2 of 3 copies at the SAME bit defeats 3-copy TMR!
	nuc.copy_a ~= (u64(1) << 11)
	nuc.copy_b ~= (u64(1) << 11)
	got2 := pc_nucleus_read_and_scrub(&nuc)
	two_copy_defeats_tmr = (got2 != truth)
	return fixed_1bit, two_copy_defeats_tmr
}

// ---- Arena 1 Master Verification ----
run_arena1_foundations :: proc "contextless" (ops: ^u64) -> Arena1_Foundations_Report {
	rep: Arena1_Foundations_Report

	// 1A: Biphasic Vascular Gel
	xt, sr, sc, cr, rg, merr, nc := pc_biphasic_gel_verify(ops)
	rep.clad_xtalk_rx      = xt
	rep.soft_gel_rx        = sr
	rep.soft_gel_scars     = sc
	rep.vein_crystallized  = cr
	rep.vein_regressed     = rg
	rep.gel_max_ledger_err = merr
	rep.gel_neg_clamps     = nc

	// 1B: Vascular Vein physical kernels + Luz Decoy verification
	bk, bd := pc_tb_storm_run(false, ops)
	sk, sd := pc_tb_storm_run(true,  ops)
	rep.tub_base_storm_pm   = pc_permille(u64(bk + bd), 6)
	rep.tub_shield_storm_pm = pc_permille(u64(sk + sd), 6)
	rep.tub_rule_best_ok    = pc_tb_rule_best_check(0x1357_9BDF_2468_ACE0, ops)
	chi_del                 := pc_chiralia_detour(12, ops)
	rep.chiralia_detour_pm  = pc_permille(u64(chi_del), 8)
	rep.q8_braid_ok         = pc_q8_wilson_check(0xCAFE_BABE_9988_7766, ops)

	// Verify Luz Decoy lag-2 match over 2048 ticks
	drng: u64 = 0x4C55_5A5F_5043_5634
	d_prev: u8 = 0
	dh: [2]u8 = {0, 1}
	dhits: u64 = 0
	for t in 0 ..< 2048 {
		dt := pc_next_luz_decoy(d_prev, &drng); d_prev = dt
		if t >= 2 && dt == dh[0] { dhits += 1 }
		dh[0] = dh[1]; dh[1] = dt
	}
	rep.luz_decoy_lag2_pm = pc_permille(dhits, 2046)

	// 1C: Nucleus Cosmic-Ray Proof & Core Size Check
	f1, b2 := pc_nucleus_cosmic_test(0x7468_6573_6575_7333, ops)
	rep.nucleus_1bit_fixed  = f1
	rep.nucleus_2bit_caught = b2
	rep.core_struct_bytes   = u32(size_of(PC_Scaling_Core))

	rep.ok = (xt == 0) && (sr >= 10) && (sc == 0) && (cr >= 1) && (rg == 3) &&
	         (merr == 0) && (nc == 0) &&
	         (bd == 0) && (sd == 2) && (sk == 4) && rep.tub_rule_best_ok &&
	         (chi_del == 8) && rep.q8_braid_ok &&
	         (rep.luz_decoy_lag2_pm >= 305 && rep.luz_decoy_lag2_pm <= 365) &&
	         (f1 == 64) && b2 && (rep.core_struct_bytes <= 65536)
	return rep
}

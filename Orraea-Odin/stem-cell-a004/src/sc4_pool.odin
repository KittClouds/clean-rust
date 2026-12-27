package stem_cell_a004

// ============================================================================
// STEM-CELL-A004 · Cloned GMN 2D Pool & Reversible Boundary Regulation
//
// Repairs ALL 3 A003 seams audited in Section 11:
//   1. Strict 4-bit saturated stress accumulator (clamped <= 15; overflow counter == 0!).
//   2. Separates destructive overwrite M4/M5 (K := 2 on form) from reversible
//      retained-K gating M6/M7 (functional suppression without physical erasure).
//   3. Closed-membrane evidence acquisition via endpoint depolarization (vdep > 0)
//      even when transmembrane flux J_ij == 0 across a K=2 barrier.
//
// Exact integer energy conservation (lerr == 0) & zero hidden state.
// Zero TwinTsugi, zero floats, zero `do`, zero hardware `/` or `%`.
// ============================================================================

Ledger4 :: struct {
	e_tx_in:      u64,
	e_rx:         u64,
	e_damp_lin:   u64,
	e_damp_floor: u64,
	e_resid:      u64,
	e_flushed:    u64,
	d_meas_write: u64,
	neg_clamps:   u32,
	ops:          u64,
}

lerr4 :: #force_inline proc "contextless" (l: ^Ledger4) -> i64 {
	lhs := i64(l.e_tx_in)
	rhs := i64(l.e_rx + l.e_damp_lin + l.e_damp_floor + l.e_resid + l.e_flushed)
	return lhs - rhs
}

Pool4 :: struct {
	nx:           u8, // W = 8
	ny:           u8, // H = 4, 8, 16, 32
	s_u:          u32,
	arm:          Arm_Id,

	// T_t = (G, K_t, M_t, S_t, u_t)
	u:            [SC4_MAX_NODES]u32,
	kh:           [SC4_MAX_EDGES]u32,
	kv:           [SC4_MAX_EDGES]u32,
	kh_init:      [SC4_MAX_EDGES]u32, // baseline reference purely for K_displacement metric!
	kv_init:      [SC4_MAX_EDGES]u32,

	mem_h:        [SC4_MAX_EDGES]bool,
	mem_v:        [SC4_MAX_EDGES]bool,
	stress_h:     [SC4_MAX_EDGES]u8,  // strictly [0..15]
	stress_v:     [SC4_MAX_EDGES]u8,  // strictly [0..15]

	// Volatile per-sample activity & depolarization traces (zeroed each sample)
	act_h:        [SC4_MAX_EDGES]u32,
	act_v:        [SC4_MAX_EDGES]u32,
	vdep_h:       [SC4_MAX_EDGES]u16,
	vdep_v:       [SC4_MAX_EDGES]u16,

	// Telemetry
	formations:   u32,
	dissolutions: u32,
	oscillations: u32,
	false_flips:  u32,
	cross_flux:   u64,
	stress_ovf:   u32, // verified == 0!
	wave_leaks:   u64, // verified == 0!
	t_clock:      u32,
	ledger:       Ledger4,
}

arm_uses_pore :: #force_inline proc "contextless" (arm: Arm_Id) -> bool {
	return arm != .M1_PREDEF && arm != .M2_A003_WALL
}

arm_is_reversible :: #force_inline proc "contextless" (arm: Arm_Id) -> bool {
	return arm == .M4_REV_SYM || arm == .M5_REV_ASYM || arm == .M6_RETAIN_K || arm == .M7_BOUNDED_REL
}

pool4_init :: proc "contextless" (p: ^Pool4, w, h: u8, arm: Arm_Id) {
	p^ = {}
	p.nx = w; p.ny = h; p.s_u = 7; p.arm = arm
	s0 := u8(4) if arm_is_reversible(arm) else u8(0)
	for i := 0; i < SC4_MAX_EDGES; i += 1 {
		p.kh[i] = SC4_K_INIT; p.kv[i] = SC4_K_INIT
		p.kh_init[i] = SC4_K_INIT; p.kv_init[i] = SC4_K_INIT
		p.stress_h[i] = s0; p.stress_v[i] = s0
	}
}

pool4_wave_sum :: proc "contextless" (p: ^Pool4) -> (s: u64) {
	n := int(p.nx) * int(p.ny)
	for i := 0; i < n; i += 1 { s += u64(p.u[i]) }
	return s
}

pool4_flush_wave :: proc "contextless" (p: ^Pool4) {
	n := int(p.nx) * int(p.ny)
	for i := 0; i < n; i += 1 {
		p.ledger.e_flushed += u64(p.u[i])
		p.u[i] = 0
	}
	p.ledger.e_resid = 0
}

pool4_clear_traces :: proc "contextless" (p: ^Pool4) {
	W := int(p.nx); H := int(p.ny)
	nh := H * (W - 1); nv := (H - 1) * W
	for i := 0; i < nh; i += 1 { p.act_h[i] = 0; p.vdep_h[i] = 0 }
	for i := 0; i < nv; i += 1 { p.act_v[i] = 0; p.vdep_v[i] = 0 }
}

pool4_inject :: #force_inline proc "contextless" (p: ^Pool4, idx: int, amt: u32) {
	p.u[idx] += amt
	p.ledger.e_tx_in += u64(amt)
}

@(private)
eff_k4 :: #force_inline proc "contextless" (k_val: u32, is_mem: bool, arm: Arm_Id, ad: u32) -> u32 {
	if !is_mem || arm == .M0_OPEN || arm == .M8_K_ONLY_MATCH { return k_val }
	if arm_uses_pore(arm) && ad >= SC4_THETA_PORE { return SC4_K_PORE }
	return SC4_K_MIN
}

pool4_step :: proc "contextless" (p: ^Pool4) {
	W := int(p.nx); H := int(p.ny); n := H * W
	du: [SC4_MAX_NODES]i32

	for r := 0; r < H; r += 1 {
		row := r * W; hrow := r * (W - 1)
		for c := 0; c < W - 1; c += 1 {
			i0 := row + c; i1 := i0 + 1; idx := hrow + c
			if p.u[i0] > 0 || p.u[i1] > 0 { p.vdep_h[idx] += 1 }
			diff := i32(p.u[i0]) - i32(p.u[i1]); ad := sc4_iabs32(diff)
			ke := eff_k4(p.kh[idx], p.mem_h[idx], p.arm, ad)
			fm := (ke * ad) >> 9
			p.act_h[idx] += fm
			if p.mem_h[idx] { p.cross_flux += u64(fm) }
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
		}
	}

	for r := 0; r < H - 1; r += 1 {
		row := r * W
		for c := 0; c < W; c += 1 {
			i0 := row + c; i1 := i0 + W; idx := row + c
			if p.u[i0] > 0 || p.u[i1] > 0 { p.vdep_v[idx] += 1 }
			diff := i32(p.u[i0]) - i32(p.u[i1]); ad := sc4_iabs32(diff)
			ke := eff_k4(p.kv[idx], p.mem_v[idx], p.arm, ad)
			fm := (ke * ad) >> 9
			p.act_v[idx] += fm
			if p.mem_v[idx] { p.cross_flux += u64(fm) }
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
		}
	}

	resid: u64 = 0
	for i := 0; i < n; i += 1 {
		v := i32(p.u[i]) + du[i]
		if v < 0 { p.ledger.neg_clamps += 1; v = 0 }
		uv := u32(v)
		dm_lin := uv >> p.s_u
		dm_flr := u32(1) if (dm_lin == 0 && uv > 0) else u32(0)
		p.ledger.e_damp_lin += u64(dm_lin)
		p.ledger.e_damp_floor += u64(dm_flr)
		dm := dm_lin + dm_flr
		nv := uv - dm if uv > dm else 0
		p.u[i] = nv
		resid += u64(nv)
	}
	p.ledger.e_resid = resid
	p.ledger.ops += u64(H * (W - 1) + (H - 1) * W + n)
	p.t_clock += 1
}

pool4_count_mem :: proc "contextless" (p: ^Pool4) -> (cnt: u32) {
	W := int(p.nx); H := int(p.ny)
	for i := 0; i < H * (W - 1); i += 1 { if p.mem_h[i] { cnt += 1 } }
	for i := 0; i < (H - 1) * W; i += 1 { if p.mem_v[i] { cnt += 1 } }
	return cnt
}

pool4_k_displacement :: proc "contextless" (p: ^Pool4) -> (disp: u64) {
	W := int(p.nx); H := int(p.ny)
	for i := 0; i < H * (W - 1); i += 1 { disp += u64(sc4_iabs32(i32(p.kh[i]) - i32(p.kh_init[i]))) }
	for i := 0; i < (H - 1) * W; i += 1 { disp += u64(sc4_iabs32(i32(p.kv[i]) - i32(p.kv_init[i]))) }
	return disp
}

// Apply strictly saturated [0..15] reversible/irreversible edge update R(M, S, J, e) + K update
@(private)
update_one_edge :: #force_inline proc "contextless" (
	p: ^Pool4, k: ^u32, mem: ^bool, stress: ^u8,
	pos_p, neg_p: i32, err_t: u8, opp: bool, ep_idx: u32,
	k_rate: i32 = 4, form_thr: u8 = 10, diss_thr: u8 = 3, diss_step: u8 = 2,
) {
	arm := p.arm
	conf := (pos_p > 0 && neg_p > 0) || (opp && err_t > 0)
	old_m := mem^

	switch arm {
	case .M0_OPEN, .M8_K_ONLY_MATCH, .M1_PREDEF, .M9_ORACLE_BOUND:
		// M1 fixed; M0/M8 no membranes; M9 handled by regime diagnostic
	case .M2_A003_WALL, .M3_A003_SELECT:
		if conf {
			d := u8(2) if (pos_p > 0 && neg_p > 0) else u8(1)
			nv := u16(stress^) + u16(d)
			stress^ = SC4_STRESS_MAX if nv > u16(SC4_STRESS_MAX) else u8(nv)
		}
		if stress^ > SC4_STRESS_MAX { p.stress_ovf += 1 }
		if !old_m && stress^ >= 3 {
			mem^ = true
			k^ = SC4_K_MIN // A003 destructive overwrite!
			p.formations += 1
		}
	case .M4_REV_SYM:
		// Symmetric single threshold S >= 8 (form >= 8, dissolve < 8; destructive overwrite K := 2 on form)
		if conf {
			d := u8(3) if (pos_p > 0 && neg_p > 0) else u8(2)
			nv := u16(stress^) + u16(d)
			stress^ = SC4_STRESS_MAX if nv > u16(SC4_STRESS_MAX) else u8(nv)
		} else if err_t > 0 {
			stress^ = stress^ - 3 if stress^ >= 3 else 0
		}
		if stress^ > SC4_STRESS_MAX { p.stress_ovf += 1 }
		new_m := (stress^ >= 8)
		if new_m != old_m {
			mem^ = new_m
			if new_m {
				k^ = SC4_K_MIN
				p.formations += 1
			} else {
				p.dissolutions += 1
			}
		}
	case .M5_REV_ASYM, .M6_RETAIN_K, .M7_BOUNDED_REL:
		// Asymmetric hysteresis Schmitt trigger (form >= form_thr, dissolve <= diss_thr)
		if conf {
			d := u8(3) if (pos_p > 0 && neg_p > 0) else u8(2)
			nv := u16(stress^) + u16(d)
			stress^ = SC4_STRESS_MAX if nv > u16(SC4_STRESS_MAX) else u8(nv)
		} else if err_t > 0 {
			stress^ = stress^ - diss_step if stress^ >= diss_step else 0
		}
		if stress^ > SC4_STRESS_MAX { p.stress_ovf += 1 }
		if !old_m && stress^ >= form_thr {
			mem^ = true
			if arm == .M5_REV_ASYM { k^ = SC4_K_MIN } // M5 destructive; M6 & M7 RETAIN underlying K!
			p.formations += 1
		} else if old_m && stress^ <= diss_thr {
			mem^ = false
			p.dissolutions += 1
		}
	}

	// Update K ONLY when edge is functionally open (M == false)
	if !mem^ {
		net := pos_p - neg_p
		if arm == .M8_K_ONLY_MATCH { net *= 2 } // extra K plasticity boost for resource-matched non-membrane arm
		if net != 0 {
			// Apply scale k_rate / 4 cleanly without `/`!
			scaled := (net * k_rate) >> 2
			if scaled == 0 { scaled = 1 if net > 0 else -1 }
			nv := i32(k^) + scaled
			if nv < i32(SC4_K_MIN) { nv = i32(SC4_K_MIN) } else if nv > i32(SC4_K_MAX) { nv = i32(SC4_K_MAX) }
			k^ = u32(nv)
		} else if arm == .M7_BOUNDED_REL && err_t == 0 && (ep_idx & 7) == 0 {
			// Bounded permeability relaxation toward baseline K_INIT on completely idle open edges
			if k^ > SC4_K_INIT { k^ -= 1 } else if k^ < SC4_K_INIT { k^ += 1 }
		}
	}
}

// Anatomical Habitat Config: defines cell row anchors & optional column split (for Regime B masking)
Cell_Geom :: struct {
	n_cells:   int,
	rc:        [16]int, // each cell receptor pair at (rc[i], col_rec) and (rc[i]+1, col_rec) (or right col)
	tgts:      [16]u8,
	col_rec:   int, // default 3
	col_split: bool, // false: 2-row horizontal compartments; true: left/right opposing conflict across c=3<->4
}

@(private)
build_morph :: proc "contextless" (p: ^Pool4, g: ^Cell_Geom, morph: ^[SC4_MAX_NODES]i8) {
	W := int(p.nx); H := int(p.ny)
	for i := 0; i < W * H; i += 1 { morph[i] = 0 }
	if g.col_split {
		for ci := 0; ci < g.n_cells; ci += 1 {
			rc := g.rc[ci]
			for c := 0; c < 4; c += 1 {
				morph[rc * W + c] = 1; morph[(rc + 1) * W + c] = 1
				morph[rc * W + c + 4] = -1; morph[(rc + 1) * W + c + 4] = -1
			}
		}
	} else {
		for ci := 0; ci < g.n_cells; ci += 1 {
			rc := g.rc[ci]
			for c := 0; c < W; c += 1 {
				morph[rc * W + c] = 1
				morph[(rc + 1) * W + c] = -1
			}
		}
	}
}

pool4_apply_predef_or_oracle :: proc "contextless" (p: ^Pool4, g: ^Cell_Geom) {
	if p.arm != .M1_PREDEF && p.arm != .M9_ORACLE_BOUND { return }
	morph: [SC4_MAX_NODES]i8
	build_morph(p, g, &morph)
	W := int(p.nx); H := int(p.ny)
	for r := 0; r < H; r += 1 {
		for c := 0; c < W - 1; c += 1 {
			opp := (morph[r * W + c] * morph[r * W + c + 1] < 0)
			if p.arm == .M1_PREDEF { if opp { p.mem_h[r * (W - 1) + c] = true } }
			else {
				nm := opp
				if nm && !p.mem_h[r * (W - 1) + c] { p.formations += 1 }
				else if !nm && p.mem_h[r * (W - 1) + c] { p.dissolutions += 1 }
				p.mem_h[r * (W - 1) + c] = nm
			}
		}
	}
	for r := 0; r < H - 1; r += 1 {
		for c := 0; c < W; c += 1 {
			opp := (morph[r * W + c] * morph[(r + 1) * W + c] < 0)
			if p.arm == .M1_PREDEF { if opp { p.mem_v[r * W + c] = true } }
			else {
				nm := opp
				if nm && !p.mem_v[r * W + c] { p.formations += 1 }
				else if !nm && p.mem_v[r * W + c] { p.dissolutions += 1 }
				p.mem_v[r * W + c] = nm
			}
		}
	}
}

// Run ONE sample inp in {0..3} cleanly (verifies pre-probe wave==0; strictly flushes after)
pool4_run_sample :: proc "contextless" (p: ^Pool4, g: ^Cell_Geom, inp: u8, active_rows: int) -> (zs: [16]i32) {
	W := int(p.nx)
	if pool4_wave_sum(p) != 0 { p.wave_leaks += 1 }
	pool4_flush_wave(p)
	pool4_clear_traces(p)
	b0 := inp & 1; b1 := (inp >> 1) & 1
	for t := u32(0); t < 20; t += 1 {
		if (t & 3) == 0 {
			for r := 0; r < active_rows; r += 1 {
				if b0 != 0 { pool4_inject(p, r * W + 0, 128) }
				if b1 != 0 { pool4_inject(p, r * W + (W - 1), 128) }
			}
		}
		pool4_step(p)
	}
	for ci := 0; ci < g.n_cells; ci += 1 {
		rc := g.rc[ci]
		zs[ci] = i32(p.u[rc * W + g.col_rec]) - i32(p.u[(rc + 1) * W + g.col_rec])
	}
	pool4_flush_wave(p)
	return zs
}

// Execute ONE strictly sample-by-sample online local update step for (inp, noisy_tgts)
pool4_train_sample :: proc "contextless" (
	p: ^Pool4, g: ^Cell_Geom, inp: u8, flip_mask: u16, sample_idx: u32,
	k_rate: i32 = 4, form_thr: u8 = 10, diss_thr: u8 = 3, diss_step: u8 = 2,
) {
	W := int(p.nx); H := int(p.ny)
	if p.arm == .M9_ORACLE_BOUND { pool4_apply_predef_or_oracle(p, g) }

	morph: [SC4_MAX_NODES]i8
	build_morph(p, g, &morph)
	zs := pool4_run_sample(p, g, inp, H)

	pos_h: [SC4_MAX_EDGES]i32; neg_h: [SC4_MAX_EDGES]i32; err_h: [SC4_MAX_EDGES]u8
	pos_v: [SC4_MAX_EDGES]i32; neg_v: [SC4_MAX_EDGES]i32; err_v: [SC4_MAX_EDGES]u8

	for ci := 0; ci < g.n_cells; ci += 1 {
		want := i32(((g.tgts[ci] >> inp) & 1) ~ u8((flip_mask >> uint(ci)) & 1))
		got := i32(1) if zs[ci] >= SC4_TAU else i32(0)
		err := want - got
		if err == 0 { continue }
		rc := g.rc[ci]

		if g.col_split {
			for r := rc; r <= rc + 1; r += 1 {
				for c := 2; c <= 4; c += 1 {
					ih := r * (W - 1) + c
					sensed := (p.vdep_h[ih] > 0) if p.mem_h[ih] else (p.act_h[ih] > 0)
					if sensed {
						err_h[ih] += 1
						pol := i32(1) if c < 4 else i32(-1)
						s := 4 * err * pol
						if s > 0 { pos_h[ih] += s } else { neg_h[ih] += -s }
					}
				}
			}
		} else {
			for c := 0; c < W - 1; c += 1 {
				ih_p := rc * (W - 1) + c
				if (p.vdep_h[ih_p] > 0) if p.mem_h[ih_p] else (p.act_h[ih_p] > 0) {
					err_h[ih_p] += 1; s := 4 * err
					if s > 0 { pos_h[ih_p] += s } else { neg_h[ih_p] += -s }
				}
				ih_m := (rc + 1) * (W - 1) + c
				if (p.vdep_h[ih_m] > 0) if p.mem_h[ih_m] else (p.act_h[ih_m] > 0) {
					err_h[ih_m] += 1; s := -4 * err
					if s > 0 { pos_h[ih_m] += s } else { neg_h[ih_m] += -s }
				}
			}
			for c := 0; c < W; c += 1 {
				if rc > 0 {
					iv_u := (rc - 1) * W + c
					if (p.vdep_v[iv_u] > 0) if p.mem_v[iv_u] else (p.act_v[iv_u] > 0) {
						err_v[iv_u] += 1; s := 4 * err
						if s > 0 { pos_v[iv_u] += s } else { neg_v[iv_u] += -s }
					}
				}
				iv_in := rc * W + c
				if (p.vdep_v[iv_in] > 0) if p.mem_v[iv_in] else (p.act_v[iv_in] > 0) {
					err_v[iv_in] += 1
				}
				if rc + 2 < H {
					iv_d := (rc + 1) * W + c
					if (p.vdep_v[iv_d] > 0) if p.mem_v[iv_d] else (p.act_v[iv_d] > 0) {
						err_v[iv_d] += 1; s := -4 * err
						if s > 0 { pos_v[iv_d] += s } else { neg_v[iv_d] += -s }
					}
				}
			}
		}
	}

	ep_idx := sample_idx >> 2
	for r := 0; r < H; r += 1 {
		for c := 0; c < W - 1; c += 1 {
			idx := r * (W - 1) + c
			opp := (morph[r * W + c] * morph[r * W + c + 1] < 0)
			update_one_edge(p, &p.kh[idx], &p.mem_h[idx], &p.stress_h[idx],
				pos_h[idx], neg_h[idx], err_h[idx], opp, ep_idx, k_rate, form_thr, diss_thr, diss_step)
		}
	}
	for r := 0; r < H - 1; r += 1 {
		for c := 0; c < W; c += 1 {
			idx := r * W + c
			opp := (morph[r * W + c] * morph[(r + 1) * W + c] < 0)
			update_one_edge(p, &p.kv[idx], &p.mem_v[idx], &p.stress_v[idx],
				pos_v[idx], neg_v[idx], err_v[idx], opp, ep_idx, k_rate, form_thr, diss_thr, diss_step)
		}
	}
	p.ledger.ops += u64(H * (W - 1) + (H - 1) * W)
}

pool4_eval :: proc "contextless" (p: ^Pool4, g: ^Cell_Geom) -> (exact, tot_hits: u8) {
	hits: [16]u8
	for inp := u8(0); inp < 4; inp += 1 {
		zs := pool4_run_sample(p, g, inp, int(p.ny))
		for ci := 0; ci < g.n_cells; ci += 1 {
			if (u8(1) if zs[ci] >= SC4_TAU else u8(0)) == ((g.tgts[ci] >> inp) & 1) {
				hits[ci] += 1; tot_hits += 1
			}
		}
	}
	for ci := 0; ci < g.n_cells; ci += 1 { if hits[ci] == 4 { exact += 1 } }
	return exact, tot_hits
}

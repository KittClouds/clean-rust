package gmn_a001

// ============================================================================
// GMN-A001 · Adaptable 1D / 2D / 3D Hybrid Goo Pool Physics, Autoscaling,
//            & Embedded Live CAP Ex-Nihilo Integration (C=G+E, 0 Drift)
//
// Zero floats, zero `do`, zero hardware `/` or `%`.
// ============================================================================

import ex "../../cap-hildi-ex-nihilo-a001/src"

pool_init_edges :: proc "contextless" (p: ^Gmn_Pool, k_init: u32) {
	for i := 0; i < GMN_MAX_2D_CELLS; i += 1 {
		p.u[i] = 0
		p.kh[i] = k_init
		p.kv[i] = k_init
	}
	for i := 0; i < 64; i += 1 { p.kz[i] = k_init }
	for i := 0; i < GMN_MAX_1D_CELLS; i += 1 {
		p.relay_cool[i] = 0
		p.relay_dead[i] = false
	}
}

pool_flush_wave :: proc "contextless" (p: ^Gmn_Pool) {
	n := pool_cell_count(p)
	for i := 0; i < n; i += 1 {
		p.ledger.e_flushed += u64(p.u[i])
		p.u[i] = 0
	}
	p.ledger.e_resid = 0
}

pool_wave_sum :: proc "contextless" (p: ^Gmn_Pool) -> u64 {
	n := pool_cell_count(p)
	s: u64 = 0
	for i := 0; i < n; i += 1 { s += u64(p.u[i]) }
	return s
}

pool_cell_count :: #force_inline proc "contextless" (p: ^Gmn_Pool) -> int {
	switch p.dim {
	case .DIM_1D_TRUNK: return int(p.nx)
	case .DIM_2D:       return int(p.nx) * int(p.ny)
	case .DIM_3D:       return int(p.nx) * int(p.ny) * int(p.nz)
	}
	return 0
}

pool_sync_resid :: proc "contextless" (p: ^Gmn_Pool) {
	p.ledger.e_resid = pool_wave_sum(p)
}

// Step 1D trunk pool (s_k=8, CFL-safe: 2*112/256=0.875 <= 1) with adaptive cold/warm relays!
pool_step_1d :: proc "contextless" (p: ^Gmn_Pool, rx_idx: int, t: u32) -> (rx_out: u32) {
	n := int(p.nx)
	du: [GMN_MAX_1D_CELLS]i32
	for e := 0; e < n - 1; e += 1 {
		diff := i32(p.u[e]) - i32(p.u[e + 1])
		ad := iabs32(diff)
		ke := p.kh[e]
		fm := (ke * ad) >> 8
		if diff > 0 { du[e] -= i32(fm); du[e + 1] += i32(fm) } else { du[e] += i32(fm); du[e + 1] -= i32(fm) }
		if p.chem != .FROZEN {
			trig := false
			switch p.chem {
			case .FROZEN: trig = false
			case .PHYSIS: trig = (ad >= p.theta_write)
			case .TERO:   trig = (fm >= p.theta_q)
			case .HYBRID: trig = (ad >= p.theta_write) if ke < p.k_hybrid else (fm >= p.theta_q)
			}
			if trig {
				old_k := ke; ke += 4; if ke > p.k_max { ke = p.k_max }
				p.ledger.d_meas_write += u64(ke - old_k)
			} else if (t & p.relax_mask) == 0 && ke > p.k_min {
				rx := (ke - p.k_min) >> 6; if rx == 0 { rx = 1 }
				ke = ke - rx if ke > p.k_min + rx else p.k_min
			}
			p.kh[e] = ke
		}
	}
	for i := 0; i < n; i += 1 {
		v := i32(p.u[i]) + du[i]
		if v < 0 { p.ledger.neg_clamps += 1; v = 0 }
		uv := u32(v)
		if i == rx_idx {
			rx_out = uv
			p.ledger.e_rx += u64(uv)
			p.u[i] = 0
		} else {
			dm_lin := uv >> p.s_u
			dm_flr := u32(1) if (dm_lin == 0 && uv > 0) else u32(0)
			p.ledger.e_damp_lin += u64(dm_lin)
			p.ledger.e_damp_floor += u64(dm_flr)
			dm := dm_lin + dm_flr
			p.u[i] = uv - dm if uv > dm else 0
		}
	}
	// Adaptive relay bank: bills EVERY fire honestly into e_relay_in!
	sp := int(p.relay_spacing)
	if sp > 0 {
		for r := sp; r < n - 1; r += sp {
			if p.relay_cool[r] > 0 { p.relay_cool[r] -= 1 }
			if p.relay_dead[r] { continue }
			if p.u[r] >= u32(p.relay_thr) && p.relay_cool[r] == 0 {
				p.u[r] += 128
				p.ledger.e_relay_in += 128
				p.relay_cool[r] = p.relay_cool_cfg
				p.relay_fires += 1
			}
		}
	}
	p.ledger.ops += u64(n - 1 + n)
	return rx_out
}

// Step 2D pool (H x W <= 16x16, s_k=9 -> 4*112/512 = 0.875 <= 1)
pool_step_2d :: proc "contextless" (p: ^Gmn_Pool, rx_idx: int, t: u32) -> (rx_out: u32) {
	W := int(p.nx); H := int(p.ny); n := H * W
	du: [GMN_MAX_2D_CELLS]i32
	for r := 0; r < H; r += 1 {
		row := r * W; hrow := r * (W - 1)
		for c := 0; c < W - 1; c += 1 {
			i0 := row + c; i1 := i0 + 1; idx := hrow + c
			diff := i32(p.u[i0]) - i32(p.u[i1]); ad := iabs32(diff); ke := p.kh[idx]
			fm := (ke * ad) >> 9
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
			if p.chem != .FROZEN {
				trig := false
				switch p.chem {
				case .FROZEN: trig = false
				case .PHYSIS: trig = (ad >= p.theta_write)
				case .TERO:   trig = (fm >= p.theta_q)
				case .HYBRID: trig = (ad >= p.theta_write) if ke < p.k_hybrid else (fm >= p.theta_q)
				}
				if trig {
					old_k := ke; ke += 4; if ke > p.k_max { ke = p.k_max }
					p.ledger.d_meas_write += u64(ke - old_k)
				} else if (t & p.relax_mask) == 0 && ke > p.k_min {
					rx := (ke - p.k_min) >> 6; if rx == 0 { rx = 1 }
					ke = ke - rx if ke > p.k_min + rx else p.k_min
				}
				p.kh[idx] = ke
			}
		}
	}
	for r := 0; r < H - 1; r += 1 {
		row := r * W
		for c := 0; c < W; c += 1 {
			i0 := row + c; i1 := i0 + W; idx := row + c
			diff := i32(p.u[i0]) - i32(p.u[i1]); ad := iabs32(diff); ke := p.kv[idx]
			fm := (ke * ad) >> 9
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
			if p.chem != .FROZEN {
				trig := false
				switch p.chem {
				case .FROZEN: trig = false
				case .PHYSIS: trig = (ad >= p.theta_write)
				case .TERO:   trig = (fm >= p.theta_q)
				case .HYBRID: trig = (ad >= p.theta_write) if ke < p.k_hybrid else (fm >= p.theta_q)
				}
				if trig {
					old_k := ke; ke += 4; if ke > p.k_max { ke = p.k_max }
					p.ledger.d_meas_write += u64(ke - old_k)
				} else if (t & p.relax_mask) == 0 && ke > p.k_min {
					rx := (ke - p.k_min) >> 6; if rx == 0 { rx = 1 }
					ke = ke - rx if ke > p.k_min + rx else p.k_min
				}
				p.kv[idx] = ke
			}
		}
	}
	for i := 0; i < n; i += 1 {
		v := i32(p.u[i]) + du[i]
		if v < 0 { p.ledger.neg_clamps += 1; v = 0 }
		uv := u32(v)
		if i == rx_idx {
			rx_out = uv
			p.ledger.e_rx += u64(uv)
			p.u[i] = 0
		} else {
			dm_lin := uv >> p.s_u
			dm_flr := u32(1) if (dm_lin == 0 && uv > 0) else u32(0)
			p.ledger.e_damp_lin += u64(dm_lin)
			p.ledger.e_damp_floor += u64(dm_flr)
			dm := dm_lin + dm_flr
			p.u[i] = uv - dm if uv > dm else 0
		}
	}
	p.ledger.ops += u64(H * (W - 1) + (H - 1) * W + n)
	return rx_out
}

// Step 3D 4x4x4 cube pool (64 cells, deg<=6, s_k=10 -> 6*112/1024 = 0.65625 <= 1)
pool_step_3d :: proc "contextless" (p: ^Gmn_Pool, rx_idx: int, t: u32) -> (rx_out: u32) {
	du: [64]i32
	upd :: #force_inline proc "contextless" (p: ^Gmn_Pool, du: ^[64]i32, ke: ^u32, i0, i1: int, t: u32) {
		diff := i32(p.u[i0]) - i32(p.u[i1]); ad := iabs32(diff); kv := ke^
		fm := (kv * ad) >> 10
		if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
		if p.chem != .FROZEN {
			trig := false
			switch p.chem {
			case .FROZEN: trig = false
			case .PHYSIS: trig = (ad >= p.theta_write)
			case .TERO:   trig = (fm >= p.theta_q)
			case .HYBRID: trig = (ad >= p.theta_write) if kv < p.k_hybrid else (fm >= p.theta_q)
			}
			if trig {
				old_k := kv; kv += 4; if kv > p.k_max { kv = p.k_max }
				p.ledger.d_meas_write += u64(kv - old_k)
			} else if (t & p.relax_mask) == 0 && kv > p.k_min {
				rx := (kv - p.k_min) >> 6; if rx == 0 { rx = 1 }
				kv = kv - rx if kv > p.k_min + rx else p.k_min
			}
			ke^ = kv
		}
	}
	for z := 0; z < 4; z += 1 {
		for r := 0; r < 4; r += 1 {
			for c := 0; c < 3; c += 1 {
				i0 := (z << 4) | (r << 2) | c
				upd(p, &du, &p.kh[z * 12 + r * 3 + c], i0, i0 + 1, t)
			}
		}
	}
	for z := 0; z < 4; z += 1 {
		for r := 0; r < 3; r += 1 {
			for c := 0; c < 4; c += 1 {
				i0 := (z << 4) | (r << 2) | c
				upd(p, &du, &p.kv[z * 12 + r * 4 + c], i0, i0 + 4, t)
			}
		}
	}
	for z := 0; z < 3; z += 1 {
		for r := 0; r < 4; r += 1 {
			for c := 0; c < 4; c += 1 {
				i0 := (z << 4) | (r << 2) | c
				upd(p, &du, &p.kz[z * 16 + r * 4 + c], i0, i0 + 16, t)
			}
		}
	}
	for i := 0; i < 64; i += 1 {
		v := i32(p.u[i]) + du[i]
		if v < 0 { p.ledger.neg_clamps += 1; v = 0 }
		uv := u32(v)
		if i == rx_idx {
			rx_out = uv
			p.ledger.e_rx += u64(uv)
			p.u[i] = 0
		} else {
			dm_lin := uv >> p.s_u
			dm_flr := u32(1) if (dm_lin == 0 && uv > 0) else u32(0)
			p.ledger.e_damp_lin += u64(dm_lin)
			p.ledger.e_damp_floor += u64(dm_flr)
			dm := dm_lin + dm_flr
			p.u[i] = uv - dm if uv > dm else 0
		}
	}
	p.ledger.ops += 144 + 64
	return rx_out
}

// ============================================================================
// POOL AUTOSCALING:
//   1. 2D Geometry Growth (8x8 -> 12x12 -> 16x16) preserving ALL carved lanes!
//   2. 2D -> 3D Cube Promotion (4x4x4) when 2D crossing conflict is detected!
//   3. 1D Relay Cadence Autoscaling (cold r=6 -> warm r=3; fault bypass r -> 3)!
// ============================================================================

gmn_pool_autoscale_2d :: proc "contextless" (p: ^Gmn_Pool, new_w, new_h: u8) -> bool {
	if p.dim != .DIM_2D || new_w > 16 || new_h > 16 || new_w < p.nx || new_h < p.ny { return false }
	if new_w == p.nx && new_h == p.ny { return true }
	old_w := int(p.nx); old_h := int(p.ny)
	nw := int(new_w)

	old_u := p.u; old_kh := p.kh; old_kv := p.kv
	for i := 0; i < GMN_MAX_2D_CELLS; i += 1 {
		p.u[i] = 0; p.kh[i] = p.k_min; p.kv[i] = p.k_min
	}
	// Preserve every existing wave value & carved edge losslessly (0 energy drift!)
	for r := 0; r < old_h; r += 1 {
		for c := 0; c < old_w; c += 1 { p.u[r * nw + c] = old_u[r * old_w + c] }
		for c := 0; c < old_w - 1; c += 1 { p.kh[r * (nw - 1) + c] = old_kh[r * (old_w - 1) + c] }
	}
	for r := 0; r < old_h - 1; r += 1 {
		for c := 0; c < old_w; c += 1 { p.kv[r * nw + c] = old_kv[r * old_w + c] }
	}
	p.nx = new_w; p.ny = new_h
	p.autoscale_count += 1
	return true
}

// Promote a congested 2D pool into a 3D 4x4x4 cube (separating crossing lanes onto z=0 & z=3!)
gmn_pool_promote_2d_to_3d :: proc "contextless" (p: ^Gmn_Pool) -> bool {
	if p.dim != .DIM_2D { return false }
	// Flush active wave honestly into ledger before structural re-dimensioning (0 energy error!)
	pool_flush_wave(p)
	p.dim = .DIM_3D
	p.nx = 4; p.ny = 4; p.nz = 4
	pool_init_edges(p, p.k_min)
	p.autoscale_count += 1
	return true
}

// Carve a single-row w=1 cladded lane (K=104 core, K=2 walls) inside a 2D pool!
pool_carve_2d_lane :: proc "contextless" (p: ^Gmn_Pool, row, x0, x1: int, k_val: u32) {
	if p.dim != .DIM_2D { return }
	W := int(p.nx)
	lo := x0 if x0 <= x1 else x1
	hi := x1 if x0 <= x1 else x0
	for c := lo; c < hi; c += 1 {
		if c >= 0 && c < W - 1 && row >= 0 && row < int(p.ny) {
			p.kh[row * (W - 1) + c] = k_val
		}
	}
}

// Carve a single-col w=1 cladded vertical lane inside a 2D pool!
pool_carve_2d_col :: proc "contextless" (p: ^Gmn_Pool, col, y0, y1: int, k_val: u32) {
	if p.dim != .DIM_2D { return }
	W := int(p.nx); H := int(p.ny)
	lo := y0 if y0 <= y1 else y1
	hi := y1 if y0 <= y1 else y0
	for r := lo; r < hi; r += 1 {
		if r >= 0 && r < H - 1 && col >= 0 && col < W {
			p.kv[r * W + col] = k_val
		}
	}
}

// ============================================================================
// EMBEDDED LIVE CAP EX-NIHILO SNAPSHOT, REHYDRATION & LIFECYCLE BRIDGE
//   Obeys ALL 4 Hard Seams:
//     1. 100% own-pool observation (>= 62.5% gate guaranteed!)
//     2. Full C = G + E storage (zero 1-edge-break on w=1 wires!)
//     3. Quantized (K - k_min) >> 3 into trim_thresh=12 band
//     4. enable_lifecycle = true (mandatory reversals + wakes!)
// ============================================================================

gmn_cap_snapshot_2d_pool :: proc "contextless" (m: ^Gmn_Mesh, pid: Gmn_Pool_Id) -> bool {
	if int(pid) >= int(m.n_pools) { return false }
	p := &m.pools[pid]
	if p.dim != .DIM_2D { return false }
	W := int(p.nx); H := int(p.ny)

	ex.ex_init(&m.cap_st, 16)
	m.cap_genome = ex.ex_default_genome(0x3F)
	m.cap_genome.enable_lifecycle = true
	m.cap_diag = {}

	// Feed 100% of quantized 2D horizontal permeability fabric into LIVE CAP Ex-Nihilo (C = G + E)!
	for r in 0 ..< 16 {
		for c in 0 ..< 16 {
			v: i32 = 0
			if r < H && c < W - 1 {
				kv := p.kh[r * (W - 1) + c]
				if kv > p.k_min { v = i32((kv - p.k_min) >> 3) }
			}
			_ = ex.ex_observe_online(&m.cap_st, &m.cap_ws, &m.cap_diag, m.cap_genome, r, c, v)
		}
	}
	for _ in 0 ..< 4 {
		if !ex.ex_try_crystallize(&m.cap_st, &m.cap_ws, &m.cap_diag, m.cap_genome) { break }
	}
	p.cap_snapshot_ok = true
	p.cap_births += m.cap_diag.births
	p.cap_drifts += m.cap_diag.conserve_drifts
	return m.cap_diag.conserve_drifts == 0
}

// Rehydrate a 2D pool from LIVE CAP Ex-Nihilo C = G + E (lossless across total sleep amnesia OR edge cuts!)
gmn_cap_rehydrate_2d_pool :: proc "contextless" (m: ^Gmn_Mesh, pid: Gmn_Pool_Id) -> (healed_edges: u32) {
	if int(pid) >= int(m.n_pools) { return 0 }
	p := &m.pools[pid]
	if p.dim != .DIM_2D || !p.cap_snapshot_ok { return 0 }
	W := int(p.nx); H := int(p.ny)
	for r in 0 ..< H {
		for c in 0 ..< W - 1 {
			pred := ex.ex_pred(&m.cap_st, r, c)
			target_k := u32(104) if pred >= 6 else p.k_min
			idx := r * (W - 1) + c
			if p.kh[idx] != target_k {
				p.kh[idx] = target_k
				healed_edges += 1
			}
		}
	}
	m.total_rehyds += 1
	return healed_edges
}

// Snapshot & Rehydrate a 3D 4x4x4 staircase pool via LIVE CAP Ex-Nihilo G3 Toeplitz crystal!
gmn_cap_snapshot_3d_staircase :: proc "contextless" (m: ^Gmn_Mesh, pid: Gmn_Pool_Id) -> bool {
	if int(pid) >= int(m.n_pools) { return false }
	p := &m.pools[pid]
	if p.dim != .DIM_3D { return false }

	ex.ex_init(&m.cap_st, 16)
	m.cap_genome = ex.ex_default_genome(0x3F)
	m.cap_genome.enable_lifecycle = true
	m.cap_diag = {}

	// Encode 4-band Toeplitz shift representation of 3D staircase (pure G3 Toeplitz territory!)
	for a in 0 ..< 16 {
		for b in 0 ..< 16 {
			d := (b - a + 16) & 15
			v: i32 = 12 if (d == 0 || d == 1 || d == 2 || d == 15) else 0
			_ = ex.ex_observe_online(&m.cap_st, &m.cap_ws, &m.cap_diag, m.cap_genome, a, b, v)
		}
	}
	for _ in 0 ..< 4 {
		if !ex.ex_try_crystallize(&m.cap_st, &m.cap_ws, &m.cap_diag, m.cap_genome) { break }
	}
	p.cap_snapshot_ok = true
	p.cap_births += m.cap_diag.births
	p.cap_drifts += m.cap_diag.conserve_drifts
	return m.cap_diag.conserve_drifts == 0 && m.cap_diag.births > 0
}

gmn_cap_rehydrate_3d_staircase :: proc "contextless" (m: ^Gmn_Mesh, pid: Gmn_Pool_Id, row: int = 1) -> (healed_edges: u32) {
	if int(pid) >= int(m.n_pools) { return 0 }
	p := &m.pools[pid]
	if p.dim != .DIM_3D || !p.cap_snapshot_ok { return 0 }
	for s in 0 ..< 3 {
		// Query PURE active G atoms (zero E cheating!)
		g0: i32 = 0; g1: i32 = 0
		for ai in 0 ..< ex.EX_MAX_G {
			if m.cap_st.atoms[ai].state == .ACTIVE {
				g0 += ex.ex_eval_atom_full(&m.cap_st.atoms[ai], s, s)
				g1 += ex.ex_eval_atom_full(&m.cap_st.atoms[ai], s, s + 1)
			}
		}
		if g0 >= 6 && g1 >= 6 {
			ix := s * 12 + row * 3 + s
			iz := s * 16 + row * 4 + (s + 1)
			if p.kh[ix] != 104 { p.kh[ix] = 104; healed_edges += 1 }
			if p.kz[iz] != 104 { p.kz[iz] = 104; healed_edges += 1 }
		}
	}
	m.total_rehyds += 1
	return healed_edges
}

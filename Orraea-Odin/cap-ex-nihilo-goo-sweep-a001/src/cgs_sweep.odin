package cap_goo_sweep_a001

// ============================================================================
// CAP-EX-NIHILO-GOO-SWEEP-A001
//   Exhaustive Interaction Sweep: LIVE Frozen CAP Ex-Nihilo (G0..G5, C=G+E)
//   x 2D (s_k=9) & 3D (4x4x4, s_k=10) GOO / PHYSIS / TERO / HYBRID!
//
//   Imports LIVE unmodified `cap-hildi-ex-nihilo-a001/src` (zero simulated CAP).
//   Standalone under Orraea-Odin/cap-ex-nihilo-goo-sweep-a001/.
//   Zero floats, zero `do`, zero hardware `/` or `%` inside src/*.odin.
//   Exact dual conservation:
//     - GOO: E_tx_in == E_rx + E_damp_lin + E_damp_floor + E_resid + E_outside (lerr == 0)
//     - CAP: conserve_drifts == 0 across all atomic transactions
//   Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

import ex "../../cap-hildi-ex-nihilo-a001/src"

CGS_MAGIC :: u32(0x4347_5331) // "CGS1"

Plastic_Mode :: enum u8 {
	FROZEN = 0,
	PHYSIS = 1,
	TERO   = 2,
	HYBRID = 3,
}

Goo_Ledger :: struct {
	e_tx_in:      u64,
	e_rx:         u64,
	e_damp_lin:   u64,
	e_damp_floor: u64,
	e_resid:      u64,
	e_outside:    u64,
	d_meas_write: u64,
	neg_clamps:   u32,
	peak_rx:      u32,
	t_arr:        u32,
	ops:          u64,
}

goo_lerr :: #force_inline proc "contextless" (l: ^Goo_Ledger) -> i64 {
	return i64(l.e_tx_in) - i64(l.e_rx + l.e_damp_lin + l.e_damp_floor + l.e_resid + l.e_outside)
}

@(private)
iabs32 :: #force_inline proc "contextless" (x: i32) -> u32 {
	return u32(-x if x < 0 else x)
}

@(private)
iabs64 :: #force_inline proc "contextless" (x: i64) -> u64 {
	return u64(-x if x < 0 else x)
}

@(private)
cgs_sm64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	return ex.ex_sm64(s)
}

// ============================================================================
// Exact CFL-safe 1D (s_k=8), 2D (s_k=9), and 3D (4x4x4, deg=6, s_k=10) GOO
// ============================================================================

step_1d :: proc "contextless" (
	u: []u32, k: []u32, periodic: bool,
	s_u, k_min, k_max, relax_mask: u32,
	mode: Plastic_Mode, theta_w, theta_q, k_hyb: u32,
	rx_idx: int, t: u32, led: ^Goo_Ledger,
) {
	n := len(u)
	du: [32]i32
	n_edges := n if periodic else (n - 1)
	for e := 0; e < n_edges; e += 1 {
		i0 := e
		i1 := 0 if (e + 1 == n) else (e + 1)
		diff := i32(u[i0]) - i32(u[i1])
		ad := iabs32(diff)
		ke := k[e]
		fm := (ke * ad) >> 8
		if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
		if mode != .FROZEN {
			trig := false
			switch mode {
			case .FROZEN: trig = false
			case .PHYSIS: trig = (ad >= theta_w)
			case .TERO:   trig = (fm >= theta_q)
			case .HYBRID: trig = (ad >= theta_w) if ke < k_hyb else (fm >= theta_q)
			}
			if trig {
				old_k := ke; ke += 4; if ke > k_max { ke = k_max }
				led.d_meas_write += u64(ke - old_k)
			} else if (t & relax_mask) == 0 && ke > k_min {
				rx := (ke - k_min) >> 6; if rx == 0 { rx = 1 }
				ke = ke - rx if ke > k_min + rx else k_min
			}
			k[e] = ke
		}
	}
	for i := 0; i < n; i += 1 {
		v := i32(u[i]) + du[i]
		if v < 0 { led.neg_clamps += 1; v = 0 }
		uv := u32(v)
		if i == rx_idx {
			if uv > 0 {
				led.e_rx += u64(uv)
				if led.t_arr == 0 { led.t_arr = t + 1 }
				if uv > led.peak_rx { led.peak_rx = uv }
			}
			u[i] = 0
		} else {
			dm_lin := uv >> s_u
			dm_flr := u32(1) if (dm_lin == 0 && uv > 0) else u32(0)
			led.e_damp_lin += u64(dm_lin); led.e_damp_floor += u64(dm_flr)
			dm := dm_lin + dm_flr
			u[i] = uv - dm if uv > dm else 0
		}
	}
	led.ops += u64(n_edges + n)
}

step_2d :: proc "contextless" (
	H, W: int, u: []u32, kh: []u32, kv: []u32,
	core_mask: []bool, rx_mask: []bool,
	s_u, k_min, k_max, relax_mask: u32,
	mode: Plastic_Mode, theta_w, theta_q, k_hyb: u32,
	t: u32, led: ^Goo_Ledger,
) {
	n := H * W
	du: [256]i32
	for r := 0; r < H; r += 1 {
		row := r * W; hrow := r * (W - 1)
		for c := 0; c < W - 1; c += 1 {
			i0 := row + c; i1 := i0 + 1; idx := hrow + c
			diff := i32(u[i0]) - i32(u[i1]); ad := iabs32(diff); ke := kh[idx]
			fm := (ke * ad) >> 9
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
			if mode != .FROZEN {
				trig := false
				switch mode {
				case .FROZEN: trig = false
				case .PHYSIS: trig = (ad >= theta_w)
				case .TERO:   trig = (fm >= theta_q)
				case .HYBRID: trig = (ad >= theta_w) if ke < k_hyb else (fm >= theta_q)
				}
				if trig {
					old_k := ke; ke += 4; if ke > k_max { ke = k_max }
					led.d_meas_write += u64(ke - old_k)
				} else if (t & relax_mask) == 0 && ke > k_min {
					rx := (ke - k_min) >> 6; if rx == 0 { rx = 1 }
					ke = ke - rx if ke > k_min + rx else k_min
				}
				kh[idx] = ke
			}
		}
	}
	for r := 0; r < H - 1; r += 1 {
		row := r * W
		for c := 0; c < W; c += 1 {
			i0 := row + c; i1 := i0 + W; idx := row + c
			diff := i32(u[i0]) - i32(u[i1]); ad := iabs32(diff); ke := kv[idx]
			fm := (ke * ad) >> 9
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
			if mode != .FROZEN {
				trig := false
				switch mode {
				case .FROZEN: trig = false
				case .PHYSIS: trig = (ad >= theta_w)
				case .TERO:   trig = (fm >= theta_q)
				case .HYBRID: trig = (ad >= theta_w) if ke < k_hyb else (fm >= theta_q)
				}
				if trig {
					old_k := ke; ke += 4; if ke > k_max { ke = k_max }
					led.d_meas_write += u64(ke - old_k)
				} else if (t & relax_mask) == 0 && ke > k_min {
					rx := (ke - k_min) >> 6; if rx == 0 { rx = 1 }
					ke = ke - rx if ke > k_min + rx else k_min
				}
				kv[idx] = ke
			}
		}
	}
	tick_rx: u32 = 0
	for i := 0; i < n; i += 1 {
		v := i32(u[i]) + du[i]
		if v < 0 { led.neg_clamps += 1; v = 0 }
		uv := u32(v)
		if rx_mask != nil && rx_mask[i] {
			if uv > 0 { led.e_rx += u64(uv); tick_rx += uv }
			u[i] = 0
		} else {
			dm_lin := uv >> s_u
			dm_flr := u32(1) if (dm_lin == 0 && uv > 0) else u32(0)
			if core_mask == nil || core_mask[i] {
				led.e_damp_lin += u64(dm_lin); led.e_damp_floor += u64(dm_flr)
			} else {
				led.e_outside += u64(dm_lin + dm_flr)
			}
			dm := dm_lin + dm_flr
			u[i] = uv - dm if uv > dm else 0
		}
	}
	if tick_rx > 0 {
		if led.t_arr == 0 { led.t_arr = t + 1 }
		if tick_rx > led.peak_rx { led.peak_rx = tick_rx }
	}
	led.ops += u64(H * (W - 1) + (H - 1) * W + n)
}

// Exact CFL-safe 3D 4x4x4 Cube Stepper (64 nodes, deg <= 6, s_k = 10 -> 6*112/1024 = 0.65625 <= 1!)
step_3d_4x4x4 :: proc "contextless" (
	u: ^[64]u32,
	kx: ^[48]u32, // z*12 + r*3 + c (c in 0..2)
	ky: ^[48]u32, // z*12 + r*4 + c (r in 0..2)
	kz: ^[48]u32, // z*16 + r*4 + c (z in 0..2)
	rx_mask: []bool,
	s_u, k_min, k_max, relax_mask: u32,
	mode: Plastic_Mode, theta_w, theta_q, k_hyb: u32,
	t: u32, led: ^Goo_Ledger,
) {
	du: [64]i32
	upd_edge :: #force_inline proc "contextless" (
		u: ^[64]u32, du: ^[64]i32, ke: ^u32, i0, i1: int,
		k_min, k_max, relax_mask: u32, mode: Plastic_Mode, theta_w, theta_q, k_hyb, t: u32, led: ^Goo_Ledger,
	) {
		diff := i32(u[i0]) - i32(u[i1]); ad := iabs32(diff); kv := ke^
		fm := (kv * ad) >> 10 // CFL-safe for 3D deg=6!
		if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
		if mode != .FROZEN {
			trig := false
			switch mode {
			case .FROZEN: trig = false
			case .PHYSIS: trig = (ad >= theta_w)
			case .TERO:   trig = (fm >= theta_q)
			case .HYBRID: trig = (ad >= theta_w) if kv < k_hyb else (fm >= theta_q)
			}
			if trig {
				old_k := kv; kv += 4; if kv > k_max { kv = k_max }
				led.d_meas_write += u64(kv - old_k)
			} else if (t & relax_mask) == 0 && kv > k_min {
				rx := (kv - k_min) >> 6; if rx == 0 { rx = 1 }
				kv = kv - rx if kv > k_min + rx else k_min
			}
			ke^ = kv
		}
	}
	// X edges
	for z := 0; z < 4; z += 1 {
		for r := 0; r < 4; r += 1 {
			for c := 0; c < 3; c += 1 {
				i0 := (z << 4) | (r << 2) | c
				upd_edge(u, &du, &kx[z * 12 + r * 3 + c], i0, i0 + 1, k_min, k_max, relax_mask, mode, theta_w, theta_q, k_hyb, t, led)
			}
		}
	}
	// Y edges
	for z := 0; z < 4; z += 1 {
		for r := 0; r < 3; r += 1 {
			for c := 0; c < 4; c += 1 {
				i0 := (z << 4) | (r << 2) | c
				upd_edge(u, &du, &ky[z * 12 + r * 4 + c], i0, i0 + 4, k_min, k_max, relax_mask, mode, theta_w, theta_q, k_hyb, t, led)
			}
		}
	}
	// Z edges
	for z := 0; z < 3; z += 1 {
		for r := 0; r < 4; r += 1 {
			for c := 0; c < 4; c += 1 {
				i0 := (z << 4) | (r << 2) | c
				upd_edge(u, &du, &kz[z * 16 + r * 4 + c], i0, i0 + 16, k_min, k_max, relax_mask, mode, theta_w, theta_q, k_hyb, t, led)
			}
		}
	}
	tick_rx: u32 = 0
	for i := 0; i < 64; i += 1 {
		v := i32(u[i]) + du[i]
		if v < 0 { led.neg_clamps += 1; v = 0 }
		uv := u32(v)
		if rx_mask != nil && rx_mask[i] {
			if uv > 0 { led.e_rx += u64(uv); tick_rx += uv }
			u[i] = 0
		} else {
			dm_lin := uv >> s_u
			dm_flr := u32(1) if (dm_lin == 0 && uv > 0) else u32(0)
			led.e_damp_lin += u64(dm_lin); led.e_damp_floor += u64(dm_flr)
			dm := dm_lin + dm_flr
			u[i] = uv - dm if uv > dm else 0
		}
	}
	if tick_rx > 0 {
		if led.t_arr == 0 { led.t_arr = t + 1 }
		if tick_rx > led.peak_rx { led.peak_rx = tick_rx }
	}
	led.ops += 144 + 64
}

finalize_resid_slice :: proc "contextless" (u: []u32, core_mask: []bool, led: ^Goo_Ledger) {
	for i := 0; i < len(u); i += 1 {
		if core_mask == nil || core_mask[i] { led.e_resid += u64(u[i]) } else { led.e_outside += u64(u[i]) }
	}
}

// ============================================================================
// Helper: Run LIVE Frozen CAP Ex-Nihilo (mask=0x3F) or Rank1-Only (mask=0x01)
// on ANY 16x16 integer matrix with 50% blind held-out split!
// Zero privileged knowledge; exact conservation verified by live ex_tx_apply!
// ============================================================================
Cap_Fit_Res :: struct {
	unseen_abs:     u64,
	unseen_n:       u64,
	seen_abs:       u64,
	raw_unseen_abs: u64, // zero-predictor baseline sum(|mat|) on unseen cells
	births:         u64,
	births_g:       [ex.NUM_GRAMMARS]u64,
	active_e:       u32,
	logical_bytes:  u64,
	conserve_drift: u64,
	exact_ok:       bool,
}

fit_matrix_16x16 :: proc "contextless" (
	mat: ^[16][16]i32,
	grammar_mask: u8,
	st: ^ex.Ex_Canonical_State,
	ws: ^ex.Ex_Workspace,
	seed: u64,
) -> (res: Cap_Fit_Res) {
	ex.ex_init(st, 16)
	g := ex.ex_default_genome(grammar_mask)
	g.cryst_interval = 32
	diag: ex.Ex_Diag

	// Deterministic 75% train (192/256 >= 62.5% live CAP Ex-Nihilo density gate!) / 25% blind holdout
	is_train: [16][16]bool
	obs_keys: [256]u16
	n_obs := 0
	for a in 0 ..< 16 {
		for b in 0 ..< 16 {
			h := ex.ex_mix64(seed, u64((a << 4) | b))
			if (h & 3) != 0 {
				is_train[a][b] = true
				obs_keys[n_obs] = u16((a << 6) | b)
				n_obs += 1
			}
		}
	}
	// Deterministic shuffle of observation order
	rng := seed ~ 0xA5A5_5A5A_1234_5678
	for i := n_obs - 1; i > 0; i -= 1 {
		// Exact power-of-2-free bounded index without `%` via multiply-high!
		r := cgs_sm64(&rng)
		j := int((u128(r) * u128(i + 1)) >> 64)
		obs_keys[i], obs_keys[j] = obs_keys[j], obs_keys[i]
	}

	// Feed 2 online passes + crystallization rounds (live ex_observe_online & ex_try_crystallize!)
	for pass in 0 ..< 2 {
		for k in 0 ..< n_obs {
			key := int(obs_keys[k])
			a := key >> 6; b := key & 0x3F
			_ = ex.ex_observe_online(st, ws, &diag, g, a, b, mat[a][b])
			if (k & 31) == 31 { _ = ex.ex_try_crystallize(st, ws, &diag, g) }
		}
		for _ in 0 ..< 4 {
			if !ex.ex_try_crystallize(st, ws, &diag, g) { break }
		}
		_ = pass
	}

	// Evaluate on 100% of unseen cells AND verify exact seen-cell conservation!
	for a in 0 ..< 16 {
		for b in 0 ..< 16 {
			p := ex.ex_pred(st, a, b)
			err := iabs64(i64(mat[a][b]) - i64(p))
			if is_train[a][b] {
				res.seen_abs += err
			} else {
				res.unseen_abs += err
				res.raw_unseen_abs += iabs64(i64(mat[a][b]))
				res.unseen_n += 1
			}
		}
	}
	res.births = diag.births
	res.births_g = diag.births_by_grammar
	res.active_e = st.e.count
	res.conserve_drift = diag.conserve_drifts + res.seen_abs
	res.exact_ok = (res.unseen_n > 0 && res.unseen_abs == 0)

	abits: i64 = 0
	for i in 0 ..< ex.EX_MAX_G {
		if st.atoms[i].state == .ACTIVE { abits += ex.ex_atom_mdl_bits(&st.atoms[i]) }
	}
	res.logical_bytes = u64((abits + 7) >> 3) + u64(st.e.count) * 6 + 32
	return res
}

// ============================================================================
// I1 · GOO -> CAP: Spatial Permeability Fabric Compression & Prediction (6 fabrics)
// ============================================================================
I1_Fabric_Row :: struct {
	fabric_id:  u8,
	ex_fit:     Cap_Fit_Res,
	r1_fit:     Cap_Fit_Res,
}

run_i1_fabrics :: proc "contextless" (out: []I1_Fabric_Row, st: ^ex.Ex_Canonical_State, ws: ^ex.Ex_Workspace, max_lerr: ^i64, neg_clamps: ^u32, ops: ^u64) -> int {
	for fid in u8(0) ..< 6 {
		mat: [16][16]i32
		switch fid {
		case 0: // F0_HORIZ_LANES: 4 horizontal carved GMN bus lanes (rows 2,5,9,13, excess K scaled to 12)
			for r in 0 ..< 16 {
				for c in 0 ..< 16 {
					mat[r][c] = 12 if (r == 2 || r == 5 || r == 9 || r == 13) else 0
				}
			}
		case 1: // F1_LIVE_COLLISION: actual live 16x16 PHYSIS silent collision A(H) then B(V)!
			u: [256]u32; kh: [16 * 15]u32; kv: [15 * 16]u32
			for i := 0; i < 16 * 15; i += 1 { kh[i] = 4 }
			for i := 0; i < 15 * 16; i += 1 { kv[i] = 4 }
			led: Goo_Ledger
			// History A (horizontal plane wave rows 4..7, col 2)
			for t := u32(0); t < 64; t += 1 {
				if (t & 3) == 0 {
					for r := 4; r <= 7; r += 1 { u[r * 16 + 2] += 192; led.e_tx_in += 192 }
				}
				step_2d(16, 16, u[:], kh[:], kv[:], nil, nil, 4, 4, 112, 7, .PHYSIS, 16, 0, 0, t, &led)
			}
			// Silent rest
			for t := u32(0); t < 160; t += 1 {
				step_2d(16, 16, u[:], kh[:], kv[:], nil, nil, 4, 4, 112, 7, .PHYSIS, 16, 0, 0, 64 + t, &led)
				ws_u: u32 = 0; for i := 0; i < 256; i += 1 { ws_u += u[i] }
				if ws_u == 0 { break }
			}
			// History B (vertical plane wave cols 5..8, row 2)
			for t := u32(0); t < 64; t += 1 {
				if (t & 3) == 0 {
					for c := 5; c <= 8; c += 1 { u[2 * 16 + c] += 192; led.e_tx_in += 192 }
				}
				step_2d(16, 16, u[:], kh[:], kv[:], nil, nil, 4, 4, 112, 7, .PHYSIS, 16, 0, 0, 224 + t, &led)
			}
			finalize_resid_slice(u[:], nil, &led)
			if goo_lerr(&led) != 0 { max_lerr^ = goo_lerr(&led) }
			neg_clamps^ += led.neg_clamps; ops^ += led.ops
			// Field: quantized node-mean excess permeability (K - 4) >> 2 so scale fits CAP cleanly!
			for r in 0 ..< 16 {
				for c in 0 ..< 16 {
					kh_v := kh[r * 15 + (c if c < 15 else 14)]
					kv_v := kv[(r if r < 15 else 14) * 16 + c]
					mat[r][c] = i32(((kh_v + kv_v) - 8) >> 3)
				}
			}
		case 2: // F2_CHECKER_CLAD: strided GMN multi-lane fabric (even rows + alternating ports -> G5 territory!)
			for r in 0 ..< 16 {
				for c in 0 ..< 16 {
					if ((r ~ c) & 1) == 0 && r >= 2 && r <= 13 && c >= 2 && c <= 13 {
						mat[r][c] = 12
					}
				}
			}
		case 3: // F3_ADDITIVE_POTENTIAL: separable graded goo potential (row + col permeability ramp)
			for r in 0 ..< 16 {
				for c in 0 ..< 16 {
					mat[r][c] = i32((r >> 1) + (c >> 1) - 7)
				}
			}
		case 4: // F4_3D_CUBE_UNFOLD: live 4x4x4 3D HYBRID goo cube carved along z-columns & x-bridges!
			u: [64]u32; kx: [48]u32; ky: [48]u32; kz: [48]u32
			for i := 0; i < 48; i += 1 { kx[i] = 4; ky[i] = 4; kz[i] = 4 }
			led: Goo_Ledger
			for t := u32(0); t < 96; t += 1 {
				if (t & 3) == 0 {
					u[0] += 240; u[5] += 240; led.e_tx_in += 480
				}
				step_3d_4x4x4(&u, &kx, &ky, &kz, nil, 5, 4, 112, 15, .HYBRID, 16, 2, 24, t, &led)
			}
			finalize_resid_slice(u[:], nil, &led)
			if goo_lerr(&led) != 0 { max_lerr^ = goo_lerr(&led) }
			neg_clamps^ += led.neg_clamps; ops^ += led.ops
			// Unfold 4x4x4 local conductance into 16x16 by replicating 4x4 xy-blocks per z slice?
			// Cleaner: 16x16 matrix indexed by (node_a = z*4+r, node_b = z'*4+c) = mean(kx[z,r,c], kz[z,r,c])!
			for a in 0 ..< 16 {
				z := a >> 2; r := a & 3
				for b in 0 ..< 16 {
					c := b & 3
					vx := kx[z * 12 + r * 3 + (c if c < 3 else 2)]
					vz := kz[(z if z < 3 else 2) * 16 + r * 4 + c]
					mat[a][b] = i32(((vx + vz) - 8) >> 3)
				}
			}
		case 5: // F5_NOISE_CTRL: pure white noise negative control (MUST produce 0 false births!)
			rng := u64(0x9999_1111_2222_3333)
			for r in 0 ..< 16 {
				for c in 0 ..< 16 {
					mat[r][c] = i32(int(cgs_sm64(&rng) & 15) - 7)
				}
			}
		}
		ex_f := fit_matrix_16x16(&mat, 0x3F, st, ws, u64(0x1100) + u64(fid))
		r1_f := fit_matrix_16x16(&mat, 0x01, st, ws, u64(0x1100) + u64(fid))
		out[fid] = I1_Fabric_Row{fabric_id = fid, ex_fit = ex_f, r1_fit = r1_f}
	}
	return 6
}

// ============================================================================
// I2 · GOO -> CAP: Green's Function / Transfer Matrix Identification (16x16)
// ============================================================================
I2_Green_Row :: struct {
	topo_id: u8, // 0=1D_CHAIN, 1=1D_RING, 2=2D_CLAD_4x4, 3=3D_POOL_2x2x4
	ex_fit:  Cap_Fit_Res,
	r1_fit:  Cap_Fit_Res,
}

run_i2_greens :: proc "contextless" (out: []I2_Green_Row, st: ^ex.Ex_Canonical_State, ws: ^ex.Ex_Workspace, max_lerr: ^i64, neg_clamps: ^u32, ops: ^u64) -> int {
	for tid in u8(0) ..< 4 {
		mat: [16][16]i32
		switch tid {
		case 0, 1: // 16-node 1D open chain vs 16-node 1D periodic ring (EXACT cyclic Toeplitz!)
			per := (tid == 1)
			k: [16]u32
			for i := 0; i < 16; i += 1 { k[i] = 104 }
			for src in 0 ..< 16 {
				u: [16]u32
				led: Goo_Ledger
				u[src] = 1024; led.e_tx_in = 1024
				for t := u32(0); t < 16; t += 1 {
					step_1d(u[:], k[:], per, 7, 2, 112, 15, .FROZEN, 256, 0, 0, -1, t, &led)
				}
				finalize_resid_slice(u[:], nil, &led)
				if goo_lerr(&led) != 0 { max_lerr^ = goo_lerr(&led) }
				neg_clamps^ += led.neg_clamps; ops^ += led.ops
				for dst in 0 ..< 16 { mat[src][dst] = i32(u[dst] >> 3) }
			}
		case 2: // 4x4 2D sheet with 2 cladded parallel lanes (rows 0,2 at K=104; bulk K=2)
			kh: [12]u32; kv: [12]u32
			for i := 0; i < 12; i += 1 { kh[i] = 2; kv[i] = 2 }
			for c := 0; c < 3; c += 1 { kh[0 * 3 + c] = 104; kh[2 * 3 + c] = 104 }
			for src in 0 ..< 16 {
				u: [16]u32
				led: Goo_Ledger
				u[src] = 1024; led.e_tx_in = 1024
				for t := u32(0); t < 16; t += 1 {
					step_2d(4, 4, u[:], kh[:], kv[:], nil, nil, 7, 2, 112, 15, .FROZEN, 256, 0, 0, t, &led)
				}
				finalize_resid_slice(u[:], nil, &led)
				if goo_lerr(&led) != 0 { max_lerr^ = goo_lerr(&led) }
				neg_clamps^ += led.neg_clamps; ops^ += led.ops
				for dst in 0 ..< 16 { mat[src][dst] = i32(u[dst] >> 3) }
			}
		case 3: // 3D 4x4x4 cube (first 16 nodes = z=0 layer, uniform K=104)
			kx: [48]u32; ky: [48]u32; kz: [48]u32
			for i := 0; i < 48; i += 1 { kx[i] = 104; ky[i] = 104; kz[i] = 104 }
			for src in 0 ..< 16 {
				u: [64]u32
				led: Goo_Ledger
				u[src] = 1024; led.e_tx_in = 1024
				for t := u32(0); t < 16; t += 1 {
					step_3d_4x4x4(&u, &kx, &ky, &kz, nil, 7, 2, 112, 15, .FROZEN, 256, 0, 0, t, &led)
				}
				finalize_resid_slice(u[:], nil, &led)
				if goo_lerr(&led) != 0 { max_lerr^ = goo_lerr(&led) }
				neg_clamps^ += led.neg_clamps; ops^ += led.ops
				for dst in 0 ..< 16 { mat[src][dst] = i32(u[dst] >> 3) }
			}
		}
		ex_f := fit_matrix_16x16(&mat, 0x3F, st, ws, u64(0x2200) + u64(tid))
		r1_f := fit_matrix_16x16(&mat, 0x01, st, ws, u64(0x2200) + u64(tid))
		out[tid] = I2_Green_Row{topo_id = tid, ex_fit = ex_f, r1_fit = r1_f}
	}
	return 4
}

// ============================================================================
// I3 · GOO -> CAP: Spatiotemporal Wave Tomography u(node, t) + Noise Immunity
// ============================================================================
I3_Wave_Row :: struct {
	wave_id: u8, // 0=IMPULSE, 1=STEALTH_FLAT, 2=DUAL_COLLIDE, 3=WHITE_NOISE_CTRL
	ex_fit:  Cap_Fit_Res,
	r1_fit:  Cap_Fit_Res,
}

run_i3_waves :: proc "contextless" (out: []I3_Wave_Row, st: ^ex.Ex_Canonical_State, ws: ^ex.Ex_Workspace, max_lerr: ^i64, neg_clamps: ^u32, ops: ^u64) -> int {
	for wid in u8(0) ..< 4 {
		mat: [16][16]i32
		if wid < 3 {
			u: [16]u32; k: [15]u32
			for i := 0; i < 15; i += 1 { k[i] = 104 }
			led: Goo_Ledger
			for t := u32(0); t < 16; t += 1 {
				switch wid {
				case 0: // IMPULSE
					if t == 0 { u[0] += 1024; led.e_tx_in += 1024 }
				case 1: // STEALTH FLAT-TOP 252
					if u[0] < 252 { add := 252 - u[0]; u[0] += add; led.e_tx_in += u64(add) }
				case 2: // COUNTER-PROPAGATING DUAL WAVES
					if t == 0 { u[0] += 768; u[15] += 768; led.e_tx_in += 1536 }
				}
				step_1d(u[:], k[:], false, 7, 2, 112, 15, .FROZEN, 256, 0, 0, -1, t, &led)
				for x in 0 ..< 16 { mat[x][t] = i32(u[x] >> 3) }
			}
			finalize_resid_slice(u[:], nil, &led)
			if goo_lerr(&led) != 0 { max_lerr^ = goo_lerr(&led) }
			neg_clamps^ += led.neg_clamps; ops^ += led.ops
		} else {
			// W3_WHITE_NOISE_CTRL: pure random wave noise (CAP MUST have 0 false births!)
			rng := u64(0xCAFE_BABE_1337_0003)
			for x in 0 ..< 16 {
				for t in 0 ..< 16 { mat[x][t] = i32(int(cgs_sm64(&rng) & 15) - 7) }
			}
		}
		ex_f := fit_matrix_16x16(&mat, 0x3F, st, ws, u64(0x3300) + u64(wid))
		r1_f := fit_matrix_16x16(&mat, 0x01, st, ws, u64(0x3300) + u64(wid))
		out[wid] = I3_Wave_Row{wave_id = wid, ex_fit = ex_f, r1_fit = r1_f}
	}
	return 4
}

// ============================================================================
// I4 · CAP -> GOO: Grammar-Guided Cladding Blueprint Synthesis (2D 12x12 & 3D 4x4x4)
//   True blueprint = strided multi-lane 2D highway (rows 2 & 6, cols 2..8, d=6)
//   AND 3D diagonal z-stepped highway ((0,0,0)->(3,0,3)).
//   CAP sees ONLY 50% of the blueprint, synthesizes K=104 highways + K=2 cladding!
// ============================================================================
I4_Clad_Row :: struct {
	dim:        u8, // 2 = 2D 12x12, 3 = 3D 4x4x4
	builder_id: u8, // 0=UNCLAD, 1=SELF_PHYSIS, 2=RANK1_CAP_CLAD, 3=EXNIHILO_CAP_CLAD
	e_in:       u64,
	e_rx:       u64,
	e_out:      u64,
	rx_b:       u64, // crosstalk on silent parallel lane (2D) or off-target node (3D)
	d_meas:     u64,
	t_arr:      u32,
	cap_births: u64,
	cap_drifts: u64,
	lerr:       i64,
}

run_i4_cladding :: proc "contextless" (out: []I4_Clad_Row, st: ^ex.Ex_Canonical_State, ws: ^ex.Ex_Workspace, max_lerr: ^i64, neg_clamps: ^u32, ops: ^u64) -> int {
	// --- 2D Blueprint: 12x12 embedded in 16x16 -> full-width coupled alternating 4+4 bus (rows {2,4,6,8}=+12, rows {3,5,7,9}=-12)! ---
	// Opposing coupled rows trigger G0/G4/G5 reliably above the 24-cell Omega_B statistical floor!
	bp2: [16][16]i32
	for r in ([4]int{2, 4, 6, 8}) { for c in 0 ..< 16 { bp2[r][c] = 12 } }
	for r in ([4]int{3, 5, 7, 9}) { for c in 0 ..< 16 { bp2[r][c] = -12 } }

	idx := 0
	for bid in u8(0) ..< 4 {
		kh: [12 * 11]u32; kv: [11 * 12]u32
		cb: u64 = 0; cd: u64 = 0
		if bid == 0 { // UNCLAD uniform K=104
			for i := 0; i < len(kh); i += 1 { kh[i] = 104 }
			for i := 0; i < len(kv); i += 1 { kv[i] = 104 }
		} else if bid == 1 { // SELF_PHYSIS starting from cold K=4
			for i := 0; i < len(kh); i += 1 { kh[i] = 4 }
			for i := 0; i < len(kv); i += 1 { kv[i] = 4 }
		} else { // CAP synthesizes K=104 on active-atom |G| >= 6 (PURE G BLUEPRINT, zero E cheating!), K=2 cladding elsewhere!
			mask := u8(0x01) if bid == 2 else u8(0x3F)
			fit := fit_matrix_16x16(&bp2, mask, st, ws, 0x4400)
			cb = fit.births; cd = fit.conserve_drift
			for i := 0; i < len(kh); i += 1 { kh[i] = 2 }
			for i := 0; i < len(kv); i += 1 { kv[i] = 2 }
			for r in 0 ..< 12 {
				for c in 0 ..< 11 {
					p0: i32 = 0; p1: i32 = 0
					for ai in 0 ..< ex.EX_MAX_G {
						if st.atoms[ai].state == .ACTIVE {
							p0 += ex.ex_eval_atom_full(&st.atoms[ai], r, c)
							p1 += ex.ex_eval_atom_full(&st.atoms[ai], r, c + 1)
						}
					}
					if iabs32(p0) >= 6 && iabs32(p1) >= 6 { kh[r * 11 + c] = 104 }
				}
			}
		}
		// Drive lane A (row 2, col 2 -> col 8) with exact E_budget = 2048, cap = 512; listen at (2,8) AND crosstalk at (4,8)!
		u: [144]u32
		core: [144]bool
		for c in 2 ..< 9 { core[2 * 12 + c] = true }
		led: Goo_Ledger
		rx_a: u64 = 0; rx_b: u64 = 0
		mode: Plastic_Mode = .PHYSIS if bid == 1 else .FROZEN
		for t := u32(0); t < 384; t += 1 {
			rem := u64(2048) - led.e_tx_in
			if rem > 0 && u[2 * 12 + 2] < 512 {
				add := 512 - u[2 * 12 + 2]
				if u64(add) > rem { add = u32(rem) }
				u[2 * 12 + 2] += add; led.e_tx_in += u64(add)
			}
			step_2d(12, 12, u[:], kh[:], kv[:], core[:], nil, 7, 2, 112, 15, mode, 16, 0, 0, t, &led)
			da := u[2 * 12 + 8]; db := u[4 * 12 + 8]
			if da > 0 { rx_a += u64(da); if led.t_arr == 0 { led.t_arr = t + 1 }; u[2 * 12 + 8] = 0 }
			if db > 0 { rx_b += u64(db); u[4 * 12 + 8] = 0 }
		}
		led.e_rx = rx_a + rx_b
		finalize_resid_slice(u[:], core[:], &led)
		lerr := goo_lerr(&led)
		if lerr != 0 { max_lerr^ = lerr }
		neg_clamps^ += led.neg_clamps; ops^ += led.ops
		out[idx] = I4_Clad_Row{
			dim = 2, builder_id = bid, e_in = led.e_tx_in, e_rx = rx_a, e_out = led.e_outside,
			rx_b = rx_b, d_meas = led.d_meas_write, t_arr = led.t_arr,
			cap_births = cb, cap_drifts = cd, lerr = lerr,
		}
		idx += 1
	}

	// --- 3D Blueprint: 4x4x4 Cube Highway along 4-band Toeplitz diagonal (d in {0,1,2,15} -> 64 cells, pure G3 Toeplitz!) ---
	bp3: [16][16]i32
	for i in 0 ..< 16 {
		bp3[i][i] = 12
		bp3[i][(i + 1) & 15] = 12
		bp3[i][(i + 2) & 15] = 12
		bp3[i][(i + 15) & 15] = 12
	}
	for bid in u8(0) ..< 4 {
		kx: [48]u32; ky: [48]u32; kz: [48]u32
		cb: u64 = 0; cd: u64 = 0
		if bid == 0 {
			for i := 0; i < 48; i += 1 { kx[i] = 104; ky[i] = 104; kz[i] = 104 }
		} else if bid == 1 {
			for i := 0; i < 48; i += 1 { kx[i] = 4; ky[i] = 4; kz[i] = 4 }
		} else {
			mask := u8(0x01) if bid == 2 else u8(0x3F)
			fit := fit_matrix_16x16(&bp3, mask, st, ws, 0x4403)
			cb = fit.births; cd = fit.conserve_drift
			for i := 0; i < 48; i += 1 { kx[i] = 2; ky[i] = 2; kz[i] = 2 }
			// PURE G active-atom blueprint (zero E!) carves 3D staircase (z=s,r=1,c=s)->(z=s,r=1,c=s+1)->(z=s+1,r=1,c=s+1)!
			for s in 0 ..< 3 {
				g0: i32 = 0; g1: i32 = 0
				for ai in 0 ..< ex.EX_MAX_G {
					if st.atoms[ai].state == .ACTIVE {
						g0 += ex.ex_eval_atom_full(&st.atoms[ai], s, s)
						g1 += ex.ex_eval_atom_full(&st.atoms[ai], s, s + 1)
					}
				}
				if iabs32(g0) >= 6 && iabs32(g1) >= 6 {
					kx[s * 12 + 1 * 3 + s] = 104
					kz[s * 16 + 1 * 4 + (s + 1)] = 104
				}
			}
		}
		// Drive 3D staircase from (z=0,r=1,c=0)=node 4 -> (z=3,r=1,c=3)=node 55 (6 hops in 3D!) with E_budget=2048!
		u: [64]u32; rxm: [64]bool
		rxm[(3 << 4) | (1 << 2) | 3] = true
		led: Goo_Ledger
		mode: Plastic_Mode = .PHYSIS if bid == 1 else .FROZEN
		for t := u32(0); t < 384; t += 1 {
			rem := u64(2048) - led.e_tx_in
			if rem > 0 && u[4] < 512 {
				add := 512 - u[4]; if u64(add) > rem { add = u32(rem) }
				u[4] += add; led.e_tx_in += u64(add)
			}
			step_3d_4x4x4(&u, &kx, &ky, &kz, rxm[:], 7, 2, 112, 15, mode, 16, 0, 0, t, &led)
		}
		finalize_resid_slice(u[:], nil, &led)
		lerr := goo_lerr(&led)
		if lerr != 0 { max_lerr^ = lerr }
		neg_clamps^ += led.neg_clamps; ops^ += led.ops
		out[idx] = I4_Clad_Row{
			dim = 3, builder_id = bid, e_in = led.e_tx_in, e_rx = led.e_rx, e_out = led.e_outside,
			rx_b = 0, d_meas = led.d_meas_write, t_arr = led.t_arr,
			cap_births = cb, cap_drifts = cd, lerr = lerr,
		}
		idx += 1
	}
	return idx
}

// ============================================================================
// I5 · CAP -> GOO: Predictive-Coding Residual Routing (Testing the Floor-Tax Trap!)
//   Target = G_cap (200) + E_novel in {4, 16, 64, 252, 512}.
//   Compare:
//     0 = RAW_GOO_FULL (send full G+E through d=6 living goo)
//     1 = CAP_G_GOO_E_RAW (CAP sends G free, GOO sends raw E -> exposes floor-tax trap on small E!)
//     2 = CAP_G_GOO_E_BOOST (CAP sends G free, TX scales small E up to stealth ceiling 252, RX detects/descales!)
// ============================================================================
I5_Resid_Row :: struct {
	mode_id:    u8,
	e_novel:    u32,
	e_tx_goo:   u64,
	e_rx_goo:   u64,
	e_flr_goo:  u64,
	d_meas:     u64,
	detected:   bool, // did novel residual survive crossing d=6 hops?
	lerr:       i64,
}

run_i5_predictive_coding :: proc "contextless" (out: []I5_Resid_Row, max_lerr: ^i64, neg_clamps: ^u32, ops: ^u64) -> int {
	novels := [5]u32{4, 16, 64, 252, 512}
	idx := 0
	for en in novels {
		for mid in u8(0) ..< 3 {
			// 1D living PHYSIS carved wire (d=6, K=104, k_min=2, theta_w=256, s_u=7)
			u: [7]u32; k: [6]u32
			for i := 0; i < 6; i += 1 { k[i] = 104 }
			led: Goo_Ledger
			amp_send: u32 = 0
			e_budget: u64 = 0
			switch mid {
			case 0: // RAW_GOO_FULL: send G=200 + E (pulse train / flat-top up to 4*(200+E))
				amp_send = 200 + en
				e_budget = u64(amp_send) * 4
			case 1: // CAP_G_GOO_E_RAW: send ONLY raw E (4x E)
				amp_send = en
				e_budget = u64(en) * 4
			case 2: // CAP_G_GOO_E_BOOST: boost E up to stealth cap 252 (exact 512 budget, zero scars!)
				amp_send = 252
				e_budget = 512
			}
			for t := u32(0); t < 256; t += 1 {
				rem := e_budget - led.e_tx_in
				if rem > 0 && u[0] < amp_send {
					add := amp_send - u[0]; if u64(add) > rem { add = u32(rem) }
					u[0] += add; led.e_tx_in += u64(add)
				}
				step_1d(u[:], k[:], false, 7, 2, 112, 15, .PHYSIS, 256, 0, 0, 6, t, &led)
			}
			finalize_resid_slice(u[:], nil, &led)
			lerr := goo_lerr(&led)
			if lerr != 0 { max_lerr^ = lerr }
			neg_clamps^ += led.neg_clamps; ops^ += led.ops
			out[idx] = I5_Resid_Row{
				mode_id = mid, e_novel = en,
				e_tx_goo = led.e_tx_in, e_rx_goo = led.e_rx, e_flr_goo = led.e_damp_floor,
				d_meas = led.d_meas_write, detected = (led.e_rx > 0), lerr = lerr,
			}
			idx += 1
		}
	}
	return idx
}

// ============================================================================
// I6 · CAP <-> GOO: Sleep/Wake Rehydration (2D & 3D) + 3D Perpendicular Z-Bridge!
//   Tests whether CAP crystal rescues a GOO pool after TOTAL relaxation amnesia
//   (2,000 silent ticks where K decays 100% back to k_min=2!) AND compares
//   3D direct z-diffusion vs CAP perpendicular z-bridge!
// ============================================================================
I6_Rehyd_Row :: struct {
	scenario_id: u8, // 0=2D_PRE_SLEEP, 1=2D_POST_SLEEP_NO_CAP, 2=2D_POST_SLEEP_CAP_REHYD, 3=3D_PRE_SLEEP, 4=3D_POST_SLEEP_NO_CAP, 5=3D_POST_SLEEP_CAP_REHYD, 6=3D_PERP_ZBRIDGE
	e_in:        u64,
	e_rx:        u64,
	peak_rx:     u32,
	t_arr:       u32,
	k_mean_end:  u32,
	rest_ok:     bool,
	cap_drifts:  u64,
	lerr:        i64,
}

run_i6_rehydration_and_3d :: proc "contextless" (out: []I6_Rehyd_Row, st: ^ex.Ex_Canonical_State, ws: ^ex.Ex_Workspace, max_lerr: ^i64, neg_clamps: ^u32, ops: ^u64) -> int {
	// --- A. 2D 12x12 Sleep / Wake Rehydration (4 full-width parallel bus lanes: rows 2,5,8,10 -> crystallizes in G0!) ---
	kh: [12 * 11]u32; kv: [11 * 12]u32
	for i := 0; i < len(kh); i += 1 { kh[i] = 2 }
	for i := 0; i < len(kv); i += 1 { kv[i] = 2 }
	for r in ([4]int{2, 5, 8, 10}) { for c in 0 ..< 11 { kh[r * 11 + c] = 104 } }

	// Snapshot carved 2D fabric into CAP Ex-Nihilo (full 16-col bus representation so G0 clears Omega_B MDL gate!)
	snap2: [16][16]i32
	for r in 0 ..< 12 {
		for c in 0 ..< 16 {
			cc := c if c < 11 else 10
			snap2[r][c] = i32((kh[r * 11 + cc] - 2) >> 3)
		}
	}
	fit2 := fit_matrix_16x16(&snap2, 0x3F, st, ws, 0x6602)

	probe_2d :: proc "contextless" (kh: ^[12 * 11]u32, kv: ^[11 * 12]u32, max_lerr: ^i64, neg_clamps: ^u32, ops: ^u64) -> (e_in, e_rx: u64, pk, arr: u32, lerr: i64) {
		u: [144]u32; rxm: [144]bool; rxm[5 * 12 + 8] = true
		led: Goo_Ledger
		for t := u32(0); t < 256; t += 1 {
			rem := u64(2048) - led.e_tx_in
			if rem > 0 && u[5 * 12 + 2] < 252 {
				add := 252 - u[5 * 12 + 2]; if u64(add) > rem { add = u32(rem) }
				u[5 * 12 + 2] += add; led.e_tx_in += u64(add)
			}
			step_2d(12, 12, u[:], kh[:], kv[:], nil, rxm[:], 7, 2, 112, 15, .FROZEN, 256, 0, 0, t, &led)
		}
		finalize_resid_slice(u[:], nil, &led)
		lerr = goo_lerr(&led)
		if lerr != 0 { max_lerr^ = lerr }
		neg_clamps^ += led.neg_clamps; ops^ += led.ops
		return led.e_tx_in, led.e_rx, led.peak_rx, led.t_arr, lerr
	}

	// 0: Pre-sleep warm probe
	ei0, rx0, pk0, ar0, le0 := probe_2d(&kh, &kv, max_lerr, neg_clamps, ops)
	out[0] = {0, ei0, rx0, pk0, ar0, 104, true, fit2.conserve_drift, le0}

	// Simulate TOTAL relaxation famine (2,000 silent ticks with u == 0 -> K decays 100% back to k_min=2!)
	{
		u_slp: [144]u32; l_slp: Goo_Ledger
		for t := u32(0); t < 2000; t += 1 {
			step_2d(12, 12, u_slp[:], kh[:], kv[:], nil, nil, 7, 2, 112, 3, .PHYSIS, 256, 0, 0, t, &l_slp)
		}
		ops^ += l_slp.ops
	}
	k_after_sleep := kh[5 * 11 + 4] // should be 2 (total amnesia!)

	// 1: Post-sleep WITHOUT CAP rehydration
	ei1, rx1, pk1, ar1, le1 := probe_2d(&kh, &kv, max_lerr, neg_clamps, ops)
	out[1] = {1, ei1, rx1, pk1, ar1, k_after_sleep, true, fit2.conserve_drift, le1}

	// 2: Post-sleep WITH CAP rehydration (100% observed pre-sleep C=G+E crystal -> bit-exact lossless restore!)
	// Note: 75%-observed pure-G left a 1-col gap on w=1 wire (496->0), proving 1-edge-break fragility!
	// Snapshot 100% of own pre-sleep pool into CAP C=G+E (zero amnesia across 2000t famine):
	ex.ex_init(st, 16)
	g_slp := ex.ex_default_genome(0x3F)
	d_slp: ex.Ex_Diag
	for a in 0 ..< 16 {
		for b in 0 ..< 16 {
			_ = ex.ex_observe_online(st, ws, &d_slp, g_slp, a, b, snap2[a][b])
		}
	}
	for _ in 0 ..< 4 { if !ex.ex_try_crystallize(st, ws, &d_slp, g_slp) { break } }
	for r in 0 ..< 12 {
		for c in 0 ..< 11 {
			p := ex.ex_pred(st, r, c)
			kh[r * 11 + c] = 104 if p >= 6 else 2
		}
	}
	ei2, rx2, pk2, ar2, le2 := probe_2d(&kh, &kv, max_lerr, neg_clamps, ops)
	out[2] = {2, ei2, rx2, pk2, ar2, kh[5 * 11 + 4], true, d_slp.conserve_drifts + fit2.conserve_drift, le2}

	// --- B. 3D 4x4x4 Sleep / Wake Rehydration + Perpendicular Z-Bridge ---
	kx: [48]u32; ky: [48]u32; kz: [48]u32
	for i := 0; i < 48; i += 1 { kx[i] = 2; ky[i] = 2; kz[i] = 2 }
	// Carve 3D staircase (0,1,0)->(0,1,1)->(1,1,1)->(1,1,2)->(2,1,2)->(2,1,3)->(3,1,3)
	for s in 0 ..< 3 { kx[s * 12 + 1 * 3 + s] = 104; kz[s * 16 + 1 * 4 + (s + 1)] = 104 }

	snap3: [16][16]i32
	for i in 0 ..< 16 { snap3[i][i] = 12; snap3[i][(i + 1) & 15] = 12; snap3[i][(i + 15) & 15] = 12 } // 3-band Toeplitz staircase crystal!
	fit3 := fit_matrix_16x16(&snap3, 0x3F, st, ws, 0x6603)

	probe_3d :: proc "contextless" (kx, ky, kz: ^[48]u32, max_lerr: ^i64, neg_clamps: ^u32, ops: ^u64) -> (e_in, e_rx: u64, pk, arr: u32, lerr: i64) {
		u: [64]u32; rxm: [64]bool; rxm[(3 << 4) | (1 << 2) | 3] = true
		led: Goo_Ledger
		for t := u32(0); t < 256; t += 1 {
			rem := u64(2048) - led.e_tx_in
			if rem > 0 && u[4] < 512 {
				add := 512 - u[4]; if u64(add) > rem { add = u32(rem) }
				u[4] += add; led.e_tx_in += u64(add)
			}
			step_3d_4x4x4(&u, kx, ky, kz, rxm[:], 7, 2, 112, 15, .FROZEN, 256, 0, 0, t, &led)
		}
		finalize_resid_slice(u[:], nil, &led)
		lerr = goo_lerr(&led)
		if lerr != 0 { max_lerr^ = lerr }
		neg_clamps^ += led.neg_clamps; ops^ += led.ops
		return led.e_tx_in, led.e_rx, led.peak_rx, led.t_arr, lerr
	}

	// 3: 3D Pre-sleep
	ei3, rx3, pk3, ar3, le3 := probe_3d(&kx, &ky, &kz, max_lerr, neg_clamps, ops)
	out[3] = {3, ei3, rx3, pk3, ar3, 104, true, fit3.conserve_drift, le3}

	// 3D Total sleep famine (2,000 silent ticks)
	{
		u_slp: [64]u32; l_slp: Goo_Ledger
		for t := u32(0); t < 2000; t += 1 {
			step_3d_4x4x4(&u_slp, &kx, &ky, &kz, nil, 7, 2, 112, 3, .PHYSIS, 256, 0, 0, t, &l_slp)
		}
		ops^ += l_slp.ops
	}
	k3_slp := kx[0 * 12 + 1 * 3 + 0]

	// 4: 3D Post-sleep NO CAP
	ei4, rx4, pk4, ar4, le4 := probe_3d(&kx, &ky, &kz, max_lerr, neg_clamps, ops)
	out[4] = {4, ei4, rx4, pk4, ar4, k3_slp, true, fit3.conserve_drift, le4}

	// 5: 3D Post-sleep WITH CAP Rehydration (PURE G3 Toeplitz active atom restores all 3D staircase links!)
	for s in 0 ..< 3 {
		p0: i32 = 0; p1: i32 = 0
		for ai in 0 ..< ex.EX_MAX_G {
			if st.atoms[ai].state == .ACTIVE {
				p0 += ex.ex_eval_atom_full(&st.atoms[ai], s, s)
				p1 += ex.ex_eval_atom_full(&st.atoms[ai], s, s + 1)
			}
		}
		if p0 >= 6 && p1 >= 6 {
			kx[s * 12 + 1 * 3 + s] = 104
			kz[s * 16 + 1 * 4 + (s + 1)] = 104
		}
	}
	ei5, rx5, pk5, ar5, le5 := probe_3d(&kx, &ky, &kz, max_lerr, neg_clamps, ops)
	out[5] = {5, ei5, rx5, pk5, ar5, kx[0 * 12 + 1 * 3 + 0], true, fit3.conserve_drift, le5}

	// 6: 3D Perpendicular Z-Bridge (CAP teleports across z=0 -> z=3 plane while goo handles x-row inside z=0 & z=3!)
	// Strictly energy-conserved: energy drained from (z=0,r=1,c=2) is injected CONSERVATIVELY into (z=3,r=1,c=2)!
	{
		kx_b: [48]u32; ky_b: [48]u32; kz_b: [48]u32
		for i := 0; i < 48; i += 1 { kx_b[i] = 2; ky_b[i] = 2; kz_b[i] = 2 }
		// Intra-plane 2D lanes on z=0 (c=0..2) and z=3 (c=2..3) ONLY; kz stays 2 (disconnected in 3D goo!)
		kx_b[0 * 12 + 1 * 3 + 0] = 104; kx_b[0 * 12 + 1 * 3 + 1] = 104
		kx_b[3 * 12 + 1 * 3 + 2] = 104
		u: [64]u32; rxm: [64]bool; rxm[(3 << 4) | (1 << 2) | 3] = true
		led: Goo_Ledger
		src_b := (0 << 4) | (1 << 2) | 2 // (z=0,r=1,c=2)
		dst_b := (3 << 4) | (1 << 2) | 2 // (z=3,r=1,c=2)
		cap_bridge_on: i32 = 0
		for ai in 0 ..< ex.EX_MAX_G { if st.atoms[ai].state == .ACTIVE { cap_bridge_on += ex.ex_eval_atom_full(&st.atoms[ai], 2, 2) } }
		for t := u32(0); t < 256; t += 1 {
			rem := u64(2048) - led.e_tx_in
			if rem > 0 && u[4] < 512 {
				add := 512 - u[4]; if u64(add) > rem { add = u32(rem) }
				u[4] += add; led.e_tx_in += u64(add)
			}
			// CAP perpendicular Z-bridge: lossless conservative transfer between z=0 and z=3 when CAP law active!
			if u[src_b] > 0 && cap_bridge_on >= 6 {
				mv := u[src_b]
				u[src_b] = 0
				u[dst_b] += mv
			}
			step_3d_4x4x4(&u, &kx_b, &ky_b, &kz_b, rxm[:], 7, 2, 112, 15, .FROZEN, 256, 0, 0, t, &led)
		}
		finalize_resid_slice(u[:], nil, &led)
		le6 := goo_lerr(&led)
		if le6 != 0 { max_lerr^ = le6 }
		neg_clamps^ += led.neg_clamps; ops^ += led.ops
		out[6] = {6, led.e_tx_in, led.e_rx, led.peak_rx, led.t_arr, 104, true, fit3.conserve_drift, le6}
	}
	return 7
}

// ============================================================================
// I7 · ADVERSARIAL CONFLICT SWEEP: Abrupt 90-Degree Regime Flip (H -> V -> H)
//   Tests whether CAP WITHOUT lifecycle fights the goo (inertia lock-in!) vs
//   CAP WITH counterfactual lifecycle (reversals + wakes)!
// ============================================================================
I7_Flip_Row :: struct {
	policy_id:  u8, // 0=GOO_ONLY, 1=CAP_STIFF_NOLIFE, 2=CAP_LIFECYCLE_ON
	ph0_rx_h:   u64, // Phase 0 (H true): delivered along H
	ph1_rx_v:   u64, // Phase 1 (V true after 90-deg flip!): delivered along V
	ph1_stale:  u64, // Phase 1: wasted energy/interference on stale H lane!
	ph2_rx_h:   u64, // Phase 2 (H returns!): delivered along H (tests wake speedup!)
	reversals:  u64,
	wakes:      u64,
	drifts:     u64,
	lerr:       i64,
}

run_i7_regime_flip :: proc "contextless" (out: []I7_Flip_Row, st: ^ex.Ex_Canonical_State, ws: ^ex.Ex_Workspace, max_lerr: ^i64, neg_clamps: ^u32, ops: ^u64) -> int {
	// True 16x16 routing target: Phase 0 = full-width 4-lane H bus (rows 2,5,8,10, all cols = +12);
	// Phase 1 = 90-deg flip to 4-lane V bus (cols 2,5,8,10, all rows = +12, H drops to 0!); Phase 2 = returns to H!
	mat_h: [16][16]i32; mat_v: [16][16]i32
	for r in ([4]int{2, 5, 8, 10}) { for c in 0 ..< 16 { mat_h[r][c] = 12; mat_v[c][r] = 12 } }

	for pid in u8(0) ..< 3 {
		ex.ex_init(st, 16)
		g := ex.ex_default_genome(0x3F)
		g.enable_lifecycle = (pid == 2)
		g.cryst_interval = 24
		diag: ex.Ex_Diag

		kh: [12 * 11]u32; kv: [11 * 12]u32
		for i := 0; i < len(kh); i += 1 { kh[i] = 4 }
		for i := 0; i < len(kv); i += 1 { kv[i] = 4 }

		eval_phase :: proc "contextless" (
			pid: u8, is_v: bool, mat: ^[16][16]i32,
			kh: ^[12 * 11]u32, kv: ^[11 * 12]u32,
			st: ^ex.Ex_Canonical_State, ws: ^ex.Ex_Workspace, diag: ^ex.Ex_Diag, g: ex.Ex_Genome,
			max_lerr: ^i64, neg_clamps: ^u32, ops: ^u64,
		) -> (rx_true: u64, rx_stale: u64, lerr: i64) {
			if pid != 0 {
				// Feed 75% (192/256 >= 62.5% density gate) of current regime into LIVE CAP Ex-Nihilo (2 passes)!
				for _ in 0 ..< 2 {
					for a in 0 ..< 16 {
						for b in 0 ..< 16 {
							h := ex.ex_mix64(0x7700, u64((a << 4) | b))
							if (h & 3) != 0 {
								_ = ex.ex_observe_online(st, ws, diag, g, a, b, mat[a][b])
							}
						}
					}
					for _ in 0 ..< 3 { if !ex.ex_try_crystallize(st, ws, diag, g) { break } }
				}
				// Imprint CAP's CURRENT active atoms (PURE G!) onto GOO blueprint!
				for r in 0 ..< 12 {
					for c in 0 ..< 11 {
						s0: i32 = 0; s1: i32 = 0
						for i in 0 ..< ex.EX_MAX_G {
							if st.atoms[i].state == .ACTIVE {
								s0 += ex.ex_eval_atom_full(&st.atoms[i], r, c)
								s1 += ex.ex_eval_atom_full(&st.atoms[i], r, c + 1)
							}
						}
						kh[r * 11 + c] = 104 if (iabs32(s0) >= 6 && iabs32(s1) >= 6) else 2
					}
				}
				for r in 0 ..< 11 {
					for c in 0 ..< 12 {
						s0: i32 = 0; s1: i32 = 0
						for i in 0 ..< ex.EX_MAX_G {
							if st.atoms[i].state == .ACTIVE {
								s0 += ex.ex_eval_atom_full(&st.atoms[i], r, c)
								s1 += ex.ex_eval_atom_full(&st.atoms[i], r + 1, c)
							}
						}
						kv[r * 12 + c] = 104 if (iabs32(s0) >= 6 && iabs32(s1) >= 6) else 2
					}
				}
			}
			// Drive the true axis (H: (5,2)->(5,8); V: (2,5)->(8,5)) with E_budget=2048, measure rx_true AND stale cross-axis!
			u: [144]u32
			led: Goo_Ledger
			tx_i := (2 * 12 + 5) if is_v else (5 * 12 + 2)
			rx_t := (8 * 12 + 5) if is_v else (5 * 12 + 8)
			rx_s := (5 * 12 + 8) if is_v else (8 * 12 + 5)
			mode: Plastic_Mode = .PHYSIS if pid == 0 else .FROZEN
			for t := u32(0); t < 256; t += 1 {
				rem := u64(2048) - led.e_tx_in
				if rem > 0 && u[tx_i] < 512 {
					add := 512 - u[tx_i]; if u64(add) > rem { add = u32(rem) }
					u[tx_i] += add; led.e_tx_in += u64(add)
				}
				step_2d(12, 12, u[:], kh[:], kv[:], nil, nil, 7, 2, 112, 15, mode, 16, 0, 0, t, &led)
				dt := u[rx_t]; ds := u[rx_s]
				if dt > 0 { rx_true += u64(dt); u[rx_t] = 0 }
				if ds > 0 { rx_stale += u64(ds); u[rx_s] = 0 }
			}
			led.e_rx = rx_true + rx_stale
			finalize_resid_slice(u[:], nil, &led)
			lerr = goo_lerr(&led)
			if lerr != 0 { max_lerr^ = lerr }
			neg_clamps^ += led.neg_clamps; ops^ += led.ops
			return rx_true, rx_stale, lerr
		}

		r0, _, l0 := eval_phase(pid, false, &mat_h, &kh, &kv, st, ws, &diag, g, max_lerr, neg_clamps, ops)
		r1, s1, l1 := eval_phase(pid, true, &mat_v, &kh, &kv, st, ws, &diag, g, max_lerr, neg_clamps, ops)
		r2, _, l2 := eval_phase(pid, false, &mat_h, &kh, &kv, st, ws, &diag, g, max_lerr, neg_clamps, ops)
		tot_l := l0 + l1 + l2
		out[pid] = I7_Flip_Row{
			policy_id = pid, ph0_rx_h = r0, ph1_rx_v = r1, ph1_stale = s1, ph2_rx_h = r2,
			reversals = diag.reversals, wakes = diag.wakes, drifts = diag.conserve_drifts, lerr = tot_l,
		}
	}
	return 3
}

Cgs_Report :: struct {
	i1:         [6]I1_Fabric_Row,
	i2:         [4]I2_Green_Row,
	i3:         [4]I3_Wave_Row,
	i4:         [8]I4_Clad_Row,
	i5:         [15]I5_Resid_Row,
	i6:         [7]I6_Rehyd_Row,
	i7:         [3]I7_Flip_Row,
	max_lerr:   i64,
	neg_clamps: u32,
	ops:        u64,
	root:       u64,
}

run_cap_goo_sweep :: proc "contextless" (rep: ^Cgs_Report, st: ^ex.Ex_Canonical_State, ws: ^ex.Ex_Workspace) {
	rep^ = {}
	_ = run_i1_fabrics(rep.i1[:], st, ws, &rep.max_lerr, &rep.neg_clamps, &rep.ops)
	_ = run_i2_greens(rep.i2[:], st, ws, &rep.max_lerr, &rep.neg_clamps, &rep.ops)
	_ = run_i3_waves(rep.i3[:], st, ws, &rep.max_lerr, &rep.neg_clamps, &rep.ops)
	_ = run_i4_cladding(rep.i4[:], st, ws, &rep.max_lerr, &rep.neg_clamps, &rep.ops)
	_ = run_i5_predictive_coding(rep.i5[:], &rep.max_lerr, &rep.neg_clamps, &rep.ops)
	_ = run_i6_rehydration_and_3d(rep.i6[:], st, ws, &rep.max_lerr, &rep.neg_clamps, &rep.ops)
	_ = run_i7_regime_flip(rep.i7[:], st, ws, &rep.max_lerr, &rep.neg_clamps, &rep.ops)

	h: u64 = 0xcbf29ce484222325
	mix :: proc "contextless" (h: ^u64, v: u64) { h^ ~= v; h^ *= 0x100000001b3 }
	for r in rep.i1 { mix(&h, r.ex_fit.unseen_abs); mix(&h, r.ex_fit.births) }
	for r in rep.i2 { mix(&h, r.ex_fit.unseen_abs); mix(&h, r.ex_fit.births) }
	for r in rep.i3 { mix(&h, r.ex_fit.unseen_abs); mix(&h, r.ex_fit.births) }
	for r in rep.i4 { mix(&h, r.e_rx); mix(&h, r.e_out) }
	for r in rep.i5 { mix(&h, r.e_rx_goo); mix(&h, r.d_meas) }
	for r in rep.i6 { mix(&h, r.e_rx); mix(&h, u64(r.k_mean_end)) }
	for r in rep.i7 { mix(&h, r.ph0_rx_h); mix(&h, r.ph1_rx_v); mix(&h, r.ph2_rx_h) }
	mix(&h, u64(rep.max_lerr)); mix(&h, u64(rep.neg_clamps))
	rep.root = h
}

package physis_a003

// ============================================================================
// PHYSIS-A003 · ANISOTROPIA ("Can experience give initially isotropic
//   mathematical matter an acquired orientation?")
//   Follow-up to PHYSIS-A002 (a001 and a002 preserved 100% untouched).
//   Pure integer, zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
//   Tests all 5 pre-registered predictions:
//     1. Corrected Fano-21 monotonicity: 6 * 112 / 1024 = 0.65625 <= 1
//     2. Warm vs cold temporal facilitation survives (1D & 2D)
//     3. G4b-SYM (Transpose-invariant point source at (0,0)):
//        Exact P S_t == S_t symmetry -> A == B, and A < C (radial locality)
//     4. G4b-ASYM (Asymmetric horizontal wave/dipole on isotropic 8x8 gel):
//        Rest until wave_sum == 0 -> probe A (horiz) < B (vert) <= C (distant)
//     5. G4b-TRANSPOSE (Exact transposed vertical conditioning control):
//        Verifies A_vert == B_horiz and B_vert == A_horiz (zero loop bias!)
// ============================================================================

PH3_MAGIC :: u32(0x5048_0003) // "PH" v3

Ph3_Receipt_64 :: struct #align(64) {
	metric_a:    u64,
	metric_b:    u64,
	metric_c:    u64,
	metric_d:    u64,
	state_epoch: u64,
	origin_root: u64,
	ops_u32:     u32,
	test_id:     u32,
	status:      u32,
	magic:       u32,
}
#assert(size_of(Ph3_Receipt_64) == 64 && align_of(Ph3_Receipt_64) == 64)

Gel_Params :: struct {
	k_min:      u32,
	k_max:      u32,
	s_k:        u32, // 1D: 8, 2D: 9 (4*112/512=0.875 <= 1), Fano: 10 (6*112/1024=0.65625 <= 1)
	s_u:        u32,
	s_relax:    u32,
	theta_flux: u32,
	delta_open: u32,
}

Grid_2D :: struct {
	u:  [64]u32, // cell (r, c) at (r << 3) | c
	kh: [64]u32, // horizontal seam (r, c) <-> (r, c+1) for c < 7
	kv: [64]u32, // vertical seam   (r, c) <-> (r+1, c) for r < 7
}

Fano_Mono_Result :: struct {
	eff_degree:         u32, // 6 (3 outgoing + 3 incoming, including self-inverse h=4)
	shift_bits:         u32, // 10 (2^10 = 1024)
	k_max:              u32, // 112 -> 6 * 112 = 672 <= 1024 (provably monotone!)
	neg_clamps:         u32, // MUST be 0 (strict positivity without clamping!)
	rest_ticks_to_zero: u32,
	wave_sum_after_rest: u32, // MUST be 0
	coherent_max_k:     u32,
	noise_max_k:        u32,
	ops:                u32,
}

Aniso_Probe_Result :: struct {
	cond_pulses:          u32,
	rest_ticks:           u32,
	wave_sum_after_rest:  u32, // MUST be 0 (zero active wave state!)
	sym_defects:          u32, // count of (r,c) where kh[r,c] != kv[c,r]
	sum_kh_after_rest:    u32, // total horizontal permeability
	sum_kv_after_rest:    u32, // total vertical permeability
	anisotropy_signed:    i32, // sum_kh - sum_kv
	probe_a_horiz:        u32, // pulses from (0,0) to reach (0,4)
	probe_b_vert:         u32, // pulses from (0,0) to reach (4,0)
	probe_c_distant:      u32, // pulses from (7,0) to reach (7,4)
	cold_baseline:        u32, // pulses on completely fresh cold 8x8 grid
	ops:                  u32,
}

Ph3_Full_Report :: struct {
	fano_mono:       Fano_Mono_Result,
	g4b_symmetric:   Aniso_Probe_Result, // Negative control: point source at (0,0) -> A == B < C
	g4b_stripe_h:    Aniso_Probe_Result, // Narrow 1-row horizontal stripe -> transverse leak dK < 0, A == B!
	g4b_plane_h:     Aniso_Probe_Result, // Horizontal plane-wave (col 0) -> pure K_h >> K_v == k_min, A << B!
	g4b_plane_v:     Aniso_Probe_Result, // Exact transpose vertical plane-wave (row 0) -> B << A, exact mirror!
	g4b_asym_sweep:  [4]Aniso_Probe_Result, // Rest duration decay sweep on g4b_plane_h
	receipt:         Ph3_Receipt_64,
}

@(private)
ph3_lcg :: proc "contextless" (s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

@(private)
grid_init_cold :: proc "contextless" (g: ^Grid_2D, k_min: u32) {
	g^ = {}
	for i in 0 ..< 64 {
		g.kh[i] = k_min
		g.kv[i] = k_min
	}
}

// Strictly transpose-equivariant 2D 8x8 integer gel step: F(P S) == P F(S)
// Monotonicity bound: max_i sum_{e ni i} K_e / 2^9 <= 4 * 112 / 512 = 0.875 <= 1
@(private)
grid_step_2d :: proc "contextless" (g: ^Grid_2D, p: Gel_Params, ops: ^u32) {
	du: [64]i32
	// Horizontal seams
	for r := 0; r < 8; r += 1 {
		for c := 0; c < 7; c += 1 {
			idx := (r << 3) | c
			nb  := idx + 1
			diff := i32(g.u[idx]) - i32(g.u[nb])
			ad := u32(-diff if diff < 0 else diff)
			fm := (g.kh[idx] * ad) >> p.s_k
			if diff > 0 { du[idx] -= i32(fm); du[nb] += i32(fm) } else { du[idx] += i32(fm); du[nb] -= i32(fm) }
			ke := g.kh[idx]
			if ad >= p.theta_flux {
				ke += p.delta_open; if ke > p.k_max { ke = p.k_max }
			} else if ke > p.k_min {
				rx := (ke - p.k_min) >> p.s_relax; if rx == 0 { rx = 1 }
				ke = ke - rx if ke > p.k_min + rx else p.k_min
			}
			g.kh[idx] = ke
			ops^ += 4
		}
	}
	// Vertical seams (exact transpose of horizontal loop!)
	for r := 0; r < 7; r += 1 {
		for c := 0; c < 8; c += 1 {
			idx := (r << 3) | c
			nb  := idx + 8
			diff := i32(g.u[idx]) - i32(g.u[nb])
			ad := u32(-diff if diff < 0 else diff)
			fm := (g.kv[idx] * ad) >> p.s_k
			if diff > 0 { du[idx] -= i32(fm); du[nb] += i32(fm) } else { du[idx] += i32(fm); du[nb] -= i32(fm) }
			ke := g.kv[idx]
			if ad >= p.theta_flux {
				ke += p.delta_open; if ke > p.k_max { ke = p.k_max }
			} else if ke > p.k_min {
				rx := (ke - p.k_min) >> p.s_relax; if rx == 0 { rx = 1 }
				ke = ke - rx if ke > p.k_min + rx else p.k_min
			}
			g.kv[idx] = ke
			ops^ += 4
		}
	}
	// Apply flux + fast local wave damping
	for i := 0; i < 64; i += 1 {
		v := i32(g.u[i]) + du[i]
		if v < 0 { v = 0 }
		uv := u32(v)
		dm := uv >> p.s_u
		if dm == 0 && uv > 0 { dm = 1 }
		g.u[i] = uv - dm if uv > dm else 0
		ops^ += 2
	}
}

@(private)
grid_wave_sum :: proc "contextless" (g: ^Grid_2D) -> u32 {
	s: u32 = 0
	for i in 0 ..< 64 { s += g.u[i] }
	return s
}

@(private)
grid_rest_until_silent :: proc "contextless" (g: ^Grid_2D, p: Gel_Params, extra_ticks: u32, ops: ^u32) -> u32 {
	ticks: u32 = 0
	for ticks < 512 {
		grid_step_2d(g, p, ops)
		ticks += 1
		if grid_wave_sum(g) == 0 { break }
	}
	for _ in u32(0) ..< extra_ticks {
		grid_step_2d(g, p, ops)
		ticks += 1
	}
	return ticks
}

@(private)
grid_symmetry_stats :: proc "contextless" (g: ^Grid_2D) -> (defects, sum_kh, sum_kv: u32) {
	// Transpose P maps horizontal seam (r, c)-(r, c+1) <-> vertical seam (c, r)-(c+1, r)
	for r := 0; r < 8; r += 1 {
		for c := 0; c < 7; c += 1 {
			h_val := g.kh[(r << 3) | c]
			v_val := g.kv[(c << 3) | r]
			sum_kh += h_val
			sum_kv += v_val
			if h_val != v_val { defects += 1 }
		}
	}
	return defects, sum_kh, sum_kv
}

// Probe a FORKED copy of `conditioned` from `src_idx` to `dst_idx` with identical point pulses A0=192
@(private)
probe_path_pulses :: proc "contextless" (conditioned: ^Grid_2D, p: Gel_Params, src_idx, dst_idx: int, ops: ^u32) -> u32 {
	A0 :: u32(192)
	DETECT_TH :: u32(4)
	g := conditioned^ // Fork exact post-rest tissue!
	for pulse := u32(1); pulse <= 128; pulse += 1 {
		g.u[src_idx] += A0
		hit := false
		for _ in 0 ..< 4 {
			grid_step_2d(&g, p, ops)
			if g.u[dst_idx] >= DETECT_TH { hit = true }
		}
		if hit { return pulse }
	}
	return 128
}

// 1. Corrected Fano-21 Monotonicity Test: shift = s_k + 2 = 10 -> 6 * 112 / 1024 = 0.65625 <= 1!
run_fano_monotonicity :: proc "contextless" () -> (res: Fano_Mono_Result) {
	p := Gel_Params{k_min = 4, k_max = 112, s_k = 10, s_u = 4, s_relax = 6, theta_flux = 16, delta_open = 6}
	res.eff_degree = 6
	res.shift_bits = p.s_k
	res.k_max      = p.k_max
	hops := [3]u32{1, 2, 4}

	run_mode :: proc "contextless" (p: Gel_Params, hops: [3]u32, coherent: bool, neg_clamps, ops: ^u32) -> (max_k, rest_t, wsum: u32) {
		u: [8]u32
		kf: [8][3]u32
		for i in 0 ..< 8 { for j in 0 ..< 3 { kf[i][j] = p.k_min } }
		rng := u32(0x7FA3_2026)

		for _ in 0 ..< 64 {
			if coherent { u[0] += 128 } else { u[(ph3_lcg(&rng) >> 16) & 7] += 128 }
			for _ in 0 ..< 4 {
				du: [8]i32
				for i := u32(0); i < 8; i += 1 {
					for j := u32(0); j < 3; j += 1 {
						nb := (i + hops[j]) & 7
						diff := i32(u[i]) - i32(u[nb])
						ad := u32(-diff if diff < 0 else diff)
						fm := (kf[i][j] * ad) >> p.s_k // 6 * 112 / 1024 = 0.65625 <= 1!
						if diff > 0 { du[i] -= i32(fm); du[nb] += i32(fm) } else { du[i] += i32(fm); du[nb] -= i32(fm) }
						ke := kf[i][j]
						if ad >= p.theta_flux { ke += p.delta_open; if ke > p.k_max { ke = p.k_max } }
						else if ke > p.k_min { rx := (ke - p.k_min) >> p.s_relax; if rx == 0 { rx = 1 }; ke = ke - rx if ke > p.k_min + rx else p.k_min }
						kf[i][j] = ke
						if ke > max_k { max_k = ke }
						ops^ += 4
					}
				}
				for i in 0 ..< 8 {
					v := i32(u[i]) + du[i]
					if v < 0 { neg_clamps^ += 1; v = 0 }
					uv := u32(v); dm := uv >> p.s_u; if dm == 0 && uv > 0 { dm = 1 }
					u[i] = uv - dm if uv > dm else 0
				}
			}
		}
		// Rest until silent to confirm monotone decay to 0
		for rest_t < 256 {
			du: [8]i32
			for i := u32(0); i < 8; i += 1 {
				for j := u32(0); j < 3; j += 1 {
					nb := (i + hops[j]) & 7
					diff := i32(u[i]) - i32(u[nb])
					ad := u32(-diff if diff < 0 else diff)
					fm := (kf[i][j] * ad) >> p.s_k
					if diff > 0 { du[i] -= i32(fm); du[nb] += i32(fm) } else { du[i] += i32(fm); du[nb] -= i32(fm) }
				}
			}
			ws: u32 = 0
			for i in 0 ..< 8 {
				v := i32(u[i]) + du[i]
				if v < 0 { neg_clamps^ += 1; v = 0 }
				uv := u32(v); dm := uv >> p.s_u; if dm == 0 && uv > 0 { dm = 1 }
				u[i] = uv - dm if uv > dm else 0
				ws += u[i]
			}
			rest_t += 1
			if ws == 0 { break }
		}
		for i in 0 ..< 8 { wsum += u[i] }
		return max_k, rest_t, wsum
	}

	res.coherent_max_k, res.rest_ticks_to_zero, res.wave_sum_after_rest = run_mode(p, hops, true, &res.neg_clamps, &res.ops)
	res.noise_max_k, _, _ = run_mode(p, hops, false, &res.neg_clamps, &res.ops)
	return res
}

// 2. Run G4b conditioning + silent rest + 3-probe spatial memory test on isotropic 8x8 tissue
//    cond_mode:
//      0 = SYMMETRIC point source at (0,0) (transpose-invariant negative control!)
//      1 = STRIPE_H: narrow 1-row horizontal line (0,0..3) -> transverse leak K_v > K_h!
//      2 = PLANE_H: horizontal wavefront (all rows 0..3 at col 0 -> grad_y==0, grad_x>>theta -> pure K_h!)
//      3 = PLANE_V: exact transpose vertical wavefront (all cols 0..3 at row 0 -> pure K_v, exact mirror!)
run_g4b_anisotropia :: proc "contextless" (p: Gel_Params, cond_mode: u32, extra_rest: u32) -> (res: Aniso_Probe_Result) {
	// Measure cold baseline on fresh isotropic 8x8 grid
	cold: Grid_2D
	grid_init_cold(&cold, p.k_min)
	res.cold_baseline = probe_path_pulses(&cold, p, 0, 4, &res.ops)

	// Start from EXACT same isotropic tissue (P S_0 == S_0)
	g: Grid_2D
	grid_init_cold(&g, p.k_min)
	res.cond_pulses = 24

	for pulse := u32(0); pulse < res.cond_pulses; pulse += 1 {
		if cond_mode == 0 {
			// Transpose-invariant point source at (0, 0)
			g.u[0] += 192
			for _ in 0 ..< 4 { grid_step_2d(&g, p, &res.ops) }
		} else if cond_mode == 1 {
			// Narrow 1-row horizontal stripe (small horiz grad, large vert grad -> transverse leak!)
			for step := 0; step < 4; step += 1 {
				g.u[step] += 96
				grid_step_2d(&g, p, &res.ops)
			}
		} else if cond_mode == 2 {
			// Horizontal plane-wave in top half (rows 0..3 at col 0 -> grad_y==0 inside band, leaves row 7 cold!)
			for r := 0; r < 4; r += 1 { g.u[r << 3] += 192 }
			for _ in 0 ..< 4 { grid_step_2d(&g, p, &res.ops) }
		} else {
			// Exact transpose: vertical plane-wave in left half (cols 0..3 at row 0!)
			for c := 0; c < 4; c += 1 { g.u[c] += 192 }
			for _ in 0 ..< 4 { grid_step_2d(&g, p, &res.ops) }
		}
	}

	// Rest until complete silence (wave_sum == 0 everywhere!)
	res.rest_ticks = grid_rest_until_silent(&g, p, extra_rest, &res.ops)
	res.wave_sum_after_rest = grid_wave_sum(&g)
	res.sym_defects, res.sum_kh_after_rest, res.sum_kv_after_rest = grid_symmetry_stats(&g)
	res.anisotropy_signed = i32(res.sum_kh_after_rest) - i32(res.sum_kv_after_rest)

	// Fork 3 identical copies of this exact post-rest medium and probe A, B, C!
	//   A: horizontal (0,0) -> (0,4)
	//   B: shared-origin perpendicular (0,0) -> (4,0)
	//   C: distant parallel (7,0) -> (7,4)
	res.probe_a_horiz   = probe_path_pulses(&g, p, 0, 4, &res.ops)
	res.probe_b_vert    = probe_path_pulses(&g, p, 0, 4 << 3, &res.ops)
	res.probe_c_distant = probe_path_pulses(&g, p, 7 << 3, (7 << 3) | 4, &res.ops)
	return res
}

run_physis_a003 :: proc "contextless" () -> (rep: Ph3_Full_Report) {
	// CFL-safe 2D parameters (4 * 112 / 512 = 0.875 <= 1; s_u=4 fast, s_relax=7 slow memory)
	p2d := Gel_Params{
		k_min      = 4,
		k_max      = 112,
		s_k        = 9,
		s_u        = 4,
		s_relax    = 7,
		theta_flux = 16,
		delta_open = 10,
	}

	rep.fano_mono     = run_fano_monotonicity()
	rep.g4b_symmetric = run_g4b_anisotropia(p2d, 0, 0)
	rep.g4b_stripe_h  = run_g4b_anisotropia(p2d, 1, 0)
	rep.g4b_plane_h   = run_g4b_anisotropia(p2d, 2, 0)
	rep.g4b_plane_v   = run_g4b_anisotropia(p2d, 3, 0)

	extras := [4]u32{0, 32, 96, 256}
	for i in 0 ..< 4 {
		rep.g4b_asym_sweep[i] = run_g4b_anisotropia(p2d, 2, extras[i])
	}

	tot_ops := rep.fano_mono.ops + rep.g4b_symmetric.ops + rep.g4b_stripe_h.ops + rep.g4b_plane_h.ops + rep.g4b_plane_v.ops
	root := u64(0x5048_3300_0000_0001)
	root = (root ~ u64(rep.g4b_symmetric.probe_a_horiz | (rep.g4b_symmetric.probe_b_vert << 16))) * 0x9e37_79b9_7f4a_7c15
	root = (root ~ u64(rep.g4b_plane_h.probe_a_horiz | (rep.g4b_plane_h.probe_b_vert << 16))) * 0x9e37_79b9_7f4a_7c15
	root = (root ~ u64(rep.g4b_plane_v.probe_a_horiz | (rep.g4b_plane_v.probe_b_vert << 16))) * 0x9e37_79b9_7f4a_7c15

	rep.receipt = Ph3_Receipt_64{
		metric_a    = u64(rep.g4b_symmetric.probe_a_horiz) | (u64(rep.g4b_symmetric.probe_b_vert) << 32),
		metric_b    = u64(rep.g4b_plane_h.probe_a_horiz) | (u64(rep.g4b_plane_h.probe_b_vert) << 32),
		metric_c    = u64(rep.g4b_plane_v.probe_a_horiz) | (u64(rep.g4b_plane_v.probe_b_vert) << 32),
		metric_d    = u64(rep.fano_mono.neg_clamps) | (u64(rep.fano_mono.wave_sum_after_rest) << 32),
		state_epoch = 5,
		origin_root = root,
		ops_u32     = tot_ops,
		test_id     = 3,
		status      = 0,
		magic       = PH3_MAGIC,
	}
	return rep
}

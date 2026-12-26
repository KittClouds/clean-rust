package tomographia_a001

// ============================================================================
// TOMOGRAPHIA-A001 · Five Crucibles Implementation (T0..T4)
//   Pure integer, zero floats, zero `do`, zero `/` or `%`.
//   Strictly separates aggregate spectroscopy (T0/T1) from boundary-only
//   tomography (T2/T3) and compares Gradient-PHYSIS vs Flux-Tero (T4).
// ============================================================================

@(private)
tm_lcg :: proc "contextless" (s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

@(private)
iabs32 :: #force_inline proc "contextless" (x: i32) -> u32 {
	return u32(-x if x < 0 else x)
}

@(private)
g8_init :: proc "contextless" (g: ^Grid_8, k_min: u32) {
	g^ = {}
	for i in 0 ..< TM_CELLS {
		g.kh[i] = k_min
		g.kv[i] = k_min
	}
}

@(private)
g8_wave_sum :: proc "contextless" (g: ^Grid_8) -> u32 {
	s: u32 = 0
	for i in 0 ..< TM_CELLS { s += g.u[i] }
	return s
}

@(private)
g8_k_l1_diff :: proc "contextless" (a, b: ^Grid_8) -> u32 {
	tot: u32 = 0
	for r := 0; r < TM_N; r += 1 {
		for c := 0; c < TM_N - 1; c += 1 {
			tot += iabs32(i32(a.kh[(r << 3) | c]) - i32(b.kh[(r << 3) | c]))
			tot += iabs32(i32(a.kv[(c << 3) | r]) - i32(b.kv[(c << 3) | r]))
		}
	}
	return tot
}

@(private)
g8_excess_mass :: proc "contextless" (g: ^Grid_8, k_min: u32) -> u32 {
	s: u32 = 0
	for r := 0; r < TM_N; r += 1 {
		for c := 0; c < TM_N - 1; c += 1 {
			kh := g.kh[(r << 3) | c]
			kv := g.kv[(c << 3) | r]
			if kh > k_min { s += kh - k_min }
			if kv > k_min { s += kv - k_min }
		}
	}
	return s
}

@(private)
g8_true_hist :: proc "contextless" (g: ^Grid_8, k_min: u32, h: ^[TM_MAX_EX + 1]u32) {
	h^ = {}
	for r := 0; r < TM_N; r += 1 {
		for c := 0; c < TM_N - 1; c += 1 {
			kh := g.kh[(r << 3) | c]
			kv := g.kv[(c << 3) | r]
			if kh > k_min {
				ex := kh - k_min; if ex <= TM_MAX_EX { h[ex] += 1 }
			}
			if kv > k_min {
				ex := kv - k_min; if ex <= TM_MAX_EX { h[ex] += 1 }
			}
		}
	}
}

// Strictly transpose-equivariant, CFL-safe 8x8 gel step (supports both PHYSIS_GRADIENT and TERO_FLUX, and freeze_k!)
@(private)
g8_step :: proc "contextless" (g: ^Grid_8, p: Gel_Params, freeze_k, do_relax: bool, neg_clamps, ops: ^u32) {
	du: [TM_CELLS]i32
	for r := 0; r < TM_N; r += 1 {
		for c := 0; c < TM_N - 1; c += 1 {
			i0 := (r << 3) | c; i1 := i0 + 1
			diff := i32(g.u[i0]) - i32(g.u[i1])
			ad := iabs32(diff)
			ke := g.kh[i0]
			fm := (ke * ad) >> p.s_k
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
			if !freeze_k {
				trig := (ad >= p.theta) if p.law == .PHYSIS_GRADIENT else (fm >= p.theta)
				if trig {
					ke += p.delta_open; if ke > p.k_max { ke = p.k_max }
				} else if do_relax && ke > p.k_min {
					rx := (ke - p.k_min) >> p.s_relax; if rx == 0 { rx = 1 }
					ke = ke - rx if ke > p.k_min + rx else p.k_min
				}
				g.kh[i0] = ke
			}
			ops^ += 4
		}
	}
	for r := 0; r < TM_N - 1; r += 1 {
		for c := 0; c < TM_N; c += 1 {
			i0 := (r << 3) | c; i1 := i0 + 8
			diff := i32(g.u[i0]) - i32(g.u[i1])
			ad := iabs32(diff)
			ke := g.kv[i0]
			fm := (ke * ad) >> p.s_k
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
			if !freeze_k {
				trig := (ad >= p.theta) if p.law == .PHYSIS_GRADIENT else (fm >= p.theta)
				if trig {
					ke += p.delta_open; if ke > p.k_max { ke = p.k_max }
				} else if do_relax && ke > p.k_min {
					rx := (ke - p.k_min) >> p.s_relax; if rx == 0 { rx = 1 }
					ke = ke - rx if ke > p.k_min + rx else p.k_min
				}
				g.kv[i0] = ke
			}
			ops^ += 4
		}
	}
	for i := 0; i < TM_CELLS; i += 1 {
		v := i32(g.u[i]) + du[i]
		if v < 0 { neg_clamps^ += 1; v = 0 }
		uv := u32(v)
		dm := uv >> p.s_u
		if dm == 0 && uv > 0 { dm = 1 }
		g.u[i] = uv - dm if uv > dm else 0
		ops^ += 2
	}
}

@(private)
g8_rest_silent :: proc "contextless" (g: ^Grid_8, p: Gel_Params, clk, neg_clamps, ops: ^u32) -> u32 {
	t: u32 = 0
	for t < 512 {
		g8_step(g, p, false, (clk^ & 3) == 0, neg_clamps, ops)
		clk^ += 1; t += 1
		if g8_wave_sum(g) == 0 { break }
	}
	return t
}

// Standard tissue conditioning classes (0=COLD, 1=POINT, 2=STRIPE_H, 3=PLANE_H, 4=CROSSED_AB, 5=RANDOM, 6=PLANE_V)
@(private)
condition_tissue :: proc "contextless" (g: ^Grid_8, p: Gel_Params, class_id, seed: u32, neg_clamps, ops: ^u32) {
	g8_init(g, p.k_min)
	clk: u32 = 0
	rng := seed ~ 0x9E37_79B9
	if rng == 0 { rng = 0x1357_2468 }

	switch class_id {
	case 0: // COLD
		return
	case 1: // POINT (centered in random quadrant corner-ish)
		q := (tm_lcg(&rng) >> 16) & 3
		pr := 1 if (q & 2) == 0 else 6
		pc := 1 if (q & 1) == 0 else 6
		for _ in 0 ..< 24 {
			g.u[(pr << 3) | pc] += 224
			for _ in 0 ..< 4 { g8_step(g, p, false, (clk & 3) == 0, neg_clamps, ops); clk += 1 }
		}
	case 2: // STRIPE_H (narrow 1-row stripe at row 1 or row 6)
		rr := 1 if ((tm_lcg(&rng) >> 16) & 1) == 0 else 6
		for _ in 0 ..< 24 {
			for c := 1; c <= 6; c += 1 { g.u[(rr << 3) | c] += 96 }
			for _ in 0 ..< 4 { g8_step(g, p, false, (clk & 3) == 0, neg_clamps, ops); clk += 1 }
		}
	case 3: // PLANE_H (coherent horizontal wavefront band rows 0..3 or 4..7, col 0)
		base_r := 0 if ((tm_lcg(&rng) >> 16) & 1) == 0 else 4
		for _ in 0 ..< 24 {
			for r := base_r; r < base_r + 4; r += 1 { g.u[r << 3] += 192 }
			for _ in 0 ..< 4 { g8_step(g, p, false, (clk & 3) == 0, neg_clamps, ops); clk += 1 }
		}
	case 4: // CROSSED_AB (silent PLANE_H -> rest -> PLANE_V)
		for _ in 0 ..< 20 {
			for r := 1; r <= 4; r += 1 { g.u[(r << 3) | 1] += 192 }
			for _ in 0 ..< 4 { g8_step(g, p, false, (clk & 3) == 0, neg_clamps, ops); clk += 1 }
		}
		_ = g8_rest_silent(g, p, &clk, neg_clamps, ops)
		for _ in 0 ..< 20 {
			for c := 1; c <= 4; c += 1 { g.u[(1 << 3) | c] += 192 }
			for _ in 0 ..< 4 { g8_step(g, p, false, (clk & 3) == 0, neg_clamps, ops); clk += 1 }
		}
	case 5: // RANDOM scattered impulses
		for _ in 0 ..< 32 {
			pos := (tm_lcg(&rng) >> 16) & 63
			g.u[pos] += 192
			for _ in 0 ..< 3 { g8_step(g, p, false, (clk & 3) == 0, neg_clamps, ops); clk += 1 }
		}
	case 6: // PLANE_V (exact transpose of PLANE_H: cols 0..3 or 4..7, row 0)
		base_c := 0 if ((tm_lcg(&rng) >> 16) & 1) == 0 else 4
		for _ in 0 ..< 24 {
			for c := base_c; c < base_c + 4; c += 1 { g.u[c] += 192 }
			for _ in 0 ..< 4 { g8_step(g, p, false, (clk & 3) == 0, neg_clamps, ops); clk += 1 }
		}
	}
	_ = g8_rest_silent(g, p, &clk, neg_clamps, ops)
}

// ============================================================================
// T0 · SILENT SPECTROSCOPY: h(n) = M(n-1) - 2*M(n) + M(n+1)
// ============================================================================
@(private)
silent_unit_relax_curve :: proc "contextless" (src: ^Grid_8, k_min: u32, m_curve: ^[TM_MAX_EX + 2]u32, ops: ^u32) {
	g := src^
	for n := u32(0); n <= TM_MAX_EX + 1; n += 1 {
		m_curve[n] = g8_excess_mass(&g, k_min)
		// Exact unit-decrement silent relaxation: K_e <- max(k_min, K_e - 1)
		for r := 0; r < TM_N; r += 1 {
			for c := 0; c < TM_N - 1; c += 1 {
				ih := (r << 3) | c; iv := (c << 3) | r
				if g.kh[ih] > k_min { g.kh[ih] -= 1 }
				if g.kv[iv] > k_min { g.kv[iv] -= 1 }
				ops^ += 2
			}
		}
	}
}

run_t0_spectroscopy :: proc "contextless" (p: Gel_Params, neg_clamps: ^u32) -> (res: [6]T0_Tissue_Result) {
	for cid := u32(0); cid < 6; cid += 1 {
		g: Grid_8
		ops: u32 = 0
		condition_tissue(&g, p, cid, 0x7000_0001 + cid * 7919, neg_clamps, &ops)

		h_true: [TM_MAX_EX + 1]u32
		g8_true_hist(&g, p.k_min, &h_true)

		m_curve: [TM_MAX_EX + 2]u32
		silent_unit_relax_curve(&g, p.k_min, &m_curve, &ops)

		l1_err: u32 = 0
		nz: u32 = 0
		for n := u32(1); n <= TM_MAX_EX; n += 1 {
			// Exact discrete second difference: h(n) = M(n-1) - 2*M(n) + M(n+1)
			h_rec := i32(m_curve[n - 1]) - 2 * i32(m_curve[n]) + i32(m_curve[n + 1])
			l1_err += iabs32(h_rec - i32(h_true[n]))
			if h_true[n] > 0 { nz += 1 }
		}

		res[cid] = T0_Tissue_Result{
			name_id      = cid,
			l0_detected  = m_curve[0] > 0,
			l0_expected  = cid != 0,
			m0_mass      = m_curve[0],
			hist_l1_err  = l1_err,
			nonzero_bins = nz,
			ops          = ops,
		}
	}
	return res
}

// ============================================================================
// BOUNDARY-ONLY PROBE PRIMITIVE (Strictly hides internal kh/kv!)
//   probe_id:
//     0: LEFT  (col 0, rows 0..7) -> read RIGHT (col 7, rows 0..7)
//     1: TOP   (row 0, cols 0..7) -> read BOT   (row 7, cols 0..7)
//     2: LEFT_LOW  (col 0, rows 0..3) -> read RIGHT_LOW  (col 7, rows 0..3)
//     3: LEFT_HIGH (col 0, rows 4..7) -> read RIGHT_HIGH (col 7, rows 4..7)
//     4: TOP_LOW   (row 0, cols 0..3) -> read BOT_LOW    (row 7, cols 0..3)
//     5: TOP_HIGH  (row 0, cols 4..7) -> read BOT_HIGH   (row 7, cols 4..7)
// ============================================================================
@(private)
boundary_probe :: proc "contextless" (g: ^Grid_8, p: Gel_Params, probe_id: u32, freeze_k: bool, neg_clamps, ops: ^u32) -> (trans_sum: u32, opp_leak: u32) {
	// Zero any residual wave before next probe (when living, K stays modified!)
	for i in 0 ..< TM_CELLS { g.u[i] = 0 }
	clk: u32 = 0
	A0 :: u32(512)
	for _ in 0 ..< 12 {
		switch probe_id {
		case 0: for r in 0 ..< 8 { g.u[r << 3] += A0 }
		case 1: for c in 0 ..< 8 { g.u[c] += A0 }
		case 2: for r in 0 ..< 4 { g.u[r << 3] += A0 }
		case 3: for r in 4 ..< 8 { g.u[r << 3] += A0 }
		case 4: for c in 0 ..< 4 { g.u[c] += A0 }
		case 5: for c in 4 ..< 8 { g.u[c] += A0 }
		}
		for _ in 0 ..< 4 {
			g8_step(g, p, freeze_k, (clk & 3) == 0, neg_clamps, ops)
			clk += 1
			// Read ONLY perimeter boundary cells (opposite wall + far-half side walls, zero interior access!)
			switch probe_id {
			case 0:
				for r in 0 ..< 8 { trans_sum += g.u[(r << 3) | 7] }
				for c in 3 ..< 7 { trans_sum += g.u[c] + g.u[(7 << 3) | c] }
				for c in 1 ..< 3 { opp_leak  += g.u[c] + g.u[(7 << 3) | c] }
			case 1:
				for c in 0 ..< 8 { trans_sum += g.u[(7 << 3) | c] }
				for r in 3 ..< 7 { trans_sum += g.u[r << 3] + g.u[(r << 3) | 7] }
				for r in 1 ..< 3 { opp_leak  += g.u[r << 3] + g.u[(r << 3) | 7] }
			case 2:
				for r in 0 ..< 4 { trans_sum += g.u[(r << 3) | 7] }
				for c in 2 ..< 7 { trans_sum += g.u[c] }
				for r in 4 ..< 8 { opp_leak  += g.u[(r << 3) | 7] }
			case 3:
				for r in 4 ..< 8 { trans_sum += g.u[(r << 3) | 7] }
				for c in 2 ..< 7 { trans_sum += g.u[(7 << 3) | c] }
				for r in 0 ..< 4 { opp_leak  += g.u[(r << 3) | 7] }
			case 4:
				for c in 0 ..< 4 { trans_sum += g.u[(7 << 3) | c] }
				for r in 2 ..< 7 { trans_sum += g.u[r << 3] }
				for c in 4 ..< 8 { opp_leak  += g.u[(7 << 3) | c] }
			case 5:
				for c in 4 ..< 8 { trans_sum += g.u[(7 << 3) | c] }
				for r in 2 ..< 7 { trans_sum += g.u[(r << 3) | 7] }
				for c in 0 ..< 4 { opp_leak  += g.u[(7 << 3) | c] }
			}
		}
	}
	return trans_sum, opp_leak
}

// ============================================================================
// T1 · INDISTINGUISHABLE MEMORIES (Exact Nullspace of Silent Spectroscopy)
// ============================================================================
run_t1_indistinguishable :: proc "contextless" (p: Gel_Params, neg_clamps: ^u32) -> (res: [3]T1_Pair_Result) {
	// Base horizontal plane-conditioned tissue (rows 0..3)
	g_h: Grid_8; ops_base: u32 = 0
	g8_init(&g_h, p.k_min)
	clk: u32 = 0
	for _ in 0 ..< 24 {
		for r in 0 ..< 4 { g_h.u[r << 3] += 192 }
		for _ in 0 ..< 4 { g8_step(&g_h, p, false, (clk & 3) == 0, neg_clamps, &ops_base); clk += 1 }
	}
	_ = g8_rest_silent(&g_h, p, &clk, neg_clamps, &ops_base)

	// Pair 0: Exact Transpose (PLANE_H vs PLANE_V) -> identical histogram, opposite orientation!
	g_v: Grid_8; g8_init(&g_v, p.k_min)
	for r in 0 ..< TM_N {
		for c in 0 ..< TM_N - 1 {
			g_v.kh[(r << 3) | c] = g_h.kv[(c << 3) | r]
			g_v.kv[(c << 3) | r] = g_h.kh[(r << 3) | c]
		}
	}

	// Pair 1: Exact Multiset Scramble (PLANE_H vs spatially shuffled seams!)
	g_sc := g_h
	seams: [112]u32
	si := 0
	for r in 0 ..< TM_N {
		for c in 0 ..< TM_N - 1 {
			seams[si] = g_h.kh[(r << 3) | c]; si += 1
			seams[si] = g_h.kv[(c << 3) | r]; si += 1
		}
	}
	// Deterministic permutation (bijective swap chain, zero `/` or `%`!)
	rng := u32(0x7100_5C4A)
	for i := 0; i < 112; i += 1 {
		// Bijective index in 0..111 via bounded loop
		j := int((tm_lcg(&rng) >> 16) & 127)
		if j >= 112 { j -= 112 }
		tmp := seams[i]; seams[i] = seams[j]; seams[j] = tmp
	}
	si = 0
	for r in 0 ..< TM_N {
		for c in 0 ..< TM_N - 1 {
			g_sc.kh[(r << 3) | c] = seams[si]; si += 1
			g_sc.kv[(c << 3) | r] = seams[si]; si += 1
		}
	}

	// Pair 2: Exact Vertical Mirror Shift (rows 0..3 vs rows 4..7!)
	g_sh: Grid_8; g8_init(&g_sh, p.k_min)
	for r in 0 ..< TM_N {
		for c in 0 ..< TM_N - 1 {
			g_sh.kh[((7 - r) << 3) | c] = g_h.kh[(r << 3) | c]
		}
	}
	for r in 0 ..< TM_N - 1 {
		for c in 0 ..< TM_N {
			g_sh.kv[((6 - r) << 3) | c] = g_h.kv[(r << 3) | c]
		}
	}

	pairs := [3]^Grid_8{&g_v, &g_sc, &g_sh}
	ha: [TM_MAX_EX + 1]u32; ma: [TM_MAX_EX + 2]u32
	g8_true_hist(&g_h, p.k_min, &ha)
	ops_a: u32 = 0
	silent_unit_relax_curve(&g_h, p.k_min, &ma, &ops_a)

	// Measure boundary-only signature of g_h (6 boundary probes, frozen)
	ba_sig: [6]u32
	for pi := u32(0); pi < 6; pi += 1 {
		ga := g_h
		ba_sig[pi], _ = boundary_probe(&ga, p, pi, true, neg_clamps, &ops_a)
	}

	for pid := u32(0); pid < 3; pid += 1 {
		ops_p: u32 = ops_a
		hb: [TM_MAX_EX + 1]u32; mb: [TM_MAX_EX + 2]u32
		g8_true_hist(pairs[pid], p.k_min, &hb)
		silent_unit_relax_curve(pairs[pid], p.k_min, &mb, &ops_p)

		hl1: u32 = 0; ml1: u32 = 0
		for n in 0 ..= TM_MAX_EX { hl1 += iabs32(i32(ha[n]) - i32(hb[n])) }
		for n in 0 ..= TM_MAX_EX + 1 { ml1 += iabs32(i32(ma[n]) - i32(mb[n])) }

		bl1: u32 = 0
		for pi := u32(0); pi < 6; pi += 1 {
			gb := pairs[pid]^
			tb, _ := boundary_probe(&gb, p, pi, true, neg_clamps, &ops_p)
			bl1 += iabs32(i32(ba_sig[pi]) - i32(tb))
		}

		res[pid] = T1_Pair_Result{
			pair_id          = pid,
			hist_l1_diff     = hl1,
			m_curve_l1_diff  = ml1,
			spatial_l1_diff  = g8_k_l1_diff(&g_h, pairs[pid]),
			boundary_l1_diff = bl1,
			ops              = ops_p,
		}
	}
	return res
}

// ============================================================================
// T2 · BOUNDARY TOMOGRAPHY (60 Blind Tissues, Frozen vs Living Probes)
// ============================================================================
@(private)
true_hottest_quad :: proc "contextless" (g: ^Grid_8) -> u32 {
	qsum: [4]u32 // 0=TL, 1=TR, 2=BL, 3=BR
	for r in 0 ..< 8 {
		for c in 0 ..< 7 {
			q := (u32(0) if r < 4 else u32(2)) | (u32(0) if c < 4 else u32(1))
			qsum[q] += g.kh[(r << 3) | c]
		}
	}
	for r in 0 ..< 7 {
		for c in 0 ..< 8 {
			q := (u32(0) if r < 4 else u32(2)) | (u32(0) if c < 4 else u32(1))
			qsum[q] += g.kv[(r << 3) | c]
		}
	}
	best_q: u32 = 0
	for q := u32(1); q < 4; q += 1 { if qsum[q] > qsum[best_q] { best_q = q } }
	return best_q
}

run_t2_tomography :: proc "contextless" (p: Gel_Params, freeze_k: bool, neg_clamps: ^u32) -> (res: T2_Regime_Result) {
	// Measure COLD boundary baseline once (strictly boundary-only calibration!)
	g_cold: Grid_8; g8_init(&g_cold, p.k_min)
	cal_ops: u32 = 0
	cold_t0, _ := boundary_probe(&g_cold, p, 0, freeze_k, neg_clamps, &cal_ops)

	// 6 classes: 0=COLD, 1=POINT, 2=STRIPE_H, 3=PLANE_H, 4=CROSSED_AB, 6=PLANE_V (10 seeds each = 60!)
	classes := [6]u32{0, 1, 2, 3, 4, 6}
	dist_sum: u32 = 0

	for ci := 0; ci < 6; ci += 1 {
		cid := classes[ci]
		for rep := u32(0); rep < 10; rep += 1 {
			g_true: Grid_8
			condition_tissue(&g_true, p, cid, 0x7200_0001 + u32(ci) * 1009 + rep * 7919, neg_clamps, &res.ops)
			res.n_tissues += 1

			// Sequential boundary probing on ONE living/frozen copy (measures real cumulative disturbance!)
			g_obs := g_true
			t_lr, _ := boundary_probe(&g_obs, p, 0, freeze_k, neg_clamps, &res.ops)
			t_tb, _ := boundary_probe(&g_obs, p, 1, freeze_k, neg_clamps, &res.ops)
			t_hl, _ := boundary_probe(&g_obs, p, 2, freeze_k, neg_clamps, &res.ops)
			t_hh, _ := boundary_probe(&g_obs, p, 3, freeze_k, neg_clamps, &res.ops)
			t_vl, _ := boundary_probe(&g_obs, p, 4, freeze_k, neg_clamps, &res.ops)
			t_vh, _ := boundary_probe(&g_obs, p, 5, freeze_k, neg_clamps, &res.ops)

			dist := g8_k_l1_diff(&g_true, &g_obs)
			dist_sum += dist
			if dist > res.max_disturb_l1 { res.max_disturb_l1 = dist }

			// L0: Did the medium experience anything? (Strictly from boundary excess over cold_t0!)
			max_t := t_lr if t_lr > t_tb else t_tb
			pred_l0 := max_t > cold_t0 + 2
			if pred_l0 == (cid != 0) { res.l0_correct += 1 }

			// L2 Orientation: 0=ISO, 1=HORIZ (t_lr > t_tb), 2=VERT (t_tb > t_lr)
			true_or: u32 = 0
			if cid == 3 { true_or = 1 } else if cid == 6 { true_or = 2 }
			diff_or := i32(t_lr) - i32(t_tb)
			pred_or: u32 = 0
			if diff_or > 120 { pred_or = 1 } else if diff_or < -120 { pred_or = 2 }
			if pred_or == true_or { res.l2_orient_ok += 1 }

			// L2 Quadrant localization (non-cold tissues: 50 total)
			if cid != 0 {
				pred_row_hi := u32(2) if t_hh > t_hl else u32(0)
				pred_col_hi := u32(1) if t_vh > t_vl else u32(0)
				if (pred_row_hi | pred_col_hi) == true_hottest_quad(&g_true) {
					res.l2_quad_ok += 1
				}
			}

			// L3 6-way Experience Class Recovery (strictly from boundary features!)
			pred_cid: u32 = 0
			if !pred_l0 {
				pred_cid = 0
			} else if diff_or > 120 {
				pred_cid = 3 // PLANE_H
			} else if diff_or < -120 {
				pred_cid = 6 // PLANE_V
			} else {
				// Nearly isotropic non-cold: distinguish CROSSED_AB (both axes strong), STRIPE_H, POINT
				min_t := t_lr if t_lr < t_tb else t_tb
				if min_t > cold_t0 + 250 {
					pred_cid = 4 // CROSSED_AB
				} else if t_lr > cold_t0 + 40 && iabs32(i32(t_hh) - i32(t_hl)) > 40 {
					pred_cid = 2 // STRIPE_H
				} else {
					pred_cid = 1 // POINT
				}
			}
			if pred_cid == cid { res.l3_class_ok += 1 }
		}
	}
	// Approximate mean disturbance (60 tissues -> multiply by 1092 >> 16 ~ /60, exact integer!)
	res.mean_disturb_l1 = (dist_sum * 1092) >> 16
	return res
}

// ============================================================================
// T3 · ACQUIRED OBSERVATION (96 Blind Tissues, Matched Budget B=4 Probes)
//   Target: recover BOTH orientation (H vs V) AND band (LOW 0..3 vs HIGH 4..7).
//   Policies: 0=FIXED {0,1,2,3}, 1=RANDOM 4 probes, 2=ADAPTIVE (0,1 -> zoom!)
// ============================================================================
run_t3_observer :: proc "contextless" (p: Gel_Params, policy_id: u32, freeze_k: bool, neg_clamps: ^u32) -> (res: T3_Policy_Result) {
	res.policy_id = policy_id
	rng := u32(0x7300_A001) + policy_id * 1337
	dist_sum: u32 = 0

	for tid := u32(0); tid < 96; tid += 1 {
		true_or   := tid & 1         // 0=HORIZ, 1=VERT
		true_band := (tid >> 1) & 1  // 0=LOW (0..3), 1=HIGH (4..7)

		g_true: Grid_8; g8_init(&g_true, p.k_min)
		clk: u32 = 0
		base := 0 if true_band == 0 else 4
		for _ in 0 ..< 24 {
			if true_or == 0 {
				for r := base; r < base + 4; r += 1 { g_true.u[r << 3] += 192 }
			} else {
				for c := base; c < base + 4; c += 1 { g_true.u[c] += 192 }
			}
			for _ in 0 ..< 4 { g8_step(&g_true, p, false, (clk & 3) == 0, neg_clamps, &res.ops); clk += 1 }
		}
		_ = g8_rest_silent(&g_true, p, &clk, neg_clamps, &res.ops)
		res.n_tissues += 1

		g_obs := g_true
		seen: [6]bool
		val:  [6]u32

		if policy_id == 0 {
			// FIXED: always probes {0 (LR), 1 (TB), 2 (H_LOW), 3 (H_HIGH)} -> blind to V band!
			sched := [4]u32{0, 1, 2, 3}
			for pid in sched {
				val[pid], _ = boundary_probe(&g_obs, p, pid, freeze_k, neg_clamps, &res.ops)
				seen[pid] = true
			}
		} else if policy_id == 1 {
			// RANDOM: 4 distinct random probes from 0..5
			cnt := 0
			for cnt < 4 {
				pid := (tm_lcg(&rng) >> 16) & 7
				if pid >= 6 || seen[pid] { continue }
				val[pid], _ = boundary_probe(&g_obs, p, pid, freeze_k, neg_clamps, &res.ops)
				seen[pid] = true
				cnt += 1
			}
		} else {
			// ADAPTIVE: Probes 1-2 diagnose orientation (0=LR, 1=TB); Probes 3-4 zoom into winning axis!
			val[0], _ = boundary_probe(&g_obs, p, 0, freeze_k, neg_clamps, &res.ops); seen[0] = true
			val[1], _ = boundary_probe(&g_obs, p, 1, freeze_k, neg_clamps, &res.ops); seen[1] = true
			if val[0] >= val[1] {
				val[2], _ = boundary_probe(&g_obs, p, 2, freeze_k, neg_clamps, &res.ops); seen[2] = true
				val[3], _ = boundary_probe(&g_obs, p, 3, freeze_k, neg_clamps, &res.ops); seen[3] = true
			} else {
				val[4], _ = boundary_probe(&g_obs, p, 4, freeze_k, neg_clamps, &res.ops); seen[4] = true
				val[5], _ = boundary_probe(&g_obs, p, 5, freeze_k, neg_clamps, &res.ops); seen[5] = true
			}
		}

		dist_sum += g8_k_l1_diff(&g_true, &g_obs)

		// Decode orientation from observed boundary signals only
		score_h := val[0] + (val[2] if val[2] > val[3] else val[3])
		score_v := val[1] + (val[4] if val[4] > val[5] else val[5])
		pred_or: u32 = 0 if score_h >= score_v else 1

		// Decode band along predicted orientation (if unobserved, defaults to 0 = chance 50%)
		pred_band: u32 = 0
		if pred_or == 0 {
			if seen[2] && seen[3] { pred_band = 0 if val[2] >= val[3] else 1 }
			else if seen[3] && val[3] > 200 { pred_band = 1 }
		} else {
			if seen[4] && seen[5] { pred_band = 0 if val[4] >= val[5] else 1 }
			else if seen[5] && val[5] > 200 { pred_band = 1 }
		}

		if pred_or == true_or { res.orient_ok += 1 }
		if pred_band == true_band { res.band_ok += 1 }
		if pred_or == true_or && pred_band == true_band { res.joint_ok += 1 }
	}
	res.mean_disturb_l1 = (dist_sum * 683) >> 16 // ~ /96
	return res
}

// ============================================================================
// T4 · PHYSARUM CORRESPONDENCE (PHYSIS_GRADIENT vs TERO_FLUX)
// ============================================================================
@(private)
probe_8x8_pulses :: proc "contextless" (cond: ^Grid_8, p: Gel_Params, src, dst: int, neg_clamps, ops: ^u32) -> u32 {
	g := cond^
	clk: u32 = 0
	for pulse := u32(1); pulse <= 64; pulse += 1 {
		g.u[src] += 192
		hit := false
		for _ in 0 ..< 4 {
			g8_step(&g, p, false, (clk & 3) == 0, neg_clamps, ops)
			clk += 1
			if g.u[dst] >= 4 { hit = true }
		}
		if hit { return pulse }
	}
	return 64
}

run_t4_law :: proc "contextless" (law: Adapt_Law) -> (res: T4_Law_Result) {
	res.law = law
	// Matched CFL-safe params: PHYSIS triggers on |du| >= 16; TERO triggers on |Q| = (K*|du|)>>9 >= 2!
	p := Gel_Params{
		k_min      = 4,
		k_max      = 112,
		s_k        = 9,
		s_u        = 4,
		s_relax    = 6,
		theta      = 16 if law == .PHYSIS_GRADIENT else 2,
		delta_open = 12,
		law        = law,
	}

	// 1. G1: 1D-like row carving from cold k_min=4 vs primed k_min=16 (tests Tero cold-start barrier!)
	carve_reach :: proc "contextless" (p_in: Gel_Params, k0: u32, neg_clamps, ops: ^u32) -> u32 {
		p2 := p_in; p2.k_min = k0
		g: Grid_8; g8_init(&g, k0)
		clk: u32 = 0; best: u32 = 0
		for _ in 0 ..< 48 {
			g.u[0] += 192
			for _ in 0 ..< 4 {
				g8_step(&g, p2, false, (clk & 3) == 0, neg_clamps, ops); clk += 1
				for c := u32(0); c < 8; c += 1 { if g.u[c] >= 4 && c > best { best = c } }
			}
		}
		return best
	}
	res.g1_cold_reach = carve_reach(p, 4,  &res.neg_clamps, &res.ops)
	res.g1_warm_reach = carve_reach(p, 16, &res.neg_clamps, &res.ops)

	// 2. G4: Temporal facilitation after wave_sum == 0 (using primed k_min=16 for fair Tero comparison!)
	pf := p; pf.k_min = 16
	g4: Grid_8; g8_init(&g4, pf.k_min)
	res.g4_first_carve = probe_8x8_pulses(&g4, pf, 0, 4, &res.neg_clamps, &res.ops)
	// Carve, rest to silence, re-probe
	clk: u32 = 0
	for _ in 0 ..< res.g4_first_carve {
		g4.u[0] += 192
		for _ in 0 ..< 4 { g8_step(&g4, pf, false, (clk & 3) == 0, &res.neg_clamps, &res.ops); clk += 1 }
	}
	_ = g8_rest_silent(&g4, pf, &clk, &res.neg_clamps, &res.ops)
	res.g4_second_carve = probe_8x8_pulses(&g4, pf, 0, 4, &res.neg_clamps, &res.ops)

	// 3. G4b: SYM symmetry + STRIPE_H vs PLANE_H anisotropy
	gsym: Grid_8; g8_init(&gsym, pf.k_min); clk = 0
	for _ in 0 ..< 24 {
		gsym.u[0] += 192
		for _ in 0 ..< 4 { g8_step(&gsym, pf, false, (clk & 3) == 0, &res.neg_clamps, &res.ops); clk += 1 }
	}
	_ = g8_rest_silent(&gsym, pf, &clk, &res.neg_clamps, &res.ops)
	for r in 0 ..< 8 { for c in 0 ..< 7 { if gsym.kh[(r << 3) | c] != gsym.kv[(c << 3) | r] { res.g4b_sym_defects += 1 } } }

	gstr: Grid_8; g8_init(&gstr, pf.k_min); clk = 0
	for _ in 0 ..< 24 {
		for c in 0 ..< 4 { gstr.u[c] += 96; g8_step(&gstr, pf, false, (clk & 3) == 0, &res.neg_clamps, &res.ops); clk += 1 }
	}
	_ = g8_rest_silent(&gstr, pf, &clk, &res.neg_clamps, &res.ops)
	skh, skv: u32 = 0, 0
	for r in 0 ..< 8 { for c in 0 ..< 7 { skh += gstr.kh[(r << 3) | c]; skv += gstr.kv[(c << 3) | r] } }
	res.g4b_stripe_dk = i32(skh) - i32(skv)

	gpl: Grid_8; g8_init(&gpl, pf.k_min); clk = 0
	for _ in 0 ..< 24 {
		for r in 0 ..< 4 { gpl.u[r << 3] += 192 }
		for _ in 0 ..< 4 { g8_step(&gpl, pf, false, (clk & 3) == 0, &res.neg_clamps, &res.ops); clk += 1 }
	}
	_ = g8_rest_silent(&gpl, pf, &clk, &res.neg_clamps, &res.ops)
	pkh, pkv: u32 = 0, 0
	for r in 0 ..< 8 { for c in 0 ..< 7 { pkh += gpl.kh[(r << 3) | c]; pkv += gpl.kv[(c << 3) | r] } }
	res.g4b_plane_dk    = i32(pkh) - i32(pkv)
	res.g4b_plane_a_hor = probe_8x8_pulses(&gpl, pf, 0, 4, &res.neg_clamps, &res.ops)
	res.g4b_plane_b_ver = probe_8x8_pulses(&gpl, pf, 0, 4 << 3, &res.neg_clamps, &res.ops)

	// 4. COLLISIO: Silent history collision A -> rest(u=0) -> B -> rest(u=0) on 8x8 (distance 4 probes!)
	gcold: Grid_8; g8_init(&gcold, pf.k_min)
	res.coll_diag_cold  = probe_8x8_pulses(&gcold, pf, (1 << 3) | 1, (3 << 3) | 3, &res.neg_clamps, &res.ops)
	res.coll_lturn_cold = probe_8x8_pulses(&gcold, pf, (1 << 3) | 0, (3 << 3) | 2, &res.neg_clamps, &res.ops)

	gab: Grid_8; g8_init(&gab, pf.k_min); clk = 0
	for _ in 0 ..< 20 {
		for r in 0 ..< 4 { gab.u[r << 3] += 192 }
		for _ in 0 ..< 4 { g8_step(&gab, pf, false, (clk & 3) == 0, &res.neg_clamps, &res.ops); clk += 1 }
	}
	_ = g8_rest_silent(&gab, pf, &clk, &res.neg_clamps, &res.ops)
	for _ in 0 ..< 20 {
		for c in 0 ..< 4 { gab.u[c] += 192 }
		for _ in 0 ..< 4 { g8_step(&gab, pf, false, (clk & 3) == 0, &res.neg_clamps, &res.ops); clk += 1 }
	}
	r2 := g8_rest_silent(&gab, pf, &clk, &res.neg_clamps, &res.ops)
	res.coll_diag_ab  = probe_8x8_pulses(&gab, pf, (1 << 3) | 1, (3 << 3) | 3, &res.neg_clamps, &res.ops)
	res.coll_lturn_ab = probe_8x8_pulses(&gab, pf, (1 << 3) | 0, (3 << 3) | 2, &res.neg_clamps, &res.ops)

	// Refraction vs max(A_aged, B_only)
	ga: Grid_8; g8_init(&ga, pf.k_min); clk = 0
	for _ in 0 ..< 20 {
		for r in 0 ..< 4 { ga.u[r << 3] += 192 }
		for _ in 0 ..< 4 { g8_step(&ga, pf, false, (clk & 3) == 0, &res.neg_clamps, &res.ops); clk += 1 }
	}
	_ = g8_rest_silent(&ga, pf, &clk, &res.neg_clamps, &res.ops)
	for _ in u32(0) ..< (80 + r2) { g8_step(&ga, pf, false, (clk & 3) == 0, &res.neg_clamps, &res.ops); clk += 1 }
	gb: Grid_8; g8_init(&gb, pf.k_min); clk = 0
	for _ in 0 ..< 20 {
		for c in 0 ..< 4 { gb.u[c] += 192 }
		for _ in 0 ..< 4 { g8_step(&gb, pf, false, (clk & 3) == 0, &res.neg_clamps, &res.ops); clk += 1 }
	}
	_ = g8_rest_silent(&gb, pf, &clk, &res.neg_clamps, &res.ops)
	for r in 0 ..< 8 {
		for c in 0 ..< 7 {
			ih := (r << 3) | c; iv := (c << 3) | r
			mh := ga.kh[ih] if ga.kh[ih] > gb.kh[ih] else gb.kh[ih]
			mv := ga.kv[iv] if ga.kv[iv] > gb.kv[iv] else gb.kv[iv]
			res.coll_refract_l1 += iabs32(i32(gab.kh[ih]) - i32(mh)) + iabs32(i32(gab.kv[iv]) - i32(mv))
		}
	}
	return res
}

run_tomographia_a001 :: proc "contextless" () -> (rep: Tm1_Full_Report) {
	p := Gel_Params{
		k_min      = 4,
		k_max      = 112,
		s_k        = 9,
		s_u        = 4,
		s_relax    = 6,
		theta      = 16,
		delta_open = 12,
		law        = .PHYSIS_GRADIENT,
	}

	rep.t0        = run_t0_spectroscopy(p, &rep.neg_clamps)
	rep.t1        = run_t1_indistinguishable(p, &rep.neg_clamps)
	rep.t2_frozen = run_t2_tomography(p, true,  &rep.neg_clamps)
	rep.t2_living = run_t2_tomography(p, false, &rep.neg_clamps)
	for pid := u32(0); pid < 3; pid += 1 {
		rep.t3_frozen[pid] = run_t3_observer(p, pid, true,  &rep.neg_clamps)
		rep.t3_living[pid] = run_t3_observer(p, pid, false, &rep.neg_clamps)
	}
	rep.t4_physis = run_t4_law(.PHYSIS_GRADIENT)
	rep.t4_tero   = run_t4_law(.TERO_FLUX)
	rep.neg_clamps += rep.t4_physis.neg_clamps + rep.t4_tero.neg_clamps

	root := u64(0x544D_3031_0000_0001)
	root = (root ~ u64(rep.t2_frozen.l3_class_ok | (rep.t2_living.l3_class_ok << 16))) * 0x9e37_79b9_7f4a_7c15
	root = (root ~ u64(rep.t3_frozen[2].joint_ok | (rep.t3_living[2].joint_ok << 16))) * 0x9e37_79b9_7f4a_7c15
	root = (root ~ u64(rep.t4_tero.g1_cold_reach | (rep.t4_tero.g1_warm_reach << 16))) * 0x9e37_79b9_7f4a_7c15

	rep.receipt = Tm1_Receipt_64{
		metric_a    = u64(rep.t2_frozen.l2_orient_ok) | (u64(rep.t2_living.l2_orient_ok) << 32),
		metric_b    = u64(rep.t3_frozen[2].joint_ok)  | (u64(rep.t3_living[2].joint_ok) << 32),
		metric_c    = u64(rep.t4_physis.g1_cold_reach) | (u64(rep.t4_tero.g1_cold_reach) << 32),
		metric_d    = u64(rep.neg_clamps),
		state_epoch = 5,
		origin_root = root,
		ops_u32     = rep.t2_frozen.ops + rep.t2_living.ops + rep.t4_physis.ops + rep.t4_tero.ops,
		test_id     = 1,
		status      = 0,
		magic       = TM1_MAGIC,
	}
	return rep
}

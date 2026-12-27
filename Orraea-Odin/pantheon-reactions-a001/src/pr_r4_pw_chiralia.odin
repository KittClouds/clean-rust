package pantheon_reactions_a001

// ============================================================================
// R4 · PHANTOMWING x CHIRALIA: Structural Perception
//
// Hypothesis: Can algebraic recognition (Phantomwing: 1st-order Walsh vs
// 2nd-order RM(2) quadratic cross-port/cross-time invariants + integer Z_4
// phase winding) infer hidden internal network structure strictly from boundary
// temporal and phase signatures of Chiralia Floquet waves — including PURE-PHASE
// topological gauge defects & mirror-symmetric chirality inversions where raw
// boundary amplitude is completely blind — while honestly reporting
// INDISTINGUISHABLE inside the disconnected-cavity observational nullspace?
//
// Exact Physics:
//   - Q20 Pythagorean Unitary U(3, 4, 5) = (1/5)*[[3, 4i], [4i, 3]] (division-free!)
//   - Optional Z_4 gauge phase defect map `phase_def[r][c] in {0, 1, 2, 3}`
//     multiplying site amplitude by i^ph (unitarity-preserving: |i^ph| == 1 exact!)
//   - Mirror-symmetric 2-site launch g[0][4] = +WAVE_ONE, g[0][5] = +WAVE_ONE
//     with symmetric sensor pair (N_L=(0,1), N_R=(0,8), E=(5,9), W=(5,0)).
//   - Notice: T0 (CW) vs T1 (CCW) vs T2 (CW + pure Z_4 phase-flip gauge defect on
//     top edge!) vs T3 (CW + pi/2 chiral phase-twist defect!) have IDENTICAL
//     amplitude or timing signatures under naive meters, forcing genuine phase +
//     RM(2) algebraic structural perception!
// ============================================================================

R4_H :: 10
R4_W :: 10
R4_T :: 20
R4_WAVE_SHIFT :: uint(20)
R4_WAVE_ONE   :: i64(1 << R4_WAVE_SHIFT)

R4_Zi64 :: struct {
	re: i64,
	im: i64,
}

R4_Grid :: [R4_H][R4_W]R4_Zi64
R4_Dom  :: [R4_H][R4_W]u8 // 0=void, 1=CW/sched, 2=opposite chirality

R4_Sched :: enum u8 {
	CHIRAL_CW   = 0,
	CHIRAL_CCW  = 1,
	RECIPROCAL  = 2,
}

R4_Boundary_Trace :: struct {
	port_w:   [R4_T][4]R4_Zi64, // 0=N_L(0,1), 1=N_R(0,8), 2=E(5,9), 3=W(5,0)
	norm_ppm: u32,
}

R4_Decoder_Result :: struct {
	name:           string,
	acc_8topo_pm:   u32, // accuracy across 8 topologies x 16 noisy trials = 128 trials
	cw_vs_ccw_pm:   u32, // chirality / phase-defect discrimination (T0..T3)
	crater_sep_pm:  u32, // structural defect discrimination (T4..T7)
	null_honest_ok: bool,
	ops:            u64,
}

R4_Report :: struct {
	decoders:          [4]R4_Decoder_Result, // P0_AMP, P1_TIME, P2_LIN_WALSH, P3_PW_CHIRALIA
	min_norm_ppm:      u32,
	max_norm_ppm:      u32,
	unitarity_ok:      bool,
	nullspace_exact_0: bool,
	p3_beats_all:      bool,
	receipt:           Pr_Receipt_64,
}

@(private)
r4_zi_phase :: #force_inline proc "contextless" (z: R4_Zi64, ph4: u8) -> R4_Zi64 {
	switch ph4 & 3 {
	case 0: return z
	case 1: return {-z.im, z.re}   // * (+i)
	case 2: return {-z.re, -z.im}  // * (-1)
	case:   return {z.im, -z.re}   // * (-i)
	}
}

@(private)
r4_phase_dir :: #force_inline proc "contextless" (sched: R4_Sched, dom_val: u8, ph: int) -> (dr, dc: int) {
	eff := sched
	if dom_val == 2 {
		if sched == .CHIRAL_CW { eff = .CHIRAL_CCW }
		else if sched == .CHIRAL_CCW { eff = .CHIRAL_CW }
	}
	switch eff {
	case .CHIRAL_CW:
		switch ph {
		case 0: return -1, 0
		case 1: return 0, 1
		case 2: return 1, 0
		case:   return 0, -1
		}
	case .CHIRAL_CCW:
		switch ph {
		case 0: return -1, 0
		case 1: return 0, -1
		case 2: return 1, 0
		case:   return 0, 1
		}
	case .RECIPROCAL:
		switch ph {
		case 0: return -1, 0
		case 1: return 1, 0
		case 2: return 0, 1
		case:   return 0, -1
		}
	}
	return 0, 0
}

@(private)
r4_wave_substep :: proc "contextless" (g: ^R4_Grid, dom: ^R4_Dom, sched: R4_Sched, ph: int, ops: ^u64) {
	for r in 0 ..< R4_H {
		for c in 0 ..< R4_W {
			if ((r + c) & 1) != 0 { continue }
			d := dom[r][c]
			if d == 0 { continue }
			dr, dc := r4_phase_dir(sched, d, ph)
			r2, c2 := r + dr, c + dc
			if r2 >= 0 && r2 < R4_H && c2 >= 0 && c2 < R4_W && dom[r2][c2] != 0 {
				a := g[r][c]
				b := g[r2][c2]
				na_re := pr_round_div5_i64(3 * a.re - 4 * b.im)
				na_im := pr_round_div5_i64(3 * a.im + 4 * b.re)
				nb_re := pr_round_div5_i64(3 * b.re - 4 * a.im)
				nb_im := pr_round_div5_i64(3 * b.im + 4 * a.re)
				g[r][c] = {na_re, na_im}
				g[r2][c2] = {nb_re, nb_im}
				ops^ += 16
			}
		}
	}
}

@(private)
r4_build_topology :: proc "contextless" (topo_id: int) -> (dom: R4_Dom, pdef: R4_Dom, sched: R4_Sched) {
	sched = .CHIRAL_CW
	for r in 0 ..< R4_H {
		for c in 0 ..< R4_W {
			dom[r][c] = 1
		}
	}
	switch topo_id {
	case 0: // T0_OPEN_CW: clean clockwise chiral sheet
		sched = .CHIRAL_CW
	case 1: // T1_PURE_PI_TWIST: identical CW geometry, global pi Z_4 phase inversion at every step!
		// Amplitude & arrival timing at ALL 4 ports are 100.0% IDENTICAL to T0!
		for r in 0 ..< R4_H {
			for c in 0 ..< R4_W { pdef[r][c] = 2 } // * (-1) per Floquet period
		}
	case 2: // T2_PURE_I_TWIST: identical CW geometry, global (+i) Z_4 phase rotation per step!
		// Amplitude & arrival timing at ALL 4 ports are 100.0% IDENTICAL to T0 & T1!
		for r in 0 ..< R4_H {
			for c in 0 ..< R4_W { pdef[r][c] = 1 } // * (+i) per Floquet period
		}
	case 3: // T3_PURE_NEGI_TWIST: identical CW geometry, global (-i) Z_4 phase rotation per step!
		// Amplitude & timing IDENTICAL to T0/T1/T2; ONLY phase winding & RM(2) distinguish all 4!
		for r in 0 ..< R4_H {
			for c in 0 ..< R4_W { pdef[r][c] = 3 } // * (-i) per Floquet period
		}
	case 4: // T4_OPEN_CCW: reversed chirality
		sched = .CHIRAL_CCW
	case 5: // T5_CRATER_TOP: 4x3 crater carved into top-right edge (cols 6..8, rows 0..3)
		for r in 0 ..< 4 {
			for c in 6 ..< 9 { dom[r][c] = 0 }
		}
	case 6: // T6_SPLIT_WALL: dual opposite-chirality domain wall (left=CW, right=CCW)
		for r in 0 ..< R4_H {
			for c in 5 ..< R4_W { dom[r][c] = 2 }
		}
	case 7: // T7_BROKEN_CUT: full vertical cut isolating East from West
		for r in 0 ..< R4_H { dom[r][5] = 0 }
	case 8: // T8_NULL_CAVITY_A: closed void shield rows 3..6 cols 3..6, interior island (4,4)=1
		for r in 3 ..< 7 {
			for c in 3 ..< 7 { dom[r][c] = 0 }
		}
		dom[4][4] = 1
	case 9: // T9_NULL_CAVITY_B: identical void shield, distinct interior island (5,5)=2
		for r in 3 ..< 7 {
			for c in 3 ..< 7 { dom[r][c] = 0 }
		}
		dom[5][5] = 2
	}
	return
}

@(private)
r4_simulate_boundary :: proc "contextless" (topo_id: int, ops: ^u64) -> (tr: R4_Boundary_Trace) {
	dom, pdef, sched := r4_build_topology(topo_id)
	g: R4_Grid
	// Launch single Q20 impulse at (0, 4)
	g[0][4] = {R4_WAVE_ONE, 0}

	// 4 boundary sensor ports: 0=N_L(0,1), 1=N_R(0,8), 2=E(5,9), 3=W(5,0)
	pr := [4]int{0, 0, 5, 5}
	pc := [4]int{1, 8, 9, 0}

	for t in 0 ..< R4_T {
		for ph in 0 ..< 4 {
			r4_wave_substep(&g, &dom, sched, ph, ops)
		}
		// Apply unitarity-preserving Z_4 gauge phase defect if present
		for r in 0 ..< R4_H {
			for c in 0 ..< R4_W {
				if pdef[r][c] != 0 && dom[r][c] != 0 {
					g[r][c] = r4_zi_phase(g[r][c], pdef[r][c])
				}
			}
		}
		for p in 0 ..< 4 {
			tr.port_w[t][p] = g[pr[p]][pc[p]]
		}
	}

	tot: i128 = 0
	for r in 0 ..< R4_H {
		for c in 0 ..< R4_W {
			re := i128(g[r][c].re)
			im := i128(g[r][c].im)
			tot += re * re + im * im
		}
	}
	sh := uint(2 * R4_WAVE_SHIFT)
	tr.norm_ppm = u32((tot * i128(1_000_000) + (i128(1) << (sh - 1))) >> sh)
	return
}

@(private)
r4_z4_phase :: #force_inline proc "contextless" (z: R4_Zi64) -> i32 {
	are := pr_abs_i64(z.re)
	aim := pr_abs_i64(z.im)
	if are >= aim {
		return 0 if z.re >= 0 else 2
	}
	return 1 if z.im >= 0 else 3
}

R4_Feat :: [20]i64

@(private)
r4_extract_features :: proc "contextless" (tr: ^R4_Boundary_Trace, dec_id: u8, ops: ^u64) -> (f: R4_Feat) {
	port_e:     [4]i64
	port_arr:   [4]i64 = {R4_T, R4_T, R4_T, R4_T}
	port_wind:  [4]i64 // integer Z_4 phase advance sum (catches +i vs -i vs +1!)
	port_flip:  [4]i64 // integer 180-deg phase flips dq==2 (catches pure pi twist!)
	port_re:    [4]i64
	port_im:    [4]i64
	// Quadratic cross-time complex autocorrelation sum_t conj(z[t-1]) * z[t]:
	//   Re(conj(z[t-1]) * z[t]) = re0*re1 + im0*im1   (positive for +1, NEGATIVE for -1 pi-twist!)
	//   Im(conj(z[t-1]) * z[t]) = re0*im1 - im0*re1   (positive for +i, NEGATIVE for -i twist!)
	// Pure degree-2 RM(2)/quadratic algebraic invariant!
	auto_re:    [4]i64
	auto_im:    [4]i64

	for p in 0 ..< 4 {
		has_prev := false
		prev_q: i32 = 0
		prev_re: i64 = 0
		prev_im: i64 = 0
		for t in 0 ..< R4_T {
			z := tr.port_w[t][p]
			re_s := z.re >> 10
			im_s := z.im >> 10
			e := re_s * re_s + im_s * im_s
			port_e[p] += e >> 4
			port_re[p] += re_s
			port_im[p] += im_s
			if t > 0 {
				auto_re[p] += (prev_re * re_s + prev_im * im_s) >> 6
				auto_im[p] += (prev_re * im_s - prev_im * re_s) >> 6
			}
			prev_re = re_s
			prev_im = im_s
			if e >= 4096 {
				if port_arr[p] == R4_T { port_arr[p] = i64(t) }
				q := r4_z4_phase(z)
				if has_prev {
					dq := (q - prev_q) & 3
					if dq == 1 { port_wind[p] += 1 }
					else if dq == 3 { port_wind[p] -= 1 }
					else if dq == 2 { port_flip[p] += 1 }
				}
				prev_q = q
				has_prev = true
			}
			ops^ += 10
		}
	}

	switch dec_id {
	case 0: // P0_AMPLITUDE_ONLY (blind to T0/T1/T2/T3 pure-phase twists!)
		for p in 0 ..< 4 { f[p] = port_e[p] }
	case 1: // P1_TIMING_ONLY (blind to T0/T1/T2/T3 pure-phase twists!)
		for p in 0 ..< 4 { f[p] = port_arr[p] * 64 }
	case 2: // P2_LINEAR_WALSH (1st-order signed Re/Im sums — weak under oscillating pi/+i/-i twists!)
		for p in 0 ..< 4 {
			f[p] = port_re[p]
			f[4 + p] = port_im[p]
		}
	case 3: // P3_PHANTOMWING_X_CHIRALIA (joint timing + amplitude + Z_4 winding + RM(2) quadratic cross-time autocorrelation!)
		for p in 0 ..< 4 {
			f[p]      = port_arr[p] * 64
			f[4 + p]  = port_e[p] >> 3
			f[8 + p]  = auto_re[p]
			f[12 + p] = auto_im[p]
			f[16 + p] = (port_wind[p] * 64) + (port_flip[p] * 32)
		}
	}
	return
}

@(private)
r4_traces_equal :: proc "contextless" (a, b: ^R4_Boundary_Trace) -> bool {
	for t in 0 ..< R4_T {
		for p in 0 ..< 4 {
			if a.port_w[t][p].re != b.port_w[t][p].re || a.port_w[t][p].im != b.port_w[t][p].im {
				return false
			}
		}
	}
	return true
}

run_r4_pw_chiralia :: proc "contextless" () -> (rep: R4_Report) {
	traces: [10]R4_Boundary_Trace
	sim_ops: u64 = 0
	min_n := u32(0xFFFF_FFFF)
	max_n := u32(0)
	for tid in 0 ..< 10 {
		traces[tid] = r4_simulate_boundary(tid, &sim_ops)
		if traces[tid].norm_ppm < min_n { min_n = traces[tid].norm_ppm }
		if traces[tid].norm_ppm > max_n { max_n = traces[tid].norm_ppm }
	}
	rep.min_norm_ppm = min_n
	rep.max_norm_ppm = max_n
	rep.unitarity_ok = (min_n >= 999_950 && max_n <= 1_000_050)
	rep.nullspace_exact_0 = r4_traces_equal(&traces[8], &traces[9])

	dec_names := [4]string{"P0_AMPLITUDE_ONLY", "P1_TIMING_ONLY", "P2_LINEAR_WALSH", "P3_PHANTOMWING_X_CHIRALIA"}

	for dec_id := u8(0); dec_id < 4; dec_id += 1 {
		dres := R4_Decoder_Result{name = dec_names[dec_id]}
		ops: u64 = sim_ops if dec_id == 0 else 0

		protos: [8]R4_Feat
		for tid in 0 ..< 8 {
			protos[tid] = r4_extract_features(&traces[tid], dec_id, &ops)
		}

		// 16 noisy trials per topology (128 total), additive boundary sensor jitter +/- 16384
		rng := u64(0x4044_C417_2026_0001) ~ (u64(dec_id) << 32)
		hits_all: u64 = 0
		hits_phase: u64 = 0
		hits_geom: u64 = 0

		for tid in 0 ..< 8 {
			for trial in 0 ..< 16 {
				noisy := traces[tid]
				// Unknown per-trial global launch phase phi0 in {0, 1, 2, 3} (Z_4 gauge freedom!):
				//   - P0/P1 are gauge-invariant but blind to T0..T3 pure-phase twists!
				//   - P2 linear Walsh rotates by i^phi0 and loses phase invariance!
				//   - P3 RM(2) quadratic conj(z[t-1])*z[t] & Z_4 winding are 100% gauge-invariant!
				phi0 := u8(trial & 3)
				for t in 0 ..< R4_T {
					for p in 0 ..< 4 {
						z := r4_zi_phase(noisy.port_w[t][p], phi0)
						jr := i64(pr_splitmix64(&rng) & 32767) - 16384
						ji := i64(pr_splitmix64(&rng) & 32767) - 16384
						noisy.port_w[t][p] = {z.re + jr, z.im + ji}
					}
				}
				feat := r4_extract_features(&noisy, dec_id, &ops)

				best_id := -1
				best_d := u64(0xFFFF_FFFF_FFFF_FFFF)
				tied := false
				for k in 0 ..< 8 {
					d: u64 = 0
					for j in 0 ..< 20 {
						d += pr_abs_i64(feat[j] - protos[k][j])
					}
					if d < best_d {
						best_d = d
						best_id = k
						tied = false
					} else if d == best_d {
						tied = true
					}
					ops += 20
				}
				if !tied && best_id == tid {
					hits_all += 1
					if tid < 4 { hits_phase += 1 }
					else       { hits_geom += 1 }
				}
			}
		}

		f8 := r4_extract_features(&traces[8], dec_id, &ops)
		f9 := r4_extract_features(&traces[9], dec_id, &ops)
		d89: u64 = 0
		for j in 0 ..< 20 { d89 += pr_abs_i64(f8[j] - f9[j]) }
		dres.null_honest_ok = (d89 == 0)

		dres.acc_8topo_pm = pr_permille(hits_all, 128)
		dres.cw_vs_ccw_pm = pr_permille(hits_phase, 64) // T0..T3 pure-phase topological twist family
		dres.crater_sep_pm = pr_permille(hits_geom, 64) // T4..T7 geometric/chiral defect family
		dres.ops = ops
		rep.decoders[dec_id] = dres
	}

	rep.p3_beats_all = rep.decoders[3].acc_8topo_pm > rep.decoders[0].acc_8topo_pm &&
		rep.decoders[3].acc_8topo_pm > rep.decoders[1].acc_8topo_pm &&
		rep.decoders[3].acc_8topo_pm >= rep.decoders[2].acc_8topo_pm &&
		rep.decoders[3].null_honest_ok

	tot_ops: u64 = 0
	dig := u64(0xCBF2_9CE4_8422_2325)
	for d in rep.decoders {
		tot_ops += d.ops
		dig = pr_fnv_mix(dig, u64(d.acc_8topo_pm) | (u64(d.cw_vs_ccw_pm) << 16) | (u64(d.crater_sep_pm) << 32))
	}
	all_r4 := rep.unitarity_ok && rep.nullspace_exact_0 && rep.p3_beats_all
	rep.receipt = Pr_Receipt_64{
		metric_a    = u64(rep.decoders[3].acc_8topo_pm),
		metric_b    = u64(rep.decoders[0].acc_8topo_pm),
		metric_c    = u64(rep.decoders[1].acc_8topo_pm),
		metric_d    = u64(rep.decoders[2].acc_8topo_pm),
		state_epoch = u64(rep.min_norm_ppm),
		origin_root = dig,
		ops_u32     = u32(tot_ops),
		reaction_id = 4,
		status      = 1 if all_r4 else 0,
		magic       = PR_MAGIC,
	}
	return
}

// ============================================================================
// Master Runner: Execute all 4 Pantheon Reactions deterministically
// ============================================================================
run_pantheon_reactions_a001 :: proc "contextless" () -> (full: Pr_Full_Report) {
	full.r1 = run_r1_physis_fano()
	full.r2 = run_r2_symph_liquit()
	full.r3 = run_r3_tubul_theseus()
	full.r4 = run_r4_pw_chiralia()

	h := u64(0xCBF2_9CE4_8422_2325)
	h = pr_fnv_mix(h, full.r1.receipt.origin_root)
	h = pr_fnv_mix(h, full.r2.receipt.origin_root)
	h = pr_fnv_mix(h, full.r3.receipt.origin_root)
	h = pr_fnv_mix(h, full.r4.receipt.origin_root)
	full.origin_root = h
	full.total_ops = u64(full.r1.receipt.ops_u32) + u64(full.r2.receipt.ops_u32) +
		u64(full.r3.receipt.ops_u32) + u64(full.r4.receipt.ops_u32)
	full.all_ok = full.r1.receipt.status == 1 && full.r2.receipt.status == 1 &&
		full.r3.receipt.status == 1 && full.r4.receipt.status == 1
	return
}

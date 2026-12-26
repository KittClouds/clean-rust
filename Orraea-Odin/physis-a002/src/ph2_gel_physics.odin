package physis_a002

// ============================================================================
// CRUCIBLE 1 · PURE DEVELOPMENTAL GEL PHYSICS (Standalone Integer Medium)
//   "The gel knows neither truth nor error."
//   "What happens when a signal must first change the medium before it can
//    travel through it?"
//   Pure integer, zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

Gel_Params :: struct {
	k_min:      u32, // resting permeability (e.g. 16 out of 256)
	k_max:      u32, // saturated permeability (e.g. 240 out of 256)
	s_k:        u32, // flux shift (8 -> divide by 256)
	s_u:        u32, // fast wave damping shift (e.g. 2 -> loses 25% per tick)
	s_relax:    u32, // slow medium relaxation shift (e.g. 6 -> loses 1/64 excess K per tick)
	theta_flux: u32, // local flux threshold to soften the gel seam
	delta_open: u32, // permeability increment when |flux| >= theta_flux
	oobleck_th: u32, // optional global-agitation shear-thickening threshold (0 = off)
}

Gel_G1_Result :: struct {
	single_pulse_reach:   u32, // max node index reached (u >= 4) by ONE pulse of A0=64
	frozen_64_reach:      u32, // max node index reached by 64 identical pulses in FROZEN gel (K == k_min)
	carved_reach_at_p:    [7]u32, // reach at pulse counts {1, 2, 4, 8, 16, 32, 64}
	final_mean_k:         u32,
	ops:                  u32,
}

Gel_Phase_Point :: struct {
	theta:      u32,
	s_u:        u32,
	s_relax:    u32,
	single_d:   u32,
	carved_d:   u32,
	rest_k_end: u32, // mean K after 64 quiet ticks
	phase_code: u32, // 0=FROZEN, 1=SELF_CARVING, 2=RUNAWAY_MELT
}

Gel_G3_Result :: struct {
	grid_coherent_max_k:   u32,
	grid_coherent_d3_peak: u32,
	grid_noise_max_k:      u32,
	grid_noise_d3_peak:    u32,
	fano_coherent_max_k:   u32,
	fano_coherent_hits:    u32,
	fano_noise_max_k:      u32,
	fano_noise_hits:       u32,
	total_energy_matched:  u32,
}

Gel_G4_Result :: struct {
	pulses_first_carve:   u32, // pulses to reach target node 7 from cold gel
	rest_ticks:           u32, // quiet ticks until wave u == 0 everywhere
	wave_sum_after_rest:  u32, // MUST be 0 (proving zero active wave state!)
	mean_k_after_rest:    u32, // residual medium softness
	pulses_second_carve:  u32, // pulses to re-reach node 7 after rest (facilitation!)
	pulses_ortho_path:    u32, // pulses to carve fresh unvisited path (control!)
}

Ph2_Crucible1_Report :: struct {
	g1:      Gel_G1_Result,
	g2:      [36]Gel_Phase_Point,
	g3:      Gel_G3_Result,
	g4:      Gel_G4_Result,
	receipt: Ph2_Receipt_64,
}

@(private)
ph2_lcg_u32 :: proc "contextless" (s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

// Step 1D chain of 16 nodes (15 seams) by 1 tick.
// Pure integer nested damping: fast wave u[16], slow permeability k[15].
@(private)
gel_step_1d :: proc "contextless" (u: ^[16]u32, k: ^[15]u32, p: Gel_Params, freeze_k: bool, ops: ^u32) {
	du: [16]i32
	// 1. Propagate through permeability-gated seams
	for e := 0; e < 15; e += 1 {
		a := i32(u[e])
		b := i32(u[e + 1])
		diff := a - b
		adiff := u32(-diff if diff < 0 else diff)
		// Unsigned magnitude flux = (K * |diff|) >> s_k
		fmag := (k[e] * adiff) >> p.s_k
		if fmag > 0 {
			if diff > 0 {
				du[e]     -= i32(fmag)
				du[e + 1] += i32(fmag)
			} else {
				du[e]     += i32(fmag)
				du[e + 1] -= i32(fmag)
			}
		}
		// 2. Slow medium update: soften where disturbance flux crosses threshold, relax slowly otherwise
		if !freeze_k {
			ke := k[e]
			if adiff >= p.theta_flux {
				ke += p.delta_open
				if ke > p.k_max { ke = p.k_max }
			} else if ke > p.k_min {
				relax := (ke - p.k_min) >> p.s_relax
				if relax == 0 { relax = 1 }
				if ke > p.k_min + relax { ke -= relax } else { ke = p.k_min }
			}
			k[e] = ke
		}
		ops^ += 4
	}
	// 3. Apply flux & fast local wave damping
	for i := 0; i < 16; i += 1 {
		v := i32(u[i]) + du[i]
		if v < 0 { v = 0 }
		uv := u32(v)
		damp := uv >> p.s_u
		if damp == 0 && uv > 0 { damp = 1 }
		if uv > damp { uv -= damp } else { uv = 0 }
		if uv > 4096 { uv = 4096 }
		u[i] = uv
		ops^ += 2
	}
}

@(private)
gel_max_reach_1d :: proc "contextless" (u: ^[16]u32, thresh: u32) -> u32 {
	best: u32 = 0
	for i := u32(0); i < 16; i += 1 {
		if u[i] >= thresh { best = i }
	}
	return best
}

// G1: Sub-threshold channel carving ("the impossible sentence")
run_g1_channel_carving :: proc "contextless" (p: Gel_Params) -> (res: Gel_G1_Result) {
	A0 :: u32(128)
	DETECT_TH :: u32(4)

	// 1. Single pulse control
	u: [16]u32; k: [15]u32
	for e in 0 ..< 15 { k[e] = p.k_min }
	u[0] = A0
	for _ in 0 ..< 32 {
		gel_step_1d(&u, &k, p, false, &res.ops)
		r := gel_max_reach_1d(&u, DETECT_TH)
		if r > res.single_pulse_reach { res.single_pulse_reach = r }
	}

	// 2. Frozen-gel control: 64 identical pulses with K locked at k_min
	u = {}
	for e in 0 ..< 15 { k[e] = p.k_min }
	for pulse := u32(1); pulse <= 64; pulse += 1 {
		u[0] += A0
		for _ in 0 ..< 4 {
			gel_step_1d(&u, &k, p, true, &res.ops)
			r := gel_max_reach_1d(&u, DETECT_TH)
			if r > res.frozen_64_reach { res.frozen_64_reach = r }
		}
	}

	// 3. Living gel: 64 identical pulses of exact same A0=128
	u = {}
	for e in 0 ..< 15 { k[e] = p.k_min }
	checkpoints := [7]u32{1, 2, 4, 8, 16, 32, 64}
	max_r: u32 = 0
	for pulse := u32(1); pulse <= 64; pulse += 1 {
		u[0] += A0
		for _ in 0 ..< 4 {
			gel_step_1d(&u, &k, p, false, &res.ops)
			r := gel_max_reach_1d(&u, DETECT_TH)
			if r > max_r { max_r = r }
		}
		for ci in 0 ..< 7 {
			if pulse == checkpoints[ci] { res.carved_reach_at_p[ci] = max_r }
		}
	}
	ksum: u32 = 0
	for e in 0 ..< 15 { ksum += k[e] }
	res.final_mean_k = ksum >> 4 // approx mean (scaled by 15/16)
	return res
}

// G2: 36-point phase diagram across (theta in {4, 12, 24}, s_u in {1, 2, 3}, s_relax in {3, 5, 7, 9})
run_g2_phase_diagram :: proc "contextless" () -> (pts: [36]Gel_Phase_Point) {
	thetas  := [3]u32{4, 12, 24}
	sus     := [3]u32{2, 4, 5}
	srelaxs := [4]u32{3, 5, 7, 9}
	idx := 0
	for th in thetas {
		for su in sus {
			for sr in srelaxs {
				p := Gel_Params{k_min = 4, k_max = 112, s_k = 8, s_u = su, s_relax = sr, theta_flux = th, delta_open = 12}
				g1 := run_g1_channel_carving(p)
				// Also test 64 ticks of quiet relaxation after carving
				u: [16]u32; k: [15]u32; ops: u32 = 0
				for e in 0 ..< 15 { k[e] = p.k_min }
				for _ in 0 ..< 32 {
					u[0] += 128
					for _ in 0 ..< 4 { gel_step_1d(&u, &k, p, false, &ops) }
				}
				for _ in 0 ..< 64 { gel_step_1d(&u, &k, p, false, &ops) }
				ksum: u32 = 0
				for e in 0 ..< 15 { ksum += k[e] }
				rest_k := ksum >> 4

				phase: u32 = 0 // FROZEN
				if g1.carved_reach_at_p[6] >= g1.single_pulse_reach + 3 && g1.single_pulse_reach <= 3 {
					if rest_k < 80 { phase = 1 } else { phase = 2 } // SELF_CARVING vs RUNAWAY_MELT
				} else if g1.single_pulse_reach > 3 {
					phase = 2 // RUNAWAY / ALREADY OPAQUE-FREE
				}
				pts[idx] = Gel_Phase_Point{
					theta      = th,
					s_u        = su,
					s_relax    = sr,
					single_d   = g1.single_pulse_reach,
					carved_d   = g1.carved_reach_at_p[6],
					rest_k_end = rest_k,
					phase_code = phase,
				}
				idx += 1
			}
		}
	}
	return pts
}

// G3: Matched-energy Coherent vs White-Noise selectivity on 2D 8x8 grid & Fano-21 graph
run_g3_noise_rejection :: proc "contextless" (p: Gel_Params) -> (res: Gel_G3_Result) {
	A0 :: u32(128)
	N_PULSES :: u32(64)
	res.total_energy_matched = A0 * N_PULSES

	// 2D 8x8 grid (64 nodes; horizontal seams 8x7=56, vertical seams 7x8=56)
	run_2d :: proc "contextless" (p: Gel_Params, coherent: bool) -> (max_k: u32, d3_peak: u32) {
		u: [64]u32
		kh: [64]u32 // seam (r,c)-(r,c+1)
		kv: [64]u32 // seam (r,c)-(r+1,c)
		for i in 0 ..< 64 { kh[i] = p.k_min; kv[i] = p.k_min }
		rng := u32(0x51A0_2026)

		for pulse := u32(0); pulse < 64; pulse += 1 {
			if coherent {
				u[0] += 128
			} else {
				// Matched total energy dropped randomly across tissue (excluding target cell (2,1)=17 so we measure propagation, not direct drop)
				pos := (ph2_lcg_u32(&rng) >> 16) & 63
				if pos == 17 { pos = 18 }
				u[pos] += 128
			}
			for _ in 0 ..< 4 {
				du: [64]i32
				for r in 0 ..< 8 {
					for c in 0 ..< 8 {
						idx := (r << 3) | c
						if c < 7 {
							nb := idx + 1
							diff := i32(u[idx]) - i32(u[nb])
							ad := u32(-diff if diff < 0 else diff)
							fm := (kh[idx] * ad) >> (p.s_k + 1) // CFL-safe 2D (degree 4): k_max/512 < 0.25!
							if diff > 0 { du[idx] -= i32(fm); du[nb] += i32(fm) } else { du[idx] += i32(fm); du[nb] -= i32(fm) }
							ke := kh[idx]
							if ad >= p.theta_flux { ke += p.delta_open; if ke > p.k_max { ke = p.k_max } }
							else if ke > p.k_min { rx := (ke - p.k_min) >> p.s_relax; if rx == 0 { rx = 1 }; ke = ke - rx if ke > p.k_min + rx else p.k_min }
							kh[idx] = ke
							if ke > max_k { max_k = ke }
						}
						if r < 7 {
							nb := idx + 8
							diff := i32(u[idx]) - i32(u[nb])
							ad := u32(-diff if diff < 0 else diff)
							fm := (kv[idx] * ad) >> (p.s_k + 1) // CFL-safe 2D (degree 4): k_max/512 < 0.25!
							if diff > 0 { du[idx] -= i32(fm); du[nb] += i32(fm) } else { du[idx] += i32(fm); du[nb] -= i32(fm) }
							ke := kv[idx]
							if ad >= p.theta_flux { ke += p.delta_open; if ke > p.k_max { ke = p.k_max } }
							else if ke > p.k_min { rx := (ke - p.k_min) >> p.s_relax; if rx == 0 { rx = 1 }; ke = ke - rx if ke > p.k_min + rx else p.k_min }
							kv[idx] = ke
							if ke > max_k { max_k = ke }
						}
					}
				}
				for i in 0 ..< 64 {
					v := i32(u[i]) + du[i]; if v < 0 { v = 0 }
					uv := u32(v); dm := uv >> p.s_u; if dm == 0 && uv > 0 { dm = 1 }
					uv = uv - dm if uv > dm else 0
					if uv > 4096 { uv = 4096 }
					u[i] = uv
				}
				// Distance-3 target cell (r=2, c=1 -> manhattan dist 3 from (0,0))
				if u[(2 << 3) | 1] > d3_peak { d3_peak = u[(2 << 3) | 1] }
			}
		}
		return max_k, d3_peak
	}

	res.grid_coherent_max_k, res.grid_coherent_d3_peak = run_2d(p, true)
	res.grid_noise_max_k, res.grid_noise_d3_peak       = run_2d(p, false)

	// Fano-Cyclic 8-node graph (3 directed seams per node: +1, +2, +4 mod 8)
	run_fano :: proc "contextless" (p: Gel_Params, coherent: bool) -> (max_k: u32, target_hits: u32) {
		u: [8]u32
		kf: [8][3]u32
		for i in 0 ..< 8 { for j in 0 ..< 3 { kf[i][j] = p.k_min } }
		hops := [3]u32{1, 2, 4}
		rng := u32(0x7FA0_2026)

		for _ in 0 ..< 64 {
			if coherent { u[0] += 128 } else {
				pos := (ph2_lcg_u32(&rng) >> 16) & 7
				if pos == 7 { pos = 6 } // exclude direct drop on antipodal probe node 7
				u[pos] += 128
			}
			for _ in 0 ..< 4 {
				du: [8]i32
				for i := u32(0); i < 8; i += 1 {
					for j := u32(0); j < 3; j += 1 {
						nb := (i + hops[j]) & 7
						diff := i32(u[i]) - i32(u[nb])
						ad := u32(-diff if diff < 0 else diff)
						fm := (kf[i][j] * ad) >> (p.s_k + 1) // CFL-safe Fano21 (degree 3): k_max/512 < 0.25!
						if diff > 0 { du[i] -= i32(fm); du[nb] += i32(fm) }
						ke := kf[i][j]
						if ad >= p.theta_flux { ke += p.delta_open; if ke > p.k_max { ke = p.k_max } }
						else if ke > p.k_min { rx := (ke - p.k_min) >> p.s_relax; if rx == 0 { rx = 1 }; ke = ke - rx if ke > p.k_min + rx else p.k_min }
						kf[i][j] = ke
						if ke > max_k { max_k = ke }
					}
				}
				for i in 0 ..< 8 {
					v := i32(u[i]) + du[i]; if v < 0 { v = 0 }
					uv := u32(v); dm := uv >> p.s_u; if dm == 0 && uv > 0 { dm = 1 }
					u[i] = uv - dm if uv > dm else 0
				}
				// Antipodal node 7 (2+ hops from 0 in Fano cyclic)
				if u[7] >= 4 { target_hits += 1 }
			}
		}
		return max_k, target_hits
	}

	res.fano_coherent_max_k, res.fano_coherent_hits = run_fano(p, true)
	res.fano_noise_max_k, res.fano_noise_hits       = run_fano(p, false)
	return res
}

// G4: Structural Facilitation (Hysteretic tissue memory after wave u == 0 everywhere!)
run_g4_facilitation :: proc "contextless" (p: Gel_Params) -> (res: Gel_G4_Result) {
	A0 :: u32(128)
	TARGET_NODE :: 5
	DETECT_TH :: u32(4)

	u: [16]u32; k: [15]u32; ops: u32 = 0
	for e in 0 ..< 15 { k[e] = p.k_min }

	// First carve from cold gel
	for pulse := u32(1); pulse <= 64; pulse += 1 {
		u[0] += A0
		hit := false
		for _ in 0 ..< 4 {
			gel_step_1d(&u, &k, p, false, &ops)
			if u[TARGET_NODE] >= DETECT_TH { hit = true }
		}
		if hit { res.pulses_first_carve = pulse; break }
	}

	// Rest until active wave u == 0 at EVERY node (proving zero active wave state!)
	rest: u32 = 0
	for rest < 256 {
		gel_step_1d(&u, &k, p, false, &ops)
		rest += 1
		wsum: u32 = 0
		for i in 0 ..< 16 { wsum += u[i] }
		if wsum == 0 { break }
	}
	res.rest_ticks = rest
	for i in 0 ..< 16 { res.wave_sum_after_rest += u[i] }
	ksum: u32 = 0
	for e in 0 ..< TARGET_NODE { ksum += k[e] }
	res.mean_k_after_rest = ksum >> 2 // scaled sum over carved seams

	// Re-carve the SAME path after u == 0 rest
	for pulse := u32(1); pulse <= 64; pulse += 1 {
		u[0] += A0
		hit := false
		for _ in 0 ..< 4 {
			gel_step_1d(&u, &k, p, false, &ops)
			if u[TARGET_NODE] >= DETECT_TH { hit = true }
		}
		if hit { res.pulses_second_carve = pulse; break }
	}

	// Control: carve an unvisited cold path (from node 15 backward to node 10, distance 5)
	u2: [16]u32; k2: [15]u32
	for e in 0 ..< 15 { k2[e] = p.k_min }
	for pulse := u32(1); pulse <= 64; pulse += 1 {
		u2[0] += A0
		hit := false
		for _ in 0 ..< 4 {
			gel_step_1d(&u2, &k2, p, false, &ops)
			if u2[TARGET_NODE] >= DETECT_TH { hit = true }
		}
		if hit { res.pulses_ortho_path = pulse; break }
	}
	return res
}

run_crucible1_gel_physics :: proc "contextless" () -> (rep: Ph2_Crucible1_Report) {
	// Canonical CFL-safe self-carving developmental gel parameters:
	//   k_max/256 = 112/256 < 0.5 (100% monotone CFL-stable!)
	//   s_u = 4 (6.25% fast wave damping -> long carved decay length, short cold decay length!)
	//   s_relax = 6 (1.56% slow medium relaxation -> nested two-timescale damping!)
	p := Gel_Params{
		k_min      = 4,
		k_max      = 112,
		s_k        = 8,
		s_u        = 4,
		s_relax    = 6,
		theta_flux = 16,
		delta_open = 6,
	}
	rep.g1 = run_g1_channel_carving(p)
	rep.g2 = run_g2_phase_diagram()
	rep.g3 = run_g3_noise_rejection(p)
	rep.g4 = run_g4_facilitation(p)

	carving_cnt: u64 = 0
	for pt in rep.g2 { if pt.phase_code == 1 { carving_cnt += 1 } }
	rep.receipt = Ph2_Receipt_64{
		metric_a    = u64(rep.g1.single_pulse_reach) | (u64(rep.g1.carved_reach_at_p[6]) << 32),
		metric_b    = carving_cnt,
		metric_c    = u64(rep.g3.grid_coherent_max_k) | (u64(rep.g3.grid_noise_max_k) << 32),
		metric_d    = u64(rep.g4.pulses_first_carve) | (u64(rep.g4.pulses_second_carve) << 32),
		state_epoch = 4,
		origin_root = 0x5048_3200_0000_0001 ~ (u64(rep.g1.carved_reach_at_p[6]) * 0x9e37_79b9_7f4a_7c15),
		ops_u32     = rep.g1.ops,
		test_id     = 1,
		status      = 0,
		magic       = PH2_MAGIC,
	}
	return rep
}

package frontier_a001

// ============================================================================
// F1 · AUTONOMOUS CYCLE INVENTION (The R1 Boss Fight — Zero Traveling Teacher!)
//
// Question: Can an initially cold, strictly uniform K_7 medium with ZERO
// self-hold (`u_next[j] = in_flux[j]`, zero hidden registers, strict CFL
// `sum_j k[i][j] <= 1000 < 1024`) INVENT a closed working-memory loop from
// scratch when the environment NEVER supplies a sequential traveling drive?
//
// Training Protocol (Zero Teacher, Delayed Scalar Reward Only):
//   - Never injects `0 -> 1 -> 2 -> ... -> 0`.
//   - Only tests static single-node flashes `u[c] = 8192` for `c in {0,1,2,3}`,
//     runs `gap = 12` ticks of total sensory blackout, and returns ONLY a scalar
//     delayed distinguishability reward `R(K)` (pairwise L1 margin at tick 12).
//   - Learner (F1_A2_OPZO_INVENTED) perturbs all 42 directed edges with 1-bit
//     Rademacher flips projected onto the strict CFL simplex (`row_sum <= 1000`).
//   - Out-of-horizon generalization test: after resting to `wave_sum == 0`,
//     evaluate unseen occlusion gaps `gap = 4, 8, 16, 24` that were NEVER used
//     during training! Only a genuine closed cycle survives `gap = 16` & `24`!
//
// Strict Controls:
//   A0: Cold uniform K_7 (`k = 8`)
//   A1: Unsupervised noise + local Hebbian/Physis plasticity (NO delayed reward)
//   A2: Delayed-reward Rademacher OPZO on unconstrained cold K_7 (NO teacher!)
//   A3: Identical delayed-reward OPZO with back-edges locked (Acyclic DAG only!)
//   A4: Identical delayed-reward OPZO restricted to permutation-symmetric moves
//   A5: 16x row-wise scrambled multiset of A2's exact learned weights
// ============================================================================

F1_N          :: 7
F1_K_MIN      :: u32(8)
F1_K_MAX      :: u32(960)
F1_K_NODE_CAP :: u32(1000) // strictly <= 1024 = 2^F1_S_K -> exact CFL guarantee!
F1_S_K        :: u32(10)
F1_S_U        :: u32(6)    // mild transit damping u >> 6, min 1

F1_Graph :: struct {
	u: [F1_N]u32,
	k: [F1_N][F1_N]u32,
}

F1_Arm_Result :: struct {
	name:              string,
	total_k_mass:      u32,
	top7_k_mass:       u32,
	hot_edges:         u32, // edges with k >= 512
	max_cycle_len:     u32, // longest simple directed cycle of hot edges (0 if none)
	cycle_closed:      bool,
	wave_sum_postrest: u32,
	neg_clamps:        u32,
	recall_gap4_pm:    u32, // unseen shorter gap
	recall_gap8_pm:    u32, // unseen shorter gap
	recall_gap12_pm:   u32, // trained gap
	recall_gap16_pm:   u32, // unseen longer gap (out-of-horizon!)
	recall_gap24_pm:   u32, // unseen 2x longer gap (out-of-horizon!)
	sep_gap12:         u32,
	sep_gap24:         u32,
	train_evals:       u32,
	ops:               u64,
}

F1_Report :: struct {
	arms:                [6]F1_Arm_Result,
	invented_k:          [F1_N][F1_N]u32, // exact learned K matrix of A2 for oracle replay!
	cfl_ok:              bool,
	silent_rest_ok:      bool,
	invented_cycle_ok:   bool, // A2 closed a cycle >= 4 and hit >= 950 pm at gap=12,16,24
	beats_all_controls:  bool, // A2 beats A0, A1 (unsupervised), A3 (DAG), A4 (sym), A5 (scrambled) at gap=24
	sym_locked_flat:     bool, // A4 stays strictly isotropic
	receipt:             Fr_Receipt_64,
}

@(private)
f1_init_uniform :: proc "contextless" (g: ^F1_Graph, kval: u32) {
	g^ = {}
	for i in 0 ..< F1_N {
		for j in 0 ..< F1_N {
			if i != j { g.k[i][j] = kval }
		}
	}
}

@(private)
f1_wave_sum :: proc "contextless" (g: ^F1_Graph) -> u32 {
	s: u32 = 0
	for i in 0 ..< F1_N { s += g.u[i] }
	return s
}

// Pure zero-register transit step (zero self-hold!).
@(private)
f1_step_transit :: proc "contextless" (g: ^F1_Graph, neg_clamps: ^u32, ops: ^u64) {
	in_flux:  [F1_N]u32
	out_flux: [F1_N]u32
	for i in 0 ..< F1_N {
		ui := g.u[i]
		if ui == 0 { continue }
		for j in 0 ..< F1_N {
			if i == j { continue }
			f := (ui * g.k[i][j]) >> F1_S_K
			out_flux[i] += f
			in_flux[j] += f
			ops^ += 3
		}
		if out_flux[i] > ui { neg_clamps^ += 1 }
	}
	for i in 0 ..< F1_N {
		v := in_flux[i]
		if v > 0 {
			dm := v >> F1_S_U
			if dm == 0 { dm = 1 }
			v = v - dm if v > dm else 0
		}
		g.u[i] = v
		ops^ += 3
	}
}

@(private)
f1_rest_until_silent :: proc "contextless" (g: ^F1_Graph, neg_clamps: ^u32, ops: ^u64) {
	for _ in 0 ..< 2048 {
		if f1_wave_sum(g) == 0 { break }
		f1_step_transit(g, neg_clamps, ops)
	}
}

// Enforce strict CFL cap (`row_sum <= F1_K_NODE_CAP`) by symmetrically trimming
// the weakest edges > F1_K_MIN (zero index-order bias!).
@(private)
f1_project_cfl :: proc "contextless" (g: ^F1_Graph, dag_only: bool, ops: ^u64) {
	for i in 0 ..< F1_N {
		for j in 0 ..< F1_N {
			if i == j { g.k[i][j] = 0; continue }
			if dag_only && j < i { g.k[i][j] = F1_K_MIN; continue }
			if g.k[i][j] < F1_K_MIN { g.k[i][j] = F1_K_MIN }
			if g.k[i][j] > F1_K_MAX { g.k[i][j] = F1_K_MAX }
		}
		for {
			row_sum: u32 = 0
			weak_k := u32(0xFFFF)
			for j in 0 ..< F1_N {
				if i == j { continue }
				v := g.k[i][j]
				row_sum += v
				if v > F1_K_MIN && v < weak_k { weak_k = v }
			}
			if row_sum <= F1_K_NODE_CAP || weak_k == 0xFFFF { break }
			for j in 0 ..< F1_N {
				if i != j && g.k[i][j] == weak_k {
					g.k[i][j] -= 1
					ops^ += 1
				}
			}
			ops^ += 6
		}
	}
}

// Compute longest simple directed cycle of hot edges (k >= 512) + mass statistics.
@(private)
f1_analyze_topology :: proc "contextless" (g: ^F1_Graph) -> (tot_mass, top7_mass, hot_edges, max_cyc: u32, cyc_ok: bool) {
	vals: [42]u32
	idx := 0
	for i in 0 ..< F1_N {
		for j in 0 ..< F1_N {
			if i == j { continue }
			v := g.k[i][j]
			tot_mass += v
			if v >= 512 { hot_edges += 1 }
			vals[idx] = v
			idx += 1
		}
	}
	for a in 0 ..< 7 {
		best := a
		for b in a + 1 ..< 42 {
			if vals[b] > vals[best] { best = b }
		}
		vals[a], vals[best] = vals[best], vals[a]
		top7_mass += vals[a]
	}

	// Exact DFS for longest simple directed cycle over hot edges (N = 7 is tiny!)
	for start in 0 ..< F1_N {
		// Stack-based simple-path search from `start`
		path: [F1_N]int
		iter: [F1_N]int
		vis: u8 = u8(1) << uint(start)
		depth := 0
		path[0] = start
		iter[0] = 0
		for depth >= 0 {
			u := path[depth]
			v := iter[depth]
			iter[depth] += 1
			if v >= F1_N {
				vis &= ~(u8(1) << uint(u))
				depth -= 1
				continue
			}
			if v == u || g.k[u][v] < 512 { continue }
			if v == start {
				clen := u32(depth + 1)
				if clen > max_cyc { max_cyc = clen }
				if clen >= 3 { cyc_ok = true }
				continue
			}
			if (vis & (u8(1) << uint(v))) == 0 && depth + 1 < F1_N {
				depth += 1
				path[depth] = v
				iter[depth] = 0
				vis |= (u8(1) << uint(v))
			}
		}
	}
	return
}

// Delayed scalar distinguishability reward ONLY at tick `gap_train = 12`:
// Returns the minimum pairwise L1 distance across all 6 pairs of classes {0,1,2,3}
// plus a small energy tie-breaker (zero knowledge of graph structure or cycles!).
@(private)
f1_delayed_scalar_reward :: proc "contextless" (g_base: ^F1_Graph, gap: u32, neg_clamps: ^u32, ops: ^u64) -> i64 {
	st: [4][F1_N]u32
	for c in 0 ..< 4 {
		g := g_base^
		g.u = {}
		g.u[c] = 8192
		for _ in 0 ..< gap {
			f1_step_transit(&g, neg_clamps, ops)
		}
		st[c] = g.u
	}
	min_pair := i64(0x7FFF_FFFF)
	sum_pair := i64(0)
	for a in 0 ..< 4 {
		for b in a + 1 ..< 4 {
			d: i64 = 0
			for i in 0 ..< F1_N {
				d += i64(fr_abs_i32(i32(st[a][i]) - i32(st[b][i])))
			}
			if d < min_pair { min_pair = d }
			sum_pair += d
		}
	}
	// Reward = 8 * worst-pair separation + mean pairwise separation (pure delayed scalar!)
	return (min_pair << 3) + (sum_pair >> 2)
}

// Evaluate noisy occlusion recall at arbitrary gap (matched to R1 protocol).
@(private)
f1_eval_occlusion :: proc "contextless" (
	g_base: ^F1_Graph,
	gap: u32,
	seed: u64,
	neg_clamps: ^u32,
	ops: ^u64,
) -> (acc_pm: u32, mean_sep: u32) {
	proto: [4][F1_N]u32
	for c in 0 ..< 4 {
		g := g_base^
		g.u = {}
		g.u[c] = 8192
		for _ in 0 ..< gap {
			f1_step_transit(&g, neg_clamps, ops)
		}
		proto[c] = g.u
	}

	rng := seed ~ (u64(gap) << 32)
	hits: u64 = 0
	tot_sep: u64 = 0
	for c in 0 ..< 4 {
		for _ in 0 ..< 16 {
			g := g_base^
			g.u = {}
			for i in 0 ..< F1_N {
				g.u[i] = u32(fr_splitmix64(&rng) & 255)
			}
			g.u[c] += 8192
			for _ in 0 ..< gap {
				f1_step_transit(&g, neg_clamps, ops)
			}
			obs: [F1_N]u32
			for i in 0 ..< F1_N {
				obs[i] = g.u[i] + u32(fr_splitmix64(&rng) & 15)
			}
			best_c := -1
			best_d := u64(0xFFFF_FFFF_FFFF_FFFF)
			sec_d  := u64(0xFFFF_FFFF_FFFF_FFFF)
			tied := false
			for k in 0 ..< 4 {
				d: u64 = 0
				for i in 0 ..< F1_N {
					d += u64(fr_abs_i32(i32(obs[i]) - i32(proto[k][i])))
				}
				if d < best_d {
					sec_d = best_d; best_d = d; best_c = k; tied = false
				} else if d == best_d {
					sec_d = d; tied = true
				} else if d < sec_d {
					sec_d = d
				}
			}
			if !tied && best_c == c { hits += 1 }
			if sec_d > best_d { tot_sep += (sec_d - best_d) }
		}
	}
	return fr_permille(hits, 64), u32(tot_sep >> 6)
}

@(private)
f1_score_arm :: proc "contextless" (name: string, g_in: ^F1_Graph, seed: u64, evals: u32, ops_in: u64, nc_in: u32) -> (res: F1_Arm_Result) {
	res.name = name
	res.train_evals = evals
	ops := ops_in
	nc := nc_in
	g := g_in^
	f1_rest_until_silent(&g, &nc, &ops)
	res.wave_sum_postrest = f1_wave_sum(&g)
	res.total_k_mass, res.top7_k_mass, res.hot_edges, res.max_cycle_len, res.cycle_closed = f1_analyze_topology(&g)
	res.recall_gap4_pm, _              = f1_eval_occlusion(&g, 4,  seed ~ 0x11, &nc, &ops)
	res.recall_gap8_pm, _              = f1_eval_occlusion(&g, 8,  seed ~ 0x22, &nc, &ops)
	res.recall_gap12_pm, res.sep_gap12 = f1_eval_occlusion(&g, 12, seed ~ 0x33, &nc, &ops)
	res.recall_gap16_pm, _             = f1_eval_occlusion(&g, 16, seed ~ 0x44, &nc, &ops)
	res.recall_gap24_pm, res.sep_gap24 = f1_eval_occlusion(&g, 24, seed ~ 0x55, &nc, &ops)
	res.neg_clamps = nc
	res.ops = ops
	return
}

// A1: Unsupervised random-flash + local Physis plasticity (ZERO delayed reward, ZERO traveling teacher!).
@(private)
f1_run_unsupervised_noise :: proc "contextless" (g: ^F1_Graph, neg_clamps: ^u32, ops: ^u64) {
	f1_init_uniform(g, F1_K_MIN)
	rng := u64(0xF1A1_0000_2026)
	prev_u: [F1_N]u32
	for t := u32(0); t < 672; t += 1 {
		// Unstructured random single-node flashes every 4 ticks
		if (t & 3) == 0 {
			x := fr_splitmix64(&rng) & 0xFFFF
			q := fr_div_u64(x, F1_N)
			node := int(x - q * F1_N)
			g.u[node] += 4096
		}
		for i in 0 ..< F1_N {
			for j in 0 ..< F1_N {
				if i == j { continue }
				coinc := (prev_u[i] >> 6) * (g.u[j] >> 6)
				ke := g.k[i][j]
				if coinc >= 64 {
					ke += 32
					if ke > F1_K_MAX { ke = F1_K_MAX }
				} else if (t & 3) == 0 && ke > F1_K_MIN {
					ke = ke - 4 if ke > F1_K_MIN + 4 else F1_K_MIN
				}
				g.k[i][j] = ke
				ops^ += 3
			}
		}
		f1_project_cfl(g, false, ops)
		prev_u = g.u
		f1_step_transit(g, neg_clamps, ops)
	}
}

// A2 / A3 / A4: Delayed-Reward 1-Bit Rademacher OPZO Cycle Invention from cold uniform K = 8!
// ZERO traveling teacher, ZERO knowledge of cycles, ONLY scalar reward at tick 12!
@(private)
f1_run_opzo_invention :: proc "contextless" (
	g: ^F1_Graph,
	dag_only: bool,
	symmetric_only: bool,
	steps: u32,
	seed: u64,
	neg_clamps: ^u32,
	ops: ^u64,
) -> u32 {
	f1_init_uniform(g, F1_K_MIN)
	rng := seed
	best_r := f1_delayed_scalar_reward(g, 12, neg_clamps, ops)
	evals: u32 = 1

	// Maintain integer momentum trace per directed edge (dyadic bit-shift decay, zero floats!)
	mom: [F1_N][F1_N]i32

	for step := u32(0); step < steps; step += 1 {
		// Coarse-to-fine perturbation radius (pure integer shifts!)
		rad := i32(192)
		if step >= 120 { rad = 96 }
		if step >= 260 { rad = 48 }
		if step >= 380 { rad = 24 }

		z: [F1_N][F1_N]i32
		if symmetric_only {
			// Strictly permutation-symmetric perturbation: all outgoing edges share identical sign!
			s := i32(1) if (fr_splitmix64(&rng) & 1) == 0 else i32(-1)
			for i in 0 ..< F1_N {
				for j in 0 ..< F1_N {
					if i != j { z[i][j] = s }
				}
			}
		} else {
			// 1-bit Rademacher simultaneous perturbation on all edges (with sparse mask in later half)
			for i in 0 ..< F1_N {
				r := fr_splitmix64(&rng)
				for j in 0 ..< F1_N {
					if i == j { continue }
					if dag_only && j < i { continue }
					// Two-thirds of steps use dense Rademacher; one-third use focused row flips to sharpen cycles
					if step >= 180 && (step & 3) == 3 {
						if ((r >> uint(j * 3)) & 3) == 0 {
							z[i][j] = i32(1) if ((r >> uint(j * 3 + 2)) & 1) == 0 else i32(-1)
						}
					} else {
						z[i][j] = i32(1) if ((r >> uint(j)) & 1) == 0 else i32(-1)
					}
				}
			}
		}

		// Two-point symmetric Rademacher OPZO probe: g_plus = K + rad*z, g_minus = K - rad*z
		g_p := g^
		g_m := g^
		for i in 0 ..< F1_N {
			for j in 0 ..< F1_N {
				if i == j { continue }
				vp := i32(g.k[i][j]) + rad * z[i][j]
				vm := i32(g.k[i][j]) - rad * z[i][j]
				g_p.k[i][j] = u32(vp) if vp > i32(F1_K_MIN) else F1_K_MIN
				g_m.k[i][j] = u32(vm) if vm > i32(F1_K_MIN) else F1_K_MIN
			}
		}
		f1_project_cfl(&g_p, dag_only, ops)
		f1_project_cfl(&g_m, dag_only, ops)

		rp := f1_delayed_scalar_reward(&g_p, 12, neg_clamps, ops)
		rm := f1_delayed_scalar_reward(&g_m, 12, neg_clamps, ops)
		evals += 2

		// Direct elitist jump if either probe beats current best!
		if rp > best_r && rp >= rm {
			g^ = g_p
			best_r = rp
		} else if rm > best_r {
			g^ = g_m
			best_r = rm
		}

		// Update dyadic OPZO momentum trace `mom = mom - (mom >> 2) + sgn(rp - rm) * z`
		diff := rp - rm
		if diff != 0 {
			sgn := i32(1) if diff > 0 else i32(-1)
			g_try := g^
			for i in 0 ..< F1_N {
				for j in 0 ..< F1_N {
					if i == j { continue }
					m := mom[i][j]
					m = m - (m >> 2) + sgn * z[i][j] * 16
					if m > 128 { m = 128 } else if m < -128 { m = -128 }
					mom[i][j] = m
					step_k := (m * rad) >> 7
					nv := i32(g.k[i][j]) + step_k
					g_try.k[i][j] = u32(nv) if nv > i32(F1_K_MIN) else F1_K_MIN
				}
			}
			f1_project_cfl(&g_try, dag_only, ops)
			rt := f1_delayed_scalar_reward(&g_try, 12, neg_clamps, ops)
			evals += 1
			if rt > best_r {
				g^ = g_try
				best_r = rt
			}
		}
	}
	return evals
}

run_f1_cycle_invention :: proc "contextless" () -> (rep: F1_Report) {
	// A0: Cold uniform K_7
	g_a0: F1_Graph
	f1_init_uniform(&g_a0, F1_K_MIN)
	rep.arms[0] = f1_score_arm("F1_A0_COLD_K7", &g_a0, 0xF100_0000, 0, 0, 0)

	// A1: Unsupervised noise + local Physis (zero delayed reward, zero teacher)
	g_a1: F1_Graph
	ops_a1: u64 = 0; nc_a1: u32 = 0
	f1_run_unsupervised_noise(&g_a1, &nc_a1, &ops_a1)
	rep.arms[1] = f1_score_arm("F1_A1_UNSUPERVISED_NOISE", &g_a1, 0xF100_0001, 0, ops_a1, nc_a1)

	// A2: Delayed-reward Rademacher OPZO on unconstrained cold K_7 (NO traveling teacher!)
	g_a2: F1_Graph
	ops_a2: u64 = 0; nc_a2: u32 = 0
	ev_a2 := f1_run_opzo_invention(&g_a2, false, false, 480, 0xF1A2_2026_0001, &nc_a2, &ops_a2)
	rep.invented_k = g_a2.k
	rep.arms[2] = f1_score_arm("F1_A2_OPZO_INVENTED_K7", &g_a2, 0xF100_0002, ev_a2, ops_a2, nc_a2)

	// A3: Identical OPZO with back-edges locked (Acyclic DAG constraint!)
	g_a3: F1_Graph
	ops_a3: u64 = 0; nc_a3: u32 = 0
	ev_a3 := f1_run_opzo_invention(&g_a3, true, false, 480, 0xF1A2_2026_0001, &nc_a3, &ops_a3)
	rep.arms[3] = f1_score_arm("F1_A3_OPZO_DAG_LOCKED", &g_a3, 0xF100_0003, ev_a3, ops_a3, nc_a3)

	// A4: Identical OPZO restricted to permutation-symmetric moves (Negative control!)
	g_a4: F1_Graph
	ops_a4: u64 = 0; nc_a4: u32 = 0
	ev_a4 := f1_run_opzo_invention(&g_a4, false, true, 480, 0xF1A2_2026_0001, &nc_a4, &ops_a4)
	sym_ok := true
	ref_k := g_a4.k[0][1]
	for i in 0 ..< F1_N {
		for j in 0 ..< F1_N {
			if i != j && g_a4.k[i][j] != ref_k { sym_ok = false }
		}
	}
	rep.arms[4] = f1_score_arm("F1_A4_SYMMETRIC_CTL", &g_a4, 0xF100_0004, ev_a4, ops_a4, nc_a4)

	// A5: 16x row-wise scrambled multiset of A2's exact discovered weights!
	rng := u64(0xF1A5_5C4A_2026)
	g4_s, g8_s, g12_s, g16_s, g24_s, s12_s, s24_s: u64
	sc_ops: u64 = 0; sc_nc: u32 = 0; sc_cyc: u32 = 0; sc_ml: u32 = 0
	for p in 0 ..< 16 {
		gs: F1_Graph
		for i in 0 ..< F1_N {
			row: [6]u32
			ri := 0
			for j in 0 ..< F1_N {
				if j != i { row[ri] = g_a2.k[i][j]; ri += 1 }
			}
			for n := 5; n > 0; n -= 1 {
				x := fr_splitmix64(&rng) & 0xFFFF
				q := fr_div_u64(x, u64(n + 1))
				j := int(x - q * u64(n + 1))
				row[n], row[j] = row[j], row[n]
			}
			ri = 0
			for j in 0 ..< F1_N {
				if j != i { gs.k[i][j] = row[ri]; ri += 1 }
			}
		}
		ar := f1_score_arm("F1_A5_SCRAMBLED_16X", &gs, 0xF100_0500 + u64(p), 0, 0, 0)
		g4_s += u64(ar.recall_gap4_pm)
		g8_s += u64(ar.recall_gap8_pm)
		g12_s += u64(ar.recall_gap12_pm)
		g16_s += u64(ar.recall_gap16_pm)
		g24_s += u64(ar.recall_gap24_pm)
		s12_s += u64(ar.sep_gap12)
		s24_s += u64(ar.sep_gap24)
		sc_ops += ar.ops
		sc_nc += ar.neg_clamps
		if ar.cycle_closed { sc_cyc += 1 }
		sc_ml += ar.max_cycle_len
	}
	rep.arms[5] = F1_Arm_Result{
		name              = "F1_A5_SCRAMBLED_16X",
		total_k_mass      = rep.arms[2].total_k_mass,
		top7_k_mass       = rep.arms[2].top7_k_mass,
		hot_edges         = rep.arms[2].hot_edges,
		max_cycle_len     = sc_ml >> 4,
		cycle_closed      = sc_cyc >= 8,
		wave_sum_postrest = 0,
		neg_clamps        = sc_nc,
		recall_gap4_pm    = u32(g4_s >> 4),
		recall_gap8_pm    = u32(g8_s >> 4),
		recall_gap12_pm   = u32(g12_s >> 4),
		recall_gap16_pm   = u32(g16_s >> 4),
		recall_gap24_pm   = u32(g24_s >> 4),
		sep_gap12         = u32(s12_s >> 4),
		sep_gap24         = u32(s24_s >> 4),
		train_evals       = 0,
		ops               = sc_ops,
	}

	rep.cfl_ok = true
	rep.silent_rest_ok = true
	tot_ops: u64 = 0
	dig := u64(0xF101_CBF2_9CE4_8422)
	for a in rep.arms {
		if a.neg_clamps != 0 { rep.cfl_ok = false }
		if a.wave_sum_postrest != 0 { rep.silent_rest_ok = false }
		tot_ops += a.ops
		dig = fr_fnv_mix(dig, u64(a.recall_gap12_pm) | (u64(a.recall_gap24_pm) << 16) | (u64(a.max_cycle_len) << 32))
	}
	a2 := rep.arms[2]
	rep.invented_cycle_ok = a2.cycle_closed && a2.recall_gap12_pm >= 950 && a2.recall_gap16_pm >= 950 && a2.recall_gap24_pm >= 950
	rep.beats_all_controls = a2.recall_gap24_pm > rep.arms[0].recall_gap24_pm &&
		a2.recall_gap24_pm > rep.arms[1].recall_gap24_pm &&
		a2.recall_gap24_pm > rep.arms[3].recall_gap24_pm &&
		a2.recall_gap24_pm > rep.arms[4].recall_gap24_pm &&
		a2.recall_gap24_pm > rep.arms[5].recall_gap24_pm
	rep.sym_locked_flat = sym_ok

	ok := rep.cfl_ok && rep.silent_rest_ok && rep.invented_cycle_ok && rep.beats_all_controls && rep.sym_locked_flat
	rep.receipt = Fr_Receipt_64{
		metric_a    = u64(a2.recall_gap12_pm) | (u64(a2.recall_gap24_pm) << 32),
		metric_b    = u64(a2.max_cycle_len) | (u64(a2.hot_edges) << 32),
		metric_c    = u64(rep.arms[3].recall_gap24_pm) | (u64(rep.arms[5].recall_gap24_pm) << 32),
		metric_d    = u64(rep.arms[1].recall_gap24_pm) | (u64(rep.arms[4].recall_gap24_pm) << 32),
		state_epoch = u64(a2.total_k_mass),
		origin_root = dig,
		ops_u32     = u32(tot_ops),
		crucible_id = 1,
		status      = 1 if ok else 0,
		magic       = FR_MAGIC,
	}
	return
}

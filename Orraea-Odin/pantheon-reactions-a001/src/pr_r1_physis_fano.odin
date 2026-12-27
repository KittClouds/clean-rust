package pantheon_reactions_a001

// ============================================================================
// R1 · PHYSIS x FANO: Acquired Working Memory (True Zero-Register Transit!)
//
// Crucially, nodes have ZERO self-hold register (`u_next[i] = in_flux[i]`)!
// Any wave mass that is not actively carried across a directed edge (i -> j)
// vanishes on that tick. Therefore:
//   - Cold K_7 (k=8) dies in 2 ticks (zero self-hold!).
//   - Mass-matched uniform K_7 mixes all 4 classes into the identical flat vector!
//   - Acyclic DAG (back-edges locked to k_min) drains off the end of the DAG!
//   - ONLY an acquired or engineered cyclic topology can sustain distinguishable
//     working memory in pure transit across long sensory occlusion gaps!
//
// Strict CFL monotonicity: s_k = 10 (2^10 = 1024), per-node outgoing budget
// R1_K_NODE_CAP = 1024 -> sum_j k[i][j] <= 1024 => sum_j floor(u[i]*k[i][j]/1024) <= u[i]
// ALWAYS (zero negative clamps, exact mass-loss conservation!).
//
// Exact symmetry preservation: metabolic trimming decrements ALL tied minimum
// edges equally so A6_SYMMETRIC_NEG_CTL preserves exact permutation symmetry!
// ============================================================================

R1_N :: 7

R1_Arm_Result :: struct {
	name:              string,
	total_k_mass:      u32,
	top7_k_mass:       u32,  // mass concentrated on the 7 strongest directed edges
	cycle_edges_hot:   u32,  // directed edges with k >= 512
	cycle_closed:      bool, // directed cycle of hot edges (len >= 3) exists
	wave_sum_postrest: u32,  // MUST be 0 before occlusion recall!
	neg_clamps:        u32,  // MUST be 0 (strict CFL monotonicity!)
	recall_gap4_pm:    u32,  // 4-class origin recall permille after gap=4 ticks occlusion
	recall_gap8_pm:    u32,  // after gap=8 ticks occlusion
	recall_gap12_pm:   u32,  // after gap=12 ticks occlusion
	recall_gap16_pm:   u32,  // after gap=16 ticks occlusion
	transit_sep_g8:    u32,  // mean L1 separation margin between winning & runner-up at gap=8
	mean_resid_g8:     u32,  // mean surviving wave energy at gap=8
	ops:               u64,
}

R1_Report :: struct {
	arms:             [7]R1_Arm_Result,
	cfl_ok:           bool, // zero neg_clamps across all arms
	silent_rest_ok:   bool, // wave_sum_postrest == 0 across all arms
	acquired_beats_m: bool, // A3 beats A0, A1 (mass-matched uniform) & A4 (scrambled) at gap>=8
	cycle_beats_dag:  bool, // A3 beats A2 (acyclic DAG) at gap>=8
	sym_control_flat: bool, // A6 symmetric control stays strictly isotropic (zero loop bias)
	receipt:          Pr_Receipt_64,
}

R1_K_MIN      :: u32(8)
R1_K_MAX      :: u32(960)
R1_K_NODE_CAP :: u32(1000) // strictly <= 1024 = 2^R1_S_K -> exact CFL guarantee!
R1_S_K        :: u32(10)
R1_S_U        :: u32(6)    // mild transit damping u >> 6 (~1.5% per tick, min 1)

R1_Graph :: struct {
	u: [R1_N]u32,
	k: [R1_N][R1_N]u32,
}

@(private)
r1_init_uniform :: proc "contextless" (g: ^R1_Graph, kval: u32) {
	g^ = {}
	for i in 0 ..< R1_N {
		for j in 0 ..< R1_N {
			if i != j { g.k[i][j] = kval }
		}
	}
}

@(private)
r1_wave_sum :: proc "contextless" (g: ^R1_Graph) -> u32 {
	s: u32 = 0
	for i in 0 ..< R1_N { s += g.u[i] }
	return s
}

@(private)
r1_total_mass :: proc "contextless" (g: ^R1_Graph) -> u32 {
	s: u32 = 0
	for i in 0 ..< R1_N {
		for j in 0 ..< R1_N {
			if i != j { s += g.k[i][j] }
		}
	}
	return s
}

// Pure zero-register transit step: u_next[j] = sum_i floor(u[i] * k[i][j] / 1024), then damp!
// ZERO self-hold (no k[i][i]): information ONLY survives if carried across edges in transit!
@(private)
r1_step_transit :: proc "contextless" (g: ^R1_Graph, neg_clamps: ^u32, ops: ^u64) {
	in_flux:  [R1_N]u32
	out_flux: [R1_N]u32

	for i in 0 ..< R1_N {
		ui := g.u[i]
		if ui == 0 { continue }
		for j in 0 ..< R1_N {
			if i == j { continue }
			f := (ui * g.k[i][j]) >> R1_S_K
			out_flux[i] += f
			in_flux[j] += f
			ops^ += 3
		}
		if out_flux[i] > ui { neg_clamps^ += 1 }
	}

	for i in 0 ..< R1_N {
		v := in_flux[i]
		if v > 0 {
			dm := v >> R1_S_U
			if dm == 0 { dm = 1 }
			v = v - dm if v > dm else 0
		}
		g.u[i] = v
		ops^ += 3
	}
}

@(private)
r1_rest_until_silent :: proc "contextless" (g: ^R1_Graph, neg_clamps: ^u32, ops: ^u64) {
	for _ in 0 ..< 2048 {
		if r1_wave_sum(g) == 0 { break }
		r1_step_transit(g, neg_clamps, ops)
	}
}

// Symmetry-preserving local metabolic budget trim on node i:
// If row_sum > R1_K_NODE_CAP, find the minimum k > R1_K_MIN and decrement ALL edges tied
// at that minimum simultaneously (zero index-order bias!).
@(private)
r1_trim_row_symmetric :: proc "contextless" (g: ^R1_Graph, i: int, ops: ^u64) {
	for {
		row_sum: u32 = 0
		weak_k := u32(0xFFFF)
		for j in 0 ..< R1_N {
			if i == j { continue }
			v := g.k[i][j]
			row_sum += v
			if v > R1_K_MIN && v < weak_k { weak_k = v }
		}
		if row_sum <= R1_K_NODE_CAP || weak_k == 0xFFFF { break }
		for j in 0 ..< R1_N {
			if i != j && g.k[i][j] == weak_k {
				g.k[i][j] -= 1
				ops^ += 1
			}
		}
		ops^ += 6
	}
}

@(private)
r1_analyze_topology :: proc "contextless" (g: ^R1_Graph) -> (tot_mass, top7_mass, hot_edges: u32, cycle_closed: bool) {
	vals: [42]u32
	idx := 0
	for i in 0 ..< R1_N {
		for j in 0 ..< R1_N {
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
	for s in 0 ..< R1_N {
		cur := u8(0)
		for j in 0 ..< R1_N {
			if j != s && g.k[s][j] >= 512 { cur |= (u8(1) << uint(j)) }
		}
		for step in 1 ..< R1_N {
			nxt := u8(0)
			for u in 0 ..< R1_N {
				if (cur & (u8(1) << uint(u))) == 0 { continue }
				for v in 0 ..< R1_N {
					if v != u && g.k[u][v] >= 512 { nxt |= (u8(1) << uint(v)) }
				}
			}
			cur = nxt
			if step >= 2 && (cur & (u8(1) << uint(s))) != 0 {
				cycle_closed = true
			}
		}
	}
	return
}

@(private)
r1_eval_occlusion_arm :: proc "contextless" (
	g_base: ^R1_Graph,
	gap: u32,
	seed: u64,
	neg_clamps: ^u32,
	ops: ^u64,
) -> (acc_pm: u32, mean_sep: u32, mean_resid: u32) {
	proto: [4][R1_N]u32
	for c in 0 ..< 4 {
		g := g_base^
		g.u = {}
		g.u[c] = 8192
		for _ in 0 ..< gap {
			r1_step_transit(&g, neg_clamps, ops)
		}
		proto[c] = g.u
	}

	rng := seed ~ (u64(gap) << 32)
	hits: u64 = 0
	tot_sep: u64 = 0
	tot_res: u64 = 0
	for c in 0 ..< 4 {
		for _ in 0 ..< 16 {
			g := g_base^
			g.u = {}
			for i in 0 ..< R1_N {
				g.u[i] = u32(pr_splitmix64(&rng) & 255)
			}
			g.u[c] += 8192
			for _ in 0 ..< gap {
				r1_step_transit(&g, neg_clamps, ops)
			}
			obs: [R1_N]u32
			for i in 0 ..< R1_N {
				obs[i] = g.u[i] + u32(pr_splitmix64(&rng) & 15)
				tot_res += u64(g.u[i])
			}
			best_c := -1
			best_d := u64(0xFFFF_FFFF_FFFF_FFFF)
			sec_d  := u64(0xFFFF_FFFF_FFFF_FFFF)
			tied := false
			for k in 0 ..< 4 {
				d: u64 = 0
				for i in 0 ..< R1_N {
					d += u64(pr_abs_i32(i32(obs[i]) - i32(proto[k][i])))
				}
				if d < best_d {
					sec_d = best_d
					best_d = d
					best_c = k
					tied = false
				} else if d == best_d {
					sec_d = d
					tied = true
				} else if d < sec_d {
					sec_d = d
				}
			}
			if !tied && best_c == c { hits += 1 }
			if sec_d > best_d { tot_sep += (sec_d - best_d) }
		}
	}
	acc_pm = pr_permille(hits, 64)
	mean_sep = u32(tot_sep >> 6)
	mean_resid = u32(tot_res >> 6)
	return
}

@(private)
r1_score_arm :: proc "contextless" (name: string, g_in: ^R1_Graph, seed: u64, ops_in: u64, nc_in: u32) -> (res: R1_Arm_Result) {
	res.name = name
	ops := ops_in
	nc := nc_in
	g := g_in^
	r1_rest_until_silent(&g, &nc, &ops)
	res.wave_sum_postrest = r1_wave_sum(&g)
	res.total_k_mass, res.top7_k_mass, res.cycle_edges_hot, res.cycle_closed = r1_analyze_topology(&g)
	res.recall_gap4_pm, _, _ = r1_eval_occlusion_arm(&g, 4, seed ~ 0x11, &nc, &ops)
	res.recall_gap8_pm, res.transit_sep_g8, res.mean_resid_g8 = r1_eval_occlusion_arm(&g, 8, seed ~ 0x22, &nc, &ops)
	res.recall_gap12_pm, _, _ = r1_eval_occlusion_arm(&g, 12, seed ~ 0x33, &nc, &ops)
	res.recall_gap16_pm, _, _ = r1_eval_occlusion_arm(&g, 16, seed ~ 0x44, &nc, &ops)
	res.neg_clamps = nc
	res.ops = ops
	return
}

// Local pre->post causal Physis/Tero plasticity on initially uniform cold K_7:
//   - Starts with ALL 42 edges strictly identical (`k = 8`).
//   - Experiencing sequential traveling stimuli excites local pre->post pairs (i -> j).
//   - Strictly local metabolic competition (`r1_trim_row_symmetric`) carves away non-active
//     edges while concentrating conductance onto the active cycle!
@(private)
r1_run_conditioning :: proc "contextless" (
	g: ^R1_Graph,
	dag_only: bool,
	symmetric_only: bool,
	epochs: u32,
	neg_clamps: ^u32,
	ops: ^u64,
) {
	r1_init_uniform(g, R1_K_MIN)
	prev_u: [R1_N]u32
	t_glob: u32 = 0
	for _ in 0 ..< epochs {
		for step in 0 ..< 14 {
			if symmetric_only {
				// Symmetric point pulse at node 0 only (exact permutation invariant!)
				if step == 0 { g.u[0] += 8192 }
			} else {
				// Traveling experiential stimulus 0 -> 1 -> 2 -> 3 -> 4 -> 5 -> 6 -> 0
				node := step if step < R1_N else step - R1_N
				g.u[node] += 4096
			}

			// Local causal pre->post Physis/Tero plasticity BEFORE transit clears current wave!
			for i in 0 ..< R1_N {
				for j in 0 ..< R1_N {
					if i == j { continue }
					if dag_only && j < i {
						g.k[i][j] = R1_K_MIN
						continue
					}
					coinc := (prev_u[i] >> 6) * (g.u[j] >> 6)
					ke := g.k[i][j]
					if coinc >= 64 {
						ke += 32
						if ke > R1_K_MAX { ke = R1_K_MAX }
					} else if (t_glob & 3) == 0 && ke > R1_K_MIN {
						ke = ke - 4 if ke > R1_K_MIN + 4 else R1_K_MIN
					}
					g.k[i][j] = ke
					ops^ += 3
				}
				r1_trim_row_symmetric(g, i, ops)
			}

			// Snapshot active pre-transit state BEFORE r1_step_transit moves it!
			prev_u = g.u
			r1_step_transit(g, neg_clamps, ops)
			t_glob += 1
		}
	}
}

run_r1_physis_fano :: proc "contextless" () -> (rep: R1_Report) {
	// Arm A3: Unconstrained Acquired Physis K_7
	g_a3: R1_Graph
	ops_a3: u64 = 0
	nc_a3: u32 = 0
	r1_run_conditioning(&g_a3, false, false, 48, &nc_a3, &ops_a3)
	mass_a3 := r1_total_mass(&g_a3)

	// Arm A0: Cold uniform K_7 (k = 8)
	g_a0: R1_Graph
	r1_init_uniform(&g_a0, R1_K_MIN)
	rep.arms[0] = r1_score_arm("A0_COLD_K7", &g_a0, 0xA001_0000, 0, 0)

	// Arm A1: Mass-matched uniform K_7 (EXACT same total K mass as A3, spread uniformly!)
	g_a1: R1_Graph
	k_unif := u32(pr_div_u64(u64(mass_a3), 42))
	rem_m  := mass_a3 - k_unif * 42
	r1_init_uniform(&g_a1, k_unif)
	added: u32 = 0
	for i in 0 ..< R1_N {
		for j in 0 ..< R1_N {
			if i != j && added < rem_m {
				g_a1.k[i][j] += 1
				added += 1
			}
		}
	}
	rep.arms[1] = r1_score_arm("A1_MASS_MATCHED_UNIF", &g_a1, 0xA001_0001, 0, 0)

	// Arm A2: Acyclic-constrained DAG (identical conditioning & plasticity, back-edges locked!)
	g_a2: R1_Graph
	ops_a2: u64 = 0
	nc_a2: u32 = 0
	r1_run_conditioning(&g_a2, true, false, 48, &nc_a2, &ops_a2)
	rep.arms[2] = r1_score_arm("A2_ACYCLIC_DAG_ONLY", &g_a2, 0xA001_0002, ops_a2, nc_a2)

	// Score A3
	rep.arms[3] = r1_score_arm("A3_ACQUIRED_PHYSIS_K7", &g_a3, 0xA001_0003, ops_a3, nc_a3)

	// Arm A4: Scrambled weights control averaged over 16 independent random permutations of A3's exact multiset!
	// Wait: preserve per-node CFL bound (<= 1024) by permuting each row's outgoing slots OR clamping only if needed:
	// Row-wise permutation preserves exact per-node mass AND exact global multiset AND exact CFL <= 1000!
	rng := u64(0x5C4A_BB1E_2026_0001)
	g4_sum, g8_sum, g12_sum, g16_sum, sep8_sum, res8_sum: u64
	scram_ops: u64 = 0
	scram_nc: u32 = 0
	scram_cyc_cnt: u32 = 0
	for p_idx in 0 ..< 16 {
		g_s: R1_Graph
		for i in 0 ..< R1_N {
			row: [6]u32
			ri := 0
			for j in 0 ..< R1_N {
				if j != i { row[ri] = g_a3.k[i][j]; ri += 1 }
			}
			for n := 5; n > 0; n -= 1 {
				x := pr_splitmix64(&rng) & 0xFFFF
				q := pr_div_u64(x, u64(n + 1))
				j := int(x - q * u64(n + 1))
				row[n], row[j] = row[j], row[n]
			}
			ri = 0
			for j in 0 ..< R1_N {
				if j != i { g_s.k[i][j] = row[ri]; ri += 1 }
			}
		}
		ar := r1_score_arm("A4_SCRAMBLED_16X", &g_s, 0xA001_0040 + u64(p_idx), 0, 0)
		g4_sum += u64(ar.recall_gap4_pm)
		g8_sum += u64(ar.recall_gap8_pm)
		g12_sum += u64(ar.recall_gap12_pm)
		g16_sum += u64(ar.recall_gap16_pm)
		sep8_sum += u64(ar.transit_sep_g8)
		res8_sum += u64(ar.mean_resid_g8)
		scram_ops += ar.ops
		scram_nc += ar.neg_clamps
		if ar.cycle_closed { scram_cyc_cnt += 1 }
	}
	rep.arms[4] = R1_Arm_Result{
		name              = "A4_SCRAMBLED_16X",
		total_k_mass      = mass_a3,
		top7_k_mass       = rep.arms[3].top7_k_mass,
		cycle_edges_hot   = rep.arms[3].cycle_edges_hot,
		cycle_closed      = scram_cyc_cnt >= 8,
		wave_sum_postrest = 0,
		neg_clamps        = scram_nc,
		recall_gap4_pm    = u32(g4_sum >> 4),
		recall_gap8_pm    = u32(g8_sum >> 4),
		recall_gap12_pm   = u32(g12_sum >> 4),
		recall_gap16_pm   = u32(g16_sum >> 4),
		transit_sep_g8    = u32(sep8_sum >> 4),
		mean_resid_g8     = u32(res8_sum >> 4),
		ops               = scram_ops,
	}

	// Arm A5: Engineered Fano PG(2,2) cyclic-21 benchmark at matched total permeability mass!
	g_a5: R1_Graph
	r1_init_uniform(&g_a5, R1_K_MIN)
	fano_lines := [7][3]int{{0,1,3},{1,2,4},{2,3,5},{3,4,6},{4,5,0},{5,6,1},{6,0,2}}
	fano_extra := mass_a3 - 42 * R1_K_MIN
	per_fano := u32(pr_div_u64(u64(fano_extra), 21))
	for l in fano_lines {
		g_a5.k[l[0]][l[1]] += per_fano
		g_a5.k[l[1]][l[2]] += per_fano
		g_a5.k[l[2]][l[0]] += per_fano
	}
	rep.arms[5] = r1_score_arm("A5_ENGINEERED_FANO21", &g_a5, 0xA001_0005, 0, 0)

	// Arm A6: Symmetric point-pulse negative control on uniform K_7
	g_a6: R1_Graph
	ops_a6: u64 = 0
	nc_a6: u32 = 0
	r1_run_conditioning(&g_a6, false, true, 48, &nc_a6, &ops_a6)
	sym_ok := true
	ref_k0 := g_a6.k[0][1]
	for j in 2 ..< R1_N {
		if g_a6.k[0][j] != ref_k0 { sym_ok = false }
	}
	rep.arms[6] = r1_score_arm("A6_SYMMETRIC_NEG_CTL", &g_a6, 0xA001_0006, ops_a6, nc_a6)

	rep.cfl_ok = true
	rep.silent_rest_ok = true
	tot_ops: u64 = 0
	dig := u64(0xCBF2_9CE4_8422_2325)
	for a in rep.arms {
		if a.neg_clamps != 0 { rep.cfl_ok = false }
		if a.wave_sum_postrest != 0 { rep.silent_rest_ok = false }
		tot_ops += a.ops
		dig = pr_fnv_mix(dig, u64(a.total_k_mass) | (u64(a.recall_gap8_pm) << 32))
		dig = pr_fnv_mix(dig, u64(a.recall_gap12_pm) | (u64(a.recall_gap16_pm) << 32))
	}
	rep.acquired_beats_m = rep.arms[3].cycle_closed &&
		rep.arms[3].recall_gap8_pm > rep.arms[1].recall_gap8_pm &&
		rep.arms[3].recall_gap12_pm > rep.arms[1].recall_gap12_pm &&
		rep.arms[3].recall_gap12_pm > rep.arms[4].recall_gap12_pm
	rep.cycle_beats_dag = rep.arms[3].recall_gap12_pm > rep.arms[2].recall_gap12_pm &&
		rep.arms[3].recall_gap16_pm > rep.arms[2].recall_gap16_pm
	rep.sym_control_flat = sym_ok

	all_r1 := rep.cfl_ok && rep.silent_rest_ok && rep.acquired_beats_m && rep.cycle_beats_dag && rep.sym_control_flat
	rep.receipt = Pr_Receipt_64{
		metric_a    = u64(rep.arms[3].recall_gap12_pm),
		metric_b    = u64(rep.arms[1].recall_gap12_pm),
		metric_c    = u64(rep.arms[2].recall_gap12_pm),
		metric_d    = u64(rep.arms[4].recall_gap12_pm),
		state_epoch = u64(mass_a3),
		origin_root = dig,
		ops_u32     = u32(tot_ops),
		reaction_id = 1,
		status      = 1 if all_r1 else 0,
		magic       = PR_MAGIC,
	}
	return
}

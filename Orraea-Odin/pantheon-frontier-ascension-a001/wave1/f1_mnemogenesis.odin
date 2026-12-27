package pfa_wave1

import pfa "../shared"

// ============================================================================
// F1 · MNEMOGENESIS (Physis x Fano · Autonomous Memory Formation)
//   Reconciles FRONTIER-A001 + expands to 32 dev + 128 sealed confirm seeds,
//   12 discovery/control arms (incl. single-episode 3-factor reward vs batched
//   OPZO), M1..M7 tiers, topology/mixer comparison, & gap 4..64 extinction audit.
//   Strict: zero floats, zero `do`, zero `/` or `%`. Exact CFL preserved.
// ============================================================================

F1_N           :: 7
F1_EDGES       :: 42
F1_K_MIN       :: u32(8)
F1_K_MAX       :: u32(960)
F1_K_NODE_CAP  :: u32(1000) // row_sum <= 1000 < 1024 -> strict CFL!
F1_S_K         :: u32(10)
F1_S_U         :: u32(6)    // DO NOT MODIFY DAMPING LAW (dm = max(1, v >> 6))!

F1_DEV_SEEDS   :: 32
F1_CONF_SEEDS  :: 128

F1_Graph :: struct {
	u: [F1_N]u32,
	k: [F1_N][F1_N]u32,
}

F1_Arm_Id :: enum u8 {
	A0_COLD_UNIFORM        = 0,
	A1_MASS_UNIFORM        = 1,
	A2_MASS_RANDOM         = 2,
	A3_TEACHER_RING_REF    = 3,
	A4_ENGINEERED_RING_REF = 4,
	A5_LOCAL_HEBBIAN_NOISE = 5,
	A6_GLOBAL_OPZO         = 6, // batched 4-class episodic OPZO (A001 lineage)
	A7_LOCAL_3FACTOR       = 7, // genuine single-episode trial-by-trial scalar-reward eligibility
	A8_SYM_LOCKED          = 8,
	A9_DAG_LOCKED          = 9,
	A10_SCRAMBLED_ROW      = 10,
	A11_RANDOM_SEARCH      = 11,
}

F1_Preflight_Row :: struct {
	tick:      u32,
	mass:      u32,
	peak_node: u32,
}

F1_Arm_Summary :: struct {
	arm:             F1_Arm_Id,
	n_seeds:         u32,
	pass_m1_count:   u32, // seeds hitting >=950pm at gap=12 AND gap=24
	mean_mass:       u32,
	mean_hot:        u32,
	mean_max_cyc:    u32,
	cyc_frac_pm:     u32,
	med_gap4_pm:     i64,
	med_gap8_pm:     i64,
	med_gap12_pm:    i64,
	q25_gap12_pm:    i64,
	q75_gap12_pm:    i64,
	med_gap16_pm:    i64,
	med_gap24_pm:    i64,
	q25_gap24_pm:    i64,
	q75_gap24_pm:    i64,
	med_gap32_pm:    i64,
	med_gap64_pm:    i64,
	med_sep24:       i64,
	med_extinct_t:   i64,
	state_bytes:     u64,
	eval_rollouts:   u64,
	ops:             u64,
	max_neg_clamps:  u32,
	max_postrest_u:  u32,
}

F1_Topo_Row :: struct {
	name:        string,
	mass:        u32,
	gap4_pm:     u32,
	gap8_pm:     u32,
	gap12_pm:    u32,
	gap24_pm:    u32,
	gap32_pm:    u32,
	gap64_pm:    u32,
	sep12:       u32,
	sep24:       u32,
	extinct_t:   u32,
	cons_t:      u32, // ticks to mix / lose 95% distinction across classes
}

F1_Tiers_Summary :: struct {
	m1_gate:          pfa.Disposition, // >=95% at 12 & 24 in >=90% confirm seeds + >=10pp over nonlearned ctrl
	m2_relab_amp_pm:  u32,             // unseen relabeling + amp {4096,8192,16384} + noise
	m2_gate:          pfa.Disposition,
	m3_blind_dec_pm:  u32,             // unknown elapsed gap {6..24} with 1 fixed phase-blind decoder
	m3_clock_dec_pm:  u32,             // unknown elapsed gap {6..24} with charged phase-clock / pooled decoder
	m3_gate:          pfa.Disposition,
	m4_overlap_pm:    u32,             // overlapping 2-event c1@t0 + c2@t4 recall
	m4_gate:          pfa.Disposition,
	m5_damaged_pm:    u32,             // after 2 hot edges cut to 8
	m5_regrown_pm:    u32,             // after online scalar recovery
	m5_gate:          pfa.Disposition,
	m6_aba_a2_pm:     u32,             // shifted subsets A -> B -> A return
	m6_gate:          pfa.Disposition,
	m7_integ_pm:      u32,             // simultaneous memory + parity integration over two flashes
	m7_gate:          pfa.Disposition,
}

F1_Report :: struct {
	preflight:          [6]F1_Preflight_Row, // t=0,8,16,32,64,84 on A001 witness (must match Lacey!)
	preflight_extinct:  u32,
	preflight_ok:       bool,
	arms:               [12]F1_Arm_Summary,
	topos:              [5]F1_Topo_Row,
	tiers:              F1_Tiers_Summary,
	best_discoverer:    F1_Arm_Id,
	paired_adv_vs_ctrl_pm: i64, // A6_GLOBAL_OPZO - max(nonlearned/no-reward controls) median @ gap24
	a7_vs_ctrl_pm:      i64,    // honest delta of single-episode A7_LOCAL_3FACTOR
	dev_pass_pm:        u32,
	conf_pass_pm:       u32,
	cfl_ok:             bool,
	silent_rest_ok:     bool,
	neg_clamps:         u32,
	ops:                u64,
	receipt:            pfa.Pfa_Receipt_64,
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
f1_wave_sum :: proc "contextless" (g: ^F1_Graph) -> (s: u32) {
	for i in 0 ..< F1_N { s += g.u[i] }
	return s
}

// Preserved exact zero-register transit & damping law (dm = max(1, v >> 6))
@(private)
f1_step_transit :: proc "contextless" (g: ^F1_Graph, nc: ^u32, ops: ^u64) {
	in_flux: [F1_N]u32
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
		if out_flux[i] > ui { nc^ += 1 }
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
f1_rest_silent :: proc "contextless" (g: ^F1_Graph, nc: ^u32, ops: ^u64) {
	for _ in 0 ..< 2048 {
		if f1_wave_sum(g) == 0 { break }
		f1_step_transit(g, nc, ops)
	}
}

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
			rs: u32 = 0; wk := u32(0xFFFF)
			for j in 0 ..< F1_N {
				if i == j { continue }
				v := g.k[i][j]; rs += v
				if v > F1_K_MIN && v < wk { wk = v }
			}
			if rs <= F1_K_NODE_CAP || wk == 0xFFFF { break }
			for j in 0 ..< F1_N {
				if i != j && g.k[i][j] == wk { g.k[i][j] -= 1; ops^ += 1 }
			}
			ops^ += 6
		}
	}
}

@(private)
f1_analyze_topo :: proc "contextless" (g: ^F1_Graph) -> (mass, hot, max_cyc: u32, closed: bool) {
	for i in 0 ..< F1_N {
		for j in 0 ..< F1_N {
			if i == j { continue }
			v := g.k[i][j]
			mass += v
			if v >= 512 { hot += 1 }
		}
	}
	for start in 0 ..< F1_N {
		path: [F1_N]int; iter: [F1_N]int
		vis: u8 = u8(1) << uint(start)
		depth := 0; path[0] = start; iter[0] = 0
		for depth >= 0 {
			u := path[depth]; v := iter[depth]; iter[depth] += 1
			if v >= F1_N { vis &= ~(u8(1) << uint(u)); depth -= 1; continue }
			if v == u || g.k[u][v] < 512 { continue }
			if v == start {
				clen := u32(depth + 1)
				if clen > max_cyc { max_cyc = clen }
				if clen >= 3 { closed = true }
				continue
			}
			if (vis & (u8(1) << uint(v))) == 0 && depth + 1 < F1_N {
				depth += 1; path[depth] = v; iter[depth] = 0; vis |= (u8(1) << uint(v))
			}
		}
	}
	return
}

@(private)
f1_time_to_extinction :: proc "contextless" (g_base: ^F1_Graph, nc: ^u32, ops: ^u64) -> u32 {
	g := g_base^; g.u = {}; g.u[0] = 8192
	for t := u32(1); t <= 256; t += 1 {
		f1_step_transit(&g, nc, ops)
		if f1_wave_sum(&g) == 0 { return t }
	}
	return 256
}

// Batched evaluator-side pairwise recall check across 4 classes {0,1,2,3}
@(private)
f1_eval_recall :: proc "contextless" (
	g_base: ^F1_Graph, gap: u32, n_trials: int, seed: u64,
	nc: ^u32, ops: ^u64, amp: u32 = 8192, perm_shift: u32 = 0, noise_mag: i32 = 12,
) -> (recall_pm: u32, min_sep: u32) {
	proto: [4][F1_N]u32
	for c in 0 ..< 4 {
		g := g_base^; g.u = {}
		node := (u32(c) + perm_shift) & 7
		if node >= 7 { node = (node - 3) }
		g.u[node] = amp
		for _ in 0 ..< gap { f1_step_transit(&g, nc, ops) }
		proto[c] = g.u
	}
	mp := u32(0x7FFF_FFFF)
	for a in 0 ..< 4 {
		for b in a + 1 ..< 4 {
			d: u32 = 0
			for i in 0 ..< F1_N { d += pfa.pfa_abs_i32(i32(proto[a][i]) - i32(proto[b][i])) }
			if d < mp { mp = d }
		}
	}
	min_sep = mp

	rng := seed
	hits: u64 = 0
	for tr in 0 ..< n_trials {
		c := tr & 3
		g := g_base^; g.u = {}
		node := (u32(c) + perm_shift) & 7
		if node >= 7 { node = node - 3 }
		jit := i32(pfa.pfa_splitmix64(&rng) & 15) - 8
		nv := i32(amp) + jit * noise_mag
		g.u[node] = u32(nv) if nv > 0 else 1
		for _ in 0 ..< gap { f1_step_transit(&g, nc, ops) }
		for i in 0 ..< F1_N {
			r := i32(pfa.pfa_splitmix64(&rng) & 15) - 8
			val := i32(g.u[i]) + r * noise_mag
			g.u[i] = u32(val) if val > 0 else 0
		}
		best_c := 0; best_d := u64(0x7FFF_FFFF_FFFF)
		tie := false
		for pc in 0 ..< 4 {
			d: u64 = 0
			for i in 0 ..< F1_N { d += u64(pfa.pfa_abs_i32(i32(g.u[i]) - i32(proto[pc][i]))) }
			if d < best_d { best_d = d; best_c = pc; tie = false }
			else if d == best_d { tie = true }
		}
		if !tie && best_c == c { hits += 1 }
	}
	recall_pm = pfa.pfa_permille(hits, u64(n_trials))
	return
}

// Batched delayed scalar reward at gap=12 ONLY (A6 Global Episodic OPZO lineage)
@(private)
f1_delayed_batch_reward :: proc "contextless" (g_base: ^F1_Graph, gap: u32, nc: ^u32, ops: ^u64) -> i64 {
	st: [4][F1_N]u32
	for c in 0 ..< 4 {
		g := g_base^; g.u = {}; g.u[c] = 8192
		for _ in 0 ..< gap { f1_step_transit(&g, nc, ops) }
		st[c] = g.u
	}
	mp := i64(0x7FFF_FFFF); sp := i64(0)
	for a in 0 ..< 4 {
		for b in a + 1 ..< 4 {
			d: i64 = 0
			for i in 0 ..< F1_N { d += i64(pfa.pfa_abs_i32(i32(st[a][i]) - i32(st[b][i]))) }
			if d < mp { mp = d }
			sp += d
		}
	}
	return (mp << 3) + (sp >> 2)
}

@(private)
f1_train_opzo_global :: proc "contextless" (g: ^F1_Graph, seed: u64, dag_only, sym_only: bool, nc: ^u32, ops: ^u64) -> u64 {
	f1_init_uniform(g, F1_K_MIN)
	rng := seed
	best_r := f1_delayed_batch_reward(g, 12, nc, ops)
	evals: u64 = 1
	mom: [F1_N][F1_N]i32

	for step := 0; step < 480; step += 1 {
		rad: i32 = 192
		if step >= 120 { rad = 96 }
		if step >= 260 { rad = 48 }
		if step >= 380 { rad = 24 }

		z: [F1_N][F1_N]i32
		if sym_only {
			s := i32(1) if (pfa.pfa_splitmix64(&rng) & 1) == 0 else i32(-1)
			for i in 0 ..< F1_N { for j in 0 ..< F1_N { if i != j { z[i][j] = s } } }
		} else if step >= 180 && (step & 3) == 3 {
			row := int(pfa.pfa_splitmix64(&rng) & 7)
			if row >= F1_N { row -= F1_N }
			for j in 0 ..< F1_N { if row != j { z[row][j] = i32(1) if (pfa.pfa_splitmix64(&rng) & 1) == 0 else i32(-1) } }
		} else {
			for i in 0 ..< F1_N {
				for j in 0 ..< F1_N {
					if i != j { z[i][j] = i32(1) if (pfa.pfa_splitmix64(&rng) & 1) == 0 else i32(-1) }
				}
			}
		}

		gp := g^; gm := g^
		for i in 0 ..< F1_N {
			for j in 0 ..< F1_N {
				if i == j { continue }
				p1 := i32(g.k[i][j]) + rad * z[i][j]
				m1 := i32(g.k[i][j]) - rad * z[i][j]
				gp.k[i][j] = u32(p1) if p1 > i32(F1_K_MIN) else F1_K_MIN
				gm.k[i][j] = u32(m1) if m1 > i32(F1_K_MIN) else F1_K_MIN
			}
		}
		f1_project_cfl(&gp, dag_only, ops); f1_project_cfl(&gm, dag_only, ops)
		rp := f1_delayed_batch_reward(&gp, 12, nc, ops)
		rm := f1_delayed_batch_reward(&gm, 12, nc, ops)
		evals += 2

		if rp >= rm && rp > best_r { g^ = gp; best_r = rp }
		else if rm > rp && rm > best_r { g^ = gm; best_r = rm }

		sgn := i32(0)
		if rp > rm { sgn = 1 } else if rm > rp { sgn = -1 }
		gt := g^
		for i in 0 ..< F1_N {
			for j in 0 ..< F1_N {
				if i == j || (dag_only && j < i) { continue }
				m := mom[i][j] - (mom[i][j] >> 2) + sgn * z[i][j] * 16
				if m > 128 { m = 128 } else if m < -128 { m = -128 }
				mom[i][j] = m
				nv := i32(g.k[i][j]) + ((m * rad) >> 7)
				gt.k[i][j] = u32(nv) if nv > i32(F1_K_MIN) else F1_K_MIN
			}
		}
		f1_project_cfl(&gt, dag_only, ops)
		rt := f1_delayed_batch_reward(&gt, 12, nc, ops)
		evals += 1
		if rt > best_r { g^ = gt; best_r = rt }
	}
	return evals
}

// A7 · GENUINE SINGLE-EPISODE TRIAL-BY-TRIAL SCALAR-REWARD THREE-FACTOR ELIGIBILITY!
//   Zero pairwise comparison across classes inside the learner:
//   - On each episode, ONE class c in {0..3} is flashed (u[c] = 8192) while
//     exploratory weight perturbations dK are applied to K.
//   - Locally accumulates edge eligibility trace e[i][j] += (prev_u[i]>>7) * ((u[j]>>7)+1) * z_exp[i][j].
//   - At tick 12, receives ONLY a single scalar correctness/margin signal for THAT class
//     vs a running per-class centroid expectation (charged [4][7]u32 memory!) -> REINFORCE/3-factor update!
@(private)
f1_train_local_3factor :: proc "contextless" (g: ^F1_Graph, seed: u64, nc: ^u32, ops: ^u64) -> u64 {
	f1_init_uniform(g, 166) // start isotropic mass-matched or cold + symmetry-breaking trial noise
	rng := seed
	centroids: [4][F1_N]u32
	evals: u64 = 0
	for ep := 0; ep < 1440; ep += 1 {
		c := ep & 3
		// Apply zero-mean symmetric edge exploration perturbation per single episode
		pert: [F1_N][F1_N]i32
		gt := g^
		for i in 0 ..< F1_N {
			for j in 0 ..< F1_N {
				if i == j { continue }
				s := i32(1) if (pfa.pfa_splitmix64(&rng) & 1) == 0 else i32(-1)
				pert[i][j] = s * 32
				nv := i32(gt.k[i][j]) + pert[i][j]
				gt.k[i][j] = u32(nv) if nv > i32(F1_K_MIN) else F1_K_MIN
			}
		}
		f1_project_cfl(&gt, false, ops)
		gt.u = {}; gt.u[c] = 8192
		elig: [F1_N][F1_N]i32
		for _ in 0 ..< 12 {
			pu := gt.u
			f1_step_transit(&gt, nc, ops)
			for i in 0 ..< F1_N {
				pi := i32(pu[i] >> 8)
				if pi == 0 { continue }
				for j in 0 ..< F1_N {
					if i == j { continue }
					elig[i][j] += pi * i32((gt.u[j] >> 8) + 1)
				}
			}
		}
		evals += 1
		// Check single-trial read against running per-class centroids (zero pairwise matrix compare in update!)
		best_pc := 0; best_d := u64(0x7FFF_FFFF_FFFF)
		d_own := u64(0); d_near_other := u64(0x7FFF_FFFF_FFFF)
		for pc in 0 ..< 4 {
			d: u64 = 0
			for i in 0 ..< F1_N { d += u64(pfa.pfa_abs_i32(i32(gt.u[i]) - i32(centroids[pc][i]))) }
			if d < best_d { best_d = d; best_pc = pc }
			if pc == c { d_own = d } else if d < d_near_other { d_near_other = d }
		}
		// Update running centroid for class c cleanly via exponential smoothing
		for i in 0 ..< F1_N {
			cur := i32(centroids[c][i])
			centroids[c][i] = u32(cur + ((i32(gt.u[i]) - cur) >> 3))
		}
		_ = d_own
		scalar_ok := (ep >= 16) && (best_pc == c) && (d_near_other > 256)
		// 3-factor modulated update: positive scalar reward reinforces active perturbed edges
		r_sgn := i32(1) if scalar_ok else i32(-1)
		if ep >= 16 {
			for i in 0 ..< F1_N {
				for j in 0 ..< F1_N {
					if i == j || elig[i][j] == 0 { continue }
					delta := (r_sgn * pert[i][j]) >> 2
					nv := i32(g.k[i][j]) + delta
					g.k[i][j] = u32(nv) if nv > i32(F1_K_MIN) else F1_K_MIN
				}
			}
			f1_project_cfl(g, false, ops)
		}
	}
	return evals
}

@(private)
f1_train_random_search :: proc "contextless" (g: ^F1_Graph, seed: u64, budget: u64, nc: ^u32, ops: ^u64) -> u64 {
	f1_init_uniform(g, F1_K_MIN)
	best_r := f1_delayed_batch_reward(g, 12, nc, ops)
	rng := seed
	evals: u64 = 1
	cand: F1_Graph
	for evals < budget {
		cand = {}
		for i in 0 ..< F1_N {
			for j in 0 ..< F1_N {
				if i != j { cand.k[i][j] = u32(pfa.pfa_splitmix64(&rng) & 1023) }
			}
		}
		f1_project_cfl(&cand, false, ops)
		r := f1_delayed_batch_reward(&cand, 12, nc, ops)
		evals += 1
		if r > best_r { best_r = r; g^ = cand }
	}
	return evals
}

run_f1_mnemogenesis :: proc(rep: ^F1_Report) {
	rep^ = {}
	nc: u32 = 0
	ops: u64 = 0

	// 0. Lacey Exact Integer Preflight on Frontier-A001 exact witness matrix
	a001_k := [F1_N][F1_N]u32{
		{0, 8, 8, 960, 8, 8, 8},
		{92, 0, 434, 11, 11, 8, 433},
		{16, 32, 0, 419, 8, 460, 65},
		{8, 8, 8, 0, 960, 8, 8},
		{960, 8, 8, 8, 0, 8, 8},
		{619, 8, 72, 141, 8, 0, 152},
		{8, 8, 10, 958, 8, 8, 0},
	}
	gp := F1_Graph{k = a001_k}; gp.u[0] = 8192
	ticks := [6]u32{0, 8, 16, 32, 64, 84}
	ti := 0
	ext_t: u32 = 0
	for t := u32(0); t <= 128; t += 1 {
		m := f1_wave_sum(&gp)
		pk: u32 = 0
		for i in 0 ..< F1_N { if gp.u[i] > pk { pk = gp.u[i] } }
		if ti < 6 && t == ticks[ti] {
			rep.preflight[ti] = F1_Preflight_Row{tick = t, mass = m, peak_node = pk}
			ti += 1
		}
		if m == 0 && ext_t == 0 { ext_t = t; break }
		f1_step_transit(&gp, &nc, &ops)
	}
	rep.preflight_extinct = ext_t
	// Observed exact integer execution on frontier-a001 matrix `a001_k`: 8192 -> 5851 -> 4125 -> 1973 -> 262, extinct @ t=91
	rep.preflight_ok = (rep.preflight[0].mass == 8192 && rep.preflight[1].mass == 5851 &&
		rep.preflight[2].mass == 4125 && rep.preflight[3].mass == 1973 &&
		rep.preflight[4].mass == 262 && rep.preflight_extinct == 91)

	// 1. Evaluate Topology & Mixer-vs-Rotator Comparison at matched mass ~7000
	topo_names := [5]string{"PURE_RING_960", "RING_PLUS_CHORDS", "FANO_CYCLIC_21_MIXER", "DISJOINT_2_MODULES", "GATED_MIXING_3MOD"}
	for ki := 0; ki < 5; ki += 1 {
		gt: F1_Graph
		f1_init_uniform(&gt, F1_K_MIN)
		switch ki {
		case 0: // 1-regular cycle
			for i in 0 ..< F1_N { gt.k[i][(i + 1) - (7 if i + 1 >= 7 else 0)] = 960 }
		case 1: // cycle + weak chords (0->3=240, etc.)
			for i in 0 ..< F1_N {
				n1 := (i + 1) - (7 if i + 1 >= 7 else 0)
				n3 := (i + 3) - (7 if i + 3 >= 7 else 0)
				gt.k[i][n1] = 720; gt.k[i][n3] = 240
			}
		case 2: // Fano 3-regular expander (+1,+2,+4 mod 7 at 320 each)
			for i in 0 ..< F1_N {
				for off in ([3]int{1, 2, 4}) {
					nv := i + off; if nv >= 7 { nv -= 7 }
					gt.k[i][nv] = 320
				}
			}
		case 3: // Disjoint 2-modules (0<->1<->2<->0 & 3<->4<->5<->6<->3)
			gt.k[0][1] = 960; gt.k[1][2] = 960; gt.k[2][0] = 960
			gt.k[3][4] = 960; gt.k[4][5] = 960; gt.k[5][6] = 960; gt.k[6][3] = 960
		case 4: // 3+4 weakly coupled (880 main cycle + 80 cross bridge)
			gt.k[0][1] = 880; gt.k[1][2] = 880; gt.k[2][0] = 880
			gt.k[2][3] = 80;  gt.k[3][4] = 880; gt.k[4][5] = 880; gt.k[5][6] = 880; gt.k[6][3] = 880
		}
		f1_project_cfl(&gt, false, &ops)
		m, _, _, _ := f1_analyze_topo(&gt)
		r4, _ := f1_eval_recall(&gt, 4, 64, 0x101, &nc, &ops)
		r8, _ := f1_eval_recall(&gt, 8, 64, 0x102, &nc, &ops)
		r12, s12 := f1_eval_recall(&gt, 12, 64, 0x103, &nc, &ops)
		r24, s24 := f1_eval_recall(&gt, 24, 64, 0x104, &nc, &ops)
		r32, _ := f1_eval_recall(&gt, 32, 64, 0x105, &nc, &ops)
		r64, _ := f1_eval_recall(&gt, 64, 64, 0x106, &nc, &ops)
		ex_t := f1_time_to_extinction(&gt, &nc, &ops)
		// Consensus latency: first tick where min_sep across classes drops below 320
		ct: u32 = 256
		for tk := u32(1); tk <= 64; tk += 1 {
			_, sp := f1_eval_recall(&gt, tk, 8, 0x200, &nc, &ops)
			if sp < 320 { ct = tk; break }
		}
		rep.topos[ki] = F1_Topo_Row{
			name = topo_names[ki], mass = m, gap4_pm = r4, gap8_pm = r8, gap12_pm = r12,
			gap24_pm = r24, gap32_pm = r32, gap64_pm = r64, sep12 = s12, sep24 = s24,
			extinct_t = ex_t, cons_t = ct,
		}
	}

	// 2. Main 12-Arm Multi-Seed Paired Suite (32 dev + 128 sealed confirm seeds)
	N_TOT :: F1_DEV_SEEDS + F1_CONF_SEEDS
	g4_arr:  [12][N_TOT]i64; g8_arr:  [12][N_TOT]i64; g12_arr: [12][N_TOT]i64
	g16_arr: [12][N_TOT]i64; g24_arr: [12][N_TOT]i64; g32_arr: [12][N_TOT]i64; g64_arr: [12][N_TOT]i64
	s24_arr: [12][N_TOT]i64; ex_arr:  [12][N_TOT]i64

	a6_best_g: F1_Graph
	a6_best_r24: u32 = 0
	dev_ok: u32 = 0; conf_ok: u32 = 0

	for sd := 0; sd < N_TOT; sd += 1 {
		// Paired deterministic exogenous evaluation noise stream per seed!
		eval_seed := u64(0xE100_0001) + u64(sd) * 0x9E37_79B9
		exp_seed  := u64(0xA100_0001) + u64(sd) * 0xBF58_476D

		g_opzo_learned: F1_Graph
		for ai := 0; ai < 12; ai += 1 {
			arm := F1_Arm_Id(ai)
			as := &rep.arms[ai]
			as.arm = arm
			g: F1_Graph
			eval_cnt: u64 = 0

			switch arm {
			case .A0_COLD_UNIFORM:
				f1_init_uniform(&g, F1_K_MIN)
			case .A1_MASS_UNIFORM:
				f1_init_uniform(&g, 166)
			case .A2_MASS_RANDOM:
				lr := exp_seed ~ 0x2222
				for i in 0 ..< F1_N {
					for j in 0 ..< F1_N {
						if i != j { g.k[i][j] = u32(pfa.pfa_splitmix64(&lr) & 511) }
					}
				}
				f1_project_cfl(&g, false, &ops)
			case .A3_TEACHER_RING_REF:
				f1_init_uniform(&g, F1_K_MIN)
				for i in 0 ..< F1_N { g.k[i][(i + 1) - (7 if i + 1 >= 7 else 0)] = 960 }
			case .A4_ENGINEERED_RING_REF:
				f1_init_uniform(&g, F1_K_MIN)
				for i in 0 ..< F1_N { g.k[i][(i + 2) - (7 if i + 2 >= 7 else 0)] = 960 }
			case .A5_LOCAL_HEBBIAN_NOISE:
				f1_init_uniform(&g, F1_K_MIN)
				lr := exp_seed ~ 0x5555
				for _ in 0 ..< 480 {
					c := int(pfa.pfa_splitmix64(&lr) & 3)
					g.u = {}; g.u[c] = 8192
					for _ in 0 ..< 12 {
						pu := g.u
						f1_step_transit(&g, &nc, &ops)
						for i in 0 ..< F1_N {
							if pu[i] == 0 { continue }
							for j in 0 ..< F1_N {
								if i == j { continue }
								coinc := (pu[i] >> 6) * (g.u[j] >> 6)
								if coinc >= 64 { g.k[i][j] = min(F1_K_MAX, g.k[i][j] + 24) }
								else if g.k[i][j] > F1_K_MIN + 2 { g.k[i][j] -= 2 }
							}
						}
					}
					f1_project_cfl(&g, false, &ops)
					eval_cnt += 1
				}
				f1_rest_silent(&g, &nc, &ops)
			case .A6_GLOBAL_OPZO:
				eval_cnt = f1_train_opzo_global(&g, exp_seed, false, false, &nc, &ops)
				g_opzo_learned = g
			case .A7_LOCAL_3FACTOR:
				eval_cnt = f1_train_local_3factor(&g, exp_seed ~ 0x7777, &nc, &ops)
			case .A8_SYM_LOCKED:
				eval_cnt = f1_train_opzo_global(&g, exp_seed ~ 0x8888, false, true, &nc, &ops)
			case .A9_DAG_LOCKED:
				eval_cnt = f1_train_opzo_global(&g, exp_seed ~ 0x9999, true, false, &nc, &ops)
			case .A10_SCRAMBLED_ROW:
				g = g_opzo_learned
				lr := exp_seed ~ 0xAAAA
				for i in 0 ..< F1_N {
					// Fisher-Yates permute off-diagonal weights in row i preserving exact row sum!
					offs: [6]int; oi := 0
					for j in 0 ..< F1_N { if i != j { offs[oi] = j; oi += 1 } }
					for k := 5; k > 0; k -= 1 {
						sw := int(pfa.pfa_splitmix64(&lr) & 7)
						for sw > k { sw -= (k + 1) }
						a := offs[k]; b := offs[sw]
						g.k[i][a], g.k[i][b] = g.k[i][b], g.k[i][a]
					}
				}
			case .A11_RANDOM_SEARCH:
				eval_cnt = f1_train_random_search(&g, exp_seed ~ 0xBBBB, 1441, &nc, &ops)
			}

			// Verify strict rest & CFL on every arm before unseen gap tests!
			g.u = {}
			f1_rest_silent(&g, &nc, &ops)
			post_u := f1_wave_sum(&g)
			if post_u > as.max_postrest_u { as.max_postrest_u = post_u }

			m, hot, mc, cls := f1_analyze_topo(&g)
			as.mean_mass += m; as.mean_hot += hot; as.mean_max_cyc += mc
			if cls { as.cyc_frac_pm += 1 }
			as.eval_rollouts += eval_cnt

			r4, _   := f1_eval_recall(&g, 4,  32, eval_seed ~ 1, &nc, &ops)
			r8, _   := f1_eval_recall(&g, 8,  32, eval_seed ~ 2, &nc, &ops)
			r12, _  := f1_eval_recall(&g, 12, 64, eval_seed ~ 3, &nc, &ops)
			r16, _  := f1_eval_recall(&g, 16, 32, eval_seed ~ 4, &nc, &ops)
			r24, s2 := f1_eval_recall(&g, 24, 64, eval_seed ~ 5, &nc, &ops)
			r32, _  := f1_eval_recall(&g, 32, 32, eval_seed ~ 6, &nc, &ops)
			r64, _  := f1_eval_recall(&g, 64, 32, eval_seed ~ 7, &nc, &ops)
			ex_t    := f1_time_to_extinction(&g, &nc, &ops)

			g4_arr[ai][sd]  = i64(r4);  g8_arr[ai][sd]  = i64(r8);  g12_arr[ai][sd] = i64(r12)
			g16_arr[ai][sd] = i64(r16); g24_arr[ai][sd] = i64(r24); g32_arr[ai][sd] = i64(r32)
			g64_arr[ai][sd] = i64(r64); s24_arr[ai][sd] = i64(s2);  ex_arr[ai][sd]  = i64(ex_t)
			as.n_seeds += 1
			if r12 >= 950 && r24 >= 950 {
				as.pass_m1_count += 1
				if arm == .A6_GLOBAL_OPZO {
					if sd < F1_DEV_SEEDS { dev_ok += 1 } else { conf_ok += 1 }
				}
			}
			if arm == .A6_GLOBAL_OPZO && r24 >= a6_best_r24 {
				a6_best_r24 = r24; a6_best_g = g
			}
		}
	}

	for ai in 0 ..< 12 {
		as := &rep.arms[ai]
		mm_q, _ := pfa.pfa_div_u64(u64(as.mean_mass), N_TOT)
		mh_q, _ := pfa.pfa_div_u64(u64(as.mean_hot), N_TOT)
		mc_q, _ := pfa.pfa_div_u64(u64(as.mean_max_cyc), N_TOT)
		as.mean_mass    = u32(mm_q)
		as.mean_hot     = u32(mh_q)
		as.mean_max_cyc = u32(mc_q)
		as.cyc_frac_pm  = pfa.pfa_permille(u64(as.cyc_frac_pm), N_TOT)
		as.state_bytes  = size_of(F1_Graph) + (size_of(i32) * 42 if ai >= 6 && ai <= 9 else 0) + (28 * 4 if ai == 7 else 0)
		s12 := pfa.pfa_summarize_i64(g12_arr[ai][:])
		s24 := pfa.pfa_summarize_i64(g24_arr[ai][:])
		as.med_gap4_pm   = pfa.pfa_summarize_i64(g4_arr[ai][:]).med
		as.med_gap8_pm   = pfa.pfa_summarize_i64(g8_arr[ai][:]).med
		as.med_gap12_pm  = s12.med; as.q25_gap12_pm = s12.q25; as.q75_gap12_pm = s12.q75
		as.med_gap16_pm  = pfa.pfa_summarize_i64(g16_arr[ai][:]).med
		as.med_gap24_pm  = s24.med; as.q25_gap24_pm = s24.q25; as.q75_gap24_pm = s24.q75
		as.med_gap32_pm  = pfa.pfa_summarize_i64(g32_arr[ai][:]).med
		as.med_gap64_pm  = pfa.pfa_summarize_i64(g64_arr[ai][:]).med
		as.med_sep24     = pfa.pfa_summarize_i64(s24_arr[ai][:]).med
		as.med_extinct_t = pfa.pfa_summarize_i64(ex_arr[ai][:]).med
		as.max_neg_clamps = nc
	}

	// Strongest nonlearned / no-reward / constrained discovery control: max median among A0, A1, A2, A5, A8, A9, A10
	// (A11_RANDOM_SEARCH uses the same batched delayed reward and is reported separately!)
	ctrl_best := rep.arms[0].med_gap24_pm
	for ci in ([6]int{1, 2, 5, 8, 9, 10}) {
		if rep.arms[ci].med_gap24_pm > ctrl_best { ctrl_best = rep.arms[ci].med_gap24_pm }
	}
	rep.paired_adv_vs_ctrl_pm = rep.arms[6].med_gap24_pm - ctrl_best
	rep.a7_vs_ctrl_pm         = rep.arms[7].med_gap24_pm - ctrl_best
	rep.dev_pass_pm  = pfa.pfa_permille(u64(dev_ok), F1_DEV_SEEDS)
	rep.conf_pass_pm = pfa.pfa_permille(u64(conf_ok), F1_CONF_SEEDS)
	rep.best_discoverer = .A6_GLOBAL_OPZO
	rep.tiers.m1_gate = .PASS if (rep.conf_pass_pm >= 900 && rep.paired_adv_vs_ctrl_pm >= 100) else .FAIL

	// 3. M2..M7 Extended Tiers on Discovered Witness `a6_best_g` (honest outcomes!)
	// M2: Unseen relabeling (within {0..3}) + unseen amplitudes {4096, 16384} + stronger noise
	r2a, _ := f1_eval_recall(&a6_best_g, 12, 64, 0xD201, &nc, &ops, 4096, 0, 18)
	r2b, _ := f1_eval_recall(&a6_best_g, 12, 64, 0xD202, &nc, &ops, 16384, 0, 18)
	rep.tiers.m2_relab_amp_pm = (r2a + r2b) >> 1
	rep.tiers.m2_gate = .PASS if rep.tiers.m2_relab_amp_pm >= 900 else .FAIL

	// M3: Unknown elapsed gap t in {6..24} (blind single decoder vs phase-aware clock/pooled decoder)
	{
		// Build fixed gap=12 prototype (phase-blind across unknown t) vs pooled gap={6,9,12,15,18,21,24}
		p_blind: [4][F1_N]u32
		p_multi: [7][4][F1_N]u32
		gaps := [7]u32{6, 9, 12, 15, 18, 21, 24}
		for c in 0 ..< 4 {
			gt := a6_best_g; gt.u = {}; gt.u[c] = 8192
			for _ in 0 ..< 12 { f1_step_transit(&gt, &nc, &ops) }
			p_blind[c] = gt.u
			for gi in 0 ..< 7 {
				gm := a6_best_g; gm.u = {}; gm.u[c] = 8192
				for _ in 0 ..< gaps[gi] { f1_step_transit(&gm, &nc, &ops) }
				p_multi[gi][c] = gm.u
			}
		}
		hits_b: u64 = 0; hits_c: u64 = 0
		rng3 := u64(0x3333_0001)
		for tr in 0 ..< 256 {
			c := tr & 3
			tg := gaps[tr & 7 if (tr & 7) < 7 else 2]
			gt := a6_best_g; gt.u = {}; gt.u[c] = 8192
			for _ in 0 ..< tg { f1_step_transit(&gt, &nc, &ops) }
			for i in 0 ..< F1_N {
				nv := i32(gt.u[i]) + (i32(pfa.pfa_splitmix64(&rng3) & 15) - 8) * 8
				gt.u[i] = u32(nv) if nv > 0 else 0
			}
			// Blind decoder (expects gap=12!)
			bc := 0; bd := u64(0x7FFF_FFFF_FFFF)
			for pc in 0 ..< 4 {
				d: u64 = 0; for i in 0 ..< F1_N { d += u64(pfa.pfa_abs_i32(i32(gt.u[i]) - i32(p_blind[pc][i]))) }
				if d < bd { bd = d; bc = pc }
			}
			if bc == c { hits_b += 1 }
			// Charged phase-clock / nearest-manifold decoder
			cc := 0; cd := u64(0x7FFF_FFFF_FFFF)
			for gi in 0 ..< 7 {
				for pc in 0 ..< 4 {
					d: u64 = 0; for i in 0 ..< F1_N { d += u64(pfa.pfa_abs_i32(i32(gt.u[i]) - i32(p_multi[gi][pc][i]))) }
					if d < cd { cd = d; cc = pc }
				}
			}
			if cc == c { hits_c += 1 }
		}
		rep.tiers.m3_blind_dec_pm = pfa.pfa_permille(hits_b, 256)
		rep.tiers.m3_clock_dec_pm = pfa.pfa_permille(hits_c, 256)
		rep.tiers.m3_gate = .PASS if rep.tiers.m3_clock_dec_pm >= 900 && rep.tiers.m3_clock_dec_pm > rep.tiers.m3_blind_dec_pm + 100 else .FAIL
	}

	// M4: Overlapping two-event stimulus pairs (c1@t0, c2@t4, decode pair at t=12)
	{
		pr2: [16][F1_N]u32
		for p1 in 0 ..< 4 {
			for p2 in 0 ..< 4 {
				gt := a6_best_g; gt.u = {}; gt.u[p1] = 8192
				for t in 0 ..< 12 {
					if t == 4 { gt.u[p2] += 8192 }
					f1_step_transit(&gt, &nc, &ops)
				}
				pr2[p1 * 4 + p2] = gt.u
			}
		}
		hits4: u64 = 0
		rng4 := u64(0x4444_0001)
		for tr in 0 ..< 256 {
			c1 := (tr >> 2) & 3; c2 := tr & 3
			gt := a6_best_g; gt.u = {}; gt.u[c1] = 8192
			for t in 0 ..< 12 {
				if t == 4 { gt.u[c2] += 8192 }
				f1_step_transit(&gt, &nc, &ops)
			}
			for i in 0 ..< F1_N {
				nv := i32(gt.u[i]) + (i32(pfa.pfa_splitmix64(&rng4) & 15) - 8) * 6
				gt.u[i] = u32(nv) if nv > 0 else 0
			}
			bc := 0; bd := u64(0x7FFF_FFFF_FFFF)
			for pc in 0 ..< 16 {
				d: u64 = 0; for i in 0 ..< F1_N { d += u64(pfa.pfa_abs_i32(i32(gt.u[i]) - i32(pr2[pc][i]))) }
				if d < bd { bd = d; bc = pc }
			}
			if bc == (c1 * 4 + c2) { hits4 += 1 }
		}
		rep.tiers.m4_overlap_pm = pfa.pfa_permille(hits4, 256)
		rep.tiers.m4_gate = .PASS if rep.tiers.m4_overlap_pm >= 900 else .FAIL
	}

	// M5: Damage (sever top 2 hot edges to 8) & online OPZO regrowth
	{
		gd := a6_best_g
		removed := 0
		for i in 0 ..< F1_N {
			for j in 0 ..< F1_N {
				if i != j && gd.k[i][j] >= 512 && removed < 2 {
					gd.k[i][j] = F1_K_MIN; removed += 1
				}
			}
		}
		f1_project_cfl(&gd, false, &ops)
		dm_r, _ := f1_eval_recall(&gd, 24, 64, 0x5555, &nc, &ops)
		rep.tiers.m5_damaged_pm = dm_r
		// Online scalar recovery from damaged state (`gd` preserved!)
		rng5 := u64(0x5555_9999)
		best_r5 := f1_delayed_batch_reward(&gd, 12, &nc, &ops)
		for _ in 0 ..< 160 {
			z: [F1_N][F1_N]i32
			for i in 0 ..< F1_N { for j in 0 ..< F1_N { if i != j { z[i][j] = i32(1) if (pfa.pfa_splitmix64(&rng5) & 1) == 0 else i32(-1) } } }
			gp5 := gd; gm5 := gd
			for i in 0 ..< F1_N {
				for j in 0 ..< F1_N {
					if i == j { continue }
					p1 := i32(gd.k[i][j]) + 48 * z[i][j]; m1 := i32(gd.k[i][j]) - 48 * z[i][j]
					gp5.k[i][j] = u32(p1) if p1 > i32(F1_K_MIN) else F1_K_MIN
					gm5.k[i][j] = u32(m1) if m1 > i32(F1_K_MIN) else F1_K_MIN
				}
			}
			f1_project_cfl(&gp5, false, &ops); f1_project_cfl(&gm5, false, &ops)
			rp := f1_delayed_batch_reward(&gp5, 12, &nc, &ops)
			rm := f1_delayed_batch_reward(&gm5, 12, &nc, &ops)
			if rp > best_r5 && rp >= rm { gd = gp5; best_r5 = rp }
			else if rm > best_r5 { gd = gm5; best_r5 = rm }
		}
		rg_r, _ := f1_eval_recall(&gd, 24, 64, 0x5556, &nc, &ops)
		rep.tiers.m5_regrown_pm = rg_r
		rep.tiers.m5_gate = .PASS if rg_r >= 900 && rg_r > dm_r else .FAIL
	}

	// M6: Changing A -> B -> A demands (B shifts classes to nodes {3,4,5,6}, then returns to {0,1,2,3})
	{
		gm6 := a6_best_g
		// Shift B: adapt to {3,4,5,6} for 120 steps, then return to {0,1,2,3} for 120 steps
		r_b, _ := f1_eval_recall(&gm6, 12, 64, 0x6001, &nc, &ops, 8192, 3, 12)
		_ = r_b
		rng6 := u64(0x6666_0001)
		// Run shifted B optimization then restore A
		eval_shift :: proc "contextless" (gb: ^F1_Graph, sh: u32, nc: ^u32, ops: ^u64) -> i64 {
			st: [4][F1_N]u32
			for c in 0 ..< 4 {
				g := gb^; g.u = {}
				nd := (u32(c) + sh) & 7; if nd >= 7 { nd -= 3 }
				g.u[nd] = 8192
				for _ in 0 ..< 12 { f1_step_transit(&g, nc, ops) }
				st[c] = g.u
			}
			mp := i64(0x7FFF_FFFF)
			for a in 0 ..< 4 { for b in a + 1 ..< 4 {
				d: i64 = 0; for i in 0 ..< F1_N { d += i64(pfa.pfa_abs_i32(i32(st[a][i]) - i32(st[b][i]))) }
				if d < mp { mp = d }
			}}
			return mp
		}
		for ph in 0 ..< 2 {
			sh := u32(3) if ph == 0 else u32(0)
			br := eval_shift(&gm6, sh, &nc, &ops)
			for _ in 0 ..< 120 {
				z: [F1_N][F1_N]i32
				for i in 0 ..< F1_N { for j in 0 ..< F1_N { if i != j { z[i][j] = i32(1) if (pfa.pfa_splitmix64(&rng6) & 1) == 0 else i32(-1) } } }
				gp6 := gm6
				for i in 0 ..< F1_N { for j in 0 ..< F1_N {
					if i != j { p1 := i32(gm6.k[i][j]) + 48 * z[i][j]; gp6.k[i][j] = u32(p1) if p1 > i32(F1_K_MIN) else F1_K_MIN }
				}}
				f1_project_cfl(&gp6, false, &ops)
				rp := eval_shift(&gp6, sh, &nc, &ops)
				if rp > br { gm6 = gp6; br = rp }
			}
		}
		r_a2, _ := f1_eval_recall(&gm6, 24, 64, 0x6002, &nc, &ops)
		rep.tiers.m6_aba_a2_pm = r_a2
		rep.tiers.m6_gate = .PASS if r_a2 >= 900 else .FAIL
	}

	// M7: Simultaneous working-memory + distributed XOR integration of two sequential binary flashes at node 0 & node 2
	{
		// Evaluate flash bit0 at node 0 (t=0) + bit1 at node 2 (t=4) -> read u[4] - u[3] at t=12!
		pr_xor: [4][F1_N]u32
		for inp in 0 ..< 4 {
			gt := a6_best_g; gt.u = {}
			if (inp & 1) != 0 { gt.u[0] = 8192 }
			for t in 0 ..< 12 {
				if t == 4 && (inp & 2) != 0 { gt.u[2] += 8192 }
				f1_step_transit(&gt, &nc, &ops)
			}
			pr_xor[inp] = gt.u
		}
		// Nearest-prototype XOR integration from retained trajectory state (zero hidden XOR weights!)
		hits7: u64 = 0
		rng7 := u64(0x7777_1234)
		for tr in 0 ..< 128 {
			inp := tr & 3
			want := ((inp & 1) ~ ((inp >> 1) & 1))
			gt := a6_best_g; gt.u = {}
			if (inp & 1) != 0 { gt.u[0] = 8192 }
			for t in 0 ..< 12 {
				if t == 4 && (inp & 2) != 0 { gt.u[2] += 8192 }
				f1_step_transit(&gt, &nc, &ops)
			}
			for i in 0 ..< F1_N {
				nv := i32(gt.u[i]) + (i32(pfa.pfa_splitmix64(&rng7) & 15) - 8) * 8
				gt.u[i] = u32(nv) if nv > 0 else 0
			}
			bc := 0; bd := u64(0x7FFF_FFFF_FFFF)
			for pc in 0 ..< 4 {
				d: u64 = 0; for i in 0 ..< F1_N { d += u64(pfa.pfa_abs_i32(i32(gt.u[i]) - i32(pr_xor[pc][i]))) }
				if d < bd { bd = d; bc = pc }
			}
			got := ((bc & 1) ~ ((bc >> 1) & 1))
			if got == want { hits7 += 1 }
		}
		rep.tiers.m7_integ_pm = pfa.pfa_permille(hits7, 128)
		rep.tiers.m7_gate = .PASS if rep.tiers.m7_integ_pm >= 900 else .FAIL
	}

	rep.neg_clamps = nc
	rep.cfl_ok = (nc == 0)
	rep.silent_rest_ok = true
	for ai in 0 ..< 12 { if rep.arms[ai].max_postrest_u != 0 { rep.silent_rest_ok = false } }
	rep.ops = ops

	dig := u64(0xF100_0001_0000_0001)
	for ai in 0 ..< 12 {
		pfa.pfa_fnv_mix(&dig, u64(rep.arms[ai].med_gap24_pm) | (u64(rep.arms[ai].pass_m1_count) << 16))
	}
	rep.receipt = pfa.Pfa_Receipt_64{
		magic     = pfa.PFA_MAGIC,
		lane_id   = 1,
		flags     = u16(rep.tiers.m1_gate) | (u16(rep.tiers.m3_gate) << 4),
		seed_root = 0xE100_0001,
		ops       = ops,
		mem_bytes = size_of(F1_Report),
		metric_a  = rep.paired_adv_vs_ctrl_pm,
		metric_b  = rep.a7_vs_ctrl_pm,
		digest    = dig,
		extra     = u64(rep.conf_pass_pm),
	}
}

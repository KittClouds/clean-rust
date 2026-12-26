package dmo

// ============================================================================
// DMO-00A · M7 (Amputation of Learning + Exact t_*=sqrt(ab) & Delta_max),
//           M8 (Recovery of Plasticity: Self-Healing / Shock / Alt / Absorbing),
//           M9 (Beneficial Forgetting: D0..D6, identical initial prediction!)
// Zero floats, zero `do`, zero hardware `/` or `%` inside `src/*.odin`!
// ============================================================================

// Exact scaled Beta-Bernoulli update (integer ppm = 1,000,000 for 1.0)
M7_SCALE :: u64(1_000_000)

M7_Scaling_Row :: struct {
	a:           u64,
	b:           u64,
	ratio:       u64,
	t_star_obs:  u64, // argmax t in 1..2048 of |p_a(t) - p_b(t)|
	d_max_ppm:   u64, // max |p_a(t) - p_b(t)| in ppm (exact rational rounded!)
	d_init_diff: u64, // MUST be 0 (identical p = 1/2 at t=0!)
}

run_m7_amputation :: proc() -> [dynamic]M7_Scaling_Row {
	out := make([dynamic]M7_Scaling_Row)
	ratios := [5]u64{1, 4, 16, 100, 256}
	scales := [2]u64{2, 8}
	for a_base in scales {
		for r in ratios {
			a := a_base
			b := a_base * r
			// Verify t=0 equality: (a/2)/a == (b/2)/b == 500,000 ppm
			p0a := exact_scaled_round_i64(i64(a >> 1), M7_SCALE, a)
			p0b := exact_scaled_round_i64(i64(b >> 1), M7_SCALE, b)
			best_t: u64 = 0
			best_d: u64 = 0
			// Evaluate over t = 1..max(512, b*2)
			max_t := max(u64(512), b << 1)
			for t in u64(1) ..< max_t + 1 {
				pa := exact_scaled_round_i64(i64((a >> 1) + t), M7_SCALE, a + t)
				pb := exact_scaled_round_i64(i64((b >> 1) + t), M7_SCALE, b + t)
				d := u64(iabs64(pa - pb))
				if d > best_d { best_d = d; best_t = t }
			}
			append(&out, M7_Scaling_Row{
				a = a, b = b, ratio = r,
				t_star_obs = best_t, d_max_ppm = best_d,
				d_init_diff = u64(iabs64(p0a - p0b)),
			})
		}
	}
	return out
}

// Subset deletion control for M7: redundant pair of plasticity counters (r1, r2)!
// Single deletion leaves future adaptation 100% intact; dual deletion kills it!
M7_Subset_Result :: struct {
	v_none_u:   i64, // loss with both intact
	v_del_r1_0: i64, // immediate diff deleting r1 (MUST be 0)
	v_del_r1_u: i64, // future diff deleting r1 (MUST be 0 — redundant backup!)
	v_del_r2_0: i64,
	v_del_r2_u: i64,
	v_del_both_0: i64, // immediate diff deleting BOTH (MUST be 0!)
	v_del_both_u: i64, // future diff deleting BOTH (MUST be > 0 — redundant plasticity!)
}

run_m7_redundant_subset :: proc() -> (res: M7_Subset_Result) {
	// Effective learning: adapts iff (r1 || r2) is alive!
	sim :: proc(r1, r2: bool) -> (imm_err: i64, fut_err: i64) {
		p_ppm: i64 = 500_000 // identical t=0 prediction!
		imm_err = iabs64(p_ppm - 500_000)
		// Future shift to p* = 1.0 (1,000,000 ppm) over 8 ticks
		for _ in 0 ..< 8 {
			if r1 || r2 { p_ppm = p_ppm + ((1_000_000 - p_ppm) >> 1) }
			fut_err += iabs64(1_000_000 - p_ppm)
		}
		return imm_err, fut_err
	}
	i0, f0 := sim(true, true)
	i1, f1 := sim(false, true)
	i2, f2 := sim(true, false)
	ib, fb := sim(false, false)
	res = M7_Subset_Result{
		v_none_u     = f0,
		v_del_r1_0   = i1 - i0,
		v_del_r1_u   = f1 - f0,
		v_del_r2_0   = i2 - i0,
		v_del_r2_u   = f2 - f0,
		v_del_both_0 = ib - i0,
		v_del_both_u = fb - f0,
	}
	return res
}

// ============================================================================
// M8 · Exhaustive Reachability Recovery of Plasticity (4 Reference Systems!)
// Measures exact BFS shortest path into R_state, R_function, R_development!
// ============================================================================
M8_Class_Res :: struct {
	name:          string,
	n_states:      int,
	impaired_s:    int,
	reach_state:   bool, dist_state: int,
	reach_func:    bool, dist_func:  int,
	reach_dev:     bool, dist_dev:   int,
	ord_only_dev:  bool, // recoverable using ordinary input u=0 only?
}

bfs_dist :: proc(f: ^Fsm, start: int, goal_mask: []bool, max_u: int) -> (ok: bool, dist: int) {
	if goal_mask[start] { return true, 0 }
	vis := make([]bool, f.n_states); defer delete(vis)
	q := make([]int, f.n_states); defer delete(q)
	d := make([]int, f.n_states); defer delete(d)
	vis[start] = true; q[0] = start; d[0] = 0
	head := 0; tail := 1
	for head < tail {
		s := q[head]; cd := d[head]; head += 1
		for u in 0 ..< max_u {
			ns := fsm_step(f, s, u)
			if ns < 0 || ns >= f.n_states || vis[ns] { continue }
			if goal_mask[ns] { return true, cd + 1 }
			vis[ns] = true; q[tail] = ns; d[tail] = cd + 1; tail += 1
		}
	}
	return false, -1
}

run_m8_recovery :: proc() -> [4]M8_Class_Res {
	out: [4]M8_Class_Res
	// States: 0=original plastic, 1=impaired, 2=alt compensated plastic, 3=func-only ok
	// u=0: ordinary experience; u=1: targeted shock!

	// 1. Self-healing: impaired(1) --u=0--> plastic(0)
	{
		f := fsm_make(4, 2, 1); defer fsm_destroy(&f)
		t0 := [8]int{0, 0, 0, 0, 2, 2, 3, 3}; copy(f.trans, t0[:])
		rs := []bool{true, false, false, false}
		rf := []bool{true, false, true, true}
		rd := []bool{true, false, true, false}
		o1, d1 := bfs_dist(&f, 1, rs, 2)
		o2, d2 := bfs_dist(&f, 1, rf, 2)
		o3, d3 := bfs_dist(&f, 1, rd, 2)
		ord, _ := bfs_dist(&f, 1, rd, 1)
		out[0] = {"SELF_HEALING", 4, 1, o1, d1, o2, d2, o3, d3, ord}
	}
	// 2. Shock-recoverable (metastable): impaired(1) --u=0--> 1, --u=1--> 0!
	{
		f := fsm_make(4, 2, 1); defer fsm_destroy(&f)
		t1 := [8]int{0, 0, 1, 0, 2, 2, 3, 3}; copy(f.trans, t1[:])
		rs := []bool{true, false, false, false}
		rf := []bool{true, false, true, true}
		rd := []bool{true, false, true, false}
		o1, d1 := bfs_dist(&f, 1, rs, 2)
		o2, d2 := bfs_dist(&f, 1, rf, 2)
		o3, d3 := bfs_dist(&f, 1, rd, 2)
		ord, _ := bfs_dist(&f, 1, rd, 1)
		out[1] = {"SHOCK_UNLOCK", 4, 1, o1, d1, o2, d2, o3, d3, ord}
	}
	// 3. Alternative-law compensation: impaired(1) cannot reach orig(0), CAN reach alt(2) in 2 steps!
	{
		f := fsm_make(4, 2, 1); defer fsm_destroy(&f)
		t2 := [8]int{0, 0, 3, 3, 2, 2, 2, 2}; copy(f.trans, t2[:])
		rs := []bool{true, false, false, false}
		rf := []bool{true, false, true, true}
		rd := []bool{true, false, true, false}
		o1, d1 := bfs_dist(&f, 1, rs, 2)
		o2, d2 := bfs_dist(&f, 1, rf, 2)
		o3, d3 := bfs_dist(&f, 1, rd, 2)
		ord, _ := bfs_dist(&f, 1, rd, 1)
		out[2] = {"ALT_COMPENSATED", 4, 1, o1, d1, o2, d2, o3, d3, ord}
	}
	// 4. Permanent absorbing loss: impaired(1) loops to 1 under ALL legal inputs!
	{
		f := fsm_make(4, 2, 1); defer fsm_destroy(&f)
		t3 := [8]int{0, 0, 1, 1, 2, 2, 3, 3}; copy(f.trans, t3[:])
		rs := []bool{true, false, false, false}
		rf := []bool{true, false, true, true}
		rd := []bool{true, false, true, false}
		o1, d1 := bfs_dist(&f, 1, rs, 2)
		o2, d2 := bfs_dist(&f, 1, rf, 2)
		o3, d3 := bfs_dist(&f, 1, rd, 2)
		ord, _ := bfs_dist(&f, 1, rd, 1)
		out[3] = {"ABSORBING_LOSS", 4, 1, o1, d1, o2, d2, o3, d3, ord}
	}
	return out
}

// ============================================================================
// M9 · Beneficial Forgetting (D0..D6, ALL start at EXACT p = 500,000 ppm!)
// Environments: STATIONARY, ABRUPT_SHIFT, GRADUAL_DRIFT, RECURRING, HELD_OUT
// Pure integer Brier-style squared error (scaled to ppm^2 >> 20 = milli-units)!
// ============================================================================
M9_Arm :: enum u8 {
	D0_ORIG_200     = 0, // (s=100, n=200)
	D1_REDUCED_8    = 1, // (s=4, n=8) — same prediction 0.5!
	D2_INCREASED_800 = 2, // (s=400, n=800) — same prediction 0.5!
	D3_FIXED_ALPHA  = 3, // constant EMA alpha = 1/8
	D4_FORGET_DECAY = 4, // discounted count gamma = 15/16
	D5_CONTRA_SENS  = 5, // contradiction-sensitive: halves n on high recent surprise!
	D6_RAND_PERT    = 6, // deterministic matched-size random n perturbation per seed
}

M9_Env :: enum u8 {
	E_STATIONARY  = 0,
	E_ABRUPT      = 1,
	E_GRADUAL     = 2,
	E_RECURRING   = 3,
	E_HELDOUT_MIX = 4, // held-out evaluation environment (never tuned on!)
}

M9_Row :: struct {
	arm:         M9_Arm,
	name:        string,
	init_p_ppm:  i64, // MUST be 500,000 for ALL 7 arms!
	err_by_env:  [5]i64, // mean cumulative |p_t - p*_t| (ppm) / 1000 across 128 seeds
	fid_dev:     i64, // mean |p_t(D_i) - p_t(D0)| (ppm) / 1000 (developmental divergence!)
}

run_m9_beneficial_forgetting :: proc() -> [7]M9_Row {
	names := [7]string{
		"D0_ORIG_200", "D1_REDUCED_8", "D2_INCREASED_800",
		"D3_FIXED_ALPHA", "D4_FORGET_DECAY", "D5_CONTRA_SENS", "D6_RAND_PERT",
	}
	n_seeds: u32 = 128
	horizon: u32 = 256
	out: [7]M9_Row

	for ai in 0 ..< 7 {
		arm := M9_Arm(ai)
		row := M9_Row{arm = arm, name = names[ai], init_p_ppm = 500_000}
		fid_sum: i64 = 0
		for ei in 0 ..< 5 {
			env := M9_Env(ei)
			err_sum: i64 = 0
			for si in u32(0) ..< n_seeds {
				rng := mix64(u64(0x9900_0001) + u64(ei) * 0x1000_0003 + u64(si) * 0x9E37_79B9_7F4A_7C15)
				// Initialize state (all begin at exact 500,000 ppm!)
				s_q4: i64 = 0; n_q4: i64 = 0
				s0_q4: i64 = 100 << 4; n0_q4: i64 = 200 << 4
				p_ppm: i64 = 500_000
				surp_acc: i32 = 0
				switch arm {
				case .D0_ORIG_200:      s_q4 = 100 << 4; n_q4 = 200 << 4
				case .D1_REDUCED_8:     s_q4 = 4 << 4;   n_q4 = 8 << 4
				case .D2_INCREASED_800: s_q4 = 400 << 4; n_q4 = 800 << 4
				case .D3_FIXED_ALPHA:   p_ppm = 500_000
				case .D4_FORGET_DECAY:  s_q4 = 100 << 4; n_q4 = 200 << 4
				case .D5_CONTRA_SENS:   s_q4 = 100 << 4; n_q4 = 200 << 4
				case .D6_RAND_PERT:
					n_rand := i64(8 + (u32(sm64(&rng)) & 254)) // even count [8..262]
					n_q4 = n_rand << 4; s_q4 = (n_rand >> 1) << 4
				}
				for t in u32(0) ..< horizon {
					// True exogenous Bernoulli prob in [0..256]
					p_true_256: u64 = 128
					switch env {
					case .E_STATIONARY:  p_true_256 = 128
					case .E_ABRUPT:      p_true_256 = 128 if t < 64 else 230
					case .E_GRADUAL:     p_true_256 = min(u64(64) + u64(t >> 1), 224)
					case .E_RECURRING:   p_true_256 = 230 if ((t >> 6) & 1) == 1 else 26
					case .E_HELDOUT_MIX: p_true_256 = 192 if t < 80 else (38 if t < 170 else 218)
					}
					obs: i64 = 1 if (sm64(&rng) & 255) < p_true_256 else 0
					p_true_ppm := exact_scaled_round_i64(i64(p_true_256), M7_SCALE, 256)

					// Evaluate BEFORE update (strictly prequential!)
					if arm != .D3_FIXED_ALPHA {
						p_ppm = exact_scaled_round_i64(s_q4, M7_SCALE, u64(max(n_q4, 1)))
					}
					p0_ppm := exact_scaled_round_i64(s0_q4, M7_SCALE, u64(max(n0_q4, 1)))
					err_sum += iabs64(p_ppm - p_true_ppm)
					fid_sum += iabs64(p_ppm - p0_ppm)

					// Update D0 reference
					s0_q4 += obs << 4; n0_q4 += 1 << 4

					// Update arm
					switch arm {
					case .D0_ORIG_200, .D1_REDUCED_8, .D2_INCREASED_800, .D6_RAND_PERT:
						s_q4 += obs << 4; n_q4 += 1 << 4
					case .D3_FIXED_ALPHA:
						targ := obs * i64(M7_SCALE)
						p_ppm += (targ - p_ppm) >> 3
					case .D4_FORGET_DECAY:
						s_q4 = s_q4 - (s_q4 >> 4) + (obs << 4)
						n_q4 = n_q4 - (n_q4 >> 4) + (1 << 4)
					case .D5_CONTRA_SENS:
						// Track surprise: |obs*1e6 - p_ppm| > 600,000 -> increment CUSUM; >= 6 -> halve n!
						pred_obs_err := iabs64(obs * i64(M7_SCALE) - p_ppm)
						if pred_obs_err > 600_000 { surp_acc += 1 } else if surp_acc > 0 { surp_acc -= 1 }
						if surp_acc >= 6 && n_q4 > (8 << 4) {
							s_q4 = s_q4 >> 1
							n_q4 = n_q4 >> 1
							surp_acc = 0
						}
						s_q4 += obs << 4; n_q4 += 1 << 4
					}
				}
			}
			row.err_by_env[ei] = exact_floor_div_u64_i64(err_sum, u64(n_seeds) * 1000)
		}
		row.fid_dev = exact_floor_div_u64_i64(fid_sum, u64(n_seeds) * 5 * 1000)
		out[ai] = row
	}
	return out
}

@(private)
exact_floor_div_u64_i64 :: #force_inline proc "contextless" (v: i64, d: u64) -> i64 {
	return i64(exact_floor_div_u64(u64(max(v, 0)), d))
}

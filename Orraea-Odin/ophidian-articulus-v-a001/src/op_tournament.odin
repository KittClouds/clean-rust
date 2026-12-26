package ophidian_v

// ============================================================================
// Stages B, C, D, Twin Experiment, 9 Causal Interventions, & Sealed Stage E!
// Multi-threaded across CPU cores (native CPU reference).
// Zero floats, zero `do`, zero `/` or `%` inside `src/`.
// ============================================================================

import "core:sync"
import "core:thread"

OP_THREADS :: 8

default_cfg :: proc "contextless" (arm: Arm_Id, est: Estimator_Id, vlaw: Visc_Law = .V_ASYM, interv: Intervention_Id = .NONE) -> Org_Config {
	return Org_Config{
		arm          = arm,
		est          = est,
		vlaw         = vlaw,
		fixed_period = 64,
		fixed_tau    = 192,
		nu_init      = 32,
		thicken_up   = 64,
		soften_dn    = 48,
		tau_min      = 32,
		tau_max      = 512,
		interv       = interv,
		cost         = DEFAULT_COST,
	}
}

Cell_Agg :: struct {
	arm:            Arm_Id,
	est:            Estimator_Id,
	hab:            Habitat_Id,
	noise:          Noise_Id,
	lifetimes:      u32,
	ticks_per_life: u32,
	hits_sum:       u64,
	net_util_sum:   i64,
	regret_sum:     i64,
	opp_regret_sum: i64,
	unprod_sum:     u64,
	prod_sum:       u64,
	probes_sum:     u64,
	bloom_disc_sum: u64,
	bloom_lat_sum:  u64,
	coop_ticks_sum: u64,
	comm_pkts_sum:  u64,
	work_sum:       u64,
	inv_sum:        u64,
	interval_sum:   u64,
	interval_cnt:   u64,
	final_nu_b_sum: i64,
	final_tau_b_sum: u64,
	sat_sum:        u64,
	// Lifetime-level sum of squared net utility for uncertainty!
	net_util_sq_scaled: i64, // sum of (net_util >> 8)^2
}

run_cell :: proc(cfg: ^Org_Config, hab: Habitat_Id, noise: Noise_Id, n_lives, n_ticks: u32, seed_base: u64, period: u32 = 0) -> (agg: Cell_Agg) {
	agg.arm = cfg.arm; agg.est = cfg.est; agg.hab = hab; agg.noise = noise
	agg.lifetimes = n_lives; agg.ticks_per_life = n_ticks
	for li in u32(0) ..< n_lives {
		sd := seed_base + u64(li) * 0x9E37_79B9_7F4A_7C15
		es := eden_init(hab, noise, sd, period, true)
		s: Soma_State
		soma_init(&s, cfg, sd)
		m := step_organism_lifetime(&s, cfg, &es, n_ticks)
		agg.hits_sum        += u64(m.hits)
		agg.net_util_sum    += m.net_util
		agg.regret_sum      += m.regret
		agg.opp_regret_sum  += m.opp_regret
		agg.unprod_sum      += u64(m.unprod_probes)
		agg.prod_sum        += u64(m.prod_probes)
		agg.probes_sum      += u64(m.total_probes)
		agg.bloom_disc_sum  += u64(m.bloom_disc)
		agg.bloom_lat_sum   += u64(m.bloom_latency)
		agg.coop_ticks_sum  += u64(m.coop_ticks)
		agg.comm_pkts_sum   += m.comm_packets
		agg.work_sum        += m.work_cost
		agg.inv_sum         += m.invest_ticks
		agg.interval_sum    += m.interval_sum
		agg.interval_cnt    += u64(m.interval_cnt)
		agg.final_nu_b_sum  += i64(m.final_nu_b)
		agg.final_tau_b_sum += u64(m.final_tau_b)
		agg.sat_sum         += u64(m.saturations)
		nu_s := m.net_util >> 8
		agg.net_util_sq_scaled += nu_s * nu_s
	}
	return agg
}

// Parallel Stage C tournament across all 256 cells (8 arms x 2 ests x 8 dev habs x 2 noise!)
Stage_C_Job :: struct {
	cells:   []Cell_Agg,
	n_lives: u32,
	n_ticks: u32,
	next:    int,
}

run_stage_c_tournament :: proc(n_lives, n_ticks: u32) -> []Cell_Agg {
	total := OP_NUM_ARMS * OP_NUM_ESTS * OP_NUM_DEV_HABS * OP_NUM_NOISE
	cells := make([]Cell_Agg, total)
	j := Stage_C_Job{cells = cells, n_lives = n_lives, n_ticks = n_ticks}

	worker :: proc(j: ^Stage_C_Job) {
		for {
			idx := sync.atomic_add(&j.next, 1)
			if idx >= len(j.cells) { break }
			// Decode idx = ((arm * 2 + est) * 8 + hab) * 2 + noise using shifts!
			noise := Noise_Id(idx & 1)
			t1 := idx >> 1
			hab := Habitat_Id(t1 & 7)
			t2 := t1 >> 3
			est := Estimator_Id(t2 & 1)
			arm := Arm_Id(t2 >> 1)
			cfg := default_cfg(arm, est, .V_ASYM)
			per: u32 = 192 if hab == .H7_SEASONS else 0
			// Identical paired seed base across all arms/estimators for each (hab, noise)!
			sb := u64(0x5C00_0001) + u64(hab) * 0x1000_0003 + u64(noise) * 0x100_0001
			j.cells[idx] = run_cell(&cfg, hab, noise, j.n_lives, j.n_ticks, sb, per)
		}
	}

	ts: [OP_THREADS]^thread.Thread
	for &t in ts { t = thread.create_and_start_with_poly_data(&j, worker, context) }
	for t in ts { thread.destroy(t) }
	return cells
}

// Stage D: 7-Law Acquired Viscosity Hillclimb on key discriminating dev habitats!
Hillclimb_Row :: struct {
	vlaw:         Visc_Law,
	h2_void_inv:  u64,
	h5_bloom_lat: u64,
	h5_bloom_hit: u64,
	h5_net_sum:   i64,
	h6_fs_net:    i64,
	h7_seas_net:  i64,
	joint_score:  i64,
}

run_stage_d_hillclimb :: proc(n_lives, n_ticks: u32) -> (rows: [OP_NUM_VLAWS]Hillclimb_Row, best_vlaw: Visc_Law) {
	best_j: i64 = min(i64)
	for vi in 0 ..< OP_NUM_VLAWS {
		vl := Visc_Law(vi)
		cfg := default_cfg(.V6_ACQ_VISC, .EMA_Q12, vl)
		c2 := run_cell(&cfg, .H2_VOID, .CLEAN, n_lives, n_ticks, 0xD200_0001)
		c5 := run_cell(&cfg, .H5_SILENT_BLOOM, .CLEAN, n_lives, n_ticks, 0xD500_0001)
		c6 := run_cell(&cfg, .H6_FALSE_SPRING, .CLEAN, n_lives, n_ticks, 0xD600_0001)
		c7 := run_cell(&cfg, .H7_SEASONS, .CLEAN, n_lives, n_ticks, 0xD700_0001, 192)
		// Joint score: sum net utilities minus 2x wasted VOID probes (balanced multi-objective!)
		j_sc := c5.net_util_sum + c6.net_util_sum + c7.net_util_sum - i64(c2.unprod_sum) * 8
		rows[vi] = Hillclimb_Row{
			vlaw         = vl,
			h2_void_inv  = c2.inv_sum,
			h5_bloom_lat = c5.bloom_lat_sum,
			h5_bloom_hit = c5.bloom_disc_sum,
			h5_net_sum   = c5.net_util_sum,
			h6_fs_net    = c6.net_util_sum,
			h7_seas_net  = c7.net_util_sum,
			joint_score  = j_sc,
		}
		if j_sc > best_j { best_j = j_sc; best_vlaw = vl }
	}
	return rows, best_vlaw
}

// Section 8.1: THE TWIN EXPERIMENT!
// Genetically identical newborns develop in STATIONARY vs FAST (period=192),
// then enter an IDENTICAL third probe environment (period=384, 2048 ticks):
//   - Raw twin continuation (no swap)
//   - Selective viscosity-only transplant (swap nu & tau ONLY!)
//   - Selective utility-only transplant (swap j_hat & predictors ONLY!)
//   - Shuffled relationship-specific viscosity
Twin_Report :: struct {
	n_twins:                u32,
	stat_dev_tau_b_avg:     u64,
	fast_dev_tau_b_avg:     u64,
	stat_dev_nu_b_avg:      i64,
	fast_dev_nu_b_avg:      i64,
	// In identical third environment (period=384, 2048 ticks):
	stat_probe_probes:      u64,
	fast_probe_probes:      u64,
	stat_probe_net:         i64,
	fast_probe_net:         i64,
	// Viscosity transplant (stat body + fast viscosity!):
	transplanted_probes:    u64,
	transplanted_net:       i64,
	// Utility-only transplant (stat body + fast task predictors, keeps stat viscosity!):
	util_trans_probes:      u64,
	// Shuffled rel viscosity on fast twin:
	shuffled_net:           i64,
}

run_twin_experiment :: proc(best_vlaw: Visc_Law, n_twins: u32) -> (rep: Twin_Report) {
	rep.n_twins = n_twins
	cfg := default_cfg(.V6_ACQ_VISC, .EMA_Q12, best_vlaw)
	for ti in u32(0) ..< n_twins {
		sd := u64(0x7100_0001) + u64(ti) * 0x9E37_79B9_7F4A_7C15
		// Develop twin A in STATIONARY (period=0) and twin B in FAST (period=192)
		s_stat, s_fast: Soma_State
		soma_init(&s_stat, &cfg, sd)
		soma_init(&s_fast, &cfg, sd) // genetically identical!
		e_stat := eden_init(.H7_SEASONS, .CLEAN, sd, 0)
		e_fast := eden_init(.H7_SEASONS, .CLEAN, sd, 192)
		_ = step_organism_lifetime(&s_stat, &cfg, &e_stat, 2048)
		_ = step_organism_lifetime(&s_fast, &cfg, &e_fast, 2048)
		rep.stat_dev_tau_b_avg += u64(s_stat.rels[REL_B].tau)
		rep.fast_dev_tau_b_avg += u64(s_fast.rels[REL_B].tau)
		rep.stat_dev_nu_b_avg  += i64(s_stat.rels[REL_B].nu)
		rep.fast_dev_nu_b_avg  += i64(s_fast.rels[REL_B].nu)

		// Clone states for 5 matched probes in IDENTICAL third environment (period=384)!
		p_sd := sd ~ 0xABCD_EF01
		// 1. Stationary twin unswapped
		c1 := s_stat; ep1 := eden_init(.H7_SEASONS, .CLEAN, p_sd, 384)
		m1 := step_organism_lifetime(&c1, &cfg, &ep1, 2048, nil, 0)
		rep.stat_probe_probes += u64(m1.total_probes); rep.stat_probe_net += m1.net_util
		// 2. Fast twin unswapped
		c2 := s_fast; ep2 := eden_init(.H7_SEASONS, .CLEAN, p_sd, 384)
		m2 := step_organism_lifetime(&c2, &cfg, &ep2, 2048, nil, 0)
		rep.fast_probe_probes += u64(m2.total_probes); rep.fast_probe_net += m2.net_util
		// 3. Transplant FAST twin's viscosity (nu, nu_slow, tau) -> STATIONARY twin's body!
		c3 := s_stat
		for ri in 0 ..< OP_NUM_RELS {
			c3.rels[ri].nu = s_fast.rels[ri].nu
			c3.rels[ri].nu_slow = s_fast.rels[ri].nu_slow
			c3.rels[ri].tau = s_fast.rels[ri].tau
			c3.rels[ri].mu_err_q8 = s_fast.rels[ri].mu_err_q8
		}
		ep3 := eden_init(.H7_SEASONS, .CLEAN, p_sd, 384)
		m3 := step_organism_lifetime(&c3, &cfg, &ep3, 2048, nil, 0)
		rep.transplanted_probes += u64(m3.total_probes); rep.transplanted_net += m3.net_util
		// 4. Utility-only transplant (swap predictors & j_hat, keep stationary viscosity!)
		c4 := s_stat
		c4.cnt_a = s_fast.cnt_a; c4.cnt_b = s_fast.cnt_b; c4.cnt_ab = s_fast.cnt_ab
		for ri in 0 ..< OP_NUM_RELS { c4.rels[ri].j_hat = s_fast.rels[ri].j_hat }
		ep4 := eden_init(.H7_SEASONS, .CLEAN, p_sd, 384)
		m4 := step_organism_lifetime(&c4, &cfg, &ep4, 2048, nil, 0)
		rep.util_trans_probes += u64(m4.total_probes)
		// 5. Shuffled relationship-specific viscosity (rotate A->B->COOP->A)
		c5 := s_fast
		t_nu, t_tau := c5.rels[0].nu, c5.rels[0].tau
		c5.rels[0].nu, c5.rels[0].tau = c5.rels[1].nu, c5.rels[1].tau
		c5.rels[1].nu, c5.rels[1].tau = c5.rels[2].nu, c5.rels[2].tau
		c5.rels[2].nu, c5.rels[2].tau = t_nu, t_tau
		ep5 := eden_init(.H7_SEASONS, .CLEAN, p_sd, 384)
		m5 := step_organism_lifetime(&c5, &cfg, &ep5, 2048, nil, 0)
		rep.shuffled_net += m5.net_util
	}
	return rep
}

// Section 8: Complete 9-Intervention Causal Suite on best V6 candidate!
Ablation_Row :: struct {
	name:       string,
	h1_syn_net: i64,
	h2_void_inv: u64,
	h5_lat_avg: u64,
	h5_net:     i64,
	h7_net:     i64,
}

run_causal_ablations :: proc(best_vlaw: Visc_Law, n_lives, n_ticks: u32) -> [8]Ablation_Row {
	intervs := [8]Intervention_Id{
		.NONE, .FREEZE_VISC, .RESET_VISC_ONLY, .RESET_UTIL_ONLY,
		.SEVER_COOP, .NO_FEEDBACK, .MATCHED_FIXED_CD, .SHUFFLE_REL_VISC,
	}
	names := [8]string{
		"FULL_V6", "FREEZE_VISC", "RESET_VISC_ONLY", "RESET_UTIL_ONLY",
		"SEVER_COOP", "NO_FEEDBACK", "MATCHED_FIXED_CD", "SHUFFLE_REL_VISC",
	}
	out: [8]Ablation_Row
	for ii in 0 ..< 8 {
		iv := intervs[ii]
		cfg := default_cfg(.V6_ACQ_VISC, .EMA_Q12, best_vlaw, iv)
		// For RESET_VISC_ONLY / RESET_UTIL_ONLY / SHUFFLE_REL_VISC, intervene at midpoint t=2048
		if iv == .RESET_VISC_ONLY || iv == .RESET_UTIL_ONLY || iv == .SHUFFLE_REL_VISC {
			h1n, h5n, h7n: i64
			h2i, h5l: u64
			for li in u32(0) ..< n_lives {
				sd := u64(0xAB00_0001) + u64(li) * 0x9E37_79B9_7F4A_7C15
				apply_mid :: proc(s: ^Soma_State, iv: Intervention_Id, cfg: ^Org_Config) {
					if iv == .RESET_VISC_ONLY {
						for ri in 0 ..< OP_NUM_RELS { s.rels[ri].nu = cfg.nu_init; s.rels[ri].nu_slow = cfg.nu_init; s.rels[ri].tau = cfg.tau_min }
					} else if iv == .RESET_UTIL_ONLY {
						s.cnt_a = {}; s.cnt_b = {}; s.cnt_ab = {}
						for ri in 0 ..< OP_NUM_RELS { s.rels[ri].j_hat = 0; s.rels[ri].j_sum = 0; s.rels[ri].n_pulls = 0 }
					} else {
						tn, tt := s.rels[0].nu, s.rels[0].tau
						s.rels[0].nu, s.rels[0].tau = s.rels[1].nu, s.rels[1].tau
						s.rels[1].nu, s.rels[1].tau = s.rels[2].nu, s.rels[2].tau
						s.rels[2].nu, s.rels[2].tau = tn, tt
					}
				}
				half := n_ticks >> 1
				// H1
				e1 := eden_init(.H1_SYNERGIA, .CLEAN, sd); s1: Soma_State; soma_init(&s1, &cfg, sd)
				m1a := step_organism_lifetime(&s1, &cfg, &e1, half, nil, 0); apply_mid(&s1, iv, &cfg)
				m1b := step_organism_lifetime(&s1, &cfg, &e1, half, nil, half); h1n += m1a.net_util + m1b.net_util
				// H2
				e2 := eden_init(.H2_VOID, .CLEAN, sd); s2: Soma_State; soma_init(&s2, &cfg, sd)
				m2a := step_organism_lifetime(&s2, &cfg, &e2, half, nil, 0); apply_mid(&s2, iv, &cfg)
				m2b := step_organism_lifetime(&s2, &cfg, &e2, half, nil, half); h2i += m2a.invest_ticks + m2b.invest_ticks
				// H5
				e5 := eden_init(.H5_SILENT_BLOOM, .CLEAN, sd); s5: Soma_State; soma_init(&s5, &cfg, sd)
				m5a := step_organism_lifetime(&s5, &cfg, &e5, half, nil, 0); apply_mid(&s5, iv, &cfg)
				m5b := step_organism_lifetime(&s5, &cfg, &e5, half, nil, half); h5n += m5a.net_util + m5b.net_util; h5l += u64(m5a.bloom_latency)
				// H7
				e7 := eden_init(.H7_SEASONS, .CLEAN, sd, 192); s7: Soma_State; soma_init(&s7, &cfg, sd)
				m7a := step_organism_lifetime(&s7, &cfg, &e7, half, nil, 0); apply_mid(&s7, iv, &cfg)
				m7b := step_organism_lifetime(&s7, &cfg, &e7, half, nil, half); h7n += m7a.net_util + m7b.net_util
			}
			out[ii] = {names[ii], h1n, h2i, h5l, h5n, h7n}
		} else {
			c1 := run_cell(&cfg, .H1_SYNERGIA, .CLEAN, n_lives, n_ticks, 0xAB00_0001)
			c2 := run_cell(&cfg, .H2_VOID, .CLEAN, n_lives, n_ticks, 0xAB00_0001)
			c5 := run_cell(&cfg, .H5_SILENT_BLOOM, .CLEAN, n_lives, n_ticks, 0xAB00_0001)
			c7 := run_cell(&cfg, .H7_SEASONS, .CLEAN, n_lives, n_ticks, 0xAB00_0001, 192)
			out[ii] = {names[ii], c1.net_util_sum, c2.inv_sum, c5.bloom_lat_sum, c5.net_util_sum, c7.net_util_sum}
		}
	}
	return out
}

// Stage E: Sealed EXILE Transfer Evaluation (FROZEN config, zero tuning!)
run_stage_e_exile :: proc(best_vlaw: Visc_Law, n_lives, n_ticks: u32) -> [OP_NUM_ARMS]Cell_Agg {
	out: [OP_NUM_ARMS]Cell_Agg
	for ai in 0 ..< OP_NUM_ARMS {
		arm := Arm_Id(ai)
		cfg := default_cfg(arm, .EMA_Q12, best_vlaw)
		out[ai] = run_cell(&cfg, .H8_EXILE_SEALED, .CORRUPTED, n_lives, n_ticks, 0xE817_E001)
	}
	return out
}

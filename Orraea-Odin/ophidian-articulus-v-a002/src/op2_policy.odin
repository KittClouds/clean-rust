package ophidian_v2

// ============================================================================
// RECONCILED POLICY ENGINE & SHARED PROBE EXECUTOR (REC-04..REC-09)
// - Common fixed-point utility scale S = 16 (Q4) across ALL estimators!
// - Shared probe executor across L in {1, 8, 32} for ALL compatible arms!
// - Strong nonstationary baseline: V8_DISC_UCB (gamma = 15/16)!
// - 3-stage opportunity discovery: T_v, T_r (observable D_t(B)==1), T_a + dwell!
// - Matched-schedule replay (S0..S6) in both invest-only & full-action modes!
// - Shared policy core executes IDENTICALLY on R1 (reduced) and N1 (live)!
//
// Zero floats, zero `do`, zero `/` or `%` inside `src/*.odin`.
// ============================================================================

default_cfg2 :: proc "contextless" (
	arm: Arm_Id,
	est: Estimator_Id,
	exec_path: Exec_Path = .R1_RECON,
	probe_len: u32 = 8,
	vlaw: Visc_Law = .V_ASYM,
	interv: Intervention_Id = .NONE,
) -> Org2_Config {
	return Org2_Config{
		arm           = arm,
		est           = est,
		vlaw          = vlaw,
		exec_path     = exec_path,
		probe_len     = probe_len,
		fixed_period  = 64,
		fixed_tau     = 192,
		nu_init       = 32,
		thicken_up    = 64,
		soften_dn     = 48,
		tau_min       = 32,
		tau_max       = 512,
		adopt_thr     = OP2_ADOPT_THR,
		sustain_dwell = OP2_SUSTAIN_DWELL,
		probe_budget  = 0,
		interv        = interv,
		cost          = DEFAULT_COST,
		legacy_a001_scale = (exec_path == .R0_HIST || exec_path == .N0_LIVE_A001),
		legacy_a001_ucb_1t = (exec_path == .R0_HIST || exec_path == .N0_LIVE_A001),
	}
}

core_init :: proc "contextless" (c: ^Soma2_Core, cfg: ^Org2_Config, seed: u64) {
	c^ = {}
	c.rng_state = mix64(seed ~ 0x504D_0002)
	c.active_rel = REL_A
	c.incumb_rel = REL_A
	c.last_incumb = REL_A
	c.coop_severed = (cfg.interv == .SEVER_COOP)
	c.recog_flag_rel = REL_NONE
	for i in 0 ..< OP2_NUM_RELS {
		c.rels[i].nu = cfg.nu_init
		c.rels[i].nu_slow = cfg.nu_init
		c.rels[i].tau = cfg.fixed_tau if cfg.arm == .V5_FIXED_VISC else clamp_u32(u32(cfg.nu_init) + 24, cfg.tau_min, cfg.tau_max)
		c.rels[i].mu_err_q8 = 32
		c.rels[i].j_hat_q4 = 0
	}
}

@(private)
compute_tau2 :: #force_inline proc "contextless" (r: ^Rel2_State, cfg: ^Org2_Config) -> u32 {
	if cfg.interv == .MATCHED_FIXED_CD { return cfg.fixed_tau }
	if cfg.vlaw == .V_OUTCOME_TAU {
		return clamp_u32(r.tau, cfg.tau_min, cfg.tau_max)
	}
	nu_eff := r.nu
	if cfg.vlaw == .V_DUAL {
		nu_eff = ((r.nu * 3) + r.nu_slow) >> 2
	}
	if cfg.vlaw == .V_LST_MU {
		nu_eff = max(0, nu_eff - (r.mu_err_q8 >> 2))
	}
	raw := i32(cfg.tau_min) + nu_eff
	if cfg.arm == .V7_REL_CREDIT && r.rel_cred > 0 {
		raw -= r.rel_cred
	}
	return clamp_u32(u32(max(raw, 0)), cfg.tau_min, cfg.tau_max)
}

@(private)
update_viscosity2 :: proc "contextless" (c: ^Soma2_Core, rel_i: u8, gain_q4: i32, cfg: ^Org2_Config, sat_cnt: ^u32) {
	if cfg.interv == .FREEZE_VISC || cfg.interv == .NO_FEEDBACK { return }
	r := &c.rels[rel_i]
	r.last_gain_q4 = gain_q4
	productive := gain_q4 > (cfg.adopt_thr << OP2_SCALE_SH)
	if productive { r.prod_cnt += 1 } else { r.unprod_cnt += 1 }

	switch cfg.vlaw {
	case .V_ADD:
		if productive { r.nu = clamp_i32(r.nu - cfg.soften_dn, 0, i32(cfg.tau_max)) }
		else { r.nu = clamp_i32(r.nu + cfg.thicken_up, 0, i32(cfg.tau_max)) }
	case .V_MUL:
		if productive { r.nu = r.nu >> 1 }
		else {
			nv := r.nu + (r.nu >> 1) + 16
			if nv > i32(cfg.tau_max) { nv = i32(cfg.tau_max); sat_cnt^ += 1 }
			r.nu = nv
		}
	case .V_ASYM:
		if productive { r.nu = clamp_i32(r.nu >> 2, 0, i32(cfg.tau_max)) }
		else {
			nv := r.nu + cfg.thicken_up
			if nv > i32(cfg.tau_max) { nv = i32(cfg.tau_max); sat_cnt^ += 1 }
			r.nu = nv
		}
	case .V_DUAL:
		if productive {
			r.nu = r.nu >> 2
			r.nu_slow = clamp_i32(r.nu_slow - (cfg.soften_dn >> 1), 0, i32(cfg.tau_max))
		} else {
			r.nu = clamp_i32(r.nu + cfg.thicken_up, 0, i32(cfg.tau_max))
			r.nu_slow = clamp_i32(r.nu_slow + (cfg.thicken_up >> 2), 0, i32(cfg.tau_max))
		}
	case .V_CTX:
		elapsed := c.tick - c.last_switch_t
		if productive { r.nu = r.nu >> 2 }
		else {
			step := (cfg.thicken_up >> 1) if elapsed < 256 else (cfg.thicken_up + (cfg.thicken_up >> 1))
			r.nu = clamp_i32(r.nu + step, 0, i32(cfg.tau_max))
		}
	case .V_OUTCOME_TAU:
		if productive {
			r.tau = clamp_u32(r.tau >> 1, cfg.tau_min, cfg.tau_max)
			r.nu = i32(r.tau)
		} else {
			nt := r.tau + (r.tau >> 1) + 12
			if nt > cfg.tau_max { nt = cfg.tau_max; sat_cnt^ += 1 }
			r.tau = nt; r.nu = i32(nt)
		}
	case .V_LST_MU:
		e_q8: i32 = 0 if productive else 256
		r.mu_err_q8 = clamp_i32(r.mu_err_q8 + ((e_q8 - r.mu_err_q8) >> 3), 12, 240)
		if productive { r.nu = r.nu >> 2 }
		else { r.nu = clamp_i32(r.nu + (r.mu_err_q8 >> 1), 0, i32(cfg.tau_max)) }
	}
	if cfg.arm == .V7_REL_CREDIT {
		if productive { r.rel_cred = clamp_i32(r.rel_cred + 64, -128, 256) }
		else { r.rel_cred = clamp_i32(r.rel_cred - 16, -128, 256) }
	}
	r.tau = compute_tau2(r, cfg)
}

// Score helper: ALWAYS Q4 common scale when !cfg.legacy_a001_scale!
@(private)
arm_score :: #force_inline proc "contextless" (c: ^Soma2_Core, cfg: ^Org2_Config, ri: u8, t: u32, with_fresh: bool) -> i32 {
	r := &c.rels[ri]
	if cfg.arm == .V8_DISC_UCB {
		eff_tot_q8 := c.rels[0].disc_n_q8 + c.rels[1].disc_n_q8 + c.rels[2].disc_n_q8
		q_est_q4 := exact_div_round_raw(r.disc_sum_q4 << 8, max(r.disc_n_q8, 1)) if r.disc_n_q8 > 0 else 0
		return q_est_q4 + disc_ucb_bonus_q4(eff_tot_q8, r.disc_n_q8)
	}
	q := r.j_hat_q4
	b := ucb_bonus_q4(t, r.n_pulls)
	f: i32 = fresh_bonus_q4(r.age) if with_fresh else 0
	return q + b + f
}

// Helper: choose relationship & optionally open a probe window (shared by R1 and N1!)
@(private)
select_rel_tick :: proc "contextless" (
	c: ^Soma2_Core,
	cfg: ^Org2_Config,
	t: u32,
	sched_map: []u8, // optional per-tick schedule (REL_NONE or 0..2); nil if natural
	m: ^Lifetime_Metrics2,
) -> (chosen: u8, is_probe_tick: bool) {
	c.recog_flag_rel = REL_NONE
	budget_ok := (cfg.probe_budget == 0) || (c.probe_ticks_used < cfg.probe_budget)

	if c.in_probe {
		if cfg.probe_budget > 0 && c.probe_ticks_used >= cfg.probe_budget {
			// Budget exhausted mid-probe -> record explicit interruption!
			c.in_probe = false
			c.probes_interrupted += 1
			m.n_probe_int += 1
			return c.incumb_rel, false
		}
		return c.probe_rel, true
	}

	// Matched-schedule replay path (REC-08)
	if sched_map != nil && int(t) < len(sched_map) {
		sv := sched_map[t]
		if cfg.replay_mode == .FULL_ACTION {
			if sv < OP2_NUM_RELS {
				return sv, (sv != c.incumb_rel)
			}
			return c.incumb_rel, false
		}
		if sv < OP2_NUM_RELS && budget_ok {
			target_rel := sv
			if cfg.replay_mode == .INVEST_ONLY_TIMES {
				// Use organism's own candidate choice (oldest non-incumbent!)
				target_rel = oldest_non_incumb(c)
			}
			start_probe(c, cfg, target_rel, t, m)
			return target_rel, true
		}
		return c.incumb_rel, false
	}

	// Historical A001 un-equalized 1-tick UCB mode (ONLY for R0_HIST / N0_LIVE_A001!)
	if cfg.legacy_a001_ucb_1t && (cfg.arm == .V3_CUM_UCB || cfg.arm == .V4_FRESH_UCB) {
		if c.rels[REL_A].n_pulls == 0 { return REL_A, false }
		if c.rels[REL_B].n_pulls == 0 { return REL_B, false }
		if c.rels[REL_COOP].n_pulls == 0 { return REL_COOP, false }
		if (t & 7) == 0 && budget_ok {
			best_r := REL_A; best_sc: i32 = min(i32)
			for ri in u8(0) ..< OP2_NUM_RELS {
				sc := arm_score(c, cfg, ri, t, cfg.arm == .V4_FRESH_UCB)
				if sc > best_sc { best_sc = sc; best_r = ri }
			}
			return best_r, (best_r != c.incumb_rel)
		}
		return c.incumb_rel, false
	}

	if !budget_ok { return c.incumb_rel, false }

	// Unified Shared Probe Executor for ALL arms V1..V8 across L in {1, 8, 32}!
	switch cfg.arm {
	case .V0_FIXED:
		return REL_A, false

	case .V1_FIXED_RATE:
		if t > 0 && small_rem_u32(t, cfg.fixed_period) == 0 {
			cand := (c.incumb_rel + 1 + u8((t >> 6) & 1))
			for cand >= OP2_NUM_RELS { cand -= OP2_NUM_RELS }
			if cand == c.incumb_rel { cand += 1; if cand >= OP2_NUM_RELS { cand = 0 } }
			start_probe(c, cfg, cand, t, m)
			return cand, true
		}

	case .V2_COMPETENCE:
		if t >= 64 && c.err_ema_q8 >= 97 && (t - c.last_probe_tick >= 48 || !c.have_probe) {
			cand := oldest_non_incumb(c)
			start_probe(c, cfg, cand, t, m)
			return cand, true
		}

	case .V3_CUM_UCB, .V4_FRESH_UCB, .V8_DISC_UCB:
		// Bootstrap every relationship once with a probe window L (no hidden oracle!)
		for ri in u8(0) ..< OP2_NUM_RELS {
			if c.rels[ri].n_pulls == 0 {
				if ri == c.incumb_rel { return ri, false }
				start_probe(c, cfg, ri, t, m)
				return ri, true
			}
		}
		// Equalized decision cadence: check every max(8, probe_len) ticks (for L=1, every 8 ticks; L=8, every 8; L=32, every 32)!
		// Better: allow check whenever (t & 7) == 0 (since !c.in_probe guards overlap automatically!)
		if (t & 7) == 0 {
			best_r := c.incumb_rel; best_sc: i32 = min(i32)
			for ri in u8(0) ..< OP2_NUM_RELS {
				sc := arm_score(c, cfg, ri, t, cfg.arm == .V4_FRESH_UCB)
				if sc > best_sc { best_sc = sc; best_r = ri }
			}
			if best_r != c.incumb_rel {
				start_probe(c, cfg, best_r, t, m)
				return best_r, true
			}
		}

	case .V5_FIXED_VISC, .V6_ACQ_VISC, .V7_REL_CREDIT:
		cand_to_probe: u8 = REL_NONE
		stressed := (t >= 32 && c.err_ema_q8 >= 100)
		best_over: i32 = -1
		for ri in u8(0) ..< OP2_NUM_RELS {
			if ri == c.incumb_rel { continue }
			base_due := cfg.fixed_tau if cfg.arm == .V5_FIXED_VISC else c.rels[ri].tau
			due := (base_due >> 1) if stressed else base_due
			if c.rels[ri].age >= due {
				over := i32(c.rels[ri].age - due)
				if over > best_over { best_over = over; cand_to_probe = ri }
			}
		}
		if cand_to_probe < OP2_NUM_RELS {
			start_probe(c, cfg, cand_to_probe, t, m)
			return cand_to_probe, true
		}
	}
	return c.incumb_rel, false
}

@(private)
oldest_non_incumb :: #force_inline proc "contextless" (c: ^Soma2_Core) -> u8 {
	cand: u8 = REL_NONE
	best_age: u32 = 0
	for ri in u8(0) ..< OP2_NUM_RELS {
		if ri == c.incumb_rel { continue }
		if cand == REL_NONE || c.rels[ri].age > best_age {
			cand = ri; best_age = c.rels[ri].age
		}
	}
	return cand
}

@(private)
start_probe :: #force_inline proc "contextless" (c: ^Soma2_Core, cfg: ^Org2_Config, rel: u8, t: u32, m: ^Lifetime_Metrics2) {
	c.in_probe = true
	c.probe_rel = rel
	c.probe_len_cur = max(cfg.probe_len, 1)
	c.probe_rem = c.probe_len_cur
	c.probe_acc_raw = 0
	c.probe_ticks = 0
	c.probe_inc_ref_q4 = c.rels[c.incumb_rel].j_hat_q4
	c.probe_inc_age = c.rels[c.incumb_rel].age
	c.probes_started += 1
	m.n_probe_start += 1
	m.inc_age_sum += u64(c.probe_inc_age)
	m.inc_age_cnt += 1
	if c.have_probe {
		m.interval_sum += u64(t - c.last_probe_tick)
		m.interval_cnt += 1
	}
	c.last_probe_tick = t
	c.have_probe = true
}

// Common post-tick estimator, probe close, viscosity update, and 3-stage discovery tracking!
@(private)
post_tick_update :: proc "contextless" (
	c: ^Soma2_Core,
	cfg: ^Org2_Config,
	ev: ^Eden2_Tick_Out,
	es: ^Eden2_Stream,
	chosen: u8,
	is_probe_tick: bool,
	hit: bool,
	net_tick: i32,
	r_tick: i32,
	w_tick: u64,
	comm_tick: u64,
	bad_crc_tick: u64,
	t: u32,
	m: ^Lifetime_Metrics2,
	out_sched: []u8, // optional capture array (length n_ticks)
	out_full: []u8,  // optional full chosen[t] capture
) {
	if out_sched != nil && int(t) < len(out_sched) {
		out_sched[t] = chosen if (is_probe_tick && c.probe_ticks == 0 && c.in_probe) else REL_NONE
	}
	if out_full != nil && int(t) < len(out_full) {
		out_full[t] = chosen
	}

	if is_probe_tick { c.probe_ticks_used += 1 }
	if hit { m.hits += 1 }
	m.raw_reward += i64(r_tick)
	m.work_cost += w_tick
	m.comm_packets += comm_tick
	m.comm_bad_crc += bad_crc_tick
	m.n_obs += 1
	inv_tick: u64 = 1 if is_probe_tick else 0
	m.invest_ticks += inv_tick
	m.net_util += i64(net_tick)
	if chosen == REL_A { m.a_ticks += 1 }
	else if chosen == REL_B { m.b_ticks += 1 }
	else { m.coop_ticks += 1 }

	// Evaluator-only oracle utility & regret
	opt_w: i32 = 2 if ev.opt_rel == REL_COOP else 1
	opt_c: i32 = 1 if ev.opt_rel == REL_COOP else 0
	opt_net := i64(ev.opt_r - cfg.cost.lam_w * opt_w - cfg.cost.lam_m * opt_c)
	m.oracle_util += opt_net
	reg_t := opt_net - i64(net_tick)
	m.regret += reg_t
	if es.t0_change > 0 && t >= es.t0_change { m.opp_regret += reg_t }

	// Update ages (executed = 0, unexecuted += 1)
	for ri in u8(0) ..< OP2_NUM_RELS {
		if ri == chosen { c.rels[ri].age = 0 } else { c.rels[ri].age += 1 }
	}

	// Update utility estimators (STRICTLY Q4 common scale when !legacy_a001_scale!)
	if cfg.interv != .NO_FEEDBACK {
		rr := &c.rels[chosen]
		rr.n_pulls += 1
		if cfg.arm == .V8_DISC_UCB {
			// Discount ALL arms by gamma = 15/16 (x - (x >> 4)) every tick!
			for ri in 0 ..< OP2_NUM_RELS {
				c.rels[ri].disc_sum_q4 -= (c.rels[ri].disc_sum_q4 >> 4)
				c.rels[ri].disc_n_q8   -= (c.rels[ri].disc_n_q8 >> 4)
			}
			rr.disc_sum_q4 += i64(net_tick << OP2_SCALE_SH)
			rr.disc_n_q8   += 256
			rr.j_hat_q4 = exact_div_round_raw(rr.disc_sum_q4 << 8, max(rr.disc_n_q8, 1))
		} else if cfg.est == .CUM_MEAN {
			rr.j_sum += i64(net_tick)
			if cfg.legacy_a001_scale {
				// Exact historical A001 bug: unscaled 1x CUM_MEAN!
				rr.j_hat_q4 = i32(zero_div_i64_u32_legacy(rr.j_sum, rr.n_pulls))
			} else {
				rr.j_hat_q4 = exact_div_round_q4(rr.j_sum, rr.n_pulls)
			}
		} else {
			if cfg.legacy_a001_scale {
				rr.j_hat_q4 = rr.j_hat_q4 + (((net_tick << 4) - rr.j_hat_q4) >> 4)
			} else {
				rr.j_hat_q4 = ema_q4_update(rr.j_hat_q4, net_tick)
			}
		}
		if chosen == c.incumb_rel && !is_probe_tick {
			e_q8: i32 = 0 if hit else 256
			c.err_ema_q8 = c.err_ema_q8 + ((e_q8 - c.err_ema_q8) >> 4)
		}
	}

	// Track target opportunity (REC-07):
	// For H5_SILENT_BLOOM (bloom_e1), target is REL_B at t >= 1024.
	// For H8R_EXILE_RECON, target is REL_COOP silent bloom at t >= 768.
	target_rel: u8 = REL_NONE
	if es.hab == .H5_SILENT_BLOOM && es.bloom_e1 && t >= es.t0_change { target_rel = REL_B }
	else if es.hab == .H8R_EXILE_RECON && t >= 768 && t < 1433 { target_rel = REL_COOP }

	if target_rel < OP2_NUM_RELS && m.visited == 0 && chosen == target_rel {
		m.visited = 1
		m.tv_vis_lat = t - es.t0_change
	}

	// Close probe window & emit observable recognition event D_t(r) == 1!
	thr_q4 := cfg.adopt_thr if (cfg.legacy_a001_scale && cfg.est == .CUM_MEAN) else (cfg.adopt_thr << OP2_SCALE_SH)
	if c.in_probe {
		c.probe_acc_raw += i64(net_tick)
		c.probe_ticks += 1
		c.probe_rem -= 1
		if c.probe_rem == 0 {
			c.in_probe = false
			c.probes_completed += 1
			m.n_probe_done += 1
			// Exact Q4 probe mean & incumbent ref comparison
			probe_mean_q4 := exact_div_round_raw(c.probe_acc_raw, max(c.probe_len_cur, 1)) if (cfg.legacy_a001_scale && cfg.est == .CUM_MEAN) else exact_div_round_q4(c.probe_acc_raw, max(c.probe_len_cur, 1))
			inc_ref_q4 := c.probe_inc_ref_q4
			gain_q4 := probe_mean_q4 - inc_ref_q4
			recog := (gain_q4 > thr_q4)
			if recog {
				c.recog_flag_rel = c.probe_rel
				m.prod_probes += 1
				// Audit FALSE_RECOGNITION against evaluator expected hit rate (never exposed to organism!)
				if ev.exp_hit_q8[c.probe_rel] + 8 < ev.exp_hit_q8[c.incumb_rel] {
					m.false_recog_cnt += 1
				}
				if target_rel < OP2_NUM_RELS && c.probe_rel == target_rel && m.recognized == 0 {
					m.recognized = 1
					m.tr_rec_lat = t - es.t0_change
				}
				// Common adoption rule (only when NOT blocked by legacy FULL_ACTION replay!)
				if cfg.replay_mode != .FULL_ACTION {
					old_inc := c.incumb_rel
					c.last_incumb = old_inc
					c.incumb_rel = c.probe_rel
					c.last_switch_t = t
					c.err_ema_q8 = 32
					m.switches += 1
					if ev.exp_hit_q8[c.incumb_rel] + 8 < ev.exp_hit_q8[old_inc] {
						m.false_adopt_cnt += 1
					}
					if target_rel < OP2_NUM_RELS && c.incumb_rel == target_rel && m.adopted == 0 {
						m.adopted = 1
						m.ta_ado_lat = t - es.t0_change
						c.adopt_active = true
						c.adopt_hold = 0
					}
				}
			} else {
				m.unprod_probes += 1
			}
			if cfg.arm == .V6_ACQ_VISC || cfg.arm == .V7_REL_CREDIT {
				// Scale back to raw gain if legacy unscaled CUM_MEAN
				update_viscosity2(c, c.probe_rel, gain_q4, cfg, &m.saturations)
			}
		}
	} else if cfg.legacy_a001_ucb_1t && (cfg.arm == .V3_CUM_UCB || cfg.arm == .V4_FRESH_UCB) && chosen != c.incumb_rel {
		if c.rels[chosen].j_hat_q4 > c.rels[c.incumb_rel].j_hat_q4 + thr_q4 {
			c.recog_flag_rel = chosen
			if target_rel < OP2_NUM_RELS && chosen == target_rel && m.recognized == 0 {
				m.recognized = 1
				m.tr_rec_lat = t - es.t0_change
			}
			c.incumb_rel = chosen
			c.last_switch_t = t
			m.switches += 1
			if target_rel < OP2_NUM_RELS && chosen == target_rel && m.adopted == 0 {
				m.adopted = 1
				m.ta_ado_lat = t - es.t0_change
				c.adopt_active = true
				c.adopt_hold = 0
			}
		}
	}

	// Track sustained adoption dwell!
	if c.adopt_active && target_rel < OP2_NUM_RELS {
		if c.incumb_rel == target_rel {
			c.adopt_hold += 1
			if c.adopt_hold >= cfg.sustain_dwell {
				m.sustained = 1
			}
		} else {
			c.adopt_active = false
			c.adopt_hold = 0
		}
	}
	c.active_rel = c.incumb_rel
}

@(private)
finalize_discovery_outcome :: proc "contextless" (m: ^Lifetime_Metrics2, es: ^Eden2_Stream, horizon: u32) {
	if es.t0_change > 0 && horizon > es.t0_change {
		cens := horizon - es.t0_change
		if m.visited == 0 { m.tv_vis_lat = cens }
		if m.recognized == 0 { m.tr_rec_lat = cens }
		if m.adopted == 0 { m.ta_ado_lat = cens }
	}
	if m.false_adopt_cnt > 0 && m.adopted == 0 {
		m.disc_outcome = .FALSE_ADOPTION
	} else if m.sustained == 1 {
		m.disc_outcome = .ADOPTED_SUSTAINED
	} else if m.adopted == 1 {
		m.disc_outcome = .ADOPTED_TRANSIENT
	} else if m.recognized == 1 {
		m.disc_outcome = .RECOGNIZED_UNADOPTED
	} else if m.false_recog_cnt > 0 && m.visited == 0 {
		m.disc_outcome = .FALSE_RECOGNITION
	} else if m.visited == 1 {
		m.disc_outcome = .VISITED_UNRECOGNIZED
	} else {
		m.disc_outcome = .UNVISITED
	}
}

// ============================================================================
// R0 / R1 Reduced-Model Lifetime Runner (exact same Soma2_Core as N1!)
// ============================================================================
step_reduced_lifetime :: proc "contextless" (
	c: ^Soma2_Core,
	k: ^Reduced_Task_K,
	cfg: ^Org2_Config,
	es: ^Eden2_Stream,
	n_ticks: u32,
	sched_map: []u8 = nil,
	out_sched: []u8 = nil,
	out_full: []u8 = nil,
	t_offset: u32 = 0,
) -> (m: Lifetime_Metrics2) {
	m.ticks = n_ticks
	m.donor_state_bytes = u64(size_of(Reduced_Task_K))
	for lt in u32(0) ..< n_ticks {
		t := t_offset + lt
		c.tick = t
		ev := eden2_step(es, t)
		chosen, is_probe := select_rel_tick(c, cfg, t, sched_map, &m)

		pred: u8 = 0; z_obs: u8 = 0
		w_tick: u64 = 1; comm_tick: u64 = 0
		if chosen == REL_A {
			pred = 1 if k.cnt_a[ev.x_idx] > 0 else 0
			z_obs = ev.z_a
		} else if chosen == REL_B {
			pred = 1 if k.cnt_b[ev.y_idx] > 0 else 0
			z_obs = ev.z_b
		} else {
			w_tick = 2; comm_tick = 1
			got_x: u8 = 0 if c.coop_severed else ev.x_bit
			jkey := int((got_x << 1) | ev.y_bit)
			pred = 1 if k.cnt_ab[jkey] > 0 else 0
			z_obs = ev.z_coop
		}
		hit := (pred == z_obs)
		r_tick: i32 = OP2_REWARD_HIT if hit else 0
		inv_tick: i32 = 1 if is_probe else 0
		net_tick := r_tick - cfg.cost.lam_w * i32(w_tick) - cfg.cost.lam_m * i32(comm_tick) - cfg.cost.lam_i * inv_tick

		// Update executed relationship ONLY (zero shadow learning!)
		if cfg.interv != .NO_FEEDBACK {
			d: i32 = 1 if z_obs == 1 else -1
			if chosen == REL_A {
				k.cnt_a[ev.x_idx] = i8(clamp_i32(i32(k.cnt_a[ev.x_idx]) + d, -63, 63))
			} else if chosen == REL_B {
				k.cnt_b[ev.y_idx] = i8(clamp_i32(i32(k.cnt_b[ev.y_idx]) + d, -63, 63))
			} else {
				got_x: u8 = 0 if c.coop_severed else ev.x_bit
				jkey := int((got_x << 1) | ev.y_bit)
				k.cnt_ab[jkey] = i8(clamp_i32(i32(k.cnt_ab[jkey]) + d, -63, 63))
			}
		}
		post_tick_update(c, cfg, &ev, es, chosen, is_probe, hit, net_tick, r_tick, w_tick, comm_tick, 0, t, &m, out_sched, out_full)
	}
	finalize_discovery_outcome(&m, es, t_offset + n_ticks)
	m.final_nu_b = c.rels[REL_B].nu
	m.final_tau_b = c.rels[REL_B].tau
	m.final_nu_coop = c.rels[REL_COOP].nu
	m.final_tau_coop = c.rels[REL_COOP].tau
	return m
}

// ============================================================================
// N0 / N1 CONTINUOUS LIVE-DONOR Lifetime Runner (REAL TileWires-a002 + Donors!)
// Exact same Soma2_Core & probe executor as R1; only K is Live_Body!
// ============================================================================
step_live_lifetime :: proc "contextless" (
	c: ^Soma2_Core,
	body: ^Live_Body,
	cfg: ^Org2_Config,
	es: ^Eden2_Stream,
	n_ticks: u32,
	sched_map: []u8 = nil,
	out_sched: []u8 = nil,
	out_full: []u8 = nil,
	t_offset: u32 = 0,
) -> (m: Lifetime_Metrics2) {
	m.ticks = n_ticks
	m.donor_state_bytes = u64(size_of(Live_Body))
	apply_fb := (cfg.interv != .NO_FEEDBACK)
	for lt in u32(0) ..< n_ticks {
		t := t_offset + lt
		c.tick = t
		ev := eden2_step(es, t)
		chosen, is_probe := select_rel_tick(c, cfg, t, sched_map, &m)

		// Execute real live donor organ & physical wire!
		pred, w_tick, m_tick, bad_crc_tick := live_body_step_rel(body, chosen, &ev, t, apply_fb)
		z_obs := ev.z_a if chosen == REL_A else (ev.z_b if chosen == REL_B else ev.z_coop)
		hit := (pred == z_obs)
		r_tick: i32 = OP2_REWARD_HIT if hit else 0
		inv_tick: i32 = 1 if is_probe else 0
		// Charge logical relationship cost (1 for single organ, 2+1 comm for COOP) so R1 & N1 share identical utility scale!
		// Real hardware work & packet counts are tracked SEPARATELY in m.work_cost & m.comm_packets (REC-06)!
		log_w: i32 = 2 if chosen == REL_COOP else 1
		log_m: i32 = 1 if chosen == REL_COOP else 0
		net_tick := r_tick - cfg.cost.lam_w * log_w - cfg.cost.lam_m * log_m - cfg.cost.lam_i * inv_tick

		post_tick_update(c, cfg, &ev, es, chosen, is_probe, hit, net_tick, r_tick, w_tick, m_tick, bad_crc_tick, t, &m, out_sched, out_full)
	}
	finalize_discovery_outcome(&m, es, t_offset + n_ticks)
	m.walsh_ops = body.walsh_ops
	m.cap_ops   = body.cap_ops
	m.final_nu_b = c.rels[REL_B].nu
	m.final_tau_b = c.rels[REL_B].tau
	m.final_nu_coop = c.rels[REL_COOP].nu
	m.final_tau_coop = c.rels[REL_COOP].tau
	return m
}

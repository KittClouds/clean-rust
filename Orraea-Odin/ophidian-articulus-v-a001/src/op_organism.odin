package ophidian_v

// ============================================================================
// SOMA PRIMA Policy Engine: V0..V7 x {CUM_MEAN, EMA_Q12} + 7 Viscosity Laws
// + 9 Causal Interventions.
// NO habitat IDs, NO hidden change-point signals, NO oracle counterfactuals!
// Zero floats, zero `do`, zero `/` or `%` inside `src/`.
// ============================================================================

soma_init :: proc "contextless" (s: ^Soma_State, cfg: ^Org_Config, seed: u64) {
	s^ = {}
	s.rng_state = mix64(seed ~ 0x504D_0001)
	s.active_rel = REL_A
	s.incumb_rel = REL_A
	s.last_incumb = REL_A
	s.coop_severed = (cfg.interv == .SEVER_COOP)
	for i in 0 ..< OP_NUM_RELS {
		s.rels[i].nu = cfg.nu_init
		s.rels[i].nu_slow = cfg.nu_init
		s.rels[i].tau = cfg.fixed_tau if cfg.arm == .V5_FIXED_VISC else max(cfg.tau_min, min(u32(cfg.nu_init) + 24, cfg.tau_max))
		s.rels[i].mu_err_q8 = 32 // ~12.5% prior baseline error rate (Liquitsugi-inspired)
		s.rels[i].j_hat = 0
	}
}

// Derive reconsideration interval tau = Phi(nu, u, J_hat) in pure integers!
@(private)
compute_tau :: #force_inline proc "contextless" (r: ^Rel_State, cfg: ^Org_Config) -> u32 {
	if cfg.interv == .MATCHED_FIXED_CD { return cfg.fixed_tau }
	if cfg.vlaw == .V_OUTCOME_TAU {
		// Direct outcome-driven interval already maintained in r.tau
		return clamp_u32(r.tau, cfg.tau_min, cfg.tau_max)
	}
	nu_eff := r.nu
	if cfg.vlaw == .V_DUAL {
		// Nested fast + slow viscosity: weighted blend (3*fast + slow) >> 2
		nu_eff = ((r.nu * 3) + r.nu_slow) >> 2
	}
	if cfg.vlaw == .V_LST_MU {
		// Liquitsugi-inspired: higher baseline error rate softens minimum wait slightly
		nu_eff = max(0, nu_eff - (r.mu_err_q8 >> 2))
	}
	// Higher viscosity => longer wait before reopening investigation; bounded by [tau_min, tau_max]
	raw := i32(cfg.tau_min) + nu_eff
	// Relational credit (V7): positive signed credit shortens wait to re-check promising rival
	if cfg.arm == .V7_REL_CREDIT && r.rel_cred > 0 {
		raw -= r.rel_cred
	}
	if raw < i32(cfg.tau_min) { return cfg.tau_min }
	if raw > i32(cfg.tau_max) { return cfg.tau_max }
	return u32(raw)
}

@(private)
clamp_u32 :: #force_inline proc "contextless" (x, lo, hi: u32) -> u32 {
	if x < lo { return lo }
	if x > hi { return hi }
	return x
}

// Update acquired epistemic viscosity from a completed REAL probe outcome G_i!
@(private)
update_viscosity :: proc "contextless" (s: ^Soma_State, rel_i: u8, gain: i32, cfg: ^Org_Config, sat_cnt: ^u32) {
	if cfg.interv == .FREEZE_VISC || cfg.interv == .NO_FEEDBACK { return }
	r := &s.rels[rel_i]
	r.last_gain = gain
	productive := gain > 4 // strictly beats incumbent beyond small jitter
	if productive {
		r.prod_cnt += 1
	} else {
		r.unprod_cnt += 1
	}

	switch cfg.vlaw {
	case .V_ADD:
		if productive {
			r.nu = clamp_i32(r.nu - cfg.soften_dn, 0, i32(cfg.tau_max))
		} else {
			r.nu = clamp_i32(r.nu + cfg.thicken_up, 0, i32(cfg.tau_max))
		}
	case .V_MUL:
		if productive {
			r.nu = r.nu >> 1 // halve resistance immediately on real discovery!
		} else {
			// x1.5 multiplicative growth: nu + (nu >> 1) + 16
			nv := r.nu + (r.nu >> 1) + 16
			if nv > i32(cfg.tau_max) { nv = i32(cfg.tau_max); sat_cnt^ += 1 }
			r.nu = nv
		}
	case .V_ASYM:
		if productive {
			// Fast release (soften sharply when environment yields!)
			r.nu = clamp_i32((r.nu >> 2), 0, i32(cfg.tau_max))
		} else {
			// Measured thickening when repeatedly unproductive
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
		// Context/rate-aware: scale thickening by ticks elapsed since last incumbent switch
		elapsed := s.tick - s.last_switch_t
		if productive {
			r.nu = r.nu >> 2
		} else {
			// Fast-changing history (small elapsed) -> thicken gently; stationary -> thicken boldly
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
			r.tau = nt
			r.nu = i32(nt)
		}
	case .V_LST_MU:
		// Liquitsugi-mu_q16-inspired: track moving error baseline, modulate viscosity by surprise
		e_q8: i32 = 0 if productive else 256
		r.mu_err_q8 = clamp_i32(r.mu_err_q8 + ((e_q8 - r.mu_err_q8) >> 3), 12, 240)
		if productive {
			r.nu = r.nu >> 2
		} else {
			r.nu = clamp_i32(r.nu + (r.mu_err_q8 >> 1), 0, i32(cfg.tau_max))
		}
	}

	// V7 relational credit update (CREDIT-style signed attribution, zero div!)
	if cfg.arm == .V7_REL_CREDIT {
		if productive {
			r.rel_cred = clamp_i32(r.rel_cred + 64, -128, 256)
		} else {
			r.rel_cred = clamp_i32(r.rel_cred - 16, -128, 256)
		}
	}
	r.tau = compute_tau(r, cfg)
}

// Execute one online organism step (zero oracle truth, zero shadow execution!).
// If schedule != nil (matched-schedule replay ablation), forces probe timing from schedule[t].
step_organism_lifetime :: proc "contextless" (
	s: ^Soma_State,
	cfg: ^Org_Config,
	es: ^Eden_Stream,
	n_ticks: u32,
	schedule: []u8 = nil,
	t_offset: u32 = 0,
) -> (m: Lifetime_Metrics) {
	m.ticks = n_ticks
	bloom_seen := false
	last_probe_tick: u32 = 0
	have_probe := false

	for local_t in u32(0) ..< n_ticks {
		t := t_offset + local_t
		s.tick = t
		ev := eden_step(es, t)

		// --- 1. Choose EXACTLY ONE relationship to execute ---
		chosen: u8 = s.incumb_rel
		is_probe_tick := false

		if s.in_probe {
			chosen = s.probe_rel
			is_probe_tick = true
		} else if schedule != nil {
			// Causal ablation: matched-schedule replay forces exact probe sequence!
			sv := schedule[t]
			if sv < OP_NUM_RELS {
				s.in_probe = true
				s.probe_rel = sv
				s.probe_rem = OP_PROBE_LEN
				s.probe_acc = 0
				s.probe_ticks = 0
				chosen = sv
				is_probe_tick = true
			}
		} else {
			switch cfg.arm {
			case .V0_FIXED:
				chosen = REL_A
			case .V1_FIXED_RATE:
				// Fixed interval P = cfg.fixed_period (e.g. 64)
				if t > 0 && (t & (cfg.fixed_period - 1)) == 0 {
					// Round-robin over non-incumbent relationships
					cand := (s.incumb_rel + 1 + u8((t >> 6) & 1))
					for cand >= OP_NUM_RELS { cand -= OP_NUM_RELS }
					if cand == s.incumb_rel { cand = (cand + 1); if cand >= OP_NUM_RELS { cand = 0 } }
					s.in_probe = true; s.probe_rel = cand; s.probe_rem = OP_PROBE_LEN
					s.probe_acc = 0; s.probe_ticks = 0
					chosen = cand; is_probe_tick = true
				}
			case .V2_COMPETENCE:
				// Reactive ONLY: probes when incumbent error rate rises sharply (>= 38% = 97/256)
				// Theoretically blind to H5 SILENT BLOOM (where A stays 85% = 15% error)!
				if t >= 64 && s.err_ema_q8 >= 97 && (t - last_probe_tick >= 48 || !have_probe) {
					cand := (s.incumb_rel + 1)
					if cand >= OP_NUM_RELS { cand = 0 }
					if s.rels[cand].age < s.rels[(cand + 1) if cand + 1 < OP_NUM_RELS else 0].age {
						alt := (cand + 1); if alt >= OP_NUM_RELS { alt = 0 }
						if alt != s.incumb_rel { cand = alt }
					}
					s.in_probe = true; s.probe_rel = cand; s.probe_rem = OP_PROBE_LEN
					s.probe_acc = 0; s.probe_ticks = 0
					chosen = cand; is_probe_tick = true
				}
			case .V3_CUM_UCB:
				// Bootstrap every relationship once first (zero oracle!)
				if s.rels[REL_A].n_pulls == 0 { chosen = REL_A }
				else if s.rels[REL_B].n_pulls == 0 { chosen = REL_B }
				else if s.rels[REL_COOP].n_pulls == 0 { chosen = REL_COOP }
				else if (t & 7) == 0 {
					best_r := REL_A
					best_sc: i32 = min(i32)
					for ri in u8(0) ..< OP_NUM_RELS {
						sc := s.rels[ri].j_hat + ucb_bonus_q4(t, s.rels[ri].n_pulls)
						if sc > best_sc { best_sc = sc; best_r = ri }
					}
					chosen = best_r
					if chosen != s.incumb_rel { is_probe_tick = true }
				}
			case .V4_FRESH_UCB:
				if s.rels[REL_A].n_pulls == 0 { chosen = REL_A }
				else if s.rels[REL_B].n_pulls == 0 { chosen = REL_B }
				else if s.rels[REL_COOP].n_pulls == 0 { chosen = REL_COOP }
				else if (t & 7) == 0 {
					best_r := REL_A
					best_sc: i32 = min(i32)
					for ri in u8(0) ..< OP_NUM_RELS {
						// Freshness bonus: age >> 1 rewards reconsidering stale unprobed relationships
						fresh := i32(min(s.rels[ri].age, 512)) >> 1
						sc := s.rels[ri].j_hat + ucb_bonus_q4(t, s.rels[ri].n_pulls) + fresh
						if sc > best_sc { best_sc = sc; best_r = ri }
					}
					chosen = best_r
					if chosen != s.incumb_rel { is_probe_tick = true }
				}
			case .V5_FIXED_VISC, .V6_ACQ_VISC, .V7_REL_CREDIT:
				// Both reactive competence-drop AND proactive timer obey EACH relationship's
				// acquired viscosity `due` (no unthrottled VOID thrashing!):
				// - On incumbent deterioration (err_ema_q8 >= 100), halve the wait (due >> 1)
				//   so real regime shifts (H3/H4/H7) trigger quickly while VOID still thickens & rests!
				// - On healthy incumbent (H5 SILENT BLOOM), full acquired `due` still probes periodically!
				cand_to_probe: u8 = 255
				stressed := (t >= 32 && s.err_ema_q8 >= 100)
				best_over: i32 = -1
				for ri in u8(0) ..< OP_NUM_RELS {
					if ri == s.incumb_rel { continue }
					base_due := cfg.fixed_tau if cfg.arm == .V5_FIXED_VISC else s.rels[ri].tau
					due := (base_due >> 1) if stressed else base_due
					if s.rels[ri].age >= due {
						over := i32(s.rels[ri].age - due)
						if over > best_over {
							best_over = over
							cand_to_probe = ri
						}
					}
				}
				if cand_to_probe < OP_NUM_RELS {
					s.in_probe = true; s.probe_rel = cand_to_probe
					s.probe_rem = OP_PROBE_LEN; s.probe_acc = 0; s.probe_ticks = 0
					chosen = cand_to_probe; is_probe_tick = true
				}
			}
		}

		// Record inter-probe intervals & H5 bloom discovery latency
		if is_probe_tick && s.probe_ticks == 0 && s.in_probe {
			if have_probe {
				m.interval_sum += u64(t - last_probe_tick)
				m.interval_cnt += 1
			}
			last_probe_tick = t
			have_probe = true
			m.total_probes += 1
		}
		if es.hab == .H5_SILENT_BLOOM && es.bloom_e1 && t >= es.t0_change && !bloom_seen && chosen == REL_B {
			bloom_seen = true
			m.bloom_disc = 1
			m.bloom_latency = t - es.t0_change
		}

		// --- 2. Execute ONLY the chosen relationship (real isolated inputs, zero oracle!) ---
		pred: u8 = 0
		z_obs: u8 = 0
		w_tick: u64 = 1
		comm_tick: u64 = 0
		if chosen == REL_A {
			pred = 1 if s.cnt_a[ev.x_idx] > 0 else 0
			z_obs = ev.z_a
			m.a_ticks += 1
		} else if chosen == REL_B {
			pred = 1 if s.cnt_b[ev.y_idx] > 0 else 0
			z_obs = ev.z_b
			m.b_ticks += 1
		} else {
			// REL_COOP: transmits X across wire (0->1) UNLESS severed!
			w_tick = 2
			comm_tick = 1
			got_x: u8 = 0 if s.coop_severed else ev.x_bit
			jkey := int((got_x << 1) | ev.y_bit)
			pred = 1 if s.cnt_ab[jkey] > 0 else 0
			z_obs = ev.z_coop
			m.coop_ticks += 1
		}

		hit := (pred == z_obs)
		r_tick: i32 = OP_REWARD_HIT if hit else 0
		inv_tick: u64 = 1 if is_probe_tick else 0
		net_tick := r_tick - cfg.cost.lam_w * i32(w_tick) - cfg.cost.lam_m * i32(comm_tick) - cfg.cost.lam_i * i32(inv_tick)

		// Update executed relationship's predictor ONLY (zero shadow learning!)
		delta_ev: i32 = 1 if z_obs == 1 else -1
		if chosen == REL_A {
			s.cnt_a[ev.x_idx] = i8(clamp_i32(i32(s.cnt_a[ev.x_idx]) + delta_ev, -63, 63))
		} else if chosen == REL_B {
			s.cnt_b[ev.y_idx] = i8(clamp_i32(i32(s.cnt_b[ev.y_idx]) + delta_ev, -63, 63))
		} else {
			got_x: u8 = 0 if s.coop_severed else ev.x_bit
			jkey := int((got_x << 1) | ev.y_bit)
			s.cnt_ab[jkey] = i8(clamp_i32(i32(s.cnt_ab[jkey]) + delta_ev, -63, 63))
		}

		// Accumulate telemetry
		if hit { m.hits += 1 }
		m.raw_reward += i64(r_tick)
		m.work_cost += w_tick
		m.comm_packets += comm_tick
		m.invest_ticks += inv_tick
		m.net_util += i64(net_tick)

		// Evaluator-only oracle utility & opportunity regret (never seen by organism!)
		opt_w: i32 = 2 if ev.opt_rel == REL_COOP else 1
		opt_c: i32 = 1 if ev.opt_rel == REL_COOP else 0
		opt_net := i64(ev.opt_r - cfg.cost.lam_w * opt_w - cfg.cost.lam_m * opt_c)
		m.oracle_util += opt_net
		reg_t := opt_net - i64(net_tick)
		m.regret += reg_t
		if es.t0_change > 0 && t >= es.t0_change {
			m.opp_regret += reg_t
		}

		// --- 3. Update executed relationship's estimator & age (unexecuted age ONLY!) ---
		for ri in u8(0) ..< OP_NUM_RELS {
			if ri == chosen { s.rels[ri].age = 0 } else { s.rels[ri].age += 1 }
		}
		if cfg.interv != .NO_FEEDBACK {
			rr := &s.rels[chosen]
			rr.n_pulls += 1
			// Store utility at 1x reward scale (net_tick in ~[-10..+99])
			if cfg.est == .CUM_MEAN {
				rr.j_sum += i64(net_tick)
				rr.j_hat = i32(zero_div_i64_u32(rr.j_sum, rr.n_pulls))
			} else {
				// Matched EMA Q12-style shift (alpha = 1/16)
				rr.j_hat = rr.j_hat + (((net_tick << 4) - rr.j_hat) >> 4)
			}
			// Track incumbent error rate EMA (Q8: 0..256)
			if chosen == s.incumb_rel && !is_probe_tick {
				e_q8: i32 = 0 if hit else 256
				s.err_ema_q8 = s.err_ema_q8 + ((e_q8 - s.err_ema_q8) >> 4)
			}
		}

		// --- 4. Close investigation window & update acquired epistemic viscosity! ---
		if s.in_probe {
			s.probe_acc += i64(net_tick)
			s.probe_ticks += 1
			s.probe_rem -= 1
			if s.probe_rem == 0 {
				s.in_probe = false
				probe_mean := i32(s.probe_acc >> 3) // /8 exact!
				inc_ref := s.rels[s.incumb_rel].j_hat if cfg.est == .CUM_MEAN else (s.rels[s.incumb_rel].j_hat >> 4)
				gain := probe_mean - inc_ref
				if gain > 4 {
					m.prod_probes += 1
					s.last_incumb = s.incumb_rel
					s.incumb_rel = s.probe_rel
					s.last_switch_t = t
					s.err_ema_q8 = 32
				} else {
					m.unprod_probes += 1
				}
				if cfg.arm == .V6_ACQ_VISC || cfg.arm == .V7_REL_CREDIT {
					update_viscosity(s, s.probe_rel, gain, cfg, &m.saturations)
				}
			}
		} else if (cfg.arm == .V3_CUM_UCB || cfg.arm == .V4_FRESH_UCB) && chosen != s.incumb_rel {
			// For UCB arms, switch incumbent when estimated value strictly exceeds current
			if s.rels[chosen].j_hat > s.rels[s.incumb_rel].j_hat + (4 if cfg.est == .CUM_MEAN else 64) {
				s.incumb_rel = chosen
				s.last_switch_t = t
			}
		}
		s.active_rel = s.incumb_rel
	}

	if es.hab == .H5_SILENT_BLOOM && es.bloom_e1 && !bloom_seen {
		m.bloom_latency = n_ticks - es.t0_change
	}
	m.final_nu_b     = s.rels[REL_B].nu
	m.final_tau_b    = s.rels[REL_B].tau
	m.final_nu_coop  = s.rels[REL_COOP].nu
	m.final_tau_coop = s.rels[REL_COOP].tau
	return m
}

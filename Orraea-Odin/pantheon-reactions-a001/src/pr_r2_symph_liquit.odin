package pantheon_reactions_a001

// ============================================================================
// R2 · SYMPHONIA x LIQUITSUGI: Plasticity Pacemaker
//
// Tests BOTH regimes honestly (ZERO oracle access to period P, phase, or toxic!):
//   - R2b (Sensory-Beat Pacemaker: P=8, P=12, P=16, P12_PHASE_SHOCK, APERIODIC):
//       Environment emits a noisy 1-bit sensory beat pulse (fires at unknown
//       regime-shift period P plus 12.5% random distractor pulses; purely random
//       in APERIODIC_NEG_CTL). Symphonia's authentic `up=4 < down=5` bank must
//       discover the hidden period P, reject distractors/aliases, and gate
//       plasticity while Liquitsugi's unmodified thermostat governs mu_t!
//   - R2a (Blind Error-Only Boundary Control: P12_BLIND_ERR_ONLY):
//       NO sensory beat channel at all — Symphonia tries to entrain purely to
//       the learner's own noisy prediction errors under 31% chronic toxicity.
//       Documents the genuine negative/boundary regime ("Noisy Self-Entrainment
//       Boundary") where dense noise causes spurious locks and C1 beats C3!
//
// Strict Fair Composition Contract:
//   - C1 and C3 call the IDENTICAL `r2_liquit_update` thermostat (no boost hack!).
//   - C2 and C3 call the IDENTICAL `r2_symph_observe` / `r2_symph_predict`!
// ============================================================================

R2_ENT_LO :: 6
R2_ENT_HI :: 24
R2_CELLS  :: 285 // sum_{p=6}^{24} p

R2_Arm_Result :: struct {
	name:             string,
	clean_acc_pm:     u32,
	overall_acc_pm:   u32,
	updates_applied:  u32,
	toxic_updates:    u32,
	locked_period:    u32,
	mean_mu:          u32,
	ops:              u64,
}

R2_Scenario_Result :: struct {
	label:           string,
	true_period:     u32, // 0 = aperiodic Poisson negative control
	has_phase_shock: bool,
	blind_err_only:  bool, // true = R2a negative boundary regime (no sensory beat!)
	arms:            [4]R2_Arm_Result, // C0_FIXED, C1_LIQUITSUGI, C2_SYMPHONIA, C3_JOINT
	interaction_pm:  i32,              // I = U_C3 - U_C1 - U_C2 + U_C0
}

R2_Report :: struct {
	scenarios:        [6]R2_Scenario_Result, // P08, P12, P16, P12_SHOCK, APERIODIC, P12_BLIND_ERR_BOUNDARY
	mean_periodic_I:  i32,
	periodic_c3_wins: bool,
	shock_recovers:   bool,
	aperiodic_honest: bool,
	blind_boundary_i: i32,  // honest measurement of R2a blind-error boundary interaction
	receipt:          Pr_Receipt_64,
}

@(private)
r2_ent_base :: #force_inline proc "contextless" (p: int) -> int {
	return (p * (p - 1) - R2_ENT_LO * (R2_ENT_LO - 1)) >> 1
}

R2_Symphonia :: struct {
	phase:       [R2_ENT_HI - R2_ENT_LO + 1]u8,
	cell:        [R2_CELLS]u8,
	pred_period: u8,
	pred_down:   u8,
	pred_conf:   u8,
	miss_streak: u8,
}

@(private)
r2_symph_predict :: #force_inline proc "contextless" (s: ^R2_Symphonia) -> (locked: bool, open_window: bool) {
	if s.pred_conf == 0 { return false, true }
	// Beat fires at rem==0 (pred_down==0); open clean 3-tick plasticity window rem in {0, 1, 2}!
	open_w := (s.pred_down == 0) || (s.pred_down + 1 == s.pred_period) || (s.pred_down + 2 == s.pred_period)
	return true, open_w
}

// Authentic Symphonia entrainment bank (`symphonia/src/entrainment.odin`):
//   `up = 4 < down = 5` kills half-period aliases; `bar = 24` (6 phase-locked beats)
//   eliminates false locks on random distractor / aperiodic noise!
@(private)
r2_symph_observe :: proc "contextless" (s: ^R2_Symphonia, pulse: bool, ops: ^u64) {
	if s.pred_conf > 0 {
		if s.pred_down == 0 {
			if pulse {
				if s.pred_conf < 28 { s.pred_conf += 4 }
				s.miss_streak = 0
			} else {
				s.pred_conf = s.pred_conf - 6 if s.pred_conf > 6 else 0
				s.miss_streak += 1
				if s.miss_streak >= 2 { s.pred_conf = 0 }
			}
			s.pred_down = s.pred_period - 1
		} else {
			s.pred_down -= 1
		}
		ops^ += 4
	}

	admit_p := 0
	for p := R2_ENT_LO; p <= R2_ENT_HI; p += 1 {
		idx := p - R2_ENT_LO
		ph := int(s.phase[idx])
		base := r2_ent_base(p)
		c := &s.cell[base + ph]
		if pulse {
			nv := int(c^) + 4
			c^ = u8(nv) if nv <= 48 else 48
		} else {
			c^ = c^ - 5 if c^ > 5 else 0
		}
		if pulse && admit_p == 0 && c^ >= 24 {
			admit_p = p
		}
		ph += 1
		if ph >= p { ph = 0 }
		s.phase[idx] = u8(ph)
		ops^ += 3
	}

	if s.pred_conf == 0 && admit_p >= R2_ENT_LO {
		s.pred_period = u8(admit_p)
		s.pred_down = u8(admit_p - 1)
		s.pred_conf = 12
		s.miss_streak = 0
	}
}

R2_Liquitsugi :: struct {
	fast_err: i32, // Q8 fast error EMA
	slow_err: i32, // Q8 slow error EMA
	mu:       i32, // adaptive intensity [2..16]
}

@(private)
r2_liquit_init :: proc "contextless" (l: ^R2_Liquitsugi) {
	l^ = {}
	l.mu = 3
}

// Authentic Liquitsugi viscosity thermostat (IDENTICAL in C1 and C3 — zero special cases!):
@(private)
r2_liquit_update :: proc "contextless" (l: ^R2_Liquitsugi, err: bool, ops: ^u64) -> i32 {
	e_val := i32(256) if err else i32(0)
	l.fast_err += (e_val - l.fast_err) >> 1
	l.slow_err += (e_val - l.slow_err) >> 4
	diff := l.fast_err - l.slow_err
	if diff >= 44 {
		l.mu = 16
	} else if l.fast_err <= 24 {
		l.mu = 2
	} else if l.slow_err >= 96 {
		l.mu = 3
	} else {
		l.mu = 6
	}
	ops^ += 6
	return l.mu
}

@(private)
r2_eval_arm :: proc "contextless" (
	name: string,
	mode: u8,
	period: u32,
	phase_shock: bool,
	blind_err_only: bool,
	base_seed: u64,
) -> (res: R2_Arm_Result) {
	res.name = name
	SEEDS :: 32
	TICKS :: 512
	WARM  :: 160

	clean_hits: u64 = 0
	clean_tot:  u64 = 0
	all_hits:   u64 = 0
	all_tot:    u64 = 0
	upd_tot:    u64 = 0
	tox_upd:    u64 = 0
	mu_sum:     u64 = 0
	lock_sum:   u64 = 0
	lock_cnt:   u64 = 0
	ops:        u64 = 0

	for s_idx := u32(0); s_idx < SEEDS; s_idx += 1 {
		rng := base_seed ~ (u64(s_idx + 1) * 0x9E37_79B9_7F4A_7C15)
		w_true := [2]i32{
			1 if (pr_splitmix64(&rng) & 1) == 0 else -1,
			1 if (pr_splitmix64(&rng) & 1) == 0 else -1,
		}
		w := [2]i32{0, 0}
		sym: R2_Symphonia
		liq: R2_Liquitsugi
		r2_liquit_init(&liq)

		phase_off: u32 = 0
		next_rand_shift := u32(12)

		for t := u32(0); t < TICKS; t += 1 {
			if phase_shock && t == 288 && period > 0 {
				phase_off = period >> 1
			}

			is_shift_start := false
			is_clean_win := false
			if period > 0 {
				tp := t + phase_off
				q := u32(pr_div_u64(u64(tp), u64(period)))
				rem := tp - q * period
				is_shift_start = (rem == 0)
				is_clean_win = (rem <= 2)
			} else {
				if t == next_rand_shift {
					is_shift_start = true
					is_clean_win = true
				} else if t > next_rand_shift && t <= next_rand_shift + 2 {
					is_clean_win = true
					if t == next_rand_shift + 2 {
						next_rand_shift = t + 7 + u32(pr_splitmix64(&rng) & 15)
					}
				}
			}

			if is_shift_start && t > 0 {
				w_true[0] = -w_true[0]
				w_true[1] = -w_true[1]
			}

			x0 := i32(1) if (pr_splitmix64(&rng) & 1) == 0 else i32(-1)
			x1 := i32(1) if (pr_splitmix64(&rng) & 1) == 0 else i32(-1)
			dot_true := 2 * x0 * w_true[0] + x1 * w_true[1]
			y_true := i32(1) if dot_true >= 0 else i32(-1)

			// Off-phase toxic storm: 43.75% (14/32) inverted labels outside clean 3-tick window!
			is_toxic := false
			y_obs := y_true
			if !is_clean_win {
				if (pr_splitmix64(&rng) & 31) < 14 {
					is_toxic = true
					y_obs = -y_true
				}
			}

			// Noisy 1-bit sensory beat channel (used ONLY in R2b; completely absent in R2a!):
			// fires on shift start + 12.5% (4/32) random distractor pulses!
			// Zero disclosure of period P, phase, or clean/toxic flag!
			sensory_beat := is_shift_start || ((pr_splitmix64(&rng) & 31) < 4)

			score := w[0] * x0 + w[1] * x1
			y_pred := i32(1) if score >= 0 else i32(-1)
			ops += 3

			if t >= WARM {
				all_tot += 1
				if y_pred == y_true { all_hits += 1 }
				if !is_toxic {
					clean_tot += 1
					if y_pred == y_true { clean_hits += 1 }
				}
			}

			err_obs := (y_pred != y_obs)

			// 1. Symphonia predicts cadence gate BEFORE observing this tick's pulse
			locked, gate_open := r2_symph_predict(&sym)
			use_symph  := (mode == 2 || mode == 3)
			use_liquit := (mode == 1 || mode == 3)

			// 2. Liquitsugi thermostat computes intensity mu_t (exact same function in C1 and C3!)
			mu: i32 = 4 // conservative fixed intensity for C0 and C2
			if use_liquit {
				liq_err := err_obs if (!use_symph || !locked || gate_open) else false
				mu = r2_liquit_update(&liq, liq_err, &ops)
			}

			// 3. Apply weight update strictly when cadence gate allows it
			allow_upd := (!use_symph) || (!locked) || gate_open
			if allow_upd && err_obs {
				w[0] = pr_clamp_i32(w[0] + y_obs * x0 * mu, -24, 24)
				w[1] = pr_clamp_i32(w[1] + y_obs * x1 * mu, -24, 24)
				upd_tot += 1
				mu_sum += u64(mu)
				if is_toxic { tox_upd += 1 }
				ops += 6
			}

			// 4. Symphonia observes either noisy sensory beat (R2b) or blind confident-error (R2a)
			if use_symph {
				pulse := (err_obs && (pr_abs_i32(score) >= 12)) if blind_err_only else sensory_beat
				r2_symph_observe(&sym, pulse, &ops)
			}
		}
		if sym.pred_conf > 0 {
			lock_sum += u64(sym.pred_period)
			lock_cnt += 1
		}
	}

	res.clean_acc_pm = pr_permille(clean_hits, clean_tot)
	res.overall_acc_pm = pr_permille(all_hits, all_tot)
	res.updates_applied = u32(pr_div_u64(upd_tot, SEEDS))
	res.toxic_updates = u32(pr_div_u64(tox_upd, SEEDS))
	res.locked_period = u32(pr_div_u64(lock_sum, lock_cnt)) if lock_cnt > 0 else 0
	res.mean_mu = u32(pr_div_u64(mu_sum, upd_tot)) if upd_tot > 0 else 0
	res.ops = ops
	return
}

@(private)
r2_run_scenario :: proc "contextless" (label: string, period: u32, shock: bool, blind_err: bool, seed: u64) -> (sc: R2_Scenario_Result) {
	sc.label = label
	sc.true_period = period
	sc.has_phase_shock = shock
	sc.blind_err_only = blind_err
	sc.arms[0] = r2_eval_arm("C0_FIXED", 0, period, shock, blind_err, seed)
	sc.arms[1] = r2_eval_arm("C1_LIQUITSUGI_ONLY", 1, period, shock, blind_err, seed)
	sc.arms[2] = r2_eval_arm("C2_SYMPHONIA_ONLY", 2, period, shock, blind_err, seed)
	sc.arms[3] = r2_eval_arm("C3_JOINT_PACEMAKER", 3, period, shock, blind_err, seed)
	sc.interaction_pm = i32(sc.arms[3].overall_acc_pm) - i32(sc.arms[1].overall_acc_pm) -
		i32(sc.arms[2].overall_acc_pm) + i32(sc.arms[0].overall_acc_pm)
	return
}

run_r2_symph_liquit :: proc "contextless" () -> (rep: R2_Report) {
	rep.scenarios[0] = r2_run_scenario("P08_SENSORY_BEAT", 8, false, false, 0x2026_0201)
	rep.scenarios[1] = r2_run_scenario("P12_SENSORY_BEAT", 12, false, false, 0x2026_0202)
	rep.scenarios[2] = r2_run_scenario("P16_SENSORY_BEAT", 16, false, false, 0x2026_0203)
	rep.scenarios[3] = r2_run_scenario("P12_PHASE_SHOCK", 12, true, false, 0x2026_0204)
	rep.scenarios[4] = r2_run_scenario("APERIODIC_NEG_CTL", 0, false, false, 0x2026_0205)
	rep.scenarios[5] = r2_run_scenario("P12_BLIND_ERR_BOUNDARY", 12, false, true, 0x2026_0206)

	sum_i := i64(rep.scenarios[0].interaction_pm) + i64(rep.scenarios[1].interaction_pm) + i64(rep.scenarios[2].interaction_pm)
	if sum_i >= 0 {
		rep.mean_periodic_I = i32(pr_div_u64(u64(sum_i), 3))
	} else {
		rep.mean_periodic_I = -i32(pr_div_u64(u64(-sum_i), 3))
	}
	rep.blind_boundary_i = rep.scenarios[5].interaction_pm

	rep.periodic_c3_wins = true
	for k in 0 ..< 3 {
		u0 := rep.scenarios[k].arms[0].overall_acc_pm
		u1 := rep.scenarios[k].arms[1].overall_acc_pm
		u2 := rep.scenarios[k].arms[2].overall_acc_pm
		u3 := rep.scenarios[k].arms[3].overall_acc_pm
		if !(u3 > u0 && u3 > u1 && u3 > u2) {
			rep.periodic_c3_wins = false
		}
	}
	rep.shock_recovers = rep.scenarios[3].arms[3].overall_acc_pm > rep.scenarios[3].arms[0].overall_acc_pm &&
		rep.scenarios[3].arms[3].overall_acc_pm > rep.scenarios[3].arms[1].overall_acc_pm
	// On aperiodic negative control, Symphonia refuses to lock falsely (lockP == 0) and C3 matches C1 closely!
	rep.aperiodic_honest = rep.scenarios[4].arms[3].locked_period == 0 &&
		pr_abs_i32(i32(rep.scenarios[4].arms[3].overall_acc_pm) - i32(rep.scenarios[4].arms[1].overall_acc_pm)) <= 20

	tot_ops: u64 = 0
	dig := u64(0xCBF2_9CE4_8422_2325)
	for s in rep.scenarios {
		for a in s.arms {
			tot_ops += a.ops
			dig = pr_fnv_mix(dig, u64(a.overall_acc_pm) | (u64(a.toxic_updates) << 32))
		}
	}
	all_r2 := rep.periodic_c3_wins && rep.shock_recovers && rep.aperiodic_honest && (rep.mean_periodic_I > 0)
	rep.receipt = Pr_Receipt_64{
		metric_a    = u64(rep.scenarios[1].arms[3].overall_acc_pm),
		metric_b    = u64(rep.scenarios[1].arms[1].overall_acc_pm),
		metric_c    = u64(rep.scenarios[4].arms[3].overall_acc_pm),
		metric_d    = u64(i64(rep.mean_periodic_I) + 10000),
		state_epoch = u64(rep.scenarios[1].arms[3].locked_period),
		origin_root = dig,
		ops_u32     = u32(tot_ops),
		reaction_id = 2,
		status      = 1 if all_r2 else 0,
		magic       = PR_MAGIC,
	}
	return
}

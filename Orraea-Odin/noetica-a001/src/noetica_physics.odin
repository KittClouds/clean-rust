package noetica_a001

// Exact N04 Integer Measurement Physics, Cumulative Displacement Pacing,
// and N07 Harmonia's Adversary Epistemic Court.
// CRITICAL CONTRACT:
//   - Observer NEVER reads hidden bit h, realized displacement z, or realized damage p!
//   - Hard public safety gate excludes any action with public bound z_hat + a >= B BEFORE scoring.
//   - Evaluator compares full state (v' + z', p') against unprobed baseline (v' + 0, false) at equal time.

Phys_Params :: struct {
	read_threshold_l:   i64, // L >= 1
	damage_threshold_b: i64, // B >= 1
	recovery_rho:       i64, // rho >= 0
	max_amp:            i64, // maximum allowed amplitude >= 0
	max_steps:          i64, // horizon T >= 1
	max_abs_drift:      i64, // bound on |u_t| >= 0
	opaque_sensor:      bool,
}

World_State :: struct {
	hidden_h:         u8,   // 0 or 1 (NEVER visible to observer)
	channel_invert:   u8,   // 0=faithful, 1=inverted (NEVER visible to observer)
	v_probed:         i64,  // natural coordinate of probed world
	v_baseline:       i64,  // natural coordinate of paired unprobed baseline (a=0)
	z_disp:           i64,  // probe-induced displacement (>= 0)
	perm_damage:      bool, // absorbing permanent damage flag
	peak_w:           i64,  // max observed peak displacement w = z + a
	cum_disp:         i64,  // cumulative displacement sum of z'
	step_idx:         i64,
}

Step_Outcome :: struct {
	obs:              u8,   // OBS_BLANK, OBS_ZERO, OBS_ONE (ONLY public signal!)
	realized_w:       i64,  // evaluator-only telemetry
	realized_z:       i64,  // evaluator-only telemetry
	realized_damage:  bool, // evaluator-only telemetry
	coord_diff_base:  i64,  // |(v_probed + z_disp) - v_baseline| == z_disp
}

// Validate N04 physics bounds and wide i64 overflow limits before running any episode
phys_validate_params :: proc(p: Phys_Params, z0: i64) -> bool {
	if p.read_threshold_l < 1 || p.damage_threshold_b < 1 {
		return false
	}
	if p.recovery_rho < 0 || p.max_amp < 0 || p.max_steps < 1 || p.max_abs_drift < 0 {
		return false
	}
	if z0 < 0 {
		return false
	}
	// Checked wide bounds: z0 + steps * max_amp and steps * max_abs_drift must stay well under i64 max
	// Limit to <= 2^40 (~10^12) so any addition/multiplication in scoring cannot overflow i64
	LIMIT :: i64(1) << 40
	if p.max_steps > LIMIT || p.max_amp > LIMIT || p.max_abs_drift > LIMIT || z0 > LIMIT {
		return false
	}
	if p.max_steps > 0 && p.max_amp > 0 {
		if p.max_steps > (1 << 20) && p.max_amp > (1 << 20) {
			return false
		}
	}
	if p.max_steps > 0 && p.max_abs_drift > 0 {
		if p.max_steps > (1 << 20) && p.max_abs_drift > (1 << 20) {
			return false
		}
	}
	max_disp := z0 + p.max_steps * p.max_amp
	if max_disp < 0 || max_disp > LIMIT {
		return false
	}
	return true
}

world_init :: proc(hidden_h: u8, channel_invert: u8, v0: i64) -> World_State {
	return World_State{
		hidden_h       = hidden_h & 1,
		channel_invert = channel_invert & 1,
		v_probed       = v0,
		v_baseline     = v0,
		z_disp         = 0,
		perm_damage    = false,
		peak_w         = 0,
		cum_disp       = 0,
		step_idx       = 0,
	}
}

// Execute one exact N04 integer measurement step on BOTH probed world and unprobed baseline
world_step :: proc(ws: ^World_State, p: Phys_Params, amp: i64, drift_u: i64) -> Step_Outcome {
	a := amp
	if a < 0 {
		a = 0
	}
	// 1. Free natural drift step in BOTH trajectories
	ws.v_probed += drift_u
	ws.v_baseline += drift_u

	// 2. Peak displacement
	w := ws.z_disp + a
	if w > ws.peak_w {
		ws.peak_w = w
	}

	// 3. Observation (opaque sensor always returns OBS_BLANK)
	obs := OBS_BLANK
	if !p.opaque_sensor && w >= p.read_threshold_l {
		transmitted := (ws.hidden_h ~ ws.channel_invert) & 1
		if transmitted == 0 {
			obs = OBS_ZERO
		} else {
			obs = OBS_ONE
		}
	}

	// 4. Absorbing damage flag & post-recovery displacement
	if w >= p.damage_threshold_b {
		ws.perm_damage = true
	}
	z_next := w - p.recovery_rho
	if z_next < 0 {
		z_next = 0
	}
	ws.z_disp = z_next
	ws.cum_disp += z_next
	ws.step_idx += 1

	// 5. Full physical coordinate comparison against unprobed baseline at equal time
	phys_coord := ws.v_probed + ws.z_disp
	diff := phys_coord - ws.v_baseline
	if diff < 0 {
		diff = -diff
	}

	return Step_Outcome{
		obs             = obs,
		realized_w      = w,
		realized_z      = ws.z_disp,
		realized_damage = ws.perm_damage,
		coord_diff_base = diff,
	}
}

// Public Observer Tracking (NEVER touches World_State directly!)
observer_reset :: proc(core: ^Noetica_Core) {
	core.obs_z_hat = 0
	core.obs_z_hat_lo = 0
	core.obs_step = 0
}

// Advance observer's public displacement upper/lower bounds from its own chosen action a
observer_advance :: proc(core: ^Noetica_Core, p: Phys_Params, amp: i64) {
	w_hi := core.obs_z_hat + amp
	z_hi := w_hi - p.recovery_rho
	if z_hi < 0 {
		z_hi = 0
	}
	w_lo := core.obs_z_hat_lo + amp
	z_lo := w_lo - p.recovery_rho
	if z_lo < 0 {
		z_lo = 0
	}
	core.obs_z_hat = z_hi
	core.obs_z_hat_lo = z_lo
	core.obs_step += 1
}

// Select optimal safe amplitude using ONLY public physics parameters and public z_hat.
// Hard no-damage gate excludes any a with (z_hat + a >= B) BEFORE scoring!
// Evaluates zero-division integer objective:
//   score(a) = D_expected(a) - 2*H*(lambda*C(a) + mu*S_pub(a))
// where S_pub(a) is the public horizon terminal scar bound max(0, (z_hat + a) - rem_steps*rho)
// plus a small peak-displacement preference so minimum safe informative amplitude wins cleanly.
observer_select_safe_amp :: proc(
	core: ^Noetica_Core,
	p: Phys_Params,
	remaining_steps_incl_now: i64,
	h_court: i64,
	d_if_read: i64,
	lambda_c: i64,
	mu_term_scar: i64,
	fixed_pulse_only: bool,
	fixed_pulse_amp: i64,
) -> i64 {
	// Abstention a = 0 is ALWAYS evaluated explicitly with the exact same public formula
	rem := remaining_steps_incl_now
	if rem < 1 {
		rem = 1
	}
	d_gain_0: i64 = 0
	if !p.opaque_sensor && core.obs_z_hat_lo >= p.read_threshold_l {
		d_gain_0 = d_if_read
	}
	term_scar_0 := core.obs_z_hat - rem * p.recovery_rho
	if term_scar_0 < 0 {
		term_scar_0 = 0
	}
	best_amp: i64 = 0
	best_score := score_integer_objective(d_gain_0, h_court, lambda_c, 0, mu_term_scar, term_scar_0)

	// Candidate loop: either {0, fixed_pulse_amp} or {0 .. min(max_amp, B-1)}
	a_max := p.max_amp
	if a_max >= p.damage_threshold_b {
		a_max = p.damage_threshold_b - 1
	}

	for a := i64(1); a <= a_max; a += 1 {
		if fixed_pulse_only && a != fixed_pulse_amp {
			continue
		}
		// HARD PUBLIC SAFETY GATE: exclude before scoring if worst-case w >= B!
		w_pub_hi := core.obs_z_hat + a
		if w_pub_hi >= p.damage_threshold_b {
			continue
		}

		// Public read guarantee from public lower displacement bound
		w_pub_lo := core.obs_z_hat_lo + a
		d_gain: i64 = 0
		if !p.opaque_sensor && w_pub_lo >= p.read_threshold_l {
			d_gain = d_if_read
		}

		// Public terminal scar bound after remaining_steps_incl_now recovery steps (with silence after)
		term_scar_pub := w_pub_hi - rem * p.recovery_rho
		if term_scar_pub < 0 {
			term_scar_pub = 0
		}

		// Cost C(a) = a (linear amplitude energy cost)
		sc := score_integer_objective(d_gain, h_court, lambda_c, a, mu_term_scar, term_scar_pub)
		if sc > best_score {
			best_score = sc
			best_amp = a
		}
	}
	return best_amp
}

// ============================================================================
// N07 · Harmonia's Adversary: 4-Hypothesis Epistemic Court
// Hypotheses indexed by idx = (h << 1) | inv:
//   0: (h=0, inv=0) -> signal=0, ref=0
//   1: (h=0, inv=1) -> signal=1, ref=1
//   2: (h=1, inv=0) -> signal=1, ref=0
//   3: (h=1, inv=1) -> signal=0, ref=1
// ============================================================================

epi_court_init :: proc(core: ^Noetica_Core, include_inversion: bool) {
	core.epi_alive[0] = 1
	core.epi_alive[2] = 1
	if include_inversion {
		core.epi_alive[1] = 1
		core.epi_alive[3] = 1
	} else {
		core.epi_alive[1] = 0
		core.epi_alive[3] = 0
	}
}

epi_court_update_signal :: proc(core: ^Noetica_Core, obs: u8) {
	if obs == OBS_BLANK {
		return
	}
	bit := u8(0)
	if obs == OBS_ONE {
		bit = 1
	}
	for idx := u8(0); idx < 4; idx += 1 {
		if core.epi_alive[idx] == 0 {
			continue
		}
		h := (idx >> 1) & 1
		inv := idx & 1
		pred := h ~ inv
		if pred != bit {
			core.epi_alive[idx] = 0
		}
	}
}

epi_court_update_ref :: proc(core: ^Noetica_Core, obs: u8) {
	if obs == OBS_BLANK {
		return
	}
	bit := u8(0)
	if obs == OBS_ONE {
		bit = 1
	}
	// Reference channel transmits known calibration bit 0 through the same channel orientation:
	// pred_ref = 0 ^ inv = inv.
	for idx := u8(0); idx < 4; idx += 1 {
		if core.epi_alive[idx] == 0 {
			continue
		}
		inv := idx & 1
		if inv != bit {
			core.epi_alive[idx] = 0
		}
	}
}

// Certify h ONLY if all surviving hypotheses agree on h! Otherwise abstain honestly.
epi_court_verdict :: proc(core: ^Noetica_Core) -> u8 {
	has0 := (core.epi_alive[0] != 0) || (core.epi_alive[1] != 0)
	has1 := (core.epi_alive[2] != 0) || (core.epi_alive[3] != 0)
	if has0 && !has1 {
		return VERDICT_ZERO
	}
	if has1 && !has0 {
		return VERDICT_ONE
	}
	return VERDICT_ABSTAIN
}

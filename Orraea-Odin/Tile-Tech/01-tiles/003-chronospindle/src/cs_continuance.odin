package chronospindle

// ============================================================================
// Wing IV · Continuance
//   - Two-Tier Continuance Rent Gate:
//       J_1     = 10 * E_1 + 8
//       J_track = 10 * E_track + 100 * (S - 1) + 8 * S
//       J_hinge = 10 * E_hinge_open_loop + 100 * (S - 1) + 8 * S + 202
//   - Decoupled 4-clock SEAM-02 gating (t, e, tau, kappa)
//   - Quiet-dwell immunity (0 drift writes on redundant consistent ticks)
//   - W8 drift-vs-toggle epistemic tracker (.Ambiguous after 1st trigger;
//     resolves only on 2nd trigger!)
// Pure integer, zero floats.
// ============================================================================

cs_continuance_reset :: proc "contextless" (c: ^CS_Continuance) {
	c^ = {}
}

cs_rent_j1 :: #force_inline proc "contextless" (err1: int) -> i32 {
	return i32(10 * err1 + 8)
}

cs_rent_j_track :: #force_inline proc "contextless" (err_track, n_states: int) -> i32 {
	return i32(10 * err_track + 100 * (n_states - 1) + 8 * n_states)
}

cs_rent_j_hinge :: #force_inline proc "contextless" (err_hinge_ol, n_states: int) -> i32 {
	return i32(10 * err_hinge_ol + 100 * (n_states - 1) + 8 * n_states + 202)
}

// Evaluate Two-Tier Rent Gate and admit Tier 0 (base), Tier 1 (TRACK_ONLY), or Tier 2 (SupportLut6).
// Returns (admitted_tier, delta_j_t1, delta_j_t2).
cs_continuance_evaluate_tiers :: proc "contextless" (
	c: ^CS_Continuance,
	err1, err_track, err_hinge_ol, n_states: int,
) -> (tier: u8, dj_t1: i32, dj_t2: i32) {
	j1 := cs_rent_j1(err1)
	jt := cs_rent_j_track(err_track, n_states)
	jh := cs_rent_j_hinge(err_hinge_ol, n_states)
	c.j1 = j1
	c.j_track = jt
	c.j_hinge = jh
	dj_t1 = j1 - jt
	dj_t2 = jt - jh
	if dj_t1 > 0 {
		tier = 1
		if dj_t2 > 0 {
			tier = 2
		}
	} else {
		tier = 0
	}
	c.admitted_tier = tier
	return tier, dj_t1, dj_t2
}

// Decoupled 4-clock SEAM-02 step for quiet-dwell tracking.
// Only increments contradiction clock `e` and updates tracked state on actual prediction mismatch!
// Returns (pred_y, state_updated).
cs_seam02_dwell_step :: proc "contextless" (
	c: ^CS_Continuance,
	f0, f1: CS_State_Fn,
	x: u16,
	y_pm1: i8,
	synced: ^bool,
	s_track: ^u8,
) -> (pred_y: i8, wrote: bool) {
	c.tick_t += 1
	p0 := cs_fn_eval_pm1(f0, x)
	p1 := cs_fn_eval_pm1(f1, x)
	if !synced^ {
		if p0 != p1 {
			s_track^ = 0 if y_pm1 == p0 else 1
			synced^ = true
			c.last_state_bits = u16(s_track^)
			c.state_valid_mask = 1
			c.trans_tau += 1
			c.dwell_writes += 1
			return y_pm1, true
		}
		c.state_valid_mask = 0
		return p0, false
	}
	pred_y = p0 if s_track^ == 0 else p1
	if pred_y != y_pm1 {
		c.event_e += 1
		c.dwell_writes += 1
		c.last_error = 1
		if p0 != p1 {
			s_track^ = 0 if y_pm1 == p0 else 1
			c.trans_tau += 1
			c.last_state_bits = u16(s_track^)
			c.state_valid_mask = 1
		}
		return pred_y, true
	}
	c.last_error = 0
	// Quiet consistent tick: ZERO state writes, e unchanged, tau unchanged!
	return pred_y, false
}

// W8: Input-Dependent Irreversible Drift vs Reversible Toggle discrimination.
// Hard epistemic rule:
//   - After 1st trigger event: hold .Ambiguous (drift_ambiguous = 1, drift_kind = 0).
//     NEVER commit .Supported toggle or drift from a single trigger!
//   - After 2nd trigger event:
//       * if state flipped back (s_after != s_before_2nd), classify reversible_toggle (1).
//       * if state stayed locked at drifted state (s_after == s_before_2nd), classify irreversible_drift (2).
cs_drift_observe_trigger :: proc "contextless" (
	c: ^CS_Continuance,
	trigger_x: u16,
	s_before: u8,
	s_after: u8,
) -> (ambiguous: bool, kind: u8) {
	if c.drift_triggers == 0 {
		c.drift_triggers = 1
		c.drift_ambiguous = 1
		c.drift_kind = 0
		c.drift_last_x = trigger_x
		c.drift_last_s = s_after
		return true, 0
	}
	c.drift_triggers += 1
	c.drift_ambiguous = 0
	if s_after != s_before {
		c.drift_kind = 1 // reversible_toggle
	} else {
		c.drift_kind = 2 // irreversible_drift (absorbing / idempotent)
	}
	c.drift_last_x = trigger_x
	c.drift_last_s = s_after
	return false, c.drift_kind
}

// Build a Tier-1 TRACK_ONLY or Tier-2 compiled Hinge_16 descriptor.
cs_make_hinge :: proc "contextless" (
	pred_a_ref, pred_b_ref: u16,
	state_read_mask, state_write_mask: u16,
	opcode: Hinge_Opcode,
	param: u8,
	vernalis_slot: u16,
	tier: u8,
	conflict_set_wins: bool,
	exo_only: bool,
	belnap: u8,
	rent_credit: i32,
) -> Hinge_16 {
	fl := u16(belnap & 3) | ((u16(tier & 3)) << CS_HF_TIER_SHIFT)
	if conflict_set_wins { fl |= CS_HF_CONFLICT_PRIO }
	if exo_only { fl |= CS_HF_EXO_ONLY }
	rc := rent_credit
	if rc > 32767 { rc = 32767 }
	if rc < -32768 { rc = -32768 }
	return Hinge_16{
		pred_a_ref       = pred_a_ref,
		pred_b_ref       = pred_b_ref,
		state_read_mask  = state_read_mask,
		state_write_mask = state_write_mask,
		opcode           = u8(opcode),
		param            = param,
		vernalis_slot    = vernalis_slot,
		flags_belnap     = fl,
		rent_credit      = i16(rc),
	}
}

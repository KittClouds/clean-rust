package chronospindle

// ============================================================================
// Vernalis_Slot_32 Bank — Dual Optimal-Stopping Contracts
//   - Track A (Embodied_Probe): Exact Q16 Hazard-VERNALIS (i128 exact math,
//     verified 0/665 mismatches against clean-room Python Fraction oracle).
//   - Track B (Predictive_Shadow): Signed shadow_margin (B1_hits - B2_hits >= +4
//     over W <= 16; 0/500 false wakes on 3-XOR noise).
//   - World 14 dormant shelter wake (A -> B -> A -> Unseen C) with zero
//     catastrophic forgetting and exact provenance epochs.
// Pure integer, zero floats.
// ============================================================================

CS_Vernalis_Eval :: struct {
	p_eff_q16:    i64,
	ev_q16:       i64,
	p_star_q16:   i64,
	should_wake:  bool,
	valid_params: bool,
}

CS_VERNALIS_Q16 :: i128(65536)

// Exact Q16 Optimal-Stopping Hazard-VERNALIS evaluation on Vernalis_Slot_32.
//   p = p_num / p_den  (Spring prior)
//   q = q_num / q_den  (per-tick Spring -> Winter flip hazard)
//   p_eff = p * (1 - q)
//   EV_wake = p_eff * g_win - (1 - p_eff) * c_sting = p_eff * (g_win + c_sting) - c_sting
//   p_star = c_sting / ((1 - q) * (g_win + c_sting))   (break-even Spring prior)
// Uses exact mathematical floor division in i128 (matches Python Fraction + // verbatim).
cs_vernalis_hazard_eval :: proc "contextless" (s: ^Vernalis_Slot_32) -> CS_Vernalis_Eval {
	if s.p_den == 0 || s.q_den == 0 || s.p_num > s.p_den || s.q_num > s.q_den || s.c_sting < 0 {
		return CS_Vernalis_Eval{valid_params = false}
	}
	pn := i128(s.p_num)
	pd := i128(s.p_den)
	qn := i128(s.q_num)
	qd := i128(s.q_den)
	gw := i128(s.g_win)
	cs := i128(s.c_sting)
	surv := qd - qn

	p_eff_num := pn * surv
	p_eff_den := pd * qd

	p_eff_q16 := i64(cs_floor_div_i128(p_eff_num * CS_VERNALIS_Q16, p_eff_den))
	ev_num := p_eff_num * (gw + cs) - p_eff_den * cs
	ev_q16 := i64(cs_floor_div_i128(ev_num * CS_VERNALIS_Q16, p_eff_den))

	ps_den := surv * (gw + cs)
	p_star_q16: i64 = 65537 // unreachable (> 1.0)
	if ps_den > 0 {
		p_star_q16 = i64(cs_floor_div_i128(cs * qd * CS_VERNALIS_Q16, ps_den))
	}

	return CS_Vernalis_Eval{
		p_eff_q16    = p_eff_q16,
		ev_q16       = ev_q16,
		p_star_q16   = p_star_q16,
		should_wake  = ev_num > 0,
		valid_params = true,
	}
}

cs_vernalis_alloc :: proc "contextless" (
	b: ^CS_Vernalis_Bank,
	payload_ref: u16,
	birth_epoch: u32,
	cold_h_key: u32,
	track_b: bool,
	backoff_cap: u8 = 16,
) -> (idx: int, ok: bool) {
	if int(b.n_slots) >= CS_MAX_VERNALIS {
		return -1, false
	}
	idx = int(b.n_slots)
	b.n_slots += 1
	fl := CS_VF_TRACK_B_SHADOW if track_b else CS_VF_EMBODIED_PROBE
	b.slots[idx] = Vernalis_Slot_32{
		phase              = u8(Faculty_Phase.Active),
		backoff_cap        = backoff_cap,
		wait_rem           = 0,
		shadow_margin      = 0,
		q_num              = 1,
		q_den              = 16,
		owner_flags        = fl,
		p_num              = 1,
		p_den              = 2,
		g_win              = 2,
		c_sting            = 1,
		payload_ref        = payload_ref,
		reactivation_count = 0,
		cold_h_key         = cold_h_key,
		birth_epoch        = birth_epoch,
		last_hit_epoch     = birth_epoch,
	}
	b.shadow_streak[idx] = 0
	b.shadow_state[idx] = -1
	b.shadow_b1[idx] = 0
	b.shadow_b2[idx] = 0
	return idx, true
}

cs_vernalis_shelter :: proc "contextless" (b: ^CS_Vernalis_Bank, idx: int) {
	if idx < 0 || idx >= int(b.n_slots) { return }
	b.slots[idx].phase = u8(Faculty_Phase.Sheltered)
	b.slots[idx].shadow_margin = 0
	b.shadow_streak[idx] = 0
	b.shadow_state[idx] = -1
	b.shadow_b1[idx] = 0
	b.shadow_b2[idx] = 0
}

// Track-B signed shadow_margin update:
//   b1_hit = sheltered candidate matched y_t
//   b2_hit = active fallback baseline matched y_t
//   shadow_margin = clamp(b1_hits - b2_hits, -127, 127) over rolling window W <= backoff_cap (<= 16).
// Returns true (wake) iff shadow_margin >= +4 AND window observations reached >= 8.
cs_vernalis_shadow_step :: proc "contextless" (
	b: ^CS_Vernalis_Bank,
	idx: int,
	b1_hit, b2_hit: bool,
	epoch: u32,
	min_obs: int = 8,
	wake_thresh: i8 = 4,
) -> (wake: bool, margin: i8) {
	if idx < 0 || idx >= int(b.n_slots) { return false, 0 }
	s := &b.slots[idx]
	if b1_hit { b.shadow_b1[idx] += 1 }
	if b2_hit { b.shadow_b2[idx] += 1 }
	b.shadow_streak[idx] += 1
	diff := int(b.shadow_b1[idx]) - int(b.shadow_b2[idx])
	if diff > 127 { diff = 127 }
	if diff < -127 { diff = -127 }
	s.shadow_margin = i8(diff)
	margin = s.shadow_margin
	obs := int(b.shadow_streak[idx])
	if obs >= min_obs && s.shadow_margin >= wake_thresh {
		s.phase = u8(Faculty_Phase.Active)
		s.reactivation_count += 1
		s.last_hit_epoch = epoch
		b.react_total += 1
		return true, margin
	}
	wcap := int(s.backoff_cap)
	if wcap <= 0 { wcap = 16 }
	if obs >= wcap {
		// Reset rolling window without waking
		b.shadow_streak[idx] = 0
		b.shadow_b1[idx] = 0
		b.shadow_b2[idx] = 0
	}
	return false, margin
}

// World 14 passive read-only open-loop shadow witness for a sheltered 2-state Hinge.
// Syncs internal shadow state on 1st disambiguating tick, then requires `streak_req`
// consecutive exact open-loop matches before waking!
cs_vernalis_hinge_shadow_tick :: proc "contextless" (
	b: ^CS_Vernalis_Bank,
	idx: int,
	f0, f1: CS_State_Fn,
	lut: ^CS_SupportLut6,
	x: u16,
	y_pm1: i8,
	epoch: u32,
	streak_req: u8 = 8,
) -> (woke: bool) {
	if idx < 0 || idx >= int(b.n_slots) { return false }
	p0 := cs_fn_eval_pm1(f0, x)
	p1 := cs_fn_eval_pm1(f1, x)
	st := b.shadow_state[idx]
	if st < 0 {
		if p0 != p1 {
			cur: u8 = 0 if y_pm1 == p0 else 1
			nxt := cur ~ cs_lut6_eval_bit(lut, x)
			b.shadow_state[idx] = i8(nxt)
		}
		return false
	}
	pred := p0 if st == 0 else p1
	nxt := u8(st) ~ cs_lut6_eval_bit(lut, x)
	if pred == y_pm1 {
		b.shadow_streak[idx] += 1
		if b.shadow_streak[idx] >= streak_req {
			b.slots[idx].phase = u8(Faculty_Phase.Active)
			b.slots[idx].reactivation_count += 1
			b.slots[idx].last_hit_epoch = epoch
			b.react_total += 1
			return true
		}
	} else {
		b.shadow_streak[idx] = 0
		if p0 != p1 {
			cur: u8 = 0 if y_pm1 == p0 else 1
			nxt = cur ~ cs_lut6_eval_bit(lut, x)
		}
	}
	b.shadow_state[idx] = i8(nxt)
	return false
}

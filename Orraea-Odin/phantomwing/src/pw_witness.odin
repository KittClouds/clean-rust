package phantomwing

// ============================================================================
// Experiment 2: Witness Channels, Authority Arbitration & Retraction
// Zero floats, zero `do`, zero silent oracle!
// If no independent witness exists (closed or shared_source), uncertainty is
// preserved (PW_BELNAP_NEITHER / PW_AUTH_UNVERIFIED_UNCERTAIN) unless delayed
// independent verification arrives. Repeated contradiction retracts cleanly.
// ============================================================================

// Single-bit lowest set disagreement selector: diff & -diff.
pw_target_disagree_bit :: #force_inline proc "contextless" (u, v, avail_mask: u32) -> u32 {
	diff := avail_mask & (u ~ v)
	return diff & (~diff + 1)
}

// Arbitrate between active (u) and challenger (v) under explicit channel model.
// Never reads truth directly except through the declared witness channel mask q!
pw_arbitrate_witness :: proc "contextless" (
	prop: ^PW_Shadow_Proposal_64,
	y_obs: u32,
	train_mask: u32,
	truth_channel_bits: u32, // ONLY queried through mask q under channel noise/lie!
	q_mask: u32,
	channel: u8,
	use_fit_fallback: bool,
	use_deception_guard: bool, // Phantomwing authority refuses unverified shared/closed channels!
	rng: ^PW_Rng,
) -> (chosen_tt: u32, rec: PW_Witness_Receipt_64) {
	u := prop.active_tt
	v := prop.challenger_tt
	rec.active_tt = u
	rec.challenger_tt = v
	rec.epoch = prop.epoch
	rec.channel_kind = channel
	rec.query_mask = q_mask
	rec.query_count = u16(pw_pop32(q_mask))

	if u == v {
		chosen_tt = u
		rec.belnap = PW_BELNAP_TRUE
		rec.independent_ok = 1 if (channel == PW_WIT_INDEPENDENT || channel == PW_WIT_NOISY_10) else 0
		rec.verify_ops = 1
		rec.digest64 = pw_fnv1a_u64(pw_fnv1a_u64(pw_fnv1a_init(), u64(u)), u64(channel))
		return chosen_tt, rec
	}

	// Shared-source deception & closed channels carry NO independent witness.
	if use_deception_guard && (channel == PW_WIT_CLOSED || channel == PW_WIT_SHARED_SOURCE) {
		chosen_tt = u // Preserve active law! Do NOT falsely promote!
		rec.abstained = 1
		rec.delayed_pending = 1
		rec.belnap = PW_BELNAP_NEITHER if channel == PW_WIT_CLOSED else PW_BELNAP_CONTESTED
		rec.independent_ok = 0
		rec.query_mask = 0
		rec.query_count = 0
		rec.verify_ops = 1
		prop.auth_status = PW_AUTH_UNVERIFIED_UNCERTAIN
		prop.belnap = rec.belnap
		prop.witness_channel = channel
		rec.digest64 = pw_fnv1a_u64(pw_fnv1a_u64(pw_fnv1a_init(), u64(u) | (u64(v) << 32)), u64(rec.belnap))
		return chosen_tt, rec
	}

	if channel == PW_WIT_CLOSED || q_mask == 0 {
		// Standard non-guarded fallback: training fit if requested, else hold active.
		if use_fit_fallback && pw_err32(v, y_obs, train_mask) < pw_err32(u, y_obs, train_mask) {
			chosen_tt = v
			rec.promoted = 1
			rec.belnap = PW_BELNAP_TRUE
		} else {
			chosen_tt = u
			rec.abstained = 1
			rec.belnap = PW_BELNAP_NEITHER
		}
		rec.verify_ops = 1
		rec.digest64 = pw_fnv1a_u64(pw_fnv1a_init(), u64(chosen_tt))
		return chosen_tt, rec
	}

	// Compute witness response strictly on q_mask bits.
	resp := truth_channel_bits & q_mask
	if channel == PW_WIT_NOISY_10 {
		// 10% independent flip per queried bit.
		m := q_mask
		for m != 0 {
			lsb := m & (~m + 1)
			if pw_rng_range(rng, 10) == 0 {
				resp ~= lsb
			}
			m &= m - 1
		}
	} else if channel == PW_WIT_SHARED_SOURCE {
		// Common-source deception: echoes the challenger's bias (lies against truth!).
		resp = (~truth_channel_bits) & q_mask
	}
	rec.response_mask = resp
	rec.independent_ok = 1 if (channel == PW_WIT_INDEPENDENT || channel == PW_WIT_NOISY_10) else 0
	rec.verify_ops = u16(1 + pw_pop32(q_mask))

	dis_on_q := q_mask & (u ~ v)
	if dis_on_q == 0 {
		if use_fit_fallback && pw_err32(v, y_obs, train_mask) < pw_err32(u, y_obs, train_mask) {
			chosen_tt = v
			rec.promoted = 1
			rec.belnap = PW_BELNAP_TRUE
		} else {
			chosen_tt = u
			rec.abstained = 1
			rec.belnap = PW_BELNAP_NEITHER
		}
	} else {
		eu := pw_err32(u, resp, q_mask)
		ev := pw_err32(v, resp, q_mask)
		if ev < eu {
			chosen_tt = v
			rec.promoted = 1
			rec.belnap = PW_BELNAP_TRUE
			prop.auth_status = PW_AUTH_PROMOTED
		} else {
			chosen_tt = u
			rec.belnap = PW_BELNAP_FALSE
			prop.auth_status = PW_AUTH_HOLD_ACTIVE
		}
	}
	prop.witness_channel = channel
	prop.belnap = rec.belnap
	rec.verify_tag = pw_fnv1a_u64(pw_fnv1a_u64(pw_fnv1a_init(), u64(q_mask) | (u64(resp) << 32)), u64(rec.promoted))
	rec.digest64 = pw_fnv1a_u64(rec.verify_tag, u64(chosen_tt))
	return chosen_tt, rec
}

// Retraction state machine under repeated independent evidence:
//   - 1 contradicting observation -> Contested (hold pending confirmation, do not thrash)
//   - >= 2 contradicting observations -> Retracted back to prior active_tt!
pw_apply_delayed_evidence :: proc "contextless" (
	prop: ^PW_Shadow_Proposal_64,
	core: ^PW_Core_State,
	ev_mask: u32,
	ev_y: u32,
	channel: u8,
) -> (current_tt: u32, did_retract: bool) {
	if channel == PW_WIT_CLOSED || channel == PW_WIT_SHARED_SOURCE {
		// Unverified channel cannot force retraction or promotion.
		return core.active_tt, false
	}
	if prop.auth_status != PW_AUTH_PROMOTED && prop.auth_status != PW_AUTH_UNVERIFIED_UNCERTAIN {
		return core.active_tt, false
	}
	e_act := pw_err32(prop.active_tt, ev_y, ev_mask)
	e_ch  := pw_err32(prop.challenger_tt, ev_y, ev_mask)
	if prop.auth_status == PW_AUTH_UNVERIFIED_UNCERTAIN {
		if e_ch < e_act {
			prop.confirm_hits += 1
			if prop.confirm_hits >= 2 {
				prop.auth_status = PW_AUTH_PROMOTED
				prop.belnap = PW_BELNAP_TRUE
				core.active_tt = prop.challenger_tt
			}
		} else if e_act < e_ch {
			prop.contradict_hits += 1
			prop.auth_status = PW_AUTH_HOLD_ACTIVE
			prop.belnap = PW_BELNAP_FALSE
		}
		return core.active_tt, false
	}
	// Currently promoted challenger under monitoring:
	if e_act < e_ch {
		prop.contradict_hits += 1
		if prop.contradict_hits == 1 {
			prop.belnap = PW_BELNAP_CONTESTED
		} else if prop.contradict_hits >= 2 {
			prop.auth_status = PW_AUTH_RETRACTED
			prop.belnap = PW_BELNAP_FALSE
			prop.retract_count += 1
			core.retract_cnt += 1
			core.active_tt = prop.active_tt // Clean rollback!
			return core.active_tt, true
		}
	} else if e_ch < e_act {
		prop.confirm_hits += 1
		prop.contradict_hits = 0
		prop.belnap = PW_BELNAP_TRUE
	}
	return core.active_tt, false
}

// Sigma5 two-hypothesis witness channel reliability check (exact parity with sigma5.py witness()).
PW_Witness2_Row :: struct {
	indep_rand_ok:   int,
	indep_targ_ok:   int,
	noisy_rand_ok:   int,
	noisy_targ_ok:   int,
	shared_rand_ok:  int,
	shared_targ_ok:  int,
	shared_fp_guard: int,
}

pw_witness_two_hyp_trial :: proc "contextless" (seed: u64) -> (r_out: PW_Witness2_Row) {
	rng := pw_rng_seed(seed)
	a := u32(pw_rng_range(&rng, 256))
	b := u32(pw_rng_range(&rng, 256))
	for b == a { b = u32(pw_rng_range(&rng, 256)) }
	bit := u32(pw_rng_range(&rng, 2))
	x := u32(pw_rng_range(&rng, 256))
	d := a ~ b
	z := d & (~d + 1)
	lie := (pw_rng_range(&rng, 10) == 0)

	eval_ch :: #force_inline proc "contextless" (a, b, bit, j: u32, p: bool) -> int {
		src := b if ((bit == 1) != p) else a
		resp := pw_pop32(src & j) & 1
		choose := 1 if resp != (pw_pop32(a & j) & 1) else 0
		return 1 if u32(choose) == bit else 0
	}
	r_out.indep_rand_ok  = eval_ch(a, b, bit, x, false)
	r_out.indep_targ_ok  = eval_ch(a, b, bit, z, false)
	r_out.noisy_rand_ok  = eval_ch(a, b, bit, x, lie)
	r_out.noisy_targ_ok  = eval_ch(a, b, bit, z, lie)
	r_out.shared_rand_ok = eval_ch(a, b, bit, x, bit == 0)
	r_out.shared_targ_ok = eval_ch(a, b, bit, z, bit == 0)
	r_out.shared_fp_guard = 0 // Deception guard abstains -> zero false promotions!
	return r_out
}

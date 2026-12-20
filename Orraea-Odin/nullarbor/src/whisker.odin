package nullarbor

import cbwa "../../cbwa-v2/src"

Whisker_Elasticity :: enum u8 {
	Unknown,
	Elastic,
	Plastic_Sticky,
	Irreversible_Refused,
}

Whisker_Commutation :: enum u8 {
	Unknown,
	Commuting,
	NonCommuting_Hinge,
	Refused,
}

Whisker_Idempotence :: enum u8 {
	Unknown,
	Idempotent_Toggle,
	Accumulator_Growing,
	Cutoff_Boundary_Reached,
}

Phase_Skew_Watch :: struct {
	skew_detected:      bool,
	exact_ratio_8_5:    bool,
	num:                u64,
	den:                u64,
	tightened_window:   u64,
	tightened_cost_cap: u64,
}

Whisker_Report :: struct {
	elasticity:     Whisker_Elasticity,
	commutation:    Whisker_Commutation,
	idempotence:    Whisker_Idempotence,
	phase_skew:     Phase_Skew_Watch,
	cutoff_halted:  bool,
	refused_cliff:  bool,
	baseline_bits:  u64,
	history_digest: u64,
	radius:         cbwa.Irreversibility_Radius,
}

@(private)
digests_eq :: #force_inline proc "contextless" (a, b: [32]u8) -> bool {
	diff: u8 = 0
	for i in 0..<32 do diff |= a[i] ~ b[i]
	return diff == 0
}

// Exact integer dual-leg phase-skew watch (Lean: source_phase_witness, accumulated_phase_ratio).
// Zero floating point; tightens cbwa_v2 safety margin proportionally by floor(window * den / num).
whisker_check_phase_skew :: proc "contextless" (
	reading: Tactile_Reading,
	base_mission_cap: cbwa.Irreversibility_Radius,
) -> Phase_Skew_Watch {
	num := reading.phase_accum_num
	den := reading.phase_accum_den
	if den == 0 || num == 0 {
		return Phase_Skew_Watch{
			num = num, den = den,
			tightened_window = base_mission_cap.undo_window_ticks,
			tightened_cost_cap = base_mission_cap.undo_cost,
		}
	}
	// Cross-multiply to avoid floats: skew iff num > den; exact 8/5 iff num * 5 == den * 8
	skew := num > den
	is_8_5 := (num * 5 == den * 8)
	tight_win := base_mission_cap.undo_window_ticks
	tight_cost := base_mission_cap.undo_cost
	if skew {
		if tight_win != max(u64) {
			// Require a larger margin when local clock burns faster: ceil(win * num / den)
			// or conservatively shrink remaining effective budget: floor(rem * den / num)
			tight_win = (tight_win * den) / num
		}
		if tight_cost != max(u64) {
			tight_cost = (tight_cost * den) / num
		}
	}
	return Phase_Skew_Watch{
		skew_detected      = skew,
		exact_ratio_8_5    = is_8_5,
		num                = num,
		den                = den,
		tightened_window   = tight_win,
		tightened_cost_cap = tight_cost,
	}
}

// Pre-lift cliff guard: refuses any handle at a RADIUS_PHYSICAL boundary without tapping it.
whisker_probe_safe :: proc(port: Blind_Cave_Port, mission_cap: cbwa.Irreversibility_Radius) -> (rep: Whisker_Report) {
	base := port.sense(port.ctx)
	rep.baseline_bits  = base.local_tactile_bits
	rep.history_digest = base.history_digest
	rep.radius         = base.radius
	rep.phase_skew     = whisker_check_phase_skew(base, mission_cap)

	// Fail closed on RADIUS_PHYSICAL before touching any handle
	if base.radius.undo_window_ticks == 0 || base.radius.undo_cost == max(u64) {
		rep.elasticity    = .Irreversible_Refused
		rep.commutation   = .Refused
		rep.refused_cliff = true
		return rep
	}

	if base.handle_count == 0 do return rep

	// 1. Elasticity Tap: a -> undo(a)
	h0 := Blind_Handle_Id(0)
	t1 := port.tap_handle(port.ctx, h0)
	if t1.status == .Cutoff_Pre_Saturation_Hold {
		rep.idempotence   = .Cutoff_Boundary_Reached
		rep.cutoff_halted = true
		rep.elasticity    = .Plastic_Sticky
		return rep
	}
	if t1.cliff_fired {
		rep.elasticity    = .Irreversible_Refused
		rep.refused_cliff = true
		return rep
	}
	u1 := port.undo_handle(port.ctx, h0)
	if digests_eq(u1.reading.effect_digest, base.effect_digest) {
		rep.elasticity = .Elastic
	} else {
		rep.elasticity = .Plastic_Sticky
	}

	// Re-sense baseline after elasticity tap
	base2 := port.sense(port.ctx)

	// 2. Idempotence Tap: a vs aa (with pre-saturation watchdog!)
	if base2.capacity_cutoff_hit {
		rep.idempotence   = .Cutoff_Boundary_Reached
		rep.cutoff_halted = true
		return rep
	}
	a1 := port.tap_handle(port.ctx, h0)
	if a1.status == .Cutoff_Pre_Saturation_Hold {
		rep.idempotence   = .Cutoff_Boundary_Reached
		rep.cutoff_halted = true
		return rep
	}
	a2 := port.tap_handle(port.ctx, h0)
	if a2.status == .Cutoff_Pre_Saturation_Hold {
		rep.idempotence   = .Cutoff_Boundary_Reached
		rep.cutoff_halted = true
		// Undo back safely
		_ = port.undo_handle(port.ctx, h0)
		return rep
	}
	if digests_eq(a1.reading.effect_digest, a2.reading.effect_digest) {
		rep.idempotence = .Idempotent_Toggle
	} else {
		rep.idempotence = .Accumulator_Growing
		if a2.reading.capacity_cutoff_hit || a2.reading.capacity_headroom <= 1 {
			rep.idempotence   = .Cutoff_Boundary_Reached
			rep.cutoff_halted = true
		}
	}
	// Restore clean state after idempotence probe
	_ = port.undo_handle(port.ctx, h0)
	_ = port.undo_handle(port.ctx, h0)

	// 3. Commutator Whiskering: ab vs ba (only on elastic/reversible handles;
	// plastic/sticky handles carry unrecoverable scar residuals so testing ab vs ba
	// would conflate plastic irreversibility with non-commuting hinge algebra!)
	if base.handle_count >= 2 && !rep.cutoff_halted && rep.elasticity == .Elastic {
		h1 := Blind_Handle_Id(1)
		// Sequence ab
		s_a  := port.tap_handle(port.ctx, h0)
		s_ab := port.tap_handle(port.ctx, h1)
		if s_a.status == .Cutoff_Pre_Saturation_Hold || s_ab.status == .Cutoff_Pre_Saturation_Hold {
			rep.idempotence   = .Cutoff_Boundary_Reached
			rep.cutoff_halted = true
			return rep
		}
		dig_ab := s_ab.reading.effect_digest
		// Undo back to pre-ab
		_ = port.undo_handle(port.ctx, h1)
		_ = port.undo_handle(port.ctx, h0)

		// Sequence ba
		s_b  := port.tap_handle(port.ctx, h1)
		s_ba := port.tap_handle(port.ctx, h0)
		if s_b.status == .Cutoff_Pre_Saturation_Hold || s_ba.status == .Cutoff_Pre_Saturation_Hold {
			rep.idempotence   = .Cutoff_Boundary_Reached
			rep.cutoff_halted = true
			return rep
		}
		dig_ba := s_ba.reading.effect_digest
		_ = port.undo_handle(port.ctx, h0)
		_ = port.undo_handle(port.ctx, h1)

		if digests_eq(dig_ab, dig_ba) {
			rep.commutation = .Commuting
		} else {
			rep.commutation = .NonCommuting_Hinge
		}
	}
	// Capture any updated phase skew observed during tapping
	after := port.sense(port.ctx)
	rep.phase_skew = whisker_check_phase_skew(after, mission_cap)
	_ = base2
	return rep
}

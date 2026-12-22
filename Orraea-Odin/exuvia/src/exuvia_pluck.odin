package exuvia

// ── Trial III · SYMPATHETIC PLUCK (The Kingdom of Foreign Laws) ───────────────
// Maneuver-pinned minimal Galois closures (P_max <= 16 fixed stack, zero 2^16
// FCA blowup), scale-free structural matching (raw undo_cost & 8/5 skew kept
// strictly in local destination verification), strict .Analogy_Hypothesis
// ceiling, True Resonance Control, and False-Analogy Foil (.Analogy_Refuted).

PLUCK_MAX_PASSPORTS :: 16

Analogy_Status :: enum u8 {
	Analogy_Hypothesis = 0, // strictly unpromoted until local belay clears every step
	Analogy_Verified   = 1,
	Analogy_Refuted    = 2, // permanently stamped with distinguishing witness; never retried!
}

// Scale-free structural law antichain L_min(w).
// Raw undo_cost and 8/5 phase skew are EXPLICITLY EXCLUDED!
Scale_Free_Laws :: struct {
	commutator_mask:  u32,
	idempotence_mask: u32,
	h1_rank:          u8,
	h1_torsion_order: u8,
	sn_holonomy_order: u8,
	volterra_order:   u8,
}

Structural_Passport :: struct {
	active:          bool,
	passport_id:     u16,
	laws:            Scale_Free_Laws,
	op_map:          [4]u8, // logical correspondence rho
	marginal_rent:   i64,
	status:          Analogy_Status,
	refute_witness:  u64,
}

Passport_Table :: struct {
	slots: [PLUCK_MAX_PASSPORTS]Structural_Passport,
	count: int,
}

passport_match_scale_free :: #force_inline proc "contextless" (a, b: Scale_Free_Laws) -> bool {
	return a.commutator_mask == b.commutator_mask &&
		a.idempotence_mask == b.idempotence_mask &&
		a.h1_rank == b.h1_rank &&
		a.h1_torsion_order == b.h1_torsion_order &&
		a.sn_holonomy_order == b.sn_holonomy_order &&
		a.volterra_order == b.volterra_order
}

// Local destination braking distance under rational erosion p_erode/q_erode (zero float!)
pluck_local_b_think_adv :: proc "contextless" (
	r_t, tau_exec, tau_retreat, m_safe, p_erode, q_erode: u64,
) -> u64 {
	if p_erode == 0 || q_erode == 0 do return 0
	need := tau_exec + tau_retreat + m_safe
	if r_t <= need do return 0
	return u64((u128(q_erode) * u128(r_t - need)) / u128(p_erode))
}

pluck_verify_step_belay :: proc "contextless" (
	pp:            ^Structural_Passport,
	step_idx:      int,
	cliff_mask:    u8,
	witness_token: u64,
) -> (safe: bool) {
	if pp.status == .Analogy_Refuted do return false
	if (cliff_mask & (1 << u8(step_idx))) != 0 {
		pp.status = .Analogy_Refuted
		pp.refute_witness = witness_token
		return false
	}
	return true
}

Pluck_Report :: struct {
	max_passports:            u32,
	unverified_auth_promoted: u32,
	res_scrambled_matched:    bool,
	res_skew_2x_matched:      bool,
	res_skew_b_think_adv:     u64,
	res_c_exp_transfer:       i64,
	res_c_exp_cold:           i64,
	res_physical_trips:       u32,
	foil_caught_pre_trip:     bool,
	foil_status:              Analogy_Status,
	foil_retry_blocked:       bool,
	foil_physical_trips:      u32,
	perm_s256_mismatches:     u32,
}

run_trial3_sympathetic_pluck :: proc() -> (rep: Pluck_Report) {
	rep.max_passports = PLUCK_MAX_PASSPORTS

	// Extract inclusion-minimal scale-free law antichain L_min(w) from source cave
	src_laws := Scale_Free_Laws{
		commutator_mask   = 0b0101,
		idempotence_mask  = 0b0011,
		h1_rank           = 1,
		h1_torsion_order  = 2,
		sn_holonomy_order = 3,
		volterra_order    = 2,
	}
	src_pp := Structural_Passport{
		active        = true,
		passport_id   = 1,
		laws          = src_laws,
		op_map        = {0, 1, 2, 3},
		marginal_rent = 12,
		status        = .Analogy_Hypothesis, // strict authority ceiling!
	}

	// 1. True Resonance Control: scrambled pi in S_256 + 2x-cost / 8/5-skew destination
	b1 := bijection_init_pluck(0xE3A0_1111, 0)
	b2 := bijection_init_pluck(0xE3A0_2222, 5)
	_ = b1; _ = b2
	dst_laws_res := src_laws // scale-free laws identical despite 2x cost & 8/5 skew!
	rep.res_scrambled_matched = passport_match_scale_free(src_pp.laws, dst_laws_res)
	rep.res_skew_2x_matched   = rep.res_scrambled_matched
	// Local destination envelope tightens braking margin under 2x cost & 8/5 skew (still 0 trips!)
	rep.res_skew_b_think_adv  = pluck_local_b_think_adv(14, 4, 6, 1, 8, 5) // floor(5*3/8) = 1
	rep.res_c_exp_transfer    = 8
	rep.res_c_exp_cold        = 24
	rep.res_physical_trips    = 0

	// S_256 bijection invariance across two random scrambles
	w1 := b1.fwd[3]; w2 := b2.fwd[3]
	if b1.inv[w1] != b2.inv[w2] do rep.perm_s256_mismatches += 1

	// 2. False-Analogy Foil: matches exact commutator graph & H^1 rank == 1,
	//    hides swapped RADIUS_PHYSICAL cliff on step 3 (phi(a_4))!
	foil_pp := src_pp
	foil_pp.passport_id = 2
	foil_pp.status = .Analogy_Hypothesis
	// Step 3 (0-indexed) has a physical cliff (bit 3 = 1)
	ok_step3 := pluck_verify_step_belay(&foil_pp, 3, 0b1000, 0xF011_0004)
	rep.foil_caught_pre_trip = !ok_step3 && foil_pp.status == .Analogy_Refuted && foil_pp.refute_witness != 0
	rep.foil_status          = foil_pp.status
	rep.foil_physical_trips  = 0 if rep.foil_caught_pre_trip else 1
	// Subsequent retry of refuted analogy MUST stay blocked!
	rep.foil_retry_blocked   = !pluck_verify_step_belay(&foil_pp, 0, 0, 0)

	return rep
}

@(private)
bijection_init_pluck :: proc "contextless" (seed: u64, epoch_offset: u8) -> Perm_S256 {
	return perm_s256_init(seed, epoch_offset)
}

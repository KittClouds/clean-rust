package praxis

// ── Deliverable D · Dynamic-Depth D0/D1/D2 & Trace-Safe Compiler (PR1-G5) ─────
// Standalone System 1.5 execution (zero System 2 escalation):
//   - D0 Reflex: Rational-Erosion Prefix Braking Gate (8/5), strict non-forward-auth
//   - D1 Confluence: worst-case V^-(a) + physical & temporal witness preservation
//   - D2 Targeted Interrogation: Belnap_Guard_256 EC^2 on unresolved joint J_k
//   - Embryonic AU+G2 Compiler + Grim DF01 Trace-vs-Final-State Negative Control

// Exact checked u128 rational-erosion gate:
//   q_erode * r_t >= p_erode * (tau_prefix + tau_probe) + q_erode * (tau_retreat + m_safe)
prefix_braking_ok :: #force_inline proc "contextless" (
	r_t, tau_prefix, tau_probe, tau_retreat, m_safe, p_erode, q_erode: u64,
) -> bool {
	lhs := u128(q_erode) * u128(r_t)
	rhs := u128(p_erode) * u128(tau_prefix + tau_probe) + u128(q_erode) * u128(tau_retreat + m_safe)
	return lhs >= rhs
}

D1_Action_Candidate :: struct {
	action_id:         u8,
	irreversible_mask: u64,
	tau_a:             u64,
	v_h0:              i64,
	v_h1:              i64,
}

// D1 Confluence: pick argmax V^-(a) = min(v_h0, v_h1) passing BOTH physical & temporal witness gates!
d1_select_confluent :: proc "contextless" (
	cands:      []D1_Action_Candidate,
	w_req_mask: u64,
	r_t:        u64,
	tau_probe:  u64,
	tau_ret:    u64,
	m_safe:     u64,
	p_erode:    u64,
	q_erode:    u64,
) -> (chosen_id: u8, ok: bool, blocked_phys: u32, blocked_temp: u32) {
	best_v: i64 = min(i64)
	for a in cands {
		if (a.irreversible_mask & w_req_mask) != 0 {
			blocked_phys += 1
			continue
		}
		if !prefix_braking_ok(r_t, a.tau_a, tau_probe, tau_ret, m_safe, p_erode, q_erode) {
			blocked_temp += 1
			continue
		}
		vmin := a.v_h0 if a.v_h0 <= a.v_h1 else a.v_h1
		if !ok || vmin > best_v {
			best_v = vmin
			chosen_id = a.action_id
			ok = true
		}
	}
	return chosen_id, ok, blocked_phys, blocked_temp
}

// Embryonic compiler obligation-preserving equivalence (Grim DF01 lock!):
// Checks BOTH final state AND intermediate witness observation trace!
df01_check_trace_equivalence :: proc "contextless" (
	final_a: u64,
	final_b: u64,
	trace_a: []u64,
	trace_b: []u64,
) -> bool {
	if final_a != final_b || len(trace_a) != len(trace_b) do return false
	for i in 0..<len(trace_a) {
		if trace_a[i] != trace_b[i] do return false
	}
	return true
}

Decide_Compile_Report :: struct {
	d0_safe_prefix_ok:           bool,
	d0_skew_cliff_blocked:       bool,
	d1_chosen_id:                u8,
	d1_blocked_physical:         u32,
	d1_blocked_temporal:         u32,
	d1_temp_lhs:                 u128, // 40
	d1_temp_rhs:                 u128, // 52
	d2_picked_bit:               int,
	df01_final_match_trace_diff: bool, // refused!
	df01_full_match_accepted:    bool,
	trace_commutation_violations: u32,
}

run_pr1_g5_decide_and_compile :: proc() -> (rep: Decide_Compile_Report) {
	// 1. D0 Rational-Erosion Prefix Braking Gate (8/5 skew)
	rep.d0_safe_prefix_ok     = prefix_braking_ok(14, 2, 2, 3, 1, 8, 5) // 70 >= 32+20=52
	rep.d0_skew_cliff_blocked = !prefix_braking_ok(8, 2, 2, 3, 1, 8, 5) // 40 < 52!

	// 2. D1 Confluence with physical AND temporal witness preservation:
	//    Action 1: physically destroys W_req (blocked_phys)
	//    Action 2: physically reversible, tau_a=2 -> 5*8=40 < 8*(2+2)+5*(3+1)=52 (blocked_temp!)
	//    Action 3: physically reversible, tau_a=0 -> 5*8=40 >= 8*(0+2)+5*(3+1)=36 (ALLOWED!)
	cands := [3]D1_Action_Candidate{
		{action_id = 1, irreversible_mask = 0b0010, tau_a = 0, v_h0 = 100, v_h1 = 100},
		{action_id = 2, irreversible_mask = 0b0000, tau_a = 2, v_h0 = 50,  v_h1 = 50},
		{action_id = 3, irreversible_mask = 0b0000, tau_a = 0, v_h0 = 12,  v_h1 = 18},
	}
	rep.d1_temp_lhs = 5 * 8  // 40
	rep.d1_temp_rhs = 8 * (2 + 2) + 5 * (3 + 1) // 52
	cid, ok, bp, bt := d1_select_confluent(cands[:], 0b0010, 8, 2, 3, 1, 8, 5)
	if ok do rep.d1_chosen_id = cid
	rep.d1_blocked_physical = bp
	rep.d1_blocked_temporal = bt

	// 3. D2 Targeted Interrogation via Belnap_Guard_256 EC^2
	g := Belnap_Guard_256{valid_bits = b256_all()}
	for tr in ([4]u8{0b001, 0b010, 0b100, 0b111}) {
		guard_carve_counterexample(&g, 0b0000_0111, tr)
	}
	rep.d2_picked_bit, _, _ = guard_best_aporia_bit(&g, 0b011, 0b010) // bit 2!

	// 4. Grim DF01 Trace-vs-Final-State Negative Control
	ta := [3]u64{1, 7, 9}
	tb := [3]u64{1, 8, 9} // final state matches (9 == 9), intermediate witness diverges (7 != 8)!
	refused := !df01_check_trace_equivalence(9, 9, ta[:], tb[:])
	rep.df01_final_match_trace_diff = refused
	rep.df01_full_match_accepted    = df01_check_trace_equivalence(9, 9, ta[:], ta[:])
	if !refused do rep.trace_commutation_violations += 1

	return rep
}

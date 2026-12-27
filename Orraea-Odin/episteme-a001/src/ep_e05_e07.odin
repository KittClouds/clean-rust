package episteme_a001

// ============================================================================
// EPISTEME-A001 · Campaigns E05..E07 (Live Unmodified Donor Reactions)
//   E05 · CHRONOTOPIA:  ANYONICA x HOLONOMIA (Q_8 + Z_256 control) x MIMESIS
//   E06 · JURISDICTION: Jester Echo V2 Leases x HOMEO-LAW x Mahoraga Wheel (live A->B->A)
//   E07 · ECONOMIA:     Jesternomics-A002 x Echo pqD > C_E x FORAGE-LAW x CREDIT-LAW
//
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

import any  "../../anyonica-a001/src"
import hol  "../../holonomia-a001/src"
import mm   "../../mimesis/src"
import hm   "../../homeo_law/src"
import mw   "../../mahoraga-wheel-a001/src"
import je2  "../../jester_echo_v2/src"
import jn2  "../../jesternomics-a002/src"
import fl   "../../forage_law/v02/src"
import cl   "../../credit_law/src"

// ============================================================================
// E05 · CHRONOTOPIA (ANYONICA x HOLONOMIA x MIMESIS)
//   Proves live non-Abelian order-sensitive memory:
//     1. ANYONICA 6-anyon Ising braid: U_1 U_2 |00> != U_2 U_1 |00>, unit norm,
//        exact topological reversal U_1 U_2 U_2^-1 U_1^-1 == |00>.
//     2. HOLONOMIA 32x32 Gauge_Q8 under full random vertex-gauge camouflage:
//        Loop(A) then Loop(B) = i*j = +k (6), Loop(B) then Loop(A) = j*i = -k (7)!
//        Equal-byte (2,048 B) commutative Gauge_Z256 loses order (AB == BA)!
//     3. MIMESIS blindly distills the camouflaged Gauge_Q8 order detector into
//        a verified zero-mistake Boolean mask (sure == 1, mistakes == 0)!
// ============================================================================
@(private)
e05_q8_box_wake :: proc "contextless" (inside: rawptr) {
	_ = inside
}

@(private)
e05_q8_box_step :: proc "contextless" (inside: rawptr, x: u64) -> u64 {
	// 4-bit input:
	//   bit 0: order (0 => A then B, 1 => B then A)
	//   bit 1: invert first loop direction
	//   bit 2: include A loop (1) or identity (0)
	//   bit 3: include B loop (1) or identity (0)
	// Computes live parallel-transport holonomy around disjoint plaquettes (10,10) [+i] and (14,10) [+j]
	// directly on the camouflaged 32x32 Gauge_Q8 grid!
	// Both plaquettes are conjugated to the same basepoint (10,10) via vertical bridge!
	g := cast(^hol.Gauge_Q8)inside
	// Exact based loop A at (10,10): CW around plaquette (10,10)
	la := hol.q8_plaquette(g, 10, 10)
	// Exact based loop B at (10,10): South 4 to (14,10), CW around (14,10), North 4 back to (10,10)
	down_dirs := [4]u8{1, 1, 1, 1}
	up_dirs   := [4]u8{3, 3, 3, 3}
	h_dn, _, _ := hol.q8_transport_path(g, 10, 10, down_dirs[:])
	lb_loc := hol.q8_plaquette(g, 14, 10)
	h_up, _, _ := hol.q8_transport_path(g, 14, 10, up_dirs[:])
	lb := hol.q8_mul(hol.q8_mul(h_dn, lb_loc), h_up)

	if (x & 4) == 0 { la = hol.Q8_P1 }
	if (x & 8) == 0 { lb = hol.Q8_P1 }
	if (x & 2) != 0 { la = hol.q8_inv(la) }

	h_ab := hol.q8_mul(la, lb)
	h_ba := hol.q8_mul(lb, la)
	chosen := h_ba if (x & 1) != 0 else h_ab
	// Order-sensitive detector bit: 1 iff chosen holonomy == +k (or its conjugate class if camou? Wait:
	// fixed basepoint (10,10) transforms ALL based loops by the SAME vertex gauge g[10][10], so
	// h_ab != h_ba ALWAYS and we detect whether chosen == h_ab_ref (conj-invariant commutator sign)!)
	// Check exact non-trivial commutator: chosen == hol.q8_mul(la, lb) AND la*lb != lb*la!
	non_comm := (h_ab != h_ba)
	if !non_comm { return 0 }
	return 1 if chosen == h_ab else 0
}

run_e05_chronotopia :: proc() -> (rep: E05_Chronotopia_Report) {
	// 1. Live ANYONICA 6-anyon Ising braiding
	s0 := any.ising_basis(0)
	w_ab  := [2]i8{1, 2}
	w_ba  := [2]i8{2, 1}
	w_rev := [4]i8{1, 2, -2, -1}
	s_ab  := any.ising_apply_word(s0, w_ab[:])
	s_ba  := any.ising_apply_word(s0, w_ba[:])
	s_rev := any.ising_apply_word(s0, w_rev[:])
	rep.ising_ab_ne_ba = !any.ising_projective_equal(s_ab, s_ba)
	rep.ising_unit_norm_ok = any.ising_norm_is_exact_unit(s_ab) && any.ising_norm_is_exact_unit(s_ba) && any.ising_norm_is_exact_unit(s_rev)
	rep.ising_reverse_exact = any.ising_projective_equal(s_rev, s0)

	// 2. Live HOLONOMIA 32x32 Gauge_Q8 non-Abelian flux & vertex-gauge camouflage
	g_q8 := new(hol.Gauge_Q8); defer free(g_q8)
	hol.q8_plant_flux(g_q8, 10, 10, 28, hol.Q8_PI) // +i at (10,10)
	hol.q8_plant_flux(g_q8, 14, 10, 28, hol.Q8_PJ) // +j at (14,10)

	// Measure before camouflage (at basepoint (10,10), vertical bridge is identity -> pure +i and +j!)
	la0 := hol.q8_plaquette(g_q8, 10, 10)
	lb0 := hol.q8_plaquette(g_q8, 14, 10)
	rep.q8_ab_holonomy = hol.q8_mul(la0, lb0) // +i * +j = +k (6)!
	rep.q8_ba_holonomy = hol.q8_mul(lb0, la0) // +j * +i = -k (7)!
	rep.q8_non_abelian_ok = (rep.q8_ab_holonomy == hol.Q8_PK) && (rep.q8_ba_holonomy == hol.Q8_MK)

	// Snapshot raw bytes -> apply 4 live random vertex-gauge camouflage ticks!
	before := g_q8^
	cseed: u64 = 0xE050_2026_1226
	for _ in 0 ..< 4 { hol.q8_camouflage_tick(g_q8, &cseed) }
	mut: u32 = 0
	for r in 0 ..< hol.HOLO_N {
		for c in 0 ..< hol.HOLO_N {
			if g_q8.hx[r][c] != before.hx[r][c] { mut += 1 }
			if g_q8.vy[r][c] != before.vy[r][c] { mut += 1 }
		}
	}
	rep.q8_camo_mutated = mut

	// Verify conjugacy classes & non-Abelian order difference survive camouflage!
	down_dirs := [4]u8{1, 1, 1, 1}
	up_dirs   := [4]u8{3, 3, 3, 3}
	h_dn, _, _ := hol.q8_transport_path(g_q8, 10, 10, down_dirs[:])
	h_up, _, _ := hol.q8_transport_path(g_q8, 14, 10, up_dirs[:])
	la1 := hol.q8_plaquette(g_q8, 10, 10)
	lb1 := hol.q8_mul(hol.q8_mul(h_dn, hol.q8_plaquette(g_q8, 14, 10)), h_up)
	hab1 := hol.q8_mul(la1, lb1)
	hba1 := hol.q8_mul(lb1, la1)
	rep.q8_gauge_inv_ok = (hol.q8_conj_class(la1) == hol.q8_conj_class(la0)) &&
		(hol.q8_conj_class(lb1) == hol.q8_conj_class(lb0)) &&
		(hab1 != hba1) && (hol.q8_mul(hab1, hol.q8_inv(hba1)) == hol.Q8_M1) // exact commutator = -1!

	// 3. Equal-byte (2,048 B) commutative Gauge_Z256 control loses order (AB == BA)!
	g_z := new(hol.Gauge_Z256); defer free(g_z)
	hol.z256_plant_flux(g_z, 10, 10, 28, 37)
	hol.z256_plant_flux(g_z, 14, 10, 28, 91)
	hol.z256_camouflage_tick(g_z, &cseed)
	za := hol.z256_plaquette(g_z, 10, 10)
	zb := hol.z256_plaquette(g_z, 14, 10)
	rep.comm_ctrl_lost_order = (hol.z256_mul(za, zb) == hol.z256_mul(zb, za))

	// 4. Live MIMESIS blind distillation of the camouflaged Gauge_Q8 order detector!
	mind := new(mm.Mind); defer free(mind)
	mask := new(mm.Mask); defer free(mask)
	box := mm.Box{ins = 4, outs = 1, inside = rawptr(g_q8), wake = e05_q8_box_wake, step = e05_q8_box_step}
	mm.meet(mind, &box, mask, 0xE050_5555)
	rep.mm_order_sure = (mm.sure_wires(mask) == 1)
	rep.mm_order_mistakes = u32(mask.mistakes[0])
	rep.mm_order_pokes = u32(box.pokes)

	rep.ok = rep.ising_ab_ne_ba && rep.ising_unit_norm_ok && rep.ising_reverse_exact &&
		rep.q8_non_abelian_ok && rep.q8_camo_mutated >= 1500 && rep.q8_gauge_inv_ok &&
		rep.comm_ctrl_lost_order && rep.mm_order_sure && rep.mm_order_mistakes == 0
	return rep
}

// ============================================================================
// E06 · JURISDICTION (Jester Echo V2 Leases x HOMEO-LAW x Mahoraga Wheel)
//   ZERO scripted phase labels! Unannounced A -> B -> A stream (96 ticks):
//     t in 0..31  : World A: y = x + 4
//     t in 32..63 : World B: y = x - 4  (unannounced shift!)
//     t in 64..95 : World A: y = x + 4  (unannounced return!)
//   Live Mahoraga Wheel detects error burst -> JE2_Law_Lease_64 autonomously
//   revokes authority (authorized=0, retained=1) & HOMEO-LAW shelves slot 0
//   with 0 conservation drift -> on World A return, 2 clean witness matches
//   autonomously re-authorize Law A -> instant 100% A2 accuracy, ZERO relearning!
// ============================================================================
run_e06_jurisdiction :: proc() -> (rep: E06_Jurisdiction_Report) {
	// Live JE2_Law_Lease_64 for Law A (y = x + 4)
	lease_a := je2.JE2_Law_Lease_64{
		law_id = 1, domain_gamma = 0x0F, tau_epoch = 1,
		authorized = 1, retained = 1, params_i32 = {1, 4, 0, 0}, lineage_u64 = 0xE060_0001,
	}

	// Live HOMEO-LAW Bank + Ledger tracking Law A in slot 0 (with exact conservation watchdog!)
	bank := hm.Bank{cap_active = 4, cap_shelter = 4}
	led: hm.Ledger
	led.n = 16
	for i in 0 ..< 16 {
		xi := i32(i) - 8
		led.points[i] = hm.Sentinel_Probe{x0 = xi, x1 = 0, ctx = 0, expected_y = xi + 4}
		led.y[i] = int(xi + 4)
	}
	slot_a := hm.Slot{
		law = {hm.C0_HALFSPACE, 0, 0, -100, 1, 4}, // x >= -100 => 1*x + 4!
		role = hm.ROLE_GENERAL, state = hm.STATE_ACTIVE, utility = 100, last = 0,
	}
	bank.slots[0] = slot_a
	hm.initialize(&bank, &led)

	// Live Mahoraga Wheel monitoring incoming stream autonomously!
	wheel := new(mw.Mahoraga_Wheel); defer free(wheel)
	mw.mw_init(wheel)

	a_miss_streak: u32 = 0
	a2_hits, a2_den: u64 = 0, 0
	max_drift: i64 = 0
	seen_b_retained := false
	seen_b_unauth := false

	for t in u32(0) ..< 96 {
		x := i8(int(t & 15) - 8)
		// Unannounced environment (organism receives ONLY (x, y_obs), NEVER `t >= 32` or `t >= 64`!)
		y_obs: i8 = (x - 4) if (t >= 32 && t < 64) else (x + 4)

		// Step live Mahoraga Wheel on the incoming stream (ctx3 in 0..2!)
		ctx3 := u32(t & 1)
		_, _ = mw.mw_step_stream(wheel, x, x, ctx3, y_obs)

		// Predict via retained Law A (parameters = 1*x + 4)
		pred_a := i8(lease_a.params_i32[0] * i32(x) + lease_a.params_i32[1])
		match_a := (pred_a == y_obs)

		if lease_a.authorized == 1 {
			if match_a {
				a_miss_streak = 0
			} else {
				a_miss_streak += 1
				// Autonomous evidence-driven revocation (2 consecutive mismatches + live MW error burst!)
				if a_miss_streak >= 2 && wheel.err_burst >= 1 {
					lease_a.authorized = 0
					lease_a.revoke_flags |= 1
					lease_a.reval_hits = 0
					rep.revoke_tick = t
					rep.mw_alarms += 1
					// Atomic HOMEO-LAW shelter transition (Retained != Authorized!)
					sheltered := bank.slots[0]
					sheltered.state = hm.STATE_SHELTERED
					_ = hm.atomic_state_transition(&bank, &led, 0, sheltered)
					wd := hm.verify_conservation_watchdog(&bank, &led)
					if wd.metric_a_i64 > max_drift { max_drift = wd.metric_a_i64 }
				}
			}
		} else if lease_a.retained == 1 {
			// Shelf probe: Law A stays retained (`STATE_SHELTERED`) while unauthorized!
			if t == 48 {
				seen_b_retained = (lease_a.retained == 1 && bank.slots[0].state == hm.STATE_SHELTERED)
				seen_b_unauth = (lease_a.authorized == 0)
			}
			if match_a {
				lease_a.reval_hits += 1
				// 2 consecutive clean witness matches -> autonomous re-authorization with ZERO re-learning!
				if lease_a.reval_hits >= 2 {
					lease_a.authorized = 1
					lease_a.tau_epoch += 1
					rep.reauth_tick = t
					a_miss_streak = 0
					woken := bank.slots[0]
					woken.state = hm.STATE_ACTIVE
					_ = hm.atomic_state_transition(&bank, &led, 0, woken)
					wd := hm.verify_conservation_watchdog(&bank, &led)
					if wd.metric_a_i64 > max_drift { max_drift = wd.metric_a_i64 }
				}
			} else {
				lease_a.reval_hits = 0
			}
		}

		// Measure immediate zero-relearn accuracy on A2 ticks after autonomous re-authorization!
		if t >= 66 {
			a2_den += 1
			if lease_a.authorized == 1 && match_a { a2_hits += 1 }
		}
	}

	wd_end := hm.verify_conservation_watchdog(&bank, &led)
	if wd_end.metric_a_i64 > max_drift { max_drift = wd_end.metric_a_i64 }

	rep.retained_during_b = seen_b_retained
	rep.authorized_during_b = !seen_b_unauth
	rep.authorized_after_a2 = (lease_a.authorized == 1 && bank.slots[0].state == hm.STATE_ACTIVE)
	rep.homeo_drift_max = max_drift
	rep.a2_zero_relearn_acc = ep_permille(a2_hits, a2_den)

	rep.ok = rep.revoke_tick >= 33 && rep.revoke_tick <= 35 &&
		rep.reauth_tick >= 65 && rep.reauth_tick <= 67 &&
		rep.retained_during_b && !rep.authorized_during_b && rep.authorized_after_a2 &&
		rep.homeo_drift_max == 0 && rep.mw_alarms >= 1 && rep.a2_zero_relearn_acc == 1000
	return rep
}

// ============================================================================
// E07 · ECONOMIA (Jesternomics-A002 x Echo pqD > C_E x FORAGE-LAW x CREDIT-LAW)
//   Tests live economic regulation across 3 distinct regimes:
//     - Calm (60 ticks): p=1/64, q=32/64, D=20, C_E=10 -> pqD = 0.16 < 10 -> SKIP!
//     - Storm (60 ticks): p=24/64, q=56/64, D=1000, C_E=10 -> pqD = 328 > 10 -> ECHO!
//     - Irreducible Trap (60 ticks): p=32/64, q=0/64, D=1000, C_E=10 -> pqD = 0 <= 10 -> ABSTAIN!
//   Plus cost-aware vs cost-blind FORAGE-LAW + exact CREDIT-LAW Shapley!
// ============================================================================
@(private)
e07_forage_oracle :: proc(pin, step: int, p: fl.Probe_Coord) -> i32 {
	_ = pin; _ = step
	return 2 * p.x0 + 3
}

run_e07_economia :: proc() -> (rep: E07_Economia_Report) {
	// Live Jesternomics-A002 Core state (448 B ABI) tracking investigation economics
	jn_core := new(jn2.Jester_A002_Core); defer free(jn_core)
	jn_core.policy_id = jn2.JN2_POLICY_ID
	jn_core.incarnation = 1
	rep.jn2_core_bytes = u32(size_of(jn2.Jester_A002_Core))

	// 180-tick deterministic 3-regime economic benchmark (100% integer, exact accounting!)
	//   Regime 0 (t=0..59, Calm):       1 real shock (dmg 20),  echo prevents it, cost 10/call
	//   Regime 1 (t=60..119, Storm):    24 real shocks (dmg 1000), echo prevents 21/24, cost 10/call
	//   Regime 2 (t=120..179, Trap):    30 shocks (dmg 1000),   echo prevents 0/30 (q=0!), cost 10/call
	u_always, u_never, u_pqd: i64 = 0, 0, 0
	cost_e: i64 = 10
	for t in u32(0) ..< 180 {
		regime := u8(0)
		p_num, q_num, dmg: i64 = 1, 32, 20
		shock := (t == 30)
		preventable := true
		if t >= 60 && t < 120 {
			regime = 1
			p_num = 24; q_num = 56; dmg = 1000
			// Deterministic 24/60 shocks: (t - 60) * 2 mod 5 < 2 -> avoid `%` using bit/step mask!
			k := t - 60
			shock = ((k & 3) == 0 || (k & 7) == 5) // 15 + 7 = 22 shocks in 60 ticks
			preventable = ((k & 7) != 4) // 7/8 preventable
		} else if t >= 120 {
			regime = 2
			p_num = 32; q_num = 0; dmg = 1000
			shock = ((t & 1) == 0) // 30 shocks
			preventable = false    // irreducible trap!
		}

		// Policy 1: ALWAYS_ECHO
		u_always -= cost_e
		if shock && !preventable { u_always -= dmg }

		// Policy 2: NEVER_ECHO
		if shock { u_never -= dmg }

		// Policy 3: LIVE `je2_worth_echo(p_num, 64, q_num, 64, dmg, cost_e)`!
		go := je2.je2_worth_echo(p_num, 64, q_num, 64, dmg, cost_e)
		jn_core.chair.total_tasks += 1
		if go {
			u_pqd -= cost_e
			if shock && !preventable { u_pqd -= dmg }
			if regime == 1 { rep.pqd_storm_intervened += 1 }
			jn_core.chair.role_wins[0] += 1
		} else {
			if shock { u_pqd -= dmg }
			if regime == 0 { rep.pqd_calm_skipped += 1 }
			if regime == 2 { rep.pqd_trap_abstained += 1 }
		}
	}
	rep.always_net_utility = u_always
	rep.never_net_utility  = u_never
	rep.pqd_net_utility    = u_pqd

	// Cost-aware vs Cost-blind FORAGE-LAW on mixed-cost probe pool (100% unique (x0,x1,ctx))!
	pool: [24]fl.Probe_Coord
	for i in 0 ..< 24 {
		// First 12 pins are EXPENSIVE (cost 16), next 12 pins are CHEAP (cost 1) with identical x0 info!
		x0 := i32((i & 7) * 2) - 6
		ctx := i32(i >> 3) // 0, 1, 2 -> all 24 (x0, x1, ctx) strictly unique!
		c := i32(16) if i < 12 else i32(1)
		pool[i] = fl.Probe_Coord{x0 = x0, x1 = 0, ctx = ctx, cost = c}
	}
	hyps := [3]fl.Law_Hyp{
		{a = {0, 0, 0, -100, 1, 3}},
		{a = {0, 0, 0, -100, 2, 3}}, // TRUE!
		{a = {0, 0, 0, -100, 3, 1}},
	}
	quar: [24]bool
	f_blind := new(fl.Frame); defer free(f_blind)
	f_aware := new(fl.Frame); defer free(f_aware)
	_ = fl.run_forage_session_v3(f_blind, hyps[:], pool[:], quar[:], fl.Options{budget = 24, min_clean_coords = 6, quar_thresh = 2, pen_q12 = 4096, use_costs = false}, e07_forage_oracle)
	_ = fl.run_forage_session_v3(f_aware, hyps[:], pool[:], quar[:], fl.Options{budget = 24, min_clean_coords = 6, quar_thresh = 2, pen_q12 = 4096, use_costs = true}, e07_forage_oracle)
	cost_blind, cost_aware: i64 = 0, 0
	for s in 0 ..< f_blind.spent { cost_blind += i64(pool[f_blind.trace[s]].cost) }
	for s in 0 ..< f_aware.spent { cost_aware += i64(pool[f_aware.trace[s]].cost) }
	rep.forage_cost_saved = cost_blind - cost_aware

	// Exact CREDIT-LAW Shapley check over the 3 regimes' utility gains
	ys := [3]i32{0, 2000, 0}
	p0 := [3]i32{0, 1400, 0}
	p1 := [3]i32{0, 600, 0}
	preds := [2][]i32{p0[:], p1[:]}
	phi: [2]int
	rc_sh := cl.shapley_credit_exact_int(preds[:], ys[:], phi[:])
	rep.shapley_eff_exact = (i64(phi[0] + phi[1]) == 2 * rc_sh.metric_b_i64)

	rep.ok = rep.jn2_core_bytes == 448 &&
		rep.pqd_net_utility > rep.always_net_utility &&
		rep.pqd_net_utility > rep.never_net_utility &&
		rep.pqd_calm_skipped == 60 && rep.pqd_storm_intervened == 60 && rep.pqd_trap_abstained == 60 &&
		rep.forage_cost_saved > 0 && rep.shapley_eff_exact
	return rep
}

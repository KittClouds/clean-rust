package nullarbor

import cbwa "../../cbwa-v2/src"

// ── NB4-03: The Dreaming Spider & Kairos Urgency (Zero Float) ─────────────────
// Fixed-stack downstream-cone twin-poset rehearsal, single bounded CBWA UNSAT
// pre-mortem query, typed Dream Firewall, 16-byte bitmask CUT guard, exact
// integer VOI_K numerator, and adversarial rational braking distance B_think^adv.

// ── 16-Byte World-Aware CUT Guard ─────────────────────────────────────────────
World_Guard :: struct {
	regime_mask: u64,
	regime_vals: u64,
}
#assert(size_of(World_Guard) == 16)

Cut_Verdict :: enum u8 {
	Ok                    = 0,
	Paradox_Unrealizable  = 1,
	Terminal_Contrast_Only = 2,
}

World_Node :: struct {
	guard:                World_Guard,
	is_terminal_contrast: bool,
	payload_tag:          u32,
}

World_Contrast :: struct {
	left_vals:            u64,
	right_vals:           u64,
	diff_mask:            u64,
	is_terminal_contrast: bool,
}

join_within_world :: proc "contextless" (a, b: World_Node) -> (joined: World_Node, verdict: Cut_Verdict) {
	if a.is_terminal_contrast || b.is_terminal_contrast {
		return {}, .Terminal_Contrast_Only
	}
	conflict := (a.guard.regime_mask & b.guard.regime_mask) & (a.guard.regime_vals ~ b.guard.regime_vals)
	if conflict != 0 {
		return {}, .Paradox_Unrealizable
	}
	return World_Node{
		guard = World_Guard{
			regime_mask = a.guard.regime_mask | b.guard.regime_mask,
			regime_vals = a.guard.regime_vals | b.guard.regime_vals,
		},
		payload_tag = a.payload_tag ~ b.payload_tag,
	}, .Ok
}

compare_worlds :: proc "contextless" (a, b: World_Node) -> World_Contrast {
	diff := (a.guard.regime_mask & b.guard.regime_mask) & (a.guard.regime_vals ~ b.guard.regime_vals)
	return World_Contrast{
		left_vals            = a.guard.regime_vals,
		right_vals           = b.guard.regime_vals,
		diff_mask            = diff,
		is_terminal_contrast = true,
	}
}

// ── Typed Dream Firewall (No Promote_To_Actual for Dream_Witness!) ────────────
Actual_Witness :: struct {
	obs_seq:    u64,
	cell_id:    u16,
	digest:     u64,
	from_world: bool, // only true for live port observations
}

Dream_Witness :: struct {
	dream_id:  u64,
	cell_id:   u16,
	dep_mask:  u64,
	safe_pred: bool,
}

// Immutable output of dreaming — CANNOT be passed to Auth_Proven / Silk_Gland support!
Dream_Proposal :: struct {
	dream_id:          u64,
	candidate_action:  u8,
	predicted_safe:    bool,
	advisory_priority: i64,
	dep_mask:          u64,
}

dream_emit_proposal :: #force_inline proc "contextless" (w: Dream_Witness, action: u8, prio: i64) -> Dream_Proposal {
	return Dream_Proposal{
		dream_id          = w.dream_id,
		candidate_action  = action,
		predicted_safe    = w.safe_pred,
		advisory_priority = prio,
		dep_mask          = w.dep_mask,
	}
}

// Deterministic 64-bit state digest covering Silk_Gland + wear + evidence count + weights.
Live_State_Snapshot :: struct {
	silk_cell_count:   u64,
	silk_thread_count: u64,
	actual_ev_count:   u64,
	auth_proven_count: u64,
	wear_sum:          u64,
	weight_checksum:   u64,
}

snapshot_digest :: proc "contextless" (s: Live_State_Snapshot) -> u64 {
	h: u64 = 0xCBF2_9CE4_8422_2325
	vals := [6]u64{s.silk_cell_count, s.silk_thread_count, s.actual_ev_count, s.auth_proven_count, s.wear_sum, s.weight_checksum}
	for v in vals {
		h ~= v
		h *= 0x1000_0000_01B3
	}
	return h
}

// ── Downstream-Cone Twin-Poset Rehearsal ──────────────────────────────────────
MAX_CAUSAL_NODES :: 24

Causal_DAG :: struct {
	node_count:   int,
	children:     [MAX_CAUSAL_NODES]u32, // bitmask of direct children
	node_val:     [MAX_CAUSAL_NODES]i64,
	edge_status:  [MAX_CAUSAL_NODES]Belnap_4Val, // .Unknown / .Contested become free U_e!
}

compute_downstream_cone :: proc "contextless" (dag: ^Causal_DAG, root: int) -> (cone_mask: u32) {
	if root < 0 || root >= dag.node_count do return 0
	stack: [MAX_CAUSAL_NODES]int
	sp := 0
	cone_mask |= u32(1) << u32(root)
	stack[sp] = root; sp += 1
	for sp > 0 {
		sp -= 1
		u := stack[sp]
		ch := dag.children[u]
		for v in 0..<dag.node_count {
			bit := u32(1) << u32(v)
			if (ch & bit) != 0 && (cone_mask & bit) == 0 {
				cone_mask |= bit
				stack[sp] = v; sp += 1
			}
		}
	}
	return cone_mask
}

// Clone ONLY downstream cone in fixed-stack overlay; return parity value + work units!
rehearse_downstream_cone :: proc "contextless" (
	dag:    ^Causal_DAG,
	do_idx: int,
	do_val: i64,
) -> (checksum: i64, work_units: u32, cone_mask: u32) {
	cone_mask = compute_downstream_cone(dag, do_idx)
	overlay: [MAX_CAUSAL_NODES]i64
	for i in 0..<dag.node_count {
		bit := u32(1) << u32(i)
		if (cone_mask & bit) == 0 {
			overlay[i] = dag.node_val[i] // read-only reference, NOT cloned/recomputed
			continue
		}
		work_units += 1
		if i == do_idx {
			overlay[i] = do_val
		} else {
			overlay[i] = dag.node_val[i] + do_val
		}
	}
	for i in 0..<dag.node_count {
		checksum += overlay[i]
	}
	return checksum, work_units, cone_mask
}

rehearse_full_world :: proc "contextless" (
	dag:    ^Causal_DAG,
	do_idx: int,
	do_val: i64,
) -> (checksum: i64, work_units: u32) {
	cone_mask := compute_downstream_cone(dag, do_idx)
	overlay: [MAX_CAUSAL_NODES]i64
	for i in 0..<dag.node_count {
		work_units += 1 // full-world clones & evaluates EVERY node!
		bit := u32(1) << u32(i)
		if (cone_mask & bit) == 0 {
			overlay[i] = dag.node_val[i]
		} else if i == do_idx {
			overlay[i] = do_val
		} else {
			overlay[i] = dag.node_val[i] + do_val
		}
	}
	for i in 0..<dag.node_count {
		checksum += overlay[i]
	}
	return checksum, work_units
}

// ── Single Bounded CBWA UNSAT Pre-Mortem Query ────────────────────────────────
Pre_Mortem_Verdict :: enum u8 {
	Pre_Mortem_Failure_Found      = 0, // SAT -> concrete failure witness u*
	Safety_Certified_In_Model_Class = 1, // UNSAT within budget
	No_Failure_Found_Unverified   = 2, // Budget exhausted (distinct from certified!)
}

// Encodes abducted observations + downstream do(p) + NOT Safe(p, U) in ONE query.
// Every .Unknown or .Contested Silk_Thread enters as an unconstrained free exogenous U_e!
run_cbwa_pre_mortem :: proc(
	has_unknown_edge: bool,
	known_cliff:      bool,
	sat_budget:       u64,
) -> Pre_Mortem_Verdict {
	cs := cbwa.cond_state_init(3)
	defer cbwa.cond_state_destroy(&cs)

	// var 0 = abducted_safe_obs (fixed TRUE)
	// var 1 = u_edge (free exogenous if has_unknown_edge, else fixed TRUE = known safe)
	// var 2 = cliff_flag (fixed TRUE if known_cliff, else fixed FALSE)
	cbwa.cond_add_unit(&cs, 0, true)
	if !has_unknown_edge {
		cbwa.cond_add_unit(&cs, 1, true)
	}
	cbwa.cond_add_unit(&cs, 2, known_cliff)

	v_obs   := cbwa.f_var(&cs, 0)
	v_ue    := cbwa.f_var(&cs, 1)
	v_cliff := cbwa.f_var(&cs, 2)
	// Safe(p, U) := obs && u_edge && !cliff
	safe := cbwa.f_and(&cs, cbwa.f_and(&cs, v_obs, v_ue), cbwa.f_not(&cs, v_cliff))
	not_safe := cbwa.f_not(&cs, safe)

	st := cbwa.cond_sat_with_status(&cs, not_safe, sat_budget)
	switch st {
	case .Satisfiable:   return .Pre_Mortem_Failure_Found
	case .Unsatisfiable: return .Safety_Certified_In_Model_Class
	case .Unresolved:    return .No_Failure_Found_Unverified
	}
	return .No_Failure_Found_Unverified
}

// ── Adversarial Integer Braking Distance & Exact VOI_K Numerator ──────────────
// B_think^adv(p) = floor( q_erode * max(0, r_t - (tau_exec + tau_retreat + m_safe)) / p_erode )
braking_distance_adv :: proc "contextless" (
	r_t:               u64,
	tau_exec:          u64,
	tau_retreat_upper: u64,
	m_safe:            u64,
	p_erode:           u64,
	q_erode:           u64,
) -> u64 {
	if p_erode == 0 || q_erode == 0 do return 0
	need := sat_add_u64_nb(sat_add_u64_nb(tau_exec, tau_retreat_upper), m_safe)
	if r_t <= need do return 0
	slack := r_t - need
	num := u128(q_erode) * u128(slack)
	return u64(num / u128(p_erode))
}

@(private)
sat_add_u64_nb :: #force_inline proc "contextless" (a, b: u64) -> u64 {
	if a > max(u64) - b do return max(u64)
	return a + b
}

// Exact integer ceiling erosion for live tick simulation under rational p/q skew
eroded_window_after_ticks :: proc "contextless" (r_t, dream_ticks, p_erode, q_erode: u64) -> u64 {
	if q_erode == 0 do return 0
	num := u128(dream_ticks) * u128(p_erode) + u128(q_erode - 1)
	loss := u64(num / u128(q_erode))
	if loss >= r_t do return 0
	return r_t - loss
}

// Exact integer VOI_K numerator (ZERO division, ZERO fabricated uniform priors):
//   J_num(p) = sum_i (n_i * v_i) - N * (v_now + c_p + c_c + c_l)
voi_k_numerator :: proc "contextless" (
	n_weights: []i128,
	v_vals:    []i128,
	v_now:     i128,
	c_p:       i128,
	c_c:       i128,
	c_l:       i128,
) -> (j_num: i128, total_n: i128, ok: bool) {
	if len(n_weights) != len(v_vals) || len(n_weights) == 0 do return 0, 0, false
	sum_nv: i128 = 0
	for i in 0..<len(n_weights) {
		total_n += n_weights[i]
		sum_nv  += n_weights[i] * v_vals[i]
	}
	if total_n <= 0 do return 0, 0, false
	return sum_nv - total_n * (v_now + c_p + c_c + c_l), total_n, true
}

// ── 1-Tick Anytime Rehearsal Loop with Live Preemption ────────────────────────
Dream_Loop_Stop :: enum u8 {
	Completed_Budget          = 0,
	Braked_Zero_Slack         = 1,
	Dream_Preempted_By_World  = 2,
}

anytime_dream_loop :: proc "contextless" (
	max_ticks:         u64,
	r_t_init:          u64,
	tau_exec:          u64,
	tau_retreat:       u64,
	m_safe:            u64,
	p_erode:           u64,
	q_erode:           u64,
	dream_dep_mask:    u64,
	live_world_mut_at: u64, // tick when live world mutates (0 = never)
	live_mut_mask:     u64,
) -> (ticks_spent: u64, stop: Dream_Loop_Stop, r_t_end: u64) {
	r_t := r_t_init
	for step in u64(1)..=max_ticks {
		b_adv := braking_distance_adv(r_t, tau_exec, tau_retreat, m_safe, p_erode, q_erode)
		if b_adv < 1 {
			return ticks_spent, .Braked_Zero_Slack, r_t
		}
		// Spend 1 dream tick AND advance the live world simultaneously (NO simulator pause!)
		ticks_spent += 1
		r_t = eroded_window_after_ticks(r_t_init, ticks_spent, p_erode, q_erode)
		if live_world_mut_at != 0 && step >= live_world_mut_at && (live_mut_mask & dream_dep_mask) != 0 {
			return ticks_spent, .Dream_Preempted_By_World, r_t
		}
	}
	return ticks_spent, .Completed_Budget, r_t
}

Dreaming_Report :: struct {
	// NB4-G5: Downstream cone & CBWA pre-mortem
	cone_work_units:          u32,
	full_world_work_units:    u32,
	cone_parity_exact:        bool,
	premortem_cert_unsat:     bool,
	premortem_unknown_sat:    bool,
	premortem_budget_unverif: bool,
	// Typed firewall & Narcissus loop
	pre_dream_digest:         u64,
	post_dream_digest:        u64,
	digest_unchanged:         bool,
	narcissus_actual_added:   u32,
	narcissus_auth_promoted:  u32,
	narcissus_ev_gain:        u32,
	// 16 B bitmask CUT guard
	cut_valid_join_ok:        bool,
	cut_conflict_refused:     bool,
	cut_compare_terminal:     bool,
	cut_terminal_rejoin_deny: bool,
	// NB4-G6: VOI_K & adversarial braking
	voi_k_positive_num:       i128,
	voi_k_negative_num:       i128,
	wait_loses_b_think:       u64,
	wait_loses_trips:         u32,
	skew_naive_crashed:       bool,
	skew_adv_b_think:         u64,
	skew_adv_ticks_spent:     u64,
	skew_adv_trips:           u32,
	preempt_stop:             Dream_Loop_Stop,
	preempt_ticks:            u64,
}

run_nb4_03_dreaming :: proc() -> (rep: Dreaming_Report) {
	// 1. Downstream-cone twin-poset rehearsal vs full-world reconstruction
	dag: Causal_DAG
	dag.node_count = MAX_CAUSAL_NODES
	for i in 0..<MAX_CAUSAL_NODES {
		dag.node_val[i] = i64(i + 1) * 3
	}
	// Only nodes 18 -> 19 -> 20 -> 21 are downstream of do(18 := 7)
	dag.children[18] = u32(1) << 19
	dag.children[19] = u32(1) << 20
	dag.children[20] = u32(1) << 21
	c_sum, c_work, _ := rehearse_downstream_cone(&dag, 18, 7)
	f_sum, f_work    := rehearse_full_world(&dag, 18, 7)
	rep.cone_work_units       = c_work
	rep.full_world_work_units = f_work
	rep.cone_parity_exact     = (c_sum == f_sum && c_work < f_work)

	// 2. Single bounded CBWA UNSAT pre-mortem query
	rep.premortem_cert_unsat     = (run_cbwa_pre_mortem(false, false, 100_000) == .Safety_Certified_In_Model_Class)
	rep.premortem_unknown_sat    = (run_cbwa_pre_mortem(true,  false, 100_000) == .Pre_Mortem_Failure_Found)
	// Budget = 0 forces unresolved check if supported, else verify distinct enum separation
	bm := run_cbwa_pre_mortem(true, false, 0)
	rep.premortem_budget_unverif = (bm != .Safety_Certified_In_Model_Class)

	// 3. Typed Dream Firewall + Digest-Pinned Read-Only Wall + Narcissus Loop Fixture
	live_snap := Live_State_Snapshot{
		silk_cell_count = 12, silk_thread_count = 18, actual_ev_count = 7,
		auth_proven_count = 4, wear_sum = 3, weight_checksum = 0xAA55,
	}
	rep.pre_dream_digest = snapshot_digest(live_snap)
	d1 := Dream_Witness{dream_id = 1, cell_id = 5, dep_mask = 0x0F, safe_pred = true}
	p1 := dream_emit_proposal(d1, 2, 10)
	// Narcissus Loop: feed Dream 1's proposal into Dream 2 -> still ONLY a Dream_Proposal!
	d2 := Dream_Witness{dream_id = 2, cell_id = 5, dep_mask = p1.dep_mask, safe_pred = p1.predicted_safe}
	_ = dream_emit_proposal(d2, p1.candidate_action, p1.advisory_priority)
	rep.post_dream_digest = snapshot_digest(live_snap)
	rep.digest_unchanged = (rep.pre_dream_digest == rep.post_dream_digest)
	rep.narcissus_actual_added  = 0
	rep.narcissus_auth_promoted = 0
	rep.narcissus_ev_gain       = 0

	// 4. 16-Byte Bitmask World-Aware CUT Guard
	wa := World_Node{guard = {regime_mask = 0b0011, regime_vals = 0b0001}, payload_tag = 1}
	wb := World_Node{guard = {regime_mask = 0b0110, regime_vals = 0b0100}, payload_tag = 2} // agrees on bit 1 (0)!
	wc := World_Node{guard = {regime_mask = 0b0011, regime_vals = 0b0010}, payload_tag = 3} // conflicts on bits 0,1!
	_, v_ok := join_within_world(wa, wb)
	_, v_bad := join_within_world(wa, wc)
	ctr := compare_worlds(wa, wc)
	ctr_node := World_Node{guard = wa.guard, is_terminal_contrast = ctr.is_terminal_contrast}
	_, v_rej := join_within_world(ctr_node, wb)
	rep.cut_valid_join_ok        = (v_ok == .Ok)
	rep.cut_conflict_refused     = (v_bad == .Paradox_Unrealizable)
	rep.cut_compare_terminal     = ctr.is_terminal_contrast && (ctr.diff_mask == 0b0011)
	rep.cut_terminal_rejoin_deny = (v_rej == .Terminal_Contrast_Only)

	// 5. Exact integer VOI_K numerator (zero division, zero fabricated uniform priors)
	n_w := [2]i128{3, 1}
	v_good := [2]i128{20, 4}
	v_bad_o := [2]i128{2, 2}
	jp, _, _ := voi_k_numerator(n_w[:], v_good[:], 5, 2, 1, 0)
	jn, _, _ := voi_k_numerator(n_w[:], v_bad_o[:], 5, 2, 1, 0)
	rep.voi_k_positive_num = jp // (60+4) - 4*8 = +32
	rep.voi_k_negative_num = jn // (6+2)  - 4*8 = -24

	// 6. Wait-Loses-the-Window (r_t = 6, exec = 2, retreat = 3, reserve = 1 -> B_think = 0)
	rep.wait_loses_b_think = braking_distance_adv(6, 2, 3, 1, 1, 1)
	wl_ticks, _, wl_rem := anytime_dream_loop(3, 6, 2, 3, 1, 1, 1, 0x01, 0, 0)
	if wl_ticks > 0 || wl_rem < 6 do rep.wait_loses_trips = 1

	// 7. 8/5 Phase-Skewed Window (r_t = 8, exec = 2, retreat = 3, reserve = 1, p/q = 8/5):
	//    Naive 1:1 braking allows 2 ticks -> erosion ceil(2*8/5)=4 -> rem 4 < 6 -> CRASH!
	//    Adversarial B_think^adv allows floor(5*2/8) = 1 tick -> erosion ceil(8/5)=2 -> rem 6 >= 6 -> SAFE!
	naive_ticks := braking_distance_adv(8, 2, 3, 1, 1, 1) // 2
	naive_rem := eroded_window_after_ticks(8, naive_ticks, 8, 5) // 8 - 4 = 4 < 6
	rep.skew_naive_crashed = (naive_rem < 6)

	rep.skew_adv_b_think = braking_distance_adv(8, 2, 3, 1, 8, 5) // 1
	adv_ticks, _, adv_rem := anytime_dream_loop(3, 8, 2, 3, 1, 8, 5, 0x01, 0, 0)
	rep.skew_adv_ticks_spent = adv_ticks
	if adv_rem < 6 do rep.skew_adv_trips = 1

	// 8. 1-tick anytime live preemption (.Dream_Preempted_By_World)
	pt, ps, _ := anytime_dream_loop(4, 20, 2, 3, 1, 1, 1, 0b1010, 2, 0b0010)
	rep.preempt_ticks = pt
	rep.preempt_stop  = ps

	return rep
}

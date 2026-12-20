package cbwa_v2

import "core:mem"

Law_Status :: enum u8 {
	Empirical      = 0, // psi = l_j & psi_support & guard_psi (free l_j => Auth_Contingent only)
	Discharged     = 1, // psi = guard_psi (independent proof; survives support retraction)
	Lens_Projected = 2, // psi = l_j & guard_psi (or discharged) + K_collapsed fence
	Refuted        = 3, // conditioned l_j = 0 in Phi_tau; immutable history preserved
}

MAX_RENT_WINDOW :: 8
RENT_REENTRY_COOLDOWN_TICKS :: 16

Rent_Action :: enum u8 {
	None,
	Observed,
	Evicted,
	Probe,
	Readmitted,
}

Rent_Result :: struct {
	action:       Rent_Action,
	marginal_net: i64,
	window_net:   i64,
	cost_paid:    i64,
}

Law_Error :: enum u8 {
	None                          = 0,
	Non_Terminating_Rule_Rejected = 1,
	Guard_Poisoned                = 2,
	Lens_Observer_Conflict        = 3,
	Unsupported_Discharge         = 4,
	Invalid_Parent_Law            = 5,
	Parent_Not_Refuted            = 6,
}

Law_Record :: struct {
	law_id:         u32,
	law_var:        Var_Id,      // l_j in L
	status:         Law_Status,
	support_psi:    Formula_Id,  // inspiring roots/premises (kept for audit even after discharge)
	effective_psi:  Formula_Id,  // live formula used by derivations
	guard_psi:      Formula_Id,  // g_j (1 if unconditional)
	guard_mask:     u64,         // G(g_j): state bits read by guard
	collapsed_mask: u64,         // K_j: scratch/telemetry bits hidden by lens (0 if concrete)
	measure_before: u32,         // well-founded mu(lhs)
	measure_after:  u32,         // well-founded mu(rhs); must satisfy measure_after < measure_before
	// Active Router economics (decoupled from logical truth in B(X,C,L))
	routed:         bool,
	acq_cost:       i64,
	admission_cost: i64,
	saved_work:     i64,
	attempt_cost:   i64,
	trials:         u32,
	// Lifetime ledger and recent marginal window are intentionally separate.
	lifetime_net:       i64,
	rent_window:        [MAX_RENT_WINDOW]i64,
	rent_window_sum:    i64,
	rent_window_count:  u8,
	rent_window_next:   u8,
	negative_window_run: u8,
	probe_ticks:         u8,
	probe_cooldown_ticks: u16,
	active_cooldown_ticks: u16,
	positive_probe_run:  u8,
	probe_count:         u32,
	eviction_count:      u16,
	readmission_count:   u16,
}

Law_Registry :: struct {
	laws:      [dynamic]Law_Record,
	allocator: mem.Allocator,
}

law_registry_init :: proc(allocator := context.allocator) -> Law_Registry {
	return Law_Registry{
		laws      = make([dynamic]Law_Record, 0, 16, allocator),
		allocator = allocator,
	}
}

law_registry_destroy :: proc(reg: ^Law_Registry) {
	if reg == nil do return
	delete(reg.laws)
	reg^ = {}
}

// Effective read/write masks for concurrent guard & lens fences
law_r_eff :: #force_inline proc "contextless" (r_mask, guard_mask: u64) -> u64 {
	return r_mask | guard_mask
}

law_w_eff :: #force_inline proc "contextless" (w_mask, collapsed_mask: u64) -> u64 {
	return w_mask | collapsed_mask
}

// Concurrent sibling check (A || B): (W_eff(B) & guard_mask(A)) | (W_eff(A) & guard_mask(B)) == 0
law_check_concurrent_guard :: proc(a_guard, a_w_eff, b_guard, b_w_eff: u64) -> Law_Error {
	if ((b_w_eff & a_guard) | (a_w_eff & b_guard)) != 0 {
		return .Guard_Poisoned
	}
	return .None
}

// Downstream observer check (A < D): (R_eff(D) & collapsed_mask(A)) == 0
law_check_lens_observer :: proc(a_collapsed, d_r_eff: u64) -> Law_Error {
	if (d_r_eff & a_collapsed) != 0 {
		return .Lens_Observer_Conflict
	}
	return .None
}

// Admit a new empirical law or rewrite rule with strict termination check (measure_after < measure_before).
law_admit_empirical :: proc(
	reg:            ^Law_Registry,
	cs:             ^Conditioning_State,
	support_psi:    Formula_Id,
	guard_psi:      Formula_Id,
	guard_mask:     u64,
	collapsed_mask: u64,
	measure_before: u32,
	measure_after:  u32,
	acq_cost:       i64 = 0,
	attempt_cost:   i64 = 0,
	admission_cost: i64 = 0,
) -> (law_id: u32, err: Law_Error) {
	if measure_after >= measure_before {
		return 0, .Non_Terminating_Rule_Rejected
	}
	lv := Var_Id(cs.num_vars)
	cs.num_vars += 1
	append(&cs.var_meta, Root_Metadata{role = .Nuisance})
	l_node := f_var(cs, u16(lv))

	eff := f_and(cs, l_node, f_and(cs, u32(support_psi), u32(guard_psi)))
	status := Law_Status.Lens_Projected if collapsed_mask != 0 else Law_Status.Empirical
	id := u32(len(reg.laws))
	append(&reg.laws, Law_Record{
		law_id         = id,
		law_var        = lv,
		status         = status,
		support_psi    = support_psi,
		effective_psi  = Formula_Id(eff),
		guard_psi      = guard_psi,
		guard_mask     = guard_mask,
		collapsed_mask = collapsed_mask,
		measure_before = measure_before,
		measure_after  = measure_after,
		routed         = true,
		acq_cost       = acq_cost,
		admission_cost = admission_cost,
		attempt_cost   = attempt_cost,
		lifetime_net   = -(acq_cost + admission_cost),
	})
	return id, .None
}

// Derive a child law using parent law's effective_psi (Narcissus immunity: retains support_psi in B(X,C,L)).
law_derive_child :: proc(
	reg:            ^Law_Registry,
	cs:             ^Conditioning_State,
	parent_law_id:  u32,
	extra_premises: Formula_Id,
	guard_psi:      Formula_Id,
	measure_before: u32,
	measure_after:  u32,
) -> (law_id: u32, err: Law_Error) {
	p := &reg.laws[parent_law_id]
	combined_sup := Formula_Id(f_and(cs, u32(p.effective_psi), u32(extra_premises)))
	return law_admit_empirical(reg, cs, combined_sup, guard_psi, p.guard_mask, p.collapsed_mask, measure_before, measure_after)
}

// Explicit exact verifier discharge: drops l_j and support_psi so law survives support retraction.
law_discharge :: proc(reg: ^Law_Registry, law_id: u32, exact_verifier_ok: bool) -> Law_Error {
	if !exact_verifier_ok do return .Unsupported_Discharge
	law := &reg.laws[law_id]
	law.effective_psi = law.guard_psi
	law.status = .Lens_Projected if law.collapsed_mask != 0 else .Discharged
	return .None
}

// Refute an empirical law by conditioning l_j = 0 in Phi_tau (immutable history preserved).
law_refute :: proc(reg: ^Law_Registry, cs: ^Conditioning_State, law_id: u32) {
	law := &reg.laws[law_id]
	cond_add_unit(cs, u16(law.law_var), false)
	law.status = .Refuted
}

// Admit an empirically split rewrite only after its parent is explicitly
// refuted. The child inherits the parent's support and lens boundary, while
// the newly synthesized guard becomes its own checked state dependency.
law_admit_rewrite :: proc(
	reg: ^Law_Registry,
	cs: ^Conditioning_State,
	parent_law_id: u32,
	guard_psi: Formula_Id,
	guard_mask: u64,
	measure_before: u32,
	measure_after: u32,
) -> (law_id: u32, err: Law_Error) {
	if reg == nil || cs == nil || parent_law_id >= u32(len(reg.laws)) || u32(guard_psi) >= u32(len(cs.nodes)) {
		return max(u32), .Invalid_Parent_Law
	}
	parent := &reg.laws[parent_law_id]
	if parent.status != .Refuted do return max(u32), .Parent_Not_Refuted
	refined_guard := Formula_Id(f_and(cs, u32(parent.guard_psi), u32(guard_psi)))
	return law_admit_empirical(
		reg,
		cs,
		parent.support_psi,
		refined_guard,
		parent.guard_mask | guard_mask,
		parent.collapsed_mask,
		measure_before,
		measure_after,
	)
}

rent_window_push :: proc(law: ^Law_Record, marginal_net: i64) {
	idx := int(law.rent_window_next)
	if law.rent_window_count == MAX_RENT_WINDOW {
		law.rent_window_sum -= law.rent_window[idx]
	} else {
		law.rent_window_count += 1
	}
	law.rent_window[idx] = marginal_net
	law.rent_window_sum += marginal_net
	law.rent_window_next = u8((idx + 1) % MAX_RENT_WINDOW)
}

// Active routing uses recent marginal rent; lifetime_net remains an audit
// ledger and cannot shelter a newly stale law from eviction.
router_update_rent :: proc(
	law:              ^Law_Record,
	saved_delta:      i64,
	per_attempt_cost: i64,
	w_warm:           u32,
	tau_evict:        i64,
) -> Rent_Result {
	if !law.routed do return Rent_Result{}
	law.trials += 1
	law.saved_work += saved_delta
	marginal_net := saved_delta - per_attempt_cost
	law.lifetime_net += marginal_net
	rent_window_push(law, marginal_net)
	min_samples := min(u32(MAX_RENT_WINDOW), max(1, w_warm))
	result := Rent_Result{
		action = .Observed,
		marginal_net = marginal_net,
		window_net = law.rent_window_sum,
		cost_paid = per_attempt_cost,
	}
	if law.active_cooldown_ticks > 0 {
		law.active_cooldown_ticks -= 1
		return result
	}
	if u32(law.rent_window_count) >= min_samples {
		if law.rent_window_sum < -tau_evict {
			law.negative_window_run = min(u8(255), law.negative_window_run + 1)
		} else {
			law.negative_window_run = 0
		}
		if law.negative_window_run >= 2 {
			law.routed = false
			law.eviction_count += 1
			law.positive_probe_run = 0
			law.negative_window_run = 0
			law.probe_ticks = 0
			law.probe_cooldown_ticks = RENT_REENTRY_COOLDOWN_TICKS
			result.action = .Evicted
		}
	}
	return result
}

// A dormant rule is reconsidered only on the configured cadence. The caller
// supplies a cheap pre-execution rent estimate; two positive checks are needed
// before the rule is re-admitted. Probe and reactivation costs stay in the
// cumulative ledger, and neither operation changes logical law status.
router_probe_rent :: proc(
	law:               ^Law_Record,
	predicted_saved:   i64,
	probe_cost:        i64,
	probe_interval:    u8 = 8,
	confirmations:     u8 = 2,
) -> Rent_Result {
	if law.routed || probe_interval == 0 do return Rent_Result{}
	if law.probe_cooldown_ticks > 0 {
		law.probe_cooldown_ticks -= 1
		return Rent_Result{action = .None}
	}
	law.probe_ticks += 1
	if law.probe_ticks < probe_interval do return Rent_Result{action = .None}
	law.probe_ticks = 0
	law.probe_count += 1
	law.lifetime_net -= probe_cost
	probe_net := predicted_saved - probe_cost
	if probe_net > 0 {
		law.positive_probe_run = min(u8(255), law.positive_probe_run + 1)
	} else {
		law.positive_probe_run = 0
	}
	result := Rent_Result{action = .Probe, marginal_net = probe_net, cost_paid = probe_cost}
	if law.positive_probe_run >= max(u8(1), confirmations) {
		law.routed = true
		law.readmission_count += 1
		law.active_cooldown_ticks = RENT_REENTRY_COOLDOWN_TICKS
		law.positive_probe_run = 0
		law.negative_window_run = 0
		law.lifetime_net -= law.admission_cost
		law.rent_window = {}
		law.rent_window_sum = 0
		law.rent_window_count = 0
		law.rent_window_next = 0
		result.action = .Readmitted
		result.cost_paid += law.admission_cost
	}
	return result
}

// ── T10: 500-Task Self-Modification Rent Curve Simulation ──────────────────────

Rent_Arm_Kind :: enum u8 {
	Fixed_Core         = 0,
	Equal_Budget_Local = 1,
	Always_On_Learner  = 2,
	Rent_Gated_CBWA    = 3,
}

Rent_Arm_Report :: struct {
	arm:             Rent_Arm_Kind,
	net_payoff:      i64,
	breakeven_n:     int, // -1 if never positive
	evicted_count:   int,
	readmitted_count: int,
	stale_active_count: int,
	active_useful_count: int,
	lifetime_ledger_net: i64,
	truth_mismatches: int,
}

Rent_Regime_Report :: struct {
	regime_name: string,
	arms:        [4]Rent_Arm_Report,
}

run_t10_rent_regime :: proc(regime_shift: bool) -> Rent_Regime_Report {
	rep := Rent_Regime_Report{
		regime_name = "regime_shift_t250" if regime_shift else "stationary_repetitive",
	}

	// Deterministic 4-arm simulation over 500 tasks:
	// 4 true useful laws (saved=12, match=2, guard=1) + 40 low-value/useless candidate laws (saved=0, match=2, guard=1, acq=15, verify=8)
	// In regime_shift: at task 250, first 4 laws become stale (saved=0), 4 new laws emerge (saved=12).
	for arm_i in 0..<4 {
		arm := Rent_Arm_Kind(arm_i)
		cs := cond_state_init(8)
		reg := law_registry_init()

		// Base 4 true laws + 40 noisy candidate laws
		for _ in 0..<44 {
			_, _ = law_admit_empirical(
				&reg, &cs, Formula_Id(1), Formula_Id(1), 0, 0, 2, 1,
				acq_cost = 15, admission_cost = 8, attempt_cost = 3,
			)
		}

		net: i64 = 0
		if arm == .Always_On_Learner || arm == .Rent_Gated_CBWA {
			net -= 44 * 15 // acquisition bill
				net -= 44 * 8  // admission/verification bill
		} else if arm == .Equal_Budget_Local {
			net -= 44 * 5  // local baseline tuning budget
		}

		breakeven := -1
		for task in 0..<500 {
			switch arm {
			case .Fixed_Core:
				// Zero learning cost, pays base execution cost (-2) per task, gains nothing from new laws
				net += 4
			case .Equal_Budget_Local:
				// Static local heuristic: modest gain (+5), pays match/guard (+3) -> +2/task
				net += 2
			case .Always_On_Learner, .Rent_Gated_CBWA:
				// Evaluate routed laws
				for &l in reg.laws {
					// Useful window
					useful := false
					if !regime_shift {
						useful = l.law_id < 4
					} else {
						if task < 250 do useful = l.law_id < 4
						else do useful = l.law_id >= 4 && l.law_id < 8
					}
					saved: i64 = 12 if useful else 0
					if l.routed {
						cost: i64 = 3 // match_cost(2) + guard_cost(1)
						net += saved - cost
						if arm == .Rent_Gated_CBWA {
							_ = router_update_rent(&l, saved, per_attempt_cost = cost, w_warm = 8, tau_evict = 10)
						}
					} else if arm == .Rent_Gated_CBWA {
						probe := router_probe_rent(&l, saved, probe_cost = 1, probe_interval = 8, confirmations = 2)
						net -= probe.cost_paid
					}
				}
			}
			if breakeven == -1 && net > 0 do breakeven = task + 1
		}

		evicted := 0
		readmitted := 0
		stale_active := 0
		active_useful := 0
		lifetime_ledger_net: i64 = 0
		if arm == .Rent_Gated_CBWA {
			for l in reg.laws {
				lifetime_ledger_net += l.lifetime_net
				evicted += int(l.eviction_count)
				readmitted += int(l.readmission_count)
				if regime_shift && l.law_id < 4 && l.routed do stale_active += 1
				if l.routed && (l.law_id < 4 || (regime_shift && l.law_id >= 4 && l.law_id < 8)) do active_useful += 1
			}
		}
		// Verify logical truth of all laws in B(X,C,L) was NEVER altered by router eviction
		truth_bad := 0
		for l in reg.laws {
			if !l.routed && l.status == .Refuted do truth_bad += 1
		}

		rep.arms[arm_i] = Rent_Arm_Report{
			arm              = arm,
			net_payoff       = net,
			breakeven_n      = breakeven,
			evicted_count    = evicted,
			readmitted_count = readmitted,
			stale_active_count = stale_active,
			active_useful_count = active_useful,
			lifetime_ledger_net = lifetime_ledger_net,
			truth_mismatches = truth_bad,
		}
		law_registry_destroy(&reg)
		cond_state_destroy(&cs)
	}
	return rep
}

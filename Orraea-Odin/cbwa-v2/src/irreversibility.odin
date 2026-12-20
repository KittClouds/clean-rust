package cbwa_v2

import "core:math"
import "core:math/bits"

MICROBITS_PER_BIT :: u64(1_000_000)

Irreversibility_Radius :: struct {
	undo_cost:               u64,
	undo_window_ticks:       u64,
	escaped_microbits_lower: u64,
	escaped_microbits_upper: u64,
}

RADIUS_EPISTEMIC :: Irreversibility_Radius{
	undo_cost = 0,
	undo_window_ticks = max(u64),
	escaped_microbits_lower = 0,
	escaped_microbits_upper = 0,
}

RADIUS_PHYSICAL :: Irreversibility_Radius{
	undo_cost = max(u64),
	undo_window_ticks = 0,
	escaped_microbits_lower = max(u64),
	escaped_microbits_upper = max(u64),
}

radius_valid :: #force_inline proc(radius: Irreversibility_Radius) -> bool {
	return radius.escaped_microbits_lower <= radius.escaped_microbits_upper
}

radius_leq :: #force_inline proc(a, b: Irreversibility_Radius) -> bool {
	return a.undo_cost <= b.undo_cost && a.undo_window_ticks >= b.undo_window_ticks &&
		a.escaped_microbits_upper <= b.escaped_microbits_upper
}

sat_add_u64 :: #force_inline proc(a, b: u64) -> u64 {
	if a > max(u64) - b do return max(u64)
	return a + b
}

radius_deadline :: #force_inline proc(committed_tick: u64, radius: Irreversibility_Radius) -> u64 {
	return sat_add_u64(committed_tick, radius.undo_window_ticks)
}

// Infinite windows use the explicit U64_MAX duration sentinel. A finite
// duration whose deadline saturates at U64_MAX still locks at that final tick.
radius_at_tick :: proc(committed_tick, now_tick: u64, base: Irreversibility_Radius) -> Irreversibility_Radius {
	out := base
	if base.undo_window_ticks == max(u64) || now_tick < committed_tick {
		out.undo_window_ticks = base.undo_window_ticks
		return out
	}
	deadline := radius_deadline(committed_tick, base)
	if now_tick >= deadline {
		out.undo_window_ticks = 0
	} else {
		out.undo_window_ticks = deadline - now_tick
	}
	return out
}

@(private)
norm_u128_to_f64 :: proc(value: u128, exponent: u32, round_up: bool) -> f64 {
	if exponent <= 52 do return math.ldexp(f64(u64(value)), -int(exponent))
	shift := exponent - 52
	hi := u64(value >> u128(shift))
	low_mask := (u128(1) << u128(shift)) - 1
	if round_up && (value & low_mask) != 0 do hi += 1
	return math.ldexp(f64(hi), -52)
}

// Outward-rounded log2(num/den) in microbits. Exact power-of-two ratios avoid
// floating point; non-exact lower and upper bounds receive a one-microbit pad.
ratio_log2_microbits :: proc(num, den: u128, round_up: bool) -> u64 {
	if num <= den || den == 0 do return 0
	ea := u32(127) - u32(bits.count_leading_zeros(num))
	eb := u32(127) - u32(bits.count_leading_zeros(den))
	diff := ea - eb
	if diff < 128 {
		shift := u128(diff)
		if den <= (~u128(0) >> shift) && (den << shift) == num {
			if u64(diff) > max(u64) / MICROBITS_PER_BIT do return max(u64)
			return u64(diff) * MICROBITS_PER_BIT
		}
	}
	ma := norm_u128_to_f64(num, ea, round_up)
	mb := norm_u128_to_f64(den, eb, !round_up)
	log_value := f64(diff) + math.log2(ma / mb)
	if log_value <= 0 {
		if round_up do return 1
		return 0
	}
	scaled := log_value * f64(MICROBITS_PER_BIT)
	if round_up {
		ceiling := math.ceil(scaled)
		if ceiling >= f64(max(u64) - 1) do return max(u64)
		return u64(ceiling) + 1
	}
	floor_value := math.floor(scaled)
	if floor_value <= 1 do return 0
	return u64(floor_value) - 1
}

Disclosure_Status :: enum u8 {
	Ok,
	Observer_Belief_Unsat,
	Observer_Prior_Contradicted,
	Disclosure_Bound_Unresolved,
	Secret_Disclosure_Blocked,
	Observer_Generation_Mismatch,
	Invalid_Count_Intervals,
	Invalid_Input,
}

Disclosure_Entropy :: struct {
	lower_microbits: u64,
	upper_microbits: u64,
	status:          Disclosure_Status,
}

disclosure_entropy_from_intervals :: proc(
	pre_lower, pre_upper: u128,
	post_lower, post_upper: u128,
) -> Disclosure_Entropy {
	if pre_lower > pre_upper || post_lower > post_upper || post_lower > pre_upper {
		return Disclosure_Entropy{lower_microbits = 0, upper_microbits = max(u64), status = .Invalid_Count_Intervals}
	}
	if pre_upper == 0 {
		return Disclosure_Entropy{lower_microbits = 0, upper_microbits = max(u64), status = .Observer_Belief_Unsat}
	}
	if post_upper == 0 {
		return Disclosure_Entropy{lower_microbits = 0, upper_microbits = max(u64), status = .Observer_Prior_Contradicted}
	}
	if post_lower == 0 {
		lower := u64(0)
		if pre_lower > post_upper do lower = ratio_log2_microbits(pre_lower, post_upper, false)
		return Disclosure_Entropy{lower_microbits = lower, upper_microbits = max(u64), status = .Disclosure_Bound_Unresolved}
	}
	// Chaining guarantees N_post <= N_pre. Tighten post's upper bound by that
	// known relation before taking the lower information bound.
	post_upper_bound := min(post_upper, pre_upper)
	upper := ratio_log2_microbits(pre_upper, post_lower, true)
	lower := u64(0)
	if pre_lower > post_upper_bound do lower = ratio_log2_microbits(pre_lower, post_upper_bound, false)
	if lower > upper do lower = upper
	return Disclosure_Entropy{lower_microbits = lower, upper_microbits = upper, status = .Ok}
}

Radius_Auth_Decision :: enum u8 {
	Allow_Committed,
	Allow_Sandbox_Probe,
	Hold_Require_Probe_Or_Escrow,
	Refuse_Irreversibility_Exceeded,
	Refuse_Secret_Disclosure,
	Refuse_Base_Denied,
	Invalid_Radius,
}

Radius_Auth_Result :: struct {
	decision:          Radius_Auth_Decision,
	probe_question_id: u32,
}

@(private)
probe_question_id_or_none :: #force_inline proc(plan: Probe_Plan) -> u32 {
	if plan.status == .Selected && plan.question_index >= 0 do return plan.question_id
	return max(u32)
}

authorize_with_radius :: proc(
	base: Auth_State,
	radius, mission_cap, sandbox_cap: Irreversibility_Radius,
	probe: Probe_Plan,
	secret_blocked: bool = false,
) -> Radius_Auth_Result {
	if !radius_valid(radius) || !radius_valid(mission_cap) || !radius_valid(sandbox_cap) {
		return Radius_Auth_Result{decision = .Invalid_Radius, probe_question_id = max(u32)}
	}
	if secret_blocked do return Radius_Auth_Result{decision = .Refuse_Secret_Disclosure, probe_question_id = max(u32)}
	switch base {
	case .Auth_Proven:
		if radius_leq(radius, mission_cap) do return Radius_Auth_Result{decision = .Allow_Committed, probe_question_id = max(u32)}
		return Radius_Auth_Result{decision = .Refuse_Irreversibility_Exceeded, probe_question_id = max(u32)}
	case .Auth_Contingent:
		if radius_leq(radius, sandbox_cap) && radius.escaped_microbits_upper == 0 {
			return Radius_Auth_Result{decision = .Allow_Sandbox_Probe, probe_question_id = probe_question_id_or_none(probe)}
		}
		return Radius_Auth_Result{decision = .Hold_Require_Probe_Or_Escrow, probe_question_id = probe_question_id_or_none(probe)}
	case .System_Contradiction, .Conflict_Quarantined, .Orphaned, .Solver_Unresolved:
		return Radius_Auth_Result{decision = .Refuse_Base_Denied, probe_question_id = max(u32)}
	}
	return Radius_Auth_Result{decision = .Refuse_Base_Denied, probe_question_id = max(u32)}
}

Observer_Belief_State :: struct {
	observer_id:      u32,
	belief_formula:   Formula_Id,
	history_generation: u32,
	revision:         u64,
}

observer_belief_init :: #force_inline proc(observer_id: u32, formula: Formula_Id, generation: u32 = 0) -> Observer_Belief_State {
	return Observer_Belief_State{observer_id = observer_id, belief_formula = formula, history_generation = generation}
}

Disclosure_Observation :: struct {
	event_id:    u32,
	feature_bit: u8,
	value:       bool,
}

Disclosure_Preview :: struct {
	status:                Disclosure_Status,
	observer_id:           u32,
	starting_revision:     u64,
	history_generation:    u32,
	proposed_formula:      Formula_Id,
	lower_microbits:       u64,
	upper_microbits:       u64,
	pre_count:             Model_Count_Bounds,
	post_count:            Model_Count_Bounds,
}

@(private)
disclosure_count_valid :: #force_inline proc(bounds: Model_Count_Bounds) -> bool {
	return bounds.status != .Invalid_Formula && bounds.lower <= bounds.upper
}

@(private)
disclosure_is_attested :: proc(
	ledger: ^Other_Mind_Ledger,
	events: []Cbwa_Event,
	observer_id: u32,
	observation: Disclosure_Observation,
	generation: u32,
) -> bool {
	if ledger == nil || observation.event_id >= u32(len(events)) do return false
	if events[observation.event_id].clock.history_generation != generation do return false
	for witness in ledger.witnesses {
		if witness.observer_id == observer_id && witness.event_id == observation.event_id &&
			witness.feature_bit == observation.feature_bit && witness.value == observation.value && witness.generation == generation {
			return true
		}
	}
	return false
}

// Preview chains all disclosures against one evolving belief formula. It does
// not update Observer_Belief_State; commit is a separate compare-and-swap step.
ledger_preview_disclosure_chain :: proc(
	cs: ^Conditioning_State,
	ledger: ^Other_Mind_Ledger,
	events: []Cbwa_Event,
	belief: ^Observer_Belief_State,
	observations: []Disclosure_Observation,
	feature_formulas: []Formula_Id,
	secret_formulas: []Formula_Id,
	sat_budget: u64 = 250_000,
) -> Disclosure_Preview {
	preview := Disclosure_Preview{status = .Invalid_Input, proposed_formula = Formula_Id(0)}
	if cs == nil || ledger == nil || belief == nil || belief.observer_id == 0 || len(observations) == 0 ||
		u32(belief.belief_formula) >= u32(len(cs.nodes)) {
		return preview
	}
	for observation in observations {
		if observation.feature_bit >= u8(len(feature_formulas)) ||
			u32(feature_formulas[observation.feature_bit]) >= u32(len(cs.nodes)) {
			return preview
		}
		if observation.event_id >= u32(len(events)) do return preview
		if events[observation.event_id].clock.history_generation != belief.history_generation {
			return Disclosure_Preview{status = .Observer_Generation_Mismatch, observer_id = belief.observer_id, starting_revision = belief.revision, history_generation = belief.history_generation}
		}
		if !disclosure_is_attested(ledger, events, belief.observer_id, observation, belief.history_generation) do return preview
	}
	pre_count := count_models_with_bounds(cs, u32(belief.belief_formula), sat_budget)
	if !disclosure_count_valid(pre_count) do return preview
	if pre_count.upper == 0 {
		return Disclosure_Preview{status = .Observer_Belief_Unsat, observer_id = belief.observer_id, starting_revision = belief.revision, history_generation = belief.history_generation, pre_count = pre_count}
	}
	proposed := u32(belief.belief_formula)
	for observation in observations {
		formula := u32(feature_formulas[observation.feature_bit])
		if !observation.value do formula = f_not(cs, formula)
		proposed = f_and(cs, proposed, formula)
	}
	post_count := count_models_with_bounds(cs, proposed, sat_budget)
	if !disclosure_count_valid(post_count) do return preview
	entropy := disclosure_entropy_from_intervals(pre_count.lower, pre_count.upper, post_count.lower, post_count.upper)
	if entropy.status == .Observer_Belief_Unsat || entropy.status == .Invalid_Count_Intervals || entropy.status == .Observer_Prior_Contradicted {
		return Disclosure_Preview{
			status = entropy.status, observer_id = belief.observer_id, starting_revision = belief.revision,
			history_generation = belief.history_generation, proposed_formula = Formula_Id(proposed),
			lower_microbits = entropy.lower_microbits, upper_microbits = entropy.upper_microbits,
			pre_count = pre_count, post_count = post_count,
		}
	}
	for secret in secret_formulas {
		if u32(secret) >= u32(len(cs.nodes)) do return preview
		secret_node := u32(secret)
		not_secret := f_not(cs, secret_node)
		with_secret := f_and(cs, proposed, secret_node)
		without_secret := f_and(cs, proposed, not_secret)
		if cond_sat_with_status(cs, with_secret, sat_budget) != .Satisfiable ||
			cond_sat_with_status(cs, without_secret, sat_budget) != .Satisfiable {
			return Disclosure_Preview{
				status = .Secret_Disclosure_Blocked, observer_id = belief.observer_id,
				starting_revision = belief.revision, history_generation = belief.history_generation,
				proposed_formula = Formula_Id(proposed), lower_microbits = entropy.lower_microbits,
				upper_microbits = entropy.upper_microbits, pre_count = pre_count, post_count = post_count,
			}
		}
	}
	return Disclosure_Preview{
		status = entropy.status, observer_id = belief.observer_id, starting_revision = belief.revision,
		history_generation = belief.history_generation, proposed_formula = Formula_Id(proposed),
		lower_microbits = entropy.lower_microbits, upper_microbits = entropy.upper_microbits,
		pre_count = pre_count, post_count = post_count,
	}
}

ledger_commit_disclosure_chain :: proc(belief: ^Observer_Belief_State, preview: Disclosure_Preview) -> bool {
	if belief == nil || preview.status != .Ok || belief.observer_id != preview.observer_id ||
		belief.revision != preview.starting_revision || belief.history_generation != preview.history_generation {
		return false
	}
	belief.belief_formula = preview.proposed_formula
	belief.revision += 1
	return true
}

package mnemosyne_bc01

import cbwa "../../cbwa-v2/src"

HAZARD_COMBINATIONS :: 81
PLAIN_STATE_COUNT   :: 243
LATENT_STATE_COUNT  :: 486
MAX_QUOTIENT_STATES :: 324
METRIC_INF          :: u16(max(u16))
FATAL_KEY           :: u16(max(u16))

PHASE_NEXT :: [3]u8{1, 2, 2}
GROUPS_VIAB :: Component_Groups{
	count = 3,
	sizes = [4]u8{1, 2, 1, 0},
	items = [4][4]u8{{0, 0, 0, 0}, {1, 3, 0, 0}, {2, 0, 0, 0}, {0, 0, 0, 0}},
	component_group = [4]u8{0, 1, 2, 1},
}

Component_Groups :: struct {
	count:           u8,
	sizes:           [4]u8,
	items:           [4][4]u8,
	component_group: [4]u8,
}

Latent_State :: struct {
	phase:   u8,
	z:       u8,
	hazards: [4]u8,
}

Transition_Dist :: struct {
	count: u8,
	keys:  [3]u16,
	probs: [3]Rat128,
}

Quotient_Status :: enum u8 {
	Ok,
	Rational_Overflow,
	Z_Conditioned_Lumpability_Failed,
	Z_Blind_Counterexample_Missing,
	Survival_Fixedpoint_Parity_Failed,
	Cost_Quotient_Tick_Stale,
	Metric_Quotient_Parity_Failed,
	Unexpected_Cost_Witness,
}

Cost_Quotient_Stamp :: struct {
	valid_from_tick:  u64,
	next_change_tick: u64,
	groups:           Component_Groups,
}

Metric_Parity_Result :: struct {
	exact:              bool,
	comparisons:        u32,
	witness_source:     u16,
	witness_target:     u16,
	concrete_distance:  u16,
	quotient_distance:  u16,
	quotient_state_count: u16,
}

Quotient_Gate_Result :: struct {
	full_states:                       u32,
	z_conditioned_quotient_states:     u32,
	concrete_transition_checks:        u32,
	z_conditioned_lumpable:            bool,
	z_blind_counterexample_found:      bool,
	coupled_survival_parity:            bool,
	coupled_viability_live_states:      u32,
	coupled_viability_fixedpoint_rounds: u32,
	plain_survival_parity:              bool,
	symmetric_quotient_states:          u32,
	symmetric_tick0_checks:             u32,
	symmetric_tick2_checks:             u32,
	coarse_asymmetric_tick0_checks:      u32,
	coarse_asymmetric_tick2_checks:      u32,
	coarse_tick0_concrete_distance:     u16,
	coarse_tick0_quotient_distance:     u16,
	coarse_tick2_concrete_distance:     u16,
	coarse_tick2_quotient_distance:     u16,
	refined_quotient_states:            u32,
	refined_tick0_checks:               u32,
	refined_tick2_checks:               u32,
	tick_stale_refused:                 bool,
	status:                             Quotient_Status,
}

@(private)
hazard_encode :: #force_inline proc(h: [4]u8) -> u16 {
	return u16(h[0])+3*u16(h[1])+9*u16(h[2])+27*u16(h[3])
}

@(private)
hazard_decode :: #force_inline proc(code: u16) -> [4]u8 {
	n := code
	out: [4]u8
	for i in 0..<4 {
		out[i] = u8(n%3)
		n /= 3
	}
	return out
}

@(private)
plain_state_decode :: #force_inline proc(index: u16) -> Latent_State {
	return Latent_State{phase = u8(index/HAZARD_COMBINATIONS), hazards = hazard_decode(index%HAZARD_COMBINATIONS)}
}

@(private)
latent_state_decode :: #force_inline proc(index: u16) -> Latent_State {
	return Latent_State{
		phase = u8(index/(2*HAZARD_COMBINATIONS)),
		z = u8((index/HAZARD_COMBINATIONS)%2),
		hazards = hazard_decode(index%HAZARD_COMBINATIONS),
	}
}

@(private)
group_hist_space :: #force_inline proc(groups: Component_Groups) -> u16 {
	space: u16 = 1
	for gi in 0..<int(groups.count) do space *= (u16(groups.sizes[gi]+1)*u16(groups.sizes[gi]+2))/2
	return space
}

@(private)
group_code_for_hazards :: proc(h: [4]u8, groups: Component_Groups) -> u16 {
	code: u16 = 0
	multiplier: u16 = 1
	for gi in 0..<int(groups.count) {
		count_one, count_two: u16
		for j in 0..<int(groups.sizes[gi]) {
			component := groups.items[gi][j]
			if h[component] == 1 do count_one += 1
			if h[component] == 2 do count_two += 1
		}
		size := u16(groups.sizes[gi])
		local := count_two*(size+1) + count_one
		if count_two > 0 do local -= (count_two*(count_two-1))/2
		code += multiplier*local
		multiplier *= (u16(groups.sizes[gi]+1)*u16(groups.sizes[gi]+2))/2
	}
	return code
}

@(private)
plain_group_key :: #force_inline proc(state: Latent_State, groups: Component_Groups) -> u16 {
	space := group_hist_space(groups)
	return u16(state.phase)*space+group_code_for_hazards(state.hazards, groups)
}

@(private)
latent_group_key :: #force_inline proc(state: Latent_State, groups: Component_Groups, keep_z: bool) -> u16 {
	space := group_hist_space(groups)
	base := u16(state.phase)
	if keep_z do base = 2*base+u16(state.z)
	return base*space+group_code_for_hazards(state.hazards, groups)
}

@(private)
group_representative :: proc(key: u16, groups: Component_Groups, keep_z: bool) -> Latent_State {
	space := group_hist_space(groups)
	state: Latent_State
	base := key/space
	if keep_z {
		state.phase = u8(base/2)
		state.z = u8(base%2)
	} else {
		state.phase = u8(base)
	}
	local_code := key%space
	for gi in 0..<int(groups.count) {
		radix := (u16(groups.sizes[gi]+1)*u16(groups.sizes[gi]+2))/2
		part := local_code%radix
		local_code /= radix
		size := u16(groups.sizes[gi])
		count_two: u16 = 0
		width := size+1
		for part >= width && width > 0 {
			part -= width
			count_two += 1
			width -= 1
		}
		count_one := part
		count_zero := u16(groups.sizes[gi])-count_one-count_two
		cursor := 0
		for _ in 0..<count_zero {
			state.hazards[groups.items[gi][cursor]] = 0
			cursor += 1
		}
		for _ in 0..<count_one {
			state.hazards[groups.items[gi][cursor]] = 1
			cursor += 1
		}
		for _ in 0..<count_two {
			state.hazards[groups.items[gi][cursor]] = 2
			cursor += 1
		}
	}
	return state
}

@(private)
abstract_action_exists :: proc(state: Latent_State, groups: Component_Groups, action_group: u8, hazard_level: u8) -> bool {
	for i in 0..<int(groups.sizes[action_group]) {
		if state.hazards[groups.items[action_group][i]] == hazard_level do return true
	}
	return false
}

@(private)
lift_abstract_action :: proc(state: Latent_State, groups: Component_Groups, action_code: u8) -> i8 {
	if action_code == 255 do return -1
	group_id := action_code/2
	hazard_level := u8(action_code%2)+1
	for i in 0..<int(groups.sizes[group_id]) {
		component := groups.items[group_id][i]
		if state.hazards[component] == hazard_level do return i8(component)
	}
	return -2
}

@(private)
base_success_probability :: proc(phase, component: u8) -> (Rat128, Rational_Status) {
	numerators := [3][4]u8{{3, 2, 1, 2}, {3, 3, 3, 3}, {1, 3, 1, 3}}
	denominators := [3][4]u8{{4, 3, 2, 3}, {5, 4, 4, 4}, {2, 4, 2, 4}}
	if phase >= 3 || component >= 4 do return {}, .Zero_Denominator
	return Rat128{u128(numerators[phase][component]), u128(denominators[phase][component])}, .Ok
}

@(private)
latent_success_probability :: proc(phase, component, z: u8) -> (Rat128, Rational_Status) {
	p, status := base_success_probability(phase, component)
	if status != .Ok do return {}, status
	if z == 1 do return rat_add(p, Rat128{1, 8})
	return rat_sub_nonnegative(p, Rat128{1, 8})
}

@(private)
dist_add :: proc(dist: ^Transition_Dist, key: u16, probability: Rat128) -> Rational_Status {
	for i in 0..<int(dist.count) {
		if dist.keys[i] == key {
			updated, status := rat_add(dist.probs[i], probability)
			dist.probs[i] = updated
			return status
		}
	}
	if dist.count >= 3 do return .Rational_Overflow
	dist.keys[dist.count] = key
	dist.probs[dist.count] = probability
	dist.count += 1
	return .Ok
}

@(private)
latent_distribution :: proc(
	state: Latent_State,
	action_component: i8,
	groups: Component_Groups,
	keep_z, use_groups: bool,
) -> (dist: Transition_Dist, status: Rational_Status) {
	if action_component >= 0 && state.hazards[int(action_component)] == 0 do return {}, .Zero_Denominator
	for component in 0..<4 {
		if i8(component) != action_component && state.hazards[component] == 2 {
			dist.count = 1
			dist.keys[0] = FATAL_KEY
			dist.probs[0] = RAT_ONE
			return dist, .Ok
		}
	}
	next_hazards := state.hazards
	for component in 0..<4 {
		if i8(component) == action_component || state.hazards[component] == 0 {
			next_hazards[component] = 0
		} else if state.hazards[component] == 1 {
			next_hazards[component] = 2
		} else {
			next_hazards[component] = 0
		}
	}
	phase_next := PHASE_NEXT
	next_phase := phase_next[state.phase]
	success := RAT_ONE
	if action_component >= 0 {
		success, status = latent_success_probability(state.phase, u8(action_component), state.z)
		if status != .Ok do return {}, status
		failure, sub_status := rat_sub_nonnegative(RAT_ONE, success)
		if sub_status != .Ok do return {}, sub_status
		if failure.num > 0 {
			if status = dist_add(&dist, FATAL_KEY, failure); status != .Ok do return {}, status
		}
	}
	for next_z in 0..<2 {
		z_probability := Rat128{3, 4}
		if state.z != u8(next_z) do z_probability = Rat128{1, 4}
		probability, mul_status := rat_mul(success, z_probability)
		if mul_status != .Ok do return {}, mul_status
		if probability.num == 0 do continue
		next := Latent_State{phase = next_phase, z = u8(next_z), hazards = next_hazards}
		key := u16(0)
		if use_groups {
			key = latent_group_key(next, groups, keep_z)
		} else if keep_z {
			key = u16(next.phase)*(2*HAZARD_COMBINATIONS)+u16(next.z)*HAZARD_COMBINATIONS+hazard_encode(next.hazards)
		} else {
			key = plain_group_key(next, Component_Groups{count = 4, sizes = [4]u8{1,1,1,1}, items = [4][4]u8{{0,0,0,0},{1,0,0,0},{2,0,0,0},{3,0,0,0}}, component_group = [4]u8{0,1,2,3}})
		}
		if status = dist_add(&dist, key, probability); status != .Ok do return {}, status
	}
	return dist, .Ok
}

@(private)
abstract_action_count :: proc(state: Latent_State, groups: Component_Groups) -> u8 {
	count: u8 = 1 // no action
	for gi in 0..<int(groups.count) {
		for level in 1..=2 {
			if abstract_action_exists(state, groups, u8(gi), u8(level)) do count += 1
		}
	}
	return count
}

@(private)
abstract_action_at :: proc(state: Latent_State, groups: Component_Groups, ordinal: u8) -> u8 {
	if ordinal == 0 do return 255
	index: u8 = 1
	for gi in 0..<int(groups.count) {
		for level in 1..=2 {
			if abstract_action_exists(state, groups, u8(gi), u8(level)) {
				if index == ordinal do return u8(gi*2)+u8(level-1)
				index += 1
			}
		}
	}
	return 254
}

@(private)
transition_dist_equal :: #force_inline proc(a, b: Transition_Dist) -> bool {
	if a.count != b.count do return false
	for i in 0..<int(a.count) {
		found := false
		for j in 0..<int(b.count) {
			if a.keys[i] == b.keys[j] && rat_equal(a.probs[i], b.probs[j]) { found = true; break }
		}
		if !found do return false
	}
	return true
}

@(private)
audit_latent_lumpability :: proc() -> (checks: u32, conditioned_ok, z_blind_witness: bool, status: Rational_Status) {
	groups := GROUPS_VIAB
	space := group_hist_space(groups)
	conditioned_seen: [MAX_QUOTIENT_STATES]bool
	for index in 0..<LATENT_STATE_COUNT {
		state := latent_state_decode(u16(index))
		key := latent_group_key(state, groups, true)
		conditioned_seen[key] = true
	}
	conditioned_ok = true
	for key in 0..<2*3*space {
		if !conditioned_seen[key] do continue
		qstate := group_representative(key, groups, true)
		action_count := abstract_action_count(qstate, groups)
		for action_ordinal in 0..<action_count {
			action_code := abstract_action_at(qstate, groups, action_ordinal)
			ref: Transition_Dist
			has_ref := false
			for index in 0..<LATENT_STATE_COUNT {
				state := latent_state_decode(u16(index))
				if latent_group_key(state, groups, true) != key do continue
				component := lift_abstract_action(state, groups, action_code)
				dist, dist_status := latent_distribution(state, component, groups, true, true)
				if dist_status != .Ok { status = dist_status; return }
				if !has_ref { ref = dist; has_ref = true } else if !transition_dist_equal(ref, dist) { conditioned_ok = false }
				checks += 1
			}
		}
	}
	blind_seen: [243]bool
	for index in 0..<LATENT_STATE_COUNT {
		state := latent_state_decode(u16(index))
		blind_seen[latent_group_key(state, groups, false)] = true
	}
	for key in 0..<3*space {
		if !blind_seen[key] do continue
		qstate := group_representative(key, groups, false)
		action_count := abstract_action_count(qstate, groups)
		for action_ordinal in 0..<action_count {
			action_code := abstract_action_at(qstate, groups, action_ordinal)
			ref: Transition_Dist
			has_ref := false
			for index in 0..<LATENT_STATE_COUNT {
				state := latent_state_decode(u16(index))
				if latent_group_key(state, groups, false) != key do continue
				component := lift_abstract_action(state, groups, action_code)
				dist, dist_status := latent_distribution(state, component, groups, false, true)
				if dist_status != .Ok { status = dist_status; return }
				if !has_ref { ref = dist; has_ref = true } else if !transition_dist_equal(ref, dist) { z_blind_witness = true; return }
			}
		}
	}
	return
}

@(private)
plain_successor :: proc(state: Latent_State, action_component: i8) -> (target: u16, success: Rat128, valid: bool, status: Rational_Status) {
	if action_component >= 0 && state.hazards[int(action_component)] == 0 do return 0, {}, false, .Ok
	for component in 0..<4 {
		if i8(component) != action_component && state.hazards[component] == 2 do return 0, {}, false, .Ok
	}
	hazards := state.hazards
	for component in 0..<4 {
		if i8(component) == action_component || state.hazards[component] == 0 {
			hazards[component] = 0
		} else if state.hazards[component] == 1 {
			hazards[component] = 2
		} else {
			hazards[component] = 0
		}
	}
	if action_component < 0 {
		success = RAT_ONE
	} else {
		success, status = base_success_probability(state.phase, u8(action_component))
		if status != .Ok do return
	}
	phase_next := PHASE_NEXT
	target_state := Latent_State{phase = phase_next[state.phase], hazards = hazards}
	return u16(target_state.phase)*HAZARD_COMBINATIONS+hazard_encode(hazards), success, true, .Ok
}

@(private)
latent_value_actions :: proc(state: Latent_State, groups: Component_Groups) -> (values: [7]u8, count: u8) {
	values[0] = 255
	count = 1
	for gi in 0..<int(groups.count) {
		for level in 1..=2 {
			if abstract_action_exists(state, groups, u8(gi), u8(level)) {
				values[count] = u8(gi*2)+u8(level-1)
				count += 1
			}
		}
	}
	return
}

@(private)
latent_value_state_index :: #force_inline proc(state: Latent_State) -> u16 {
	return u16(state.phase)*(2*HAZARD_COMBINATIONS)+u16(state.z)*HAZARD_COMBINATIONS+hazard_encode(state.hazards)
}

@(private)
latent_action_value :: proc(
	state: Latent_State,
	action_component: i8,
	values: []Rat128,
	groups: Component_Groups,
	quotient: bool,
) -> (value: Rat128, status: Rational_Status) {
	for component in 0..<4 {
		if i8(component) != action_component && state.hazards[component] == 2 do return RAT_ZERO, .Ok
	}
	if action_component >= 0 && state.hazards[int(action_component)] == 0 do return RAT_ZERO, .Ok
	hazards := state.hazards
	for component in 0..<4 {
		if i8(component) == action_component || state.hazards[component] == 0 {
			hazards[component] = 0
		} else if state.hazards[component] == 1 {
			hazards[component] = 2
		} else {
			hazards[component] = 0
		}
	}
	success := RAT_ONE
	if action_component >= 0 {
		success, status = latent_success_probability(state.phase, u8(action_component), state.z)
		if status != .Ok do return
	}
	phase_next := PHASE_NEXT
	base := Latent_State{phase = phase_next[state.phase], hazards = hazards}
	value = RAT_ZERO
	for next_z in 0..<2 {
		zprob := Rat128{3, 4}
		if state.z != u8(next_z) do zprob = Rat128{1, 4}
		probability, mul_status := rat_mul(success, zprob)
		if mul_status != .Ok do return {}, mul_status
		base.z = u8(next_z)
		next_index := int(latent_value_state_index(base))
		if quotient do next_index = int(latent_group_key(base, groups, true))
		term, term_status := rat_mul(probability, values[next_index])
		if term_status != .Ok do return {}, term_status
		value, status = rat_add(value, term)
		if status != .Ok do return {}, status
	}
	return
}

@(private)
run_coupled_survival_fixedpoint :: proc() -> (parity: bool, live_count, rounds: u32, status: Rational_Status) {
	groups := GROUPS_VIAB
	space := group_hist_space(groups)
	q_count := 2*3*space
	q_seen: [MAX_QUOTIENT_STATES]bool
	for i in 0..<LATENT_STATE_COUNT do q_seen[latent_group_key(latent_state_decode(u16(i)), groups, true)] = true
	live: [LATENT_STATE_COUNT]bool
	for &v in live do v = true
	q_live: [MAX_QUOTIENT_STATES]bool
	for key in 0..<q_count do q_live[key] = q_seen[key]
	for iteration in 0..<64 {
		values: [LATENT_STATE_COUNT]Rat128
		for i in 0..<LATENT_STATE_COUNT {
			if live[i] { values[i] = RAT_ONE } else { values[i] = RAT_ZERO }
		}
		for _ in 0..<4 {
			next_values: [LATENT_STATE_COUNT]Rat128
			for i in 0..<LATENT_STATE_COUNT {
				state := latent_state_decode(u16(i))
				best := RAT_ZERO
				for action_component in -1..=3 {
					if action_component >= 0 && state.hazards[action_component] == 0 do continue
					candidate, candidate_status := latent_action_value(state, i8(action_component), values[:], groups, false)
					if candidate_status != .Ok { status = candidate_status; return }
					order, cmp_status := rat_cmp(candidate, best)
					if cmp_status != .Ok { status = cmp_status; return }
					if order > 0 do best = candidate
				}
				next_values[i] = best
			}
			values = next_values
		}
		reduced: [LATENT_STATE_COUNT]bool
		for i in 0..<LATENT_STATE_COUNT {
			threshold_cmp, cmp_status := rat_cmp(values[i], Rat128{9, 10})
			if cmp_status != .Ok { status = cmp_status; return }
			reduced[i] = live[i] && threshold_cmp >= 0
		}
		stable := true
		for i in 0..<LATENT_STATE_COUNT { if reduced[i] != live[i] { stable = false; break } }
		live = reduced
		rounds = u32(iteration+1)
		if stable do break
	}
	for iteration in 0..<64 {
		q_live_values: [MAX_QUOTIENT_STATES]Rat128
		for key in 0..<q_count {
			if q_live[key] { q_live_values[key] = RAT_ONE } else { q_live_values[key] = RAT_ZERO }
		}
		for _ in 0..<4 {
			next_q: [MAX_QUOTIENT_STATES]Rat128
			for key in 0..<q_count {
				if !q_seen[key] do continue
				state := group_representative(u16(key), groups, true)
				actions, action_count := latent_value_actions(state, groups)
				best := RAT_ZERO
				for ai in 0..<action_count {
					component := lift_abstract_action(state, groups, actions[ai])
					candidate, candidate_status := latent_action_value(state, component, q_live_values[:], groups, true)
					if candidate_status != .Ok { status = candidate_status; return }
					order, cmp_status := rat_cmp(candidate, best)
					if cmp_status != .Ok { status = cmp_status; return }
					if order > 0 do best = candidate
				}
				next_q[key] = best
			}
			q_live_values = next_q
		}
		reduced_q: [MAX_QUOTIENT_STATES]bool
		for key in 0..<q_count {
			threshold_cmp, cmp_status := rat_cmp(q_live_values[key], Rat128{9, 10})
			if cmp_status != .Ok { status = cmp_status; return }
			reduced_q[key] = q_live[key] && threshold_cmp >= 0
		}
		stable := true
		for key in 0..<q_count { if reduced_q[key] != q_live[key] { stable = false; break } }
		q_live = reduced_q
		if stable do break
		if iteration == 63 { status = .Rational_Overflow; return }
	}
	parity = true
	for i in 0..<LATENT_STATE_COUNT {
		state := latent_state_decode(u16(i))
		if live[i] != q_live[latent_group_key(state, groups, true)] { parity = false }
		if live[i] do live_count += 1
	}
	return
}

@(private)
plain_abstract_value :: proc(state: Latent_State, action_code: u8, values: []Rat128, groups: Component_Groups, quotient: bool) -> (Rat128, Rational_Status) {
	component := lift_abstract_action(state, groups, action_code)
	target, success, valid, status := plain_successor(state, component)
	if status != .Ok || !valid do return RAT_ZERO, status
	if quotient do target = plain_group_key(plain_state_decode(target), groups)
	return rat_mul(success, values[int(target)])
}

@(private)
plain_fixedpoint :: proc(groups: Component_Groups) -> (live: [PLAIN_STATE_COUNT]bool, q_live: [MAX_QUOTIENT_STATES]bool, parity: bool, rounds: u32, status: Rational_Status) {
	q_count := 3*group_hist_space(groups)
	q_seen: [MAX_QUOTIENT_STATES]bool
	for i in 0..<PLAIN_STATE_COUNT do q_seen[plain_group_key(plain_state_decode(u16(i)), groups)] = true
	for &v in live do v = true
	for key in 0..<q_count do q_live[key] = q_seen[key]
	for iteration in 0..<64 {
		values: [PLAIN_STATE_COUNT]Rat128
		for i in 0..<PLAIN_STATE_COUNT {
			if live[i] { values[i] = RAT_ONE } else { values[i] = RAT_ZERO }
		}
		for _ in 0..<4 {
			next_values: [PLAIN_STATE_COUNT]Rat128
			for i in 0..<PLAIN_STATE_COUNT {
				state := plain_state_decode(u16(i))
				best := RAT_ZERO
				for component in -1..=3 {
					if component >= 0 && state.hazards[component] == 0 do continue
					target, success, valid, succ_status := plain_successor(state, i8(component))
					if succ_status != .Ok { status = succ_status; return }
					candidate := RAT_ZERO
					if valid {
						term, term_status := rat_mul(success, values[target])
						if term_status != .Ok { status = term_status; return }
						candidate = term
					}
					order, cmp_status := rat_cmp(candidate, best)
					if cmp_status != .Ok { status = cmp_status; return }
					if order > 0 do best = candidate
				}
				next_values[i] = best
			}
			values = next_values
		}
		reduced: [PLAIN_STATE_COUNT]bool
		for i in 0..<PLAIN_STATE_COUNT {
			cmp, cmp_status := rat_cmp(values[i], Rat128{9, 10})
			if cmp_status != .Ok { status = cmp_status; return }
			reduced[i] = live[i] && cmp >= 0
		}
		stable := true
		for i in 0..<PLAIN_STATE_COUNT { if reduced[i] != live[i] { stable = false; break } }
		live = reduced
		rounds = u32(iteration+1)
		if stable do break
	}
	for iteration in 0..<64 {
		values: [MAX_QUOTIENT_STATES]Rat128
		for key in 0..<q_count {
			if q_live[key] { values[key] = RAT_ONE } else { values[key] = RAT_ZERO }
		}
		for _ in 0..<4 {
			next_values: [MAX_QUOTIENT_STATES]Rat128
			for key in 0..<q_count {
				if !q_seen[key] do continue
				state := group_representative(u16(key), groups, false)
				actions, action_count := latent_value_actions(state, groups)
				best := RAT_ZERO
				for ai in 0..<action_count {
					candidate, candidate_status := plain_abstract_value(state, actions[ai], values[:], groups, true)
					if candidate_status != .Ok { status = candidate_status; return }
					order, cmp_status := rat_cmp(candidate, best)
					if cmp_status != .Ok { status = cmp_status; return }
					if order > 0 do best = candidate
				}
				next_values[key] = best
			}
			values = next_values
		}
		reduced: [MAX_QUOTIENT_STATES]bool
		for key in 0..<q_count {
			cmp, cmp_status := rat_cmp(values[key], Rat128{9, 10})
			if cmp_status != .Ok { status = cmp_status; return }
			reduced[key] = q_live[key] && cmp >= 0
		}
		stable := true
		for key in 0..<q_count { if reduced[key] != q_live[key] { stable = false; break } }
		q_live = reduced
		if stable do break
		if iteration == 63 { status = .Rational_Overflow; return }
	}
	parity = true
	for i in 0..<PLAIN_STATE_COUNT {
		key := plain_group_key(plain_state_decode(u16(i)), groups)
		if live[i] != q_live[key] { parity = false }
	}
	return
}

@(private)
profile_equal_at_tick :: proc(a, b: u8, kappa, tau: [4]u64, tick: u64) -> bool {
	for phase in 0..<3 {
		pa, sa := base_success_probability(u8(phase), a)
		pb, sb := base_success_probability(u8(phase), b)
		if sa != .Ok || sb != .Ok || !rat_equal(pa, pb) do return false
	}
	ra := cbwa.Irreversibility_Radius{undo_cost = kappa[a], undo_window_ticks = tau[a]}
	rb := cbwa.Irreversibility_Radius{undo_cost = kappa[b], undo_window_ticks = tau[b]}
	ra = cbwa.radius_at_tick(0, tick, ra)
	rb = cbwa.radius_at_tick(0, tick, rb)
	return ra.undo_cost == rb.undo_cost && ra.undo_window_ticks == rb.undo_window_ticks
}

@(private)
cost_quotient_build :: proc(tick: u64, kappa, tau: [4]u64) -> Cost_Quotient_Stamp {
	stamp := Cost_Quotient_Stamp{valid_from_tick = tick, next_change_tick = max(u64)}
	for component in 0..<4 {
		for prior in 0..<int(stamp.groups.count) {
			first := stamp.groups.items[prior][0]
			if profile_equal_at_tick(u8(first), u8(component), kappa, tau, tick) {
				stamp.groups.items[prior][stamp.groups.sizes[prior]] = u8(component)
				stamp.groups.sizes[prior] += 1
				stamp.groups.component_group[component] = u8(prior)
				break
			}
		}
		if stamp.groups.component_group[component] == 0 &&
			(stamp.groups.count == 0 || stamp.groups.items[0][0] != u8(component)) {
			gi := int(stamp.groups.count)
			stamp.groups.items[gi][0] = u8(component)
			stamp.groups.sizes[gi] = 1
			stamp.groups.component_group[component] = u8(gi)
			stamp.groups.count += 1
		}
		radius := cbwa.Irreversibility_Radius{undo_cost = kappa[component], undo_window_ticks = tau[component]}
		deadline := cbwa.radius_deadline(0, radius)
		if deadline != max(u64) && deadline > tick && deadline < stamp.next_change_tick do stamp.next_change_tick = deadline
	}
	return stamp
}

cost_quotient_validate_tick :: #force_inline proc(stamp: Cost_Quotient_Stamp, tick: u64) -> Quotient_Status {
	if tick < stamp.valid_from_tick || tick >= stamp.next_change_tick do return .Cost_Quotient_Tick_Stale
	return .Ok
}

@(private)
metric_add_edge :: proc(distances: []u16, n: int, from, to: u16, cost: u16) {
	index := int(from)*n+int(to)
	if cost < distances[index] do distances[index] = cost
}

@(private)
metric_build_full :: proc(tick: u64, kappa, tau: [4]u64, distances: []u16) {
	for i in 0..<PLAIN_STATE_COUNT {
		for j in 0..<PLAIN_STATE_COUNT { distances[i*PLAIN_STATE_COUNT+j] = METRIC_INF }
		distances[i*PLAIN_STATE_COUNT+i] = 0
	}
	for i in 0..<PLAIN_STATE_COUNT {
		state := plain_state_decode(u16(i))
		for component in -1..=3 {
			if component >= 0 && state.hazards[component] == 0 do continue
			target, _, valid, _ := plain_successor(state, i8(component))
			if !valid do continue
			metric_add_edge(distances, PLAIN_STATE_COUNT, u16(i), target, 1)
			if component >= 0 {
				radius := cbwa.Irreversibility_Radius{undo_cost = kappa[component], undo_window_ticks = tau[component]}
				effective := cbwa.radius_at_tick(0, tick, radius)
				if effective.undo_window_ticks > 0 do metric_add_edge(distances, PLAIN_STATE_COUNT, target, u16(i), u16(max(u64(1), kappa[component])))
			}
		}
	}
}

@(private)
metric_build_quotient :: proc(tick: u64, kappa, tau: [4]u64, groups: Component_Groups, distances: []u16) -> u16 {
	q_count := 3*group_hist_space(groups)
	for i in 0..<int(q_count) {
		for j in 0..<int(q_count) { distances[i*int(q_count)+j] = METRIC_INF }
		distances[i*int(q_count)+i] = 0
	}
	for key in 0..<q_count {
		state := group_representative(u16(key), groups, false)
		actions, action_count := latent_value_actions(state, groups)
		for ai in 0..<action_count {
			component := lift_abstract_action(state, groups, actions[ai])
		target, _, valid, _ := plain_successor(state, component)
			if !valid do continue
			qtarget := plain_group_key(plain_state_decode(target), groups)
			metric_add_edge(distances, int(q_count), u16(key), qtarget, 1)
			if component >= 0 {
				radius := cbwa.Irreversibility_Radius{undo_cost = kappa[int(component)], undo_window_ticks = tau[int(component)]}
				effective := cbwa.radius_at_tick(0, tick, radius)
				if effective.undo_window_ticks > 0 do metric_add_edge(distances, int(q_count), qtarget, u16(key), u16(max(u64(1), kappa[int(component)])))
			}
		}
	}
	return q_count
}

@(private)
metric_all_pairs :: proc(distances: []u16, n: int) {
	for k in 0..<n {
		for i in 0..<n {
			ik := distances[i*n+k]
			if ik == METRIC_INF do continue
			for j in 0..<n {
				kj := distances[k*n+j]
				if kj == METRIC_INF do continue
				candidate := u32(ik)+u32(kj)
				ij := i*n+j
				if candidate < u32(distances[ij]) do distances[ij] = u16(candidate)
			}
		}
	}
}

@(private)
metric_audit_parity :: proc(
	tick: u64,
	kappa, tau: [4]u64,
	groups: Component_Groups,
	full_matrix, quotient_matrix: []u16,
) -> Metric_Parity_Result {
	result: Metric_Parity_Result
	metric_build_full(tick, kappa, tau, full_matrix)
	metric_all_pairs(full_matrix, PLAIN_STATE_COUNT)
	q_count := metric_build_quotient(tick, kappa, tau, groups, quotient_matrix)
	metric_all_pairs(quotient_matrix, int(q_count))
	result.quotient_state_count = q_count
	result.exact = true
	for qs in 0..<q_count {
		for qt in 0..<q_count {
			expected := quotient_matrix[int(qs)*int(q_count)+int(qt)]
			for source in 0..<PLAIN_STATE_COUNT {
				state := plain_state_decode(u16(source))
				if plain_group_key(state, groups) != qs do continue
				actual := METRIC_INF
				for target in 0..<PLAIN_STATE_COUNT {
					if plain_group_key(plain_state_decode(u16(target)), groups) != qt do continue
					actual = min(actual, full_matrix[source*PLAIN_STATE_COUNT+target])
				}
				result.comparisons += 1
				if actual != expected {
					result.exact = false
					result.witness_source = u16(source)
					result.witness_target = u16(qt)
					result.concrete_distance = actual
					result.quotient_distance = expected
					return result
				}
			}
		}
	}
	return result
}

@(private)
metric_expected_witness :: proc(
	tick: u64,
	kappa, tau: [4]u64,
	groups: Component_Groups,
	full_distances, quotient_distances: []u16,
	source_index: u16,
	target_hazards: [4]u8,
) -> (concrete, quotient: u16) {
	metric_build_full(tick, kappa, tau, full_distances)
	metric_all_pairs(full_distances, PLAIN_STATE_COUNT)
	q_count := metric_build_quotient(tick, kappa, tau, groups, quotient_distances)
	metric_all_pairs(quotient_distances, int(q_count))
	target_key := plain_group_key(Latent_State{phase = 0, hazards = target_hazards}, groups)
	source_state := plain_state_decode(source_index)
	source_key := plain_group_key(source_state, groups)
	concrete = METRIC_INF
	for target in 0..<PLAIN_STATE_COUNT {
		state := plain_state_decode(u16(target))
		if plain_group_key(state, groups) == target_key {
			concrete = min(concrete, full_distances[int(source_index)*PLAIN_STATE_COUNT+target])
		}
	}
	quotient = quotient_distances[int(source_key)*int(q_count)+int(target_key)]
	return
}

run_quotient_gate :: proc() -> Quotient_Gate_Result {
	result: Quotient_Gate_Result
	result.full_states = LATENT_STATE_COUNT
	result.z_conditioned_quotient_states = u32(2*3*group_hist_space(GROUPS_VIAB))
	checks, conditioned, blind_witness, transition_status := audit_latent_lumpability()
	result.concrete_transition_checks = checks
	result.z_conditioned_lumpable = conditioned
	result.z_blind_counterexample_found = blind_witness
	if transition_status != .Ok { result.status = .Rational_Overflow; return result }
	if !conditioned || checks != 1674 { result.status = .Z_Conditioned_Lumpability_Failed; return result }
	if !blind_witness { result.status = .Z_Blind_Counterexample_Missing; return result }

	result.coupled_survival_parity, result.coupled_viability_live_states, result.coupled_viability_fixedpoint_rounds, transition_status = run_coupled_survival_fixedpoint()
	if transition_status != .Ok || !result.coupled_survival_parity { result.status = .Survival_Fixedpoint_Parity_Failed; return result }
	plain_live, plain_q_live, plain_parity, _, plain_status := plain_fixedpoint(GROUPS_VIAB)
	_ = plain_live
	_ = plain_q_live
	result.plain_survival_parity = plain_parity
	if plain_status != .Ok || !plain_parity { result.status = .Survival_Fixedpoint_Parity_Failed; return result }

	symmetric_kappa := [4]u64{2, 1, 3, 1}
	symmetric_tau := [4]u64{2, 5, 4, 5}
	asymmetric_kappa := [4]u64{2, 1, 3, 10}
	asymmetric_tau := [4]u64{2, 5, 4, 1}
	symmetric0 := cost_quotient_build(0, symmetric_kappa, symmetric_tau)
	if cost_quotient_validate_tick(symmetric0, 0) != .Ok || cost_quotient_validate_tick(symmetric0, symmetric0.next_change_tick) != .Cost_Quotient_Tick_Stale {
		result.status = .Cost_Quotient_Tick_Stale
		return result
	}
	result.tick_stale_refused = true
	symmetric2 := cost_quotient_build(2, symmetric_kappa, symmetric_tau)
	if cost_quotient_validate_tick(symmetric2, 2) != .Ok { result.status = .Cost_Quotient_Tick_Stale; return result }
	metric_full0: [PLAIN_STATE_COUNT*PLAIN_STATE_COUNT]u16
	metric_q0: [PLAIN_STATE_COUNT*PLAIN_STATE_COUNT]u16
	metric_full2: [PLAIN_STATE_COUNT*PLAIN_STATE_COUNT]u16
	metric_q2: [PLAIN_STATE_COUNT*PLAIN_STATE_COUNT]u16
	sym0 := metric_audit_parity(0, symmetric_kappa, symmetric_tau, symmetric0.groups, metric_full0[:], metric_q0[:])
	sym2 := metric_audit_parity(2, symmetric_kappa, symmetric_tau, symmetric2.groups, metric_full2[:], metric_q2[:])
	result.symmetric_quotient_states = u32(sym0.quotient_state_count)
	result.symmetric_tick0_checks = sym0.comparisons
	result.symmetric_tick2_checks = sym2.comparisons
	if !sym0.exact || !sym2.exact || sym0.comparisons != 39366 || sym2.comparisons != 39366 || sym0.quotient_state_count != 162 || sym2.quotient_state_count != 162 {
		result.status = .Metric_Quotient_Parity_Failed
		return result
	}

	asymmetric0 := cost_quotient_build(0, asymmetric_kappa, asymmetric_tau)
	asymmetric2 := cost_quotient_build(2, asymmetric_kappa, asymmetric_tau)
	coarse0 := metric_audit_parity(0, asymmetric_kappa, asymmetric_tau, GROUPS_VIAB, metric_full0[:], metric_q0[:])
	coarse2 := metric_audit_parity(2, asymmetric_kappa, asymmetric_tau, GROUPS_VIAB, metric_full2[:], metric_q2[:])
	result.coarse_asymmetric_tick0_checks = coarse0.comparisons
	result.coarse_asymmetric_tick2_checks = coarse2.comparisons
	result.coarse_tick0_concrete_distance, result.coarse_tick0_quotient_distance = metric_expected_witness(
		0, asymmetric_kappa, asymmetric_tau, GROUPS_VIAB, metric_full0[:], metric_q0[:], 41, [4]u8{1,1,1,2},
	)
	result.coarse_tick2_concrete_distance, result.coarse_tick2_quotient_distance = metric_expected_witness(
		2, asymmetric_kappa, asymmetric_tau, GROUPS_VIAB, metric_full2[:], metric_q2[:], 32, [4]u8{0,1,1,2},
	)
	if coarse0.exact || coarse2.exact || result.coarse_tick0_concrete_distance != 5 || result.coarse_tick0_quotient_distance != 14 ||
		result.coarse_tick2_concrete_distance != 6 || result.coarse_tick2_quotient_distance != METRIC_INF {
		result.status = .Unexpected_Cost_Witness
		return result
	}
	refined0 := metric_audit_parity(0, asymmetric_kappa, asymmetric_tau, asymmetric0.groups, metric_full0[:], metric_q0[:])
	refined2 := metric_audit_parity(2, asymmetric_kappa, asymmetric_tau, asymmetric2.groups, metric_full2[:], metric_q2[:])
	result.refined_quotient_states = u32(refined0.quotient_state_count)
	result.refined_tick0_checks = refined0.comparisons
	result.refined_tick2_checks = refined2.comparisons
	if !refined0.exact || !refined2.exact || refined0.quotient_state_count != 243 || refined2.quotient_state_count != 243 ||
		refined0.comparisons != 59049 || refined2.comparisons != 59049 ||
		asymmetric0.groups.count != 4 || asymmetric2.groups.count != 4 {
		result.status = .Metric_Quotient_Parity_Failed
		return result
	}
	result.status = .Ok
	return result
}

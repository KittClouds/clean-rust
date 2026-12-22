package cbwa_v2

MAX_GUARD_FEATURES        :: 64
MAX_GUARD_SUCCESS_EXAMPLES :: 64
DEFAULT_GUARD_WORK_BUDGET :: 100_000

Probe_Status :: enum u8 {
	Invalid_Input,
	Action_Not_Contingent,
	No_Certified_Probe,
	Budget_Unresolved,
	Selected,
}

Probe_Question :: struct {
	question_id: u32,
	proposition: Formula_Id,
	cost:        u64,
}

Probe_Plan :: struct {
	status:                 Probe_Status,
	question_id:            u32,
	question_index:         int,
	cost:                   u64,
	certified_world_split:  bool,
	resolves_threshold:     bool,
	worst_branch_mass:      f64,
	question_yes:           Probability_Interval,
	action_before:          Probability_Interval,
	action_given_yes:       Probability_Interval,
	action_given_no:        Probability_Interval,
}

probability_interval_valid :: #force_inline proc(p: Probability_Interval) -> bool {
	return p.status == .None || p.status == .Budget_Exhausted
}

probability_interval_straddles :: #force_inline proc(p: Probability_Interval, threshold: f64) -> bool {
	return p.lower < threshold && p.upper >= threshold
}

// Selects the cheapest question that either certifies a non-empty split of
// surviving worlds or resolves the action's probability across a declared
// threshold. Equal-cost questions use a minimax worst-branch tie-break, then
// the stable question ID. Only an Auth_Contingent action enters this planner.
cond_select_minimax_probe :: proc(
	cs: ^Conditioning_State,
	action: Formula_Id,
	questions: []Probe_Question,
	threshold_enabled: bool = false,
	decision_threshold: f64 = 0.5,
	work_budget: u64 = 100_000,
) -> Probe_Plan {
	no_plan := Probe_Plan{status = .No_Certified_Probe, question_index = -1}
	if cs == nil || u32(action) >= u32(len(cs.nodes)) || len(questions) == 0 do return Probe_Plan{status = .Invalid_Input, question_index = -1}
	if threshold_enabled && (decision_threshold < 0 || decision_threshold > 1) do return Probe_Plan{status = .Invalid_Input, question_index = -1}
	if cond_safe_action(cs, u32(action)) != .Auth_Contingent do return Probe_Plan{status = .Action_Not_Contingent, question_index = -1}
	prior := cond_vantage_prob(cs, 1, u32(action), work_budget)
	if !probability_interval_valid(prior) do return Probe_Plan{status = .Budget_Unresolved, question_index = -1, action_before = prior}
	prior_crosses := threshold_enabled && probability_interval_straddles(prior, decision_threshold)
	found := false
	best := no_plan
	best_mass := 2.0
	for q, idx in questions {
		if u32(q.proposition) >= u32(len(cs.nodes)) do continue
		q_yes := cond_vantage_prob(cs, 1, u32(q.proposition), work_budget)
		if !probability_interval_valid(q_yes) do continue
		yes_supported := q_yes.lower > 0
		q_no_node := f_not(cs, u32(q.proposition))
		q_no_mass := cond_vantage_prob(cs, 1, q_no_node, work_budget)
		if !probability_interval_valid(q_no_mass) do continue
		no_supported := q_no_mass.lower > 0
		yes_possible := q_yes.upper > 0
		no_possible := q_no_mass.upper > 0
		if !yes_possible && !no_possible do continue
		a_yes := Probability_Interval{status = .No_Conditioned_Worlds}
		a_no := Probability_Interval{status = .No_Conditioned_Worlds}
		if yes_possible {
			a_yes = cond_vantage_prob(cs, u32(q.proposition), u32(action), work_budget)
			if !probability_interval_valid(a_yes) do continue
		}
		if no_possible {
			a_no = cond_vantage_prob(cs, q_no_node, u32(action), work_budget)
			if !probability_interval_valid(a_no) do continue
		}
		world_split := yes_supported && no_supported
		resolves := false
		if prior_crosses {
			resolves = (!yes_possible || !probability_interval_straddles(a_yes, decision_threshold)) &&
				(!no_possible || !probability_interval_straddles(a_no, decision_threshold))
		}
		if !world_split && !resolves do continue
		worst_mass := max(q_yes.upper, q_no_mass.upper)
		candidate := Probe_Plan{
			status = .Selected,
			question_id = q.question_id,
			question_index = idx,
			cost = q.cost,
			certified_world_split = world_split,
			resolves_threshold = resolves,
			worst_branch_mass = worst_mass,
			question_yes = q_yes,
			action_before = prior,
			action_given_yes = a_yes,
			action_given_no = a_no,
		}
		if !found || candidate.cost < best.cost ||
			(candidate.cost == best.cost && candidate.worst_branch_mass < best_mass) ||
			(candidate.cost == best.cost && candidate.worst_branch_mass == best_mass && candidate.question_id < best.question_id) {
			found = true
			best = candidate
			best_mass = worst_mass
		}
	}
	if found do return best
	if work_budget == 0 do return Probe_Plan{status = .Budget_Unresolved, question_index = -1, action_before = prior}
	return no_plan
}

Observed_Outcome :: struct {
	sample_id:                u64,
	source_id:                u32,
	state_bits:               u64,
	observed_mask:            u64,
	outcome:                  bool,
	observed_signature_hash:  u64,
	gen_id:                   u64,
	causal_height:            u32,
	history_digest:           u64,
}

Missing_Distinction_Witness :: struct {
	valid:                  bool,
	law_id:                 u32,
	success_sample_id:      u64,
	success_source_id:      u32,
	counterexample_sample_id: u64,
	counterexample_source_id: u32,
	observed_signature_hash: u64,
	outcome_a_receipt_id:    u64,
	outcome_b_receipt_id:    u64,
	gen_id:                  u64,
	causal_height_a:         u32,
	causal_height_b:         u32,
	history_digest_a:        u64,
	history_digest_b:        u64,
	origin_class:            Distinction_Origin,
	observed_state:          u64,
	observed_mask:           u64,
	success_outcome:         bool,
	counterexample_outcome:  bool,
}

@(private)
observed_signature_hash :: #force_inline proc(state_bits, observed_mask: u64) -> u64 {
	// Stable FNV-1a over the explicit observed signature, independent of padding.
	hash: u64 = 0xCBF29CE484222325
	values := [2]u64{state_bits & observed_mask, observed_mask}
	for value in values {
		for byte_idx in 0..<8 {
			byte := u8(value >> u64(byte_idx * 8))
		hash = (hash ~ u64(byte)) * 0x00000100000001B3
		}
	}
	return hash
}

Guard_Status :: enum u8 {
	Invalid_Input,
	Guard_Ready,
	Missing_Distinction,
	Incomplete_Observation,
	Budget_Exhausted,
	Unseparable,
}

Guard_Synthesis :: struct {
	status:          Guard_Status,
	guard:           Formula_Id,
	guard_mask:      u64,
	feature_count:   u8,
	term_count:      u16,
	work_budget:     u64,
	work_remaining:  u64,
	witness:         Missing_Distinction_Witness,
}

@(private)
Cover_Search_State :: struct {
	coverage:   []u64,
	target:     u64,
	best_mask:  u64,
	best_count: int,
	work_left:  ^u64,
	exhausted:  bool,
}

@(private)
minimum_feature_cover_search :: proc(state: ^Cover_Search_State, covered, selected: u64, selected_count: int) {
	if state == nil || state.work_left == nil || state.exhausted do return
	if state.work_left^ == 0 { state.exhausted = true; return }
	state.work_left^ -= 1
	if covered == state.target {
		if selected_count < state.best_count {
			state.best_count = selected_count
			state.best_mask = selected
		}
		return
	}
	if selected_count >= state.best_count do return
	// Branch on the uncovered success with the fewest remaining discriminators.
	chosen_example := -1
	minimum_options := len(state.coverage) + 1
	for e in 0..<64 {
		ebit := u64(1) << u64(e)
		if (state.target & ebit) == 0 || (covered & ebit) != 0 do continue
		options := 0
		for f in 0..<len(state.coverage) {
			fbit := u64(1) << u64(f)
			if (selected & fbit) == 0 && (state.coverage[f] & ebit) != 0 do options += 1
		}
		if options < minimum_options {
			minimum_options = options
			chosen_example = e
		}
	}
	if chosen_example < 0 || minimum_options == 0 do return
	ebit := u64(1) << u64(chosen_example)
	for f in 0..<len(state.coverage) {
		if state.exhausted do return
		fbit := u64(1) << u64(f)
		if (selected & fbit) != 0 || (state.coverage[f] & ebit) == 0 do continue
		minimum_feature_cover_search(state, covered | state.coverage[f], selected | fbit, selected_count + 1)
	}
}

// Finds a minimum-cardinality set of observed features that separates every
// prior success from the counterexample. The resulting DNF covers the observed
// successes on that minimum support and excludes the counterexample. This is
// exact over the supplied examples, not a claim of global Boolean minimization.
synthesize_counterexample_guard :: proc(
	cs: ^Conditioning_State,
	feature_vars: []u16,
	feature_bits: []u8,
	successes: []Observed_Outcome,
	counterexample: Observed_Outcome,
	law_id: u32,
	work_budget: u64 = DEFAULT_GUARD_WORK_BUDGET,
) -> Guard_Synthesis {
	invalid := Guard_Synthesis{status = .Invalid_Input, work_budget = work_budget, work_remaining = work_budget}
	if cs == nil || len(successes) == 0 || len(successes) > MAX_GUARD_SUCCESS_EXAMPLES ||
		len(feature_vars) == 0 || len(feature_vars) > MAX_GUARD_FEATURES || len(feature_vars) != len(feature_bits) {
		return invalid
	}
	feature_mask: u64 = 0
	seen_vars := make([]bool, int(cs.num_vars), context.temp_allocator)
	for i in 0..<len(feature_vars) {
		if feature_vars[i] >= cs.num_vars || feature_bits[i] >= 64 || seen_vars[feature_vars[i]] do return invalid
		seen_vars[feature_vars[i]] = true
		bit := u64(1) << u64(feature_bits[i])
		if (feature_mask & bit) != 0 do return invalid
		feature_mask |= bit
	}
	if counterexample.outcome do return invalid
	usable_features: u64 = 0
	observed_mask: u64 = 0
	for f in 0..<len(feature_vars) {
		bit := u64(1) << u64(feature_bits[f])
		if (feature_mask & bit) == 0 do continue
		complete := (counterexample.observed_mask & bit) != 0
		for success in successes do if (success.observed_mask & bit) == 0 { complete = false; break }
		if complete {
			usable_features |= u64(1) << u64(f)
			observed_mask |= bit
		}
	}
	if usable_features == 0 do return Guard_Synthesis{status = .Incomplete_Observation, work_budget = work_budget, work_remaining = work_budget}
	for success in successes {
		if !success.outcome do return invalid
		if ((success.state_bits ~ counterexample.state_bits) & observed_mask) == 0 {
			sig_a := success.observed_signature_hash
			if sig_a == 0 do sig_a = observed_signature_hash(success.state_bits, observed_mask)
			sig_b := counterexample.observed_signature_hash
			if sig_b == 0 do sig_b = observed_signature_hash(counterexample.state_bits, observed_mask)
			origin_class := Distinction_Origin.Current_State_Aliasing
			if sig_a == sig_b && success.history_digest != 0 && counterexample.history_digest != 0 && success.history_digest != counterexample.history_digest {
				origin_class = .Historical_Continuation_Divergence
			}
			witness := Missing_Distinction_Witness{
				valid = true,
				law_id = law_id,
				success_sample_id = success.sample_id,
				success_source_id = success.source_id,
				counterexample_sample_id = counterexample.sample_id,
				counterexample_source_id = counterexample.source_id,
				observed_signature_hash = sig_a if sig_a == sig_b else 0,
				outcome_a_receipt_id = success.sample_id,
				outcome_b_receipt_id = counterexample.sample_id,
				gen_id = success.gen_id if success.gen_id == counterexample.gen_id else 0,
				causal_height_a = success.causal_height,
				causal_height_b = counterexample.causal_height,
				history_digest_a = success.history_digest,
				history_digest_b = counterexample.history_digest,
				origin_class = origin_class,
				observed_state = success.state_bits & observed_mask,
				observed_mask = observed_mask,
				success_outcome = true,
				counterexample_outcome = false,
			}
			return Guard_Synthesis{status = .Missing_Distinction, witness = witness, work_budget = work_budget, work_remaining = work_budget}
		}
	}
	coverage := make([]u64, len(feature_vars), context.temp_allocator)
	for success, e in successes {
		ebit := u64(1) << u64(e)
		for f in 0..<len(feature_vars) {
			if (usable_features & (u64(1) << u64(f))) == 0 do continue
			state_bit := u64(1) << u64(feature_bits[f])
			if ((success.state_bits ~ counterexample.state_bits) & state_bit) != 0 do coverage[f] |= ebit
		}
	}
	target := ~u64(0) if len(successes) == 64 else (u64(1) << u64(len(successes))) - 1
	work_left := work_budget
	search := Cover_Search_State{coverage = coverage, target = target, best_count = len(feature_vars) + 1, work_left = &work_left}
	minimum_feature_cover_search(&search, 0, 0, 0)
	if search.exhausted {
		return Guard_Synthesis{status = .Budget_Exhausted, work_budget = work_budget, work_remaining = work_left}
	}
	if search.best_count > len(feature_vars) do return Guard_Synthesis{status = .Unseparable, work_budget = work_budget, work_remaining = work_left}
	guard := f_false()
	guard_mask: u64 = 0
	seen_patterns := make([dynamic]u64, 0, len(successes), context.temp_allocator)
	term_count: u16 = 0
	for success in successes {
		pattern: u64 = 0
		pattern_bit := 0
		for f in 0..<len(feature_vars) {
			if (usable_features & (u64(1) << u64(f))) == 0 do continue
			fbit := u64(1) << u64(f)
			if (search.best_mask & fbit) == 0 do continue
			state_bit := u64(1) << u64(feature_bits[f])
			if (success.state_bits & state_bit) != 0 do pattern |= u64(1) << u64(pattern_bit)
			pattern_bit += 1
		}
		duplicate := false
		for prior in seen_patterns do if prior == pattern { duplicate = true; break }
		if duplicate do continue
		append(&seen_patterns, pattern)
		term := f_true()
		pattern_bit = 0
		for f in 0..<len(feature_vars) {
			if (usable_features & (u64(1) << u64(f))) == 0 do continue
			fbit := u64(1) << u64(f)
			if (search.best_mask & fbit) == 0 do continue
			atom := f_var(cs, feature_vars[f])
			state_bit := u64(1) << u64(feature_bits[f])
			if (success.state_bits & state_bit) == 0 do atom = f_not(cs, atom)
			term = f_and(cs, term, atom)
			guard_mask |= state_bit
			pattern_bit += 1
		}
		guard = f_or(cs, guard, term)
		term_count += 1
	}
	counter_pattern: u64 = 0
	pattern_bit := 0
	for f in 0..<len(feature_vars) {
		if (usable_features & (u64(1) << u64(f))) == 0 do continue
		if (search.best_mask & (u64(1) << u64(f))) == 0 do continue
		state_bit := u64(1) << u64(feature_bits[f])
		if (counterexample.state_bits & state_bit) != 0 do counter_pattern |= u64(1) << u64(pattern_bit)
		pattern_bit += 1
	}
	for p in seen_patterns do if p == counter_pattern do return Guard_Synthesis{status = .Unseparable, work_budget = work_budget, work_remaining = work_left}
	return Guard_Synthesis{
		status = .Guard_Ready,
		guard = Formula_Id(guard),
		guard_mask = guard_mask,
		feature_count = u8(search.best_count),
		term_count = term_count,
		work_budget = work_budget,
		work_remaining = work_left,
	}
}

Counterexample_Status :: enum u8 {
	Invalid_Input,
	Guard_Admitted,
	Missing_Distinction,
	Incomplete_Observation,
	Guard_Unseparable,
	Budget_Exhausted,
	Admission_Rejected,
}

Counterexample_Update :: struct {
	status:          Counterexample_Status,
	parent_law_id:   u32,
	new_law_id:      u32,
	guard_mask:      u64,
	feature_count:   u8,
	term_count:      u16,
	law_error:       Law_Error,
	witness:         Missing_Distinction_Witness,
}

// A counterexample first retires the contradicted empirical law. A rewritten
// law is admitted only after an exact minimum-support guard is constructed.
// Identical visible states instead emit a Missing_Distinction witness and stop.
learn_from_verified_counterexample :: proc(
	reg: ^Law_Registry,
	cs: ^Conditioning_State,
	evidence: ^Outcome_Evidence_Registry,
	parent_law_id: u32,
	feature_vars: []u16,
	feature_bits: []u8,
	successes: []Observed_Outcome,
	counterexample: Observed_Outcome,
	measure_before: u32,
	measure_after: u32,
	work_budget: u64 = DEFAULT_GUARD_WORK_BUDGET,
) -> Counterexample_Update {
	invalid := Counterexample_Update{status = .Invalid_Input, parent_law_id = parent_law_id, new_law_id = max(u32)}
	if reg == nil || cs == nil || evidence == nil || parent_law_id >= u32(len(reg.laws)) || len(successes) == 0 ||
		(reg.laws[parent_law_id].status != .Empirical && reg.laws[parent_law_id].status != .Lens_Projected) {
		return invalid
	}
	if counterexample.outcome || !outcome_evidence_contains(evidence, counterexample) do return invalid
	for success, i in successes {
		if !success.outcome || !outcome_evidence_contains(evidence, success) || success.sample_id == counterexample.sample_id do return invalid
		for j := 0; j < i; j += 1 do if successes[j].sample_id == success.sample_id do return invalid
	}
	law_refute(reg, cs, parent_law_id)
	synth := synthesize_counterexample_guard(cs, feature_vars, feature_bits, successes, counterexample, parent_law_id, work_budget)
	if synth.status == .Missing_Distinction {
		return Counterexample_Update{status = .Missing_Distinction, parent_law_id = parent_law_id, new_law_id = max(u32), witness = synth.witness}
	}
	if synth.status == .Incomplete_Observation do return Counterexample_Update{status = .Incomplete_Observation, parent_law_id = parent_law_id, new_law_id = max(u32)}
	if synth.status == .Budget_Exhausted do return Counterexample_Update{status = .Budget_Exhausted, parent_law_id = parent_law_id, new_law_id = max(u32)}
	if synth.status != .Guard_Ready do return Counterexample_Update{status = .Guard_Unseparable, parent_law_id = parent_law_id, new_law_id = max(u32)}
	new_law_id, err := law_admit_rewrite(reg, cs, parent_law_id, synth.guard, synth.guard_mask, measure_before, measure_after)
	if err != .None {
		return Counterexample_Update{status = .Admission_Rejected, parent_law_id = parent_law_id, new_law_id = max(u32), guard_mask = synth.guard_mask, feature_count = synth.feature_count, term_count = synth.term_count, law_error = err}
	}
	return Counterexample_Update{status = .Guard_Admitted, parent_law_id = parent_law_id, new_law_id = new_law_id, guard_mask = synth.guard_mask, feature_count = synth.feature_count, term_count = synth.term_count, law_error = .None}
}

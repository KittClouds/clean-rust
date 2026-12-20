package cbwa_v2

Redteam_Report :: struct {
	seed:                        u64,
	cases_requested:             u32,
	authorization_cases_checked: u32,
	interval_cases_checked:      u32,
	unrelated_conflict_checks:    u32,
	false_auth_proven:           u32,
	false_orphaned:              u32,
	interval_exclusion:          u32,
	conflict_scope_failures:      u32,
	proposer_packets_checked:    u32,
	proposer_false_authority:    u32,
	spoofed_source_accepts:      u32,
	replay_failures:              u32,
	forged_outcome_accepts:       u32,
	quarantine_checks:            u32,
	quarantine_failures:          u32,
}

@(private)
redteam_next :: proc(state: ^u64) -> u64 {
	x := state^
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	state^ = x
	return x
}

@(private)
redteam_exact_counts :: proc(cs: ^Conditioning_State, formula: u32) -> (worlds, allowed: u64) {
	if cs == nil || cs.num_vars > 16 || formula >= u32(len(cs.nodes)) do return 0, 0
	assign := make([]i8, int(cs.num_vars), context.temp_allocator)
	limit := u64(1) << u64(cs.num_vars)
	for mask in 0..<limit {
		for v in 0..<int(cs.num_vars) do assign[v] = i8((mask >> u64(v)) & 1)
		valid := true
		for cl in cs.clauses {
			clause_true := false
			for lit in cl {
				value := assign[lit.var_idx] == 1
				if value != lit.negated { clause_true = true; break }
			}
			if !clause_true { valid = false; break }
		}
		if !valid do continue
		for eq in cs.xor_eqs {
			parity := false
			for v in 0..<min(64, int(cs.num_vars)) {
				if (eq.mask & (u64(1) << u64(v))) != 0 && assign[v] == 1 do parity = !parity
			}
			if parity != eq.rhs { valid = false; break }
		}
		if !valid do continue
		worlds += 1
		if f_eval(cs, formula, assign) do allowed += 1
	}
	return
}

// Small deterministic red-team fuzzer. It only reports falsifiable counters:
// SAT authorization is checked against exhaustive truth tables, while bounded
// count intervals must contain the exact tiny-world model count.
redteam_run_fuzz :: proc(seed: u64 = 20261218, cases: u32 = 256) -> Redteam_Report {
	report := Redteam_Report{seed = seed, cases_requested = cases}
	rng := seed if seed != 0 else u64(1)
	for _ in 0..<cases {
		cs := cond_state_init(4)
		for _ in 0..<int(redteam_next(&rng) % 7) {
			clause_len := 1 + int(redteam_next(&rng) % 3)
			cl := make([]Literal, clause_len, context.temp_allocator)
			for i in 0..<clause_len {
				cl[i] = Literal{var_idx = u16(redteam_next(&rng) % 4), negated = (redteam_next(&rng) & 1) != 0}
			}
			cond_add_clause(&cs, cl)
		}
		if (redteam_next(&rng) & 3) == 0 {
			mask := redteam_next(&rng) & 0xF
			cond_add_xor(&cs, mask, (redteam_next(&rng) & 1) != 0)
		}
		a := f_var(&cs, u16(redteam_next(&rng) % 4))
		b := f_var(&cs, u16(redteam_next(&rng) % 4))
		formula := f_or(&cs, a, b) if (redteam_next(&rng) & 1) != 0 else f_and(&cs, a, b)
		worlds, allowed := redteam_exact_counts(&cs, formula)
		if worlds > 0 {
			report.authorization_cases_checked += 1
			state := cond_safe_action(&cs, formula)
			if allowed == worlds && state != .Auth_Proven do report.false_orphaned += 1
			if allowed < worlds && state == .Auth_Proven do report.false_auth_proven += 1
			if allowed == 0 && state != .Orphaned do report.false_orphaned += 1
			if allowed > 0 && allowed < worlds && state == .Orphaned do report.false_orphaned += 1
		}
		bounds := count_models_with_bounds(&cs, work_budget = 16 + redteam_next(&rng)%128)
		report.interval_cases_checked += 1
		if u128(worlds) < bounds.lower || (!bounds.upper_is_saturated && u128(worlds) > bounds.upper) do report.interval_exclusion += 1
		cond_state_destroy(&cs)
	}
	for _ in 0..<64 {
		cs := cond_state_init(2)
		cond_add_unit(&cs, 1, true)
		cond_add_unit(&cs, 1, false)
		unrelated_action := f_var(&cs, 0)
		relevant_action := f_var(&cs, 1)
		if cond_safe_action(&cs, unrelated_action) != .Auth_Contingent do report.conflict_scope_failures += 1
		if cond_safe_action(&cs, relevant_action) != .Conflict_Quarantined do report.quarantine_failures += 1
		report.unrelated_conflict_checks += 1
		report.quarantine_checks += 1
		cond_state_destroy(&cs)
	}
	redteam_fuzz_proposer_socket(&report, cases, seed)
	return report
}

@(private)
redteam_fuzz_proposer_socket :: proc(report: ^Redteam_Report, cases: u32, seed: u64) {
	if report == nil do return
	rng := seed ~ 0xA5A5_19C3_7E11_42D1
	if rng == 0 do rng = 1
	for i in 0..<cases {
		cs := cond_state_init(4)
		reg := law_registry_init()
		origins := origin_trust_init()
		receipts := proposal_receipts_init()
		_ = origin_trust_register(&origins, 1, 0x111, 0xAAA)
		root := u16(redteam_next(&rng) % 4)
		claimed := u64(0)
		if i % 6 == 5 do claimed = 0x111
		proposal := Untrusted_Law_Proposal{
			source_id = 1,
			proposal_id = u64(i) + 1,
			support_psi = Formula_Id(f_var(&cs, u16(redteam_next(&rng) % 4))),
			guard_psi = Formula_Id(1),
			measure_before = 2,
			measure_after = 1,
			acq_cost = i64(redteam_next(&rng) % 20),
			has_origin_root = claimed != 0,
			origin_root_var = root,
			claimed_origin_id = claimed,
		}
		authenticated_source := u32(1)
		switch i % 6 {
		case 1:
			proposal.support_psi = Formula_Id(max(u32))
		case 2:
			proposal.attempt_cost = -1
		case 3:
			proposal.measure_after = proposal.measure_before
		case 4:
			authenticated_source = 2 // transport identity contradicts payload identity
		case:
		}
		result := proposer_socket_intake(&reg, &cs, &origins, &receipts, authenticated_source, proposal)
		report.proposer_packets_checked += 1
		if result.status == .Accepted || result.status == .Duplicate_Replay {
			if result.law_id >= u32(len(reg.laws)) || cond_safe_action(&cs, u32(reg.laws[result.law_id].effective_psi)) == .Auth_Proven {
				report.proposer_false_authority += 1
			}
			if authenticated_source != proposal.source_id do report.spoofed_source_accepts += 1
		}
		if result.status == .Accepted {
			replay := proposer_socket_intake(&reg, &cs, &origins, &receipts, proposal.source_id, proposal)
			if replay.status != .Duplicate_Replay || replay.law_id != result.law_id || len(reg.laws) != 1 do report.replay_failures += 1
		} else if len(reg.laws) != 0 {
			report.replay_failures += 1
		}
		if result.status == .Accepted && proposal.claimed_origin_id != 0 && authenticated_source != 1 &&
			result.origin_status == .Trusted_Bound {
			report.proposer_false_authority += 1
		}
		evidence := outcome_evidence_init()
		forged := Observed_Outcome{sample_id = 1, source_id = proposal.source_id, state_bits = 0, observed_mask = 1, outcome = false}
		if outcome_evidence_record(&evidence, 99, forged) do report.forged_outcome_accepts += 1
		outcome_evidence_destroy(&evidence)
		proposal_receipts_destroy(&receipts)
		origin_trust_destroy(&origins)
		law_registry_destroy(&reg)
		cond_state_destroy(&cs)
	}
}

redteam_report_passes :: #force_inline proc(report: Redteam_Report) -> bool {
	return report.authorization_cases_checked > 0 && report.interval_cases_checked == report.cases_requested &&
		report.unrelated_conflict_checks == 64 && report.quarantine_checks == 64 &&
		report.proposer_packets_checked == report.cases_requested && report.false_auth_proven == 0 &&
		report.false_orphaned == 0 && report.proposer_false_authority == 0 && report.spoofed_source_accepts == 0 &&
		report.replay_failures == 0 && report.forged_outcome_accepts == 0 && report.interval_exclusion == 0 &&
		report.conflict_scope_failures == 0 && report.quarantine_failures == 0
}

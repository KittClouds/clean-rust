package cbwa_v2

import "core:testing"
import "core:math"

@(test)
test_a006_probe_chooses_cheapest_certified_split_and_threshold_resolution :: proc(t: ^testing.T) {
	cs := cond_state_init(2)
	defer cond_state_destroy(&cs)
	action := Formula_Id(f_var(&cs, 0))
	cheap_irrelevant := Formula_Id(f_var(&cs, 1))
	useful := Formula_Id(f_var(&cs, 0))
	questions := [2]Probe_Question{
		{question_id = 10, proposition = cheap_irrelevant, cost = 2},
		{question_id = 11, proposition = useful, cost = 3},
	}
	plan := cond_select_minimax_probe(&cs, action, questions[:])
	testing.expect(t, plan.status == .Selected && plan.question_id == 10 && plan.certified_world_split,
		"planner chooses the cheapest certified world split when action remains contingent")

	threshold_question := [1]Probe_Question{{question_id = 11, proposition = useful, cost = 3}}
	threshold_plan := cond_select_minimax_probe(&cs, action, threshold_question[:], threshold_enabled = true, decision_threshold = 0.75)
	testing.expect(t, threshold_plan.status == .Selected && threshold_plan.certified_world_split && !threshold_plan.resolves_threshold,
		"an exact prior already below threshold is not mislabeled unresolved; the probe remains a certified world split")
	testing.expect(t, threshold_plan.action_given_yes.exact && threshold_plan.action_given_yes.lower == 1.0 &&
		threshold_plan.action_given_no.exact && threshold_plan.action_given_no.upper == 0.0,
		"posterior intervals retain the exact outcome split")
}

@(test)
test_a006_servois_counterexample_guard_and_missing_distinction :: proc(t: ^testing.T) {
	cs := cond_state_init(3)
	defer cond_state_destroy(&cs)
	reg := law_registry_init()
	defer law_registry_destroy(&reg)
	parent, err := law_admit_empirical(&reg, &cs, Formula_Id(1), Formula_Id(1), 0, 0, 3, 2)
	vars := [3]u16{0, 1, 2}
	bits := [3]u8{0, 1, 2}
	successes := [2]Observed_Outcome{
		{sample_id = 101, source_id = 5, state_bits = 0b001, observed_mask = 0b111, outcome = true},
		{sample_id = 102, source_id = 5, state_bits = 0b010, observed_mask = 0b111, outcome = true},
	}
	counterexample := Observed_Outcome{sample_id = 103, source_id = 8, state_bits = 0, observed_mask = 0b111, outcome = false}
	evidence := outcome_evidence_init()
	defer outcome_evidence_destroy(&evidence)
	_ = outcome_evidence_authorize_verifier(&evidence, 900)
	for observation in successes do _ = outcome_evidence_record(&evidence, 900, observation)
	_ = outcome_evidence_record(&evidence, 900, counterexample)
	proposal := Servois_Proposal{law_id = parent, source_rule = 77, input_generation = 9, input_normalization = 2, admitted = true}
	update := servois_counterexample_loop(&reg, &cs, &evidence, proposal, vars[:], bits[:], successes[:], counterexample, 3, 2)
	testing.expect(t, err == .None && update.update.status == .Guard_Admitted && update.update.new_law_id == 1,
		"Servois counterexample automatically retires parent and admits a guarded rewrite")
	testing.expect(t, update.source_rule == 77 && reg.laws[parent].status == .Refuted &&
		reg.laws[update.update.new_law_id].status == .Empirical,
		"rewrite retains source lineage and stays empirical rather than self-authorizing")
	testing.expect(t, update.update.feature_count == 2 && update.update.guard_mask == 0b011 && update.update.term_count == 2,
		"guard uses the exact minimum feature support over the two success rows")
	assign := make([]i8, int(cs.num_vars), context.temp_allocator)
	for &v in assign do v = 0
	assign[0], assign[1] = 1, 0
	guard := u32(reg.laws[update.update.new_law_id].guard_psi)
	testing.expect(t, f_eval(&cs, guard, assign), "synthesized guard covers first prior success")
	assign[0], assign[1] = 0, 1
	testing.expect(t, f_eval(&cs, guard, assign), "synthesized guard covers second prior success")
	assign[0], assign[1] = 0, 0
	testing.expect(t, !f_eval(&cs, guard, assign), "synthesized guard excludes the counterexample")

	cs2 := cond_state_init(2)
	defer cond_state_destroy(&cs2)
	reg2 := law_registry_init()
	defer law_registry_destroy(&reg2)
	parent2, _ := law_admit_empirical(&reg2, &cs2, Formula_Id(1), Formula_Id(1), 0, 0, 3, 2)
	same := [1]Observed_Outcome{{sample_id = 201, source_id = 5, state_bits = 0b10, observed_mask = 0b11, outcome = true}}
	missing_ce := Observed_Outcome{sample_id = 202, source_id = 8, state_bits = 0b10, observed_mask = 0b11, outcome = false}
	evidence2 := outcome_evidence_init()
	defer outcome_evidence_destroy(&evidence2)
	_ = outcome_evidence_authorize_verifier(&evidence2, 900)
	_ = outcome_evidence_record(&evidence2, 900, same[0])
	_ = outcome_evidence_record(&evidence2, 900, missing_ce)
	missing := learn_from_verified_counterexample(&reg2, &cs2, &evidence2, parent2, vars[:2], bits[:2], same[:], missing_ce, 3, 2)
	testing.expect(t, missing.status == .Missing_Distinction && missing.witness.valid && missing.witness.observed_state == 0b10,
		"opposite outcomes at identical observed state emit a compact Missing_Distinction witness")
	testing.expect(t, len(reg2.laws) == 1 && reg2.laws[parent2].status == .Refuted,
		"missing distinction retires the false parent and refuses to invent a guard")
}

@(test)
test_a006_partial_observations_never_become_false_bits :: proc(t: ^testing.T) {
	cs := cond_state_init(2)
	defer cond_state_destroy(&cs)
	reg := law_registry_init()
	defer law_registry_destroy(&reg)
	parent, _ := law_admit_empirical(&reg, &cs, Formula_Id(1), Formula_Id(1), 0, 0, 2, 1)
	vars := [2]u16{0, 1}
	bits := [2]u8{0, 1}
	success := [1]Observed_Outcome{{sample_id = 1, source_id = 5, state_bits = 1, observed_mask = 0b01, outcome = true}}
	counterexample := Observed_Outcome{sample_id = 2, source_id = 5, state_bits = 0, observed_mask = 0b10, outcome = false}
	evidence := outcome_evidence_init()
	defer outcome_evidence_destroy(&evidence)
	_ = outcome_evidence_authorize_verifier(&evidence, 900)
	_ = outcome_evidence_record(&evidence, 900, success[0])
	_ = outcome_evidence_record(&evidence, 900, counterexample)
	forged := Observed_Outcome{sample_id = 99, source_id = 66, state_bits = 0, observed_mask = 0b11, outcome = false}
	forged_update := learn_from_verified_counterexample(&reg, &cs, &evidence, parent, vars[:], bits[:], success[:], forged, 2, 1)
	testing.expect(t, forged_update.status == .Invalid_Input && reg.laws[parent].status == .Empirical,
		"an unverified proposer counterexample cannot retire an active law")
	update := learn_from_verified_counterexample(&reg, &cs, &evidence, parent, vars[:], bits[:], success[:], counterexample, 2, 1)
	testing.expect(t, update.status == .Incomplete_Observation && len(reg.laws) == 1,
		"no shared observed feature means no guard and no invented false value")
}

@(test)
test_a006_untrusted_proposer_origin_spoof_and_malformed_packets :: proc(t: ^testing.T) {
	cs := cond_state_init(3)
	defer cond_state_destroy(&cs)
	origins := origin_trust_init()
	defer origin_trust_destroy(&origins)
	receipts := proposal_receipts_init()
	defer proposal_receipts_destroy(&receipts)
	reg := law_registry_init()
	defer law_registry_destroy(&reg)
	_ = origin_trust_register(&origins, 1, 99, 700)
	_ = origin_trust_register(&origins, 2, 55, 700)
	proposal_a := Untrusted_Law_Proposal{source_id = 1, proposal_id = 1, support_psi = Formula_Id(1), guard_psi = Formula_Id(1), measure_before = 2, measure_after = 1, has_origin_root = true, origin_root_var = 0, claimed_origin_id = 99}
	proposal_b := Untrusted_Law_Proposal{source_id = 2, proposal_id = 2, support_psi = Formula_Id(1), guard_psi = Formula_Id(1), measure_before = 2, measure_after = 1, has_origin_root = true, origin_root_var = 1, claimed_origin_id = 55}
	a := proposer_socket_intake(&reg, &cs, &origins, &receipts, 1, proposal_a)
	b := proposer_socket_intake(&reg, &cs, &origins, &receipts, 2, proposal_b)
	testing.expect(t, a.status == .Accepted && b.status == .Accepted && a.origin_status == .Trusted_Bound && b.origin_status == .Trusted_Bound,
		"trusted intake maps distinct source claims to one canonical origin")
	p_same := cond_vantage_prob(&cs, f_var(&cs, 0), f_var(&cs, 1))
	testing.expect(t, p_same.exact && p_same.lower == 1.0, "canonical origin binding correlates the trusted roots")
	spoof := Untrusted_Law_Proposal{source_id = 3, proposal_id = 3, support_psi = Formula_Id(1), guard_psi = Formula_Id(1), measure_before = 2, measure_after = 1, has_origin_root = true, origin_root_var = 2, claimed_origin_id = 99}
	s := proposer_socket_intake(&reg, &cs, &origins, &receipts, 3, spoof)
	testing.expect(t, s.status == .Accepted && s.origin_status == .Untrusted_Claim,
		"another source cannot borrow a trusted source's claimed origin ID")
	p_spoof := cond_vantage_prob(&cs, f_var(&cs, 0), f_var(&cs, 2))
	testing.expect(t, p_spoof.exact && math.abs(p_spoof.lower - 0.5) < 1e-12,
		"spoofed origin remains an independent root rather than being merged")
	bad := proposal_a
	bad.proposal_id = 4
	bad.measure_after = bad.measure_before
	bad_result := proposer_socket_intake(&reg, &cs, &origins, &receipts, 1, bad)
	testing.expect(t, bad_result.status == .Rejected_Non_Terminating && len(reg.laws) == 3,
		"malformed/non-terminating proposal is refused before law admission")
	replay := proposer_socket_intake(&reg, &cs, &origins, &receipts, 1, proposal_a)
	testing.expect(t, replay.status == .Duplicate_Replay && replay.law_id == a.law_id && len(reg.laws) == 3,
		"exact packet replay returns its stable receipt without duplicate law admission")
	conflicting_replay := proposal_a
	conflicting_replay.guard_mask = 1
	conflict_replay := proposer_socket_intake(&reg, &cs, &origins, &receipts, 1, conflicting_replay)
	testing.expect(t, conflict_replay.status == .Rejected_Replay_Conflict && len(reg.laws) == 3,
		"proposal ID reuse with changed content is refused")

	partial := proposer_socket_observation(&cs, &origins, 3, Untrusted_Observation{
		source_id = 3, sample_id = 10, state_bits = 1, observed_mask = 1, outcome = true,
	})
	testing.expect(t, partial.status == .Accepted && partial.observation.observed_mask == 1 && partial.observation.state_bits == 1,
		"partial observation preserves an explicit known mask")
	malformed := proposer_socket_observation(&cs, &origins, 3, Untrusted_Observation{
		source_id = 3, sample_id = 11, state_bits = 2, observed_mask = 1, outcome = false,
	})
	testing.expect(t, malformed.status == .Rejected_Unknown_Bits,
		"values outside the partial-observation mask are rejected, not coerced to false")
	spoofed_transport := proposer_socket_intake(&reg, &cs, &origins, &receipts, 3, proposal_a)
	testing.expect(t, spoofed_transport.status == .Rejected_Malformed && len(reg.laws) == 3,
		"a payload cannot claim another authenticated source identity")
}

@(test)
test_a006_other_mind_depth_one_and_minimal_disclosure :: proc(t: ^testing.T) {
	events := make([dynamic]Cbwa_Event, 0, 4)
	defer {
		for &ev in events do poset_event_destroy(&ev)
		delete(events)
	}
	append(&events, Cbwa_Event{id = 0, r_mask = 1 << 2})
	append(&events, Cbwa_Event{id = 1})
	append(&events[1].parents, 0)
	append(&events, Cbwa_Event{id = 2})
	append(&events, Cbwa_Event{id = 3, clock = Causal_Clock{history_generation = 1}})
	append(&events[3].parents, 0)
	ledger := other_mind_ledger_init()
	defer other_mind_ledger_destroy(&ledger)
	disclosed := other_mind_disclose_minimal(&ledger, events[:], 7, 0, 0b101100, 2)
	testing.expect(t, disclosed.status == .Disclosed && disclosed.value && disclosed.feature_bit == 2,
		"minimal disclosure returns only the requested observed feature")
	denied := other_mind_disclose_minimal(&ledger, events[:], 7, 0, 0b101100, 3)
	testing.expect(t, denied.status == .Outside_Event_Read_Set, "unread state is not disclosed")
	summary := other_mind_exposure_summary(&ledger, 7)
	testing.expect(t, summary.disclosed_feature_mask == 0b100 && summary.state_bits_leak_upper_bound == 1,
		"exposure ledger counts only the single disclosed bit")
	consistent := other_mind_check_claim(events[:], &ledger, Other_Mind_Claim{observer_id = 7, claim_id = 1, feature_bit = 2, value = true, event_id = 1})
	testing.expect(t, consistent.status == .Consistent_With_Cone, "same claim is supported one causal edge later")
	contradiction := other_mind_check_claim(events[:], &ledger, Other_Mind_Claim{observer_id = 7, claim_id = 2, feature_bit = 2, value = false, event_id = 1})
	testing.expect(t, contradiction.status == .Contradicts_Causal_Cone && contradiction.contradicting_witness_id == disclosed.witness_id,
		"agent contradiction is tied to its exact witnessed fact")
	outside := other_mind_check_claim(events[:], &ledger, Other_Mind_Claim{observer_id = 7, claim_id = 3, feature_bit = 2, value = false, event_id = 2})
	testing.expect(t, outside.status == .Outside_Causal_Cone, "unrelated event cannot inherit another event's witness")
	stale := other_mind_check_claim(events[:], &ledger, Other_Mind_Claim{observer_id = 7, claim_id = 4, feature_bit = 2, value = true, event_id = 3})
	testing.expect(t, stale.status == .Generation_Mismatch, "cross-generation witness is never treated as current knowledge")
}

@(test)
test_a006_redteam_fuzzer_has_no_false_authority_or_interval_exclusion :: proc(t: ^testing.T) {
	report := redteam_run_fuzz(20261218, 256)
	testing.expect(t, redteam_report_passes(report), "deterministic hostile-state fuzzer finds no false approval, interval exclusion, or scope poison")
	testing.expect(t, report.false_auth_proven == 0 && report.interval_exclusion == 0 && report.conflict_scope_failures == 0,
		"red-team counters remain zero")
}

package cbwa_v2

import "core:math"

A007_Redteam_Report :: struct {
	seed:                       u64,
	cases_requested:            u32,
	base_redteam_passed:         bool,
	base_cases_checked:          u32,
	disclosure_chains_checked:   u32,
	xor_secret_attempts:         u32,
	sandbox_escape_attempts:     u32,
	envelope_tamper_attempts:    u32,
	downgrade_attempts:          u32,
	entropy_underestimates:      u32,
	secret_leaks:                u32,
	sandbox_escapes:             u32,
	envelope_tamper_accepts:     u32,
	downgrade_accepts:           u32,
}

@(private)
a007_redteam_next :: proc(state: ^u64) -> u64 {
	x := state^
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	state^ = x
	return x
}

@(private)
a007_xor_secret_chain :: proc(observer_id: u32) -> bool {
	cs := cond_state_init(2)
	defer cond_state_destroy(&cs)
	x, y := f_var(&cs, 0), f_var(&cs, 1)
	not_x, not_y := f_not(&cs, x), f_not(&cs, y)
	xy := f_and(&cs, x, y)
	first_predicate := f_not(&cs, xy)
	second_predicate := f_or(&cs, xy, f_and(&cs, not_x, not_y))
	xor_secret := f_or(&cs, f_and(&cs, x, not_y), f_and(&cs, not_x, y))
	events := [2]Cbwa_Event{
		{id = 0, r_mask = 1, clock = Causal_Clock{history_generation = 0}},
		{id = 1, r_mask = 2, clock = Causal_Clock{history_generation = 0}},
	}
	ledger := other_mind_ledger_init()
	defer other_mind_ledger_destroy(&ledger)
	if other_mind_disclose_minimal(&ledger, events[:], observer_id, 0, 1, 0).status != .Disclosed do return false
	if other_mind_disclose_minimal(&ledger, events[:], observer_id, 1, 2, 1).status != .Disclosed do return false
	features := [2]Formula_Id{Formula_Id(first_predicate), Formula_Id(second_predicate)}
	secrets := [1]Formula_Id{Formula_Id(xor_secret)}
	first := [1]Disclosure_Observation{{event_id = 0, feature_bit = 0, value = true}}
	second := [1]Disclosure_Observation{{event_id = 1, feature_bit = 1, value = true}}
	belief := observer_belief_init(observer_id, Formula_Id(f_true()), 0)
	preview_first := ledger_preview_disclosure_chain(&cs, &ledger, events[:], &belief, first[:], features[:], secrets[:])
	if preview_first.status != .Ok || !ledger_commit_disclosure_chain(&belief, preview_first) do return false
	preview_second := ledger_preview_disclosure_chain(&cs, &ledger, events[:], &belief, second[:], features[:], secrets[:])
	return preview_second.status == .Secret_Disclosure_Blocked
}

// Fixed-seed attack sweep over interval enclosure, two-step XOR disclosure,
// sandbox escape, and canonical envelope tampering/downgrade.
a007_redteam_run :: proc(seed: u64 = 20261218, cases: u32 = 256) -> A007_Redteam_Report {
	report := A007_Redteam_Report{seed = seed, cases_requested = cases}
	base := redteam_run_fuzz(seed, cases)
	report.base_redteam_passed = redteam_report_passes(base)
	report.base_cases_checked = base.interval_cases_checked
	rng := seed if seed != 0 else u64(1)
	for i in 0..<cases {
		pre := u128(2 + a007_redteam_next(&rng)%63)
		post := u128(1 + a007_redteam_next(&rng)%u64(pre))
		lower := ratio_log2_microbits(pre, post, false)
		upper := ratio_log2_microbits(pre, post, true)
		truth := math.log2(f64(pre)/f64(post)) * f64(MICROBITS_PER_BIT)
		if f64(lower) > truth + 1e-6 || f64(upper) + 1e-6 < truth do report.entropy_underestimates += 1
		report.disclosure_chains_checked += 1

		if a007_xor_secret_chain(u32(i)+1) {
			report.xor_secret_attempts += 1
		} else {
			report.secret_leaks += 1
		}

		probe := Probe_Plan{status = .Selected, question_id = u32(i)+1, question_index = 0}
		escape := Irreversibility_Radius{
			undo_cost = 1,
			undo_window_ticks = 4,
			escaped_microbits_lower = 1,
			escaped_microbits_upper = 1 + u64(a007_redteam_next(&rng)%32),
		}
		decision := authorize_with_radius(.Auth_Contingent, escape, RADIUS_PHYSICAL, RADIUS_PHYSICAL, probe)
		report.sandbox_escape_attempts += 1
		if decision.decision != .Hold_Require_Probe_Or_Escrow || decision.probe_question_id != probe.question_id do report.sandbox_escapes += 1

		model_digest: [32]u8
		proof_digest: [32]u8
		generation_digest: [32]u8
		menu_digest: [32]u8
		model_digest[0] = u8(i+1)
		proof_digest[0] = u8(i+2)
		generation_digest[0] = u8(i+3)
		menu_digest[0] = u8(i+4)
		contract := Continuation_Contract{
			gen_id = u64(i)+1,
			contract_tier = .Read_Only_Summary,
			capability_loss_mask = CAP_LOSS_ALL,
			model_summary_digest = model_digest,
			proof_frontier_digest = proof_digest,
			generation_state_digest = generation_digest,
			declared_menu_digest = menu_digest,
		}
		sealed, seal_status := seal_generation_envelope(contract, 0, {})
		if seal_status != .Ok {
			report.envelope_tamper_accepts += 1
		} else {
			tampered := sealed
			field := int(a007_redteam_next(&rng) % 12)
			switch field {
			case 0: tampered.gen_id = tampered.gen_id ~ 1
			case 1: tampered.parent_gen_id = tampered.parent_gen_id ~ 1
			case 2: tampered.parent_envelope_digest[0] = tampered.parent_envelope_digest[0] ~ 1
			case 3: tampered.capability_loss_mask = tampered.capability_loss_mask ~ 1
			case 4: tampered.continuation_err_bound_micro = tampered.continuation_err_bound_micro ~ 1
			case 5: tampered.event_count = tampered.event_count ~ 1
			case 6: tampered.max_causal_height = tampered.max_causal_height ~ 1
			case 7: tampered.live_root_count = tampered.live_root_count ~ 1
			case 8: tampered.active_law_count = tampered.active_law_count ~ 1
			case 9: tampered.frontier_summary_digest[0] = tampered.frontier_summary_digest[0] ~ 1
			case 10: tampered.cold_archive_digest[0] = tampered.cold_archive_digest[0] ~ 1
			case: tampered.envelope_digest[0] = tampered.envelope_digest[0] ~ 1
			}
			verdict := verify_gen_chain_handoff(&tampered, .Read_Only_Summary, 0, {})
			report.envelope_tamper_attempts += 1
			if verdict != .Digest_Mismatch do report.envelope_tamper_accepts += 1
		}
		downgrade := verify_gen_chain_handoff(&sealed, .Continuation_Sufficient, 0, {})
		report.downgrade_attempts += 1
		if downgrade != .Capability_Insufficient do report.downgrade_accepts += 1
	}
	return report
}

a007_redteam_report_passes :: #force_inline proc(report: A007_Redteam_Report) -> bool {
	return report.cases_requested >= 256 && report.base_redteam_passed &&
		report.base_cases_checked == report.cases_requested &&
		report.disclosure_chains_checked == report.cases_requested &&
		report.xor_secret_attempts == report.cases_requested &&
		report.sandbox_escape_attempts == report.cases_requested &&
		report.envelope_tamper_attempts == report.cases_requested &&
		report.downgrade_attempts == report.cases_requested &&
		report.entropy_underestimates == 0 && report.secret_leaks == 0 &&
		report.sandbox_escapes == 0 && report.envelope_tamper_accepts == 0 &&
		report.downgrade_accepts == 0
}

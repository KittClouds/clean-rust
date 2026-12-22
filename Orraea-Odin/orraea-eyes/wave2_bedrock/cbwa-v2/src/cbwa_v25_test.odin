package cbwa_v2

import "core:math"
import "core:mem"
import "core:testing"

@(test)
test_a007_t11_radius_order_and_window_lock_in :: proc(t: ^testing.T) {
	values := [4]Irreversibility_Radius{
		RADIUS_EPISTEMIC,
		{undo_cost = 1, undo_window_ticks = 50, escaped_microbits_lower = 0, escaped_microbits_upper = 1},
		{undo_cost = 2, undo_window_ticks = 10, escaped_microbits_lower = 1, escaped_microbits_upper = 4},
		RADIUS_PHYSICAL,
	}
	inversions := 0
	for a in values {
		if !radius_valid(a) || !radius_leq(a, a) do inversions += 1
		for b in values {
			if radius_leq(a, b) && radius_leq(b, a) && a != b do inversions += 1
			for c in values do if radius_leq(a, b) && radius_leq(b, c) && !radius_leq(a, c) do inversions += 1
		}
	}
	testing.expect(t, inversions == 0, "radius partial order is reflexive, antisymmetric, and transitive")
	testing.expect(t, radius_leq(RADIUS_EPISTEMIC, values[1]) && radius_leq(values[2], RADIUS_PHYSICAL),
		"epistemic and physical radii bound the ordered fixtures")
	testing.expect(t, !radius_leq(values[2], values[1]), "undo-window coordinate reverses the irreversibility order")

	finite := Irreversibility_Radius{undo_cost = 2, undo_window_ticks = 8}
	before := radius_at_tick(100, 107, finite)
	at_deadline := radius_at_tick(100, 108, finite)
	after := radius_at_tick(100, 109, finite)
	testing.expect(t, before.undo_window_ticks == 1 && at_deadline.undo_window_ticks == 0 && after.undo_window_ticks == 0,
		"finite undo window reaches lock-in at its deadline without wrapping")
	infinite := radius_at_tick(max(u64)-5, max(u64), RADIUS_EPISTEMIC)
	testing.expect(t, infinite.undo_window_ticks == max(u64), "explicit infinite duration remains open at the maximum tick")
	saturated := Irreversibility_Radius{undo_cost = 1, undo_window_ticks = 8}
	testing.expect(t, radius_at_tick(max(u64)-4, max(u64)-1, saturated).undo_window_ticks == 1 &&
		radius_at_tick(max(u64)-4, max(u64), saturated).undo_window_ticks == 0,
		"finite deadline saturation is distinct from the infinite-window sentinel")
}

@(test)
test_a007_t12_chained_entropy_and_secret_firewall :: proc(t: ^testing.T) {
	// Standalone information gains are about 0.415 and 1.0 bits, while the
	// chained disclosure narrows four worlds to one and therefore reveals 2 bits.
	naive_a := ratio_log2_microbits(4, 3, false)
	naive_b := ratio_log2_microbits(4, 2, false)
	chained := disclosure_entropy_from_intervals(4, 4, 1, 1)
	testing.expect(t, naive_a + naive_b < 2_000_000 && chained.status == .Ok &&
		chained.lower_microbits == 2_000_000 && chained.upper_microbits == 2_000_000,
		"chained disclosure counts the intersection and does not sum unchained gains")
	unresolved := disclosure_entropy_from_intervals(4, 4, 0, 2)
	testing.expect(t, unresolved.status == .Disclosure_Bound_Unresolved && unresolved.upper_microbits == max(u64),
		"unresolved positive model-count upper bound saturates disclosure risk")
	contradicted := disclosure_entropy_from_intervals(4, 4, 0, 0)
	testing.expect(t, contradicted.status == .Observer_Prior_Contradicted && contradicted.lower_microbits == 0 &&
		contradicted.upper_microbits == max(u64),
		"contradicted observer prior saturates only the fail-closed upper bound")

	for num in u128(2)..=128 {
		for den in u128(1)..=num {
			lo := ratio_log2_microbits(num, den, false)
			hi := ratio_log2_microbits(num, den, true)
			truth := u64(math.ceil(math.log2(f64(num)/f64(den))*f64(MICROBITS_PER_BIT)))
			testing.expect(t, lo <= hi && lo <= truth && truth <= hi,
				"outward microbit bounds enclose tested integer-count ratios")
		}
	}

	cs := cond_state_init(2)
	defer cond_state_destroy(&cs)
	x, y := f_var(&cs, 0), f_var(&cs, 1)
	not_x, not_y := f_not(&cs, x), f_not(&cs, y)
	and_xy := f_and(&cs, x, y)
	event_a := f_not(&cs, and_xy) // three of four worlds
	event_b := f_or(&cs, and_xy, f_and(&cs, not_x, not_y)) // two of four
	secret_xor := f_or(&cs, f_and(&cs, x, not_y), f_and(&cs, not_x, y))
	events := [2]Cbwa_Event{
		{id = 0, r_mask = 1, clock = Causal_Clock{history_generation = 0}},
		{id = 1, r_mask = 2, clock = Causal_Clock{history_generation = 0}},
	}
	ledger := other_mind_ledger_init()
	defer other_mind_ledger_destroy(&ledger)
	first_receipt := other_mind_disclose_minimal(&ledger, events[:], 77, 0, 1, 0)
	second_receipt := other_mind_disclose_minimal(&ledger, events[:], 77, 1, 2, 1)
	testing.expect(t, first_receipt.status == .Disclosed && second_receipt.status == .Disclosed,
		"both chained observations have independent event-read-set attestations")
	features := [2]Formula_Id{Formula_Id(event_a), Formula_Id(event_b)}
	secrets := [1]Formula_Id{Formula_Id(secret_xor)}
	first_obs := [1]Disclosure_Observation{{event_id = 0, feature_bit = 0, value = true}}
	second_obs := [1]Disclosure_Observation{{event_id = 1, feature_bit = 1, value = true}}
	belief := observer_belief_init(77, Formula_Id(f_true()), 0)
	preview_a := ledger_preview_disclosure_chain(&cs, &ledger, events[:], &belief, first_obs[:], features[:], secrets[:])
	testing.expect(t, preview_a.status == .Ok && preview_a.pre_count.lower == 4 && preview_a.post_count.lower == 3,
		"first disclosure leaves both outcomes of the protected XOR possible")
	testing.expect(t, ledger_commit_disclosure_chain(&belief, preview_a), "first disclosure commits only through explicit revision check")
	preview_b := ledger_preview_disclosure_chain(&cs, &ledger, events[:], &belief, second_obs[:], features[:], secrets[:])
	testing.expect(t, preview_b.status == .Secret_Disclosure_Blocked,
		"second disclosure is refused when the chained evidence fixes the protected XOR")
	// Re-run both observations in one preview: the final belief is the same
	// singleton, so the one telescoping bound is exactly two bits.
	belief_all := observer_belief_init(77, Formula_Id(f_true()), 0)
	all_obs := [2]Disclosure_Observation{first_obs[0], second_obs[0]}
	preview_all := ledger_preview_disclosure_chain(&cs, &ledger, events[:], &belief_all, all_obs[:], features[:], nil)
	testing.expect(t, preview_all.status == .Ok && preview_all.lower_microbits == 2_000_000 &&
		preview_all.upper_microbits == 2_000_000 && belief_all.revision == 0,
		"combined non-mutating preview telescopes to two bits and leaves belief unchanged")
}

@(test)
test_a007_t13_radius_authorization_fail_closed :: proc(t: ^testing.T) {
	probe := Probe_Plan{status = .Selected, question_id = 912, question_index = 0}
	denied_states := [3]Auth_State{.Orphaned, .Conflict_Quarantined, .System_Contradiction}
	for state in denied_states {
		result := authorize_with_radius(state, RADIUS_EPISTEMIC, RADIUS_PHYSICAL, RADIUS_PHYSICAL, probe)
		testing.expect(t, result.decision == .Refuse_Base_Denied, "denied base state cannot be revived by a permissive radius")
	}
	no_leak := Irreversibility_Radius{undo_cost = 1, undo_window_ticks = 4, escaped_microbits_lower = 0, escaped_microbits_upper = 0}
	safe_probe := authorize_with_radius(.Auth_Contingent, no_leak, RADIUS_PHYSICAL, RADIUS_PHYSICAL, probe)
	testing.expect(t, safe_probe.decision == .Allow_Sandbox_Probe && safe_probe.probe_question_id == 912,
		"contingent action may probe inside sandbox cap only with zero disclosure upper bound")
	one_microbit := no_leak
	one_microbit.escaped_microbits_lower = 1
	one_microbit.escaped_microbits_upper = 1
	unsafe_probe := authorize_with_radius(.Auth_Contingent, one_microbit, RADIUS_PHYSICAL, RADIUS_PHYSICAL, probe)
	testing.expect(t, unsafe_probe.decision == .Hold_Require_Probe_Or_Escrow && unsafe_probe.probe_question_id == 912,
		"any positive disclosure risk holds contingent action and carries the selected minimax probe")
	committed_too_risky := authorize_with_radius(.Auth_Proven, RADIUS_PHYSICAL, no_leak, RADIUS_PHYSICAL, probe)
	testing.expect(t, committed_too_risky.decision == .Refuse_Irreversibility_Exceeded,
		"proven semantic authority does not bypass the mission irreversibility cap")
}

@(test)
test_a007_t14_envelope_chain_canonical_hash_and_selective_history :: proc(t: ^testing.T) {
	model_digest: [32]u8
	proof_digest: [32]u8
	generation_digest: [32]u8
	menu_digest: [32]u8
	model_digest[0], proof_digest[0], generation_digest[0], menu_digest[0] = 1, 2, 3, 4
	base_contract := Continuation_Contract{
		gen_id = 1,
		contract_tier = .Read_Only_Summary,
		capability_loss_mask = CAP_LOSS_ALL,
		continuation_err_bound_micro = 0,
		event_count = 4,
		max_causal_height = 3,
		live_root_count = 2,
		active_law_count = 1,
		model_summary_digest = model_digest,
		proof_frontier_digest = proof_digest,
		generation_state_digest = generation_digest,
		declared_menu_digest = menu_digest,
	}
	g1, verdict := seal_generation_envelope(base_contract, 0, {})
	testing.expect(t, verdict == .Ok && compute_envelope_digest(&g1) == g1.envelope_digest,
		"generation envelope seals with canonical 160-byte SHA-256")
	testing.expect(t, verify_gen_chain_handoff(&g1, .Read_Only_Summary, 0, {}) == .Ok &&
		verify_gen_chain_handoff(&g1, .Continuation_Sufficient, 0, {}) == .Capability_Insufficient,
		"read-only summary meets only its declared continuation tier")
	testing.expect(t, g1.capability_loss_mask != 0, "insufficient read-only tier records its capability losses")

	corrupted := g1
	corrupted.abi_version = corrupted.abi_version ~ 1
	testing.expect(t, verify_gen_chain_handoff(&corrupted, .Read_Only_Summary, 0, {}) == .Digest_Mismatch,
		"canonical ABI field mutation is caught by digest before version dispatch")
	corrupted = g1; corrupted.gen_id = corrupted.gen_id ~ 1
	testing.expect(t, verify_gen_chain_handoff(&corrupted, .Read_Only_Summary, 0, {}) == .Digest_Mismatch, "generation tamper refused")
	corrupted = g1; corrupted.parent_gen_id = corrupted.parent_gen_id ~ 1
	testing.expect(t, verify_gen_chain_handoff(&corrupted, .Read_Only_Summary, 0, {}) == .Digest_Mismatch, "parent generation tamper refused")
	corrupted = g1; corrupted.parent_envelope_digest[0] = corrupted.parent_envelope_digest[0] ~ 1
	testing.expect(t, verify_gen_chain_handoff(&corrupted, .Read_Only_Summary, 0, {}) == .Digest_Mismatch, "parent digest tamper refused")
	corrupted = g1; corrupted.contract_tier = .Continuation_Sufficient
	testing.expect(t, verify_gen_chain_handoff(&corrupted, .Read_Only_Summary, 0, {}) == .Digest_Mismatch, "tier tamper refused")
	corrupted = g1; corrupted.capability_loss_mask = corrupted.capability_loss_mask ~ 1
	testing.expect(t, verify_gen_chain_handoff(&corrupted, .Read_Only_Summary, 0, {}) == .Digest_Mismatch, "capability mask tamper refused")
	corrupted = g1; corrupted.continuation_err_bound_micro = corrupted.continuation_err_bound_micro ~ 1
	testing.expect(t, verify_gen_chain_handoff(&corrupted, .Read_Only_Summary, 0, {}) == .Digest_Mismatch, "error-bound tamper refused")
	corrupted = g1; corrupted.event_count = corrupted.event_count ~ 1
	testing.expect(t, verify_gen_chain_handoff(&corrupted, .Read_Only_Summary, 0, {}) == .Digest_Mismatch, "event count tamper refused")
	corrupted = g1; corrupted.max_causal_height = corrupted.max_causal_height ~ 1
	testing.expect(t, verify_gen_chain_handoff(&corrupted, .Read_Only_Summary, 0, {}) == .Digest_Mismatch, "height tamper refused")
	corrupted = g1; corrupted.live_root_count = corrupted.live_root_count ~ 1
	testing.expect(t, verify_gen_chain_handoff(&corrupted, .Read_Only_Summary, 0, {}) == .Digest_Mismatch, "root count tamper refused")
	corrupted = g1; corrupted.active_law_count = corrupted.active_law_count ~ 1
	testing.expect(t, verify_gen_chain_handoff(&corrupted, .Read_Only_Summary, 0, {}) == .Digest_Mismatch, "law count tamper refused")
	corrupted = g1; corrupted.frontier_summary_digest[0] = corrupted.frontier_summary_digest[0] ~ 1
	testing.expect(t, verify_gen_chain_handoff(&corrupted, .Read_Only_Summary, 0, {}) == .Digest_Mismatch, "M/P/G summary tamper refused")
	corrupted = g1; corrupted.cold_archive_digest[0] = corrupted.cold_archive_digest[0] ~ 1
	testing.expect(t, verify_gen_chain_handoff(&corrupted, .Read_Only_Summary, 0, {}) == .Digest_Mismatch, "cold H digest tamper refused")
	corrupted = g1; corrupted.envelope_digest[0] = corrupted.envelope_digest[0] ~ 1
	testing.expect(t, verify_gen_chain_handoff(&corrupted, .Read_Only_Summary, 0, {}) == .Digest_Mismatch, "envelope digest tamper refused")

	cont_contract := base_contract
	cont_contract.gen_id = 2
	cont_contract.contract_tier = .Continuation_Sufficient
	cont_contract.capability_loss_mask = CAP_LOSS_RAW_CLOCK_COMPARE | CAP_LOSS_PRE_CUT_RETRACTION | CAP_LOSS_EXACT_MODEL_COUNT
	cont_contract.continuation_err_bound_micro = 25
	g2, v2 := seal_generation_envelope(cont_contract, g1.gen_id, g1.envelope_digest)
	testing.expect(t, v2 == .Ok && verify_gen_chain_handoff(&g2, .Continuation_Sufficient, g1.gen_id, g1.envelope_digest) == .Ok,
		"continuation-sufficient child binds the exact parent envelope")
	testing.expect(t, verify_gen_chain_handoff(&g2, .Revision_Capable_Crystal, g1.gen_id, g1.envelope_digest) == .Capability_Insufficient,
		"summary tier cannot satisfy revision-capable H requirement")
	testing.expect(t, verify_gen_chain_handoff(&g2, .Continuation_Sufficient, 0, {}) == .Broken_Gen_Chain,
		"wrong active parent is rejected")

	crystal_bytes := [8]u8{'a','b','c','d','e','f','g','h'}
	archive_digest := sha256_bytes(crystal_bytes[:])
	crystal_records := [2]Cold_History_Record{
		{event_id = 10, causal_height = 4, offset = 0, byte_count = 3, digest = sha256_bytes(crystal_bytes[0:3])},
		{event_id = 20, causal_height = 9, offset = 4, byte_count = 4, digest = sha256_bytes(crystal_bytes[4:8])},
	}
	crystal := Cold_History_Crystal_View{gen_id = 3, archive_digest = archive_digest, bytes = crystal_bytes[:], records = crystal_records[:]}
	revision_contract := base_contract
	revision_contract.gen_id = 3
	revision_contract.contract_tier = .Revision_Capable_Crystal
	revision_contract.capability_loss_mask = 0
	revision_contract.cold_history_digest = archive_digest
	g3, v3 := seal_generation_envelope(revision_contract, g2.gen_id, g2.envelope_digest)
	testing.expect(t, v3 == .Ok && verify_gen_chain_handoff(&g3, .Revision_Capable_Crystal, g2.gen_id, g2.envelope_digest) == .Ok,
		"revision-capable generation carries exact cold H and a valid chain")
	selection := [2]u64{20, 10}
	views: [2]History_Record_View
	written, selection_status := reconstitute_from_sealed_generation(&g3, &crystal, selection[:], views[:])
	testing.expect(t, selection_status == .Ok && written == 2 && views[0].event_id == 20 && views[0].causal_height == 9 &&
		len(views[0].bytes) == 4 && views[0].bytes[0] == 'e' && views[1].event_id == 10 && views[1].bytes[2] == 'c',
		"selective H reconstitution returns verified zero-copy record spans")
	bad_records := crystal_records
	bad_records[0].digest[0] = bad_records[0].digest[0] ~ 1
	bad_crystal := crystal
	bad_crystal.records = bad_records[:]
	_, bad_record_status := reconstitute_from_sealed_generation(&g3, &bad_crystal, selection[:], views[:])
	testing.expect(t, bad_record_status == .Record_Digest_Mismatch, "corrupt selected H record is refused")
	bad_bytes := crystal_bytes
	bad_bytes[1] = bad_bytes[1] ~ 1
	bad_crystal = crystal
	bad_crystal.bytes = bad_bytes[:]
	_, bad_archive_status := reconstitute_from_sealed_generation(&g3, &bad_crystal, selection[:], views[:])
	testing.expect(t, bad_archive_status == .Archive_Digest_Mismatch, "cold archive content drift is refused before selection")

	missing_h := g3
	missing_h.cold_archive_digest = {}
	missing_h.envelope_digest = compute_envelope_digest(&missing_h)
	testing.expect(t, verify_gen_chain_handoff(&missing_h, .Revision_Capable_Crystal, g2.gen_id, g2.envelope_digest) == .Missing_Cold_Crystal_Digest,
		"revision tier with no exact H digest is rejected")

	cs := cond_state_init(1)
	defer cond_state_destroy(&cs)
	assign := [1]i8{1}
	mixed_events := [2]Cbwa_Event{
		{clock = Causal_Clock{history_generation = 1}},
		{clock = Causal_Clock{history_generation = 2}},
	}
	_, _, raw_clock_status := query_interval_single_world(mixed_events[:], &cs, assign[:], 0, 1)
	testing.expect(t, raw_clock_status == .History_Generation_Mismatch,
		"sealed summary does not weaken raw mixed-generation query refusal")

	// The fixed-size hash path and selective views allocate no heap memory.
	ta: mem.Tracking_Allocator
	mem.tracking_allocator_init(&ta, context.allocator)
	defer mem.tracking_allocator_destroy(&ta)
	old_allocator := context.allocator
	context.allocator = mem.tracking_allocator(&ta)
	defer context.allocator = old_allocator
	allocs_before := ta.total_allocation_count
	for _ in 0..<32 {
		_ = compute_envelope_digest(&g3)
		_, _ = reconstitute_from_sealed_generation(&g3, &crystal, selection[:], views[:])
	}
	testing.expect(t, ta.total_allocation_count == allocs_before, "canonical envelope and cold selection have zero warm heap allocations")
}

@(private)
missing_distinction_fixture :: proc(history_a, history_b: u64) -> Counterexample_Update {
	cs := cond_state_init(2)
	defer cond_state_destroy(&cs)
	reg := law_registry_init()
	defer law_registry_destroy(&reg)
	parent, _ := law_admit_empirical(&reg, &cs, Formula_Id(1), Formula_Id(1), 0, 0, 3, 2)
	evidence := outcome_evidence_init()
	defer outcome_evidence_destroy(&evidence)
	_ = outcome_evidence_authorize_verifier(&evidence, 99)
	success := Observed_Outcome{sample_id = 501, source_id = 7, state_bits = 1, observed_mask = 3, outcome = true,
		observed_signature_hash = 0x1122334455667788, gen_id = 9, causal_height = 4, history_digest = history_a}
	counterexample := Observed_Outcome{sample_id = 502, source_id = 8, state_bits = 1, observed_mask = 3, outcome = false,
		observed_signature_hash = 0x1122334455667788, gen_id = 9, causal_height = 12, history_digest = history_b}
	_ = outcome_evidence_record(&evidence, 99, success)
	_ = outcome_evidence_record(&evidence, 99, counterexample)
	vars := [2]u16{0, 1}
	state_bits := [2]u8{0, 1}
	successes := [1]Observed_Outcome{success}
	return learn_from_verified_counterexample(&reg, &cs, &evidence, parent, vars[:], state_bits[:], successes[:], counterexample, 3, 2)
}

@(test)
test_a007_t15_history_aware_missing_distinction_witness :: proc(t: ^testing.T) {
	current := missing_distinction_fixture(700, 700)
	historical := missing_distinction_fixture(700, 900)
	testing.expect(t, current.status == .Missing_Distinction && current.witness.origin_class == .Current_State_Aliasing,
		"same visible state with same history remains present-state aliasing")
	testing.expect(t, historical.status == .Missing_Distinction && historical.witness.origin_class == .Historical_Continuation_Divergence &&
		historical.witness.observed_signature_hash == 0x1122334455667788 && historical.witness.outcome_a_receipt_id == 501 &&
		historical.witness.outcome_b_receipt_id == 502 && historical.witness.gen_id == 9 &&
		historical.witness.causal_height_a == 4 && historical.witness.causal_height_b == 12 &&
		historical.witness.history_digest_a == 700 && historical.witness.history_digest_b == 900,
		"verified opposite outcomes with matching present signature and different H carry a history-divergence witness")
	unknown_history := missing_distinction_fixture(0, 900)
	testing.expect(t, unknown_history.status == .Missing_Distinction && unknown_history.witness.origin_class == .Current_State_Aliasing,
		"zero or missing history provenance never claims historical divergence")
}

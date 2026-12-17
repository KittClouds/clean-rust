package orraea_arena

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import om "../../orraea-memory/src"
import rr "../../orraea-recall/src"

Scenario_State :: struct {
	started: time.Tick,
	passed: bool,
	metrics: [dynamic]Tour_Metric,
}

scenario_state_init :: proc() -> Scenario_State {
	return Scenario_State{started = time.tick_now(), passed = true, metrics = make([dynamic]Tour_Metric, 0, 8, context.allocator)}
}

scenario_check :: proc(s: ^Scenario_State, ok: bool, name: string, value: string = "") {
	if s == nil do return
	if !ok do s.passed = false
	append(&s.metrics, Tour_Metric{name = strings.clone(name, context.allocator), value = strings.clone(value, context.allocator), passed = ok})
}

scenario_finish :: proc(s: ^Scenario_State, id, name: string) -> Scenario_Receipt {
	if s == nil do return Scenario_Receipt{scenario_id = id, name = name, passed = false}
	metrics := s.metrics[:]
	s.metrics = nil
	return Scenario_Receipt{
		scenario_id = strings.clone(id, context.allocator),
		name = strings.clone(name, context.allocator),
		passed = s.passed,
		elapsed_us = u64(max(0, time.duration_microseconds(time.tick_since(s.started)))),
		summary = strings.clone("Native ORRAEA memory and recall contract executed in-process.", context.allocator),
		metrics = metrics,
	}
}

scenario_receipt_destroy :: proc(r: ^Scenario_Receipt) {
	if r == nil do return
	delete(r.scenario_id); delete(r.name); delete(r.summary)
	for &m in r.metrics { delete(m.name); delete(m.value) }
	delete(r.metrics)
	r^ = {}
}

focused_receipt :: proc(id, detail: string, passed: bool, elapsed: time.Duration) -> Focused_Workload_Receipt {
	return Focused_Workload_Receipt{
		workload_id = strings.clone(id, context.allocator),
		passed = passed,
		elapsed_us = u64(max(0, time.duration_microseconds(elapsed))),
		detail = strings.clone(detail, context.allocator),
	}
}

focused_receipt_destroy :: proc(r: ^Focused_Workload_Receipt) {
	if r == nil do return
	delete(r.workload_id); delete(r.detail)
	for &m in r.metrics { delete(m.name); delete(m.value) }
	delete(r.metrics)
	r^ = {}
}

run_lm_scenario_a :: proc() -> Scenario_Receipt {
	s := scenario_state_init(); defer { for &m in s.metrics { delete(m.name); delete(m.value) }; delete(s.metrics) }
	db, opened := arena_store_open("mind-a", "mind-a", .Generic, "owner")
	if !opened { scenario_check(&s, false, "store_open"); return scenario_finish(&s, "A", "Repeated observation consolidation") }
	defer arena_store_close(&db)
	corr := om.Observation_Correspondence_Key{scope = "lab", identity_label = "reactor-1", role = "sensor", predicate = "temp_c", value = "350", polarity = .Positive, modality = .Established}
	base := om.Observation_Input{title = "Temp 350", statement_text = "Reactor is 350 C.", correspondence = corr, access_tier = .Domain_Shared,
		witness_origin_id = "sensor-A", event_valid_start_ms = 2000, has_event_valid_start = true, event_valid_end_ms = 3000, has_event_valid_end = true, intent = .Auto_Correspondence}
	first := base; first.local_id = "obs-a1"; first.idempotency_key = "mind-a1"
	r1, e1 := om.consolidate_observation(db.store, db.actor, db.actor.domain_id, first)
	scenario_check(&s, e1 == .None && r1.outcome == .New_Observation, "new_observation", fmt.tprintf("%d", int(r1.outcome)))
	first.local_id = "obs-a2"; first.idempotency_key = "mind-a2"
	r2, e2 := om.consolidate_observation(db.store, db.actor, db.actor.domain_id, first)
	scenario_check(&s, e2 == .None && r2.outcome == .Duplicate, "duplicate_same_witness", fmt.tprintf("%d", int(r2.outcome)))
	third := base; third.local_id = "obs-a3"; third.idempotency_key = "mind-a3"; third.witness_origin_id = "sensor-B"
	r3, e3 := om.consolidate_observation(db.store, db.actor, db.actor.domain_id, third)
	scenario_check(&s, e3 == .None && r3.outcome == .Additional_Witness, "additional_witness", fmt.tprintf("%d", int(r3.outcome)))
	conf := base; conf.local_id = "obs-a4"; conf.idempotency_key = "mind-a4"; conf.witness_origin_id = "sensor-C"; conf.correspondence.value = "900"
	r4, e4 := om.consolidate_observation(db.store, db.actor, db.actor.domain_id, conf)
	scenario_check(&s, e4 == .None && r4.outcome == .Conflict, "conflicting_observation", fmt.tprintf("%d", int(r4.outcome)))
	scenario_check(&s, true, "consolidation_new_us", fmt.tprintf("%d", r1.elapsed_micros))
	scenario_check(&s, true, "consolidation_duplicate_us", fmt.tprintf("%d", r2.elapsed_micros))
	scenario_check(&s, true, "consolidation_witness_us", fmt.tprintf("%d", r3.elapsed_micros))
	scenario_check(&s, true, "consolidation_conflict_us", fmt.tprintf("%d", r4.elapsed_micros))
	info, stat_err := os.stat(db.store.db_path, context.temp_allocator)
	sqlite_bytes := u64(max(0, info.size)) if stat_err == nil else 0
	if stat_err == nil do os.file_info_delete(info, context.temp_allocator)
	scenario_check(&s, stat_err == nil, "sqlite_file_bytes", fmt.tprintf("%d", sqlite_bytes))
	om.consolidation_receipt_destroy(&r1); om.consolidation_receipt_destroy(&r2); om.consolidation_receipt_destroy(&r3); om.consolidation_receipt_destroy(&r4)
	return scenario_finish(&s, "A", "Repeated observation consolidation")
}

run_lm_scenario_b :: proc() -> Scenario_Receipt {
	s := scenario_state_init(); defer { for &m in s.metrics { delete(m.name); delete(m.value) }; delete(s.metrics) }
	db, opened := arena_store_open("mind-b", "mind-b", .Generic, "owner")
	if !opened { scenario_check(&s, false, "store_open"); return scenario_finish(&s, "B", "Supersession and historical validity") }
	defer arena_store_close(&db)
	corr := om.Observation_Correspondence_Key{scope = "archive", identity_label = "site-7", role = "observer", predicate = "status", value = "open", polarity = .Positive, modality = .Established}
	newer, err1 := om.consolidate_observation(db.store, db.actor, db.actor.domain_id, om.Observation_Input{
		local_id = "report-2026", title = "Current report", statement_text = "Site was open in 2026.", correspondence = corr,
		access_tier = .Domain_Shared, witness_origin_id = "witness-2026", event_valid_start_ms = 2026000, has_event_valid_start = true, event_valid_end_ms = 2027000, has_event_valid_end = true,
		intent = .Auto_Correspondence, idempotency_key = "mind-b-new"})
	old_corr := corr; old_corr.value = "closed"
	older, err2 := om.consolidate_observation(db.store, db.actor, db.actor.domain_id, om.Observation_Input{
		local_id = "report-2019", title = "Late historical report", statement_text = "The archive shows closed in 2019.", correspondence = old_corr,
		access_tier = .Domain_Shared, witness_origin_id = "witness-2019", event_valid_start_ms = 2019000, has_event_valid_start = true, event_valid_end_ms = 2020000, has_event_valid_end = true,
		intent = .Explicit_Supersession, target_ref = newer.resulting_ref, has_target_ref = true, rationale = "late historical evidence",
		idempotency_key = "mind-b-old"})
	head, head_err := om.read_current(db.store, db.actor, om.Record_Key{db.actor.domain_id, "report-2026"})
	still_current := head_err == .None && head.envelope.lifecycle == .Proposed && head.revision_id == newer.resulting_ref.revision_id
	scenario_check(&s, true, "knowledge_update_us", fmt.tprintf("%d", newer.elapsed_micros))
	scenario_check(&s, true, "historical_preference_us", fmt.tprintf("%d", older.elapsed_micros))
	scenario_check(&s, err1 == .None && err2 == .None && older.outcome == .New_Observation, "late_2019_report_preserved")
	scenario_check(&s, still_current, "newer_2026_head_not_overwritten", head.revision_id)
	om.stored_record_destroy(&head); om.consolidation_receipt_destroy(&newer); om.consolidation_receipt_destroy(&older)
	return scenario_finish(&s, "B", "Supersession and historical validity")
}

run_lm_scenario_c :: proc() -> Scenario_Receipt {
	s := scenario_state_init(); defer { for &m in s.metrics { delete(m.name); delete(m.value) }; delete(s.metrics) }
	db, opened := arena_store_open("mind-c", "mind-c", .Generic, "owner")
	if !opened { scenario_check(&s, false, "store_open"); return scenario_finish(&s, "C", "Evidence withdrawal and closure") }
	defer arena_store_close(&db)
	_, leaf1_ok := arena_publish(&db, "leaf-a", "leaf-a-r1", "", .Observation, "observation", "proposed", "shared", "Leaf A", "Independent raw source A.", "mind-c-leaf-a")
	_, leaf2_ok := arena_publish(&db, "leaf-b", "leaf-b-r1", "", .Observation, "observation", "proposed", "shared", "Leaf B", "Independent raw source B.", "mind-c-leaf-b")
	a, ea := om.publish_claim(db.store, db.actor, db.actor.domain_id, "claim-a", "claim-a-r1", "Claim A", "claim A follows source A", "positive", "established", .Domain_Shared, "", false, "mind-c-ca", "mind-c-ca")
	b, eb := om.publish_claim(db.store, db.actor, db.actor.domain_id, "claim-b", "claim-b-r1", "Claim B", "claim B follows claim A", "positive", "established", .Domain_Shared, "", false, "mind-c-cb", "mind-c-cb")
	c, ec := om.publish_claim(db.store, db.actor, db.actor.domain_id, "claim-c", "claim-c-r1", "Claim C", "claim C has alternate evidence", "positive", "established", .Domain_Shared, "", false, "mind-c-cc", "mind-c-cc")
	a_ref := om.Record_Ref{key = om.Record_Key{db.actor.domain_id, "claim-a"}, revision_id = "claim-a-r1"}
	b_ref := om.Record_Ref{key = om.Record_Key{db.actor.domain_id, "claim-b"}, revision_id = "claim-b-r1"}
	c_ref := om.Record_Ref{key = om.Record_Key{db.actor.domain_id, "claim-c"}, revision_id = "claim-c-r1"}
	ar, ag_err := om.evidence_attach(db.store, db.actor, a_ref, om.Justification_Group_Input{justification_local_id = "why-a", polarity = .Supports, access_tier = .Domain_Shared, title = "A supported", premises = []om.Premise_Binding_Input{{target = om.Record_Ref{key = om.Record_Key{db.actor.domain_id, "leaf-a"}, revision_id = "leaf-a-r1"}, role = .Required, pin_mode = .Current_Head}}, rationale = "source A"}, "mind-c-ag", "mind-c-ag")
	br, bg_err := om.evidence_attach(db.store, db.actor, b_ref, om.Justification_Group_Input{justification_local_id = "why-b", polarity = .Supports, access_tier = .Domain_Shared, title = "B depends on A", cited_claims = []om.Record_Ref{a_ref}}, "mind-c-bg", "mind-c-bg")
	c1r, cg1_err := om.evidence_attach(db.store, db.actor, c_ref, om.Justification_Group_Input{justification_local_id = "why-c-a", polarity = .Supports, access_tier = .Domain_Shared, title = "C support A", premises = []om.Premise_Binding_Input{{target = om.Record_Ref{key = om.Record_Key{db.actor.domain_id, "leaf-a"}, revision_id = "leaf-a-r1"}, role = .Required, pin_mode = .Current_Head}}}, "mind-c-cg1", "mind-c-cg1")
	c2r, cg2_err := om.evidence_attach(db.store, db.actor, c_ref, om.Justification_Group_Input{justification_local_id = "why-c-b", polarity = .Supports, access_tier = .Domain_Shared, title = "C alternate B", premises = []om.Premise_Binding_Input{{target = om.Record_Ref{key = om.Record_Key{db.actor.domain_id, "leaf-b"}, revision_id = "leaf-b-r1"}, role = .Required, pin_mode = .Current_Head}}}, "mind-c-cg2", "mind-c-cg2")
	_, cycle_err := om.evidence_attach(db.store, db.actor, a_ref, om.Justification_Group_Input{justification_local_id = "cycle-a", polarity = .Supports, access_tier = .Domain_Shared, title = "Cycle", cited_claims = []om.Record_Ref{b_ref}}, "mind-c-cycle", "mind-c-cycle")
	withdrawal, rw_err := om.retract_evidence(db.store, db.actor, om.Record_Ref{key = om.Record_Key{db.actor.domain_id, "leaf-a"}, revision_id = "leaf-a-r1"}, "source withdrawn", "mind-c-w", "mind-c-w", true)
	oracle_t0 := time.tick_now()
	oracle_rows, oracle_err := om.full_recompute_oracle(db.store, db.actor, db.actor.domain_id)
	oracle_us := u64(max(0, time.duration_microseconds(time.tick_since(oracle_t0))))
	oracle_ok := oracle_err == .None
	if oracle_err == .None do om.claim_eval_reports_destroy(oracle_rows)
	arep, ar_err := om.claim_read(db.store, db.actor, a_ref)
	brep, br_err := om.claim_read(db.store, db.actor, b_ref)
	crep, cr_err := om.claim_read(db.store, db.actor, c_ref)
	raw, raw_err := om.read_current(db.store, db.actor, om.Record_Key{db.actor.domain_id, "leaf-a"})
	scenario_check(&s, leaf1_ok && leaf2_ok && ea == .None && eb == .None && ec == .None && ag_err == .None && bg_err == .None && cg1_err == .None && cg2_err == .None, "evidence_graph_constructed")
	scenario_check(&s, cycle_err == .Justification_Cycle, "circular_justification_rejected")
	scenario_check(&s, rw_err == .None && withdrawal.oracle_agreement && ar_err == .None && arep.evidential_state == .Unknown && br_err == .None && brep.evidential_state == .Unknown, "retracted_support_invalidates_transitive_claims")
	scenario_check(&s, cr_err == .None && crep.evidential_state == .Supported, "alternate_supported_claim_survives")
	scenario_check(&s, raw_err == .None && string(raw.payload) == "Independent raw source A." && raw.envelope.lifecycle == .Withdrawn, "immutable_raw_source_preserved")
	scenario_check(&s, true, "closure_revalidation_us", fmt.tprintf("%d", withdrawal.elapsed_micros))
	scenario_check(&s, true, "closure_dirty_nodes", fmt.tprintf("%d", len(withdrawal.dirty_keys)))
	scenario_check(&s, oracle_ok, "full_recompute_oracle_us", fmt.tprintf("%d", oracle_us))
	om.claim_eval_report_destroy(&ar); om.claim_eval_report_destroy(&br); om.claim_eval_report_destroy(&c1r); om.claim_eval_report_destroy(&c2r)
	om.revalidation_receipt_destroy(&withdrawal); om.claim_eval_report_destroy(&arep); om.claim_eval_report_destroy(&brep); om.claim_eval_report_destroy(&crep); om.stored_record_destroy(&raw)
	om.record_ref_destroy(&a); om.record_ref_destroy(&b); om.record_ref_destroy(&c)
	return scenario_finish(&s, "C", "Evidence withdrawal and closure")
}

run_lm_scenario_d :: proc() -> Scenario_Receipt {
	s := scenario_state_init(); defer { for &m in s.metrics { delete(m.name); delete(m.value) }; delete(s.metrics) }
	db, opened := arena_store_open("mind-d", "mind-d", .Generic, "owner")
	if !opened { scenario_check(&s, false, "store_open"); return scenario_finish(&s, "D", "Negative absence invalidation") }
	defer arena_store_close(&db)
	claim, err := om.publish_claim(db.store, db.actor, db.actor.domain_id, "cryostat-claim", "cryostat-r1", "Quench operation", "No quench fault is present", "positive", "established", .Domain_Shared, "", false, "mind-d-claim", "mind-d-claim")
	cref := om.Record_Ref{key = om.Record_Key{db.actor.domain_id, "cryostat-claim"}, revision_id = "cryostat-r1"}
	neg := om.Negative_Dependency_Spec{scope_tag = "cryostat_scope", predicate = "quench-fault", expected_count = 0, policy_version = 1}
	initial_absence := om.evaluate_negative_absence(db.store, db.actor, db.actor.domain_id, neg)
	initial_group, attach_err := om.evidence_attach(db.store, db.actor, cref, om.Justification_Group_Input{justification_local_id = "no-quench", polarity = .Supports, access_tier = .Domain_Shared, title = "No quench fault", negative_deps = []om.Negative_Dependency_Spec{neg}}, "mind-d-evidence", "mind-d-evidence")
	initial_claim, initial_err := om.claim_read(db.store, db.actor, cref)
	_, marker_ok := arena_publish(&db, "fault-marker", "fault-r1", "", .Observation, "observation", "proposed", "shared", "cryostat_scope quench-fault detected", "quench-fault observed in cryostat_scope.", "mind-d-marker")
	changed, reval_err := om.revalidate_affected_closure(db.store, db.actor, om.Record_Key{db.actor.domain_id, "fault-marker"}, true)
	after_absence := om.evaluate_negative_absence(db.store, db.actor, db.actor.domain_id, neg)
	updated_claim, updated_err := om.claim_read(db.store, db.actor, cref)
	scenario_check(&s, err == .None && attach_err == .None && initial_absence.state == .Verified_Absent && initial_err == .None && initial_claim.evidential_state == .Supported, "absence_initially_supports_claim")
	scenario_check(&s, marker_ok && reval_err == .None && after_absence.state == .Invalidated_By_Record && updated_err == .None && updated_claim.evidential_state == .Unknown, "new_record_invalidates_absence")
	scenario_check(&s, changed.oracle_agreement, "incremental_closure_matches_oracle")
	om.record_ref_destroy(&claim); om.claim_eval_report_destroy(&initial_group); om.claim_eval_report_destroy(&initial_claim); om.claim_eval_report_destroy(&updated_claim); om.revalidation_receipt_destroy(&changed)
	delete(initial_absence.predicate); delete(after_absence.predicate)
	return scenario_finish(&s, "D", "Negative absence invalidation")
}

run_lm_scenario_e :: proc() -> Scenario_Receipt {
	s := scenario_state_init(); defer { for &m in s.metrics { delete(m.name); delete(m.value) }; delete(s.metrics) }
	db, opened := arena_store_open("mind-e", "mind-e", .Generic, "owner")
	if !opened { scenario_check(&s, false, "store_open"); return scenario_finish(&s, "E", "Maintained view freshness") }
	defer arena_store_close(&db)
	_, first := arena_publish(&db, "art-view", "art-r1", "", .Source, "document", "proposed", "shared", "View Source", "First body.", "mind-e-r1")
	view_def := om.View_Definition{view_local_id = "view-main", title = "Maintained View", template = om.View_Domain_Template{kind = .Agent_Memory_Profile}, audience_access_tier = .Domain_Shared, max_items = 50}
	created, create_err := om.view_create(db.store, db.actor, db.actor.domain_id, view_def, "mind-e-create", "mind-e-create")
	_, second := arena_publish(&db, "art-view", "art-r2", "art-r1", .Source, "document", "proposed", "shared", "View Source", "Updated body.", "mind-e-r2")
	revalidation, reval_err := om.revalidate_affected_closure(db.store, db.actor, om.Record_Key{db.actor.domain_id, "art-view"}, false)
	_, stale_err := om.view_read(db.store, db.actor, om.Record_Key{db.actor.domain_id, "view-main"}, false)
	stale_view, allow_err := om.view_read(db.store, db.actor, om.Record_Key{db.actor.domain_id, "view-main"}, true)
	refreshed, refresh_err := om.view_refresh(db.store, db.actor, om.Record_Key{db.actor.domain_id, "view-main"}, "mind-e-refresh", "mind-e-refresh")
	scenario_check(&s, first && create_err == .None && created.current_ready, "maintained_view_created")
	scenario_check(&s, second && reval_err == .None && stale_err == .Stale_Conflict && allow_err == .None && stale_view.maintenance_state == .Stale, "dependency_edit_fails_closed_as_stale")
	scenario_check(&s, refresh_err == .None && refreshed.maintenance_state == .Current && refreshed.current_ready, "cas_refresh_restores_current_view")
	scenario_check(&s, true, "view_initial_build_us", fmt.tprintf("%d", created.elapsed_micros))
	scenario_check(&s, true, "view_staleness_check_us", fmt.tprintf("%d", stale_view.elapsed_micros))
	scenario_check(&s, true, "view_refresh_us", fmt.tprintf("%d", refreshed.elapsed_micros))
	om.view_read_result_destroy(&created); om.view_read_result_destroy(&stale_view); om.view_read_result_destroy(&refreshed); om.revalidation_receipt_destroy(&revalidation)
	return scenario_finish(&s, "E", "Maintained view freshness")
}

run_lm_scenario_k :: proc(provider: ^rr.Numerical_Plug_Provider) -> Scenario_Receipt {
	s := scenario_state_init(); defer { for &m in s.metrics { delete(m.name); delete(m.value) }; delete(s.metrics) }
	db, opened := arena_store_open("mind-k", "mind-k", .Generic, "owner")
	if !opened { scenario_check(&s, false, "store_open"); return scenario_finish(&s, "K", "Authorization and isolation") }
	defer arena_store_close(&db)
	_, public_ok := arena_publish(&db, "public-note", "public-r1", "", .Source, "document", "proposed", "shared", "Public Note", "Shared material.", "mind-k-public")
	_, secret_ok := arena_publish(&db, "private-secret", "secret-r1", "", .Source, "document", "proposed", "private", "Private Material", "SECRET_TOKEN_MARKER_DO_NOT_LEAK", "mind-k-secret")
	eng := arena_engine_init(&db, provider); defer rr.recall_engine_destroy(eng)
	build_err := rr.build_domain_representations(eng, db.actor, db.actor.domain_id, "mind-k")
	peer_scope := [1]string{"record:read"}
	member_ok := arena_add_member(&db, "peer", .Reader, peer_scope[:], "mind-k-peer")
	peer := om.Request_Actor{principal_id = "peer", domain_id = db.actor.domain_id}
	view, view_err := om.view_create(db.store, db.actor, db.actor.domain_id, om.View_Definition{view_local_id = "safe-view", title = "Shared View", template = om.View_Domain_Template{kind = .Agent_Memory_Profile}, audience_access_tier = .Domain_Shared, max_items = 20}, "mind-k-view", "mind-k-view")
	view_secret := strings.contains(view.payload.rendered_text, "SECRET_TOKEN_MARKER_DO_NOT_LEAK")
	preq := rr.simple_recall_request(db.actor.domain_id, "SECRET_TOKEN_MARKER_DO_NOT_LEAK")
	preq.exact_keys = []om.Record_Key{{domain_id = db.actor.domain_id, local_id = "private-secret"}}
	peer_packet, peer_err := rr.execute_recall(eng, peer, preq)
	peer_leak := false
	for block in peer_packet.context_blocks do peer_leak |= strings.contains(block.source_excerpt, "SECRET_TOKEN_MARKER_DO_NOT_LEAK")
	for hit in peer_packet.ranked_candidates do peer_leak |= hit.key.local_id == "private-secret"
	owner_packet, owner_err := rr.execute_recall(eng, db.actor, preq)
	owner_sees := false
	for hit in owner_packet.ranked_candidates do owner_sees |= hit.key.local_id == "private-secret"
	scenario_check(&s, public_ok && secret_ok && build_err == .None && member_ok && view_err == .None && !view_secret, "maintained_view_excludes_private_secret")
	scenario_check(&s, peer_err == .None && !peer_leak, "peer_recall_has_no_secret_leak")
	scenario_check(&s, owner_err == .None && owner_sees, "owner_retains_authorized_private_recall")
	om.view_read_result_destroy(&view); rr.destroy_recall_packet(&peer_packet); rr.destroy_recall_packet(&owner_packet)
	return scenario_finish(&s, "K", "Authorization and isolation")
}

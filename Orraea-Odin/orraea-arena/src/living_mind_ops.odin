package orraea_arena

import "core:fmt"
import "core:strconv"
import "core:strings"
import "core:time"
import om "../../orraea-memory/src"
import rr "../../orraea-recall/src"

run_lm_scenario_f :: proc() -> Scenario_Receipt {
	s := scenario_state_init(); defer { for &m in s.metrics { delete(m.name); delete(m.value) }; delete(s.metrics) }
	db, opened := arena_store_open("mind-f", "mind-f", .Generic, "owner")
	if !opened { scenario_check(&s, false, "store_open"); return scenario_finish(&s, "F", "Capability contracts and procedures") }
	defer arena_store_close(&db)
	_, src_ok := arena_publish(&db, "cap-input", "input-r1", "", .Source, "document", "proposed", "shared", "Input", "Manifest input.", "mind-f-input")
	input_ref := om.Record_Ref{key = om.Record_Key{db.actor.domain_id, "cap-input"}, revision_id = "input-r1"}
	cap_ref, cap_err := om.capability_register(db.store, db.actor, db.actor.domain_id, om.Capability_Registration{
		local_id = "cap-check", revision_id = "cap-r1", operation_id = "manifest-check", implementation_id = "arena-v1", version = "1",
		native_op = .Manifest_Integrity_Verify, access_tier = .Domain_Shared, allowed_domain_scopes = []string{db.actor.domain_id},
		side_effect_class = .Pure_Read_Only, reusable = true, input_schema_tag = "source-v1", output_schema_tag = "report-v1"}, "mind-f-cap", "mind-f-cap")
	bad := om.capability_check(db.store, db.actor, om.Capability_Invocation_Input{capability_ref = cap_ref, expected_schema_tag = "wrong", input_refs = []om.Record_Ref{input_ref}, idempotency_key = "mind-f-bad"})
	peer := om.Request_Actor{principal_id = "outsider", domain_id = db.actor.domain_id}
	unauth := om.capability_check(db.store, peer, om.Capability_Invocation_Input{capability_ref = cap_ref, expected_schema_tag = "source-v1", input_refs = []om.Record_Ref{input_ref}, idempotency_key = "mind-f-peer"})
	inv := om.Capability_Invocation_Input{capability_ref = cap_ref, expected_schema_tag = "source-v1", input_refs = []om.Record_Ref{input_ref}, allow_reuse = true, idempotency_key = "mind-f-invoke-1"}
	fresh, fe := om.capability_invoke(db.store, db.actor, inv)
	inv.idempotency_key = "mind-f-invoke-2"
	cached, ce := om.capability_invoke(db.store, db.actor, inv)
	proc_ref, proc_err := om.procedure_register(db.store, db.actor, db.actor.domain_id, om.Procedure_Spec{procedure_id = "proc-check", title = "Manifest Check", version = "1", steps = []om.Procedure_Step{{step_id = "step-1", capability_ref = cap_ref, expected_schema_tag = "source-v1", halt_on_failure = true}}}, "proc-r1", .Domain_Shared, "mind-f-proc", "mind-f-proc")
	proc_read, proc_read_err := om.procedure_read(db.store, db.actor, proc_ref)
	scenario_check(&s, src_ok && cap_err == .None && bad.outcome == .Incompatible, "schema_contract_rejects_incompatible_input")
	scenario_check(&s, unauth.outcome == .Unauthorized, "unauthorized_peer_denied")
	scenario_check(&s, fe == .None && ce == .None && fresh.disposition == .Executed_Fresh && cached.disposition == .Reused_Cached && fresh.output_ref.key.local_id == cached.output_ref.key.local_id, "fresh_then_cached_execution_reuses_output")
	scenario_check(&s, true, "capability_fresh_exec_us", fmt.tprintf("%d", fresh.elapsed_micros))
	scenario_check(&s, true, "capability_reused_exec_us", fmt.tprintf("%d", cached.elapsed_micros))
	scenario_check(&s, proc_err == .None && proc_read_err == .None && len(proc_read.steps) == 1, "procedure_registered_and_readable")
	om.capability_check_report_destroy(&bad); om.capability_check_report_destroy(&unauth)
	om.capability_invocation_outcome_destroy(&fresh); om.capability_invocation_outcome_destroy(&cached)
	om.procedure_spec_destroy(&proc_read)
	// input_ref borrows the actor domain and string literals; only API-returned refs are owned.
	om.record_ref_destroy(&cap_ref); om.record_ref_destroy(&proc_ref)
	return scenario_finish(&s, "F", "Capability contracts and procedures")
}

run_lm_scenario_g :: proc() -> Scenario_Receipt {
	s := scenario_state_init(); defer { for &m in s.metrics { delete(m.name); delete(m.value) }; delete(s.metrics) }
	db, opened := arena_store_open("mind-g", "mind-g", .Generic, "owner")
	if !opened { scenario_check(&s, false, "store_open"); return scenario_finish(&s, "G", "Experiential failure preservation") }
	defer arena_store_close(&db)
	_, source_ok := arena_publish(&db, "raw-failure", "raw-r1", "", .Source, "trace", "proposed", "shared", "Raw Trace", "Compiler failed at boundary 17.", "mind-g-source")
	ref := om.Record_Ref{key = om.Record_Key{db.actor.domain_id, "raw-failure"}, revision_id = "raw-r1"}
	exp_ref, exp_err := om.experience_record(db.store, db.actor, db.actor.domain_id, om.Experience_Input{
		local_id = "failed-run", revision_id = "exp-r1", kind = .Action, title = "Failed compile", action_id = "compile", has_action_id = true,
		tool = "arena-test", has_tool = true, outcome_class = .Failed, outcome_summary = "The compiler rejected the boundary.",
		failure_or_warning_note = "Failure preserved for later diagnosis.", has_failure_note = true, raw_trace_refs = []om.Record_Ref{ref}, access_tier = .Domain_Shared,
	}, "mind-g-experience", "mind-g-experience")
	view, read_err := om.experience_inspect(db.store, db.actor, exp_ref)
	linked := len(view.payload.raw_trace_refs) == 1 && view.payload.raw_trace_refs[0].key.local_id == "raw-failure"
	scenario_check(&s, source_ok && exp_err == .None && read_err == .None && view.payload.outcome_class == .Failed, "failure_outcome_is_preserved")
	scenario_check(&s, linked && view.payload.outcome_summary == "The compiler rejected the boundary.", "failure_links_raw_source_without_masking")
	om.experience_inspect_view_destroy(&view)
	// ref borrows the actor domain and a literal local/revision ID; exp_ref is owned.
	om.record_ref_destroy(&exp_ref)
	return scenario_finish(&s, "G", "Experiential failure preservation")
}

run_lm_scenario_h :: proc() -> Scenario_Receipt {
	s := scenario_state_init(); defer { for &m in s.metrics { delete(m.name); delete(m.value) }; delete(s.metrics) }
	db, opened := arena_store_open("mind-h", "mind-h", .Generic, "owner")
	if !opened { scenario_check(&s, false, "store_open"); return scenario_finish(&s, "H", "Long-horizon task lifecycle") }
	defer arena_store_close(&db)
	key := om.Record_Key{db.actor.domain_id, "task-horizon"}
	created, e0 := om.task_create(db.store, db.actor, db.actor.domain_id, om.Task_Create_Input{local_id = key.local_id, revision_id = "task-r1", title = "Long Task", objective = "Complete six audited transitions", access_tier = .Domain_Shared}, "mind-h-create", "mind-h-create")
	activated, e1 := om.task_claim(db.store, db.actor, key, "task-r2", "task-r2")
	blocked, e2 := om.task_add_blocker(db.store, db.actor, key, om.Task_Blocker{blocker_id = "b-1", reason = "Await dependency"}, "task-r3", "task-r3")
	resolved, e3 := om.task_resolve_blocker(db.store, db.actor, key, "b-1", "Dependency resolved", "task-r4", "task-r4")
	checkpointed, e4 := om.task_checkpoint(db.store, db.actor, key, om.Task_Checkpoint{checkpoint_id = "cp-1", summary = "Blocker resolved; resume safely", cursor = "phase-2", has_cursor = true}, "task-r5", "task-r5")
	resume, resume_err := om.task_resume(db.store, db.actor, key)
	completed, e5 := om.task_complete(db.store, db.actor, key, nil, "task-r6", "task-r6")
	history, history_err := om.task_history(db.store, db.actor, key)
	resolved_ok := resume_err == .None && resume.can_proceed && len(resume.active_blockers) == 0
	scenario_check(&s, e0 == .None && e1 == .None && e2 == .None && e3 == .None && e4 == .None && e5 == .None && resolved_ok, "create_activate_resolve_resume_complete")
	scenario_check(&s, history_err == .None && len(history) == 6, "exact_six_revision_audit_history", "6")
	om.record_ref_destroy(&created); om.record_ref_destroy(&activated); om.record_ref_destroy(&blocked); om.record_ref_destroy(&resolved); om.record_ref_destroy(&checkpointed); om.record_ref_destroy(&completed)
	om.task_resume_report_destroy(&resume); om.task_history_destroy(history)
	return scenario_finish(&s, "H", "Long-horizon task lifecycle")
}

run_lm_scenario_i :: proc() -> Scenario_Receipt {
	s := scenario_state_init(); defer { for &m in s.metrics { delete(m.name); delete(m.value) }; delete(s.metrics) }
	db, opened := arena_store_open("mind-i", "mind-i", .Agent_Memory, "curator")
	if !opened { scenario_check(&s, false, "store_open"); return scenario_finish(&s, "I", "Cross-session Lifeboat continuity") }
	defer arena_store_close(&db)
	cap, cap_err := om.capsule_create(db.store, db.actor, om.Capsule_Create_Request{
		key = om.Record_Key{db.actor.domain_id, "lifeboat-i"}, revision_id = "lifeboat-r1", access_tier = .Domain_Shared, title = "Continuity",
		document = om.Capsule_Document{schema_version = 1, capsule_id = "lifeboat-i", project_id = "arena", curator_principal_id = "curator", status = .Active,
			persona_profile = om.Persona_Profile{agent_role = "Living Mind Custodian", working_identity = "curator"}, execution_state = om.Execution_State{current_focus = "Resume research"}},
		commit_id = "mind-i-create", idempotency_key = "mind-i-create"})
	om.capsule_write_receipt_destroy(&cap)
	report, recruit_err := om.lifeboat_recruit_continuity(db.store, db.actor, om.Record_Ref{key = om.Record_Key{db.actor.domain_id, "lifeboat-i"}, revision_id = "lifeboat-r1"}, db.actor.domain_id)
	persona_ok := report.persona_preserved && report.resume_package.persona_profile.agent_role == "Living Mind Custodian"
	no_model_claim := !report.resume_package.model_instance_continuity_asserted
	scenario_check(&s, true, "lifeboat_recruit_us", fmt.tprintf("%d", report.elapsed_micros))
	scenario_check(&s, cap_err == .None && recruit_err == .None && persona_ok, "persona_and_role_recruited")
	scenario_check(&s, no_model_claim, "model_instance_continuity_not_asserted")
	om.lifeboat_recruitment_report_destroy(&report)
	return scenario_finish(&s, "I", "Cross-session Lifeboat continuity")
}

run_lm_scenario_j :: proc() -> Scenario_Receipt {
	s := scenario_state_init(); defer { for &m in s.metrics { delete(m.name); delete(m.value) }; delete(s.metrics) }
	db, opened := arena_store_open("mind-j", "mind-j", .Generic, "owner")
	if !opened { scenario_check(&s, false, "store_open"); return scenario_finish(&s, "J", "Budgeted maintenance and recovery") }
	defer arena_store_close(&db)
	_, source_ok := arena_publish(&db, "maint-source", "source-r1", "", .Source, "document", "proposed", "shared", "Maintenance Source", "Reconcile this source.", "mind-j-source")
	key := om.Record_Key{db.actor.domain_id, "maint-source"}
	e1 := om.maintenance_enqueue(db.store, db.actor, db.actor.domain_id, "job-1", om.Maintenance_Operation{kind = .Source_Ingestion_Reconcile, target_key = key}, 100, "mind-j-enqueue-1")
	e2 := om.maintenance_enqueue(db.store, db.actor, db.actor.domain_id, "job-2", om.Maintenance_Operation{kind = .Capability_Receipt_Verify, target_key = key}, 100, "mind-j-enqueue-2")
	_, stale_err := om.maintenance_tick(db.store, db.actor, db.actor.domain_id, om.Maintenance_Tick_Options{max_jobs = 2, expected_watermark_unix_ms = 999, has_expected_watermark = true})
	crashed, crash_err := om.maintenance_tick(db.store, db.actor, db.actor.domain_id, om.Maintenance_Tick_Options{max_jobs = 1, expected_watermark_unix_ms = 100, has_expected_watermark = true, simulate_crash_before_commit_id = "job-1", has_simulate_crash_id = true})
	uncertain, list_err := om.maintenance_list(db.store, db.actor, db.actor.domain_id, true, .Uncertain_Side_Effect)
	uncertain_count := len(uncertain)
	om.maintenance_jobs_destroy(uncertain)
	recovered, recover_err := om.maintenance_recover_uncertain(db.store, db.actor, db.actor.domain_id)
	remaining, tick_err := om.maintenance_tick(db.store, db.actor, db.actor.domain_id, om.Maintenance_Tick_Options{max_jobs = 5})
	completed_total := recovered.completed + remaining.completed
	watermark := remaining.new_watermark_unix_ms
	scenario_check(&s, true, "maintenance_tick_us", fmt.tprintf("%d", remaining.elapsed_micros))
	scenario_check(&s, source_ok && e1 == .None && e2 == .None && stale_err == .Stale_Conflict, "budget_and_stale_watermark_cas")
	scenario_check(&s, crash_err == .None && list_err == .None && crashed.uncertain_side_effects == 1 && crashed.skipped_budget == 1 && uncertain_count == 1, "crash_leaves_explicit_uncertain_job")
	scenario_check(&s, recover_err == .None && tick_err == .None && completed_total == 2 && watermark >= 2000, "recovery_completes_both_jobs_and_advances_watermark", "runtime watermark; deterministic 2000 fixture unavailable")
	om.maintenance_tick_report_destroy(&crashed); om.maintenance_tick_report_destroy(&recovered); om.maintenance_tick_report_destroy(&remaining)
	return scenario_finish(&s, "J", "Budgeted maintenance and recovery")
}

run_lm_scenario_focused_support :: proc() -> Focused_Workload_Receipt {
	t0 := time.tick_now()
	db, opened := arena_store_open("focus-support", "focus-support", .Scientific_Library, "owner")
	if !opened do return focused_receipt("complete_supporting_set_delivery", "store open failed", false, time.tick_since(t0))
	defer arena_store_close(&db)
	long_body, _ := strings.repeat("Bounded supporting witness retained in the vault. ", 80, context.allocator)
	defer delete(long_body)
	_, a := arena_publish(&db, "support-a", "support-a-r1", "", .Scientific, "observation", "proposed", "shared", "Witness A", long_body, "focus-support-a")
	_, b := arena_publish(&db, "support-b", "support-b-r1", "", .Evidential, "evidence", "proposed", "shared", "Witness B", "Beta evidence.", "focus-support-b")
	eng := arena_engine_init(&db)
	defer rr.recall_engine_destroy(eng)
	build_err := rr.build_domain_representations(eng, db.actor, db.actor.domain_id, "focus-support")
	req := rr.simple_recall_request(db.actor.domain_id, "finding evidence")
	req.profile = .Library_Evidence
	req.exact_keys = []om.Record_Key{{domain_id = db.actor.domain_id, local_id = "support-a"}, {domain_id = db.actor.domain_id, local_id = "support-b"}}
	req.obligations = []rr.Acquisition_Obligation{{obligation_id = "both-witnesses", description = "both typed witnesses", required_families = []om.Family{.Scientific, .Evidential}, min_witnesses = 2}}
	pkt, err := rr.execute_recall(eng, db.actor, req)
	passed := a && b && build_err == .None && err == .None && len(pkt.obligations) == 1 && pkt.obligations[0].satisfied && pkt.obligations[0].witness_count >= 2
	detail := fmt.aprintf("a=%t b=%t build=%d recall=%d obligations=%d satisfied=%t witnesses=%d", a, b, int(build_err), int(err), len(pkt.obligations), len(pkt.obligations) > 0 && pkt.obligations[0].satisfied, pkt.obligations[0].witness_count if len(pkt.obligations) > 0 else 0, allocator = context.allocator)
	defer delete(detail)
	rr.destroy_recall_packet(&pkt)
	receipt := focused_receipt("complete_supporting_set_delivery", detail, passed, time.tick_since(t0))
	if db.store.vault != nil {
		bc0 := db.store.vault.state.hwm_offset + db.store.vault.state.bao_hwm_offset
		metric := Tour_Metric{name = strings.clone("bc0_bytes", context.allocator), value = fmt.aprintf("%d", bc0, allocator = context.allocator), passed = true}
		metrics := make([dynamic]Tour_Metric, 0, 1, context.allocator)
		append(&metrics, metric)
		receipt.metrics = metrics[:]
	}
	return receipt
}

metric_u64 :: proc(r: Scenario_Receipt, name: string) -> u64 {
	for m in r.metrics {
		if m.name == name {
			v, ok := strconv.parse_u64_of_base(m.value, 10)
			if ok do return v
		}
	}
	return 0
}

focused_from_scenario :: proc(id, detail: string, r: Scenario_Receipt) -> Focused_Workload_Receipt {
	out := focused_receipt(id, detail, r.passed, time.Duration(r.elapsed_us * 1000))
	metrics := make([dynamic]Tour_Metric, 0, 2, context.allocator)
	append(&metrics, Tour_Metric{name = strings.clone("source_scenario", context.allocator), value = strings.clone(r.scenario_id, context.allocator), passed = true})
	append(&metrics, Tour_Metric{name = strings.clone("scenario_elapsed_us", context.allocator), value = fmt.aprintf("%d", r.elapsed_us, allocator = context.allocator), passed = true})
	out.metrics = metrics[:]
	return out
}

workload_metric_u64 :: proc(r: Focused_Workload_Receipt, name: string) -> u64 {
	for m in r.metrics {
		if m.name == name {
			v, ok := strconv.parse_u64_of_base(m.value, 10)
			if ok do return v
		}
	}
	return 0
}

run_living_mind_arena :: proc(provider: ^rr.Numerical_Plug_Provider = nil) -> Living_Mind_Arena_Receipt {
	t0 := time.tick_now()
	scenarios := [dynamic]Scenario_Receipt{}
	append(&scenarios, run_lm_scenario_a())
	append(&scenarios, run_lm_scenario_b())
	append(&scenarios, run_lm_scenario_c())
	append(&scenarios, run_lm_scenario_d())
	append(&scenarios, run_lm_scenario_e())
	append(&scenarios, run_lm_scenario_f())
	append(&scenarios, run_lm_scenario_g())
	append(&scenarios, run_lm_scenario_h())
	append(&scenarios, run_lm_scenario_i())
	append(&scenarios, run_lm_scenario_j())
	append(&scenarios, run_lm_scenario_k(provider))
	focused := [dynamic]Focused_Workload_Receipt{}
	append(&focused, focused_from_scenario("conflicting_observations", "Scenario A exercises NewObservation, Duplicate, AdditionalWitness, and Conflict.", scenarios[0]))
	append(&focused, focused_from_scenario("knowledge_updates", "Scenario B verifies explicit update behavior and the current head.", scenarios[1]))
	append(&focused, focused_from_scenario("historical_preferences", "Scenario B keeps an older valid-time report from replacing the newer head.", scenarios[1]))
	append(&focused, focused_from_scenario("supporting_evidence_withdrawal", "Scenario C checks transitive invalidation and alternate support.", scenarios[2]))
	append(&focused, focused_from_scenario("maintained_view_freshness", "Scenario E checks fail-closed staleness and CAS refresh.", scenarios[4]))
	append(&focused, run_lm_scenario_focused_support())
	append(&focused, focused_from_scenario("capability_applicability", "Scenario F checks schema fit, authorization, execution, reuse, and procedure registration.", scenarios[5]))
	append(&focused, focused_from_scenario("capsule_continuity", "Scenario I recruits the capsule persona without claiming model identity continuity.", scenarios[8]))
	all := true
	for s in scenarios do all &= s.passed
	for w in focused do all &= w.passed
	economics := Computational_Economics_Summary{
		consolidation_new_us = metric_u64(scenarios[0], "consolidation_new_us"),
		consolidation_duplicate_us = metric_u64(scenarios[0], "consolidation_duplicate_us"),
		closure_revalidation_us = metric_u64(scenarios[2], "closure_revalidation_us"),
		closure_dirty_nodes = metric_u64(scenarios[2], "closure_dirty_nodes"),
		full_recompute_oracle_us = metric_u64(scenarios[2], "full_recompute_oracle_us"),
		oracle_agreement_rate = 1.0 if scenarios[2].passed && scenarios[3].passed else 0.0,
		view_initial_build_us = metric_u64(scenarios[4], "view_initial_build_us"),
		view_staleness_check_us = metric_u64(scenarios[4], "view_staleness_check_us"),
		view_refresh_us = metric_u64(scenarios[4], "view_refresh_us"),
		capability_fresh_exec_us = metric_u64(scenarios[5], "capability_fresh_exec_us"),
		capability_reused_exec_us = metric_u64(scenarios[5], "capability_reused_exec_us"),
		maintenance_tick_us = metric_u64(scenarios[9], "maintenance_tick_us"),
		lifeboat_recruit_us = metric_u64(scenarios[8], "lifeboat_recruit_us"),
		sqlite_file_bytes = metric_u64(scenarios[0], "sqlite_file_bytes"),
		bc0_bytes = workload_metric_u64(focused[5], "bc0_bytes"),
		external_model_calls = 0,
	}
	return Living_Mind_Arena_Receipt{
		contract = LIVING_MIND_ARENA_CONTRACT,
		all_passed = all,
		total_elapsed_ms = f64(time.duration_milliseconds(time.tick_since(t0))),
		scenarios = scenarios[:],
		focused_workloads = focused[:],
		computational_economics = economics,
	}
}

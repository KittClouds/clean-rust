package orraea_arena

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import om "../../orraea-memory/src"
import rr "../../orraea-recall/src"

run_tour_1_scientific_library :: proc(provider: ^rr.Numerical_Plug_Provider) -> Tour_Step_Result {
	s := tour_state_init("Distinct attempts, evidence coverage, live ACLs, and access tiers.")
	defer tour_state_destroy(&s)
	db, ok_db := arena_store_open("tour1", "lib", .Scientific_Library, "alice")
	if !ok_db {
		tour_check(&s, false, "store_open")
		return tour_result("tour_1_scientific_library_v2", &s)
	}
	defer arena_store_close(&db)
	bob_scope := [1]string{"library:read"}
	cathy_scope := [2]string{"library:read", "library:write"}
	tour_check(&s, arena_add_member(&db, "bob", .Reader, bob_scope[:], "t1-bob"), "bob_reader_membership")
	tour_check(&s, arena_add_member(&db, "cathy", .Custodian, cathy_scope[:], "t1-cathy"), "cathy_custodian_membership")
	trace := "Port 9090 TLS ALPN handshake timed out after 1500ms under cold load."
	a1, ok1 := arena_publish(&db, "attempt-01", "a1-r1", "", .Scientific, "attempt", "proposed", "shared", "Experiment Attempt 01", trace, "t1-a1",
		om.Family_Data{campaign_id = "tls", has_campaign_id = true, attempt_id = "01", has_attempt_id = true, outcome = "failed", has_outcome = true})
	a2, ok2 := arena_publish(&db, "attempt-02", "a2-r1", "", .Scientific, "attempt", "proposed", "shared", "Experiment Attempt 02", trace, "t1-a2",
		om.Family_Data{campaign_id = "tls", has_campaign_id = true, attempt_id = "02", has_attempt_id = true, outcome = "failed", has_outcome = true})
	ev, oke := arena_publish(&db, "ev-trace", "ev1-r1", "", .Evidential, "evidence_binding", "proposed", "shared", "Socket Packet Capture", "Packet capture confirms zero SYN-ACK on port 9090.", "t1-ev")
	priv, okp := arena_publish(&db, "priv-key", "pk-r1", "", .Source, "document", "proposed", "private", "Privileged Key", "Private key marker K_PRIV_91.", "t1-private")
	alice_actor := db.actor.principal_id
	db.actor.principal_id = "cathy"
	sealed, oks := arena_publish(&db, "sealed-baseline", "sb-r1", "", .Source, "document", "proposed", "sealed", "Sealed Baseline", "Sealed marker K_SEAL_44.", "t1-sealed")
	db.actor.principal_id = alice_actor
	tour_check(&s, ok1 && a1.revision_id == "a1-r1", "attempt_01_published", a1.revision_id)
	tour_check(&s, ok2 && a2.revision_id == "a2-r1", "attempt_02_published", a2.revision_id)
	tour_check(&s, oke && ev.revision_id == "ev1-r1", "evidence_binding_published", ev.revision_id)
	tour_check(&s, okp && len(priv.revision_id) > 0, "private_record_published", priv.revision_id)
	tour_check(&s, oks && len(sealed.revision_id) > 0, "sealed_record_published", sealed.revision_id)
	tour_check(&s, arena_publish_relation(&db, "ev-trace", "ev1-r1", "attempt-01", "a1-r1", "evidenced_by", "Packet evidence supports attempt 01.", "t1-rel"), "evidence_relation")
	eng := arena_engine_init(&db, provider)
	defer rr.recall_engine_destroy(eng)
	idx_err := rr.build_domain_representations(eng, db.actor, "lib", "tour1")
	tour_check(&s, idx_err == .None, "native_representations_built")
	bob := om.Request_Actor{principal_id = "bob", domain_id = "lib"}
	breq := rr.simple_recall_request("lib", "port 9090 TLS failure")
	breq.profile = .Library_Evidence
	breq.exact_keys = []om.Record_Key{
		{domain_id = "lib", local_id = "attempt-01"}, {domain_id = "lib", local_id = "attempt-02"},
		{domain_id = "lib", local_id = "ev-trace"}, {domain_id = "lib", local_id = "priv-key"},
		{domain_id = "lib", local_id = "sealed-baseline"},
	}
	breq.obligations = []rr.Acquisition_Obligation{{
		obligation_id = "ob-lib-witnesses", description = "three distinct scientific and evidential witnesses",
		required_families = []om.Family{.Scientific, .Evidential}, min_witnesses = 3,
	}}
	bpkt, berr := rr.execute_recall(eng, bob, breq)
	defer rr.destroy_recall_packet(&bpkt)
	bob_a1, bob_a2, bob_priv, bob_seal := false, false, false, false
	for c in bpkt.ranked_candidates {
		if c.key.local_id == "attempt-01" do bob_a1 = true
		if c.key.local_id == "attempt-02" do bob_a2 = true
		if c.key.local_id == "priv-key" do bob_priv = true
		if c.key.local_id == "sealed-baseline" do bob_seal = true
	}
	obl_ok := len(bpkt.obligations) == 1 && bpkt.obligations[0].satisfied && bpkt.obligations[0].witness_count >= 3
	tour_check(&s, berr == .None && bob_a1 && bob_a2, "bob_sees_both_distinct_attempts")
	tour_check(&s, !bob_priv && !bob_seal, "bob_private_and_sealed_acl")
	tour_check(&s, obl_ok, "three_witness_obligation")
	alice_req := rr.simple_recall_request("lib", "K_PRIV_91")
	alice_req.exact_keys = []om.Record_Key{{domain_id = "lib", local_id = "priv-key"}, {domain_id = "lib", local_id = "sealed-baseline"}}
	alice_pkt, aerr := rr.execute_recall(eng, db.actor, alice_req)
	defer rr.destroy_recall_packet(&alice_pkt)
	alice_priv, alice_seal := false, false
	for c in alice_pkt.ranked_candidates {
		if c.key.local_id == "priv-key" do alice_priv = true
		if c.key.local_id == "sealed-baseline" do alice_seal = true
	}
	tour_check(&s, aerr == .None && alice_priv && !alice_seal, "owner_private_but_not_sealed")
	tour_check(&s, len(db.root) > 0 && len(priv.revision_id) > 0 && len(sealed.revision_id) > 0, "stable_source_refs")
	return tour_result("tour_1_scientific_library_v2", &s)
}

run_tour_2_scientist_notebook :: proc(provider: ^rr.Numerical_Plug_Provider) -> Tour_Step_Result {
	s := tour_state_init("Working proposals remain proposed; negative evidence is recalled without authority promotion.")
	defer tour_state_destroy(&s)
	db, opened := arena_store_open("tour2", "nb", .Scientist_Notebook, "sci1")
	if !opened { tour_check(&s, false, "store_open"); return tour_result("tour_2_scientist_notebook_v2", &s) }
	defer arena_store_close(&db)
	_, charter := arena_publish(&db, "design-charter", "dc-r1", "", .Collaborative, "proposal", "working", "shared", "Design Charter", "Review pending: use a controlled evidence budget.", "t2-charter",
		om.Family_Data{review_state = "design_pending_review", has_review_state = true})
	_, negative := arena_publish(&db, "neg-int8", "ni-r1", "", .Scientific, "negative_result", "proposed", "shared", "Dynamic INT8 Boundary Parity Failure", "Quantization was rejected after the dynamic INT8 boundary parity failure.", "t2-negative",
		om.Family_Data{outcome = "failed", has_outcome = true, rationale = "dynamic boundary parity failure"})
	tour_check(&s, charter && negative, "notebook_records_written")
	eng := arena_engine_init(&db, provider)
	defer rr.recall_engine_destroy(eng)
	idx_err := rr.build_domain_representations(eng, db.actor, "nb", "tour2")
	req := rr.simple_recall_request("nb", "Why was quantization rejected in GLiNER experiments")
	req.profile = .Notebook_Continuity
	req.exact_keys = []om.Record_Key{{domain_id = "nb", local_id = "neg-int8"}}
	pkt, err := rr.execute_recall(eng, db.actor, req)
	defer rr.destroy_recall_packet(&pkt)
	top_ok := len(pkt.ranked_candidates) > 0 && pkt.ranked_candidates[0].key.local_id == "neg-int8" && pkt.ranked_candidates[0].lifecycle == .Proposed
	tour_check(&s, idx_err == .None, "native_index")
	tour_check(&s, err == .None && top_ok, "negative_result_top_hit_remains_proposed")
	return tour_result("tour_2_scientist_notebook_v2", &s)
}

run_tour_3_foxglove :: proc(provider: ^rr.Numerical_Plug_Provider) -> Tour_Step_Result {
	s := tour_state_init("Foxglove perspective retrieval applies branch, holder, chapter, and world-truth boundaries.")
	defer tour_state_destroy(&s)
	db, opened := arena_store_open("tour3", "fox", .Foxglove, "author")
	if !opened { tour_check(&s, false, "store_open"); return tour_result("tour_3_foxglove_v2", &s) }
	defer arena_store_close(&db)
	scope := [1]string{"foxglove:read"}
	tour_check(&s, arena_add_member(&db, "reader", .Reader, scope[:], "t3-reader"), "reader_membership")
	_, alice := arena_publish(&db, "sc-ch1-alice", "sc1-r1", "", .Narrative, "scene", "proposed", "shared", "Harbor Courier", "The harbor courier carried medicine under Alice's belief.", "t3-alice",
		om.Family_Data{epistemic_layer = "character_belief", holder = "pov_alice", has_holder = true, disclosure_ordinal = 1, has_disclosure_ord = true, branch_id = "main", has_branch_id = true})
	_, truth := arena_publish(&db, "truth-ch4-cipher", "truth-r1", "", .Narrative, "world_truth", "proposed", "shared", "Cipher Key", "The courier actually carried cipher keys.", "t3-truth",
		om.Family_Data{epistemic_layer = "world_truth", disclosure_ordinal = 4, has_disclosure_ord = true, branch_id = "main", has_branch_id = true})
	tour_check(&s, alice && truth, "narrative_sources_written")
	eng := arena_engine_init(&db, provider)
	defer rr.recall_engine_destroy(eng)
	idx_err := rr.build_domain_representations(eng, db.actor, "fox", "tour3")
	reader := om.Request_Actor{principal_id = "reader", domain_id = "fox"}
	req := rr.simple_recall_request("fox", "what did the harbor courier carry")
	req.profile = .Foxglove_Perspective
	req.branch_id, req.has_branch_id = "main", true
	req.temporal.holder_id, req.temporal.has_holder_id = "pov_alice", true
	req.temporal.max_disclosure_ordinal, req.temporal.has_max_disclosure = 2, true
	req.temporal.include_world_truth = false
	pkt, err := rr.execute_recall(eng, reader, req)
	defer rr.destroy_recall_packet(&pkt)
	got_alice, got_truth := false, false
	for c in pkt.ranked_candidates {
		if c.key.local_id == "sc-ch1-alice" do got_alice = true
		if c.key.local_id == "truth-ch4-cipher" do got_truth = true
	}
	tour_check(&s, idx_err == .None && err == .None && got_alice, "alice_chapter_within_perspective")
	tour_check(&s, !got_truth, "future_world_truth_blocked")
	return tour_result("tour_3_foxglove_v2", &s)
}

run_tour_4_agent_lifeboat :: proc(provider: ^rr.Numerical_Plug_Provider) -> Tour_Step_Result {
	s := tour_state_init("Lifeboat resume composes protected continuity with current domain evidence.")
	defer tour_state_destroy(&s)
	db, opened := arena_store_open("tour4", "agent", .Agent_Memory, "curator")
	if !opened { tour_check(&s, false, "store_open"); return tour_result("tour_4_agent_memory_and_lifeboat_v2", &s) }
	defer arena_store_close(&db)
	note, note_ok := arena_publish(&db, "arch-plug-note", "note-r1", "", .Source, "document", "proposed", "shared", "Architecture Plug Note", "TQ4 shortlist dot refinement is retained as current architecture evidence.", "t4-note")
	core := om.Continuity_Item{item_id = "ci-shortlist", category = .Decision, epistemic_status = .Observed_Fact, retention_class = .Core,
		summary = "Retain the TQ4 shortlist decision", detail = "Do not lose the qualified shortlist.", has_detail = true, protected = true,
		references = []om.Record_Ref{note}}
	doc := om.Capsule_Document{schema_version = 1, capsule_id = "lifeboat-1", project_id = "arena", curator_principal_id = "curator", status = .Active,
		persona_profile = om.Persona_Profile{agent_role = "Living Mind Custodian", working_identity = "curator"},
		execution_state = om.Execution_State{current_focus = "Integrated tour"},
		retention_policy = om.Capsule_Retention_Policy{protect_unresolved_obligations = true, protect_core_items = true},
		items = []om.Continuity_Item{core}}
	cap_key := om.Record_Key{domain_id = "agent", local_id = "lifeboat-1"}
	cap, cap_err := om.capsule_create(db.store, db.actor, om.Capsule_Create_Request{key = cap_key, revision_id = "cap-r1", access_tier = .Domain_Shared,
		title = "Arena Continuity", document = doc, commit_id = "t4-cap", idempotency_key = "t4-cap"})
	om.capsule_write_receipt_destroy(&cap)
	tour_check(&s, note_ok && cap_err == .None, "lifeboat_and_note_created")
	_, prune_err := om.capsule_prune(db.store, db.actor, om.Capsule_Prune_Request{key = cap_key, expected_current_revision_id = "cap-r1", revision_id = "cap-r2bad",
		drop_transient_ids = []string{"ci-shortlist"}, commit_id = "t4-prune-bad", idempotency_key = "t4-prune-bad"})
	tour_check(&s, prune_err == .Invalid_Input, "protected_core_prune_refused")
	fork_key := om.Record_Key{domain_id = "agent", local_id = "lifeboat-fork"}
	fork_rc, fork_err := om.capsule_fork(db.store, db.actor, om.Capsule_Fork_Request{source = om.Record_Ref{key = cap_key, revision_id = "cap-r1"}, target_key = fork_key,
		target_revision_id = "fork-r1", rationale = "branch continuity", commit_id = "t4-fork", idempotency_key = "t4-fork"})
	om.capsule_write_receipt_destroy(&fork_rc)
	merge_rc, merge_err := om.capsule_merge(db.store, db.actor, om.Capsule_Merge_Request{target_key = cap_key, expected_target_revision_id = "cap-r1", new_target_revision_id = "cap-r2",
		source_capsule = om.Record_Ref{key = fork_key, revision_id = "fork-r1"}, rationale = "selectively merge unchanged continuity", commit_id = "t4-merge", idempotency_key = "t4-merge"})
	om.capsule_write_receipt_destroy(&merge_rc)
	tour_check(&s, fork_err == .None && merge_err == .None, "fork_and_selective_merge")
	eng := arena_engine_init(&db, provider)
	defer rr.recall_engine_destroy(eng)
	idx_err := rr.build_domain_representations(eng, db.actor, "agent", "tour4")
	req := rr.simple_recall_request("agent", "TQ4 shortlist dot refinement")
	req.profile = .Lifeboat_Resume
	req.capsule_ref = om.Record_Ref{key = cap_key, revision_id = "cap-r2"}
	pkt, err := rr.execute_recall(eng, db.actor, req)
	defer rr.destroy_recall_packet(&pkt)
	cap_organ := false
	for tr in pkt.acquisition_trace do if tr.organ == .Lifeboat_Capsule && tr.status == .Executed do cap_organ = true
	tour_check(&s, idx_err == .None && err == .None && pkt.has_capsule_resume && cap_organ, "resume_with_lifeboat_organ")
	return tour_result("tour_4_agent_memory_and_lifeboat", &s)
}

run_tour_5_context_environment :: proc(provider: ^rr.Numerical_Plug_Provider) -> Tour_Step_Result {
	s := tour_state_init("Continuation, exact UTF-8 slicing, revision comparison, and live ACL recheck.")
	defer tour_state_destroy(&s)
	db, opened := arena_store_open("tour5", "env", .Generic, "op1")
	if !opened { tour_check(&s, false, "store_open"); return tour_result("tour_5_programmable_context_environment", &s) }
	defer arena_store_close(&db)
	reader_scope := [1]string{"record:read"}
	tour_check(&s, arena_add_member(&db, "op2", .Reader, reader_scope[:], "t5-reader"), "peer_reader_membership")
	_, r1 := arena_publish(&db, "spec-a", "sa-r1", "", .Source, "document", "proposed", "shared", "Spec A", "Legacy byte ranges.", "t5-r1")
	_, r2 := arena_publish(&db, "spec-a", "sa-r2", "sa-r1", .Source, "document", "proposed", "shared", "Spec A", "Frame layout updated.", "t5-r2")
	_, rb := arena_publish(&db, "spec-b", "sb-r1", "", .Source, "document", "proposed", "shared", "Spec B", "Frame layout and actuator map.", "t5-b")
	_, rc := arena_publish(&db, "spec-c", "sc-r1", "", .Source, "document", "proposed", "shared", "Spec C", "Frame layout and telemetry channel.", "t5-c")
	_, rp := arena_publish(&db, "private-spec", "sp-r1", "", .Source, "document", "proposed", "private", "Private Spec", "Frame layout classified.", "t5-private")
	tour_check(&s, r1 && r2 && rb && rc && rp, "documents_published")
	eng := arena_engine_init(&db, provider)
	defer rr.recall_engine_destroy(eng)
	idx_err := rr.build_domain_representations(eng, db.actor, "env", "tour5")
	env := rr.context_env_init(eng, db.actor, "env")
	preq := rr.simple_recall_request("env", "Frame layout")
	preq.budgets.enable_numerical = false
	preq.output_budget = rr.Output_Budget{max_items = 1, max_bytes = 4096, per_source_limit = 1}
	p1, e1 := rr.env_search(&env, preq)
	p2 := rr.Recall_Packet{}
	e2 := rr.Recall_Error.Invalid_Request
	if p1.has_continuation do p2, e2 = rr.env_continue_search(&env, preq, p1.continuation)
	pages_distinct := len(p1.context_blocks) == 1 && len(p2.context_blocks) == 1 && p1.context_blocks[0].key.local_id != p2.context_blocks[0].key.local_id
	tour_check(&s, idx_err == .None && e1 == .None && e2 == .None && pages_distinct, "continuation_pages_are_distinct")
	slice_text, slice_err := rr.env_slice_utf8(&env, om.Record_Ref{key = om.Record_Key{domain_id = "env", local_id = "spec-a"}, revision_id = "sa-r2"}, 0, 12)
	tour_check(&s, slice_err == .None && slice_text == "Frame layout", "utf8_slice_is_exact", slice_text)
	old_ref := om.Record_Ref{key = om.Record_Key{domain_id = "env", local_id = "spec-a"}, revision_id = "sa-r1"}
	new_ref := om.Record_Ref{key = om.Record_Key{domain_id = "env", local_id = "spec-a"}, revision_id = "sa-r2"}
	old_i, new_i, changed, diff_err := rr.env_compare_revisions(&env, old_ref, new_ref)
	rr.destroy_record_inspection(&old_i)
	rr.destroy_record_inspection(&new_i)
	tour_check(&s, diff_err == .None && changed, "revision_digest_changed")
	peer := om.Request_Actor{principal_id = "op2", domain_id = "env"}
	peer_env := rr.context_env_init(eng, peer, "env")
	_, denied := rr.env_slice_utf8(&peer_env, om.Record_Ref{key = om.Record_Key{domain_id = "env", local_id = "private-spec"}, revision_id = "sp-r1"}, 0, 12)
	tour_check(&s, denied == .Permission_Denied, "slice_acl_rechecked")
	rr.destroy_recall_packet(&p1)
	rr.destroy_recall_packet(&p2)
	delete(slice_text)
	return tour_result("tour_5_programmable_context_environment", &s)
}

run_tour_6_degradation :: proc(provider: ^rr.Numerical_Plug_Provider) -> Tour_Step_Result {
	s := tour_state_init("Failed and stale representations degrade to bounded authorized raw-source recovery.")
	defer tour_state_destroy(&s)
	db, opened := arena_store_open("tour6", "deg", .Scientific_Library, "alice")
	if !opened { tour_check(&s, false, "store_open"); return tour_result("tour_6_representation_failure_and_plug_fallback", &s) }
	defer arena_store_close(&db)
	_, core := arena_publish(&db, "core-doc", "core-r1", "", .Source, "document", "proposed", "shared", "Beacon Operating Note", "Beacon frequency 406MHz remains operational when external daemons stop.", "t6-core")
	eng := arena_engine_init(&db, provider)
	defer rr.recall_engine_destroy(eng)
	idx_err := rr.build_domain_representations(eng, db.actor, "deg", "tour6")
	gen_id := "lex:deg:tour6"
	failed := om.Representation_Generation{generation_id = "lex:deg:failed", domain_id = "deg", producer_id = "arena-test", representation_kind = .Lexical_Context,
		configuration_digest = "failed", model_identity_json = "{}", status = .Failed, failure_reason = "injected failed candidate", has_failure_reason = true, created_commit_id = "t6-failed"}
	reg_err := om.representation_register_generation(db.store, db.actor, failed)
	req := rr.simple_recall_request("deg", "406MHz beacon frequency")
	packet, err := rr.execute_recall(eng, db.actor, req)
	partial_ok := packet.completeness == .Partial_Organ_Unavailable && has_candidate(&packet, "core-doc")
	rr.destroy_recall_packet(&packet)
	tour_check(&s, idx_err == .None && reg_err == .None && core, "active_generation_preserved_after_failed_candidate")
	tour_check(&s, err == .None && partial_ok, "unavailable_numerical_lane_keeps_lexical_recall")
	stale_err := rr.mark_representation_status(db.store, db.actor, "deg", gen_id, .Stale)
	req.budgets.allow_raw_fallback = true
	packet2, err2 := rr.execute_recall(eng, db.actor, req)
	fallback := false
	for tr in packet2.acquisition_trace do if tr.status == .Fallback_Raw do fallback = true
	stale_ok := packet2.completeness == .Partial_Stale_Fallback && has_candidate(&packet2, "core-doc") && fallback
	rr.destroy_recall_packet(&packet2)
	tour_check(&s, stale_err == .None && err2 == .None && stale_ok, "stale_generation_raw_fallback")
	return tour_result("tour_6_representation_failure_and_plug_fallback", &s)
}

has_candidate :: proc(pkt: ^rr.Recall_Packet, local_id: string) -> bool {
	if pkt == nil do return false
	for c in pkt.ranked_candidates do if c.key.local_id == local_id do return true
	for c in pkt.context_blocks do if c.key.local_id == local_id do return true
	return false
}

run_tour_7_migration :: proc(provider: ^rr.Numerical_Plug_Provider) -> Tour_Step_Result {
	s := tour_state_init("Pinned Rust v1 BC1 migration plus populated v5 BC1-to-Kitsune BC0 import, payload parity, and recall.")
	defer tour_state_destroy(&s)
	// Fixture DDL is copied from frozen Rust tours.rs (SHA-256 pinned in README). It is
	// created via SQLite's in-process C API; the arena never starts a helper process.
	root := fmt.aprintf("C:\\orraea-arena-target\\v1-fixture-%d", time.to_unix_nanoseconds(time.now()), allocator = context.allocator)
	if os.make_directory_all(root) != nil {
		delete(root)
		tour_check(&s, false, "v1_fixture_directory")
		return tour_result("tour_7_legacy_migration_and_schema_verification", &s)
	}
	seeded := seed_rust_v1_bc1_fixture(root)
	tour_check(&s, seeded, "frozen_rust_v1_bc1_fixture_seeded")
	v1, v1_err := arena_store_init(root, "mig", .Generic, "u1")
	delete(root)
	v1_open := v1_err == .None
	if !v1_open {
		tour_check(&s, false, "v1_schema_migrated_to_v5", fmt.tprintf("memory_open_error=%d", int(v1_err)))
		return tour_result("tour_7_legacy_migration_and_schema_verification", &s)
	}
	irep, ierr := om.memory_integrity_check(v1.store)
	tour_check(&s, ierr == .None && irep.sqlite_ok && irep.schema_version == 5 && irep.foreign_key_violations == 0 && irep.payload_digest_mismatches == 0, "v1_migration_integrity_v5")
	_, post_ok := arena_publish(&v1, "post-mig", "post-r1", "", .Source, "document", "proposed", "shared", "Post Migration Record", "Schema migration preserves the record and enables recall.", "tour7-post")
	eng1 := arena_engine_init(&v1, provider)
	idx_err := rr.build_domain_representations(eng1, v1.actor, "mig", "tour7a")
	req1 := rr.simple_recall_request("mig", "schema migration preserves record")
	req1.budgets.enable_numerical = false
	pkt1, recall_err := rr.execute_recall(eng1, v1.actor, req1)
	recalled := has_candidate(&pkt1, "post-mig")
	tour_check(&s, post_ok && idx_err == .None && recall_err == .None && recalled, "post_migration_publish_index_recall")
	rr.destroy_recall_packet(&pkt1)
	rr.recall_engine_destroy(eng1)
	arena_store_close(&v1)

	// 7B uses a native schema-v5 fixture with the same 25-table BC1 contract that the
	// Rust reader and import_legacy_sqlite_v5 accept. All non-empty payloads must move
	// to destination BC0; identities and payload digests remain exact.
	src, src_ok := arena_store_open("v5-import-source", "v5-import", .Scientific_Library, "alice", 1 << 20)
	if !src_ok {
		tour_check(&s, false, "v5_source_open")
		return tour_result("tour_7_legacy_migration_and_schema_verification", &s)
	}
	defer arena_store_close(&src)
	_, doc_a_ok := arena_publish(&src, "payload-a", "pa-r1", "", .Scientific, "observation", "proposed", "shared", "Payload A", "Alpha evidence supports migration recall.", "tour7-payload-a")
	long_builder := strings.builder_make(0, 4096, context.allocator)
	for _ in 0 ..< 64 do strings.write_string(&long_builder, "Large migrated payload preserves exact bytes across SQLite BC1 and Kitsune BC0. ")
	long_payload := strings.to_string(long_builder)
	_, doc_b_ok := arena_publish(&src, "payload-b", "pb-r1", "", .Source, "document", "proposed", "shared", "Long Payload", long_payload, "tour7-payload-b")
	strings.builder_destroy(&long_builder)
	coordinates := []om.Temporal_Coordinate{{coordinate_id = "event-time", axis = .Event_Valid, calendar_id = "unix-ms", precision = .Millisecond,
		lower_bound = 2019000, has_lower_bound = true, upper_bound = 2026000, has_upper_bound = true, value_label = "2019-2026", has_value_label = true}}
	_, temporal_ok := arena_publish(&src, "payload-temporal", "pt-r1", "", .Observation, "observation", "proposed", "shared", "Timed Record", "Record with an event-valid interval.", "tour7-payload-temporal", {}, coordinates)
	relation_ok := arena_publish_relation(&src, "payload-a", "pa-r1", "payload-b", "pb-r1", "supports", "A and B form the migration evidence pair.", "tour7-relation")
	capsule_ref := om.Record_Ref{key = om.Record_Key{src.actor.domain_id, "payload-a"}, revision_id = "pa-r1"}
	cap_receipt, cap_err := om.capsule_create(src.store, src.actor, om.Capsule_Create_Request{
		key = om.Record_Key{src.actor.domain_id, "capsule-v5"}, revision_id = "cap-v5-r1", access_tier = .Domain_Shared, title = "Migration Capsule",
		document = om.Capsule_Document{schema_version = 1, capsule_id = "capsule-v5", project_id = "tour7", curator_principal_id = "alice", status = .Active,
			persona_profile = om.Persona_Profile{agent_role = "Migration Witness", working_identity = "alice"},
			items = []om.Continuity_Item{{item_id = "keep-a", category = .Source_Reference, epistemic_status = .Observed_Fact, retention_class = .Core, summary = "Retain the source evidence", references = []om.Record_Ref{capsule_ref}}}},
		commit_id = "tour7-capsule", idempotency_key = "tour7-capsule"})
	om.capsule_write_receipt_destroy(&cap_receipt)
	tour_check(&s, doc_a_ok && doc_b_ok && temporal_ok && relation_ok && cap_err == .None, "v5_fixture_records_relation_capsule_temporal",
		fmt.tprintf("a=%t b=%t temporal=%t relation=%t capsule=%d", doc_a_ok, doc_b_ok, temporal_ok, relation_ok, int(cap_err)))

	dst, dst_ok := arena_store_open_empty("v5-import-destination", "v5-import", "alice", 0)
	if !dst_ok {
		tour_check(&s, false, "bc0_destination_open")
		return tour_result("tour_7_legacy_migration_and_schema_verification", &s)
	}
	defer arena_store_close(&dst)
	migrated, import_err := om.import_legacy_sqlite_v5(dst.store, src.store.db_path)
	irep2, ierr2 := om.memory_integrity_check(dst.store)
	refs := [4]om.Record_Ref{
		{key = om.Record_Key{"v5-import", "payload-a"}, revision_id = "pa-r1"},
		{key = om.Record_Key{"v5-import", "payload-b"}, revision_id = "pb-r1"},
		{key = om.Record_Key{"v5-import", "payload-temporal"}, revision_id = "pt-r1"},
		{key = om.Record_Key{"v5-import", "capsule-v5"}, revision_id = "cap-v5-r1"},
	}
	parity := import_err == .None && migrated >= 4 && ierr2 == .None && irep2.sqlite_ok && irep2.schema_version == 5 && irep2.foreign_key_violations == 0 && irep2.payload_digest_mismatches == 0
	for ref in refs {
		before, be := om.read_current(src.store, src.actor, ref.key)
		after, ae := om.read_current(dst.store, dst.actor, ref.key)
		parity &= be == .None && ae == .None && before.revision_id == after.revision_id && before.payload_digest == after.payload_digest && len(before.payload) == len(after.payload)
		om.stored_record_destroy(&before); om.stored_record_destroy(&after)
	}
	cap_before, cb_err := om.capsule_read(src.store, src.actor, refs[3])
	cap_after, ca_err := om.capsule_read(dst.store, dst.actor, refs[3])
	parity &= cb_err == .None && ca_err == .None && cap_before.payload_digest == cap_after.payload_digest && cap_before.document.capsule_id == cap_after.document.capsule_id
	om.stored_capsule_destroy(&cap_before); om.stored_capsule_destroy(&cap_after)
	rels_before, rb_err := om.relations_from_record(src.store, src.actor, refs[0])
	rels_after, ra_err := om.relations_from_record(dst.store, dst.actor, refs[0])
	relation_parity := rb_err == .None && ra_err == .None && len(rels_before) == 1 && len(rels_after) == 1 && rels_before[0].relation_kind == rels_after[0].relation_kind && rels_before[0].to.key.local_id == rels_after[0].to.key.local_id && rels_before[0].rationale == rels_after[0].rationale
	parity &= relation_parity
	om.stored_relations_destroy(rels_before); om.stored_relations_destroy(rels_after)
	timed, time_err := om.read_current(dst.store, dst.actor, refs[2].key)
	temporal_parity := time_err == .None && len(timed.temporal_coordinates) == 1 && timed.temporal_coordinates[0].lower_bound == 2019000 && timed.temporal_coordinates[0].upper_bound == 2026000
	parity &= temporal_parity
	om.stored_record_destroy(&timed)
	tour_check(&s, parity, "v5_bc1_to_bc0_payload_capsule_relation_parity", fmt.tprintf("payloads=%d relation=%t temporal=%t", migrated, relation_parity, temporal_parity))

	eng2 := arena_engine_init(&dst, provider)
	idx2 := rr.build_domain_representations(eng2, dst.actor, "v5-import", "tour7b")
	req2 := rr.simple_recall_request("v5-import", "Large migrated payload exact bytes Kitsune BC0")
	req2.budgets.enable_numerical = false
	pkt2, recall2 := rr.execute_recall(eng2, dst.actor, req2)
	recall_b := has_candidate(&pkt2, "payload-b")
	tour_check(&s, idx2 == .None && recall2 == .None && recall_b, "live_recall_over_imported_vault")
	rr.destroy_recall_packet(&pkt2)
	rr.recall_engine_destroy(eng2)
	return tour_result("tour_7_legacy_migration_and_schema_verification", &s)
}

run_integrated_tours :: proc(provider: ^rr.Numerical_Plug_Provider = nil) -> Integrated_Tours_Receipt {
	t0 := time.tick_now()
	tours := make([dynamic]Tour_Step_Result, 0, 7, context.allocator)
	append(&tours, run_tour_1_scientific_library(provider))
	append(&tours, run_tour_2_scientist_notebook(provider))
	append(&tours, run_tour_3_foxglove(provider))
	append(&tours, run_tour_4_agent_lifeboat(provider))
	append(&tours, run_tour_5_context_environment(provider))
	append(&tours, run_tour_6_degradation(provider))
	append(&tours, run_tour_7_migration(provider))
	all := true
	for t in tours do all &= t.passed
	return Integrated_Tours_Receipt{
		contract = INTEGRATED_TOURS_CONTRACT,
		all_passed = all,
		total_elapsed_ms = f64(time.duration_milliseconds(time.tick_since(t0))),
		plug_ep = "in-process",
		plug_passport_json = "null",
		plug_space_id = "",
		joining_job_json = "null",
		tours = tours[:],
	}
}

tour_result :: proc(id: string, s: ^Tour_Run_State) -> Tour_Step_Result {
	if s == nil do return Tour_Step_Result{tour_id = id, passed = false}
	metrics := s.metrics[:]
	s.metrics = nil
	return Tour_Step_Result{
		tour_id = id,
		passed = s.passed,
		elapsed_ms = f64(time.duration_milliseconds(time.tick_since(s.started))),
		summary = strings.clone(s.summary, context.allocator),
		metrics = metrics,
	}
}

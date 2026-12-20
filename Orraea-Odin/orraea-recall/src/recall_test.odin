package orraea_recall

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:testing"
import "core:time"
import om "../../orraea-memory/src"
import bj "../../bionic-jina/src"
import bq "../../bionic-quant/src"

@(private)
rm_tree :: proc(dir: string) {
	if os.exists(dir) do _ = os.remove_all(dir)
}

@(private)
make_temp_store :: proc(tag: string) -> (root: string, store: ^om.Memory_Store) {
	root = fmt.aprintf("C:\\orraea-recall-target\\test-%s-%d", tag, time.to_unix_nanoseconds(time.now()), allocator = context.allocator)
	rm_tree(root)
	_ = os.make_directory_all(root)
	cfg := recommended_recall_memory_config(root)
	st, err := om.memory_open(cfg)
	if err != .None {
		panic("failed to open memory store for test")
	}
	return root, st
}

@(private)
cleanup_temp_store :: proc(root: string, store: ^om.Memory_Store) {
	if store != nil do om.memory_close(store)
	rm_tree(root)
	delete(root)
}

@(private)
publish_simple_doc :: proc(
	store:    ^om.Memory_Store,
	actor:    om.Request_Actor,
	dom_id:   string,
	local_id: string,
	rev_id:   string,
	exp_rev:  string,
	has_exp:  bool,
	fam:      om.Family,
	lc:       om.Lifecycle,
	tier:     om.Access_Tier,
	title:    string,
	body:     string,
	cid:      string,
	has_br:   bool = false,
	br:       string = "",
	tcoords:  []om.Temporal_Coordinate = nil,
	fd_extra: om.Family_Data = {},
) {
	fd := fd_extra
	fd.family = fam
	if len(fd.kind_label) == 0 do fd.kind_label = "doc"
	mut := om.Record_Mutation{
		key                          = om.Record_Key{domain_id = dom_id, local_id = local_id},
		revision_id                  = rev_id,
		expected_current_revision_id = exp_rev,
		has_expected_current         = has_exp,
		format_id                    = "text/utf-8",
		schema_id                    = "orraea/test/v1",
		payload                      = transmute([]u8)body,
		temporal_coordinates         = tcoords,
		envelope                     = om.Record_Envelope{
			schema_version          = 1,
			lifecycle               = lc,
			access_tier             = tier,
			owner_principal_id      = actor.principal_id,
			branch_id               = br,
			has_branch_id           = has_br,
			title                   = title,
			family_data             = fd,
			authority_rationale     = "test lifecycle change" if (lc == .Withdrawn || lc == .Superseded || lc == .Rejected) else "",
			has_authority_rationale = (lc == .Withdrawn || lc == .Superseded || lc == .Rejected),
		},
	}
	muts := [1]om.Record_Mutation{mut}
	rc, err := om.publish(store, actor, om.Typed_Change_Set{
		commit_id       = cid,
		idempotency_key = cid,
		records         = muts[:],
	})
	if err != .None {
		panic(fmt.tprintf("publish failed: %v (%s)", err, local_id))
	}
	om.commit_receipt_destroy(&rc)
}

@(private)
create_domain_with_members :: proc(
	store:    ^om.Memory_Store,
	dom_id:   string,
	kind:     om.Domain_Kind,
	owner_id: string,
	readers:  []string = nil,
	custodian: string = "",
) {
	dom_c := fmt.tprintf("c-dom-%s", dom_id)
	_, err := om.create_domain(store, om.Domain_Definition{
		domain_id          = dom_id,
		kind               = kind,
		display_name       = "Recall Test Domain",
		isolation          = .Shared_Database,
		policy_version     = 1,
		owner_principal_id = owner_id,
		owner_kind         = .Human,
		idempotency_key    = dom_c,
		commit_id          = dom_c,
	})
	if err != .None do panic("create_domain failed")

	owner_act := om.Request_Actor{principal_id = owner_id, domain_id = dom_id}
	read_sc := [3]string{"library:read", "foxglove:read", "record:read"}
	for r, ri in readers {
		mc_id := fmt.tprintf("c-mem-%s-r%d", dom_id, ri)
		_, merr := om.change_membership(store, owner_act, om.Membership_Change{
			event_id        = fmt.tprintf("ev-%s-r%d", dom_id, ri),
			domain_id       = dom_id,
			principal_id    = r,
			principal_kind  = .Human,
			role            = .Reader,
			scopes          = read_sc[:],
			active          = true,
			idempotency_key = mc_id,
			commit_id       = mc_id,
		})
		if merr != .None do panic("add reader membership failed")
	}
	if len(custodian) > 0 {
		all_sc := [1]string{"*"}
		mc_id := fmt.tprintf("c-mem-%s-cust", dom_id)
		_, cerr := om.change_membership(store, owner_act, om.Membership_Change{
			event_id        = fmt.tprintf("ev-%s-cust", dom_id),
			domain_id       = dom_id,
			principal_id    = custodian,
			principal_kind  = .Human,
			role            = .Custodian,
			scopes          = all_sc[:],
			active          = true,
			idempotency_key = mc_id,
			commit_id       = mc_id,
		})
		if cerr != .None do panic("add custodian membership failed")
	}
}

// ── Gate R1: Fail-Closed ACL, Live Revocation, Foxglove & Lifeboats ──────────

@(test)
test_r1_fail_closed_acl_and_live_revocation :: proc(t: ^testing.T) {
	root, store := make_temp_store("r1_acl")
	defer cleanup_temp_store(root, store)

	create_domain_with_members(store, "lib", .Scientific_Library, "alice", []string{"bob"}, "cathy")
	alice := om.Request_Actor{principal_id = "alice", domain_id = "lib"}
	bob   := om.Request_Actor{principal_id = "bob",   domain_id = "lib"}
	cathy := om.Request_Actor{principal_id = "cathy", domain_id = "lib"}

	publish_simple_doc(store, alice, "lib", "pub-doc", "lib-pub-r1", "", false, .Scientific, .Proposed, .Domain_Shared,
		"Shared Telemetry", "quantum gyro telemetry readout shared across lab", "c-pub")
	publish_simple_doc(store, alice, "lib", "priv-doc", "lib-priv-r1", "", false, .Scientific, .Proposed, .Private,
		"Private Telemetry", "quantum gyro private calibration notes by alice", "c-priv")
	publish_simple_doc(store, cathy, "lib", "sealed-doc", "lib-seal-r1", "", false, .Custodial, .Proposed, .Sealed,
		"Sealed Telemetry", "quantum gyro sealed holdout panel for custodian only", "c-seal")

	eng := recall_engine_init(store)
	defer recall_engine_destroy(eng)
	// Index as custodian (sees shared + sealed) and also verify private raw fallback + index visibility
	testing.expect_value(t, build_domain_representations(eng, alice, "lib", "g1"), Recall_Error.None)

	// Alice sees pub-doc and priv-doc, NEVER sealed-doc
	p_alice, e_al := execute_recall(eng, alice, simple_recall_request("lib", "quantum gyro telemetry"))
	defer destroy_recall_packet(&p_alice)
	testing.expect_value(t, e_al, Recall_Error.None)
	seen_pub := false; seen_priv := false; seen_seal := false
	for b in p_alice.context_blocks {
		if b.key.local_id == "pub-doc" do seen_pub = true
		if b.key.local_id == "priv-doc" do seen_priv = true
		if b.key.local_id == "sealed-doc" do seen_seal = true
	}
	testing.expect(t, seen_pub && seen_priv && !seen_seal, "alice must see shared+private only, never sealed")

	// Bob (Reader) sees ONLY pub-doc
	p_bob, e_bob := execute_recall(eng, bob, simple_recall_request("lib", "quantum gyro telemetry"))
	defer destroy_recall_packet(&p_bob)
	testing.expect_value(t, e_bob, Recall_Error.None)
	testing.expect_value(t, len(p_bob.context_blocks), 1)
	testing.expect_value(t, p_bob.context_blocks[0].key.local_id, "pub-doc")
	testing.expect_value(t, p_bob.stage_metrics.discovered, p_bob.stage_metrics.exposed_after_eligibility)

	// Live revocation of Bob takes effect IMMEDIATELY
	_, merr := om.change_membership(store, alice, om.Membership_Change{
		event_id        = "ev-revoke-bob",
		domain_id       = "lib",
		principal_id    = "bob",
		principal_kind  = .Human,
		role            = .Reader,
		scopes          = []string{"library:read"},
		active          = false,
		commit_id       = "c-revoke-bob",
		idempotency_key = "c-revoke-bob",
	})
	testing.expect_value(t, merr, om.Memory_Error.None)

	_, e_bob_rev := execute_recall(eng, bob, simple_recall_request("lib", "quantum gyro"))
	testing.expect_value(t, e_bob_rev, Recall_Error.Permission_Denied)

	// Cross-domain actor mismatch fails closed
	other := om.Request_Actor{principal_id = "alice", domain_id = "other"}
	_, e_other := execute_recall(eng, other, simple_recall_request("lib", "quantum gyro"))
	testing.expect_value(t, e_other, Recall_Error.Permission_Denied)
}

@(test)
test_r1_foxglove_perspective_and_lifeboat_resume :: proc(t: ^testing.T) {
	root, store := make_temp_store("r1_fox")
	defer cleanup_temp_store(root, store)

	// 1. Foxglove 6-axis perspective isolation
	create_domain_with_members(store, "fox", .Foxglove, "author", []string{"reader"}, "")
	author := om.Request_Actor{principal_id = "author", domain_id = "fox"}
	reader := om.Request_Actor{principal_id = "reader", domain_id = "fox"}

	tc_ch1 := [1]om.Temporal_Coordinate{{coordinate_id = "tc1", axis = .Disclosure, calendar_id = "story", precision = .Chapter, disclosure_ordinal = 1, has_disclosure_ord = true, branch_id = "canon", has_branch_id = true}}
	publish_simple_doc(store, author, "fox", "scene-ch1", "fox-s1-r1", "", false, .Narrative, .Proposed, .Domain_Shared,
		"Harbor Scene", "lantern flickered above northern pier in fog", "c-fox1",
		true, "canon", tc_ch1[:], om.Family_Data{kind_label = "character_belief", epistemic_layer = "character_belief", holder = "pov_alice", has_holder = true, disclosure_ordinal = 1, has_disclosure_ord = true})

	tc_ch3 := [1]om.Temporal_Coordinate{{coordinate_id = "tc3", axis = .Disclosure, calendar_id = "story", precision = .Chapter, disclosure_ordinal = 3, has_disclosure_ord = true, branch_id = "canon", has_branch_id = true}}
	publish_simple_doc(store, author, "fox", "truth-ch3", "fox-t3-r1", "", false, .Epistemic, .Proposed, .Domain_Shared,
		"Hidden Truth", "lantern signal at northern pier was actually a decoy", "c-fox2",
		true, "canon", tc_ch3[:], om.Family_Data{kind_label = "world_truth", epistemic_layer = "world_truth", disclosure_ordinal = 3, has_disclosure_ord = true})

	eng := recall_engine_init(store)
	defer recall_engine_destroy(eng)
	testing.expect_value(t, build_domain_representations(eng, author, "fox", "fg1"), Recall_Error.None)

	freq := simple_recall_request("fox", "lantern northern pier")
	freq.profile = .Foxglove_Perspective
	freq.branch_id = "canon"; freq.has_branch_id = true
	freq.temporal.holder_id = "pov_alice"; freq.temporal.has_holder_id = true
	freq.temporal.max_disclosure_ordinal = 2; freq.temporal.has_max_disclosure = true
	freq.temporal.include_world_truth = false

	fpkt, ferr := execute_recall(eng, reader, freq)
	defer destroy_recall_packet(&fpkt)
	testing.expect_value(t, ferr, Recall_Error.None)
	has_ch1 := false; has_ch3 := false
	for b in fpkt.context_blocks {
		if b.key.local_id == "scene-ch1" do has_ch1 = true
		if b.key.local_id == "truth-ch3" do has_ch3 = true
	}
	testing.expect(t, has_ch1 && !has_ch3, "chapter 1 belief visible; chapter 3 world_truth must stay hidden")

	// 2. Lifeboat_Resume direct fast-path + unauthorized reference omission
	create_domain_with_members(store, "ag", .Agent_Memory, "curator", []string{"helper"}, "")
	curator := om.Request_Actor{principal_id = "curator", domain_id = "ag"}
	helper  := om.Request_Actor{principal_id = "helper",  domain_id = "ag"}

	publish_simple_doc(store, curator, "ag", "note-shared", "ag-ns-r1", "", false, .Collaborative, .Proposed, .Domain_Shared,
		"RRF Contract", "RRF fusion uses k = 60 across organs", "c-ag1")
	publish_simple_doc(store, curator, "ag", "note-priv", "ag-np-r1", "", false, .Collaborative, .Proposed, .Private,
		"Private Secret", "curator secret note", "c-ag2")

	cap_items := [1]om.Continuity_Item{
		{
			item_id          = "item-1",
			category         = .Decision,
			epistemic_status = .Observed_Fact,
			retention_class  = .Core,
			protected        = true,
			summary          = "Use k=60",
			references       = []om.Record_Ref{
				{key = om.Record_Key{domain_id = "ag", local_id = "note-shared"}, revision_id = "ag-ns-r1"},
				{key = om.Record_Key{domain_id = "ag", local_id = "note-priv"}, revision_id = "ag-np-r1"},
			},
		},
	}
	cap_rc, cap_err := om.capsule_create(store, curator, om.Capsule_Create_Request{
		key           = om.Record_Key{domain_id = "ag", local_id = "cap-1"},
		revision_id   = "cap1-r1",
		access_tier   = .Domain_Shared,
		title         = "Agent Session",
		commit_id     = "c-cap1",
		idempotency_key = "c-cap1",
		document      = om.Capsule_Document{
			schema_version       = 1,
			capsule_id           = "cap-1",
			project_id           = "session",
			curator_principal_id = "curator",
			status               = .Active,
			persona_profile      = om.Persona_Profile{agent_role = "researcher", working_identity = "Ada"},
			items                = cap_items[:],
		},
	})
	testing.expect_value(t, cap_err, om.Memory_Error.None)
	om.capsule_write_receipt_destroy(&cap_rc)

	lreq := simple_recall_request("ag", "")
	lreq.profile = .Lifeboat_Resume
	lreq.capsule_ref = om.Record_Ref{key = om.Record_Key{domain_id = "ag", local_id = "cap-1"}, revision_id = "cap1-r1"}

	lpkt, lerr := execute_recall(eng, helper, lreq)
	defer destroy_recall_packet(&lpkt)
	testing.expect_value(t, lerr, Recall_Error.None)
	testing.expect(t, lpkt.has_capsule_resume, "capsule_resume must be populated")
	saw_cap_org := false; saw_shared := false; saw_priv := false
	for rc in lpkt.ranked_candidates {
		if rc.organ == .Lifeboat_Capsule do saw_cap_org = true
		if rc.key.local_id == "note-shared" do saw_shared = true
		if rc.key.local_id == "note-priv" do saw_priv = true
	}
	testing.expect(t, saw_cap_org && saw_shared && !saw_priv, "Lifeboat must include shared ref and drop unauthorized private ref")
}

// ── Gate R2: Stale/Failed Preserved, Fallback, Historical & Temporal Windows ─

@(test)
test_r2_stale_failed_fallback_and_temporal_resolution :: proc(t: ^testing.T) {
	root, store := make_temp_store("r2_stale")
	defer cleanup_temp_store(root, store)

	create_domain_with_members(store, "mem", .Agent_Memory, "alice", nil, "")
	alice := om.Request_Actor{principal_id = "alice", domain_id = "mem"}

	publish_simple_doc(store, alice, "mem", "doc-1", "m-d1-r1", "", false, .Scientific, .Proposed, .Domain_Shared,
		"Gyroscope", "Gyroscope resonance drifts under thermal load", "c-m1")

	eng := recall_engine_init(store)
	defer recall_engine_destroy(eng)
	testing.expect_value(t, build_domain_representations(eng, alice, "mem", "g1"), Recall_Error.None)

	// Publish unindexed doc-2 after g1 + register Failed g2
	publish_simple_doc(store, alice, "mem", "doc-2", "m-d2-r1", "", false, .Scientific, .Proposed, .Domain_Shared,
		"Magnetometer", "Magnetometer quantum flutter detected on bay two", "c-m2")
	_ = om.representation_register_generation(store, alice, om.Representation_Generation{
		generation_id = "lex:mem:g2-failed", domain_id = "mem", producer_id = "test",
		representation_kind = .Lexical_Context, configuration_digest = "d", model_identity_json = "{}",
		status = .Failed, created_commit_id = "c-mfail", last_verified_unix_ms = 1000,
	})

	req := simple_recall_request("mem", "Magnetometer quantum flutter")
	req.budgets.enable_numerical = false
	pkt1, err1 := execute_recall(eng, alice, req)
	defer destroy_recall_packet(&pkt1)
	testing.expect_value(t, err1, Recall_Error.None)
	testing.expect(t, len(pkt1.context_blocks) >= 1 && pkt1.context_blocks[0].key.local_id == "doc-2", "raw fallback must recover unindexed doc-2")
	has_fb_trace := false
	for tr in pkt1.acquisition_trace {
		if tr.status == .Fallback_Raw do has_fb_trace = true
	}
	testing.expect(t, has_fb_trace, "trace must record Fallback_Raw")

	// Mark active g1 Stale -> triggers Partial_Stale_Fallback
	testing.expect_value(t, mark_representation_status(store, alice, "mem", "lex:mem:g1", .Stale), Recall_Error.None)
	req2 := simple_recall_request("mem", "Gyroscope resonance")
	req2.budgets.enable_numerical = false
	pkt2, err2 := execute_recall(eng, alice, req2)
	defer destroy_recall_packet(&pkt2)
	testing.expect_value(t, err2, Recall_Error.None)
	testing.expect_value(t, pkt2.completeness, Recall_Completeness.Partial_Stale_Fallback)

	// Historical vs Current_Only + relative "yesterday" window
	t_old := i64(1_700_000_000_000)
	t_new := t_old + 2 * DAY_MS
	tc_old := [1]om.Temporal_Coordinate{{coordinate_id = "tco", axis = .Event_Valid, calendar_id = "gregorian", precision = .Day, lower_bound = t_old, has_lower_bound = true, upper_bound = t_old, has_upper_bound = true}}
	tc_new := [1]om.Temporal_Coordinate{{coordinate_id = "tcn", axis = .Event_Valid, calendar_id = "gregorian", precision = .Day, lower_bound = t_new, has_lower_bound = true, upper_bound = t_new, has_upper_bound = true}}

	publish_simple_doc(store, alice, "mem", "bike", "bike-r1", "", false, .Observation, .Proposed, .Domain_Shared,
		"Bike Choice", "vintage cobalt gravel bicycle", "c-bk1", false, "", tc_old[:])
	publish_simple_doc(store, alice, "mem", "bike", "bike-r2", "bike-r1", true, .Observation, .Proposed, .Domain_Shared,
		"Bike Choice", "titanium road bicycle today", "c-bk2", false, "", tc_new[:])
	testing.expect_value(t, build_domain_representations(eng, alice, "mem", "g3"), Recall_Error.None)

	q_cur := simple_recall_request("mem", "cobalt gravel bicycle")
	q_cur.budgets.enable_numerical = false
	p_cur, _ := execute_recall(eng, alice, q_cur)
	defer destroy_recall_packet(&p_cur)
	saw_r1_cur := false
	for rc in p_cur.ranked_candidates do if rc.revision_id == "bike-r1" do saw_r1_cur = true
	testing.expect(t, !saw_r1_cur, "Current_Only must exclude historical bike-r1")

	q_hist := simple_recall_request("mem", "cobalt gravel bicycle")
	q_hist.access_policy = .Allow_Historical
	q_hist.budgets.enable_numerical = false
	p_hist, _ := execute_recall(eng, alice, q_hist)
	defer destroy_recall_packet(&p_hist)
	saw_r1_hist := false
	for rc in p_hist.ranked_candidates do if rc.revision_id == "bike-r1" && !rc.is_current do saw_r1_hist = true
	testing.expect(t, saw_r1_hist, "Allow_Historical must recover non-current bike-r1")

	q_rel := simple_recall_request("mem", "what bicycle update happened yesterday")
	q_rel.temporal.reference_time_unix_ms = t_new + DAY_MS + 3_600_000
	q_rel.temporal.has_reference_time = true
	q_rel.budgets.enable_numerical = false
	p_rel, _ := execute_recall(eng, alice, q_rel)
	defer destroy_recall_packet(&p_rel)
	testing.expect(t, p_rel.prepared_query.has_date_bounds, "yesterday must resolve to parsed_date_bounds")
	saw_r2 := false
	for b in p_rel.context_blocks do if b.revision_id == "bike-r2" do saw_r2 = true
	testing.expect(t, saw_r2, "temporal query must find bike-r2")
}

// ── Gate R2: Non-Collapse, Obligations, Budgets, Pagination & Env ────────────

@(test)
test_r2_confluence_obligations_pagination_and_env :: proc(t: ^testing.T) {
	root, store := make_temp_store("r2_conf")
	defer cleanup_temp_store(root, store)

	create_domain_with_members(store, "lab", .Scientific_Library, "alice", nil, "")
	alice := om.Request_Actor{principal_id = "alice", domain_id = "lab"}

	same_body := "identical failure trace on port 9090 during cold handshake"
	publish_simple_doc(store, alice, "lab", "attempt-01", "a1-r1", "", false, .Scientific, .Proposed, .Domain_Shared, "Attempt 1", same_body, "c-l1")
	publish_simple_doc(store, alice, "lab", "attempt-02", "a2-r1", "", false, .Scientific, .Proposed, .Domain_Shared, "Attempt 2", same_body, "c-l2")
	publish_simple_doc(store, alice, "lab", "ev-01", "e1-r1", "", false, .Evidential, .Proposed, .Domain_Shared, "Handshake Evidence", "port 9090 handshake timeout trace", "c-l3")

	// Link attempt-01 -> ev-01
	rels := [1]om.Memory_Relation_Input{{
		relation_id   = "rel-a1-e1",
		relation_kind = "supports",
		from          = om.Record_Ref{key = om.Record_Key{domain_id = "lab", local_id = "attempt-01"}, revision_id = "a1-r1"},
		to            = om.Record_Ref{key = om.Record_Key{domain_id = "lab", local_id = "ev-01"}, revision_id = "e1-r1"},
		rationale     = "witnessed port 9090 timeout",
	}}
	rc_rel, _ := om.publish(store, alice, om.Typed_Change_Set{commit_id = "c-rel", idempotency_key = "c-rel", relations = rels[:]})
	om.commit_receipt_destroy(&rc_rel)

	eng := recall_engine_init(store)
	defer recall_engine_destroy(eng)
	testing.expect_value(t, build_domain_representations(eng, alice, "lab", "lg1"), Recall_Error.None)

	req := simple_recall_request("lab", "port 9090 handshake timeout")
	req.budgets.enable_numerical = false
	obs := [1]Acquisition_Obligation{{
		obligation_id     = "ob-1",
		description       = "cover all port 9090 failure witnesses",
		required_families = []om.Family{.Scientific, .Evidential},
		min_witnesses     = 3,
	}}
	req.obligations = obs[:]

	pkt, perr := execute_recall(eng, alice, req)
	defer destroy_recall_packet(&pkt)
	testing.expect_value(t, perr, Recall_Error.None)
	testing.expect(t, len(pkt.obligations) == 1 && pkt.obligations[0].satisfied && pkt.obligations[0].witness_count >= 3,
		"attempt-01 and attempt-02 with identical content must remain distinct witnesses")

	// Continuation pagination + Context_Environment methods
	create_domain_with_members(store, "env", .Agent_Memory, "alice", nil, "")
	env_actor := om.Request_Actor{principal_id = "alice", domain_id = "env"}
	publish_simple_doc(store, env_actor, "env", "doc-1", "env-d1-r1", "", false, .Source, .Proposed, .Domain_Shared, "D1", "Orbital telemetry nominal pass one", "c-e1a")
	publish_simple_doc(store, env_actor, "env", "doc-1", "env-d1-r2", "env-d1-r1", true, .Source, .Proposed, .Domain_Shared, "D1", "Orbital telemetry revised pass two", "c-e1b")
	publish_simple_doc(store, env_actor, "env", "doc-2", "env-d2-r1", "", false, .Source, .Proposed, .Domain_Shared, "D2", "Orbital telemetry secondary channel", "c-e2")
	publish_simple_doc(store, env_actor, "env", "doc-3", "env-d3-r1", "", false, .Source, .Proposed, .Domain_Shared, "D3", "Orbital telemetry third channel", "c-e3")
	testing.expect_value(t, build_domain_representations(eng, env_actor, "env", "eg1"), Recall_Error.None)

	cenv := context_env_init(eng, env_actor, "env")
	preq := simple_recall_request("env", "Orbital telemetry")
	preq.budgets.enable_numerical = false
	preq.output_budget = Output_Budget{max_items = 2, max_bytes = 4096, per_source_limit = 2}

	p1, ep1 := env_search(&cenv, preq)
	defer destroy_recall_packet(&p1)
	testing.expect_value(t, ep1, Recall_Error.None)
	testing.expect_value(t, len(p1.context_blocks), 2)
	testing.expect_value(t, p1.completeness, Recall_Completeness.Partial_Budget_Exhausted)
	testing.expect(t, p1.has_continuation, "page 1 must emit Continuation_Token")

	p2, ep2 := env_continue_search(&cenv, preq, p1.continuation)
	defer destroy_recall_packet(&p2)
	testing.expect_value(t, ep2, Recall_Error.None)
	testing.expect(t, len(p2.context_blocks) >= 1, "page 2 must return remaining item")
	for b1 in p1.context_blocks {
		for b2 in p2.context_blocks {
			testing.expect(t, b1.key.local_id != b2.key.local_id, "pages must not overlap")
		}
	}

	r1_ref := om.Record_Ref{key = om.Record_Key{domain_id = "env", local_id = "doc-1"}, revision_id = "env-d1-r1"}
	r2_ref := om.Record_Ref{key = om.Record_Key{domain_id = "env", local_id = "doc-1"}, revision_id = "env-d1-r2"}
	sl, sl_err := env_slice_utf8(&cenv, r2_ref, 0, 17)
	defer delete(sl)
	testing.expect_value(t, sl_err, Recall_Error.None)
	testing.expect_value(t, sl, "Orbital telemetry")

	ins1, ins2, diff_changed, cerr := env_compare_revisions(&cenv, r1_ref, r2_ref)
	defer { destroy_record_inspection(&ins1); destroy_record_inspection(&ins2) }
	testing.expect_value(t, cerr, Recall_Error.None)
	testing.expect(t, ins2.is_current && diff_changed, "compare_revisions must detect payload diff and current head")

	// Multi-turn ~9.5 KiB weaver compaction
	create_domain_with_members(store, "sess", .Agent_Memory, "alice", nil, "")
	s_actor := om.Request_Actor{principal_id = "alice", domain_id = "sess"}
	for si in 1 ..= 4 {
		sb := strings.builder_make(context.temp_allocator)
		for turn in 1 ..= 28 {
			if turn == 20 {
				fmt.sbprintf(&sb, "Turn %d: mirror actuator telemetry reading on bank %d matches optical interferometer.\n\n", turn, si)
			} else {
				fmt.sbprintf(&sb, "Turn %d: routine subsystem status check holding steady with nominal cooling pressure and baseline frame sync %d across logs.\n\n", turn, turn * 17 + si)
			}
		}
		publish_simple_doc(store, s_actor, "sess", fmt.tprintf("sess-%d", si), fmt.tprintf("s%d-r1", si), "", false, .Source, .Proposed, .Domain_Shared,
			fmt.tprintf("Session %d", si), strings.to_string(sb), fmt.tprintf("c-s%d", si))
	}
	testing.expect_value(t, build_domain_representations(eng, s_actor, "sess", "sg1"), Recall_Error.None)

	sreq := simple_recall_request("sess", "mirror actuator optical interferometer bank")
	sreq.budgets.enable_numerical = false
	sreq.output_budget = Output_Budget{max_items = 5, max_bytes = 20_480, has_max_tokens = true, max_estimated_tokens = 4096, per_source_limit = 2}
	spkt, serr := execute_recall(eng, s_actor, sreq)
	defer destroy_recall_packet(&spkt)
	testing.expect_value(t, serr, Recall_Error.None)
	testing.expect_value(t, len(spkt.context_blocks), 4)
	testing.expect(t, spkt.estimated_tokens <= 4096, "token budget must be respected")
	for b in spkt.context_blocks {
		testing.expect(t, strings.contains(b.source_excerpt, "mirror actuator"), "excerpt must home in on matching turn 20 paragraph")
	}
}

// ── Gate R3: Pluggable Lexical_Organ Swap & Fail-Closed Registry ─────────────

@(test)
test_r3_pluggable_lexical_swap_and_backend_registry :: proc(t: ^testing.T) {
	// 1. Registry fail-closed compatibility checks
	reg := backend_registry_default()
	defer backend_registry_destroy(&reg)

	strict := compatibility_policy_strict()
	d_cross := evaluate_compatibility(&reg, strict, "space_a", "bionic_jina/g5-q8v", 768, "space_b", "bionic_jina/g5-q8v", 768)
	testing.expect(t, !d_cross.compatible, "strict policy must refuse cross-space")

	d_dim := evaluate_compatibility(&reg, strict, "space_a", "bionic_jina/g5-q8v", 768, "space_a", "bionic_jina/g5-q8v", 512)
	testing.expect(t, !d_dim.compatible, "must refuse MRL dimension mismatch 768 vs 512")

	bridge := compatibility_policy_explicit_bridge([]string{"space_b"}, []string{"space_a"})
	defer compatibility_policy_destroy(&bridge)
	d_br := evaluate_compatibility(&reg, bridge, "space_a", "bionic_jina/g5-q8v", 768, "space_b", "bionic_jina/g5-q8v", 768)
	testing.expect(t, d_br.compatible && d_br.bridged, "explicit bridge should permit same-dim cross-space")

	d_rej := evaluate_compatibility(&reg, bridge, "space_a", "P6_Pair_Act_Lut", 768, "space_b", "bionic_jina/g5-q8v", 768)
	testing.expect(t, !d_rej.compatible, "rejected P6_Pair_Act_Lut must stay refused even with bridge")

	// Vector cache key uniqueness
	k1 := vector_cache_key("sp1", "cfg1", 768, "hello")
	k2 := vector_cache_key("sp2", "cfg1", 768, "hello")
	k3 := vector_cache_key("sp1", "cfg1", 512, "hello")
	defer { delete(k1); delete(k2); delete(k3) }
	testing.expect(t, k1 != k2 && k1 != k3, "vector_cache_key must separate space and dim")

	// Chapter UTF-8 byte offsets
	chap_txt := "# Heading One\n\nFirst paragraph about stellar navigation and sextants across calm seas during long nocturnal expeditions across equatorial waters.\n\nSecond paragraph describing lighthouse optics, Fresnel prisms, rotating mirrors, and coastal fog horns across dark nights along rocky headlands."
	chunks := chunk_chapter_regions(chap_txt, 200, 32)
	defer destroy_chapter_chunks(chunks)
	testing.expect(t, len(chunks) >= 2, "chunker must emit multiple chunks")
	for ch in chunks {
		testing.expect_value(t, chap_txt[ch.byte_start:ch.byte_end], ch.text)
	}

	// 2. Pluggable Lexical_Organ vtable hot-swap & withdrawn manuscript check
	root, store := make_temp_store("r3_swap")
	defer cleanup_temp_store(root, store)
	create_domain_with_members(store, "sw", .Foxglove, "alice", nil, "")
	alice := om.Request_Actor{principal_id = "alice", domain_id = "sw"}

	ing_spec := Chapter_Ingest_Spec{
		domain_id      = "sw",
		managed_prefix = "ch-",
		retire_missing = true,
		docs           = []Chapter_Doc_Spec{
			{local_id = "ch-1", title = "Chapter 1", text = "Active chapter about harbor beacons.", access_tier = .Domain_Shared},
			{local_id = "ch-2", title = "Chapter 2", text = "Contains WITHDRAWN_CH2_MARKER secret.", access_tier = .Domain_Shared},
		},
	}
	eng := recall_engine_init(store)
	defer recall_engine_destroy(eng)
	testing.expect_value(t, ingest_chapter_manuscript(eng, alice, ing_spec), Recall_Error.None)

	// Re-ingest without ch-2 so ch-2 becomes Withdrawn
	ing_spec2 := Chapter_Ingest_Spec{
		domain_id      = "sw",
		managed_prefix = "ch-",
		retire_missing = true,
		docs           = []Chapter_Doc_Spec{
			{local_id = "ch-1", title = "Chapter 1", text = "Active chapter about harbor beacons.", access_tier = .Domain_Shared},
		},
	}
	testing.expect_value(t, ingest_chapter_manuscript(eng, alice, ing_spec2), Recall_Error.None)

	wd_pkt, wd_err := execute_recall(eng, alice, simple_recall_request("sw", "WITHDRAWN_CH2_MARKER"))
	defer destroy_recall_packet(&wd_pkt)
	testing.expect_value(t, wd_err, Recall_Error.None)
	for b in wd_pkt.context_blocks {
		testing.expect(t, b.key.local_id != "ch-2", "withdrawn chapter must never leak even via RawSourceFallback")
	}

	// Swap custom Mock_Lexical_Organ through vtable cleanly
	Mock_Lex :: struct {
		called: int,
		docs:   [dynamic]Lexical_Doc_Input,
	}
	mock := Mock_Lex{docs = make([dynamic]Lexical_Doc_Input)}
	defer delete(mock.docs)

	mock_vt := Lexical_Organ_VTable{
		name = proc(ctx: rawptr) -> string { _ = ctx; return "mock-lexical-v2" },
		generation_id = proc(ctx: rawptr) -> string { _ = ctx; return "lex:sw:mock-v2" },
		apply_delta = proc(ctx: rawptr, upserts: []Lexical_Doc_Input, deletes: []u64) -> Recall_Error {
			_ = deletes
			m := (^Mock_Lex)(ctx)
			for u in upserts do append(&m.docs, u)
			return .None
		},
		query = proc(ctx: rawptr, ws: rawptr, q: Lexical_Query, acl_mask: []u64, out: ^[dynamic]Lexical_Hit) -> Recall_Error {
			_ = ws; _ = acl_mask
			m := (^Mock_Lex)(ctx)
			m.called += 1
			clear(out)
			if strings.contains(q.query_text, "harbor") && len(m.docs) > 0 {
				d := m.docs[0]
				append(out, Lexical_Hit{ext_doc_id = d.ext_doc_id, key = d.key, revision_id = d.revision_id, is_current = d.is_current, family = d.family, lifecycle = d.lifecycle, resolution = d.resolution, span = d.span, title = d.title, score = 42.0, rank = 1})
			}
			return .None
		},
		reset_workspace = proc(ctx: rawptr) { _ = ctx },
	}
	ch1_head, _ := om.resource_head_rev(store, om.Record_Key{domain_id = "sw", local_id = "ch-1"}, context.temp_allocator)
	set_domain_lexical_organ(eng, "sw", &mock, mock_vt)
	_ = mock_vt.apply_delta(&mock, []Lexical_Doc_Input{{ext_doc_id = 999, key = om.Record_Key{domain_id = "sw", local_id = "ch-1"}, revision_id = ch1_head, is_current = true, family = .Narrative, lifecycle = .Proposed, resolution = .Record, span = Byte_Span{0, 10}, title = "Chapter 1"}}, nil)

	sw_pkt, sw_err := execute_recall(eng, alice, simple_recall_request("sw", "harbor beacons"))
	defer destroy_recall_packet(&sw_pkt)
	testing.expect_value(t, sw_err, Recall_Error.None)
	testing.expect_value(t, mock.called, 1)
	testing.expect(t, len(sw_pkt.context_blocks) == 1 && sw_pkt.context_blocks[0].key.local_id == "ch-1", "swapped vtable must serve query")
}

// ── Gate R4: Live Numerical Organ, Incremental Delta Sync & Degradation ──────

@(test)
test_r4_incremental_delta_sync_and_numerical_degradation :: proc(t: ^testing.T) {
	root, store := make_temp_store("r4_delta")
	defer cleanup_temp_store(root, store)

	create_domain_with_members(store, "num", .Scientific_Library, "alice", nil, "")
	alice := om.Request_Actor{principal_id = "alice", domain_id = "num"}

	publish_simple_doc(store, alice, "num", "pet-care", "p1-r1", "", false, .Scientific, .Proposed, .Domain_Shared,
		"Feline Diet", "Tabby cat prefers fresh wild salmon daily.\n\nKeep clean water bowl nearby.", "c-n1")
	publish_simple_doc(store, alice, "num", "turbine", "t1-r1", "", false, .Scientific, .Proposed, .Domain_Shared,
		"Turbine Spec", "Axial compressor blades spin at 18000 RPM.", "c-n2")

	// Try live bionic-jina GPU crystal if available; otherwise deterministic clean orthogonal unit embeddings (0 named pipes!)
	det_embed :: proc(user_data: rawptr, text: string, out_vec: []f32) -> bool {
		_ = user_data
		for &x in out_vec do x = 0.0
		low := ascii_tolower_str(text, context.temp_allocator)
		if strings.contains(low, "salmon") || strings.contains(low, "cat") || strings.contains(low, "tabby") || strings.contains(low, "feline") {
			out_vec[0] = 1.0
		} else if strings.contains(low, "turbine") || strings.contains(low, "compressor") || strings.contains(low, "rotor") {
			out_vec[1] = 1.0
		} else {
			out_vec[2] = 1.0
		}
		return true
	}

	plug := Numerical_Plug_Provider{
		available     = true,
		space_id_hex  = "space_bionic_jina_q8v_v1",
		producer_id   = "bionic_jina/g5-q8v",
		dimension     = bq.DIMENSION,
		config_sha256 = "cfg-det-768",
		embed_proc    = det_embed,
	}

	eng := recall_engine_init(store)
	defer recall_engine_destroy(eng)
	eng.plug = &plug

	testing.expect_value(t, build_domain_representations(eng, alice, "num", "ng1"), Recall_Error.None)

	// Pure numerical paraphrase query (lexical/temporal/graph disabled!)
	nreq := simple_recall_request("num", "feline seafood nutrition")
	nreq.budgets.enable_lexical = false
	nreq.budgets.enable_temporal = false
	nreq.budgets.enable_graph = false
	npkt, nerr := execute_recall(eng, alice, nreq)
	defer destroy_recall_packet(&npkt)
	testing.expect_value(t, nerr, Recall_Error.None)
	testing.expect(t, len(npkt.ranked_candidates) >= 1 && npkt.ranked_candidates[0].key.local_id == "pet-care" && npkt.ranked_candidates[0].organ == .Numerical_Plug,
		"numerical organ must surface pet-care via Cow_Directory")

	// Incremental 1-doc delta update: mutate "turbine" to add "titanium rotor" -> sync_domain_deltas updates ONLY 1 doc!
	publish_simple_doc(store, alice, "num", "turbine", "t1-r2", "t1-r1", true, .Scientific, .Proposed, .Domain_Shared,
		"Turbine Spec", "Axial compressor titanium rotor assembly validated.", "c-n3")
	synced, derr := sync_domain_deltas(eng, alice, "num")
	testing.expect_value(t, derr, Recall_Error.None)
	testing.expect_value(t, synced, 1)

	dreq := simple_recall_request("num", "titanium rotor assembly")
	dpkt, derr2 := execute_recall(eng, alice, dreq)
	defer destroy_recall_packet(&dpkt)
	testing.expect_value(t, derr2, Recall_Error.None)
	testing.expect(t, len(dpkt.context_blocks) >= 1 && dpkt.context_blocks[0].revision_id == "t1-r2", "incremental sync must reflect mutated revision t1-r2")

	// Graceful plug unavailability -> Partial_Organ_Unavailable + lexical recovery
	plug.available = false
	ureq := simple_recall_request("num", "tabby cat salmon")
	upkt, uerr := execute_recall(eng, alice, ureq)
	defer destroy_recall_packet(&upkt)
	testing.expect_value(t, uerr, Recall_Error.None)
	testing.expect_value(t, upkt.completeness, Recall_Completeness.Partial_Organ_Unavailable)
	testing.expect(t, len(upkt.context_blocks) >= 1 && upkt.context_blocks[0].key.local_id == "pet-care", "lexical organ must still recover pet-care")

	// Live GPU crystal sanity if disk files present (best-effort non-failing smoke)
	q8_path := "C:\\bionic-jina-target\\jina-v5-c6b-q8v.bjin01"
	if os.exists(q8_path) {
		c_jina, ok_c := bj.crystal_open(q8_path, false, false)
		if ok_c {
			defer bj.crystal_destroy(&c_jina)
			gpu: bj.Gpu_Engine
			if bj.gpu_engine_init(&gpu, &c_jina, 8, 512, false) {
				defer bj.gpu_engine_destroy(&gpu)
				bpe: bj.Bpe_Tokenizer
				if bj.bpe_tokenizer_init(&bpe, c_jina.bpe_raw) {
					defer bj.bpe_tokenizer_destroy(&bpe)
					bpe_sc: bj.Bpe_Scratch
					bj.bpe_scratch_init(&bpe_sc)
					defer bj.bpe_scratch_destroy(&bpe_sc)
					toks := bj.bpe_encode(&bpe, "quantum optical interferometer", &bpe_sc)
					out_f := make([]f32, bq.DIMENSION)
					defer delete(out_f)
					seqs := [1][]i32{toks}
					ok_g := bj.gpu_embed_tokens(&gpu, &c_jina, seqs[:], bq.DIMENSION, out_f)
					testing.expect(t, ok_g, "live in-process bionic-jina GPU embed should succeed")
				}
			}
		}
	}
}

// ── Gate R5: Zero-Alloc Warm Workspace & Zero-SQLite Identity Automaton ──────

@(test)
test_r5_zero_alloc_warm_workspace_and_identity_cache :: proc(t: ^testing.T) {
	root, store := make_temp_store("r5_zero")
	defer cleanup_temp_store(root, store)

	create_domain_with_members(store, "zdom", .Agent_Memory, "alice", nil, "")
	alice := om.Request_Actor{principal_id = "alice", domain_id = "zdom"}

	// Register Identity record with aliases
	publish_simple_doc(store, alice, "zdom", "id-ada", "id-ada-r1", "", false, .Identity, .Proposed, .Domain_Shared,
		"Ada Lovelace", "mathematician profile", "c-z0", false, "", nil,
		om.Family_Data{canonical_label = "Ada Lovelace", namespace = "people", aliases = []string{"Countess Lovelace", "Augusta King"}})

	publish_simple_doc(store, alice, "zdom", "note-1", "n1-r1", "", false, .Collaborative, .Proposed, .Domain_Shared,
		"Analytical Engine Notes", "Ada Lovelace authored Note G algorithm for Bernoulli numbers.", "c-z1")

	eng := recall_engine_init(store)
	defer recall_engine_destroy(eng)
	testing.expect_value(t, build_domain_representations(eng, alice, "zdom", "zg1"), Recall_Error.None)

	ws := workspace_init()
	defer workspace_destroy(&ws)

	// Reusable caller packet arena
	pkt_buf := make([]u8, 4 * 1024 * 1024)
	defer delete(pkt_buf)
	pkt_arena: mem.Arena
	mem.arena_init(&pkt_arena, pkt_buf)
	pkt_alloc := mem.arena_allocator(&pkt_arena)

	req := simple_recall_request("zdom", "notes by Countess Lovelace")
	req.budgets.enable_numerical = false
	req.budgets.enable_temporal = false
	req.budgets.enable_graph = false

	// 1 cold warmup call to compile Identity_Cache Dragonfly automaton & size Weave_Workspace
	warm_pkt, werr := execute_recall(eng, alice, req, &ws, pkt_alloc)
	testing.expect_value(t, werr, Recall_Error.None)
	saw_note1 := false
	for b in warm_pkt.context_blocks do if b.key.local_id == "note-1" do saw_note1 = true
	testing.expect(t, saw_note1, "alias expansion must resolve note-1")
	mem.arena_free_all(&pkt_arena)

	reads_after_warmup := eng.domains["zdom"].identity_cache.sqlite_reads_total
	testing.expect_value(t, reads_after_warmup, u64(1))

	// Counting allocator wrapper around context.allocator during 1,000 warm execute_recall + Context_Environment calls
	Counting_State :: struct {
		backing: mem.Allocator,
		allocs:  u64,
		reallocs: u64,
	}
	count_proc :: proc(allocator_data: rawptr, mode: mem.Allocator_Mode, size, alignment: int, old_memory: rawptr, old_size: int, loc := #caller_location) -> ([]u8, mem.Allocator_Error) {
		cs := (^Counting_State)(allocator_data)
		if mode == .Alloc || mode == .Alloc_Non_Zeroed {
			cs.allocs += 1
		} else if mode == .Resize || mode == .Resize_Non_Zeroed {
			cs.reallocs += 1
		}
		return cs.backing.procedure(cs.backing.data, mode, size, alignment, old_memory, old_size, loc)
	}

	cstate := Counting_State{backing = context.allocator}
	counting_alloc := mem.Allocator{procedure = count_proc, data = &cstate}
	ref1 := om.Record_Ref{key = om.Record_Key{domain_id = "zdom", local_id = "note-1"}, revision_id = "n1-r1"}
	cenv := context_env_init(eng, alice, "zdom")

	prev_ctx := context.allocator
	context.allocator = counting_alloc
	for _ in 0 ..< 1000 {
		pkt, err := execute_recall(eng, alice, req, &ws, pkt_alloc)
		if err != .None {
			context.allocator = prev_ctx
			testing.expect_value(t, err, Recall_Error.None)
			break
		}
		_ = pkt.rendered_bytes

		sl, serr := env_slice_utf8(&cenv, ref1, 0, 12, pkt_alloc, &ws)
		if serr != .None || sl != "Ada Lovelace" {
			context.allocator = prev_ctx
			testing.expect_value(t, serr, Recall_Error.None)
			testing.expect_value(t, sl, "Ada Lovelace")
			break
		}

		mem.arena_free_all(&pkt_arena)
		free_all(context.temp_allocator)
	}
	context.allocator = prev_ctx

	testing.expect_value(t, cstate.allocs + cstate.reallocs, u64(0))
	testing.expect_value(t, eng.domains["zdom"].identity_cache.sqlite_reads_total, reads_after_warmup)
}

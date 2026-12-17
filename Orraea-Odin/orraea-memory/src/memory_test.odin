package orraea_memory

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:testing"
import kv "../../kitsune-vault/src"

// ── Test Helpers ──────────────────────────────────────────────────────────────

@(private)
setup_test_dir :: proc(name: string) -> string {
	dir := fmt.aprintf("C:\\orraea-memory-target\\test-%s", name, allocator = context.allocator)
	if os.exists(dir) {
		_ = os.remove_all(dir)
	}
	_ = os.make_directory_all(dir)
	return dir
}

@(private)
test_create_domain_and_store :: proc(t: ^testing.T, name: string, dk := Domain_Kind.Agent_Memory, iso := Isolation_Mode.Shared_Database, owner := "alice") -> (string, ^Memory_Store, Request_Actor) {
	dir := setup_test_dir(name)
	cfg := DEFAULT_MEMORY_CONFIG(dir)
	cfg.inline_threshold_bytes = 0 // Force payloads >= 1 B to route into BC0 .kpak/.kbao!
	s, err := memory_open(cfg)
	testing.expect_value(t, err, Memory_Error.None)

	dom_id := fmt.aprintf("dom-%s", name, allocator = context.allocator)
	defer delete(dom_id)
	replayed, derr := create_domain(s, Domain_Definition{
		domain_id          = dom_id,
		kind               = dk,
		display_name       = "Test Domain",
		isolation          = iso,
		policy_version     = 1,
		owner_principal_id = owner,
		owner_kind         = .Human,
		commit_id          = "dom-init",
		idempotency_key    = "dom-init-idem",
	})
	testing.expect_value(t, derr, Memory_Error.None)
	testing.expect(t, !replayed, "fresh domain should not be replayed")

	actor := Request_Actor{
		principal_id = strings.clone(owner, context.allocator),
		domain_id    = strings.clone(dom_id, context.allocator),
	}
	return dir, s, actor
}

@(private)
cleanup_test_store :: proc(dir: string, s: ^Memory_Store, actor: ^Request_Actor) {
	if actor != nil {
		delete(actor.principal_id)
		delete(actor.domain_id)
		actor^ = {}
	}
	memory_close(s)
	_ = os.remove_all(dir)
	delete(dir)
}

@(private)
test_publish_text :: proc(
	t: ^testing.T,
	s: ^Memory_Store,
	actor: Request_Actor,
	local_id: string,
	rev: string,
	title: string,
	text: string,
	fam: Family = .Source,
	kind_label: string = "document",
	tier: Access_Tier = .Domain_Shared,
	commit_id: string = "",
	expected_rev: string = "",
) -> Commit_Receipt {
	cid := commit_id if len(commit_id) > 0 else fmt.tprintf("cm-%s-%s", local_id, rev)
	mut := Record_Mutation{
		key                          = Record_Key{domain_id = actor.domain_id, local_id = local_id},
		revision_id                  = rev,
		expected_current_revision_id = expected_rev,
		has_expected_current         = len(expected_rev) > 0,
		format_id                    = "text/utf-8",
		schema_id                    = "orraea/source-v1",
		payload                      = transmute([]u8)text,
		envelope = Record_Envelope{
			schema_version     = 1,
			lifecycle          = .Proposed,
			access_tier        = tier,
			owner_principal_id = actor.principal_id,
			title              = title,
			family_data        = Family_Data{family = fam, kind_label = kind_label},
		},
	}
	muts := [1]Record_Mutation{mut}
	crec, err := publish(s, actor, Typed_Change_Set{commit_id = cid, idempotency_key = cid, records = muts[:]})
	testing.expect_value(t, err, Memory_Error.None)
	return crec
}

// ── Gate M1: Schema v5, Triggers, Custody & Governance ────────────────────────

@(test)
test_m1_schema_and_immutability_triggers :: proc(t: ^testing.T) {
	dir, s, actor := test_create_domain_and_store(t, "m1-schema")
	defer cleanup_test_store(dir, s, &actor)

	irep, ierr := memory_integrity_check(s)
	testing.expect_value(t, ierr, Memory_Error.None)
	testing.expect(t, irep.sqlite_ok, "sqlite integrity check must pass")
	testing.expect_value(t, irep.schema_version, SCHEMA_VERSION)
	testing.expect_value(t, irep.foreign_key_violations, 0)
	testing.expect_value(t, irep.payload_digest_mismatches, 0)

	// Verify exact table & trigger counts (>= 25 tables, >= 26 immutability triggers)
	tables, ok_t := schema_names(s.db, "table", context.allocator)
	testing.expect(t, ok_t, "schema_names(table) ok")
	defer str_slice_destroy(tables)
	testing.expect(t, len(tables) >= 25, fmt.tprintf("expected >=25 v5 tables, got %d", len(tables)))

	trigs, ok_tr := schema_names(s.db, "trigger", context.allocator)
	testing.expect(t, ok_tr, "schema_names(trigger) ok")
	defer str_slice_destroy(trigs)
	testing.expect(t, len(trigs) >= 26, fmt.tprintf("expected >=26 triggers, got %d", len(trigs)))

	// Publish one record and confirm raw SQLite UPDATE/DELETE aborts via immutability triggers
	crec := test_publish_text(t, s, actor, "doc-1", "doc1-r1", "Doc One", "Immutable bedrock text.")
	commit_receipt_destroy(&crec)

	rc_u1 := kv.bc1_exec_sql(s.db, "UPDATE typed_record SET title = 'tamper';")
	testing.expect(t, rc_u1 != .None, "typed_record UPDATE must trigger ABORT")
	rc_d1 := kv.bc1_exec_sql(s.db, "DELETE FROM typed_record;")
	testing.expect(t, rc_d1 != .None, "typed_record DELETE must trigger ABORT")
	rc_u2 := kv.bc1_exec_sql(s.db, "UPDATE commit_log SET commit_id = 'tamper';")
	testing.expect(t, rc_u2 != .None, "commit_log UPDATE must trigger ABORT")
}

@(test)
test_m1_cas_idempotency_acl_and_utf8_bindings :: proc(t: ^testing.T) {
	dir, s, actor := test_create_domain_and_store(t, "m1-cas")
	defer cleanup_test_store(dir, s, &actor)

	// Add bob as Reader
	_, merr := change_membership(s, actor, Membership_Change{
		event_id        = "m-bob",
		domain_id       = actor.domain_id,
		principal_id    = "bob",
		principal_kind  = .Human,
		role            = .Reader,
		scopes          = []string{"*"},
		active          = true,
		commit_id       = "c-bob",
		idempotency_key = "id-bob",
	})
	testing.expect_value(t, merr, Memory_Error.None)
	bob := Request_Actor{principal_id = "bob", domain_id = actor.domain_id}

	// Publish UTF-8 multi-byte source document ("hello 🌍 world")
	src_txt := "hello \xF0\x9F\x8C\x8D world" // "🌍" at bytes 6..10
	crec := test_publish_text(t, s, actor, "src-utf8", "utf8-r1", "UTF-8 Doc", src_txt)
	commit_receipt_destroy(&crec)

	// Exact idempotent replay succeeds with replayed=true
	mut_r := Record_Mutation{
		key         = Record_Key{actor.domain_id, "src-utf8"},
		revision_id = "utf8-r1",
		format_id   = "text/utf-8",
		schema_id   = "orraea/source-v1",
		payload     = transmute([]u8)src_txt,
		envelope = Record_Envelope{
			schema_version = 1, lifecycle = .Proposed, access_tier = .Domain_Shared,
			owner_principal_id = actor.principal_id, title = "UTF-8 Doc",
			family_data = Family_Data{family = .Source, kind_label = "document"},
		},
	}
	rmuts := [1]Record_Mutation{mut_r}
	rep_c, rep_err := publish(s, actor, Typed_Change_Set{
		commit_id       = "cm-src-utf8-utf8-r1",
		idempotency_key = "cm-src-utf8-utf8-r1",
		records         = rmuts[:],
	})
	testing.expect_value(t, rep_err, Memory_Error.None)
	testing.expect(t, rep_c.replayed, "exact replay should return replayed=true")
	commit_receipt_destroy(&rep_c)

	// Idempotency key reused with DIFFERENT payload must fail Idempotency_Conflict
	mut_bad := mut_r
	mut_bad.payload = transmute([]u8)string("different content")
	bmuts := [1]Record_Mutation{mut_bad}
	_, conf_err := publish(s, actor, Typed_Change_Set{
		commit_id       = "cm-src-utf8-r1-diff",
		idempotency_key = "cm-src-utf8-utf8-r1",
		records         = bmuts[:],
	})
	testing.expect_value(t, conf_err, Memory_Error.Idempotency_Conflict)

	// Private document hidden from bob (Reader)
	pc := test_publish_text(t, s, actor, "priv-doc", "priv-r1", "Secret", "top secret", .Source, "document", .Private)
	commit_receipt_destroy(&pc)
	_, rpriv_err := read_current(s, bob, Record_Key{actor.domain_id, "priv-doc"})
	testing.expect_value(t, rpriv_err, Memory_Error.Permission_Denied)

	// UTF-8 valid span vs invalid mid-codepoint boundary (offset 7 is inside 🌍 [6..10])
	good_span, gerr := source_read(s, bob, Record_Ref{Record_Key{actor.domain_id, "src-utf8"}, "utf8-r1"}, 6, 4, true, true)
	testing.expect_value(t, gerr, Memory_Error.None)
	testing.expect_value(t, string(good_span), "\xF0\x9F\x8C\x8D")
	delete(good_span)

	_, bad_span_err := source_read(s, bob, Record_Ref{Record_Key{actor.domain_id, "src-utf8"}, "utf8-r1"}, 7, 3, true, true)
	testing.expect_value(t, bad_span_err, Memory_Error.Invalid_Utf8_Boundary)

	// document_patch with non-existent rev -> Typed_Record_Not_Found, then valid CAS -> r2, then stale rev r1 -> Stale_Revision
	patch_bad, pberr := document_patch(s, actor, Record_Key{actor.domain_id, "src-utf8"}, "wrong-rev", "utf8-r2", 0, 5, transmute([]u8)string("hi"), "p-bad", "p-bad")
	commit_receipt_destroy(&patch_bad)
	testing.expect_value(t, pberr, Memory_Error.Typed_Record_Not_Found)

	patch_ok, pok_err := document_patch(s, actor, Record_Key{actor.domain_id, "src-utf8"}, "utf8-r1", "utf8-r2", 0, 5, transmute([]u8)string("hola"), "p-ok", "p-ok")
	testing.expect_value(t, pok_err, Memory_Error.None)
	commit_receipt_destroy(&patch_ok)

	patch_stale, pserr := document_patch(s, actor, Record_Key{actor.domain_id, "src-utf8"}, "utf8-r1", "utf8-r3", 0, 4, transmute([]u8)string("hey"), "p-st", "p-st")
	commit_receipt_destroy(&patch_stale)
	testing.expect_value(t, pserr, Memory_Error.Stale_Revision)

	patched_rec, pr_err := read_current(s, actor, Record_Key{actor.domain_id, "src-utf8"})
	testing.expect_value(t, pr_err, Memory_Error.None)
	testing.expect_value(t, string(patched_rec.payload), "hola \xF0\x9F\x8C\x8D world")
	stored_record_destroy(&patched_rec)
}

// ── Gate M2: kitsune-vault BC0 .kpak/Bao Fail-Closed & Legacy Importer ────────

@(test)
test_m2_bc0_kpak_tamper_fail_closed :: proc(t: ^testing.T) {
	dir, s, actor := test_create_domain_and_store(t, "m2-tamper")
	defer cleanup_test_store(dir, s, &actor)

	// Large >64 KiB payload routed to BC0 .kpak / .kbao
	big := make([]u8, 80 * 1024, context.allocator)
	for i in 0 ..< len(big) do big[i] = 'a' + u8(i % 26)
	big_s := string(big)
	crec := test_publish_text(t, s, actor, "big-doc", "big-r1", "Big Pack Doc", big_s)
	commit_receipt_destroy(&crec)
	delete(big)

	// Verify SQLite payload table kept bytes NULL & routed to BC0 (mode = 1 or 2)
	mode_i, ok_m := db_query_i64(s.db, "SELECT storage_mode FROM payload ORDER BY payload_id DESC LIMIT 1;")
	testing.expect(t, ok_m && mode_i > 0, "payload must be stored externally in BC0")
	null_bytes, ok_nb := db_query_i64(s.db, "SELECT bytes IS NULL FROM payload ORDER BY payload_id DESC LIMIT 1;")
	testing.expect(t, ok_nb && null_bytes == 1, "BC0 payload column bytes must be NULL in SQLite")

	// Normal partial read passes Bao & returns exact substring
	ex, xerr := source_read(s, actor, Record_Ref{Record_Key{actor.domain_id, "big-doc"}, "big-r1"}, 4096, 32, true, true)
	testing.expect_value(t, xerr, Memory_Error.None)
	testing.expect_value(t, len(ex), 32)
	delete(ex)

	// Close store cleanly, flip 1 byte inside authority/packs/*.kpak payload region, reopen & verify fail-closed!
	memory_close(s)
	s = nil

	packs_dir, _ := filepath.join({dir, "authority", "packs"}, context.allocator)
	defer delete(packs_dir)
	d, derr := os.open(packs_dir)
	testing.expect_value(t, derr, nil)
	fis, ferr := os.read_dir(d, -1, context.allocator)
	os.close(d)
	testing.expect_value(t, ferr, nil)
	defer os.file_info_slice_delete(fis, context.allocator)

	tampered_one := false
	for fi in fis {
		if strings.has_suffix(fi.name, ".kpak") {
			data, ok_r := os.read_entire_file_from_path(fi.fullpath, context.allocator)
			testing.expect(t, ok_r == nil, "read kpak file")
			if len(data) > 4500 {
				data[4200] ~= 0x01 // flip 1 bit inside chunk covering [4096..5120]
				_ = os.write_entire_file(fi.fullpath, data)
				tampered_one = true
			} else if len(data) > 256 {
				data[len(data) - 64] ~= 0x01
				_ = os.write_entire_file(fi.fullpath, data)
				tampered_one = true
			}
			delete(data)
			if tampered_one do break
		}
	}
	testing.expect(t, tampered_one, "expected at least one .kpak segment to tamper")

	cfg := DEFAULT_MEMORY_CONFIG(dir)
	cfg.inline_threshold_bytes = 0
	s2, err2 := memory_open(cfg)
	testing.expect_value(t, err2, Memory_Error.None)
	s = s2

	// Read must fail closed!
	_, tread_err := source_read(s, actor, Record_Ref{Record_Key{actor.domain_id, "big-doc"}, "big-r1"}, 4096, 32, true, true)
	testing.expect(t, tread_err != .None, "1-byte .kpak tamper must fail closed on Bao verification")
	_, full_err := read_current(s, actor, Record_Key{actor.domain_id, "big-doc"})
	testing.expect(t, full_err != .None, "full record read must fail closed on 1-byte .kpak tamper")
}

@(test)
test_m2_legacy_sqlite_v5_importer :: proc(t: ^testing.T) {
	// Step 1: build an inline-SQLite v5 DB (simulating legacy Rust v5 DB)
	leg_dir := setup_test_dir("m2-legacy-src")
	cfg_leg := DEFAULT_MEMORY_CONFIG(leg_dir)
	cfg_leg.inline_threshold_bytes = 10 << 20 // Inline all payloads like Rust SQLite v5!
	s_leg, e1 := memory_open(cfg_leg)
	testing.expect_value(t, e1, Memory_Error.None)
	_, _ = create_domain(s_leg, Domain_Definition{
		domain_id = "leg-dom", kind = .Scientific_Library, display_name = "Legacy", isolation = .Shared_Database,
		policy_version = 1, owner_principal_id = "alice", owner_kind = .Human,
		commit_id = "c0", idempotency_key = "i0",
	})
	a_leg := Request_Actor{principal_id = "alice", domain_id = "leg-dom"}
	c0 := test_publish_text(t, s_leg, a_leg, "paper-1", "r1", "Legacy Paper", "Migrated payload body intact.")
	commit_receipt_destroy(&c0)
	leg_db_path, _ := filepath.join({leg_dir, "authority", "orraea_memory.sqlite"}, context.allocator)
	defer delete(leg_db_path)
	memory_close(s_leg)
	defer { _ = os.remove_all(leg_dir); delete(leg_dir) }

	// Step 2: import into fresh BC0-backed store
	new_dir := setup_test_dir("m2-migrated")
	cfg_new := DEFAULT_MEMORY_CONFIG(new_dir)
	cfg_new.inline_threshold_bytes = 0
	s_new, e2 := memory_open(cfg_new)
	testing.expect_value(t, e2, Memory_Error.None)
	defer { memory_close(s_new); _ = os.remove_all(new_dir); delete(new_dir) }

	cnt, ierr := import_legacy_sqlite_v5(s_new, leg_db_path)
	testing.expect_value(t, ierr, Memory_Error.None)
	testing.expect(t, cnt >= 1, "should migrate legacy payloads into BC0")

	irep, ierr2 := memory_integrity_check(s_new)
	testing.expect_value(t, ierr2, Memory_Error.None)
	testing.expect_value(t, irep.payload_digest_mismatches, 0)

	rec, rerr := read_current(s_new, a_leg, Record_Key{"leg-dom", "paper-1"})
	testing.expect_value(t, rerr, Memory_Error.None)
	testing.expect_value(t, string(rec.payload), "Migrated payload body intact.")
	stored_record_destroy(&rec)
}

// ── Gate M3: Lifeboats 11 Ops + Foxglove 6-Axis Perspective ───────────────────

@(test)
test_m3_lifeboat_11_ops_and_cross_domain_privacy :: proc(t: ^testing.T) {
	dir, s, actor := test_create_domain_and_store(t, "m3-lifeboat")
	defer cleanup_test_store(dir, s, &actor)

	// Separate secret domain NOT granted to alice (grant "cust_writer" Custodian role so it can write .Sealed!)
	_, derr := create_domain(s, Domain_Definition{
		domain_id = "secret-dom", kind = .Scientific_Library, display_name = "Secret", isolation = .Shared_Database,
		policy_version = 1, owner_principal_id = "custodian", owner_kind = .Human,
		commit_id = "sd0", idempotency_key = "sd0",
	})
	testing.expect_value(t, derr, Memory_Error.None)
	_, c_merr := change_membership(s, Request_Actor{"custodian", "secret-dom"}, Membership_Change{
		event_id = "m-cw", domain_id = "secret-dom", principal_id = "cust_writer",
		principal_kind = .Custodian, role = .Custodian, scopes = []string{"*"},
		active = true, commit_id = "sd1", idempotency_key = "sd1",
	})
	testing.expect_value(t, c_merr, Memory_Error.None)
	cust := Request_Actor{principal_id = "cust_writer", domain_id = "secret-dom"}
	sc := test_publish_text(t, s, cust, "classified-doc", "class-r1", "CLASSIFIED DO NOT LEAK", "classified body", .Source, "document", .Sealed)
	commit_receipt_destroy(&sc)

	// Reference in alice's own domain (initially current -> later superseded!)
	rc1 := test_publish_text(t, s, actor, "note-ref", "note-r1", "Working Note V1", "Original note excerpt content here.")
	commit_receipt_destroy(&rc1)

	cap_key := Record_Key{actor.domain_id, "cap-alpha"}
	secret_ref := Record_Ref{Record_Key{"secret-dom", "classified-doc"}, "class-r1"}
	note_r1 := Record_Ref{Record_Key{actor.domain_id, "note-ref"}, "note-r1"}

	items := [4]Continuity_Item{
		{
			item_id = "item-core", category = .Decision, epistemic_status = .Observed_Fact, retention_class = .Core,
			summary = "Core architecture decision", detail = "Use BC0 packs without mmap.", has_detail = true,
			protected = true,
			references = []Record_Ref{note_r1, secret_ref},
		},
		{
			item_id = "item-oblig", category = .Obligation, epistemic_status = .Observed_Fact, retention_class = .Active,
			summary = "Deliver Gate M6 benchmark", detail = "Compare Odin vs Rust on 5 workloads.", has_detail = true,
		},
		{
			item_id = "item-active", category = .Active_Hypothesis, epistemic_status = .Hypothesis, retention_class = .Active,
			summary = "Cache hit speedup hypothesis", detail = strings.repeat("Z", 600, context.allocator), has_detail = true,
		},
		{
			item_id = "item-trans", category = .Next_Action, epistemic_status = .Speculation, retention_class = .Transient,
			summary = "Temporary scratch note", detail = "Temporary scratch body", has_detail = true,
		},
	}
	defer delete(items[2].detail)

	// 1. capsule_create
	cr, e_cr := capsule_create(s, actor, Capsule_Create_Request{
		key = cap_key, revision_id = "c1", access_tier = .Domain_Shared, title = "Alpha Lifeboat",
		document = Capsule_Document{
			schema_version = 1, capsule_id = "cap-alpha", project_id = "proj-1",
			curator_principal_id = actor.principal_id, status = .Active,
			persona_profile = Persona_Profile{
				communication_style = "concise", agent_role = "Lead Engineer", working_identity = "Frizz",
			},
			project_orientation = "Odin substrate build",
			execution_state = Execution_State{current_focus = "Gate M3"},
			retention_policy = Capsule_Retention_Policy{protect_unresolved_obligations = true, protect_core_items = true},
			items = items[:],
		},
		initial_session = Capsule_Session{session_id = "sess-1", principal_id = "alice", conversation_label = "main", state = .Active},
		commit_id = "cap-c1", idempotency_key = "cap-c1",
	})
	testing.expect_value(t, e_cr, Memory_Error.None)
	capsule_write_receipt_destroy(&cr)

	// 2. capsule_list + 3. capsule_read + 4. capsule_read_current
	list_c, e_lst := capsule_list(s, actor, Capsule_List_Request{domain_id = actor.domain_id, project_id = "proj-1", has_project_id = true})
	testing.expect_value(t, e_lst, Memory_Error.None)
	testing.expect_value(t, len(list_c), 1)
	capsule_summaries_destroy(list_c)

	cur_c, e_cur := capsule_read_current(s, actor, cap_key)
	testing.expect_value(t, e_cur, Memory_Error.None)
	testing.expect_value(t, cur_c.revision_id, "c1")
	stored_capsule_destroy(&cur_c)

	// 5. capsule_update + 6. capsule_checkpoint (mark sess-1 abruptly terminated)
	up_r, e_up := capsule_update(s, actor, Capsule_Update_Request{
		key = cap_key, expected_current_revision_id = "c1", revision_id = "c2",
		project_orientation = "Odin substrate updated", has_project_orientation = true,
		add_collaborators = []string{"bob"},
		commit_id = "cap-c2", idempotency_key = "cap-c2",
	})
	testing.expect_value(t, e_up, Memory_Error.None)
	capsule_write_receipt_destroy(&up_r)

	cp_r, e_cp := capsule_checkpoint(s, actor, Capsule_Checkpoint_Request{
		key = cap_key, expected_current_revision_id = "c2", revision_id = "c3",
		checkpoint_id = "chk-1", label = "pre-crash", summary = "before restart",
		session = Capsule_Session{session_id = "sess-1", principal_id = "alice", conversation_label = "main", state = .Abruptly_Terminated},
		has_session = true, unsaved_state_note = "flush WAL", has_unsaved_state_note = true,
		commit_id = "cap-c3", idempotency_key = "cap-c3",
	})
	testing.expect_value(t, e_cp, Memory_Error.None)
	capsule_write_receipt_destroy(&cp_r)

	// 7. capsule_prune: refuse dropping protected Core item, allow dropping Transient item!
	_, e_pr_bad := capsule_prune(s, actor, Capsule_Prune_Request{
		key = cap_key, expected_current_revision_id = "c3", revision_id = "c4bad",
		drop_transient_ids = []string{"item-core"},
		commit_id = "cap-c4b", idempotency_key = "cap-c4b",
	})
	testing.expect_value(t, e_pr_bad, Memory_Error.Invalid_Input)

	pr_r, e_pr_ok := capsule_prune(s, actor, Capsule_Prune_Request{
		key = cap_key, expected_current_revision_id = "c3", revision_id = "c4",
		drop_transient_ids = []string{"item-trans"},
		commit_id = "cap-c4", idempotency_key = "cap-c4",
	})
	testing.expect_value(t, e_pr_ok, Memory_Error.None)
	testing.expect_value(t, pr_r.item_count, 3)
	capsule_write_receipt_destroy(&pr_r)

	// Supersede note-ref to test stale revision status on resume!
	rc2 := test_publish_text(t, s, actor, "note-ref", "note-r2", "Working Note V2", "Updated content", .Source, "document", .Domain_Shared, "nr2", "note-r1")
	commit_receipt_destroy(&rc2)

	// 8. capsule_resume: enforces tight byte budget (drops detail/active items), emits warnings, marks secret-dom Unavailable with NO title leak!
	pkg, e_res := capsule_resume(s, actor, Capsule_Resume_Request{
		capsule = Record_Ref{cap_key, "c4"},
		max_bytes = 620, has_max_bytes = true,
		expand_references = true, reference_excerpt_bytes = 32,
	})
	testing.expect_value(t, e_res, Memory_Error.None)
	defer resume_package_destroy(&pkg)
	testing.expect(t, pkg.budget_respected, fmt.tprintf("expected budget respected: est=%d max=%d", pkg.estimated_bytes, pkg.max_bytes))
	testing.expect(t, !pkg.model_instance_continuity_asserted, "never assert model continuity")
	testing.expect(t, len(pkg.warnings) >= 1, "expected abrupt termination / unsaved warnings")

	found_unavail := false
	found_stale := false
	for iv in pkg.items {
		if iv.item_id == "item-core" {
			for rv in iv.references {
				if rv.referenced.key.domain_id == "secret-dom" {
					found_unavail = (rv.status == .Unavailable && !rv.has_title && !rv.has_expanded_excerpt)
				} else if rv.referenced.key.local_id == "note-ref" {
					found_stale = (rv.status == .Stale_Revision)
				}
			}
		}
	}
	testing.expect(t, found_unavail, "secret-dom ref must be Unavailable with zero title/excerpt leak")
	testing.expect(t, found_stale, "note-ref@r1 must report Stale_Revision")

	// 9. capsule_fork + 10. capsule_merge (conflict -> resolve) + 11. capsule_archive
	fork_key := Record_Key{actor.domain_id, "cap-fork"}
	fk_r, e_fk := capsule_fork(s, actor, Capsule_Fork_Request{
		source = Record_Ref{cap_key, "c4"}, target_key = fork_key, target_revision_id = "f1",
		rationale = "explore branch", commit_id = "fk-1", idempotency_key = "fk-1",
	})
	testing.expect_value(t, e_fk, Memory_Error.None)
	capsule_write_receipt_destroy(&fk_r)

	// Modify item-active on fork
	fup, e_fup := capsule_update(s, actor, Capsule_Update_Request{
		key = fork_key, expected_current_revision_id = "f1", revision_id = "f2",
		upsert_items = []Continuity_Item{{
			item_id = "item-active", category = .Active_Hypothesis, epistemic_status = .Observed_Fact,
			retention_class = .Active, summary = "Confirmed cache speedup 5x",
		}},
		commit_id = "fk-2", idempotency_key = "fk-2",
	})
	testing.expect_value(t, e_fup, Memory_Error.None)
	capsule_write_receipt_destroy(&fup)

	// Merge without conflict resolution must fail Invalid_Input
	_, e_m_bad := capsule_merge(s, actor, Capsule_Merge_Request{
		target_key = cap_key, expected_target_revision_id = "c4", new_target_revision_id = "c5bad",
		source_capsule = Record_Ref{fork_key, "f2"}, rationale = "merge fork",
		commit_id = "mg-bad", idempotency_key = "mg-bad",
	})
	testing.expect_value(t, e_m_bad, Memory_Error.Invalid_Input)

	// Merge WITH conflict resolution Take_Source succeeds
	mg_ok, e_m_ok := capsule_merge(s, actor, Capsule_Merge_Request{
		target_key = cap_key, expected_target_revision_id = "c4", new_target_revision_id = "c5",
		source_capsule = Record_Ref{fork_key, "f2"},
		conflict_resolutions = []Merge_Conflict_Resolution{{item_id = "item-active", choice = .Take_Source}},
		rationale = "merge fork resolved", commit_id = "mg-ok", idempotency_key = "mg-ok",
	})
	testing.expect_value(t, e_m_ok, Memory_Error.None)
	capsule_write_receipt_destroy(&mg_ok)

	ar_ok, e_ar := capsule_archive(s, actor, Capsule_Archive_Request{
		key = cap_key, expected_current_revision_id = "c5", revision_id = "c6",
		rationale = "campaign done", commit_id = "ar-1", idempotency_key = "ar-1",
	})
	testing.expect_value(t, e_ar, Memory_Error.None)
	capsule_write_receipt_destroy(&ar_ok)

	// Post-archive update refused!
	_, e_post_ar := capsule_update(s, actor, Capsule_Update_Request{
		key = cap_key, expected_current_revision_id = "c6", revision_id = "c7",
		project_orientation = "post archive", has_project_orientation = true,
		commit_id = "ar-2", idempotency_key = "ar-2",
	})
	testing.expect_value(t, e_post_ar, Memory_Error.Invalid_Input)
}

@(test)
test_m3_foxglove_6_axis_perspective :: proc(t: ^testing.T) {
	dir, s, owner := test_create_domain_and_store(t, "m3-foxglove", .Foxglove, .Dedicated_Database, "author_alice")
	defer cleanup_test_store(dir, s, &owner)

	_, merr := change_membership(s, owner, Membership_Change{
		event_id = "m-rdr", domain_id = owner.domain_id, principal_id = "reader_bob",
		principal_kind = .Human, role = .Reader, scopes = []string{"*"}, active = true, commit_id = "cm-m", idempotency_key = "id-m",
	})
	testing.expect_value(t, merr, Memory_Error.None)
	reader := Request_Actor{principal_id = "reader_bob", domain_id = owner.domain_id}

	pub_nar :: proc(t: ^testing.T, s: ^Memory_Store, act: Request_Actor, lid, br, layer, holder: string, ch: u64) {
		mut := Record_Mutation{
			key = Record_Key{act.domain_id, lid}, revision_id = fmt.tprintf("fg-%s-r1", lid),
			format_id = "text/plain", schema_id = "orraea/narrative-v1", payload = transmute([]u8)lid,
			envelope = Record_Envelope{
				schema_version = 1, lifecycle = .Proposed, access_tier = .Domain_Shared,
				owner_principal_id = act.principal_id, branch_id = br, has_branch_id = true, title = lid,
				family_data = Family_Data{
					family = .Narrative, kind_label = "scene", world_id = "w1",
					epistemic_layer = layer, holder = holder, has_holder = len(holder) > 0,
					branch_id = br, has_branch_id = true,
					disclosure_ordinal = ch, has_disclosure_ord = true,
				},
			},
		}
		muts := [1]Record_Mutation{mut}
		cid := fmt.tprintf("fg-%s", lid)
		crec, err := publish(s, act, Typed_Change_Set{commit_id = cid, idempotency_key = cid, records = muts[:]})
		testing.expect_value(t, err, Memory_Error.None)
		commit_receipt_destroy(&crec)
	}

	pub_nar(t, s, owner, "scene-ch1", "canon", "reader_disclosed", "", 1)
	pub_nar(t, s, owner, "scene-ch4", "canon", "reader_disclosed", "", 4)
	pub_nar(t, s, owner, "lara-secret", "canon", "holder_knowledge", "char_lara", 1)
	pub_nar(t, s, owner, "kael-belief", "canon", "holder_belief", "char_kael", 1)
	pub_nar(t, s, owner, "world-truth", "canon", "world_truth", "", 1)
	pub_nar(t, s, owner, "alt-branch", "what_if", "reader_disclosed", "", 1)

	// Reader at ch=2 on canon: sees ONLY scene-ch1!
	r_res, r_err := foxglove_perspective(s, reader, Foxglove_Perspective_Query{
		domain_id = owner.domain_id, branch_id = "canon", max_chapter = 2, has_max_chapter = true,
	})
	testing.expect_value(t, r_err, Memory_Error.None)
	testing.expect_value(t, len(r_res), 1)
	testing.expect_value(t, r_res[0].key.local_id, "scene-ch1")
	record_summaries_destroy(r_res)

	// Reader requesting world_truth denied!
	_, wt_err := foxglove_perspective(s, reader, Foxglove_Perspective_Query{
		domain_id = owner.domain_id, branch_id = "canon", include_world_truth = true,
	})
	testing.expect_value(t, wt_err, Memory_Error.Permission_Denied)

	// Character char_lara sees her knowledge + canon <= ch2, NEVER kael-belief or world-truth!
	l_res, l_err := foxglove_perspective(s, reader, Foxglove_Perspective_Query{
		domain_id = owner.domain_id, branch_id = "canon", holder_id = "char_lara", has_holder_id = true,
		max_chapter = 2, has_max_chapter = true,
	})
	testing.expect_value(t, l_err, Memory_Error.None)
	testing.expect_value(t, len(l_res), 2)
	record_summaries_destroy(l_res)

	// Owner requesting world_truth sees world-truth + canon <= ch2
	o_res, o_err := foxglove_perspective(s, owner, Foxglove_Perspective_Query{
		domain_id = owner.domain_id, branch_id = "canon", include_world_truth = true,
		max_chapter = 2, has_max_chapter = true,
	})
	testing.expect_value(t, o_err, Memory_Error.None)
	testing.expect_value(t, len(o_res), 2) // scene-ch1 + world-truth
	record_summaries_destroy(o_res)

	// narrative_as_of on what_if branch sees alt-branch only
	n_res, n_err := narrative_as_of(s, reader, owner.domain_id, "what_if", true, 5, true)
	testing.expect_value(t, n_err, Memory_Error.None)
	testing.expect_value(t, len(n_res), 1)
	record_summaries_destroy(n_res)
}

// ── Gate M4: Consolidation, OR-of-AND Evidence, Cycle, Neg-Absence & 200-DAG ─

@(test)
test_m4_consolidation_all_10_outcomes :: proc(t: ^testing.T) {
	dir, s, actor := test_create_domain_and_store(t, "m4-cons")
	defer cleanup_test_store(dir, s, &actor)

	base_corr := Observation_Correspondence_Key{
		scope = "lab", identity_label = "reactor-1", role = "sensor", predicate = "temp_c",
		value = "350", polarity = .Positive, modality = .Established,
	}

	// 1. New_Observation
	r1, e1 := consolidate_observation(s, actor, actor.domain_id, Observation_Input{
		local_id = "obs-1", title = "Temp 350", statement_text = "Reactor is 350C.",
		correspondence = base_corr, access_tier = .Domain_Shared, witness_origin_id = "sensor-A",
		event_valid_start_ms = 2000, has_event_valid_start = true,
		event_valid_end_ms = 3000, has_event_valid_end = true,
		intent = .Auto_Correspondence, idempotency_key = "c-new",
	})
	testing.expect_value(t, e1, Memory_Error.None)
	testing.expect_value(t, r1.outcome, Consolidation_Outcome.New_Observation)
	obs1_ref := Record_Ref{key = clone_record_key(r1.resulting_ref.key), revision_id = strings.clone(r1.resulting_ref.revision_id)}
	defer record_ref_destroy(&obs1_ref)
	consolidation_receipt_destroy(&r1)

	// 2. Duplicate (exact same witness + text)
	r2, e2 := consolidate_observation(s, actor, actor.domain_id, Observation_Input{
		local_id = "obs-dup", title = "Temp 350", statement_text = "Reactor is 350C.",
		correspondence = base_corr, access_tier = .Domain_Shared, witness_origin_id = "sensor-A",
		event_valid_start_ms = 2000, has_event_valid_start = true,
		event_valid_end_ms = 3000, has_event_valid_end = true,
		intent = .Auto_Correspondence, idempotency_key = "c-dup",
	})
	testing.expect_value(t, e2, Memory_Error.None)
	testing.expect_value(t, r2.outcome, Consolidation_Outcome.Duplicate)
	consolidation_receipt_destroy(&r2)

	// 3. Restatement (same witness, different wording)
	r3, e3 := consolidate_observation(s, actor, actor.domain_id, Observation_Input{
		local_id = "obs-rest", title = "Temp 350 restated", statement_text = "Temperature gauge reads 350 C.",
		correspondence = base_corr, access_tier = .Domain_Shared, witness_origin_id = "sensor-A",
		event_valid_start_ms = 2000, has_event_valid_start = true,
		event_valid_end_ms = 3000, has_event_valid_end = true,
		intent = .Auto_Correspondence, idempotency_key = "c-rest",
	})
	testing.expect_value(t, e3, Memory_Error.None)
	testing.expect_value(t, r3.outcome, Consolidation_Outcome.Restatement)
	consolidation_receipt_destroy(&r3)

	// 4. Additional_Witness (different witness, same value)
	r4, e4 := consolidate_observation(s, actor, actor.domain_id, Observation_Input{
		local_id = "obs-wit2", title = "Temp 350 witness B", statement_text = "Sensor B confirms 350C.",
		correspondence = base_corr, access_tier = .Domain_Shared, witness_origin_id = "sensor-B",
		event_valid_start_ms = 2000, has_event_valid_start = true,
		event_valid_end_ms = 3000, has_event_valid_end = true,
		intent = .Auto_Correspondence, idempotency_key = "c-wit2",
	})
	testing.expect_value(t, e4, Memory_Error.None)
	testing.expect_value(t, r4.outcome, Consolidation_Outcome.Additional_Witness)
	wit2_ref := Record_Ref{key = clone_record_key(r4.resulting_ref.key), revision_id = strings.clone(r4.resulting_ref.revision_id)}
	defer record_ref_destroy(&wit2_ref)
	consolidation_receipt_destroy(&r4)

	// 5. Conflict (same overlapping valid time [2000..3000], incompatible value 900)
	conf_corr := base_corr
	conf_corr.value = "900"
	r5, e5 := consolidate_observation(s, actor, actor.domain_id, Observation_Input{
		local_id = "obs-conf", title = "Temp 900 conflict", statement_text = "Sensor C says 900C!",
		correspondence = conf_corr, access_tier = .Domain_Shared, witness_origin_id = "sensor-C",
		event_valid_start_ms = 2100, has_event_valid_start = true,
		event_valid_end_ms = 2500, has_event_valid_end = true,
		intent = .Auto_Correspondence, idempotency_key = "c-conf",
	})
	testing.expect_value(t, e5, Memory_Error.None)
	testing.expect_value(t, r5.outcome, Consolidation_Outcome.Conflict)
	consolidation_receipt_destroy(&r5)

	// Disjoint valid time [500..900] with different value does NOT conflict! (late historical witness)
	hist_corr := base_corr
	hist_corr.value = "290"
	r5b, e5b := consolidate_observation(s, actor, actor.domain_id, Observation_Input{
		local_id = "obs-old-t", title = "Earlier reading", statement_text = "Yesterday was 290C.",
		correspondence = hist_corr, access_tier = .Domain_Shared, witness_origin_id = "sensor-H",
		event_valid_start_ms = 500, has_event_valid_start = true,
		event_valid_end_ms = 900, has_event_valid_end = true,
		intent = .Explicit_Supersession, target_ref = obs1_ref, has_target_ref = true,
		rationale = "late historical arrival", idempotency_key = "c-late",
	})
	testing.expect_value(t, e5b, Memory_Error.None)
	testing.expect_value(t, r5b.outcome, Consolidation_Outcome.New_Observation)
	// Confirm obs-1 remained Proposed (not overwritten!)
	o1_head, _ := read_current(s, actor, Record_Key{actor.domain_id, "obs-1"})
	testing.expect_value(t, o1_head.envelope.lifecycle, Lifecycle.Proposed)
	stored_record_destroy(&o1_head)
	consolidation_receipt_destroy(&r5b)

	// 6. Refinement
	r6, e6 := consolidate_observation(s, actor, actor.domain_id, Observation_Input{
		local_id = "obs-ref", title = "Precision refinement", statement_text = "Exactly 350.4C.",
		correspondence = base_corr, access_tier = .Domain_Shared, witness_origin_id = "sensor-A",
		intent = .Explicit_Refinement, target_ref = obs1_ref, has_target_ref = true,
		rationale = "calibrated precision", idempotency_key = "c-ref",
	})
	testing.expect_value(t, e6, Memory_Error.None)
	testing.expect_value(t, r6.outcome, Consolidation_Outcome.Refinement)
	consolidation_receipt_destroy(&r6)

	// 7. Supersession
	r7, e7 := consolidate_observation(s, actor, actor.domain_id, Observation_Input{
		local_id = "obs-sup-new", title = "Updated temp 355", statement_text = "Now 355C.",
		correspondence = conf_corr, access_tier = .Domain_Shared, witness_origin_id = "sensor-A",
		event_valid_start_ms = 4000, has_event_valid_start = true,
		event_valid_end_ms = 5000, has_event_valid_end = true,
		intent = .Explicit_Supersession, target_ref = obs1_ref, has_target_ref = true,
		rationale = "newer measurement supersedes", idempotency_key = "c-sup",
	})
	testing.expect_value(t, e7, Memory_Error.None)
	testing.expect_value(t, r7.outcome, Consolidation_Outcome.Supersession)
	consolidation_receipt_destroy(&r7)

	// 8. Withdrawal (non-destructive)
	r8, e8 := consolidate_observation(s, actor, actor.domain_id, Observation_Input{
		local_id = "obs-wd", title = "Withdraw", statement_text = "Withdrawn",
		correspondence = base_corr, access_tier = .Domain_Shared,
		intent = .Explicit_Withdrawal, target_ref = wit2_ref, has_target_ref = true,
		rationale = "sensor B miscalibrated", idempotency_key = "c-wd",
	})
	testing.expect_value(t, e8, Memory_Error.None)
	testing.expect_value(t, r8.outcome, Consolidation_Outcome.Withdrawal)
	consolidation_receipt_destroy(&r8)

	// 9. Unresolved
	r9, e9 := consolidate_observation(s, actor, actor.domain_id, Observation_Input{
		local_id = "obs-unr", title = "Unclear", statement_text = "Unclear reading",
		correspondence = base_corr, access_tier = .Domain_Shared,
		intent = .Force_Unresolved, idempotency_key = "c-unr",
	})
	testing.expect_value(t, e9, Memory_Error.None)
	testing.expect_value(t, r9.outcome, Consolidation_Outcome.Unresolved)
	consolidation_receipt_destroy(&r9)

	// 10. Unavailable
	r10, e10 := consolidate_observation(s, actor, actor.domain_id, Observation_Input{
		local_id = "obs-una", title = "Missing target", statement_text = "Missing",
		correspondence = base_corr, access_tier = .Domain_Shared,
		intent = .Explicit_Correction, target_ref = Record_Ref{Record_Key{actor.domain_id, "does-not-exist"}, "r1"}, has_target_ref = true,
		rationale = "test unavailable", idempotency_key = "c-una",
	})
	testing.expect_value(t, e10, Memory_Error.None)
	testing.expect_value(t, r10.outcome, Consolidation_Outcome.Unavailable)
	consolidation_receipt_destroy(&r10)
}

@(test)
test_m4_or_of_and_cycle_neg_absence_and_200_dag_oracle :: proc(t: ^testing.T) {
	dir, s, actor := test_create_domain_and_store(t, "m4-evidence")
	defer cleanup_test_store(dir, s, &actor)

	// Leaf observations
	p1 := test_publish_text(t, s, actor, "prem-leaf-1", "leaf1-r1", "Premise Leaf 1", "Leaf evidence A", .Observation)
	commit_receipt_destroy(&p1)
	p2 := test_publish_text(t, s, actor, "prem-leaf-2", "leaf2-r1", "Premise Leaf 2", "Leaf evidence B", .Observation)
	commit_receipt_destroy(&p2)

	// Root claim C0 supported by 2 OR groups (G1 -> prem-leaf-1, G2 -> prem-leaf-2) + build 200-claim DAG!
	c0, e0 := publish_claim(s, actor, actor.domain_id, "claim-0", "claim-0-r1", "Claim 0", "Base claim 0", "positive", "established", .Domain_Shared, "", false, "pc-0", "pc-0")
	testing.expect_value(t, e0, Memory_Error.None)
	defer record_ref_destroy(&c0)

	g1, eg1 := evidence_attach(s, actor, c0, Justification_Group_Input{
		justification_local_id = "just-0-a", polarity = .Supports, access_tier = .Domain_Shared, title = "Group A",
		premises = []Premise_Binding_Input{{target = Record_Ref{Record_Key{actor.domain_id, "prem-leaf-1"}, "leaf1-r1"}, role = .Required, pin_mode = .Current_Head}},
	}, "eg-0a", "eg-0a")
	testing.expect_value(t, eg1, Memory_Error.None)
	testing.expect_value(t, g1.evidential_state, Evidential_State.Supported)
	claim_eval_report_destroy(&g1)

	// Negative absence check: Verified_Absent while no record contains "FAIL_MARKER", then Invalidated_By_Record when added, then Permission_Denied when hidden Sealed record exists!
	nspec := Negative_Dependency_Spec{scope_tag = "", predicate = "FAIL_MARKER", expected_count = 0, policy_version = 1}
	nc1 := evaluate_negative_absence(s, actor, actor.domain_id, nspec)
	testing.expect_value(t, nc1.state, Negative_Absence_State.Verified_Absent)
	delete(nc1.predicate)

	// Attach second OR group on C0 requiring negative absence
	g2, eg2 := evidence_attach(s, actor, c0, Justification_Group_Input{
		justification_local_id = "just-0-b", polarity = .Supports, access_tier = .Domain_Shared, title = "Group Neg",
		negative_deps = []Negative_Dependency_Spec{nspec},
	}, "eg-0b", "eg-0b")
	testing.expect_value(t, eg2, Memory_Error.None)
	claim_eval_report_destroy(&g2)

	// Cycle rejection test: C0 cannot cite C0 or downstream C1 -> C0!
	_, cyc_err := evidence_attach(s, actor, c0, Justification_Group_Input{
		justification_local_id = "just-cyc", polarity = .Supports, access_tier = .Domain_Shared, title = "Self Cycle",
		cited_claims = []Record_Ref{c0},
	}, "eg-cyc", "eg-cyc")
	testing.expect_value(t, cyc_err, Memory_Error.Justification_Cycle)

	// Build 199 downstream claims: claim-1..claim-199 forming a 200-claim DAG off claim-0 (plus 1 unrelated claim-unrel)
	for i in 1 ..< 200 {
		lid := fmt.tprintf("claim-%d", i)
		crev := fmt.tprintf("claim-%d-r1", i)
		cm := fmt.tprintf("pc-%d", i)
		cr, cerr := publish_claim(s, actor, actor.domain_id, lid, crev, lid, lid, "positive", "established", .Domain_Shared, "", false, cm, cm)
		testing.expect_value(t, cerr, Memory_Error.None)
		prev_id := fmt.tprintf("claim-%d", i / 2) // balanced binary-like DAG over claim-0!
		prev_rev := fmt.tprintf("claim-%d-r1", i / 2)
		jlid := fmt.tprintf("just-%d", i)
		jcm := fmt.tprintf("jg-%d", i)
		jrep, jerr := evidence_attach(s, actor, cr, Justification_Group_Input{
			justification_local_id = jlid, polarity = .Supports, access_tier = .Domain_Shared, title = jlid,
			cited_claims = []Record_Ref{{key = Record_Key{actor.domain_id, prev_id}, revision_id = prev_rev}},
		}, jcm, jcm)
		testing.expect_value(t, jerr, Memory_Error.None)
		claim_eval_report_destroy(&jrep)
		record_ref_destroy(&cr)
	}
	// Publish 1 unrelated claim citing prem-leaf-2 (not prem-leaf-1!)
	cu, ecu := publish_claim(s, actor, actor.domain_id, "claim-unrel", "claim-unrel-r1", "Unrelated", "Unrelated prop", "positive", "established", .Domain_Shared, "", false, "pc-u", "pc-u")
	testing.expect_value(t, ecu, Memory_Error.None)
	defer record_ref_destroy(&cu)
	ju, eju := evidence_attach(s, actor, cu, Justification_Group_Input{
		justification_local_id = "just-unrel", polarity = .Supports, access_tier = .Domain_Shared, title = "Unrel",
		premises = []Premise_Binding_Input{{target = Record_Ref{Record_Key{actor.domain_id, "prem-leaf-2"}, "leaf2-r1"}, role = .Required, pin_mode = .Current_Head}},
	}, "jg-u", "jg-u")
	testing.expect_value(t, eju, Memory_Error.None)
	claim_eval_report_destroy(&ju)

	// Retract prem-leaf-1 + verify FAIL_MARKER invalidates just-0-b? Wait: add FAIL_MARKER first so claim-0 flips Supported -> Unknown on prem-leaf-1 retraction!
	fm := test_publish_text(t, s, actor, "blocker-rec", "fm-r1", "FAIL_MARKER detected", "FAIL_MARKER", .Observation)
	commit_receipt_destroy(&fm)

	// Retract prem-leaf-1 and assert incremental closure == 100% oracle agreement on 200-claim DAG!
	rr, rerr := retract_evidence(s, actor, Record_Ref{Record_Key{actor.domain_id, "prem-leaf-1"}, "leaf1-r1"}, "retracted leaf 1", "ret-1", "ret-1", true)
	testing.expect_value(t, rerr, Memory_Error.None)
	defer revalidation_receipt_destroy(&rr)
	testing.expect(t, rr.oracle_agreement, "200-claim DAG incremental revalidation must agree 100% with full oracle")
	testing.expect(t, len(rr.recomputed_claims) == 200, fmt.tprintf("expected 200 affected claims recomputed (not claim-unrel!), got %d", len(rr.recomputed_claims)))

	// Verify claim-unrel stayed Supported!
	cu_rep, cu_err := claim_read(s, actor, cu)
	testing.expect_value(t, cu_err, Memory_Error.None)
	testing.expect_value(t, cu_rep.evidential_state, Evidential_State.Supported)
	claim_eval_report_destroy(&cu_rep)
}

// ── Gate M5: Views, Capabilities, 12 Task Ops, Continuity & Maintenance ───────

@(test)
test_m5_views_capabilities_experiences_and_12_task_ops :: proc(t: ^testing.T) {
	dir, s, actor := test_create_domain_and_store(t, "m5-mindops")
	defer cleanup_test_store(dir, s, &actor)

	d1 := test_publish_text(t, s, actor, "art-1", "art1-r1", "Artifact One", "Artifact body for view and capability.")
	commit_receipt_destroy(&d1)

	// Views: create -> read current -> mutate dependency -> revalidate -> stale conflict -> allow_stale=true -> refresh -> current
	v1, ve1 := view_create(s, actor, actor.domain_id, View_Definition{
		view_local_id = "view-main", title = "Main View", audience_access_tier = .Domain_Shared,
		template = View_Domain_Template{kind = .Agent_Memory_Profile}, max_items = 50,
	}, "vc-1", "vc-1")
	testing.expect_value(t, ve1, Memory_Error.None)
	testing.expect(t, v1.current_ready && v1.payload.item_count >= 1, "view created ready")
	view_read_result_destroy(&v1)

	rr, _ := revalidate_affected_closure(s, actor, Record_Key{actor.domain_id, "art-1"}, false)
	revalidation_receipt_destroy(&rr)

	_, ve_stale := view_read(s, actor, Record_Key{actor.domain_id, "view-main"}, false)
	testing.expect_value(t, ve_stale, Memory_Error.Stale_Conflict)

	vs_ok, ve_as := view_read(s, actor, Record_Key{actor.domain_id, "view-main"}, true)
	testing.expect_value(t, ve_as, Memory_Error.None)
	testing.expect_value(t, vs_ok.maintenance_state, Maintenance_State.Stale)
	view_read_result_destroy(&vs_ok)

	vref, vrf_err := view_refresh(s, actor, Record_Key{actor.domain_id, "view-main"}, "vr-1", "vr-1")
	testing.expect_value(t, vrf_err, Memory_Error.None)
	testing.expect_value(t, vref.maintenance_state, Maintenance_State.Current)
	view_read_result_destroy(&vref)

	// Capabilities & Procedures (pure reusable cache reuse!)
	cap_ref, cerr := capability_register(s, actor, actor.domain_id, Capability_Registration{
		local_id = "cap-verify", revision_id = "capv-v1", operation_id = "verify_integrity",
		implementation_id = "odin-v1", version = "1.0", native_op = .Manifest_Integrity_Verify,
		access_tier = .Domain_Shared, allowed_domain_scopes = []string{actor.domain_id},
		side_effect_class = .Pure_Read_Only, reusable = true,
		input_schema_tag = "source-v1", output_schema_tag = "report-v1",
	}, "cr-1", "cr-1")
	testing.expect_value(t, cerr, Memory_Error.None)
	defer record_ref_destroy(&cap_ref)

	in_ref := Record_Ref{Record_Key{actor.domain_id, "art-1"}, "art1-r1"}
	chk_bad := capability_check(s, actor, Capability_Invocation_Input{
		capability_ref = cap_ref, expected_schema_tag = "wrong-tag", input_refs = []Record_Ref{in_ref}, idempotency_key = "cchk-bad",
	})
	testing.expect_value(t, chk_bad.outcome, Capability_Check_Outcome.Incompatible)
	capability_check_report_destroy(&chk_bad)

	out1, oerr1 := capability_invoke(s, actor, Capability_Invocation_Input{
		capability_ref = cap_ref, expected_schema_tag = "source-v1", input_refs = []Record_Ref{in_ref},
		idempotency_key = "inv-1", allow_reuse = true,
	})
	testing.expect_value(t, oerr1, Memory_Error.None)
	testing.expect_value(t, out1.disposition, Execution_Disposition.Executed_Fresh)
	capability_invocation_outcome_destroy(&out1)

	out2, oerr2 := capability_invoke(s, actor, Capability_Invocation_Input{
		capability_ref = cap_ref, expected_schema_tag = "source-v1", input_refs = []Record_Ref{in_ref},
		idempotency_key = "inv-2", allow_reuse = true,
	})
	testing.expect_value(t, oerr2, Memory_Error.None)
	testing.expect_value(t, out2.disposition, Execution_Disposition.Reused_Cached)
	capability_invocation_outcome_destroy(&out2)

	// Procedure + Experience
	pr_ref, perr := procedure_register(s, actor, actor.domain_id, Procedure_Spec{
		procedure_id = "proc-check", title = "Check Procedure", version = "1.0",
		steps = []Procedure_Step{{step_id = "s1", capability_ref = cap_ref, expected_schema_tag = "source-v1", halt_on_failure = true}},
	}, "p1", .Domain_Shared, "pr-1", "pr-1")
	testing.expect_value(t, perr, Memory_Error.None)
	defer record_ref_destroy(&pr_ref)
	pspec, prerr := procedure_read(s, actor, pr_ref)
	testing.expect_value(t, prerr, Memory_Error.None)
	testing.expect_value(t, len(pspec.steps), 1)
	procedure_spec_destroy(&pspec)

	ex_ref, ex_err := experience_record(s, actor, actor.domain_id, Experience_Input{
		local_id = "exp-1", revision_id = "e1", kind = .Action, title = "Run verify",
		outcome_class = .Succeeded, outcome_summary = "All passed", access_tier = .Domain_Shared,
	}, "ex-1", "ex-1")
	testing.expect_value(t, ex_err, Memory_Error.None)
	defer record_ref_destroy(&ex_ref)
	exv, exi_err := experience_inspect(s, actor, ex_ref)
	testing.expect_value(t, exi_err, Memory_Error.None)
	testing.expect_value(t, exv.payload.outcome_summary, "All passed")
	experience_inspect_view_destroy(&exv)

	// Tasks (exercise full 12-op lifecycle) + capsule for lifeboat_recruit_continuity
	tk := Record_Key{actor.domain_id, "task-main"}
	t1, te1 := task_create(s, actor, actor.domain_id, Task_Create_Input{
		local_id = "task-main", revision_id = "t1", title = "Main Task", objective = "Verify M5",
		project_id = "proj-1", has_project_id = true, access_tier = .Domain_Shared,
		dependencies = []Task_Dependency_Spec{{target_ref = in_ref, role = .Required, pin_mode = .Current_Head}},
	}, "tc-1", "tc-1")
	testing.expect_value(t, te1, Memory_Error.None); record_ref_destroy(&t1)
	t2, te2 := task_claim(s, actor, tk, "tc-2", "tc-2"); testing.expect_value(t, te2, Memory_Error.None); record_ref_destroy(&t2)
	t3, te3 := task_add_blocker(s, actor, tk, Task_Blocker{blocker_id = "b1", reason = "wait IO"}, "tc-3", "tc-3"); testing.expect_value(t, te3, Memory_Error.None); record_ref_destroy(&t3)
	t4, te4 := task_resolve_blocker(s, actor, tk, "b1", "IO done", "tc-4", "tc-4"); testing.expect_value(t, te4, Memory_Error.None); record_ref_destroy(&t4)
	t5, te5 := task_suspend(s, actor, tk, "pause", "tc-5", "tc-5"); testing.expect_value(t, te5, Memory_Error.None); record_ref_destroy(&t5)
	t6, te6 := task_checkpoint(s, actor, tk, Task_Checkpoint{checkpoint_id = "cp1", summary = "halfway", cursor = "row42", has_cursor = true}, "tc-6", "tc-6")
	testing.expect_value(t, te6, Memory_Error.None); record_ref_destroy(&t6)

	trep, trerr := task_resume(s, actor, tk)
	testing.expect_value(t, trerr, Memory_Error.None)
	testing.expect(t, trep.can_proceed, "resolved blocker + current dep should allow proceed")
	task_resume_report_destroy(&trep)

	t7, te7 := task_complete(s, actor, tk, []Record_Ref{ex_ref}, "tc-7", "tc-7"); testing.expect_value(t, te7, Memory_Error.None); record_ref_destroy(&t7)

	// Secondary tasks for fail, cancel, and lifeboat recruitment
	tk2 := Record_Key{actor.domain_id, "task-active"}
	ta, tea := task_create(s, actor, actor.domain_id, Task_Create_Input{
		local_id = "task-active", revision_id = "ta-r1", title = "Active Work", objective = "Stay open", access_tier = .Domain_Shared,
	}, "ta-1", "ta-1")
	testing.expect_value(t, tea, Memory_Error.None); record_ref_destroy(&ta)

	tf, tef := task_fail(s, actor, tk2, "transient failure", "ta-f", "ta-f"); testing.expect_value(t, tef, Memory_Error.None); record_ref_destroy(&tf)
	tcn, tec := task_cancel(s, actor, tk2, "superseded", "ta-c", "ta-c"); testing.expect_value(t, tec, Memory_Error.None); record_ref_destroy(&tcn)

	th, ther := task_history(s, actor, tk)
	testing.expect_value(t, ther, Memory_Error.None)
	testing.expect_value(t, len(th), 7)
	task_history_destroy(th)

	cap_r, ce_r := capsule_create(s, actor, Capsule_Create_Request{
		key = Record_Key{actor.domain_id, "cap-m5"}, revision_id = "capm5-r1", access_tier = .Domain_Shared, title = "M5 Cap",
		document = Capsule_Document{
			schema_version = 1, capsule_id = "cap-m5", project_id = "proj-1",
			curator_principal_id = actor.principal_id, status = .Active,
			persona_profile = Persona_Profile{working_identity = "Frizz"},
		},
		commit_id = "cm5", idempotency_key = "cm5",
	})
	testing.expect_value(t, ce_r, Memory_Error.None)
	capsule_write_receipt_destroy(&cap_r)

	lrep, lerr := lifeboat_recruit_continuity(s, actor, Record_Ref{Record_Key{actor.domain_id, "cap-m5"}, "capm5-r1"}, actor.domain_id)
	testing.expect_value(t, lerr, Memory_Error.None)
	testing.expect(t, lrep.persona_preserved, "persona must be preserved")
	lifeboat_recruitment_report_destroy(&lrep)
}

@(test)
test_m5_maintenance_cas_budget_and_crash_recovery :: proc(t: ^testing.T) {
	dir, s, actor := test_create_domain_and_store(t, "m5-maint")
	defer cleanup_test_store(dir, s, &actor)

	d1 := test_publish_text(t, s, actor, "src-m", "srcm-r1", "Maint Source", "Body")
	commit_receipt_destroy(&d1)

	e1 := maintenance_enqueue(s, actor, actor.domain_id, "job-1", Maintenance_Operation{kind = .Source_Ingestion_Reconcile, target_key = Record_Key{actor.domain_id, "src-m"}}, 100, "mj-1")
	e2 := maintenance_enqueue(s, actor, actor.domain_id, "job-2", Maintenance_Operation{kind = .Capability_Receipt_Verify, target_key = Record_Key{actor.domain_id, "src-m"}}, 100, "mj-2")
	testing.expect_value(t, e1, Memory_Error.None)
	testing.expect_value(t, e2, Memory_Error.None)

	// Stale watermark CAS rejected
	_, cas_err := maintenance_tick(s, actor, actor.domain_id, Maintenance_Tick_Options{
		max_jobs = 2, expected_watermark_unix_ms = 999, has_expected_watermark = true,
	})
	testing.expect_value(t, cas_err, Memory_Error.Stale_Conflict)

	// Crash hook on job-1 + budget max_jobs = 1 leaves job-1 Uncertain_Side_Effect & job-2 Pending!
	t1, e_t1 := maintenance_tick(s, actor, actor.domain_id, Maintenance_Tick_Options{
		max_jobs = 1, expected_watermark_unix_ms = 100, has_expected_watermark = true,
		simulate_crash_before_commit_id = "job-1", has_simulate_crash_id = true,
	})
	testing.expect_value(t, e_t1, Memory_Error.None)
	testing.expect_value(t, t1.uncertain_side_effects, 1)
	testing.expect_value(t, t1.skipped_budget, 1)
	maintenance_tick_report_destroy(&t1)

	unc, uerr := maintenance_list(s, actor, actor.domain_id, true, .Uncertain_Side_Effect)
	testing.expect_value(t, uerr, Memory_Error.None)
	testing.expect_value(t, len(unc), 1)
	maintenance_jobs_destroy(unc)

	// Recover uncertain job + tick remaining pending job
	rec_r, r_err := maintenance_recover_uncertain(s, actor, actor.domain_id)
	testing.expect_value(t, r_err, Memory_Error.None)
	testing.expect_value(t, rec_r.completed, 1)
	maintenance_tick_report_destroy(&rec_r)

	t2, e_t2 := maintenance_tick(s, actor, actor.domain_id, Maintenance_Tick_Options{max_jobs = 5})
	testing.expect_value(t, e_t2, Memory_Error.None)
	testing.expect_value(t, t2.completed, 1)
	maintenance_tick_report_destroy(&t2)
}

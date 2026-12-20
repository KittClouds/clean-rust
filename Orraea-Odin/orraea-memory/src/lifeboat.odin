package orraea_memory

import "core:c"
import "core:fmt"
import "core:strings"
import kv "../../kitsune-vault/src"

// ── Lifeboats / Continuity Capsule Helpers ────────────────────────────────────

@(private)
clone_record_key :: proc(k: Record_Key, allocator := context.allocator) -> Record_Key {
	return Record_Key{
		domain_id = strings.clone(k.domain_id, allocator),
		local_id  = strings.clone(k.local_id, allocator),
	}
}

@(private)
clone_record_ref :: proc(r: Record_Ref, allocator := context.allocator) -> Record_Ref {
	return Record_Ref{
		key         = clone_record_key(r.key, allocator),
		revision_id = strings.clone(r.revision_id, allocator),
	}
}

@(private)
clone_str_slice :: proc(src: []string, allocator := context.allocator) -> []string {
	if len(src) == 0 do return nil
	out := make([]string, len(src), allocator)
	for s, i in src do out[i] = strings.clone(s, allocator)
	return out
}

@(private)
clone_ref_slice :: proc(src: []Record_Ref, allocator := context.allocator) -> []Record_Ref {
	if len(src) == 0 do return nil
	out := make([]Record_Ref, len(src), allocator)
	for r, i in src do out[i] = clone_record_ref(r, allocator)
	return out
}

@(private)
clone_persona_profile :: proc(p: Persona_Profile, allocator := context.allocator) -> Persona_Profile {
	return Persona_Profile{
		communication_style       = strings.clone(p.communication_style, allocator),
		intellectual_dispositions = clone_str_slice(p.intellectual_dispositions, allocator),
		agent_role                = strings.clone(p.agent_role, allocator),
		responsibilities          = clone_str_slice(p.responsibilities, allocator),
		working_identity          = strings.clone(p.working_identity, allocator),
	}
}

@(private)
persona_profile_destroy :: proc(p: ^Persona_Profile, allocator := context.allocator) {
	if p == nil do return
	delete(p.communication_style, allocator)
	str_slice_destroy(p.intellectual_dispositions, allocator)
	delete(p.agent_role, allocator)
	str_slice_destroy(p.responsibilities, allocator)
	delete(p.working_identity, allocator)
	p^ = {}
}

@(private)
clone_execution_state :: proc(e: Execution_State, allocator := context.allocator) -> Execution_State {
	return Execution_State{
		current_focus         = strings.clone(e.current_focus, allocator),
		active_branch         = strings.clone(e.active_branch, allocator),
		has_active_branch     = e.has_active_branch,
		open_questions        = clone_str_slice(e.open_questions, allocator),
		next_actions          = clone_str_slice(e.next_actions, allocator),
		latest_checkpoint_id  = strings.clone(e.latest_checkpoint_id, allocator),
		has_latest_checkpoint = e.has_latest_checkpoint,
	}
}

@(private)
execution_state_destroy :: proc(e: ^Execution_State, allocator := context.allocator) {
	if e == nil do return
	delete(e.current_focus, allocator)
	delete(e.active_branch, allocator)
	str_slice_destroy(e.open_questions, allocator)
	str_slice_destroy(e.next_actions, allocator)
	delete(e.latest_checkpoint_id, allocator)
	e^ = {}
}

@(private)
clone_capsule_session :: proc(cs: Capsule_Session, allocator := context.allocator) -> Capsule_Session {
	return Capsule_Session{
		session_id         = strings.clone(cs.session_id, allocator),
		principal_id       = strings.clone(cs.principal_id, allocator),
		conversation_label = strings.clone(cs.conversation_label, allocator),
		state              = cs.state,
	}
}

@(private)
clone_lineage_ref :: proc(l: Capsule_Lineage_Ref, allocator := context.allocator) -> Capsule_Lineage_Ref {
	return Capsule_Lineage_Ref{
		capsule       = clone_record_ref(l.capsule, allocator),
		relation_kind = strings.clone(l.relation_kind, allocator),
		rationale     = strings.clone(l.rationale, allocator),
	}
}

@(private)
clone_continuity_item :: proc(it: Continuity_Item, allocator := context.allocator) -> Continuity_Item {
	return Continuity_Item{
		item_id                  = strings.clone(it.item_id, allocator),
		category                 = it.category,
		epistemic_status         = it.epistemic_status,
		retention_class          = it.retention_class,
		summary                  = strings.clone(it.summary, allocator),
		detail                   = strings.clone(it.detail, allocator),
		has_detail               = it.has_detail,
		rationale                = strings.clone(it.rationale, allocator),
		has_rationale            = it.has_rationale,
		protected                = it.protected,
		retired                  = it.retired,
		retirement_rationale     = strings.clone(it.retirement_rationale, allocator),
		has_retirement_rationale = it.has_retirement_rationale,
		inherited_from           = clone_record_ref(it.inherited_from, allocator),
		has_inherited_from       = it.has_inherited_from,
		references               = clone_ref_slice(it.references, allocator),
		external_reference_ids   = clone_str_slice(it.external_reference_ids, allocator),
		supersedes_item_id       = strings.clone(it.supersedes_item_id, allocator),
		has_supersedes_item_id   = it.has_supersedes_item_id,
	}
}

@(private)
continuity_item_destroy :: proc(it: ^Continuity_Item, allocator := context.allocator) {
	if it == nil do return
	delete(it.item_id, allocator)
	delete(it.summary, allocator)
	delete(it.detail, allocator)
	delete(it.rationale, allocator)
	delete(it.retirement_rationale, allocator)
	record_ref_destroy(&it.inherited_from, allocator)
	ref_slice_destroy(it.references, allocator)
	str_slice_destroy(it.external_reference_ids, allocator)
	delete(it.supersedes_item_id, allocator)
	it^ = {}
}

@(private)
clone_checkpoint :: proc(cp: Capsule_Checkpoint_Record, allocator := context.allocator) -> Capsule_Checkpoint_Record {
	return Capsule_Checkpoint_Record{
		checkpoint_id      = strings.clone(cp.checkpoint_id, allocator),
		revision_id        = strings.clone(cp.revision_id, allocator),
		commit_id          = strings.clone(cp.commit_id, allocator),
		label              = strings.clone(cp.label, allocator),
		summary            = strings.clone(cp.summary, allocator),
		session_id         = strings.clone(cp.session_id, allocator),
		has_session_id     = cp.has_session_id,
		unsaved_state_note = strings.clone(cp.unsaved_state_note, allocator),
		has_unsaved_note   = cp.has_unsaved_note,
	}
}

@(private)
checkpoint_destroy :: proc(cp: ^Capsule_Checkpoint_Record, allocator := context.allocator) {
	if cp == nil do return
	delete(cp.checkpoint_id, allocator)
	delete(cp.revision_id, allocator)
	delete(cp.commit_id, allocator)
	delete(cp.label, allocator)
	delete(cp.summary, allocator)
	delete(cp.session_id, allocator)
	delete(cp.unsaved_state_note, allocator)
	cp^ = {}
}

@(private)
clone_capsule_document :: proc(doc: Capsule_Document, allocator := context.allocator) -> Capsule_Document {
	sessions: []Capsule_Session
	if len(doc.attached_sessions) > 0 {
		sessions = make([]Capsule_Session, len(doc.attached_sessions), allocator)
		for cs, i in doc.attached_sessions do sessions[i] = clone_capsule_session(cs, allocator)
	}
	merged: []Capsule_Lineage_Ref
	if len(doc.merged_from) > 0 {
		merged = make([]Capsule_Lineage_Ref, len(doc.merged_from), allocator)
		for mr, i in doc.merged_from do merged[i] = clone_lineage_ref(mr, allocator)
	}
	items: []Continuity_Item
	if len(doc.items) > 0 {
		items = make([]Continuity_Item, len(doc.items), allocator)
		for it, i in doc.items do items[i] = clone_continuity_item(it, allocator)
	}
	cps: []Capsule_Checkpoint_Record
	if len(doc.checkpoints) > 0 {
		cps = make([]Capsule_Checkpoint_Record, len(doc.checkpoints), allocator)
		for cp, i in doc.checkpoints do cps[i] = clone_checkpoint(cp, allocator)
	}
	return Capsule_Document{
		schema_version          = doc.schema_version if doc.schema_version != 0 else 1,
		capsule_id              = strings.clone(doc.capsule_id, allocator),
		project_id              = strings.clone(doc.project_id, allocator),
		curator_principal_id    = strings.clone(doc.curator_principal_id, allocator),
		collaborator_principals = clone_str_slice(doc.collaborator_principals, allocator),
		status                  = doc.status,
		archive_rationale       = strings.clone(doc.archive_rationale, allocator),
		has_archive_rationale   = doc.has_archive_rationale,
		persona_profile         = clone_persona_profile(doc.persona_profile, allocator),
		project_orientation     = strings.clone(doc.project_orientation, allocator),
		execution_state         = clone_execution_state(doc.execution_state, allocator),
		attached_sessions       = sessions,
		forked_from             = clone_lineage_ref(doc.forked_from, allocator),
		has_forked_from         = doc.has_forked_from,
		merged_from             = merged,
		retention_policy        = doc.retention_policy,
		items                   = items,
		checkpoints             = cps,
	}
}

@(private)
continuity_items_equal :: proc(a: Continuity_Item, b: Continuity_Item) -> bool {
	if a.item_id != b.item_id || a.category != b.category || a.epistemic_status != b.epistemic_status ||
	   a.retention_class != b.retention_class || a.summary != b.summary || a.has_detail != b.has_detail ||
	   (a.has_detail && a.detail != b.detail) || a.protected != b.protected || a.retired != b.retired {
		return false
	}
	if len(a.references) != len(b.references) do return false
	for r, i in a.references {
		br := b.references[i]
		if r.key.domain_id != br.key.domain_id || r.key.local_id != br.key.local_id || r.revision_id != br.revision_id {
			return false
		}
	}
	return true
}

@(private)
validate_capsule_doc :: proc(key: Record_Key, doc: Capsule_Document) -> Memory_Error {
	if !valid_id(key.domain_id) || !valid_id(key.local_id) do return .Invalid_Input
	if !valid_id(doc.capsule_id) || !valid_id(doc.project_id) || !valid_id(doc.curator_principal_id) {
		return .Invalid_Input
	}
	seen_items := make(map[string]struct{}, max(8, len(doc.items) * 2), context.allocator)
	defer delete(seen_items)
	for it in doc.items {
		if !valid_id(it.item_id) || len(strings.trim_space(it.summary)) == 0 do return .Invalid_Input
		if it.item_id in seen_items do return .Invalid_Input
		seen_items[it.item_id] = struct{}{}
	}
	seen_sess := make(map[string]struct{}, max(4, len(doc.attached_sessions) * 2), context.allocator)
	defer delete(seen_sess)
	for cs in doc.attached_sessions {
		if !valid_id(cs.session_id) || !valid_id(cs.principal_id) do return .Invalid_Input
		if cs.session_id in seen_sess do return .Invalid_Input
		seen_sess[cs.session_id] = struct{}{}
	}
	return .None
}

@(private)
build_capsule_mutation :: proc(
	key: Record_Key,
	expected_rev: string,
	has_expected: bool,
	new_rev: string,
	access_tier: Access_Tier,
	owner_principal: string,
	title: string,
	doc: Capsule_Document,
	payload_bytes: []u8,
	lifecycle: Lifecycle = .Working,
) -> Record_Mutation {
	return Record_Mutation{
		key                          = key,
		expected_current_revision_id = expected_rev,
		has_expected_current         = has_expected,
		revision_id                  = new_rev,
		format_id                    = CAPSULE_FORMAT_ID,
		schema_id                    = CAPSULE_SCHEMA_ID,
		payload                      = payload_bytes,
		envelope = Record_Envelope{
			schema_version     = 1,
			lifecycle          = lifecycle,
			access_tier        = access_tier,
			owner_principal_id = owner_principal,
			title              = title,
			family_data = Family_Data{
				family               = .Continuity,
				kind_label           = "chat_capsule",
				project_id           = doc.project_id,
				capsule_id           = doc.capsule_id,
				curator_principal_id = doc.curator_principal_id,
				summary              = doc.project_orientation,
			},
		},
	}
}

@(private)
authorize_capsule_collaborator :: proc(s: ^Memory_Store, actor: Request_Actor, cap: Stored_Capsule) -> Memory_Error {
	if !validate_actor(actor) || actor.domain_id != cap.key.domain_id do return .Permission_Denied
	role, err := require_role(s, actor.principal_id, cap.key.domain_id, {.Owner, .Custodian, .Editor, .Agent})
	if err != .None do return err
	if cap.access_tier == .Sealed {
		if role != .Owner && role != .Custodian do return .Permission_Denied
	} else if cap.access_tier == .Private {
		if role != .Owner && role != .Custodian && actor.principal_id != cap.document.curator_principal_id {
			is_collab := false
			for c in cap.document.collaborator_principals {
				if c == actor.principal_id {
					is_collab = true
					break
				}
			}
			if !is_collab do return .Permission_Denied
		}
	}
	return .None
}

// ── Destroy Helpers ───────────────────────────────────────────────────────────

capsule_write_receipt_destroy :: proc(r: ^Capsule_Write_Receipt, allocator := context.allocator) {
	if r == nil do return
	record_key_destroy(&r.key, allocator)
	delete(r.revision_id, allocator)
	delete(r.commit_id, allocator)
	r^ = {}
}

capsule_summaries_destroy :: proc(list: []Capsule_Summary, allocator := context.allocator) {
	for &s in list {
		record_key_destroy(&s.key, allocator)
		delete(s.revision_id, allocator)
		delete(s.project_id, allocator)
		delete(s.curator_principal_id, allocator)
		delete(s.title, allocator)
	}
	delete(list, allocator)
}

resume_package_destroy :: proc(pkg: ^Resume_Package, allocator := context.allocator) {
	if pkg == nil do return
	record_ref_destroy(&pkg.capsule, allocator)
	delete(pkg.project_id, allocator)
	delete(pkg.curator_principal_id, allocator)
	persona_profile_destroy(&pkg.persona_profile, allocator)
	delete(pkg.project_orientation, allocator)
	execution_state_destroy(&pkg.execution_state, allocator)
	checkpoint_destroy(&pkg.latest_checkpoint, allocator)
	for &cs in pkg.attached_sessions {
		delete(cs.session_id, allocator)
		delete(cs.principal_id, allocator)
		delete(cs.conversation_label, allocator)
	}
	delete(pkg.attached_sessions, allocator)
	for &iv in pkg.items {
		delete(iv.item_id, allocator)
		delete(iv.summary, allocator)
		delete(iv.detail_included, allocator)
		delete(iv.rationale, allocator)
		delete(iv.retirement_rationale, allocator)
		record_ref_destroy(&iv.inherited_from, allocator)
		for &rv in iv.references {
			record_ref_destroy(&rv.referenced, allocator)
			delete(rv.current_revision_id, allocator)
			delete(rv.title, allocator)
			delete(rv.expanded_excerpt, allocator)
		}
		delete(iv.references, allocator)
		str_slice_destroy(iv.external_reference_ids, allocator)
	}
	delete(pkg.items, allocator)
	for &om in pkg.omitted_items {
		delete(om.item_id, allocator)
		delete(om.reason, allocator)
	}
	delete(pkg.omitted_items, allocator)
	str_slice_destroy(pkg.warnings, allocator)
	delete(pkg.authority_disposition, allocator)
	pkg^ = {}
}

// ── 1. capsule_create ─────────────────────────────────────────────────────────

capsule_create :: proc(s: ^Memory_Store, actor: Request_Actor, req: Capsule_Create_Request) -> (Capsule_Write_Receipt, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, .Invalid_Input
	if !valid_id(req.revision_id) || !valid_id(req.commit_id) || !valid_id(req.idempotency_key) do return {}, .Invalid_Input
	if len(strings.trim_space(req.title)) == 0 do return {}, .Invalid_Input
	if err := validate_capsule_doc(req.key, req.document); err != .None do return {}, err

	doc := clone_capsule_document(req.document, context.allocator)
	defer capsule_document_destroy(&doc, context.allocator)
	if req.has_initial_session {
		if !valid_id(req.initial_session.session_id) || !valid_id(req.initial_session.principal_id) {
			return {}, .Invalid_Input
		}
		dup := false
		for cs in doc.attached_sessions {
			if cs.session_id == req.initial_session.session_id {
				dup = true
				break
			}
		}
		if dup do return {}, .Invalid_Input
		new_sess := make([]Capsule_Session, len(doc.attached_sessions) + 1, context.allocator)
		for cs, i in doc.attached_sessions do new_sess[i] = cs
		new_sess[len(doc.attached_sessions)] = clone_capsule_session(req.initial_session, context.allocator)
		delete(doc.attached_sessions, context.allocator)
		doc.attached_sessions = new_sess
	}

	payload := encode_capsule_document_json(doc, context.allocator)
	defer delete(payload)

	owner := req.document.curator_principal_id
	mut := build_capsule_mutation(req.key, "", false, req.revision_id, req.access_tier, owner, req.title, doc, payload)
	muts := [1]Record_Mutation{mut}
	cs := Typed_Change_Set{
		commit_id       = req.commit_id,
		idempotency_key = req.idempotency_key,
		records         = muts[:],
	}
	crec, err := publish(s, actor, cs)
	if err != .None do return {}, err
	defer commit_receipt_destroy(&crec)

	return Capsule_Write_Receipt{
		key              = clone_record_key(req.key, context.allocator),
		revision_id      = strings.clone(req.revision_id, context.allocator),
		commit_id        = strings.clone(crec.commit_id, context.allocator),
		replayed         = crec.replayed,
		item_count       = len(doc.items),
		checkpoint_count = len(doc.checkpoints),
	}, .None
}

// ── 2. capsule_read ───────────────────────────────────────────────────────────

capsule_read :: proc(s: ^Memory_Store, actor: Request_Actor, ref: Record_Ref, allocator := context.allocator) -> (Stored_Capsule, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, .Invalid_Input
	rec, err := read_record(s, actor, ref, context.allocator)
	if err != .None do return {}, err
	defer stored_record_destroy(&rec, context.allocator)

	if rec.envelope.family_data.family != .Continuity || rec.envelope.family_data.kind_label != "chat_capsule" {
		return {}, .Typed_Record_Integrity
	}

	doc, ok_dec := decode_capsule_document_json(rec.payload, allocator)
	if !ok_dec do return {}, .Typed_Record_Integrity

	return Stored_Capsule{
		key               = clone_record_key(rec.key, allocator),
		revision_id       = strings.clone(rec.revision_id, allocator),
		lifecycle         = rec.envelope.lifecycle,
		access_tier       = rec.envelope.access_tier,
		title             = strings.clone(rec.envelope.title, allocator),
		document          = doc,
		created_commit_id = strings.clone(rec.created_commit_id, allocator),
		created_unix_ms   = rec.created_unix_ms,
		payload_digest    = strings.clone(rec.payload_digest, allocator),
	}, .None
}

// ── 3. capsule_read_current ───────────────────────────────────────────────────

capsule_read_current :: proc(s: ^Memory_Store, actor: Request_Actor, key: Record_Key, allocator := context.allocator) -> (Stored_Capsule, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, .Invalid_Input
	rec, err := read_current(s, actor, key, context.allocator)
	if err != .None do return {}, err
	rev := strings.clone(rec.revision_id, context.allocator)
	stored_record_destroy(&rec, context.allocator)
	defer delete(rev)
	return capsule_read(s, actor, Record_Ref{key = key, revision_id = rev}, allocator)
}

// ── 4. capsule_list ───────────────────────────────────────────────────────────

capsule_list :: proc(s: ^Memory_Store, actor: Request_Actor, req: Capsule_List_Request, allocator := context.allocator) -> ([]Capsule_Summary, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) || !valid_id(req.domain_id) do return nil, .Invalid_Input
	if actor.domain_id != req.domain_id {
		if derr := check_cross_domain_grant(s, actor, actor.domain_id, req.domain_id, "read"); derr != .None {
			return nil, derr
		}
	}
	role, rerr := require_role(s, actor.principal_id, req.domain_id, {.Owner, .Custodian, .Editor, .Reader, .Agent})
	if rerr != .None do return nil, rerr

	lim := req.limit if req.limit > 0 else 100
	sql := strings.builder_make(0, 512, context.allocator)
	defer strings.builder_destroy(&sql)
	strings.write_string(&sql, `
		SELECT ci.resource_id, ci.revision_id, ci.project_id, ci.curator_principal_id, ci.capsule_status,
		       tr.access_tier, tr.title, ci.item_count, ci.checkpoint_count, tr.owner_principal_id
		FROM capsule_index ci
		JOIN resource r ON r.resource_id = ci.resource_id AND r.current_revision_id = ci.revision_id
		JOIN typed_record tr ON tr.resource_id = ci.resource_id AND tr.revision_id = ci.revision_id
		WHERE ci.domain_id = ?1`)
	idx := 2
	if req.has_project_id {
		fmt.sbprintf(&sql, " AND ci.project_id = ?%d", idx)
		idx += 1
	}
	if req.has_status {
		fmt.sbprintf(&sql, " AND ci.capsule_status = ?%d", idx)
		idx += 1
	}
	fmt.sbprintf(&sql, " ORDER BY ci.resource_id LIMIT ?%d;", idx)

	csql := strings.clone_to_cstring(strings.to_string(sql), context.allocator)
	defer delete(csql)
	stmt: ^kv.SQLite3_Stmt
	if kv.sqlite3_prepare_v2(s.db, csql, -1, &stmt, nil) != kv.SQLITE_OK do return nil, .Sqlite_Failure
	defer kv.sqlite3_finalize(stmt)

	b := c.int(1)
	kv.bc1_bind_text(stmt, b, req.domain_id); b += 1
	if req.has_project_id { kv.bc1_bind_text(stmt, b, req.project_id); b += 1 }
	if req.has_status     { kv.bc1_bind_text(stmt, b, capsule_status_str(req.status)); b += 1 }
	kv.sqlite3_bind_int(stmt, b, c.int(lim))

	out := make([dynamic]Capsule_Summary, 0, 16, allocator)
	for {
		rc := kv.sqlite3_step(stmt)
		if rc == kv.SQLITE_DONE do break
		if rc != kv.SQLITE_ROW {
			capsule_summaries_destroy(out[:], allocator)
			return nil, .Sqlite_Failure
		}
		tier_s := kv.bc1_col_string(stmt, 5, context.allocator)
		owner  := kv.bc1_col_string(stmt, 9, context.allocator)
		tier, _ := access_tier_parse(tier_s)
		vis := authorize_artifact_visibility(role, actor, tier, owner)
		delete(tier_s)
		delete(owner)
		if !vis do continue

		phys := kv.bc1_col_string(stmt, 0, context.allocator)
		rk, ok_rk := split_physical(phys, allocator)
		delete(phys)
		if !ok_rk do continue

		st_s := kv.bc1_col_string(stmt, 4, context.allocator)
		st, _ := capsule_status_parse(st_s)
		delete(st_s)

		append(&out, Capsule_Summary{
			key                  = rk,
			revision_id          = kv.bc1_col_string(stmt, 1, allocator),
			project_id           = kv.bc1_col_string(stmt, 2, allocator),
			curator_principal_id = kv.bc1_col_string(stmt, 3, allocator),
			status               = st,
			access_tier          = tier,
			title                = kv.bc1_col_string(stmt, 6, allocator),
			item_count           = int(kv.sqlite3_column_int64(stmt, 7)),
			checkpoint_count     = int(kv.sqlite3_column_int64(stmt, 8)),
		})
	}
	return out[:], .None
}

// ── 5. capsule_update ─────────────────────────────────────────────────────────

capsule_update :: proc(s: ^Memory_Store, actor: Request_Actor, req: Capsule_Update_Request) -> (Capsule_Write_Receipt, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, .Invalid_Input
	if !valid_id(req.expected_current_revision_id) || !valid_id(req.revision_id) || !valid_id(req.commit_id) || !valid_id(req.idempotency_key) {
		return {}, .Invalid_Input
	}
	cur, err := capsule_read_current(s, actor, req.key, context.allocator)
	if err != .None do return {}, err
	defer stored_capsule_destroy(&cur, context.allocator)

	if aerr := authorize_capsule_collaborator(s, actor, cur); aerr != .None do return {}, aerr
	if cur.revision_id != req.expected_current_revision_id do return {}, .Stale_Revision
	if cur.document.status == .Archived do return {}, .Invalid_Input

	doc := clone_capsule_document(cur.document, context.allocator)
	defer capsule_document_destroy(&doc, context.allocator)

	title := strings.clone(req.title if req.has_title else cur.title, context.allocator)
	defer delete(title)
	if len(strings.trim_space(title)) == 0 do return {}, .Invalid_Input
	tier := req.access_tier if req.has_access_tier else cur.access_tier

	if req.has_persona_profile {
		persona_profile_destroy(&doc.persona_profile, context.allocator)
		doc.persona_profile = clone_persona_profile(req.persona_profile, context.allocator)
	}
	if req.has_project_orientation {
		delete(doc.project_orientation, context.allocator)
		doc.project_orientation = strings.clone(req.project_orientation, context.allocator)
	}
	if req.has_execution_state {
		execution_state_destroy(&doc.execution_state, context.allocator)
		doc.execution_state = clone_execution_state(req.execution_state, context.allocator)
	}

	// Collaborator updates
	if len(req.add_collaborators) > 0 || len(req.remove_collaborators) > 0 {
		cl := make([dynamic]string, 0, len(doc.collaborator_principals) + len(req.add_collaborators), context.allocator)
		for p in doc.collaborator_principals {
			remove_it := false
			for rm in req.remove_collaborators {
				if p == rm { remove_it = true; break }
			}
			if !remove_it do append(&cl, p)
			else do delete(p, context.allocator)
		}
		delete(doc.collaborator_principals, context.allocator)
		for ap in req.add_collaborators {
			if !valid_id(ap) {
				str_slice_destroy(cl[:], context.allocator)
				doc.collaborator_principals = nil
				return {}, .Invalid_Input
			}
			found := false
			for existing in cl do if existing == ap { found = true; break }
			if !found do append(&cl, strings.clone(ap, context.allocator))
		}
		doc.collaborator_principals = cl[:]
	}

	// Upsert continuity items (replace by item_id or append)
	if len(req.upsert_items) > 0 {
		items := make([dynamic]Continuity_Item, 0, len(doc.items) + len(req.upsert_items), context.allocator)
		for it in doc.items do append(&items, it)
		delete(doc.items, context.allocator)
		doc.items = nil

		for ui in req.upsert_items {
			replaced := false
			for &ex in items {
				if ex.item_id == ui.item_id {
					continuity_item_destroy(&ex, context.allocator)
					ex = clone_continuity_item(ui, context.allocator)
					replaced = true
					break
				}
			}
			if !replaced do append(&items, clone_continuity_item(ui, context.allocator))
		}
		doc.items = items[:]
	}

	// Session updates
	if len(req.session_updates) > 0 {
		sess := make([dynamic]Capsule_Session, 0, len(doc.attached_sessions) + len(req.session_updates), context.allocator)
		for cs in doc.attached_sessions do append(&sess, cs)
		delete(doc.attached_sessions, context.allocator)
		doc.attached_sessions = nil

		for su in req.session_updates {
			if !valid_id(su.session_id) || !valid_id(su.principal_id) {
				for &s0 in sess {
					delete(s0.session_id, context.allocator)
					delete(s0.principal_id, context.allocator)
					delete(s0.conversation_label, context.allocator)
				}
				delete(sess)
				return {}, .Invalid_Input
			}
			replaced := false
			for &ex in sess {
				if ex.session_id == su.session_id {
					delete(ex.session_id, context.allocator)
					delete(ex.principal_id, context.allocator)
					delete(ex.conversation_label, context.allocator)
					ex = clone_capsule_session(su, context.allocator)
					replaced = true
					break
				}
			}
			if !replaced do append(&sess, clone_capsule_session(su, context.allocator))
		}
		doc.attached_sessions = sess[:]
	}

	if verr := validate_capsule_doc(req.key, doc); verr != .None do return {}, verr
	payload := encode_capsule_document_json(doc, context.allocator)
	defer delete(payload)

	mut := build_capsule_mutation(req.key, req.expected_current_revision_id, true, req.revision_id, tier, cur.document.curator_principal_id, title, doc, payload)
	muts := [1]Record_Mutation{mut}
	crec, perr := publish(s, actor, Typed_Change_Set{commit_id = req.commit_id, idempotency_key = req.idempotency_key, records = muts[:]})
	if perr != .None do return {}, perr
	defer commit_receipt_destroy(&crec)

	return Capsule_Write_Receipt{
		key              = clone_record_key(req.key, context.allocator),
		revision_id      = strings.clone(req.revision_id, context.allocator),
		commit_id        = strings.clone(crec.commit_id, context.allocator),
		replayed         = crec.replayed,
		item_count       = len(doc.items),
		checkpoint_count = len(doc.checkpoints),
	}, .None
}

// ── 6. capsule_checkpoint ─────────────────────────────────────────────────────

capsule_checkpoint :: proc(s: ^Memory_Store, actor: Request_Actor, req: Capsule_Checkpoint_Request) -> (Capsule_Write_Receipt, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, .Invalid_Input
	if !valid_id(req.expected_current_revision_id) || !valid_id(req.revision_id) || !valid_id(req.checkpoint_id) ||
	   !valid_id(req.commit_id) || !valid_id(req.idempotency_key) {
		return {}, .Invalid_Input
	}
	cur, err := capsule_read_current(s, actor, req.key, context.allocator)
	if err != .None do return {}, err
	defer stored_capsule_destroy(&cur, context.allocator)

	if aerr := authorize_capsule_collaborator(s, actor, cur); aerr != .None do return {}, aerr
	if cur.revision_id != req.expected_current_revision_id do return {}, .Stale_Revision
	if cur.document.status == .Archived do return {}, .Invalid_Input

	doc := clone_capsule_document(cur.document, context.allocator)
	defer capsule_document_destroy(&doc, context.allocator)

	if req.has_execution_state {
		execution_state_destroy(&doc.execution_state, context.allocator)
		doc.execution_state = clone_execution_state(req.execution_state, context.allocator)
	}
	delete(doc.execution_state.latest_checkpoint_id, context.allocator)
	doc.execution_state.latest_checkpoint_id = strings.clone(req.checkpoint_id, context.allocator)
	doc.execution_state.has_latest_checkpoint = true

	if req.has_session {
		if !valid_id(req.session.session_id) || !valid_id(req.session.principal_id) do return {}, .Invalid_Input
		replaced := false
		for &ex in doc.attached_sessions {
			if ex.session_id == req.session.session_id {
				delete(ex.session_id, context.allocator)
				delete(ex.principal_id, context.allocator)
				delete(ex.conversation_label, context.allocator)
				ex = clone_capsule_session(req.session, context.allocator)
				replaced = true
				break
			}
		}
		if !replaced {
			ns := make([]Capsule_Session, len(doc.attached_sessions) + 1, context.allocator)
			for cs, i in doc.attached_sessions do ns[i] = cs
			ns[len(doc.attached_sessions)] = clone_capsule_session(req.session, context.allocator)
			delete(doc.attached_sessions, context.allocator)
			doc.attached_sessions = ns
		}
	}

	new_cp := Capsule_Checkpoint_Record{
		checkpoint_id      = strings.clone(req.checkpoint_id, context.allocator),
		revision_id        = strings.clone(req.revision_id, context.allocator),
		commit_id          = strings.clone(req.commit_id, context.allocator),
		label              = strings.clone(req.label, context.allocator),
		summary            = strings.clone(req.summary, context.allocator),
		session_id         = strings.clone(req.session.session_id if req.has_session else "", context.allocator),
		has_session_id     = req.has_session,
		unsaved_state_note = strings.clone(req.unsaved_state_note if req.has_unsaved_state_note else "", context.allocator),
		has_unsaved_note   = req.has_unsaved_state_note,
	}
	ncps := make([]Capsule_Checkpoint_Record, len(doc.checkpoints) + 1, context.allocator)
	for cp, i in doc.checkpoints do ncps[i] = cp
	ncps[len(doc.checkpoints)] = new_cp
	delete(doc.checkpoints, context.allocator)
	doc.checkpoints = ncps

	payload := encode_capsule_document_json(doc, context.allocator)
	defer delete(payload)

	mut := build_capsule_mutation(req.key, req.expected_current_revision_id, true, req.revision_id, cur.access_tier, cur.document.curator_principal_id, cur.title, doc, payload)
	muts := [1]Record_Mutation{mut}
	crec, perr := publish(s, actor, Typed_Change_Set{commit_id = req.commit_id, idempotency_key = req.idempotency_key, records = muts[:]})
	if perr != .None do return {}, perr
	defer commit_receipt_destroy(&crec)

	return Capsule_Write_Receipt{
		key              = clone_record_key(req.key, context.allocator),
		revision_id      = strings.clone(req.revision_id, context.allocator),
		commit_id        = strings.clone(crec.commit_id, context.allocator),
		replayed         = crec.replayed,
		item_count       = len(doc.items),
		checkpoint_count = len(doc.checkpoints),
	}, .None
}

// ── 7. capsule_prune ──────────────────────────────────────────────────────────

capsule_prune :: proc(s: ^Memory_Store, actor: Request_Actor, req: Capsule_Prune_Request) -> (Capsule_Write_Receipt, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, .Invalid_Input
	if !valid_id(req.expected_current_revision_id) || !valid_id(req.revision_id) || !valid_id(req.commit_id) || !valid_id(req.idempotency_key) {
		return {}, .Invalid_Input
	}
	cur, err := capsule_read_current(s, actor, req.key, context.allocator)
	if err != .None do return {}, err
	defer stored_capsule_destroy(&cur, context.allocator)

	if aerr := authorize_capsule_collaborator(s, actor, cur); aerr != .None do return {}, aerr
	if cur.revision_id != req.expected_current_revision_id do return {}, .Stale_Revision
	if cur.document.status == .Archived do return {}, .Invalid_Input

	doc := clone_capsule_document(cur.document, context.allocator)
	defer capsule_document_destroy(&doc, context.allocator)

	prot_core := doc.retention_policy.protect_core_items
	prot_oblig := doc.retention_policy.protect_unresolved_obligations

	// Condense items (never delete; refuse protected / Core / unresolved Obligation)
	for cr in req.condense_items {
		if len(strings.trim_space(cr.condensed_summary)) == 0 || len(strings.trim_space(cr.rationale)) == 0 {
			return {}, .Invalid_Input
		}
		found := false
		for &it in doc.items {
			if it.item_id == cr.item_id {
				found = true
				if it.protected do return {}, .Invalid_Input
				if prot_core && it.retention_class == .Core do return {}, .Invalid_Input
				if prot_oblig && it.category == .Obligation && !it.retired do return {}, .Invalid_Input

				delete(it.summary, context.allocator)
				it.summary = strings.clone(cr.condensed_summary, context.allocator)
				delete(it.detail, context.allocator)
				it.detail = ""
				it.has_detail = false
				delete(it.rationale, context.allocator)
				it.rationale = strings.clone(cr.rationale, context.allocator)
				it.has_rationale = true
				if len(cr.preserve_references) > 0 {
					ref_slice_destroy(it.references, context.allocator)
					it.references = clone_ref_slice(cr.preserve_references, context.allocator)
				}
				break
			}
		}
		if !found do return {}, .Invalid_Input
	}

	// Retire items (preserve in history with retired=true & rationale; refuse protected / Core)
	for rr in req.retire_items {
		if len(strings.trim_space(rr.rationale)) == 0 do return {}, .Invalid_Input
		found := false
		for &it in doc.items {
			if it.item_id == rr.item_id {
				found = true
				if it.protected do return {}, .Invalid_Input
				if prot_core && it.retention_class == .Core do return {}, .Invalid_Input
				it.retired = true
				delete(it.retirement_rationale, context.allocator)
				it.retirement_rationale = strings.clone(rr.rationale, context.allocator)
				it.has_retirement_rationale = true
				break
			}
		}
		if !found do return {}, .Invalid_Input
	}

	// Drop transient items (ONLY .Transient, !protected, !Core, !(Obligation && !retired))
	if len(req.drop_transient_ids) > 0 {
		drop_set := make(map[string]struct{}, len(req.drop_transient_ids) * 2, context.allocator)
		defer delete(drop_set)
		for did in req.drop_transient_ids {
			found := false
			for it in doc.items {
				if it.item_id == did {
					found = true
					if it.retention_class != .Transient || it.protected {
						return {}, .Invalid_Input
					}
					if prot_oblig && it.category == .Obligation && !it.retired {
						return {}, .Invalid_Input
					}
					break
				}
			}
			if !found do return {}, .Invalid_Input
			drop_set[did] = struct{}{}
		}
		kept := make([dynamic]Continuity_Item, 0, len(doc.items), context.allocator)
		for &it in doc.items {
			if it.item_id in drop_set {
				continuity_item_destroy(&it, context.allocator)
			} else {
				append(&kept, it)
			}
		}
		delete(doc.items, context.allocator)
		doc.items = kept[:]
	}

	payload := encode_capsule_document_json(doc, context.allocator)
	defer delete(payload)

	mut := build_capsule_mutation(req.key, req.expected_current_revision_id, true, req.revision_id, cur.access_tier, cur.document.curator_principal_id, cur.title, doc, payload)
	muts := [1]Record_Mutation{mut}
	crec, perr := publish(s, actor, Typed_Change_Set{commit_id = req.commit_id, idempotency_key = req.idempotency_key, records = muts[:]})
	if perr != .None do return {}, perr
	defer commit_receipt_destroy(&crec)

	return Capsule_Write_Receipt{
		key              = clone_record_key(req.key, context.allocator),
		revision_id      = strings.clone(req.revision_id, context.allocator),
		commit_id        = strings.clone(crec.commit_id, context.allocator),
		replayed         = crec.replayed,
		item_count       = len(doc.items),
		checkpoint_count = len(doc.checkpoints),
	}, .None
}

// ── 8. capsule_resume ─────────────────────────────────────────────────────────

@(private)
estimate_resume_item_bytes :: proc(iv: Resume_Item_View) -> int {
	n := len(iv.item_id) + len(iv.summary) + 48
	if iv.has_detail_included do n += len(iv.detail_included) + 12
	if iv.has_rationale do n += len(iv.rationale) + 12
	if iv.has_retirement_rationale do n += len(iv.retirement_rationale) + 20
	for rv in iv.references {
		n += len(rv.referenced.key.domain_id) + len(rv.referenced.key.local_id) + len(rv.referenced.revision_id) + 32
		if rv.has_title do n += len(rv.title)
		if rv.has_expanded_excerpt do n += len(rv.expanded_excerpt)
	}
	for eid in iv.external_reference_ids do n += len(eid) + 4
	return n
}

@(private)
resume_item_priority :: proc(it: Continuity_Item) -> int {
	// Lower score = higher priority (kept first)
	if it.protected do return 0
	if it.retention_class == .Core do return 1
	if it.category == .Obligation && !it.retired do return 2
	switch it.retention_class {
	case .Core:      return 1
	case .Active:    return 3
	case .Reference: return 4
	case .Transient: return 5
	}
	return 4
}

capsule_resume :: proc(s: ^Memory_Store, actor: Request_Actor, req: Capsule_Resume_Request, allocator := context.allocator) -> (Resume_Package, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, .Invalid_Input
	cap, err := capsule_read(s, actor, req.capsule, context.allocator)
	if err != .None do return {}, err
	defer stored_capsule_destroy(&cap, context.allocator)

	doc := cap.document
	expand_set := make(map[string]struct{}, max(4, len(req.expand_item_ids) * 2), context.allocator)
	defer delete(expand_set)
	for eid in req.expand_item_ids do expand_set[eid] = struct{}{}

	max_b := req.max_bytes if req.has_max_bytes else (doc.retention_policy.default_resume_budget_bytes if doc.retention_policy.has_default_resume_budget else 0)
	has_budget := req.has_max_bytes || doc.retention_policy.has_default_resume_budget

	// Sort candidate indices by resume priority preserving relative order
	order := make([]int, len(doc.items), context.allocator)
	defer delete(order)
	for i in 0 ..< len(doc.items) do order[i] = i
	// Explicit insertion sort using doc.items priority
	for i := 1; i < len(order); i += 1 {
		key_idx := order[i]
		key_p := resume_item_priority(doc.items[key_idx])
		j := i - 1
		for j >= 0 && resume_item_priority(doc.items[order[j]]) > key_p {
			order[j + 1] = order[j]
			j -= 1
		}
		order[j + 1] = key_idx
	}

	ref_cache := make(map[string]Resolved_Ref_View, 16, context.allocator)
	defer {
		for k, &rv in ref_cache {
			delete(k)
			record_ref_destroy(&rv.referenced, context.allocator)
			delete(rv.current_revision_id, context.allocator)
			delete(rv.title, context.allocator)
			delete(rv.expanded_excerpt, context.allocator)
		}
		delete(ref_cache)
	}

	cands := make([dynamic]Resume_Item_View, 0, len(doc.items), context.allocator)
	for idx in order {
		it := doc.items[idx]
		_, want_detail := expand_set[it.item_id]
		if !want_detail && (it.protected || it.retention_class == .Core || (it.category == .Obligation && !it.retired)) {
			want_detail = it.has_detail
		}

		// Resolve cross-domain & staleness references fail-closed (never leak unauthorized metadata!)
		rviews: []Resolved_Ref_View
		if len(it.references) > 0 {
			rviews = make([]Resolved_Ref_View, len(it.references), context.allocator)
			for rref, ri in it.references {
				ckey := fmt.aprintf("%s|%s|%s", rref.key.domain_id, rref.key.local_id, rref.revision_id, allocator = context.allocator)
				if cached, ok_c := ref_cache[ckey]; ok_c {
					delete(ckey)
					rviews[ri] = Resolved_Ref_View{
						referenced              = clone_record_ref(cached.referenced, context.allocator),
						status                  = cached.status,
						current_revision_id     = strings.clone(cached.current_revision_id, context.allocator),
						has_current_revision_id = cached.has_current_revision_id,
						title                   = strings.clone(cached.title, context.allocator),
						has_title               = cached.has_title,
						lifecycle               = cached.lifecycle,
						has_lifecycle           = cached.has_lifecycle,
						expanded_excerpt        = strings.clone(cached.expanded_excerpt, context.allocator),
						has_expanded_excerpt    = cached.has_expanded_excerpt,
					}
					continue
				}

				rv := Resolved_Ref_View{referenced = clone_record_ref(rref, context.allocator), status = .Unavailable}
				target_rec, rerr := read_record(s, actor, rref, context.allocator)
				if rerr == .None {
					cur_rev, ok_head := resource_head_rev(s, rref.key, context.allocator)
					if target_rec.envelope.lifecycle == .Superseded || target_rec.envelope.lifecycle == .Withdrawn {
						rv.status = .Superseded_Or_Withdrawn
					} else if ok_head && cur_rev != "" && cur_rev != rref.revision_id {
						rv.status = .Stale_Revision
					} else {
						rv.status = .Current_Authorized
					}
					if ok_head && cur_rev != "" {
						rv.current_revision_id = cur_rev
						rv.has_current_revision_id = true
					} else if ok_head {
						delete(cur_rev)
					}
					rv.title = strings.clone(target_rec.envelope.title, context.allocator)
					rv.has_title = true
					rv.lifecycle = target_rec.envelope.lifecycle
					rv.has_lifecycle = true

					if req.expand_references && req.reference_excerpt_bytes > 0 && len(target_rec.payload) > 0 && target_rec.format_id == "text/utf-8" {
						take_len := min(req.reference_excerpt_bytes, len(target_rec.payload))
						for take_len > 0 && !utf8_is_boundary_in_slice(target_rec.payload, u64(take_len)) {
							take_len -= 1
						}
						if take_len > 0 {
							rv.expanded_excerpt = strings.clone(string(target_rec.payload[:take_len]), context.allocator)
							rv.has_expanded_excerpt = true
						}
					}
					stored_record_destroy(&target_rec, context.allocator)
				}
				ref_cache[ckey] = Resolved_Ref_View{
					referenced              = clone_record_ref(rv.referenced, context.allocator),
					status                  = rv.status,
					current_revision_id     = strings.clone(rv.current_revision_id, context.allocator),
					has_current_revision_id = rv.has_current_revision_id,
					title                   = strings.clone(rv.title, context.allocator),
					has_title               = rv.has_title,
					lifecycle               = rv.lifecycle,
					has_lifecycle           = rv.has_lifecycle,
					expanded_excerpt        = strings.clone(rv.expanded_excerpt, context.allocator),
					has_expanded_excerpt    = rv.has_expanded_excerpt,
				}
				rviews[ri] = rv
			}
		}

		inc_det := it.has_detail && want_detail
		append(&cands, Resume_Item_View{
			item_id                  = strings.clone(it.item_id, context.allocator),
			category                 = it.category,
			epistemic_status         = it.epistemic_status,
			retention_class          = it.retention_class,
			summary                  = strings.clone(it.summary, context.allocator),
			detail_included          = strings.clone(it.detail, context.allocator) if inc_det else "",
			has_detail_included      = inc_det,
			detail_omitted           = it.has_detail && !inc_det,
			rationale                = strings.clone(it.rationale, context.allocator) if it.has_rationale else "",
			has_rationale            = it.has_rationale,
			protected                = it.protected,
			retired                  = it.retired,
			retirement_rationale     = strings.clone(it.retirement_rationale, context.allocator) if it.has_retirement_rationale else "",
			has_retirement_rationale = it.has_retirement_rationale,
			inherited_from           = clone_record_ref(it.inherited_from, context.allocator),
			has_inherited_from       = it.has_inherited_from,
			references               = rviews,
			external_reference_ids   = clone_str_slice(it.external_reference_ids, context.allocator),
		})
	}

	base_bytes := len(doc.project_id) + len(doc.curator_principal_id) + len(doc.project_orientation) +
	              len(doc.execution_state.current_focus) + len(doc.persona_profile.working_identity) + 128
	cur_bytes := base_bytes
	for iv in cands do cur_bytes += estimate_resume_item_bytes(iv)

	omitted := make([dynamic]Omitted_Continuity_Item, 0, 8, allocator)
	if has_budget && max_b > 0 && cur_bytes > max_b {
		// Pass 1: strip detail_included from lower-priority expandable items
		for i := len(cands) - 1; i >= 0 && cur_bytes > max_b; i -= 1 {
			iv := &cands[i]
			if iv.has_detail_included && !iv.protected && iv.retention_class != .Core {
				cur_bytes -= len(iv.detail_included) + 12
				delete(iv.detail_included, context.allocator)
				iv.detail_included = ""
				iv.has_detail_included = false
				iv.detail_omitted = true
			}
		}
		// Pass 2: strip expanded_excerpt from non-protected items
		for i := len(cands) - 1; i >= 0 && cur_bytes > max_b; i -= 1 {
			iv := &cands[i]
			if !iv.protected && iv.retention_class != .Core {
				for &rv in iv.references {
					if rv.has_expanded_excerpt {
						cur_bytes -= len(rv.expanded_excerpt)
						delete(rv.expanded_excerpt, context.allocator)
						rv.expanded_excerpt = ""
						rv.has_expanded_excerpt = false
					}
				}
			}
		}
		// Pass 3: move non-protected / non-Core / non-unretired-Obligation items to omitted_items
		kept := make([dynamic]Resume_Item_View, 0, len(cands), context.allocator)
		for i := len(cands) - 1; i >= 0; i -= 1 {
			iv := &cands[i]
			must_keep := iv.protected || iv.retention_class == .Core || (iv.category == .Obligation && !iv.retired)
			if cur_bytes > max_b && !must_keep {
				cur_bytes -= estimate_resume_item_bytes(iv^)
				append(&omitted, Omitted_Continuity_Item{
					item_id          = strings.clone(iv.item_id, allocator),
					category         = iv.category,
					retention_class  = iv.retention_class,
					epistemic_status = iv.epistemic_status,
					reason           = strings.clone("budget_exceeded", allocator),
				})
				// Destroy omitted Resume_Item_View fields
				delete(iv.item_id, context.allocator)
				delete(iv.summary, context.allocator)
				delete(iv.detail_included, context.allocator)
				delete(iv.rationale, context.allocator)
				delete(iv.retirement_rationale, context.allocator)
				record_ref_destroy(&iv.inherited_from, context.allocator)
				for &rv in iv.references {
					record_ref_destroy(&rv.referenced, context.allocator)
					delete(rv.current_revision_id, context.allocator)
					delete(rv.title, context.allocator)
					delete(rv.expanded_excerpt, context.allocator)
				}
				delete(iv.references, context.allocator)
				str_slice_destroy(iv.external_reference_ids, context.allocator)
			} else {
				append(&kept, iv^)
			}
		}
		delete(cands)
		// Reverse kept back to priority order
		cands = make([dynamic]Resume_Item_View, 0, len(kept), context.allocator)
		for i := len(kept) - 1; i >= 0; i -= 1 do append(&cands, kept[i])
		delete(kept)
	}

	// Copy cands into output allocator
	out_items := make([]Resume_Item_View, len(cands), allocator)
	for iv, i in cands {
		rvs: []Resolved_Ref_View
		if len(iv.references) > 0 {
			rvs = make([]Resolved_Ref_View, len(iv.references), allocator)
			for rv, ri in iv.references {
				rvs[ri] = Resolved_Ref_View{
					referenced              = clone_record_ref(rv.referenced, allocator),
					status                  = rv.status,
					current_revision_id     = strings.clone(rv.current_revision_id, allocator),
					has_current_revision_id = rv.has_current_revision_id,
					title                   = strings.clone(rv.title, allocator),
					has_title               = rv.has_title,
					lifecycle               = rv.lifecycle,
					has_lifecycle           = rv.has_lifecycle,
					expanded_excerpt        = strings.clone(rv.expanded_excerpt, allocator),
					has_expanded_excerpt    = rv.has_expanded_excerpt,
				}
				record_ref_destroy(&iv.references[ri].referenced, context.allocator)
				delete(iv.references[ri].current_revision_id, context.allocator)
				delete(iv.references[ri].title, context.allocator)
				delete(iv.references[ri].expanded_excerpt, context.allocator)
			}
			delete(iv.references, context.allocator)
		}
		out_items[i] = Resume_Item_View{
			item_id                  = strings.clone(iv.item_id, allocator),
			category                 = iv.category,
			epistemic_status         = iv.epistemic_status,
			retention_class          = iv.retention_class,
			summary                  = strings.clone(iv.summary, allocator),
			detail_included          = strings.clone(iv.detail_included, allocator),
			has_detail_included      = iv.has_detail_included,
			detail_omitted           = iv.detail_omitted,
			rationale                = strings.clone(iv.rationale, allocator),
			has_rationale            = iv.has_rationale,
			protected                = iv.protected,
			retired                  = iv.retired,
			retirement_rationale     = strings.clone(iv.retirement_rationale, allocator),
			has_retirement_rationale = iv.has_retirement_rationale,
			inherited_from           = clone_record_ref(iv.inherited_from, allocator),
			has_inherited_from       = iv.has_inherited_from,
			references               = rvs,
			external_reference_ids   = clone_str_slice(iv.external_reference_ids, allocator),
		}
		delete(iv.item_id, context.allocator)
		delete(iv.summary, context.allocator)
		delete(iv.detail_included, context.allocator)
		delete(iv.rationale, context.allocator)
		delete(iv.retirement_rationale, context.allocator)
		record_ref_destroy(&cands[i].inherited_from, context.allocator)
		str_slice_destroy(iv.external_reference_ids, context.allocator)
	}
	delete(cands)

	// Warnings (abrupt session terminations, unsaved checkpoint notes, unavailable refs)
	warns := make([dynamic]string, 0, 4, allocator)
	for cs in doc.attached_sessions {
		if cs.state == .Abruptly_Terminated {
			append(&warns, fmt.aprintf("session '%s' terminated abruptly; inspect latest checkpoint", cs.session_id, allocator = allocator))
		}
	}
	has_cp := len(doc.checkpoints) > 0
	var_cp: Capsule_Checkpoint_Record
	if has_cp {
		var_cp = clone_checkpoint(doc.checkpoints[len(doc.checkpoints) - 1], allocator)
		if var_cp.has_unsaved_note && len(var_cp.unsaved_state_note) > 0 {
			append(&warns, fmt.aprintf("checkpoint unsaved state: %s", var_cp.unsaved_state_note, allocator = allocator))
		}
	}

	out_sess: []Capsule_Session
	if len(doc.attached_sessions) > 0 {
		out_sess = make([]Capsule_Session, len(doc.attached_sessions), allocator)
		for cs, i in doc.attached_sessions do out_sess[i] = clone_capsule_session(cs, allocator)
	}

	budget_ok := !has_budget || max_b <= 0 || cur_bytes <= max_b
	return Resume_Package{
		capsule                            = clone_record_ref(req.capsule, allocator),
		project_id                         = strings.clone(doc.project_id, allocator),
		curator_principal_id               = strings.clone(doc.curator_principal_id, allocator),
		status                             = doc.status,
		persona_profile                    = clone_persona_profile(doc.persona_profile, allocator),
		project_orientation                = strings.clone(doc.project_orientation, allocator),
		execution_state                    = clone_execution_state(doc.execution_state, allocator),
		latest_checkpoint                  = var_cp,
		has_latest_checkpoint              = has_cp,
		attached_sessions                  = out_sess,
		items                              = out_items,
		omitted_items                      = omitted[:],
		warnings                           = warns[:],
		estimated_bytes                    = cur_bytes,
		max_bytes                          = max_b,
		has_max_bytes                      = has_budget,
		budget_respected                   = budget_ok,
		authority_disposition              = strings.clone("proposed_continuity_context_not_execution_authority", allocator),
		model_instance_continuity_asserted = false,
		can_grant_permissions              = false,
		can_override_host_instructions     = false,
	}, .None
}

// ── 9. capsule_fork ───────────────────────────────────────────────────────────

capsule_fork :: proc(s: ^Memory_Store, actor: Request_Actor, req: Capsule_Fork_Request) -> (Capsule_Write_Receipt, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, .Invalid_Input
	if !valid_id(req.target_key.domain_id) || !valid_id(req.target_key.local_id) || !valid_id(req.target_revision_id) ||
	   !valid_id(req.commit_id) || !valid_id(req.idempotency_key) || len(strings.trim_space(req.rationale)) == 0 {
		return {}, .Invalid_Input
	}
	src, err := capsule_read(s, actor, req.source, context.allocator)
	if err != .None do return {}, err
	defer stored_capsule_destroy(&src, context.allocator)

	doc := clone_capsule_document(src.document, context.allocator)
	defer capsule_document_destroy(&doc, context.allocator)

	delete(doc.capsule_id, context.allocator)
	doc.capsule_id = strings.clone(req.target_key.local_id, context.allocator)
	if req.has_curator_principal_id {
		if !valid_id(req.curator_principal_id) do return {}, .Invalid_Input
		delete(doc.curator_principal_id, context.allocator)
		doc.curator_principal_id = strings.clone(req.curator_principal_id, context.allocator)
	}
	doc.status = .Forked
	delete(doc.archive_rationale, context.allocator)
	doc.archive_rationale = ""
	doc.has_archive_rationale = false

	// Replace lineage & sessions
	record_ref_destroy(&doc.forked_from.capsule, context.allocator)
	delete(doc.forked_from.relation_kind, context.allocator)
	delete(doc.forked_from.rationale, context.allocator)
	doc.forked_from = Capsule_Lineage_Ref{
		capsule       = clone_record_ref(req.source, context.allocator),
		relation_kind = strings.clone("forked_from", context.allocator),
		rationale     = strings.clone(req.rationale, context.allocator),
	}
	doc.has_forked_from = true

	for &mr in doc.merged_from {
		record_ref_destroy(&mr.capsule, context.allocator)
		delete(mr.relation_kind, context.allocator)
		delete(mr.rationale, context.allocator)
	}
	delete(doc.merged_from, context.allocator)
	doc.merged_from = nil

	for &cs in doc.attached_sessions {
		delete(cs.session_id, context.allocator)
		delete(cs.principal_id, context.allocator)
		delete(cs.conversation_label, context.allocator)
	}
	delete(doc.attached_sessions, context.allocator)
	doc.attached_sessions = nil
	if req.has_initial_session {
		if !valid_id(req.initial_session.session_id) || !valid_id(req.initial_session.principal_id) do return {}, .Invalid_Input
		doc.attached_sessions = make([]Capsule_Session, 1, context.allocator)
		doc.attached_sessions[0] = clone_capsule_session(req.initial_session, context.allocator)
	}

	for &it in doc.items {
		if !it.has_inherited_from {
			it.inherited_from = clone_record_ref(req.source, context.allocator)
			it.has_inherited_from = true
		}
	}

	title := strings.clone(req.title if req.has_title else src.title, context.allocator)
	defer delete(title)
	payload := encode_capsule_document_json(doc, context.allocator)
	defer delete(payload)

	rel_id := fmt.aprintf("fork-%s-%s", req.commit_id, req.target_key.local_id, allocator = context.allocator)
	defer delete(rel_id)
	rels := [1]Memory_Relation_Input{{
		relation_id   = rel_id,
		relation_kind = "forked_from",
		from          = Record_Ref{key = req.target_key, revision_id = req.target_revision_id},
		to            = req.source,
		rationale     = req.rationale,
	}}
	mut := build_capsule_mutation(req.target_key, "", false, req.target_revision_id, src.access_tier, doc.curator_principal_id, title, doc, payload)
	muts := [1]Record_Mutation{mut}
	crec, perr := publish(s, actor, Typed_Change_Set{
		commit_id       = req.commit_id,
		idempotency_key = req.idempotency_key,
		records         = muts[:],
		relations       = rels[:],
	})
	if perr != .None do return {}, perr
	defer commit_receipt_destroy(&crec)

	return Capsule_Write_Receipt{
		key              = clone_record_key(req.target_key, context.allocator),
		revision_id      = strings.clone(req.target_revision_id, context.allocator),
		commit_id        = strings.clone(crec.commit_id, context.allocator),
		replayed         = crec.replayed,
		item_count       = len(doc.items),
		checkpoint_count = len(doc.checkpoints),
	}, .None
}

// ── 10. capsule_merge ─────────────────────────────────────────────────────────

capsule_merge :: proc(s: ^Memory_Store, actor: Request_Actor, req: Capsule_Merge_Request) -> (Capsule_Write_Receipt, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, .Invalid_Input
	if !valid_id(req.expected_target_revision_id) || !valid_id(req.new_target_revision_id) ||
	   !valid_id(req.commit_id) || !valid_id(req.idempotency_key) || len(strings.trim_space(req.rationale)) == 0 {
		return {}, .Invalid_Input
	}
	tgt, err := capsule_read_current(s, actor, req.target_key, context.allocator)
	if err != .None do return {}, err
	defer stored_capsule_destroy(&tgt, context.allocator)

	if aerr := authorize_capsule_collaborator(s, actor, tgt); aerr != .None do return {}, aerr
	if tgt.revision_id != req.expected_target_revision_id do return {}, .Stale_Revision
	if tgt.document.status == .Archived do return {}, .Invalid_Input

	src, serr := capsule_read(s, actor, req.source_capsule, context.allocator)
	if serr != .None do return {}, serr
	defer stored_capsule_destroy(&src, context.allocator)
	if src.document.status == .Archived do return {}, .Invalid_Input

	res_map := make(map[string]Merge_Resolution_Choice, len(req.conflict_resolutions) * 2 + 4, context.allocator)
	defer delete(res_map)
	for cr in req.conflict_resolutions do res_map[cr.item_id] = cr.choice

	inc_set := make(map[string]struct{}, max(4, len(req.include_item_ids) * 2), context.allocator)
	defer delete(inc_set)
	for id in req.include_item_ids do inc_set[id] = struct{}{}

	doc := clone_capsule_document(tgt.document, context.allocator)
	defer capsule_document_destroy(&doc, context.allocator)

	items := make([dynamic]Continuity_Item, 0, len(doc.items) + len(src.document.items), context.allocator)
	for it in doc.items do append(&items, it)
	delete(doc.items, context.allocator)
	doc.items = nil

	for sit in src.document.items {
		if req.has_include_item_ids {
			if _, ok := inc_set[sit.item_id]; !ok do continue
		}
		found_idx := -1
		for tit, ti in items {
			if tit.item_id == sit.item_id { found_idx = ti; break }
		}
		if found_idx < 0 {
			cit := clone_continuity_item(sit, context.allocator)
			if !cit.has_inherited_from {
				cit.inherited_from = clone_record_ref(req.source_capsule, context.allocator)
				cit.has_inherited_from = true
			}
			append(&items, cit)
		} else if !continuity_items_equal(items[found_idx], sit) {
			choice, ok_c := res_map[sit.item_id]
			if !ok_c {
				doc.items = items[:]
				return {}, .Invalid_Input
			}
			if choice == .Take_Source {
				continuity_item_destroy(&items[found_idx], context.allocator)
				cit := clone_continuity_item(sit, context.allocator)
				if !cit.has_inherited_from {
					cit.inherited_from = clone_record_ref(req.source_capsule, context.allocator)
					cit.has_inherited_from = true
				}
				items[found_idx] = cit
			}
		}
	}
	doc.items = items[:]

	nm := make([]Capsule_Lineage_Ref, len(doc.merged_from) + 1, context.allocator)
	for mr, i in doc.merged_from do nm[i] = mr
	nm[len(doc.merged_from)] = Capsule_Lineage_Ref{
		capsule       = clone_record_ref(req.source_capsule, context.allocator),
		relation_kind = strings.clone("merged_from", context.allocator),
		rationale     = strings.clone(req.rationale, context.allocator),
	}
	delete(doc.merged_from, context.allocator)
	doc.merged_from = nm
	doc.status = .Merged

	payload := encode_capsule_document_json(doc, context.allocator)
	defer delete(payload)

	rel_id := fmt.aprintf("merge-%s-%s", req.commit_id, req.target_key.local_id, allocator = context.allocator)
	defer delete(rel_id)
	rels := [1]Memory_Relation_Input{{
		relation_id   = rel_id,
		relation_kind = "merged_from",
		from          = Record_Ref{key = req.target_key, revision_id = req.new_target_revision_id},
		to            = req.source_capsule,
		rationale     = req.rationale,
	}}
	mut := build_capsule_mutation(req.target_key, req.expected_target_revision_id, true, req.new_target_revision_id, tgt.access_tier, doc.curator_principal_id, tgt.title, doc, payload)
	muts := [1]Record_Mutation{mut}
	crec, perr := publish(s, actor, Typed_Change_Set{
		commit_id       = req.commit_id,
		idempotency_key = req.idempotency_key,
		records         = muts[:],
		relations       = rels[:],
	})
	if perr != .None do return {}, perr
	defer commit_receipt_destroy(&crec)

	return Capsule_Write_Receipt{
		key              = clone_record_key(req.target_key, context.allocator),
		revision_id      = strings.clone(req.new_target_revision_id, context.allocator),
		commit_id        = strings.clone(crec.commit_id, context.allocator),
		replayed         = crec.replayed,
		item_count       = len(doc.items),
		checkpoint_count = len(doc.checkpoints),
	}, .None
}

// ── 11. capsule_archive ───────────────────────────────────────────────────────

capsule_archive :: proc(s: ^Memory_Store, actor: Request_Actor, req: Capsule_Archive_Request) -> (Capsule_Write_Receipt, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, .Invalid_Input
	if !valid_id(req.expected_current_revision_id) || !valid_id(req.revision_id) ||
	   !valid_id(req.commit_id) || !valid_id(req.idempotency_key) || len(strings.trim_space(req.rationale)) == 0 {
		return {}, .Invalid_Input
	}
	cur, err := capsule_read_current(s, actor, req.key, context.allocator)
	if err != .None do return {}, err
	defer stored_capsule_destroy(&cur, context.allocator)

	if aerr := authorize_capsule_collaborator(s, actor, cur); aerr != .None do return {}, aerr
	if cur.revision_id != req.expected_current_revision_id do return {}, .Stale_Revision
	if cur.document.status == .Archived do return {}, .Invalid_Input

	doc := clone_capsule_document(cur.document, context.allocator)
	defer capsule_document_destroy(&doc, context.allocator)
	doc.status = .Archived
	delete(doc.archive_rationale, context.allocator)
	doc.archive_rationale = strings.clone(req.rationale, context.allocator)
	doc.has_archive_rationale = true

	payload := encode_capsule_document_json(doc, context.allocator)
	defer delete(payload)

	mut := build_capsule_mutation(req.key, req.expected_current_revision_id, true, req.revision_id, cur.access_tier, cur.document.curator_principal_id, cur.title, doc, payload)
	muts := [1]Record_Mutation{mut}
	crec, perr := publish(s, actor, Typed_Change_Set{commit_id = req.commit_id, idempotency_key = req.idempotency_key, records = muts[:]})
	if perr != .None do return {}, perr
	defer commit_receipt_destroy(&crec)

	return Capsule_Write_Receipt{
		key              = clone_record_key(req.key, context.allocator),
		revision_id      = strings.clone(req.revision_id, context.allocator),
		commit_id        = strings.clone(crec.commit_id, context.allocator),
		replayed         = crec.replayed,
		item_count       = len(doc.items),
		checkpoint_count = len(doc.checkpoints),
	}, .None
}

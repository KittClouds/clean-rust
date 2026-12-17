package orraea_memory

import "core:strings"
import kv "../../kitsune-vault/src"

// ── Foxglove 6-Axis Narrative Perspective & As-Of Engine ──────────────────────

@(private)
domain_kind_of :: proc(db: ^kv.SQLite3_DB, domain_id: string) -> (Domain_Kind, bool) {
	stmt: ^kv.SQLite3_Stmt
	if kv.sqlite3_prepare_v2(db, "SELECT domain_kind FROM domain WHERE domain_id=?1;", -1, &stmt, nil) != kv.SQLITE_OK {
		return .Generic, false
	}
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, domain_id)
	if kv.sqlite3_step(stmt) != kv.SQLITE_ROW do return .Generic, false
	s := kv.bc1_col_string(stmt, 0, context.allocator)
	defer delete(s)
	return domain_kind_parse(s)
}

@(private)
record_max_disclosure_ordinal :: proc(db: ^kv.SQLite3_DB, phys: string, rev_id: string) -> (u64, bool) {
	stmt: ^kv.SQLite3_Stmt
	sql: cstring = "SELECT MAX(disclosure_ordinal) FROM temporal_coordinate WHERE resource_id=?1 AND revision_id=?2 AND disclosure_ordinal IS NOT NULL;"
	if kv.sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != kv.SQLITE_OK do return 0, false
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, phys)
	kv.bc1_bind_text(stmt, 2, rev_id)
	if kv.sqlite3_step(stmt) != kv.SQLITE_ROW do return 0, false
	if kv.sqlite3_column_type(stmt, 0) == 5 do return 0, false
	return u64(max(0, i64(kv.sqlite3_column_int64(stmt, 0)))), true
}

narrative_as_of :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	domain_id: string,
	branch_id: string,
	has_branch_filter := true,
	max_disclosure: u64 = 0,
	has_max_disclosure := false,
	limit := 200,
	allocator := context.allocator,
) -> ([]Record_Summary, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) || !valid_id(domain_id) do return nil, .Invalid_Input
	if has_branch_filter && !valid_id(branch_id) do return nil, .Invalid_Input

	if actor.domain_id != domain_id {
		if err := check_cross_domain_grant(s, actor, actor.domain_id, domain_id, "read"); err != .None {
			return nil, err
		}
	}
	role, rerr := require_role(s, actor.principal_id, domain_id, {.Owner, .Custodian, .Editor, .Reader, .Agent})
	if rerr != .None do return nil, rerr

	lim := limit if limit > 0 else 200
	stmt: ^kv.SQLite3_Stmt
	sql: cstring = `
		SELECT tr.resource_id, tr.revision_id, tr.family, tr.lifecycle, tr.access_tier, tr.title,
		       tr.owner_principal_id, tr.branch_id, tr.family_data_json
		FROM typed_record tr
		JOIN resource r ON r.resource_id = tr.resource_id AND r.current_revision_id = tr.revision_id
		WHERE tr.domain_id = ?1
		ORDER BY tr.resource_id;`
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &stmt, nil) != kv.SQLITE_OK do return nil, .Sqlite_Failure
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, domain_id)

	out := make([dynamic]Record_Summary, 0, 32, allocator)
	for {
		rc := kv.sqlite3_step(stmt)
		if rc == kv.SQLITE_DONE do break
		if rc != kv.SQLITE_ROW {
			record_summaries_destroy(out[:], allocator)
			return nil, .Sqlite_Failure
		}
		if len(out) >= lim do break

		tier_s := kv.bc1_col_string(stmt, 4, context.allocator)
		owner  := kv.bc1_col_string(stmt, 6, context.allocator)
		tier, _ := access_tier_parse(tier_s)
		vis := authorize_artifact_visibility(role, actor, tier, owner)
		delete(tier_s); delete(owner)
		if !vis do continue

		has_br := kv.sqlite3_column_type(stmt, 7) != 5
		rec_br := kv.bc1_col_string(stmt, 7, context.allocator) if has_br else ""
		defer if has_br do delete(rec_br)
		if has_branch_filter && has_br && rec_br != branch_id do continue

		phys := kv.bc1_col_string(stmt, 0, context.allocator)
		rev_id := kv.bc1_col_string(stmt, 1, context.allocator)
		env_s := kv.bc1_col_string(stmt, 8, context.allocator)
		env, ok_env := decode_record_envelope_json(env_s, context.allocator)
		delete(env_s)

		ord: u64 = 0
		has_ord := false
		if ok_env {
			if env.family_data.has_disclosure_ord {
				ord = env.family_data.disclosure_ordinal
				has_ord = true
			}
			record_envelope_destroy(&env, context.allocator)
		}
		if !has_ord {
			ord, has_ord = record_max_disclosure_ordinal(s.db, phys, rev_id)
		}

		if has_max_disclosure && has_ord && ord > max_disclosure {
			delete(phys); delete(rev_id)
			continue
		}

		rk, ok_rk := split_physical(phys, allocator)
		delete(phys)
		if !ok_rk {
			delete(rev_id)
			continue
		}

		fam_s := kv.bc1_col_string(stmt, 2, context.allocator)
		fam, _ := family_parse(fam_s)
		delete(fam_s)
		lc_s := kv.bc1_col_string(stmt, 3, context.allocator)
		lc, _ := lifecycle_parse(lc_s)
		delete(lc_s)

		append(&out, Record_Summary{
			key           = rk,
			revision_id   = strings.clone(rev_id, allocator),
			family        = fam,
			lifecycle     = lc,
			access_tier   = tier,
			title         = kv.bc1_col_string(stmt, 5, allocator),
			branch_id     = strings.clone(rec_br, allocator) if has_br else "",
			has_branch_id = has_br,
		})
		delete(rev_id)
	}
	return out[:], .None
}

foxglove_perspective :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	q: Foxglove_Perspective_Query,
	allocator := context.allocator,
) -> ([]Record_Summary, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) || !valid_id(q.domain_id) || !valid_id(q.branch_id) {
		return nil, .Invalid_Input
	}
	dk, ok_dk := domain_kind_of(s.db, q.domain_id)
	if !ok_dk do return nil, .Resource_Not_Found
	if dk != .Foxglove do return nil, .Invalid_Input

	if actor.domain_id != q.domain_id {
		if err := check_cross_domain_grant(s, actor, actor.domain_id, q.domain_id, "read"); err != .None {
			return nil, err
		}
	}
	role, rerr := require_role(s, actor.principal_id, q.domain_id, {.Owner, .Custodian, .Editor, .Reader, .Agent})
	if rerr != .None do return nil, rerr

	if q.include_world_truth && role != .Owner && role != .Custodian {
		return nil, .Permission_Denied
	}

	lim := q.limit if q.limit > 0 else 200
	stmt: ^kv.SQLite3_Stmt
	sql: cstring = `
		SELECT tr.resource_id, tr.revision_id, tr.family, tr.lifecycle, tr.access_tier, tr.title,
		       tr.owner_principal_id, tr.branch_id, tr.family_data_json
		FROM typed_record tr
		JOIN resource r ON r.resource_id = tr.resource_id AND r.current_revision_id = tr.revision_id
		WHERE tr.domain_id = ?1
		ORDER BY tr.resource_id;`
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &stmt, nil) != kv.SQLITE_OK do return nil, .Sqlite_Failure
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, q.domain_id)

	out := make([dynamic]Record_Summary, 0, 32, allocator)
	for {
		rc := kv.sqlite3_step(stmt)
		if rc == kv.SQLITE_DONE do break
		if rc != kv.SQLITE_ROW {
			record_summaries_destroy(out[:], allocator)
			return nil, .Sqlite_Failure
		}
		if len(out) >= lim do break

		tier_s := kv.bc1_col_string(stmt, 4, context.allocator)
		owner  := kv.bc1_col_string(stmt, 6, context.allocator)
		tier, _ := access_tier_parse(tier_s)
		vis := authorize_artifact_visibility(role, actor, tier, owner)
		delete(tier_s); delete(owner)
		if !vis do continue

		has_br := kv.sqlite3_column_type(stmt, 7) != 5
		rec_br := kv.bc1_col_string(stmt, 7, context.allocator) if has_br else ""

		phys := kv.bc1_col_string(stmt, 0, context.allocator)
		rev_id := kv.bc1_col_string(stmt, 1, context.allocator)
		env_s := kv.bc1_col_string(stmt, 8, context.allocator)
		env, ok_env := decode_record_envelope_json(env_s, context.allocator)
		delete(env_s)

		if !ok_env {
			if has_br do delete(rec_br)
			delete(phys); delete(rev_id)
			continue
		}

		// Axis 1: Branch isolation
		eff_br := rec_br if has_br else (env.family_data.branch_id if env.family_data.has_branch_id else "")
		if eff_br != "" && eff_br != q.branch_id {
			record_envelope_destroy(&env, context.allocator)
			if has_br do delete(rec_br)
			delete(phys); delete(rev_id)
			continue
		}

		// Determine 6-axis epistemic layer, holder, and disclosure chapter
		layer := env.family_data.epistemic_layer
		if layer == "" do layer = env.family_data.layer
		holder := env.family_data.holder if env.family_data.has_holder else ""

		ord: u64 = 0
		has_ord := env.family_data.has_disclosure_ord
		if has_ord {
			ord = env.family_data.disclosure_ordinal
		} else {
			ord, has_ord = record_max_disclosure_ordinal(s.db, phys, rev_id)
		}

		admitted := false
		switch layer {
		case "world_truth", "author_working", "external_source":
			admitted = q.include_world_truth
		case "holder_knowledge", "holder_belief", "character_knowledge", "character_belief":
			admitted = q.has_holder_id && holder == q.holder_id &&
			           (!q.has_max_chapter || !has_ord || ord <= q.max_chapter)
		case "reader_disclosed", "narrative_canon", "canon":
			admitted = (!q.has_max_chapter || !has_ord || ord <= q.max_chapter)
		case "":
			// Structural World / Branch / Scene / Manuscript records on matching branch
			if env.family_data.family == .Governance {
				admitted = true
			} else {
				admitted = !q.has_max_chapter || !has_ord || ord <= q.max_chapter
			}
		case:
			// Unknown custom layer requires world_truth unless holder matches cleanly
			admitted = q.include_world_truth
		}

		record_envelope_destroy(&env, context.allocator)
		if !admitted {
			if has_br do delete(rec_br)
			delete(phys); delete(rev_id)
			continue
		}

		rk, ok_rk := split_physical(phys, allocator)
		delete(phys)
		if !ok_rk {
			if has_br do delete(rec_br)
			delete(rev_id)
			continue
		}

		fam_s := kv.bc1_col_string(stmt, 2, context.allocator)
		fam, _ := family_parse(fam_s)
		delete(fam_s)
		lc_s := kv.bc1_col_string(stmt, 3, context.allocator)
		lc, _ := lifecycle_parse(lc_s)
		delete(lc_s)

		append(&out, Record_Summary{
			key           = rk,
			revision_id   = strings.clone(rev_id, allocator),
			family        = fam,
			lifecycle     = lc,
			access_tier   = tier,
			title         = kv.bc1_col_string(stmt, 5, allocator),
			branch_id     = strings.clone(rec_br, allocator) if has_br else "",
			has_branch_id = has_br,
		})
		if has_br do delete(rec_br)
		delete(rev_id)
	}
	return out[:], .None
}

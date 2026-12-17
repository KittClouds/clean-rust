package orraea_memory

import "core:fmt"
import "core:strings"
import "core:time"
import kv "../../kitsune-vault/src"

// ── Living Mind: Non-Destructive Observation Consolidation ────────────────────

consolidation_receipt_destroy :: proc(r: ^Consolidation_Receipt, allocator := context.allocator) {
	if r == nil do return
	delete(r.receipt_id, allocator)
	delete(r.domain_id, allocator)
	record_ref_destroy(&r.resulting_ref, allocator)
	ref_slice_destroy(r.matched_existing_refs, allocator)
	ref_slice_destroy(r.preserved_historical_refs, allocator)
	ref_slice_destroy(r.conflict_refs, allocator)
	delete(r.detail, allocator)
	r^ = {}
}

@(private)
modality_str :: proc(m: Assertion_Modality) -> string {
	switch m {
	case .Established:  return "established"
	case .Hypothetical: return "hypothetical"
	case .Quoted:       return "quoted"
	}
	return "established"
}

@(private)
modality_parse :: proc(s: string) -> Assertion_Modality {
	switch s {
	case "hypothetical": return .Hypothetical
	case "quoted":       return .Quoted
	}
	return .Established
}

@(private)
polarity_str :: proc(p: Assertion_Polarity) -> string {
	return "explicit_denial" if p == .Explicit_Denial else "positive"
}

@(private)
polarity_parse :: proc(s: string) -> Assertion_Polarity {
	if s == "explicit_denial" do return .Explicit_Denial
	return .Positive
}

@(private)
corr_canonical_key :: proc(c: Observation_Correspondence_Key, allocator := context.allocator) -> string {
	return fmt.aprintf(
		"%s|%s|%s|%s|%s|%s|%s",
		c.scope,
		c.identity_label,
		c.role,
		c.predicate,
		c.branch_id if c.has_branch_id else "",
		c.holder_id if c.has_holder_id else "",
		modality_str(c.modality),
		allocator = allocator,
	)
}

@(private)
corr_scope_prefix :: proc(c: Observation_Correspondence_Key, allocator := context.allocator) -> string {
	return fmt.aprintf(
		"%s|%s|%s|%s|%s|%s|",
		c.scope,
		c.identity_label,
		c.role,
		c.predicate,
		c.branch_id if c.has_branch_id else "",
		c.holder_id if c.has_holder_id else "",
		allocator = allocator,
	)
}

@(private)
valid_time_overlap :: proc(
	has_s1: bool, s1: i64, has_e1: bool, e1: i64,
	has_s2: bool, s2: i64, has_e2: bool, e2: i64,
) -> bool {
	if (!has_s1 && !has_e1) || (!has_s2 && !has_e2) do return true
	lo1 := s1 if has_s1 else min(i64)
	hi1 := e1 if has_e1 else max(i64)
	lo2 := s2 if has_s2 else min(i64)
	hi2 := e2 if has_e2 else max(i64)
	return lo1 < hi2 && lo2 < hi1
}

@(private)
record_valid_bounds :: proc(db: ^kv.SQLite3_DB, phys: string, rev_id: string) -> (has_s: bool, s_val: i64, has_e: bool, e_val: i64) {
	stmt: ^kv.SQLite3_Stmt
	sql: cstring = "SELECT lower_bound, upper_bound FROM temporal_coordinate WHERE resource_id=?1 AND revision_id=?2 AND axis='event_valid' LIMIT 1;"
	if kv.sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != kv.SQLITE_OK do return false, 0, false, 0
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, phys)
	kv.bc1_bind_text(stmt, 2, rev_id)
	if kv.sqlite3_step(stmt) != kv.SQLITE_ROW do return false, 0, false, 0
	if kv.sqlite3_column_type(stmt, 0) != 5 {
		has_s = true
		s_val = i64(kv.sqlite3_column_int64(stmt, 0))
	}
	if kv.sqlite3_column_type(stmt, 1) != 5 {
		has_e = true
		e_val = i64(kv.sqlite3_column_int64(stmt, 1))
	}
	return has_s, s_val, has_e, e_val
}

@(private)
next_revision_id_for_key :: proc(db: ^kv.SQLite3_DB, k: Record_Key, prefix: string, allocator := context.allocator) -> string {
	phys := physical_id(k, context.allocator)
	defer delete(phys)
	stmt: ^kv.SQLite3_Stmt
	if kv.sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM revision WHERE resource_id=?1;", -1, &stmt, nil) != kv.SQLITE_OK {
		return fmt.aprintf("%s-%s-1", prefix, k.local_id, allocator = allocator)
	}
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, phys)
	cnt: i64 = 0
	if kv.sqlite3_step(stmt) == kv.SQLITE_ROW do cnt = i64(kv.sqlite3_column_int64(stmt, 0))
	return fmt.aprintf("%s-%s-%d", prefix, k.local_id, cnt + 1, allocator = allocator)
}

@(private)
build_observation_mutation :: proc(
	domain_id: string,
	local_id: string,
	rev_id: string,
	expected_rev: string,
	has_expected: bool,
	owner: string,
	input: Observation_Input,
	lifecycle: Lifecycle = .Proposed,
) -> (Record_Mutation, []u8, string, string, []Temporal_Coordinate, []Source_Binding) {
	ckey := corr_canonical_key(input.correspondence, context.allocator)
	payload_b := strings.builder_make(0, 256, context.allocator)
	strings.write_string(&payload_b, input.statement_text)
	payload_bytes := payload_b.buf[:] // caller owns & deletes

	prop_line := fmt.aprintf("%s|%s|%s", input.correspondence.predicate, input.correspondence.value, polarity_str(input.correspondence.polarity), allocator = context.allocator)

	mut := Record_Mutation{
		key                          = Record_Key{domain_id = domain_id, local_id = local_id},
		expected_current_revision_id = expected_rev,
		has_expected_current         = has_expected,
		revision_id                  = rev_id,
		format_id                    = "text/plain",
		schema_id                    = "orraea/observation-v1",
		payload                      = payload_bytes,
		envelope = Record_Envelope{
			schema_version         = 1,
			lifecycle              = lifecycle,
			access_tier            = input.access_tier,
			owner_principal_id     = owner,
			branch_id              = input.correspondence.branch_id,
			has_branch_id          = input.correspondence.has_branch_id,
			title                  = input.title,
			authority_evidence     = input.authority_evidence,
			has_authority_evidence = input.has_authority_evidence,
			authority_rationale    = input.rationale,
			has_authority_rationale = len(input.rationale) > 0,
			family_data = Family_Data{
				family             = .Observation,
				kind_label         = "witness",
				scope              = input.correspondence.scope,
				has_scope          = len(input.correspondence.scope) > 0,
				canonical_label    = input.correspondence.identity_label,
				role               = input.correspondence.role,
				proposition        = prop_line,
				polarity           = polarity_str(input.correspondence.polarity),
				layer              = modality_str(input.correspondence.modality),
				holder             = input.correspondence.holder_id,
				has_holder         = input.correspondence.has_holder_id,
				disclosure_ordinal = input.correspondence.disclosure_ordinal,
				has_disclosure_ord = input.correspondence.has_disclosure_ord,
				branch_id          = input.correspondence.branch_id,
				has_branch_id      = input.correspondence.has_branch_id,
				value              = input.correspondence.value,
				has_value          = true,
				canonical_key      = ckey,
				has_canonical_key  = true,
				external_key       = input.witness_origin_id,
				has_external_key   = len(input.witness_origin_id) > 0,
				witness_ref        = input.source_ref,
				has_witness_ref    = input.has_source_ref,
			},
		},
	}

	tcs := make([dynamic]Temporal_Coordinate, 0, 2, context.allocator)
	if input.has_event_valid_start || input.has_event_valid_end {
		append(&tcs, Temporal_Coordinate{
			coordinate_id   = fmt.aprintf("tc-valid-%s-%s", local_id, rev_id, allocator = context.allocator),
			axis            = .Event_Valid,
			calendar_id     = "unix_ms",
			precision       = .Interval,
			lower_bound     = input.event_valid_start_ms,
			has_lower_bound = input.has_event_valid_start,
			upper_bound     = input.event_valid_end_ms,
			has_upper_bound = input.has_event_valid_end,
			branch_id       = input.correspondence.branch_id,
			has_branch_id   = input.correspondence.has_branch_id,
		})
	}
	append(&tcs, Temporal_Coordinate{
		coordinate_id      = fmt.aprintf("tc-rec-%s-%s", local_id, rev_id, allocator = context.allocator),
		axis               = .Recorded,
		calendar_id        = "unix_ms",
		precision          = .Millisecond,
		lower_bound        = input.recorded_unix_ms,
		has_lower_bound    = true,
		upper_bound        = input.recorded_unix_ms,
		has_upper_bound    = true,
		branch_id          = input.correspondence.branch_id,
		has_branch_id      = input.correspondence.has_branch_id,
		disclosure_ordinal = input.correspondence.disclosure_ordinal,
		has_disclosure_ord = input.correspondence.has_disclosure_ord,
	})
	mut.temporal_coordinates = tcs[:]

	sbs: []Source_Binding
	if input.has_source_ref && input.has_source_span {
		sbs = make([]Source_Binding, 1, context.allocator)
		sbs[0] = Source_Binding{
			binding_id      = fmt.aprintf("sb-%s-%s", local_id, rev_id, allocator = context.allocator),
			source          = input.source_ref,
			coordinate_kind = .Utf8_Bytes,
			byte_start      = input.source_span_start,
			byte_end        = input.source_span_end,
			evidence_role   = "witness_span",
		}
		mut.source_bindings = sbs
	}
	return mut, payload_bytes, ckey, prop_line, tcs[:], sbs
}

@(private)
cleanup_obs_mutation_temps :: proc(payload_bytes: []u8, ckey: string, prop_line: string, tcs: []Temporal_Coordinate, sbs: []Source_Binding) {
	delete(payload_bytes)
	delete(ckey)
	delete(prop_line)
	for &tc in tcs do delete(tc.coordinate_id)
	delete(tcs)
	for &sb in sbs do delete(sb.binding_id)
	delete(sbs)
}

consolidate_observation :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	domain_id: string,
	input: Observation_Input,
	allocator := context.allocator,
) -> (Consolidation_Receipt, Memory_Error) {
	t0 := time.tick_now()
	if s == nil || s.db == nil || !validate_actor(actor) || !valid_id(domain_id) || !valid_id(input.local_id) {
		return {}, .Invalid_Input
	}
	if len(strings.trim_space(input.title)) == 0 || !valid_id(input.idempotency_key) {
		return {}, .Invalid_Input
	}
	if werr := can_actor_write(s, actor, domain_id); werr != .None do return {}, werr

	rec_key := Record_Key{domain_id = domain_id, local_id = input.local_id}
	if input.has_target_ref {
		trec, terr := read_record(s, actor, input.target_ref, context.allocator)
		if terr != .None {
			if terr == .Permission_Denied || terr == .Resource_Not_Found || terr == .Revision_Not_Found || terr == .Typed_Record_Not_Found {
				elapsed := u64(time.duration_microseconds(time.tick_since(t0)))
				return Consolidation_Receipt{
					receipt_id     = fmt.aprintf("cons-%s", input.idempotency_key, allocator = allocator),
					domain_id      = strings.clone(domain_id, allocator),
					outcome        = .Unavailable,
					detail         = strings.clone("target revision is unavailable or unauthorized", allocator),
					elapsed_micros = elapsed,
				}, .None
			}
			return {}, terr
		}
		stored_record_destroy(&trec, context.allocator)
	}

	// Explicit Force_Unresolved
	if input.intent == .Force_Unresolved {
		rev_id := next_revision_id_for_key(s.db, rec_key, "obs", context.allocator)
		defer delete(rev_id)
		commit_id := fmt.aprintf("cons-unres-%s", input.idempotency_key, allocator = context.allocator)
		defer delete(commit_id)
		mut, pb, ckey, prop, tcs, sbs := build_observation_mutation(domain_id, input.local_id, rev_id, "", false, actor.principal_id, input, .Working)
		defer cleanup_obs_mutation_temps(pb, ckey, prop, tcs, sbs)
		muts := [1]Record_Mutation{mut}
		crec, perr := publish(s, actor, Typed_Change_Set{commit_id = commit_id, idempotency_key = input.idempotency_key, records = muts[:]})
		if perr != .None do return {}, perr
		commit_receipt_destroy(&crec)
		return Consolidation_Receipt{
			receipt_id        = fmt.aprintf("cons-%s", input.idempotency_key, allocator = allocator),
			domain_id         = strings.clone(domain_id, allocator),
			outcome           = .Unresolved,
			resulting_ref     = Record_Ref{key = clone_record_key(rec_key, allocator), revision_id = strings.clone(rev_id, allocator)},
			has_resulting_ref = true,
			detail            = strings.clone("recorded unresolved observation pending clarification", allocator),
			elapsed_micros    = u64(time.duration_microseconds(time.tick_since(t0))),
		}, .None
	}

	// Explicit Withdrawal (non-destructive: creates Withdrawn revision keeping history intact!)
	if input.intent == .Explicit_Withdrawal {
		if !input.has_target_ref || len(strings.trim_space(input.rationale)) == 0 do return {}, .Invalid_Input
		cur_t, cerr := read_current(s, actor, input.target_ref.key, context.allocator)
		if cerr != .None {
			return Consolidation_Receipt{
				receipt_id     = fmt.aprintf("cons-%s", input.idempotency_key, allocator = allocator),
				domain_id      = strings.clone(domain_id, allocator),
				outcome        = .Unavailable,
				detail         = strings.clone("target inaccessible for withdrawal", allocator),
				elapsed_micros = u64(time.duration_microseconds(time.tick_since(t0))),
			}, .None
		}
		defer stored_record_destroy(&cur_t, context.allocator)

		w_rev := next_revision_id_for_key(s.db, cur_t.key, "withdraw", context.allocator)
		defer delete(w_rev)
		commit_id := fmt.aprintf("cons-wd-%s", input.idempotency_key, allocator = context.allocator)
		defer delete(commit_id)

		env := cur_t.envelope
		env.lifecycle = .Withdrawn
		env.authority_rationale = input.rationale
		env.has_authority_rationale = true
		if input.has_authority_evidence {
			env.authority_evidence = input.authority_evidence
			env.has_authority_evidence = true
		}
		wmut := Record_Mutation{
			key                          = cur_t.key,
			expected_current_revision_id = cur_t.revision_id,
			has_expected_current         = true,
			revision_id                  = w_rev,
			format_id                    = cur_t.format_id,
			schema_id                    = cur_t.schema_id,
			payload                      = cur_t.payload,
			envelope                     = env,
		}
		muts := [1]Record_Mutation{wmut}
		crec, perr := publish(s, actor, Typed_Change_Set{commit_id = commit_id, idempotency_key = input.idempotency_key, records = muts[:]})
		if perr != .None do return {}, perr
		commit_receipt_destroy(&crec)

		pres := make([]Record_Ref, 1, allocator)
		pres[0] = clone_record_ref(input.target_ref, allocator)
		return Consolidation_Receipt{
			receipt_id                = fmt.aprintf("cons-%s", input.idempotency_key, allocator = allocator),
			domain_id                 = strings.clone(domain_id, allocator),
			outcome                   = .Withdrawal,
			resulting_ref             = Record_Ref{key = clone_record_key(cur_t.key, allocator), revision_id = strings.clone(w_rev, allocator)},
			has_resulting_ref         = true,
			preserved_historical_refs = pres,
			detail                    = strings.clone("target retired via non-destructive Withdrawn revision", allocator),
			elapsed_micros            = u64(time.duration_microseconds(time.tick_since(t0))),
		}, .None
	}

	// Explicit Correction / Supersession / Refinement
	if input.intent == .Explicit_Correction || input.intent == .Explicit_Supersession || input.intent == .Explicit_Refinement {
		if !input.has_target_ref do return {}, .Invalid_Input
		tcur, terr := read_current(s, actor, input.target_ref.key, context.allocator)
		if terr != .None {
			return Consolidation_Receipt{
				receipt_id     = fmt.aprintf("cons-%s", input.idempotency_key, allocator = allocator),
				domain_id      = strings.clone(domain_id, allocator),
				outcome        = .Unavailable,
				detail         = strings.clone("target unavailable", allocator),
				elapsed_micros = u64(time.duration_microseconds(time.tick_since(t0))),
			}, .None
		}
		defer stored_record_destroy(&tcur, context.allocator)

		// Check late-historical valid-time protection on Explicit_Supersession/Correction
		tphys := physical_id(tcur.key, context.allocator)
		hs2, s2, he2, e2 := record_valid_bounds(s.db, tphys, tcur.revision_id)
		delete(tphys)
		is_late_historical := (input.intent != .Explicit_Refinement) && input.has_event_valid_end && hs2 && (input.event_valid_end_ms <= s2)
		_ = he2; _ = e2

		new_rev := next_revision_id_for_key(s.db, rec_key, "obs", context.allocator)
		defer delete(new_rev)
		commit_id := fmt.aprintf("cons-exp-%s", input.idempotency_key, allocator = context.allocator)
		defer delete(commit_id)
		mut, pb, ckey, prop, tcs, sbs := build_observation_mutation(domain_id, input.local_id, new_rev, "", false, actor.principal_id, input, .Proposed)
		defer cleanup_obs_mutation_temps(pb, ckey, prop, tcs, sbs)

		pres := make([]Record_Ref, 1, allocator)
		pres[0] = clone_record_ref(Record_Ref{key = tcur.key, revision_id = tcur.revision_id}, allocator)

		if is_late_historical {
			// Do NOT overwrite or supersede newer head! Preserve newer head cleanly as active
			muts := [1]Record_Mutation{mut}
			rel_id := fmt.aprintf("rel-hist-%s", input.idempotency_key, allocator = context.allocator)
			defer delete(rel_id)
			rels := [1]Memory_Relation_Input{{
				relation_id   = rel_id,
				relation_kind = "precedes_in_valid_time",
				from          = Record_Ref{key = rec_key, revision_id = new_rev},
				to            = Record_Ref{key = tcur.key, revision_id = tcur.revision_id},
				rationale     = "late-arriving historical witness preserved alongside newer state",
			}}
			crec, perr := publish(s, actor, Typed_Change_Set{
				commit_id       = commit_id,
				idempotency_key = input.idempotency_key,
				records         = muts[:],
				relations       = rels[:],
			})
			if perr != .None {
				ref_slice_destroy(pres, allocator)
				return {}, perr
			}
			commit_receipt_destroy(&crec)
			return Consolidation_Receipt{
				receipt_id                = fmt.aprintf("cons-%s", input.idempotency_key, allocator = allocator),
				domain_id                 = strings.clone(domain_id, allocator),
				outcome                   = .New_Observation,
				resulting_ref             = Record_Ref{key = clone_record_key(rec_key, allocator), revision_id = strings.clone(new_rev, allocator)},
				has_resulting_ref         = true,
				preserved_historical_refs = pres,
				detail                    = strings.clone("late historical observation recorded without overwriting later state", allocator),
				elapsed_micros            = u64(time.duration_microseconds(time.tick_since(t0))),
			}, .None
		}

		if input.intent == .Explicit_Refinement {
			muts := [1]Record_Mutation{mut}
			rel_id := fmt.aprintf("rel-ref-%s", input.idempotency_key, allocator = context.allocator)
			defer delete(rel_id)
			rels := [1]Memory_Relation_Input{{
				relation_id   = rel_id,
				relation_kind = "refines",
				from          = Record_Ref{key = rec_key, revision_id = new_rev},
				to            = Record_Ref{key = tcur.key, revision_id = tcur.revision_id},
				rationale     = input.rationale if len(input.rationale) > 0 else "explicit refinement",
			}}
			crec, perr := publish(s, actor, Typed_Change_Set{
				commit_id       = commit_id,
				idempotency_key = input.idempotency_key,
				records         = muts[:],
				relations       = rels[:],
			})
			if perr != .None {
				ref_slice_destroy(pres, allocator)
				return {}, perr
			}
			commit_receipt_destroy(&crec)
			return Consolidation_Receipt{
				receipt_id                = fmt.aprintf("cons-%s", input.idempotency_key, allocator = allocator),
				domain_id                 = strings.clone(domain_id, allocator),
				outcome                   = .Refinement,
				resulting_ref             = Record_Ref{key = clone_record_key(rec_key, allocator), revision_id = strings.clone(new_rev, allocator)},
				has_resulting_ref         = true,
				preserved_historical_refs = pres,
				detail                    = strings.clone("recorded explicit refinement", allocator),
				elapsed_micros            = u64(time.duration_microseconds(time.tick_since(t0))),
			}, .None
		}

		// Explicit Supersession / Correction: mark target_ref.key as .Superseded in a new rev + link new obs
		sup_rev := next_revision_id_for_key(s.db, tcur.key, "sup", context.allocator)
		defer delete(sup_rev)
		tenv := tcur.envelope
		tenv.lifecycle = .Superseded
		tenv.authority_rationale = input.rationale if len(input.rationale) > 0 else "superseded by consolidation"
		tenv.has_authority_rationale = true
		sup_mut := Record_Mutation{
			key                          = tcur.key,
			expected_current_revision_id = tcur.revision_id,
			has_expected_current         = true,
			revision_id                  = sup_rev,
			format_id                    = tcur.format_id,
			schema_id                    = tcur.schema_id,
			payload                      = tcur.payload,
			envelope                     = tenv,
		}
		muts: [2]Record_Mutation
		rel_id := fmt.aprintf("rel-sup-%s", input.idempotency_key, allocator = context.allocator)
		defer delete(rel_id)
		rels := [1]Memory_Relation_Input{{
			relation_id   = rel_id,
			relation_kind = "supersedes",
			from          = Record_Ref{key = rec_key, revision_id = new_rev},
			to            = Record_Ref{key = tcur.key, revision_id = tcur.revision_id},
			rationale     = input.rationale if len(input.rationale) > 0 else "explicit supersession",
		}}
		if input.local_id == tcur.key.local_id {
			// Replacing same local_id directly as superseded-chain
			mut.expected_current_revision_id = tcur.revision_id
			mut.has_expected_current = true
			muts[0] = mut
			crec, perr := publish(s, actor, Typed_Change_Set{
				commit_id       = commit_id,
				idempotency_key = input.idempotency_key,
				records         = muts[:1],
				relations       = rels[:],
			})
			if perr != .None {
				ref_slice_destroy(pres, allocator)
				return {}, perr
			}
			commit_receipt_destroy(&crec)
		} else {
			muts[0] = sup_mut
			muts[1] = mut
			crec, perr := publish(s, actor, Typed_Change_Set{
				commit_id       = commit_id,
				idempotency_key = input.idempotency_key,
				records         = muts[:2],
				relations       = rels[:],
			})
			if perr != .None {
				ref_slice_destroy(pres, allocator)
				return {}, perr
			}
			commit_receipt_destroy(&crec)
		}
		return Consolidation_Receipt{
			receipt_id                = fmt.aprintf("cons-%s", input.idempotency_key, allocator = allocator),
			domain_id                 = strings.clone(domain_id, allocator),
			outcome                   = .Supersession,
			resulting_ref             = Record_Ref{key = clone_record_key(rec_key, allocator), revision_id = strings.clone(new_rev, allocator)},
			has_resulting_ref         = true,
			preserved_historical_refs = pres,
			detail                    = strings.clone("explicitly superseded prior observation while preserving immutable history", allocator),
			elapsed_micros            = u64(time.duration_microseconds(time.tick_since(t0))),
		}, .None
	}

	// Auto_Correspondence: scan active current observations in domain_id
	if len(strings.trim_space(input.correspondence.predicate)) == 0 || len(strings.trim_space(input.correspondence.value)) == 0 {
		// Unresolved due to missing correspondence predicate/value
		rev_id := next_revision_id_for_key(s.db, rec_key, "obs", context.allocator)
		defer delete(rev_id)
		commit_id := fmt.aprintf("cons-amb-%s", input.idempotency_key, allocator = context.allocator)
		defer delete(commit_id)
		mut, pb, ckey, prop, tcs, sbs := build_observation_mutation(domain_id, input.local_id, rev_id, "", false, actor.principal_id, input, .Working)
		defer cleanup_obs_mutation_temps(pb, ckey, prop, tcs, sbs)
		muts := [1]Record_Mutation{mut}
		crec, perr := publish(s, actor, Typed_Change_Set{commit_id = commit_id, idempotency_key = input.idempotency_key, records = muts[:]})
		if perr != .None do return {}, perr
		commit_receipt_destroy(&crec)
		return Consolidation_Receipt{
			receipt_id        = fmt.aprintf("cons-%s", input.idempotency_key, allocator = allocator),
			domain_id         = strings.clone(domain_id, allocator),
			outcome           = .Unresolved,
			resulting_ref     = Record_Ref{key = clone_record_key(rec_key, allocator), revision_id = strings.clone(rev_id, allocator)},
			has_resulting_ref = true,
			detail            = strings.clone("incomplete correspondence key recorded as unresolved", allocator),
			elapsed_micros    = u64(time.duration_microseconds(time.tick_since(t0))),
		}, .None
	}

	role, rerr := require_role(s, actor.principal_id, domain_id, {.Owner, .Custodian, .Editor, .Reader, .Agent})
	if rerr != .None do return {}, rerr

	target_prefix := corr_scope_prefix(input.correspondence, context.allocator)
	defer delete(target_prefix)

	stmt: ^kv.SQLite3_Stmt
	sql: cstring = `
		SELECT tr.resource_id, tr.revision_id, tr.access_tier, tr.owner_principal_id, tr.lifecycle, tr.family_data_json
		FROM typed_record tr
		JOIN resource r ON r.resource_id = tr.resource_id AND r.current_revision_id = tr.revision_id
		WHERE tr.domain_id = ?1 AND tr.family = 'observation' AND tr.lifecycle NOT IN ('withdrawn','superseded');`
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &stmt, nil) != kv.SQLITE_OK do return {}, .Sqlite_Failure
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, domain_id)

	Match_Kind :: enum { None, Exact_Dup, Restatement, Additional_Witness, Conflict }
	best_match := Match_Kind.None
	matched_phys := ""
	matched_rev  := ""
	defer { delete(matched_phys); delete(matched_rev) }

	for kv.sqlite3_step(stmt) == kv.SQLITE_ROW {
		tier_s := kv.bc1_col_string(stmt, 2, context.allocator)
		owner  := kv.bc1_col_string(stmt, 3, context.allocator)
		tier, _ := access_tier_parse(tier_s)
		vis := authorize_artifact_visibility(role, actor, tier, owner)
		delete(tier_s); delete(owner)
		if !vis do continue

		phys := kv.bc1_col_string(stmt, 0, context.allocator)
		rev  := kv.bc1_col_string(stmt, 1, context.allocator)
		env_s := kv.bc1_col_string(stmt, 5, context.allocator)
		env, ok_env := decode_record_envelope_json(env_s, context.allocator)
		delete(env_s)
		if !ok_env {
			delete(phys); delete(rev)
			continue
		}

		// Compare branch + holder + scope + identity + role + predicate
		ex_ck := env.family_data.canonical_key
		if !strings.has_prefix(ex_ck, target_prefix) {
			record_envelope_destroy(&env, context.allocator)
			delete(phys); delete(rev)
			continue
		}

		// Valid-time disjointness -> not the same concurrent state!
		hs2, s2, he2, e2 := record_valid_bounds(s.db, phys, rev)
		if !valid_time_overlap(input.has_event_valid_start, input.event_valid_start_ms, input.has_event_valid_end, input.event_valid_end_ms, hs2, s2, he2, e2) {
			record_envelope_destroy(&env, context.allocator)
			delete(phys); delete(rev)
			continue
		}

		ex_mod := modality_parse(env.family_data.layer)
		ex_pol := polarity_parse(env.family_data.polarity)
		ex_val := env.family_data.value
		ex_wit := env.family_data.external_key

		// Hypothetical / Quoted observations never auto-conflict or auto-merge with Established assertions
		if ex_mod != input.correspondence.modality {
			record_envelope_destroy(&env, context.allocator)
			delete(phys); delete(rev)
			continue
		}

		if ex_val == input.correspondence.value && ex_pol == input.correspondence.polarity {
			if ex_wit == input.witness_origin_id && len(ex_wit) > 0 {
				// Compare payload text to distinguish Duplicate vs Restatement
				rk_tmp, ok_tmp := split_physical(phys, context.allocator)
				same_text := false
				if ok_tmp {
					rec_tmp, rt_err := read_record(s, actor, Record_Ref{key = rk_tmp, revision_id = rev}, context.allocator)
					if rt_err == .None {
						same_text = string(rec_tmp.payload) == input.statement_text
						stored_record_destroy(&rec_tmp, context.allocator)
					}
					record_key_destroy(&rk_tmp, context.allocator)
				}
				if same_text {
					best_match = .Exact_Dup
					delete(matched_phys); delete(matched_rev)
					matched_phys = phys; matched_rev = rev
					record_envelope_destroy(&env, context.allocator)
					break
				} else if best_match == .None {
					best_match = .Restatement
					matched_phys = phys; matched_rev = rev
				} else {
					delete(phys); delete(rev)
				}
			} else if best_match == .None || best_match == .Restatement {
				best_match = .Additional_Witness
				delete(matched_phys); delete(matched_rev)
				matched_phys = phys; matched_rev = rev
			} else {
				delete(phys); delete(rev)
			}
		} else if input.correspondence.modality == .Established {
			// Overlapping Established assertion with different value or opposite polarity -> Conflict!
			best_match = .Conflict
			delete(matched_phys); delete(matched_rev)
			matched_phys = phys; matched_rev = rev
			record_envelope_destroy(&env, context.allocator)
			break
		} else {
			delete(phys); delete(rev)
		}
		record_envelope_destroy(&env, context.allocator)
	}

	if best_match == .Exact_Dup {
		rk_m, _ := split_physical(matched_phys, allocator)
		matches := make([]Record_Ref, 1, allocator)
		matches[0] = Record_Ref{key = rk_m, revision_id = strings.clone(matched_rev, allocator)}
		return Consolidation_Receipt{
			receipt_id            = fmt.aprintf("cons-%s", input.idempotency_key, allocator = allocator),
			domain_id             = strings.clone(domain_id, allocator),
			outcome               = .Duplicate,
			resulting_ref         = Record_Ref{key = clone_record_key(rk_m, allocator), revision_id = strings.clone(matched_rev, allocator)},
			has_resulting_ref     = true,
			matched_existing_refs = matches,
			detail                = strings.clone("identical witness and statement suppressed as duplicate", allocator),
			elapsed_micros        = u64(time.duration_microseconds(time.tick_since(t0))),
		}, .None
	}

	new_rev := next_revision_id_for_key(s.db, rec_key, "obs", context.allocator)
	defer delete(new_rev)
	commit_id := fmt.aprintf("cons-auto-%s", input.idempotency_key, allocator = context.allocator)
	defer delete(commit_id)
	mut, pb, ckey, prop, tcs, sbs := build_observation_mutation(domain_id, input.local_id, new_rev, "", false, actor.principal_id, input, .Proposed)
	defer cleanup_obs_mutation_temps(pb, ckey, prop, tcs, sbs)

	if best_match == .None {
		muts := [1]Record_Mutation{mut}
		crec, perr := publish(s, actor, Typed_Change_Set{commit_id = commit_id, idempotency_key = input.idempotency_key, records = muts[:]})
		if perr != .None do return {}, perr
		commit_receipt_destroy(&crec)
		return Consolidation_Receipt{
			receipt_id        = fmt.aprintf("cons-%s", input.idempotency_key, allocator = allocator),
			domain_id         = strings.clone(domain_id, allocator),
			outcome           = .New_Observation,
			resulting_ref     = Record_Ref{key = clone_record_key(rec_key, allocator), revision_id = strings.clone(new_rev, allocator)},
			has_resulting_ref = true,
			detail            = strings.clone("admitted new observation", allocator),
			elapsed_micros    = u64(time.duration_microseconds(time.tick_since(t0))),
		}, .None
	}

	rk_m, _ := split_physical(matched_phys, context.allocator)
	defer record_key_destroy(&rk_m, context.allocator)
	mref := Record_Ref{key = rk_m, revision_id = matched_rev}

	if best_match == .Restatement || best_match == .Additional_Witness {
		rel_kind := "restates" if best_match == .Restatement else "corroborates"
		rel_id := fmt.aprintf("rel-%s-%s", rel_kind, input.idempotency_key, allocator = context.allocator)
		defer delete(rel_id)
		rels := [1]Memory_Relation_Input{{
			relation_id   = rel_id,
			relation_kind = rel_kind,
			from          = Record_Ref{key = rec_key, revision_id = new_rev},
			to            = mref,
			rationale     = "correspondence match",
		}}
		muts := [1]Record_Mutation{mut}
		crec, perr := publish(s, actor, Typed_Change_Set{
			commit_id       = commit_id,
			idempotency_key = input.idempotency_key,
			records         = muts[:],
			relations       = rels[:],
		})
		if perr != .None do return {}, perr
		commit_receipt_destroy(&crec)

		matches := make([]Record_Ref, 1, allocator)
		matches[0] = clone_record_ref(mref, allocator)
		return Consolidation_Receipt{
			receipt_id            = fmt.aprintf("cons-%s", input.idempotency_key, allocator = allocator),
			domain_id             = strings.clone(domain_id, allocator),
			outcome               = .Restatement if best_match == .Restatement else .Additional_Witness,
			resulting_ref         = Record_Ref{key = clone_record_key(rec_key, allocator), revision_id = strings.clone(new_rev, allocator)},
			has_resulting_ref     = true,
			matched_existing_refs = matches,
			detail                = strings.clone("recorded corroborating or restatement witness preserving distinct origin", allocator),
			elapsed_micros        = u64(time.duration_microseconds(time.tick_since(t0))),
		}, .None
	}

	// Conflict! Publish observation + explicit epistemic Conflict record preserving both!
	conf_local := fmt.aprintf("conflict-%s-%s", input.local_id, input.idempotency_key, allocator = context.allocator)
	defer delete(conf_local)
	conf_rev := fmt.aprintf("conf-r1-%s", input.idempotency_key, allocator = context.allocator)
	defer delete(conf_rev)
	conf_key := Record_Key{domain_id = domain_id, local_id = conf_local}
	conf_pay := fmt.aprintf("Conflict on %s: new=%s vs existing=%s:%s", input.correspondence.predicate, input.correspondence.value, rk_m.local_id, matched_rev, allocator = context.allocator)
	defer delete(conf_pay)
	conf_mut := Record_Mutation{
		key         = conf_key,
		revision_id = conf_rev,
		format_id   = "text/plain",
		schema_id   = "orraea/conflict-v1",
		payload     = transmute([]u8)conf_pay,
		envelope = Record_Envelope{
			schema_version     = 1,
			lifecycle          = .Working,
			access_tier        = input.access_tier,
			owner_principal_id = actor.principal_id,
			branch_id          = input.correspondence.branch_id,
			has_branch_id      = input.correspondence.has_branch_id,
			title              = "Epistemic correspondence conflict",
			family_data = Family_Data{
				family      = .Epistemic,
				kind_label  = "conflict",
				proposition = prop,
				layer       = "established",
				branch_id   = input.correspondence.branch_id,
				has_branch_id = input.correspondence.has_branch_id,
			},
		},
	}
	muts := [2]Record_Mutation{mut, conf_mut}
	r1_id := fmt.aprintf("rel-conf-a-%s", input.idempotency_key, allocator = context.allocator)
	r2_id := fmt.aprintf("rel-conf-b-%s", input.idempotency_key, allocator = context.allocator)
	defer { delete(r1_id); delete(r2_id) }
	rels := [2]Memory_Relation_Input{
		{
			relation_id   = r1_id,
			relation_kind = "conflicts_with",
			from          = Record_Ref{key = conf_key, revision_id = conf_rev},
			to            = Record_Ref{key = rec_key, revision_id = new_rev},
			rationale     = "incompatible correspondence value/polarity",
		},
		{
			relation_id   = r2_id,
			relation_kind = "conflicts_with",
			from          = Record_Ref{key = conf_key, revision_id = conf_rev},
			to            = mref,
			rationale     = "incompatible correspondence value/polarity",
		},
	}
	crec, perr := publish(s, actor, Typed_Change_Set{
		commit_id       = commit_id,
		idempotency_key = input.idempotency_key,
		records         = muts[:],
		relations       = rels[:],
	})
	if perr != .None do return {}, perr
	commit_receipt_destroy(&crec)

	confs := make([]Record_Ref, 2, allocator)
	confs[0] = clone_record_ref(mref, allocator)
	confs[1] = Record_Ref{key = clone_record_key(conf_key, allocator), revision_id = strings.clone(conf_rev, allocator)}
	return Consolidation_Receipt{
		receipt_id        = fmt.aprintf("cons-%s", input.idempotency_key, allocator = allocator),
		domain_id         = strings.clone(domain_id, allocator),
		outcome           = .Conflict,
		resulting_ref     = Record_Ref{key = clone_record_key(rec_key, allocator), revision_id = strings.clone(new_rev, allocator)},
		has_resulting_ref = true,
		conflict_refs     = confs,
		detail            = strings.clone("conflicting established assertion recorded without silent overwrite", allocator),
		elapsed_micros    = u64(time.duration_microseconds(time.tick_since(t0))),
	}, .None
}

inspect_consolidation :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	obs_ref: Record_Ref,
	allocator := context.allocator,
) -> (Record_Inspection, Memory_Error) {
	return inspect_record(s, actor, obs_ref, allocator)
}

package orraea_memory

import "core:encoding/json"
import "core:fmt"
import "core:strings"
import "core:time"
import kv "../../kitsune-vault/src"

// ── Living Mind: OR-of-AND Evidence, Negative Absence & Reactive Revalidation ─

justification_eval_destroy :: proc(j: ^Justification_Evaluation, allocator := context.allocator) {
	if j == nil do return
	record_ref_destroy(&j.justification_ref, allocator)
	ref_slice_destroy(j.missing_or_withdrawn_premises, allocator)
	for &nc in j.negative_checks do delete(nc.predicate, allocator)
	delete(j.negative_checks, allocator)
	j^ = {}
}

claim_eval_report_destroy :: proc(r: ^Claim_Evaluation_Report, allocator := context.allocator) {
	if r == nil do return
	record_ref_destroy(&r.claim_ref, allocator)
	for &jg in r.justification_groups do justification_eval_destroy(&jg, allocator)
	delete(r.justification_groups, allocator)
	delete(r.input_digest, allocator)
	r^ = {}
}

claim_eval_reports_destroy :: proc(arr: []Claim_Evaluation_Report, allocator := context.allocator) {
	for &r in arr do claim_eval_report_destroy(&r, allocator)
	delete(arr, allocator)
}

revalidation_receipt_destroy :: proc(r: ^Revalidation_Receipt, allocator := context.allocator) {
	if r == nil do return
	record_key_destroy(&r.trigger_key, allocator)
	for &k in r.dirty_keys do record_key_destroy(&k, allocator)
	delete(r.dirty_keys, allocator)
	claim_eval_reports_destroy(r.recomputed_claims, allocator)
	str_slice_destroy(r.stale_marked_artifacts, allocator)
	r^ = {}
}

@(private)
jpol_str :: proc(p: Justification_Polarity) -> string {
	return "opposes" if p == .Opposes else "supports"
}

@(private)
jpol_parse :: proc(s: string) -> Justification_Polarity {
	return .Opposes if s == "opposes" else .Supports
}

@(private)
encode_justification_payload :: proc(g: Justification_Group_Input, allocator := context.allocator) -> []u8 {
	b := strings.builder_make(0, 512, allocator)
	strings.write_string(&b, `{"polarity":`)
	json_write_str(&b, jpol_str(g.polarity))
	strings.write_string(&b, `,"rationale":`)
	json_write_str(&b, g.rationale)
	strings.write_string(&b, `,"negative_deps":[`)
	for nd, i in g.negative_deps {
		if i > 0 do strings.write_byte(&b, ',')
		strings.write_string(&b, `{"scope_tag":`)
		json_write_str(&b, nd.scope_tag)
		strings.write_string(&b, `,"has_target_family":`)
		strings.write_string(&b, "true" if nd.has_target_family else "false")
		strings.write_string(&b, `,"target_family":`)
		json_write_str(&b, family_str(nd.target_family))
		strings.write_string(&b, `,"predicate":`)
		json_write_str(&b, nd.predicate)
		strings.write_string(&b, `,"excluded_marker":`)
		json_write_str(&b, nd.excluded_marker)
		fmt.sbprintf(&b, `,"expected_count":%d,"policy_version":%d`, nd.expected_count, nd.policy_version)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "]}")
	return b.buf[:]
}

@(private)
decode_justification_neg_deps :: proc(raw: []u8, allocator := context.allocator) -> ([]Negative_Dependency_Spec, bool) {
	if len(raw) == 0 do return nil, true
	val, err := json.parse(raw, .JSON, false, context.allocator)
	if err != .None do return nil, false
	defer json.destroy_value(val)
	root, ok_r := val.(json.Object)
	if !ok_r do return nil, false
	arr_v, has_arr := root["negative_deps"]
	if !has_arr do return nil, true
	arr, ok_arr := arr_v.(json.Array)
	if !ok_arr || len(arr) == 0 do return nil, true

	out := make([]Negative_Dependency_Spec, len(arr), allocator)
	for item, i in arr {
		obj, ok_o := item.(json.Object)
		if !ok_o {
			for k in 0 ..< i {
				delete(out[k].scope_tag, allocator)
				delete(out[k].predicate, allocator)
				delete(out[k].excluded_marker, allocator)
			}
			delete(out, allocator)
			return nil, false
		}
		tf_s := jv_str_default(obj, "target_family", context.allocator)
		tf, _ := family_parse(tf_s)
		delete(tf_s)
		ec, _ := jv_i64(obj, "expected_count")
		pv, ok_pv := jv_i64(obj, "policy_version")
		out[i] = Negative_Dependency_Spec{
			scope_tag         = jv_str_default(obj, "scope_tag", allocator),
			target_family     = tf,
			has_target_family = jv_bool(obj, "has_target_family"),
			predicate         = jv_str_default(obj, "predicate", allocator),
			excluded_marker   = jv_str_default(obj, "excluded_marker", allocator),
			expected_count    = ec,
			policy_version    = pv if ok_pv else 1,
		}
	}
	return out, true
}

@(private)
neg_specs_destroy :: proc(arr: []Negative_Dependency_Spec, allocator := context.allocator) {
	for &nd in arr {
		delete(nd.scope_tag, allocator)
		delete(nd.predicate, allocator)
		delete(nd.excluded_marker, allocator)
	}
	delete(arr, allocator)
}

publish_claim :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	domain_id: string,
	local_id: string,
	revision_id: string,
	title: string,
	proposition: string,
	polarity: string,
	layer: string,
	access_tier: Access_Tier,
	holder: string,
	has_holder: bool,
	commit_id: string,
	idempotency_key: string,
	allocator := context.allocator,
) -> (Record_Ref, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) || !valid_id(domain_id) || !valid_id(local_id) || !valid_id(revision_id) {
		return {}, .Invalid_Input
	}
	if len(strings.trim_space(title)) == 0 || len(strings.trim_space(proposition)) == 0 {
		return {}, .Invalid_Input
	}
	key := Record_Key{domain_id = domain_id, local_id = local_id}
	mut := Record_Mutation{
		key         = key,
		revision_id = revision_id,
		format_id   = "text/plain",
		schema_id   = "orraea/claim-v1",
		payload     = transmute([]u8)proposition,
		envelope = Record_Envelope{
			schema_version     = 1,
			lifecycle          = .Working,
			access_tier        = access_tier,
			owner_principal_id = actor.principal_id,
			title              = title,
			family_data = Family_Data{
				family      = .Epistemic,
				kind_label  = "claim",
				proposition = proposition,
				polarity    = polarity,
				layer       = layer,
				holder      = holder,
				has_holder  = has_holder,
			},
		},
	}
	muts := [1]Record_Mutation{mut}
	crec, err := publish(s, actor, Typed_Change_Set{commit_id = commit_id, idempotency_key = idempotency_key, records = muts[:]})
	if err != .None do return {}, err
	commit_receipt_destroy(&crec)

	// Register in maintained_artifact_state as Unknown initially
	ma := Maintained_Artifact_Record{
		artifact_key         = fmt.aprintf("claim:%s:%s", domain_id, local_id, allocator = context.allocator),
		domain_id            = domain_id,
		key                  = key,
		revision_id          = revision_id,
		artifact_kind        = "claim",
		maintenance_state    = .Current,
		evidential_state     = .Unknown,
		has_evidential_state = true,
		input_digest         = "",
		access_tier          = access_tier,
		owner_principal_id   = actor.principal_id,
		updated_unix_ms      = now_unix_ms(),
		commit_id            = commit_id,
	}
	defer delete(ma.artifact_key)
	_ = upsert_maintained_artifact_cas(s, actor, ma, false, "")

	return Record_Ref{key = clone_record_key(key, allocator), revision_id = strings.clone(revision_id, allocator)}, .None
}

@(private)
claim_reaches_target :: proc(s: ^Memory_Store, actor: Request_Actor, start_key: Record_Key, forbidden_key: Record_Key) -> bool {
	if start_key.domain_id == forbidden_key.domain_id && start_key.local_id == forbidden_key.local_id {
		return true
	}
	visited := make(map[string]struct{}, 32, context.allocator)
	defer {
		for k in visited do delete(k)
		delete(visited)
	}
	queue := make([dynamic]Record_Key, 0, 16, context.allocator)
	defer {
		for &qk in queue do record_key_destroy(&qk, context.allocator)
		delete(queue)
	}
	append(&queue, clone_record_key(start_key, context.allocator))

	head := 0
	for head < len(queue) {
		cur := queue[head]
		head += 1
		pk := physical_id(cur, context.allocator)
		if pk in visited {
			delete(pk)
			continue
		}
		visited[pk] = struct{}{}

		// Active outgoing edges from cur (either direct edges or justification->claim/premise edges)
		cur_rev := ""
		stmt: ^kv.SQLite3_Stmt
		if kv.sqlite3_prepare_v2(s.db, "SELECT current_revision_id FROM resource WHERE resource_id=?1;", -1, &stmt, nil) == kv.SQLITE_OK {
			kv.bc1_bind_text(stmt, 1, pk)
			if kv.sqlite3_step(stmt) == kv.SQLITE_ROW {
				cur_rev = kv.bc1_col_string(stmt, 0, context.allocator)
			}
			kv.sqlite3_finalize(stmt)
		}
		if cur_rev != "" {
			edges, err := list_dependencies_of(s, actor, Record_Ref{key = cur, revision_id = cur_rev}, context.allocator)
			delete(cur_rev)
			if err == .None {
				for e in edges {
					if e.has_target_key && e.active {
						if e.target_key.domain_id == forbidden_key.domain_id && e.target_key.local_id == forbidden_key.local_id {
							dep_edges_destroy(edges, context.allocator)
							return true
						}
						append(&queue, clone_record_key(e.target_key, context.allocator))
					}
				}
				dep_edges_destroy(edges, context.allocator)
			}
		} else {
			delete(cur_rev)
		}
	}
	return false
}

evaluate_negative_absence :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	domain_id: string,
	spec: Negative_Dependency_Spec,
) -> Negative_Check_Result {
	res := Negative_Check_Result{predicate = strings.clone(spec.predicate, context.allocator), state = .Invalidated_By_Record}
	if s == nil || s.db == nil || !validate_actor(actor) || !valid_id(domain_id) {
		res.state = .Incomplete_Or_Unavailable
		return res
	}
	if actor.domain_id != domain_id {
		if err := check_cross_domain_grant(s, actor, actor.domain_id, domain_id, "read"); err != .None {
			res.state = .Permission_Denied
			return res
		}
	}
	role, rerr := require_role(s, actor.principal_id, domain_id, {.Owner, .Custodian, .Editor, .Reader, .Agent})
	if rerr != .None {
		res.state = .Permission_Denied
		return res
	}

	stmt: ^kv.SQLite3_Stmt
	sql: cstring = `
		SELECT tr.resource_id, tr.revision_id, tr.family, tr.lifecycle, tr.access_tier, tr.owner_principal_id, tr.title, tr.family_data_json
		FROM typed_record tr
		JOIN resource r ON r.resource_id = tr.resource_id AND r.current_revision_id = tr.revision_id
		WHERE tr.domain_id = ?1 AND tr.lifecycle NOT IN ('withdrawn','superseded');`
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &stmt, nil) != kv.SQLITE_OK {
		res.state = .Incomplete_Or_Unavailable
		return res
	}
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, domain_id)

	found_count: i64 = 0
	hidden_barrier := false
	for kv.sqlite3_step(stmt) == kv.SQLITE_ROW {
		fam_s := kv.bc1_col_string(stmt, 2, context.allocator)
		fam, _ := family_parse(fam_s)
		delete(fam_s)
		if spec.has_target_family && fam != spec.target_family do continue

		tier_s := kv.bc1_col_string(stmt, 4, context.allocator)
		owner  := kv.bc1_col_string(stmt, 5, context.allocator)
		tier, _ := access_tier_parse(tier_s)
		vis := authorize_artifact_visibility(role, actor, tier, owner)
		delete(tier_s); delete(owner)
		if !vis {
			// Restricted record in same domain/family cannot be verified absent!
			hidden_barrier = true
			continue
		}

		phys := kv.bc1_col_string(stmt, 0, context.allocator)
		title := kv.bc1_col_string(stmt, 6, context.allocator)
		env_s := kv.bc1_col_string(stmt, 7, context.allocator)
		defer { delete(phys); delete(title); delete(env_s) }

		if len(spec.excluded_marker) > 0 && strings.contains(phys, spec.excluded_marker) do continue
		if len(spec.scope_tag) > 0 && !strings.contains(env_s, spec.scope_tag) && !strings.contains(title, spec.scope_tag) {
			continue
		}
		if len(spec.predicate) == 0 || strings.contains(env_s, spec.predicate) || strings.contains(title, spec.predicate) {
			found_count += 1
		}
	}

	if hidden_barrier && found_count <= spec.expected_count {
		res.state = .Permission_Denied
		return res
	}
	if found_count == spec.expected_count {
		res.state = .Verified_Absent
	} else {
		res.state = .Invalidated_By_Record
	}
	return res
}

@(private)
evaluate_justification_group_internal :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	just_ref: Record_Ref,
	immutable_mode: bool,
	visited_claims: ^map[string]Evidential_State,
	allocator := context.allocator,
) -> (Justification_Evaluation, Memory_Error) {
	jrec, err := read_record(s, actor, just_ref, context.allocator)
	if err != .None do return {}, err
	defer stored_record_destroy(&jrec, context.allocator)

	pol := jpol_parse(jrec.envelope.family_data.polarity)
	ev := Justification_Evaluation{
		justification_ref = clone_record_ref(just_ref, allocator),
		polarity          = pol,
		active            = true,
	}

	if jrec.envelope.lifecycle == .Withdrawn || jrec.envelope.lifecycle == .Superseded {
		ev.active = false
		return ev, .None
	}

	// Decode justification payload for excluded_marker on negative deps
	var_nd_specs: []Negative_Dependency_Spec
	var_nd_specs, _ = decode_justification_neg_deps(jrec.payload, context.allocator)
	defer neg_specs_destroy(var_nd_specs, context.allocator)

	edges, eerr := list_dependencies_of(s, actor, just_ref, context.allocator)
	if eerr != .None {
		justification_eval_destroy(&ev, allocator)
		return {}, eerr
	}
	defer dep_edges_destroy(edges, context.allocator)

	missing := make([dynamic]Record_Ref, 0, 4, allocator)
	neg_checks := make([dynamic]Negative_Check_Result, 0, 2, allocator)
	req_ok := true
	has_neg_spec_idx := 0

	for e in edges {
		if !e.active do continue
		if e.dep_role == .Negative_Absence {
			spec := Negative_Dependency_Spec{
				scope_tag         = e.target_domain_scope if e.has_target_domain_scope else "",
				target_family     = e.target_family,
				has_target_family = e.has_target_family,
				predicate         = e.negative_predicate if e.has_negative_predicate else "",
				expected_count    = e.expected_absence_count if e.has_expected_absence else 0,
				policy_version    = e.policy_version,
			}
			if has_neg_spec_idx < len(var_nd_specs) {
				spec.excluded_marker = var_nd_specs[has_neg_spec_idx].excluded_marker
			}
			has_neg_spec_idx += 1
			nc := evaluate_negative_absence(s, actor, just_ref.key.domain_id, spec)
			append(&neg_checks, Negative_Check_Result{
				predicate = strings.clone(nc.predicate, allocator),
				state     = nc.state,
			})
			delete(nc.predicate)
			if nc.state != .Verified_Absent {
				req_ok = false
			}
			continue
		}

		if e.dep_role == .Optional || e.dep_role == .Alternative do continue
		if !e.has_target_key do continue

		target_ref: Record_Ref
		target_rev_owned: string
		if e.pin_mode == .Immutable_Revision || immutable_mode {
			target_ref = Record_Ref{key = e.target_key, revision_id = e.target_revision_id}
		} else {
			cur_r, cr_err := read_current(s, actor, e.target_key, context.allocator)
			if cr_err != .None {
				req_ok = false
				append(&missing, Record_Ref{key = clone_record_key(e.target_key, allocator), revision_id = strings.clone(e.target_revision_id, allocator)})
				continue
			}
			target_rev_owned = strings.clone(cur_r.revision_id, context.allocator)
			stored_record_destroy(&cur_r, context.allocator)
			target_ref = Record_Ref{key = e.target_key, revision_id = target_rev_owned}
		}

		prem_rec, pr_err := read_record(s, actor, target_ref, context.allocator)
		if pr_err != .None {
			req_ok = false
			append(&missing, clone_record_ref(target_ref, allocator))
			delete(target_rev_owned)
			continue
		}
		is_claim := prem_rec.envelope.family_data.family == .Epistemic && prem_rec.envelope.family_data.kind_label == "claim"
		lc := prem_rec.envelope.lifecycle
		stored_record_destroy(&prem_rec, context.allocator)

		if lc == .Withdrawn || (e.pin_mode == .Current_Head && lc == .Superseded) {
			req_ok = false
			append(&missing, clone_record_ref(target_ref, allocator))
			delete(target_rev_owned)
			continue
		}

		if is_claim {
			crep, cerr := evaluate_claim_internal(s, actor, target_ref, immutable_mode, visited_claims, context.allocator)
			if cerr != .None {
				req_ok = false
				append(&missing, clone_record_ref(target_ref, allocator))
				delete(target_rev_owned)
				continue
			}
			cstate := crep.evidential_state
			claim_eval_report_destroy(&crep, context.allocator)
			if cstate != .Supported {
				req_ok = false
				append(&missing, clone_record_ref(target_ref, allocator))
				delete(target_rev_owned)
				continue
			}
		}
		delete(target_rev_owned)

		ev.active_premises += 1
	}

	ev.missing_or_withdrawn_premises = missing[:]
	ev.negative_checks = neg_checks[:]
	ev.active = req_ok
	return ev, .None
}

@(private)
evaluate_claim_internal :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	claim_ref: Record_Ref,
	immutable_mode: bool,
	visited_claims: ^map[string]Evidential_State,
	allocator := context.allocator,
) -> (Claim_Evaluation_Report, Memory_Error) {
	phys := physical_id(claim_ref.key, context.allocator)
	defer delete(phys)

	// Return memoized state immediately BEFORE loading record/payload!
	if prev_state, ok_vis := visited_claims[phys]; ok_vis {
		return Claim_Evaluation_Report{
			claim_ref        = clone_record_ref(claim_ref, allocator),
			evidential_state = prev_state,
		}, .None
	}

	crec, err := read_record(s, actor, claim_ref, context.allocator)
	if err != .None do return {}, err
	defer stored_record_destroy(&crec, context.allocator)

	if crec.envelope.family_data.family != .Epistemic || crec.envelope.family_data.kind_label != "claim" {
		return {}, .Typed_Record_Integrity
	}

	visited_claims[strings.clone(phys, context.allocator)] = .Unknown

	edges, eerr := list_dependencies_of(s, actor, claim_ref, context.allocator)
	if eerr != .None do return {}, eerr
	defer dep_edges_destroy(edges, context.allocator)

	groups := make([dynamic]Justification_Evaluation, 0, len(edges), allocator)
	has_sup := false
	has_opp := false
	dig_b := strings.builder_make(0, 128, context.allocator)
	defer strings.builder_destroy(&dig_b)
	strings.write_string(&dig_b, crec.payload_digest)

	for e in edges {
		if !e.active || !e.has_target_key do continue
		jrev := e.target_revision_id
		jrev_owned := false
		if !immutable_mode {
			jc, jerr := read_current(s, actor, e.target_key, context.allocator)
			if jerr == .None {
				jrev = strings.clone(jc.revision_id, context.allocator)
				jrev_owned = true
				stored_record_destroy(&jc, context.allocator)
			}
		}
		jref := Record_Ref{key = e.target_key, revision_id = jrev}
		jg, jg_err := evaluate_justification_group_internal(s, actor, jref, immutable_mode, visited_claims, allocator)
		if jrev_owned do delete(jrev)
		if jg_err != .None do continue

		if jg.active {
			if jg.polarity == .Supports do has_sup = true
			else do has_opp = true
		}
		fmt.sbprintf(&dig_b, "|%s:%s:%v", jg.justification_ref.key.local_id, jg.justification_ref.revision_id, jg.active)
		append(&groups, jg)
	}

	ev_state := Evidential_State.Unknown
	if crec.envelope.lifecycle != .Withdrawn {
		if has_sup && has_opp do ev_state = .Both_Supported_And_Refuted
		else if has_sup       do ev_state = .Supported
		else if has_opp       do ev_state = .Refuted
	}
	// Update memoized map entry cleanly (key already stored above)
	if mkey_ptr := visited_claims[phys]; true {
		_ = mkey_ptr
		visited_claims[phys] = ev_state
	}

	in_dig := sha256_hex(transmute([]u8)strings.to_string(dig_b), allocator)
	revs, _ := list_reverse_dependents(s, actor, claim_ref.key, context.allocator)
	dep_cnt := len(revs)
	dep_edges_destroy(revs, context.allocator)

	mstate := Maintenance_State.Current
	if crec.envelope.lifecycle == .Withdrawn do mstate = .Withdrawn

	return Claim_Evaluation_Report{
		claim_ref                 = clone_record_ref(claim_ref, allocator),
		evidential_state          = ev_state,
		maintenance_state         = mstate,
		lifecycle                 = crec.envelope.lifecycle,
		justification_groups      = groups[:],
		affected_dependents_count = dep_cnt,
		input_digest              = in_dig,
	}, .None
}

@(private)
eval_claim_top :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	claim_ref: Record_Ref,
	immutable_mode: bool,
	allocator := context.allocator,
) -> (Claim_Evaluation_Report, Memory_Error) {
	visited := make(map[string]Evidential_State, 16, context.allocator)
	defer {
		for k in visited do delete(k)
		delete(visited)
	}
	return evaluate_claim_internal(s, actor, claim_ref, immutable_mode, &visited, allocator)
}

evidence_attach :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	claim_ref: Record_Ref,
	group: Justification_Group_Input,
	commit_id: string,
	idempotency_key: string,
	allocator := context.allocator,
) -> (Claim_Evaluation_Report, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) || !valid_id(group.justification_local_id) ||
	   !valid_id(commit_id) || !valid_id(idempotency_key) {
		return {}, .Invalid_Input
	}
	crec_head, cerr := read_record(s, actor, claim_ref, context.allocator)
	if cerr != .None do return {}, cerr
	defer stored_record_destroy(&crec_head, context.allocator)
	if crec_head.envelope.family_data.family != .Epistemic || crec_head.envelope.family_data.kind_label != "claim" {
		return {}, .Invalid_Input
	}
	if werr := can_actor_write(s, actor, claim_ref.key.domain_id); werr != .None do return {}, werr

	// Strict cycle detection across all premises + cited_claims BEFORE committing!
	for p in group.premises {
		if claim_reaches_target(s, actor, p.target.key, claim_ref.key) {
			return {}, .Justification_Cycle
		}
	}
	for cc in group.cited_claims {
		if claim_reaches_target(s, actor, cc.key, claim_ref.key) {
			return {}, .Justification_Cycle
		}
	}

	jkey := Record_Key{domain_id = claim_ref.key.domain_id, local_id = group.justification_local_id}
	jrev := next_revision_id_for_key(s.db, jkey, "j", context.allocator)
	defer delete(jrev)

	payload := encode_justification_payload(group, context.allocator)
	defer delete(payload)

	jmut := Record_Mutation{
		key         = jkey,
		revision_id = jrev,
		format_id   = "application/json",
		schema_id   = "orraea/justification-v1",
		payload     = payload,
		envelope = Record_Envelope{
			schema_version     = 1,
			lifecycle          = .Proposed,
			access_tier        = group.access_tier,
			owner_principal_id = actor.principal_id,
			title              = group.title,
			family_data = Family_Data{
				family     = .Evidential,
				kind_label = "justification",
				polarity   = jpol_str(group.polarity),
				role       = "alternative_group",
				target_ref = claim_ref,
				has_target_ref = true,
			},
		},
	}
	muts := [1]Record_Mutation{jmut}
	rel_id := fmt.aprintf("rel-just-%s-%s", commit_id, group.justification_local_id, allocator = context.allocator)
	defer delete(rel_id)
	rels := [1]Memory_Relation_Input{{
		relation_id   = rel_id,
		relation_kind = jpol_str(group.polarity),
		from          = Record_Ref{key = jkey, revision_id = jrev},
		to            = claim_ref,
		rationale     = group.rationale if len(group.rationale) > 0 else "justification attaches to claim",
	}}
	crec, perr := publish(s, actor, Typed_Change_Set{
		commit_id       = commit_id,
		idempotency_key = idempotency_key,
		records         = muts[:],
		relations       = rels[:],
	})
	if perr != .None do return {}, perr
	commit_receipt_destroy(&crec)

	// Register Dependency Edges: Claim -> Justification, Justification -> Premises/Cited/Negative
	edges := make([dynamic]Dependency_Edge_Record, 0, 2 + len(group.premises) + len(group.cited_claims) + len(group.negative_deps), context.allocator)
	defer {
		for &ed in edges do delete(ed.edge_id, context.allocator)
		delete(edges)
	}
	append(&edges, Dependency_Edge_Record{
		edge_id               = fmt.aprintf("ed-cj-%s-%s", commit_id, group.justification_local_id, allocator = context.allocator),
		domain_id             = claim_ref.key.domain_id,
		dependent_kind        = "claim",
		dependent_key         = claim_ref.key,
		dependent_revision_id = claim_ref.revision_id,
		dep_role              = .Alternative,
		pin_mode              = .Current_Head,
		target_key            = jkey,
		has_target_key        = true,
		target_revision_id    = jrev,
		has_target_revision_id = true,
		policy_version        = 1,
		active                = true,
		created_commit_id     = commit_id,
	})
	for p, pi in group.premises {
		append(&edges, Dependency_Edge_Record{
			edge_id               = fmt.aprintf("ed-jp-%s-%s-%d", commit_id, group.justification_local_id, pi, allocator = context.allocator),
			domain_id             = claim_ref.key.domain_id,
			dependent_kind        = "justification",
			dependent_key         = jkey,
			dependent_revision_id = jrev,
			dep_role              = p.role,
			pin_mode              = p.pin_mode,
			target_key            = p.target.key,
			has_target_key        = true,
			target_revision_id    = p.target.revision_id,
			has_target_revision_id = true,
			policy_version        = 1,
			active                = true,
			created_commit_id     = commit_id,
		})
	}
	for cc, ci in group.cited_claims {
		append(&edges, Dependency_Edge_Record{
			edge_id               = fmt.aprintf("ed-jc-%s-%s-%d", commit_id, group.justification_local_id, ci, allocator = context.allocator),
			domain_id             = claim_ref.key.domain_id,
			dependent_kind        = "justification",
			dependent_key         = jkey,
			dependent_revision_id = jrev,
			dep_role              = .Cited,
			pin_mode              = .Current_Head,
			target_key            = cc.key,
			has_target_key        = true,
			target_revision_id    = cc.revision_id,
			has_target_revision_id = true,
			policy_version        = 1,
			active                = true,
			created_commit_id     = commit_id,
		})
	}
	for nd, ni in group.negative_deps {
		append(&edges, Dependency_Edge_Record{
			edge_id                = fmt.aprintf("ed-jn-%s-%s-%d", commit_id, group.justification_local_id, ni, allocator = context.allocator),
			domain_id              = claim_ref.key.domain_id,
			dependent_kind         = "justification",
			dependent_key          = jkey,
			dependent_revision_id  = jrev,
			dep_role               = .Negative_Absence,
			pin_mode               = .Scope_Population,
			target_domain_scope    = nd.scope_tag,
			has_target_domain_scope = len(nd.scope_tag) > 0,
			target_family          = nd.target_family,
			has_target_family      = nd.has_target_family,
			negative_predicate     = nd.predicate,
			has_negative_predicate = true,
			expected_absence_count = nd.expected_count,
			has_expected_absence   = true,
			policy_version         = nd.policy_version,
			active                 = true,
			created_commit_id      = commit_id,
		})
	}
	if ed_err := register_dependency_edges(s, actor, edges[:]); ed_err != .None do return {}, ed_err

	rep, rerr := eval_claim_top(s, actor, claim_ref, false, allocator)
	if rerr != .None do return {}, rerr

	ma_key := fmt.aprintf("claim:%s:%s", claim_ref.key.domain_id, claim_ref.key.local_id, allocator = context.allocator)
	defer delete(ma_key)
	_ = upsert_maintained_artifact_cas(s, actor, Maintained_Artifact_Record{
		artifact_key         = ma_key,
		domain_id            = claim_ref.key.domain_id,
		key                  = claim_ref.key,
		revision_id          = claim_ref.revision_id,
		artifact_kind        = "claim",
		maintenance_state    = rep.maintenance_state,
		evidential_state     = rep.evidential_state,
		has_evidential_state = true,
		input_digest         = rep.input_digest,
		access_tier          = crec_head.envelope.access_tier,
		owner_principal_id   = crec_head.envelope.owner_principal_id,
		updated_unix_ms      = now_unix_ms(),
		commit_id            = commit_id,
	}, false, "")

	return rep, .None
}

retract_evidence :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	target_ref: Record_Ref,
	rationale: string,
	commit_id: string,
	idempotency_key: string,
	verify_oracle := true,
	allocator := context.allocator,
) -> (Revalidation_Receipt, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) || len(strings.trim_space(rationale)) == 0 ||
	   !valid_id(commit_id) || !valid_id(idempotency_key) {
		return {}, .Invalid_Input
	}
	trec, err := read_current(s, actor, target_ref.key, context.allocator)
	if err != .None do return {}, err
	defer stored_record_destroy(&trec, context.allocator)

	w_rev := next_revision_id_for_key(s.db, trec.key, "withdrawn", context.allocator)
	defer delete(w_rev)

	env := trec.envelope
	env.lifecycle = .Withdrawn
	env.authority_rationale = rationale
	env.has_authority_rationale = true
	mut := Record_Mutation{
		key                          = trec.key,
		expected_current_revision_id = trec.revision_id,
		has_expected_current         = true,
		revision_id                  = w_rev,
		format_id                    = trec.format_id,
		schema_id                    = trec.schema_id,
		payload                      = trec.payload,
		envelope                     = env,
	}
	muts := [1]Record_Mutation{mut}
	crec, perr := publish(s, actor, Typed_Change_Set{commit_id = commit_id, idempotency_key = idempotency_key, records = muts[:]})
	if perr != .None do return {}, perr
	commit_receipt_destroy(&crec)

	return revalidate_affected_closure(s, actor, target_ref.key, verify_oracle, allocator)
}

claim_read :: proc(s: ^Memory_Store, actor: Request_Actor, claim_ref: Record_Ref, allocator := context.allocator) -> (Claim_Evaluation_Report, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, .Invalid_Input
	return eval_claim_top(s, actor, claim_ref, false, allocator)
}

claim_read_immutable :: proc(s: ^Memory_Store, actor: Request_Actor, claim_ref: Record_Ref, allocator := context.allocator) -> (Claim_Evaluation_Report, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, .Invalid_Input
	return eval_claim_top(s, actor, claim_ref, true, allocator)
}

claim_history :: proc(s: ^Memory_Store, actor: Request_Actor, claim_key: Record_Key, allocator := context.allocator) -> ([]Claim_Evaluation_Report, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return nil, .Invalid_Input
	revs, err := record_history(s, actor, claim_key, context.allocator)
	if err != .None do return nil, err
	defer str_slice_destroy(revs, context.allocator)

	out := make([]Claim_Evaluation_Report, len(revs), allocator)
	for rv, i in revs {
		rep, rerr := claim_read_immutable(s, actor, Record_Ref{key = claim_key, revision_id = rv}, allocator)
		if rerr != .None {
			for k in 0 ..< i do claim_eval_report_destroy(&out[k], allocator)
			delete(out, allocator)
			return nil, rerr
		}
		out[i] = rep
	}
	return out, .None
}

justification_inspect :: proc(s: ^Memory_Store, actor: Request_Actor, just_ref: Record_Ref, allocator := context.allocator) -> (Justification_Evaluation, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, .Invalid_Input
	visited := make(map[string]Evidential_State, 8, context.allocator)
	defer {
		for k in visited do delete(k)
		delete(visited)
	}
	return evaluate_justification_group_internal(s, actor, just_ref, false, &visited, allocator)
}

dependency_inspect :: proc(s: ^Memory_Store, actor: Request_Actor, target_ref: Record_Ref, allocator := context.allocator) -> ([]Dependency_Edge_Record, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return nil, .Invalid_Input
	return list_dependencies_of(s, actor, target_ref, allocator)
}

revalidate_affected_closure :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	trigger_key: Record_Key,
	verify_oracle := true,
	allocator := context.allocator,
) -> (Revalidation_Receipt, Memory_Error) {
	t0 := time.tick_now()
	if s == nil || s.db == nil || !validate_actor(actor) || !valid_id(trigger_key.domain_id) || !valid_id(trigger_key.local_id) {
		return {}, .Invalid_Input
	}
	if werr := can_actor_write(s, actor, trigger_key.domain_id); werr != .None do return {}, werr

	// O(|affected|) BFS on in-memory Reverse_Dep_Index!
	visited := make(map[string]struct{}, 32, context.allocator)
	defer {
		for k in visited do delete(k)
		delete(visited)
	}
	queue := make([dynamic]Record_Key, 0, 16, context.allocator)
	defer {
		for &qk in queue do record_key_destroy(&qk, context.allocator)
		delete(queue)
	}
	append(&queue, clone_record_key(trigger_key, context.allocator))

	dirty_keys := make([dynamic]Record_Key, 0, 16, allocator)
	affected_claims := make([dynamic]Record_Ref, 0, 16, context.allocator)
	defer {
		for &cr in affected_claims do record_ref_destroy(&cr, context.allocator)
		delete(affected_claims)
	}
	stale_artifacts := make([dynamic]string, 0, 8, allocator)
	seen_claims := make(map[string]struct{}, 16, context.allocator)
	defer {
		for k in seen_claims do delete(k)
		delete(seen_claims)
	}

	head := 0
	for head < len(queue) {
		cur := queue[head]
		head += 1
		pk := physical_id(cur, context.allocator)
		if pk in visited {
			delete(pk)
			continue
		}
		visited[pk] = struct{}{}

		// Check direct reverse dependents from in-memory CSR/hash index
		revs, err := list_reverse_dependents(s, actor, cur, context.allocator)
		if err == .None {
			for e in revs {
				append(&dirty_keys, clone_record_key(e.dependent_key, allocator))
				if e.dependent_kind == "claim" {
					cpk := physical_id(e.dependent_key, context.allocator)
					if !(cpk in seen_claims) {
						seen_claims[cpk] = struct{}{}
						append(&affected_claims, Record_Ref{
							key         = clone_record_key(e.dependent_key, context.allocator),
							revision_id = strings.clone(e.dependent_revision_id, context.allocator),
						})
					} else {
						delete(cpk)
					}
				} else if e.dependent_kind == "view" {
					ak := fmt.aprintf("view:%s:%s", e.dependent_key.domain_id, e.dependent_key.local_id, allocator = allocator)
					_ = mark_maintained_state(s, actor, e.dependent_key.domain_id, ak, .Stale, true, "dependency changed")
					append(&stale_artifacts, ak)
				}
				append(&queue, clone_record_key(e.dependent_key, context.allocator))
			}
			dep_edges_destroy(revs, context.allocator)
		}
	}

	// Recompute ONLY claims inside the affected closure!
	// Wait: share a persistent memo across the BFS closure (bottom-up order naturally matches affected_claims!)
	// so every upstream cited claim is evaluated at most ONCE, AND batch all maintained_artifact writes in 1 tx!
	memo_claims := make(map[string]Evidential_State, max(16, len(affected_claims) * 2), context.allocator)
	defer {
		for k in memo_claims do delete(k)
		delete(memo_claims)
	}
	recomputed := make([]Claim_Evaluation_Report, len(affected_claims), allocator)
	ma_batch := make([]Maintained_Artifact_Record, len(affected_claims), context.allocator)
	defer {
		for &m in ma_batch do delete(m.artifact_key)
		delete(ma_batch)
	}
	cid_batch := fmt.aprintf("reval-inc-%d", now_unix_ms(), allocator = context.allocator)
	defer delete(cid_batch)

	for cr, i in affected_claims {
		eval_ref := cr
		head_rev, ok_hr := resource_head_rev(s, cr.key, context.allocator)
		if ok_hr do eval_ref.revision_id = head_rev
		defer if ok_hr do delete(head_rev)

		// Delete entry for eval_ref itself if somehow pre-visited so its justification_groups build cleanly
		ep := physical_id(eval_ref.key, context.allocator)
		if ep in memo_claims {
			// Skip full delete; evaluate_claim_internal below evaluates fresh if removed:
			delete_key(&memo_claims, ep)
		}
		delete(ep)

		rep, rerr := evaluate_claim_internal(s, actor, eval_ref, false, &memo_claims, allocator)
		if rerr != .None {
			for k in 0 ..< i do claim_eval_report_destroy(&recomputed[k], allocator)
			delete(recomputed, allocator)
			for &dk in dirty_keys do record_key_destroy(&dk, allocator)
			delete(dirty_keys)
			str_slice_destroy(stale_artifacts[:], allocator)
			return {}, rerr
		}
		recomputed[i] = rep

		ma_batch[i] = Maintained_Artifact_Record{
			artifact_key         = fmt.aprintf("claim:%s:%s", eval_ref.key.domain_id, eval_ref.key.local_id, allocator = context.allocator),
			domain_id            = eval_ref.key.domain_id,
			key                  = eval_ref.key,
			revision_id          = eval_ref.revision_id,
			artifact_kind        = "claim",
			maintenance_state    = rep.maintenance_state,
			evidential_state     = rep.evidential_state,
			has_evidential_state = true,
			input_digest         = rep.input_digest,
			access_tier          = .Domain_Shared,
			owner_principal_id   = actor.principal_id,
			updated_unix_ms      = now_unix_ms(),
			commit_id            = cid_batch,
		}
	}
	_ = upsert_maintained_artifacts_batch(s, actor, ma_batch)

	oracle_ok := true
	if verify_oracle {
		full_reps, oerr := full_recompute_oracle(s, actor, trigger_key.domain_id, context.allocator)
		if oerr != .None {
			oracle_ok = false
		} else {
			for rec_inc in recomputed {
				matched := false
				for f in full_reps {
					if f.claim_ref.key.domain_id == rec_inc.claim_ref.key.domain_id &&
					   f.claim_ref.key.local_id == rec_inc.claim_ref.key.local_id {
						matched = true
						if f.evidential_state != rec_inc.evidential_state {
							oracle_ok = false
						}
						break
					}
				}
				if !matched do oracle_ok = false
			}
			claim_eval_reports_destroy(full_reps, context.allocator)
		}
	}

	return Revalidation_Receipt{
		trigger_key            = clone_record_key(trigger_key, allocator),
		dirty_keys             = dirty_keys[:],
		recomputed_claims      = recomputed,
		stale_marked_artifacts = stale_artifacts[:],
		oracle_agreement       = oracle_ok,
		elapsed_micros         = u64(time.duration_microseconds(time.tick_since(t0))),
	}, .None
}

full_recompute_oracle :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	domain_id: string,
	allocator := context.allocator,
) -> ([]Claim_Evaluation_Report, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) || !valid_id(domain_id) do return nil, .Invalid_Input
	role, rerr := require_role(s, actor.principal_id, domain_id, {.Owner, .Custodian, .Editor, .Reader, .Agent})
	if rerr != .None do return nil, rerr

	stmt: ^kv.SQLite3_Stmt
	sql: cstring = `
		SELECT tr.resource_id, tr.revision_id, tr.access_tier, tr.owner_principal_id, tr.record_kind
		FROM typed_record tr
		JOIN resource r ON r.resource_id = tr.resource_id AND r.current_revision_id = tr.revision_id
		WHERE tr.domain_id = ?1 AND tr.family = 'epistemic' AND tr.record_kind = 'claim'
		ORDER BY tr.resource_id;`
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &stmt, nil) != kv.SQLITE_OK do return nil, .Sqlite_Failure
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, domain_id)

	out := make([dynamic]Claim_Evaluation_Report, 0, 16, allocator)
	for kv.sqlite3_step(stmt) == kv.SQLITE_ROW {
		tier_s := kv.bc1_col_string(stmt, 2, context.allocator)
		owner  := kv.bc1_col_string(stmt, 3, context.allocator)
		tier, _ := access_tier_parse(tier_s)
		vis := authorize_artifact_visibility(role, actor, tier, owner)
		delete(tier_s); delete(owner)
		if !vis do continue

		phys := kv.bc1_col_string(stmt, 0, context.allocator)
		rev  := kv.bc1_col_string(stmt, 1, context.allocator)
		rk, ok_rk := split_physical(phys, context.allocator)
		delete(phys)
		if !ok_rk { delete(rev); continue }

		rep, rerr2 := eval_claim_top(s, actor, Record_Ref{key = rk, revision_id = rev}, false, allocator)
		record_key_destroy(&rk, context.allocator)
		delete(rev)
		if rerr2 == .None do append(&out, rep)
	}
	return out[:], .None
}

package orraea_memory

import "core:encoding/json"
import "core:fmt"
import "core:strings"
import "core:time"

// ── Living Mind: Views, Capabilities, Procedures, Experiences, Tasks & Maint ──

// ── Destroy Helpers ───────────────────────────────────────────────────────────

materialized_view_payload_destroy :: proc(p: ^Materialized_View_Payload, allocator := context.allocator) {
	if p == nil do return
	delete(p.view_id, allocator)
	delete(p.domain_id, allocator)
	delete(p.definition.view_local_id, allocator)
	delete(p.definition.title, allocator)
	delete(p.definition.template.campaign_id, allocator)
	delete(p.definition.template.author_filter, allocator)
	delete(p.definition.template.branch_id, allocator)
	delete(p.definition.template.holder_id, allocator)
	delete(p.definition.template.project_id, allocator)
	delete(p.definition.families, allocator)
	delete(p.construction_implementation_id, allocator)
	delete(p.input_digest, allocator)
	for &lc in p.counts_by_lifecycle do delete(lc.lifecycle, allocator)
	delete(p.counts_by_lifecycle, allocator)
	for &it in p.items {
		record_ref_destroy(&it.reference, allocator)
		delete(it.title, allocator)
		delete(it.owner_principal_id, allocator)
		delete(it.summary_snippet, allocator)
	}
	delete(p.items, allocator)
	delete(p.rendered_text, allocator)
	p^ = {}
}

view_read_result_destroy :: proc(r: ^View_Read_Result, allocator := context.allocator) {
	if r == nil do return
	record_ref_destroy(&r.view_ref, allocator)
	materialized_view_payload_destroy(&r.payload, allocator)
	r^ = {}
}

capability_check_report_destroy :: proc(r: ^Capability_Check_Report, allocator := context.allocator) {
	if r == nil do return
	record_ref_destroy(&r.capability_ref, allocator)
	delete(r.reason, allocator)
	r^ = {}
}

capability_invocation_outcome_destroy :: proc(r: ^Capability_Invocation_Outcome, allocator := context.allocator) {
	if r == nil do return
	delete(r.execution_id, allocator)
	record_ref_destroy(&r.output_ref, allocator)
	delete(r.input_digest, allocator)
	delete(r.dependency_digest, allocator)
	for &vh in r.verified_hashes {
		delete(vh.local_id, allocator)
		delete(vh.digest, allocator)
	}
	delete(r.verified_hashes, allocator)
	delete(r.detail, allocator)
	r^ = {}
}

procedure_spec_destroy :: proc(p: ^Procedure_Spec, allocator := context.allocator) {
	if p == nil do return
	delete(p.procedure_id, allocator)
	delete(p.title, allocator)
	delete(p.version, allocator)
	for &st in p.steps {
		delete(st.step_id, allocator)
		record_ref_destroy(&st.capability_ref, allocator)
		delete(st.expected_schema_tag, allocator)
	}
	delete(p.steps, allocator)
	p^ = {}
}

experience_inspect_view_destroy :: proc(v: ^Experience_Inspect_View, allocator := context.allocator) {
	if v == nil do return
	record_ref_destroy(&v.reference, allocator)
	delete(v.title, allocator)
	delete(v.payload.actor_principal_id, allocator)
	delete(v.payload.action_id, allocator)
	delete(v.payload.tool, allocator)
	delete(v.payload.outcome_summary, allocator)
	delete(v.payload.failure_or_warning_note, allocator)
	ref_slice_destroy(v.payload.raw_trace_refs, allocator)
	record_ref_destroy(&v.payload.task_ref, allocator)
	ref_slice_destroy(v.payload.related_refs, allocator)
	str_slice_destroy(v.payload.metadata_tags, allocator)
	v^ = {}
}

task_state_destroy :: proc(t: ^Task_State_Payload, allocator := context.allocator) {
	if t == nil do return
	delete(t.task_id, allocator)
	delete(t.title, allocator)
	delete(t.objective, allocator)
	delete(t.owner_principal_id, allocator)
	delete(t.project_id, allocator)
	for &b in t.blockers {
		delete(b.blocker_id, allocator)
		delete(b.reason, allocator)
		record_ref_destroy(&b.target_ref, allocator)
		delete(b.resolution_note, allocator)
	}
	delete(t.blockers, allocator)
	for &d in t.dependencies do record_ref_destroy(&d.target_ref, allocator)
	delete(t.dependencies, allocator)
	for &cp in t.checkpoints {
		delete(cp.checkpoint_id, allocator)
		delete(cp.summary, allocator)
		delete(cp.cursor, allocator)
	}
	delete(t.checkpoints, allocator)
	ref_slice_destroy(t.completion_evidence, allocator)
	delete(t.cancellation_or_failure_reason, allocator)
	delete(t.due_coordinate, allocator)
	t^ = {}
}

task_resume_report_destroy :: proc(r: ^Task_Resume_Report, allocator := context.allocator) {
	if r == nil do return
	record_ref_destroy(&r.task_ref, allocator)
	task_state_destroy(&r.state, allocator)
	str_slice_destroy(r.stale_dependencies, allocator)
	for &b in r.active_blockers {
		delete(b.blocker_id, allocator)
		delete(b.reason, allocator)
		record_ref_destroy(&b.target_ref, allocator)
		delete(b.resolution_note, allocator)
	}
	delete(r.active_blockers, allocator)
	r^ = {}
}

task_history_destroy :: proc(arr: []Task_History_Entry, allocator := context.allocator) {
	for &e in arr {
		delete(e.revision_id, allocator)
		delete(e.reason, allocator)
	}
	delete(arr, allocator)
}

lifeboat_recruitment_report_destroy :: proc(r: ^Lifeboat_Recruitment_Report, allocator := context.allocator) {
	if r == nil do return
	resume_package_destroy(&r.resume_package, allocator)
	for &t in r.active_tasks do task_state_destroy(&t, allocator)
	delete(r.active_tasks, allocator)
	for &m in r.stale_views do maintained_artifact_destroy(&m, allocator)
	delete(r.stale_views, allocator)
	str_slice_destroy(r.warnings, allocator)
	r^ = {}
}

maintenance_tick_report_destroy :: proc(r: ^Maintenance_Tick_Report, allocator := context.allocator) {
	if r == nil do return
	str_slice_destroy(r.job_ids, allocator)
	r^ = {}
}

// ── Knowledge Views ───────────────────────────────────────────────────────────

@(private)
view_template_kind_str :: proc(k: View_Template_Kind) -> string {
	switch k {
	case .Scientific_Library_Campaign:  return "scientific_library_campaign"
	case .Scientist_Notebook_Workspace: return "scientist_notebook_workspace"
	case .Foxglove_Perspective_View:    return "foxglove_perspective_view"
	case .Agent_Memory_Profile:         return "agent_memory_profile"
	case .Lifeboat_Project_View:        return "lifeboat_project_view"
	}
	return "scientific_library_campaign"
}

@(private)
view_template_kind_parse :: proc(s: string) -> View_Template_Kind {
	switch s {
	case "scientist_notebook_workspace": return .Scientist_Notebook_Workspace
	case "foxglove_perspective_view":    return .Foxglove_Perspective_View
	case "agent_memory_profile":         return .Agent_Memory_Profile
	case "lifeboat_project_view":        return .Lifeboat_Project_View
	}
	return .Scientific_Library_Campaign
}

@(private)
encode_view_payload_json :: proc(p: Materialized_View_Payload, allocator := context.allocator) -> []u8 {
	b := strings.builder_make(0, 1024, allocator)
	strings.write_string(&b, `{"view_id":`)
	json_write_str(&b, p.view_id)
	strings.write_string(&b, `,"domain_id":`)
	json_write_str(&b, p.domain_id)
	strings.write_string(&b, `,"construction_implementation_id":`)
	json_write_str(&b, p.construction_implementation_id)
	strings.write_string(&b, `,"input_digest":`)
	json_write_str(&b, p.input_digest)
	fmt.sbprintf(&b, `,"item_count":%d`, p.item_count)

	strings.write_string(&b, `,"definition":{"view_local_id":`)
	json_write_str(&b, p.definition.view_local_id)
	strings.write_string(&b, `,"title":`)
	json_write_str(&b, p.definition.title)
	strings.write_string(&b, `,"audience_access_tier":`)
	json_write_str(&b, access_tier_str(p.definition.audience_access_tier))
	fmt.sbprintf(&b, `,"max_items":%d,"include_supporting_evidence":%s`, p.definition.max_items, "true" if p.definition.include_supporting_evidence else "false")

	strings.write_string(&b, `,"families":[`)
	for f, i in p.definition.families {
		if i > 0 do strings.write_byte(&b, ',')
		json_write_str(&b, family_str(f))
	}
	strings.write_string(&b, `],"template":{"kind":`)
	json_write_str(&b, view_template_kind_str(p.definition.template.kind))
	strings.write_string(&b, `,"has_campaign_id":`)
	strings.write_string(&b, "true" if p.definition.template.has_campaign_id else "false")
	strings.write_string(&b, `,"campaign_id":`)
	json_write_str(&b, p.definition.template.campaign_id)
	strings.write_string(&b, `,"has_author_filter":`)
	strings.write_string(&b, "true" if p.definition.template.has_author_filter else "false")
	strings.write_string(&b, `,"author_filter":`)
	json_write_str(&b, p.definition.template.author_filter)
	strings.write_string(&b, `,"branch_id":`)
	json_write_str(&b, p.definition.template.branch_id)
	strings.write_string(&b, `,"has_holder_id":`)
	strings.write_string(&b, "true" if p.definition.template.has_holder_id else "false")
	strings.write_string(&b, `,"holder_id":`)
	json_write_str(&b, p.definition.template.holder_id)
	fmt.sbprintf(&b, `,"has_max_disclosure":%s,"max_disclosure_ordinal":%d,"include_world_truth":%s,"include_historical":%s,"project_id":`,
		"true" if p.definition.template.has_max_disclosure else "false",
		p.definition.template.max_disclosure_ordinal,
		"true" if p.definition.template.include_world_truth else "false",
		"true" if p.definition.template.include_historical else "false")
	json_write_str(&b, p.definition.template.project_id)
	strings.write_string(&b, "}}")

	strings.write_string(&b, `,"counts_by_lifecycle":[`)
	for lc, i in p.counts_by_lifecycle {
		if i > 0 do strings.write_byte(&b, ',')
		strings.write_string(&b, `{"lifecycle":`)
		json_write_str(&b, lc.lifecycle)
		fmt.sbprintf(&b, `,"count":%d`, lc.count)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, `],"items":[`)
	for it, i in p.items {
		if i > 0 do strings.write_byte(&b, ',')
		strings.write_string(&b, `{"reference":`)
		json_write_record_ref(&b, it.reference)
		strings.write_string(&b, `,"family":`)
		json_write_str(&b, family_str(it.family))
		strings.write_string(&b, `,"lifecycle":`)
		json_write_str(&b, lifecycle_str(it.lifecycle))
		strings.write_string(&b, `,"title":`)
		json_write_str(&b, it.title)
		strings.write_string(&b, `,"owner_principal_id":`)
		json_write_str(&b, it.owner_principal_id)
		fmt.sbprintf(&b, `,"is_current":%s,"summary_snippet":`, "true" if it.is_current else "false")
		json_write_str(&b, it.summary_snippet)
		fmt.sbprintf(&b, `,"relation_count":%d`, it.relation_count)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, `],"rendered_text":`)
	json_write_str(&b, p.rendered_text)
	strings.write_byte(&b, '}')
	return b.buf[:]
}

@(private)
decode_view_payload_json :: proc(raw: []u8, allocator := context.allocator) -> (Materialized_View_Payload, bool) {
	val, err := json.parse(raw, .JSON, false, context.allocator)
	if err != .None do return {}, false
	defer json.destroy_value(val)
	r, ok_r := val.(json.Object)
	if !ok_r do return {}, false

	out: Materialized_View_Payload
	out.view_id = jv_str_default(r, "view_id", allocator)
	out.domain_id = jv_str_default(r, "domain_id", allocator)
	out.construction_implementation_id = jv_str_default(r, "construction_implementation_id", allocator)
	out.input_digest = jv_str_default(r, "input_digest", allocator)
	ic, _ := jv_i64(r, "item_count")
	out.item_count = int(ic)
	out.rendered_text = jv_str_default(r, "rendered_text", allocator)

	if dv, ok_dv := r["definition"].(json.Object); ok_dv {
		out.definition.view_local_id = jv_str_default(dv, "view_local_id", allocator)
		out.definition.title = jv_str_default(dv, "title", allocator)
		at_s := jv_str_default(dv, "audience_access_tier", context.allocator)
		out.definition.audience_access_tier, _ = access_tier_parse(at_s)
		delete(at_s)
		mi, _ := jv_i64(dv, "max_items")
		out.definition.max_items = int(mi)
		out.definition.include_supporting_evidence = jv_bool(dv, "include_supporting_evidence")

		if farr, ok_f := dv["families"].(json.Array); ok_f && len(farr) > 0 {
			fams := make([dynamic]Family, 0, len(farr), allocator)
			for fv in farr {
				if fs, ok_fs := fv.(json.String); ok_fs {
					if pf, ok_pf := family_parse(fs); ok_pf do append(&fams, pf)
				}
			}
			out.definition.families = fams[:]
		}
		if tv, ok_tv := dv["template"].(json.Object); ok_tv {
			tk_s := jv_str_default(tv, "kind", context.allocator)
			out.definition.template.kind = view_template_kind_parse(tk_s)
			delete(tk_s)
			out.definition.template.has_campaign_id = jv_bool(tv, "has_campaign_id")
			out.definition.template.campaign_id = jv_str_default(tv, "campaign_id", allocator)
			out.definition.template.has_author_filter = jv_bool(tv, "has_author_filter")
			out.definition.template.author_filter = jv_str_default(tv, "author_filter", allocator)
			out.definition.template.branch_id = jv_str_default(tv, "branch_id", allocator)
			out.definition.template.has_holder_id = jv_bool(tv, "has_holder_id")
			out.definition.template.holder_id = jv_str_default(tv, "holder_id", allocator)
			out.definition.template.has_max_disclosure = jv_bool(tv, "has_max_disclosure")
			out.definition.template.max_disclosure_ordinal, _ = jv_u64(tv, "max_disclosure_ordinal")
			out.definition.template.include_world_truth = jv_bool(tv, "include_world_truth")
			out.definition.template.include_historical = jv_bool(tv, "include_historical")
			out.definition.template.project_id = jv_str_default(tv, "project_id", allocator)
		}
	}

	if larr, ok_l := r["counts_by_lifecycle"].(json.Array); ok_l && len(larr) > 0 {
		lcs := make([]Lifecycle_Count, len(larr), allocator)
		for lv, i in larr {
			if lo, ok_lo := lv.(json.Object); ok_lo {
				cnt, _ := jv_i64(lo, "count")
				lcs[i] = Lifecycle_Count{lifecycle = jv_str_default(lo, "lifecycle", allocator), count = int(cnt)}
			}
		}
		out.counts_by_lifecycle = lcs
	}

	if iarr, ok_i := r["items"].(json.Array); ok_i && len(iarr) > 0 {
		items := make([]View_Entry_Item, len(iarr), allocator)
		for iv, i in iarr {
			if io, ok_io := iv.(json.Object); ok_io {
				rr, _ := jv_opt_ref(io, "reference", allocator)
				fs := jv_str_default(io, "family", context.allocator)
				fam, _ := family_parse(fs)
				delete(fs)
				ls := jv_str_default(io, "lifecycle", context.allocator)
				lc, _ := lifecycle_parse(ls)
				delete(ls)
				rcnt, _ := jv_i64(io, "relation_count")
				items[i] = View_Entry_Item{
					reference          = rr,
					family             = fam,
					lifecycle          = lc,
					title              = jv_str_default(io, "title", allocator),
					owner_principal_id = jv_str_default(io, "owner_principal_id", allocator),
					is_current         = jv_bool(io, "is_current"),
					summary_snippet    = jv_str_default(io, "summary_snippet", allocator),
					relation_count     = int(rcnt),
				}
			}
		}
		out.items = items
	}
	return out, true
}

@(private)
clone_view_definition :: proc(def: View_Definition, allocator := context.allocator) -> View_Definition {
	fams: []Family
	if len(def.families) > 0 {
		fams = make([]Family, len(def.families), allocator)
		copy(fams, def.families)
	}
	return View_Definition{
		view_local_id = strings.clone(def.view_local_id, allocator),
		title         = strings.clone(def.title, allocator),
		template = View_Domain_Template{
			kind                   = def.template.kind,
			campaign_id            = strings.clone(def.template.campaign_id, allocator),
			has_campaign_id        = def.template.has_campaign_id,
			author_filter          = strings.clone(def.template.author_filter, allocator),
			has_author_filter      = def.template.has_author_filter,
			branch_id              = strings.clone(def.template.branch_id, allocator),
			holder_id              = strings.clone(def.template.holder_id, allocator),
			has_holder_id          = def.template.has_holder_id,
			max_disclosure_ordinal = def.template.max_disclosure_ordinal,
			has_max_disclosure     = def.template.has_max_disclosure,
			include_world_truth    = def.template.include_world_truth,
			include_historical     = def.template.include_historical,
			project_id             = strings.clone(def.template.project_id, allocator),
		},
		audience_access_tier        = def.audience_access_tier,
		families                    = fams,
		max_items                   = def.max_items,
		include_supporting_evidence = def.include_supporting_evidence,
	}
}

@(private)
materialize_view_internal :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	domain_id: string,
	def: View_Definition,
	allocator := context.allocator,
) -> (Materialized_View_Payload, Memory_Error) {
	lim := def.max_items if def.max_items > 0 else 200
	items := make([dynamic]View_Entry_Item, 0, 16, allocator)

	if def.template.kind == .Foxglove_Perspective_View {
		sums, ferr := foxglove_perspective(s, actor, Foxglove_Perspective_Query{
			domain_id           = domain_id,
			branch_id           = def.template.branch_id,
			holder_id           = def.template.holder_id,
			has_holder_id       = def.template.has_holder_id,
			include_world_truth = def.template.include_world_truth,
			max_chapter         = def.template.max_disclosure_ordinal,
			has_max_chapter     = def.template.has_max_disclosure,
			limit               = lim,
		}, context.allocator)
		if ferr != .None {
			delete(items)
			return {}, ferr
		}
		defer record_summaries_destroy(sums, context.allocator)
		for sm in sums {
			if sm.key.local_id == def.view_local_id do continue
			append(&items, View_Entry_Item{
				reference          = Record_Ref{key = clone_record_key(sm.key, allocator), revision_id = strings.clone(sm.revision_id, allocator)},
				family             = sm.family,
				lifecycle          = sm.lifecycle,
				title              = strings.clone(sm.title, allocator),
				owner_principal_id = strings.clone("", allocator),
				is_current         = true,
				summary_snippet    = strings.clone(sm.title, allocator),
				relation_count     = 0,
			})
		}
	} else {
		sums, lerr := list_records(s, actor, domain_id, false, .Source, false, "", lim * 2, context.allocator)
		if lerr != .None {
			delete(items)
			return {}, lerr
		}
		defer record_summaries_destroy(sums, context.allocator)
		for sm in sums {
			if sm.key.local_id == def.view_local_id do continue
			if sm.family == .Organizational do continue // avoid view-on-self clutter unless explicitly needed
			if len(def.families) > 0 {
				found_f := false
				for f in def.families do if f == sm.family { found_f = true; break }
				if !found_f do continue
			}
			// Enforce audience access tier: a Domain_Shared view must not leak Private/Sealed records
			if def.audience_access_tier == .Domain_Shared && sm.access_tier != .Domain_Shared do continue
			if def.template.has_campaign_id || def.template.has_author_filter {
				rec, rerr := read_record(s, actor, Record_Ref{key = sm.key, revision_id = sm.revision_id}, context.allocator)
				if rerr != .None do continue
				match_ok := true
				if def.template.has_campaign_id && rec.envelope.family_data.campaign_id != def.template.campaign_id do match_ok = false
				if def.template.has_author_filter && rec.envelope.owner_principal_id != def.template.author_filter do match_ok = false
				stored_record_destroy(&rec, context.allocator)
				if !match_ok do continue
			}
			append(&items, View_Entry_Item{
				reference          = Record_Ref{key = clone_record_key(sm.key, allocator), revision_id = strings.clone(sm.revision_id, allocator)},
				family             = sm.family,
				lifecycle          = sm.lifecycle,
				title              = strings.clone(sm.title, allocator),
				owner_principal_id = strings.clone(actor.principal_id, allocator),
				is_current         = true,
				summary_snippet    = strings.clone(sm.title, allocator),
				relation_count     = 0,
			})
			if len(items) >= lim do break
		}
	}

	// Count by lifecycle & compute deterministic input_digest
	lc_counts := make(map[string]int, 8, context.allocator)
	defer {
		for k in lc_counts do delete(k)
		delete(lc_counts)
	}
	dig_b := strings.builder_make(0, 256, context.allocator)
	defer strings.builder_destroy(&dig_b)
	txt_b := strings.builder_make(0, 512, allocator)
	fmt.sbprintf(&txt_b, "# View %s (%s)\n", def.title, domain_id)
	for it in items {
		ls := lifecycle_str(it.lifecycle)
		if !(ls in lc_counts) do lc_counts[strings.clone(ls, context.allocator)] = 1
		else do lc_counts[ls] += 1
		fmt.sbprintf(&dig_b, "%s:%s:%s;", it.reference.key.local_id, it.reference.revision_id, ls)
		fmt.sbprintf(&txt_b, "- [%s] %s (%s:%s)\n", ls, it.title, it.reference.key.local_id, it.reference.revision_id)
	}

	lc_dyn := make([dynamic]Lifecycle_Count, 0, len(lc_counts), allocator)
	for k, v in lc_counts {
		append(&lc_dyn, Lifecycle_Count{lifecycle = strings.clone(k, allocator), count = v})
	}

	return Materialized_View_Payload{
		view_id                        = strings.clone(def.view_local_id, allocator),
		domain_id                      = strings.clone(domain_id, allocator),
		definition                     = clone_view_definition(def, allocator),
		construction_implementation_id = strings.clone("orraea-memory-view-builder-v1", allocator),
		input_digest                   = sha256_hex(transmute([]u8)strings.to_string(dig_b), allocator),
		item_count                     = len(items),
		counts_by_lifecycle            = lc_dyn[:],
		items                          = items[:],
		rendered_text                  = strings.to_string(txt_b),
	}, .None
}

view_create :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	domain_id: string,
	def: View_Definition,
	commit_id: string,
	idempotency_key: string,
	allocator := context.allocator,
) -> (View_Read_Result, Memory_Error) {
	t0 := time.tick_now()
	if s == nil || s.db == nil || !validate_actor(actor) || !valid_id(domain_id) || !valid_id(def.view_local_id) ||
	   !valid_id(commit_id) || !valid_id(idempotency_key) {
		return {}, .Invalid_Input
	}
	if werr := can_actor_write(s, actor, domain_id); werr != .None do return {}, werr

	payload_obj, merr := materialize_view_internal(s, actor, domain_id, def, allocator)
	if merr != .None do return {}, merr

	raw_bytes := encode_view_payload_json(payload_obj, context.allocator)
	defer delete(raw_bytes)

	vkey := Record_Key{domain_id = domain_id, local_id = def.view_local_id}
	vrev := next_revision_id_for_key(s.db, vkey, "view", context.allocator)
	defer delete(vrev)

	mut := Record_Mutation{
		key         = vkey,
		revision_id = vrev,
		format_id   = "application/json",
		schema_id   = "orraea/knowledge-view-v1",
		payload     = raw_bytes,
		envelope = Record_Envelope{
			schema_version     = 1,
			lifecycle          = .Proposed,
			access_tier        = def.audience_access_tier,
			owner_principal_id = actor.principal_id,
			branch_id          = def.template.branch_id,
			has_branch_id      = len(def.template.branch_id) > 0,
			title              = def.title,
			family_data = Family_Data{
				family        = .Organizational,
				kind_label    = "knowledge_view",
				title         = def.title,
				maintained_by = "orraea-memory",
				has_maintained_by = true,
			},
		},
	}
	muts := [1]Record_Mutation{mut}
	crec, perr := publish(s, actor, Typed_Change_Set{commit_id = commit_id, idempotency_key = idempotency_key, records = muts[:]})
	if perr != .None {
		materialized_view_payload_destroy(&payload_obj, allocator)
		return {}, perr
	}
	commit_receipt_destroy(&crec)

	// Register dependency edges from view -> items so item mutation marks view stale!
	edges := make([]Dependency_Edge_Record, len(payload_obj.items), context.allocator)
	defer {
		for &ed in edges do delete(ed.edge_id, context.allocator)
		delete(edges)
	}
	for it, i in payload_obj.items {
		edges[i] = Dependency_Edge_Record{
			edge_id               = fmt.aprintf("ed-vw-%s-%d", commit_id, i, allocator = context.allocator),
			domain_id             = domain_id,
			dependent_kind        = "view",
			dependent_key         = vkey,
			dependent_revision_id = vrev,
			dep_role              = .Presented,
			pin_mode              = .Current_Head,
			target_key            = it.reference.key,
			has_target_key        = true,
			target_revision_id    = it.reference.revision_id,
			has_target_revision_id = true,
			policy_version        = 1,
			active                = true,
			created_commit_id     = commit_id,
		}
	}
	_ = register_dependency_edges(s, actor, edges)

	ak := fmt.aprintf("view:%s:%s", domain_id, def.view_local_id, allocator = context.allocator)
	defer delete(ak)
	_ = upsert_maintained_artifact_cas(s, actor, Maintained_Artifact_Record{
		artifact_key       = ak,
		domain_id          = domain_id,
		key                = vkey,
		revision_id        = vrev,
		artifact_kind      = "view",
		maintenance_state  = .Current,
		input_digest       = payload_obj.input_digest,
		access_tier        = def.audience_access_tier,
		owner_principal_id = actor.principal_id,
		updated_unix_ms    = now_unix_ms(),
		commit_id          = commit_id,
	}, false, "")

	return View_Read_Result{
		view_ref          = Record_Ref{key = clone_record_key(vkey, allocator), revision_id = strings.clone(vrev, allocator)},
		maintenance_state = .Current,
		current_ready     = true,
		payload           = payload_obj,
		elapsed_micros    = u64(time.duration_microseconds(time.tick_since(t0))),
	}, .None
}

view_refresh :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	view_key: Record_Key,
	commit_id: string,
	idempotency_key: string,
	allocator := context.allocator,
) -> (View_Read_Result, Memory_Error) {
	t0 := time.tick_now()
	if s == nil || s.db == nil || !validate_actor(actor) || !valid_id(commit_id) || !valid_id(idempotency_key) {
		return {}, .Invalid_Input
	}
	cur_r, err := read_current(s, actor, view_key, context.allocator)
	if err != .None do return {}, err
	defer stored_record_destroy(&cur_r, context.allocator)

	old_pay, ok_dec := decode_view_payload_json(cur_r.payload, context.allocator)
	if !ok_dec do return {}, .Typed_Record_Integrity
	defer materialized_view_payload_destroy(&old_pay, context.allocator)

	fresh_pay, merr := materialize_view_internal(s, actor, view_key.domain_id, old_pay.definition, allocator)
	if merr != .None do return {}, merr

	raw_bytes := encode_view_payload_json(fresh_pay, context.allocator)
	defer delete(raw_bytes)
	new_rev := next_revision_id_for_key(s.db, view_key, "view", context.allocator)
	defer delete(new_rev)

	mut := Record_Mutation{
		key                          = view_key,
		expected_current_revision_id = cur_r.revision_id,
		has_expected_current         = true,
		revision_id                  = new_rev,
		format_id                    = "application/json",
		schema_id                    = "orraea/knowledge-view-v1",
		payload                      = raw_bytes,
		envelope                     = cur_r.envelope,
	}
	muts := [1]Record_Mutation{mut}
	crec, perr := publish(s, actor, Typed_Change_Set{commit_id = commit_id, idempotency_key = idempotency_key, records = muts[:]})
	if perr != .None {
		materialized_view_payload_destroy(&fresh_pay, allocator)
		return {}, perr
	}
	commit_receipt_destroy(&crec)

	_, _ = deactivate_dependency_edges_for_dependent(s, actor, Record_Ref{key = view_key, revision_id = cur_r.revision_id})
	edges := make([]Dependency_Edge_Record, len(fresh_pay.items), context.allocator)
	defer {
		for &ed in edges do delete(ed.edge_id, context.allocator)
		delete(edges)
	}
	for it, i in fresh_pay.items {
		edges[i] = Dependency_Edge_Record{
			edge_id                = fmt.aprintf("ed-vwr-%s-%d", commit_id, i, allocator = context.allocator),
			domain_id              = view_key.domain_id,
			dependent_kind         = "view",
			dependent_key          = view_key,
			dependent_revision_id  = new_rev,
			dep_role               = .Presented,
			pin_mode               = .Current_Head,
			target_key             = it.reference.key,
			has_target_key         = true,
			target_revision_id     = it.reference.revision_id,
			has_target_revision_id = true,
			policy_version         = 1,
			active                 = true,
			created_commit_id      = commit_id,
		}
	}
	_ = register_dependency_edges(s, actor, edges)

	ak := fmt.aprintf("view:%s:%s", view_key.domain_id, view_key.local_id, allocator = context.allocator)
	defer delete(ak)
	_ = upsert_maintained_artifact_cas(s, actor, Maintained_Artifact_Record{
		artifact_key       = ak,
		domain_id          = view_key.domain_id,
		key                = view_key,
		revision_id        = new_rev,
		artifact_kind      = "view",
		maintenance_state  = .Current,
		input_digest       = fresh_pay.input_digest,
		access_tier        = cur_r.envelope.access_tier,
		owner_principal_id = cur_r.envelope.owner_principal_id,
		updated_unix_ms    = now_unix_ms(),
		commit_id          = commit_id,
	}, false, "")

	return View_Read_Result{
		view_ref          = Record_Ref{key = clone_record_key(view_key, allocator), revision_id = strings.clone(new_rev, allocator)},
		maintenance_state = .Current,
		current_ready     = true,
		payload           = fresh_pay,
		elapsed_micros    = u64(time.duration_microseconds(time.tick_since(t0))),
	}, .None
}

view_read :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	view_key: Record_Key,
	allow_stale := true,
	allocator := context.allocator,
) -> (View_Read_Result, Memory_Error) {
	t0 := time.tick_now()
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, .Invalid_Input
	cur_r, err := read_current(s, actor, view_key, context.allocator)
	if err != .None do return {}, err
	defer stored_record_destroy(&cur_r, context.allocator)

	pay, ok_dec := decode_view_payload_json(cur_r.payload, allocator)
	if !ok_dec do return {}, .Typed_Record_Integrity

	mstate := Maintenance_State.Current
	ak := fmt.aprintf("view:%s:%s", view_key.domain_id, view_key.local_id, allocator = context.allocator)
	defer delete(ak)
	ma, has_ma, ma_err := read_maintained_artifact(s, actor, view_key.domain_id, ak, context.allocator)
	if ma_err == .None && has_ma {
		mstate = ma.maintenance_state
		maintained_artifact_destroy(&ma, context.allocator)
	}

	if mstate != .Current && !allow_stale {
		materialized_view_payload_destroy(&pay, allocator)
		return {}, .Stale_Conflict
	}

	return View_Read_Result{
		view_ref          = Record_Ref{key = clone_record_key(view_key, allocator), revision_id = strings.clone(cur_r.revision_id, allocator)},
		maintenance_state = mstate,
		current_ready     = (mstate == .Current),
		payload           = pay,
		elapsed_micros    = u64(time.duration_microseconds(time.tick_since(t0))),
	}, .None
}

// ── Capabilities & Procedures ─────────────────────────────────────────────────

@(private)
encode_cap_payload_json :: proc(reg: Capability_Registration, allocator := context.allocator) -> []u8 {
	b := strings.builder_make(0, 512, allocator)
	strings.write_string(&b, `{"operation_id":`)
	json_write_str(&b, reg.operation_id)
	strings.write_string(&b, `,"implementation_id":`)
	json_write_str(&b, reg.implementation_id)
	strings.write_string(&b, `,"version":`)
	json_write_str(&b, reg.version)
	fmt.sbprintf(&b, `,"native_op":%d,"side_effect_class":%d,"reusable":%s`,
		int(reg.native_op), int(reg.side_effect_class), "true" if reg.reusable else "false")
	strings.write_string(&b, `,"input_schema_tag":`)
	json_write_str(&b, reg.input_schema_tag)
	strings.write_string(&b, `,"output_schema_tag":`)
	json_write_str(&b, reg.output_schema_tag)
	strings.write_string(&b, `,"allowed_domain_scopes":`)
	json_write_str_slice(&b, reg.allowed_domain_scopes)
	strings.write_string(&b, `,"known_limitations":`)
	json_write_str_slice(&b, reg.known_limitations)
	strings.write_byte(&b, '}')
	return b.buf[:]
}

@(private)
decode_cap_payload_json :: proc(raw: []u8, local_id: string, rev_id: string, tier: Access_Tier, allocator := context.allocator) -> (Capability_Registration, bool) {
	val, err := json.parse(raw, .JSON, false, context.allocator)
	if err != .None do return {}, false
	defer json.destroy_value(val)
	r, ok_r := val.(json.Object)
	if !ok_r do return {}, false
	no_i, _ := jv_i64(r, "native_op")
	sec_i, _ := jv_i64(r, "side_effect_class")
	return Capability_Registration{
		local_id              = strings.clone(local_id, allocator),
		revision_id           = strings.clone(rev_id, allocator),
		operation_id          = jv_str_default(r, "operation_id", allocator),
		implementation_id     = jv_str_default(r, "implementation_id", allocator),
		version               = jv_str_default(r, "version", allocator),
		native_op             = Native_Operation_Kind(no_i),
		access_tier           = tier,
		allowed_domain_scopes = jv_str_array(r, "allowed_domain_scopes", allocator),
		side_effect_class     = Side_Effect_Class(sec_i),
		reusable              = jv_bool(r, "reusable"),
		input_schema_tag      = jv_str_default(r, "input_schema_tag", allocator),
		output_schema_tag     = jv_str_default(r, "output_schema_tag", allocator),
		known_limitations     = jv_str_array(r, "known_limitations", allocator),
	}, true
}

capability_registration_destroy :: proc(reg: ^Capability_Registration, allocator := context.allocator) {
	if reg == nil do return
	delete(reg.local_id, allocator)
	delete(reg.revision_id, allocator)
	delete(reg.operation_id, allocator)
	delete(reg.implementation_id, allocator)
	delete(reg.version, allocator)
	str_slice_destroy(reg.allowed_domain_scopes, allocator)
	delete(reg.input_schema_tag, allocator)
	delete(reg.output_schema_tag, allocator)
	str_slice_destroy(reg.known_limitations, allocator)
	reg^ = {}
}

capability_register :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	domain_id: string,
	reg: Capability_Registration,
	commit_id: string,
	idempotency_key: string,
	allocator := context.allocator,
) -> (Record_Ref, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) || !valid_id(domain_id) ||
	   !valid_id(reg.local_id) || !valid_id(reg.revision_id) || !valid_id(reg.operation_id) {
		return {}, .Invalid_Input
	}
	payload := encode_cap_payload_json(reg, context.allocator)
	defer delete(payload)
	key := Record_Key{domain_id = domain_id, local_id = reg.local_id}
	mut := Record_Mutation{
		key         = key,
		revision_id = reg.revision_id,
		format_id   = "application/json",
		schema_id   = "orraea/capability-v1",
		payload     = payload,
		envelope = Record_Envelope{
			schema_version     = 1,
			lifecycle          = .Proposed,
			access_tier        = reg.access_tier,
			owner_principal_id = actor.principal_id,
			title              = reg.operation_id,
			family_data = Family_Data{
				family            = .Functional,
				kind_label        = "capability",
				operation_id      = reg.operation_id,
				implementation_id = reg.implementation_id,
				version           = reg.version,
				input_contract    = reg.input_schema_tag,
				output_contract   = reg.output_schema_tag,
			},
		},
	}
	muts := [1]Record_Mutation{mut}
	crec, err := publish(s, actor, Typed_Change_Set{commit_id = commit_id, idempotency_key = idempotency_key, records = muts[:]})
	if err != .None do return {}, err
	commit_receipt_destroy(&crec)
	return Record_Ref{key = clone_record_key(key, allocator), revision_id = strings.clone(reg.revision_id, allocator)}, .None
}

capability_resolve :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	cap_ref: Record_Ref,
	allocator := context.allocator,
) -> (Capability_Registration, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, .Invalid_Input
	rec, err := read_record(s, actor, cap_ref, context.allocator)
	if err != .None do return {}, err
	defer stored_record_destroy(&rec, context.allocator)
	if rec.envelope.family_data.family != .Functional || rec.envelope.family_data.kind_label != "capability" {
		return {}, .Typed_Record_Integrity
	}
	reg, ok_d := decode_cap_payload_json(rec.payload, cap_ref.key.local_id, cap_ref.revision_id, rec.envelope.access_tier, allocator)
	if !ok_d do return {}, .Typed_Record_Integrity
	return reg, .None
}

capability_check :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	input: Capability_Invocation_Input,
	allocator := context.allocator,
) -> Capability_Check_Report {
	reg, err := capability_resolve(s, actor, input.capability_ref, context.allocator)
	if err != .None {
		outc := Capability_Check_Outcome.Unauthorized if err == .Permission_Denied else .Unavailable
		return Capability_Check_Report{
			capability_ref = clone_record_ref(input.capability_ref, allocator),
			outcome        = outc,
			reason         = strings.clone("capability unreadable or unauthorized", allocator),
		}
	}
	defer capability_registration_destroy(&reg, context.allocator)

	if reg.input_schema_tag != input.expected_schema_tag {
		return Capability_Check_Report{
			capability_ref = clone_record_ref(input.capability_ref, allocator),
			outcome        = .Incompatible,
			reason         = fmt.aprintf("expected schema '%s' != registered '%s'", input.expected_schema_tag, reg.input_schema_tag, allocator = allocator),
		}
	}

	if len(reg.allowed_domain_scopes) > 0 {
		allowed_dom := false
		for d in reg.allowed_domain_scopes {
			if d == actor.domain_id || d == "*" { allowed_dom = true; break }
		}
		if !allowed_dom {
			return Capability_Check_Report{
				capability_ref = clone_record_ref(input.capability_ref, allocator),
				outcome        = .Unauthorized,
				reason         = strings.clone("actor domain not in capability allowed_domain_scopes", allocator),
			}
		}
	}

	for iref in input.input_refs {
		ir, ierr := read_record(s, actor, iref, context.allocator)
		if ierr != .None {
			return Capability_Check_Report{
				capability_ref = clone_record_ref(input.capability_ref, allocator),
				outcome        = .Unauthorized if ierr == .Permission_Denied else .Unavailable,
				reason         = strings.clone("input artifact unauthorized or missing", allocator),
			}
		}
		stored_record_destroy(&ir, context.allocator)
	}

	return Capability_Check_Report{
		capability_ref = clone_record_ref(input.capability_ref, allocator),
		outcome        = .Applicable_And_Authorized,
		reason         = strings.clone("ok", allocator),
	}
}

capability_invoke :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	input: Capability_Invocation_Input,
	allocator := context.allocator,
) -> (Capability_Invocation_Outcome, Memory_Error) {
	t0 := time.tick_now()
	if s == nil || s.db == nil || !validate_actor(actor) || !valid_id(input.idempotency_key) do return {}, .Invalid_Input

	chk := capability_check(s, actor, input, context.allocator)
	defer capability_check_report_destroy(&chk, context.allocator)
	if chk.outcome != .Applicable_And_Authorized {
		return Capability_Invocation_Outcome{
			execution_id = strings.clone(input.idempotency_key, allocator),
			disposition  = .Denied_Or_Incompatible,
			status       = .Failed,
			detail       = strings.clone(chk.reason, allocator),
			elapsed_micros = u64(time.duration_microseconds(time.tick_since(t0))),
		}, .None
	}

	reg, rerr := capability_resolve(s, actor, input.capability_ref, context.allocator)
	if rerr != .None do return {}, rerr
	defer capability_registration_destroy(&reg, context.allocator)

	// Build deterministic input_digest & dependency_digest
	id_b := strings.builder_make(0, 256, context.allocator)
	defer strings.builder_destroy(&id_b)
	dd_b := strings.builder_make(0, 128, context.allocator)
	defer strings.builder_destroy(&dd_b)
	vhashes := make([]Verified_Artifact_Hash, len(input.input_refs), allocator)
	fmt.sbprintf(&id_b, "%s:%s:%s", reg.operation_id, reg.version, reg.implementation_id)
	for iref, i in input.input_refs {
		ir, ierr := read_record(s, actor, iref, context.allocator)
		if ierr != .None {
			for k in 0 ..< i { delete(vhashes[k].local_id, allocator); delete(vhashes[k].digest, allocator) }
			delete(vhashes, allocator)
			return {}, ierr
		}
		fmt.sbprintf(&id_b, "|%s:%s:%s", iref.key.local_id, iref.revision_id, ir.payload_digest)
		fmt.sbprintf(&dd_b, "|%s", lifecycle_str(ir.envelope.lifecycle))
		vhashes[i] = Verified_Artifact_Hash{
			local_id = strings.clone(iref.key.local_id, allocator),
			digest   = strings.clone(ir.payload_digest, allocator),
			bytes    = len(ir.payload),
		}
		stored_record_destroy(&ir, context.allocator)
	}
	in_dig := sha256_hex(transmute([]u8)strings.to_string(id_b), allocator)
	dep_dig := sha256_hex(transmute([]u8)strings.to_string(dd_b), allocator)

	// Reuse check for Pure / Read_Only_Compute reusable capabilities!
	if input.allow_reuse && reg.reusable && reg.side_effect_class == .Pure_Read_Only {
		cached, found, ferr := find_reusable_functional_execution(s, actor, Reusable_Execution_Query{
			domain_id          = actor.domain_id,
			capability_id      = reg.operation_id,
			capability_version = reg.version,
			implementation_id  = reg.implementation_id,
			input_digest       = in_dig,
			dependency_digest  = dep_dig,
		}, allocator)
		if ferr == .None && found {
			defer delete(cached.domain_id, allocator)
			defer delete(cached.capability_id, allocator)
			defer delete(cached.capability_version, allocator)
			defer delete(cached.implementation_id, allocator)
			defer delete(cached.input_digest, allocator)
			defer delete(cached.dependency_digest, allocator)
			defer delete(cached.receipt_json, allocator)
			if cached.status == .Succeeded {
				return Capability_Invocation_Outcome{
					execution_id      = cached.execution_id,
					disposition       = .Reused_Cached,
					status            = .Succeeded,
					output_ref        = cached.output_ref,
					has_output_ref    = cached.has_output_ref,
					input_digest      = in_dig,
					dependency_digest = dep_dig,
					verified_hashes   = vhashes,
					elapsed_micros    = u64(time.duration_microseconds(time.tick_since(t0))),
					detail            = strings.clone("reused cached deterministic functional execution", allocator),
				}, .None
			}
			delete(cached.execution_id, allocator)
			record_ref_destroy(&cached.output_ref, allocator)
		}
	}

	exec_id := fmt.aprintf("exec-%s-%s", reg.operation_id, input.idempotency_key, allocator = allocator)
	out_ref: Record_Ref
	has_out := false

	// Execute real deterministic native operation
	switch reg.native_op {
	case .Manifest_Integrity_Verify:
		irep, ierr := memory_integrity_check(s)
		if ierr != .None || !irep.sqlite_ok || irep.payload_digest_mismatches != 0 {
			for &vh in vhashes { delete(vh.local_id, allocator); delete(vh.digest, allocator) }
			delete(vhashes, allocator)
			delete(in_dig, allocator); delete(dep_dig, allocator); delete(exec_id, allocator)
			return {}, .Typed_Record_Integrity
		}
	case .Derived_Report_Build:
		if input.has_output_local_id && valid_id(input.output_local_id) {
			okey := Record_Key{domain_id = actor.domain_id, local_id = input.output_local_id}
			orev := next_revision_id_for_key(s.db, okey, "capout", context.allocator)
			defer delete(orev)
			ob := strings.builder_make(0, 256, context.allocator)
			defer strings.builder_destroy(&ob)
			fmt.sbprintf(&ob, "# Derived Report (%s)\ninput_digest=%s\n", reg.operation_id, in_dig)
			for vh in vhashes do fmt.sbprintf(&ob, "- %s sha256=%s (%d B)\n", vh.local_id, vh.digest, vh.bytes)
			mut := Record_Mutation{
				key         = okey,
				revision_id = orev,
				format_id   = "text/plain",
				schema_id   = "orraea/derived-report-v1",
				payload     = ob.buf[:],
				envelope = Record_Envelope{
					schema_version     = 1,
					lifecycle          = .Proposed,
					access_tier        = .Domain_Shared,
					owner_principal_id = actor.principal_id,
					title              = input.output_local_id,
					family_data = Family_Data{family = .Computational, kind_label = "derived_artifact", producer_id = reg.implementation_id},
				},
			}
			muts := [1]Record_Mutation{mut}
			cid := fmt.aprintf("cap-%s", input.idempotency_key, allocator = context.allocator)
			defer delete(cid)
			crec, perr := publish(s, actor, Typed_Change_Set{commit_id = cid, idempotency_key = cid, records = muts[:]})
			if perr == .None {
				commit_receipt_destroy(&crec)
				out_ref = Record_Ref{key = clone_record_key(okey, allocator), revision_id = strings.clone(orev, allocator)}
				has_out = true
			}
		}
	case .Claim_Revalidation_Op:
		if len(input.input_refs) > 0 {
			rr, rerr2 := revalidate_affected_closure(s, actor, input.input_refs[0].key, false, context.allocator)
			if rerr2 == .None do revalidation_receipt_destroy(&rr, context.allocator)
		}
	case .View_Refresh_Op:
		if len(input.input_refs) > 0 {
			vr, verr := view_refresh(s, actor, input.input_refs[0].key, input.idempotency_key, input.idempotency_key, context.allocator)
			if verr == .None {
				out_ref = Record_Ref{key = clone_record_key(vr.view_ref.key, allocator), revision_id = strings.clone(vr.view_ref.revision_id, allocator)}
				has_out = true
				view_read_result_destroy(&vr, context.allocator)
			}
		}
	}

	_ = record_functional_execution(s, actor, Functional_Execution_Record{
		execution_id       = exec_id,
		domain_id          = actor.domain_id,
		capability_id      = reg.operation_id,
		capability_version = reg.version,
		implementation_id  = reg.implementation_id,
		input_digest       = in_dig,
		dependency_digest  = dep_dig,
		reusable           = reg.reusable,
		side_effect_class  = reg.side_effect_class,
		status             = .Succeeded,
		output_ref         = out_ref,
		has_output_ref     = has_out,
		receipt_json       = "{}",
		created_unix_ms    = now_unix_ms(),
	})

	return Capability_Invocation_Outcome{
		execution_id      = exec_id,
		disposition       = .Executed_Fresh,
		status            = .Succeeded,
		output_ref        = out_ref,
		has_output_ref    = has_out,
		input_digest      = in_dig,
		dependency_digest = dep_dig,
		verified_hashes   = vhashes,
		elapsed_micros    = u64(time.duration_microseconds(time.tick_since(t0))),
		detail            = strings.clone("executed fresh capability", allocator),
	}, .None
}

procedure_register :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	domain_id: string,
	spec: Procedure_Spec,
	rev_id: string,
	access_tier: Access_Tier,
	commit_id: string,
	idempotency_key: string,
	allocator := context.allocator,
) -> (Record_Ref, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) || !valid_id(domain_id) || !valid_id(spec.procedure_id) {
		return {}, .Invalid_Input
	}
	b := strings.builder_make(0, 512, context.allocator)
	defer strings.builder_destroy(&b)
	strings.write_string(&b, `{"procedure_id":`)
	json_write_str(&b, spec.procedure_id)
	strings.write_string(&b, `,"title":`)
	json_write_str(&b, spec.title)
	strings.write_string(&b, `,"version":`)
	json_write_str(&b, spec.version)
	strings.write_string(&b, `,"steps":[`)
	for st, i in spec.steps {
		if i > 0 do strings.write_byte(&b, ',')
		strings.write_string(&b, `{"step_id":`)
		json_write_str(&b, st.step_id)
		strings.write_string(&b, `,"capability_ref":`)
		json_write_record_ref(&b, st.capability_ref)
		strings.write_string(&b, `,"expected_schema_tag":`)
		json_write_str(&b, st.expected_schema_tag)
		fmt.sbprintf(&b, `,"halt_on_failure":%s`, "true" if st.halt_on_failure else "false")
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "]}")

	key := Record_Key{domain_id = domain_id, local_id = spec.procedure_id}
	mut := Record_Mutation{
		key         = key,
		revision_id = rev_id,
		format_id   = "application/json",
		schema_id   = "orraea/procedure-v1",
		payload     = b.buf[:],
		envelope = Record_Envelope{
			schema_version     = 1,
			lifecycle          = .Proposed,
			access_tier        = access_tier,
			owner_principal_id = actor.principal_id,
			title              = spec.title,
			family_data        = Family_Data{family = .Functional, kind_label = "procedure", operation_id = spec.procedure_id, version = spec.version},
		},
	}
	muts := [1]Record_Mutation{mut}
	crec, err := publish(s, actor, Typed_Change_Set{commit_id = commit_id, idempotency_key = idempotency_key, records = muts[:]})
	if err != .None do return {}, err
	commit_receipt_destroy(&crec)
	return Record_Ref{key = clone_record_key(key, allocator), revision_id = strings.clone(rev_id, allocator)}, .None
}

procedure_read :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	proc_ref: Record_Ref,
	allocator := context.allocator,
) -> (Procedure_Spec, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, .Invalid_Input
	rec, err := read_record(s, actor, proc_ref, context.allocator)
	if err != .None do return {}, err
	defer stored_record_destroy(&rec, context.allocator)
	val, jerr := json.parse(rec.payload, .JSON, false, context.allocator)
	if jerr != .None do return {}, .Typed_Record_Integrity
	defer json.destroy_value(val)
	r, ok_r := val.(json.Object)
	if !ok_r do return {}, .Typed_Record_Integrity

	var_steps: []Procedure_Step
	if sarr, ok_s := r["steps"].(json.Array); ok_s && len(sarr) > 0 {
		var_steps = make([]Procedure_Step, len(sarr), allocator)
		for sv, i in sarr {
			if so, ok_so := sv.(json.Object); ok_so {
				cref, _ := jv_opt_ref(so, "capability_ref", allocator)
				var_steps[i] = Procedure_Step{
					step_id             = jv_str_default(so, "step_id", allocator),
					capability_ref      = cref,
					expected_schema_tag = jv_str_default(so, "expected_schema_tag", allocator),
					halt_on_failure     = jv_bool(so, "halt_on_failure"),
				}
			}
		}
	}
	return Procedure_Spec{
		procedure_id = jv_str_default(r, "procedure_id", allocator),
		title        = jv_str_default(r, "title", allocator),
		version      = jv_str_default(r, "version", allocator),
		steps        = var_steps,
	}, .None
}

// ── Experiences ───────────────────────────────────────────────────────────────

experience_record :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	domain_id: string,
	input: Experience_Input,
	commit_id: string,
	idempotency_key: string,
	allocator := context.allocator,
) -> (Record_Ref, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) || !valid_id(domain_id) || !valid_id(input.local_id) || !valid_id(input.revision_id) {
		return {}, .Invalid_Input
	}
	ts := now_unix_ms()
	b := strings.builder_make(0, 512, context.allocator)
	defer strings.builder_destroy(&b)
	strings.write_string(&b, `{"kind":`)
	fmt.sbprintf(&b, `%d,"actor_principal_id":`, int(input.kind))
	json_write_str(&b, actor.principal_id)
	strings.write_string(&b, `,"has_action_id":`)
	strings.write_string(&b, "true" if input.has_action_id else "false")
	strings.write_string(&b, `,"action_id":`)
	json_write_str(&b, input.action_id)
	strings.write_string(&b, `,"has_tool":`)
	strings.write_string(&b, "true" if input.has_tool else "false")
	strings.write_string(&b, `,"tool":`)
	json_write_str(&b, input.tool)
	fmt.sbprintf(&b, `,"outcome_class":%d,"outcome_summary":`, int(input.outcome_class))
	json_write_str(&b, input.outcome_summary)
	strings.write_string(&b, `,"has_failure_note":`)
	strings.write_string(&b, "true" if input.has_failure_note else "false")
	strings.write_string(&b, `,"failure_or_warning_note":`)
	json_write_str(&b, input.failure_or_warning_note)
	strings.write_string(&b, `,"raw_trace_refs":`)
	json_write_ref_slice(&b, input.raw_trace_refs)
	strings.write_string(&b, `,"has_task_ref":`)
	strings.write_string(&b, "true" if input.has_task_ref else "false")
	strings.write_string(&b, `,"task_ref":`)
	json_write_opt_ref(&b, input.has_task_ref, input.task_ref)
	strings.write_string(&b, `,"related_refs":`)
	json_write_ref_slice(&b, input.related_refs)
	strings.write_string(&b, `,"metadata_tags":`)
	json_write_str_slice(&b, input.metadata_tags)
	fmt.sbprintf(&b, `,"recorded_unix_ms":%d`, ts)
	strings.write_byte(&b, '}')

	key := Record_Key{domain_id = domain_id, local_id = input.local_id}
	mut := Record_Mutation{
		key         = key,
		revision_id = input.revision_id,
		format_id   = "application/json",
		schema_id   = "orraea/experience-v1",
		payload     = b.buf[:],
		envelope = Record_Envelope{
			schema_version     = 1,
			lifecycle          = .Proposed,
			access_tier        = input.access_tier,
			owner_principal_id = actor.principal_id,
			title              = input.title,
			family_data = Family_Data{
				family        = .Experiential,
				kind_label    = "action",
				actor         = actor.principal_id,
				action_id     = input.action_id,
				has_action_id = input.has_action_id,
				tool          = input.tool,
				has_tool      = input.has_tool,
				outcome       = input.outcome_summary,
				has_outcome   = true,
			},
		},
	}
	muts := [1]Record_Mutation{mut}
	crec, err := publish(s, actor, Typed_Change_Set{commit_id = commit_id, idempotency_key = idempotency_key, records = muts[:]})
	if err != .None do return {}, err
	commit_receipt_destroy(&crec)
	return Record_Ref{key = clone_record_key(key, allocator), revision_id = strings.clone(input.revision_id, allocator)}, .None
}

experience_inspect :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	exp_ref: Record_Ref,
	allocator := context.allocator,
) -> (Experience_Inspect_View, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, .Invalid_Input
	rec, err := read_record(s, actor, exp_ref, context.allocator)
	if err != .None do return {}, err
	defer stored_record_destroy(&rec, context.allocator)
	val, jerr := json.parse(rec.payload, .JSON, false, context.allocator)
	if jerr != .None do return {}, .Typed_Record_Integrity
	defer json.destroy_value(val)
	r, ok_r := val.(json.Object)
	if !ok_r do return {}, .Typed_Record_Integrity

	ki, _ := jv_i64(r, "kind")
	oi, _ := jv_i64(r, "outcome_class")
	ts, _ := jv_u64(r, "recorded_unix_ms")
	tref, has_tr := jv_opt_ref(r, "task_ref", allocator)
	return Experience_Inspect_View{
		reference   = clone_record_ref(exp_ref, allocator),
		lifecycle   = rec.envelope.lifecycle,
		access_tier = rec.envelope.access_tier,
		title       = strings.clone(rec.envelope.title, allocator),
		payload = Experience_Stored_Payload{
			kind                    = Experience_Kind(ki),
			actor_principal_id      = jv_str_default(r, "actor_principal_id", allocator),
			action_id               = jv_str_default(r, "action_id", allocator),
			has_action_id           = jv_bool(r, "has_action_id"),
			tool                    = jv_str_default(r, "tool", allocator),
			has_tool                = jv_bool(r, "has_tool"),
			outcome_class           = Experience_Outcome_Class(oi),
			outcome_summary         = jv_str_default(r, "outcome_summary", allocator),
			failure_or_warning_note = jv_str_default(r, "failure_or_warning_note", allocator),
			has_failure_note        = jv_bool(r, "has_failure_note"),
			raw_trace_refs          = jv_ref_array(r, "raw_trace_refs", allocator),
			task_ref                = tref,
			has_task_ref            = has_tr,
			related_refs            = jv_ref_array(r, "related_refs", allocator),
			metadata_tags           = jv_str_array(r, "metadata_tags", allocator),
			recorded_unix_ms        = ts,
		},
	}, .None
}

// ── Durable Tasks (12 Lifecycle Ops) & Lifeboat Continuity Recruitment ──────────

@(private)
encode_task_state_json :: proc(t: Task_State_Payload, allocator := context.allocator) -> []u8 {
	b := strings.builder_make(0, 512, allocator)
	strings.write_string(&b, `{"task_id":`)
	json_write_str(&b, t.task_id)
	strings.write_string(&b, `,"title":`)
	json_write_str(&b, t.title)
	strings.write_string(&b, `,"objective":`)
	json_write_str(&b, t.objective)
	strings.write_string(&b, `,"owner_principal_id":`)
	json_write_str(&b, t.owner_principal_id)
	strings.write_string(&b, `,"has_project_id":`)
	strings.write_string(&b, "true" if t.has_project_id else "false")
	strings.write_string(&b, `,"project_id":`)
	json_write_str(&b, t.project_id)
	fmt.sbprintf(&b, `,"status":%d,"access_tier":%d,"updated_unix_ms":%d`, int(t.status), int(t.access_tier), t.updated_unix_ms)
	strings.write_string(&b, `,"has_reason":`)
	strings.write_string(&b, "true" if t.has_reason else "false")
	strings.write_string(&b, `,"cancellation_or_failure_reason":`)
	json_write_str(&b, t.cancellation_or_failure_reason)
	strings.write_string(&b, `,"has_due_coordinate":`)
	strings.write_string(&b, "true" if t.has_due_coordinate else "false")
	strings.write_string(&b, `,"due_coordinate":`)
	json_write_str(&b, t.due_coordinate)
	strings.write_string(&b, `,"completion_evidence":`)
	json_write_ref_slice(&b, t.completion_evidence)

	strings.write_string(&b, `,"blockers":[`)
	for bl, i in t.blockers {
		if i > 0 do strings.write_byte(&b, ',')
		strings.write_string(&b, `{"blocker_id":`)
		json_write_str(&b, bl.blocker_id)
		strings.write_string(&b, `,"reason":`)
		json_write_str(&b, bl.reason)
		strings.write_string(&b, `,"target_ref":`)
		json_write_opt_ref(&b, bl.has_target_ref, bl.target_ref)
		fmt.sbprintf(&b, `,"resolved":%s,"has_resolution_note":%s,"resolution_note":`,
			"true" if bl.resolved else "false", "true" if bl.has_resolution_note else "false")
		json_write_str(&b, bl.resolution_note)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, `],"dependencies":[`)
	for dp, i in t.dependencies {
		if i > 0 do strings.write_byte(&b, ',')
		strings.write_string(&b, `{"target_ref":`)
		json_write_record_ref(&b, dp.target_ref)
		fmt.sbprintf(&b, `,"role":%d,"pin_mode":%d`, int(dp.role), int(dp.pin_mode))
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, `],"checkpoints":[`)
	for cp, i in t.checkpoints {
		if i > 0 do strings.write_byte(&b, ',')
		strings.write_string(&b, `{"checkpoint_id":`)
		json_write_str(&b, cp.checkpoint_id)
		strings.write_string(&b, `,"summary":`)
		json_write_str(&b, cp.summary)
		fmt.sbprintf(&b, `,"has_cursor":%s,"cursor":`, "true" if cp.has_cursor else "false")
		json_write_str(&b, cp.cursor)
		fmt.sbprintf(&b, `,"updated_unix_ms":%d`, cp.updated_unix_ms)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "]}")
	return b.buf[:]
}

@(private)
decode_task_state_json :: proc(raw: []u8, allocator := context.allocator) -> (Task_State_Payload, bool) {
	val, err := json.parse(raw, .JSON, false, context.allocator)
	if err != .None do return {}, false
	defer json.destroy_value(val)
	r, ok_r := val.(json.Object)
	if !ok_r do return {}, false

	st_i, _ := jv_i64(r, "status")
	at_i, _ := jv_i64(r, "access_tier")
	ums, _ := jv_u64(r, "updated_unix_ms")

	var_bl: []Task_Blocker
	if barr, ok_b := r["blockers"].(json.Array); ok_b && len(barr) > 0 {
		var_bl = make([]Task_Blocker, len(barr), allocator)
		for bv, i in barr {
			if bo, ok_bo := bv.(json.Object); ok_bo {
				tr, has_tr := jv_opt_ref(bo, "target_ref", allocator)
				var_bl[i] = Task_Blocker{
					blocker_id          = jv_str_default(bo, "blocker_id", allocator),
					reason              = jv_str_default(bo, "reason", allocator),
					target_ref          = tr,
					has_target_ref      = has_tr,
					resolved            = jv_bool(bo, "resolved"),
					resolution_note     = jv_str_default(bo, "resolution_note", allocator),
					has_resolution_note = jv_bool(bo, "has_resolution_note"),
				}
			}
		}
	}

	var_dp: []Task_Dependency_Spec
	if darr, ok_d := r["dependencies"].(json.Array); ok_d && len(darr) > 0 {
		var_dp = make([]Task_Dependency_Spec, len(darr), allocator)
		for dv, i in darr {
			if do_o, ok_do := dv.(json.Object); ok_do {
				tr, _ := jv_opt_ref(do_o, "target_ref", allocator)
				ri, _ := jv_i64(do_o, "role")
				pi, _ := jv_i64(do_o, "pin_mode")
				var_dp[i] = Task_Dependency_Spec{target_ref = tr, role = Dependency_Role(ri), pin_mode = Pin_Mode(pi)}
			}
		}
	}

	var_cp: []Task_Checkpoint
	if carr, ok_c := r["checkpoints"].(json.Array); ok_c && len(carr) > 0 {
		var_cp = make([]Task_Checkpoint, len(carr), allocator)
		for cv, i in carr {
			if co, ok_co := cv.(json.Object); ok_co {
				cums, _ := jv_u64(co, "updated_unix_ms")
				var_cp[i] = Task_Checkpoint{
					checkpoint_id   = jv_str_default(co, "checkpoint_id", allocator),
					summary         = jv_str_default(co, "summary", allocator),
					cursor          = jv_str_default(co, "cursor", allocator),
					has_cursor      = jv_bool(co, "has_cursor"),
					updated_unix_ms = cums,
				}
			}
		}
	}

	return Task_State_Payload{
		task_id                        = jv_str_default(r, "task_id", allocator),
		title                          = jv_str_default(r, "title", allocator),
		objective                      = jv_str_default(r, "objective", allocator),
		owner_principal_id             = jv_str_default(r, "owner_principal_id", allocator),
		project_id                     = jv_str_default(r, "project_id", allocator),
		has_project_id                 = jv_bool(r, "has_project_id"),
		status                         = Task_Status(st_i),
		blockers                       = var_bl,
		dependencies                   = var_dp,
		checkpoints                    = var_cp,
		completion_evidence            = jv_ref_array(r, "completion_evidence", allocator),
		cancellation_or_failure_reason = jv_str_default(r, "cancellation_or_failure_reason", allocator),
		has_reason                     = jv_bool(r, "has_reason"),
		due_coordinate                 = jv_str_default(r, "due_coordinate", allocator),
		has_due_coordinate             = jv_bool(r, "has_due_coordinate"),
		access_tier                    = Access_Tier(at_i),
		updated_unix_ms                = ums,
	}, true
}

@(private)
publish_task_revision :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	key: Record_Key,
	expected_rev: string,
	has_expected: bool,
	new_rev: string,
	st: Task_State_Payload,
	commit_id: string,
	idem_key: string,
	allocator := context.allocator,
) -> (Record_Ref, Memory_Error) {
	pay := encode_task_state_json(st, context.allocator)
	defer delete(pay)
	lc := Lifecycle.Working
	if st.status == .Completed do lc = .Proposed
	else if st.status == .Cancelled do lc = .Withdrawn
	rat := st.cancellation_or_failure_reason if (lc == .Withdrawn && st.has_reason) else ("task cancelled" if lc == .Withdrawn else "")
	mut := Record_Mutation{
		key                          = key,
		expected_current_revision_id = expected_rev,
		has_expected_current         = has_expected,
		revision_id                  = new_rev,
		format_id                    = "application/json",
		schema_id                    = "orraea/task-state-v1",
		payload                      = pay,
		envelope = Record_Envelope{
			schema_version          = 1,
			lifecycle               = lc,
			access_tier             = st.access_tier,
			owner_principal_id      = st.owner_principal_id,
			title                   = st.title,
			authority_rationale     = rat,
			has_authority_rationale = len(rat) > 0,
			family_data = Family_Data{
				family           = .Collaborative,
				kind_label       = "obligation",
				author_id        = st.owner_principal_id,
				obligation_state = fmt.tprintf("status_%d", int(st.status)),
				has_obligation_state = true,
				project_id       = st.project_id,
			},
		},
	}
	muts := [1]Record_Mutation{mut}
	crec, err := publish(s, actor, Typed_Change_Set{commit_id = commit_id, idempotency_key = idem_key, records = muts[:]})
	if err != .None do return {}, err
	commit_receipt_destroy(&crec)

	if has_expected {
		_, _ = deactivate_dependency_edges_for_dependent(s, actor, Record_Ref{key = key, revision_id = expected_rev})
	}
	if len(st.dependencies) > 0 {
		edges := make([]Dependency_Edge_Record, len(st.dependencies), context.allocator)
		defer {
			for &ed in edges do delete(ed.edge_id, context.allocator)
			delete(edges)
		}
		for dp, i in st.dependencies {
			edges[i] = Dependency_Edge_Record{
				edge_id                = fmt.aprintf("ed-tsk-%s-%d", commit_id, i, allocator = context.allocator),
				domain_id              = key.domain_id,
				dependent_kind         = "task",
				dependent_key          = key,
				dependent_revision_id  = new_rev,
				dep_role               = dp.role,
				pin_mode               = dp.pin_mode,
				target_key             = dp.target_ref.key,
				has_target_key         = true,
				target_revision_id     = dp.target_ref.revision_id,
				has_target_revision_id = true,
				policy_version         = 1,
				active                 = true,
				created_commit_id      = commit_id,
			}
		}
		_ = register_dependency_edges(s, actor, edges)
	}
	return Record_Ref{key = clone_record_key(key, allocator), revision_id = strings.clone(new_rev, allocator)}, .None
}

task_create :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	domain_id: string,
	input: Task_Create_Input,
	commit_id: string,
	idempotency_key: string,
	allocator := context.allocator,
) -> (Record_Ref, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) || !valid_id(domain_id) ||
	   !valid_id(input.local_id) || !valid_id(input.revision_id) || len(strings.trim_space(input.title)) == 0 {
		return {}, .Invalid_Input
	}
	st := Task_State_Payload{
		task_id            = input.local_id,
		title              = input.title,
		objective          = input.objective,
		owner_principal_id = actor.principal_id,
		project_id         = input.project_id,
		has_project_id     = input.has_project_id,
		status             = .Pending,
		dependencies       = input.dependencies,
		due_coordinate     = input.due_coordinate,
		has_due_coordinate = input.has_due_coordinate,
		access_tier        = input.access_tier,
		updated_unix_ms    = now_unix_ms(),
	}
	return publish_task_revision(s, actor, Record_Key{domain_id, input.local_id}, "", false, input.revision_id, st, commit_id, idempotency_key, allocator)
}

task_read :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	task_ref: Record_Ref,
	allocator := context.allocator,
) -> (Task_State_Payload, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, .Invalid_Input
	rec, err := read_record(s, actor, task_ref, context.allocator)
	if err != .None do return {}, err
	defer stored_record_destroy(&rec, context.allocator)
	st, ok_d := decode_task_state_json(rec.payload, allocator)
	if !ok_d do return {}, .Typed_Record_Integrity
	return st, .None
}

@(private)
load_current_task :: proc(s: ^Memory_Store, actor: Request_Actor, key: Record_Key) -> (string, Task_State_Payload, Memory_Error) {
	cur, err := read_current(s, actor, key, context.allocator)
	if err != .None do return "", {}, err
	rev := strings.clone(cur.revision_id, context.allocator)
	stored_record_destroy(&cur, context.allocator)
	st, terr := task_read(s, actor, Record_Ref{key = key, revision_id = rev}, context.allocator)
	if terr != .None {
		delete(rev)
		return "", {}, terr
	}
	return rev, st, .None
}

task_claim :: proc(s: ^Memory_Store, actor: Request_Actor, task_key: Record_Key, commit_id: string, idempotency_key: string, allocator := context.allocator) -> (Record_Ref, Memory_Error) {
	rev, st, err := load_current_task(s, actor, task_key)
	if err != .None do return {}, err
	defer { delete(rev); task_state_destroy(&st, context.allocator) }
	if st.status != .Pending && st.status != .Suspended do return {}, .Invalid_Input
	st.status = .Active
	st.updated_unix_ms = now_unix_ms()
	nrev := next_revision_id_for_key(s.db, task_key, "tsk", context.allocator)
	defer delete(nrev)
	return publish_task_revision(s, actor, task_key, rev, true, nrev, st, commit_id, idempotency_key, allocator)
}

task_add_blocker :: proc(s: ^Memory_Store, actor: Request_Actor, task_key: Record_Key, blocker: Task_Blocker, commit_id: string, idempotency_key: string, allocator := context.allocator) -> (Record_Ref, Memory_Error) {
	if !valid_id(blocker.blocker_id) || len(strings.trim_space(blocker.reason)) == 0 do return {}, .Invalid_Input
	rev, st, err := load_current_task(s, actor, task_key)
	if err != .None do return {}, err
	defer { delete(rev); task_state_destroy(&st, context.allocator) }
	if st.status == .Completed || st.status == .Cancelled do return {}, .Invalid_Input

	nb := make([]Task_Blocker, len(st.blockers) + 1, context.allocator)
	for b, i in st.blockers do nb[i] = b
	nb[len(st.blockers)] = Task_Blocker{
		blocker_id     = strings.clone(blocker.blocker_id, context.allocator),
		reason         = strings.clone(blocker.reason, context.allocator),
		target_ref     = clone_record_ref(blocker.target_ref, context.allocator),
		has_target_ref = blocker.has_target_ref,
		resolved       = false,
	}
	delete(st.blockers, context.allocator)
	st.blockers = nb
	st.status = .Blocked
	st.updated_unix_ms = now_unix_ms()
	nrev := next_revision_id_for_key(s.db, task_key, "tsk", context.allocator)
	defer delete(nrev)
	return publish_task_revision(s, actor, task_key, rev, true, nrev, st, commit_id, idempotency_key, allocator)
}

task_resolve_blocker :: proc(s: ^Memory_Store, actor: Request_Actor, task_key: Record_Key, blocker_id: string, note: string, commit_id: string, idempotency_key: string, allocator := context.allocator) -> (Record_Ref, Memory_Error) {
	rev, st, err := load_current_task(s, actor, task_key)
	if err != .None do return {}, err
	defer { delete(rev); task_state_destroy(&st, context.allocator) }

	found := false
	any_open := false
	for &b in st.blockers {
		if b.blocker_id == blocker_id {
			found = true
			b.resolved = true
			delete(b.resolution_note, context.allocator)
			b.resolution_note = strings.clone(note, context.allocator)
			b.has_resolution_note = len(note) > 0
		} else if !b.resolved {
			any_open = true
		}
	}
	if !found do return {}, .Resource_Not_Found
	if st.status == .Blocked && !any_open do st.status = .Active
	st.updated_unix_ms = now_unix_ms()
	nrev := next_revision_id_for_key(s.db, task_key, "tsk", context.allocator)
	defer delete(nrev)
	return publish_task_revision(s, actor, task_key, rev, true, nrev, st, commit_id, idempotency_key, allocator)
}

task_suspend :: proc(s: ^Memory_Store, actor: Request_Actor, task_key: Record_Key, reason: string, commit_id: string, idempotency_key: string, allocator := context.allocator) -> (Record_Ref, Memory_Error) {
	rev, st, err := load_current_task(s, actor, task_key)
	if err != .None do return {}, err
	defer { delete(rev); task_state_destroy(&st, context.allocator) }
	if st.status == .Completed || st.status == .Cancelled do return {}, .Invalid_Input
	st.status = .Suspended
	delete(st.cancellation_or_failure_reason, context.allocator)
	st.cancellation_or_failure_reason = strings.clone(reason, context.allocator)
	st.has_reason = len(reason) > 0
	st.updated_unix_ms = now_unix_ms()
	nrev := next_revision_id_for_key(s.db, task_key, "tsk", context.allocator)
	defer delete(nrev)
	return publish_task_revision(s, actor, task_key, rev, true, nrev, st, commit_id, idempotency_key, allocator)
}

task_checkpoint :: proc(s: ^Memory_Store, actor: Request_Actor, task_key: Record_Key, cp: Task_Checkpoint, commit_id: string, idempotency_key: string, allocator := context.allocator) -> (Record_Ref, Memory_Error) {
	if !valid_id(cp.checkpoint_id) do return {}, .Invalid_Input
	rev, st, err := load_current_task(s, actor, task_key)
	if err != .None do return {}, err
	defer { delete(rev); task_state_destroy(&st, context.allocator) }

	nc := make([]Task_Checkpoint, len(st.checkpoints) + 1, context.allocator)
	for c0, i in st.checkpoints do nc[i] = c0
	nc[len(st.checkpoints)] = Task_Checkpoint{
		checkpoint_id   = strings.clone(cp.checkpoint_id, context.allocator),
		summary         = strings.clone(cp.summary, context.allocator),
		cursor          = strings.clone(cp.cursor, context.allocator),
		has_cursor      = cp.has_cursor,
		updated_unix_ms = now_unix_ms(),
	}
	delete(st.checkpoints, context.allocator)
	st.checkpoints = nc
	st.updated_unix_ms = now_unix_ms()
	nrev := next_revision_id_for_key(s.db, task_key, "tsk", context.allocator)
	defer delete(nrev)
	return publish_task_revision(s, actor, task_key, rev, true, nrev, st, commit_id, idempotency_key, allocator)
}

task_complete :: proc(s: ^Memory_Store, actor: Request_Actor, task_key: Record_Key, evidence_refs: []Record_Ref, commit_id: string, idempotency_key: string, allocator := context.allocator) -> (Record_Ref, Memory_Error) {
	rev, st, err := load_current_task(s, actor, task_key)
	if err != .None do return {}, err
	defer { delete(rev); task_state_destroy(&st, context.allocator) }
	for b in st.blockers do if !b.resolved do return {}, .Invalid_Input
	ref_slice_destroy(st.completion_evidence, context.allocator)
	st.completion_evidence = clone_ref_slice(evidence_refs, context.allocator)
	st.status = .Completed
	st.updated_unix_ms = now_unix_ms()
	nrev := next_revision_id_for_key(s.db, task_key, "tsk", context.allocator)
	defer delete(nrev)
	return publish_task_revision(s, actor, task_key, rev, true, nrev, st, commit_id, idempotency_key, allocator)
}

task_fail :: proc(s: ^Memory_Store, actor: Request_Actor, task_key: Record_Key, reason: string, commit_id: string, idempotency_key: string, allocator := context.allocator) -> (Record_Ref, Memory_Error) {
	if len(strings.trim_space(reason)) == 0 do return {}, .Invalid_Input
	rev, st, err := load_current_task(s, actor, task_key)
	if err != .None do return {}, err
	defer { delete(rev); task_state_destroy(&st, context.allocator) }
	st.status = .Failed
	delete(st.cancellation_or_failure_reason, context.allocator)
	st.cancellation_or_failure_reason = strings.clone(reason, context.allocator)
	st.has_reason = true
	st.updated_unix_ms = now_unix_ms()
	nrev := next_revision_id_for_key(s.db, task_key, "tsk", context.allocator)
	defer delete(nrev)
	return publish_task_revision(s, actor, task_key, rev, true, nrev, st, commit_id, idempotency_key, allocator)
}

task_cancel :: proc(s: ^Memory_Store, actor: Request_Actor, task_key: Record_Key, reason: string, commit_id: string, idempotency_key: string, allocator := context.allocator) -> (Record_Ref, Memory_Error) {
	if len(strings.trim_space(reason)) == 0 do return {}, .Invalid_Input
	rev, st, err := load_current_task(s, actor, task_key)
	if err != .None do return {}, err
	defer { delete(rev); task_state_destroy(&st, context.allocator) }
	st.status = .Cancelled
	delete(st.cancellation_or_failure_reason, context.allocator)
	st.cancellation_or_failure_reason = strings.clone(reason, context.allocator)
	st.has_reason = true
	st.updated_unix_ms = now_unix_ms()
	nrev := next_revision_id_for_key(s.db, task_key, "tsk", context.allocator)
	defer delete(nrev)
	return publish_task_revision(s, actor, task_key, rev, true, nrev, st, commit_id, idempotency_key, allocator)
}

task_resume :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	task_key: Record_Key,
	allocator := context.allocator,
) -> (Task_Resume_Report, Memory_Error) {
	cur, err := read_current(s, actor, task_key, context.allocator)
	if err != .None do return {}, err
	rev := strings.clone(cur.revision_id, context.allocator)
	stored_record_destroy(&cur, context.allocator)
	defer delete(rev)

	st, terr := task_read(s, actor, Record_Ref{key = task_key, revision_id = rev}, allocator)
	if terr != .None do return {}, terr

	stale := make([dynamic]string, 0, 4, allocator)
	for dp in st.dependencies {
		dc, derr := read_current(s, actor, dp.target_ref.key, context.allocator)
		if derr != .None {
			append(&stale, fmt.aprintf("%s:unavailable", dp.target_ref.key.local_id, allocator = allocator))
		} else {
			if dc.revision_id != dp.target_ref.revision_id || dc.envelope.lifecycle == .Withdrawn || dc.envelope.lifecycle == .Superseded {
				append(&stale, fmt.aprintf("%s:%s->%s", dp.target_ref.key.local_id, dp.target_ref.revision_id, dc.revision_id, allocator = allocator))
			}
			stored_record_destroy(&dc, context.allocator)
		}
	}

	act_bl := make([dynamic]Task_Blocker, 0, len(st.blockers), allocator)
	for b in st.blockers {
		if !b.resolved {
			append(&act_bl, Task_Blocker{
				blocker_id     = strings.clone(b.blocker_id, allocator),
				reason         = strings.clone(b.reason, allocator),
				target_ref     = clone_record_ref(b.target_ref, allocator),
				has_target_ref = b.has_target_ref,
				resolved       = false,
			})
		}
	}

	can_p := (st.status != .Completed && st.status != .Cancelled && st.status != .Failed) && len(act_bl) == 0 && len(stale) == 0
	return Task_Resume_Report{
		task_ref           = Record_Ref{key = clone_record_key(task_key, allocator), revision_id = strings.clone(rev, allocator)},
		state              = st,
		stale_dependencies = stale[:],
		active_blockers    = act_bl[:],
		can_proceed        = can_p,
	}, .None
}

task_history :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	task_key: Record_Key,
	allocator := context.allocator,
) -> ([]Task_History_Entry, Memory_Error) {
	revs, err := record_history(s, actor, task_key, context.allocator)
	if err != .None do return nil, err
	defer str_slice_destroy(revs, context.allocator)

	out := make([dynamic]Task_History_Entry, 0, len(revs), allocator)
	for rv in revs {
		st, terr := task_read(s, actor, Record_Ref{key = task_key, revision_id = rv}, context.allocator)
		if terr != .None do continue
		append(&out, Task_History_Entry{
			revision_id     = strings.clone(rv, allocator),
			status          = st.status,
			checkpoints     = len(st.checkpoints),
			blockers        = len(st.blockers),
			reason          = strings.clone(st.cancellation_or_failure_reason, allocator),
			has_reason      = st.has_reason,
			updated_unix_ms = st.updated_unix_ms,
		})
		task_state_destroy(&st, context.allocator)
	}
	return out[:], .None
}

lifeboat_recruit_continuity :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	capsule_ref: Record_Ref,
	task_domain_id: string,
	max_bytes: int = 0,
	has_max_bytes := false,
	allocator := context.allocator,
) -> (Lifeboat_Recruitment_Report, Memory_Error) {
	t0 := time.tick_now()
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, .Invalid_Input

	rpkg, rerr := capsule_resume(s, actor, Capsule_Resume_Request{
		capsule           = capsule_ref,
		max_bytes         = max_bytes,
		has_max_bytes     = has_max_bytes,
		expand_references = true,
		reference_excerpt_bytes = 256,
	}, allocator)
	if rerr != .None do return {}, rerr

	sums, serr := list_records(s, actor, task_domain_id, true, .Collaborative, false, "", 100, context.allocator)
	tasks := make([dynamic]Task_State_Payload, 0, 8, allocator)
	if serr == .None {
		for sm in sums {
			st, terr := task_read(s, actor, Record_Ref{key = sm.key, revision_id = sm.revision_id}, allocator)
			if terr == .None {
				if st.status == .Pending || st.status == .Active || st.status == .Blocked || st.status == .Suspended {
					append(&tasks, st)
				} else {
					task_state_destroy(&st, allocator)
				}
			}
		}
		record_summaries_destroy(sums, context.allocator)
	}

	stales, sterr := list_stale_maintained_artifacts(s, actor, task_domain_id, allocator)
	if sterr != .None do stales = nil

	jobs, jerr := list_maintenance_jobs(s, actor, task_domain_id, true, .Pending, context.allocator)
	pending_cnt := len(jobs) if jerr == .None else 0
	if jerr == .None do maintenance_jobs_destroy(jobs, context.allocator)

	warns := make([dynamic]string, 0, len(rpkg.warnings) + 2, allocator)
	for w in rpkg.warnings do append(&warns, strings.clone(w, allocator))
	if len(stales) > 0 do append(&warns, fmt.aprintf("%d stale views/artifacts need maintenance refresh", len(stales), allocator = allocator))
	if pending_cnt > 0 do append(&warns, fmt.aprintf("%d pending maintenance jobs queued", pending_cnt, allocator = allocator))

	return Lifeboat_Recruitment_Report{
		resume_package           = rpkg,
		persona_preserved        = len(rpkg.persona_profile.working_identity) > 0,
		active_tasks             = tasks[:],
		stale_views              = stales,
		pending_maintenance_jobs = pending_cnt,
		warnings                 = warns[:],
		elapsed_micros           = u64(time.duration_microseconds(time.tick_since(t0))),
	}, .None
}

// ── Crash-Recoverable Maintenance ─────────────────────────────────────────────

@(private)
encode_maint_op_json :: proc(op: Maintenance_Operation, allocator := context.allocator) -> string {
	b := strings.builder_make(0, 256, allocator)
	strings.write_string(&b, `{"kind":`)
	fmt.sbprintf(&b, `%d,"target_key":`, int(op.kind))
	json_write_record_key(&b, op.target_key)
	strings.write_string(&b, `,"view_local_id":`)
	json_write_str(&b, op.view_local_id)
	strings.write_string(&b, `,"scope_tag":`)
	json_write_str(&b, op.scope_tag)
	strings.write_string(&b, `,"execution_id":`)
	json_write_str(&b, op.execution_id)
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

@(private)
decode_maint_op_json :: proc(raw: string, allocator := context.allocator) -> (Maintenance_Operation, bool) {
	val, err := json.parse(transmute([]u8)raw, .JSON, false, context.allocator)
	if err != .None do return {}, false
	defer json.destroy_value(val)
	r, ok_r := val.(json.Object)
	if !ok_r do return {}, false
	ki, _ := jv_i64(r, "kind")
	tk: Record_Key
	if tkv, ok_t := r["target_key"]; ok_t do tk, _ = jv_record_key(tkv, allocator)
	return Maintenance_Operation{
		kind          = Maintenance_Op_Kind(ki),
		target_key    = tk,
		view_local_id = jv_str_default(r, "view_local_id", allocator),
		scope_tag     = jv_str_default(r, "scope_tag", allocator),
		execution_id  = jv_str_default(r, "execution_id", allocator),
	}, true
}

@(private)
maint_op_destroy :: proc(op: ^Maintenance_Operation, allocator := context.allocator) {
	if op == nil do return
	record_key_destroy(&op.target_key, allocator)
	delete(op.view_local_id, allocator)
	delete(op.scope_tag, allocator)
	delete(op.execution_id, allocator)
	op^ = {}
}

maintenance_enqueue :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	domain_id: string,
	job_id: string,
	op: Maintenance_Operation,
	expected_watermark_unix_ms: u64 = 0,
	commit_id: string = "maint-enq",
) -> Memory_Error {
	if s == nil || s.db == nil || !validate_actor(actor) || !valid_id(domain_id) || !valid_id(job_id) do return .Invalid_Input
	if werr := can_actor_write(s, actor, domain_id); werr != .None do return werr

	pay := encode_maint_op_json(op, context.allocator)
	defer delete(pay)
	_ = ensure_commit_log_aux(s, commit_id, commit_id, transmute([]u8)pay)
	now := now_unix_ms()

	return upsert_maintenance_job(s, actor, Maintenance_Job_Record{
		job_id              = job_id,
		domain_id           = domain_id,
		operation_kind      = fmt.tprintf("op_%d", int(op.kind)),
		trigger_key         = op.target_key,
		has_trigger_key     = len(op.target_key.local_id) > 0,
		input_bindings_json = pay,
		scope_json          = op.scope_tag,
		status              = .Pending,
		attempt_count       = 0,
		idempotency_key     = commit_id,
		watermark_unix_ms   = expected_watermark_unix_ms,
		created_unix_ms     = now,
		updated_unix_ms     = now,
	})
}

@(private)
execute_maint_job :: proc(s: ^Memory_Store, actor: Request_Actor, job: ^Maintenance_Job_Record, opts: Maintenance_Tick_Options) -> Maintenance_Job_Status {
	op, ok_op := decode_maint_op_json(job.input_bindings_json, context.allocator)
	if !ok_op do return .Failed
	defer maint_op_destroy(&op, context.allocator)

	// Mark Running first (write-before-side-effect durability!)
	job.status = .Running
	job.attempt_count += 1
	job.updated_unix_ms = now_unix_ms()
	_ = upsert_maintenance_job(s, actor, job^)

	cid := fmt.aprintf("maint-exec-%s-%d", job.job_id, job.attempt_count, allocator = context.allocator)
	defer delete(cid)

	// Simulated crash right before commit leaves explicit Uncertain_Side_Effect record!
	if opts.has_simulate_crash_id && opts.simulate_crash_before_commit_id == job.job_id {
		job.status = .Uncertain_Side_Effect
		delete(job.error_detail, context.allocator)
		job.error_detail = strings.clone("simulated process crash after side-effect dispatch", context.allocator)
		job.has_error_detail = true
		job.updated_unix_ms = now_unix_ms()
		_ = upsert_maintenance_job(s, actor, job^)
		return .Uncertain_Side_Effect
	}

	ok_exec := true
	switch op.kind {
	case .Claim_Revalidation:
		rr, rerr := revalidate_affected_closure(s, actor, op.target_key, false, context.allocator)
		if rerr != .None do ok_exec = false
		else do revalidation_receipt_destroy(&rr, context.allocator)
	case .View_Refresh:
		vkey := Record_Key{domain_id = job.domain_id, local_id = op.view_local_id}
		vr, verr := view_refresh(s, actor, vkey, cid, cid, context.allocator)
		if verr != .None do ok_exec = false
		else do view_read_result_destroy(&vr, context.allocator)
	case .Source_Ingestion_Reconcile, .Capability_Receipt_Verify:
		irep, ierr := memory_integrity_check(s)
		ok_exec = (ierr == .None && irep.sqlite_ok && irep.payload_digest_mismatches == 0)
	}

	job.status = .Completed if ok_exec else .Failed
	job.updated_unix_ms = now_unix_ms()
	_ = upsert_maintenance_job(s, actor, job^)
	return job.status
}

maintenance_tick :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	domain_id: string,
	opts: Maintenance_Tick_Options,
	allocator := context.allocator,
) -> (Maintenance_Tick_Report, Memory_Error) {
	t0 := time.tick_now()
	if s == nil || s.db == nil || !validate_actor(actor) || !valid_id(domain_id) do return {}, .Invalid_Input
	if werr := can_actor_write(s, actor, domain_id); werr != .None do return {}, werr

	jobs, err := list_maintenance_jobs(s, actor, domain_id, true, .Pending, context.allocator)
	if err != .None do return {}, err
	defer maintenance_jobs_destroy(jobs, context.allocator)

	// CAS check on expected_watermark_unix_ms across highest recorded watermark if provided
	prior_wm: u64 = 0
	for j in jobs {
		if j.watermark_unix_ms > prior_wm do prior_wm = j.watermark_unix_ms
	}
	if opts.has_expected_watermark && len(jobs) > 0 && opts.expected_watermark_unix_ms != prior_wm {
		return {}, .Stale_Conflict
	}

	budget := opts.max_jobs if opts.max_jobs > 0 else len(jobs)
	rep := Maintenance_Tick_Report{prior_watermark_unix_ms = prior_wm}
	jids := make([dynamic]string, 0, min(len(jobs), budget), allocator)

	for &j, i in jobs {
		if i >= budget {
			rep.skipped_budget += 1
			continue
		}
		rep.processed += 1
		append(&jids, strings.clone(j.job_id, allocator))
		st := execute_maint_job(s, actor, &j, opts)
		#partial switch st {
		case .Completed:             rep.completed += 1
		case .Failed:                rep.failed += 1
		case .Uncertain_Side_Effect: rep.uncertain_side_effects += 1
		}
	}

	rep.job_ids = jids[:]
	rep.new_watermark_unix_ms = now_unix_ms()
	rep.elapsed_micros = u64(time.duration_microseconds(time.tick_since(t0)))
	return rep, .None
}

maintenance_recover_uncertain :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	domain_id: string,
	allocator := context.allocator,
) -> (Maintenance_Tick_Report, Memory_Error) {
	t0 := time.tick_now()
	if s == nil || s.db == nil || !validate_actor(actor) || !valid_id(domain_id) do return {}, .Invalid_Input
	if werr := can_actor_write(s, actor, domain_id); werr != .None do return {}, werr

	jobs, err := list_maintenance_jobs(s, actor, domain_id, true, .Uncertain_Side_Effect, context.allocator)
	if err != .None do return {}, err
	defer maintenance_jobs_destroy(jobs, context.allocator)

	rep: Maintenance_Tick_Report
	jids := make([dynamic]string, 0, len(jobs), allocator)
	no_crash: Maintenance_Tick_Options
	for &j in jobs {
		rep.processed += 1
		append(&jids, strings.clone(j.job_id, allocator))
		delete(j.error_detail, context.allocator)
		j.error_detail = ""
		j.has_error_detail = false
		st := execute_maint_job(s, actor, &j, no_crash)
		if st == .Completed do rep.completed += 1
		else do rep.failed += 1
	}
	rep.job_ids = jids[:]
	rep.new_watermark_unix_ms = now_unix_ms()
	rep.elapsed_micros = u64(time.duration_microseconds(time.tick_since(t0)))
	return rep, .None
}

maintenance_list :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	domain_id: string,
	has_status := false,
	status := Maintenance_Job_Status.Pending,
	allocator := context.allocator,
) -> ([]Maintenance_Job_Record, Memory_Error) {
	return list_maintenance_jobs(s, actor, domain_id, has_status, status, allocator)
}

package orraea_memory

import "core:encoding/json"
import "core:fmt"
import "core:strconv"
import "core:strings"

// ── JSON Escaping & Building Helpers ──────────────────────────────────────────

json_write_str :: proc(b: ^strings.Builder, s: string) {
	strings.write_byte(b, '"')
	for i := 0; i < len(s); i += 1 {
		c := s[i]
		switch c {
		case '"':  strings.write_string(b, `\"`)
		case '\\': strings.write_string(b, `\\`)
		case '\b': strings.write_string(b, `\b`)
		case '\f': strings.write_string(b, `\f`)
		case '\n': strings.write_string(b, `\n`)
		case '\r': strings.write_string(b, `\r`)
		case '\t': strings.write_string(b, `\t`)
		case:
			if c < 0x20 {
				fmt.sbprintf(b, "\\u%04x", u32(c))
			} else {
				strings.write_byte(b, c)
			}
		}
	}
	strings.write_byte(b, '"')
}

json_write_opt_str :: proc(b: ^strings.Builder, has: bool, s: string) {
	if !has {
		strings.write_string(b, "null")
	} else {
		json_write_str(b, s)
	}
}

json_write_str_slice :: proc(b: ^strings.Builder, arr: []string) {
	strings.write_byte(b, '[')
	for item, idx in arr {
		if idx > 0 do strings.write_byte(b, ',')
		json_write_str(b, item)
	}
	strings.write_byte(b, ']')
}

json_write_record_key :: proc(b: ^strings.Builder, k: Record_Key) {
	strings.write_string(b, `{"domain_id":`)
	json_write_str(b, k.domain_id)
	strings.write_string(b, `,"local_id":`)
	json_write_str(b, k.local_id)
	strings.write_byte(b, '}')
}

json_write_record_ref :: proc(b: ^strings.Builder, r: Record_Ref) {
	strings.write_string(b, `{"key":`)
	json_write_record_key(b, r.key)
	strings.write_string(b, `,"revision_id":`)
	json_write_str(b, r.revision_id)
	strings.write_byte(b, '}')
}

json_write_opt_ref :: proc(b: ^strings.Builder, has: bool, r: Record_Ref) {
	if !has {
		strings.write_string(b, "null")
	} else {
		json_write_record_ref(b, r)
	}
}

json_write_ref_slice :: proc(b: ^strings.Builder, arr: []Record_Ref) {
	strings.write_byte(b, '[')
	for item, idx in arr {
		if idx > 0 do strings.write_byte(b, ',')
		json_write_record_ref(b, item)
	}
	strings.write_byte(b, ']')
}

// ── JSON Extraction Helpers ───────────────────────────────────────────────────

jv_str :: proc(obj: json.Object, key: string, allocator := context.allocator) -> (string, bool) {
	val, ok := obj[key]
	if !ok do return "", false
	#partial switch v in val {
	case json.String:
		return strings.clone(v, allocator), true
	case:
		return "", false
	}
}

jv_str_default :: proc(obj: json.Object, key: string, allocator := context.allocator) -> string {
	s, ok := jv_str(obj, key, allocator)
	if ok do return s
	return strings.clone("", allocator)
}

jv_opt_str :: proc(obj: json.Object, key: string, allocator := context.allocator) -> (string, bool) {
	val, ok := obj[key]
	if !ok do return "", false
	#partial switch v in val {
	case json.Null:
		return "", false
	case json.String:
		return strings.clone(v, allocator), true
	case:
		return "", false
	}
}

jv_bool :: proc(obj: json.Object, key: string, def := false) -> bool {
	val, ok := obj[key]
	if !ok do return def
	#partial switch v in val {
	case json.Boolean:
		return bool(v)
	case:
		return def
	}
}

jv_i64 :: proc(obj: json.Object, key: string) -> (i64, bool) {
	val, ok := obj[key]
	if !ok do return 0, false
	#partial switch v in val {
	case json.Integer:
		return i64(v), true
	case json.Float:
		return i64(v), true
	case:
		return 0, false
	}
}

jv_u64 :: proc(obj: json.Object, key: string) -> (u64, bool) {
	iv, ok := jv_i64(obj, key)
	if !ok || iv < 0 do return 0, false
	return u64(iv), true
}

jv_str_array :: proc(obj: json.Object, key: string, allocator := context.allocator) -> []string {
	val, ok := obj[key]
	if !ok do return nil
	arr, is_arr := val.(json.Array)
	if !is_arr || len(arr) == 0 do return nil
	out := make([dynamic]string, 0, len(arr), allocator)
	for elem in arr {
		if s, is_s := elem.(json.String); is_s {
			append(&out, strings.clone(s, allocator))
		}
	}
	return out[:]
}

jv_record_key :: proc(v: json.Value, allocator := context.allocator) -> (Record_Key, bool) {
	obj, ok := v.(json.Object)
	if !ok do return {}, false
	d, ok_d := jv_str(obj, "domain_id", allocator)
	l, ok_l := jv_str(obj, "local_id", allocator)
	if !ok_d || !ok_l {
		if ok_d do delete(d, allocator)
		if ok_l do delete(l, allocator)
		return {}, false
	}
	return Record_Key{domain_id = d, local_id = l}, true
}

jv_record_ref :: proc(v: json.Value, allocator := context.allocator) -> (Record_Ref, bool) {
	obj, ok := v.(json.Object)
	if !ok do return {}, false
	kv_val, ok_k := obj["key"]
	if !ok_k do return {}, false
	k, ok_key := jv_record_key(kv_val, allocator)
	if !ok_key do return {}, false
	rev, ok_rev := jv_str(obj, "revision_id", allocator)
	if !ok_rev {
		delete(k.domain_id, allocator)
		delete(k.local_id, allocator)
		return {}, false
	}
	return Record_Ref{key = k, revision_id = rev}, true
}

jv_opt_ref :: proc(obj: json.Object, key: string, allocator := context.allocator) -> (Record_Ref, bool) {
	val, ok := obj[key]
	if !ok do return {}, false
	if _, is_null := val.(json.Null); is_null do return {}, false
	return jv_record_ref(val, allocator)
}

jv_ref_array :: proc(obj: json.Object, key: string, allocator := context.allocator) -> []Record_Ref {
	val, ok := obj[key]
	if !ok do return nil
	arr, is_arr := val.(json.Array)
	if !is_arr || len(arr) == 0 do return nil
	out := make([dynamic]Record_Ref, 0, len(arr), allocator)
	for elem in arr {
		if rr, ok_r := jv_record_ref(elem, allocator); ok_r {
			append(&out, rr)
		}
	}
	return out[:]
}

// ── Domain & Membership Digest Serialization ──────────────────────────────────

encode_domain_definition_json :: proc(d: Domain_Definition, allocator := context.allocator) -> string {
	b := strings.builder_make(0, 256, allocator)
	strings.write_string(&b, `{"domain_id":`)
	json_write_str(&b, d.domain_id)
	strings.write_string(&b, `,"kind":`)
	json_write_str(&b, domain_kind_str(d.kind))
	strings.write_string(&b, `,"display_name":`)
	json_write_str(&b, d.display_name)
	strings.write_string(&b, `,"isolation":`)
	json_write_str(&b, isolation_mode_str(d.isolation))
	fmt.sbprintf(&b, `,"policy_version":%d`, d.policy_version)
	strings.write_string(&b, `,"owner_principal_id":`)
	json_write_str(&b, d.owner_principal_id)
	strings.write_string(&b, `,"owner_kind":`)
	json_write_str(&b, principal_kind_str(d.owner_kind))
	strings.write_string(&b, `,"idempotency_key":`)
	json_write_str(&b, d.idempotency_key)
	strings.write_string(&b, `,"commit_id":`)
	json_write_str(&b, d.commit_id)
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

encode_membership_change_json :: proc(c: Membership_Change, allocator := context.allocator) -> string {
	b := strings.builder_make(0, 256, allocator)
	strings.write_string(&b, `{"event_id":`)
	json_write_str(&b, c.event_id)
	strings.write_string(&b, `,"domain_id":`)
	json_write_str(&b, c.domain_id)
	strings.write_string(&b, `,"principal_id":`)
	json_write_str(&b, c.principal_id)
	strings.write_string(&b, `,"principal_kind":`)
	json_write_str(&b, principal_kind_str(c.principal_kind))
	strings.write_string(&b, `,"role":`)
	json_write_str(&b, member_role_str(c.role))
	strings.write_string(&b, `,"scopes":`)
	json_write_str_slice(&b, c.scopes)
	fmt.sbprintf(&b, `,"active":%s`, "true" if c.active else "false")
	strings.write_string(&b, `,"idempotency_key":`)
	json_write_str(&b, c.idempotency_key)
	strings.write_string(&b, `,"commit_id":`)
	json_write_str(&b, c.commit_id)
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// ── Family_Data + Record_Envelope JSON (exact Rust serde parity) ──────────────

write_family_data_json :: proc(b: ^strings.Builder, fd: Family_Data) {
	strings.write_string(b, `{"family":`)
	json_write_str(b, family_str(fd.family))
	strings.write_string(b, `,"record":{"kind":`)
	json_write_str(b, fd.kind_label)

	switch fd.family {
	case .Governance:
		strings.write_string(b, `,"subject_id":`)
		json_write_opt_str(b, fd.has_subject_id, fd.subject_id)
		strings.write_string(b, `,"policy_id":`)
		json_write_opt_str(b, fd.has_policy_id, fd.policy_id)
		strings.write_string(b, `,"scope":`)
		json_write_opt_str(b, fd.has_scope, fd.scope)
		strings.write_string(b, `,"permissions":`)
		json_write_str_slice(b, fd.permissions)
		strings.write_string(b, `,"rationale":`)
		json_write_str(b, fd.rationale)
	case .Source:
		strings.write_string(b, `,"media_type":`)
		json_write_str(b, fd.media_type)
		strings.write_string(b, `,"external_key":`)
		json_write_opt_str(b, fd.has_external_key, fd.external_key)
		strings.write_string(b, `,"source_uri":`)
		json_write_opt_str(b, fd.has_source_uri, fd.source_uri)
		strings.write_string(b, `,"source_digest":`)
		json_write_opt_str(b, fd.has_source_digest, fd.source_digest)
		strings.write_string(b, `,"parent":`)
		json_write_opt_ref(b, fd.has_parent_ref, fd.parent_ref)
	case .Identity:
		strings.write_string(b, `,"canonical_label":`)
		json_write_str(b, fd.canonical_label)
		strings.write_string(b, `,"namespace":`)
		json_write_str(b, fd.namespace)
		strings.write_string(b, `,"aliases":`)
		json_write_str_slice(b, fd.aliases)
		strings.write_string(b, `,"target":`)
		json_write_opt_ref(b, fd.has_target_ref, fd.target_ref)
		strings.write_string(b, `,"occurrence_id":`)
		json_write_opt_str(b, fd.has_occurrence_id, fd.occurrence_id)
	case .Observation:
		strings.write_string(b, `,"subject":`)
		json_write_opt_ref(b, fd.has_target_ref, fd.target_ref)
		strings.write_string(b, `,"witness":`)
		json_write_opt_ref(b, fd.has_witness_ref, fd.witness_ref)
		strings.write_string(b, `,"value":`)
		json_write_opt_str(b, fd.has_value, fd.value)
		strings.write_string(b, `,"unit":`)
		json_write_opt_str(b, fd.has_unit, fd.unit)
		strings.write_string(b, `,"measurement_method":`)
		json_write_opt_str(b, fd.has_measurement_method, fd.measurement_method)
		strings.write_string(b, `,"canonical_key":`)
		json_write_opt_str(b, fd.has_canonical_key, fd.canonical_key)
		strings.write_string(b, `,"external_key":`)
		json_write_opt_str(b, fd.has_external_key, fd.external_key)
		strings.write_string(b, `,"polarity":`)
		json_write_str(b, fd.polarity)
		strings.write_string(b, `,"layer":`)
		json_write_str(b, fd.layer)
	case .Epistemic:
		strings.write_string(b, `,"proposition":`)
		json_write_str(b, fd.proposition)
		strings.write_string(b, `,"polarity":`)
		json_write_str(b, fd.polarity)
		strings.write_string(b, `,"layer":`)
		json_write_str(b, fd.layer)
		strings.write_string(b, `,"holder":`)
		json_write_opt_str(b, fd.has_holder, fd.holder)
		if fd.has_confidence {
			fmt.sbprintf(b, `,"confidence_millionths":%d`, fd.confidence_millionths)
		} else {
			strings.write_string(b, `,"confidence_millionths":null`)
		}
		if fd.has_disclosure_ord {
			fmt.sbprintf(b, `,"disclosure_ordinal":%d`, fd.disclosure_ordinal)
		} else {
			strings.write_string(b, `,"disclosure_ordinal":null`)
		}
	case .Evidential:
		strings.write_string(b, `,"evidence":`)
		json_write_record_ref(b, fd.evidence_ref)
		strings.write_string(b, `,"proposition":`)
		json_write_opt_ref(b, fd.has_target_ref, fd.target_ref)
		strings.write_string(b, `,"role":`)
		json_write_str(b, fd.role)
		strings.write_string(b, `,"rationale":`)
		json_write_str(b, fd.rationale)
	case .Temporal:
		strings.write_string(b, `,"axis":`)
		json_write_str(b, fd.axis)
		strings.write_string(b, `,"calendar_id":`)
		json_write_str(b, fd.calendar_id)
		strings.write_string(b, `,"precision":`)
		json_write_str(b, fd.precision)
		strings.write_string(b, `,"label":`)
		json_write_opt_str(b, fd.has_label, fd.label)
		strings.write_string(b, `,"unknown_reason":`)
		json_write_opt_str(b, fd.has_unknown_reason, fd.unknown_reason)
		strings.write_string(b, `,"branch_id":`)
		json_write_opt_str(b, fd.has_branch_id, fd.branch_id)
	case .Experiential:
		strings.write_string(b, `,"actor":`)
		json_write_str(b, fd.actor)
		strings.write_string(b, `,"action_id":`)
		json_write_opt_str(b, fd.has_action_id, fd.action_id)
		strings.write_string(b, `,"tool":`)
		json_write_opt_str(b, fd.has_tool, fd.tool)
		strings.write_string(b, `,"outcome":`)
		json_write_opt_str(b, fd.has_outcome, fd.outcome)
		strings.write_string(b, `,"feedback":`)
		json_write_opt_ref(b, fd.has_feedback_ref, fd.feedback_ref)
	case .Functional:
		strings.write_string(b, `,"operation_id":`)
		json_write_str(b, fd.operation_id)
		strings.write_string(b, `,"implementation_id":`)
		json_write_str(b, fd.implementation_id)
		strings.write_string(b, `,"version":`)
		json_write_str(b, fd.version)
		strings.write_string(b, `,"input_contract":`)
		json_write_str(b, fd.input_contract)
		strings.write_string(b, `,"output_contract":`)
		json_write_str(b, fd.output_contract)
		strings.write_string(b, `,"dependencies":`)
		json_write_str_slice(b, fd.dependencies)
		strings.write_string(b, `,"authorization_policy":`)
		json_write_str(b, fd.authorization_policy)
		strings.write_string(b, `,"resource_requirements":`)
		json_write_str(b, fd.resource_requirements)
	case .Organizational:
		strings.write_string(b, `,"collection_id":`)
		json_write_opt_str(b, fd.has_collection_id, fd.collection_id)
		strings.write_string(b, `,"title":`)
		json_write_str(b, fd.title)
		strings.write_string(b, `,"view_contract":`)
		json_write_opt_str(b, fd.has_view_contract, fd.view_contract)
		strings.write_string(b, `,"members":`)
		json_write_ref_slice(b, fd.members)
		strings.write_string(b, `,"maintained_by":`)
		json_write_opt_str(b, fd.has_maintained_by, fd.maintained_by)
	case .Computational:
		strings.write_string(b, `,"generation_id":`)
		json_write_str(b, fd.generation_id)
		strings.write_string(b, `,"producer_id":`)
		json_write_str(b, fd.producer_id)
		strings.write_string(b, `,"configuration_digest":`)
		json_write_str(b, fd.configuration_digest)
		strings.write_string(b, `,"population_revision":`)
		json_write_opt_ref(b, fd.has_target_ref, fd.target_ref)
		strings.write_string(b, `,"supported_operations":`)
		json_write_str_slice(b, fd.supported_operations)
		strings.write_string(b, `,"input_revisions":`)
		json_write_ref_slice(b, fd.input_revisions)
	case .Operational:
		strings.write_string(b, `,"job_id":`)
		json_write_str(b, fd.job_id)
		strings.write_string(b, `,"state":`)
		json_write_str(b, fd.state)
		strings.write_string(b, `,"watermark":`)
		json_write_opt_str(b, fd.has_watermark, fd.watermark)
		strings.write_string(b, `,"checkpoint":`)
		json_write_opt_ref(b, fd.has_target_ref, fd.target_ref)
		strings.write_string(b, `,"receipt":`)
		json_write_opt_ref(b, fd.has_receipt_ref, fd.receipt_ref)
		strings.write_string(b, `,"cursor":`)
		json_write_opt_str(b, fd.has_cursor, fd.cursor)
	case .Scientific:
		strings.write_string(b, `,"canonical_key":`)
		json_write_opt_str(b, fd.has_canonical_key, fd.canonical_key)
		strings.write_string(b, `,"program_id":`)
		json_write_opt_str(b, fd.has_program_id, fd.program_id)
		strings.write_string(b, `,"campaign_id":`)
		json_write_opt_str(b, fd.has_campaign_id, fd.campaign_id)
		strings.write_string(b, `,"experiment_id":`)
		json_write_opt_str(b, fd.has_experiment_id, fd.experiment_id)
		strings.write_string(b, `,"attempt_id":`)
		json_write_opt_str(b, fd.has_attempt_id, fd.attempt_id)
		strings.write_string(b, `,"status":`)
		json_write_str(b, fd.status)
		strings.write_string(b, `,"source_manifest_digest":`)
		json_write_opt_str(b, fd.has_source_manifest, fd.source_manifest_digest)
		strings.write_string(b, `,"configuration_digest":`)
		json_write_opt_str(b, len(fd.configuration_digest) > 0, fd.configuration_digest)
		strings.write_string(b, `,"result_digest":`)
		json_write_opt_str(b, fd.has_result_digest, fd.result_digest)
		strings.write_string(b, `,"negative_reason":`)
		json_write_opt_str(b, fd.has_negative_reason, fd.negative_reason)
	case .Collaborative:
		strings.write_string(b, `,"author_id":`)
		json_write_str(b, fd.author_id)
		strings.write_string(b, `,"target":`)
		json_write_opt_ref(b, fd.has_target_ref, fd.target_ref)
		strings.write_string(b, `,"review_state":`)
		json_write_opt_str(b, fd.has_review_state, fd.review_state)
		strings.write_string(b, `,"checkpoint":`)
		json_write_opt_str(b, fd.has_checkpoint_id, fd.checkpoint_id)
		strings.write_string(b, `,"obligation_state":`)
		json_write_opt_str(b, fd.has_obligation_state, fd.obligation_state)
		strings.write_string(b, `,"due_coordinate":`)
		json_write_opt_str(b, fd.has_due_coordinate, fd.due_coordinate)
	case .Narrative:
		strings.write_string(b, `,"world_id":`)
		json_write_str(b, fd.world_id)
		strings.write_string(b, `,"branch_id":`)
		json_write_str(b, fd.branch_id)
		strings.write_string(b, `,"epistemic_layer":`)
		json_write_str(b, fd.epistemic_layer)
		strings.write_string(b, `,"holder_id":`)
		json_write_opt_str(b, fd.has_holder, fd.holder)
		if fd.has_disclosure_ord {
			fmt.sbprintf(b, `,"disclosure_chapter":%d`, fd.disclosure_ordinal)
		} else {
			strings.write_string(b, `,"disclosure_chapter":null`)
		}
		strings.write_string(b, `,"story_coordinate":`)
		json_write_opt_str(b, fd.has_story_coordinate, fd.story_coordinate)
		strings.write_string(b, `,"alternate_of":`)
		json_write_opt_ref(b, fd.has_target_ref, fd.target_ref)
	case .Spatial:
		strings.write_string(b, `,"coordinate_system":`)
		json_write_str(b, fd.coordinate_system)
		strings.write_string(b, `,"geometry_format":`)
		json_write_opt_str(b, fd.has_geometry_format, fd.geometry_format)
		strings.write_string(b, `,"geometry_bytes":[`)
		for gb, gi in fd.geometry_bytes {
			if gi > 0 do strings.write_byte(b, ',')
			fmt.sbprintf(b, "%d", gb)
		}
		strings.write_byte(b, ']')
		strings.write_string(b, `,"parent_place":`)
		json_write_opt_ref(b, fd.has_parent_ref, fd.parent_ref)
		strings.write_string(b, `,"route_from":`)
		json_write_opt_ref(b, fd.has_route_from, fd.route_from)
		strings.write_string(b, `,"route_to":`)
		json_write_opt_ref(b, fd.has_route_to, fd.route_to)
	case .Custodial:
		strings.write_string(b, `,"target":`)
		json_write_opt_ref(b, fd.has_target_ref, fd.target_ref)
		strings.write_string(b, `,"actor_id":`)
		json_write_str(b, fd.actor)
		strings.write_string(b, `,"authority_reference":`)
		json_write_str(b, fd.authority_reference)
		strings.write_string(b, `,"evidence_reference":`)
		json_write_opt_ref(b, fd.has_evidence_ref, fd.evidence_ref)
		if fd.has_effective_from {
			fmt.sbprintf(b, `,"effective_from":%d`, fd.effective_from)
		} else {
			strings.write_string(b, `,"effective_from":null`)
		}
		if fd.has_effective_until {
			fmt.sbprintf(b, `,"effective_until":%d`, fd.effective_until)
		} else {
			strings.write_string(b, `,"effective_until":null`)
		}
		strings.write_string(b, `,"revokes":`)
		json_write_opt_str(b, fd.has_revokes, fd.revokes)
	case .Continuity:
		strings.write_string(b, `,"project_id":`)
		json_write_str(b, fd.project_id)
		strings.write_string(b, `,"capsule_id":`)
		json_write_str(b, fd.capsule_id)
		strings.write_string(b, `,"curator_principal_id":`)
		json_write_str(b, fd.curator_principal_id)
		strings.write_string(b, `,"session_id":`)
		json_write_opt_str(b, fd.has_session_id, fd.session_id)
		strings.write_string(b, `,"checkpoint_id":`)
		json_write_opt_str(b, fd.has_checkpoint_id, fd.checkpoint_id)
		strings.write_string(b, `,"parent_capsule":`)
		json_write_opt_ref(b, fd.has_parent_ref, fd.parent_ref)
		strings.write_string(b, `,"status":`)
		json_write_str(b, fd.status)
		strings.write_string(b, `,"summary":`)
		json_write_str(b, fd.summary)
	}
	strings.write_string(b, `}}`)
}

encode_record_envelope_json :: proc(env: Record_Envelope, allocator := context.allocator) -> string {
	b := strings.builder_make(0, 512, allocator)
	strings.write_string(&b, `{"schema_version":`)
	fmt.sbprintf(&b, "%d", env.schema_version)
	strings.write_string(&b, `,"lifecycle":`)
	json_write_str(&b, lifecycle_str(env.lifecycle))
	strings.write_string(&b, `,"access_tier":`)
	json_write_str(&b, access_tier_str(env.access_tier))
	strings.write_string(&b, `,"owner_principal_id":`)
	json_write_str(&b, env.owner_principal_id)
	strings.write_string(&b, `,"branch_id":`)
	json_write_opt_str(&b, env.has_branch_id, env.branch_id)
	strings.write_string(&b, `,"title":`)
	json_write_str(&b, env.title)
	strings.write_string(&b, `,"family_data":`)
	write_family_data_json(&b, env.family_data)
	strings.write_string(&b, `,"authority_evidence":`)
	json_write_opt_ref(&b, env.has_authority_evidence, env.authority_evidence)
	strings.write_string(&b, `,"authority_rationale":`)
	json_write_opt_str(&b, env.has_authority_rationale, env.authority_rationale)
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

decode_family_data_val :: proc(val: json.Value, allocator := context.allocator) -> (Family_Data, bool) {
	obj, ok := val.(json.Object)
	if !ok do return {}, false
	fam_s, ok_f := jv_str(obj, "family", context.allocator)
	if !ok_f do return {}, false
	defer delete(fam_s)
	fam, fam_ok := family_parse(fam_s)
	if !fam_ok do return {}, false

	rec_v, ok_rec := obj["record"]
	if !ok_rec do return {}, false
	r, ok_r := rec_v.(json.Object)
	if !ok_r do return {}, false

	fd := Family_Data{
		family     = fam,
		kind_label = jv_str_default(r, "kind", allocator),
	}

	switch fam {
	case .Governance:
		fd.subject_id, fd.has_subject_id = jv_opt_str(r, "subject_id", allocator)
		fd.policy_id, fd.has_policy_id = jv_opt_str(r, "policy_id", allocator)
		fd.scope, fd.has_scope = jv_opt_str(r, "scope", allocator)
		fd.permissions = jv_str_array(r, "permissions", allocator)
		fd.rationale = jv_str_default(r, "rationale", allocator)
	case .Source:
		fd.media_type = jv_str_default(r, "media_type", allocator)
		fd.external_key, fd.has_external_key = jv_opt_str(r, "external_key", allocator)
		fd.source_uri, fd.has_source_uri = jv_opt_str(r, "source_uri", allocator)
		fd.source_digest, fd.has_source_digest = jv_opt_str(r, "source_digest", allocator)
		fd.parent_ref, fd.has_parent_ref = jv_opt_ref(r, "parent", allocator)
	case .Identity:
		fd.canonical_label = jv_str_default(r, "canonical_label", allocator)
		fd.namespace = jv_str_default(r, "namespace", allocator)
		fd.aliases = jv_str_array(r, "aliases", allocator)
		fd.target_ref, fd.has_target_ref = jv_opt_ref(r, "target", allocator)
		fd.occurrence_id, fd.has_occurrence_id = jv_opt_str(r, "occurrence_id", allocator)
	case .Observation:
		fd.target_ref, fd.has_target_ref = jv_opt_ref(r, "subject", allocator)
		fd.witness_ref, fd.has_witness_ref = jv_opt_ref(r, "witness", allocator)
		fd.value, fd.has_value = jv_opt_str(r, "value", allocator)
		fd.unit, fd.has_unit = jv_opt_str(r, "unit", allocator)
		fd.measurement_method, fd.has_measurement_method = jv_opt_str(r, "measurement_method", allocator)
		fd.canonical_key, fd.has_canonical_key = jv_opt_str(r, "canonical_key", allocator)
		fd.external_key, fd.has_external_key = jv_opt_str(r, "external_key", allocator)
		fd.polarity = jv_str_default(r, "polarity", allocator)
		fd.layer = jv_str_default(r, "layer", allocator)
	case .Epistemic:
		fd.proposition = jv_str_default(r, "proposition", allocator)
		fd.polarity = jv_str_default(r, "polarity", allocator)
		fd.layer = jv_str_default(r, "layer", allocator)
		fd.holder, fd.has_holder = jv_opt_str(r, "holder", allocator)
		if cm, ok_cm := jv_u64(r, "confidence_millionths"); ok_cm {
			fd.confidence_millionths = u32(cm)
			fd.has_confidence = true
		}
		fd.disclosure_ordinal, fd.has_disclosure_ord = jv_u64(r, "disclosure_ordinal")
	case .Evidential:
		fd.evidence_ref, fd.has_evidence_ref = jv_opt_ref(r, "evidence", allocator)
		fd.target_ref, fd.has_target_ref = jv_opt_ref(r, "proposition", allocator)
		fd.role = jv_str_default(r, "role", allocator)
		fd.rationale = jv_str_default(r, "rationale", allocator)
	case .Temporal:
		fd.axis = jv_str_default(r, "axis", allocator)
		fd.calendar_id = jv_str_default(r, "calendar_id", allocator)
		fd.precision = jv_str_default(r, "precision", allocator)
		fd.label, fd.has_label = jv_opt_str(r, "label", allocator)
		fd.unknown_reason, fd.has_unknown_reason = jv_opt_str(r, "unknown_reason", allocator)
		fd.branch_id, fd.has_branch_id = jv_opt_str(r, "branch_id", allocator)
	case .Experiential:
		fd.actor = jv_str_default(r, "actor", allocator)
		fd.action_id, fd.has_action_id = jv_opt_str(r, "action_id", allocator)
		fd.tool, fd.has_tool = jv_opt_str(r, "tool", allocator)
		fd.outcome, fd.has_outcome = jv_opt_str(r, "outcome", allocator)
		fd.feedback_ref, fd.has_feedback_ref = jv_opt_ref(r, "feedback", allocator)
	case .Functional:
		fd.operation_id = jv_str_default(r, "operation_id", allocator)
		fd.implementation_id = jv_str_default(r, "implementation_id", allocator)
		fd.version = jv_str_default(r, "version", allocator)
		fd.input_contract = jv_str_default(r, "input_contract", allocator)
		fd.output_contract = jv_str_default(r, "output_contract", allocator)
		fd.dependencies = jv_str_array(r, "dependencies", allocator)
		fd.authorization_policy = jv_str_default(r, "authorization_policy", allocator)
		fd.resource_requirements = jv_str_default(r, "resource_requirements", allocator)
	case .Organizational:
		fd.collection_id, fd.has_collection_id = jv_opt_str(r, "collection_id", allocator)
		fd.title = jv_str_default(r, "title", allocator)
		fd.view_contract, fd.has_view_contract = jv_opt_str(r, "view_contract", allocator)
		fd.members = jv_ref_array(r, "members", allocator)
		fd.maintained_by, fd.has_maintained_by = jv_opt_str(r, "maintained_by", allocator)
	case .Computational:
		fd.generation_id = jv_str_default(r, "generation_id", allocator)
		fd.producer_id = jv_str_default(r, "producer_id", allocator)
		fd.configuration_digest = jv_str_default(r, "configuration_digest", allocator)
		fd.target_ref, fd.has_target_ref = jv_opt_ref(r, "population_revision", allocator)
		fd.supported_operations = jv_str_array(r, "supported_operations", allocator)
		fd.input_revisions = jv_ref_array(r, "input_revisions", allocator)
	case .Operational:
		fd.job_id = jv_str_default(r, "job_id", allocator)
		fd.state = jv_str_default(r, "state", allocator)
		fd.watermark, fd.has_watermark = jv_opt_str(r, "watermark", allocator)
		fd.target_ref, fd.has_target_ref = jv_opt_ref(r, "checkpoint", allocator)
		fd.receipt_ref, fd.has_receipt_ref = jv_opt_ref(r, "receipt", allocator)
		fd.cursor, fd.has_cursor = jv_opt_str(r, "cursor", allocator)
	case .Scientific:
		fd.canonical_key, fd.has_canonical_key = jv_opt_str(r, "canonical_key", allocator)
		fd.program_id, fd.has_program_id = jv_opt_str(r, "program_id", allocator)
		fd.campaign_id, fd.has_campaign_id = jv_opt_str(r, "campaign_id", allocator)
		fd.experiment_id, fd.has_experiment_id = jv_opt_str(r, "experiment_id", allocator)
		fd.attempt_id, fd.has_attempt_id = jv_opt_str(r, "attempt_id", allocator)
		fd.status = jv_str_default(r, "status", allocator)
		fd.source_manifest_digest, fd.has_source_manifest = jv_opt_str(r, "source_manifest_digest", allocator)
		fd.configuration_digest, _ = jv_opt_str(r, "configuration_digest", allocator)
		fd.result_digest, fd.has_result_digest = jv_opt_str(r, "result_digest", allocator)
		fd.negative_reason, fd.has_negative_reason = jv_opt_str(r, "negative_reason", allocator)
	case .Collaborative:
		fd.author_id = jv_str_default(r, "author_id", allocator)
		fd.target_ref, fd.has_target_ref = jv_opt_ref(r, "target", allocator)
		fd.review_state, fd.has_review_state = jv_opt_str(r, "review_state", allocator)
		fd.checkpoint_id, fd.has_checkpoint_id = jv_opt_str(r, "checkpoint", allocator)
		fd.obligation_state, fd.has_obligation_state = jv_opt_str(r, "obligation_state", allocator)
		fd.due_coordinate, fd.has_due_coordinate = jv_opt_str(r, "due_coordinate", allocator)
	case .Narrative:
		fd.world_id = jv_str_default(r, "world_id", allocator)
		fd.branch_id = jv_str_default(r, "branch_id", allocator)
		fd.has_branch_id = len(fd.branch_id) > 0
		fd.epistemic_layer = jv_str_default(r, "epistemic_layer", allocator)
		fd.holder, fd.has_holder = jv_opt_str(r, "holder_id", allocator)
		fd.disclosure_ordinal, fd.has_disclosure_ord = jv_u64(r, "disclosure_chapter")
		fd.story_coordinate, fd.has_story_coordinate = jv_opt_str(r, "story_coordinate", allocator)
		fd.target_ref, fd.has_target_ref = jv_opt_ref(r, "alternate_of", allocator)
	case .Spatial:
		fd.coordinate_system = jv_str_default(r, "coordinate_system", allocator)
		fd.geometry_format, fd.has_geometry_format = jv_opt_str(r, "geometry_format", allocator)
		if gval, ok_g := r["geometry_bytes"]; ok_g {
			if garr, is_arr := gval.(json.Array); is_arr && len(garr) > 0 {
				gb := make([]u8, len(garr), allocator)
				for ge, gi in garr {
					if iv, ok_i := ge.(json.Integer); ok_i {
						gb[gi] = u8(iv)
					} else if fv, ok_fl := ge.(json.Float); ok_fl {
						gb[gi] = u8(fv)
					}
				}
				fd.geometry_bytes = gb
			}
		}
		fd.parent_ref, fd.has_parent_ref = jv_opt_ref(r, "parent_place", allocator)
		fd.route_from, fd.has_route_from = jv_opt_ref(r, "route_from", allocator)
		fd.route_to, fd.has_route_to = jv_opt_ref(r, "route_to", allocator)
	case .Custodial:
		fd.target_ref, fd.has_target_ref = jv_opt_ref(r, "target", allocator)
		fd.actor = jv_str_default(r, "actor_id", allocator)
		fd.authority_reference = jv_str_default(r, "authority_reference", allocator)
		fd.evidence_ref, fd.has_evidence_ref = jv_opt_ref(r, "evidence_reference", allocator)
		fd.effective_from, fd.has_effective_from = jv_i64(r, "effective_from")
		fd.effective_until, fd.has_effective_until = jv_i64(r, "effective_until")
		fd.revokes, fd.has_revokes = jv_opt_str(r, "revokes", allocator)
	case .Continuity:
		fd.project_id = jv_str_default(r, "project_id", allocator)
		fd.capsule_id = jv_str_default(r, "capsule_id", allocator)
		fd.curator_principal_id = jv_str_default(r, "curator_principal_id", allocator)
		fd.session_id, fd.has_session_id = jv_opt_str(r, "session_id", allocator)
		fd.checkpoint_id, fd.has_checkpoint_id = jv_opt_str(r, "checkpoint_id", allocator)
		fd.parent_ref, fd.has_parent_ref = jv_opt_ref(r, "parent_capsule", allocator)
		fd.status = jv_str_default(r, "status", allocator)
		fd.summary = jv_str_default(r, "summary", allocator)
	}
	return fd, true
}

decode_record_envelope_json :: proc(raw: string, allocator := context.allocator) -> (Record_Envelope, bool) {
	val, err := json.parse(transmute([]u8)raw, parse_integers = true)
	if err != .None do return {}, false
	defer json.destroy_value(val)

	obj, ok := val.(json.Object)
	if !ok do return {}, false

	sv, ok_sv := jv_u64(obj, "schema_version")
	if !ok_sv do return {}, false

	lc_s := jv_str_default(obj, "lifecycle", context.allocator)
	defer delete(lc_s)
	lc, ok_lc := lifecycle_parse(lc_s)
	if !ok_lc do return {}, false

	at_s := jv_str_default(obj, "access_tier", context.allocator)
	defer delete(at_s)
	at, ok_at := access_tier_parse(at_s)
	if !ok_at do return {}, false

	fd_val, ok_fd := obj["family_data"]
	if !ok_fd do return {}, false
	fd, ok_fdd := decode_family_data_val(fd_val, allocator)
	if !ok_fdd do return {}, false

	br, has_br := jv_opt_str(obj, "branch_id", allocator)
	ae, has_ae := jv_opt_ref(obj, "authority_evidence", allocator)
	ar, has_ar := jv_opt_str(obj, "authority_rationale", allocator)

	return Record_Envelope{
		schema_version          = u32(sv),
		lifecycle               = lc,
		access_tier             = at,
		owner_principal_id      = jv_str_default(obj, "owner_principal_id", allocator),
		branch_id               = br,
		has_branch_id           = has_br,
		title                   = jv_str_default(obj, "title", allocator),
		family_data             = fd,
		authority_evidence      = ae,
		has_authority_evidence  = has_ae,
		authority_rationale     = ar,
		has_authority_rationale = has_ar,
	}, true
}

// ── Capsule_Document JSON ─────────────────────────────────────────────────────

encode_capsule_document_json :: proc(doc: Capsule_Document, allocator := context.allocator) -> []u8 {
	b := strings.builder_make(0, 1024, allocator)
	strings.write_string(&b, `{"schema_version":`)
	fmt.sbprintf(&b, "%d", doc.schema_version)
	strings.write_string(&b, `,"capsule_id":`)
	json_write_str(&b, doc.capsule_id)
	strings.write_string(&b, `,"project_id":`)
	json_write_str(&b, doc.project_id)
	strings.write_string(&b, `,"curator_principal_id":`)
	json_write_str(&b, doc.curator_principal_id)
	strings.write_string(&b, `,"collaborator_principals":`)
	json_write_str_slice(&b, doc.collaborator_principals)
	strings.write_string(&b, `,"status":`)
	json_write_str(&b, capsule_status_str(doc.status))
	strings.write_string(&b, `,"archive_rationale":`)
	json_write_opt_str(&b, doc.has_archive_rationale, doc.archive_rationale)

	strings.write_string(&b, `,"persona_profile":{"communication_style":`)
	json_write_str(&b, doc.persona_profile.communication_style)
	strings.write_string(&b, `,"intellectual_dispositions":`)
	json_write_str_slice(&b, doc.persona_profile.intellectual_dispositions)
	strings.write_string(&b, `,"agent_role":`)
	json_write_str(&b, doc.persona_profile.agent_role)
	strings.write_string(&b, `,"responsibilities":`)
	json_write_str_slice(&b, doc.persona_profile.responsibilities)
	strings.write_string(&b, `,"working_identity":`)
	json_write_str(&b, doc.persona_profile.working_identity)
	strings.write_byte(&b, '}')

	strings.write_string(&b, `,"project_orientation":`)
	json_write_str(&b, doc.project_orientation)

	strings.write_string(&b, `,"execution_state":{"current_focus":`)
	json_write_str(&b, doc.execution_state.current_focus)
	strings.write_string(&b, `,"active_branch":`)
	json_write_opt_str(&b, doc.execution_state.has_active_branch, doc.execution_state.active_branch)
	strings.write_string(&b, `,"open_questions":`)
	json_write_str_slice(&b, doc.execution_state.open_questions)
	strings.write_string(&b, `,"next_actions":`)
	json_write_str_slice(&b, doc.execution_state.next_actions)
	strings.write_string(&b, `,"latest_checkpoint_id":`)
	json_write_opt_str(&b, doc.execution_state.has_latest_checkpoint, doc.execution_state.latest_checkpoint_id)
	strings.write_byte(&b, '}')

	strings.write_string(&b, `,"attached_sessions":[`)
	for s, i in doc.attached_sessions {
		if i > 0 do strings.write_byte(&b, ',')
		strings.write_string(&b, `{"session_id":`)
		json_write_str(&b, s.session_id)
		strings.write_string(&b, `,"principal_id":`)
		json_write_str(&b, s.principal_id)
		strings.write_string(&b, `,"conversation_label":`)
		json_write_str(&b, s.conversation_label)
		strings.write_string(&b, `,"state":`)
		json_write_str(&b, session_state_str(s.state))
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')

	strings.write_string(&b, `,"forked_from":`)
	if doc.has_forked_from {
		strings.write_string(&b, `{"capsule":`)
		json_write_record_ref(&b, doc.forked_from.capsule)
		strings.write_string(&b, `,"relation_kind":`)
		json_write_str(&b, doc.forked_from.relation_kind)
		strings.write_string(&b, `,"rationale":`)
		json_write_str(&b, doc.forked_from.rationale)
		strings.write_byte(&b, '}')
	} else {
		strings.write_string(&b, "null")
	}

	strings.write_string(&b, `,"merged_from":[`)
	for m, i in doc.merged_from {
		if i > 0 do strings.write_byte(&b, ',')
		strings.write_string(&b, `{"capsule":`)
		json_write_record_ref(&b, m.capsule)
		strings.write_string(&b, `,"relation_kind":`)
		json_write_str(&b, m.relation_kind)
		strings.write_string(&b, `,"rationale":`)
		json_write_str(&b, m.rationale)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')

	strings.write_string(&b, `,"retention_policy":{"protect_unresolved_obligations":`)
	strings.write_string(&b, "true" if doc.retention_policy.protect_unresolved_obligations else "false")
	strings.write_string(&b, `,"protect_core_items":`)
	strings.write_string(&b, "true" if doc.retention_policy.protect_core_items else "false")
	if doc.retention_policy.has_default_resume_budget {
		strings.write_string(&b, `,"default_resume_budget_bytes":`)
		fmt.sbprintf(&b, "%d", doc.retention_policy.default_resume_budget_bytes)
		strings.write_byte(&b, '}')
	} else {
		strings.write_string(&b, `,"default_resume_budget_bytes":null}`)
	}

	strings.write_string(&b, `,"items":[`)
	for it, i in doc.items {
		if i > 0 do strings.write_byte(&b, ',')
		strings.write_string(&b, `{"item_id":`)
		json_write_str(&b, it.item_id)
		strings.write_string(&b, `,"category":`)
		json_write_str(&b, continuity_category_str(it.category))
		strings.write_string(&b, `,"epistemic_status":`)
		json_write_str(&b, continuity_epistemic_str(it.epistemic_status))
		strings.write_string(&b, `,"retention_class":`)
		json_write_str(&b, retention_class_str(it.retention_class))
		strings.write_string(&b, `,"summary":`)
		json_write_str(&b, it.summary)
		strings.write_string(&b, `,"detail":`)
		json_write_opt_str(&b, it.has_detail, it.detail)
		strings.write_string(&b, `,"rationale":`)
		json_write_opt_str(&b, it.has_rationale, it.rationale)
		fmt.sbprintf(&b, `,"protected":%s,"retired":%s`,
			"true" if it.protected else "false",
			"true" if it.retired else "false",
		)
		strings.write_string(&b, `,"retirement_rationale":`)
		json_write_opt_str(&b, it.has_retirement_rationale, it.retirement_rationale)
		strings.write_string(&b, `,"inherited_from":`)
		json_write_opt_ref(&b, it.has_inherited_from, it.inherited_from)
		strings.write_string(&b, `,"references":`)
		json_write_ref_slice(&b, it.references)
		strings.write_string(&b, `,"external_reference_ids":`)
		json_write_str_slice(&b, it.external_reference_ids)
		strings.write_string(&b, `,"supersedes_item_id":`)
		json_write_opt_str(&b, it.has_supersedes_item_id, it.supersedes_item_id)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')

	strings.write_string(&b, `,"checkpoints":[`)
	for cp, i in doc.checkpoints {
		if i > 0 do strings.write_byte(&b, ',')
		strings.write_string(&b, `{"checkpoint_id":`)
		json_write_str(&b, cp.checkpoint_id)
		strings.write_string(&b, `,"revision_id":`)
		json_write_str(&b, cp.revision_id)
		strings.write_string(&b, `,"commit_id":`)
		json_write_str(&b, cp.commit_id)
		strings.write_string(&b, `,"label":`)
		json_write_str(&b, cp.label)
		strings.write_string(&b, `,"summary":`)
		json_write_str(&b, cp.summary)
		strings.write_string(&b, `,"session_id":`)
		json_write_opt_str(&b, cp.has_session_id, cp.session_id)
		strings.write_string(&b, `,"unsaved_state_note":`)
		json_write_opt_str(&b, cp.has_unsaved_note, cp.unsaved_state_note)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, `]}`)
	return b.buf[:]
}

decode_capsule_document_json :: proc(raw: []u8, allocator := context.allocator) -> (Capsule_Document, bool) {
	val, err := json.parse(raw, parse_integers = true)
	if err != .None do return {}, false
	defer json.destroy_value(val)

	obj, ok := val.(json.Object)
	if !ok do return {}, false

	doc: Capsule_Document
	if sv, ok_sv := jv_u64(obj, "schema_version"); ok_sv {
		doc.schema_version = u32(sv)
	} else {
		doc.schema_version = 1
	}
	doc.capsule_id = jv_str_default(obj, "capsule_id", allocator)
	doc.project_id = jv_str_default(obj, "project_id", allocator)
	doc.curator_principal_id = jv_str_default(obj, "curator_principal_id", allocator)
	doc.collaborator_principals = jv_str_array(obj, "collaborator_principals", allocator)

	st_s := jv_str_default(obj, "status", context.allocator)
	defer delete(st_s)
	st, ok_st := capsule_status_parse(st_s)
	if !ok_st {
		capsule_document_destroy(&doc, allocator)
		return {}, false
	}
	doc.status = st
	doc.archive_rationale, doc.has_archive_rationale = jv_opt_str(obj, "archive_rationale", allocator)

	if pv, ok_p := obj["persona_profile"]; ok_p {
		if po, is_o := pv.(json.Object); is_o {
			doc.persona_profile = Persona_Profile{
				communication_style       = jv_str_default(po, "communication_style", allocator),
				intellectual_dispositions = jv_str_array(po, "intellectual_dispositions", allocator),
				agent_role                = jv_str_default(po, "agent_role", allocator),
				responsibilities          = jv_str_array(po, "responsibilities", allocator),
				working_identity          = jv_str_default(po, "working_identity", allocator),
			}
		}
	}
	doc.project_orientation = jv_str_default(obj, "project_orientation", allocator)
	if ev, ok_e := obj["execution_state"]; ok_e {
		if eo, is_o := ev.(json.Object); is_o {
			ab, has_ab := jv_opt_str(eo, "active_branch", allocator)
			lcp, has_lcp := jv_opt_str(eo, "latest_checkpoint_id", allocator)
			doc.execution_state = Execution_State{
				current_focus         = jv_str_default(eo, "current_focus", allocator),
				active_branch         = ab,
				has_active_branch     = has_ab,
				open_questions        = jv_str_array(eo, "open_questions", allocator),
				next_actions          = jv_str_array(eo, "next_actions", allocator),
				latest_checkpoint_id  = lcp,
				has_latest_checkpoint = has_lcp,
			}
		}
	}
	if sv, ok_s := obj["attached_sessions"]; ok_s {
		if sarr, is_arr := sv.(json.Array); is_arr && len(sarr) > 0 {
			sess := make([dynamic]Capsule_Session, 0, len(sarr), allocator)
			for se in sarr {
				so, ok_so := se.(json.Object)
				if !ok_so do continue
				sst_s := jv_str_default(so, "state", context.allocator)
				sst, _ := session_state_parse(sst_s)
				delete(sst_s)
				append(&sess, Capsule_Session{
					session_id         = jv_str_default(so, "session_id", allocator),
					principal_id       = jv_str_default(so, "principal_id", allocator),
					conversation_label = jv_str_default(so, "conversation_label", allocator),
					state              = sst,
				})
			}
			doc.attached_sessions = sess[:]
		}
	}
	if ffv, ok_ff := obj["forked_from"]; ok_ff {
		if ffo, is_o := ffv.(json.Object); is_o {
			if cap_v, has_c := ffo["capsule"]; has_c {
				if cr, ok_cr := jv_record_ref(cap_v, allocator); ok_cr {
					doc.forked_from = Capsule_Lineage_Ref{
						capsule       = cr,
						relation_kind = jv_str_default(ffo, "relation_kind", allocator),
						rationale     = jv_str_default(ffo, "rationale", allocator),
					}
					doc.has_forked_from = true
				}
			}
		}
	}
	if mfv, ok_mf := obj["merged_from"]; ok_mf {
		if mf_arr, is_arr := mfv.(json.Array); is_arr && len(mf_arr) > 0 {
			mfs := make([dynamic]Capsule_Lineage_Ref, 0, len(mf_arr), allocator)
			for me in mf_arr {
				if mo, is_o := me.(json.Object); is_o {
					if cap_v, has_c := mo["capsule"]; has_c {
						if cr, ok_cr := jv_record_ref(cap_v, allocator); ok_cr {
							append(&mfs, Capsule_Lineage_Ref{
								capsule       = cr,
								relation_kind = jv_str_default(mo, "relation_kind", allocator),
								rationale     = jv_str_default(mo, "rationale", allocator),
							})
						}
					}
				}
			}
			doc.merged_from = mfs[:]
		}
	}
	if rpv, ok_rp := obj["retention_policy"]; ok_rp {
		if rpo, is_o := rpv.(json.Object); is_o {
			bud, has_bud := jv_i64(rpo, "default_resume_budget_bytes")
			doc.retention_policy = Capsule_Retention_Policy{
				protect_unresolved_obligations = jv_bool(rpo, "protect_unresolved_obligations", true),
				protect_core_items             = jv_bool(rpo, "protect_core_items", true),
				default_resume_budget_bytes    = int(bud),
				has_default_resume_budget      = has_bud,
			}
		}
	}
	if iv, ok_i := obj["items"]; ok_i {
		if iarr, is_arr := iv.(json.Array); is_arr && len(iarr) > 0 {
			its := make([dynamic]Continuity_Item, 0, len(iarr), allocator)
			for ie in iarr {
				io, ok_io := ie.(json.Object)
				if !ok_io do continue
				cat_s := jv_str_default(io, "category", context.allocator)
				cat, _ := continuity_category_parse(cat_s)
				delete(cat_s)
				ep_s := jv_str_default(io, "epistemic_status", context.allocator)
				ep, _ := continuity_epistemic_parse(ep_s)
				delete(ep_s)
				rc_s := jv_str_default(io, "retention_class", context.allocator)
				rc, _ := retention_class_parse(rc_s)
				delete(rc_s)
				det, has_det := jv_opt_str(io, "detail", allocator)
				rat, has_rat := jv_opt_str(io, "rationale", allocator)
				rrat, has_rrat := jv_opt_str(io, "retirement_rationale", allocator)
				inh, has_inh := jv_opt_ref(io, "inherited_from", allocator)
				sup, has_sup := jv_opt_str(io, "supersedes_item_id", allocator)
				append(&its, Continuity_Item{
					item_id                  = jv_str_default(io, "item_id", allocator),
					category                 = cat,
					epistemic_status         = ep,
					retention_class          = rc,
					summary                  = jv_str_default(io, "summary", allocator),
					detail                   = det,
					has_detail               = has_det,
					rationale                = rat,
					has_rationale            = has_rat,
					protected                = jv_bool(io, "protected", false),
					retired                  = jv_bool(io, "retired", false),
					retirement_rationale     = rrat,
					has_retirement_rationale = has_rrat,
					inherited_from           = inh,
					has_inherited_from       = has_inh,
					references               = jv_ref_array(io, "references", allocator),
					external_reference_ids   = jv_str_array(io, "external_reference_ids", allocator),
					supersedes_item_id       = sup,
					has_supersedes_item_id   = has_sup,
				})
			}
			doc.items = its[:]
		}
	}
	if cpv, ok_cp := obj["checkpoints"]; ok_cp {
		if cparr, is_arr := cpv.(json.Array); is_arr && len(cparr) > 0 {
			cps := make([dynamic]Capsule_Checkpoint_Record, 0, len(cparr), allocator)
			for cpe in cparr {
				cpo, ok_cpo := cpe.(json.Object)
				if !ok_cpo do continue
				sid, has_sid := jv_opt_str(cpo, "session_id", allocator)
				usn, has_usn := jv_opt_str(cpo, "unsaved_state_note", allocator)
				append(&cps, Capsule_Checkpoint_Record{
					checkpoint_id      = jv_str_default(cpo, "checkpoint_id", allocator),
					revision_id        = jv_str_default(cpo, "revision_id", allocator),
					commit_id          = jv_str_default(cpo, "commit_id", allocator),
					label              = jv_str_default(cpo, "label", allocator),
					summary            = jv_str_default(cpo, "summary", allocator),
					session_id         = sid,
					has_session_id     = has_sid,
					unsaved_state_note = usn,
					has_unsaved_note   = has_usn,
				})
			}
			doc.checkpoints = cps[:]
		}
	}
	return doc, true
}

// ── Destroy / Cleanup Helpers (Zero Leaks) ────────────────────────────────────

record_key_destroy :: proc(k: ^Record_Key, allocator := context.allocator) {
	delete(k.domain_id, allocator)
	delete(k.local_id, allocator)
}

record_ref_destroy :: proc(r: ^Record_Ref, allocator := context.allocator) {
	record_key_destroy(&r.key, allocator)
	delete(r.revision_id, allocator)
}

str_slice_destroy :: proc(arr: []string, allocator := context.allocator) {
	if arr == nil do return
	for s in arr do delete(s, allocator)
	delete(arr, allocator)
}

ref_slice_destroy :: proc(arr: []Record_Ref, allocator := context.allocator) {
	if arr == nil do return
	for &r in arr do record_ref_destroy(&r, allocator)
	delete(arr, allocator)
}

family_data_destroy :: proc(fd: ^Family_Data, allocator := context.allocator) {
	delete(fd.kind_label, allocator)
	delete(fd.subject_id, allocator); delete(fd.policy_id, allocator); delete(fd.scope, allocator)
	str_slice_destroy(fd.permissions, allocator); delete(fd.rationale, allocator)
	delete(fd.media_type, allocator); delete(fd.external_key, allocator)
	delete(fd.source_uri, allocator); delete(fd.source_digest, allocator)
	record_ref_destroy(&fd.parent_ref, allocator)
	delete(fd.canonical_label, allocator); delete(fd.namespace, allocator)
	str_slice_destroy(fd.aliases, allocator); record_ref_destroy(&fd.target_ref, allocator)
	delete(fd.occurrence_id, allocator); record_ref_destroy(&fd.witness_ref, allocator)
	delete(fd.value, allocator); delete(fd.unit, allocator); delete(fd.measurement_method, allocator)
	delete(fd.proposition, allocator); delete(fd.polarity, allocator); delete(fd.layer, allocator)
	delete(fd.holder, allocator); record_ref_destroy(&fd.evidence_ref, allocator); delete(fd.role, allocator)
	delete(fd.axis, allocator); delete(fd.calendar_id, allocator); delete(fd.precision, allocator)
	delete(fd.label, allocator); delete(fd.unknown_reason, allocator); delete(fd.branch_id, allocator)
	delete(fd.actor, allocator); delete(fd.action_id, allocator); delete(fd.tool, allocator)
	delete(fd.outcome, allocator); record_ref_destroy(&fd.feedback_ref, allocator)
	delete(fd.operation_id, allocator); delete(fd.implementation_id, allocator); delete(fd.version, allocator)
	delete(fd.input_contract, allocator); delete(fd.output_contract, allocator)
	str_slice_destroy(fd.dependencies, allocator)
	delete(fd.authorization_policy, allocator); delete(fd.resource_requirements, allocator)
	delete(fd.collection_id, allocator); delete(fd.title, allocator); delete(fd.view_contract, allocator)
	ref_slice_destroy(fd.members, allocator); delete(fd.maintained_by, allocator)
	delete(fd.generation_id, allocator); delete(fd.producer_id, allocator); delete(fd.configuration_digest, allocator)
	str_slice_destroy(fd.supported_operations, allocator); ref_slice_destroy(fd.input_revisions, allocator)
	delete(fd.job_id, allocator); delete(fd.state, allocator); delete(fd.watermark, allocator)
	delete(fd.checkpoint_id, allocator); record_ref_destroy(&fd.receipt_ref, allocator); delete(fd.cursor, allocator)
	delete(fd.canonical_key, allocator); delete(fd.program_id, allocator); delete(fd.campaign_id, allocator)
	delete(fd.experiment_id, allocator); delete(fd.attempt_id, allocator); delete(fd.status, allocator)
	delete(fd.source_manifest_digest, allocator); delete(fd.result_digest, allocator); delete(fd.negative_reason, allocator)
	delete(fd.author_id, allocator); delete(fd.review_state, allocator); delete(fd.obligation_state, allocator)
	delete(fd.due_coordinate, allocator); delete(fd.world_id, allocator); delete(fd.epistemic_layer, allocator)
	delete(fd.story_coordinate, allocator); delete(fd.coordinate_system, allocator); delete(fd.geometry_format, allocator)
	if fd.geometry_bytes != nil do delete(fd.geometry_bytes, allocator)
	record_ref_destroy(&fd.route_from, allocator); record_ref_destroy(&fd.route_to, allocator)
	delete(fd.authority_reference, allocator); delete(fd.revokes, allocator)
	delete(fd.project_id, allocator); delete(fd.capsule_id, allocator); delete(fd.curator_principal_id, allocator)
	delete(fd.session_id, allocator); delete(fd.summary, allocator)
	fd^ = {}
}

record_envelope_destroy :: proc(env: ^Record_Envelope, allocator := context.allocator) {
	delete(env.owner_principal_id, allocator)
	delete(env.branch_id, allocator)
	delete(env.title, allocator)
	family_data_destroy(&env.family_data, allocator)
	record_ref_destroy(&env.authority_evidence, allocator)
	delete(env.authority_rationale, allocator)
	env^ = {}
}

stored_record_destroy :: proc(rec: ^Stored_Record, allocator := context.allocator) {
	record_key_destroy(&rec.key, allocator)
	delete(rec.revision_id, allocator)
	delete(rec.payload_digest, allocator)
	if rec.payload != nil do delete(rec.payload, allocator)
	delete(rec.format_id, allocator)
	delete(rec.schema_id, allocator)
	record_envelope_destroy(&rec.envelope, allocator)
	delete(rec.created_commit_id, allocator)
	for &tc in rec.temporal_coordinates {
		delete(tc.coordinate_id, allocator)
		delete(tc.calendar_id, allocator)
		delete(tc.value_label, allocator)
		delete(tc.unknown_reason, allocator)
		delete(tc.branch_id, allocator)
	}
	delete(rec.temporal_coordinates, allocator)
	for &sb in rec.source_bindings {
		delete(sb.binding_id, allocator)
		delete(sb.occurrence_id, allocator)
		record_ref_destroy(&sb.source, allocator)
		delete(sb.evidence_role, allocator)
	}
	delete(rec.source_bindings, allocator)
	for &er in rec.external_references {
		delete(er.reference_id, allocator)
		delete(er.event_id, allocator)
		record_ref_destroy(&er.target, allocator)
		record_ref_destroy(&er.authorization_receipt, allocator)
		delete(er.authorization_digest, allocator)
		delete(er.resolver_id, allocator)
	}
	delete(rec.external_references, allocator)
	rec^ = {}
}

record_summaries_destroy :: proc(list: []Record_Summary, allocator := context.allocator) {
	if list == nil do return
	for &s in list {
		record_key_destroy(&s.key, allocator)
		delete(s.revision_id, allocator)
		delete(s.title, allocator)
		delete(s.branch_id, allocator)
	}
	delete(list, allocator)
}

capsule_document_destroy :: proc(doc: ^Capsule_Document, allocator := context.allocator) {
	delete(doc.capsule_id, allocator)
	delete(doc.project_id, allocator)
	delete(doc.curator_principal_id, allocator)
	str_slice_destroy(doc.collaborator_principals, allocator)
	delete(doc.archive_rationale, allocator)
	delete(doc.persona_profile.communication_style, allocator)
	str_slice_destroy(doc.persona_profile.intellectual_dispositions, allocator)
	delete(doc.persona_profile.agent_role, allocator)
	str_slice_destroy(doc.persona_profile.responsibilities, allocator)
	delete(doc.persona_profile.working_identity, allocator)
	delete(doc.project_orientation, allocator)
	delete(doc.execution_state.current_focus, allocator)
	delete(doc.execution_state.active_branch, allocator)
	str_slice_destroy(doc.execution_state.open_questions, allocator)
	str_slice_destroy(doc.execution_state.next_actions, allocator)
	delete(doc.execution_state.latest_checkpoint_id, allocator)
	for &s in doc.attached_sessions {
		delete(s.session_id, allocator)
		delete(s.principal_id, allocator)
		delete(s.conversation_label, allocator)
	}
	delete(doc.attached_sessions, allocator)
	record_ref_destroy(&doc.forked_from.capsule, allocator)
	delete(doc.forked_from.relation_kind, allocator)
	delete(doc.forked_from.rationale, allocator)
	for &m in doc.merged_from {
		record_ref_destroy(&m.capsule, allocator)
		delete(m.relation_kind, allocator)
		delete(m.rationale, allocator)
	}
	delete(doc.merged_from, allocator)
	for &it in doc.items {
		delete(it.item_id, allocator)
		delete(it.summary, allocator)
		delete(it.detail, allocator)
		delete(it.rationale, allocator)
		delete(it.retirement_rationale, allocator)
		record_ref_destroy(&it.inherited_from, allocator)
		ref_slice_destroy(it.references, allocator)
		str_slice_destroy(it.external_reference_ids, allocator)
		delete(it.supersedes_item_id, allocator)
	}
	delete(doc.items, allocator)
	for &cp in doc.checkpoints {
		delete(cp.checkpoint_id, allocator)
		delete(cp.revision_id, allocator)
		delete(cp.commit_id, allocator)
		delete(cp.label, allocator)
		delete(cp.summary, allocator)
		delete(cp.session_id, allocator)
		delete(cp.unsaved_state_note, allocator)
	}
	delete(doc.checkpoints, allocator)
	doc^ = {}
}

stored_capsule_destroy :: proc(cap: ^Stored_Capsule, allocator := context.allocator) {
	record_key_destroy(&cap.key, allocator)
	delete(cap.revision_id, allocator)
	delete(cap.title, allocator)
	capsule_document_destroy(&cap.document, allocator)
	delete(cap.created_commit_id, allocator)
	delete(cap.payload_digest, allocator)
	cap^ = {}
}

// Keep unused import clean
_ :: strconv.parse_int

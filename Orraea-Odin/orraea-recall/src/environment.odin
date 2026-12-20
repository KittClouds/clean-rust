package orraea_recall

import "core:mem"
import om "../../orraea-memory/src"

Context_Environment :: struct {
	engine:    ^Recall_Engine,
	actor:     om.Request_Actor,
	domain_id: string,
}

context_env_init :: proc(engine: ^Recall_Engine, actor: om.Request_Actor, domain_id: string) -> Context_Environment {
	return Context_Environment{
		engine    = engine,
		actor     = actor,
		domain_id = domain_id,
	}
}

env_search :: proc(
	env:       ^Context_Environment,
	req:       Recall_Request,
	ws:        ^Recall_Workspace = nil,
	out_alloc: mem.Allocator = context.allocator,
) -> (Recall_Packet, Recall_Error) {
	if env == nil || env.engine == nil do return {}, .Invalid_Request
	r := req
	r.domain_id = env.domain_id
	return execute_recall(env.engine, env.actor, r, ws, out_alloc)
}

env_continue_search :: proc(
	env:       ^Context_Environment,
	req:       Recall_Request,
	token:     Continuation_Token,
	ws:        ^Recall_Workspace = nil,
	out_alloc: mem.Allocator = context.allocator,
) -> (Recall_Packet, Recall_Error) {
	if env == nil || env.engine == nil do return {}, .Invalid_Request
	if token.domain_id != env.domain_id {
		return {}, .Invalid_Request
	}
	r := req
	r.domain_id = env.domain_id
	r.continuation = token
	r.has_continuation = true
	return execute_recall(env.engine, env.actor, r, ws, out_alloc)
}

env_slice_bytes :: proc(
	env:       ^Context_Environment,
	ref:       om.Record_Ref,
	offset:    u64,
	length:    u64,
	allocator: mem.Allocator = context.allocator,
) -> ([]u8, Recall_Error) {
	if env == nil || env.engine == nil || env.engine.store == nil do return nil, .Invalid_Request
	if env.actor.domain_id != env.domain_id || ref.key.domain_id != env.domain_id {
		return nil, .Permission_Denied
	}
	data, err := om.source_read(env.engine.store, env.actor, ref, offset, length, require_utf8 = false, verify_full = true, allocator = allocator)
	if err != .None {
		return nil, map_mem_error(err)
	}
	return data, .None
}

env_slice_utf8 :: proc(
	env:       ^Context_Environment,
	ref:       om.Record_Ref,
	offset:    u64,
	length:    u64,
	allocator: mem.Allocator = context.allocator,
	ws:        ^Recall_Workspace = nil,
) -> (string, Recall_Error) {
	if env == nil || env.engine == nil || env.engine.store == nil do return "", .Invalid_Request
	if env.actor.domain_id != env.domain_id || ref.key.domain_id != env.domain_id {
		return "", .Permission_Denied
	}
	prev_alloc := context.allocator
	context.allocator = workspace_allocator(ws) if ws != nil else prev_alloc
	defer context.allocator = prev_alloc
	data, err := om.source_read(env.engine.store, env.actor, ref, offset, length, require_utf8 = true, verify_full = true, allocator = allocator)
	if err != .None {
		return "", map_mem_error(err)
	}
	return string(data), .None
}

env_inspect_record :: proc(
	env:       ^Context_Environment,
	ref:       om.Record_Ref,
	allocator: mem.Allocator = context.allocator,
) -> (om.Record_Inspection, Recall_Error) {
	if env == nil || env.engine == nil || env.engine.store == nil do return {}, .Invalid_Request
	insp, err := om.inspect_record(env.engine.store, env.actor, ref, allocator)
	if err != .None do return {}, map_mem_error(err)
	return insp, .None
}

env_traverse_outgoing :: proc(
	env:       ^Context_Environment,
	from:      om.Record_Ref,
	allocator: mem.Allocator = context.allocator,
) -> ([]om.Stored_Memory_Relation, Recall_Error) {
	if env == nil || env.engine == nil || env.engine.store == nil do return nil, .Invalid_Request
	rels, err := om.relations_from_record(env.engine.store, env.actor, from, allocator)
	if err != .None do return nil, map_mem_error(err)
	return rels, .None
}

destroy_record_inspection :: proc(ri: ^om.Record_Inspection, allocator := context.allocator) {
	if ri == nil do return
	om.record_key_destroy(&ri.key, allocator)
	delete(ri.revision_id, allocator)
	delete(ri.current_revision_id, allocator)
	delete(ri.record_kind, allocator)
	delete(ri.owner_principal_id, allocator)
	if ri.has_branch_id do delete(ri.branch_id, allocator)
	delete(ri.title, allocator)
	delete(ri.payload_digest, allocator)
	delete(ri.created_commit_id, allocator)
	for &tc in ri.temporal_coordinates {
		delete(tc.coordinate_id, allocator)
		delete(tc.calendar_id, allocator)
		if tc.has_value_label do delete(tc.value_label, allocator)
		if tc.has_unknown_reason do delete(tc.unknown_reason, allocator)
		if tc.has_branch_id do delete(tc.branch_id, allocator)
	}
	delete(ri.temporal_coordinates, allocator)
	for &ae in ri.authority_history {
		delete(ae.event_id, allocator)
		delete(ae.revision_id, allocator)
		if ae.has_prior_state do delete(ae.prior_state, allocator)
		delete(ae.next_state, allocator)
		delete(ae.actor_principal_id, allocator)
		if ae.has_evidence do om.record_ref_destroy(&ae.evidence, allocator)
		delete(ae.rationale, allocator)
		delete(ae.created_commit_id, allocator)
	}
	delete(ri.authority_history, allocator)
	ri^ = {}
}

env_compare_revisions :: proc(
	env:       ^Context_Environment,
	older:     om.Record_Ref,
	newer:     om.Record_Ref,
	allocator: mem.Allocator = context.allocator,
) -> (om.Record_Inspection, om.Record_Inspection, bool, Recall_Error) {
	if env == nil || env.engine == nil || env.engine.store == nil do return {}, {}, false, .Invalid_Request
	o, e1 := om.inspect_record(env.engine.store, env.actor, older, allocator)
	if e1 != .None do return {}, {}, false, map_mem_error(e1)
	n, e2 := om.inspect_record(env.engine.store, env.actor, newer, allocator)
	if e2 != .None {
		destroy_record_inspection(&o, allocator)
		return {}, {}, false, map_mem_error(e2)
	}
	changed := o.payload_digest != n.payload_digest
	return o, n, changed, .None
}

map_mem_error :: proc "contextless" (err: om.Memory_Error) -> Recall_Error {
	#partial switch err {
	case .None:                    return .None
	case .Permission_Denied:       return .Permission_Denied
	case .Resource_Not_Found, .Typed_Record_Not_Found: return .Resource_Not_Found
	case .Invalid_Input, .Invalid_Utf8_Boundary, .Range_Out_Of_Bounds: return .Invalid_Request
	case:                          return .Memory_Failure
	}
}

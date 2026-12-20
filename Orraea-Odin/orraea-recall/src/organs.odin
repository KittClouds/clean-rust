package orraea_recall

import "core:fmt"
import "core:math"
import "core:mem"
import "core:slice"
import "core:strings"
import "core:time"
import kv "../../kitsune-vault/src"
import om "../../orraea-memory/src"
import bj "../../bionic-jina/src"
import bq "../../bionic-quant/src"
import pg "../../pharos-graph/src"
import pe "../../pharos-eyes/src"

// ── Live Domain Read ACL Check (Respects Immediate Revocation) ───────────────

check_live_domain_read :: proc(
	store:     ^om.Memory_Store,
	actor:     om.Request_Actor,
	domain_id: string,
	alloc:     mem.Allocator,
) -> (role: om.Member_Role, err: Recall_Error) {
	if store == nil || store.db == nil || len(actor.principal_id) == 0 || len(domain_id) == 0 {
		return .Reader, .Invalid_Request
	}
	if actor.domain_id != domain_id {
		return .Reader, .Permission_Denied
	}

	stmt: ^kv.SQLite3_Stmt
	sql: cstring = "SELECT m.role, m.scopes_json, m.active, d.domain_kind FROM membership_event m JOIN domain d ON d.domain_id = m.domain_id WHERE m.domain_id = ?1 AND m.principal_id = ?2 ORDER BY m.event_seq DESC LIMIT 1;"
	if kv.sqlite3_prepare_v2(store.db, sql, -1, &stmt, nil) != kv.SQLITE_OK {
		return .Reader, .Memory_Failure
	}
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, domain_id)
	kv.bc1_bind_text(stmt, 2, actor.principal_id)
	if kv.sqlite3_step(stmt) != kv.SQLITE_ROW {
		return .Reader, .Permission_Denied
	}
	role_s := kv.bc1_col_string(stmt, 0, alloc)
	scopes := kv.bc1_col_string(stmt, 1, alloc)
	active := kv.sqlite3_column_int(stmt, 2)
	dk_s := kv.bc1_col_string(stmt, 3, alloc)
	if active != 1 do return .Reader, .Permission_Denied

	parsed_role, ok_r := om.member_role_parse(role_s)
	if !ok_r do return .Reader, .Permission_Denied

	if parsed_role == .Owner || parsed_role == .Custodian {
		return parsed_role, .None
	}

	prefix := "record"
	switch dk_s {
	case "scientific_library": prefix = "library"
	case "scientist_notebook": prefix = "notebook"
	case "foxglove":           prefix = "foxglove"
	case "agent_memory":       prefix = "agent"
	}
	req1 := fmt.aprintf(`"%s:read"`, prefix, allocator = alloc)
	req2 := `"record:read"`
	if strings.contains(scopes, `"*"`) || strings.contains(scopes, req1) || strings.contains(scopes, req2) {
		return parsed_role, .None
	}
	return .Reader, .Permission_Denied
}

// ── Eligibility Bitset Computation (Pre-Candidate Scope & ACL Isolation) ──────

@(private)
meta_passes_scope :: proc(
	m:      Indexed_Entry_Meta,
	actor:  om.Request_Actor,
	role:   om.Member_Role,
	req:    Recall_Request,
	prep:   Prepared_Query,
) -> bool {
	if m.deleted do return false

	// Access_Tier check (fail-closed)
	switch m.access_tier {
	case .Domain_Shared:
	case .Private:
		if m.owner_principal_id != actor.principal_id do return false
	case .Sealed:
		if role != .Custodian do return false
	}

	if req.access_policy == .Current_Only {
		if !m.is_current || m.lifecycle == .Withdrawn do return false
	}

	if req.has_branch_id {
		if !m.has_branch_id || m.branch_id != req.branch_id do return false
	}

	if len(req.families) > 0 {
		fam_ok := false
		for rf in req.families {
			if m.family == rf {
				fam_ok = true
				break
			}
		}
		if !fam_ok do return false
	}

	// Perspective & temporal filters
	if req.temporal.has_max_disclosure && m.has_disclosure_ord {
		if m.disclosure_ordinal > req.temporal.max_disclosure_ordinal do return false
	}
	if !req.temporal.include_world_truth && m.is_world_truth && role != .Custodian && role != .Owner {
		return false
	}
	if !req.temporal.include_world_truth && m.is_world_truth && req.profile == .Foxglove_Perspective {
		return false
	}
	if req.temporal.has_holder_id && m.has_holder_id {
		if m.holder_id != req.temporal.holder_id do return false
	}

	has_win := prep.has_date_bounds || req.temporal.has_valid_start || req.temporal.has_valid_end
	if has_win {
		lo := min(i64)
		hi := max(i64)
		if prep.has_date_bounds {
			lo = prep.parsed_date_lo
			hi = prep.parsed_date_hi
		}
		if req.temporal.has_valid_start && req.temporal.valid_start_unix_ms > lo {
			lo = req.temporal.valid_start_unix_ms
		}
		if req.temporal.has_valid_end && req.temporal.valid_end_unix_ms < hi {
			hi = req.temporal.valid_end_unix_ms
		}
		if m.has_temporal_min || m.has_temporal_max {
			t_lo := m.temporal_min if m.has_temporal_min else m.temporal_max
			t_hi := m.temporal_max if m.has_temporal_max else m.temporal_min
			if t_hi < lo || t_lo > hi do return false
		}
	}

	return true
}

@(private)
build_acl_bitset :: proc(
	dom:   ^Domain_Recall_State,
	actor: om.Request_Actor,
	role:  om.Member_Role,
	req:   Recall_Request,
	prep:  Prepared_Query,
	ws:    ^Recall_Workspace,
) {
	if dom == nil || len(dom.lex_docs) == 0 {
		clear(&ws.acl_bitset)
		return
	}
	bitset_ensure_zero(&ws.acl_bitset, dom.next_ext_doc_id)
	for m in dom.lex_docs {
		if meta_passes_scope(m, actor, role, req, prep) {
			bitset_set(ws.acl_bitset[:], m.ext_doc_id)
		}
	}
}

// ── Top-Level Recall Execution Entrypoints ───────────────────────────────────

execute_recall :: proc(
	engine:    ^Recall_Engine,
	actor:     om.Request_Actor,
	req:       Recall_Request,
	ws_opt:    ^Recall_Workspace = nil,
	out_alloc: mem.Allocator = context.allocator,
) -> (Recall_Packet, Recall_Error) {
	if engine == nil || engine.store == nil do return {}, .Invalid_Request
	if req.access_policy == .Current_Only || req.access_policy == .Allow_Historical {}

	// Manage local workspace cleanly if caller didn't pass one
	local_ws: Recall_Workspace
	ws := ws_opt
	if ws == nil {
		local_ws = workspace_init(DEFAULT_WS_ARENA_BYTES, engine.allocator)
		ws = &local_ws
	}
	defer if ws_opt == nil do workspace_destroy(&local_ws)

	workspace_reset(ws)
	ws.warm_queries += 1
	ws_alloc := workspace_allocator(ws)

	// 1. Live ACL domain read gate
	role, acl_err := check_live_domain_read(engine.store, actor, req.domain_id, ws_alloc)
	if acl_err != .None {
		return {}, acl_err
	}

	dom := ensure_domain_state(engine, req.domain_id)

	// 2. Sync Identity_Cache & reusable Weave workspace BEFORE switching context.allocator to bump arena
	id_epoch := dom.identity_cache.commit_watermark if dom.identity_cache.commit_watermark > 0 else i64(1)
	identity_cache_sync_if_needed(engine, dom, actor, req.branch_id, req.has_branch_id, id_epoch)
	if len(dom.lex_docs) > 0 {
		_ = workspace_ensure_weave(ws, u32(len(dom.lex_docs)), 1024)
	}

	// Route all ephemeral SQLite / Odin temporaries through the pre-allocated workspace arena (0 warm heap allocs)
	prev_ctx_alloc := context.allocator
	context.allocator = ws_alloc
	defer context.allocator = prev_ctx_alloc

	// Query planner (Identity_Cache epoch already current -> 0 Identity SQLite queries!)
	prepared := prepare_query(engine, dom, actor, role, req, id_epoch, ws, out_alloc)

	// 3. Organ execution into ws.candidates
	has_capsule := false
	capsule_opt := om.Stored_Capsule{}

	gather_all_organs(
		engine, dom, actor, role, req, prepared, ws, out_alloc,
		&capsule_opt, &has_capsule,
	)

	discovered := len(ws.candidates)
	exposed := discovered // Pre-candidate ACL & eligibility already applied at organ ingress

	// 4. Confluence RRF + Distinct-Resource Preservation + Obligations
	ob_cov_out := fuse_and_reconcile(
		ws, ws.candidates[:], req.obligations, req.rrf_k, req.budgets.max_total_candidates, out_alloc,
	)

	lex_gen := dom.active_lex_gen_id
	has_lex := len(lex_gen) > 0
	if dom.has_custom_lex && dom.lex_vtable.generation_id != nil {
		lex_gen = dom.lex_vtable.generation_id(dom.lex_ctx)
		has_lex = len(lex_gen) > 0
	}
	num_gen := dom.active_num_gen_id
	has_num := len(num_gen) > 0

	// 5. Context Weaver
	pkt := weave_context(
		engine, actor, req, prepared, ws.ranked[:], capsule_opt, has_capsule,
		discovered, exposed, ws.trace[:], ws.warnings[:],
		lex_gen, has_lex, num_gen, has_num, ws, out_alloc,
	)
	pkt.obligations = ob_cov_out
	return pkt, .None
}

@(private)
stored_record_to_candidate :: proc(
	sr:     om.Stored_Record,
	is_cur: bool,
	organ:  Acquisition_Organ,
	score:  f64,
	rank:   int,
	rels:   []string,
	alloc:  mem.Allocator,
) -> Recall_Candidate {
	rel_cp := make([]string, len(rels), alloc)
	for r, i in rels do rel_cp[i] = strings.clone(r, alloc)

	tmin: i64 = 0
	tmax: i64 = 0
	has_tmin := false
	has_tmax := false
	for tc in sr.temporal_coordinates {
		if tc.has_lower_bound {
			if !has_tmin || tc.lower_bound < tmin {
				tmin = tc.lower_bound
				has_tmin = true
			}
		}
		if tc.has_upper_bound {
			if !has_tmax || tc.upper_bound > tmax {
				tmax = tc.upper_bound
				has_tmax = true
			}
		}
	}

	spk := ""
	has_spk := false
	if len(sr.envelope.family_data.author_id) > 0 {
		spk = sr.envelope.family_data.author_id
		has_spk = true
	} else if len(sr.envelope.family_data.actor) > 0 {
		spk = sr.envelope.family_data.actor
		has_spk = true
	}

	return Recall_Candidate{
		key               = om.Record_Key{domain_id = strings.clone(sr.key.domain_id, alloc), local_id = strings.clone(sr.key.local_id, alloc)},
		revision_id       = strings.clone(sr.revision_id, alloc),
		is_current        = is_cur,
		branch_id         = clone_optional_str(sr.envelope.has_branch_id, sr.envelope.branch_id, alloc),
		has_branch_id     = sr.envelope.has_branch_id,
		family            = sr.envelope.family_data.family,
		lifecycle         = sr.envelope.lifecycle,
		resolution        = default_resolution_for_family(sr.envelope.family_data.family),
		organ             = organ,
		raw_score         = score,
		raw_rank          = rank,
		title             = strings.clone(sr.envelope.title, alloc),
		speaker_or_author = clone_optional_str(has_spk, spk, alloc),
		has_speaker       = has_spk,
		temporal_min      = tmin,
		has_temporal_min  = has_tmin,
		temporal_max      = tmax,
		has_temporal_max  = has_tmax,
		relationships     = rel_cp,
	}
}

// ── Organ Gathering ──────────────────────────────────────────────────────────

gather_all_organs :: proc(
	engine:      ^Recall_Engine,
	dom:         ^Domain_Recall_State,
	actor:       om.Request_Actor,
	role:        om.Member_Role,
	req:         Recall_Request,
	prep:        Prepared_Query,
	ws:          ^Recall_Workspace,
	out_alloc:   mem.Allocator,
	capsule_out: ^om.Stored_Capsule,
	has_cap_out: ^bool,
) {
	ws_alloc := workspace_allocator(ws)
	max_per := max(1, req.budgets.max_candidates_per_organ)
	actor_acl_u64 := compute_actor_acl_u64(dom, actor.principal_id, role)
	build_acl_bitset(dom, actor, role, req, prep, ws)

	// 0. Lifeboat Capsule Fast-Path
	if req.profile == .Lifeboat_Resume {
		t0 := time.tick_now()
		cap, cerr := om.capsule_read(engine.store, actor, req.capsule_ref, out_alloc)
		cap_cnt := 0
		if cerr == .None {
			capsule_out^ = cap
			has_cap_out^ = true

			cap_rec, rc_err := om.read_record(engine.store, actor, req.capsule_ref, ws_alloc)
			if rc_err == .None {
				cap_cand := stored_record_to_candidate(cap_rec, true, .Lifeboat_Capsule, 1.0, 1, nil, ws_alloc)
				cap_cand.resolution = .Record
				append(&ws.candidates, cap_cand)
				cap_cnt += 1
			}

			r_rank := 2
			for item in cap.document.items {
				if item.retired do continue
				for rr in item.references {
					item_rec, ierr := om.read_record(engine.store, actor, rr, ws_alloc)
					if ierr != .None do continue
					head_r, ok_h := om.resource_head_rev(engine.store, rr.key, ws_alloc)
					is_c := ok_h && head_r == item_rec.revision_id
					rel_s := fmt.aprintf("capsule_item:%s", item.item_id, allocator = ws_alloc)
					rels := [1]string{rel_s}
					sc := 0.95 if item.protected else 0.85
					icand := stored_record_to_candidate(item_rec, is_c, .Direct_Record, sc, r_rank, rels[:], ws_alloc)
					append(&ws.candidates, icand)
					r_rank += 1
					cap_cnt += 1
				}
			}
			append(&ws.trace, Organ_Trace_Entry{
				organ           = .Lifeboat_Capsule,
				status          = .Executed,
				candidate_count = cap_cnt,
				elapsed_micros  = u64(time.duration_microseconds(time.tick_since(t0))),
				detail          = "lifeboat capsule loaded",
			})
			if len(strings.trim_space(prep.original_query)) == 0 {
				return
			}
		} else {
			append(&ws.trace, Organ_Trace_Entry{
				organ          = .Lifeboat_Capsule,
				status         = .Unavailable,
				elapsed_micros = u64(time.duration_microseconds(time.tick_since(t0))),
				detail         = "capsule unavailable or denied",
			})
		}
	}

	// 1. Direct Record exact refs & keys
	if len(req.exact_refs) > 0 || len(req.exact_keys) > 0 {
		t0 := time.tick_now()
		dir_cnt := 0
		rk := 1
		for rr in req.exact_refs {
			sr, err := om.read_record(engine.store, actor, rr, ws_alloc)
			if err != .None do continue
			hrev, ok_h := om.resource_head_rev(engine.store, rr.key, ws_alloc)
			is_c := ok_h && hrev == sr.revision_id
			if req.access_policy == .Current_Only && (!is_c || sr.envelope.lifecycle == .Withdrawn) do continue
			append(&ws.candidates, stored_record_to_candidate(sr, is_c, .Direct_Record, 1.0 / f64(rk), rk, nil, ws_alloc))
			rk += 1
			dir_cnt += 1
		}
		for kk in req.exact_keys {
			sr, err := om.read_current(engine.store, actor, kk, ws_alloc)
			if err != .None do continue
			if req.access_policy == .Current_Only && sr.envelope.lifecycle == .Withdrawn do continue
			append(&ws.candidates, stored_record_to_candidate(sr, true, .Direct_Record, 1.0 / f64(rk), rk, nil, ws_alloc))
			rk += 1
			dir_cnt += 1
		}
		append(&ws.trace, Organ_Trace_Entry{
			organ           = .Direct_Record,
			status          = .Executed,
			candidate_count = dir_cnt,
			elapsed_micros  = u64(time.duration_microseconds(time.tick_since(t0))),
			detail          = "direct exact resolution",
		})
		if prep.direct_fast_path && dir_cnt > 0 {
			return
		}
	}

	// 2. Temporal / Foxglove Perspective Organ
	if req.budgets.enable_temporal {
		t0 := time.tick_now()
		t_cnt := 0
		if req.profile == .Foxglove_Perspective && req.has_branch_id {
			fq := om.Foxglove_Perspective_Query{
				domain_id           = req.domain_id,
				branch_id           = req.branch_id,
				holder_id           = req.temporal.holder_id,
				has_holder_id       = req.temporal.has_holder_id,
				max_chapter         = req.temporal.max_disclosure_ordinal,
				has_max_chapter     = req.temporal.has_max_disclosure,
				include_world_truth = req.temporal.include_world_truth,
				limit               = max_per,
			}
			sums, ferr := om.foxglove_perspective(engine.store, actor, fq, ws_alloc)
			if ferr == .None {
				for sum, i in sums {
					sr, rerr := om.read_record(engine.store, actor, om.Record_Ref{key = sum.key, revision_id = sum.revision_id}, ws_alloc)
					if rerr != .None do continue
					append(&ws.candidates, stored_record_to_candidate(sr, true, .Temporal_Index, 1.0 / f64(i + 1), i + 1, nil, ws_alloc))
					t_cnt += 1
				}
			}
		} else if prep.has_date_bounds || req.temporal.has_valid_start || req.temporal.has_valid_end {
			// Score matching temporal window entries from lex_docs (already bounds-filtered into ws.acl_bitset!)
			if dom.lex_vtable.query != nil && len(dom.lex_docs) > 0 {
				lq := Lexical_Query{query_text = prep.original_query, acl_u64 = actor_acl_u64, limit = max_per}
				if dom.lex_vtable.query(dom.lex_ctx, ws, lq, ws.acl_bitset[:], &ws.lex_hits) == .None {
					for hit in ws.lex_hits {
						cand := lexical_hit_to_candidate(hit, .Temporal_Index, ws_alloc)
						append(&ws.candidates, cand)
						t_cnt += 1
					}
				}
			}
		}
		append(&ws.trace, Organ_Trace_Entry{
			organ           = .Temporal_Index,
			status          = .Executed,
			candidate_count = t_cnt,
			elapsed_micros  = u64(time.duration_microseconds(time.tick_since(t0))),
			detail          = "temporal and perspective organ",
		})
	}

	// 3. Pluggable Lexical Organ (Syve_Weave_Adapter or custom swapped socket) + Bounded Raw Fallback
	if req.budgets.enable_lexical {
		t0 := time.tick_now()
		has_active, has_stale_failed, active_gen_id := check_representation_status(engine.store, req.domain_id, "lexical_context", ws_alloc)
		if !has_active && len(dom.lex_docs) > 0 && !has_stale_failed {
			// In-memory index exists without SQLite rep row
			has_active = true
		}

		lex_cnt := 0
		if has_active && dom.lex_vtable.query != nil && len(dom.lex_docs) > 0 {
			q_str := join_expanded_query(prep, ws_alloc)
			lq := Lexical_Query{query_text = q_str, acl_u64 = actor_acl_u64, limit = max_per}
			if dom.lex_vtable.query(dom.lex_ctx, ws, lq, ws.acl_bitset[:], &ws.lex_hits) == .None {
				for hit in ws.lex_hits {
					cand := lexical_hit_to_candidate(hit, .Contextual_Lexical, ws_alloc)
					if len(active_gen_id) > 0 {
						cand.generation_id = active_gen_id
						cand.has_gen_id = true
					}
					append(&ws.candidates, cand)
					lex_cnt += 1
				}
			}
		}

		if (lex_cnt > 0 && has_active) {
			detail := fmt.aprintf("lexical organ=%s", dom.lex_vtable.name(dom.lex_ctx), allocator = ws_alloc)
			append(&ws.trace, Organ_Trace_Entry{
				organ           = .Contextual_Lexical,
				status          = .Executed,
				candidate_count = lex_cnt,
				elapsed_micros  = u64(time.duration_microseconds(time.tick_since(t0))),
				detail          = detail,
			})
		} else if (!has_active || lex_cnt == 0) && req.budgets.allow_raw_fallback {
			raw_cnt := run_raw_lexical_fallback(engine.store, actor, role, req, prep, max_per, ws, ws_alloc)
			if raw_cnt > 0 || !has_active {
				st := Organ_Execution_Status.Fallback_Raw
				org := Acquisition_Organ.Raw_Source_Fallback
				if has_stale_failed {
					append(&ws.warnings, "lexical representation stale or failed; using bounded raw fallback")
				}
				append(&ws.trace, Organ_Trace_Entry{
					organ           = org,
					status          = st,
					candidate_count = raw_cnt,
					elapsed_micros  = u64(time.duration_microseconds(time.tick_since(t0))),
					detail          = "bounded raw source fallback",
				})
			} else {
				append(&ws.trace, Organ_Trace_Entry{
					organ          = .Contextual_Lexical,
					status         = .Executed,
					elapsed_micros = u64(time.duration_microseconds(time.tick_since(t0))),
					detail         = "0 lexical hits",
				})
			}
		} else if !has_active && has_stale_failed {
			append(&ws.warnings, "lexical representation degraded/stale with raw fallback disabled")
			append(&ws.trace, Organ_Trace_Entry{
				organ          = .Contextual_Lexical,
				status         = .Degraded_Stale,
				elapsed_micros = u64(time.duration_microseconds(time.tick_since(t0))),
				detail         = "stale or failed lexical generation",
			})
		} else {
			append(&ws.trace, Organ_Trace_Entry{
				organ          = .Contextual_Lexical,
				status         = .Executed,
				elapsed_micros = u64(time.duration_microseconds(time.tick_since(t0))),
				detail         = "no active lexical generation",
			})
		}
	}

	// 4. Numerical Organ (In-process bionic-jina + bionic-quant Cow_Directory, fail-closed policy)
	if req.budgets.enable_numerical {
		t0 := time.tick_now()
		plug := engine.plug
		if plug == nil || !plug.available || !dom.has_num_dir {
			append(&ws.warnings, "numerical organ unavailable")
			append(&ws.trace, Organ_Trace_Entry{
				organ          = .Numerical_Plug,
				status         = .Unavailable,
				elapsed_micros = u64(time.duration_microseconds(time.tick_since(t0))),
				detail         = "plug unavailable or domain unindexed",
			})
		} else if is_rejected_producer(plug.producer_id) {
			append(&ws.warnings, "numerical producer rejected by backend registry")
			append(&ws.trace, Organ_Trace_Entry{
				organ          = .Numerical_Plug,
				status         = .Unavailable,
				elapsed_micros = u64(time.duration_microseconds(time.tick_since(t0))),
				detail         = "rejected producer",
			})
		} else {
			compat := evaluate_compatibility(
				&engine.registry, engine.policy,
				plug.space_id_hex, plug.producer_id, plug.dimension,
				dom.active_num_space_id, dom.active_num_producer, dom.active_num_dim,
			)
			if !compat.compatible {
				append(&ws.warnings, fmt.aprintf("incompatible numerical space: %s", compat.reason, allocator = ws_alloc))
				append(&ws.trace, Organ_Trace_Entry{
					organ          = .Numerical_Plug,
					status         = .Unavailable,
					elapsed_micros = u64(time.duration_microseconds(time.tick_since(t0))),
					detail         = compat.reason,
				})
			} else {
				num_cnt := run_numerical_inprocess(engine, dom, actor, plug, req, prep, actor_acl_u64, max_per, ws, ws_alloc)
				append(&ws.trace, Organ_Trace_Entry{
					organ           = .Numerical_Plug,
					status          = .Executed,
					candidate_count = num_cnt,
					elapsed_micros  = u64(time.duration_microseconds(time.tick_since(t0))),
					detail          = "in-process bionic-jina + bionic-quant Cow_Directory",
				})
			}
		}
	}

	// 5. Registered Graph Traversal (+ In-process Pharos Delta-CSR++)
	if req.budgets.enable_graph && len(ws.candidates) > 0 && req.budgets.max_graph_hops > 0 {
		t0 := time.tick_now()
		g_cnt := run_graph_expansion(engine, dom, actor, req, max_per, ws, ws_alloc)
		append(&ws.trace, Organ_Trace_Entry{
			organ           = .Registered_Graph,
			status          = .Executed,
			candidate_count = g_cnt,
			elapsed_micros  = u64(time.duration_microseconds(time.tick_since(t0))),
			detail          = "graph neighbor expansion",
		})
	}

	// 6. Optional In-Process Pharos Eyes Organ (Zero subprocess spawns!)
	if req.budgets.enable_pharos_organ {
		t0 := time.tick_now()
		if dom.has_eyes_gen {
			batch := pe.evidence_batch_init()
			defer pe.evidence_batch_destroy(&batch)
			q_bytes := transmute([]u8)prep.original_query
			pe.eyes_scan_slice(&dom.eyes_gen, q_bytes, 0, 1, pe.DEFAULT_EYES_POLICY, &dom.eyes_scratch, &batch)
			append(&ws.trace, Organ_Trace_Entry{
				organ           = .Pharos_Exact,
				status          = .Executed,
				candidate_count = len(batch.records),
				elapsed_micros  = u64(time.duration_microseconds(time.tick_since(t0))),
				detail          = "in-process pharos-eyes",
			})
		} else {
			append(&ws.trace, Organ_Trace_Entry{
				organ          = .Pharos_Exact,
				status         = .Unavailable,
				elapsed_micros = u64(time.duration_microseconds(time.tick_since(t0))),
				detail         = "pharos-eyes generation not loaded",
			})
		}
	}
}

@(private)
lexical_hit_to_candidate :: proc(h: Lexical_Hit, organ: Acquisition_Organ, alloc: mem.Allocator) -> Recall_Candidate {
	return Recall_Candidate{
		key               = om.Record_Key{domain_id = strings.clone(h.key.domain_id, alloc), local_id = strings.clone(h.key.local_id, alloc)},
		revision_id       = strings.clone(h.revision_id, alloc),
		is_current        = h.is_current,
		branch_id         = clone_optional_str(h.has_branch_id, h.branch_id, alloc),
		has_branch_id     = h.has_branch_id,
		family            = h.family,
		lifecycle         = h.lifecycle,
		resolution        = h.resolution,
		span              = h.span,
		has_span          = true,
		organ             = organ,
		raw_score         = h.score,
		raw_rank          = max(1, h.rank),
		title             = strings.clone(h.title, alloc),
		speaker_or_author = clone_optional_str(h.has_speaker, h.speaker, alloc),
		has_speaker       = h.has_speaker,
		temporal_min      = h.temporal_min,
		has_temporal_min  = h.has_tmin,
		temporal_max      = h.temporal_max,
		has_temporal_max  = h.has_tmax,
	}
}

@(private)
join_expanded_query :: proc(prep: Prepared_Query, alloc: mem.Allocator) -> string {
	if len(prep.expanded_terms) == 0 do return strings.clone(prep.original_query, alloc)
	sb := strings.builder_make(alloc)
	for t, i in prep.expanded_terms {
		if i > 0 do strings.write_byte(&sb, ' ')
		strings.write_string(&sb, t)
	}
	return strings.to_string(sb)
}

@(private)
check_representation_status :: proc(
	store:     ^om.Memory_Store,
	domain_id: string,
	kind_str:  string,
	alloc:     mem.Allocator,
) -> (has_active: bool, has_stale_failed: bool, active_gen_id: string) {
	if store == nil || store.db == nil do return false, false, ""
	stmt: ^kv.SQLite3_Stmt
	sql: cstring = "SELECT generation_id, status FROM representation_generation WHERE domain_id=?1 AND representation_kind=?2 ORDER BY last_verified_unix_ms DESC, rowid DESC;"
	if kv.sqlite3_prepare_v2(store.db, sql, -1, &stmt, nil) != kv.SQLITE_OK {
		return false, false, ""
	}
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, domain_id)
	kv.bc1_bind_text(stmt, 2, kind_str)

	for kv.sqlite3_step(stmt) == kv.SQLITE_ROW {
		gid := kv.bc1_col_string(stmt, 0, alloc)
		st := kv.bc1_col_string(stmt, 1, alloc)
		if st == "active" && !has_active {
			has_active = true
			active_gen_id = gid
		} else if st == "stale" || st == "failed" {
			has_stale_failed = true
		}
	}
	return has_active, has_stale_failed, active_gen_id
}

// ── Bounded Raw Source Fallback (ACL & Withdrawn Safe, Zero BM25) ───────────

@(private)
run_raw_lexical_fallback :: proc(
	store:   ^om.Memory_Store,
	actor:   om.Request_Actor,
	role:    om.Member_Role,
	req:     Recall_Request,
	prep:    Prepared_Query,
	max_per: int,
	ws:      ^Recall_Workspace,
	alloc:   mem.Allocator,
) -> int {
	_ = role
	sums, lerr := om.list_records(store, actor, req.domain_id, has_branch = req.has_branch_id, branch = req.branch_id, limit = 2000, allocator = alloc)
	if lerr != .None do return 0

	Scored_Raw :: struct {
		cand:  Recall_Candidate,
		score: f64,
		lid:   string,
	}
	hits := make([dynamic]Scored_Raw, 0, 32, alloc)

	eval_record :: proc(
		sr:    om.Stored_Record,
		is_c:  bool,
		req:   Recall_Request,
		prep:  Prepared_Query,
		hits:  ^[dynamic]Scored_Raw,
		alloc: mem.Allocator,
	) {
		if req.access_policy == .Current_Only && (!is_c || sr.envelope.lifecycle == .Withdrawn) do return
		if len(req.families) > 0 {
			f_ok := false
			for rf in req.families do if sr.envelope.family_data.family == rf do f_ok = true
			if !f_ok do return
		}
		if req.has_branch_id && (!sr.envelope.has_branch_id || sr.envelope.branch_id != req.branch_id) do return

		low_title := ascii_tolower_str(sr.envelope.title, alloc)
		low_body := ascii_tolower_str(string(sr.payload), alloc)
		sc := 0.0
		if len(prep.expanded_terms) == 0 {
			sc = 0.1
		} else {
			for t in prep.expanded_terms {
				if strings.contains(low_title, t) do sc += 2.0
				if strings.contains(low_body, t) do sc += 1.0
			}
		}
		if sc <= 0.0 do return
		c := stored_record_to_candidate(sr, is_c, .Raw_Source_Fallback, sc, 1, nil, alloc)
		append(hits, Scored_Raw{cand = c, score = sc, lid = sr.key.local_id})
	}

	for sum in sums {
		if req.access_policy == .Allow_Historical {
			revs, herr := om.record_history(store, actor, sum.key, alloc)
			if herr != .None do continue
			hrev, _ := om.resource_head_rev(store, sum.key, alloc)
			for rv in revs {
				sr, rerr := om.read_record(store, actor, om.Record_Ref{key = sum.key, revision_id = rv}, alloc)
				if rerr != .None do continue
				eval_record(sr, rv == hrev, req, prep, &hits, alloc)
			}
		} else {
			sr, rerr := om.read_record(store, actor, om.Record_Ref{key = sum.key, revision_id = sum.revision_id}, alloc)
			if rerr != .None do continue
			eval_record(sr, true, req, prep, &hits, alloc)
		}
	}

	slice.sort_by(hits[:], proc(a, b: Scored_Raw) -> bool {
		if a.score != b.score do return a.score > b.score
		return a.lid < b.lid
	})

	lim := min(max_per, len(hits))
	for i in 0 ..< lim {
		h := hits[i].cand
		h.raw_rank = i + 1
		append(&ws.candidates, h)
	}
	return lim
}

// ── In-Process Numerical Organ (bionic-jina + bionic-quant Cow_Directory) ────

@(private)
embed_query_inprocess :: proc(plug: ^Numerical_Plug_Provider, text: string, out_vec: []f32) -> bool {
	if plug == nil || !plug.available do return false
	if plug.embed_proc != nil {
		return plug.embed_proc(plug.user_data, text, out_vec)
	}
	if plug.has_gpu && plug.gpu != nil && plug.crystal != nil && plug.bpe != nil {
		toks := bj.bpe_encode(plug.bpe, text, &plug.bpe_scratch, bj.MAX_SEQ_LEN, true)
		seqs := [1][]i32{toks}
		return bj.gpu_embed_tokens(plug.gpu, plug.crystal, seqs[:], int(plug.dimension), out_vec)
	}
	if plug.has_cpu && plug.cpu != nil && plug.crystal != nil && plug.bpe != nil {
		toks := bj.bpe_encode(plug.bpe, text, &plug.bpe_scratch, bj.MAX_SEQ_LEN, true)
		seqs := [1][]i32{toks}
		return bj.cpu_embed_tokens(plug.cpu, plug.crystal, seqs[:], int(plug.dimension), out_vec)
	}
	return false
}

@(private)
run_numerical_inprocess :: proc(
	engine:        ^Recall_Engine,
	dom:           ^Domain_Recall_State,
	actor:         om.Request_Actor,
	plug:          ^Numerical_Plug_Provider,
	req:           Recall_Request,
	prep:          Prepared_Query,
	actor_acl_u64: u64,
	max_per:       int,
	ws:            ^Recall_Workspace,
	ws_alloc:      mem.Allocator,
) -> int {
	q_vec := make([]f32, bq.DIMENSION, ws_alloc)
	q_text := prep.original_query if len(prep.original_query) > 0 else join_expanded_query(prep, ws_alloc)
	if !embed_query_inprocess(plug, q_text, q_vec) do return 0

	snap, ok_s := bq.cow_acquire(&dom.num_dir, 0)
	if !ok_s do return 0
	defer bq.cow_release(&dom.num_dir, snap)

	view := snap.root.view
	if view.row_count == 0 do return 0

	shortlist := max(10, min(bq.TOP_CANDIDATES, req.budgets.shortlist_depth))
	opts := bq.Search_Options{
		query_acl     = actor_acl_u64 if actor_acl_u64 != 0 else ACL_BIT_SHARED,
		result_k      = min(bq.RERANK_RESULTS, max_per),
		bq1_shortlist = shortlist,
	}
	_, ok_c := bq.search_coarse_top64(view, q_vec, opts, &dom.num_scratch)
	if !ok_c || dom.num_scratch.heap_len == 0 do return 0

	// Exact cosine rerank over top shortlist from view.exact_rows (supports up to 64 without capping at 10!)
	Exact_Item :: struct {
		sym_id: u64,
		score:  f32,
	}
	q_norm_sq: f64 = 0.0
	for d in 0 ..< bq.DIMENSION do q_norm_sq += f64(q_vec[d]) * f64(q_vec[d])
	inv_qn := 1.0 / math.sqrt(q_norm_sq) if q_norm_sq > 0 else 1.0

	exact_list := make([dynamic]Exact_Item, 0, dom.num_scratch.heap_len, ws_alloc)
	for i in 0 ..< dom.num_scratch.heap_len {
		row_id := dom.num_scratch.heap[i].row_id
		sym_id := dom.num_scratch.heap[i].symbol_id
		sc: f32 = f32(dom.num_scratch.heap[i].score)
		if int(row_id) < len(view.exact_norms) && int(row_id + 1) * bq.DIMENSION <= len(view.exact_rows) {
			row := view.exact_rows[int(row_id) * bq.DIMENSION : int(row_id + 1) * bq.DIMENSION]
			dot: f64 = 0.0
			for d in 0 ..< bq.DIMENSION do dot += f64(q_vec[d]) * f64(row[d])
			en := f64(view.exact_norms[row_id])
			if en > 0 do sc = f32(dot * inv_qn / en)
		}
		append(&exact_list, Exact_Item{sym_id = sym_id, score = sc})
	}
	slice.sort_by(exact_list[:], proc(a, b: Exact_Item) -> bool {
		if a.score != b.score do return a.score > b.score
		return a.sym_id < b.sym_id
	})

	cnt := 0
	for ei in exact_list {
		if cnt >= max_per do break
		meta_idx, ok_m := dom.sym_to_meta_idx[ei.sym_id]
		if !ok_m || int(meta_idx) >= len(dom.lex_docs) do continue
		m := dom.lex_docs[meta_idx]
		if !bitset_test(ws.acl_bitset[:], m.ext_doc_id) do continue
		// Verify live ACL with orraea-memory before admitting
		rk := om.Record_Key{domain_id = m.domain_id, local_id = m.local_id}
		sr, err := om.read_record(engine.store, actor, om.Record_Ref{key = rk, revision_id = m.revision_id}, ws_alloc)
		if err != .None do continue

		cnt += 1
		cand := stored_record_to_candidate(sr, m.is_current, .Numerical_Plug, f64(ei.score), cnt, nil, ws_alloc)
		cand.resolution = m.resolution
		cand.span = m.span
		cand.has_span = (m.span.end > m.span.start)
		if len(dom.active_num_gen_id) > 0 {
			cand.generation_id = dom.active_num_gen_id
			cand.has_gen_id = true
		}
		append(&ws.candidates, cand)
	}
	return cnt
}

// ── Graph Expansion (orraea-memory relations + In-Process Pharos Delta-CSR++) ─

@(private)
run_graph_expansion :: proc(
	engine:   ^Recall_Engine,
	dom:      ^Domain_Recall_State,
	actor:    om.Request_Actor,
	req:      Recall_Request,
	max_per:  int,
	ws:       ^Recall_Workspace,
	ws_alloc: mem.Allocator,
) -> int {
	seed_n := min(8, len(ws.candidates))
	visited := make(map[string]struct{}, 64, ws_alloc)
	frontier := make([dynamic]om.Record_Ref, 0, seed_n, ws_alloc)
	for i in 0 ..< seed_n {
		c := ws.candidates[i]
		vk := fmt.aprintf("%s::%s::%s", c.key.domain_id, c.key.local_id, c.revision_id, allocator = ws_alloc)
		visited[vk] = {}
		append(&frontier, om.Record_Ref{key = c.key, revision_id = c.revision_id})
	}

	// Optional in-process Pharos Delta-CSR++ traversal (zero subprocesses)
	if dom != nil && dom.has_graph {
		tr := pg.traversal_result_init()
		defer pg.traversal_result_destroy(&tr)
		for i in 0 ..< seed_n {
			pg.pharos_call_graph(&dom.graph, &dom.graph_scratch, &tr, ws.candidates[i].key.local_id, .Both, u32(req.budgets.max_graph_hops), u32(max_per))
		}
	}

	g_cnt := 0
	for _ in 0 ..< req.budgets.max_graph_hops {
		if len(frontier) == 0 || g_cnt >= max_per do break
		next_f := make([dynamic]om.Record_Ref, 0, 16, ws_alloc)
		for seed in frontier {
			fwd, _ := om.relations_from_record(engine.store, actor, seed, ws_alloc)
			rev, _ := om.relations_to_record(engine.store, actor, seed, ws_alloc)

			process_edge :: proc(
				engine:   ^Recall_Engine,
				actor:    om.Request_Actor,
				req:      Recall_Request,
				nb_ref:   om.Record_Ref,
				rel_lbl:  string,
				max_per:  int,
				visited:  ^map[string]struct{},
				next_f:   ^[dynamic]om.Record_Ref,
				ws:       ^Recall_Workspace,
				g_cnt:    ^int,
				ws_alloc: mem.Allocator,
			) {
				if g_cnt^ >= max_per do return
				vk := fmt.aprintf("%s::%s::%s", nb_ref.key.domain_id, nb_ref.key.local_id, nb_ref.revision_id, allocator = ws_alloc)
				if _, seen := visited^[vk]; seen do return
				visited^[vk] = {}

				sr, rerr := om.read_record(engine.store, actor, nb_ref, ws_alloc)
				if rerr != .None do return
				hrev, ok_h := om.resource_head_rev(engine.store, nb_ref.key, ws_alloc)
				is_c := ok_h && hrev == sr.revision_id
				if req.access_policy == .Current_Only && (!is_c || sr.envelope.lifecycle == .Withdrawn) do return
				if len(req.families) > 0 {
					f_ok := false
					for rf in req.families do if sr.envelope.family_data.family == rf do f_ok = true
					if !f_ok do return
				}
				g_cnt^ += 1
				rels := [1]string{rel_lbl}
				cand := stored_record_to_candidate(sr, is_c, .Registered_Graph, 0.5 / f64(g_cnt^), g_cnt^, rels[:], ws_alloc)
				append(&ws.candidates, cand)
				append(next_f, nb_ref)
			}

			for e in fwd {
				lbl := fmt.aprintf("%s:%s->%s", e.relation_kind, e.from.key.local_id, e.to.key.local_id, allocator = ws_alloc)
				process_edge(engine, actor, req, e.to, lbl, max_per, &visited, &next_f, ws, &g_cnt, ws_alloc)
			}
			for e in rev {
				lbl := fmt.aprintf("%s:%s->%s", e.relation_kind, e.from.key.local_id, e.to.key.local_id, allocator = ws_alloc)
				process_edge(engine, actor, req, e.from, lbl, max_per, &visited, &next_f, ws, &g_cnt, ws_alloc)
			}
		}
		frontier = next_f
	}
	return g_cnt
}

package orraea_recall

import "core:c"
import "core:crypto/sha2"
import "core:encoding/hex"
import "core:fmt"
import "core:mem"
import "core:strings"
import "core:time"
import kv "../../kitsune-vault/src"
import om "../../orraea-memory/src"
import bj "../../bionic-jina/src"
import bq "../../bionic-quant/src"
import pg "../../pharos-graph/src"
import pe "../../pharos-eyes/src"
import cn "../../crystallis-ner/src"

recommended_recall_memory_config :: proc(store_root: string) -> om.Memory_Config {
	cfg := om.DEFAULT_MEMORY_CONFIG(store_root)
	cfg.inline_threshold_bytes = 512 // Small metadata/claims inline; real docs/capsules stream to BC0
	return cfg
}

// ── Engine Lifecycle ─────────────────────────────────────────────────────────

recall_engine_init :: proc(
	store:     ^om.Memory_Store,
	policy:    Compatibility_Policy = {},
	allocator: mem.Allocator = context.allocator,
) -> ^Recall_Engine {
	eng := new(Recall_Engine, allocator)
	eff_pol := policy if policy.require_same_dimension || policy.allow_cross_backend_read else compatibility_policy_strict()
	eng^ = Recall_Engine{
		store     = store,
		registry  = backend_registry_default(allocator),
		policy    = eff_pol,
		domains   = make(map[string]^Domain_Recall_State, 8, allocator),
		allocator = allocator,
	}
	return eng
}

recall_engine_destroy :: proc(eng: ^Recall_Engine) {
	if eng == nil do return
	alloc := eng.allocator
	for _, dom in eng.domains {
		domain_state_destroy(dom)
	}
	delete(eng.domains)
	backend_registry_destroy(&eng.registry)
	compatibility_policy_destroy(&eng.policy, alloc)
	if eng.plug != nil {
		if eng.plug.bpe != nil do bj.bpe_scratch_destroy(&eng.plug.bpe_scratch)
	}
	if eng.has_ner_gpu || eng.has_ner_cpu {
		cn.scratch_destroy(&eng.ner_scratch, alloc)
	}
	free(eng, alloc)
}

@(private)
domain_state_destroy :: proc(dom: ^Domain_Recall_State) {
	if dom == nil do return
	alloc := dom.allocator
	delete(dom.domain_id, alloc)
	identity_cache_destroy(&dom.identity_cache, alloc)
	for k in dom.owner_acl_slots do delete(k, alloc)
	delete(dom.owner_acl_slots)

	for &m in dom.lex_docs {
		delete(m.phys_rev_key, alloc)
		delete(m.domain_id, alloc)
		delete(m.local_id, alloc)
		delete(m.revision_id, alloc)
		delete(m.content_sha256, alloc)
		delete(m.owner_principal_id, alloc)
		if m.has_branch_id do delete(m.branch_id, alloc)
		if m.has_holder_id do delete(m.holder_id, alloc)
		delete(m.title, alloc)
		delete(m.contextual_keys, alloc)
		if m.has_speaker do delete(m.speaker_or_author, alloc)
	}
	delete(dom.lex_docs)
	for k, &arr in dom.phys_to_lex_ids {
		delete(k, alloc)
		delete(arr)
	}
	delete(dom.phys_to_lex_ids)

	if dom.syve_adapter_owned != nil {
		if dom.syve_adapter_is_forge {
			syve_forge_adapter_destroy((^Syve_Forge_Adapter)(dom.syve_adapter_owned))
		} else {
			syve_weave_adapter_destroy((^Syve_Weave_Adapter)(dom.syve_adapter_owned))
		}
	}
	delete(dom.lex_profile, alloc)
	delete(dom.active_lex_gen_id, alloc)

	if dom.has_num_dir {
		_ = bq.cow_directory_destroy(&dom.num_dir)
	}
	for k in dom.phys_to_file_id do delete(k, alloc)
	delete(dom.phys_to_file_id)
	delete(dom.sym_to_meta_idx)
	delete(dom.active_num_gen_id, alloc)
	delete(dom.active_num_space_id, alloc)
	delete(dom.active_num_producer, alloc)

	if dom.has_graph {
		pg.graph_destroy(&dom.graph)
		pg.traversal_scratch_destroy(&dom.graph_scratch)
	}
	if dom.has_eyes_gen {
		pe.generation_destroy(&dom.eyes_gen)
		pe.registry_destroy(&dom.eyes_reg)
		pe.eyes_scratch_destroy(&dom.eyes_scratch)
	}

	free(dom, alloc)
}

ensure_domain_state :: proc(eng: ^Recall_Engine, domain_id: string) -> ^Domain_Recall_State {
	if dom, ok := eng.domains[domain_id]; ok {
		return dom
	}
	alloc := eng.allocator
	dom := new(Domain_Recall_State, alloc)
	use_forge := eng.registry.default_lexical_profile != "syve-weave-a020"
	lex_ctx: rawptr
	lex_vt: Lexical_Organ_VTable
	if use_forge {
		ad := syve_forge_adapter_create("syve-forge-init", 0, alloc)
		lex_ctx = ad
		lex_vt = syve_forge_adapter_vtable()
	} else {
		ad := syve_weave_adapter_create("syve-weave-init", alloc)
		lex_ctx = ad
		lex_vt = syve_weave_adapter_vtable()
	}
	dom^ = Domain_Recall_State{
		domain_id             = strings.clone(domain_id, alloc),
		owner_acl_slots       = make(map[string]u8, 32, alloc),
		next_owner_slot       = ACL_PRIV_SLOT_MIN,
		lex_docs              = make([dynamic]Indexed_Entry_Meta, 0, 256, alloc),
		phys_to_lex_ids       = make(map[string][dynamic]u32, 128, alloc),
		next_ext_doc_id       = 1,
		lex_ctx               = lex_ctx,
		lex_vtable            = lex_vt,
		lex_profile           = strings.clone("syve-forge-syvf02" if use_forge else "syve-weave-a020", alloc),
		syve_adapter_owned    = lex_ctx,
		syve_adapter_is_forge = use_forge,
		phys_to_file_id       = make(map[string]u32, 128, alloc),
		next_file_id          = 1,
		sym_to_meta_idx       = make(map[u64]u32, 256, alloc),
		allocator             = alloc,
	}
	eng.domains[dom.domain_id] = dom
	return dom
}

// Select "syve-forge-syvf02" (default) or "syve-weave-a020" (fallback) for a domain.
set_domain_lexical_profile :: proc(eng: ^Recall_Engine, domain_id: string, profile: string) -> bool {
	if eng == nil do return false
	if profile != "syve-forge-syvf02" && profile != "syve-weave-a020" do return false
	dom := ensure_domain_state(eng, domain_id)
	delete(dom.lex_profile, dom.allocator)
	dom.lex_profile = strings.clone(profile, dom.allocator)
	return true
}

// Swap pluggable Lexical_Organ socket cleanly without touching execute_recall!
set_domain_lexical_organ :: proc(
	eng:       ^Recall_Engine,
	domain_id: string,
	ctx:       rawptr,
	vtable:    Lexical_Organ_VTable,
) {
	dom := ensure_domain_state(eng, domain_id)
	dom.lex_ctx = ctx
	dom.lex_vtable = vtable
	dom.has_custom_lex = true
}

// ── Vector Cache Key & Hex Helpers ───────────────────────────────────────────

@(private)
sha256_hex_bytes :: proc(data: []u8, alloc: mem.Allocator) -> string {
	dig: [32]u8
	cctx: sha2.Context_256
	sha2.init_256(&cctx)
	if len(data) > 0 do sha2.update(&cctx, data)
	sha2.final(&cctx, dig[:])
	return strings.clone(string(hex.encode(dig[:], context.temp_allocator)), alloc)
}

vector_cache_key :: proc(space_id_hex: string, config_sha256: string, dimension: u32, text: string, alloc := context.allocator) -> string {
	cctx: sha2.Context_256
	sha2.init_256(&cctx)
	sha2.update(&cctx, transmute([]u8)space_id_hex)
	sha2.update(&cctx, []u8{0})
	sha2.update(&cctx, transmute([]u8)config_sha256)
	sha2.update(&cctx, []u8{0})
	dim_b := [4]u8{u8(dimension), u8(dimension >> 8), u8(dimension >> 16), u8(dimension >> 24)}
	sha2.update(&cctx, dim_b[:])
	sha2.update(&cctx, []u8{0})
	if len(text) > 0 do sha2.update(&cctx, transmute([]u8)text)
	dig: [32]u8
	sha2.final(&cctx, dig[:])
	return strings.clone(string(hex.encode(dig[:], context.temp_allocator)), alloc)
}

parse_space_id_bytes :: proc(hex_str: string) -> bq.Space_ID {
	sid: bq.Space_ID
	cctx: sha2.Context_256
	sha2.init_256(&cctx)
	sha2.update(&cctx, transmute([]u8)hex_str)
	sha2.final(&cctx, sid[:])
	return sid
}

// ── Representation Generation Status Helpers ─────────────────────────────────

mark_representation_status :: proc(
	store:     ^om.Memory_Store,
	actor:     om.Request_Actor,
	domain_id: string,
	gen_id:    string,
	status:    om.Representation_Status,
) -> Recall_Error {
	_ = actor
	if store == nil || store.db == nil do return .Invalid_Request
	st_str := "active"
	switch status {
	case .Active:  st_str = "active"
	case .Stale:   st_str = "stale"
	case .Retired: st_str = "retired"
	case .Failed:  st_str = "failed"
	}
	stmt: ^kv.SQLite3_Stmt
	if kv.sqlite3_prepare_v2(store.db, "UPDATE representation_generation SET status=?1 WHERE generation_id=?2 AND domain_id=?3;", -1, &stmt, nil) != kv.SQLITE_OK {
		return .Memory_Failure
	}
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, st_str)
	kv.bc1_bind_text(stmt, 2, gen_id)
	kv.bc1_bind_text(stmt, 3, domain_id)
	if kv.sqlite3_step(stmt) != kv.SQLITE_DONE do return .Memory_Failure
	return .None
}

// ── Full Domain Indexing + Watermark-Driven Incremental Delta Sync ─────────────

@(private)
extract_context_prefix_and_meta :: proc(
	sr:     om.Stored_Record,
	rels:   []om.Stored_Memory_Relation,
	alloc:  mem.Allocator,
) -> (ctx_keys: string, speaker: string, has_spk: bool, holder: string, has_hold: bool, is_world_truth: bool, disc_ord: u64, has_disc: bool, tmin: i64, has_tmin: bool, tmax: i64, has_tmax: bool) {
	sb := strings.builder_make(alloc)
	write_part :: proc(sb: ^strings.Builder, s: string) {
		if len(s) == 0 do return
		if strings.builder_len(sb^) > 0 do strings.write_string(sb, " | ")
		strings.write_string(sb, s)
	}
	write_part(&sb, sr.envelope.title)
	write_part(&sb, sr.key.local_id)
	write_part(&sb, om.family_str(sr.envelope.family_data.family))

	fd := sr.envelope.family_data
	write_part(&sb, fd.project_id)
	write_part(&sb, fd.campaign_id)
	write_part(&sb, fd.session_id)
	write_part(&sb, fd.author_id)
	write_part(&sb, fd.actor)
	if sr.envelope.has_branch_id do write_part(&sb, sr.envelope.branch_id)
	for al in fd.aliases do write_part(&sb, al)
	write_part(&sb, fd.canonical_label)
	for rl in rels {
		write_part(&sb, rl.relation_kind)
		write_part(&sb, rl.to.key.local_id)
	}

	if len(fd.author_id) > 0 {
		speaker = fd.author_id
		has_spk = true
	} else if len(fd.actor) > 0 {
		speaker = fd.actor
		has_spk = true
	}
	if fd.has_holder {
		holder = fd.holder
		has_hold = true
	}
	if sr.envelope.family_data.kind_label == "world_truth" || fd.epistemic_layer == "world_truth" || fd.layer == "world_truth" {
		is_world_truth = true
	}
	if fd.has_disclosure_ord {
		disc_ord = fd.disclosure_ordinal
		has_disc = true
	}
	for tc in sr.temporal_coordinates {
		if tc.axis == .Disclosure && tc.has_disclosure_ord {
			disc_ord = tc.disclosure_ordinal
			has_disc = true
		}
		if tc.has_lower_bound && (!has_tmin || tc.lower_bound < tmin) {
			tmin = tc.lower_bound; has_tmin = true
		}
		if tc.has_upper_bound && (!has_tmax || tc.upper_bound > tmax) {
			tmax = tc.upper_bound; has_tmax = true
		}
	}
	ctx_keys = strings.to_string(sb)
	return
}

@(private)
embed_batch_for_dir :: proc(
	plug:     ^Numerical_Plug_Provider,
	dom:      ^Domain_Recall_State,
	file_id:  u32,
	sym_ids:  []u64,
	acls:     []u64,
	texts:    []string,
) -> bool {
	if plug == nil || !plug.available || len(texts) == 0 do return false
	if plug.has_gpu && plug.gpu != nil && plug.crystal != nil && plug.bpe != nil && plug.embed_proc == nil {
		_, ok := bj.jina_embed_into_bionic_quant(plug.gpu, plug.crystal, plug.bpe, &plug.bpe_scratch, &dom.num_dir, file_id, sym_ids, acls, texts, nil, true)
		return ok
	}
	rows := make([]bq.Directory_Row_Input, len(texts), context.temp_allocator)
	vecs := make([]f32, len(texts) * bq.DIMENSION, context.temp_allocator)
	for i in 0 ..< len(texts) {
		v := vecs[i * bq.DIMENSION : (i + 1) * bq.DIMENSION]
		if !embed_query_inprocess(plug, texts[i], v) do return false
		rows[i] = bq.Directory_Row_Input{
			symbol_id = sym_ids[i],
			acl_mask  = acls[i],
			vector    = v,
		}
	}
	_, ok := bq.cow_upsert_file(&dom.num_dir, file_id, rows, true)
	return ok
}

// Slice one record (root + "\n\n" paragraphs >= 24 B) and return upserts + numerical candidates
@(private)
slice_record_entries :: proc(
	eng:       ^Recall_Engine,
	dom:       ^Domain_Recall_State,
	actor:     om.Request_Actor,
	sr:        om.Stored_Record,
	is_cur:    bool,
	alloc:     mem.Allocator,
	upserts:   ^[dynamic]Lexical_Doc_Input,
	num_syms:  ^[dynamic]u64,
	num_acls:  ^[dynamic]u64,
	num_txts:  ^[dynamic]string,
	num_metas: ^[dynamic]u32,
) {
	rels, _ := om.relations_from_record(eng.store, actor, om.Record_Ref{key = sr.key, revision_id = sr.revision_id}, alloc)
	defer om.stored_relations_destroy(rels, alloc)

	ctx_keys, spk, has_spk, holder, has_hold, is_wt, disc_ord, has_disc, tmin, has_tmin, tmax, has_tmax :=
		extract_context_prefix_and_meta(sr, rels, alloc)

	// Optional in-process crystallis-ner enrichment (zero named pipes)
	if eng.has_ner_gpu && eng.ner_gpu != nil && len(sr.payload) > 0 && sr.format_id == "text/utf-8" {
		labels := [2]string{"person", "organization"}
		ments, ok_n := cn.gpu_extract(eng.ner_gpu, string(sr.payload), labels[:], &eng.ner_scratch, 0.55)
		if ok_n && len(ments) > 0 {
			sb := strings.builder_make(alloc)
			strings.write_string(&sb, ctx_keys)
			for mn in ments {
				strings.write_string(&sb, " | ")
				strings.write_string(&sb, mn.text)
			}
			delete(ctx_keys, alloc)
			ctx_keys = strings.to_string(sb)
		}
	}

	acl_u64 := compute_doc_acl_u64(dom, sr.envelope.access_tier, sr.envelope.owner_principal_id)
	phys := fmt.aprintf("%s::%s", sr.key.domain_id, sr.key.local_id, allocator = alloc)
	defer delete(phys, alloc)
	phys_rev := fmt.aprintf("%s::%s::%s", sr.key.domain_id, sr.key.local_id, sr.revision_id, allocator = alloc)

	root_body := string(sr.payload) if sr.format_id == "text/utf-8" else ""

	add_entry :: proc(
		dom:      ^Domain_Recall_State,
		phys:     string,
		phys_rev: string,
		sr:       om.Stored_Record,
		is_cur:   bool,
		res:      Resolution_Kind,
		sp:       Byte_Span,
		ctx_k:    string,
		body:     string,
		spk:      string,
		has_spk:  bool,
		holder:   string,
		has_hold: bool,
		is_wt:    bool,
		disc_ord: u64,
		has_disc: bool,
		tmin:     i64,
		has_tmin: bool,
		tmax:     i64,
		has_tmax: bool,
		acl_u64:  u64,
		upserts:  ^[dynamic]Lexical_Doc_Input,
		dom_alloc: mem.Allocator,
	) -> u32 {
		ext_id := dom.next_ext_doc_id
		dom.next_ext_doc_id += 1
		csha := sha256_hex_bytes(transmute([]u8)body, dom_alloc)
		meta := Indexed_Entry_Meta{
			ext_doc_id         = ext_id,
			phys_rev_key       = strings.clone(phys_rev, dom_alloc),
			domain_id          = strings.clone(sr.key.domain_id, dom_alloc),
			local_id           = strings.clone(sr.key.local_id, dom_alloc),
			revision_id        = strings.clone(sr.revision_id, dom_alloc),
			content_sha256     = csha,
			is_current         = is_cur,
			family             = sr.envelope.family_data.family,
			lifecycle          = sr.envelope.lifecycle,
			access_tier        = sr.envelope.access_tier,
			owner_principal_id = strings.clone(sr.envelope.owner_principal_id, dom_alloc),
			branch_id          = clone_optional_str(sr.envelope.has_branch_id, sr.envelope.branch_id, dom_alloc),
			has_branch_id      = sr.envelope.has_branch_id,
			holder_id          = clone_optional_str(has_hold, holder, dom_alloc),
			has_holder_id      = has_hold,
			is_world_truth     = is_wt,
			disclosure_ordinal = disc_ord,
			has_disclosure_ord = has_disc,
			temporal_min       = tmin,
			has_temporal_min   = has_tmin,
			temporal_max       = tmax,
			has_temporal_max   = has_tmax,
			resolution         = res,
			span               = sp,
			title              = strings.clone(sr.envelope.title, dom_alloc),
			contextual_keys    = strings.clone(ctx_k, dom_alloc),
			speaker_or_author  = clone_optional_str(has_spk, spk, dom_alloc),
			has_speaker        = has_spk,
			acl_u64            = acl_u64,
		}
		meta_idx := u32(len(dom.lex_docs))
		append(&dom.lex_docs, meta)

		if arr, ok_a := &dom.phys_to_lex_ids[phys]; ok_a {
			append(arr, ext_id)
		} else {
			na := make([dynamic]u32, 0, 4, dom_alloc)
			append(&na, ext_id)
			dom.phys_to_lex_ids[strings.clone(phys, dom_alloc)] = na
		}

		append(upserts, Lexical_Doc_Input{
			ext_doc_id         = ext_id,
			key                = om.Record_Key{domain_id = meta.domain_id, local_id = meta.local_id},
			revision_id        = meta.revision_id,
			is_current         = is_cur,
			family             = meta.family,
			lifecycle          = meta.lifecycle,
			access_tier        = meta.access_tier,
			owner_principal_id = meta.owner_principal_id,
			branch_id          = meta.branch_id,
			has_branch_id      = meta.has_branch_id,
			holder_id          = meta.holder_id,
			has_holder_id      = meta.has_holder_id,
			is_world_truth     = is_wt,
			disclosure_ordinal = disc_ord,
			has_disclosure_ord = has_disc,
			temporal_min       = tmin,
			has_temporal_min   = has_tmin,
			temporal_max       = tmax,
			has_temporal_max   = has_tmax,
			resolution         = res,
			span               = sp,
			title              = meta.title,
			sig_heading        = "",
			contextual_keys    = meta.contextual_keys,
			body_text          = body,
			speaker_or_author  = meta.speaker_or_author,
			has_speaker        = meta.has_speaker,
			acl_u64            = acl_u64,
		})
		return meta_idx
	}

	root_meta_idx := add_entry(
		dom, phys, phys_rev, sr, is_cur,
		default_resolution_for_family(sr.envelope.family_data.family),
		Byte_Span{start = 0, end = u64(len(sr.payload))},
		ctx_keys, root_body, spk, has_spk, holder, has_hold, is_wt, disc_ord, has_disc, tmin, has_tmin, tmax, has_tmax, acl_u64,
		upserts, dom.allocator,
	)

	// Root numerical entry if current non-empty content and not Governance/Custodial
	if is_cur && sr.envelope.lifecycle != .Withdrawn && len(strings.trim_space(root_body)) > 0 &&
		sr.envelope.family_data.family != .Governance && sr.envelope.family_data.family != .Custodial {
		ext_id := dom.lex_docs[root_meta_idx].ext_doc_id
		append(num_syms, u64(ext_id))
		append(num_acls, acl_u64)
		append(num_txts, fmt.aprintf("%s\n%s", ctx_keys, root_body, allocator = alloc))
		append(num_metas, root_meta_idx)
	}

	// Paragraph slicing for multi-paragraph UTF-8 docs
	if sr.format_id == "text/utf-8" && len(root_body) > 0 {
		pos := 0
		for pos < len(root_body) {
			sep := strings.index(root_body[pos:], "\n\n")
			p_end := len(root_body) if sep < 0 else pos + sep
			para := strings.trim_space(root_body[pos:p_end])
			if len(para) >= 24 && len(root_body) > len(para) + 2 {
				add_entry(
					dom, phys, phys_rev, sr, is_cur,
					.Paragraph_Message,
					Byte_Span{start = u64(pos), end = u64(p_end)},
					ctx_keys, para, spk, has_spk, holder, has_hold, is_wt, disc_ord, has_disc, tmin, has_tmin, tmax, has_tmax, acl_u64,
					upserts, dom.allocator,
				)
			}
			if sep < 0 do break
			pos = p_end + 2
		}
	}

	delete(ctx_keys, alloc)
	delete(phys_rev, alloc)
}

build_domain_representations :: proc(
	eng:        ^Recall_Engine,
	actor:      om.Request_Actor,
	domain_id:  string,
	gen_suffix: string = "g1",
) -> Recall_Error {
	if eng == nil || eng.store == nil do return .Invalid_Request
	_, acl_err := check_live_domain_read(eng.store, actor, domain_id, context.temp_allocator)
	if acl_err != .None do return acl_err

	eng.full_rebuild_runs += 1
	dom := ensure_domain_state(eng, domain_id)

	// Reset domain lexical & numerical structures cleanly while preserving custom vtable if set
	if !dom.has_custom_lex {
		if dom.syve_adapter_owned != nil {
			if dom.syve_adapter_is_forge {
				syve_forge_adapter_destroy((^Syve_Forge_Adapter)(dom.syve_adapter_owned))
			} else {
				syve_weave_adapter_destroy((^Syve_Weave_Adapter)(dom.syve_adapter_owned))
			}
		}
		use_forge := dom.lex_profile != "syve-weave-a020"
		if use_forge {
			ad := syve_forge_adapter_create(fmt.tprintf("lex:%s:%s", domain_id, gen_suffix), 0, dom.allocator)
			dom.syve_adapter_owned = ad
			dom.syve_adapter_is_forge = true
			dom.lex_ctx = ad
			dom.lex_vtable = syve_forge_adapter_vtable()
		} else {
			ad := syve_weave_adapter_create(fmt.tprintf("lex:%s:%s", domain_id, gen_suffix), dom.allocator)
			dom.syve_adapter_owned = ad
			dom.syve_adapter_is_forge = false
			dom.lex_ctx = ad
			dom.lex_vtable = syve_weave_adapter_vtable()
		}
	}

	for &m in dom.lex_docs {
		delete(m.phys_rev_key, dom.allocator); delete(m.domain_id, dom.allocator); delete(m.local_id, dom.allocator)
		delete(m.revision_id, dom.allocator); delete(m.content_sha256, dom.allocator); delete(m.owner_principal_id, dom.allocator)
		if m.has_branch_id do delete(m.branch_id, dom.allocator)
		if m.has_holder_id do delete(m.holder_id, dom.allocator)
		delete(m.title, dom.allocator); delete(m.contextual_keys, dom.allocator)
		if m.has_speaker do delete(m.speaker_or_author, dom.allocator)
	}
	clear(&dom.lex_docs)
	for k, &arr in dom.phys_to_lex_ids {
		delete(k, dom.allocator)
		delete(arr)
	}
	clear(&dom.phys_to_lex_ids)
	dom.next_ext_doc_id = 1
	clear(&dom.sym_to_meta_idx)

	if eng.plug != nil && eng.plug.available {
		if dom.has_num_dir do _ = bq.cow_directory_destroy(&dom.num_dir)
		dom.num_dir = bq.cow_directory_init(parse_space_id_bytes(eng.plug.space_id_hex), true, bq.AUTO_COMPACT_DEAD_PERCENT, dom.allocator)
		dom.has_num_dir = true
	}

	// List visible records in batches via pagination (supports > 10k cleanly)
	upserts := make([dynamic]Lexical_Doc_Input, 0, 256, context.temp_allocator)
	num_syms := make([dynamic]u64, 0, 128, context.temp_allocator)
	num_acls := make([dynamic]u64, 0, 128, context.temp_allocator)
	num_txts := make([dynamic]string, 0, 128, context.temp_allocator)
	num_metas := make([dynamic]u32, 0, 128, context.temp_allocator)
	defer {
		for nt in num_txts do delete(nt, context.temp_allocator)
		delete(upserts); delete(num_syms); delete(num_acls); delete(num_txts); delete(num_metas)
	}

	has_after := false
	after_id := ""
	total_sources := 0
	for {
		sums, lerr := om.list_records_after(eng.store, actor, domain_id, false, .Source, false, "", has_after, after_id, 2000, context.temp_allocator)
		if lerr != .None do return map_mem_error(lerr)
		if len(sums) == 0 do break
		total_sources += len(sums)
		for sum in sums {
			hrev, ok_h := om.resource_head_rev(eng.store, sum.key, context.temp_allocator)
			revs, herr := om.record_history(eng.store, actor, sum.key, context.temp_allocator)
			if herr != .None do continue
			defer om.str_slice_destroy(revs, context.temp_allocator)

			for rv in revs {
				sr, rerr := om.read_record(eng.store, actor, om.Record_Ref{key = sum.key, revision_id = rv}, context.temp_allocator)
				if rerr != .None do continue
				defer om.stored_record_destroy(&sr, context.temp_allocator)
				is_c := ok_h && hrev == rv
				slice_record_entries(eng, dom, actor, sr, is_c, context.temp_allocator, &upserts, &num_syms, &num_acls, &num_txts, &num_metas)
			}
			after_id = sum.key.local_id
			has_after = true
		}
		cnt_sums := len(sums)
		om.record_summaries_destroy(sums, context.temp_allocator)
		if cnt_sums < 2000 do break
	}

	if dom.lex_vtable.apply_delta != nil {
		if err := dom.lex_vtable.apply_delta(dom.lex_ctx, upserts[:], nil); err != .None {
			return err
		}
	}

	lex_gid := fmt.aprintf("lex:%s:%s", domain_id, gen_suffix, allocator = dom.allocator)
	delete(dom.active_lex_gen_id, dom.allocator)
	dom.active_lex_gen_id = lex_gid
	if !dom.has_custom_lex && dom.syve_adapter_owned != nil {
		if dom.syve_adapter_is_forge {
			syve_forge_adapter_set_generation((^Syve_Forge_Adapter)(dom.syve_adapter_owned), lex_gid)
		} else {
			syve_adapter_set_generation((^Syve_Weave_Adapter)(dom.syve_adapter_owned), lex_gid)
		}
	}

	cid := fmt.aprintf("c-lex-%s-%s", domain_id, gen_suffix, allocator = context.temp_allocator)
	prod_id := "orraea-recall/syve-forge-syvf02-v1" if dom.syve_adapter_is_forge else "orraea-recall/syve-weave-v1"
	cfg_dig := "syve-forge-syvf02-r2-e-zfbxq-ridf" if dom.syve_adapter_is_forge else "syve-weave-r2-e-zfbxq-ridf"
	_ = om.representation_register_generation(eng.store, actor, om.Representation_Generation{
		generation_id         = lex_gid,
		domain_id             = domain_id,
		producer_id           = prod_id,
		representation_kind   = .Lexical_Context,
		configuration_digest  = cfg_dig,
		model_identity_json   = "{}",
		status                = .Active,
		source_count          = u64(total_sources),
		entry_count           = u64(len(upserts)),
		created_commit_id     = cid,
		last_verified_unix_ms = u64(time.to_unix_nanoseconds(time.now()) / 1_000_000),
	})

	// Numerical in-process indexing via bionic-jina + bionic-quant Cow_Directory
	if eng.plug != nil && eng.plug.available && len(num_txts) > 0 && !is_rejected_producer(eng.plug.producer_id) {
		ok_emb := embed_batch_for_dir(eng.plug, dom, 1, num_syms[:], num_acls[:], num_txts[:])
		if ok_emb {
			for sym, si in num_syms {
				dom.sym_to_meta_idx[sym] = num_metas[si]
			}
			delete(dom.active_num_gen_id, dom.allocator)
			delete(dom.active_num_space_id, dom.allocator)
			delete(dom.active_num_producer, dom.allocator)
			dom.active_num_gen_id = fmt.aprintf("num:%s:%s", domain_id, gen_suffix, allocator = dom.allocator)
			dom.active_num_space_id = strings.clone(eng.plug.space_id_hex, dom.allocator)
			dom.active_num_producer = strings.clone(eng.plug.producer_id, dom.allocator)
			dom.active_num_dim = eng.plug.dimension

			ncid := fmt.aprintf("c-num-%s-%s", domain_id, gen_suffix, allocator = context.temp_allocator)
			_ = om.representation_register_generation(eng.store, actor, om.Representation_Generation{
				generation_id         = dom.active_num_gen_id,
				domain_id             = domain_id,
				producer_id           = fmt.tprintf("orraea-recall/plug-tq4-v1|%s", eng.plug.producer_id),
				representation_kind   = .Numerical_TQ4,
				configuration_digest  = eng.plug.config_sha256,
				model_identity_json   = "{}",
				status                = .Active,
				source_count          = u64(total_sources),
				entry_count           = u64(len(num_txts)),
				created_commit_id     = ncid,
				last_verified_unix_ms = u64(time.to_unix_nanoseconds(time.now()) / 1_000_000),
			})
		}
	}

	// Update sync watermarks (MAX(rowid) in typed_record for domain) + force Identity_Cache rebuild on next query if needed
	max_rid := query_domain_max_rowid(eng.store.db, domain_id)
	dom.last_synced_rowid = max_rid
	dom.identity_cache.commit_watermark = 0 // Will refresh once on next prepare_query
	return .None
}

@(private)
query_domain_max_rowid :: proc(db: ^kv.SQLite3_DB, domain_id: string) -> i64 {
	stmt: ^kv.SQLite3_Stmt
	if kv.sqlite3_prepare_v2(db, "SELECT IFNULL(MAX(rowid), 0) FROM typed_record WHERE domain_id=?1;", -1, &stmt, nil) != kv.SQLITE_OK {
		return 0
	}
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, domain_id)
	if kv.sqlite3_step(stmt) == kv.SQLITE_ROW {
		return i64(kv.sqlite3_column_int64(stmt, 0))
	}
	return 0
}

// Incremental Watermark Delta Sync (only re-slices/re-embeds mutated resources!)
sync_domain_deltas :: proc(
	eng:       ^Recall_Engine,
	actor:     om.Request_Actor,
	domain_id: string,
) -> (synced_docs: int, err: Recall_Error) {
	if eng == nil || eng.store == nil do return 0, .Invalid_Request
	_, acl_err := check_live_domain_read(eng.store, actor, domain_id, context.temp_allocator)
	if acl_err != .None do return 0, acl_err

	dom := ensure_domain_state(eng, domain_id)
	eng.delta_sync_runs += 1

	// Optionally ensure bionic-quant pending_queue table exists cleanly on BC1 vault
	if eng.store.vault != nil {
		_ = bq.pending_queue_init(eng.store.vault)
	}

	stmt: ^kv.SQLite3_Stmt
	sql: cstring = "SELECT rowid, local_id, family FROM typed_record WHERE domain_id=?1 AND rowid > ?2 ORDER BY rowid ASC;"
	if kv.sqlite3_prepare_v2(eng.store.db, sql, -1, &stmt, nil) != kv.SQLITE_OK {
		return 0, .Memory_Failure
	}
	kv.bc1_bind_text(stmt, 1, domain_id)
	kv.sqlite3_bind_int64(stmt, 2, c.int64_t(dom.last_synced_rowid))

	mutated_lids := make([dynamic]string, 0, 16, context.temp_allocator)
	seen_lid := make(map[string]struct{}, 16, context.temp_allocator)
	new_max_rid := dom.last_synced_rowid
	identity_mutated := false

	for kv.sqlite3_step(stmt) == kv.SQLITE_ROW {
		rid := i64(kv.sqlite3_column_int64(stmt, 0))
		if rid > new_max_rid do new_max_rid = rid
		lid := kv.bc1_col_string(stmt, 1, context.temp_allocator)
		fam_s := kv.bc1_col_string(stmt, 2, context.temp_allocator)
		if fam_s == "identity" do identity_mutated = true
		if _, ok := seen_lid[lid]; !ok {
			seen_lid[lid] = {}
			append(&mutated_lids, lid)
		}
	}
	kv.sqlite3_finalize(stmt)

	if len(mutated_lids) == 0 {
		return 0, .None
	}

	deletes := make([dynamic]u64, 0, 32, context.temp_allocator)
	upserts := make([dynamic]Lexical_Doc_Input, 0, 32, context.temp_allocator)
	num_syms := make([dynamic]u64, 0, 16, context.temp_allocator)
	num_acls := make([dynamic]u64, 0, 16, context.temp_allocator)
	num_txts := make([dynamic]string, 0, 16, context.temp_allocator)
	num_metas := make([dynamic]u32, 0, 16, context.temp_allocator)
	defer {
		for nt in num_txts do delete(nt, context.temp_allocator)
		delete(deletes); delete(upserts); delete(num_syms); delete(num_acls); delete(num_txts); delete(num_metas)
	}

	for lid in mutated_lids {
		phys := fmt.aprintf("%s::%s", domain_id, lid, allocator = context.temp_allocator)
		// Retire old indexed ext_doc_ids for this resource
		if old_ids, ok_old := &dom.phys_to_lex_ids[phys]; ok_old {
			for oid in old_ids^ {
				append(&deletes, u64(oid))
				for &m in dom.lex_docs {
					if m.ext_doc_id == oid {
						m.deleted = true
						break
					}
				}
			}
			clear(old_ids)
		}

		// Re-slice all authorized revisions for this mutated resource
		rk := om.Record_Key{domain_id = domain_id, local_id = lid}
		hrev, ok_h := om.resource_head_rev(eng.store, rk, context.temp_allocator)
		revs, herr := om.record_history(eng.store, actor, rk, context.temp_allocator)
		if herr == .None {
			defer om.str_slice_destroy(revs, context.temp_allocator)
			clear(&num_syms); clear(&num_acls); clear(&num_txts); clear(&num_metas)

			for rv in revs {
				sr, rerr := om.read_record(eng.store, actor, om.Record_Ref{key = rk, revision_id = rv}, context.temp_allocator)
				if rerr != .None do continue
				defer om.stored_record_destroy(&sr, context.temp_allocator)
				is_c := ok_h && hrev == rv
				slice_record_entries(eng, dom, actor, sr, is_c, context.temp_allocator, &upserts, &num_syms, &num_acls, &num_txts, &num_metas)
			}

			// Incremental Cow_Directory update per file_id!
			if eng.plug != nil && eng.plug.available && !is_rejected_producer(eng.plug.producer_id) {
				if !dom.has_num_dir {
					dom.num_dir = bq.cow_directory_init(parse_space_id_bytes(eng.plug.space_id_hex), true, bq.AUTO_COMPACT_DEAD_PERCENT, dom.allocator)
					dom.has_num_dir = true
				}
				fid, has_f := dom.phys_to_file_id[phys]
				if !has_f {
					fid = dom.next_file_id
					dom.next_file_id += 1
					dom.phys_to_file_id[strings.clone(phys, dom.allocator)] = fid
				}
				if len(num_txts) > 0 {
					if embed_batch_for_dir(eng.plug, dom, fid, num_syms[:], num_acls[:], num_txts[:]) {
						for sym, si in num_syms {
							dom.sym_to_meta_idx[sym] = num_metas[si]
						}
					}
				} else if has_f {
					_, _ = bq.cow_delete_file(&dom.num_dir, fid, true)
				}
			}
		}
		synced_docs += 1
	}

	if dom.lex_vtable.apply_delta != nil && (len(upserts) > 0 || len(deletes) > 0) {
		if aerr := dom.lex_vtable.apply_delta(dom.lex_ctx, upserts[:], deletes[:]); aerr != .None {
			return synced_docs, aerr
		}
	}

	dom.last_synced_rowid = new_max_rid
	eng.delta_docs_synced += u64(synced_docs)
	if identity_mutated {
		dom.identity_cache.commit_watermark += 1
		if dom.identity_cache.commit_watermark <= 0 do dom.identity_cache.commit_watermark = 2
	}
	return synced_docs, .None
}

// ── UTF-8 Chapter Chunking & Manuscript Ingestion ────────────────────────────

Chapter_Chunk :: struct {
	ordinal:    int,
	byte_start: int,
	byte_end:   int,
	heading:    string,
	text:       string,
}

chunk_chapter_regions :: proc(
	text:            string,
	max_chunk_chars: int,
	overlap_chars:   int,
	alloc:           mem.Allocator = context.allocator,
) -> []Chapter_Chunk {
	if len(text) == 0 do return nil
	target := max(200, max_chunk_chars)
	overlap := min(max(0, overlap_chars), target / 3)

	Seg :: struct {
		start:      int,
		end:        int,
		is_heading: bool,
		heading:    string,
	}
	segs := make([dynamic]Seg, 0, 16, context.temp_allocator)
	defer delete(segs)

	pos := 0
	active_hdr := ""
	for pos < len(text) {
		sep := strings.index(text[pos:], "\n\n")
		p_end := len(text) if sep < 0 else pos + sep
		sub := strings.trim_space(text[pos:p_end])
		if len(sub) > 0 {
			is_h := sub[0] == '#'
			if is_h {
				nl := strings.index_byte(sub, '\n')
				active_hdr = sub[:nl] if nl >= 0 else sub
			}
			append(&segs, Seg{start = pos, end = p_end, is_heading = is_h, heading = active_hdr})
		}
		if sep < 0 do break
		pos = p_end + 2
	}

	out := make([dynamic]Chapter_Chunk, 0, len(segs), alloc)
	i := 0
	for i < len(segs) {
		cur_start := segs[i].start
		cur_end := segs[i].end
		hdr := segs[i].heading

		if cur_end - cur_start <= target {
			j := i + 1
			for j < len(segs) {
				if segs[j].is_heading do break
				if segs[j].end - cur_start > target do break
				cur_end = segs[j].end
				j += 1
			}
			append(&out, Chapter_Chunk{
				ordinal    = len(out),
				byte_start = cur_start,
				byte_end   = cur_end,
				heading    = strings.clone(hdr, alloc),
				text       = strings.clone(text[cur_start:cur_end], alloc),
			})
			i = j
		} else {
			s := cur_start
			for s < cur_end {
				raw_end := min(cur_end, s + target)
				e := clamp_utf8_floor(text, raw_end)
				if e < cur_end {
					min_ws := s + target / 2
					best_ws := -1
					k := e
					for k > min_ws {
						c := text[k - 1]
						if c == ' ' || c == '\n' || c == '\t' {
							best_ws = k
							break
						}
						k -= 1
					}
					if best_ws > min_ws do e = best_ws
				}
				if e <= s do e = clamp_utf8_ceil(text, min(cur_end, s + 1))
				append(&out, Chapter_Chunk{
					ordinal    = len(out),
					byte_start = s,
					byte_end   = e,
					heading    = strings.clone(hdr, alloc),
					text       = strings.clone(text[s:e], alloc),
				})
				if e >= cur_end do break
				next_s := clamp_utf8_ceil(text, max(s + 1, e - overlap))
				s = next_s
			}
			i += 1
		}
	}
	return out[:]
}

destroy_chapter_chunks :: proc(chunks: []Chapter_Chunk, alloc: mem.Allocator = context.allocator) {
	for &c in chunks {
		delete(c.heading, alloc)
		delete(c.text, alloc)
	}
	delete(chunks, alloc)
}

Chapter_Doc_Spec :: struct {
	local_id:    string,
	title:       string,
	text:        string,
	access_tier: om.Access_Tier,
}

Chapter_Ingest_Spec :: struct {
	domain_id:                          string,
	managed_prefix:                     string,
	retire_missing:                     bool,
	docs:                               []Chapter_Doc_Spec,
	max_chunk_chars:                    int,
	overlap_chars:                      int,
	simulate_plug_failure_before_commit: bool,
}

ingest_chapter_manuscript :: proc(
	eng:   ^Recall_Engine,
	actor: om.Request_Actor,
	spec:  Chapter_Ingest_Spec,
) -> Recall_Error {
	if eng == nil || eng.store == nil do return .Invalid_Request
	if spec.simulate_plug_failure_before_commit {
		_ = om.representation_register_generation(eng.store, actor, om.Representation_Generation{
			generation_id         = fmt.tprintf("num:%s:failed-%d", spec.domain_id, time.to_unix_nanoseconds(time.now())),
			domain_id             = spec.domain_id,
			producer_id           = "orraea-recall/chapter-ingest",
			representation_kind   = .Numerical_TQ4,
			configuration_digest  = "failed",
			model_identity_json   = "{}",
			status                = .Failed,
			has_failure_reason    = true,
			failure_reason        = "simulated plug failure before commit",
			created_commit_id     = fmt.tprintf("c-fail-%d", time.to_unix_nanoseconds(time.now())),
			last_verified_unix_ms = u64(time.to_unix_nanoseconds(time.now()) / 1_000_000),
		})
		return .Plug_Error
	}

	want_ids := make(map[string]struct{}, len(spec.docs), context.temp_allocator)
	for d, idx in spec.docs {
		want_ids[d.local_id] = {}
		rk := om.Record_Key{domain_id = spec.domain_id, local_id = d.local_id}
		hrev, has_h := om.resource_head_rev(eng.store, rk, context.temp_allocator)
		new_rev := fmt.tprintf("%s-r-%d-%d", d.local_id, idx + 1, time.to_unix_nanoseconds(time.now()))
		muts := [1]om.Record_Mutation{om.Record_Mutation{
			key                          = rk,
			revision_id                  = new_rev,
			expected_current_revision_id = hrev if has_h else "",
			has_expected_current         = has_h,
			format_id                    = "text/utf-8",
			schema_id                    = "orraea/chapter/v1",
			payload                      = transmute([]u8)d.text,
			envelope                     = om.Record_Envelope{
				schema_version     = 1,
				lifecycle          = .Proposed,
				access_tier        = d.access_tier,
				owner_principal_id = actor.principal_id,
				title              = d.title,
				family_data        = om.Family_Data{family = .Narrative, kind_label = "chapter"},
			},
		}}
		cid := fmt.tprintf("c-ch-%s-%d", d.local_id, time.to_unix_nanoseconds(time.now()))
		rc, perr := om.publish(eng.store, actor, om.Typed_Change_Set{
			commit_id       = cid,
			idempotency_key = cid,
			records         = muts[:],
		})
		if perr != .None do return map_mem_error(perr)
		om.commit_receipt_destroy(&rc)
	}

	if spec.retire_missing && len(spec.managed_prefix) > 0 {
		sums, lerr := om.list_records(eng.store, actor, spec.domain_id, limit = 2000, allocator = context.temp_allocator)
		if lerr == .None {
			defer om.record_summaries_destroy(sums, context.temp_allocator)
			for sum in sums {
				if !strings.has_prefix(sum.key.local_id, spec.managed_prefix) do continue
				if _, keep := want_ids[sum.key.local_id]; keep do continue
				if sum.lifecycle == .Withdrawn do continue
				wrev := fmt.tprintf("%s-withdrawn-%d", sum.key.local_id, time.to_unix_nanoseconds(time.now()))
				muts := [1]om.Record_Mutation{om.Record_Mutation{
					key                          = sum.key,
					revision_id                  = wrev,
					expected_current_revision_id = sum.revision_id,
					has_expected_current         = true,
					format_id                    = "text/utf-8",
					schema_id                    = "orraea/chapter/v1",
					payload                      = nil,
					envelope                     = om.Record_Envelope{
						schema_version          = 1,
						lifecycle               = .Withdrawn,
						access_tier             = sum.access_tier,
						owner_principal_id      = actor.principal_id,
						title                   = sum.title,
						family_data             = om.Family_Data{family = .Narrative, kind_label = "chapter"},
						authority_rationale     = "chapter removed from manuscript",
						has_authority_rationale = true,
					},
				}}
				cid := fmt.tprintf("c-wd-%s-%d", sum.key.local_id, time.to_unix_nanoseconds(time.now()))
				rc, _ := om.publish(eng.store, actor, om.Typed_Change_Set{
					commit_id       = cid,
					idempotency_key = cid,
					records         = muts[:],
				})
				om.commit_receipt_destroy(&rc)
			}
		}
	}

	return build_domain_representations(eng, actor, spec.domain_id, "manuscript")
}

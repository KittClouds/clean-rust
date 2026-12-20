package foundry_search

import "core:math"
import "core:mem"
import "core:slice"
import "core:strings"
import fc "../../foundry-catalog/src"
import fs "../../foundry-syntax/src"
import cc "../../chrysalis-code/src"
import sf "../../syve-forge/src"
import sw "../../syve-weave/src"
import sy "../../syve/src"
import bq "../../bionic-quant/src"
import pg "../../pharos-graph/src"

CODE_FIELD_WEIGHTS :: [sy.MAX_FIELDS]f32{3.5, 2.5, 1.5, 1.0}

// ── HostTokenRegistry (Pre-Retrieval Fail-Closed ACL) ─────────────────────────

host_token_registry_init :: proc(allocator := context.allocator) -> Host_Token_Registry {
	return Host_Token_Registry{
		principals = make(map[string]Host_Principal, 16, allocator),
		allocator  = allocator,
	}
}

host_token_registry_destroy :: proc(reg: ^Host_Token_Registry) {
	if reg == nil do return
	alloc := reg.allocator
	for k, v in reg.principals {
		delete(k, alloc)
		delete(v.principal_id, alloc)
	}
	delete(reg.principals)
	reg^ = {}
}

host_token_register :: proc(
	reg:          ^Host_Token_Registry,
	token:        string,
	principal_id: string,
	acl_mask:     u64,
	role:         Principal_Role,
) {
	if reg == nil || len(token) == 0 do return
	alloc := reg.allocator
	if old, ok := reg.principals[token]; ok {
		delete(old.principal_id, alloc)
		reg.principals[token] = Host_Principal{
			principal_id = strings.clone(principal_id, alloc),
			acl_mask     = acl_mask,
			role         = role,
			active       = true,
		}
		return
	}
	reg.principals[strings.clone(token, alloc)] = Host_Principal{
		principal_id = strings.clone(principal_id, alloc),
		acl_mask     = acl_mask,
		role         = role,
		active       = true,
	}
}

host_token_revoke :: proc(reg: ^Host_Token_Registry, token: string) {
	if reg == nil do return
	if p, ok := &reg.principals[token]; ok {
		p.active = false
		p.acl_mask = 0
		p.role = .Denied
	}
}

// Authenticates strictly by verified token; any caller-supplied role/ACL metadata is ignored.
host_token_authenticate :: proc(reg: ^Host_Token_Registry, token: string) -> (principal: Host_Principal, ok: bool) {
	if reg == nil || len(token) == 0 do return {}, false
	p, found := reg.principals[token]
	if !found || !p.active || p.role == .Denied || p.acl_mask == 0 {
		return {}, false
	}
	return p, true
}

// ── Deterministic E1 Signature Projection (768-D L2-Normalized) ───────────────

embed_e1_signature :: proc(sig_text: string, out_vec: []f32) {
	if len(out_vec) < bq.DIMENSION do return
	for i in 0..<bq.DIMENSION do out_vec[i] = 0
	if len(sig_text) == 0 {
		out_vec[0] = 1.0
		return
	}
	// Character trigram + token FNV hashing into 768 dims for deterministic E1 unit tests
	for i := 0; i < len(sig_text); i += 1 {
		h: u64 = 14695981039346656037
		end := min(len(sig_text), i + 3)
		for j := i; j < end; j += 1 {
			h = (h ~ u64(sig_text[j])) * 1099511628211
		}
		dim := int(h % u64(bq.DIMENSION))
		sign: f32 = 1.0 if ((h >> 32) & 1) == 0 else -1.0
		out_vec[dim] += sign
	}
	norm_sq: f32 = 0
	for v in out_vec[:bq.DIMENSION] do norm_sq += v * v
	if norm_sq <= 1e-12 {
		out_vec[0] = 1.0
		return
	}
	inv := 1.0 / math.sqrt(norm_sq)
	for &v in out_vec[:bq.DIMENSION] do v *= inv
}

// ── Engine Lifecycle ──────────────────────────────────────────────────────────

foundry_search_init :: proc(
	catalog:   ^fc.Catalog_Store,
	syntax:    ^fs.Syntax_Resolver,
	allocator := context.allocator,
) -> ^Foundry_Search_Engine {
	eng := new(Foundry_Search_Engine, allocator)
	eng.catalog   = catalog
	eng.syntax    = syntax
	eng.graph     = pg.graph_init(1)
	eng.chrysalis = cc.code_art_init()
	sid: bq.Space_ID
	sid[0] = 0xFD
	sid[1] = 0x11
	eng.semantic  = bq.cow_directory_init(sid, true, 20, allocator)
	eng.registry  = host_token_registry_init(allocator)
	eng.sym_meta  = make(map[u64]Foundry_Symbol_Meta, 128, allocator)
	eng.file_docs = make(map[u32]Foundry_File_Doc, 64, allocator)
	eng.allocator = allocator
	return eng
}

foundry_sym_meta_destroy :: proc(m: ^Foundry_Symbol_Meta, alloc: mem.Allocator) {
	delete(m.qualified, alloc)
	delete(m.name, alloc)
	delete(m.sig_text, alloc)
	delete(m.file_path, alloc)
	delete(m.worktree_id, alloc)
	m^ = {}
}

foundry_file_doc_destroy :: proc(d: ^Foundry_File_Doc, alloc: mem.Allocator) {
	delete(d.ident_text, alloc)
	delete(d.sig_text, alloc)
	delete(d.path_text, alloc)
	delete(d.body_text, alloc)
	d^ = {}
}

foundry_search_destroy :: proc(eng: ^Foundry_Search_Engine) {
	if eng == nil do return
	alloc := eng.allocator
	for _, &m in eng.sym_meta {
		foundry_sym_meta_destroy(&m, alloc)
	}
	delete(eng.sym_meta)
	for _, &d in eng.file_docs {
		foundry_file_doc_destroy(&d, alloc)
	}
	delete(eng.file_docs)
	if eng.has_lexical {
		sf.forge_index_destroy(&eng.lexical)
		sw.weave_workspace_destroy(&eng.weave_ws)
	}
	bq.cow_directory_destroy(&eng.semantic)
	cc.code_art_destroy(&eng.chrysalis)
	pg.graph_destroy(&eng.graph)
	host_token_registry_destroy(&eng.registry)
	free(eng, alloc)
}

// ── Incremental Change Journal Consumption (fdr02 -> fdr03 -> 4 Lanes) ────────

@(private)
rebuild_lexical_from_docs :: proc(eng: ^Foundry_Search_Engine) {
	if eng.has_lexical {
		sf.forge_index_destroy(&eng.lexical)
		sw.weave_workspace_destroy(&eng.weave_ws)
		eng.has_lexical = false
	}
	if len(eng.file_docs) == 0 do return
	docs := make([dynamic]sw.Weave_Doc_Input, 0, len(eng.file_docs), context.temp_allocator)
	for _, d in eng.file_docs {
		append(&docs, sw.Weave_Doc_Input{
			ext_doc_id = u32(d.file_id),
			acl_mask   = d.acl_mask,
			fields     = {d.ident_text, d.sig_text, d.path_text, d.body_text},
		})
	}
	fi, _ := sf.forge_build_index(docs[:], CODE_FIELD_WEIGHTS, .O_LXQ_Plus)
	eng.lexical = fi
	eng.weave_ws = sw.weave_workspace_init(u32(len(docs)), 64, true)
	eng.has_lexical = true
}

foundry_index_apply_journal :: proc(
	eng: ^Foundry_Search_Engine,
	cj:  fc.Change_Journal,
) -> (files_processed: int, lex_rebuilt: bool) {
	if eng == nil || eng.catalog == nil || eng.syntax == nil do return 0, false
	if len(cj.entries) == 0 do return 0, false
	alloc := eng.allocator

	need_lex_rebuild := false
	for entry in cj.entries {
		if entry.kind == .Unchanged || entry.kind == .Deleted do continue
		fid_u32 := u32(entry.file_id)
		files_processed += 1
		eng.files_patched_count += 1

		raw_bytes, rok := fc.catalog_read_verified(eng.catalog, entry.vault_rev_id, context.temp_allocator)
		if !rok do continue
		source := string(raw_bytes)

		snap := fs.syntax_extract_file(entry.file_id, entry.rel_path, entry.lang, entry.acl_mask, source)
		lanes := fs.syntax_resolver_upsert_and_patch(eng.syntax, &eng.graph, snap)

		if lanes.ast_equivalent {
			continue
		}

		// Clean old sym_meta for this file
		old_ids := make([dynamic]u64, 0, 8, context.temp_allocator)
		for sid, m in eng.sym_meta {
			if m.file_id == entry.file_id do append(&old_ids, sid)
		}
		for sid in old_ids {
			if m, mok := &eng.sym_meta[sid]; mok {
				foundry_sym_meta_destroy(m, alloc)
				delete_key(&eng.sym_meta, sid)
			}
		}

		// Build updated sym_meta + Chrysalis batch + Semantic E1 batch
		stored_snap := &eng.syntax.snapshots[entry.file_id]
		cc_syms := make([dynamic]cc.Code_Symbol_Input, 0, len(stored_snap.symbols), context.temp_allocator)
		bq_rows := make([dynamic]bq.Directory_Row_Input, 0, len(stored_snap.symbols), context.temp_allocator)
		ident_sb := strings.builder_make(context.temp_allocator)
		sig_sb := strings.builder_make(context.temp_allocator)

		wt_id := ""
		wt_idx := int(entry.worktree_id) - 1
		if wt_idx >= 0 && wt_idx < len(eng.catalog.worktrees) {
			wt_id = eng.catalog.worktrees[wt_idx].git_branch
			if len(wt_id) == 0 do wt_id = eng.catalog.worktrees[wt_idx].repo_name
		}

		for sym in stored_snap.symbols {
			strings.write_string(&ident_sb, sym.name)
			strings.write_byte(&ident_sb, ' ')
			strings.write_string(&sig_sb, sym.signature)
			strings.write_byte(&sig_sb, '\n')

			eng.sym_meta[sym.stable_id] = Foundry_Symbol_Meta{
				sym_id      = sym.stable_id,
				file_id     = entry.file_id,
				qualified   = strings.clone(sym.qualified_name, alloc),
				name        = strings.clone(sym.name, alloc),
				sig_text    = strings.clone(sym.signature, alloc),
				file_path   = strings.clone(entry.rel_path, alloc),
				worktree_id = strings.clone(wt_id, alloc),
				rev_id      = entry.vault_rev_id,
				acl_mask    = entry.acl_mask,
				line_start  = sym.span_start,
				sig_hash    = 0,
			}

			append(&cc_syms, cc.Code_Symbol_Input{
				sym_id    = sym.stable_id,
				file_id   = fid_u32,
				acl_mask  = entry.acl_mask,
				qualified = sym.qualified_name,
			})

			if lanes.dirty_semantic {
				vec := make([]f32, bq.DIMENSION, context.temp_allocator)
				embed_e1_signature(sym.signature, vec)
				append(&bq_rows, bq.Directory_Row_Input{
					symbol_id   = sym.stable_id,
					acl_mask    = entry.acl_mask,
					vector      = vec,
					has_locator = false,
				})
			}
		}

		// Lane 1: Chrysalis-Code atomic file replacement
		tx := cc.code_tx_begin(&eng.chrysalis)
		cc.code_tx_replace_file(&tx, fid_u32, cc_syms[:])
		cc.code_tx_commit(&tx)

		// Lane 3: Semantic E1 Cow_Directory (skip entirely if !dirty_semantic!)
		if lanes.dirty_semantic {
			bq.cow_upsert_file(&eng.semantic, fid_u32, bq_rows[:], true)
		} else {
			eng.e1_reused_count += 1
		}

		// Lane 2: Update lexical document table
		if lanes.dirty_lexical {
			if old_doc, dok := &eng.file_docs[fid_u32]; dok {
				foundry_file_doc_destroy(old_doc, alloc)
			}
			eng.file_docs[fid_u32] = Foundry_File_Doc{
				file_id    = entry.file_id,
				acl_mask   = entry.acl_mask,
				ident_text = strings.clone(strings.to_string(ident_sb), alloc),
				sig_text   = strings.clone(strings.to_string(sig_sb), alloc),
				path_text  = strings.clone(entry.rel_path, alloc),
				body_text  = strings.clone(source, alloc),
				sig_hash   = u64(cj.generation),
			}
			need_lex_rebuild = true
		}
	}

	if need_lex_rebuild {
		rebuild_lexical_from_docs(eng)
		lex_rebuilt = true
	}
	return files_processed, lex_rebuilt
}

// ── 4-Lane Fused Query Execution (Pre-Retrieval ACL) ──────────────────────────

foundry_search_result_destroy :: proc(res: ^Foundry_Search_Result, alloc := context.allocator) {
	if res == nil do return
	for h in res.hits {
		delete(h.qualified_name, alloc)
		delete(h.file_path, alloc)
		delete(h.worktree_id, alloc)
	}
	delete(res.hits)
	res^ = {}
}

foundry_search_query :: proc(
	eng:           ^Foundry_Search_Engine,
	token:         string,
	query:         string,
	query_vec:     []f32 = nil,
	limit:         int = 10,
	with_callers:  bool = true,
	allocator := context.allocator,
) -> Foundry_Search_Result {
	res := Foundry_Search_Result{
		hits            = make([dynamic]Foundry_Hit, 0, max(1, limit), allocator),
		e1_reused_files = eng.e1_reused_count if eng != nil else 0,
		files_patched   = eng.files_patched_count if eng != nil else 0,
	}
	if eng == nil || len(query) == 0 {
		res.status = .Invalid_Query
		return res
	}

	// Gate 1: Authenticate strictly BEFORE touching any index lane
	principal, auth_ok := host_token_authenticate(&eng.registry, token)
	if !auth_ok {
		res.status = .Access_Denied
		return res
	}

	Accum :: struct {
		score:     f32,
		lane_mask: u8,
		sym_id:    u64,
		file_id:   fc.File_Id,
	}
	acc := make(map[u64]Accum, 64, context.temp_allocator)
	k_lim := max(1, limit)

	// Lane 1: Chrysalis-Code (exact, prefix, CamelHump, fuzzy OSA k<=1)
	cc_sc := cc.code_scratch_init()
	defer cc.code_scratch_destroy(&cc_sc)
	cc_snap := cc.code_snapshot_acquire(&eng.chrysalis)
	cc_hits, _ := cc.code_search(cc_snap, query, cc.Code_Search_Opts{
		principal_acl = principal.acl_mask,
		limit         = k_lim * 2,
		max_radius    = 1,
		policy        = .Levenshtein,
		allow_prefix  = true,
		allow_hump    = true,
	}, &cc_sc)
	cc.code_snapshot_release(&eng.chrysalis, cc_snap)
	res.lanes_executed |= LANE_EXACT_BIT

	for h, rank in cc_hits {
		meta, mok := eng.sym_meta[h.sym_id]
		if !mok || (meta.acl_mask & principal.acl_mask) == 0 do continue
		rrf := 2.0 / f32(10 + rank)
		cur := acc[h.sym_id]
		cur.score += rrf
		cur.lane_mask |= LANE_EXACT_BIT
		cur.sym_id = h.sym_id
		cur.file_id = meta.file_id
		acc[h.sym_id] = cur
	}

	// Lane 2: syve-forge SYVF02 lexical search with bitset ACL pruning
	if eng.has_lexical {
		lex_hits := make([dynamic]sy.Scored_Hit, 0, k_lim * 2, context.temp_allocator)
		sf.forge_search_text(&eng.lexical, &eng.weave_ws, query, principal.acl_mask, k_lim * 2, .O_LXQ_Plus, sw.COV_LINEAR, .Group_Adaptive, &lex_hits)
		res.lanes_executed |= LANE_LEXICAL_BIT
		for lh, rank in lex_hits {
			fid := fc.File_Id(lh.doc_id)
			// Credit symbols in matched authorized file
			for sid, meta in eng.sym_meta {
				if meta.file_id != fid || (meta.acl_mask & principal.acl_mask) == 0 do continue
				rrf := 1.5 / f32(12 + rank)
				cur := acc[sid]
				cur.score += rrf
				cur.lane_mask |= LANE_LEXICAL_BIT
				cur.sym_id = sid
				cur.file_id = fid
				acc[sid] = cur
			}
		}
	}

	// Lane 3: Semantic bionic-quant Cow_Directory (E1 signature space)
	if len(query_vec) == bq.DIMENSION || len(eng.sym_meta) > 0 {
		qvec := query_vec
		local_vec: [bq.DIMENSION]f32
		if len(qvec) != bq.DIMENSION {
			embed_e1_signature(query, local_vec[:])
			qvec = local_vec[:]
		}
		if bq_handle, bok := bq.cow_acquire(&eng.semantic, 0); bok {
			bq_sc := new(bq.Search_Scratch, context.temp_allocator)
			if _, sok := bq.search_top64_exact10(bq_handle.root.view, qvec, bq.Search_Options{
				query_acl = principal.acl_mask,
				result_k  = min(10, k_lim),
			}, bq_sc); sok {
				res.lanes_executed |= LANE_SEMANTIC_BIT
				for i in 0..<bq_sc.result_len {
					sr := bq_sc.results[i]
					if len(query_vec) == 0 && sr.score < 0.15 do continue
					meta, mok := eng.sym_meta[sr.symbol_id]
					if !mok || (meta.acl_mask & principal.acl_mask) == 0 do continue
					rrf := 1.2 / f32(12 + i)
					cur := acc[sr.symbol_id]
					cur.score += rrf
					cur.lane_mask |= LANE_SEMANTIC_BIT
					cur.sym_id = sr.symbol_id
					cur.file_id = meta.file_id
					acc[sr.symbol_id] = cur
				}
			}
			bq.cow_release(&eng.semantic, bq_handle)
		}
	}

	// Materialize + Lane 4 Graph Caller Enrichment
	g_sc := pg.traversal_scratch_init(32, 64)
	defer pg.traversal_scratch_destroy(&g_sc)
	g_res := pg.traversal_result_init()
	defer pg.traversal_result_destroy(&g_res)
	if with_callers do res.lanes_executed |= LANE_GRAPH_BIT

	for sid, item in acc {
		meta, mok := eng.sym_meta[sid]
		if !mok || (meta.acl_mask & principal.acl_mask) == 0 do continue
		callers := 0
		if with_callers {
			pg.traversal_result_clear(&g_res)
			pg.pharos_impact(&eng.graph, &g_sc, &g_res, meta.name, 1, 16, principal.acl_mask)
			callers = len(g_res.edges)
		}
		append(&res.hits, Foundry_Hit{
			sym_id         = sid,
			file_id        = meta.file_id,
			qualified_name = strings.clone(meta.qualified, allocator),
			file_path      = strings.clone(meta.file_path, allocator),
			worktree_id    = strings.clone(meta.worktree_id, allocator),
			rev_id         = meta.rev_id,
			score          = item.score + f32(callers)*0.05,
			lane_mask      = item.lane_mask,
			acl_mask       = meta.acl_mask,
			callers        = callers,
		})
	}

	slice.sort_by(res.hits[:], proc(a, b: Foundry_Hit) -> bool {
		if a.score != b.score do return a.score > b.score
		return a.sym_id < b.sym_id
	})
	if len(res.hits) > k_lim {
		for i := k_lim; i < len(res.hits); i += 1 {
			delete(res.hits[i].qualified_name, allocator)
			delete(res.hits[i].file_path, allocator)
			delete(res.hits[i].worktree_id, allocator)
		}
		resize(&res.hits, k_lim)
	}
	res.status = .Ok
	return res
}

// ── Grounded Computational Archaeology Across Worktrees ───────────────────────

foundry_archaeology_destroy :: proc(hits: ^[dynamic]Foundry_Archaeology_Hit, alloc := context.allocator) {
	if hits == nil do return
	for h in hits {
		delete(h.worktree_id, alloc)
		delete(h.branch_name, alloc)
		delete(h.head_sha, alloc)
		delete(h.file_path, alloc)
		delete(h.symbol_name, alloc)
	}
	delete(hits^)
}

foundry_archaeology_lookup :: proc(
	eng:         ^Foundry_Search_Engine,
	token:       string,
	symbol_name: string,
	allocator := context.allocator,
) -> (hits: [dynamic]Foundry_Archaeology_Hit, status: Foundry_Search_Status) {
	hits = make([dynamic]Foundry_Archaeology_Hit, 0, 8, allocator)
	if eng == nil || eng.catalog == nil || eng.syntax == nil || len(symbol_name) == 0 {
		return hits, .Invalid_Query
	}
	principal, auth_ok := host_token_authenticate(&eng.registry, token)
	if !auth_ok {
		return hits, .Access_Denied
	}

	for fid, snap in eng.syntax.snapshots {
		f_idx := int(fid) - 1
		if f_idx < 0 || f_idx >= len(eng.catalog.files) do continue
		rec := eng.catalog.files[f_idx]
		if rec.deleted || (rec.acl_mask & principal.acl_mask) == 0 do continue
		w_idx := int(rec.worktree_id) - 1
		if w_idx < 0 || w_idx >= len(eng.catalog.worktrees) do continue
		wt := eng.catalog.worktrees[w_idx]
		for sym in snap.symbols {
			if sym.name == symbol_name || sym.qualified_name == symbol_name {
				append(&hits, Foundry_Archaeology_Hit{
					worktree_id  = strings.clone(wt.repo_name, allocator),
					branch_name  = strings.clone(wt.git_branch, allocator),
					head_sha     = strings.clone(wt.git_head_sha, allocator),
					rev_id       = rec.vault_rev_id,
					content_hash = ([32]u8)(rec.content_id),
					file_path    = strings.clone(rec.rel_path, allocator),
					symbol_name  = strings.clone(sym.qualified_name, allocator),
					line_start   = sym.span_start,
					acl_mask     = rec.acl_mask,
				})
			}
		}
	}
	return hits, .Ok
}

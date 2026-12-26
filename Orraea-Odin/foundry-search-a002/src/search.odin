package foundry_search_a002

import "base:runtime"
import "core:slice"
import "core:strings"
import fc "../../foundry-catalog-a002/src"
import fs "../../foundry-syntax-a002/src"
import cc "../../chrysalis-code/src"
import pg "../../pharos-graph/src"
import sy "../../syve/src"

foundry_search_init :: proc(catalog: ^fc.Catalog_Store, syntax: ^fs.Syntax_Resolver, allocator := context.allocator) -> ^Foundry_Search_Engine {
	eng := new(Foundry_Search_Engine, allocator)
	eng.catalog = catalog
	eng.syntax = syntax
	eng.graph = pg.graph_init(1)
	eng.chrysalis = cc.code_art_init()
	eng.registry = host_token_registry_init(allocator)
	eng.sym_meta = make(map[u64]Symbol_Pos, 128, allocator)
	eng.files = make(map[fc.File_Id]File_State, 64, allocator)
	eng.delta_files = make(map[fc.File_Id]struct{}, 16, allocator)
	eng.base_stale = make(map[fc.File_Id]struct{}, 16, allocator)
	eng.allocator = allocator
	return eng
}

foundry_search_destroy :: proc(eng: ^Foundry_Search_Engine) {
	if eng == nil do return
	alloc := eng.allocator
	for _, &st in eng.files do e1_file_destroy(&st.e1, alloc)
	delete(eng.files)
	delete(eng.sym_meta)
	delete(eng.delta_files)
	delete(eng.base_stale)
	segment_destroy(&eng.base)
	segment_destroy(&eng.delta)
	cc.code_art_destroy(&eng.chrysalis)
	pg.graph_destroy(&eng.graph)
	host_token_registry_destroy(&eng.registry)
	free(eng, alloc)
}

// ── Indexing ──────────────────────────────────────────────────────────────────

@(private)
chrysalis_put :: proc(eng: ^Foundry_Search_Engine, tx: ^cc.Code_Txn, fid: fc.File_Id) {
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
	snap, ok := &eng.syntax.snapshots[fid]
	if !ok {
		cc.code_tx_replace_file(tx, u32(fid), nil)
		return
	}
	syms := make([]cc.Code_Symbol_Input, len(snap.symbols), context.temp_allocator)
	for s, i in snap.symbols do syms[i] = cc.Code_Symbol_Input{sym_id = s.stable_id, file_id = u32(fid), acl_mask = snap.acl_mask, qualified = s.qualified_name}
	cc.code_tx_replace_file(tx, u32(fid), syms)
}

// `chrysalis-code` copies the blocks it changes and never frees the old ones, so it is built again once it has
// grown to twice its fresh size.
@(private)
chrysalis_update :: proc(eng: ^Foundry_Search_Engine, changed: []fc.File_Id, all: bool) {
	if !all && len(changed) == 0 do return
	if all || eng.chrysalis.cur_arena.total_allocated > 2 * eng.chrysalis_floor + 4 << 20 {
		cc.code_art_destroy(&eng.chrysalis)
		eng.chrysalis = cc.code_art_init()
		tx := cc.code_tx_begin(&eng.chrysalis)
		for fid in eng.files do chrysalis_put(eng, &tx, fid)
		cc.code_tx_commit(&tx)
		eng.chrysalis_floor = eng.chrysalis.cur_arena.total_allocated
		return
	}
	tx := cc.code_tx_begin(&eng.chrysalis)
	for fid in changed do chrysalis_put(eng, &tx, fid)
	cc.code_tx_commit(&tx)
}

@(private)
forget_symbols :: proc(eng: ^Foundry_Search_Engine, fid: fc.File_Id) {
	if snap, ok := &eng.syntax.snapshots[fid]; ok do for s in snap.symbols do delete_key(&eng.sym_meta, s.stable_id)
}

// Applies one scan's changes to every lane, deletions included. Work follows the files in the journal; a batch
// of more than a quarter of the tree is indexed as a whole.
foundry_index_apply_journal :: proc(eng: ^Foundry_Search_Engine, cj: fc.Change_Journal) -> (files_processed: int, lex_rebuilt: bool) {
	if eng == nil || eng.catalog == nil || eng.syntax == nil || len(cj.entries) == 0 do return 0, false
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
	alloc := eng.allocator
	bulk := len(cj.entries) > max(64, len(eng.files) / 4)
	if bulk do eng.syntax.all_dirty = true
	renamed := make([dynamic]fc.File_Id, 0, 16, context.temp_allocator) // files whose symbols changed

	for entry in cj.entries {
		if entry.kind == .Unchanged do continue
		fid := entry.file_id
		st, known := &eng.files[fid]
		if entry.kind == .Deleted {
			if !known do continue
			files_processed += 1
			forget_symbols(eng, fid)
			fs.syntax_resolver_remove(eng.syntax, bulk ? nil : &eng.graph, fid)
			if st.in_base do eng.base_stale[fid] = {}
			delete_key(&eng.delta_files, fid)
			e1_file_destroy(&st.e1, alloc)
			delete_key(&eng.files, fid)
			append(&renamed, fid)
			continue
		}

		snap: fs.Syntax_File_Snapshot
		{
			runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
			raw, ok := fc.catalog_read_verified(eng.catalog, entry.vault_rev_id, context.temp_allocator)
			if !ok {
				eng.read_failures += 1
				continue
			}
			snap = fs.syntax_extract_file(fid, entry.rel_path, entry.lang, entry.acl_mask, string(raw), eng.syntax.allocator, entry.worktree_id)
		}
		files_processed += 1
		if !known {
			eng.files[fid] = {}
			st = &eng.files[fid]
		} else {
			eng.files_patched_count += 1
		}
		st.rev_id = entry.vault_rev_id
		if st.in_base do eng.base_stale[fid] = {}
		eng.delta_files[fid] = {}

		old_acl := eng.syntax.snapshots[fid].acl_mask
		forget_symbols(eng, fid)
		lanes := fs.syntax_resolver_upsert(eng.syntax, snap)
		stored := &eng.syntax.snapshots[fid]
		for s, i in stored.symbols do eng.sym_meta[s.stable_id] = Symbol_Pos{fid, u32(i)}
		if lanes.dirty_semantic {
			e1_file_destroy(&st.e1, alloc)
			st.e1 = e1_file_make(stored.symbols, alloc)
		} else {
			eng.e1_reused_count += 1
		}
		if lanes.dirty_symbols || old_acl != entry.acl_mask do append(&renamed, fid)
	}
	if files_processed == 0 do return 0, false

	chrysalis_update(eng, renamed[:], bulk)
	fs.syntax_resolver_relink(eng.syntax, &eng.graph)
	lexical_update(eng, bulk)
	return files_processed, true
}

// ── Query ─────────────────────────────────────────────────────────────────────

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

@(private)
worktree_label :: proc(eng: ^Foundry_Search_Engine, wt: fc.Worktree_Id) -> string {
	i := int(wt) - 1
	if i < 0 || i >= len(eng.catalog.worktrees) do return ""
	w := &eng.catalog.worktrees[i]
	return w.git_branch if len(w.git_branch) > 0 else w.repo_name
}

// Credit a symbol gets for being named exactly as the query. Larger than all the other lanes and the caller
// bonus together: without it a much-called neighbour pushed the symbol asked for off the list.
EXACT_NAME_BONUS :: f32(2)
CALLER_LIMIT :: 16

foundry_search_query :: proc(
	eng:          ^Foundry_Search_Engine,
	token:        string,
	query:        string,
	query_vec:    []f32 = nil,
	limit:        int = 10,
	with_callers: bool = true,
	allocator := context.allocator,
) -> Foundry_Search_Result {
	res := Foundry_Search_Result{
		e1_reused_files = eng.e1_reused_count if eng != nil else 0,
		files_patched   = eng.files_patched_count if eng != nil else 0,
	}
	res.hits.allocator = allocator
	if eng == nil || len(query) == 0 {
		res.status = .Invalid_Query
		return res
	}
	// Authenticate before touching any lane.
	principal, auth_ok := host_token_authenticate(&eng.registry, token)
	if !auth_ok {
		res.status = .Access_Denied
		return res
	}
	acl := principal.acl_mask
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD(allocator.data == context.temp_allocator.data)

	Accum :: struct {
		score:   f32,
		callers: int,
		sym_id:  u64,
		pos:     Symbol_Pos,
		lanes:   u8,
	}
	acc := make(map[u64]Accum, 256, context.temp_allocator)
	credit :: proc(acc: ^map[u64]Accum, id: u64, pos: Symbol_Pos, score: f32, lane: u8) {
		a := acc[id]
		a.score += score
		a.lanes |= lane
		a.sym_id = id
		a.pos = pos
		acc[id] = a
	}
	k := max(1, limit)

	// Lane 1: names. Exact ones straight from the name table, then prefix, CamelHump and one-typo matches.
	res.lanes_executed |= LANE_EXACT_BIT
	leaf := query
	if d := strings.last_index_byte(query, '.'); d >= 0 do leaf = query[d + 1:]
	exact := 0
	for r in eng.syntax.sym_by_name[leaf] {
		snap := &eng.syntax.snapshots[r.file]
		pos, ok := eng.sym_meta[r.id]
		if !ok || snap.acl_mask & acl == 0 do continue
		if len(leaf) != len(query) && snap.symbols[pos.index].qualified_name != query do continue
		credit(&acc, r.id, pos, EXACT_NAME_BONUS, LANE_EXACT_BIT)
		exact += 1
		if exact == 4 * k do break
	}
	{
		sc := cc.code_scratch_init()
		defer cc.code_scratch_destroy(&sc)
		view := cc.code_snapshot_acquire(&eng.chrysalis)
		defer cc.code_snapshot_release(&eng.chrysalis, view)
		hits, _ := cc.code_search(view, query, cc.Code_Search_Opts{
			principal_acl = acl,
			limit         = k * 2,
			max_radius    = 1,
			policy        = .Levenshtein,
			allow_prefix  = true,
			allow_hump    = true,
		}, &sc)
		for h, rank in hits do if pos, ok := eng.sym_meta[h.sym_id]; ok do credit(&acc, h.sym_id, pos, 2.0 / f32(10 + rank), LANE_EXACT_BIT)
	}

	// Lane 2: words. A matching file credits each of its symbols.
	if eng.base.built || eng.delta.built {
		res.lanes_executed |= LANE_LEXICAL_BIT
		hits := make([dynamic]sy.Scored_Hit, 0, k * 2, context.temp_allocator)
		lexical_search(eng, query, acl, k * 2, &hits)
		for h, rank in hits {
			fid := fc.File_Id(h.doc_id)
			snap, ok := &eng.syntax.snapshots[fid]
			if !ok || snap.acl_mask & acl == 0 do continue
			for s, i in snap.symbols do credit(&acc, s.stable_id, Symbol_Pos{fid, u32(i)}, 1.5 / f32(12 + rank), LANE_LEXICAL_BIT)
		}
	}

	// Lane 3: signatures that look like the query.
	if len(eng.sym_meta) > 0 {
		res.lanes_executed |= LANE_SEMANTIC_BIT
		local: [E1_DIM]f32
		vec := query_vec
		floor := f32(-2)
		if len(vec) != E1_DIM {
			embed_e1_signature(query, local[:])
			vec = local[:]
			if len(query_vec) == 0 do floor = 0.15
		}
		best: [10]E1_Hit
		n := e1_search(eng, vec, acl, floor, best[:min(k, len(best))])
		for h, i in best[:n] do credit(&acc, h.sym_id, h.pos, 1.2 / f32(12 + i), LANE_SEMANTIC_BIT)
	}

	// Lane 4: callers.
	if with_callers do res.lanes_executed |= LANE_GRAPH_BIT
	ranked := make([dynamic]Accum, 0, len(acc), context.temp_allocator)
	for _, a in acc {
		a := a
		if with_callers {
			a.callers = fs.syntax_caller_count(&eng.graph, a.sym_id, acl, CALLER_LIMIT)
			a.score += f32(a.callers) * 0.05
		}
		append(&ranked, a)
	}
	slice.sort_by(ranked[:], proc(a, b: Accum) -> bool {
		if a.score != b.score do return a.score > b.score
		return a.sym_id < b.sym_id
	})

	reserve(&res.hits, min(k, len(ranked)))
	for a in ranked[:min(k, len(ranked))] {
		snap := &eng.syntax.snapshots[a.pos.file_id]
		append(&res.hits, Foundry_Hit{
			sym_id         = a.sym_id,
			file_id        = a.pos.file_id,
			qualified_name = strings.clone(snap.symbols[a.pos.index].qualified_name, allocator),
			file_path      = strings.clone(snap.rel_path, allocator),
			worktree_id    = strings.clone(worktree_label(eng, snap.worktree_id), allocator),
			rev_id         = eng.files[a.pos.file_id].rev_id,
			score          = a.score,
			lane_mask      = a.lanes,
			acl_mask       = snap.acl_mask,
			callers        = a.callers,
		})
	}
	res.status = .Ok
	return res
}

// ── The same symbol across worktrees ──────────────────────────────────────────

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
	hits.allocator = allocator
	if eng == nil || eng.catalog == nil || eng.syntax == nil || len(symbol_name) == 0 do return hits, .Invalid_Query
	principal, auth_ok := host_token_authenticate(&eng.registry, token)
	if !auth_ok do return hits, .Access_Denied

	leaf := symbol_name
	if d := strings.last_index_byte(symbol_name, '.'); d >= 0 do leaf = symbol_name[d + 1:]
	for r in eng.syntax.sym_by_name[leaf] {
		rec := &eng.catalog.files[int(r.file) - 1]
		snap := &eng.syntax.snapshots[r.file]
		if rec.deleted || snap.acl_mask & principal.acl_mask == 0 do continue
		w := int(snap.worktree_id) - 1
		if w < 0 || w >= len(eng.catalog.worktrees) do continue
		sym := &snap.symbols[eng.sym_meta[r.id].index]
		if len(leaf) != len(symbol_name) && sym.qualified_name != symbol_name do continue
		wt := &eng.catalog.worktrees[w]
		append(&hits, Foundry_Archaeology_Hit{
			worktree_id  = strings.clone(wt.repo_name, allocator),
			branch_name  = strings.clone(wt.git_branch, allocator),
			head_sha     = strings.clone(wt.git_head_sha, allocator),
			rev_id       = eng.files[r.file].rev_id,
			content_hash = ([32]u8)(rec.content_id),
			file_path    = strings.clone(rec.rel_path, allocator),
			symbol_name  = strings.clone(sym.qualified_name, allocator),
			line_start   = sym.line,
			acl_mask     = snap.acl_mask,
		})
	}
	return hits, .Ok
}

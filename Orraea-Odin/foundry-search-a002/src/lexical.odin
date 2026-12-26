package foundry_search_a002

import "core:mem/virtual"
import "core:strings"
import fc "../../foundry-catalog-a002/src"
import sf "../../syve-forge/src"
import sw "../../syve-weave/src"
import sy "../../syve/src"

CODE_FIELD_WEIGHTS :: [sy.MAX_FIELDS]f32{3.5, 2.5, 1.5, 1.0}

// Most hits one word search asks for; also the size its workspace is made for.
LEX_MAX_K :: 1024

@(private)
segment_destroy :: proc(s: ^Lexical_Segment) {
	if s.built {
		sf.forge_index_destroy(&s.index)
		sw.weave_workspace_destroy(&s.ws)
	}
	s^ = {}
}

// Builds a word index over `ids`. Their text is read from the vault for the build and not kept. Files without
// symbols are left out: a result is a symbol, so they could never be one.
@(private)
segment_build :: proc(eng: ^Foundry_Search_Engine, s: ^Lexical_Segment, ids: []fc.File_Id) {
	segment_destroy(s)
	arena: virtual.Arena
	defer virtual.arena_destroy(&arena)
	a := virtual.arena_allocator(&arena)
	docs := make([dynamic]sw.Weave_Doc_Input, 0, len(ids), a)
	for fid in ids {
		snap, ok := &eng.syntax.snapshots[fid]
		if !ok || len(snap.symbols) == 0 do continue
		body, read := fc.catalog_read_verified(eng.catalog, eng.files[fid].rev_id, a)
		if !read {
			eng.read_failures += 1
			continue
		}
		n := 0
		for sym in snap.symbols do n += len(sym.name) + len(sym.signature) + 2
		names, sigs := strings.builder_make(0, n, a), strings.builder_make(0, n, a)
		for sym in snap.symbols {
			strings.write_string(&names, sym.name)
			strings.write_byte(&names, ' ')
			strings.write_string(&sigs, sym.signature)
			strings.write_byte(&sigs, '\n')
		}
		append(&docs, sw.Weave_Doc_Input{
			ext_doc_id = u32(fid),
			acl_mask   = snap.acl_mask,
			fields     = {strings.to_string(names), strings.to_string(sigs), snap.rel_path, string(body)},
		})
	}
	if len(docs) == 0 do return
	s.index, _ = sf.forge_build_index(docs[:], CODE_FIELD_WEIGHTS, .O_LXQ_Plus)
	s.ws = sw.weave_workspace_init(u32(len(docs)), LEX_MAX_K, true)
	s.built = true
	s.files = len(docs)
}

@(private)
build_base :: proc(eng: ^Foundry_Search_Engine) {
	ids := make([dynamic]fc.File_Id, 0, len(eng.files), context.temp_allocator)
	for fid, &st in eng.files {
		append(&ids, fid)
		st.in_base = true
	}
	segment_destroy(&eng.delta)
	clear(&eng.delta_files)
	clear(&eng.base_stale)
	segment_build(eng, &eng.base, ids[:])
	eng.base_builds += 1
}

// Brings the word index up to date after `delta_files` and `base_stale` have been filled in.
@(private)
lexical_update :: proc(eng: ^Foundry_Search_Engine, all: bool) {
	limit := clamp(eng.base.files / 16, 32, 256)
	if all || !eng.base.built || len(eng.delta_files) > limit || len(eng.base_stale) > limit {
		build_base(eng)
		return
	}
	ids := make([dynamic]fc.File_Id, 0, len(eng.delta_files), context.temp_allocator)
	for fid in eng.delta_files do append(&ids, fid)
	segment_build(eng, &eng.delta, ids[:])
}

// Folds the files changed since the last full build into the main word index. Word scores depend on how common a
// word is in the index it is found in, so until this runs a changed file can rank a little differently from the
// rest. Worth calling when the host is idle.
foundry_search_settle :: proc(eng: ^Foundry_Search_Engine) -> bool {
	if len(eng.delta_files) == 0 && len(eng.base_stale) == 0 do return false
	build_base(eng)
	return true
}

@(private)
lexical_search :: proc(eng: ^Foundry_Search_Engine, query: string, acl: u64, k: int, out: ^[dynamic]sy.Scored_Hit) {
	run :: proc(s: ^Lexical_Segment, query: string, acl: u64, k: int) -> []sy.Scored_Hit {
		hits := make([dynamic]sy.Scored_Hit, 0, k, context.temp_allocator)
		if s.built do sf.forge_search_text(&s.index, &s.ws, query, acl, min(k, LEX_MAX_K), .O_LXQ_Plus, sw.COV_LINEAR, .Group_Adaptive, &hits)
		return hits[:]
	}
	b := run(&eng.base, query, acl, k + len(eng.base_stale))
	d := run(&eng.delta, query, acl, k)
	bi, di := 0, 0
	for len(out) < k {
		for bi < len(b) && (fc.File_Id(b[bi].doc_id) in eng.base_stale) do bi += 1
		if bi == len(b) && di == len(d) do break
		if di == len(d) || (bi < len(b) && b[bi].score >= d[di].score) {
			append(out, b[bi])
			bi += 1
		} else {
			append(out, d[di])
			di += 1
		}
	}
}

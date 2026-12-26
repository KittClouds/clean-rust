package foundry_search_a002

import "core:fmt"
import "core:math"
import "core:os"
import "core:slice"
import "core:strings"
import "core:testing"
import fc "../../foundry-catalog-a002/src"
import fs "../../foundry-syntax-a002/src"
import pg "../../pharos-graph/src"

@(private = "file")
rnd :: proc(s: ^u64, n: int) -> int {
	s^ = s^ * 6364136223846793005 + 1442695040888963407
	return int((s^ >> 33) % u64(n))
}

@(private = "file")
WORDS := [?]string{"amber", "birch", "cobalt", "drift", "ember", "fjord", "gravel", "harbor", "indigo", "juniper"}

@(private = "file")
source :: proc(s: ^u64, rust: bool) -> string {
	b := strings.builder_make(context.temp_allocator)
	if !rust do strings.write_string(&b, "package p\n")
	for _ in 0 ..< 1 + rnd(s, 5) {
		fmt.sbprintf(&b, rust ? "// %s\nfn name_%d(x: u8) {{\n" : "// %s\nname_%d :: proc(x: int) {{\n", WORDS[rnd(s, len(WORDS))], rnd(s, 40))
		for _ in 0 ..< rnd(s, 4) do fmt.sbprintf(&b, "\t%sname_%d(\"%s\");\n", rnd(s, 4) == 0 ? (rust ? "q::" : "q.") : "", rnd(s, 40), WORDS[rnd(s, len(WORDS))])
		strings.write_string(&b, "}\n")
	}
	return strings.to_string(b)
}

// Every link as text, sorted: "from -> to certainty sites@positions".
@(private = "file")
links :: proc(g: ^pg.Pharos_Graph) -> []string {
	out := make([dynamic]string, context.temp_allocator)
	dead :: proc(bits: []u64, i: int) -> bool {return i >> 6 < len(bits) && bits[i >> 6] >> uint(i & 63) & 1 == 1}
	add :: proc(g: ^pg.Pharos_Graph, out: ^[dynamic]string, src: u32, e: pg.CSR_Edge) {
		if dead(g.node_dead[:], int(src)) || dead(g.node_dead[:], int(e.target)) do return
		b := strings.builder_make(context.temp_allocator)
		fmt.sbprintf(&b, "%d->%d %v", g.nodes[src].stable_id, g.nodes[e.target].stable_id, e.certainty)
		if e.flags & pg.EDGE_FLAG_MULTI_EV != 0 {
			sp := g.edge_ev_spans[e.ev_off]
			for k in g.ev_links[sp.offset:][:sp.length] do fmt.sbprintf(&b, " %d", g.bindings[k].handle.start_byte)
		} else do fmt.sbprintf(&b, " %d", g.bindings[e.ev_off].handle.start_byte)
		append(out, strings.to_string(b))
	}
	for e, i in g.out_edges do if !dead(g.base_edge_dead[:], i) do add(g, &out, g.edge_sources[i], e)
	for d, i in g.delta_edges do if !dead(g.delta_edge_dead[:], i) do add(g, &out, d.src, d.edge)
	slice.sort(out[:])
	return out[:]
}

// Random adds, edits and deletes, applied as they happen, must leave the same index as building it once at the end.
@(test)
test_edits_equal_a_fresh_index :: proc(t: ^testing.T) {
	dir := fmt.aprintf(`C:\foundry-target\a002-random-%d`, os.get_pid())
	defer delete(dir)
	defer os.remove_all(dir)
	os.remove_all(dir)
	os.make_directory(`C:\foundry-target`)
	os.make_directory(dir)
	tree := fmt.aprintf(`%s\tree`, dir)
	defer delete(tree)
	os.make_directory(tree)
	for d in 0 ..< 5 do os.make_directory(fmt.tprintf(`%s\d%d`, tree, d))
	cat, _ := fc.catalog_init(fmt.tprintf(`%s\vault`, dir))
	defer fc.catalog_destroy(cat)
	wt, _ := fc.catalog_register_worktree(cat, "x", tree, 1, false)
	sr := fs.syntax_resolver_init()
	defer fs.syntax_resolver_destroy(sr)
	eng := foundry_search_init(cat, sr)
	defer foundry_search_destroy(eng)
	host_token_register(&eng.registry, "t", "x", 1, .Owner)

	s := u64(20261224)
	path :: proc(tree: string, i: int) -> string {return fmt.tprintf(`%s\d%d\f%d.%s`, tree, i % 5, i, i % 3 == 0 ? "rs" : "odin")}
	for round in 0 ..< 40 {
		for _ in 0 ..< (round == 0 ? 90 : 1 + rnd(&s, 6)) {
			i := rnd(&s, 90)
			if rnd(&s, 5) == 0 do os.remove(path(tree, i))
			else do _ = os.write_entire_file(path(tree, i), transmute([]u8)source(&s, i % 3 == 0))
		}
		_, cj, _ := fc.catalog_scan_worktree(cat, wt)
		foundry_index_apply_journal(eng, cj)
		fc.change_journal_destroy(&cj)
		if round % 4 != 3 {free_all(context.temp_allocator); continue}

		// the same files, indexed from nothing
		all: fc.Change_Journal
		for f in cat.files do if !f.deleted do append(&all.entries, fc.Change_Journal_Entry{
			kind = .Added, file_id = f.file_id, worktree_id = f.worktree_id, rel_path = f.rel_path, lang = f.lang, acl_mask = f.acl_mask, vault_rev_id = f.vault_rev_id,
		})
		defer delete(all.entries)
		sr2 := fs.syntax_resolver_init()
		defer fs.syntax_resolver_destroy(sr2)
		eng2 := foundry_search_init(cat, sr2)
		defer foundry_search_destroy(eng2)
		host_token_register(&eng2.registry, "t", "x", 1, .Owner)
		foundry_index_apply_journal(eng2, all)

		a, b := links(&eng.graph), links(&eng2.graph)
		testing.expectf(t, slice.equal(a, b), "round %d: links differ (%d, fresh %d)", round, len(a), len(b))
		testing.expect_value(t, len(eng.sym_meta), len(eng2.sym_meta))
		testing.expect_value(t, eng.chrysalis.symbol_count, eng2.chrysalis.symbol_count)
		for id, p in eng2.sym_meta do testing.expect_value(t, eng.sym_meta[id], p)

		if round % 8 == 7 do foundry_search_settle(eng)
		settled := len(eng.delta_files) == 0 && len(eng.base_stale) == 0
		for i in 0 ..< 50 {
			q := i < 40 ? fmt.tprintf("name_%d", i) : WORDS[i - 40]
			x := foundry_search_query(eng, "t", q, nil, 10, true)
			y := foundry_search_query(eng2, "t", q, nil, 10, true)
			defer foundry_search_result_destroy(&x)
			defer foundry_search_result_destroy(&y)
			testing.expect_value(t, len(x.hits), len(y.hits))
			for h, k in x.hits {
				testing.expect(t, h.sym_id in eng2.sym_meta, "a result that no longer exists")
				if settled {
					testing.expectf(t, h.sym_id == y.hits[k].sym_id && math.abs(h.score - y.hits[k].score) < 1e-4, "round %d, %s: result %d differs", round, q, k)
				}
			}
			if i < 40 && len(y.hits) > 0 && strings.has_suffix(y.hits[0].qualified_name, q) && y.hits[0].score > EXACT_NAME_BONUS {
				testing.expect(t, strings.has_suffix(x.hits[0].qualified_name, q), "the exact name is not first")
			}
		}
		free_all(context.temp_allocator)
	}
	testing.expect(t, eng.read_failures == 0)
}

// Editing the same file for a long time must not make the index grow.
@(test)
test_many_edits_stay_small :: proc(t: ^testing.T) {
	dir := fmt.aprintf(`C:\foundry-target\a002-many-%d`, os.get_pid())
	defer delete(dir)
	defer os.remove_all(dir)
	os.remove_all(dir)
	os.make_directory(`C:\foundry-target`)
	os.make_directory(dir)
	cat, _ := fc.catalog_init(fmt.tprintf(`%s\vault`, dir))
	defer fc.catalog_destroy(cat)
	wt, _ := fc.catalog_register_worktree(cat, "x", dir, 1, false)
	sr := fs.syntax_resolver_init()
	defer fs.syntax_resolver_destroy(sr)
	eng := foundry_search_init(cat, sr)
	defer foundry_search_destroy(eng)
	most_bindings, most_names := 0, 0
	for round in 0 ..< 400 {
		b := strings.builder_make(context.temp_allocator)
		strings.write_string(&b, "package p\n")
		for i in 0 ..< 100 do fmt.sbprintf(&b, "proc_%d_%d :: proc() {{ proc_%d_%d() }}\n", i, round, (i + 1) % 100, round)
		_ = os.write_entire_file(fmt.tprintf(`%s\a.odin`, dir), b.buf[:])
		_, cj, _ := fc.catalog_scan_worktree(cat, wt)
		foundry_index_apply_journal(eng, cj)
		fc.change_journal_destroy(&cj)
		most_bindings = max(most_bindings, len(eng.graph.bindings))
		most_names = max(most_names, eng.chrysalis.cur_arena.total_allocated)
		free_all(context.temp_allocator)
	}
	testing.expect_value(t, int(eng.graph.live_edges), 100)
	testing.expect(t, most_bindings <= 2 * 200 + 4096 + 400, fmt.tprint("graph evidence grew to", most_bindings))
	testing.expect(t, most_names <= 6 << 20, fmt.tprint("name index grew to", most_names))
	testing.expect(t, len(sr.sym_by_name) == 100 && len(sr.callers_by_name) == 100, "names of replaced code are still held")
}

@(test)
test_e1_sparse_equals_dense :: proc(t: ^testing.T) {
	sigs := [?]string{"open_file :: proc(path: string) -> (File, bool) {", "fn aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa()", "x", "", "read(a, b)", "pub fn read_all<T>(from: &mut T, into: Vec<u8>) -> Result<usize> {"}
	syms: [len(sigs)]fs.Extracted_Symbol
	for s, i in sigs do syms[i].signature = s
	f := e1_file_make(syms[:])
	defer e1_file_destroy(&f)
	for q in sigs {
		qv, sv: [E1_DIM]f32
		embed_e1_signature(q, qv[:])
		from: u32
		for s, i in sigs {
			embed_e1_signature(s, sv[:])
			want: f32
			for d in 0 ..< E1_DIM do want += qv[d] * sv[d]
			got: f32
			for c in f.codes[from:f.ends[i]] do got += c < E1_DIM ? qv[c] : -qv[c - E1_DIM]
			from = f.ends[i]
			testing.expect(t, math.abs(got * f.inv[i] - want) < 1e-5, fmt.tprint(q, "|", s, got * f.inv[i], want))
		}
	}
}

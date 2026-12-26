package foundry_regress

// The same tests against the original Foundry and the a002 copies (collections as in ../bench):
//   regress.ps1 -Which orig   expected to fail: each test is a fault of the original
//   regress.ps1 -Which a002   expected to pass

import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"
import win "core:sys/windows"
import fc "fcat:src"
import fs "fsyn:src"
import fe "fsea:src"

World :: struct {
	dir: string,
	cat: ^fc.Catalog_Store,
	wt:  fc.Worktree_Id,
	sr:  ^fs.Syntax_Resolver,
	eng: ^fe.Foundry_Search_Engine,
}

world :: proc(name: string) -> (w: World) {
	w.dir = fmt.aprintf(`C:\foundry-target\regress-%s-%d`, name, os.get_pid())
	os.remove_all(w.dir)
	os.make_directory(w.dir)
	os.make_directory(fmt.tprintf(`%s\tree`, w.dir))
	w.cat, _ = fc.catalog_init(fmt.tprintf(`%s\vault`, w.dir))
	w.wt, _ = fc.catalog_register_worktree(w.cat, "r", fmt.tprintf(`%s\tree`, w.dir), 0x01, false)
	w.sr = fs.syntax_resolver_init()
	w.eng = fe.foundry_search_init(w.cat, w.sr)
	fe.host_token_register(&w.eng.registry, "t", "tester", 0x01, .Owner)
	return
}

world_end :: proc(w: ^World) {
	fe.foundry_search_destroy(w.eng)
	fs.syntax_resolver_destroy(w.sr)
	fc.catalog_destroy(w.cat)
	os.remove_all(w.dir)
	delete(w.dir)
	free_all(context.temp_allocator)
}

put :: proc(w: ^World, rel, text: string) {
	if k := strings.last_index_byte(rel, '/'); k > 0 do os.make_directory(fmt.tprintf(`%s\tree\%s`, w.dir, rel[:k]))
	_ = os.write_entire_file(fmt.tprintf(`%s\tree\%s`, w.dir, rel), transmute([]u8)text)
}

drop :: proc(w: ^World, rel: string) {os.remove(fmt.tprintf(`%s\tree\%s`, w.dir, rel))}

update :: proc(w: ^World) -> (changes: int) {
	_, cj, _ := fc.catalog_scan_worktree(w.cat, w.wt)
	defer fc.change_journal_destroy(&cj)
	fe.foundry_index_apply_journal(w.eng, cj)
	return len(cj.entries)
}

Found :: struct {rank, callers, count: int, rev: i64}

// Where `qualified` in `file` comes in the results for `query` (rank -1 = not there).
look :: proc(w: ^World, query, qualified, file: string) -> (f: Found) {
	f.rank = -1
	r := fe.foundry_search_query(w.eng, "t", query, nil, 10, true)
	defer fe.foundry_search_result_destroy(&r)
	for h, i in r.hits do if h.qualified_name == qualified && h.file_path == file {
		if f.rank < 0 do f.rank, f.callers, f.rev = i, h.callers, h.rev_id
		f.count += 1
	}
	return
}

rev_of :: proc(w: ^World, rel: string) -> i64 {
	for f in w.cat.files do if f.rel_path == rel && !f.deleted do return f.vault_rev_id
	return 0
}

@(test)
deleted_file_leaves_every_lane :: proc(t: ^testing.T) {
	w := world("delete"); defer world_end(&w)
	put(&w, "keep.odin", "package p\nkeeper :: proc() { goner() }\n")
	put(&w, "gone.odin", "package p\ngoner :: proc() { marmalade := 1 }\n")
	update(&w)
	testing.expect(t, look(&w, "goner", "p.goner", "gone.odin").rank == 0)
	testing.expect(t, look(&w, "marmalade", "p.goner", "gone.odin").rank == 0)
	drop(&w, "gone.odin")
	update(&w)
	testing.expect(t, look(&w, "goner", "p.goner", "gone.odin").rank < 0, "found by name after it was deleted")
	testing.expect(t, look(&w, "marmalade", "p.goner", "gone.odin").rank < 0, "found by its text after it was deleted")
	testing.expect(t, look(&w, "keeper", "p.keeper", "keep.odin").rank == 0)
}

@(test)
comment_edit_is_searchable_and_current :: proc(t: ^testing.T) {
	w := world("comment"); defer world_end(&w)
	put(&w, "a.odin", "package p\nfirst :: proc() { second() }\nsecond :: proc() {}\n")
	update(&w)
	text := "package p\n// pomegranate explains this\nfirst :: proc() { second() }\nsecond :: proc() {}\n"
	put(&w, "a.odin", text)
	update(&w)
	testing.expect(t, look(&w, "pomegranate", "p.first", "a.odin").rank >= 0, "a new comment is not searchable")
	testing.expect_value(t, look(&w, "second", "p.second", "a.odin").rev, rev_of(&w, "a.odin"))
	// the graph's evidence must point at the text as it is now
	for n in w.eng.graph.nodes {
		name := string(w.eng.graph.strings[n.name.offset:][:n.name.length])
		if name != "second" do continue
		b := w.eng.graph.bindings[w.eng.graph.ev_links[n.ev_off]]
		testing.expect_value(t, int(b.handle.start_byte), strings.index(text, "second :: "))
	}
}

@(test)
change_inside_a_string_is_not_a_comment :: proc(t: ^testing.T) {
	w := world("string"); defer world_end(&w)
	put(&w, "a.odin", "package p\nhome :: proc() { open(\"https://quince.example\") }\n")
	update(&w)
	put(&w, "a.odin", "package p\nhome :: proc() { open(\"https://apricot.example\") }\n")
	update(&w)
	testing.expect(t, look(&w, "apricot", "p.home", "a.odin").rank >= 0, "the new address is not found")
	testing.expect(t, look(&w, "quince", "p.home", "a.odin").rank < 0, "the old address is still found")
}

@(test)
same_name_in_many_packages :: proc(t: ^testing.T) {
	w := world("samename"); defer world_end(&w)
	for i in 0 ..< 12 {
		put(&w, fmt.tprintf("d%d/lib.odin", i), "package lib\nstart_up :: proc() {}\n")
		put(&w, fmt.tprintf("d%d/use.odin", i), fmt.tprintf("package lib\nuser_%d :: proc() {{ start_up() }}\n", i))
	}
	update(&w)
	r := fe.foundry_search_query(w.eng, "t", "start_up", nil, 10, true)
	defer fe.foundry_search_result_destroy(&r)
	for h in r.hits do if strings.has_suffix(h.qualified_name, "start_up") do testing.expect_value(t, h.callers, 1)
	testing.expect_value(t, int(w.eng.graph.live_edges), 12)
}

@(test)
a_word_that_is_only_mentioned_is_not_a_call :: proc(t: ^testing.T) {
	w := world("mention"); defer world_end(&w)
	put(&w, "a.odin", "package p\ntarget :: proc() {}\ntalker :: proc() {\n\t// never call target() here\n\tsay(\"target() is off\")\n}\n")
	update(&w)
	testing.expect_value(t, look(&w, "target", "p.target", "a.odin").callers, 0)
}

@(test)
links_do_not_depend_on_file_order :: proc(t: ^testing.T) {
	w := world("order"); defer world_end(&w)
	put(&w, "a_first.odin", "package p\nasker :: proc() { answer() }\n")
	put(&w, "b_later.odin", "package p\nanswer :: proc() {}\n")
	update(&w)
	testing.expect(t, look(&w, "answer", "p.answer", "b_later.odin").callers == 1, "a call to a file indexed later is lost")
	// the definition moves to another file: the caller is untouched, the link must follow
	put(&w, "b_later.odin", "package p\nother :: proc() {}\n")
	put(&w, "c_new.odin", "package p\nanswer :: proc() {}\n")
	update(&w)
	testing.expect(t, look(&w, "answer", "p.answer", "c_new.odin").callers == 1, "the link did not follow the definition")
}

@(test)
repeated_names_in_one_file_are_all_kept :: proc(t: ^testing.T) {
	w := world("repeat"); defer world_end(&w)
	put(&w, "a.rs", "struct A;\nstruct B;\nimpl A {\n    pub fn build(x: u8) -> A { A }\n}\nimpl B {\n    pub fn build(y: u16) -> B { B }\n}\n")
	update(&w)
	testing.expect_value(t, look(&w, "build", "root.build", "a.rs").count, 2)
}

@(test)
the_exact_name_comes_first :: proc(t: ^testing.T) {
	w := world("exact"); defer world_end(&w)
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, "package p\nquiet_one :: proc() {}\n")
	for i in 0 ..< 15 do fmt.sbprintf(&b, "loud_%d :: proc() {{ quiet := 1 }}\n", i)
	for i in 0 ..< 20 {
		fmt.sbprintf(&b, "caller_%d :: proc() {{", i)
		for j in 0 ..< 15 do fmt.sbprintf(&b, " loud_%d();", j)
		strings.write_string(&b, " }\n")
	}
	put(&w, "a.odin", strings.to_string(b))
	update(&w)
	testing.expect_value(t, look(&w, "quiet_one", "p.quiet_one", "a.odin").rank, 0)
}

@(test)
a_locked_file_is_not_a_deleted_file :: proc(t: ^testing.T) {
	w := world("locked"); defer world_end(&w)
	put(&w, "a.odin", "package p\nstay :: proc() {}\n")
	update(&w)
	h := win.CreateFileW(win.utf8_to_wstring(fmt.tprintf(`%s\tree\a.odin`, w.dir)), win.GENERIC_READ, 0, nil, win.OPEN_EXISTING, 0, nil)
	testing.expect(t, h != win.INVALID_HANDLE_VALUE)
	n := update(&w)
	win.CloseHandle(h)
	testing.expect_value(t, n, 0)
	testing.expect(t, look(&w, "stay", "p.stay", "a.odin").rank == 0)
}

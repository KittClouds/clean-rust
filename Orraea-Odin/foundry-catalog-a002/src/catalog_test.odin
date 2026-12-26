package foundry_catalog_a002

import "core:os"
import "core:testing"
import ing "../../pharos-ingest/src"

ensure_dir :: proc(p: string) {
	if !os.exists(p) do _ = os.make_directory(p)
}

@(test)
test_fdr02_dedup_watch_and_incremental_journal :: proc(t: ^testing.T) {
	base := "C:\\foundry-catalog-a002-test-tmp"
	ensure_dir(base)
	defer os.remove_all(base)

	vault_dir := "C:\\foundry-catalog-a002-test-tmp\\vault"
	wt1_dir   := "C:\\foundry-catalog-a002-test-tmp\\wt1"
	wt2_dir   := "C:\\foundry-catalog-a002-test-tmp\\wt2"
	ensure_dir(wt1_dir)
	ensure_dir(wt2_dir)

	// Write identical content into wt1 and wt2, plus a git HEAD in wt1
	git_dir := "C:\\foundry-catalog-a002-test-tmp\\wt1\\.git"
	refs_dir := "C:\\foundry-catalog-a002-test-tmp\\wt1\\.git\\refs\\heads"
	ensure_dir(git_dir)
	ensure_dir("C:\\foundry-catalog-a002-test-tmp\\wt1\\.git\\refs")
	ensure_dir(refs_dir)
	_ = os.write_entire_file("C:\\foundry-catalog-a002-test-tmp\\wt1\\.git\\HEAD", transmute([]u8)string("ref: refs/heads/main\n"))
	_ = os.write_entire_file("C:\\foundry-catalog-a002-test-tmp\\wt1\\.git\\refs\\heads\\main", transmute([]u8)string("deadbeef1234\n"))

	src_a := "package demo\nadd_one :: proc(x: int) -> int { return x + 1 }\n"
	_ = os.write_entire_file("C:\\foundry-catalog-a002-test-tmp\\wt1\\main.odin", transmute([]u8)src_a)
	_ = os.write_entire_file("C:\\foundry-catalog-a002-test-tmp\\wt2\\main.odin", transmute([]u8)src_a)

	cs, ok := catalog_init(vault_dir)
	testing.expect(t, ok && cs != nil, "catalog_init")
	defer catalog_destroy(cs)

	wt1, ok1 := catalog_register_worktree(cs, "demo", wt1_dir, 0x01, true)
	wt2, ok2 := catalog_register_worktree(cs, "demo", wt2_dir, 0x02, false)
	testing.expect(t, ok1 && ok2, "register worktrees")
	testing.expect(t, cs.worktrees[0].git_branch == "main", "git branch parsed")
	testing.expect(t, cs.worktrees[0].git_head_sha == "deadbeef1234", "git sha parsed")

	g1, cj1, sok1 := catalog_scan_worktree(cs, wt1)
	defer change_journal_destroy(&cj1)
	testing.expect(t, sok1 && g1 == 1 && len(cj1.entries) == 1 && cj1.entries[0].kind == .Added, "scan wt1")

	g2, cj2, sok2 := catalog_scan_worktree(cs, wt2)
	defer change_journal_destroy(&cj2)
	testing.expect(t, sok2 && g2 == 2 && len(cj2.entries) == 1, "scan wt2")
	testing.expectf(t, cs.unique_blobs == 1 && cs.dedup_hits == 1, "expected 1 unique blob & 1 dedup hit, got %d/%d", cs.unique_blobs, cs.dedup_hits)

	// Re-scan wt1 unchanged -> 0 entries
	_, cj_noop, sok_n := catalog_scan_worktree(cs, wt1)
	defer change_journal_destroy(&cj_noop)
	testing.expect(t, sok_n && len(cj_noop.entries) == 0, "unchanged scan produces 0 entries")

	// Modify 1 file in wt1 -> watcher triggers + Change_Journal emits ONLY 1 Modified entry
	src_b := "package demo\nadd_one :: proc(x: int) -> int { return x + 2 }\n"
	_ = os.write_entire_file("C:\\foundry-catalog-a002-test-tmp\\wt1\\main.odin", transmute([]u8)src_b)

	changed, _, cj_w := catalog_watch_poll(cs, wt1, 50)
	defer change_journal_destroy(&cj_w)
	testing.expect(t, changed && len(cj_w.entries) == 1 && cj_w.entries[0].kind == .Modified, "watch poll detects 1 modified file")

	// Verify BC0 readback matches new content
	rd, rok := catalog_read_verified(cs, cj_w.entries[0].vault_rev_id)
	defer delete(rd)
	testing.expect(t, rok && string(rd) == src_b, "verified BC0 readback matches")

	// Verify emit to pharos-ingest
	muts := make([dynamic]ing.Source_Mutation, 0, 4)
	bufs := make([dynamic][]u8, 0, 4)
	defer {
		for b in bufs do delete(b)
		delete(bufs)
		delete(muts)
	}
	catalog_emit_to_ingest(cs, &cj_w, &muts, &bufs)
	testing.expect(t, len(muts) == 1 && muts[0].acl_mask == 0x01, "emit to pharos-ingest")
	free_all(context.temp_allocator)
}

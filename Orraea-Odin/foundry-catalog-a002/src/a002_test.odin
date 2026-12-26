package foundry_catalog_a002

import "core:fmt"
import "core:os"
import "core:testing"
import win "core:sys/windows"

foreign import kernel32 "system:Kernel32.lib"
@(default_calling_convention = "system", private = "file")
foreign kernel32 {
	SetFileTime :: proc(h: win.HANDLE, created, accessed, written: ^win.FILETIME) -> win.BOOL ---
}

@(private = "file")
BASE :: `C:\foundry-target\catalog-a002-scan`

@(private = "file")
path :: proc(i: int) -> string {return fmt.tprintf(`%s\tree\%sf%d.odin`, BASE, i % 2 == 0 ? `sub\` : ``, i)}

@(private = "file")
set_time :: proc(p: string, at: i64) {
	h := win.CreateFileW(win.utf8_to_wstring(p), win.FILE_WRITE_ATTRIBUTES, 0, nil, win.OPEN_EXISTING, 0, nil)
	defer win.CloseHandle(h)
	ft := win.FILETIME{dwLowDateTime = win.DWORD(u64(at) & 0xFFFFFFFF), dwHighDateTime = win.DWORD(u64(at) >> 32)}
	SetFileTime(h, nil, nil, &ft)
}

@(test)
test_scan_reads_only_what_changed :: proc(t: ^testing.T) {
	MINUTE :: i64(60 * 10_000_000)
	os.remove_all(BASE)
	ensure_dir(`C:\foundry-target`)
	ensure_dir(BASE)
	ensure_dir(BASE + `\tree`)
	ensure_dir(BASE + `\tree\sub`)
	defer os.remove_all(BASE)
	N :: 300 // more than one batch
	for i in 0 ..< N {
		_ = os.write_entire_file(path(i), transmute([]u8)fmt.tprintf("package a\nx%d :: 1\n", i / 3)) // three files alike
		set_time(path(i), now_ticks() - 60 * MINUTE)
	}
	cs, ok := catalog_init(BASE + `\vault`)
	testing.expect(t, ok)
	defer catalog_destroy(cs)
	wt, _ := catalog_register_worktree(cs, "a", BASE + `\tree`, 1, false)
	scan :: proc(cs: ^Catalog_Store, wt: Worktree_Id) -> (entries: int, read: int) {
		before := cs.files_read
		_, cj, _ := catalog_scan_worktree(cs, wt)
		defer change_journal_destroy(&cj)
		return len(cj.entries), int(cs.files_read - before)
	}
	n, read := scan(cs, wt)
	testing.expect_value(t, n, N)
	testing.expect_value(t, read, N)
	testing.expect_value(t, cs.unique_blobs, 100)
	for f in cs.files {
		data, rok := catalog_read_verified(cs, f.vault_rev_id, context.temp_allocator)
		testing.expect(t, rok && u64(len(data)) == f.byte_len)
	}
	n, read = scan(cs, wt)
	testing.expect(t, n == 0 && read == 0, "a scan with nothing to do opened files")

	// touched but not changed: read once, not reported, then trusted again
	set_time(path(5), now_ticks() - 30 * MINUTE)
	n, read = scan(cs, wt)
	testing.expect(t, n == 0 && read == 1)
	n, read = scan(cs, wt)
	testing.expect(t, n == 0 && read == 0)

	// two edits of the same length and the same time, with a scan between them
	at := now_ticks()
	_ = os.write_entire_file(path(7), transmute([]u8)string("package a\ny :: 1\n"))
	set_time(path(7), at)
	n, _ = scan(cs, wt)
	testing.expect_value(t, n, 1)
	_ = os.write_entire_file(path(7), transmute([]u8)string("package a\ny :: 2\n"))
	set_time(path(7), at)
	n, _ = scan(cs, wt)
	testing.expect_value(t, n, 1)

	os.remove(path(8))
	n, _ = scan(cs, wt)
	testing.expect_value(t, n, 1)
	free_all(context.temp_allocator)
}

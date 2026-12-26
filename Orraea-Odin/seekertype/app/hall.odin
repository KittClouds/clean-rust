package main

// Hall of Chronicles (R08 shell/hall.rs): the story's chapters as they live in the local
// Foxglove store, reached through the pinned `phoenix_hall_store.exe` stdio bridge
// (`phoenix.hall.request/v1`: catalog, open, commit, history). A chapter opens into the
// editor bound to its book revision and SHA-256; Save commits a new book revision with
// both as preconditions. Writes need the owner's opt-in (--hall-owner-writes or
// PHOENIX_HALL_LOCAL_OWNER_WRITES); without it the store is read only and edits stay
// as a local recovery draft (R08 `phoenix.hall.recovery/v1`) until saved or discarded.

import "core:crypto"
import "core:crypto/sha2"
import "core:encoding/json"
import "core:fmt"
import "core:mem/virtual"
import "core:os"
import "core:path/filepath"
import "core:strings"
import win "core:sys/windows"
import core "../core"
import gx "../gfx"

HALL_REQUEST_SCHEMA :: "phoenix.hall.request/v1"
HALL_LIVE_BRIDGE :: `C:\phoenix-bin\orraenix-r08-live\phoenix_hall_store.exe`
HALL_MAX_SOURCE_BYTES :: 1024 * 1024
HALL_TIMEOUT_MS :: 30_000

Hall_Variant :: struct {
	index:    u64,
	title:    string,
	byte_len: u64,
	sha256:   string,
}

Hall_Chapter :: struct {
	key:      string,
	title:    string,
	status:   string,
	variants: []Hall_Variant,
}

Hall_Book :: struct {
	book_id:  string,
	title:    string,
	note_id:  string,
	revision: u64,
	chapters: []Hall_Chapter,
}

Hall_Series :: struct {
	series_id: string,
	title:     string,
	books:     []Hall_Book,
}

Hall_Revision :: struct {
	book_revision: u64,
	byte_len:      u64,
}

// The open chapter. Strings live in Hall.bind_arena.
Hall_Binding :: struct {
	series_id, series_title, book_id, book_title, book_note_id: string,
	book_revision: u64,
	chapter_key:   string,
	variant_index: u64,
	title:         string,
	sha256:        string,
	base_text:     string, // as the store returned it (CRLF kept)
	crlf:          bool,
}

Hall_Mode :: enum u8 {Read_Only, Owner_Writes, Fixture}

Hall :: struct {
	open:          bool, // the sidebar shows the Hall
	cat_arena:     virtual.Arena,
	bind_arena:    virtual.Arena,
	hist_arena:    virtual.Arena,
	arenas_ok:     bool,
	series:        []Hall_Series,
	loaded:        bool,
	sel_series:    int,
	sel_book:      int,
	active:        bool,
	bind:          Hall_Binding,
	history:       []Hall_Revision,
	status_buf:    [320]u8,
	status_n:      int,
	status_error:  bool,
	exe:           string, // resolved bridge path (owned)
	pin:           string, // "pinned", "unpinned" or a refusal
	pin_ok:        bool,
	pin_checked:   bool,
	force_writes:  bool, // --hall-owner-writes
	recovery_rev:  u64, // editor revision last written as a recovery draft
	scroll:        f32,
	restored_last: bool,
}

hall_mode :: proc(a: ^App) -> Hall_Mode {
	if os.get_env("PHOENIX_HALL_FIXTURE_DATA_DIR", context.temp_allocator) != "" do return .Fixture
	if a.hall.force_writes || os.get_env("PHOENIX_HALL_LOCAL_OWNER_WRITES", context.temp_allocator) != "" do return .Owner_Writes
	return .Read_Only
}

hall_status :: proc(a: ^App, msg: string, error := false) {
	h := &a.hall
	h.status_n = copy(h.status_buf[:], msg)
	h.status_error = error
}

hall_status_text :: proc(a: ^App) -> string {
	return string(a.hall.status_buf[:a.hall.status_n])
}

hall_init :: proc(a: ^App) {
	h := &a.hall
	h.arenas_ok = virtual.arena_init_growing(&h.cat_arena) == nil && virtual.arena_init_growing(&h.bind_arena) == nil && virtual.arena_init_growing(&h.hist_arena) == nil
	hall_status(a, "Hall is not connected. Select Hall to load the catalog.")
}

hall_destroy :: proc(a: ^App) {
	h := &a.hall
	if h.arenas_ok {
		virtual.arena_destroy(&h.cat_arena)
		virtual.arena_destroy(&h.bind_arena)
		virtual.arena_destroy(&h.hist_arena)
	}
	delete(h.exe)
}

// ------------------------------------------------------------------ bridge

@(private = "file")
hex :: proc(b: []u8, allocator := context.temp_allocator) -> string {
	DIG := "0123456789abcdef"
	out := make([]u8, len(b) * 2, allocator)
	for v, i in b {
		out[2 * i] = DIG[v >> 4]
		out[2 * i + 1] = DIG[v & 15]
	}
	return string(out)
}

@(private = "file")
sha256_hex :: proc(data: []u8, allocator := context.temp_allocator) -> string {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, data)
	sum: [32]u8
	sha2.final(&ctx, sum[:])
	return hex(sum[:], allocator)
}

// Finds the bridge and, when its folder carries the R08 launcher's pins.json, checks
// the executable against its pinned SHA-256 (once per session).
@(private = "file")
hall_resolve_bridge :: proc(a: ^App) -> bool {
	h := &a.hall
	if h.pin_checked do return h.pin_ok
	h.pin_checked = true
	exe := os.get_env("PHOENIX_HALL_STORE_EXE", context.temp_allocator)
	if exe == "" {
		self_dir := filepath.dir(os.args[0])
		sib, _ := filepath.join({self_dir, "phoenix_hall_store.exe"}, context.temp_allocator)
		exe = os.exists(sib) ? sib : HALL_LIVE_BRIDGE
	}
	if !filepath.is_abs(exe) || !os.is_file(exe) {
		h.pin = "Hall store bridge not found"
		return false
	}
	h.exe = strings.clone(exe)
	pins_path, _ := filepath.join({filepath.dir(exe), "pins.json"}, context.temp_allocator)
	pins_data, perr := os.read_entire_file(pins_path, context.temp_allocator)
	if perr != nil {
		h.pin, h.pin_ok = "unpinned", true
		return true
	}
	Pin :: struct {
		Path: string,
		Hash: string,
	}
	pins: []Pin
	if json.unmarshal(pins_data, &pins, allocator = context.temp_allocator) != nil {
		h.pin = "Hall bridge pins.json is unreadable"
		return false
	}
	for p in pins {
		if !strings.equal_fold(p.Path, exe) do continue
		data, rerr := os.read_entire_file(exe, context.temp_allocator)
		if rerr != nil {
			h.pin = "Hall bridge is unreadable"
			return false
		}
		if !strings.equal_fold(sha256_hex(data), p.Hash) {
			h.pin = "Hall bridge does not match its pinned SHA-256"
			return false
		}
		h.pin, h.pin_ok = "pinned", true
		return true
	}
	h.pin, h.pin_ok = "unpinned", true
	return true
}

@(private = "file")
inheritable_file :: proc(path: string, write: bool) -> win.HANDLE {
	sa := win.SECURITY_ATTRIBUTES{nLength = size_of(win.SECURITY_ATTRIBUTES), bInheritHandle = true}
	w := win.utf8_to_wstring(path, context.temp_allocator)
	if write do return win.CreateFileW(w, win.GENERIC_WRITE, win.FILE_SHARE_READ, &sa, win.CREATE_ALWAYS, win.FILE_ATTRIBUTE_TEMPORARY, nil)
	return win.CreateFileW(w, win.GENERIC_READ, win.FILE_SHARE_READ, &sa, win.OPEN_EXISTING, win.FILE_ATTRIBUTE_NORMAL, nil)
}

// One request/response exchange. Each call runs the bridge once with no console window;
// stdin/stdout go through short-lived files in <ws>/.seekertype/hall (deleted after).
// `request` is the JSON of the request object. Returns the raw response bytes.
@(private = "file")
hall_exec :: proc(a: ^App, request: []u8) -> (response: []u8, err: string) {
	if !hall_resolve_bridge(a) do return nil, a.hall.pin
	dir, _ := filepath.join({a.ws.root, core.META_DIR, "hall"}, context.temp_allocator)
	if !os.exists(dir) do _ = os.make_directory_all(dir)
	nonce: [8]u8
	crypto.rand_bytes(nonce[:])
	tag := hex(nonce[:])
	req_path, _ := filepath.join({dir, fmt.tprintf("req-%s.json", tag)}, context.temp_allocator)
	out_path, _ := filepath.join({dir, fmt.tprintf("out-%s.json", tag)}, context.temp_allocator)
	err_path, _ := filepath.join({dir, fmt.tprintf("err-%s.txt", tag)}, context.temp_allocator)
	defer {
		_ = os.remove(req_path)
		_ = os.remove(out_path)
		_ = os.remove(err_path)
	}
	envelope := strings.concatenate({`{"schema":"` + HALL_REQUEST_SCHEMA + `","request":`, string(request), "}\n"}, context.temp_allocator)
	if os.write_entire_file(req_path, transmute([]u8)envelope) != nil do return nil, "could not stage the Hall request"
	hin := inheritable_file(req_path, false)
	hout := inheritable_file(out_path, true)
	herr := inheritable_file(err_path, true)
	defer {
		if hin != win.INVALID_HANDLE_VALUE do win.CloseHandle(hin)
		if hout != win.INVALID_HANDLE_VALUE do win.CloseHandle(hout)
		if herr != win.INVALID_HANDLE_VALUE do win.CloseHandle(herr)
	}
	if hin == win.INVALID_HANDLE_VALUE || hout == win.INVALID_HANDLE_VALUE || herr == win.INVALID_HANDLE_VALUE do return nil, "could not open the Hall pipes"
	cmd := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&cmd, `"%s"`, a.hall.exe)
	switch hall_mode(a) {
	case .Fixture:
		fmt.sbprintf(&cmd, ` --fixture-data-dir "%s"`, os.get_env("PHOENIX_HALL_FIXTURE_DATA_DIR", context.temp_allocator))
	case .Owner_Writes:
		strings.write_string(&cmd, " --local-owner-writes")
	case .Read_Only:
	}
	si := win.STARTUPINFOW{cb = size_of(win.STARTUPINFOW), dwFlags = win.STARTF_USESTDHANDLES, hStdInput = hin, hStdOutput = hout, hStdError = herr}
	pi: win.PROCESS_INFORMATION
	CREATE_NO_WINDOW :: 0x08000000
	if !win.CreateProcessW(nil, win.utf8_to_wstring(strings.to_string(cmd), context.temp_allocator), nil, nil, true, CREATE_NO_WINDOW, nil, nil, &si, &pi) {
		return nil, "could not start the Hall store bridge"
	}
	defer {
		win.CloseHandle(pi.hThread)
		win.CloseHandle(pi.hProcess)
	}
	if win.WaitForSingleObject(pi.hProcess, HALL_TIMEOUT_MS) != win.WAIT_OBJECT_0 {
		win.TerminateProcess(pi.hProcess, 1)
		_ = win.WaitForSingleObject(pi.hProcess, 2000)
		return nil, "Hall store bridge timed out"
	}
	code: win.DWORD
	win.GetExitCodeProcess(pi.hProcess, &code)
	win.CloseHandle(hout)
	hout = win.INVALID_HANDLE_VALUE
	win.CloseHandle(herr)
	herr = win.INVALID_HANDLE_VALUE
	out, rerr := os.read_entire_file(out_path, context.temp_allocator)
	if code != 0 || rerr != nil {
		diag, _ := os.read_entire_file(err_path, context.temp_allocator)
		d := strings.trim_space(string(diag))
		if len(d) > 160 do d = d[:160]
		return nil, fmt.tprintf("Hall store bridge failed%s%s", d == "" ? "" : " · ", d)
	}
	return out, ""
}

// Runs a request and unmarshals `result` into T (allocated in `alloc`).
@(private = "file")
hall_rpc :: proc(a: ^App, request: []u8, $T: typeid, alloc := context.temp_allocator) -> (result: T, err: string) {
	raw, e := hall_exec(a, request)
	if e != "" do return {}, e
	Envelope :: struct {
		ok:     bool,
		error:  string,
		result: T,
	}
	env: Envelope
	if json.unmarshal(raw, &env, allocator = alloc) != nil do return {}, "Hall store returned invalid JSON"
	if !env.ok do return {}, env.error != "" ? env.error : "Hall store request was refused"
	return env.result, ""
}

@(private = "file")
marshal :: proc(v: any) -> []u8 {
	data, _ := json.marshal(v, allocator = context.temp_allocator)
	return data
}

// ------------------------------------------------------------------ catalog

hall_series_label :: proc(title: string) -> string {
	return strings.trim_suffix(title, " (working label; official series title not supplied)")
}

hall_refresh_catalog :: proc(a: ^App) {
	h := &a.hall
	if !h.arenas_ok do return
	Catalog :: struct {
		series: []Hall_Series,
	}
	free_all(virtual.arena_allocator(&h.cat_arena))
	h.series, h.loaded = nil, false
	cat, err := hall_rpc(a, marshal(struct {
		action: string,
	}{"catalog"}), Catalog, virtual.arena_allocator(&h.cat_arena))
	if err != "" {
		hall_status(a, fmt.tprintf("Hall unavailable · %s", err), true)
		return
	}
	h.series, h.loaded = cat.series, true
	if h.sel_series >= len(h.series) do h.sel_series = 0
	if h.sel_series < len(h.series) && h.sel_book >= len(h.series[h.sel_series].books) do h.sel_book = 0
	dirty := h.active && a.ed.dirty
	hall_status(a, dirty ? "Unsaved draft retained · Hall catalog refreshed." : "Hall catalog loaded from the local authorized store.")
}

@(private = "file")
cur_book :: proc(a: ^App) -> ^Hall_Book {
	h := &a.hall
	if h.sel_series >= len(h.series) do return nil
	s := &h.series[h.sel_series]
	if h.sel_book >= len(s.books) do return nil
	return &s.books[h.sel_book]
}

// Shows the Hall in the sidebar; on first open, reopens the last chapter (R08).
hall_show :: proc(a: ^App) {
	h := &a.hall
	a.sidebar_open = true
	h.open = true
	a.side.naming = .None
	hall_refresh_catalog(a)
	if h.restored_last || !h.loaded || h.active do return
	h.restored_last = true
	Selection :: struct {
		series_id, book_id, book_note_id, chapter_key: string,
		variant_index: u64,
	}
	data, err := os.read_entire_file(selection_path(a), context.temp_allocator)
	if err != nil do return
	sel: Selection
	if json.unmarshal(data, &sel, allocator = context.temp_allocator) != nil do return
	for s, si in h.series do if s.series_id == sel.series_id {
		for b, bi in s.books do if b.book_id == sel.book_id && b.note_id == sel.book_note_id {
			h.sel_series, h.sel_book = si, bi
			hall_open_chapter(a, sel.chapter_key, sel.variant_index)
			return
		}
	}
}

// ------------------------------------------------------------------ open / save

@(private = "file")
selection_path :: proc(a: ^App) -> string {
	p, _ := filepath.join({a.ws.root, core.META_DIR, "hall-selection.json"}, context.temp_allocator)
	return p
}

@(private = "file")
recovery_path :: proc(a: ^App, b: ^Hall_Binding) -> string {
	key := fmt.tprintf("%s\x00%s\x00%d", b.book_note_id, b.chapter_key, b.variant_index)
	p, _ := filepath.join({a.ws.root, core.META_DIR, "hall-recovery", fmt.tprintf("%s.json", sha256_hex(transmute([]u8)key)[:32])}, context.temp_allocator)
	return p
}

Hall_Recovery :: struct {
	schema:        string,
	book_note_id:  string,
	book_revision: u64,
	chapter_key:   string,
	variant_index: u64,
	base_sha256:   string,
	text:          string,
}

@(private = "file")
read_recovery :: proc(a: ^App, b: ^Hall_Binding) -> (text: string, ok: bool) {
	data, err := os.read_entire_file(recovery_path(a, b), context.temp_allocator)
	if err != nil || len(data) > HALL_MAX_SOURCE_BYTES + 64 * 1024 do return
	r: Hall_Recovery
	if json.unmarshal(data, &r, allocator = context.temp_allocator) != nil do return
	if r.schema != "phoenix.hall.recovery/v1" || r.book_note_id != b.book_note_id || r.book_revision != b.book_revision || r.chapter_key != b.chapter_key || r.variant_index != b.variant_index || r.base_sha256 != b.sha256 do return
	return r.text, true
}

@(private = "file")
remove_recovery :: proc(a: ^App) {
	_ = os.remove(recovery_path(a, &a.hall.bind))
}

// The editor's text in the store's line endings.
@(private = "file")
editor_text :: proc(a: ^App) -> string {
	text := core.editor_markdown_persisted(&a.ed, context.temp_allocator)
	if a.hall.bind.crlf {
		lf, _ := strings.replace_all(text, "\r\n", "\n", context.temp_allocator)
		text, _ = strings.replace_all(lf, "\n", "\r\n", context.temp_allocator)
	}
	return text
}

// Writes the unsaved chapter as a local recovery draft (autosave / close / note switch).
hall_write_recovery :: proc(a: ^App) -> bool {
	h := &a.hall
	if !h.active || !a.ed.dirty do return true
	if h.recovery_rev == a.ed.doc.revision do return true
	text := editor_text(a)
	if len(text) > HALL_MAX_SOURCE_BYTES {
		hall_status(a, "Unsaved draft · recovery refused · chapter exceeds 1 MiB", true)
		return false
	}
	b := &h.bind
	path := recovery_path(a, b)
	_ = os.make_directory_all(filepath.dir(path))
	data := marshal(Hall_Recovery{"phoenix.hall.recovery/v1", b.book_note_id, b.book_revision, b.chapter_key, b.variant_index, b.sha256, text})
	if !core.write_atomic(path, data) {
		hall_status(a, "Unsaved draft · recovery write failed", true)
		return false
	}
	h.recovery_rev = a.ed.doc.revision
	hall_status(a, "Unsaved draft · recovery copy written locally")
	return true
}

@(private = "file")
load_into_editor :: proc(a: ^App, text: string, dirty: bool) {
	b := &a.hall.bind
	tts_stop(a)
	content := text
	if b.crlf do content, _ = strings.replace_all(text, "\r\n", "\n", context.temp_allocator)
	core.editor_load(&a.ed, content)
	if dirty do a.ed.dirty = true
	a.hall.recovery_rev = 0
	a.lease = core.Document_Lease{rel = "", revision = b.book_revision, valid = true}
	copy(a.lease.content_hash[:], transmute([]u8)b.sha256)
	a.note = -1
	save_state_reset(a)
	a.tts.ended = .None
	a.view.scroll = 0
	a.analytics.stale = true
	project_entities(a)
	a.paint_gen += 1
	invalidate(a)
}

Hall_Open_Result :: struct {
	text:          string,
	title:         string,
	sha256:        string,
	byte_len:      u64,
	book_revision: u64,
}

hall_open_chapter :: proc(a: ^App, key: string, variant: u64) -> bool {
	h := &a.hall
	if a.ed.dirty && a.lease.valid {
		if h.active {
			hall_write_recovery(a)
			hall_status(a, "Save or discard the current chapter draft before opening another.", true)
			return false
		}
		if !save_note(a, false) {
			hall_status(a, "The open note could not be saved; chapter not opened.", true)
			return false
		}
	}
	book := cur_book(a)
	if book == nil {
		hall_status(a, "No Hall book is selected.", true)
		return false
	}
	s := &h.series[h.sel_series]
	rec, err := hall_rpc(a, marshal(struct {
		action:          string,
		book_note_id:    string,
		book_revision:   u64,
		chapter_key:     string,
		variant_index:   u64,
		require_current: bool,
	}{"open", book.note_id, book.revision, key, variant, true}), Hall_Open_Result)
	if err != "" {
		hall_status(a, fmt.tprintf("Open refused · %s", err), true)
		return false
	}
	free_all(virtual.arena_allocator(&h.bind_arena))
	free_all(virtual.arena_allocator(&h.hist_arena))
	h.history = nil
	al := virtual.arena_allocator(&h.bind_arena)
	h.bind = Hall_Binding{
		series_id     = strings.clone(s.series_id, al),
		series_title  = strings.clone(s.title, al),
		book_id       = strings.clone(book.book_id, al),
		book_title    = strings.clone(book.title, al),
		book_note_id  = strings.clone(book.note_id, al),
		book_revision = book.revision,
		chapter_key   = strings.clone(key, al),
		variant_index = variant,
		title         = strings.clone(rec.title != "" ? rec.title : key, al),
		sha256        = strings.clone(rec.sha256, al),
		base_text     = strings.clone(rec.text, al),
		crlf          = strings.contains(rec.text, "\r\n"),
	}
	h.active = true
	tiles_uncover(a)
	if draft, ok := read_recovery(a, &h.bind); ok {
		load_into_editor(a, draft, true)
		h.recovery_rev = a.ed.doc.revision // already on disk
		hall_status(a, "Recovered local draft · save to commit or discard to restore the source.")
	} else {
		load_into_editor(a, h.bind.base_text, false)
		hall_status(a, fmt.tprintf("Opened %s / %s · revision %d · %d bytes", h.bind.book_title, key, h.bind.book_revision, rec.byte_len))
	}
	b := &h.bind
	_ = os.write_entire_file(selection_path(a), marshal(struct {
		schema, series_id, book_id, book_note_id, chapter_key: string,
		variant_index: u64,
	}{"phoenix.hall.selection/v1", b.series_id, b.book_id, b.book_note_id, b.chapter_key, b.variant_index}))
	return true
}

// Leaves the Hall chapter for a workspace note. Unsaved edits stay as a recovery draft.
hall_release :: proc(a: ^App) -> bool {
	h := &a.hall
	if !h.active do return true
	if a.ed.dirty {
		hall_write_recovery(a)
		hall_status(a, "Save or discard the current chapter draft before switching.", true)
		set_status(a, "SWITCH BLOCKED / HALL CHAPTER HAS UNSAVED CHANGES", true)
		return false
	}
	h.active = false
	a.lease = {}
	save_state_reset(a)
	return true
}

// Ctrl+S / Save. Commits a new book revision, bound to the revision and SHA-256 opened.
hall_save :: proc(a: ^App, announce: bool) -> bool {
	h := &a.hall
	if !h.active do return false
	if !announce do return hall_write_recovery(a) // autosave / close: recovery only
	b := &h.bind
	text := editor_text(a)
	if len(text) > HALL_MAX_SOURCE_BYTES {
		hall_status(a, "Save refused · chapter exceeds the 1 MiB Hall limit.", true)
		return false
	}
	if text == b.base_text {
		core.editor_mark_saved(&a.ed)
		save_state_reset(a)
		remove_recovery(a)
		hall_status(a, fmt.tprintf("Saved · source revision %d is unchanged", b.book_revision))
		invalidate(a)
		return true
	}
	if hall_mode(a) == .Read_Only {
		hall_write_recovery(a)
		hall_status(a, "Read only · draft kept locally. Launch with --hall-owner-writes to save to Foxglove.", true)
		a.save.block = .Hall_Read_Only
		set_status(a, "HALL READ ONLY / DRAFT KEPT LOCALLY", true, 6000)
		return false
	}
	op: [16]u8
	crypto.rand_bytes(op[:])
	Receipt :: struct {
		book_revision: u64,
		sha256:        string,
		byte_len:      u64,
	}
	rc, err := hall_rpc(a, marshal(struct {
		action:                 string,
		operation_id:           string,
		book_note_id:           string,
		expected_book_revision: u64,
		chapter_key:            string,
		variant_index:          u64,
		title:                  string,
		expected_sha256:        string,
		text:                   string,
	}{"commit", strings.concatenate({"phoenix-", hex(op[:])}, context.temp_allocator), b.book_note_id, b.book_revision, b.chapter_key, b.variant_index, b.title, b.sha256, text}), Receipt)
	if err != "" {
		hall_write_recovery(a)
		hall_status(a, fmt.tprintf("Save blocked · draft retained · %s", err), true)
		a.save.block = .Hall_Blocked
		set_status(a, "HALL SAVE BLOCKED / DRAFT RETAINED", true, 6000)
		return false
	}
	al := virtual.arena_allocator(&h.bind_arena)
	remove_recovery(a)
	b.book_revision = rc.book_revision != 0 ? rc.book_revision : b.book_revision
	b.sha256 = strings.clone(rc.sha256, al)
	b.base_text = strings.clone(text, al)
	core.editor_mark_saved(&a.ed)
	save_state_reset(a)
	a.lease.revision = b.book_revision
	a.lease.content_hash = {}
	copy(a.lease.content_hash[:], transmute([]u8)b.sha256)
	h.history = nil
	keep := strings.clone(fmt.tprintf("Saved · revision %d · %d bytes", b.book_revision, rc.byte_len), context.temp_allocator)
	hall_refresh_catalog(a)
	hall_status(a, keep)
	set_status(a, fmt.tprintf("SAVED TO FOXGLOVE / BOOK REV %d", b.book_revision))
	invalidate(a)
	return true
}

hall_discard :: proc(a: ^App) {
	h := &a.hall
	if !h.active do return
	remove_recovery(a)
	load_into_editor(a, h.bind.base_text, false)
	hall_status(a, fmt.tprintf("Draft discarded · restored source revision %d", h.bind.book_revision))
}

hall_load_history :: proc(a: ^App) {
	h := &a.hall
	if !h.active do return
	b := &h.bind
	History :: struct {
		revisions: []Hall_Revision,
	}
	free_all(virtual.arena_allocator(&h.hist_arena))
	hist, err := hall_rpc(a, marshal(struct {
		action, book_note_id, chapter_key: string,
		variant_index: u64,
	}{"history", b.book_note_id, b.chapter_key, b.variant_index}), History, virtual.arena_allocator(&h.hist_arena))
	if err != "" {
		hall_status(a, fmt.tprintf("History unavailable · %s", err), true)
		return
	}
	h.history = hist.revisions
	hall_status(a, fmt.tprintf("%d saved revisions", len(h.history)))
}

hall_restore :: proc(a: ^App, revision: u64) {
	h := &a.hall
	if !h.active do return
	if a.ed.dirty {
		hall_status(a, "Save or discard the current draft before restoring history.", true)
		return
	}
	b := &h.bind
	rec, err := hall_rpc(a, marshal(struct {
		action:          string,
		book_note_id:    string,
		book_revision:   u64,
		chapter_key:     string,
		variant_index:   u64,
		require_current: bool,
	}{"open", b.book_note_id, revision, b.chapter_key, b.variant_index, false}), Hall_Open_Result)
	if err != "" {
		hall_status(a, fmt.tprintf("History restore refused · %s", err), true)
		return
	}
	load_into_editor(a, rec.text, true)
	hall_write_recovery(a)
	hall_status(a, fmt.tprintf("History revision %d loaded as a local draft · save to create a new revision", revision))
}

// ------------------------------------------------------------------ sidebar

// Paints the Hall below the sidebar header; returns nothing (zones registered).
paint_hall :: proc(a: ^App, top, bottom: f32) {
	g := &a.gfx
	h := &a.hall
	W: f32 = a.layout.side_w - 1
	// header
	gx.fill_rect(g, 0, 0, W, HEADER_H, 0x0b2922, 0.35)
	gx.fill_rect(g, 0, HEADER_H - 1, W, 1, BORDER)
	_, th := gx.measure_text(g, .UI_Small, "HALL OF CHRONICLES")
	gx.draw_text(g, .UI_Small, "HALL OF CHRONICLES", 14, (HEADER_H - th) / 2, TEXT_MUTED)
	rw, _ := gx.measure_text(g, .UI, "Refresh")
	fw, _ := gx.measure_text(g, .UI, "Files")
	rx := W - 10 - (rw + 20)
	button(a, .Hall_Refresh, "Refresh", rx, 9, 26, false, 0, .UI)
	button(a, .Hall_Files, "Files", rx - 4 - (fw + 20), 9, 26, false, 0, .UI)
	y := top
	mode := hall_mode(a)
	mode_text := mode == .Fixture ? "DISPOSABLE FIXTURE · WRITES ENABLED" : (mode == .Owner_Writes ? "LOCAL FOXGLOVE STORE · OWNER WRITES ENABLED" : "LOCAL FOXGLOVE STORE · READ ONLY")
	gx.draw_text(g, .UI_Small, mode_text, 14, y + 6, mode == .Fixture ? ACCENT : TEXT_MUTED, 1, W - 28)
	y += 30
	if h.active {
		b := &h.bind
		card := fmt.tprintf("%s / %s  ·  variant %d  ·  rev %d  /  %s", b.book_title, b.chapter_key, b.variant_index, b.book_revision, hall_series_label(b.series_title))
		gx.stroke_round(g, 12, y, W - 24, 30, 6, 1, BORDER)
		gx.draw_text(g, .UI_Small, card, 20, y + 7, TEXT_MUTED, 1, W - 40)
		y += 38
		bx: f32 = 10
		bx += button(a, .Hall_History, "History", bx, y, 26, false, 0, .UI) + 4
		dirty := a.ed.dirty
		bx += button(a, .Hall_Save, dirty ? "Save" : "Saved", bx, y, 26, dirty, 0, .UI) + 4
		button(a, .Hall_Discard, "Discard", bx, y, 26, false, 0, .UI, dirty ? TEXT : TEXT_MUTED)
		y += 34
		gx.fill_rect(g, 0, y, W, 1, BORDER)
		y += 1
		if len(h.history) > 0 {
			gx.draw_text(g, .UI_Small, "HISTORY · restore opens a new draft", 14, y + 8, TEXT_MUTED)
			y += 30
			for r, i in h.history {
				if i >= 8 do break
				label := fmt.tprintf("Revision %d · %d bytes", r.book_revision, r.byte_len)
				add_zone(a, .Hall_Restore, 8, y, W - 16, 26, i)
				if hovered(a, .Hall_Restore, i) do gx.fill_round(g, 8, y, W - 16, 26, 5, SIDEBAR_HOVER)
				gx.draw_text(g, .UI, label, 22, y + 3, SIDEBAR_TEXT, 1, W - 40)
				y += 28
			}
			gx.fill_rect(g, 0, y + 2, W, 1, BORDER)
			y += 4
		}
	}
	// status line at the bottom of the Hall, above the shared footer
	status_h: f32 = 56
	tree_bottom := bottom - status_h
	gx.fill_rect(g, 0, tree_bottom, W, 1, BORDER)
	st := hall_status_text(a)
	gx.draw_text(g, .UI_Small, st, 14, tree_bottom + 9, h.status_error ? TOOLBAR_ERROR : TEXT_MUTED, 1, W - 28)

	// tree
	view_h := tree_bottom - y
	gx.clip_push(g, 0, y, W, view_h)
	defer gx.clip_pop(g)
	ty := y + 6 - h.scroll
	start_y := ty
	if !h.loaded || len(h.series) == 0 {
		gx.draw_text(g, .UI_Small, h.loaded ? "The Hall catalog is empty." : "Hall unavailable. See the status line below.", 14, ty + 4, TOOLBAR_ERROR, 1, W - 28)
	}
	ci := 0
	for s, si in h.series {
		open_s := si == h.sel_series
		tree_row(a, .Hall_Series, si, 0, open_s ? "v" : ">", false, hall_series_label(s.title), ty, y, tree_bottom)
		ty += TREE_ROW_H
		if !open_s do continue
		for bk, bi in s.books {
			open_b := bi == h.sel_book
			tree_row(a, .Hall_Book, bi, 1, open_b ? "v" : ">", false, bk.title, ty, y, tree_bottom)
			ty += TREE_ROW_H
			if !open_b do continue
			for c, cidx in bk.chapters {
				if len(c.variants) == 0 || c.status == "gap" {
					if ty + TREE_ROW_H > y && ty < tree_bottom {
						gx.draw_text(g, .UI_Small, fmt.tprintf("%s · %s · %s", c.key, c.title, c.status), 60, ty + 9, TEXT_MUTED, 1, W - 72)
					}
					ty += 26
					continue
				}
				for v, vi in c.variants {
					label := len(c.variants) > 1 ? fmt.tprintf("%s · %s · variant %d", c.key, v.title != "" ? v.title : c.title, v.index) : fmt.tprintf("%s · %s", c.key, v.title != "" ? v.title : c.title)
					sel := h.active && h.bind.book_note_id == bk.note_id && h.bind.chapter_key == c.key && h.bind.variant_index == v.index
					tree_row(a, .Hall_Chapter, cidx * 64 + vi, 2, "-", sel, label, ty, y, tree_bottom)
					ty += TREE_ROW_H
					ci += 1
				}
			}
		}
	}
	h.scroll = clamp(h.scroll, 0, max(ty + h.scroll - start_y + 12 - view_h, 0))
}

hall_click :: proc(a: ^App, z: Zone) -> bool {
	h := &a.hall
	#partial switch z.id {
	case .Hall_Files:
		h.open = false
	case .Hall_Refresh:
		hall_refresh_catalog(a)
	case .Hall_Series:
		if h.active && a.ed.dirty {
			hall_status(a, "Save or discard the current chapter draft before switching.", true)
		} else if z.param != h.sel_series {
			h.sel_series, h.sel_book, h.scroll = z.param, 0, 0
		}
	case .Hall_Book:
		if h.active && a.ed.dirty {
			hall_status(a, "Save or discard the current chapter draft before switching.", true)
		} else {
			h.sel_book = z.param
			h.history = nil
		}
	case .Hall_Chapter:
		book := cur_book(a)
		if book == nil do return true
		cidx, vi := z.param / 64, z.param % 64
		if cidx >= len(book.chapters) || vi >= len(book.chapters[cidx].variants) do return true
		c := book.chapters[cidx]
		v := c.variants[vi]
		if h.active && h.bind.book_note_id == book.note_id && h.bind.chapter_key == c.key && h.bind.variant_index == v.index do return true
		hall_open_chapter(a, c.key, v.index)
	case .Hall_Save:
		hall_save(a, true)
	case .Hall_Discard:
		if a.ed.dirty do hall_discard(a)
	case .Hall_History:
		hall_load_history(a)
	case .Hall_Restore:
		if z.param < len(h.history) do hall_restore(a, h.history[z.param].book_revision)
	case:
		return false
	}
	invalidate(a)
	return true
}

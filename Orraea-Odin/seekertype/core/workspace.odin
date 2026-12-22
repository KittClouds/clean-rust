package seeker_core

// Workspace: the only owner of durable state. Notes are Markdown files under a root
// folder. Opening a note takes a document lease (revision + BLAKE3 of the bytes read);
// a save is refused if the file changed underneath the lease, and is atomic
// (write temp, flush, rename) when it proceeds.

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import sub "../../pharos-substrate/src"

META_DIR :: ".seekertype"

Note_Entry :: struct {
	rel:    string, // path relative to root, '/' separated (owned)
	name:   string, // file stem (view into rel)
	folder: string, // folder part (view into rel)
}

Document_Lease :: struct {
	rel:          string,
	revision:     u64,
	content_hash: [32]u8,
	valid:        bool,
}

Workspace :: struct {
	root:     string,
	notes:    [dynamic]Note_Entry,
	folders:  [dynamic]string, // every folder under root, '/' separated, sorted (owned)
	revs:     map[string]u64,
	registry: Entity_Registry,
	ner:      [dynamic]Ner_Row, // dynamic NER findings per note (ner.tsv)
	ids:      map[string]u64, // stable entry ids (ids.tsv; workspace_tree.odin), keys owned
	next_id:  u64,
	ws_rev:   u64, // structural revision: create, rename, delete, restore
}

Save_Error :: enum u8 {
	None,
	No_Lease,
	Conflict,      // the file changed on disk since the lease was taken
	Write_Failed,
}

workspace_open :: proc(ws: ^Workspace, root: string) -> bool {
	ws.root = strings.clone(root)
	ws.notes = make([dynamic]Note_Entry, 0, 32)
	ws.folders = make([dynamic]string, 0, 8)
	ws.revs = make(map[string]u64)
	ws.ids = make(map[string]u64)
	registry_init(&ws.registry)
	if !os.exists(root) {
		if os.make_directory_all(root) != nil do return false
	}
	meta, _ := filepath.join({root, META_DIR}, context.temp_allocator)
	if !os.exists(meta) do _ = os.make_directory_all(meta)
	workspace_load_meta(ws)
	workspace_load_ids(ws)
	workspace_refresh(ws)
	return true
}

workspace_close :: proc(ws: ^Workspace) {
	for n in ws.notes do delete(n.rel)
	delete(ws.notes)
	for f in ws.folders do delete(f)
	delete(ws.folders)
	for k in ws.revs do delete(k)
	delete(ws.revs)
	for k in ws.ids do delete(k)
	delete(ws.ids)
	registry_destroy(&ws.registry)
	for r in ws.ner {
		delete(r.rel)
		delete(r.surface)
	}
	delete(ws.ner)
	delete(ws.root)
	ws^ = {}
}

@(private)
scan_dir :: proc(ws: ^Workspace, dir: string, prefix: string, depth: int) {
	if depth > 4 do return
	f, err := os.open(dir)
	if err != nil do return
	defer os.close(f)
	infos, rerr := os.read_dir(f, -1, context.temp_allocator)
	if rerr != nil do return
	for fi in infos {
		if strings.has_prefix(fi.name, ".") do continue
		rel := prefix == "" ? fi.name : strings.concatenate({prefix, "/", fi.name}, context.temp_allocator)
		if fi.type == .Directory {
			append(&ws.folders, strings.clone(rel))
			scan_dir(ws, fi.fullpath, rel, depth + 1)
		} else if strings.has_suffix(strings.to_lower(fi.name, context.temp_allocator), ".md") {
			owned := strings.clone(rel)
			slash := strings.last_index_byte(owned, '/')
			name := owned[slash + 1:len(owned) - 3]
			folder := slash < 0 ? "" : owned[:slash]
			append(&ws.notes, Note_Entry{rel = owned, name = name, folder = folder})
		}
	}
}

workspace_scan :: proc(ws: ^Workspace) {
	for n in ws.notes do delete(n.rel)
	clear(&ws.notes)
	for f in ws.folders do delete(f)
	clear(&ws.folders)
	scan_dir(ws, ws.root, "", 0)
	slice.sort(ws.folders[:])
	slice.sort_by(ws.notes[:], proc(a, b: Note_Entry) -> bool {
		if a.folder != b.folder do return a.folder < b.folder
		return strings.to_lower(a.name, context.temp_allocator) < strings.to_lower(b.name, context.temp_allocator)
	})
}

workspace_abs :: proc(ws: ^Workspace, rel: string, allocator := context.temp_allocator) -> string {
	p, _ := filepath.join({ws.root, rel}, allocator)
	return p
}

workspace_find :: proc(ws: ^Workspace, rel: string) -> int {
	for n, i in ws.notes do if n.rel == rel do return i
	return -1
}

// Reads a note and takes a lease on it. The returned content is temp-allocated.
workspace_acquire :: proc(ws: ^Workspace, rel: string) -> (content: string, lease: Document_Lease, ok: bool) {
	data, err := os.read_entire_file(workspace_abs(ws, rel), context.temp_allocator)
	if err != nil do return
	lease.rel = rel
	lease.content_hash = sub.blake3_hash(data)
	lease.revision = ws.revs[rel] or_else 1
	lease.valid = true
	return string(data), lease, true
}

write_atomic :: proc(path: string, data: []u8) -> bool {
	tmp := strings.concatenate({path, ".tmp"}, context.temp_allocator)
	f, err := os.open(tmp, {.Write, .Create, .Trunc})
	if err != nil do return false
	n, werr := os.write(f, data)
	serr := os.sync(f)
	os.close(f)
	if werr != nil || n != len(data) || serr != nil {
		_ = os.remove(tmp)
		return false
	}
	return os.rename(tmp, path) == nil
}

// Saves content under the lease. On success the lease advances to the new revision.
workspace_save :: proc(ws: ^Workspace, lease: ^Document_Lease, content: string) -> Save_Error {
	if !lease.valid do return .No_Lease
	path := workspace_abs(ws, lease.rel)
	if os.exists(path) {
		cur, err := os.read_entire_file(path, context.temp_allocator)
		if err != nil do return .Write_Failed
		if sub.blake3_hash(cur) != lease.content_hash do return .Conflict
	}
	data := transmute([]u8)content
	if !write_atomic(path, data) do return .Write_Failed
	lease.content_hash = sub.blake3_hash(data)
	lease.revision += 1
	if _, exists := ws.revs[lease.rel]; !exists do ws.revs[strings.clone(lease.rel)] = lease.revision
	else do ws.revs[lease.rel] = lease.revision
	workspace_save_meta(ws)
	return .None
}

// Whether the file on disk is still the one the lease was taken on.
Lease_State :: enum u8 {
	None,
	Held,
	Changed, // other content is on disk now
	Missing, // the file is gone
}

workspace_lease_state :: proc(ws: ^Workspace, lease: Document_Lease) -> Lease_State {
	if !lease.valid do return .None
	path := workspace_abs(ws, lease.rel)
	if !os.exists(path) do return .Missing
	cur, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil do return .Held // locked for a moment: nothing is known to have changed
	return sub.blake3_hash(cur) == lease.content_hash ? .Held : .Changed
}

// Writes `content` beside `rel` as "<name> (<tag>).md", numbered when that is taken.
// Rescans: every note path string is replaced. The returned path is the workspace's.
workspace_write_copy :: proc(ws: ^Workspace, rel, tag, content: string) -> (copy_rel: string, ok: bool) {
	slash := strings.last_index_byte(rel, '/')
	folder := slash < 0 ? "" : strings.clone(rel[:slash], context.temp_allocator)
	base := strings.trim_suffix(rel[slash + 1:], ".md")
	if len(base) > 90 { // names stay within workspace_name_ok's limit; cut on a character
		cut := 90
		for cut > 0 && base[cut] & 0xC0 == 0x80 do cut -= 1
		base = strings.trim_space(base[:cut])
	}
	base = strings.clone(base, context.temp_allocator)
	for i in 1 ..< 1000 {
		name := i == 1 ? fmt.tprintf("%s (%s)", base, tag) : fmt.tprintf("%s (%s %d)", base, tag, i)
		r := folder == "" ? fmt.tprintf("%s.md", name) : fmt.tprintf("%s/%s.md", folder, name)
		if os.exists(workspace_abs(ws, r)) do continue
		return workspace_create_note(ws, name, content, folder)
	}
	return "", false
}

// Settles a conflict for the editor's text: the version on disk is first kept as a copy,
// then `content` is saved. If the copy cannot be written, nothing is overwritten.
// Rescans; lease.rel is repointed. copy_rel is "" when the file was gone from disk.
workspace_keep_mine :: proc(ws: ^Workspace, lease: ^Document_Lease, content: string) -> (copy_rel: string, err: Save_Error) {
	if !lease.valid do return "", .No_Lease
	rel := strings.clone(lease.rel, context.temp_allocator)
	path := workspace_abs(ws, rel)
	if os.exists(path) {
		cur, rerr := os.read_entire_file(path, context.temp_allocator)
		if rerr != nil do return "", .Write_Failed
		ok: bool
		copy_rel, ok = workspace_write_copy(ws, rel, "from disk", string(cur))
		if i := workspace_find(ws, rel); i >= 0 do lease.rel = ws.notes[i].rel
		if !ok do return "", .Write_Failed
		lease.content_hash = sub.blake3_hash(cur) // exactly what was copied; save re-checks it
	}
	return copy_rel, workspace_save(ws, lease, content)
}

// A file or folder name: no path separators, reserved characters or leading dot.
workspace_name_ok :: proc(name: string) -> bool {
	clean := strings.trim_space(name)
	return len(clean) > 0 && len(clean) <= 120 && clean[0] != '.' && !strings.contains_any(clean, "\\/:*?\"<>|")
}

workspace_create_note :: proc(ws: ^Workspace, name: string, content: string, folder := "") -> (rel: string, ok: bool) {
	clean := strings.trim_space(name)
	if !workspace_name_ok(clean) do return "", false
	if folder != "" && !slice.contains(ws.folders[:], folder) do return "", false
	r := folder == "" ? strings.concatenate({clean, ".md"}, context.temp_allocator) : strings.concatenate({folder, "/", clean, ".md"}, context.temp_allocator)
	path := workspace_abs(ws, r)
	if os.exists(path) do return "", false
	if !write_atomic(path, transmute([]u8)content) do return "", false
	workspace_refresh(ws, true)
	idx := workspace_find(ws, r)
	if idx < 0 do return "", false
	return ws.notes[idx].rel, true
}

// Creates a folder under `parent` ("" = root). Returns its relative path.
workspace_create_folder :: proc(ws: ^Workspace, name: string, parent := "") -> (rel: string, ok: bool) {
	clean := strings.trim_space(name)
	if !workspace_name_ok(clean) do return "", false
	if parent != "" && !slice.contains(ws.folders[:], parent) do return "", false
	r := parent == "" ? clean : strings.concatenate({parent, "/", clean}, context.temp_allocator)
	path := workspace_abs(ws, r)
	if os.exists(path) do return "", false
	if os.make_directory(path) != nil do return "", false
	workspace_refresh(ws, true)
	for f in ws.folders do if f == r do return f, true
	return "", false
}

@(private)
meta_path :: proc(ws: ^Workspace, name: string) -> string {
	p, _ := filepath.join({ws.root, META_DIR, name}, context.temp_allocator)
	return p
}

workspace_load_meta :: proc(ws: ^Workspace) {
	if data, err := os.read_entire_file(meta_path(ws, "entities.tsv"), context.temp_allocator); err == nil {
		registry_parse(&ws.registry, string(data))
	}
	if data, err := os.read_entire_file(meta_path(ws, "ner.tsv"), context.temp_allocator); err == nil {
		ner_parse(ws, string(data))
	}
	workspace_apply_found(ws)
	if data, err := os.read_entire_file(meta_path(ws, "revisions.tsv"), context.temp_allocator); err == nil {
		rest := string(data)
		for len(rest) > 0 {
			nl := strings.index_byte(rest, '\n')
			line := nl < 0 ? rest : rest[:nl]
			rest = nl < 0 ? "" : rest[nl + 1:]
			tab := strings.index_byte(line, '\t')
			if tab < 0 do continue
			v: u64 = 0
			for c in transmute([]u8)line[tab + 1:] {
				if c < '0' || c > '9' do break
				v = v * 10 + u64(c - '0')
			}
			key := line[:tab]
			if _, exists := ws.revs[key]; !exists do ws.revs[strings.clone(key)] = v
		}
	}
}

workspace_save_meta :: proc(ws: ^Workspace) -> bool {
	sb := make_builder_temp()
	registry_serialize(&ws.registry, &sb)
	ok := write_atomic(meta_path(ws, "entities.tsv"), sb.buf[:])
	sb3 := make_builder_temp()
	ner_serialize(ws, &sb3)
	ok = write_atomic(meta_path(ws, "ner.tsv"), sb3.buf[:]) && ok
	sb2 := make_builder_temp()
	for k, v in ws.revs {
		strings.write_string(&sb2, k)
		strings.write_byte(&sb2, '\t')
		strings.write_u64(&sb2, v)
		strings.write_byte(&sb2, '\n')
	}
	return write_atomic(meta_path(ws, "revisions.tsv"), sb2.buf[:]) && ok
}

hash_hex12 :: proc(h: [32]u8, buf: ^[12]u8) -> string {
	HEX := "0123456789abcdef"
	for i in 0 ..< 6 {
		buf[i * 2] = HEX[h[i] >> 4]
		buf[i * 2 + 1] = HEX[h[i] & 15]
	}
	return string(buf[:])
}

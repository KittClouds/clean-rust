package seeker_core

// Workspace structure (R08 workspace kernel): every note and folder has a stable id that
// survives a rename or a move, and the workspace carries a structural revision that
// advances on every create, rename, delete and restore. Ids live in .seekertype/ids.tsv
// (notes keyed by path, folders by path + "/"). Delete never erases: the entry moves to
// .seekertype/trash/<stamp>/ with its ids, revisions and found entities beside it, so it
// can be restored.

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"

Entry_Kind :: enum u8 {Note, Folder}

Tree_Error :: enum u8 {
	None,
	Bad_Name,
	Missing,
	Exists,
	Root,
	Io,
}

// The key ids.tsv and the trash use: notes by path, folders by path + "/".
@(private)
entry_key :: proc(rel: string, kind: Entry_Kind, allocator := context.temp_allocator) -> string {
	return kind == .Folder ? strings.concatenate({rel, "/"}, allocator) : strings.clone(rel, allocator)
}

// Assigns ids to entries that have none and drops ids of entries that left the disk.
// Returns true when the map changed.
@(private)
sync_ids :: proc(ws: ^Workspace) -> bool {
	live := make(map[string]bool, len(ws.notes) + len(ws.folders), context.temp_allocator)
	for n in ws.notes do live[n.rel] = true
	for f in ws.folders do live[entry_key(f, .Folder)] = true
	changed := false
	gone := make([dynamic]string, context.temp_allocator)
	for k in ws.ids do if !(k in live) do append(&gone, k)
	for k in gone {
		owned := k
		delete_key(&ws.ids, k)
		delete(owned)
		changed = true
	}
	keys := make([dynamic]string, context.temp_allocator)
	for k in live do if !(k in ws.ids) do append(&keys, k)
	slice.sort(keys[:]) // deterministic id order for entries found together
	for k in keys {
		ws.ids[strings.clone(k)] = ws.next_id
		ws.next_id += 1
		changed = true
	}
	return changed
}

// Rescans the disk and brings the ids up to date. `structural` advances the workspace
// revision (an owner action changed the tree).
workspace_refresh :: proc(ws: ^Workspace, structural := false) {
	workspace_scan(ws)
	changed := sync_ids(ws)
	if structural do ws.ws_rev += 1
	if changed || structural do workspace_save_ids(ws)
}

workspace_entry_id :: proc(ws: ^Workspace, rel: string, kind: Entry_Kind) -> u64 {
	if kind == .Folder && rel == "" do return 0 // the root
	return ws.ids[entry_key(rel, kind)] or_else 0
}

// Where the note with this id is now. Work that began before a rename files its result
// here; ok is false once the note is gone.
workspace_note_by_id :: proc(ws: ^Workspace, id: u64) -> (rel: string, ok: bool) {
	if id == 0 do return "", false
	for n in ws.notes do if workspace_entry_id(ws, n.rel, .Note) == id do return n.rel, true
	return "", false
}

@(private)
ids_path :: proc(ws: ^Workspace) -> string {
	p, _ := filepath.join({ws.root, META_DIR, "ids.tsv"}, context.temp_allocator)
	return p
}

workspace_load_ids :: proc(ws: ^Workspace) {
	ws.next_id = 1
	data, err := os.read_entire_file(ids_path(ws), context.temp_allocator)
	if err != nil do return
	rest := string(data)
	for line in strings.split_lines_iterator(&rest) {
		f := strings.split(line, "\t", context.temp_allocator)
		if len(f) != 3 && len(f) != 2 do continue
		if f[0] == "#ws" && len(f) == 3 {
			ws.ws_rev, _ = strconv.parse_u64(f[1])
			ws.next_id, _ = strconv.parse_u64(f[2])
			ws.next_id = max(ws.next_id, 1)
			continue
		}
		id, ok := strconv.parse_u64(f[1])
		if !ok || f[0] == "" || f[0] in ws.ids do continue
		ws.ids[strings.clone(f[0])] = id
		ws.next_id = max(ws.next_id, id + 1)
	}
}

workspace_save_ids :: proc(ws: ^Workspace) -> bool {
	sb := make_builder_temp()
	strings.write_string(&sb, "#ws\t")
	strings.write_u64(&sb, ws.ws_rev)
	strings.write_byte(&sb, '\t')
	strings.write_u64(&sb, ws.next_id)
	strings.write_byte(&sb, '\n')
	keys := make([dynamic]string, 0, len(ws.ids), context.temp_allocator)
	for k in ws.ids do append(&keys, k)
	slice.sort(keys[:])
	for k in keys {
		strings.write_string(&sb, k)
		strings.write_byte(&sb, '\t')
		strings.write_u64(&sb, ws.ids[k])
		strings.write_byte(&sb, '\n')
	}
	return write_atomic(ids_path(ws), sb.buf[:])
}

// Maps a key or path under `old` (a note path, or a folder path when folder) onto `new`.
@(private)
remap :: proc(path, old, new: string, folder: bool) -> (string, bool) {
	if path == old do return new, true
	if folder && strings.has_prefix(path, old) && len(path) > len(old) && path[len(old)] == '/' {
		return strings.concatenate({new, path[len(old):]}, context.temp_allocator), true
	}
	return "", false
}

@(private)
rekey_map :: proc(m: ^map[string]u64, old, new: string, folder: bool) {
	Move :: struct {from, to: string, v: u64}
	moves := make([dynamic]Move, context.temp_allocator)
	for k, v in m^ {
		if to, ok := remap(k, old, new, folder); ok do append(&moves, Move{k, to, v})
	}
	for mv in moves {
		owned := mv.from
		delete_key(m, mv.from)
		delete(owned)
	}
	for mv in moves do m[strings.clone(mv.to)] = mv.v
}

@(private)
parent_of :: proc(rel: string) -> string {
	i := strings.last_index_byte(rel, '/')
	return i < 0 ? "" : rel[:i]
}

@(private)
base_of :: proc(rel: string) -> string {
	return rel[strings.last_index_byte(rel, '/') + 1:]
}

@(private)
entry_exists :: proc(ws: ^Workspace, rel: string, kind: Entry_Kind) -> bool {
	if kind == .Folder do return slice.contains(ws.folders[:], rel)
	return workspace_find(ws, rel) >= 0
}

// Renames a note (name without ".md") or a folder in place. The stable ids, document
// revisions and NER rows of the entry, and of everything inside a folder, move with it.
workspace_rename :: proc(ws: ^Workspace, rel: string, kind: Entry_Kind, name: string) -> (new_rel: string, err: Tree_Error) {
	if rel == "" do return "", .Root
	clean := strings.trim_space(name)
	if !workspace_name_ok(clean) do return "", .Bad_Name
	if !entry_exists(ws, rel, kind) do return "", .Missing
	parent := parent_of(rel)
	leaf := kind == .Note ? strings.concatenate({clean, ".md"}, context.temp_allocator) : clean
	to := parent == "" ? leaf : strings.concatenate({parent, "/", leaf}, context.temp_allocator)
	if to == rel do return rel, .None
	// a case-only rename is the same file on Windows; anything else must be free
	if !strings.equal_fold(to, rel) && os.exists(workspace_abs(ws, to)) do return "", .Exists
	if os.rename(workspace_abs(ws, rel), workspace_abs(ws, to)) != nil do return "", .Io
	folder := kind == .Folder
	rekey_map(&ws.ids, rel, to, folder) // a folder's "rel/" key and its children's "rel/x" keys
	rekey_map(&ws.revs, rel, to, folder)
	for &r in ws.ner {
		if nr, ok := remap(r.rel, rel, to, folder); ok {
			delete(r.rel)
			r.rel = strings.clone(nr)
		}
	}
	workspace_refresh(ws, true)
	workspace_save_meta(ws)
	if kind == .Note {
		if i := workspace_find(ws, to); i >= 0 do return ws.notes[i].rel, .None
	} else {
		for f in ws.folders do if f == to do return f, .None
	}
	return "", .Io
}

@(private)
trash_dir :: proc(ws: ^Workspace, stamp: string = "") -> string {
	p, _ := filepath.join({ws.root, META_DIR, "trash", stamp}, context.temp_allocator)
	return p
}

// Moves a note or folder into .seekertype/trash/<stamp>/ with a manifest of its ids and
// revisions. Returns the stamp that workspace_restore takes.
workspace_trash :: proc(ws: ^Workspace, rel: string, kind: Entry_Kind) -> (stamp: string, err: Tree_Error) {
	if rel == "" do return "", .Root
	if !entry_exists(ws, rel, kind) do return "", .Missing
	folder := kind == .Folder
	buf: [24]u8
	ns := u64(time.now()._nsec)
	st := strconv.write_uint(buf[:], ns, 10)
	dir := trash_dir(ws, st)
	for os.exists(dir) {
		ns += 1
		st = strconv.write_uint(buf[:], ns, 10)
		dir = trash_dir(ws, st)
	}
	if os.make_directory_all(dir) != nil do return "", .Io
	sb := make_builder_temp()
	strings.write_string(&sb, folder ? "#folder\t" : "#note\t")
	strings.write_string(&sb, rel)
	strings.write_byte(&sb, '\n')
	if parent := parent_of(rel); parent != "" {
		// a restore follows the parent by id, so a renamed folder is still found
		strings.write_string(&sb, "#parent\t")
		strings.write_u64(&sb, workspace_entry_id(ws, parent, .Folder))
		strings.write_byte(&sb, '\n')
	}
	Row :: struct {key: string, id, rev: u64}
	rows := make([dynamic]Row, context.temp_allocator)
	under := strings.concatenate({rel, "/"}, context.temp_allocator)
	for k, v in ws.ids {
		if folder ? strings.has_prefix(k, under) : k == rel do append(&rows, Row{k, v, ws.revs[k] or_else 0})
	}
	slice.sort_by(rows[:], proc(a, b: Row) -> bool {return a.key < b.key})
	for r in rows {
		strings.write_string(&sb, r.key)
		strings.write_byte(&sb, '\t')
		strings.write_u64(&sb, r.id)
		strings.write_byte(&sb, '\t')
		strings.write_u64(&sb, r.rev)
		strings.write_byte(&sb, '\n')
	}
	// the names the entity finder found in it: "#ner" + a ner.tsv line
	for r in ws.ner {
		if _, ok := remap(r.rel, rel, "", folder); !ok do continue
		strings.write_string(&sb, "#ner\t")
		ner_write_row(&sb, r, r.rel)
	}
	mf, _ := filepath.join({dir, "manifest.tsv"}, context.temp_allocator)
	if !write_atomic(mf, sb.buf[:]) do return "", .Io
	dst, _ := filepath.join({dir, base_of(rel)}, context.temp_allocator)
	if os.rename(workspace_abs(ws, rel), dst) != nil {
		_ = os.remove(mf) // clear manifest first so a lingering dir handle cannot wedge Undo
		_ = os.remove_all(dir)
		return "", .Io
	}
	// the entry's revisions and NER rows leave with it (ids are dropped by the rescan)
	gone := make([dynamic]string, context.temp_allocator)
	for k in ws.revs do if _, ok := remap(k, rel, "", folder); ok do append(&gone, k)
	for k in gone {
		owned := k
		delete_key(&ws.revs, k)
		delete(owned)
	}
	for i := len(ws.ner) - 1; i >= 0; i -= 1 {
		if _, ok := remap(ws.ner[i].rel, rel, "", folder); ok {
			delete(ws.ner[i].rel)
			delete(ws.ner[i].surface)
			ordered_remove(&ws.ner, i)
		}
	}
	workspace_apply_found(ws)
	workspace_refresh(ws, true)
	workspace_save_meta(ws)
	return strings.clone(st, context.temp_allocator), .None
}

// Where a trashed entry goes back: its parent folder by stable id (it may have been
// renamed), else the folder at the original path, else the workspace root. When something
// took the name meanwhile, the entry gets " (restored)", " (restored 2)", ...
@(private)
restore_destination :: proc(ws: ^Workspace, orig: string, kind: Entry_Kind, parent_id: u64) -> (dest: string, ok: bool) {
	parent := parent_of(orig)
	if parent != "" {
		found := false
		if parent_id != 0 {
			for f in ws.folders do if workspace_entry_id(ws, f, .Folder) == parent_id {
				parent, found = f, true
				break
			}
		}
		if !found && !slice.contains(ws.folders[:], parent) do parent = ""
	}
	stem, ext := base_of(orig), ""
	if kind == .Note && len(stem) > 3 do stem, ext = stem[:len(stem) - 3], stem[len(stem) - 3:]
	for i in 0 ..< 1000 {
		suffix := i == 0 ? "" : (i == 1 ? " (restored)" : fmt.tprintf(" (restored %d)", i))
		dest = strings.concatenate({parent, parent == "" ? "" : "/", stem, suffix, ext}, context.temp_allocator)
		if !os.exists(workspace_abs(ws, dest)) do return dest, true
	}
	return "", false
}

// Puts a trashed entry back with its original ids and revisions. `rel` is where it went:
// its old path, unless its folder moved or its name was taken (restore_destination).
workspace_restore :: proc(ws: ^Workspace, stamp: string) -> (rel: string, kind: Entry_Kind, err: Tree_Error) {
	dir := trash_dir(ws, stamp)
	mf, _ := filepath.join({dir, "manifest.tsv"}, context.temp_allocator)
	data, rerr := os.read_entire_file(mf, context.temp_allocator)
	if rerr != nil do return "", .Note, .Missing
	rest := string(data)
	head, _ := strings.split_lines_iterator(&rest)
	f := strings.split(head, "\t", context.temp_allocator)
	if len(f) != 2 || (f[0] != "#folder" && f[0] != "#note") do return "", .Note, .Io
	kind = f[0] == "#folder" ? .Folder : .Note
	orig := f[1]
	parent_id: u64
	rows := make([dynamic]string, context.temp_allocator)
	ner_lines := make([dynamic]string, context.temp_allocator)
	for line in strings.split_lines_iterator(&rest) {
		if strings.has_prefix(line, "#parent\t") do parent_id, _ = strconv.parse_u64(line[len("#parent\t"):])
		else if strings.has_prefix(line, "#ner\t") do append(&ner_lines, line[len("#ner\t"):])
		else do append(&rows, line)
	}
	dest, free := restore_destination(ws, orig, kind, parent_id)
	if !free do return "", kind, .Exists
	src, _ := filepath.join({dir, base_of(orig)}, context.temp_allocator)
	if os.rename(src, workspace_abs(ws, dest)) != nil do return "", kind, .Io
	// found entities come back under the new path (replacing any stale rows filed there)
	for i := len(ws.ner) - 1; i >= 0; i -= 1 {
		if _, there := remap(ws.ner[i].rel, dest, "", kind == .Folder); there {
			delete(ws.ner[i].rel)
			delete(ws.ner[i].surface)
			ordered_remove(&ws.ner, i)
		}
	}
	nb := make_builder_temp()
	for line in ner_lines {
		tab := strings.index_byte(line, '\t')
		if tab < 0 do continue
		if key, mapped := remap(line[:tab], orig, dest, kind == .Folder); mapped {
			strings.write_string(&nb, key)
			strings.write_string(&nb, line[tab:])
			strings.write_byte(&nb, '\n')
		}
	}
	ner_parse(ws, string(nb.buf[:]))
	workspace_apply_found(ws)
	for line in rows {
		r := strings.split(line, "\t", context.temp_allocator)
		if len(r) != 3 do continue
		id, ok := strconv.parse_u64(r[1])
		rev, _ := strconv.parse_u64(r[2])
		key, mapped := remap(r[0], orig, dest, kind == .Folder)
		if !ok || !mapped || key in ws.ids do continue
		ws.ids[strings.clone(key)] = id
		if rev > 0 && !(key in ws.revs) do ws.revs[strings.clone(key)] = rev
	}
	_ = os.remove(mf) // clear manifest first so a lingering dir handle cannot wedge Undo
	_ = os.remove_all(dir)
	workspace_refresh(ws, true)
	workspace_save_meta(ws)
	return dest, kind, .None
}

// The newest restorable entry in the trash: its stamp, original path and kind. Undo
// walks back through the trash one entry at a time, across restarts.
workspace_trash_latest :: proc(ws: ^Workspace) -> (stamp, rel: string, kind: Entry_Kind, ok: bool) {
	f, err := os.open(trash_dir(ws))
	if err != nil do return
	defer os.close(f)
	infos, rerr := os.read_dir(f, -1, context.temp_allocator)
	if rerr != nil do return
	stamps := make([dynamic]string, 0, len(infos), context.temp_allocator)
	for fi in infos {
		if fi.type != .Directory do continue
		if _, num := strconv.parse_u64(fi.name); !num do continue
		append(&stamps, fi.name)
	}
	// stamps are nanoseconds: longer is newer, then lexical (newest first)
	slice.sort_by(stamps[:], proc(a, b: string) -> bool {
		if len(a) != len(b) do return len(a) > len(b)
		return a > b
	})
	for st in stamps {
		dir := trash_dir(ws, st)
		mf, _ := filepath.join({dir, "manifest.tsv"}, context.temp_allocator)
		data, derr := os.read_entire_file(mf, context.temp_allocator)
		if derr != nil do continue
		rest := string(data)
		head, _ := strings.split_lines_iterator(&rest)
		h := strings.split(head, "\t", context.temp_allocator)
		if len(h) != 2 || (h[0] != "#folder" && h[0] != "#note") do continue
		payload, _ := filepath.join({dir, base_of(h[1])}, context.temp_allocator)
		if !os.exists(payload) do continue
		return strings.clone(st, context.temp_allocator), h[1], h[0] == "#folder" ? .Folder : .Note, true
	}
	return
}

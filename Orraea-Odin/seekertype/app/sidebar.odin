package main

// Left sidebar (R08 shell/view.rs render_workspace_sidebar + footer.rs): the workspace
// as a file tree (folders expand and collapse, notes open), the Search entry, the
// Hall of Chronicles (hall.odin) in the same tree style, and the LOCAL / NATIVE footer.
// Row metrics follow R08's tree_row: 32 px rows, 15 px per depth, a v/>/- marker, the
// selected row filled with a 2 px accent bar on its left.

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import win "core:sys/windows"
import core "../core"
import gx "../gfx"

TREE_ROW_H :: 32

Side_Naming :: enum u8 {None, Note, Folder, Rename}

Side :: struct {
	scroll:     f32,
	collapsed:  map[string]bool, // folder paths the user closed (keys owned)
	target:     string, // folder that + Note / + Folder create in ("" = root; owned)
	sel_folder: bool,   // the selection is the folder `target`, not the open note
	naming:     Side_Naming,
	name:       Text_Field,
	edit_rel:   string, // entry being renamed (owned)
	edit_kind:  core.Entry_Kind,
	armed:      u64,    // stable id whose Delete was pressed once (R08 "Confirm delete")
	armed_any:  bool,
	props_shut: bool,   // the properties panel is collapsed
	trash:      string, // stamp of the last delete, for Undo (owned)
	trash_name: string, // its name (owned)
}

side_destroy :: proc(a: ^App) {
	s := &a.side
	for k in s.collapsed do delete(k)
	delete(s.collapsed)
	delete(s.target)
	delete(s.edit_rel)
	delete(s.trash)
	delete(s.trash_name)
}

// ------------------------------------------------------------------ structural changes

// Before the workspace rescans: saves the open note if it has edits (its path string is
// about to be replaced) and returns that path, temp-allocated. "" when no note is open.
ws_change_begin :: proc(a: ^App) -> (open_rel: string, ok: bool) {
	if a.hall.active || a.note < 0 || a.note >= len(a.ws.notes) do return "", true
	if a.lease.valid && a.ed.dirty && !save_note(a, false) {
		set_status(a, "BLOCKED / THE OPEN NOTE COULD NOT BE SAVED FIRST", true)
		return "", false
	}
	return strings.clone(a.ws.notes[a.note].rel, context.temp_allocator), true
}

// After the rescan: points the open note and its lease at `open_rel` (its path now).
// When that note is gone, opens the first note instead (or none).
ws_change_end :: proc(a: ^App, open_rel: string) {
	if a.hall.active do return
	if open_rel == "" {
		a.note = -1
		return
	}
	if i := core.workspace_find(&a.ws, open_rel); i >= 0 {
		a.note = i
		a.lease.rel = a.ws.notes[i].rel
		return
	}
	a.note = -1
	a.lease = {}
	save_state_reset(a)
	tts_stop(a)
	a.tts.ended = .None
	if len(a.ws.notes) > 0 && open_note(a, 0) do return
	core.editor_load(&a.ed, "")
	a.paint_gen += 1
	graph_scope_follow(a)
}

// An open search re-runs, so no hit points at a path that moved.
@(private = "file")
search_follow :: proc(a: ^App) {
	if a.atlas.query_len == 0 do return
	// the query text is unchanged, so forget it: the semantic search must run again
	delete(a.mui.sem_query)
	a.mui.sem_query = ""
	atlas_search_changed(a)
}

@(private = "file")
under :: proc(path, rel: string, kind: core.Entry_Kind) -> (rest: string, ok: bool) {
	if path == rel do return "", true
	if kind == .Folder && strings.has_prefix(path, rel) && len(path) > len(rel) && path[len(rel)] == '/' do return path[len(rel):], true
	return "", false
}

// The selected entry: a folder the user clicked, or else the open note.
@(private = "file")
selection :: proc(a: ^App) -> (rel: string, kind: core.Entry_Kind, ok: bool) {
	if a.side.sel_folder do return a.side.target, .Folder, true
	if !a.hall.active && a.note >= 0 && a.note < len(a.ws.notes) do return a.ws.notes[a.note].rel, .Note, true
	return "", .Note, false
}

@(private = "file")
entry_name :: proc(a: ^App, rel: string, kind: core.Entry_Kind) -> string {
	if rel == "" do return filepath.base(a.ws.root)
	leaf := rel[strings.last_index_byte(rel, '/') + 1:]
	return kind == .Note && strings.has_suffix(leaf, ".md") ? leaf[:len(leaf) - 3] : leaf
}

@(private = "file")
tree_err :: proc(e: core.Tree_Error) -> string {
	switch e {
	case .None:     return ""
	case .Bad_Name: return "NAME REFUSED / USE LETTERS, NO \\ / : * ? \" < > |"
	case .Missing:  return "NOT FOUND / IT LEFT THE DISK OR ITS FOLDER IS GONE"
	case .Exists:   return "NAME TAKEN / SOMETHING THERE ALREADY HAS IT"
	case .Root:     return "THE WORKSPACE ROOT CANNOT BE RENAMED OR DELETED"
	case .Io:       return "FILE SYSTEM REFUSED THE CHANGE"
	}
	return ""
}

@(private = "file")
commit_rename :: proc(a: ^App, name: string) -> bool {
	s := &a.side
	rel, kind := s.edit_rel, s.edit_kind
	open_rel, ready := ws_change_begin(a)
	if !ready do return false
	// the notes this moves, by their old paths (for the graph and the open note)
	olds := make([dynamic]string, context.temp_allocator)
	for n in a.ws.notes do if _, ok := under(n.rel, rel, kind); ok do append(&olds, strings.clone(n.rel, context.temp_allocator))
	new_rel, err := core.workspace_rename(&a.ws, rel, kind, name)
	if err != .None {
		ws_change_end(a, open_rel)
		set_status(a, tree_err(err), true)
		return false
	}
	new_rel = strings.clone(new_rel, context.temp_allocator)
	if rest, ok := under(open_rel, rel, kind); ok do open_rel = strings.concatenate({new_rel, rest}, context.temp_allocator)
	ws_change_end(a, open_rel)
	moves := make([]Worker_Note, len(olds))
	news := make([]string, len(olds), context.temp_allocator)
	for o, i in olds {
		rest, _ := under(o, rel, kind)
		news[i] = strings.concatenate({new_rel, rest}, context.temp_allocator)
		moves[i] = Worker_Note{rel = strings.clone(o), to = strings.clone(news[i]), title = strings.clone(entry_name(a, news[i], .Note))}
	}
	atlas_notes_moved_async(a, moves)
	model_reshape_async(a, olds[:], news) // search vectors and memory recall follow
	search_follow(a)
	if kind == .Folder {
		if rest, ok := under(s.target, rel, kind); ok do set_target(a, strings.concatenate({new_rel, rest}, context.temp_allocator))
		// closed folders stay closed under their new path
		keys := make([dynamic]string, context.temp_allocator)
		for k in s.collapsed do if _, ok := under(k, rel, kind); ok do append(&keys, k)
		for k in keys {
			rest, _ := under(k, rel, kind)
			delete_key(&s.collapsed, k)
			s.collapsed[strings.concatenate({new_rel, rest})] = true
			delete(k)
		}
	}
	set_status(a, strings.concatenate({"RENAMED / ", entry_name(a, new_rel, kind)}, context.temp_allocator))
	return true
}

// R08's CONFIRM alert while Delete waits for its second press; "" otherwise.
side_confirm :: proc(a: ^App) -> string {
	if !a.side.armed_any || !a.sidebar_open || a.hall.open || a.side.props_shut do return ""
	rel, kind, ok := selection(a)
	if !ok || rel == "" || core.workspace_entry_id(&a.ws, rel, kind) != a.side.armed do return ""
	if kind == .Note do return "CONFIRM / DELETE NOTE"
	n := 0
	for note in a.ws.notes do if _, in_it := under(note.rel, rel, .Folder); in_it do n += 1
	return fmt.tprintf("CONFIRM / DELETE BRANCH / %d NOTE%s", n, n == 1 ? "" : "S")
}

@(private = "file")
delete_selected :: proc(a: ^App) {
	s := &a.side
	rel, kind, ok := selection(a)
	if !ok || rel == "" do return
	id := core.workspace_entry_id(&a.ws, rel, kind)
	if !s.armed_any || s.armed != id {
		s.armed, s.armed_any = id, true
		return
	}
	s.armed_any = false
	name := strings.clone(entry_name(a, rel, kind), context.temp_allocator)
	rel = strings.clone(rel, context.temp_allocator)
	open_rel, ready := ws_change_begin(a)
	if !ready do return
	olds := make([dynamic]string, context.temp_allocator)
	for n in a.ws.notes do if _, in_it := under(n.rel, rel, kind); in_it do append(&olds, strings.clone(n.rel, context.temp_allocator))
	if _, in_it := under(open_rel, rel, kind); in_it do tts_stop(a)
	stamp, err := core.workspace_trash(&a.ws, rel, kind)
	if err != .None {
		ws_change_end(a, open_rel)
		set_status(a, tree_err(err), true)
		return
	}
	_ = stamp
	if kind == .Folder {
		s.sel_folder = true
		set_target(a, folder_parent(rel))
	}
	ws_change_end(a, open_rel)
	if !s.sel_folder && a.note >= 0 do set_target(a, a.ws.notes[a.note].folder)
	gone := make([]Worker_Note, len(olds))
	for o, i in olds do gone[i] = Worker_Note{rel = strings.clone(o)}
	atlas_notes_moved_async(a, gone)
	model_reshape_async(a, olds[:], make([]string, len(olds), context.temp_allocator))
	found_changed(a)
	search_follow(a)
	side_load_trash(a)
	set_status(a, strings.concatenate({"MOVED TO TRASH / ", name, " / UNDO IN PROPERTIES"}, context.temp_allocator))
}

@(private = "file")
undo_delete :: proc(a: ^App) {
	s := &a.side
	if s.trash == "" do return
	open_rel, ready := ws_change_begin(a)
	if !ready do return
	rel, kind, err := core.workspace_restore(&a.ws, s.trash)
	ws_change_end(a, open_rel)
	if err != .None {
		set_status(a, tree_err(err), true)
		if err != .Exists do side_load_trash(a) // a broken entry is skipped, a locked file stays
		return
	}
	puts := make([dynamic]Worker_Note)
	for n in a.ws.notes {
		if _, ok := under(n.rel, rel, kind); !ok do continue
		data, rerr := os.read_entire_file(core.workspace_abs(&a.ws, n.rel), context.allocator)
		if rerr != nil do continue
		append(&puts, Worker_Note{rel = strings.clone(n.rel), title = strings.clone(n.name), text = string(data)})
	}
	if len(puts) > 0 {
		for p in puts do atlas_note_saved_async(a, p.rel, p.title, p.text)
		for p in puts {
			delete(p.rel)
			delete(p.title)
			delete(p.text)
		}
	}
	delete(puts)
	model_warm_async(a)
	found_changed(a)
	search_follow(a)
	if kind == .Folder {
		s.sel_folder = true
		set_target(a, rel)
	} else if i := core.workspace_find(&a.ws, rel); i >= 0 {
		s.sel_folder = false
		open_note(a, i)
	}
	set_status(a, strings.concatenate({"RESTORED / ", rel}, context.temp_allocator)) // the path: it may have moved
	side_load_trash(a) // the next older delete, if any, is now the one Undo restores
}

// Points Undo at the newest entry in the workspace trash (also after a restart).
side_load_trash :: proc(a: ^App) {
	s := &a.side
	delete(s.trash)
	delete(s.trash_name)
	s.trash, s.trash_name = "", ""
	stamp, rel, kind, ok := core.workspace_trash_latest(&a.ws)
	if !ok do return
	s.trash = strings.clone(stamp)
	s.trash_name = strings.clone(entry_name(a, rel, kind))
}

@(private = "file")
set_target :: proc(a: ^App, folder: string) {
	delete(a.side.target)
	a.side.target = strings.clone(folder)
}

@(private = "file")
folder_parent :: proc(f: string) -> string {
	i := strings.last_index_byte(f, '/')
	return i < 0 ? "" : f[:i]
}

// R08's 145° sidebar gradient (#0b2922 → #191b1b), drawn as overlapping cells.
@(private = "file")
paint_gradient :: proc(g: ^gx.Gfx, w, h: f32) {
	C0 :: [3]f32{0x0b, 0x29, 0x22}
	C1 :: [3]f32{0x19, 0x1b, 0x1b}
	dx, dy: f32 = 0.5736, 0.8192 // sin 145°, -cos 145°
	span := w * dx + h * dy
	COLS :: 4
	ROWS :: 40
	cw := w / COLS
	rh := h / ROWS
	for r in 0 ..< ROWS {
		for c in 0 ..< COLS {
			cx := (f32(c) + 0.5) * cw
			cy := (f32(r) + 0.5) * rh
			t := clamp((cx * dx + cy * dy) / span, 0, 1)
			col := C0 + (C1 - C0) * t
			rgb := u32(col[0]) << 16 | u32(col[1]) << 8 | u32(col[2])
			gx.fill_rect(g, f32(c) * cw, f32(r) * rh, cw + 1, rh + 1, rgb)
		}
	}
}

// One tree row, painted and hit-tested only where it is inside [top, bottom).
tree_row :: proc(a: ^App, id: Zone_Id, param: int, depth: int, marker: string, selected: bool, name: string, y, top, bottom: f32) {
	if y + TREE_ROW_H <= top || y >= bottom do return
	g := &a.gfx
	W: f32 = a.layout.side_w - 1
	zy := max(y, top)
	add_zone(a, id, 0, zy, W, min(y + TREE_ROW_H, bottom) - zy, param)
	if selected {
		gx.fill_rect(g, 0, y, W, TREE_ROW_H, SIDEBAR_SEL)
		gx.fill_rect(g, 0, y, 2, TREE_ROW_H, ACCENT)
	} else if hovered(a, id, param) {
		gx.fill_rect(g, 0, y, W, TREE_ROW_H, SIDEBAR_HOVER)
	}
	x := 10 + f32(depth) * 15
	_, mh := gx.measure_text(g, .UI_Small, marker)
	gx.draw_text(g, .UI_Small, marker, x, y + (TREE_ROW_H - mh) / 2, marker == "-" ? TEXT_MUTED : ACCENT)
	_, th := gx.measure_text(g, .UI, "Ag")
	gx.draw_text(g, .UI, name, x + 20, y + (TREE_ROW_H - th) / 2, selected ? TEXT : SIDEBAR_TEXT, 1, W - x - 28)
}

@(private = "file")
paint_folder :: proc(a: ^App, path: string, depth: int, ty: ^f32, top, bottom: f32) {
	ws := &a.ws
	for f, i in ws.folders {
		if folder_parent(f) != path do continue
		open := !(a.side.collapsed[f] or_else false)
		name := f[strings.last_index_byte(f, '/') + 1:]
		tree_row(a, .Side_Folder, i + 1, depth, open ? "v" : ">", a.side.sel_folder && a.side.target == f, name, ty^, top, bottom)
		ty^ += TREE_ROW_H
		if open do paint_folder(a, f, depth + 1, ty, top, bottom)
	}
	for n, i in ws.notes {
		if n.folder != path do continue
		tree_row(a, .Sidebar_Note, i, depth, "-", i == a.note && !a.hall.active && !a.side.sel_folder, n.name, ty^, top, bottom)
		ty^ += TREE_ROW_H
	}
}

paint_sidebar :: proc(a: ^App) {
	g := &a.gfx
	if !a.sidebar_open {
		gx.fill_rect(g, 0, 0, RAIL_W, g.height, hovered(a, .Rail) ? ACCENT_DIM : 0x101a17)
		add_zone(a, .Rail, 0, 0, RAIL_W + 4, g.height)
		return
	}
	W: f32 = a.layout.side_w - 1
	paint_gradient(g, W, g.height)
	gx.fill_rect(g, W, 0, 1, g.height, BORDER)

	// footer: LOCAL / NATIVE · FILES (collapses the sidebar, as in R08)
	fy := g.height - FOOTER_H
	gx.fill_rect(g, 0, fy, W, FOOTER_H, SURFACE)
	gx.fill_rect(g, 0, fy, W, 1, BORDER)
	_, lh := gx.measure_text(g, .UI_Small, "LOCAL / NATIVE")
	gx.draw_text(g, .UI_Small, "LOCAL / NATIVE", 14, fy + (FOOTER_H - lh) / 2, ACCENT)
	fw, _ := gx.measure_text(g, .UI_Small, "FILES")
	add_zone(a, .Side_Files, W - fw - 30, fy + 2, fw + 20, FOOTER_H - 4)
	if hovered(a, .Side_Files) do gx.fill_round(g, W - fw - 30, fy + 3, fw + 20, FOOTER_H - 6, 5, SIDEBAR_HOVER)
	gx.draw_text(g, .UI_Small, "FILES", W - fw - 20, fy + (FOOTER_H - lh) / 2, TEXT)

	if a.hall.open {
		paint_hall(a, HEADER_H, fy)
		return
	}

	// header: WORKSPACE · + Note · + Folder · Hall
	gx.fill_rect(g, 0, HEADER_H - 1, W, 1, BORDER)
	tw, th := gx.measure_text(g, .UI_Small, "WORKSPACE")
	hw, _ := gx.measure_text(g, .UI, "Hall")
	fw2, _ := gx.measure_text(g, .UI, "+ Folder")
	nw, _ := gx.measure_text(g, .UI, "+ Note")
	bx := W - 8 - (hw + 20)
	button(a, .Side_Hall, "Hall", bx, 9, 26, false, 0, .UI)
	bx -= 2 + fw2 + 20
	button(a, .Side_New_Folder, "+ Folder", bx, 9, 26, a.side.naming == .Folder, 0, .UI)
	bx -= 2 + nw + 20
	button(a, .Sidebar_New, "+ Note", bx, 9, 26, a.side.naming == .Note, 0, .UI)
	if tw + 18 < bx do gx.draw_text(g, .UI_Small, "WORKSPACE", 14, (HEADER_H - th) / 2, TEXT_MUTED)

	// Search (opens the dock's hybrid search, Ctrl+K)
	y: f32 = HEADER_H + 10
	add_zone(a, .Ws_Search, 12, y, W - 24, 32)
	gx.fill_round(g, 12, y, W - 24, 32, 6, hovered(a, .Ws_Search) ? SIDEBAR_HOVER : 0x0f1614, 0.85)
	gx.stroke_round(g, 12, y, W - 24, 32, 6, 1, BORDER)
	sw, sh := gx.measure_text(g, .UI, "Search")
	gx.draw_text(g, .UI, "Search", (W - sw) / 2, y + (32 - sh) / 2, TEXT)
	y += 42

	// inline name entry for + Note / + Folder
	if a.side.naming != .None {
		where_ := a.side.target == "" ? filepath.base(a.ws.root) : a.side.target
		ph: string
		switch a.side.naming {
		case .Note:   ph = strings.concatenate({"New note in ", where_, " · Enter"}, context.temp_allocator)
		case .Folder: ph = strings.concatenate({"New folder in ", where_, " · Enter"}, context.temp_allocator)
		case .Rename: ph = strings.concatenate({"Rename ", entry_name(a, a.side.edit_rel, a.side.edit_kind), " · Enter"}, context.temp_allocator)
		case .None:
		}
		field_paint(a, &a.side.name, .Side_Name, 12, y, W - 24, 30, a.atlas.focus == .Side_Name, ph)
		y += 38
	}
	y += 4

	// properties (R08 inspector), docked above the footer
	ph := paint_props(a, fy)

	// tree
	top, bottom := y, fy - ph
	gx.clip_push(g, 0, top, W, bottom - top)
	ty := top - a.side.scroll
	start := ty
	root_open := !(a.side.collapsed[""] or_else false)
	tree_row(a, .Side_Folder, 0, 0, root_open ? "v" : ">", a.side.sel_folder && a.side.target == "", filepath.base(a.ws.root), ty, top, bottom)
	ty += TREE_ROW_H
	if root_open do paint_folder(a, "", 1, &ty, top, bottom)
	gx.clip_pop(g)
	a.side.scroll = clamp(a.side.scroll, 0, max(ty - start + 8 - (bottom - top), 0))
}

// ------------------------------------------------------------------ properties

PROPS_ROW_H :: 19

@(private = "file")
prop_row :: proc(a: ^App, label, value: string, y: f32) {
	g := &a.gfx
	W: f32 = a.layout.side_w - 1
	_, lh := gx.measure_text(g, .UI_Small, label)
	gx.draw_text(g, .UI_Small, label, 14, y + (PROPS_ROW_H - lh) / 2, TEXT_MUTED)
	gx.draw_text_line(g, .UI_Small, value, 112, y + (PROPS_ROW_H - lh) / 2, SIDEBAR_TEXT, W - 112 - 12)
}

// Paints the properties panel above `bottom` and returns its height.
@(private = "file")
paint_props :: proc(a: ^App, bottom: f32) -> f32 {
	g := &a.gfx
	s := &a.side
	W: f32 = a.layout.side_w - 1
	HEAD :: 30
	rel, kind, ok := selection(a)
	body: f32 = 0
	if !s.props_shut {
		body = ok ? 6 * PROPS_ROW_H + 8 + (kind == .Note ? 32 : 0) + 38 : 30
		if ok && s.trash != "" do body += 26
	}
	h := HEAD + body
	y := bottom - h
	gx.fill_rect(g, 0, y, W, h, SURFACE)
	gx.fill_rect(g, 0, y, W, 1, BORDER)
	add_zone(a, .Side_Props, 0, y, W, HEAD)
	if hovered(a, .Side_Props) do gx.fill_rect(g, 0, y + 1, W, HEAD - 1, SIDEBAR_HOVER)
	_, th := gx.measure_text(g, .UI_Small, "PROPERTIES")
	gx.draw_text(g, .UI_Small, s.props_shut ? ">" : "v", 14, y + (HEAD - th) / 2, ACCENT)
	gx.draw_text(g, .UI_Small, "PROPERTIES", 34, y + (HEAD - th) / 2, ACCENT)
	if s.props_shut do return h
	ry := y + HEAD
	if !ok {
		gx.draw_text(g, .UI_Small, a.hall.active ? "A Hall chapter is open. Its source is in the header." : "Select a note or folder.", 14, ry + 6, TEXT_MUTED, 1, W - 28)
		return h
	}
	ws := &a.ws
	id := core.workspace_entry_id(ws, rel, kind)
	buf: [96]u8
	prop_row(a, "NAME", entry_name(a, rel, kind), ry)
	ry += PROPS_ROW_H
	prop_row(a, "KIND", kind == .Note ? "note" : (rel == "" ? "workspace root" : "folder"), ry)
	ry += PROPS_ROW_H
	prop_row(a, "PATH", rel == "" ? "/" : (kind == .Note ? rel : strings.concatenate({rel, "/"}, context.temp_allocator)), ry)
	ry += PROPS_ROW_H
	prop_row(a, "STABLE ID", fmt.bprintf(buf[:], "%d", id), ry)
	ry += PROPS_ROW_H
	doc_rev := kind == .Note && a.lease.valid ? a.lease.revision : 0
	if kind == .Note do prop_row(a, "REVISIONS", fmt.bprintf(buf[:], W < 300 ? "ws %d / doc %d" : "workspace %d / document %d", ws.ws_rev, doc_rev), ry)
	else do prop_row(a, "REVISIONS", fmt.bprintf(buf[:], "workspace %d", ws.ws_rev), ry)
	ry += PROPS_ROW_H
	if kind == .Note {
		prop_row(a, "GRAPH", fmt.tprintf(W < 320 ? "%d entity anchors" : "%d entity anchors in this note", len(a.ed.highlights.layers[.Semantic])), ry)
	} else {
		folders, notes := 0, 0
		for f in ws.folders do if _, in_it := under(f, rel, .Folder); rel == "" || (in_it && f != rel) do folders += 1
		for n in ws.notes do if rel == "" || strings.has_prefix(n.rel, strings.concatenate({rel, "/"}, context.temp_allocator)) do notes += 1
		prop_row(a, "CONTENT", fmt.bprintf(buf[:], "%d folders / %d notes", folders, notes), ry)
	}
	ry += PROPS_ROW_H + 6

	// graph anchors paint mode (R08: Subtle / Vivid / Off)
	if kind == .Note {
		_, lh := gx.measure_text(g, .UI_Small, "ANCHORS")
		gx.draw_text(g, .UI_Small, "ANCHORS", 14, ry + (26 - lh) / 2, TEXT_MUTED)
		bx: f32 = min(108, W - 146)
		mode := a.ed.highlights.mode
		bx += button(a, .Drawer_Mode, "Subtle", bx, ry, 26, mode == .Subtle, int(core.Highlight_Mode.Subtle), .UI_Small) + 4
		bx += button(a, .Drawer_Mode, "Vivid", bx, ry, 26, mode == .Vivid, int(core.Highlight_Mode.Vivid), .UI_Small) + 4
		button(a, .Drawer_Mode, "Off", bx, ry, 26, mode == .Off, int(core.Highlight_Mode.Off), .UI_Small)
		ry += 32
	}

	// Rename · Delete (two clicks: Delete, then Confirm delete)
	if rel != "" {
		bx: f32 = 12
		bx += button(a, .Side_Rename, "Rename", bx, ry, 28, s.naming == .Rename, 0, .UI) + 6
		armed := s.armed_any && s.armed == id
		dw := button(a, .Side_Delete, armed ? "Confirm delete" : "Delete", bx, ry, 28, false, 0, .UI, armed ? BLOCKED : 0xf0a0a0)
		if hw, _ := gx.measure_text(g, .UI_Small, "moves to trash"); armed && bx + dw + 10 + hw < W {
			_, lh := gx.measure_text(g, .UI_Small, "x")
			gx.draw_text(g, .UI_Small, "moves to trash", bx + dw + 10, ry + (28 - lh) / 2, TEXT_MUTED)
		}
	} else {
		gx.draw_text(g, .UI_Small, "The root is the workspace folder itself.", 14, ry + 6, TEXT_MUTED)
	}
	ry += 38
	if s.trash != "" {
		label := strings.concatenate({"Deleted ", s.trash_name}, context.temp_allocator)
		_, lh := gx.measure_text(g, .UI_Small, label)
		lw := W - 12 - 80
		gx.draw_text(g, .UI_Small, label, 14, ry + (24 - lh) / 2, TEXT_MUTED, 1, lw - 14)
		button(a, .Side_Undo, "Undo", W - 76, ry, 24, false, 0, .UI_Small, ACCENT)
	}
	return h
}

// ------------------------------------------------------------------ input

@(private = "file")
start_naming :: proc(a: ^App, kind: Side_Naming) {
	s := &a.side
	if s.naming == kind {
		s.naming = .None
		if a.atlas.focus == .Side_Name do a.atlas.focus = .Editor
		return
	}
	if kind == .Rename {
		rel, ek, ok := selection(a)
		if !ok || rel == "" do return
		delete(s.edit_rel)
		s.edit_rel = strings.clone(rel)
		s.edit_kind = ek
		s.naming = kind
		field_set(&s.name, entry_name(a, rel, ek))
		a.atlas.focus = .Side_Name
		return
	}
	// default target: the open note's folder
	if s.target == "" && a.note >= 0 && a.note < len(a.ws.notes) do set_target(a, a.ws.notes[a.note].folder)
	s.naming = kind
	field_set(&s.name, "")
	a.atlas.focus = .Side_Name
}

@(private = "file")
commit_naming :: proc(a: ^App) {
	s := &a.side
	name := strings.trim_space(field_text(&s.name))
	if !core.workspace_name_ok(name) {
		set_status(a, "NAME REFUSED / USE LETTERS, NO \\ / : * ? \" < > |", true)
		return
	}
	switch s.naming {
	case .Note:
		if !hall_release(a) do return
		open_rel, ready := ws_change_begin(a)
		if !ready do return
		rel, ok := core.workspace_create_note(&a.ws, name, strings.concatenate({"# ", name, "\n"}, context.temp_allocator), s.target)
		ws_change_end(a, open_rel)
		if !ok {
			set_status(a, "NEW NOTE FAILED / NAME TAKEN OR FOLDER MISSING", true)
			return
		}
		s.sel_folder = false
		if idx := core.workspace_find(&a.ws, rel); idx >= 0 do open_note(a, idx)
	case .Folder:
		open_rel, ready := ws_change_begin(a)
		if !ready do return
		rel, ok := core.workspace_create_folder(&a.ws, name, s.target)
		ws_change_end(a, open_rel)
		if !ok {
			set_status(a, "NEW FOLDER FAILED / NAME TAKEN", true)
			return
		}
		set_target(a, rel)
		s.sel_folder = true
		set_status(a, "FOLDER CREATED")
	case .Rename:
		if !commit_rename(a, name) do return
	case .None:
	}
	s.naming = .None
	a.atlas.focus = .Editor
}

side_click :: proc(a: ^App, z: Zone) -> bool {
	s := &a.side
	if z.id != .Side_Name && a.atlas.focus == .Side_Name {
		a.atlas.focus = .Editor
		if s.naming == .Rename || (z.id != .Sidebar_New && z.id != .Side_New_Folder && z.id != .Side_Folder) do s.naming = .None
	}
	if hall_click(a, z) do return true
	if z.id != .Side_Delete do s.armed_any = false
	#partial switch z.id {
	case .Side_Props:
		s.props_shut = !s.props_shut
	case .Side_Rename:
		start_naming(a, .Rename)
	case .Side_Delete:
		delete_selected(a)
	case .Side_Undo:
		undo_delete(a)
	case .Side_Name:
		a.atlas.focus = .Side_Name
	case .Sidebar_New:
		start_naming(a, .Note)
	case .Side_New_Folder:
		start_naming(a, .Folder)
	case .Side_Hall:
		hall_show(a)
	case .Side_Files:
		a.sidebar_open = false
	case .Ws_Search:
		tiles_leave(a)
		a.atlas.tab = .Search
		if a.atlas.dock == .Closed do a.atlas.dock = .Split
		a.atlas.focus = .Search
	case .Side_Folder:
		path := z.param == 0 ? "" : (z.param - 1 < len(a.ws.folders) ? a.ws.folders[z.param - 1] : "")
		set_target(a, path)
		s.sel_folder = true
		if path in s.collapsed {
			for k in s.collapsed {
				if k != path do continue
				owned := k
				delete_key(&s.collapsed, path)
				delete(owned)
				break
			}
		} else {
			s.collapsed[strings.clone(path)] = true
		}
		if s.naming != .None do a.atlas.focus = .Side_Name
	case .Sidebar_Note:
		if z.param >= 0 && z.param < len(a.ws.notes) do set_target(a, a.ws.notes[z.param].folder)
		s.sel_folder = false
		return false // open_note in on_zone_click
	case:
		return false
	}
	invalidate(a)
	return true
}

side_char :: proc(a: ^App, s: string) -> bool {
	if a.atlas.focus != .Side_Name do return false
	field_insert(&a.side.name, s)
	return true
}

side_key :: proc(a: ^App, vk: u32) -> bool {
	if a.atlas.focus != .Side_Name do return false
	switch vk {
	case win.VK_RETURN:
		commit_naming(a)
		return true
	case win.VK_ESCAPE:
		a.side.naming = .None
		a.atlas.focus = .Editor
		return true
	}
	handled, _ := field_key(a, &a.side.name, vk)
	return handled || true // the field owns the keyboard while focused
}

side_wheel :: proc(a: ^App, x, y, delta: f32) -> bool {
	if !a.sidebar_open || x >= a.layout.side_w do return false
	step := delta / 120 * 3 * TREE_ROW_H
	if a.hall.open do a.hall.scroll = max(a.hall.scroll - step, 0)
	else do a.side.scroll = max(a.side.scroll - step, 0)
	invalidate(a)
	return true
}

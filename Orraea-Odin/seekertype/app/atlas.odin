package main

// Atlas: the shell's view of the ORRÆA backend. A dock under the editor (closed, split or
// full) holds the Graph (graph-render-v2 canvas beside the entity atlas), the Story
// (documents, chapters and paragraphs from the Pharos structural substrate, with the
// entities each paragraph mentions), Search (syve-bridge over the same source table) and
// Atlas control (the backend's own counters). The right rail adds an Inspector for
// whatever is selected. Everything shown is read from the published cohort.

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "core:time"
import win "core:sys/windows"
import core "../core"
import gx "../gfx"
import sc "../scene"
import be "../backend"
import tl "../tiles"

FOOTER_H :: 28
DOCK_TAB_H :: 36
DOCK_MIN_H :: core.DOCK_H_MIN
GRAPH_BAR_H :: 40
SPLIT_H :: 6
ROW_H :: 26

Dock_Mode :: enum u8 {Closed, Split, Full}
Dock_Tab :: enum u8 {Graph, Story, Search, Control, Tiles} // Tiles only while that view is open (tiles.odin)
Rail_Tab :: enum u8 {Inspector, Analytics, Kammi, Voice}
Focus :: enum u8 {Editor, Search, Control, Entities, Registry_Name, Meter_Target, Memory_Query, Side_Name, Voice_Field, Kammi_Field}

DOCK_TAB_NAMES := [Dock_Tab]string{.Graph = "Graph", .Story = "Story", .Search = "Search", .Control = "Atlas control", .Tiles = "Tiles"}
RAIL_TAB_NAMES := [Rail_Tab]string{.Inspector = "INSPECTOR", .Analytics = "ANALYTICS", .Kammi = "KAMMI", .Voice = "VOICE & CAST"}
KIND_PLURAL := [core.Entity_Kind]string{
	.Character = "Characters", .Location = "Locations", .NPC = "NPCs", .Faction = "Factions",
	.Event = "Events", .Concept = "Concepts", .Custom = "Custom",
}

Story_Row :: struct {
	kind:  u8, // 0 note, 1 chapter, 2 paragraph
	index: u32,
}

Atlas_UI :: struct {
	dock:        Dock_Mode,
	tab:         Dock_Tab,
	dock_h:      f32,
	rail:        Rail_Tab,
	filter:      int, // -1 = every kind
	scroll:      [Dock_Tab]f32,
	list_scroll: f32,
	rail_scroll: f32,
	query:       [256]u8,
	query_len:   int,
	focus:       Focus,
	inspect_tag: u64,
	inspect_idx: int,
	side_panel:  Side_Panel,
	side_query:  Text_Field,
	hub_scroll:  f32,
	palette_key: int, // swatch whose palette band is open; -1 = closed
	strip:       Graph_Strip_Kind,
	reg:         Registry_Editor,
	dirty:              bool,
	ready:              bool,
	worker_busy:        bool,
	search_pending:     bool,
	selected_stable_id: u64,
	cached_entities:    int,
	cached_cohort:      u64,
	cached_live_nodes:  u32,
	cached_live_edges:  u32,
	cached_apply_ms:    f64,
	slot:               int,
	rows:        [dynamic]Story_Row,
	evidence:    [dynamic]be.Evidence_Line,
	order:       [dynamic]int,
	refresh_ms:  f64,
	load_ms:     f64,
	refreshes:   u64,
	error:       string,
	list_rect:   [4]f32,
	body_rect:   [4]f32,
	rail_rect:   [4]f32,
	// Atlas control
	section:       Ctl_Section,
	review_sel:    u64, // relation key of the selected candidate; 0 = none
	review_scroll: f32,
	ledger_scroll: f32,
	ctl_scroll:    [Ctl_Section]f32,
	ctl_total:     f32,
	ctl_rect:      [4]f32,
	review_rect:   [4]f32,
}

// ------------------------------------------------------------------ lifecycle

@(private = "file")
exe_dir :: proc() -> string {
	buf: [1024]u16
	n := win.GetModuleFileNameW(nil, &buf[0], len(buf))
	exe, _ := win.utf16_to_utf8(buf[:n], context.temp_allocator)
	return strings.clone(filepath.dir(exe))
}

atlas_init :: proc(a: ^App) {
	u := &a.atlas
	u.dock = .Split
	u.tab = .Graph
	u.dock_h = 400
	u.filter = -1
	u.rows = make([dynamic]Story_Row, 0, 256)
	u.evidence = make([dynamic]be.Evidence_Line, 0, 32)
	u.order = make([dynamic]int, 0, 64)
	be.backend_init(&a.backend)
	atlas_worker_init(a)
	dir := exe_dir()
	a.shader_cull = strings.concatenate({dir, "\\shaders\\v2_cull_bricks.wgsl"})
	a.shader_render = strings.concatenate({dir, "\\shaders\\v2_render_bricks.wgsl"})
	delete(dir)
	a.atlas_dir = strings.concatenate({a.ws.root, "\\", core.META_DIR, "\\atlas"})
	_ = os.make_directory_all(a.atlas_dir)
	// the owner's review decisions live beside the notes, hash-chained and verified on open
	meta := strings.concatenate({a.ws.root, "\\", core.META_DIR}, context.temp_allocator)
	be.review_open(&a.backend, meta)
	// the owner's graph view and palette (R08 Style Hub), also beside the notes
	be.graph_style_open(&a.backend, meta)
	sync_entity_colors(a)
	u.palette_key = -1
}

atlas_destroy :: proc(a: ^App) {
	u := &a.atlas
	atlas_worker_stop(a)
	graph_gpu_destroy(&a.graph)
	be.backend_destroy(&a.backend)
	delete(u.rows)
	delete(u.evidence)
	delete(u.order)
	delete(a.shader_cull)
	delete(a.shader_render)
	delete(a.atlas_dir)
}

// Cold start: dispatches note loading + ingest to the background worker so the UI opens immediately.
atlas_load :: proc(a: ^App) {
	atlas_load_async(a)
}

atlas_note_saved :: proc(a: ^App, rel, title, markdown: string) {
	atlas_note_saved_async(a, rel, title, markdown)
	model_index_note_async(a, rel, title, markdown)
}

atlas_registry_changed :: proc(a: ^App) {
	atlas_registry_changed_async(a)
}

// Synchronous refresh (used by benches or when idle on UI thread).
atlas_refresh :: proc(a: ^App) {
	if a.atlas.worker_busy do return
	u := &a.atlas
	b := &a.backend
	u.dirty = false
	pending := be.backend_needs_refresh(b)
	if !pending && u.ready do return
	t0 := time.tick_now()
	if be.backend_pending(b) && !be.backend_commit(b) && b.stats.error != .Ok {
		u.error = "The backend refused the last update."
		return
	}
	sel_id: u64 = 0
	s := &b.scene
	if a.graph.selected >= 0 && int(a.graph.selected) < len(s.nodes) do sel_id = s.nodes[a.graph.selected].stable_id
	if !be.backend_build_story(b) {
		u.error = "No cohort is published yet."
		return
	}
	if !be.backend_build_scene(b, a.graph.space, false) {
		u.error = "The atlas scene did not compile."
		return
	}
	next := u.ready ? 1 - u.slot : 0
	if a.graph.engine_ok && a.graph.loaded_slot == next do graph_release_engine(&a.graph)
	// only the space on screen is written now; the others are written when first shown
	if !be.backend_write_archive(b, a.atlas_dir, next, a.graph.space) {
		u.error = "Writing the atlas archives failed."
	} else {
		u.error = ""
	}
	u.slot = next
	u.ready = true
	a.graph.hover = -1
	a.graph.selected = -1
	if sel_id != 0 do for nd, i in s.nodes do if nd.stable_id == sel_id {a.graph.selected = i32(i); break}
	atlas_rebuild_rows(a)
	atlas_validate_inspect(a)
	if u.query_len > 0 do be.backend_search(b, string(u.query[:u.query_len]))
	search_fuse(a)
	atlas_snapshot_counters(a)
	u.refreshes += 1
	u.refresh_ms = time.duration_milliseconds(time.tick_since(t0))
	if a.graph.canvas != nil do win.InvalidateRect(a.graph.canvas, nil, false)
	invalidate(a)
}

atlas_rebuild_rows :: proc(a: ^App) {
	u := &a.atlas
	b := &a.backend
	clear(&u.rows)
	pi := 0
	for n, ni in b.notes {
		if n.gone do continue
		append(&u.rows, Story_Row{0, u32(ni)})
		last: i32 = -1
		for pi < len(b.paras) && b.paras[pi].part == n.part_id {
			p := b.paras[pi]
			if p.chapter >= 0 && p.chapter != last {
				append(&u.rows, Story_Row{1, u32(p.chapter)})
				last = p.chapter
			}
			if !p.heading do append(&u.rows, Story_Row{2, u32(pi)})
			pi += 1
		}
	}
	clear(&u.order)
	for _, i in b.entities {
		if be.entity_is_retired(b, i) do continue
		append(&u.order, i)
	}
	ents := b.entities[:]
	context.user_ptr = &ents
	slice.sort_by(u.order[:], proc(x, y: int) -> bool {
		e := (^[]be.Entity_Ref)(context.user_ptr)^
		if e[x].mentions != e[y].mentions do return e[x].mentions > e[y].mentions
		return e[x].surface < e[y].surface
	})
}

atlas_validate_inspect :: proc(a: ^App) {
	u := &a.atlas
	b := &a.backend
	limit := 0
	switch u.inspect_tag {
	case be.REF_DOC:     limit = len(b.notes)
	case be.REF_CHAPTER: limit = len(b.chapters)
	case be.REF_PARA:    limit = len(b.paras)
	case be.REF_ENTITY:  limit = len(b.entities)
	}
	if u.inspect_idx >= limit || (u.inspect_tag == be.REF_ENTITY && be.entity_is_retired(b, u.inspect_idx)) do u.inspect_tag = 0
	clear(&u.evidence)
	if u.inspect_tag == be.REF_ENTITY do be.backend_entity_evidence(b, u.inspect_idx, &u.evidence, 60)
}

// ------------------------------------------------------------------ selection / navigation

scene_node_of :: proc(a: ^App, tag: u64, index: int) -> i32 {
	want := be.ref_make(tag, u64(index))
	for nd, i in a.backend.scene.nodes do if nd.ref == want do return i32(i)
	return -1
}

atlas_inspect :: proc(a: ^App, tag: u64, index: int, focus_graph := true) {
	if a.atlas.worker_busy do return
	u := &a.atlas
	u.inspect_tag = tag
	u.inspect_idx = index
	u.rail_scroll = 0
	atlas_validate_inspect(a)
	a.drawer_open = true
	u.rail = .Inspector
	if focus_graph {
		n := scene_node_of(a, tag, index)
		a.graph.selected = n
		if n >= 0 && a.graph.engine_ok {
			a.graph.target = a.backend.scene.draw[a.graph.space][n]
		}
		if a.graph.canvas != nil do win.InvalidateRect(a.graph.canvas, nil, false)
	}
	invalidate(a)
}

// From the graph: select (and inspect) a scene node; double-click also opens its source.
inspect_scene_node :: proc(a: ^App, i: int, open: bool) {
	if a.atlas.worker_busy do return
	s := &a.backend.scene
	if i < 0 || i >= len(s.nodes) do return
	r := s.nodes[i].ref
	atlas_inspect(a, be.ref_tag(r), be.ref_index(r), false)
	if open do atlas_open_ref(a, be.ref_tag(r), be.ref_index(r))
}

atlas_open_ref :: proc(a: ^App, tag: u64, index: int) {
	if a.atlas.worker_busy do return
	b := &a.backend
	switch tag {
	case be.REF_DOC:
		if idx := core.workspace_find(&a.ws, b.notes[index].rel); idx >= 0 && idx != a.note do open_note(a, idx)
	case be.REF_CHAPTER:
		c := b.chapters[index]
		atlas_reveal(a, int(c.part) - 1, c.start, c.end, false)
	case be.REF_PARA:
		p := b.paras[index]
		atlas_reveal(a, int(p.part) - 1, p.start, p.end, false)
	case be.REF_ENTITY:
		if be.entity_is_retired(b, index) do return
		for m in b.mentions do if int(m.entity) == index {
			atlas_reveal(a, int(m.part) - 1, m.start, m.end, true)
			break
		}
	}
}

@(private = "file")
is_markup :: proc "contextless" (c: u8) -> bool {
	switch c {
	case '*', '_', '`', '[', ']', '\n', '\r', '<', '>', '|', '~', '=', '#':
		return true
	}
	return false
}

// Makes room for the note when the dock covers it.
atlas_show_note :: proc(a: ^App) {
	if a.atlas.dock != .Full do return
	a.atlas.dock = .Split
	l := center_layout(a, a.center.x, a.center.w, a.gfx.height)
	a.view.vy, a.view.vh = l.editor_y, max(l.editor_h, 50)
}

// Opens the note and places the caret on a byte range of its source. Markdown offsets do
// not map to editor offsets, so the range is found as the k-th occurrence of a markup-free
// needle taken from it (a mention keeps its exact surface).
atlas_reveal :: proc(a: ^App, note: int, start, end: u32, select_range: bool) {
	b := &a.backend
	if note < 0 || note >= len(b.notes) do return
	idx := core.workspace_find(&a.ws, b.notes[note].rel)
	if idx < 0 do return
	if idx != a.note && !open_note(a, idx) do return
	atlas_show_note(a)
	bytes := be.backend_source_bytes(b, note)
	if int(end) > len(bytes) || start >= end do return
	lo := int(start)
	for lo < int(end) && (is_markup(bytes[lo]) || bytes[lo] == ' ' || (bytes[lo] >= '0' && bytes[lo] <= '9' && !select_range) || bytes[lo] == '-' || bytes[lo] == '.') do lo += 1
	hi := lo
	for hi < int(end) && hi - lo < 48 && !is_markup(bytes[hi]) do hi += 1
	for hi > lo && (bytes[hi - 1] & 0xC0) == 0x80 do hi -= 1
	if hi - lo < 2 do return
	needle := string(bytes[lo:hi])
	k := strings.count(string(bytes[:lo]), needle)
	for &blk, bi in a.ed.doc.blocks {
		t := string(blk.text[:])
		off := 0
		for {
			j := strings.index(t[off:], needle)
			if j < 0 do break
			if k == 0 {
				at := off + j
				p := core.Doc_Pos{bi, at}
				q := select_range ? core.Doc_Pos{bi, at + len(needle)} : p
				core.editor_set_selection(&a.ed, core.Selection{p, q})
				a.atlas.focus = .Editor
				win.SetFocus(a.hwnd)
				ensure_caret_visible(a)
				// center the target rather than pinning it to the edge
				c := caret_rect(a, p)
				a.view.scroll = clamp(c.y - a.view.vh * 0.35, 0, max(a.view.content_h - a.view.vh, 0))
				invalidate(a)
				return
			}
			k -= 1
			off += j + len(needle)
		}
	}
}

// ------------------------------------------------------------------ layout

Center_Layout :: struct {
	x, w:         f32,
	editor_y:     f32,
	editor_h:     f32,
	dock_y:       f32,
	dock_h:       f32,
	footer_y:     f32,
	bottom:       f32, // of the editor and dock: above the banner, Reader bar and footer
	banner_y:     f32,
	banner_h:     f32,
	reader_y:     f32,
	reader_h:     f32,
}

center_layout :: proc(a: ^App, x, w, height: f32) -> (l: Center_Layout) {
	u := &a.atlas
	l.x, l.w = x, w
	l.footer_y = height - FOOTER_H
	l.reader_h = a.tts.bar ? READER_BAR_H : 0
	l.reader_y = l.footer_y - l.reader_h
	l.banner_h = banner_height(a)
	l.banner_y = l.reader_y - l.banner_h
	l.bottom = l.banner_y
	avail := l.bottom - HEADER_H
	switch u.dock {
	case .Closed:
		l.editor_y, l.editor_h = HEADER_H, avail
	case .Split:
		dh := clamp(u.dock_h, DOCK_MIN_H, max(avail - 160, DOCK_MIN_H))
		l.dock_h = dh
		l.dock_y = l.bottom - dh
		l.editor_y, l.editor_h = HEADER_H, max(avail - dh - SPLIT_H, 0)
	case .Full:
		l.dock_y, l.dock_h = HEADER_H, avail
		l.editor_y, l.editor_h = HEADER_H, 0
	}
	return
}

// ------------------------------------------------------------------ dock painting

chip :: proc(a: ^App, id: Zone_Id, label: string, x, y, h: f32, active: bool, param := 0, accent: u32 = ACCENT) -> f32 {
	g := &a.gfx
	w, th := gx.measure_text(g, .UI_Small, label)
	bw := w + 18
	add_zone(a, id, x, y, bw, h, param)
	if active {
		gx.fill_round(g, x, y, bw, h, h / 2, ACCENT_DIM)
		gx.stroke_round(g, x, y, bw, h, h / 2, 1, accent, 0.7)
	} else if hovered(a, id, param) {
		gx.fill_round(g, x, y, bw, h, h / 2, 0x1d2725)
	}
	gx.draw_text(g, .UI_Small, label, x + 9, y + (h - th) / 2, active ? accent : SIDEBAR_TEXT)
	return bw
}

paint_dock :: proc(a: ^App, l: Center_Layout) {
	g := &a.gfx
	u := &a.atlas
	x, y, w, h := l.x, l.dock_y, l.w, l.dock_h
	if u.dock == .Split {
		sy := y - SPLIT_H
		add_zone(a, .Dock_Split, x, sy, w, SPLIT_H)
		gx.fill_rect(g, x, sy, w, SPLIT_H, a.drag == .Dock || hovered(a, .Dock_Split) ? 0x1c3a33 : CANVAS)
		gx.fill_round(g, x + w / 2 - 18, sy + 2, 36, 2, 1, BORDER)
	}
	add_zone(a, .Dock_Body, x, y, w, h)
	gx.fill_rect(g, x, y, w, h, SIDEBAR_BG)
	gx.fill_rect(g, x, y, w, 1, BORDER)
	// tab strip
	tx := x + 12
	tiles := u.tab == .Tiles
	for i in 0 ..< (tiles ? len(BENCH_NAMES) : len(Dock_Tab) - 1) {
		label := tiles ? BENCH_NAMES[tl.Bench(i)] : DOCK_TAB_NAMES[Dock_Tab(i)]
		tw, th := gx.measure_text(g, .UI_Bold, label)
		bw := tw + 24
		id: Zone_Id = tiles ? .Tiles_Bench : .Dock_Tab
		add_zone(a, id, tx, y + 1, bw, DOCK_TAB_H - 1, i)
		active := tiles ? a.tiles.bench == tl.Bench(i) : u.tab == Dock_Tab(i)
		if hovered(a, id, i) && !active do gx.fill_rect(g, tx, y + 1, bw, DOCK_TAB_H - 1, 0x182220)
		gx.draw_text(g, .UI_Bold, label, tx + 12, y + (DOCK_TAB_H - th) / 2, active ? TEXT : TEXT_MUTED)
		if active do gx.fill_rect(g, tx + 8, y + DOCK_TAB_H - 3, bw - 16, 2, ACCENT)
		tx += bw
	}
	// right side: mode controls
	rx := x + w - 12
	modes := [3]string{"Close", "Full", "Split"}
	for m, i in modes {
		mode := i == 0 ? Dock_Mode.Closed : (i == 1 ? Dock_Mode.Full : Dock_Mode.Split)
		mw, _ := gx.measure_text(g, .UI_Small, m)
		rx -= mw + 18
		chip(a, .Dock_Mode, m, rx, y + 8, 22, u.dock == mode, int(mode))
		rx -= 4
	}
	if u.error != "" {
		ew, eh := gx.measure_text(g, .UI_Small, u.error)
		gx.draw_text(g, .UI_Small, u.error, rx - ew - 12, y + (DOCK_TAB_H - eh) / 2, TOOLBAR_ERROR)
	}
	gx.fill_rect(g, x, y + DOCK_TAB_H, w, 1, BORDER)
	by := y + DOCK_TAB_H + 1
	bh := h - DOCK_TAB_H - 1
	show_canvas := false
	if tiles {
		a.backend.review.watched = false
		paint_tiles(a, x, by, w, bh)
		graph_place(a, false, 0, 0, 0, 0)
		return
	}
	if u.worker_busy {
		gx.draw_text(g, .UI, "Updating atlas in background…", x + 20, by + 18, TEXT_MUTED)
		graph_place(a, false, 0, 0, 0, 0)
		return
	}
	// the review list is only rebuilt on refresh while Atlas control is on screen
	a.backend.review.watched = u.tab == .Control
	switch u.tab {
	case .Graph:
		lw: f32 = 0
		if a.layout.list_shut do u.list_rect = {}
		else {
			lw = core.list_width(w, a.layout.list_w)
			paint_atlas_list(a, x, by, lw, bh)
		}
		show_canvas = paint_graph_area(a, x + lw, by, w - lw, bh)
		if lw > 0 { // the grip sits on the list's side: the graph is a window of its own
			add_zone(a, .Grip_List, x + lw - GRIP_W, by, GRIP_W, bh)
			if a.drag == .List || (a.drag == .None && hovered(a, .Grip_List)) do gx.fill_rect(g, x + lw - 2, by, 2, bh, ACCENT, 0.7)
		}
	case .Story:
		paint_story(a, x, by, w, bh)
	case .Search:
		paint_search(a, x, by, w, bh)
	case .Control:
		paint_control(a, x, by, w, bh)
	case .Tiles:
	}
	if !show_canvas do graph_place(a, false, 0, 0, 0, 0)
}

// ------------------------------------------------------------------ story

paint_story :: proc(a: ^App, x, y, w, h: f32) {
	g := &a.gfx
	u := &a.atlas
	b := &a.backend
	u.body_rect = {x, y, w, h}
	gx.clip_push(g, x, y, w, h)
	defer gx.clip_pop(g)
	if len(u.rows) == 0 {
		gx.draw_text(g, .UI, "No story yet. Notes appear here once they are saved.", x + 20, y + 18, TEXT_MUTED)
		return
	}
	total := f32(len(u.rows)) * ROW_H + 16
	u.scroll[.Story] = clamp(u.scroll[.Story], 0, max(total - h, 0))
	first := int(u.scroll[.Story] / ROW_H)
	ry := y + 8 + f32(first) * ROW_H - u.scroll[.Story]
	buf: [160]u8
	for ri := first; ri < len(u.rows) && ry < y + h; ri += 1 {
		r := u.rows[ri]
		switch r.kind {
		case 0:
			n := b.notes[r.index]
			chapters, paras, mentions := 0, 0, 0
			for c in b.chapters do if c.part == n.part_id do chapters += 1
			for p in b.paras do if p.part == n.part_id {
				paras += 1
				for m in b.mentions[p.mentions[0]:p.mentions[1]] {
					if !be.entity_is_retired(b, int(m.entity)) do mentions += 1
				}
			}
			add_zone(a, .Story_Row, x + 8, ry, w - 16, ROW_H, ri)
			if hovered(a, .Story_Row, ri) do gx.fill_round(g, x + 8, ry, w - 16, ROW_H, 6, SIDEBAR_HOVER)
			gx.fill_round(g, x + 18, ry + 7, 9, 12, 2, ACCENT)
			gx.draw_text(g, .UI_Bold, n.title, x + 36, ry + 4, TEXT, 1, w * 0.5)
			meta := fmt.bprintf(buf[:], "%d chapters · %d paragraphs · %d mentions", chapters, paras, mentions)
			mw, _ := gx.measure_text(g, .UI_Small, meta)
			gx.draw_text(g, .UI_Small, meta, x + w - 20 - mw, ry + 6, TEXT_MUTED)
		case 1:
			c := b.chapters[r.index]
			add_zone(a, .Story_Row, x + 8, ry, w - 16, ROW_H, ri)
			sel := u.inspect_tag == be.REF_CHAPTER && u.inspect_idx == int(r.index)
			if sel do gx.fill_round(g, x + 8, ry, w - 16, ROW_H, 6, SIDEBAR_SEL)
			else if hovered(a, .Story_Row, ri) do gx.fill_round(g, x + 8, ry, w - 16, ROW_H, 6, SIDEBAR_HOVER)
			title := c.title != "" ? c.title : be.backend_excerpt(b, c.part, c.start, c.end, 60)
			gx.fill_rect(g, x + 30, ry + 8, 2, 10, 0xa78bfa)
			gx.draw_text(g, .UI_Bold, title, x + 40, ry + 4, 0xd8ccff, 1, w - 80)
		case 2:
			p := b.paras[r.index]
			add_zone(a, .Story_Row, x + 8, ry, w - 16, ROW_H, ri)
			sel := u.inspect_tag == be.REF_PARA && u.inspect_idx == int(r.index)
			if sel do gx.fill_round(g, x + 8, ry, w - 16, ROW_H, 6, SIDEBAR_SEL)
			else if hovered(a, .Story_Row, ri) do gx.fill_round(g, x + 8, ry, w - 16, ROW_H, 6, SIDEBAR_HOVER)
			gx.fill_rect(g, x + 44, ry + 4, 1, ROW_H - 8, BORDER)
			if p.dialogue do gx.draw_text(g, .UI_Small, "“", x + 50, ry + 4, 0xfbbf24)
			// entity dots on the right, text in between
			ms := b.mentions[p.mentions[0]:p.mentions[1]]
			dx := x + w - 24
			seen: [12]i32
			ns := 0
			for m in ms {
				if be.entity_is_retired(b, int(m.entity)) do continue
				dup := false
				for q in seen[:ns] do if q == m.entity do dup = true
				if dup || ns == len(seen) do continue
				seen[ns] = m.entity
				ns += 1
			}
			names_w: f32 = 0
			for k := ns - 1; k >= 0; k -= 1 {
				e := b.entities[seen[k]]
				ew, eh := gx.measure_text(g, .UI_Small, e.surface)
				if names_w + ew + 22 > w * 0.4 do break
				dx -= ew + 16
				gx.fill_round(g, dx - 4, ry + 4, ew + 14, ROW_H - 8, 8, 0x16211f)
				gx.fill_circle(g, dx + 3, ry + ROW_H / 2, 2.5, entity_color(e.kind))
				gx.draw_text(g, .UI_Small, e.surface, dx + 9, ry + (ROW_H - eh) / 2, SIDEBAR_TEXT)
				dx -= 6
				names_w += ew + 22
			}
			ex := be.backend_excerpt(b, p.part, p.start, p.end, 240)
			gx.clip_push(g, x + 62, ry, max(dx - x - 74, 0), ROW_H)
			gx.draw_text(g, .UI, ex, x + 62, ry + 4, TEXT_MUTED, 1, 4000)
			gx.clip_pop(g)
		}
		ry += ROW_H
	}
}

// ------------------------------------------------------------------ search

paint_search :: proc(a: ^App, x, y, w, h: f32) {
	g := &a.gfx
	u := &a.atlas
	b := &a.backend
	u.body_rect = {x, y, w, h}
	iw := min(w - 40, max(w * 0.6, 300), 640)
	add_zone(a, .Search_Input, x + 20, y + 14, iw, 34)
	focused := u.focus == .Search
	gx.fill_round(g, x + 20, y + 14, iw, 34, 8, 0x0d1312)
	gx.stroke_round(g, x + 20, y + 14, iw, 34, 8, 1, focused ? ACCENT : BORDER, focused ? 0.8 : 1)
	q := string(u.query[:u.query_len])
	shown := q != "" ? q : "Search every note (Ctrl+K)"
	tw, th := gx.measure_text(g, .UI, shown)
	gx.draw_text(g, .UI, shown, x + 34, y + 14 + (34 - th) / 2, q != "" ? TEXT : TEXT_MUTED, 1, iw - 28)
	if focused && a.caret_on do gx.fill_rect(g, x + 34 + (q != "" ? min(tw, iw - 28) : 0), y + 22, 1.5, 18, ACCENT)
	buf: [128]u8
	mu := &a.mui
	if q != "" {
		st := b.stats
		sem := "semantic off"
		switch {
		case mu.disabled: sem = "semantic off (--no-models)"
		case mu.state == .Ready: sem = fmt.tprintf("semantic %d · %.1f ms · %d paragraphs", len(mu.sem_hits), mu.sem_ms, mu.paragraphs)
		case mu.state == .Failed: sem = "semantic unavailable"
		case: sem = "semantic warming"
		}
		meta := fmt.bprintf(buf[:], "%d hits · lexical %d · %.2f ms · %s", len(mu.fused), len(b.hits), st.last_search_ms, sem)
		if w - iw - 60 > 40 do gx.draw_text_line(g, .UI_Small, meta, x + 20 + iw + 14, y + 24, TEXT_MUTED, w - iw - 60)
	}
	ly := y + 60
	lh := h - 60
	gx.clip_push(g, x, ly, w, lh)
	defer gx.clip_pop(g)
	HIT_H :: 58
	total := f32(len(mu.fused)) * HIT_H
	u.scroll[.Search] = clamp(u.scroll[.Search], 0, max(total - lh, 0))
	ry := ly - u.scroll[.Search]
	for hit, i in mu.fused {
		if ry + HIT_H < ly {
			ry += HIT_H
			continue
		}
		if ry > y + h do break
		add_zone(a, .Search_Hit, x + 12, ry, w - 24, HIT_H - 4, i)
		if hovered(a, .Search_Hit, i) do gx.fill_round(g, x + 12, ry, w - 24, HIT_H - 4, 8, SIDEBAR_HOVER)
		n := b.notes[hit.note]
		gx.draw_text(g, .UI_Bold, n.title, x + 26, ry + 6, TEXT, 1, w * 0.5)
		meta: string
		switch {
		case hit.lex_rank > 0 && hit.sem_rank > 0: meta = fmt.bprintf(buf[:], "lexical #%d · semantic %.2f", hit.lex_rank, hit.sem_score)
		case hit.lex_rank > 0: meta = fmt.bprintf(buf[:], "lexical #%d · score %.2f", hit.lex_rank, max(hit.lex_score, 0))
		case: meta = fmt.bprintf(buf[:], "semantic %.2f", hit.sem_score)
		}
		mw, _ := gx.measure_text(g, .UI_Small, meta)
		gx.draw_text(g, .UI_Small, meta, x + w - 28 - mw, ry + 8, TEXT_MUTED)
		excerpt, _ := strings.replace_all(hit.excerpt, "\n", " ", context.temp_allocator)
		gx.draw_text_line(g, .UI, excerpt, x + 26, ry + 28, SIDEBAR_TEXT, w - 56)
		ry += HIT_H
	}
	if q != "" && len(mu.fused) == 0 do gx.draw_text(g, .UI, "Nothing matches.", x + 26, ly + 8, TEXT_MUTED)
}

atlas_search_changed :: proc(a: ^App) {
	u := &a.atlas
	u.scroll[.Search] = 0
	if u.worker_busy {
		u.search_pending = true
		invalidate(a)
		return
	}
	q := string(u.query[:u.query_len])
	model_search_async(a, q)
	b := &a.backend
	quick := b.bridge_ok && b.stats.index_build_ms < 40 // a small workspace: not worth handing over
	if len(strings.trim_space(q)) > 0 && !quick && !be.backend_search_ready(b) {
		atlas_worker_push(a, Worker_Job{kind = .Search, query = strings.clone(q)})
	} else {
		be.backend_search(b, q)
		search_fuse(a)
	}
	invalidate(a)
}

// ------------------------------------------------------------------ inspector

paint_inspector :: proc(a: ^App, x, y, w, h: f32) {
	g := &a.gfx
	u := &a.atlas
	b := &a.backend
	u.rail_rect = {x, y, w, h}
	gx.clip_push(g, x, y, w, h)
	defer gx.clip_pop(g)
	iy := y + 16 - u.rail_scroll
	buf: [160]u8
	if u.worker_busy {
		gx.draw_text(g, .UI, "Updating atlas in background…", x + 16, iy, TEXT_MUTED, 1, w - 32)
		return
	}
	if u.inspect_tag == 0 {
		gx.draw_text(g, .UI, "Select a node in the graph, an entity in the atlas or a row in the story.", x + 16, iy, TEXT_MUTED, 1, w - 32)
		return
	}
	wrap :: proc(a: ^App, role: gx.Font_Role, s: string, x, y, w: f32, c: u32) -> f32 {
		l := gx.gfx_layout(&a.gfx, role, s, w)
		if l == nil do return 0
		gx.draw_layout(&a.gfx, l, x, y, c)
		m := gx.layout_metrics(l)
		gx.com_release(&l)
		return m.height
	}
	switch u.inspect_tag {
	case be.REF_ENTITY:
		e := b.entities[u.inspect_idx]
		col := entity_color(e.kind)
		gx.fill_circle(g, x + 22, iy + 13, 6, col)
		gx.draw_text(g, .H4, e.surface, x + 36, iy, TEXT, 1, w - 52)
		iy += 34
		kind := len(e.label) > 0 ? e.label : core.entity_kind_name(e.kind)
		gx.draw_text(g, .UI_Small, strings.to_upper(kind, context.temp_allocator), x + 16, iy, col)
		iy += 22
		gx.draw_text(g, .UI, fmt.bprintf(buf[:], "%d mentions in %d notes", e.mentions, e.notes), x + 16, iy, SIDEBAR_TEXT)
		iy += 22
		node := scene_node_of(a, be.REF_ENTITY, u.inspect_idx)
		deg: u32 = 0
		if node >= 0 do deg = b.scene.nodes[node].degree
		gx.draw_text(g, .UI_Mono, fmt.bprintf(buf[:], "authority %016x · degree %d", e.id, deg), x + 16, iy, TEXT_MUTED, 1, w - 32)
		iy += 30
		gx.draw_text(g, .UI_Small, "EVIDENCE", x + 16, iy, TEXT_MUTED)
		iy += 22
		last_note := -1
		for ev, i in u.evidence {
			if ev.note != last_note {
				gx.draw_text(g, .UI_Small, b.notes[ev.note].title, x + 16, iy + 2, ACCENT, 1, w - 32)
				iy += 22
				last_note = ev.note
			}
			line := strings.concatenate({strings.trim_left_space(ev.before), ev.hit, strings.trim_right_space(ev.after)}, context.temp_allocator)
			l := gx.gfx_layout(g, .UI, line, w - 40)
			lh: f32 = 20
			if l != nil {
				lh = gx.layout_metrics(l).height
			}
			add_zone(a, .Inspect_Evidence, x + 8, iy - 5, w - 16, lh + 10, i)
			if hovered(a, .Inspect_Evidence, i) do gx.fill_round(g, x + 8, iy - 5, w - 16, lh + 10, 6, SIDEBAR_HOVER)
			if l != nil {
				gx.draw_layout(g, l, x + 20, iy, SIDEBAR_TEXT)
				// underline the mention itself, using the layout's own hit test
				before := len(strings.trim_left_space(ev.before))
				hx, hy: f32
				m: gx.DWRITE_HIT_TEST_METRICS
				pos := u32(utf16_len(line[:before]))
				l.vt.HitTestTextPosition(l, pos, false, &hx, &hy, &m)
				hw, _ := gx.measure_text(g, .UI, ev.hit)
				gx.fill_rect(g, x + 20 + hx, iy + m.top + m.height - 2, hw, 1.5, col)
				gx.com_release(&l)
			}
			iy += lh + 14
			if iy > y + h + 400 do break
		}
	case be.REF_PARA:
		p := b.paras[u.inspect_idx]
		n := b.notes[p.part - 1]
		crumb := n.title
		if p.chapter >= 0 {
			c := b.chapters[p.chapter]
			crumb = strings.concatenate({n.title, "  ›  ", c.title != "" ? c.title : "Chapter"}, context.temp_allocator)
		}
		gx.draw_text(g, .UI_Small, crumb, x + 16, iy, ACCENT, 1, w - 32)
		iy += 22
		gx.draw_text(g, .UI_Small, fmt.bprintf(buf[:], "PARAGRAPH · %d tokens%s", p.tokens, p.dialogue ? " · dialogue" : ""), x + 16, iy, TEXT_MUTED)
		iy += 24
		text := be.backend_excerpt(b, p.part, p.start, p.end, 1200)
		iy += wrap(a, .UI, text, x + 16, iy, w - 32, TEXT) + 16
		add_zone(a, .Inspect_Open, x + 16, iy, 120, 26)
		button(a, .Inspect_Open, "Open in note", x + 16, iy, 26, false, 0, .UI, ACCENT)
		iy += 40
		gx.draw_text(g, .UI_Small, "ENTITIES HERE", x + 16, iy, TEXT_MUTED)
		iy += 22
		ms := b.mentions[p.mentions[0]:p.mentions[1]]
		for m, k in ms {
			if be.entity_is_retired(b, int(m.entity)) do continue
			dup := false
			for q in ms[:k] do if q.entity == m.entity do dup = true
			if dup do continue
			e := b.entities[m.entity]
			add_zone(a, .Inspect_Entity, x + 8, iy - 2, w - 16, 26, int(m.entity))
			if hovered(a, .Inspect_Entity, int(m.entity)) do gx.fill_round(g, x + 8, iy - 2, w - 16, 26, 6, SIDEBAR_HOVER)
			gx.fill_circle(g, x + 22, iy + 11, 4, entity_color(e.kind))
			gx.draw_text(g, .UI, e.surface, x + 34, iy + 2, SIDEBAR_TEXT, 1, w - 60)
			iy += 28
		}
	case be.REF_CHAPTER:
		c := b.chapters[u.inspect_idx]
		n := b.notes[c.part - 1]
		gx.draw_text(g, .UI_Small, n.title, x + 16, iy, ACCENT, 1, w - 32)
		iy += 22
		gx.draw_text(g, .H4, c.title != "" ? c.title : "Chapter", x + 16, iy, TEXT, 1, w - 32)
		iy += 34
		np := int(c.paras[1]) - int(c.paras[0])
		counts := make([]u32, len(b.entities), context.temp_allocator)
		for pi in c.paras[0] ..< c.paras[1] {
			if int(pi) >= len(b.paras) do break
			p := b.paras[pi]
			for m in b.mentions[p.mentions[0]:p.mentions[1]] do if !be.entity_is_retired(b, int(m.entity)) do counts[m.entity] += 1
		}
		gx.draw_text(g, .UI, fmt.bprintf(buf[:], "%d paragraphs", np), x + 16, iy, SIDEBAR_TEXT)
		iy += 26
		button(a, .Inspect_Open, "Open in note", x + 16, iy, 26, false, 0, .UI, ACCENT)
		iy += 40
		gx.draw_text(g, .UI_Small, "CAST OF THIS CHAPTER", x + 16, iy, TEXT_MUTED)
		iy += 22
		for i in u.order {
			if counts[i] == 0 do continue
			e := b.entities[i]
			add_zone(a, .Inspect_Entity, x + 8, iy - 2, w - 16, 26, i)
			if hovered(a, .Inspect_Entity, i) do gx.fill_round(g, x + 8, iy - 2, w - 16, 26, 6, SIDEBAR_HOVER)
			gx.fill_circle(g, x + 22, iy + 11, 4, entity_color(e.kind))
			gx.draw_text(g, .UI, e.surface, x + 34, iy + 2, SIDEBAR_TEXT, 1, w - 100)
			cs := fmt.bprintf(buf[:], "%d", counts[i])
			cw, _ := gx.measure_text(g, .UI_Mono, cs)
			gx.draw_text(g, .UI_Mono, cs, x + w - 22 - cw, iy + 3, TEXT_MUTED)
			iy += 28
		}
	case be.REF_DOC:
		n := b.notes[u.inspect_idx]
		gx.draw_text(g, .H4, n.title, x + 16, iy, TEXT, 1, w - 32)
		iy += 34
		chapters, paras, mentions := 0, 0, 0
		for c in b.chapters do if c.part == n.part_id do chapters += 1
		for p in b.paras do if p.part == n.part_id {
			paras += 1
			for m in b.mentions[p.mentions[0]:p.mentions[1]] {
				if !be.entity_is_retired(b, int(m.entity)) do mentions += 1
			}
		}
		hb: [12]u8
		kv :: proc(a: ^App, x, y, w: f32, k, v: string) {
			gx.draw_text(&a.gfx, .UI_Small, k, x + 16, y, TEXT_MUTED)
			vw, _ := gx.measure_text(&a.gfx, .UI_Mono, v)
			gx.draw_text(&a.gfx, .UI_Mono, v, x + w - 16 - vw, y, TEXT)
		}
		kv(a, x, iy, w, "Chapters", fmt.bprintf(buf[:], "%d", chapters)); iy += 22
		kv(a, x, iy, w, "Paragraphs", fmt.bprintf(buf[:], "%d", paras)); iy += 22
		kv(a, x, iy, w, "Mentions", fmt.bprintf(buf[:], "%d", mentions)); iy += 22
		kv(a, x, iy, w, "Bytes", fmt.bprintf(buf[:], "%d", n.bytes)); iy += 22
		kv(a, x, iy, w, "Revision", fmt.bprintf(buf[:], "%d", n.rev)); iy += 22
		kv(a, x, iy, w, "BLAKE3", be.short_hex(n.digest, hb[:])); iy += 30
		button(a, .Inspect_Open, "Open note", x + 16, iy, 26, false, 0, .UI, ACCENT)
	}
}

@(private = "file")
utf16_len :: proc(s: string) -> int {
	n := 0
	for r in s do n += r >= 0x10000 ? 2 : 1
	return n
}

// ------------------------------------------------------------------ footer

// Length bands and their colours, from R08's footer.
Length_Band :: enum u8 {Healthy, Rising, Caution, Warning, Danger, Over}

BAND_COLORS := [Length_Band][2]u32{
	.Healthy = {0x32cd32, 0x00ff7f}, .Rising = {0x32cd32, 0x7cfc00}, .Caution = {0x9acd32, 0xadff2f},
	.Warning = {0xffa500, 0xffd700}, .Danger = {0xffa500, 0xff6347}, .Over = {0xff4500, 0xff0000},
}

word_band :: proc(n: int) -> Length_Band {
	switch {
	case n >= 7500: return .Over
	case n >= 6000: return .Danger
	case n >= 4500: return .Warning
	case n >= 3000: return .Caution
	}
	return .Healthy
}

char_band :: proc(n: int) -> Length_Band {
	switch {
	case n >= 50000: return .Over
	case n >= 42500: return .Danger
	case n >= 40000: return .Warning
	case n >= 25000: return .Caution
	case n >= 15000: return .Rising
	}
	return .Healthy
}

PULSE_MS :: 5200

// A count that enters Warning or worse pulses briefly, then holds its colour.
Footer_Pulse :: struct {
	words, chars: Length_Band,
	start:        u32,
	on:           bool,
}

@(private = "file")
band_color :: proc(a: ^App, b: Length_Band) -> u32 {
	c := BAND_COLORS[b]
	if !a.pulse.on || b < .Warning do return c[0]
	t := f32((GetTickCount() - a.pulse.start) % 1300) / 650
	if t > 1 do t = 2 - t
	out: u32
	for shift in ([3]uint{16, 8, 0}) {
		x, y := f32(c[0] >> shift & 0xff), f32(c[1] >> shift & 0xff)
		out |= u32(x + (y - x) * t) << shift
	}
	return out
}

paint_footer :: proc(a: ^App, l: Center_Layout) {
	g := &a.gfx
	u := &a.atlas
	b := &a.backend
	y := l.footer_y
	gx.fill_rect(g, l.x, y, l.w, FOOTER_H, SURFACE)
	gx.fill_rect(g, l.x, y, l.w, 1, BORDER)
	buf: [128]u8
	_, th := gx.measure_text(g, .UI_Small, "Ag")
	ty := y + (FOOTER_H - th) / 2

	// left: the dock's two toggles
	fx := l.x + 8
	ent_n := u.worker_busy ? u.cached_entities : be.backend_active_entities(b)
	fx += chip(a, .Footer_Atlas, fmt.bprintf(buf[:], "ATLAS · %d ENTITIES", ent_n), fx, y + 4, 20, u.dock != .Closed && u.tab != .Tiles) + 4
	fx += chip(a, .Footer_Full, u.dock == .Full ? "RESTORE" : "FULL", fx, y + 4, 20, u.dock == .Full) + 10

	// right, from the edge in: right panel, Voice & Cast, Files, Reader
	rx := l.x + l.w - 8
	right_chip :: proc(a: ^App, id: Zone_Id, label: string, rx: ^f32, y: f32, active: bool) {
		w, _ := gx.measure_text(&a.gfx, .UI_Small, label)
		rx^ -= w + 18
		chip(a, id, label, rx^, y, 20, active)
		rx^ -= 4
	}
	on_voice := a.drawer_open && u.rail == .Voice
	if !on_voice {
		// names the page that is up; a click closes it (closed: opens the Inspector)
		right_chip(a, .Footer_Inspector, a.drawer_open ? RAIL_TAB_NAMES[u.rail] : "INSPECTOR", &rx, y + 4, a.drawer_open)
	}
	if on_voice || a.tts.bar do right_chip(a, .Footer_Voice, "VOICE & CAST", &rx, y + 4, on_voice)
	if !a.sidebar_open do right_chip(a, .Footer_Files, "FILES", &rx, y + 4, false)
	right_chip(a, .Footer_Reader, "READER", &rx, y + 4, a.tts.bar)
	rx -= 8

	// counts, coloured by length
	st := note_stats(a)
	wb, cb := word_band(st.words), char_band(st.chars)
	p := &a.pulse
	if (wb > p.words && wb >= .Warning) || (cb > p.chars && cb >= .Warning) {
		if !g.immediate && a.hwnd != nil {
			p.on, p.start = true, GetTickCount()
			win.SetTimer(a.hwnd, TIMER_PULSE, 50, nil)
		}
	}
	p.words, p.chars = wb, cb
	alert := side_confirm(a)
	if alert == "" do alert = save_alert(a)
	aw: f32 = 0
	if alert != "" do aw, _ = gx.measure_text(g, .UI_Small, alert)
	cs := fmt.bprintf(buf[:], "%d chars", st.chars)
	cw, _ := gx.measure_text(g, .UI_Small, cs)
	wbuf: [32]u8
	ws := fmt.bprintf(wbuf[:], "%d words", st.words)
	ww, _ := gx.measure_text(g, .UI_Small, ws)
	if rx - cw - ww - 12 > fx + (alert != "" ? aw + 12 : 0) { // an alert outranks the counts
		rx -= cw
		gx.draw_text(g, .UI_Small, cs, rx, ty, band_color(a, cb))
		rx -= ww + 12
		gx.draw_text(g, .UI_Small, ws, rx, ty, band_color(a, wb))
		rx -= 14
	}

	// middle: what needs attention, or else the graph's state
	room := rx - fx
	if room < 40 do return
	gx.clip_push(g, fx, y, room, FOOTER_H)
	defer gx.clip_pop(g)
	if alert != "" {
		gx.draw_text(g, .UI_Small, alert, fx, ty, ALERT)
		return
	}
	info := ""
	if u.worker_busy {
		info = u.ready ? fmt.bprintf(buf[:], "COHORT #%d · SYNCING…", u.cached_cohort) : "LOADING ATLAS…"
	} else if u.ready {
		s := b.stats
		info = fmt.bprintf(buf[:], "COHORT #%d · %d NODES · %d EDGES · APPLY %.2f MS", s.meta.cohort_id, s.live_nodes, s.live_edges, s.last_apply_ms)
		if iw, _ := gx.measure_text(g, .UI_Small, info); iw > room do info = fmt.bprintf(buf[:], "%d NODES · %d EDGES", s.live_nodes, s.live_edges)
	}
	if iw, _ := gx.measure_text(g, .UI_Small, info); info != "" && iw <= room do gx.draw_text(g, .UI_Small, info, fx, ty, TEXT_MUTED)
}

// ------------------------------------------------------------------ input

atlas_wheel :: proc(a: ^App, x, y, delta: f32) -> bool {
	u := &a.atlas
	inside :: proc(r: [4]f32, x, y: f32) -> bool {return x >= r[0] && x < r[0] + r[2] && y >= r[1] && y < r[1] + r[3]}
	step := -delta / 120 * 72
	if a.drawer_open && (u.rail == .Inspector || u.rail == .Analytics || u.rail == .Voice || u.rail == .Kammi) && inside(u.rail_rect, x, y) {
		u.rail_scroll = max(u.rail_scroll + step, 0)
		if step < 0 do a.kammi.ui.stick = false
		invalidate(a)
		return true
	}
	if u.dock == .Closed do return false
	if u.tab == .Control do return atlas_control_wheel(a, x, y, step)
	if u.tab == .Graph && inside(u.list_rect, x, y) {
		if u.side_panel == .Style_Hub do u.hub_scroll = max(u.hub_scroll + step, 0)
		else do u.list_scroll = max(u.list_scroll + step, 0)
		invalidate(a)
		return true
	}
	if u.tab != .Graph && inside(u.body_rect, x, y) {
		u.scroll[u.tab] = max(u.scroll[u.tab] + step, 0)
		invalidate(a)
		return true
	}
	return false
}

atlas_zone_click :: proc(a: ^App, z: Zone) -> bool {
	u := &a.atlas
	b := &a.backend
	p := &a.graph
	if z.id != .Search_Input && u.focus == .Search do u.focus = .Editor
	if atlas_control_click(a, z) do return true
	if u.focus == .Control do u.focus = .Editor
	if graph_sidebar_click(a, z) || graph_controls_click(a, z) do return true
	#partial switch z.id {
	case .Dock_Tab:
		u.tab = Dock_Tab(z.param)
		if u.dock == .Closed do u.dock = .Split
		if u.tab == .Search do u.focus = .Search
	case .Dock_Mode:
		if Dock_Mode(z.param) == .Closed && u.tab == .Tiles do tiles_leave(a)
		else do u.dock = Dock_Mode(z.param)
	case .Dock_Split:
		a.drag = .Dock
		win.SetCapture(a.hwnd)
	case .Footer_Atlas, .Header_Atlas:
		if u.tab == .Tiles { // the Atlas in its place
			tiles_leave(a)
			if u.dock == .Closed do u.dock = .Split
		} else do u.dock = u.dock == .Closed ? .Split : .Closed
	case .Footer_Full:
		u.dock = u.dock == .Full ? .Split : .Full
	case .Footer_Files:
		a.sidebar_open = true
		a.hall.open = false // Files is the workspace tree, not the Hall
	case .Footer_Inspector:
		if a.drawer_open do a.drawer_open = false
		else {
			a.drawer_open = true
			u.rail = .Inspector
		}
	case .Rail_Tab:
		u.rail = Rail_Tab(z.param)
		u.rail_scroll = 0
	case .Atlas_Filter:
		u.filter = u.filter == z.param ? -1 : z.param
		u.list_scroll = 0
	case .Atlas_Entity:
		atlas_inspect(a, be.REF_ENTITY, z.param)
	case .Inspect_Entity:
		atlas_inspect(a, be.REF_ENTITY, z.param)
	case .Inspect_Evidence:
		if z.param < len(u.evidence) {
			ev := u.evidence[z.param]
			atlas_reveal(a, ev.note, ev.start, ev.end, true)
		}
	case .Inspect_Open:
		atlas_open_ref(a, u.inspect_tag, u.inspect_idx)
	case .Graph_Space:
		p.space = sc.Space(z.param)
		if p.canvas != nil do win.InvalidateRect(p.canvas, nil, false)
	case .Graph_Mode:
		map_mode := z.param == 1
		if map_mode != p.map_mode {
			p.map_mode = map_mode
			if !u.worker_busy do graph_fit(p, &b.scene, true)
			if p.canvas != nil do win.InvalidateRect(p.canvas, nil, false)
		}
	case .Graph_Edges:
		p.show_edges = !p.show_edges
		if p.canvas != nil do win.InvalidateRect(p.canvas, nil, false)
	case .Graph_Labels:
		p.show_labels = !p.show_labels
		if p.canvas != nil do win.InvalidateRect(p.canvas, nil, false)
	case .Graph_Fit:
		if !u.worker_busy do graph_fit(p, &b.scene, false)
		if p.canvas != nil do win.InvalidateRect(p.canvas, nil, false)
	case .Story_Row:
		if z.param < len(u.rows) {
			r := u.rows[z.param]
			tag := r.kind == 0 ? be.REF_DOC : (r.kind == 1 ? be.REF_CHAPTER : be.REF_PARA)
			atlas_inspect(a, tag, int(r.index))
			atlas_open_ref(a, tag, int(r.index))
		}
	case .Search_Input:
		u.focus = .Search
	case .Search_Hit:
		if z.param < len(a.mui.fused) {
			h := a.mui.fused[z.param]
			atlas_reveal(a, h.note, h.start, h.end, false)
		}
	case .Dock_Body:
	case:
		return false
	}
	invalidate(a)
	return true
}

// Search box keys. Returns true when the key was consumed.
atlas_search_key :: proc(a: ^App, vk: u32) -> bool {
	u := &a.atlas
	if u.focus != .Search do return false
	switch vk {
	case win.VK_ESCAPE:
		u.focus = .Editor
	case win.VK_BACK:
		if u.query_len > 0 {
			u.query_len = core.utf8_prev(u.query[:u.query_len], u.query_len)
			atlas_search_changed(a)
		}
	case win.VK_RETURN:
		if len(a.mui.fused) > 0 { // the top row as shown, lexical or semantic
			h := a.mui.fused[0]
			atlas_reveal(a, h.note, h.start, h.end, false)
		}
	case 'V':
		if !key_down(win.VK_CONTROL) do return false
		if s, ok := clipboard_paste(a); ok {
			line, _ := strings.replace_all(strings.trim_space(s), "\n", " ", context.temp_allocator)
			_ = atlas_search_char(a, line)
		}
	case:
		return false
	}
	invalidate(a)
	return true
}

atlas_search_char :: proc(a: ^App, s: string) -> bool {
	u := &a.atlas
	if u.focus == .Control do return true // letters are commands on the control page
	if u.focus != .Search do return false
	if u.query_len + len(s) <= len(u.query) {
		copy(u.query[u.query_len:], s)
		u.query_len += len(s)
		atlas_search_changed(a)
	}
	return true
}

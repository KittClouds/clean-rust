package main

// Shell chrome: header, workspace sidebar, selection toolbar with its block menu,
// entity-tag and link panels, and the KAMMI drawer. Hit zones are rebuilt every frame
// into a fixed array, so the chrome allocates nothing in steady state.

import "core:fmt"
import "core:unicode"
import core "../core"
import gx "../gfx"

Zone_Id :: enum u8 {
	None,
	Rail,
	Sidebar_Note,
	Sidebar_New,
	Sidebar_Close,
	Side_New_Folder,
	Side_Hall,
	Ws_Search,
	Side_Files,
	Side_Folder,
	Side_Name,
	Side_Props,
	Side_Rename,
	Side_Delete,
	Side_Undo,
	Hall_Files,
	Hall_Refresh,
	Hall_Series,
	Hall_Book,
	Hall_Chapter,
	Hall_Save,
	Hall_Discard,
	Hall_History,
	Hall_Restore,
	Header_Kammi,
	Kammi_Page,
	Kammi_Tab,
	Kammi_New,
	Kammi_Note,
	Kammi_Compose,
	Kammi_Send,
	Kammi_Stop,
	Kammi_Strip,
	Kammi_Search,
	Kammi_Open,
	Kammi_Delete,
	Kammi_Copy,
	Kammi_Add,
	Kammi_Replace,
	Kammi_Stage,
	Kammi_Retry,
	Kammi_Load,
	Kammi_Release,
	Kammi_Direct,
	Kammi_Follow,
	Kammi_Instructions,
	Kammi_Save,
	Kammi_Library,
	Kammi_Source,
	Library_Tab,
	Library_Query,
	Library_Go,
	Library_Again,
	Library_Stop,
	Library_Item,
	Library_Back,
	Library_Part,
	Board_Approve,
	Board_Reject,
	Board_Remove,
	Board_Page,
	Header_Analytics,
	An_Mode,
	An_Lens,
	An_Item,
	An_Bucket,
	An_Clear,
	An_Expand,
	An_Language,
	An_Target,
	An_Line,
	Mem_Query,
	Mem_Scope,
	Mem_Item,
	Header_Listen,
	Header_Sidebar,
	Toolbar_Body,
	Toolbar_Block,
	Toolbar_Style,
	Toolbar_Link,
	Toolbar_Tag,
	Toolbar_Copy,
	Toolbar_Read,
	Menu_Transform,
	Tag_Kind,
	Tag_Input,
	Tag_Apply,
	Link_Input,
	Link_Apply,
	Link_Remove,
	Panel_Body,
	Drawer_Mode,
	Drawer_Untag,
	Drawer_Adopt,
	Drawer_Discard,
	Drawer_Close,
	Drawer_Body,
	Header_Atlas,
	Header_Tiles,
	Tiles_Bench, // param: tl.Bench; first and last of these bound tiles_click
	Tiles_Play,
	Tiles_Step,
	Tiles_Again,
	Tiles_Speed,
	Tiles_New,
	Tiles_Canvas,
	Tiles_Tool,
	Tiles_Size,
	Tiles_Colour,
	Tiles_Scene,
	Tiles_Restore,
	Tiles_Liar,
	Tiles_Tracker,
	Tiles_Purse,
	Tiles_Dwell,
	Tiles_Bit,
	Tiles_Byte,
	Tiles_Noise,
	Tiles_Wander,
	Tiles_Blow_Kind,
	Tiles_Blow,
	Tiles_Cell,
	Tiles_Node, // param: node, or -1 for the sky
	Dock_Tab,
	Dock_Mode,
	Dock_Split,
	Grip_Left,
	Grip_Right,
	Grip_List,
	Graph_List,
	Dock_Body,
	Footer_Atlas,
	Footer_Inspector,
	Footer_Full,
	Footer_Reader,
	Footer_Voice,
	Footer_Files,
	Reader_Play,
	Reader_Close,
	Reader_Prev,
	Reader_Skip,  // param: seconds
	Reader_Next,
	Reader_Scrub,
	Reader_Mark,
	Reader_Return,
	Reader_End_Session,
	Reader_Page,  // param: Voice_Page
	Reader_Speed,
	Reader_Details,
	Voice_Tab,
	Voice_Preview,
	Voice_Use,
	Voice_Field,
	Studio_Mode,
	Studio_Save,
	Cast_Open,
	Cast_Assign,
	Cast_Remove,
	Voice_Engine,
	Save_Keep_Mine,
	Save_Use_Disk,
	Save_Retry,
	Rail_Tab,
	Atlas_Filter,
	Atlas_Entity,
	Inspect_Entity,
	Inspect_Evidence,
	Inspect_Open,
	Graph_Space,
	Graph_Mode,
	Graph_Edges,
	Graph_Labels,
	Graph_Fit,
	Graph_Reset,
	Graph_Build,
	Graph_Detail,
	Graph_Canvas,
	Graph_Strip, // param: Graph_Strip_Kind
	Graph_Scope,
	Graph_Review,
	Graph_Relation,
	Graph_Surface,
	Side_Panel,
	Side_Search,
	Swatch,
	Palette_Band,
	Palette_Pick,
	Palette_Reset,
	Palette_Close,
	Hub_Lane,
	Hub_Kind,
	Hub_Structure,
	Hub_Fact,
	Hub_Discourse,
	Hub_Review,
	Hub_Relation,
	Reg_Add,
	Reg_Edit,
	Reg_Modal,
	Reg_Name,
	Reg_Kind,
	Reg_Save,
	Reg_Cancel,
	Reg_Delete,
	Story_Row,
	Search_Input,
	Search_Hit,
	Ctl_Body,
	Ctl_Section,
	Ctl_Run,
	Ctl_Publish,
	Review_Row,
	Review_Decide,
	Ctl_Focus_Evidence,
}

Zone :: struct {
	id:         Zone_Id,
	param:      int,
	x, y, w, h: f32,
}

Panel :: enum u8 {
	None,
	Block_Menu,
	Tag,
	Link,
}

Toolbar :: struct {
	visible:   bool,
	panel:     Panel,
	input:     [256]u8,
	input_len: int,
	error:     [96]u8,
	error_len: int,
	x, y:      f32,
}

add_zone :: proc(a: ^App, id: Zone_Id, x, y, w, h: f32, param := 0) {
	if a.zone_count >= len(a.zones) do return
	a.zones[a.zone_count] = Zone{id, param, x, y, w, h}
	a.zone_count += 1
}

zone_at :: proc(a: ^App, x, y: f32) -> Zone {
	for i := a.zone_count - 1; i >= 0; i -= 1 {
		z := a.zones[i]
		if x >= z.x && x < z.x + z.w && y >= z.y && y < z.y + z.h do return z
	}
	return {}
}

hovered :: proc(a: ^App, id: Zone_Id, param := 0) -> bool {
	z := zone_at(a, a.mouse_x, a.mouse_y)
	return z.id == id && z.param == param
}

button :: proc(a: ^App, id: Zone_Id, label: string, x, y, h: f32, active := false, param := 0, role := gx.Font_Role.UI_Bold, color: u32 = TEXT) -> f32 {
	g := &a.gfx
	w, th := gx.measure_text(g, role, label)
	bw := w + 20
	add_zone(a, id, x, y, bw, h, param)
	if active do gx.fill_round(g, x, y, bw, h, 6, ACCENT_DIM)
	else if hovered(a, id, param) do gx.fill_round(g, x, y, bw, h, 6, 0x2a2f2e)
	gx.draw_text(g, role, label, x + 10, y + (h - th) / 2, active ? ACCENT : color)
	return bw
}

// ------------------------------------------------------------------ header

paint_header :: proc(a: ^App) {
	g := &a.gfx
	x := a.view.vx
	w := a.view.vw
	gx.fill_rect(g, x, 0, w, HEADER_H, SURFACE)
	gx.fill_rect(g, x, HEADER_H - 1, w, 1, BORDER)
	name := "No selection"
	if a.lease.valid && a.note >= 0 && a.note < len(a.ws.notes) do name = a.ws.notes[a.note].name
	buf: [256]u8
	label := fmt.bprintf(buf[:], "NOTE / %s", name)
	if a.hall.active do label = fmt.bprintf(buf[:], "HALL OF CHRONICLES / %s", a.hall.bind.title)
	lw, lh := gx.measure_text(g, .UI_Small, label)
	gx.draw_text_line(g, .UI_Small, label, x + 16, (HEADER_H - lh) / 2, ACCENT, 360)
	bx := x + 16 + min(lw, 360) + 12
	bx += button(a, .Header_Kammi, "KAMMI", bx, 9, 26, a.drawer_open && a.atlas.rail == .Kammi) + 4
	bx += button(a, .Header_Analytics, "ANALYTICS", bx, 9, 26, a.drawer_open && a.atlas.rail == .Analytics) + 4
	bx += button(a, .Header_Atlas, "ATLAS", bx, 9, 26, a.atlas.dock != .Closed && a.atlas.tab != .Tiles) + 4
	bx += button(a, .Header_Tiles, "TILES", bx, 9, 26, tiles_open(a))

	// right side: lease label, Listen
	rbuf: [160]u8
	right: string
	rcolor: u32 = TEXT_MUTED
	switch {
	case a.status.len > 0:
		right = string(a.status.buf[:a.status.len])
		if a.status.error do rcolor = TOOLBAR_ERROR
	case a.tts.active:
		right = a.tts.paused ? "Paused · saved document" : a.tts.breeze ? (a.voice.ok ? "Reading · Breeze 2 voice · saved document" : "Loading the Breeze 2 voice…") : "Reading · SAPI voice · saved document"
	case a.hall.active:
		b := &a.hall.bind
		right = fmt.bprintf(rbuf[:], "HALL SOURCE / %s / BOOK REV %d / %s%s", b.chapter_key, b.book_revision, b.sha256[:min(12, len(b.sha256))], a.ed.dirty ? " / EDITED" : "")
	case a.lease.valid:
		hb: [12]u8
		held := "DOCUMENT LEASE"
		#partial switch a.save.lease {
		case .Changed: held, rcolor = "LEASE STALE", ALERT
		case .Missing: held, rcolor = "LEASE / FILE GONE", ALERT
		}
		right = fmt.bprintf(rbuf[:], "%s / REV %d / %s%s", held, a.lease.revision, core.hash_hex12(a.lease.content_hash, &hb), a.ed.dirty ? " / EDITED" : "")
	case:
		right = "NO DOCUMENT LEASE"
	}
	rw, rh := gx.measure_text(g, .UI_Small, right)
	listen := a.tts.active ? "Stop" : "Listen"
	lw2, _ := gx.measure_text(g, .UI_Bold, listen)
	rw = min(rw, max(x + w - 16 - (bx + 12 + lw2 + 20 + 12), 0)) // never over the buttons
	rx := x + w - 16 - rw
	gx.draw_text_line(g, .UI_Small, right, rx, (HEADER_H - rh) / 2, rcolor, rw + 0.5)
	button(a, .Header_Listen, listen, rx - 12 - (lw2 + 20), 9, 26, a.tts.active)
}

// ------------------------------------------------------------------ selection toolbar

TOOLBAR_STYLES := [5]core.Style_Flag{.Bold, .Italic, .Underline, .Strike, .Code}
TOOLBAR_STYLE_LABELS := [5]string{"B", "I", "U", "S", "<>"}

toolbar_should_show :: proc(a: ^App) -> bool {
	return !core.selection_empty(a.ed.sel) && a.drag == .None && a.lease.valid
}

paint_toolbar :: proc(a: ^App) {
	t := &a.toolbar
	if !toolbar_should_show(a) {
		t.visible = false
		t.panel = .None
		return
	}
	g := &a.gfx
	v := &a.view
	lo, hi := core.selection_ordered(a.ed.sel)
	c := caret_rect(a, lo)
	ox := v.vx
	oy := v.vy - v.scroll
	lw_, _ := gx.measure_text(g, .UI, "Link")
	tw_, _ := gx.measure_text(g, .UI, "Tag")
	cw_, _ := gx.measure_text(g, .UI, "Copy")
	TW: f32 = 8 + 130 + 10 + 9 + 5 * 36 + 6 + 9 + (lw_ + 20) + (tw_ + 20) + (cw_ + 20) + 34 + 8
	x := clamp(ox + c.x - 24, v.vx + 8, v.vx + v.vw - TW - 12)
	y := oy + c.y - TOOLBAR_H - 12
	ce := caret_rect(a, hi)
	if t.panel == .None && (oy + ce.y + ce.h <= v.vy || oy + c.y >= v.vy + v.vh) { // scrolled out of sight
		t.visible = false
		return
	}
	if y < v.vy + 6 do y = oy + ce.y + ce.h + 10
	y = clamp(y, v.vy + 6, max(v.vy + v.vh - TOOLBAR_H - 6, v.vy + 6))
	t.visible = true
	t.x, t.y = x, y
	add_zone(a, .Toolbar_Body, x, y, TW, TOOLBAR_H)
	gx.fill_round(g, x, y, TW, TOOLBAR_H, 10, TOOLBAR_BG)
	gx.stroke_round(g, x, y, TW, TOOLBAR_H, 10, 1.5, TOOLBAR_BORDER)

	// block kind dropdown
	b := &a.ed.doc.blocks[lo.block]
	kind_label := core.block_transform_label(core.block_current_transform(b))
	if b.kind == .Raw do kind_label = "Markdown"
	if b.kind == .Separator do kind_label = "Divider"
	dx := x + 8
	dw: f32 = 130
	add_zone(a, .Toolbar_Block, dx, y + 6, dw, TOOLBAR_H - 12)
	gx.fill_round(g, dx, y + 6, dw, TOOLBAR_H - 12, 6, t.panel == .Block_Menu || hovered(a, .Toolbar_Block) ? TOOLBAR_HOVER_BG : TOOLBAR_BG)
	gx.stroke_round(g, dx, y + 6, dw, TOOLBAR_H - 12, 6, 1, TOOLBAR_BORDER)
	_, kh := gx.measure_text(g, .UI, kind_label)
	gx.draw_text(g, .UI, kind_label, dx + 12, y + (TOOLBAR_H - kh) / 2, TOOLBAR_TEXT_ACTIVE, 1, dw - 34)
	gx.draw_text(g, .UI, "v", dx + dw - 18, y + (TOOLBAR_H - kh) / 2, TOOLBAR_TEXT_ACTIVE)
	sx := dx + dw + 10
	gx.fill_rect(g, sx, y + 9, 1, TOOLBAR_H - 18, TOOLBAR_BORDER)
	sx += 9

	state := core.editor_style_state(&a.ed)
	prose := b.kind != .Code && b.kind != .Raw && b.kind != .Separator
	for f, i in TOOLBAR_STYLES {
		active := f in state
		bw: f32 = 34
		add_zone(a, .Toolbar_Style, sx, y + 6, bw, TOOLBAR_H - 12, i)
		if active do gx.fill_round(g, sx, y + 6, bw, TOOLBAR_H - 12, 6, TOOLBAR_ACTIVE_BG)
		else if hovered(a, .Toolbar_Style, i) do gx.fill_round(g, sx, y + 6, bw, TOOLBAR_H - 12, 6, TOOLBAR_HOVER_BG)
		role := gx.Font_Role.UI
		if f == .Bold do role = .UI_Bold
		if f == .Code do role = .UI_Mono
		lw, lh := gx.measure_text(g, role, TOOLBAR_STYLE_LABELS[i])
		col: u32 = active ? TOOLBAR_TEXT_ACTIVE : TOOLBAR_TEXT
		gx.draw_text(g, role, TOOLBAR_STYLE_LABELS[i], sx + (bw - lw) / 2, y + (TOOLBAR_H - lh) / 2, col, prose ? 1 : 0.4)
		if f == .Underline do gx.line(g, sx + (bw - lw) / 2, y + TOOLBAR_H / 2 + lh / 2 - 2, sx + (bw + lw) / 2, y + TOOLBAR_H / 2 + lh / 2 - 2, 1, col)
		if f == .Strike do gx.line(g, sx + (bw - lw) / 2 - 1, y + TOOLBAR_H / 2 + 1, sx + (bw + lw) / 2 + 1, y + TOOLBAR_H / 2 + 1, 1, col)
		sx += bw + 2
	}
	sx += 6
	gx.fill_rect(g, sx, y + 9, 1, TOOLBAR_H - 18, TOOLBAR_BORDER)
	sx += 9
	text_btn :: proc(a: ^App, id: Zone_Id, label: string, x, y: f32, active: bool, enabled := true) -> f32 {
		g := &a.gfx
		w, h := gx.measure_text(g, .UI, label)
		bw := w + 18
		add_zone(a, id, x, y + 6, bw, TOOLBAR_H - 12)
		if active do gx.fill_round(g, x, y + 6, bw, TOOLBAR_H - 12, 6, TOOLBAR_ACTIVE_BG)
		else if hovered(a, id) do gx.fill_round(g, x, y + 6, bw, TOOLBAR_H - 12, 6, TOOLBAR_HOVER_BG)
		gx.draw_text(g, .UI, label, x + 9, y + (TOOLBAR_H - h) / 2, active ? TOOLBAR_TEXT_ACTIVE : TOOLBAR_TEXT, enabled ? 1 : 0.4)
		return bw
	}
	single := lo.block == hi.block
	sx += text_btn(a, .Toolbar_Link, "Link", sx, y, t.panel == .Link, prose && single) + 2
	sx += text_btn(a, .Toolbar_Tag, "Tag", sx, y, t.panel == .Tag, prose && single) + 2
	sx += text_btn(a, .Toolbar_Copy, "Copy", sx, y, false) + 2
	// read selection aloud
	add_zone(a, .Toolbar_Read, sx, y + 6, 34, TOOLBAR_H - 12)
	if hovered(a, .Toolbar_Read) do gx.fill_round(g, sx, y + 6, 34, TOOLBAR_H - 12, 6, TOOLBAR_HOVER_BG)
	paint_speaker(a, sx + 9, y + TOOLBAR_H / 2, TOOLBAR_TEXT)

	switch t.panel {
	case .None:
	case .Block_Menu:
		paint_block_menu(a, dx, y + TOOLBAR_H + 6)
	case .Tag:
		paint_tag_panel(a, x + 300, y + TOOLBAR_H + 6)
	case .Link:
		paint_link_panel(a, x + 250, y + TOOLBAR_H + 6)
	}
}

@(private = "file")
paint_speaker :: proc(a: ^App, x, cy: f32, c: u32) {
	g := &a.gfx
	gx.fill_rect(g, x, cy - 3, 4, 6, c)
	// cone
	for i in 0 ..< 5 {
		fi := f32(i)
		gx.fill_rect(g, x + 4 + fi, cy - 3 - fi * 0.9, 1, 6 + fi * 1.8, c)
	}
	gx.line(g, x + 11.5, cy - 3, x + 11.5, cy + 3, 1.2, c)
	gx.line(g, x + 14, cy - 5.5, x + 14, cy + 5.5, 1.2, c, 0.8)
}

@(private = "file")
panel_frame :: proc(a: ^App, x, y, w, h: f32) {
	g := &a.gfx
	add_zone(a, .Panel_Body, x, y, w, h)
	gx.fill_round(g, x, y, w, h, 10, PANEL_BG)
	gx.stroke_round(g, x, y, w, h, 10, 1, TOOLBAR_BORDER)
}

@(private = "file")
paint_block_menu :: proc(a: ^App, x, y: f32) {
	g := &a.gfx
	n := len(core.Block_Transform)
	w: f32 = 190
	h := f32(n) * 28 + 8
	panel_frame(a, x, y, w, h)
	lo, _ := core.selection_ordered(a.ed.sel)
	cur := core.block_current_transform(&a.ed.doc.blocks[lo.block])
	iy := y + 4
	for t in core.Block_Transform {
		add_zone(a, .Menu_Transform, x + 4, iy, w - 8, 28, int(t))
		if t == cur do gx.fill_round(g, x + 4, iy, w - 8, 28, 6, TOOLBAR_ACTIVE_BG)
		else if hovered(a, .Menu_Transform, int(t)) do gx.fill_round(g, x + 4, iy, w - 8, 28, 6, TOOLBAR_HOVER_BG)
		label := core.block_transform_label(t)
		_, th := gx.measure_text(g, .UI, label)
		gx.draw_text(g, .UI, label, x + 14, iy + (28 - th) / 2, t == cur ? TOOLBAR_TEXT_ACTIVE : TOOLBAR_TEXT)
		iy += 28
	}
}

input_box :: proc(a: ^App, id: Zone_Id, x, y, w: f32, text: string, placeholder: string) {
	g := &a.gfx
	add_zone(a, id, x, y, w, 30)
	gx.fill_round(g, x, y, w, 30, 6, TOOLBAR_BG)
	gx.stroke_round(g, x, y, w, 30, 6, 1, TOOLBAR_TEXT_ACTIVE, 0.6)
	shown := len(text) > 0 ? text : placeholder
	tw, th := gx.measure_text(g, .UI, shown)
	gx.clip_push(g, x + 6, y, w - 12, 30)
	off := max(tw - (w - 24), 0)
	gx.draw_text(g, .UI, shown, x + 10 - off, y + (30 - th) / 2, len(text) > 0 ? TEXT : TEXT_MUTED)
	if a.caret_on do gx.fill_rect(g, x + 10 - off + (len(text) > 0 ? tw : 0), y + 7, 1.5, 16, TOOLBAR_TEXT_ACTIVE)
	gx.clip_pop(g)
}

@(private = "file")
paint_tag_panel :: proc(a: ^App, x, y: f32) {
	g := &a.gfx
	t := &a.toolbar
	w: f32 = 236
	kinds := 6
	h := 34 + f32(kinds) * 28 + 84 + (t.error_len > 0 ? 22 : 0)
	panel_frame(a, x, y, w, h)
	gx.draw_text(g, .UI_Small, "TAG SELECTION AS", x + 14, y + 11, TEXT_MUTED)
	iy := y + 32
	for k in core.Entity_Kind {
		if k == .Custom do break
		add_zone(a, .Tag_Kind, x + 4, iy, w - 8, 28, int(k))
		if hovered(a, .Tag_Kind, int(k)) do gx.fill_round(g, x + 4, iy, w - 8, 28, 6, TOOLBAR_HOVER_BG)
		gx.fill_circle(g, x + 20, iy + 14, 4.5, lighten(core.ENTITY_COLORS[k], 0.3))
		_, th := gx.measure_text(g, .UI, core.entity_kind_name(k))
		gx.draw_text(g, .UI, core.entity_kind_name(k), x + 34, iy + (28 - th) / 2, TOOLBAR_TEXT)
		iy += 28
	}
	iy += 8
	gx.draw_text(g, .UI_Small, "CUSTOM KIND", x + 14, iy, TEXT_MUTED)
	iy += 20
	input_box(a, .Tag_Input, x + 10, iy, w - 80, string(t.input[:t.input_len]), "e.g. Artifact")
	bw := button(a, .Tag_Apply, "Add", x + w - 64, iy, 30, false, 0, .UI, TOOLBAR_TEXT_ACTIVE)
	_ = bw
	if t.error_len > 0 do gx.draw_text(g, .UI_Small, string(t.error[:t.error_len]), x + 14, iy + 38, TOOLBAR_ERROR)
}

@(private = "file")
paint_link_panel :: proc(a: ^App, x, y: f32) {
	g := &a.gfx
	t := &a.toolbar
	w: f32 = 340
	panel_frame(a, x, y, w, 88)
	gx.draw_text(g, .UI_Small, "LINK URL", x + 14, y + 11, TEXT_MUTED)
	input_box(a, .Link_Input, x + 10, y + 32, w - 20, string(t.input[:t.input_len]), "https://")
	ax := x + w - 10
	rw, _ := gx.measure_text(g, .UI, "Remove")
	ax -= rw + 20
	button(a, .Link_Remove, "Remove", ax, y + 66 - 4, 22, false, 0, .UI_Small, TOOLBAR_TEXT)
	aw, _ := gx.measure_text(g, .UI_Small, "Apply")
	button(a, .Link_Apply, "Apply", ax - aw - 24, y + 66 - 4, 22, false, 0, .UI_Small, TOOLBAR_TEXT_ACTIVE)
}

// ------------------------------------------------------------------ KAMMI drawer

paint_drawer :: proc(a: ^App) {
	g := &a.gfx
	DRAWER_W := a.layout.drawer_w
	x := g.width - DRAWER_W
	add_zone(a, .Drawer_Body, x, 0, DRAWER_W, g.height)
	gx.fill_rect(g, x, 0, DRAWER_W, g.height, SIDEBAR_BG)
	gx.fill_rect(g, x, 0, 1, g.height, BORDER)
	gx.fill_rect(g, x + 1, 0, DRAWER_W - 1, HEADER_H, SURFACE)
	gx.fill_rect(g, x + 1, HEADER_H - 1, DRAWER_W - 1, 1, BORDER)
	tx := x + 10
	if a.atlas.rail == .Voice { // its own page, as in R08: × or a footer chip leaves it
		paint_voice_page(a, x + 1, HEADER_H, DRAWER_W - 1, g.height - HEADER_H)
		return
	}
	// a narrow panel tightens its tabs rather than running them under the ×
	names: f32 = 0
	for t in Rail_Tab do if t != .Voice {
		nw, _ := gx.measure_text(g, .UI_Bold, RAIL_TAB_NAMES[t])
		names += nw
	}
	pad := clamp((DRAWER_W - 52 - names) / 3, 4, 22)
	for t in Rail_Tab {
		if t == .Voice do continue
		tw, th := gx.measure_text(g, .UI_Bold, RAIL_TAB_NAMES[t])
		bw := tw + pad
		add_zone(a, .Rail_Tab, tx, 1, bw, HEADER_H - 2, int(t))
		active := a.atlas.rail == t
		if hovered(a, .Rail_Tab, int(t)) && !active do gx.fill_rect(g, tx, 1, bw, HEADER_H - 2, 0x202625)
		gx.draw_text(g, .UI_Bold, RAIL_TAB_NAMES[t], tx + pad / 2, (HEADER_H - th) / 2, active ? ACCENT : TEXT_MUTED)
		if active do gx.fill_rect(g, tx + pad / 2 - 3, HEADER_H - 3, bw - pad + 6, 2, ACCENT)
		tx += bw
	}
	button(a, .Drawer_Close, "×", x + DRAWER_W - 40, 9, 26, false, 0, .UI)
	if a.atlas.rail == .Inspector {
		paint_inspector(a, x + 1, HEADER_H, DRAWER_W - 1, g.height - HEADER_H)
		return
	}
	if a.atlas.rail == .Analytics {
		paint_analytics(a, x + 1, HEADER_H, DRAWER_W - 1, g.height - HEADER_H)
		return
	}
	paint_kammi(a, x + 1, HEADER_H, DRAWER_W - 1, g.height - HEADER_H)
}

// ------------------------------------------------------------------ note statistics

Block_Stat :: struct {
	words, bytes, chars: i32,
}

// Per-block word/byte counts kept in step with the editor's change log, so the KAMMI
// drawer's NOTE line costs O(edited blocks) per keystroke rather than a full rescan.
Note_Stats :: struct {
	blocks:      [dynamic]Block_Stat,
	cursor:      core.Change_Cursor,
	words:       int,
	bytes:       int,
	chars:       int, // UTF-16 units, as R08 counts them
}

@(private = "file")
is_cjk :: proc(r: rune) -> bool {
	switch r {
	case 0x4e00 ..= 0x9fff, 0x3400 ..= 0x4dbf, 0x20000 ..= 0x2a6df, 0xf900 ..= 0xfaff,
	     0x2e80 ..= 0x2eff, 0x2f00 ..= 0x2fdf, 0x3040 ..= 0x30ff, 0xac00 ..= 0xd7af:
		return true
	}
	return false
}

@(private = "file")
block_stat :: proc(b: ^core.Block) -> Block_Stat {
	s := Block_Stat{bytes = i32(len(b.text))}
	// R08's rule: words split on whitespace; every CJK character is a word of its own
	in_word := false
	for r in string(b.text[:]) {
		if r != '\r' && r != '\n' do s.chars += r > 0xFFFF ? 2 : 1
		if is_cjk(r) {
			s.words += in_word ? 2 : 1
			in_word = false
		} else if unicode.is_space(r) {
			if in_word do s.words += 1
			in_word = false
		} else {
			in_word = true
		}
	}
	if in_word do s.words += 1
	return s
}

@(private = "file")
stat_add :: proc(n: ^Note_Stats, s: Block_Stat, sign: int) {
	n.words += sign * int(s.words)
	n.bytes += sign * int(s.bytes)
	n.chars += sign * int(s.chars)
}

note_stats :: proc(a: ^App) -> ^Note_Stats {
	n := &a.stats
	blocks := a.ed.doc.blocks[:]
	cs := core.editor_changes_since(&a.ed, &n.cursor)
	if !cs.any do return n
	if cs.full || len(n.blocks) - cs.old_hi + cs.new_hi != len(blocks) {
		clear(&n.blocks)
		n.words, n.bytes, n.chars = 0, 0, 0
		for &b in blocks {
			s := block_stat(&b)
			append(&n.blocks, s)
			stat_add(n, s, 1)
		}
		return n
	}
	for k in cs.lo ..< cs.old_hi do stat_add(n, n.blocks[k], -1)
	d := (cs.new_hi - cs.lo) - (cs.old_hi - cs.lo)
	m := len(n.blocks)
	if d > 0 {
		resize(&n.blocks, m + d)
		copy(n.blocks[cs.old_hi + d:], n.blocks[cs.old_hi:m])
	} else if d < 0 {
		copy(n.blocks[cs.new_hi:], n.blocks[cs.old_hi:m])
		resize(&n.blocks, m + d)
	}
	for k in cs.lo ..< cs.new_hi {
		s := block_stat(&blocks[k])
		n.blocks[k] = s
		stat_add(n, s, 1)
	}
	return n
}

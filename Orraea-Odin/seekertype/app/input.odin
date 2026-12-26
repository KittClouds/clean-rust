package main

import "core:strings"
import "core:unicode/utf8"
import win "core:sys/windows"
import core "../core"

key_down :: #force_inline proc(vk: i32) -> bool {
	return u16(win.GetKeyState(vk)) & 0x8000 != 0
}

// ------------------------------------------------------------------ text input

on_char :: proc(a: ^App, r: rune) {
	t := &a.toolbar
	if r < 0x20 && r != '\t' do return // control chars are handled in on_key
	if r == 0x7f do return
	buf, n := utf8.encode_rune(r)
	s := string(buf[:n])
	if r != '\t' && (side_char(a, s) || reader_char(a, s) || kammi_char(a, s) || memory_char(a, s) || analytics_char(a, s)) {
		invalidate(a)
		return
	}
	if r != '\t' && registry_editor_char(a, s) {
		invalidate(a)
		return
	}
	if r != '\t' && graph_sidebar_char(a, s) {
		invalidate(a)
		return
	}
	if r != '\t' && atlas_search_char(a, s) do return
	// panel inputs take text first
	if t.visible && (t.panel == .Tag || t.panel == .Link) {
		if r == '\t' do return
		toolbar_input(t, s)
		invalidate(a)
		return
	}
	if r == '\t' do return
	if !a.lease.valid || !page_has_keys(a) do return
	// surrogate pairs arrive as two WM_CHARs; keep the high half until the low arrives
	if r >= 0xD800 && r <= 0xDBFF {
		a.toolbar.error_len = 0
		pending_high = u16(r)
		return
	}
	if r >= 0xDC00 && r <= 0xDFFF {
		if pending_high != 0 {
			cp := rune(0x10000 + ((u32(pending_high) - 0xD800) << 10) + (u32(r) - 0xDC00))
			pending_high = 0
			b2, n2 := utf8.encode_rune(cp)
			core.editor_insert_text(&a.ed, string(b2[:n2]))
			after_edit(a)
		}
		return
	}
	core.editor_insert_text(&a.ed, s)
	after_edit(a)
}

pending_high: u16

// The note is what typing goes to: no panel field has the keyboard, and the dock is not
// covering it.
page_has_keys :: proc(a: ^App) -> bool {
	return a.atlas.focus == .Editor && a.atlas.dock != .Full
}

// Adds to the toolbar's Tag or Link box: one line, and all of it or nothing.
@(private = "file")
toolbar_input :: proc(t: ^Toolbar, s: string) {
	line := strings.trim_space(s) if len(s) > 1 else s
	if i := strings.index_byte(line, '\n'); i >= 0 do line = line[:i]
	t.error_len = 0
	if t.input_len + len(line) > len(t.input) do return
	copy(t.input[t.input_len:], line)
	t.input_len += len(line)
}

// ------------------------------------------------------------------ keys

move_to :: proc(a: ^App, p: core.Doc_Pos, extend: bool) {
	anchor := extend ? a.ed.sel.anchor : p
	core.editor_set_selection(&a.ed, core.Selection{anchor, p})
	ensure_caret_visible(a)
	a.caret_on = true
	invalidate(a)
}

on_key :: proc(a: ^App, vk: u32) -> bool {
	ctrl := key_down(win.VK_CONTROL)
	shift := key_down(win.VK_SHIFT)
	alt := key_down(win.VK_MENU)
	ed := &a.ed
	t := &a.toolbar
	if side_key(a, vk) || reader_key(a, vk) || kammi_key(a, vk) || registry_editor_key(a, vk) || graph_sidebar_key(a, vk) || analytics_key(a, vk) || memory_key(a, vk) || tiles_key(a, vk) {
		invalidate(a)
		return true
	}
	if atlas_search_key(a, vk) do return true
	if atlas_control_key(a, vk) do return true
	if ctrl && vk == 'K' {
		tiles_leave(a)
		a.atlas.tab = .Search
		if a.atlas.dock == .Closed do a.atlas.dock = .Split
		a.atlas.focus = .Search
		invalidate(a)
		return true
	}
	// a field that left the key unhandled, or a full-size dock over the note: the note's
	// own editing keys must not act on text the person is not working in
	if !page_has_keys(a) && !core.field_passes_key(ctrl, alt, vk) {
		if a.atlas.focus != .Editor || vk != win.VK_ESCAPE do return false
	}

	// panel-local keys
	if t.visible && t.panel != .None {
		switch vk {
		case win.VK_ESCAPE:
			t.panel = .None
			invalidate(a)
			return true
		case win.VK_BACK:
			if t.panel == .Tag || t.panel == .Link {
				if t.input_len > 0 {
					t.input_len = core.utf8_prev(t.input[:t.input_len], t.input_len)
					invalidate(a)
				}
				return true
			}
		case 'V':
			if ctrl && !alt && (t.panel == .Tag || t.panel == .Link) {
				if s, ok := clipboard_paste(a); ok do toolbar_input(t, s)
				invalidate(a)
				return true
			}
		case win.VK_RETURN:
			if t.panel == .Tag && t.input_len > 0 do tag_selection(a, .Custom)
			if t.panel == .Link do apply_link(a, false)
			return true
		}
		if (t.panel == .Tag || t.panel == .Link) && !core.field_passes_key(ctrl, alt, vk) do return false
	}

	if ctrl && !alt {
		switch vk {
		case 'S':
			core.editor_request_save(ed)
			drain_events(a)
			invalidate(a)
			return true
		case 'Z':
			if shift do core.editor_redo(ed)
			else do core.editor_undo(ed)
			after_edit(a)
			return true
		case 'Y':
			core.editor_redo(ed)
			after_edit(a)
			return true
		case 'A':
			core.editor_select_all(ed)
			invalidate(a)
			return true
		case 'B':
			core.editor_toggle_style(ed, .Bold)
			after_edit(a)
			return true
		case 'I':
			core.editor_toggle_style(ed, .Italic)
			after_edit(a)
			return true
		case 'U':
			core.editor_toggle_style(ed, .Underline)
			after_edit(a)
			return true
		case 'E':
			core.editor_toggle_style(ed, .Code)
			after_edit(a)
			return true
		case 'D':
			core.editor_toggle_style(ed, .Strike)
			after_edit(a)
			return true
		case 'K':
			if !core.selection_empty(ed.sel) {
				open_panel(a, .Link)
			}
			return true
		case 'C':
			clipboard_copy(a)
			return true
		case 'X':
			if clipboard_copy(a) {
				core.editor_backspace(ed, false)
				after_edit(a)
			}
			return true
		case 'V':
			if s, ok := clipboard_paste(a); ok {
				core.editor_insert_text(ed, s)
				after_edit(a)
			}
			return true
		case 'N':
			new_note(a)
			return true
		case 'O', win.VK_OEM_5: // Ctrl+\ toggles the workspace sidebar
			a.sidebar_open = !a.sidebar_open
			a.side.armed_any = false
			invalidate(a)
			return true
		case 'J':
			a.drawer_open = !a.drawer_open
			invalidate(a)
			return true
		case 'H':
			if shift {
				ed.highlights.mode = core.Highlight_Mode((int(ed.highlights.mode) + 1) % 3)
				a.paint_gen += 1
				invalidate(a)
				return true
			}
		case '0':
			core.editor_transform_blocks(ed, .Paragraph)
			after_edit(a)
			return true
		case '1' ..= '6':
			core.editor_transform_blocks(ed, core.Block_Transform(int(core.Block_Transform.Heading1) + int(vk - '1')))
			after_edit(a)
			return true
		case win.VK_RETURN:
			// toggle the task under the caret
			core.editor_toggle_task(ed, ed.sel.head.block)
			after_edit(a)
			return true
		}
	}

	switch vk {
	case win.VK_ESCAPE:
		if a.tts.active {
			tts_stop(a)
			invalidate(a)
			return true
		}
		if !core.selection_empty(ed.sel) {
			move_to(a, ed.sel.head, false)
			return true
		}
	case win.VK_RETURN:
		core.editor_enter(ed, shift)
		after_edit(a)
		return true
	case win.VK_BACK:
		core.editor_backspace(ed, ctrl)
		after_edit(a)
		return true
	case win.VK_DELETE:
		core.editor_delete_forward(ed, ctrl)
		after_edit(a)
		return true
	case win.VK_TAB:
		core.editor_indent(ed, shift ? -1 : 1)
		after_edit(a)
		return true
	case win.VK_LEFT, win.VK_RIGHT:
		p := ed.sel.head
		if !shift && !core.selection_empty(ed.sel) {
			lo, hi := core.selection_ordered(ed.sel)
			move_to(a, vk == win.VK_LEFT ? lo : hi, false)
			return true
		}
		b := &ed.doc.blocks[p.block]
		if vk == win.VK_LEFT {
			if p.off > 0 do p.off = ctrl ? core.word_left(b.text[:], p.off) : core.utf8_prev(b.text[:], p.off)
			else if p.block > 0 do p = {p.block - 1, len(ed.doc.blocks[p.block - 1].text)}
		} else {
			if p.off < len(b.text) do p.off = ctrl ? core.word_right(b.text[:], p.off) : core.utf8_next(b.text[:], p.off)
			else if p.block + 1 < len(ed.doc.blocks) do p = {p.block + 1, 0}
		}
		move_to(a, p, shift)
		a.ed.goal_x = caret_rect(a, p).x
		return true
	case win.VK_UP, win.VK_DOWN:
		if core.selection_empty(ed.sel) || shift {
			if a.ed.goal_x == 0 do a.ed.goal_x = caret_rect(a, ed.sel.head).x
		}
		goal := a.ed.goal_x
		p := vertical_move(a, ed.sel.head, vk == win.VK_UP ? -1 : 1, goal)
		move_to(a, p, shift)
		a.ed.goal_x = goal
		return true
	case win.VK_HOME:
		p := ctrl ? core.Doc_Pos{0, 0} : line_edge(a, ed.sel.head, false)
		move_to(a, p, shift)
		a.ed.goal_x = 0
		return true
	case win.VK_END:
		last := len(ed.doc.blocks) - 1
		p := ctrl ? core.Doc_Pos{last, len(ed.doc.blocks[last].text)} : line_edge(a, ed.sel.head, true)
		move_to(a, p, shift)
		a.ed.goal_x = 0
		return true
	case win.VK_PRIOR, win.VK_NEXT:
		dir: f32 = vk == win.VK_PRIOR ? -1 : 1
		c := caret_rect(a, ed.sel.head)
		a.view.scroll = clamp(a.view.scroll + dir * (a.view.vh - 60), 0, max(a.view.content_h - a.view.vh, 0))
		p := hit_test(a, c.x, c.y + dir * (a.view.vh - 60))
		move_to(a, p, shift)
		return true
	case win.VK_F2:
		a.sidebar_open = !a.sidebar_open
		invalidate(a)
		return true
	}
	return false
}

// ------------------------------------------------------------------ mouse

in_editor :: proc(a: ^App, x, y: f32) -> bool {
	if a.atlas.dock == .Full do return false
	v := &a.view
	return x >= v.vx && x < v.vx + v.vw && y >= v.vy && y < v.vy + v.vh
}

to_doc :: proc(a: ^App, x, y: f32) -> (f32, f32) {
	return x - a.view.vx, y - a.view.vy + a.view.scroll
}

on_mouse_down :: proc(a: ^App, x, y: f32, wparam: win.WPARAM) {
	// Flush any pending paint before hit-testing so clicks never read stale zones
	// (WM_LBUTTONDOWN outranks WM_PAINT in Win32; e.g. Confirm delete -> Undo).
	if a.hwnd != nil && a.gfx.rt != nil && win.GetUpdateRect(a.hwnd, nil, false) {
		win.UpdateWindow(a.hwnd)
	}
	a.mouse_x, a.mouse_y = x, y
	z := zone_at(a, x, y)
	if z.id != .None {
		if !layout_click(a, z) && !tiles_click(a, z) && !side_click(a, z) && !save_state_click(a, z) && !reader_click(a, z) && !kammi_click(a, z) && !memory_click(a, z) && !registry_editor_click(a, z) && !analytics_click(a, z) && !atlas_zone_click(a, z) do on_zone_click(a, z)
		invalidate(a)
		return
	}
	a.atlas.focus = .Editor
	a.side.armed_any = false
	// a click outside the toolbar closes its panel
	a.toolbar.panel = .None
	v := &a.view
	// scrollbar
	if in_editor(a, x, y) && x >= v.vx + v.vw - 16 && v.content_h > v.vh {
		a.drag = .Scrollbar
		win.SetCapture(a.hwnd)
		drag_scroll(a, y)
		return
	}
	if !in_editor(a, x, y) || !a.lease.valid do return
	now := GetTickCount()
	if now - a.last_click < GetDoubleClickTime() && abs(x - a.last_click_x) < 4 && abs(y - a.last_click_y) < 4 {
		a.click_count += 1
	} else {
		a.click_count = 1
	}
	a.last_click = now
	a.last_click_x, a.last_click_y = x, y
	dx, dy := to_doc(a, x, y)
	p := hit_test(a, dx, dy)
	b := &a.ed.doc.blocks[p.block]
	bv := &v.blocks[p.block]
	ctrl := wparam & win.MK_CONTROL != 0
	shift := wparam & win.MK_SHIFT != 0
	// task checkbox
	if b.kind == .Task && dx >= bv.tx - LIST_MARKER_GAP - TASK_BOX - 4 && dx <= bv.tx - 2 && dy < bv.ty + 28 {
		core.editor_toggle_task(&a.ed, p.block)
		after_edit(a)
		return
	}
	// ctrl+click opens a link
	if ctrl && p.off < len(b.text) && b.link[p.off] != 0 {
		url := core.document_link_url(&a.ed.doc, b.link[p.off])
		open_url(url)
		return
	}
	switch {
	case shift:
		move_to(a, p, true)
	case a.click_count == 2:
		t := b.text[:]
		lo := core.word_left(t, min(p.off + 1, len(t)))
		hi := core.word_right(t, lo)
		if lo == hi do hi = core.utf8_next(t, lo)
		core.editor_set_selection(&a.ed, core.Selection{{p.block, lo}, {p.block, hi}})
	case a.click_count >= 3:
		core.editor_set_selection(&a.ed, core.Selection{{p.block, 0}, {p.block, len(b.text)}})
	case:
		core.editor_set_selection(&a.ed, core.Selection{p, p})
	}
	a.ed.goal_x = 0
	a.drag = .Select
	win.SetCapture(a.hwnd)
	a.caret_on = true
	invalidate(a)
}

drag_scroll :: proc(a: ^App, y: f32) {
	v := &a.view
	t := clamp((y - v.vy) / v.vh, 0, 1)
	v.scroll = t * max(v.content_h - v.vh, 0)
	invalidate(a)
}

on_mouse_move :: proc(a: ^App, x, y: f32) {
	a.mouse_x, a.mouse_y = x, y
	v := &a.view
	hot := in_editor(a, x, y) && x >= v.vx + v.vw - 16
	if hot != a.scroll_hot {
		a.scroll_hot = hot
		invalidate(a)
	}
	switch a.drag {
	case .Dock:
		a.atlas.dock_h = a.center.bottom - y - SPLIT_H / 2
		invalidate(a)
	case .Left, .Right, .List:
		layout_drag(a, x)
	case .Scrub:
		reader_scrub(a, x)
	case .Tiles:
		tiles_drag(a)
	case .Scrollbar:
		drag_scroll(a, y)
	case .Select:
		// autoscroll at the edges
		if y < v.vy + 8 do v.scroll = max(v.scroll - 18, 0)
		if y > v.vy + v.vh - 8 do v.scroll = min(v.scroll + 18, max(v.content_h - v.vh, 0))
		dx, dy := to_doc(a, x, y)
		p := hit_test(a, dx, dy)
		if a.click_count == 2 {
			// extend by words
			t := a.ed.doc.blocks[p.block].text[:]
			if core.pos_less(p, a.ed.sel.anchor) do p.off = core.word_left(t, p.off)
			else do p.off = core.word_right(t, p.off)
		}
		if !core.pos_equal(p, a.ed.sel.head) {
			a.ed.sel.head = p
			invalidate(a)
		}
	case .None:
		z := zone_at(a, x, y)
		if z.id != a.hover_zone {
			a.hover_zone = z.id
			invalidate(a)
		} else if z.id != .None {
			invalidate(a) // param-level hover inside lists
		}
	}
}

on_mouse_up :: proc(a: ^App) {
	if a.drag != .None {
		scrubbed := a.drag == .Scrub && a.tts.active
		a.drag = .None
		if scrubbed do tts_seek(a, a.tts.scrub * core.timeline_total(&a.tts.timeline))
		win.ReleaseCapture()
		invalidate(a)
	}
}

// ------------------------------------------------------------------ chrome actions

open_panel :: proc(a: ^App, p: Panel) {
	t := &a.toolbar
	if t.panel == p {
		t.panel = .None
		return
	}
	t.panel = p
	t.input_len = 0
	t.error_len = 0
	if p == .Link {
		lo, _ := core.selection_ordered(a.ed.sel)
		b := &a.ed.doc.blocks[lo.block]
		if lo.off < len(b.link) && b.link[lo.off] != 0 {
			url := core.document_link_url(&a.ed.doc, b.link[lo.off])
			t.input_len = copy(t.input[:], url)
		}
	}
	invalidate(a)
}

tag_selection :: proc(a: ^App, kind: core.Entity_Kind) {
	t := &a.toolbar
	custom := kind == .Custom ? string(t.input[:t.input_len]) : ""
	err := core.editor_request_entity_tag(&a.ed, kind, custom)
	if err != .None {
		msg: string
		switch err {
		case .Empty_Selection:  msg = "Select some text first."
		case .Multi_Block:      msg = "Select text inside one block."
		case .Not_Trimmed:      msg = "Trim spaces from the selection."
		case .Too_Long:         msg = "Selection is too long to tag."
		case .Not_Prose:        msg = "Code and raw Markdown can't be tagged."
		case .Bad_Custom_Label: msg = "Custom kind: 1-64 printable bytes."
		case .None:
		}
		t.error_len = copy(t.error[:], msg)
		invalidate(a)
		return
	}
	t.panel = .None
	drain_events(a)
	invalidate(a)
}

apply_link :: proc(a: ^App, remove: bool) {
	t := &a.toolbar
	url := remove ? "" : strings.trim_space(string(t.input[:t.input_len]))
	core.editor_set_link(&a.ed, url)
	t.panel = .None
	after_edit(a)
}

on_zone_click :: proc(a: ^App, z: Zone) {
	ed := &a.ed
	#partial switch z.id {
	case .Rail:
		a.sidebar_open = true
	case .Sidebar_Close:
		a.sidebar_open = false
	case .Sidebar_New:
		new_note(a)
	case .Sidebar_Note:
		if z.param != a.note do open_note(a, z.param)
		else do tiles_uncover(a)
	case .Header_Kammi:
		if a.drawer_open && a.atlas.rail == .Kammi do a.drawer_open = false
		else {
			a.drawer_open = true
			a.atlas.rail = .Kammi
			a.atlas.rail_scroll = 0
			a.kammi.ui.stick = true
		}
	case .Header_Listen:
		if a.tts.active do tts_stop(a)
		else do tts_start(a, false)
	case .Toolbar_Block:
		open_panel(a, .Block_Menu)
	case .Toolbar_Style:
		core.editor_toggle_style(ed, TOOLBAR_STYLES[z.param])
		after_edit(a)
	case .Toolbar_Link:
		open_panel(a, .Link)
	case .Toolbar_Tag:
		open_panel(a, .Tag)
	case .Toolbar_Copy:
		if clipboard_copy(a) do set_status(a, "COPIED / SELECTION")
	case .Toolbar_Read:
		append(&ed.events, core.Editor_Event{kind = .Read_Selection_Requested, revision = ed.doc.revision})
		drain_events(a)
	case .Menu_Transform:
		err := core.editor_transform_blocks(ed, core.Block_Transform(z.param))
		if err == .Not_Transformable do set_status(a, "BLOCK COMMAND BLOCKED / RAW OR DIVIDER IN SELECTION", true)
		a.toolbar.panel = .None
		after_edit(a)
	case .Tag_Kind:
		tag_selection(a, core.Entity_Kind(z.param))
	case .Tag_Apply:
		tag_selection(a, .Custom)
	case .Link_Apply:
		apply_link(a, false)
	case .Link_Remove:
		apply_link(a, true)
	case .Drawer_Close:
		a.drawer_open = false
	case .Drawer_Mode:
		ed.highlights.mode = core.Highlight_Mode(z.param)
		a.paint_gen += 1
	case .Drawer_Untag:
		if z.param < len(a.ws.registry.entities) {
			surface := strings.clone(a.ws.registry.entities[z.param].surface, context.temp_allocator)
			core.workspace_forget_found(&a.ws, surface) // an untagged Found entity stays gone
			core.registry_remove(&a.ws.registry, surface)
			core.workspace_save_meta(&a.ws)
			atlas_registry_changed(a)
			project_entities(a)
			a.paint_gen += 1
		}
	case .Drawer_Adopt, .Drawer_Discard:
		kammi_settle(a, z.id == .Drawer_Adopt)
	}
}

open_url :: proc(url: string) {
	if !(strings.has_prefix(url, "http://") || strings.has_prefix(url, "https://") || strings.has_prefix(url, "mailto:")) do return
	w := win.utf8_to_wstring(url, context.temp_allocator)
	win.ShellExecuteW(nil, win.L("open"), w, nil, nil, win.SW_SHOWNORMAL)
}

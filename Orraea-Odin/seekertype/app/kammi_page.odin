package main

// Kammi's screens in the right panel (R08's Kammi: chat with Session and Context, history,
// library, board, settings), and what an agent looks like on the page itself: its cursor,
// what it is deleting, and the strip that keeps or discards its changes.

import "core:fmt"
import "core:strings"
import "core:time"
import win "core:sys/windows"
import core "../core"
import gx "../gfx"
import lb "../library"
import md "../models"

Kammi_Page :: enum u8 {Chat, History, Library, Board, Settings}
Kammi_Input :: enum u8 {Message, Search, Instructions, Library}

Kammi_UI :: struct {
	page:         Kammi_Page,
	about:        bool, // Chat shows Context rather than Session
	compose:      Text_Area,
	instructions: Text_Area,
	search:       Text_Field,
	field:        Kammi_Input,
	stick:        bool, // keep the newest words in view
	notice:       string, // static
	armed:        i64, // conversation whose delete waits for a second click
}

@(private = "file") RAISED :: 0x1b201e
@(private = "file") DELETED :: 0xd9776c

// ------------------------------------------------------------------ on the page

// Struck text: greyed and lined through, with a red bar. Called after the block's text.
paint_struck :: proc(a: ^App, bv: ^Block_View, n: int, ox, oy: f32) {
	g := &a.gfx
	gx.fill_rect(g, ox + bv.x + BLOCK_PAD_X, oy + bv.y, bv.w - 2 * BLOCK_PAD_X, bv.h, EDITOR_BG, 0.62)
	gx.fill_rect(g, ox + bv.x + 2, oy + bv.y + 2, 2, max(bv.h - 4, 2), DELETED, 0.8)
	if bv.layout == nil || n == 0 do return
	count: u32
	bv.layout.vt.HitTestTextRange(bv.layout, 0, u32(len(bv.map16) - 1), 0, 0, &a.view.hits[0], len(a.view.hits), &count)
	for h in a.view.hits[:min(int(count), len(a.view.hits))] {
		y := oy + bv.ty + h.top + h.height * 0.55
		gx.line(g, ox + bv.tx + h.left, y, ox + bv.tx + h.left + h.width, y, 1.2, DELETED, 0.8)
	}
}

// The agent's selection and cursor. The cursor is always the last place it worked; its
// name shows while it is working.
paint_agent_cursor :: proc(a: ^App, ox, oy: f32) {
	k := &a.kammi
	p := &a.ed.agent.page
	if !p.placed || len(a.view.blocks) != len(a.ed.doc.blocks) do return
	g := &a.gfx
	lo, hi := core.page_selection(&a.ed)
	if !core.pos_equal(lo, hi) {
		for bi in lo.block ..= hi.block {
			s := bi == lo.block ? lo.off : 0
			e := bi == hi.block ? hi.off : len(a.ed.doc.blocks[bi].text)
			paint_ranges(a, &a.view.blocks[bi], s, e, ox, oy, ACCENT, 0.22, 0, 0, 2)
		}
	}
	c := caret_rect(a, core.page_cursor(&a.ed))
	x, y := ox + c.x, oy + c.y
	working := k.active && k.uses_page
	gx.fill_rect(g, x - 1, y, 2, c.h, ACCENT, working ? 1 : 0.45)
	if !working {
		gx.fill_circle(g, x, y, 2.5, ACCENT, 0.45)
		return
	}
	w, h := gx.measure_text(g, .UI_Small, k.name)
	lx := min(x - 1, a.view.vx + a.view.vw - w - 30)
	ly := y - h - 5
	if ly < a.view.vy + 2 do ly = y + c.h + 1
	gx.fill_round(g, lx, ly, w + 12, h + 4, 4, ACCENT)
	gx.draw_text(g, .UI_Small, k.name, lx + 6, ly + 2, 0x07120f)
}

// The strip at the foot of the page: what is waiting, and the way to settle it.
paint_agent_strip :: proc(a: ^App) {
	k := &a.kammi
	added, struck := core.editor_agent_pending(&a.ed)
	if !k.active && added + struck == 0 do return
	g := &a.gfx
	v := &a.view
	text: string
	switch {
	case k.active && k.outside == nil:
		s, _, _ := kammi_model_state(a)
		text = k.looking ? "Kammi is searching the Library" : s == .Loading ? "Kammi is waking up…" : k.writing ? "Kammi is writing" : "Kammi is thinking"
	case k.active:
		text = fmt.tprintf("%s is working on this page", k.name)
	case added > 0 && struck > 0: text = fmt.tprintf("%d written · %d deleted", added, struck)
	case added > 0:               text = fmt.tprintf("%d line%s written", added, added == 1 ? "" : "s")
	case:                         text = fmt.tprintf("%d line%s deleted", struck, struck == 1 ? "" : "s")
	}
	tw, th := gx.measure_text(g, .UI, text)
	bw: f32 = k.active ? pill_width(g, "Stop") + 8 : pill_width(g, "Keep") + pill_width(g, "Discard") + 14
	w := tw + bw + 26
	H :: f32(42)
	x, y := v.vx + (v.vw - w) / 2, v.vy + v.vh - H - 14
	if w > v.vw - 12 do return
	add_zone(a, .Kammi_Strip, x, y, w, H)
	gx.fill_round(g, x, y, w, H, 10, TOOLBAR_BG)
	gx.stroke_round(g, x, y, w, H, 10, 1, TOOLBAR_BORDER)
	gx.draw_text(g, .UI, text, x + 14, y + (H - th) / 2, TOOLBAR_TEXT)
	bx := x + tw + 24
	if k.active {
		pill(a, .Kammi_Stop, "Stop", bx, y + 7, false, true, 0, 28, DELETED)
		return
	}
	bx += pill(a, .Drawer_Adopt, "Keep", bx, y + 7, true, true, 0, 28) + 6
	pill(a, .Drawer_Discard, "Discard", bx, y + 7, false, true, 0, 28, DELETED)
}

// ------------------------------------------------------------------ the panel

@(private = "file")
para :: proc(a: ^App, s: string, x: f32, y: ^f32, w: f32, color: u32 = TEXT_MUTED, role := gx.Font_Role.UI_Small) {
	h := gx.gfx_label(&a.gfx, role, s, w).h
	gx.draw_text(&a.gfx, role, s, x, y^, color, 1, w)
	y^ += h + 8
}

@(private = "file")
heading :: proc(a: ^App, s: string, x: f32, y: ^f32) {
	gx.draw_text(&a.gfx, .UI_Small, s, x, y^, TEXT_MUTED)
	y^ += 22
}

// A small text button; returns its width.
@(private = "file")
act :: proc(a: ^App, id: Zone_Id, label: string, x, y: f32, param := 0, color: u32 = SIDEBAR_TEXT) -> f32 {
	return button(a, id, label, x, y, 24, false, param, .UI_Small, color)
}

@(private = "file")
ago :: proc(t: i64) -> string {
	d := max(kammi_now() - t, 0)
	switch {
	case d < 60:        return "just now"
	case d < 3600:      return fmt.tprintf("%d min ago", d / 60)
	case d < 86400:     return fmt.tprintf("%d h ago", d / 3600)
	case d < 30 * 86400: return fmt.tprintf("%d day%s ago", d / 86400, d / 86400 == 1 ? "" : "s")
	}
	y, m, dd := time.date(time.unix(t, 0))
	return fmt.tprintf("%d-%02d-%02d", y, int(m), dd)
}

paint_kammi :: proc(a: ^App, x, y0, w, h: f32) {
	g := &a.gfx
	k := &a.kammi
	u := &k.ui
	px, pw := x + 16, w - 32
	y := y0 + 10
	bx := x + 10
	for label, i in ([]string{"Chat", "History", "Library", "Board", "Settings"}) do bx += chip(a, .Kammi_Page, label, bx, y, 24, int(u.page) == i, i) + (w < 330 ? 0 : 3)
	y += 36
	// where the model is
	state, err, _ := kammi_model_state(a)
	STATES := [Kammi_Model_State]string{.Off = "Local model · off", .Loading = "Local model · loading…", .Ready = "Local model · ready", .Failed = "Local model · error"}
	gx.fill_circle(g, px + 4, y + 8, 3.5, k.active ? ACCENT : state == .Ready ? 0x4f9f88 : state == .Failed ? DELETED : 0x4b5552)
	gx.draw_text(g, .UI_Small, k.active ? k.outside == nil ? "Kammi is working" : fmt.tprintf("%s is working", k.name) : STATES[state], px + 14, y, TEXT_MUTED)
	if u.page == .Chat {
		nw, _ := gx.measure_text(g, .UI_Small, "+ New")
		if !k.active do act(a, .Kammi_New, "+ New", x + w - nw - 30, y - 4, 0, ACCENT)
	}
	y += 26
	gx.fill_rect(g, x, y, w, 1, BORDER)
	y += 1

	foot: f32 = 0
	if u.page == .Chat {
		ch := area_height(a, &u.compose, pw, 38, 150)
		HINT :: "Your question will be searched for in the research Library. Kammi won't see or change this page."
		hint: f32 = k.library ? gx.gfx_label(g, .UI_Small, HINT, pw).h + 8 : 0
		foot = ch + 50 + hint
		fy := y0 + h - foot
		gx.fill_rect(g, x, fy, w, 1, BORDER)
		if k.library {
			gx.draw_text(g, .UI_Small, HINT, px, fy + 8, ACCENT, 1, pw)
			fy += hint
		}
		area_paint(a, &u.compose, .Kammi_Compose, px, fy + 10, pw, ch, a.atlas.focus == .Kammi_Field && u.field == .Message, k.library ? "Ask the research Library…" : k.book.note_out ? "Message Kammi…" : "Ask Kammi, or tell it what to do on this page…")
		by := fy + ch + 16
		page := !k.book.note_out && !k.library
		cx := px + chip(a, .Kammi_Note, page ? "Page · on" : "Page · off", px, by, 26, page) + 4
		chip(a, .Kammi_Library, k.library ? "Library · on" : "Library · off", cx, by, 26, k.library)
		if k.active {
			sw := pill_width(g, "Stop")
			pill(a, .Kammi_Stop, "Stop", px + pw - sw, by, false, true, 0, 26, DELETED)
		} else {
			sw := pill_width(g, "Send")
			pill(a, .Kammi_Send, "Send", px + pw - sw, by, true, strings.trim_space(area_text(&u.compose)) != "")
		}
	}
	vh := y0 + h - foot - y
	at := &a.atlas
	at.rail_rect = {x, y, w, vh}
	gx.clip_push(g, x, y, w, vh)
	first := a.zone_count
	cy := y + 12 - at.rail_scroll
	if u.notice != "" {
		nh := gx.gfx_label(g, .UI_Small, u.notice, pw - 22).h + 14
		gx.fill_round(g, px, cy, pw, nh, 6, RAISED)
		gx.fill_rect(g, px, cy, 2, nh, DELETED)
		gx.draw_text(g, .UI_Small, u.notice, px + 12, cy + 7, 0xc9d5ce, 1, pw - 22)
		cy += nh + 12
	}
	if state == .Failed && !k.active do para(a, err, px, &cy, pw, TOOLBAR_ERROR)
	switch u.page {
	case .Chat:     cy = u.about ? page_about(a, px, cy, pw) : page_chat(a, px, cy, pw)
	case .History:  cy = page_history(a, px, cy, pw)
	case .Library:  cy = page_library(a, px, cy, pw)
	case .Board:    cy = page_board(a, px, cy, pw)
	case .Settings: cy = page_settings(a, px, cy, pw)
	}
	gx.clip_pop(g)
	for &z in a.zones[first:a.zone_count] { // what is scrolled out of sight takes no clicks
		lo, hi := max(z.y, y), min(z.y + z.h, y + vh)
		z.y, z.h = lo, max(hi - lo, 0)
	}
	limit := max(cy + 16 + at.rail_scroll - y - vh, 0)
	want := clamp(at.rail_scroll, 0, limit)
	if u.page == .Chat && !u.about && u.stick do want = limit
	if want != at.rail_scroll {
		at.rail_scroll = want
		invalidate(a)
	}
}

@(private = "file")
session_tabs :: proc(a: ^App, x: f32, y: ^f32) {
	bx := x
	bx += chip(a, .Kammi_Tab, "Session", bx, y^, 24, !a.kammi.ui.about, 0) + 4
	chip(a, .Kammi_Tab, "Context", bx, y^, 24, a.kammi.ui.about, 1)
	y^ += 36
}

@(private = "file")
page_chat :: proc(a: ^App, x, y0, w: f32) -> f32 {
	g := &a.gfx
	k := &a.kammi
	y := y0
	session_tabs(a, x, &y)
	t := kammi_thread(a)
	if t == nil || len(t.messages) == 0 {
		y += 20
		gx.draw_text(g, .H5, "Kammi", x, y, ACCENT)
		y += 30
		para(a, "Kammi works on the open note, on the page, where you can watch. It has its own cursor and never moves yours.", x, &y, w, TEXT, .UI)
		para(a, k.book.direct ? "Its changes are kept as it makes them. Undo takes them back." : "Nothing it writes or deletes is saved until you press Keep.", x, &y, w)
		if !md.llama_installed() do para(a, "The local model isn't on this machine, so Kammi can't answer here.", x, &y, w, TOOLBAR_ERROR)
		return y
	}
	for &m, i in t.messages {
		if m.role == .User {
			th := gx.gfx_label(g, .UI, m.text, w - 24).h
			gx.fill_round(g, x, y, w, th + 18, 8, RAISED)
			gx.draw_text(g, .UI, m.text, x + 12, y + 9, TEXT, 1, w - 24)
			y += th + 30
			continue
		}
		gx.draw_text(g, .UI_Small, "KAMMI", x, y, ACCENT)
		kw, _ := gx.measure_text(g, .UI_Small, "KAMMI")
		gx.draw_text_line(g, .UI_Small, fmt.tprintf("· %s", m.model), x + kw + 6, y, TEXT_MUTED, w - kw - 6)
		y += 22
		if m.library && m.words != "" do para(a, fmt.tprintf("Searched the Library for: %s", m.words), x, &y, w)
		for s in m.steps {
			gx.draw_text(g, .UI_Small, s.ok ? "✓" : "×", x, y, s.ok ? ACCENT : DELETED)
			line := s.text
			th := gx.gfx_label(g, .UI_Small, line, w - 18).h
			gx.draw_text(g, .UI_Small, line, x + 18, y, SIDEBAR_TEXT, 1, w - 18)
			y += th + 3
		}
		if len(m.steps) > 0 do y += 5
		if m.text != "" do para(a, m.text, x, &y, w, TEXT, .UI)
		live := m.state == .Streaming && k.active
		if live && m.text == "" && len(m.steps) == 0 do para(a, k.looking ? "Searching the Library…" : "…", x, &y, w)
		if len(m.sources) > 0 && !live do sources(a, &m, i, x, &y, w)
		if m.state == .Interrupted do para(a, "Stopped before it finished.", x, &y, w, ALERT)
		if m.state == .Failed do para(a, "This answer failed.", x, &y, w, TOOLBAR_ERROR)
		if !live {
			bx := x - 10
			row :: proc(a: ^App, id: Zone_Id, label: string, bx, y: ^f32, x, w: f32, i: int) {
				lw, _ := gx.measure_text(&a.gfx, .UI_Small, label)
				if bx^ + lw + 20 > x + w + 10 {
					bx^ = x - 10
					y^ += 24
				}
				bx^ += act(a, id, label, bx^, y^, i)
			}
			if m.text != "" && len(m.steps) == 0 {
				row(a, .Kammi_Copy, "Copy", &bx, &y, x, w, i)
				if !k.active && a.lease.valid {
					row(a, .Kammi_Add, "Add to page", &bx, &y, x, w, i)
					row(a, .Kammi_Replace, "Replace my line", &bx, &y, x, w, i)
				}
				row(a, .Kammi_Stage, "Save to board", &bx, &y, x, w, i)
			}
			if i == len(t.messages) - 1 && !k.active do row(a, .Kammi_Retry, "Try again", &bx, &y, x, w, i)
			y += 30
		}
		y += 6
	}
	return y
}

// The Library records behind an answer, each with its own status. A click opens one.
@(private = "file")
sources :: proc(a: ^App, m: ^core.Kammi_Message, i: int, x: f32, y: ^f32, w: f32) {
	g := &a.gfx
	used := lb.cited(m.text)
	heading(a, "FROM THE RESEARCH LIBRARY", x, y)
	if used == {} do para(a, "Kammi didn't say which of these its answer rests on.", x, y, w, ALERT)
	if used != used & given_set(len(m.sources)) do para(a, "The answer also points to a record number that doesn't exist.", x, y, w, ALERT)
	for &s, n in m.sources {
		id := i * lb.GIVEN_MAX + n
		cites := (n + 1) in used
		label := fmt.tprintf("[%d] %s", n + 1, s.title)
		th := gx.gfx_label(g, .UI_Small, label, w).h
		h := th + 30
		add_zone(a, .Kammi_Source, x - 8, y^ - 4, w + 16, h - 2, id)
		if hovered(a, .Kammi_Source, id) do gx.fill_round(g, x - 8, y^ - 4, w + 16, h - 2, 6, SIDEBAR_HOVER)
		gx.draw_text(g, .UI_Small, label, x, y^, cites ? ACCENT : TEXT_MUTED, 1, w)
		gx.draw_text_line(g, .UI_Small, cites || used == {} ? s.state : fmt.tprintf("%s · found, not used", s.state), x, y^ + th + 2, library_state_color(s.state), w)
		y^ += h
	}
	y^ += 4
}

@(private = "file")
given_set :: proc(n: int) -> (s: bit_set[1 ..= 9]) {
	for i in 1 ..= min(n, 9) do s += {i}
	return
}

// What Kammi has in front of it, plus the page tools that lived in this panel before.
@(private = "file")
page_about :: proc(a: ^App, x, y0, w: f32) -> f32 {
	g := &a.gfx
	k := &a.kammi
	ed := &a.ed
	y := y0
	session_tabs(a, x, &y)
	heading(a, "WHAT KAMMI SEES", x, &y)
	if k.library {
		para(a, "Your question, this conversation, and the Library records it finds. Not this page.", x, &y, w, TEXT, .UI)
	} else if !a.lease.valid && !a.hall.active {
		para(a, "No note is open.", x, &y, w)
	} else if k.book.note_out {
		para(a, "Only the conversation. This page is kept out of it.", x, &y, w, TEXT, .UI)
	} else {
		sb := strings.builder_make(context.temp_allocator)
		lo, hi := core.page_view(ed, &sb, 0, 0, KAMMI_PAGE_BYTES)
		total := core.page_line_count(ed)
		name := a.hall.active ? a.hall.bind.title : a.ws.notes[a.note].name
		para(a, name, x, &y, w, TEXT, .UI_Bold)
		para(a, lo <= 1 && hi == total ? fmt.tprintf("The whole page, %d line%s.", total, total == 1 ? "" : "s") : fmt.tprintf("Lines %d to %d of %d, round its cursor, and the headings of the rest. It moves and searches to read more.", lo, hi, total), x, &y, w)
		if ed.agent.page.placed do para(a, fmt.tprintf("Its cursor is on line %d.", core.page_line_of_block(ed, core.page_cursor(ed).block)), x, &y, w)
	}
	bx := x
	bx += chip(a, .Kammi_Note, "Page on", bx, y, 24, !k.book.note_out && !k.library, 1) + 4
	chip(a, .Kammi_Note, "Page off", bx, y, 24, k.book.note_out || k.library, 2)
	y += 34
	if k.answers > 0 && k.stats.prompt + k.stats.cached > 0 {
		used := k.stats.prompt + k.stats.cached + k.stats.written
		para(a, fmt.tprintf("Last answer used %d of %d tokens.", used, md.LLAMA_CTX), x, &y, w)
		gx.fill_round(g, x, y, w, 4, 2, 0x252b29)
		gx.fill_round(g, x, y, max(w * f32(used) / md.LLAMA_CTX, 4), 4, 2, ACCENT)
		y += 14
	}

	y += 8
	added, struck := core.editor_agent_pending(ed)
	heading(a, "WAITING FOR YOU", x, &y)
	para(a, added + struck == 0 ? "Nothing." : fmt.tprintf("%d written, %d deleted.", added, struck), x, &y, w, TEXT, .UI)
	if added + struck > 0 {
		bx = x
		bx += pill(a, .Drawer_Adopt, "Keep", bx, y, true, true) + 6
		pill(a, .Drawer_Discard, "Discard", bx, y, false, true, 0, 26, DELETED)
		y += 38
	}

	y += 8
	heading(a, "HIGHLIGHTS", x, &y)
	bx = x
	for m, i in ([]string{"Off", "Subtle", "Vivid"}) do bx += chip(a, .Drawer_Mode, m, bx, y, 24, int(ed.highlights.mode) == i, i) + 4
	y += 38
	heading(a, "TAGGED ENTITIES", x, &y)
	reg := &a.ws.registry
	if len(reg.entities) == 0 do para(a, "Select text and choose Tag.", x, &y, w)
	for e, i in reg.entities {
		count := 0
		for s in ed.highlights.layers[.Semantic] {
			if s.hi - s.lo == u32(len(e.surface)) && s.kind == e.kind {
				bt := ed.doc.blocks[s.block].text[:]
				if string(bt[s.lo:s.hi]) == e.surface do count += 1
			}
		}
		tone := lighten(core.ENTITY_COLORS[e.kind], 0.3)
		kind := len(e.label) > 0 ? e.label : core.entity_kind_name(e.kind)
		meta := fmt.tprintf("%s · %d", kind, count)
		mw, _ := gx.measure_text(g, .UI_Small, meta)
		gx.fill_circle(g, x + 5, y + 11, 4, tone)
		gx.draw_text_line(g, .UI, e.surface, x + 18, y + 2, tone, w - mw - 60)
		gx.draw_text(g, .UI_Small, meta, x + w - mw - 32, y + 4, TEXT_MUTED)
		button(a, .Drawer_Untag, "×", x + w - 26, y - 1, 24, false, i, .UI, TEXT_MUTED)
		y += 27
	}
	y += 14
	heading(a, "NOTE", x, &y)
	st := note_stats(a)
	para(a, fmt.tprintf("%d words · %d blocks · %d bytes", st.words, len(ed.doc.blocks), st.bytes), x, &y, w, TEXT, .UI)
	return y
}

@(private = "file")
matches :: proc(t: ^core.Kammi_Thread, q: string) -> (hit: bool, line: string) {
	if len(t.messages) > 0 do line = t.messages[len(t.messages) - 1].text
	if q == "" do return true, line
	if strings.contains(strings.to_lower(t.title, context.temp_allocator), q) do return true, line
	for m in t.messages {
		low := strings.to_lower(m.text, context.temp_allocator)
		i := strings.index(low, q)
		if i < 0 do continue
		s := len(low) == len(m.text) ? max(i - 30, 0) : 0
		for s > 0 && m.text[s] & 0xC0 == 0x80 do s -= 1
		return true, m.text[s:]
	}
	return false, ""
}

@(private = "file")
page_history :: proc(a: ^App, x, y0, w: f32) -> f32 {
	g := &a.gfx
	k := &a.kammi
	y := y0
	heading(a, "CONVERSATIONS", x, &y)
	field_paint(a, &k.ui.search, .Kammi_Search, x, y, w, 32, a.atlas.focus == .Kammi_Field && k.ui.field == .Search, "Search every conversation…")
	y += 44
	q := strings.to_lower(strings.trim_space(field_text(&k.ui.search)), context.temp_allocator)
	shown := 0
	for &t, i in k.book.threads {
		hit, line := matches(&t, q)
		if !hit do continue
		shown += 1
		ROW :: f32(58)
		open := i == k.at
		add_zone(a, .Kammi_Open, x - 8, y, w + 16, ROW - 4, i)
		if open || hovered(a, .Kammi_Open, i) do gx.fill_round(g, x - 8, y, w + 16, ROW - 4, 6, open ? 0x1a2721 : SIDEBAR_HOVER)
		armed := k.ui.armed == t.id
		label := armed ? "Delete?" : "×"
		lw, _ := gx.measure_text(g, .UI_Small, label)
		gx.draw_text_line(g, .UI, t.title, x, y + 6, open ? ACCENT : TEXT, w - lw - 24)
		snippet, _ := strings.replace_all(core.brief(line, 90), "\n", " ", context.temp_allocator)
		gx.draw_text_line(g, .UI_Small, fmt.tprintf("%s · %s", ago(t.messages[len(t.messages) - 1].time if len(t.messages) > 0 else t.id / 1000), snippet), x, y + 29, TEXT_MUTED, w - 4)
		if !k.active do button(a, .Kammi_Delete, label, x + w - lw - 14, y + 3, 22, false, i, .UI_Small, armed ? TOOLBAR_ERROR : TEXT_MUTED)
		y += ROW
	}
	if shown == 0 do para(a, q == "" ? "No conversations yet." : "No conversation mentions that.", x, &y, w)
	return y
}

@(private = "file")
page_library :: proc(a: ^App, x, y0, w: f32) -> f32 {
	y := y0
	u := &a.library.ui
	bx := x
	bx += chip(a, .Library_Tab, "Your notes", bx, y, 24, !u.research, 0) + 4
	chip(a, .Library_Tab, "Research Library", bx, y, 24, u.research, 1)
	y += 36
	if u.research do return paint_library(a, x, y, w)
	para(a, "Search everything you have written in this workspace.", x, &y, w)
	return paint_memory(a, x, y + 4, w)
}

@(private = "file")
page_board :: proc(a: ^App, x, y0, w: f32) -> f32 {
	g := &a.gfx
	k := &a.kammi
	y := y0
	heading(a, "PROPOSALS", x, &y)
	if len(k.book.proposals) == 0 do para(a, "Nothing here yet. Use Save to board under any of Kammi's answers.", x, &y, w)
	#reverse for p, i in k.book.proposals {
		th := min(gx.gfx_label(g, .UI, p.text, w - 24).h, 130)
		h := th + 74
		gx.fill_round(g, x, y, w, h, 8, RAISED)
		TONES := [core.Proposal_State]u32{.Open = TEXT_MUTED, .Approved = ACCENT, .Rejected = DELETED}
		WORDS := [core.Proposal_State]string{.Open = "Waiting", .Approved = "Approved", .Rejected = "Rejected"}
		gx.draw_text_line(g, .UI_Small, p.note != "" ? fmt.tprintf("%s · from %s", WORDS[p.state], p.note) : WORDS[p.state], x + 12, y + 9, TONES[p.state], w - 24)
		gx.clip_push(g, x, y + 30, w, th)
		gx.draw_text(g, .UI, p.text, x + 12, y + 30, TEXT, p.state == .Rejected ? 0.5 : 1, w - 24)
		gx.clip_pop(g)
		bx, by := x + 2, y + h - 34
		if p.state != .Approved do bx += act(a, .Board_Approve, "Approve", bx, by, i, ACCENT)
		if p.state != .Rejected do bx += act(a, .Board_Reject, "Reject", bx, by, i)
		if p.state == .Approved && a.lease.valid && !k.active do bx += act(a, .Board_Page, "Add to page", bx, by, i, ACCENT)
		act(a, .Board_Remove, "Remove", bx, by, i)
		y += h + 10
	}
	y += 14
	heading(a, "LATELY", x, &y)
	if len(k.book.feed) == 0 do para(a, "Changes agents make to your pages are listed here.", x, &y, w)
	shown := 0
	#reverse for e in k.book.feed {
		if shown == 40 do break
		shown += 1
		th := gx.gfx_label(g, .UI_Small, e.text, w).h
		gx.draw_text(g, .UI_Small, e.text, x, y, SIDEBAR_TEXT, 1, w)
		gx.draw_text(g, .UI_Small, ago(e.time), x, y + th + 1, 0x5d6663)
		y += th + 26
	}
	return y
}

@(private = "file")
page_settings :: proc(a: ^App, x, y0, w: f32) -> f32 {
	k := &a.kammi
	y := y0
	heading(a, "MODEL", x, &y)
	bx := x
	bx += chip(a, .Drawer_Body, "On this machine", bx, y, 24, true) + 4
	gx.draw_text(&a.gfx, .UI_Small, "OpenRouter · later", bx + 9, y + 4, 0x4b5552)
	y += 34
	state, _, load := kammi_model_state(a)
	para(a, md.LLAMA_MODEL_NAME, x, &y, w, TEXT, .UI_Bold)
	switch {
	case !md.llama_installed(): para(a, "The model or its runtime isn't on this machine.", x, &y, w, TOOLBAR_ERROR)
	case state == .Ready:       para(a, fmt.tprintf("Ready. It loaded in %.1f seconds and holds about 3 GB of graphics memory until you release it.", load / 1000), x, &y, w)
	case state == .Loading:     para(a, "Loading…", x, &y, w)
	case:                       para(a, "It loads by itself with your first message, and runs only on this machine.", x, &y, w)
	}
	if state == .Ready || state == .Loading do pill(a, .Kammi_Release, "Release graphics memory", x, y, false, true, 0, 30)
	else do pill(a, .Kammi_Load, "Load now", x, y, true, md.llama_installed() && !a.mui.disabled, 0, 30)
	y += 50

	heading(a, "WHEN KAMMI CHANGES A PAGE", x, &y)
	bx = x
	bx += chip(a, .Kammi_Direct, "I keep or discard", bx, y, 24, !k.book.direct, 0) + 4
	chip(a, .Kammi_Direct, "Keep right away", bx, y, 24, k.book.direct, 1)
	y += 34
	para(a, k.book.direct ? "Changes are kept and saved as soon as it finishes. Undo takes them back." : "New lines get a green bar and deleted lines are crossed out. Your file stays as it was until you keep them.", x, &y, w)
	bx = x
	bx += chip(a, .Kammi_Follow, "Follow its cursor", bx, y, 24, !k.book.still, 0) + 4
	chip(a, .Kammi_Follow, "Stay where I am", bx, y, 24, k.book.still, 1)
	y += 44

	heading(a, "YOUR INSTRUCTIONS", x, &y)
	ah := area_height(a, &k.ui.instructions, w, 84, 220)
	area_paint(a, &k.ui.instructions, .Kammi_Instructions, x, y, w, ah, a.atlas.focus == .Kammi_Field && k.ui.field == .Instructions, "Kammi's voice, manners and limits…")
	y += ah + 10
	pill(a, .Kammi_Save, "Save instructions", x, y, true, strings.trim_space(area_text(&k.ui.instructions)) != k.book.instructions, 0, 30)
	y += 50

	heading(a, "OTHER AGENTS", x, &y)
	para(a, "Claude Code, Codex and others can work on the open page too, under the same rules. How to is in this workspace's folder:", x, &y, w)
	para(a, ".seekertype\\agent-page\\HOW-TO.md", x, &y, w, SIDEBAR_TEXT, .UI_Mono)
	return y
}

// ------------------------------------------------------------------ input

@(private = "file")
show :: proc(a: ^App, p: Kammi_Page) {
	a.kammi.ui.page = p
	a.kammi.ui.notice = ""
	a.kammi.ui.armed = 0
	a.kammi.ui.stick = p == .Chat
	a.atlas.rail_scroll = 0
}

@(private = "file")
focus :: proc(a: ^App, f: Kammi_Input) {
	a.atlas.focus = .Kammi_Field
	a.kammi.ui.field = f
}

@(private = "file")
save_book :: proc(a: ^App) {
	if !core.workspace_save_kammi(&a.ws, &a.kammi.book) do a.kammi.ui.notice = "Kammi's settings could not be saved."
}

@(private = "file")
send :: proc(a: ^App) {
	c := &a.kammi.ui.compose
	if kammi_send(a, area_text(c), a.kammi.library) do area_set(c, "")
}

kammi_click :: proc(a: ^App, z: Zone) -> bool {
	k := &a.kammi
	u := &k.ui
	t := kammi_thread(a)
	#partial switch z.id {
	case .Kammi_Compose, .Kammi_Search, .Kammi_Instructions, .Library_Query:
	case:
		if a.atlas.focus == .Kammi_Field && z.id != .Drawer_Body do a.atlas.focus = .Editor
	}
	if z.id != .Kammi_Delete do u.armed = 0
	#partial switch z.id {
	case .Kammi_Page:
		show(a, Kammi_Page(z.param))
	case .Kammi_Tab:
		u.about = z.param == 1
		u.stick = z.param == 0
		a.atlas.rail_scroll = 0
	case .Kammi_Compose:
		focus(a, .Message)
		area_click(a, &u.compose)
	case .Kammi_Instructions:
		focus(a, .Instructions)
		area_click(a, &u.instructions)
	case .Kammi_Search:
		focus(a, .Search)
	case .Kammi_Send:
		send(a)
		focus(a, .Message)
	case .Kammi_Stop:
		kammi_stop(a)
	case .Kammi_New:
		k.at = -1
		u.about = false
		u.notice = ""
		focus(a, .Message)
	case .Kammi_Note:
		if z.param == 0 && k.library do k.book.note_out = false // it read "off" while the Library was on
		else do k.book.note_out = z.param == 0 ? !k.book.note_out : z.param == 2
		k.library = false
		save_book(a)
	case .Kammi_Library:
		k.library = !k.library
		focus(a, .Message)
	case .Kammi_Source:
		n := z.param % lb.GIVEN_MAX
		if t == nil || z.param / lb.GIVEN_MAX >= len(t.messages) do return true
		if m := &t.messages[z.param / lb.GIVEN_MAX]; n < len(m.sources) {
			show(a, .Library)
			library_open(a, m.sources[n].id, m.sources[n].revision, true)
		}
	case .Library_Tab:
		a.library.ui.research = z.param == 1
		a.atlas.rail_scroll = 0
	case .Library_Query:
		focus(a, .Library)
	case .Kammi_Open:
		if k.active do return true
		k.at = z.param
		u.about = false
		show(a, .Chat)
	case .Kammi_Delete:
		if k.active || z.param >= len(k.book.threads) do return true
		th := &k.book.threads[z.param]
		if u.armed != th.id {
			u.armed = th.id
			return true
		}
		u.armed = 0
		if !core.workspace_delete_thread(&a.ws, th.id) {
			u.notice = "That conversation could not be deleted."
			return true
		}
		core.kammi_thread_destroy(th)
		ordered_remove(&k.book.threads, z.param)
		if k.at == z.param do k.at = -1
		else if k.at > z.param do k.at -= 1
	case .Kammi_Copy:
		if t != nil && z.param < len(t.messages) && clipboard_put(a, t.messages[z.param].text) do set_status(a, "COPIED / KAMMI'S ANSWER")
	case .Kammi_Add, .Kammi_Replace:
		if t != nil && z.param < len(t.messages) && !kammi_put(a, t.messages[z.param].text, z.id == .Kammi_Replace) do u.notice = "That could not go on the page."
	case .Kammi_Stage:
		if t == nil || z.param >= len(t.messages) do return true
		m := t.messages[z.param]
		append(&k.book.proposals, core.Kammi_Proposal{kammi_now(), .Open, strings.clone(m.note), strings.clone(m.text)})
		core.kammi_feed(&k.book, kammi_now(), fmt.tprintf("Saved to the board: “%s”", core.brief(m.text, 60)))
		save_book(a)
		set_status(a, "SAVED TO THE BOARD")
	case .Kammi_Retry:
		kammi_retry(a)
	case .Board_Approve, .Board_Reject, .Board_Remove, .Board_Page:
		if z.param >= len(k.book.proposals) do return true
		p := &k.book.proposals[z.param]
		#partial switch z.id {
		case .Board_Page:
			if !kammi_put(a, p.text, false) do u.notice = "That could not go on the page."
			return true
		case .Board_Remove:
			delete(p.note)
			delete(p.text)
			ordered_remove(&k.book.proposals, z.param)
		case:
			p.state = z.id == .Board_Approve ? .Approved : .Rejected
			core.kammi_feed(&k.book, kammi_now(), fmt.tprintf("%s: “%s”", p.state == .Approved ? "Approved" : "Rejected", core.brief(p.text, 60)))
		}
		save_book(a)
	case .Kammi_Load:
		kammi_model_load(a)
	case .Kammi_Release:
		kammi_model_release(a)
	case .Kammi_Direct:
		k.book.direct = z.param == 1
		save_book(a)
	case .Kammi_Follow:
		k.book.still = z.param == 1
		save_book(a)
	case .Kammi_Save:
		s := strings.trim_space(area_text(&u.instructions))
		if core.kammi_secret(s) {
			u.notice = "That looks like it holds a key or password, so it was not saved."
			return true
		}
		delete(k.book.instructions)
		k.book.instructions = strings.clone(s)
		save_book(a)
		set_status(a, "INSTRUCTIONS SAVED")
	case .Kammi_Strip:
	case:
		return library_click(a, z)
	}
	return true
}

kammi_char :: proc(a: ^App, s: string) -> bool {
	if a.atlas.focus != .Kammi_Field do return false
	switch a.kammi.ui.field {
	case .Message:      area_insert(&a.kammi.ui.compose, s)
	case .Instructions: area_insert(&a.kammi.ui.instructions, s)
	case .Search:       field_insert(&a.kammi.ui.search, s)
	case .Library:      field_insert(&a.library.ui.query, s)
	}
	return true
}

kammi_key :: proc(a: ^App, vk: u32) -> bool {
	if a.atlas.focus != .Kammi_Field do return false
	u := &a.kammi.ui
	if vk == win.VK_ESCAPE {
		if a.kammi.active do kammi_stop(a)
		else do a.atlas.focus = .Editor
		return true
	}
	if vk == win.VK_RETURN {
		switch u.field {
		case .Message:
			if key_down(win.VK_SHIFT) do area_insert(&u.compose, "\n")
			else do send(a)
		case .Instructions: area_insert(&u.instructions, "\n")
		case .Search:
		case .Library: library_search(a)
		}
		return true
	}
	switch u.field {
	case .Message:      return area_key(a, &u.compose, vk)
	case .Instructions: return area_key(a, &u.instructions, vk)
	case .Search:
		handled, _ := field_key(a, &u.search, vk)
		return handled
	case .Library:
		handled, _ := field_key(a, &a.library.ui.query, vk)
		return handled
	}
	return false
}

package main

// KAMMI rail: MEMORY RECALL. R08 exposes RecallMemory only as a kernel command (its shell
// shows memory as status); here the same recall is a surface: a query, the R08 scopes
// Workspace / This note, and the context packet's items with their source spans. Clicking
// an item opens the note at its span.

import "core:fmt"
import "core:strings"
import gx "../gfx"

MEM_ROW_H :: f32(50)
MEM_ROWS_MAX :: 6

paint_memory :: proc(a: ^App, x, y, w: f32) -> f32 {
	g := &a.gfx
	u := &a.mui
	y := y
	buf: [160]u8
	gx.draw_text(g, .UI_Small, "MEMORY RECALL", x, y, TEXT_MUTED)
	status: string
	switch {
	case u.disabled:        status = "off (--no-models)"
	case u.mem.error != "": status = u.mem.error
	case !u.mem.ready:      status = "opening…"
	case:                   status = fmt.bprintf(buf[:], "%d notes · %s", u.mem.records, u.mem.numerical ? "lexical + Jina" : "lexical only")
	}
	st := fit(g, .UI_Small, status, w - 120)
	sw, _ := gx.measure_text(g, .UI_Small, st)
	gx.draw_text(g, .UI_Small, st, x + w - sw, y, u.mem.error != "" ? TOOLBAR_ERROR : TEXT_MUTED)
	y += 22
	field_paint(a, &u.mem_query, .Mem_Query, x, y, w, 30, a.atlas.focus == .Memory_Query, "Recall from your notes…")
	y += 38
	bx := x
	bx += chip(a, .Mem_Scope, "Workspace", bx, y, 24, !u.mem_note, 0) + 6
	chip(a, .Mem_Scope, "This note", bx, y, 24, u.mem_note, 1)
	y += 32

	q := strings.trim_space(field_text(&u.mem_query))
	if q == "" do return y
	if u.mem_pending {
		gx.draw_text(g, .UI, "Recalling…", x, y, TEXT_MUTED)
		return y + 26
	}
	if len(u.mem_items) == 0 {
		gx.draw_text(g, .UI, "Nothing recalled for this query.", x, y, TEXT_MUTED, 1, w)
		return y + 26
	}
	s := u.mem
	pk := fmt.bprintf(buf[:], "%d delivered of %d · %d B · ~%d tok · %.1f ms", s.delivered, s.discovered, s.bytes, s.tokens, s.last_recall_ms)
	text1(g, .UI_Small, pk, x, y, w, TEXT_MUTED)
	y += 20
	for it, i in u.mem_items {
		if i >= MEM_ROWS_MAX {
			gx.draw_text(g, .UI_Small, fmt.bprintf(buf[:], "+%d more in the packet", len(u.mem_items) - MEM_ROWS_MAX), x, y + 2, TEXT_MUTED)
			y += 22
			break
		}
		add_zone(a, .Mem_Item, x - 6, y, w + 12, MEM_ROW_H - 4, i)
		if hovered(a, .Mem_Item, i) do gx.fill_round(g, x - 6, y, w + 12, MEM_ROW_H - 4, 6, SIDEBAR_HOVER)
		organs := strings.builder_make(context.temp_allocator)
		if it.lexical do strings.write_string(&organs, "lexical")
		if it.numerical {
			if strings.builder_len(organs) > 0 do strings.write_string(&organs, " + ")
			strings.write_string(&organs, "Jina")
		}
		if it.direct {
			if strings.builder_len(organs) > 0 do strings.write_string(&organs, " + ")
			strings.write_string(&organs, "direct")
		}
		meta := fmt.bprintf(buf[:], "%s · %.3f", strings.to_string(organs), it.score)
		mw, _ := gx.measure_text(g, .UI_Small, meta)
		title := it.title != "" ? it.title : it.rel
		text1(g, .UI_Bold, title, x, y + 4, w - mw - 10, TEXT)
		gx.draw_text(g, .UI_Small, meta, x + w - mw, y + 6, TEXT_MUTED)
		ex, _ := strings.replace_all(strings.trim_space(it.excerpt), "\n", " ", context.temp_allocator)
		text1(g, .UI, ex, x, y + 25, w, SIDEBAR_TEXT)
		y += MEM_ROW_H
	}
	return y + 4
}

memory_click :: proc(a: ^App, z: Zone) -> bool {
	u := &a.mui
	if z.id != .Mem_Query && a.atlas.focus == .Memory_Query do a.atlas.focus = .Editor
	#partial switch z.id {
	case .Mem_Query:
		a.atlas.focus = .Memory_Query
	case .Mem_Scope:
		u.mem_note = z.param == 1
		memory_recall_async(a)
	case .Mem_Item:
		if z.param < len(u.mem_items) {
			it := u.mem_items[z.param]
			note := be_note_index(a, it.rel)
			if note >= 0 do atlas_reveal(a, note, it.start, it.end, false)
			else do set_status(a, "That note is not in the atlas yet.")
		}
	case:
		return false
	}
	invalidate(a)
	return true
}

memory_char :: proc(a: ^App, s: string) -> bool {
	if a.atlas.focus != .Memory_Query do return false
	if field_insert(&a.mui.mem_query, s) do memory_recall_async(a)
	return true
}

memory_key :: proc(a: ^App, vk: u32) -> bool {
	if a.atlas.focus != .Memory_Query do return false
	if vk == 0x1B {
		a.atlas.focus = .Editor
		return true
	}
	if vk == 0x0D {
		// Enter re-asks (the note may have been saved since)
		delete(a.mui.mem_asked)
		a.mui.mem_asked = ""
		memory_recall_async(a)
		return true
	}
	handled, changed := field_key(a, &a.mui.mem_query, vk)
	if changed do memory_recall_async(a)
	return handled
}

@(private = "file")
be_note_index :: proc(a: ^App, rel: string) -> int {
	for n, i in a.backend.notes do if n.rel == rel do return i
	return -1
}


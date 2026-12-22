package main

// A one-line text field for host panels (atlas entity search, registry editor name).
// UTF-8 bytes with a caret on a code point boundary; no selection, no IME composition.

import "core:strings"
import win "core:sys/windows"
import core "../core"
import gx "../gfx"

Text_Field :: struct {
	buf:   [512]u8,
	n:     int,
	caret: int,
}

field_text :: proc(f: ^Text_Field) -> string {
	return string(f.buf[:f.n])
}

field_set :: proc(f: ^Text_Field, s: string) {
	f.n = min(len(s), len(f.buf))
	for f.n > 0 && f.n < len(s) && (s[f.n] & 0xC0) == 0x80 do f.n -= 1 // never cut a code point
	copy(f.buf[:f.n], s[:f.n])
	f.caret = f.n
}

field_insert :: proc(f: ^Text_Field, s: string) -> bool {
	clean := s
	if i := strings.index_any(clean, "\r\n\t"); i >= 0 do clean = clean[:i] // one line only
	if clean == "" || f.n + len(clean) > len(f.buf) do return false
	copy(f.buf[f.caret + len(clean):f.n + len(clean)], f.buf[f.caret:f.n])
	copy(f.buf[f.caret:], clean)
	f.n += len(clean)
	f.caret += len(clean)
	return true
}

// Editing keys. Returns true when the key changed the text or moved the caret.
field_key :: proc(a: ^App, f: ^Text_Field, vk: u32) -> (handled, changed: bool) {
	ctrl := key_down(win.VK_CONTROL)
	switch vk {
	case win.VK_BACK:
		if f.caret == 0 do return true, false
		lo := core.utf8_prev(f.buf[:f.n], f.caret)
		if ctrl do lo = 0
		copy(f.buf[lo:], f.buf[f.caret:f.n])
		f.n -= f.caret - lo
		f.caret = lo
		return true, true
	case win.VK_DELETE:
		if f.caret >= f.n do return true, false
		hi := f.caret + 1
		for hi < f.n && (f.buf[hi] & 0xC0) == 0x80 do hi += 1
		copy(f.buf[f.caret:], f.buf[hi:f.n])
		f.n -= hi - f.caret
		return true, true
	case win.VK_LEFT:
		if f.caret > 0 do f.caret = core.utf8_prev(f.buf[:f.n], f.caret)
		return true, false
	case win.VK_RIGHT:
		if f.caret < f.n {
			f.caret += 1
			for f.caret < f.n && (f.buf[f.caret] & 0xC0) == 0x80 do f.caret += 1
		}
		return true, false
	case win.VK_HOME:
		f.caret = 0
		return true, false
	case win.VK_END:
		f.caret = f.n
		return true, false
	case 'V':
		if !ctrl do return false, false
		if s, ok := clipboard_paste(a); ok do return true, field_insert(f, s)
		return true, false
	}
	return false, false
}

// Draws the box, the text (or placeholder) and, when focused, the caret.
field_paint :: proc(a: ^App, f: ^Text_Field, id: Zone_Id, x, y, w, h: f32, focused: bool, placeholder: string) {
	g := &a.gfx
	add_zone(a, id, x, y, w, h)
	gx.fill_round(g, x, y, w, h, 6, 0x0d1110)
	gx.stroke_round(g, x, y, w, h, 6, 1, focused ? ACCENT : BORDER, focused ? 0.8 : 1)
	gx.clip_push(g, x + 8, y, w - 16, h)
	defer gx.clip_pop(g)
	s := field_text(f)
	_, th := gx.measure_text(g, .UI, "Ag")
	ty := y + (h - th) / 2
	// keep the caret in view when the text is wider than the box
	cw, _ := gx.measure_text(g, .UI, s[:f.caret])
	shift := max(cw - (w - 22), 0)
	if f.n == 0 do gx.draw_text(g, .UI, placeholder, x + 10, ty, TEXT_MUTED)
	else do gx.draw_text(g, .UI, s, x + 10 - shift, ty, TEXT)
	if focused do gx.fill_rect(g, x + 10 + cw - shift, ty + 1, 1.5, th - 2, ACCENT)
}

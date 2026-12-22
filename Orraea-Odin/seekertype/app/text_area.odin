package main

// A wrapping text box for host panels (Kammi's message box and instructions): UTF-8 with a
// caret, no selection. Enter is the owner's to handle.

import "core:strings"
import win "core:sys/windows"
import core "../core"
import gx "../gfx"

Text_Area :: struct {
	buf:    [8192]u8,
	n:      int,
	caret:  int,
	// where it was last painted, for clicks and Up/Down
	x, y, w: f32,
	shift:  f32,
}

@(private = "file") PAD_X :: f32(10)
@(private = "file") PAD_Y :: f32(8)

area_text :: proc(t: ^Text_Area) -> string {
	return string(t.buf[:t.n])
}

area_set :: proc(t: ^Text_Area, s: string) {
	t.n = min(len(s), len(t.buf))
	for t.n > 0 && t.n < len(s) && (s[t.n] & 0xC0) == 0x80 do t.n -= 1
	copy(t.buf[:t.n], s[:t.n])
	t.caret = t.n
}

area_insert :: proc(t: ^Text_Area, s: string) -> bool {
	clean, _ := strings.remove_all(s, "\r", context.temp_allocator)
	if clean == "" || t.n + len(clean) > len(t.buf) do return false
	copy(t.buf[t.caret + len(clean):t.n + len(clean)], t.buf[t.caret:t.n])
	copy(t.buf[t.caret:], clean)
	t.n += len(clean)
	t.caret += len(clean)
	return true
}

@(private = "file")
area_cut :: proc(t: ^Text_Area, lo, hi: int) {
	copy(t.buf[lo:], t.buf[hi:t.n])
	t.n -= hi - lo
	t.caret = lo
}

@(private = "file")
area_at :: proc(a: ^App, t: ^Text_Area, px, py: f32) -> int {
	marks := make([dynamic]u32, context.temp_allocator)
	l := gx.gfx_layout(&a.gfx, .UI, area_text(t), t.w - 2 * PAD_X, &marks)
	if l == nil || len(marks) == 0 do return t.caret
	defer gx.com_release(&l)
	trailing, inside: win.BOOL
	m: gx.DWRITE_HIT_TEST_METRICS
	l.vt.HitTestPoint(l, px, py, &trailing, &inside, &m)
	pos := m.text_position
	if trailing do pos += m.length
	return min(int(marks[min(int(pos), len(marks) - 1)]), t.n)
}

@(private = "file")
area_caret :: proc(l: ^gx.IDWriteTextLayout, marks: []u32, caret: int) -> (x, y, h: f32) {
	pos: u32
	for m, i in marks do if int(m) <= caret do pos = u32(i)
	m: gx.DWRITE_HIT_TEST_METRICS
	l.vt.HitTestTextPosition(l, pos, false, &x, &y, &m)
	return x, m.top, m.height
}

area_click :: proc(a: ^App, t: ^Text_Area) {
	t.caret = area_at(a, t, a.mouse_x - t.x - PAD_X, a.mouse_y - t.y - PAD_Y + t.shift)
}

area_key :: proc(a: ^App, t: ^Text_Area, vk: u32) -> bool {
	ctrl := key_down(win.VK_CONTROL)
	s := t.buf[:t.n]
	switch vk {
	case win.VK_BACK:
		if t.caret > 0 do area_cut(t, ctrl ? core.word_left(s, t.caret) : core.utf8_prev(s, t.caret), t.caret)
	case win.VK_DELETE:
		if t.caret < t.n do area_cut(t, t.caret, ctrl ? core.word_right(s, t.caret) : core.utf8_next(s, t.caret))
	case win.VK_LEFT:
		if t.caret > 0 do t.caret = ctrl ? core.word_left(s, t.caret) : core.utf8_prev(s, t.caret)
	case win.VK_RIGHT:
		if t.caret < t.n do t.caret = ctrl ? core.word_right(s, t.caret) : core.utf8_next(s, t.caret)
	case win.VK_HOME, win.VK_END, win.VK_UP, win.VK_DOWN:
		marks := make([dynamic]u32, context.temp_allocator)
		l := gx.gfx_layout(&a.gfx, .UI, string(s), t.w - 2 * PAD_X, &marks)
		if l == nil do return true
		x, y, h := area_caret(l, marks[:], t.caret)
		gx.com_release(&l)
		switch vk {
		case win.VK_HOME: t.caret = ctrl ? 0 : area_at(a, t, -1, y + h / 2)
		case win.VK_END:
			t.caret = ctrl ? t.n : area_at(a, t, 1e5, y + h / 2)
			if !ctrl && t.caret > 0 && t.buf[t.caret - 1] == '\n' do t.caret -= 1
		case win.VK_UP:   t.caret = y - h / 2 < 0 ? 0 : area_at(a, t, x, y - h / 2)
		case win.VK_DOWN: t.caret = area_at(a, t, x, y + h * 1.5)
		}
	case 'V':
		if !ctrl do return false
		if p, ok := clipboard_paste(a); ok do area_insert(t, p)
	case:
		return false
	}
	return true
}

// Height for the text at width w, between lo and hi.
area_height :: proc(a: ^App, t: ^Text_Area, w, lo, hi: f32) -> f32 {
	l := gx.gfx_layout(&a.gfx, .UI, t.n > 0 ? area_text(t) : "Ag", w - 2 * PAD_X)
	defer gx.com_release(&l)
	return clamp(gx.layout_metrics(l).height + 2 * PAD_Y, lo, hi)
}

area_paint :: proc(a: ^App, t: ^Text_Area, id: Zone_Id, x, y, w, h: f32, focused: bool, hint: string) {
	g := &a.gfx
	add_zone(a, id, x, y, w, h)
	t.x, t.y, t.w = x, y, w
	gx.fill_round(g, x, y, w, h, 6, 0x0d1110)
	gx.stroke_round(g, x, y, w, h, 6, 1, focused ? ACCENT : BORDER, focused ? 0.8 : 1)
	gx.clip_push(g, x + 2, y + 2, w - 4, h - 4)
	defer gx.clip_pop(g)
	if t.n == 0 do gx.draw_text(g, .UI, hint, x + PAD_X, y + PAD_Y, TEXT_MUTED, 1, w - 2 * PAD_X)
	marks := make([dynamic]u32, context.temp_allocator)
	l := gx.gfx_layout(g, .UI, area_text(t), w - 2 * PAD_X, &marks)
	if l == nil do return
	defer gx.com_release(&l)
	cx, cy, ch := area_caret(l, marks[:], t.caret)
	inner := h - 2 * PAD_Y
	if cy < t.shift do t.shift = cy
	if cy + ch > t.shift + inner do t.shift = cy + ch - inner
	t.shift = clamp(t.shift, 0, max(gx.layout_metrics(l).height - inner, 0))
	gx.draw_layout(g, l, x + PAD_X, y + PAD_Y - t.shift, TEXT)
	if focused do gx.fill_rect(g, x + PAD_X + cx, y + PAD_Y + cy - t.shift + 1, 1.5, ch - 2, ACCENT)
}

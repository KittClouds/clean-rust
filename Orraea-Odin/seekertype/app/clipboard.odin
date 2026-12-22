package main

import "core:mem"
import win "core:sys/windows"
import core "../core"

clipboard_copy :: proc(a: ^App) -> bool {
	if core.selection_empty(a.ed.sel) do return false
	return clipboard_put(a, core.editor_selected_text(&a.ed, context.temp_allocator))
}

clipboard_put :: proc(a: ^App, text: string) -> bool {
	w := win.utf8_to_utf16(text, context.temp_allocator)
	if !win.OpenClipboard(a.hwnd) do return false
	defer win.CloseClipboard()
	win.EmptyClipboard()
	bytes := (len(w) + 1) * 2
	h := win.GlobalAlloc(win.GMEM_MOVEABLE, uint(bytes))
	if h == nil do return false
	p := win.GlobalLock(win.HGLOBAL(h))
	if p == nil do return false
	mem.copy(p, raw_data(w), len(w) * 2)
	([^]u16)(p)[len(w)] = 0
	win.GlobalUnlock(win.HGLOBAL(h))
	return win.SetClipboardData(win.CF_UNICODETEXT, win.HANDLE(h)) != nil
}

clipboard_paste :: proc(a: ^App) -> (string, bool) {
	if !win.IsClipboardFormatAvailable(win.CF_UNICODETEXT) do return "", false
	if !win.OpenClipboard(a.hwnd) do return "", false
	defer win.CloseClipboard()
	h := win.GetClipboardData(win.CF_UNICODETEXT)
	if h == nil do return "", false
	p := ([^]u16)(win.GlobalLock(win.HGLOBAL(h)))
	if p == nil do return "", false
	defer win.GlobalUnlock(win.HGLOBAL(h))
	n := 0
	for p[n] != 0 do n += 1
	s, err := win.utf16_to_utf8(p[:n], context.temp_allocator)
	if err != nil do return "", false
	// normalise CRLF
	out := make([dynamic]u8, 0, len(s), context.temp_allocator)
	for i in 0 ..< len(s) do if s[i] != '\r' do append(&out, s[i])
	return string(out[:]), true
}

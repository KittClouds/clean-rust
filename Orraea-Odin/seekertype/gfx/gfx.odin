package seeker_gfx

import "core:strings"
import win "core:sys/windows"

// Font roles used by the app. Each role is one IDWriteTextFormat created up front.
Font_Role :: enum u8 {
	Body,
	H1, H2, H3, H4, H5, H6,
	Code,
	UI,
	UI_Small,
	UI_Bold,
	UI_Mono,
	Icon,
}

Font_Spec :: struct {
	family: string,
	size:   f32,
	weight: u32,
	line:   f32, // line height multiplier (0 = font default)
}

Gfx :: struct {
	hwnd:        win.HWND,
	d2d:         ^ID2D1Factory,
	dw:          ^IDWriteFactory,
	rt:          ^ID2D1HwndRenderTarget,
	brush:       ^ID2D1SolidColorBrush,
	formats:     [Font_Role]^IDWriteTextFormat,
	specs:       [Font_Role]Font_Spec,
	dpi:         f32,
	width:       f32, // DIPs
	height:      f32,
	effects:     [dynamic]^ID2D1SolidColorBrush, // per-color brushes used as drawing effects
	effect_rgba: [dynamic]u32,
	utf16:       [dynamic]u16,
	family_buf:  [Font_Role][64]u16,
	labels:      [LABEL_CACHE]Label,
	frame:       u64,
	immediate:   bool, // present without waiting for vblank (bench only)
}

rgba :: proc "contextless" (c: u32, alpha: f32 = 1) -> D2D_COLOR {
	return D2D_COLOR{f32((c >> 16) & 0xFF) / 255, f32((c >> 8) & 0xFF) / 255, f32(c & 0xFF) / 255, alpha}
}

gfx_init :: proc(g: ^Gfx, hwnd: win.HWND, specs: [Font_Role]Font_Spec) -> bool {
	g.hwnd = hwnd
	g.specs = specs
	opts := u32(0)
	if !SUCCEEDED(D2D1CreateFactory(0, &IID_ID2D1Factory, &opts, (^rawptr)(&g.d2d))) do return false
	if !SUCCEEDED(DWriteCreateFactory(0, &IID_IDWriteFactory, (^rawptr)(&g.dw))) do return false
	g.dpi = f32(win.GetDpiForWindow(hwnd))
	if g.dpi <= 0 do g.dpi = 96
	g.effects = make([dynamic]^ID2D1SolidColorBrush, 0, 32)
	g.effect_rgba = make([dynamic]u32, 0, 32)
	g.utf16 = make([dynamic]u16, 0, 4096)
	locale := win.L("en-us")
	for role in Font_Role {
		s := specs[role]
		n := win.MultiByteToWideChar(win.CP_UTF8, 0, raw_data(s.family), i32(len(s.family)), &g.family_buf[role][0], 63)
		g.family_buf[role][n] = 0
		fmt: ^IDWriteTextFormat
		hr := g.dw.vt.CreateTextFormat(g.dw, win.LPCWSTR(&g.family_buf[role][0]), nil, s.weight, DWRITE_FONT_STYLE_NORMAL, DWRITE_FONT_STRETCH_NORMAL, s.size, win.LPCWSTR(locale), &fmt)
		if !SUCCEEDED(hr) do return false
		if s.line > 0 {
			lh := s.size * s.line
			fmt.vt.SetLineSpacing(fmt, DWRITE_LINE_SPACING_METHOD_UNIFORM, lh, lh * 0.78)
		}
		g.formats[role] = fmt
	}
	return gfx_create_target(g)
}

gfx_create_target :: proc(g: ^Gfx) -> bool {
	rc: win.RECT
	win.GetClientRect(g.hwnd, &rc)
	props := D2D_RENDER_TARGET_PROPERTIES{dpi_x = g.dpi, dpi_y = g.dpi}
	hprops := D2D_HWND_RENDER_TARGET_PROPERTIES{
		hwnd       = g.hwnd,
		pixel_size = {u32(max(rc.right - rc.left, 1)), u32(max(rc.bottom - rc.top, 1))},
		present_options = g.immediate ? D2D1_PRESENT_OPTIONS_IMMEDIATELY : 0,
	}
	if !SUCCEEDED(g.d2d.vt.CreateHwndRenderTarget(g.d2d, &props, &hprops, &g.rt)) do return false
	g.rt.vt.SetDpi(g.rt, g.dpi, g.dpi)
	g.rt.vt.SetTextAntialiasMode(g.rt, D2D1_TEXT_ANTIALIAS_MODE_CLEARTYPE)
	c := rgba(0xFFFFFF)
	if !SUCCEEDED(g.rt.vt.CreateSolidColorBrush(g.rt, &c, nil, &g.brush)) do return false
	g.width = f32(rc.right - rc.left) * 96 / g.dpi
	g.height = f32(rc.bottom - rc.top) * 96 / g.dpi
	return true
}

@(private)
release_target :: proc(g: ^Gfx) {
	for &b in g.effects do com_release(&b)
	clear(&g.effects)
	clear(&g.effect_rgba)
	com_release(&g.brush)
	com_release(&g.rt)
}

gfx_destroy :: proc(g: ^Gfx) {
	release_target(g)
	for &l in g.labels do com_release(&l.layout)
	for &f in g.formats do com_release(&f)
	com_release(&g.dw)
	com_release(&g.d2d)
	delete(g.effects)
	delete(g.effect_rgba)
	delete(g.utf16)
}

gfx_resize :: proc(g: ^Gfx, pw, ph: i32) {
	if g.rt == nil do return
	sz := D2D_SIZE_U{u32(max(pw, 1)), u32(max(ph, 1))}
	g.rt.vt.Resize(g.rt, &sz)
	g.width = f32(pw) * 96 / g.dpi
	g.height = f32(ph) * 96 / g.dpi
}

gfx_set_dpi :: proc(g: ^Gfx, dpi: f32) {
	g.dpi = dpi
	if g.rt != nil do g.rt.vt.SetDpi(g.rt, dpi, dpi)
}

gfx_begin :: proc(g: ^Gfx, clear: u32) {
	g.rt.vt.BeginDraw(g.rt)
	m := D2D_MATRIX{1, 0, 0, 1, 0, 0}
	g.rt.vt.SetTransform(g.rt, &m)
	c := rgba(clear)
	g.rt.vt.Clear(g.rt, &c)
}

// Returns false when the device was lost and the target had to be recreated.
gfx_end :: proc(g: ^Gfx) -> bool {
	hr := g.rt.vt.EndDraw(g.rt, nil, nil)
	if hr == D2DERR_RECREATE_TARGET {
		release_target(g)
		gfx_create_target(g)
		return false
	}
	return true
}

gfx_color :: proc(g: ^Gfx, c: u32, a: f32 = 1) -> ^ID2D1SolidColorBrush {
	col := rgba(c, a)
	g.brush.vt.SetColor(g.brush, &col)
	return g.brush
}

// A persistent brush per color, used as a DirectWrite drawing effect (text color run).
gfx_effect :: proc(g: ^Gfx, c: u32) -> ^ID2D1SolidColorBrush {
	for v, i in g.effect_rgba do if v == c do return g.effects[i]
	col := rgba(c)
	b: ^ID2D1SolidColorBrush
	if !SUCCEEDED(g.rt.vt.CreateSolidColorBrush(g.rt, &col, nil, &b)) do return nil
	append(&g.effects, b)
	append(&g.effect_rgba, c)
	return b
}

fill_rect :: proc(g: ^Gfx, x, y, w, h: f32, c: u32, a: f32 = 1) {
	r := D2D_RECT{x, y, x + w, y + h}
	g.rt.vt.FillRectangle(g.rt, &r, gfx_color(g, c, a))
}

fill_round :: proc(g: ^Gfx, x, y, w, h, radius: f32, c: u32, a: f32 = 1) {
	r := D2D_ROUNDED_RECT{{x, y, x + w, y + h}, radius, radius}
	g.rt.vt.FillRoundedRectangle(g.rt, &r, gfx_color(g, c, a))
}

stroke_round :: proc(g: ^Gfx, x, y, w, h, radius, width: f32, c: u32, a: f32 = 1) {
	r := D2D_ROUNDED_RECT{{x + width / 2, y + width / 2, x + w - width / 2, y + h - width / 2}, radius, radius}
	g.rt.vt.DrawRoundedRectangle(g.rt, &r, gfx_color(g, c, a), width, nil)
}

line :: proc(g: ^Gfx, x0, y0, x1, y1, width: f32, c: u32, a: f32 = 1) {
	g.rt.vt.DrawLine(g.rt, {x0, y0}, {x1, y1}, gfx_color(g, c, a), width, nil)
}

fill_circle :: proc(g: ^Gfx, cx, cy, r: f32, c: u32, a: f32 = 1) {
	e := [4]f32{cx, cy, r, r}
	g.rt.vt.FillEllipse(g.rt, &e, gfx_color(g, c, a))
}

clip_push :: proc(g: ^Gfx, x, y, w, h: f32) {
	r := D2D_RECT{x, y, x + w, y + h}
	g.rt.vt.PushAxisAlignedClip(g.rt, &r, D2D1_ANTIALIAS_MODE_ALIASED)
}

clip_pop :: proc(g: ^Gfx) {
	g.rt.vt.PopAxisAlignedClip(g.rt)
}

// ------------------------------------------------------------------- text

// UTF-8 -> UTF-16 into g.utf16, also filling u16_to_u8 (index per UTF-16 unit, plus one
// trailing entry for the end) when map_out != nil.
gfx_utf16 :: proc(g: ^Gfx, s: string, map_out: ^[dynamic]u32 = nil) -> []u16 {
	clear(&g.utf16)
	if map_out != nil do clear(map_out)
	i := 0
	for i < len(s) {
		c := u32(s[i])
		n := 1
		cp: u32
		switch {
		case c < 0x80:
			cp = c
		case c >= 0xF0 && i + 3 < len(s):
			cp = (c & 0x07) << 18 | (u32(s[i + 1]) & 0x3F) << 12 | (u32(s[i + 2]) & 0x3F) << 6 | (u32(s[i + 3]) & 0x3F)
			n = 4
		case c >= 0xE0 && i + 2 < len(s):
			cp = (c & 0x0F) << 12 | (u32(s[i + 1]) & 0x3F) << 6 | (u32(s[i + 2]) & 0x3F)
			n = 3
		case c >= 0xC0 && i + 1 < len(s):
			cp = (c & 0x1F) << 6 | (u32(s[i + 1]) & 0x3F)
			n = 2
		case:
			cp = 0xFFFD
		}
		if cp >= 0x10000 {
			v := cp - 0x10000
			append(&g.utf16, u16(0xD800 + (v >> 10)), u16(0xDC00 + (v & 0x3FF)))
			if map_out != nil do append(map_out, u32(i), u32(i))
		} else {
			append(&g.utf16, u16(cp))
			if map_out != nil do append(map_out, u32(i))
		}
		i += n
	}
	if map_out != nil do append(map_out, u32(len(s)))
	return g.utf16[:]
}

gfx_layout :: proc(g: ^Gfx, role: Font_Role, s: string, max_w: f32, map_out: ^[dynamic]u32 = nil, wrap := true) -> ^IDWriteTextLayout {
	w := gfx_utf16(g, s, map_out)
	layout: ^IDWriteTextLayout
	ptr: [^]u16 = raw_data(w) if len(w) > 0 else nil
	if !SUCCEEDED(g.dw.vt.CreateTextLayout(g.dw, ptr, u32(len(w)), g.formats[role], max(max_w, 1), 100000, &layout)) do return nil
	if !wrap do layout.vt.SetWordWrapping(layout, DWRITE_WORD_WRAPPING_NO_WRAP)
	return layout
}

draw_layout :: proc(g: ^Gfx, layout: ^IDWriteTextLayout, x, y: f32, c: u32, a: f32 = 1) {
	if layout == nil do return
	g.rt.vt.DrawTextLayout(g.rt, {x, y}, layout, gfx_color(g, c, a), D2D1_DRAW_TEXT_OPTIONS_ENABLE_COLOR_FONT)
}

layout_metrics :: proc(layout: ^IDWriteTextLayout) -> DWRITE_TEXT_METRICS {
	m: DWRITE_TEXT_METRICS
	if layout != nil do layout.vt.GetMetrics(layout, &m)
	return m
}

// UI labels go through a small cache so steady-state frames create no COM objects.
LABEL_CACHE :: 256

Label :: struct {
	key:    u64,
	layout: ^IDWriteTextLayout,
	w, h:   f32,
	used:   u64,
}

@(private)
label_key :: proc "contextless" (role: Font_Role, s: string, max_w: f32) -> u64 {
	h: u64 = 0xcbf29ce484222325
	for i in 0 ..< len(s) {
		h ~= u64(s[i])
		h *= 0x100000001b3
	}
	h ~= u64(role) << 56
	h *= 0x100000001b3
	h ~= u64(transmute(u32)max_w)
	h *= 0x100000001b3
	return h
}

gfx_label :: proc(g: ^Gfx, role: Font_Role, s: string, max_w: f32 = 4000) -> ^Label {
	key := label_key(role, s, max_w)
	g.frame += 1
	victim := 0
	for &l, i in g.labels {
		if l.layout != nil && l.key == key {
			l.used = g.frame
			return &l
		}
		if l.used < g.labels[victim].used do victim = i
	}
	l := &g.labels[victim]
	com_release(&l.layout)
	l.layout = gfx_layout(g, role, s, max_w, nil, max_w < 4000)
	l.key = key
	l.used = g.frame
	m := layout_metrics(l.layout)
	l.w, l.h = m.width_incl_trailing, m.height
	return l
}

draw_text :: proc(g: ^Gfx, role: Font_Role, s: string, x, y: f32, c: u32, a: f32 = 1, max_w: f32 = 4000) -> f32 {
	l := gfx_label(g, role, s, max_w)
	if l.layout == nil do return 0
	draw_layout(g, l.layout, x, y, c, a)
	return l.w
}

measure_text :: proc(g: ^Gfx, role: Font_Role, s: string) -> (w, h: f32) {
	l := gfx_label(g, role, s)
	return l.w, l.h
}

// One line that never wraps: text wider than max_w is cut and ends in "…".
draw_text_line :: proc(g: ^Gfx, role: Font_Role, s: string, x, y: f32, c: u32, max_w: f32) {
	w, _ := measure_text(g, role, s)
	if w <= max_w {
		draw_text(g, role, s, x, y, c)
		return
	}
	n := int(f32(len(s)) * max(max_w, 0) / w)
	for n > 0 {
		for n > 0 && s[n] & 0xC0 == 0x80 do n -= 1 // whole characters only
		cut := strings.concatenate({strings.trim_right_space(s[:n]), "…"}, context.temp_allocator)
		if cw, _ := measure_text(g, role, cut); cw <= max_w {
			draw_text(g, role, cut, x, y, c)
			return
		}
		n -= 1
	}
}

text_range :: #force_inline proc "contextless" (start, length: u32) -> DWRITE_TEXT_RANGE {
	return DWRITE_TEXT_RANGE{start, length}
}

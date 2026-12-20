package graph_render_v2_viewer

import windows "core:sys/windows"
import gr "../src"

foreign import viewer_dwm "system:Dwmapi.lib"

@(default_calling_convention="system")
foreign viewer_dwm {
	DwmSetWindowAttribute :: proc(hwnd: windows.HWND, attribute: windows.DWORD, value: windows.LPCVOID, value_size: windows.DWORD) -> windows.HRESULT ---
}

SIDEBAR_WIDTH  :: 316
TOPBAR_HEIGHT  :: 66
CANVAS_BAR     :: 42
FOOTER_HEIGHT  :: 38
CANVAS_TOP     :: TOPBAR_HEIGHT + CANVAS_BAR
VIEWER_CLASS   :: "GraphRenderV2Shell"
CANVAS_CLASS   :: "GraphRenderV2Canvas"

Viewer_State :: struct {
	parent:           windows.HWND,
	canvas:           windows.HWND,
	dragging:         bool,
	last_x:           i32,
	last_y:           i32,
	show_edges:       bool,
	center:           [3]f32,
	initial_center:   [3]f32,
	base_half_y:      f32,
	half_depth:       f32,
	zoom:             f32,
	world_per_pixel:  f32,
	node_count:       u64,
	edge_count:       u64,
	brick_count:      u64,
	archive_name:     string,
	adapter_name:     [128]u8,
	adapter_name_len: int,
	backend:          gr.Vram_Pool_Tier,
	pending_pool:     bool,
	requested_pool:   gr.Vram_Pool_Tier,
	ready:            bool,
}

viewer_state: Viewer_State
viewer_parent_class_storage: [64]u16
viewer_canvas_class_storage: [64]u16
viewer_parent_class_name: windows.LPCWSTR
viewer_canvas_class_name: windows.LPCWSTR
viewer_font_brand: windows.HFONT
viewer_font_title: windows.HFONT
viewer_font_body:  windows.HFONT
viewer_font_label: windows.HFONT
viewer_font_mono:  windows.HFONT

viewer_ui_create :: proc(hinstance: windows.HINSTANCE) -> (parent, canvas: windows.HWND, ok: bool) {
	parent_name := windows.utf8_to_wstring_buf(viewer_parent_class_storage[:], VIEWER_CLASS)
	canvas_name := windows.utf8_to_wstring_buf(viewer_canvas_class_storage[:], CANVAS_CLASS)
	viewer_parent_class_name = parent_name
	viewer_canvas_class_name = canvas_name
	viewer_font_brand = create_ui_font(15, 700)
	viewer_font_title = create_ui_font(22, 700)
	viewer_font_body = create_ui_font(14, 400)
	viewer_font_label = create_ui_font(11, 700)
	viewer_font_mono = create_ui_font(13, 600, "Consolas")

	parent_class := windows.WNDCLASSEXW{
		cbSize = size_of(windows.WNDCLASSEXW),
		style = windows.CS_HREDRAW | windows.CS_VREDRAW,
		lpfnWndProc = viewer_parent_proc,
		hInstance = hinstance,
		hCursor = windows.LoadCursorA(nil, windows.IDC_ARROW),
		lpszClassName = parent_name,
	}
	if windows.RegisterClassExW(&parent_class) == 0 {
		viewer_ui_destroy(nil, hinstance)
		return nil, nil, false
	}
	canvas_class := windows.WNDCLASSEXW{
		cbSize = size_of(windows.WNDCLASSEXW),
		style = windows.CS_HREDRAW | windows.CS_VREDRAW,
		lpfnWndProc = viewer_canvas_proc,
		hInstance = hinstance,
		hCursor = windows.LoadCursorA(nil, windows.IDC_ARROW),
		lpszClassName = canvas_name,
	}
	if windows.RegisterClassExW(&canvas_class) == 0 {
		_ = windows.UnregisterClassW(parent_name, hinstance)
		viewer_ui_destroy(nil, hinstance)
		return nil, nil, false
	}

	window_title_storage: [128]u16
	window_title := windows.utf8_to_wstring_buf(window_title_storage[:], "Pharos · Graph Studio | Odin Pass 3")
	parent = windows.CreateWindowExW(
		0,
		parent_name,
		window_title,
		windows.WS_OVERLAPPEDWINDOW | windows.WS_CLIPCHILDREN,
		windows.CW_USEDEFAULT,
		windows.CW_USEDEFAULT,
		1440,
		940,
		nil,
		nil,
		hinstance,
		nil,
	)
	if parent == nil {
		_ = windows.UnregisterClassW(canvas_name, hinstance)
		_ = windows.UnregisterClassW(parent_name, hinstance)
		viewer_ui_destroy(nil, hinstance)
		return nil, nil, false
	}
	dark_titlebar := windows.BOOL(true)
	caption_color := windows.RGB(15, 22, 25)
	caption_text := windows.RGB(226, 236, 233)
	frame_color := windows.RGB(34, 48, 51)
	corner_preference := i32(3)
	_ = DwmSetWindowAttribute(parent, 20, &dark_titlebar, windows.DWORD(size_of(dark_titlebar)))
	_ = DwmSetWindowAttribute(parent, 35, &caption_color, windows.DWORD(size_of(caption_color)))
	_ = DwmSetWindowAttribute(parent, 36, &caption_text, windows.DWORD(size_of(caption_text)))
	_ = DwmSetWindowAttribute(parent, 34, &frame_color, windows.DWORD(size_of(frame_color)))
	_ = DwmSetWindowAttribute(parent, 33, &corner_preference, windows.DWORD(size_of(corner_preference)))
	viewer_state.parent = parent
	canvas_name_storage: [64]u16
	canvas_window_name := windows.utf8_to_wstring_buf(canvas_name_storage[:], "Pharos WGPU canvas")
	canvas = windows.CreateWindowExW(
		0,
		canvas_name,
		canvas_window_name,
		windows.WS_CHILD | windows.WS_VISIBLE | windows.WS_CLIPSIBLINGS,
		SIDEBAR_WIDTH,
		CANVAS_TOP,
		1024,
		700,
		parent,
		nil,
		hinstance,
		nil,
	)
	if canvas == nil {
		_ = windows.DestroyWindow(parent)
		viewer_state.parent = nil
		_ = windows.UnregisterClassW(canvas_name, hinstance)
		_ = windows.UnregisterClassW(parent_name, hinstance)
		viewer_ui_destroy(nil, hinstance)
		return nil, nil, false
	}
	viewer_state.canvas = canvas
	viewer_state.show_edges = true
	viewer_state.zoom = 1
	resize_canvas(parent, canvas)
	_ = windows.ShowWindow(parent, windows.SW_RESTORE)
	_ = windows.SetForegroundWindow(parent)
	_ = windows.UpdateWindow(parent)
	return parent, canvas, true
}

viewer_ui_destroy :: proc(parent: windows.HWND, hinstance: windows.HINSTANCE) {
	if parent != nil && windows.IsWindow(parent) do _ = windows.DestroyWindow(parent)
	_ = windows.UnregisterClassW(viewer_parent_class_name, hinstance)
	_ = windows.UnregisterClassW(viewer_canvas_class_name, hinstance)
	delete_ui_font(&viewer_font_brand)
	delete_ui_font(&viewer_font_title)
	delete_ui_font(&viewer_font_body)
	delete_ui_font(&viewer_font_label)
	delete_ui_font(&viewer_font_mono)
	viewer_state.parent = nil
	viewer_state.canvas = nil
	viewer_parent_class_name = nil
	viewer_canvas_class_name = nil
}

viewer_ui_refresh :: proc "contextless" () {
	if viewer_state.parent != nil do _ = windows.InvalidateRect(viewer_state.parent, nil, false)
}

viewer_parent_proc :: proc "system" (hwnd: windows.HWND, message: windows.UINT, wparam: windows.WPARAM, lparam: windows.LPARAM) -> windows.LRESULT {
	switch message {
	case windows.WM_ERASEBKGND:
		return 1
	case windows.WM_SIZE:
		resize_canvas(hwnd, viewer_state.canvas)
		_ = windows.InvalidateRect(hwnd, nil, false)
		return 0
	case windows.WM_PAINT:
		paint: windows.PAINTSTRUCT
		hdc := windows.BeginPaint(hwnd, &paint)
		client: windows.RECT
		_ = windows.GetClientRect(hwnd, &client)
		draw_shell(hdc, client.right-client.left, client.bottom-client.top)
		_ = windows.EndPaint(hwnd, &paint)
		return 0
	case windows.WM_LBUTTONUP:
		x := i32(cast(i16)(cast(u64)lparam & 0xFFFF))
		y := i32(cast(i16)((cast(u64)lparam >> 16) & 0xFFFF))
		if x < SIDEBAR_WIDTH {
			if y >= 452 && y <= 498 {
				viewer_state.center = viewer_state.initial_center
				viewer_state.zoom = 1
				viewer_ui_refresh()
			} else if y >= 574 && y <= 620 {
				viewer_state.show_edges = !viewer_state.show_edges
				viewer_ui_refresh()
			} else if y >= 674 && y <= 714 {
				if x < 112 {
					viewer_state.requested_pool = .Compact_48MiB
				} else if x < 204 {
					viewer_state.requested_pool = .Standard_96MiB
				} else {
					viewer_state.requested_pool = .Ultra_192MiB
				}
				viewer_state.pending_pool = true
			}
		}
		return 0
	case windows.WM_CLOSE:
		_ = windows.DestroyWindow(hwnd)
		return 0
	case windows.WM_DESTROY:
		windows.PostQuitMessage(0)
		return 0
	}
	return windows.DefWindowProcW(hwnd, message, wparam, lparam)
}

viewer_canvas_proc :: proc "system" (hwnd: windows.HWND, message: windows.UINT, wparam: windows.WPARAM, lparam: windows.LPARAM) -> windows.LRESULT {
	switch message {
	case windows.WM_LBUTTONDOWN:
		viewer_state.dragging = true
		viewer_state.last_x = mouse_x(lparam)
		viewer_state.last_y = mouse_y(lparam)
		_ = windows.SetCapture(hwnd)
		return 0
	case windows.WM_LBUTTONUP:
		viewer_state.dragging = false
		_ = windows.ReleaseCapture()
		return 0
	case windows.WM_CAPTURECHANGED:
		viewer_state.dragging = false
		return 0
	case windows.WM_MOUSEMOVE:
		if viewer_state.dragging {
			x, y := mouse_x(lparam), mouse_y(lparam)
			dx, dy := x-viewer_state.last_x, y-viewer_state.last_y
			viewer_state.center[0] -= f32(dx) * viewer_state.world_per_pixel
			viewer_state.center[1] += f32(dy) * viewer_state.world_per_pixel
			viewer_state.last_x, viewer_state.last_y = x, y
		}
		return 0
	case windows.WM_MOUSEWHEEL:
		delta := cast(i16)((cast(u64)wparam >> 16) & 0xFFFF)
		if delta > 0 {
			viewer_state.zoom = min(viewer_state.zoom * 1.12, 20)
		} else if delta < 0 {
			viewer_state.zoom = max(viewer_state.zoom / 1.12, 0.05)
		}
		viewer_ui_refresh()
		return 0
	case windows.WM_ERASEBKGND:
		return 1
	case windows.WM_CLOSE:
		return 0
	}
	return windows.DefWindowProcW(hwnd, message, wparam, lparam)
}

resize_canvas :: proc "contextless" (parent, canvas: windows.HWND) {
	if parent == nil || canvas == nil do return
	client: windows.RECT
	if !windows.GetClientRect(parent, &client) do return
	w := max(client.right-client.left-SIDEBAR_WIDTH, 1)
	h := max(client.bottom-client.top-CANVAS_TOP-FOOTER_HEIGHT, 1)
	_ = windows.SetWindowPos(canvas, nil, SIDEBAR_WIDTH, CANVAS_TOP, w, h, windows.SWP_NOZORDER | windows.SWP_NOACTIVATE)
}

draw_shell :: proc "contextless" (hdc: windows.HDC, width, height: i32) {
	bg := windows.RGB(9, 13, 16)
	panel := windows.RGB(13, 21, 23)
	card := windows.RGB(18, 28, 31)
	line := windows.RGB(34, 48, 51)
	accent := windows.RGB(74, 222, 195)
	muted := windows.RGB(137, 158, 158)
	text := windows.RGB(226, 236, 233)
	soft := windows.RGB(181, 198, 196)
	fill_rect(hdc, 0, 0, width, height, bg)
	fill_rect(hdc, 0, 0, width, TOPBAR_HEIGHT, windows.RGB(15, 22, 25))
	fill_rect(hdc, 0, TOPBAR_HEIGHT, SIDEBAR_WIDTH, height-TOPBAR_HEIGHT-FOOTER_HEIGHT, panel)
	fill_rect(hdc, SIDEBAR_WIDTH, TOPBAR_HEIGHT, width-SIDEBAR_WIDTH, CANVAS_BAR, windows.RGB(16, 24, 26))
	fill_rect(hdc, 0, height-FOOTER_HEIGHT, width, FOOTER_HEIGHT, windows.RGB(12, 18, 20))
	draw_line(hdc, 0, TOPBAR_HEIGHT, width, TOPBAR_HEIGHT, line)
	draw_line(hdc, SIDEBAR_WIDTH-1, TOPBAR_HEIGHT, SIDEBAR_WIDTH-1, height-FOOTER_HEIGHT, line)
	draw_line(hdc, SIDEBAR_WIDTH, TOPBAR_HEIGHT+CANVAS_BAR, width, TOPBAR_HEIGHT+CANVAS_BAR, line)
	draw_line(hdc, 0, height-FOOTER_HEIGHT, width, height-FOOTER_HEIGHT, line)

	// Header branding and engine identity.
	draw_round_rect(hdc, 22, 17, 32, 32, windows.RGB(25, 74, 69), accent, 8)
	draw_line(hdc, 29, 21, 29, 45, accent)
	draw_line(hdc, 24, 33, 34, 27, accent)
	draw_text(hdc, 66, 12, 350, 22, "PHAROS  /  GRAPH STUDIO", text, viewer_font_brand, false)
	draw_text(hdc, 66, 34, 360, 20, "ORRÆNIX native spatial instrument", muted, viewer_font_body, false)
	draw_round_rect(hdc, width-203, 19, 178, 30, windows.RGB(22, 34, 36), line, 14)
	draw_dot(hdc, width-186, 31, 5, accent)
	draw_text(hdc, width-174, 20, 137, 28, "ODIN  /  PASS 3", soft, viewer_font_label, false)

	// Left instrument panel.
	draw_text(hdc, 22, 85, 270, 18, "ACTIVE SCENE", accent, viewer_font_label, false)
	draw_round_rect(hdc, 16, 111, SIDEBAR_WIDTH-32, 150, card, line, 12)
	draw_dot(hdc, 31, 130, 5, windows.RGB(93, 218, 155) if viewer_state.ready else windows.RGB(228, 178, 91))
	draw_text(hdc, 45, 119, 235, 23, "LIVE ARCHIVE", text, viewer_font_brand, false)
	draw_text(hdc, 28, 148, SIDEBAR_WIDTH-56, 22, viewer_state.archive_name, soft, viewer_font_body, true)
	draw_line(hdc, 28, 178, SIDEBAR_WIDTH-28, 178, line)
	draw_text(hdc, 28, 186, 78, 16, "NODES", muted, viewer_font_label, false)
	draw_uint(hdc, 28, 204, 82, 28, viewer_state.node_count, text, viewer_font_title)
	draw_text(hdc, 112, 186, 78, 16, "LINKS", muted, viewer_font_label, false)
	draw_uint(hdc, 112, 204, 82, 28, viewer_state.edge_count, text, viewer_font_title)
	draw_text(hdc, 204, 186, 78, 16, "BRICKS", muted, viewer_font_label, false)
	draw_uint(hdc, 204, 204, 80, 28, viewer_state.brick_count, text, viewer_font_title)
	draw_text(hdc, 28, 237, 252, 17, "Source-scoped PHXG2 scene", muted, viewer_font_body, false)

	draw_text(hdc, 22, 286, 270, 18, "RENDER ENGINE", accent, viewer_font_label, false)
	draw_round_rect(hdc, 16, 311, SIDEBAR_WIDTH-32, 102, card, line, 12)
	draw_text(hdc, 28, 321, 254, 22, "Brick_Engine_V2", text, viewer_font_brand, false)
	draw_text(hdc, 28, 349, 254, 19, "Persistent WGPU surface", soft, viewer_font_body, false)
	draw_text(hdc, 28, 377, 86, 17, "POOL TIER", muted, viewer_font_label, false)
	draw_text(hdc, 118, 374, 158, 21, pool_name(viewer_state.backend), accent, viewer_font_body, false)

	draw_text(hdc, 22, 436, 270, 18, "CAMERA", accent, viewer_font_label, false)
	draw_round_rect(hdc, 16, 460, SIDEBAR_WIDTH-32, 82, card, line, 12)
	draw_text(hdc, 28, 468, 90, 20, "ORTHOGRAPHIC", muted, viewer_font_label, false)
	draw_text(hdc, 194, 468, 90, 20, "ZOOM", muted, viewer_font_label, false)
	draw_uint(hdc, 198, 492, 52, 24, u64(viewer_state.zoom*100), text, viewer_font_brand)
	draw_text(hdc, 251, 493, 25, 24, "%", soft, viewer_font_body, false)
	draw_round_rect(hdc, 28, 492, 144, 36, windows.RGB(22, 71, 66), windows.RGB(39, 117, 104), 9)
	draw_text(hdc, 28, 492, 144, 36, "FIT SCENE", accent, viewer_font_label, false, true)

	draw_text(hdc, 22, 562, 270, 18, "DISPLAY LAYERS", accent, viewer_font_label, false)
	edge_fill := windows.RGB(22, 71, 66) if viewer_state.show_edges else card
	edge_border := windows.RGB(39, 117, 104) if viewer_state.show_edges else line
	edge_text := accent if viewer_state.show_edges else soft
	draw_round_rect(hdc, 16, 586, SIDEBAR_WIDTH-32, 42, edge_fill, edge_border, 9)
	draw_dot(hdc, 33, 607, 5, accent if viewer_state.show_edges else muted)
	draw_text(hdc, 47, 586, 160, 42, "Cross-brick edges", edge_text, viewer_font_body, false)
	draw_text(hdc, 214, 586, 70, 42, "ON" if viewer_state.show_edges else "OFF", edge_text, viewer_font_label, false)

	draw_text(hdc, 22, 648, 270, 18, "RESIDENCY BUDGET", accent, viewer_font_label, false)
	draw_pool_button(hdc, 16, 672, 91, "48 MiB", viewer_state.backend == .Compact_48MiB)
	draw_pool_button(hdc, 112, 672, 91, "96 MiB", viewer_state.backend == .Standard_96MiB)
	draw_pool_button(hdc, 208, 672, 92, "192 MiB", viewer_state.backend == .Ultra_192MiB)
	draw_text(hdc, 22, 729, 280, 18, "Drag to pan  ·  Wheel to zoom  ·  E toggles edges", muted, viewer_font_label, false)

	// Canvas chrome and live status strip.
	draw_text(hdc, SIDEBAR_WIDTH+22, TOPBAR_HEIGHT+3, 240, 34, "SPATIAL CANVAS", text, viewer_font_label, false)
	draw_text(hdc, SIDEBAR_WIDTH+188, TOPBAR_HEIGHT+3, 260, 34, "WGPU  /  FIFO PRESENT", muted, viewer_font_label, false)
	draw_text(hdc, SIDEBAR_WIDTH+22, height-FOOTER_HEIGHT+1, 220, FOOTER_HEIGHT-2, "RENDERER READY", accent, viewer_font_label, false)
	draw_text(hdc, SIDEBAR_WIDTH+210, height-FOOTER_HEIGHT+1, width-SIDEBAR_WIDTH-224, FOOTER_HEIGHT-2, adapter_label(), muted, viewer_font_body, true)
}

draw_pool_button :: proc "contextless" (hdc: windows.HDC, x, y, width: i32, label: string, active: bool) {
	fill := windows.RGB(22, 71, 66) if active else windows.RGB(18, 28, 31)
	border := windows.RGB(39, 117, 104) if active else windows.RGB(34, 48, 51)
	color := windows.RGB(74, 222, 195) if active else windows.RGB(181, 198, 196)
	draw_round_rect(hdc, x, y, width, 38, fill, border, 8)
	draw_text(hdc, x, y, width, 38, label, color, viewer_font_label, false, true)
}

draw_uint :: proc "contextless" (hdc: windows.HDC, x, y, width, height: i32, value: u64, color: windows.COLORREF, font: windows.HFONT) {
	buffer: [32]byte
	end := len(buffer)
	start := end
	n := value
	for {
		start -= 1
		buffer[start] = byte('0' + n % 10)
		n /= 10
		if n == 0 do break
	}
	text := string(buffer[start:end])
	draw_text(hdc, x, y, width, height, text, color, font, false)
}

draw_text :: proc "contextless" (hdc: windows.HDC, x, y, width, height: i32, value: string, color: windows.COLORREF, font: windows.HFONT, ellipsis: bool, centered := false) {
	storage: [512]u16
	_ = utf8_to_utf16(storage[:], value)
	old_font := windows.SelectObject(hdc, cast(windows.HGDIOBJ)font)
	old_color := windows.SetTextColor(hdc, color)
	old_mode := windows.SetBkMode(hdc, .TRANSPARENT)
	rect := windows.RECT{left=x, top=y, right=x+width, bottom=y+height}
	flags := windows.DrawTextFormat.DT_VCENTER | windows.DrawTextFormat.DT_SINGLELINE | windows.DrawTextFormat.DT_NOPREFIX
	flags |= windows.DrawTextFormat.DT_CENTER if centered else windows.DrawTextFormat.DT_LEFT
	if ellipsis do flags |= windows.DrawTextFormat.DT_END_ELLIPSIS
	_ = windows.DrawTextW(hdc, cast(windows.LPCWSTR)raw_data(storage[:]), -1, &rect, flags)
	_ = windows.SetBkMode(hdc, cast(windows.BKMODE)old_mode)
	_ = windows.SetTextColor(hdc, old_color)
	_ = windows.SelectObject(hdc, old_font)
}

draw_round_rect :: proc "contextless" (hdc: windows.HDC, x, y, width, height: i32, fill, border: windows.COLORREF, radius: i32) {
	brush := windows.CreateSolidBrush(fill)
	pen := windows.CreatePen(windows.PS_SOLID, 1, border)
	old_brush := windows.SelectObject(hdc, cast(windows.HGDIOBJ)brush)
	old_pen := windows.SelectObject(hdc, cast(windows.HGDIOBJ)pen)
	_ = windows.RoundRect(hdc, x, y, x+width, y+height, radius, radius)
	_ = windows.SelectObject(hdc, old_pen)
	_ = windows.SelectObject(hdc, old_brush)
	_ = windows.DeleteObject(cast(windows.HGDIOBJ)pen)
	_ = windows.DeleteObject(cast(windows.HGDIOBJ)brush)
}

fill_rect :: proc "contextless" (hdc: windows.HDC, x, y, width, height: i32, color: windows.COLORREF) {
	brush := windows.CreateSolidBrush(color)
	rect := windows.RECT{left=x, top=y, right=x+width, bottom=y+height}
	_ = windows.FillRect(hdc, &rect, brush)
	_ = windows.DeleteObject(cast(windows.HGDIOBJ)brush)
}

draw_line :: proc "contextless" (hdc: windows.HDC, x1, y1, x2, y2: i32, color: windows.COLORREF) {
	pen := windows.CreatePen(windows.PS_SOLID, 1, color)
	old_pen := windows.SelectObject(hdc, cast(windows.HGDIOBJ)pen)
	_ = windows.MoveToEx(hdc, x1, y1, nil)
	_ = windows.LineTo(hdc, x2, y2)
	_ = windows.SelectObject(hdc, old_pen)
	_ = windows.DeleteObject(cast(windows.HGDIOBJ)pen)
}

draw_dot :: proc "contextless" (hdc: windows.HDC, x, y, radius: i32, color: windows.COLORREF) {
	brush := windows.CreateSolidBrush(color)
	old_brush := windows.SelectObject(hdc, cast(windows.HGDIOBJ)brush)
	old_pen := windows.SelectObject(hdc, windows.GetStockObject(windows.NULL_PEN))
	_ = windows.Ellipse(hdc, x-radius, y-radius, x+radius, y+radius)
	_ = windows.SelectObject(hdc, old_pen)
	_ = windows.SelectObject(hdc, old_brush)
	_ = windows.DeleteObject(cast(windows.HGDIOBJ)brush)
}

create_ui_font :: proc(height, weight: i32, face := "Segoe UI") -> windows.HFONT {
	face_storage: [64]u16
	face_wide := windows.utf8_to_wstring_buf(face_storage[:], face)
	return windows.CreateFontW(-height, 0, 0, 0, weight, 0, 0, 0, windows.DEFAULT_CHARSET, windows.OUT_DEFAULT_PRECIS, windows.CLIP_DEFAULT_PRECIS, windows.CLEARTYPE_QUALITY, windows.DEFAULT_PITCH | windows.FF_DONTCARE, face_wide)
}

delete_ui_font :: proc(font: ^windows.HFONT) {
	if font^ != nil do _ = windows.DeleteObject(cast(windows.HGDIOBJ)font^)
	font^ = nil
}

pool_name :: #force_inline proc "contextless" (tier: gr.Vram_Pool_Tier) -> string {
	switch tier {
	case .Compact_48MiB:  return "COMPACT  /  48 MiB"
	case .Standard_96MiB: return "STANDARD  /  96 MiB"
	case .Ultra_192MiB:   return "ULTRA  /  192 MiB"
	}
	return "UNKNOWN"
}

adapter_label :: proc "contextless" () -> string {
	if viewer_state.adapter_name_len <= 0 do return "Awaiting adapter"
	return string(viewer_state.adapter_name[:viewer_state.adapter_name_len])
}

utf8_to_utf16 :: proc "contextless" (dst: []u16, src: string) -> int {
	if len(dst) == 0 do return 0
	out, i := 0, 0
	for i < len(src) && out+1 < len(dst) {
		b0 := u32(src[i])
		cp: u32
		width: int
		if b0 < 0x80 {
			cp, width = b0, 1
		} else if b0 < 0xE0 && i+1 < len(src) {
			cp = ((b0 & 0x1F) << 6) | (u32(src[i+1]) & 0x3F)
			width = 2
		} else if b0 < 0xF0 && i+2 < len(src) {
			cp = ((b0 & 0x0F) << 12) | ((u32(src[i+1]) & 0x3F) << 6) | (u32(src[i+2]) & 0x3F)
			width = 3
		} else if i+3 < len(src) {
			cp = ((b0 & 0x07) << 18) | ((u32(src[i+1]) & 0x3F) << 12) | ((u32(src[i+2]) & 0x3F) << 6) | (u32(src[i+3]) & 0x3F)
			width = 4
		} else {
			cp, width = 0xFFFD, 1
		}
		if cp <= 0xFFFF {
			dst[out] = u16(cp)
			out += 1
		} else {
			if out+2 >= len(dst) do break
			cp -= 0x10000
			dst[out] = u16(0xD800 + (cp >> 10))
			dst[out+1] = u16(0xDC00 + (cp & 0x3FF))
			out += 2
		}
		i += width
	}
	dst[out] = 0
	return out
}

mouse_x :: #force_inline proc "contextless" (lparam: windows.LPARAM) -> i32 {
	return i32(cast(i16)(cast(u64)lparam & 0xFFFF))
}

mouse_y :: #force_inline proc "contextless" (lparam: windows.LPARAM) -> i32 {
	return i32(cast(i16)((cast(u64)lparam >> 16) & 0xFFFF))
}

// SeekerType: a native Markdown note editor in Odin. Win32 window, Direct2D/DirectWrite
// rendering, a headless block-document core, and the Phoenix extensions (selection
// toolbar, entity tags, semantic paint, narration, agent ops) rebuilt as one system.
package main

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import win "core:sys/windows"
import core "../core"
import gx "../gfx"
import be "../backend"

Status :: struct {
	buf:     [160]u8,
	len:     int,
	expires: u32,
	error:   bool,
}

App :: struct {
	hwnd:          win.HWND,
	gfx:           gx.Gfx,
	view:          View,
	ed:            core.Editor,
	ws:            core.Workspace,
	lease:         core.Document_Lease,
	note:          int,
	paint_scratch: [dynamic]core.Paint_Span,
	proj:          core.Projection_Cursor,
	stats:         Note_Stats,
	paint_gen:     u64,
	reg_gen_seen:  u64,
	focused:       bool,
	caret_on:      bool,
	scroll_hot:    bool,
	sidebar_open:  bool,
	drawer_open:   bool,
	mouse_x:       f32,
	mouse_y:       f32,
	drag:          Drag,
	click_count:   int,
	last_click:    u32,
	last_click_x:  f32,
	last_click_y:  f32,
	toolbar:       Toolbar,
	zones:         [1024]Zone,
	zone_count:    int,
	hover_zone:    Zone_Id,
	status:        Status,
	tts:           Tts,
	vulkan:        Vulkan_Worker,
	hall:          Hall,
	side:          Side,
	voice:         Voice_Status,
	save:          Save_State,
	layout:        Layout_State,
	rd:            Reader_UI,
	kammi:         Kammi,
	library:       Library,
	tiles:         ^Tiles, // nil until the view is opened
	pulse:         Footer_Pulse,
	last_edit:     u32,
	sel_rev:       u64,
	frame_count:   u64,
	center:        Center_Layout,
	backend:       be.Backend,
	worker:        Atlas_Worker,
	models:        Model_Worker,
	mui:           Model_UI,
	graph:         Graph_Panel,
	atlas:         Atlas_UI,
	analytics:     Analytics_UI,
	atlas_dir:     string,
	shader_cull:   string,
	shader_render: string,
}

Drag :: enum u8 {
	None,
	Select,
	Scrollbar,
	Dock,
	Left,
	Right,
	List,
	Scrub,
	Tiles,
}

app: App
app_ctx: runtime.Context

TIMER_CARET :: 1
TIMER_TTS :: 2
TIMER_AUTOSAVE :: 3
TIMER_PULSE :: 4
AUTOSAVE_IDLE_MS :: 1500

set_status :: proc(a: ^App, msg: string, error := false, ms: u32 = 4000) {
	a.status.len = copy(a.status.buf[:], msg)
	a.status.expires = GetTickCount() + ms
	a.status.error = error
	invalidate(a)
}

invalidate :: proc(a: ^App) {
	win.InvalidateRect(a.hwnd, nil, false)
}

px_to_dip :: #force_inline proc(a: ^App, v: i32) -> f32 {
	return f32(v) * 96 / a.gfx.dpi
}

// ------------------------------------------------------------------ notes / leases

// Entity paint follows the editor's change log: only edited blocks are rescanned. A
// load, a registry change or another writer of the layer reprojects the whole note.
project_entities :: proc(a: ^App) {
	core.registry_project_changes(&a.ws.registry, &a.ed, &a.proj, &a.paint_scratch)
}

open_note :: proc(a: ^App, index: int) -> bool {
	if index < 0 || index >= len(a.ws.notes) do return false
	if a.hall.active && !hall_release(a) do return false
	if a.lease.valid && a.ed.dirty && !save_note(a, false) {
		set_status(a, "NOTE SWITCH BLOCKED / AUTO-SAVE FAILED", true)
		return false
	}
	tts_stop(a)
	kammi_stop(a)
	if a.lease.valid && !a.ed.dirty && !kammi_keep_draft(a) {
		set_status(a, "NOTE SWITCH BLOCKED / KEEP OR DISCARD KAMMI'S CHANGES FIRST", true)
		return false
	}
	content, lease, ok := core.workspace_acquire(&a.ws, a.ws.notes[index].rel)
	if !ok {
		set_status(a, "OPEN FAILED / FILE UNREADABLE", true)
		return false
	}
	a.lease = lease
	a.note = index
	save_state_reset(a)
	a.tts.ended = .None
	core.editor_load(&a.ed, content)
	kammi_restore_draft(a, content)
	a.view.scroll = 0
	project_entities(a)
	a.paint_gen += 1
	graph_scope_follow(a)
	tiles_uncover(a)
	invalidate(a)
	return true
}

save_note :: proc(a: ^App, announce: bool) -> bool {
	if a.hall.active do return hall_save(a, announce)
	if !a.lease.valid do return false
	md := core.editor_markdown_persisted(&a.ed, context.temp_allocator)
	switch core.workspace_save(&a.ws, &a.lease, md) {
	case .None:
		core.editor_mark_saved(&a.ed)
		save_state_reset(a)
		n := a.ws.notes[a.note]
		atlas_note_saved(a, n.rel, n.name, md)
		if !a.kammi.active do kammi_keep_draft(a)
		if announce {
			buf: [64]u8
			set_status(a, fmt.bprintf(buf[:], "SAVED / REV %d", a.lease.revision))
		}
		return true
	case .Conflict:
		a.save.block = .Conflict // the banner offers both ways out
		a.save.lease = .Changed
		set_status(a, "SAVE BLOCKED / FILE CHANGED ON DISK SINCE LEASE", true, 8000)
	case .No_Lease:
		set_status(a, "SAVE BLOCKED / NO DOCUMENT LEASE", true)
	case .Write_Failed:
		a.save.block = .Write_Failed
		a.save.failed = GetTickCount()
		set_status(a, "SAVE FAILED / WRITE ERROR", true)
	}
	return false
}

new_note :: proc(a: ^App) {
	name_buf: [32]u8
	for i in 1 ..< 1000 {
		name := i == 1 ? "Untitled" : fmt.bprintf(name_buf[:], "Untitled %d", i)
		open_rel, ready := ws_change_begin(a)
		if !ready do return
		rel, ok := core.workspace_create_note(&a.ws, name, "# " + "Untitled\n")
		ws_change_end(a, open_rel)
		if ok {
			if idx := core.workspace_find(&a.ws, rel); idx >= 0 do open_note(a, idx)
			return
		}
	}
}

// Drains editor events: the host validates requests and owns every durable effect.
drain_events :: proc(a: ^App) {
	for i := 0; i < len(a.ed.events); i += 1 {
		ev := a.ed.events[i]
		switch ev.kind {
		case .Document_Changed:
			a.last_edit = GetTickCount()
			a.side.armed_any = false // typing withdraws a pending delete
			if a.tts.active && a.tts.plan.revision != a.ed.doc.revision {
				tts_stop(a)
				a.tts.ended = .Changed
				set_status(a, "READER STOPPED / DOCUMENT CHANGED")
			}
		case .Save_Requested:
			save_note(a, true)
		case .Entity_Tag_Requested:
			surface, err := core.registry_admit_tag(&a.ws.registry, &a.ed, ev)
			switch err {
			case .None:
				core.workspace_save_meta(&a.ws)
				project_entities(a)
				atlas_registry_changed(a)
				a.paint_gen += 1
				buf: [160]u8
				set_status(a, fmt.bprintf(buf[:], "TAGGED / %s / %s", strings.to_upper(core.entity_kind_name(ev.entity_kind), context.temp_allocator), surface))
			case .Stale_Revision:
				set_status(a, "TAG BLOCKED / SELECTION IS STALE", true)
			case .Range_Invalid:
				set_status(a, "TAG BLOCKED / RANGE DOES NOT MAP", true)
			}
		case .Read_Selection_Requested:
			tts_start(a, true)
		}
	}
	clear(&a.ed.events)
}

after_edit :: proc(a: ^App) {
	drain_events(a)
	if a.ed.highlights.stale do project_entities(a)
	ensure_caret_visible(a)
	a.caret_on = true
	win.SetTimer(a.hwnd, TIMER_CARET, 530, nil)
	invalidate(a)
}

// ------------------------------------------------------------------ frame

layout_frame :: proc(a: ^App) {
	g := &a.gfx
	s := &a.layout
	s.side_w, s.drawer_w = core.shell_widths(g.width, RAIL_W, core.Shell_Layout{left_open = a.sidebar_open, left_w = s.left_w, right_open = a.drawer_open, right_w = s.right_w})
	left := a.sidebar_open ? s.side_w : RAIL_W
	right := s.drawer_w
	cw := max(g.width - left - right, 200)
	a.center = center_layout(a, left, cw, g.height)
	a.view.vx = left
	a.view.vy = a.center.editor_y
	a.view.vw = cw
	a.view.vh = max(a.center.editor_h, 50)
	view_layout(a)
}

paint :: proc(a: ^App) {
	g := &a.gfx
	if g.rt == nil do return
	a.frame_count += 1
	a.zone_count = 0
	layout_frame(a)
	gx.gfx_begin(g, CANVAS)
	if a.atlas.dock != .Full do view_paint(a)
	if a.atlas.dock != .Closed do paint_dock(a, a.center)
	else do graph_place(a, false, 0, 0, 0, 0)
	paint_banner(a, a.center)
	paint_reader_bar(a, a.center)
	paint_footer(a, a.center)
	paint_sidebar(a)
	paint_header(a)
	if a.drawer_open do paint_drawer(a)
	if a.atlas.dock != .Full do paint_agent_strip(a)
	if a.atlas.dock != .Full do paint_toolbar(a)
	paint_registry_editor(a)
	paint_grips(a)
	gx.gfx_end(g)
	tiles_beat(a)
}

// ------------------------------------------------------------------ window

wndproc :: proc "system" (hwnd: win.HWND, msg: win.UINT, wparam: win.WPARAM, lparam: win.LPARAM) -> win.LRESULT {
	context = app_ctx
	a := &app
	switch msg {
	case win.WM_PAINT:
		ps: win.PAINTSTRUCT
		win.BeginPaint(hwnd, &ps)
		paint(a)
		win.EndPaint(hwnd, &ps)
		free_all(context.temp_allocator)
		return 0
	case win.WM_ERASEBKGND:
		return 1
	case win.WM_SIZE:
		gx.gfx_resize(&a.gfx, i32(win.LOWORD(lparam)), i32(win.HIWORD(lparam)))
		invalidate(a)
		return 0
	case win.WM_DPICHANGED:
		gx.gfx_set_dpi(&a.gfx, f32(win.HIWORD(wparam)))
		r := (^win.RECT)(rawptr(uintptr(lparam)))
		win.SetWindowPos(hwnd, nil, r.left, r.top, r.right - r.left, r.bottom - r.top, win.SWP_NOZORDER | win.SWP_NOACTIVATE)
		return 0
	case win.WM_SETFOCUS:
		a.focused = true
		a.caret_on = true
		invalidate(a)
		return 0
	case win.WM_KILLFOCUS:
		a.focused = false
		invalidate(a)
		return 0
	case WM_APP_ATLAS_DONE:
		atlas_worker_poll(a)
		free_all(context.temp_allocator)
		return 0
	case WM_APP_MODELS_DONE:
		model_worker_poll(a)
		free_all(context.temp_allocator)
		return 0
	case WM_APP_VULKAN_DONE:
		if (a.tts.active && a.tts.breeze) || a.tts.sampling do tts_poll(a)
		else do _ = vulkan_worker_poll(a)
		invalidate(a)
		free_all(context.temp_allocator)
		return 0
	case WM_APP_LIBRARY:
		library_tick(a)
		invalidate(a)
		free_all(context.temp_allocator)
		return 0
	case WM_APP_TILES:
		tiles_planned(a)
		invalidate(a)
		return 0
	case WM_APP_KAMMI:
		if a.kammi.active do kammi_tick(a)
		invalidate(a)
		free_all(context.temp_allocator)
		return 0
	case win.WM_TIMER:
		switch wparam {
		case TIMER_TILES:
			tiles_timer(a)
		case TIMER_KAMMI:
			kammi_tick(a)
		case TIMER_CARET:
			a.caret_on = !a.caret_on
			invalidate(a)
		case TIMER_TTS:
			tts_poll(a)
		case TIMER_PULSE:
			if GetTickCount() - a.pulse.start >= PULSE_MS {
				a.pulse.on = false
				win.KillTimer(hwnd, TIMER_PULSE)
			}
			invalidate(a)
		case TIMER_AUTOSAVE:
			lease_poll(a)
			layout_save(a)
			atlas_worker_poll(a)
			if a.status.len > 0 && GetTickCount() > a.status.expires {
				a.status.len = 0
				invalidate(a)
			}
			if a.ed.dirty && a.lease.valid && GetTickCount() - a.last_edit > AUTOSAVE_IDLE_MS && a.drag == .None && save_may_retry(a) {
				save_note(a, false)
				invalidate(a)
			}
			agent_inbox_poll(a)
			kammi_outside_poll(a)
			if !a.atlas.worker_busy && a.atlas.ready && a.drag == .None && GetTickCount() - a.last_edit > COMPACT_IDLE_MS && be.backend_should_compact(&a.backend) {
				atlas_compact_async(a)
			}
		}
		free_all(context.temp_allocator)
		return 0
	case win.WM_CHAR:
		on_char(a, rune(wparam))
		free_all(context.temp_allocator)
		return 0
	case win.WM_KEYDOWN, win.WM_SYSKEYDOWN:
		if a.atlas.focus == .Editor do a.kammi.hands = GetTickCount()
		if on_key(a, u32(wparam)) {
			free_all(context.temp_allocator)
			return 0
		}
	case win.WM_LBUTTONDOWN, win.WM_LBUTTONDBLCLK:
		win.SetFocus(hwnd)
		on_mouse_down(a, px_to_dip(a, i32(win.GET_X_LPARAM(lparam))), px_to_dip(a, i32(win.GET_Y_LPARAM(lparam))), wparam)
		free_all(context.temp_allocator)
		return 0
	case win.WM_MOUSEMOVE:
		on_mouse_move(a, px_to_dip(a, i32(win.GET_X_LPARAM(lparam))), px_to_dip(a, i32(win.GET_Y_LPARAM(lparam))))
		return 0
	case win.WM_LBUTTONUP:
		on_mouse_up(a)
		return 0
	case win.WM_MOVE, win.WM_WINDOWPOSCHANGED:
		// the label overlay is a screen-space popup: move it with the window now, not on the next paint
		if a.graph.visible {
			g := &a.graph
			graph_place(a, true, g.x, g.y, g.w, g.h)
			invalidate(a)
		}
	case win.WM_MOUSEWHEEL:
		a.kammi.hands = GetTickCount()
		delta := f32(i16(win.HIWORD(wparam)))
		pt := win.POINT{win.GET_X_LPARAM(lparam), win.GET_Y_LPARAM(lparam)}
		win.ScreenToClient(hwnd, &pt)
		if side_wheel(a, px_to_dip(a, pt.x), px_to_dip(a, pt.y), delta) do return 0
		if atlas_wheel(a, px_to_dip(a, pt.x), px_to_dip(a, pt.y), delta) do return 0
		if a.atlas.dock == .Full do return 0
		a.view.scroll = clamp(a.view.scroll - delta / 120 * 72, 0, max(a.view.content_h - a.view.vh, 0))
		invalidate(a)
		return 0
	case win.WM_SETCURSOR:
		if win.LOWORD(lparam) == 1 {
			set_cursor(a)
			return 1
		}
	case win.WM_CLOSE:
		kammi_stop(a)
		if !kammi_keep_draft(a) {
			r := win.MessageBoxW(hwnd, win.L("This note has agent blocks you have not adopted. They could not be set aside and will be dropped. Close anyway?"), win.L("SeekerType"), win.MB_YESNO | win.MB_ICONWARNING)
			if r != win.IDYES do return 0
		}
		if a.ed.dirty && a.lease.valid && !save_note(a, false) {
			r := win.MessageBoxW(hwnd, win.L("SeekerType could not save this note. Close anyway and lose the changes?"), win.L("SeekerType"), win.MB_YESNO | win.MB_ICONWARNING)
			if r != win.IDYES do return 0
		}
		layout_save(a)
		win.DestroyWindow(hwnd)
		return 0
	case win.WM_DESTROY:
		win.PostQuitMessage(0)
		return 0
	}
	return win.DefWindowProcW(hwnd, msg, wparam, lparam)
}

set_cursor :: proc(a: ^App) {
	v := &a.view
	in_editor := a.mouse_x >= v.vx && a.mouse_x < v.vx + v.vw - 14 && a.mouse_y >= v.vy
	z := zone_at(a, a.mouse_x, a.mouse_y)
	#partial switch z.id {
	case .Grip_Left, .Grip_Right, .Grip_List:
		win.SetCursor(win.LoadCursorA(nil, win.IDC_SIZEWE))
		return
	case .Dock_Split:
		win.SetCursor(win.LoadCursorA(nil, win.IDC_SIZENS))
		return
	}
	if z.id != .None || !in_editor {
		win.SetCursor(win.LoadCursorA(nil, win.IDC_ARROW))
	} else {
		win.SetCursor(win.LoadCursorA(nil, win.IDC_IBEAM))
	}
}

default_workspace :: proc() -> string {
	if v, ok := os.lookup_env("SEEKERTYPE_WORKSPACE", context.temp_allocator); ok && len(v) > 0 do return v
	if home, ok := os.lookup_env("USERPROFILE", context.temp_allocator); ok {
		return strings.concatenate({home, "\\Documents\\SeekerType"}, context.temp_allocator)
	}
	return "C:\\SeekerType"
}

WELCOME :: `# Welcome to SeekerType

SeekerType is a native note editor written in **Odin**: Win32, Direct2D and DirectWrite, with a block document core that keeps your notes as plain Markdown.

## Writing

Type Markdown shortcuts at the start of a line: ` + "`# `" + ` for headings, ` + "`- `" + ` for lists, ` + "`1. `" + ` for numbered lists, ` + "`[ ] `" + ` for tasks and ` + "`> `" + ` for quotes. Type three backticks and press Enter for a code block.

- **Ctrl+B**, *Ctrl+I*, <u>Ctrl+U</u> and ` + "`Ctrl+E`" + ` style the selection
- **Ctrl+Z** / **Ctrl+Y** undo and redo
- **Tab** / **Shift+Tab** indent list items
- **Ctrl+S** saves; notes also save after a short pause

## Tagging

Select a name, choose **Tag** in the toolbar and pick a kind. Every mention of it in your notes lights up. Open **KAMMI** to see the tagged entities and switch the highlight mode.

> [!TIP]
> Press **Listen** to have the note read aloud. The sentence being spoken is highlighted as it goes.

- [ ] Write the first chapter
- [x] Install SeekerType
`

main :: proc() {
	app_ctx = context
	a := &app
	win.SetProcessDpiAwarenessContext(win.DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2)
	win.CoInitializeEx(nil, .APARTMENTTHREADED)

	root := default_workspace()
	open_rel := ""
	bench_out := ""
	bench_blocks := 2000
	atlas_bench_out := ""
	atlas_notes := 50
	atlas_paras := 40
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--workspace" && i + 1 < len(os.args) {
			root = os.args[i + 1]
			i += 1
		} else if os.args[i] == "--open" && i + 1 < len(os.args) {
			open_rel = os.args[i + 1]
			i += 1
		} else if os.args[i] == "--bench" && i + 1 < len(os.args) {
			bench_out = os.args[i + 1]
			i += 1
		} else if os.args[i] == "--atlas-bench" && i + 1 < len(os.args) {
			atlas_bench_out = os.args[i + 1]
			i += 1
		} else if os.args[i] == "--atlas-notes" && i + 1 < len(os.args) {
			if n, ok := strconv.parse_int(os.args[i + 1]); ok do atlas_notes = max(n, 1)
			i += 1
		} else if os.args[i] == "--atlas-paras" && i + 1 < len(os.args) {
			if n, ok := strconv.parse_int(os.args[i + 1]); ok do atlas_paras = max(n, 1)
			i += 1
		} else if os.args[i] == "--no-models" {
			a.mui.disabled = true
		} else if os.args[i] == "--hall-owner-writes" {
			a.hall.force_writes = true
		} else if os.args[i] == "--sapi" {
			a.tts.force_sapi = true
		} else if os.args[i] == "--bench-blocks" && i + 1 < len(os.args) {
			if n, ok := strconv.parse_int(os.args[i + 1]); ok do bench_blocks = max(n, 10)
			i += 1
		}
	}
	if !core.workspace_open(&a.ws, root) {
		fmt.eprintln("seekertype: cannot open workspace", root)
		os.exit(1)
	}
	if len(a.ws.notes) == 0 do core.workspace_create_note(&a.ws, "Welcome", WELCOME)
	core.editor_init(&a.ed)
	a.paint_scratch = make([dynamic]core.Paint_Span, 0, 256)
	tts_init(a)
	hall_init(a)
	side_load_trash(a) // Undo reaches deletes from earlier sessions
	atlas_init(a)
	analytics_init(a)
	model_worker_init(a)
	vulkan_worker_init(a)
	kammi_init(a)

	hinst := win.HINSTANCE(win.GetModuleHandleW(nil))
	class_name := win.L("SeekerTypeWindow")
	wc := win.WNDCLASSEXW{
		cbSize        = size_of(win.WNDCLASSEXW),
		style         = win.CS_HREDRAW | win.CS_VREDRAW | win.CS_DBLCLKS,
		lpfnWndProc   = wndproc,
		hInstance     = hinst,
		hCursor       = win.LoadCursorA(nil, win.IDC_ARROW),
		lpszClassName = wstr(class_name),
		hIcon         = win.LoadIconA(nil, win.IDI_APPLICATION),
	}
	win.RegisterClassExW(&wc)
	hwnd := win.CreateWindowExW(0, wstr(class_name), wstr(win.L("SeekerType")), win.WS_OVERLAPPEDWINDOW | win.WS_CLIPCHILDREN,
		win.CW_USEDEFAULT, win.CW_USEDEFAULT, 1280, 860, nil, nil, hinst, nil)
	if hwnd == nil {
		fmt.eprintln("seekertype: CreateWindowExW failed")
		os.exit(1)
	}
	a.hwnd = hwnd
	dark: win.BOOL = true
	win.DwmSetWindowAttribute(hwnd, 20, &dark, size_of(dark))
	caption: u32 = 0x001d1c1a
	win.DwmSetWindowAttribute(hwnd, 35, &caption, size_of(caption))
	a.gfx.immediate = bench_out != ""
	if !gx.gfx_init(&a.gfx, hwnd, FONT_SPECS) {
		fmt.eprintln("seekertype: Direct2D/DirectWrite initialisation failed")
		os.exit(1)
	}
	// size the window for the monitor DPI
	scale := a.gfx.dpi / 96
	win.SetWindowPos(hwnd, nil, 0, 0, i32(1440 * scale), i32(920 * scale), win.SWP_NOMOVE | win.SWP_NOZORDER)
	graph_create_windows(a, hinst)
	layout_open(a, bench_out == "" && atlas_bench_out == "")
	if a.layout.ready {
		a.tts.book = core.workspace_load_reader(&a.ws)
		if a.tts.book.windows do a.tts.force_sapi = true
		kammi_open(a)
	}

	start := 0
	if open_rel != "" {
		if idx := core.workspace_find(&a.ws, open_rel); idx >= 0 do start = idx
	} else if idx := core.workspace_find(&a.ws, "Welcome.md"); idx >= 0 {
		start = idx
	}
	open_note(a, start)
	core.editor_set_selection(&a.ed, core.Selection{{0, 0}, {0, 0}})
	if atlas_bench_out == "" && bench_out == "" {
		atlas_load(a)
		model_warm_async(a) // R08 warms on demand; here the crystals load beside the first ingest
	}

	if atlas_bench_out != "" {
		a.graph.uncapped = true
		win.ShowWindow(hwnd, win.SW_SHOWDEFAULT)
		win.UpdateWindow(hwnd)
		ok := run_atlas_bench(a, atlas_bench_out, atlas_notes, atlas_paras)
		vulkan_worker_stop(a)
		model_worker_stop(a)
		atlas_destroy(a)
		analytics_destroy(a)
		tts_destroy(a)
		win.DestroyWindow(hwnd)
		os.exit(ok ? 0 : 2)
	}
	if bench_out != "" {
		a.atlas.dock = .Closed // the editor bench measures the editor alone, as in a001/a002
		win.ShowWindow(hwnd, win.SW_SHOWDEFAULT)
		ok := run_bench(a, bench_out, bench_blocks)
		tts_destroy(a)
		view_destroy(&a.view)
		gx.gfx_destroy(&a.gfx)
		core.editor_destroy(&a.ed)
		core.workspace_close(&a.ws)
		delete(a.paint_scratch)
		delete(a.stats.blocks)
		win.DestroyWindow(hwnd)
		os.exit(ok ? 0 : 2)
	}
	win.SetTimer(hwnd, TIMER_CARET, 530, nil)
	win.SetTimer(hwnd, TIMER_AUTOSAVE, 500, nil)
	win.ShowWindow(hwnd, win.SW_SHOWDEFAULT)
	win.UpdateWindow(hwnd)

	msg: win.MSG
	for win.GetMessageW(&msg, nil, 0, 0) > 0 {
		win.TranslateMessage(&msg)
		win.DispatchMessageW(&msg)
	}

	kammi_destroy(a)
	library_destroy(a)
	tiles_destroy(a)
	tts_destroy(a)
	vulkan_worker_stop(a)
	model_worker_stop(a)
	atlas_destroy(a)
	hall_destroy(a)
	side_destroy(a)
	analytics_destroy(a)
	view_destroy(&a.view)
	gx.gfx_destroy(&a.gfx)
	core.editor_destroy(&a.ed)
	core.workspace_close(&a.ws)
	delete(a.paint_scratch)
	delete(a.stats.blocks)
	win.CoUninitialize()
}

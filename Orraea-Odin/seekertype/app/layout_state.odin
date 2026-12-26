package main

// Carries the shell's panels to and from the saved layout (core/layout.odin), and the
// dividers that resize them.

import win "core:sys/windows"
import core "../core"
import gx "../gfx"
import sc "../scene"

GRIP_W :: 6

Layout_State :: struct {
	left_w, right_w, list_w: f32, // as chosen
	side_w, drawer_w:        f32, // on screen now; 0 when closed
	list_shut:               bool,
	saved:                   core.Shell_Layout, // last written (or tried)
	ready:                   bool, // off in benches: they neither read nor write a layout
}

layout_capture :: proc(a: ^App) -> core.Shell_Layout {
	u := &a.atlas
	p := &a.graph
	l := core.Shell_Layout{
		left_open = a.sidebar_open, left_w = a.layout.left_w,
		right_open = a.drawer_open, right_w = a.layout.right_w, right_page = int(u.rail),
		props_open = !a.side.props_shut,
		dock = int(u.dock), dock_h = clamp(u.dock_h, core.DOCK_H_MIN, core.DOCK_H_MAX), dock_tab = int(u.tab),
		list_open = !a.layout.list_shut, list_w = a.layout.list_w, list_panel = int(u.side_panel),
		graph_space = int(p.space), graph_map = p.map_mode, graph_edges = p.show_edges, graph_labels = p.show_labels,
	}
	if u.tab == .Tiles do l.dock, l.dock_tab = int(a.tiles.back_dock), int(a.tiles.back_tab) // the Tiles view is not reopened
	// the Reader is not reopened, so save the right panel as it was before it
	if a.tts.bar do l.right_open = a.tts.prev_drawer
	if u.rail == .Voice {
		l.right_page = int(Rail_Tab.Inspector)
		if !a.tts.bar do l.right_open = false
	}
	return l
}

// Before anything is painted or built. `restore` off: defaults only.
layout_open :: proc(a: ^App, restore: bool) {
	l := restore ? core.workspace_load_layout(&a.ws) : core.LAYOUT_DEFAULT
	s := &a.layout
	u := &a.atlas
	s.left_w, s.right_w, s.list_w, s.list_shut = l.left_w, l.right_w, l.list_w, !l.list_open
	if restore {
		pick :: proc($E: typeid, v: int, fallback: E) -> E {return v >= 0 && v < len(E) ? E(v) : fallback}
		a.sidebar_open, a.drawer_open = l.left_open, l.right_open
		a.side.props_shut = !l.props_open
		u.rail = pick(Rail_Tab, l.right_page, Rail_Tab.Inspector)
		if u.rail == .Voice do u.rail = .Inspector
		u.dock = pick(Dock_Mode, l.dock, Dock_Mode.Split)
		u.dock_h = l.dock_h
		u.tab = pick(Dock_Tab, l.dock_tab, Dock_Tab.Graph)
		u.side_panel = pick(Side_Panel, l.list_panel, Side_Panel.Registry)
		p := &a.graph
		p.space = pick(sc.Space, l.graph_space, p.space)
		p.map_mode, p.show_edges, p.show_labels = l.graph_map, l.graph_edges, l.graph_labels
	}
	s.saved = layout_capture(a)
	s.ready = restore
}

// Writes the layout when it differs from the file. Called twice a second and on close.
layout_save :: proc(a: ^App) {
	s := &a.layout
	if !s.ready || a.drag != .None do return
	l := layout_capture(a)
	if l == s.saved do return
	s.saved = l // a refused write is tried again at the next change, not twice a second
	core.workspace_save_layout(&a.ws, l)
}

// Divider hit areas, over everything but a dialog. Painted last.
paint_grips :: proc(a: ^App) {
	if a.atlas.reg.open do return
	g := &a.gfx
	grip :: proc(a: ^App, id: Zone_Id, d: Drag, x: f32) {
		add_zone(a, id, x - GRIP_W / 2, 0, GRIP_W, a.gfx.height)
		if a.drag == d || (a.drag == .None && hovered(a, id)) do gx.fill_rect(&a.gfx, x - 1, 0, 2, a.gfx.height, ACCENT, 0.7)
	}
	if a.sidebar_open do grip(a, .Grip_Left, .Left, a.layout.side_w)
	if a.drawer_open do grip(a, .Grip_Right, .Right, g.width - a.layout.drawer_w)
}

layout_click :: proc(a: ^App, z: Zone) -> bool {
	#partial switch z.id {
	case .Grip_Left:  a.drag = .Left
	case .Grip_Right: a.drag = .Right
	case .Grip_List:  a.drag = .List
	case .Graph_List:
		a.layout.list_shut = !a.layout.list_shut
		return true
	case:
		return false
	}
	win.SetCapture(a.hwnd)
	return true
}

layout_drag :: proc(a: ^App, x: f32) {
	s := &a.layout
	W := a.gfx.width
	// stop where the page would get tighter than comfortable
	#partial switch a.drag {
	case .Left:
		s.left_w = clamp(x, core.LEFT_W_MIN, max(min(core.LEFT_W_MAX, W - s.drawer_w - core.CENTER_COMFORT), core.LEFT_W_MIN))
	case .Right:
		left := a.sidebar_open ? s.side_w : RAIL_W
		s.right_w = clamp(W - x, core.RIGHT_W_MIN, max(min(core.RIGHT_W_MAX, W - left - core.CENTER_COMFORT), core.RIGHT_W_MIN))
	case .List:
		s.list_w = clamp(x - a.center.x, core.LIST_W_MIN, max(min(core.LIST_W_MAX, a.center.w - core.GRAPH_COMFORT), core.LIST_W_MIN))
	}
	invalidate(a)
}

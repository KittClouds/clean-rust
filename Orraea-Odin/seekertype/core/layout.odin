package seeker_core

// The shell's saved layout: panel sizes, what is open, and how the graph is shown. Kept as
// a small text file beside the notes. Sizes and limits are R08's; a window too narrow for
// them shrinks the panels on screen only, so the chosen widths return with the room.

import "core:fmt"
import "core:math"
import "core:os"
import "core:strconv"
import "core:strings"

LAYOUT_NAME :: "layout.txt"
LAYOUT_HEADER :: "SEEKERTYPE-LAYOUT 1"

LEFT_W_MIN :: 240
LEFT_W_MAX :: 520
RIGHT_W_MIN :: 260
RIGHT_W_MAX :: 480
LIST_W_MIN :: 236
LIST_W_MAX :: 520
DOCK_H_MIN :: 220
DOCK_H_MAX :: 4000
CENTER_COMFORT :: 480
CENTER_HARD_MIN :: 240
GRAPH_COMFORT :: 360

Shell_Layout :: struct {
	left_open:   bool,
	left_w:      f32,
	right_open:  bool,
	right_w:     f32,
	right_page:  int,
	props_open:  bool,
	dock:        int, // 0 closed, 1 split, 2 full
	dock_h:      f32,
	dock_tab:    int,
	list_open:   bool, // the entity list beside the graph
	list_w:      f32,
	list_panel:  int, // entities or appearance
	graph_space: int,
	graph_map:   bool,
	graph_edges: bool,
	graph_labels: bool,
}

LAYOUT_DEFAULT :: Shell_Layout{
	left_w = 344, right_w = 320, props_open = true,
	dock = 1, dock_h = 400, list_open = true, list_w = 286,
	graph_edges = true, graph_labels = true,
}

// Widths on screen for the side panels (0 when closed); `rail` is what a closed left
// panel still takes.
shell_widths :: proc(window, rail: f32, l: Shell_Layout) -> (left, right: f32) {
	avail := max(window - (l.left_open ? 0 : rail), 0)
	left = l.left_open ? clamp(l.left_w, LEFT_W_MIN, LEFT_W_MAX) : 0
	right = l.right_open ? clamp(l.right_w, RIGHT_W_MIN, RIGHT_W_MAX) : 0
	sides := left + right
	center: f32 = CENTER_COMFORT
	if avail < sides + CENTER_COMFORT do center = min(clamp(avail * 0.5, CENTER_HARD_MIN, CENTER_COMFORT), avail)
	room := max(avail - center, 0)
	if sides > room && sides > 0 {
		left *= room / sides
		right *= room / sides
	}
	return
}

// Width on screen for the entity list, leaving the graph room beside it.
list_width :: proc(avail, wanted: f32) -> f32 {
	w := clamp(wanted, LIST_W_MIN, LIST_W_MAX)
	floor: f32 = GRAPH_COMFORT
	if avail < w + GRAPH_COMFORT do floor = min(clamp(avail * 0.55, CENTER_HARD_MIN, GRAPH_COMFORT), avail)
	return min(w, max(avail - floor, 0))
}

// One control in a wrapping row: `gap` is the space before it unless it starts a row.
// flow_rows fills in where it goes.
Flow_Item :: struct {
	w, gap: f32,
	x:      f32,
	row:    int,
}

// Lays controls left to right in `avail`, wrapping onto as many rows as they need, and
// returns the number of rows. A control wider than `avail` gets a row of its own.
flow_rows :: proc(items: []Flow_Item, avail: f32) -> int {
	x: f32
	row := 0
	for &it, i in items {
		gap := i == 0 ? 0 : it.gap
		if x > 0 && x + gap + it.w > avail {
			row += 1
			x, gap = 0, 0
		}
		it.x, it.row = x + gap, row
		x = it.x + it.w
	}
	return row + 1
}

// The scene changed size enough that the view fitted to it no longer shows it.
view_outgrown :: proc(fitted, now: f32) -> bool {
	return fitted <= 0 || now > fitted * 1.25 || now < fitted * 0.6
}

// A 3D view: where it looks, from how far, half the height it shows flat, and the pane's
// width over height.
View_Fit :: struct {
	target: [3]f32,
	dist:   f32,
	half_y: f32,
	aspect: f32,
}

// True when a view that nobody has moved since it was fitted is in a pane of another shape.
view_refits :: proc(fitted, now: View_Fit) -> bool {
	untouched := fitted.target == now.target && fitted.dist == now.dist && fitted.half_y == now.half_y
	return untouched && fitted.dist > 0 && abs(fitted.aspect - now.aspect) > 0.02
}

layout_serialize :: proc(l: Shell_Layout, sb: ^strings.Builder) {
	fmt.sbprintln(sb, LAYOUT_HEADER)
	fmt.sbprintfln(sb, "left %d %.0f", int(l.left_open), l.left_w)
	fmt.sbprintfln(sb, "right %d %.0f %d", int(l.right_open), l.right_w, l.right_page)
	fmt.sbprintfln(sb, "properties %d", int(l.props_open))
	fmt.sbprintfln(sb, "dock %d %.0f %d", l.dock, l.dock_h, l.dock_tab)
	fmt.sbprintfln(sb, "list %d %.0f %d", int(l.list_open), l.list_w, l.list_panel)
	fmt.sbprintfln(sb, "graph %d %d %d %d", l.graph_space, int(l.graph_map), int(l.graph_edges), int(l.graph_labels))
}

// Reads what it can: a missing, damaged or out-of-range value keeps its default.
layout_parse :: proc(text: string) -> Shell_Layout {
	l := LAYOUT_DEFAULT
	rest := text
	first, _ := strings.split_lines_iterator(&rest)
	if strings.trim_space(first) != LAYOUT_HEADER do return l
	flag :: proc(f: []string, i: int, v: ^bool) {
		if i < len(f) && (f[i] == "0" || f[i] == "1") do v^ = f[i] == "1"
	}
	size :: proc(f: []string, i: int, v: ^f32, lo, hi: f32) {
		if i >= len(f) do return
		n, ok := strconv.parse_f32(f[i])
		if ok && !math.is_nan(n) && !math.is_inf(n) do v^ = clamp(n, lo, hi)
	}
	pick :: proc(f: []string, i: int, v: ^int) {
		if i >= len(f) do return
		if n, ok := strconv.parse_int(f[i], 10); ok && n >= 0 do v^ = n // the shell checks the upper end
	}
	for line in strings.split_lines_iterator(&rest) {
		f := strings.fields(line, context.temp_allocator)
		if len(f) == 0 do continue
		switch f[0] {
		case "left":
			flag(f, 1, &l.left_open)
			size(f, 2, &l.left_w, LEFT_W_MIN, LEFT_W_MAX)
		case "right":
			flag(f, 1, &l.right_open)
			size(f, 2, &l.right_w, RIGHT_W_MIN, RIGHT_W_MAX)
			pick(f, 3, &l.right_page)
		case "properties":
			flag(f, 1, &l.props_open)
		case "dock":
			pick(f, 1, &l.dock)
			size(f, 2, &l.dock_h, DOCK_H_MIN, DOCK_H_MAX)
			pick(f, 3, &l.dock_tab)
		case "list":
			flag(f, 1, &l.list_open)
			size(f, 2, &l.list_w, LIST_W_MIN, LIST_W_MAX)
			pick(f, 3, &l.list_panel)
		case "graph":
			pick(f, 1, &l.graph_space)
			flag(f, 2, &l.graph_map)
			flag(f, 3, &l.graph_edges)
			flag(f, 4, &l.graph_labels)
		}
	}
	return l
}

workspace_load_layout :: proc(ws: ^Workspace) -> Shell_Layout {
	data, err := os.read_entire_file(meta_path(ws, LAYOUT_NAME), context.temp_allocator)
	if err != nil do return LAYOUT_DEFAULT
	return layout_parse(string(data))
}

workspace_save_layout :: proc(ws: ^Workspace, l: Shell_Layout) -> bool {
	sb := strings.builder_make(context.temp_allocator)
	layout_serialize(l, &sb)
	return write_atomic(meta_path(ws, LAYOUT_NAME), transmute([]u8)strings.to_string(sb))
}

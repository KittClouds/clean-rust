package main

// Graph controls (R08 graph_controls.rs), two groups over the canvas, each on one row when
// there is room and wrapped when there is not:
//   primary    Story atlas · Accepted · Proposed · Relations · N · scope   (telemetry right)
//   secondary  spaces · 3D/MAP · Full detail/Overview · INK/GRID · SOURCE · Edges · Labels ·
//              Fit view · Reset · Build graph
// R08 drop-downs become an inline strip under the rows: the canvas is a child window and
// would cover anything drawn over it.

import "core:fmt"
import win "core:sys/windows"
import core "../core"
import gx "../gfx"
import sc "../scene"
import be "../backend"

Graph_Strip_Kind :: enum u8 {None, Relations, Scope, Source}

GRAPH_STRIP_H :: 40
VIOLET :: 0xa991ff
VIOLET_DIM :: 0x2a2443

SCOPE_LABELS := [be.Graph_Scope]string{.Global = "GLOBAL", .Narrative = "NARRATIVE", .Note = "NOTE", .Compare = "COMPARE"}
SCOPE_ENABLED := [be.Graph_Scope]bool{.Global = true, .Narrative = false, .Note = true, .Compare = false}

GRAPH_ROW_H :: f32(30) // each further row of a group that wraps

// The controls of one toolbar group, measured before anything is drawn, so a narrow pane
// wraps them onto more rows instead of cutting off the right end.
@(private = "file")
Bar :: struct {
	items: [24]Bar_Item,
	flow:  [24]core.Flow_Item,
	n:     int,
	rows:  int,
}

@(private = "file")
Bar_Item :: struct {
	id:      Zone_Id, // .None draws `label` as the title
	label:   string,
	param:   int,
	on:      bool,
	tone:    u32,
	divider: bool, // a rule before it, unless it starts a row
}

@(private = "file")
bar_add :: proc(g: ^gx.Gfx, bar: ^Bar, id: Zone_Id, label: string, on := false, param := 0, tone: u32 = ACCENT, gap: f32 = 4, divider := false) {
	if bar.n == len(bar.items) do return
	w, _ := gx.measure_text(g, id == .None ? .UI_Bold : .UI_Small, label)
	bar.items[bar.n] = {id, label, param, on, tone, divider}
	bar.flow[bar.n] = {w = id == .None ? w : w + 18, gap = divider ? 20 : gap}
	bar.n += 1
}

@(private = "file")
bar_height :: proc(bar: ^Bar) -> f32 {
	return GRAPH_BAR_H + f32(bar.rows - 1) * GRAPH_ROW_H
}

@(private = "file")
bar_paint :: proc(a: ^App, bar: ^Bar, x, y: f32) {
	g := &a.gfx
	for it, i in bar.items[:bar.n] {
		f := bar.flow[i]
		ix, iy := x + f.x, y + f32(f.row) * GRAPH_ROW_H
		if it.divider && f.x > 0 do gx.fill_rect(g, ix - 11, iy + 11, 1, 18, BORDER)
		if it.id == .None {
			_, th := gx.measure_text(g, .UI_Bold, it.label)
			gx.draw_text(g, .UI_Bold, it.label, ix, iy + (GRAPH_BAR_H - th) / 2, TEXT)
		} else do chip(a, it.id, it.label, ix, iy + 9, 22, it.on, it.param, it.tone)
	}
}

// The part id of the note in the editor, for the NOTE scope.
current_part :: proc(a: ^App) -> u32 {
	if !a.lease.valid || a.note < 0 || a.note >= len(a.ws.notes) do return 0
	for n in a.backend.notes do if n.rel == a.ws.notes[a.note].rel do return n.part_id
	return 0
}

paint_graph_area :: proc(a: ^App, x, y, w, h: f32) -> bool {
	g := &a.gfx
	p := &a.graph
	u := &a.atlas
	b := &a.backend
	v := b.view
	cen := &b.census
	p.grid = v.canvas == .Grid
	inner := w - 24

	// ---- primary group
	top: Bar
	bar_add(g, &top, .Graph_List, "List", !a.layout.list_shut)
	bar_add(g, &top, .None, v.surface == .Atlas ? "Story atlas" : "Entity graph", gap = 10)
	for r in be.Review_Kind {
		label := r == .Accepted ? fmt.tprintf("Accepted · %d", cen.accepted) : (b.review.stale && .Proposed not_in v.reviews ? "Proposed" : fmt.tprintf("Proposed · %d", cen.proposed))
		bar_add(g, &top, .Graph_Review, label, r in v.reviews, int(r), r == .Accepted ? ACCENT : ATTENTION, r == .Accepted ? 12 : 4)
	}
	on := 0
	for f in sc.Edge_Family do if f in be.RELATION_FAMILIES && f in v.relations do on += 1
	bar_add(g, &top, .Graph_Strip, fmt.tprintf("Relations · %d", on), u.strip == .Relations, int(Graph_Strip_Kind.Relations), divider = true)
	bar_add(g, &top, .Graph_Strip, SCOPE_LABELS[v.scope], u.strip == .Scope, int(Graph_Strip_Kind.Scope))
	top.rows = core.flow_rows(top.flow[:top.n], inner)

	// ---- secondary group; its last item holds the room for Build graph
	low: Bar
	for sp in sc.Space do bar_add(g, &low, .Graph_Space, sc.SPACE_NAMES[sp], p.space == sp, int(sp), VIOLET)
	bar_add(g, &low, .Graph_Mode, "3D", !p.map_mode, 0, divider = true)
	bar_add(g, &low, .Graph_Mode, "MAP", p.map_mode, 1, gap = 2)
	detail := be.graph_view_detail(v)
	bar_add(g, &low, .Graph_Detail, detail ? "Full detail" : "Overview", detail, divider = true)
	bar_add(g, &low, .Graph_Canvas, "INK", v.canvas == .Ink, int(be.Graph_Canvas.Ink))
	bar_add(g, &low, .Graph_Canvas, "GRID", v.canvas == .Grid, int(be.Graph_Canvas.Grid), gap = 2)
	bar_add(g, &low, .Graph_Strip, "SOURCE", u.strip == .Source, int(Graph_Strip_Kind.Source), BLUE)
	bar_add(g, &low, .Graph_Edges, "Edges", p.show_edges, divider = true)
	bar_add(g, &low, .Graph_Labels, "Labels", p.show_labels)
	bar_add(g, &low, .Graph_Fit, "Fit view")
	bar_add(g, &low, .Graph_Reset, "Reset")
	build := a.mui.ner_running ? "Finding entities…" : (u.worker_busy ? "Building…" : "Build graph")
	idle := !u.worker_busy && !a.mui.ner_running
	// the widest label it can show, so the rows don't jump while it works
	room := pill_width(g, "Finding entities…")
	low.flow[low.n] = {w = room, gap = 4}
	low.rows = core.flow_rows(low.flow[:low.n + 1], inner)
	build_row := low.flow[low.n].row

	top_h, low_h := bar_height(&top), bar_height(&low)
	bar_h := top_h + low_h + (u.strip != .None ? GRAPH_STRIP_H : 0)
	gx.fill_rect(g, x, y, w, bar_h, 0x111716)
	gx.clip_push(g, x, y, w, bar_h)
	bar_paint(a, &top, x + 12, y)
	last := top.flow[top.n - 1]
	info := fmt.tprintf("%d nodes · %d edges · %.2f ms", len(b.scene.nodes), len(b.scene.edges), p.frame_ms)
	iw, ih := gx.measure_text(g, .UI_Mono, info)
	if last.x + last.w + 12 + iw < inner do gx.draw_text(g, .UI_Mono, info, x + w - 14 - iw, y + top_h - GRAPH_BAR_H + (GRAPH_BAR_H - ih) / 2, TEXT_MUTED)

	ry := y + top_h
	gx.fill_rect(g, x + 12, ry, w - 24, 1, 0x1b2422)
	bar_paint(a, &low, x + 12, ry)
	pill(a, .Graph_Build, build, x + w - 12 - pill_width(g, build), ry + f32(build_row) * GRAPH_ROW_H + 7, true, idle, 0, 26)

	// ---- strip
	if u.strip != .None {
		ry += low_h
		gx.fill_rect(g, x, ry, w, GRAPH_STRIP_H, 0x141c1a)
		gx.fill_rect(g, x, ry, w, 1, BORDER)
		paint_graph_strip(a, x, ry, w)
	}
	gx.clip_pop(g)
	gx.fill_rect(g, x, y + bar_h - 1, w, 1, BORDER)

	cy := y + bar_h
	ch := h - bar_h
	gx.fill_rect(g, x, cy, w, ch, GRAPH_BG)
	if ch < 40 || w < 80 || u.reg.open do return false
	graph_place(a, true, x, cy, w, ch)
	return true
}

@(private = "file")
paint_graph_strip :: proc(a: ^App, x, y, w: f32) {
	g := &a.gfx
	u := &a.atlas
	b := &a.backend
	v := b.view
	bx := x + 12
	switch u.strip {
	case .None:
	case .Relations:
		for f in sc.Edge_Family {
			if f not_in be.RELATION_FAMILIES do continue
			n := b.census.relations[f]
			if f == .Co_Occurrence do n += b.census.relations[.Accepted] + b.census.relations[.Proposed]
			label := fmt.tprintf("%s %d", be.RELATION_NAMES[f], n)
			cw := chip(a, .Graph_Relation, label, bx + 10, y + 9, 22, f in v.relations, int(f))
			gx.fill_circle(g, bx + 6, y + 20, 3.5, b.scene.palette.edge[f], f in v.relations ? 1 : 0.4)
			bx += cw + 16
		}
	case .Scope:
		for sp in be.Graph_Scope {
			if SCOPE_ENABLED[sp] {
				bx += chip(a, .Graph_Scope, SCOPE_LABELS[sp], bx, y + 9, 22, v.scope == sp, int(sp)) + 4
			} else {
				tw, th := gx.measure_text(g, .UI_Small, SCOPE_LABELS[sp])
				gx.stroke_round(g, bx, y + 9, tw + 18, 22, 11, 1, BORDER)
				gx.draw_text(g, .UI_Small, SCOPE_LABELS[sp], bx + 9, y + 9 + (22 - th) / 2, 0x4d5755)
				bx += tw + 22
			}
		}
		note := v.scope == .Note ? "NOTE follows the note in the editor. " : ""
		gx.draw_text(g, .UI_Small, fmt.tprintf("%sMembership masks preserve stable node identities. NARRATIVE and COMPARE are not in this build.", note), bx + 10, y + 13, TEXT_MUTED, 1, x + w - bx - 22)
	case .Source:
		st := &b.stats
		_, th := gx.measure_text(g, .UI_Small, "SCENE AUTHORITY")
		bx += gx.draw_text(g, .UI_Small, "SCENE AUTHORITY", bx, y + (GRAPH_STRIP_H - th) / 2, BLUE) + 16
		kvs := [6][2]string{
			{"AUTHORITY", u.ready ? "pharos-ingest · published" : "none yet"},
			{"GENERATION", u.ready ? fmt.tprintf("G%d", st.meta.cohort_id) : "—"},
			{"GEOMETRY", fmt.tprintf("%s · %s", sc.SPACE_NAMES[a.graph.space], a.graph.map_mode ? "map" : "3D")},
			{"REGISTRY", fmt.tprintf("rev %d · %d tagged", a.ws.registry.generation, len(a.ws.registry.entities))},
			{"COHORT", fmt.tprintf("#%d · %d revisions", st.meta.cohort_id, st.revisions)},
			{"PRODUCT", fmt.tprintf("%s · %d N / %d E", v.surface == .Atlas ? "story atlas" : "entity graph", b.census.visible_nodes, b.census.visible_edges)},
		}
		for kv in kvs {
			kw, _ := gx.measure_text(g, .UI_Small, kv[0])
			vw, _ := gx.measure_text(g, .UI_Small, kv[1])
			if bx + kw + vw + 10 > x + w - 12 do break
			gx.draw_text(g, .UI_Small, kv[0], bx, y + (GRAPH_STRIP_H - th) / 2, TEXT_MUTED)
			gx.draw_text(g, .UI_Small, kv[1], bx + kw + 6, y + (GRAPH_STRIP_H - th) / 2, TEXT)
			bx += kw + vw + 22
		}
	}
}

// Control-row clicks that are not plain renderer toggles (those stay in atlas_zone_click).
graph_controls_click :: proc(a: ^App, z: Zone) -> bool {
	u := &a.atlas
	b := &a.backend
	p := &a.graph
	v := b.view
	#partial switch z.id {
	case .Graph_Strip:
		k := Graph_Strip_Kind(z.param)
		u.strip = u.strip == k ? .None : k
	case .Graph_Scope:
		v.scope = be.Graph_Scope(z.param)
		v.scope_part = current_part(a)
		graph_view_apply(a, v, "SCOPE")
	case .Graph_Detail:
		be.graph_view_toggle_detail(&v)
		graph_view_apply(a, v, "DETAIL")
	case .Graph_Canvas:
		// the canvas is a resolve-pass choice: no scene rebuild
		b.view.canvas = be.Graph_Canvas(z.param)
		_ = be.graph_style_save(b)
		p.grid = b.view.canvas == .Grid
		if p.canvas != nil do win.InvalidateRect(p.canvas, nil, false)
	case .Graph_Reset:
		if !u.worker_busy do graph_fit(p, &b.scene, true)
		if p.canvas != nil do win.InvalidateRect(p.canvas, nil, false)
	case .Graph_Build:
		// R08 run pipeline: dynamic NER over the active note, then the native route
		if a.mui.state == .Ready && model_ner_active_async(a) {
			set_status(a, "BUILD GRAPH / NER RUNNING ON THE ACTIVE NOTE")
		} else {
			atlas_rerun(a)
			if a.hall.active do set_status(a, "NOTES ONLY, NOT HALL")
			else do set_status(a, a.mui.disabled ? "BUILD GRAPH / QUEUED / MODELS OFF" : (a.mui.state == .Failed ? fmt.tprintf("BUILD GRAPH / QUEUED / NER BLOCKED: %s", a.mui.error) : "BUILD GRAPH / QUEUED / MODELS STILL WARMING"))
		}
	case:
		return false
	}
	return true
}

// The NOTE scope follows the editor: called when a note is opened.
graph_scope_follow :: proc(a: ^App) {
	b := &a.backend
	if b.view.scope != .Note || a.atlas.worker_busy do return
	part := current_part(a)
	if part == b.view.scope_part do return
	b.view.scope_part = part
	b.view_dirty = true
	atlas_refresh_async(a)
}

package main

// Graph controls (R08 graph_controls.rs), two rows over the canvas:
//   primary    Story atlas · Accepted · Proposed · Relations · N · scope   (telemetry right)
//   secondary  spaces · 3D/MAP · Full detail/Overview · INK/GRID · SOURCE · Edges · Labels ·
//              Fit view · Reset · Build graph
// R08 drop-downs become an inline strip under the rows: the canvas is a child window and
// would cover anything drawn over it.

import "core:fmt"
import win "core:sys/windows"
import gx "../gfx"
import sc "../scene"
import be "../backend"

Graph_Strip_Kind :: enum u8 {None, Relations, Scope, Source}

GRAPH_STRIP_H :: 40
VIOLET :: 0xa991ff
VIOLET_DIM :: 0x2a2443

SCOPE_LABELS := [be.Graph_Scope]string{.Global = "GLOBAL", .Narrative = "NARRATIVE", .Note = "NOTE", .Compare = "COMPARE"}
SCOPE_ENABLED := [be.Graph_Scope]bool{.Global = true, .Narrative = false, .Note = true, .Compare = false}

@(private = "file")
divider :: proc(g: ^gx.Gfx, bx: ^f32, y: f32) {
	bx^ += 6
	gx.fill_rect(g, bx^, y + 11, 1, 18, BORDER)
	bx^ += 10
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
	bar_h: f32 = GRAPH_BAR_H * 2 + (u.strip != .None ? GRAPH_STRIP_H : 0)
	gx.fill_rect(g, x, y, w, bar_h, 0x111716)
	gx.clip_push(g, x, y, w, bar_h)

	// ---- primary row
	bx := x + 12
	ry := y
	bx += chip(a, .Graph_List, "List", bx, ry + 9, 22, !a.layout.list_shut) + 10
	title := v.surface == .Atlas ? "Story atlas" : "Entity graph"
	_, th := gx.measure_text(g, .UI_Bold, title)
	bx += gx.draw_text(g, .UI_Bold, title, bx, ry + (GRAPH_BAR_H - th) / 2, TEXT) + 12
	for r in be.Review_Kind {
		label := r == .Accepted ? fmt.tprintf("Accepted · %d", cen.accepted) : (b.review.stale && .Proposed not_in v.reviews ? "Proposed" : fmt.tprintf("Proposed · %d", cen.proposed))
		bx += chip(a, .Graph_Review, label, bx, ry + 9, 22, r in v.reviews, int(r), r == .Accepted ? ACCENT : ATTENTION) + 4
	}
	on := 0
	for f in sc.Edge_Family do if f in be.RELATION_FAMILIES && f in v.relations do on += 1
	divider(g, &bx, ry)
	bx += chip(a, .Graph_Strip, fmt.tprintf("Relations · %d", on), bx, ry + 9, 22, u.strip == .Relations, int(Graph_Strip_Kind.Relations)) + 4
	bx += chip(a, .Graph_Strip, SCOPE_LABELS[v.scope], bx, ry + 9, 22, u.strip == .Scope, int(Graph_Strip_Kind.Scope)) + 4
	s := &b.scene
	info := fmt.tprintf("%d nodes · %d edges · %.2f ms", len(s.nodes), len(s.edges), p.frame_ms)
	iw, ih := gx.measure_text(g, .UI_Mono, info)
	if x + w - 14 - iw > bx + 8 do gx.draw_text(g, .UI_Mono, info, x + w - 14 - iw, ry + (GRAPH_BAR_H - ih) / 2, TEXT_MUTED)

	// ---- secondary row
	ry += GRAPH_BAR_H
	gx.fill_rect(g, x + 12, ry, w - 24, 1, 0x1b2422)
	bx = x + 12
	for sp in sc.Space {
		bx += chip(a, .Graph_Space, sc.SPACE_NAMES[sp], bx, ry + 9, 22, p.space == sp, int(sp), VIOLET) + 4
	}
	divider(g, &bx, ry)
	bx += chip(a, .Graph_Mode, "3D", bx, ry + 9, 22, !p.map_mode, 0) + 2
	bx += chip(a, .Graph_Mode, "MAP", bx, ry + 9, 22, p.map_mode, 1) + 4
	divider(g, &bx, ry)
	detail := be.graph_view_detail(v)
	bx += chip(a, .Graph_Detail, detail ? "Full detail" : "Overview", bx, ry + 9, 22, detail) + 4
	bx += chip(a, .Graph_Canvas, "INK", bx, ry + 9, 22, v.canvas == .Ink, int(be.Graph_Canvas.Ink)) + 2
	bx += chip(a, .Graph_Canvas, "GRID", bx, ry + 9, 22, v.canvas == .Grid, int(be.Graph_Canvas.Grid)) + 4
	bx += chip(a, .Graph_Strip, "SOURCE", bx, ry + 9, 22, u.strip == .Source, int(Graph_Strip_Kind.Source), BLUE) + 4
	divider(g, &bx, ry)
	bx += chip(a, .Graph_Edges, "Edges", bx, ry + 9, 22, p.show_edges) + 4
	bx += chip(a, .Graph_Labels, "Labels", bx, ry + 9, 22, p.show_labels) + 4
	bx += chip(a, .Graph_Fit, "Fit view", bx, ry + 9, 22, false) + 4
	bx += chip(a, .Graph_Reset, "Reset", bx, ry + 9, 22, false) + 4
	build := a.mui.ner_running ? "Finding entities…" : (u.worker_busy ? "Building…" : "Build graph")
	idle := !u.worker_busy && !a.mui.ner_running
	pw := pill_width(g, build)
	pill(a, .Graph_Build, build, max(x + w - 12 - pw, bx + 4), ry + 7, true, idle, 0, 26)

	// ---- strip
	if u.strip != .None {
		ry += GRAPH_BAR_H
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
			set_status(a, a.mui.disabled ? "BUILD GRAPH / QUEUED / MODELS OFF" : (a.mui.state == .Failed ? fmt.tprintf("BUILD GRAPH / QUEUED / NER BLOCKED: %s", a.mui.error) : "BUILD GRAPH / QUEUED / MODELS STILL WARMING"))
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

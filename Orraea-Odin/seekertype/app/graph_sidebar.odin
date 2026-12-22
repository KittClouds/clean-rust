package main

// Graph sidebar (R08 atlas_entities.rs + style_hub.rs + palette_controls.rs):
//   header      Entities · count · Appearance/Entities toggle, ENTITIES/ATLAS surface, Tagged/Found/Rev
//   Registry    search, + Add, kind tiles with colour swatches, entity rows with EDIT
//   Style Hub   census of the full published topology beside lane, kind, product, review and
//               relation toggles; every swatch opens the palette band
// View changes go through backend_set_view and rebuild the scene on the worker; the census is
// counted during that build, so the hub always describes the scene on screen.

import "core:fmt"
import "core:strings"
import gx "../gfx"
import sc "../scene"
import be "../backend"
import core "../core"

Side_Panel :: enum u8 {Registry, Style_Hub}

SIDE_BG :: 0x121a17
TILE_BG :: 0x111514
TILE_ON :: 0x183d34
TILE_ON_BORDER :: 0x397765
PALETTE_BAND_H :: 84
SWATCH_EDGE :: 100 // swatch params at or above this name an edge family

PALETTE_PRESETS := [20]u32{
	0x2450e6, 0x3d8cf5, 0x7fb7ff, 0x22d3ee, 0x35c7d9, 0x00c48c, 0x17b7a3, 0x22d36f, 0x57e2bb, 0xf4df23,
	0xf59e0b, 0xfb6f26, 0xe35216, 0xff5964, 0xe84fa8, 0xd14cad, 0xa855f7, 0x9858f5, 0x6652eb, 0x8b93a7,
}

kind_color_key :: proc "contextless" (k: core.Entity_Kind) -> sc.Color_Key {
	switch k {
	case .Character: return .Characters
	case .Location:  return .Locations
	case .NPC:       return .Npcs
	case .Faction:   return .Factions
	case .Event:     return .Events
	case .Concept:   return .Concepts
	case .Custom:    return .Other_Entities
	}
	return .Other_Entities
}

entity_color :: proc(k: core.Entity_Kind) -> u32 {
	return lighten(core.ENTITY_COLORS[k], 0.3)
}

// The editor keeps its own entity colours (Velotype) until the owner recolours a kind in the
// graph palette; from then on editor paint, lists and graph share that colour.
@(private = "file")
EDITOR_DEFAULTS: [core.Entity_Kind]u32
@(private = "file")
editor_defaults_saved: bool

sync_entity_colors :: proc(a: ^App) {
	if !editor_defaults_saved {
		EDITOR_DEFAULTS = core.ENTITY_COLORS
		editor_defaults_saved = true
	}
	def := sc.palette_default()
	pal := &a.backend.scene.palette
	for k in core.Entity_Kind {
		key := kind_color_key(k)
		core.ENTITY_COLORS[k] = pal.node[key] != def.node[key] ? pal.node[key] : EDITOR_DEFAULTS[k]
	}
}

@(private = "file")
swatch_color :: proc(a: ^App, key: int) -> u32 {
	p := &a.backend.scene.palette
	if key >= SWATCH_EDGE do return p.edge[sc.Edge_Family(key - SWATCH_EDGE)]
	return p.node[sc.Color_Key(key)]
}

@(private = "file")
swatch_name :: proc(key: int) -> string {
	if key >= SWATCH_EDGE do return strings.to_upper(sc.EDGE_FAMILY_NAMES[sc.Edge_Family(key - SWATCH_EDGE)], context.temp_allocator)
	return strings.to_upper(sc.COLOR_KEY_IDS[sc.Color_Key(key)], context.temp_allocator)
}

// A colour dot that opens the palette band for its key.
@(private = "file")
swatch :: proc(a: ^App, key: int, cx, cy: f32) {
	g := &a.gfx
	add_zone(a, .Swatch, cx - 8, cy - 8, 16, 16, key)
	gx.fill_circle(g, cx, cy, 5, swatch_color(a, key))
	if a.atlas.palette_key == key do gx.fill_circle(g, cx, cy, 7.5, ACCENT, 0.35)
	else if hovered(a, .Swatch, key) do gx.fill_circle(g, cx, cy, 7, TEXT, 0.18)
	gx.fill_circle(g, cx, cy, 5, swatch_color(a, key))
}

paint_atlas_list :: proc(a: ^App, x, y, w, h: f32) {
	g := &a.gfx
	u := &a.atlas
	b := &a.backend
	u.list_rect = {x, y, w, h}
	gx.fill_rect(g, x, y, w, h, SIDE_BG)
	gx.fill_rect(g, x + w - 1, y, 1, h, BORDER)
	buf: [64]u8

	// header: title, count, panel toggle
	gx.draw_text(g, .UI_Bold, "Entities", x + 14, y + 12, ACCENT)
	tl := u.side_panel == .Registry ? "Appearance" : "Entities"
	tw, th := gx.measure_text(g, .UI_Small, tl)
	tx := x + w - 14 - (tw + 18)
	add_zone(a, .Side_Panel, tx, y + 9, tw + 18, 24)
	gx.fill_round(g, tx, y + 9, tw + 18, 24, 6, hovered(a, .Side_Panel) ? 0x183029 : 0x12211d)
	gx.stroke_round(g, tx, y + 9, tw + 18, 24, 6, 1, 0x35675a)
	gx.draw_text(g, .UI_Small, tl, tx + 9, y + 9 + (24 - th) / 2, ACCENT)
	cs := fmt.bprintf(buf[:], "%d", be.backend_active_entities(b))
	cw, _ := gx.measure_text(g, .UI_Small, cs)
	bw := max(cw + 14, 28)
	gx.fill_round(g, tx - 8 - bw, y + 11, bw, 20, 10, ACCENT_DIM)
	gx.draw_text(g, .UI_Small, cs, tx - 8 - bw + (bw - cw) / 2, y + 11 + (20 - th) / 2, ACCENT)

	// ENTITIES / ATLAS surface
	sy := y + 42
	sw := w - 28
	gx.fill_round(g, x + 14, sy, sw, 28, 7, 0x0d100f)
	gx.stroke_round(g, x + 14, sy, sw, 28, 7, 1, BORDER)
	for s, si in be.Graph_Surface {
		hx := x + 16 + f32(si) * (sw - 4) / 2
		hw := (sw - 4) / 2
		on := b.view.surface == s
		add_zone(a, .Graph_Surface, hx, sy + 2, hw, 24, int(s))
		if on {
			gx.fill_round(g, hx, sy + 2, hw, 24, 6, TILE_ON)
			gx.stroke_round(g, hx, sy + 2, hw, 24, 6, 1, 0x317862)
		} else if hovered(a, .Graph_Surface, int(s)) {
			gx.fill_round(g, hx, sy + 2, hw, 24, 6, 0x1b211f)
		}
		lw, lh := gx.measure_text(g, .UI_Small, be.GRAPH_SURFACE_NAMES[s])
		gx.draw_text(g, .UI_Small, be.GRAPH_SURFACE_NAMES[s], hx + (hw - lw) / 2, sy + 2 + (24 - lh) / 2, on ? ACCENT : TEXT_MUTED)
	}

	// authority stats: tagged by the owner, found by dynamic NER (crystallis-ner), registry revision
	sty := sy + 36
	stats := [3][2]string{
		{"Tagged", fmt.tprintf("%d", len(a.ws.registry.entities) - found_only_count(a))},
		{"Found", fmt.tprintf("%d", found_count(a))},
		{"Rev", fmt.tprintf("%d", a.ws.registry.generation)},
	}
	stw := (w - 28 - 8) / 3
	for st, i in stats {
		bx := x + 14 + f32(i) * (stw + 4)
		gx.fill_round(g, bx, sty, stw, 22, 4, 0x111715)
		lw, lh := gx.measure_text(g, .UI_Small, st[0])
		vw, _ := gx.measure_text(g, .UI_Small, st[1])
		ox := bx + (stw - lw - vw - 6) / 2
		gx.draw_text(g, .UI_Small, st[0], ox, sty + (22 - lh) / 2, TEXT_MUTED)
		gx.draw_text(g, .UI_Small, st[1], ox + lw + 6, sty + (22 - lh) / 2, 0xb5c2be)
	}
	cy := sty + 32
	gx.fill_rect(g, x, cy - 1, w - 1, 1, BORDER)
	ch := y + h - cy
	if u.palette_key >= 0 do ch -= PALETTE_BAND_H
	if ch > 20 {
		if u.side_panel == .Style_Hub do paint_style_hub(a, x, cy, w, ch)
		else do paint_registry(a, x, cy, w, ch)
	}
	if u.palette_key >= 0 do paint_palette_band(a, x, y + h - PALETTE_BAND_H, w, PALETTE_BAND_H)
}

// ------------------------------------------------------------------ Registry panel

@(private = "file")
contains_fold :: proc(hay, needle: string) -> bool {
	if needle == "" do return true
	if len(needle) > len(hay) do return false
	for i in 0 ..= len(hay) - len(needle) {
		ok := true
		for j in 0 ..< len(needle) {
			c, d := hay[i + j], needle[j]
			if c >= 'A' && c <= 'Z' do c += 32
			if d >= 'A' && d <= 'Z' do d += 32
			if c != d {
				ok = false
				break
			}
		}
		if ok do return true
	}
	return false
}

@(private = "file")
entity_matches :: proc(e: be.Entity_Ref, q: string) -> bool {
	return q == "" || contains_fold(e.surface, q) || contains_fold(core.entity_kind_name(e.kind), q)
}

@(private = "file")
paint_registry :: proc(a: ^App, x, y, w, h: f32) {
	g := &a.gfx
	u := &a.atlas
	b := &a.backend
	buf: [96]u8
	// search + add
	aw := pill_width(g, "+ Add")
	field_paint(a, &u.side_query, .Side_Search, x + 14, y + 10, w - 28 - aw - 8, 28, u.focus == .Entities, "Search entities")
	pill(a, .Reg_Add, "+ Add", x + w - 14 - aw, y + 11, false, true, 0, 26, ACCENT)
	q := strings.trim_space(field_text(&u.side_query))

	// kind tiles (two columns): swatch, label, count; the tile filters the list
	counts: [core.Entity_Kind]int
	for e, ei in b.entities do if !be.entity_is_retired(b, ei) do counts[e.kind] += 1
	ty := y + 48
	col := 0
	tw := (w - 16 * 2 - 8) / 2
	for k in core.Entity_Kind {
		if counts[k] == 0 && k == .Custom do continue
		tx := x + 16 + f32(col) * (tw + 8)
		active := u.filter == int(k)
		add_zone(a, .Atlas_Filter, tx, ty, tw, 30, int(k))
		bg: u32 = active ? ACCENT_DIM : (hovered(a, .Atlas_Filter, int(k)) ? 0x1d2725 : 0x111816)
		gx.fill_round(g, tx, ty, tw, 30, 7, bg)
		gx.stroke_round(g, tx, ty, tw, 30, 7, 1, active ? entity_color(k) : 0x24302c, active ? 0.8 : 1)
		swatch(a, int(kind_color_key(k)), tx + 14, ty + 15)
		_, lh := gx.measure_text(g, .UI_Small, KIND_PLURAL[k])
		gx.draw_text(g, .UI_Small, KIND_PLURAL[k], tx + 26, ty + (30 - lh) / 2, counts[k] > 0 ? TEXT : TEXT_MUTED, 1, tw - 56)
		cs := fmt.bprintf(buf[:], "%d", counts[k])
		cw, _ := gx.measure_text(g, .UI_Mono, cs)
		gx.draw_text(g, .UI_Mono, cs, tx + tw - 10 - cw, ty + (30 - lh) / 2 + 1, counts[k] > 0 ? SIDEBAR_TEXT : TEXT_MUTED)
		col += 1
		if col == 2 {
			col = 0
			ty += 36
		}
	}
	if col != 0 do ty += 36
	ty += 6

	// in this note
	cur_part: u32 = 0
	if a.lease.valid && a.note >= 0 && a.note < len(a.ws.notes) {
		for n in b.notes do if n.rel == a.ws.notes[a.note].rel do cur_part = n.part_id
	}
	in_note := make([]u32, len(b.entities), context.temp_allocator)
	for m in b.mentions do if m.part == cur_part && !be.entity_is_retired(b, int(m.entity)) do in_note[m.entity] += 1
	list_y := ty
	clip_h := y + h - list_y
	if clip_h <= 20 do return
	gx.clip_push(g, x, list_y, w - 1, clip_h)
	defer gx.clip_pop(g)
	ry := list_y - u.list_scroll
	row :: proc(a: ^App, x, ry, w: f32, i: int, count, notes: u32, visible: bool) {
		g := &a.gfx
		b := &a.backend
		e := b.entities[i]
		sel := a.atlas.inspect_tag == be.REF_ENTITY && a.atlas.inspect_idx == i
		ew, eh := gx.measure_text(g, .UI_Small, "EDIT")
		ex := x + w - 18 - ew - 12
		if visible {
			add_zone(a, .Atlas_Entity, x + 8, ry, w - 17, ROW_H, i)
			add_zone(a, .Reg_Edit, ex, ry + 3, ew + 12, ROW_H - 6, i)
		}
		if sel do gx.fill_round(g, x + 8, ry, w - 17, ROW_H, 6, SIDEBAR_SEL)
		else if visible && hovered(a, .Atlas_Entity, i) do gx.fill_round(g, x + 8, ry, w - 17, ROW_H, 6, SIDEBAR_HOVER)
		gx.fill_rect(g, x + 12, ry + 5, 2, ROW_H - 10, sel ? ACCENT : entity_color(e.kind))
		buf: [48]u8
		meta := notes > 0 ? fmt.bprintf(buf[:], "%dx · %d", count, notes) : fmt.bprintf(buf[:], "%dx", count)
		mw, mh := gx.measure_text(g, .UI_Mono, meta)
		_, th := gx.measure_text(g, .UI, e.surface)
		gx.draw_text(g, .UI, e.surface, x + 22, ry + (ROW_H - th) / 2, sel ? TEXT : SIDEBAR_TEXT, 1, ex - mw - 14 - (x + 22))
		gx.draw_text(g, .UI_Mono, meta, ex - 8 - mw, ry + (ROW_H - mh) / 2, TEXT_MUTED)
		eon := visible && hovered(a, .Reg_Edit, i)
		gx.fill_round(g, ex, ry + 4, ew + 12, ROW_H - 8, 5, eon ? 0x183029 : 0x111715)
		gx.stroke_round(g, ex, ry + 4, ew + 12, ROW_H - 8, 5, 1, 0x29463e)
		gx.draw_text(g, .UI_Small, "EDIT", ex + 6, ry + (ROW_H - eh) / 2, ACCENT)
	}
	wanted :: proc(b: ^be.Backend, u: ^Atlas_UI, i: int, q: string) -> bool {
		return (u.filter < 0 || int(b.entities[i].kind) == u.filter) && entity_matches(b.entities[i], q)
	}
	any_note := false
	for i in u.order do if in_note[i] > 0 && wanted(b, u, i, q) {any_note = true; break}
	if any_note {
		gx.draw_text(g, .UI_Small, "IN THIS NOTE", x + 16, ry + 4, TEXT_MUTED)
		ry += 24
		for i in u.order {
			if in_note[i] == 0 || !wanted(b, u, i, q) do continue
			row(a, x, ry, w, i, in_note[i], 0, ry + ROW_H > list_y && ry < y + h)
			ry += ROW_H + 2
		}
		ry += 10
	}
	head := u.filter < 0 ? "EVERY NOTE" : strings.to_upper(KIND_PLURAL[core.Entity_Kind(u.filter)], context.temp_allocator)
	gx.draw_text(g, .UI_Small, head, x + 16, ry + 4, TEXT_MUTED)
	ry += 24
	shown := 0
	for i in u.order {
		if !wanted(b, u, i, q) do continue
		e := b.entities[i]
		row(a, x, ry, w, i, e.mentions, e.notes, ry + ROW_H > list_y && ry < y + h)
		ry += ROW_H + 2
		shown += 1
	}
	if len(b.entities) == 0 {
		gx.draw_text(g, .UI, "No entity authority yet. Tag text, or + Add.", x + 16, ry + 4, TEXT_MUTED, 1, w - 32)
		ry += 40
	} else if shown == 0 {
		gx.draw_text(g, .UI, "No matching identity.", x + 16, ry + 4, TEXT_MUTED, 1, w - 32)
		ry += 28
	}
	content := ry + u.list_scroll - list_y
	u.list_scroll = clamp(u.list_scroll, 0, max(content - clip_h + 12, 0))
}

// ------------------------------------------------------------------ Style Hub

@(private = "file")
hub_tile :: proc(a: ^App, x, y, w: f32, label, stats: string, on: bool, id: Zone_Id, param: int, sw: int, dot: u32 = 0, enabled := true) {
	g := &a.gfx
	if enabled do add_zone(a, id, x, y, w, 40, param)
	hov := enabled && hovered(a, id, param)
	gx.fill_round(g, x, y, w, 40, 6, on ? TILE_ON : (hov ? 0x161d1b : TILE_BG))
	gx.stroke_round(g, x, y, w, 40, 6, 1, on ? TILE_ON_BORDER : BORDER)
	if sw >= 0 do swatch(a, sw, x + 13, y + 13)
	else do gx.fill_circle(g, x + 13, y + 13, 4, dot)
	_, lh := gx.measure_text(g, .UI_Small, label)
	gx.draw_text(g, .UI_Small, label, x + 24, y + 13 - lh / 2, on ? TEXT : TEXT_MUTED, 1, w - 30)
	gx.draw_text(g, .UI_Small, stats, x + 9, y + 22, TEXT_MUTED, 1, w - 14)
}

@(private = "file")
hub_head :: proc(g: ^gx.Gfx, x, y, w: f32, label: string) -> f32 {
	gx.fill_rect(g, x, y, w, 1, BORDER)
	gx.draw_text(g, .UI_Small, label, x, y + 9, TEXT_MUTED)
	return y + 30
}

STRUCTURE_KEYS := [be.Structure_Product]sc.Color_Key{
	.Documents = .Documents, .Episodes = .Episodes, .Chapters = .Chapters, .Paragraphs = .Paragraphs,
	.Sentences = .Sentences, .Chunks = .Chunks, .Evidence = .Evidence,
}
FACT_KEYS := [be.Fact_Product]sc.Color_Key{
	.Events = .Event_Facts, .Relationships = .Relationship_Facts, .Temporal = .Temporal_Facts,
	.Causal = .Causal_Facts, .Memory_State = .Memory_State_Facts,
}
DISCOURSE_KEYS := [be.Discourse_Product]sc.Color_Key{.Identity = .Identity_Discourse, .Context_Evidence = .Contextual_Discourse}
RELATION_SHORT := [sc.Edge_Family]string{
	.Co_Occurrence = "CO", .Observation = "OBS", .Communication = "COM", .Causal = "CAUSE", .Temporal = "TIME",
	.Structural = "STRUCT", .Identity = "IDENT", .Relationship = "REL", .Event = "EVENT", .Memory_State = "STATE",
	.Accepted = "ACCEPTED", .Proposed = "PROPOSED",
}

@(private = "file")
paint_style_hub :: proc(a: ^App, x, y, w, h: f32) {
	g := &a.gfx
	u := &a.atlas
	b := &a.backend
	v := b.view
	cen := &b.census
	gx.clip_push(g, x, y, w - 1, h)
	defer gx.clip_pop(g)
	px := x + 12
	pw := w - 25
	py := y + 10 - u.hub_scroll
	half := (pw - 6) / 2
	grid :: proc(i: int, px, py, half: f32) -> (f32, f32) {
		return px + f32(i % 2) * (half + 6), py + f32(i / 2) * 46
	}
	rows :: proc(n: int) -> f32 {return f32((n + 1) / 2) * 46}

	// title, authority badge, totals
	gx.draw_text(g, .UI_Small, "STYLE HUB", px, py, ACCENT)
	bt := u.ready ? "PUBLISHED" : "NO SCENE"
	badge(g, bt, px + pw, py - 3, u.ready ? READY : ATTENTION)
	gx.draw_text(g, .UI_Small, "Published topology authority", px, py + 20, TEXT_MUTED)
	py += 44
	for m, i in ([2][2]string{{"NODES", fmt.tprintf("%d", cen.nodes)}, {"EDGES", fmt.tprintf("%d", cen.edges)}}) {
		mx := px + f32(i) * (half + 6)
		gx.fill_round(g, mx, py, half, 46, 6, 0x151b19)
		gx.draw_text(g, .UI_Small, m[0], mx + 10, py + 6, TEXT_MUTED)
		gx.draw_text(g, .UI_Bold, m[1], mx + 10, py + 22, TEXT)
	}
	py += 52
	gx.draw_text(g, .UI_Small, fmt.tprintf("On screen: %d N / %d E", cen.visible_nodes, cen.visible_edges), px, py, TEXT_MUTED, 1, pw)
	py += 20
	gx.fill_round(g, px, py, pw, 44, 6, 0x121a18)
	gx.draw_text(g, .UI_Small, "VISUAL HIERARCHY", px + 9, py + 6, TEXT_MUTED)
	gx.draw_text(g, .UI_Small, "Mentions scale entity spheres; edge width stays topology-stable.", px + 9, py + 22, TEXT_MUTED, 1, pw - 18)
	py += 54

	// node lanes
	py = hub_head(g, px, py, pw, "NODE LANES")
	pal := &b.scene.palette
	lane_dot := [be.Graph_Lane]u32{.Entities = pal.node[.Characters], .Structure = pal.node[.Documents], .Facts = pal.node[.Event_Facts], .Discourse = pal.node[.Identity_Discourse]}
	for l, i in be.Graph_Lane {
		tx, ty := grid(i, px, py, half)
		on := l in v.lanes && v.surface == .Atlas
		hub_tile(a, tx, ty, half, be.GRAPH_LANE_NAMES[l], fmt.tprintf("%d N / %d E", cen.lane_nodes[l], cen.lane_edges[l]), on, .Hub_Lane, int(l), -1, lane_dot[l])
	}
	py += rows(len(be.Graph_Lane)) + 6

	// entity kind lanes (SeekerType kinds)
	py = hub_head(g, px, py, pw, "ENTITY KIND LANES")
	n := 0
	for k in core.Entity_Kind {
		tx, ty := grid(n, px, py, half)
		hub_tile(a, tx, ty, half, strings.to_upper(KIND_PLURAL[k], context.temp_allocator), fmt.tprintf("%d A / %d E", cen.kind_nodes[k], cen.kind_edges[k]), k in v.entity_kinds, .Hub_Kind, int(k), int(kind_color_key(k)))
		n += 1
	}
	py += rows(n) + 6

	py = hub_head(g, px, py, pw, "STRUCTURE PRODUCTS")
	for p, i in be.Structure_Product {
		tx, ty := grid(i, px, py, half)
		hub_tile(a, tx, ty, half, be.STRUCTURE_NAMES[p], fmt.tprintf("%d N / %d E", cen.structure_nodes[p], cen.structure_edges[p]), p in v.structure && .Structure in v.lanes, .Hub_Structure, int(p), int(STRUCTURE_KEYS[p]))
	}
	py += rows(len(be.Structure_Product)) + 6

	py = hub_head(g, px, py, pw, "FACT PRODUCTS")
	for p, i in be.Fact_Product {
		tx, ty := grid(i, px, py, half)
		hub_tile(a, tx, ty, half, be.FACT_NAMES[p], "0 N / 0 E", p in v.facts && .Facts in v.lanes, .Hub_Fact, int(p), int(FACT_KEYS[p]))
	}
	py += rows(len(be.Fact_Product)) + 6
	py = hub_head(g, px, py, pw, "DISCOURSE PRODUCTS")
	for p, i in be.Discourse_Product {
		tx, ty := grid(i, px, py, half)
		hub_tile(a, tx, ty, half, be.DISCOURSE_NAMES[p], "0 N / 0 E", p in v.discourse && .Discourse in v.lanes, .Hub_Discourse, int(p), int(DISCOURSE_KEYS[p]))
	}
	py += rows(len(be.Discourse_Product))
	py += gx.draw_text(g, .UI_Small, "Fact and discourse products come from model extraction, which this build does not run.", px, py, TEXT_MUTED, 1, pw) + 12

	// edge truth: review masks and the relation inventory
	py = hub_head(g, px, py, pw, "EDGE TRUTH")
	for r, i in be.Review_Kind {
		mx := px + f32(i) * (half + 6)
		on := r in v.reviews
		key := SWATCH_EDGE + int(r == .Accepted ? sc.Edge_Family.Accepted : sc.Edge_Family.Proposed)
		add_zone(a, .Hub_Review, mx, py, half, 30, int(r))
		gx.fill_round(g, mx, py, half, 30, 6, on ? 0x172a24 : 0x151716)
		swatch(a, key, mx + 13, py + 15)
		count := r == .Accepted ? fmt.tprintf("%d", cen.accepted) : (b.review.stale ? "off" : fmt.tprintf("%d", cen.proposed))
		lab := fmt.tprintf("%s %s", r == .Accepted ? "ACCEPTED" : "PROPOSED", count)
		_, lh := gx.measure_text(g, .UI_Small, lab)
		gx.draw_text(g, .UI_Small, lab, mx + 24, py + (30 - lh) / 2, on ? ACCENT : TEXT_MUTED, 1, half - 30)
	}
	py += 38
	rx := px
	for f in sc.Edge_Family {
		if f not_in be.RELATION_FAMILIES || cen.relations[f] == 0 do continue
		lab := fmt.tprintf("%s %d", RELATION_SHORT[f], cen.relations[f])
		lw, lh := gx.measure_text(g, .UI_Small, lab)
		cw := lw + 34
		if rx + cw > px + pw {
			rx = px
			py += 30
		}
		on := f in v.relations
		add_zone(a, .Hub_Relation, rx, py, cw, 24, int(f))
		gx.fill_round(g, rx, py, cw, 24, 6, on ? 0x172a24 : TILE_BG)
		gx.stroke_round(g, rx, py, cw, 24, 6, 1, on ? TILE_ON_BORDER : BORDER)
		swatch(a, SWATCH_EDGE + int(f), rx + 12, py + 12)
		gx.draw_text(g, .UI_Small, lab, rx + 23, py + (24 - lh) / 2, on ? TEXT : TEXT_MUTED)
		rx += cw + 6
	}
	py += 40
	content := py + u.hub_scroll - y
	u.hub_scroll = clamp(u.hub_scroll, 0, max(content - h, 0))
}

// ------------------------------------------------------------------ palette band

@(private = "file")
paint_palette_band :: proc(a: ^App, x, y, w, h: f32) {
	g := &a.gfx
	u := &a.atlas
	key := u.palette_key
	gx.fill_rect(g, x, y, w - 1, h, 0x181c1b)
	gx.fill_rect(g, x, y, w - 1, 1, 0x3c4542)
	add_zone(a, .Palette_Band, x, y, w - 1, h)
	gx.draw_text(g, .UI_Small, fmt.tprintf("COLOUR · %s", swatch_name(key)), x + 14, y + 8, ACCENT, 1, w - 120)
	rw := pill_width(g, "Default")
	pill(a, .Palette_Reset, "Default", x + w - 14 - rw - 30, y + 4, false, true, 0, 22, ACCENT)
	add_zone(a, .Palette_Close, x + w - 38, y + 4, 24, 22)
	_, xh := gx.measure_text(g, .UI_Small, "×")
	gx.draw_text(g, .UI_Small, "×", x + w - 30, y + 4 + (22 - xh) / 2, hovered(a, .Palette_Close) ? TEXT : TEXT_MUTED)
	cur := swatch_color(a, key)
	per_row := 10
	step := (w - 28) / f32(per_row)
	for c, i in PALETTE_PRESETS {
		cx := x + 14 + step * (f32(i % per_row) + 0.5)
		cy := y + 40 + f32(i / per_row) * 24
		add_zone(a, .Palette_Pick, cx - 10, cy - 10, 20, 20, i)
		if c == cur do gx.fill_circle(g, cx, cy, 10, TEXT, 0.8)
		else if hovered(a, .Palette_Pick, i) do gx.fill_circle(g, cx, cy, 10, TEXT, 0.3)
		gx.fill_circle(g, cx, cy, 8, c)
	}
}

// ------------------------------------------------------------------ actions

// Applies a view change: refused while the worker owns the backend or when it would leave a
// required selection empty (R08 validity). Saved, then rebuilt on the worker.
graph_view_apply :: proc(a: ^App, next: be.Graph_View, what: string) {
	if a.atlas.worker_busy {
		set_status(a, fmt.tprintf("%s BLOCKED / ATLAS IS UPDATING", what), true)
		return
	}
	if !be.graph_view_valid(next) {
		set_status(a, fmt.tprintf("%s BLOCKED / KEEP ONE LANE, KIND, RELATION AND REVIEW ON", what), true)
		return
	}
	if !be.backend_set_view(&a.backend, next) do return
	_ = be.graph_style_save(&a.backend)
	atlas_refresh_async(a)
	set_status(a, fmt.tprintf("%s / APPLIED", what))
}

@(private = "file")
palette_apply :: proc(a: ^App, key: int, c: u32) {
	if a.atlas.worker_busy {
		set_status(a, "PALETTE BLOCKED / ATLAS IS UPDATING", true)
		return
	}
	b := &a.backend
	if key >= SWATCH_EDGE do be.backend_set_edge_color(b, sc.Edge_Family(key - SWATCH_EDGE), c)
	else do be.backend_set_color(b, sc.Color_Key(key), c)
	_ = be.graph_style_save(b)
	if b.view_dirty do atlas_refresh_async(a)
	sync_entity_colors(a)
	a.proj.reg_gen = a.ws.registry.generation + 1 // colours are baked into spans: reproject the note
	project_entities(a)
	a.paint_gen += 1
	set_status(a, fmt.tprintf("PALETTE / %s / LIVE", swatch_name(key)))
}

// Sidebar clicks. Returns true when the zone belonged to the sidebar.
graph_sidebar_click :: proc(a: ^App, z: Zone) -> bool {
	u := &a.atlas
	b := &a.backend
	v := b.view
	if z.id != .Side_Search && u.focus == .Entities do u.focus = .Editor
	#partial switch z.id {
	case .Side_Panel:
		u.side_panel = u.side_panel == .Registry ? .Style_Hub : .Registry
	case .Graph_Surface:
		v.surface = be.Graph_Surface(z.param)
		graph_view_apply(a, v, "SURFACE")
	case .Side_Search:
		u.focus = .Entities
	case .Reg_Add:
		registry_editor_open(a, "")
	case .Reg_Edit:
		if z.param < len(b.entities) do registry_editor_open(a, b.entities[z.param].surface)
	case .Swatch:
		u.palette_key = u.palette_key == z.param ? -1 : z.param
	case .Palette_Pick:
		if u.palette_key >= 0 do palette_apply(a, u.palette_key, PALETTE_PRESETS[z.param])
	case .Palette_Reset:
		if u.palette_key >= 0 {
			def := sc.palette_default()
			k := u.palette_key
			palette_apply(a, k, k >= SWATCH_EDGE ? def.edge[sc.Edge_Family(k - SWATCH_EDGE)] : def.node[sc.Color_Key(k)])
		}
	case .Palette_Close:
		u.palette_key = -1
	case .Palette_Band:
	case .Hub_Lane:
		if v.surface != .Atlas do v.surface = .Atlas
		be.graph_view_toggle_lane(&v, be.Graph_Lane(z.param))
		graph_view_apply(a, v, "STYLE HUB")
	case .Hub_Kind:
		v.entity_kinds ~= {core.Entity_Kind(z.param)}
		graph_view_apply(a, v, "STYLE HUB ENTITY LANE")
	case .Hub_Structure:
		v.surface = .Atlas
		be.graph_view_toggle_structure(&v, be.Structure_Product(z.param))
		graph_view_apply(a, v, "STYLE HUB PRODUCT LANE")
	case .Hub_Fact:
		v.surface = .Atlas
		be.graph_view_toggle_fact(&v, be.Fact_Product(z.param))
		graph_view_apply(a, v, "STYLE HUB PRODUCT LANE")
	case .Hub_Discourse:
		v.surface = .Atlas
		be.graph_view_toggle_discourse(&v, be.Discourse_Product(z.param))
		graph_view_apply(a, v, "STYLE HUB PRODUCT LANE")
	case .Hub_Review, .Graph_Review:
		v.reviews ~= {be.Review_Kind(z.param)}
		graph_view_apply(a, v, "REVIEWS")
	case .Hub_Relation, .Graph_Relation:
		v.relations ~= {sc.Edge_Family(z.param)}
		graph_view_apply(a, v, "RELATIONS")
	case:
		return false
	}
	return true
}

// Typing in the sidebar search box.
graph_sidebar_char :: proc(a: ^App, s: string) -> bool {
	u := &a.atlas
	if u.focus != .Entities do return false
	if field_insert(&u.side_query, s) do u.list_scroll = 0
	return true
}

graph_sidebar_key :: proc(a: ^App, vk: u32) -> bool {
	u := &a.atlas
	if u.focus != .Entities do return false
	if vk == 0x1B || vk == 0x0D { // Esc / Enter leave the field
		u.focus = .Editor
		return true
	}
	handled, changed := field_key(a, &u.side_query, vk)
	if changed do u.list_scroll = 0
	return handled
}

found_count :: proc(a: ^App) -> int {
	n := 0
	for e in a.ws.registry.entities do if e.found do n += 1
	return n
}

found_only_count :: proc(a: ^App) -> int {
	n := 0
	for e in a.ws.registry.entities do if e.found && !e.tagged do n += 1
	return n
}

package main

// Registry editor (R08 registry_editor.rs): ADD ENTITY / EDIT ENTITY over the dock.
//   NAME        the surface notes are matched against (one line, trimmed)
//   ENTITY KIND three-column grid
//   DELETE      two clicks: DELETE, then CONFIRM DELETE
// The graph canvas is a child window, so it is hidden while the editor is open.
// Identity: an entity's graph id is derived from kind and name, so a rename or retype starts
// a new identity; review decisions made for the old pair stay with the old pair.

import "core:fmt"
import "core:strings"
import win "core:sys/windows"
import gx "../gfx"
import core "../core"

Registry_Editor :: struct {
	open:     bool,
	editing:  bool,                 // false = ADD
	original: [core.MAX_TAG_BYTES]u8, // surface being edited
	orig_n:   int,
	kind:     core.Entity_Kind,
	name:     Text_Field,
	confirm:  bool,                 // DELETE pressed once
	error:    core.Registry_Edit_Error,
	rect:     [4]f32,
}

registry_editor_open :: proc(a: ^App, surface: string) {
	r := &a.atlas.reg
	r^ = {}
	r.open = true
	r.kind = .Character
	if surface != "" {
		i := core.registry_find(&a.ws.registry, surface)
		if i < 0 do return
		r.editing = true
		r.orig_n = copy(r.original[:], surface)
		r.kind = a.ws.registry.entities[i].kind
		field_set(&r.name, surface)
	}
	a.atlas.focus = .Registry_Name
	invalidate(a)
}

registry_editor_close :: proc(a: ^App) {
	a.atlas.reg.open = false
	if a.atlas.focus == .Registry_Name do a.atlas.focus = .Editor
	invalidate(a)
}

@(private = "file")
registry_committed :: proc(a: ^App, status: string) {
	if !core.workspace_save_meta(&a.ws) {
		set_status(a, "REGISTRY SAVE FAILED / CHANGE KEPT IN MEMORY", true)
	} else {
		set_status(a, status)
	}
	a.atlas.inspect_tag = 0 // entity indices may have moved
	atlas_registry_changed(a)
	project_entities(a)
	a.paint_gen += 1
	registry_editor_close(a)
}

registry_editor_save :: proc(a: ^App) {
	r := &a.atlas.reg
	if a.atlas.worker_busy {
		set_status(a, "REGISTRY EDIT BLOCKED / ATLAS IS UPDATING", true)
		return
	}
	reg := &a.ws.registry
	err: core.Registry_Edit_Error
	if r.editing do err = core.registry_edit(reg, string(r.original[:r.orig_n]), r.kind, field_text(&r.name))
	else do _, err = core.registry_create(reg, r.kind, field_text(&r.name))
	r.error = err
	if err != .None {
		set_status(a, err == .Empty_Name ? "REGISTRY EDIT BLOCKED / NAME REQUIRED" : fmt.tprintf("REGISTRY EDIT BLOCKED / %v", err), true)
		return
	}
	if r.editing {
		orig := string(r.original[:r.orig_n])
		// a renamed Found entity must not come back under its old name from ner.tsv
		if core.registry_find(reg, orig) < 0 do core.workspace_forget_found(&a.ws, orig)
	}
	registry_committed(a, fmt.tprintf("REGISTRY REV %d / GRAPH REFRESH QUEUED", reg.generation))
}

registry_editor_delete :: proc(a: ^App) {
	r := &a.atlas.reg
	if !r.editing do return
	if !r.confirm {
		r.confirm = true
		set_status(a, "REGISTRY DELETE / CONFIRM")
		return
	}
	if a.atlas.worker_busy {
		set_status(a, "REGISTRY EDIT BLOCKED / ATLAS IS UPDATING", true)
		return
	}
	core.workspace_forget_found(&a.ws, string(r.original[:r.orig_n]))
	if !core.registry_remove(&a.ws.registry, string(r.original[:r.orig_n])) {
		r.error = .Not_Found
		return
	}
	registry_committed(a, fmt.tprintf("REGISTRY REV %d / ENTITY REMOVED", a.ws.registry.generation))
}

// Drawn last over the whole window: a dimmed backdrop and a centred card.
paint_registry_editor :: proc(a: ^App) {
	r := &a.atlas.reg
	if !r.open do return
	g := &a.gfx
	graph_place(a, false, 0, 0, 0, 0)
	ww, wh := g.width, g.height
	add_zone(a, .Reg_Modal, 0, 0, ww, wh) // swallow clicks outside the card
	gx.fill_rect(g, 0, 0, ww, wh, 0x050707, 0.62)
	cw: f32 = 460
	ch: f32 = 352
	cx := (ww - cw) / 2
	cy := max((wh - ch) / 2, 20)
	r.rect = {cx, cy, cw, ch}
	gx.fill_round(g, cx, cy, cw, ch, 10, 0x141b19)
	gx.stroke_round(g, cx, cy, cw, ch, 10, 1, 0x2c4a41)
	px := cx + 22
	pw := cw - 44
	py := cy + 20
	gx.draw_text(g, .UI_Small, r.editing ? "EDIT ENTITY" : "ADD ENTITY", px, py, ACCENT)
	py += 20
	gx.draw_text(g, .UI_Bold, r.editing ? string(r.original[:r.orig_n]) : "New identity", px, py, TEXT, 1, pw)
	py += 34
	gx.draw_text(g, .UI_Small, "NAME", px, py, TEXT_MUTED)
	py += 18
	field_paint(a, &r.name, .Reg_Name, px, py, pw, 32, a.atlas.focus == .Registry_Name, "Name as it appears in your notes")
	py += 44
	gx.draw_text(g, .UI_Small, "ENTITY KIND", px, py, TEXT_MUTED)
	py += 18
	kw := (pw - 12) / 3
	for k, i in core.Entity_Kind {
		kx := px + f32(i % 3) * (kw + 6)
		ky := py + f32(i / 3) * 34
		on := r.kind == k
		add_zone(a, .Reg_Kind, kx, ky, kw, 28, int(k))
		gx.fill_round(g, kx, ky, kw, 28, 6, on ? TILE_ON : (hovered(a, .Reg_Kind, int(k)) ? 0x18201e : TILE_BG))
		gx.stroke_round(g, kx, ky, kw, 28, 6, 1, on ? TILE_ON_BORDER : BORDER)
		gx.fill_circle(g, kx + 13, ky + 14, 4, entity_color(k))
		label := strings.to_upper(core.entity_kind_name(k), context.temp_allocator)
		_, lh := gx.measure_text(g, .UI_Small, label)
		gx.draw_text(g, .UI_Small, label, kx + 24, ky + (28 - lh) / 2, on ? TEXT : SIDEBAR_TEXT, 1, kw - 28)
	}
	py += 3 * 34 + 4
	// message line: the error, or what an edit does to identity
	msg := core.REGISTRY_EDIT_ERROR_TEXT[r.error]
	tone: u32 = BLOCKED
	if r.error == .None {
		tone = TEXT_MUTED
		msg = r.editing ? "Renaming or changing kind starts a new graph identity; earlier review decisions stay with the old one." : "The name is matched in every note, longest name first."
		if r.confirm do msg, tone = "Press CONFIRM DELETE to remove this entity from the registry. Notes are not changed.", ATTENTION
	}
	gx.draw_text(g, .UI_Small, msg, px, py, tone, 1, pw)
	// buttons
	by := cy + ch - 46
	sw := pill_width(g, "SAVE CHANGES")
	pill(a, .Reg_Save, "SAVE CHANGES", px + pw - sw, by, true, !a.atlas.worker_busy, 0, 28)
	cw2 := pill_width(g, "CANCEL")
	pill(a, .Reg_Cancel, "CANCEL", px + pw - sw - 8 - cw2, by, false, true, 0, 28, ACCENT)
	if r.editing {
		dl := r.confirm ? "CONFIRM DELETE" : "DELETE"
		pill(a, .Reg_Delete, dl, px, by, false, true, 0, 28, BLOCKED)
	}
}

registry_editor_click :: proc(a: ^App, z: Zone) -> bool {
	r := &a.atlas.reg
	if !r.open do return false
	#partial switch z.id {
	case .Reg_Name:
		a.atlas.focus = .Registry_Name
	case .Reg_Kind:
		r.kind = core.Entity_Kind(z.param)
		r.confirm = false
	case .Reg_Save:
		registry_editor_save(a)
	case .Reg_Cancel:
		registry_editor_close(a)
	case .Reg_Delete:
		registry_editor_delete(a)
	case .Reg_Modal:
		// a click on the backdrop closes; a click on the card body keeps it open
		x, y := a.mouse_x, a.mouse_y
		rc := r.rect
		if !(x >= rc[0] && x < rc[0] + rc[2] && y >= rc[1] && y < rc[1] + rc[3]) do registry_editor_close(a)
	}
	return true // the modal owns every click while open
}

registry_editor_char :: proc(a: ^App, s: string) -> bool {
	r := &a.atlas.reg
	if !r.open do return false
	if a.atlas.focus == .Registry_Name && field_insert(&r.name, s) {
		r.error = .None
		r.confirm = false
	}
	return true
}

registry_editor_key :: proc(a: ^App, vk: u32) -> bool {
	r := &a.atlas.reg
	if !r.open do return false
	switch vk {
	case win.VK_ESCAPE:
		registry_editor_close(a)
		return true
	case win.VK_RETURN:
		registry_editor_save(a)
		return true
	}
	if a.atlas.focus == .Registry_Name {
		_, changed := field_key(a, &r.name, vk)
		if changed {
			r.error = .None
			r.confirm = false
		}
	}
	return true // swallow editor shortcuts while the modal is open
}

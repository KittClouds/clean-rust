package main

// --bench <out.json> [--bench-blocks N]: drives the real window, renderer and editor
// through a scripted session on a generated note and writes measured timings.
// Presentation is immediate (no vblank wait) so timings are CPU + GPU submit cost.

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"
import win "core:sys/windows"
import core "../core"
import gx "../gfx"

@(private = "file")
NAMES := [8]string{"Mara", "Port Saline", "Verdant Reach", "Lantern Guild", "Tidewar", "Accord", "Beacon Spire", "Iven Hollow"}
@(private = "file")
KINDS := [8]core.Entity_Kind{.Character, .Location, .Location, .Faction, .Event, .Concept, .Location, .NPC}

@(private = "file")
Series :: struct {
	us: [dynamic]f64,
}

@(private = "file")
series_stats :: proc(s: ^Series) -> (p50, p99, max_v: f64) {
	if len(s.us) == 0 do return
	slice.sort(s.us[:])
	n := len(s.us)
	p50 = s.us[n / 2]
	p99 = s.us[min(n - 1, n * 99 / 100)]
	max_v = s.us[n - 1]
	return
}

@(private = "file")
generate :: proc(blocks: int) -> string {
	sb := strings.builder_make()
	for i in 0 ..< blocks {
		switch {
		case i % 40 == 0:
			fmt.sbprintf(&sb, "## Section %d\n\n", i / 40 + 1)
		case i % 97 == 13:
			fmt.sbprintf(&sb, "```odin\nproc_%d :: proc() -> int {{ return %d }}\n```\n\n", i, i)
		case i % 11 == 5:
			fmt.sbprintf(&sb, "- Item %d mentions %s near **%s**\n- Second item with `code_%d`\n\n", i, NAMES[i % 8], NAMES[(i + 3) % 8], i)
		case i % 29 == 7:
			fmt.sbprintf(&sb, "> A quoted line about %s and the *tide* at block %d.\n\n", NAMES[(i + 1) % 8], i)
		case:
			fmt.sbprintf(&sb, "Paragraph %d. %s walked from %s toward the %s while the *wind* turned; the [chart](https://example.org/%d) said nothing of the %s, and the crew kept counting the lanterns along the quay until the bell rang twice.\n\n",
				i, NAMES[i % 8], NAMES[(i + 1) % 8], NAMES[(i + 6) % 8], i, NAMES[(i + 4) % 8])
		}
	}
	return strings.to_string(sb)
}

@(private = "file")
frame :: proc(a: ^App) -> f64 {
	t0 := time.tick_now()
	paint(a)
	free_all(context.temp_allocator)
	return time.duration_microseconds(time.tick_since(t0))
}

@(private = "file")
Key_Op :: enum { Type_X, Enter, Backspace }

@(private = "file")
key :: proc(a: ^App, op: Key_Op) -> f64 {
	t := time.tick_now()
	switch op {
	case .Type_X:    core.editor_insert_text(&a.ed, "x")
	case .Enter:     core.editor_enter(&a.ed, false)
	case .Backspace: core.editor_backspace(&a.ed, false)
	}
	after_edit(a)
	paint(a)
	free_all(context.temp_allocator)
	return time.duration_microseconds(time.tick_since(t))
}

run_bench :: proc(a: ^App, out_path: string, blocks: int) -> bool {
	md := generate(blocks)
	defer delete(md)
	for name, i in NAMES do core.registry_put(&a.ws.registry, KINDS[i], name, "")

	t := time.tick_now()
	core.editor_load(&a.ed, md)
	parse_us := time.duration_microseconds(time.tick_since(t))
	a.lease = core.Document_Lease{rel = "bench.md", revision = 1, valid = true}

	t = time.tick_now()
	out := core.editor_markdown(&a.ed, context.temp_allocator)
	export_us := time.duration_microseconds(time.tick_since(t))
	export_bytes := len(out)

	t = time.tick_now()
	project_entities(a)
	project_us := time.duration_microseconds(time.tick_since(t))
	spans := len(a.ed.highlights.layers[.Semantic])
	free_all(context.temp_allocator)

	r0 := a.view.relayouts
	cold_us := frame(a)
	cold_layouts := a.view.relayouts - r0

	// warm repaint: nothing changed
	warm: Series
	defer delete(warm.us)
	r0 = a.view.relayouts
	for _ in 0 ..< 300 do append(&warm.us, frame(a))
	warm_layouts := a.view.relayouts - r0

	// scroll through the note
	scroll: Series
	defer delete(scroll.us)
	r0 = a.view.relayouts
	a.view.scroll = 0
	for _ in 0 ..< 600 {
		a.view.scroll = min(a.view.scroll + 53, max(a.view.content_h - a.view.vh, 0))
		append(&scroll.us, frame(a))
	}
	scroll_layouts := a.view.relayouts - r0

	// typing in the middle of the note
	mid := len(a.ed.doc.blocks) / 2
	for mid < len(a.ed.doc.blocks) - 1 && a.ed.doc.blocks[mid].kind != .Paragraph do mid += 1
	end := len(a.ed.doc.blocks[mid].text)
	core.editor_set_selection(&a.ed, core.Selection{{mid, end}, {mid, end}})
	ensure_caret_visible(a)
	frame(a)
	typing, t_edit, t_project, t_layout, t_paint: Series
	defer delete(typing.us)
	defer delete(t_edit.us)
	defer delete(t_project.us)
	defer delete(t_layout.us)
	defer delete(t_paint.us)
	r0 = a.view.relayouts
	text := " and then Mara looked back at the harbor once more"
	keys := 0
	for _ in 0 ..< 4 {
		for c in text {
			buf: [4]u8
			buf[0] = u8(c)
			t = time.tick_now()
			core.editor_insert_text(&a.ed, string(buf[:1]))
			t1 := time.tick_now()
			drain_events(a)
			if a.ed.highlights.stale do project_entities(a)
			t2 := time.tick_now()
			ensure_caret_visible(a)
			t3 := time.tick_now()
			paint(a)
			free_all(context.temp_allocator)
			t4 := time.tick_now()
			append(&typing.us, time.duration_microseconds(time.tick_diff(t, t4)))
			append(&t_edit.us, time.duration_microseconds(time.tick_diff(t, t1)))
			append(&t_project.us, time.duration_microseconds(time.tick_diff(t1, t2)))
			append(&t_layout.us, time.duration_microseconds(time.tick_diff(t2, t3)))
			append(&t_paint.us, time.duration_microseconds(time.tick_diff(t3, t4)))
			keys += 1
		}
	}
	typing_layouts := a.view.relayouts - r0

	// selection drag repaint (no text change)
	sel: Series
	defer delete(sel.us)
	r0 = a.view.relayouts
	for k in 0 ..< 200 {
		b := &a.ed.doc.blocks[mid]
		core.editor_set_selection(&a.ed, core.Selection{{mid, 0}, {mid, min(k * 3, len(b.text))}})
		append(&sel.us, frame(a))
	}
	sel_layouts := a.view.relayouts - r0

	// structural editing: split a paragraph, type, delete, merge back (each op opens an undo group)
	structural: Series
	defer delete(structural.us)
	r0 = a.view.relayouts
	for k in 0 ..< 50 {
		b := &a.ed.doc.blocks[mid]
		core.editor_set_selection(&a.ed, core.Selection{{mid, len(b.text) / 2}, {mid, len(b.text) / 2}})
		append(&structural.us, key(a, .Enter))
		append(&structural.us, key(a, .Type_X))
		append(&structural.us, key(a, .Backspace))
		append(&structural.us, key(a, .Backspace))
		_ = k
	}
	structural_layouts := a.view.relayouts - r0
	structural_blocks_ok := len(a.ed.doc.blocks)

	// click-then-type: caret moves to another visible paragraph before every keystroke
	clicktype: Series
	defer delete(clicktype.us)
	for k in 0 ..< 100 {
		bi := mid - 6 + (k % 12)
		for bi > 0 && a.ed.doc.blocks[bi].kind != .Paragraph do bi -= 1
		e := len(a.ed.doc.blocks[bi].text)
		core.editor_set_selection(&a.ed, core.Selection{{bi, e}, {bi, e}})
		append(&clicktype.us, key(a, .Type_X))
	}
	history_entries := len(a.ed.history.undo)
	history_bytes := a.ed.history.bytes

	// incremental state must equal a from-scratch recompute
	view_mismatches := view_verify(a)
	paint_mismatches := core.registry_verify_projection(&a.ws.registry, &a.ed, &a.paint_scratch)
	view_rebuilds, view_splices := a.view.rebuilds, a.view.splices

	// highlight mode switch re-styles every block (expected full relayout)
	a.ed.highlights.mode = .Vivid
	a.paint_gen += 1
	r0 = a.view.relayouts
	vivid_us := frame(a)
	vivid_layouts := a.view.relayouts - r0

	// undo all typing
	t = time.tick_now()
	undos := 0
	for core.editor_undo(&a.ed) {
		undos += 1
		if undos > 1000 do break
	}
	after_edit(a)
	undo_us := time.duration_microseconds(time.tick_since(t))

	pmc: win.PROCESS_MEMORY_COUNTERS
	pmc.cb = size_of(pmc)
	win.GetProcessMemoryInfo(win.GetCurrentProcess(), &pmc, size_of(pmc))

	wp50, wp99, wmax := series_stats(&warm)
	sp50, sp99, smax := series_stats(&scroll)
	tp50, tp99, tmax := series_stats(&typing)
	lp50, lp99, lmax := series_stats(&sel)
	ep50, ep99, _ := series_stats(&t_edit)
	pp50, pp99, _ := series_stats(&t_project)
	yp50, yp99, _ := series_stats(&t_layout)
	fp50, fp99, _ := series_stats(&t_paint)
	xp50, xp99, xmax := series_stats(&structural)
	cp50, cp99, cmax := series_stats(&clicktype)
	sb := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&sb, `{{
  "schema": "seekertype.bench.v3",
  "blocks": %d,
  "markdown_bytes": %d,
  "dpi": %.0f,
  "viewport_dip": [%.0f, %.0f],
  "parse_us": %.1f,
  "export_us": %.1f,
  "export_bytes": %d,
  "entity_projection_us": %.1f,
  "entity_spans": %d,
  "cold_frame_us": %.1f,
  "cold_layouts": %d,
  "warm_frames": %d, "warm_p50_us": %.1f, "warm_p99_us": %.1f, "warm_max_us": %.1f, "warm_layouts": %d,
  "scroll_frames": %d, "scroll_p50_us": %.1f, "scroll_p99_us": %.1f, "scroll_max_us": %.1f, "scroll_layouts": %d,
  "typing_keys": %d, "typing_p50_us": %.1f, "typing_p99_us": %.1f, "typing_max_us": %.1f, "typing_layouts": %d,
  "typing_phase_p50_us": {{"edit": %.1f, "project": %.1f, "layout": %.1f, "paint": %.1f}},
  "typing_phase_p99_us": {{"edit": %.1f, "project": %.1f, "layout": %.1f, "paint": %.1f}},
  "selection_frames": %d, "selection_p50_us": %.1f, "selection_p99_us": %.1f, "selection_max_us": %.1f, "selection_layouts": %d,
  "structural_keys": %d, "structural_p50_us": %.1f, "structural_p99_us": %.1f, "structural_max_us": %.1f, "structural_layouts": %d, "structural_blocks_after": %d,
  "clicktype_keys": %d, "clicktype_p50_us": %.1f, "clicktype_p99_us": %.1f, "clicktype_max_us": %.1f,
  "history_entries": %d, "history_bytes": %d,
  "verify_view_mismatches": %d, "verify_paint_mismatches": %d, "view_rebuilds": %d, "view_splices": %d,
  "vivid_switch_us": %.1f, "vivid_switch_layouts": %d,
  "undo_steps": %d, "undo_total_us": %.1f,
  "peak_working_set_bytes": %d,
  "note": "immediate present (no vblank wait); timings include layout, D2D command recording and EndDraw submit"
}}
`, len(a.ed.doc.blocks), len(md), a.gfx.dpi, a.view.vw, a.view.vh, parse_us, export_us, export_bytes, project_us, spans,
		cold_us, cold_layouts,
		len(warm.us), wp50, wp99, wmax, warm_layouts,
		len(scroll.us), sp50, sp99, smax, scroll_layouts,
		keys, tp50, tp99, tmax, typing_layouts,
		ep50, pp50, yp50, fp50,
		ep99, pp99, yp99, fp99,
		len(sel.us), lp50, lp99, lmax, sel_layouts,
		len(structural.us), xp50, xp99, xmax, structural_layouts, structural_blocks_ok,
		len(clicktype.us), cp50, cp99, cmax,
		history_entries, history_bytes,
		view_mismatches, paint_mismatches, view_rebuilds, view_splices,
		vivid_us, vivid_layouts,
		undos, undo_us,
		pmc.PeakWorkingSetSize)
	_ = gx.Font_Role.Body
	return os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb)) == nil
}

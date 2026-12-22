package main

// Atlas control: the R08 "native authority" page, rebuilt on the Odin backend.
//
//   OVERVIEW  what the workspace holds and what to do next
//   PIPELINE  the native route (ingest → story → proposer → scene → PHXG2) and its receipts
//   REVIEW    candidate relations (submitted to Pharos quarantine on decision); accept / reject / defer / undo, publish
//   HISTORY   the published generation, its lineage and the durable decision ledger
//
// A context inspector sits on the right when the dock is wide enough. Keys while the page
// has focus: 1-4 sections, ←→ step; in Review ↑↓ select, A R D U decide, P publish, Esc.

import "core:fmt"
import "core:strings"
import "core:time"
import win "core:sys/windows"
import gx "../gfx"
import sc "../scene"
import be "../backend"
import md "../models"

Ctl_Section :: enum u8 {Overview, Pipeline, Review, History}
CTL_SECTION_NAMES := [Ctl_Section]string{.Overview = "OVERVIEW", .Pipeline = "PIPELINE", .Review = "REVIEW", .History = "HISTORY"}

// R08 atlas-control palette
PAGE_BG      :: 0x101413
NAV_BG       :: 0x101816
CARD_BG      :: 0x181d1b
CARD_RAISED  :: 0x1d2421
CARD_HOVER   :: 0x1b2421
SEL_BORDER   :: 0x2f6758
READY        :: 0x57e2bb
WAITING      :: 0x77817e
ATTENTION    :: 0xf0b45d
BLOCKED      :: 0xeb776f
BLUE         :: 0x7fb7ff
ERR_BG       :: 0x251a18
ERR_BORDER   :: 0x683e39
ERR_TEXT     :: 0xd7aaa5

NAV_W               :: 184
NAV_COMPACT_H       :: 48
INSPECTOR_W         :: 300
INSPECTOR_BREAKPOINT :: 1120
NAV_RAIL_BREAKPOINT :: 840
REVIEW_ROW_H        :: 58
LEDGER_ROW_H        :: 44

Build_State :: enum u8 {Empty, Running, Current, Stale, Failed}
BUILD_LABEL := [Build_State]string{.Empty = "EMPTY", .Running = "RUNNING", .Current = "CURRENT", .Stale = "STALE", .Failed = "FAILED"}
BUILD_TONE := [Build_State]u32{.Empty = WAITING, .Running = ATTENTION, .Current = READY, .Stale = BLUE, .Failed = BLOCKED}

@(private = "file")
build_state :: proc(a: ^App) -> Build_State {
	u := &a.atlas
	switch {
	case u.worker_busy: return .Running
	case u.error != "": return .Failed
	case len(a.ws.notes) == 0 || !u.ready: return .Empty
	case be.backend_needs_refresh(&a.backend): return .Stale
	}
	return .Current
}

@(private = "file")
headline :: proc(a: ^App, buf: []u8) -> (title, guidance: string) {
	r := &a.backend.review
	switch build_state(a) {
	case .Empty:   return "No notes yet", "Create or open a note; the atlas builds from every note in the workspace."
	case .Running: return "Building the atlas", "Pharos is ingesting the latest revision. The previous generation stays live until this one publishes."
	case .Failed:  return "The last build stopped", a.atlas.error
	case .Stale:   return "Changes are waiting", "Run the pipeline to publish the latest revision."
	case .Current:
	}
	if r.open > 0 do return fmt.bprintf(buf, "%d relations wait for review", r.open), "Review the candidate relations, then publish your decisions to make them authority."
	if r.staged > 0 do return fmt.bprintf(buf, "%d decisions staged", r.staged), "Publish reviewed decisions to write them into the Pharos graph."
	return "The atlas is current", "Every candidate relation has a published decision."
}

// ------------------------------------------------------------------ drawing helpers

fit :: proc(g: ^gx.Gfx, role: gx.Font_Role, s: string, w: f32) -> string {
	tw, _ := gx.measure_text(g, role, s)
	if tw <= w || len(s) == 0 do return s
	lo, hi := 0, len(s)
	for lo < hi {
		mid := (lo + hi + 1) / 2
		for mid > 0 && mid < len(s) && (s[mid] & 0xC0) == 0x80 do mid -= 1
		cand := strings.concatenate({s[:mid], "…"}, context.temp_allocator)
		cw, _ := gx.measure_text(g, role, cand)
		if cw <= w {
			if mid == lo do break
			lo = mid
		} else {
			hi = mid - 1
		}
	}
	return strings.concatenate({s[:lo], "…"}, context.temp_allocator)
}

text1 :: proc(g: ^gx.Gfx, role: gx.Font_Role, s: string, x, y, w: f32, c: u32) -> f32 {
	t := fit(g, role, s, w)
	return gx.draw_text(g, role, t, x, y, c)
}

@(private = "file")
kicker :: proc(g: ^gx.Gfx, s: string, x, y: f32, c: u32) {
	gx.draw_text(g, .UI_Small, s, x, y, c)
}

@(private = "file")
panel :: proc(g: ^gx.Gfx, x, y, w, h: f32, bg: u32 = CARD_BG, border: u32 = BORDER) {
	gx.fill_round(g, x, y, w, h, 8, bg)
	gx.stroke_round(g, x, y, w, h, 8, 1, border)
}

badge :: proc(g: ^gx.Gfx, s: string, right, y: f32, tone: u32) -> f32 {
	tw, th := gx.measure_text(g, .UI_Small, s)
	bw := tw + 18
	x := right - bw
	gx.fill_round(g, x, y, bw, 22, 11, 0x151a18)
	gx.stroke_round(g, x, y, bw, 22, 11, 1, tone)
	gx.draw_text(g, .UI_Small, s, x + 9, y + (22 - th) / 2, tone)
	return bw
}

// Pill button; disabled buttons draw muted and add no zone. Returns its width.
pill :: proc(a: ^App, id: Zone_Id, label: string, x, y: f32, primary, enabled: bool, param := 0, h: f32 = 26, tone: u32 = READY) -> f32 {
	g := &a.gfx
	tw, th := gx.measure_text(g, .UI_Bold, label)
	bw := tw + 22
	if !enabled {
		gx.stroke_round(g, x, y, bw, h, 6, 1, BORDER)
		gx.draw_text(g, .UI_Bold, label, x + 11, y + (h - th) / 2, WAITING)
		return bw
	}
	add_zone(a, id, x, y, bw, h, param)
	hot := hovered(a, id, param)
	if primary {
		gx.fill_round(g, x, y, bw, h, 6, tone, hot ? 1 : 0.88)
		gx.draw_text(g, .UI_Bold, label, x + 11, y + (h - th) / 2, 0x07120f)
	} else {
		gx.fill_round(g, x, y, bw, h, 6, hot ? 0x26302d : CARD_RAISED)
		gx.stroke_round(g, x, y, bw, h, 6, 1, hot ? tone : BORDER)
		gx.draw_text(g, .UI_Bold, label, x + 11, y + (h - th) / 2, hot ? tone : TEXT)
	}
	return bw
}

pill_width :: proc(g: ^gx.Gfx, label: string) -> f32 {
	tw, _ := gx.measure_text(g, .UI_Bold, label)
	return tw + 22
}

// R08 summary card: kicker, large value, muted detail.
@(private = "file")
summary :: proc(g: ^gx.Gfx, x, y, w: f32, label, value, detail: string, tone: u32) {
	panel(g, x, y, w, 104)
	kicker(g, label, x + 16, y + 14, tone)
	text1(g, .H4, value, x + 16, y + 36, w - 32, TEXT)
	text1(g, .UI_Small, detail, x + 16, y + 72, w - 32, TEXT_MUTED)
}

@(private = "file")
metric :: proc(g: ^gx.Gfx, x, y, w: f32, label, value: string, tone: u32) {
	panel(g, x, y, w, 66)
	kicker(g, label, x + 12, y + 10, tone)
	text1(g, .H5, value, x + 12, y + 32, w - 24, TEXT)
}

@(private = "file")
kv :: proc(g: ^gx.Gfx, x, y, w: f32, k, v: string, vc: u32 = TEXT) {
	gx.draw_text(g, .UI_Small, k, x, y, TEXT_MUTED)
	kw, _ := gx.measure_text(g, .UI_Small, k)
	vv := fit(g, .UI_Mono, v, w - kw - 12)
	vw, _ := gx.measure_text(g, .UI_Mono, vv)
	gx.draw_text(g, .UI_Mono, vv, x + w - vw, y, vc)
}

@(private = "file")
grid_cols :: proc(w: f32, want: int, min_w: f32) -> (cols: int, cw: f32) {
	cols = clamp(int((w + 12) / (min_w + 12)), 1, want)
	cw = (w - f32(cols - 1) * 12) / f32(cols)
	return
}

@(private = "file")
current_note :: proc(a: ^App) -> int {
	if a.note < 0 || a.note >= len(a.ws.notes) do return -1
	rel := a.ws.notes[a.note].rel
	for n, i in a.backend.notes do if n.rel == rel do return i
	return -1
}

@(private = "file")
pair_label :: proc(b: ^be.Backend, cd: be.Review_Candidate) -> string {
	return fmt.tprintf("%s  →  %s", b.entities[cd.a].surface, b.entities[cd.c].surface)
}

@(private = "file")
selected_candidate :: proc(a: ^App) -> int {
	r := &a.backend.review
	if a.atlas.review_sel == 0 do return -1
	ix, ok := r.by_key[a.atlas.review_sel]
	return ok ? ix : -1
}

@(private = "file")
state_badge_text :: proc(cd: be.Review_Candidate) -> (string, u32) {
	if cd.published {
		#partial switch cd.state {
		case .Accepted: return "ACCEPTED / PUBLISHED", READY
		case .Rejected: return "REJECTED / PUBLISHED", BLOCKED
		}
	}
	if cd.fit == .Preserved {
		switch cd.state {
		case .Accepted: return "ACCEPTED / PRESERVED", READY
		case .Rejected: return "REJECTED / PRESERVED", BLOCKED
		case .Deferred: return "DEFERRED / PRESERVED", WAITING
		case .Open:
		}
	}
	switch cd.state {
	case .Open:     return "OPEN", ATTENTION
	case .Accepted: return "ACCEPTED", READY
	case .Rejected: return "REJECTED", BLOCKED
	case .Deferred: return "DEFERRED", WAITING
	}
	return "OPEN", ATTENTION
}

// ------------------------------------------------------------------ page

paint_control :: proc(a: ^App, x, y, w, h: f32) {
	g := &a.gfx
	u := &a.atlas
	u.body_rect = {x, y, w, h}
	if a.backend.review.stale && u.ready && !u.worker_busy do atlas_refresh_async(a) // catch the list up
	add_zone(a, .Ctl_Body, x, y, w, h)
	gx.fill_rect(g, x, y, w, h, PAGE_BG)
	// a faint teal wash in the top-left corner (R08's 145° gradient from 0x08231d)
	gx.fill_rect(g, x, y, w, min(h, 140), 0x08231d, 0.35)
	gx.fill_rect(g, x, y + 140, w, min(h, 140), 0x08231d, 0.12)
	gx.clip_push(g, x, y, w, h)
	defer gx.clip_pop(g)

	compact := w < NAV_RAIL_BREAKPOINT
	show_inspector := w >= INSPECTOR_BREAKPOINT
	cx, cy, cw, ch := x, y, w, h
	if compact {
		paint_ctl_nav(a, x, y, w, NAV_COMPACT_H, true)
		cy += NAV_COMPACT_H
		ch -= NAV_COMPACT_H
	} else {
		paint_ctl_nav(a, x, y, NAV_W, h, false)
		cx += NAV_W
		cw -= NAV_W
	}
	if show_inspector && !compact {
		cw -= INSPECTOR_W
		paint_ctl_inspector(a, cx + cw, cy, INSPECTOR_W, ch)
	}
	u.ctl_rect = {cx, cy, cw, ch}
	gx.clip_push(g, cx, cy, cw, ch)
	switch u.section {
	case .Overview: paint_overview(a, cx, cy, cw, ch)
	case .Pipeline: paint_pipeline(a, cx, cy, cw, ch)
	case .Review:   paint_review(a, cx, cy, cw, ch)
	case .History:  paint_history(a, cx, cy, cw, ch)
	}
	gx.clip_pop(g)
	if u.focus == .Control {
		gx.stroke_round(g, cx + 1, cy + 1, cw - 2, ch - 2, 4, 1, SEL_BORDER, 0.6)
	}
}

@(private = "file")
paint_ctl_nav :: proc(a: ^App, x, y, w, h: f32, compact: bool) {
	g := &a.gfx
	u := &a.atlas
	gx.fill_rect(g, x, y, w, h, NAV_BG)
	if compact {
		gx.fill_rect(g, x, y + h - 1, w, 1, BORDER)
		iw := (w - 24 - 3 * 4) / 4
		for s, i in Ctl_Section {
			ix := x + 12 + f32(i) * (iw + 4)
			sel := u.section == s
			add_zone(a, .Ctl_Section, ix, y + 8, iw, h - 16, int(s))
			if sel {
				gx.fill_round(g, ix, y + 8, iw, h - 16, 6, ACCENT_DIM)
				gx.stroke_round(g, ix, y + 8, iw, h - 16, 6, 1, SEL_BORDER)
			} else if hovered(a, .Ctl_Section, int(s)) {
				gx.fill_round(g, ix, y + 8, iw, h - 16, 6, CARD_HOVER)
			}
			tw, th := gx.measure_text(g, .UI_Small, CTL_SECTION_NAMES[s])
			gx.draw_text(g, .UI_Small, CTL_SECTION_NAMES[s], ix + (iw - tw) / 2, y + (h - th) / 2, sel ? TEXT : TEXT_MUTED)
		}
		return
	}
	gx.fill_rect(g, x + w - 1, y, 1, h, BORDER)
	kicker(g, "ATLAS CONTROL", x + 14, y + 16, ACCENT)
	gx.draw_text(g, .UI_Small, "Native authority", x + 14, y + 34, TEXT_MUTED)
	iy := y + 66
	for s in Ctl_Section {
		sel := u.section == s
		add_zone(a, .Ctl_Section, x + 10, iy, w - 20, 34, int(s))
		if sel {
			gx.fill_round(g, x + 10, iy, w - 20, 34, 6, ACCENT_DIM)
			gx.stroke_round(g, x + 10, iy, w - 20, 34, 6, 1, SEL_BORDER)
		} else if hovered(a, .Ctl_Section, int(s)) {
			gx.fill_round(g, x + 10, iy, w - 20, 34, 6, CARD_HOVER)
		}
		_, th := gx.measure_text(g, .UI, CTL_SECTION_NAMES[s])
		gx.draw_text(g, .UI, CTL_SECTION_NAMES[s], x + 22, iy + (34 - th) / 2, sel ? TEXT : TEXT_MUTED)
		if s == .Review && a.backend.review.open > 0 {
			nb: [16]u8
			badge(g, fmt.bprintf(nb[:], "%d", a.backend.review.open), x + w - 18, iy + 6, ATTENTION)
		}
		iy += 38
	}
	if h > 260 do gx.draw_text(g, .UI_Small, "1–4 navigate  ·  ←→ sections", x + 14, y + h - 28, 0x66716d)
}

// Header shared by the sections: kicker, title, guidance; returns the y below it.
@(private = "file")
section_head :: proc(a: ^App, x, y, w: f32, kick: string, tone: u32, title, guidance: string, right_w: f32) -> f32 {
	g := &a.gfx
	kicker(g, kick, x, y, tone)
	text1(g, .H2, title, x, y + 18, w - right_w - 16, TEXT)
	_ = gx.draw_text(g, .UI, guidance, x, y + 56, TEXT_MUTED, 1, min(w - right_w - 16, 680))
	l := gx.gfx_label(g, .UI, guidance, min(w - right_w - 16, 680))
	return y + 56 + l.h + 20
}

@(private = "file")
action_row :: proc(a: ^App, right, y: f32) -> f32 {
	g := &a.gfx
	st := build_state(a)
	rx := right
	label := st == .Running ? "PIPELINE RUNNING" : "RUN PIPELINE"
	rx -= pill_width(g, label)
	pill(a, .Ctl_Run, label, rx, y, true, st != .Running && len(a.ws.notes) > 0)
	rx -= 10
	rx -= badge(g, BUILD_LABEL[st], rx, y + 2, BUILD_TONE[st])
	return right - rx
}

@(private = "file")
scroll_area :: proc(a: ^App, total, view_h: f32) -> f32 {
	u := &a.atlas
	u.ctl_scroll[u.section] = clamp(u.ctl_scroll[u.section], 0, max(total - view_h, 0))
	return u.ctl_scroll[u.section]
}

// ------------------------------------------------------------------ OVERVIEW

@(private = "file")
paint_overview :: proc(a: ^App, x, y, w, h: f32) {
	g := &a.gfx
	u := &a.atlas
	b := &a.backend
	r := &b.review
	st := &b.stats
	pad: f32 = 22
	scroll := scroll_area(a, u.ctl_total, h)
	px, py, pw := x + pad, y + pad - scroll, w - pad * 2
	hb: [96]u8
	title, guidance := headline(a, hb[:])
	aw := action_row(a, px + pw, py + 18)
	py = section_head(a, px, py, pw, "CURRENT WORKSPACE", READY, title, guidance, aw)
	if u.error != "" {
		panel(g, px, py, pw, 64, ERR_BG, ERR_BORDER)
		kicker(g, "WHY IT STOPPED", px + 16, py + 12, BLOCKED)
		text1(g, .UI, u.error, px + 16, py + 34, pw - 32, ERR_TEXT)
		py += 76
	}
	cols, cw := grid_cols(pw, 3, 210)
	b1, b2: [128]u8
	cards: [10]struct {label, value, detail: string, tone: u32}
	ni := current_note(a)
	if ni >= 0 {
		n := b.notes[ni]
		cards[0] = {"SOURCE", fmt.bprintf(b1[:], "%s · r%d", n.title, n.rev), fmt.tprintf("%d bytes · %d notes in the workspace", n.bytes, len(b.notes)), READY}
	} else {
		cards[0] = {"SOURCE", "No active note", fmt.tprintf("%d notes in the workspace", len(b.notes)), WAITING}
	}
	cards[1] = {"IDENTITIES", fmt.tprintf("%d", be.backend_active_entities(b)), fmt.tprintf("%d user tagged · %d found by NER", len(a.ws.registry.entities) - found_only_count(a), found_count(a)), BLUE}
	cards[2] = {"GRAPH", fmt.tprintf("%d / %d", st.live_nodes, st.live_edges), "nodes / edges in the published cohort", BUILD_TONE[build_state(a)]}
	cards[3] = {"REVIEW", fmt.tprintf("%d", r.open), fmt.tprintf("candidate relations waiting · %d staged", r.staged), r.open > 0 ? ATTENTION : READY}
	cards[4] = {"LIVE GENERATION", u.ready ? fmt.tprintf("G%d", st.meta.cohort_id) : "NONE", u.ready ? "current process authority" : "nothing published yet", BLUE}
	cards[5] = {"SOURCE TABLE", fmt.tprintf("%d revisions", st.revisions), fmt.tprintf("%.1f KiB arena · Pharos substrate", f64(st.arena_bytes) / 1024), st.revisions > 0 ? READY : ATTENTION}
	cards[6] = {"WORKSPACE", a.ws.root, "SeekerType notes and the .seekertype ledger", BLUE}
	cards[7] = {"PUBLISHED DECISIONS", fmt.tprintf("%d", r.published), fmt.tprintf("%d accepted relations in the graph", be.backend_review_accepted(b)), r.published > 0 ? READY : WAITING}
	cards[8] = {"SEARCH INDEX", b.bridge_ok ? fmt.tprintf("#%d", b.bridge_cohort) : "NOT BUILT", fmt.tprintf("syve-bridge lexical + Jina v5 semantic · %d paragraphs", a.mui.paragraphs), b.bridge_ok ? READY : WAITING}
	_ = b2
	mm := a.mui.mem
	cards[9] = {"MEMORY AUTHORITY", mm.ready ? fmt.tprintf("%d records", mm.records) : "NOT OPEN", mm.error != "" ? mm.error : "orraea-memory store · .seekertype/memory · current note revisions", mm.error != "" ? ATTENTION : mm.ready ? READY : WAITING}
	for c, i in cards {
		cx := px + f32(i % cols) * (cw + 12)
		cy := py + f32(i / cols) * (104 + 12)
		summary(g, cx, cy, cw, c.label, c.value, c.detail, c.tone)
	}
	py += f32((len(cards) + cols - 1) / cols) * 116
	if r.corrupt != "" {
		panel(g, px, py, pw, 64, ERR_BG, ERR_BORDER)
		kicker(g, "REVIEW LEDGER BLOCKED", px + 16, py + 12, BLOCKED)
		text1(g, .UI, r.corrupt, px + 16, py + 34, pw - 32, ERR_TEXT)
		py += 76
	}
	u.ctl_total = py + scroll - y + pad
}

// ------------------------------------------------------------------ PIPELINE

@(private = "file")
paint_pipeline :: proc(a: ^App, x, y, w, h: f32) {
	g := &a.gfx
	u := &a.atlas
	b := &a.backend
	r := &b.review
	st := &b.stats
	pad: f32 = 22
	scroll := scroll_area(a, u.ctl_total, h)
	px, py, pw := x + pad, y + pad - scroll, w - pad * 2
	aw := action_row(a, px + pw, py + 18)
	py = section_head(a, px, py, pw, "VERIFIED NATIVE ROUTE", READY, "Build this workspace",
		"Dynamic NER (crystallis-ner) on the active note, then Pharos ingest, Story, the candidate proposer, scene compile and PHXG2 publication. Build graph runs it; R runs the route again without NER.", aw)

	// five stages
	Stage :: struct {name, value, detail: string, tone: u32}
	have := u.ready
	stages := [5]Stage{
		{"NOTE", fmt.tprintf("%d notes", len(b.notes)), fmt.tprintf("%d revisions", st.revisions), len(b.notes) > 0 ? READY : WAITING},
		{"ENTITIES", fmt.tprintf("%d tagged", be.backend_active_entities(b)), fmt.tprintf("%d mentions", b.active_mentions), be.backend_active_entities(b) > 0 ? READY : WAITING},
		{"GRAPH", fmt.tprintf("%d nodes", st.live_nodes), fmt.tprintf("%d edges", st.live_edges), have ? READY : WAITING},
		{"REVIEW", fmt.tprintf("%d open", r.open), fmt.tprintf("%d staged · %d published", r.staged, r.published), r.corrupt != "" ? BLOCKED : (r.open > 0 ? ATTENTION : (have ? READY : WAITING))},
		{"LIVE", have ? fmt.tprintf("G%d", st.meta.cohort_id) : "NONE", fmt.tprintf("archive slot %s", u.slot == 0 ? "a" : "b"), have ? READY : WAITING},
	}
	scols, sw := grid_cols(pw, 5, 120)
	for s, i in stages {
		sx := px + f32(i % scols) * (sw + 12)
		sy := py + f32(i / scols) * (98 + 12)
		panel(g, sx, sy, sw, 98)
		gx.fill_circle(g, sx + 22, sy + 22, 10, 0x26302d)
		nb: [4]u8
		num := fmt.bprintf(nb[:], "%d", i + 1)
		nw, nh := gx.measure_text(g, .UI_Small, num)
		gx.draw_text(g, .UI_Small, num, sx + 22 - nw / 2, sy + 22 - nh / 2, s.tone)
		gx.fill_circle(g, sx + sw - 18, sy + 22, 4, s.tone)
		text1(g, .UI_Bold, s.name, sx + 12, sy + 40, sw - 24, TEXT)
		text1(g, .UI, s.value, sx + 12, sy + 58, sw - 24, s.tone)
		text1(g, .UI_Small, s.detail, sx + 12, sy + 77, sw - 24, TEXT_MUTED)
	}
	py += f32((len(stages) + scols - 1) / scols) * 110 + 6

	// runtime lanes
	Lane :: struct {label, value: string, ready: bool, note: string}
	mu := &a.mui
	mm := a.mui.mem
	path_name := [md.Engine_Path]string{.None = "not loaded", .Gpu = "CUDA", .Cpu = "AVX2 CPU"}
	model_note := proc(mu: ^Model_UI, ms: f64, p: md.Engine_Path, names: [md.Engine_Path]string) -> string {
		switch {
		case mu.disabled: return "off · started with --no-models"
		case mu.state == .Failed: return mu.error
		case mu.state == .Ready: return fmt.tprintf("resident · %s%s · loaded in %.0f ms", names[p], len(mu.device) > 0 && p == .Gpu ? fmt.tprintf(" (%s)", mu.device) : "", ms)
		}
		return "warming"
	}
	ner_value := "crystallis-ner · GLiNER 2.5 Small Q8-Q8V"
	if mu.last_ner_rel != "" do ner_value = fmt.tprintf("%s · last run %s: %d entities in %.0f ms", ner_value, mu.last_ner_rel, mu.last_ner.rows, mu.last_ner_ms)
	mem_value := "orraea-recall · lexical + numerical organs, RRF"
	if mm.ready do mem_value = fmt.tprintf("orraea-recall · last sync %d published, %d withdrawn, %d re-indexed in %.0f ms", mm.published, mm.withdrawn, mm.synced, mm.last_sync_ms)
	mem_note := "conversation memory waits on KAMMI chat (OpenRouter deferred)"
	if mm.last_recall_ms > 0 do mem_note = fmt.tprintf("last recall %d of %d in %.1f ms · %v · %s", mm.delivered, mm.discovered, mm.last_recall_ms, mm.completeness, mem_note)
	lanes := [7]Lane{
		{"DYNAMIC NER", ner_value, mu.state == .Ready, model_note(mu, mu.ner_load_ms, mu.ner_path, path_name)},
		{"EMBEDDER", fmt.tprintf("bionic-jina · Jina v5 Text Nano Q8_Row · %d paragraphs in %d notes", mu.paragraphs, mu.notes_indexed), mu.state == .Ready, model_note(mu, mu.jina_load_ms, mu.jina_path, path_name)},
		{"CANDIDATE PROPOSER", fmt.tprintf("%s → NLI adjudication", be.PROPOSER_NAME), true, be.PROPOSER_RUNTIME},
		{"RELATION NLI", nli_lane_value(a), mu.nli_status.ok, nli_lane_note(a)},
		{"NATIVE SCENE", "seeker_scene → PHXG2 → graph-render-v2", a.graph.engine_ok || !a.graph.gpu_failed, a.graph.gpu_failed ? a.graph.gpu_error : "available"},
		{"PHAROS INGEST", fmt.tprintf("pharos-ingest · cohort #%d", st.meta.cohort_id), st.error == .Ok, st.error == .Ok ? "available · frozen package" : fmt.tprintf("%v", st.error)},
		{"MEMORY RUNTIME", mem_value, mm.ready && mm.error == "", mem_note},
	}
	lcols, lw := grid_cols(pw, 2, 260)
	for l, i in lanes {
		lx := px + f32(i % lcols) * (lw + 12)
		ly := py + f32(i / lcols) * (90 + 12)
		panel(g, lx, ly, lw, 90, CARD_RAISED)
		kicker(g, l.label, lx + 16, ly + 14, l.ready ? READY : ATTENTION)
		text1(g, .UI, l.value, lx + 16, ly + 36, lw - 32, TEXT)
		text1(g, .UI_Small, l.note, lx + 16, ly + 60, lw - 32, TEXT_MUTED)
	}
	py += f32((len(lanes) + lcols - 1) / lcols) * 102 + 4

	// last verified receipt
	if u.ready {
		panel(g, px, py, pw, 116)
		kicker(g, "LAST VERIFIED RECEIPT", px + 16, py + 14, READY)
		gx.draw_text(g, .UI_Small, fmt.tprintf("Refresh #%d · incremental apply · %d dirty / %d untouched partitions", u.refreshes, st.dirty_parts, st.untouched_parts), px + 16, py + 32, TEXT_MUTED, 1, pw - 32)
		Rm :: struct {k: string, v: f64}
		rms := [6]Rm{{"TOTAL", u.refresh_ms}, {"APPLY", st.last_apply_ms}, {"STORY", st.last_story_ms}, {"PROPOSER", r.last_ms}, {"COMPILE", st.last_compile_ms}, {"ARCHIVE", st.last_archive_ms}}
		mcols, mw := grid_cols(pw - 32, 6, 90)
		for m, i in rms {
			if i >= mcols do break
			mx := px + 16 + f32(i) * (mw + 12)
			gx.fill_round(g, mx, py + 54, mw, 48, 6, CARD_RAISED)
			kicker(g, m.k, mx + 10, py + 60, READY)
			text1(g, .UI, fmt.tprintf("%.2f ms", m.v), mx + 10, py + 78, mw - 20, TEXT)
		}
		py += 128
	}
	if u.error != "" {
		panel(g, px, py, pw, 64, ERR_BG, ERR_BORDER)
		kicker(g, "FAILED · PREVIOUS GENERATION PRESERVED", px + 16, py + 12, BLOCKED)
		text1(g, .UI, u.error, px + 16, py + 34, pw - 32, ERR_TEXT)
		py += 76
	}

	// engine counters (the a002/a003 cards)
	kicker(g, "ENGINE COUNTERS", px, py + 6, BLUE)
	py += 28
	py += paint_engine_cards(a, px, py, pw)
	u.ctl_total = py + scroll - y + pad
}

// ------------------------------------------------------------------ REVIEW

@(private = "file")
paint_review :: proc(a: ^App, x, y, w, h: f32) {
	g := &a.gfx
	u := &a.atlas
	b := &a.backend
	r := &b.review
	pad: f32 = 22
	px, py, pw := x + pad, y + pad, w - pad * 2
	hb: [64]u8
	title := r.open == 0 ? "Review is clear" : fmt.bprintf(hb[:], "%d decisions waiting", r.open)
	pl := "PUBLISH REVIEWED"
	pwid := pill_width(g, pl)
	can_publish := r.staged > 0 && !u.worker_busy && r.corrupt == ""
	pill(a, .Ctl_Publish, pl, px + pw - pwid, py + 18, true, can_publish)
	py = section_head(a, px, py, pw, "DURABLE REVIEW", ATTENTION, title,
		"A decision submits the candidate to Pharos quarantine, outside accepted topology, until you publish.", pwid)
	if r.corrupt != "" {
		panel(g, px, py, pw, 56, ERR_BG, ERR_BORDER)
		kicker(g, "LEDGER BLOCKED", px + 16, py + 10, BLOCKED)
		text1(g, .UI_Small, r.corrupt, px + 16, py + 30, pw - 32, ERR_TEXT)
		py += 66
	}
	mcols, mw := grid_cols(pw, 4, 110)
	ms := [4]struct {k: string, v: int, tone: u32}{
		{"OPEN", r.counts[.Open], ATTENTION}, {"ACCEPTED", r.counts[.Accepted], READY},
		{"REJECTED", r.counts[.Rejected], BLOCKED}, {"DEFERRED", r.counts[.Deferred], WAITING},
	}
	for m, i in ms {
		if i >= mcols * 2 do break
		metric(g, px + f32(i % mcols) * (mw + 12), py + f32(i / mcols) * 78, mw, m.k, fmt.tprintf("%d", m.v), m.tone)
	}
	py += f32((4 + mcols - 1) / mcols) * 78 + 4

	list_h := y + h - py - 40
	if len(r.candidates) == 0 {
		panel(g, px, py, pw, 92, CARD_RAISED)
		kicker(g, "REVIEW EMPTY", px + 16, py + 14, READY)
		gx.draw_text(g, .H5, "Tag entities that share a paragraph", px + 16, py + 34, TEXT)
		gx.draw_text(g, .UI_Small, "Each pair named in one paragraph becomes one evidence-bound candidate. Nothing is reported as zero output when it was never run.", px + 16, py + 60, TEXT_MUTED, 1, pw - 32)
	} else if list_h > 40 {
		u.review_rect = {px, py, pw, list_h}
		total := f32(len(r.candidates)) * (REVIEW_ROW_H + 6)
		u.review_scroll = clamp(u.review_scroll, 0, max(total - list_h, 0))
		gx.clip_push(g, px, py, pw, list_h)
		first := int(u.review_scroll / (REVIEW_ROW_H + 6))
		sel := selected_candidate(a)
		for i := first; i < len(r.candidates); i += 1 {
			ry := py + f32(i) * (REVIEW_ROW_H + 6) - u.review_scroll
			if ry > py + list_h do break
			paint_review_row(a, i, px, ry, pw, i == sel)
		}
		gx.clip_pop(g)
	}
	gx.draw_text(g, .UI_Small, "↑↓ select  ·  A accept  ·  R reject  ·  D defer  ·  U undo  ·  P publish  ·  Esc clear", px, y + h - 28, 0x66716d)
}

@(private = "file")
paint_review_row :: proc(a: ^App, i: int, x, y, w: f32, sel: bool) {
	g := &a.gfx
	b := &a.backend
	cd := b.review.candidates[i]
	add_zone(a, .Review_Row, x, y, w, REVIEW_ROW_H, i)
	if sel {
		gx.fill_round(g, x, y, w, REVIEW_ROW_H, 8, 0x13302a)
		gx.stroke_round(g, x, y, w, REVIEW_ROW_H, 8, 1, SEL_BORDER)
	} else {
		gx.fill_round(g, x, y, w, REVIEW_ROW_H, 8, hovered(a, .Review_Row, i) ? CARD_HOVER : CARD_BG)
		gx.stroke_round(g, x, y, w, REVIEW_ROW_H, 8, 1, BORDER)
	}
	bt, tone := state_badge_text(cd)
	bw := badge(g, bt, x + w - 12, y + 8, tone)
	text1(g, .UI_Bold, pair_label(b, cd), x + 14, y + 10, w - bw - 40, TEXT)
	note := cd.note >= 0 && int(cd.note) < len(b.notes) ? b.notes[cd.note].title : "?"
	meta := fmt.tprintf("co-presence  ·  deterministic  ·  %d paragraph%s  ·  %s", cd.shared, cd.shared == 1 ? "" : "s", note)
	meta_tone: u32 = TEXT_MUTED
	if v, judged := a.mui.nli[cd.key]; judged && cd.refusal == .Ok {
		// R08's NLI stage over the evidence span: the best-entailed relation and its call
		meta = fmt.tprintf("NLI %s  ·  %s  ·  entail %.2f  ·  contra %.2f  ·  %s",
			md.NLI_CALL_NAMES[v.call], md.nli_verdict_text(v, b.entities[cd.a].surface, b.entities[cd.c].surface), v.entailment, v.contradiction, note)
		switch v.call {
		case .Supported: meta_tone = READY
		case .Review:    meta_tone = ATTENTION
		case .Opposed:   meta_tone = BLOCKED
		case .Unknown:
		}
	} else if a.mui.nli_pending > 0 && cd.state == .Open {
		meta = fmt.tprintf("%s  ·  NLI pending", meta)
	}
	if cd.refusal != .Ok do meta = fmt.tprintf("refused by Pharos: %v", cd.refusal)
	meta_w := w - 28
	if sel && !cd.published && cd.refusal == .Ok {
		// decision buttons on the selected row
		rx := x + w - 12
		Btn :: struct {label: string, act: be.Review_Action, tone: u32}
		btns := [4]Btn{{"UNDO", .Undo, BLUE}, {"DEFER", .Defer, WAITING}, {"REJECT", .Reject, BLOCKED}, {"ACCEPT", .Accept, READY}}
		for bb in btns {
			bw2 := pill_width(g, bb.label)
			rx -= bw2
			can := bb.act != .Undo || cd.head != {}
			pill(a, .Review_Decide, bb.label, rx, y + 32, bb.act == .Accept, can, int(bb.act), 22, bb.tone)
			rx -= 6
		}
		meta_w = rx - x - 20
	}
	text1(g, .UI_Small, meta, x + 14, y + 35, meta_w, cd.refusal == .Ok ? meta_tone : BLOCKED)
}

// ------------------------------------------------------------------ HISTORY

@(private = "file")
action_label :: proc(act: be.Review_Action) -> (string, u32) {
	switch act {
	case .Accept:  return "Accepted", READY
	case .Reject:  return "Rejected", BLOCKED
	case .Defer:   return "Deferred", WAITING
	case .Undo:    return "Undid decision", BLUE
	case .Publish: return "Published", ACCENT
	}
	return "?", TEXT
}

@(private = "file")
paint_history :: proc(a: ^App, x, y, w, h: f32) {
	g := &a.gfx
	u := &a.atlas
	b := &a.backend
	r := &b.review
	st := &b.stats
	pad: f32 = 22
	px, py, pw := x + pad, y + pad, w - pad * 2
	if !u.ready {
		panel(g, px, py, pw, 92, CARD_RAISED)
		kicker(g, "HISTORY EMPTY", px + 16, py + 14, READY)
		gx.draw_text(g, .H5, "No verified run has been published yet", px + 16, py + 34, TEXT)
		return
	}
	hb: [48]u8
	py = section_head(a, px, py, pw, "DURABLE HISTORY", BLUE, fmt.bprintf(hb[:], "Generation %d", st.meta.cohort_id),
		r.corrupt == "" ? "Published by this process. The review ledger was verified link by link when the workspace opened." : r.corrupt, 0)
	cols, cw := grid_cols(pw, 4, 150)
	hc := [4]struct {k, v, d: string, tone: u32}{
		{"SOURCE", fmt.tprintf("%d notes", len(b.notes)), fmt.tprintf("%d revisions", st.revisions), READY},
		{"GRAPH", fmt.tprintf("%d nodes", st.live_nodes), fmt.tprintf("%d edges", st.live_edges), READY},
		{"CANDIDATES", fmt.tprintf("%d", r.proposed), fmt.tprintf("%d in Pharos quarantine · %d refused", r.quarantined, r.refused), r.refused > 0 ? ATTENTION : READY},
		{"WALL CLOCK", fmt.tprintf("%.1f ms", u.refresh_ms), "apply → story → proposer → scene → archive", BLUE},
	}
	for c, i in hc {
		summary(g, px + f32(i % cols) * (cw + 12), py + f32(i / cols) * 116, cw, c.k, c.v, c.d, c.tone)
	}
	py += f32((4 + cols - 1) / cols) * 116

	// lineage
	panel(g, px, py, pw, 128)
	kicker(g, "LINEAGE", px + 16, py + 14, BLUE)
	sb: [16]u8
	half := (pw - 48) / 2
	lx, rx := px + 16, px + 32 + half
	kv(g, lx, py + 40, half, "PREVIOUS", st.meta.cohort_id > 1 ? fmt.tprintf("G%d", st.meta.cohort_id - 1) : "NONE")
	sp := a.graph.space
	kv(g, lx, py + 64, half, "ARCHIVE", st.archive_ok[sp] ? fmt.tprintf("%s · %s", sc.SPACE_NAMES[sp], be.short_hex(st.archive_digest[sp], sb[:])) : "written when shown")
	kv(g, lx, py + 88, half, "PRODUCT INDEX", b.bridge_ok ? fmt.tprintf("syve-bridge #%d", b.bridge_cohort) : "not built")
	kv(g, rx, py + 40, half, "RECEIPT", len(r.receipts) > 0 ? be.short_hex(r.head, sb[:]) : "NO DECISIONS")
	kv(g, rx, py + 64, half, "LEDGER", r.corrupt == "" ? fmt.tprintf("%d receipts · chain verified", len(r.receipts)) : "FAILED VERIFICATION", r.corrupt == "" ? TEXT : BLOCKED)
	kv(g, rx, py + 88, half, "COHORT", fmt.tprintf("source %d · graph %d", st.meta.source_gen, st.meta.graph_gen))
	py += 140

	// decision ledger, newest first
	kicker(g, "DECISION LEDGER", px, py + 4, READY)
	gx.draw_text(g, .UI_Small, fmt.tprintf("%d durable actions · newest first", len(r.receipts)), px + 120, py + 4, TEXT_MUTED)
	py += 26
	list_h := y + h - py - 12
	if len(r.receipts) == 0 {
		gx.draw_text(g, .UI, "No review decisions have been written.", px, py + 6, TEXT_MUTED)
		return
	}
	if list_h < 30 do return
	u.review_rect = {px, py, pw, list_h}
	total := f32(len(r.receipts)) * LEDGER_ROW_H
	u.ledger_scroll = clamp(u.ledger_scroll, 0, max(total - list_h, 0))
	gx.clip_push(g, px, py, pw, list_h)
	defer gx.clip_pop(g)
	first := int(u.ledger_scroll / LEDGER_ROW_H)
	for k := first; k < len(r.receipts); k += 1 {
		ry := py + f32(k) * LEDGER_ROW_H - u.ledger_scroll
		if ry > py + list_h do break
		rc := r.receipts[len(r.receipts) - 1 - k]
		gx.fill_rect(g, px, ry + LEDGER_ROW_H - 1, pw, 1, BORDER)
		lab, tone := action_label(rc.action)
		gx.draw_text(g, .UI_Bold, lab, px + 4, ry + 6, tone)
		lw, _ := gx.measure_text(g, .UI_Bold, lab)
		gx.draw_text(g, .UI_Mono, fmt.tprintf("S%d", rc.seq), px + 14 + lw, ry + 7, TEXT_MUTED)
		when_s := time.unix(0, rc.unix_ms * 1_000_000)
		hh, mm, ss := time.clock_from_time(when_s)
		yy, mo, dd := time.date(when_s)
		ts := fmt.tprintf("%04d-%02d-%02d %02d:%02d:%02d UTC", yy, int(mo), dd, hh, mm, ss)
		tw, _ := gx.measure_text(g, .UI_Mono, ts)
		gx.draw_text(g, .UI_Mono, ts, px + pw - tw - 4, ry + 7, TEXT_MUTED)
		who := "relation no longer proposed"
		if ix, ok := r.by_key[rc.key]; ok do who = pair_label(b, r.candidates[ix])
		text1(g, .UI_Small, fmt.tprintf("%s  ·  %s  ·  candidate %s", rc.reason, who, be.short_hex(rc.cand_id, sb[:])), px + 4, ry + 24, pw - 8, TEXT_MUTED)
	}
}

// ------------------------------------------------------------------ context inspector

@(private = "file")
paint_ctl_inspector :: proc(a: ^App, x, y, w, h: f32) {
	g := &a.gfx
	u := &a.atlas
	b := &a.backend
	st := &b.stats
	gx.fill_rect(g, x, y, w, h, NAV_BG)
	gx.fill_rect(g, x, y, 1, h, BORDER)
	gx.clip_push(g, x, y, w, h)
	defer gx.clip_pop(g)
	ix, iy, iw := x + 16, y + 16, w - 32
	sel := u.section == .Review ? selected_candidate(a) : -1
	kicker(g, "CONTEXT", ix, iy, BLUE)
	gx.draw_text(g, .H5, sel >= 0 ? "Candidate evidence" : "Current authority", ix, iy + 18, TEXT)
	iy += 52
	sb: [16]u8
	if sel >= 0 {
		cd := b.review.candidates[sel]
		ea, ec := b.entities[cd.a].surface, b.entities[cd.c].surface
		hyp := fmt.tprintf("%s and %s are named in the same paragraph.", ea, ec)
		hl := gx.gfx_label(g, .UI_Small, hyp, iw - 24)
		rh := 58 + min(hl.h, 48) + 12
		panel(g, ix, iy, iw, rh, CARD_RAISED)
		kicker(g, "RELATION", ix + 12, iy + 10, READY)
		text1(g, .UI_Bold, fmt.tprintf("%s → %s", ea, ec), ix + 12, iy + 28, iw - 24, TEXT)
		gx.draw_text(g, .UI_Small, hyp, ix + 12, iy + 54, TEXT_MUTED, 1, iw - 24)
		iy += rh + 12
		ev := ""
		bytes := be.backend_source_bytes(b, int(cd.note))
		if int(cd.end) <= len(bytes) && cd.start < cd.end do ev = string(bytes[cd.start:cd.end])
		ev, _ = strings.replace_all(ev, "\n", " ", context.temp_allocator)
		l := gx.gfx_label(g, .UI, ev, iw - 24)
		eh := min(l.h, 160) + 42
		panel(g, ix, iy, iw, eh, CARD_RAISED)
		kicker(g, "EVIDENCE", ix + 12, iy + 10, BLUE)
		gx.clip_push(g, ix + 12, iy + 30, iw - 24, eh - 38)
		gx.draw_text(g, .UI, ev, ix + 12, iy + 30, TEXT, 1, iw - 24)
		gx.clip_pop(g)
		iy += eh + 14
		note := cd.note >= 0 && int(cd.note) < len(b.notes) ? b.notes[cd.note].title : "?"
		kv(g, ix, iy, iw, "CANDIDATE", cd.quarantined ? be.short_hex(cd.cand_id, sb[:]) : "on first decision")
		kv(g, ix, iy + 22, iw, "PRODUCER", fmt.tprintf("co-presence · %d ¶", cd.shared))
		kv(g, ix, iy + 44, iw, "NOTE", note)
		kv(g, ix, iy + 66, iw, "SOURCE BYTES", fmt.tprintf("%d..%d", cd.start, cd.end))
		kv(g, ix, iy + 88, iw, "FIT", cd.fit == .Exact ? "exact evidence" : "preserved decision")
		pharos := "quarantined"
		if cd.refusal != .Ok do pharos = "refused"
		else if !cd.quarantined do pharos = "not submitted yet"
		else if sc_, ok := b.coord.candidates[cd.cand_id]; ok && sc_.promoted do pharos = "promoted · accepted edge"
		else if cd.published do pharos = "decided · rejected"
		kv(g, ix, iy + 110, iw, "PHAROS", pharos, cd.published ? READY : ATTENTION)
		iy += 140
		pill(a, .Ctl_Focus_Evidence, "FOCUS EXACT EVIDENCE", ix, iy, false, a.atlas.dock == .Split)
		if a.atlas.dock != .Split do gx.draw_text(g, .UI_Small, "Split the dock to see the note.", ix, iy + 32, TEXT_MUTED)
		return
	}
	ni := current_note(a)
	kv(g, ix, iy, iw, "DOCUMENT", ni >= 0 ? b.notes[ni].title : "NONE")
	kv(g, ix, iy + 22, iw, "REVISION", ni >= 0 ? fmt.tprintf("r%d", b.notes[ni].rev) : "NONE")
	kv(g, ix, iy + 44, iw, "SOURCE HASH", ni >= 0 ? be.short_hex(b.notes[ni].digest, sb[:]) : "NONE")
	kv(g, ix, iy + 66, iw, "REGISTRY", fmt.tprintf("r%d · %d entities", a.ws.registry.generation, be.backend_active_entities(b)))
	kv(g, ix, iy + 88, iw, "GENERATION", u.ready ? fmt.tprintf("G%d", st.meta.cohort_id) : "NONE")
	iy += 124
	if u.ready {
		panel(g, ix, iy, iw, 112, CARD_RAISED)
		kicker(g, "PROVENANCE", ix + 12, iy + 10, READY)
		sp := a.graph.space
		kv(g, ix + 12, iy + 34, iw - 24, "ARCHIVE", st.archive_ok[sp] ? be.short_hex(st.archive_digest[sp], sb[:]) : "pending")
		kv(g, ix + 12, iy + 56, iw - 24, "INDEX", b.bridge_ok ? fmt.tprintf("#%d", b.bridge_cohort) : "not built")
		kv(g, ix + 12, iy + 78, iw - 24, "COMPILER", "seeker_scene · R08 spaces")
	}
}

// ------------------------------------------------------------------ actions

atlas_rerun :: proc(a: ^App) {
	if a.atlas.worker_busy do return
	a.backend.review.scene_dirty = true // forces the route to run even with no pending edits
	atlas_refresh_async(a)
}

@(private = "file")
review_select :: proc(a: ^App, i: int, reveal: bool) {
	r := &a.backend.review
	if i < 0 || i >= len(r.candidates) do return
	a.atlas.review_sel = r.candidates[i].key
	// keep the row on screen
	u := &a.atlas
	top := f32(i) * (REVIEW_ROW_H + 6)
	if top < u.review_scroll do u.review_scroll = top
	if top + REVIEW_ROW_H > u.review_scroll + u.review_rect[3] do u.review_scroll = top + REVIEW_ROW_H - u.review_rect[3]
	if reveal && a.atlas.dock == .Split {
		cd := r.candidates[i]
		atlas_reveal(a, int(cd.note), cd.start, cd.end, true)
		a.atlas.focus = .Control
	}
}

@(private = "file")
review_decide :: proc(a: ^App, act: be.Review_Action) {
	if a.atlas.worker_busy {
		set_status(a, "The atlas is updating; try again in a moment.", true)
		return
	}
	r := &a.backend.review
	i := selected_candidate(a)
	if i < 0 && len(r.candidates) > 0 {
		review_select(a, 0, false)
		i = 0
	}
	if i < 0 do return
	cd := r.candidates[i]
	err := be.backend_review_act(&a.backend, cd.key, act, cd.head)
	if err != .None {
		set_status(a, be.REVIEW_ERROR_TEXT[err], true)
		return
	}
	lab, _ := action_label(act)
	set_status(a, fmt.tprintf("REVIEW · %s · %s", lab, pair_label(&a.backend, cd)))
	// advance to the next open candidate after a decision
	if act != .Undo {
		for k in 1 ..= len(r.candidates) {
			j := (i + k) % len(r.candidates)
			if r.candidates[j].state == .Open {
				review_select(a, j, false)
				break
			}
		}
	}
}

@(private = "file")
review_publish :: proc(a: ^App) {
	if a.atlas.worker_busy do return
	n, err := be.backend_review_publish(&a.backend)
	if err != .None {
		set_status(a, be.REVIEW_ERROR_TEXT[err], true)
		return
	}
	if n == 0 {
		set_status(a, "Nothing is staged to publish.")
		return
	}
	set_status(a, fmt.tprintf("PUBLISHED · %d decision%s written to Pharos", n, n == 1 ? "" : "s"))
	atlas_refresh_async(a) // accepted relations join the scene
}

atlas_control_click :: proc(a: ^App, z: Zone) -> bool {
	u := &a.atlas
	#partial switch z.id {
	case .Ctl_Body:
		u.focus = .Control
	case .Ctl_Section:
		u.section = Ctl_Section(z.param)
		u.focus = .Control
	case .Ctl_Run:
		atlas_rerun(a)
	case .Ctl_Publish:
		review_publish(a)
	case .Review_Row:
		u.focus = .Control
		review_select(a, z.param, true)
	case .Review_Decide:
		u.focus = .Control
		review_decide(a, be.Review_Action(z.param))
	case .Ctl_Focus_Evidence:
		if i := selected_candidate(a); i >= 0 {
			cd := a.backend.review.candidates[i]
			atlas_reveal(a, int(cd.note), cd.start, cd.end, true)
		}
	case:
		return false
	}
	invalidate(a)
	return true
}

// Keys while the control page has focus. Returns true when consumed.
atlas_control_key :: proc(a: ^App, vk: u32) -> bool {
	u := &a.atlas
	if u.focus != .Control do return false
	if u.tab != .Control || u.dock == .Closed {
		u.focus = .Editor
		return false
	}
	switch vk {
	case '1', '2', '3', '4':
		u.section = Ctl_Section(vk - '1')
	case win.VK_LEFT:
		if u.section > .Overview do u.section -= Ctl_Section(1)
	case win.VK_RIGHT:
		if u.section < .History do u.section += Ctl_Section(1)
	case win.VK_ESCAPE:
		if u.section == .Review && u.review_sel != 0 do u.review_sel = 0
		else do u.focus = .Editor
	case:
		switch u.section {
		case .Review:
			r := &a.backend.review
			switch vk {
			case win.VK_UP, win.VK_DOWN:
				i := selected_candidate(a)
				if len(r.candidates) == 0 do break
				if i < 0 do i = vk == win.VK_DOWN ? 0 : len(r.candidates) - 1
				else do i = clamp(i + (vk == win.VK_DOWN ? 1 : -1), 0, len(r.candidates) - 1)
				review_select(a, i, true)
			case 'A': review_decide(a, .Accept)
			case 'R': review_decide(a, .Reject)
			case 'D': review_decide(a, .Defer)
			case 'U': review_decide(a, .Undo)
			case 'P': review_publish(a)
			case: return true // swallow letters so they never reach the editor
			}
		case .Pipeline:
			if vk == 'R' do atlas_rerun(a)
		case .Overview, .History:
		}
	}
	invalidate(a)
	return true
}

atlas_control_wheel :: proc(a: ^App, x, y, step: f32) -> bool {
	u := &a.atlas
	inside :: proc(r: [4]f32, x, y: f32) -> bool {return x >= r[0] && x < r[0] + r[2] && y >= r[1] && y < r[1] + r[3]}
	if !inside(u.body_rect, x, y) do return false
	if (u.section == .Review || u.section == .History) && inside(u.review_rect, x, y) {
		if u.section == .Review do u.review_scroll = max(u.review_scroll + step, 0)
		else do u.ledger_scroll = max(u.ledger_scroll + step, 0)
	} else {
		u.ctl_scroll[u.section] = max(u.ctl_scroll[u.section] + step, 0)
	}
	invalidate(a)
	return true
}

// ------------------------------------------------------------------ engine counters (a002/a003)

@(private = "file")
Card :: struct {
	x, y, w: f32,
	line:    int,
}

@(private = "file")
card_begin :: proc(a: ^App, c: ^Card, title, sub: string) {
	g := &a.gfx
	gx.draw_text(g, .UI_Small, title, c.x + 16, c.y + 14, ACCENT)
	if sub != "" {
		tw, _ := gx.measure_text(g, .UI_Small, title)
		text1(g, .UI_Small, sub, c.x + 16 + tw + 10, c.y + 14, c.w - tw - 42, TEXT_MUTED)
	}
}

@(private = "file")
card_kv :: proc(a: ^App, c: ^Card, k, v: string, vc: u32 = TEXT) {
	kv(&a.gfx, c.x + 16, c.y + 40 + f32(c.line) * 21, c.w - 32, k, v, vc)
	c.line += 1
}

// The backend's own counters, six cards; returns the height used.
@(private = "file")
paint_engine_cards :: proc(a: ^App, x, y, w: f32) -> f32 {
	u := &a.atlas
	b := &a.backend
	st := &b.stats
	p := &a.graph
	cols, cw := grid_cols(w, 3, 300)
	CARD_H :: 232
	slot := 0
	next :: proc(a: ^App, x, y, cw: f32, cols: int, slot: ^int) -> Card {
		r := slot^ / cols
		c := slot^ % cols
		slot^ += 1
		cd := Card{x = x + f32(c) * (cw + 12), y = y + f32(r) * (CARD_H + 12), w = cw}
		panel(&a.gfx, cd.x, cd.y, cw, CARD_H, 0x0f1514)
		return cd
	}
	b1: [96]u8
	hb: [16]u8

	c := next(a, x, y, cw, cols, &slot)
	card_begin(a, &c, "PHAROS INGEST", "pharos-ingest · frozen")
	card_kv(a, &c, "Sources", fmt.bprintf(b1[:], "%d notes", len(b.notes)))
	card_kv(a, &c, "Revisions", fmt.bprintf(b1[:], "%d", st.revisions))
	card_kv(a, &c, "Source arena", fmt.bprintf(b1[:], "%.1f KiB", f64(st.arena_bytes) / 1024))
	card_kv(a, &c, "Last apply", fmt.bprintf(b1[:], "%.2f ms", st.last_apply_ms))
	card_kv(a, &c, "Dirty / no-op / untouched", fmt.bprintf(b1[:], "%d / %d / %d", st.dirty_parts, st.noop_parts, st.untouched_parts))
	card_kv(a, &c, "Reused sentences", fmt.bprintf(b1[:], "%d prefix · %d suffix", st.reused_prefix, st.reused_suffix))
	card_kv(a, &c, "Applies / cold rebuilds", fmt.bprintf(b1[:], "%d / %d", st.applies, st.rebuilds))
	card_kv(a, &c, "State", st.error == .Ok ? "Ok" : fmt.bprintf(b1[:], "%v", st.error), st.error == .Ok ? ACCENT : TOOLBAR_ERROR)

	c = next(a, x, y, cw, cols, &slot)
	card_begin(a, &c, "COHORT", "EBR reader publication")
	m := st.meta
	card_kv(a, &c, "Cohort", fmt.bprintf(b1[:], "#%d", m.cohort_id))
	card_kv(a, &c, "Source gen", fmt.bprintf(b1[:], "%d", m.source_gen))
	card_kv(a, &c, "Substrate gen", fmt.bprintf(b1[:], "%d", m.substrate_gen))
	card_kv(a, &c, "Eyes gen", fmt.bprintf(b1[:], "%d", m.eyes_gen))
	card_kv(a, &c, "Graph gen", fmt.bprintf(b1[:], "%d", m.graph_gen))
	card_kv(a, &c, "Live nodes / edges", fmt.bprintf(b1[:], "%d / %d", st.live_nodes, st.live_edges))
	card_kv(a, &c, "Story read", fmt.bprintf(b1[:], "%.2f ms", st.last_story_ms))

	c = next(a, x, y, cw, cols, &slot)
	card_begin(a, &c, "STORY", "structural substrate · Pharos Eyes")
	card_kv(a, &c, "Chapters", fmt.bprintf(b1[:], "%d", len(b.chapters)))
	card_kv(a, &c, "Paragraphs", fmt.bprintf(b1[:], "%d", len(b.paras)))
	card_kv(a, &c, "Entities", fmt.bprintf(b1[:], "%d (%d retired)", be.backend_active_entities(b), b.retired_count))
	card_kv(a, &c, "Mentions", fmt.bprintf(b1[:], "%d", b.active_mentions))
	card_kv(a, &c, "Certain / candidate", fmt.bprintf(b1[:], "%d / %d", b.active_unique_mentions, b.active_mentions - b.active_unique_mentions))
	card_kv(a, &c, "Atlas refresh", fmt.bprintf(b1[:], "%.2f ms (#%d)", u.refresh_ms, u.refreshes))
	card_kv(a, &c, "Cold load", fmt.bprintf(b1[:], "%.2f ms", u.load_ms))

	c = next(a, x, y, cw, cols, &slot)
	card_begin(a, &c, "PHXG2 ARCHIVES", fmt.bprintf(b1[:], "slot %s · compile %.2f ms · write %.2f ms", u.slot == 0 ? "a" : "b", st.last_compile_ms, st.last_archive_ms))
	for sp in sc.Space {
		current := be.backend_archive_current(b, sp)
		v := current ? fmt.tprintf("%.1f KiB · %s", f64(st.archive_bytes[sp]) / 1024, be.short_hex(st.archive_digest[sp], hb[:])) : "written when shown"
		card_kv(a, &c, sc.SPACE_NAMES[sp], v, current ? (sp == p.space ? ACCENT : TEXT) : TEXT_MUTED)
	}

	c = next(a, x, y, cw, cols, &slot)
	card_begin(a, &c, "RENDERER", "graph-render-v2 · Brick_Engine_V2")
	adapter := p.adapter_len > 0 ? string(p.adapter_name[:p.adapter_len]) : (p.gpu_failed ? p.gpu_error : "not started")
	card_kv(a, &c, "Adapter", adapter, p.gpu_failed ? TOOLBAR_ERROR : TEXT)
	card_kv(a, &c, "Backend", p.backend_name != "" ? p.backend_name : "-")
	card_kv(a, &c, "Space / mode", fmt.bprintf(b1[:], "%s · %s", sc.SPACE_NAMES[p.space], p.map_mode ? "MAP" : "3D"))
	card_kv(a, &c, "Frame (CPU submit)", fmt.bprintf(b1[:], "%.2f ms", p.frame_ms))
	gpu_str := p.gpu_timer_ok ? (p.gpu_stamps_ordered ? fmt.bprintf(b1[:], "%.3f / %.3f ms", p.gpu_compute_ms, p.gpu_render_ms) : "warming…") : "unsupported"
	card_kv(a, &c, "GPU pass (cull / draw)", gpu_str)
	card_kv(a, &c, "Engine load", fmt.bprintf(b1[:], "%.2f ms", p.load_ms))
	card_kv(a, &c, "Bricks selected / streaming", fmt.bprintf(b1[:], "%d / %d", p.resident, p.pending))
	card_kv(a, &c, "Frames / uploads", fmt.bprintf(b1[:], "%d / %d", p.frames, p.uploaded))
	errs := p.telemetry.validation + p.telemetry.out_of_memory + p.telemetry.internal + p.telemetry.device_lost
	card_kv(a, &c, "GPU errors", fmt.bprintf(b1[:], "%d", errs), errs == 0 ? ACCENT : TOOLBAR_ERROR)

	c = next(a, x, y, cw, cols, &slot)
	card_begin(a, &c, "SEARCH", "syve-bridge · Ring 2 lexical")
	card_kv(a, &c, "Index cohort", fmt.bprintf(b1[:], "#%d", b.bridge_cohort))
	card_kv(a, &c, "Index build", fmt.bprintf(b1[:], "%.2f ms", st.index_build_ms))
	card_kv(a, &c, "Last query", fmt.bprintf(b1[:], "%.3f ms", st.last_search_ms))
	card_kv(a, &c, "Hits", fmt.bprintf(b1[:], "%d", len(b.hits)))
	card_kv(a, &c, "Span refinement", "best paragraph")

	rows := (6 + cols - 1) / cols
	return f32(rows) * (CARD_H + 12)
}

@(private = "file")
nli_lane_value :: proc(a: ^App) -> string {
	ns := a.mui.nli_status
	counts: [md.Nli_Call]int
	for _, v in a.mui.nli do counts[v.call] += 1
	if !ns.ok do return "bionic-nli · UltraBERT-150M-nli · UBRT01 arm B"
	return fmt.tprintf("bionic-nli · UltraBERT-150M-nli · %d judged: %d supported, %d review, %d opposed, %d unknown",
		len(a.mui.nli), counts[.Supported], counts[.Review], counts[.Opposed], counts[.Unknown])
}

@(private = "file")
nli_lane_note :: proc(a: ^App) -> string {
	ns := a.mui.nli_status
	switch {
	case a.mui.disabled: return "off · started with --no-models"
	case ns.tried && !ns.ok: return ns.error
	case !ns.tried: return "loads with the first open candidate"
	}
	return fmt.tprintf("resident · Vulkan (%s) · loaded in %.0f ms · last batch %d in %.0f ms · proposals only, owner decides",
		string(ns.device[:ns.device_n]), ns.load_ms, ns.batch_n, ns.batch_ms)
}

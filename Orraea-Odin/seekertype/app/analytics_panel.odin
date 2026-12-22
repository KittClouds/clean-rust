package main

// Analytics rail (the Angular app's analytics panel, ported):
//   Prose           Prose Health, Rhythm Map + Sentence Variation, Editing Lenses
//   Meter Analysis  Auto / English syllables / Japanese morae, target pattern, Line Map,
//                   selected-line tokens and warnings
// Analysis runs on the note's prose blocks (code, raw Markdown and rules are skipped),
// joined with blank lines; a range maps back to block offsets for the Analytics paint
// layer. Nothing is computed while the rail is closed, and a report is rebuilt only when
// the document revision, the note or a meter setting changes.

import "core:fmt"
import "core:mem/virtual"
import "core:strings"
import "core:time"
import gx "../gfx"
import core "../core"

Analytics_Mode :: enum u8 {Prose, Meter}

Text_Segment :: struct {
	block: int,
	start: int, // offset of the block's text in the analysed text
	len:   int,
}

Analytics_UI :: struct {
	mode:        Analytics_Mode,
	arena:       virtual.Arena,
	arena_ok:    bool,
	text:        strings.Builder,
	segs:        [dynamic]Text_Segment,
	prose:       core.Prose_Report,
	meter:       core.Meter_Analysis,
	rev:         u64, // editor revision analysed
	note:        int,
	stale:       bool, // a meter setting changed
	ms:          f64,
	lens:        core.Lens,
	item:        int, // active lens row, -1 = none
	bucket:      int, // active Sentence Variation bucket, -1 = none
	expanded:    bool,
	language:    core.Meter_Language,
	target:      Text_Field,
	line:        int, // selected meter line index, -1 = none
	focus_target: bool,
}

LENS_COLOR := [core.Lens]u32{
	.Keyword = 0xf0b45d, .Repetition = 0xa78bfa, .Proximity = 0x60a5fa, .Cadence = 0x2dd4bf,
	.Negation = 0xf87171, .Ornament = 0xe879a8, .Distance = 0xfb923c, .Diction = 0x86d06f,
}
BUCKET_COLOR := [core.Sentence_Bucket]u32{
	.One = 0x8b5cf6, .B2_6 = 0x3b82f6, .B7_15 = 0x10b981, .B16_25 = 0xea580c, .B26_39 = 0xdc2626, .B40 = 0xef4444,
}
METER_COLOR :: 0x2dd4bf
SEVERITY_COLOR := [core.Severity]u32{.Low = 0x6b7a76, .Medium = 0xf0b45d, .High = 0xeb776f}

analytics_init :: proc(a: ^App) {
	n := &a.analytics
	n.item = -1
	n.bucket = -1
	n.line = -1
	n.note = -1
	n.text = strings.builder_make(0, 4096)
	n.segs = make([dynamic]Text_Segment, 0, 128)
	n.arena_ok = virtual.arena_init_growing(&n.arena) == nil
}

analytics_destroy :: proc(a: ^App) {
	n := &a.analytics
	if n.arena_ok do virtual.arena_destroy(&n.arena)
	strings.builder_destroy(&n.text)
	delete(n.segs)
}

@(private = "file")
analytics_prose_block :: proc(k: core.Block_Kind) -> bool {
	return k != .Code && k != .Raw && k != .Separator
}

// Rebuilds the report when the note, its revision or a meter setting changed.
analytics_refresh :: proc(a: ^App) {
	n := &a.analytics
	if !n.arena_ok || !a.lease.valid do return
	if !n.stale && n.rev == a.ed.doc.revision && n.note == a.note do return
	changed_doc := n.rev != a.ed.doc.revision || n.note != a.note
	t0 := time.tick_now()
	strings.builder_reset(&n.text)
	clear(&n.segs)
	for b, bi in a.ed.doc.blocks {
		if !analytics_prose_block(b.kind) do continue
		if len(n.segs) > 0 do strings.write_string(&n.text, "\n\n")
		append(&n.segs, Text_Segment{bi, strings.builder_len(n.text), len(b.text)})
		strings.write_bytes(&n.text, b.text[:])
	}
	free_all(virtual.arena_allocator(&n.arena))
	alloc := virtual.arena_allocator(&n.arena)
	text := strings.to_string(n.text)
	n.prose = core.prose_analyze(text, alloc)
	n.meter = core.meter_analyze(text, n.language, field_text(&n.target), alloc)
	n.ms = time.duration_milliseconds(time.tick_since(t0))
	n.rev = a.ed.doc.revision
	n.note = a.note
	n.stale = false
	if changed_doc {
		// rows refer to the previous text: drop the selection and its paint
		n.item = -1
		n.bucket = -1
		n.line = -1
		core.highlight_clear(&a.ed.highlights, .Analytics)
	}
	if n.line >= len(n.meter.lines) do n.line = -1
}

// Maps analysed-text ranges onto blocks and paints them on the Analytics layer.
@(private = "file")
analytics_paint :: proc(a: ^App, ranges: []core.Text_Range, color: u32) {
	n := &a.analytics
	spans := make([dynamic]core.Paint_Span, 0, len(ranges) + 4, context.temp_allocator)
	for r in ranges {
		// segments are sorted; a range may cross a block boundary
		for s in n.segs {
			lo := max(r.from, s.start)
			hi := min(r.to, s.start + s.len)
			if hi <= lo do continue
			append(&spans, core.Paint_Span{block = s.block, lo = u32(lo - s.start), hi = u32(hi - s.start), color = color})
		}
	}
	core.highlight_set_visible(&a.ed, .Analytics, spans[:])
	// bring the first range into view
	if len(spans) > 0 {
		sp := spans[0]
		core.editor_set_selection(&a.ed, core.Selection{{sp.block, int(sp.lo)}, {sp.block, int(sp.lo)}})
		ensure_caret_visible(a)
	}
	a.paint_gen += 1
}

analytics_clear :: proc(a: ^App) {
	n := &a.analytics
	n.item = -1
	n.bucket = -1
	n.line = -1
	core.highlight_clear(&a.ed.highlights, .Analytics)
	a.paint_gen += 1
}

// ------------------------------------------------------------------ paint

@(private = "file")
dim :: proc(c: u32) -> u32 {
	r, g, b := (c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF
	return (r * 3 / 10) << 16 | (g * 3 / 10) << 8 | (b * 3 / 10)
}

@(private = "file")
card :: proc(g: ^gx.Gfx, x, y, w, h: f32) {
	gx.fill_round(g, x, y, w, h, 8, 0x181d1b)
	gx.stroke_round(g, x, y, w, h, 8, 1, 0x29302e)
}

@(private = "file")
head :: proc(g: ^gx.Gfx, x, y, w: f32, title, badge_text: string, tone: u32 = TEXT_MUTED) {
	gx.draw_text(g, .UI_Bold, title, x, y, TEXT)
	if badge_text != "" {
		bw, bh := gx.measure_text(g, .UI_Small, badge_text)
		gx.fill_round(g, x + w - bw - 14, y - 1, bw + 14, bh + 6, 5, 0x222a28)
		gx.draw_text(g, .UI_Small, badge_text, x + w - bw - 7, y + 2, tone)
	}
}

@(private = "file")
fmt_time :: proc(sec: int) -> string {
	if sec < 60 do return fmt.tprintf("%ds", sec)
	return fmt.tprintf("%dm %ds", sec / 60, sec % 60)
}

paint_analytics :: proc(a: ^App, x, y, w, h: f32) {
	g := &a.gfx
	n := &a.analytics
	u := &a.atlas
	analytics_refresh(a)
	u.rail_rect = {x, y, w, h}
	gx.clip_push(g, x, y, w, h)
	defer gx.clip_pop(g)
	px := x + 14
	pw := w - 28
	py := y + 12 - u.rail_scroll
	// mode tabs
	tw := (pw - 6) / 2
	for m, i in Analytics_Mode {
		mx := px + f32(i) * (tw + 6)
		on := n.mode == m
		label := m == .Prose ? "Prose" : "Meter Analysis"
		add_zone(a, .An_Mode, mx, py, tw, 28, int(m))
		gx.fill_round(g, mx, py, tw, 28, 6, on ? ACCENT_DIM : (hovered(a, .An_Mode, int(m)) ? 0x1b2321 : 0x131817))
		gx.stroke_round(g, mx, py, tw, 28, 6, 1, on ? 0x317862 : BORDER)
		lw, lh := gx.measure_text(g, .UI_Small, label)
		gx.draw_text(g, .UI_Small, label, mx + (tw - lw) / 2, py + (28 - lh) / 2, on ? ACCENT : TEXT_MUTED)
	}
	py += 40
	if !a.lease.valid {
		gx.draw_text(g, .UI, "Open a note to see analytics.", px, py, TEXT_MUTED, 1, pw)
		return
	}
	if n.mode == .Meter do py = paint_meter(a, px, py, pw)
	else do py = paint_prose(a, px, py, pw)
	gx.draw_text(g, .UI_Small, fmt.tprintf("analysed in %.2f ms · text math only", n.ms), px, py + 4, 0x56605d)
	py += 30
	content := py + u.rail_scroll - y
	u.rail_scroll = clamp(u.rail_scroll, 0, max(content - h, 0))
}

@(private = "file")
paint_prose :: proc(a: ^App, px, y, pw: f32) -> f32 {
	g := &a.gfx
	n := &a.analytics
	r := &n.prose
	py := y
	if r.words == 0 {
		gx.draw_text(g, .UI, "Start writing to see analytics", px, py, TEXT_MUTED, 1, pw)
		return py + 30
	}
	// Prose Health
	card(g, px, py, pw, 150)
	head(g, px + 12, py + 12, pw - 24, "Prose Health", r.reading_level)
	cw := (pw - 24 - 12) / 3
	for c, i in r.overview {
		cx := px + 12 + f32(i % 3) * (cw + 6)
		cy := py + 40 + f32(i / 3) * 44
		tone: u32 = c.tone == .Good ? READY : (c.tone == .High ? BLOCKED : (c.tone == .Medium ? ATTENTION : SIDEBAR_TEXT))
		gx.fill_round(g, cx, cy, cw, 38, 6, 0x131817)
		gx.draw_text(g, .UI_Small, c.label, cx + 8, cy + 4, TEXT_MUTED)
		gx.draw_text(g, .UI_Bold, c.value, cx + 8, cy + 18, tone, 1, cw - 12)
	}
	vit := fmt.tprintf("%s read · %s spoken · %.1f words avg", fmt_time(r.reading_seconds), fmt_time(r.speaking_seconds), r.average_sentence)
	if vw, _ := gx.measure_text(g, .UI_Small, vit); vw > pw - 24 {
		vit = fmt.tprintf("%s read · %s spoken", fmt_time(r.reading_seconds), fmt_time(r.speaking_seconds))
	}
	gx.draw_text_line(g, .UI_Small, vit, px + 12, py + 128, TEXT_MUTED, pw - 24)
	py += 162

	// Rhythm Map
	rh: f32 = 330
	card(g, px, py, pw, rh)
	head(g, px + 12, py + 12, pw - 24, "Rhythm Map", r.monotony ? "watch" : "varied", r.monotony ? ATTENTION : READY)
	sy := py + 40
	grade := "Needs Work"
	gc: u32 = BLOCKED
	switch {
	case r.flow_score >= 85: grade, gc = "Excellent", u32(0x34d399)
	case r.flow_score >= 70: grade, gc = "Good", u32(0x60a5fa)
	case r.flow_score >= 50: grade, gc = "Fair", u32(0xfbbf24)
	}
	gx.draw_text(g, .UI_Small, "Flow Score", px + 12, sy + 6, SIDEBAR_TEXT)
	sc := fmt.tprintf("%d%%", r.flow_score)
	sw, _ := gx.measure_text(g, .UI_Bold, sc)
	gw, _ := gx.measure_text(g, .UI_Small, grade)
	gx.draw_text(g, .UI_Small, grade, px + pw - 12 - gw, sy + 6, gc)
	gx.draw_text(g, .UI_Bold, sc, px + pw - 12 - gw - 10 - sw, sy + 3, gc)
	sy += 30
	gx.fill_round(g, px + 12, sy, pw - 24, 8, 4, 0x222826)
	gx.fill_round(g, px + 12, sy, max((pw - 24) * f32(r.flow_score) / 100, 8), 8, 4, gc)
	sy += 20
	gx.draw_text(g, .UI_Small, "SENTENCE VARIATION", px + 12, sy, TEXT_MUTED)
	sy += 20
	total := max(r.sentences, 1)
	bw := (pw - 24 - 12) / 3
	for b in core.Sentence_Bucket {
		i := int(b)
		bx := px + 12 + f32(i % 3) * (bw + 6)
		by := sy + f32(i / 3) * 74
		count := r.distribution[b]
		pct := int(f32(count) * 100 / f32(total) + 0.5)
		on := n.bucket == i
		if count > 0 do add_zone(a, .An_Bucket, bx, by, bw, 68, i)
		col := BUCKET_COLOR[b]
		gx.fill_round(g, bx, by, bw, 68, 6, on ? dim(col) : 0x141917)
		gx.stroke_round(g, bx, by, bw, 68, 6, on ? 1.5 : 1, on ? col : (b == r.dominant ? 0x4a5a55 : 0x262d2b))
		label := core.SENTENCE_BUCKET_LABEL[b]
		room := bw - 14 - (b == r.dominant ? 10 : 0)
		if tw, _ := gx.measure_text(g, .UI_Small, label); tw > room do label = strings.trim_suffix(label, " words")
		gx.draw_text_line(g, .UI_Small, label, bx + 8, by + 6, lighten(col, 0.35), room)
		if b == r.dominant do gx.draw_text(g, .UI_Small, "✦", bx + bw - 16, by + 6, lighten(col, 0.4))
		cs := fmt.tprintf("%d", count)
		cw2, _ := gx.measure_text(g, .UI_Bold, cs)
		gx.draw_text(g, .UI_Bold, cs, bx + 8, by + 24, count > 0 ? TEXT : TEXT_MUTED)
		gx.draw_text(g, .UI_Small, fmt.tprintf("%d%%", pct), bx + 14 + cw2, by + 27, TEXT_MUTED)
		gx.fill_round(g, bx + 8, by + 54, bw - 16, 4, 2, 0x222826)
		if pct > 0 do gx.fill_round(g, bx + 8, by + 54, max((bw - 16) * f32(pct) / 100, 4), 4, 2, col)
	}
	sy += 152
	if r.monotony {
		gx.fill_round(g, px + 12, sy, pw - 24, 44, 6, 0x2a2416)
		gx.draw_text(g, .UI_Small, "Monotony detected: 5+ similar-length sentences in a row.", px + 20, sy + 6, 0xfbe3a4, 1, pw - 40)
		sy += 50
	} else if r.consecutive_patterns > 0 {
		gx.draw_text(g, .UI_Small, fmt.tprintf("%d short run%s of similar length.", r.consecutive_patterns, r.consecutive_patterns == 1 ? "" : "s"), px + 12, sy + 4, TEXT_MUTED, 1, pw - 24)
		sy += 26
	}
	gx.draw_text(g, .UI_Small, "Distribution Balance", px + 12, sy + 6, TEXT_MUTED)
	vs := fmt.tprintf("%d%% varied", r.variety)
	vw, _ := gx.measure_text(g, .UI_Mono, vs)
	gx.draw_text(g, .UI_Mono, vs, px + pw - 12 - vw, sy + 5, SIDEBAR_TEXT)
	sy += 30
	// the card grows with its notes; redraw the frame to the real height
	if sy - py > rh {
		gx.stroke_round(g, px, py, pw, sy - py, 8, 1, 0x29302e)
	}
	py = max(py + rh, sy) + 12

	// Editing Lenses
	ly := py + 12
	gx.draw_text(g, .UI_Bold, "Editing Lenses", px + 12, ly, TEXT)
	if n.item >= 0 || n.bucket >= 0 {
		cw3, ch := gx.measure_text(g, .UI_Small, "Clear")
		add_zone(a, .An_Clear, px + pw - cw3 - 30, ly - 3, cw3 + 18, ch + 8)
		gx.fill_round(g, px + pw - cw3 - 30, ly - 3, cw3 + 18, ch + 8, 5, hovered(a, .An_Clear) ? 0x24302d : 0x1a2120)
		gx.draw_text(g, .UI_Small, "Clear", px + pw - cw3 - 21, ly + 1, ACCENT)
	}
	ly += 30
	lw := (pw - 24 - 6) / 2
	lens_h: f32 = 64 // taller when a narrow panel wraps a description to a third line
	for l in core.Lens do lens_h = max(lens_h, 26 + gx.gfx_label(g, .UI_Small, core.LENS_DESCRIPTION[l], lw - 16).h + 6)
	for l in core.Lens {
		i := int(l)
		lx := px + 12 + f32(i % 2) * (lw + 6)
		lyy := ly + f32(i / 2) * (lens_h + 6)
		s := r.summary[l]
		on := n.lens == l
		add_zone(a, .An_Lens, lx, lyy, lw, lens_h, i)
		gx.fill_round(g, lx, lyy, lw, lens_h, 6, on ? 0x17302a : (hovered(a, .An_Lens, i) ? 0x1a201f : 0x131817))
		gx.stroke_round(g, lx, lyy, lw, lens_h, 6, 1, on ? 0x397765 : 0x262d2b)
		gx.fill_rect(g, lx, lyy + 8, 2, lens_h - 16, s.count > 0 ? SEVERITY_COLOR[s.severity] : 0x2a302e)
		gx.draw_text(g, .UI_Small, core.LENS_LABEL[l], lx + 10, lyy + 6, on ? ACCENT : SIDEBAR_TEXT)
		cs := fmt.tprintf("%d", s.count)
		ccw, _ := gx.measure_text(g, .UI_Bold, cs)
		gx.draw_text(g, .UI_Bold, cs, lx + lw - 10 - ccw, lyy + 4, TEXT)
		gx.draw_text(g, .UI_Small, core.LENS_DESCRIPTION[l], lx + 10, lyy + 26, TEXT_MUTED, 1, lw - 16)
	}
	ly += 4 * (lens_h + 6) + 6
	items := r.lenses[n.lens]
	gx.draw_text(g, .UI_Bold, core.LENS_LABEL[n.lens], px + 12, ly, TEXT)
	rc := fmt.tprintf("%d rows", len(items))
	rcw, _ := gx.measure_text(g, .UI_Small, rc)
	gx.draw_text(g, .UI_Small, rc, px + pw - 12 - rcw, ly + 2, TEXT_MUTED)
	ly += 26
	if len(items) == 0 {
		gx.draw_text(g, .UI_Small, "No flags in this lens.", px + 12, ly, TEXT_MUTED)
		ly += 24
	}
	limit := n.expanded ? len(items) : min(len(items), 8)
	for it, i in items[:limit] {
		on := n.item == i
		rh2 := f32(44)
		add_zone(a, .An_Item, px + 8, ly, pw - 16, rh2 - 4, i)
		gx.fill_round(g, px + 8, ly, pw - 16, rh2 - 4, 6, on ? 0x17302a : (hovered(a, .An_Item, i) ? 0x1a201f : 0x141917))
		if on do gx.stroke_round(g, px + 8, ly, pw - 16, rh2 - 4, 6, 1, LENS_COLOR[n.lens], 0.8)
		gx.fill_circle(g, px + 20, ly + 12, 3.5, SEVERITY_COLOR[it.severity])
		cs := fmt.tprintf("%d", it.count)
		ccw, _ := gx.measure_text(g, .UI_Mono, cs)
		text1(g, .UI, it.label, px + 30, ly + 3, pw - 60 - ccw, TEXT)
		text1(g, .UI_Small, it.detail, px + 30, ly + 22, pw - 60 - ccw, TEXT_MUTED)
		gx.draw_text(g, .UI_Mono, cs, px + pw - 18 - ccw, ly + 12, SIDEBAR_TEXT)
		ly += rh2
	}
	if len(items) > 8 {
		lab := n.expanded ? "Show fewer rows" : fmt.tprintf("Show %d more", len(items) - 8)
		ew, eh := gx.measure_text(g, .UI_Small, lab)
		add_zone(a, .An_Expand, px + 12, ly, ew + 16, eh + 10)
		gx.draw_text(g, .UI_Small, lab, px + 20, ly + 5, ACCENT)
		ly += eh + 18
	}
	return ly + 8
}

@(private = "file")
paint_meter :: proc(a: ^App, px, y, pw: f32) -> f32 {
	g := &a.gfx
	n := &a.analytics
	m := &n.meter
	py := y
	// controls: mode, target, scope
	gx.draw_text(g, .UI_Small, "MODE", px, py, TEXT_MUTED)
	py += 18
	labels := [core.Meter_Language]string{.Auto = "Auto", .En = "English syllables", .Ja = "Japanese morae"}
	mx := px
	for l in core.Meter_Language {
		lw, lh := gx.measure_text(g, .UI_Small, labels[l])
		bw := lw + 16
		on := n.language == l
		add_zone(a, .An_Language, mx, py, bw, 26, int(l))
		gx.fill_round(g, mx, py, bw, 26, 6, on ? ACCENT_DIM : (hovered(a, .An_Language, int(l)) ? 0x1b2321 : 0x131817))
		gx.stroke_round(g, mx, py, bw, 26, 6, 1, on ? 0x317862 : BORDER)
		gx.draw_text(g, .UI_Small, labels[l], mx + 8, py + (26 - lh) / 2, on ? ACCENT : SIDEBAR_TEXT)
		mx += bw + 4
	}
	py += 36
	half := (pw - 8) / 2
	gx.draw_text(g, .UI_Small, "TARGET", px, py, TEXT_MUTED)
	gx.draw_text(g, .UI_Small, "SCOPE", px + half + 8, py, TEXT_MUTED)
	py += 18
	field_paint(a, &n.target, .An_Target, px, py, half, 28, a.atlas.focus == .Meter_Target, "8 or 7-7-8-6")
	gx.fill_round(g, px + half + 8, py, half, 28, 6, 0x0d1110)
	gx.stroke_round(g, px + half + 8, py, half, 28, 6, 1, BORDER)
	_, th := gx.measure_text(g, .UI_Small, "Note")
	gx.draw_text(g, .UI_Small, "Note", px + half + 18, py + (28 - th) / 2, TEXT)
	gx.draw_text(g, .UI_Small, "selection soon", px + half + 52, py + (28 - th) / 2, 0x56605d)
	py += 42
	if m.counted_lines == 0 {
		gx.draw_text(g, .UI, "Write lyric lines to tune vocal rhythm.", px, py, TEXT_MUTED, 1, pw)
		return py + 30
	}
	// overview
	ov := [4][2]string{
		{"LINES", fmt.tprintf("%d", m.counted_lines)},
		{"AVG.", fmt.tprintf("%.1f", m.average_units)},
		{"RANGE", fmt.tprintf("%d-%d", m.min_units, m.max_units)},
		{"REVIEW", fmt.tprintf("%d", m.review_lines)},
	}
	ow := (pw - 18) / 4
	for o, i in ov {
		ox := px + f32(i) * (ow + 6)
		gx.fill_round(g, ox, py, ow, 48, 6, 0x151a19)
		gx.stroke_round(g, ox, py, ow, 48, 6, 1, 0x262d2b)
		gx.draw_text(g, .UI_Small, o[0], ox + 8, py + 5, TEXT_MUTED)
		gx.draw_text(g, .UI_Bold, o[1], ox + 8, py + 22, i == 3 ? ATTENTION : TEXT, 1, ow - 12)
	}
	py += 60
	// line map
	gx.draw_text(g, .UI_Bold, "Line Map", px, py, TEXT)
	if m.target_len > 0 {
		sb := strings.builder_make(context.temp_allocator)
		for i in 0 ..< m.target_len {
			if i > 0 do strings.write_string(&sb, " / ")
			fmt.sbprintf(&sb, "%d", m.target[i])
		}
		pat := strings.to_string(sb)
		tw, _ := gx.measure_text(g, .UI_Small, pat)
		gx.fill_round(g, px + pw - tw - 14, py - 1, tw + 14, 20, 5, 0x222a28)
		gx.draw_text(g, .UI_Small, pat, px + pw - tw - 7, py + 2, SIDEBAR_TEXT)
	}
	py += 28
	for ln, i in m.lines {
		on := n.line == i
		border: u32 = 0x262d2b
		switch ln.status {
		case .Review:            border = 0x6b5a2c
		case .Dense, .Dragging:  border = 0x6a3434
		case .Clipped:           border = 0x2c4a6e
		case .Clean:
		}
		add_zone(a, .An_Line, px, py, pw, 30, i)
		gx.fill_round(g, px, py, pw, 30, 5, on ? 0x153029 : (hovered(a, .An_Line, i) ? 0x1a201f : 0x141917))
		gx.stroke_round(g, px, py, pw, 30, 5, 1, on ? 0x2dd4bf : border)
		_, lh := gx.measure_text(g, .UI_Small, "0")
		ty := py + (30 - lh) / 2
		gx.draw_text(g, .UI_Small, fmt.tprintf("%d", ln.line_number), px + 6, ty, TEXT_MUTED)
		gx.draw_text(g, .UI_Mono, fmt.tprintf("%d", ln.units), px + 32, ty - 1, TEXT)
		st := core.METER_STATUS_TEXT[ln.status]
		sc: u32 = ln.status == .Review ? ATTENTION : (ln.status == .Clean ? TEXT_MUTED : (ln.status == .Clipped ? 0x60a5fa : 0xf87171))
		gx.draw_text(g, .UI_Small, st, px + 58, ty, sc)
		dx := pw - 6
		if ln.target > 0 {
			ds := ln.delta == 0 ? "0" : fmt.tprintf("%+d", ln.delta)
			dw, _ := gx.measure_text(g, .UI_Small, ds)
			gx.draw_text(g, .UI_Small, ds, px + pw - 8 - dw, ty, ln.delta > 0 ? 0xf87171 : (ln.delta < 0 ? 0x60a5fa : TEXT_MUTED))
			dx = pw - 16 - dw
		}
		line := strings.trim_space(strings.to_string(n.text)[ln.from:ln.to])
		text1(g, .UI_Small, line, px + 110, ty, dx - 116, SIDEBAR_TEXT)
		py += 34
	}
	// selected line
	if n.line >= 0 && n.line < len(m.lines) {
		ln := m.lines[n.line]
		text := strings.to_string(n.text)
		py += 8
		gx.fill_rect(g, px, py, pw, 1, BORDER)
		py += 12
		gx.draw_text(g, .UI_Bold, fmt.tprintf("Line %d", ln.line_number), px, py, TEXT)
		cs := fmt.tprintf("%d%%", int(ln.confidence * 100 + 0.5))
		cw, _ := gx.measure_text(g, .UI_Small, cs)
		gx.fill_round(g, px + pw - cw - 14, py - 1, cw + 14, 20, 5, 0x222a28)
		gx.draw_text(g, .UI_Small, cs, px + pw - cw - 7, py + 2, ln.confidence < 0.8 ? ATTENTION : SIDEBAR_TEXT)
		py += 30
		third := (pw - 12) / 3
		kv := [3][2]string{
			{"COUNT", fmt.tprintf("%d %s", ln.units, ln.unit == .Mora ? "morae" : "syllables")},
			{"TARGET", ln.target > 0 ? fmt.tprintf("%d", ln.target) : "none"},
			{"DENSITY", fmt.tprintf("%.2f", ln.density)},
		}
		for k, i in kv {
			kx := px + f32(i) * (third + 6)
			gx.draw_text(g, .UI_Small, k[0], kx, py, TEXT_MUTED)
			gx.draw_text(g, .UI_Small, k[1], kx, py + 16, TEXT, 1, third)
		}
		py += 44
		tx := px
		for tok in ln.tokens {
			word := text[tok.from:tok.to]
			ww, wh := gx.measure_text(g, .UI_Small, word)
			ns := fmt.tprintf("%d", tok.units)
			nw, _ := gx.measure_text(g, .UI_Mono, ns)
			bw := ww + nw + 22
			if tx + bw > px + pw {
				tx = px
				py += 30
			}
			gx.fill_round(g, tx, py, bw, 24, 5, 0x161c1a)
			gx.stroke_round(g, tx, py, bw, 24, 5, 1, tok.confidence < 0.75 ? 0x6b5a2c : 0x29302e)
			gx.draw_text(g, .UI_Small, word, tx + 7, py + (24 - wh) / 2, TEXT)
			gx.draw_text(g, .UI_Mono, ns, tx + 13 + ww, py + (24 - wh) / 2 - 1, METER_COLOR)
			tx += bw + 5
		}
		py += 34
		if ln.warnings != {} {
			wy := py
			nw := 0
			for wv in core.Meter_Warning do if wv in ln.warnings do nw += 1
			gx.fill_round(g, px, wy, pw, f32(nw) * 20 + 14, 6, 0x262214)
			gx.stroke_round(g, px, wy, pw, f32(nw) * 20 + 14, 6, 1, 0x4a4120)
			wy += 7
			for wv in core.Meter_Warning do if wv in ln.warnings {
				gx.draw_text(g, .UI_Small, core.METER_WARNING_TEXT[wv], px + 10, wy, 0xfde047, 1, pw - 20)
				wy += 20
			}
			py = wy + 14
		}
	}
	return py + 8
}

// ------------------------------------------------------------------ input

analytics_click :: proc(a: ^App, z: Zone) -> bool {
	n := &a.analytics
	if z.id != .An_Target && a.atlas.focus == .Meter_Target do a.atlas.focus = .Editor
	#partial switch z.id {
	case .Header_Analytics:
		if a.drawer_open && a.atlas.rail == .Analytics do a.drawer_open = false
		else {
			a.drawer_open = true
			a.atlas.rail = .Analytics
			a.atlas.rail_scroll = 0
		}
	case .An_Mode:
		n.mode = Analytics_Mode(z.param)
		analytics_clear(a)
	case .An_Lens:
		n.lens = core.Lens(z.param)
		n.item = -1
		n.expanded = false
		core.highlight_clear(&a.ed.highlights, .Analytics)
	case .An_Item:
		items := n.prose.lenses[n.lens]
		if z.param >= len(items) do return true
		if n.item == z.param {
			analytics_clear(a)
			return true
		}
		n.item = z.param
		n.bucket = -1
		analytics_paint(a, items[z.param].ranges, LENS_COLOR[n.lens])
	case .An_Bucket:
		if n.bucket == z.param {
			analytics_clear(a)
			return true
		}
		b := core.Sentence_Bucket(z.param)
		rs := make([dynamic]core.Text_Range, 0, 32, context.temp_allocator)
		for s in n.prose.cadence do if s.bucket == b do append(&rs, core.Text_Range{s.from, s.to})
		n.bucket = z.param
		n.item = -1
		analytics_paint(a, rs[:], BUCKET_COLOR[b])
	case .An_Clear:
		analytics_clear(a)
	case .An_Expand:
		n.expanded = !n.expanded
	case .An_Language:
		n.language = core.Meter_Language(z.param)
		n.stale = true
		analytics_clear(a)
	case .An_Target:
		a.atlas.focus = .Meter_Target
	case .An_Line:
		if n.line == z.param {
			analytics_clear(a)
			return true
		}
		if z.param < len(n.meter.lines) {
			ln := n.meter.lines[z.param]
			n.line = z.param
			rs := [1]core.Text_Range{{ln.from, ln.to}}
			analytics_paint(a, rs[:], METER_COLOR)
		}
	case:
		return false
	}
	return true
}

analytics_char :: proc(a: ^App, s: string) -> bool {
	if a.atlas.focus != .Meter_Target do return false
	n := &a.analytics
	if field_insert(&n.target, s) do n.stale = true
	return true
}

analytics_key :: proc(a: ^App, vk: u32) -> bool {
	if a.atlas.focus != .Meter_Target do return false
	if vk == 0x1B || vk == 0x0D {
		a.atlas.focus = .Editor
		return true
	}
	n := &a.analytics
	handled, changed := field_key(a, &n.target, vk)
	if changed do n.stale = true
	return handled
}

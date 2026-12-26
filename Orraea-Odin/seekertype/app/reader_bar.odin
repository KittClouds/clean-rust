package main

// The Reader bar (R08's reader dock): where the reading is, the scrubber and the playback
// controls. The voices, casting and settings pages are in voice_page.odin.

import "core:fmt"
import core "../core"
import gx "../gfx"
import win "core:sys/windows"

READER_BAR_H :: 92

// How the last reading ended (while one runs, its state comes from the reader itself).
Reader_End :: enum u8 {None, Completed, Stopped, Changed, Failed}

reader_toggle :: proc(a: ^App) {
	t := &a.tts
	t.bar = !t.bar
	if t.bar {
		t.prev_drawer = a.drawer_open
		a.drawer_open = false // R08 gives the page the room, and puts the panel back after
		return
	}
	tts_stop(a)
	a.drawer_open = t.prev_drawer
	if a.atlas.rail == .Voice do a.atlas.rail = .Inspector
}

@(private = "file")
headline :: proc(a: ^App) -> string {
	t := &a.tts
	if t.sampling do return "Playing a voice sample"
	if t.active {
		if t.paused do return "Paused"
		return t.current < 0 ? (a.voice.ok ? "Preparing this passage…" : "Preparing local voice…") : "Reading"
	}
	switch t.ended {
	case .None:      return "Your page, read aloud"
	case .Completed: return "Reading complete"
	case .Stopped:   return "Stopped"
	case .Changed:   return "Text changed · listen again"
	case .Failed:    return "Unable to read this page"
	}
	return ""
}

@(private = "file")
primary :: proc(a: ^App) -> string {
	t := &a.tts
	if t.active {
		if t.paused do return "Resume"
		return t.current < 0 && !a.voice.ok && t.breeze ? "Cancel" : "Pause"
	}
	if a.ed.dirty do return "Save & listen"
	#partial switch t.ended {
	case .Failed:    return "Retry"
	case .Completed: return "Replay"
	}
	return "Listen"
}

@(private = "file")
clock :: proc(seconds: f32) -> string {
	s := int(max(seconds, 0))
	if s >= 3600 do return fmt.tprintf("%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
	return fmt.tprintf("%d:%02d", s / 60, s % 60)
}

@(private = "file") CLOCK_W :: 52

paint_reader_bar :: proc(a: ^App, l: Center_Layout) {
	if l.reader_h == 0 do return
	g := &a.gfx
	t := &a.tts
	y := l.reader_y
	add_zone(a, .Dock_Body, l.x, y, l.w, l.reader_h)
	gx.fill_rect(g, l.x, y, l.w, l.reader_h, 0x101312)
	gx.fill_rect(g, l.x, y, l.w, 1, 0x303633)

	// time, scrubber, time left
	total := t.active ? core.timeline_total(&t.timeline) : 0
	at := total > 0 ? clamp(t.pos_s / total, 0, 1) : 0
	if a.drag == .Scrub do at = t.scrub
	tx, tw := l.x + 12 + CLOCK_W, l.w - 24 - 2 * CLOCK_W
	ty := y + 17
	if total > 0 {
		speed := f32(t.book.speed) / 1000
		gx.draw_text(g, .UI_Small, clock(at * total / speed), l.x + 12, y + 9, TEXT_MUTED)
		left := fmt.tprintf("-%s", clock((1 - at) * total / speed))
		lw, _ := gx.measure_text(g, .UI_Small, left)
		gx.draw_text(g, .UI_Small, left, l.x + l.w - 12 - lw, y + 9, TEXT_MUTED)
		add_zone(a, .Reader_Scrub, tx, y + 8, tw, 18)
	}
	gx.fill_round(g, tx, ty - 1.5, tw, 3, 1.5, 0x303633)
	if total > 0 {
		gx.fill_round(g, tx, ty - 1.5, max(tw * at, 3), 3, 1.5, 0xe7eee9)
		gx.fill_circle(g, tx + tw * at, ty, a.drag == .Scrub || hovered(a, .Reader_Scrub) ? 6 : 5, 0xe7eee9)
	}

	// playback controls, centred
	cy := y + 34
	label := primary(a)
	w, h := gx.measure_text(g, .UI_Bold, label)
	bw := max(w + 36, 92)
	mid := l.x + l.w / 2
	bx := mid - bw / 2
	add_zone(a, .Reader_Play, bx, cy, bw, 44)
	gx.fill_round(g, bx, cy, bw, 44, 22, hovered(a, .Reader_Play) ? lighten(ACCENT, 0.2) : ACCENT)
	gx.draw_text(g, .UI_Bold, label, bx + (bw - w) / 2, cy + (44 - h) / 2, 0x10231d)
	// a control that can't act now is drawn dim and takes no clicks
	control :: proc(a: ^App, id: Zone_Id, label: string, x, y, w: f32, on: bool, param := 0) {
		g := &a.gfx
		tw, th := gx.measure_text(g, .UI, label)
		if on do add_zone(a, id, x, y, w, 32, param)
		if on && hovered(a, id, param) do gx.fill_round(g, x, y, w, 32, 6, 0x2a2f2e)
		gx.draw_text(g, .UI, label, x + (w - tw) / 2, y + (32 - th) / 2, on ? TEXT : 0x4b5552)
	}
	control(a, .Reader_Skip, "−15", bx - 48, cy + 6, 44, t.active, -15)
	control(a, .Reader_Prev, "‹", bx - 82, cy + 6, 32, t.active && !t.selection)
	control(a, .Reader_Skip, "+15", bx + bw + 4, cy + 6, 44, t.active, 15)
	control(a, .Reader_Next, "›", bx + bw + 50, cy + 6, 32, t.active && !t.selection)

	// right: voices, bookmark, settings, close
	stop := bx + bw + 88
	rx := l.x + l.w - 38
	control(a, .Reader_Close, "×", rx, cy + 6, 30, true)
	rx -= 32
	control(a, .Reader_Page, "···", rx, cy + 6, 30, true, int(Voice_Page.Settings))
	rx -= 32
	if rx > stop do control(a, .Reader_Mark, "★", rx, cy + 6, 30, t.active && t.current >= 0 && !t.selection)
	if vw, _ := gx.measure_text(g, .UI, "Voices"); rx - vw - 20 > stop {
		rx -= vw + 20
		control(a, .Reader_Page, "Voices", rx, cy + 6, vw + 16, true, int(Voice_Page.Voices))
	}

	// left: state and place
	where_ := tts_repeats(a) ? "REPEATS THE SELECTED TEXT" : "STARTS AT THE CURSOR"
	if t.active {
		k := max(t.current, t.first)
		if t.selection do where_ = fmt.tprintf("SELECTED TEXT · PASSAGE %d / %d", k + 1, len(t.plan.passages))
		else do where_ = fmt.tprintf("CHAPTER %d / %d · PASSAGE %d / %d", core.chapter_of(t.chapters[:], k) + 1, len(t.chapters), k + 1, len(t.plan.passages))
	}
	room := bx - 90 - (l.x + 14)
	gx.draw_text_line(g, .UI, headline(a), l.x + 14, cy + 3, t.ended == .Failed && !t.active ? TOOLBAR_ERROR : ACCENT, room)
	gx.draw_text_line(g, .UI_Small, where_, l.x + 14, cy + 25, TEXT_MUTED, room)
}

reader_scrub :: proc(a: ^App, x: f32) {
	l := &a.center
	a.tts.scrub = clamp((x - l.x - 12 - CLOCK_W) / max(l.w - 24 - 2 * CLOCK_W, 1), 0, 1)
	invalidate(a)
}

reader_click :: proc(a: ^App, z: Zone) -> bool {
	t := &a.tts
	if a.atlas.focus == .Voice_Field && z.id != .Voice_Field do a.atlas.focus = .Editor
	#partial switch z.id {
	case .Reader_Play:
		switch {
		case t.active && t.paused:                                 tts_pause(a, false)
		case t.active && t.current < 0 && !a.voice.ok && t.breeze: tts_stop(a)
		case t.active:                                             tts_pause(a, true)
		case:                                                      tts_start(a, false, true)
		}
	case .Reader_Prev:
		tts_chapter(a, -1)
	case .Reader_Next:
		tts_chapter(a, 1)
	case .Reader_Skip:
		tts_seek(a, t.pos_s + f32(z.param) * f32(t.book.speed) / 1000)
	case .Reader_Scrub:
		a.drag = .Scrub
		win.SetCapture(a.hwnd)
		reader_scrub(a, a.mouse_x)
	case .Reader_Mark:
		if t.active && t.current >= 0 {
			core.reader_mark_set(&t.book, tts_note(a), t.keys[t.current])
			tts_book_save(a)
			set_status(a, "LISTENING BOOKMARK SAVED")
		}
	case .Reader_Close, .Footer_Reader:
		reader_toggle(a)
	case:
		return voice_page_click(a, z)
	}
	return true
}

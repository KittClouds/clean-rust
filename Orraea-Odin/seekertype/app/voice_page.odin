package main

// The Reader's right-hand pages (R08's reader sidebar): Voices with character casting,
// Playback settings, Voice Studio and Cast a passage.

import "core:fmt"
import "core:strings"
import core "../core"
import gx "../gfx"
import md "../models"

Voice_Page :: enum u8 {Voices, Settings, Studio, Cast}
Voice_Tab :: enum u8 {Breeze, Qwen, Supertonic}
Voice_Input :: enum u8 {Name, Description, Character}

Reader_UI :: struct {
	page:       Voice_Page,
	tab:        Voice_Tab,
	details:    bool,
	clone:      bool, // Voice Studio shows Clone recording
	fields:     [Voice_Input]Text_Field,
	field:      Voice_Input,
	notice:     string, // static
	cast_key:   u64,    // the passage being cast
	cast_note:  u64,
	cast_index: int,
	excerpt:    [320]u8,
	excerpt_n:  int,
}

@(private = "file") RAISED :: 0x1b201e

@(private = "file")
kind_tab :: proc(k: md.Voice_Kind) -> Voice_Tab {
	#partial switch k {
	case .Qwen:       return .Qwen
	case .Supertonic: return .Supertonic
	}
	return .Breeze
}

@(private = "file")
voice_name :: proc(a: ^App, i: int) -> string {
	return i >= 0 ? tts_library(a)[i].name : "Default reader voice"
}

@(private = "file")
open_page :: proc(a: ^App, p: Voice_Page) {
	a.rd.page = p
	a.rd.notice = ""
	a.atlas.rail = .Voice
	a.atlas.rail_scroll = 0
	a.drawer_open = true
}

paint_voice_page :: proc(a: ^App, x, y0, w, h: f32) {
	g := &a.gfx
	r := &a.rd
	u := &a.atlas
	TITLES := [Voice_Page][2]string{
		.Voices   = {"Voices", "Find the sound of this book"},
		.Settings = {"Playback settings", "Speed and engine"},
		.Studio   = {"Voice Studio", "Create a voice"},
		.Cast     = {"Cast a passage", "Give it a speaker"},
	}
	gx.draw_text(g, .UI_Bold, TITLES[r.page][0], x + 16, 5, ACCENT)
	gx.draw_text(g, .UI_Small, TITLES[r.page][1], x + 16, 24, TEXT_MUTED)
	button(a, .Drawer_Close, "×", x + w - 39, 9, 26, false, 0, .UI)

	u.rail_rect = {x, y0, w, h}
	gx.clip_push(g, x, y0, w, h)
	first := a.zone_count
	px, pw := x + 16, w - 32
	y := y0 + 14 - u.rail_scroll
	if r.notice != "" {
		nh := gx.gfx_label(g, .UI_Small, r.notice, pw - 22).h + 14
		gx.fill_round(g, px, y, pw, nh, 6, RAISED)
		gx.fill_rect(g, px, y, 2, nh, ACCENT)
		gx.draw_text(g, .UI_Small, r.notice, px + 12, y + 7, 0xc9d5ce, 1, pw - 22)
		y += nh + 12
	}
	if r.page != .Voices do y += line_button(a, .Reader_Page, "‹ Back to voices", px, y, int(Voice_Page.Voices)) + 8
	switch r.page {
	case .Voices:   y = page_voices(a, px, y, pw)
	case .Settings: y = page_settings(a, px, y, pw)
	case .Studio:   y = page_studio(a, px, y, pw)
	case .Cast:     y = page_cast(a, px, y, pw)
	}
	gx.clip_pop(g)
	// what is scrolled out of sight takes no clicks
	for &z in a.zones[first:a.zone_count] {
		lo, hi := max(z.y, y0), min(z.y + z.h, y0 + h)
		z.y, z.h = lo, max(hi - lo, 0)
	}
	u.rail_scroll = clamp(u.rail_scroll, 0, max(y + 20 + u.rail_scroll - y0 - h, 0))
}

@(private = "file")
line_button :: proc(a: ^App, id: Zone_Id, label: string, x, y: f32, param := 0, color: u32 = TEXT) -> f32 {
	button(a, id, label, x - 10, y, 28, false, param, .UI, color)
	return 30
}

@(private = "file")
para :: proc(a: ^App, s: string, x: f32, y: ^f32, w: f32, color: u32 = TEXT_MUTED) {
	l := gx.gfx_label(&a.gfx, .UI_Small, s, w)
	h := l.h
	gx.draw_text(&a.gfx, .UI_Small, s, x, y^, color, 1, w)
	y^ += h + 8
}

@(private = "file")
rule :: proc(a: ^App, x: f32, y: ^f32, w: f32) {
	gx.fill_rect(&a.gfx, x, y^ + 6, w, 1, 0x303633)
	y^ += 20
}

@(private = "file")
page_voices :: proc(a: ^App, x, y0, w: f32) -> f32 {
	g := &a.gfx
	t := &a.tts
	r := &a.rd
	y := y0
	lib := tts_library(a)
	if t.sampling do y += pill_row(a, .Voice_Preview, "Stop sample", x, y, true, -1)

	n := 0
	for e in lib do if kind_tab(e.kind) == r.tab do n += 1
	gx.draw_text(g, .UI_Small, "YOUR VOICES", x, y, TEXT_MUTED)
	cs := fmt.tprintf("%d voice%s", n, n == 1 ? "" : "s")
	cw, _ := gx.measure_text(g, .UI_Small, cs)
	gx.draw_text(g, .UI_Small, cs, x + w - cw, y, ACCENT)
	y += 24
	bx := x
	for label, i in ([]string{"Breeze", "Qwen", "Supertonic"}) do bx += chip(a, .Voice_Tab, label, bx, y, 24, int(r.tab) == i, i) + 4
	y += 34
	switch r.tab {
	case .Breeze:     para(a, "Designed voices can vary between passages. A reference voice is steadier.", x, &y, w)
	case .Qwen:       para(a, "SeekerType has no Qwen engine yet, so these can't read here.", x, &y, w)
	case .Supertonic: para(a, "SeekerType has no Supertonic engine yet, so these can't read here.", x, &y, w)
	}
	if t.force_sapi && r.tab == .Breeze do para(a, "The Windows voice is selected. Choosing a voice here switches to Breeze 2.", x, &y, w, ATTENTION)
	if r.tab == .Breeze do y += line_button(a, .Reader_Page, "+ Create a voice", x, y, int(Voice_Page.Studio)) + 4
	if n == 0 do para(a, "No voices of this kind on this machine.", x, &y, w)

	narrator := t.force_sapi ? -2 : tts_narrator(a)
	for e, i in lib {
		if kind_tab(e.kind) != r.tab do continue
		on := i == narrator
		if on do gx.fill_round(g, x - 8, y, w + 16, 54, 6, 0x1a2721)
		COLORS := [?]u32{0x2f6f5e, 0x5a4b8a, 0x8a5a3c, 0x3c648a, 0x7a3f5e, 0x5f7a3a}
		slot: u32
		for c in transmute([]u8)e.name do slot = slot * 31 + u32(c)
		gx.fill_circle(g, x + 17, y + 27, 17, COLORS[slot % len(COLORS)])
		initial := strings.to_upper(e.name[:core.utf8_next(transmute([]u8)e.name, 0)], context.temp_allocator)
		iw, ih := gx.measure_text(g, .UI_Bold, initial)
		gx.draw_text(g, .UI_Bold, initial, x + 17 - iw / 2, y + 27 - ih / 2, 0xffffff)
		usable := md.voice_usable(e)
		text_w := w - 44 - (usable ? 74 : 0)
		gx.draw_text_line(g, .UI, e.name, x + 44, y + 7, on ? ACCENT : TEXT, text_w)
		sub: string
		switch e.kind {
		case .Reference:  sub = e.spec.instruction != "" ? "Breeze · directed reference" : "Breeze · reference"
		case .Design:     sub = fmt.tprintf("Design · %s", e.description)
		case .Qwen:       sub = "Qwen · reference"
		case .Supertonic: sub = "Supertonic · CPU"
		}
		gx.draw_text_line(g, .UI_Small, sub, x + 44, y + 29, TEXT_MUTED, text_w)
		if usable {
			playing := t.sampling && t.sample == i
			small(a, .Voice_Preview, playing ? "Stop" : "Preview", x + w, y + 3, i, false)
			small(a, .Voice_Use, on ? "Listen" : "Use", x + w, y + 28, i, on)
		}
		gx.fill_rect(g, x, y + 55, w, 1, 0x252b29)
		y += 58
	}

	y += 14
	gx.draw_text(g, .UI_Small, "CHARACTER VOICES", x, y, TEXT_MUTED)
	y += 22
	note := tts_note(a)
	for m, i in t.book.members {
		if m.note != note do continue
		lines := 0
		for l in t.book.lines do if l.note == note && l.name == m.name do lines += 1
		v := tts_voice_index(a, m.voice)
		gx.draw_text_line(g, .UI, m.name, x, y + 2, TEXT, w - 40)
		detail := v >= 0 ? fmt.tprintf("%s · %d passage%s", voice_name(a, v), lines, lines == 1 ? "" : "s") : "Voice missing · the narrator reads these"
		gx.draw_text_line(g, .UI_Small, detail, x, y + 22, v >= 0 ? TEXT_MUTED : ATTENTION, w - 40)
		button(a, .Cast_Remove, "×", x + w - 28, y + 8, 26, false, i, .UI)
		y += 48
	}
	can := t.active && t.current >= 0
	if t.force_sapi do para(a, "The Windows voice reads everyone. Character voices need Breeze 2.", x, &y, w)
	else do para(a, can ? "Give the current passage its own speaker." : "Listen first, then cast the passage you hear.", x, &y, w)
	if can do y += pill_row(a, .Cast_Open, "Cast current passage", x, y, false)

	rule(a, x, &y, w)
	gx.draw_text(g, .UI_Small, "LISTENING", x, y, TEXT_MUTED)
	y += 22
	if can {
		name, v := tts_speaker(a, t.current)
		who := name != "" ? fmt.tprintf("%s, %s", name, voice_name(a, v)) : voice_name(a, v)
		if t.breeze do para(a, fmt.tprintf("Current passage · %s", who), x, &y, w)
	}
	if _, ok := core.reader_mark(&t.book, note); ok do y += line_button(a, .Reader_Return, "★ Return to bookmark", x, y)
	if t.active do y += line_button(a, .Reader_End_Session, "End listening session", x, y)
	y += line_button(a, .Reader_Page, "Playback settings", x, y, int(Voice_Page.Settings))
	return y
}

// A pill on its own row; returns the row's height.
@(private = "file")
pill_row :: proc(a: ^App, id: Zone_Id, label: string, x, y: f32, primary: bool, param := 0, enabled := true) -> f32 {
	pill(a, id, label, x, y, primary, enabled, param, 30)
	return 42
}

// Right-aligned row button.
@(private = "file")
small :: proc(a: ^App, id: Zone_Id, label: string, right, y: f32, param: int, on: bool) {
	w, _ := gx.measure_text(&a.gfx, .UI_Small, label)
	button(a, id, label, right - w - 20, y, 24, on, param, .UI_Small)
}

@(private = "file")
page_settings :: proc(a: ^App, x, y0, w: f32) -> f32 {
	g := &a.gfx
	t := &a.tts
	v := &a.voice
	y := y0
	gx.draw_text(g, .UI_Small, "LISTENING SPEED", x, y, TEXT_MUTED)
	y += 24
	bx := x
	for s, i in ([]string{"0.85×", "1×", "1.15×", "1.3×"}) do bx += chip(a, .Reader_Speed, s, bx, y, 26, t.book.speed == core.READER_SPEEDS[i], core.READER_SPEEDS[i]) + 4
	y += 38
	para(a, "Pitch stays natural.", x, &y, w)
	y += 10

	gx.draw_text(g, .UI_Small, "READ WITH", x, y, TEXT_MUTED)
	y += 24
	breeze := tts_breeze_usable(a)
	bx = x
	bx += chip(a, .Voice_Engine, "Breeze 2", bx, y, 26, breeze) + 4
	chip(a, .Voice_Engine, "Windows voice", bx, y, 26, !breeze, 1)
	y += 40
	if v.tried && !v.ok do para(a, v.error, x, &y, w, TOOLBAR_ERROR)

	rule(a, x, &y, w)
	y += line_button(a, .Reader_Details, a.rd.details ? "Hide playback details" : "Playback details", x, y)
	if !a.rd.details do return y
	y += 4
	row :: proc(a: ^App, label, value: string, x: f32, y: ^f32, w: f32) {
		gx.draw_text(&a.gfx, .UI_Small, label, x, y^, TEXT_MUTED)
		gx.draw_text_line(&a.gfx, .UI_Small, value, x + 96, y^, TEXT, w - 96)
		y^ += 21
	}
	if breeze {
		row(a, "Engine", "Breeze 2, on this machine", x, &y, w)
		row(a, "State", v.loading ? "Loading…" : v.ok ? "Loaded" : "Loads when you press Listen", x, &y, w)
		if v.ok {
			row(a, "Runs on", string(v.device[:v.device_n]), x, &y, w)
			row(a, "Load time", fmt.tprintf("%.1f s", v.load_ms / 1000), x, &y, w)
			// one frame is 80 ms of speech
			if v.frames > 0 && v.synth_ms > 0 do row(a, "Speed", fmt.tprintf("%.1f× real time", f64(v.frames) * 80 / v.synth_ms), x, &y, w)
		}
		if t.active {
			row(a, "Ready ahead", fmt.tprintf("%.0f s", t.buffered_s), x, &y, w)
			row(a, "Gaps", fmt.tprintf("%d pause%s to catch up", t.underruns, t.underruns == 1 ? "" : "s"), x, &y, w)
		}
	} else {
		row(a, "Engine", "Windows speech (SAPI)", x, &y, w)
		row(a, "State", t.voice != nil ? "Ready" : "No Windows voice found", x, &y, w)
	}
	return y
}

@(private = "file")
input :: proc(a: ^App, f: Voice_Input, label, hint: string, x: f32, y: ^f32, w: f32) {
	gx.draw_text(&a.gfx, .UI_Small, label, x, y^, ACCENT)
	y^ += 20
	field_paint(a, &a.rd.fields[f], .Voice_Field, x, y^, w, 34, a.atlas.focus == .Voice_Field && a.rd.field == f, hint)
	a.zones[a.zone_count - 1].param = int(f)
	y^ += 46
}

@(private = "file")
page_studio :: proc(a: ^App, x, y0, w: f32) -> f32 {
	g := &a.gfx
	y := y0
	bx := x
	bx += chip(a, .Studio_Mode, "Design", bx, y, 26, !a.rd.clone) + 4
	chip(a, .Studio_Mode, "Clone recording", bx, y, 26, a.rd.clone, 1)
	y += 38
	if !a.rd.clone {
		para(a, "Describe its sound and delivery. Designs can vary between passages.", x, &y, w)
		input(a, .Name, "VOICE NAME", "Narrator name", x, &y, w)
		input(a, .Description, "DESCRIPTION", "Voice, accent and delivery", x, &y, w)
		para(a, "Example: Warm, low English voice; measured pace and gentle delivery.", x, &y, w)
		return y + pill_row(a, .Studio_Save, "Save narrator", x, y, true)
	}
	para(a, "SeekerType can't turn a recording into a voice yet. Voices cloned in R08 appear in your list.", x, &y, w, ATTENTION)
	// the form as R08 has it, drawn but not live
	for row in ([][2]string{{"VOICE NAME", "Narrator name"}, {"RECORDING", "A clean 3–30 second WAV"}, {"EXACT SPOKEN WORDS", "Every word in the WAV"}, {"VOICE DIRECTION · OPTIONAL", "Tone, emotion or pace"}}) {
		gx.draw_text(g, .UI_Small, row[0], x, y, 0x4b5552)
		gx.stroke_round(g, x, y + 20, w, 34, 6, 1, 0x252b29)
		gx.draw_text(g, .UI, row[1], x + 10, y + 27, 0x4b5552)
		y += 66
	}
	return y + pill_row(a, .Studio_Save, "Save reference voice", x, y, true, 0, false)
}

@(private = "file")
page_cast :: proc(a: ^App, x, y0, w: f32) -> f32 {
	g := &a.gfx
	r := &a.rd
	y := y0
	gx.draw_text(g, .UI_Small, fmt.tprintf("PASSAGE %d", r.cast_index + 1), x, y, ACCENT)
	y += 22
	text := string(r.excerpt[:r.excerpt_n])
	h := gx.gfx_label(g, .UI_Small, text, w - 24).h + 20
	gx.fill_round(g, x, y, w, h, 6, RAISED)
	gx.draw_text(g, .UI_Small, text, x + 12, y + 10, 0xc2cbc5, 1, w - 24)
	y += h + 14
	input(a, .Character, "CHARACTER NAME", "Who says this?", x, &y, w)
	first := true
	for m, i in a.tts.book.members do if m.note == r.cast_note {
		if first do gx.draw_text(g, .UI_Small, "ALREADY CAST", x, y, TEXT_MUTED)
		if first do y += 20
		first = false
		pill(a, .Cast_Assign, m.name, x, y, false, true, -1 - i, 26)
		y += 32
	}
	if !first do y += 8
	gx.draw_text(g, .UI_Small, "ASSIGN A VOICE", x, y, TEXT_MUTED)
	y += 22
	for e, i in tts_library(a) do if md.voice_usable(e) {
		gx.draw_text_line(g, .UI, e.name, x, y + 4, TEXT, w - 80)
		small(a, .Cast_Assign, "Assign", x + w, y + 2, i, false)
		y += 32
	}
	return y
}

// ------------------------------------------------------------------ input

@(private = "file")
assign :: proc(a: ^App, name, voice: string) {
	t := &a.tts
	r := &a.rd
	core.reader_cast(&t.book, r.cast_note, r.cast_key, name, voice)
	tts_book_save(a)
	open_page(a, .Voices)
	r.notice = "Character voice saved."
	// read the passage again in its new voice
	if t.active && t.breeze && tts_note(a) == r.cast_note && r.cast_index < len(t.keys) && t.keys[r.cast_index] == r.cast_key {
		tts_play(a, r.cast_index)
	}
}

voice_page_click :: proc(a: ^App, z: Zone) -> bool {
	t := &a.tts
	r := &a.rd
	#partial switch z.id {
	case .Footer_Voice:
		if a.drawer_open && a.atlas.rail == .Voice do a.drawer_open = false
		else do open_page(a, .Voices)
	case .Reader_Page:
		p := Voice_Page(z.param)
		if a.drawer_open && a.atlas.rail == .Voice && r.page == p do a.drawer_open = false
		else do open_page(a, p)
	case .Voice_Tab:
		r.tab = Voice_Tab(z.param)
	case .Voice_Preview:
		if z.param < 0 || (t.sampling && t.sample == z.param) {
			tts_sample_stop(a)
			return true
		}
		if a.mui.disabled {
			r.notice = "Models are off, so Breeze 2 can't play a sample."
			return true
		}
		if a.voice.tried && !a.voice.ok do vulkan_voice_retry(a)
		tts_sample(a, z.param)
	case .Voice_Use:
		if a.mui.disabled {
			r.notice = "Models are off, so only the Windows voice can read."
			return true
		}
		resume := t.active ? max(t.current, t.first) : -1
		changed := z.param != tts_narrator(a) || t.force_sapi
		if changed || !t.active {
			if a.voice.tried && !a.voice.ok do vulkan_voice_retry(a)
			core.reader_narrator_set(&t.book, tts_library(a)[z.param].key)
			t.book.windows = false
			tts_book_save(a)
			if resume >= 0 { // the same place, in the new voice
				if t.force_sapi do tts_stop(a)
				t.force_sapi = false
				tts_play(a, resume)
			} else {
				t.force_sapi = false
				tts_start(a, false)
			}
			r.notice = "Narrator saved. Character voices stay in place."
		} else do tts_pause(a, false)
		if !t.bar do t.bar, t.prev_drawer = true, false
	case .Voice_Field:
		r.field = Voice_Input(z.param)
		a.atlas.focus = .Voice_Field
	case .Studio_Mode:
		r.clone = z.param == 1
	case .Studio_Save:
		name := strings.trim_space(field_text(&r.fields[.Name]))
		description := strings.trim_space(field_text(&r.fields[.Description]))
		if name == "" || description == "" {
			r.notice = name == "" ? "Enter a narrator name." : "Describe the voice."
			return true
		}
		for d in t.book.designs do if d.name == name {
			r.notice = "You already have a voice with that name."
			return true
		}
		tts_library(a) // read before the new one joins it
		append(&t.book.designs, core.Voice_Design{strings.clone(name), strings.clone(description)})
		append(&t.library, md.voice_design_entry(name, description))
		tts_book_save(a)
		field_set(&r.fields[.Name], "")
		field_set(&r.fields[.Description], "")
		r.tab = .Breeze
		open_page(a, .Voices)
		r.notice = "Voice saved. Preview it, or press Use to hear your page."
	case .Cast_Open:
		if !t.active || t.current < 0 do return true
		tts_pause(a, true)
		p := t.plan.passages[t.current]
		s := string(a.ed.doc.blocks[p.block].text[p.lo:p.hi])
		n := min(len(s), len(r.excerpt))
		for n > 0 && n < len(s) && s[n] & 0xC0 == 0x80 do n -= 1
		r.excerpt_n = copy(r.excerpt[:], s[:n])
		r.cast_index, r.cast_key, r.cast_note = t.current, t.keys[t.current], tts_note(a)
		name, _ := core.reader_speaker(&t.book, r.cast_note, r.cast_key)
		field_set(&r.fields[.Character], name)
		open_page(a, .Cast)
		r.field = .Character
		a.atlas.focus = .Voice_Field
	case .Cast_Assign:
		if z.param < 0 { // someone already cast keeps their voice
			m := t.book.members[-1 - z.param]
			assign(a, strings.clone(m.name, context.temp_allocator), strings.clone(m.voice, context.temp_allocator))
			return true
		}
		name := strings.trim_space(field_text(&r.fields[.Character]))
		if name == "" {
			r.notice = "Enter a character name before assigning a voice."
			a.atlas.rail_scroll = 0
			return true
		}
		assign(a, name, tts_library(a)[z.param].key)
	case .Cast_Remove:
		core.reader_uncast(&t.book, z.param)
		tts_book_save(a)
		r.notice = "Removed. The narrator reads those passages now."
		// what is already voiced still has the old voice: voice it again from here
		if t.active && t.breeze {
			was := t.paused
			tts_play(a, max(t.current, t.first))
			if was do tts_pause(a, true)
		}
	case .Reader_Return:
		key, ok := core.reader_mark(&t.book, tts_note(a))
		if !ok do return true
		if !t.active || t.selection do tts_start(a, false)
		if !t.active do return true
		for k, i in t.keys do if k == key {
			tts_seek_passage(a, i)
			return true
		}
		r.notice = "The bookmarked passage has changed or gone."
	case .Reader_End_Session:
		tts_stop(a)
	case .Reader_Details:
		r.details = !r.details
	case .Reader_Speed:
		tts_set_speed(a, z.param)
	case .Voice_Engine:
		want_sapi := z.param == 1
		if !want_sapi && a.mui.disabled {
			set_status(a, "BREEZE 2 UNAVAILABLE / MODELS ARE OFF", true)
			return true
		}
		if !want_sapi && a.voice.tried && !a.voice.ok {
			tts_stop(a) // the Windows voice may be standing in
			vulkan_voice_retry(a)
			set_status(a, "BREEZE 2 / PRESS LISTEN TO TRY AGAIN")
		}
		if t.force_sapi != want_sapi {
			tts_stop(a)
			t.force_sapi = want_sapi
			t.book.windows = want_sapi
			tts_book_save(a)
		}
	case:
		return false
	}
	return true
}

reader_char :: proc(a: ^App, s: string) -> bool {
	if a.atlas.focus != .Voice_Field do return false
	field_insert(&a.rd.fields[a.rd.field], s)
	return true
}

reader_key :: proc(a: ^App, vk: u32) -> bool {
	if a.atlas.focus != .Voice_Field do return false
	if vk == 0x1B || vk == 0x0D {
		a.atlas.focus = .Editor
		return true
	}
	handled, _ := field_key(a, &a.rd.fields[a.rd.field], vk)
	return handled
}

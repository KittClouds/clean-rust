package main

// Reader, bound to a saved revision. Primary voice: Bionic Breeze 2 (bionic-audio a003) on
// the Vulkan worker, cloning the enrolled reader voice, streamed passage by passage; the
// passage being heard is painted through the narration layer. Fallback: Windows SAPI
// (word-level paint), used when Breeze is unavailable or with --sapi.

import "core:fmt"
import "core:hash"
import "core:math"
import win "core:sys/windows"
import core "../core"
import gx "../gfx"
import md "../models"

ISpVoice_VT :: struct {
	using unknown:            gx.IUnknown_VT,
	SetNotifySink:            rawptr,
	SetNotifyWindowMessage:   rawptr,
	SetNotifyCallbackFunction: rawptr,
	SetNotifyCallbackInterface: rawptr,
	SetNotifyWin32Event:      rawptr,
	WaitForNotifyEvent:       rawptr,
	GetNotifyEventHandle:     rawptr,
	SetInterest:              rawptr,
	GetEvents:                rawptr,
	GetInfo:                  rawptr,
	SetOutput:                rawptr,
	GetOutputObjectToken:     rawptr,
	GetOutputStream:          rawptr,
	Pause:                    proc "system" (this: rawptr) -> win.HRESULT,
	Resume:                   proc "system" (this: rawptr) -> win.HRESULT,
	SetVoice:                 rawptr,
	GetVoice:                 rawptr,
	Speak:                    proc "system" (this: rawptr, text: [^]u16, flags: u32, stream: ^u32) -> win.HRESULT,
	SpeakStream:              rawptr,
	GetStatus:                proc "system" (this: rawptr, status: ^SPVOICESTATUS, bookmark: rawptr) -> win.HRESULT,
	Skip:                     rawptr,
	SetPriority:              rawptr,
	GetPriority:              rawptr,
	SetAlertBoundary:         rawptr,
	GetAlertBoundary:         rawptr,
	SetRate:                  proc "system" (this: rawptr, rate: i32) -> win.HRESULT,
	GetRate:                  rawptr,
	SetVolume:                rawptr,
	GetVolume:                rawptr,
	WaitUntilDone:            rawptr,
	SetSyncSpeakTimeout:      rawptr,
	GetSyncSpeakTimeout:      rawptr,
	SpeakCompleteEvent:       rawptr,
	IsUISupported:            rawptr,
	DisplayUI:                rawptr,
}
ISpVoice :: struct {vt: ^ISpVoice_VT}

SPVOICESTATUS :: struct {
	current_stream:     u32,
	last_stream_queued: u32,
	last_result:        win.HRESULT,
	running_state:      u32,
	word_pos:           u32,
	word_len:           u32,
	sent_pos:           u32,
	sent_len:           u32,
	bookmark_id:        i32,
	phoneme_id:         u16,
	viseme_id:          i32,
	reserved1:          u32,
	reserved2:          u32,
}

SPF_ASYNC :: 1
SPF_PURGEBEFORESPEAK :: 2
SPF_IS_NOT_XML :: 0x10
SPRS_DONE :: 1

CLSID_SpVoice := win.GUID{0x96749377, 0x3391, 0x11D2, {0x9E, 0xE3, 0x00, 0xC0, 0x4F, 0x79, 0x73, 0x96}}
IID_ISpVoice := win.GUID{0x6C44DF74, 0x72B9, 0x4992, {0xA1, 0xEC, 0xEF, 0x99, 0x6E, 0x04, 0x22, 0xD4}}

Tts :: struct {
	voice:        ^ISpVoice,
	active:       bool,
	paused:       bool,
	plan:         core.Narration_Plan, // the whole note, or the selection
	keys:         [dynamic]u64,        // per passage: identity for casting and bookmarks
	chapters:     [dynamic]int,        // first passage of each chapter
	timeline:     core.Timeline,
	first:        int, // passage this run of the voice started at
	pos_s:        f32, // listening position at 1×
	buffered_s:   f32,
	underruns:    int,
	selection:    bool,
	shown:        int, // quarter seconds last painted
	first_stream: u32,
	last_stream:  u32,
	wide:         [dynamic]u16, // all passage texts, NUL separated
	wide_map:     [dynamic]u32, // UTF-16 index -> UTF-8 offset within the passage
	wide_start:   [dynamic]u32, // per passage voiced: start index into wide / wide_map
	current:      int,
	breeze:       bool, // this reading uses the Breeze voice
	force_sapi:   bool, // --sapi, or the Windows voice was chosen
	loading_said: bool,
	bar:          bool, // the Reader bar is open
	prev_drawer:  bool, // the right panel was open before the bar
	ended:        Reader_End,
	scrub:        f32,  // 0..1 while the scrubber is dragged
	sampling:     bool, // a short voice sample is playing instead of the note
	sample:       int,  // library index
	book:         core.Reader_Book,
	library:      [dynamic]md.Voice_Entry, // entries are never moved out while the app runs
	library_read: bool,
}

// Breeze is used unless it already failed this session (then SAPI takes over).
tts_breeze_usable :: proc(a: ^App) -> bool {
	return !a.tts.force_sapi && !a.mui.disabled && !(a.voice.tried && !a.voice.ok)
}

tts_init :: proc(a: ^App) {
	t := &a.tts
	hr := win.CoCreateInstance(&CLSID_SpVoice, nil, win.CLSCTX_ALL, &IID_ISpVoice, (^rawptr)(&t.voice))
	if hr < 0 do t.voice = nil
	t.wide = make([dynamic]u16, 0, 4096)
	t.wide_map = make([dynamic]u32, 0, 4096)
	t.wide_start = make([dynamic]u32, 0, 64)
	t.book.speed = 1000
}

tts_destroy :: proc(a: ^App) {
	t := &a.tts
	if t.voice != nil {
		t.voice.vt.Resume(t.voice)
		t.voice.vt.Speak(t.voice, nil, SPF_PURGEBEFORESPEAK, nil)
	}
	gx.com_release(&t.voice)
	core.narration_plan_destroy(&t.plan)
	core.timeline_destroy(&t.timeline)
	core.reader_book_destroy(&t.book)
	delete(t.keys)
	delete(t.chapters)
	delete(t.wide)
	delete(t.wide_map)
	delete(t.wide_start)
	// the voice library outlives the worker thread, which borrows its strings
}

// ------------------------------------------------------------------ voices

tts_library :: proc(a: ^App) -> []md.Voice_Entry {
	t := &a.tts
	if !t.library_read {
		t.library_read = true
		md.voice_library_read(md.VOICE_LIBRARY, &t.library)
		for d in t.book.designs do append(&t.library, md.voice_design_entry(d.name, d.description))
	}
	return t.library[:]
}

// Library index of a voice key, if it can speak here; -1 otherwise.
tts_voice_index :: proc(a: ^App, key: string) -> int {
	for e, i in tts_library(a) do if key != "" && e.key == key && md.voice_usable(e) do return i
	return -1
}

// The narrator's library index; -1 is the built-in default voice.
tts_narrator :: proc(a: ^App) -> int {
	if i := tts_voice_index(a, a.tts.book.narrator); i >= 0 do return i
	for e, i in tts_library(a) do if e.spec.asset == md.READER_VOICE do return i
	return -1
}

// Which note casting and bookmarks belong to: its stable id, or the Hall chapter.
tts_note :: proc(a: ^App) -> u64 {
	if a.hall.active {
		b := &a.hall.bind
		return hash.fnv64a(transmute([]u8)fmt.tprintf("%s/%s/%d", b.book_id, b.chapter_key, b.variant_index)) | 1 << 63
	}
	if a.note < 0 || a.note >= len(a.ws.notes) do return 0
	return core.workspace_entry_id(&a.ws, a.ws.notes[a.note].rel, .Note)
}

// Who reads passage k: the character's name (empty for the narrator) and library index.
tts_speaker :: proc(a: ^App, k: int) -> (name: string, voice: int) {
	t := &a.tts
	voice = tts_narrator(a)
	if k < 0 || k >= len(t.keys) do return
	who, key := core.reader_speaker(&t.book, tts_note(a), t.keys[k])
	if i := tts_voice_index(a, key); i >= 0 do return who, i
	return
}

@(private = "file")
spec_of :: proc(a: ^App, voice: int) -> md.Voice_Spec {
	if voice >= 0 do return tts_library(a)[voice].spec
	return {asset = md.READER_VOICE, seed = 42}
}

tts_book_save :: proc(a: ^App) {
	if !a.layout.ready do return // benches keep nothing
	if !core.workspace_save_reader(&a.ws, &a.tts.book) do set_status(a, "READER SETTINGS NOT SAVED", true)
}

// ------------------------------------------------------------------ transport

// `again`: Replay or Retry, which repeats a selection that was read (tts_repeats).
tts_start :: proc(a: ^App, selection_only: bool, again := false) {
	t := &a.tts
	if !tts_breeze_usable(a) && t.voice == nil {
		t.ended = .Failed
		set_status(a, "READER UNAVAILABLE / NO SAPI VOICE", true)
		return
	}
	if !a.lease.valid do return
	// the reader binds to a saved revision
	if a.ed.dirty && !save_note(a, false) {
		t.ended = .Failed
		set_status(a, "READER BLOCKED / SAVE THE NOTE FIRST", true)
		return
	}
	repeat := again && tts_repeats(a)
	tts_stop(a)
	if repeat {
		tts_play(a, 0)
		return
	}
	t.selection = selection_only && !core.selection_empty(a.ed.sel)
	core.narration_plan_build(&t.plan, &a.ed, 0, t.selection)
	core.passage_keys(&t.plan, &a.ed, &t.keys)
	core.passage_chapters(&t.plan, &a.ed, &t.chapters)
	core.timeline_reset(&t.timeline, &t.plan)
	from := 0
	if !t.selection do for from < len(t.plan.passages) && t.plan.passages[from].block < a.ed.sel.head.block do from += 1
	if from >= len(t.plan.passages) {
		set_status(a, "NOTHING TO READ")
		return
	}
	tts_play(a, from)
}

tts_repeats :: proc(a: ^App) -> bool {
	t := &a.tts
	return !t.active && core.reader_repeats(&t.plan, a.ed.doc.revision, t.selection, t.ended == .Completed || t.ended == .Failed)
}

// Voices the plan from passage `from`, replacing what is playing.
tts_play :: proc(a: ^App, from: int) {
	t := &a.tts
	if from < 0 || from >= len(t.plan.passages) || t.plan.revision != a.ed.doc.revision do return
	if t.active do voice_halt(a)
	todo := t.plan.passages[from:]
	t.first, t.paused = from, false
	t.pos_s = core.timeline_start(&t.timeline, from)
	t.active = true
	win.SetTimer(a.hwnd, TIMER_TTS, 50, nil)
	invalidate(a)
	if tts_breeze_usable(a) {
		texts := make([]string, len(todo), context.temp_allocator)
		specs := make([]md.Voice_Spec, len(todo), context.temp_allocator)
		for p, k in todo {
			texts[k] = string(a.ed.doc.blocks[p.block].text[p.lo:p.hi])
			_, v := tts_speaker(a, from + k)
			specs[k] = spec_of(a, v)
		}
		t.breeze = true
		t.current = -1
		t.loading_said = a.voice.ok
		vulkan_speak(a, texts, specs, from, t.book.speed)
		core.highlight_clear(&a.ed.highlights, .Narration)
		if !a.voice.ok do set_status(a, "READER / LOADING BREEZE 2 VOICE", false, 8000)
		return
	}
	t.breeze = false
	clear(&t.wide)
	clear(&t.wide_map)
	clear(&t.wide_start)
	for p in todo {
		append(&t.wide_start, u32(len(t.wide)))
		s := string(a.ed.doc.blocks[p.block].text[p.lo:p.hi])
		w := gx.gfx_utf16(&a.gfx, s, nil)
		// map UTF-16 -> UTF-8 within the passage
		i := 0
		for u in w {
			append(&t.wide, u)
			append(&t.wide_map, u32(i))
			if u < 0xD800 || u > 0xDBFF {
				// advance one code point in s
				if i < len(s) do i = core.utf8_next(transmute([]u8)s, i)
			}
		}
		append(&t.wide, 0)
		append(&t.wide_map, u32(len(s)))
	}
	sapi_rate(t)
	t.first_stream = 0
	for _, k in todo {
		stream: u32
		t.voice.vt.Speak(t.voice, &t.wide[t.wide_start[k]], SPF_ASYNC | SPF_IS_NOT_XML, &stream)
		if k == 0 do t.first_stream = stream
		t.last_stream = stream
	}
	t.current = from
	core.narration_paint(&a.ed, &t.plan, from, 0, 0)
}

@(private = "file")
sapi_rate :: proc(t: ^Tts) {
	// SAPI's scale: +10 is about three times as fast
	if t.voice != nil do t.voice.vt.SetRate(t.voice, i32(math.round(10 * math.ln(f32(t.book.speed) / 1000) / math.ln(f32(3)))))
}

// Silences whichever voice is reading.
@(private = "file")
voice_halt :: proc(a: ^App) {
	t := &a.tts
	if t.breeze do vulkan_speak_stop(a)
	else if t.voice != nil {
		t.voice.vt.Speak(t.voice, nil, SPF_PURGEBEFORESPEAK, nil)
		if t.paused do t.voice.vt.Resume(t.voice) // a paused SAPI voice would hold the next reading too
	}
}

tts_stop :: proc(a: ^App) {
	t := &a.tts
	tts_sample_stop(a)
	if !t.active do return
	voice_halt(a)
	t.breeze = false
	t.active = false
	t.paused = false
	t.ended = .Stopped
	if a.drag == .Scrub do on_mouse_up(a)
	win.KillTimer(a.hwnd, TIMER_TTS)
	core.highlight_clear(&a.ed.highlights, .Narration)
	invalidate(a)
}

tts_pause :: proc(a: ^App, on: bool) {
	t := &a.tts
	if !t.active || t.paused == on do return
	t.paused = on
	if t.breeze do vulkan_pause(a, on)
	else if on do t.voice.vt.Pause(t.voice)
	else do t.voice.vt.Resume(t.voice)
	invalidate(a)
}

// Jumps to a passage and offset. What is already voiced plays at once; otherwise the voice
// starts again from that passage.
@(private = "file")
seek_to :: proc(a: ^App, passage: int, offset: f32) {
	t := &a.tts
	if !t.active do return
	if t.breeze && vulkan_seek(a, passage - t.first, offset) {
		t.pos_s = core.timeline_start(&t.timeline, passage) + offset
		tts_poll(a)
		return
	}
	was := t.paused
	tts_play(a, passage)
	if was do tts_pause(a, true)
}

tts_seek_passage :: proc(a: ^App, passage: int) {seek_to(a, passage, 0)}

// `seconds` at 1×.
tts_seek :: proc(a: ^App, seconds: f32) {
	k, offset := core.timeline_locate(&a.tts.timeline, seconds)
	seek_to(a, k, offset)
}

tts_chapter :: proc(a: ^App, step: int) {
	t := &a.tts
	if !t.active || len(t.chapters) == 0 do return
	c := core.chapter_of(t.chapters[:], max(t.current, t.first))
	tts_seek_passage(a, t.chapters[clamp(c + step, 0, len(t.chapters) - 1)])
}

tts_set_speed :: proc(a: ^App, speed: int) {
	t := &a.tts
	t.book.speed = speed
	tts_book_save(a)
	if t.active && t.breeze do vulkan_set_speed(a, speed)
	else if !t.sampling do sapi_rate(t)
	invalidate(a)
}

// ------------------------------------------------------------------ samples

VOICE_SAMPLE :: "The rain had stopped. She opened the old book and smiled. At last, the journey could begin."

// Plays a short sample. Never changes the narrator, the text or its paint.
tts_sample :: proc(a: ^App, voice: int) {
	t := &a.tts
	tts_stop(a)
	t.sampling, t.sample, t.breeze = true, voice, true
	vulkan_speak(a, {VOICE_SAMPLE}, {spec_of(a, voice)}, 0, t.book.speed)
	win.SetTimer(a.hwnd, TIMER_TTS, 50, nil)
}

tts_sample_stop :: proc(a: ^App) {
	t := &a.tts
	if !t.sampling do return
	t.sampling, t.breeze = false, false
	vulkan_speak_stop(a)
	win.KillTimer(a.hwnd, TIMER_TTS)
	invalidate(a)
}

// ------------------------------------------------------------------ progress

tts_poll :: proc(a: ^App) {
	t := &a.tts
	if t.sampling {
		nv := vulkan_worker_poll(a)
		if nv.failed || nv.finished {
			tts_sample_stop(a)
			if nv.failed do set_status(a, a.voice.tried && !a.voice.ok ? a.voice.error : "VOICE SAMPLE FAILED", true)
		}
		return
	}
	if !t.active do return
	if t.plan.revision != a.ed.doc.revision {
		tts_stop(a)
		t.ended = .Changed
		return
	}
	if t.breeze {
		tts_poll_breeze(a)
		return
	}
	if t.voice == nil || t.paused do return
	st: SPVOICESTATUS
	if t.voice.vt.GetStatus(t.voice, &st, nil) < 0 do return
	if st.running_state == SPRS_DONE && st.current_stream >= t.last_stream {
		finished(a)
		return
	}
	idx := int(st.current_stream) - int(t.first_stream)
	if idx < 0 || idx >= len(t.wide_start) do return
	base := t.wide_start[idx]
	wl, wh := 0, 0
	if st.word_len > 0 {
		a0 := base + st.word_pos
		a1 := base + st.word_pos + st.word_len
		if int(a1) < len(t.wide_map) {
			wl = int(t.wide_map[a0])
			wh = int(t.wide_map[a1])
		}
	}
	k := t.first + idx
	p := t.plan.passages[k]
	t.pos_s = core.timeline_start(&t.timeline, k) + core.timeline_seconds(&t.timeline, k) * f32(wl) / f32(max(p.hi - p.lo, 1))
	t.current = k
	core.narration_paint(&a.ed, &t.plan, k, wl, wh)
	follow(a)
	invalidate(a)
}

@(private = "file")
finished :: proc(a: ^App) {
	tts_stop(a)
	a.tts.ended = .Completed
	set_status(a, "READER FINISHED")
}

// Keeps the spoken passage in view.
@(private = "file")
follow :: proc(a: ^App) {
	p := a.tts.plan.passages[a.tts.current]
	c := caret_rect(a, core.Doc_Pos{p.block, int(p.lo)})
	v := &a.view
	if c.y < v.scroll + 20 || c.y + c.h > v.scroll + v.vh - 40 {
		v.scroll = clamp(c.y - v.vh * 0.3, 0, max(v.content_h - v.vh, 0))
	}
}

@(private = "file")
tts_poll_breeze :: proc(a: ^App) {
	t := &a.tts
	nv := vulkan_worker_poll(a)
	if nv.failed || nv.finished do vulkan_trace_view(nv)
	if nv.failed {
		voice_failed := a.voice.tried && !a.voice.ok
		from := t.first
		tts_stop(a)
		t.ended = .Failed
		if voice_failed && t.voice != nil {
			// the voice never loaded: read with SAPI instead, and say why
			tts_play(a, from)
			set_status(a, fmt.tprintf("READER / SAPI FALLBACK / %s", a.voice.error), true, 8000)
		} else {
			set_status(a, voice_failed ? fmt.tprintf("READER UNAVAILABLE / %s", a.voice.error) : "READER STOPPED / AUDIO OUTPUT OR SYNTHESIS FAILED", true)
		}
		return
	}
	if nv.finished {
		finished(a)
		return
	}
	if a.voice.ok && !t.loading_said {
		t.loading_said = true
		set_status(a, fmt.tprintf("READER / BREEZE 2 / LOADED IN %.0f MS", a.voice.load_ms))
	}
	t.buffered_s, t.underruns = nv.buffered_s, nv.underruns
	if nv.passage < 0 || (nv.played_s == 0 && nv.passage == 0 && nv.buffered_s < 1) do return // still preparing
	k := t.first + nv.passage
	t.pos_s = core.timeline_start(&t.timeline, k) + nv.offset_s
	if q := int(t.pos_s * 4); q != t.shown {
		t.shown = q
		if t.bar do invalidate(a)
	}
	if k == t.current do return
	t.current = k
	core.narration_paint(&a.ed, &t.plan, k, 0, 0)
	follow(a)
	invalidate(a)
}

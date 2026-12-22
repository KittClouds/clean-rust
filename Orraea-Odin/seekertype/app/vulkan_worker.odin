package main

// Vulkan worker: one thread owns both raw-Vulkan engines, bionic-nli (relation
// adjudication) and bionic-audio Breeze 2 (the reader voice), and rebinds vendor:vulkan's
// entry points before each call (models/vkshare.odin). A second thread plays the
// narration PCM through WASAPI as it is produced.
//
//   Nli    judge open review candidates (R08 NLI stage); verdicts cached by evidence hash
//   Speak  narrate passages (R08 Listen → phoenix-breeze-voices-worker), streamed:
//          passage k's PCM is appended as 320 ms chunks arrive; playback starts with the
//          first chunk. NLI batches run between passages while playback is > 6 s behind.

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import win "core:sys/windows"
import core "../core"
import md "../models"

WM_APP_VULKAN_DONE :: u32(0x8000 + 3)
NARRATION_LEAD_SAMPLES :: 6 * md.VOICE_RATE
// Playback cushion (after R08's startup buffer): hold this much audio before starting,
// and after running dry, pause and refill to it rather than playing fragments.
PLAYBACK_CUSHION_SAMPLES :: md.VOICE_RATE

Voice_Status :: struct {
	tried, ok, loading: bool,
	error:     string, // static
	device:    [64]u8,
	device_n:  int,
	voice_id:  [16]u8,
	voice_n:   int,
	load_ms:   f64,
	frames:    int, // generated this session
	synth_ms:  f64,
}

Vulkan_Worker :: struct {
	app:      ^App,
	mutex:    sync.Mutex,
	cond:     sync.Cond,
	worker:   ^thread.Thread,
	player:   ^thread.Thread,
	stop:     bool,
	// requests, under mutex
	nli_jobs:    [dynamic][]Nli_Item,
	speak_texts: [dynamic]string, // owned; taken by the worker
	speak_specs: [dynamic]md.Voice_Spec, // one per passage; strings live as long as the app
	speak_first: int, // passage number of speak_texts[0]
	speak_new:   bool,
	// owned by the worker thread
	nli:       md.Nli,
	nli_cache: map[u64]md.Nli_Verdict,
	voice:     md.Voice,
	// results, under mutex
	changed:     bool,
	nli_status:  Nli_Status,
	nli_results: [dynamic]Nli_Result,
	nli_batches: int,
	voice_st:    Voice_Status,
	// narration stream, under mutex
	seq:         u64, // current narration; bumped by speak and by stop
	speaking:    bool,
	pcm:         [dynamic]i16,
	starts:      [dynamic]int, // per passage: first sample, -1 until synthesis reaches it
	synth_done:  bool,
	synth_failed: bool,
	played:      int, // samples heard (estimate: written minus endpoint padding)
	finished:    bool,
	out_error:   bool,
	// transport, under mutex
	paused:      bool,
	speed:       int, // thousandths
	play_from:   int, // sample playback (re)starts at when play_gen changes
	play_gen:    u64,
	underruns:   int,
}

// Opt-in trace: set SEEKERTYPE_TRACE to a file path.
@(private = "file")
g_trace_mutex: sync.Mutex

trace :: proc(format: string, args: ..any) {
	path := os.get_env("SEEKERTYPE_TRACE", context.temp_allocator)
	if path == "" do return
	sync.mutex_lock(&g_trace_mutex)
	defer sync.mutex_unlock(&g_trace_mutex)
	line := fmt.tprintf("%d %s\n", time.to_unix_nanoseconds(time.now()) / 1_000_000, fmt.tprintf(format, ..args))
	f, err := os.open(path, {.Write, .Create, .Append})
	if err != nil do return
	defer os.close(f)
	_, _ = os.write_string(f, line)
}

@(private = "file")
nli_items_destroy :: proc(items: []Nli_Item) {
	for r in items {
		delete(r.premise)
		delete(r.a_name)
		delete(r.c_name)
	}
	delete(items)
}

vulkan_worker_init :: proc(a: ^App) {
	w := &a.vulkan
	w.app = a
	w.nli_jobs = make([dynamic][]Nli_Item, 0, 4)
	w.speak_texts = make([dynamic]string, 0, 64)
	w.speak_specs = make([dynamic]md.Voice_Spec, 0, 64)
	w.speed = 1000
	w.nli_cache = make(map[u64]md.Nli_Verdict)
	w.nli_results = make([dynamic]Nli_Result, 0, 64)
	w.pcm = make([dynamic]i16, 0, 30 * md.VOICE_RATE)
	w.starts = make([dynamic]int, 0, 64)
}

@(private = "file")
vulkan_start_threads :: proc(w: ^Vulkan_Worker) {
	if w.worker == nil {
		t := thread.create(vulkan_worker_proc, .Normal, "seekertype-vulkan")
		if t != nil {
			t.data = w
			w.worker = t
			thread.start(t)
		}
	}
}

vulkan_push_nli :: proc(a: ^App, items: []Nli_Item) {
	w := &a.vulkan
	sync.mutex_lock(&w.mutex)
	vulkan_start_threads(w)
	append(&w.nli_jobs, items)
	sync.cond_signal(&w.cond)
	sync.mutex_unlock(&w.mutex)
}

// Starts narrating `texts` (one per passage, numbered from `first`), each in its voice;
// replaces any narration in progress.
vulkan_speak :: proc(a: ^App, texts: []string, specs: []md.Voice_Spec, first, speed: int) {
	w := &a.vulkan
	sync.mutex_lock(&w.mutex)
	vulkan_start_threads(w)
	if w.player == nil {
		p := thread.create(player_proc, .High, "seekertype-audio")
		if p != nil {
			p.data = w
			w.player = p
			thread.start(p)
		}
	}
	for s in w.speak_texts do delete(s)
	clear(&w.speak_texts)
	for s in texts do append(&w.speak_texts, strings.clone(s))
	clear(&w.speak_specs)
	append(&w.speak_specs, ..specs)
	w.speak_first = first
	w.paused, w.speed, w.play_from, w.underruns = false, speed, 0, 0
	w.seq += 1
	w.speaking = true
	w.speak_new = true
	clear(&w.pcm)
	clear(&w.starts)
	for _ in texts do append(&w.starts, -1)
	w.synth_done, w.synth_failed, w.finished, w.out_error = false, false, false, false
	w.played = 0
	sync.cond_broadcast(&w.cond)
	sync.mutex_unlock(&w.mutex)
}

vulkan_pause :: proc(a: ^App, on: bool) {
	w := &a.vulkan
	sync.mutex_lock(&w.mutex)
	w.paused = on
	sync.mutex_unlock(&w.mutex)
}

vulkan_set_speed :: proc(a: ^App, speed: int) {
	w := &a.vulkan
	sync.mutex_lock(&w.mutex)
	if w.speed != speed {
		w.speed = speed
		w.play_from = w.played
		w.play_gen += 1
	}
	sync.mutex_unlock(&w.mutex)
}

// Jumps to `seconds` into passage k of this narration. False when it isn't voiced yet.
vulkan_seek :: proc(a: ^App, k: int, seconds: f32) -> bool {
	w := &a.vulkan
	sync.mutex_lock(&w.mutex)
	defer sync.mutex_unlock(&w.mutex)
	if k < 0 || k >= len(w.starts) || w.starts[k] < 0 || w.finished do return false
	at := w.starts[k] + int(seconds * md.VOICE_RATE)
	if at >= len(w.pcm) do return false
	w.play_from, w.played = at, at
	w.play_gen += 1
	return true
}

// Lets the next Listen try loading Breeze 2 again (e.g. the GPU was full before).
vulkan_voice_retry :: proc(a: ^App) {
	w := &a.vulkan
	sync.mutex_lock(&w.mutex)
	if w.voice_st.tried && !w.voice_st.ok do w.voice_st = {}
	a.voice = w.voice_st
	sync.mutex_unlock(&w.mutex)
}

vulkan_speak_stop :: proc(a: ^App) {
	w := &a.vulkan
	sync.mutex_lock(&w.mutex)
	w.seq += 1
	w.speaking = false
	w.speak_new = false
	for s in w.speak_texts do delete(s)
	clear(&w.speak_texts)
	clear(&w.pcm)
	clear(&w.starts)
	sync.cond_broadcast(&w.cond)
	sync.mutex_unlock(&w.mutex)
}

vulkan_worker_stop :: proc(a: ^App) {
	w := &a.vulkan
	sync.mutex_lock(&w.mutex)
	w.stop = true
	w.speaking = false
	w.seq += 1
	sync.cond_broadcast(&w.cond)
	sync.mutex_unlock(&w.mutex)
	if w.player != nil {
		thread.join(w.player)
		thread.destroy(w.player)
	}
	if w.worker != nil {
		thread.join(w.worker)
		thread.destroy(w.worker)
	} else {
		delete(w.nli_cache)
	}
	for j in w.nli_jobs do nli_items_destroy(j)
	delete(w.nli_jobs)
	for s in w.speak_texts do delete(s)
	delete(w.speak_texts)
	delete(w.speak_specs)
	delete(w.nli_results)
	delete(w.pcm)
	delete(w.starts)
}

// ------------------------------------------------------------------ worker thread

@(private = "file")
Speak_Ctx :: struct {
	w:   ^Vulkan_Worker,
	seq: u64,
}

@(private = "file")
on_pcm :: proc(ud: rawptr, pcm: []i16, f: []f32, codes: []i32, n_frames: int) {
	c := (^Speak_Ctx)(ud)
	w := c.w
	sync.mutex_lock(&w.mutex)
	if w.seq == c.seq do append(&w.pcm, ..pcm)
	n, played := len(w.pcm), w.played
	sync.mutex_unlock(&w.mutex)
	trace("chunk +%d pcm=%d played=%d lead_ms=%d", len(pcm), n, played, (n - played) * 1000 / md.VOICE_RATE)
}

@(private = "file")
post :: proc(w: ^Vulkan_Worker) {
	sync.mutex_lock(&w.mutex)
	w.changed = true
	sync.mutex_unlock(&w.mutex)
	if w.app.hwnd != nil do _ = win.PostMessageW(w.app.hwnd, WM_APP_VULKAN_DONE, 0, 0)
}

// One NLI batch (worker thread, mutex not held).
@(private = "file")
run_nli :: proc(w: ^Vulkan_Worker, items: []Nli_Item) {
	t0 := time.tick_now()
	if !w.nli_status.tried {
		md.nli_open(&w.nli)
	}
	out := make([dynamic]Nli_Result, 0, len(items))
	defer delete(out)
	for r in items {
		res := Nli_Result{key = r.key, hash = r.hash}
		if v, hit := w.nli_cache[r.hash]; hit {
			res.verdict, res.ok = v, true
		} else if w.nli.ok {
			res.verdict, res.ok = md.nli_judge(&w.nli, r.premise, r.a_name, r.ra, r.c_name, r.rc)
			if res.ok do w.nli_cache[r.hash] = res.verdict
		}
		append(&out, res)
		free_all(context.temp_allocator)
	}
	sync.mutex_lock(&w.mutex)
	ns := &w.nli_status
	ns.tried = true
	ns.ok = w.nli.ok
	ns.error = w.nli.error
	ns.device_n = copy(ns.device[:], w.nli.device)
	ns.load_ms = w.nli.load_ms
	ns.judged, ns.pairs = w.nli.judged, w.nli.pairs
	ns.batch_ms = time.duration_milliseconds(time.tick_since(t0))
	ns.batch_n = len(items)
	for r in out do append(&w.nli_results, r)
	w.nli_batches += 1
	sync.mutex_unlock(&w.mutex)
	nli_items_destroy(items)
	post(w)
}

@(private = "file")
take_nli :: proc(w: ^Vulkan_Worker) -> (items: []Nli_Item, ok: bool) {
	if len(w.nli_jobs) == 0 do return nil, false
	items = w.nli_jobs[0]
	ordered_remove(&w.nli_jobs, 0)
	return items, true
}

@(private = "file")
vulkan_worker_proc :: proc(t: ^thread.Thread) {
	context = runtime.default_context()
	w := (^Vulkan_Worker)(t.data)
	for {
		sync.mutex_lock(&w.mutex)
		for !w.stop && !w.speak_new && len(w.nli_jobs) == 0 do sync.cond_wait(&w.cond, &w.mutex)
		if w.stop {
			for j in w.nli_jobs do nli_items_destroy(j)
			clear(&w.nli_jobs)
			sync.mutex_unlock(&w.mutex)
			md.voice_close(&w.voice)
			md.nli_close(&w.nli)
			delete(w.nli_cache)
			return
		}
		if !w.speak_new {
			items, _ := take_nli(w)
			sync.mutex_unlock(&w.mutex)
			run_nli(w, items)
			continue
		}
		// narration: take the passages
		w.speak_new = false
		seq := w.seq
		texts := make([]string, len(w.speak_texts))
		copy(texts, w.speak_texts[:])
		clear(&w.speak_texts) // ownership moves to texts
		specs := make([]md.Voice_Spec, len(texts))
		copy(specs, w.speak_specs[:])
		first := w.speak_first
		need_load := !w.voice_st.tried
		if need_load do w.voice_st.loading = true
		sync.mutex_unlock(&w.mutex)
		if need_load {
			post(w)
			md.voice_close(&w.voice) // clears what an earlier failed load left behind
			md.voice_open(&w.voice)
			sync.mutex_lock(&w.mutex)
			vs := &w.voice_st
			vs.tried, vs.ok, vs.loading = true, w.voice.ok, false
			vs.error = w.voice.error
			vs.device_n = copy(vs.device[:], w.voice.device)
			vs.voice_n = copy(vs.voice_id[:], w.voice.voice_id)
			vs.load_ms = w.voice.load_ms
			if !w.voice.ok do w.synth_failed = true
			sync.mutex_unlock(&w.mutex)
			trace("voice open ok=%v err=%s ms=%.0f", w.voice.ok, w.voice.error, w.voice.load_ms)
			post(w)
		}
		sc := Speak_Ctx{w, seq}
		failed := !w.voice.ok
		for text, k in texts {
			if failed do break
			sync.mutex_lock(&w.mutex)
			current := w.seq == seq && !w.stop
			if current do w.starts[k] = len(w.pcm)
			items: []Nli_Item
			has_nli := false
			if current && len(w.pcm) - w.played > NARRATION_LEAD_SAMPLES do items, has_nli = take_nli(w)
			sync.mutex_unlock(&w.mutex)
			if !current {
				if has_nli do nli_items_destroy(items)
				break
			}
			if has_nli do run_nli(w, items) // playback is well ahead: let the review catch up
			t0 := time.tick_now()
			frames, ok := md.voice_speak(&w.voice, text, first + k, on_pcm, &sc, &specs[k])
			trace("passage %d frames=%d ok=%v ms=%.0f pcm=%d played=%d nli=%v text=%q", k, frames, ok, time.duration_milliseconds(time.tick_since(t0)), len(w.pcm), w.played, has_nli, text)
			sync.mutex_lock(&w.mutex)
			w.voice_st.frames += frames
			w.voice_st.synth_ms += time.duration_milliseconds(time.tick_since(t0))
			if !ok && w.seq == seq do w.synth_failed = true
			sync.mutex_unlock(&w.mutex)
			if !ok do failed = true
			free_all(context.temp_allocator)
		}
		for s in texts do delete(s)
		delete(texts)
		delete(specs)
		sync.mutex_lock(&w.mutex)
		if w.seq == seq do w.synth_done = true
		sync.mutex_unlock(&w.mutex)
		post(w)
	}
}

// ------------------------------------------------------------------ player thread

@(private = "file")
player_proc :: proc(t: ^thread.Thread) {
	context = runtime.default_context()
	w := (^Vulkan_Worker)(t.data)
	win.CoInitializeEx(nil, .MULTITHREADED)
	defer win.CoUninitialize()
	o: Audio_Out
	opened := audio_out_open(&o)
	trace("audio out opened=%v rate=%d ch=%d f32=%v buf=%d", opened, o.rate, o.channels, o.is_f32, o.buf_frames)
	defer audio_out_close(&o)
	my_seq, my_gen: u64
	written := 0 // output frames written since base
	base := 0    // sample playback started from
	speed := 1000
	st: core.Stretch
	defer delete(st.out)
	for {
		sync.mutex_lock(&w.mutex)
		if w.stop {
			sync.mutex_unlock(&w.mutex)
			return
		}
		if !opened {
			if w.speaking && !w.out_error {
				w.out_error = true
				w.finished = true
				w.changed = true
				if w.app.hwnd != nil do _ = win.PostMessageW(w.app.hwnd, WM_APP_VULKAN_DONE, 0, 0)
			}
			sync.mutex_unlock(&w.mutex)
			time.sleep(50 * time.Millisecond)
			continue
		}
		if w.seq != my_seq || w.play_gen != my_gen {
			audio_out_stop(&o)
			my_seq, my_gen = w.seq, w.play_gen
			written, base, speed = 0, w.play_from, w.speed
			core.stretch_reset(&st, f64(speed) / 1000)
		}
		if !w.speaking || w.finished {
			sync.mutex_unlock(&w.mutex)
			time.sleep(20 * time.Millisecond)
			continue
		}
		if w.paused {
			audio_out_pause(&o)
			sync.mutex_unlock(&w.mutex)
			time.sleep(20 * time.Millisecond)
			continue
		}
		pad := int(audio_out_padding(&o))
		step := f64(o.rate) / f64(md.VOICE_RATE)
		// at 1× the voice plays untouched; any other speed goes through the time-stretch
		pcm, complete := w.pcm[min(base, len(w.pcm)):], w.synth_done
		if speed != 1000 {
			core.stretch_push(&st, pcm, w.synth_done, int(f64(written) / step) + 2 * md.VOICE_RATE)
			pcm, complete = st.out[:], st.done
		}
		n := len(pcm)
		// frames whose two interpolation taps exist (all of them once synthesis is done)
		ready := complete ? int(f64(n) * step) : int(f64(max(n - 1, 0)) * step)
		space := int(o.buf_frames) - pad
		todo := min(space, ready - written)
		if todo > 0 && n > 0 {
			if audio_out_write(&o, pcm, u32(md.VOICE_RATE), written, todo) do written += todo
		}
		if !o.running {
			// start (or resume after running dry) only with a cushion queued, or at the end
			queued := n - int(f64(written - int(audio_out_padding(&o))) / step)
			if complete || queued >= PLAYBACK_CUSHION_SAMPLES do audio_out_start(&o)
		} else if !complete && audio_out_padding(&o) == 0 {
			trace("UNDERRUN pause to refill written=%d pcm=%d", written, n)
			audio_out_pause(&o)
			w.underruns += 1
		}
		heard := max(written - int(audio_out_padding(&o)), 0)
		w.played = min(base + int(f64(heard) / step * f64(speed) / 1000), len(w.pcm))
		if complete && written >= int(f64(n) * step) && audio_out_padding(&o) == 0 {
			trace("finished written=%d n=%d played=%d", written, n, w.played)
			trace_wav(w.pcm[:])
			w.finished = true
			audio_out_stop(&o)
		}
		w.changed = true
		sync.mutex_unlock(&w.mutex)
		time.sleep(10 * time.Millisecond)
	}
}

// ------------------------------------------------------------------ UI side

Narration_View :: struct {
	speaking, loading, finished, failed: bool,
	passage: int, // within this narration
	offset_s: f32, // into the passage
	played_s: f64,
	buffered_s: f32,
	underruns: int,
}

// UI thread: verdicts for the review, voice status, and where narration is.
vulkan_worker_poll :: proc(a: ^App) -> Narration_View {
	w := &a.vulkan
	u := &a.mui
	nv: Narration_View
	sync.mutex_lock(&w.mutex)
	defer sync.mutex_unlock(&w.mutex)
	if w.nli_status.tried do u.nli_status = w.nli_status
	for r in w.nli_results {
		if r.ok && u.nli_sent[r.key] == r.hash do u.nli[r.key] = r.verdict
	}
	clear(&w.nli_results)
	if w.nli_batches > 0 {
		u.nli_pending = max(u.nli_pending - w.nli_batches, 0)
		w.nli_batches = 0
	}
	a.voice = w.voice_st
	w.changed = false
	nv.speaking = w.speaking
	nv.loading = w.voice_st.loading
	nv.finished = w.finished
	nv.failed = w.synth_failed || w.out_error
	nv.played_s = f64(w.played) / f64(md.VOICE_RATE)
	nv.passage = -1
	for s, k in w.starts {
		if s < 0 do break
		if s <= w.played {
			nv.passage = k
			nv.offset_s = f32(w.played - s) / md.VOICE_RATE
		}
		end := -1
		if k + 1 < len(w.starts) do end = w.starts[k + 1]
		else if w.synth_done && !w.synth_failed do end = len(w.pcm)
		if end > s && a.tts.active do core.timeline_learn(&a.tts.timeline, a.tts.first + k, f32(end - s) / md.VOICE_RATE)
	}
	nv.buffered_s = f32(len(w.pcm) - w.played) / md.VOICE_RATE
	nv.underruns = w.underruns
	return nv
}

vulkan_trace_view :: proc(nv: Narration_View) {
	trace("ui view failed=%v finished=%v passage=%d played=%.2fs", nv.failed, nv.finished, nv.passage, nv.played_s)
}

@(private = "file")
trace_wav :: proc(pcm: []i16) {
	path := os.get_env("SEEKERTYPE_TRACE", context.temp_allocator)
	if path == "" do return
	f, err := os.open(fmt.tprintf("%s.wav", path), {.Write, .Create, .Trunc})
	if err != nil do return
	defer os.close(f)
	hdr: [44]u8
	put32 :: proc(b: []u8, v: u32) {b[0], b[1], b[2], b[3] = u8(v), u8(v >> 8), u8(v >> 16), u8(v >> 24)}
	put16 :: proc(b: []u8, v: u16) {b[0], b[1] = u8(v), u8(v >> 8)}
	data := u32(len(pcm) * 2)
	copy(hdr[0:], "RIFF"); put32(hdr[4:], 36 + data); copy(hdr[8:], "WAVEfmt ")
	put32(hdr[16:], 16); put16(hdr[20:], 1); put16(hdr[22:], 1); put32(hdr[24:], u32(md.VOICE_RATE))
	put32(hdr[28:], u32(md.VOICE_RATE * 2)); put16(hdr[32:], 2); put16(hdr[34:], 16)
	copy(hdr[36:], "data"); put32(hdr[40:], data)
	_, _ = os.write(f, hdr[:])
	_, _ = os.write(f, ([^]u8)(raw_data(pcm))[:len(pcm) * 2])
}

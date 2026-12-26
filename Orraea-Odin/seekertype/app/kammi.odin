package main

// Kammi at work: a turn reads the open page, calls the page tools (core/kammi.odin) and
// writes where the person can watch. One thread owns the local model (models/llama.odin);
// everything that touches the note happens here, on the UI thread, a step at a time.
//
// Outside agents use the same tools through files: a request in
// `<workspace>/.seekertype/agent-page/requests/<key>.json` is answered in `replies/`.

import "base:runtime"
import "core:crypto/hash"
import "core:encoding/hex"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import win "core:sys/windows"
import core "../core"
import lb "../library"
import md "../models"

WM_APP_KAMMI :: u32(0x8000 + 4)
TIMER_KAMMI :: 5
KAMMI_TICK_MS :: 16
KAMMI_PACE :: 420 // bytes a second onto the page: quick, but the eye can follow
KAMMI_BEAT_MS :: 260 // a pause after each step, so a move or a deletion is seen
KAMMI_STEPS_MAX :: 16
KAMMI_ANSWER_MAX :: 2048 // tokens per answer
KAMMI_LIBRARY_MAX :: 500 // an answer from a few records is short; a small model can get stuck repeating one
KAMMI_PAGE_BYTES :: 24 * 1024

Kammi_Model_State :: enum u8 {Off, Loading, Ready, Failed}

Kammi_Worker :: struct {
	app:    ^App,
	mutex:  sync.Mutex,
	cond:   sync.Cond,
	thread: ^thread.Thread,
	quit:   bool,
	cancel: bool, // atomic: ends the load or answer in progress
	// requests, under mutex
	load, release: bool,
	prompt: string, // owned; "" = none
	limit:  int, // tokens this answer may take
	// results, under mutex
	state:  Kammi_Model_State,
	error:  string, // static
	load_ms: f64,
	text:   [dynamic]u8, // this answer so far
	done:   bool,
	good:   bool,
	stats:  md.Llama_Stats,
}

Kammi_Outside :: struct {
	key:     string, // owned
	digest:  string, // owned
	replies: [dynamic]string, // owned JSON-ready texts
	oks:     [dynamic]bool,
	calls:   []core.Kammi_Call, // owned, deep
}

Kammi :: struct {
	w:        Kammi_Worker,
	book:     core.Kammi_Book,
	at:       int, // open conversation; -1 = a new one
	// the turn
	active:   bool,
	outside:  Maybe(Kammi_Outside),
	name:     string, // owned: who is at the page
	uses_page: bool,
	library:  bool, // the next question goes to the research Library, not the page
	looking:  bool, // waiting for its records
	turn:     u64,
	prompt:   strings.Builder,
	out:      strings.Builder, // the answer being read
	said:     strings.Builder, // chat words from earlier answers of this turn
	reply:    strings.Builder, // tool results waiting to go back
	call:     int,
	answers:  int,
	misses:   int, // calls in a row that failed
	writing:  bool,
	sent:     int,
	clock:    u32,
	hold:     u32,
	stats:    md.Llama_Stats,
	hands:    u32, // last time the person used keyboard or wheel
	ui:       Kammi_UI,
}

// ------------------------------------------------------------------ model thread

@(private = "file")
post :: proc(w: ^Kammi_Worker) {
	if w.app.hwnd != nil do _ = win.PostMessageW(w.app.hwnd, WM_APP_KAMMI, 0, 0)
}

@(private = "file")
worker_proc :: proc(t: ^thread.Thread) {
	context = runtime.default_context()
	w := (^Kammi_Worker)(t.data)
	l: md.Llama
	defer md.llama_close(&l)
	for {
		sync.mutex_lock(&w.mutex)
		for !w.quit && !w.load && !w.release && w.prompt == "" do sync.cond_wait(&w.cond, &w.mutex)
		if w.quit {
			sync.mutex_unlock(&w.mutex)
			return
		}
		if w.release {
			w.release = false
			w.state = .Off
			sync.mutex_unlock(&w.mutex)
			md.llama_close(&l)
			post(w)
			continue
		}
		prompt, limit := w.prompt, w.limit
		w.prompt, w.load = "", false
		need := !md.llama_alive(&l)
		if need do w.state, w.error = .Loading, ""
		sync.atomic_store(&w.cancel, false)
		sync.mutex_unlock(&w.mutex)
		if need {
			post(w)
			md.llama_close(&l)
			md.llama_open(&l, &w.cancel)
			sync.mutex_lock(&w.mutex)
			w.state = l.ok ? .Ready : l.error != "" ? .Failed : .Off
			w.error, w.load_ms = l.error, l.load_ms
			sync.mutex_unlock(&w.mutex)
			post(w)
		}
		if prompt != "" {
			st: md.Llama_Stats
			ok := false
			if l.ok do st, ok = md.llama_complete(&l, prompt, limit, &w.cancel, on_text, w)
			sync.mutex_lock(&w.mutex)
			w.stats, w.good, w.done = st, ok, true
			if !ok && !sync.atomic_load(&w.cancel) && l.ok && !md.llama_alive(&l) do w.state, w.error = .Failed, "The local model stopped."
			sync.mutex_unlock(&w.mutex)
			delete(prompt)
			post(w)
		}
		free_all(context.temp_allocator)
	}
}

@(private = "file")
on_text :: proc(ud: rawptr, text: string) -> bool {
	w := (^Kammi_Worker)(ud)
	sync.mutex_lock(&w.mutex)
	append(&w.text, ..transmute([]u8)text)
	sync.mutex_unlock(&w.mutex)
	return !sync.atomic_load(&w.cancel)
}

@(private = "file")
worker_start :: proc(a: ^App) {
	w := &a.kammi.w
	if w.thread != nil do return
	w.app = a
	t := thread.create(worker_proc, .Normal, "seekertype-kammi")
	if t == nil do return
	t.data = w
	w.thread = t
	thread.start(t)
}

kammi_model_load :: proc(a: ^App) {
	worker_start(a)
	w := &a.kammi.w
	sync.mutex_lock(&w.mutex)
	w.load = true
	if w.state != .Ready do w.state = .Loading
	sync.cond_signal(&w.cond)
	sync.mutex_unlock(&w.mutex)
}

kammi_model_release :: proc(a: ^App) {
	kammi_stop(a)
	w := &a.kammi.w
	if w.thread == nil do return
	sync.atomic_store(&w.cancel, true)
	sync.mutex_lock(&w.mutex)
	w.release = true
	sync.cond_signal(&w.cond)
	sync.mutex_unlock(&w.mutex)
}

kammi_model_state :: proc(a: ^App) -> (s: Kammi_Model_State, error: string, load_ms: f64) {
	w := &a.kammi.w
	sync.mutex_lock(&w.mutex)
	defer sync.mutex_unlock(&w.mutex)
	return w.state, w.error, w.load_ms
}

@(private = "file")
ask :: proc(a: ^App, limit := KAMMI_ANSWER_MAX) {
	k := &a.kammi
	worker_start(a)
	strings.builder_reset(&k.out)
	k.call = 0
	k.answers += 1
	w := &k.w
	sync.mutex_lock(&w.mutex)
	clear(&w.text)
	w.done, w.good = false, false
	delete(w.prompt)
	w.prompt = strings.clone(strings.to_string(k.prompt))
	w.limit = limit
	sync.cond_signal(&w.cond)
	sync.mutex_unlock(&w.mutex)
}

// ------------------------------------------------------------------ life

kammi_init :: proc(a: ^App) {
	k := &a.kammi
	k.at = -1
	k.w.text = make([dynamic]u8, 0, 4096)
	k.prompt = strings.builder_make()
	k.out = strings.builder_make()
	k.said = strings.builder_make()
	k.reply = strings.builder_make()
}

kammi_open :: proc(a: ^App) {
	k := &a.kammi
	k.book = core.workspace_load_kammi(&a.ws)
	area_set(&k.ui.instructions, k.book.instructions)
	outside_open(a)
}

kammi_destroy :: proc(a: ^App) {
	k := &a.kammi
	kammi_stop(a)
	w := &k.w
	if w.thread != nil {
		sync.atomic_store(&w.cancel, true)
		sync.mutex_lock(&w.mutex)
		w.quit = true
		sync.cond_signal(&w.cond)
		sync.mutex_unlock(&w.mutex)
		thread.join(w.thread)
		thread.destroy(w.thread)
	}
	delete(w.prompt)
	delete(w.text)
	strings.builder_destroy(&k.prompt)
	strings.builder_destroy(&k.out)
	strings.builder_destroy(&k.said)
	strings.builder_destroy(&k.reply)
	delete(k.name)
	core.kammi_book_destroy(&k.book)
}

kammi_now :: proc() -> i64 {
	return time.to_unix_seconds(time.now())
}

kammi_note_rel :: proc(a: ^App) -> string {
	if a.hall.active do return a.hall.bind.title
	return a.lease.valid && a.note >= 0 && a.note < len(a.ws.notes) ? a.ws.notes[a.note].rel : ""
}

@(private = "file")
note_title :: proc(a: ^App) -> string {
	if a.hall.active do return a.hall.bind.title
	return a.lease.valid && a.note >= 0 && a.note < len(a.ws.notes) ? a.ws.notes[a.note].name : ""
}

// Keeps what the agent changed beside the note. False when it would be lost.
kammi_keep_draft :: proc(a: ^App) -> bool {
	added, struck := core.editor_agent_pending(&a.ed)
	if a.hall.active || !a.lease.valid || a.note < 0 || a.note >= len(a.ws.notes) do return added + struck == 0
	return core.workspace_keep_draft(&a.ws, a.ws.notes[a.note].rel, &a.ed, core.editor_markdown_persisted(&a.ed, context.temp_allocator)) || added + struck == 0
}

kammi_restore_draft :: proc(a: ^App, saved: string) {
	if a.hall.active || a.note < 0 || a.note >= len(a.ws.notes) do return
	if core.workspace_restore_draft(&a.ws, a.ws.notes[a.note].rel, &a.ed, saved) {
		set_status(a, "KAMMI'S UNSETTLED CHANGES NO LONGER FIT THIS NOTE", true, 8000)
	}
}

kammi_settle :: proc(a: ^App, keep: bool) {
	k := &a.kammi
	if k.active do kammi_stop(a)
	n := core.editor_agent_settle(&a.ed, keep)
	if n == 0 do return
	core.kammi_feed(&k.book, kammi_now(), fmt.tprintf("%s %d change%s in %s", keep ? "Kept" : "Discarded", n, n == 1 ? "" : "s", note_title(a)))
	core.workspace_save_kammi(&a.ws, &k.book)
	after_agent(a, false)
	kammi_keep_draft(a)
}

// ------------------------------------------------------------------ a turn

@(private = "file")
turn_clear :: proc(k: ^Kammi) {
	strings.builder_reset(&k.prompt)
	strings.builder_reset(&k.out)
	strings.builder_reset(&k.said)
	strings.builder_reset(&k.reply)
	k.call, k.answers, k.sent, k.misses = 0, 0, 0, 0
	k.writing = false
	k.hold = 0
}

@(private = "file")
set_name :: proc(k: ^Kammi, name: string) {
	n := strings.clone(name)
	delete(k.name)
	k.name = n
}

@(private = "file")
page_ready :: proc(a: ^App) -> bool {
	return a.lease.valid && len(a.ed.doc.blocks) > 0
}

@(private = "file")
open_page :: proc(a: ^App, model: string) {
	k := &a.kammi
	k.uses_page = true
	k.turn = core.page_turn_begin(&a.ed, model, core.editor_context_digest(&a.ed))
}

kammi_thread :: proc(a: ^App) -> ^core.Kammi_Thread {
	k := &a.kammi
	return k.at >= 0 && k.at < len(k.book.threads) ? &k.book.threads[k.at] : nil
}

@(private = "file")
last_message :: proc(a: ^App) -> ^core.Kammi_Message {
	t := kammi_thread(a)
	return t != nil && len(t.messages) > 0 ? &t.messages[len(t.messages) - 1] : nil
}

@(private = "file")
turn_begin_md :: proc(sb: ^strings.Builder, role, text: string) {
	fmt.sbprintf(sb, "<|im_start|>%s\n%s<|im_end|>\n", role, text)
}

// The recent conversation, words only: the page itself carries the rest. An answer that
// came from Library records stays out of a turn that can change the page.
@(private = "file")
write_history :: proc(p: ^strings.Builder, messages: []core.Kammi_Message, page: bool) {
	for m in messages[max(len(messages) - 8, 0):] {
		if m.text == "" || m.state == .Failed do continue
		words := core.kammi_plain(core.brief(m.text, 1200))
		if page && m.library && m.role == .Agent do words = "(I answered this from the research Library.)"
		if m.role == .User do turn_begin_md(p, "user", words)
		else do turn_begin_md(p, "assistant", strings.concatenate({"<think>\n\n</think>\n\n", words}, context.temp_allocator))
	}
}

@(private = "file")
write_system :: proc(a: ^App, role, tools: string) {
	extra := strings.trim_space(a.kammi.book.instructions)
	turn_begin_md(&a.kammi.prompt, "system", strings.concatenate({role, extra != "" ? "\n\nThe user's own instructions:\n" : "", core.kammi_plain(extra), tools}, context.temp_allocator))
}

@(private = "file") ANSWER_OPEN :: "<|im_start|>assistant\n<think>\n\n</think>\n\n"

// Sends the person's message. `again` re-asks the last one instead. With `library` the
// answer comes from Library records: no page, no tools.
kammi_send :: proc(a: ^App, text: string, library: bool, again := false) -> bool {
	k := &a.kammi
	said := strings.trim_space(text)
	if k.active || said == "" do return false
	if a.mui.disabled {
		k.ui.notice = "Models are off, so Kammi can't answer."
		return false
	}
	if core.kammi_secret(said) {
		k.ui.notice = "That looks like a key or password, so it was not sent or saved. Take it out and send again."
		return false
	}
	k.ui.notice = ""
	turn_clear(k)
	set_name(k, "Kammi")
	k.uses_page = false
	if t := kammi_thread(a); t == nil {
		ms := time.to_unix_nanoseconds(time.now()) / 1_000_000
		inject_at(&k.book.threads, 0, core.Kammi_Thread{id = ms, title = strings.clone(core.kammi_title(said))})
		k.at = 0
	}
	t := kammi_thread(a)

	sees := !library && !k.book.note_out && page_ready(a)
	if sees do open_page(a, md.LLAMA_MODEL_NAME)
	p := &k.prompt
	if !library {
		write_system(a, sees ? core.KAMMI_ROLE : core.KAMMI_ROLE_CHAT, sees ? core.KAMMI_TOOLS : "")
		write_history(p, t.messages[:len(t.messages) - (again ? 1 : 0)], sees)
	}
	if library { // the rest is written once the records are here
	} else if sees do turn_begin_md(p, "user", strings.concatenate({core.kammi_plain(core.page_context(&a.ed, note_title(a), KAMMI_PAGE_BYTES)), "\n\n", core.kammi_plain(said)}, context.temp_allocator))
	else do turn_begin_md(p, "user", core.kammi_plain(said))
	if !library do strings.write_string(p, ANSWER_OPEN)

	now := kammi_now()
	rel := kammi_note_rel(a)
	if !again do append(&t.messages, core.Kammi_Message{role = .User, time = now, note = strings.clone(rel), text = strings.clone(said)})
	append(&t.messages, core.Kammi_Message{role = .Agent, state = .Streaming, time = now, note = strings.clone(rel), model = strings.clone(md.LLAMA_MODEL_NAME), text = strings.clone(""), library = library})
	core.workspace_save_thread(&a.ws, t)
	k.active = true
	k.hands = GetTickCount() - 10_000 // they asked: show them
	k.ui.stick = true
	k.looking = library
	if library do library_ask(a, .Chat, .Search, said)
	else do ask(a)
	win.SetTimer(a.hwnd, TIMER_KAMMI, KAMMI_TICK_MS, nil)
	invalidate(a)
	return true
}

// The Library has answered: put its records to the model, or say there is nothing to
// answer from. Without records the model is not asked at all.
kammi_library_ready :: proc(a: ^App, n: ^Library_Answer) {
	k := &a.kammi
	if !k.active || !k.looking do return
	k.looking = false
	t := kammi_thread(a)
	m := last_message(a)
	if t == nil || m == nil || m.role != .Agent || len(t.messages) < 2 do return
	if n.fault != .None {
		turn_finish(a, .Failed, strings.concatenate({lb.fault_words(n.fault), " I have not answered without it."}, context.temp_allocator))
		return
	}
	delete(m.words)
	m.words = strings.join(n.results.words, ", ")
	given := lb.pick(&n.results)
	if len(given) == 0 {
		turn_finish(a, .Complete, m.words == "" ? "There is nothing in that question I can search the Library for. Try naming a topic or a run." : "I found nothing about that in the research Library, so I have no record to answer from.")
		return
	}
	for &r in given do append(&m.sources, core.Kammi_Source{strings.clone(r.id), strings.clone(r.revision), strings.clone(r.title), lb.record_state(&r, context.allocator)})
	write_system(a, core.KAMMI_ROLE_LIBRARY, "")
	write_history(&k.prompt, t.messages[:len(t.messages) - 2], false)
	turn_begin_md(&k.prompt, "user", core.kammi_plain(lb.prompt(given, t.messages[len(t.messages) - 2].text)))
	strings.write_string(&k.prompt, ANSWER_OPEN)
	ask(a, KAMMI_LIBRARY_MAX)
	invalidate(a)
}

// Asks again for the last answer, replacing it.
kammi_retry :: proc(a: ^App) {
	t := kammi_thread(a)
	if t == nil || a.kammi.active do return
	library := false
	for len(t.messages) > 0 && t.messages[len(t.messages) - 1].role == .Agent {
		m := pop(&t.messages)
		library = library || m.library
		core.kammi_message_destroy(&m)
	}
	if len(t.messages) == 0 do return
	last := strings.clone(t.messages[len(t.messages) - 1].text, context.temp_allocator)
	kammi_send(a, last, library, true)
}

kammi_stop :: proc(a: ^App) {
	k := &a.kammi
	if !k.active do return
	sync.atomic_store(&k.w.cancel, true)
	if k.looking do library_cancel(a, .Chat)
	turn_finish(a, .Interrupted, "")
}

@(private = "file")
turn_finish :: proc(a: ^App, state: core.Kammi_State, words: string) {
	k := &a.kammi
	k.active, k.looking = false, false
	win.KillTimer(a.hwnd, TIMER_KAMMI)
	mine := k.uses_page && a.ed.agent.page.turn == k.turn
	if mine do core.page_write_end(&a.ed)
	if o, is := k.outside.?; is {
		outside_reply(a, &o, state == .Complete ? words : "The turn was stopped in SeekerType.")
		outside_free(&o)
		k.outside = nil
	} else if m := last_message(a); m != nil && m.role == .Agent {
		m.state = state
		if words != "" {
			delete(m.text)
			m.text = strings.clone(words)
		}
		core.workspace_save_thread(&a.ws, kammi_thread(a))
	}
	if mine {
		p := &a.ed.agent.page
		if p.added + p.removed > 0 {
			core.kammi_feed(&k.book, kammi_now(), fmt.tprintf("%s changed %s: %d written, %d deleted", k.name, note_title(a), p.added, p.removed))
			core.workspace_save_kammi(&a.ws, &k.book)
		}
		if k.book.direct do core.editor_agent_settle(&a.ed, true, k.turn)
		after_agent(a, false)
		kammi_keep_draft(a)
	}
	invalidate(a)
}

// The page changed under the agent's hand: repaint, and bring its cursor into view unless
// the person is busy elsewhere on the page.
@(private = "file")
after_agent :: proc(a: ^App, follow: bool) {
	drain_events(a)
	if a.ed.highlights.stale do project_entities(a)
	if follow && !a.kammi.book.still && a.drag == .None && GetTickCount() - a.kammi.hands > 2500 {
		// changes the person asked for happen where they can watch; an outside agent, which can
		// start at any time, doesn't take a full-size dock away from them
		if p := &a.ed.agent.page; a.kammi.outside == nil && p.added + p.removed > 0 do atlas_show_note(a)
		ensure_visible(a, core.page_cursor(&a.ed), 72) // clear of the strip
	}
	invalidate(a)
}

@(private = "file")
call_finished :: proc(a: ^App, reply, did: string, ok: bool) {
	k := &a.kammi
	if o, is := &k.outside.?; is {
		append(&o.replies, strings.clone(reply))
		append(&o.oks, ok)
	} else {
		if strings.builder_len(k.reply) > 0 do strings.write_string(&k.reply, "\n")
		strings.write_string(&k.reply, core.kammi_plain(reply))
		if m := last_message(a); m != nil && m.role == .Agent do append(&m.steps, core.Kammi_Step{ok, strings.clone(did)})
	}
	k.call += 1
	k.misses = ok ? 0 : k.misses + 1
	k.writing, k.sent = false, 0
	k.hold = GetTickCount() + KAMMI_BEAT_MS
	k.ui.stick = true
	after_agent(a, true)
}

kammi_tick :: proc(a: ^App) {
	k := &a.kammi
	if !k.active {
		win.KillTimer(a.hwnd, TIMER_KAMMI)
		return
	}
	if k.uses_page && a.ed.agent.page.turn != k.turn {
		sync.atomic_store(&k.w.cancel, true)
		turn_finish(a, .Interrupted, "")
		return
	}
	if k.looking do return
	calls: []core.Kammi_Call
	done, good := true, true
	say: string
	if o, is := k.outside.?; is {
		calls = o.calls
	} else {
		w := &k.w
		sync.mutex_lock(&w.mutex)
		n := strings.builder_len(k.out)
		if len(w.text) > n do strings.write_string(&k.out, string(w.text[n:]))
		done, good = w.done, w.good
		if done do k.stats = w.stats
		err := w.error
		sync.mutex_unlock(&w.mutex)
		if done && !good {
			turn_finish(a, .Failed, strings.builder_len(k.said) == 0 && strings.builder_len(k.out) == 0 ? (err != "" ? err : "The local model did not answer.") : "")
			return
		}
		say, calls = core.kammi_parse(strings.to_string(k.out))
		if m := last_message(a); m != nil {
			whole := strings.builder_len(k.said) > 0 && say != "" ? strings.concatenate({strings.to_string(k.said), "\n\n", say}, context.temp_allocator) : strings.builder_len(k.said) > 0 ? strings.to_string(k.said) : say
			if whole != m.text {
				t := strings.clone(whole)
				delete(m.text)
				m.text = t
				invalidate(a)
			}
		}
	}
	if m := last_message(a); k.outside == nil && m != nil && m.library {
		// record text can't make anything happen: a tool call in this answer is dropped
		if len(calls) == 0 && !done do return
		sync.atomic_store(&k.w.cancel, true)
		words := m.text == "" ? "I could not answer that from the records below." : ""
		if done && k.stats.cut && m.text != "" do words = strings.concatenate({m.text, "…\n\n(Cut off: the answer grew too long. Open the records below.)"}, context.temp_allocator)
		turn_finish(a, .Complete, words)
		return
	}
	now := GetTickCount()
	if a.drag != .None || i32(now - k.hold) < 0 do return // hands off while the person drags

	if k.call < len(calls) {
		c := &calls[k.call]
		if !k.uses_page {
			if c.done do call_finished(a, "The page is not part of this conversation.", "tried to use the page", false)
			return
		}
		if !core.kammi_call_writes(c.name) {
			if !c.done do return
			reply, did, ok := core.kammi_call_run(&a.ed, c)
			call_finished(a, reply, did, ok)
			return
		}
		text, whole, has := core.kammi_text(c)
		if !k.writing {
			if c.done && strings.trim_space(text) == "" {
				reply, did, ok := core.kammi_call_run(&a.ed, c)
				call_finished(a, reply, did, ok)
				return
			}
			if !has || strings.trim_space(text) == "" do return
			_, _, ranged := core.kammi_param(c, "from")
			if c.name == "replace" && !ranged && !c.done do return
			if e := core.kammi_call_begin(&a.ed, c); e != .None {
				if !c.done do return // say so once the whole call is in
				call_finished(a, core.page_error_words(&a.ed, e), fmt.tprintf("%s didn't work: %s", c.name, core.page_error_words(&a.ed, e)), false)
				return
			}
			k.writing, k.sent, k.clock = true, 0, now
		}
		n := min(len(text), k.sent + max(int(now - k.clock) * KAMMI_PACE / 1000, 1))
		for n < len(text) && n > k.sent && text[n] & 0xC0 == 0x80 do n -= 1
		if n > k.sent {
			k.clock = now
			if e := core.page_write_push(&a.ed, text[k.sent:n]); e != .None {
				core.page_write_end(&a.ed)
				if !c.done do return
				call_finished(a, core.page_error_words(&a.ed, e), "the writing was cut short", false)
				return
			}
			k.sent = n
			after_agent(a, true)
		}
		if whole && k.sent == len(text) {
			reply := core.kammi_call_end(&a.ed, c)
			call_finished(a, reply, core.kammi_call_words(&a.ed, c), true)
		} else if done && !whole && k.sent == len(text) {
			core.page_write_end(&a.ed) // the answer ran out mid-sentence
			call_finished(a, "Your text was cut off. Carry on from the cursor.", "ran out of room", false)
		}
		return
	}
	if !done do return
	if o, is := k.outside.?; is {
		_ = o
		turn_finish(a, .Complete, "")
		return
	}
	if strings.builder_len(k.reply) == 0 {
		turn_finish(a, .Complete, "")
		if m := last_message(a); m != nil && m.role == .Agent && m.text == "" {
			delete(m.text)
			m.text = strings.clone(len(m.steps) > 0 ? "Done." : "I have nothing to add.")
			core.workspace_save_thread(&a.ws, kammi_thread(a))
		}
		return
	}
	if say != "" {
		if strings.builder_len(k.said) > 0 do strings.write_string(&k.said, "\n\n")
		strings.write_string(&k.said, say)
	}
	if k.misses >= 3 {
		words := strings.concatenate({strings.to_string(k.said), strings.builder_len(k.said) > 0 ? "\n\n" : "", "I couldn't get that to work. Try asking another way."}, context.temp_allocator)
		turn_finish(a, .Complete, words)
		return
	}
	if k.answers >= KAMMI_STEPS_MAX {
		words := strings.concatenate({strings.to_string(k.said), strings.builder_len(k.said) > 0 ? "\n\n" : "", "I stopped after ", fmt.tprint(KAMMI_STEPS_MAX), " steps. Ask me to go on."}, context.temp_allocator)
		turn_finish(a, .Complete, words)
		return
	}
	fmt.sbprintf(&k.prompt, "%s<|im_end|>\n<|im_start|>user\n<tool_response>\n%s\n</tool_response><|im_end|>\n%s", strings.to_string(k.out), strings.to_string(k.reply), ANSWER_OPEN)
	strings.builder_reset(&k.reply)
	ask(a)
}

// Puts a chat answer on the page as the agent's own change: after the person's line, or in
// place of it.
kammi_put :: proc(a: ^App, text: string, replace: bool) -> bool {
	k := &a.kammi
	if k.active || !page_ready(a) do return false
	set_name(k, "Kammi")
	open_page(a, md.LLAMA_MODEL_NAME)
	line := max(core.page_line_of_block(&a.ed, a.ed.sel.head.block), 1)
	err := core.page_goto(&a.ed, line)
	if err == .None do err = replace ? core.page_write_begin(&a.ed, line, line) : core.page_write_begin(&a.ed)
	if err == .None do err = core.page_write_push(&a.ed, text)
	core.page_write_end(&a.ed)
	if err != .None do return false
	if k.book.direct do core.editor_agent_settle(&a.ed, true, k.turn)
	k.hands = 0
	after_agent(a, true)
	kammi_keep_draft(a)
	return true
}

// ------------------------------------------------------------------ outside agents

OUTSIDE_MAX_BYTES :: 512 * 1024

OUTSIDE_GUIDE :: `# Working on the open page from outside SeekerType

The note open in SeekerType is a page you can work on. Write a request here and the
person sees your cursor move and your text arrive. They keep or discard your changes.

1. Write requests/<key>.json. Use a new key each time (letters, digits, - and _). Write it
   under another name first and rename it, so it is never read half-written.
2. Read replies/<key>.json. The same key with the same request is answered from the reply
   already there; the same key with a different request is refused.

{
  "agent": "claude",
  "note": "Gate Road.md",
  "revision": 12,
  "ops": [
    {"op": "read"},
    {"op": "goto", "line": 3},
    {"op": "write", "text": "New lines of Markdown."}
  ]
}

note and revision are optional. With them, nothing runs unless that note is open at that
revision. Every reply gives the current ones.

Lines are numbered from 1. The cursor stays where you leave it.

read    from, to      show lines (all that fit when left out)
goto    line, at      cursor to the "end" or "start" of a line; line 0 is the top
find    text          cursor after the next match
select  text          select the next match
write   text, after   new lines below a line number, "top" or "end"; below the cursor when left out
insert  text          type at the cursor, over any selection
edit    find, with    swap words; "with": "" deletes them
replace from, to, text   rewrite whole lines
delete  from, to      delete lines, or the selection when left out
undo                  take back everything from this request
`

@(private = "file")
outside_dir :: proc(a: ^App, sub: string) -> string {
	return fmt.tprintf("%s\\%s\\agent-page\\%s", a.ws.root, core.META_DIR, sub)
}

@(private = "file")
outside_open :: proc(a: ^App) {
	if os.make_directory_all(outside_dir(a, "requests")) != nil && !os.exists(outside_dir(a, "requests")) do return
	_ = os.make_directory_all(outside_dir(a, "replies"))
	guide := outside_dir(a, "HOW-TO.md")
	have, err := os.read_entire_file(guide, context.temp_allocator)
	if err != nil || string(have) != OUTSIDE_GUIDE do _ = os.write_entire_file(guide, transmute([]u8)string(OUTSIDE_GUIDE))
}

@(private = "file")
outside_free :: proc(o: ^Kammi_Outside) {
	delete(o.key)
	delete(o.digest)
	for r in o.replies do delete(r)
	delete(o.replies)
	delete(o.oks)
	for c in o.calls {
		delete(c.name)
		for p in c.params {
			delete(p.name)
			delete(p.value)
		}
		delete(c.params)
	}
	delete(o.calls)
	o^ = {}
}

@(private = "file")
Outside_Reply :: struct {
	ok:       bool,
	error:    string,
	request:  string, // SHA-256 of the request this answers
	note:     string,
	revision: u64,
	lines:    int,
	results:  []Outside_Result,
}

@(private = "file")
Outside_Result :: struct {
	ok:   bool,
	text: string,
}

@(private = "file")
outside_write :: proc(a: ^App, key: string, r: Outside_Reply) {
	r := r
	r.note = kammi_note_rel(a)
	r.revision = a.ed.doc.revision
	r.lines = page_ready(a) ? core.page_line_count(&a.ed) : 0
	data, err := json.marshal(r, {pretty = true, use_spaces = true, spaces = 2}, context.temp_allocator)
	if err != nil do return
	tmp := outside_dir(a, fmt.tprintf("replies\\%s.tmp", key))
	if os.write_entire_file(tmp, data) == nil do _ = os.rename(tmp, outside_dir(a, fmt.tprintf("replies\\%s.json", key)))
}

@(private = "file")
outside_reply :: proc(a: ^App, o: ^Kammi_Outside, error: string) {
	rs := make([]Outside_Result, len(o.replies), context.temp_allocator)
	ok := error == ""
	for &r, i in rs {
		r = {o.oks[i], o.replies[i]}
		if !r.ok do ok = false
	}
	outside_write(a, o.key, {ok = ok, error = error, request = o.digest, results = rs})
}

// Takes the oldest waiting request (names sort), one at a time.
kammi_outside_poll :: proc(a: ^App) {
	k := &a.kammi
	if k.active || a.drag != .None || a.tts.active do return
	f, err := os.open(outside_dir(a, "requests"))
	if err != nil do return
	infos, rerr := os.read_dir(f, -1, context.temp_allocator)
	os.close(f)
	if rerr != nil do return
	pick := -1
	for fi, i in infos do if fi.type != .Directory && strings.has_suffix(fi.name, ".json") && (pick < 0 || fi.name < infos[pick].name) do pick = i
	if pick < 0 do return
	fi := infos[pick]
	key := strings.trim_suffix(fi.name, ".json")
	for r in key do switch r {
	case 'a' ..= 'z', 'A' ..= 'Z', '0' ..= '9', '-', '_':
	case:
		_ = os.remove(fi.fullpath)
		set_status(a, "AGENT REQUEST REFUSED / BAD KEY", true)
		return
	}
	if fi.size > OUTSIDE_MAX_BYTES {
		_ = os.remove(fi.fullpath)
		outside_write(a, key, {error = "The request is over 512 KiB."})
		return
	}
	data, derr := os.read_entire_file(fi.fullpath, context.temp_allocator)
	if derr != nil do return // still being written
	d: [32]u8
	hash.hash_bytes_to_buffer(.SHA256, data, d[:])
	digest := string(hex.encode(d[:], context.temp_allocator) or_else nil)
	_ = os.remove(fi.fullpath)
	if old, oerr := os.read_entire_file(outside_dir(a, fmt.tprintf("replies\\%s.json", key)), context.temp_allocator); oerr == nil {
		if !strings.contains(string(old), digest) {
			outside_write(a, fmt.tprintf("%s-refused", key), {error = "That key was already used for a different request.", request = digest})
		}
		return // answered before
	}
	refuse :: proc(a: ^App, key, digest, why: string) {
		outside_write(a, key, {error = why, request = digest})
	}
	val, jerr := json.parse(data, .JSON, true, context.temp_allocator)
	obj, is_obj := val.(json.Object)
	if jerr != nil || !is_obj {
		refuse(a, key, digest, "The request is not a JSON object.")
		return
	}
	if !page_ready(a) || a.hall.active { // the manuscript stays between the person and their own Kammi
		refuse(a, key, digest, a.hall.active ? "The open page is a manuscript chapter, which is not shared this way." : "No note is open.")
		return
	}
	if n, has := obj["note"].(json.String); has && string(n) != kammi_note_rel(a) {
		refuse(a, key, digest, "That note is not the open one.")
		return
	}
	#partial switch r in obj["revision"] {
	case json.Integer:
		if u64(r) != a.ed.doc.revision {
			refuse(a, key, digest, "The page has changed since that revision.")
			return
		}
	}
	ops, has_ops := obj["ops"].(json.Array)
	if !has_ops || len(ops) == 0 || len(ops) > 64 {
		refuse(a, key, digest, "ops must list 1 to 64 operations.")
		return
	}
	calls := make([]core.Kammi_Call, len(ops))
	o := Kammi_Outside{key = strings.clone(key), digest = strings.clone(digest), calls = calls}
	for op, i in ops {
		m, good := op.(json.Object)
		if !good do continue
		calls[i].done = true
		for name, v in m {
			text: string
			#partial switch x in v {
			case json.String:  text = string(x)
			case json.Integer: text = fmt.tprint(i64(x))
			}
			if name == "op" do calls[i].name = strings.clone(text)
			else do append(&calls[i].params, core.Kammi_Param{strings.clone(name), strings.clone(text), true})
		}
	}
	turn_clear(k)
	who, _ := obj["agent"].(json.String)
	name := strings.trim_space(core.brief(string(who), 24))
	set_name(k, name != "" ? name : "agent")
	open_page(a, k.name)
	k.outside = o
	k.active = true
	win.SetTimer(a.hwnd, TIMER_KAMMI, KAMMI_TICK_MS, nil)
	invalidate(a)
}

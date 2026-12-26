package main

// The research Library in the window: a thread that owns the read-only client
// (library/client.odin), and the Research Library view of Kammi's Library tab. The helper
// program starts with the first search and is ended when nothing has been asked for a while.

import "base:runtime"
import "core:fmt"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import win "core:sys/windows"
import core "../core"
import gx "../gfx"
import lb "../library"

WM_APP_LIBRARY :: u32(0x8000 + 5)
LIBRARY_COMMAND :: #config(LIBRARY_COMMAND, lb.COMMAND) // a build for tests can name a stand-in
@(private = "file") IDLE :: 20 * time.Second // starting again costs a quarter of a second

Library_Lane :: enum u8 {Panel, Chat}
Library_Kind :: enum u8 {None, Search, Open}

Library_Ask :: struct {
	kind:         Library_Kind,
	text:         string, // owned: the words, or a record's id
	revision:     string, // owned
	offset:       int,
	serial:       u32,
}

Library_Answer :: struct {
	kind:    Library_Kind,
	serial:  u32,
	fault:   lb.Fault,
	results: lb.Results,
	page:    lb.Page,
}

Library_Worker :: struct {
	app:       ^App,
	mutex:     sync.Mutex,
	cond:      sync.Cond,
	thread:    ^thread.Thread,
	quit:      bool,
	stop:      bool, // atomic: gives up what is running
	// under mutex
	asks:      [Library_Lane]Library_Ask,
	answers:   [Library_Lane]Library_Answer,
	serial:    [Library_Lane]u32, // of the newest ask
	running:   bool,
	lane:      Library_Lane,
	connected: bool,
}

Library_UI :: struct {
	research:  bool, // the tab shows the research Library rather than the person's notes
	query:     Text_Field,
	asked:     string, // owned: what the results are for
	waiting:   Library_Kind,
	fault:     lb.Fault,
	secret:    bool,
	searched:  bool,
	results:   lb.Results,
	reading:   bool,
	page:      lb.Page,
	id, revision: string, // owned: the record being read
	want:      int, // the part asked for
	offsets:   [dynamic]int, // where the parts before the one shown start
	from_chat: bool,
}

Library :: struct {
	w:  Library_Worker,
	ui: Library_UI,
}

// ------------------------------------------------------------------ thread

@(private = "file")
answer_destroy :: proc(n: ^Library_Answer) {
	lb.results_destroy(&n.results)
	lb.page_destroy(&n.page)
	n^ = {}
}

@(private = "file")
ask_destroy :: proc(k: ^Library_Ask) {
	delete(k.text)
	delete(k.revision)
	k^ = {}
}

@(private = "file")
worker_proc :: proc(t: ^thread.Thread) {
	context = runtime.default_context()
	w := (^Library_Worker)(t.data)
	c: lb.Client
	lb.client_init(&c, LIBRARY_COMMAND)
	defer lb.client_destroy(&c)
	for {
		sync.mutex_lock(&w.mutex)
		for !w.quit && w.asks[.Chat].kind == .None && w.asks[.Panel].kind == .None {
			if !w.connected {
				sync.cond_wait(&w.cond, &w.mutex)
			} else if !sync.cond_wait_with_timeout(&w.cond, &w.mutex, IDLE) {
				w.connected = false
				sync.mutex_unlock(&w.mutex)
				lb.client_stop(&c)
				sync.mutex_lock(&w.mutex)
			}
		}
		if w.quit {
			sync.mutex_unlock(&w.mutex)
			return
		}
		w.lane = w.asks[.Chat].kind != .None ? .Chat : .Panel
		k := w.asks[w.lane]
		w.asks[w.lane] = {}
		w.running = true
		w.connected = lb.client_running(&c)
		sync.atomic_store(&w.stop, false)
		sync.mutex_unlock(&w.mutex)

		n := Library_Answer{kind = k.kind, serial = k.serial}
		n.fault = lb.connect(&c, &w.stop)
		if n.fault == .None {
			sync.mutex_lock(&w.mutex)
			w.connected = true
			sync.mutex_unlock(&w.mutex)
			win.PostMessageW(w.app.hwnd, WM_APP_LIBRARY, 0, 0)
			if k.kind == .Search do n.results, n.fault = lb.search(&c, k.text, &w.stop)
			else do n.page, n.fault = lb.open(&c, k.text, k.revision, k.offset, &w.stop)
		}
		ask_destroy(&k)

		sync.mutex_lock(&w.mutex)
		w.running = false
		w.connected = lb.client_running(&c)
		if n.serial == w.serial[w.lane] {
			answer_destroy(&w.answers[w.lane])
			w.answers[w.lane] = n
		} else do answer_destroy(&n)
		sync.mutex_unlock(&w.mutex)
		win.PostMessageW(w.app.hwnd, WM_APP_LIBRARY, 0, 0)
		free_all(context.temp_allocator)
	}
}

// Asks for one thing. A newer ask in the same lane replaces the older one.
library_ask :: proc(a: ^App, lane: Library_Lane, kind: Library_Kind, text: string, revision := "", offset := 0) {
	w := &a.library.w
	if w.thread == nil {
		w.app = a
		t := thread.create(worker_proc, .Normal, "seekertype-library")
		if t == nil do return
		t.data = w
		w.thread = t
		thread.start(t)
	}
	sync.mutex_lock(&w.mutex)
	defer sync.mutex_unlock(&w.mutex)
	w.serial[lane] += 1
	ask_destroy(&w.asks[lane])
	if kind != .None do w.asks[lane] = {kind, strings.clone(text), strings.clone(revision), offset, w.serial[lane]}
	answer_destroy(&w.answers[lane])
	if w.running && w.lane == lane do sync.atomic_store(&w.stop, true)
	sync.cond_signal(&w.cond)
}

library_cancel :: proc(a: ^App, lane: Library_Lane) {
	if a.library.w.thread != nil do library_ask(a, lane, .None, "")
}

// The answer of a lane, once; the caller owns it.
library_take :: proc(a: ^App, lane: Library_Lane) -> (n: Library_Answer, ok: bool) {
	w := &a.library.w
	sync.mutex_lock(&w.mutex)
	defer sync.mutex_unlock(&w.mutex)
	n = w.answers[lane]
	w.answers[lane] = {}
	return n, n.kind != .None
}

library_connected :: proc(a: ^App) -> bool {
	w := &a.library.w
	sync.mutex_lock(&w.mutex)
	defer sync.mutex_unlock(&w.mutex)
	return w.connected
}

library_destroy :: proc(a: ^App) {
	w := &a.library.w
	u := &a.library.ui
	if w.thread != nil {
		sync.mutex_lock(&w.mutex)
		w.quit = true
		sync.atomic_store(&w.stop, true)
		sync.cond_signal(&w.cond)
		sync.mutex_unlock(&w.mutex)
		thread.join(w.thread)
		thread.destroy(w.thread)
	}
	for &k in w.asks do ask_destroy(&k)
	for &n in w.answers do answer_destroy(&n)
	lb.results_destroy(&u.results)
	lb.page_destroy(&u.page)
	delete(u.asked)
	delete(u.id)
	delete(u.revision)
	delete(u.offsets)
	a.library = {}
}

// Something arrived for the window.
library_tick :: proc(a: ^App) {
	u := &a.library.ui
	if n, ok := library_take(a, .Panel); ok {
		u.waiting = .None
		u.fault = n.fault
		if n.kind == .Search {
			lb.results_destroy(&u.results)
			u.results = n.results
			u.searched = true
		} else if n.fault == .None { // otherwise the part already open stays
			if u.page.record.id != "" && u.page.offset < n.page.offset do append(&u.offsets, u.page.offset)
			for len(u.offsets) > 0 && u.offsets[len(u.offsets) - 1] >= n.page.offset do pop(&u.offsets)
			lb.page_destroy(&u.page)
			u.page = n.page
		}
		a.atlas.rail_scroll = a.kammi.ui.page == .Library && u.research ? 0 : a.atlas.rail_scroll
	}
	if n, ok := library_take(a, .Chat); ok {
		kammi_library_ready(a, &n)
		answer_destroy(&n)
	}
}

// ------------------------------------------------------------------ the view

@(private = "file")
keep :: proc(s: ^string, v: string) {
	n := strings.clone(v)
	delete(s^)
	s^ = n
}

library_search :: proc(a: ^App) {
	u := &a.library.ui
	q := strings.trim_space(field_text(&u.query))
	if q == "" do return
	u.fault, u.searched, u.reading, u.from_chat = .None, false, false, false
	lb.results_destroy(&u.results)
	if u.secret = core.kammi_secret(q); u.secret do return
	keep(&u.asked, q)
	u.waiting = .Search
	library_ask(a, .Panel, .Search, q)
}

@(private = "file")
read_part :: proc(a: ^App, offset: int) {
	u := &a.library.ui
	u.waiting, u.fault, u.want = .Open, .None, offset
	library_ask(a, .Panel, .Open, u.id, u.revision, offset)
}

library_open :: proc(a: ^App, id, revision: string, from_chat := false) {
	u := &a.library.ui
	keep(&u.id, id)
	keep(&u.revision, revision)
	clear(&u.offsets)
	lb.page_destroy(&u.page)
	u.reading, u.research, u.from_chat = true, true, from_chat
	read_part(a, 0)
}

library_state_color :: proc(state: string) -> u32 {
	switch {
	case strings.contains(state, "failed"), strings.contains(state, "aborted"): return TOOLBAR_ERROR
	case strings.contains(state, "superseded"), strings.contains(state, "partial"), strings.contains(state, "null"): return ALERT
	}
	return SIDEBAR_TEXT
}

@(private = "file")
line :: proc(a: ^App, s: string, x: f32, y: ^f32, w: f32, color: u32 = TEXT_MUTED, role := gx.Font_Role.UI_Small, gap: f32 = 8) {
	h := gx.gfx_label(&a.gfx, role, s, w).h
	gx.draw_text(&a.gfx, role, s, x, y^, color, 1, w)
	y^ += h + gap
}

@(private = "file")
trouble :: proc(a: ^App, x: f32, y: ^f32, w: f32) {
	u := &a.library.ui
	line(a, lb.fault_words(u.fault), x, y, w, TOOLBAR_ERROR, .UI)
	line(a, "Your notes and everything else work without it.", x, y, w)
	pill(a, .Library_Again, "Try again", x, y^ + 2, false, true, 0, 28)
	y^ += 44
}

@(private = "file")
waiting :: proc(a: ^App, x: f32, y: ^f32, w: f32) {
	u := &a.library.ui
	line(a, !library_connected(a) ? "Connecting to the Library…" : u.waiting == .Search ? "Searching the Library…" : "Opening the record…", x, y, w, TEXT, .UI)
	pill(a, .Library_Stop, "Stop", x, y^ + 2, false, true, 0, 28)
	y^ += 44
}

paint_library :: proc(a: ^App, x, y0, w: f32) -> f32 {
	g := &a.gfx
	u := &a.library.ui
	y := y0
	if u.reading do return paint_record(a, x, y, w)
	line(a, "Research records from the ORRÆNIX Library. SeekerType can read them, not change them.", x, &y, w)
	bw := pill_width(g, "Search")
	field_paint(a, &u.query, .Library_Query, x, y, w - bw - 8, 32, a.atlas.focus == .Kammi_Field && a.kammi.ui.field == .Library, "Search the research Library…")
	pill(a, .Library_Go, "Search", x + w - bw, y, true, strings.trim_space(field_text(&u.query)) != "", 0, 32)
	y += 40
	line(a, "The Workbench keeps a log of the words you search for. Your notes are never sent.", x, &y, w)
	y += 4
	switch {
	case u.secret:
		line(a, "That looks like a key or password, so it was not sent.", x, &y, w, TOOLBAR_ERROR, .UI)
	case u.waiting != .None: waiting(a, x, &y, w)
	case u.fault != .None:   trouble(a, x, &y, w)
	case !u.searched:
	case len(u.results.words) == 0:
		line(a, "Those words are too common to search for. Try a name or a topic.", x, &y, w, TEXT, .UI)
	case len(u.results.records) == 0:
		line(a, fmt.tprintf("No results for “%s”.", core.brief(u.asked, 80)), x, &y, w, TEXT, .UI)
	case:
		strong := 0
		for r in u.results.records do if r.strong do strong += 1
		n := len(u.results.records)
		line(a, fmt.tprintf("%d record%s for “%s”", n, n == 1 ? "" : "s", core.brief(u.asked, 60)), x, &y, w)
		for &r, i in u.results.records {
			if i == strong {
				y += 6
				line(a, strong == 0 ? "ONLY LOOSE MATCHES" : "LOOSER MATCHES", x, &y, w)
			}
			state := lb.record_state(&r)
			th := gx.gfx_label(g, .UI, r.title, w).h
			ex := core.brief(r.excerpt, 170)
			if r.closed do ex = "Only the title can be read."
			else if r.bare do ex = "Says how the run ended, not what it found."
			eh: f32 = ex != "" ? gx.gfx_label(g, .UI_Small, ex, w).h + 4 : 0
			h := th + eh + 40
			add_zone(a, .Library_Item, x - 8, y, w + 16, h - 4, i)
			if hovered(a, .Library_Item, i) do gx.fill_round(g, x - 8, y, w + 16, h - 4, 6, SIDEBAR_HOVER)
			gx.draw_text(g, .UI, r.title, x, y + 6, TEXT, 1, w)
			sw, _ := gx.measure_text(g, .UI_Small, state)
			gx.draw_text_line(g, .UI_Small, state, x, y + th + 10, library_state_color(state), w)
			gx.draw_text_line(g, .UI_Small, fmt.tprintf("  · %s record", r.kind), x + sw, y + th + 10, TEXT_MUTED, w - sw)
			if ex != "" do gx.draw_text(g, .UI_Small, ex, x, y + th + 30, TEXT_MUTED, 1, w)
			y += h
		}
	}
	return y
}

@(private = "file")
paint_record :: proc(a: ^App, x, y0, w: f32) -> f32 {
	g := &a.gfx
	u := &a.library.ui
	p := &u.page
	r := &p.record
	y := y0
	button(a, .Library_Back, u.from_chat ? "‹ Back to the chat" : "‹ Back to results", x - 10, y, 26, false, 0, .UI_Small, ACCENT)
	y += 36
	if r.id != "" {
		line(a, r.title, x, &y, w, TEXT, .UI_Bold)
		state := lb.record_state(r)
		line(a, state, x, &y, w, library_state_color(state), .UI_Small, 3)
		line(a, r.review != "" ? fmt.tprintf("%s record · review: %s", r.kind, r.review) : fmt.tprintf("%s record", r.kind), x, &y, w, TEXT_MUTED, .UI_Small, 3)
		line(a, r.id, x, &y, w, 0x5d6663)
		if p.changed do line(a, "This record has changed since you found it. This is the current version.", x, &y, w, ALERT)
		if r.bare do line(a, "This registers a run and how it ended. The findings are written up outside the Library, where SeekerType doesn't read.", x, &y, w, ALERT)
	}
	if u.waiting != .None {
		waiting(a, x, &y, w)
		return y
	}
	if u.fault != .None {
		trouble(a, x, &y, w)
		return y
	}
	gx.fill_rect(g, x, y, w, 1, 0x303633)
	y += 14
	switch {
	case r.closed:     line(a, "The Library shows this record's title and details, but not its text.", x, &y, w, TEXT, .UI)
	case p.text == "": line(a, "This record has no text.", x, &y, w, TEXT, .UI)
	case:              line(a, p.text, x, &y, w, TEXT, .UI, 14)
	}
	bx := x
	if len(u.offsets) > 0 do bx += pill(a, .Library_Part, "Earlier part", bx, y, false, true, 0, 28) + 6
	if p.next > 0 do bx += pill(a, .Library_Part, "Next part", bx, y, false, true, 1, 28) + 10
	if bx > x {
		gx.draw_text(g, .UI_Small, fmt.tprintf("%d%% read", (p.next > 0 ? p.next : r.length) * 100 / max(r.length, 1)), bx, y + 6, TEXT_MUTED)
		y += 44
	}
	return y
}

library_click :: proc(a: ^App, z: Zone) -> bool {
	u := &a.library.ui
	#partial switch z.id {
	case .Library_Go: library_search(a)
	case .Library_Again:
		if u.reading do read_part(a, u.want)
		else do library_search(a)
	case .Library_Stop:
		library_cancel(a, .Panel)
		u.waiting = .None
		if u.reading && u.page.record.id == "" do u.reading = false
	case .Library_Item:
		if z.param < len(u.results.records) {
			r := &u.results.records[z.param]
			library_open(a, r.id, r.revision)
			a.atlas.rail_scroll = 0
		}
	case .Library_Back:
		library_cancel(a, .Panel)
		u.waiting, u.fault, u.reading = .None, .None, false
		a.atlas.rail_scroll = 0
		if u.from_chat do a.kammi.ui.page = .Chat
	case .Library_Part:
		if z.param == 1 do read_part(a, u.page.next)
		else if len(u.offsets) > 0 do read_part(a, u.offsets[len(u.offsets) - 1])
	case:
		return false
	}
	return true
}

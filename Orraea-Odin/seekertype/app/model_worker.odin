package main

// Model worker: one thread owns the CUDA engines (crystallis-ner + bionic-jina share the
// device's primary context) and the semantic index. It never touches `a.backend`; results
// come back under the mutex and the UI thread applies them (WM_APP_MODELS_DONE).
//
//   Warm    load both crystals (R08: "warm analysis models"), then index every note
//   Ner     dynamic NER over the active note (R08: Build graph → analyze_active_document)
//   Index   embed changed paragraphs of saved notes
//   Search  embed the query, exact cosine over every paragraph
//   Recall  memory recall (orraea-recall over orraea-memory; R08 ResidentMemory recall)
//
// Warm also opens the memory store and publishes every changed note; Index publishes the
// saved note and syncs recall deltas. Memory works lexically even when the models fail.

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import win "core:sys/windows"
import core "../core"
import be "../backend"
import md "../models"

WM_APP_MODELS_DONE :: u32(0x8000 + 2)
SEM_K :: 24
RRF_K :: f32(60)

Model_Job_Kind :: enum u8 {Warm, Ner, Index, Search, Recall, Reshape}

Model_Note :: struct {
	rel:   string, // owned
	title: string, // owned
	text: string, // owned (empty: read path)
	path: string, // owned (Reshape: the new path, "" = deleted)
	id:   u64,    // Ner: the note's stable id, so the result follows a rename
}

Nli_Item :: struct {
	key:            u64,
	hash:           u64,
	premise:        string, // owned
	a_name, c_name: string, // owned
	ra, rc:         md.Nli_Role,
}

Nli_Result :: struct {
	key, hash: u64,
	verdict:   md.Nli_Verdict,
	ok:        bool,
}

Nli_Status :: struct {
	tried, ok: bool,
	error:     string, // static
	device:    [64]u8,
	device_n:  int,
	load_ms:   f64,
	judged:    int,
	pairs:     int,
	batch_ms:  f64, // last job
	batch_n:   int,
}

Model_Job :: struct {
	kind:  Model_Job_Kind,
	notes: []Model_Note,
	query: string, // owned
	scope: string, // owned (Recall: a note rel, or empty for the workspace)
	seq:   u64,
}

Model_Worker :: struct {
	app:     ^App,
	mutex:   sync.Mutex,
	cond:    sync.Cond,
	thread:  ^thread.Thread,
	queue:   [dynamic]Model_Job,
	stop:    bool,
	active:  bool,
	// owned by the worker thread
	models:  md.Models,
	index:   md.Sem_Index,
	mem:     md.Memory,
	mem_open_tried: bool,
	meta_dir: string, // owned
	// results, under mutex
	changed:     bool,
	state:       md.Model_State,
	error:       string,
	ner_path:    md.Engine_Path,
	jina_path:   md.Engine_Path,
	ner_load_ms: f64,
	jina_load_ms: f64,
	device:      [64]u8,
	device_len:  int,
	paragraphs:  int,
	notes_indexed: int,
	embedded:    int,
	index_ms:    f64,
	ner_ready:   bool,
	ner_note:    u64, // stable id
	ner_finds:   [dynamic]core.Ner_Find, // surfaces owned
	ner_ms:      f64,
	ner_windows: int,
	ner_ok:      bool,
	sem_ready:   bool,
	sem_seq:     u64,
	sem_hits:    [dynamic]md.Sem_Hit,
	sem_ms:      f64,
	sem_ok:      bool,
	mem_stats:   md.Memory_Stats,
	mem_ready:   bool,
	mem_seq:     u64,
	mem_items:   [dynamic]md.Memory_Item,
}

// UI-side view of the model runtime and the semantic half of search.
Model_UI :: struct {
	disabled:     bool,
	state:        md.Model_State,
	warming:      bool,
	error:        string,
	ner_path:     md.Engine_Path,
	jina_path:    md.Engine_Path,
	ner_load_ms:  f64,
	jina_load_ms: f64,
	device:       string, // owned
	paragraphs:   int,
	notes_indexed: int,
	embedded:     int,
	index_ms:     f64,
	ner_running:  bool,
	last_ner:     core.Ner_Publish_Receipt,
	last_ner_ms:  f64,
	last_ner_rel: string, // owned
	sem_seq:      u64,  // latest query pushed
	sem_query:    string, // owned, the query the hits answer
	sem_hits:     [dynamic]md.Sem_Hit,
	sem_ms:       f64,
	fused:        [dynamic]Fused_Hit,
	// memory recall (KAMMI rail)
	mem:          md.Memory_Stats,
	mem_query:    Text_Field,
	mem_note:     bool,   // scope: this note (else workspace)
	mem_seq:      u64,
	mem_asked:    string, // owned: query + scope of the last push
	mem_items:    [dynamic]md.Memory_Item,
	mem_pending:  bool,
	// relation adjudication (review candidates)
	nli_status:   Nli_Status,
	nli:          map[u64]md.Nli_Verdict, // relation key → verdict
	nli_sent:     map[u64]u64, // relation key → item hash sent
	nli_pending:  int,
}

Fused_Hit :: struct {
	note:       int,
	start, end: u32,
	lex_rank:   int, // 0 when not lexical
	sem_rank:   int, // 0 when not semantic
	lex_score:  f32,
	sem_score:  f32,
	rrf:        f32,
	excerpt:    string, // view (backend hit or semantic hit)
}

@(private = "file")
model_job_destroy :: proc(j: ^Model_Job) {
	for n in j.notes {
		delete(n.rel)
		delete(n.title)
		delete(n.text)
		delete(n.path)
	}
	delete(j.notes)
	delete(j.query)
	delete(j.scope)
	j^ = {}
}

model_worker_init :: proc(a: ^App) {
	w := &a.models
	w.app = a
	w.queue = make([dynamic]Model_Job, 0, 8)
	w.ner_finds = make([dynamic]core.Ner_Find, 0, 64)
	w.sem_hits = make([dynamic]md.Sem_Hit, 0, SEM_K)
	md.sem_init(&w.index)
	w.meta_dir = strings.concatenate({a.ws.root, "\\", core.META_DIR})
	w.mem_items = make([dynamic]md.Memory_Item, 0, 24)
	a.mui.mem_items = make([dynamic]md.Memory_Item, 0, 24)
	a.mui.nli = make(map[u64]md.Nli_Verdict)
	a.mui.nli_sent = make(map[u64]u64)
	a.mui.sem_hits = make([dynamic]md.Sem_Hit, 0, SEM_K)
	a.mui.fused = make([dynamic]Fused_Hit, 0, 2 * SEM_K)
}

@(private = "file")
model_push :: proc(a: ^App, job: Model_Job) {
	if a.mui.disabled {
		j := job
		model_job_destroy(&j)
		return
	}
	w := &a.models
	sync.mutex_lock(&w.mutex)
	if w.thread == nil {
		t := thread.create(model_worker_proc, .Normal, "seekertype-models")
		if t != nil {
			t.data = w
			w.thread = t
			thread.start(t)
		}
	}
	if job.kind == .Search || job.kind == .Recall {
		// only the newest query matters
		for i := len(w.queue) - 1; i >= 0; i -= 1 {
			if w.queue[i].kind == job.kind {
				model_job_destroy(&w.queue[i])
				ordered_remove(&w.queue, i)
			}
		}
	}
	append(&w.queue, job)
	sync.cond_signal(&w.cond)
	sync.mutex_unlock(&w.mutex)
}

model_worker_stop :: proc(a: ^App) {
	w := &a.models
	if w.thread != nil {
		sync.mutex_lock(&w.mutex)
		w.stop = true
		for &j in w.queue do model_job_destroy(&j)
		clear(&w.queue)
		sync.cond_broadcast(&w.cond)
		sync.mutex_unlock(&w.mutex)
		thread.join(w.thread)
		thread.destroy(w.thread)
		w.thread = nil
	}
	for &j in w.queue do model_job_destroy(&j)
	delete(w.queue)
	if !w.mem_open_tried do md.sem_destroy(&w.index) // else the thread released it with the engines
	delete(w.meta_dir)
	md.memory_items_clear(&w.mem_items)
	delete(w.mem_items)
	md.memory_items_clear(&a.mui.mem_items)
	delete(a.mui.mem_items)
	delete(a.mui.mem_asked)
	delete(a.mui.nli)
	delete(a.mui.nli_sent)
	for f in w.ner_finds do delete(f.surface)
	delete(w.ner_finds)
	md.sem_hits_clear(&w.sem_hits)
	delete(w.sem_hits)
	u := &a.mui
	delete(u.device)
	delete(u.last_ner_rel)
	delete(u.sem_query)
	md.sem_hits_clear(&u.sem_hits)
	delete(u.sem_hits)
	delete(u.fused)
}

@(private = "file")
model_worker_proc :: proc(t: ^thread.Thread) {
	context = runtime.default_context()
	w := (^Model_Worker)(t.data)
	a := w.app
	for {
		sync.mutex_lock(&w.mutex)
		for !w.stop && len(w.queue) == 0 do sync.cond_wait(&w.cond, &w.mutex)
		if w.stop {
			w.active = false
			sync.mutex_unlock(&w.mutex)
			// the CUDA engines and the store are released on the thread that owns them
			md.memory_close(&w.mem)
			md.sem_destroy(&w.index)
			md.models_destroy(&w.models)
			w.mem_open_tried = true
			return
		}
		job := w.queue[0]
		ordered_remove(&w.queue, 0)
		w.active = true
		sync.mutex_unlock(&w.mutex)

		m := &w.models
		if m.state != .Ready do md.models_warm(m)
		if !w.mem_open_tried {
			w.mem_open_tried = true
			md.memory_open(&w.mem, w.meta_dir, m) // lexical-only when the models failed
		}
		items := make([dynamic]md.Memory_Item, 0, 24)

		// results computed outside the lock
		finds := make([dynamic]core.Ner_Find, 0, 64)
		ner_ms: f64
		windows := 0
		ner_ok := false
		hits := make([dynamic]md.Sem_Hit, 0, SEM_K)
		sem_ok := false
		sem_ms: f64

		if job.kind == .Warm || job.kind == .Index {
			// read once; feeds both the semantic index and memory
			texts := make([]string, len(job.notes))
			defer {
				for t in texts do delete(t)
				delete(texts)
			}
			mnotes := make([]md.Memory_Note, len(job.notes))
			defer delete(mnotes)
			for n, i in job.notes {
				if len(n.text) > 0 {
					texts[i] = strings.clone(n.text)
				} else if len(n.path) > 0 {
					if data, err := os.read_entire_file(n.path, context.allocator); err == nil do texts[i] = string(data)
				}
				mnotes[i] = md.Memory_Note{rel = n.rel, title = n.title, text = texts[i]}
			}
			md.memory_sync(&w.mem, mnotes, job.kind == .Warm)
			if job.kind == .Warm {
				// a full sync: vectors of notes that left the workspace go too
				keep := make(map[string]bool, len(job.notes), context.temp_allocator)
				for n in job.notes do keep[n.rel] = true
				md.sem_retain(&w.index, keep)
			}
			free_all(context.temp_allocator)
			if m.state == .Ready {
				t0 := time.tick_now()
				embedded := 0
				for n, i in job.notes {
					if md.sem_sync_note(&w.index, m, n.rel, texts[i]) do embedded += w.index.embedded
					free_all(context.temp_allocator)
				}
				w.index.embedded = embedded
				w.index.last_sync_ms = time.duration_milliseconds(time.tick_since(t0))
			}
		} else if job.kind == .Reshape {
			for n in job.notes {
				if n.path != "" do md.sem_rename(&w.index, n.rel, n.path)
				else do md.sem_remove(&w.index, n.rel)
			}
		} else if job.kind == .Recall {
			md.memory_recall(&w.mem, job.query, job.scope, &items)
		}
		if m.state == .Ready {
			#partial switch job.kind {
			case .Ner:
				if len(job.notes) == 1 {
					t0 := time.tick_now()
					found := make([dynamic]md.Found, 0, 64, context.temp_allocator)
					windows, ner_ok = md.models_ner(m, job.notes[0].text, &found)
					for f in found {
						append(&finds, core.Ner_Find{kind = f.kind, surface = f.surface, score = f.score})
					}
					ner_ms = time.duration_milliseconds(time.tick_since(t0))
				}
			case .Search:
				t0 := time.tick_now()
				sem_ok = md.sem_query(&w.index, m, job.query, SEM_K, &hits)
				sem_ms = time.duration_milliseconds(time.tick_since(t0))
			}
		}
		free_all(context.temp_allocator)

		sync.mutex_lock(&w.mutex)
		w.changed = true
		w.state = m.state
		w.error = m.error
		w.ner_path, w.jina_path = m.ner_path, m.jina_path
		w.ner_load_ms, w.jina_load_ms = m.ner_ms, m.jina_ms
		w.device_len = copy(w.device[:], m.device)
		w.paragraphs = w.index.paragraphs
		w.notes_indexed = len(w.index.notes)
		if job.kind == .Index || job.kind == .Warm {
			w.embedded = w.index.embedded
			w.index_ms = w.index.last_sync_ms
		}
		if job.kind == .Ner {
			for f in w.ner_finds do delete(f.surface)
			delete(w.ner_finds)
			w.ner_finds = finds
			w.ner_note = job.notes[0].id if len(job.notes) == 1 else 0
			w.ner_ms, w.ner_windows, w.ner_ok = ner_ms, windows, ner_ok && m.state == .Ready
			w.ner_ready = true
		} else {
			delete(finds)
		}
		w.mem_stats = w.mem.stats
		if job.kind == .Recall {
			md.memory_items_clear(&w.mem_items)
			delete(w.mem_items)
			w.mem_items = items
			w.mem_seq = job.seq
			w.mem_ready = true
		} else {
			md.memory_items_clear(&items)
			delete(items)
		}
		if job.kind == .Search {
			md.sem_hits_clear(&w.sem_hits)
			delete(w.sem_hits)
			w.sem_hits = hits
			w.sem_seq = job.seq
			w.sem_ms = sem_ms
			w.sem_ok = sem_ok
			w.sem_ready = true
		} else {
			delete(hits)
		}
		w.active = false
		sync.mutex_unlock(&w.mutex)
		model_job_destroy(&job)
		if a.hwnd != nil do _ = win.PostMessageW(a.hwnd, WM_APP_MODELS_DONE, 0, 0)
	}
}

// UI thread: takes finished results.
model_worker_poll :: proc(a: ^App) {
	w := &a.models
	u := &a.mui
	sync.mutex_lock(&w.mutex)
	if !w.changed {
		sync.mutex_unlock(&w.mutex)
		return
	}
	w.changed = false
	u.state = w.state
	u.error = w.error
	u.warming = w.state == .Off
	u.ner_path, u.jina_path = w.ner_path, w.jina_path
	u.ner_load_ms, u.jina_load_ms = w.ner_load_ms, w.jina_load_ms
	dev := string(w.device[:w.device_len])
	if dev != u.device {
		delete(u.device)
		u.device = strings.clone(dev)
	}
	u.paragraphs, u.notes_indexed = w.paragraphs, w.notes_indexed
	u.embedded, u.index_ms = w.embedded, w.index_ms

	ner_note: u64
	ner_finds: [dynamic]core.Ner_Find
	ner_ms: f64
	ner_ok := false
	have_ner := w.ner_ready
	if have_ner {
		w.ner_ready = false
		ner_note = w.ner_note
		ner_finds = w.ner_finds
		w.ner_finds = make([dynamic]core.Ner_Find, 0, 64)
		ner_ms, ner_ok = w.ner_ms, w.ner_ok
	}
	have_sem := w.sem_ready && w.sem_seq == u.sem_seq
	if w.sem_ready {
		w.sem_ready = false
		if have_sem {
			md.sem_hits_clear(&u.sem_hits)
			for h in w.sem_hits do append(&u.sem_hits, h) // ownership moves
			clear(&w.sem_hits)
			u.sem_ms = w.sem_ms
		}
	}
	u.mem = w.mem_stats
	if w.mem_ready {
		w.mem_ready = false
		if w.mem_seq == u.mem_seq {
			md.memory_items_clear(&u.mem_items)
			for it in w.mem_items do append(&u.mem_items, it) // ownership moves
			clear(&w.mem_items)
			u.mem_pending = false
		}
	}
	sync.mutex_unlock(&w.mutex)

	if have_ner {
		defer {
			for f in ner_finds do delete(f.surface)
			delete(ner_finds)
		}
		u.ner_running = false
		ner_rel, here := core.workspace_note_by_id(&a.ws, ner_note) // it may have been renamed or deleted meanwhile
		if !ner_ok {
			set_status(a, u.state == .Failed ? fmt.tprintf("NER BLOCKED / %s", u.error) : "NER FAILED / NOTHING PUBLISHED", true)
		} else if !here {
			set_status(a, "BUILD GRAPH / THE NOTE IS GONE / NOTHING PUBLISHED", true)
		} else {
			rc := core.workspace_publish_ner(&a.ws, ner_rel, ner_finds[:])
			u.last_ner = rc
			u.last_ner_ms = ner_ms
			delete(u.last_ner_rel)
			u.last_ner_rel = strings.clone(ner_rel)
			saved := core.workspace_save_meta(&a.ws)
			found_changed(a)
			set_status(a, fmt.tprintf("NER / %d MENTIONS / %d ENTITIES (+%d -%d) / %.0f MS%s",
				rc.mentions, rc.rows, rc.added, rc.dropped, ner_ms, saved ? "" : " / SAVE FAILED"), !saved)
		}
	}
	if have_sem do search_fuse(a)
	invalidate(a)
}

// The found entities changed (an NER run, or a note deleted or restored): repaint the open
// note and run the graph's native route on the new registry.
found_changed :: proc(a: ^App) {
	a.atlas.inspect_tag = 0 // entity indices may have moved
	project_entities(a)
	a.paint_gen += 1
	sync_entity_colors(a)
	a.backend.review.scene_dirty = true
	atlas_registry_changed(a)
}

// ------------------------------------------------------------------ entry points

model_warm_async :: proc(a: ^App) {
	if a.mui.disabled do return
	notes := make([]Model_Note, len(a.ws.notes))
	for n, i in a.ws.notes {
		notes[i] = Model_Note{rel = strings.clone(n.rel), title = strings.clone(n.name), path = strings.clone(core.workspace_abs(&a.ws, n.rel))}
	}
	a.mui.warming = a.mui.state != .Ready
	model_push(a, Model_Job{kind = .Warm, notes = notes})
}

// Workspace structure changed: each note's old path, and its new one ("" = deleted).
// The search vectors follow without re-embedding; a Warm after it re-syncs memory.
model_reshape_async :: proc(a: ^App, olds, news: []string) {
	if a.mui.disabled do return
	notes := make([]Model_Note, len(olds))
	for o, i in olds do notes[i] = Model_Note{rel = strings.clone(o), path = strings.clone(news[i])}
	model_push(a, Model_Job{kind = .Reshape, notes = notes})
	model_warm_async(a)
}

model_index_note_async :: proc(a: ^App, rel, title, markdown: string) {
	if a.mui.disabled do return
	notes := make([]Model_Note, 1)
	notes[0] = Model_Note{rel = strings.clone(rel), title = strings.clone(title), text = strings.clone(markdown)}
	model_push(a, Model_Job{kind = .Index, notes = notes})
}

// Build graph: dynamic NER over the active note, then the native route (R08 run pipeline).
model_ner_active_async :: proc(a: ^App) -> bool {
	if a.mui.disabled || a.mui.ner_running do return false
	if a.note < 0 || a.note >= len(a.ws.notes) do return false
	notes := make([]Model_Note, 1)
	notes[0] = Model_Note{
		rel  = strings.clone(a.ws.notes[a.note].rel),
		id   = core.workspace_entry_id(&a.ws, a.ws.notes[a.note].rel, .Note),
		text = strings.clone(core.editor_markdown_persisted(&a.ed, context.temp_allocator)),
	}
	a.mui.ner_running = true
	model_push(a, Model_Job{kind = .Ner, notes = notes})
	return true
}

model_search_async :: proc(a: ^App, query: string) {
	u := &a.mui
	if u.disabled do return
	if query == u.sem_query && u.sem_seq > 0 do return
	delete(u.sem_query)
	u.sem_query = strings.clone(query)
	u.sem_seq += 1
	md.sem_hits_clear(&u.sem_hits)
	if len(strings.trim_space(query)) == 0 do return
	model_push(a, Model_Job{kind = .Search, query = strings.clone(query), seq = u.sem_seq})
}

// ------------------------------------------------------------------ hybrid search

// Reciprocal-rank fusion of the lexical (syve-bridge) and semantic (Jina) lists. A semantic
// paragraph that contains a lexical span folds into that span's row. UI thread, backend idle.
search_fuse :: proc(a: ^App) {
	u := &a.mui
	clear(&u.fused)
	if a.atlas.worker_busy {
		a.atlas.search_pending = true
		return
	}
	b := &a.backend
	for h, i in b.hits {
		append(&u.fused, Fused_Hit{
			note = h.note, start = h.start, end = h.end, lex_rank = i + 1, lex_score = h.score,
			rrf = 1 / (RRF_K + f32(i + 1)), excerpt = h.excerpt,
		})
	}
	q := string(a.atlas.query[:a.atlas.query_len])
	if q == u.sem_query {
		outer: for h, i in u.sem_hits {
			ni := be.note_index(b, h.rel)
			if ni < 0 || b.notes[ni].gone do continue
			r := 1 / (RRF_K + f32(i + 1))
			for &f in u.fused {
				if f.note == ni && f.sem_rank == 0 && f.start < h.end && h.start < f.end {
					f.sem_rank, f.sem_score = i + 1, h.score
					f.rrf += r
					continue outer
				}
			}
			append(&u.fused, Fused_Hit{
				note = ni, start = h.start, end = h.end, sem_rank = i + 1, sem_score = h.score, rrf = r, excerpt = h.excerpt,
			})
		}
	}
	// stable: by fused score, then lexical order
	for i in 1 ..< len(u.fused) {
		x := u.fused[i]
		j := i
		for j > 0 && u.fused[j - 1].rrf < x.rrf {
			u.fused[j] = u.fused[j - 1]
			j -= 1
		}
		u.fused[j] = x
	}
}

// R08 RecallMemory from the KAMMI rail. Scope: the workspace, or the open note.
memory_recall_async :: proc(a: ^App) {
	u := &a.mui
	if u.disabled do return
	q := strings.trim_space(field_text(&u.mem_query))
	scope := ""
	if u.mem_note && a.note >= 0 && a.note < len(a.ws.notes) do scope = a.ws.notes[a.note].rel
	asked := strings.concatenate({q, "\x00", scope}, context.temp_allocator)
	if asked == u.mem_asked do return
	delete(u.mem_asked)
	u.mem_asked = strings.clone(asked)
	u.mem_seq += 1
	md.memory_items_clear(&u.mem_items)
	if q == "" {
		u.mem_pending = false
		return
	}
	u.mem_pending = true
	model_push(a, Model_Job{kind = .Recall, query = strings.clone(q), scope = strings.clone(scope), seq = u.mem_seq})
}

@(private = "file")
nli_role :: proc(k: core.Entity_Kind) -> md.Nli_Role {
	#partial switch k {
	case .Character, .NPC: return .Person
	case .Faction:         return .Group
	case .Location:        return .Place
	}
	return .Other
}

// Sends every open review candidate whose evidence or entities changed since it was last
// judged. Needs the backend idle (it reads the candidate's evidence bytes).
nli_review_async :: proc(a: ^App) {
	u := &a.mui
	if u.disabled || a.atlas.worker_busy do return
	if u.nli_status.tried && !u.nli_status.ok do return // the engine failed; its status says why
	b := &a.backend
	rels := make([dynamic]Nli_Item, 0, 32)
	for cd in b.review.candidates {
		if cd.state != .Open || cd.published || cd.refusal != .Ok do continue
		if int(cd.a) >= len(b.entities) || int(cd.c) >= len(b.entities) do continue
		src := be.backend_source_bytes(b, int(cd.note))
		if int(cd.end) > len(src) || cd.start >= cd.end do continue
		ea, ec := b.entities[cd.a], b.entities[cd.c]
		premise := string(src[cd.start:cd.end])
		ra, rc := nli_role(ea.kind), nli_role(ec.kind)
		h := u64(14695981039346656037)
		for part in ([?]string{premise, "\x00", ea.surface, "\x00", ec.surface}) {
			for c in transmute([]u8)part do h = (h ~ u64(c)) * 1099511628211
		}
		h = (h ~ u64(ra) << 8 ~ u64(rc)) * 1099511628211
		if sent, ok := u.nli_sent[cd.key]; ok && sent == h do continue
		u.nli_sent[cd.key] = h
		append(&rels, Nli_Item{key = cd.key, hash = h, premise = strings.clone(premise), a_name = strings.clone(ea.surface), c_name = strings.clone(ec.surface), ra = ra, rc = rc})
	}
	if len(rels) == 0 {
		delete(rels)
		return
	}
	u.nli_pending += 1
	vulkan_push_nli(a, rels[:])
}

package main

// Background worker thread for SeekerType's Atlas backend.
//
// Invariant: while `a.atlas.worker_busy` is true, the UI thread does not touch
// `a.backend` at all (it paints from cached counters and skips graph sync/picking).
// Once the worker drains its queue, sets `active = false, completed = true` and
// posts `WM_APP_ATLAS_DONE`, the UI thread polls under `w.mutex` and reclaims
// exclusive access to `a.backend` with zero locking during normal 144 Hz rendering.

import "base:runtime"
import "core:os"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import win "core:sys/windows"
import core "../core"
import sc "../scene"
import be "../backend"

WM_APP_ATLAS_DONE :: u32(0x8000 + 1)
COMPACT_IDLE_MS :: u32(3000)

Worker_Job_Kind :: enum u8 {
	Load,
	Put_Note,
	Sync_Registry,
	Refresh,
	Compact,
	Search,
	Move_Notes, // rename (to != "") or delete (to == "") notes in the graph
}

Worker_Note :: struct {
	rel:   string, // owned
	title: string, // owned
	text:  string, // owned (Put_Note)
	path:  string, // owned (Load)
	to:    string, // owned (Move_Notes; "" = deleted)
}

Worker_Ent :: struct {
	kind:    core.Entity_Kind,
	surface: string, // owned
	label:   string, // owned
}

Worker_Job :: struct {
	kind:         Worker_Job_Kind,
	space:        sc.Space,
	write_slot:   int,
	query:        string, // owned
	notes:        []Worker_Note,
	ents:         []Worker_Ent,
	want_refresh: bool,
	want_index:   bool, // a search is open: build its word index here, not on the window's thread
}

Atlas_Worker :: struct {
	app:              ^App,
	mutex:            sync.Mutex,
	cond:             sync.Cond,
	thread:           ^thread.Thread,
	queue:            [dynamic]Worker_Job,
	stop:             bool,
	active:           bool,
	completed:        bool,
	last_err:         string,
	last_load_ms:     f64,
	last_refresh_ms:  f64,
	last_compact_ms:  f64,
	last_did_refresh: bool,
	last_did_search:  bool,
	last_did_compact: bool,
	last_slot:        int,
}

@(private = "file")
worker_job_destroy :: proc(j: ^Worker_Job) {
	if len(j.query) > 0 do delete(j.query)
	for n in j.notes {
		if len(n.rel) > 0 do delete(n.rel)
		if len(n.title) > 0 do delete(n.title)
		if len(n.text) > 0 do delete(n.text)
		if len(n.path) > 0 do delete(n.path)
		if len(n.to) > 0 do delete(n.to)
	}
	if len(j.notes) > 0 do delete(j.notes)
	for e in j.ents {
		if len(e.surface) > 0 do delete(e.surface)
		if len(e.label) > 0 do delete(e.label)
	}
	if len(j.ents) > 0 do delete(j.ents)
	j^ = {}
}

@(private = "file")
clone_registry_ents :: proc(reg: ^core.Entity_Registry) -> []Worker_Ent {
	if len(reg.entities) == 0 do return nil
	out := make([]Worker_Ent, len(reg.entities))
	for e, i in reg.entities {
		out[i] = Worker_Ent{
			kind    = e.kind,
			surface = strings.clone(e.surface),
			label   = strings.clone(e.label),
		}
	}
	return out
}

atlas_worker_init :: proc(a: ^App) {
	w := &a.worker
	w.app = a
	w.queue = make([dynamic]Worker_Job, 0, 8)
}

atlas_worker_start_locked :: proc(w: ^Atlas_Worker) {
	if w.thread != nil do return
	t := thread.create(atlas_worker_proc, .Normal, "seekertype-atlas")
	if t == nil do return
	t.data = w
	w.thread = t
	thread.start(t)
}

atlas_worker_push :: proc(a: ^App, job: Worker_Job) {
	w := &a.worker
	job := job
	job.want_index = a.atlas.query_len > 0 || a.atlas.tab == .Search
	sync.mutex_lock(&w.mutex)
	atlas_worker_start_locked(w)
	append(&w.queue, job)
	w.completed = false
	a.atlas.worker_busy = true
	sync.cond_signal(&w.cond)
	sync.mutex_unlock(&w.mutex)
}

atlas_worker_stop :: proc(a: ^App) {
	w := &a.worker
	if w.thread != nil {
		sync.mutex_lock(&w.mutex)
		w.stop = true
		sync.cond_broadcast(&w.cond)
		sync.mutex_unlock(&w.mutex)
		thread.join(w.thread)
		thread.destroy(w.thread)
		w.thread = nil
	}
	for &j in w.queue do worker_job_destroy(&j)
	delete(w.queue)
	w.queue = nil
	a.atlas.worker_busy = false
}

// Blocks until the worker drains all queued jobs (used by benches / tests).
atlas_worker_wait :: proc(a: ^App) {
	w := &a.worker
	if w.thread == nil {
		a.atlas.worker_busy = false
		return
	}
	for {
		sync.mutex_lock(&w.mutex)
		idle := !w.active && len(w.queue) == 0
		sync.mutex_unlock(&w.mutex)
		if idle do break
		time.sleep(200 * time.Microsecond)
	}
	atlas_worker_poll(a)
}

@(private = "file")
worker_run_refresh :: proc(b: ^be.Backend, atlas_dir: string, space: sc.Space, write_slot: int, have_ready: bool) -> (err_msg: string, ms: f64, ok: bool) {
	pending := be.backend_needs_refresh(b)
	if !pending && have_ready do return "", 0, false
	t0 := time.tick_now()
	if be.backend_pending(b) && !be.backend_commit(b) && b.stats.error != .Ok {
		return "The backend refused the last update.", time.duration_milliseconds(time.tick_since(t0)), false
	}
	if !be.backend_build_story(b) {
		return "No cohort is published yet.", time.duration_milliseconds(time.tick_since(t0)), false
	}
	if !be.backend_build_scene(b, space, false) {
		return "The atlas scene did not compile.", time.duration_milliseconds(time.tick_since(t0)), false
	}
	if !be.backend_write_archive(b, atlas_dir, write_slot, space) {
		return "Writing the atlas archives failed.", time.duration_milliseconds(time.tick_since(t0)), true
	}
	return "", time.duration_milliseconds(time.tick_since(t0)), true
}

@(private = "file")
worker_apply_ents :: proc(b: ^be.Backend, ents: []Worker_Ent) {
	reg: core.Entity_Registry
	core.registry_init(&reg, context.temp_allocator)
	for e in ents {
		append(&reg.entities, core.Entity{kind = e.kind, surface = e.surface, label = e.label})
	}
	be.backend_sync_registry(b, &reg)
}

@(private = "file")
atlas_worker_proc :: proc(t: ^thread.Thread) {
	context = runtime.default_context()
	w := (^Atlas_Worker)(t.data)
	a := w.app
	b := &a.backend
	for {
		job: Worker_Job
		sync.mutex_lock(&w.mutex)
		for !w.stop && len(w.queue) == 0 {
			sync.cond_wait(&w.cond, &w.mutex)
		}
		if w.stop && len(w.queue) == 0 {
			w.active = false
			sync.mutex_unlock(&w.mutex)
			return
		}
		job = w.queue[0]
		ordered_remove(&w.queue, 0)
		w.active = true
		sync.mutex_unlock(&w.mutex)

		err_msg := ""
		did_refresh := false
		did_search := false
		did_compact := false
		load_ms: f64 = 0
		refresh_ms: f64 = 0
		compact_ms: f64 = 0
		slot_out := job.write_slot

		switch job.kind {
		case .Load:
			tl := time.tick_now()
			for n in job.notes {
				data, err := os.read_entire_file(n.path, context.temp_allocator)
				if err != nil do continue
				be.backend_put_note(b, n.rel, n.title, string(data))
			}
			worker_apply_ents(b, job.ents)
			err_msg, refresh_ms, did_refresh = worker_run_refresh(b, a.atlas_dir, job.space, job.write_slot, false)
			load_ms = time.duration_milliseconds(time.tick_since(tl))
		case .Put_Note:
			for n in job.notes {
				be.backend_put_note(b, n.rel, n.title, n.text)
			}
			if job.want_refresh {
				err_msg, refresh_ms, did_refresh = worker_run_refresh(b, a.atlas_dir, job.space, job.write_slot, true)
			}
		case .Move_Notes:
			for n in job.notes {
				if n.to != "" do be.backend_move_note(b, n.rel, n.to, n.title)
				else do be.backend_retire_note(b, n.rel)
			}
			err_msg, refresh_ms, did_refresh = worker_run_refresh(b, a.atlas_dir, job.space, job.write_slot, true)
		case .Sync_Registry:
			worker_apply_ents(b, job.ents)
			if job.want_refresh {
				err_msg, refresh_ms, did_refresh = worker_run_refresh(b, a.atlas_dir, job.space, job.write_slot, true)
			}
		case .Refresh:
			err_msg, refresh_ms, did_refresh = worker_run_refresh(b, a.atlas_dir, job.space, job.write_slot, true)
		case .Compact:
			if be.backend_should_compact(b) {
				if be.backend_compact(b) {
					did_compact = true
					compact_ms = b.stats.last_compact_ms
					err_msg, refresh_ms, did_refresh = worker_run_refresh(b, a.atlas_dir, job.space, job.write_slot, false)
				}
			}
		case .Search:
			be.backend_search(b, job.query)
			did_search = true
		}
		if did_refresh && job.want_index do be.backend_search_prepare(b)

		worker_job_destroy(&job)
		free_all(context.temp_allocator)

		notify := false
		sync.mutex_lock(&w.mutex)
		w.last_err = err_msg
		if did_refresh {
			w.last_did_refresh = true
			w.last_refresh_ms = refresh_ms
			w.last_slot = slot_out
		}
		if load_ms > 0 do w.last_load_ms = load_ms
		if did_compact {
			w.last_did_compact = true
			w.last_compact_ms = compact_ms
		}
		if did_search do w.last_did_search = true
		w.active = false
		if len(w.queue) == 0 {
			w.completed = true
			notify = true
		}
		sync.mutex_unlock(&w.mutex)

		if notify && a.hwnd != nil {
			_ = win.PostMessageW(a.hwnd, WM_APP_ATLAS_DONE, 0, 0)
		}
	}
}

atlas_worker_poll :: proc(a: ^App) {
	if !a.atlas.worker_busy do return
	w := &a.worker
	sync.mutex_lock(&w.mutex)
	if !w.completed || w.active || len(w.queue) > 0 {
		sync.mutex_unlock(&w.mutex)
		return
	}
	err_msg := w.last_err
	did_refresh := w.last_did_refresh
	did_compact := w.last_did_compact
	did_search := w.last_did_search
	load_ms := w.last_load_ms
	refresh_ms := w.last_refresh_ms
	slot_out := w.last_slot
	w.completed = false
	w.last_did_refresh = false
	w.last_did_compact = false
	w.last_did_search = false
	w.last_load_ms = 0
	sync.mutex_unlock(&w.mutex)

	u := &a.atlas
	b := &a.backend
	u.worker_busy = false
	u.error = err_msg
	if load_ms > 0 do u.load_ms = load_ms
	if did_compact do _ = did_compact
	if did_refresh {
		sel_id := u.selected_stable_id
		u.slot = slot_out
		u.ready = true
		u.refresh_ms = refresh_ms
		u.refreshes += 1
		a.graph.hover = -1
		a.graph.selected = -1
		if sel_id != 0 do for nd, i in b.scene.nodes do if nd.stable_id == sel_id {a.graph.selected = i32(i); break}
		atlas_rebuild_rows(a)
		atlas_validate_inspect(a)
		if u.query_len > 0 do be.backend_search(b, string(u.query[:u.query_len]))
		search_fuse(a)
		atlas_snapshot_counters(a)
		nli_review_async(a) // judge new or changed open candidates
		if a.graph.canvas != nil do win.InvalidateRect(a.graph.canvas, nil, false)
	} else if did_search {
		search_fuse(a)
		atlas_snapshot_counters(a)
	}
	if u.search_pending {
		u.search_pending = false
		atlas_search_changed(a)
	}
	invalidate(a)
}

atlas_snapshot_counters :: proc(a: ^App) {
	u := &a.atlas
	b := &a.backend
	u.cached_entities = be.backend_active_entities(b)
	u.cached_cohort = b.stats.meta.cohort_id
	u.cached_live_nodes = b.stats.live_nodes
	u.cached_live_edges = b.stats.live_edges
	u.cached_apply_ms = b.stats.last_apply_ms
}

@(private = "file")
next_write_slot :: proc(a: ^App) -> int {
	if a.graph.engine_ok do return 1 - a.graph.loaded_slot
	return a.atlas.ready ? 1 - a.atlas.slot : 0
}

atlas_load_async :: proc(a: ^App) {
	u := &a.atlas
	if u.ready {
		u.selected_stable_id = 0
	}
	notes := make([]Worker_Note, len(a.ws.notes))
	for n, i in a.ws.notes {
		notes[i] = Worker_Note{
			rel   = strings.clone(n.rel),
			title = strings.clone(n.name),
			path  = strings.clone(core.workspace_abs(&a.ws, n.rel)),
		}
	}
	ents := clone_registry_ents(&a.ws.registry)
	atlas_worker_push(a, Worker_Job{
		kind         = .Load,
		space        = a.graph.space,
		write_slot   = next_write_slot(a),
		notes        = notes,
		ents         = ents,
		want_refresh = true,
	})
}

atlas_note_saved_async :: proc(a: ^App, rel, title, markdown: string) {
	if !a.atlas.worker_busy && a.graph.selected >= 0 && int(a.graph.selected) < len(a.backend.scene.nodes) {
		a.atlas.selected_stable_id = a.backend.scene.nodes[a.graph.selected].stable_id
	}
	notes := make([]Worker_Note, 1)
	notes[0] = Worker_Note{
		rel   = strings.clone(rel),
		title = strings.clone(title),
		text  = strings.clone(markdown),
	}
	atlas_worker_push(a, Worker_Job{
		kind         = .Put_Note,
		space        = a.graph.space,
		write_slot   = next_write_slot(a),
		notes        = notes,
		want_refresh = true,
	})
}

// Workspace structure changed: `moves` pairs old and new note paths (new "" = deleted).
atlas_notes_moved_async :: proc(a: ^App, notes: []Worker_Note) {
	atlas_worker_push(a, Worker_Job{
		kind         = .Move_Notes,
		space        = a.graph.space,
		write_slot   = next_write_slot(a),
		notes        = notes,
		want_refresh = true,
	})
}

atlas_registry_changed_async :: proc(a: ^App) {
	if !a.atlas.worker_busy && a.graph.selected >= 0 && int(a.graph.selected) < len(a.backend.scene.nodes) {
		a.atlas.selected_stable_id = a.backend.scene.nodes[a.graph.selected].stable_id
	}
	atlas_worker_push(a, Worker_Job{
		kind         = .Sync_Registry,
		space        = a.graph.space,
		write_slot   = next_write_slot(a),
		ents         = clone_registry_ents(&a.ws.registry),
		want_refresh = true,
	})
}

atlas_compact_async :: proc(a: ^App) {
	if !a.atlas.worker_busy && a.graph.selected >= 0 && int(a.graph.selected) < len(a.backend.scene.nodes) {
		a.atlas.selected_stable_id = a.backend.scene.nodes[a.graph.selected].stable_id
	}
	atlas_worker_push(a, Worker_Job{
		kind         = .Compact,
		space        = a.graph.space,
		write_slot   = next_write_slot(a),
		want_refresh = true,
	})
}

// Runs the native route again on the worker (scene, review and archive), without new edits.
atlas_refresh_async :: proc(a: ^App) {
	atlas_worker_push(a, Worker_Job{
		kind         = .Refresh,
		space        = a.graph.space,
		write_slot   = next_write_slot(a),
		want_refresh = true,
	})
}

package main

// --atlas-bench: drives the backend and the in-window renderer on a generated workspace
// (notes, chapters, paragraphs, tagged entities; text generated here, not taken from any
// book) and writes timings as JSON. Measures the cold apply, per-save refresh (apply, story,
// scene, archives), tag / untag, search, and GPU frames per space through graph-render-v2.

import "core:fmt"
import "core:math"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"
import win "core:sys/windows"
import core "../core"
import sc "../scene"
import be "../backend"
import gr "../../graph-render-v2/src"

@(private = "file")
Rng :: struct {s: u64}

@(private = "file")
rnd :: proc(r: ^Rng, n: int) -> int {
	r.s = r.s * 6364136223846793005 + 1442695040888963407
	return int((r.s >> 33) % u64(n))
}

@(private = "file")
NAMES_A := [?]string{"Mara", "Oren", "Ysolde", "Tobin", "Kell", "Avra", "Dain", "Iselle", "Corvin", "Nessa", "Bram", "Lio", "Sefa", "Wren", "Haldor", "Tamsin", "Ruel", "Pell", "Odile", "Fenn"}
@(private = "file")
NAMES_B := [?]string{"Vale", "Marr", "Rusk", "Ashby", "Thorne", "Quill", "Harrow", "Lisk", "Brennan", "Coyle", "Dunmore", "Ember"}
@(private = "file")
PLACES := [?]string{"Vellmoor", "Salt Bridge", "Kestrel Ford", "Greywater", "the Low Market", "Hollin Gate", "Corran Hill", "the Tallow Quay", "Mirefield", "Ostrel", "the Bell Tower", "Ninefold"}
@(private = "file")
GROUPS := [?]string{"Lantern Guild", "Ashen Choir", "River Wardens", "Tallow Union", "Grey Archive", "Bell Wardens"}
@(private = "file")
VERBS := [?]string{"walked to", "argued about", "wrote to", "waited near", "remembered", "searched", "left", "returned to", "spoke of", "watched"}
@(private = "file")
TAILS := [?]string{"before the second bell", "in the fog", "without a word", "at dusk", "with a sealed letter", "as the lamps went out", "for the third time", "while the river rose"}

Bench_Series :: struct {
	v: [dynamic]f64,
}

@(private = "file")
pct :: proc(s: []f64, q: f64) -> f64 {
	if len(s) == 0 do return 0
	c := slice.clone(s, context.temp_allocator)
	slice.sort(c)
	return c[min(int(q * f64(len(c) - 1) + 0.5), len(c) - 1)]
}

@(private = "file")
gen_paragraph :: proc(r: ^Rng, sb: ^strings.Builder, people: []string) {
	n := 2 + rnd(r, 3)
	for k in 0 ..< n {
		if k > 0 do strings.write_byte(sb, ' ')
		who := people[rnd(r, len(people))]
		switch rnd(r, 3) {
		case 0:
			fmt.sbprintf(sb, "%s %s %s %s.", who, VERBS[rnd(r, len(VERBS))], PLACES[rnd(r, len(PLACES))], TAILS[rnd(r, len(TAILS))])
		case 1:
			fmt.sbprintf(sb, "The %s sent word to %s %s.", GROUPS[rnd(r, len(GROUPS))], who, TAILS[rnd(r, len(TAILS))])
		case:
			fmt.sbprintf(sb, "%s and %s %s %s.", who, people[rnd(r, len(people))], VERBS[rnd(r, len(VERBS))], PLACES[rnd(r, len(PLACES))])
		}
	}
}

run_atlas_bench :: proc(a: ^App, out_path: string, notes, paras_per_note: int) -> bool {
	r := Rng{20261220}
	b := &a.backend
	u := &a.atlas
	// people: first x last combinations
	people := make([dynamic]string, 0, 240, context.temp_allocator)
	for fa in NAMES_A do for lb in NAMES_B {
		append(&people, strings.concatenate({fa, " ", lb}, context.temp_allocator))
		if len(people) >= 160 do break
	}
	reg: core.Entity_Registry
	core.registry_init(&reg)
	defer core.registry_destroy(&reg)
	add :: proc(reg: ^core.Entity_Registry, k: core.Entity_Kind, s: string) {
		append(&reg.entities, core.Entity{kind = k, surface = strings.clone(s, reg.allocator)})
	}
	for p in people do add(&reg, .Character, p)
	for p in PLACES do add(&reg, .Location, p)
	for g in GROUPS do add(&reg, .Faction, g)

	texts := make([]string, notes, context.temp_allocator)
	total_paras := 0
	total_bytes := 0
	for ni in 0 ..< notes {
		sb := strings.builder_make(context.temp_allocator)
		fmt.sbprintf(&sb, "# Note %d\n\n", ni + 1)
		for pi in 0 ..< paras_per_note {
			if pi % 10 == 0 do fmt.sbprintf(&sb, "## Chapter %d\n\n", pi / 10 + 1)
			gen_paragraph(&r, &sb, people[:])
			strings.write_string(&sb, "\n\n")
			total_paras += 1
		}
		texts[ni] = strings.to_string(sb)
		total_bytes += len(texts[ni])
	}

	// fresh backend
	be.backend_destroy(b)
	be.backend_init(b)
	graph_release_engine(&a.graph)
	u.ready = false
	t := time.tick_now()
	for ni in 0 ..< notes {
		name := fmt.tprintf("Note %d", ni + 1)
		be.backend_put_note(b, fmt.tprintf("bench/%s.md", name), name, texts[ni])
	}
	be.backend_sync_registry(b, &reg)
	be.backend_commit(b)
	cold_apply := time.duration_milliseconds(time.tick_since(t))
	t = time.tick_now()
	be.backend_build_story(b)
	cold_story := time.duration_milliseconds(time.tick_since(t))
	t = time.tick_now()
	be.backend_build_scene(b, a.graph.space, false)
	cold_scene := time.duration_milliseconds(time.tick_since(t))
	t = time.tick_now()
	be.backend_write_archives(b, a.atlas_dir, 0)
	cold_arch := time.duration_milliseconds(time.tick_since(t))
	u.slot = 0
	u.ready = true
	atlas_rebuild_rows(a)
	mentions := b.active_mentions
	nodes := len(b.scene.nodes)
	edges := len(b.scene.edges)
	live_nodes, live_edges := b.stats.live_nodes, b.stats.live_edges
	arch_bytes := b.stats.archive_bytes

	// per-save refresh: append a paragraph to one note, publish, re-derive
	apply_s, story_s, scene_s, arch_s, total_s, dirty_s, review_s, cand_s, rv_pairs, rv_ingest, rv_tail: Bench_Series
	for i in 0 ..< 20 {
		ni := (i * 7) % notes
		sb := strings.builder_make(context.temp_allocator)
		strings.write_string(&sb, texts[ni])
		gen_paragraph(&r, &sb, people[:])
		strings.write_string(&sb, "\n\n")
		texts[ni] = strings.to_string(sb)
		name := fmt.tprintf("Note %d", ni + 1)
		be.backend_put_note(b, fmt.tprintf("bench/%s.md", name), name, texts[ni])
		tsave := time.tick_now()
		t = tsave
		be.backend_commit(b)
		append(&apply_s.v, time.duration_milliseconds(time.tick_since(t)))
		append(&dirty_s.v, f64(b.stats.dirty_parts))
		t = time.tick_now()
		be.backend_build_story(b)
		append(&story_s.v, time.duration_milliseconds(time.tick_since(t)))
		t = time.tick_now()
		be.backend_build_scene(b, a.graph.space, false)
		append(&scene_s.v, time.duration_milliseconds(time.tick_since(t)))
		t = time.tick_now()
		slot := 1 - u.slot
		if a.graph.engine_ok && a.graph.loaded_slot == slot do graph_release_engine(&a.graph)
		be.backend_write_archive(b, a.atlas_dir, slot, a.graph.space)
		u.slot = slot
		append(&arch_s.v, time.duration_milliseconds(time.tick_since(t)))
		append(&total_s.v, time.duration_milliseconds(time.tick_since(tsave)))
	}

	// the same save loop with Atlas control on screen (review list rebuilt each refresh)
	b.review.watched = true
	for i in 0 ..< 10 {
		ni := (i * 11 + 3) % notes
		sb := strings.builder_make(context.temp_allocator)
		strings.write_string(&sb, texts[ni])
		gen_paragraph(&r, &sb, people[:])
		strings.write_string(&sb, "\n\n")
		texts[ni] = strings.to_string(sb)
		name := fmt.tprintf("Note %d", ni + 1)
		be.backend_put_note(b, fmt.tprintf("bench/%s.md", name), name, texts[ni])
		be.backend_commit(b)
		be.backend_build_story(b)
		be.backend_build_scene(b, a.graph.space, false)
		append(&review_s.v, b.review.last_ms)
		append(&cand_s.v, f64(len(b.review.candidates)))
		append(&rv_pairs.v, b.review.last_pairs_ms)
		append(&rv_ingest.v, b.review.last_ingest_ms)
		append(&rv_tail.v, b.review.last_tail_ms)
	}
	b.review.watched = false

	// tag a new entity (wakes every note that mentions it), then tombstone untag (< 1 ms),
	// refresh story+scene+archive without coordinator rebuild, then measure background compaction.
	add(&reg, .Event, "second bell")
	be.backend_sync_registry(b, &reg)
	t = time.tick_now()
	be.backend_commit(b)
	tag_ms := time.duration_milliseconds(time.tick_since(t))
	be.backend_build_story(b)
	be.backend_build_scene(b, a.graph.space, false)

	last := reg.entities[len(reg.entities) - 1]
	delete(last.surface, reg.allocator)
	pop(&reg.entities)
	t = time.tick_now()
	be.backend_sync_registry(b, &reg)
	untag_tombstone_ms := time.duration_milliseconds(time.tick_since(t))
	be.backend_build_story(b)
	be.backend_build_scene(b, a.graph.space, false)
	slot := 1 - u.slot
	if a.graph.engine_ok && a.graph.loaded_slot == slot do graph_release_engine(&a.graph)
	be.backend_write_archive(b, a.atlas_dir, slot, a.graph.space)
	u.slot = slot
	untag_refresh_ms := time.duration_milliseconds(time.tick_since(t))
	untag_rebuilds := b.stats.rebuilds

	t = time.tick_now()
	be.backend_compact(b)
	untag_compact_ms := time.duration_milliseconds(time.tick_since(t))
	be.backend_build_story(b)
	be.backend_build_scene(b, a.graph.space, false)
	slot = 1 - u.slot
	graph_release_engine(&a.graph)
	be.backend_write_archives(b, a.atlas_dir, slot)
	u.slot = slot
	atlas_rebuild_rows(a)

	// Measure non-blocking async UI dispatch latency through the worker thread.
	t = time.tick_now()
	atlas_registry_changed_async(a)
	async_dispatch_ms := time.duration_milliseconds(time.tick_since(t))
	atlas_worker_wait(a)

	// search
	queries := [?]string{"lantern guild letter", "fog dusk", "Mara Vale", "river rose", "bell tower", "sealed letter Greywater", "Ashen Choir", "lamps went out", "Tallow Quay", "third time"}
	search_s: Bench_Series
	hits_total := 0
	be.backend_search(b, "warmup")
	index_ms := b.stats.index_build_ms
	for _ in 0 ..< 3 do for q in queries {
		t = time.tick_now()
		hits := be.backend_search(b, q)
		append(&search_s.v, time.duration_milliseconds(time.tick_since(t)))
		hits_total += len(hits)
	}

	// GPU: every space, an orbit of frames through the frozen engine in this window
	u.dock = .Full
	u.tab = .Graph
	a.drawer_open = false
	invalidate(a)
	win.UpdateWindow(a.hwnd)
	p := &a.graph
	p.gpu_timer_collect = true
	defer {p.gpu_timer_collect = false}
	Space_Result :: struct {
		load_ms, p50, p99, pick_p50:       f64,
		gpu_c_p50, gpu_c_p99:              f64,
		gpu_r_p50, gpu_r_p99:              f64,
		gpu_f_p50, gpu_f_p99:              f64,
		frames, settle, ordered_frames:    int,
		ok:                                bool,
	}
	spaces: [sc.Space]Space_Result
	gpu_samples: [gr.GPU_TIMER_MAX_FRAMES]gr.Gpu_Frame_Times
	for sp in sc.Space {
		p.space = sp
		p.map_mode = false
		graph_release_engine(p)
		graph_render(a) // loads the engine for this space
		res := &spaces[sp]
		res.ok = p.engine_ok
		res.load_ms = p.load_ms
		if !p.engine_ok do continue
		settle := 0
		for p.pending > 0 && settle < 600 {
			graph_render(a)
			settle += 1
		}
		res.settle = settle
		if p.gpu_timer_ok do p.gpu_timer.frames = 0
		fr, g_c, g_r, g_f: Bench_Series
		for f in 0 ..< 120 {
			p.yaw += 0.02
			if f == 5 && p.gpu_timer_ok do p.gpu_timer.frames = 0
			tf := time.tick_now()
			graph_render(a)
			if f >= 5 do append(&fr.v, time.duration_milliseconds(time.tick_since(tf)))
		}
		if p.gpu_timer_ok && p.gpu_timer.frames > 0 {
			cnt, gok := graph_read_gpu_times(p, gpu_samples[:])
			if gok {
				for s in gpu_samples[:cnt] {
					if !s.ordered do continue
					append(&g_c.v, s.compute_ms)
					append(&g_r.v, s.render_ms)
					append(&g_f.v, s.frame_ms)
				}
				res.ordered_frames = len(g_f.v)
				res.gpu_c_p50 = pct(g_c.v[:], 0.5)
				res.gpu_c_p99 = pct(g_c.v[:], 0.99)
				res.gpu_r_p50 = pct(g_r.v[:], 0.5)
				res.gpu_r_p99 = pct(g_r.v[:], 0.99)
				res.gpu_f_p50 = pct(g_f.v[:], 0.5)
				res.gpu_f_p99 = pct(g_f.v[:], 0.99)
			}
		}
		res.frames = len(fr.v)
		res.p50 = pct(fr.v[:], 0.5)
		res.p99 = pct(fr.v[:], 0.99)
		pk: Bench_Series
		for k in 0 ..< 40 {
			mx := i32(int(p.px_w) * (k % 8 + 1) / 9)
			my := i32(int(p.px_h) * (k / 8 + 1) / 6)
			tp := time.tick_now()
			_ = graph_pick(a, mx, my)
			append(&pk.v, time.duration_milliseconds(time.tick_since(tp)))
		}
		res.pick_p50 = pct(pk.v[:], 0.5)
	}

	sb := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&sb, "{{\n  \"notes\": %d,\n  \"paragraphs\": %d,\n  \"source_bytes\": %d,\n  \"entities\": %d,\n  \"mentions\": %d,\n", notes, total_paras, total_bytes, len(reg.entities), mentions)
	fmt.sbprintf(&sb, "  \"pharos_live_nodes\": %d,\n  \"pharos_live_edges\": %d,\n  \"scene_nodes\": %d,\n  \"scene_edges\": %d,\n", live_nodes, live_edges, nodes, edges)
	fmt.sbprintf(&sb, "  \"cold_ms\": {{\"apply\": %.3f, \"story\": %.3f, \"scene_active\": %.3f, \"archives_6\": %.3f}},\n", cold_apply, cold_story, cold_scene, cold_arch)
	fmt.sbprintf(&sb, "  \"archive_bytes\": [%d, %d, %d, %d, %d, %d],\n", arch_bytes[.Hybrid], arch_bytes[.Torus], arch_bytes[.Hopf], arch_bytes[.Caps], arch_bytes[.Transit], arch_bytes[.Siegel])
	fmt.sbprintf(&sb, "  \"save_refresh_ms\": {{\"apply_p50\": %.3f, \"apply_p99\": %.3f, \"dirty_parts_p50\": %.0f, \"story_p50\": %.3f, \"scene_p50\": %.3f, \"archive_current_space_p50\": %.3f, \"total_p50\": %.3f, \"total_p99\": %.3f}},\n",
		pct(apply_s.v[:], 0.5), pct(apply_s.v[:], 0.99), pct(dirty_s.v[:], 0.5), pct(story_s.v[:], 0.5), pct(scene_s.v[:], 0.5), pct(arch_s.v[:], 0.5), pct(total_s.v[:], 0.5), pct(total_s.v[:], 0.99))
	fmt.sbprintf(&sb, "  \"review_watched_save\": {{\"candidates_p50\": %.0f, \"refresh_p50\": %.3f, \"refresh_p99\": %.3f, \"pairs_p50\": %.3f, \"ingest_p50\": %.3f, \"fold_sort_p50\": %.3f}},\n", pct(cand_s.v[:], 0.5), pct(review_s.v[:], 0.5), pct(review_s.v[:], 0.99), pct(rv_pairs.v[:], 0.5), pct(rv_ingest.v[:], 0.5), pct(rv_tail.v[:], 0.5))
	fmt.sbprintf(&sb, "  \"tag_apply_ms\": %.3f,\n  \"untag_tombstone_ms\": %.4f,\n  \"untag_refresh_ms\": %.3f,\n  \"untag_rebuilds\": %d,\n  \"untag_compact_ms\": %.3f,\n  \"async_dispatch_ms\": %.4f,\n",
		tag_ms, untag_tombstone_ms, untag_refresh_ms, untag_rebuilds, untag_compact_ms, async_dispatch_ms)
	fmt.sbprintf(&sb, "  \"search\": {{\"index_build_ms\": %.3f, \"p50_ms\": %.3f, \"p99_ms\": %.3f, \"queries\": %d, \"hits\": %d}},\n", index_ms, pct(search_s.v[:], 0.5), pct(search_s.v[:], 0.99), len(search_s.v), hits_total)
	adapter := string(p.adapter_name[:p.adapter_len])
	fmt.sbprintf(&sb, "  \"gpu\": {{\"adapter\": %q, \"backend\": %q, \"present\": \"%v\", \"timestamps_ok\": %v, \"canvas_px\": [%d, %d], \"spaces\": {{\n", adapter, p.backend_name, p.present, p.gpu_timer_ok, p.px_w, p.px_h)
	first := true
	for sp in sc.Space {
		s := spaces[sp]
		if !first do strings.write_string(&sb, ",\n")
		first = false
		fmt.sbprintf(&sb, "    %q: {{\"ok\": %v, \"engine_load_ms\": %.3f, \"settle_frames\": %d, \"frame_p50_ms\": %.3f, \"frame_p99_ms\": %.3f, \"gpu_compute_p50_ms\": %.4f, \"gpu_compute_p99_ms\": %.4f, \"gpu_render_p50_ms\": %.4f, \"gpu_render_p99_ms\": %.4f, \"gpu_frame_p50_ms\": %.4f, \"gpu_frame_p99_ms\": %.4f, \"ordered_frames\": %d, \"frames\": %d, \"pick_p50_ms\": %.4f}}",
			sc.SPACE_NAMES[sp], s.ok, s.load_ms, s.settle, s.p50, s.p99, s.gpu_c_p50, s.gpu_c_p99, s.gpu_r_p50, s.gpu_r_p99, s.gpu_f_p50, s.gpu_f_p99, s.ordered_frames, s.frames, s.pick_p50)
	}
	errs := p.telemetry.validation + p.telemetry.out_of_memory + p.telemetry.internal + p.telemetry.device_lost
	fmt.sbprintf(&sb, "\n  }}, \"gpu_errors\": %d}}\n}}\n", errs)
	_ = math.PI
	data := transmute([]u8)strings.to_string(sb)
	f, err := os.open(out_path, {.Write, .Create, .Trunc})
	if err != nil do return false
	os.write(f, data)
	os.close(f)
	for s in spaces do if !s.ok do return false
	return errs == 0
}

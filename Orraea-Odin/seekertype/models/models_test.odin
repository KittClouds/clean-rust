package seeker_models

// Live-model tests: they load the real crystals (CUDA, or the CPU path without it) and skip
// with a log line when the crystals are not on this machine.

import ba "../../bionic-audio/src"
import core "../core"
import "core:fmt"
import "core:log"
import "core:os"
import "core:strings"
import "core:testing"
import "core:time"

@(private = "file")
have_crystals :: proc() -> bool {
	return os.exists(DEFAULT_NER_CRYSTAL) && os.exists(DEFAULT_JINA_CRYSTAL)
}

NOTE_A :: `# The Lantern Road

Mara reached Vellmoor at dusk, carrying a sealed letter for the Lantern Guild.

The gatekeeper, an old man named Tobin Rusk, did not ask her name.`

NOTE_B :: `# Kestrel Ford

Kestrel Ford lies a day upriver. Its archive burned in the winter of the long frost.`

NOTE_C :: `# Recipes

Bread wants flour, water, salt and a long slow rise in a warm kitchen.`

@(test)
test_models_ner_embed_memory :: proc(t: ^testing.T) {
	if !have_crystals() {
		log.info("crystals not present: live-model test skipped")
		return
	}
	m: Models
	defer models_destroy(&m)
	testing.expect(t, models_warm(&m), m.error)
	if m.state != .Ready do return

	// NER finds the named people and places
	found := make([dynamic]Found, 0, 16)
	defer {
		for f in found do delete(f.surface)
		delete(found)
	}
	note_a := NOTE_A
	_, ok := models_ner(&m, note_a, &found)
	testing.expect(t, ok)
	names := map[string]bool{}
	defer delete(names)
	for f in found {
		names[f.surface] = true
		testing.expect(t, note_a[f.start:f.end] == f.surface, "mention bytes must match the note")
	}
	testing.expect(t, names["Mara"] && names["Vellmoor"] && names["Tobin Rusk"], fmt.tprintf("found %v", names))

	// memory: sync, recall in both scopes, delta resync, withdrawal
	dir := fmt.tprintf(`C:\seekertype-target\test-memory-%d`, time.to_unix_nanoseconds(time.now()))
	_ = os.make_directory_all(dir)
	defer os.remove_all(dir)
	mem: Memory
	testing.expect(t, memory_open(&mem, dir, &m), mem.stats.error)
	defer memory_close(&mem)
	testing.expect(t, mem.stats.numerical)
	notes := []Memory_Note{{"a.md", "The Lantern Road", NOTE_A}, {"b.md", "Kestrel Ford", NOTE_B}, {"c.md", "Recipes", NOTE_C}}
	testing.expect(t, memory_sync(&mem, notes, true), mem.stats.error)
	testing.expect_value(t, mem.stats.published, 3)
	testing.expect_value(t, mem.stats.records, 3)

	items := make([dynamic]Memory_Item, 0, 24)
	defer {
		memory_items_clear(&items)
		delete(items)
	}
	testing.expect(t, memory_recall(&mem, "archive burned", "", &items), mem.stats.error)
	testing.expect(t, len(items) > 0 && items[0].rel == "b.md", fmt.tprintf("workspace recall top: %v", items[:]))
	if len(items) > 0 && items[0].end > items[0].start {
		testing.expect(t, int(items[0].end) <= len(NOTE_B), "spans index the note bytes")
	}
	memory_items_clear(&items)
	testing.expect(t, memory_recall(&mem, "archive burned", "a.md", &items))
	for it in items do testing.expect_value(t, it.rel, "a.md")

	// semantic only: no shared words with the gatekeeper sentence
	memory_items_clear(&items)
	testing.expect(t, memory_recall(&mem, "who guards the entrance", "", &items))
	saw_num := false
	for it in items do if it.numerical do saw_num = true
	testing.expect(t, saw_num, "the numerical organ contributes")

	// unchanged notes publish nothing; a changed note publishes one revision and syncs deltas
	testing.expect(t, memory_sync(&mem, notes, true))
	testing.expect_value(t, mem.stats.published, 0)
	notes2 := []Memory_Note{{"a.md", "The Lantern Road", NOTE_A}, {"b.md", "Kestrel Ford", NOTE_B + "\n\nA ferry crosses at the old salt bridge."}}
	testing.expect(t, memory_sync(&mem, notes2, true), mem.stats.error)
	testing.expect_value(t, mem.stats.published, 1)
	testing.expect_value(t, mem.stats.withdrawn, 1)
	testing.expect_value(t, mem.stats.records, 2)
	memory_items_clear(&items)
	testing.expect(t, memory_recall(&mem, "bread flour salt", "", &items))
	for it in items do testing.expect(t, it.rel != "c.md", "a withdrawn note never recalls")
	memory_items_clear(&items)
	testing.expect(t, memory_recall(&mem, "ferry crossing", "", &items))
	testing.expect(t, len(items) > 0 && items[0].rel == "b.md", "the delta revision is recalled")

	// many saves: memory starts again from the current notes, with their vectors, now and in a new session
	mem.settle = 0
	for k in 0 ..< 75 {
		notes2[1].text = fmt.tprintf("%s\n\nA ferry crosses at the old salt bridge. Save %d.", NOTE_B, k)
		testing.expect(t, memory_sync(&mem, notes2[1:], false), mem.stats.error)
	}
	testing.expect_value(t, mem.stats.renewed, 1)
	memory_items_clear(&items)
	testing.expect(t, memory_recall(&mem, "who guards the entrance", "", &items))
	saw_num = false
	for it in items do if it.numerical do saw_num = true
	testing.expect(t, saw_num, "the numerical organ still contributes")
	memory_close(&mem)
	testing.expect(t, memory_open(&mem, dir, &m), mem.stats.error)
	testing.expect(t, memory_sync(&mem, notes2, true), mem.stats.error)
	memory_items_clear(&items)
	testing.expect(t, memory_recall(&mem, "who guards the entrance", "", &items))
	saw_num = false
	for it in items do if it.numerical do saw_num = true
	testing.expect(t, saw_num, "the numerical organ still contributes")
}

@(test)
test_nli_relation_judge :: proc(t: ^testing.T) {
	found := false
	for p in NLI_CRYSTAL_PATHS do if os.exists(p) do found = true
	if !found {
		log.info("NLI crystal not present: live NLI test skipped")
		return
	}
	n: Nli
	defer nli_close(&n)
	testing.expect(t, nli_open(&n), n.error)
	if !n.ok do return

	v, ok := nli_judge(&n, "Mara joined the Lantern Guild last spring and now trims its lamps every night.", "Lantern Guild", .Group, "Mara", .Person)
	testing.expect(t, ok)
	testing.expect(t, v.edge == "member_of" || v.edge == "works_for", fmt.tprintf("edge %s", v.edge))
	testing.expect(t, !v.a_is_head, "Mara is the head: the guild is the pair's first entity")
	testing.expect(t, v.call == .Supported, fmt.tprintf("call %v ent %.3f", v.call, v.entailment))

	v, ok = nli_judge(&n, "The old ferry house stands on the east bank of Kestrel Ford.", "Kestrel Ford", .Place, "ferry house", .Other)
	testing.expect(t, ok)
	testing.expect_value(t, v.edge, "located_in")
	testing.expect(t, !v.a_is_head, "the place is the tail")

	v, ok = nli_judge(&n, "Oren Vale and Ysolde Marr have not spoken since the fire, and each blames the other for it.", "Oren Vale", .Person, "Ysolde Marr", .Person)
	testing.expect(t, ok)
	testing.expect(t, v.edge != "allied_with" || v.call != .Supported, fmt.tprintf("estranged pair judged %s %v", v.edge, v.call))
	log.infof("estranged pair: %s %v ent %.3f con %.3f over %d hypotheses", v.edge, v.call, v.entailment, v.contradiction, v.hypotheses)
}

@(private = "file")
Voice_Capture :: struct {
	samples: int,
	chunks:  int,
	peak:    i16,
}

@(test)
test_voice_and_nli_share_vulkan :: proc(t: ^testing.T) {
	nli_found := false
	for p in NLI_CRYSTAL_PATHS do if os.exists(p) do nli_found = true
	if !nli_found || !os.exists(BREEZE_GGUF) || !os.exists(READER_VOICE) {
		log.info("Breeze 2 or NLI files not present: live voice test skipped")
		return
	}
	n: Nli
	defer nli_close(&n)
	testing.expect(t, nli_open(&n), n.error)
	v: Voice
	defer voice_close(&v)
	testing.expect(t, voice_open(&v), v.error)
	if !n.ok || !v.ok do return
	log.infof("NLI and voice devices share entry points: %v", vk_devices_share_entry_points(n.ctx.device, v.ctx.device))

	cap: Voice_Capture
	frames, ok := voice_speak(&v, "The lamps along the bridge were lit one by one.", 0, proc(ud: rawptr, pcm: []i16, f: []f32, codes: []i32, n_frames: int) {
		c := (^Voice_Capture)(ud)
		c.samples += len(pcm)
		c.chunks += 1
		for s in pcm do c.peak = max(c.peak, abs(s))
	}, &cap)
	testing.expect(t, ok)
	testing.expect(t, frames > 10 && cap.samples == frames * 1920, fmt.tprintf("frames %d samples %d", frames, cap.samples))
	testing.expect(t, cap.peak > 1000, "audible output")
	log.infof("voice %s on %s: %d frames, %.2f s, %d chunks, load %.0f ms", v.voice_id, v.device, frames, f64(cap.samples) / VOICE_RATE, cap.chunks, v.load_ms)

	// every enrolled Breeze voice opens and passes its check; one clone and one design speak
	lib: [dynamic]Voice_Entry
	defer voice_library_destroy(&lib)
	voice_library_read(VOICE_LIBRARY, &lib)
	counts: [Voice_Kind]int
	spoke: [Voice_Kind]bool
	for &e in lib {
		counts[e.kind] += 1
		if e.kind == .Reference {
			asset, aerr := ba.voice_open_file(e.spec.asset, e.spec.hash, true)
			testing.expect(t, aerr == .None, e.name)
			ba.voice_asset_destroy(&asset)
		}
		if !voice_usable(e) || spoke[e.kind] || e.spec.asset == READER_VOICE do continue
		spoke[e.kind] = true
		cap = {}
		frames, ok = voice_speak(&v, "The road was quiet.", 0, proc(ud: rawptr, pcm: []i16, f: []f32, codes: []i32, n_frames: int) {
			c := (^Voice_Capture)(ud)
			c.samples += len(pcm)
			for s in pcm do c.peak = max(c.peak, abs(s))
		}, &cap, &e.spec)
		testing.expect(t, ok && frames > 5 && cap.peak > 1000, fmt.tprintf("%v %s: %d frames, peak %d", e.kind, e.name, frames, cap.peak))
	}
	log.infof("voice library: %v", counts)
	testing.expect(t, spoke[.Reference] && spoke[.Design])

	// NLI still answers after the second device loaded its entry points
	vd, vok := nli_judge(&n, "Mara joined the Lantern Guild last spring.", "Mara", .Person, "Lantern Guild", .Group)
	testing.expect(t, vok && vd.call == .Supported && vd.a_is_head, fmt.tprintf("after voice: %s %v %.3f", vd.edge, vd.call, vd.entailment))
}

@(test)
test_sem_rename_retain :: proc(t: ^testing.T) {
	ix: Sem_Index
	sem_init(&ix)
	defer sem_destroy(&ix)
	put :: proc(ix: ^Sem_Index, rel: string, paras: int) {
		n := new(Sem_Note)
		n.text = strings.clone("x")
		n.paras = make([][2]u32, paras)
		n.hashes = make([]u64, paras)
		n.vecs = make([]f32, paras)
		ix.notes[strings.clone(rel)] = n
		ix.paragraphs += paras
	}
	put(&ix, "a.md", 2)
	put(&ix, "World/b.md", 3)
	put(&ix, "c.md", 1)
	va := ix.notes["a.md"]
	sem_rename(&ix, "a.md", "Drafts/a.md")
	testing.expect(t, !("a.md" in ix.notes))
	testing.expect(t, ix.notes["Drafts/a.md"] == va) // same vectors, nothing re-embedded
	testing.expect_value(t, ix.paragraphs, 6)
	sem_remove(&ix, "c.md")
	testing.expect_value(t, ix.paragraphs, 5)
	keep := make(map[string]bool)
	defer delete(keep)
	keep["Drafts/a.md"] = true
	testing.expect_value(t, sem_retain(&ix, keep), 1)
	testing.expect_value(t, len(ix.notes), 1)
	testing.expect_value(t, ix.paragraphs, 2)
}

@(test)
test_kammi_model_edits_a_page :: proc(t: ^testing.T) {
	if !llama_installed() {
		log.info("local model not present: skipped")
		return
	}
	l: Llama
	stop := false
	testing.expect(t, llama_open(&l, &stop))
	defer llama_close(&l)
	out := strings.builder_make()
	defer strings.builder_destroy(&out)
	take :: proc(ud: rawptr, text: string) -> bool {
		strings.write_string((^strings.Builder)(ud), text)
		return true
	}
	ed: core.Editor
	core.editor_init(&ed)
	defer core.editor_destroy(&ed)
	core.editor_load(&ed, NOTE_A + "\n\nTODO fix this line")
	page := core.page_context(&ed, "Road")
	prompt := fmt.tprintf("<|im_start|>system\n%s%s<|im_end|>\n<|im_start|>user\n%s\n\nDelete the TODO line.<|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n", core.KAMMI_ROLE, core.KAMMI_TOOLS, page)
	st, ok := llama_complete(&l, prompt, 200, &stop, take, &out)
	testing.expect(t, ok)
	log.infof("loaded %.1f s; read %d tokens in %.0f ms, wrote %d in %.0f ms", l.load_ms / 1000, st.prompt, st.prompt_ms, st.written, st.written_ms)
	_, calls := core.kammi_parse(strings.to_string(out))
	testing.expectf(t, len(calls) == 1 && calls[0].done && calls[0].name == "delete", "%s", strings.to_string(out))
	if len(calls) == 1 {
		core.page_turn_begin(&ed, LLAMA_MODEL_NAME)
		_, _, ran := core.kammi_call_run(&ed, &calls[0])
		testing.expect(t, ran)
		core.editor_agent_settle(&ed, true)
		testing.expect_value(t, core.editor_markdown(&ed, context.temp_allocator), NOTE_A + "\n")
	}
	// the same prompt again is mostly remembered
	strings.builder_reset(&out)
	st, ok = llama_complete(&l, prompt, 200, &stop, take, &out)
	testing.expect(t, ok && st.prompt < 64)
	// a request can be stopped
	stop = true
	_, ok = llama_complete(&l, prompt, 200, &stop, take, &out)
	testing.expect(t, !ok)
}

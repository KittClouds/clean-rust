package seeker_backend

import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"
import core "../core"
import sc "../scene"
import gr "../../graph-render-v2/src"

NOTE_A :: `# The Lantern Road

Chapter One: Arrival

Mara reached Vellmoor at dusk, carrying the sealed letter for the Lantern Guild.

The gatekeeper did not ask her name. Mara did not offer it.

Chapter Two: The Hall

Inside the hall, the Lantern Guild kept its ledgers by candlelight. Oren read the letter twice.
`

NOTE_B :: `# Notes on Vellmoor

Vellmoor sits where the river bends. Oren grew up there before the Guild took him in.
`

@(private = "file")
tag :: proc(reg: ^core.Entity_Registry, kind: core.Entity_Kind, surface: string) {
	append(&reg.entities, core.Entity{kind = kind, surface = strings.clone(surface, reg.allocator)})
	reg.generation += 1
}

@(private = "file")
count_mentions :: proc(b: ^Backend, surface: string) -> int {
	for e in b.entities do if e.surface == surface do return int(e.mentions)
	return -1
}

@(test)
test_backend_story_scene_and_search :: proc(t: ^testing.T) {
	b: Backend
	backend_init(&b)
	defer backend_destroy(&b)
	reg: core.Entity_Registry
	core.registry_init(&reg)
	defer core.registry_destroy(&reg)
	tag(&reg, .Character, "Mara")
	tag(&reg, .Location, "Vellmoor")
	tag(&reg, .Faction, "Lantern Guild")

	backend_put_note(&b, "Lantern Road.md", "Lantern Road", NOTE_A)
	backend_put_note(&b, "Vellmoor.md", "Vellmoor", NOTE_B)
	backend_sync_registry(&b, &reg)
	testing.expect(t, backend_commit(&b))
	testing.expect(t, backend_build_story(&b))
	testing.expect_value(t, count_mentions(&b, "Mara"), 2)
	testing.expect_value(t, count_mentions(&b, "Vellmoor"), 3)
	testing.expect_value(t, count_mentions(&b, "Lantern Guild"), 2)
	testing.expect(t, len(b.chapters) >= 2)
	// every mention resolves to a paragraph whose byte range contains it
	for m in b.mentions {
		testing.expect(t, m.para >= 0)
		if m.para >= 0 {
			p := b.paras[m.para]
			testing.expect(t, p.part == m.part && p.start <= m.start && m.end <= p.end)
		}
	}

	// a later tag wakes documents that already mention it
	tag(&reg, .Character, "Oren")
	backend_sync_registry(&b, &reg)
	testing.expect(t, backend_commit(&b))
	testing.expect(t, backend_build_story(&b))
	testing.expect_value(t, count_mentions(&b, "Oren"), 2)

	// an unchanged note is a no-op; an edit adds a revision
	revs := b.stats.revisions
	backend_put_note(&b, "Vellmoor.md", "Vellmoor", NOTE_B)
	testing.expect(t, !backend_pending(&b))
	backend_put_note(&b, "Vellmoor.md", "Vellmoor", NOTE_B + "\nMara wrote to Oren from Vellmoor.\n")
	testing.expect(t, backend_commit(&b))
	testing.expect(t, backend_build_story(&b))
	testing.expect_value(t, b.stats.revisions, revs + 1)
	testing.expect_value(t, count_mentions(&b, "Mara"), 3)
	testing.expect_value(t, count_mentions(&b, "Vellmoor"), 4)

	// untagging flips a tombstone bit immediately (0 rebuilds); re-tagging restores; compaction drops it permanently
	for e, i in reg.entities {
		if e.surface == "Lantern Guild" {
			delete(e.surface, reg.allocator)
			delete(e.label, reg.allocator)
			ordered_remove(&reg.entities, i)
			break
		}
	}
	guild_slot := -1
	for e, i in b.entities do if e.surface == "Lantern Guild" do guild_slot = i
	testing.expect(t, guild_slot >= 0)
	backend_sync_registry(&b, &reg)
	testing.expect(t, !backend_pending(&b))
	testing.expect(t, backend_needs_refresh(&b))
	testing.expect(t, backend_build_story(&b))
	testing.expect_value(t, b.stats.rebuilds, u64(0))
	testing.expect_value(t, b.retired_count, 1)
	testing.expect_value(t, backend_active_entities(&b), 3)
	testing.expect(t, entity_is_retired(&b, guild_slot))
	testing.expect_value(t, count_mentions(&b, "Lantern Guild"), 0)
	testing.expect_value(t, count_mentions(&b, "Mara"), 3)
	ev_ret := make([dynamic]Evidence_Line, 0, 8, context.temp_allocator)
	backend_entity_evidence(&b, guild_slot, &ev_ret)
	testing.expect_value(t, len(ev_ret), 0)
	testing.expect(t, backend_build_scene(&b, .Hybrid, true))
	want_tomb := len(b.notes) + len(b.chapters) + len(b.paras) + backend_active_entities(&b)
	testing.expect_value(t, len(b.scene.nodes), want_tomb)

	// re-tagging the retired entity clears its tombstone bit with zero rebuilds
	tag(&reg, .Faction, "Lantern Guild")
	backend_sync_registry(&b, &reg)
	testing.expect(t, !backend_pending(&b))
	testing.expect(t, backend_build_story(&b))
	testing.expect_value(t, b.stats.rebuilds, u64(0))
	testing.expect_value(t, b.retired_count, 0)
	testing.expect_value(t, count_mentions(&b, "Lantern Guild"), 2)

	// untag again, then explicitly compact -> coordinator rebuild removes it permanently
	for e, i in reg.entities {
		if e.surface == "Lantern Guild" {
			delete(e.surface, reg.allocator)
			delete(e.label, reg.allocator)
			ordered_remove(&reg.entities, i)
			break
		}
	}
	backend_sync_registry(&b, &reg)
	testing.expect(t, backend_compact(&b))
	testing.expect(t, backend_build_story(&b))
	testing.expect_value(t, b.stats.rebuilds, u64(1))
	testing.expect_value(t, b.stats.compacts, u64(1))
	testing.expect_value(t, b.retired_count, 0)
	testing.expect_value(t, count_mentions(&b, "Lantern Guild"), -1)
	testing.expect_value(t, count_mentions(&b, "Mara"), 3)

	// scene: one node per document, chapter, paragraph and entity; archives open in the renderer
	testing.expect(t, backend_build_scene(&b, .Hybrid, true))
	want := len(b.notes) + len(b.chapters) + len(b.paras) + len(b.entities)
	testing.expect_value(t, len(b.scene.nodes), want)
	tmp, _ := os.lookup_env("TEMP", context.temp_allocator)
	dir := strings.concatenate({tmp, "\\seekertype-backend-test"}, context.temp_allocator)
	_ = os.make_directory_all(dir)
	testing.expect(t, backend_write_archives(&b, dir))
	for sp in sc.Space {
		path := archive_path(dir, sp, 0)
		arch, err := gr.archive_open(path)
		testing.expectf(t, err == .None, "%v: %v", sp, err)
		if err == .None {
			testing.expect_value(t, arch.header.node_count, u64(want))
			gr.archive_close(&arch)
		}
		_ = os.remove(path)
	}

	// search: Ring 2 lexical over the same source table, refined to a paragraph
	hits := backend_search(&b, "ledgers candlelight")
	testing.expect(t, len(hits) >= 1)
	if len(hits) >= 1 {
		testing.expect_value(t, b.notes[hits[0].note].rel, "Lantern Road.md")
		testing.expect(t, hits[0].paragraph)
		testing.expect(t, strings.contains(hits[0].excerpt, "ledgers"))
	}
	testing.expect_value(t, len(backend_search(&b, "   ")), 0)

	ev := make([dynamic]Evidence_Line, 0, 8, context.temp_allocator)
	for e, i in b.entities {
		if e.surface != "Mara" do continue
		backend_entity_evidence(&b, i, &ev)
		testing.expect_value(t, len(ev), 3)
		for l in ev do testing.expect_value(t, l.hit, "Mara")
	}
}

@(test)
test_incremental_story_scene_matches_fresh_rebuild :: proc(t: ^testing.T) {
	inc: Backend
	backend_init(&inc)
	defer backend_destroy(&inc)
	reg: core.Entity_Registry
	core.registry_init(&reg)
	defer core.registry_destroy(&reg)

	tag(&reg, .Character, "Mara")
	tag(&reg, .Location, "Vellmoor")
	tag(&reg, .Faction, "Lantern Guild")
	tag(&reg, .Character, "Oren")

	texts := [3]string{
		NOTE_A,
		NOTE_B,
		"# Harbor\n\nChapter One: Tide\n\nMara met Oren near Vellmoor. The Lantern Guild watched Mara leave.\n",
	}
	rels := [3]string{"a.md", "b.md", "c.md"}
	titles := [3]string{"A", "B", "C"}
	for i in 0 ..< 2 do backend_put_note(&inc, rels[i], titles[i], texts[i])
	backend_sync_registry(&inc, &reg)
	testing.expect(t, backend_commit(&inc))
	testing.expect(t, backend_build_story(&inc))
	testing.expect(t, backend_build_scene(&inc, .Hybrid, false))

	// 1. Edit middle note (note 1) — triggers splice path
	texts[1] = NOTE_B + "\nMara met Mara and Oren at Vellmoor with the Lantern Guild.\n"
	backend_put_note(&inc, rels[1], titles[1], texts[1])
	testing.expect(t, backend_commit(&inc))
	testing.expect(t, backend_build_story(&inc))
	testing.expect(t, backend_build_scene(&inc, .Torus, false))

	// 2. Append brand-new note 2 — triggers new-note flatten path
	backend_put_note(&inc, rels[2], titles[2], texts[2])
	testing.expect(t, backend_commit(&inc))
	testing.expect(t, backend_build_story(&inc))

	// 3. Edit note 0 (chapter & paragraph counts shift)
	texts[0] = NOTE_A + "\nChapter Three: Return\n\nOren wrote to Mara from Vellmoor.\n"
	backend_put_note(&inc, rels[0], titles[0], texts[0])
	testing.expect(t, backend_commit(&inc))
	testing.expect(t, backend_build_story(&inc))

	// 4. Tombstone untag Oren without compaction and compile all 6 spaces
	for e, i in reg.entities {
		if e.surface == "Oren" {
			delete(e.surface, reg.allocator)
			delete(e.label, reg.allocator)
			ordered_remove(&reg.entities, i)
			break
		}
	}
	backend_sync_registry(&inc, &reg)
	testing.expect(t, backend_build_story(&inc))
	testing.expect(t, backend_build_scene(&inc, .Hybrid, true))

	// Fresh oracle backend built from scratch on the exact same final notes & registry
	fresh: Backend
	backend_init(&fresh)
	defer backend_destroy(&fresh)
	for i in 0 ..< 3 do backend_put_note(&fresh, rels[i], titles[i], texts[i])
	backend_sync_registry(&fresh, &reg)
	testing.expect(t, backend_commit(&fresh))
	testing.expect(t, backend_build_story(&fresh))
	testing.expect(t, backend_build_scene(&fresh, .Hybrid, true))

	testing.expect_value(t, len(inc.chapters), len(fresh.chapters))
	testing.expect_value(t, len(inc.paras), len(fresh.paras))
	testing.expect_value(t, backend_active_entities(&inc), len(fresh.entities))
	testing.expect_value(t, inc.active_mentions, fresh.active_mentions)
	testing.expect_value(t, inc.active_unique_mentions, fresh.active_unique_mentions)
	testing.expect_value(t, len(inc.scene.nodes), len(fresh.scene.nodes))
	testing.expect_value(t, len(inc.scene.edges), len(fresh.scene.edges))
	for fe in fresh.entities {
		testing.expect_value(t, count_mentions(&inc, fe.surface), int(fe.mentions))
	}
	for ch, i in fresh.chapters {
		testing.expect_value(t, inc.chapters[i].title, ch.title)
		testing.expect_value(t, inc.chapters[i].paras, ch.paras)
	}
	for p, i in fresh.paras {
		testing.expect_value(t, inc.paras[i].chapter, p.chapter)
		testing.expect_value(t, inc.paras[i].start, p.start)
		testing.expect_value(t, inc.paras[i].end, p.end)
	}
	// Check edge weights (including exact co-occurrence parity) keyed by (src_id, dst_id, family)
	edge_map :: proc(s: ^sc.Scene) -> map[string]f32 {
		m := make(map[string]f32, len(s.edges), context.temp_allocator)
		for e in s.edges {
			k := strings.clone(strings.concatenate({sc.scene_label(s, int(e.src)), "|", sc.scene_label(s, int(e.dst))}, context.temp_allocator), context.temp_allocator)
			m[k] += e.weight + f32(u8(e.family)) * 1000
		}
		return m
	}
	em_inc := edge_map(&inc.scene)
	em_fr := edge_map(&fresh.scene)
	testing.expect_value(t, len(em_inc), len(em_fr))
	for k, v in em_fr {
		testing.expect_value(t, em_inc[k], v)
	}
}

@(test)
test_untitled_chapter_label_is_one_clean_line :: proc(t: ^testing.T) {
	buf: [64]u8
	src := "# Factions\n\n## The Lantern Guild\nThe Lantern Guild keeps the road lit.\n"
	got := untitled_chapter_label(transmute([]u8)src, 0, u32(len(src)), buf[:])
	testing.expectf(t, got == "The Lantern Guild", "got %q", got)
	long := "A very long opening sentence that keeps going well past any reasonable label width for a node.\n"
	got = untitled_chapter_label(transmute([]u8)long, 0, u32(len(long)), buf[:])
	testing.expectf(t, len(got) <= 64 && strings.has_suffix(got, "…") && !strings.contains(got, "\n"), "got %q", got)
	empty := "\n\n"
	got = untitled_chapter_label(transmute([]u8)empty, 0, u32(len(empty)), buf[:])
	testing.expect(t, got == "Opening")
}

// A deleted note leaves the graph and the search; the text of replaced revisions is let go of when idle.
@(test)
test_deleted_notes_and_replaced_text_go :: proc(t: ^testing.T) {
	b: Backend
	backend_init(&b)
	defer backend_destroy(&b)
	refresh :: proc(b: ^Backend) {
		backend_commit(b)
		backend_build_story(b)
		backend_build_scene(b)
		free_all(context.temp_allocator)
	}
	shown :: proc(b: ^Backend) -> (n: int) {
		for nd in b.scene.nodes do if nd.kind == .Document do n += 1
		return
	}
	backend_put_note(&b, "a.md", "A", NOTE_A)
	backend_put_note(&b, "b.md", "B", NOTE_B)
	refresh(&b)
	testing.expect_value(t, shown(&b), 2)
	testing.expect(t, !backend_search_ready(&b))
	backend_search_prepare(&b)
	testing.expect(t, backend_search_ready(&b))
	testing.expect_value(t, len(backend_search(&b, "river")), 1)
	backend_retire_note(&b, "b.md")
	refresh(&b)
	testing.expect_value(t, shown(&b), 1)
	testing.expect_value(t, b.census.structure_nodes[.Documents], 1)
	testing.expect_value(t, len(backend_search(&b, "river")), 0)
	backend_put_note(&b, "b.md", "B", NOTE_B) // restored
	refresh(&b)
	testing.expect_value(t, shown(&b), 2)

	big := strings.repeat("A line that makes this note long enough to matter.\n", 40_000)
	defer delete(big)
	for k in 0 ..< 12 {
		text := fmt.aprintf("version%dhere\n\n%s", k, big)
		backend_put_note(&b, "a.md", "A", text)
		delete(text)
		backend_commit(&b)
	}
	testing.expect(t, backend_should_compact(&b))
	testing.expect(t, backend_compact(&b))
	testing.expect(t, !backend_should_compact(&b))
	testing.expect(t, len(b.coord.sources.blob_arena) < 3 << 20)
	refresh(&b)
	testing.expect_value(t, shown(&b), 2)
	testing.expect_value(t, len(backend_search(&b, "river")), 1)
	testing.expect(t, len(backend_search(&b, "version11here")) == 1 && len(backend_search(&b, "version10here")) == 0)
}

package seeker_backend

import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"
import core "../core"

@(private = "file")
review_tag :: proc(reg: ^core.Entity_Registry, kind: core.Entity_Kind, surface: string) {
	append(&reg.entities, core.Entity{kind = kind, surface = strings.clone(surface, reg.allocator)})
	reg.generation += 1
}

@(private = "file")
find_pair :: proc(b: ^Backend, x, y: string) -> int {
	for cd, i in b.review.candidates {
		ax, cx := b.entities[cd.a].surface, b.entities[cd.c].surface
		if (ax == x && cx == y) || (ax == y && cx == x) do return i
	}
	return -1
}

@(private = "file")
fresh_backend :: proc(b: ^Backend, reg: ^core.Entity_Registry, dir: string, text_a: string) {
	backend_init(b)
	review_open(b, dir)
	backend_put_note(b, "Lantern Road.md", "Lantern Road", text_a)
	backend_put_note(b, "Vellmoor.md", "Vellmoor", NOTE_B)
	backend_sync_registry(b, reg)
	backend_commit(b)
	backend_build_story(b)
	backend_build_scene(b, .Hybrid, false)
}

@(test)
test_review_proposes_decides_publishes_and_survives :: proc(t: ^testing.T) {
	reg: core.Entity_Registry
	core.registry_init(&reg)
	defer core.registry_destroy(&reg)
	review_tag(&reg, .Character, "Mara")
	review_tag(&reg, .Location, "Vellmoor")
	review_tag(&reg, .Faction, "Lantern Guild")
	review_tag(&reg, .Character, "Oren")
	tmp, _ := os.lookup_env("TEMP", context.temp_allocator)
	dir := fmt.tprintf("%s\\seekertype-review-test-%d", tmp, os.get_pid())
	_ = os.make_directory_all(dir)
	ledger := fmt.tprintf("%s\\%s", dir, LEDGER_NAME)
	_ = os.remove(ledger)
	defer os.remove(ledger)

	b: Backend
	fresh_backend(&b, &reg, dir, NOTE_A)
	r := &b.review
	// Mara + Vellmoor + Lantern Guild share the first paragraph; Oren + Lantern Guild share the hall
	testing.expect(t, r.proposed >= 3)
	testing.expect_value(t, r.refused, 0)
	mv := find_pair(&b, "Mara", "Vellmoor")
	og := find_pair(&b, "Oren", "Lantern Guild")
	testing.expect(t, mv >= 0 && og >= 0)
	// unwatched, a scene refresh leaves the list alone and marks it stale
	backend_build_story(&b)
	backend_build_scene(&b, .Hybrid, false)
	testing.expect(t, r.stale)
	testing.expect(t, backend_needs_refresh(&b) == false)
	r.watched = true
	testing.expect(t, backend_needs_refresh(&b))
	backend_build_scene(&b, .Hybrid, false)
	testing.expect(t, !r.stale)
	// nothing reaches Pharos before a decision: no candidate edges ride the graph
	testing.expect_value(t, r.sent, 0)
	testing.expect_value(t, r.quarantined, 0)
	testing.expect_value(t, len(b.coord.candidates), 0)
	if mv < 0 || og < 0 {
		backend_destroy(&b)
		return
	}
	for cd in r.candidates {
		bytes := backend_source_bytes(&b, int(cd.note))
		ev := string(bytes[cd.start:cd.end])
		testing.expectf(t, strings.contains(ev, b.entities[cd.a].surface) && strings.contains(ev, b.entities[cd.c].surface), "evidence %q names both", ev)
	}
	mv_key := r.candidates[mv].key
	og_key := r.candidates[og].key

	// decide: accept one, reject one; a stale head is refused; undo pops the last staged decision
	testing.expect_value(t, backend_review_act(&b, mv_key, .Accept, {}), Review_Error.None)
	testing.expect_value(t, backend_review_act(&b, mv_key, .Defer, {}), Review_Error.Stale_Head)
	head := r.candidates[r.by_key[mv_key]].head
	testing.expect_value(t, backend_review_act(&b, mv_key, .Defer, head), Review_Error.None)
	testing.expect_value(t, r.candidates[r.by_key[mv_key]].state, Review_State.Deferred)
	head = r.candidates[r.by_key[mv_key]].head
	testing.expect_value(t, backend_review_act(&b, mv_key, .Undo, head), Review_Error.None)
	testing.expect_value(t, r.candidates[r.by_key[mv_key]].state, Review_State.Accepted)
	testing.expect_value(t, backend_review_act(&b, og_key, .Reject, {}), Review_Error.None)
	testing.expect_value(t, r.staged, 2)
	// the two decided relations, and only they, entered Pharos quarantine (not promoted yet)
	testing.expect_value(t, len(b.coord.candidates), 2)
	for _, sc in b.coord.candidates do testing.expect(t, !sc.promoted)
	// a watched refresh with no edits sends nothing again and keeps the same candidate ids
	sent0, id0 := r.sent, r.candidates[r.by_key[mv_key]].cand_id
	testing.expect_value(t, sent0, 2)
	backend_build_scene(&b, .Hybrid, false)
	testing.expect_value(t, r.sent, sent0)
	testing.expect(t, r.candidates[r.by_key[mv_key]].cand_id == id0)
	testing.expect_value(t, r.quarantined, 2)

	// publish: Pharos records both decisions and promotes only the accept
	gen_before := b.stats.meta.cohort_id
	n, perr := backend_review_publish(&b)
	testing.expect_value(t, perr, Review_Error.None)
	testing.expect_value(t, n, 2)
	testing.expect_value(t, r.published, 2)
	testing.expect(t, b.coord.candidates[r.candidates[r.by_key[mv_key]].cand_id].promoted)
	testing.expect(t, !b.coord.candidates[r.candidates[r.by_key[og_key]].cand_id].promoted)
	testing.expect_value(t, len(b.coord.decisions), 2)
	testing.expect(t, backend_build_story(&b))
	testing.expect_value(t, b.stats.meta.cohort_id, gen_before + 1) // one atomic publication
	head = r.candidates[r.by_key[mv_key]].head
	testing.expect_value(t, backend_review_act(&b, mv_key, .Reject, head), Review_Error.Already_Published)
	testing.expect(t, b.review.scene_dirty)
	testing.expect(t, backend_build_scene(&b, .Hybrid, false))
	accepted := 0
	for e in b.scene.edges do if e.family == .Accepted do accepted += 1
	testing.expect_value(t, accepted, 1)
	backend_destroy(&b)

	// reopen from disk: the chain verifies and a fresh coordinator gets the published authority back
	b2: Backend
	edited, _ := strings.replace(NOTE_A, "at dusk", "after a long day", 1, context.temp_allocator)
	fresh_backend(&b2, &reg, dir, edited)
	testing.expect_value(t, b2.review.corrupt, "")
	testing.expect_value(t, len(b2.review.receipts), 6)
	k := b2.review.by_key[mv_key]
	cd := b2.review.candidates[k]
	testing.expect(t, cd.published && cd.state == .Accepted)
	testing.expect_value(t, cd.fit, Review_Fit.Preserved) // evidence moved to the edited revision
	testing.expect(t, b2.coord.candidates[cd.cand_id].promoted)
	backend_destroy(&b2)

	// tamper with one byte: verification fails and decisions are refused
	data, _ := os.read_entire_file(ledger, context.temp_allocator)
	bad := transmute([]u8)strings.clone(string(data), context.temp_allocator)
	at := strings.index(string(bad), "accepted in Atlas")
	bad[at] = 'A'
	_ = os.write_entire_file(ledger, bad)
	b3: Backend
	fresh_backend(&b3, &reg, dir, NOTE_A)
	testing.expect(t, b3.review.corrupt != "")
	any := b3.review.candidates[0]
	testing.expect_value(t, backend_review_act(&b3, any.key, .Accept, any.head), Review_Error.Ledger_Corrupt)
	backend_destroy(&b3)
}

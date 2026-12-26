package seeker_models

// Memory recall by words only: no models, so these run everywhere. The text is made here.

import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"
import "core:time"

@(private = "file")
open_at :: proc(t: ^testing.T, name: string) -> (dir: string) {
	dir = fmt.aprintf(`C:\seekertype-target\test-%s-%d`, name, time.to_unix_nanoseconds(time.now()))
	testing.expect(t, os.make_directory_all(dir) == nil)
	return
}

@(private = "file")
finds :: proc(t: ^testing.T, mem: ^Memory, query, rel: string) -> bool {
	items := make([dynamic]Memory_Item, 0, 24)
	defer delete(items)
	defer memory_items_clear(&items)
	testing.expect(t, memory_recall(mem, query, "", &items), mem.stats.error)
	for it in items do if it.rel == rel do return true
	return false
}

@(private = "file")
long_note :: proc(i, paragraphs: int, last: string) -> string {
	b := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&b, "# Note %d\n\n", i)
	for p in 0 ..< paragraphs do fmt.sbprintf(&b, "Paragraph %d of note %d is here to give the note some length and nothing else at all, so it goes on.\n\n", p, i)
	strings.write_string(&b, last)
	return strings.to_string(b)
}

// A question no word matches used to read every note into 8 MB without a check, and stop the program.
@(test)
test_memory_no_match_in_a_large_workspace :: proc(t: ^testing.T) {
	dir := open_at(t, "nomatch")
	defer delete(dir)
	defer os.remove_all(dir)
	defer free_all(context.temp_allocator)
	mem: Memory
	testing.expect(t, memory_open(&mem, dir, nil), mem.stats.error)
	defer memory_close(&mem)
	notes: [40]Memory_Note
	for &n, i in notes do n = Memory_Note{fmt.tprintf("n%d.md", i), "a note", long_note(i, 1500, fmt.tprintf("keyword%dhere", i))}
	testing.expect(t, memory_sync(&mem, notes[:], true), mem.stats.error)
	testing.expect(t, !finds(t, &mem, "zzyzx quux", "n1.md"))
	testing.expect(t, finds(t, &mem, "keyword7here", "n7.md"))
}

// Hundreds of saves of one note: the index stays near the size of the notes, and answers stay current.
@(test)
test_memory_many_saves_stay_small :: proc(t: ^testing.T) {
	dir := open_at(t, "saves")
	defer delete(dir)
	defer os.remove_all(dir)
	defer free_all(context.temp_allocator)
	mem: Memory
	testing.expect(t, memory_open(&mem, dir, nil), mem.stats.error)
	notes := [?]Memory_Note{{"a.md", "A", long_note(0, 30, "")}, {"b.md", "B", long_note(1, 5, "marmalade")}, {"c.md", "C", long_note(2, 5, "pomegranate")}}
	testing.expect(t, memory_sync(&mem, notes[:], true), mem.stats.error)

	// saves close together wait, and a recall sees the last one
	for k in 0 ..< 5 {
		notes[0].text = long_note(0, 30, fmt.tprintf("quick%dsave", k))
		testing.expect(t, memory_sync(&mem, notes[:1], false))
	}
	testing.expect_value(t, len(mem.waiting), 1)
	testing.expect(t, finds(t, &mem, "quick4save", "a.md"))
	testing.expect(t, !finds(t, &mem, "quick3save", "a.md"))
	testing.expect_value(t, len(mem.waiting), 0)

	mem.settle = 0
	most := 0
	for k in 0 ..< 120 {
		notes[0].text = long_note(0, 30, fmt.tprintf("round%dtag", k))
		testing.expect(t, memory_sync(&mem, notes[:1], false), mem.stats.error)
		entries, live := memory_index_size(&mem)
		most = max(most, entries)
		testing.expect(t, live > 0)
	}
	testing.expect(t, mem.stats.renewed > 0 && !mem.renew_failed, "the index was never started again")
	testing.expectf(t, most < 8000, "the index grew to %d entries", most)
	testing.expect(t, finds(t, &mem, "round119tag", "a.md") && finds(t, &mem, "marmalade", "b.md"))
	testing.expect(t, !finds(t, &mem, "round118tag", "a.md"))

	// deleted and renamed, across a renewal and a restart
	notes[2].rel = "moved/c.md"
	testing.expect(t, memory_sync(&mem, {notes[0], notes[2]}, true), mem.stats.error)
	mem.settle = MEMORY_SETTLE
	notes[0].text = long_note(0, 30, "beforeclosing")
	testing.expect(t, memory_sync(&mem, notes[:1], false))
	domain := strings.clone(mem.domain, context.temp_allocator)
	memory_close(&mem)
	testing.expect(t, memory_open(&mem, dir, nil), mem.stats.error)
	testing.expect_value(t, mem.domain, domain)
	testing.expect(t, memory_sync(&mem, {notes[0], notes[2]}, true), mem.stats.error)
	testing.expect_value(t, mem.stats.records, 2)
	testing.expect(t, finds(t, &mem, "beforeclosing", "a.md"))
	testing.expect(t, !finds(t, &mem, "marmalade", "b.md"))
	testing.expect(t, finds(t, &mem, "pomegranate", "moved/c.md") && !finds(t, &mem, "pomegranate", "c.md"))
	memory_close(&mem)
}

// A store from before this change, full of old revisions, is made small the next time it opens.
@(test)
test_memory_old_store_is_renewed_on_open :: proc(t: ^testing.T) {
	dir := open_at(t, "oldstore")
	defer delete(dir)
	defer os.remove_all(dir)
	defer free_all(context.temp_allocator)
	mem: Memory
	testing.expect(t, memory_open(&mem, dir, nil), mem.stats.error)
	mem.settle, mem.renew_failed = 0, true // as the old version worked
	a := Memory_Note{"a.md", "A", "first text of the note"}
	testing.expect(t, memory_sync(&mem, {a}, true), mem.stats.error)
	for k in 0 ..< 80 {
		a.text = fmt.tprintf("the text of the note at save%dhere", k)
		testing.expect(t, memory_sync(&mem, {a}, false), mem.stats.error)
	}
	testing.expect_value(t, mem.domain, MEMORY_DOMAIN)
	memory_close(&mem)
	testing.expect(t, memory_open(&mem, dir, nil), mem.stats.error)
	defer memory_close(&mem)
	testing.expect(t, memory_sync(&mem, {a}, true), mem.stats.error)
	testing.expect_value(t, mem.stats.renewed, 1)
	entries, _ := memory_index_size(&mem)
	testing.expect_value(t, entries, 1)
	testing.expect(t, finds(t, &mem, "save79here", "a.md") && !finds(t, &mem, "save78here", "a.md"))
}

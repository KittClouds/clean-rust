package seeker_core

// What an agent changed on a page and the person has not settled yet, kept beside the note
// in `.seekertype/kammi/pages/<entry id>.tsv` so it is still there after switching notes or
// closing. The note's own file never holds it. A draft only comes back onto the exact text
// it was made against.

import "core:crypto/hash"
import "core:encoding/hex"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

DRAFT_HEADER :: "# SeekerType page draft v1"

@(private = "file")
digest :: proc(text: string) -> string {
	d: [32]u8
	hash.hash_string_to_buffer(.SHA256, text, d[:])
	return string(hex.encode(d[:], context.temp_allocator) or_else nil)
}

@(private = "file")
blank :: proc(b: ^Block) -> bool {
	return b.kind == .Paragraph && len(b.text) == 0
}

// "" when the page has nothing to keep. ok is false when the draft could not be described
// against `saved`, the note's text on disk.
page_draft_serialize :: proc(ed: ^Editor, saved: string, allocator := context.temp_allocator) -> (text: string, ok: bool) {
	p := &ed.agent.page
	added, struck := editor_agent_pending(ed)
	if added == 0 && struck == 0 && !p.placed do return "", true
	c := page_cursor(ed)
	sb := strings.builder_make(allocator)
	fmt.sbprintfln(&sb, "%s\nbase\t%s", DRAFT_HEADER, digest(saved))
	if p.placed do fmt.sbprintfln(&sb, "cursor\t%d\t%d", page_line_of_block(ed, c.block), c.off)
	run := Document{links = ed.doc.links}
	run.blocks = make([dynamic]Block, context.temp_allocator)
	flush :: proc(sb: ^strings.Builder, run: ^Document) {
		if len(run.blocks) == 0 do return
		md := strings.builder_make(context.temp_allocator)
		document_to_markdown(run, &md)
		fmt.sbprintfln(sb, "added\t%s", row_escape(strings.to_string(md)))
		clear(&run.blocks)
	}
	for &b in ed.doc.blocks {
		if b.disposition == .Provisional {
			append(&run.blocks, b)
			continue
		}
		if blank(&b) do continue
		flush(&sb, &run)
		strings.write_string(&sb, b.struck_by != 0 ? "struck\n" : "kept\n")
	}
	flush(&sb, &run)
	text = strings.to_string(sb)
	// proof that it reads back, on a scratch editor
	probe: Editor
	editor_init(&probe)
	defer editor_destroy(&probe)
	editor_load(&probe, saved)
	if !page_draft_apply(&probe, saved, text) do return "", false
	// a file never brings back spare blank lines, so compare what opening each would show
	plain: Editor
	editor_init(&plain)
	defer editor_destroy(&plain)
	editor_load(&plain, editor_markdown_persisted(ed, context.temp_allocator))
	return text, editor_markdown_persisted(&probe, context.temp_allocator) == editor_markdown_persisted(&plain, context.temp_allocator)
}

// Puts a draft back on a freshly loaded page. The page is untouched when it does not fit.
page_draft_apply :: proc(ed: ^Editor, saved, text: string) -> bool {
	rest := text
	first, _ := strings.split_lines_iterator(&rest)
	if first != DRAFT_HEADER do return false
	base, _ := strings.split_lines_iterator(&rest)
	if base != strings.concatenate({"base\t", digest(saved)}, context.temp_allocator) do return false
	n := 0
	for l in strings.split_lines(rest, context.temp_allocator) do if l == "kept" || l == "struck" do n += 1
	have := 0
	for &b in ed.doc.blocks do if !blank(&b) do have += 1
	if n != have do return false

	turn: u64 = 1 << 62
	out := make([dynamic]Block, 0, len(ed.doc.blocks) + 8, context.temp_allocator)
	next, line, off := 0, 0, 0
	placed, changed_any := false, false
	for l in strings.split_lines_iterator(&rest) {
		switch {
		case l == "kept" || l == "struck":
			for blank(&ed.doc.blocks[next]) do next += 1
			b := block_clone(&ed.doc, &ed.doc.blocks[next], true)
			next += 1
			if l == "struck" do b.struck_by, changed_any = turn, true
			append(&out, b)
		case strings.has_prefix(l, "added\t"):
			tmp: Document
			document_init(&tmp, context.temp_allocator)
			document_load_markdown(&tmp, row_unescape(l[len("added\t"):], context.temp_allocator))
			for &src in tmp.blocks {
				b := block_clone(&ed.doc, &src, false)
				b.id = ed.doc.next_id
				ed.doc.next_id += 1
				for &k in b.link do if k != 0 do k = document_intern_link(&ed.doc, tmp.links[k - 1])
				b.invocation, b.disposition = turn, .Provisional
				append(&out, b)
				changed_any = true
			}
		case strings.has_prefix(l, "cursor\t"):
			f := strings.split(l, "\t", context.temp_allocator)
			if len(f) == 3 {
				line, _ = strconv.parse_int(f[1], 10)
				off, _ = strconv.parse_int(f[2], 10)
				placed = true
			}
		}
	}
	if changed_any {
		document_splice(&ed.doc, 0, len(ed.doc.blocks), out[:])
		renumber_ordered(&ed.doc)
		change_log_reset(&ed.changes)
		ed.doc.revision += 1
		ed.saved_rev = ed.doc.revision
		highlight_invalidate(&ed.highlights)
		ed.agent.page.turn = turn
	} else {
		for &b in out do block_free(&b)
	}
	if placed do if i := page_block_of_line(ed, line); i >= 0 do page_place(ed, editor_clamp(ed, {i, off}))
	return true
}

@(private = "file")
draft_path :: proc(ws: ^Workspace, id: u64) -> string {
	return fmt.tprintf("%s\\pages\\%d.tsv", meta_path(ws, "kammi"), id)
}

// Brings the note's draft file in step with the page. False when a draft exists that could
// not be kept.
workspace_keep_draft :: proc(ws: ^Workspace, rel: string, ed: ^Editor, saved: string) -> bool {
	id := workspace_entry_id(ws, rel, .Note)
	if id == 0 do return false
	path := draft_path(ws, id)
	text, ok := page_draft_serialize(ed, saved)
	if !ok do return false
	if text == "" {
		if os.exists(path) do _ = os.remove(path)
		return true
	}
	_ = os.make_directory_all(fmt.tprintf("%s\\pages", meta_path(ws, "kammi")))
	return write_atomic(path, transmute([]u8)text)
}

// Restores a note's draft after it was opened. `lost` is set when there was one but the note
// has changed since; the file is then left in place.
workspace_restore_draft :: proc(ws: ^Workspace, rel: string, ed: ^Editor, saved: string) -> (lost: bool) {
	id := workspace_entry_id(ws, rel, .Note)
	if id == 0 do return
	data, err := os.read_entire_file(draft_path(ws, id), context.temp_allocator)
	if err != nil do return
	if page_draft_apply(ed, saved, string(data)) do return
	return strings.contains(string(data), "\nadded\t") || strings.contains(string(data), "\nstruck\n")
}

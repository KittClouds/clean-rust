package seeker_core

// The open note as an agent's page: its own cursor and selection, and typed operations to
// read, move, find, write, edit and delete. The page is the agent's working memory, and the
// person watching sees every change land.
//
// Nothing the person wrote is destroyed until they keep the change. A block the agent
// deletes is struck (`struck_by`): still in the document and still saved. A block it edits
// is struck and a Provisional copy carries the edit. Keeping drops struck blocks and adopts
// provisional ones; discarding does the reverse. The person's own caret never moves.
//
// The cursor is held as block id + offset and follows the person's edits to that block.

import "core:hash"
import "core:strings"

Agent_Point :: struct {
	block: Block_Id,
	off:   int,
}

Agent_Page :: struct {
	turn:      u64,  // invocation its edits belong to; 0 = no turn has run
	next_turn: u64,
	placed:    bool,
	anchor:    Agent_Point,
	head:      Agent_Point,
	index:     int, // where head's block was, for when it disappears
	shadow:    [dynamic]u8, // head block's text when last placed
	// the write in progress
	writing:   bool,
	stream:    [dynamic]Block_Id,
	stream_h:  u64, // hash of those blocks as last written
	source:    [dynamic]u8, // Markdown so far
	prev:      Block_Id, // block the write follows; 0 = top of the page
	added:     int, // this turn
	removed:   int,
}

Page_Error :: enum u8 {
	None,
	No_Turn,
	Bad_Line,
	Not_Found,
	Empty_Text,
	Too_Large,
	Not_Writing,
}

agent_page_reset :: proc(p: ^Agent_Page) {
	clear(&p.shadow)
	clear(&p.stream)
	clear(&p.source)
	p.turn, p.placed, p.writing = 0, false, false
	p.anchor, p.head, p.index, p.prev, p.added, p.removed = {}, {}, 0, 0, 0, 0
}

// ------------------------------------------------------------------ the person's caret

@(private = "file")
Held :: struct {
	sel:  Selection,
	a, h: Block_Id,
}

@(private = "file")
hold :: proc(ed: ^Editor) -> Held {
	return Held{ed.sel, ed.doc.blocks[ed.sel.anchor.block].id, ed.doc.blocks[ed.sel.head.block].id}
}

@(private = "file")
release :: proc(ed: ^Editor, h: Held) {
	s := h.sel
	if i := document_find_block(&ed.doc, h.a); i >= 0 do s.anchor.block = i
	if i := document_find_block(&ed.doc, h.h); i >= 0 do s.head.block = i
	ed.sel = Selection{editor_clamp(ed, s.anchor), editor_clamp(ed, s.head)}
}

// ------------------------------------------------------------------ turns

// Opens a turn: edits from here on carry `turn` and are kept or discarded together.
page_turn_begin :: proc(ed: ^Editor, model: string, digest: [32]u8 = {}) -> u64 {
	p := &ed.agent.page
	page_write_end(ed)
	// ids stay clear of the ones the inbox makes from the clock
	p.next_turn += 1
	p.turn = 1 << 62 | p.next_turn
	p.added, p.removed = 0, 0
	rec := Agent_Record{invocation = p.turn, context_digest = digest}
	rec.model_len = copy(rec.model[:], model)
	append(&ed.agent.records, rec)
	if !p.placed do page_place(ed, page_end(ed))
	history_break_group(&ed.history)
	return p.turn
}

// Blocks waiting for the person: added (provisional) and deleted (struck).
editor_agent_pending :: proc(ed: ^Editor) -> (added, struck: int) {
	for b in ed.doc.blocks {
		if b.disposition == .Provisional do added += 1
		if b.struck_by != 0 do struck += 1
	}
	return
}

// Keeps or discards one turn's changes, or every turn's (turn = 0), as one undo step.
// Returns how many blocks were settled.
editor_agent_settle :: proc(ed: ^Editor, keep: bool, turn: u64 = 0) -> (n: int) {
	mine :: proc(b: ^Block, turn: u64) -> (added, struck: bool) {
		added = b.disposition == .Provisional && (turn == 0 || b.invocation == turn)
		struck = b.struck_by != 0 && (turn == 0 || b.struck_by == turn)
		return
	}
	first, last := -1, -1
	for &b, i in ed.doc.blocks do if a, s := mine(&b, turn); a || s {
		if first < 0 do first = i
		last = i
	}
	if first < 0 do return 0
	page_write_end(ed)
	h := hold(ed)
	at := page_cursor(ed)
	history_break_group(&ed.history)
	edit_capture(ed, first, last + 1, .None)
	for i := last; i >= first; i -= 1 {
		b := &ed.doc.blocks[i]
		added, struck := mine(b, turn)
		if !added && !struck do continue
		n += 1
		if keep ? struck : added {
			document_remove_block(&ed.doc, i)
			continue
		}
		if added do b.disposition = .Adopted
		if struck do b.struck_by = 0
	}
	if len(ed.doc.blocks) == 0 do append(&ed.doc.blocks, block_make(&ed.doc, .Paragraph))
	release(ed, h)
	changed(ed)
	if ed.agent.page.placed && document_find_block(&ed.doc, ed.agent.page.head.block) < 0 {
		page_place(ed, editor_clamp(ed, at))
	}
	return
}

// ------------------------------------------------------------------ lines

// The page's lines are its blocks, less the ones already deleted, numbered from 1.
page_line_count :: proc(ed: ^Editor) -> (n: int) {
	for b in ed.doc.blocks do if b.struck_by == 0 do n += 1
	return
}

page_block_of_line :: proc(ed: ^Editor, line: int) -> int {
	n := 0
	for b, i in ed.doc.blocks do if b.struck_by == 0 {
		n += 1
		if n == line do return i
	}
	return -1
}

page_line_of_block :: proc(ed: ^Editor, block: int) -> (n: int) {
	for b, i in ed.doc.blocks {
		if i > block do break
		if b.struck_by == 0 do n += 1
	}
	return
}

@(private = "file")
page_end :: proc(ed: ^Editor) -> Doc_Pos {
	#reverse for b, i in ed.doc.blocks do if b.struck_by == 0 do return {i, len(b.text)}
	return {len(ed.doc.blocks) - 1, 0}
}

// One block as Markdown, without a trailing newline.
page_block_markdown :: proc(ed: ^Editor, block: int, allocator := context.temp_allocator) -> string {
	one := Document{links = ed.doc.links}
	one.blocks = make([dynamic]Block, 0, 1, context.temp_allocator)
	append(&one.blocks, ed.doc.blocks[block])
	sb := strings.builder_make(allocator)
	document_to_markdown(&one, &sb)
	return strings.trim_suffix(strings.to_string(sb), "\n")
}

// ------------------------------------------------------------------ cursor

@(private = "file")
page_place_range :: proc(ed: ^Editor, a, h: Doc_Pos) {
	p := &ed.agent.page
	b := &ed.doc.blocks[h.block]
	p.anchor = {ed.doc.blocks[a.block].id, a.off}
	p.head = {b.id, h.off}
	p.index = h.block
	clear(&p.shadow)
	append(&p.shadow, ..b.text[:])
	p.placed = true
}

page_place :: proc(ed: ^Editor, at: Doc_Pos) {
	page_place_range(ed, at, at)
}

// Where the agent's cursor is now, after whatever the person has typed since.
page_cursor :: proc(ed: ^Editor) -> Doc_Pos {
	p := &ed.agent.page
	if !p.placed do return page_end(ed)
	i := document_find_block(&ed.doc, p.head.block)
	if i < 0 || ed.doc.blocks[i].struck_by != 0 {
		// its line is gone: the nearest line above, else below
		at := clamp(i < 0 ? p.index : i, 0, len(ed.doc.blocks) - 1)
		found := -1
		for k := at; k >= 0; k -= 1 do if ed.doc.blocks[k].struck_by == 0 {
			found = k
			break
		}
		if found < 0 do for k in at ..< len(ed.doc.blocks) do if ed.doc.blocks[k].struck_by == 0 {
			found = k
			break
		}
		if found < 0 do return {len(ed.doc.blocks) - 1, 0}
		page_place(ed, {found, len(ed.doc.blocks[found].text)})
		return {found, p.head.off}
	}
	t := ed.doc.blocks[i].text[:]
	if string(t) != string(p.shadow[:]) {
		same := p.anchor == p.head
		p.head.off = shift(p.shadow[:], t, p.head.off)
		if p.anchor.block == p.head.block do p.anchor.off = same ? p.head.off : shift(p.shadow[:], t, p.anchor.off)
		clear(&p.shadow)
		append(&p.shadow, ..t)
	}
	p.index = i
	return editor_clamp(ed, {i, p.head.off})
}

// The agent's selection in document order; empty when it only has a cursor.
page_selection :: proc(ed: ^Editor) -> (lo, hi: Doc_Pos) {
	h := page_cursor(ed)
	p := &ed.agent.page
	i := document_find_block(&ed.doc, p.anchor.block)
	if !p.placed || i < 0 || ed.doc.blocks[i].struck_by != 0 do return h, h
	return selection_ordered({editor_clamp(ed, {i, p.anchor.off}), h})
}

// An offset into `old` carried over to `new`, which differ in one place.
@(private = "file")
shift :: proc(old, new: []u8, off: int) -> int {
	m := min(len(old), len(new))
	pre := 0
	for pre < m && old[pre] == new[pre] do pre += 1
	if off <= pre do return off
	suf := 0
	for suf < m - pre && old[len(old) - 1 - suf] == new[len(new) - 1 - suf] do suf += 1
	if off >= len(old) - suf do return off + len(new) - len(old)
	return len(new) - suf
}

// Puts the cursor on a line: its end, or its start.
page_goto :: proc(ed: ^Editor, line: int, start := false) -> Page_Error {
	i := page_block_of_line(ed, line)
	if i < 0 do return .Bad_Line
	page_write_end(ed)
	page_place(ed, {i, start ? 0 : len(ed.doc.blocks[i].text)})
	return .None
}

// Looks for words from the cursor onwards, wrapping round. Exact first, then ignoring case.
page_search :: proc(ed: ^Editor, text: string) -> (at: Doc_Pos, n, matches: int, ok: bool) {
	needle := strings.trim_space(text)
	if needle == "" do return
	c := page_cursor(ed)
	for fold in 0 ..< 2 {
		want := fold == 0 ? needle : strings.to_lower(needle, context.temp_allocator)
		first, best: Doc_Pos
		have, have_best := false, false
		for b, i in ed.doc.blocks {
			if b.struck_by != 0 do continue
			hay := string(b.text[:])
			if fold == 1 {
				hay = strings.to_lower(hay, context.temp_allocator)
				if len(hay) != len(b.text) do continue // offsets would not carry back
			}
			from := 0
			for {
				k := strings.index(hay[from:], want)
				if k < 0 do break
				q := Doc_Pos{i, from + k}
				matches += 1
				if !have do first, have = q, true
				if !have_best && !pos_less(q, c) do best, have_best = q, true
				from += k + len(want)
			}
		}
		if have do return have_best ? best : first, len(want), matches, true
	}
	return
}

page_find :: proc(ed: ^Editor, text: string, sel := false) -> (matches: int, err: Page_Error) {
	page_write_end(ed)
	at, n, m, ok := page_search(ed, text)
	if !ok do return 0, .Not_Found
	end := Doc_Pos{at.block, at.off + n}
	page_place_range(ed, sel ? at : end, end)
	return m, .None
}

// ------------------------------------------------------------------ changing the page

// Removes block i for the agent: its own draft goes, the person's text is struck.
@(private = "file")
drop_block :: proc(ed: ^Editor, i: int) -> (gone: bool) {
	b := &ed.doc.blocks[i]
	ed.agent.page.removed += 1
	if b.disposition == .Provisional {
		document_remove_block(&ed.doc, i)
		return true
	}
	b.struck_by = ed.agent.page.turn
	return false
}

// Replaces [lo, hi) with inline Markdown; the lines it spans become one. The cursor ends
// after the new text.
page_replace_range :: proc(ed: ^Editor, lo, hi: Doc_Pos, md: string) -> Page_Error {
	p := &ed.agent.page
	if p.turn == 0 do return .No_Turn
	if len(md) > AGENT_MAX_TEXT_BYTES do return .Too_Large
	page_write_end(ed)
	doc := &ed.doc
	h := hold(ed)
	history_break_group(&ed.history)
	edit_capture(ed, lo.block, hi.block + 1, .None)
	first, last := &doc.blocks[lo.block], &doc.blocks[hi.block]
	nb := block_clone(doc, first, false)
	if first.disposition == .Provisional do nb.id = first.id // an edited draft stays itself
	nb.struck_by = 0
	nb.invocation = first.disposition == .Provisional ? first.invocation : p.turn
	nb.disposition = .Provisional
	block_truncate(&nb, lo.off)
	if md != "" {
		if nb.kind == .Code || nb.kind == .Raw {
			block_insert(&nb, len(nb.text), md, {}, 0)
		} else {
			scratch: Inline_Scratch
			defer inline_scratch_destroy(&scratch)
			mid := block_make(doc, .Paragraph)
			defer block_free(&mid)
			// parsing drops the spaces round the text; they matter inside a line
			core := strings.trim_space(md)
			lead := md[:len(md) - len(strings.trim_left_space(md))]
			tail := core == "" ? "" : md[len(strings.trim_right_space(md)):]
			block_insert(&nb, len(nb.text), lead, {}, 0)
			if core != "" do inline_parse_into(doc, &mid, core, &scratch)
			// new words keep the styling the old ones (or both neighbours) shared
			base := Style{}
			if lo.block == hi.block {
				a, z := lo.off, hi.off
				if a == z do a, z = a - 1, z + 1
				if a >= 0 && z <= len(first.text) {
					base = first.style[a]
					for st in first.style[a:z] do base &= st
				}
			}
			for &st in mid.style do st += base
			block_append_range(&nb, &mid, 0, len(mid.text))
			block_insert(&nb, len(nb.text), tail, {}, 0)
		}
	}
	caret := len(nb.text)
	block_append_range(&nb, last, hi.off, len(last.text))
	empty := len(strings.trim_space(string(nb.text[:]))) == 0
	at := hi.block + 1
	for k := hi.block; k >= lo.block; k -= 1 do if doc.blocks[k].struck_by == 0 {
		if drop_block(ed, k) do at -= 1
	}
	if empty {
		block_free(&nb)
	} else {
		document_insert_block(doc, at, nb)
		p.added += 1
	}
	if len(doc.blocks) == 0 do append(&doc.blocks, block_make(doc, .Paragraph))
	release(ed, h)
	changed(ed)
	if empty {
		p.index = clamp(at - 1, 0, len(doc.blocks) - 1)
		p.head.block = 0 // no such block: page_cursor picks the nearest line
		p.placed = true
		_ = page_cursor(ed)
	} else {
		page_place(ed, {at, caret})
	}
	return .None
}

// Types into the line at the cursor, over the selection if there is one.
page_insert :: proc(ed: ^Editor, text: string) -> Page_Error {
	if text == "" do return .Empty_Text
	if strings.contains_rune(strings.trim_space(text), '\n') {
		page_write_begin(ed) or_return
		page_write_push(ed, text) or_return
		page_write_end(ed)
		return .None
	}
	lo, hi := page_selection(ed)
	return page_replace_range(ed, lo, hi, text)
}

// Swaps words found on the page for others ("" deletes them).
page_edit :: proc(ed: ^Editor, find, with: string) -> (matches: int, err: Page_Error) {
	page_write_end(ed)
	at, n, m, ok := page_search(ed, find)
	if !ok do return 0, .Not_Found
	hi := Doc_Pos{at.block, at.off + n}
	lo := at
	// deleting words takes one of the two spaces round them
	t := ed.doc.blocks[at.block].text[:]
	if with == "" && lo.off > 0 && t[lo.off - 1] == ' ' && (hi.off == len(t) || t[hi.off] == ' ' || t[hi.off] == '.' || t[hi.off] == ',') do lo.off -= 1
	return m, page_replace_range(ed, lo, hi, with)
}

// Deletes whole lines. The cursor goes to the line above.
page_delete_lines :: proc(ed: ^Editor, from, to: int) -> Page_Error {
	p := &ed.agent.page
	if p.turn == 0 do return .No_Turn
	if from > to do return .Bad_Line
	a, z := page_block_of_line(ed, from), page_block_of_line(ed, to)
	if a < 0 || z < 0 do return .Bad_Line
	page_write_end(ed)
	h := hold(ed)
	history_break_group(&ed.history)
	edit_capture(ed, a, z + 1, .None)
	for i := z; i >= a; i -= 1 do if ed.doc.blocks[i].struck_by == 0 do drop_block(ed, i)
	if len(ed.doc.blocks) == 0 do append(&ed.doc.blocks, block_make(&ed.doc, .Paragraph))
	release(ed, h)
	changed(ed)
	p.index = clamp(a - 1, 0, len(ed.doc.blocks) - 1)
	p.head.block = 0
	p.placed = true
	_ = page_cursor(ed)
	return .None
}

// Withdraws everything this turn changed.
page_undo_turn :: proc(ed: ^Editor) -> int {
	p := &ed.agent.page
	if p.turn == 0 do return 0
	n := editor_agent_settle(ed, false, p.turn)
	p.added, p.removed = 0, 0
	return n
}

// ------------------------------------------------------------------ writing, as it arrives

// Starts writing whole lines below the cursor's line; at the very start of a line that has
// text, above it. With from/to, those lines are deleted and the writing takes their place.
page_write_begin :: proc(ed: ^Editor, from := 0, to := 0) -> Page_Error {
	p := &ed.agent.page
	if p.turn == 0 do return .No_Turn
	page_write_end(ed)
	c := page_cursor(ed)
	prev := c.block
	if from > 0 {
		z := page_block_of_line(ed, to)
		if from > to || z < 0 || page_block_of_line(ed, from) < 0 do return .Bad_Line
		// follow the last deleted line that survives as struck, else the line before
		last := ed.doc.blocks[z].id
		before := page_block_of_line(ed, from) - 1
		before_id := before >= 0 ? ed.doc.blocks[before].id : 0
		page_delete_lines(ed, from, to) or_return
		prev = document_find_block(&ed.doc, last)
		if prev < 0 do prev = before_id == 0 ? -1 : document_find_block(&ed.doc, before_id)
	} else {
		b := &ed.doc.blocks[c.block]
		if c.off == 0 && len(b.text) > 0 {
			prev -= 1
		} else if len(b.text) == 0 && b.kind == .Paragraph && b.struck_by == 0 {
			// an empty line is written over
			h := hold(ed)
			history_break_group(&ed.history)
			edit_capture(ed, c.block, c.block + 1, .None)
			if drop_block(ed, c.block) do prev -= 1
			p.removed -= 1
			if len(ed.doc.blocks) == 0 do append(&ed.doc.blocks, block_make(&ed.doc, .Paragraph))
			release(ed, h)
			changed(ed)
		}
	}
	history_break_group(&ed.history)
	p.prev = prev >= 0 ? ed.doc.blocks[prev].id : 0
	p.writing = true
	clear(&p.stream)
	clear(&p.source)
	p.stream_h = 0
	return .None
}

@(private = "file")
stream_hash :: proc(ed: ^Editor, at, n: int) -> u64 {
	h: u64 = 0xcbf29ce484222325
	for k in at ..< at + n {
		b := &ed.doc.blocks[k]
		h = hash.fnv64a(b.text[:], h ~ (u64(b.kind) << 8 | u64(b.level)) ~ b.struck_by << 1)
	}
	return h
}

// Adds Markdown to the write in progress; the page shows it straight away. If the person
// has edited what was written so far, their version stands and the rest goes below it.
page_write_push :: proc(ed: ^Editor, text: string) -> Page_Error {
	p := &ed.agent.page
	doc := &ed.doc
	if !p.writing do return .Not_Writing
	if len(p.source) + len(text) > AGENT_MAX_TEXT_BYTES do return .Too_Large
	at := 0
	if p.prev != 0 {
		i := document_find_block(doc, p.prev)
		at = i < 0 ? clamp(p.index + 1, 0, len(doc.blocks)) : i + 1
	}
	n := len(p.stream)
	if n > 0 {
		first := document_find_block(doc, p.stream[0])
		intact := first >= 0 && first + n <= len(doc.blocks)
		if intact do for id, k in p.stream do if doc.blocks[first + k].id != id do intact = false
		if intact && stream_hash(ed, first, n) == p.stream_h {
			at = first
		} else {
			for id in p.stream do if i := document_find_block(doc, id); i >= 0 {
				p.prev = id
				at = i + 1
			}
			clear(&p.stream)
			clear(&p.source)
			n = 0
			history_break_group(&ed.history)
		}
	}
	append(&p.source, ..transmute([]u8)text)

	tmp: Document
	document_init(&tmp, context.temp_allocator)
	document_load_markdown(&tmp, string(p.source[:]))
	for len(tmp.blocks) > 0 && len(tmp.blocks[len(tmp.blocks) - 1].text) == 0 && tmp.blocks[len(tmp.blocks) - 1].kind == .Paragraph do pop(&tmp.blocks)
	if len(tmp.blocks) == 0 do return .None
	// only from the first block that changed
	same := 0
	for same < min(n, len(tmp.blocks)) {
		x, y := &tmp.blocks[same], &doc.blocks[at + same]
		if x.kind != y.kind || x.level != y.level || x.checked != y.checked || x.callout != y.callout || string(x.text[:]) != string(y.text[:]) || string(x.lang[:]) != string(y.lang[:]) do break
		eq := true
		for s, k in x.style do if s != y.style[k] do eq = false
		if !eq do break
		same += 1
	}
	if same == n && same == len(tmp.blocks) do return .None
	fresh := make([dynamic]Block, 0, len(tmp.blocks) - same, context.temp_allocator)
	for k in same ..< len(tmp.blocks) {
		src := &tmp.blocks[k]
		nb := block_clone(doc, src, false)
		for &l in nb.link do if l != 0 do l = document_intern_link(doc, tmp.links[l - 1])
		if k < n do nb.id = p.stream[k]
		else do append(&p.stream, nb.id)
		nb.invocation = p.turn
		nb.disposition = .Provisional
		append(&fresh, nb)
	}
	h := hold(ed)
	edit_capture(ed, at + same, at + n, .Agent)
	p.added += len(tmp.blocks) - n
	resize(&p.stream, len(tmp.blocks))
	document_splice(doc, at + same, at + n, fresh[:])
	release(ed, h)
	changed(ed)
	total := len(tmp.blocks)
	p.stream_h = stream_hash(ed, at, total)
	end := at + total - 1
	page_place(ed, {end, len(doc.blocks[end].text)})
	return .None
}

page_write_end :: proc(ed: ^Editor) {
	p := &ed.agent.page
	if !p.writing do return
	p.writing = false
	clear(&p.stream)
	clear(&p.source)
	history_break_group(&ed.history)
}

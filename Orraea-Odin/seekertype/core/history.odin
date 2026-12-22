package seeker_core

// Bounded delta history. An entry keeps a copy of only the blocks an edit group
// touched (doc.blocks[lo : lo+len(blocks)] before the group) and how many blocks the
// group left in their place (`post`). Undo swaps the two ranges. Adjacent typing in the
// same block coalesces into one group, so a keystroke copies nothing after the first.

History_Entry :: struct {
	lo:        int,
	blocks:    [dynamic]Block, // pre-state of the range
	post:      int,            // blocks the group left at [lo, lo+post)
	selection: Selection,
	bytes:     int,
}

History :: struct {
	undo:        [dynamic]History_Entry,
	redo:        [dynamic]History_Entry,
	max_entries: int,
	max_bytes:   int,
	bytes:       int,
	group:       Edit_Group,
	open:        bool, // the top undo entry is waiting for its edit's block-count delta
	len_before:  int,
}

Edit_Group :: enum u8 {
	None,
	Typing,
	Deleting,
	Agent,
}

HISTORY_MAX_ENTRIES :: 256

// Test-only: observes the document whenever a new undo entry opens (per test thread).
// Only `odin test` builds call it.
@(thread_local)
history_capture_probe: proc(doc: ^Document)
HISTORY_MAX_BYTES :: 64 * 1024 * 1024

history_init :: proc(h: ^History, allocator := context.allocator) {
	h.undo = make([dynamic]History_Entry, 0, 32, allocator)
	h.redo = make([dynamic]History_Entry, 0, 8, allocator)
	h.max_entries = HISTORY_MAX_ENTRIES
	h.max_bytes = HISTORY_MAX_BYTES
}

@(private)
entry_free :: proc(e: ^History_Entry) {
	for &b in e.blocks do block_free(&b)
	delete(e.blocks)
	e^ = {}
}

history_destroy :: proc(h: ^History) {
	for &e in h.undo do entry_free(&e)
	for &e in h.redo do entry_free(&e)
	delete(h.undo)
	delete(h.redo)
	h^ = {}
}

history_clear :: proc(h: ^History) {
	for &e in h.undo do entry_free(&e)
	for &e in h.redo do entry_free(&e)
	clear(&h.undo)
	clear(&h.redo)
	h.bytes = 0
	h.group = .None
	h.open = false
}

@(private)
snapshot_range :: proc(doc: ^Document, sel: Selection, lo, hi: int) -> History_Entry {
	e := History_Entry{lo = lo, post = hi - lo, selection = sel}
	e.blocks = make([dynamic]Block, 0, hi - lo, doc.allocator)
	for k in lo ..< hi {
		b := &doc.blocks[k]
		append(&e.blocks, block_clone(doc, b, true))
		e.bytes += len(b.text) * 4 + len(b.lang) + size_of(Block)
	}
	return e
}

// Call before a mutation of doc.blocks[lo:hi]. A same-kind group coalesces when the new
// edit stays inside the range the group already covers.
history_capture :: proc(h: ^History, doc: ^Document, sel: Selection, group: Edit_Group, lo, hi: int) {
	for &e in h.redo do entry_free(&e)
	clear(&h.redo)
	h.len_before = len(doc.blocks)
	h.open = true
	if group != .None && group == h.group && len(h.undo) > 0 {
		top := &h.undo[len(h.undo) - 1]
		if lo >= top.lo && hi <= top.lo + top.post do return
	}
	h.group = group
	when ODIN_TEST {
		if history_capture_probe != nil do history_capture_probe(doc)
	}
	e := snapshot_range(doc, sel, lo, hi)
	h.bytes += e.bytes
	append(&h.undo, e)
	for len(h.undo) > 1 && (len(h.undo) > h.max_entries || h.bytes > h.max_bytes) {
		h.bytes -= h.undo[0].bytes
		entry_free(&h.undo[0])
		ordered_remove(&h.undo, 0)
	}
}

// Call after the mutation: records how the block count moved.
history_commit :: proc(h: ^History, doc: ^Document) {
	if !h.open || len(h.undo) == 0 do return
	h.open = false
	h.undo[len(h.undo) - 1].post += len(doc.blocks) - h.len_before
}

// Grows the top entry to cover post-edit blocks [lo, hi). Blocks outside the entry's
// range were untouched by its group except for renumbering, so their pre-state is the
// current block with its previous ordinal.
history_widen :: proc(h: ^History, doc: ^Document, lo, hi: int, olds: []Ordinal_Change) {
	if len(h.undo) == 0 do return
	e := &h.undo[len(h.undo) - 1]
	end := e.lo + e.post
	nlo, nhi := min(e.lo, lo), max(end, hi)
	if nlo == e.lo && nhi == end do return
	pre := make([dynamic]Block, 0, (e.lo - nlo) + len(e.blocks) + (nhi - end), doc.allocator)
	add :: proc(pre: ^[dynamic]Block, doc: ^Document, k: int, olds: []Ordinal_Change) -> int {
		b := block_clone(doc, &doc.blocks[k], true)
		for o in olds do if o.block == k do b.ordinal = o.old
		append(pre, b)
		return len(b.text) * 4 + len(b.lang) + size_of(Block)
	}
	added := 0
	for k in nlo ..< e.lo do added += add(&pre, doc, k, olds)
	append(&pre, ..e.blocks[:])
	for k in end ..< nhi do added += add(&pre, doc, k, olds)
	delete(e.blocks) // the blocks themselves moved into `pre`
	e.blocks = pre
	e.post = nhi - nlo
	e.lo = nlo
	e.bytes += added
	h.bytes += added
}

history_break_group :: proc(h: ^History) {
	h.group = .None
}

// Swaps an entry's saved blocks into the document and returns the inverse entry.
@(private)
apply_entry :: proc(doc: ^Document, e: ^History_Entry, sel: ^Selection) -> (inverse: History_Entry, c: Block_Change) {
	inverse = snapshot_range(doc, sel^, e.lo, e.lo + e.post)
	inverse.post = len(e.blocks)
	c = Block_Change{lo = e.lo, old_hi = e.lo + e.post, new_hi = e.lo + len(e.blocks)}
	document_splice(doc, e.lo, e.lo + e.post, e.blocks[:])
	delete(e.blocks)
	e.blocks = nil
	sel^ = e.selection
	return
}

history_undo :: proc(h: ^History, doc: ^Document, sel: ^Selection) -> (Block_Change, bool) {
	if len(h.undo) == 0 do return {}, false
	e := pop(&h.undo)
	h.bytes -= e.bytes
	inv, c := apply_entry(doc, &e, sel)
	append(&h.redo, inv)
	h.group = .None
	h.open = false
	return c, true
}

history_redo :: proc(h: ^History, doc: ^Document, sel: ^Selection) -> (Block_Change, bool) {
	if len(h.redo) == 0 do return {}, false
	e := pop(&h.redo)
	inv, c := apply_entry(doc, &e, sel)
	h.bytes += inv.bytes
	append(&h.undo, inv)
	h.group = .None
	h.open = false
	return c, true
}

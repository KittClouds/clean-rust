package seeker_core

// Block change log. Every mutation declares the block range it touches before it runs
// (edit_begin); `changed` turns that into a splice record "old blocks [lo, old_hi) are
// now [lo, new_hi)". Consumers (entity paint, the view, note statistics) keep a cursor
// and patch only the blocks a change names, so an edit costs O(edited blocks) instead of
// O(document). A cursor that falls behind the ring, or a load, reads as a full change.

CHANGE_RING :: 64

Block_Change :: struct {
	lo:     int,
	old_hi: int,
	new_hi: int,
}

Change_Log :: struct {
	ring:  [CHANGE_RING]Block_Change,
	seq:   u64, // changes recorded in this epoch
	epoch: u64, // bumps on load and on any edit that could not name its range
}

Change_Cursor :: struct {
	seq:   u64,
	epoch: u64,
	valid: bool,
}

Change_Set :: struct {
	using change: Block_Change,
	any:          bool,
	full:         bool,
}

Pending_Edit :: struct {
	active:     bool,
	lo, hi:     int,
	len_before: int,
}

// a then b, where b is expressed in the coordinates a produced.
change_compose :: proc "contextless" (a, b: Block_Change) -> Block_Change {
	e := max(a.new_hi, b.old_hi)
	return Block_Change{
		lo     = min(a.lo, b.lo),
		old_hi = e + (a.old_hi - a.new_hi),
		new_hi = e + (b.new_hi - b.old_hi),
	}
}

change_log_record :: proc "contextless" (l: ^Change_Log, c: Block_Change) {
	l.ring[l.seq % CHANGE_RING] = c
	l.seq += 1
}

change_log_reset :: proc "contextless" (l: ^Change_Log) {
	l.epoch += 1
	l.seq = 0
}

// Everything that changed since the cursor, as one composed splice (or `full`).
editor_changes_since :: proc(ed: ^Editor, cur: ^Change_Cursor) -> Change_Set {
	l := &ed.changes
	defer cur^ = Change_Cursor{seq = l.seq, epoch = l.epoch, valid = true}
	if !cur.valid || cur.epoch != l.epoch || l.seq - cur.seq > CHANGE_RING || cur.seq > l.seq {
		return Change_Set{full = true, any = true}
	}
	if cur.seq == l.seq do return {}
	c := l.ring[cur.seq % CHANGE_RING]
	for s in cur.seq + 1 ..< l.seq do c = change_compose(c, l.ring[s % CHANGE_RING])
	return Change_Set{change = c, any = true}
}

// Marks a consumer as current without reading the changes (after a full rebuild).
change_cursor_sync :: proc(ed: ^Editor, cur: ^Change_Cursor) {
	cur^ = Change_Cursor{seq = ed.changes.seq, epoch = ed.changes.epoch, valid = true}
}

// Declares that the next mutation touches only doc.blocks[lo:hi] (it may replace them
// with any number of blocks). Captures undo state for exactly that range.
@(private)
edit_capture :: proc(ed: ^Editor, lo, hi: int, group: Edit_Group) {
	assert(0 <= lo && lo <= hi && hi <= len(ed.doc.blocks))
	history_capture(&ed.history, &ed.doc, ed.sel, group, lo, hi)
	ed.pending = Pending_Edit{active = true, lo = lo, hi = hi, len_before = len(ed.doc.blocks)}
}


// A person's edit. Working on a line an agent has struck takes it back: the line, and what
// they typed in it, must not go when the agent's changes are kept.
@(private)
edit_begin :: proc(ed: ^Editor, lo, hi: int, group: Edit_Group) {
	edit_capture(ed, lo, hi, group)
	for &b in ed.doc.blocks[lo:hi] do b.struck_by = 0
}

Ordinal_Change :: struct {
	block: int,
	old:   u32,
}

// Ordered numbers depend only on the contiguous list run around an edit: renumber from
// the start of that run until the state resets past `hi`. Returns the blocks whose
// ordinal changed, and (when `olds` is given) their previous ordinals: a run's first
// number is data, so undo must be able to put it back.
renumber_range :: proc(doc: ^Document, lo, hi: int, olds: ^[dynamic]Ordinal_Change = nil) -> (rlo, rhi: int, any: bool) {
	if len(doc.blocks) == 0 do return
	s := clamp(lo, 0, len(doc.blocks) - 1)
	for s > 0 && is_list_kind(doc.blocks[s - 1].kind) do s -= 1
	counters: [9]u32
	active: [9]bool
	rlo, rhi = max(int), -1
	for k := s; k < len(doc.blocks); k += 1 {
		b := &doc.blocks[k]
		if k >= hi && !is_list_kind(b.kind) do break
		lv := int(min(b.level, 8))
		#partial switch b.kind {
		case .Ordered:
			if !active[lv] {
				active[lv] = true
				counters[lv] = b.ordinal == 0 ? 1 : b.ordinal
			} else {
				counters[lv] += 1
			}
			if b.ordinal != counters[lv] {
				if olds != nil do append(olds, Ordinal_Change{k, b.ordinal})
				b.ordinal = counters[lv]
				rlo = min(rlo, k)
				rhi = max(rhi, k + 1)
			}
			for x in lv + 1 ..< 9 do active[x] = false
		case .Bullet, .Task:
			active[lv] = false
			for x in lv + 1 ..< 9 do active[x] = false
		case:
			for x in 0 ..< 9 do active[x] = false
		}
	}
	any = rhi > 0
	if !any do rlo, rhi = 0, 0
	return
}

// Replaces doc.blocks[lo:hi] with `with` (ownership of the new blocks moves in).
document_splice :: proc(doc: ^Document, lo, hi: int, with: []Block) {
	for k in lo ..< hi do block_free(&doc.blocks[k])
	n_old := len(doc.blocks)
	d := len(with) - (hi - lo)
	if d > 0 {
		resize(&doc.blocks, n_old + d)
		copy(doc.blocks[hi + d:], doc.blocks[hi:n_old])
	} else if d < 0 {
		copy(doc.blocks[lo + len(with):], doc.blocks[hi:])
		resize(&doc.blocks, n_old + d)
	}
	copy(doc.blocks[lo:lo + len(with)], with)
}

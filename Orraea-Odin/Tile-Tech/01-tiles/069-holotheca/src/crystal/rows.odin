package holotheca_crystal

import "core:mem"

// Records live in pages of 128 rows, found from the ID in three steps: 32 roots, then two tables of 1024 pages.
// IDs are never reused, so no tombstone is needed: a row that is not live reads as Kind.None.

Row :: struct {
	revision:    u64,
	offset:      u64, // key, then payload, in the heap
	payload_len: u32,
	uses:        u32, // triples that have this record as their relation
	kind:        Kind,
	key_len:     u8,
	_:           [6]u8,
}
#assert(size_of(Row) == 32)

ROW_SHIFT :: 7
TABLE_SHIFT :: 10
ROW_PAGES :: 3 // the most pages one row change can ask for

Rows :: [1 << ROW_SHIFT]Row
Table :: [1 << TABLE_SHIFT]u32
#assert(size_of(Rows) == PAGE && size_of(Table) == PAGE)

row_get :: #force_inline proc "contextless" (p: ^Pool, st: ^State, id: Id) -> ^Row {
	i := u32(id)
	a := st.rows[i >> 27]
	if a == 0 { return nil }
	b := (^Table)(page_ptr(p, a))[(i >> 17) & 1023]
	if b == 0 { return nil }
	c := (^Table)(page_ptr(p, b))[(i >> 7) & 1023]
	if c == 0 { return nil }
	row := &(^Rows)(page_ptr(p, c))[i & 127]
	return row.kind == .None ? nil : row
}

@(private)
slot_writable :: proc(p: ^Pool, slot: ^u32, until: u64) -> u32 {
	if slot^ != 0 { slot^ = page_writable(p, slot^, until) } else {
		slot^ = page_new(p)
		mem.zero(page_ptr(p, slot^), PAGE)
	}
	return slot^
}

@(private)
row_writable :: proc(p: ^Pool, st: ^State, id: Id) -> ^Row {
	i := u32(id)
	a := slot_writable(p, &st.rows[i >> 27], st.revision)
	b := slot_writable(p, &(^Table)(page_ptr(p, a))[(i >> 17) & 1023], st.revision)
	c := slot_writable(p, &(^Table)(page_ptr(p, b))[(i >> 7) & 1023], st.revision)
	return &(^Rows)(page_ptr(p, c))[i & 127]
}

// Clears a row, and gives its page back when no live row is left on it.
@(private)
row_clear :: proc(p: ^Pool, st: ^State, id: Id) {
	row_writable(p, st, id)^ = {}
	i := u32(id)
	b := (^Table)(page_ptr(p, st.rows[i >> 27]))[(i >> 17) & 1023]
	slot := &(^Table)(page_ptr(p, b))[(i >> 7) & 1023]
	for &row in (^Rows)(page_ptr(p, slot^)) { if row.kind != .None { return } }
	page_drop(p, slot^, st.revision)
	slot^ = 0
}

// Walks the live records in ID order.
Row_Cursor :: struct { next: u64 }

rows_next :: proc "contextless" (p: ^Pool, st: ^State, c: ^Row_Cursor) -> (id: Id, row: ^Row) {
	for c.next <= u64(MAX_ID) {
		i := u32(c.next)
		a := st.rows[i >> 27]
		if a == 0 { c.next = (c.next >> 27 + 1) << 27; continue }
		b := (^Table)(page_ptr(p, a))[(i >> 17) & 1023]
		if b == 0 { c.next = (c.next >> 17 + 1) << 17; continue }
		leaf := (^Table)(page_ptr(p, b))[(i >> 7) & 1023]
		if leaf == 0 { c.next = (c.next >> 7 + 1) << 7; continue }
		c.next += 1
		row = &(^Rows)(page_ptr(p, leaf))[i & 127]
		if row.kind != .None { return Id(i), row }
	}
	return 0, nil
}

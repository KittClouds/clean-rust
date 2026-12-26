package holotheca_witness

import crystal "../crystal"

Fault :: enum u8 {
	None,
	Unresolved,        // the snapshot was released, or there was no memory to audit with
	Page_Reference,    // a page number out of range, or a page used twice
	Tree_Shape,        // wrong level, count or kind of page
	Tree_Order,        // keys not strictly rising, or outside the bounds of the page above
	Tree_Count,
	Row,               // a row that breaks the rules of SEMANTICS.md
	Record_Count,
	Record_Sum,        // some record or its bytes changed without a transaction
	Triple_Reference,  // names a record that is not live, or a relation that is not one
	Triple_Sum,
	Relation_Uses,
	Reverse_Index,     // differs from the one rebuilt from the forward set
	Key_Index,         // differs from the one rebuilt from the rows
	Duplicate_Key,
	Page_Leak,         // used pages do not add up
}

Audit :: struct {
	fault:                   Fault,
	records, triples, pages: u64,
}

@(private)
Walk :: struct {
	s:     ^crystal.Store,
	seen:  []u8, // one per page
	pages: u64,
	keys:  u64,
	last:  crystal.Key,
	any:   bool,
	fault: Fault,
}

@(private)
visit :: proc(w: ^Walk, page: u32) -> bool {
	if page == 0 || page >= w.s.pool.used || w.seen[page] != 0 { w.fault = .Page_Reference; return false }
	w.seen[page] = 1
	w.pages += 1
	return true
}

@(private)
below :: proc "contextless" (a, b: crystal.Key) -> bool { return a.hi < b.hi || (a.hi == b.hi && a.lo < b.lo) }

// Every key of the page has to be at or above `low` (if there is one) and below `high` (if there is one).
@(private)
walk_tree :: proc(w: ^Walk, page: u32, level: int, valued: bool, low, high: ^crystal.Key) -> bool {
	visit(w, page) or_return
	n := crystal.node(&w.s.pool, page)
	count := int(n.h.count)
	if int(n.h.level) != level || n.h.valued != (valued && level == 0) || count == 0 || count > n.cap { w.fault = .Tree_Shape; return false }
	for i in 0 ..< count {
		k := crystal.Key{n.hi[i], n.lo[i]}
		if n.child == nil {
			if (w.any && !below(w.last, k)) || (low != nil && below(k, low^)) || (high != nil && !below(k, high^)) { w.fault = .Tree_Order; return false }
			w.last, w.any = k, true
			w.keys += 1
			continue
		}
		if low != nil && i == 0 && below(k, low^) { w.fault = .Tree_Order; return false }
		to, following := high, crystal.Key{}
		if i + 1 < count {
			following = {n.hi[i + 1], n.lo[i + 1]}
			to = &following
			if !below(k, following) { w.fault = .Tree_Order; return false }
		}
		walk_tree(w, n.child[i], level - 1, valued, &k, to) or_return
	}
	return true
}

@(private)
walk_whole :: proc(w: ^Walk, t: crystal.Tree, valued: bool, expected: u64) -> bool {
	w.keys, w.any = 0, false
	if t.height > crystal.MAX_HEIGHT || (t.height == 0) != (t.page == 0) { w.fault = .Tree_Shape; return false }
	if t.height > 0 { walk_tree(w, t.page, int(t.height) - 1, valued, nil, nil) or_return }
	if w.keys != expected { w.fault = .Tree_Count; return false }
	return true
}

@(private)
walk_rows :: proc(w: ^Walk, st: ^crystal.State) -> bool {
	for a in st.rows {
		if a == 0 { continue }
		visit(w, a) or_return
		for b in (^crystal.Table)(crystal.page_ptr(&w.s.pool, a)) {
			if b == 0 { continue }
			visit(w, b) or_return
			for c in (^crystal.Table)(crystal.page_ptr(&w.s.pool, b)) { if c != 0 { visit(w, c) or_return } }
		}
	}
	return true
}

// Checks one pinned revision completely. It trusts the rows and the forward set only as far as their own sums, and
// rebuilds everything else from them. Time grows with the size of the store. Allocates while it runs.
audit :: proc(s: ^crystal.Store, snap: ^crystal.Snapshot) -> (a: Audit) {
	if !crystal.pinned(s, snap) { return {fault = .Unresolved} }
	st := &snap.state
	seen, e0 := make([]u8, s.pool.used)
	defer delete(seen)
	n := int(max(st.records, st.triples))
	items, e1 := make([]crystal.Entry, n)
	defer delete(items)
	scratch, e2 := make([]crystal.Entry, n)
	defer delete(scratch)
	if e0 != nil || e1 != nil || e2 != nil { return {fault = .Unresolved} }

	w := Walk{s = s, seen = seen}
	if !walk_rows(&w, st) || !walk_whole(&w, st.forward, true, st.triples) || !walk_whole(&w, st.reverse, false, st.triples) || !walk_whole(&w, st.keys, false, st.records) {
		return {fault = w.fault}
	}
	a = {records = st.records, triples = st.triples, pages = w.pages}

	uses: map[Id]u32
	defer delete(uses)
	records, record_sum, heap_live: u64
	rows: crystal.Row_Cursor
	for {
		id, row := crystal.rows_next(&s.pool, st, &rows)
		if row == nil { break }
		bytes := u64(row.key_len) + u64(row.payload_len)
		if id == 0 || u32(id) > st.issued || (row.kind != .Entity && row.kind != .Relation) || row.key_len == 0 || row.payload_len > crystal.MAX_PAYLOAD ||
		   row.revision == 0 || row.revision > st.revision || row.offset > st.heap_top || bytes > st.heap_top - row.offset || (row.kind == .Entity && row.uses != 0) {
			a.fault = .Row
			return
		}
		records += 1
		heap_live += bytes
		record_sum += crystal.record_hash(id, row.kind, row.revision, crystal.row_key(s, row), crystal.row_payload(s, row))
	}
	if records != st.records { a.fault = .Record_Count; return }
	if record_sum != st.record_sum || heap_live != st.heap_live { a.fault = .Record_Sum; return }

	triple_sum: u64
	c := crystal.triples_begin(s, st)
	for {
		t, born, ok := crystal.triples_next(&c)
		if !ok { break }
		relation := crystal.row_get(&s.pool, st, t.r)
		if relation == nil || relation.kind != .Relation || crystal.row_get(&s.pool, st, t.s) == nil || crystal.row_get(&s.pool, st, t.o) == nil || born == 0 || born > st.revision {
			a.fault = .Triple_Reference
			return
		}
		uses[t.r] += 1
		triple_sum += crystal.triple_hash(t.s, t.r, t.o, born)
	}
	if triple_sum != st.triple_sum { a.fault = .Triple_Sum; return }
	rows = {}
	for {
		id, row := crystal.rows_next(&s.pool, st, &rows)
		if row == nil { break }
		if row.uses != uses[id] { a.fault = .Relation_Uses; return }
	}

	if !same(s, st.reverse, crystal.derive_reverse(s, st, items[:st.triples], scratch[:st.triples])) { a.fault = .Reverse_Index; return }
	keys := crystal.derive_keys(s, st, items[:st.records], scratch[:st.records])
	if !same(s, st.keys, keys) { a.fault = .Key_Index; return }
	for e, i in keys {
		for j := i + 1; j < len(keys) && keys[j].hi == e.hi; j += 1 {
			x, y := crystal.row_get(&s.pool, st, Id(e.lo)), crystal.row_get(&s.pool, st, Id(keys[j].lo))
			if string(crystal.row_key(s, x)) == string(crystal.row_key(s, y)) { a.fault = .Duplicate_Key; return }
		}
	}

	// With no other revision in use, every page is either reachable from this one or free.
	if !s.open && w.pages + s.pool.free.len + (s.pool.retired_len - s.pool.retired_head) < u64(s.pool.used) - 1 && only_pin(s, snap) { a.fault = .Page_Leak }
	for i in 0 ..< s.pool.free.len {
		page := ([^]u32)(s.pool.free.items.base)[i]
		if page == 0 || page >= s.pool.used || seen[page] != 0 { a.fault = .Page_Reference; return }
		seen[page] = 1
	}
	return
}

@(private)
only_pin :: proc(s: ^crystal.Store, snap: ^crystal.Snapshot) -> bool {
	for p, i in s.pins { if p != 0 && i != snap.slot { return false } }
	return snap.state.revision == s.committed.revision
}

// Whether a maintained index holds exactly the rebuilt entries, in order.
@(private)
same :: proc(s: ^crystal.Store, t: crystal.Tree, want: []crystal.Entry) -> bool {
	c := crystal.cursor_at(&s.pool, t, {})
	at := 0
	for {
		n, from, to, ok := crystal.cursor_run(&c)
		if !ok { return at == len(want) }
		if to - from > len(want) - at { return false }
		for i in from ..< to {
			if n.hi[i] != want[at].hi || n.lo[i] != want[at].lo { return false }
			at += 1
		}
	}
}

// Audits the committed revision.
audit_committed :: proc(s: ^crystal.Store) -> Audit {
	snap, status := crystal.pin(s)
	if status != .Ok { return {fault = .Unresolved} }
	defer crystal.unpin(s, &snap)
	return audit(s, &snap)
}

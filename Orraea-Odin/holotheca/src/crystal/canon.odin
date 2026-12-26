package holotheca_crystal

import "core:crypto/sha2"
import "core:mem"

// The canonical state: the bytes SEMANTICS.md hashes. The same bytes are the body of a snapshot file, so a state digest
// covers exactly what a snapshot stores, and nothing about pages, hashes or indexes leaks into either.

STATE_MAGIC :: "HOLOST01"
STATE_HEADER :: 40
RECORD_HEADER :: 20
TRIPLE_BYTES :: 20

Sink :: #type proc(user: rawptr, bytes: []u8) -> bool

@(private)
Buffer :: struct {
	sink: Sink,
	user: rawptr,
	len:  int,
	ok:   bool,
	data: [1 << 15]u8,
}

@(private)
flush :: proc(b: ^Buffer) {
	if b.len > 0 && b.ok { b.ok = b.sink(b.user, b.data[:b.len]) }
	b.len = 0
}
@(private)
take :: proc(b: ^Buffer, n: int) -> []u8 {
	if b.len + n > len(b.data) { flush(b) }
	b.len += n
	return b.data[b.len - n:b.len]
}
@(private)
pass :: proc(b: ^Buffer, bytes: []u8) {
	if len(bytes) <= len(b.data) { copy(take(b, len(bytes)), bytes); return }
	flush(b)
	if b.ok { b.ok = b.sink(b.user, bytes) }
}

canonical_size :: proc "contextless" (st: ^State) -> u64 { return STATE_HEADER + RECORD_HEADER * st.records + st.heap_live + TRIPLE_BYTES * st.triples }

canonical_write :: proc(s: ^Store, st: ^State, sink: Sink, user: rawptr) -> bool {
	b: Buffer = ---
	b.sink, b.user, b.len, b.ok = sink, user, 0, true
	h := take(&b, STATE_HEADER)
	copy(h, STATE_MAGIC)
	put64(h, 8, st.revision)
	put32(h, 16, st.issued)
	put32(h, 20, 0)
	put64(h, 24, st.records)
	put64(h, 32, st.triples)
	rows: Row_Cursor
	for {
		id, row := rows_next(&s.pool, st, &rows)
		if row == nil { break }
		r := take(&b, RECORD_HEADER)
		put32(r, 0, u32(id))
		put32(r, 4, row.payload_len)
		put64(r, 8, row.revision)
		r[16], r[17], r[18], r[19] = u8(row.kind), row.key_len, 0, 0
		pass(&b, row_key(s, row))
		pass(&b, row_payload(s, row))
	}
	c := triples_begin(s, st)
	for {
		t, born, ok := triples_next(&c)
		if !ok { break }
		r := take(&b, TRIPLE_BYTES)
		put32(r, 0, u32(t.s))
		put32(r, 4, u32(t.r))
		put32(r, 8, u32(t.o))
		put64(r, 12, born)
	}
	flush(&b)
	return b.ok
}

state_digest :: proc(s: ^Store, st: ^State) -> (sum: [32]u8) {
	h: sha2.Context_256
	sha2.init_256(&h)
	canonical_write(s, st, proc(user: rawptr, bytes: []u8) -> bool { sha2.update((^sha2.Context_256)(user), bytes); return true }, &h)
	sha2.final(&h, sum[:])
	return
}

// Fills an empty store from canonical bytes. Every rule of SEMANTICS.md is checked again: a snapshot whose checksums are
// right can still have been written by something that is wrong.
canonical_load :: proc(s: ^Store, body: []u8) -> Status {
	if s.open || s.committed.revision != 0 || s.issued != 0 { return .Invalid }
	if len(body) < STATE_HEADER || string(body[:8]) != STATE_MAGIC || get32(body, 20) != 0 { return .Corrupt }
	st: State
	st.revision, st.issued = get64(body, 8), get32(body, 16)
	records, triples := get64(body, 24), get64(body, 32)
	if st.issued > MAX_ID || records > u64(st.issued) || triples > u64(MAX_ID) || (st.revision == 0 && (st.issued != 0)) { return .Corrupt }
	if records > s.config.max_records || triples > s.config.max_triples || st.issued > s.config.max_ids { return .Capacity }
	begin(s)
	defer if s.open { rollback(s) }
	at := STATE_HEADER
	last: u32
	for _ in 0 ..< records {
		if len(body) - at < RECORD_HEADER { return .Corrupt }
		h := body[at:][:RECORD_HEADER]
		at += RECORD_HEADER
		id, payload_len, revision, kind, key_len := get32(h, 0), int(get32(h, 4)), get64(h, 8), h[16], int(h[17])
		if id <= last || id > st.issued || revision == 0 || revision > st.revision || kind < 1 || kind > 2 || key_len == 0 || h[18] | h[19] != 0 { return .Corrupt }
		if payload_len > MAX_PAYLOAD || len(body) - at < key_len + payload_len { return .Corrupt }
		key, payload := body[at:][:key_len], body[at + key_len:][:payload_len]
		at += key_len + payload_len
		last = id
		bytes := u64(key_len + payload_len)
		if !pool_can(&s.pool, OP_PAGES) || !region_need(&s.heap, s.working.heap_top + bytes) { return .Capacity }
		offset := heap_put(s, key, payload)
		row_writable(&s.pool, &s.working, Id(id))^ = {revision = revision, offset = offset, payload_len = u32(payload_len), kind = Kind(kind), key_len = u8(key_len)}
		s.working.heap_live += bytes
		s.working.record_sum += record_hash(Id(id), Kind(kind), revision, key, payload)
	}
	if u64(len(body) - at) != triples * TRIPLE_BYTES { return .Corrupt }
	b := Tree_Builder{pool = &s.pool, valued = true}
	prev: Key
	relation: ^Row
	head: u64
	for _ in 0 ..< triples {
		h := body[at:][:TRIPLE_BYTES]
		at += TRIPLE_BYTES
		t := Triple{Id(get32(h, 0)), Id(get32(h, 4)), Id(get32(h, 8))}
		born := get64(h, 12)
		k := forward_key(t)
		if k.hi < prev.hi || (k.hi == prev.hi && k.lo <= prev.lo) || born == 0 || born > st.revision { return .Corrupt }
		if k.hi != head || relation == nil {
			head = k.hi
			relation = row_get(&s.pool, &s.working, t.r)
			if relation == nil || relation.kind != .Relation || row_get(&s.pool, &s.working, t.s) == nil { return .Corrupt }
		}
		if row_get(&s.pool, &s.working, t.o) == nil { return .Corrupt }
		prev = k
		relation.uses += 1 // the row page was written in this transaction
		s.working.triple_sum += triple_hash(t.s, t.r, t.o, born)
		if !builder_add(&b, k, born) { return .Capacity }
	}
	s.working.forward = builder_done(&b)
	s.working.revision, s.working.records, s.working.triples = st.revision, records, triples
	rebuild_working(s) or_return
	s.issued = st.issued
	s.log_ops = 1
	publish(s)
	return .Ok
}

Entry :: struct { hi: u64, lo: u32, _: u32 }

// Sorts by hi and keeps the order of equal ones: eight counting passes, minus those where one digit covers everything.
sort_by_hi :: proc(items, scratch: []Entry) -> []Entry {
	from, to := items, scratch
	counts: [8][256]u32
	for e in from { for d in 0 ..< 8 { counts[d][u8(e.hi >> uint(d * 8))] += 1 } }
	for d in 0 ..< 8 {
		if len(from) == 0 || int(counts[d][u8(from[0].hi >> uint(d * 8))]) == len(from) { continue }
		sum: u32
		for &c in counts[d] { c, sum = sum, sum + c }
		for e in from {
			c := &counts[d][u8(e.hi >> uint(d * 8))]
			to[c^] = e
			c^ += 1
		}
		from, to = to, from
	}
	return from
}

// The reverse index and the key index, computed from nothing but rows and the forward set.
derive_reverse :: proc(s: ^Store, st: ^State, items, scratch: []Entry) -> []Entry {
	c := triples_begin(s, st)
	n := 0
	for {
		t, _, ok := triples_next(&c)
		if !ok || n == len(items) { break }
		k := reverse_key(t)
		items[n] = {hi = k.hi, lo = k.lo}
		n += 1
	}
	return sort_by_hi(items[:n], scratch[:n]) // subjects already rise within one (object, relation)
}

derive_keys :: proc(s: ^Store, st: ^State, items, scratch: []Entry) -> []Entry {
	c: Row_Cursor
	n := 0
	for {
		id, row := rows_next(&s.pool, st, &c)
		if row == nil || n == len(items) { break }
		items[n] = {hi = key_hash(s, row_key(s, row)), lo = u32(id)}
		n += 1
	}
	return sort_by_hi(items[:n], scratch[:n])
}

@(private)
rebuild_working :: proc(s: ^Store) -> Status {
	st := &s.working
	n := int(max(st.records, st.triples))
	items, e1 := make([]Entry, n, context.allocator)
	defer delete(items)
	scratch, e2 := make([]Entry, n, context.allocator)
	defer delete(scratch)
	if e1 != nil || e2 != nil { return .Capacity }
	keys := derive_keys(s, st, items[:st.records], scratch[:st.records])
	for i in 0 ..< len(keys) { // equal hashes sit together: every pair of them must have different keys
		for j := i + 1; j < len(keys) && keys[j].hi == keys[i].hi; j += 1 {
			a, b := row_get(&s.pool, st, Id(keys[i].lo)), row_get(&s.pool, st, Id(keys[j].lo))
			if mem.compare(row_key(s, a), row_key(s, b)) == 0 { return .Corrupt }
		}
	}
	st.keys = build(s, keys) or_return
	st.reverse = build(s, derive_reverse(s, st, items[:st.triples], scratch[:st.triples])) or_return
	return .Ok
}

@(private)
build :: proc(s: ^Store, items: []Entry) -> (t: Tree, status: Status) {
	b := Tree_Builder{pool = &s.pool}
	for e in items { if !builder_add(&b, {e.hi, e.lo}, 0) { return {}, .Capacity } }
	return builder_done(&b), .Ok
}

// Replaces the reverse and key indexes of the committed state with fresh ones. The revision stays the same, because
// nothing a reader can ask about changes.
rebuild_indexes :: proc(s: ^Store) -> Status {
	if s.open { return .Transaction_Open }
	for used in s.pins { if used != 0 { return .Pinned } }
	begin(s)
	s.working.revision = s.committed.revision
	old := [2]Tree{s.committed.reverse, s.committed.keys}
	if status := rebuild_working(s); status != .Ok { rollback(s); return status }
	s.log_ops = 1
	issued := s.committed.issued
	publish(s)
	s.committed.issued = issued
	for t in old { tree_free(&s.pool, t) }
	return .Ok
}

// Only for a tree no state refers to any more.
@(private)
tree_free :: proc(p: ^Pool, t: Tree) {
	if t.height == 0 { return }
	n := node(p, t.page)
	if n.child != nil { for i in 0 ..< int(n.h.count) { tree_free(p, {n.child[i], t.height - 1}) } }
	stack_push(&p.free, t.page)
}

// ---- replay

// Applies the log of one transaction to an open one. Each step must succeed exactly as it did when it was written.
replay :: proc(s: ^Store, log: []u8, ops: u32) -> Status {
	if !s.open { return .No_Transaction }
	at := 0
	word :: #force_inline proc "contextless" (log: []u8, at, i: int) -> u32 { return get32(log, at + 4 + 4 * i) }
	for _ in 0 ..< ops {
		left := len(log) - at
		if left < 8 { return .Corrupt }
		op, kind, key_len := log[at], log[at + 1], int(log[at + 2])
		if log[at + 3] != 0 || (op != LOG_INSERT && (kind != 0 || key_len != 0)) { return .Corrupt }
		id := Id(word(log, at, 0))
		status := Status.Corrupt
		switch op {
		case LOG_INSERT:
			if left < 12 || left - 12 < key_len + int(word(log, at, 1)) || kind < 1 || kind > 2 || u32(id) <= s.issued || u32(id) > MAX_ID { return .Corrupt }
			key := log[at + 12:][:key_len]
			payload := log[at + 12 + key_len:][:word(log, at, 1)]
			if u32(id) > s.config.max_ids { return .Capacity }
			s.issued = u32(id) - 1 // IDs that rolled-back transactions used up
			_, status = insert_record(s, Kind(kind), key, payload)
			at += 12 + key_len + len(payload)
		case LOG_UPDATE:
			if left < 12 || left - 12 < int(word(log, at, 1)) { return .Corrupt }
			payload := log[at + 12:][:word(log, at, 1)]
			status = update_record(s, id, payload)
			at += 12 + len(payload)
		case LOG_DELETE:
			status = delete_record(s, id)
			at += 8
		case LOG_ADD, LOG_REMOVE:
			if left < 16 { return .Corrupt }
			t := Triple{id, Id(word(log, at, 1)), Id(word(log, at, 2))}
			status = op == LOG_ADD ? insert_triple(s, t) : delete_triple(s, t)
			at += 16
		}
		if status != .Ok { return status == .Capacity ? .Capacity : .Corrupt }
	}
	return at == len(log) ? .Ok : .Corrupt
}

// The count of issued IDs a journal frame carries: it can be ahead of the last insert.
issued_restore :: proc(s: ^Store, issued: u32) -> Status {
	if issued < s.issued || issued > MAX_ID { return .Corrupt }
	if issued > s.config.max_ids { return .Capacity }
	s.issued = issued
	return .Ok
}

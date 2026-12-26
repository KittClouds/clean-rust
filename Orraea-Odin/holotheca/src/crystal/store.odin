package holotheca_crystal

import "base:runtime"
import "core:mem"

store_open :: proc(s: ^Store, config := DEFAULT_CONFIG) -> Status {
	s^ = {config = config}
	if config.max_ids > MAX_ID || config.max_records > u64(MAX_ID) || config.max_triples > u64(MAX_ID) || config.max_pages < 2 { return .Invalid }
	if !pool_open(&s.pool, config.max_pages) || !region_open(&s.heap, config.max_heap) || !region_open(&s.log, config.max_log) {
		store_close(s)
		return .Capacity
	}
	return .Ok
}

store_close :: proc(s: ^Store) {
	pool_close(&s.pool)
	region_close(&s.heap)
	region_close(&s.log)
	s^ = {}
}

// What a reader outside WITNESS sees: its own changes inside a transaction, the committed state otherwise.
view :: #force_inline proc "contextless" (s: ^Store) -> ^State { return s.open ? &s.working : &s.committed }

// ---- transactions

begin :: proc(s: ^Store) -> Status {
	if s.open { return .Transaction_Open }
	s.working = s.committed
	s.working.revision += 1
	s.pool.epoch += 1
	s.log_len, s.log_ops = 0, 0
	s.open = true
	return .Ok
}

// For a store that lives only in memory. A database on disk writes its journal first and then calls publish.
commit :: proc(s: ^Store) -> (revision: u64, status: Status) {
	if s.managed { return s.committed.revision, .Managed }
	if !s.open { return s.committed.revision, .No_Transaction }
	return publish(s)
}

publish :: proc(s: ^Store) -> (revision: u64, status: Status) {
	if s.log_ops == 0 {
		rollback(s)
		return s.committed.revision, .Unchanged
	}
	p := &s.pool
	s.working.issued = s.issued
	s.committed = s.working
	s.open = false
	for i in 0 ..< p.spare.len { stack_push(&p.free, ([^]u32)(p.spare.items.base)[i]) }
	p.spare.len, p.fresh.len = 0, 0
	p.epoch += 1 // from here on every page of this revision is read only
	reclaim(s)
	return s.committed.revision, .Ok
}

rollback :: proc(s: ^Store) -> Status {
	if !s.open { return .No_Transaction }
	p := &s.pool
	for i in 0 ..< p.fresh.len { stack_push(&p.free, ([^]u32)(p.fresh.items.base)[i]) }
	p.fresh.len, p.spare.len = 0, 0
	for p.retired_len > p.retired_head && ([^]Retired)(p.retired.base)[p.retired_len - 1].until > s.committed.revision { p.retired_len -= 1 }
	p.epoch += 1
	s.open, s.log_len, s.log_ops = false, 0, 0
	return .Ok
}

@(private)
reclaim :: proc(s: ^Store) {
	oldest := s.committed.revision
	for pin in s.pins { if pin != 0 { oldest = min(oldest, pin - 1) } }
	pool_reclaim(&s.pool, oldest)
}

// ---- snapshots: a revision that stays readable while later transactions run

Snapshot :: struct {
	state:  State,
	slot:   int,
	serial: u64,
}

pin :: proc(s: ^Store) -> (snap: Snapshot, status: Status) {
	for &used, i in s.pins {
		if used != 0 { continue }
		used = s.committed.revision + 1
		s.pin_serial[i] += 1
		return {s.committed, i, s.pin_serial[i]}, .Ok
	}
	return {}, .Capacity
}

// False once the snapshot was released: its pages may hold something else by now.
pinned :: proc "contextless" (s: ^Store, snap: ^Snapshot) -> bool {
	return snap.serial != 0 && snap.slot >= 0 && snap.slot < MAX_PINS && s.pin_serial[snap.slot] == snap.serial && s.pins[snap.slot] == snap.state.revision + 1
}

unpin :: proc(s: ^Store, snap: ^Snapshot) {
	if pinned(s, snap) {
		s.pins[snap.slot] = 0
		reclaim(s)
	}
	snap^ = {}
}

// ---- checks shared by reads and writes

id_check :: #force_inline proc "contextless" (s: ^Store, st: ^State, id: Id) -> (row: ^Row, status: Status) {
	if id == 0 { return nil, .Invalid }
	if u32(id) > s.issued { return nil, .Unknown }
	row = row_get(&s.pool, st, id)
	return row, row == nil ? .Retired : .Ok
}

@(private)
triple_check :: proc "contextless" (s: ^Store, st: ^State, a, r, b: Id) -> Status {
	_ = id_check(s, st, a) or_return
	relation := id_check(s, st, r) or_return
	_ = id_check(s, st, b) or_return
	return relation.kind == .Relation ? .Ok : .Wrong_Kind
}

forward_key :: #force_inline proc "contextless" (t: Triple) -> Key { return {u64(t.s) << 32 | u64(t.r), u32(t.o)} }
reverse_key :: #force_inline proc "contextless" (t: Triple) -> Key { return {u64(t.o) << 32 | u64(t.r), u32(t.s)} }

row_key :: #force_inline proc "contextless" (s: ^Store, row: ^Row) -> []u8 { return s.heap.base[row.offset:][:row.key_len] }
row_payload :: #force_inline proc "contextless" (s: ^Store, row: ^Row) -> []u8 { return s.heap.base[row.offset + u64(row.key_len):][:row.payload_len] }

key_hash :: #force_inline proc "contextless" (s: ^Store, key: []u8) -> u64 { return hash_bytes(key) & s.config.key_hash_mask }

// Every live record whose key has this hash is compared byte for byte.
key_find :: proc "contextless" (s: ^Store, st: ^State, key: []u8) -> Id {
	h := key_hash(s, key)
	c := cursor_at(&s.pool, st.keys, {h, 0})
	for {
		n, from, to, ok := cursor_run(&c)
		if !ok { return 0 }
		for i in from ..< to {
			if n.hi[i] != h { return 0 }
			row := row_get(&s.pool, st, Id(n.lo[i]))
			if row != nil && mem.compare(row_key(s, row), key) == 0 { return Id(n.lo[i]) }
		}
	}
}

// Whether any triple has this record as its subject, relation or object.
@(private)
mentioned :: proc "contextless" (s: ^Store, st: ^State, id: Id, row: ^Row) -> bool {
	if row.uses != 0 { return true }
	for t in ([2]Tree{st.forward, st.reverse}) {
		c := cursor_at(&s.pool, t, {u64(id) << 32, 0})
		n, from, _, ok := cursor_run(&c)
		if ok && n.hi[from] >> 32 == u64(id) { return true }
	}
	return false
}

// ---- mutations. Each one checks everything first, asks for all the room it could need, and then cannot fail.

LOG_INSERT, LOG_UPDATE, LOG_DELETE, LOG_ADD, LOG_REMOVE :: u8(1), u8(2), u8(3), u8(4), u8(5)

OP_PAGES :: 2 * TREE_PAGES + ROW_PAGES

@(private)
room :: proc(s: ^Store, heap_bytes, log_bytes: u64) -> bool {
	return pool_can(&s.pool, OP_PAGES) && region_need(&s.heap, s.working.heap_top + heap_bytes) && region_need(&s.log, s.log_len + log_bytes)
}

@(private)
log_put :: proc(s: ^Store, op, kind, key_len: u8, words: []u32, parts: ..[]u8) {
	out := s.log.base[s.log_len:]
	out[0], out[1], out[2], out[3] = op, kind, key_len, 0
	at := 4
	for w in words { put32(out[at:][:4], 0, w); at += 4 }
	for part in parts { runtime.mem_copy_non_overlapping(&out[at], raw_data(part), len(part)); at += len(part) }
	s.log_len += u64(at)
	s.log_ops += 1
}

@(private)
heap_put :: proc(s: ^Store, key, payload: []u8) -> u64 {
	st := &s.working
	at := st.heap_top
	runtime.mem_copy_non_overlapping(&s.heap.base[at], raw_data(key), len(key))
	runtime.mem_copy_non_overlapping(&s.heap.base[at + u64(len(key))], raw_data(payload), len(payload))
	st.heap_top += u64(len(key) + len(payload))
	return at
}

@(private)
insert_checked :: proc(s: ^Store, kind: Kind, key, payload: []u8) -> (id: Id, status: Status) {
	st := &s.working
	bytes := u64(len(key) + len(payload))
	if st.records >= s.config.max_records || s.issued >= s.config.max_ids || !room(s, bytes, bytes + 12) { return 0, .Capacity }
	s.issued += 1
	id = Id(s.issued)
	offset := heap_put(s, key, payload)
	row_writable(&s.pool, st, id)^ = {revision = st.revision, offset = offset, payload_len = u32(len(payload)), kind = kind, key_len = u8(len(key))}
	tree_insert(&s.pool, &st.keys, {key_hash(s, key), u32(id)}, 0, false, st.revision)
	st.records += 1
	st.heap_live += bytes
	st.record_sum += record_hash(id, kind, st.revision, key, payload)
	log_put(s, LOG_INSERT, u8(kind), u8(len(key)), {u32(id), u32(len(payload))}, key, payload)
	return id, .Ok
}

@(private)
record_args :: proc(s: ^Store, kind: Kind, key, payload: []u8) -> Status {
	if !s.open { return .No_Transaction }
	if (kind != .Entity && kind != .Relation) || len(key) == 0 || len(key) > MAX_KEY { return .Invalid }
	return len(payload) > MAX_PAYLOAD ? .Too_Large : .Ok
}

insert_record :: proc(s: ^Store, kind: Kind, key, payload: []u8) -> (id: Id, status: Status) {
	record_args(s, kind, key, payload) or_return
	if held := key_find(s, &s.working, key); held != 0 { return held, .Exists }
	return insert_checked(s, kind, key, payload)
}

@(private)
update_checked :: proc(s: ^Store, id: Id, payload: []u8) -> Status {
	st := &s.working
	old := row_get(&s.pool, st, id)^
	was := row_payload(s, &old)
	if mem.compare(was, payload) == 0 { return .Unchanged }
	key := row_key(s, &old)
	bytes := u64(len(key) + len(payload))
	if !room(s, bytes, u64(len(payload)) + 12) { return .Capacity }
	st.record_sum += record_hash(id, old.kind, st.revision, key, payload) - record_hash(id, old.kind, old.revision, key, was)
	offset := heap_put(s, key, payload)
	row := row_writable(&s.pool, st, id)
	row.revision, row.offset, row.payload_len = st.revision, offset, u32(len(payload))
	st.heap_live += u64(len(payload)) - u64(old.payload_len)
	log_put(s, LOG_UPDATE, 0, 0, {u32(id), u32(len(payload))}, payload)
	return .Ok
}

// expected is the revision the caller last saw, or 0 for any.
update_record :: proc(s: ^Store, id: Id, payload: []u8, expected: u64 = 0) -> Status {
	if !s.open { return .No_Transaction }
	if len(payload) > MAX_PAYLOAD { return .Too_Large }
	row := id_check(s, &s.working, id) or_return
	if expected != 0 && expected != row.revision { return .Stale }
	return update_checked(s, id, payload)
}

upsert_record :: proc(s: ^Store, kind: Kind, key, payload: []u8) -> (id: Id, inserted: bool, status: Status) {
	record_args(s, kind, key, payload) or_return
	id = key_find(s, &s.working, key)
	if id == 0 {
		id, status = insert_checked(s, kind, key, payload)
		return id, status == .Ok, status
	}
	if row_get(&s.pool, &s.working, id).kind != kind { return id, false, .Wrong_Kind }
	return id, false, update_checked(s, id, payload)
}

delete_record :: proc(s: ^Store, id: Id, expected: u64 = 0) -> Status {
	if !s.open { return .No_Transaction }
	st := &s.working
	row := id_check(s, st, id) or_return
	if expected != 0 && expected != row.revision { return .Stale }
	if mentioned(s, st, id, row) { return .In_Use }
	if !room(s, 0, 8) { return .Capacity }
	old := row^
	key := row_key(s, &old)
	st.record_sum -= record_hash(id, old.kind, old.revision, key, row_payload(s, &old))
	tree_delete(&s.pool, &st.keys, {key_hash(s, key), u32(id)}, st.revision)
	row_clear(&s.pool, st, id)
	st.records -= 1
	st.heap_live -= u64(old.key_len) + u64(old.payload_len)
	log_put(s, LOG_DELETE, 0, 0, {u32(id)})
	return .Ok
}

insert_triple :: proc(s: ^Store, t: Triple) -> Status {
	if !s.open { return .No_Transaction }
	st := &s.working
	triple_check(s, st, t.s, t.r, t.o) or_return
	if _, found := tree_get(&s.pool, st.forward, forward_key(t)); found { return .Exists }
	if st.triples >= s.config.max_triples || !room(s, 0, 16) { return .Capacity }
	tree_insert(&s.pool, &st.forward, forward_key(t), st.revision, true, st.revision)
	tree_insert(&s.pool, &st.reverse, reverse_key(t), 0, false, st.revision)
	row_writable(&s.pool, st, t.r).uses += 1
	st.triples += 1
	st.triple_sum += triple_hash(t.s, t.r, t.o, st.revision)
	log_put(s, LOG_ADD, 0, 0, {u32(t.s), u32(t.r), u32(t.o)})
	return .Ok
}

delete_triple :: proc(s: ^Store, t: Triple) -> Status {
	if !s.open { return .No_Transaction }
	st := &s.working
	triple_check(s, st, t.s, t.r, t.o) or_return
	born, found := tree_get(&s.pool, st.forward, forward_key(t))
	if !found { return .Absent }
	if !room(s, 0, 16) { return .Capacity }
	tree_delete(&s.pool, &st.forward, forward_key(t), st.revision)
	tree_delete(&s.pool, &st.reverse, reverse_key(t), st.revision)
	row_writable(&s.pool, st, t.r).uses -= 1
	st.triples -= 1
	st.triple_sum -= triple_hash(t.s, t.r, t.o, born)
	log_put(s, LOG_REMOVE, 0, 0, {u32(t.s), u32(t.r), u32(t.o)})
	return .Ok
}

// ---- reads

get_record :: proc "contextless" (s: ^Store, id: Id) -> (rec: Record, status: Status) {
	row := id_check(s, view(s), id) or_return
	return {id, row.kind, row.revision, row_key(s, row), row_payload(s, row)}, .Ok
}

find_record :: proc "contextless" (s: ^Store, key: []u8) -> (Id, Status) {
	if len(key) == 0 || len(key) > MAX_KEY { return 0, .Invalid }
	id := key_find(s, view(s), key)
	return id, id == 0 ? .Absent : .Ok
}

has_triple :: proc "contextless" (s: ^Store, t: Triple) -> (born: u64, status: Status) {
	st := view(s)
	triple_check(s, st, t.s, t.r, t.o) or_return
	found: bool
	born, found = tree_get(&s.pool, st.forward, forward_key(t))
	return born, found ? .Ok : .Absent
}

// Everything filed under hi, in rising order. total counts all of it, even what did not fit in out.
list :: proc "contextless" (p: ^Pool, t: Tree, hi: u64, out: []Id) -> (total: u64) {
	c := cursor_at(p, t, {hi, 0})
	for {
		n, from, to, ok := cursor_run(&c)
		if !ok || n.hi[from] != hi { return }
		end := n.hi[to - 1] == hi ? to : upper(n.hi, n.lo, to, {hi, max(u32)})
		if total < u64(len(out)) {
			take := min(end - from, len(out) - int(total))
			runtime.mem_copy_non_overlapping(&out[total], &n.lo[from], take * size_of(Id))
		}
		total += u64(end - from)
		if end < to { return }
	}
}

// Too_Large means out was too short: it holds the first len(out) of total.
forward :: proc "contextless" (s: ^Store, subject, relation: Id, out: []Id) -> (total: u64, status: Status) {
	return neighbours(s, subject, relation, view(s).forward, out)
}
reverse :: proc "contextless" (s: ^Store, object, relation: Id, out: []Id) -> (total: u64, status: Status) {
	return neighbours(s, object, relation, view(s).reverse, out)
}

@(private)
neighbours :: proc "contextless" (s: ^Store, end, relation: Id, t: Tree, out: []Id) -> (total: u64, status: Status) {
	st := view(s)
	_ = id_check(s, st, end) or_return
	r := id_check(s, st, relation) or_return
	if r.kind != .Relation { return 0, .Wrong_Kind }
	total = list(&s.pool, t, u64(end) << 32 | u64(relation), out)
	return total, total > u64(len(out)) ? .Too_Large : .Ok
}

// Walks all triples in (s, r, o) order.
Triple_Cursor :: struct { c: Cursor, n: Node, from, to: int }

triples_begin :: proc "contextless" (s: ^Store, st: ^State) -> Triple_Cursor { return {c = cursor_at(&s.pool, st.forward, {})} }

triples_next :: proc "contextless" (c: ^Triple_Cursor) -> (t: Triple, born: u64, ok: bool) {
	if c.from == c.to { c.n, c.from, c.to = cursor_run(&c.c) or_return }
	i := c.from
	c.from += 1
	return {Id(c.n.hi[i] >> 32), Id(u32(c.n.hi[i])), Id(c.n.lo[i])}, c.n.val[i], true
}

// ---- upkeep

// Rewrites keys and payloads without the bytes that updates and deletes left behind. It moves what records point to, so
// nobody may hold a snapshot. Needs room for both copies while it runs.
compact :: proc(s: ^Store) -> Status {
	if s.open { return .Transaction_Open }
	for used in s.pins { if used != 0 { return .Pinned } }
	st := &s.committed
	next: Region
	if !region_open(&next, s.config.max_heap) { return .Capacity }
	if !region_need(&next, st.heap_live) { region_close(&next); return .Capacity }
	at: u64
	c: Row_Cursor
	for {
		_, row := rows_next(&s.pool, st, &c)
		if row == nil { break }
		bytes := u64(row.key_len) + u64(row.payload_len)
		runtime.mem_copy_non_overlapping(&next.base[at], &s.heap.base[row.offset], int(bytes))
		row.offset = at
		at += bytes
	}
	region_close(&s.heap)
	s.heap = next
	st.heap_top = at
	return .Ok
}

Memory :: struct { pages, heap, log, live_pages: u64 } // bytes backed by real memory; live_pages is the used part of pages

memory :: proc(s: ^Store) -> Memory {
	return {pool_bytes(&s.pool), s.heap.committed, s.log.committed, pool_live(&s.pool) << PAGE_SHIFT}
}

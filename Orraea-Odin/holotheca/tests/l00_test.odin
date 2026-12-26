package holotheca_tests

import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:testing"
import chronicle "../src/chronicle"
import crystal "../src/crystal"
import witness "../src/witness"

T :: testing.T
Id :: crystal.Id
Triple :: crystal.Triple

Rng :: struct { s: u64 }
next :: proc(r: ^Rng) -> u64 { r.s += 0x9E37_79B9_7F4A_7C15; return crystal.mix64(r.s) }
below :: proc(r: ^Rng, n: int) -> int { return int(next(r) % u64(n)) }

SMALL :: crystal.Config{max_records = 1 << 20, max_triples = 1 << 22, max_ids = 1 << 20, max_pages = 1 << 16, max_heap = 1 << 28, max_log = 1 << 28, key_hash_mask = ~u64(0)}

name :: proc(n: int, buf: []u8) -> []u8 { return transmute([]u8)fmt.bprintf(buf, "record-%d", n) }

// `entities` entity records and then `relations` relation records, in one commit.
fill :: proc(s: ^crystal.Store, entities, relations: int) {
	crystal.begin(s)
	buf: [32]u8
	for i in 0 ..< entities + relations { crystal.insert_record(s, i < entities ? .Entity : .Relation, name(i, buf[:]), {1, 2, 3}) }
	crystal.commit(s)
}

sound :: proc(t: ^T, s: ^crystal.Store, loc := #caller_location) {
	a := witness.audit_committed(s)
	testing.expectf(t, a.fault == .None, "audit: %v", a, loc = loc)
	testing.expect_value(t, a.pages, crystal.pool_live(&s.pool), loc = loc)
}

digest :: proc(s: ^crystal.Store) -> [32]u8 { return crystal.state_digest(s, &s.committed) }

// The index against a hash map, at a size where the trees are three levels deep: grow, churn, shrink to nothing, grow again.
@(test)
graph_matches_map :: proc(t: ^T) {
	s: crystal.Store
	crystal.store_open(&s, SMALL)
	defer crystal.store_close(&s)
	ENTITIES :: 3000
	fill(&s, ENTITIES, 5)
	r := Rng{1}
	model, undo: map[Triple]u64
	defer delete(model)
	defer delete(undo)
	list: [dynamic]Triple
	defer delete(list)
	highest: u32
	for phase in ([?][3]int{{160_000, 95, 0}, {60_000, 50, 1}, {400_000, 2, 0}, {30_000, 80, 2}}) {
		done := 0
		for done < phase[0] {
			crystal.begin(&s)
			clear(&undo)
			give_up := below(&r, 10) < phase[2]
			size := 1 + below(&r, 4000)
			for _ in 0 ..< size {
				done += 1
				// a third of the triples share one subject and a third share one object
				tr := Triple{Id(1 + below(&r, ENTITIES)), Id(ENTITIES + 1 + below(&r, 5)), Id(1 + below(&r, ENTITIES))}
				switch below(&r, 3) { case 0: tr.s = 7; case 1: tr.o = 9 }
				adding := below(&r, 100) < phase[1]
				if !adding && len(list) > 0 { tr = list[below(&r, len(list))] }
				born, there := model[tr]
				if adding {
					status := crystal.insert_triple(&s, tr)
					testing.expect_value(t, status, there ? crystal.Status.Exists : .Ok)
					if !there { model[tr] = s.working.revision; append(&list, tr); if tr not_in undo { undo[tr] = 0 } }
				} else {
					status := crystal.delete_triple(&s, tr)
					testing.expect_value(t, status, there ? crystal.Status.Ok : .Absent)
					if there { delete_key(&model, tr); if tr not_in undo { undo[tr] = born } }
				}
			}
			if give_up {
				crystal.rollback(&s)
				for tr, born in undo { if born == 0 { delete_key(&model, tr) } else { model[tr] = born } }
			} else {
				crystal.commit(&s)
			}
			// list may hold triples that are gone, or twice; rebuild it when that gets wasteful
			if len(list) > 2 * len(model) + 64 || give_up {
				clear(&list)
				for tr in model { append(&list, tr) }
				slice.sort_by(list[:], proc(a, b: Triple) -> bool { return a.s != b.s ? a.s < b.s : a.r != b.r ? a.r < b.r : a.o < b.o })
			}
		}
		highest = max(highest, s.committed.forward.height)
		sound(t, &s)
		testing.expect_value(t, s.committed.triples, u64(len(model)))
		c := crystal.triples_begin(&s, &s.committed)
		n := 0
		for {
			tr, born, ok := crystal.triples_next(&c)
			if !ok { break }
			n += 1
			if model[tr] != born { testing.expectf(t, false, "%v born %d, map says %d", tr, born, model[tr]); break }
		}
		testing.expect_value(t, n, len(model))
		// every list, in both directions
		out: [ENTITIES]Id
		sums: [2]u64
		for i in 1 ..= ENTITIES { for rel in ENTITIES + 1 ..= ENTITIES + 5 {
			f, _ := crystal.forward(&s, Id(i), Id(rel), out[:])
			for o, k in out[:f] { if (Triple{Id(i), Id(rel), o}) not_in model || (k > 0 && out[k - 1] >= o) { testing.expect(t, false, "forward list") } }
			b, _ := crystal.reverse(&s, Id(i), Id(rel), out[:])
			for o, k in out[:b] { if (Triple{o, Id(rel), Id(i)}) not_in model || (k > 0 && out[k - 1] >= o) { testing.expect(t, false, "reverse list") } }
			sums[0] += f; sums[1] += b
		} }
		testing.expect_value(t, sums, [2]u64{u64(len(model)), u64(len(model))})
	}
	testing.expect(t, highest >= 3, "the trees never got deep")
	// down to nothing: every index page comes back
	crystal.begin(&s)
	for tr in model { crystal.delete_triple(&s, tr) }
	crystal.commit(&s)
	testing.expect_value(t, s.committed.forward, crystal.Tree{})
	testing.expect_value(t, s.committed.reverse, crystal.Tree{})
	sound(t, &s)
}

// Keys that arrive below everything else. This broke the search once: the first bound of a page went stale, and after a
// split it was above the second one. Random keys hide it, because a low key tends to come early.
@(test)
falling_keys :: proc(t: ^T) {
	for blocks in 0 ..< 2 {
		s: crystal.Store
		crystal.store_open(&s, SMALL)
		fill(&s, 2000, 1)
		r := Rng{5}
		for top := 1999; top >= 0; top -= 100 {
			crystal.begin(&s)
			for i in 0 ..< 4000 {
				a := blocks == 0 ? top - i / 40 : top - below(&r, 100)
				b := blocks == 0 ? 1999 - i % 40 * 50 : below(&r, 2000)
				crystal.insert_triple(&s, {Id(a + 1), 2001, Id(b + 1)})
			}
			crystal.commit(&s)
			sound(t, &s)
		}
		testing.expect(t, s.committed.forward.height >= 3 || s.committed.triples < 60_000)
		crystal.store_close(&s)
	}
}

// Records coming and going across several row pages, with keys that are used again.
@(test)
records_match_map :: proc(t: ^T) {
	s: crystal.Store
	crystal.store_open(&s, SMALL)
	defer crystal.store_close(&s)
	r := Rng{2}
	Rec :: struct { id: Id, revision: u64, size: int, fill: u8 }
	model: map[int]Rec
	defer delete(model)
	gone: [dynamic]Id
	defer delete(gone)
	data: [600]u8
	buf: [32]u8
	for round in 0 ..< 60 {
		crystal.begin(&s)
		drop := round % 10 >= 7
		for _ in 0 ..< 1500 {
			k := below(&r, 4000)
			key := name(k, buf[:])
			old, there := model[k]
			id, _ := crystal.find_record(&s, key)
			testing.expect_value(t, id, old.id)
			if there && (drop || below(&r, 3) == 0) {
				testing.expect_value(t, crystal.delete_record(&s, old.id, old.revision), crystal.Status.Ok)
				append(&gone, old.id)
				delete_key(&model, k)
				continue
			}
			size, fill := below(&r, len(data)), u8(below(&r, 256))
			slice.fill(data[:size], fill)
			new_id, inserted, status := crystal.upsert_record(&s, .Entity, key, data[:size])
			testing.expect_value(t, inserted, !there)
			if status == .Ok { model[k] = {new_id, s.working.revision, size, fill} }
			if there { testing.expect_value(t, new_id, old.id) }
		}
		crystal.commit(&s)
		if round % 7 == 3 {
			before := digest(&s)
			testing.expect_value(t, crystal.compact(&s), crystal.Status.Ok)
			testing.expect_value(t, s.committed.heap_top, s.committed.heap_live)
			testing.expect(t, digest(&s) == before, "compaction changed the state")
		}
		for k, want in model {
			rec, status := crystal.get_record(&s, want.id)
			if status != .Ok || rec.revision != want.revision || len(rec.payload) != want.size || (want.size > 0 && rec.payload[want.size - 1] != want.fill) || string(rec.key) != string(name(k, buf[:])) {
				testing.expectf(t, false, "record %d: %v %v", k, status, rec.id)
				break
			}
		}
	}
	for id in gone { _, status := crystal.get_record(&s, id); if status != .Retired { testing.expect(t, false, "a deleted ID resolved"); break } }
	testing.expect(t, len(gone) > 10_000)
	sound(t, &s)
}

// One hash for all keys: every lookup is then decided by comparing bytes.
@(test)
colliding_keys :: proc(t: ^T) {
	config := SMALL
	config.key_hash_mask = 0
	s: crystal.Store
	crystal.store_open(&s, config)
	defer crystal.store_close(&s)
	fill(&s, 900, 0)
	buf: [32]u8
	for i in 0 ..< 900 { id, _ := crystal.find_record(&s, name(i, buf[:])); testing.expect_value(t, id, Id(i + 1)) }
	crystal.begin(&s)
	for i := 0; i < 900; i += 2 { testing.expect_value(t, crystal.delete_record(&s, Id(i + 1)), crystal.Status.Ok) }
	crystal.commit(&s)
	for i in 0 ..< 900 {
		id, status := crystal.find_record(&s, name(i, buf[:]))
		testing.expect_value(t, id, i % 2 == 0 ? 0 : Id(i + 1))
		testing.expect_value(t, status, i % 2 == 0 ? crystal.Status.Absent : .Ok)
	}
	sound(t, &s)
}

@(test)
rolled_back_ids_stay_dead :: proc(t: ^T) {
	s: crystal.Store
	crystal.store_open(&s, SMALL)
	defer crystal.store_close(&s)
	fill(&s, 2, 1)
	before := digest(&s)
	crystal.begin(&s)
	held, _ := crystal.insert_record(&s, .Entity, {'x'}, nil)
	crystal.rollback(&s)
	testing.expect(t, digest(&s) == before)
	_, status := crystal.get_record(&s, held)
	testing.expect_value(t, status, crystal.Status.Retired)
	crystal.begin(&s)
	other, _ := crystal.insert_record(&s, .Entity, {'y'}, nil)
	crystal.commit(&s)
	testing.expect_value(t, other, held + 1)
	_, status = crystal.get_record(&s, held)
	testing.expect_value(t, status, crystal.Status.Retired)
}

// A pinned revision reads the same while later transactions rewrite everything around it.
@(test)
snapshots_hold_still :: proc(t: ^T) {
	s: crystal.Store
	crystal.store_open(&s, SMALL)
	defer crystal.store_close(&s)
	fill(&s, 400, 3)
	r := Rng{3}
	Held :: struct { snap: crystal.Snapshot, digest: [32]u8 }
	held: [dynamic]Held
	defer delete(held)
	for round in 0 ..< 60 {
		if round % 5 == 0 {
			snap, _ := crystal.pin(&s)
			append(&held, Held{snap, digest(&s)})
		}
		crystal.begin(&s)
		for _ in 0 ..< 700 {
			tr := Triple{Id(1 + below(&r, 400)), Id(401 + below(&r, 3)), Id(1 + below(&r, 400))}
			if below(&r, 2) == 0 { crystal.insert_triple(&s, tr) } else { crystal.delete_triple(&s, tr) }
			crystal.update_record(&s, tr.s, {u8(round), u8(tr.o)})
		}
		for &h in held { testing.expect(t, crystal.state_digest(&s, &h.snap.state) == h.digest, "a pinned revision changed while a transaction ran") }
		if round % 3 == 0 { crystal.rollback(&s) } else { crystal.commit(&s) }
		for &h in held {
			testing.expect(t, crystal.state_digest(&s, &h.snap.state) == h.digest, "a pinned revision changed")
			testing.expect_value(t, witness.audit(&s, &h.snap).fault, witness.Fault.None)
		}
		if len(held) > 6 {
			i := below(&r, len(held))
			old := held[i].snap
			crystal.unpin(&s, &held[i].snap)
			unordered_remove(&held, i)
			outcome, _ := witness.verify_record(&s, &old, 1)
			testing.expect_value(t, outcome, witness.Outcome.Unresolved)
		}
	}
	testing.expect_value(t, crystal.compact(&s), crystal.Status.Pinned)
	for &h in held { crystal.unpin(&s, &h.snap) }
	sound(t, &s) // and all the old pages came back
	testing.expect_value(t, s.pool.retired_len - s.pool.retired_head, 0)
}

// Runs out of each kind of room in turn. The refused operation leaves no trace, and the store goes on working.
@(test)
out_of_room :: proc(t: ^T) {
	for which in 0 ..< 3 {
		config := SMALL
		switch which {
		case 0: config.max_pages = 220
		case 1: config.max_heap = 1 << 18
		case 2: config.max_log = 1 << 18
		}
		s: crystal.Store
		crystal.store_open(&s, config)
		fill(&s, 300, 1)
		r := Rng{4}
		refused, commits := 0, 0
		big: [900]u8
		for _ in 0 ..< (which == 2 ? 60 : 400) {
			crystal.begin(&s)
			for _ in 0 ..< (which == 0 ? 400 : which == 1 ? 1200 : 3000) {
				inside, log_len, issued, copies := s.working, s.log_len, s.issued, s.pool.copied
				tr := Triple{Id(1 + below(&r, 300)), 301, Id(1 + below(&r, 300))}
				big[0] = u8(below(&r, 256))
				status: crystal.Status
				switch below(&r, 4) {
				case 0: status = crystal.update_record(&s, tr.s, big[:below(&r, len(big))])
				case 1: status = crystal.delete_triple(&s, tr)
				case: status = crystal.insert_triple(&s, tr)
				}
				if status == .Capacity {
					refused += 1
					testing.expect(t, s.working == inside && s.log_len == log_len && s.issued == issued && s.pool.copied == copies, "a refused operation changed the transaction")
					break
				}
			}
			before := digest(&s)
			if below(&r, 3) == 0 {
				crystal.rollback(&s)
				testing.expect(t, digest(&s) == before)
			} else if _, status := crystal.commit(&s); status == .Ok { commits += 1 }
			if which == 1 && s.committed.heap_top > 1 << 17 { crystal.compact(&s) }
		}
		testing.expectf(t, refused > 0 && commits > 20, "limit %d: refused %d, commits %d", which, refused, commits)
		sound(t, &s)
		crystal.store_close(&s)
	}
}

// Damages one thing at a time and expects WITNESS to name it.
@(test)
every_fault_is_named :: proc(t: ^T) {
	Fault :: witness.Fault
	for want in Fault {
		if want == .None || want == .Unresolved { continue }
		s: crystal.Store
		crystal.store_open(&s, SMALL)
		defer crystal.store_close(&s)
		fill(&s, 800, 2)
		r := Rng{u64(want)}
		crystal.begin(&s)
		for _ in 0 ..< 9000 { crystal.insert_triple(&s, {Id(1 + below(&r, 800)), Id(801 + below(&r, 2)), Id(1 + below(&r, 800))}) }
		crystal.commit(&s)
		sound(t, &s)
		st := &s.committed
		p := &s.pool
		leaf :: proc(s: ^crystal.Store, tr: crystal.Tree) -> crystal.Node {
			n := crystal.node(&s.pool, tr.page)
			for n.child != nil { n = crystal.node(&s.pool, n.child[1]) }
			return n
		}
		f, b, k := leaf(&s, st.forward), leaf(&s, st.reverse), leaf(&s, {st.keys.page, st.keys.height})
		row := crystal.row_get(p, st, 5)
		switch want {
		case .None, .Unresolved:
		case .Page_Reference: n := crystal.node(p, st.forward.page); n.child[2] = n.child[1]
		case .Tree_Shape: f.h.count = 0
		case .Tree_Order: f.lo[3], f.lo[4] = f.lo[4], f.lo[3]; f.hi[3], f.hi[4] = f.hi[4], f.hi[3]
		case .Tree_Count: b.h.count -= 1
		case .Row: row.revision = 99
		case .Record_Count: st.records -= 1; k.h.count -= 1
		case .Record_Sum: s.heap.base[row.offset + 9] ~= 1
		case .Triple_Reference: f.val[0] = 99
		case .Triple_Sum: f.val[0] -= 1
		case .Relation_Uses: crystal.row_get(p, st, 801).uses += 1
		case .Reverse_Index: b.lo[b.h.count - 1] += 1
		case .Key_Index: k.hi[0] += 1
		case .Duplicate_Key:
			// two records with one key: the sums agree, because the damage was "written" properly
			a, c := crystal.row_get(p, st, 11), crystal.row_get(p, st, 12)
			st.record_sum -= crystal.record_hash(12, c.kind, c.revision, crystal.row_key(&s, c), crystal.row_payload(&s, c))
			c.offset = a.offset
			st.record_sum += crystal.record_hash(12, c.kind, c.revision, crystal.row_key(&s, c), crystal.row_payload(&s, c))
			testing.expect_value(t, crystal.rebuild_indexes(&s), crystal.Status.Corrupt) // a rebuild sees it as well
			// so put the entries into the pages by hand, and the bounds above them
			items, scratch := make([]crystal.Entry, st.records), make([]crystal.Entry, st.records)
			defer delete(items)
			defer delete(scratch)
			sorted := crystal.derive_keys(&s, st, items, scratch)
			top, at := crystal.node(p, st.keys.page), 0
			testing.expect_value(t, st.keys.height, 2)
			for i in 0 ..< int(top.h.count) {
				n := crystal.node(p, top.child[i])
				top.hi[i], top.lo[i] = sorted[at].hi, sorted[at].lo
				for j in 0 ..< int(n.h.count) { n.hi[j], n.lo[j] = sorted[at].hi, sorted[at].lo; at += 1 }
			}
		case .Page_Leak: p.used += 1
		}
		got := witness.audit_committed(&s).fault
		testing.expectf(t, got == want, "planted %v, audit says %v", want, got)
	}
}

// Damage in a derived index is found by point checks too, and rebuilding repairs it.
@(test)
rebuild_repairs :: proc(t: ^T) {
	s: crystal.Store
	crystal.store_open(&s, SMALL)
	defer crystal.store_close(&s)
	fill(&s, 50, 1)
	crystal.begin(&s)
	for i in 1 ..= 40 { crystal.insert_triple(&s, {Id(i), 51, Id(51 - i)}) }
	crystal.commit(&s)
	before := digest(&s)
	n := crystal.node(&s.pool, s.committed.reverse.page)
	lost := Triple{Id(n.lo[7]), Id(u32(n.hi[7])), Id(n.hi[7] >> 32)}
	n.lo[7] = 50
	snap, _ := crystal.pin(&s)
	outcome, _ := witness.verify_triple(&s, &snap, lost)
	testing.expect_value(t, outcome, witness.Outcome.Corrupt_State)
	scratch: [1]Id
	testing.expect_value(t, witness.verify_answer(&s, &snap, lost.s, lost.r, {lost.o}, scratch[:]).outcome, witness.Outcome.Corrupt_State)
	testing.expect_value(t, crystal.rebuild_indexes(&s), crystal.Status.Pinned)
	crystal.unpin(&s, &snap)
	testing.expect_value(t, crystal.rebuild_indexes(&s), crystal.Status.Ok)
	sound(t, &s)
	testing.expect(t, digest(&s) == before && s.committed.revision == 2)
	snap, _ = crystal.pin(&s)
	outcome, _ = witness.verify_triple(&s, &snap, lost)
	testing.expect_value(t, outcome, witness.Outcome.Verified_Member)
	crystal.unpin(&s, &snap)
	// the store still takes changes after the repair
	crystal.begin(&s)
	testing.expect_value(t, crystal.delete_triple(&s, lost), crystal.Status.Ok)
	crystal.commit(&s)
	sound(t, &s)
}

// Whether each candidate is right, and whether the list is whole, never answer for each other.
@(test)
right_is_not_complete :: proc(t: ^T) {
	s: crystal.Store
	crystal.store_open(&s, SMALL)
	defer crystal.store_close(&s)
	fill(&s, 20, 1)
	crystal.begin(&s)
	for o in 1 ..= 6 { crystal.insert_triple(&s, {1, 21, Id(o)}) }
	crystal.commit(&s)
	snap, _ := crystal.pin(&s)
	defer crystal.unpin(&s, &snap)
	Case :: struct { given: []Id, completeness: witness.Completeness, members, wrong, repeated, missing: u64 }
	scratch: [16]Id
	for c in ([?]Case {
		{{1, 2, 3, 4, 5, 6}, .Complete, 6, 0, 0, 0},
		{{1, 2, 3}, .Incomplete, 3, 0, 0, 3},
		{{6, 1, 9, 2, 3, 4, 5, 9, 0}, .Complete, 6, 2, 1, 0},
		{{9, 10, 1, 1, 1}, .Incomplete, 1, 2, 2, 5},
		{{}, .Incomplete, 0, 0, 0, 6},
	}) {
		a := witness.verify_answer(&s, &snap, 1, 21, c.given, scratch[:])
		testing.expect_value(t, a, witness.Answer{.Verified_Member, c.completeness, c.members, c.wrong, c.repeated, c.missing})
	}
	testing.expect_value(t, witness.verify_answer(&s, &snap, 2, 21, {}, nil).completeness, witness.Completeness.Complete)
	testing.expect_value(t, witness.verify_answer(&s, &snap, 1, 21, {1}, nil).outcome, witness.Outcome.Unresolved) // no room to work in
}

// Lookups on a warm store ask nobody for memory.
@(test)
lookups_do_not_allocate :: proc(t: ^T) {
	s: crystal.Store
	crystal.store_open(&s, SMALL)
	defer crystal.store_close(&s)
	fill(&s, 500, 2)
	r := Rng{6}
	crystal.begin(&s)
	for _ in 0 ..< 20_000 { crystal.insert_triple(&s, {Id(1 + below(&r, 500)), Id(501 + below(&r, 2)), Id(1 + below(&r, 500))}) }
	crystal.commit(&s)
	snap, _ := crystal.pin(&s)
	defer crystal.unpin(&s, &snap)
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	before := crystal.memory(&s)
	sink: u64
	{
		context.allocator = mem.tracking_allocator(&track)
		context.temp_allocator = context.allocator
		out, scratch: [1000]Id
		key: [32]u8
		text := "record-77"
		copy(key[:], text)
		for _ in 0 ..< 20_000 {
			tr := Triple{Id(1 + below(&r, 500)), Id(501 + below(&r, 2)), Id(1 + below(&r, 500))}
			born, _ := crystal.has_triple(&s, tr)
			n, _ := crystal.forward(&s, tr.s, tr.r, out[:])
			m, _ := crystal.reverse(&s, tr.o, tr.r, out[:])
			id, _ := crystal.find_record(&s, key[:len(text)])
			rec, _ := crystal.get_record(&s, tr.s)
			_, b := witness.verify_triple(&s, &snap, tr)
			a := witness.verify_answer(&s, &snap, tr.s, tr.r, out[:min(n, 5)], scratch[:])
			sink += born + n + m + u64(id) + rec.revision + b + a.members
		}
	}
	testing.expect(t, sink > 0)
	testing.expect_value(t, track.total_allocation_count, 0)
	testing.expect_value(t, crystal.memory(&s), before)
}

// A snapshot whose checksums are right can still break the rules. Loading checks the rules, not only the checksums.
@(test)
loads_only_legal_states :: proc(t: ^T) {
	s: crystal.Store
	crystal.store_open(&s, SMALL)
	defer crystal.store_close(&s)
	crystal.begin(&s)
	crystal.insert_record(&s, .Entity, {'a'}, {1})
	crystal.insert_record(&s, .Entity, {'b'}, {2})
	crystal.insert_record(&s, .Relation, {'r'}, {3})
	crystal.insert_triple(&s, {1, 3, 1})
	crystal.insert_triple(&s, {1, 3, 2})
	crystal.commit(&s)
	body: [dynamic]u8
	defer delete(body)
	crystal.canonical_write(&s, &s.committed, proc(user: rawptr, bytes: []u8) -> bool { append((^[dynamic]u8)(user), ..bytes); return true }, &body)
	REC :: crystal.RECORD_HEADER + 2 // each record here has one byte of key and one of payload
	a := crystal.STATE_HEADER
	first := a + 3 * REC
	second := first + crystal.TRIPLE_BYTES
	Change :: struct { what: string, at: int, value: u8 }
	for c in ([?]Change {
		{"nothing", 0, 'H'},
		{"magic", 0, 'h'},
		{"revision 0 with records", 8, 0},
		{"fewer IDs issued than used", 16, 2},
		{"a record too few", 24, 2},
		{"a record too many", 24, 4},
		{"a triple too few", 32, 1},
		{"a triple too many", 32, 3},
		{"two records with one ID", a + REC, 1},
		{"record 0", a, 0},
		{"payload longer than the file", a + 6, 15},
		{"record from a later revision", a + 8, 2},
		{"record from revision 0", a + 8, 0},
		{"kind 0", a + 16, 0},
		{"kind 3", a + 16, 3},
		{"no key", a + 17, 0},
		{"spare byte set", a + 18, 1},
		{"two records with one key", a + REC + 20, 'a'},
		{"subject that does not exist", first, 9},
		{"relation that is an entity", first + 4, 2},
		{"relation that does not exist", first + 4, 9},
		{"object that does not exist", second + 8, 9},
		{"triples out of order", first + 8, 3},
		{"one triple twice", second + 8, 1},
		{"triple from a later revision", second + 12, 2},
		{"triple from revision 0", second + 12, 0},
	}) {
		held := body[c.at]
		body[c.at] = c.value
		other: crystal.Store
		crystal.store_open(&other, SMALL)
		status := crystal.canonical_load(&other, body[:])
		legal := c.what == "nothing"
		testing.expectf(t, status == (legal ? .Ok : .Corrupt), "%s: %v", c.what, status)
		testing.expect(t, legal || (other.committed == crystal.State{} && !other.open && other.issued == 0), "a refused load left something behind")
		if legal { testing.expect(t, digest(&other) == digest(&s)); sound(t, &other) }
		crystal.store_close(&other)
		body[c.at] = held
	}
}

// ---- on disk

folder :: proc(part: string) -> string {
	base := "C:\\orraea-odin-target\\holotheca\\l00\\tests"
	os.make_directory_all(base)
	path := fmt.tprintf("%s\\%s", base, part)
	for f in ([?]string{"snapshot.holo", "journal.holo", "lock.holo", "snapshot.new", "journal.new"}) { os.remove(fmt.tprintf("%s\\%s", path, f)) }
	return path
}

options :: proc() -> chronicle.Options { return {config = SMALL, sync = .Write, create = true} }

@(test)
reopens_and_goes_on :: proc(t: ^T) {
	dir := folder("reopen")
	db: chronicle.Database
	testing.expect_value(t, chronicle.open(&db, dir, options()), chronicle.Status.Ok)
	r := Rng{7}
	buf: [32]u8
	twin: crystal.Store // the same operations, never written anywhere
	crystal.store_open(&twin, SMALL)
	defer crystal.store_close(&twin)
	for round in 0 ..< 80 {
		chronicle.begin(&db)
		crystal.begin(&twin)
		for s in ([2]^crystal.Store{&db.store, &twin}) {
			rr := r
			for i in 0 ..< 60 {
				crystal.upsert_record(s, i % 9 == 0 ? .Relation : .Entity, name(below(&rr, 500), buf[:]), {u8(round), u8(i)})
				n := int(s.issued)
				tr := Triple{Id(1 + below(&rr, n)), Id(1 + below(&rr, n)), Id(1 + below(&rr, n))}
				crystal.insert_triple(s, tr)
				if i % 4 == 0 { crystal.delete_record(s, Id(1 + below(&rr, n))) }
			}
		}
		for _ in 0 ..< 400 { next(&r) }
		revision, status := chronicle.commit(&db)
		testing.expect_value(t, status, chronicle.Status.Ok)
		crystal.commit(&twin)
		testing.expect_value(t, revision, u64(round + 1))
		if round % 11 == 5 { _, s := chronicle.checkpoint(&db); testing.expect_value(t, s, chronicle.Status.Ok) }
		if round % 7 == 3 {
			chronicle.close(&db)
			testing.expect_value(t, chronicle.open(&db, dir, options()), chronicle.Status.Ok)
			testing.expect_value(t, db.recovery.torn_bytes | db.recovery.salvaged_bytes, 0)
		}
		testing.expect(t, digest(&db.store) == digest(&twin), "disk and memory differ")
	}
	sound(t, &db.store)
	same, status := chronicle.verify_disk(&db)
	testing.expect(t, same && status == .Ok)
	db.store.committed.record_sum += 1 // not part of the state, so not seen here
	db.store.committed.revision += 1
	same, _ = chronicle.verify_disk(&db)
	testing.expect(t, !same)
	chronicle.close(&db)
}

@(test)
disk_owns_its_store :: proc(t: ^T) {
	dir := folder("owner")
	db, second: chronicle.Database
	chronicle.open(&db, dir, options())
	testing.expect_value(t, chronicle.open(&second, dir, options()), chronicle.Status.Locked)
	chronicle.begin(&db)
	crystal.insert_record(&db.store, .Entity, {'a'}, nil)
	_, status := crystal.commit(&db.store) // would skip the journal
	testing.expect_value(t, status, crystal.Status.Managed)
	_, saved := chronicle.checkpoint(&db)
	testing.expect_value(t, saved, chronicle.Status.Transaction_Open)
	_, done := chronicle.commit(&db)
	testing.expect_value(t, done, chronicle.Status.Ok)
	chronicle.close(&db)
}

// The journal file stops taking bytes: nothing becomes visible, and the database says so from then on.
@(test)
failed_write_commits_nothing :: proc(t: ^T) {
	dir := folder("failing")
	db: chronicle.Database
	chronicle.open(&db, dir, options())
	chronicle.begin(&db)
	crystal.insert_record(&db.store, .Entity, {'a'}, nil)
	chronicle.commit(&db)
	before := digest(&db.store)
	chronicle.begin(&db)
	crystal.insert_record(&db.store, .Entity, {'b'}, nil)
	chronicle.file_close(&db.journal)
	db.journal = chronicle.file_open(fmt.tprintf("%s\\journal.holo", dir), .Read) // a handle that cannot write
	revision, status := chronicle.commit(&db)
	testing.expect_value(t, status, chronicle.Status.Io)
	testing.expect_value(t, revision, 1)
	testing.expect(t, digest(&db.store) == before && !db.store.open)
	testing.expect_value(t, chronicle.begin(&db), chronicle.Status.Failed)
	_, status = chronicle.checkpoint(&db)
	testing.expect_value(t, status, chronicle.Status.Failed)
	chronicle.close(&db)
	testing.expect_value(t, chronicle.open(&db, dir, options()), chronicle.Status.Ok)
	testing.expect(t, digest(&db.store) == before)
	chronicle.close(&db)
}

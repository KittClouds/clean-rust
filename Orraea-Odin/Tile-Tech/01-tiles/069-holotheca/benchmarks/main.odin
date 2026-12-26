// Speed and memory of HOLOTHECA L00. holotheca_bench <work folder> <out.json> [associations ...]
package holotheca_bench

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import chronicle "../src/chronicle"
import crystal "../src/crystal"
import witness "../src/witness"

foreign import kernel32 "system:Kernel32.lib"
@(default_calling_convention = "system")
foreign kernel32 {
	GetSystemTimes :: proc(idle, kernel, user: ^u64) -> i32 ---
	GetCurrentProcess :: proc() -> rawptr ---
	K32GetProcessMemoryInfo :: proc(process: rawptr, counters: ^Counters, size: u32) -> i32 ---
}
Counters :: struct { cb, faults: u32, peak_working, working, a, b, c, d, private, peak_private: uint }

working_set :: proc() -> int { c := Counters{cb = size_of(Counters)}; K32GetProcessMemoryInfo(GetCurrentProcess(), &c, size_of(Counters)); return int(c.working) }

cpu_load :: proc() -> int {
	i0, k0, u0, i1, k1, u1: u64
	GetSystemTimes(&i0, &k0, &u0)
	time.sleep(500 * time.Millisecond)
	GetSystemTimes(&i1, &k1, &u1)
	total := (k1 - k0) + (u1 - u0)
	return int((total - (i1 - i0)) * 100 / max(total, 1))
}

Shape :: enum { uniform, clustered, high_degree, mutation_heavy }
RELATIONS :: 16

Rng :: struct { s: u64 }
next :: proc(r: ^Rng) -> u64 { r.s += 0x9E37_79B9_7F4A_7C15; return crystal.mix64(r.s) }
below :: proc(r: ^Rng, n: int) -> int { return int(next(r) % u64(n)) }

draw :: proc(r: ^Rng, shape: Shape, entities, i, n: int) -> Triple {
	t := Triple{Id(1 + below(r, entities)), Id(entities + 1 + below(r, RELATIONS)), Id(1 + below(r, entities))}
	#partial switch shape {
	case .clustered: // neighbourhoods of 64, loaded one after the other
		home := (i * entities / n) &~ 63
		t.s = Id(1 + min(home + below(r, 64), entities - 1))
		if below(r, 10) > 0 { t.o = Id(1 + min(home + below(r, 64), entities - 1)) }
	case .high_degree: // half of everything starts at one of 8 hubs, a quarter ends at one
		roll := below(r, 4)
		if roll < 2 { t.s, t.r = Id(1 + below(r, 8)), Id(entities + 1 + below(r, 4)) }
		if roll == 2 { t.o, t.r = Id(1 + below(r, 8)), Id(entities + 1 + below(r, 4)) }
	}
	return t
}

Out :: struct { b: strings.Builder, first: bool }
put :: proc(o: ^Out, name: string, v: int) {
	fmt.sbprintf(&o.b, "%s\"%s\": %d", o.first ? "" : ", ", name, v)
	o.first = false
}

since :: proc(t: time.Tick) -> int { return int(time.tick_since(t)) }

// One timing for each call, for the middle and the slow end; the clock itself costs about 20 ns of it.
spread :: proc(o: ^Out, name: string, samples: []int) {
	slice.sort(samples)
	put(o, fmt.tprintf("%s_p50_ns", name), samples[len(samples) / 2])
	put(o, fmt.tprintf("%s_p99_ns", name), samples[len(samples) * 99 / 100])
}

sink: u64

key_of :: proc(i: int, buf: []u8) -> []u8 { return transmute([]u8)fmt.bprintf(buf, "e:%d", i) }

bench :: proc(o: ^Out, folder: string, shape: Shape, n: int) {
	r := Rng{u64(n) + u64(shape)}
	entities := max(n / 10, 256)
	// the triples, all different, made before any clock starts
	seen: map[Triple]bool
	triples := make([dynamic]Triple, 0, n)
	defer delete(triples)
	for len(triples) < n {
		t := draw(&r, shape, entities, len(triples), n)
		if t in seen { continue }
		seen[t] = true
		append(&triples, t)
	}
	probes := make([]Triple, 100_000)
	defer delete(probes)
	misses := make([]Triple, len(probes))
	defer delete(misses)
	for &p in probes { p = triples[below(&r, n)] }
	for &p in misses { for { p = draw(&r, shape, entities, below(&r, n), n); if p not_in seen { break } } }
	delete(seen)
	samples := make([]int, len(probes))
	defer delete(samples)
	list := make([]Id, entities + RELATIONS)
	defer delete(list)
	keys := make([][32]u8, entities + RELATIONS)
	defer delete(keys)
	lens := make([]int, len(keys))
	defer delete(lens)
	for i in 0 ..< len(keys) { lens[i] = len(key_of(i, keys[i][:])) }
	payload: [16]u8

	for f in ([?]string{"snapshot.holo", "journal.holo"}) { os.remove(fmt.tprintf("%s\\%s", folder, f)) }
	options := chronicle.DEFAULT_OPTIONS
	options.sync = .Write // flushes are timed on their own below
	db: chronicle.Database
	before := working_set()
	if status := chronicle.open(&db, folder, options); status != .Ok { fmt.eprintln("open", status); os.exit(1) }
	s := &db.store

	// ---- building, in transactions of 1000
	commit_ns := 0
	t0 := time.tick_now()
	for at := 0; at < len(keys); at += 1000 {
		chronicle.begin(&db)
		for i in at ..< min(at + 1000, len(keys)) { crystal.insert_record(s, i < entities ? .Entity : .Relation, keys[i][:lens[i]], payload[:]) }
		c := time.tick_now()
		chronicle.commit(&db)
		commit_ns += since(c)
	}
	put(o, "record_insert_ns", since(t0) / len(keys))
	heap := crystal.memory(s)
	put(o, "record_bytes", int(heap.live_pages + s.committed.heap_top) / len(keys))
	put(o, "record_content_bytes", int(s.committed.heap_live) / len(keys))
	bytes0 := db.journal_bytes
	pages0 := heap.live_pages
	commit_ns = 0
	t0 = time.tick_now()
	for at := 0; at < n; at += 1000 {
		chronicle.begin(&db)
		for t in triples[at:min(at + 1000, n)] { crystal.insert_triple(s, t) }
		c := time.tick_now()
		chronicle.commit(&db)
		commit_ns += since(c)
	}
	total := since(t0)
	assert(int(s.committed.triples) == n)
	put(o, "triple_insert_ns", total / n)
	put(o, "commit_of_1000_ns", commit_ns / ((n + 999) / 1000))
	put(o, "journal_bytes_per_triple", int(db.journal_bytes - bytes0) / n)
	m := crystal.memory(s)
	put(o, "association_bytes", int(m.live_pages - pages0) / n)
	put(o, "forward_height", int(s.committed.forward.height))
	put(o, "live_page_bytes", int(m.live_pages))
	put(o, "page_memory_bytes", int(m.pages))
	put(o, "heap_memory_bytes", int(m.heap))
	put(o, "log_memory_bytes", int(m.log))
	put(o, "resident_bytes", working_set() - before)

	if shape == .mutation_heavy { // half as many changes again, ten to a transaction
		ops := min(n / 2, 200_000)
		t0 = time.tick_now()
		deletes, inserts, updates, dt, it, ut: int
		for done := 0; done < ops; done += 10 {
			chronicle.begin(&db)
			for i in 0 ..< 10 {
				c := time.tick_now()
				switch i % 5 {
				case 0, 2:
					k := below(&r, n)
					crystal.delete_triple(s, triples[k])
					dt += since(c); deletes += 1
					for { t := draw(&r, shape, entities, 0, n); if _, status := crystal.has_triple(s, t); status == .Absent && t != triples[k] { triples[k] = t; break } }
					c = time.tick_now()
					crystal.insert_triple(s, triples[k])
					it += since(c); inserts += 1
				case 4:
					payload[0] += 1
					crystal.update_record(s, Id(1 + below(&r, entities)), payload[:])
					ut += since(c); updates += 1
				}
			}
			chronicle.commit(&db)
		}
		put(o, "churn_transaction_of_10_ns", since(t0) * 10 / ops)
		put(o, "churn_delete_ns", dt / deletes)
		put(o, "churn_insert_ns", it / inserts)
		put(o, "churn_update_ns", ut / updates)
		m = crystal.memory(s)
		put(o, "association_bytes_after_churn", int(m.live_pages - pages0) / n)
		put(o, "heap_wasted_after_churn_bytes", int(s.committed.heap_top - s.committed.heap_live))
		for &p in probes { p = triples[below(&r, n)] }
		for &p in misses { for { p = draw(&r, shape, entities, below(&r, n), n); if _, status := crystal.has_triple(s, p); status == .Absent { break } } }
	}

	// ---- lookups, on a warm store
	for round in 0 ..< 2 {
		t0 = time.tick_now()
		for p in probes { born, _ := crystal.has_triple(s, p); sink += born }
		if round == 1 { put(o, "has_hit_ns", since(t0) / len(probes)) }
		t0 = time.tick_now()
		for p in misses { born, _ := crystal.has_triple(s, p); sink += born }
		if round == 1 { put(o, "has_miss_ns", since(t0) / len(probes)) }
	}
	for p, i in probes { c := time.tick_now(); born, _ := crystal.has_triple(s, p); samples[i] = since(c); sink += born }
	spread(o, "has", samples)
	t0 = time.tick_now()
	for p in probes { rec, _ := crystal.get_record(s, p.s); sink += rec.revision + u64(rec.payload[0]) }
	put(o, "get_record_ns", since(t0) / len(probes))
	t0 = time.tick_now()
	for p in probes { i := int(p.s) - 1; id, _ := crystal.find_record(s, keys[i][:lens[i]]); sink += u64(id) }
	put(o, "find_record_ns", since(t0) / len(probes))
	some := probes[:shape == .high_degree ? 4000 : len(probes)]
	for back in 0 ..< 2 {
		names := [2]string{"forward", "reverse"}
		found: u64
		t0 = time.tick_now()
		for p in some {
			k: u64
			if back == 0 { k, _ = crystal.forward(s, p.s, p.r, list) } else { k, _ = crystal.reverse(s, p.o, p.r, list) }
			found += k
			sink += u64(list[0])
		}
		took := since(t0)
		put(o, fmt.tprintf("%s_list_ns", names[back]), took / len(some))
		put(o, fmt.tprintf("%s_list_mean_length", names[back]), int(found) / len(some))
		put(o, fmt.tprintf("%s_ps_per_neighbour", names[back]), took * 1000 / int(max(found, 1)))
	}

	// ---- verification, kept apart from the lookups it repeats
	snap, _ := crystal.pin(s)
	t0 = time.tick_now()
	for p in probes { _, born := witness.verify_triple(s, &snap, p); sink += born }
	put(o, "verify_triple_ns", since(t0) / len(probes))
	t0 = time.tick_now()
	a := witness.audit(s, &snap)
	put(o, "audit_ns", since(t0))
	if a.fault != .None { fmt.eprintln("audit", a, shape, n); os.exit(1) }
	crystal.unpin(s, &snap)
	t0 = time.tick_now()
	d := crystal.state_digest(s, &s.committed)
	put(o, "state_digest_ns", since(t0))
	t0 = time.tick_now()
	assert(crystal.rebuild_indexes(s) == .Ok)
	put(o, "index_rebuild_ns", since(t0))

	// ---- single changes, and commits of different sizes
	chronicle.begin(&db)
	k := min(20_000, n / 4)
	t0 = time.tick_now()
	for i in 0 ..< k { crystal.delete_triple(s, triples[i * 3]) }
	put(o, "delete_triple_ns", since(t0) / k)
	t0 = time.tick_now()
	for i in 0 ..< k { crystal.update_record(s, Id(1 + i % entities), keys[i % entities][:8 + i & 7]) }
	put(o, "update_record_ns", since(t0) / k)
	t0 = time.tick_now()
	chronicle.rollback(&db)
	put(o, "rollback_ns", since(t0))
	assert(crystal.state_digest(s, &s.committed) == d)
	for size in ([?]int{1, 100, 10_000}) {
		if size * 4 > n { continue }
		for flush in 0 ..< 2 {
			db.options.sync = flush == 1 ? .Flush : .Write
			rounds := size == 10_000 ? 4 : 40
			times := make([]int, rounds)
			defer delete(times)
			for &x in times {
				chronicle.begin(&db)
				for i in 0 ..< size { payload[0], payload[1] = u8(next(&r)), u8(next(&r)); crystal.update_record(s, Id(1 + (i * 7919 + below(&r, entities)) % entities), payload[:]) }
				c := time.tick_now()
				chronicle.commit(&db)
				x = since(c)
			}
			slice.sort(times)
			put(o, fmt.tprintf("commit_%d_%s_p50_ns", size, flush == 1 ? "flushed" : "written"), times[rounds / 2])
			put(o, fmt.tprintf("commit_%d_%s_max_ns", size, flush == 1 ? "flushed" : "written"), times[rounds - 1])
		}
	}
	db.options.sync = .Write

	// ---- disk
	journal_only := db.journal_bytes
	put(o, "journal_bytes", int(journal_only))
	d = crystal.state_digest(s, &s.committed)
	chronicle.close(&db)
	t0 = time.tick_now()
	assert(chronicle.open(&db, folder, options) == .Ok)
	put(o, "reopen_from_journal_ns", since(t0))
	assert(crystal.state_digest(s, &s.committed) == d)
	t0 = time.tick_now()
	_, status := chronicle.checkpoint(&db)
	put(o, "checkpoint_ns", since(t0))
	assert(status == .Ok)
	f := chronicle.file_open(fmt.tprintf("%s\\snapshot.holo", folder), .Read)
	size, _ := chronicle.file_size(f)
	chronicle.file_close(&f)
	put(o, "snapshot_bytes", int(size))
	chronicle.close(&db)
	t0 = time.tick_now()
	assert(chronicle.open(&db, folder, options) == .Ok)
	put(o, "reopen_from_snapshot_ns", since(t0))
	assert(crystal.state_digest(s, &s.committed) == d)
	m = crystal.memory(s)
	put(o, "association_bytes_after_reopen", int(m.live_pages - pages0) / n)
	chronicle.close(&db)

	// ---- the baselines, over the same triples and probes
	count := Counting{backing = context.allocator}
	{
		context.allocator = counting(&count)
		h: Hashed
		t0 = time.tick_now()
		for t in triples { hashed_insert(&h, t, 1) }
		put(o, "hashed_insert_ns", since(t0) / n)
		put(o, "hashed_association_bytes", count.live / n)
		for round in 0 ..< 2 {
			t0 = time.tick_now()
			for p in probes { sink += h.born[p] }
			if round == 1 { put(o, "hashed_has_hit_ns", since(t0) / len(probes)) }
			t0 = time.tick_now()
			for p in misses { sink += h.born[p] }
			if round == 1 { put(o, "hashed_has_miss_ns", since(t0) / len(probes)) }
		}
		t0 = time.tick_now()
		for p in some { l := h.out[pair(p.s, p.r)]; copy(list, l[:]); sink += u64(list[0]) }
		put(o, "hashed_forward_list_ns", since(t0) / len(some))
		t0 = time.tick_now()
		for p in some { l := h.in_[pair(p.o, p.r)]; copy(list, l[:]); sink += u64(list[0]) }
		put(o, "hashed_reverse_list_ns", since(t0) / len(some))
		few := min(k, 5000)
		t0 = time.tick_now()
		for i in 0 ..< few { hashed_delete(&h, triples[i * 3]) }
		put(o, "hashed_delete_ns", since(t0) / few)
		hashed_free(&h)
	}
	{
		t0 = time.tick_now()
		p := packed_make(triples[:])
		put(o, "packed_build_ns", since(t0))
		put(o, "packed_association_bytes", 32)
		for round in 0 ..< 2 {
			t0 = time.tick_now()
			for q in probes { sink += u64(packed_has(&p, q)) }
			if round == 1 { put(o, "packed_has_hit_ns", since(t0) / len(probes)) }
		}
		t0 = time.tick_now()
		for q in some { sink += u64(packed_list(p.key, p.object, pair(q.s, q.r), list)) + u64(list[0]) }
		put(o, "packed_forward_list_ns", since(t0) / len(some))
		packed_free(&p)
	}
}

main :: proc() {
	if len(os.args) < 3 { fmt.eprintln("usage: holotheca_bench <work folder> <out.json> [associations ...]"); os.exit(2) }
	folder := os.args[1]
	os.make_directory_all(folder)
	sizes := [dynamic]int{}
	for a in os.args[3:] { if v, ok := strconv.parse_int(a); ok { append(&sizes, v) } }
	if len(sizes) == 0 { append(&sizes, 10_000, 100_000, 1_000_000) }
	o := Out{first = true}
	load := cpu_load()
	strings.write_string(&o.b, "{\n")
	put(&o, "host_load_percent_before", load)
	for n in sizes { for shape in Shape {
		fmt.sbprintf(&o.b, ",\n\"%v_%d\": {{", shape, n)
		o.first = true
		t := time.tick_now()
		bench(&o, folder, shape, n)
		o.first = false
		strings.write_string(&o.b, "}")
		fmt.eprintfln("%v %d took %d ms", shape, n, since(t) / 1_000_000)
		free_all(context.temp_allocator)
	} }
	load = cpu_load()
	strings.write_string(&o.b, ",\n")
	o.first = true
	put(&o, "host_load_percent_after", load)
	strings.write_string(&o.b, "\n}\n")
	if os.write_entire_file(os.args[2], o.b.buf[:]) != nil { os.exit(1) }
	fmt.println("sink", sink, "load", load)
}

// What TIDEMARK costs. tidemark_bench <work folder> <out.json> <links>
// The stand-in bank writes four counters for each link; a real maker will cost more. "layer" figures use a maker that writes
// one counter, so they are almost only TIDEMARK and L00.
package holotheca_l01_bench

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import chronicle "../../src/chronicle"
import crystal "../../src/crystal"
import standin "../standin"
import tidemark "../tidemark"

Id :: crystal.Id
Triple :: crystal.Triple
RELATIONS :: 16
CHANGES :: 10 // in one commit
COMMITS :: 2000
SLICE :: 4096

Rng :: struct { s: u64 }
next :: proc(r: ^Rng) -> u64 { r.s += 0x9E37_79B9_7F4A_7C15; return crystal.mix64(r.s) }
below :: proc(r: ^Rng, n: int) -> int { return int(next(r) % u64(n)) }

out: strings.Builder
put :: proc(name: string, v: int) {
	fmt.sbprintf(&out, "%s\n \"%s\": %d", strings.builder_len(out) == 1 ? "" : ",", name, v)
}
since :: proc(t: time.Tick) -> int { return int(time.tick_since(t)) }

World :: struct {
	db:     chronicle.Database,
	layer:  tidemark.Layer,
	r:      Rng,
	people: int,
}

// Half of the changes add a link and half take one out, so the size stays.
change :: proc(w: ^World, recent: ^[dynamic]Triple, layered: bool) -> int {
	chronicle.begin(&w.db)
	for i in 0 ..< CHANGES {
		if i & 1 == 1 && len(recent) > 0 {
			at := below(&w.r, len(recent))
			crystal.delete_triple(&w.db.store, recent[at])
			unordered_remove(recent, at)
			continue
		}
		t := Triple{Id(1 + below(&w.r, w.people)), Id(w.people + 1 + below(&w.r, RELATIONS)), Id(1 + below(&w.r, w.people))}
		if crystal.insert_triple(&w.db.store, t) == .Ok { append(recent, t) }
	}
	start := time.tick_now()
	status: chronicle.Status
	if layered { _, status = tidemark.commit(&w.layer) } else { _, status = chronicle.commit(&w.db) }
	took := since(start)
	assert(status == .Ok)
	return took
}

commits :: proc(w: ^World, name: string, layered: bool) {
	samples := make([]int, COMMITS)
	defer delete(samples)
	recent: [dynamic]Triple
	defer delete(recent)
	for &s in samples { s = change(w, &recent, layered) }
	slice.sort(samples)
	put(fmt.tprintf("%s_p50_ns", name), samples[COMMITS / 2])
	put(fmt.tprintf("%s_p99_ns", name), samples[COMMITS * 99 / 100])
}

one_counter :: proc() -> tidemark.Maker {
	return {bytes = 64, write = proc(_: rawptr, bank: []u8, t: Triple, by: int) { crystal.put32(bank, 0, crystal.get32(bank, 0) + u32(t.s) * u32(by)) }}
}

main :: proc() {
	if len(os.args) != 4 { fmt.eprintln("usage: tidemark_bench <work folder> <out.json> <links>"); os.exit(2) }
	links, _ := strconv.parse_int(os.args[3])
	strings.write_byte(&out, '{')
	w: World
	w.people, w.r = max(links / 10, 1000), {5}
	for f in ([?]string{"snapshot.holo", "journal.holo", "lock.holo"}) { os.remove(fmt.tprintf("%s\\%s", os.args[1], f)) }
	assert(chronicle.open(&w.db, os.args[1], {config = crystal.DEFAULT_CONFIG, sync = .Write, create = true}) == .Ok)
	chronicle.begin(&w.db)
	key: [32]u8
	for i in 0 ..< w.people + RELATIONS { crystal.insert_record(&w.db.store, i < w.people ? .Entity : .Relation, transmute([]u8)fmt.bprintf(key[:], "r%d", i), nil) }
	for int(w.db.store.working.triples) < links {
		crystal.insert_triple(&w.db.store, {Id(1 + below(&w.r, w.people)), Id(w.people + 1 + below(&w.r, RELATIONS)), Id(1 + below(&w.r, w.people))})
	}
	chronicle.commit(&w.db)
	put("links", links)

	commits(&w, "commit_without_layer", false)
	assert(tidemark.open(&w.layer, &w.db) == .Ok)
	commits(&w, "commit_no_bank", true)

	// what the layer itself costs, one bank after the other
	tally := standin.Tally{bits = 10}
	for maker, i in ([2]tidemark.Maker{one_counter(), standin.maker(&tally)}) {
		name := i == 0 ? "layer" : "standin"
		h, _ := tidemark.add(&w.layer, maker)
		tidemark.pump(&w.layer, 1)
		build, check, catch_up, longest := 0, 0, 0, 0
		for {
			before, _ := tidemark.report(&w.layer, h)
			if before.phase == .Live { break }
			start := time.tick_now()
			tidemark.pump(&w.layer, SLICE)
			took := since(start)
			longest = max(longest, took)
			#partial switch before.phase {
			case .Building: build += took
			case .Checking: check += took
			}
		}
		put(fmt.tprintf("%s_build_ps_per_link", name), build * 1000 / links)
		put(fmt.tprintf("%s_check_ps_per_link", name), check * 1000 / links)
		put(fmt.tprintf("%s_longest_slice_ns", name), longest)
		commits(&w, fmt.tprintf("commit_%s_live", name), true)
		tidemark.drop(&w.layer, h)

		// the same build with commits landing in it
		h, _ = tidemark.add(&w.layer, maker)
		tidemark.pump(&w.layer, 1)
		pages := crystal.memory(&w.db.store).live_pages
		commits(&w, fmt.tprintf("commit_%s_collecting", name), true)
		if i == 0 {
			put("feed_bytes_for_commits", int(w.layer.feed.tail) << 4)
			put("pages_held_by_pin_bytes", int(crystal.memory(&w.db.store).live_pages - pages))
		}
		for { r, _ := tidemark.report(&w.layer, h); if r.phase != .Building { break }; tidemark.pump(&w.layer, SLICE) }
		start := time.tick_now()
		for { r, _ := tidemark.report(&w.layer, h); if r.phase != .Catching_Up { break }; tidemark.pump(&w.layer, SLICE) }
		catch_up = since(start)
		put(fmt.tprintf("%s_catch_up_ps_per_change", name), catch_up * 1000 / (COMMITS * CHANGES))
		for tidemark.pump(&w.layer, SLICE) == .Working { }
		if i == 0 { put("pages_after_release_bytes", int(crystal.memory(&w.db.store).live_pages) - int(pages)) }
		if i == 1 {
			for _ in 0 ..< 7 { tidemark.add(&w.layer, maker) }
			for tidemark.pump(&w.layer, SLICE) == .Working { }
			commits(&w, "commit_eight_standins_live", true)
		}
		tidemark.drop(&w.layer, h)
	}
	fmt.sbprint(&out, "\n}\n")
	assert(os.write_entire_file(os.args[2], out.buf[:]) == nil)
	tidemark.close(&w.layer)
	chronicle.close(&w.db)
}

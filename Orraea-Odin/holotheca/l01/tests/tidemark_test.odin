package holotheca_l01_tests

import "core:fmt"
import "core:mem"
import "core:os"
import "core:testing"
import chronicle "../../src/chronicle"
import crystal "../../src/crystal"
import witness "../../src/witness"
import standin "../standin"
import tidemark "../tidemark"

T :: testing.T
Id :: crystal.Id
Triple :: crystal.Triple

Rng :: struct { s: u64 }
next :: proc(r: ^Rng) -> u64 { r.s += 0x9E37_79B9_7F4A_7C15; return crystal.mix64(r.s) }
below :: proc(r: ^Rng, n: int) -> int { return int(next(r) % u64(n)) }

SMALL :: crystal.Config{max_records = 1 << 20, max_triples = 1 << 22, max_ids = 1 << 20, max_pages = 1 << 16, max_heap = 1 << 28, max_log = 1 << 28, key_hash_mask = ~u64(0)}
OPTIONS :: tidemark.Options{feed_bytes = 1 << 20, max_held = 1 << 16, max_tries = 3}
ROOT :: "C:\\orraea-odin-target\\holotheca\\l01\\tests"

// A database on disk, a layer on it, and the links that should be there.
World :: struct {
	dir:    string,
	db:     chronicle.Database,
	layer:  tidemark.Layer,
	model:  map[Triple]bool,
	r:      Rng,
	people: int, // records 1 to people are entities; the next 4 are relations
}

folder :: proc(part: string) -> string {
	os.make_directory_all(ROOT)
	path := fmt.aprintf("%s\\%s", ROOT, part)
	for f in ([?]string{"snapshot.holo", "journal.holo", "lock.holo", "snapshot.new", "journal.new"}) { os.remove(fmt.tprintf("%s\\%s", path, f)) }
	return path
}

start :: proc(t: ^T, w: ^World, part: string, people := 60, options := OPTIONS) {
	w.dir, w.people, w.r = folder(part), people, {u64(len(part)) * 77}
	testing.expect_value(t, chronicle.open(&w.db, w.dir, {config = SMALL, sync = .Write, create = true}), chronicle.Status.Ok)
	chronicle.begin(&w.db)
	buf: [32]u8
	for i in 0 ..< people + 4 { crystal.insert_record(&w.db.store, i < people ? .Entity : .Relation, transmute([]u8)fmt.bprintf(buf[:], "record-%d", i), {1, 2, 3}) }
	chronicle.commit(&w.db)
	testing.expect_value(t, tidemark.open(&w.layer, &w.db, options), tidemark.Status.Ok)
}

stop :: proc(w: ^World) {
	tidemark.close(&w.layer)
	chronicle.close(&w.db)
	delete(w.model)
	delete(w.dir)
}

random_link :: proc(w: ^World) -> Triple { return {Id(1 + below(&w.r, w.people)), Id(w.people + 1 + below(&w.r, 4)), Id(1 + below(&w.r, w.people))} }

// `changes` links flipped: there becomes gone, gone becomes there. The same link can flip twice in one transaction.
flip :: proc(w: ^World, changes: int) {
	for _ in 0 ..< changes {
		l := random_link(w)
		if w.model[l] {
			assert(crystal.delete_triple(&w.db.store, l) == .Ok)
			delete_key(&w.model, l)
		} else {
			assert(crystal.insert_triple(&w.db.store, l) == .Ok)
			w.model[l] = true
		}
	}
}

change :: proc(w: ^World, changes: int) {
	chronicle.begin(&w.db)
	flip(w, changes)
	_, status := tidemark.commit(&w.layer)
	assert(status == .Ok)
}

pins :: proc(w: ^World) -> (n: int) {
	for p in w.db.store.pins { n += int(p != 0) }
	return
}

settle :: proc(w: ^World, budget := 1000) {
	for _ in 0 ..< 100_000 { if tidemark.pump(&w.layer, budget) != .Working { return } }
	panic("the layer never comes to rest")
}

// The bank must answer for this moment, and its bytes must be the ones made from the model map, without the database.
right :: proc(t: ^T, w: ^World, h: tidemark.Handle, m: tidemark.Maker, loc := #caller_location) {
	v, status := tidemark.read_current(&w.layer, h)
	testing.expect_value(t, status, tidemark.Status.Ok, loc = loc)
	if status != .Ok { return }
	want := make([]u8, m.bytes)
	defer delete(want)
	n: u64
	for l in w.model { if m.takes == nil || m.takes(m.user, l) { m.write(m.user, want, l, 1); n += 1 } }
	testing.expect_value(t, v.links, n, loc = loc)
	testing.expect(t, mem.compare(v.bytes, want) == 0, "bytes differ", loc = loc)
	testing.expect(t, v.at == tidemark.now(&w.db), loc = loc)
}

phase :: proc(w: ^World, h: tidemark.Handle) -> tidemark.Phase { r, _ := tidemark.report(&w.layer, h); return r.phase }

// Pumps in small slices until the bank is in this phase.
until :: proc(t: ^T, w: ^World, h: tidemark.Handle, p: tidemark.Phase, budget := 3, loc := #caller_location) {
	for _ in 0 ..< 100_000 {
		if phase(w, h) == p { return }
		tidemark.pump(&w.layer, budget)
	}
	testing.expectf(t, false, "never got to %v", p, loc = loc)
}

@(test)
whole_cycle :: proc(t: ^T) {
	w: World
	start(t, &w, "cycle")
	defer stop(&w)
	change(&w, 800)
	tally := standin.Tally{bits = 8}
	m := standin.maker(&tally)
	h, _ := tidemark.add(&w.layer, m)
	_, status := tidemark.read_stated(&w.layer, h)
	testing.expect_value(t, status, tidemark.Status.Not_Ready)
	testing.expect_value(t, pins(&w), 0)
	seen: bit_set[tidemark.Phase]
	// commits land in every phase, and the journal is replaced again and again under the build
	for i := 0; i < 5000 && phase(&w, h) != .Live; i += 1 {
		p := phase(&w, h)
		seen += {p}
		testing.expect_value(t, pins(&w), p == .Building || p == .Checking ? 1 : 0)
		_, status = tidemark.read_current(&w.layer, h)
		testing.expect_value(t, status, tidemark.Status.Not_Ready)
		if i % 3 == 0 { change(&w, 1 + below(&w.r, 5)) }
		if i % 7 == 0 { _, s := chronicle.checkpoint(&w.db); testing.expect_value(t, s, chronicle.Status.Ok) }
		tidemark.pump(&w.layer, 40)
	}
	testing.expect_value(t, seen, bit_set[tidemark.Phase]{.Waiting, .Building, .Catching_Up, .Checking})
	testing.expect_value(t, pins(&w), 0)
	right(t, &w, h, m)
	v, _ := tidemark.read_current(&w.layer, h)
	testing.expect(t, v.checked.revision > 1 && v.checked.revision <= v.at.revision)
	testing.expect_value(t, tidemark.pump(&w.layer, 1), tidemark.Progress.Idle)
	for _ in 0 ..< 50 { change(&w, 1 + below(&w.r, 30)); right(t, &w, h, m) }
	// updates left garbage behind; with no pin held a checkpoint can clean it up
	chronicle.begin(&w.db)
	crystal.update_record(&w.db.store, 1, {9, 9})
	tidemark.commit(&w.layer)
	right(t, &w, h, m) // a commit without links moves the mark too
	chronicle.checkpoint(&w.db)
	testing.expect_value(t, w.db.store.committed.heap_top, w.db.store.committed.heap_live)
	right(t, &w, h, m)
}

// Random work on three banks at once, with every kind of interruption.
@(test) mixed_a :: proc(t: ^T) { everything_at_once(t, 0) }
@(test) mixed_b :: proc(t: ^T) { everything_at_once(t, 2) }
@(test) mixed_c :: proc(t: ^T) { everything_at_once(t, 4) }
@(test) mixed_d :: proc(t: ^T) { everything_at_once(t, 6) }
@(test) mixed_e :: proc(t: ^T) { everything_at_once(t, 8) }
@(test) mixed_f :: proc(t: ^T) { everything_at_once(t, 10) }

everything_at_once :: proc(t: ^T, first: int) {
	for seed in first ..< first + 2 {
		w: World
		start(t, &w, fmt.tprintf("mixed%d", seed), 8 + seed)
		defer stop(&w)
		w.r.s += u64(seed) << 32
		tallies := [3]standin.Tally{{bits = 7}, {bits = 4, relation = Id(w.people + 2)}, {bits = 10}}
		makers: [3]tidemark.Maker
		hs: [3]tidemark.Handle
		for &m, i in makers { m = standin.maker(&tallies[i]); hs[i], _ = tidemark.add(&w.layer, m) }
		answered, refused := 0, 0
		for _ in 0 ..< 3000 {
			switch below(&w.r, 40) {
			case 0 ..< 12: change(&w, 1 + below(&w.r, 12))
			case 12: chronicle.checkpoint(&w.db)
			case 13: // rolled back: nothing may stay behind
				chronicle.begin(&w.db)
				for _ in 0 ..< 5 { crystal.insert_triple(&w.db.store, random_link(&w)) }
				_, status := tidemark.read_current(&w.layer, hs[0])
				testing.expect(t, status != .Ok)
				tidemark.pump(&w.layer, 5)
				chronicle.rollback(&w.db)
			case 14: // records only
				chronicle.begin(&w.db)
				crystal.upsert_record(&w.db.store, .Entity, {'x', u8(below(&w.r, 50))}, {u8(below(&w.r, 256))})
				tidemark.commit(&w.layer)
			case 15: // the same link in and out in one commit
				chronicle.begin(&w.db)
				l := random_link(&w)
				if !w.model[l] { crystal.insert_triple(&w.db.store, l); crystal.delete_triple(&w.db.store, l) }
				tidemark.commit(&w.layer)
			case 16: tidemark.recheck(&w.layer, hs[below(&w.r, 3)])
			case 17:
				if below(&w.r, 6) == 0 { // behind the layer's back
					chronicle.begin(&w.db)
					flip(&w, 3)
					chronicle.commit(&w.db)
				}
			case 18:
				if below(&w.r, 10) == 0 {
					i := below(&w.r, 3)
					tidemark.drop(&w.layer, hs[i])
					hs[i], _ = tidemark.add(&w.layer, makers[i])
				}
			case: tidemark.pump(&w.layer, 1 + below(&w.r, 60))
			}
			testing.expect(t, pins(&w) <= 1)
			for h, i in hs {
				_, status := tidemark.read_current(&w.layer, h)
				if status == .Ok { answered += 1; right(t, &w, h, makers[i]) } else { refused += 1 }
			}
		}
		for h in hs { tidemark.retry(&w.layer, h) }
		settle(&w)
		for h, i in hs { right(t, &w, h, makers[i]) }
		testing.expect(t, answered > 500 && refused > 500)
		a := witness.audit_committed(&w.db.store)
		testing.expect_value(t, a.fault, witness.Fault.None)
	}
}

@(test)
feed_that_overflows :: proc(t: ^T) {
	w: World
	start(t, &w, "overflow", options = {feed_bytes = 1 << 10, max_held = 1 << 16, max_tries = 3})
	defer stop(&w)
	change(&w, 500)
	tally := standin.Tally{bits = 8}
	m := standin.maker(&tally)
	h, _ := tidemark.add(&w.layer, m)
	for try in 1 ..= 3 {
		until(t, &w, h, .Building)
		revision, status := w.db.store.committed.revision, chronicle.Status.Ok
		chronicle.begin(&w.db)
		flip(&w, 62) // 64 cells, 3 of them heading: one too many
		new: u64
		new, status = tidemark.commit(&w.layer)
		testing.expect(t, status == .Ok && new == revision + 1) // the commit itself is fine
		r, _ := tidemark.report(&w.layer, h)
		testing.expect(t, r.why == .Feed_Full && r.tries == try && r.links == 0)
		testing.expect_value(t, r.phase, try < 3 ? tidemark.Phase.Waiting : .Given_Up)
		testing.expect_value(t, pins(&w), 0)
	}
	testing.expect_value(t, tidemark.pump(&w.layer, 100), tidemark.Progress.Idle)
	tidemark.retry(&w.layer, h)
	until(t, &w, h, .Building)
	change(&w, 61) // exactly full
	testing.expect_value(t, phase(&w, h), tidemark.Phase.Building)
	settle(&w)
	right(t, &w, h, m)
}

// The ring goes round many times while a bank stays in Catching_Up.
@(test)
feed_goes_round :: proc(t: ^T) {
	w: World
	start(t, &w, "round", options = {feed_bytes = 1 << 10, max_held = 1 << 16, max_tries = 1})
	defer stop(&w)
	change(&w, 50)
	tally := standin.Tally{bits = 6}
	m := standin.maker(&tally)
	h, _ := tidemark.add(&w.layer, m)
	until(t, &w, h, .Building)
	for _ in 0 ..< 3 { change(&w, 9) } // 36 of 64 cells
	until(t, &w, h, .Catching_Up, 1000)
	for _ in 0 ..< 200 {
		change(&w, 1 + below(&w.r, 9))
		tidemark.pump(&w.layer, 1) // one whole commit
		testing.expect_value(t, phase(&w, h), tidemark.Phase.Catching_Up)
	}
	testing.expect(t, w.layer.feed.tail > 512)
	settle(&w)
	right(t, &w, h, m)
}

@(test)
pin_that_gets_old :: proc(t: ^T) {
	w: World
	start(t, &w, "old", options = {feed_bytes = 1 << 20, max_held = 5, max_tries = 2})
	defer stop(&w)
	change(&w, 500)
	tally := standin.Tally{bits = 8}
	m := standin.maker(&tally)
	h, _ := tidemark.add(&w.layer, m)
	until(t, &w, h, .Building)
	for i in 1 ..= 6 { testing.expect_value(t, phase(&w, h), tidemark.Phase.Building); change(&w, i) }
	r, _ := tidemark.report(&w.layer, h)
	testing.expect(t, r.phase == .Waiting && r.why == .Pin_Too_Old && pins(&w) == 0)
	settle(&w)
	right(t, &w, h, m)
	// a later check that cannot finish leaves the bank alone
	before, _ := tidemark.report(&w.layer, h)
	testing.expect_value(t, before.tries, 0)
	tidemark.recheck(&w.layer, h)
	until(t, &w, h, .Checking)
	for _ in 0 ..< 6 { change(&w, 3); right(t, &w, h, m) }
	r, _ = tidemark.report(&w.layer, h)
	testing.expect(t, r.phase == .Live && r.why == .Pin_Too_Old && r.checked == before.checked && pins(&w) == 0)
	tidemark.recheck(&w.layer, h)
	settle(&w)
	r, _ = tidemark.report(&w.layer, h)
	testing.expect(t, r.checked == r.at && r.why == .None)
}

@(test)
commits_it_did_not_see :: proc(t: ^T) {
	w: World
	start(t, &w, "unseen")
	defer stop(&w)
	change(&w, 300)
	tally := standin.Tally{bits = 8}
	m := standin.maker(&tally)
	h, _ := tidemark.add(&w.layer, m)
	settle(&w)
	right(t, &w, h, m)
	at := tidemark.now(&w.db)
	chronicle.begin(&w.db)
	flip(&w, 1)
	chronicle.commit(&w.db)
	_, status := tidemark.read_current(&w.layer, h)
	testing.expect_value(t, status, tidemark.Status.Behind)
	v: tidemark.View
	v, status = tidemark.read_stated(&w.layer, h)
	testing.expect(t, status == .Ok && v.at == at)
	change(&w, 1) // the layer sees this one, and must not take it for the only one
	_, status = tidemark.read_current(&w.layer, h)
	testing.expect_value(t, status, tidemark.Status.Not_Ready)
	for p in ([?]tidemark.Phase{.Building, .Catching_Up, .Checking}) {
		until(t, &w, h, p)
		chronicle.begin(&w.db)
		flip(&w, 1)
		chronicle.commit(&w.db)
		tidemark.pump(&w.layer, 1)
		r, _ := tidemark.report(&w.layer, h)
		testing.expect(t, r.why == .Missed_Commit && r.phase == .Building && r.links == 0) // over, and begun again
		tidemark.retry(&w.layer, h)
	}
	settle(&w)
	right(t, &w, h, m)
}

// Revision 3 is lost with the end of the journal and given out again with other content.
@(test)
same_number_other_state :: proc(t: ^T) {
	w: World
	start(t, &w, "reused")
	defer stop(&w)
	change(&w, 20)
	kept: map[Triple]bool
	for l in w.model { kept[l] = true }
	size := w.db.journal_bytes
	tally := standin.Tally{bits = 8}
	m := standin.maker(&tally)
	h, _ := tidemark.add(&w.layer, m)
	change(&w, 5)
	settle(&w)
	old, _ := tidemark.read_current(&w.layer, h)
	mark := old.at
	chronicle.close(&w.db) // the layer stays open on purpose
	f := chronicle.file_open(fmt.tprintf("%s\\journal.holo", w.dir), .Append)
	testing.expect(t, chronicle.file_cut(f, size + 50))
	chronicle.file_close(&f)
	testing.expect_value(t, chronicle.open(&w.db, w.dir, {config = SMALL, sync = .Write}), chronicle.Status.Ok)
	testing.expect_value(t, w.db.recovery.torn_bytes, 50)
	delete(w.model)
	w.model = kept
	chronicle.begin(&w.db)
	flip(&w, 7)
	chronicle.commit(&w.db)
	testing.expect_value(t, w.db.store.committed.revision, mark.revision)
	_, status := tidemark.read_current(&w.layer, h)
	testing.expect_value(t, status, tidemark.Status.Behind)
	settle(&w)
	right(t, &w, h, m)
}

@(test)
no_pin_to_be_had :: proc(t: ^T) {
	w: World
	start(t, &w, "nopin")
	defer stop(&w)
	change(&w, 100)
	tally := standin.Tally{bits = 8}
	m := standin.maker(&tally)
	h, _ := tidemark.add(&w.layer, m)
	held: [crystal.MAX_PINS]crystal.Snapshot
	hold :: proc(w: ^World, held: []crystal.Snapshot) { for &s in held { s, _ = crystal.pin(&w.db.store) } }
	free :: proc(w: ^World, held: []crystal.Snapshot) { for &s in held { crystal.unpin(&w.db.store, &s) } }
	hold(&w, held[:])
	testing.expect_value(t, tidemark.pump(&w.layer, 10), tidemark.Progress.Blocked)
	testing.expect_value(t, phase(&w, h), tidemark.Phase.Waiting)
	free(&w, held[:])
	until(t, &w, h, .Catching_Up, 1000)
	hold(&w, held[:])
	testing.expect_value(t, tidemark.pump(&w.layer, 10), tidemark.Progress.Blocked)
	change(&w, 5)
	testing.expect_value(t, tidemark.pump(&w.layer, 1), tidemark.Progress.Working) // it can still catch up
	free(&w, held[:])
	settle(&w)
	right(t, &w, h, m)
	r, _ := tidemark.report(&w.layer, h)
	testing.expect_value(t, r.tries, 0)
	hold(&w, held[:])
	tidemark.recheck(&w.layer, h)
	testing.expect_value(t, tidemark.pump(&w.layer, 10), tidemark.Progress.Blocked)
	right(t, &w, h, m)
	free(&w, held[:])
	settle(&w)
	r, _ = tidemark.report(&w.layer, h)
	testing.expect(t, r.checked == r.at)
}

@(test)
failed_commit_reaches_no_bank :: proc(t: ^T) {
	w: World
	start(t, &w, "failed")
	defer stop(&w)
	change(&w, 100)
	tally := standin.Tally{bits = 8}
	m := standin.maker(&tally)
	h, _ := tidemark.add(&w.layer, m)
	settle(&w)
	chronicle.begin(&w.db)
	for i in 1 ..= 20 { crystal.insert_triple(&w.db.store, {Id(i), Id(w.people + 1), Id(i)}) }
	chronicle.file_close(&w.db.journal)
	w.db.journal = chronicle.file_open(fmt.tprintf("%s\\journal.holo", w.dir), .Read) // a handle that cannot write
	_, status := tidemark.commit(&w.layer)
	testing.expect_value(t, status, chronicle.Status.Io)
	right(t, &w, h, m)
	_, status = tidemark.commit(&w.layer)
	testing.expect_value(t, status, chronicle.Status.No_Transaction)
}

@(test)
too_many_links :: proc(t: ^T) {
	w: World
	start(t, &w, "overfull")
	defer stop(&w)
	tally := standin.Tally{bits = 8}
	m := standin.maker(&tally, 10)
	h, _ := tidemark.add(&w.layer, m)
	settle(&w)
	right(t, &w, h, m) // an empty database makes an empty bank, and that is an answer
	add_or_remove :: proc(w: ^World, n: int, adding: bool) {
		chronicle.begin(&w.db)
		for i in 1 ..= n {
			l := Triple{Id(i), Id(w.people + 1), Id(i)}
			if adding { crystal.insert_triple(&w.db.store, l); w.model[l] = true } else { crystal.delete_triple(&w.db.store, l); delete_key(&w.model, l) }
		}
		tidemark.commit(&w.layer)
	}
	add_or_remove(&w, 11, true)
	_, status := tidemark.read_current(&w.layer, h)
	testing.expect_value(t, status, tidemark.Status.Overfull)
	add_or_remove(&w, 1, false)
	right(t, &w, h, m)
}

// The database is closed and opened again under a layer that is in the middle of something.
@(test)
opened_again_under_a_build :: proc(t: ^T) {
	for p in ([?]tidemark.Phase{.Building, .Checking}) {
		w: World
		start(t, &w, p == .Building ? "again1" : "again2")
		defer stop(&w)
		change(&w, 300)
		tally := standin.Tally{bits = 8}
		m := standin.maker(&tally)
		h, _ := tidemark.add(&w.layer, m)
		until(t, &w, h, p)
		chronicle.close(&w.db)
		testing.expect_value(t, chronicle.open(&w.db, w.dir, {config = SMALL, sync = .Write}), chronicle.Status.Ok)
		tidemark.pump(&w.layer, 3)
		r, _ := tidemark.report(&w.layer, h)
		testing.expect(t, r.why == .Pin_Lost && r.phase == .Waiting && r.links == 0)
		settle(&w)
		right(t, &w, h, m)
	}
}

@(test)
interrupted_later_check :: proc(t: ^T) {
	w: World
	start(t, &w, "later", options = {feed_bytes = 1 << 20, max_held = 100, max_tries = 1})
	defer stop(&w)
	change(&w, 300)
	tally := standin.Tally{bits = 8}
	m := standin.maker(&tally)
	h, _ := tidemark.add(&w.layer, m)
	settle(&w, 0) // a budget of nothing still gets there
	right(t, &w, h, m)
	// asked for again while one is running: it has to look at the newer state as well
	tidemark.recheck(&w.layer, h)
	until(t, &w, h, .Checking)
	change(&w, 5)
	tidemark.recheck(&w.layer, h)
	settle(&w)
	r, _ := tidemark.report(&w.layer, h)
	testing.expect(t, r.checked == r.at)
	// a missed commit during a later check is not a failed attempt, though only one is allowed here
	tidemark.recheck(&w.layer, h)
	until(t, &w, h, .Checking)
	chronicle.begin(&w.db)
	flip(&w, 1)
	chronicle.commit(&w.db)
	tidemark.pump(&w.layer, 1)
	r, _ = tidemark.report(&w.layer, h)
	testing.expect(t, r.phase == .Building && r.tries == 0 && r.why == .Missed_Commit)
	// the same during a build uses up the one attempt, but not the one that is asked for afterwards
	tidemark.drop(&w.layer, h)
	h, _ = tidemark.add(&w.layer, m)
	until(t, &w, h, .Building)
	chronicle.begin(&w.db)
	flip(&w, 1)
	chronicle.commit(&w.db)
	tidemark.retry(&w.layer, h)
	settle(&w)
	right(t, &w, h, m)
}

// A mark must never claim more than was done, also while commits are landing.
@(test)
marks_do_not_run_ahead :: proc(t: ^T) {
	w: World
	start(t, &w, "marks")
	defer stop(&w)
	change(&w, 300)
	tally := standin.Tally{bits = 8}
	h, _ := tidemark.add(&w.layer, standin.maker(&tally))
	built := tidemark.now(&w.db)
	until(t, &w, h, .Building)
	change(&w, 4)
	first := tidemark.now(&w.db)
	change(&w, 4)
	until(t, &w, h, .Catching_Up)
	r, _ := tidemark.report(&w.layer, h)
	testing.expect(t, r.at == built)
	tidemark.pump(&w.layer, 1)
	r, _ = tidemark.report(&w.layer, h)
	testing.expect(t, r.at == first)
	until(t, &w, h, .Checking)
	at := tidemark.now(&w.db)
	change(&w, 4)
	until(t, &w, h, .Live)
	r, _ = tidemark.report(&w.layer, h)
	testing.expect(t, r.checked == at && r.at == tidemark.now(&w.db) && r.at != at)
}

// ---- makers that must not pass

Broken :: enum { Saturates, Fades, Order, State, One_Way, Silent }

broken :: proc(kind: ^Broken) -> tidemark.Maker {
	return {bytes = 256, user = kind, write = proc(user: rawptr, bank: []u8, l: Triple, by: int) {
		h := crystal.triple_hash(l.s, l.r, l.o, 0)
		at := int(h & 255)
		@(thread_local) calls: int
		switch (^Broken)(user)^ {
		case .Saturates: if by > 0 && bank[at] < 255 { bank[at] += 1 } else if by < 0 && bank[at] > 0 { bank[at] -= 1 }
		case .Fades: bank[at] = u8(int(bank[at]) - int(bank[at]) >> 3 + by)
		case .Order: for &c in bank[:8] { c = c * 31 + u8(h) * u8(by) }
		case .State: calls += 1; bank[(at + calls) & 255] += u8(by)
		case .One_Way: if by > 0 { bank[at] += 1 }
		case .Silent:
		}
	}}
}

@(test)
audition_finds_flaws :: proc(t: ^T) {
	tally := standin.Tally{bits = 8}
	for seed in u64(1) ..= 5 { testing.expect_value(t, tidemark.audition(standin.maker(&tally), seed), tidemark.Flaw.None) }
	want := [Broken]tidemark.Flaw{.Saturates = .Fills_Up, .Fades = .Does_Not_Come_Out, .Order = .Depends_On_Order, .State = .Changes_Its_Mind, .One_Way = .Does_Not_Come_Out, .Silent = .Writes_Nothing}
	for flaw, kind in want { k := kind; testing.expect_value(t, tidemark.audition(broken(&k)), flaw) }
}

// A bad maker that nobody auditioned must still never be published once a link has been taken out.
@(test)
check_stops_a_bad_maker :: proc(t: ^T) {
	w: World
	start(t, &w, "badmaker")
	defer stop(&w)
	change(&w, 50)
	kind := Broken.One_Way
	h, _ := tidemark.add(&w.layer, broken(&kind))
	until(t, &w, h, .Building)
	for _ in 0 ..< 10 { change(&w, 40) } // some links go out during the build
	settle(&w)
	r, _ := tidemark.report(&w.layer, h)
	testing.expect(t, r.phase == .Given_Up && r.why == .Difference && r.tries == 1 && pins(&w) == 0)
	// and one that goes wrong later is found by a later check
	tidemark.retry(&w.layer, h)
	settle(&w)
	testing.expect_value(t, phase(&w, h), tidemark.Phase.Live)
	change(&w, 400)
	tidemark.recheck(&w.layer, h)
	settle(&w)
	r, _ = tidemark.report(&w.layer, h)
	_, status := tidemark.read_stated(&w.layer, h)
	testing.expect(t, r.phase == .Given_Up && r.why == .Difference && status == .Not_Ready)
}

@(test)
bad_arguments :: proc(t: ^T) {
	w: World
	start(t, &w, "arguments")
	defer stop(&w)
	l: tidemark.Layer
	for bytes in ([?]int{0, 1000, 512, 1 << 33}) { testing.expect_value(t, tidemark.open(&l, &w.db, {bytes, 1, 1}), tidemark.Status.Invalid) }
	testing.expect_value(t, tidemark.open(&l, &w.db, {1 << 10, 0, 1}), tidemark.Status.Invalid)
	testing.expect_value(t, tidemark.open(&l, &w.db, {1 << 10, 1, 0}), tidemark.Status.Invalid)
	_, status := tidemark.add(&w.layer, {bytes = 8})
	testing.expect_value(t, status, tidemark.Status.Invalid)
	tally := standin.Tally{bits = 4}
	m := standin.maker(&tally)
	h, _ := tidemark.add(&w.layer, m)
	testing.expect_value(t, tidemark.recheck(&w.layer, h), tidemark.Status.Not_Ready)
	until(t, &w, h, .Building)
	testing.expect_value(t, tidemark.drop(&w.layer, h), tidemark.Status.Ok) // in the middle of its turn
	testing.expect_value(t, pins(&w), 0)
	again, _ := tidemark.add(&w.layer, m)
	testing.expect(t, again.slot == h.slot && again.serial != h.serial)
	for bad in ([?]tidemark.Handle{{}, h, {-1, 1}, {9, 1}}) {
		_, status = tidemark.read_current(&w.layer, bad)
		testing.expect_value(t, status, tidemark.Status.No_Such_Bank)
		testing.expect_value(t, tidemark.drop(&w.layer, bad), tidemark.Status.No_Such_Bank)
	}
	settle(&w)
	right(t, &w, again, m)
	tidemark.close(&l)
}

// A larger bank arrives while a smaller one is being checked.
@(test)
bigger_bank_during_a_check :: proc(t: ^T) {
	w: World
	start(t, &w, "bigger")
	defer stop(&w)
	change(&w, 300)
	tallies := [2]standin.Tally{{bits = 4}, {bits = 12}}
	small, big := standin.maker(&tallies[0]), standin.maker(&tallies[1])
	a, _ := tidemark.add(&w.layer, small)
	until(t, &w, a, .Checking)
	tidemark.pump(&w.layer, 100)
	b, _ := tidemark.add(&w.layer, big)
	settle(&w)
	right(t, &w, a, small)
	right(t, &w, b, big)
	r, _ := tidemark.report(&w.layer, a)
	testing.expect_value(t, r.tries, 0)
}

// Why a bank that is behind must not answer: it says no about a link that is there, and checking candidates cannot repair that.
@(test)
behind_means_missing :: proc(t: ^T) {
	w: World
	start(t, &w, "missing")
	defer stop(&w)
	tally := standin.Tally{bits = 10}
	h, _ := tidemark.add(&w.layer, standin.maker(&tally))
	settle(&w)
	l := Triple{1, Id(w.people + 1), 2}
	chronicle.begin(&w.db)
	crystal.insert_triple(&w.db.store, l)
	chronicle.commit(&w.db)
	stated, _ := tidemark.read_stated(&w.layer, h)
	testing.expect(t, !standin.maybe(&tally, stated.bytes, l))
	snap, _ := crystal.pin(&w.db.store)
	scratch: [1]Id
	a := witness.verify_answer(&w.db.store, &snap, 1, Id(w.people + 1), nil, scratch[:])
	testing.expect(t, a.missing == 1 && a.completeness == .Incomplete)
	crystal.unpin(&w.db.store, &snap)
	settle(&w)
	v, status := tidemark.read_current(&w.layer, h)
	testing.expect(t, status == .Ok && standin.maybe(&tally, v.bytes, l))
}

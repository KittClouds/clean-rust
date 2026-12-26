package holotheca_cli

import "core:fmt"
import "core:os"
import "core:slice"
import chronicle "../src/chronicle"
import crystal "../src/crystal"

// Every cut and every single-bit flip of one small journal and one small snapshot, run through the same recovery code that
// opens a folder. Recovery works on bytes, so this needs no disk except to make the two files.

@(private = "file")
Outcome :: struct { cases, committed, refused, wrong: int }

@(private = "file")
SMALL :: crystal.Config{max_records = 1 << 16, max_triples = 1 << 16, max_ids = 1 << 16, max_pages = 1 << 10, max_heap = 1 << 20, max_log = 1 << 20, key_hash_mask = ~u64(0)}

// What recovery makes of the bytes: a revision and its digest, or a refusal.
@(private = "file")
attempt :: proc(snapshot, journal: []u8, has_snapshot: bool) -> (digest: [32]u8, r: chronicle.Recovery, status: chronicle.Status) {
	store: crystal.Store
	crystal.store_open(&store, SMALL)
	defer crystal.store_close(&store)
	scratch := slice.clone(snapshot) // recovery uses it as working space
	defer delete(scratch)
	_, r, status = chronicle.recover(&store, scratch, journal, has_snapshot, {config = SMALL})
	if status == .Ok { digest = crystal.state_digest(&store, &store.committed) }
	return
}

@(private = "file")
report :: proc(name: string, o: Outcome) -> int {
	fmt.printfln("%s cases=%d committed_state=%d refused=%d wrong=%d", name, o.cases, o.committed, o.refused, o.wrong)
	return o.wrong
}

damage_run :: proc(folder: string) -> int {
	os.remove(fmt.tprintf("%s\\snapshot.holo", folder))
	os.remove(fmt.tprintf("%s\\journal.holo", folder))
	db: chronicle.Database
	if status := chronicle.open(&db, folder, {config = SMALL, sync = .Write, create = true}); status != .Ok { fmt.eprintln(status); return 1 }
	digests: [dynamic][32]u8 // by revision
	append(&digests, crystal.state_digest(&db.store, &db.store.committed))
	ends: [dynamic]int // where each frame of the first journal ends
	append(&ends, chronicle.JOURNAL_HEADER)
	step :: proc(db: ^chronicle.Database, n: int, digests: ^[dynamic][32]u8) {
		s := &db.store
		buf: [32]u8
		chronicle.begin(db)
		a, _ := crystal.insert_record(s, .Entity, transmute([]u8)fmt.bprintf(buf[:], "thing %d", n), buf[:n * 3 % 20])
		if n == 0 { crystal.insert_record(s, .Relation, transmute([]u8)string("near"), nil) }
		crystal.insert_triple(s, {a, 2, 1})
		crystal.insert_triple(s, {1, 2, a})
		if n % 3 == 2 { crystal.delete_triple(s, {1, 2, a}); crystal.update_record(s, 1, buf[:n]) }
		if n % 4 == 3 { crystal.delete_triple(s, {a, 2, 1}); crystal.delete_triple(s, {1, 2, a}); crystal.delete_record(s, a) }
		chronicle.commit(db)
		append(digests, crystal.state_digest(s, &s.committed))
	}
	for n in 0 ..< 12 { step(&db, n, &digests); append(&ends, int(db.journal_bytes)) }
	journal, _ := chronicle.file_load(fmt.tprintf("%s\\journal.holo", folder))
	chronicle.checkpoint(&db)
	for n in 12 ..< 16 { step(&db, n, &digests) }
	chronicle.close(&db)
	snapshot, _ := chronicle.file_load(fmt.tprintf("%s\\snapshot.holo", folder))
	later, _ := chronicle.file_load(fmt.tprintf("%s\\journal.holo", folder))
	fmt.printfln("files journal=%d snapshot=%d later_journal=%d commits=%d", len(journal), len(snapshot), len(later), len(digests) - 1)
	wrong := 0
	if d, _, status := attempt(nil, journal, false); status != .Ok || d != digests[12] { fmt.println("the undamaged journal was refused"); wrong += 1 }
	if d, _, status := attempt(snapshot, later, true); status != .Ok || d != digests[16] { fmt.println("the undamaged pair was refused"); wrong += 1 }

	cuts: Outcome
	for size in 0 ..< len(journal) {
		cuts.cases += 1
		d, r, status := attempt(nil, journal[:size], false)
		frames := 0
		for frames + 1 < len(ends) && ends[frames + 1] <= size { frames += 1 }
		if size < chronicle.JOURNAL_HEADER {
			if status == .Ok { cuts.wrong += 1 } else { cuts.refused += 1 }
		} else if status == .Ok && d == digests[frames] && int(r.revision) == frames && int(r.torn_bytes) == size - ends[frames] {
			cuts.committed += 1
		} else {
			cuts.wrong += 1
		}
	}
	wrong += report("journal_cuts", cuts)

	flips :: proc(target: []u8, snapshot, journal: []u8, has_snapshot: bool) -> (o: Outcome) {
		for i in 0 ..< len(target) { for bit in 0 ..< 8 {
			target[i] ~= 1 << uint(bit)
			_, _, status := attempt(snapshot, journal, has_snapshot)
			target[i] ~= 1 << uint(bit)
			o.cases += 1
			if status == .Ok { o.wrong += 1 } else { o.refused += 1 }
		} }
		return
	}
	wrong += report("journal_bit_flips", flips(journal, nil, journal, false))
	wrong += report("snapshot_bit_flips", flips(snapshot, snapshot, later, true))
	wrong += report("later_journal_bit_flips", flips(later, snapshot, later, true))

	short: Outcome
	for size in 0 ..< len(snapshot) {
		_, _, status := attempt(snapshot[:size], later, true)
		short.cases += 1
		if status == .Ok { short.wrong += 1 } else { short.refused += 1 }
	}
	wrong += report("snapshot_cuts", short)
	return wrong == 0 ? 0 : 1
}

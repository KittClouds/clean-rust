// CHRONICLE: transactions that survive the program. A folder holds one snapshot, one journal and one lock file.
//
// A commit is finished when its journal frame is on the disk, and only then do readers see it. A checkpoint writes the whole
// state beside the old one, checks it, and moves it into place; the journal is replaced after that. Whatever step is cut
// short, the folder still holds one state that was committed.
package holotheca_chronicle

import "core:strings"
import crystal "../crystal"

Status :: enum u8 {
	Ok,
	Unchanged,
	No_Transaction,
	Transaction_Open,
	Not_Found,
	Locked,             // another program, or another handle, has the folder open
	Io,
	Capacity,
	Damaged_Snapshot,
	Damaged_Journal,
	Missing_File,       // one of the pair is gone
	Stale_Snapshot,     // older than the journal's starting point: commits in between are lost
	Foreign_Journal,    // the journal does not continue this snapshot
	Unsupported_Format,
	Broken_Log,         // checksums are right, but the operations in it do not apply
	Failed,             // an earlier write failed; only reading is safe until the database is opened again
}

Sync :: enum u8 {
	Flush, // a commit returns after Windows reports the journal flushed to the device
	Write, // a commit returns after the write: it survives this program ending, not the machine stopping
}

// Where a test can cut a checkpoint short, as if the program ended there.
Stop :: enum u8 { None, Half_Snapshot, Snapshot_Written, Snapshot_Published, Half_Journal, Journal_Written }

Options :: struct {
	config:  crystal.Config,
	sync:    Sync,
	create:  bool,
	salvage: bool, // open a journal with damage by dropping everything from the first bad byte on; the report says how much
	stop:    Stop,
}

DEFAULT_OPTIONS :: Options{config = crystal.DEFAULT_CONFIG, sync = .Flush, create = true}

// What opening found. Nothing is dropped without being counted here.
Recovery :: struct {
	revision:          u64,
	snapshot_revision: u64,
	frames_applied:    u64,
	frames_covered:    u64, // already in the snapshot: the last checkpoint stopped before it replaced the journal
	torn_bytes:        u64, // an append that never finished
	salvaged_bytes:    u64, // damage dropped because options.salvage was set
	leftovers:         u32, // unfinished checkpoint files removed
}

Database :: struct {
	store:         crystal.Store, // read it freely; mutate it only between begin and commit
	options:       Options,
	folder:        string,
	lock, journal: File,
	journal_bytes: u64,
	chain:         Digest,
	failed:        bool,
	recovery:      Recovery,
}

@(private)
Name :: enum { Snapshot, Journal, Lock, New_Snapshot, New_Journal }
@(private)
NAMES := [Name]string{.Snapshot = "snapshot.holo", .Journal = "journal.holo", .Lock = "lock.holo", .New_Snapshot = "snapshot.new", .New_Journal = "journal.new"}

@(private)
Names :: [Name]string
@(private)
names_make :: proc(folder: string) -> (names: Names) {
	for n in Name { names[n] = strings.concatenate({folder, "\\", NAMES[n]}) }
	return
}
@(private)
names_delete :: proc(names: Names) { for n in names { delete(n) } }

@(private)
from_crystal :: proc(s: crystal.Status) -> Status {
	#partial switch s {
	case .Ok: return .Ok
	case .Unchanged: return .Unchanged
	case .Capacity: return .Capacity
	case .No_Transaction: return .No_Transaction
	case .Transaction_Open: return .Transaction_Open
	}
	return .Broken_Log
}

genesis :: proc() -> Digest { return sha256(transmute([]u8)string(GENESIS)) }

// Rebuilds a store from the bytes of the two files, without touching any file. Damages `snapshot`, which it uses as
// scratch space. Pass nil for a file that does not exist.
recover :: proc(store: ^crystal.Store, snapshot, journal: []u8, has_snapshot: bool, options: Options) -> (chain: Digest, r: Recovery, status: Status) {
	covered := genesis()
	if has_snapshot {
		seal := snapshot_check(snapshot) or_return
		if s := crystal.canonical_load(store, snapshot_body(snapshot, seal)); s != .Ok { return {}, {}, s == .Capacity ? .Capacity : .Damaged_Snapshot }
		st := &store.committed
		if st.revision != seal.revision || st.issued != seal.issued || st.records != seal.records || st.triples != seal.triples { return {}, {}, .Damaged_Snapshot }
		covered = seal.chain
	}
	base: u64
	base, chain = journal_open_bytes(journal) or_return
	r.snapshot_revision = store.committed.revision
	if base > r.snapshot_revision { return {}, r, .Stale_Snapshot }
	at := JOURNAL_HEADER
	revision := base
	if revision == r.snapshot_revision && chain != covered { return {}, r, .Foreign_Journal }
	read: for {
		f, size, tail := frame_read(journal[at:], chain)
		switch tail {
		case .None: break read
		case .Torn: r.torn_bytes = u64(len(journal) - at); break read
		case .Damaged:
			if !options.salvage { return {}, r, .Damaged_Journal }
			r.salvaged_bytes = u64(len(journal) - at)
			break read
		case .Frame:
		}
		if f.revision != revision + 1 || f.operations == 0 { return {}, r, .Damaged_Journal }
		if f.revision > r.snapshot_revision {
			if s := crystal.begin(store); s != .Ok { return {}, r, .Broken_Log }
			s := crystal.replay(store, f.payload, f.operations)
			if s == .Ok { s = crystal.issued_restore(store, f.issued) }
			if s == .Ok && (store.working.records != f.records || store.working.triples != f.triples) { s = .Corrupt }
			if s != .Ok { crystal.rollback(store); return {}, r, from_crystal(s) }
			crystal.publish(store)
			r.frames_applied += 1
		} else {
			r.frames_covered += 1
		}
		at += size
		revision, chain = f.revision, f.digest
		if revision == r.snapshot_revision && chain != covered { return {}, r, .Foreign_Journal }
	}
	// Every frame a snapshot covers was flushed before the snapshot was written, so a journal that stops short of it has lost
	// part of itself. The snapshot is whole, but the pair is not one that this program can have left behind.
	if revision < r.snapshot_revision { return {}, r, .Damaged_Journal }
	r.revision = store.committed.revision
	return chain, r, .Ok
}

open :: proc(db: ^Database, folder: string, options := DEFAULT_OPTIONS) -> (status: Status) {
	db^ = {options = options, lock = NO_FILE, journal = NO_FILE}
	defer if status != .Ok { recovery := db.recovery; close(db); db.recovery = recovery }
	if options.create && !folder_make(folder) { return .Io }
	names := names_make(folder)
	defer names_delete(names)
	if !options.create && !file_exists(names[.Snapshot]) && !file_exists(names[.Journal]) { return .Not_Found }
	db.folder = strings.clone(folder)
	db.lock = file_open(names[.Lock], .Lock)
	if db.lock == NO_FILE { return .Locked }
	db.store = {}
	if s := crystal.store_open(&db.store, options.config); s != .Ok { return .Capacity }
	leftovers: u32
	for n in ([?]Name{.New_Snapshot, .New_Journal}) {
		if file_exists(names[n]) {
			if !file_remove(names[n]) { return .Io }
			leftovers += 1
		}
	}
	has_snapshot, has_journal := file_exists(names[.Snapshot]), file_exists(names[.Journal])
	if !has_journal {
		if has_snapshot { return .Missing_File }
		db.chain = genesis()
		start_journal(db, names, 0) or_return
	} else {
		snapshot, journal: []u8
		ok: bool
		if has_snapshot {
			snapshot, ok = file_load(names[.Snapshot])
			if !ok { return .Io }
		}
		defer delete(snapshot)
		journal, ok = file_load(names[.Journal])
		if !ok { return .Io }
		defer delete(journal)
		db.chain, db.recovery, status = recover(&db.store, snapshot, journal, has_snapshot, options)
		if status != .Ok {
			// A journal that starts later than revision 0 needs the snapshot it started from.
			return status == .Stale_Snapshot && !has_snapshot ? .Missing_File : status
		}
		db.journal_bytes = u64(len(journal)) - db.recovery.torn_bytes - db.recovery.salvaged_bytes
		if db.recovery.frames_covered > 0 && db.recovery.frames_applied == 0 && db.recovery.torn_bytes | db.recovery.salvaged_bytes == 0 {
			start_journal(db, names, db.store.committed.revision) or_return // finish the checkpoint that was cut short
		} else {
			db.journal = file_open(names[.Journal], .Append)
			if db.journal == NO_FILE || !file_cut(db.journal, db.journal_bytes) || !file_flush(db.journal) { return .Io }
		}
	}
	db.store.managed = true
	db.recovery.leftovers = leftovers
	db.recovery.revision = db.store.committed.revision
	return .Ok
}

// Closes at once. An open transaction is dropped, exactly as if the program had ended.
close :: proc(db: ^Database) {
	file_close(&db.journal)
	file_close(&db.lock)
	crystal.store_close(&db.store)
	delete(db.folder)
	db^ = {lock = NO_FILE, journal = NO_FILE}
}

// Puts an empty journal in place that continues from db.chain, and leaves it open.
@(private)
start_journal :: proc(db: ^Database, names: Names, base: u64) -> Status {
	f := file_open(names[.New_Journal], .Write_New)
	if f == NO_FILE { return .Io }
	h := journal_header(base, db.chain)
	if db.options.stop == .Half_Journal {
		file_write(f, h[:len(h) >> 1])
		file_close(&f)
		return .Failed
	}
	ok := file_write(f, h[:]) && file_flush(f)
	file_close(&f)
	if !ok { return .Io }
	if db.options.stop == .Journal_Written { return .Failed }
	file_close(&db.journal)
	if !file_publish(names[.New_Journal], names[.Journal]) { return .Io }
	db.journal = file_open(names[.Journal], .Append)
	if db.journal == NO_FILE || !file_seek(db.journal, JOURNAL_HEADER) { return .Io }
	db.journal_bytes = JOURNAL_HEADER
	return .Ok
}

begin :: proc(db: ^Database) -> Status {
	if db.failed { return .Failed }
	return from_crystal(crystal.begin(&db.store))
}

rollback :: proc(db: ^Database) -> Status { return from_crystal(crystal.rollback(&db.store)) }

// The frame is built and written before anything becomes visible. If the write fails the transaction is rolled back; if
// what reached the disk is then unknown, the database refuses further writes until it is opened again.
commit :: proc(db: ^Database) -> (revision: u64, status: Status) {
	s := &db.store
	if !s.open { return s.committed.revision, .No_Transaction }
	if s.log_ops == 0 {
		revision, _ = crystal.publish(s)
		return revision, .Unchanged
	}
	if db.failed { crystal.rollback(s); return s.committed.revision, .Failed }
	f := Frame{revision = s.working.revision, operations = s.log_ops, issued = s.issued, records = s.working.records, triples = s.working.triples, payload = s.log.base[:s.log_len]}
	h := frame_header(&f, db.chain)
	written := file_write(db.journal, h[:]) && file_write(db.journal, f.payload)
	if !written || (db.options.sync == .Flush && !file_flush(db.journal)) {
		// A failed flush leaves the content of the file unknown, so taking the bytes back is not enough to carry on.
		if written || !file_cut(db.journal, db.journal_bytes) || !file_flush(db.journal) { db.failed = true }
		crystal.rollback(s)
		return s.committed.revision, .Io
	}
	db.journal_bytes += u64(FRAME_HEADER + len(f.payload))
	db.chain = f.digest
	revision, _ = crystal.publish(s)
	return revision, .Ok
}

// Writes the committed state as one snapshot and starts an empty journal. Drops the bytes that updates left in the heap
// first, unless somebody holds an older revision.
checkpoint :: proc(db: ^Database) -> (revision: u64, status: Status) {
	s := &db.store
	revision = s.committed.revision
	if s.open { return revision, .Transaction_Open }
	if db.failed { return revision, .Failed }
	names := names_make(db.folder)
	defer names_delete(names)
	if s.committed.heap_top > s.committed.heap_live { _ = crystal.compact(s) } // a refusal only means the heap stays as it is
	if db.options.sync != .Flush && !file_flush(db.journal) { db.failed = true; return revision, .Io }

	f := file_open(names[.New_Snapshot], .Write_New)
	if f == NO_FILE { return revision, .Io }
	seal, ok := snapshot_write(f, s, &s.committed, db.chain)
	if ok && db.options.stop == .Half_Snapshot {
		size, _ := file_size(f)
		file_cut(f, size >> 1)
		file_close(&f)
		db.failed = true
		return revision, .Failed
	}
	ok = ok && file_flush(f)
	file_close(&f)
	if ok { // read it back before it replaces anything
		data, loaded := file_load(names[.New_Snapshot])
		defer delete(data)
		again, checked := snapshot_check(data)
		ok = loaded && checked == .Ok && again == seal
	}
	if !ok { file_remove(names[.New_Snapshot]); return revision, .Io }
	if db.options.stop == .Snapshot_Written { db.failed = true; return revision, .Failed }
	if !file_publish(names[.New_Snapshot], names[.Snapshot]) { return revision, .Io }
	if db.options.stop == .Snapshot_Published { db.failed = true; return revision, .Failed }
	status = start_journal(db, names, revision)
	if status != .Ok { db.failed = true }
	return
}

// Rebuilds the last committed state from the files alone, into a second store, and says whether it is the state in memory.
// The files are only read. Needs memory for a second copy.
verify_disk :: proc(db: ^Database) -> (same: bool, status: Status) {
	names := names_make(db.folder)
	defer names_delete(names)
	has_snapshot := file_exists(names[.Snapshot])
	snapshot, journal: []u8
	defer delete(snapshot)
	defer delete(journal)
	ok := true
	if has_snapshot { snapshot, ok = file_load(names[.Snapshot]) }
	if ok { journal, ok = file_load(names[.Journal]) }
	if !ok { return false, .Io }
	other: crystal.Store
	if crystal.store_open(&other, db.options.config) != .Ok { return false, .Capacity }
	defer crystal.store_close(&other)
	chain, r := recover(&other, snapshot, journal, has_snapshot, {config = db.options.config}) or_return
	if r.torn_bytes != 0 { return false, .Damaged_Journal }
	return chain == db.chain && crystal.state_digest(&other, &other.committed) == crystal.state_digest(&db.store, &db.store.committed), .Ok
}

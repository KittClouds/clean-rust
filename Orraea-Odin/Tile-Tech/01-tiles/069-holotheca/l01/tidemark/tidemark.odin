// TIDEMARK: keeps banks in step with an L00 database. l01/SEMANTICS.md says what everything here means.
//
// Two calls do the work. `commit` takes the place of chronicle.commit and tells the banks what changed. `pump` does a slice
// of building or checking; call it whenever there is time, also while a transaction is open. Like L00, one thread at a time.
// Close the layer before the database.
package holotheca_tidemark

import "core:mem"
import chronicle "../../src/chronicle"
import crystal "../../src/crystal"

Triple :: crystal.Triple

// One state of the database. The digest is needed too: after a damaged end is dropped, revision numbers are given out again.
Mark :: struct { revision: u64, chain: chronicle.Digest }

// The slot a bank plugs into. SEMANTICS.md has the rules, `audition` tests them.
Maker :: struct {
	bytes: int, // an empty bank is this many zeros, on a 64-byte boundary
	most:  u64, // links a bank may hold and still answer; 0 for no limit
	user:  rawptr,
	takes: proc(user: rawptr, t: Triple) -> bool, // nil takes every link
	write: proc(user: rawptr, bank: []u8, t: Triple, by: int), // by is +1 or -1
}

Options :: struct {
	feed_bytes: int, // room for commits collected during a build; a power of two
	max_held:   u64, // commits a pin may outlive
	max_tries:  int,
}

// A pin keeps every page that later commits replace: about 100 KB for a commit of ten scattered links, so 4096 commits can
// hold 400 MB.
DEFAULT_OPTIONS :: Options{feed_bytes = 1 << 24, max_held = 1 << 12, max_tries = 4}
MAX_BANK :: 1 << 30

Phase :: enum u8 { Waiting, Building, Catching_Up, Checking, Live, Given_Up }

// Why the last attempt ended.
Why :: enum u8 { None, Feed_Full, Pin_Too_Old, Pin_Lost, Missed_Commit, Difference }

Status :: enum u8 { Ok, Invalid, Capacity, No_Such_Bank, Not_Ready, Behind, Overfull, Transaction_Open }

Progress :: enum u8 {
	Idle,    // nothing to do
	Working, // call again
	Blocked, // no pin was free; somebody else has to release one
}

Handle :: struct { slot: int, serial: u64 }

@(private)
Bank :: struct {
	serial:      u64, // 0 when the slot is free
	maker:       Maker,
	bytes:       []u8,
	links:       u64,
	at, checked: Mark,
	phase:       Phase,
	why:         Why,
	tries:       int,
	published:   bool,
	recheck:     bool,
}

Layer :: struct {
	db:            ^chronicle.Database,
	options:       Options,
	seen:          Mark, // the last state this layer knows of
	banks:         [dynamic]Bank,
	serial:        u64,
	turn:          int,  // the bank being built or checked, or -1
	last:          int,  // whose turn it was before
	feed:          Feed,
	holding:       bool, // a pin
	snap:          crystal.Snapshot,
	base:          Mark, // of the pinned state
	walk:          crystal.Triple_Cursor,
	frozen, fresh: []u8, // the check: the bank as it was at base, and one built from nothing
	frozen_links:  u64,
	fresh_links:   u64,
}

now :: proc "contextless" (db: ^chronicle.Database) -> Mark { return {db.store.committed.revision, db.chain} }

open :: proc(l: ^Layer, db: ^chronicle.Database, options := DEFAULT_OPTIONS) -> Status {
	l^ = {db = db, options = options, turn = -1, last = -1, seen = now(db)}
	o := &l.options
	if o.feed_bytes < 1 << 10 || o.feed_bytes > 1 << 32 || o.feed_bytes & (o.feed_bytes - 1) != 0 || o.max_held == 0 || o.max_tries < 1 { return .Invalid }
	return feed_open(&l.feed, o.feed_bytes) ? .Ok : .Capacity
}

close :: proc(l: ^Layer) {
	if l.db != nil { let_go(l) }
	for b in l.banks { delete(b.bytes) }
	delete(l.banks)
	delete(l.frozen)
	delete(l.fresh)
	feed_close(&l.feed)
	l^ = {turn = -1, last = -1}
}

@(private)
make_bank :: proc(bytes: int) -> ([]u8, bool) {
	b, err := mem.make_aligned([]u8, bytes, 64)
	return b, err == nil
}

add :: proc(l: ^Layer, maker: Maker) -> (h: Handle, status: Status) {
	if maker.bytes < 1 || maker.bytes > MAX_BANK || maker.write == nil { return {}, .Invalid }
	for old in ([2]^[]u8{&l.frozen, &l.fresh}) { // a check may be under way in them
		if len(old) >= maker.bytes { continue }
		more, ok := make_bank(maker.bytes)
		if !ok { return {}, .Capacity }
		copy(more, old^)
		delete(old^)
		old^ = more
	}
	bytes, ok := make_bank(maker.bytes)
	if !ok { return {}, .Capacity }
	slot := 0
	for slot < len(l.banks) && l.banks[slot].serial != 0 { slot += 1 }
	if slot == len(l.banks) {
		if _, err := append(&l.banks, Bank{}); err != nil { delete(bytes); return {}, .Capacity }
	}
	l.serial += 1
	l.banks[slot] = {serial = l.serial, maker = maker, bytes = bytes}
	return {slot, l.serial}, .Ok
}

@(private)
find :: proc "contextless" (l: ^Layer, h: Handle) -> ^Bank {
	if h.serial == 0 || h.slot < 0 || h.slot >= len(l.banks) || l.banks[h.slot].serial != h.serial { return nil }
	return &l.banks[h.slot]
}

drop :: proc(l: ^Layer, h: Handle) -> Status {
	b := find(l, h)
	if b == nil { return .No_Such_Bank }
	if l.turn == h.slot { let_go(l) }
	delete(b.bytes)
	b^ = {}
	return .Ok
}

// ---- commits

// chronicle.commit, and then the banks. What it returns is about the database only: no bank can make a commit fail.
commit :: proc(l: ^Layer) -> (revision: u64, status: chronicle.Status) {
	sync(l)
	s := &l.db.store
	log := Log{s.log.base[:s.log_len], s.log_ops} // stays readable until the next transaction begins
	revision, status = chronicle.commit(l.db)
	if status != .Ok { return }
	l.seen = now(l.db)
	for &b in l.banks {
		if b.serial == 0 || (b.phase != .Live && b.phase != .Checking) { continue }
		c := log
		for t, by in log_next(&c) { put(&b.maker, b.bytes, &b.links, t, by) }
		b.at = l.seen
	}
	if l.turn < 0 { return }
	b := &l.banks[l.turn]
	if b.phase != .Checking && !feed_push(&l.feed, &b.maker, log, l.seen) {
		fail(l, .Feed_Full)
	} else if l.holding && revision - l.base.revision > l.options.max_held {
		fail(l, .Pin_Too_Old)
	}
	return
}

@(private)
put :: #force_inline proc(m: ^Maker, bank: []u8, links: ^u64, t: Triple, by: int) {
	if m.takes != nil && !m.takes(m.user, t) { return }
	m.write(m.user, bank, t, by)
	links^ += u64(by) // wraps for -1
}

// Somebody used chronicle.commit directly, or opened the database again: what changed is unknown, so every bank starts over.
@(private)
sync :: proc(l: ^Layer) {
	current := now(l.db)
	if current == l.seen { return }
	l.seen = current
	if l.turn >= 0 {
		b := &l.banks[l.turn]
		if b.published { let_go(l); b.phase = .Live } else { fail(l, .Missed_Commit) } // not the fault of a published bank
	}
	for &b in l.banks {
		if b.serial == 0 || b.phase != .Live { continue }
		empty(&b)
		b.phase, b.why = .Waiting, .Missed_Commit
	}
}

@(private)
empty :: proc(b: ^Bank) {
	mem.zero_slice(b.bytes)
	b.links, b.at, b.checked, b.published, b.recheck = 0, {}, {}, false, false
}

@(private)
let_go :: proc(l: ^Layer) {
	if l.holding { crystal.unpin(&l.db.store, &l.snap) }
	l.holding = false
	feed_clear(&l.feed)
	l.turn = -1
}

// Ends the attempt under way. A published bank whose check could not finish is as good as it was before; a bank that failed
// its check is not.
@(private)
fail :: proc(l: ^Layer, why: Why) {
	b := &l.banks[l.turn]
	let_go(l)
	b.why = why
	if b.published && why != .Difference { b.phase = .Live; return }
	b.tries += 1
	empty(b)
	b.phase = why == .Difference || b.tries >= l.options.max_tries ? .Given_Up : .Waiting
}

// ---- building and checking

// Does up to `budget` links of work. A collected commit is always applied whole, however long it is.
pump :: proc(l: ^Layer, budget: int) -> Progress {
	links := max(budget, 1)
	sync(l)
	if l.turn < 0 { return next_turn(l) }
	b := &l.banks[l.turn]
	if l.holding && !crystal.pinned(&l.db.store, &l.snap) { fail(l, .Pin_Lost); return .Working }
	#partial switch b.phase {
	case .Building:
		if !walk(l, &b.maker, b.bytes, &b.links, links) { return .Working }
		crystal.unpin(&l.db.store, &l.snap)
		l.holding = false
		b.at, b.phase = l.base, .Catching_Up
	case .Catching_Up:
		for done := 0; done < links; {
			mark, changes, ok := feed_pop(&l.feed)
			if !ok { return check(l) }
			for _ in 0 ..< changes {
				t, by := feed_change(&l.feed)
				b.maker.write(b.maker.user, b.bytes, t, by) // `takes` was asked when it was collected
				b.links += u64(by)
			}
			b.at = mark
			done += 1 + int(changes)
		}
	case .Checking:
		if !walk(l, &b.maker, l.fresh, &l.fresh_links, links) { return .Working }
		size := len(b.bytes)
		if l.frozen_links != l.fresh_links || mem.compare(l.frozen[:size], l.fresh[:size]) != 0 { fail(l, .Difference); return .Working }
		b.checked, b.published, b.phase, b.tries, b.why = l.base, true, .Live, 0, .None
		let_go(l)
	}
	return .Working
}

@(private)
hold :: proc(l: ^Layer) -> bool {
	snap, status := crystal.pin(&l.db.store)
	if status != .Ok { return false }
	l.snap, l.holding, l.base = snap, true, l.seen
	l.walk = crystal.triples_begin(&l.db.store, &l.snap.state)
	return true
}

@(private)
next_turn :: proc(l: ^Layer) -> Progress {
	for _ in 0 ..< len(l.banks) {
		l.last = l.last + 1 < len(l.banks) ? l.last + 1 : 0
		b := &l.banks[l.last]
		if b.serial == 0 || !(b.phase == .Waiting || (b.phase == .Live && b.recheck)) { continue }
		l.turn = l.last
		if b.phase == .Live {
			if check(l) == .Blocked { l.turn = -1; return .Blocked }
			return .Working
		}
		if !hold(l) { l.turn = -1; return .Blocked }
		b.phase = .Building // from here on commit fills the feed
		return .Working
	}
	return .Idle
}

// The bank stands for the committed state right now. Keep a copy, and build the same state from nothing beside it.
@(private)
check :: proc(l: ^Layer) -> Progress {
	if !hold(l) { return .Blocked }
	b := &l.banks[l.turn]
	copy(l.frozen, b.bytes)
	l.frozen_links = b.links
	mem.zero_slice(l.fresh)
	l.fresh_links = 0
	b.phase, b.recheck = .Checking, false
	return .Working
}

@(private)
walk :: proc(l: ^Layer, m: ^Maker, bank: []u8, links: ^u64, budget: int) -> (done: bool) {
	for _ in 0 ..< budget {
		t, _, more := crystal.triples_next(&l.walk)
		if !more { return true }
		put(m, bank[:m.bytes], links, t, 1)
	}
	return false
}

// Asks for a bank that is live to be compared with a fresh one again. It goes on answering meanwhile.
recheck :: proc(l: ^Layer, h: Handle) -> Status {
	b := find(l, h)
	if b == nil { return .No_Such_Bank }
	if !b.published { return .Not_Ready }
	b.recheck = true
	return .Ok
}

// Forgets the failed attempts so far, and gives a bank that was given up another turn.
retry :: proc(l: ^Layer, h: Handle) -> Status {
	sync(l) // a commit missed before this call must not use up the new attempt
	b := find(l, h)
	if b == nil { return .No_Such_Bank }
	b.tries = 0
	if b.phase == .Given_Up { b.phase = .Waiting }
	return .Ok
}

// ---- reading

View :: struct {
	bytes:       []u8, // valid until the next commit, pump, drop or close
	links:       u64,
	at, checked: Mark,
}

// Only a bank that stands for the committed state of this moment.
read_current :: proc(l: ^Layer, h: Handle) -> (v: View, status: Status) {
	v, status = read_stated(l, h)
	if status != .Ok { return }
	if l.db.store.open { return {}, .Transaction_Open }
	if v.at != now(l.db) { return {}, .Behind }
	return
}

// Any published bank. The answer is about the state v.at, and the caller has to say so.
read_stated :: proc(l: ^Layer, h: Handle) -> (v: View, status: Status) {
	b := find(l, h)
	if b == nil { return {}, .No_Such_Bank }
	if !b.published { return {}, .Not_Ready }
	if b.maker.most != 0 && b.links > b.maker.most { return {}, .Overfull }
	return {b.bytes, b.links, b.at, b.checked}, .Ok
}

Report :: struct {
	phase:       Phase,
	why:         Why,
	tries:       int,
	links:       u64,
	at, checked: Mark,
}

report :: proc(l: ^Layer, h: Handle) -> (r: Report, status: Status) {
	b := find(l, h)
	if b == nil { return {}, .No_Such_Bank }
	return {b.phase, b.why, b.tries, b.links, b.at, b.checked}, .Ok
}

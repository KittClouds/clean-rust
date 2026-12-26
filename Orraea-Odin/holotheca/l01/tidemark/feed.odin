package holotheca_tidemark

import chronicle "../../src/chronicle"
import crystal "../../src/crystal"

// The operations of one transaction, as L00 writes them to its journal.
@(private)
Log :: struct { bytes: []u8, ops: u32 }

// The next link that was added or removed. Records do not matter to a bank, because a link can only name live ones.
@(private)
log_next :: proc(c: ^Log) -> (t: Triple, by: int, ok: bool) {
	for c.ops > 0 {
		b := c.bytes
		c.ops -= 1
		size: int
		switch b[0] {
		case crystal.LOG_INSERT, crystal.LOG_UPDATE: size = 12 + int(b[2]) + int(crystal.get32(b, 8))
		case crystal.LOG_DELETE: size = 8
		case crystal.LOG_ADD, crystal.LOG_REMOVE:
			c.bytes = b[16:]
			return {crystal.Id(crystal.get32(b, 4)), crystal.Id(crystal.get32(b, 8)), crystal.Id(crystal.get32(b, 12))}, b[0] == crystal.LOG_ADD ? 1 : -1, true
		case: panic("TIDEMARK does not know this L00 operation")
		}
		c.bytes = b[size:]
	}
	return
}

// Commits collected while a bank is being built: a ring of 16-byte cells. Each commit is three cells of heading, then one
// cell for each link it added or removed. Real memory is only used as far as the ring has been filled.
@(private)
Cell :: [4]u32

@(private)
Feed :: struct {
	memory:     crystal.Region,
	cells:      u64, // a power of two
	head, tail: u64, // only ever grow until the ring is empty; the low bits are the place
}

@(private)
feed_open :: proc(f: ^Feed, bytes: int) -> bool {
	f.cells = u64(bytes) >> 4
	return crystal.region_open(&f.memory, u64(bytes))
}

@(private)
feed_close :: proc(f: ^Feed) { crystal.region_close(&f.memory) }

@(private)
feed_clear :: proc(f: ^Feed) { f.head, f.tail = 0, 0 }

@(private)
cell :: #force_inline proc(f: ^Feed, at: u64) -> ^Cell { return &([^]Cell)(f.memory.base)[at & (f.cells - 1)] }

// False when it does not fit; the feed is of no use after that.
@(private)
feed_push :: proc(f: ^Feed, m: ^Maker, log: Log, mark: Mark) -> bool {
	heading := f.tail
	feed_room(f, 3) or_return
	f.tail += 3
	c := log
	for t in log_next_taken(&c, m) {
		feed_room(f, 1) or_return
		cell(f, f.tail)^ = {u32(t.t.s), u32(t.t.r), u32(t.t.o), u32(t.by)}
		f.tail += 1
	}
	chain := transmute([2]Cell)mark.chain
	cell(f, heading)^ = {u32(f.tail - heading - 3), 0, u32(mark.revision), u32(mark.revision >> 32)}
	cell(f, heading + 1)^, cell(f, heading + 2)^ = chain[0], chain[1]
	return true
}

@(private)
Change :: struct { t: Triple, by: i32 }

@(private)
log_next_taken :: proc(c: ^Log, m: ^Maker) -> (change: Change, ok: bool) {
	for t, by in log_next(c) { if m.takes == nil || m.takes(m.user, t) { return {t, i32(by)}, true } }
	return
}

@(private)
feed_room :: #force_inline proc(f: ^Feed, cells: u64) -> bool {
	return f.tail + cells - f.head <= f.cells && crystal.region_need(&f.memory, min(f.tail + cells, f.cells) << 4)
}

// The oldest commit; its changes follow, one feed_change each.
@(private)
feed_pop :: proc(f: ^Feed) -> (mark: Mark, changes: u32, ok: bool) {
	if f.head == f.tail { feed_clear(f); return }
	h := cell(f, f.head)^
	mark = {u64(h[2]) | u64(h[3]) << 32, transmute(chronicle.Digest)[2]Cell{cell(f, f.head + 1)^, cell(f, f.head + 2)^}}
	f.head += 3
	return mark, h[0], true
}

@(private)
feed_change :: #force_inline proc(f: ^Feed) -> (t: Triple, by: int) {
	c := cell(f, f.head)^
	f.head += 1
	return {crystal.Id(c[0]), crystal.Id(c[1]), crystal.Id(c[2])}, int(i32(c[3]))
}

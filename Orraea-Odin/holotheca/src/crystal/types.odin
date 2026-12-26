// CRYSTAL: exact records and an exact graph, held in copy-on-write pages.
// fixtures/SEMANTICS.md says what every operation means; the code here says only how.
package holotheca_crystal

Id :: distinct u32 // 0 is never a record
Kind :: enum u8 { None = 0, Entity = 1, Relation = 2 }

Status :: enum u8 {
	Ok,
	Unchanged,
	Exists,
	Absent,
	Retired,         // issued once, not live now
	Unknown,         // never issued
	Wrong_Kind,
	In_Use,          // a triple still mentions the record
	Stale,
	Invalid,
	Too_Large,
	Capacity,
	No_Transaction,
	Transaction_Open,
	Pinned,          // maintenance has to wait until every snapshot is released
	Managed,         // this store belongs to a database on disk; use that database's procedures
	Corrupt,
}

MAX_KEY :: 255
MAX_PAYLOAD :: 1 << 20
MAX_ID :: u32(0xFFFF_FFFE)

Triple :: struct { s, r, o: Id }

Record :: struct {
	id:       Id,
	kind:     Kind,
	revision: u64,
	key:      []u8, // views into the store: valid until the next compaction or close
	payload:  []u8,
}

Config :: struct {
	max_records, max_triples: u64, // live
	max_ids:                  u32, // ever issued
	max_pages:                u32,
	max_heap, max_log:        u64, // bytes
	key_hash_mask:            u64, // tests set this to 0 to make every key collide
}

DEFAULT_CONFIG :: Config {
	max_records   = u64(MAX_ID),
	max_triples   = u64(MAX_ID),
	max_ids       = MAX_ID,
	max_pages     = 1 << 22, // 16 GiB
	max_heap      = 1 << 36,
	max_log       = 1 << 32,
	key_hash_mask = ~u64(0),
}

// Everything that makes one revision. Copying it is taking a snapshot; the pages it names are never written again.
State :: struct {
	revision:                 u64,
	issued:                   u32,
	records, triples:         u64,
	record_sum, triple_sum:   u64, // order-free sums over what is live; WITNESS recomputes them
	heap_top, heap_live:      u64,
	forward, reverse, keys:   Tree,
	rows:                     [32]u32,
}

MAX_PINS :: 64

Store :: struct {
	config:               Config,
	pool:                 Pool,
	heap:                 Region,
	log:                  Region, // the open transaction, as bytes that can be replayed
	log_len:              u64,
	log_ops:              u32,
	committed, working:   State,
	open:                 bool, // a transaction is open
	managed:              bool,
	issued:               u32,  // never goes back while the store is open, not even on rollback
	pins:                 [MAX_PINS]u64, // revision + 1, or 0 when free
	pin_serial:           [MAX_PINS]u64,
}

mix64 :: #force_inline proc "contextless" (v: u64) -> u64 {
	z := v
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

fold64 :: #force_inline proc "contextless" (h, v: u64) -> u64 { return mix64((h ~ v) + 0x9E37_79B9_7F4A_7C15) }

// Little-endian words, so the result does not depend on alignment.
hash_bytes :: proc "contextless" (b: []u8) -> u64 {
	h := fold64(0x484F_4C4F_5448_4543, u64(len(b)))
	i := 0
	for ; i + 8 <= len(b); i += 8 { h = fold64(h, get64(b, i)) }
	last: u64
	for c, k in b[i:] { last |= u64(c) << uint(k * 8) }
	return fold64(h, last)
}

triple_hash :: #force_inline proc "contextless" (s, r, o: Id, born: u64) -> u64 {
	return fold64(fold64(u64(s) << 32 | u64(r), u64(o)), born)
}

record_hash :: proc "contextless" (id: Id, kind: Kind, revision: u64, key, payload: []u8) -> u64 {
	return fold64(fold64(fold64(u64(id) << 8 | u64(kind), revision), hash_bytes(key)), hash_bytes(payload))
}

get32 :: #force_inline proc "contextless" (b: []u8, at: int) -> u32 {
	return u32(b[at]) | u32(b[at + 1]) << 8 | u32(b[at + 2]) << 16 | u32(b[at + 3]) << 24
}
get64 :: #force_inline proc "contextless" (b: []u8, at: int) -> u64 { return u64(get32(b, at)) | u64(get32(b, at + 4)) << 32 }
put32 :: #force_inline proc "contextless" (b: []u8, at: int, v: u32) {
	b[at], b[at + 1], b[at + 2], b[at + 3] = u8(v), u8(v >> 8), u8(v >> 16), u8(v >> 24)
}
put64 :: #force_inline proc "contextless" (b: []u8, at: int, v: u64) { put32(b, at, u32(v)); put32(b, at + 4, u32(v >> 32)) }

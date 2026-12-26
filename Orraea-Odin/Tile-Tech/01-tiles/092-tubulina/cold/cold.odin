package tb_cold

// Snapshot file: 64-byte header, receipts of 64 bytes, SHA-256 over all of that. Little-endian, tied to this layout.
// The digest has no key: it shows damage and careless edits. Someone who recomputes digest and chain can still forge a
// file, so compare the digest with one kept elsewhere when that matters.

import "core:crypto/sha2"
import "core:mem"
import "core:os"
import tb "../src"

COLD_MAGIC   :: u32(0x5455_4331) // "TUC1"
COLD_VERSION :: u32(1)
DIGEST       :: 32
RECORD       :: size_of(tb.Tubulin_Receipt_64)

Header :: struct #align(64) {
	magic:      u32,
	version:    u32,
	count:      u64,
	seed:       u64,
	final_root: u64,
	reserved:   [4]u64, // always zero
}
#assert(size_of(Header) == 64)

Verdict :: enum u8 {
	OK,
	UNREADABLE,
	LENGTH,
	DIGEST,
	HEADER,
	RECORD, // a field that no operation can have written
	CHAIN,  // epoch or origin_root does not follow from the record before
}

digest_of :: proc(data: []u8) -> (out: [DIGEST]u8) {
	c: sha2.Context_256
	sha2.init_256(&c)
	sha2.update(&c, data)
	sha2.final(&c, out[:])
	return out
}

snapshot_bytes :: proc(count: int) -> int {
	return size_of(Header) + count * RECORD + DIGEST
}

// buf must have exactly snapshot_bytes(len(receipts)) bytes.
encode :: proc(buf: []u8, seed: u64, receipts: []tb.Tubulin_Receipt_64) -> bool {
	if len(buf) != snapshot_bytes(len(receipts)) { return false }
	h := Header{magic = COLD_MAGIC, version = COLD_VERSION, count = u64(len(receipts)), seed = seed, final_root = seed}
	if len(receipts) > 0 { h.final_root = receipts[len(receipts) - 1].origin_root }
	mem.copy(&buf[0], &h, size_of(Header))
	for i in 0..<len(receipts) {
		mem.copy(&buf[size_of(Header) + i * RECORD], &receipts[i], RECORD)
	}
	reseal(buf)
	return true
}

reseal :: proc(buf: []u8) {
	d := digest_of(buf[:len(buf) - DIGEST])
	copy(buf[len(buf) - DIGEST:], d[:])
}

// Checks everything and replays the chain. Copies the receipts out only when the whole file is good.
decode :: proc(data: []u8, seed: u64, out: []tb.Tubulin_Receipt_64 = nil) -> (count: int, v: Verdict) {
	if len(data) < snapshot_bytes(0) || (len(data) - size_of(Header) - DIGEST) & (RECORD - 1) != 0 { return 0, .LENGTH }
	d := digest_of(data[:len(data) - DIGEST])
	if mem.compare(d[:], data[len(data) - DIGEST:]) != 0 { return 0, .DIGEST }
	h: Header
	mem.copy(&h, &data[0], size_of(Header))
	if h.magic != COLD_MAGIC || h.version != COLD_VERSION || h.seed != seed || h.reserved != {} { return 0, .HEADER }
	n := (len(data) - size_of(Header) - DIGEST) >> 6
	if h.count != u64(n) { return 0, .LENGTH }
	root := seed
	for i in 0..<n {
		r: tb.Tubulin_Receipt_64
		mem.copy(&r, &data[size_of(Header) + i * RECORD], RECORD)
		if r.magic != tb.MAGIC || r.organ > max(tb.Organ) || r.status > max(tb.Status) || r.flags_u16 != 0 || r.version_u8 != tb.VERSION { return 0, .RECORD }
		if r.state_epoch != u64(i) + 1 || r.origin_root != tb.receipt_root(root, &r) { return 0, .CHAIN }
		root = r.origin_root
	}
	if h.final_root != root { return 0, .CHAIN }
	if len(out) >= n {
		for i in 0..<n {
			mem.copy(&out[i], &data[size_of(Header) + i * RECORD], RECORD)
		}
	}
	return n, .OK
}

// Written under another name first, then renamed.
save :: proc(path: string, seed: u64, receipts: []tb.Tubulin_Receipt_64) -> bool {
	buf := make([]u8, snapshot_bytes(len(receipts)))
	defer delete(buf)
	if !encode(buf, seed, receipts) { return false }
	temp, e := mem.make([]u8, len(path) + 4)
	if e != nil { return false }
	defer delete(temp)
	copy(temp, path)
	copy(temp[len(path):], ".tmp")
	if os.write_entire_file(string(temp), buf) != nil { return false }
	return os.rename(string(temp), path) == nil
}

load :: proc(path: string, seed: u64, out: []tb.Tubulin_Receipt_64 = nil) -> (count: int, v: Verdict) {
	data, e := os.read_entire_file(path, context.allocator)
	if e != nil { return 0, .UNREADABLE }
	defer delete(data)
	return decode(data, seed, out)
}

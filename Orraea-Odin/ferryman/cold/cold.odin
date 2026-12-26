package cold

import "core:crypto/sha2"
import "core:os"
import "core:strings"
import fm "../src"

// COLD: a chain of receipts in one file.
//   0   8  magic "FERRYMN1"
//   8   8  number of receipts
//   16  8  root the chain starts from
//   24  8  root the chain ends with
//   32  64 per receipt, little endian, in the order of the struct
//   end 32 SHA-256 of everything before it
// Loading checks length, digest, header, field values and the chain. That exposes damage and careless edits. It is not
// a signature: someone who can rewrite the file can also compute a new chain and a new digest. Keep the digest or
// the last root somewhere else to guard against that.

#assert(ODIN_ENDIAN == .Little)

MAGIC  :: u64(0x314E_4D59_5252_4546) // "FERRYMN1" as bytes
HEADER :: 32
DIGEST :: 32
RECORD :: size_of(fm.Ferryman_Receipt_64)

@(private)
sha256 :: proc(data: []u8) -> (d: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, data)
	sha2.final(&ctx, d[:])
	return d
}

encode :: proc(receipts: []fm.Ferryman_Receipt_64, start: u64, allocator := context.allocator) -> []u8 {
	size := HEADER + len(receipts) * RECORD
	out := make([]u8, size + DIGEST, allocator)
	last := receipts[len(receipts) - 1].origin_root if len(receipts) > 0 else start
	head := transmute([HEADER]u8)[4]u64{MAGIC, u64(len(receipts)), start, last}
	copy(out, head[:])
	for r, i in receipts {
		raw := transmute([RECORD]u8)r
		copy(out[HEADER + i * RECORD:], raw[:])
	}
	sum := sha256(out[:size])
	copy(out[size:], sum[:])
	return out
}

// Refuses the whole file at the first thing that is wrong.
decode :: proc(data: []u8, allocator := context.allocator) -> (receipts: []fm.Ferryman_Receipt_64, ok: bool) {
	body := len(data) - HEADER - DIGEST
	if body < 0 || body & (RECORD - 1) != 0 { return nil, false }
	sum := sha256(data[:HEADER + body])
	if string(sum[:]) != string(data[HEADER + body:]) { return nil, false }
	raw_head: [HEADER]u8
	copy(raw_head[:], data)
	head := transmute([4]u64)raw_head
	if head[0] != MAGIC || head[1] != u64(body >> 6) { return nil, false }
	list := make([]fm.Ferryman_Receipt_64, body >> 6, allocator)
	defer if !ok { delete(list, allocator) }
	root := head[2]
	for &r, i in list {
		raw: [RECORD]u8
		copy(raw[:], data[HEADER + i * RECORD:])
		// checked as bytes first, so no enum ever holds a value it does not have
		if raw[60] < 1 || raw[60] > u8(max(fm.Solver)) || raw[61] < 1 || raw[61] > u8(max(fm.Status)) { return nil, false }
		r = transmute(fm.Ferryman_Receipt_64)raw
		if r.reserved != 0 || !fm.receipt_verify(r, root) { return nil, false }
		root = r.origin_root
	}
	if root != head[3] { return nil, false }
	return list, true
}
#assert(offset_of(fm.Ferryman_Receipt_64, solver_used) == 60 && offset_of(fm.Ferryman_Receipt_64, status) == 61)

// Writes a second file and renames it, so an interrupted store leaves the old file whole.
store :: proc(path: string, receipts: []fm.Ferryman_Receipt_64, start := fm.FERRYMAN_ORIGIN) -> bool {
	data := encode(receipts, start)
	defer delete(data)
	fresh := strings.concatenate({path, ".new"})
	defer delete(fresh)
	return os.write_entire_file(fresh, data) == nil && os.rename(fresh, path) == nil
}

load :: proc(path: string, allocator := context.allocator) -> (receipts: []fm.Ferryman_Receipt_64, ok: bool) {
	data, err := os.read_entire_file(path, context.allocator)
	defer delete(data)
	if err != nil { return nil, false }
	return decode(data, allocator)
}

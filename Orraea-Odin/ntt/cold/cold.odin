// A file of receipts that cannot be changed by accident. Header 32 bytes, receipts 64 each, SHA-256 32.
package ntt_cold

import "base:runtime"
import "core:crypto/sha2"
import "core:mem"
import ntt "../src"

MAGIC :: u64(0x3130_5041_4E53_544E) // "NTSNAP01"
HEADER :: 32
DIGEST :: 32

Header :: struct {
	magic:      u64,
	version:    u32,
	count:      u32,
	start_root: u64, // the chain value before the first receipt
	end_root:   u64,
}
#assert(size_of(Header) == HEADER)

Error :: enum { None, Wrong_Size, Wrong_Checksum, Wrong_Header, Wrong_Field, Broken_Chain, No_Room }

snapshot_size :: proc "contextless" (count: int) -> int { return HEADER + 64 * count + DIGEST }

sha256 :: proc(data: []u8) -> (sum: [DIGEST]u8) {
	h: sha2.Context_256
	sha2.init_256(&h)
	sha2.update(&h, data)
	sha2.final(&h, sum[:])
	return
}

// The fields with a fixed range: 56 is the mode, 57 the status, 58 the flags, 59 to 63 are spare.
@(private)
fields_ok :: proc "contextless" (raw: []u8) -> bool {
	for b in raw[59:64] { if b != 0 { return false } }
	return raw[56] >= 1 && raw[56] <= u8(max(ntt.Mode)) && raw[57] >= 1 && raw[57] <= u8(max(ntt.Status)) && raw[58] <= ntt.FLAG_TIED_PEAK
}

// Returns the bytes used, or 0 if the receipts are not one unbroken, well-formed chain from start_root, or buf is too small.
snapshot_write :: proc(buf: []u8, receipts: []ntt.Ntt_Receipt_64, start_root: u64) -> int {
	size := snapshot_size(len(receipts))
	if len(receipts) == 0 || len(buf) < size || ntt.chain_length(receipts, start_root) != len(receipts) { return 0 }
	for &r in receipts { if !fields_ok(mem.ptr_to_bytes(&r)) { return 0 } }
	h := Header{MAGIC, 1, u32(len(receipts)), start_root, receipts[len(receipts) - 1].origin_root}
	runtime.mem_copy_non_overlapping(raw_data(buf), &h, HEADER)
	runtime.mem_copy_non_overlapping(&buf[HEADER], raw_data(receipts), 64 * len(receipts))
	sum := sha256(buf[:size - DIGEST])
	copy(buf[size - DIGEST:], sum[:])
	return size
}

// Checks size, checksum, header, every field that has a fixed range, and the whole chain.
snapshot_read :: proc(data: []u8, out: []ntt.Ntt_Receipt_64) -> (h: Header, err: Error) {
	if len(data) < snapshot_size(1) || (len(data) - HEADER - DIGEST) & 63 != 0 { return {}, .Wrong_Size }
	body := data[:len(data) - DIGEST]
	sum := sha256(body)
	if mem.compare(sum[:], data[len(body):]) != 0 { return {}, .Wrong_Checksum }
	runtime.mem_copy_non_overlapping(&h, raw_data(data), HEADER)
	if h.magic != MAGIC || h.version != 1 || snapshot_size(int(h.count)) != len(data) { return {}, .Wrong_Header }
	if len(out) < int(h.count) { return {}, .No_Room }
	receipts := out[:h.count]
	for &r, i in receipts {
		raw := body[HEADER + 64 * i:][:64]
		if !fields_ok(raw) { return {}, .Wrong_Field } // as bytes, before they become enums
		runtime.mem_copy_non_overlapping(&r, raw_data(raw), 64)
	}
	if ntt.chain_length(receipts, h.start_root) != len(receipts) || receipts[len(receipts) - 1].origin_root != h.end_root { return {}, .Broken_Chain }
	return h, .None
}

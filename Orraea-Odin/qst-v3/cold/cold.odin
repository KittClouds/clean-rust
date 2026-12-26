package qst_v3_cold

import q3 "../src"
import "core:crypto/sha2"
import "core:encoding/endian"
import "core:mem"

// Mode, count, last root, every sealed receipt, SHA-256 over all of it. A receipt holds its input, so loading runs the
// tracker again from the start and compares every receipt. There is no key: this catches damage, not somebody who runs
// the tracker on other inputs.

HEAD :: 32
DIGEST :: 32
FILE_MAGIC :: u64(0x3130_3356_5453_5121) // "!QSTV301"
VERSION :: u32(1)

#assert(ODIN_ENDIAN == .Little)

Fault :: enum u8 {
	NONE,
	SIZE,
	DIGEST,
	HEADER,
	REPLAY,
}

start :: proc(mode: q3.Mode) -> q3.Chain { return {root = q3.mix(FILE_MAGIC, u64(mode))} }

snapshot_bytes :: proc(receipts: int) -> int { return HEAD + receipts * 64 + DIGEST }

@(private)
head_put :: proc(mode: q3.Mode, chain: q3.Chain, out: []u8) {
	endian.unchecked_put_u64le(out[0:], FILE_MAGIC)
	endian.unchecked_put_u32le(out[8:], VERSION)
	endian.unchecked_put_u32le(out[12:], u32(mode))
	endian.unchecked_put_u64le(out[16:], chain.epoch)
	endian.unchecked_put_u64le(out[24:], chain.root)
}

digest :: proc(image: []u8, out: []u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, image[:len(image) - DIGEST])
	sha2.final(&ctx, out)
}

encode :: proc(mode: q3.Mode, chain: q3.Chain, receipts: []q3.Receipt_64, out: []u8) -> bool {
	if len(out) != snapshot_bytes(len(receipts)) || chain.epoch != u64(len(receipts)) { return false }
	head_put(mode, chain, out)
	copy(out[HEAD:], mem.slice_to_bytes(receipts))
	digest(out, out[len(out) - DIGEST:])
	return true
}

decode :: proc(image: []u8) -> (t: q3.Tracker, chain: q3.Chain, fault: Fault) {
	if len(image) < snapshot_bytes(0) || (len(image) - snapshot_bytes(0)) % 64 != 0 { return {}, {}, .SIZE }
	sum: [DIGEST]u8
	digest(image, sum[:])
	if string(sum[:]) != string(image[len(image) - DIGEST:]) { return {}, {}, .DIGEST }
	mode := endian.unchecked_get_u32le(image[12:])
	if mode > u32(max(q3.Mode)) { return {}, {}, .HEADER }
	t.mode = q3.Mode(mode)
	chain = start(t.mode)
	for at := HEAD; at < len(image) - DIGEST; at += 64 {
		r: q3.Receipt_64
		mem.copy(&r, raw_data(image[at:]), 64)
		again := q3.step(&t, &chain, r.input)
		if mem.compare_ptrs(&again, &r, 64) != 0 { return {}, {}, .REPLAY }
	}
	head: [HEAD]u8
	head_put(t.mode, chain, head[:])
	if string(head[:]) != string(image[:HEAD]) { return {}, {}, .HEADER }
	return t, chain, .NONE
}

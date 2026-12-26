package catbox_cold

import cb "../src"
import "core:crypto/sha2"
import "core:encoding/endian"
import "core:mem"

// A snapshot is a chain that can be worked out again: seed, count, last root, every sealed receipt, SHA-256 over all of
// it. A receipt holds its request, so loading runs every experiment again and compares byte for byte. There is no key:
// this catches damage and patched files, not someone who writes a different but honest chain.

HEAD :: 32
DIGEST :: 32
FILE_MAGIC :: u64(0x3130_584F_4254_4143) // "CATBOX01"
VERSION :: u32(1)

#assert(ODIN_ENDIAN == .Little)

Fault :: enum u8 {
	NONE,
	SIZE,
	DIGEST,
	HEADER,
	RECEIPT,
}

start :: proc(seed: u64) -> cb.Chain { return {root = cb.chain_mix(FILE_MAGIC, seed)} }

snapshot_bytes :: proc(receipts: int) -> int { return HEAD + receipts * 64 + DIGEST }

@(private)
head_put :: proc(seed: u64, chain: cb.Chain, out: []u8) {
	endian.unchecked_put_u64le(out[0:], FILE_MAGIC)
	endian.unchecked_put_u32le(out[8:], VERSION)
	endian.unchecked_put_u32le(out[12:], u32(chain.epoch))
	endian.unchecked_put_u64le(out[16:], seed)
	endian.unchecked_put_u64le(out[24:], chain.root)
}

digest :: proc(image: []u8, out: []u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, image[:len(image) - DIGEST])
	sha2.final(&ctx, out)
}

encode :: proc(seed: u64, chain: cb.Chain, receipts: []cb.Catbox_Receipt_64, out: []u8) -> bool {
	if len(out) != snapshot_bytes(len(receipts)) || chain.epoch != u64(len(receipts)) { return false }
	head_put(seed, chain, out)
	copy(out[HEAD:], mem.slice_to_bytes(receipts))
	digest(out, out[len(out) - DIGEST:])
	return true
}

// Returns the chain ready to go on.
decode :: proc(image: []u8) -> (chain: cb.Chain, fault: Fault) {
	if len(image) < snapshot_bytes(0) || (len(image) - snapshot_bytes(0)) % 64 != 0 { return {}, .SIZE }
	sum: [DIGEST]u8
	digest(image, sum[:])
	if string(sum[:]) != string(image[len(image) - DIGEST:]) { return {}, .DIGEST }
	seed := endian.unchecked_get_u64le(image[16:])
	chain = start(seed)
	for i in 0 ..< (len(image) - snapshot_bytes(0)) / 64 {
		kept := image[HEAD + i * 64:][:64]
		q, ok := cb.request_from_word(endian.unchecked_get_u64le(kept[8:]))
		if !ok { return {}, .RECEIPT }
		again := cb.run(&chain, q)
		if string(mem.ptr_to_bytes(&again)) != string(kept) { return {}, .RECEIPT }
	}
	head: [HEAD]u8
	head_put(seed, chain, head[:])
	if string(head[:]) != string(image[:HEAD]) { return {}, .HEADER }
	return chain, .NONE
}

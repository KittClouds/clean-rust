package kintsugi_cold

import ks "../src"
import "core:crypto/sha2"
import "core:encoding/endian"
import "core:mem"

// Count, last root, every blueprint, SHA-256 over all of it. Loading checks the chain and then lets every picture grow and
// heal again. There is no key: this catches damage, not somebody who makes up another picture that keeps its promise.

HEAD :: 32
DIGEST :: 32
ONE :: size_of(ks.Blueprint)
FILE_MAGIC :: u64(0x3130_4755_5354_4E4B) // "KNTSUG01"
VERSION :: u64(1)

#assert(ODIN_ENDIAN == .Little)

Fault :: enum u8 {
	NONE,
	SIZE,
	DIGEST,
	HEADER,
	CHAIN,
	PROMISE,
}

start :: proc() -> ks.Chain { return {root = ks.mix(FILE_MAGIC, VERSION)} }

snapshot_bytes :: proc(blueprints: int) -> int { return HEAD + blueprints * ONE + DIGEST }

@(private)
head_put :: proc(chain: ks.Chain, out: []u8) {
	endian.unchecked_put_u64le(out[0:], FILE_MAGIC)
	endian.unchecked_put_u64le(out[8:], VERSION)
	endian.unchecked_put_u64le(out[16:], chain.epoch)
	endian.unchecked_put_u64le(out[24:], chain.root)
}

digest :: proc(image: []u8, out: []u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, image[:len(image) - DIGEST])
	sha2.final(&ctx, out)
}

encode :: proc(chain: ks.Chain, blueprints: []ks.Blueprint, out: []u8) -> bool {
	if len(out) != snapshot_bytes(len(blueprints)) || chain.epoch != u64(len(blueprints)) { return false }
	head_put(chain, out)
	copy(out[HEAD:], mem.slice_to_bytes(blueprints))
	digest(out, out[len(out) - DIGEST:])
	return true
}

decode :: proc(image: []u8, scratch: ^ks.Design) -> (chain: ks.Chain, fault: Fault) {
	if len(image) < snapshot_bytes(0) || (len(image) - snapshot_bytes(0)) % ONE != 0 { return {}, .SIZE }
	sum: [DIGEST]u8
	digest(image, sum[:])
	if string(sum[:]) != string(image[len(image) - DIGEST:]) { return {}, .DIGEST }
	chain = start()
	for at := HEAD; at < len(image) - DIGEST; at += ONE {
		b: ks.Blueprint
		mem.copy(&b, raw_data(image[at:]), ONE)
		chain = ks.add_to(&b, chain)
		if b.receipt.epoch != chain.epoch || b.receipt.root != chain.root { return {}, .CHAIN }
	}
	head: [HEAD]u8
	head_put(chain, head[:])
	if string(head[:]) != string(image[:HEAD]) { return {}, .HEADER }
	for at := HEAD; at < len(image) - DIGEST; at += ONE {
		b: ks.Blueprint
		mem.copy(&b, raw_data(image[at:]), ONE)
		if !ks.read_back(scratch, &b) || !ks.keeps(scratch, int(b.receipt.hole), int(b.receipt.wrong)) { return {}, .PROMISE }
	}
	return chain, .NONE
}

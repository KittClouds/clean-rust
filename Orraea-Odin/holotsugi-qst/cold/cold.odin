package holotsugi_qst_cold

import hq "../src"
import "core:crypto/sha2"
import "core:encoding/endian"
import "core:mem"

// Count, last root, every sealed receipt, SHA-256 over all of it. A receipt holds its input, so loading runs the body again
// from the start and compares every receipt. There is no key: this catches damage, not somebody who runs the body on other
// inputs.

HEAD :: 32
DIGEST :: 32
FILE_MAGIC :: u64(0x3130_5141_4C4F_4821) // "!HOLAQ01"
VERSION :: u64(1)

#assert(ODIN_ENDIAN == .Little)

Fault :: enum u8 {
	NONE,
	SIZE,
	DIGEST,
	HEADER,
	REPLAY,
}

start :: proc() -> hq.Chain { return {root = hq.mix(FILE_MAGIC, VERSION)} }

snapshot_bytes :: proc(receipts: int) -> int { return HEAD + receipts * 64 + DIGEST }

@(private)
head_put :: proc(chain: hq.Chain, out: []u8) {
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

encode :: proc(chain: hq.Chain, receipts: []hq.Receipt_64, out: []u8) -> bool {
	if len(out) != snapshot_bytes(len(receipts)) || chain.epoch != u64(len(receipts)) { return false }
	head_put(chain, out)
	copy(out[HEAD:], mem.slice_to_bytes(receipts))
	digest(out, out[len(out) - DIGEST:])
	return true
}

decode :: proc(image: []u8) -> (body: hq.Body, chain: hq.Chain, fault: Fault) {
	if len(image) < snapshot_bytes(0) || (len(image) - snapshot_bytes(0)) % 64 != 0 { return 0, {}, .SIZE }
	sum: [DIGEST]u8
	digest(image, sum[:])
	if string(sum[:]) != string(image[len(image) - DIGEST:]) { return 0, {}, .DIGEST }
	chain = start()
	for at := HEAD; at < len(image) - DIGEST; at += 64 {
		r: hq.Receipt_64
		mem.copy(&r, raw_data(image[at:]), 64)
		if r.act > max(hq.Act) { return 0, {}, .REPLAY }
		again := hq.act(&body, &chain, r.act, r.input)
		if mem.compare_ptrs(&again, &r, 64) != 0 { return 0, {}, .REPLAY }
	}
	head: [HEAD]u8
	head_put(chain, head[:])
	if string(head[:]) != string(image[:HEAD]) { return 0, {}, .HEADER }
	return body, chain, .NONE
}

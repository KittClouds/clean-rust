// Sealed receipts in a file: 16-byte head, the 64-byte records, SHA-256 over both. Loading replays the chain.
// The digest and the chain find damage. There is no key: whoever rewrites every root and the digest passes.
package cold

import hl "../src"
import "core:crypto/sha2"

MAGIC :: u32(0x53414C48) // "HLAS"
VERSION :: u16(1)
HEAD :: 16
RECORD :: 64
DIGEST :: 32
MAX_RECORDS :: 128

Fault :: enum u8 {NONE, SIZE, HEAD, DIGEST, CHAIN}

size_for :: proc "contextless" (n: int) -> int {return HEAD + n * RECORD + DIGEST}

digest_of :: proc(data: []u8, out: []u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, data)
	sha2.final(&ctx, out)
}

put :: proc "contextless" (b: []u8, v: u64, n: int) {
	for i in 0 ..< n {b[i] = u8(v >> u64(8 * i))}
}
get :: proc "contextless" (b: []u8, n: int) -> (v: u64) {
	for i in 0 ..< n {v |= u64(b[i]) << u64(8 * i)}
	return
}

encode :: proc(records: []hl.Holo_Law_Receipt_64, out: []u8) -> int {
	n := len(records)
	if n == 0 || n > MAX_RECORDS || len(out) < size_for(n) {return 0}
	put(out[0:], u64(MAGIC), 4)
	put(out[4:], u64(VERSION), 2)
	put(out[6:], u64(n), 2)
	put(out[8:], records[n - 1].origin_root, 8)
	for r, i in records {
		words := transmute([8]u64)r
		for w, k in words {put(out[HEAD + i * RECORD + k * 8:], w, 8)}
	}
	body := HEAD + n * RECORD
	digest_of(out[:body], out[body:body + DIGEST])
	return body + DIGEST
}

decode :: proc(data: []u8, records: []hl.Holo_Law_Receipt_64) -> (n: int, fault: Fault) {
	if len(data) < HEAD + DIGEST {return 0, .SIZE}
	if u32(get(data[0:], 4)) != MAGIC || u16(get(data[4:], 2)) != VERSION {return 0, .HEAD}
	n = int(get(data[6:], 2))
	if n == 0 || n > MAX_RECORDS || n > len(records) || len(data) != size_for(n) {return 0, .SIZE}
	body := HEAD + n * RECORD
	sum: [DIGEST]u8
	digest_of(data[:body], sum[:])
	for v, i in sum {
		if data[body + i] != v {return 0, .DIGEST}
	}
	root := hl.CHAIN_SEED
	for i in 0 ..< n {
		words: [8]u64
		for k in 0 ..< 8 {words[k] = get(data[HEAD + i * RECORD + k * 8:], 8)}
		r := transmute(hl.Holo_Law_Receipt_64)words
		if r.magic_u32 != hl.HOLO_MAGIC || hl.chain_root(root, &r) != r.origin_root || r.state_epoch != u64(i + 1) {return 0, .CHAIN}
		root = r.origin_root
		records[i] = r
	}
	if root != get(data[8:], 8) {return 0, .CHAIN}
	return n, .NONE
}

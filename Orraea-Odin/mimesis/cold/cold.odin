// Sealed receipts in a file: 16-byte head, the 64-byte records, SHA-256 over both. Loading replays the chain.
// The digest and the chain find damage. There is no key: whoever rewrites every root and the digest passes.
package cold

import "core:crypto/sha2"

MAGIC :: u32(0x4153494D) // "MISA"
VERSION :: u16(1)
HEAD :: 16
RECORD :: 64
DIGEST :: 32
MAX_RECORDS :: 128

RECEIPT_MAGIC :: u32(0x31494D31) // "1MI1"
CHAIN_SEED :: u64(0x4D49_4D45_5349_5331)

Receipt :: struct {
	magic:       u32,
	gate, kind:  u8, // which gate, and what was in the box
	sure, guess: u8, // wires
	face:        u64, // of the mask, or a digest of many
	tried, good: u32,
	wrong:       u32,
	learn:       u32, // pokes
	doubt:       u32,
	number:      u32,
	extra:       u64,
	epoch:       u32,
	pad:         u32,
	root:        u64,
}
#assert(size_of(Receipt) == 64 && offset_of(Receipt, root) == 56)

mix64 :: proc "contextless" (x: u64) -> u64 {
	z := x + 0x9E37_79B9_7F4A_7C15
	z = (z ~ z >> 30) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ z >> 27) * 0x94D0_49BB_1331_11EB
	return z ~ z >> 31
}

// Every field but the root enters in its own step, and each step is a bijection of the running value.
chain_root :: proc "contextless" (prev: u64, r: ^Receipt) -> (h: u64) {
	words := transmute([8]u64)r^
	h = prev
	for w in words[:7] {h = mix64(h ~ w)}
	return
}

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

encode :: proc(records: []Receipt, out: []u8) -> int {
	n := len(records)
	if n == 0 || n > MAX_RECORDS || len(out) < size_for(n) {return 0}
	put(out[0:], u64(MAGIC), 4)
	put(out[4:], u64(VERSION), 2)
	put(out[6:], u64(n), 2)
	put(out[8:], records[n - 1].root, 8)
	for r, i in records {
		words := transmute([8]u64)r
		for w, k in words {put(out[HEAD + i * RECORD + k * 8:], w, 8)}
	}
	body := HEAD + n * RECORD
	digest_of(out[:body], out[body:body + DIGEST])
	return body + DIGEST
}

decode :: proc(data: []u8, records: []Receipt) -> (n: int, fault: Fault) {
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
	root := CHAIN_SEED
	for i in 0 ..< n {
		words: [8]u64
		for k in 0 ..< 8 {words[k] = get(data[HEAD + i * RECORD + k * 8:], 8)}
		r := transmute(Receipt)words
		if r.magic != RECEIPT_MAGIC || chain_root(root, &r) != r.root || r.epoch != u32(i + 1) {return 0, .CHAIN}
		root = r.root
		records[i] = r
	}
	if root != get(data[8:], 8) {return 0, .CHAIN}
	return n, .NONE
}

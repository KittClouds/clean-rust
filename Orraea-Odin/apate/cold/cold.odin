package apate_cold

import ap "../src"
import q3 "../../qst-v3/src"
import "core:crypto/sha2"
import "core:encoding/endian"
import "core:mem"

// Count, last root, every attack with its receipt, SHA-256 over all of it. Loading plays every attack again and compares
// everything the receipt says. There is no key: this catches damage, not somebody who makes up other attacks.

HEAD :: 32
DIGEST :: 32
ONE :: size_of(ap.Attack)
FILE_MAGIC :: u64(0x3130_4554_4150_4121) // "!APATE01"
VERSION :: u64(1)

#assert(ODIN_ENDIAN == .Little && ONE % 64 == 0)

Fault :: enum u8 {
	NONE,
	SIZE,
	DIGEST,
	HEADER,
	REPLAY,
}

start :: proc() -> ap.Chain { return {root = q3.mix(FILE_MAGIC, VERSION)} }

snapshot_bytes :: proc(attacks: int) -> int { return HEAD + attacks * ONE + DIGEST }

@(private)
head_put :: proc(chain: ap.Chain, out: []u8) {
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

encode :: proc(chain: ap.Chain, attacks: []ap.Attack, out: []u8) -> bool {
	if len(out) != snapshot_bytes(len(attacks)) || chain.epoch != u64(len(attacks)) { return false }
	head_put(chain, out)
	copy(out[HEAD:], mem.slice_to_bytes(attacks))
	digest(out, out[len(out) - DIGEST:])
	return true
}

decode :: proc(image: []u8) -> (chain: ap.Chain, fault: Fault) {
	if len(image) < snapshot_bytes(0) || (len(image) - snapshot_bytes(0)) % ONE != 0 { return {}, .SIZE }
	sum: [DIGEST]u8
	digest(image, sum[:])
	if string(sum[:]) != string(image[len(image) - DIGEST:]) { return {}, .DIGEST }
	chain = start()
	for at := HEAD; at < len(image) - DIGEST; at += ONE {
		a: ap.Attack
		mem.copy(&a, raw_data(image[at:]), ONE)
		if !ap.seal(&a, &chain) || mem.compare_ptrs(&a, raw_data(image[at:]), ONE) != 0 { return {}, .REPLAY }
	}
	head: [HEAD]u8
	head_put(chain, head[:])
	if string(head[:]) != string(image[:HEAD]) { return {}, .HEADER }
	return chain, .NONE
}

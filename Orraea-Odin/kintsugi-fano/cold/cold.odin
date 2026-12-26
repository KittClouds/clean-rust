package kintsugi_fano_cold

import kf "../src"
import "core:crypto/sha2"
import "core:encoding/endian"

// A sheet as a file: head, seven bytes per cell, SHA-256 over all of it. When the digest does not fit, the sheet is healed and
// asked again: the file mends itself, and the digest says whether it has become the old one. There is no key, so this is
// against damage, not against somebody who writes another picture with its own digest.

HEAD :: 32
DIGEST :: 32
BYTES :: HEAD + kf.CELLS * kf.MEMBERS + DIGEST
FILE_MAGIC :: u64(0x3130_4E41_4654_4E4B) // "KNTFAN01"
VERSION :: u64(1)

#assert(ODIN_ENDIAN == .Little)

Fault :: enum u8 {
	NONE,
	MENDED, // was damaged; the healed sheet fits the digest
	SIZE,
	HEAD,
	DIGEST, // damaged beyond repair, or the digest itself is
	LAW, // digest fits, but the sheet breaks the law: never written by `encode`
}

@(private)
put_head :: proc(out: []u8) {
	endian.unchecked_put_u64le(out[0:], FILE_MAGIC)
	endian.unchecked_put_u64le(out[8:], VERSION)
	endian.unchecked_put_u64le(out[16:], kf.SIDE)
	endian.unchecked_put_u64le(out[24:], kf.MEMBERS)
}

@(private)
put_cells :: proc(s: ^kf.Sheet, out: []u8) {
	for &c, i in s { copy(out[HEAD + i * kf.MEMBERS:], c.v[:]) }
}

digest :: proc(image: []u8, out: []u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, image[:len(image) - DIGEST])
	sha2.final(&ctx, out)
}

// Only whole sheets can be stored.
encode :: proc(s: ^kf.Sheet, out: []u8) -> bool {
	if len(out) != BYTES || !kf.sound(s) { return false }
	put_head(out)
	put_cells(s, out)
	digest(out, out[BYTES - DIGEST:])
	return true
}

// `s` is the stored sheet for NONE and MENDED, and must not be used otherwise.
decode :: proc(image: []u8, s: ^kf.Sheet) -> Fault {
	if len(image) != BYTES { return .SIZE }
	head: [HEAD]u8
	put_head(head[:])
	if string(head[:]) != string(image[:HEAD]) { return .HEAD }
	for &c, i in s { c = {}; copy(c.v[:], image[HEAD + i * kf.MEMBERS:][:kf.MEMBERS]) }
	want := string(image[BYTES - DIGEST:])
	sum: [DIGEST]u8
	digest(image, sum[:])
	if string(sum[:]) == want { return .NONE if kf.sound(s) else .LAW }
	if kf.sound(s) { return .DIGEST }
	if end, _ := kf.heal(s); end != .WHOLE { return .DIGEST }
	again: [BYTES]u8
	put_head(again[:])
	put_cells(s, again[:])
	digest(again[:], sum[:])
	return .MENDED if string(sum[:]) == want else .DIGEST
}

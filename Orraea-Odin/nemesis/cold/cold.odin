package nemesis_cold

import nm "../src"
import "core:crypto/sha2"
import "core:encoding/endian"
import "core:mem"

// Seed, count, last root, every sealed receipt, SHA-256 over all of it. Loading checks the chain and then plays every
// fight again: the target on both sets of streams, the champion on the final ones, and the verdict that follows. It cannot
// repeat the search itself, so three numbers rest on the chain alone: how many machines were tried, the best score of all
// of them, and how many reached the target. There is no key: this catches damage, not a careful forger of those three.

HEAD :: 32
DIGEST :: 32
FILE_MAGIC :: u64(0x3130_5349_4D45_4E21) // "!NEMIS01"
VERSION :: u32(1)

#assert(ODIN_ENDIAN == .Little)

Fault :: enum u8 {
	NONE,
	SIZE,
	DIGEST,
	HEADER,
	CHAIN,
	REPLAY,
}

start :: proc(seed: u64) -> nm.Chain { return {root = nm.mix(FILE_MAGIC, seed)} }

snapshot_bytes :: proc(receipts: int) -> int { return HEAD + receipts * 64 + DIGEST }

@(private)
head_put :: proc(seed: u64, chain: nm.Chain, out: []u8) {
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

encode :: proc(seed: u64, chain: nm.Chain, receipts: []nm.Nemesis_Receipt_64, out: []u8) -> bool {
	if len(out) != snapshot_bytes(len(receipts)) || chain.epoch != u64(len(receipts)) { return false }
	head_put(seed, chain, out)
	copy(out[HEAD:], mem.slice_to_bytes(receipts))
	digest(out, out[len(out) - DIGEST:])
	return true
}

decode :: proc(image: []u8) -> (chain: nm.Chain, fault: Fault) {
	if len(image) < snapshot_bytes(0) || (len(image) - snapshot_bytes(0)) % 64 != 0 { return {}, .SIZE }
	sum: [DIGEST]u8
	digest(image, sum[:])
	if string(sum[:]) != string(image[len(image) - DIGEST:]) { return {}, .DIGEST }
	seed := endian.unchecked_get_u64le(image[16:])
	chain = start(seed)
	count := (len(image) - snapshot_bytes(0)) / 64
	receipt_at :: proc(image: []u8, i: int) -> (r: nm.Nemesis_Receipt_64) {
		mem.copy(&r, raw_data(image[HEAD + i * 64:]), 64)
		return
	}
	for i in 0 ..< count {
		r := receipt_at(image, i)
		again := r
		nm.seal(&again, &chain)
		if again != r { return {}, .CHAIN }
	}
	head: [HEAD]u8
	head_put(seed, chain, head[:])
	if string(head[:]) != string(image[:HEAD]) { return {}, .HEADER }
	for i in 0 ..< count {
		if !replay(receipt_at(image, i)) { return {}, .REPLAY }
	}
	return chain, .NONE
}

replay :: proc(r: nm.Nemesis_Receipt_64) -> bool {
	q := r.request
	if transmute(u8)q.game > u8(max(nm.Game)) || transmute(u8)q.target > u8(max(nm.Target)) || transmute(u8)r.verdict > u8(max(nm.Verdict)) || r.reserved_u16 != 0 { return false }
	if !nm.request_valid(q) || r.verdict == .REFUSED { return r == {request = q, verdict = .REFUSED, epoch = r.epoch, root = r.root, magic = r.magic} }
	p, ok := nm.decode(r.champion)
	if !ok || p.n > int(q.steps) { return false }
	levels := nm.levels_of(q)
	search, final := make([]nm.Block, int(q.search) * levels), make([]nm.Block, int(q.finals) * levels)
	defer delete(search)
	defer delete(final)
	nm.fill_part(search, q, .SEARCH)
	nm.fill_part(final, q, .FINAL)
	b := new(nm.Bench)
	defer free(b)
	nm.bench_start(b)
	ours, theirs := make([]i32, len(final) * nm.SIDE), make([]i32, len(final) * nm.SIDE)
	defer delete(ours)
	defer delete(theirs)
	if int(r.search_bar) != nm.play_target(q.target, search) || int(r.final_bar) != nm.play_target(q.target, final, theirs) { return false }
	if int(r.final_hits) != nm.play_each(b, p, final, ours) || nm.play(b, p, search, 0) > int(r.search_hits) { return false }
	want := nm.Verdict.UNDEFEATED if r.search_hits < r.search_bar else .DEFEATED if nm.clearly_better(ours, theirs) else .NOT_CONFIRMED
	return r.verdict == want && (r.rivals == 0) == (want == .UNDEFEATED)
}

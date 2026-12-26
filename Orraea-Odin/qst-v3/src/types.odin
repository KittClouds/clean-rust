package qst_v3

import "core:math/bits"

MAGIC :: u32(0x5133_5351) // "QS3Q"

Mode :: enum u8 {
	PARITY_EITHER, // sixteen signs
	PARITY_KNOWN,
	ONE_HOT,
}

Status :: enum u8 {
	TRANSFORMED, // the evidence was worked out
	SKIPPED, // it was known to be zero without a transform
	REFUSED, // input out of range, state untouched
}

Receipt_64 :: struct #align (64) {
	input:       u64, // the sixteen signs as ones where negative, or the lane
	answer:      u64, // key or lane; bit 8 when all signs are turned
	evidence:    i64, // the largest one left against the answer
	level:       i64, // share of misses in 1/65536
	need:        i64, // evidence at which the answer changes next
	epoch, root: u64,
	mode:        Mode,
	status:      Status,
	changed:     bool,
	reserved:    u8,
	magic:       u32,
}

#assert(size_of(Receipt_64) == 64 && align_of(Receipt_64) == 64)

Chain :: struct {
	root, epoch: u64,
}

// A bijection of either argument, so changing one word always changes the root.
mix :: proc "contextless" (h, word: u64) -> u64 {
	z := (h ~ word) * 0x9E37_79B9_7F4A_7C15
	z = (z ~ (z >> 32)) * 0xD6E8_FEB8_6659_FD93
	return bits.rotate_left64(z ~ (z >> 29), 23) + 0x632B_E59B_D9B4_E019
}

receipt_root :: proc "contextless" (r: ^Receipt_64, before: u64) -> u64 {
	h := mix(before, r.input)
	h = mix(h, r.answer)
	h = mix(h, u64(r.evidence))
	h = mix(h, u64(r.level))
	h = mix(h, u64(r.need))
	h = mix(h, r.epoch)
	return mix(h, u64(r.mode) | u64(r.status) << 8 | u64(r.changed) << 16 | u64(r.reserved) << 24 | u64(r.magic) << 32)
}

// One tracker of either kind with sealed receipts.
Tracker :: struct {
	mode:   Mode,
	parity: Parity(16, 1),
	hot:    One_Hot,
}

step :: proc "contextless" (t: ^Tracker, chain: ^Chain, input: u64) -> (r: Receipt_64) {
	r.input, r.mode = input, t.mode
	if input > (15 if t.mode == .ONE_HOT else 65535) {
		r.status = .REFUSED
	} else if t.mode == .ONE_HOT {
		before, started := t.hot.answer, t.hot.seen != 0
		r.answer = u64(one_hot_step(&t.hot, u8(input)))
		for e in t.hot.evidence { r.evidence = max(r.evidence, i64(e)) }
		r.level, r.need, r.changed = i64(t.hot.level), i64(HIT_NEED), started && before != t.hot.answer
	} else {
		p := &t.parity
		before, turned, started := p.key, p.is_turned, p.seen != 0
		key, n := parity_step(p, Sign.EITHER if t.mode == .PARITY_EITHER else Sign.KNOWN, [1]u64{input})
		r.answer = u64(key) | u64(p.is_turned) << 8
		r.evidence, r.level, r.need = i64(p.top), i64(p.level), i64(need_at(p.level, 16))
		r.changed = started && (key != before || turned != p.is_turned)
		r.status = .TRANSFORMED if n != 0 else .SKIPPED
	}
	chain.epoch += 1
	r.epoch, r.magic = chain.epoch, MAGIC
	r.root = receipt_root(&r, chain.root)
	chain.root = r.root
	return
}

package holotsugi_qst

import "core:math/bits"

MAGIC :: u32(0x5151_4F48) // "HOQQ"

Act :: enum u8 {
	START, // take a first sighting of 32 signs as it is
	SEE, // another sighting
	REST, // a beat with closed eyes
	ADD, // a byte on top
	REGROW, // these cells are lost
}

Status :: enum u8 {
	OK,
	PART, // some lost cells could not come back; they are empty
	REFUSED, // input out of range; body untouched
}

Receipt_64 :: struct #align (64) {
	input:       u64,
	body:        u32,
	still:       u32, // lost cells that did not come back
	answer:      u64, // the byte, or 256
	misses:      i64, // cells in which the body differs from the nearest legal sheet
	turned:      i64, // cells that changed
	epoch, root: u64,
	act:         Act,
	status:      Status,
	reserved:    u16,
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
	h = mix(h, u64(r.body) | u64(r.still) << 32)
	h = mix(h, r.answer)
	h = mix(h, u64(r.misses))
	h = mix(h, u64(r.turned))
	h = mix(h, r.epoch)
	return mix(h, u64(r.act) | u64(r.status) << 8 | u64(r.reserved) << 16 | u64(r.magic) << 32)
}

// A sealed step.
act :: proc "contextless" (body: ^Body, chain: ^Chain, what: Act, input: u64) -> (r: Receipt_64) {
	r.input, r.act = input, what
	before := body^
	limit := u64(max(u32))
	#partial switch what {
	case .REST: limit = 0
	case .ADD: limit = 255
	}
	if input > limit {
		r.status = .REFUSED
	} else {
		switch what {
		case .START: body^ = Body(input)
		case .SEE: body^ = see(before, u32(input))
		case .REST: body^ = rest(before)
		case .ADD: body^ = add(before, u8(input))
		case .REGROW:
			body^, r.still, _ = regrow(before, u32(input))
			if r.still != 0 { r.status = .PART }
		}
	}
	chain.epoch += 1
	byte, misses := read(u32(body^))
	r.body, r.answer, r.misses, r.turned = u32(body^), u64(byte), i64(misses), i64(bits.count_ones(u32(before ~ body^)))
	r.epoch, r.magic = chain.epoch, MAGIC
	r.root = receipt_root(&r, chain.root)
	chain.root = r.root
	return
}

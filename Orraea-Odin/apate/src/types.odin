package apate

import q3 "../../qst-v3/src"

MAGIC :: u32(0x3145_5441) // "ATE1"

// One attack on one tracker. The signs turned are kept beside it and sealed by `lies`.
Receipt_64 :: struct #align (64) {
	seed:        u64, // of the keys
	lies:        u64, // chain over the signs turned, tick by tick
	epoch, root: u64,
	purse:       u32, // signs allowed
	spent:       u32,
	wrong:       u32, // sides of the die, DIE to an answer
	magic:       u32,
	dwell:       u8,
	kind:        Kind,
	reserved:    [14]u8,
}
#assert(size_of(Receipt_64) == 64 && align_of(Receipt_64) == 64)

Attack :: struct {
	receipt: Receipt_64,
	lies:    [TICKS]u16,
	unused:  [24]u16, // zero; fills the last 64 bytes
}
#assert(size_of(Attack) == 64 + 2 * TICKS + 48)

Chain :: struct {
	root, epoch: u64,
}

// Works everything out from the inputs and seals it: what was claimed before does not matter. False if they are no attack.
seal :: proc "contextless" (a: ^Attack, chain: ^Chain) -> bool {
	r := &a.receipt
	if u8(r.kind) > u8(max(Kind)) || r.dwell == 0 || a.unused != {} { return false }
	keys := episode(r.seed, int(r.dwell))
	s: State
	wrong, spent := suffer(&s, r.kind, keys[:], a.lies[:])
	if spent > int(r.purse) { return false }
	chain.epoch += 1
	h := u64(0)
	for lie in a.lies { h = q3.mix(h, u64(lie)) }
	r^ = {seed = r.seed, lies = h, epoch = chain.epoch, purse = r.purse, spent = u32(spent), wrong = u32(wrong), magic = MAGIC, dwell = r.dwell, kind = r.kind}
	h = q3.mix(chain.root, r.seed)
	h = q3.mix(h, r.lies)
	h = q3.mix(h, r.epoch)
	h = q3.mix(h, u64(r.purse) | u64(r.spent) << 32)
	h = q3.mix(h, u64(r.wrong) | u64(r.magic) << 32)
	r.root = q3.mix(h, u64(r.dwell) | u64(r.kind) << 8)
	chain.root = r.root
	return true
}

package catbox

import "core:math/bits"

MAGIC :: u32(0x4342_4F31) // "CBO1"

Catbox_Organ :: enum u8 {
	CAT_VS_COIN,
	FRAGILITY,
	HEISENBERG_SENSOR,
	WIGNER_FRIEND,
	LEGGETT_GARG,
	BIASED_CATCODE,
	POINCARE_REVIVAL,
}

Catbox_Status :: enum u8 {
	OK_COHERENT,
	OK_DECOHERED,
	OK_REVERSED,
	OK_REPAIRED,
	OK_VIOLATION_EXACT,
	OK_BOUND_HELD,
	REFUSED_OVERFLOW,
	REFUSED_NON_UNITARY,
}

// The exact value of a step is (val_u + val_v * sqrt 2) / 2^den_shift.
Catbox_Receipt_64 :: struct #align (64) {
	result_u64:  u64, // second result, see the operation
	aux_u64:     u64, // the request, so that a receipt can be worked out again
	val_u_i64:   i64,
	val_v_i64:   i64,
	state_epoch: u64, // steps on this chain, this one included
	origin_root: u64, // chains every other field to the previous root
	den_shift_i32: i32,
	ops_u32:     u32, // gates applied
	organ:       Catbox_Organ,
	status:      Catbox_Status,
	reserved_u16: u16,
	magic_u32:   u32,
}

#assert(size_of(Catbox_Receipt_64) == 64 && align_of(Catbox_Receipt_64) == 64)

Chain :: struct {
	root, epoch: u64,
}

// A bijection of h for every word and of word for every h, so changing one field always changes the root.
chain_mix :: #force_inline proc "contextless" (h, word: u64) -> u64 {
	z := (h ~ word) * 0x9E37_79B9_7F4A_7C15
	z = (z ~ (z >> 32)) * 0xD6E8_FEB8_6659_FD93
	return bits.rotate_left64(z ~ (z >> 29), 23) + 0x632B_E59B_D9B4_E019
}

receipt_root :: proc "contextless" (r: ^Catbox_Receipt_64, prev_root: u64) -> u64 {
	h := chain_mix(prev_root, r.result_u64)
	h = chain_mix(h, r.aux_u64)
	h = chain_mix(h, u64(r.val_u_i64))
	h = chain_mix(h, u64(r.val_v_i64))
	h = chain_mix(h, r.state_epoch)
	h = chain_mix(h, u64(u32(r.den_shift_i32)) | u64(r.ops_u32) << 32)
	return chain_mix(h, u64(r.organ) | u64(r.status) << 8 | u64(r.reserved_u16) << 16 | u64(r.magic_u32) << 32)
}

seal :: proc "contextless" (r: ^Catbox_Receipt_64, chain: ^Chain) {
	chain.epoch += 1
	r.state_epoch = chain.epoch
	r.magic_u32 = MAGIC
	r.origin_root = receipt_root(r, chain.root)
	chain.root = r.origin_root
}

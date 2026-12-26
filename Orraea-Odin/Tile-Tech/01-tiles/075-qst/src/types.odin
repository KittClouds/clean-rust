package qst

import "core:math/bits"

N :: 16
Lanes :: [N]i64

// A stored amplitude stays at or below this, so a norm stays below 2^54 and u64 * norm fits in 128 bits.
SAFE_AMP_CEIL :: i64(1 << 24)
MAGIC :: u32(0x5153_5431) // "QST1"

Qst_Mode :: enum u8 {
	GROVER_CRYO,
	PARITY_CRYO,
	FEISTEL_MIX,
	BORN_PROJECT,
	LST_BASELINE,
	V2_PARITY,
	V2_ONE_HOT,
}

Qst_Status :: enum u8 {
	COHERENT_ACTIVE,
	FROZEN_CRYSTAL,
	THAWED_SHIFT,
	AMBIGUOUS_COHERENT,
	REFUSED_OVERFLOW,
	REFUSED_ZERO_NORM,
}

Qst_Flag :: enum u16 {
	FROZE_NOW,
	MATCHED, // the frozen answer agreed with the observation
	EPOCH_RESET,
	INVERSE_STEP,
	SWITCHED, // V2: the answer changed on this tick
}

Qst_Flags :: bit_set[Qst_Flag;u16]

Qst_Receipt_64 :: struct #align (64) {
	result_u64:     u64, // answer; for FEISTEL_MIX the shift removed by the shrink
	aux_u64:        u64, // the input: oracle mask, mask | turns << 16, or the random word
	peak_mag_u64:   u64, // squared magnitude behind the answer
	norm_sq_u64:    u64,
	state_epoch:    u64, // steps taken on this chain, this one included
	origin_root:    u64, // chains every other field to the previous root
	wht_ops_u32:    u32,
	emitted_sym_u8: u8,
	suspicion_u4_u8: u8,
	epoch_ticks_u8: u8,
	mode:           Qst_Mode,
	status:         Qst_Status,
	reserved_u8:    u8,
	flags_u16:      Qst_Flags,
	magic_u32:      u32,
}

#assert(size_of(Qst_Receipt_64) == 64 && align_of(Qst_Receipt_64) == 64)

Qst_State :: struct {
	re, im:       Lanes,
	frozen:       bool,
	crystal_sym:  u8,
	suspicion_u4: u8,
	win_streak:   u8,
	prev_best:    i8,
	epoch_ticks:  u8,
}

Qst_Chain :: struct {
	root, epoch: u64,
}

state_uniform :: proc "contextless" () -> (s: Qst_State) {
	prepare_uniform(&s)
	s.prev_best = -1
	return
}

prepare_uniform :: proc "contextless" (s: ^Qst_State) {
	s.re = 1
	s.im = 0
}

prepare_eigenstate :: proc "contextless" (s: ^Qst_State, sym: u8) {
	s.re = 0
	s.im = 0
	s.re[sym & (N - 1)] = 1
}

// A bijection of h for every word and of word for every h, so changing one field always changes the root.
chain_mix :: #force_inline proc "contextless" (h, word: u64) -> u64 {
	z := (h ~ word) * 0x9E37_79B9_7F4A_7C15
	z = (z ~ (z >> 32)) * 0xD6E8_FEB8_6659_FD93
	return bits.rotate_left64(z ~ (z >> 29), 23) + 0x632B_E59B_D9B4_E019
}

receipt_root :: proc "contextless" (r: ^Qst_Receipt_64, prev_root: u64) -> u64 {
	h := chain_mix(prev_root, r.result_u64)
	h = chain_mix(h, r.aux_u64)
	h = chain_mix(h, r.peak_mag_u64)
	h = chain_mix(h, r.norm_sq_u64)
	h = chain_mix(h, r.state_epoch)
	h = chain_mix(h, u64(r.wht_ops_u32) | u64(r.emitted_sym_u8) << 32 | u64(r.suspicion_u4_u8) << 40 | u64(r.epoch_ticks_u8) << 48 | u64(r.mode) << 56)
	return chain_mix(h, u64(r.status) | u64(r.reserved_u8) << 8 | u64(transmute(u16)r.flags_u16) << 16 | u64(r.magic_u32) << 32)
}

// Fills in what every receipt shares and moves the chain on.
seal :: proc "contextless" (r: ^Qst_Receipt_64, chain: ^Qst_Chain) {
	chain.epoch += 1
	r.state_epoch = chain.epoch
	r.magic_u32 = MAGIC
	r.origin_root = receipt_root(r, chain.root)
	chain.root = r.origin_root
}

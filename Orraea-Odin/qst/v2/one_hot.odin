package qst_v2

import qst "../src"
import "core:math/bits"

// Single targets seen through noise: two strikes. A lane named while the answer is absent becomes a suspect; named again
// before the answer returns, it takes over. This is the evidence rule of parity.odin with a threshold of two, where every
// counter is one bit, so a tick is a few bit operations.
One_Hot :: struct {
	suspects, last: u16,
	answer:         u8,
	started:        bool,
}

// mask names the lanes the observation supports. candidates holds the lanes that the last two observations both allow;
// more than one means that they cannot be told apart yet.
one_hot_step :: proc "contextless" (s: ^One_Hot, mask: u16) -> (answer: u8, candidates: u16) {
	candidates = mask & s.last if s.started && mask & s.last != 0 else mask
	s.last = mask
	switch {
	case mask == 0:
	case !s.started:
		s.answer, s.started = u8(bits.count_trailing_zeros(mask)), true
	case mask >> s.answer & 1 == 1:
		s.suspects &= mask
	case s.suspects & mask != 0:
		s.answer = u8(bits.count_trailing_zeros(s.suspects & mask))
		s.suspects = 0
	case:
		s.suspects |= mask
	}
	return s.answer, candidates
}

one_hot_receipt_step :: proc "contextless" (s: ^One_Hot, chain: ^qst.Qst_Chain, mask: u16) -> (r: qst.Qst_Receipt_64) {
	old, started := s.answer, s.started
	answer, candidates := one_hot_step(s, mask)
	many := candidates & (candidates - 1) != 0
	r = {mode = .V2_ONE_HOT, status = .AMBIGUOUS_COHERENT if many else .FROZEN_CRYSTAL, result_u64 = u64(candidates), emitted_sym_u8 = answer, aux_u64 = u64(mask), peak_mag_u64 = 1, norm_sq_u64 = u64(bits.count_ones(candidates))}
	if started && old != answer { r.flags_u16 += {.SWITCHED} }
	qst.seal(&r, chain)
	return
}

package paladin

import "core:math/bits"

// PALADIN-STREAM · O(1) 3-Word Rotated Sliding-Window Burst Repair & Period-3 Floquet Algebra

rot64_l :: #force_inline proc "contextless" (v: u64, s: u32) -> u64 {
	return (v << s) | (v >> (64 - s))
}

rot64_r :: #force_inline proc "contextless" (v: u64, s: u32) -> u64 {
	return (v >> s) | (v << (64 - s))
}

stream_parity_p :: #force_inline proc "contextless" (u_cur: u64, u_prev: u64) -> u64 {
	return u_cur ~ rot64_l(u_prev, 13)
}

stream_parity_q :: #force_inline proc "contextless" (u_cur: u64, u_prev2: u64) -> u64 {
	return u_cur ~ rot64_l(u_prev2, 29)
}

// Three views of the damage to u_cur. Damage to u_cur shows equally in all three; damage to a neighbour or a
// parity word shows in one view only.
//   all zero, or two zero       the word is fine
//   two equal and nonzero       that is the damage, unless the third view is zero: then two different
//                               explanations fit equally well, and the word is refused
//   all different               refused
// Any damage confined to one of the seven words is handled exactly, and damage to any two of them never
// yields a wrong word that is called clean or repaired.
stream_window_repair_u64 :: proc "contextless" (
	u_prev: u64, u_cur: u64, u_n1: u64, u_n2: u64,
	p_cur: u64, p_n1: u64, q_n2: u64,
) -> (repaired: u64, rcpt: Paladin_Receipt_64) {
	rcpt = receipt_init(.STREAM, .CERTIFIED_CLEAN, 5)
	rcpt.probe_cost = 3
	sa := u_cur ~ rot64_l(u_prev, 13) ~ p_cur
	sb := rot64_r(u_n1 ~ rot64_l(u_cur, 13) ~ p_n1, 13)
	sc := rot64_r(u_n2 ~ rot64_l(u_cur, 29) ~ q_n2, 29)
	rcpt.syndrome_u64 = sa | sb | sc
	if rcpt.syndrome_u64 == 0 {
		return u_cur, rcpt
	}
	agreed: u64
	if sa == sb || sa == sc {
		agreed = sa
	} else if sb == sc {
		agreed = sb
	} else {
		rcpt.status = .REJECTED_OUT_OF_RADIUS
		return u_cur, rcpt
	}
	if agreed == 0 {
		rcpt.flags |= PALADIN_FLAG_SIDE_FAULT
		return u_cur, rcpt
	}
	if sa == 0 || sb == 0 || sc == 0 {
		rcpt.status = .REJECTED_OUT_OF_RADIUS
		return u_cur, rcpt
	}
	if sa != sb || sb != sc {
		rcpt.flags |= PALADIN_FLAG_SIDE_FAULT
	}
	rcpt.status = .REPAIRED_WITHIN_RADIUS
	rcpt.error_witness_u64 = agreed
	rcpt.repaired_weight = u16(bits.count_ones(agreed))
	return u_cur ~ agreed, rcpt
}

Pauli_6 :: struct {
	x: u8,
	z: u8,
}

symplectic_inner_6 :: #force_inline proc "contextless" (a: Pauli_6, b: Pauli_6) -> u8 {
	c := bits.count_ones(a.x & b.z) ~ bits.count_ones(a.z & b.x)
	return u8(c & 1)
}

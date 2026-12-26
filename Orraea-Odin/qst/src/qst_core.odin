package qst

import "core:math/bits"
import "core:simd"

FEISTEL16_FWD := [N]u8{0, 14, 5, 2, 12, 7, 11, 9, 15, 1, 3, 4, 6, 13, 8, 10}
FEISTEL16_INV := [N]u8{0, 9, 3, 10, 11, 2, 12, 5, 14, 7, 15, 6, 4, 13, 1, 8}

@(private)
Quad :: #simd[4]i64

// Multiplies every lane named in mask_bits by i^quarter_turns.
phase_kick_zi :: proc "contextless" (re, im: ^Lanes, mask_bits: u16, quarter_turns: u32) {
	turns := quarter_turns & 3
	if turns == 0 { return }
	swap := -i64(turns & 1)
	neg_re := -i64((turns ~ (turns >> 1)) & 1) // turns 1 and 2
	neg_im := -i64(turns >> 1) // turns 2 and 3
	for i in 0 ..< uint(N) {
		on := -i64(mask_bits >> i & 1)
		cross := (re[i] ~ im[i]) & swap & on
		r, m := re[i] ~ cross, im[i] ~ cross
		re[i] = (r ~ (neg_re & on)) - (neg_re & on)
		im[i] = (m ~ (neg_im & on)) - (neg_im & on)
	}
}

@(private)
wht16 :: #force_inline proc "contextless" (v: ^Lanes) {
	SIGN_1 :: Quad{0, -1, 0, -1}
	SIGN_2 :: Quad{0, 0, -1, -1}
	q := transmute([4]Quad)v^
	q = {q[0] + q[2], q[1] + q[3], q[0] - q[2], q[1] - q[3]}
	q = {q[0] + q[1], q[0] - q[1], q[2] + q[3], q[2] - q[3]}
	for &x in q {
		x = simd.shuffle(x, x, 0, 0, 2, 2) + ((simd.shuffle(x, x, 1, 1, 3, 3) ~ SIGN_1) - SIGN_1)
		x = simd.shuffle(x, x, 0, 1, 0, 1) + ((simd.shuffle(x, x, 2, 3, 2, 3) ~ SIGN_2) - SIGN_2)
	}
	v^ = transmute(Lanes)q
}

wht_inplace_zi :: proc "contextless" (re, im: ^Lanes) {
	wht16(re)
	wht16(im)
}

// Divides by the largest power of two common to all 32 numbers; returns its logarithm.
gcd2_shrink_zi :: proc "contextless" (re, im: ^Lanes) -> u32 {
	fold := i64(0)
	for i in 0 ..< N { fold |= re[i] | im[i] }
	if fold & 1 == 1 || fold == 0 { return 0 }
	drop := u32(bits.count_trailing_zeros(u64(fold)))
	for i in 0 ..< N {
		re[i] >>= drop
		im[i] >>= drop
	}
	return drop
}

grover_diffuse_zi :: proc "contextless" (re, im: ^Lanes) -> u32 {
	wht_inplace_zi(re, im)
	for i in 1 ..< N {
		re[i] = -re[i]
		im[i] = -im[i]
	}
	wht_inplace_zi(re, im)
	return gcd2_shrink_zi(re, im)
}

// The same map without a transform: both transforms and the sign flips amount to 2 * sum - 16 * x on each lane.
// The returned shift is the same too.
grover_diffuse_mean_zi :: proc "contextless" (re, im: ^Lanes) -> u32 {
	sr, si := i64(0), i64(0)
	for i in 0 ..< N {
		sr += re[i]
		si += im[i]
	}
	for i in 0 ..< N {
		re[i] = (sr << 1) - (re[i] << 4)
		im[i] = (si << 1) - (im[i] << 4)
	}
	return gcd2_shrink_zi(re, im)
}

permute_zi :: proc "contextless" (re, im: ^Lanes, table: ^[N]u8) {
	from_re, from_im := re^, im^
	for to, i in table {
		re[to & (N - 1)] = from_re[i]
		im[to & (N - 1)] = from_im[i]
	}
}

max_abs_amp_zi :: proc "contextless" (re, im: ^Lanes) -> (top: i64) {
	for i in 0 ..< N { top = max(top, abs(re[i]), abs(im[i])) }
	return
}

// Total squared magnitude, the largest one, and the first lane that has it.
norm_and_peak_zi :: proc "contextless" (re, im: ^Lanes) -> (total, peak: i64, lane: u8) {
	peak = -1
	for i in 0 ..< N {
		m := re[i] * re[i] + im[i] * im[i]
		total += m
		if m > peak { peak, lane = m, u8(i) }
	}
	return
}

// Kick, transform, permute, shrink. A refusal leaves the state as it was.
feistel_qst_step :: proc "contextless" (re, im: ^Lanes, chain: ^Qst_Chain, mask_bits: u16, quarter_turns: u32) -> Qst_Receipt_64 {
	return feistel_move(re, im, chain, mask_bits, quarter_turns, false)
}

// Undoes feistel_qst_step, up to the power of two that the shrink removed.
feistel_qst_unstep :: proc "contextless" (re, im: ^Lanes, chain: ^Qst_Chain, mask_bits: u16, quarter_turns: u32) -> Qst_Receipt_64 {
	return feistel_move(re, im, chain, mask_bits, quarter_turns, true)
}

@(private)
feistel_move :: proc "contextless" (re, im: ^Lanes, chain: ^Qst_Chain, mask_bits: u16, quarter_turns: u32, back: bool) -> (r: Qst_Receipt_64) {
	r.mode = .FEISTEL_MIX
	r.aux_u64 = u64(mask_bits) | u64(quarter_turns & 3) << 16
	if back { r.flags_u16 += {.INVERSE_STEP} }
	top := max_abs_amp_zi(re, im)
	nr, ni := re^, im^
	drop := u32(0)
	switch {
	case top == 0:
		r.status = .REFUSED_ZERO_NORM
	case top > SAFE_AMP_CEIL >> 4: // one transform can grow a lane sixteenfold
		r.status = .REFUSED_OVERFLOW
	case back:
		permute_zi(&nr, &ni, &FEISTEL16_INV)
		wht_inplace_zi(&nr, &ni)
		phase_kick_zi(&nr, &ni, mask_bits, -quarter_turns)
		drop = gcd2_shrink_zi(&nr, &ni)
	case:
		phase_kick_zi(&nr, &ni, mask_bits, quarter_turns)
		wht_inplace_zi(&nr, &ni)
		permute_zi(&nr, &ni, &FEISTEL16_FWD)
		drop = gcd2_shrink_zi(&nr, &ni)
	}
	if r.status == .COHERENT_ACTIVE {
		r.wht_ops_u32 = 1
		if max_abs_amp_zi(&nr, &ni) > SAFE_AMP_CEIL { r.status = .REFUSED_OVERFLOW } else { re^, im^ = nr, ni }
	}
	if top <= SAFE_AMP_CEIL {
		total, peak, lane := norm_and_peak_zi(re, im)
		r.norm_sq_u64, r.peak_mag_u64, r.emitted_sym_u8 = u64(total), u64(peak), lane
	}
	r.result_u64 = u64(drop)
	seal(&r, chain)
	return
}

package reality_sigma

// ============================================================================
// Organ A · Pulse Transducer (Zero-Float)
// Preserves stochastic, mod-32 conserved carry, phase.c deterministic Q8 carry,
// phase.c dithered Q8 carry, and low-cost phase-offset Q8 carry as distinct arms.
// ============================================================================

// Inherited stochastic 32-wire flip transducer (exact bit-formula from experiment.py):
//   flip prob 13/32 when weak, 1/32 when strong, using 5 independent 32-bit words.
sigma_sample_stochastic_words :: #force_inline proc "contextless" (x: u32, weak: bool, w: [5]u32) -> u32 {
	a, b, c, d, e := w[0], w[1], w[2], w[3], w[4]
	mask := (b | c | (d & e)) if weak else (b & c & d & e)
	return x ~ (a & mask)
}

sigma_sense_stochastic_xorshift :: #force_inline proc "contextless" (x: u32, weak: bool, rng: ^u32) -> u32 {
	w := [5]u32{
		sigma_rng_next(rng),
		sigma_rng_next(rng),
		sigma_rng_next(rng),
		sigma_rng_next(rng),
		sigma_rng_next(rng),
	}
	return sigma_sample_stochastic_words(x, weak, w)
}

// Inherited mod-32 conserved residual transducer across 32 wires (exact match to experiment.py).
// For each wire i: a = 13 if weak else 1; z = r_i + (32-a if bit else a); r_i = z & 31; out_i = z >> 5.
sigma_sense_carry_mod32 :: proc "contextless" (x: u32, weak: bool, res: ^[SIGMA_WIRES]u16) -> u32 {
	a := u16(13) if weak else u16(1)
	out: u32 = 0
	for i in 0 ..< SIGMA_WIRES {
		bit := (x >> uint(i)) & 1
		inc := (u16(32) - a) if bit != 0 else a
		z := (res[i] & 31) + inc
		res[i] = z & 31
		out |= u32(z >> 5) << uint(i)
	}
	return out
}

// Dithered mod-32 conserved residual arm (separate arm — never silently merged with carry_mod32!).
// Uses j_i in [0, 31], keeps r_i in [0, 62] and exact sum conservation 32 * sum(s) + r_T - r_0 == sum(p).
sigma_sense_dither_mod32 :: proc "contextless" (x: u32, weak: bool, res: ^[SIGMA_WIRES]u16, dither_rng: ^u32) -> u32 {
	a := u16(13) if weak else u16(1)
	out: u32 = 0
	for i in 0 ..< SIGMA_WIRES {
		bit := (x >> uint(i)) & 1
		inc := (u16(32) - a) if bit != 0 else a
		j := u16(sigma_rng_next(dither_rng) & 31)
		z := res[i] + inc
		fire := u16(1) if z >= (32 + j) else u16(0)
		res[i] = z - (fire << 5)
		out |= u32(fire) << uint(i)
	}
	return out
}

// Exact port of phase.c pulse():
//   z = r + p; bit = (z >= 256 + jitter); r = z - (bit << 8).
// For jitter == 0: 0 <= r <= 255. For jitter in [0..255]: 0 <= r <= 510.
// Exact integer conservation: 256 * sum(s_t) + r_T - r_0 == sum(p_t).
sigma_pulse_q8 :: #force_inline proc "contextless" (r: ^u32, p: u32, jitter: u32) -> u32 {
	z := r^ + p
	bit := u32(1) if z >= (256 + jitter) else u32(0)
	r^ = z - (bit << 8)
	return bit
}

// Low-cost native phase-offset Q8 wire initializer: spreads 32 wires evenly across [0..255]
// with zero per-tick PRNG cost.
sigma_phase_offset_init :: #force_inline proc "contextless" (wire_idx: int) -> u32 {
	return u32((wire_idx * 8) & 255)
}

// Exact integer conservation verifier for Q8 pulse stream (zero floats):
// Checks 256 * spikes + r_end == sum_p + r_start and r_end <= 255 + 255 * dither_mode.
sigma_verify_q8_conservation :: #force_inline proc "contextless" (
	spikes:      u64,
	sum_p:       u64,
	r_start:     u32,
	r_end:       u32,
	dither_mode: bool,
) -> bool {
	max_r := u32(510) if dither_mode else u32(255)
	if r_end > max_r {
		return false
	}
	return (spikes << 8) + u64(r_end) == sum_p + u64(r_start)
}

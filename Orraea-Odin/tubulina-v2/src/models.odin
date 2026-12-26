package tb2

import tb "../../tubulina/src"

// ---- Recall ----

// Decay only clears bits, so one set bit in any copy proves that the value had it.
recall_any :: #force_inline proc "contextless" (copies: []u8) -> (value: u8) {
	for c in copies {
		value |= c
	}
	return value
}

// Chance that one bit of three copies is read wrongly, in units of 1 over 2,000,000. A set bit is lost with `loss`
// percent, an empty one is set by accident with `gain` percent; both kinds of bits are equally common.
// any: a bit counts when one copy has it. Otherwise two copies must agree.
bit_error_3 :: proc "contextless" (loss, gain: i64, any: bool) -> i64 {
	says_set :: proc "contextless" (p: i64, any: bool) -> i64 { // chance times 1,000,000 when each copy is set with p percent
		q := 100 - p
		return p * p * p + 3 * p * p * q + (3 * p * q * q if any else 0)
	}
	return 1_000_000 - says_set(100 - loss, any) + says_set(gain, any)
}

// As camkii_trial in a001, with the same random numbers, but four rings are written and three readouts compared.
recall_trial :: proc "contextless" (value: u8, rng: ^u64) -> (raw, voted, any3, any4: u8) {
	l: tb.Lattice
	copy: [4]u8
	for pc, i in tb.HEX_CENTRES {
		tb.hex_write(&l, pc, 32, value)
		tb.dephosphorylate_15(&l, pc, 32, rng)
		copy[i] = tb.hex_read(&l, pc, 32)
	}
	return copy[0], tb.majority3_u6(copy[0], copy[1], copy[2]), recall_any(copy[:3]), recall_any(copy[:])
}

// ---- Condensate with 20 binary places ----

FINE :: 20

// The rule of a001. Energies are in units of 1 over 2^20, so small amounts are passed on and lost instead of rounded
// away. pump up to 1,024.
condensate_fine :: proc "contextless" (pump: i64, ticks: int) -> (e: [8]i64) {
	e = 16 << FINE
	for _ in 0..<ticks {
		e += pump << FINE
		for k in 1..<8 {
			xfer := min(i64(i128(e[0]) * i128(e[k]) >> (10 + FINE)), e[k])
			e[0] += xfer
			e[k] -= xfer
		}
		e[0] -= e[0] >> 3
		for k in 1..<8 {
			e[k] -= e[k] >> 2
		}
	}
	return e
}

// ---- Zero mode for any bonds ----

// The ring of 13 sites with bonds b[0] to b[11] (not 0) and i*s across the seam always has this zero mode, for every
// choice of bonds. It is found by walking along the even sites, across the seam, and along the odd ones; no division is
// needed when the common factors stay in. The product of any seven bonds must fit in i64.
seam_mode :: proc "contextless" (b: ^[12]i64, s: i64) -> (psi: [tb.N_PROTO]tb.Gauss) {
	for m in 0..=6 {
		x := i64(-1) if m & 1 == 1 else 1
		for k in 0..<6 {
			x *= b[2 * k] if k < m else b[2 * k + 1]
		}
		psi[2 * m] = {x, 0}
	}
	for m in 0..<6 {
		y := -s if m & 1 == 1 else s
		for k in 1..<6 {
			y *= b[2 * k - 1] if k <= m else b[2 * k]
		}
		psi[2 * m + 1] = {0, y}
	}
	return psi
}

ring_with :: proc "contextless" (b: ^[12]i64, seam: tb.Gauss) -> (r: tb.Bonds) {
	r.n = tb.N_PROTO
	for x, j in b {
		r.bond[j] = {x, 0}
	}
	r.bond[12] = seam
	return r
}

// ---- Islands ----

// Sum of the tip lengths after storms of 1 to `storm` ticks, for a full tip at 42 with these islands.
storm_score :: proc "contextless" (islands: u64, storm: int) -> (sum: int) {
	t := tb.Tip{tip_len = 42, gtp_cap = tb.CAP_MAX, gtp_islands = islands}
	for _ in 0..<storm {
		tb.dynamic_instability_step(&t, {credit = -1})
		sum += int(t.tip_len)
	}
	return sum
}

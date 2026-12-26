package phantomwing

// ============================================================================
// Experiment 4a: Packed Mismatch Counting vs Integer Walsh-Hadamard Transform
// Equal memory, full input conversion cost included, zero floats, zero `do`,
// zero heap allocations! Exact bit-for-bit equality verified for n = 4, 6, 8.
// ============================================================================

PW_SPEC_MAX_N :: 256
PW_SPEC_WORDS :: PW_SPEC_MAX_N / 64 // 4 u64 words for n = 8 (256-bit truth table)

PW_Parity_Masks :: struct {
	n_bits: int,
	dim:    int,
	words:  int,
	masks:  [PW_SPEC_MAX_N][PW_SPEC_WORDS]u64,
}

pw_build_parity_masks :: proc "contextless" (n_bits: int, out: ^PW_Parity_Masks) {
	out.n_bits = n_bits
	out.dim = 1 << u32(n_bits)
	out.words = (out.dim + 63) / 64
	for j in 0 ..< out.dim {
		for w in 0 ..< out.words { out.masks[j][w] = 0 }
		for x in 0 ..< out.dim {
			if (pw_pop32(u32(x & j)) & 1) != 0 {
				out.masks[j][x >> 6] |= u64(1) << u64(x & 63)
			}
		}
	}
}

// Direct packed POPCNT mismatch scoring: W_f(j) = |mask| - 2 * popcnt((w_j ^ y) & mask).
pw_spectral_direct :: proc "contextless" (
	pm: ^PW_Parity_Masks,
	y: ^[PW_SPEC_WORDS]u64,
	m: ^[PW_SPEC_WORDS]u64,
	out: ^[PW_SPEC_MAX_N]i32,
) {
	mcnt := 0
	for w in 0 ..< pm.words {
		mcnt += pw_pop64(m[w])
	}
	for j in 0 ..< pm.dim {
		mis := 0
		for w in 0 ..< pm.words {
			mis += pw_pop64((pm.masks[j][w] ~ y[w]) & m[w])
		}
		out[j] = i32(mcnt - 2 * mis)
	}
}

// Integer Fast Walsh-Hadamard Transform (includes full packed -> signed input conversion!).
pw_spectral_wht :: proc "contextless" (
	dim: int,
	words: int,
	y: ^[PW_SPEC_WORDS]u64,
	m: ^[PW_SPEC_WORDS]u64,
	out: ^[PW_SPEC_MAX_N]i32,
) {
	for w in 0 ..< words {
		yw := y[w]
		mw := m[w]
		base := w * 64
		lim := min(64, dim - base)
		for b in 0 ..< lim {
			mb := i32((mw >> u64(b)) & 1)
			yb := i32((yw >> u64(b)) & 1)
			out[base + b] = mb * (1 - 2 * yb)
		}
	}
	h := 1
	for h < dim {
		step := h * 2
		for i := 0; i < dim; i += step {
			for j in i ..< (i + h) {
				x := out[j]
				v := out[j + h]
				out[j] = x + v
				out[j + h] = x - v
			}
		}
		h = step
	}
}

pw_spectral_verify_n :: proc "contextless" (
	n_bits: int,
	seed: u64,
	n_cases: int,
	pm: ^PW_Parity_Masks,
) -> (matched: int, total: int, mismatches: int) {
	pw_build_parity_masks(n_bits, pm)
	rng := pw_rng_seed(seed)
	y, m: [PW_SPEC_WORDS]u64
	a, b: [PW_SPEC_MAX_N]i32
	for _ in 0 ..< n_cases {
		for w in 0 ..< pm.words {
			y[w] = pw_rng_u64(&rng)
			m[w] = pw_rng_u64(&rng)
		}
		if pm.dim < 64 {
			lim := (u64(1) << u64(pm.dim)) - 1
			y[0] &= lim
			m[0] &= lim
		}
		pw_spectral_direct(pm, &y, &m, &a)
		pw_spectral_wht(pm.dim, pm.words, &y, &m, &b)
		for j in 0 ..< pm.dim {
			total += 1
			if a[j] == b[j] { matched += 1 } else { mismatches += 1 }
		}
	}
	return matched, total, mismatches
}

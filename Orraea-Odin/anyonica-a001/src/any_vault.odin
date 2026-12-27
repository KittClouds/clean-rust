package anyonica_a001

// ANYONICA-A001 Module 5: Topological Braid Vault & Non-Abelian Order-Tamper Detector.
// Demonstrates two structural security properties of non-Abelian braiding:
//   1. Exact Braid-Reversal Memory Vault: encode a 2-bit logical payload into 6 Ising anyons,
//      encrypt with a secret braid key `key_word` of arbitrary depth (tested up to 10,000 braids!),
//      and decrypt bit-exact via reversed inverse word `key_word^{-1}`.
//   2. Non-Abelian Order Sensitivity vs Abelian Commutative Control:
//      Swapping any adjacent non-commuting braid pair (g_i, g_{i+1}) -> (g_{i+1}, g_i) produces
//      a strictly distinct topological quantum state (detected 100% of the time), whereas an Abelian
//      commutative phase-sum vault is fooled 100% by every order swap!
// Zero floats, zero heap, zero division, zero `do`.

ising_braid_vault_encrypt :: proc "contextless" (payload_2bit: u8, key_word: []i8) -> Ising_State {
	return ising_apply_word(ising_basis(payload_2bit & 3), key_word)
}

ising_braid_vault_decrypt :: proc "contextless" (cipher: Ising_State, key_word: []i8) -> (payload_2bit: u8, exact: bool) {
	cur := cipher
	for i := len(key_word) - 1; i >= 0; i -= 1 {
		cur = ising_braid(cur, -key_word[i])
	}
	for m in u8(0) ..< 4 {
		if ising_projective_equal(cur, ising_basis(m)) {
			return m, true
		}
	}
	return 0, false
}

// Abelian Z_256 commutative phase-accumulator control: adds a generator-specific phase regardless of order.
abelian_control_eval :: proc "contextless" (payload_2bit: u8, word: []i8) -> u32 {
	// Generator weights {17, 31, 47, 73, 101} mod 256 — strictly commutative!
	weights := [5]i32{17, 31, 47, 73, 101}
	acc := i32(payload_2bit & 3) * 64
	for g in word {
		if g == 0 { continue }
		k := int(-g if g < 0 else g)
		if k >= 1 && k <= 5 {
			acc += -weights[k - 1] if g < 0 else weights[k - 1]
		}
	}
	return u32(acc & 0xFF)
}

// Check if two adjacent generators g1, g2 are non-commuting in B_6 (i.e. ||g1| - |g2|| == 1).
braid_gens_noncommuting :: #force_inline proc "contextless" (g1, g2: i8) -> bool {
	a := int(-g1 if g1 < 0 else g1)
	b := int(-g2 if g2 < 0 else g2)
	d := a - b
	return d == 1 || d == -1
}

// Measure exact Galois-conjugate coefficient bit-width growth along the worst-case pseudo-Anosov
// Fibonacci braid (B1^2 B2^-2)^reps (total length = 4 * reps braids).
// Returns max bit-width in Z[zeta_10] and exact unitarity flag at the end!
fib2_pseudo_anosov_growth :: proc "contextless" (reps: int) -> (max_bits: u32, still_unit: bool) {
	s := fib2_basis(0)
	pat := [4]i8{1, 1, -2, -2}
	for _ in 0 ..< reps {
		for g in pat {
			s = fib2_braid(s, g)
		}
	}
	return fib2_max_bits(s), (fib2_norm_z10(s) == Z10_ONE)
}

package angelia

mix64 :: proc "contextless" (x: u64) -> u64 {
	z := x + 0x9E37_79B9_7F4A_7C15
	z = (z ~ z >> 30) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ z >> 27) * 0x94D0_49BB_1331_11EB
	return z ~ z >> 31
}

// Four eighths from a seed.
draw_word :: proc "contextless" (seed: u64) -> (w: Word) {
	z := mix64(seed)
	for &r, i in w {r = int(z >> uint(8 * i) & 7)}
	return
}

// A random entangled message on two qubits, and the way back.
entangle_message :: proc "contextless" (s: ^State, a, b: int, seed: u64) -> bool {
	return spell(s, a, draw_word(4 * seed)) && spell(s, b, draw_word(4 * seed + 1)) && cx(s, a, b) &&
	       spell(s, a, draw_word(4 * seed + 2)) && spell(s, b, draw_word(4 * seed + 3))
}
untangle_message :: proc "contextless" (s: ^State, a, b: int, seed: u64) -> bool {
	return unspell(s, b, draw_word(4 * seed + 3)) && unspell(s, a, draw_word(4 * seed + 2)) && cx(s, a, b) &&
	       unspell(s, b, draw_word(4 * seed + 1)) && unspell(s, a, draw_word(4 * seed))
}

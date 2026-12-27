package angelia

// The two classics. They use the same three moves: share a pair, turn one half in one of four ways, ask the pair which
// of the four it was.
//
//   Superdense coding: you turn your half (this is the message, two bits) and send it. The friend asks.
//   Teleportation:     you ask your message qubit and your half together (this gives the note, two bits) and send the
//                      note. The friend turns.

// (|00> + |11>) / sqrt 2 on two qubits that are |0>.
share :: proc "contextless" (s: ^State, a, b: int) -> bool {return a != b && has(s, b) && h(s, a) && cx(s, a, b)}

// The way back: afterwards, reading b gives bit 0 of the kind and a gives bit 1.
ask :: proc "contextless" (s: ^State, a, b: int) -> bool {return has(s, a) && s.k < MAX_K && cx(s, a, b) && h(s, a)}

// Where a kind stands in the readings of a and b.
at :: #force_inline proc "contextless" (a, b, kind: int) -> int {return (kind & 1) << uint(b) | (kind >> 1) << uint(a)}
pair_mask :: #force_inline proc "contextless" (a, b: int) -> int {return 1 << uint(a) | 1 << uint(b)}

// Teleports qubit `from` to `to` over the pair (half, to), for one given note. The chance of that note stays in the state.
teleport :: proc "contextless" (s: ^State, from, half, to, note: int) -> bool {
	if to == from || !has(s, to) || note < 0 || note > 3 || !ask(s, from, half) {return false}
	keep(s, pair_mask(from, half), at(from, half, note))
	return flip(s, to, note)
}

// The weights with which a pair was hit by nothing, X, Z or both.
Pair :: [4]int
total :: proc "contextless" (p: Pair) -> int {return p[0] + p[1] + p[2] + p[3]}

// Superdense coding over a worn pair: how often the friend reads the message with the bits of `kind` wrong, as weights.
coding_errors :: proc "contextless" (p: Pair, message: int) -> (errors: [4]Real) {
	s: State
	for weight, hit in p {
		if weight == 0 {continue}
		start(&s, 2)
		share(&s, 0, 1)
		flip(&s, 0, hit)
		flip(&s, 0, message)
		ask(&s, 0, 1)
		for &e, kind in errors {e = plus(e, scaled(chance(&s, 3, at(0, 1, message ~ kind)), weight))}
	}
	return
}

// Teleportation over a worn pair: the message is one half of a perfect pair with a third qubit, and at the end that pair
// is asked what happened to it. This tells everything that can happen to any message.
teleport_errors :: proc "contextless" (p: Pair) -> (errors: [4]Real) {
	s: State
	for weight, hit in p {
		if weight == 0 {continue}
		for note in 0 ..< 4 {
			start(&s, 4) // 0 third qubit, 1 message, 2 and 3 the shared pair
			share(&s, 0, 1)
			share(&s, 2, 3)
			flip(&s, 2, hit)
			teleport(&s, 1, 2, 3, note)
			ask(&s, 0, 3)
			for &e, kind in errors {e = plus(e, scaled(chance(&s, 9, at(0, 3, kind)), weight))}
		}
	}
	return
}

// The six ends of the three axes. The mean over them equals the mean over all directions, because a score is at most
// quadratic in the message.
AXES := [6]Word{{0, 0, 0, 0}, {4, 0, 0, 0}, {2, 0, 0, 0}, {2, 2, 0, 0}, {2, 4, 0, 0}, {2, 6, 0, 0}}

// How well a message arrives, summed over the six axes: 6 * total(p) is perfect. The friend sees only the bits of the note
// that are in `seen`. Guessing the others is no use: each is a fair coin, so every guess does as well as none.
teleport_score :: proc "contextless" (p: Pair, seen := 3) -> (sum: Real) {
	s: State
	for weight, hit in p {
		if weight == 0 {continue}
		for word in AXES {
			for note in 0 ..< 4 {
				start(&s, 3)
				spell(&s, 0, word)
				share(&s, 1, 2)
				flip(&s, 1, hit)
				ask(&s, 0, 1)
				keep(&s, 3, at(0, 1, note))
				flip(&s, 2, note & seen)
				unspell(&s, 2, word)
				sum = plus(sum, scaled(chance(&s, 4, 0), weight))
			}
		}
	}
	return
}

// Makes one pair out of two equally worn ones: each side joins its two halves and reads one of them; if both read the same
// the other pair is kept. The weights that come back are out of total(p)^2; what is missing was thrown away.
merge :: proc "contextless" (p: Pair) -> (left: [4]Real) {
	s: State
	for first, i in p {
		for second, j in p {
			if first * second == 0 {continue}
			for reading in 0 ..< 2 {
				start(&s, 4) // 0 and 1 the first pair, 2 and 3 the second
				share(&s, 0, 1)
				share(&s, 2, 3)
				flip(&s, 0, i)
				flip(&s, 2, j)
				cx(&s, 0, 2)
				cx(&s, 1, 3)
				keep(&s, 12, 12 * reading)
				ask(&s, 0, 1)
				for &l, kind in left {l = plus(l, scaled(chance(&s, 3, at(0, 1, kind)), first * second))}
			}
		}
	}
	return
}

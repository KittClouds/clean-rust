package angelia

MAX_QUBITS :: 6
MAX_K :: 60 // the squares of all coefficients sum to at most 2^k, so every product fits

// The state of n qubits; qubit q is bit q of the index. Amplitudes are amp / sqrt(2)^k. After `keep` the squares no
// longer sum to 1: they sum to the chance of what was kept.
State :: struct {
	amp:  [1 << MAX_QUBITS]Num,
	n, k: int,
}

start :: proc "contextless" (s: ^State, n: int) -> bool {
	if n < 1 || n > MAX_QUBITS {return false}
	s^ = {n = n}
	s.amp[0][0] = 1
	return true
}

@(private)
has :: #force_inline proc "contextless" (s: ^State, q: int) -> bool {return q >= 0 && q < s.n}

// Every gate returns false, and changes nothing, when it is asked for something that is not there.
h :: proc "contextless" (s: ^State, q: int) -> bool {
	if !has(s, q) || s.k >= MAX_K {return false}
	s.k += 1
	b := 1 << uint(q)
	for i in 0 ..< 1 << uint(s.n) {
		if i & b == 0 {s.amp[i], s.amp[i | b] = s.amp[i] + s.amp[i | b], s.amp[i] - s.amp[i | b]}
	}
	return true
}

// Turns about the z axis by r eighths of a circle: r = 1 is T, 2 is S, 4 is Z.
turn :: proc "contextless" (s: ^State, q, r: int) -> bool {
	if !has(s, q) {return false}
	for i in 0 ..< 1 << uint(s.n) {
		if i >> uint(q) & 1 == 0 {continue}
		for _ in 0 ..< r & 7 {s.amp[i] = turned(s.amp[i])}
	}
	return true
}

cx :: proc "contextless" (s: ^State, control, target: int) -> bool {
	if !has(s, control) || !has(s, target) || control == target {return false}
	c, t := 1 << uint(control), 1 << uint(target)
	for i in 0 ..< 1 << uint(s.n) {
		if i & c != 0 && i & t == 0 {s.amp[i], s.amp[i | t] = s.amp[i | t], s.amp[i]}
	}
	return true
}

cz :: proc "contextless" (s: ^State, a, b: int) -> bool {
	if !has(s, a) || !has(s, b) || a == b {return false}
	both := 1 << uint(a) | 1 << uint(b)
	for i in 0 ..< 1 << uint(s.n) {
		if i & both == both {s.amp[i] = -s.amp[i]}
	}
	return true
}

// One of four half turns: bit 0 of kind is X, bit 1 is Z, done in this order.
flip :: proc "contextless" (s: ^State, q, kind: int) -> bool {
	if !has(s, q) || kind < 0 || kind > 3 {return false}
	b := 1 << uint(q)
	for i in 0 ..< 1 << uint(s.n) {
		if i & b != 0 {continue}
		if kind & 1 != 0 {s.amp[i], s.amp[i | b] = s.amp[i | b], s.amp[i]}
		if kind & 2 != 0 {s.amp[i | b] = -s.amp[i | b]}
	}
	return true
}

// Keeps the part of the state in which the qubits of mask read as in value.
keep :: proc "contextless" (s: ^State, mask, value: int) {
	for i in 0 ..< 1 << uint(s.n) {
		if i & mask != value {s.amp[i] = {}}
	}
}

// The chance to read value on the qubits of mask.
chance :: proc "contextless" (s: ^State, mask := 0, value := 0) -> Real {
	u, v: i64
	for i in 0 ..< 1 << uint(s.n) {
		if i & mask != value {continue}
		x := s.amp[i]
		u += x[0] * x[0] + x[1] * x[1] + x[2] * x[2] + x[3] * x[3]
		v += x[0] * x[1] + x[1] * x[2] + x[2] * x[3] - x[0] * x[3]
	}
	return real(u, v, s.k)
}

// Everything that looking at one qubit alone can show, in any direction: its arrow. Length 0 means pure luck.
arrow :: proc "contextless" (s: ^State, q: int) -> (a: [3]Real) {
	b := 1 << uint(q)
	sum: Num
	for i in 0 ..< 1 << uint(s.n) {
		if i & b == 0 {sum += mul(conj(s.amp[i]), s.amp[i | b])}
	}
	up, down := chance(s, b, 0), chance(s, b, b)
	return {
		real(2 * sum[0], sum[1] - sum[3], s.k),
		real(2 * sum[2], sum[1] + sum[3], s.k),
		plus(up, {-down.u, -down.v, down.k}),
	}
}

// A way to turn a qubit: H, then r0 eighths, H, r1 eighths, H, r2, H, r3. From |0>, {a, b, 0, 0} points at a * 45 degrees
// from the pole and b * 45 degrees around, counted from -y.
Word :: [4]int

spell :: proc "contextless" (s: ^State, q: int, w: Word) -> bool {
	ok := true
	for r in w {ok = ok && h(s, q) && turn(s, q, r)}
	return ok
}
unspell :: proc "contextless" (s: ^State, q: int, w: Word) -> bool {
	ok := true
	#reverse for r in w {ok = ok && turn(s, q, -r) && h(s, q)}
	return ok
}

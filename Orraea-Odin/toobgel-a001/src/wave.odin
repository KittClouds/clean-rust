// The wave: a quantum walk around the thirteen strands, exact and without end.
//
// It needs i and one over the square root of two. Modulo the prime 2^61 - 1 the number 2^31 is a square root of two, because its square is
// 2^62 = 2 * 2^61 = 2. One over it is 2^30, and multiplying by a power of two only turns the 61 bits around. So the coin is an addition, a
// subtraction and a turn of the bits, no number ever grows, and every step can be undone exactly. What is lost: chances can no longer be
// read as percentages, only compared with values that are known (nothing, all, a half, equal).
package toobgel

import "core:math/bits"

PRIME :: u64(1) << 61 - 1
Number :: [2]u64 // real and imaginary part modulo PRIME, both below PRIME
ONE :: Number{1, 0}

@(private)
settle :: #force_inline proc "contextless" (x: u64) -> u64 { y := x & PRIME + x >> 61; return y - PRIME if y >= PRIME else y }
plus :: #force_inline proc "contextless" (x, y: Number) -> Number { return {settle(x[0] + y[0]), settle(x[1] + y[1])} }
minus :: #force_inline proc "contextless" (x, y: Number) -> Number { return {settle(x[0] + PRIME - y[0]), settle(x[1] + PRIME - y[1])} }
@(private)
turn61 :: #force_inline proc "contextless" (x: u64, k: uint) -> u64 { return settle(x << k & PRIME | x >> (61 - k)) }
over_root2 :: #force_inline proc "contextless" (x: Number) -> Number { return {turn61(x[0], 30), turn61(x[1], 30)} }
@(private)
mul61 :: #force_inline proc "contextless" (x, y: u64) -> u64 {
	high, low := bits.mul_u64(x, y)
	return settle(low & PRIME + settle(high << 3 | low >> 61))
}
times :: proc "contextless" (x, y: Number) -> Number {
	return minus({mul61(x[0], y[0]), mul61(x[0], y[1])}, {mul61(x[1], y[1]), settle(PRIME - mul61(x[1], y[0]))})
}
bar :: #force_inline proc "contextless" (x: Number) -> Number { return {x[0], settle(PRIME - x[1])} }
size :: proc "contextless" (x: Number) -> u64 { return settle(mul61(x[0], x[0]) + mul61(x[1], x[1])) } // the square of its length
to_the :: proc "contextless" (x: Number, n: u128) -> (y: Number) {
	y = ONE
	s := x
	for k := n; k != 0; k >>= 1 { if k & 1 != 0 { y = times(y, s) }; s = times(s, s) }
	return
}
one_over :: proc "contextless" (x: Number) -> Number { return times(bar(x), to_the({size(x), 0}, u128(PRIME - 2))) }
eighth :: proc "contextless" (x: Number, r: int) -> (y: Number) { // r eighths of a full turn
	y = x
	if r & 1 != 0 { y = over_root2({settle(y[0] + PRIME - y[1]), settle(y[0] + y[1])}) }
	for _ in 0 ..< r >> 1 & 3 { y = {settle(PRIME - y[1]), y[0]} }
	return
}

Wave :: struct {
	left, right: [STRANDS]Number,
}
// Half to the left and half to the right.
drop_in :: proc "contextless" (strand: int) -> (w: Wave) { w.left[strand], w.right[strand] = over_root2(ONE), over_root2(ONE); return }

// Coin, then everybody one strand on. Who crosses the seam turns by r eighths. Sites in `mirrors` send everybody back.
wave_step :: proc "contextless" (w: ^Wave, r: int, mirrors: u16 = 0) {
	n: Wave = ---
	for s in 0 ..< STRANDS {
		l, q := w.left[s], w.right[s]
		if mirrors >> uint(s) & 1 != 0 { l, q = q, l } else { l, q = over_root2(plus(l, q)), over_root2(minus(l, q)) }
		if s == 0 { n.left[12] = eighth(l, -r) } else { n.left[s - 1] = l }
		if s == 12 { n.right[0] = eighth(q, r) } else { n.right[s + 1] = q }
	}
	w^ = n
}
wave_back :: proc "contextless" (w: ^Wave, r: int, mirrors: u16 = 0) {
	n: Wave = ---
	for s in 0 ..< STRANDS {
		l := eighth(w.left[12], r) if s == 0 else w.left[s - 1]
		q := eighth(w.right[0], -r) if s == 12 else w.right[s + 1]
		if mirrors >> uint(s) & 1 != 0 { l, q = q, l } else { l, q = over_root2(plus(l, q)), over_root2(minus(l, q)) }
		n.left[s], n.right[s] = l, q
	}
	w^ = n
}
// Total of all chances on these strands. 1 for a whole wave.
wave_size :: proc "contextless" (w: ^Wave, strands: u16 = 0x1FFF) -> (n: u64) {
	for s in 0 ..< STRANDS { if strands >> uint(s) & 1 != 0 { n = settle(n + size(w.left[s])); n = settle(n + size(w.right[s])) } }
	return
}

// The wave has a shadow too, by the same trick: put in two numbers k with k^13 = the seam. Then the pair (left, right) follows by itself.
Wave_Shadow :: [2][2]Number

@(private)
root104 :: proc "contextless" () -> Number { // a number of order 104 whose 13th power is an eighth of a turn
	for a in u64(1) ..< 60 {
		x := to_the({a, 1}, (u128(PRIME) * u128(PRIME) - 1) / 104)
		if to_the(x, 52) == ONE || to_the(x, 8) == ONE { continue }
		for j in 1 ..< 104 { y := to_the(x, u128(j)); if to_the(y, 13) == eighth(ONE, 1) && to_the(y, 8) != ONE { return y } }
	}
	return {}
}
Keys :: struct {k, back: [2]Number, r: int} // back = 1 / k. Modulo this prime the 13th roots of one are real, so the mirror image would be wrong
wave_keys :: proc "contextless" (r: int) -> (k: Keys) {
	x := root104()
	k.r = r & 7
	first := to_the(x, u128(k.r))
	k.k = {times(first, to_the(x, 8)), times(first, to_the(x, 16))}
	k.back = {one_over(k.k[0]), one_over(k.k[1])}
	return
}
wave_shadow :: proc "contextless" (w: ^Wave, keys: ^Keys) -> (s: Wave_Shadow) {
	for k, e in keys.k { for i := STRANDS - 1; i >= 0; i -= 1 { s[e] = {plus(times(s[e][0], k), w.left[i]), plus(times(s[e][1], k), w.right[i])} } }
	return
}
wave_shadow_step :: proc "contextless" (s: ^Wave_Shadow, keys: ^Keys) {
	for k, e in keys.k { l, q := s[e][0], s[e][1]; s[e] = {times(over_root2(plus(l, q)), keys.back[e]), times(over_root2(minus(l, q)), k)} }
}
// Finds one amplitude that was changed to anything at all, up to `window` steps ago, and takes the change back.
wave_heal :: proc "contextless" (w: ^Wave, s: ^Wave_Shadow, keys: ^Keys, window: int) -> (strand, ago: int, ok: bool) {
	d := wave_shadow(w, keys)
	for e in 0 ..< 2 { for c in 0 ..< 2 { d[e][c] = minus(d[e][c], s[e][c]) } }
	if d == {} { return -1, 0, true }
	per := times(keys.k[0], keys.back[1])
	for a in 0 ..= window {
		for c in 0 ..< 2 {
			if d[0][1 - c] != {} || d[1][1 - c] != {} { continue }
			x := d[1][c]
			for i in 0 ..< STRANDS {
				if x == d[0][c] {
					by := times(x, to_the(keys.back[0], u128(i)))
					e: Wave
					if c == 0 { e.left[i] = by } else { e.right[i] = by }
					for _ in 0 ..< a { wave_step(&e, keys.r) }
					for j in 0 ..< STRANDS { w.left[j], w.right[j] = minus(w.left[j], e.left[j]), minus(w.right[j], e.right[j]) }
					return i, a, true
				}
				x = times(x, per)
			}
		}
		for k, e in keys.k { l, q := times(d[e][0], k), times(d[e][1], keys.back[e]); d[e] = {over_root2(plus(l, q)), over_root2(minus(l, q))} } // one step back
	}
	return
}

// The address: a walker is split, its halves go once around in opposite directions and meet again. Read twice, the second time with a quarter turn
// put in. All eight seam turns r would give 2r, so four can be told apart; read with an eighth put in as well, a lost phase never looks like any.
address :: proc "contextless" (r: int, watched: bool) -> (door: int) { // 0 to 3, or -1 when somebody was watching
	one := over_root2(ONE)
	QUARTER :: 2
	port: [2][2]u64
	for t in 0 ..< 2 {
		x, y := eighth(one, -r), eighth(one, r + t * QUARTER)
		if watched { half := size(over_root2(x)); port[t] = {settle(2 * half), settle(2 * half)} } else { port[t] = {size(over_root2(plus(x, y))), size(over_root2(minus(x, y)))} }
	}
	switch {
	case port[0] == {1, 0}: return 0
	case port[1] == {0, 1}: return 1
	case port[0] == {0, 1}: return 2
	case port[1] == {1, 0}: return 3
	}
	return -1
}

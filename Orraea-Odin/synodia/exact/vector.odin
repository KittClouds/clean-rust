// The slow, plain way to hold a few qubits, to compare the engine with.
package synodia_exact

import st "../stab"
import "core:math/bits"

// All 2^n amplitudes as whole complex numbers, up to a common factor.
Vector :: struct {
	n:      int,
	re, im: [64]i64,
}

init :: proc(v: ^Vector, n: int) {
	v^ = {n = n}
	v.re[0] = 1
}
h :: proc(v: ^Vector, q: int) {
	odd := false
	for i in 0 ..< 1 << uint(v.n) {
		j := i | 1 << uint(q)
		if i == j {continue}
		v.re[i], v.re[j] = v.re[i] + v.re[j], v.re[i] - v.re[j]
		v.im[i], v.im[j] = v.im[i] + v.im[j], v.im[i] - v.im[j]
	}
	for i in 0 ..< 1 << uint(v.n) {odd ||= (v.re[i] | v.im[i]) & 1 == 1}
	if !odd {
		for i in 0 ..< 1 << uint(v.n) {v.re[i], v.im[i] = v.re[i] >> 1, v.im[i] >> 1}
	}
}
turn :: proc(v: ^Vector, q: int, back: bool) {
	for i in 0 ..< 1 << uint(v.n) {
		if i >> uint(q) & 1 == 0 {continue}
		if back {v.re[i], v.im[i] = v.im[i], -v.re[i]} else {v.re[i], v.im[i] = -v.im[i], v.re[i]}
	}
}
cx :: proc(v: ^Vector, c, t: int) {
	for i in 0 ..< 1 << uint(v.n) {
		if i >> uint(c) & 1 == 0 || i >> uint(t) & 1 == 1 {continue}
		j := i | 1 << uint(t)
		v.re[i], v.re[j] = v.re[j], v.re[i]
		v.im[i], v.im[j] = v.im[j], v.im[i]
	}
}
cz :: proc(v: ^Vector, a, b: int) {
	for i in 0 ..< 1 << uint(v.n) {
		if (i >> uint(a)) & (i >> uint(b)) & 1 == 1 {v.re[i], v.im[i] = -v.re[i], -v.im[i]}
	}
}
apply :: proc(v: ^Vector, p: ^st.Pauli) -> (w: Vector) {
	x, z := int(p.x[0]), int(p.z[0])
	w.n = v.n
	for i in 0 ..< 1 << uint(v.n) {
		quarter := int(bits.count_ones(x & z)) + 2 * int(bits.count_ones(i & z)) + (2 if p.minus else 0)
		re, im := v.re[i], v.im[i]
		for _ in 0 ..< quarter & 3 {re, im = -im, re}
		w.re[i ~ x], w.im[i ~ x] = re, im
	}
	return
}
// <p> times the squared length, and the squared length.
expect :: proc(v: ^Vector, p: ^st.Pauli) -> (value, length: i64) {
	w := apply(v, p)
	for i in 0 ..< 1 << uint(v.n) {
		value += v.re[i] * w.re[i] + v.im[i] * w.im[i]
		length += v.re[i] * v.re[i] + v.im[i] * v.im[i]
	}
	return
}
project :: proc(v: ^Vector, p: ^st.Pauli, minus: bool) {
	w := apply(v, p)
	for i in 0 ..< 1 << uint(v.n) {
		v.re[i] += -w.re[i] if minus else w.re[i]
		v.im[i] += -w.im[i] if minus else w.im[i]
	}
	all: i64
	for i in 0 ..< 1 << uint(v.n) {all |= v.re[i] | v.im[i]}
	for ; all != 0 && all & 1 == 0; all >>= 1 {
		for i in 0 ..< 1 << uint(v.n) {v.re[i], v.im[i] = v.re[i] >> 1, v.im[i] >> 1}
	}
}

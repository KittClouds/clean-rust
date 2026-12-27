// GoldenTimeGel. One law does all the healing:
//
//     what is here in s ticks + what was here s ticks ago = the four neighbours s places away,   for s = 1, 2, 4, 8, ...
//
// For s = 1 that is ToobGel's law. Adding is "exclusive or", and then squaring a sum squares every part of it, so the law holds at every
// doubled stride too. Time is one more direction, and a wound can be healed from all of them.
//
// A sheet of side 2^k is one line of n = 4^k - 1 places: right is +1, down is +2^k, and the line closes to a ring. There is no seam to look
// after. One place of the square, the last one, does not exist.
package golden

Cell :: u64 // eight bytes live at every place. The law holds for each of the 64 bits by itself
K_MIN :: 5
K_MAX :: 10

Size :: struct {k: uint, side, n: int}
size_of_sheet :: proc "contextless" (k: uint) -> Size { return {k, 1 << k, 1 << (2 * k) - 1} }
place :: #force_inline proc "contextless" (z: Size, x, y: int) -> int { return (y & (z.side - 1)) << z.k | x & (z.side - 1) } // x = y = side-1 does not exist
where_ :: #force_inline proc "contextless" (z: Size, p: int) -> (x, y: int) { return p & (z.side - 1), p >> z.k }
round :: #force_inline proc "contextless" (z: Size, p: int) -> int { return p - z.n if p >= z.n else p + z.n if p < 0 else p } // once round the ring

// Stride 2^j to the right and down, as steps on the line. 2^k to the right is one down, 2^k down is one to the right: after 2k doublings
// the strides come back.
strides :: #force_inline proc "contextless" (z: Size, j: int) -> [2]int {
	m := int(2 * z.k)
	a := j
	for a >= m { a -= m }
	b := a + int(z.k)
	if b >= m { b -= m }
	return {1 << uint(a), 1 << uint(b)}
}
// out += the four neighbours at stride 2^j of every place
add_neighbours :: proc "contextless" (z: Size, out, from: []Cell, j: int) {
	for d in strides(z, j) {
		for s in ([2]int{d, z.n - d}) {
			first := z.n - s
			a, b := out[:first], from[s:][:first]
			#no_bounds_check for i in 0 ..< first { a[i] ~= b[i] }
			c, e := out[first:][:s], from[:s]
			#no_bounds_check for i in 0 ..< s { c[i] ~= e[i] }
		}
	}
}

// ---- The living part ----
// now, before: what every place is and what it was one tick ago.
tick :: proc "contextless" (z: Size, now, before: ^[]Cell) { add_neighbours(z, before^, now^, 0); now^, before^ = before^, now^ }
tick_back :: proc "contextless" (z: Size, now, before: ^[]Cell) { now^, before^ = before^, now^; add_neighbours(z, before^, now^, 0) }

// Goes `ticks` on (or back, when negative) in about log2(ticks)^2 steps and not one by one. more: two lines of working space.
leap :: proc "contextless" (z: Size, now, before: ^[]Cell, ticks: int, more: ^[2][]Cell) {
	if ticks < 0 { now^, before^ = before^, now^; leap(z, now, before, -ticks, more); now^, before^ = before^, now^; return }
	for j := 0; ticks >> uint(j) != 0; j += 1 {
		if ticks >> uint(j) & 1 == 0 { continue }
		// 2^j ticks back from now, and from one tick before now
		copy(more[0], before^)
		for i in 0 ..< j { step_down(z, more, now^, i) }
		far := more[0]
		add_neighbours(z, far, now^, j) // now + 2^j
		// one more: the same for `before`. Its yesterday is found by one tick back.
		spare := more[1]
		copy(spare, now^)
		add_neighbours(z, spare, before^, 0)
		more[0] = now^ // `now` itself is not needed any more
		more[0], more[1] = spare, more[0]
		for i in 0 ..< j { step_down(z, more, before^, i) }
		near := more[0]
		add_neighbours(z, near, before^, j)
		more[0] = before^
		now^, before^ = far, near
	}
}
// more[0] holds t - 2^i. Afterwards it holds t - 2^(i+1), where `at` is t.
@(private)
step_down :: proc "contextless" (z: Size, more: ^[2][]Cell, at: []Cell, i: int) {
	copy(more[1], at)
	add_neighbours(z, more[1], more[0], i)
	more[0], more[1] = more[1], more[0]
}

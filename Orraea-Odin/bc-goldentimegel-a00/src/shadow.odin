// The shadow: a few numbers that follow the living sheet without looking at it, and that know who was hit and when.
//
// Put a number b of the field with 4^k elements into the line of cells. As the law is the same everywhere, the two sums (now, before) follow it by
// themselves: next = t * now + before with t = b + 1/b + b^side + 1/b^side. This t lies in the small field with 2^k elements, so the shadow comes round
// after 2^k + 1 ticks for one kind of b and after 2^k - 1 for the other. One eye of each kind, two clocks: together they tell 4^k - 1 ticks apart.
// The cells are 64 bits wide, and every bit has its own sums. They are kept side by side.
package golden

@(private)
Eye :: struct {b, inverse, trace, period: u32}
Shadow :: [2][2][2 * K_MAX]Cell // eye, now and before, bit of the field

@(private, rodata)
POLYNOMIAL := [K_MAX + 1]u32{5 = 0x409, 6 = 0x1053, 7 = 0x4443, 8 = 0x1100B, 9 = 0x40081, 10 = 0x100009}
@(private, rodata)
EXPONENT := [K_MAX + 1][2]u32{5 = {13, 1}, 6 = {23, 1}, 7 = {11, 1}, 8 = {7, 11}, 9 = {5, 1}, 10 = {13, 23}} // the first with clock 2^k + 1, the second with 2^k - 1

@(private)
times :: proc "contextless" (k: uint, x, y: u32) -> (v: u32) {
	a := x
	for i in 0 ..< 2 * k {
		if y >> i & 1 != 0 { v ~= a }
		a <<= 1
		if a >> (2 * k) != 0 { a ~= POLYNOMIAL[k] }
	}
	return
}
@(private)
power :: proc "contextless" (k: uint, x: u32, e: int) -> (v: u32) {
	v = 1
	a := x
	for i := e; i != 0; i >>= 1 { if i & 1 != 0 { v = times(k, v, a) }; a = times(k, a, a) }
	return
}
@(private)
eye_of :: proc "contextless" (k: uint, e: int) -> (y: Eye) {
	n := 1 << (2 * k) - 1
	y.b = power(k, 2, int(EXPONENT[k][e]))
	y.inverse = power(k, y.b, n - 1)
	down := power(k, y.b, 1 << k)
	y.trace = y.b ~ y.inverse ~ down ~ power(k, down, n - 1)
	y.period = 1 << k + 1 if e == 0 else 1 << k - 1
	return
}
shadow_of :: proc "contextless" (z: Size, now, before: []Cell) -> (s: Shadow) {
	for e in 0 ..< 2 {
		y := eye_of(z.k, e)
		low, high: [1024]u32 // multiplying by b, in two halves of ten bits
		for i in 0 ..< u32(1024) { low[i], high[i] = times(z.k, i, y.b), times(z.k, i << 10 & (1 << (2 * z.k) - 1), y.b) }
		x := u32(1)
		for i in 0 ..< z.n {
			for j in 0 ..< 2 * z.k { m := -Cell(x >> j & 1); s[e][0][j] ~= now[i] & m; s[e][1][j] ~= before[i] & m }
			x = low[x & 1023] ~ high[x >> 10]
		}
	}
	return
}
// One tick, without the sheet.
shadow_tick :: proc "contextless" (k: uint, s: ^Shadow) {
	for e in 0 ..< 2 {
		x := eye_of(k, e).trace
		next := s[e][1]
		for j in 0 ..< 2 * k { // now * trace: bit j of now stands for x^j
			for i in 0 ..< 2 * k { if x >> i & 1 != 0 { next[i] ~= s[e][0][j] } }
			x = times(k, x, 2)
		}
		s[e][1], s[e][0] = s[e][0], next
	}
}
// Whoever writes on purpose tells the shadow too.
shadow_write :: proc "contextless" (k: uint, s: ^Shadow, p: int, change: Cell, before := false) {
	for e in 0 ..< 2 { x := power(k, eye_of(k, e).b, p); for j in 0 ..< 2 * k { if x >> j & 1 != 0 { s[e][int(before)][j] ~= change } } }
}

Hurt :: struct {
	verdict: enum u8 {WELL, ONE, MORE}, // ONE: a single cell was changed, and this is what happened. MORE: something else
	place:   int,
	ago:     int, // ticks. -1: the hit was on `before`, which is the same as a hit in the tick to come
	by:      Cell,
}
// seen: shadow of the sheet as it is. followed: the shadow that walked along.
who_and_when :: proc "contextless" (z: Size, seen, followed: ^Shadow) -> (h: Hurt) {
	k := z.k
	d: Shadow
	by := Cell(0)
	for e in 0 ..< 2 { for i in 0 ..< 2 { for j in 0 ..< 2 * k { d[e][i][j] = seen[e][i][j] ~ followed[e][i][j]; by |= d[e][i][j] } } }
	if by == 0 { return }
	h = {verdict = .MORE}
	v: [2][2]u32
	for e in 0 ..< 2 { for i in 0 ..< 2 { for j in 0 ..< 2 * k {
		if d[e][i][j] == by { v[e][i] |= 1 << j } else if d[e][i][j] != 0 { return } // the 64 bits do not tell the same story
	} } }
	// First eye: its direction now/before says when, on the first clock. Its size says where.
	when_: [2]int
	b := [2]u32{1, 0}
	y := eye_of(k, 0)
	for times(k, v[0][0], b[1]) != times(k, v[0][1], b[0]) { b = {times(k, y.trace, b[0]) ~ b[1], b[0]}; when_[0] += 1; if when_[0] >= int(y.period) { return } }
	x := u32(1)
	i := 0
	for times(k, x, b[0]) != v[0][0] || times(k, x, b[1]) != v[0][1] { x = times(k, x, y.b); i += 1; if i == z.n { return } }
	// Second eye: the place is known, so it only has to say when on the second clock, or that the story is wrong.
	y = eye_of(k, 1)
	b = {power(k, y.b, i), 0}
	for b != v[1] { b = {times(k, y.trace, b[0]) ~ b[1], b[0]}; when_[1] += 1; if when_[1] >= int(y.period) { return } }
	ago := when_[0]
	for m := ago; ; m += 2 { // one round of the first clock is two ticks more than a round of the second
		for m >= int(y.period) { m -= int(y.period) }
		if m == when_[1] { break }
		ago += z.side + 1
	}
	return {.ONE, i, ago if ago < z.n - 1 else -1, by}
}
// Takes back what a hit has done since. more: four lines of working space.
undo :: proc "contextless" (z: Size, now, before: []Cell, h: Hurt, more: ^[4][]Cell) {
	if h.ago < 0 { before[h.place] ~= h.by; return }
	for &c in more[0] { c = 0 }
	for &c in more[1] { c = 0 }
	more[0][h.place] = h.by
	rest := [2][]Cell{more[2], more[3]}
	leap(z, &more[0], &more[1], h.ago, &rest)
	for i in 0 ..< z.n { now[i] ~= more[0][i]; before[i] ~= more[1][i] }
	more[2], more[3] = rest[0], rest[1]
}

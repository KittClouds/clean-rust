// The wave of Labyrinthia, made stronger. It feels which doors of a cell are open, comes in through a small mouth, and a weak try is built
// up by echoes instead of being thrown away. Mazes and dice come from the first tile, which stays as it is.
//
// Numbers are whole, in units of 2^-60. Every tick rounds, by less than 3 units in each number; the wave itself never grows, so the
// errors only add up, and `doubt` says how much they can be at most.
package labyrinthia2

import old "../../labyrinthia/src"

BITS :: 60
ONE :: i64(1) << BITS

Wave :: struct {
	x, y:    []i64, // four for each cell; y is working space
	wire:    []u32, // for each door the door it leads to, a closed door leads to itself
	open:    []u8, // for each cell which of its four doors take part
	mouth:   i64, // the number at the mouth
	start:   int, // the cell with the mouth
	door:    int, // the cell with the hidden door; its signs turn over
	width:   i64, // how wide the mouth is, next to a door
	give:    [5]i64, // for a cell with k doors: 2 / k
	give_at: i64, // the same for the cell with the mouth: 2 / (k + width^2)
}

times :: #force_inline proc "contextless" (a, b: i64) -> i64 {return i64((i128(a) * i128(b) + 1 << (BITS - 1)) >> BITS)}

// num over den in units of 2^-60, rounded down, by long division. num must be below 8 den.
part :: proc "contextless" (num, den: u64) -> i64 {
	left, q: u64
	for i := 63; i >= 0; i -= 1 {
		left = left << 1 | num >> uint(i) & 1
		q <<= 1
		if left >= den {
			left -= den
			q |= 1
		}
	}
	for _ in 0 ..< BITS {
		left <<= 1
		q <<= 1
		if left >= den {
			left -= den
			q |= 1
		}
	}
	return i64(q)
}

doors :: proc "contextless" (mask: u8) -> (n: int) {
	for d in 0 ..< uint(4) {n += int(mask >> d & 1)}
	return
}

// cells as the first tile digs them. With feel only the open doors take part; without it all four do, as in the first tile. The mouth is
// 1 / narrow as wide as a door; narrow = 0 leaves the mouth closed.
set_up :: proc "contextless" (w: ^Wave, side: int, cells: []u8, start, door, narrow: int, feel := true) {
	old.wire_maze(side, cells, w.wire, false)
	for c, i in cells {w.open[i] = c & 15 if feel else 15}
	w.start, w.door = start, door
	for k in 1 ..= 4 {w.give[k] = part(2, u64(k))}
	k, n := u64(doors(w.open[start])), u64(narrow)
	w.width = part(1, n) if n > 0 else 0
	w.give_at = part(2 * n * n, k * n * n + 1) if n > 0 else w.give[k]
}

// The whole wave sits in the mouth.
at_mouth :: proc "contextless" (w: ^Wave) {
	for &v in w.x {v = 0}
	w.mouth = ONE
}

HALF_ROOT :: i64(815238614083298888) // the root of 1/2

// The old way: the wave starts evenly at the doors of its cell. For cells with 1, 2 or 4 doors.
in_cell :: proc "contextless" (w: ^Wave) -> bool {
	k := doors(w.open[w.start])
	if k == 0 || k == 3 {return false}
	for &v in w.x {v = 0}
	w.mouth = 0
	for d in 0 ..< 4 {
		if w.open[w.start] >> uint(d) & 1 == 1 {w.x[4 * w.start + d] = ONE if k == 1 else HALF_ROOT if k == 2 else ONE >> 1}
	}
	return true
}

// What one cell does with its four numbers: twice their middle, as far as doors are open, minus the old one.
@(private)
mix :: #force_inline proc "contextless" (w: ^Wave, cell: int, a: [4]i64) -> [4]i64 {
	if cell == w.door {return {-a[0], -a[1], -a[2], -a[3]}}
	mask := w.open[cell]
	s := a[0] + a[1] + a[2] + a[3]
	if cell == w.start {
		s = times(w.give_at, s + times(w.width, w.mouth))
		w.mouth = times(w.width, s) - w.mouth
	} else {
		s = times(w.give[doors(mask)], s)
	}
	out: [4]i64
	for d in 0 ..< 4 {
		if mask >> uint(d) & 1 == 1 {out[d] = s - a[d]}
	}
	return out
}

// One tick: every cell mixes, then every number goes through its door. At the mouth it comes back with its sign turned.
step :: proc "contextless" (w: ^Wave) {
	for b := 0; b < len(w.x); b += 4 {
		for v, d in mix(w, b >> 2, {w.x[b], w.x[b + 1], w.x[b + 2], w.x[b + 3]}) {w.y[w.wire[b + d]] = v}
	}
	w.mouth = -w.mouth
	w.x, w.y = w.y, w.x
}

// The tick undone: first back through the doors, then mix, which undoes itself.
unstep :: proc "contextless" (w: ^Wave) {
	w.mouth = -w.mouth
	for b := 0; b < len(w.x); b += 4 {
		for v, d in mix(w, b >> 2, {w.x[w.wire[b]], w.x[w.wire[b + 1]], w.x[w.wire[b + 2]], w.x[w.wire[b + 3]]}) {w.y[b + d] = v}
	}
	w.x, w.y = w.y, w.x
}

turn_over :: proc "contextless" (w: ^Wave, cell: int) {
	for &v in w.x[4 * cell:][:4] {v = -v}
}

// One echo, for a wave that has run `ticks`: turn the signs at the door, run back, turn the sign at the mouth, run forth again.
// Costs 2 * ticks + 2.
echo :: proc "contextless" (w: ^Wave, ticks: int) {
	turn_over(w, w.door)
	for _ in 0 ..< ticks {unstep(w)}
	w.mouth = -w.mouth
	for _ in 0 ..< ticks {step(w)}
}

chance :: proc "contextless" (w: ^Wave, cell: int) -> i64 {
	s: i128
	for v in w.x[4 * cell:][:4] {s += i128(v) * i128(v)}
	return i64((s + 1 << (BITS - 1)) >> BITS)
}

// All chances together, the mouth included.
whole :: proc "contextless" (w: ^Wave) -> i64 {
	s := i128(w.mouth) * i128(w.mouth)
	for v in w.x {s += i128(v) * i128(v)}
	return i64((s + 1 << (BITS - 1)) >> BITS)
}

// How far the whole wave can be from the true one after so many ticks, as the length of the difference, in units of 2^-60.
// A chance can be wrong by at most three times that.
doubt :: proc "contextless" (side, ticks: int) -> i64 {return i64(ticks * (6 * side + 18))}

// What a chance p becomes after some echoes, without running them: the sine of the angle becomes the sine of 2 * echoes + 1 times the angle.
after_echoes :: proc "contextless" (p: i64, echoes: int) -> i64 {
	FINE :: 4 // the running number can be as large as 2 * echoes + 1, so it gets fewer places
	turn := ONE - 2 * p
	before, now := -(ONE >> FINE), ONE >> FINE
	for _ in 0 ..< echoes {before, now = now, 2 * times(turn, now) - before}
	return i64(i128(times(p, now)) * i128(now) >> (BITS - 2 * FINE))
}
MOST_ECHOES :: 60

// Ticks of one try: there, the echoes, and a tick for looking.
price :: proc "contextless" (ticks, echoes: int) -> int {return (2 * echoes + 1) * ticks + 2 * echoes + 1}

// The sum of the wave over time. What stays in it is the current that would flow from the mouth to the door if the maze were made of wire.
gather :: proc "contextless" (w: ^Wave, sum: []i128) {
	for v, i in w.x {sum[i] += i128(v)}
}

package labyrinthia2_test

import old "../../labyrinthia/src"
import la "../src"
import "core:testing"

Space :: struct {
	x, y:        [1024]i64,
	wire:        [1024]u32,
	open, cells: [256]u8,
	path:        [256]u32,
	near, queue: [256]i32,
	entered:     [256]bool,
	sum:         [1024]i128,
}
wave :: proc(s: ^Space, cells: int) -> la.Wave {return {x = s.x[:4 * cells], y = s.y[:4 * cells], wire = s.wire[:4 * cells], open = s.open[:cells]}}
near :: proc(a, b: i64) -> bool {return abs(a - b) < 300}
// 0 - 1 - 3 in a square of four; cell 2 is walled in.
corridor :: proc(s: ^Space) {
	old.frame(2, s.cells[:4])
	old.set_door(2, s.cells[:4], 0, 1, true)
	old.set_door(2, s.cells[:4], 1, 2, true)
}
FIFTH :: la.ONE / 5

@(test)
numbers :: proc(t: ^testing.T) {
	testing.expect(t, la.part(2, 1) == 2 * la.ONE && la.part(2, 4) == la.ONE / 2 && la.part(1, 3) == la.ONE / 3 && la.part(2, 3) == 2 * la.ONE / 3)
	testing.expect(t, la.part(18, 37) == i64(18 * i128(la.ONE) / 37))
	testing.expect(t, la.times(la.ONE, la.ONE) == la.ONE && la.times(-la.ONE, 5) == -5 && la.times(la.ONE / 2, 3) == 2 && la.times(la.ONE / 4, 5) == 1)
	testing.expect(t, near(la.times(la.HALF_ROOT, la.HALF_ROOT), la.ONE / 2))
	testing.expect(t, la.doors(0) == 0 && la.doors(5) == 2 && la.doors(15) == 4 && la.doors(8) == 1)
	testing.expect(t, la.price(10, 0) == 11 && la.price(10, 2) == 55 && la.best_on_foot_twice(64) == 64)
	testing.expect(t, la.doubt(8, 10) == 660)
}

@(test)
a_corridor_by_hand :: proc(t: ^testing.T) {
	s := new(Space)
	defer free(s)
	corridor(s)
	w := wave(s, 4)
	la.set_up(&w, 2, s.cells[:4], 0, 3, 1) // the mouth as wide as a door
	testing.expect(t, w.open[0] == 2 && w.open[1] == 12 && w.open[2] == 0 && w.open[3] == 1 && w.wire[4 * 2] == 8)
	la.at_mouth(&w)
	la.step(&w)
	testing.expect(t, near(w.mouth, 0) && near(w.x[4 + 3], la.ONE))
	la.step(&w)
	testing.expect(t, near(w.x[12], la.ONE) && near(la.chance(&w, 3), la.ONE) && near(la.chance(&w, 1), 0))
	la.step(&w) // the door turns the sign
	testing.expect(t, near(w.x[4 + 2], -la.ONE))
	la.step(&w)
	testing.expect(t, near(w.x[1], -la.ONE))
	la.step(&w) // and the mouth turns it back
	testing.expect(t, near(w.mouth, la.ONE) && near(w.x[1], 0) && near(la.whole(&w), la.ONE))
	la.set_up(&w, 2, s.cells[:4], 0, 3, 2) // half as wide: 3/5 stay, 4/5 go
	la.at_mouth(&w)
	testing.expect(t, w.x[1] == 0)
	la.step(&w)
	testing.expect(t, near(w.mouth, 3 * FIFTH) && near(w.x[7], 4 * FIFTH) && near(la.whole(&w), la.ONE))
}

@(test)
without_a_mouth :: proc(t: ^testing.T) {
	s := new(Space)
	defer free(s)
	corridor(s)
	w := wave(s, 4)
	la.set_up(&w, 2, s.cells[:4], 0, -1, 0)
	w.mouth = 7
	testing.expect(t, la.in_cell(&w) && w.mouth == 0 && w.x[1] == la.ONE && w.x[0] == 0)
	for _ in 0 ..< 2 {la.step(&w)}
	testing.expect(t, near(w.x[12], la.ONE) && w.mouth == 0)
	la.set_up(&w, 2, s.cells[:4], 1, -1, 0)
	testing.expect(t, la.in_cell(&w) && w.x[6] == la.HALF_ROOT && w.x[7] == la.HALF_ROOT && w.x[1] == 0 && near(la.whole(&w), la.ONE))
	la.set_up(&w, 2, s.cells[:4], 2, -1, 0)
	testing.expect(t, !la.in_cell(&w))
	la.set_up(&w, 2, s.cells[:4], 0, -1, 0, false) // all four doors, as in the first tile
	testing.expect(t, la.in_cell(&w) && w.x[0] == la.ONE / 2 && w.x[3] == la.ONE / 2)
	w.x[1] = 0
	la.step(&w) // 1/2 0 1/2 1/2: twice the middle is 3/4
	testing.expect(t, near(w.x[7], 3 * la.ONE / 4) && near(w.x[0], la.ONE / 4) && near(w.x[1], 0))
}

maze :: proc(s: ^Space, seed, loops: int) -> (d: old.Dice) {
	d = old.Dice{u64(seed)}
	old.dig(8, s.cells[:64], s.path[:64], loops, &d)
	return
}

@(test)
there_and_back :: proc(t: ^testing.T) {
	s := new(Space)
	defer free(s)
	for seed in 0 ..< 12 {
		maze(s, seed, 30)
		w := wave(s, 64)
		la.set_up(&w, 8, s.cells[:64], 9, 40, 1 + seed % 4)
		la.at_mouth(&w)
		for i in 1 ..= 90 {
			la.step(&w)
			testing.expect(t, abs(la.whole(&w) - la.ONE) <= 3 * la.doubt(8, i))
		}
		testing.expect(t, abs(w.mouth) < la.ONE - 1000)
		for _ in 0 ..< 90 {la.unstep(&w)}
		testing.expect(t, abs(w.mouth - la.ONE) < 3000)
		for v in w.x {testing.expect(t, abs(v) < 3000)}
	}
}

@(test)
echoes_build_it_up :: proc(t: ^testing.T) {
	s := new(Space)
	defer free(s)
	for seed in 0 ..< 10 {
		maze(s, seed, 60)
		w := wave(s, 64)
		la.set_up(&w, 8, s.cells[:64], 0, 44, 3)
		la.at_mouth(&w)
		for _ in 0 ..< 25 {la.step(&w)}
		p := la.chance(&w, 44)
		testing.expect(t, la.after_echoes(p, 0) == p || near(la.after_echoes(p, 0), p))
		for e in 1 ..= 4 {
			la.echo(&w, 25)
			testing.expect(t, abs(la.chance(&w, 44) - la.after_echoes(p, e)) < 200_000)
		}
	}
	testing.expect(t, near(la.after_echoes(la.ONE / 4, 1), la.ONE) && near(la.after_echoes(0, 5), 0)) // 30 degrees three times is 90
	testing.expect(t, abs(la.after_echoes(la.ONE / 4, la.MOST_ECHOES) - la.ONE / 4) < 1 << 24) // 121 times 30 degrees is 30 and ten turns
}

@(test)
a_current_stands_still :: proc(t: ^testing.T) {
	s := new(Space)
	defer free(s)
	corridor(s)
	w := wave(s, 4)
	la.set_up(&w, 2, s.cells[:4], 0, 3, 2)
	la.at_mouth(&w)
	// One unit flows 0 - 1 - 3 and comes in by the mouth, which is half as wide: its number is -2.
	U :: la.ONE / 8
	w.mouth = -2 * U
	w.x[1], w.x[7], w.x[6], w.x[12] = U, -U, U, -U
	for _ in 0 ..< 50 {la.step(&w)}
	testing.expect(t, near(w.mouth, -2 * U) && near(w.x[1], U) && near(w.x[7], -U) && near(w.x[6], U) && near(w.x[12], -U))
	for _ in 0 ..< 3 {la.gather(&w, s.sum[:16])}
	testing.expect(t, near(i64(s.sum[1]), 3 * U) && near(i64(s.sum[7]), -3 * U) && s.sum[0] == 0)
}

@(test)
with_a_map :: proc(t: ^testing.T) {
	s := new(Space)
	defer free(s)
	d := old.Dice{5}
	go :: proc(s: ^Space, cells, start, door: int, d: ^old.Dice) -> int {return la.map_maker(s.wire[:4 * cells], s.entered[:cells], s.near[:cells], s.queue[:cells], start, door, d)}
	corridor(s)
	old.wire_maze(2, s.cells[:4], s.wire[:16], false)
	testing.expect(t, go(s, 4, 0, 3, &d) == 2 && go(s, 4, 3, 3, &d) == 0 && go(s, 4, 0, 2, &d) == -1)
	// A star: from the middle of a square of nine to its four neighbours, nothing else. The door is found after 1, 3, 5 or 7 moves.
	old.frame(3, s.cells[:9])
	for k in 0 ..< 4 {old.set_door(3, s.cells[:9], 4, k, true)}
	old.wire_maze(3, s.cells[:9], s.wire[:36], false)
	seen: [8]int
	for _ in 0 ..< 4000 {seen[clamp(go(s, 9, 4, 1, &d), 0, 7)] += 1}
	for n, k in seen {testing.expect(t, (n > 880 && n < 1120) if k & 1 == 1 else n == 0)}
	// Nearest first: from the end of a hall of five with a side room next to the end, the side room comes before the far end.
	old.frame(5, s.cells[:25])
	for c in 0 ..< 4 {old.set_door(5, s.cells[:25], c, 1, true)}
	old.set_door(5, s.cells[:25], 1, 2, true) // 1 - 6
	old.wire_maze(5, s.cells[:25], s.wire[:100], false)
	least, most := 99, 0
	for _ in 0 ..< 200 {
		n := go(s, 25, 0, 4, &d)
		least, most = min(least, n), max(most, n)
	}
	testing.expect(t, least == 4 && most == 6) // straight on, or the side room first; from cell 2 the side room is two away, cell 3 one
	// A ring of eight around a wall: chalk walks all the way back, a map takes the short way.
	old.frame(3, s.cells[:9])
	for v in ([8][2]int{{0, 1}, {1, 1}, {2, 2}, {5, 2}, {8, 3}, {7, 3}, {6, 0}, {3, 0}}) {old.set_door(3, s.cells[:9], v[0], v[1], true)}
	old.set_door(3, s.cells[:9], 3, 1, true) // and the middle, by a door from 3
	old.wire_maze(3, s.cells[:9], s.wire[:36], false)
	most = 0
	for _ in 0 ..< 400 {most = max(most, go(s, 9, 0, 4, &d))}
	testing.expect(t, most == 10) // 3 first, then all the way round to 1: 7 moves, and over 0 and 3 into the middle: 3 more. Chalk would need 14.
	// Among equally near cells each has the same chance, also when they lie behind different cells. In an open field of 3 by 4 the door in
	// cell 7 then takes exactly 12 moves in 7 of 144 walks, worked out over all walks with fractions. Taking the first group found gives less or more by a half.
	old.frame(4, s.cells[:16])
	for c in 0 ..< 12 {
		if c & 3 < 3 {old.set_door(4, s.cells[:16], c, 1, true)}
		if c < 8 {old.set_door(4, s.cells[:16], c, 2, true)}
	}
	old.wire_maze(4, s.cells[:16], s.wire[:64], false)
	twelve := 0
	for _ in 0 ..< 40_000 {twelve += int(go(s, 16, 0, 7, &d) == 12)}
	testing.expect(t, abs(twelve - 1944) < 200)
}

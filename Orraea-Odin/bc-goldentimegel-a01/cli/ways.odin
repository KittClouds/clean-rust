package main

import "core:fmt"
import "core:time"
import g "../../bc-goldentimegel-a00/src"
import n "../src"

Damage :: enum {WHOLE, DUST_10, DUST_30, DUST_38, CRATERS, LABYRINTH}
damage :: proc(t: ^n.Nest, side: int, dead: []u8, kind: Damage, d: ^Dice) {
	for &x, p in dead { x = u8(!n.exists(t, p)) }
	dust :: proc(dead: []u8, d: ^Dice, percent: int) { for &x in dead { x |= u8(below(d, 100) < percent) } }
	#partial switch kind {
	case .DUST_10: dust(dead, d, 10)
	case .DUST_30: dust(dead, d, 30)
	case .DUST_38: dust(dead, d, 38)
	case .CRATERS:
		for done := 0; 3 * done < side * side; {
			r, x, y := 1 + below(d, side >> 3), below(d, side), below(d, side)
			for v in max(0, y - r) ..= min(side - 1, y + r) { for u in max(0, x - r) ..= min(side - 1, x + r) { if (u - x) * (u - x) + (v - y) * (v - y) <= r * r { p := spot(t, u, v); done += int(dead[p] == 0); dead[p] = 1 } } }
		}
	case .LABYRINTH:
		plain := make([]u8, side * side); defer delete(plain)
		for &x, p in plain { x = u8(p % side & 1 != 0 || p / side & 1 != 0) }
		stack := make([dynamic]int); defer delete(stack)
		seen := make([]bool, len(plain)); defer delete(seen)
		append(&stack, 0); seen[0] = true
		step := [4]int{1, side, -1, -side}
		for len(stack) > 0 {
			p := stack[len(stack) - 1]
			x, y := p % side, p / side
			ways: [4]int; m := 0
			for w in 0 ..< 4 { if w == 0 && x + 2 >= side || w == 1 && y + 2 >= side || w == 2 && x < 2 || w == 3 && y < 2 { continue }; if !seen[p + 2 * step[w]] { ways[m] = w; m += 1 } }
			if m == 0 { pop(&stack); continue }
			q := step[ways[below(d, m)]]
			plain[p + q], seen[p + 2 * q] = 0, true
			append(&stack, p + 2 * q)
		}
		for &x, p in plain { if (p % side & 1) != (p / side & 1) && below(d, 10) == 0 { x = 0 }; dead[spot(t, p % side, p / side)] |= x }
	}
}
flood :: proc(t: ^n.Nest, dead: []u8, goal: int, far, queue: []i32) { // the truth
	for &f in far { f = -1 }
	far[goal] = 0; queue[0] = i32(goal)
	for head, tail := 0, 1; head < tail; head += 1 { p := int(queue[head]); for w in 0 ..< 4 { q := n.beside(t, p, w); if q >= 0 && dead[q] == 0 && far[q] < 0 { far[q] = far[p] + 1; queue[tail] = i32(q); tail += 1 } } }
}
// Base camp's way on the same sheet: one hand on the wall, no map at all.
hand :: proc(z: g.Size, dead: []u8, from, to: int, d: ^Dice) -> (arrived: bool, steps: int) {
	w := g.Walker{at = i32(from), to = i32(to)}
	for {
		next, way := g.think(z, dead, &w)
		if next == .WALL { next, way = g.take_hand(z, dead, &w, below(d, 2) == 0) }
		if next != .STEP { return next == .ARRIVED, steps }
		g.go(z, &w, way)
		steps += 1
	}
}
ways :: proc(ks: []uint, seed: u64) {
	d := Dice{seed * 1000 + u64(len(ks)) * 100 + u64(ks[0] * 10 + ks[1])}
	total, small, side := n.places_of(ks), 1 << (2 * ks[0]), 1
	for k in ks { side <<= k }
	fibres: [n.LAYERS][]g.Cell
	for k, i in ks { fibres[i] = make([]g.Cell, g.RUNGS_MAX << (2 * k)) }
	t := n.nest_on(ks, make([]g.Cell, n.rungs_of(ks) * total), make([]u32, total), fibres[:len(ks)])
	dead := make([]u8, total)
	m := n.Rooms{&t, small, dead, make([]i32, total), make([]i32, total)}
	far, truth, queue, path := make([]i32, total), make([]i32, total), make([]i32, total), make([]i32, small)
	flat, coin := g.size_of_sheet(0), Dice{seed + 5}
	for 1 << flat.k < side { flat = g.size_of_sheet(flat.k + 1) }
	plain := make([]u8, total)
	w := n.Small{make([]i32, small), make([]i32, small)}
	fmt.println("gate,nest,side,damage,letters,arrived,no_way,wrong,steps,shortest,worst_in_percent,rooms,hand_arrived,hand_steps,microseconds_per_gel,microseconds_per_call")
	for kind in Damage {
		letters, arrived, nowhere, wrong, steps, shortest, worst, rooms, by_hand, hand_steps := 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
		look, call: time.Duration
		sheets, goals := 6 if side < 512 else 3 if side < 1024 else 2, 10
		for _ in 0 ..< sheets {
			damage(&t, side, dead, kind, &d)
			a := time.tick_now()
			for gel := 0; gel < total; gel += small { n.look_round(&m, gel) }
			look += time.tick_since(a)
			for x, p in dead { u, v := n.at_(&t, p); plain[v * side + u] = x }
			for r, p in m.room { rooms += int(int(r) == p) }
			for _ in 0 ..< goals {
				goal := below(&d, total); for dead[goal] != 0 { goal = below(&d, total) }
				a = time.tick_now()
				n.call_out(&m, goal, far)
				call += time.tick_since(a)
				flood(&t, dead, goal, truth, queue)
				for _ in 0 ..< 20 {
					at := below(&d, total); for dead[at] != 0 { at = below(&d, total) }
					from := at
					{ u, v := n.at_(&t, at); a, b := n.at_(&t, goal); there, s := hand(flat, plain, v * side + u, b * side + a, &coin); if there { by_hand += 1; hand_steps += s } }
					letters += 1
					gone := 0
					for {
						next, s := n.plan(&m, far, at, goal, &w, path)
						if next == .ARRIVED { arrived += 1; if truth[from] < 0 { wrong += 1 }; steps += gone; shortest += int(truth[from]); if truth[from] > 0 { worst = max(worst, 100 * gone / int(truth[from])) }; break }
						if next == .NO_WAY { nowhere += 1; if truth[from] >= 0 { wrong += 1 }; break }
						for x in path[:s] { ok := false; for way in 0 ..< 4 { ok ||= n.beside(&t, at, way) == int(x) }; if !ok || dead[x] != 0 { wrong += 1 }; at = int(x) }
						gone += s
						if s == 0 || gone > total { wrong += 1; break }
					}
				}
			}
		}
		fmt.printf("ways,%s,%d,%v,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%.1f,%.1f\n", name(ks), side, kind, letters, arrived, nowhere, wrong, steps, shortest, worst, rooms / sheets, by_hand, hand_steps, time.duration_microseconds(look) / f64(sheets * (total / small)), time.duration_microseconds(call) / f64(sheets * goals))
	}
}

package main

import g "../src"

Dice :: struct {s: u64}
roll :: proc(d: ^Dice) -> u64 { d.s += 0x9E37_79B9_7F4A_7C15; z := d.s; z = (z ~ z >> 30) * 0xBF58_476D_1CE4_E5B9; z = (z ~ z >> 27) * 0x94D0_49BB_1331_11EB; return z ~ z >> 31 }
below :: proc(d: ^Dice, n: int) -> int { return int(roll(d) >> 33) % n }

// ---- A body with its lines ----
new_body :: proc(k: uint, letters: int, h: g.Habits, crumbs: i32) -> ^g.Body {
	n := 1 << (2 * k)
	b := new(g.Body)
	b.dead, b.goo, b.line, b.post, b.used = make([]u8, n), make([]i32, n), make([]u8, n), make([][2]u8, n), make([][4]u8, n)
	b.tube = {make([]g.Tube, n), make([]g.Tube, n)}
	b.hunger = {make([]u8, n), make([]u8, n)}
	b.letters, b.memory, b.reports = make([]g.Armoured, letters), make([]g.Memory, 65536), make([]g.Report, 3 * letters)
	if h.call > 0 { for &x in b.scent { x.mark, x.front = make([]g.Mark, n), make([]i32, n) } }
	g.wake(b, k, h, crumbs)
	return b
}
end_body :: proc(b: ^g.Body) {
	delete(b.dead); delete(b.goo); delete(b.line); delete(b.post); delete(b.used); delete(b.tube[0]); delete(b.tube[1]); delete(b.hunger[0]); delete(b.hunger[1])
	for x in b.scent { delete(x.mark); delete(x.front) }
	delete(b.letters); delete(b.memory); delete(b.reports); free(b)
}

// ---- Damage ----
Damage :: enum {WHOLE, DUST_10, DUST_30, DUST_38, CRATERS, LABYRINTH}
damage :: proc(z: g.Size, dead: []u8, kind: Damage, d: ^Dice) {
	for &x in dead { x = 0 }
	dust :: proc(dead: []u8, d: ^Dice, percent: int) { for &x in dead { x = u8(below(d, 100) < percent) } }
	#partial switch kind {
	case .DUST_10: dust(dead, d, 10)
	case .DUST_30: dust(dead, d, 30)
	case .DUST_38: dust(dead, d, 38)
	case .CRATERS: // round holes of all sizes up to an eighth of the side, over about a third of the sheet
		for done := 0; 3 * done < z.n; {
			r, x, y := 1 + below(d, z.side >> 3), below(d, z.side), below(d, z.side)
			for v in max(0, y - r) ..= min(z.side - 1, y + r) { for u in max(0, x - r) ..= min(z.side - 1, x + r) { if (u - x) * (u - x) + (v - y) * (v - y) <= r * r { p := v * z.side + u; done += int(dead[p] == 0); dead[p] = 1 } } }
		}
	case .LABYRINTH: // rooms on even places, one door less than rooms (found by a random walk back), and every tenth other door opened too
		for &x, p in dead { x = u8(p % z.side & 1 != 0 || p / z.side & 1 != 0) }
		stack := make([dynamic]int); defer delete(stack)
		seen := make([]bool, len(dead)); defer delete(seen)
		append(&stack, 0); seen[0] = true
		for len(stack) > 0 {
			p := stack[len(stack) - 1]
			ways: [4]int; m := 0
			for w in 0 ..< 4 { if q := g.beside(z, p, w); q >= 0 { if r := g.beside(z, q, w); r >= 0 && !seen[r] { ways[m] = w; m += 1 } } }
			if m == 0 { pop(&stack); continue }
			q := g.beside(z, p, ways[below(d, m)])
			r := q + (q - p)
			dead[q], seen[r] = 0, true
			append(&stack, r)
		}
		for &x, p in dead { if (p % z.side & 1) != (p / z.side & 1) && below(d, 10) == 0 { x = 0 } }
	}
	dead[z.n] = 1
}
// The truth: steps from every place to the goal, -1 where there is no way.
flood :: proc(z: g.Size, dead: []u8, goal: int, far, queue: []i32) {
	for &f in far { f = -1 }
	far[goal] = 0; queue[0] = i32(goal)
	for head, tail := 0, 1; head < tail; head += 1 {
		p := int(queue[head])
		for w in 0 ..< 4 { q := g.beside(z, p, w); if q >= 0 && dead[q] == 0 && far[q] < 0 { far[q] = far[p] + 1; queue[tail] = i32(q); tail += 1 } }
	}
}
alive_place :: proc(z: g.Size, dead: []u8, d: ^Dice) -> int { for { p := below(d, z.n); if dead[p] == 0 { return p } } }
// A single walker with a rule for its hands. Only the pure mathematics of the ways, no body.
Hands :: enum {RIGHT, LEFT, COIN}
walk :: proc(z: g.Size, dead: []u8, from, to: int, hands: Hands, d: ^Dice) -> (next: g.Next, steps: int, w: g.Walker) {
	w = {at = i32(from), to = i32(to)}
	for {
		way: int
		next, way = g.think(z, dead, &w)
		if next == .WALL { next, way = g.take_hand(z, dead, &w, hands == .LEFT || hands == .COIN && below(d, 2) == 0) }
		if next != .STEP { return }
		g.go(z, &w, way)
		steps += 1
		if steps > 100 * z.n { return } // cannot happen, and would be counted as wrong
	}
}

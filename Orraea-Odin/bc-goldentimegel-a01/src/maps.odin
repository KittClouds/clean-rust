// Two maps for a letter.
//
// A small gel may be open from left to right and shut from top to bottom, so "is this gel open" is the wrong question. The right one is: which rooms does
// it have? A room is all places of one small gel between which one can walk without leaving it. When a wound opens or closes, only the gels it touches
// look for their rooms again.
//
//   big map    from room to room. A goal is called out once, and every room learns how many rooms away it is.
//   small map  inside one gel, to the door into a room that is nearer.
//
// Rooms lead to each other exactly when a letter can walk from one to the other. So when no call was heard, there is no way, and that is certain.
package nest

import g "../../bc-goldentimegel-a00/src"

UNHEARD :: i32(1) << 30
Rooms :: struct {
	t:     ^Nest,
	small: int, // places of a small gel with the one that does not exist, 4^k
	dead:  []u8, // total: wounds over a place. The caller sets those that do not exist to 1
	room:  []i32, // total: the first place of the room it lies in, -1 where it is dead
	queue: []i32, // total, working space
}
// The next place to the right, down, to the left, up. -1: the edge of the picture. Gels lie side by side, so the way may lead into the next one.
beside :: proc "contextless" (t: ^Nest, p, way: int) -> int {
	q := p
	for i in 0 ..< t.layers {
		z := t.book[i].size
		c := p >> t.shift[i] & z.n
		d := g.beside(z, c, way)
		if d >= 0 { return q + (d - c) << t.shift[i] }
		e := c - (z.side - 1) if way == g.RIGHT else c + (z.side - 1) if way == g.LEFT else c & (z.side - 1) if way == g.DOWN else c | (z.side - 1) << z.k
		q += (e - c) << t.shift[i] // in on the other side of the gel next door
	}
	return -1
}
at_ :: proc "contextless" (t: ^Nest, p: int) -> (x, y: int) { for i := t.layers - 1; i >= 0; i -= 1 { z := t.book[i].size; c := p >> t.shift[i] & z.n; x = x << z.k | c & (z.side - 1); y = y << z.k | c >> z.k }; return }
apart :: proc "contextless" (t: ^Nest, p, q: int) -> int { a, b := at_(t, p); c, d := at_(t, q); return abs(a - c) + abs(b - d) }

look_round :: proc "contextless" (m: ^Rooms, gel: int) { // gel: its first place
	z := m.t.book[0].size
	for p in gel ..< gel + m.small { m.room[p] = -1 }
	for first in gel ..< gel + m.small {
		if m.dead[first] != 0 || m.room[first] >= 0 { continue }
		m.room[first] = i32(first)
		m.queue[0] = i32(first)
		for head, tail := 0, 1; head < tail; head += 1 {
			c := int(m.queue[head]) - gel
			for w in 0 ..< 4 { d := g.beside(z, c, w); if d >= 0 && m.dead[gel + d] == 0 && m.room[gel + d] < 0 { m.room[gel + d] = i32(first); m.queue[tail] = i32(gel + d); tail += 1 } }
		}
	}
}
// far: total. For the first place of every room: how many rooms away the goal is.
call_out :: proc "contextless" (m: ^Rooms, goal: int, far: []i32) -> (rooms: int) {
	for &f in far[:m.t.total] { f = UNHEARD }
	if m.dead[goal] != 0 { return }
	z := m.t.book[0].size
	far[m.room[goal]] = 0
	m.queue[0] = m.room[goal]
	tail := 1
	for head := 0; head < tail; head += 1 {
		r := m.queue[head]
		gel := int(r) &~ (m.small - 1)
		for w in 0 ..< 4 { for i in 0 ..< z.side {
			p := gel + (i << z.k | (z.side - 1) if w == g.RIGHT else i << z.k if w == g.LEFT else (z.side - 1) << z.k | i if w == g.DOWN else i)
			if m.room[p] != r { continue }
			q := beside(m.t, p, w)
			if q < 0 || m.dead[q] != 0 || far[m.room[q]] != UNHEARD { continue }
			far[m.room[q]] = far[r] + 1
			m.queue[tail] = m.room[q]; tail += 1
		} }
	}
	return tail
}
Next :: enum u8 {STEP, ARRIVED, NO_WAY}
Small :: struct {from: []i32, queue: []i32} // working space, places of a small gel
// The way from here into the next room, the step through the door included. path gets the places one after the other, at most `small`.
plan :: proc "contextless" (m: ^Rooms, far: []i32, from, goal: int, w: ^Small, path: []i32) -> (next: Next, steps: int) {
	if from == goal { return .ARRIVED, 0 }
	if m.dead[from] != 0 || far[m.room[from]] == UNHEARD { return .NO_WAY, 0 }
	z, gel := m.t.book[0].size, from &~ (m.small - 1)
	here := far[m.room[from]]
	for &f in w.from[:m.small] { f = -1 }
	w.from[from - gel] = i32(from - gel)
	w.queue[0] = i32(from - gel)
	best, last, door := 1 << 30, -1, -1 // the door with the shortest way through it, as far as one can tell from here
	level, end := 0, 1
	search: for head, tail := 0, 1; head < tail; head += 1 {
		if head == end { level += 1; end = tail }
		c := int(w.queue[head])
		if here == 0 && gel + c == goal { last = c; break search }
		for way in 0 ..< 4 {
			d := g.beside(z, c, way)
			if d >= 0 { if m.dead[gel + d] == 0 && w.from[d] < 0 { w.from[d] = i32(c); w.queue[tail] = i32(d); tail += 1 }; continue }
			if here == 0 { continue }
			q := beside(m.t, gel + c, way)
			if q < 0 || m.dead[q] != 0 || far[m.room[q]] >= here { continue }
			if price := level + 1 + apart(m.t, q, goal); price < best { best, last, door = price, c, q }
		}
	}
	for c := last; c != from - gel; c = int(w.from[c]) { steps += 1 }
	i := steps
	for c := last; c != from - gel; c = int(w.from[c]) { i -= 1; path[i] = i32(gel + c) }
	if door >= 0 { path[steps] = i32(door); steps += 1 }
	return .STEP, steps
}

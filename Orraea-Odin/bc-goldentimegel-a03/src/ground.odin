// From the web to the ground: which tubes shall be there?
package homes

import g "../../bc-goldentimegel-a00/src"

Ground :: struct {
	b:     ^g.Body,
	want:  [2][]u8, // for every tube: ticks that it is still wanted. ALWAYS: it is on a road
	far:   []i32, // working space, a number for every place each
	queue: []i32,
}
ALWAYS :: 255
GRACE :: 96 // an old road stays until the new one is closed
// The shortest way over living places, along roads that are there already where that is no longer.
pave :: proc "contextless" (d: ^Ground, from, to: int) -> bool {
	z := d.b.size
	for &f in d.far { f = -1 }
	d.far[to] = 0; d.queue[0] = i32(to)
	search: for head, tail := 0, 1; head < tail; head += 1 {
		p := int(d.queue[head])
		for w in 0 ..< 4 { q := g.beside(z, p, w); if q >= 0 && d.b.dead[q] == 0 && d.far[q] < 0 { d.far[q] = d.far[p] + 1; d.queue[tail] = i32(q); tail += 1; if q == from { break search } } }
	}
	if d.far[from] < 0 { return false }
	last := -1
	for p := from; p != to; {
		way := -1
		best := -1
		for w in 0 ..< 4 {
			q := g.beside(z, p, w)
			if q < 0 || d.far[q] < 0 || d.far[q] != d.far[p] - 1 { continue }
			v := 2 * int(tube_at(d, p, w)^ == ALWAYS) + int(w == last)
			if v > best { best, way = v, w }
		}
		tube_at(d, p, way)^ = ALWAYS
		last = way
		p = g.beside(z, p, way)
	}
	return true
}
@(private)
tube_at :: #force_inline proc "contextless" (d: ^Ground, p, way: int) -> ^u8 {
	switch way { case g.RIGHT: return &d.want[0][p]; case g.DOWN: return &d.want[1][p]; case g.LEFT: return &d.want[0][p - 1] }
	return &d.want[1][p - d.b.size.side]
}
lay :: proc "contextless" (d: ^Ground, at: ^[NODES]i32, to: ^[NODES]Set) {
	for w in d.want { for &x in w { if x == ALWAYS { x = GRACE } } }
	for s, a in to { for b in s { if b > a { pave(d, living(d, int(at[a])), living(d, int(at[b]))) } } }
}
living :: proc "contextless" (d: ^Ground, p: int) -> int { // the nearest place that is not torn
	if d.b.dead[p] == 0 { return p }
	best, at := 1 << 30, p
	for q in 0 ..< d.b.size.n { if d.b.dead[q] == 0 { if a := g.apart(d.b.size, p, q); a < best { best, at = a, q } } }
	return at
}
// Every tick, after the body has lived. Wanted tubes are fed, the others fade, whoever walks there.
tend :: proc "contextless" (d: ^Ground) {
	for w in 0 ..< 2 { for &x, p in d.want[w] {
		t := &d.b.tube[w][p]
		if x > 0 { t.life = 2; if x != ALWAYS { x -= 1; if x == 0 { t.life = 0 } } }
		if x == 0 && t.life == 0 && t.thick >= g.CLOSED { t.thick -= 1; d.b.goo[p] += 1 }
	} }
}

package kintsugi

// Finds states for the cells of a coloured picture so that the certain rule keeps a promise. This part knows the
// picture; the cells do not.

// What must always heal: a core is what is left after the damage. Whatever heals from a core heals from more.
Promise :: struct {
	hole:  int, // any hole that fits into a square of this side; 0 for none
	block: int, // any damage that leaves a square of this side whole; 0 for none
	seed:  bool, // everything from the seed cell alone
}

Design :: struct {
	picture: Picture,
	kind:    Plane, // colour of each place, 1 and up; 0 is not part of the picture
	first:   [KINDS + 1]int, // first state of each colour
	many:    [KINDS + 1]int, // how many states it has
	frame:   int, // the colour that is only a frame, or 0
	seed:    int, // place
	rng:     u64,
	atlas:   Atlas,
	places:  [SIDE * SIDE]u16,
	count:   int,
}

KINDS :: 4

// Reads '#', '*' and '=' as colours 1, 2 and 3, everything else as empty. '=' is the frame.
draw :: proc "contextless" (d: ^Design, rows: []string, states: [3]int, rng: u64) -> bool {
	d^ = {rng = rng}
	if len(rows) == 0 || len(rows) > SIDE || len(rows[0]) > SIDE { return false }
	d.picture.w, d.picture.h = len(rows[0]), len(rows)
	next := 1
	for n, c in states { d.first[c + 1] = next; d.many[c + 1] = n; next += n }
	d.picture.states = next - 1
	if next > 256 { return false }
	if states[2] > 0 { d.frame = 3 }
	for row, y in rows {
		if len(row) != d.picture.w { return false }
		for x in 0 ..< len(row) {
			c := u8(1 if row[x] == '#' else 2 if row[x] == '*' else 3 if row[x] == '=' else 0)
			if c == 0 { continue }
			if states[c - 1] == 0 { return false }
			d.kind[at(x, y)] = c
			d.places[d.count] = u16(at(x, y))
			d.count += 1
		}
	}
	return d.count > 0
}

rand :: proc "contextless" (s: ^u64, n: int) -> int { // splitmix64
	s^ += 0x9E3779B97F4A7C15
	z := s^
	z = (z ~ (z >> 30)) * 0xBF58476D1CE4E5B9
	z = (z ~ (z >> 27)) * 0x94D049BB133111EB
	z ~= z >> 31
	return int((z >> 32) * u64(n) >> 32)
}

// How many cells stay empty when `now` heals; cells are updated in place, which gives the same end as all at once.
heal_known :: proc "contextless" (d: ^Design, now: ^Plane) -> int {
	left := 0
	todo: [SIDE * SIDE]u16
	for y in 0 ..< d.picture.h {
		for x in 0 ..< d.picture.w {
			i := at(x, y)
			if d.picture.cells[i] != 0 && now[i] == 0 { todo[left] = u16(i); left += 1 }
		}
	}
	for left > 0 {
		kept := 0
		for t in 0 ..< left {
			i := int(todo[t])
			could: Places
			any := false
			for step, dir in AROUND {
				s := now[i + step]
				if s == 0 { continue }
				if !any { could = d.atlas.seen[dir][s]; any = true } else { could &= d.atlas.seen[dir][s] }
			}
			if any && could &~ d.atlas.home[d.picture.cells[i]] == {} { now[i] = d.picture.cells[i] } else { todo[kept] = u16(i); kept += 1 }
		}
		if kept == left { break }
		left = kept
	}
	return left
}

// Cells left empty over all cores of the promise; stops counting above `limit`.
debt :: proc "contextless" (d: ^Design, promise: Promise, limit: int) -> int {
	map_out(&d.atlas, &d.picture)
	p := &d.picture
	total := 0
	if promise.seed {
		now: Plane
		now[d.seed] = p.cells[d.seed]
		total += heal_known(d, &now)
	}
	if n := promise.hole; n > 0 {
		for y in 0 ..= p.h - n {
			for x in 0 ..= p.w - n {
				if total > limit { return total }
				now := p.cells
				for yy in y ..< y + n { for xx in x ..< x + n { now[at(xx, yy)] = 0 } }
				total += heal_known(d, &now)
			}
		}
	}
	if n := promise.block; n > 0 {
		for y in 0 ..= p.h - n {
			for x in 0 ..= p.w - n {
				if total > limit { return total }
				now: Plane
				whole := true
				for yy in y ..< y + n { for xx in x ..< x + n { now[at(xx, yy)] = p.cells[at(xx, yy)]; whole &&= p.cells[at(xx, yy)] != 0 } }
				if whole { total += heal_known(d, &now) }
			}
		}
	}
	return total
}

// Every square patch of this side, all of it inside the picture and off the frame, filled with every wrong content
// there is: how many do not heal. Stops counting above `limit`.
wrong_left :: proc "contextless" (d: ^Design, size, limit: int) -> int {
	p := &d.picture
	map_out(&d.atlas, p)
	contents := 1
	for _ in 0 ..< size * size { contents *= p.states + 1 }
	bad := 0
	for y in 0 ..= p.h - size {
		for x in 0 ..= p.w - size {
			if !shown(d, x, y, size) { continue }
			for code in 0 ..< contents {
				w: World
				lay_out(p, &w)
				smear(&w, x, y, size, p.states, code)
				end, _ := heal(&d.atlas, p, &w, .FIT, 60)
				bad += int(end != .WHOLE)
				if bad > limit { return bad }
			}
		}
	}
	return bad
}

shown :: proc "contextless" (d: ^Design, x, y, size: int) -> bool {
	for yy in y ..< y + size { for xx in x ..< x + size { if k := int(d.kind[at(xx, yy)]); k == 0 || k == d.frame { return false } } }
	return true
}

// Writes content number `code` into a patch.
smear :: proc "contextless" (w: ^World, x, y, size, states, code: int) {
	c := code
	for yy in y ..< y + size { for xx in x ..< x + size { w[spot(xx, yy)] = u8(c % (states + 1)); c /= states + 1 } }
}

// Looks for states that keep the promise and, if `wrong` is not 0, heal every wrong patch of that side: random changes,
// kept when they do no harm. `looks` limits the work; the same numbers always give the same design.
hunt :: proc "contextless" (d: ^Design, promise: Promise, wrong, looks: int) -> (found: bool, used: int) {
	pick :: proc "contextless" (d: ^Design, i: int) -> u8 { k := d.kind[i]; return u8(d.first[k] + rand(&d.rng, d.many[k])) }
	any_place :: proc "contextless" (d: ^Design) -> int { return int(d.places[rand(&d.rng, d.count)]) }
	change :: proc "contextless" (d: ^Design, swap: bool) {
		a, b := any_place(d), any_place(d)
		cells := &d.picture.cells
		if !swap { cells[a] = pick(d, a) } else if d.kind[a] == d.kind[b] { cells[a], cells[b] = cells[b], cells[a] }
	}
	PATIENCE, CALM :: 20000, 3000
	for used < looks {
		for i in d.places[:d.count] { d.picture.cells[i] = pick(d, int(i)) }
		d.seed = any_place(d)
		best, idle := debt(d, promise, max(int)), 0
		for best > 0 && idle < PATIENCE && used < looks {
			used += 1
			idle += 1
			cells, seed := d.picture.cells, d.seed
			if move := rand(&d.rng, 10); move == 0 { d.seed = any_place(d) } else { change(d, move < 4) }
			slack := 1 + best / 50 if rand(&d.rng, 30) == 0 else 0
			now := debt(d, promise, best + slack)
			if now < best { idle = 0 }
			if now <= best + slack { best = now } else { d.picture.cells, d.seed = cells, seed }
		}
		if best > 0 { continue }
		if wrong == 0 { return true, used }
		left := wrong_left(d, wrong, max(int))
		for idle = 0; left > 0 && idle < CALM && used < looks; idle += 1 {
			used += 1
			cells := d.picture.cells
			change(d, rand(&d.rng, 2) == 0)
			if cells == d.picture.cells { continue }
			now := wrong_left(d, wrong, left) if debt(d, promise, 0) == 0 else max(int)
			if now < left { idle = -1 }
			if now <= left { left = now } else { d.picture.cells = cells }
		}
		if left == 0 { map_out(&d.atlas, &d.picture); return true, used }
	}
	return false, used
}

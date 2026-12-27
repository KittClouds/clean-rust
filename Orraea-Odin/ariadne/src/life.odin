package ariadne

// The words of a body that the healthy rule gives a meaning.
LIST :: 115 // eight neighbours: up right, down right, down left, up left, then the four straight ones
VALUES :: 123 // four distances to the nearest light: to the right, below, to the left, above. 0 means: I am one
AGE :: 127 // for how many wakings the own cells have been odd

FAR :: 62

// What a waking of a whole tile comes to when its wires are good and no neighbour needs mending, worked out directly. Runs with
// `fast` set give the same digest.
@(private)
shortcut :: proc "contextless" (w: ^World, i, j: int, k: ^Waking) -> bool {
	at := place(i, j)
	if !w.fast || k.wires != 0 {return false}
	for di in -1 ..= 1 {
		for dj in -1 ..= 1 {
			y, x := i + di, j + dj
			if y >= 0 && x >= 0 && y <= w.d && x <= w.d && w.there[place(y, x)] && !w.whole[place(y, x)] {return false}
		}
	}
	DI := [4]int{-1, 1, 1, -1}
	DJ := [4]int{1, 1, -1, -1}
	said: [4][2]int // by direction: its numbers for the two quarters it belongs to
	for side in 0 ..< 4 {
		y, x := i + DI[side], j + DJ[side]
		for &v, n in said[side] {
			word := VALUES + (side - n) & 3
			v = int(w.tiles[place(y, x)][word]) if y >= 0 && x >= 0 && y <= w.d && x <= w.d && w.there[place(y, x)] else int(stone(w, i, j, DI[side], DJ[side], word))
		}
	}
	self := &w.tiles[at]
	best, go := 90, 0
	for n := 3; n >= 0; n -= 1 {
		q := (n + int(k.dice)) & 3
		near := FAR
		way := 0
		first := int(k.dice >> 4 & 1)
		for s in ([2]int{first ~ 1, first}) {
			side := (q + s) & 3
			x := said[side][s]
			if x < near {near, way = x, side}
		}
		self[VALUES + q] = u16(near + 1)
		if near + 1 < best {best, go = near + 1, way if near < FAR else -1}
	}
	age := 0
	if odd(w, i, j) != k.wrong {age = int(self[AGE] + 1)}
	if age > 2 * best {
		if go >= 0 {turn_cell(w, i, j, DI[go], DJ[go])}
		age = 0
	}
	self[AGE] = u16(age)
	if age > 0 {
		for q in 0 ..< 4 {self[VALUES + q] = 0}
	}
	return true
}

// Perhaps one of the cells is hit.
hurt :: proc "contextless" (w: ^World) {
	if chance(&w.dice, w.rates.cell) {
		c := below(&w.dice, w.d * w.d)
		letter := below(&w.dice, 3)
		if letter != 2 {w.cells[Kind.FLIP][c] ~= true}
		if letter != 0 {w.cells[Kind.PHASE][c] ~= true}
		w.hits += 1
	}
}

wake :: proc "contextless" (w: ^World) {
	where_ := w.order[below(&w.dice, w.n)]
	i, j := int(where_ >> 8), int(where_ & 255)
	at := place(i, j)
	hurt(w)
	if chance(&w.dice, w.rates.tile) {strike(w, at)}
	k := Waking {
		dice  = u16(roll(&w.dice) >> 16),
		wrong = chance(&w.dice, w.rates.look),
		lies  = roll(&w.dice),
	}
	if w.rates.wire > 0 {
		for b in 0 ..< 9 {
			if b != 4 && chance(&w.dice, w.rates.wire) {k.wires |= 1 << uint(b)}
		}
	}
	if !shortcut(w, i, j, &k) {run_body(w, i, j, &k)}
}

// The memory of a tile is replaced by the enemy's, or by junk.
strike :: proc "contextless" (w: ^World, at: int) {
	w.tiles[at] = w.enemy
	if w.junk {
		for &v in w.tiles[at] {v = u16(roll(&w.dice) >> 16)}
	}
	same := true
	for v, k in w.healthy[:VALUES] {same &= w.tiles[at][k] == v}
	w.whole[at] = same
	w.struck += 1
}

// Every tile wakes once on average. There is no clock: tiles wake one by one, in random order.
moment :: proc "contextless" (w: ^World) {
	for _ in 0 ..< w.n {wake(w)}
	w.moments += 1
}

broken :: proc "contextless" (w: ^World) -> (n: int) {
	for at in w.order[:w.n] {n += int(!w.whole[place(int(at >> 8), int(at & 255))])}
	return
}

digest :: proc "contextless" (w: ^World) -> (h: u32) {
	for at in w.order[:w.n] {
		for v in w.tiles[place(int(at >> 8), int(at & 255))] {h = scramble(h ~ u32(v))}
	}
	for &kind in w.cells {
		for c in kind[:w.d * w.d] {h = scramble(h ~ u32(c))}
	}
	return scramble(h ~ w.dice.a)
}

lights :: proc "contextless" (w: ^World) -> (n: int) {
	for at in w.order[:w.n] {n += int(odd(w, int(at >> 8), int(at & 255)))}
	return
}

End :: enum u8 {
	KEPT,
	LOST, // turned into another value
	RESTLESS, // still lights after REST moments
}
REST :: 1000

// Lets the tiles finish by themselves, with no further damage, until all is dark. Then what is left of the damage either
// closes in itself and harms nothing, or it crosses the sheet. Nobody but the tiles heals anything, here neither.
finish :: proc "contextless" (w: ^World) -> End {
	w.rates = {}
	for _ in 0 ..< REST {
		if lights(w) == 0 {return .LOST if crossed(w, .FLIP) || crossed(w, .PHASE) else .KEPT}
		moment(w)
	}
	return .RESTLESS
}

// Only when all is dark: whether damage of this kind crosses the sheet, flips from above to below, phases from left to right.
crossed :: proc "contextless" (w: ^World, kind: Kind) -> (yes: bool) {
	for i in 0 ..< w.d {yes ~= w.cells[kind][i if kind == .FLIP else i * w.d]}
	return
}
